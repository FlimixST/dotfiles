--!strict

local m3e = require("@hati/m3e")
local notifications = require("@hati/notifications")
local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")

local config = require("../../config")
local text = require("../../lib/text")
local wm_helpers = require("../../lib/wm_helpers")
local shell_state = require("../../services/shell_state")
local theme = require("../../theme")
local fonts = require("../../theme/fonts")
local icons = require("../../theme/icons")

local CARD_W = 364
local CARD_GAP = 10
local ELEV_LEFT = 22
local ELEV_RIGHT = 10
local ELEV_TOP = 6
local ELEV_BOTTOM = 24
local MAX_VISIBLE = 4
local DEFAULT_TIMEOUT_MS = 5000
local CRITICAL_TIMEOUT_MS = 10000
local RESUME_TIMEOUT_MS = 2000
local TOAST_SPRING: ui.SpringSpec = { damping = 0.82, stiffness = 520 }

type ToastEntry = {
    id: number,
    item: notifications.Notification,
    entered: boolean,
    open: boolean,
    hovered: boolean,
    enter_timer: number?,
    expire_timer: number?,
    remove_timer: number?,
}

local function estimate_toast_height(item: notifications.Notification): number
    local h = 64
    if item.summary ~= "" then
        h += 22
    end
    if item.body ~= nil and item.body ~= "" then
        local len = math.min(#item.body, 110)
        local lines = math.max(1, math.ceil(len / 42))
        h += 4 + lines * 18
    end
    if #item.actions > 0 then
        h += 36
    end
    return h
end

local function compute_window_height(toasts: { ToastEntry }): number
    local total = ELEV_TOP + ELEV_BOTTOM
    for i, entry in ipairs(toasts) do
        total += estimate_toast_height(entry.item)
        if i > 1 then
            total += CARD_GAP
        end
    end
    return math.clamp(total, 110, 720)
end

local function toast_timeout_ms(item: notifications.Notification): number
    if item.timeout_ms > 0 then
        return math.clamp(item.timeout_ms, 2000, 15000)
    end
    if item.urgency == 2 then
        return CRITICAL_TIMEOUT_MS
    end
    return DEFAULT_TIMEOUT_MS
end

local function find_default_action(item: notifications.Notification): string?
    for _, act in ipairs(item.actions) do
        if act.key == "default" then
            return act.key
        end
    end
    return nil
end

local function start(): (() -> ())?
    local toasts: { ToastEntry } = {}
    local seen_ids: { [number]: boolean } = {}
    local ver_sig = state.signal(0)

    local win: ui.Window? = nil
    local win_output: string? = nil
    local win_h = 0

    for _, existing in ipairs(notifications.list:peek()) do
        seen_ids[existing.id] = true
    end

    local function bump()
        ver_sig:set(ver_sig:peek() + 1)
    end

    local function cancel_timer(tid: number?): number?
        if tid ~= nil then
            time.cancel(tid)
        end
        return nil
    end

    local function destroy_win()
        if win ~= nil then
            local target = win
            win = nil
            win_output = nil
            win_h = 0
            pcall(function()
                target:delete()
            end)
        end
    end

    local function find_toast_index(id: number): number?
        for i, entry in ipairs(toasts) do
            if entry.id == id then
                return i
            end
        end
        return nil
    end

    local function remove_toast_now(id: number)
        local idx = find_toast_index(id)
        if idx == nil then
            return
        end
        local entry = toasts[idx]
        entry.enter_timer = cancel_timer(entry.enter_timer)
        entry.expire_timer = cancel_timer(entry.expire_timer)
        entry.remove_timer = cancel_timer(entry.remove_timer)
        table.remove(toasts, idx)
        if #toasts == 0 then
            destroy_win()
        else
            bump()
        end
    end

    local function close_toast(id: number)
        local idx = find_toast_index(id)
        if idx == nil then
            return
        end
        local entry = toasts[idx]
        entry.enter_timer = cancel_timer(entry.enter_timer)
        entry.expire_timer = cancel_timer(entry.expire_timer)
        if not entry.open then
            return
        end
        entry.open = false
        entry.remove_timer = cancel_timer(entry.remove_timer)
        entry.remove_timer = time.after(240, function()
            entry.remove_timer = nil
            remove_toast_now(id)
        end)
        bump()
    end

    local function close_all_toasts()
        for _, entry in ipairs(toasts) do
            close_toast(entry.id)
        end
    end

    local function arm_expire_timer(entry: ToastEntry, delay_ms: number)
        entry.expire_timer = cancel_timer(entry.expire_timer)
        if entry.hovered or not entry.open then
            return
        end
        local id = entry.id
        entry.expire_timer = time.after(delay_ms, function()
            entry.expire_timer = nil
            close_toast(id)
        end)
    end

    local function render_toast(entry: ToastEntry, colors: theme.Palette): ui.Node
        local item = entry.item
        local is_critical = item.urgency == 2
        local target_p = if entry.open and entry.entered then 1 else 0
        local progress = ui.spring("notif_toast_" .. tostring(item.id), target_p, TOAST_SPRING)
        local alpha = math.clamp(progress, 0, 1)
        local shift_x = math.floor((1 - progress) * 44 + 0.5)

        local resolved = if item.icon ~= nil and item.icon ~= "" then icons.resolve(item.icon) else nil
        local icon_node: ui.Node
        if resolved ~= nil then
            icon_node = ui.icon(resolved, {
                size = 20,
                color = { 255, 255, 255, 255 },
            })
        else
            icon_node = icons.node("notifications", {
                size = 18,
                color = if is_critical then colors.on_error_container else colors.on_secondary_container,
            })
        end

        -- TODO(hati): remove once Notification.timestamp uses Unix seconds (os.time()) instead of monotonic ms.
        local ts_sec: number
        if item.timestamp >= 1e9 and item.timestamp < 1e11 then
            ts_sec = item.timestamp
        elseif item.timestamp > 0 then
            local age_s = math.max(0, math.floor((time.now() - item.timestamp) / 1000))
            ts_sec = os.time() - age_s
        else
            ts_sec = os.time()
        end
        local time_str = os.date(config.time.format, ts_sec) :: string
        local app_label = if item.app_name ~= "" then item.app_name else "App"

        local rows: { ui.Node } = {
            ui.row({
                width = "100%",
                align = "center",
                gap = 10,
            }, {
                ui.box({
                    width = 34,
                    height = 34,
                    radius = 17,
                    background = if is_critical then colors.error_container else colors.secondary_container,
                    justify = "center",
                    align = "center",
                }, icon_node),
                ui.text(text.truncate_utf8(app_label, 22), {
                    flex = 1,
                    font = fonts.medium,
                    font_size = 13,
                    color = colors.on_surface_variant,
                }),
                ui.text(time_str, {
                    font = fonts.numbers,
                    font_size = 12,
                    color = colors.subtext,
                }),
                m3e.icon_button({
                    key = "toast_close_" .. tostring(item.id),
                    glyph = icons.glyph("close"),
                    font = icons.font(),
                    size = 26,
                    icon_size = 18,
                    variant = "standard",
                    on_click = function()
                        close_toast(item.id)
                        notifications.dismiss(item.id)
                    end,
                }),
            }),
        }

        if item.summary ~= "" then
            rows[#rows + 1] = ui.text(text.truncate_utf8(item.summary, 42), {
                font = fonts.bold,
                font_size = 14,
                color = colors.on_surface,
            })
        end
        if item.body ~= nil and item.body ~= "" then
            rows[#rows + 1] = ui.text(text.truncate_utf8(item.body, 110), {
                font = fonts.main,
                font_size = 13,
                color = colors.on_surface_variant,
            })
        end

        local visible_actions: { notifications.NotificationAction } = {}
        for _, act in ipairs(item.actions) do
            if act.key ~= "default" then
                visible_actions[#visible_actions + 1] = act
                if #visible_actions >= 3 then
                    break
                end
            end
        end

        if #visible_actions > 0 then
            local act_btns: { ui.Node } = {}
            for i, act in ipairs(visible_actions) do
                local label = if act.label ~= "" then act.label else act.key
                act_btns[#act_btns + 1] = m3e.button({
                    key = "toast_act_" .. tostring(item.id) .. "_" .. tostring(i),
                    label = text.truncate_utf8(label, 16),
                    variant = "tonal",
                    size = "xs",
                    flex = 1,
                    font = fonts.medium,
                    on_click = function()
                        notifications.invoke(item.id, act.key)
                        close_toast(item.id)
                    end,
                })
            end
            rows[#rows + 1] = ui.row({ width = "100%", gap = 6, margin_top = 4 }, act_btns)
        end

        local card_key = "toast_card_" .. tostring(item.id)
        local inter = ui.interaction(card_key)
        local card_bg = if inter.hovered then colors.layer1_hover else colors.layer0
        local border_col = if is_critical
            then ui.with_alpha(colors.error, 0.55)
            else ui.with_alpha(colors.outline_variant, 0.35)

        return ui.box({
            width = CARD_W,
            margin_left = shift_x,
            opacity = alpha,
        }, {
            ui.column({
                key = card_key,
                width = CARD_W,
                padding = 14,
                gap = 5,
                radius = 22,
                background = card_bg,
                border_width = 1,
                border_color = border_col,
                shadow = theme.shadow(3, alpha),
                clip = true,
                cursor = "pointer",
                on_hover = function(is_over: boolean)
                    entry.hovered = is_over
                    if is_over then
                        entry.expire_timer = cancel_timer(entry.expire_timer)
                    else
                        arm_expire_timer(entry, RESUME_TIMEOUT_MS)
                    end
                end,
                on_click = function()
                    local def = find_default_action(item)
                    if def ~= nil then
                        notifications.invoke(item.id, def)
                    end
                    close_toast(item.id)
                end,
                on_right_click = function()
                    close_toast(item.id)
                    notifications.dismiss(item.id)
                end,
            }, rows),
        })
    end

    local function ensure_win()
        if #toasts == 0 then
            destroy_win()
            return
        end

        local total_w = CARD_W + ELEV_LEFT + ELEV_RIGHT
        local total_h = compute_window_height(toasts)
        local out = wm_helpers.focused_output()

        if win ~= nil and win_output == out then
            if total_h ~= win_h then
                win_h = total_h
                win:configure({
                    width = total_w,
                    height = total_h,
                })
            end
            return
        end

        destroy_win()
        win_output = out
        win_h = total_h

        win = ui.window({
            layer = "overlay",
            output = out,
            anchor = { "top", "right" },
            margin = { top = 4, right = 0 },
            width = total_w,
            height = total_h,
            exclusive_zone = 0,
            keyboard = "none",
            namespace = "hati:notifications",
        }, function(): ui.Node
            local _v = ver_sig:get()
            local colors = theme.colors:get()
            local nodes: { ui.Node } = {}
            for _, entry in ipairs(toasts) do
                nodes[#nodes + 1] = render_toast(entry, colors)
            end

            return ui.column({
                width = "100%",
                height = "100%",
                padding_left = ELEV_LEFT,
                padding_right = ELEV_RIGHT,
                padding_top = ELEV_TOP,
                padding_bottom = ELEV_BOTTOM,
                gap = CARD_GAP,
                align = "start",
                justify = "start",
            }, nodes)
        end)
    end

    local function push_toast(item: notifications.Notification)
        local existing_idx = find_toast_index(item.id)
        if existing_idx ~= nil then
            local entry = toasts[existing_idx]
            entry.item = item
            entry.open = true
            entry.remove_timer = cancel_timer(entry.remove_timer)
            arm_expire_timer(entry, toast_timeout_ms(item))
            ensure_win()
            bump()
            return
        end

        local entry: ToastEntry = {
            id = item.id,
            item = item,
            entered = false,
            open = true,
            hovered = false,
            enter_timer = nil,
            expire_timer = nil,
            remove_timer = nil,
        }
        table.insert(toasts, 1, entry)
        -- TODO(hati): remove 16ms launch timer once ui.spring supports an initial value.
        entry.enter_timer = time.after(16, function()
            entry.enter_timer = nil
            if entry.open then
                entry.entered = true
                bump()
            end
        end)
        arm_expire_timer(entry, toast_timeout_ms(item))

        while #toasts > MAX_VISIBLE do
            local oldest = toasts[#toasts]
            oldest.enter_timer = cancel_timer(oldest.enter_timer)
            oldest.expire_timer = cancel_timer(oldest.expire_timer)
            oldest.remove_timer = cancel_timer(oldest.remove_timer)
            table.remove(toasts, #toasts)
        end

        ensure_win()
        bump()
    end

    local stop_list_watch = state.effect(function()
        local list = notifications.list:get()
        local dnd = notifications.dnd:peek()
        local sidebar_open = shell_state.sidebar_right:peek()
        local alive: { [number]: notifications.Notification } = {}

        for _, item in ipairs(list) do
            alive[item.id] = item
            if not seen_ids[item.id] then
                seen_ids[item.id] = true
                local allow = (not sidebar_open) and ((not dnd) or item.urgency == 2)
                if allow then
                    push_toast(item)
                end
            else
                local idx = find_toast_index(item.id)
                if idx ~= nil then
                    toasts[idx].item = item
                    bump()
                end
            end
        end

        for i = #toasts, 1, -1 do
            local entry = toasts[i]
            if alive[entry.id] == nil and entry.open then
                close_toast(entry.id)
            end
        end

        if #toasts > 0 then
            ensure_win()
        end
        return nil
    end)

    local stop_sidebar_watch = state.effect(function()
        if shell_state.sidebar_right:get() and #toasts > 0 then
            close_all_toasts()
        end
        return nil
    end)

    return function()
        stop_list_watch()
        stop_sidebar_watch()
        for _, entry in ipairs(toasts) do
            entry.enter_timer = cancel_timer(entry.enter_timer)
            entry.expire_timer = cancel_timer(entry.expire_timer)
            entry.remove_timer = cancel_timer(entry.remove_timer)
        end
        table.clear(toasts)
        destroy_win()
    end
end

return {
    name = "notifications",
    start = start,
}
