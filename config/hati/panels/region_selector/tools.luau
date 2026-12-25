--!strict

local ui = require("@hati/ui")

export type Point = {
    x: number,
    y: number,
}

export type Annotation = {
    kind: string,
    x0: number,
    y0: number,
    x1: number,
    y1: number,
    color_hex: string,
    color_rgba: { number },
    stroke: number,
    font_size: number,
    radius: number,
    number: number?,
    text: string?,
    points: { Point }?,
    mosaic_path: string?,
}

export type WinRect = {
    x: number,
    y: number,
    w: number,
    h: number,
}

export type PaletteColor = {
    hex: string,
    rgba: { number },
}

export type ToolDef = {
    id: string,
    icon: string,
    tip: string,
}

local tools = {}

tools.PALETTE = {
    { hex = "#f04545", rgba = { 240, 69, 69, 255 } },
    { hex = "#facc15", rgba = { 250, 204, 21, 255 } },
    { hex = "#22c55e", rgba = { 34, 197, 94, 255 } },
    { hex = "#3b82f6", rgba = { 59, 130, 246, 255 } },
    { hex = "#ffffff", rgba = { 255, 255, 255, 255 } },
    { hex = "#121212", rgba = { 18, 18, 18, 255 } },
} :: { PaletteColor }

tools.STROKE_WIDTHS = { 3, 5, 8 }
tools.FONT_SIZES = { 18, 26, 38 }
tools.NUMBER_RADII = { 12, 16, 22 }
tools.SIZE_DOTS = { 6, 10, 14 }

tools.TOOLS = {
    { id = "select", icon = "arrow_selector_tool", tip = "Select the area" },
    { id = "arrow", icon = "north_east", tip = "Arrow" },
    { id = "line", icon = "horizontal_rule", tip = "Line" },
    { id = "rect", icon = "rectangle", tip = "Rectangle" },
    { id = "ellipse", icon = "radio_button_unchecked", tip = "Ellipse" },
    { id = "brush", icon = "edit", tip = "Brush" },
    { id = "text", icon = "title", tip = "Text  (Enter to finish)" },
    { id = "number", icon = "pin", tip = "Numbered marker" },
    { id = "blur", icon = "blur_on", tip = "Pixelate" },
} :: { ToolDef }

function tools.handle_coords(sx: number, sy: number, sw: number, sh: number, idx: number): (number, number)
    local l = sx
    local r = sx + sw
    local t = sy
    local b = sy + sh
    local mx = (l + r) * 0.5
    local my = (t + b) * 0.5
    local xs = { l, mx, r, r, r, mx, l, l }
    local ys = { t, t, t, my, b, b, b, my }
    return xs[idx], ys[idx]
end

function tools.handle_at(px: number, py: number, sx: number, sy: number, sw: number, sh: number): number
    local grab = 11
    for i = 1, 8 do
        local hx, hy = tools.handle_coords(sx, sy, sw, sh, i)
        if math.abs(px - hx) <= grab and math.abs(py - hy) <= grab then
            return i
        end
    end
    return 0
end

function tools.cursor_for_handle(h: number): ui.CursorShape
    if h == 1 or h == 5 then
        return "nwse_resize"
    elseif h == 3 or h == 7 then
        return "nesw_resize"
    elseif h == 2 or h == 6 then
        return "ns_resize"
    elseif h == 4 or h == 8 then
        return "ew_resize"
    end
    return "crosshair"
end

function tools.pop_utf8_char(s: string): string
    if #s == 0 then
        return ""
    end
    local len = utf8.len(s)
    if len == nil or len <= 1 then
        return ""
    end
    local cut = utf8.offset(s, len)
    if cut == nil then
        return ""
    end
    return s:sub(1, cut - 1)
end

return tools
