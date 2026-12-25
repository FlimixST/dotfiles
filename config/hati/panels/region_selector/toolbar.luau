--!strict

local m3e = require("@hati/m3e")
local ui = require("@hati/ui")

local theme = require("../../theme")
local fonts = require("../../theme/fonts")
local icons = require("../../theme/icons")
local shaped_badge = require("../../ui/shaped_badge")
local tools = require("./tools")

export type ToolbarOpts = {
    colors: theme.Palette,
    screen_w: number,
    screen_h: number,
    sx: number,
    sy: number,
    sw: number,
    sh: number,
    tool: string,
    color_idx: number,
    size_idx: number,
    can_undo: boolean,
    can_redo: boolean,
    on_select_tool: (id: string) -> (),
    on_undo: () -> (),
    on_redo: () -> (),
    on_copy: () -> (),
    on_save: () -> (),
    on_lens: () -> (),
    on_close: () -> (),
    on_select_color: (idx: number) -> (),
    on_select_size: (idx: number) -> (),
}

local toolbar = {}

local function keycap(label: string, bg: theme.RGBA, fg: theme.RGBA): ui.Node
    return ui.box({
        height = 22,
        padding_x = 8,
        radius = 999,
        background = bg,
        justify = "center",
        align = "center",
    }, {
        ui.text(label, {
            font = fonts.bold,
            font_size = 11,
            color = fg,
        }),
    })
end

local function tb_icon_btn(
    key: string,
    icon_name: string,
    selected: boolean,
    disabled: boolean,
    on_click: () -> ()
): (ui.Node, boolean)
    local hovered = if disabled then false else ui.interaction(key).hovered
    local node = m3e.icon_button({
        key = key,
        glyph = icons.glyph(icon_name),
        font = icons.font(selected),
        size = 38,
        icon_size = 24,
        variant = if selected then "tonal" else "standard",
        selected = selected,
        disabled = disabled,
        on_click = on_click,
    })
    return node, hovered
end

function toolbar.render_hint(colors: theme.Palette): ui.Node
    local chip_bg = ui.with_alpha(colors.on_primary_container, 0.14)
    local ink = colors.on_primary_container
    local ink_sub = ui.with_alpha(colors.on_primary_container, 0.80)

    return ui.row({
        position = "absolute",
        top = 24,
        left = 0,
        right = 0,
        justify = "center",
    }, {
        ui.row({
            height = 44,
            padding_left = 8,
            padding_right = 16,
            gap = 10,
            radius = 999,
            background = colors.primary_container,
            align = "center",
            shadow = theme.shadow(3),
        }, {
            shaped_badge({
                shape = "cookie_9",
                icon = "crop",
                size = 30,
                icon_size = 16,
                bg = ui.with_alpha(colors.primary, 0.24),
                fg = ink,
            }),
            ui.text("Drag to capture", {
                font = fonts.bold,
                font_size = 13,
                color = ink,
            }),
            ui.row({ gap = 6, align = "center" }, {
                keycap("Enter", chip_bg, ink),
                ui.text("Full screen", {
                    font = fonts.main,
                    font_size = 12,
                    color = ink_sub,
                }),
                keycap("Esc", chip_bg, ink),
                ui.text("Cancel", {
                    font = fonts.main,
                    font_size = 12,
                    color = ink_sub,
                }),
            }),
        }),
    })
end

function toolbar.render_size_badge(
    colors: theme.Palette,
    sx: number,
    sy: number,
    sw: number,
    sh: number,
    screen_w: number
): ui.Node
    local badge_y = if sy >= 36 then sy - 34 else sy + 10
    return ui.box({
        position = "absolute",
        left = math.clamp(math.floor(sx), 8, math.max(8, screen_w - 110)),
        top = math.floor(badge_y),
        height = 26,
        padding_x = 11,
        radius = 999,
        background = colors.secondary_container,
        justify = "center",
        align = "center",
        shadow = theme.shadow(2),
    }, {
        ui.text(string.format("%d x %d", math.floor(sw + 0.5), math.floor(sh + 0.5)), {
            font = fonts.numbers,
            font_size = 12,
            color = colors.on_secondary_container,
        }),
    })
end

function toolbar.render_text_input(
    colors: theme.Palette,
    tx: number,
    ty: number,
    tbuf: string,
    color_idx: number,
    screen_w: number,
    screen_h: number
): ui.Node
    local pal = tools.PALETTE[color_idx] or tools.PALETTE[1]
    return ui.box({
        position = "absolute",
        left = math.clamp(math.floor(tx - 4), 8, math.max(8, screen_w - 180)),
        top = math.clamp(math.floor(ty - 4), 8, math.max(8, screen_h - 48)),
        min_width = 152,
        height = 40,
        padding_x = 14,
        radius = 14,
        background = ui.with_alpha(colors.layer1, 0.94),
        border_width = 2,
        border_color = pal.rgba,
        justify = "center",
        shadow = theme.shadow(3),
    }, {
        ui.text(if tbuf ~= "" then tbuf .. "|" else "Type text (Enter)...", {
            font = fonts.bold,
            font_size = 15,
            color = if tbuf ~= "" then pal.rgba else colors.on_surface_variant,
        }),
    })
end

function toolbar.render_floating(opts: ToolbarOpts): { ui.Node }
    local colors = opts.colors
    local sx = opts.sx
    local sy = opts.sy
    local sw = opts.sw
    local sh = opts.sh
    local screen_w = opts.screen_w
    local screen_h = opts.screen_h
    local tool = opts.tool

    local nodes: { ui.Node } = {}

    -- Layout: [Tools + Undo/Redo pill] (gap 8) [Save/Lens/Close pill] (gap 8) [Copy FAB]
    local tools_pill_w = 14 + 9 * 40 + 13 + 2 * 40
    local acts_pill_w = 14 + 3 * 40
    local fab_w = 48
    local total_w = tools_pill_w + 8 + acts_pill_w + 8 + fab_w
    local tb_h = 52

    local fits_below = (sy + sh + 14 + tb_h) <= (screen_h - 8)
    local tb_x = math.clamp(math.floor(sx + sw * 0.5 - total_w * 0.5), 8, math.max(8, screen_w - total_w - 8))
    local tb_y = if fits_below
        then math.floor(sy + sh + 14)
        elseif sy - 14 - tb_h >= 8 then math.floor(sy - 14 - tb_h)
        else math.max(8, math.floor(sy + sh - tb_h - 14))

    local hovered_tip: string? = nil
    local hovered_cx = tb_x + total_w * 0.5

    local tool_nodes: { ui.Node } = {}
    local cx = tb_x + 7
    for _, t in ipairs(tools.TOOLS) do
        local bnode, is_hot = tb_icon_btn("rs_tool_" .. t.id, t.icon, tool == t.id, false, function()
            opts.on_select_tool(t.id)
        end)
        tool_nodes[#tool_nodes + 1] = bnode
        if is_hot then
            hovered_tip = t.tip
            hovered_cx = cx + 19
        end
        cx += 40
    end

    tool_nodes[#tool_nodes + 1] = ui.box({
        width = 1,
        height = 22,
        margin_x = 5,
        background = ui.with_alpha(colors.outline_variant, 0.65),
    })
    cx += 13

    local undo_node, undo_hot = tb_icon_btn("rs_undo", "undo", false, not opts.can_undo, opts.on_undo)
    tool_nodes[#tool_nodes + 1] = undo_node
    if undo_hot then
        hovered_tip = "Undo  (Ctrl+Z)"
        hovered_cx = cx + 19
    end
    cx += 40

    local redo_node, redo_hot = tb_icon_btn("rs_redo", "redo", false, not opts.can_redo, opts.on_redo)
    tool_nodes[#tool_nodes + 1] = redo_node
    if redo_hot then
        hovered_tip = "Redo  (Ctrl+Y)"
        hovered_cx = cx + 19
    end

    local act_cx = tb_x + tools_pill_w + 8 + 7
    local act_nodes: { ui.Node } = {}

    local save_node, save_hot = tb_icon_btn("rs_save", "download", false, false, opts.on_save)
    act_nodes[#act_nodes + 1] = save_node
    if save_hot then
        hovered_tip = "Copy and Save  (Ctrl+S)"
        hovered_cx = act_cx + 19
    end
    act_cx += 40

    local lens_node, lens_hot = tb_icon_btn("rs_lens", "image_search", false, false, opts.on_lens)
    act_nodes[#act_nodes + 1] = lens_node
    if lens_hot then
        hovered_tip = "Search with Google Lens"
        hovered_cx = act_cx + 19
    end
    act_cx += 40

    local close_node, close_hot = tb_icon_btn("rs_close", "close", false, false, opts.on_close)
    act_nodes[#act_nodes + 1] = close_node
    if close_hot then
        hovered_tip = "Close  (Esc)"
        hovered_cx = act_cx + 19
    end

    local copy_hot = ui.interaction("rs_copy").hovered
    if copy_hot then
        hovered_tip = "Copy  (Ctrl+C / Enter)"
        hovered_cx = tb_x + tools_pill_w + 8 + acts_pill_w + 8 + fab_w * 0.5
    end
    local copy_fab = m3e.icon_button({
        key = "rs_copy",
        glyph = icons.glyph("content_copy"),
        font = icons.font(true),
        size = 48,
        icon_size = 28,
        variant = "filled",
        shape = "square",
        selected = false,
        on_click = opts.on_copy,
    })

    nodes[#nodes + 1] = ui.row({
        position = "absolute",
        left = tb_x,
        top = tb_y,
        height = tb_h,
        gap = 8,
        align = "center",
        on_press = function() end,
    }, {
        -- TODO(hati): switch to m3e.button_group once items support glyph + font.
        ui.row({
            height = tb_h,
            padding_x = 7,
            gap = 2,
            radius = 999,
            background = colors.layer1,
            align = "center",
            shadow = theme.shadow(3),
        }, tool_nodes),
        ui.row({
            height = tb_h,
            padding_x = 7,
            gap = 2,
            radius = 999,
            background = colors.layer2,
            align = "center",
            shadow = theme.shadow(3),
        }, act_nodes),
        ui.box({
            radius = 16,
            shadow = theme.shadow(3),
        }, { copy_fab }),
    })

    if hovered_tip ~= nil then
        local tip_tw, _ = ui.measure_text(hovered_tip, 12, fonts.medium)
        local tip_w = math.floor(tip_tw + 22)
        local tip_h = 28
        local above = (tb_y - tip_h - 8) >= 8
        local tip_x = math.clamp(math.floor(hovered_cx - tip_w * 0.5), 8, math.max(8, screen_w - tip_w - 8))
        local tip_y = if above then (tb_y - tip_h - 8) else (tb_y + tb_h + 8)

        nodes[#nodes + 1] = ui.box({
            position = "absolute",
            left = tip_x,
            top = tip_y,
            width = tip_w,
            height = tip_h,
            radius = 999,
            background = colors.tooltip,
            justify = "center",
            align = "center",
            shadow = theme.shadow(2),
        }, {
            ui.text(hovered_tip, {
                font = fonts.medium,
                font_size = 12,
                color = colors.on_tooltip,
            }),
        })
    end

    if tool ~= "select" and tool ~= "blur" then
        local color_nodes: { ui.Node } = {}
        for i, pal in ipairs(tools.PALETTE) do
            local sel_c = (opts.color_idx == i)
            color_nodes[#color_nodes + 1] = ui.box({
                key = "rs_col_" .. tostring(i),
                width = 26,
                height = 26,
                radius = 13,
                background = if sel_c then ui.with_alpha(pal.rgba, 0.24) else nil,
                justify = "center",
                align = "center",
                cursor = "pointer",
                on_click = function()
                    opts.on_select_color(i)
                end,
            }, {
                ui.box({
                    width = if sel_c then 18 else 14,
                    height = if sel_c then 18 else 14,
                    radius = 9,
                    background = pal.rgba,
                    border_width = if sel_c then 2 else 0,
                    border_color = if sel_c then colors.on_surface else nil,
                }),
            })
        end

        local size_group = m3e.button_group({
            key = "rs_size_grp",
            connected = true,
            height = 30,
            selected = opts.size_idx,
            items = {
                { id = 1, label = "S" },
                { id = 2, label = "M" },
                { id = 3, label = "L" },
            },
            on_select = function(id: m3e.ItemId)
                local idx = tonumber(id)
                if idx ~= nil then
                    opts.on_select_size(idx)
                end
            end,
        })

        local st_w = 320
        local st_h = 44
        local st_x = math.clamp(math.floor(sx + sw * 0.5 - st_w * 0.5), 8, math.max(8, screen_w - st_w - 8))
        local below_main = tb_y + tb_h + 8
        local above_main = tb_y - 8 - st_h
        local st_y = if fits_below and below_main + st_h <= screen_h - 8
            then below_main
            elseif above_main >= 8 then above_main
            else math.min(screen_h - st_h - 8, below_main)

        nodes[#nodes + 1] = ui.row({
            position = "absolute",
            left = st_x,
            top = st_y,
            height = st_h,
            padding_x = 12,
            gap = 10,
            radius = 999,
            background = colors.layer2,
            align = "center",
            shadow = theme.shadow(3),
            on_press = function() end,
        }, {
            ui.row({ gap = 4, align = "center" }, color_nodes),
            size_group,
        })
    end

    return nodes
end

return toolbar
