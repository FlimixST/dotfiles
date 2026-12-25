--!strict

local audio = require("@hati/audio")
local brightness = require("@hati/brightness")
local state = require("@hati/state")
local ui = require("@hati/ui")

local config = require("../../config")
local wm_helpers = require("../../lib/wm_helpers")
local shell_state = require("../../services/shell_state")
local theme = require("../../theme")
local round_corner = require("../../ui/round_corner")

type AnchorEdge = "top" | "bottom" | "left" | "right"

type CornerSpec = {
    kind: round_corner.CornerKind,
    anchor: { AnchorEdge },
    is_top: boolean,
    is_left: boolean,
}

local CORNERS: { CornerSpec } = {
    { kind = "top_left", anchor = { "top", "left" }, is_top = true, is_left = true },
    { kind = "top_right", anchor = { "top", "right" }, is_top = true, is_left = false },
    { kind = "bottom_left", anchor = { "bottom", "left" }, is_top = false, is_left = true },
    { kind = "bottom_right", anchor = { "bottom", "right" }, is_top = false, is_left = false },
}

local function trigger_action(action: string)
    if action == "" or action == "none" then
        return
    end
    shell_state.toggle(action, true)
end

local function adjust_volume(delta: number)
    if audio.adjust_volume(delta, 100) then
        return
    end
    local data = audio.mixer.state:peek()
    for _, sink in ipairs(data.sinks) do
        if sink.is_default then
            audio.mixer.set_sink_volume(sink.name, math.clamp(sink.vol + delta, 0, 100))
            return
        end
    end
end

local function action_for_corner(kind: round_corner.CornerKind): string
    if kind == "top_right" then
        return "sidebar_right"
    elseif kind == "bottom_left" then
        return config.screen_corners.bottom_left_action
    elseif kind == "bottom_right" then
        return config.screen_corners.bottom_right_action
    end
    return "none"
end

local function delete_win_map(map: { [string]: ui.Window }, key: string)
    local w = map[key]
    if w ~= nil then
        w:delete()
        map[key] = nil
    end
end

local function start(): (() -> ())?
    local visual_wins: { [string]: ui.Window } = {}
    local hit_wins: { [string]: ui.Window } = {}

    local function create_visual_corner(output_name: string, spec: CornerSpec, size: number): ui.Window
        return ui.window({
            layer = "overlay",
            output = output_name,
            anchor = spec.anchor,
            width = size,
            height = size,
            exclusive_zone = -1,
            keyboard = "none",
            input = "passthrough",
            namespace = "hati:screenCorners",
        }, function()
            if wm_helpers.has_fullscreen_on_output(output_name) then
                return ui.box({ width = size, height = size })
            end
            return round_corner(spec.kind, size, { 0, 0, 0, 255 })
        end)
    end

    local function create_hit_corner(output_name: string, spec: CornerSpec, hit_w: number, hit_h: number): ui.Window
        local hit_key = wm_helpers.output_key(output_name, "sc_hit_" .. spec.kind)
        return ui.window({
            layer = "overlay",
            output = output_name,
            anchor = spec.anchor,
            width = hit_w,
            height = hit_h,
            exclusive_zone = -1,
            keyboard = "none",
            input = "normal",
            namespace = "hati:screenCornersHit",
        }, function()
            local co = config.screen_corners
            if not co.enable or wm_helpers.has_fullscreen_on_output(output_name) then
                return ui.box({ width = hit_w, height = hit_h })
            end

            local action = action_for_corner(spec.kind)
            return ui.box({
                key = hit_key,
                width = hit_w,
                height = hit_h,
                on_hover = function(hovered: boolean)
                    if hovered and spec.is_top and co.clickless then
                        trigger_action(action)
                    end
                end,
                on_click = function()
                    trigger_action(action)
                end,
                on_scroll = function(dy: number)
                    if dy == 0 or not co.value_scroll then
                        return
                    end
                    local delta = if dy > 0 then 5 else -5
                    if spec.is_left then
                        if brightness.available:peek() then
                            brightness.adjust(delta)
                        end
                    else
                        adjust_volume(delta)
                    end
                end,
            })
        end)
    end

    local stop_effect = state.effect(function()
        local co = config.screen_corners
        local outputs = shell_state.outputs:get()
        local size = math.max(8, math.floor(theme.rounding.screen))
        local hit_w = math.clamp(math.floor(co.width), 16, 400)
        local hit_h = math.clamp(math.floor(co.height), 2, 48)

        local keep_visual: { [string]: boolean } = {}
        local keep_hit: { [string]: boolean } = {}

        for _, out_name in ipairs(outputs) do
            local is_fs = wm_helpers.has_fullscreen_on_output(out_name)
            for _, spec in ipairs(CORNERS) do
                local key = out_name .. ":" .. spec.kind
                keep_visual[key] = true
                if visual_wins[key] == nil then
                    visual_wins[key] = create_visual_corner(out_name, spec, size)
                end

                local has_corner_behavior = action_for_corner(spec.kind) ~= "none" or co.value_scroll
                if co.enable and not is_fs and has_corner_behavior then
                    keep_hit[key] = true
                    if hit_wins[key] == nil then
                        hit_wins[key] = create_hit_corner(out_name, spec, hit_w, hit_h)
                    end
                end
            end
        end

        for key in pairs(visual_wins) do
            if not keep_visual[key] then
                delete_win_map(visual_wins, key)
            end
        end
        for key in pairs(hit_wins) do
            if not keep_hit[key] then
                delete_win_map(hit_wins, key)
            end
        end
        return nil
    end)

    return function()
        stop_effect()
        for key in pairs(visual_wins) do
            delete_win_map(visual_wins, key)
        end
        for key in pairs(hit_wins) do
            delete_win_map(hit_wins, key)
        end
    end
end

return {
    name = "screen_corners",
    start = start,
}
