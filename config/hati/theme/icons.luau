--!strict

local apps = require("@hati/apps")
local fs = require("@hati/fs")
local ui = require("@hati/ui")

local paths = require("../lib/paths")
local fonts = require("./fonts")

export type IconNodeOptions = {
    size: number?,
    color: ui.Color?,
    filled: boolean?,
}

-- Material Symbols Rounded Unicode codepoints.
local GLYPHS: { [string]: string } = {
    -- Media
    play_arrow = utf8.char(0xe037),
    pause = utf8.char(0xe034),
    skip_next = utf8.char(0xe044),
    skip_previous = utf8.char(0xe045),
    music_note = utf8.char(0xe405),
    album = utf8.char(0xe019),
    shuffle = utf8.char(0xe043),

    -- Audio & brightness
    volume_up = utf8.char(0xe050),
    volume_down = utf8.char(0xe04d),
    volume_off = utf8.char(0xe04f),
    mic = utf8.char(0xe029),
    mic_off = utf8.char(0xe02b),
    headphones = utf8.char(0xf01f),
    light_mode = utf8.char(0xe518),

    -- System & hardware
    memory = utf8.char(0xe322),
    developer_board = utf8.char(0xe30d),
    storage = utf8.char(0xe1db),
    swap_horiz = utf8.char(0xe8d4),
    wifi = utf8.char(0xe63e),
    wifi_off = utf8.char(0xe648),
    lan = utf8.char(0xeb2f),
    notifications = utf8.char(0xe7f4),
    notifications_off = utf8.char(0xe7f6),
    schedule = utf8.char(0xe8b5),
    calendar_today = utf8.char(0xe935),
    person = utf8.char(0xe7fd),
    settings = utf8.char(0xe8b8),

    -- Weather
    location_on = utf8.char(0xe0c8),
    sunny = utf8.char(0xe81a),
    clear_night = utf8.char(0xef44),
    partly_cloudy_day = utf8.char(0xf172),
    cloud = utf8.char(0xe2bd),
    rainy = utf8.char(0xf176),
    thunderstorm = utf8.char(0xebdb),
    weather_snowy = utf8.char(0xe2cd),
    foggy = utf8.char(0xe818),
    water_drop = utf8.char(0xe798),
    air = utf8.char(0xefd8),
    visibility = utf8.char(0xe8f4),
    speed = utf8.char(0xe9e4),
    wb_twilight = utf8.char(0xe1c6),
    wb_sunny = utf8.char(0xe430),

    -- Navigation & UI actions
    search = utf8.char(0xe8b6),
    close = utf8.char(0xe5cd),
    check_circle = utf8.char(0xe86c),
    delete = utf8.char(0xe872),
    refresh = utf8.char(0xe5d5),
    chevron_left = utf8.char(0xe5cb),
    chevron_right = utf8.char(0xe5cc),
    expand_less = utf8.char(0xe5ce),
    expand_more = utf8.char(0xe5cf),
    sort = utf8.char(0xe164),
    sort_by_alpha = utf8.char(0xe053),
    palette = utf8.char(0xe40a),

    -- Files, apps & launcher
    apps = utf8.char(0xe5c3),
    home = utf8.char(0xe88a),
    folder = utf8.char(0xe2c7),
    image = utf8.char(0xe3f4),
    wallpaper = utf8.char(0xe1bc),
    description = utf8.char(0xe873),
    content_paste = utf8.char(0xe14f),
    content_copy = utf8.char(0xe14d),
    calculate = utf8.char(0xea5f),
    code = utf8.char(0xe86f),
    public = utf8.char(0xe80b),
    mood = utf8.char(0xe7f2),

    -- Keyboard, screenshot & screencast
    keyboard = utf8.char(0xe312),
    backspace = utf8.char(0xe14a),
    keyboard_return = utf8.char(0xe31b),
    crop = utf8.char(0xe3be),
    arrow_selector_tool = utf8.char(0xf82f),
    north_east = utf8.char(0xf1e1),
    horizontal_rule = utf8.char(0xf108),
    rectangle = utf8.char(0xeb54),
    radio_button_unchecked = utf8.char(0xe836),
    blur_on = utf8.char(0xe3a5),
    edit = utf8.char(0xe3c9),
    title = utf8.char(0xe264),
    pin = utf8.char(0xf045),
    undo = utf8.char(0xe166),
    redo = utf8.char(0xe15a),
    download = utf8.char(0xf090),
    image_search = utf8.char(0xe43f),
    cast = utf8.char(0xe307),
    monitor = utf8.char(0xef5b),
    web_asset = utf8.char(0xe069),
}

local FALLBACK_GLYPH = utf8.char(0xe887)
local EXTENSIONS = { ".svg", ".png" }
local RESOLVE_CACHE_MAX = 512

local resolve_cache: { [string]: string | false } = {}
local resolve_cache_count = 0
local search_dirs_cache: { string }? = nil

local app_icon_index: { [string]: string }? = nil

local function detect_theme(): string
    local kde = fs.read(paths.config .. "/kdeglobals")
    if kde ~= nil then
        local in_icons = false
        for line in kde:gmatch("[^\r\n]+") do
            if line:sub(1, 1) == "[" then
                in_icons = (line == "[Icons]")
            elseif in_icons then
                local theme_name = line:match("^Theme%s*=%s*(.+)$")
                if theme_name ~= nil and theme_name ~= "" then
                    return (theme_name:gsub("%s+$", ""))
                end
            end
        end
    end

    local gtk3 = fs.read(paths.config .. "/gtk-3.0/settings.ini")
    if gtk3 ~= nil then
        local theme_name = gtk3:match("gtk%-icon%-theme%-name%s*=%s*([^\r\n]+)")
        if theme_name ~= nil and theme_name ~= "" then
            return (theme_name:gsub("%s+$", ""))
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
    local out: { string } = {
        paths.home .. "/.icons",
        paths.home .. "/.local/share/icons",
    }
    local seen: { [string]: boolean } = {
        [out[1]] = true,
        [out[2]] = true,
    }
    local data_dirs = fs.env("XDG_DATA_DIRS") or "/usr/local/share:/usr/share"
    for dir in data_dirs:gmatch("[^:]+") do
        local clean = dir:gsub("/+$", "")
        if clean ~= "" then
            local icons_dir = clean .. "/icons"
            if not seen[icons_dir] then
                seen[icons_dir] = true
                out[#out + 1] = icons_dir
            end
        end
    end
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

    push_dir(paths.home .. "/.local/share/icons")

    local idx = 1
    while idx <= #pending do
        local theme_name = pending[idx]
        idx += 1
        if not visited[theme_name] then
            visited[theme_name] = true
            for _, base in ipairs(roots) do
                local root = base .. "/" .. theme_name
                if fs.exists(root .. "/index.theme") then
                    local dir_paths, inherits = parse_index_theme(root)
                    for _, p in ipairs(dir_paths) do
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
                local dir_paths = parse_index_theme(root)
                for _, p in ipairs(dir_paths) do
                    push_dir(p)
                end
            end
        end
    end

    push_dir("/usr/share/pixmaps")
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

local function normalize_app_id(raw: string): string
    local s = raw:lower():gsub("^%s+", ""):gsub("%s+$", "")
    s = s:gsub("%.desktop$", "")
    return s
end

local function get_app_icon_index(): { [string]: string }
    if app_icon_index ~= nil then
        return app_icon_index
    end
    local idx: { [string]: string } = {}
    for _, entry in ipairs(apps.list()) do
        if entry.icon ~= "" then
            local id_key = normalize_app_id(entry.id)
            if id_key ~= "" and idx[id_key] == nil then
                idx[id_key] = entry.icon
            end
            local tail = id_key:match("%.([^%.]+)$")
            if tail ~= nil and tail ~= "" and idx[tail] == nil then
                idx[tail] = entry.icon
            end
            if entry.wm_class ~= "" then
                local wm_key = normalize_app_id(entry.wm_class)
                if wm_key ~= "" and idx[wm_key] == nil then
                    idx[wm_key] = entry.icon
                end
            end
            if entry.name ~= "" then
                local name_key = entry.name:lower()
                if idx[name_key] == nil then
                    idx[name_key] = entry.icon
                end
            end
        end
    end
    app_icon_index = idx
    return idx
end

local icons = {}

function icons.glyph(name: string): string
    return GLYPHS[name] or FALLBACK_GLYPH
end

function icons.font(filled: boolean?): string
    return if filled then fonts.icons_filled else fonts.icons
end

function icons.symbol(name: string, filled: boolean?): ui.IconGlyph
    return {
        glyph = icons.glyph(name),
        font = icons.font(filled),
    }
end

function icons.node(name: string, opts: IconNodeOptions?): ui.Node
    local o = opts or {}
    return ui.text(icons.glyph(name), {
        font = icons.font(o.filled),
        font_size = o.size or 20,
        color = o.color,
    })
end

function icons.resolve(icon_name: string?, extra_dir: string?): string?
    if icon_name == nil or icon_name == "" then
        return nil
    end

    local cache_key = if extra_dir ~= nil and extra_dir ~= ""
        then extra_dir .. "\0" .. icon_name
        else icon_name
    local cached = resolve_cache[cache_key]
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
        local candidates: { string } = { stem }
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

    if resolve_cache_count >= RESOLVE_CACHE_MAX then
        table.clear(resolve_cache)
        resolve_cache_count = 0
    end
    resolve_cache[cache_key] = if found ~= nil then found else false
    resolve_cache_count += 1
    return found
end

function icons.for_app(app_id: string?, explicit_icon: string?, extra_dir: string?): string?
    if explicit_icon ~= nil and explicit_icon ~= "" then
        local resolved = icons.resolve(explicit_icon, extra_dir)
        if resolved ~= nil then
            return resolved
        end
    end
    if app_id == nil or app_id == "" then
        return nil
    end
    local norm = normalize_app_id(app_id)
    local idx = get_app_icon_index()
    local mapped = idx[norm]
    if mapped == nil then
        local tail = norm:match("%.([^%.]+)$")
        if tail ~= nil then
            mapped = idx[tail]
        end
    end
    if mapped ~= nil then
        local resolved = icons.resolve(mapped, extra_dir)
        if resolved ~= nil then
            return resolved
        end
    end
    return icons.resolve(norm, extra_dir)
end

function icons.reset()
    table.clear(resolve_cache)
    resolve_cache_count = 0
    search_dirs_cache = nil
    app_icon_index = nil
end

return icons
