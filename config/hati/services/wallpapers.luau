--!strict

local fs = require("@hati/fs")
local json = require("@hati/json")
local net = require("@hati/net")
local state = require("@hati/state")

local config = require("../config")
local paths = require("../lib/paths")
local store = require("../lib/store")
local text = require("../lib/text")

export type WallpaperItem = {
    path: string,
    name: string,
    thumb: string?,
    is_dir: boolean,
    mtime: number,
    size: number,
    online_url: string?,
    online_id: string?,
    resolution: string?,
}

type StreamSpec = {
    json_url: string,
    pages_base: string,
    full_base: string,
    encode_path: boolean,
}

local IMAGE_EXTS: { [string]: boolean } = {
    jpg = true,
    jpeg = true,
    png = true,
    webp = true,
    avif = true,
    bmp = true,
    svg = true,
}

local STREAM_SPECS: { [string]: StreamSpec } = {
    blapples = {
        json_url = "https://raw.githubusercontent.com/Blapples/wallpapers/main/wallpapers.json",
        pages_base = "https://raw.githubusercontent.com/Blapples/wallpapers/main/",
        full_base = "https://raw.githubusercontent.com/Blapples/wallpapers/main/",
        encode_path = true,
    },
    naive = {
        json_url = "https://raw.githubusercontent.com/na-ive/wallpapers/gh-pages/wallpapers.json",
        pages_base = "https://raw.githubusercontent.com/na-ive/wallpapers/gh-pages/",
        full_base = "https://raw.githubusercontent.com/na-ive/wallpapers/main/",
        encode_path = false,
    },
}

local function default_dir(): string
    if config.wallpaper_selector.directory ~= "" then
        return config.wallpaper_selector.directory
    end
    return paths.wallpapers
end

local directory_sig = state.signal(default_dir())
local search_query_sig = state.signal("")
local items_sig = state.signal({} :: { WallpaperItem })
local loading_sig = state.signal(false)

local online_provider_sig = state.signal("wallhaven")
local online_query_sig = state.signal("")
local online_color_sig = state.signal("")
local online_page_sig = state.signal(1)
local online_items_sig = state.signal({} :: { WallpaperItem })
local online_loading_sig = state.signal(false)
local downloading_sig = state.signal(nil :: string?)

local online_fetch_seq = 0
local raw_entries: { WallpaperItem } = {}
local stream_cache: { [string]: { any } } = {}

local function is_image_name(name: string): boolean
    local ext = name:match("%.([^%.]+)$")
    if ext == nil then
        return false
    end
    return IMAGE_EXTS[ext:lower()] == true
end

local function encode_path_segments(p: string): string
    local parts: { string } = {}
    for seg in p:gmatch("[^/]+") do
        parts[#parts + 1] = text.url_encode(seg)
    end
    return table.concat(parts, "/")
end

local function sort_and_filter()
    local q = search_query_sig:peek():lower()
    local mode = store.wallpaper_sort:peek()
    local out: { WallpaperItem } = {}

    for _, item in ipairs(raw_entries) do
        if q == "" or item.name:lower():find(q, 1, true) ~= nil then
            out[#out + 1] = {
                path = item.path,
                name = item.name,
                thumb = if item.is_dir then nil else item.path,
                is_dir = item.is_dir,
                mtime = item.mtime,
                size = item.size,
            }
        end
    end

    table.sort(out, function(a: WallpaperItem, b: WallpaperItem): boolean
        if a.is_dir ~= b.is_dir then
            return a.is_dir
        end
        if mode == "time" then
            if a.mtime ~= b.mtime then
                return a.mtime > b.mtime
            end
        elseif mode == "time_rev" then
            if a.mtime ~= b.mtime then
                return a.mtime < b.mtime
            end
        elseif mode == "name_rev" then
            return a.name:lower() > b.name:lower()
        elseif mode == "size" then
            if a.size ~= b.size then
                return a.size > b.size
            end
        elseif mode == "size_rev" then
            if a.size ~= b.size then
                return a.size < b.size
            end
        end
        return a.name:lower() < b.name:lower()
    end)

    items_sig:set(out)
end

local function download_online_thumbs(list: { WallpaperItem }, seq: number)
    paths.ensure_dir(paths.online_thumbs)
    local jobs: { { url: string, dst: string } } = {}
    for i = 1, math.min(24, #list) do
        local item = list[i]
        if item.thumb ~= nil and item.online_id ~= nil and item.thumb:sub(1, 1) ~= "/" then
            local dst = paths.online_thumbs .. "/" .. item.online_id .. ".jpg"
            if not fs.exists(dst) then
                jobs[#jobs + 1] = { url = item.thumb, dst = dst }
            end
        end
    end
    if #jobs == 0 then
        return
    end

    local remaining = #jobs
    local wrote_any = false
    for _, job in ipairs(jobs) do
        net.get(job.url, function(ok: boolean, res: any)
            if ok and type(res) == "table" and res.status >= 200 and res.status < 300 and type(res.body) == "string" and #res.body > 0 then
                if fs.write(job.dst, res.body) then
                    wrote_any = true
                end
            end
            remaining -= 1
            if remaining == 0 and wrote_any and seq == online_fetch_seq then
                local updated: { WallpaperItem } = {}
                for _, item in ipairs(online_items_sig:peek()) do
                    local dst = if item.online_id ~= nil then paths.online_thumbs .. "/" .. item.online_id .. ".jpg" else nil
                    local has_dst = dst ~= nil and fs.exists(dst)
                    updated[#updated + 1] = {
                        path = if has_dst and dst ~= nil then dst else item.path,
                        name = item.name,
                        thumb = if has_dst and dst ~= nil then dst else item.thumb,
                        is_dir = false,
                        mtime = item.mtime,
                        size = item.size,
                        online_url = item.online_url,
                        online_id = item.online_id,
                        resolution = item.resolution,
                    }
                end
                online_items_sig:set(updated)
            end
        end)
    end
end

local function filter_and_page_stream(prov: string, seq: number)
    local raw_list = stream_cache[prov]
    local spec = STREAM_SPECS[prov]
    if raw_list == nil or spec == nil then
        online_items_sig:set({})
        return
    end
    local q = online_query_sig:peek():lower()
    local cg = online_color_sig:peek():lower()
    local page = math.max(1, online_page_sig:peek())
    local page_size = 24
    local matched: { any } = {}

    for _, row in ipairs(raw_list) do
        if type(row) == "table" and type(row.filename) == "string" and row.filename ~= "" then
            local fname = row.filename :: string
            local ok_q = (q == "" or fname:lower():find(q, 1, true) ~= nil)
            local ok_c = (cg == "")
            if not ok_c and type(row.color_groups) == "table" then
                for _, g in ipairs(row.color_groups) do
                    if type(g) == "string" and g:lower() == cg then
                        ok_c = true
                        break
                    end
                end
            end
            if ok_q and ok_c then
                matched[#matched + 1] = row
            end
        end
    end

    local start_idx = (page - 1) * page_size + 1
    local end_idx = math.min(#matched, start_idx + page_size - 1)
    local results: { WallpaperItem } = {}
    for i = start_idx, end_idx do
        local row = matched[i]
        local fname = row.filename :: string
        local base = fname:gsub("%.[^%.]+$", "")
        local safe_id = prov .. "_" .. text.hash_key(fname)
        local dst = paths.online_thumbs .. "/" .. safe_id .. ".jpg"
        local thumb_rel = tostring(row.thumbnail or row.preview or fname)
        local thumb_url = if spec.encode_path
            then spec.pages_base .. encode_path_segments(thumb_rel)
            else spec.pages_base .. thumb_rel
        local full_url = if spec.encode_path
            then spec.full_base .. encode_path_segments(fname)
            else spec.full_base .. text.url_encode(fname)
        local save_name = prov .. "-" .. (fname:match("([^/]+)$") or fname)
        local has_dst = fs.exists(dst)
        results[#results + 1] = {
            path = if has_dst then dst else "",
            name = save_name,
            thumb = if has_dst then dst else thumb_url,
            is_dir = false,
            mtime = 0,
            size = 0,
            online_url = full_url,
            online_id = safe_id,
            resolution = tostring(row.resolution or base),
        }
    end

    online_items_sig:set(results)
    download_online_thumbs(results, seq)
end

local wallpapers = {
    directory = directory_sig,
    sort_mode = store.wallpaper_sort,
    search_query = search_query_sig,
    items = items_sig,
    loading = loading_sig,
    online_provider = online_provider_sig,
    online_query = online_query_sig,
    online_color = online_color_sig,
    online_page = online_page_sig,
    online_items = online_items_sig,
    online_loading = online_loading_sig,
    downloading = downloading_sig,
}

function wallpapers.scan(dir_override: string?)
    local target = dir_override or directory_sig:peek()
    if target == "" then
        target = default_dir()
    end
    target = target:gsub("/+$", "")
    if target == "" then
        target = "/"
    end
    directory_sig:set(target)

    local entries = fs.list(target)
    local parsed: { WallpaperItem } = {}
    if entries ~= nil then
        for _, name in ipairs(entries) do
            if name:sub(1, 1) ~= "." then
                local full = if target == "/" then "/" .. name else target .. "/" .. name
                local st = fs.stat(full)
                if st ~= nil then
                    local is_dir = (st.kind == "directory")
                    if is_dir or is_image_name(name) then
                        parsed[#parsed + 1] = {
                            path = full,
                            name = name,
                            thumb = nil,
                            is_dir = is_dir,
                            mtime = math.floor(tonumber(st.mtime) or 0),
                            size = math.floor(tonumber(st.size) or 0),
                        }
                    end
                end
            end
        end
    end
    loading_sig:set(false)
    raw_entries = parsed
    sort_and_filter()
end

function wallpapers.set_directory(path: string)
    if path == "" then
        return
    end
    local clean = path:gsub("/+$", "")
    if clean == "" then
        clean = "/"
    end
    if not fs.exists(clean) then
        return
    end
    search_query_sig:set("")
    wallpapers.scan(clean)
end

function wallpapers.navigate_up()
    local cur = directory_sig:peek()
    local parent = cur:match("^(.+)/[^/]+$")
    if parent == nil or parent == "" then
        parent = "/"
    end
    if parent ~= cur then
        wallpapers.set_directory(parent)
    end
end

function wallpapers.set_sort_mode(mode: string)
    store.set_wallpaper_sort(mode)
    sort_and_filter()
end

function wallpapers.set_search(query: string)
    search_query_sig:set(query)
    sort_and_filter()
end

function wallpapers.apply(path: string)
    if path == "" or not fs.exists(path) then
        return
    end
    store.set_wallpaper_path(path)
end

function wallpapers.random()
    local list = items_sig:peek()
    local cur = store.wallpaper_path:peek()
    local candidates: { string } = {}
    for _, item in ipairs(list) do
        if not item.is_dir and item.path ~= cur then
            candidates[#candidates + 1] = item.path
        end
    end
    if #candidates == 0 then
        return
    end
    wallpapers.apply(candidates[math.random(1, #candidates)])
end

function wallpapers.fetch_online(provider: string?, reset_page: boolean?)
    local prov = provider or online_provider_sig:peek()
    online_provider_sig:set(prov)
    if reset_page then
        online_page_sig:set(1)
    end

    online_fetch_seq += 1
    local seq = online_fetch_seq

    local spec = STREAM_SPECS[prov]
    if spec ~= nil then
        if stream_cache[prov] ~= nil then
            online_loading_sig:set(false)
            filter_and_page_stream(prov, seq)
            return
        end
        online_loading_sig:set(true)
        online_items_sig:set({})
        net.get(spec.json_url, function(ok: boolean, res: any)
            if seq ~= online_fetch_seq then
                return
            end
            online_loading_sig:set(false)
            if not ok or type(res) ~= "table" or res.status < 200 or res.status >= 300 or type(res.body) ~= "string" then
                return
            end
            local dec_ok, decoded = pcall(json.decode, res.body)
            if not dec_ok or type(decoded) ~= "table" then
                return
            end
            local tbl = decoded :: any
            local list = if type(tbl.wallpapers) == "table" then tbl.wallpapers else tbl
            stream_cache[prov] = list
            if online_provider_sig:peek() == prov then
                filter_and_page_stream(prov, seq)
            end
        end)
        return
    end

    local page = online_page_sig:peek()
    local q = online_query_sig:peek()
    local col = online_color_sig:peek()

    local url: string
    if prov == "konachan" then
        local tags = "rating:safe"
        if q ~= "" then
            tags = tags .. "+" .. text.url_encode(q)
        end
        url = "https://konachan.net/post.json?limit=24&page=" .. tostring(page) .. "&tags=" .. tags
    else
        url = "https://wallhaven.cc/api/v1/search?categories=111&purity=100&sorting=toplist&page=" .. tostring(page)
        if q ~= "" then
            url = url .. "&q=" .. text.url_encode(q)
        end
        if col ~= "" then
            url = url .. "&colors=" .. text.url_encode(col)
        end
    end

    online_loading_sig:set(true)
    online_items_sig:set({})
    net.get(url, function(ok: boolean, res: any)
        if seq ~= online_fetch_seq then
            return
        end
        online_loading_sig:set(false)
        if not ok or type(res) ~= "table" or res.status < 200 or res.status >= 300 or type(res.body) ~= "string" then
            return
        end
        local dec_ok, decoded = pcall(json.decode, res.body)
        if not dec_ok or type(decoded) ~= "table" then
            return
        end

        local results: { WallpaperItem } = {}
        local tbl = decoded :: any
        if prov == "konachan" then
            for _, row in ipairs(tbl) do
                if type(row) == "table" and type(row.file_url) == "string" and type(row.preview_url) == "string" then
                    local id = "konachan_" .. tostring(row.id or "")
                    local dst = paths.online_thumbs .. "/" .. id .. ".jpg"
                    local has_dst = fs.exists(dst)
                    results[#results + 1] = {
                        path = if has_dst then dst else "",
                        name = "konachan-" .. tostring(row.id or "") .. ".jpg",
                        thumb = if has_dst then dst else row.preview_url,
                        is_dir = false,
                        mtime = 0,
                        size = 0,
                        online_url = row.file_url,
                        online_id = id,
                        resolution = tostring(row.width or "") .. "x" .. tostring(row.height or ""),
                    }
                end
            end
        elseif type(tbl.data) == "table" then
            for _, row in ipairs(tbl.data) do
                local thumb_url = if type(row.thumbs) == "table" then row.thumbs.small else nil
                if type(row) == "table" and type(row.path) == "string" and type(thumb_url) == "string" then
                    local id = "wh_" .. tostring(row.id or "")
                    local dst = paths.online_thumbs .. "/" .. id .. ".jpg"
                    local ext = row.path:match("%.([^%.]+)$") or "jpg"
                    local has_dst = fs.exists(dst)
                    results[#results + 1] = {
                        path = if has_dst then dst else "",
                        name = "wallhaven_" .. tostring(row.id or "") .. "." .. ext,
                        thumb = if has_dst then dst else thumb_url,
                        is_dir = false,
                        mtime = 0,
                        size = 0,
                        online_url = row.path,
                        online_id = id,
                        resolution = tostring(row.resolution or ""),
                    }
                end
            end
        end

        online_items_sig:set(results)
        download_online_thumbs(results, seq)
    end)
end

function wallpapers.select_online(item: WallpaperItem, on_done: (() -> ())?)
    if item.online_url == nil or item.online_url == "" then
        return
    end
    local save_dir = default_dir()
    paths.ensure_dir(save_dir)
    local dest = save_dir .. "/" .. item.name
    if fs.exists(dest) then
        wallpapers.apply(dest)
        if on_done ~= nil then
            on_done()
        end
        return
    end
    if downloading_sig:peek() ~= nil then
        return
    end
    downloading_sig:set(item.online_id or item.name)
    net.get(item.online_url, function(ok: boolean, res: any)
        downloading_sig:set(nil)
        if ok and type(res) == "table" and res.status >= 200 and res.status < 300 and type(res.body) == "string" and #res.body > 0 and fs.write(dest, res.body) then
            wallpapers.apply(dest)
            if directory_sig:peek() == save_dir then
                wallpapers.scan(save_dir)
            end
            if on_done ~= nil then
                on_done()
            end
        end
    end)
end

function wallpapers.start()
    local target = default_dir()
    directory_sig:set(target)
    if fs.exists(target) then
        wallpapers.scan(target)
    end
end

function wallpapers.stop()
    online_fetch_seq += 1
    table.clear(stream_cache)
end

return wallpapers
