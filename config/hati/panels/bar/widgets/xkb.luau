--!strict

local ui = require("@hati/ui")

local function short_layout_name(kb: any): string
    if kb == nil or type(kb.layouts) ~= "table" or #kb.layouts == 0 then
        return ""
    end
    local idx = (kb.current or 0) + 1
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

function xkb.create(ctx: any)
    local wm = ctx.services.wm()

    return {
        render = function(_output_name: string?, colors: any)
            local code = short_layout_name(wm.keyboard:get())
            if code == "" then
                return nil
            end
            return ui.box({
                key = "bar_xkb_standalone",
                padding_x = 4,
                height = 24,
                justify = "center",
                align = "center",
                cursor = "pointer",
                on_click = function()
                    wm.next_layout()
                end,
            }, {
                ui.text(code, {
                    font = ctx.fonts.medium,
                    font_size = ctx.appearance.font_sizes.smallie,
                    color = colors.on_layer1,
                }),
            })
        end,
    }
end

return xkb
