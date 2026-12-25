--!strict

local ui = require("@hati/ui")

local theme = require("../theme")

local TRACK_WIDTH = 30
local HANDLE_WIDTH = 39
local HANDLE_HEIGHT = 3
local HANDLE_GAP = 4
local TRACK_RADIUS = 9
local UNSHARPEN_RADIUS = 2

local function vertical_slider(value: number, track_h: number, alpha: number): ui.Node
    local colors = theme.colors:get()
    local clamped = math.clamp(value, 0, 1)
    local eff_h = math.max(1, track_h - HANDLE_GAP * 2)
    local handle_y = HANDLE_GAP + (1 - clamped) * eff_h - HANDLE_HEIGHT * 0.5
    local top_h = math.max(0, handle_y - HANDLE_GAP)
    local bot_y = handle_y + HANDLE_HEIGHT + HANDLE_GAP
    local bot_h = math.max(0, track_h - bot_y)
    local track_x = math.floor((HANDLE_WIDTH - TRACK_WIDTH) * 0.5)

    local children: { ui.Node } = {}

    if top_h >= 2 then
        children[#children + 1] = ui.box({
            position = "absolute",
            left = track_x,
            top = 0,
            width = TRACK_WIDTH,
            height = math.floor(top_h + 0.5),
            radius = { TRACK_RADIUS, TRACK_RADIUS, UNSHARPEN_RADIUS, UNSHARPEN_RADIUS },
            background = ui.with_alpha(colors.secondary_container, alpha),
        })
    end

    if bot_h >= 2 then
        children[#children + 1] = ui.box({
            position = "absolute",
            left = track_x,
            top = math.floor(bot_y + 0.5),
            width = TRACK_WIDTH,
            height = math.floor(bot_h + 0.5),
            radius = { UNSHARPEN_RADIUS, UNSHARPEN_RADIUS, TRACK_RADIUS, TRACK_RADIUS },
            background = ui.with_alpha(colors.primary, alpha),
        })
    end

    children[#children + 1] = ui.box({
        position = "absolute",
        left = 0,
        top = math.floor(handle_y + 0.5),
        width = HANDLE_WIDTH,
        height = HANDLE_HEIGHT,
        radius = 999,
        background = ui.with_alpha(colors.primary, alpha),
    })

    return ui.box({
        width = HANDLE_WIDTH,
        height = track_h,
    }, children)
end

return vertical_slider
