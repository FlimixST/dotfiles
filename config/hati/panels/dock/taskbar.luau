--!strict

local state = require("@hati/state")

export type DockEntry = {
    app_id: string,
    label: string,
    pinned: boolean,
    active: boolean,
    windows: { any },
    desktop: any?,
    icon_path: string?,
}

local function normalize_id(id: string?): string
    if id == nil then
        return ""
    end
    return id:lower():gsub("%.desktop$", "")
end

local function exec_basename(exec_str: string?): string
    if exec_str == nil or exec_str == "" then
        return ""
    end
    local cmd = exec_str:match("^\"([^\"]+)\"") or exec_str:match("^([^%s]+)") or ""
    local base = cmd:match("([^/]+)$") or cmd
    return base:lower()
end

local function find_desktop_entry(app_id: string, app_list: { any }): any?
    local needle = normalize_id(app_id)
    if needle == "" then
        return nil
    end
    local needle_tail = needle:match("([^%.]+)$") or needle
    local partial: any = nil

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
            local name_low = (entry.name or ""):lower()
            if bin == needle or bin == needle_tail or name_low == needle or eid:find(needle, 1, true) ~= nil then
                partial = entry
            end
        end
    end
    return partial
end

local function resolve_entry_icon(ctx: any, raw_id: string, desktop: any?, win_icon: string?): string?
    if win_icon ~= nil and win_icon ~= "" then
        local found = ctx.icons.resolve(win_icon)
        if found ~= nil then
            return found
        end
    end
    if desktop ~= nil and type(desktop.icon) == "string" and desktop.icon ~= "" then
        local found = ctx.icons.resolve(desktop.icon)
        if found ~= nil then
            return found
        end
    end
    local found = ctx.icons.resolve(raw_id)
    if found ~= nil then
        return found
    end
    local tail = normalize_id(raw_id):match("([^%.]+)$")
    if tail ~= nil and tail ~= raw_id then
        return ctx.icons.resolve(tail)
    end
    return nil
end

local function is_ignored(app_id: string, patterns: { string }): boolean
    local low = app_id:lower()
    for _, pat in ipairs(patterns) do
        if type(pat) == "string" and pat ~= "" then
            local ok, matched = pcall(string.find, low, pat:lower())
            if ok and matched ~= nil then
                return true
            end
        end
    end
    return false
end

local taskbar = {}

function taskbar.create(ctx: any)
    local wm = ctx.services.wm()
    local apps_mod = ctx.services.apps()
    local app_list_cache: { any } = apps_mod.list()
    local last_focused_index: { [string]: number } = {}

    local entries_signal = state.computed(function(): { pinned: { DockEntry }, active: { DockEntry } }
        local cfg = ctx.config.options:get()
        local pinned_ids: { string } = cfg.dock.pinned_apps or {}
        local ignored: { string } = cfg.dock.ignored_app_regexes or {}
        local open_windows = wm.windows:get() or {}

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
                    icon_path = resolve_entry_icon(ctx, raw_id, desktop, nil),
                }
                by_key[key] = entry
                pinned_list[#pinned_list + 1] = entry
            end
        end

        for _, win in ipairs(open_windows) do
            local raw_id = win.app_id or ""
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
                        icon_path = resolve_entry_icon(ctx, raw_id, desktop, win.icon),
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

    local api = {
        entries = entries_signal,
    }

    function api.refresh_apps()
        app_list_cache = apps_mod.refresh()
    end

    function api.is_pinned(app_id: string): boolean
        local target = normalize_id(app_id)
        local pinned_ids = ctx.config.peek("dock.pinned_apps") or {}
        for _, id in ipairs(pinned_ids) do
            if normalize_id(id) == target then
                return true
            end
        end
        return false
    end

    function api.toggle_pin(app_id: string)
        local target = normalize_id(app_id)
        local pinned_ids = ctx.config.peek("dock.pinned_apps") or {}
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
        ctx.config.set("dock.pinned_apps", next_ids)
    end

    function api.launch(entry: DockEntry)
        if entry.desktop ~= nil then
            apps_mod.launch(entry.desktop)
        else
            apps_mod.launch(entry.app_id)
        end
    end

    function api.focus_or_launch(entry: DockEntry)
        local count = #entry.windows
        if count == 0 then
            api.launch(entry)
            return
        end
        local key = normalize_id(entry.app_id)
        local next_idx = ((last_focused_index[key] or 0) % count) + 1
        last_focused_index[key] = next_idx
        local target = entry.windows[next_idx]
        if target ~= nil and target.id ~= nil then
            wm.focus_window(target.id)
        end
    end

    function api.close_all(entry: DockEntry)
        for _, win in ipairs(entry.windows) do
            if win.id ~= nil then
                wm.close_window(win.id)
            end
        end
    end

    function api.move_all_to_workspace(entry: DockEntry, workspace_id: number)
        for _, win in ipairs(entry.windows) do
            if win.id ~= nil then
                wm.move_window(win.id, workspace_id)
            end
        end
    end

    function api.find_entry(app_id: string): DockEntry?
        local target = normalize_id(app_id)
        local snapshot = entries_signal:peek()
        for _, e in ipairs(snapshot.pinned) do
            if normalize_id(e.app_id) == target then
                return e
            end
        end
        for _, e in ipairs(snapshot.active) do
            if normalize_id(e.app_id) == target then
                return e
            end
        end
        return nil
    end

    return api
end

return taskbar
