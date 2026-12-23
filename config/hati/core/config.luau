--!strict

local state = require("@hati/state")

local dirs = require("./dirs")
local persistent = require("./persistent")

local function deep_copy(value: any): any
    if type(value) ~= "table" then
        return value
    end
    local out = {}
    for k, v in pairs(value) do
        out[k] = deep_copy(v)
    end
    return out
end

local defaults = {
    appearance = {
        fonts = {
            main = "Google Sans Flex",
            numbers = "Google Sans Flex",
            title = "Google Sans Flex",
        },
    },
    audio = {
        protection = {
            enable = false,
            max_allowed_increase = 10,
            max_allowed = 99,
        },
    },
    profile = {
        avatar_path = "",
        display_name = "",
    },
    apps = {
        terminal = "kitty -1",
    },
    background = {
        wallpaper_path = "",
        hide_when_fullscreen = true,
        wallpaper_animation = "random",
        show_blur = false,
        blur_radius = 1,
    },
    bar = {
        weather = {
            enable = true,
            city = "Comrat",
            use_uscs = false,
            fetch_interval = 10,
        },
        notifications = {
            show_unread_count = false,
        },
    },
    dock = {
        pinned_apps = { "org.kde.dolphin", "kitty" },
        ignored_app_regexes = {},
    },
    language = {
        ui = "auto",
    },
    osd = {
        timeout = 1000,
    },
    overview = {
        enable = true,
        scale = 0.18,
        rows = 2,
        columns = 5,
    },
    sidebar = {
        corner_open = {
            enable = true,
            value_scroll = true,
            clickless = false,
            width = 250,
            height = 5,
            bottom_left_action = "none",
            bottom_right_action = "sidebar_right_open",
        },
    },
    time = {
        format = "%I:%M %p",
        show_date = true,
        short_date_format = "%d/%m",
        date_with_year_format = "%d/%m/%Y",
        date_format = "%a, %d/%m",
        second_precision = false,
    },
    wallpaper_selector = {
        user_path = "",
        columns = 4,
        close_after_selection = true,
        sort_mode = "time",
    },
}

local PERSISTED_PATHS: { [string]: string } = {
    ["background.wallpaper_path"] = "wallpaper_path",
    ["wallpaper_selector.sort_mode"] = "wallpaper_sort_mode",
    ["dock.pinned_apps"] = "dock_pinned_apps",
}

local options_signal = state.signal(deep_copy(defaults))
local ready_signal = state.signal(false)

local config = {
    defaults = defaults,
    options = options_signal,
    ready = ready_signal,
}

local function set_in_table(root: { [string]: any }, path: string, value: any)
    local keys: { string } = {}
    for segment in path:gmatch("[^%.]+") do
        keys[#keys + 1] = segment
    end
    if #keys == 0 then
        return
    end
    local node: any = root
    for i = 1, #keys - 1 do
        local key = keys[i]
        if type(node[key]) ~= "table" then
            node[key] = {}
        end
        node = node[key]
    end
    node[keys[#keys]] = value
end

local function load_persisted_state()
    local next_cfg = deep_copy(defaults)
    local pdata = persistent.data:peek()

    if type(pdata.wallpaper_path) == "string" and pdata.wallpaper_path ~= "" then
        next_cfg.background.wallpaper_path = pdata.wallpaper_path
    end
    if type(pdata.wallpaper_sort_mode) == "string" and pdata.wallpaper_sort_mode ~= "" then
        next_cfg.wallpaper_selector.sort_mode = pdata.wallpaper_sort_mode
    end
    if type(pdata.dock_pinned_apps) == "table" then
        next_cfg.dock.pinned_apps = deep_copy(pdata.dock_pinned_apps)
    end

    options_signal:set(next_cfg)
    ready_signal:set(true)
end

function config.reload(): boolean
    load_persisted_state()
    return true
end

function config.get(path: string?): any
    local current: any = options_signal:get()
    if path == nil or path == "" then
        return current
    end
    for segment in path:gmatch("[^%.]+") do
        if type(current) ~= "table" then
            return nil
        end
        current = current[segment]
    end
    return current
end

function config.peek(path: string?): any
    local current: any = options_signal:peek()
    if path == nil or path == "" then
        return current
    end
    for segment in path:gmatch("[^%.]+") do
        if type(current) ~= "table" then
            return nil
        end
        current = current[segment]
    end
    return current
end

function config.set(path: string, value: any)
    local next_cfg = deep_copy(options_signal:peek())
    set_in_table(next_cfg, path, value)
    options_signal:set(next_cfg)
    local pkey = PERSISTED_PATHS[path]
    if pkey ~= nil then
        persistent.set(pkey, value)
    end
end

function config.init()
    dirs.init()
    load_persisted_state()
end

function config.stop() end

return config
