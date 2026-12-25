--!strict

local ui = require("@hati/ui")

local popup_mod = require("../popup")

local anchor = {}

function anchor.tracker(
    boxes: { [string]: popup_mod.AnchorBox },
    out_key: string,
    key: string
): (popup_mod.AnchorBox, ui.Node)
    local box_ref = boxes[out_key]
    if box_ref == nil then
        box_ref = { x = 0, y = 0, w = 0, h = 0 }
        boxes[out_key] = box_ref
    end

    local node = ui.canvas({
        key = key .. "_tracker",
        position = "absolute",
        left = 0,
        right = 0,
        top = 0,
        bottom = 0,
    }, function(_, box)
        box_ref.x = box.x
        box_ref.y = box.y
        box_ref.w = box.w
        box_ref.h = box.h
    end)

    return box_ref, node
end

return anchor
