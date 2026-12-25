--!strict

local ui = require("@hati/ui")

export type CornerKind = "top_left" | "top_right" | "bottom_left" | "bottom_right"

local PATHS: { [CornerKind]: string } = {
    top_left = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M0 0 H24 A24 24 0 0 0 0 24 Z" fill="#ffffff"/></svg>',
    top_right = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M24 0 V24 A24 24 0 0 0 0 0 Z" fill="#ffffff"/></svg>',
    bottom_left = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M0 24 V0 A24 24 0 0 0 24 24 Z" fill="#ffffff"/></svg>',
    bottom_right = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M24 24 H0 A24 24 0 0 0 24 0 Z" fill="#ffffff"/></svg>',
}

local function round_corner(kind: CornerKind, size: number, color: ui.Color): ui.Node
    return ui.icon(PATHS[kind], {
        size = size,
        color = color,
    })
end

return round_corner
