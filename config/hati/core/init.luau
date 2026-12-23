--!strict

local state = require("@hati/state")
local ui = require("@hati/ui")
local wm = require("@hati/wm")

local dirs = require("./dirs")
local config = require("./config")
local persistent = require("./persistent")
local states = require("./states")
local color_utils = require("./color_utils")
local appearance = require("./appearance")
local clock = require("./clock")
local audio_mixer = require("./audio_mixer")
local media = require("./media")
local resources = require("./resources")
local wallpapers = require("./wallpapers")
local weather = require("./weather")
local fonts = require("./fonts")
local i18n = require("./i18n")
local icon_pack = require("./icon_pack")
local icons = require("./icons")
local panels = require("./panels")
local services = require("./services")
local hotkeys = require("./hotkeys")

local outputs_signal = state.signal(ui.outputs())

local core = {
    dirs = dirs,
    config = config,
    persistent = persistent,
    states = states,
    color_utils = color_utils,
    appearance = appearance,
    clock = clock,
    audio_mixer = audio_mixer,
    media = media,
    resources = resources,
    wallpapers = wallpapers,
    weather = weather,
    fonts = fonts,
    i18n = i18n,
    icon_pack = icon_pack,
    icons = icons,
    tr = i18n.tr,
    panels = panels,
    services = services,
    hotkeys = hotkeys,
    outputs = outputs_signal,
}

local initialized = false
local stop_focus_watch: (() -> ())? = nil

local function any_overlay_open(): boolean
    return states.overview_open:peek()
        or states.search_open:peek()
        or states.sidebar_right_open:peek()
        or states.media_controls_open:peek()
end

local function start_focus_watch()
    if stop_focus_watch ~= nil then
        stop_focus_watch()
        stop_focus_watch = nil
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
                cur_out = tostring(o.name or "")
                break
            end
        end
        local cur_win: string? = nil
        for _, w in ipairs(wins) do
            if w.focused then
                cur_win = tostring(w.id or "")
                break
            end
        end
        if ready and any_overlay_open() then
            if (cur_out ~= nil and last_out ~= nil and cur_out ~= last_out)
                or (cur_win ~= nil and cur_win ~= "" and cur_win ~= last_win)
            then
                states.close_overlays("wallpaper_selector_open")
            end
        end
        last_out = cur_out
        last_win = cur_win
        ready = true
    end)
end

function core.init()
    if initialized then
        return core
    end
    initialized = true
    dirs.init()
    persistent.init()
    config.init()
    i18n.init()
    appearance.init()
    clock.start()
    audio_mixer.start()
    media.start()
    resources.start()
    wallpapers.start()
    weather.start()
    outputs_signal:set(ui.outputs())
    ui.on_outputs_changed(function(list: { string })
        outputs_signal:set(list)
    end)
    start_focus_watch()
    return core
end

function core.start()
    core.init()
    panels.start_all(core)
    hotkeys.start(core)
    return core
end

function core.stop()
    if not initialized then
        return
    end
    hotkeys.stop()
    if stop_focus_watch ~= nil then
        stop_focus_watch()
        stop_focus_watch = nil
    end
    ui.on_outputs_changed(nil)
    panels.stop_all()
    weather.stop()
    wallpapers.stop()
    resources.stop()
    media.stop()
    audio_mixer.stop()
    clock.stop()
    appearance.stop()
    i18n.stop()
    config.stop()
    initialized = false
end

return core
