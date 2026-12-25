--!strict

local ui = require("@hati/ui")
local bar_icons = require("../icons")
local popup_mod = require("../popup")
local weather_popup = require("../weather_popup")
local anchor_mod = require("./anchor")

local weather_widget = {}

function weather_widget.create(ctx: any, popups: any)
    local popup_spec = weather_popup.spec()
    local boxes: { [string]: popup_mod.AnchorBox } = {}

    return {
        render = function(output_name: string?, colors: any)
            local w = ctx.weather.data:get()
            local out_key = output_name or "__default__"
            local key = "bar_weather_" .. out_key
            local box_ref, tracker = anchor_mod.tracker(boxes, out_key, key)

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
                    ctx.weather.refresh()
                end,
            }, {
                tracker,
                ui.icon(bar_icons.weather_for_code(w.w_code), {
                    size = 16,
                    color = colors.on_layer1,
                }),
                ui.text(w.temp, {
                    font = ctx.fonts.numbers,
                    font_size = 14,
                    color = colors.on_layer1,
                }),
            })
        end,
    }
end

return weather_widget
