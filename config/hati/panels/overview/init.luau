--!strict

local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")
local wm = require("@hati/wm")
local sheet_motion = require("../../core/sheet_motion")

local grid_mod = require("./grid")
local launcher_mod = require("./launcher")
local search_mod = require("./search")

local overview = {}

local function focused_output(outputs: { any }): any
    for _, o in ipairs(outputs) do
        if o.focused then
            return o
        end
    end
    return outputs[1]
end

local function active_workspace_for(mon: any, workspaces: { any }): number
    if mon ~= nil and type(mon.active_workspace) == "number" and mon.active_workspace > 0 then
        return mon.active_workspace
    end
    local mon_name = if mon and mon.name then mon.name else ""
    for _, ws in ipairs(workspaces) do
        if ws.active and (mon_name == "" or ws.output == mon_name) then
            return tonumber(ws.id) or 1
        end
    end
    for _, ws in ipairs(workspaces) do
        if ws.focused then
            return tonumber(ws.id) or 1
        end
    end
    return 1
end

function overview.create(ctx: any)
    return {
        name = "overview",
        enabled = function()
            return true
        end,
        start = function(shell: any)
            local engine = search_mod.create(shell)
            local win: any = nil
            local win_output: string? = nil
            local open_sig = state.signal(false)
            local content_sig = state.signal(false)
            local query_sig = state.signal("")
            local selected_sig = state.signal(1)
            local hover_sig = state.signal(0)
            local hovered_win_sig = state.signal(nil :: any?)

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

            local last_grid_origin_x = 0
            local last_grid_origin_y = 0
            local last_metrics: grid_mod.GridMetrics? = nil
            local suppress_next_click = false
            local pending_move: { win_id: string, target_ws: number, until_ms: number }? = nil

            local launch_timer: number? = nil
            local content_timer: number? = nil
            local destroy_timer: number? = nil
            local preview_timer: number? = nil

            local function cancel_t(id: number?): nil
                if id ~= nil then
                    time.cancel(id)
                end
                return nil
            end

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
                ctx.states.overview_initial_query:set("")
                ctx.states.overview_open:set(false)
                ctx.states.search_open:set(false)
            end

            local function set_query(q: string)
                query_sig:set(q)
                selected_sig:set(1)
                hover_sig:set(0)
                engine.update(q)
            end

            local function destroy_win()
                launch_timer = cancel_t(launch_timer)
                content_timer = cancel_t(content_timer)
                destroy_timer = cancel_t(destroy_timer)
                preview_timer = cancel_t(preview_timer)
                if wm.stop_previews then
                    wm.stop_previews()
                end
                if win ~= nil then
                    win:delete()
                    win = nil
                end
                win_output = nil
                reset_drag()
                pending_move = nil
                suppress_next_click = false
                hovered_win_sig:set(nil)
            end

            local function start_open_sequence()
                destroy_timer = cancel_t(destroy_timer)
                open_sig:set(true)
                content_timer = cancel_t(content_timer)
                content_timer = time.after(80, function()
                    content_timer = nil
                    if open_sig:get() then
                        content_sig:set(true)
                    end
                end)
            end

            local function open_win(init_query: string)
                destroy_timer = cancel_t(destroy_timer)
                local outputs = wm.outputs:peek()
                local mon = focused_output(outputs)
                local screen_w = if mon and mon.width and mon.width > 0 then mon.width else 1920
                local screen_h = if mon and mon.height and mon.height > 0 then mon.height else 1080
                local out_name = if mon and mon.name then mon.name else nil

                if win ~= nil then
                    if win_output ~= out_name then
                        destroy_win()
                    else
                        if init_query ~= "" then
                            engine.reset()
                            set_query(init_query)
                        end
                        start_open_sequence()
                        return
                    end
                end

                win_output = out_name
                query_sig:set("")
                selected_sig:set(1)
                hover_sig:set(0)
                hovered_win_sig:set(nil)
                reset_drag()
                engine.reset()
                if init_query ~= "" then
                    set_query(init_query)
                end
                open_sig:set(false)
                content_sig:set(false)

                win = ui.window({
                    title = "hati:overview",
                    layer = "top",
                    anchor = { "top", "left", "right", "bottom" },
                    output = out_name,
                    exclusive_zone = 0,
                    keyboard = "exclusive",
                    bg = { 0, 0, 0, 0 },
                }, function()
                    local colors = ctx.appearance.colors:get()
                    local cfg = ctx.config.options:get()
                    local is_open = open_sig:get()
                    local show_content = content_sig:get()
                    local query = query_sig:get()
                    local results = engine.results:get()
                    local _clip_img_ver = engine.clip_img_ver:get()
                    local sel_idx = selected_sig:get()
                    local hov_idx = hover_sig:get()
                    local drag = drag_sig:get()
                    local hov_win = hovered_win_sig:get()

                    local cur_outputs = wm.outputs:get()
                    local cur_workspaces = wm.workspaces:get()
                    local cur_windows = wm.windows:get()
                    if pending_move ~= nil then
                        local pm = pending_move
                        if time.now() > pm.until_ms then
                            pending_move = nil
                        else
                            local confirmed = false
                            local patched: { any } = {}
                            for i, w in ipairs(cur_windows) do
                                if tostring(w.id) == pm.win_id then
                                    if tonumber(w.workspace) == pm.target_ws then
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
                    local cur_mon = focused_output(cur_outputs) or mon

                    local anim = sheet_motion("ov", is_open, show_content)
                    if not anim.visible and not is_open then
                        return ui.box({ width = 1, height = 1 }, {})
                    end
                    local alpha = anim.alpha
                    local c_alpha = anim.content_alpha
                    local sx = anim.sx
                    local sy = anim.sy
                    local shift_px = anim.shift_px

                    local target_pill_w = if #query > 0 then launcher_mod.EXPANDED_W else launcher_mod.COLLAPSED_W
                    local pill_w = ui.spring("ov_laun_w", target_pill_w, {
                        stiffness = 380,
                        damping = 0.78,
                    })
                    local top_pad = 24

                    local laun_node = launcher_mod.render({
                        ctx = ctx,
                        colors = colors,
                        alpha = alpha,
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
                        on_key = function(name: string, _text: string, _mods: any)
                            if #query_sig:peek() == 0 and (name == "Left" or name == "Right") then
                                local cur_ws = active_workspace_for(
                                    focused_output(wm.outputs:peek()),
                                    wm.workspaces:peek()
                                )
                                local delta = if name == "Left" then -1 else 1
                                wm.focus_workspace(math.max(1, cur_ws + delta))
                                return true
                            end
                            return false
                        end,
                    })

                    local ov_enabled = not (cfg and cfg.overview and cfg.overview.enable == false)
                    local show_grid = ov_enabled and #query == 0

                    local col_children: { any } = { laun_node }
                    if show_grid then
                        local active_ws = active_workspace_for(cur_mon, cur_workspaces)
                        local metrics = grid_mod.compute_metrics(ctx, screen_w, screen_h, cur_mon, active_ws)
                        last_metrics = metrics
                        last_grid_origin_x = math.floor((screen_w - metrics.total_w) / 2)
                        last_grid_origin_y = top_pad + launcher_mod.BAR_H + 10

                        col_children[#col_children + 1] = ui.box({
                            margin_top = 10,
                        }, {
                            grid_mod.render(
                                ctx,
                                colors,
                                c_alpha,
                                metrics,
                                cur_mon,
                                cur_outputs,
                                cur_windows,
                                drag,
                                hov_win,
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
                                function(w: any, px: number, py: number)
                                    suppress_next_click = false
                                    drag_sig:set({
                                        active = true,
                                        win_id = tostring(w.id),
                                        from_ws = tonumber(w.workspace) or -1,
                                        target_ws = tonumber(w.workspace) or -1,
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
                                function(w: any?)
                                    hovered_win_sig:set(w)
                                end,
                                {
                                    card_alpha = alpha,
                                    sx = sx,
                                    sy = sy,
                                    shift_px = shift_px,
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
                end)

                win:on("dismiss", function()
                    if open_sig:peek() then
                        close_now()
                    end
                end)

                win:on("key", function(name: string, _text: string?, _mods: any)
                    local key_name = tostring(name or "")
                    if key_name == "Escape" then
                        if #query_sig:peek() > 0 then
                            set_query("")
                        else
                            close_now()
                        end
                    elseif #query_sig:peek() == 0 and (key_name == "Left" or key_name == "Right") then
                        local cur_ws = active_workspace_for(
                            focused_output(wm.outputs:peek()),
                            wm.workspaces:peek()
                        )
                        local delta = if key_name == "Left" then -1 else 1
                        wm.focus_workspace(math.max(1, cur_ws + delta))
                    end
                end)

                launch_timer = time.after(16, function()
                    launch_timer = nil
                    if ctx.states.overview_open:peek() or ctx.states.search_open:peek() then
                        start_open_sequence()
                    end
                end)
                if wm.previews_available() then
                    wm.start_previews(384)
                end
            end

            local function sync_open()
                local want = ctx.states.overview_open:get() or ctx.states.search_open:get()
                local init_query = ctx.states.overview_initial_query:get()
                if want then
                    open_win(init_query)
                else
                    launch_timer = cancel_t(launch_timer)
                    content_timer = cancel_t(content_timer)
                    content_sig:set(false)
                    open_sig:set(false)
                    if win ~= nil then
                        destroy_timer = cancel_t(destroy_timer)
                        destroy_timer = time.after(260, function()
                            destroy_timer = nil
                            if not (ctx.states.overview_open:peek() or ctx.states.search_open:peek()) then
                                destroy_win()
                            end
                        end)
                    end
                end
            end

            state.effect(sync_open)

            return function()
                destroy_win()
            end
        end,
    }
end

return overview
