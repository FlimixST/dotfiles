--!strict

local fs = require("@hati/fs")
local dirs = require("./dirs")

local EXTENSIONS = { ".svg", ".png" }
local CACHE_MAX = 512

local cache: { [string]: string | false } = {}
local cache_count = 0
local search_dirs_cache: { string }? = nil

local function detect_theme(): string
    local kde = fs.read(dirs.config .. "/kdeglobals")
    if kde ~= nil then
        local in_icons = false
        for line in kde:gmatch("[^\r\n]+") do
            if line:sub(1, 1) == "[" then
                in_icons = (line == "[Icons]")
            elseif in_icons then
                local theme = line:match("^Theme%s*=%s*(.+)$")
                if theme ~= nil and theme ~= "" then
                    return (theme:gsub("%s+$", ""))
                end
            end
        end
    end

    local gtk3 = fs.read(dirs.config .. "/gtk-3.0/settings.ini")
    if gtk3 ~= nil then
        local theme = gtk3:match("gtk%-icon%-theme%-name%s*=%s*([^\r\n]+)")
        if theme ~= nil and theme ~= "" then
            return (theme:gsub("%s+$", ""))
        end
    end

    if fs.exists("/usr/share/icons/breeze-dark/index.theme") then
        return "breeze-dark"
    end
    if fs.exists("/usr/share/icons/breeze/index.theme") then
        return "breeze"
    end
    return "hicolor"
end

local function theme_roots(): { string }
    local out = {
        dirs.home .. "/.icons",
        dirs.home .. "/.local/share/icons",
        "/usr/local/share/icons",
        "/usr/share/icons",
    }
    return out
end

local function parse_index_theme(root: string): ({ string }, { string })
    local raw = fs.read(root .. "/index.theme")
    if raw == nil then
        return {}, {}
    end

    local inherits: { string } = {}
    local wanted_dirs: { { path: string, score: number } } = {}
    local section = ""
    local section_fields: { [string]: { [string]: string } } = {}

    for line in raw:gmatch("[^\r\n]+") do
        if line:byte(1) ~= 35 then
            local sec = line:match("^%[(.+)%]$")
            if sec ~= nil then
                section = sec
                if section_fields[section] == nil then
                    section_fields[section] = {}
                end
            elseif section ~= "" then
                local k, v = line:match("^([^=]+)=(.*)$")
                if k ~= nil then
                    section_fields[section][k] = v
                end
            end
        end
    end

    local header = section_fields["Icon Theme"]
    if header == nil then
        return {}, {}
    end

    if header.Inherits ~= nil then
        for part in header.Inherits:gmatch("[^,]+") do
            local trimmed = part:gsub("^%s+", ""):gsub("%s+$", "")
            if trimmed ~= "" then
                inherits[#inherits + 1] = trimmed
            end
        end
    end

    local dir_list = (header.Directories or "") .. "," .. (header.ScaledDirectories or "")
    for rel in dir_list:gmatch("[^,]+") do
        local trimmed = rel:gsub("^%s+", ""):gsub("%s+$", "")
        local info = section_fields[trimmed]
        if info ~= nil then
            local context = (info.Context or ""):lower()
            local is_app_dir = context == "applications"
                or context == "status"
                or context == "panel"
                or trimmed:find("apps", 1, true) ~= nil
                or trimmed:find("categories", 1, true) ~= nil
                or trimmed:find("places", 1, true) ~= nil
                or trimmed:find("status", 1, true) ~= nil
                or trimmed:find("panel", 1, true) ~= nil
            if is_app_dir then
                local size = tonumber(info.Size) or 0
                local kind = info.Type or "Threshold"
                local scale = tonumber(info.Scale) or 1
                local dist = if kind == "Scalable"
                    then 0
                    elseif size < 64 then (500 + (64 - size))
                    else math.abs(size - 128)
                local score = (if scale == 1 then 0 else 1000) + dist + (if context == "applications" then 0 else 50)
                local full = root .. "/" .. trimmed
                if fs.exists(full) then
                    wanted_dirs[#wanted_dirs + 1] = { path = full, score = score }
                end
            end
        end
    end

    table.sort(wanted_dirs, function(a, b)
        return a.score < b.score
    end)

    local sorted_paths: { string } = {}
    for i, item in ipairs(wanted_dirs) do
        sorted_paths[i] = item.path
    end
    return sorted_paths, inherits
end

local function build_search_dirs(): { string }
    local roots = theme_roots()
    local pending = { detect_theme() }
    local visited: { [string]: boolean } = {}
    local seen_dir: { [string]: boolean } = {}
    local result: { string } = {}

    local function push_dir(path: string)
        if not seen_dir[path] and fs.exists(path) then
            seen_dir[path] = true
            result[#result + 1] = path
        end
    end

    push_dir(dirs.home .. "/.local/share/icons")

    local idx = 1
    while idx <= #pending do
        local theme = pending[idx]
        idx += 1
        if not visited[theme] then
            visited[theme] = true
            for _, base in ipairs(roots) do
                local root = base .. "/" .. theme
                if fs.exists(root .. "/index.theme") then
                    local paths, inherits = parse_index_theme(root)
                    for _, p in ipairs(paths) do
                        push_dir(p)
                    end
                    for _, inh in ipairs(inherits) do
                        if not visited[inh] then
                            pending[#pending + 1] = inh
                        end
                    end
                end
            end
        end
    end

    if not visited["hicolor"] then
        for _, base in ipairs(roots) do
            local root = base .. "/hicolor"
            if fs.exists(root .. "/index.theme") then
                local paths = parse_index_theme(root)
                for _, p in ipairs(paths) do
                    push_dir(p)
                end
            end
        end
    end

    push_dir("/usr/share/pixmaps")
    push_dir(dirs.icons)
    return result
end

local function get_search_dirs(): { string }
    if search_dirs_cache == nil then
        search_dirs_cache = build_search_dirs()
    end
    return search_dirs_cache :: { string }
end

local function probe_name(name: string, search_dirs: { string }): string?
    for _, dir in ipairs(search_dirs) do
        for _, ext in ipairs(EXTENSIONS) do
            local candidate = dir .. "/" .. name .. ext
            if fs.exists(candidate) then
                return candidate
            end
        end
    end
    return nil
end

local icons = {}

function icons.resolve(icon_name: string?, extra_dir: string?): string?
    if icon_name == nil or icon_name == "" then
        return nil
    end

    local cache_key = if extra_dir ~= nil and extra_dir ~= ""
        then extra_dir .. "\0" .. icon_name
        else icon_name
    local cached = cache[cache_key]
    if cached ~= nil then
        return if cached == false then nil else cached
    end

    local found: string? = nil
    if icon_name:sub(1, 1) == "/" then
        if fs.exists(icon_name) then
            found = icon_name
        end
    else
        local search_dirs = get_search_dirs()
        local stem = icon_name:gsub("%.png$", ""):gsub("%.svg$", "")
        local candidates = { stem }
        local lower = stem:lower()
        if lower ~= stem then
            candidates[#candidates + 1] = lower
        end

        local parts: { string } = {}
        for part in lower:gmatch("[^%-]+") do
            parts[#parts + 1] = part
        end
        for n = #parts - 1, 1, -1 do
            candidates[#candidates + 1] = table.concat(parts, "-", 1, n)
        end

        if extra_dir ~= nil and extra_dir ~= "" then
            local extra_dirs: { string } = { extra_dir }
            for _, cand in ipairs(candidates) do
                found = probe_name(cand, extra_dirs)
                if found ~= nil then
                    break
                end
            end
        end

        if found == nil then
            for _, cand in ipairs(candidates) do
                found = probe_name(cand, search_dirs)
                if found ~= nil then
                    break
                end
            end
        end
    end

    if cache_count >= CACHE_MAX then
        table.clear(cache)
        cache_count = 0
    end
    cache[cache_key] = if found ~= nil then found else false
    cache_count += 1
    return found
end

function icons.reset()
    table.clear(cache)
    cache_count = 0
    search_dirs_cache = nil
end

return icons
