--!strict

local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")

local sheet_motion = require("../../core/sheet_motion")

local osd = {}

local PILL_WIDTH = 52
local PILL_HEIGHT = 256
local CAP_SIZE = 40
local COL_PADDING = 6
local COL_GAP = 8
local TRACK_WIDTH = 30
local HANDLE_WIDTH = 39
local HANDLE_HEIGHT = 3
local HANDLE_GAP = 4
local TRACK_RADIUS = 9
local UNSHARPEN_RADIUS = 2
local PROTECT_BANNER_W = 240

local function focused_output_name(wm: any): string?
    local outputs = wm.outputs:peek()
    if type(outputs) ~= "table" then
        return nil
    end
    for _, o in ipairs(outputs) do
        if type(o) == "table" and o.focused == true and type(o.name) == "string" and o.name ~= "" then
            return o.name
        end
    end
    for _, o in ipairs(outputs) do
        if type(o) == "table" and type(o.name) == "string" and o.name ~= "" then
            return o.name
        end
    end
    return nil
end

local function render_vertical_slider(
    value: number,
    track_h: number,
    colors: any,
    alpha: number
)
    local clamped = math.clamp(value, 0, 1)
    local eff_h = math.max(1, track_h - HANDLE_GAP * 2)
    local handle_y = HANDLE_GAP + (1 - clamped) * eff_h - HANDLE_HEIGHT * 0.5
    local top_h = math.max(0, handle_y - HANDLE_GAP)
    local bot_y = handle_y + HANDLE_HEIGHT + HANDLE_GAP
    local bot_h = math.max(0, track_h - bot_y)
    local track_x = math.floor((HANDLE_WIDTH - TRACK_WIDTH) * 0.5)

    local children: { any } = {}

    if top_h >= 2 then
        children[#children + 1] = ui.box({
            position = "absolute",
            left = track_x,
            top = 0,
            width = TRACK_WIDTH,
            height = math.floor(top_h + 0.5),
            radius = { TRACK_RADIUS, TRACK_RADIUS, UNSHARPEN_RADIUS, UNSHARPEN_RADIUS },
            background = ui.with_alpha(colors.secondary_container, alpha),
        })
    end

    if bot_h >= 2 then
        children[#children + 1] = ui.box({
            position = "absolute",
            left = track_x,
            top = math.floor(bot_y + 0.5),
            width = TRACK_WIDTH,
            height = math.floor(bot_h + 0.5),
            radius = { UNSHARPEN_RADIUS, UNSHARPEN_RADIUS, TRACK_RADIUS, TRACK_RADIUS },
            background = ui.with_alpha(colors.primary, alpha),
        })
    end

    children[#children + 1] = ui.box({
        position = "absolute",
        left = 0,
        top = math.floor(handle_y + 0.5),
        width = HANDLE_WIDTH,
        height = HANDLE_HEIGHT,
        radius = 999,
        background = ui.with_alpha(colors.primary, alpha),
    })

    return ui.box({
        width = HANDLE_WIDTH,
        height = track_h,
    }, children)
end

function osd.create(_ctx: any)
    return {
        name = "osd",
        enabled = function()
            return true
        end,
        start = function(shell: any)
            local wm = shell.services.wm()
            local audio = shell.services.audio()
            local brightness = shell.services.brightness()

            local open_sig = state.signal(false)
            local kind_sig = state.signal("volume")
            local volume_sig = state.signal(0)
            local muted_sig = state.signal(false)
            local bright_sig = state.signal(brightness.percent:peek())
            local protect_msg_sig = state.signal("")

            local hide_timer: number? = nil
            local win: any = nil
            local win_output: string? = nil
            local win_has_msg: boolean = false
            local win_w: number = 0
            local win_h: number = 0
            local close_pending = false
            local syncing_state = false

            local function cancel_timer()
                if hide_timer ~= nil then
                    time.cancel(hide_timer)
                    hide_timer = nil
                end
            end

            local function close_osd()
                cancel_timer()
                open_sig:set(false)
                protect_msg_sig:set("")
                syncing_state = true
                shell.states.osd_volume_open:set(false)
                shell.states.osd_brightness_open:set(false)
                syncing_state = false
            end

            local function destroy_win()
                if win ~= nil then
                    pcall(function()
                        win:delete()
                    end)
                    win = nil
                    win_output = nil
                end
                close_pending = false
            end

            local function ensure_win()
                local sizes = shell.appearance.sizes:peek()
                local elev = tonumber(sizes.elevation_margin) or 10
                local has_msg = protect_msg_sig:peek() ~= ""

                local total_w = PILL_WIDTH + 2 * elev + (if has_msg then PROTECT_BANNER_W else 0)
                local total_h = PILL_HEIGHT + 2 * elev
                local out = focused_output_name(wm)

                if win ~= nil and win_output == out and win_has_msg == has_msg and win_w == total_w and win_h == total_h then
                    return
                end
                destroy_win()

                win_output = out
                win_has_msg = has_msg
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
                    local pmsg = protect_msg_sig:get()
                    local colors = shell.appearance.colors:get()
                    local rounding = shell.appearance.rounding
                    local cur_sizes = shell.appearance.sizes:get()
                    local cur_elev = tonumber(cur_sizes.elevation_margin) or 10

                    local motion = sheet_motion("osd_pill", is_open, is_open, {
                        closed_sx = 0.72,
                        closed_sy = 0.88,
                        shift_max = 10,
                    })

                    if not is_open and not motion.visible then
                        if not close_pending then
                            close_pending = true
                            time.after(0, function()
                                if not open_sig:peek() then
                                    destroy_win()
                                end
                            end)
                        end
                        return ui.box({ width = total_w, height = total_h })
                    end
                    close_pending = false

                    local target_val = if kind == "brightness" then (br / 100) else (vol / 100)
                    local smooth_val = ui.spring("osd_value", target_val, {
                        damping = 0.9,
                        stiffness = 420.0,
                    })

                    local icon_svg: string
                    if kind == "brightness" then
                        icon_svg = shell.icon_pack.get("sun", "broken")
                    elseif is_muted or vol <= 0 then
                        icon_svg = shell.icon_pack.get("volume-cross", "broken")
                    else
                        icon_svg = shell.icon_pack.get("volume-loud", "broken")
                    end

                    local slider_h = math.max(60, PILL_HEIGHT - COL_PADDING * 2 - CAP_SIZE * 2 - COL_GAP * 2)
                    local display_pct = math.floor(target_val * 100 + 0.5)

                    local alpha = motion.alpha
                    local ct_alpha = motion.content_alpha
                    local shift_x = motion.shift_px

                    local row_children: { any } = {}

                    if pmsg ~= "" then
                        row_children[#row_children + 1] = ui.box({
                            margin_right = 8,
                            padding = 10,
                            radius = rounding.normal,
                            background = ui.with_alpha(colors.error, alpha),
                            shadow = if alpha > 0.2 then {
                                blur = 12,
                                offset_y = 2,
                                color = { 0, 0, 0, math.floor(90 * alpha) },
                            } else nil,
                        }, {
                            ui.row({
                                align = "center",
                                gap = 8,
                                opacity = ct_alpha,
                            }, {
                                ui.icon(shell.icon_pack.get("danger-circle", "broken"), {
                                    size = 20,
                                    color = ui.with_alpha(colors.on_error, ct_alpha),
                                }),
                                ui.text(pmsg, {
                                    font = shell.fonts.main,
                                    font_size = 13,
                                    color = ui.with_alpha(colors.on_error, ct_alpha),
                                }),
                            }),
                        })
                    end

                    row_children[#row_children + 1] = ui.box({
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
                                    font = shell.fonts.numbers,
                                    font_size = 13,
                                    color = ui.with_alpha(colors.on_tertiary_container, ct_alpha),
                                }),
                            }),
                            render_vertical_slider(smooth_val, slider_h, colors, ct_alpha),
                            ui.box({
                                width = CAP_SIZE,
                                height = CAP_SIZE,
                                radius = 999,
                                background = ui.with_alpha(colors.secondary_container, ct_alpha),
                                justify = "center",
                                align = "center",
                            }, {
                                ui.icon(icon_svg, {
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
                    }, row_children)
                end)
            end

            local function trigger_osd(kind: string)
                kind_sig:set(kind)
                shell.states.osd_indicator_type:set(kind)
                open_sig:set(true)
                syncing_state = true
                shell.states.osd_volume_open:set(kind == "volume")
                shell.states.osd_brightness_open:set(kind == "brightness")
                syncing_state = false
                ensure_win()

                cancel_timer()
                local timeout = tonumber(shell.config.peek("osd.timeout")) or 1000
                hide_timer = time.after(math.max(200, timeout), function()
                    hide_timer = nil
                    close_osd()
                end)
            end

            local audio_ready = false
            local last_vol = 0
            local last_muted = false
            local stop_audio = audio.state:watch(function(snap: any)
                if type(snap) ~= "table" or snap.available ~= true then
                    return
                end
                local vol = tonumber(snap.volume) or 0
                local muted = snap.muted == true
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

                local prot = shell.config.peek("audio.protection")
                local prot_enabled = type(prot) == "table" and prot.enable == true
                if prot_enabled and vol > last_vol then
                    local max_inc = tonumber(prot.max_allowed_increase) or 10
                    local max_allowed = tonumber(prot.max_allowed) or 99
                    if (vol - last_vol) > max_inc then
                        audio.adjust_volume(last_vol - vol, max_allowed)
                        protect_msg_sig:set("Sudden volume increase blocked")
                        trigger_osd("volume")
                        return
                    elseif vol > max_allowed then
                        audio.adjust_volume(max_allowed - vol, max_allowed)
                        protect_msg_sig:set("Volume capped at " .. tostring(max_allowed) .. "%")
                        last_vol = max_allowed
                        trigger_osd("volume")
                        return
                    end
                end

                last_vol = vol
                last_muted = muted
                protect_msg_sig:set("")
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
                protect_msg_sig:set("")
                trigger_osd("brightness")
            end)

            local stop_vol_state = shell.states.osd_volume_open:watch(function(v: boolean)
                if syncing_state then
                    return
                end
                if v then
                    trigger_osd("volume")
                elseif open_sig:peek() and kind_sig:peek() == "volume" then
                    close_osd()
                end
            end)

            local stop_br_state = shell.states.osd_brightness_open:watch(function(v: boolean)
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
                cancel_timer()
                if stop_audio ~= nil then
                    stop_audio()
                end
                if stop_bright ~= nil then
                    stop_bright()
                end
                stop_vol_state()
                stop_br_state()
                destroy_win()
            end
        end,
    }
end

return osd
