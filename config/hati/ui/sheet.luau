--!strict

local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")

export type SheetMotionOpts = {
    closed_sx: number?,
    closed_sy: number?,
    shift_max: number?,
}

export type SheetMotion = {
    sx: number,
    sy: number,
    alpha: number,
    content_alpha: number,
    shift_px: number,
    visible: boolean,
    w: (target_w: number, min_px: number?) -> number,
    h: (target_h: number, min_px: number?) -> number,
}

export type SheetWindowOpts = {
    key: string,
    open_signal: state.Signal<boolean>,
    window_options: () -> ui.WindowOptions,
    motion_opts: SheetMotionOpts?,
    content_delay_ms: number?,
    on_before_open: (() -> ())?,
    on_after_close: (() -> ())?,
    render: (win: ui.Window, motion: SheetMotion, is_open: boolean) -> ui.Node?,
}

export type SheetController = {
    stop: () -> (),
    destroy: () -> (),
}

local SPEC = {
    open_sy = { damping = 0.58, stiffness = 280.0 },
    open_sx = { damping = 0.64, stiffness = 250.0 },
    close_size = { damping = 1.0, stiffness = 560.0 },
    open_alpha = { damping = 1.0, stiffness = 420.0 },
    close_alpha = { damping = 1.0, stiffness = 580.0 },
    open_content_alpha = { damping = 1.0, stiffness = 360.0 },
    close_content_alpha = { damping = 1.0, stiffness = 700.0 },
    open_content_shift = { damping = 0.68, stiffness = 280.0 },
    close_content_shift = { damping = 1.0, stiffness = 650.0 },
}

-- Even pixel widths keep centered sheets symmetric and prevent 1px jitter.
local function round_even(value: number, min_px: number): number
    local even = math.floor(value * 0.5 + 0.5) * 2
    return math.max(min_px, even)
end

local sheet = {}

function sheet.motion(
    key: string,
    is_open: boolean,
    show_content: boolean?,
    opts: SheetMotionOpts?
): SheetMotion
    local show_ct = if show_content ~= nil then show_content else is_open
    local o = opts or {}
    local closed_sx = o.closed_sx or 0.8
    local closed_sy = o.closed_sy or 0.4
    local shift_max = o.shift_max or 16

    local sy = ui.spring(
        key .. "_sy",
        if is_open then 1.0 else closed_sy,
        if is_open then SPEC.open_sy else SPEC.close_size
    )
    local sx = ui.spring(
        key .. "_sx",
        if is_open then 1.0 else closed_sx,
        if is_open then SPEC.open_sx else SPEC.close_size
    )
    local card_a = ui.spring(
        key .. "_ca",
        if is_open then 1.0 else 0.0,
        if is_open then SPEC.open_alpha else SPEC.close_alpha
    )
    local content_a = ui.spring(
        key .. "_cta",
        if show_ct then 1.0 else 0.0,
        if show_ct then SPEC.open_content_alpha else SPEC.close_content_alpha
    )
    local content_shift = ui.spring(
        key .. "_cts",
        if show_ct then 0.0 else 1.0,
        if show_ct then SPEC.open_content_shift else SPEC.close_content_shift
    )

    local alpha = math.clamp(card_a, 0, 1)
    return {
        sx = sx,
        sy = sy,
        alpha = alpha,
        content_alpha = math.clamp(content_a * alpha, 0, 1),
        shift_px = math.floor(content_shift * shift_max + 0.5),
        visible = alpha >= 0.02,
        w = function(target_w: number, min_px: number?): number
            return round_even(target_w * sx, min_px or 48)
        end,
        h = function(target_h: number, min_px: number?): number
            return round_even(target_h * sy, min_px or 32)
        end,
    }
end

function sheet.controller(opts: SheetWindowOpts): SheetController
    local win: ui.Window? = nil
    local anim_open = state.signal(false)
    local show_content = state.signal(false)
    local launch_timer: number? = nil
    local content_timer: number? = nil
    local destroy_timer: number? = nil
    local closing = false
    local destroy_scheduled = false
    local pending_reopen = false
    local content_delay = opts.content_delay_ms or 80

    local function cancel_timers()
        if launch_timer ~= nil then
            time.cancel(launch_timer)
            launch_timer = nil
        end
        if content_timer ~= nil then
            time.cancel(content_timer)
            content_timer = nil
        end
        if destroy_timer ~= nil then
            time.cancel(destroy_timer)
            destroy_timer = nil
        end
    end

    local open_win: () -> ()

    local function destroy_win()
        cancel_timers()
        closing = false
        destroy_scheduled = false
        anim_open:set(false)
        show_content:set(false)
        if win ~= nil then
            win:delete()
            win = nil
            if opts.on_after_close ~= nil then
                opts.on_after_close()
            end
        end
        if pending_reopen then
            pending_reopen = false
            if opts.open_signal:peek() then
                open_win()
            end
        end
    end

    open_win = function()
        if closing then
            -- Never write back to open_signal inside its own watcher; reopen after close finishes.
            pending_reopen = true
            return
        end
        pending_reopen = false
        cancel_timers()
        closing = false
        destroy_scheduled = false
        if opts.on_before_open ~= nil then
            opts.on_before_open()
        end

        if win == nil then
            anim_open:set(false)
            show_content:set(false)
            local wopts = opts.window_options()
            win = ui.window(wopts, function(w: ui.Window): ui.Node?
                local is_open = anim_open:get()
                local ct = show_content:get()
                local m = sheet.motion(opts.key, is_open, ct, opts.motion_opts)
                if closing and not is_open and not m.visible then
                    if not destroy_scheduled then
                        destroy_scheduled = true
                        if destroy_timer ~= nil then
                            time.cancel(destroy_timer)
                        end
                        -- TODO(hati): remove 1ms defer once window:delete() is safe inside render().
                        destroy_timer = time.after(1, destroy_win)
                    end
                    return nil
                end
                return opts.render(w, m, is_open)
            end)
            -- TODO(hati): remove 16ms launch timer once ui.spring supports an initial value.
            launch_timer = time.after(16, function()
                launch_timer = nil
                anim_open:set(true)
            end)
        else
            anim_open:set(true)
        end

        content_timer = time.after(content_delay, function()
            content_timer = nil
            show_content:set(true)
        end)
    end

    local function close_win()
        pending_reopen = false
        if win == nil or closing then
            return
        end
        cancel_timers()
        closing = true
        destroy_scheduled = false
        show_content:set(false)
        anim_open:set(false)
        -- Fallback cleanup in case the compositor stops ticking frame callbacks.
        destroy_timer = time.after(320, destroy_win)
    end

    local stop_watch = opts.open_signal:watch(function(is_open: boolean)
        if is_open then
            open_win()
        else
            close_win()
        end
    end)

    if opts.open_signal:peek() then
        open_win()
    end

    return {
        destroy = function()
            pending_reopen = false
            destroy_win()
        end,
        stop = function()
            stop_watch()
            pending_reopen = false
            destroy_win()
        end,
    }
end

return sheet
