--!strict

local fs = require("@hati/fs")
local json = require("@hati/json")
local net = require("@hati/net")
local state = require("@hati/state")

local config = require("./config")
local dirs = require("./dirs")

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

local IMAGE_EXTS: { [string]: boolean } = {
    jpg = true,
    jpeg = true,
    png = true,
    webp = true,
    avif = true,
    bmp = true,
    svg = true,
}

local ONLINE_THUMB_DIR = dirs.home .. "/.cache/hati/online_thumbs"
local DEFAULT_DIR = dirs.home .. "/Pictures/Wallpapers"

local directory_sig = state.signal(DEFAULT_DIR)
local sort_mode_sig = state.signal("time")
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

local scan_running = false
local online_fetch_seq = 0
local raw_entries: { WallpaperItem } = {}
local stream_cache: { [string]: { any } } = {}

local STREAM_SPECS: { [string]: { json_url: string, pages_base: string, full_base: string, encode_path: boolean } } = {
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

local function is_image_name(name: string): boolean
    local ext = name:match("%.([^%.]+)$")
    if ext == nil then
        return false
    end
    return IMAGE_EXTS[ext:lower()] == true
end

local function hash_key(s: string): string
    local h1 = 5381
    local h2 = 2166136261
    for i = 1, #s do
        local b = string.byte(s, i)
        h1 = (h1 * 33 + b) % 4294967296
        h2 = ((h2 * 16777619) + b) % 4294967296
    end
    return string.format("%08x%08x", h1, h2)
end

local function sort_and_filter()
    local q = search_query_sig:peek():lower()
    local mode = sort_mode_sig:peek()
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

local wallpapers = {
    directory = directory_sig,
    sort_mode = sort_mode_sig,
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
        target = DEFAULT_DIR
    end
    target = target:gsub("/+$", "")
    if target == "" then
        target = "/"
    end
    directory_sig:set(target)

    if scan_running then
        return
    end
    scan_running = true
    loading_sig:set(true)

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
    scan_running = false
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
    sort_mode_sig:set(mode)
    config.set("wallpaper_selector.sort_mode", mode)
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
    config.set("background.wallpaper_path", path)
end

function wallpapers.random()
    local list = items_sig:peek()
    local cur = config.options:peek().background.wallpaper_path or ""
    local candidates: { string } = {}
    for _, item in ipairs(list) do
        if not item.is_dir and item.path ~= cur then
            candidates[#candidates + 1] = item.path
        end
    end
    if #candidates == 0 then
        return
    end
    local idx = math.random(1, #candidates)
    wallpapers.apply(candidates[idx])
end

local function url_encode(s: string): string
    return (s:gsub("([^%w%-_%.~])", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

local function download_online_thumbs(list: { WallpaperItem })
    dirs.ensure_dir(ONLINE_THUMB_DIR)
    local jobs: { { url: string, dst: string } } = {}
    for i = 1, math.min(24, #list) do
        local item = list[i]
        if item.thumb ~= nil and item.online_id ~= nil and item.thumb:sub(1, 1) ~= "/" then
            local dst = ONLINE_THUMB_DIR .. "/" .. item.online_id .. ".jpg"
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
            if
                ok
                and type(res) == "table"
                and res.status >= 200
                and res.status < 300
                and type(res.body) == "string"
                and #res.body > 0
            then
                if fs.write(job.dst, res.body) then
                    wrote_any = true
                end
            end
            remaining -= 1
            if remaining == 0 and wrote_any then
                local updated: { WallpaperItem } = {}
                for _, item in ipairs(online_items_sig:peek()) do
                    local dst = if item.online_id ~= nil then ONLINE_THUMB_DIR .. "/" .. item.online_id .. ".jpg" else nil
                    updated[#updated + 1] = {
                        path = if dst ~= nil and fs.exists(dst) then dst else item.path,
                        name = item.name,
                        thumb = if dst ~= nil and fs.exists(dst) then dst else item.thumb,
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

local function encode_path_segments(p: string): string
    local parts: { string } = {}
    for seg in p:gmatch("[^/]+") do
        parts[#parts + 1] = url_encode(seg)
    end
    return table.concat(parts, "/")
end

local function filter_and_page_stream(prov: string)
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
        local safe_id = prov .. "_" .. hash_key(fname)
        local dst = ONLINE_THUMB_DIR .. "/" .. safe_id .. ".jpg"
        local thumb_rel = tostring(row.thumbnail or row.preview or fname)
        local thumb_url = if spec.encode_path
            then spec.pages_base .. encode_path_segments(thumb_rel)
            else spec.pages_base .. thumb_rel
        local full_url = if spec.encode_path
            then spec.full_base .. encode_path_segments(fname)
            else spec.full_base .. url_encode(fname)
        local save_name = prov .. "-" .. (fname:match("([^/]+)$") or fname)
        results[#results + 1] = {
            path = if fs.exists(dst) then dst else "",
            name = save_name,
            thumb = if fs.exists(dst) then dst else thumb_url,
            is_dir = false,
            mtime = 0,
            size = 0,
            online_url = full_url,
            online_id = safe_id,
            resolution = tostring(row.resolution or base),
        }
    end

    online_items_sig:set(results)
    download_online_thumbs(results)
end

function wallpapers.fetch_online(provider: string?, reset_page: boolean?)
    local prov = provider or online_provider_sig:peek()
    online_provider_sig:set(prov)
    if reset_page then
        online_page_sig:set(1)
    end

    local spec = STREAM_SPECS[prov]
    if spec ~= nil then
        if stream_cache[prov] ~= nil then
            online_loading_sig:set(false)
            filter_and_page_stream(prov)
            return
        end
        online_fetch_seq += 1
        local seq = online_fetch_seq
        online_loading_sig:set(true)
        online_items_sig:set({})
        net.get(spec.json_url, function(ok: boolean, res: any)
            if seq ~= online_fetch_seq then
                return
            end
            online_loading_sig:set(false)
            if
                not ok
                or type(res) ~= "table"
                or res.status < 200
                or res.status >= 300
                or type(res.body) ~= "string"
            then
                return
            end
            local dec_ok, decoded = pcall(json.decode, res.body)
            if not dec_ok or type(decoded) ~= "table" then
                return
            end
            local list = if type(decoded.wallpapers) == "table" then decoded.wallpapers else decoded
            stream_cache[prov] = list
            if online_provider_sig:peek() == prov then
                filter_and_page_stream(prov)
            end
        end)
        return
    end

    online_fetch_seq += 1
    local seq = online_fetch_seq
    local page = online_page_sig:peek()
    local q = online_query_sig:peek()
    local col = online_color_sig:peek()

    local url: string
    if prov == "konachan" then
        local tags = "rating:safe"
        if q ~= "" then
            tags = tags .. "+" .. url_encode(q)
        end
        url = "https://konachan.net/post.json?limit=24&page=" .. tostring(page) .. "&tags=" .. tags
    else
        url = "https://wallhaven.cc/api/v1/search?categories=111&purity=100&sorting=toplist&page=" .. tostring(page)
        if q ~= "" then
            url = url .. "&q=" .. url_encode(q)
        end
        if col ~= "" then
            url = url .. "&colors=" .. url_encode(col)
        end
    end

    online_loading_sig:set(true)
    online_items_sig:set({})
    net.get(url, function(ok: boolean, res: any)
        if seq ~= online_fetch_seq then
            return
        end
        online_loading_sig:set(false)
        if
            not ok
            or type(res) ~= "table"
            or res.status < 200
            or res.status >= 300
            or type(res.body) ~= "string"
        then
            return
        end
        local dec_ok, decoded = pcall(json.decode, res.body)
        if not dec_ok or type(decoded) ~= "table" then
            return
        end

        local results: { WallpaperItem } = {}
        if prov == "konachan" then
            for _, row in ipairs(decoded) do
                if type(row) == "table" and type(row.file_url) == "string" and type(row.preview_url) == "string" then
                    local id = "konachan_" .. tostring(row.id or "")
                    local dst = ONLINE_THUMB_DIR .. "/" .. id .. ".jpg"
                    results[#results + 1] = {
                        path = if fs.exists(dst) then dst else "",
                        name = "konachan-" .. tostring(row.id or "") .. ".jpg",
                        thumb = if fs.exists(dst) then dst else row.preview_url,
                        is_dir = false,
                        mtime = 0,
                        size = 0,
                        online_url = row.file_url,
                        online_id = id,
                        resolution = tostring(row.width or "") .. "x" .. tostring(row.height or ""),
                    }
                end
            end
        else
            local data = decoded.data
            if type(data) == "table" then
                for _, row in ipairs(data) do
                    local thumb_url = if type(row.thumbs) == "table" then row.thumbs.small else nil
                    if type(row) == "table" and type(row.path) == "string" and type(thumb_url) == "string" then
                        local id = "wh_" .. tostring(row.id or "")
                        local dst = ONLINE_THUMB_DIR .. "/" .. id .. ".jpg"
                        local ext = row.path:match("%.([^%.]+)$") or "jpg"
                        results[#results + 1] = {
                            path = if fs.exists(dst) then dst else "",
                            name = "wallhaven_" .. tostring(row.id or "") .. "." .. ext,
                            thumb = if fs.exists(dst) then dst else thumb_url,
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
        end

        online_items_sig:set(results)
        download_online_thumbs(results)
    end)
end

function wallpapers.select_online(item: WallpaperItem, on_done: (() -> ())?)
    if item.online_url == nil or item.online_url == "" then
        return
    end
    dirs.ensure_dir(DEFAULT_DIR)
    local dest = DEFAULT_DIR .. "/" .. item.name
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
        if
            ok
            and type(res) == "table"
            and res.status >= 200
            and res.status < 300
            and type(res.body) == "string"
            and #res.body > 0
            and fs.write(dest, res.body)
        then
            wallpapers.apply(dest)
            if directory_sig:peek() == DEFAULT_DIR then
                wallpapers.scan(DEFAULT_DIR)
            end
            if on_done ~= nil then
                on_done()
            end
        end
    end)
end

function wallpapers.start()
    local cfg = config.options:peek()
    if type(cfg.wallpaper_selector) == "table" and type(cfg.wallpaper_selector.sort_mode) == "string" then
        sort_mode_sig:set(cfg.wallpaper_selector.sort_mode)
    end
    if fs.exists(DEFAULT_DIR) then
        wallpapers.scan(DEFAULT_DIR)
    end
end

function wallpapers.stop()
end

return wallpapers
