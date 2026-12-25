--!strict

local process = require("@hati/process")
local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")

local shell_state = require("../../services/shell_state")
local theme = require("../../theme")
local fonts = require("../../theme/fonts")
local icons = require("../../theme/icons")
local sheet = require("../../ui/sheet")

type KeyDef = {
    label: string,
    shift: string?,
    caps: string?,
    shape: string,
    code: number?,
    mod: boolean?,
    icon: string?,
}

local BASE_W = 45
local BASE_H = 45
local KEY_GAP = 5
local KEYS_W = 15 * BASE_W + 14 * KEY_GAP
local KEYS_H = 32 + 5 * BASE_H + 5 * KEY_GAP
local SHEET_W = KEYS_W + 20
local SHEET_H = KEYS_H + 20
local SHIFT_DOUBLE_TAP_MS = 350

local WIDTH_MULT: { [string]: number } = {
    normal = 1.0,
    fn = 1.0,
    tab = 1.55,
    caps = 1.85,
    shift = 2.35,
    control = 1.35,
}

local ROWS: { { KeyDef } } = {
    {
        { label = "Esc", shape = "fn", code = 1 },
        { label = "F1", shape = "fn", code = 59 },
        { label = "F2", shape = "fn", code = 60 },
        { label = "F3", shape = "fn", code = 61 },
        { label = "F4", shape = "fn", code = 62 },
        { label = "F5", shape = "fn", code = 63 },
        { label = "F6", shape = "fn", code = 64 },
        { label = "F7", shape = "fn", code = 65 },
        { label = "F8", shape = "fn", code = 66 },
        { label = "F9", shape = "fn", code = 67 },
        { label = "F10", shape = "fn", code = 68 },
        { label = "F11", shape = "fn", code = 87 },
        { label = "F12", shape = "fn", code = 88 },
        { label = "PrtSc", shape = "fn", code = 99 },
        { label = "Del", shape = "fn", code = 111 },
    },
    {
        { label = "`", shift = "~", shape = "normal", code = 41 },
        { label = "1", shift = "!", shape = "normal", code = 2 },
        { label = "2", shift = "@", shape = "normal", code = 3 },
        { label = "3", shift = "#", shape = "normal", code = 4 },
        { label = "4", shift = "$", shape = "normal", code = 5 },
        { label = "5", shift = "%", shape = "normal", code = 6 },
        { label = "6", shift = "^", shape = "normal", code = 7 },
        { label = "7", shift = "&", shape = "normal", code = 8 },
        { label = "8", shift = "*", shape = "normal", code = 9 },
        { label = "9", shift = "(", shape = "normal", code = 10 },
        { label = "0", shift = ")", shape = "normal", code = 11 },
        { label = "-", shift = "_", shape = "normal", code = 12 },
        { label = "=", shift = "+", shape = "normal", code = 13 },
        { label = "Backspace", shape = "expand", code = 14, icon = "backspace" },
    },
    {
        { label = "Tab", shape = "tab", code = 15 },
        { label = "q", shift = "Q", shape = "normal", code = 16 },
        { label = "w", shift = "W", shape = "normal", code = 17 },
        { label = "e", shift = "E", shape = "normal", code = 18 },
        { label = "r", shift = "R", shape = "normal", code = 19 },
        { label = "t", shift = "T", shape = "normal", code = 20 },
        { label = "y", shift = "Y", shape = "normal", code = 21 },
        { label = "u", shift = "U", shape = "normal", code = 22 },
        { label = "i", shift = "I", shape = "normal", code = 23 },
        { label = "o", shift = "O", shape = "normal", code = 24 },
        { label = "p", shift = "P", shape = "normal", code = 25 },
        { label = "[", shift = "{", shape = "normal", code = 26 },
        { label = "]", shift = "}", shape = "normal", code = 27 },
        { label = "\\", shift = "|", shape = "expand", code = 43 },
    },
    {
        { label = "Caps", shape = "caps", code = 58, mod = true },
        { label = "a", shift = "A", shape = "normal", code = 30 },
        { label = "s", shift = "S", shape = "normal", code = 31 },
        { label = "d", shift = "D", shape = "normal", code = 32 },
        { label = "f", shift = "F", shape = "normal", code = 33 },
        { label = "g", shift = "G", shape = "normal", code = 34 },
        { label = "h", shift = "H", shape = "normal", code = 35 },
        { label = "j", shift = "J", shape = "normal", code = 36 },
        { label = "k", shift = "K", shape = "normal", code = 37 },
        { label = "l", shift = "L", shape = "normal", code = 38 },
        { label = ";", shift = ":", shape = "normal", code = 39 },
        { label = "'", shift = '"', shape = "normal", code = 40 },
        { label = "Enter", shape = "expand", code = 28, icon = "keyboard_return" },
    },
    {
        { label = "Shift", shift = "Shift", caps = "Caps", shape = "shift", code = 42, mod = true },
        { label = "z", shift = "Z", shape = "normal", code = 44 },
        { label = "x", shift = "X", shape = "normal", code = 45 },
        { label = "c", shift = "C", shape = "normal", code = 46 },
        { label = "v", shift = "V", shape = "normal", code = 47 },
        { label = "b", shift = "B", shape = "normal", code = 48 },
        { label = "n", shift = "N", shape = "normal", code = 49 },
        { label = "m", shift = "M", shape = "normal", code = 50 },
        { label = ",", shift = "<", shape = "normal", code = 51 },
        { label = ".", shift = ">", shape = "normal", code = 52 },
        { label = "/", shift = "?", shape = "normal", code = 53 },
        { label = "Shift", shift = "Shift", caps = "Caps", shape = "expand", code = 54, mod = true },
    },
    {
        { label = "Ctrl", shape = "control", code = 29, mod = true },
        { label = "Super", shape = "control", code = 125, mod = true },
        { label = "Alt", shape = "normal", code = 56, mod = true },
        { label = "Space", shape = "space", code = 57 },
        { label = "Alt", shape = "normal", code = 100, mod = true },
        { label = "Menu", shape = "control", code = 139 },
        { label = "Ctrl", shape = "control", code = 97, mod = true },
    },
}

local ALL_MOD_CODES = { 42, 54, 29, 97, 56, 100, 125 }

local function inject_key(code: number, down: boolean)
    -- CLI: ydotool - inject key events until hati exposes virtual keyboard
    process.spawn({ "ydotool", "key", tostring(code) .. ":" .. (if down then "1" else "0") })
end

local function release_all_mods()
    local args: { string } = { "ydotool", "key" }
    for _, c in ipairs(ALL_MOD_CODES) do
        args[#args + 1] = tostring(c) .. ":0"
    end
    -- CLI: ydotool - inject key events until hati exposes virtual keyboard
    process.spawn(args)
end

local function start(): (() -> ())?
    -- 0 = off, 1 = shift, 2 = caps
    local shift_mode_sig = state.signal(0)
    local held_mods_sig = state.signal({} :: { [number]: boolean })
    local last_shift_tap = 0

    local function release_modifiers()
        local had_active = shift_mode_sig:peek() ~= 0 or next(held_mods_sig:peek()) ~= nil
        shift_mode_sig:set(0)
        held_mods_sig:set({})
        if had_active then
            release_all_mods()
        end
    end

    local function toggle_shift(code: number)
        local now = time.now()
        local cur = shift_mode_sig:peek()
        if cur == 0 then
            shift_mode_sig:set(1)
            inject_key(code, true)
            last_shift_tap = now
        elseif cur == 1 then
            if (now - last_shift_tap) < SHIFT_DOUBLE_TAP_MS then
                shift_mode_sig:set(2)
            else
                shift_mode_sig:set(0)
                inject_key(42, false)
                inject_key(54, false)
            end
        else
            shift_mode_sig:set(0)
            inject_key(42, false)
            inject_key(54, false)
        end
    end

    local function handle_key_press(kd: KeyDef)
        if kd.code == nil then
            return
        end
        local code = kd.code
        if code == 42 or code == 54 then
            toggle_shift(code)
            return
        end
        if code == 58 then
            local next_m = if shift_mode_sig:peek() == 2 then 0 else 2
            shift_mode_sig:set(next_m)
            inject_key(42, next_m == 2)
            return
        end
        if kd.mod then
            local mods = table.clone(held_mods_sig:peek())
            local next_on = not (mods[code] == true)
            mods[code] = next_on
            held_mods_sig:set(mods)
            inject_key(code, next_on)
            return
        end
        inject_key(code, true)
    end

    local function handle_key_release(kd: KeyDef)
        if kd.code == nil or kd.mod then
            return
        end
        inject_key(kd.code, false)
        if shift_mode_sig:peek() == 1 then
            shift_mode_sig:set(0)
            inject_key(42, false)
            inject_key(54, false)
        end
    end

    local stop_release_watch = shell_state.osk:watch(function(is_open: boolean)
        if not is_open then
            release_modifiers()
        end
    end)

    local ctrl = sheet.controller({
        key = "osk",
        open_signal = shell_state.osk,
        content_delay_ms = 80,
        motion_opts = {
            closed_sx = 0.85,
            shift_max = 14,
        },
        window_options = function(): ui.WindowOptions
            return {
                layer = "overlay",
                anchor = { "bottom" },
                exclusive_zone = 0,
                keyboard = "none",
                width = SHEET_W + 80,
                height = SHEET_H + 64,
                namespace = "hati:osk",
            }
        end,
        on_after_close = release_modifiers,
        render = function(_win: ui.Window, anim: sheet.SheetMotion, _is_open: boolean): ui.Node?
            local colors = theme.colors:get()
            local shift_mode = shift_mode_sig:get()
            local held_mods = held_mods_sig:get()

            if not anim.visible then
                return ui.box({ width = "100%", height = "100%" })
            end

            local alpha = anim.alpha
            local c_alpha = anim.content_alpha
            local function fade(c: theme.RGBA): theme.RGBA
                return ui.with_alpha(c, c_alpha)
            end

            local cur_w = anim.w(SHEET_W, 48)
            local cur_h = anim.h(SHEET_H, 32)
            local shift_px = anim.shift_px

            local key_rows: { ui.Node } = {}
            for r_idx, row in ipairs(ROWS) do
                local row_nodes: { ui.Node } = {}
                for k_idx, kd in ipairs(row) do
                    local kkey = "osk_k_" .. tostring(r_idx) .. "_" .. tostring(k_idx)
                    local inter = ui.interaction(kkey)
                    local is_shift_key = (kd.code == 42 or kd.code == 54)
                    local is_caps_key = (kd.code == 58)
                    local toggled = if is_shift_key
                        then shift_mode > 0
                        elseif is_caps_key then shift_mode == 2
                        elseif kd.mod and kd.code ~= nil then held_mods[kd.code] == true
                        else false

                    local kbg = if toggled
                        then colors.primary
                        elseif inter.pressed then colors.layer1_active
                        elseif inter.hovered then colors.layer1_hover
                        else colors.layer1
                    local kfg = if toggled then colors.on_primary else colors.on_layer1

                    local kh = if kd.shape == "fn" then 32 else BASE_H
                    local fill = (kd.shape == "space" or kd.shape == "expand")
                    local kw: number? = if fill
                        then nil
                        else math.floor(BASE_W * (WIDTH_MULT[kd.shape] or 1.0) + 0.5)

                    local display_text = if shift_mode == 2
                        then (kd.caps or kd.shift or kd.label)
                        elseif shift_mode == 1 then (kd.shift or kd.label)
                        else kd.label

                    local content: ui.Node = if kd.icon ~= nil
                        then icons.node(kd.icon, {
                            size = 20,
                            color = fade(kfg),
                        })
                        else ui.text(display_text, {
                            font = if kd.shape == "fn" then fonts.medium else fonts.main,
                            font_size = if kd.shape == "fn" then 13 elseif #display_text > 1 then 14 else 16,
                            color = fade(kfg),
                        })

                    row_nodes[#row_nodes + 1] = ui.box({
                        key = kkey,
                        flex = if fill then 1 else nil,
                        width = kw,
                        height = kh,
                        radius = theme.rounding.small,
                        background = fade(kbg),
                        justify = "center",
                        align = "center",
                        cursor = "pointer",
                        on_press = function()
                            handle_key_press(kd)
                        end,
                        on_release = function()
                            handle_key_release(kd)
                        end,
                    }, { content })
                end
                key_rows[#key_rows + 1] = ui.row({
                    width = KEYS_W,
                    gap = KEY_GAP,
                    align = "center",
                }, row_nodes)
            end

            local inner_content: ui.Node? = nil
            if c_alpha > 0.01 then
                inner_content = ui.column({
                    width = KEYS_W,
                    height = KEYS_H,
                    gap = KEY_GAP,
                    margin_top = shift_px,
                }, key_rows)
            end

            local card = ui.box({
                key = "osk_sheet_card",
                width = cur_w,
                height = cur_h,
                padding = 10,
                radius = theme.rounding.window,
                background = ui.with_alpha(colors.ui_background, alpha),
                border_width = 1,
                border_color = ui.with_alpha(colors.layer0_border, alpha * 0.35),
                clip = true,
                justify = "center",
                align = "center",
                shadow = theme.shadow(4, alpha),
            }, inner_content)

            return ui.column({
                width = "100%",
                height = "100%",
                padding_bottom = 24,
                justify = "end",
                align = "center",
            }, card)
        end,
    })

    return function()
        stop_release_watch()
        ctrl.stop()
        release_modifiers()
    end
end

return {
    name = "osk",
    start = start,
}
