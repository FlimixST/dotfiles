--!strict

local ui = require("@hati/ui")
local bar_icons = require("../icons")

local launcher = {}

function launcher.create(ctx: any)
    return {
        render = function(_output_name: string?, colors: any)
            local key = "bar_launcher_btn"
            local inter = ui.interaction(key)
            local open = ctx.states.overview_open:get()
            local bg = if inter.pressed
                then colors.layer1_active
                elseif inter.hovered then colors.layer1_hover
                elseif open then colors.secondary_container
                else nil

            return ui.box({
                key = key,
                width = 24,
                height = 24,
                radius = 999,
                background = bg,
                justify = "center",
                align = "center",
                cursor = "pointer",
                on_click = function()
                    ctx.states.toggle("overview_open", true)
                end,
            }, {
                ui.icon(bar_icons.search, {
                    size = 16,
                    color = colors.on_layer0,
                }),
            })
        end,
    }
end

return launcher
