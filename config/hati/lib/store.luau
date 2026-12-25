--!strict

local fs = require("@hati/fs")
local json = require("@hati/json")
local state = require("@hati/state")
local time = require("@hati/time")

local config = require("../config")
local paths = require("./paths")

local WRITE_DEBOUNCE_MS = 100

local function copy_list(list: { string }): { string }
    local out: { string } = {}
    for i, item in ipairs(list) do
        out[i] = item
    end
    return out
end

local wallpaper_path_sig = state.signal("")
local wallpaper_sort_sig = state.signal(config.wallpaper_selector.default_sort)
local dock_pinned_sig = state.signal(copy_list(config.dock.default_pinned))

local save_timer: number? = nil
local dirty = false

local function write_now()
    dirty = false
    if save_timer ~= nil then
        time.cancel(save_timer)
        save_timer = nil
    end
    paths.ensure_dir(paths.shell_state)
    local payload = {
        wallpaper_path = wallpaper_path_sig:peek(),
        wallpaper_sort_mode = wallpaper_sort_sig:peek(),
        dock_pinned_apps = dock_pinned_sig:peek(),
    }
    local ok, encoded = pcall(json.encode, payload)
    if ok and type(encoded) == "string" then
        fs.write(paths.state_file, encoded)
    end
end

local function schedule_write()
    dirty = true
    if save_timer ~= nil then
        time.cancel(save_timer)
    end
    save_timer = time.after(WRITE_DEBOUNCE_MS, function()
        save_timer = nil
        write_now()
    end)
end

local store = {
    wallpaper_path = wallpaper_path_sig,
    wallpaper_sort = wallpaper_sort_sig,
    dock_pinned = dock_pinned_sig,
}

function store.set_wallpaper_path(path: string)
    if wallpaper_path_sig:peek() == path then
        return
    end
    wallpaper_path_sig:set(path)
    schedule_write()
end

function store.set_wallpaper_sort(mode: string)
    if wallpaper_sort_sig:peek() == mode then
        return
    end
    wallpaper_sort_sig:set(mode)
    schedule_write()
end

function store.set_dock_pinned(apps: { string })
    dock_pinned_sig:set(copy_list(apps))
    schedule_write()
end

function store.init()
    paths.init()
    local raw = fs.read(paths.state_file)
    if raw == nil or raw == "" then
        return
    end
    local ok, parsed = pcall(json.decode, raw)
    if not ok or type(parsed) ~= "table" then
        return
    end
    local tbl = parsed :: { [string]: any }
    if type(tbl.wallpaper_path) == "string" and tbl.wallpaper_path ~= "" then
        wallpaper_path_sig:set(tbl.wallpaper_path)
    end
    if type(tbl.wallpaper_sort_mode) == "string" and tbl.wallpaper_sort_mode ~= "" then
        wallpaper_sort_sig:set(tbl.wallpaper_sort_mode)
    end
    if type(tbl.dock_pinned_apps) == "table" then
        local pinned: { string } = {}
        for _, v in ipairs(tbl.dock_pinned_apps) do
            if type(v) == "string" and v ~= "" then
                pinned[#pinned + 1] = v
            end
        end
        dock_pinned_sig:set(pinned)
    end
end

function store.flush()
    if dirty then
        write_now()
    end
end

function store.stop()
    if save_timer ~= nil then
        time.cancel(save_timer)
        save_timer = nil
    end
    if dirty then
        write_now()
    end
end

return store
