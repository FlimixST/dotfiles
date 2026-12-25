--!strict

local fs = require("@hati/fs")
local m3e = require("@hati/m3e")
local ui = require("@hati/ui")

local config = require("../../config")
local paths = require("../../lib/paths")
local wallpapers = require("../../services/wallpapers")
local theme = require("../../theme")
local fonts = require("../../theme/fonts")
local icons = require("../../theme/icons")
local shaped_badge = require("../../ui/shaped_badge")

export type QuickDir = {
    icon: string,
    name: string,
    path: string,
}

export type HeaderProps = {
    source: string,
    cur_dir: string,
    item_count: number,
    quick_dirs: { QuickDir },
    show_toolbar: boolean,
    source_open: boolean,
    alpha: number,
    colors: theme.Palette,
    on_select_dir: (path: string) -> (),
    on_toggle_source_menu: () -> (),
    on_toggle_toolbar: () -> (),
}

export type SourceMenuProps = {
    source: string,
    alpha: number,
    colors: theme.Palette,
    on_select_source: (id: string) -> (),
}

type SwatchSpec = {
    hex: string,
    name: string,
    rgb: theme.RGBA,
}

type SourceSpec = {
    id: string,
    label: string,
}

local WALLHAVEN_COLORS: { SwatchSpec } = {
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

local STREAM_COLORS: { SwatchSpec } = {
    { hex = "", name = "All", rgb = { 180, 180, 180, 255 } },
    { hex = "red", name = "Red", rgb = { 224, 72, 62, 255 } },
    { hex = "orange", name = "Orange", rgb = { 224, 138, 62, 255 } },
    { hex = "yellow", name = "Yellow", rgb = { 224, 201, 62, 255 } },
    { hex = "green", name = "Green", rgb = { 108, 191, 92, 255 } },
    { hex = "blue", name = "Blue", rgb = { 76, 127, 224, 255 } },
    { hex = "purple", name = "Purple", rgb = { 138, 92, 224, 255 } },
}

local SOURCES: { SourceSpec } = {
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

local header = {}

function header.build_quick_dirs(): { QuickDir }
    local list: { QuickDir } = {
        { icon = "wallpaper", name = "Wallpapers", path = paths.wallpapers },
    }
    local random_dir = paths.pictures .. "/Random"
    if fs.exists(random_dir) then
        list[#list + 1] = {
            icon = "shuffle",
            name = "Random",
            path = random_dir,
        }
    end
    list[#list + 1] = {
        icon = "home",
        name = "Home",
        path = paths.home,
    }
    local custom_dir = config.wallpaper_selector.directory
    if custom_dir ~= "" and custom_dir ~= paths.wallpapers and fs.exists(custom_dir) then
        local base = custom_dir:match("([^/]+)/*$") or "Custom"
        list[#list + 1] = {
            icon = "folder",
            name = base,
            path = custom_dir,
        }
    end
    return list
end

function header.render(props: HeaderProps): ui.Node
    local colors = props.colors
    local alpha = props.alpha
    local src = props.source

    local function fade(col: theme.RGBA): theme.RGBA
        return ui.with_alpha(col, alpha)
    end

    local center_bar: ui.Node
    if src == "local" then
        local dir_btns: { ui.Node } = {}
        for _, qd in ipairs(props.quick_dirs) do
            local dkey = "ws_qdir_" .. qd.name
            local dinter = ui.interaction(dkey)
            local active = props.cur_dir == qd.path
            local dbg: theme.RGBA? = if active
                then colors.secondary_container
                elseif dinter.pressed then colors.layer2_active
                elseif dinter.hovered then colors.layer2_hover
                else nil
            local dfg = if active then colors.on_secondary_container else colors.on_layer1

            dir_btns[#dir_btns + 1] = ui.row({
                key = dkey,
                height = 34,
                padding_x = 12,
                radius = if active then 12 else 17,
                background = if dbg ~= nil then fade(dbg) else nil,
                align = "center",
                gap = 6,
                cursor = "pointer",
                on_click = function()
                    props.on_select_dir(qd.path)
                end,
            }, {
                icons.node(qd.icon, {
                    size = 17,
                    color = fade(dfg),
                    filled = active,
                }),
                ui.text(qd.name, {
                    font = if active then fonts.bold else fonts.medium,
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
        local active_col = wallpapers.online_color:get()
        local palette = if src == "wallhaven" then WALLHAVEN_COLORS else STREAM_COLORS
        local swatches: { ui.Node } = {}
        for _, sw in ipairs(palette) do
            local skey = "ws_col_" .. src .. "_" .. sw.name
            local selected = active_col == sw.hex
            swatches[#swatches + 1] = ui.box({
                key = skey,
                width = 24,
                height = 24,
                radius = 12,
                background = ui.with_alpha(sw.rgb, alpha),
                border_width = if selected then 2 else 0,
                border_color = if selected then fade(colors.on_surface) else nil,
                justify = "center",
                align = "center",
                cursor = "pointer",
                on_click = function()
                    local next_col = if active_col == sw.hex then "" else sw.hex
                    wallpapers.online_color:set(next_col)
                    wallpapers.fetch_online(src, true)
                end,
            }, if sw.hex == "" then {
                icons.node("palette", {
                    size = 15,
                    color = fade(colors.layer0),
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
    local combo_bg = if props.source_open
        then colors.secondary_container
        elseif combo_inter.hovered then colors.layer2_hover
        else colors.layer2
    local combo_fg = if props.source_open then colors.on_secondary_container else colors.on_layer1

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
        on_click = props.on_toggle_source_menu,
    }, {
        ui.text(source_label(src), {
            font = fonts.medium,
            font_size = 13,
            color = fade(combo_fg),
        }),
        icons.node(if props.source_open then "expand_less" else "expand_more", {
            size = 18,
            color = fade(combo_fg),
        }),
    })

    local subtitle = tostring(props.item_count)
        .. (if props.item_count == 1 then " item" else " items")
        .. " - "
        .. if src == "local"
            then (props.cur_dir:match("([^/]+)/*$") or "/")
            else source_label(src)

    return ui.row({
        width = "100%",
        height = 56,
        padding_x = 16,
        align = "center",
        justify = "space_between",
    }, {
        ui.row({ align = "center", gap = 12 }, {
            shaped_badge({
                shape = "cookie_9",
                icon = "wallpaper",
                size = 42,
                icon_size = 20,
                bg = fade(colors.primary_container),
                fg = fade(colors.on_primary_container),
            }),
            ui.column({ justify = "center", gap = 1 }, {
                ui.text("Wallpapers", {
                    font = fonts.bold,
                    font_size = 17,
                    color = fade(colors.on_surface),
                }),
                ui.text(subtitle, {
                    font = fonts.main,
                    font_size = 12,
                    color = fade(colors.on_surface_variant),
                }),
            }),
        }),
        center_bar,
        ui.row({ align = "center", gap = 8 }, {
            source_combo,
            ui.box({ opacity = alpha }, {
                m3e.icon_button({
                    key = "ws_search_toggle",
                    glyph = icons.glyph("search"),
                    font = icons.font(),
                    size = 36,
                    icon_size = 23,
                    variant = if props.show_toolbar then "tonal" else "standard",
                    selected = props.show_toolbar,
                    on_click = props.on_toggle_toolbar,
                }),
            }),
        }),
    })
end

function header.render_source_menu(props: SourceMenuProps): ui.Node
    local colors = props.colors
    local rounding = theme.rounding
    local alpha = props.alpha

    local function fade(col: theme.RGBA): theme.RGBA
        return ui.with_alpha(col, alpha)
    end

    local menu_rows: { ui.Node } = {}
    for _, sopt in ipairs(SOURCES) do
        local mkey = "ws_src_item_" .. sopt.id
        local minter = ui.interaction(mkey)
        local active = props.source == sopt.id
        local mbg: theme.RGBA? = if active
            then colors.secondary_container
            elseif minter.hovered then colors.layer2_hover
            else nil
        local mfg = if active then colors.on_secondary_container else colors.on_layer1

        local row_children: { ui.Node } = {
            ui.text(sopt.label, {
                font = fonts.medium,
                font_size = 13,
                color = fade(mfg),
            }),
        }
        if active then
            row_children[#row_children + 1] = icons.node("check_circle", {
                size = 16,
                color = fade(colors.primary),
                filled = true,
            })
        end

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
                props.on_select_source(sopt.id)
            end,
        }, row_children)
    end

    return ui.column({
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
        shadow = theme.shadow(3, alpha),
        cursor = "default",
        on_click = function() end,
    }, menu_rows)
end

return header
