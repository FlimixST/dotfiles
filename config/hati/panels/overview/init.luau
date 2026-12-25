--!strict

local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")
local wm = require("@hati/wm")

local config = require("../../config")
local wm_helpers = require("../../lib/wm_helpers")
local shell_state = require("../../services/shell_state")
local theme = require("../../theme")
local sheet = require("../../ui/sheet")
local grid_mod = require("./grid")
local launcher_mod = require("./launcher")
local search_mod = require("./search")

local function output_by_name(outputs: { wm.OutputInfo }, name: string?): wm.OutputInfo?
    if name ~= nil then
        for _, o in ipairs(outputs) do
            if o.name == name then
                return o
            end
        end
    end
    for _, o in ipairs(outputs) do
        if o.focused then
            return o
        end
    end
    return outputs[1]
end

local function active_workspace_for(mon: wm.OutputInfo?, workspaces: { wm.Workspace }): number
    if mon ~= nil and mon.active_workspace > 0 then
        return mon.active_workspace
    end
    local mon_name = if mon ~= nil then mon.name else ""
    for _, ws in ipairs(workspaces) do
        if ws.active and (mon_name == "" or ws.output == mon_name) then
            return ws.id
        end
    end
    for _, ws in ipairs(workspaces) do
        if ws.focused then
            return ws.id
        end
    end
    return 1
end

local function start(): (() -> ())?
    local engine = search_mod.create()
    local query_sig = state.signal("")
    local selected_sig = state.signal(1)
    local hover_sig = state.signal(0)

    local drag_sig = state.signal({
        active = false,
        win_id = "",
        from_ws = -1,
        target_ws = -1,
        start_x = 0,
        start_y = 0,
        cur_x = 0,
        cur_y = 0,
        moved = false,
    } :: grid_mod.DragState)

    local open_mon: wm.OutputInfo? = nil
    local last_grid_origin_x = 0
    local last_grid_origin_y = 0
    local last_metrics: grid_mod.GridMetrics? = nil
    local suppress_next_click = false
    local pending_move: { win_id: string, target_ws: number, until_ms: number }? = nil

    local function reset_drag()
        drag_sig:set({
            active = false,
            win_id = "",
            from_ws = -1,
            target_ws = -1,
            start_x = 0,
            start_y = 0,
            cur_x = 0,
            cur_y = 0,
            moved = false,
        })
    end

    local function close_now()
        shell_state.overview_initial_query:set("")
        shell_state.close("overview")
    end

    local function set_query(q: string)
        query_sig:set(q)
        selected_sig:set(1)
        hover_sig:set(0)
        engine.update(q)
    end

    local function handle_workspace_arrow(name: string): boolean
        if #query_sig:peek() == 0 and (name == "Left" or name == "Right") then
            local outputs = wm.outputs:peek()
            local mon = output_by_name(outputs, wm_helpers.focused_output())
            local cur_ws = active_workspace_for(mon, wm.workspaces:peek())
            local delta = if name == "Left" then -1 else 1
            wm.focus_workspace(math.max(1, cur_ws + delta))
            return true
        end
        return false
    end

    local ctrl = sheet.controller({
        key = "ov",
        open_signal = shell_state.overview,
        on_before_open = function()
            local out_name = wm_helpers.focused_output()
            open_mon = output_by_name(wm.outputs:peek(), out_name)
            query_sig:set("")
            selected_sig:set(1)
            hover_sig:set(0)
            reset_drag()
            pending_move = nil
            suppress_next_click = false
            engine.reset()
            local init_query = shell_state.overview_initial_query:peek()
            if init_query ~= "" then
                set_query(init_query)
            end
            if wm.previews_available() then
                wm.start_previews()
            end
        end,
        on_after_close = function()
            wm.stop_previews()
            open_mon = nil
            last_metrics = nil
            pending_move = nil
            suppress_next_click = false
            reset_drag()
        end,
        window_options = function(): ui.WindowOptions
            local out_name = wm_helpers.focused_output()
            return {
                title = "hati:overview",
                layer = "top",
                anchor = { "top", "left", "right", "bottom" },
                output = out_name,
                exclusive_zone = 0,
                keyboard = "exclusive",
                background = { 0, 0, 0, 0 },
                on_dismiss = function()
                    if shell_state.overview:peek() then
                        close_now()
                    end
                end,
                on_key = function(name: string, _text: string, _mods: ui.Modifiers)
                    if name == "Escape" then
                        if #query_sig:peek() > 0 then
                            set_query("")
                        else
                            close_now()
                        end
                    else
                        handle_workspace_arrow(name)
                    end
                end,
            }
        end,
        render = function(_win: ui.Window, anim: sheet.SheetMotion, is_open: boolean): ui.Node?
            local colors = theme.colors:get()
            local query = query_sig:get()
            local results = engine.results:get()
            local _clip_img_ver = engine.clip_img_ver:get()
            local sel_idx = selected_sig:get()
            local hov_idx = hover_sig:get()
            local drag = drag_sig:get()

            local cur_outputs = wm.outputs:get()
            local cur_workspaces = wm.workspaces:get()
            local cur_windows = wm.windows:get()
            if pending_move ~= nil then
                local pm = pending_move
                if time.now() > pm.until_ms then
                    pending_move = nil
                else
                    local confirmed = false
                    local patched: { wm.WindowInfo } = {}
                    for i, w in ipairs(cur_windows) do
                        if w.id == pm.win_id then
                            if w.workspace == pm.target_ws then
                                confirmed = true
                                break
                            end
                            local copy = table.clone(w)
                            copy.workspace = pm.target_ws
                            copy.width = 0
                            copy.height = 0
                            patched[i] = copy
                        else
                            patched[i] = w
                        end
                    end
                    if confirmed then
                        pending_move = nil
                    else
                        cur_windows = patched
                    end
                end
            end

            local cur_mon = output_by_name(cur_outputs, if open_mon ~= nil then open_mon.name else nil) or open_mon
            local screen_w = if cur_mon ~= nil and cur_mon.width > 0 then cur_mon.width else 1920
            local screen_h = if cur_mon ~= nil and cur_mon.height > 0 then cur_mon.height else 1080

            if not anim.visible and not is_open then
                return ui.box({ width = 1, height = 1 }, {})
            end

            local target_pill_w = if #query > 0 then launcher_mod.EXPANDED_W else launcher_mod.COLLAPSED_W
            local pill_w = ui.spring("ov_laun_w", target_pill_w, {
                stiffness = 380,
                damping = 0.78,
            })
            local top_pad = 24

            local laun_node = launcher_mod.render({
                colors = colors,
                alpha = anim.alpha,
                motion = anim,
                query = query,
                results = results,
                selected_idx = sel_idx,
                hover_idx = hov_idx,
                pill_w = math.floor(pill_w + 0.5),
                on_set_query = set_query,
                on_selected_change = function(idx: number)
                    selected_sig:set(idx)
                end,
                on_activate = function(idx: number)
                    local r = results[idx]
                    if r ~= nil then
                        engine.activate(r, set_query, close_now)
                    end
                end,
                on_hover = function(idx: number)
                    hover_sig:set(idx)
                    selected_sig:set(idx)
                end,
                on_delete_clip = function(line: string)
                    engine.delete_clip(line, query)
                end,
                resolve_clip_image = engine.clip_image_path,
                on_escape = function()
                    if #query_sig:peek() > 0 then
                        set_query("")
                    else
                        close_now()
                    end
                end,
                on_key = function(name: string, _text: string, _mods: ui.Modifiers): boolean?
                    return handle_workspace_arrow(name)
                end,
            })

            local show_grid = config.overview.enable and #query == 0
            local col_children: { ui.Node } = { laun_node }
            if show_grid then
                local active_ws = active_workspace_for(cur_mon, cur_workspaces)
                local metrics = grid_mod.compute_metrics(screen_w, screen_h, cur_mon, active_ws)
                last_metrics = metrics
                last_grid_origin_x = math.floor((screen_w - metrics.total_w) / 2)
                last_grid_origin_y = top_pad + launcher_mod.BAR_H + 10

                col_children[#col_children + 1] = ui.box({
                    margin_top = 10,
                }, {
                    grid_mod.render(
                        colors,
                        anim.content_alpha,
                        metrics,
                        cur_mon,
                        cur_outputs,
                        cur_windows,
                        drag,
                        function(ws_val: number)
                            wm.focus_workspace(ws_val)
                            close_now()
                        end,
                        function(win_id: string)
                            if suppress_next_click then
                                suppress_next_click = false
                                return
                            end
                            wm.focus_window(win_id)
                            close_now()
                        end,
                        function(win_id: string)
                            wm.close_window(win_id)
                        end,
                        function(w: wm.WindowInfo, px: number, py: number)
                            suppress_next_click = false
                            local ws_val = w.workspace or -1
                            drag_sig:set({
                                active = true,
                                win_id = w.id,
                                from_ws = ws_val,
                                target_ws = ws_val,
                                start_x = px,
                                start_y = py,
                                cur_x = px,
                                cur_y = py,
                                moved = false,
                            })
                        end,
                        function(px: number, py: number)
                            local d = drag_sig:peek()
                            if not d.active then
                                return
                            end
                            local dist = math.abs(px - d.start_x) + math.abs(py - d.start_y)
                            local moved = d.moved or dist > 6
                            local target = d.target_ws
                            if last_metrics ~= nil then
                                target = grid_mod.cell_at_local(
                                    last_metrics,
                                    px - last_grid_origin_x,
                                    py - last_grid_origin_y
                                )
                            end
                            drag_sig:set({
                                active = true,
                                win_id = d.win_id,
                                from_ws = d.from_ws,
                                target_ws = target,
                                start_x = d.start_x,
                                start_y = d.start_y,
                                cur_x = px,
                                cur_y = py,
                                moved = moved,
                            })
                        end,
                        function()
                            local d = drag_sig:peek()
                            if not d.active then
                                return
                            end
                            if d.moved then
                                suppress_next_click = true
                                if d.target_ws > 0 and d.target_ws ~= d.from_ws then
                                    pending_move = {
                                        win_id = d.win_id,
                                        target_ws = d.target_ws,
                                        until_ms = time.now() + 400,
                                    }
                                    wm.move_window(d.win_id, d.target_ws)
                                end
                            end
                            reset_drag()
                        end,
                        {
                            card_alpha = anim.alpha,
                            sx = anim.sx,
                            sy = anim.sy,
                            shift_px = anim.shift_px,
                        }
                    ),
                })
            else
                last_metrics = nil
            end

            return ui.box({
                key = "ov_backdrop",
                width = "100%",
                height = "100%",
                align = "center",
                padding_top = top_pad,
                cursor = "default",
                on_click = function()
                    if suppress_next_click then
                        suppress_next_click = false
                        return
                    end
                    close_now()
                end,
            }, {
                ui.column({
                    key = "ov_content_col",
                    align = "center",
                    cursor = "default",
                    on_click = function()
                        -- Swallow clicks inside the launcher and overview column.
                    end,
                }, col_children),
            })
        end,
    })

    local stop_query_watch = shell_state.overview_initial_query:watch(function(init_q: string)
        if shell_state.overview:peek() and init_q ~= "" then
            engine.reset()
            set_query(init_q)
        end
    end)

    return function()
        stop_query_watch()
        ctrl.stop()
    end
end

return {
    name = "overview",
    start = start,
}
