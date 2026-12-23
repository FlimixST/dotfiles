--!strict

local m3e = require("@hati/m3e")
local ui = require("@hati/ui")
local bar_icons = require("../icons")

local function util_btn(key: string, icon_svg: string, on_click: () -> ())
    return m3e.icon_button({
        key = key,
        icon = icon_svg,
        size = 24,
        icon_size = 16,
        variant = "standard",
        on_click = on_click,
    })
end

local utils_widget = {}

function utils_widget.create(ctx: any)
    return {
        render = function(_output_name: string?, _colors: any)
            return ui.row({ gap = 3, align = "center" }, {
                util_btn("bar_util_snip", bar_icons.screenshot, function()
                    ctx.states.toggle("region_selector_open", true)
                end),
                util_btn("bar_util_osk", bar_icons.keyboard, function()
                    ctx.states.toggle("osk_open")
                end),
                util_btn("bar_util_wall", bar_icons.wallpaper, function()
                    ctx.states.toggle("wallpaper_selector_open", true)
                end),
            })
        end,
    }
end

return utils_widget
