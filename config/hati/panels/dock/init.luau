--!strict

local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")
local wm = require("@hati/wm")

local wm_helpers = require("../../lib/wm_helpers")
local shell_state = require("../../services/shell_state")
local theme = require("../../theme")
local icons = require("../../theme/icons")
local preview_mod = require("./preview")
local taskbar_mod = require("./taskbar")

local ICON_SIZE = 32
local TILE_SIZE = 44
local ITEM_GAP = 4
local SEP_W = 11
local DOT_H = 4
local DOT_ROW_H = 7
local BG_PAD_X = 8
local BG_PAD_TOP = 6
local BG_PAD_BOTTOM = 4
local RADIUS = 23
local POD_RADIUS = 18
local OVERHANG_PAD = 96
local PILL_H = TILE_SIZE + DOT_ROW_H + 2 + BG_PAD_TOP + BG_PAD_BOTTOM
local THICKNESS = PILL_H + 6
local HOVER_STRIP = 3
local POD_SPRING: ui.SpringSpec = { damping = 0.92, stiffness = 2200 }
local TRANSPARENT: ui.Color = { 0, 0, 0, 0 }

local function has_active_window(): boolean
    local active = wm.active_window:get()
    return active ~= nil and active.app_id ~= ""
end

local function compute_dock_layout(pinned_count: number, active_count: number): (number, { number })
    local offsets: { number } = {}
    local x = 0
    local first = true

    local function advance(w: number): number
        if not first then
            x += ITEM_GAP
        end
        first = false
        local start_x = x
        x += w
        return start_x
    end

    for _ = 1, pinned_count do
        local sx = advance(TILE_SIZE)
        offsets[#offsets + 1] = sx + TILE_SIZE * 0.5
    end
    if pinned_count > 0 and active_count > 0 then
        advance(SEP_W)
    end
    for _ = 1, active_count do
        local sx = advance(TILE_SIZE)
        offsets[#offsets + 1] = sx + TILE_SIZE * 0.5
    end
    if pinned_count > 0 or active_count > 0 then
        advance(SEP_W)
    end
    advance(TILE_SIZE)

    local row_w = x
    local half = row_w * 0.5
    for i = 1, #offsets do
        offsets[i] -= half
    end
    return row_w + BG_PAD_X * 2, offsets
end

local function compute_window_size(pill_w: number): (number, number)
    local dock_total_w = pill_w + RADIUS * 2
    local max_pod_w = preview_mod.strip_width(preview_mod.MAX_WINDOWS)
    local full_w = math.max(dock_total_w + OVERHANG_PAD * 2, max_pod_w + 32)
    local full_h = THICKNESS + preview_mod.STRIP_HEIGHT + 6
    return full_w, full_h
end

-- TODO(hati): replace clipped thick-border rings once DrawCtx supports paths or concave fillets.
local function draw_ring(dc: ui.DrawCtx, cx: number, cy: number, inner_r: number, col: ui.Color)
    local bw = inner_r + 4
    local outer_r = inner_r + bw
    dc:rect(cx - outer_r, cy - outer_r, outer_r * 2, outer_r * 2, TRANSPARENT, {
        radius = outer_r,
        border_width = bw,
        border_color = col,
    })
end

local function draw_concave_fillet(
    dc: ui.DrawCtx,
    x0: number,
    y0: number,
    r: number,
    corner: "br" | "bl" | "tr" | "tl",
    col: ui.Color
)
    if r < 1 then
        return
    end
    local cx = if corner == "br" or corner == "tr" then x0 else x0 + r
    local cy = if corner == "br" or corner == "bl" then y0 else y0 + r
    local clip_x = if corner == "bl" or corner == "tl" then x0 - 1 else x0
    local clip_y = if corner == "tr" or corner == "tl" then y0 - 1 else y0
    dc:push_clip(clip_x, clip_y, r + 1, r + 1)
    draw_ring(dc, cx, cy, r, col)
    dc:pop_clip()
end

local function draw_overhang_s_concave(
    dc: ui.DrawCtx,
    side: "left" | "right",
    wall_x: number,
    pod_edge_x: number,
    dy: number,
    r: number,
    over: number,
    col: ui.Color
)
    local cy_diff = math.sqrt(math.max(0, 4 * r * over - over * over))
    local y_top = dy - r
    local my = y_top + cy_diff * 0.5
    local y_bot = y_top + cy_diff
    local cx = if side == "right" then wall_x + r else wall_x - r
    local clip_x = if side == "right" then wall_x - 1 else pod_edge_x - 1
    dc:push_clip(clip_x, my, over + 2, (y_bot - my) + 2)
    draw_ring(dc, cx, y_bot, r, col)
    dc:pop_clip()
end

local function draw_shoulder_fillet(
    dc: ui.DrawCtx,
    side: "left" | "right",
    wall_x: number,
    pod_edge_x: number,
    dy: number,
    dock_r: number,
    fillet_r: number,
    col: ui.Color
)
    if fillet_r < 1 then
        return
    end
    local inset = if side == "left" then pod_edge_x - wall_x else wall_x - pod_edge_x
    if inset >= dock_r + fillet_r then
        if side == "left" then
            draw_concave_fillet(dc, pod_edge_x - fillet_r, dy - fillet_r, fillet_r, "br", col)
        else
            draw_concave_fillet(dc, pod_edge_x, dy - fillet_r, fillet_r, "bl", col)
        end
        return
    end
    if inset <= 0 then
        return
    end

    if inset < dock_r then
        local fill_x = if side == "left" then pod_edge_x else wall_x - dock_r
        dc:rect(fill_x, dy - 1, dock_r - inset, dock_r + 1, col)
    end

    local sum_r = dock_r + fillet_r
    local dx = sum_r - inset
    local dy_c = math.sqrt(math.max(0, sum_r * sum_r - dx * dx))
    local cy = dy + dock_r - dy_c
    local t_ratio = dock_r / sum_r
    local ty = dy + dock_r - dy_c * t_ratio
    local clip_h = (ty + 0.5) - cy
    if clip_h < 0.5 then
        return
    end

    local cx = if side == "left" then pod_edge_x - fillet_r else pod_edge_x + fillet_r
    local tx = if side == "left"
        then (wall_x + dock_r) - dx * t_ratio
        else (wall_x - dock_r) + dx * t_ratio
    local clip_x = if side == "left" then tx else pod_edge_x - 1
    local clip_w = if side == "left" then (pod_edge_x + 1) - tx else tx - (pod_edge_x - 1)
    if clip_w >= 0.5 then
        dc:push_clip(clip_x, cy, clip_w, clip_h)
        draw_ring(dc, cx, cy, fillet_r, col)
        dc:pop_clip()
    end
end

local function draw_dock_silhouette(
    dc: ui.DrawCtx,
    ox: number,
    oy: number,
    body_h: number,
    dock_left: number,
    dock_right: number,
    pod_area_h: number,
    pod_left: number,
    pod_w: number,
    col: ui.Color
)
    local R = RADIUS
    local dy = oy + body_h - PILL_H
    local dl = ox + dock_left
    local dr = ox + dock_right
    local dock_w = dock_right - dock_left
    local pl = ox + pod_left
    local pr = pl + pod_w
    local has_pod = pod_area_h > 1
    local open_t = math.clamp(pod_area_h / 36, 0, 1)

    local tl_r = if has_pod and pl <= dl then R * (1 - open_t) else R
    local tr_r = if has_pod and pr >= dr then R * (1 - open_t) else R

    dc:rect(dl, dy, dock_w, PILL_H, col, { radius = { tl_r, tr_r, 0, 0 } })
    draw_concave_fillet(dc, dl - R, oy + body_h - R, R, "br", col)
    draw_concave_fillet(dc, dr, oy + body_h - R, R, "bl", col)

    if not has_pod then
        return
    end

    local prad = math.min(POD_RADIUS, pod_area_h * 0.45, pod_w * 0.3)
    local over_l = math.max(0, dl - pl)
    local over_r = math.max(0, pr - dr)
    local pbl_r = if over_l > 0 then prad else 0
    local pbr_r = if over_r > 0 then prad else 0

    dc:rect(pl, oy, pod_w, pod_area_h, col, {
        radius = { prad, prad, pbr_r, pbl_r },
    })

    local seam_l = math.max(pl, dl)
    local seam_r = math.min(pr, dr)
    if seam_r > seam_l then
        dc:rect(seam_l, dy - 1, seam_r - seam_l, 2, col)
    end

    local max_wall = PILL_H - R
    local fillet_r = math.min(18, math.max(0, pod_area_h - prad))
    local max_over_f = 22 * open_t

    if pl > dl then
        draw_shoulder_fillet(dc, "left", dl, pl, dy, R, fillet_r, col)
    elseif over_l > 0 then
        local fill_w = math.min(prad, pr - dl)
        if fill_w > 0 and open_t > 0.05 then
            dc:rect(dl, dy - prad, fill_w, prad + 1, col)
        end
        if over_l < prad * 2 then
            draw_overhang_s_concave(dc, "left", dl, pl, dy, prad, over_l, col)
        else
            local fl = math.min(max_over_f, over_l - prad, max_wall)
            draw_concave_fillet(dc, dl - fl, dy, fl, "tr", col)
        end
    end

    if pr < dr then
        draw_shoulder_fillet(dc, "right", dr, pr, dy, R, fillet_r, col)
    elseif over_r > 0 then
        local fill_w = math.min(prad, dr - pl)
        if fill_w > 0 and open_t > 0.05 then
            dc:rect(dr - fill_w, dy - prad, fill_w, prad + 1, col)
        end
        if over_r < prad * 2 then
            draw_overhang_s_concave(dc, "right", dr, pr, dy, prad, over_r, col)
        else
            local fr = math.min(max_over_f, over_r - prad, max_wall)
            draw_concave_fillet(dc, dr, dy, fr, "tl", col)
        end
    end
end

local function render_dots(window_count: number, active: boolean, colors: theme.Palette): ui.Node
    if window_count <= 0 then
        return ui.box({ width = TILE_SIZE, height = DOT_ROW_H })
    end
    local shown = math.min(window_count, 3)
    local dots: { ui.Node } = {}
    for i = 1, shown do
        local is_primary = active and i == 1
        dots[#dots + 1] = ui.box({
            width = if is_primary then 14 else 5,
            height = DOT_H,
            radius = 999,
            background = if active then colors.primary else ui.with_alpha(colors.on_surface_variant, 0.55),
        })
    end
    return ui.row({
        width = TILE_SIZE,
        height = DOT_ROW_H,
        gap = 3,
        align = "center",
        justify = "center",
    }, dots)
end

local function render_app_icon(entry: taskbar_mod.DockEntry, colors: theme.Palette): ui.Node
    if entry.icon_path ~= nil then
        return ui.icon(entry.icon_path, {
            size = ICON_SIZE,
            radius = math.floor(ICON_SIZE * 0.24),
        })
    end
    local glyph = (if #entry.label > 0 then entry.label:sub(1, 1) else "?"):upper()
    return ui.box({
        width = ICON_SIZE,
        height = ICON_SIZE,
        radius = math.floor(ICON_SIZE * 0.28),
        background = colors.primary_container,
        justify = "center",
        align = "center",
    }, {
        ui.text(glyph, {
            font_size = math.max(12, math.floor(ICON_SIZE * 0.48)),
            color = colors.on_primary_container,
        }),
    })
end

local function spawn_dock_window(output_name: string?, taskbar: taskbar_mod.Taskbar): () -> ()
    local out_key = output_name or "__default__"
    local hovered = state.signal(false)
    local preview_entry_sig = state.signal(nil :: taskbar_mod.DockEntry?)
    local preview_open_sig = state.signal(false)
    local anchor_dx_sig = state.signal(0)

    local open_prev_timer: number? = nil
    local collapse_timer: number? = nil
    local previews_started = false

    local function cancel_timer(tid: number?): number?
        if tid ~= nil then
            time.cancel(tid)
        end
        return nil
    end

    local function start_wm_previews()
        if not previews_started and wm.previews_available() then
            previews_started = true
            pcall(wm.start_previews)
        end
    end

    local function stop_wm_previews()
        if previews_started then
            previews_started = false
            if not shell_state.overview:peek() then
                pcall(wm.stop_previews)
            end
        end
    end

    local function close_preview_now()
        open_prev_timer = cancel_timer(open_prev_timer)
        if preview_open_sig:peek() then
            preview_open_sig:set(false)
        end
    end

    local function open_preview_for(entry: taskbar_mod.DockEntry, dx: number)
        if #entry.windows <= 0 then
            close_preview_now()
            return
        end
        start_wm_previews()
        anchor_dx_sig:set(dx)
        local cur_entry = preview_entry_sig:peek()
        if cur_entry == nil or cur_entry.app_id:lower() ~= entry.app_id:lower() then
            preview_entry_sig:set(entry)
        end
        if not preview_open_sig:peek() then
            preview_open_sig:set(true)
        end
    end

    local function on_app_hover(entry: taskbar_mod.DockEntry, dx: number, is_over: boolean)
        if is_over and #entry.windows > 0 then
            open_prev_timer = cancel_timer(open_prev_timer)
            if preview_open_sig:peek() then
                open_preview_for(entry, dx)
            else
                local target = entry
                open_prev_timer = time.after(50, function()
                    open_prev_timer = nil
                    if hovered:peek() and #target.windows > 0 then
                        open_preview_for(target, dx)
                    end
                end)
            end
        elseif not is_over then
            open_prev_timer = cancel_timer(open_prev_timer)
        end
    end

    local init_entries = taskbar.entries:peek()
    local init_pill_w = compute_dock_layout(#init_entries.pinned, #init_entries.active)
    local init_w, init_h = compute_window_size(init_pill_w)

    local function is_revealed(): boolean
        if preview_open_sig:get() then
            return true
        end
        if output_name ~= nil and wm_helpers.has_fullscreen_on_output(output_name) then
            return hovered:get()
        end
        return hovered:get() or (not has_active_window())
    end

    local function render_app_button(
        entry: taskbar_mod.DockEntry,
        idx: number,
        dx: number,
        colors: theme.Palette
    ): ui.Node
        local key = wm_helpers.output_key(out_key, "dock_app_" .. entry.app_id .. "_" .. tostring(idx))
        local inter = ui.interaction(key)
        local prev_entry = preview_entry_sig:get()
        local is_previewing = preview_open_sig:get()
            and prev_entry ~= nil
            and prev_entry.app_id:lower() == entry.app_id:lower()
        local bg: ui.Color? = if inter.pressed
            then colors.secondary_container_active
            elseif inter.hovered or is_previewing then colors.layer2_hover
            elseif entry.active then ui.with_alpha(colors.secondary_container, 0.72)
            else nil

        return ui.column({
            key = key,
            align = "center",
            justify = "end",
            gap = 2,
            cursor = "pointer",
            on_hover = function(is_over: boolean)
                on_app_hover(entry, dx, is_over)
            end,
            on_click = function()
                close_preview_now()
                taskbar.focus_or_launch(entry)
            end,
            on_middle_click = function()
                close_preview_now()
                taskbar.launch(entry)
            end,
            on_right_click = function()
                close_preview_now()
                taskbar.toggle_pin(entry.app_id)
            end,
        }, {
            ui.box({
                width = TILE_SIZE,
                height = TILE_SIZE,
                radius = 15,
                background = bg,
                justify = "center",
                align = "center",
            }, {
                render_app_icon(entry, colors),
            }),
            render_dots(#entry.windows, entry.active, colors),
        })
    end

    local function render_separator(colors: theme.Palette): ui.Node
        return ui.box({
            width = 1,
            height = 24,
            margin_x = 5,
            margin_bottom = DOT_ROW_H + 10,
            align_self = "end",
            background = ui.with_alpha(colors.outline_variant, 0.45),
        })
    end

    local function render_apps_button(colors: theme.Palette): ui.Node
        local key = wm_helpers.output_key(out_key, "dock_apps_button")
        local inter = ui.interaction(key)
        local overview_open = shell_state.overview:get()
        local bg = if overview_open
            then (if inter.pressed then colors.primary_active elseif inter.hovered then colors.primary_hover else colors.primary)
            elseif inter.pressed then colors.secondary_container_active
            elseif inter.hovered then colors.secondary_container_hover
            else colors.secondary_container
        local fg = if overview_open then colors.on_primary else colors.on_secondary_container
        local rad = ui.spring(
            key .. "_r",
            if overview_open then 14 else 22,
            theme.m3e:get().motion.fast_spatial
        )

        return ui.column({
            key = key,
            align = "center",
            justify = "end",
            gap = 2,
            cursor = "pointer",
            on_hover = function(is_over: boolean)
                if is_over then
                    close_preview_now()
                end
            end,
            on_click = function()
                close_preview_now()
                shell_state.toggle("overview", true)
            end,
        }, {
            ui.box({
                width = TILE_SIZE,
                height = TILE_SIZE,
                radius = math.floor(rad + 0.5),
                background = bg,
                justify = "center",
                align = "center",
            }, {
                icons.node("apps", {
                    size = 22,
                    color = fg,
                    filled = overview_open,
                }),
            }),
            ui.box({ width = TILE_SIZE, height = DOT_ROW_H }),
        })
    end

    local function render(w: ui.Window): ui.Node
        local colors = theme.colors:get()
        local motion = theme.m3e:get().motion
        local entries = taskbar.entries:get()
        local revealed = is_revealed()

        local actual_w = w.width
        local actual_h = w.height
        local pill_w, offsets = compute_dock_layout(#entries.pinned, #entries.active)

        local prev_open = preview_open_sig:get()
        local prev_entry = preview_entry_sig:get()
        local prev_wins: { wm.WindowInfo } = if prev_entry ~= nil
            then preview_mod.live_windows_for(prev_entry.app_id)
            else {}
        local show_preview = prev_open and prev_entry ~= nil and #prev_wins > 0
        if show_preview then
            local _rev = wm.previews_revision:get()
        end

        local total_pod_h = preview_mod.STRIP_HEIGHT
        local smooth_area_h = ui.spring(
            wm_helpers.output_key(out_key, "dock_pod_h"),
            if show_preview then total_pod_h else 0,
            POD_SPRING
        )
        local area_h_px = math.max(0, math.floor(smooth_area_h + 0.5))
        local pod_t = math.clamp(smooth_area_h / total_pod_h, 0, 1)

        local target_pod_w = if show_preview
            then preview_mod.strip_width(#prev_wins)
            else math.max(120, math.min(pill_w - RADIUS * 2, preview_mod.strip_width(1)))
        local smooth_pod_w = ui.spring(
            wm_helpers.output_key(out_key, "dock_pod_w"),
            target_pod_w,
            POD_SPRING
        )
        local pod_w_px = math.max(120, math.floor(smooth_pod_w + 0.5))

        local dock_pill_left = math.floor((actual_w - pill_w) * 0.5)
        local dock_pill_right = dock_pill_left + pill_w

        local max_dx = if show_preview
            then math.max(0, (actual_w - pod_w_px) * 0.5 - 8)
            else math.max(0, (pill_w - pod_w_px) * 0.5 - RADIUS)
        local target_pod_dx = math.clamp(anchor_dx_sig:get(), -max_dx, max_dx)
        local smooth_pod_dx = ui.spring(
            wm_helpers.output_key(out_key, "dock_pod_dx"),
            target_pod_dx,
            POD_SPRING
        )
        local pod_left_px = math.max(0, math.floor((actual_w * 0.5 + smooth_pod_dx - pod_w_px * 0.5) + 0.5))

        if actual_h <= HOVER_STRIP then
            w:input_region(nil)
        else
            local dock_x = math.max(0, dock_pill_left - RADIUS)
            local dock_y = math.max(0, actual_h - PILL_H - 8)
            local rects: { ui.InputRect } = {
                {
                    x = dock_x,
                    y = dock_y,
                    w = math.min(actual_w, dock_pill_right + RADIUS) - dock_x,
                    h = actual_h - dock_y,
                },
            }
            if area_h_px > 2 then
                local pod_x = math.max(0, pod_left_px - 8)
                local pod_y = math.max(0, actual_h - PILL_H - area_h_px - 8)
                rects[2] = {
                    x = pod_x,
                    y = pod_y,
                    w = math.min(actual_w, pod_left_px + pod_w_px + 8) - pod_x,
                    h = actual_h - pod_y,
                }
            end
            w:input_region(rects)
        end

        local hidden_offset = THICKNESS + 16
        local slide = ui.spring(
            wm_helpers.output_key(out_key, "dock_slide"),
            if revealed then 0 else hidden_offset,
            motion.fast_effects
        )
        local slide_px = math.max(0, math.floor(slide + 0.5))

        local icon_children: { ui.Node } = {}
        local idx = 0

        for _, e in ipairs(entries.pinned) do
            idx += 1
            icon_children[#icon_children + 1] = render_app_button(e, idx, offsets[idx] or 0, colors)
        end

        if #entries.pinned > 0 and #entries.active > 0 then
            icon_children[#icon_children + 1] = render_separator(colors)
        end

        for _, e in ipairs(entries.active) do
            idx += 1
            icon_children[#icon_children + 1] = render_app_button(e, idx, offsets[idx] or 0, colors)
        end

        if #entries.pinned > 0 or #entries.active > 0 then
            icon_children[#icon_children + 1] = render_separator(colors)
        end
        icon_children[#icon_children + 1] = render_apps_button(colors)

        local body_h = PILL_H + area_h_px
        local layer0_col = colors.layer0

        local content_rows: { ui.Node } = {}
        if area_h_px > 2 and prev_entry ~= nil and #prev_wins > 0 then
            content_rows[#content_rows + 1] = ui.box({
                width = actual_w,
                height = area_h_px,
                clip = true,
                justify = "start",
                align = "start",
            }, {
                ui.box({
                    width = pod_w_px,
                    height = preview_mod.STRIP_HEIGHT,
                    margin_left = pod_left_px,
                    clip = true,
                    justify = "center",
                    align = "center",
                }, {
                    preview_mod.render_strip(out_key, prev_entry, prev_wins, colors, pod_t * pod_t, close_preview_now),
                }),
            })
        end

        content_rows[#content_rows + 1] = ui.row({
            width = actual_w,
            height = PILL_H,
            justify = "center",
            align = "end",
            padding_top = BG_PAD_TOP,
            padding_bottom = BG_PAD_BOTTOM,
        }, {
            ui.row({
                gap = ITEM_GAP,
                align = "end",
                justify = "center",
            }, icon_children),
        })

        local dock_body = ui.stack({
            width = actual_w,
            height = body_h,
            margin_bottom = -slide_px,
        }, {
            ui.canvas({
                key = wm_helpers.output_key(out_key, "dock_bg_canvas"),
                position = "absolute",
                left = 0,
                top = 0,
                width = actual_w,
                height = body_h,
            }, function(dc: ui.DrawCtx, box: ui.Box)
                draw_dock_silhouette(
                    dc,
                    box.x,
                    box.y,
                    box.h,
                    dock_pill_left,
                    dock_pill_right,
                    area_h_px,
                    pod_left_px,
                    pod_w_px,
                    layer0_col
                )
            end),
            ui.column({
                width = actual_w,
                height = body_h,
                justify = "end",
                align = "start",
            }, content_rows),
        })

        return ui.column({
            width = "100%",
            height = "100%",
            clip = true,
            justify = "end",
            align = "center",
        }, dock_body)
    end

    local win = ui.window({
        layer = "top",
        anchor = { "bottom" },
        width = init_w,
        height = init_h,
        exclusive_zone = 0,
        keyboard = "none",
        namespace = "hati:dock",
        output = output_name,
    }, render)

    local last_w = init_w
    local last_h = init_h
    local collapsed_sig = state.signal(false)

    local function leave_dock()
        if hovered:peek() then
            hovered:set(false)
        end
        close_preview_now()
    end

    win:on("move", function()
        if not hovered:peek() then
            hovered:set(true)
        end
    end)

    win:on("leave", leave_dock)

    local stop_collapse = state.effect(function()
        local rev = is_revealed()
        collapse_timer = cancel_timer(collapse_timer)
        if rev then
            collapsed_sig:set(false)
        else
            collapse_timer = time.after(220, function()
                collapse_timer = nil
                if not is_revealed() then
                    collapsed_sig:set(true)
                    preview_entry_sig:set(nil)
                    stop_wm_previews()
                end
            end)
        end
        return nil
    end)

    local stop_layout = state.effect(function()
        local entries = taskbar.entries:get()
        local collapsed = collapsed_sig:get()
        local pill_w = compute_dock_layout(#entries.pinned, #entries.active)
        local w, h = compute_window_size(pill_w)
        if collapsed then
            w = pill_w + RADIUS * 2
            h = HOVER_STRIP
        end
        if w ~= last_w or h ~= last_h then
            last_w = w
            last_h = h
            win:configure({
                anchor = { "bottom" },
                width = w,
                height = h,
                exclusive_zone = 0,
            })
        end
        return nil
    end)

    return function()
        open_prev_timer = cancel_timer(open_prev_timer)
        collapse_timer = cancel_timer(collapse_timer)
        stop_wm_previews()
        stop_collapse()
        stop_layout()
        win:delete()
    end
end

local function start(): (() -> ())?
    local taskbar = taskbar_mod.create()
    local active_windows: { [string]: () -> () } = {}

    local stop_outputs = state.effect(function()
        local names = shell_state.outputs:get()
        local wanted: { [string]: boolean } = {}
        if #names == 0 then
            wanted["__default__"] = true
        else
            for _, name in ipairs(names) do
                wanted[name] = true
            end
        end

        for key, cleanup in pairs(active_windows) do
            if not wanted[key] then
                cleanup()
                active_windows[key] = nil
            end
        end

        for key in pairs(wanted) do
            if active_windows[key] == nil then
                local out_arg: string? = if key == "__default__" then nil else key
                active_windows[key] = spawn_dock_window(out_arg, taskbar)
            end
        end
        return nil
    end)

    return function()
        stop_outputs()
        for key, cleanup in pairs(active_windows) do
            cleanup()
            active_windows[key] = nil
        end
    end
end

return {
    name = "dock",
    start = start,
}
