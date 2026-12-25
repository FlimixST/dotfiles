--!strict

local fs = require("@hati/fs")
local m3e = require("@hati/m3e")
local sheet_motion = require("../../core/sheet_motion")
local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")

local sidebar_right = {}

local function read_hostname(): string
    local raw = fs.read("/etc/hostname")
    if raw == nil then
        return "linux"
    end
    local trimmed = raw:gsub("%s+", "")
    return if trimmed ~= "" then trimmed else "linux"
end

local function truncate_utf8(text: string, max_chars: number): string
    local len = utf8.len(text)
    if len == nil then
        if #text <= max_chars then
            return text
        end
        return text:sub(1, math.max(1, max_chars - 3)) .. "..."
    end
    if len <= max_chars then
        return text
    end
    local cut = utf8.offset(text, math.max(2, max_chars - 2))
    if cut == nil then
        return text
    end
    return text:sub(1, cut - 1) .. "..."
end

local function render_notification_card(
    ctx: any,
    notifs: any,
    item: any,
    colors: any
)
    local resolved = if type(item.icon) == "string" and item.icon ~= ""
        then ctx.icons.resolve(item.icon)
        else nil
    local icon_node: any
    if resolved ~= nil then
        icon_node = ui.icon(resolved, {
            size = 20,
            color = { 255, 255, 255, 255 },
        })
    else
        icon_node = ui.icon(ctx.icon_pack.get("bell", "broken"), {
            size = 18,
            color = colors.on_secondary_container,
        })
    end

    local ts = tonumber(item.timestamp) or os.time()
    local time_str = os.date("%H:%M", ts) :: string

    local rows: { any } = {
        ui.row({
            width = "100%",
            align = "center",
            gap = 8,
        }, {
            ui.box({
                width = 30,
                height = 30,
                radius = 15,
                background = colors.secondary_container,
                justify = "center",
                align = "center",
            }, icon_node),
            ui.text(truncate_utf8(item.app_name or "App", 22), {
                flex = 1,
                font = ctx.fonts.medium,
                font_size = 13,
                color = colors.on_surface_variant,
            }),
            ui.text(time_str, {
                font = ctx.fonts.numbers,
                font_size = 12,
                color = colors.subtext,
            }),
            m3e.icon_button({
                key = "sr_notif_close_" .. tostring(item.id),
                icon = ctx.icon_pack.get("close-circle", "broken"),
                size = 26,
                icon_size = 16,
                variant = "standard",
                on_click = function()
                    notifs.dismiss(item.id)
                end,
            }),
        }),
    }

    if type(item.summary) == "string" and item.summary ~= "" then
        rows[#rows + 1] = ui.text(truncate_utf8(item.summary, 42), {
            font = ctx.fonts.bold,
            font_size = 14,
            color = colors.on_surface,
        })
    end
    if type(item.body) == "string" and item.body ~= "" then
        rows[#rows + 1] = ui.text(truncate_utf8(item.body, 88), {
            font = ctx.fonts.main,
            font_size = 13,
            color = colors.on_surface_variant,
        })
    end

    if type(item.actions) == "table" and #item.actions > 0 then
        local act_btns: { any } = {}
        for i = 1, math.min(3, #item.actions) do
            local act = item.actions[i]
            act_btns[#act_btns + 1] = m3e.button({
                key = "sr_nact_" .. tostring(item.id) .. "_" .. tostring(i),
                label = truncate_utf8(act.label or act.key, 16),
                variant = "tonal",
                size = "xs",
                flex = 1,
                font = ctx.fonts.medium,
                on_click = function()
                    notifs.invoke(item.id, act.key)
                end,
            })
        end
        rows[#rows + 1] = ui.row({ width = "100%", gap = 6, margin_top = 4 }, act_btns)
    end

    return m3e.card({
        variant = "filled",
        width = "100%",
        padding = 10,
        gap = 4,
    }, rows)
end

function sidebar_right.create(ctx: any)
    local username = fs.env("USER") or "user"
    local hostname = read_hostname()

    return {
        name = "sidebar_right",
        enabled = function()
            return true
        end,
        start = function(shell: any)
            local notifs = shell.services.notifications()
            local win: any = nil
            local open_sig = state.signal(false)
            local content_sig = state.signal(false)
            local launch_timer: number? = nil
            local content_timer: number? = nil
            local destroy_timer: number? = nil

            local function cancel_t(id: number?): nil
                if id ~= nil then
                    time.cancel(id)
                end
                return nil
            end

            local function destroy_win()
                launch_timer = cancel_t(launch_timer)
                content_timer = cancel_t(content_timer)
                destroy_timer = cancel_t(destroy_timer)
                if win ~= nil then
                    pcall(function()
                        win:delete()
                    end)
                    win = nil
                end
            end

            local function start_open_sequence()
                destroy_timer = cancel_t(destroy_timer)
                open_sig:set(true)
                content_timer = cancel_t(content_timer)
                content_timer = time.after(80, function()
                    content_timer = nil
                    if open_sig:get() then
                        content_sig:set(true)
                    end
                end)
            end

            local function open_win()
                destroy_timer = cancel_t(destroy_timer)
                if win ~= nil then
                    start_open_sequence()
                    return
                end

                open_sig:set(false)
                content_sig:set(false)

                win = ui.window({
                    layer = "overlay",
                    anchor = { "top", "right", "bottom", "left" },
                    exclusive_zone = 0,
                    keyboard = "on_demand",
                    namespace = "hati:sidebarRight",
                }, function()
                    local is_open = open_sig:get()
                    local show_content = content_sig:get()
                    local cfg = shell.config.options:get()
                    local colors = shell.appearance.colors:get()
                    local rounding = shell.appearance.rounding
                    local sizes = shell.appearance.sizes:get()
                    local gap = sizes.gaps_out or 5

                    local anim = sheet_motion("sr", is_open, show_content)
                    if not anim.visible then
                        return ui.box({ width = "100%", height = "100%" })
                    end
                    local alpha = anim.alpha
                    local c_alpha = anim.content_alpha
                    local shift_px = anim.shift_px

                    local active_list = notifs.list:get() or {}
                    local hist_list = notifs.history:get() or {}
                    local items = if #active_list > 0 then active_list else hist_list
                    local dnd = notifs.dnd:get() == true

                    local target_h = if #items == 0 then 320 else 560
                    local base_h = ui.spring("sr_sheet_h", target_h, shell.appearance.motion.fast_spatial)
                    local sheet_r = rounding.screen - gap + 5
                    local sheet_w = 400
                    local cur_w = anim.w(sheet_w, 32)
                    local cur_h = anim.h(base_h, 32)

                    local display_name = if type(cfg.profile.display_name) == "string" and cfg.profile.display_name ~= ""
                        then cfg.profile.display_name
                        else username
                    local uptime = shell.clock.uptime:get()
                    local wall_path = cfg.background.wallpaper_path or ""
                    local avatar_path = cfg.profile.avatar_path or ""

                    local avatar_node: any
                    if avatar_path ~= "" and fs.exists(avatar_path) then
                        avatar_node = ui.image(avatar_path, {
                            width = 48,
                            height = 48,
                            radius = 999,
                            fit = "cover",
                        })
                    else
                        avatar_node = ui.box({
                            width = 48,
                            height = 48,
                            radius = 999,
                            background = colors.primary_container,
                            justify = "center",
                            align = "center",
                        }, {
                            ui.icon(shell.icon_pack.get("user-rounded", "broken"), {
                                size = 24,
                                color = colors.on_primary_container,
                            }),
                        })
                    end

                    local header_layers: { any } = {}
                    if wall_path ~= "" and fs.exists(wall_path) then
                        header_layers[#header_layers + 1] = ui.image(wall_path, {
                            position = "absolute",
                            left = 0,
                            top = 0,
                            width = sheet_w - 20,
                            height = 92,
                            radius = rounding.normal,
                            fit = "cover",
                            opacity = 0.45,
                        })
                        header_layers[#header_layers + 1] = ui.box({
                            position = "absolute",
                            left = 0,
                            top = 0,
                            width = sheet_w - 20,
                            height = 92,
                            radius = rounding.normal,
                            background = ui.with_alpha(colors.layer0_base, 0.65),
                        })
                    end

                    header_layers[#header_layers + 1] = ui.row({
                        width = "100%",
                        height = 92,
                        padding = 12,
                        align = "center",
                        gap = 12,
                    }, {
                        avatar_node,
                        ui.column({ flex = 1, justify = "center", gap = 3 }, {
                            ui.text(truncate_utf8(display_name .. "@" .. hostname, 22), {
                                font = shell.fonts.bold,
                                font_size = 16,
                                color = colors.on_layer0,
                            }),
                            ui.text(shell.tr("Up") .. " - " .. uptime, {
                                font = shell.fonts.main,
                                font_size = 12,
                                color = colors.subtext,
                            }),
                        }),
                    })

                    local header_card = ui.stack({
                        width = "100%",
                        height = 92,
                        radius = rounding.normal,
                        background = colors.layer1,
                        clip = true,
                    }, header_layers)

                    local sheet_h = math.floor(base_h + 0.5)
                    local list_h = math.max(120, sheet_h - 20 - 92 - 10 - 12 - 36 - 6)
                    local list_area: any
                    if #items == 0 then
                        local ghost_svg = m3e.shapes.svg("ghostish")
                        list_area = ui.column({
                            width = "100%",
                            height = list_h,
                            justify = "center",
                            align = "center",
                            gap = 10,
                        }, {
                            ui.stack({
                                width = 76,
                                height = 76,
                                justify = "center",
                                align = "center",
                            }, {
                                ui.icon(ghost_svg, {
                                    position = "absolute",
                                    left = 0,
                                    top = 0,
                                    size = 76,
                                    color = colors.secondary_container,
                                }),
                                ui.icon(shell.icon_pack.get("bell", "broken"), {
                                    size = 32,
                                    color = colors.on_secondary_container,
                                }),
                            }),
                            ui.text(shell.tr("Nothing"), {
                                font = shell.fonts.medium,
                                font_size = 14,
                                color = colors.on_surface_variant,
                            }),
                        })
                    else
                        local cards: { any } = {}
                        for _, item in ipairs(items) do
                            cards[#cards + 1] = render_notification_card(shell, notifs, item, colors)
                        end
                        list_area = m3e.scroll({
                            key = "sr_notif_scroll",
                            width = "100%",
                            height = list_h,
                            gap = 6,
                        }, cards)
                    end

                    local status_row = ui.row({
                        width = "100%",
                        height = 36,
                        gap = 6,
                        align = "center",
                    }, {
                        m3e.icon_button({
                            key = "sr_dnd_btn",
                            icon = shell.icon_pack.get("bell-off", "broken"),
                            size = 36,
                            icon_size = 17,
                            variant = if dnd then "filled" else "tonal",
                            selected = dnd,
                            on_click = function()
                                notifs.set_dnd(not dnd)
                            end,
                        }),
                        m3e.card({
                            variant = "filled",
                            flex_grow = 1,
                            height = 36,
                            padding = 0,
                            radius = 18,
                            background = colors.layer2,
                            justify = "center",
                            align = "center",
                        }, {
                            ui.text(tostring(#items) .. " " .. shell.tr("notifications"), {
                                font = shell.fonts.main,
                                font_size = 14,
                                color = colors.on_layer1,
                            }),
                        }),
                        m3e.icon_button({
                            key = "sr_clear_btn",
                            icon = shell.icon_pack.get("trash-bin-trash", "broken"),
                            size = 36,
                            icon_size = 17,
                            variant = "tonal",
                            on_click = function()
                                notifs.dismiss_all()
                                notifs.clear_history()
                            end,
                        }),
                    })

                    local notif_panel = m3e.card({
                        variant = "filled",
                        width = "100%",
                        flex_grow = 1,
                        padding = 6,
                        gap = 6,
                        radius = rounding.normal,
                        background = colors.layer1,
                    }, {
                        list_area,
                        status_row,
                    })

                    local inner_content: any = nil
                    if c_alpha > 0.01 then
                        inner_content = ui.column({
                            width = sheet_w - 20,
                            height = sheet_h - 20,
                            gap = 10,
                            opacity = c_alpha,
                            margin_top = -shift_px,
                        }, {
                            header_card,
                            notif_panel,
                        })
                    end

                    local sheet = ui.box({
                        key = "sr_sheet_card",
                        width = cur_w,
                        height = cur_h,
                        padding = 10,
                        radius = sheet_r,
                        background = shell.color_utils.apply_alpha(colors.ui_background, alpha),
                        border_width = 1,
                        border_color = shell.color_utils.apply_alpha(colors.layer0_border, alpha * 0.25),
                        clip = true,
                        justify = "center",
                        align = "center",
                        shadow = {
                            blur = 18,
                            offset_y = 6,
                            color = { 0, 0, 0, math.floor(110 * alpha) },
                        },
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
                            shell.states.sidebar_right_open:set(false)
                        end,
                    }, sheet)
                end)

                win:on("key", function(name: string)
                    if name == "Escape" then
                        shell.states.sidebar_right_open:set(false)
                    end
                end)

                launch_timer = cancel_t(launch_timer)
                launch_timer = time.after(16, function()
                    launch_timer = nil
                    if shell.states.sidebar_right_open:get() then
                        start_open_sequence()
                    end
                end)
            end

            local stop_effect = state.effect(function()
                local want = shell.states.sidebar_right_open:get()
                if want then
                    open_win()
                else
                    launch_timer = cancel_t(launch_timer)
                    content_timer = cancel_t(content_timer)
                    content_sig:set(false)
                    open_sig:set(false)
                    destroy_timer = cancel_t(destroy_timer)
                    destroy_timer = time.after(260, function()
                        destroy_timer = nil
                        if not shell.states.sidebar_right_open:get() then
                            destroy_win()
                        end
                    end)
                end
                return nil
            end)

            return function()
                stop_effect()
                destroy_win()
            end
        end,
    }
end

return sidebar_right
