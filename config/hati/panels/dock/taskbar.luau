--!strict

local apps = require("@hati/apps")
local state = require("@hati/state")
local wm = require("@hati/wm")

local config = require("../../config")
local store = require("../../lib/store")
local icons = require("../../theme/icons")

export type DockEntry = {
    app_id: string,
    label: string,
    pinned: boolean,
    active: boolean,
    windows: { wm.WindowInfo },
    desktop: apps.AppEntry?,
    icon_path: string?,
}

export type DockSnapshot = {
    pinned: { DockEntry },
    active: { DockEntry },
}

export type Taskbar = {
    entries: state.ReadonlySignal<DockSnapshot>,
    toggle_pin: (app_id: string) -> (),
    launch: (entry: DockEntry) -> (),
    focus_or_launch: (entry: DockEntry) -> (),
}

local function normalize_id(id: string?): string
    if id == nil then
        return ""
    end
    return (id:lower():gsub("%.desktop$", ""))
end

local function exec_basename(exec_str: string?): string
    if exec_str == nil or exec_str == "" then
        return ""
    end
    local cmd = exec_str:match('^"([^"]+)"') or exec_str:match("^([^%s]+)") or ""
    local base = cmd:match("([^/]+)$") or cmd
    return base:lower()
end

local function find_desktop_entry(app_id: string, app_list: { apps.AppEntry }): apps.AppEntry?
    local needle = normalize_id(app_id)
    if needle == "" then
        return nil
    end
    local needle_tail = needle:match("([^%.]+)$") or needle
    local partial: apps.AppEntry? = nil

    for _, entry in ipairs(app_list) do
        local eid = normalize_id(entry.id)
        local wm_class = normalize_id(entry.wm_class)
        if eid == needle or (wm_class ~= "" and wm_class == needle) then
            return entry
        end
        local eid_tail = eid:match("([^%.]+)$") or eid
        if eid_tail == needle or eid_tail == needle_tail then
            return entry
        end
        if partial == nil then
            local bin = exec_basename(entry.exec)
            local name_low = entry.name:lower()
            if bin == needle or bin == needle_tail or name_low == needle or eid:find(needle, 1, true) ~= nil then
                partial = entry
            end
        end
    end
    return partial
end

local function resolve_entry_icon(raw_id: string, desktop: apps.AppEntry?, win_icon: string?): string?
    local explicit: string? = if win_icon ~= nil and win_icon ~= ""
        then win_icon
        elseif desktop ~= nil and desktop.icon ~= "" then desktop.icon
        else nil
    return icons.for_app(raw_id, explicit)
end

local function is_ignored(app_id: string, patterns: { string }): boolean
    local low = app_id:lower()
    for _, pat in ipairs(patterns) do
        if pat ~= "" then
            local ok, matched = pcall(string.find, low, pat:lower())
            if ok and matched ~= nil then
                return true
            end
        end
    end
    return false
end

local taskbar = {}

function taskbar.create(): Taskbar
    local app_list_cache = apps.list()
    local last_focused_index: { [string]: number } = {}

    local entries_signal = state.computed(function(): DockSnapshot
        local pinned_ids = store.dock_pinned:get()
        local ignored = config.dock.ignored_app_patterns
        local open_windows = wm.windows:get()

        local by_key: { [string]: DockEntry } = {}
        local pinned_list: { DockEntry } = {}
        local active_list: { DockEntry } = {}

        for _, raw_id in ipairs(pinned_ids) do
            local key = normalize_id(raw_id)
            if key ~= "" and by_key[key] == nil then
                local desktop = find_desktop_entry(raw_id, app_list_cache)
                local entry: DockEntry = {
                    app_id = raw_id,
                    label = if desktop ~= nil and desktop.name ~= "" then desktop.name else raw_id,
                    pinned = true,
                    active = false,
                    windows = {},
                    desktop = desktop,
                    icon_path = resolve_entry_icon(raw_id, desktop, nil),
                }
                by_key[key] = entry
                pinned_list[#pinned_list + 1] = entry
            end
        end

        for _, win in ipairs(open_windows) do
            local raw_id = win.app_id
            if raw_id ~= "" and not is_ignored(raw_id, ignored) then
                local key = normalize_id(raw_id)
                local entry = by_key[key]
                if entry == nil then
                    local desktop = find_desktop_entry(raw_id, app_list_cache)
                    entry = {
                        app_id = raw_id,
                        label = if desktop ~= nil and desktop.name ~= "" then desktop.name else raw_id,
                        pinned = false,
                        active = false,
                        windows = {},
                        desktop = desktop,
                        icon_path = resolve_entry_icon(raw_id, desktop, win.icon),
                    }
                    by_key[key] = entry
                    active_list[#active_list + 1] = entry
                end
                entry.windows[#entry.windows + 1] = win
                if win.focused then
                    entry.active = true
                end
            end
        end

        return {
            pinned = pinned_list,
            active = active_list,
        }
    end)

    local function toggle_pin(app_id: string)
        local target = normalize_id(app_id)
        local pinned_ids = store.dock_pinned:peek()
        local next_ids: { string } = {}
        local removed = false
        for _, id in ipairs(pinned_ids) do
            if normalize_id(id) == target then
                removed = true
            else
                next_ids[#next_ids + 1] = id
            end
        end
        if not removed then
            next_ids[#next_ids + 1] = app_id
        end
        store.set_dock_pinned(next_ids)
    end

    local function launch(entry: DockEntry)
        if entry.desktop ~= nil then
            apps.launch(entry.desktop)
        else
            apps.launch(entry.app_id)
        end
    end

    local function focus_or_launch(entry: DockEntry)
        local count = #entry.windows
        if count == 0 then
            launch(entry)
            return
        end
        local key = normalize_id(entry.app_id)
        local next_idx = ((last_focused_index[key] or 0) % count) + 1
        last_focused_index[key] = next_idx
        local target = entry.windows[next_idx]
        if target ~= nil and target.id ~= "" then
            wm.focus_window(target.id)
        end
    end

    return {
        entries = entries_signal,
        toggle_pin = toggle_pin,
        launch = launch,
        focus_or_launch = focus_or_launch,
    }
end

return taskbar
