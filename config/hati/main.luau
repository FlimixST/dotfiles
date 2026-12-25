--!strict

local audio = require("@hati/audio")
local mpris = require("@hati/mpris")
local notifications = require("@hati/notifications")
local sysinfo = require("@hati/sysinfo")

local store = require("./lib/store")
local theme = require("./theme")
local clock = require("./services/clock")
local hotkeys = require("./services/hotkeys")
local shell_state = require("./services/shell_state")
local wallpapers = require("./services/wallpapers")
local weather = require("./services/weather")

local background = require("./panels/background")
local bar = require("./panels/bar")
local dock = require("./panels/dock")
local media_controls = require("./panels/media_controls")
local notification_popups = require("./panels/notifications")
local osd = require("./panels/osd")
local osk = require("./panels/osk")
local overview = require("./panels/overview")
local region_selector = require("./panels/region_selector")
local screen_corners = require("./panels/screen_corners")
local screencast_picker = require("./panels/screencast_picker")
local sidebar_right = require("./panels/sidebar_right")
local wallpaper_selector = require("./panels/wallpaper_selector")

export type Panel = {
    name: string,
    start: () -> (() -> ())?,
}

local panels: { Panel } = {
    background,
    bar,
    dock,
    media_controls,
    notification_popups,
    osd,
    osk,
    overview,
    region_selector,
    screen_corners,
    screencast_picker,
    sidebar_right,
    wallpaper_selector,
}

local cleanups: { () -> () } = {}

local function start_all()
    store.init()
    theme.init()
    shell_state.start()
    audio.mixer.start()
    mpris.start()
    -- TODO(hati): hot-reload drops org.freedesktop.Notifications on D-Bus until notifications.start() re-owns the bus name.
    local notif_ok, notif_err = notifications.start()
    if not notif_ok and notif_err ~= nil then
        print("[hati] notifications start failed: " .. tostring(notif_err))
    end
    sysinfo.start()
    clock.start()
    wallpapers.start()
    weather.start()

    for _, panel in ipairs(panels) do
        local ok, cleanup = pcall(panel.start)
        if not ok then
            print("[hati] panel start failed (" .. panel.name .. "): " .. tostring(cleanup))
        elseif type(cleanup) == "function" then
            cleanups[#cleanups + 1] = cleanup
        end
    end

    hotkeys.start()
end

local function stop_all()
    hotkeys.stop()
    for i = #cleanups, 1, -1 do
        pcall(cleanups[i])
    end
    table.clear(cleanups)
    weather.stop()
    wallpapers.stop()
    clock.stop()
    sysinfo.stop()
    mpris.stop()
    audio.mixer.stop()
    shell_state.stop()
    theme.stop()
    store.stop()
end

start_all()

return {
    stop = stop_all,
}
