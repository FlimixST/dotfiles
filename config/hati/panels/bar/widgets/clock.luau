--!strict

local ui = require("@hati/ui")

local config = require("../../../config")
local wm_helpers = require("../../../lib/wm_helpers")
local clock_svc = require("../../../services/clock")
local theme = require("../../../theme")
local fonts = require("../../../theme/fonts")

local popup_mod = require("../popup")
local clock_popup = require("../popups/clock")
local anchor_mod = require("./anchor")

local clock_widget = {}

function clock_widget.create(popups: popup_mod.PopupManager)
    local popup_spec = clock_popup.spec()
    local boxes: { [string]: popup_mod.AnchorBox } = {}

    return {
        render = function(output_name: string?, colors: theme.Palette): ui.Node
            local snap = clock_svc.now:get()
            local out_key = output_name or "__default__"
            local key = wm_helpers.output_key(out_key, "bar_clock")
            local box_ref, tracker = anchor_mod.tracker(boxes, out_key, key)

            local parts: { ui.Node } = { tracker }
            if config.time.show_date then
                parts[#parts + 1] = ui.text(snap.date, {
                    font = fonts.main,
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
                font = fonts.numbers,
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
