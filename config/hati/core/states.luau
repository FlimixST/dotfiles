--!strict

local state = require("@hati/state")
local time = require("@hati/time")

local toggles: { [string]: any } = {
    bar_open = state.signal(true),
    sidebar_right_open = state.signal(false),
    media_controls_open = state.signal(false),
    osd_volume_open = state.signal(false),
    osd_brightness_open = state.signal(false),
    osk_open = state.signal(false),
    overview_open = state.signal(false),
    region_selector_open = state.signal(false),
    search_open = state.signal(false),
    wallpaper_selector_open = state.signal(false),
}

local exclusive_overlays = {
    "sidebar_right_open",
    "media_controls_open",
    "overview_open",
    "wallpaper_selector_open",
    "search_open",
}

local states = {
    bar_open = toggles.bar_open,
    sidebar_right_open = toggles.sidebar_right_open,
    media_controls_open = toggles.media_controls_open,
    osd_volume_open = toggles.osd_volume_open,
    osd_brightness_open = toggles.osd_brightness_open,
    osk_open = toggles.osk_open,
    overview_open = toggles.overview_open,
    region_selector_open = toggles.region_selector_open,
    search_open = toggles.search_open,
    wallpaper_selector_open = toggles.wallpaper_selector_open,

    osd_indicator_type = state.signal("volume"),
    overview_initial_query = state.signal(""),
}

function states.close_overlays(except_name: string?)
    state.batch(function()
        for _, name in ipairs(exclusive_overlays) do
            if name ~= except_name then
                toggles[name]:set(false)
            end
        end
    end)
end

function states.open(name: string, exclusive: boolean?)
    local sig = toggles[name]
    if sig == nil then
        return
    end
    state.batch(function()
        if exclusive then
            states.close_overlays(name)
        end
        sig:set(true)
    end)
end

function states.close(name: string)
    local sig = toggles[name]
    if sig ~= nil then
        sig:set(false)
    end
end

function states.toggle(name: string, exclusive: boolean?)
    if name == "" or name == "none" then
        return
    end
    local sig = toggles[name]
    if sig == nil then
        return
    end
    local next_val = not sig:peek()
    state.batch(function()
        if next_val and exclusive then
            states.close_overlays(name)
        end
        sig:set(next_val)
    end)
end

local bar_refresh_timer: number? = nil

function states.refresh_bar()
    if not states.bar_open:peek() then
        return
    end
    states.bar_open:set(false)
    if bar_refresh_timer ~= nil then
        time.cancel(bar_refresh_timer)
    end
    bar_refresh_timer = time.after(200, function()
        bar_refresh_timer = nil
        states.bar_open:set(true)
    end)
end

return states
