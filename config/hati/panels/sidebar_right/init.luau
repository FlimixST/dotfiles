--!strict

local fs = require("@hati/fs")
local m3e = require("@hati/m3e")
local notifications = require("@hati/notifications")
local state = require("@hati/state")
local sysinfo = require("@hati/sysinfo")
local time = require("@hati/time")
local ui = require("@hati/ui")

local config = require("../../config")
local store = require("../../lib/store")
local text = require("../../lib/text")
local shell_state = require("../../services/shell_state")
local theme = require("../../theme")
local fonts = require("../../theme/fonts")
local icons = require("../../theme/icons")
local shaped_badge = require("../../ui/shaped_badge")
local sheet = require("../../ui/sheet")

local SHEET_WIDTH = 384
local PROFILE_H = 116

local function read_hostname(): string
    local raw = fs.read("/etc/hostname")
    if raw == nil then
        return "linux"
    end
    local trimmed = raw:gsub("%s+", "")
    return if trimmed ~= "" then trimmed else "linux"
end

local function render_notification_card(
    item: notifications.Notification,
    colors: theme.Palette,
    on_dismiss: (id: number) -> ()
): ui.Node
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
            color = colors.on_secondary_container,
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

    local rows: { ui.Node } = {
        ui.row({
            width = "100%",
            align = "center",
            gap = 10,
        }, {
            ui.box({
                width = 32,
                height = 32,
                radius = 16,
                background = colors.secondary_container,
                justify = "center",
                align = "center",
            }, icon_node),
            ui.text(text.truncate_utf8(if item.app_name ~= "" then item.app_name else "App", 20), {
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
                key = "sr_notif_close_" .. tostring(item.id),
                glyph = icons.glyph("close"),
                font = icons.font(),
                size = 26,
                icon_size = 20,
                variant = "standard",
                on_click = function()
                    on_dismiss(item.id)
                end,
            }),
        }),
    }

    if item.summary ~= "" then
        rows[#rows + 1] = ui.text(text.truncate_utf8(item.summary, 40), {
            font = fonts.bold,
            font_size = 14,
            color = colors.on_surface,
        })
    end
    if item.body ~= nil and item.body ~= "" then
        rows[#rows + 1] = ui.text(text.truncate_utf8(item.body, 88), {
            font = fonts.main,
            font_size = 13,
            color = colors.on_surface_variant,
        })
    end

    if #item.actions > 0 then
        local act_btns: { ui.Node } = {}
        for i = 1, math.min(3, #item.actions) do
            local act = item.actions[i]
            local label = if act.label ~= "" then act.label else act.key
            act_btns[#act_btns + 1] = m3e.button({
                key = "sr_nact_" .. tostring(item.id) .. "_" .. tostring(i),
                label = text.truncate_utf8(label, 16),
                variant = "tonal",
                size = "xs",
                flex = 1,
                font = fonts.medium,
                on_click = function()
                    notifications.invoke(item.id, act.key)
                end,
            })
        end
        rows[#rows + 1] = ui.row({ width = "100%", gap = 6, margin_top = 4 }, act_btns)
    end

    return ui.column({
        width = "100%",
        padding = 14,
        gap = 5,
        radius = 20,
        background = colors.layer2,
    }, rows)
end

local function estimate_notif_height(item: notifications.Notification): number
    local h = 60
    if item.summary ~= "" then
        h += 22
    end
    if item.body ~= nil and item.body ~= "" then
        local body_len = math.min(#item.body, 88)
        local lines = math.max(1, math.ceil(body_len / 40))
        h += 5 + lines * 18
    end
    if #item.actions > 0 then
        h += 34
    end
    return h
end

local function compute_sheet_height(items: { notifications.Notification }): number
    if #items == 0 then
        return 316
    end
    -- Padding (24) + profile card (116) + gap (10) + items.
    local total = 150
    for i, item in ipairs(items) do
        total += estimate_notif_height(item)
        if i > 1 then
            total += 8
        end
    end
    return math.clamp(total, 240, 580)
end

local function start(): (() -> ())?
    local username = text.truncate_utf8(fs.env("USER") or "user", 18)
    local hostname = text.truncate_utf8(read_hostname(), 18)
    -- TODO(hati): remove hidden_ids once notifications exposes per-item history removal.
    local hidden_ids: { [number]: boolean } = {}
    local hidden_ver = state.signal(0)

    local function dismiss_item(id: number)
        hidden_ids[id] = true
        hidden_ver:set(hidden_ver:peek() + 1)
        notifications.dismiss(id)
    end

    local wall_sig = state.computed(function(): string?
        local wall = store.wallpaper_path:get()
        if wall ~= "" and fs.exists(wall) then
            return wall
        end
        return nil
    end)

    local ctrl = sheet.controller({
        key = "sr",
        open_signal = shell_state.sidebar_right,
        window_options = function(): ui.WindowOptions
            return {
                layer = "overlay",
                anchor = { "top", "right", "bottom", "left" },
                exclusive_zone = 0,
                keyboard = "on_demand",
                namespace = "hati:sidebarRight",
                on_key = function(name: string)
                    if name == "Escape" then
                        shell_state.sidebar_right:set(false)
                    end
                end,
            }
        end,
        render = function(_win: ui.Window, anim: sheet.SheetMotion, _is_open: boolean): ui.Node?
            if not anim.visible then
                return ui.box({ width = "100%", height = "100%" })
            end

            local colors = theme.colors:get()
            local motion = theme.m3e:get().motion
            local rounding = theme.rounding
            local gap = theme.sizes.gaps_out
            local alpha = anim.alpha
            local c_alpha = anim.content_alpha

            local _hv = hidden_ver:get()
            local active_list = notifications.list:get()
            local hist_list = notifications.history:get()
            local items: { notifications.Notification } = {}
            local seen: { [number]: boolean } = {}
            for _, item in ipairs(active_list) do
                if not hidden_ids[item.id] then
                    seen[item.id] = true
                    items[#items + 1] = item
                end
            end
            for _, item in ipairs(hist_list) do
                if not seen[item.id] and not hidden_ids[item.id] then
                    items[#items + 1] = item
                end
            end
            local dnd = notifications.dnd:get()

            local target_h = compute_sheet_height(items)
            local base_h = ui.spring("sr_sheet_h", target_h, motion.fast_spatial)
            local sheet_r = rounding.screen - gap + 5
            local cur_w = anim.w(SHEET_WIDTH, 32)
            local cur_h = anim.h(base_h, 32)
            local sheet_h = math.floor(base_h + 0.5)

            local inner_content: ui.Node? = nil
            if c_alpha > 0.01 then
                local uptime_str = text.format_uptime(sysinfo.uptime:get())
                local wall_path = wall_sig:get()
                local card_w = SHEET_WIDTH - 24

                local pill_bg = ui.with_alpha(colors.layer0, 0.56)
                local pill_border = ui.with_alpha(colors.on_surface, 0.10)
                local status_text = if dnd
                    then "Do not disturb"
                    elseif #items == 0 then "No notifications"
                    elseif #items == 1 then "1 notification"
                    else (tostring(#items) .. " notifications")

                local profile_layers: { ui.Node } = {}
                if wall_path ~= nil then
                    profile_layers[#profile_layers + 1] = ui.image(wall_path, {
                        position = "absolute",
                        left = 0,
                        top = 0,
                        width = card_w,
                        height = PROFILE_H,
                        radius = 22,
                        fit = "cover",
                    })
                    profile_layers[#profile_layers + 1] = ui.box({
                        position = "absolute",
                        left = 0,
                        top = 0,
                        width = card_w,
                        height = PROFILE_H,
                        radius = 22,
                        background = ui.with_alpha(colors.layer0, 0.54),
                    })
                end

                profile_layers[#profile_layers + 1] = ui.column({
                    width = "100%",
                    height = PROFILE_H,
                    padding = 14,
                    justify = "space_between",
                }, {
                    ui.row({
                        width = "100%",
                        align = "center",
                        gap = 12,
                    }, {
                        shaped_badge({
                            shape = "cookie_9",
                            icon = "person",
                            size = 48,
                            icon_size = 24,
                            bg = colors.primary_container,
                            fg = colors.on_primary_container,
                        }),
                        ui.column({ flex = 1, justify = "center", gap = 1 }, {
                            ui.text(username, {
                                font = fonts.bold,
                                font_size = 18,
                                color = colors.on_surface,
                            }),
                            ui.text("@" .. hostname, {
                                font = fonts.medium,
                                font_size = 12,
                                color = colors.on_surface_variant,
                            }),
                        }),
                        ui.row({
                            height = 26,
                            padding_x = 10,
                            gap = 5,
                            radius = 999,
                            background = pill_bg,
                            border_width = 1,
                            border_color = pill_border,
                            align = "center",
                        }, {
                            icons.node("schedule", {
                                size = 14,
                                color = colors.on_surface,
                            }),
                            ui.text(uptime_str, {
                                font = fonts.numbers,
                                font_size = 12,
                                color = colors.on_surface,
                            }),
                        }),
                    }),
                    ui.row({
                        width = "100%",
                        align = "center",
                        justify = "space_between",
                    }, {
                        ui.row({
                            height = 28,
                            padding_x = 11,
                            gap = 6,
                            radius = 999,
                            background = pill_bg,
                            border_width = 1,
                            border_color = pill_border,
                            align = "center",
                        }, {
                            icons.node(if dnd then "notifications_off" else "notifications", {
                                size = 14,
                                color = if dnd then colors.primary else colors.on_surface,
                                filled = dnd,
                            }),
                            ui.text(status_text, {
                                font = fonts.medium,
                                font_size = 12,
                                color = colors.on_surface,
                            }),
                        }),
                        ui.row({ gap = 6, align = "center" }, {
                            m3e.icon_button({
                                key = "sr_dnd_btn",
                                glyph = icons.glyph("notifications_off"),
                                font = icons.font(dnd),
                                size = 32,
                                icon_size = 20,
                                variant = if dnd then "filled" else "tonal",
                                selected = dnd,
                                on_click = function()
                                    notifications.set_dnd(not dnd)
                                end,
                            }),
                            m3e.icon_button({
                                key = "sr_clear_btn",
                                glyph = icons.glyph("delete"),
                                font = icons.font(),
                                size = 32,
                                icon_size = 20,
                                variant = "tonal",
                                disabled = #items == 0,
                                on_click = function()
                                    table.clear(hidden_ids)
                                    hidden_ver:set(hidden_ver:peek() + 1)
                                    notifications.dismiss_all()
                                    notifications.clear_history()
                                end,
                            }),
                        }),
                    }),
                })

                local profile_card = ui.stack({
                    width = "100%",
                    height = PROFILE_H,
                    radius = 22,
                    background = colors.primary_container,
                    border_width = 1,
                    border_color = ui.with_alpha(colors.on_surface, 0.08),
                    clip = true,
                }, profile_layers)

                local list_h = math.max(120, sheet_h - 24 - PROFILE_H - 10)
                local list_area: ui.Node
                if #items == 0 then
                    list_area = ui.column({
                        width = "100%",
                        height = list_h,
                        radius = 20,
                        background = colors.layer1,
                        justify = "center",
                        align = "center",
                        gap = 8,
                    }, {
                        shaped_badge({
                            shape = "ghostish",
                            icon = "notifications",
                            size = 64,
                            icon_size = 28,
                            bg = colors.secondary_container,
                            fg = colors.on_secondary_container,
                        }),
                        ui.text("All caught up", {
                            font = fonts.medium,
                            font_size = 14,
                            color = colors.on_surface,
                        }),
                    })
                else
                    local cards: { ui.Node } = {}
                    for _, item in ipairs(items) do
                        cards[#cards + 1] = render_notification_card(item, colors, dismiss_item)
                    end
                    list_area = m3e.scroll({
                        key = "sr_notif_scroll",
                        width = "100%",
                        height = list_h,
                        gap = 8,
                    }, cards)
                end

                inner_content = ui.column({
                    width = card_w,
                    height = sheet_h - 24,
                    gap = 10,
                    opacity = c_alpha,
                    margin_top = -anim.shift_px,
                }, {
                    profile_card,
                    list_area,
                })
            end

            local sheet_card = ui.box({
                key = "sr_sheet_card",
                width = cur_w,
                height = cur_h,
                padding = 12,
                radius = sheet_r,
                background = ui.with_alpha(colors.ui_background, alpha),
                border_width = 1,
                border_color = ui.with_alpha(colors.layer0_border, alpha * 0.25),
                clip = true,
                justify = "center",
                align = "center",
                shadow = theme.shadow(4, alpha),
                cursor = "default",
                on_click = function() end,
            }, inner_content)

            return ui.column({
                key = "sr_backdrop",
                width = "100%",
                height = "100%",
                padding_right = gap,
                padding_top = gap,
                justify = "start",
                align = "end",
                cursor = "default",
                on_click = function()
                    shell_state.sidebar_right:set(false)
                end,
            }, sheet_card)
        end,
    })

    return function()
        ctrl.stop()
    end
end

return {
    name = "sidebar_right",
    start = start,
}
