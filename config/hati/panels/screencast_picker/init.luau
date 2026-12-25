--!strict

local ipc = require("@hati/ipc")
local m3e = require("@hati/m3e")
local state = require("@hati/state")
local ui = require("@hati/ui")
local wm = require("@hati/wm")

local text = require("../../lib/text")
local wm_helpers = require("../../lib/wm_helpers")
local theme = require("../../theme")
local fonts = require("../../theme/fonts")
local icons = require("../../theme/icons")
local pill_tabs = require("../../ui/pill_tabs")
local shaped_badge = require("../../ui/shaped_badge")

local picker_ipc = require("./ipc")

type MonitorItem = picker_ipc.MonitorItem
type WindowItem = picker_ipc.WindowItem

local function output_dimensions(out_name: string?): (number, number)
    local outs = wm.outputs:peek()
    if out_name ~= nil then
        for _, o in ipairs(outs) do
            if o.name == out_name and o.width > 0 and o.height > 0 then
                return o.width, o.height
            end
        end
    end
    if #outs > 0 and outs[1].width > 0 and outs[1].height > 0 then
        return outs[1].width, outs[1].height
    end
    return 1920, 1080
end

local function start(): (() -> ())?
    local tabs_state = pill_tabs.create_state(0)
    local active_tab_sig = state.signal(0)
    local monitors_sig = state.signal({} :: { MonitorItem })
    local windows_sig = state.signal({} :: { WindowItem })

    local function set_tab(idx: number)
        local target = math.clamp(idx, 0, 1)
        if target == active_tab_sig:peek() then
            return
        end
        tabs_state.set_tab(target)
        active_tab_sig:set(target)
    end

    local win: ui.Window? = nil
    local pending_conn: ipc.IpcConn? = nil
    local active_mons: { MonitorItem } = {}
    local previews_running = false

    local function close_ui()
        if previews_running then
            previews_running = false
            pcall(wm.stop_previews)
        end
        if win ~= nil then
            local w = win
            win = nil
            pcall(function()
                w:delete()
            end)
        end
        picker_ipc.release_shots(active_mons)
        active_mons = {}
        monitors_sig:set({})
        windows_sig:set({})
    end

    local function finish_selection(raw_line: string)
        local conn = pending_conn
        pending_conn = nil
        close_ui()
        if conn ~= nil then
            picker_ipc.send_reply(conn, raw_line)
        end
    end

    local function cancel_selection()
        finish_selection("")
    end

    local function open_picker(conn: ipc.IpcConn, mons: { MonitorItem }, wins: { WindowItem })
        if pending_conn ~= nil then
            cancel_selection()
        end
        pending_conn = conn

        if #mons == 0 and #wins == 0 then
            cancel_selection()
            return
        end

        active_mons = mons
        monitors_sig:set(mons)
        windows_sig:set(wins)
        local initial_tab = if #mons > 0 then 0 else 1
        tabs_state = pill_tabs.create_state(initial_tab)
        active_tab_sig:set(initial_tab)

        if #wins > 0 and wm.previews_available() then
            wm.start_previews()
            previews_running = true
        end

        local out_name = wm_helpers.focused_output()
        local scr_w, scr_h = output_dimensions(out_name)
        local card_w = math.min(scr_w - 64, 780)
        local max_card_h = math.min(scr_h - 96, 660)

        local focused_backdrop = false

        local function handle_key(name: string): boolean?
            if name == "Escape" then
                cancel_selection()
                return true
            elseif name == "Tab" or name == "ISO_Left_Tab" then
                set_tab(if active_tab_sig:peek() == 0 then 1 else 0)
                return true
            end
            return false
        end

        win = ui.window({
            layer = "overlay",
            anchor = { "top", "bottom", "left", "right" },
            exclusive_zone = -1,
            keyboard = "exclusive",
            background = { 0, 0, 0, 0 },
            output = out_name,
            namespace = "hati:screencastPicker",
        }, function(): ui.Node?
            -- TODO(hati): remove backdrop focus hack once win:on("key") can intercept Tab before focus cycling.
            if not focused_backdrop then
                focused_backdrop = true
                ui.focus("scp_backdrop")
            end
            local colors = theme.colors:get()
            local rounding = theme.rounding
            local cur_tab = active_tab_sig:get()
            local cur_mons = monitors_sig:get()
            local cur_wins = windows_sig:get()
            local _rev = wm.previews_revision:get()

            local pad = 20
            local gap = 14
            local col_gap = 12
            local grid_w = card_w - pad * 2
            -- Header (48) + tabs (42) + footer (36) + 3 gaps + vertical padding.
            local chrome_h = pad * 2 + 48 + 42 + 36 + gap * 3
            local max_grid_h = math.max(220, max_card_h - chrome_h)

            local header = ui.row({
                width = "100%",
                height = 48,
                align = "center",
                justify = "space_between",
            }, {
                ui.row({
                    gap = 12,
                    align = "center",
                }, {
                    shaped_badge({
                        shape = "cookie_9",
                        icon = "cast",
                        size = 46,
                        icon_size = 21,
                        bg = colors.primary_container,
                        fg = colors.on_primary_container,
                    }),
                    ui.column({ justify = "center", gap = 1 }, {
                        ui.text("Share screen", {
                            font = fonts.bold,
                            font_size = 18,
                            color = colors.on_surface,
                        }),
                        ui.text("Choose a display or window to cast", {
                            font = fonts.main,
                            font_size = 12,
                            color = colors.on_surface_variant,
                        }),
                    }),
                }),
                m3e.icon_button({
                    key = "scp_close_btn",
                    glyph = icons.glyph("close"),
                    font = icons.font(),
                    size = 36,
                    icon_size = 24,
                    variant = "tonal",
                    on_click = cancel_selection,
                }),
            })

            local tab_bar = pill_tabs.bar({
                key = "scp_tabs",
                width = grid_w,
                tabs = {
                    { label = "Screens", badge = #cur_mons },
                    { label = "Windows", badge = #cur_wins },
                },
                active = cur_tab,
                alpha = 1,
                on_change = set_tab,
            })

            local function measure_tab_height(tab_idx: number): number
                if tab_idx == 0 then
                    local cols = if #cur_mons <= 1 then 1 else 2
                    local cell_w = math.floor((grid_w - (cols - 1) * col_gap) / cols)
                    local preview_h = math.floor(math.max(120, cell_w - 20) * 9 / 16)
                    local cell_h = preview_h + 50
                    local row_count = math.max(1, math.ceil(#cur_mons / cols))
                    return math.min(max_grid_h, row_count * cell_h + (row_count - 1) * col_gap)
                end
                if #cur_wins == 0 then
                    return 220
                end
                local cell_w = math.floor((grid_w - col_gap) / 2)
                local preview_h = math.floor(math.max(120, cell_w - 20) * 9 / 16)
                local cell_h = preview_h + 50
                local row_count = math.max(1, math.ceil(#cur_wins / 2))
                return math.min(max_grid_h, row_count * cell_h + (row_count - 1) * col_gap)
            end

            local function render_tab_grid(tab_idx: number, b_alpha: number, view_h: number): ui.Node
                local grid_rows: { ui.Node } = {}

                if tab_idx == 0 then
                    local cols = if #cur_mons <= 1 then 1 else 2
                    local cell_w = math.floor((grid_w - (cols - 1) * col_gap) / cols)
                    local preview_w = math.max(120, cell_w - 20)
                    local preview_h = math.floor(preview_w * 9 / 16)
                    local cell_h = preview_h + 50

                    for i = 1, #cur_mons, cols do
                        local row_items: { ui.Node } = {}
                        for c = 0, cols - 1 do
                            local item = cur_mons[i + c]
                            if item ~= nil then
                                local k = "scp_mon_" .. tostring(i + c)
                                local inter = ui.interaction(k)
                                local card_bg = if inter.pressed
                                    then colors.primary_container
                                    elseif inter.hovered then colors.layer2_hover
                                    else colors.layer2
                                local preview_child: ui.Node
                                if item.shot ~= nil then
                                    preview_child = ui.image(item.shot.uri, {
                                        width = preview_w,
                                        height = preview_h,
                                        fit = "cover",
                                        radius = 12,
                                    })
                                else
                                    preview_child = icons.node("monitor", {
                                        size = 40,
                                        color = colors.on_surface_variant,
                                    })
                                end
                                row_items[#row_items + 1] = ui.column({
                                    key = k,
                                    width = cell_w,
                                    height = cell_h,
                                    padding = 10,
                                    gap = 8,
                                    radius = 18,
                                    background = ui.with_alpha(card_bg, b_alpha),
                                    cursor = "pointer",
                                    on_click = function()
                                        finish_selection(item.raw)
                                    end,
                                }, {
                                    ui.box({
                                        width = preview_w,
                                        height = preview_h,
                                        radius = 12,
                                        background = ui.with_alpha(colors.layer1, b_alpha),
                                        align = "center",
                                        justify = "center",
                                        clip = true,
                                    }, { preview_child }),
                                    ui.row({
                                        width = "100%",
                                        height = 22,
                                        gap = 8,
                                        align = "center",
                                    }, {
                                        icons.node("monitor", {
                                            size = 18,
                                            color = ui.with_alpha(colors.primary, b_alpha),
                                        }),
                                        ui.text(text.truncate_utf8(item.name, 34), {
                                            font = fonts.medium,
                                            font_size = 14,
                                            color = ui.with_alpha(colors.on_surface, b_alpha),
                                        }),
                                    }),
                                })
                            else
                                row_items[#row_items + 1] = ui.box({ width = cell_w, height = cell_h })
                            end
                        end
                        grid_rows[#grid_rows + 1] = ui.row({
                            width = "100%",
                            gap = col_gap,
                        }, row_items)
                    end
                else
                    local cols = 2
                    local cell_w = math.floor((grid_w - col_gap) / cols)
                    local preview_w = math.max(120, cell_w - 20)
                    local preview_h = math.floor(preview_w * 9 / 16)
                    local cell_h = preview_h + 50

                    if #cur_wins == 0 then
                        grid_rows[#grid_rows + 1] = ui.column({
                            width = "100%",
                            height = 220,
                            align = "center",
                            justify = "center",
                            gap = 10,
                        }, {
                            shaped_badge({
                                shape = "ghostish",
                                icon = "web_asset",
                                size = 64,
                                icon_size = 28,
                                bg = ui.with_alpha(colors.secondary_container, b_alpha),
                                fg = ui.with_alpha(colors.on_secondary_container, b_alpha),
                            }),
                            ui.text("No windows available", {
                                font = fonts.medium,
                                font_size = 14,
                                color = ui.with_alpha(colors.on_surface_variant, b_alpha),
                            }),
                        })
                    else
                        for i = 1, #cur_wins, cols do
                            local row_items: { ui.Node } = {}
                            for c = 0, cols - 1 do
                                local item = cur_wins[i + c]
                                if item ~= nil then
                                    local k = "scp_win_" .. tostring(i + c)
                                    local inter = ui.interaction(k)
                                    local card_bg = if inter.pressed
                                        then colors.primary_container
                                        elseif inter.hovered then colors.layer2_hover
                                        else colors.layer2

                                    local fallback_icon: ui.Node = if item.icon_path ~= nil
                                        then ui.image(item.icon_path, {
                                            width = 42,
                                            height = 42,
                                            fit = "contain",
                                        })
                                        else icons.node("web_asset", {
                                            size = 36,
                                            color = colors.on_surface_variant,
                                        })

                                    local small_icon: ui.Node = if item.icon_path ~= nil
                                        then ui.image(item.icon_path, {
                                            width = 20,
                                            height = 20,
                                            fit = "contain",
                                        })
                                        else icons.node("web_asset", {
                                            size = 18,
                                            color = ui.with_alpha(colors.primary, b_alpha),
                                        })

                                    row_items[#row_items + 1] = ui.column({
                                        key = k,
                                        width = cell_w,
                                        height = cell_h,
                                        padding = 10,
                                        gap = 8,
                                        radius = 18,
                                        background = ui.with_alpha(card_bg, b_alpha),
                                        cursor = "pointer",
                                        on_click = function()
                                            finish_selection(item.raw)
                                        end,
                                    }, {
                                        ui.box({
                                            width = preview_w,
                                            height = preview_h,
                                            radius = 12,
                                            background = ui.with_alpha(colors.layer1, b_alpha),
                                            align = "center",
                                            justify = "center",
                                            clip = true,
                                        }, {
                                            ui.window_preview({
                                                id = item.win_id,
                                                app_id = item.app_id,
                                                title = item.title,
                                            }, {
                                                width = preview_w,
                                                height = preview_h,
                                                radius = 12,
                                                fit = "cover",
                                            }, {
                                                ui.box({
                                                    width = preview_w,
                                                    height = preview_h,
                                                    align = "center",
                                                    justify = "center",
                                                }, { fallback_icon }),
                                            }),
                                        }),
                                        ui.row({
                                            width = "100%",
                                            height = 22,
                                            gap = 8,
                                            align = "center",
                                        }, {
                                            small_icon,
                                            ui.text(text.truncate_utf8(item.title, 34), {
                                                font = fonts.medium,
                                                font_size = 14,
                                                color = ui.with_alpha(colors.on_surface, b_alpha),
                                            }),
                                        }),
                                    })
                                else
                                    row_items[#row_items + 1] = ui.box({ width = cell_w, height = cell_h })
                                end
                            end
                            grid_rows[#grid_rows + 1] = ui.row({
                                width = "100%",
                                gap = col_gap,
                            }, row_items)
                        end
                    end
                end

                return m3e.scroll({
                    key = "scp_scroll_" .. tostring(tab_idx),
                    width = grid_w,
                    height = view_h,
                    gap = col_gap,
                }, grid_rows)
            end

            local grid_h = measure_tab_height(cur_tab)
            local body = pill_tabs.body({
                key = "scp_body",
                width = grid_w,
                height = grid_h,
                state = tabs_state,
                alpha = 1,
                render_tab = render_tab_grid,
            })

            local footer = ui.row({
                width = "100%",
                height = 36,
                align = "center",
                justify = "space_between",
            }, {
                ui.text("Esc to cancel  -  Tab to switch", {
                    font = fonts.main,
                    font_size = 12,
                    color = colors.on_surface_variant,
                }),
                m3e.button({
                    key = "scp_cancel_btn",
                    label = "Cancel",
                    variant = "tonal",
                    size = "s",
                    height = 36,
                    font = fonts.medium,
                    on_click = cancel_selection,
                }),
            })

            return ui.box({
                key = "scp_backdrop",
                width = "100%",
                height = "100%",
                background = { 0, 0, 0, 120 },
                align = "center",
                justify = "center",
                focusable = true,
                on_click = cancel_selection,
                on_key = function(name: string, _text: string, _mods: ui.Modifiers): boolean?
                    return handle_key(name)
                end,
            }, {
                ui.column({
                    key = "scp_dialog_card",
                    width = card_w,
                    padding = pad,
                    gap = gap,
                    radius = rounding.screen,
                    background = colors.ui_background,
                    border_width = 1,
                    border_color = ui.with_alpha(colors.layer0_border, 0.35),
                    shadow = theme.shadow(4),
                    -- Absorb clicks inside the dialog so backdrop click does not cancel.
                    on_click = function() end,
                }, {
                    header,
                    tab_bar,
                    body,
                    footer,
                }),
            })
        end)

        if win ~= nil then
            win:on("key", function(name: string)
                handle_key(name)
            end)
        end
    end

    local srv = picker_ipc.listen({
        on_request = open_picker,
        on_disconnect = function(conn: ipc.IpcConn)
            if pending_conn == conn then
                pending_conn = nil
                close_ui()
            end
        end,
    })

    return function()
        cancel_selection()
        if srv ~= nil then
            pcall(function()
                srv:close()
            end)
        end
    end
end

return {
    name = "screencast_picker",
    start = start,
}
