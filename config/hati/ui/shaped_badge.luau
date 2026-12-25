--!strict

local m3e = require("@hati/m3e")
local ui = require("@hati/ui")

local icons = require("../theme/icons")

export type ShapedBadgeProps = {
    shape: string,
    icon: string,
    filled: boolean?,
    size: number,
    icon_size: number,
    bg: ui.Color,
    fg: ui.Color,
    rotation: number?,
}

local function shaped_badge(props: ShapedBadgeProps): ui.Node
    return ui.stack({
        width = props.size,
        height = props.size,
        align = "center",
        justify = "center",
    }, {
        ui.icon(m3e.shapes.svg(props.shape, props.rotation), {
            position = "absolute",
            left = 0,
            top = 0,
            size = props.size,
            color = props.bg,
        }),
        icons.node(props.icon, {
            size = props.icon_size,
            color = props.fg,
            filled = props.filled,
        }),
    })
end

return shaped_badge
