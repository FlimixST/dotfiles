--!strict

local m3e = require("@hati/m3e")
local ui = require("@hati/ui")

local wm_helpers = require("../../../lib/wm_helpers")
local shell_state = require("../../../services/shell_state")
local theme = require("../../../theme")
local icons = require("../../../theme/icons")

local function util_btn(key: string, icon_name: string, on_click: () -> ()): ui.Node
    return m3e.icon_button({
        key = key,
        glyph = icons.glyph(icon_name),
        font = icons.font(),
        size = 24,
        icon_size = 21,
        variant = "standard",
        on_click = on_click,
    })
end

local utils_widget = {}

function utils_widget.create()
    return {
        render = function(output_name: string?, _colors: theme.Palette): ui.Node
            local out_key = output_name or "__default__"
            return ui.row({ gap = 3, align = "center" }, {
                util_btn(wm_helpers.output_key(out_key, "bar_util_snip"), "crop", function()
                    shell_state.toggle("region_selector", true)
                end),
                util_btn(wm_helpers.output_key(out_key, "bar_util_osk"), "keyboard", function()
                    shell_state.toggle("osk")
                end),
                util_btn(wm_helpers.output_key(out_key, "bar_util_wall"), "wallpaper", function()
                    shell_state.toggle("wallpaper_selector", true)
                end),
            })
        end,
    }
end

return utils_widget
