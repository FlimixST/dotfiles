--!strict

local ui = require("@hati/ui")

export type RGBA = { number }

local color_utils = {}

local function clamp01(x: number): number
    return math.clamp(x, 0, 1)
end

color_utils.clamp01 = clamp01

function color_utils.mix(c1: any, c2: any, ratio: number?): RGBA
    local p = clamp01(if ratio == nil then 0.5 else ratio)
    return ui.blend(c2, c1, p)
end

function color_utils.transparentize(c: any, percentage: number?): RGBA
    local p = clamp01(if percentage == nil then 1 else percentage)
    local parsed = ui.color(c)
    return {
        parsed[1],
        parsed[2],
        parsed[3],
        math.clamp(math.floor(parsed[4] * (1 - p) + 0.5), 0, 255),
    }
end

function color_utils.apply_alpha(c: any, alpha: number): RGBA
    return ui.with_alpha(c, clamp01(alpha))
end

-- Inverts standard alpha compositing: target = overlay * a + base * (1 - a).
function color_utils.solve_overlay(base: any, target: any, overlay_opacity: number): RGBA
    local a = clamp01(overlay_opacity)
    if a <= 0.0001 then
        return { 0, 0, 0, 0 }
    end
    local bc = ui.color(base)
    local tc = ui.color(target)
    local inv = 1 - a
    return {
        math.clamp(math.floor((tc[1] - bc[1] * inv) / a + 0.5), 0, 255),
        math.clamp(math.floor((tc[2] - bc[2] * inv) / a + 0.5), 0, 255),
        math.clamp(math.floor((tc[3] - bc[3] * inv) / a + 0.5), 0, 255),
        math.clamp(math.floor(a * 255 + 0.5), 0, 255),
    }
end

function color_utils.is_dark(c: any): boolean
    local parsed = ui.color(c)
    local r = parsed[1] / 255
    local g = parsed[2] / 255
    local b = parsed[3] / 255
    return ((math.max(r, g, b) + math.min(r, g, b)) * 0.5) < 0.5
end

return color_utils
