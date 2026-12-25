--!strict

local hotkeys = require("@hati/hotkeys")

local config = require("../config")
local shell_state = require("./shell_state")

local handles: { hotkeys.HotkeyHandle } = {}

local function register(id: string, key: string, description: string, on_press: () -> ())
    if key == "" then
        return
    end
    handles[#handles + 1] = hotkeys.register({
        id = id,
        key = key,
        app_id = "hati",
        description = description,
        on_press = on_press,
    })
end

local M = {}

function M.start()
    M.stop()
    local keys = config.hotkeys

    register("overviewToggle", keys.overview, "Toggle overview and search", function()
        shell_state.overview_initial_query:set("")
        shell_state.toggle("overview", true)
    end)

    register("overviewClipboardToggle", keys.clipboard, "Toggle clipboard history", function()
        if shell_state.overview:peek() and shell_state.overview_initial_query:peek() == ";" then
            shell_state.overview_initial_query:set("")
            shell_state.close("overview")
        else
            shell_state.overview_initial_query:set(";")
            shell_state.open("overview", true)
        end
    end)

    register("sidebarRightToggle", keys.sidebar, "Toggle right sidebar", function()
        shell_state.toggle("sidebar_right", true)
    end)

    register("regionScreenshot", keys.screenshot, "Toggle region screenshot", function()
        shell_state.toggle("region_selector", true)
    end)

    register("wallpaperSelectorToggle", keys.wallpaper, "Toggle wallpaper selector", function()
        shell_state.toggle("wallpaper_selector", true)
    end)

    register("mediaControlsToggle", keys.media, "Toggle media controls", function()
        shell_state.toggle("media_controls", true)
    end)

    register("oskToggle", keys.osk, "Toggle on-screen keyboard", function()
        shell_state.toggle("osk", false)
    end)
end

function M.stop()
    for _, h in ipairs(handles) do
        h.unbind()
    end
    table.clear(handles)
end

return M
