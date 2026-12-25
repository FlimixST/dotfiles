--!strict

local ui = require("@hati/ui")

local wm_helpers = require("../../../lib/wm_helpers")
local shell_state = require("../../../services/shell_state")
local theme = require("../../../theme")
local icons = require("../../../theme/icons")

local launcher = {}

function launcher.create()
    return {
        render = function(output_name: string?, colors: theme.Palette): ui.Node
            local out_key = output_name or "__default__"
            local key = wm_helpers.output_key(out_key, "bar_launcher_btn")
            local inter = ui.interaction(key)
            local open = shell_state.overview:get()
            local bg: ui.Color? = if inter.pressed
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
                    shell_state.toggle("overview", true)
                end,
            }, {
                icons.node("search", {
                    size = 17,
                    color = colors.on_layer0,
                }),
            })
        end,
    }
end

return launcher
