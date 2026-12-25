--!strict

local state = require("@hati/state")
local ui = require("@hati/ui")

local context_menu = {}

function context_menu.create(ctx: any, parent_win: any, taskbar: any)
    local is_open = state.signal(false)
    local target_app_id = state.signal("")
    local popup_win: any = nil

    local function close()
        is_open:set(false)
        target_app_id:set("")
        if popup_win ~= nil then
            popup_win:hide()
        end
    end

    local function menu_item(key: string, label: string, enabled: boolean, on_click: () -> (), colors: any)
        local inter = ui.interaction(key)
        local bg = if not enabled
            then nil
            elseif inter.pressed then colors.layer2_active
            elseif inter.hovered then colors.layer2_hover
            else nil
        local fg = if enabled then colors.on_surface else colors.outline

        return ui.row({
            key = key,
            height = 34,
            padding_x = 12,
            align = "center",
            radius = ctx.appearance.rounding.small,
            background = bg,
            cursor = if enabled then "pointer" else "default",
            on_click = if enabled then on_click else nil,
        }, {
            ui.text(label, {
                font_size = ctx.appearance.font_sizes.smallie,
                color = fg,
            }),
        })
    end

    local function separator(colors: any)
        return ui.box({
            height = 1,
            margin_y = 4,
            margin_x = 8,
            background = ctx.color_utils.transparentize(colors.outline, 0.7),
        })
    end

    local function render_popup()
        local app_id = target_app_id:get()
        local colors = ctx.appearance.colors:get()
        local cfg = ctx.config.options:get()
        local entry = if app_id ~= "" then taskbar.find_entry(app_id) else nil
        local has_windows = entry ~= nil and #entry.windows > 0
        local pinned = app_id ~= "" and taskbar.is_pinned(app_id)
        local ws_count = 10

        local items: { any } = {}

        if entry ~= nil then
            items[#items + 1] = ui.box({
                padding_x = 12,
                padding_y = 6,
            }, {
                ui.text(entry.label, {
                    font_size = ctx.appearance.font_sizes.smallie,
                    color = colors.on_surface_variant,
                }),
            })
            items[#items + 1] = separator(colors)
        end

        items[#items + 1] = menu_item(
            "dock_ctx_new",
            ctx.tr("Open new instance"),
            entry ~= nil,
            function()
                if entry ~= nil then
                    taskbar.launch(entry)
                end
                close()
            end,
            colors
        )

        if has_windows and entry ~= nil then
            items[#items + 1] = separator(colors)
            items[#items + 1] = ui.box({
                padding_x = 12,
                padding_y = 4,
            }, {
                ui.text(ctx.tr("Move to workspace"), {
                    font_size = ctx.appearance.font_sizes.smaller,
                    color = colors.on_surface_variant,
                }),
            })

            local ws_buttons: { any } = {}
            for i = 1, math.min(ws_count, 5) do
                local ws_key = "dock_ctx_ws_" .. tostring(i)
                local inter = ui.interaction(ws_key)
                ws_buttons[#ws_buttons + 1] = ui.box({
                    key = ws_key,
                    width = 30,
                    height = 28,
                    justify = "center",
                    align = "center",
                    radius = ctx.appearance.rounding.very_small,
                    background = if inter.pressed
                        then colors.layer3_active
                        elseif inter.hovered then colors.layer3_hover
                        else colors.layer2,
                    cursor = "pointer",
                    on_click = function()
                        taskbar.move_all_to_workspace(entry, i)
                        close()
                    end,
                }, {
                    ui.text(tostring(i), {
                        font_size = ctx.appearance.font_sizes.smaller,
                        color = colors.on_surface,
                    }),
                })
            end
            items[#items + 1] = ui.row({
                padding_x = 8,
                padding_bottom = 4,
                gap = 4,
            }, ws_buttons)
        end

        items[#items + 1] = separator(colors)

        items[#items + 1] = menu_item(
            "dock_ctx_pin",
            if pinned then ctx.tr("Unpin") else ctx.tr("Pin to dock"),
            app_id ~= "",
            function()
                taskbar.toggle_pin(app_id)
                close()
            end,
            colors
        )

        if has_windows and entry ~= nil then
            items[#items + 1] = separator(colors)
            local close_label = if #entry.windows > 1
                then ctx.tr("Close all windows")
                else ctx.tr("Close window")
            items[#items + 1] = menu_item(
                "dock_ctx_close",
                close_label,
                true,
                function()
                    taskbar.close_all(entry)
                    close()
                end,
                colors
            )
        end

        return ui.column({
            width = 210,
            padding = 6,
            radius = ctx.appearance.rounding.normal,
            background = colors.ui_popup_background,
            border_width = 1,
            border_color = colors.layer0_border,
        }, items)
    end

    local function ensure_popup()
        if popup_win ~= nil then
            return popup_win
        end
        popup_win = ui.popup(parent_win, {
            width = 210,
            height = 220,
            keyboard = "on_demand",
        }, render_popup)
        popup_win:on("dismiss", close)
        popup_win:on("key", function(name: string)
            if name == "Escape" then
                close()
            end
        end)
        return popup_win
    end

    local function open(entry: any, anchor_box: any?)
        target_app_id:set(entry.app_id)
        is_open:set(true)

        local has_windows = #entry.windows > 0
        local menu_w = 210
        local menu_h = if has_windows then 230 else 136
        local popup = ensure_popup()

        local ax = if anchor_box ~= nil then math.floor(anchor_box.x) else 0
        local ay = if anchor_box ~= nil then math.floor(anchor_box.y) else 0
        local aw = if anchor_box ~= nil then math.floor(anchor_box.w) else 50

        local px = math.max(0, ax + math.floor((aw - menu_w) * 0.5))
        local py = math.max(0, ay - menu_h - 8)

        popup:show(px, py, menu_w, menu_h)
        popup:redraw()
    end

    local function destroy()
        close()
        if popup_win ~= nil then
            popup_win:delete()
            popup_win = nil
        end
    end

    return {
        is_open = is_open,
        open = open,
        close = close,
        destroy = destroy,
    }
end

return context_menu
