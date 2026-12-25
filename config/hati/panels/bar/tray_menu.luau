--!strict

local state = require("@hati/state")
local ui = require("@hati/ui")
local icon_pack = require("../../core/icon_pack")

local CARD_W = 228
local ELEV_X = 20
local ELEV_TOP = 16
local ELEV_BOTTOM = 24
local CARD_PAD = 8
local ROW_H = 34
local ROW_GAP = 2
local HEADER_H = 30
local SEP_H = 11
local CARD_H_MAX = 460

local CHEVRON_RIGHT = icon_pack.get("alt-arrow-right", "broken")
local CHEVRON_LEFT = icon_pack.get("alt-arrow-left", "broken")
local CHECK_ICON = icon_pack.get("check-circle", "broken")

local tray_menu = {}

local function filter_entries(raw: { any }): { any }
    local out: { any } = {}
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

local function measure_card_height(entries: { any }, has_header: boolean): number
    local count = 0
    local h = CARD_PAD * 2 + 2
    if has_header then
        h += HEADER_H + SEP_H
        count += 2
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

function tray_menu.create(ctx: any)
    local is_open = state.signal(false)
    local active_item: any = nil
    local active_icon: string? = nil
    local root_entries: { any } = {}
    local nav_stack: { { title: string, entries: { any } } } = {}
    local ver_sig = state.signal(0)

    local popup_win: any = nil
    local popup_parent: any = nil
    local last_anchor = { x = 0, y = 0, w = 24, h = 24 }

    local function bump()
        ver_sig:set(ver_sig:get() + 1)
    end

    local function close()
        if not is_open:peek() then
            return
        end
        is_open:set(false)
        active_item = nil
        active_icon = nil
        root_entries = {}
        nav_stack = {}
        if popup_win ~= nil then
            pcall(function()
                popup_win:hide()
            end)
        end
    end

    local function destroy_popup()
        close()
        if popup_win ~= nil then
            pcall(function()
                popup_win:delete()
            end)
            popup_win = nil
            popup_parent = nil
        end
    end

    local function current_view(): (string?, { any })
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
        return active_item ~= nil and (active_item.title or active_item.id or "") ~= ""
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

    local function render_separator(colors: any): any
        return ui.box({
            width = "100%",
            height = SEP_H,
            justify = "center",
            padding_x = 10,
        }, ui.box({
            width = "100%",
            height = 1,
            background = colors.layer0_border,
        }))
    end

    local function render_header(title: string, colors: any): any
        local children: { any } = {}
        if active_icon ~= nil then
            children[#children + 1] = ui.icon(active_icon, { size = 16 })
        end
        children[#children + 1] = ui.box({
            flex = 1,
            clip = true,
            justify = "center",
        }, ui.text(title, {
            font = ctx.fonts.main_semibold or ctx.fonts.main,
            font_size = ctx.appearance.font_sizes.smaller,
            color = colors.subtext,
        }))
        return ui.row({
            width = "100%",
            height = HEADER_H,
            padding_x = 10,
            gap = 8,
            align = "center",
        }, children)
    end

    local function render_row(
        key: string,
        label: string,
        enabled: boolean,
        left_icon: any,
        right_icon: any,
        colors: any,
        on_click: (() -> ())?
    ): any
        local inter = ui.interaction(key)
        local bg = if not enabled
            then nil
            elseif inter.pressed then colors.layer2_active
            elseif inter.hovered then colors.layer2_hover
            else nil
        local fg = if enabled then colors.on_layer1 else colors.subtext

        local row_children: { any } = {}
        if left_icon ~= nil then
            row_children[#row_children + 1] = left_icon
        end
        row_children[#row_children + 1] = ui.box({
            flex = 1,
            clip = true,
            justify = "center",
        }, ui.text(label, {
            font = ctx.fonts.main,
            font_size = ctx.appearance.font_sizes.small,
            color = fg,
        }))
        if right_icon ~= nil then
            row_children[#row_children + 1] = right_icon
        end

        return ui.row({
            key = key,
            width = "100%",
            height = ROW_H,
            padding_x = 10,
            gap = 10,
            radius = ctx.appearance.rounding.small,
            background = bg,
            ripple_color = if enabled and on_click ~= nil then colors.layer2_active else nil,
            align = "center",
            cursor = if enabled and on_click ~= nil then "pointer" else "default",
            on_click = if enabled and on_click ~= nil
                then function(_x: number, _y: number, _box: any)
                    on_click()
                end
                else nil,
        }, row_children)
    end

    local function render_popup(): any
        local _ = ver_sig:get()
        if not is_open:get() or active_item == nil then
            return ui.box({ width = 0, height = 0 })
        end

        local colors = ctx.appearance.colors:get()
        local rounding = ctx.appearance.rounding
        local back_title, entries = current_view()
        local rows: { any } = {}

        if back_title ~= nil then
            rows[#rows + 1] = render_row(
                "tray_menu_back",
                back_title,
                true,
                ui.icon(CHEVRON_LEFT, { size = 15, color = colors.on_layer1 }),
                nil,
                colors,
                function()
                    nav_stack[#nav_stack] = nil
                    bump()
                    resize_and_show()
                end
            )
            rows[#rows + 1] = render_separator(colors)
        else
            local title = tostring(active_item.title or active_item.id or "")
            if title ~= "" then
                rows[#rows + 1] = render_header(title, colors)
                rows[#rows + 1] = render_separator(colors)
            end
        end

        for idx, entry in ipairs(entries) do
            if entry.kind == "separator" then
                rows[#rows + 1] = render_separator(colors)
            else
                local has_children = type(entry.children) == "table" and #entry.children > 0
                local left_icon: any = nil

                if entry.toggle_type == "checkmark" or entry.toggle_type == "radio" then
                    if entry.toggle_state == 1 then
                        left_icon = ui.icon(CHECK_ICON, { size = 15, color = colors.primary })
                    else
                        left_icon = ui.box({ width = 15, height = 15 })
                    end
                elseif entry.icon ~= nil and entry.icon ~= "" then
                    local resolved = ctx.icons.resolve(entry.icon, active_item.icon_theme_path)
                    if resolved ~= nil then
                        left_icon = ui.icon(resolved, { size = 15 })
                    end
                end

                local right_icon = if has_children
                    then ui.icon(CHEVRON_RIGHT, { size = 14, color = colors.subtext })
                    else nil

                local key = "tray_menu_" .. tostring(#nav_stack) .. "_" .. tostring(entry.id) .. "_" .. tostring(idx)
                rows[#rows + 1] = render_row(
                    key,
                    entry.label,
                    entry.enabled ~= false,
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
                                ctx.services.tray().menu_activate(target, entry.id)
                            end
                        end
                    end
                )
            end
        end

        local card = ui.column({
            width = CARD_W,
            padding = CARD_PAD,
            gap = ROW_GAP,
            radius = rounding.large,
            background = colors.ui_popup_background,
            border_width = 1,
            border_color = colors.layer0_border,
            clip = true,
            shadow = {
                blur = 12,
                offset_y = 3,
                color = { 0, 0, 0, 64 },
            },
        }, rows)

        return ui.box({
            width = "100%",
            height = "100%",
            padding_left = ELEV_X,
            padding_right = ELEV_X,
            padding_top = ELEV_TOP,
            padding_bottom = ELEV_BOTTOM,
            justify = "start",
            align = "center",
        }, card)
    end

    local function ensure_popup(parent_win: any)
        if popup_win ~= nil and popup_parent == parent_win then
            return popup_win
        end
        if popup_win ~= nil then
            pcall(function()
                popup_win:delete()
            end)
            popup_win = nil
            popup_parent = nil
        end
        popup_parent = parent_win
        popup_win = ui.popup(parent_win, {
            width = CARD_W + ELEV_X * 2,
            height = 140,
            align = "right",
            keyboard = "on_demand",
        }, render_popup)
        popup_win:on("dismiss", close)
        popup_win:on("key", function(name: string)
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
        return popup_win
    end

    local function open(parent_win: any, item: any, entries: { any }, anchor: any, icon_src: string?)
        local cleaned = filter_entries(entries)
        if #cleaned == 0 then
            close()
            return
        end

        active_item = item
        active_icon = icon_src
        root_entries = cleaned
        nav_stack = {}
        last_anchor = {
            x = math.floor(anchor.x or 0),
            y = math.floor(anchor.y or 0),
            w = math.max(1, math.floor(anchor.w or 24)),
            h = math.max(1, math.floor(anchor.h or 24)),
        }

        ensure_popup(parent_win)
        is_open:set(true)
        bump()
        resize_and_show()
    end

    local function is_open_for(item: any): boolean
        return is_open:peek()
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
