--!strict

local state = require("@hati/state")
local time = require("@hati/time")
local tray = require("@hati/tray")
local ui = require("@hati/ui")

local text = require("../../lib/text")
local theme = require("../../theme")
local fonts = require("../../theme/fonts")
local icons = require("../../theme/icons")
local sheet = require("../../ui/sheet")

export type TrayMenuAnchor = {
    x: number,
    y: number,
    w: number,
    h: number,
}

export type TrayMenuController = {
    open: (parent_win: ui.Window, item: tray.TrayItem, entries: { tray.TrayMenuItem }, anchor: TrayMenuAnchor, icon_src: string?) -> (),
    close: () -> (),
    is_open_for: (item: tray.TrayItem) -> boolean,
    destroy: () -> (),
}

local CARD_W = 248
local ELEV_X = 24
local ELEV_TOP = 4
local ELEV_BOTTOM = 28
local CARD_PAD = 10
local ROW_H = 38
local ROW_GAP = 2
local HEADER_H = 42
local SEP_H = 12
local CARD_H_MAX = 480

local tray_menu = {}

local function filter_entries(raw: { tray.TrayMenuItem }): { tray.TrayMenuItem }
    local out: { tray.TrayMenuItem } = {}
    local last_sep = true
    for _, entry in ipairs(raw) do
        if entry.visible ~= false then
            if entry.kind == "separator" then
                if not last_sep then
                    out[#out + 1] = entry
                    last_sep = true
                end
            elseif entry.label ~= "" or #entry.children > 0 then
                out[#out + 1] = entry
                last_sep = false
            end
        end
    end
    while #out > 0 and out[#out].kind == "separator" do
        out[#out] = nil
    end
    return out
end

local function measure_card_height(entries: { tray.TrayMenuItem }, has_header: boolean): number
    local count = 0
    local h = CARD_PAD * 2 + 2
    if has_header then
        h += HEADER_H + 6
        count += 1
    end
    for _, entry in ipairs(entries) do
        if entry.kind == "separator" then
            h += SEP_H
        else
            h += ROW_H
        end
        count += 1
    end
    if count > 1 then
        h += (count - 1) * ROW_GAP
    end
    return math.clamp(h, ROW_H + CARD_PAD * 2 + 2, CARD_H_MAX)
end

function tray_menu.create(): TrayMenuController
    local is_open = state.signal(false)
    local visible_sig = state.signal(false)
    local active_item: tray.TrayItem? = nil
    local active_icon: string? = nil
    local root_entries: { tray.TrayMenuItem } = {}
    local nav_stack: { { title: string, entries: { tray.TrayMenuItem } } } = {}
    local ver_sig = state.signal(0)

    local popup_win: ui.Window? = nil
    local popup_parent: ui.Window? = nil
    local last_anchor: TrayMenuAnchor = { x = 0, y = 0, w = 24, h = 24 }
    local launch_timer: number? = nil
    local close_timer: number? = nil
    local closing = false

    local function cancel_timer(tid: number?): number?
        if tid ~= nil then
            time.cancel(tid)
        end
        return nil
    end

    local function bump()
        ver_sig:set(ver_sig:get() + 1)
    end

    local function hide_now()
        launch_timer = cancel_timer(launch_timer)
        close_timer = cancel_timer(close_timer)
        closing = false
        is_open:set(false)
        visible_sig:set(false)
        active_item = nil
        active_icon = nil
        root_entries = {}
        nav_stack = {}
        if popup_win ~= nil then
            local target = popup_win
            pcall(function()
                target:hide()
            end)
        end
    end

    local function close()
        launch_timer = cancel_timer(launch_timer)
        if not visible_sig:peek() then
            return
        end
        if closing then
            return
        end
        closing = true
        is_open:set(false)
        close_timer = cancel_timer(close_timer)
        close_timer = time.after(260, hide_now)
    end

    local function destroy_popup()
        hide_now()
        if popup_win ~= nil then
            local target = popup_win
            pcall(function()
                target:delete()
            end)
            popup_win = nil
            popup_parent = nil
        end
    end

    local function current_view(): (string?, { tray.TrayMenuItem })
        local depth = #nav_stack
        if depth > 0 then
            local top = nav_stack[depth]
            return top.title, top.entries
        end
        return nil, root_entries
    end

    local function has_header(back_title: string?): boolean
        if back_title ~= nil then
            return true
        end
        return active_item ~= nil and (active_item.title ~= "" or active_item.id ~= "")
    end

    local function resize_and_show()
        if popup_win == nil then
            return
        end
        local back_title, entries = current_view()
        local card_h = measure_card_height(entries, has_header(back_title))
        local total_w = CARD_W + ELEV_X * 2
        local total_h = card_h + ELEV_TOP + ELEV_BOTTOM
        popup_win:configure({
            width = total_w,
            height = total_h,
        })
        popup_win:show(last_anchor.x, last_anchor.y, last_anchor.w, last_anchor.h)
        popup_win:redraw()
    end

    local function render_separator(colors: theme.Palette): ui.Node
        return ui.box({
            width = "100%",
            height = SEP_H,
            justify = "center",
            padding_x = 12,
        }, ui.box({
            width = "100%",
            height = 1,
            background = ui.with_alpha(colors.outline_variant, 0.45),
        }))
    end

    local function render_header(title: string, colors: theme.Palette): ui.Node
        local icon_child: ui.Node = if active_icon ~= nil
            then ui.icon(active_icon, { size = 16 })
            else icons.node("apps", { size = 15, color = colors.on_secondary_container })

        return ui.row({
            width = "100%",
            height = HEADER_H,
            padding_x = 10,
            margin_bottom = 6,
            gap = 10,
            radius = 14,
            background = colors.layer2,
            align = "center",
        }, {
            ui.box({
                width = 28,
                height = 28,
                radius = 14,
                background = colors.secondary_container,
                justify = "center",
                align = "center",
            }, icon_child),
            ui.box({
                flex = 1,
                clip = true,
                justify = "center",
            }, ui.text(text.truncate_utf8(title, 22), {
                font = fonts.bold,
                font_size = 13,
                color = colors.on_surface,
            })),
        })
    end

    local function render_back_header(title: string, colors: theme.Palette, on_back: () -> ()): ui.Node
        local inter = ui.interaction("tray_menu_back")
        local bg = if inter.pressed
            then colors.secondary_container_active
            elseif inter.hovered then colors.secondary_container_hover
            else colors.secondary_container

        return ui.row({
            key = "tray_menu_back",
            width = "100%",
            height = HEADER_H,
            padding_x = 10,
            margin_bottom = 6,
            gap = 8,
            radius = 14,
            background = bg,
            align = "center",
            cursor = "pointer",
            on_click = on_back,
        }, {
            icons.node("chevron_left", { size = 18, color = colors.on_secondary_container }),
            ui.box({
                flex = 1,
                clip = true,
                justify = "center",
            }, ui.text(text.truncate_utf8(title, 22), {
                font = fonts.bold,
                font_size = 13,
                color = colors.on_secondary_container,
            })),
        })
    end

    local function render_row(
        key: string,
        label: string,
        enabled: boolean,
        checked: boolean,
        left_icon: ui.Node?,
        right_icon: ui.Node?,
        colors: theme.Palette,
        on_click: (() -> ())?
    ): ui.Node
        local inter = ui.interaction(key)
        local bg: ui.Color? = if not enabled
            then nil
            elseif inter.pressed then colors.secondary_container
            elseif inter.hovered then colors.layer2_hover
            elseif checked then ui.with_alpha(colors.primary_container, 0.35)
            else nil
        local fg = if not enabled
            then colors.outline
            elseif checked then colors.primary
            else colors.on_surface

        local row_children: { ui.Node } = {}
        if left_icon ~= nil then
            row_children[#row_children + 1] = left_icon
        end
        row_children[#row_children + 1] = ui.box({
            flex = 1,
            clip = true,
            justify = "center",
        }, ui.text(label, {
            font = if checked then fonts.medium else fonts.main,
            font_size = 13,
            color = fg,
        }))
        if right_icon ~= nil then
            row_children[#row_children + 1] = right_icon
        end

        return ui.row({
            key = key,
            width = "100%",
            height = ROW_H,
            padding_x = 12,
            gap = 10,
            radius = 12,
            background = bg,
            ripple_color = if enabled and on_click ~= nil then colors.secondary_container else nil,
            align = "center",
            cursor = if enabled and on_click ~= nil then "pointer" else "default",
            on_click = if enabled and on_click ~= nil
                then function()
                    on_click()
                end
                else nil,
        }, row_children)
    end

    local function render_popup(): ui.Node
        local _ = ver_sig:get()
        local item = active_item
        local open_now = is_open:get()
        if not visible_sig:get() or item == nil then
            return ui.box({ width = 0, height = 0 })
        end

        local anim = sheet.motion("tray_menu", open_now, open_now, {
            closed_sx = 0.65,
            closed_sy = 0.45,
            shift_max = 8,
        })
        if not open_now and not anim.visible then
            if closing then
                close_timer = cancel_timer(close_timer)
                -- TODO(hati): remove 1ms defer once window:hide() is safe inside render().
                close_timer = time.after(1, hide_now)
            end
            return ui.box({ width = 0, height = 0 })
        end

        local colors = theme.colors:get()
        local back_title, entries = current_view()
        local target_h = measure_card_height(entries, has_header(back_title))
        local cur_w = anim.w(CARD_W, 48)
        local cur_h = anim.h(target_h, 32)
        local alpha = anim.alpha
        local c_alpha = anim.content_alpha
        local rows: { ui.Node } = {}

        if back_title ~= nil then
            rows[#rows + 1] = render_back_header(back_title, colors, function()
                nav_stack[#nav_stack] = nil
                bump()
                resize_and_show()
            end)
        else
            local title = if item.title ~= "" then item.title else item.id
            if title ~= "" then
                rows[#rows + 1] = render_header(title, colors)
            end
        end

        for idx, entry in ipairs(entries) do
            if entry.kind == "separator" then
                rows[#rows + 1] = render_separator(colors)
            else
                local has_children = #entry.children > 0
                local is_toggle = entry.toggle_type == "checkmark" or entry.toggle_type == "radio"
                local is_checked = is_toggle and entry.toggle_state == 1
                local left_icon: ui.Node? = nil

                if is_toggle then
                    if is_checked then
                        left_icon = icons.node("check_circle", { size = 17, color = colors.primary, filled = true })
                    else
                        left_icon = ui.box({ width = 17, height = 17 })
                    end
                elseif entry.icon ~= nil and entry.icon ~= "" then
                    local resolved = icons.resolve(entry.icon, item.icon_theme_path)
                    if resolved ~= nil then
                        left_icon = ui.icon(resolved, { size = 16 })
                    end
                end

                local right_icon: ui.Node? = if has_children
                    then icons.node("chevron_right", { size = 17, color = colors.on_surface_variant })
                    else nil

                local key = "tray_menu_" .. tostring(#nav_stack) .. "_" .. tostring(entry.id) .. "_" .. tostring(idx)
                rows[#rows + 1] = render_row(
                    key,
                    entry.label,
                    entry.enabled ~= false,
                    is_checked,
                    left_icon,
                    right_icon,
                    colors,
                    function()
                        if has_children then
                            local sub = filter_entries(entry.children)
                            if #sub > 0 then
                                nav_stack[#nav_stack + 1] = {
                                    title = entry.label,
                                    entries = sub,
                                }
                                bump()
                                resize_and_show()
                            end
                        else
                            local target = active_item
                            close()
                            if target ~= nil then
                                tray.menu_activate(target, entry.id)
                            end
                        end
                    end
                )
            end
        end

        local inner: ui.Node? = nil
        if c_alpha > 0.01 then
            inner = ui.column({
                width = CARD_W - CARD_PAD * 2,
                gap = ROW_GAP,
                opacity = c_alpha,
                margin_top = -anim.shift_px,
            }, rows)
        end

        local card = ui.box({
            width = cur_w,
            height = cur_h,
            padding = CARD_PAD,
            radius = 22,
            background = ui.with_alpha(colors.ui_popup_background, alpha),
            border_width = 1,
            border_color = ui.with_alpha(colors.layer0_border, alpha * 0.35),
            clip = true,
            justify = "start",
            align = "center",
            shadow = theme.shadow(3, alpha),
        }, inner)

        return ui.box({
            width = "100%",
            height = "100%",
            padding_left = ELEV_X,
            padding_right = ELEV_X,
            padding_top = ELEV_TOP,
            padding_bottom = ELEV_BOTTOM,
            justify = "start",
            align = "end",
        }, card)
    end

    local function ensure_popup(parent_win: ui.Window): ui.Window
        if popup_win ~= nil and popup_parent == parent_win then
            return popup_win
        end
        if popup_win ~= nil then
            local old = popup_win
            pcall(function()
                old:delete()
            end)
            popup_win = nil
            popup_parent = nil
        end
        popup_parent = parent_win
        local created = ui.popup(parent_win, {
            width = CARD_W + ELEV_X * 2,
            height = 140,
            align = "right",
            keyboard = "on_demand",
        }, render_popup)
        created:on("dismiss", hide_now)
        created:on("key", function(name: string)
            if name == "Escape" then
                if #nav_stack > 0 then
                    nav_stack[#nav_stack] = nil
                    bump()
                    resize_and_show()
                else
                    close()
                end
            end
        end)
        popup_win = created
        return created
    end

    local function open(
        parent_win: ui.Window,
        item: tray.TrayItem,
        entries: { tray.TrayMenuItem },
        anchor: TrayMenuAnchor,
        icon_src: string?
    )
        local cleaned = filter_entries(entries)
        if #cleaned == 0 then
            hide_now()
            return
        end

        launch_timer = cancel_timer(launch_timer)
        close_timer = cancel_timer(close_timer)
        closing = false
        active_item = item
        active_icon = icon_src
        root_entries = cleaned
        nav_stack = {}
        last_anchor = {
            x = math.floor(anchor.x),
            y = math.floor(anchor.y),
            w = math.max(1, math.floor(anchor.w)),
            h = math.max(1, math.floor(anchor.h)),
        }

        ensure_popup(parent_win)
        is_open:set(false)
        visible_sig:set(true)
        bump()
        resize_and_show()

        -- TODO(hati): remove 16ms launch timer once ui.spring supports an initial value.
        launch_timer = time.after(16, function()
            launch_timer = nil
            if visible_sig:peek() and not closing then
                is_open:set(true)
            end
        end)
    end

    local function is_open_for(item: tray.TrayItem): boolean
        return visible_sig:peek()
            and not closing
            and active_item ~= nil
            and active_item.service == item.service
            and active_item.path == item.path
    end

    return {
        open = open,
        close = close,
        is_open_for = is_open_for,
        destroy = destroy_popup,
    }
end

return tray_menu
