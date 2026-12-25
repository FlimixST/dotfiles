--!strict

local fs = require("@hati/fs")
local m3e = require("@hati/m3e")
local process = require("@hati/process")
local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")

local region_selector = {}

type Point = { x: number, y: number }

type Annotation = {
    kind: string,
    x0: number,
    y0: number,
    x1: number,
    y1: number,
    color_hex: string,
    color_rgba: { number },
    stroke: number,
    font_size: number,
    radius: number,
    number: number?,
    text: string?,
    points: { Point }?,
    mosaic_path: string?,
}

type WinRect = {
    x: number,
    y: number,
    w: number,
    h: number,
}

local PALETTE: { { hex: string, rgba: { number } } } = {
    { hex = "#f04545", rgba = { 240, 69, 69, 255 } },
    { hex = "#facc15", rgba = { 250, 204, 21, 255 } },
    { hex = "#22c55e", rgba = { 34, 197, 94, 255 } },
    { hex = "#3b82f6", rgba = { 59, 130, 246, 255 } },
    { hex = "#ffffff", rgba = { 255, 255, 255, 255 } },
    { hex = "#121212", rgba = { 18, 18, 18, 255 } },
}

local STROKE_WIDTHS = { 3, 5, 8 }
local FONT_SIZES = { 18, 26, 38 }
local NUMBER_RADII = { 12, 16, 22 }
local SIZE_DOTS = { 6, 10, 14 }

local TOOLS = {
    { id = "select", icon = "cursor", tip = "Select the area" },
    { id = "arrow", icon = "arrow-right-up", tip = "Arrow" },
    { id = "line", icon = "_line", tip = "Line" },
    { id = "rect", icon = "_rect", tip = "Rectangle" },
    { id = "ellipse", icon = "_ellipse", tip = "Ellipse" },
    { id = "brush", icon = "pen", tip = "Brush" },
    { id = "text", icon = "text", tip = "Text  (Enter to finish)" },
    { id = "number", icon = "hashtag-circle", tip = "Numbered marker" },
    { id = "blur", icon = "_blur", tip = "Pixelate" },
}

local function shell_quote(s: string): string
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function pop_utf8_char(s: string): string
    if #s == 0 then
        return ""
    end
    local len = utf8.len(s)
    if len == nil or len <= 1 then
        return ""
    end
    local cut = utf8.offset(s, len)
    if cut == nil then
        return ""
    end
    return s:sub(1, cut - 1)
end

local function draw_segment(dc: any, x0: number, y0: number, x1: number, y1: number, thick: number, col: { number })
    local dx = x1 - x0
    local dy = y1 - y0
    local dist = math.sqrt(dx * dx + dy * dy)
    local step = math.max(1.5, thick * 0.42)
    local count = math.max(1, math.ceil(dist / step))
    local half = thick * 0.5
    for i = 0, count do
        local t = i / count
        local px = x0 + dx * t
        local py = y0 + dy * t
        dc:rect(px - half, py - half, thick, thick, col, { radius = half })
    end
end

local function draw_arrow(dc: any, x0: number, y0: number, x1: number, y1: number, thick: number, col: { number })
    draw_segment(dc, x0, y0, x1, y1, thick, col)
    local angle = math.atan2(y1 - y0, x1 - x0)
    local head = math.max(12, thick * 3.4)
    local a1 = angle - 2.6
    local a2 = angle + 2.6
    draw_segment(dc, x1, y1, x1 + math.cos(a1) * head, y1 + math.sin(a1) * head, thick, col)
    draw_segment(dc, x1, y1, x1 + math.cos(a2) * head, y1 + math.sin(a2) * head, thick, col)
end

local function draw_annotation(dc: any, a: Annotation, font_bold: string?, ox: number?, oy: number?)
    local dx = ox or 0
    local dy = oy or 0
    if a.kind == "rect" then
        local x = math.min(a.x0, a.x1) + dx
        local y = math.min(a.y0, a.y1) + dy
        local w = math.abs(a.x1 - a.x0)
        local h = math.abs(a.y1 - a.y0)
        if w >= 2 and h >= 2 then
            dc:rect(x, y, w, h, { 0, 0, 0, 0 }, {
                radius = 3,
                border_width = a.stroke,
                border_color = a.color_rgba,
            })
        end
    elseif a.kind == "ellipse" then
        local x = math.min(a.x0, a.x1) + dx
        local y = math.min(a.y0, a.y1) + dy
        local w = math.abs(a.x1 - a.x0)
        local h = math.abs(a.y1 - a.y0)
        if w >= 4 and h >= 4 then
            dc:arc(x, y, w, h, a.color_rgba, {
                start_angle = 0,
                sweep_angle = math.pi * 2,
                thickness = a.stroke,
            })
        end
    elseif a.kind == "line" then
        draw_segment(dc, a.x0 + dx, a.y0 + dy, a.x1 + dx, a.y1 + dy, a.stroke, a.color_rgba)
    elseif a.kind == "arrow" then
        draw_arrow(dc, a.x0 + dx, a.y0 + dy, a.x1 + dx, a.y1 + dy, a.stroke, a.color_rgba)
    elseif a.kind == "brush" and a.points ~= nil then
        local pts = a.points
        if #pts == 1 then
            local half = a.stroke * 0.5
            dc:rect(pts[1].x + dx - half, pts[1].y + dy - half, a.stroke, a.stroke, a.color_rgba, { radius = half })
        else
            for i = 2, #pts do
                draw_segment(
                    dc,
                    pts[i - 1].x + dx,
                    pts[i - 1].y + dy,
                    pts[i].x + dx,
                    pts[i].y + dy,
                    a.stroke,
                    a.color_rgba
                )
            end
        end
    elseif a.kind == "blur" then
        local x = math.min(a.x0, a.x1) + dx
        local y = math.min(a.y0, a.y1) + dy
        local w = math.abs(a.x1 - a.x0)
        local h = math.abs(a.y1 - a.y0)
        if w >= 4 and h >= 4 then
            if a.mosaic_path ~= nil then
                dc:image(x, y, w, h, a.mosaic_path, { fit = "cover" })
            else
                dc:rect(x, y, w, h, { 255, 255, 255, 28 }, {
                    border_width = 1.5,
                    border_color = { 255, 255, 255, 220 },
                })
            end
        end
    elseif a.kind == "number" then
        local r = a.radius
        local cx = a.x0 + dx
        local cy = a.y0 + dy
        dc:rect(cx - r, cy - r, r * 2, r * 2, a.color_rgba, {
            radius = r,
            border_width = 2,
            border_color = { 255, 255, 255, 235 },
        })
        local label = tostring(a.number or 1)
        local fs_px = math.floor(r * 1.15)
        local tw, th = ui.measure_text(label, fs_px, font_bold)
        local fg = if a.color_hex == "#ffffff" or a.color_hex == "#facc15"
            then { 18, 18, 18, 255 }
            else { 255, 255, 255, 255 }
        dc:text(cx - tw * 0.5, cy - th * 0.5, label, fs_px, fg, font_bold)
    elseif a.kind == "text" and a.text ~= nil and a.text ~= "" then
        dc:text(a.x0 + dx, a.y0 + dy, a.text, a.font_size, a.color_rgba, font_bold)
    end
end

local B64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local function base64_encode(data: string): string
    local len = #data
    if len == 0 then
        return ""
    end
    local out = table.create(math.ceil(len / 3))
    local idx = 1
    local i = 1
    while i <= len do
        local b1 = string.byte(data, i)
        local b2 = if i + 1 <= len then string.byte(data, i + 1) else 0
        local b3 = if i + 2 <= len then string.byte(data, i + 2) else 0
        local n = bit32.bor(bit32.lshift(b1, 16), bit32.lshift(b2, 8), b3)
        local c1 = bit32.band(bit32.rshift(n, 18), 0x3f) + 1
        local c2 = bit32.band(bit32.rshift(n, 12), 0x3f) + 1
        local c3 = bit32.band(bit32.rshift(n, 6), 0x3f) + 1
        local c4 = bit32.band(n, 0x3f) + 1
        if i + 2 <= len then
            out[idx] = B64_CHARS:sub(c1, c1)
                .. B64_CHARS:sub(c2, c2)
                .. B64_CHARS:sub(c3, c3)
                .. B64_CHARS:sub(c4, c4)
        elseif i + 1 <= len then
            out[idx] = B64_CHARS:sub(c1, c1)
                .. B64_CHARS:sub(c2, c2)
                .. B64_CHARS:sub(c3, c3)
                .. "="
        else
            out[idx] = B64_CHARS:sub(c1, c1)
                .. B64_CHARS:sub(c2, c2)
                .. "=="
        end
        idx += 1
        i += 3
    end
    return table.concat(out)
end

local function open_google_lens(png_path: string)
    local raw = fs.read(png_path)
    pcall(fs.remove, png_path)
    if type(raw) ~= "string" or #raw == 0 then
        process.spawn({ "notify-send", "-a", "hati", "Google Lens", "Could not read screenshot" })
        return
    end

    local encoded = base64_encode(raw)
    local runtime_dir = fs.env("XDG_RUNTIME_DIR") or "/tmp"
    local page = runtime_dir
        .. "/hati-lens-"
        .. tostring(os.time())
        .. "-"
        .. tostring(math.random(1000, 9999))
        .. ".html"

    -- Submit from a local handoff page so Lens uses the active browser session.
    local html = '<!doctype html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n'
        .. '<meta name="color-scheme" content="light dark">\n<title>Google Lens</title>\n</head>\n<body>\n'
        .. "<noscript>Google Lens requires JavaScript.</noscript>\n"
        .. '<form method="post" enctype="multipart/form-data" action="https://lens.google.com/v3/upload" hidden>\n'
        .. '    <input type="file" name="encoded_image">\n</form>\n'
        .. '<script id="crop" type="application/octet-stream">'
        .. encoded
        .. "</script>\n<script>\n"
        .. "if (!history.state?.submitted) {\n"
        .. "    try {\n"
        .. "        const decoded = atob(document.getElementById('crop').textContent);\n"
        .. "        const bytes = new Uint8Array(decoded.length);\n"
        .. "        for (let i = 0; i < bytes.length; i++) bytes[i] = decoded.charCodeAt(i);\n"
        .. "        const png = new DataView(bytes.buffer);\n"
        .. "        if (png.getUint32(0) !== 0x89504e47 || png.getUint32(4) !== 0x0d0a1a0a) throw new Error('Invalid PNG');\n"
        .. "        const transfer = new DataTransfer();\n"
        .. "        transfer.items.add(new File([bytes], 'screenshot.png', {type: 'image/png'}));\n"
        .. "        const form = document.querySelector('form');\n"
        .. "        form.elements.encoded_image.files = transfer.files;\n"
        .. "        const endpoint = new URL(form.action);\n"
        .. "        endpoint.search = new URLSearchParams({\n"
        .. "            ep: 'cntpubb', hl: navigator.language, st: Date.now(),\n"
        .. "            re: 'df', s: '4', vph: png.getUint32(20), vpw: png.getUint32(16),\n"
        .. "        });\n"
        .. "        form.action = endpoint.href;\n"
        .. "        history.replaceState({submitted: true}, '');\n"
        .. "        form.submit();\n"
        .. "    } catch {\n"
        .. "        document.body.textContent = 'Could not start Google Lens.';\n"
        .. "    }\n"
        .. "}\n</script>\n</body>\n</html>\n"

    local ok = pcall(fs.write, page, html)
    if not ok then
        process.spawn({ "notify-send", "-a", "hati", "Google Lens", "Could not create handoff page" })
        return
    end

    local open_cmd = 'b=$(xdg-settings get default-web-browser 2>/dev/null); '
        .. 'if [ -n "$b" ] && gtk-launch -- "$b" '
        .. shell_quote(page)
        .. ' 2>/dev/null; then exit 0; fi; '
        .. 'f=$(xdg-mime query default x-scheme-handler/https 2>/dev/null); '
        .. 'if [ -n "$f" ] && gtk-launch -- "$f" '
        .. shell_quote(page)
        .. ' 2>/dev/null; then exit 0; fi; '
        .. "xdg-open "
        .. shell_quote(page)
    process.spawn({ "sh", "-c", open_cmd })

    time.after(120000, function()
        pcall(fs.remove, page)
    end)
end

local function handle_coords(sx: number, sy: number, sw: number, sh: number, idx: number): (number, number)
    local l = sx
    local r = sx + sw
    local t = sy
    local b = sy + sh
    local mx = (l + r) * 0.5
    local my = (t + b) * 0.5
    local xs = { l, mx, r, r, r, mx, l, l }
    local ys = { t, t, t, my, b, b, b, my }
    return xs[idx], ys[idx]
end

local function handle_at(px: number, py: number, sx: number, sy: number, sw: number, sh: number): number
    local grab = 11
    for i = 1, 8 do
        local hx, hy = handle_coords(sx, sy, sw, sh, i)
        if math.abs(px - hx) <= grab and math.abs(py - hy) <= grab then
            return i
        end
    end
    return 0
end

local function custom_tool_glyph(kind: string, col: { number })
    return ui.canvas({
        width = 18,
        height = 18,
    }, function(dc: any, box: any)
        local cx = box.x + box.w * 0.5
        local cy = box.y + box.h * 0.5
        if kind == "_line" then
            draw_segment(dc, cx - 6.5, cy + 6.5, cx + 6.5, cy - 6.5, 2.0, col)
        elseif kind == "_rect" then
            dc:rect(cx - 7, cy - 5.5, 14, 11, { 0, 0, 0, 0 }, {
                radius = 2.5,
                border_width = 1.9,
                border_color = col,
            })
        elseif kind == "_ellipse" then
            dc:arc(cx - 7.5, cy - 6, 15, 12, col, {
                start_angle = 0,
                sweep_angle = math.pi * 2,
                thickness = 1.9,
            })
        elseif kind == "_blur" then
            for yy = 0, 2 do
                for xx = 0, 2 do
                    if ((xx + yy) % 2) == 0 then
                        dc:rect(cx - 6.8 + xx * 4.6, cy - 6.8 + yy * 4.6, 4.4, 4.4, col, { radius = 0.8 })
                    end
                end
            end
        end
    end)
end

local function tb_icon_btn(
    ctx: any,
    key: string,
    icon_name: string,
    selected: boolean,
    disabled: boolean,
    accent: boolean,
    colors: any,
    on_click: () -> ()
): (any, boolean)
    local inter = if disabled then { hovered = false, pressed = false } else ui.interaction(key)
    if icon_name:sub(1, 1) ~= "_" then
        local node = m3e.icon_button({
            key = key,
            icon = ctx.icon_pack.get(icon_name, "broken"),
            size = 36,
            icon_size = 19,
            variant = if accent then "filled" elseif selected then "tonal" else "standard",
            selected = selected or accent,
            disabled = disabled,
            on_click = on_click,
        })
        return node, inter.hovered
    end

    local bg: { number }? = if accent
        then (if inter.hovered then colors.primary_hover else colors.primary)
        elseif selected then colors.secondary_container
        elseif inter.hovered then colors.layer2_hover
        else nil
    local fg = if accent
        then colors.on_primary
        elseif selected then colors.on_secondary_container
        else colors.on_layer0
    local fg_final = if disabled then ctx.color_utils.apply_alpha(fg, 0.32) else fg

    local node = ui.box({
        key = key,
        width = 36,
        height = 36,
        radius = 18,
        background = bg,
        justify = "center",
        align = "center",
        cursor = if disabled then "default" else "pointer",
        on_click = if disabled then nil else on_click,
    }, { custom_tool_glyph(icon_name, fg_final) })
    return node, inter.hovered
end

function region_selector.create(ctx: any)
    return {
        name = "region_selector",
        enabled = function()
            return true
        end,
        start = function(shell: any)
            local wm = shell.services.wm()
            type OverlayEntry = {
                has_sel: () -> boolean,
                is_editing: () -> boolean,
                handle_key: (name: string, text: string?, mods: any) -> (),
            }
            local overlay_wins: { any } = {}
            local overlay_entries: { OverlayEntry } = {}
            local active_overlay: OverlayEntry? = nil
            local captured_pixmaps: { any } = {}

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
                shell.states.region_selector_open:set(false)
                cleanup_all()
            end

            local function create_overlay_for_output(
                output_name: string,
                shot: any,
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
                local annotations_sig = state.signal({} :: { Annotation })
                local redo_sig = state.signal({} :: { Annotation })
                local draft_sig = state.signal(nil :: Annotation?)
                local mosaic_rev = state.signal(0)
                local hovered_win = state.signal(nil :: WinRect?)
                local text_editing = state.signal(false)
                local text_x = state.signal(0)
                local text_y = state.signal(0)
                local text_buf = state.signal("")
                local drag_mode = state.signal("idle")
                local canvas_cursor = state.signal("crosshair")

                local resize_handle = 0
                local drag_start_x = 0
                local drag_start_y = 0
                local orig_x = 0
                local orig_y = 0
                local orig_w = 0
                local orig_h = 0
                local screen_w = 1920
                local screen_h = 1080

                local function get_visible_windows(): { WinRect }
                    local out: { WinRect } = {}
                    local wins = wm.windows:peek()
                    if type(wins) ~= "table" then
                        return out
                    end
                    for _, w in ipairs(wins) do
                        if type(w) == "table" and (w.output == nil or w.output == output_name) then
                            local wx = tonumber(w.x) or 0
                            local wy = tonumber(w.y) or 0
                            local ww = tonumber(w.width) or 0
                            local wh = tonumber(w.height) or 0
                            if ww > 10 and wh > 10 then
                                out[#out + 1] = { x = wx, y = wy, w = ww, h = wh }
                            end
                        end
                    end
                    return out
                end

                local function window_at(px: number, py: number): WinRect?
                    for _, r in ipairs(get_visible_windows()) do
                        if px >= r.x and px <= r.x + r.w and py >= r.y and py <= r.y + r.h then
                            return r
                        end
                    end
                    return nil
                end

                local function push_annotation(item: Annotation)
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
                    local pal = PALETTE[color_idx:peek()] or PALETTE[1]
                    push_annotation({
                        kind = "text",
                        x0 = text_x:peek(),
                        y0 = text_y:peek(),
                        x1 = text_x:peek(),
                        y1 = text_y:peek(),
                        color_hex = pal.hex,
                        color_rgba = pal.rgba,
                        stroke = STROKE_WIDTHS[size_idx:peek()] or 5,
                        font_size = FONT_SIZES[size_idx:peek()] or 26,
                        radius = NUMBER_RADII[size_idx:peek()] or 16,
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
                    local ts = os.date("%Y-%m-%d_%H-%M-%S")

                    local out_path: string? = nil
                    local copy_clip = mode == "copy" or mode == "save"
                    if mode == "save" then
                        local home = fs.env("HOME") or "/tmp"
                        local dir = home .. "/Pictures/Screenshots"
                        fs.mkdir(dir)
                        out_path = dir .. "/Screenshot_" .. ts .. ".png"
                    elseif mode == "lens" then
                        out_path = "/tmp/hati-shot-" .. ts .. "-" .. tostring(math.random(1000, 9999)) .. ".png"
                    end

                    local ok, err = ui.capture.export(out_w, out_h, function(dc: any)
                        dc:image(-sx, -sy, screen_w, screen_h, capture_uri, { fit = "cover" })
                        for _, a in ipairs(annots) do
                            draw_annotation(dc, a, shell.fonts.bold, -sx, -sy)
                        end
                    end, {
                        path = out_path,
                        clipboard = copy_clip,
                        scale = scale,
                    })

                    if ok then
                        if mode == "copy" then
                            process.spawn({ "notify-send", "-a", "hati", "Screenshot copied", "Copied to clipboard" })
                        elseif mode == "save" and out_path ~= nil then
                            process.spawn({ "notify-send", "-a", "hati", "-i", out_path, "Screenshot saved", out_path })
                        elseif mode == "lens" and out_path ~= nil then
                            open_google_lens(out_path)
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
                }, function()
                    local colors = shell.appearance.colors:get()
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

                    local layers: { any } = {}

                    layers[#layers + 1] = ui.canvas({
                        key = "rs_canvas_" .. output_name,
                        position = "absolute",
                        left = 0,
                        top = 0,
                        width = "100%",
                        height = "100%",
                        cursor = cur_cursor,
                        on_press = function(px: number, py: number, _box: any, btn: string?)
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
                                local h = handle_at(px, py, cx, cy, cw, ch)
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

                            local pal = PALETTE[color_idx:peek()] or PALETTE[1]
                            local sw_px = STROKE_WIDTHS[size_idx:peek()] or 5
                            local fs_px = FONT_SIZES[size_idx:peek()] or 26
                            local nr_px = NUMBER_RADII[size_idx:peek()] or 16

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
                                            local px = math.max(0, math.floor(bx * sx_scale + 0.5))
                                            local py = math.max(0, math.floor(by * sy_scale + 0.5))
                                            local pw = math.max(1, math.floor(bw * sx_scale + 0.5))
                                            local ph = math.max(1, math.floor(bh * sy_scale + 0.5))
                                            local patch = shot:mosaic(px, py, pw, ph, 12)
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
                    }, function(dc: any, box: any)
                        screen_w = box.w
                        screen_h = box.h

                        dc:image(box.x, box.y, box.w, box.h, capture_uri, { fit = "cover" })

                        local dim_col = if has then { 0, 0, 0, 134 } else { 0, 0, 0, 92 }
                        if has and sw >= 1 and sh >= 1 then
                            -- dim only the 4 bands outside the selection so the captured area stays crisp
                            dc:rect(box.x, box.y, box.w, sy, dim_col)
                            dc:rect(box.x, box.y + sy + sh, box.w, math.max(0, box.h - sy - sh), dim_col)
                            dc:rect(box.x, box.y + sy, sx, sh, dim_col)
                            dc:rect(box.x + sx + sw, box.y + sy, math.max(0, box.w - sx - sw), sh, dim_col)

                            dc:push_clip(box.x + sx, box.y + sy, sw, sh)
                            for _, a in ipairs(annots) do
                                draw_annotation(dc, a, shell.fonts.bold)
                            end
                            if draft ~= nil then
                                draw_annotation(dc, draft, shell.fonts.bold)
                            end
                            dc:pop_clip()

                            dc:rect(box.x + sx, box.y + sy, sw, sh, { 0, 0, 0, 0 }, {
                                border_width = 2,
                                border_color = colors.primary,
                            })

                            if tool == "select" then
                                for i = 1, 8 do
                                    local hx, hy = handle_coords(sx, sy, sw, sh, i)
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
                                    shell.color_utils.apply_alpha(colors.primary, 0.16),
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
                        layers[#layers + 1] = ui.row({
                            position = "absolute",
                            top = 28,
                            left = 0,
                            right = 0,
                            justify = "center",
                        }, {
                            ui.row({
                                height = 36,
                                padding_x = 16,
                                gap = 8,
                                radius = 18,
                                background = shell.color_utils.apply_alpha(colors.layer0_base, 0.9),
                                border_width = 1,
                                border_color = colors.layer0_border,
                                align = "center",
                            }, {
                                ui.icon(shell.icon_pack.get("crop", "broken"), {
                                    size = 17,
                                    color = colors.primary,
                                }),
                                ui.text("Drag to select an area   -   Enter: whole screen   -   Esc: cancel", {
                                    font = shell.fonts.medium,
                                    font_size = 13,
                                    color = colors.on_layer0,
                                }),
                            }),
                        })
                    end

                    if has and sw >= 1 and sh >= 1 then
                        local badge_y = if sy >= 32 then sy - 30 else sy + 8
                        layers[#layers + 1] = ui.box({
                            position = "absolute",
                            left = math.clamp(math.floor(sx), 8, math.max(8, screen_w - 110)),
                            top = math.floor(badge_y),
                            height = 24,
                            padding_x = 9,
                            radius = 8,
                            background = shell.color_utils.apply_alpha(colors.layer0_base, 0.9),
                            border_width = 1,
                            border_color = colors.layer0_border,
                            justify = "center",
                            align = "center",
                        }, {
                            ui.text(string.format("%d x %d", math.floor(sw + 0.5), math.floor(sh + 0.5)), {
                                font = shell.fonts.numbers,
                                font_size = 12,
                                color = colors.on_layer0,
                            }),
                        })
                    end

                    if is_text then
                        local pal = PALETTE[cidx] or PALETTE[1]
                        layers[#layers + 1] = ui.box({
                            position = "absolute",
                            left = math.clamp(math.floor(text_x:get() - 4), 8, math.max(8, screen_w - 180)),
                            top = math.clamp(math.floor(text_y:get() - 4), 8, math.max(8, screen_h - 48)),
                            min_width = 140,
                            height = 36,
                            padding_x = 10,
                            radius = 8,
                            background = shell.color_utils.apply_alpha(colors.layer0_base, 0.88),
                            border_width = 2,
                            border_color = pal.rgba,
                            justify = "center",
                        }, {
                            ui.text(if tbuf ~= "" then tbuf .. "|" else "Type text (Enter)...", {
                                font = shell.fonts.bold,
                                font_size = 15,
                                color = if tbuf ~= "" then pal.rgba else colors.subtext,
                            }),
                        })
                    end

                    local toolbar_visible = has and (dmode == "idle" or dmode == "draw")
                    if toolbar_visible then
                        local tb_w = 602
                        local tb_h = 52
                        local fits_below = (sy + sh + 12 + tb_h) <= (screen_h - 8)
                        local tb_x = math.clamp(math.floor(sx + sw * 0.5 - tb_w * 0.5), 8, math.max(8, screen_w - tb_w - 8))
                        local tb_y = if fits_below
                            then math.floor(sy + sh + 12)
                            elseif sy - 12 - tb_h >= 8 then math.floor(sy - 12 - tb_h)
                            else math.max(8, math.floor(sy + sh - tb_h - 12))

                        local tb_nodes: { any } = {}
                        local hovered_tip: string? = nil
                        local hovered_cx = tb_x + tb_w * 0.5
                        local cursor_x = tb_x + 8

                        local function add_btn(
                            bkey: string,
                            bicon: string,
                            btip: string,
                            bsel: boolean,
                            bdis: boolean,
                            bacc: boolean,
                            bfn: () -> ()
                        )
                            local bnode, is_hot = tb_icon_btn(shell, bkey, bicon, bsel, bdis, bacc, colors, bfn)
                            tb_nodes[#tb_nodes + 1] = bnode
                            if is_hot then
                                hovered_tip = btip
                                hovered_cx = cursor_x + 18
                            end
                            cursor_x += 38
                        end

                        local function add_sep()
                            tb_nodes[#tb_nodes + 1] = ui.box({
                                width = 1,
                                height = 22,
                                margin_x = 5,
                                background = colors.layer0_border,
                            })
                            cursor_x += 13
                        end

                        for _, t in ipairs(TOOLS) do
                            add_btn("rs_tool_" .. t.id, t.icon, t.tip, tool == t.id, false, false, function()
                                commit_text()
                                active_tool:set(t.id)
                            end)
                        end

                        add_sep()
                        add_btn("rs_undo", "reply", "Undo  (Ctrl+Z)", false, #annots == 0, false, undo)
                        add_btn("rs_redo", "forward", "Redo  (Ctrl+Y)", false, #redos == 0, false, redo)
                        add_sep()
                        add_btn("rs_copy", "copy", "Copy  (Ctrl+C / Enter)", false, false, true, function()
                            do_export("copy")
                        end)
                        add_btn("rs_save", "download-minimalistic", "Copy and Save  (Ctrl+S)", false, false, false, function()
                            do_export("save")
                        end)
                        add_btn("rs_lens", "eye-scan", "Search the area with Google Lens", false, false, false, function()
                            do_export("lens")
                        end)
                        add_btn("rs_close", "close-circle", "Close  (Esc)", false, false, false, dismiss)

                        layers[#layers + 1] = ui.row({
                            position = "absolute",
                            left = tb_x,
                            top = tb_y,
                            height = tb_h,
                            padding_x = 8,
                            gap = 2,
                            radius = 26,
                            background = colors.layer0_base,
                            border_width = 1,
                            border_color = colors.layer0_border,
                            align = "center",
                            shadow = {
                                blur = 16,
                                offset_y = 6,
                                color = { 0, 0, 0, 120 },
                            },
                            on_press = function() end,
                        }, tb_nodes)

                        if hovered_tip ~= nil then
                            local tip_tw, _ = ui.measure_text(hovered_tip, 12, shell.fonts.medium)
                            local tip_w = math.floor(tip_tw + 20)
                            local tip_h = 26
                            local arrow_w = 10
                            local arrow_h = 5
                            local above = (tb_y - tip_h - arrow_h - 4) >= 8
                            local tip_x = math.clamp(math.floor(hovered_cx - tip_w * 0.5), 8, math.max(8, screen_w - tip_w - 8))
                            local tip_y = if above then (tb_y - tip_h - arrow_h - 2) else (tb_y + tb_h + arrow_h + 2)
                            local arrow_x = math.clamp(math.floor(hovered_cx - arrow_w * 0.5), tip_x + 8, tip_x + tip_w - arrow_w - 8)
                            local arrow_y = if above then (tip_y + tip_h - 1) else (tip_y - arrow_h + 1)
                            local arrow_svg = if above
                                then '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 5"><path d="M0 0 L10 0 L5 5 Z" fill="#ffffff"/></svg>'
                                else '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 5"><path d="M5 0 L10 5 L0 5 Z" fill="#ffffff"/></svg>'
                            local tip_bg = colors.inverse_surface or colors.on_surface
                            local tip_fg = colors.inverse_on_surface or colors.layer0_base
                            layers[#layers + 1] = ui.box({
                                position = "absolute",
                                left = tip_x,
                                top = tip_y,
                                width = tip_w,
                                height = tip_h,
                                radius = 10,
                                background = tip_bg,
                                justify = "center",
                                align = "center",
                                shadow = {
                                    blur = 10,
                                    offset_y = 3,
                                    color = { 0, 0, 0, 90 },
                                },
                            }, {
                                ui.text(hovered_tip, {
                                    font = shell.fonts.medium,
                                    font_size = 12,
                                    color = tip_fg,
                                }),
                            })
                            layers[#layers + 1] = ui.icon(arrow_svg, {
                                position = "absolute",
                                left = arrow_x,
                                top = arrow_y,
                                width = arrow_w,
                                height = arrow_h,
                                color = tip_bg,
                            })
                        end

                        if tool ~= "select" and tool ~= "blur" then
                            local style_nodes: { any } = {}
                            for i, pal in ipairs(PALETTE) do
                                local sel_c = (cidx == i)
                                style_nodes[#style_nodes + 1] = ui.box({
                                    key = "rs_col_" .. tostring(i),
                                    width = 24,
                                    height = 24,
                                    justify = "center",
                                    align = "center",
                                    cursor = "pointer",
                                    on_click = function()
                                        color_idx:set(i)
                                    end,
                                }, {
                                    ui.box({
                                        width = if sel_c then 20 else 15,
                                        height = if sel_c then 20 else 15,
                                        radius = 10,
                                        background = pal.rgba,
                                        border_width = if sel_c then 2 else 1,
                                        border_color = if sel_c then colors.primary else colors.layer0_border,
                                    }),
                                })
                            end

                            style_nodes[#style_nodes + 1] = ui.box({
                                width = 1,
                                height = 18,
                                margin_x = 4,
                                background = colors.layer0_border,
                            })

                            for i, dot in ipairs(SIZE_DOTS) do
                                local sel_s = (sidx == i)
                                style_nodes[#style_nodes + 1] = ui.box({
                                    key = "rs_sz_" .. tostring(i),
                                    width = 24,
                                    height = 24,
                                    radius = 12,
                                    background = if sel_s then colors.primary_container else nil,
                                    justify = "center",
                                    align = "center",
                                    cursor = "pointer",
                                    on_click = function()
                                        size_idx:set(i)
                                    end,
                                }, {
                                    ui.box({
                                        width = dot,
                                        height = dot,
                                        radius = dot * 0.5,
                                        background = if sel_s then colors.on_primary_container else colors.on_layer0,
                                    }),
                                })
                            end

                            local st_w = 270
                            local st_h = 38
                            local st_x = math.clamp(math.floor(sx + sw * 0.5 - st_w * 0.5), 8, math.max(8, screen_w - st_w - 8))
                            local below_main = tb_y + tb_h + 8
                            local above_main = tb_y - 8 - st_h
                            local st_y = if fits_below and below_main + st_h <= screen_h - 8
                                then below_main
                                elseif above_main >= 8 then above_main
                                else math.min(screen_h - st_h - 8, below_main)

                            layers[#layers + 1] = ui.row({
                                position = "absolute",
                                left = st_x,
                                top = st_y,
                                height = st_h,
                                padding_x = 10,
                                gap = 5,
                                radius = 19,
                                background = colors.layer0_base,
                                border_width = 1,
                                border_color = colors.layer0_border,
                                align = "center",
                                shadow = {
                                    blur = 14,
                                    offset_y = 4,
                                    color = { 0, 0, 0, 110 },
                                },
                                on_press = function() end,
                            }, style_nodes)
                        end
                    end

                    return ui.stack({
                        width = "100%",
                        height = "100%",
                    }, layers)
                end)

                local function handle_key(name: string, text: string?, mods: any)
                    local ctrl = mods ~= nil and mods.ctrl == true
                    local shift = mods ~= nil and mods.shift == true

                    if text_editing:peek() then
                        if name == "Escape" then
                            text_editing:set(false)
                            text_buf:set("")
                        elseif name == "Return" or name == "KP_Enter" then
                            commit_text()
                        elseif name == "BackSpace" then
                            text_buf:set(pop_utf8_char(text_buf:peek()))
                        elseif not ctrl and type(text) == "string" and #text > 0 then
                            local b = string.byte(text, 1)
                            if b >= 32 and b ~= 127 then
                                text_buf:set(text_buf:peek() .. text)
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
                    has_sel = function()
                        return has_sel:peek()
                    end,
                    is_editing = function()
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
                    local next_cursor = "crosshair"
                    local tool = active_tool:peek()
                    if mode == "move" then
                        next_cursor = "grabbing"
                    elseif mode == "resize" then
                        if resize_handle == 1 or resize_handle == 5 then
                            next_cursor = "nwse_resize"
                        elseif resize_handle == 3 or resize_handle == 7 then
                            next_cursor = "nesw_resize"
                        elseif resize_handle == 2 or resize_handle == 6 then
                            next_cursor = "ns_resize"
                        elseif resize_handle == 4 or resize_handle == 8 then
                            next_cursor = "ew_resize"
                        end
                    elseif tool == "text" then
                        next_cursor = "text"
                    elseif tool == "select" and has_sel:peek() and mode == "idle" then
                        local sx, sy, sw, sh = sel_x:peek(), sel_y:peek(), sel_w:peek(), sel_h:peek()
                        local h = handle_at(px, py, sx, sy, sw, sh)
                        if h == 1 or h == 5 then
                            next_cursor = "nwse_resize"
                        elseif h == 3 or h == 7 then
                            next_cursor = "nesw_resize"
                        elseif h == 2 or h == 6 then
                            next_cursor = "ns_resize"
                        elseif h == 4 or h == 8 then
                            next_cursor = "ew_resize"
                        elseif px >= sx and px <= sx + sw and py >= sy and py <= sy + sh then
                            next_cursor = "move"
                        end
                    end
                    if canvas_cursor:peek() ~= next_cursor then
                        canvas_cursor:set(next_cursor)
                    end
                end)

                win:on("key", function(name: string, text: string?, mods: any)
                    for _, other in ipairs(overlay_entries) do
                        if other.is_editing() then
                            other.handle_key(name, text, mods)
                            return
                        end
                    end
                    if active_overlay ~= nil and active_overlay.has_sel() then
                        active_overlay.handle_key(name, text, mods)
                        return
                    end
                    for _, other in ipairs(overlay_entries) do
                        if other.has_sel() then
                            other.handle_key(name, text, mods)
                            return
                        end
                    end
                    local target = active_overlay or entry
                    target.handle_key(name, text, mods)
                end)

                overlay_wins[#overlay_wins + 1] = win
            end

            local function start_capture()
                if #overlay_wins > 0 then
                    return
                end
                local outputs = shell.outputs:peek()
                if type(outputs) ~= "table" or #outputs == 0 then
                    shell.states.region_selector_open:set(false)
                    return
                end

                local grabbed: { { output: string, shot: any } } = {}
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
                    shell.states.region_selector_open:set(false)
                end
            end

            local stop_effect = state.effect(function()
                local want = shell.states.region_selector_open:get()
                if want then
                    start_capture()
                else
                    cleanup_all()
                end
                return nil
            end)

            return function()
                stop_effect()
                cleanup_all()
            end
        end,
    }
end

return region_selector
