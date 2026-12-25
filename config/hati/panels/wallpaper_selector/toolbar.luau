--!strict

local m3e = require("@hati/m3e")
local ui = require("@hati/ui")

local theme = require("../../theme")
local fonts = require("../../theme/fonts")
local icons = require("../../theme/icons")

export type SortMenuProps = {
    grid_w: number,
    sort_mode: string,
    alpha: number,
    colors: theme.Palette,
    on_select_sort: (mode: string) -> (),
}

export type ToolbarProps = {
    source: string,
    cur_dir: string,
    search_text: string,
    online_page: number,
    sort_open: boolean,
    show_toolbar: boolean,
    content_alpha: number,
    colors: theme.Palette,
    motion: m3e.MotionScheme,
    on_search_change: (value: string) -> (),
    on_search_submit: () -> (),
    on_navigate_up: () -> (),
    on_random: () -> (),
    on_refresh_local: () -> (),
    on_toggle_sort: () -> (),
    on_prev_page: () -> (),
    on_next_page: () -> (),
    on_reload_online: () -> (),
    on_close: () -> (),
}

type SortSpec = {
    id: string,
    label: string,
    icon: string,
}

local SORT_OPTIONS: { SortSpec } = {
    { id = "time", label = "Date added (newest)", icon = "schedule" },
    { id = "time_rev", label = "Date added (oldest)", icon = "schedule" },
    { id = "name", label = "Name (A to Z)", icon = "sort_by_alpha" },
    { id = "name_rev", label = "Name (Z to A)", icon = "sort_by_alpha" },
    { id = "size", label = "Size (largest)", icon = "sort" },
    { id = "size_rev", label = "Size (smallest)", icon = "sort" },
}

local function tool_icon_btn(
    key: string,
    icon_name: string,
    toggled: boolean,
    alpha: number,
    on_click: () -> ()
): ui.Node
    return ui.box({ opacity = alpha }, {
        m3e.icon_button({
            key = key,
            glyph = icons.glyph(icon_name),
            font = icons.font(),
            size = 36,
            icon_size = 23,
            variant = if toggled then "tonal" else "standard",
            selected = toggled,
            on_click = on_click,
        }),
    })
end

local toolbar = {}

function toolbar.render_sort_menu(props: SortMenuProps): ui.Node
    local colors = props.colors
    local rounding = theme.rounding
    local alpha = props.alpha

    local function fade(col: theme.RGBA): theme.RGBA
        return ui.with_alpha(col, alpha)
    end

    local sort_rows: { ui.Node } = {
        ui.text("Sort wallpapers", {
            font = fonts.medium,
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
        local active = props.sort_mode == opt.id
        local obg: theme.RGBA? = if active
            then colors.secondary_container
            elseif ointer.hovered then colors.layer2_hover
            else nil
        local ofg = if active then colors.on_secondary_container else colors.on_layer1

        local row_children: { ui.Node } = {
            icons.node(opt.icon, {
                size = 17,
                color = fade(ofg),
            }),
            ui.text(opt.label, {
                flex = 1,
                font = fonts.main,
                font_size = 13,
                color = fade(ofg),
            }),
        }
        if active then
            row_children[#row_children + 1] = icons.node("check_circle", {
                size = 16,
                color = fade(colors.primary),
                filled = true,
            })
        end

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
                props.on_select_sort(opt.id)
            end,
        }, row_children)
    end

    return ui.column({
        position = "absolute",
        bottom = 68,
        left = math.floor((props.grid_w - 244) / 2),
        width = 244,
        padding = 8,
        gap = 3,
        radius = rounding.normal,
        background = fade(colors.layer2),
        border_width = 1,
        border_color = fade(colors.layer0_border),
        shadow = theme.shadow(3, alpha),
        cursor = "default",
        on_click = function() end,
    }, sort_rows)
end

function toolbar.render(props: ToolbarProps): ui.Node?
    local toolbar_y = ui.spring(
        "ws_tb_y",
        if props.show_toolbar then 0.0 else 28.0,
        props.motion.fast_spatial
    )
    local toolbar_a = ui.spring(
        "ws_tb_a",
        if props.show_toolbar then 1.0 else 0.0,
        props.motion.fast_effects
    )
    local tb_alpha = math.clamp(toolbar_a * props.content_alpha, 0, 1)
    if tb_alpha <= 0.02 then
        return nil
    end

    local colors = props.colors
    local src = props.source

    local function tbfade(col: theme.RGBA): theme.RGBA
        return ui.with_alpha(col, tb_alpha)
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
        font = fonts.main,
        font_size = 13,
        leading = icons.node("search", {
            size = 18,
            color = tbfade(colors.on_surface_variant),
        }),
        value = props.search_text,
        placeholder = search_placeholder,
        auto_focus = false,
        on_change = props.on_search_change,
        on_submit = function(_val: string)
            props.on_search_submit()
        end,
        on_escape = function()
            ui.focus(nil)
        end,
    })

    local tb_items: { ui.Node } = {}
    if src == "local" then
        if props.cur_dir ~= "/" then
            tb_items[#tb_items + 1] = tool_icon_btn(
                "ws_tb_up",
                "expand_less",
                false,
                tb_alpha,
                props.on_navigate_up
            )
        end
        tb_items[#tb_items + 1] = tool_icon_btn("ws_tb_rand", "shuffle", false, tb_alpha, props.on_random)
        tb_items[#tb_items + 1] = tool_icon_btn(
            "ws_tb_thumbs",
            "refresh",
            false,
            tb_alpha,
            props.on_refresh_local
        )
        tb_items[#tb_items + 1] = tool_icon_btn(
            "ws_tb_sort",
            "sort",
            props.sort_open,
            tb_alpha,
            props.on_toggle_sort
        )
        tb_items[#tb_items + 1] = search_box
    else
        tb_items[#tb_items + 1] = search_box
        tb_items[#tb_items + 1] = tool_icon_btn(
            "ws_tb_prev",
            "chevron_left",
            false,
            tb_alpha,
            props.on_prev_page
        )
        tb_items[#tb_items + 1] = ui.text(tostring(props.online_page), {
            font = fonts.numbers,
            font_size = 13,
            color = tbfade(colors.on_surface_variant),
            margin_x = 4,
        })
        tb_items[#tb_items + 1] = tool_icon_btn(
            "ws_tb_next",
            "chevron_right",
            false,
            tb_alpha,
            props.on_next_page
        )
        tb_items[#tb_items + 1] = tool_icon_btn(
            "ws_tb_reload",
            "refresh",
            false,
            tb_alpha,
            props.on_reload_online
        )
    end

    return ui.row({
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
            background = tbfade(colors.layer2),
            align = "center",
            shadow = theme.shadow(3, tb_alpha),
            cursor = "default",
            on_click = function() end,
        }, tb_items),
        ui.box({ opacity = tb_alpha }, {
            m3e.icon_button({
                key = "ws_fab_close",
                size = 40,
                icon_size = 24,
                variant = "filled",
                selected = true,
                glyph = icons.glyph("close"),
                font = icons.font(),
                on_click = props.on_close,
            }),
        }),
    })
end

return toolbar
