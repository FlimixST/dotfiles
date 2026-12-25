--!strict

local process = require("@hati/process")
local state = require("@hati/state")
local ui = require("@hati/ui")
local wm = require("@hati/wm")

local paths = require("../../lib/paths")
local shell_state = require("../../services/shell_state")
local theme = require("../../theme")
local fonts = require("../../theme/fonts")
local canvas = require("./canvas")
local lens = require("./lens")
local toolbar = require("./toolbar")
local tools = require("./tools")

type OverlayEntry = {
    has_sel: () -> boolean,
    is_editing: () -> boolean,
    handle_key: (name: string, key_text: string, mods: ui.Modifiers) -> (),
}

local function start(): (() -> ())?
    local overlay_wins: { ui.Window } = {}
    local overlay_entries: { OverlayEntry } = {}
    local active_overlay: OverlayEntry? = nil
    local captured_pixmaps: { ui.Pixmap } = {}

    local function cleanup_all()
        for _, w in ipairs(overlay_wins) do
            pcall(function()
                w:delete()
            end)
        end
        table.clear(overlay_wins)
        table.clear(overlay_entries)
        active_overlay = nil
        for _, pixmap in ipairs(captured_pixmaps) do
            pixmap:release()
        end
        table.clear(captured_pixmaps)
    end

    local function dismiss()
        shell_state.close("region_selector")
        cleanup_all()
    end

    local function create_overlay_for_output(
        output_name: string,
        shot: ui.Pixmap,
        is_primary: boolean
    )
        local capture_uri = shot.uri
        local img_w = shot.width
        local img_h = shot.height
        local has_sel = state.signal(false)
        local sel_x = state.signal(0)
        local sel_y = state.signal(0)
        local sel_w = state.signal(0)
        local sel_h = state.signal(0)
        local active_tool = state.signal("select")
        local color_idx = state.signal(1)
        local size_idx = state.signal(2)
        local next_num = state.signal(1)
        local annotations_sig = state.signal({} :: { tools.Annotation })
        local redo_sig = state.signal({} :: { tools.Annotation })
        local draft_sig = state.signal(nil :: tools.Annotation?)
        local mosaic_rev = state.signal(0)
        local hovered_win = state.signal(nil :: tools.WinRect?)
        local text_editing = state.signal(false)
        local text_x = state.signal(0)
        local text_y = state.signal(0)
        local text_buf = state.signal("")
        local drag_mode = state.signal("idle")
        local canvas_cursor = state.signal("crosshair" :: ui.CursorShape)

        local resize_handle = 0
        local drag_start_x = 0
        local drag_start_y = 0
        local orig_x = 0
        local orig_y = 0
        local orig_w = 0
        local orig_h = 0
        local screen_w = 1920
        local screen_h = 1080

        local function get_visible_windows(): { tools.WinRect }
            local out: { tools.WinRect } = {}
            for _, w in ipairs(wm.windows:peek()) do
                if w.output == "" or w.output == output_name then
                    if w.width > 10 and w.height > 10 then
                        out[#out + 1] = { x = w.x, y = w.y, w = w.width, h = w.height }
                    end
                end
            end
            return out
        end

        local function window_at(px: number, py: number): tools.WinRect?
            for _, r in ipairs(get_visible_windows()) do
                if px >= r.x and px <= r.x + r.w and py >= r.y and py <= r.y + r.h then
                    return r
                end
            end
            return nil
        end

        local function push_annotation(item: tools.Annotation)
            local list = table.clone(annotations_sig:peek())
            list[#list + 1] = item
            annotations_sig:set(list)
            redo_sig:set({})
        end

        local function undo()
            local list = table.clone(annotations_sig:peek())
            if #list == 0 then
                return
            end
            local popped = table.remove(list)
            if popped ~= nil then
                if popped.kind == "number" and next_num:peek() > 1 then
                    next_num:set(next_num:peek() - 1)
                end
                local r = table.clone(redo_sig:peek())
                r[#r + 1] = popped
                redo_sig:set(r)
            end
            annotations_sig:set(list)
        end

        local function redo()
            local r = table.clone(redo_sig:peek())
            if #r == 0 then
                return
            end
            local popped = table.remove(r)
            if popped ~= nil then
                if popped.kind == "number" then
                    next_num:set(next_num:peek() + 1)
                end
                local list = table.clone(annotations_sig:peek())
                list[#list + 1] = popped
                annotations_sig:set(list)
            end
            redo_sig:set(r)
        end

        local function commit_text()
            if not text_editing:peek() then
                return
            end
            local val = text_buf:peek()
            text_editing:set(false)
            text_buf:set("")
            if val == "" then
                return
            end
            local pal = tools.PALETTE[color_idx:peek()] or tools.PALETTE[1]
            local tx = text_x:peek()
            local ty = text_y:peek()
            push_annotation({
                kind = "text",
                x0 = tx,
                y0 = ty,
                x1 = tx,
                y1 = ty,
                color_hex = pal.hex,
                color_rgba = pal.rgba,
                stroke = tools.STROKE_WIDTHS[size_idx:peek()] or 5,
                font_size = tools.FONT_SIZES[size_idx:peek()] or 26,
                radius = tools.NUMBER_RADII[size_idx:peek()] or 16,
                text = val,
            })
        end

        local function do_export(mode: string)
            commit_text()
            local sx = sel_x:peek()
            local sy = sel_y:peek()
            local sw = sel_w:peek()
            local sh = sel_h:peek()
            if not has_sel:peek() or sw < 2 or sh < 2 then
                return
            end

            local scale = if screen_w > 0 then (img_w / screen_w) else 1.0
            local out_w = math.max(1, math.floor(sw * scale + 0.5))
            local out_h = math.max(1, math.floor(sh * scale + 0.5))
            local annots = annotations_sig:peek()
            local ts = tostring(os.date("%Y-%m-%d_%H-%M-%S"))

            local out_path: string? = nil
            local copy_clip = mode == "copy" or mode == "save"
            if mode == "save" then
                local dir = paths.pictures .. "/Screenshots"
                paths.ensure_dir(dir)
                out_path = dir .. "/Screenshot_" .. ts .. ".png"
            elseif mode == "lens" then
                out_path = paths.runtime .. "/hati-shot-" .. ts .. "-" .. tostring(math.random(1000, 9999)) .. ".png"
            end

            local ok, err = ui.capture.export(out_w, out_h, function(dc: ui.DrawCtx)
                dc:image(-sx, -sy, screen_w, screen_h, capture_uri, { fit = "cover" })
                for _, a in ipairs(annots) do
                    canvas.draw_annotation(dc, a, fonts.bold, -sx, -sy)
                end
            end, {
                path = out_path,
                clipboard = copy_clip,
                scale = scale,
            })

            if ok then
                if mode == "copy" then
                    -- CLI: notify-send - confirm screenshot copied to clipboard
                    process.spawn({ "notify-send", "-a", "hati", "Screenshot copied", "Copied to clipboard" })
                elseif mode == "save" and out_path ~= nil then
                    -- CLI: notify-send - confirm screenshot saved to file
                    process.spawn({ "notify-send", "-a", "hati", "-i", out_path, "Screenshot saved", out_path })
                elseif mode == "lens" and out_path ~= nil then
                    lens.open(out_path)
                end
            elseif err ~= nil then
                print("[region_selector] export failed: " .. tostring(err))
            end
            dismiss()
        end

        local win = ui.window({
            layer = "overlay",
            output = output_name,
            anchor = { "top", "right", "bottom", "left" },
            exclusive_zone = -1,
            keyboard = if is_primary then "exclusive" else "on_demand",
            namespace = "hati:regionSelector",
        }, function(): ui.Node
            local colors = theme.colors:get()
            local has = has_sel:get()
            local sx = sel_x:get()
            local sy = sel_y:get()
            local sw = sel_w:get()
            local sh = sel_h:get()
            local tool = active_tool:get()
            local cidx = color_idx:get()
            local sidx = size_idx:get()
            local annots = annotations_sig:get()
            local redos = redo_sig:get()
            local draft = draft_sig:get()
            local _mrev = mosaic_rev:get()
            local hwin = hovered_win:get()
            local dmode = drag_mode:get()
            local is_text = text_editing:get()
            local tbuf = text_buf:get()
            local cur_cursor = canvas_cursor:get()

            local layers: { ui.Node } = {}

            layers[#layers + 1] = ui.canvas({
                key = "rs_canvas_" .. output_name,
                position = "absolute",
                left = 0,
                top = 0,
                width = "100%",
                height = "100%",
                cursor = cur_cursor,
                on_press = function(px: number, py: number, _box: ui.Box, btn: string)
                    if btn == "right" then
                        if has_sel:peek() then
                            has_sel:set(false)
                            annotations_sig:set({})
                            redo_sig:set({})
                            draft_sig:set(nil)
                            text_editing:set(false)
                            active_tool:set("select")
                        else
                            dismiss()
                        end
                        return
                    end
                    commit_text()
                    drag_start_x = px
                    drag_start_y = py

                    if not has_sel:peek() then
                        drag_mode:set("create")
                        sel_x:set(px)
                        sel_y:set(py)
                        sel_w:set(0)
                        sel_h:set(0)
                        hovered_win:set(nil)
                        return
                    end

                    local cur_tool = active_tool:peek()
                    local cx = sel_x:peek()
                    local cy = sel_y:peek()
                    local cw = sel_w:peek()
                    local ch = sel_h:peek()

                    if cur_tool == "select" then
                        local h = tools.handle_at(px, py, cx, cy, cw, ch)
                        if h > 0 then
                            resize_handle = h
                            orig_x, orig_y, orig_w, orig_h = cx, cy, cw, ch
                            drag_mode:set("resize")
                            return
                        end
                        if px >= cx and px <= cx + cw and py >= cy and py <= cy + ch then
                            orig_x, orig_y, orig_w, orig_h = cx, cy, cw, ch
                            drag_mode:set("move")
                            return
                        end
                        drag_mode:set("create")
                        sel_x:set(px)
                        sel_y:set(py)
                        sel_w:set(0)
                        sel_h:set(0)
                        annotations_sig:set({})
                        redo_sig:set({})
                        return
                    end

                    local pal = tools.PALETTE[color_idx:peek()] or tools.PALETTE[1]
                    local sw_px = tools.STROKE_WIDTHS[size_idx:peek()] or 5
                    local fs_px = tools.FONT_SIZES[size_idx:peek()] or 26
                    local nr_px = tools.NUMBER_RADII[size_idx:peek()] or 16

                    if cur_tool == "number" then
                        local n = next_num:peek()
                        next_num:set(n + 1)
                        push_annotation({
                            kind = "number",
                            x0 = px,
                            y0 = py,
                            x1 = px,
                            y1 = py,
                            color_hex = pal.hex,
                            color_rgba = pal.rgba,
                            stroke = sw_px,
                            font_size = fs_px,
                            radius = nr_px,
                            number = n,
                        })
                        return
                    elseif cur_tool == "text" then
                        text_x:set(px)
                        text_y:set(py)
                        text_buf:set("")
                        text_editing:set(true)
                        return
                    end

                    drag_mode:set("draw")
                    draft_sig:set({
                        kind = cur_tool,
                        x0 = px,
                        y0 = py,
                        x1 = px,
                        y1 = py,
                        color_hex = pal.hex,
                        color_rgba = pal.rgba,
                        stroke = sw_px,
                        font_size = fs_px,
                        radius = nr_px,
                        points = if cur_tool == "brush" then { { x = px, y = py } } else nil,
                    })
                end,
                on_drag = function(px: number, py: number)
                    local m = drag_mode:peek()
                    if m == "create" then
                        local nx = math.min(drag_start_x, px)
                        local ny = math.min(drag_start_y, py)
                        local nw = math.abs(px - drag_start_x)
                        local nh = math.abs(py - drag_start_y)
                        sel_x:set(nx)
                        sel_y:set(ny)
                        sel_w:set(nw)
                        sel_h:set(nh)
                        if nw >= 3 or nh >= 3 then
                            has_sel:set(true)
                        end
                    elseif m == "move" then
                        local dx = px - drag_start_x
                        local dy = py - drag_start_y
                        sel_x:set(math.clamp(orig_x + dx, 0, math.max(0, screen_w - orig_w)))
                        sel_y:set(math.clamp(orig_y + dy, 0, math.max(0, screen_h - orig_h)))
                    elseif m == "resize" then
                        local l = orig_x
                        local t = orig_y
                        local r = orig_x + orig_w
                        local b = orig_y + orig_h
                        local h = resize_handle
                        if h == 1 or h == 7 or h == 8 then
                            l = math.clamp(px, 0, r - 8)
                        end
                        if h == 3 or h == 4 or h == 5 then
                            r = math.clamp(px, l + 8, screen_w)
                        end
                        if h == 1 or h == 2 or h == 3 then
                            t = math.clamp(py, 0, b - 8)
                        end
                        if h == 5 or h == 6 or h == 7 then
                            b = math.clamp(py, t + 8, screen_h)
                        end
                        sel_x:set(l)
                        sel_y:set(t)
                        sel_w:set(r - l)
                        sel_h:set(b - t)
                    elseif m == "draw" then
                        local d = draft_sig:peek()
                        if d ~= nil then
                            local copy = table.clone(d)
                            copy.x1 = px
                            copy.y1 = py
                            if copy.kind == "brush" and copy.points ~= nil then
                                local pts = table.clone(copy.points)
                                local last = pts[#pts]
                                if last == nil or math.abs(px - last.x) + math.abs(py - last.y) >= 2.5 then
                                    pts[#pts + 1] = { x = px, y = py }
                                end
                                copy.points = pts
                            end
                            draft_sig:set(copy)
                        end
                    end
                end,
                on_release = function(px: number, py: number)
                    local m = drag_mode:peek()
                    drag_mode:set("idle")
                    resize_handle = 0
                    if m == "create" then
                        if sel_w:peek() < 4 or sel_h:peek() < 4 then
                            local w = window_at(px, py)
                            if w ~= nil then
                                sel_x:set(w.x)
                                sel_y:set(w.y)
                                sel_w:set(w.w)
                                sel_h:set(w.h)
                                has_sel:set(true)
                                hovered_win:set(nil)
                            else
                                has_sel:set(false)
                            end
                        else
                            has_sel:set(true)
                        end
                    elseif m == "draw" then
                        local d = draft_sig:peek()
                        draft_sig:set(nil)
                        if d ~= nil then
                            if d.kind == "blur" then
                                local bx = math.min(d.x0, d.x1)
                                local by = math.min(d.y0, d.y1)
                                local bw = math.abs(d.x1 - d.x0)
                                local bh = math.abs(d.y1 - d.y0)
                                if bw >= 4 and bh >= 4 then
                                    local sx_scale = if screen_w > 0 then (img_w / screen_w) else 1.0
                                    local sy_scale = if screen_h > 0 then (img_h / screen_h) else 1.0
                                    local mx = math.max(0, math.floor(bx * sx_scale + 0.5))
                                    local my = math.max(0, math.floor(by * sy_scale + 0.5))
                                    local mw = math.max(1, math.floor(bw * sx_scale + 0.5))
                                    local mh = math.max(1, math.floor(bh * sy_scale + 0.5))
                                    local patch = shot:mosaic(mx, my, mw, mh, 12)
                                    if patch ~= nil then
                                        d.mosaic_path = patch.uri
                                        captured_pixmaps[#captured_pixmaps + 1] = patch
                                        mosaic_rev:set(mosaic_rev:peek() + 1)
                                    end
                                end
                            end
                            push_annotation(d)
                        end
                    end
                end,
            }, function(dc: ui.DrawCtx, box: ui.Box)
                screen_w = box.w
                screen_h = box.h

                dc:image(box.x, box.y, box.w, box.h, capture_uri, { fit = "cover" })

                local dim_col = if has then { 0, 0, 0, 134 } else { 0, 0, 0, 92 }
                if has and sw >= 1 and sh >= 1 then
                    -- Dim only the 4 outer bands so the selected area stays crisp.
                    dc:rect(box.x, box.y, box.w, sy, dim_col)
                    dc:rect(box.x, box.y + sy + sh, box.w, math.max(0, box.h - sy - sh), dim_col)
                    dc:rect(box.x, box.y + sy, sx, sh, dim_col)
                    dc:rect(box.x + sx + sw, box.y + sy, math.max(0, box.w - sx - sw), sh, dim_col)

                    dc:push_clip(box.x + sx, box.y + sy, sw, sh)
                    for _, a in ipairs(annots) do
                        canvas.draw_annotation(dc, a, fonts.bold)
                    end
                    if draft ~= nil then
                        canvas.draw_annotation(dc, draft, fonts.bold)
                    end
                    dc:pop_clip()

                    dc:rect(box.x + sx, box.y + sy, sw, sh, { 0, 0, 0, 0 }, {
                        border_width = 2,
                        border_color = colors.primary,
                    })

                    if tool == "select" then
                        for i = 1, 8 do
                            local hx, hy = tools.handle_coords(sx, sy, sw, sh, i)
                            dc:rect(box.x + hx - 5, box.y + hy - 5, 10, 10, colors.on_primary, {
                                radius = 5,
                                border_width = 2,
                                border_color = colors.primary,
                            })
                        end
                    end
                else
                    dc:rect(box.x, box.y, box.w, box.h, dim_col)
                    if dmode == "idle" and hwin ~= nil then
                        dc:rect(
                            box.x + hwin.x,
                            box.y + hwin.y,
                            hwin.w,
                            hwin.h,
                            ui.with_alpha(colors.primary, 0.16),
                            {
                                radius = 6,
                                border_width = 2,
                                border_color = colors.primary,
                            }
                        )
                    end
                end
            end)

            if not has and dmode == "idle" then
                layers[#layers + 1] = toolbar.render_hint(colors)
            end

            if has and sw >= 1 and sh >= 1 then
                layers[#layers + 1] = toolbar.render_size_badge(colors, sx, sy, sw, sh, screen_w)
            end

            if is_text then
                layers[#layers + 1] = toolbar.render_text_input(
                    colors,
                    text_x:get(),
                    text_y:get(),
                    tbuf,
                    cidx,
                    screen_w,
                    screen_h
                )
            end

            local toolbar_visible = has and (dmode == "idle" or dmode == "draw")
            if toolbar_visible then
                local tb_layers = toolbar.render_floating({
                    colors = colors,
                    screen_w = screen_w,
                    screen_h = screen_h,
                    sx = sx,
                    sy = sy,
                    sw = sw,
                    sh = sh,
                    tool = tool,
                    color_idx = cidx,
                    size_idx = sidx,
                    can_undo = #annots > 0,
                    can_redo = #redos > 0,
                    on_select_tool = function(id: string)
                        commit_text()
                        active_tool:set(id)
                    end,
                    on_undo = undo,
                    on_redo = redo,
                    on_copy = function()
                        do_export("copy")
                    end,
                    on_save = function()
                        do_export("save")
                    end,
                    on_lens = function()
                        do_export("lens")
                    end,
                    on_close = dismiss,
                    on_select_color = function(idx: number)
                        color_idx:set(idx)
                    end,
                    on_select_size = function(idx: number)
                        size_idx:set(idx)
                    end,
                })
                for _, node in ipairs(tb_layers) do
                    layers[#layers + 1] = node
                end
            end

            return ui.stack({
                width = "100%",
                height = "100%",
            }, layers)
        end)

        local function handle_key(name: string, key_text: string, mods: ui.Modifiers)
            local ctrl = mods.ctrl
            local shift = mods.shift

            if text_editing:peek() then
                if name == "Escape" then
                    text_editing:set(false)
                    text_buf:set("")
                elseif name == "Return" or name == "KP_Enter" then
                    commit_text()
                elseif name == "BackSpace" then
                    text_buf:set(tools.pop_utf8_char(text_buf:peek()))
                elseif not ctrl and #key_text > 0 then
                    local b = string.byte(key_text, 1)
                    if b >= 32 and b ~= 127 then
                        text_buf:set(text_buf:peek() .. key_text)
                    end
                end
                return
            end

            if name == "Escape" then
                if active_tool:peek() ~= "select" then
                    active_tool:set("select")
                else
                    dismiss()
                end
            elseif ctrl and (name == "z" or name == "Z" or name == "Cyrillic_ya" or name == "Cyrillic_YA") then
                if shift then
                    redo()
                else
                    undo()
                end
            elseif ctrl and (name == "y" or name == "Y" or name == "Cyrillic_en" or name == "Cyrillic_EN") then
                redo()
            elseif ctrl and (name == "c" or name == "C" or name == "Cyrillic_es" or name == "Cyrillic_ES") then
                do_export("copy")
            elseif ctrl and (name == "s" or name == "S" or name == "Cyrillic_yeru" or name == "Cyrillic_YERU") then
                do_export("save")
            elseif name == "Return" or name == "KP_Enter" then
                if not has_sel:peek() then
                    sel_x:set(0)
                    sel_y:set(0)
                    sel_w:set(screen_w)
                    sel_h:set(screen_h)
                    has_sel:set(true)
                else
                    do_export("copy")
                end
            end
        end

        local entry: OverlayEntry = {
            has_sel = function(): boolean
                return has_sel:peek()
            end,
            is_editing = function(): boolean
                return text_editing:peek()
            end,
            handle_key = handle_key,
        }
        overlay_entries[#overlay_entries + 1] = entry
        if is_primary or active_overlay == nil then
            active_overlay = entry
        end

        win:on("move", function(px: number, py: number)
            active_overlay = entry
            local mode = drag_mode:peek()
            if not has_sel:peek() and mode == "idle" then
                hovered_win:set(window_at(px, py))
            end
            local next_cursor: ui.CursorShape = "crosshair"
            local tool = active_tool:peek()
            if mode == "move" then
                next_cursor = "grabbing"
            elseif mode == "resize" then
                next_cursor = tools.cursor_for_handle(resize_handle)
            elseif tool == "text" then
                next_cursor = "text"
            elseif tool == "select" and has_sel:peek() and mode == "idle" then
                local sx, sy, sw, sh = sel_x:peek(), sel_y:peek(), sel_w:peek(), sel_h:peek()
                local h = tools.handle_at(px, py, sx, sy, sw, sh)
                if h > 0 then
                    next_cursor = tools.cursor_for_handle(h)
                elseif px >= sx and px <= sx + sw and py >= sy and py <= sy + sh then
                    next_cursor = "move"
                end
            end
            if canvas_cursor:peek() ~= next_cursor then
                canvas_cursor:set(next_cursor)
            end
        end)

        win:on("key", function(name: string, key_text: string, mods: ui.Modifiers)
            for _, other in ipairs(overlay_entries) do
                if other.is_editing() then
                    other.handle_key(name, key_text, mods)
                    return
                end
            end
            if active_overlay ~= nil and active_overlay.has_sel() then
                active_overlay.handle_key(name, key_text, mods)
                return
            end
            for _, other in ipairs(overlay_entries) do
                if other.has_sel() then
                    other.handle_key(name, key_text, mods)
                    return
                end
            end
            local target = active_overlay or entry
            target.handle_key(name, key_text, mods)
        end)

        overlay_wins[#overlay_wins + 1] = win
    end

    local function start_capture()
        if #overlay_wins > 0 then
            return
        end
        local outputs = shell_state.outputs:peek()
        if #outputs == 0 then
            shell_state.close("region_selector")
            return
        end

        local grabbed: { { output: string, shot: ui.Pixmap } } = {}
        for _, out_name in ipairs(outputs) do
            local shot = ui.capture.output(out_name)
            if shot ~= nil then
                captured_pixmaps[#captured_pixmaps + 1] = shot
                grabbed[#grabbed + 1] = { output = out_name, shot = shot }
            end
        end

        for idx, item in ipairs(grabbed) do
            create_overlay_for_output(item.output, item.shot, idx == 1)
        end
        if #overlay_wins == 0 then
            cleanup_all()
            shell_state.close("region_selector")
        end
    end

    local stop_watch = shell_state.region_selector:watch(function(want: boolean)
        if want then
            start_capture()
        else
            cleanup_all()
        end
    end)

    if shell_state.region_selector:peek() then
        start_capture()
    end

    return function()
        stop_watch()
        cleanup_all()
    end
end

return {
    name = "region_selector",
    start = start,
}
