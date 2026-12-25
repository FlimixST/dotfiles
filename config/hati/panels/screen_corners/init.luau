--!strict

local state = require("@hati/state")
local ui = require("@hati/ui")

local round_corner = require("../bar/round_corner")

local screen_corners = {}

type CornerSpec = {
    kind: round_corner.CornerKind,
    anchor: { string },
    is_top: boolean,
    is_left: boolean,
}

local CORNERS: { CornerSpec } = {
    { kind = "top_left", anchor = { "top", "left" }, is_top = true, is_left = true },
    { kind = "top_right", anchor = { "top", "right" }, is_top = true, is_left = false },
    { kind = "bottom_left", anchor = { "bottom", "left" }, is_top = false, is_left = true },
    { kind = "bottom_right", anchor = { "bottom", "right" }, is_top = false, is_left = false },
}

local function has_fullscreen_on_output(wm: any, output_name: string): boolean
    local wins = wm.windows:get()
    if type(wins) ~= "table" then
        return false
    end
    for _, w in ipairs(wins) do
        if type(w) == "table" and w.fullscreen == true then
            local mon = w.output or w.monitor or ""
            if mon == "" or mon == output_name then
                return true
            end
        end
    end
    return false
end

local function trigger_action(shell: any, action: string)
    if action == "" or action == "none" then
        return
    end
    shell.states.toggle(action, true)
end

local function adjust_volume(shell: any, delta: number)
    local audio = shell.services.audio()
    if audio.adjust_volume(delta, 100) then
        return
    end
    local data = shell.audio_mixer.state:peek()
    if type(data) ~= "table" or type(data.sinks) ~= "table" then
        return
    end
    for _, sink in ipairs(data.sinks) do
        if sink.is_default == true and type(sink.name) == "string" then
            local cur = tonumber(sink.vol) or 0
            shell.audio_mixer.set_sink_volume(sink.name, math.clamp(cur + delta, 0, 100))
            return
        end
    end
end

local function action_for_corner(cfg: any, kind: round_corner.CornerKind): string
    local co = if type(cfg.sidebar) == "table" and type(cfg.sidebar.corner_open) == "table"
        then cfg.sidebar.corner_open
        else {}
    if kind == "top_right" then
        return "sidebar_right_open"
    elseif kind == "bottom_left" then
        return tostring(co.bottom_left_action or "none")
    elseif kind == "bottom_right" then
        return tostring(co.bottom_right_action or "sidebar_right_open")
    end
    return "none"
end

function screen_corners.create(ctx: any)
    return {
        name = "screen_corners",
        enabled = function()
            return true
        end,
        start = function(shell: any)
            local wm = shell.services.wm()
            local brightness = shell.services.brightness()
            local visual_wins: { [string]: any } = {}
            local hit_wins: { [string]: any } = {}

            local function delete_win_map(map: { [string]: any }, key: string)
                local w = map[key]
                if w ~= nil then
                    pcall(function()
                        w:delete()
                    end)
                    map[key] = nil
                end
            end

            local function create_visual_corner(output_name: string, spec: CornerSpec, size: number)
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
                    if has_fullscreen_on_output(wm, output_name) then
                        return ui.box({ width = size, height = size })
                    end
                    return round_corner(spec.kind, size, { 0, 0, 0, 255 })
                end)
            end

            local function create_hit_corner(output_name: string, spec: CornerSpec, hit_w: number, hit_h: number)
                local hit_key = "sc_hit_" .. output_name .. "_" .. spec.kind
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
                    local cfg = shell.config.options:get()
                    local co = if type(cfg.sidebar) == "table" and type(cfg.sidebar.corner_open) == "table"
                        then cfg.sidebar.corner_open
                        else {}
                    local is_fs = has_fullscreen_on_output(wm, output_name)
                    if co.enable ~= true or is_fs then
                        return ui.box({ width = hit_w, height = hit_h })
                    end

                    local action = action_for_corner(cfg, spec.kind)
                    return ui.box({
                        key = hit_key,
                        width = hit_w,
                        height = hit_h,
                        on_hover = function(hovered: boolean)
                            if hovered and spec.is_top and co.clickless == true then
                                trigger_action(shell, action)
                            end
                        end,
                        on_click = function()
                            trigger_action(shell, action)
                        end,
                        on_scroll = function(dy: number)
                            if dy == 0 or co.value_scroll ~= true then
                                return
                            end
                            local delta = if dy > 0 then 5 else -5
                            if spec.is_left then
                                if brightness.available:peek() then
                                    brightness.adjust(delta)
                                end
                            else
                                adjust_volume(shell, delta)
                            end
                        end,
                    })
                end)
            end

            local function sync_windows()
                local cfg = shell.config.options:get()
                local outputs = shell.outputs:get()
                local co = if type(cfg.sidebar) == "table" and type(cfg.sidebar.corner_open) == "table"
                    then cfg.sidebar.corner_open
                    else {}
                local want_hit = co.enable == true
                local size = math.max(8, math.floor(tonumber(shell.appearance.rounding.screen) or 23))
                local hit_w = math.clamp(math.floor(tonumber(co.width) or 250), 16, 400)
                local hit_h = math.clamp(math.floor(tonumber(co.height) or 5), 2, 48)

                local keep_visual: { [string]: boolean } = {}
                local keep_hit: { [string]: boolean } = {}

                for _, out_name in ipairs(outputs) do
                    local is_fs = has_fullscreen_on_output(wm, out_name)
                    for _, spec in ipairs(CORNERS) do
                        local key = out_name .. ":" .. spec.kind
                        keep_visual[key] = true
                        if visual_wins[key] == nil then
                            visual_wins[key] = create_visual_corner(out_name, spec, size)
                        end

                        local has_corner_behavior = action_for_corner(cfg, spec.kind) ~= "none"
                            or co.value_scroll == true
                        if want_hit and not is_fs and has_corner_behavior then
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
            end

            local stop_effect = state.effect(function()
                sync_windows()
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
        end,
    }
end

return screen_corners
