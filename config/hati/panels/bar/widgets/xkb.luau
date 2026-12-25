--!strict

local ui = require("@hati/ui")
local wm = require("@hati/wm")

local wm_helpers = require("../../../lib/wm_helpers")
local theme = require("../../../theme")
local fonts = require("../../../theme/fonts")

local WIDGET_W = 28
local WIDGET_H = 24
local SLIDE_PX = 10

local function short_layout_name(kb: wm.KeyboardInfo): string
    if #kb.layouts == 0 then
        return ""
    end
    local idx = kb.current + 1
    local raw = kb.layouts[idx] or kb.layouts[1] or ""
    if raw == "" then
        return ""
    end
    local low = raw:lower()
    if low:find("russian", 1, true) ~= nil then
        return "RU"
    elseif low:find("english", 1, true) ~= nil then
        return "EN"
    elseif low:find("ukrainian", 1, true) ~= nil then
        return "UK"
    elseif low:find("german", 1, true) ~= nil then
        return "DE"
    elseif low:find("french", 1, true) ~= nil then
        return "FR"
    end
    return raw:sub(1, 2):upper()
end

local xkb = {}

function xkb.create()
    local cur_code = ""
    local prev_code = ""
    local gen = 0

    return {
        render = function(output_name: string?, colors: theme.Palette): ui.Node?
            local code = short_layout_name(wm.keyboard:get())
            if code == "" then
                return nil
            end

            if cur_code == "" then
                cur_code = code
            elseif code ~= cur_code then
                prev_code = cur_code
                cur_code = code
                gen += 1
            end

            local out_key = output_name or "__default__"
            local s_gen = ui.spring(
                wm_helpers.output_key(out_key, "bar_xkb_gen"),
                gen,
                { stiffness = 420, damping = 0.9 }
            )
            local t = math.clamp(1 - (gen - s_gen), 0, 1)
            local animating = prev_code ~= "" and prev_code ~= cur_code and t < 0.99

            local layers: { ui.Node } = {}
            if animating then
                local out_a = (1 - t) * (1 - t)
                local out_dy = math.floor(-SLIDE_PX * t + 0.5)
                if out_a > 0.01 then
                    layers[#layers + 1] = ui.box({
                        position = "absolute",
                        left = 0,
                        top = out_dy,
                        width = WIDGET_W,
                        height = WIDGET_H,
                        justify = "center",
                        align = "center",
                    }, {
                        ui.text(prev_code, {
                            font = fonts.medium,
                            font_size = theme.font_sizes.smallie,
                            color = ui.with_alpha(colors.on_layer1, out_a),
                        }),
                    })
                end

                local in_dy = math.floor(SLIDE_PX * (1 - t) + 0.5)
                layers[#layers + 1] = ui.box({
                    position = "absolute",
                    left = 0,
                    top = in_dy,
                    width = WIDGET_W,
                    height = WIDGET_H,
                    justify = "center",
                    align = "center",
                }, {
                    ui.text(cur_code, {
                        font = fonts.medium,
                        font_size = theme.font_sizes.smallie,
                        color = ui.with_alpha(colors.on_layer1, t),
                    }),
                })
            else
                layers[1] = ui.text(cur_code, {
                    font = fonts.medium,
                    font_size = theme.font_sizes.smallie,
                    color = colors.on_layer1,
                })
            end

            return ui.stack({
                key = wm_helpers.output_key(out_key, "bar_xkb"),
                width = WIDGET_W,
                height = WIDGET_H,
                clip = true,
                justify = "center",
                align = "center",
                cursor = "pointer",
                on_click = function()
                    wm.next_layout()
                end,
            }, layers)
        end,
    }
end

return xkb
