--!strict

local ui = require("@hati/ui")

local tools = require("./tools")

local canvas = {}

function canvas.draw_segment(
    dc: ui.DrawCtx,
    x0: number,
    y0: number,
    x1: number,
    y1: number,
    thick: number,
    col: { number }
)
    local dx = x1 - x0
    local dy = y1 - y0
    local dist = math.sqrt(dx * dx + dy * dy)
    local step = math.max(1.5, thick * 0.42)
    local count = math.max(1, math.ceil(dist / step))
    local half = thick * 0.5
    for i = 0, count do
        local t = i / count
        local px = x0 + dx * t
        local py = y0 + dy * t
        dc:rect(px - half, py - half, thick, thick, col, { radius = half })
    end
end

function canvas.draw_arrow(
    dc: ui.DrawCtx,
    x0: number,
    y0: number,
    x1: number,
    y1: number,
    thick: number,
    col: { number }
)
    canvas.draw_segment(dc, x0, y0, x1, y1, thick, col)
    local angle = math.atan2(y1 - y0, x1 - x0)
    local head = math.max(12, thick * 3.4)
    local a1 = angle - 2.6
    local a2 = angle + 2.6
    canvas.draw_segment(dc, x1, y1, x1 + math.cos(a1) * head, y1 + math.sin(a1) * head, thick, col)
    canvas.draw_segment(dc, x1, y1, x1 + math.cos(a2) * head, y1 + math.sin(a2) * head, thick, col)
end

function canvas.draw_annotation(
    dc: ui.DrawCtx,
    a: tools.Annotation,
    font_bold: string?,
    ox: number?,
    oy: number?
)
    local dx = ox or 0
    local dy = oy or 0
    if a.kind == "rect" then
        local x = math.min(a.x0, a.x1) + dx
        local y = math.min(a.y0, a.y1) + dy
        local w = math.abs(a.x1 - a.x0)
        local h = math.abs(a.y1 - a.y0)
        if w >= 2 and h >= 2 then
            dc:rect(x, y, w, h, { 0, 0, 0, 0 }, {
                radius = 3,
                border_width = a.stroke,
                border_color = a.color_rgba,
            })
        end
    elseif a.kind == "ellipse" then
        local x = math.min(a.x0, a.x1) + dx
        local y = math.min(a.y0, a.y1) + dy
        local w = math.abs(a.x1 - a.x0)
        local h = math.abs(a.y1 - a.y0)
        if w >= 4 and h >= 4 then
            dc:arc(x, y, w, h, a.color_rgba, {
                start_angle = 0,
                sweep_angle = math.pi * 2,
                thickness = a.stroke,
            })
        end
    elseif a.kind == "line" then
        canvas.draw_segment(dc, a.x0 + dx, a.y0 + dy, a.x1 + dx, a.y1 + dy, a.stroke, a.color_rgba)
    elseif a.kind == "arrow" then
        canvas.draw_arrow(dc, a.x0 + dx, a.y0 + dy, a.x1 + dx, a.y1 + dy, a.stroke, a.color_rgba)
    elseif a.kind == "brush" and a.points ~= nil then
        local pts = a.points
        if #pts == 1 then
            local half = a.stroke * 0.5
            dc:rect(
                pts[1].x + dx - half,
                pts[1].y + dy - half,
                a.stroke,
                a.stroke,
                a.color_rgba,
                { radius = half }
            )
        else
            for i = 2, #pts do
                canvas.draw_segment(
                    dc,
                    pts[i - 1].x + dx,
                    pts[i - 1].y + dy,
                    pts[i].x + dx,
                    pts[i].y + dy,
                    a.stroke,
                    a.color_rgba
                )
            end
        end
    elseif a.kind == "blur" then
        local x = math.min(a.x0, a.x1) + dx
        local y = math.min(a.y0, a.y1) + dy
        local w = math.abs(a.x1 - a.x0)
        local h = math.abs(a.y1 - a.y0)
        if w >= 4 and h >= 4 then
            if a.mosaic_path ~= nil then
                dc:image(x, y, w, h, a.mosaic_path, { fit = "cover" })
            else
                dc:rect(x, y, w, h, { 255, 255, 255, 28 }, {
                    border_width = 1.5,
                    border_color = { 255, 255, 255, 220 },
                })
            end
        end
    elseif a.kind == "number" then
        local r = a.radius
        local cx = a.x0 + dx
        local cy = a.y0 + dy
        dc:rect(cx - r, cy - r, r * 2, r * 2, a.color_rgba, {
            radius = r,
            border_width = 2,
            border_color = { 255, 255, 255, 235 },
        })
        local label = tostring(a.number or 1)
        local fs_px = math.floor(r * 1.15)
        local tw, th = ui.measure_text(label, fs_px, font_bold)
        local fg = if a.color_hex == "#ffffff" or a.color_hex == "#facc15"
            then { 18, 18, 18, 255 }
            else { 255, 255, 255, 255 }
        dc:text(cx - tw * 0.5, cy - th * 0.5, label, fs_px, fg, font_bold)
    elseif a.kind == "text" and a.text ~= nil and a.text ~= "" then
        dc:text(a.x0 + dx, a.y0 + dy, a.text, a.font_size, a.color_rgba, font_bold)
    end
end

return canvas
