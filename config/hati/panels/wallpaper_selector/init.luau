--!strict

local state = require("@hati/state")
local ui = require("@hati/ui")

local config = require("../../config")
local store = require("../../lib/store")
local shell_state = require("../../services/shell_state")
local wallpapers = require("../../services/wallpapers")
local theme = require("../../theme")
local sheet = require("../../ui/sheet")

local render_grid = require("./grid")
local header = require("./header")
local toolbar = require("./toolbar")

local SHEET_WIDTH = 1140
local SHEET_HEIGHT = 660

local function start(): (() -> ())?
    local source_sig = state.signal("local")
    local show_controls_sig = state.signal(true)
    local sort_menu_sig = state.signal(false)
    local source_menu_sig = state.signal(false)
    local selected_idx_sig = state.signal(0)
    local quick_dirs_sig = state.signal(header.build_quick_dirs())

    local function close_selector()
        shell_state.wallpaper_selector:set(false)
    end

    local function activate_item(item: wallpapers.WallpaperItem)
        local close_after = config.wallpaper_selector.close_after_selection
        if item.is_dir then
            wallpapers.set_directory(item.path)
            selected_idx_sig:set(0)
            return
        end
        if source_sig:peek() == "local" then
            wallpapers.apply(item.path)
            if close_after then
                close_selector()
            end
        else
            wallpapers.select_online(item, function()
                if close_after then
                    close_selector()
                end
            end)
        end
    end

    local function handle_key(name: string, _text: string, mods: ui.Modifiers)
        local src = source_sig:peek()
        local items = if src == "local" then wallpapers.items:peek() else wallpapers.online_items:peek()
        local cols = math.clamp(math.floor(config.wallpaper_selector.columns), 2, 6)

        if name == "Escape" then
            if sort_menu_sig:peek() or source_menu_sig:peek() then
                sort_menu_sig:set(false)
                source_menu_sig:set(false)
            else
                close_selector()
            end
        elseif mods.ctrl and (name == "f" or name == "F") then
            local next_show = not show_controls_sig:peek()
            show_controls_sig:set(next_show)
            sort_menu_sig:set(false)
            if next_show then
                ui.focus("ws_search_bar")
            end
        elseif mods.alt and name == "Up" and src == "local" then
            wallpapers.navigate_up()
            selected_idx_sig:set(0)
        elseif name == "Return" or name == "KP_Enter" then
            local idx = selected_idx_sig:peek()
            if idx >= 1 and idx <= #items then
                activate_item(items[idx])
            elseif src ~= "local" then
                wallpapers.fetch_online(src, true)
            elseif #items > 0 then
                activate_item(items[1])
            end
        elseif name == "Left" and #items > 0 then
            local cur = selected_idx_sig:peek()
            selected_idx_sig:set(if cur <= 1 then #items else cur - 1)
        elseif name == "Right" and #items > 0 then
            local cur = selected_idx_sig:peek()
            selected_idx_sig:set(if cur < 1 or cur >= #items then 1 else cur + 1)
        elseif name == "Up" and #items > 0 then
            local cur = selected_idx_sig:peek()
            selected_idx_sig:set(math.max(1, (if cur < 1 then 1 else cur) - cols))
        elseif name == "Down" and #items > 0 then
            local cur = selected_idx_sig:peek()
            selected_idx_sig:set(math.min(#items, (if cur < 1 then 1 else cur) + cols))
        end
    end

    local ctrl = sheet.controller({
        key = "ws",
        open_signal = shell_state.wallpaper_selector,
        on_before_open = function()
            sort_menu_sig:set(false)
            source_menu_sig:set(false)
            selected_idx_sig:set(0)
            quick_dirs_sig:set(header.build_quick_dirs())
            if #wallpapers.items:peek() == 0 then
                wallpapers.scan()
            end
        end,
        on_after_close = function()
            sort_menu_sig:set(false)
            source_menu_sig:set(false)
        end,
        window_options = function(): ui.WindowOptions
            return {
                layer = "overlay",
                anchor = { "top", "bottom", "left", "right" },
                exclusive_zone = 0,
                keyboard = "on_demand",
                background = { 0, 0, 0, 0 },
                namespace = "hati:wallpaperSelector",
                on_dismiss = close_selector,
                on_key = handle_key,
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

            local cur_w = anim.w(SHEET_WIDTH, 48)
            local cur_h = anim.h(SHEET_HEIGHT, 48)
            local sheet_r = rounding.screen + 4

            local inner_content: ui.Node? = nil
            if c_alpha > 0.01 then
                local src = source_sig:get()
                local cur_dir = wallpapers.directory:get()
                local cur_wall = store.wallpaper_path:get()
                local items = if src == "local" then wallpapers.items:get() else wallpapers.online_items:get()
                local is_loading = if src == "local"
                    then wallpapers.loading:get()
                    else wallpapers.online_loading:get()
                local downloading = wallpapers.downloading:get()
                local sort_mode = wallpapers.sort_mode:get()
                local search_text = if src == "local"
                    then wallpapers.search_query:get()
                    else wallpapers.online_query:get()
                local online_page = wallpapers.online_page:get()
                local show_toolbar = show_controls_sig:get()
                local sort_open = sort_menu_sig:get()
                local source_open = source_menu_sig:get()
                local sel_idx = selected_idx_sig:get()
                local cols = math.clamp(math.floor(config.wallpaper_selector.columns), 2, 6)

                local grid_w = SHEET_WIDTH - 36
                local grid_h = SHEET_HEIGHT - 16 - 56 - 12

                local header_node = header.render({
                    source = src,
                    cur_dir = cur_dir,
                    item_count = #items,
                    quick_dirs = quick_dirs_sig:get(),
                    show_toolbar = show_toolbar,
                    source_open = source_open,
                    alpha = c_alpha,
                    colors = colors,
                    on_select_dir = function(path: string)
                        wallpapers.set_directory(path)
                        selected_idx_sig:set(0)
                    end,
                    on_toggle_source_menu = function()
                        source_menu_sig:set(not source_menu_sig:peek())
                        sort_menu_sig:set(false)
                    end,
                    on_toggle_toolbar = function()
                        show_controls_sig:set(not show_controls_sig:peek())
                        sort_menu_sig:set(false)
                        source_menu_sig:set(false)
                    end,
                })

                local grid_node = render_grid({
                    source = src,
                    cur_dir = cur_dir,
                    cur_wall = cur_wall,
                    online_page = online_page,
                    items = items,
                    is_loading = is_loading,
                    downloading = downloading,
                    selected_idx = sel_idx,
                    cols = cols,
                    grid_w = grid_w,
                    grid_h = grid_h,
                    alpha = c_alpha,
                    colors = colors,
                    on_activate = function(idx: number, item: wallpapers.WallpaperItem)
                        selected_idx_sig:set(idx)
                        activate_item(item)
                    end,
                })

                local grid_layers: { ui.Node } = { grid_node }

                if sort_open and src == "local" then
                    grid_layers[#grid_layers + 1] = toolbar.render_sort_menu({
                        grid_w = grid_w,
                        sort_mode = sort_mode,
                        alpha = c_alpha,
                        colors = colors,
                        on_select_sort = function(mode: string)
                            wallpapers.set_sort_mode(mode)
                            sort_menu_sig:set(false)
                        end,
                    })
                end

                local tb_node = toolbar.render({
                    source = src,
                    cur_dir = cur_dir,
                    search_text = search_text,
                    online_page = online_page,
                    sort_open = sort_open,
                    show_toolbar = show_toolbar,
                    content_alpha = c_alpha,
                    colors = colors,
                    motion = motion,
                    on_search_change = function(next_val: string)
                        if src == "local" then
                            wallpapers.set_search(next_val)
                        else
                            wallpapers.online_query:set(next_val)
                            if next_val == "" then
                                wallpapers.fetch_online(src, true)
                            end
                        end
                    end,
                    on_search_submit = function()
                        if src ~= "local" then
                            wallpapers.fetch_online(src, true)
                        else
                            local idx = selected_idx_sig:peek()
                            if idx >= 1 and idx <= #items then
                                activate_item(items[idx])
                            elseif #items > 0 then
                                activate_item(items[1])
                            end
                        end
                    end,
                    on_navigate_up = function()
                        wallpapers.navigate_up()
                        selected_idx_sig:set(0)
                    end,
                    on_random = function()
                        wallpapers.random()
                    end,
                    on_refresh_local = function()
                        wallpapers.scan()
                    end,
                    on_toggle_sort = function()
                        sort_menu_sig:set(not sort_menu_sig:peek())
                    end,
                    on_prev_page = function()
                        local p = math.max(1, wallpapers.online_page:peek() - 1)
                        wallpapers.online_page:set(p)
                        wallpapers.fetch_online(src, false)
                    end,
                    on_next_page = function()
                        wallpapers.online_page:set(wallpapers.online_page:peek() + 1)
                        wallpapers.fetch_online(src, false)
                    end,
                    on_reload_online = function()
                        wallpapers.fetch_online(src, true)
                    end,
                    on_close = close_selector,
                })
                if tb_node ~= nil then
                    grid_layers[#grid_layers + 1] = tb_node
                end

                local grid_region = ui.stack({
                    width = grid_w,
                    height = grid_h,
                    margin_x = 10,
                    clip = true,
                }, grid_layers)

                local inner_layers: { ui.Node } = {
                    ui.column({
                        width = SHEET_WIDTH - 16,
                        height = SHEET_HEIGHT - 16,
                        radius = sheet_r - 4,
                        background = ui.with_alpha(colors.layer1, c_alpha),
                        margin_top = -anim.shift_px,
                        clip = true,
                    }, {
                        header_node,
                        grid_region,
                    }),
                }

                if source_open then
                    inner_layers[#inner_layers + 1] = header.render_source_menu({
                        source = src,
                        alpha = c_alpha,
                        colors = colors,
                        on_select_source = function(id: string)
                            source_sig:set(id)
                            source_menu_sig:set(false)
                            sort_menu_sig:set(false)
                            selected_idx_sig:set(0)
                            wallpapers.online_color:set("")
                            if id ~= "local" then
                                wallpapers.fetch_online(id, true)
                            end
                        end,
                    })
                end

                inner_content = ui.stack({
                    width = SHEET_WIDTH - 16,
                    height = SHEET_HEIGHT - 16,
                }, inner_layers)
            end

            local sheet_card = ui.box({
                key = "ws_sheet_card",
                width = cur_w,
                height = cur_h,
                padding = 8,
                radius = sheet_r,
                background = ui.with_alpha(colors.ui_background, alpha),
                border_width = 1,
                border_color = ui.with_alpha(colors.layer0_border, alpha * 0.45),
                clip = true,
                justify = "center",
                align = "center",
                shadow = theme.shadow(4, alpha),
                cursor = "default",
                on_click = function()
                    if sort_menu_sig:peek() then
                        sort_menu_sig:set(false)
                    end
                    if source_menu_sig:peek() then
                        source_menu_sig:set(false)
                    end
                end,
            }, inner_content)

            return ui.column({
                key = "ws_backdrop",
                width = "100%",
                height = "100%",
                padding_top = gap,
                justify = "start",
                align = "center",
                cursor = "default",
                on_click = function()
                    if sort_menu_sig:peek() or source_menu_sig:peek() then
                        sort_menu_sig:set(false)
                        source_menu_sig:set(false)
                        return
                    end
                    close_selector()
                end,
            }, sheet_card)
        end,
    })

    return function()
        ctrl.stop()
    end
end

return {
    name = "wallpaper_selector",
    start = start,
}
