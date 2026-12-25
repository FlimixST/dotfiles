--!strict

local fs = require("@hati/fs")
local process = require("@hati/process")
local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")

local background = {}

local CACHE_DIR = (fs.env("HOME") or "") .. "/.cache/hati/wallpapers"

local ANIM_LIST = {
    "circle",
    "circlePit",
    "stripes",
    "doom",
    "peel",
    "tiles",
    "fade",
}

local DOOM_OFFSETS = {
    0.00, 0.14, 0.06, 0.22, 0.09, 0.28, 0.03, 0.18,
    0.25, 0.08, 0.19, 0.04, 0.30, 0.12, 0.21, 0.05,
}

local function shell_quote(s: string): string
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

local function hash_path(s: string): string
    local h1 = 5381
    local h2 = 2166136261
    for i = 1, #s do
        local b = string.byte(s, i)
        h1 = (h1 * 33 + b) % 4294967296
        h2 = ((h2 * 16777619) + b) % 4294967296
    end
    return string.format("%08x%08x", h1, h2)
end

local function ease_in_out_cubic(t: number): number
    local x = math.clamp(t, 0, 1)
    if x < 0.5 then
        return 4 * x * x * x
    end
    local f = -2 * x + 2
    return 1 - (f * f * f) * 0.5
end

local function ease_out_cubic(t: number): number
    local x = math.clamp(t, 0, 1)
    local f = 1 - x
    return 1 - f * f * f
end

local function resolve_anim_kind(setting: string): string
    local low = setting:lower()
    if low == "" or low == "none" then
        return "none"
    elseif low == "random" then
        return ANIM_LIST[math.random(1, #ANIM_LIST)]
    elseif low == "magic" or low == "circle" or low == "circleselect" or low == "ripple" then
        return "circle"
    elseif low == "circlepit" then
        return "circlePit"
    elseif low == "stripes" or low == "crt" then
        return "stripes"
    elseif low == "doom" then
        return "doom"
    elseif low == "peel" or low == "transition" then
        return "peel"
    elseif low == "shatter" or low == "pixelate" or low == "tiles" or low == "glitch" then
        return "tiles"
    end
    return "fade"
end

local function has_fullscreen_on_output(wm: any, output_name: string): boolean
    local workspaces = wm.workspaces:get() or {}
    local active_ws: number? = nil
    for _, ws in ipairs(workspaces) do
        if ws.active and ws.output == output_name then
            active_ws = ws.id
            break
        end
    end
    local windows = wm.windows:get() or {}
    for _, w in ipairs(windows) do
        if w.fullscreen and w.output == output_name then
            if active_ws == nil or w.workspace == active_ws or w.pinned then
                return true
            end
        end
    end
    return false
end

local function draw_transition(
    dc: any,
    x: number,
    y: number,
    w: number,
    h: number,
    prev_path: string,
    cur_path: string,
    kind: string,
    raw_t: number,
    accent: { number }
)
    local p = ease_in_out_cubic(raw_t)

    if kind == "circle" then
        dc:image(x, y, w, h, prev_path, { fit = "cover" })
        local max_r = math.sqrt(w * w + h * h) * 0.52
        local r = max_r * ease_out_cubic(raw_t)
        if r > 1 then
            local cx = x + w * 0.5
            local cy = y + h * 0.5
            dc:push_clip(cx - r, cy - r, r * 2, r * 2, r)
            dc:image(x, y, w, h, cur_path, { fit = "cover" })
            dc:pop_clip()
            local ring_a = math.floor(140 * (1 - raw_t))
            if ring_a > 4 then
                dc:rect(cx - r, cy - r, r * 2, r * 2, { 0, 0, 0, 0 }, {
                    radius = r,
                    border_width = 3,
                    border_color = { accent[1], accent[2], accent[3], ring_a },
                })
            end
        end
    elseif kind == "circlePit" then
        dc:image(x, y, w, h, cur_path, { fit = "cover" })
        local max_r = math.sqrt(w * w + h * h) * 0.52
        local r = max_r * (1 - ease_in_out_cubic(raw_t))
        if r > 1 then
            local cx = x + w * 0.5
            local cy = y + h * 0.5
            dc:push_clip(cx - r, cy - r, r * 2, r * 2, r)
            dc:image(x, y, w, h, prev_path, { fit = "cover" })
            dc:pop_clip()
        end
    elseif kind == "stripes" then
        dc:image(x, y, w, h, prev_path, { fit = "cover" })
        local count = 10
        local sw = w / count
        for i = 0, count - 1 do
            local delay = (i / count) * 0.36
            local local_p = ease_out_cubic((raw_t - delay) / 0.64)
            local cw = sw * local_p
            if cw > 0.5 then
                local sx = x + i * sw
                dc:push_clip(sx, y, cw + 1, h)
                dc:image(x, y, w, h, cur_path, { fit = "cover" })
                dc:pop_clip()
            end
        end
    elseif kind == "doom" then
        dc:image(x, y, w, h, cur_path, { fit = "cover" })
        local count = #DOOM_OFFSETS
        local sw = w / count
        for i = 1, count do
            local delay = DOOM_OFFSETS[i]
            local local_p = math.clamp((raw_t - delay) / (1 - delay), 0, 1)
            local drop = h * (local_p * local_p)
            if drop < h - 1 then
                local sx = x + (i - 1) * sw
                dc:push_clip(sx, y + drop, sw + 1, h - drop)
                dc:image(x, y + drop, w, h, prev_path, { fit = "cover" })
                dc:pop_clip()
            end
        end
    elseif kind == "peel" then
        dc:image(x, y, w, h, prev_path, { fit = "cover" })
        local reveal_w = w * p
        if reveal_w > 1 then
            dc:push_clip(x, y, reveal_w, h)
            dc:image(x, y, w, h, cur_path, { fit = "cover" })
            dc:pop_clip()
            local edge_a = math.floor(110 * (1 - raw_t))
            if edge_a > 4 then
                dc:rect(x + reveal_w - 6, y, 12, h, { 0, 0, 0, edge_a })
            end
        end
    elseif kind == "tiles" then
        dc:image(x, y, w, h, prev_path, { fit = "cover" })
        local cols = 6
        local rows = 4
        local tw = w / cols
        local th = h / rows
        local cx_mid = (cols - 1) * 0.5
        local cy_mid = (rows - 1) * 0.5
        local max_d = math.sqrt(cx_mid * cx_mid + cy_mid * cy_mid)
        for r = 0, rows - 1 do
            for c = 0, cols - 1 do
                local d = math.sqrt((c - cx_mid) * (c - cx_mid) + (r - cy_mid) * (r - cy_mid)) / math.max(1, max_d)
                local delay = d * 0.42
                local local_p = ease_out_cubic((raw_t - delay) / 0.58)
                if local_p > 0.02 then
                    local cw = tw * local_p
                    local ch = th * local_p
                    local tx = x + c * tw + (tw - cw) * 0.5
                    local ty = y + r * th + (th - ch) * 0.5
                    dc:push_clip(tx, ty, cw + 1, ch + 1, math.max(0, (1 - local_p) * 14))
                    dc:image(x, y, w, h, cur_path, { fit = "cover" })
                    dc:pop_clip()
                end
            end
        end
    else
        dc:image(x, y, w, h, prev_path, { fit = "cover" })
        local alpha = math.floor(255 * p + 0.5)
        if alpha > 0 then
            dc:image(x, y, w, h, cur_path, {
                fit = "cover",
                tint = { 255, 255, 255, alpha },
            })
        end
    end
end

function background.create(ctx: any)
    return {
        name = "background",
        enabled = function()
            return true
        end,
        start = function(shell: any)
            local wm = shell.services.wm()
            local windows: { [string]: any } = {}
            local cur_path_sig = state.signal("")
            local prev_path_sig = state.signal("")
            local anim_kind_sig = state.signal("fade")
            local anim_active_sig = state.signal(false)
            local anim_duration_ms = 850
            local anim_start_ms = 0
            local anim_clock_armed = false
            local finish_timer: number? = nil
            local prep_seq = 0

            local function apply_resolved_path(resolved: string, anim_setting: string)
                local current = cur_path_sig:peek()
                if resolved == current then
                    return
                end
                if finish_timer ~= nil then
                    time.cancel(finish_timer)
                    finish_timer = nil
                end

                local kind = resolve_anim_kind(anim_setting)
                if current ~= "" and fs.exists(current) and resolved ~= "" and kind ~= "none" then
                    prev_path_sig:set(current)
                    cur_path_sig:set(resolved)
                    anim_kind_sig:set(kind)
                    anim_start_ms = 0
                    anim_clock_armed = true
                    anim_active_sig:set(true)
                else
                    anim_clock_armed = false
                    anim_active_sig:set(false)
                    prev_path_sig:set("")
                    cur_path_sig:set(resolved)
                end
                for _, win in pairs(windows) do
                    pcall(function()
                        win:redraw()
                    end)
                end
            end

            local function sync_wallpaper_from_config()
                local cfg = shell.config.options:get()
                local bg_cfg = cfg.background or {}
                local raw = bg_cfg.wallpaper_path or ""
                local anim_setting = if type(bg_cfg.wallpaper_animation) == "string"
                    then bg_cfg.wallpaper_animation
                    else "random"
                local want_blur = bg_cfg.show_blur == true
                local blur_r = math.clamp(math.floor(tonumber(bg_cfg.blur_radius) or 24), 4, 64)

                if raw == "" or not fs.exists(raw) then
                    apply_resolved_path("", "none")
                    return
                end

                if not want_blur then
                    apply_resolved_path(raw, anim_setting)
                    return
                end

                shell.dirs.ensure_dir(CACHE_DIR)
                local cached = CACHE_DIR .. "/" .. hash_path(raw .. "_blur" .. tostring(blur_r)) .. ".jpg"
                if fs.exists(cached) then
                    apply_resolved_path(cached, anim_setting)
                    return
                end

                prep_seq += 1
                local seq = prep_seq
                local tmp = cached .. ".tmp.jpg"
                local blur_arg = " -blur 0x" .. tostring(math.max(2, math.floor(blur_r * 0.45)))
                local cmd = "magick " .. shell_quote(raw) .. "[0] -auto-orient -resize '1920x1080>'"
                    .. blur_arg .. " -quality 90 " .. shell_quote(tmp)
                    .. " && mv -f " .. shell_quote(tmp) .. " " .. shell_quote(cached)
                process.exec({ "sh", "-c", cmd }, function(ok: boolean)
                    if seq ~= prep_seq then
                        return
                    end
                    if ok and fs.exists(cached) then
                        apply_resolved_path(cached, anim_setting)
                    else
                        apply_resolved_path(raw, anim_setting)
                    end
                end)
            end

            local function create_window(output_name: string)
                return ui.window({
                    layer = "background",
                    output = output_name,
                    anchor = { "top", "right", "bottom", "left" },
                    exclusive_zone = -1,
                    keyboard = "none",
                    namespace = "hati:background",
                }, function()
                    local cfg = shell.config.options:get()
                    local colors = shell.appearance.colors:get()
                    local cur = cur_path_sig:get()
                    local prev = prev_path_sig:get()
                    local animating = anim_active_sig:get()
                    local kind = anim_kind_sig:get()

                    local hide_fs = cfg.background.hide_when_fullscreen == true
                        and has_fullscreen_on_output(wm, output_name)

                    if hide_fs then
                        return ui.box({
                            width = "100%",
                            height = "100%",
                            background = colors.layer0_base,
                        })
                    end

                    if animating and prev ~= "" and cur ~= "" then
                        local _ = ui.clock()
                        local raw_t = if anim_clock_armed
                            then 0.0
                            else math.clamp((time.now() - anim_start_ms) / anim_duration_ms, 0, 1)
                        return ui.canvas({
                            width = "100%",
                            height = "100%",
                        }, function(dc: any, box: any)
                            dc:rect(box.x, box.y, box.w, box.h, colors.layer0_base)
                            if anim_clock_armed then
                                dc:image(box.x, box.y, box.w, box.h, prev, { fit = "cover" })
                                -- Trigger async decode/upload for the incoming wallpaper before starting the clock.
                                local drawn, loading = dc:image(box.x, box.y, box.w, box.h, cur, {
                                    fit = "cover",
                                    tint = { 255, 255, 255, 0 },
                                })
                                if drawn or not loading then
                                    anim_clock_armed = false
                                    anim_start_ms = time.now()
                                    if finish_timer ~= nil then
                                        time.cancel(finish_timer)
                                    end
                                    finish_timer = time.after(anim_duration_ms + 80, function()
                                        finish_timer = nil
                                        anim_active_sig:set(false)
                                        prev_path_sig:set("")
                                    end)
                                end
                                return
                            end
                            draw_transition(dc, box.x, box.y, box.w, box.h, prev, cur, kind, raw_t, colors.primary)
                        end)
                    end

                    if cur ~= "" then
                        return ui.image(cur, {
                            width = "100%",
                            height = "100%",
                            fit = "cover",
                        }, {
                            ui.box({
                                width = "100%",
                                height = "100%",
                                background = colors.layer0_base,
                            }),
                        })
                    end

                    return ui.box({
                        width = "100%",
                        height = "100%",
                        background = colors.layer0_base,
                    })
                end)
            end

            local function sync_outputs()
                local outputs = shell.outputs:get()
                local alive: { [string]: boolean } = {}
                for _, out_name in ipairs(outputs) do
                    alive[out_name] = true
                    if windows[out_name] == nil then
                        windows[out_name] = create_window(out_name)
                    end
                end
                for out_name, win in pairs(windows) do
                    if not alive[out_name] then
                        pcall(function()
                            win:delete()
                        end)
                        windows[out_name] = nil
                    end
                end
            end

            local stop_wall = state.effect(function()
                sync_wallpaper_from_config()
                return nil
            end)

            local stop_outputs = state.effect(function()
                sync_outputs()
                return nil
            end)

            return function()
                stop_wall()
                stop_outputs()
                if finish_timer ~= nil then
                    time.cancel(finish_timer)
                    finish_timer = nil
                end
                for _, win in pairs(windows) do
                    pcall(function()
                        win:delete()
                    end)
                end
                table.clear(windows)
            end
        end,
    }
end

return background
