--!strict

local ui = require("@hati/ui")
local clock_popup = require("../clock_popup")
local popup_mod = require("../popup")
local anchor_mod = require("./anchor")

local clock_widget = {}

function clock_widget.create(ctx: any, popups: any)
    local popup_spec = clock_popup.spec()
    local boxes: { [string]: popup_mod.AnchorBox } = {}

    return {
        render = function(output_name: string?, colors: any)
            local snap = ctx.clock.now:get()
            local show_date = ctx.config.get("time.show_date") ~= false
            local out_key = output_name or "__default__"
            local key = "bar_clock_" .. out_key
            local box_ref, tracker = anchor_mod.tracker(boxes, out_key, key)

            local parts: { any } = { tracker }
            if show_date then
                parts[#parts + 1] = ui.text(snap.long_date, {
                    font = ctx.fonts.main,
                    font_size = 14,
                    color = colors.on_layer1,
                })
                parts[#parts + 1] = ui.box({
                    width = 3,
                    height = 3,
                    radius = 999,
                    background = colors.on_layer1_inactive,
                })
            end
            parts[#parts + 1] = ui.text(snap.time, {
                font = ctx.fonts.numbers,
                font_size = 14,
                color = colors.on_layer1,
            })

            return ui.row({
                key = key,
                gap = 6,
                padding_x = 4,
                align = "center",
                cursor = "pointer",
                on_hover = function(is_over: boolean)
                    popups.set_hover(popup_spec, is_over, output_name, box_ref)
                end,
            }, parts)
        end,
    }
end

return clock_widget
