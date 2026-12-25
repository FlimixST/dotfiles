--!strict

local m3e = require("@hati/m3e")
local ui = require("@hati/ui")

local search_mod = require("./search")

local M = {}

M.COLLAPSED_W = 370
M.EXPANDED_W = 500
M.BAR_H = 56
M.RADIUS = 28
M.ITEM_H = 48
M.CLIP_IMG_MAX_H = 140
M.ITEM_GAP = 2
M.LIST_PAD = 10
M.LIST_MAX_H = 460

local icon_cache: { [string]: string | boolean } = {}

local function resolve_app_icon(ctx: any, icon_name: string): string?
    local cached = icon_cache[icon_name]
    if cached ~= nil then
        return if type(cached) == "string" then cached else nil
    end
    local resolved = ctx.icons.resolve(icon_name)
    icon_cache[icon_name] = if resolved ~= nil then resolved else false
    return resolved
end

local function truncate(text: string, max_chars: number): string
    if #text <= max_chars then
        return text
    end
    local ok, cut = pcall(utf8.offset, text, max_chars)
    if not ok or cut == nil then
        return text:sub(1, max_chars) .. "..."
    end
    return text:sub(1, cut - 1) .. "..."
end

local function cookie_badge(
    ctx: any,
    shape_name: string,
    icon_name: string,
    colors: any,
    alpha: number
)
    local function fade(c: { number }): { number }
        return ctx.color_utils.apply_alpha(c, alpha)
    end
    local shape_svg = m3e.shapes.svg(shape_name)
    return ui.box({
        width = 40,
        height = 40,
        justify = "center",
        align = "center",
        flex_shrink = 0,
    }, {
        ui.icon(shape_svg, {
            position = "absolute",
            left = 0,
            top = 0,
            size = 40,
            color = fade(colors.secondary_container),
        }),
        ui.icon(ctx.icon_pack.get(icon_name, "broken"), {
            size = 20,
            color = fade(colors.on_secondary_container),
        }),
    })
end

export type RenderOpts = {
    ctx: any,
    colors: any,
    alpha: number,
    motion: any?,
    query: string,
    results: { search_mod.SearchResult },
    selected_idx: number,
    hover_idx: number,
    pill_w: number,
    on_set_query: (string) -> (),
    on_selected_change: (number) -> (),
    on_activate: (number) -> (),
    on_hover: (number) -> (),
    on_delete_clip: (string) -> (),
    resolve_clip_image: ((search_mod.SearchResult) -> string?)?,
    on_escape: () -> (),
    on_key: ((name: string, text: string, mods: any) -> boolean?)?,
}

function M.render(opts: RenderOpts)
    local ctx = opts.ctx
    local colors = opts.colors
    local motion = opts.motion
    local alpha = if motion ~= nil then motion.alpha else opts.alpha
    local c_alpha = if motion ~= nil then motion.content_alpha else alpha
    local shift_px = if motion ~= nil then motion.shift_px else 0
    local query = opts.query
    local results = opts.results
    local selected_idx = opts.selected_idx
    local hover_idx = opts.hover_idx
    local pill_w = opts.pill_w
    local has_query = #query > 0
    local pfx = search_mod.prefix_style(query)

    local function fade(c: { number }): { number }
        return ctx.color_utils.apply_alpha(c, alpha)
    end
    local function fade_c(c: { number }): { number }
        return ctx.color_utils.apply_alpha(c, c_alpha)
    end

    local trailing_btn: any
    if not has_query then
        trailing_btn = m3e.icon_button({
            key = "laun_btn_clip",
            icon = ctx.icon_pack.get("clipboard", "broken"),
            size = 34,
            icon_size = 19,
            variant = "standard",
            on_click = function()
                opts.on_set_query(";")
            end,
        })
    else
        trailing_btn = m3e.icon_button({
            key = "laun_btn_clear",
            icon = ctx.icon_pack.get("close-circle", "broken"),
            size = 32,
            icon_size = 18,
            variant = "standard",
            on_click = function()
                opts.on_set_query("")
            end,
        })
    end

    local bar = m3e.search_bar({
        key = "laun_input",
        width = pill_w,
        height = M.BAR_H,
        opacity = c_alpha,
        padding_x = 10,
        gap = 8,
        background = { 0, 0, 0, 0 },
        radius = 0,
        border_width = 0,
        elevation = 0,
        input_background = colors.layer2,
        input_height = 40,
        input_radius = 20,
        input_padding_x = 14,
        font = ctx.fonts.main,
        font_size = 14,
        value = query,
        placeholder = "Search, calculate or run",
        leading = cookie_badge(ctx, pfx.shape, pfx.icon, colors, 1),
        trailing = trailing_btn,
        show_clear = false,
        auto_focus = true,
        on_change = opts.on_set_query,
        on_escape = opts.on_escape,
        on_submit = function()
            if has_query and #results > 0 then
                opts.on_activate(math.clamp(selected_idx, 1, #results))
            end
        end,
        on_key = function(name: string, text: string, mods: any)
            if opts.on_key then
                local handled = opts.on_key(name, text, mods)
                if handled == true then
                    return true
                end
            end
            if #results == 0 then
                return false
            end
            if name == "Down" or (name == "Tab" and not mods.shift) then
                local nxt = if selected_idx >= #results then 1 else selected_idx + 1
                opts.on_selected_change(nxt)
                return true
            elseif name == "Up" or name == "ISO_Left_Tab" or (name == "Tab" and mods.shift) then
                local prv = if selected_idx <= 1 then #results else selected_idx - 1
                opts.on_selected_change(prv)
                return true
            end
            return false
        end,
    })

    local children: { any } = { bar }
    local target_h = M.BAR_H

    if has_query then
        children[#children + 1] = ui.box({
            width = pill_w - 2,
            height = 1,
            background = fade_c(colors.outline_variant),
            align_self = "center",
        }, {})

        local clip_max_w = math.max(120, pill_w - 156)

        local function clip_img_dims(img: search_mod.ClipImageInfo): (number, number)
            local iw = math.max(1, img.width)
            local ih = math.max(1, img.height)
            local scale = math.min(clip_max_w / iw, M.CLIP_IMG_MAX_H / ih, 1)
            return math.max(24, math.floor(iw * scale + 0.5)), math.max(24, math.floor(ih * scale + 0.5))
        end

        local function item_height_for(r: search_mod.SearchResult): number
            if r.kind == "clip" and r.clip_image ~= nil then
                local _, dh = clip_img_dims(r.clip_image)
                return 52 + dh
            end
            return M.ITEM_H
        end

        local list_h = 74
        if #results > 0 then
            local total_h = M.LIST_PAD * 2
            for i = 1, #results do
                total_h += item_height_for(results[i])
                if i < #results then
                    total_h += M.ITEM_GAP
                end
            end
            list_h = math.min(total_h, M.LIST_MAX_H)
        end
        target_h = M.BAR_H + 1 + list_h

        local function build_row(r: search_mod.SearchResult, idx: number)
            local is_sel = idx == selected_idx
            local row_key = "laun_row_" .. tostring(idx)
            local inter = ui.interaction(row_key)
            local is_hov = inter.hovered or idx == hover_idx
            local row_h = item_height_for(r)

            local bg: { number }? = nil
            if is_sel then
                bg = fade_c(colors.primary_container)
            elseif is_hov then
                bg = fade_c(colors.layer2_hover)
            end

            local ink = fade_c(if is_sel then colors.on_primary_container else colors.on_surface)
            local sub = fade_c(if is_sel then colors.on_primary_container else colors.on_surface_variant)

            local icon_node: any
            if r.kind == "app" then
                local icon_key = if r.icon ~= "" then r.icon else r.payload
                local resolved = resolve_app_icon(ctx, icon_key)
                if resolved ~= nil then
                    icon_node = ui.icon(resolved, {
                        size = 32,
                        radius = 7,
                        opacity = c_alpha,
                        flex_shrink = 0,
                    })
                else
                    icon_node = ui.box({
                        width = 32,
                        height = 32,
                        justify = "center",
                        align = "center",
                        flex_shrink = 0,
                    }, {
                        ui.icon(ctx.icon_pack.get("widget-2", "broken"), {
                            size = 24,
                            color = ink,
                        }),
                    })
                end
            else
                icon_node = ui.box({
                    width = 32,
                    height = 32,
                    justify = "center",
                    align = "center",
                    flex_shrink = 0,
                }, {
                    ui.icon(ctx.icon_pack.get(r.icon, "broken"), {
                        size = 24,
                        color = ink,
                    }),
                })
            end

            local is_clip_img = r.kind == "clip" and r.clip_image ~= nil
            local show_type = r.kind ~= "app" and r.kind ~= "emoji"
            local text_children: { any } = {}
            if show_type then
                text_children[#text_children + 1] = ui.text(truncate(r.type_label, 42), {
                    font = ctx.fonts.main,
                    font_size = 11,
                    color = sub,
                })
            end
            text_children[#text_children + 1] = ui.text(truncate(r.name, 46), {
                font = if is_sel then ctx.fonts.medium else ctx.fonts.main,
                font_size = 14,
                color = ink,
            })

            if is_clip_img and r.clip_image ~= nil then
                local dw, dh = clip_img_dims(r.clip_image)
                local img_path = if opts.resolve_clip_image ~= nil then opts.resolve_clip_image(r) else nil
                local fallback = ui.box({
                    width = dw,
                    height = dh,
                    justify = "center",
                    align = "center",
                }, {
                    ui.icon(ctx.icon_pack.get("gallery", "broken"), {
                        size = 22,
                        color = sub,
                    }),
                })
                local preview_content: any = fallback
                if img_path ~= nil then
                    preview_content = ui.image(img_path, {
                        width = dw,
                        height = dh,
                        radius = 10,
                        fit = "contain",
                        tint = { 255, 255, 255, math.floor(255 * c_alpha) },
                    }, fallback)
                end
                text_children[#text_children + 1] = ui.box({
                    width = dw,
                    height = dh,
                    margin_top = 6,
                    radius = 10,
                    background = fade_c(colors.layer1),
                    justify = "center",
                    align = "center",
                    clip = true,
                    flex_shrink = 0,
                }, { preview_content })
            end

            local right_children: { any } = {}
            if is_sel and #r.verb > 0 then
                right_children[#right_children + 1] = ui.text(r.verb, {
                    font = ctx.fonts.medium,
                    font_size = 12,
                    color = ink,
                })
            end
            if r.kind == "clip" and (is_sel or is_hov) then
                local del_key = "laun_clip_del_" .. tostring(idx)
                local del_inter = ui.interaction(del_key)
                right_children[#right_children + 1] = ui.box({
                    key = del_key,
                    width = 28,
                    height = 28,
                    radius = 14,
                    background = if del_inter.hovered then ctx.color_utils.apply_alpha(ink, 0.14) else nil,
                    justify = "center",
                    align = "center",
                    cursor = "pointer",
                    margin_left = 6,
                    on_click = function()
                        opts.on_delete_clip(r.payload)
                    end,
                }, {
                    ui.icon(ctx.icon_pack.get("trash-bin-minimalistic", "broken"), {
                        size = 16,
                        color = ink,
                    }),
                })
            end

            local row_children: { any } = {}
            if is_sel then
                row_children[#row_children + 1] = ui.icon(m3e.shapes.svg("cookie_12"), {
                    position = "absolute",
                    right = -36,
                    top = -46,
                    size = 140,
                    color = ctx.color_utils.apply_alpha(colors.on_primary_container, 0.09 * c_alpha),
                })
            end

            row_children[#row_children + 1] = icon_node
            row_children[#row_children + 1] = ui.column({
                flex = 1,
                margin_left = 12,
                gap = 1,
                justify = "center",
                clip = true,
            }, text_children)

            if #right_children > 0 then
                row_children[#row_children + 1] = ui.row({
                    align = "center",
                    flex_shrink = 0,
                    margin_left = 8,
                }, right_children)
            end

            return ui.row({
                key = row_key,
                width = pill_w - 20,
                height = row_h,
                radius = 16,
                background = bg,
                padding_left = 12,
                padding_right = 12,
                align = "center",
                clip = true,
                cursor = "pointer",
                on_click = function()
                    opts.on_activate(idx)
                end,
                on_hover = function(h: boolean)
                    if h then
                        opts.on_hover(idx)
                    end
                end,
            }, row_children)
        end

        local empty_node = ui.box({
            width = pill_w - 20,
            height = 54,
            justify = "center",
            align = "center",
        }, {
            ui.text("No results", {
                font = ctx.fonts.main,
                font_size = 14,
                color = fade_c(colors.on_surface_variant),
            }),
        })

        children[#children + 1] = ui.virtual_list({
            key = "launcher_results_scroll",
            items = results,
            item_height = item_height_for,
            gap = M.ITEM_GAP,
            width = pill_w,
            max_height = M.LIST_MAX_H,
            padding = M.LIST_PAD,
            selected_index = selected_idx,
            empty = empty_node,
            empty_height = 74,
            scrollbar = true,
            scrollbar_color = { 255, 255, 255, math.floor(72 * c_alpha) },
            render_item = build_row,
        })
    end

    local cur_w = if motion ~= nil then motion.w(pill_w, 48) else pill_w
    local cur_h = if motion ~= nil then motion.h(target_h, 28) else target_h

    local inner = ui.column({
        width = pill_w,
        height = target_h,
        margin_top = -shift_px,
        align = "center",
        flex_shrink = 0,
    }, children)

    return ui.box({
        width = cur_w,
        height = cur_h,
        radius = M.RADIUS,
        background = fade(colors.ui_background),
        shadow = {
            color = ctx.color_utils.apply_alpha(colors.shadow, 0.32 * alpha),
            blur = 18,
            offset_y = 4,
        },
        clip = true,
        justify = "start",
        align = "center",
    }, { inner })
end

return M
