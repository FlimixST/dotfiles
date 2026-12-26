--!strict

local ui = require("@hati/ui")

export type CornerKind = ui.FilletCorner

local function round_corner(kind: CornerKind, size: number, color: ui.Color): ui.Node
    return ui.canvas({
        width = size,
        height = size,
    }, function(ctx, box)
        ctx:fillet(box.x, box.y, box.w, box.h, color, { corner = kind })
    end)
end

return round_corner
