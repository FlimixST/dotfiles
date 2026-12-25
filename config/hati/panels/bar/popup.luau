--!strict

local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")
local sheet_motion = require("../../core/sheet_motion")

export type PopupSpec = {
    id: string,
    width: number,
    height: number,
    max_height: number?,
    measure_height: ((ctx: any) -> number)?,
    render: (ctx: any, colors: any, alpha: number) -> any,
}

export type AnchorBox = {
    x: number,
    y: number,
    w: number,
    h: number,
}

local popup_mod = {}

function popup_mod.create_manager(ctx: any)
    local active_spec: PopupSpec? = nil
    local active_out: string? = nil
    local active_anchor: AnchorBox = { x = 0, y = 0, w = 0, h = 0 }
    local output_widths: { [string]: number } = {}
    local output_windows: { [string]: any } = {}

    local target_hovered = false
    local popup_hovered = false
    local close_timer: number? = nil
    local destroy_timer: number? = nil
    local launch_timer: number? = nil
    local content_timer: number? = nil

    local open_sig = state.signal(false)
    local content_sig = state.signal(false)
    local spec_ver = state.signal(0)
    local win: any = nil
    local win_out: string? = nil
    local win_w = 0
    local win_h = 0
    local card_rect = { x = 0, y = 0, w = 0, h = 0 }

    local function cancel_timer(tid: number?): nil
        if tid ~= nil then
            time.cancel(tid)
        end
        return nil
    end

    local function destroy_window()
        destroy_timer = cancel_timer(destroy_timer)
        launch_timer = cancel_timer(launch_timer)
        content_timer = cancel_timer(content_timer)
        if win ~= nil then
            pcall(function()
                win:delete()
            end)
            win = nil
            win_out = nil
            win_w = 0
            win_h = 0
        end
    end

    local function start_open_sequence()
        close_timer = cancel_timer(close_timer)
        destroy_timer = cancel_timer(destroy_timer)
        open_sig:set(true)
        content_timer = cancel_timer(content_timer)
        content_timer = time.after(80, function()
            content_timer = nil
            if open_sig:get() then
                content_sig:set(true)
            end
        end)
    end

    local function schedule_close()
        close_timer = cancel_timer(close_timer)
        close_timer = time.after(70, function()
            close_timer = nil
            if not target_hovered and not popup_hovered then
                content_timer = cancel_timer(content_timer)
                content_sig:set(false)
                open_sig:set(false)
                destroy_timer = cancel_timer(destroy_timer)
                destroy_timer = time.after(260, function()
                    destroy_timer = nil
                    if not open_sig:get() then
                        destroy_window()
                    end
                end)
            end
        end)
    end

    local function compute_geometry(spec: PopupSpec, out_name: string?, anchor: AnchorBox)
        local sizes = ctx.appearance.sizes:get()
        local elev = math.min(sizes.elevation_margin or 10, 10)
        local bounce_x = 10
        local bounce_y = 14
        local card_pad = 10
        local card_w = spec.width + card_pad * 2
        local max_h = spec.max_height or spec.height
        local card_h = max_h + card_pad * 2
        local total_w = card_w + elev * 2 + bounce_x
        local total_h = card_h + elev * 2 + bounce_y
        local out_key = out_name or "__default__"
        local screen_w = output_widths[out_key] or 1920
        local center_x = anchor.x + anchor.w * 0.5
        local left_px = math.floor(math.clamp(center_x - total_w * 0.5, 4, math.max(4, screen_w - total_w - 4)) + 0.5)

        return {
            elev = elev,
            bounce_x = bounce_x,
            bounce_y = bounce_y,
            card_pad = card_pad,
            card_w = card_w,
            card_h = card_h,
            total_w = total_w,
            total_h = total_h,
            left_px = left_px,
            exclusive_zone = 0,
            edge_margin = 0,
        }
    end

    local function ensure_window(spec: PopupSpec, out_name: string?, anchor: AnchorBox)
        local g = compute_geometry(spec, out_name, anchor)
        local anchors = { "top", "left" }

        if win ~= nil and win_out ~= out_name then
            destroy_window()
        end

        if win == nil then
            open_sig:set(false)
            content_sig:set(false)
            win_out = out_name
            win_w = g.total_w
            win_h = g.total_h

            win = ui.window({
                layer = "overlay",
                anchor = anchors,
                width = g.total_w,
                height = g.total_h,
                exclusive_zone = g.exclusive_zone,
                keyboard = "none",
                namespace = "hati:popup",
                output = out_name,
            }, function()
                local _ = spec_ver:get()
                local cur = active_spec
                if cur == nil then
                    return ui.box({ width = 0, height = 0 })
                end

                local is_open = open_sig:get()
                local show_content = content_sig:get()
                local colors = ctx.appearance.colors:get()
                local rounding = ctx.appearance.rounding
                local cur_g = compute_geometry(cur, active_out, active_anchor)

                local anim = sheet_motion("bar_popup", is_open, show_content)
                if not anim.visible then
                    return ui.box({ width = cur_g.total_w, height = cur_g.total_h })
                end
                local alpha = anim.alpha
                local sy = anim.sy
                local c_alpha = anim.content_alpha
                local shift_px = anim.shift_px

                local target_inner_h = if cur.measure_height ~= nil then cur.measure_height(ctx) else cur.height
                local smooth_inner_h = ui.spring(
                    "bar_popup_ih_" .. cur.id,
                    target_inner_h,
                    { damping = 1.0, stiffness = 420.0 }
                )
                local target_card_h = smooth_inner_h + cur_g.card_pad * 2
                local cur_w = anim.w(cur_g.card_w, 24)
                local cur_h = math.max(24, math.floor(target_card_h * sy + 0.5))
                card_rect.x = (cur_g.total_w - cur_w) * 0.5
                card_rect.y = 6
                card_rect.w = cur_w
                card_rect.h = cur_h
                local card_r = rounding.large + 5
                local bg = ctx.color_utils.apply_alpha(colors.ui_popup_background, alpha)
                local border = ctx.color_utils.apply_alpha(colors.layer0_border, alpha)
                local shadow_col = { 0, 0, 0, math.floor(96 * alpha) }

                local inner: any = nil
                if c_alpha > 0.01 then
                    inner = ui.box({
                        width = cur.width,
                        height = math.floor(smooth_inner_h + 0.5),
                        margin_top = -shift_px,
                        justify = "start",
                        align = "center",
                    }, cur.render(ctx, colors, c_alpha))
                end

                local card = ui.box({
                    key = "bar_popup_card",
                    width = cur_w,
                    height = cur_h,
                    padding_top = cur_g.card_pad,
                    radius = card_r,
                    background = bg,
                    border_width = 1,
                    border_color = border,
                    clip = true,
                    justify = "start",
                    align = "center",
                    shadow = {
                        blur = 14,
                        offset_y = 4,
                        color = shadow_col,
                    },
                }, inner)

                return ui.column({
                    width = "100%",
                    height = "100%",
                    padding_top = 6,
                    padding_bottom = cur_g.bounce_y,
                    justify = "start",
                    align = "center",
                }, card)
            end)

            win:on("move", function(px: number, py: number)
                local inside = card_rect.w > 0
                    and card_rect.h > 0
                    and px >= card_rect.x
                    and px <= card_rect.x + card_rect.w
                    and py >= 0
                    and py <= card_rect.y + card_rect.h
                if inside then
                    if not popup_hovered then
                        popup_hovered = true
                        start_open_sequence()
                    else
                        close_timer = cancel_timer(close_timer)
                        destroy_timer = cancel_timer(destroy_timer)
                    end
                elseif popup_hovered then
                    popup_hovered = false
                    if not target_hovered then
                        schedule_close()
                    end
                end
            end)

            win:on("leave", function()
                popup_hovered = false
                if not target_hovered then
                    schedule_close()
                end
            end)

            win:margin(g.edge_margin, 0, 0, g.left_px)

            -- Defer open by one tick so springs initialize at their closed values before animating in.
            launch_timer = cancel_timer(launch_timer)
            launch_timer = time.after(16, function()
                launch_timer = nil
                if target_hovered or popup_hovered then
                    start_open_sequence()
                end
            end)
        else
            if g.total_w ~= win_w or g.total_h ~= win_h then
                win_w = g.total_w
                win_h = g.total_h
                win:configure({
                    anchor = anchors,
                    width = g.total_w,
                    height = g.total_h,
                })
            end
            win:margin(g.edge_margin, 0, 0, g.left_px)
            start_open_sequence()
        end
    end

    local function set_output_width(out_name: string?, width: number)
        if width > 0 then
            output_widths[out_name or "__default__"] = width
        end
    end

    local function set_output_window(out_name: string?, target_win: any)
        output_windows[out_name or "__default__"] = target_win
    end

    local function get_output_window(out_name: string?): any
        return output_windows[out_name or "__default__"]
    end

    local function set_hover(spec: PopupSpec, is_over: boolean, out_name: string?, anchor: AnchorBox?)
        local cfg = ctx.config.options:get()
        local tooltips = cfg.bar.tooltips
        if tooltips ~= nil and tooltips.enable == false then
            return
        end

        if is_over then
            target_hovered = true
            close_timer = cancel_timer(close_timer)
            destroy_timer = cancel_timer(destroy_timer)
            active_spec = spec
            active_out = out_name
            if anchor ~= nil and anchor.w > 0 then
                active_anchor = anchor
            end
            spec_ver:set(spec_ver:get() + 1)
            ensure_window(spec, out_name, active_anchor)
        else
            if active_spec ~= nil and active_spec.id == spec.id then
                target_hovered = false
                if not popup_hovered then
                    schedule_close()
                end
            end
        end
    end

    local function destroy()
        close_timer = cancel_timer(close_timer)
        destroy_window()
    end

    return {
        set_output_width = set_output_width,
        set_output_window = set_output_window,
        get_output_window = get_output_window,
        set_hover = set_hover,
        destroy = destroy,
    }
end

return popup_mod
