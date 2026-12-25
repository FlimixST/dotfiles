--!strict

local state = require("@hati/state")
local ui = require("@hati/ui")
local wm = require("@hati/wm")

export type OverlayName =
    "bar"
    | "sidebar_right"
    | "media_controls"
    | "osd_volume"
    | "osd_brightness"
    | "osk"
    | "overview"
    | "region_selector"
    | "wallpaper_selector"

local toggles: { [OverlayName]: state.Signal<boolean> } = {
    bar = state.signal(true),
    sidebar_right = state.signal(false),
    media_controls = state.signal(false),
    osd_volume = state.signal(false),
    osd_brightness = state.signal(false),
    osk = state.signal(false),
    overview = state.signal(false),
    region_selector = state.signal(false),
    wallpaper_selector = state.signal(false),
}

local EXCLUSIVE_OVERLAYS: { OverlayName } = {
    "sidebar_right",
    "media_controls",
    "overview",
    "wallpaper_selector",
}

local outputs_sig = state.signal(ui.outputs())
local overview_initial_query_sig = state.signal("")
local stop_focus_watch: (() -> ())? = nil

local shell_state = {
    bar = toggles.bar,
    sidebar_right = toggles.sidebar_right,
    media_controls = toggles.media_controls,
    osd_volume = toggles.osd_volume,
    osd_brightness = toggles.osd_brightness,
    osk = toggles.osk,
    overview = toggles.overview,
    region_selector = toggles.region_selector,
    wallpaper_selector = toggles.wallpaper_selector,

    outputs = outputs_sig,
    overview_initial_query = overview_initial_query_sig,
}

local function resolve_toggle(name: string): state.Signal<boolean>?
    return (toggles :: { [string]: state.Signal<boolean> })[name]
end

local function any_dismissible_open(): boolean
    return toggles.overview:peek()
        or toggles.sidebar_right:peek()
        or toggles.media_controls:peek()
end

function shell_state.close_overlays(except_name: OverlayName?)
    state.batch(function()
        for _, name in ipairs(EXCLUSIVE_OVERLAYS) do
            if name ~= except_name then
                toggles[name]:set(false)
            end
        end
    end)
end

function shell_state.open(name: string, exclusive: boolean?)
    local sig = resolve_toggle(name)
    if sig == nil then
        return
    end
    state.batch(function()
        if exclusive then
            shell_state.close_overlays(name :: OverlayName)
        end
        sig:set(true)
    end)
end

function shell_state.close(name: string)
    local sig = resolve_toggle(name)
    if sig ~= nil then
        sig:set(false)
    end
end

function shell_state.toggle(name: string, exclusive: boolean?)
    if name == "" or name == "none" then
        return
    end
    local sig = resolve_toggle(name)
    if sig == nil then
        return
    end
    local next_val = not sig:peek()
    state.batch(function()
        if next_val and exclusive then
            shell_state.close_overlays(name :: OverlayName)
        end
        sig:set(next_val)
    end)
end

function shell_state.start()
    outputs_sig:set(ui.outputs())
    ui.on_outputs_changed(function(list: { string })
        outputs_sig:set(list)
    end)

    if stop_focus_watch ~= nil then
        stop_focus_watch()
    end
    local last_out: string? = nil
    local last_win: string? = nil
    local ready = false
    stop_focus_watch = state.effect(function()
        local outs = wm.outputs:get()
        local wins = wm.windows:get()
        local cur_out: string? = nil
        for _, o in ipairs(outs) do
            if o.focused then
                cur_out = o.name
                break
            end
        end
        local cur_win: string? = nil
        for _, w in ipairs(wins) do
            if w.focused then
                cur_win = w.id
                break
            end
        end
        if ready and any_dismissible_open() then
            if (cur_out ~= nil and last_out ~= nil and cur_out ~= last_out)
                or (cur_win ~= nil and cur_win ~= "" and cur_win ~= last_win)
            then
                shell_state.close_overlays("wallpaper_selector")
            end
        end
        last_out = cur_out
        last_win = cur_win
        ready = true
        return nil
    end)
end

function shell_state.stop()
    if stop_focus_watch ~= nil then
        stop_focus_watch()
        stop_focus_watch = nil
    end
    ui.on_outputs_changed(nil)
end

return shell_state
