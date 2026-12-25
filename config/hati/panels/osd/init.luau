--!strict

local audio = require("@hati/audio")
local brightness = require("@hati/brightness")
local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")

local config = require("../../config")
local wm_helpers = require("../../lib/wm_helpers")
local shell_state = require("../../services/shell_state")
local theme = require("../../theme")
local fonts = require("../../theme/fonts")
local icons = require("../../theme/icons")
local sheet = require("../../ui/sheet")
local vertical_slider = require("../../ui/vertical_slider")

local PILL_WIDTH = 52
local PILL_HEIGHT = 256
local CAP_SIZE = 40
local COL_PADDING = 6
local COL_GAP = 8

type OsdKind = "volume" | "brightness"

local function start(): (() -> ())?
    local open_sig = state.signal(false)
    local kind_sig = state.signal("volume" :: OsdKind)
    local volume_sig = state.signal(audio.state:peek().volume)
    local muted_sig = state.signal(audio.state:peek().muted)
    local bright_sig = state.signal(brightness.percent:peek())

    local hide_timer: number? = nil
    local close_timer: number? = nil
    local win: ui.Window? = nil
    local win_output: string? = nil
    local win_w = 0
    local win_h = 0
    local syncing_state = false

    local function cancel_hide_timer()
        if hide_timer ~= nil then
            time.cancel(hide_timer)
            hide_timer = nil
        end
    end

    local function cancel_close_timer()
        if close_timer ~= nil then
            time.cancel(close_timer)
            close_timer = nil
        end
    end

    local function close_osd()
        cancel_hide_timer()
        open_sig:set(false)
        syncing_state = true
        shell_state.osd_volume:set(false)
        shell_state.osd_brightness:set(false)
        syncing_state = false
    end

    local function destroy_win()
        cancel_close_timer()
        if win ~= nil then
            win:delete()
            win = nil
            win_output = nil
        end
    end

    local function ensure_win()
        cancel_close_timer()
        local elev = theme.sizes.elevation_margin

        local total_w = PILL_WIDTH + 2 * elev
        local total_h = PILL_HEIGHT + 2 * elev
        local out = wm_helpers.focused_output()

        if win ~= nil and win_output == out and win_w == total_w and win_h == total_h then
            return
        end
        destroy_win()

        win_output = out
        win_w = total_w
        win_h = total_h

        win = ui.window({
            layer = "overlay",
            output = out,
            anchor = { "right" },
            margin = { right = 4 },
            width = total_w,
            height = total_h,
            exclusive_zone = 0,
            keyboard = "none",
            namespace = "hati:onScreenDisplay",
        }, function()
            local is_open = open_sig:get()
            local kind = kind_sig:get()
            local vol = volume_sig:get()
            local is_muted = muted_sig:get()
            local br = bright_sig:get()
            local colors = theme.colors:get()
            local cur_elev = theme.sizes.elevation_margin

            local motion = sheet.motion("osd_pill", is_open, is_open, {
                closed_sx = 0.72,
                closed_sy = 0.88,
                shift_max = 10,
            })

            if not is_open and not motion.visible then
                if close_timer == nil then
                    -- TODO(hati): remove 1ms defer once window:delete() is safe inside render().
                    close_timer = time.after(1, function()
                        close_timer = nil
                        if not open_sig:peek() then
                            destroy_win()
                        end
                    end)
                end
                return ui.box({ width = total_w, height = total_h })
            end
            cancel_close_timer()

            local target_val = if kind == "brightness" then (br / 100) else (vol / 100)
            local smooth_val = ui.spring("osd_value", target_val, {
                damping = 0.9,
                stiffness = 420.0,
            })

            local icon_name: string
            if kind == "brightness" then
                icon_name = "light_mode"
            elseif is_muted or vol <= 0 then
                icon_name = "volume_off"
            else
                icon_name = "volume_up"
            end

            local slider_h = math.max(60, PILL_HEIGHT - COL_PADDING * 2 - CAP_SIZE * 2 - COL_GAP * 2)
            local display_pct = math.floor(target_val * 100 + 0.5)

            local alpha = motion.alpha
            local ct_alpha = motion.content_alpha
            local shift_x = motion.shift_px

            local pill_card = ui.box({
                key = "osd_pill_card",
                width = motion.w(PILL_WIDTH, 32),
                height = motion.h(PILL_HEIGHT, 120),
                radius = 999,
                background = ui.with_alpha(colors.ui_background, alpha),
                padding = COL_PADDING,
                justify = "center",
                align = "center",
                on_hover = function(hovered: boolean)
                    if hovered and open_sig:peek() then
                        close_osd()
                    end
                end,
            }, {
                ui.column({
                    width = "100%",
                    height = "100%",
                    align = "center",
                    justify = "space_between",
                    gap = COL_GAP,
                    opacity = ct_alpha,
                }, {
                    ui.box({
                        width = CAP_SIZE,
                        height = CAP_SIZE,
                        radius = 999,
                        background = ui.with_alpha(colors.tertiary_container, ct_alpha),
                        justify = "center",
                        align = "center",
                    }, {
                        ui.text(tostring(display_pct), {
                            font = fonts.numbers,
                            font_size = 13,
                            color = ui.with_alpha(colors.on_tertiary_container, ct_alpha),
                        }),
                    }),
                    vertical_slider(smooth_val, slider_h, ct_alpha),
                    ui.box({
                        width = CAP_SIZE,
                        height = CAP_SIZE,
                        radius = 999,
                        background = ui.with_alpha(colors.secondary_container, ct_alpha),
                        justify = "center",
                        align = "center",
                    }, {
                        icons.node(icon_name, {
                            size = 22,
                            color = ui.with_alpha(colors.on_secondary_container, ct_alpha),
                        }),
                    }),
                }),
            })

            return ui.row({
                width = total_w,
                height = total_h,
                padding = cur_elev,
                padding_left = cur_elev + math.max(0, shift_x),
                padding_right = math.max(0, cur_elev - shift_x),
                align = "center",
                justify = "end",
            }, pill_card)
        end)
    end

    local function trigger_osd(kind: OsdKind)
        kind_sig:set(kind)
        open_sig:set(true)
        syncing_state = true
        shell_state.osd_volume:set(kind == "volume")
        shell_state.osd_brightness:set(kind == "brightness")
        syncing_state = false
        ensure_win()

        cancel_hide_timer()
        hide_timer = time.after(math.max(200, config.osd.timeout), function()
            hide_timer = nil
            close_osd()
        end)
    end

    local audio_ready = false
    local last_vol = 0
    local last_muted = false
    local stop_audio = audio.state:watch(function(snap: audio.AudioState)
        if not snap.available then
            return
        end
        local vol = snap.volume
        local muted = snap.muted
        volume_sig:set(vol)
        muted_sig:set(muted)

        if not audio_ready then
            audio_ready = true
            last_vol = vol
            last_muted = muted
            return
        end
        if vol == last_vol and muted == last_muted then
            return
        end
        last_vol = vol
        last_muted = muted
        trigger_osd("volume")
    end)

    local bright_ready = false
    local last_bright = brightness.percent:peek()
    local stop_bright = brightness.percent:watch(function(pct: number)
        bright_sig:set(pct)
        if not bright_ready then
            bright_ready = true
            last_bright = pct
            return
        end
        if pct == last_bright then
            return
        end
        last_bright = pct
        trigger_osd("brightness")
    end)

    local stop_vol_state = shell_state.osd_volume:watch(function(v: boolean)
        if syncing_state then
            return
        end
        if v then
            trigger_osd("volume")
        elseif open_sig:peek() and kind_sig:peek() == "volume" then
            close_osd()
        end
    end)

    local stop_br_state = shell_state.osd_brightness:watch(function(v: boolean)
        if syncing_state then
            return
        end
        if v then
            trigger_osd("brightness")
        elseif open_sig:peek() and kind_sig:peek() == "brightness" then
            close_osd()
        end
    end)

    return function()
        cancel_hide_timer()
        stop_audio()
        stop_bright()
        stop_vol_state()
        stop_br_state()
        destroy_win()
    end
end

return {
    name = "osd",
    start = start,
}
