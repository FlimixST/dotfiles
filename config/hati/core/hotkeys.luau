--!strict

local hotkeys = require("@hati/hotkeys")

local M = {}

local handles: { hotkeys.HotkeyHandle } = {}

local function register(opts: hotkeys.RegisterOptions)
    handles[#handles + 1] = hotkeys.register(opts)
end

function M.start(shell: any)
    M.stop()

    register({
        id = "overviewToggle",
        key = "Super_L",
        app_id = "hati",
        description = "Toggle overview and search",
        on_press = function()
            shell.states.overview_initial_query:set("")
            shell.states.toggle("overview_open", true)
        end,
    })

    register({
        id = "overviewClipboardToggle",
        key = "Super+V",
        app_id = "hati",
        description = "Toggle clipboard history",
        on_press = function()
            if shell.states.overview_open:peek() and shell.states.overview_initial_query:peek() == ";" then
                shell.states.overview_initial_query:set("")
                shell.states.close("overview_open")
            else
                shell.states.overview_initial_query:set(";")
                shell.states.open("overview_open", true)
            end
        end,
    })

    register({
        id = "sidebarRightToggle",
        key = "Super+I",
        app_id = "hati",
        description = "Toggle right sidebar",
        on_press = function()
            shell.states.toggle("sidebar_right_open", true)
        end,
    })

    register({
        id = "regionScreenshot",
        key = "Home",
        app_id = "hati",
        description = "Toggle region screenshot",
        on_press = function()
            shell.states.toggle("region_selector_open", true)
        end,
    })

    register({
        id = "wallpaperSelectorToggle",
        key = "Super+Ctrl+T",
        app_id = "hati",
        description = "Toggle wallpaper selector",
        on_press = function()
            shell.states.toggle("wallpaper_selector_open", true)
        end,
    })

    register({
        id = "mediaControlsToggle",
        key = "Super+Shift+M",
        app_id = "hati",
        description = "Toggle media controls",
        on_press = function()
            shell.states.toggle("media_controls_open", true)
        end,
    })

    register({
        id = "oskToggle",
        key = "Super+Shift+K",
        app_id = "hati",
        description = "Toggle on-screen keyboard",
        on_press = function()
            shell.states.toggle("osk_open", false)
        end,
    })
end

function M.stop()
    for _, h in ipairs(handles) do
        h.unbind()
    end
    table.clear(handles)
end

return M
