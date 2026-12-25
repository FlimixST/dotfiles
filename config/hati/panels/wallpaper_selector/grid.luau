--!strict

local m3e = require("@hati/m3e")
local ui = require("@hati/ui")

local text = require("../../lib/text")
local wallpapers = require("../../services/wallpapers")
local theme = require("../../theme")
local fonts = require("../../theme/fonts")
local icons = require("../../theme/icons")
local shaped_badge = require("../../ui/shaped_badge")

export type GridProps = {
    source: string,
    cur_dir: string,
    cur_wall: string,
    online_page: number,
    items: { wallpapers.WallpaperItem },
    is_loading: boolean,
    downloading: string?,
    selected_idx: number,
    cols: number,
    grid_w: number,
    grid_h: number,
    alpha: number,
    colors: theme.Palette,
    on_activate: (index: number, item: wallpapers.WallpaperItem) -> (),
}

type GridRow = {
    start_idx: number,
}

local CELL_GAP = 10

local function static_placeholder(w: number, h: number, radius: number, bg: theme.RGBA, icon_col: theme.RGBA): ui.Node
    return ui.box({
        position = "absolute",
        left = 0,
        top = 0,
        width = w,
        height = h,
        radius = radius,
        background = bg,
        justify = "center",
        align = "center",
    }, {
        icons.node("image", {
            size = 28,
            color = icon_col,
        }),
    })
end

local function render_grid(props: GridProps): ui.Node
    local colors = props.colors
    local rounding = theme.rounding
    local alpha = props.alpha
    local cols = props.cols
    local items = props.items

    local function fade(col: theme.RGBA): theme.RGBA
        return ui.with_alpha(col, alpha)
    end

    local cell_w = math.floor((props.grid_w - (cols - 1) * CELL_GAP) / cols)
    local img_w = cell_w - 12
    local img_h = math.floor(img_w * 0.72)
    local cell_h = img_h + 12

    if props.is_loading and #items == 0 then
        local skel_rows: { ui.Node } = {}
        for r = 0, 2 do
            local row_cards: { ui.Node } = {}
            for c = 0, cols - 1 do
                local idx = r * cols + c + 1
                row_cards[#row_cards + 1] = ui.column({
                    width = cell_w,
                    height = cell_h,
                    padding = 6,
                    radius = 20,
                    background = fade(colors.layer2),
                    align = "center",
                }, {
                    ui.box({
                        width = img_w,
                        height = img_h,
                        radius = 15,
                        background = fade(colors.layer1),
                        justify = "center",
                        align = "center",
                    }, {
                        m3e.loading_indicator({
                            key = "ws_skel_ind_" .. tostring(idx),
                            size = 34,
                            contained = true,
                            color = fade(colors.on_primary_container),
                            background = fade(colors.primary_container),
                        }),
                    }),
                })
            end
            skel_rows[#skel_rows + 1] = ui.row({
                width = "100%",
                gap = CELL_GAP,
            }, row_cards)
        end
        return ui.column({
            width = "100%",
            height = props.grid_h,
            gap = CELL_GAP,
        }, skel_rows)
    end

    if #items == 0 then
        return ui.column({
            width = "100%",
            height = props.grid_h,
            justify = "center",
            align = "center",
            gap = 12,
        }, {
            shaped_badge({
                shape = "ghostish",
                icon = "image",
                size = 76,
                icon_size = 34,
                bg = fade(colors.secondary_container),
                fg = fade(colors.on_secondary_container),
            }),
            ui.text("No wallpapers found", {
                font = fonts.medium,
                font_size = 14,
                color = fade(colors.on_surface_variant),
            }),
        })
    end

    local row_entries: { GridRow } = {}
    local idx_cursor = 1
    while idx_cursor <= #items do
        row_entries[#row_entries + 1] = { start_idx = idx_cursor }
        idx_cursor += cols
    end

    local scroll_key = if props.source == "local"
        then "ws_grid_scroll_local_" .. props.cur_dir
        else "ws_grid_scroll_" .. props.source .. "_p" .. tostring(props.online_page)

    local selected_row: number? = nil
    if props.selected_idx >= 1 and props.selected_idx <= #items then
        selected_row = math.floor((props.selected_idx - 1) / cols) + 1
    end

    local placeholder_bg = fade(colors.layer1)
    local placeholder_icon_col = ui.with_alpha(colors.subtext, alpha * 0.45)

    return ui.virtual_list({
        key = scroll_key,
        items = row_entries,
        item_height = cell_h,
        gap = CELL_GAP,
        overscan = 2,
        width = "100%",
        height = props.grid_h,
        padding_bottom = 68,
        selected_index = selected_row,
        render_item = function(row_entry: GridRow, _row_idx: number): ui.Node?
            local row_cards: { ui.Node } = {}
            for c = 0, cols - 1 do
                local idx = row_entry.start_idx + c
                local item = items[idx]
                if item ~= nil then
                    local card_key = "ws_card_" .. tostring(idx) .. "_" .. item.name
                    local inter = ui.interaction(card_key)
                    local is_current = props.source == "local" and item.path == props.cur_wall
                    local is_selected = props.selected_idx == idx
                    local is_dl = props.downloading ~= nil
                        and props.downloading == (item.online_id or item.name)

                    local card_bg = if is_current or is_selected
                        then colors.primary_container
                        elseif inter.pressed then colors.layer2_active
                        elseif inter.hovered then colors.layer2_hover
                        else colors.layer2
                    local label_col = if is_current or is_selected
                        then colors.on_primary_container
                        else colors.on_surface_variant

                    local preview_node: ui.Node
                    if item.is_dir then
                        preview_node = ui.column({
                            width = img_w,
                            height = img_h,
                            radius = 15,
                            background = fade(colors.primary_container),
                            justify = "center",
                            align = "center",
                            gap = 8,
                        }, {
                            shaped_badge({
                                shape = "cookie_9",
                                icon = "folder",
                                size = 58,
                                icon_size = 26,
                                bg = ui.with_alpha(colors.primary, alpha * 0.22),
                                fg = fade(colors.on_primary_container),
                            }),
                            ui.text(text.truncate_utf8(item.name, 22), {
                                font = fonts.bold,
                                font_size = 12,
                                color = fade(colors.on_primary_container),
                            }),
                        })
                    else
                        local img_src: string? = nil
                        if item.thumb ~= nil and item.thumb:sub(1, 1) == "/" then
                            img_src = item.thumb
                        end

                        local fallback_tile = static_placeholder(
                            img_w,
                            img_h,
                            15,
                            placeholder_bg,
                            placeholder_icon_col
                        )
                        local thumb_layers: { ui.Node } = {}
                        if img_src ~= nil then
                            thumb_layers[#thumb_layers + 1] = ui.image(img_src, {
                                position = "absolute",
                                left = 0,
                                top = 0,
                                width = img_w,
                                height = img_h,
                                radius = 15,
                                fit = "cover",
                                tint = { 255, 255, 255, math.floor(255 * alpha) },
                            }, fallback_tile)
                        else
                            thumb_layers[#thumb_layers + 1] = fallback_tile
                        end

                        if is_current then
                            thumb_layers[#thumb_layers + 1] = ui.box({
                                position = "absolute",
                                right = 6,
                                top = 6,
                            }, {
                                shaped_badge({
                                    shape = "sunny",
                                    icon = "check_circle",
                                    filled = true,
                                    size = 30,
                                    icon_size = 16,
                                    bg = fade(colors.primary),
                                    fg = fade(colors.on_primary),
                                }),
                            })
                        elseif is_dl then
                            thumb_layers[#thumb_layers + 1] = ui.box({
                                position = "absolute",
                                left = 0,
                                top = 0,
                                width = img_w,
                                height = img_h,
                                radius = 15,
                                background = ui.with_alpha(colors.layer0, alpha * 0.65),
                                justify = "center",
                                align = "center",
                            }, {
                                ui.column({ align = "center", gap = 6, opacity = alpha }, {
                                    m3e.loading_indicator({
                                        key = "ws_dl_ind",
                                        size = 36,
                                        contained = true,
                                    }),
                                    ui.text("Downloading...", {
                                        font = fonts.medium,
                                        font_size = 12,
                                        color = colors.on_surface,
                                    }),
                                }),
                            })
                        end

                        preview_node = ui.stack({
                            width = img_w,
                            height = img_h,
                            radius = 15,
                            clip = true,
                        }, thumb_layers)
                    end

                    row_cards[#row_cards + 1] = ui.column({
                        key = card_key,
                        width = cell_w,
                        height = cell_h,
                        padding = 6,
                        radius = 20,
                        background = fade(card_bg),
                        border_width = if is_current or is_selected then 2 else 0,
                        border_color = if is_current or is_selected then fade(colors.primary) else nil,
                        align = "center",
                        cursor = "pointer",
                        on_click = function()
                            props.on_activate(idx, item)
                        end,
                    }, {
                        preview_node,
                    })
                else
                    row_cards[#row_cards + 1] = ui.box({ width = cell_w, height = cell_h })
                end
            end

            return ui.row({
                width = "100%",
                gap = CELL_GAP,
            }, row_cards)
        end,
    })
end

return render_grid
