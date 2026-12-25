--!strict

local fs = require("@hati/fs")
local m3e = require("@hati/m3e")
local sheet_motion = require("../../core/sheet_motion")
local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")

local wallpaper_selector = {}

local WALLHAVEN_COLORS = {
    { hex = "", name = "All", rgb = { 180, 180, 180, 255 } },
    { hex = "cc0000", name = "Red", rgb = { 204, 0, 0, 255 } },
    { hex = "ff6600", name = "Orange", rgb = { 255, 102, 0, 255 } },
    { hex = "cccc33", name = "Yellow", rgb = { 204, 204, 51, 255 } },
    { hex = "669900", name = "Green", rgb = { 102, 153, 0, 255 } },
    { hex = "66cccc", name = "Cyan", rgb = { 102, 204, 204, 255 } },
    { hex = "0066cc", name = "Blue", rgb = { 0, 102, 204, 255 } },
    { hex = "663399", name = "Purple", rgb = { 102, 51, 153, 255 } },
    { hex = "996633", name = "Brown", rgb = { 153, 102, 51, 255 } },
    { hex = "999999", name = "Gray", rgb = { 153, 153, 153, 255 } },
}

local STREAM_COLORS = {
    { hex = "", name = "All", rgb = { 180, 180, 180, 255 } },
    { hex = "red", name = "Red", rgb = { 224, 72, 62, 255 } },
    { hex = "orange", name = "Orange", rgb = { 224, 138, 62, 255 } },
    { hex = "yellow", name = "Yellow", rgb = { 224, 201, 62, 255 } },
    { hex = "green", name = "Green", rgb = { 108, 191, 92, 255 } },
    { hex = "blue", name = "Blue", rgb = { 76, 127, 224, 255 } },
    { hex = "purple", name = "Purple", rgb = { 138, 92, 224, 255 } },
}

local SORT_OPTIONS = {
    { id = "time", label = "Date added (newest)", icon = "sort-by-time" },
    { id = "time_rev", label = "Date added (oldest)", icon = "sort-by-time" },
    { id = "name", label = "Name (A to Z)", icon = "sort-by-alphabet" },
    { id = "name_rev", label = "Name (Z to A)", icon = "sort-by-alphabet" },
    { id = "size", label = "Size (largest)", icon = "sort-by-time" },
    { id = "size_rev", label = "Size (smallest)", icon = "sort-by-time" },
}

local SOURCES = {
    { id = "local", label = "Local" },
    { id = "wallhaven", label = "Wallhaven" },
    { id = "blapples", label = "Blapples" },
    { id = "naive", label = "NA-ive" },
    { id = "konachan", label = "Konachan" },
}

local function source_label(id: string): string
    for _, s in ipairs(SOURCES) do
        if s.id == id then
            return s.label
        end
    end
    return "Local"
end

local function skeleton_tile(
    w: number,
    h: number,
    radius: number,
    idx: number,
    base_col: { number },
    hi_col: { number },
    accent_col: { number },
    container_col: { number }
)
    local t = ui.clock()
    local pulse = 0.5 + 0.5 * math.sin(t * 3.0 - idx * 0.42)
    local mix_col = {
        math.floor(base_col[1] + (hi_col[1] - base_col[1]) * pulse + 0.5),
        math.floor(base_col[2] + (hi_col[2] - base_col[2]) * pulse + 0.5),
        math.floor(base_col[3] + (hi_col[3] - base_col[3]) * pulse + 0.5),
        base_col[4],
    }
    return ui.box({
        position = "absolute",
        left = 0,
        top = 0,
        width = w,
        height = h,
        radius = radius,
        background = mix_col,
        justify = "center",
        align = "center",
    }, {
        m3e.loading_indicator({
            key = "ws_skel_ind_" .. tostring(idx),
            size = 34,
            contained = true,
            color = accent_col,
            background = container_col,
        }),
    })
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

local function tool_icon_btn(
    ctx: any,
    key: string,
    icon_name: string,
    toggled: boolean,
    _colors: any,
    alpha: number,
    on_click: () -> ()
)
    return ui.box({ opacity = alpha }, {
        m3e.icon_button({
            key = key,
            icon = ctx.icon_pack.get(icon_name, "broken"),
            size = 36,
            icon_size = 18,
            variant = if toggled then "tonal" else "standard",
            selected = toggled,
            on_click = on_click,
        }),
    })
end

function wallpaper_selector.create(ctx: any)
    return {
        name = "wallpaper_selector",
        enabled = function()
            return true
        end,
        start = function(shell: any)
            local wp = shell.wallpapers
            local win: any = nil
            local open_sig = state.signal(false)
            local content_sig = state.signal(false)
            local source_sig = state.signal("local")
            local show_controls_sig = state.signal(true)
            local sort_menu_sig = state.signal(false)
            local source_menu_sig = state.signal(false)
            local selected_idx_sig = state.signal(0)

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

            local function activate_item(item: any)
                local cfg = shell.config.options:peek()
                local close_after = cfg.wallpaper_selector.close_after_selection ~= false
                if item.is_dir then
                    wp.set_directory(item.path)
                    selected_idx_sig:set(0)
                    return
                end
                if source_sig:peek() == "local" then
                    wp.apply(item.path)
                    if close_after then
                        shell.states.wallpaper_selector_open:set(false)
                    end
                else
                    wp.select_online(item, function()
                        if close_after then
                            shell.states.wallpaper_selector_open:set(false)
                        end
                    end)
                end
            end

            local function open_win()
                destroy_timer = cancel_t(destroy_timer)
                if win ~= nil then
                    start_open_sequence()
                    return
                end

                open_sig:set(false)
                content_sig:set(false)
                sort_menu_sig:set(false)
                source_menu_sig:set(false)
                selected_idx_sig:set(0)
                if #wp.items:peek() == 0 then
                    wp.scan()
                end

                win = ui.window({
                    layer = "overlay",
                    anchor = { "top", "bottom", "left", "right" },
                    exclusive_zone = 0,
                    keyboard = "on_demand",
                    background = { 0, 0, 0, 0 },
                    namespace = "hati:wallpaperSelector",
                }, function()
                    local is_open = open_sig:get()
                    local show_content = content_sig:get()
                    local cfg = shell.config.options:get()
                    local colors = shell.appearance.colors:get()
                    local rounding = shell.appearance.rounding
                    local sizes = shell.appearance.sizes:get()
                    local gap = sizes.gaps_out or 5

                    local anim = sheet_motion("ws", is_open, show_content)
                    if not anim.visible then
                        return ui.box({ width = "100%", height = "100%" })
                    end
                    local alpha = anim.alpha
                    local c_alpha = anim.content_alpha
                    local function fade(c: { number }): { number }
                        return shell.color_utils.apply_alpha(c, c_alpha)
                    end

                    local sheet_w = 1140
                    local sheet_h = 660
                    local cur_w = anim.w(sheet_w, 48)
                    local cur_h = anim.h(sheet_h, 48)
                    local shift_px = anim.shift_px
                    local sheet_r = rounding.screen + 4

                    local src = source_sig:get()
                    local cur_dir = wp.directory:get()
                    local cur_wall = cfg.background.wallpaper_path or ""
                    local items = if src == "local" then wp.items:get() else wp.online_items:get()
                    local is_loading = if src == "local" then wp.loading:get() else wp.online_loading:get()
                    local downloading = wp.downloading:get()
                    local sort_mode = wp.sort_mode:get()
                    local search_text = if src == "local" then wp.search_query:get() else wp.online_query:get()
                    local show_toolbar = show_controls_sig:get()
                    local sort_open = sort_menu_sig:get()
                    local source_open = source_menu_sig:get()
                    local sel_idx = selected_idx_sig:get()
                    local cols = math.clamp(math.floor(tonumber(cfg.wallpaper_selector.columns) or 4), 2, 6)

                    local quick_dirs: { { icon: string, name: string, path: string } } = {
                        { icon = "gallery", name = "Wallpapers", path = shell.dirs.home .. "/Pictures/Wallpapers" },
                    }
                    if fs.exists(shell.dirs.home .. "/Pictures/Random") then
                        quick_dirs[#quick_dirs + 1] = {
                            icon = "shuffle",
                            name = "Random",
                            path = shell.dirs.home .. "/Pictures/Random",
                        }
                    end
                    quick_dirs[#quick_dirs + 1] = { icon = "home-2", name = "Home", path = shell.dirs.home }
                    local user_path = cfg.wallpaper_selector.user_path or ""
                    if user_path ~= "" and fs.exists(user_path) then
                        local base = user_path:match("([^/]+)/*$") or "Custom"
                        quick_dirs[#quick_dirs + 1] = { icon = "folder-2", name = base, path = user_path }
                    end

                    local center_bar: any
                    if src == "local" then
                        local dir_btns: { any } = {}
                        for _, qd in ipairs(quick_dirs) do
                            local dkey = "ws_qdir_" .. qd.name
                            local dinter = ui.interaction(dkey)
                            local active = (cur_dir == qd.path)
                            local dbg = if active
                                then colors.secondary_container
                                elseif dinter.pressed then colors.layer2_active
                                elseif dinter.hovered then colors.layer2_hover
                                else nil
                            local dfg = if active then colors.on_secondary_container else colors.on_layer1
                            dir_btns[#dir_btns + 1] = ui.row({
                                key = dkey,
                                height = 34,
                                padding_x = 12,
                                radius = 17,
                                background = if dbg ~= nil then fade(dbg) else nil,
                                align = "center",
                                gap = 6,
                                cursor = "pointer",
                                on_click = function()
                                    wp.set_directory(qd.path)
                                    selected_idx_sig:set(0)
                                end,
                            }, {
                                ui.icon(shell.icon_pack.get(qd.icon, "broken"), {
                                    size = 16,
                                    color = fade(dfg),
                                }),
                                ui.text(qd.name, {
                                    font = shell.fonts.medium,
                                    font_size = 13,
                                    color = fade(dfg),
                                }),
                            })
                        end
                        center_bar = ui.row({
                            padding = 4,
                            gap = 2,
                            radius = 999,
                            background = fade(colors.layer2),
                            align = "center",
                        }, dir_btns)
                    elseif src == "wallhaven" or src == "blapples" or src == "naive" then
                        local active_col = wp.online_color:get()
                        local palette = if src == "wallhaven" then WALLHAVEN_COLORS else STREAM_COLORS
                        local swatches: { any } = {}
                        for _, sw in ipairs(palette) do
                            local skey = "ws_col_" .. src .. "_" .. sw.name
                            local selected = (active_col == sw.hex)
                            swatches[#swatches + 1] = ui.box({
                                key = skey,
                                width = 24,
                                height = 24,
                                radius = 12,
                                background = shell.color_utils.apply_alpha(sw.rgb, c_alpha),
                                border_width = if selected then 2 else 0,
                                border_color = if selected then fade(colors.on_surface) else nil,
                                justify = "center",
                                align = "center",
                                cursor = "pointer",
                                on_click = function()
                                    local next_col = if active_col == sw.hex then "" else sw.hex
                                    wp.online_color:set(next_col)
                                    wp.fetch_online(src, true)
                                end,
                            }, if sw.hex == "" then {
                                ui.icon(shell.icon_pack.get("palette", "broken"), {
                                    size = 14,
                                    color = fade(colors.layer0_base),
                                }),
                            } else nil)
                        end
                        center_bar = ui.row({
                            padding_x = 8,
                            padding_y = 6,
                            gap = 6,
                            radius = 999,
                            background = fade(colors.layer2),
                            align = "center",
                        }, swatches)
                    else
                        center_bar = ui.box({ height = 36 })
                    end

                    local combo_inter = ui.interaction("ws_src_combo")
                    local combo_bg = if source_open
                        then colors.secondary_container
                        elseif combo_inter.hovered then colors.layer2_hover
                        else colors.layer2
                    local combo_fg = if source_open then colors.on_secondary_container else colors.on_layer1
                    local source_combo = ui.row({
                        key = "ws_src_combo",
                        width = 146,
                        height = 36,
                        padding_x = 12,
                        radius = 18,
                        background = fade(combo_bg),
                        align = "center",
                        justify = "space_between",
                        cursor = "pointer",
                        on_click = function()
                            source_menu_sig:set(not source_menu_sig:peek())
                            sort_menu_sig:set(false)
                        end,
                    }, {
                        ui.text(source_label(src), {
                            font = shell.fonts.medium,
                            font_size = 13,
                            color = fade(combo_fg),
                        }),
                        ui.icon(shell.icon_pack.get(if source_open then "alt-arrow-up" else "alt-arrow-down", "broken"), {
                            size = 15,
                            color = fade(combo_fg),
                        }),
                    })

                    local gem_svg = m3e.shapes.svg("gem")
                    local header = ui.row({
                        width = "100%",
                        height = 56,
                        padding_x = 16,
                        align = "center",
                        justify = "space_between",
                    }, {
                        ui.row({ align = "center", gap = 10 }, {
                            ui.stack({
                                width = 36,
                                height = 36,
                                justify = "center",
                                align = "center",
                            }, {
                                ui.icon(gem_svg, {
                                    position = "absolute",
                                    left = 0,
                                    top = 0,
                                    size = 36,
                                    color = fade(colors.secondary_container),
                                }),
                                ui.icon(shell.icon_pack.get("gallery", "broken"), {
                                    size = 18,
                                    color = fade(colors.on_secondary_container),
                                }),
                            }),
                            ui.text(shell.tr("Wallpaper Selector"), {
                                font = shell.fonts.bold,
                                font_size = 17,
                                color = fade(colors.on_surface),
                            }),
                        }),
                        center_bar,
                        ui.row({ align = "center", gap = 8 }, {
                            source_combo,
                            tool_icon_btn(shell, "ws_search_toggle", "magnifer", show_toolbar, colors, c_alpha, function()
                                show_controls_sig:set(not show_controls_sig:peek())
                                sort_menu_sig:set(false)
                                source_menu_sig:set(false)
                            end),
                        }),
                    })

                    local grid_w = sheet_w - 36
                    local grid_h = sheet_h - 16 - 56 - 12
                    local cell_gap = 10
                    local cell_w = math.floor((grid_w - (cols - 1) * cell_gap) / cols)
                    local img_w = cell_w - 12
                    local img_h = math.floor(img_w * 0.72)
                    local cell_h = img_h + 12

                    local grid_node: any
                    if is_loading and #items == 0 then
                        local skel_rows: { any } = {}
                        for r = 0, 2 do
                            local row_cards: { any } = {}
                            for c = 0, cols - 1 do
                                local idx = r * cols + c + 1
                                row_cards[#row_cards + 1] = ui.column({
                                    width = cell_w,
                                    height = cell_h,
                                    padding = 6,
                                    radius = rounding.normal,
                                    background = fade(colors.layer2),
                                    align = "center",
                                }, {
                                    ui.stack({
                                        width = img_w,
                                        height = img_h,
                                        radius = rounding.small,
                                        clip = true,
                                    }, {
                                        skeleton_tile(
                                            img_w,
                                            img_h,
                                            rounding.small,
                                            idx,
                                            fade(colors.layer1),
                                            fade(colors.layer2_hover),
                                            fade(colors.on_primary_container),
                                            fade(colors.primary_container)
                                        ),
                                    }),
                                })
                            end
                            skel_rows[#skel_rows + 1] = ui.row({
                                width = "100%",
                                gap = cell_gap,
                            }, row_cards)
                        end
                        grid_node = ui.column({
                            width = "100%",
                            height = grid_h,
                            gap = cell_gap,
                        }, skel_rows)
                    elseif #items == 0 then
                        grid_node = ui.column({
                            width = "100%",
                            height = grid_h,
                            justify = "center",
                            align = "center",
                            gap = 10,
                        }, {
                            ui.icon(shell.icon_pack.get("gallery", "broken"), {
                                size = 38,
                                color = fade(colors.subtext),
                            }),
                            ui.text("No wallpapers found", {
                                font = shell.fonts.medium,
                                font_size = 14,
                                color = fade(colors.subtext),
                            }),
                        })
                    else
                        local rows: { any } = {}
                        local i = 1
                        while i <= #items do
                            local row_cards: { any } = {}
                            for c = 0, cols - 1 do
                                local idx = i + c
                                local item = items[idx]
                                if item ~= nil then
                                    local card_key = "ws_card_" .. tostring(idx) .. "_" .. item.name
                                    local inter = ui.interaction(card_key)
                                    local is_current = (src == "local" and item.path == cur_wall)
                                    local is_selected = (sel_idx == idx)
                                    local is_dl = (downloading ~= nil and downloading == (item.online_id or item.name))

                                    local card_bg = if is_current or is_selected
                                        then colors.primary_container
                                        elseif inter.pressed then colors.layer2_active
                                        elseif inter.hovered then colors.layer2_hover
                                        else colors.layer2
                                    local label_col = if is_current or is_selected
                                        then colors.on_primary_container
                                        else colors.on_surface_variant

                                    local preview_node: any
                                    if item.is_dir then
                                        preview_node = ui.column({
                                            width = img_w,
                                            height = img_h,
                                            radius = rounding.small,
                                            background = fade(colors.layer1),
                                            justify = "center",
                                            align = "center",
                                            gap = 6,
                                        }, {
                                            ui.icon(shell.icon_pack.get("folder-2", "broken"), {
                                                size = 44,
                                                color = fade(colors.primary),
                                            }),
                                            ui.text(truncate_utf8(item.name, 22), {
                                                font = shell.fonts.main,
                                                font_size = 12,
                                                color = fade(label_col),
                                            }),
                                        })
                                    else
                                        local img_src: string? = nil
                                        if item.thumb ~= nil and item.thumb:sub(1, 1) == "/" then
                                            img_src = item.thumb
                                        end

                                        local thumb_layers: { any } = {}
                                        local fallback_tile = skeleton_tile(
                                            img_w,
                                            img_h,
                                            rounding.small,
                                            idx,
                                            fade(colors.layer1),
                                            fade(colors.layer2_hover),
                                            fade(colors.on_primary_container),
                                            fade(colors.primary_container)
                                        )
                                        if img_src ~= nil then
                                            thumb_layers[#thumb_layers + 1] = ui.image(img_src, {
                                                position = "absolute",
                                                left = 0,
                                                top = 0,
                                                width = img_w,
                                                height = img_h,
                                                radius = rounding.small,
                                                fit = "cover",
                                                tint = { 255, 255, 255, math.floor(255 * c_alpha) },
                                            }, fallback_tile)
                                        else
                                            thumb_layers[#thumb_layers + 1] = fallback_tile
                                        end

                                        if is_current then
                                            thumb_layers[#thumb_layers + 1] = ui.box({
                                                position = "absolute",
                                                right = 6,
                                                top = 6,
                                                width = 24,
                                                height = 24,
                                                radius = 12,
                                                background = fade(colors.primary),
                                                justify = "center",
                                                align = "center",
                                            }, {
                                                ui.icon(shell.icon_pack.get("check-circle", "broken"), {
                                                    size = 15,
                                                    color = fade(colors.on_primary),
                                                }),
                                            })
                                        elseif is_dl then
                                            thumb_layers[#thumb_layers + 1] = ui.box({
                                                position = "absolute",
                                                left = 0,
                                                top = 0,
                                                width = img_w,
                                                height = img_h,
                                                radius = rounding.small,
                                                background = shell.color_utils.apply_alpha(colors.layer0_base, c_alpha * 0.65),
                                                justify = "center",
                                                align = "center",
                                            }, {
                                                ui.column({ align = "center", gap = 6, opacity = c_alpha }, {
                                                    m3e.loading_indicator({
                                                        key = "ws_dl_ind",
                                                        size = 36,
                                                        contained = true,
                                                    }),
                                                    ui.text("Downloading...", {
                                                        font = shell.fonts.medium,
                                                        font_size = 12,
                                                        color = colors.on_surface,
                                                    }),
                                                }),
                                            })
                                        end

                                        preview_node = ui.stack({
                                            width = img_w,
                                            height = img_h,
                                            radius = rounding.small,
                                            clip = true,
                                        }, thumb_layers)
                                    end

                                    row_cards[#row_cards + 1] = ui.column({
                                        key = card_key,
                                        width = cell_w,
                                        height = cell_h,
                                        padding = 6,
                                        radius = rounding.normal,
                                        background = fade(card_bg),
                                        border_width = if is_current or is_selected then 2 else 0,
                                        border_color = if is_current or is_selected then fade(colors.primary) else nil,
                                        align = "center",
                                        cursor = "pointer",
                                        on_click = function()
                                            selected_idx_sig:set(idx)
                                            activate_item(item)
                                        end,
                                    }, {
                                        preview_node,
                                    })
                                else
                                    row_cards[#row_cards + 1] = ui.box({ width = cell_w, height = cell_h })
                                end
                            end
                            rows[#rows + 1] = ui.row({
                                width = "100%",
                                gap = cell_gap,
                            }, row_cards)
                            i += cols
                        end

                        -- bottom spacer so last row clears the floating toolbar
                        rows[#rows + 1] = ui.box({ width = "100%", height = 64 })

                        local scroll_key = if src == "local"
                            then "ws_grid_scroll_local_" .. cur_dir
                            else "ws_grid_scroll_" .. src .. "_p" .. tostring(wp.online_page:get())
                        grid_node = ui.scroll({
                            key = scroll_key,
                            width = "100%",
                            height = grid_h,
                            gap = cell_gap,
                        }, rows)
                    end

                    local toolbar_y = ui.spring(
                        "ws_tb_y",
                        if show_toolbar then 0.0 else 28.0,
                        shell.appearance.motion.fast_spatial
                    )
                    local toolbar_a = ui.spring(
                        "ws_tb_a",
                        if show_toolbar then 1.0 else 0.0,
                        shell.appearance.motion.fast_effects
                    )

                    local grid_layers: { any } = { grid_node }

                    if sort_open and src == "local" then
                        local sort_rows: { any } = {
                            ui.text("Sort wallpapers", {
                                font = shell.fonts.medium,
                                font_size = 12,
                                color = fade(colors.subtext),
                                margin_left = 10,
                                margin_top = 4,
                                margin_bottom = 2,
                            }),
                        }
                        for _, opt in ipairs(SORT_OPTIONS) do
                            local okey = "ws_sort_" .. opt.id
                            local ointer = ui.interaction(okey)
                            local active = (sort_mode == opt.id)
                            local obg = if active
                                then colors.secondary_container
                                elseif ointer.hovered then colors.layer2_hover
                                else nil
                            local ofg = if active then colors.on_secondary_container else colors.on_layer1
                            sort_rows[#sort_rows + 1] = ui.row({
                                key = okey,
                                width = 224,
                                height = 32,
                                padding_x = 10,
                                radius = rounding.small,
                                background = if obg ~= nil then fade(obg) else nil,
                                align = "center",
                                gap = 8,
                                cursor = "pointer",
                                on_click = function()
                                    wp.set_sort_mode(opt.id)
                                    sort_menu_sig:set(false)
                                end,
                            }, {
                                ui.icon(shell.icon_pack.get(opt.icon, "broken"), {
                                    size = 16,
                                    color = fade(ofg),
                                }),
                                ui.text(opt.label, {
                                    flex = 1,
                                    font = shell.fonts.main,
                                    font_size = 13,
                                    color = fade(ofg),
                                }),
                                if active then ui.icon(shell.icon_pack.get("check-circle", "broken"), {
                                    size = 15,
                                    color = fade(colors.primary),
                                }) else nil,
                            })
                        end

                        grid_layers[#grid_layers + 1] = ui.column({
                            position = "absolute",
                            bottom = 68,
                            left = math.floor((grid_w - 244) / 2),
                            width = 244,
                            padding = 8,
                            gap = 3,
                            radius = rounding.normal,
                            background = fade(colors.layer2),
                            border_width = 1,
                            border_color = fade(colors.layer0_border),
                            shadow = {
                                blur = 16,
                                offset_y = 6,
                                color = { 0, 0, 0, math.floor(110 * c_alpha) },
                            },
                            cursor = "default",
                            on_click = function() end,
                        }, sort_rows)
                    end

                    local tb_alpha = math.clamp(toolbar_a * c_alpha, 0, 1)
                    if tb_alpha > 0.02 then
                        local function tbfade(c: { number }): { number }
                            return shell.color_utils.apply_alpha(c, tb_alpha)
                        end
                        local search_placeholder = if src == "local"
                            then "Search wallpapers..."
                            elseif src == "konachan" then "Search Konachan tags (Enter)..."
                            elseif src == "blapples" then "Search Blapples..."
                            elseif src == "naive" then "Search NA-ive..."
                            else "Search Wallhaven (Enter)..."

                        local search_box = m3e.search_bar({
                            key = "ws_search_bar",
                            width = 240,
                            height = 36,
                            radius = 18,
                            padding_x = 12,
                            gap = 8,
                            background = colors.layer2,
                            opacity = tb_alpha,
                            font = shell.fonts.main,
                            font_size = 13,
                            leading_icon = shell.icon_pack.get("magnifer", "broken"),
                            icon_size = 15,
                            value = search_text,
                            placeholder = search_placeholder,
                            auto_focus = false,
                            on_change = function(next_val: string)
                                if src == "local" then
                                    wp.set_search(next_val)
                                else
                                    wp.online_query:set(next_val)
                                    if next_val == "" then
                                        wp.fetch_online(src, true)
                                    end
                                end
                            end,
                            on_submit = function()
                                if src ~= "local" then
                                    wp.fetch_online(src, true)
                                else
                                    local idx = selected_idx_sig:peek()
                                    if idx >= 1 and idx <= #items then
                                        activate_item(items[idx])
                                    elseif #items > 0 then
                                        activate_item(items[1])
                                    end
                                end
                            end,
                            on_escape = function()
                                ui.focus(nil)
                            end,
                        })

                        local tb_items: { any } = {}
                        if src == "local" then
                            if cur_dir ~= "/" then
                                tb_items[#tb_items + 1] = tool_icon_btn(shell, "ws_tb_up", "alt-arrow-up", false, colors, tb_alpha, function()
                                    wp.navigate_up()
                                    selected_idx_sig:set(0)
                                end)
                            end
                            tb_items[#tb_items + 1] = tool_icon_btn(shell, "ws_tb_rand", "shuffle", false, colors, tb_alpha, function()
                                wp.random()
                            end)
                            tb_items[#tb_items + 1] = tool_icon_btn(shell, "ws_tb_thumbs", "refresh", false, colors, tb_alpha, function()
                                wp.scan()
                            end)
                            tb_items[#tb_items + 1] = tool_icon_btn(shell, "ws_tb_sort", "sort-by-time", sort_open, colors, tb_alpha, function()
                                sort_menu_sig:set(not sort_menu_sig:peek())
                            end)
                            tb_items[#tb_items + 1] = search_box
                        else
                            tb_items[#tb_items + 1] = search_box
                            tb_items[#tb_items + 1] = tool_icon_btn(shell, "ws_tb_prev", "alt-arrow-left", false, colors, tb_alpha, function()
                                local p = math.max(1, wp.online_page:peek() - 1)
                                wp.online_page:set(p)
                                wp.fetch_online(src, false)
                            end)
                            tb_items[#tb_items + 1] = ui.text(tostring(wp.online_page:get()), {
                                font = shell.fonts.numbers,
                                font_size = 13,
                                color = tbfade(colors.on_surface_variant),
                                margin_x = 4,
                            })
                            tb_items[#tb_items + 1] = tool_icon_btn(shell, "ws_tb_next", "alt-arrow-right", false, colors, tb_alpha, function()
                                wp.online_page:set(wp.online_page:peek() + 1)
                                wp.fetch_online(src, false)
                            end)
                            tb_items[#tb_items + 1] = tool_icon_btn(shell, "ws_tb_reload", "refresh", false, colors, tb_alpha, function()
                                wp.fetch_online(src, true)
                            end)
                        end

                        grid_layers[#grid_layers + 1] = ui.row({
                            position = "absolute",
                            bottom = math.floor(12 - toolbar_y + 0.5),
                            left = 0,
                            right = 0,
                            justify = "center",
                            align = "center",
                            gap = 8,
                        }, {
                            ui.row({
                                padding = 5,
                                gap = 4,
                                radius = 999,
                                background = tbfade(colors.layer1),
                                border_width = 1,
                                border_color = tbfade(colors.layer0_border),
                                align = "center",
                                shadow = {
                                    blur = 14,
                                    offset_y = 4,
                                    color = { 0, 0, 0, math.floor(95 * tb_alpha) },
                                },
                                cursor = "default",
                                on_click = function() end,
                            }, tb_items),
                            ui.box({ opacity = tb_alpha }, {
                                m3e.fab({
                                    key = "ws_fab_close",
                                    size = "s",
                                    variant = "primary",
                                    icon = shell.icon_pack.get("close-circle", "broken"),
                                    on_click = function()
                                        shell.states.wallpaper_selector_open:set(false)
                                    end,
                                }),
                            }),
                        })
                    end

                    local grid_region = ui.stack({
                        width = grid_w,
                        height = grid_h,
                        margin_x = 10,
                        clip = true,
                    }, grid_layers)

                    local inner_layers: { any } = {
                        ui.column({
                            width = sheet_w - 16,
                            height = sheet_h - 16,
                            radius = sheet_r - 4,
                            background = fade(colors.layer1),
                            margin_top = -shift_px,
                            clip = true,
                        }, {
                            header,
                            grid_region,
                        }),
                    }

                    if source_open then
                        local menu_rows: { any } = {}
                        for _, sopt in ipairs(SOURCES) do
                            local mkey = "ws_src_item_" .. sopt.id
                            local minter = ui.interaction(mkey)
                            local active = (src == sopt.id)
                            local mbg = if active
                                then colors.secondary_container
                                elseif minter.hovered then colors.layer2_hover
                                else nil
                            local mfg = if active then colors.on_secondary_container else colors.on_layer1
                            menu_rows[#menu_rows + 1] = ui.row({
                                key = mkey,
                                width = 160,
                                height = 34,
                                padding_x = 12,
                                radius = rounding.small,
                                background = if mbg ~= nil then fade(mbg) else nil,
                                align = "center",
                                justify = "space_between",
                                cursor = "pointer",
                                on_click = function()
                                    source_sig:set(sopt.id)
                                    source_menu_sig:set(false)
                                    sort_menu_sig:set(false)
                                    selected_idx_sig:set(0)
                                    wp.online_color:set("")
                                    if sopt.id ~= "local" then
                                        wp.fetch_online(sopt.id, true)
                                    end
                                end,
                            }, {
                                ui.text(sopt.label, {
                                    font = shell.fonts.medium,
                                    font_size = 13,
                                    color = fade(mfg),
                                }),
                                if active then ui.icon(shell.icon_pack.get("check-circle", "broken"), {
                                    size = 15,
                                    color = fade(colors.primary),
                                }) else nil,
                            })
                        end

                        inner_layers[#inner_layers + 1] = ui.column({
                            position = "absolute",
                            top = 54,
                            right = 60,
                            width = 176,
                            padding = 6,
                            gap = 2,
                            radius = rounding.normal,
                            background = fade(colors.layer2),
                            border_width = 1,
                            border_color = fade(colors.layer0_border),
                            shadow = {
                                blur = 16,
                                offset_y = 6,
                                color = { 0, 0, 0, math.floor(110 * c_alpha) },
                            },
                            cursor = "default",
                            on_click = function() end,
                        }, menu_rows)
                    end

                    local inner_content: any = nil
                    if c_alpha > 0.01 then
                        inner_content = ui.stack({
                            width = sheet_w - 16,
                            height = sheet_h - 16,
                        }, inner_layers)
                    end

                    local sheet = ui.box({
                        key = "ws_sheet_card",
                        width = cur_w,
                        height = cur_h,
                        padding = 8,
                        radius = sheet_r,
                        background = shell.color_utils.apply_alpha(colors.ui_background, alpha),
                        border_width = 1,
                        border_color = shell.color_utils.apply_alpha(colors.layer0_border, alpha * 0.45),
                        clip = true,
                        justify = "center",
                        align = "center",
                        shadow = {
                            blur = 22,
                            offset_y = 8,
                            color = { 0, 0, 0, math.floor(130 * alpha) },
                        },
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
                            shell.states.wallpaper_selector_open:set(false)
                        end,
                    }, sheet)
                end)

                win:on("dismiss", function()
                    shell.states.wallpaper_selector_open:set(false)
                end)

                win:on("key", function(name: string, _text: string?, mods: any)
                    local ctrl = mods ~= nil and mods.ctrl == true
                    local alt = mods ~= nil and mods.alt == true
                    local src = source_sig:peek()
                    local items = if src == "local" then wp.items:peek() else wp.online_items:peek()
                    local cols = math.clamp(math.floor(tonumber(shell.config.options:peek().wallpaper_selector.columns) or 4), 2, 6)

                    if name == "Escape" then
                        if sort_menu_sig:peek() or source_menu_sig:peek() then
                            sort_menu_sig:set(false)
                            source_menu_sig:set(false)
                        else
                            shell.states.wallpaper_selector_open:set(false)
                        end
                    elseif ctrl and (name == "f" or name == "F") then
                        local next_show = not show_controls_sig:peek()
                        show_controls_sig:set(next_show)
                        sort_menu_sig:set(false)
                        if next_show then
                            ui.focus("ws_search_bar")
                        end
                    elseif alt and name == "Up" and src == "local" then
                        wp.navigate_up()
                        selected_idx_sig:set(0)
                    elseif name == "Return" or name == "KP_Enter" then
                        local idx = selected_idx_sig:peek()
                        if idx >= 1 and idx <= #items then
                            activate_item(items[idx])
                        elseif src ~= "local" then
                            wp.fetch_online(src, true)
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
                end)

                launch_timer = cancel_t(launch_timer)
                launch_timer = time.after(16, function()
                    launch_timer = nil
                    if shell.states.wallpaper_selector_open:get() then
                        start_open_sequence()
                    end
                end)
            end

            local stop_effect = state.effect(function()
                local want = shell.states.wallpaper_selector_open:get()
                if want then
                    open_win()
                else
                    launch_timer = cancel_t(launch_timer)
                    content_timer = cancel_t(content_timer)
                    content_sig:set(false)
                    open_sig:set(false)
                    sort_menu_sig:set(false)
                    source_menu_sig:set(false)
                    destroy_timer = cancel_t(destroy_timer)
                    destroy_timer = time.after(260, function()
                        destroy_timer = nil
                        if not shell.states.wallpaper_selector_open:get() then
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

return wallpaper_selector
