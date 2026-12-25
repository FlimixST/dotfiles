--!strict

local ui = require("@hati/ui")

local group = {}

function group.wrap(colors: any, rounding: any, index: number, total: number, child: any): any
    local full_r = 999
    local mid_r = rounding.unsharpen_more
    local start_r = if total <= 1 or index == 1 then full_r else mid_r
    local end_r = if total <= 1 or index == total then full_r else mid_r

    return ui.row({
        height = 30,
        padding_x = 5,
        align = "center",
        justify = "center",
        radius = { start_r, end_r, end_r, start_r },
        background = colors.layer2,
    }, child)
end

return group
