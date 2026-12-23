--!strict

local ui = require("@hati/ui")

export type SheetMotion = {
    sx: number,
    sy: number,
    alpha: number,
    content_alpha: number,
    shift_px: number,
    visible: boolean,
    w: (target_w: number, min_px: number?) -> number,
    h: (target_h: number, min_px: number?) -> number,
}

local SPEC = {
    open_sy = { damping = 0.58, stiffness = 280.0 },
    open_sx = { damping = 0.64, stiffness = 250.0 },
    close_size = { damping = 1.0, stiffness = 560.0 },
    open_alpha = { damping = 1.0, stiffness = 420.0 },
    close_alpha = { damping = 1.0, stiffness = 580.0 },
    open_content_alpha = { damping = 1.0, stiffness = 360.0 },
    close_content_alpha = { damping = 1.0, stiffness = 700.0 },
    open_content_shift = { damping = 0.68, stiffness = 280.0 },
    close_content_shift = { damping = 1.0, stiffness = 650.0 },
}

-- Rounding centered dimensions to even pixels keeps left/right edges symmetric and stops 1px jitter.
local function round_even(value: number, min_px: number): number
    local even = math.floor(value * 0.5 + 0.5) * 2
    return math.max(min_px, even)
end

local function sheet_motion(
    key: string,
    is_open: boolean,
    show_content: boolean?,
    opts: { closed_sx: number?, closed_sy: number?, shift_max: number? }?
): SheetMotion
    local show_ct = if show_content ~= nil then show_content else is_open
    local o = opts or {}
    local closed_sx = o.closed_sx or 0.8
    local closed_sy = o.closed_sy or 0.4
    local shift_max = o.shift_max or 16

    local sy = ui.spring(
        key .. "_sy",
        if is_open then 1.0 else closed_sy,
        if is_open then SPEC.open_sy else SPEC.close_size
    )
    local sx = ui.spring(
        key .. "_sx",
        if is_open then 1.0 else closed_sx,
        if is_open then SPEC.open_sx else SPEC.close_size
    )
    local card_a = ui.spring(
        key .. "_ca",
        if is_open then 1.0 else 0.0,
        if is_open then SPEC.open_alpha else SPEC.close_alpha
    )
    local content_a = ui.spring(
        key .. "_cta",
        if show_ct then 1.0 else 0.0,
        if show_ct then SPEC.open_content_alpha else SPEC.close_content_alpha
    )
    local content_shift = ui.spring(
        key .. "_cts",
        if show_ct then 0.0 else 1.0,
        if show_ct then SPEC.open_content_shift else SPEC.close_content_shift
    )

    local alpha = math.clamp(card_a, 0, 1)
    return {
        sx = sx,
        sy = sy,
        alpha = alpha,
        content_alpha = math.clamp(content_a * alpha, 0, 1),
        shift_px = math.floor(content_shift * shift_max + 0.5),
        visible = alpha >= 0.01,
        w = function(target_w: number, min_px: number?): number
            return round_even(target_w * sx, min_px or 48)
        end,
        h = function(target_h: number, min_px: number?): number
            return round_even(target_h * sy, min_px or 32)
        end,
    }
end

return sheet_motion
