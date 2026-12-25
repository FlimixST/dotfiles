--!strict

local ui = require("@hati/ui")

local wm_helpers = require("../../../lib/wm_helpers")
local weather_svc = require("../../../services/weather")
local theme = require("../../../theme")
local fonts = require("../../../theme/fonts")
local icons = require("../../../theme/icons")

local popup_mod = require("../popup")
local weather_popup = require("../popups/weather")
local anchor_mod = require("./anchor")

local weather_widget = {}

function weather_widget.create(popups: popup_mod.PopupManager)
    local popup_spec = weather_popup.spec()
    local boxes: { [string]: popup_mod.AnchorBox } = {}

    return {
        render = function(output_name: string?, colors: theme.Palette): ui.Node
            local w = weather_svc.data:get()
            local out_key = output_name or "__default__"
            local key = wm_helpers.output_key(out_key, "bar_weather")
            local box_ref, tracker = anchor_mod.tracker(boxes, out_key, key)
            local icon_name, icon_filled = weather_popup.icon_for_code(w.w_code)

            return ui.row({
                key = key,
                gap = 6,
                padding_x = 4,
                align = "center",
                cursor = "pointer",
                on_hover = function(is_over: boolean)
                    popups.set_hover(popup_spec, is_over, output_name, box_ref)
                end,
                on_right_click = function()
                    weather_svc.refresh()
                end,
            }, {
                tracker,
                icons.node(icon_name, {
                    size = 17,
                    color = colors.on_layer1,
                    filled = icon_filled,
                }),
                ui.text(w.temp, {
                    font = fonts.numbers,
                    font_size = 14,
                    color = colors.on_layer1,
                }),
            })
        end,
    }
end

return weather_widget
