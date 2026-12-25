--!strict

local ui = require("@hati/ui")
local wm = require("@hati/wm")

local config = require("../../config")
local theme = require("../../theme")
local fonts = require("../../theme/fonts")
local icons = require("../../theme/icons")

local M = {}

local WS_SPACING = 5
local CONTAINER_PAD = 10

export type DragState = {
    active: boolean,
    win_id: string,
    from_ws: number,
    target_ws: number,
    start_x: number,
    start_y: number,
    cur_x: number,
    cur_y: number,
    moved: boolean,
}

export type GridMetrics = {
    rows: number,
    cols: number,
    scale: number,
    ws_w: number,
    ws_h: number,
    grid_w: number,
    grid_h: number,
    total_w: number,
    total_h: number,
    ws_group: number,
    ws_shown: number,
    active_ws: number,
}

export type GridAnim = {
    card_alpha: number,
    sx: number,
    sy: number,
    shift_px: number,
}

local function get_ws_row(ws_in_group: number, cols: number): number
    return math.floor((ws_in_group - 1) / cols)
end

local function get_ws_col(ws_in_group: number, cols: number): number
    return (ws_in_group - 1) % cols
end

local function cell_radii(
    row: number,
    col: number,
    rows: number,
    cols: number,
    large_r: number,
    small_r: number
): { number }
    local at_left = col == 0
    local at_right = col == cols - 1
    local at_top = row == 0
    local at_bottom = row == rows - 1
    return {
        if at_left and at_top then large_r else small_r,
        if at_right and at_top then large_r else small_r,
        if at_right and at_bottom then large_r else small_r,
        if at_left and at_bottom then large_r else small_r,
    }
end

local function output_reserved(o: wm.OutputInfo?): (number, number, number, number)
    if o == nil then
        return 0, 0, 0, 0
    end
    local u = o.usable
    if u == nil then
        return 0, 0, 0, 0
    end
    return u.x - o.x, u.y - o.y, o.x + o.width - u.x - u.width, o.y + o.height - u.y - u.height
end

local function output_work_size(o: wm.OutputInfo?, fallback_w: number, fallback_h: number): (number, number)
    local ow = if o ~= nil and o.width > 0 then o.width else fallback_w
    local oh = if o ~= nil and o.height > 0 then o.height else fallback_h
    local swap = o ~= nil and (o.transform % 2 == 1)
    local rl, rt, rr, rb = output_reserved(o)
    local work_w = if swap then (oh - rl - rr) else (ow - rl - rr)
    local work_h = if swap then (ow - rt - rb) else (oh - rt - rb)
    return math.max(1, work_w), math.max(1, work_h)
end

function M.compute_metrics(screen_w: number, screen_h: number, mon: wm.OutputInfo?, active_ws: number): GridMetrics
    local ov = config.overview
    local rows = math.max(1, ov.rows)
    local cols = math.max(1, ov.columns)
    local cfg_scale = ov.scale

    local work_w, work_h = output_work_size(mon, screen_w, screen_h)

    local chrome = 2 * (CONTAINER_PAD + 10)
    local fit_w = (screen_w - (cols - 1) * WS_SPACING - chrome) / (cols * work_w)
    local fit_h = (screen_h - (rows - 1) * WS_SPACING - chrome) / (rows * work_h)
    local sc = cfg_scale
    if fit_w > 0 and fit_h > 0 then
        sc = math.min(cfg_scale, fit_w, fit_h)
    end

    local ws_w = work_w * sc
    local ws_h = work_h * sc
    local grid_w = cols * ws_w + (cols - 1) * WS_SPACING
    local grid_h = rows * ws_h + (rows - 1) * WS_SPACING
    local ws_shown = rows * cols
    local ws_group = math.floor(math.max(0, active_ws - 1) / ws_shown)

    return {
        rows = rows,
        cols = cols,
        scale = sc,
        ws_w = ws_w,
        ws_h = ws_h,
        grid_w = grid_w,
        grid_h = grid_h,
        total_w = grid_w + CONTAINER_PAD * 2,
        total_h = grid_h + CONTAINER_PAD * 2,
        ws_group = ws_group,
        ws_shown = ws_shown,
        active_ws = active_ws,
    }
end

function M.cell_at_local(m: GridMetrics, lx: number, ly: number): number
    local gx = lx - CONTAINER_PAD
    local gy = ly - CONTAINER_PAD
    if gx < 0 or gy < 0 or gx > m.grid_w or gy > m.grid_h then
        return -1
    end
    local step_x = m.ws_w + WS_SPACING
    local step_y = m.ws_h + WS_SPACING
    local c = math.floor(gx / step_x)
    local r = math.floor(gy / step_y)
    if c < 0 or c >= m.cols or r < 0 or r >= m.rows then
        return -1
    end
    return m.ws_group * m.ws_shown + r * m.cols + c + 1
end

function M.render(
    colors: theme.Palette,
    alpha: number,
    m: GridMetrics,
    mon: wm.OutputInfo?,
    outputs: { wm.OutputInfo },
    windows: { wm.WindowInfo },
    drag: DragState,
    on_focus_ws: (number) -> (),
    on_focus_win: (string) -> (),
    on_close_win: (string) -> (),
    on_start_drag: (wm.WindowInfo, number, number) -> (),
    on_update_drag: (number, number) -> (),
    on_end_drag: () -> (),
    anim: GridAnim?
): ui.Node
    local function fade(c: theme.RGBA): { number }
        return ui.with_alpha(c, alpha)
    end

    local large_r = theme.rounding.large
    local small_r = theme.rounding.very_small
    local min_win_r = theme.rounding.small
    local _preview_rev = wm.previews_revision:get()

    local output_by_name: { [string]: wm.OutputInfo } = {}
    local output_by_active_ws: { [number]: wm.OutputInfo } = {}
    for _, o in ipairs(outputs) do
        if o.name ~= "" then
            output_by_name[o.name] = o
        end
        if o.active_workspace > 0 then
            output_by_active_ws[o.active_workspace] = o
        end
    end

    local min_ws = m.ws_group * m.ws_shown + 1
    local max_ws = (m.ws_group + 1) * m.ws_shown

    local tiled_counts: { [number]: number } = {}
    local group_windows: { wm.WindowInfo } = {}
    for _, w in ipairs(windows) do
        local ws_id = w.workspace or 0
        if ws_id >= min_ws and ws_id <= max_ws then
            group_windows[#group_windows + 1] = w
            if not w.floating and not w.fullscreen then
                tiled_counts[ws_id] = (tiled_counts[ws_id] or 0) + 1
            end
        end
    end

    local default_ws_col = colors.layer1
    local drop_ws_col = ui.blend(default_ws_col, colors.layer1_hover, 0.1)

    local row_nodes: { ui.Node } = {}
    for r = 0, m.rows - 1 do
        local col_nodes: { ui.Node } = {}
        for c = 0, m.cols - 1 do
            local ws_val = m.ws_group * m.ws_shown + r * m.cols + c + 1
            local is_drop_target = drag.active and drag.target_ws == ws_val and drag.from_ws ~= ws_val
            local cell_key = "ov_ws_" .. tostring(ws_val)
            local radii = cell_radii(r, c, m.rows, m.cols, large_r, small_r)
            local num_size = math.clamp(math.floor(250 * m.scale), 24, 56)

            col_nodes[#col_nodes + 1] = ui.box({
                key = cell_key,
                width = m.ws_w,
                height = m.ws_h,
                radius = radii,
                background = fade(if is_drop_target then drop_ws_col else default_ws_col),
                border_width = 2,
                border_color = if is_drop_target then fade(colors.layer2_hover) else { 0, 0, 0, 0 },
                justify = "center",
                align = "center",
                cursor = "pointer",
                on_click = function()
                    if not drag.active then
                        on_focus_ws(ws_val)
                    end
                end,
            }, {
                ui.text(tostring(ws_val), {
                    font = fonts.bold,
                    font_size = num_size,
                    color = ui.with_alpha(colors.on_layer1, 0.20 * alpha),
                }),
            })
        end
        row_nodes[#row_nodes + 1] = ui.row({
            gap = WS_SPACING,
        }, col_nodes)
    end

    local window_nodes: { ui.Node } = {}
    local mon_name = if mon ~= nil then mon.name else ""
    local mon_w = if mon ~= nil and mon.width > 0 then mon.width else 1920
    local mon_h = if mon ~= nil and mon.height > 0 then mon.height else 1080
    local widget_swap = mon ~= nil and (mon.transform % 2 == 1)
    local widget_w = if widget_swap then mon_h else mon_w
    local widget_h = if widget_swap then mon_w else mon_h
    local widget_scale = if mon ~= nil and mon.scale > 0 then mon.scale else 1

    for _, w in ipairs(group_windows) do
        local ws_id = w.workspace or 1
        local ws_in_group = ws_id - m.ws_group * m.ws_shown
        local col_idx = get_ws_col(ws_in_group, m.cols)
        local row_idx = get_ws_row(ws_in_group, m.cols)
        local x_off = (m.ws_w + WS_SPACING) * col_idx
        local y_off = (m.ws_h + WS_SPACING) * row_idx

        local w_mon = output_by_active_ws[ws_id] or output_by_name[w.output] or mon
        local wm_x = if w_mon ~= nil then w_mon.x else 0
        local wm_y = if w_mon ~= nil then w_mon.y else 0
        local wm_w = if w_mon ~= nil and w_mon.width > 0 then w_mon.width else mon_w
        local wm_h = if w_mon ~= nil and w_mon.height > 0 then w_mon.height else mon_h
        local w_swap = w_mon ~= nil and (w_mon.transform % 2 == 1)
        local w_mon_w = if w_swap then wm_h else wm_w
        local w_mon_h = if w_swap then wm_w else wm_h
        local w_mon_scale = if w_mon ~= nil and w_mon.scale > 0 then w_mon.scale else 1
        local width_ratio = (widget_w * w_mon_scale) / (w_mon_w * widget_scale)
        local height_ratio = (widget_h * w_mon_scale) / (w_mon_h * widget_scale)
        local rl, rt = output_reserved(w_mon)

        local single_tiled = (not w.floating and not w.fullscreen) and (tiled_counts[ws_id] or 0) == 1
        local rel_local_x: number
        local rel_local_y: number
        local ww: number
        local wh: number

        if single_tiled or w.fullscreen then
            rel_local_x = 0
            rel_local_y = 0
            ww = m.ws_w
            wh = m.ws_h
        elseif w.width <= 0 or w.height <= 0 then
            rel_local_x = 0
            rel_local_y = 0
            ww = m.ws_w
            wh = m.ws_h
        else
            rel_local_x = (w.x - wm_x - rl) * width_ratio * m.scale
            rel_local_y = math.max((w.y - wm_y - rt) * height_ratio * m.scale, 0)
            ww = w.width * m.scale * width_ratio
            wh = w.height * m.scale * height_ratio
        end

        local wx = x_off + rel_local_x
        local wy = y_off + rel_local_y

        local is_dragging_this = drag.active and drag.win_id == w.id
        if is_dragging_this and drag.moved then
            wx = wx + (drag.cur_x - drag.start_x)
            wy = wy + (drag.cur_y - drag.start_y)
        end

        local dist_left = math.max(rel_local_x, 0)
        local dist_right = m.ws_w - (dist_left + ww)
        local dist_top = math.max(rel_local_y, 0)
        local dist_bottom = m.ws_h - (dist_top + wh)
        local cr = cell_radii(row_idx, col_idx, m.rows, m.cols, large_r, small_r)
        local win_radii = {
            math.max(cr[1] - math.max(dist_left, dist_top), min_win_r),
            math.max(cr[2] - math.max(dist_right, dist_top), min_win_r),
            math.max(cr[3] - math.max(dist_right, dist_bottom), min_win_r),
            math.max(cr[4] - math.max(dist_left, dist_bottom), min_win_r),
        }

        local same_mon = mon_name == "" or w.output == "" or w.output == mon_name
        local w_alpha = alpha * (if same_mon then 1.0 else 0.40)

        local w_key = "ov_win_" .. w.id
        local inter = ui.interaction(w_key)

        local overlay_bg = if inter.pressed or is_dragging_this
            then ui.with_alpha(colors.layer2_active, 0.50 * w_alpha)
            elseif inter.hovered then ui.with_alpha(colors.layer2_hover, 0.30 * w_alpha)
            else { 0, 0, 0, 0 }

        local border_col = ui.with_alpha(colors.outline, 0.12 * w_alpha)

        local base_dim = math.min(ww, wh)
        local compact = ww < 48 or wh < 48
        local ratio = if compact then 0.60 else 0.35
        local icon_sz = math.clamp(math.floor(base_dim * ratio), 14, 56)
        local icon_path = icons.for_app(w.app_id, w.icon)

        local icon_node: ui.Node
        if icon_path ~= nil then
            icon_node = ui.icon(icon_path, {
                size = icon_sz,
                radius = math.floor(icon_sz * 0.2),
                color = { 255, 255, 255, math.floor(255 * w_alpha) },
            })
        else
            icon_node = icons.node("web_asset", {
                size = icon_sz,
                color = ui.with_alpha(colors.on_layer2, w_alpha),
            })
        end

        local card_children: { ui.Node } = {
            ui.window_preview({
                id = w.id,
                app_id = w.app_id,
                title = w.title,
            }, {
                position = "absolute",
                left = 0,
                top = 0,
                width = ww,
                height = wh,
                radius = win_radii,
                fit = "cover",
                tint = { 255, 255, 255, math.floor(255 * w_alpha) },
            }, {
                ui.box({
                    width = ww,
                    height = wh,
                    radius = win_radii,
                    background = ui.with_alpha(colors.layer2, 0.85 * w_alpha),
                }, {}),
            }),
            ui.box({
                position = "absolute",
                left = 0,
                top = 0,
                width = ww,
                height = wh,
                radius = win_radii,
                background = overlay_bg,
                border_width = 1,
                border_color = border_col,
            }, {}),
            ui.box({
                position = "absolute",
                left = 0,
                top = 0,
                width = ww,
                height = wh,
                justify = "center",
                align = "center",
            }, { icon_node }),
        }

        window_nodes[#window_nodes + 1] = ui.box({
            key = w_key,
            position = "absolute",
            left = wx,
            top = wy,
            width = ww,
            height = wh,
            radius = win_radii,
            clip = true,
            cursor = if is_dragging_this then "grabbing" else "pointer",
            on_press = function(px: number, py: number, _box: ui.Box, btn: string)
                if btn == "left" then
                    on_start_drag(w, px, py)
                end
            end,
            on_drag = function(px: number, py: number)
                on_update_drag(px, py)
            end,
            on_release = function()
                on_end_drag()
            end,
            on_middle_click = function()
                on_close_win(w.id)
            end,
            on_click = function()
                on_focus_win(w.id)
            end,
        }, card_children)
    end

    local act_in_group = m.active_ws - m.ws_group * m.ws_shown
    if act_in_group >= 1 and act_in_group <= m.ws_shown then
        local act_col = get_ws_col(act_in_group, m.cols)
        local act_row = get_ws_row(act_in_group, m.cols)
        local target_x = (m.ws_w + WS_SPACING) * act_col
        local target_y = (m.ws_h + WS_SPACING) * act_row
        local anim_x = ui.spring("ov_active_ws_x", target_x, { stiffness = 420, damping = 0.82 })
        local anim_y = ui.spring("ov_active_ws_y", target_y, { stiffness = 420, damping = 0.82 })
        local act_radii = cell_radii(act_row, act_col, m.rows, m.cols, large_r, small_r)

        window_nodes[#window_nodes + 1] = ui.box({
            position = "absolute",
            left = anim_x,
            top = anim_y,
            width = m.ws_w,
            height = m.ws_h,
            radius = act_radii,
            border_width = 2,
            border_color = fade(colors.secondary),
        }, {})
    end

    local card_alpha = if anim ~= nil then anim.card_alpha else alpha
    local sx = if anim ~= nil then anim.sx else 1.0
    local sy = if anim ~= nil then anim.sy else 1.0
    local shift_px = if anim ~= nil then anim.shift_px else 0
    local cur_w = math.max(48, math.floor(m.total_w * sx * 0.5 + 0.5) * 2)
    local cur_h = math.max(48, math.floor(m.total_h * sy * 0.5 + 0.5) * 2)

    local container_children: { ui.Node } = {}
    if alpha > 0.01 then
        container_children[1] = ui.box({
            width = m.grid_w,
            height = m.grid_h,
            margin_top = shift_px,
        }, {
            ui.column({
                gap = WS_SPACING,
            }, row_nodes),
            ui.box({
                position = "absolute",
                left = 0,
                top = 0,
                width = m.grid_w,
                height = m.grid_h,
            }, window_nodes),
        })
    end

    return ui.column({
        align = "center",
    }, {
        ui.box({
            width = cur_w,
            height = cur_h,
            padding = CONTAINER_PAD,
            radius = large_r + CONTAINER_PAD,
            background = ui.with_alpha(colors.ui_surface_container, card_alpha),
            shadow = theme.shadow(4, card_alpha),
            clip = true,
            align = "center",
            justify = "center",
        }, container_children),
    })
end

return M
