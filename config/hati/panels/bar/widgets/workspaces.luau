--!strict

local state = require("@hati/state")
local ui = require("@hati/ui")
local wm = require("@hati/wm")

local config = require("../../../config")
local wm_helpers = require("../../../lib/wm_helpers")
local shell_state = require("../../../services/shell_state")
local theme = require("../../../theme")
local fonts = require("../../../theme/fonts")

local workspaces = {}

function workspaces.create()
    local hovered_by_out: { [string]: state.Signal<number?> } = {}

    local function get_hovered_sig(out_key: string): state.Signal<number?>
        local sig = hovered_by_out[out_key]
        if sig == nil then
            sig = state.signal(nil :: number?)
            hovered_by_out[out_key] = sig
        end
        return sig
    end

    return {
        render = function(output_name: string?, colors: theme.Palette): ui.Node
            local shown = math.max(1, config.bar.workspaces_shown)
            local list = wm.workspaces:get()
            local out_key = output_name or "__default__"
            local hovered_sig = get_hovered_sig(out_key)

            local by_id: { [number]: wm.Workspace } = {}
            local active_id = 1
            for _, ws in ipairs(list) do
                if type(ws.id) == "number" then
                    by_id[ws.id] = ws
                    local on_this = output_name == nil or ws.output == "" or ws.output == output_name
                    if ws.active and on_this then
                        active_id = ws.id
                    end
                end
            end

            local group_idx = math.floor((math.max(active_id, 1) - 1) / shown)
            local start_id = group_idx * shown + 1
            local active_slot = math.clamp(active_id - start_id, 0, shown - 1)
            local btn_w = 26
            local occupied_bg = ui.with_alpha(colors.secondary_container, 0.65)

            local hovered_slot = hovered_sig:get()
            local lead_spec: ui.SpringSpec = { stiffness = 620, damping = 0.9 }
            local trail_spec: ui.SpringSpec = { stiffness = 240, damping = 0.9 }
            local fade_spec: ui.SpringSpec = { stiffness = 420, damping = 1.0 }

            local act_lead = ui.spring(wm_helpers.output_key(out_key, "ws_al"), active_slot, lead_spec)
            local act_trail = ui.spring(wm_helpers.output_key(out_key, "ws_at"), active_slot, trail_spec)
            local hov_target = if hovered_slot ~= nil then hovered_slot else active_slot
            local hov_lead = ui.spring(wm_helpers.output_key(out_key, "ws_hl"), hov_target, lead_spec)
            local hov_trail = ui.spring(wm_helpers.output_key(out_key, "ws_ht"), hov_target, trail_spec)
            local hov_alpha = ui.spring(
                wm_helpers.output_key(out_key, "ws_ha"),
                if hovered_slot ~= nil then 0.24 else 0,
                fade_spec
            )

            local slots: { ui.Node } = {}
            local bg_slots: { ui.Node } = {}
            for i = 0, shown - 1 do
                local ws_id = start_id + i
                local ws = by_id[ws_id]
                local prev_ws = if i > 0 then by_id[ws_id - 1] else nil
                local next_ws = if i < shown - 1 then by_id[ws_id + 1] else nil

                local on_this_output = output_name == nil or ws == nil or ws.output == "" or ws.output == output_name
                local is_active = ws ~= nil and ws.active and on_this_output
                local is_occupied = ws ~= nil and ws.occupied
                local prev_occ = prev_ws ~= nil and prev_ws.occupied
                local next_occ = next_ws ~= nil and next_ws.occupied
                local is_urgent = ws ~= nil and ws.urgent

                local left_r = if prev_occ then 0 else 999
                local right_r = if next_occ then 0 else 999

                bg_slots[#bg_slots + 1] = ui.box({
                    width = btn_w,
                    height = btn_w,
                    radius = { left_r, right_r, right_r, left_r },
                    background = if is_occupied then occupied_bg else nil,
                })

                local fg = if is_active
                    then colors.on_primary
                    elseif is_urgent then colors.on_error
                    elseif is_occupied then colors.on_secondary_container
                    else colors.on_layer1_inactive

                local inner = ui.box({
                    width = btn_w - 4,
                    height = btn_w - 4,
                    radius = 999,
                    background = if is_urgent and not is_active then colors.error else nil,
                    justify = "center",
                    align = "center",
                }, {
                    ui.text(tostring(ws_id), {
                        font = if is_active then fonts.title else fonts.numbers,
                        font_size = 14,
                        color = fg,
                    }),
                })

                slots[#slots + 1] = ui.box({
                    key = wm_helpers.output_key(out_key, "bar_ws_" .. tostring(ws_id)),
                    width = btn_w,
                    height = btn_w,
                    justify = "center",
                    align = "center",
                    cursor = "pointer",
                    on_hover = function(over: boolean)
                        if over then
                            hovered_sig:set(i)
                        elseif hovered_sig:peek() == i then
                            hovered_sig:set(nil)
                        end
                    end,
                    on_click = function()
                        wm.focus_workspace(ws_id)
                    end,
                    on_right_click = function()
                        shell_state.toggle("overview", true)
                    end,
                }, inner)
            end

            local strip_w = shown * btn_w
            local strip_row = ui.row({
                key = wm_helpers.output_key(out_key, "bar_workspaces_strip"),
                width = strip_w,
                height = btn_w,
                gap = 0,
                align = "center",
                on_scroll = function(dy: number)
                    if dy == 0 then
                        return
                    end
                    local step = if dy > 0 then 1 else -1
                    wm.focus_workspace(math.max(1, active_id + step))
                end,
            }, slots)

            local pill_h = btn_w - 4
            local pill_r = pill_h * 0.5
            local indicators = ui.canvas({
                key = wm_helpers.output_key(out_key, "ws_trail_canvas"),
                position = "absolute",
                left = 0,
                top = 0,
                width = strip_w,
                height = btn_w,
            }, function(draw_ctx, box)
                local ax0 = math.min(act_lead, act_trail) * btn_w + 2
                local ax1 = math.max(act_lead, act_trail) * btn_w + btn_w - 2
                draw_ctx:rect(box.x + ax0, box.y + 2, math.max(pill_h, ax1 - ax0), pill_h, colors.primary, {
                    radius = pill_r,
                })

                if hov_alpha > 0.005 then
                    local hx0 = math.min(hov_lead, hov_trail) * btn_w + 2
                    local hx1 = math.max(hov_lead, hov_trail) * btn_w + btn_w - 2
                    draw_ctx:rect(
                        box.x + hx0,
                        box.y + 2,
                        math.max(pill_h, hx1 - hx0),
                        pill_h,
                        ui.with_alpha(colors.primary, hov_alpha),
                        { radius = pill_r }
                    )
                end
            end)

            return ui.stack({
                width = strip_w,
                height = btn_w,
            }, {
                ui.row({
                    position = "absolute",
                    left = 0,
                    top = 0,
                    width = strip_w,
                    height = btn_w,
                    gap = 0,
                }, bg_slots),
                indicators,
                strip_row,
            })
        end,
    }
end

return workspaces
