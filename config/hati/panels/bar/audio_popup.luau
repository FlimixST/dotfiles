--!strict

local m3e = require("@hati/m3e")
local state = require("@hati/state")
local ui = require("@hati/ui")

local bar_icons = require("./icons")
local popup_mod = require("./popup")

local TAB_NAMES = { "Output", "Input", "Apps" }

local audio_popup = {}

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

function audio_popup.create()
    local tab_sig = state.signal(0)
    local prev_tab = 0
    local slide_dir = 1
    local trans_gen = 0

    local function set_tab(idx: number)
        local target = math.clamp(idx, 0, 2)
        local cur = tab_sig:peek()
        if target == cur then
            return
        end
        prev_tab = cur
        slide_dir = if target > cur then 1 else -1
        trans_gen += 1
        tab_sig:set(target)
    end

    local function render_volume_row(
        ctx: any,
        colors: any,
        alpha: number,
        key_prefix: string,
        vol: number,
        muted: boolean,
        is_source: boolean,
        on_toggle_mute: () -> (),
        on_set_vol: (number) -> ()
    )
        local mute_key = key_prefix .. "_mute"
        local mute_icon = if is_source
            then (if muted then bar_icons.mic_off else bar_icons.mic)
            elseif muted or vol <= 0 then bar_icons.volume_mute
            elseif vol < 50 then bar_icons.volume_low
            else bar_icons.volume_high

        return ui.row({
            width = "100%",
            height = 42,
            padding_x = 12,
            align = "center",
            gap = 8,
            opacity = alpha,
        }, {
            m3e.icon_button({
                key = mute_key,
                icon = mute_icon,
                size = 34,
                icon_size = 17,
                variant = if muted then "filled" else "outlined",
                selected = muted,
                on_click = on_toggle_mute,
            }),
            ui.box({
                key = key_prefix .. "_slider_wrap",
                flex = 1,
                justify = "center",
                on_scroll = function(dy: number)
                    if dy ~= 0 then
                        on_set_vol(math.clamp(vol + (if dy > 0 then 5 else -5), 0, 100))
                    end
                end,
            }, {
                m3e.slider({
                    key = key_prefix .. "_slider",
                    value = vol,
                    min = 0,
                    max = 100,
                    step = 1,
                    disabled = muted,
                    on_change = function(v: number)
                        on_set_vol(math.floor(v + 0.5))
                    end,
                }),
            }),
            ui.box({
                width = 48,
                justify = "center",
                align = "center",
            }, {
                ui.text(if muted then ctx.tr("Muted") else (tostring(vol) .. "%"), {
                    font = ctx.fonts.numbers,
                    font_size = 14,
                    color = if muted then colors.outline else colors.on_surface_variant,
                }),
            }),
        })
    end

    local function render_device_card(
        ctx: any,
        colors: any,
        alpha: number,
        dev: any,
        is_sink: boolean
    )
        local function fade(c: { number }): { number }
            return ctx.color_utils.apply_alpha(c, alpha)
        end

        local is_def = dev.is_default == true
        local row_key = "am_dev_" .. (if is_sink then "s_" else "i_") .. tostring(dev.id)
        local inter = ui.interaction(row_key)
        local card_bg = if is_def
            then colors.layer3_base
            elseif inter.hovered then colors.layer2_hover
            else colors.layer2_base

        local icon_svg = if dev.icon == "mic"
            then bar_icons.mic
            elseif dev.icon == "headphones" then bar_icons.headphones
            else bar_icons.volume_high
        local icon_bg = if is_def then colors.primary_container else colors.secondary_container
        local icon_fg = if is_def then colors.primary else colors.on_secondary_container

        local right_indicator: any
        if is_def then
            right_indicator = ui.icon(bar_icons.check_circle, {
                size = 20,
                color = fade(colors.primary),
            })
        else
            right_indicator = ui.box({
                width = 18,
                height = 18,
                radius = 999,
                border_width = 2,
                border_color = fade(colors.outline),
            })
        end

        local icon_w = math.floor(
            ui.spring("am_ic_w_" .. row_key, if is_def then 52 else 42, ctx.appearance.motion.fast_spatial) + 0.5
        )
        local vol_h = math.floor(
            ui.spring("am_vol_h_" .. row_key, if is_def then 48 else 0, ctx.appearance.motion.fast_spatial) + 0.5
        )

        local top_row = ui.row({
            key = row_key,
            width = "100%",
            height = 66,
            padding_x = 12,
            align = "center",
            gap = 12,
            cursor = if is_def then "default" else "pointer",
            on_click = function()
                if not is_def then
                    if is_sink then
                        ctx.audio_mixer.set_default_sink(dev.name)
                    else
                        ctx.audio_mixer.set_default_source(dev.name)
                    end
                end
            end,
        }, {
            ui.box({
                width = icon_w,
                height = 42,
                radius = 21,
                background = fade(icon_bg),
                justify = "center",
                align = "center",
            }, {
                ui.icon(icon_svg, {
                    size = 20,
                    color = fade(icon_fg),
                }),
            }),
            ui.column({ flex = 1, justify = "center", gap = 2 }, {
                ui.text(truncate_utf8(dev.title, 20), {
                    font = ctx.fonts.medium,
                    font_size = 16,
                    color = fade(colors.on_surface),
                }),
                if dev.sub ~= nil and dev.sub ~= ""
                    then ui.text(dev.sub, {
                        font = ctx.fonts.main,
                        font_size = 13,
                        color = fade(colors.on_surface_variant),
                    })
                    else nil,
            }),
            right_indicator,
        })

        local children: { any } = { top_row }
        if vol_h > 1 then
            local vol_alpha = alpha * math.clamp(vol_h / 48, 0, 1)
            children[#children + 1] = ui.box({
                width = "100%",
                height = vol_h,
                clip = true,
                justify = "start",
            }, render_volume_row(
                ctx,
                colors,
                vol_alpha,
                row_key,
                dev.vol,
                dev.muted,
                not is_sink,
                function()
                    if is_sink then
                        ctx.audio_mixer.toggle_sink_mute(dev.name)
                    else
                        ctx.audio_mixer.toggle_source_mute(dev.name)
                    end
                end,
                function(pct: number)
                    if is_sink then
                        ctx.audio_mixer.set_sink_volume(dev.name, pct)
                    else
                        ctx.audio_mixer.set_source_volume(dev.name, pct)
                    end
                end
            ))
        end

        return ui.column({
            width = "100%",
            radius = 22,
            background = fade(card_bg),
            clip = true,
        }, children)
    end

    local function render_app_card(ctx: any, colors: any, alpha: number, app_item: any)
        local function fade(c: { number }): { number }
            return ctx.color_utils.apply_alpha(c, alpha)
        end

        local app_key = "am_app_" .. tostring(app_item.id)
        local resolved_icon = if app_item.icon ~= nil and app_item.icon ~= "" then ctx.icons.resolve(app_item.icon) else nil
        local icon_node: any
        if resolved_icon ~= nil then
            icon_node = ui.icon(resolved_icon, {
                size = 24,
                color = { 255, 255, 255, math.floor(255 * alpha) },
            })
        else
            icon_node = ui.icon(bar_icons.volume_high, {
                size = 20,
                color = fade(colors.on_secondary_container),
            })
        end

        local sub_text = if app_item.corked
            then ctx.tr("Paused")
            elseif app_item.media ~= nil and app_item.media ~= "" then truncate_utf8(app_item.media, 26)
            else ctx.tr("Playing")

        return ui.column({
            width = "100%",
            padding_bottom = 6,
            radius = 22,
            background = fade(colors.layer2_base),
        }, {
            ui.row({
                width = "100%",
                height = 64,
                padding_x = 12,
                align = "center",
                gap = 12,
            }, {
                ui.box({
                    width = 42,
                    height = 42,
                    radius = 21,
                    background = fade(colors.secondary_container),
                    justify = "center",
                    align = "center",
                }, icon_node),
                ui.column({ flex = 1, justify = "center", gap = 2 }, {
                    ui.text(truncate_utf8(app_item.name, 20), {
                        font = ctx.fonts.medium,
                        font_size = 16,
                        color = fade(colors.on_surface),
                    }),
                    ui.text(sub_text, {
                        font = ctx.fonts.main,
                        font_size = 13,
                        color = fade(colors.on_surface_variant),
                    }),
                }),
            }),
            render_volume_row(
                ctx,
                colors,
                alpha,
                app_key,
                app_item.vol,
                app_item.muted,
                false,
                function()
                    ctx.audio_mixer.toggle_app_mute(app_item.id)
                end,
                function(pct: number)
                    ctx.audio_mixer.set_app_volume(app_item.id, pct)
                end
            ),
        })
    end

    local function body_height_for(data: any, tab_idx: number): number
        local content_h = 0
        if tab_idx == 2 then
            if #data.apps == 0 then
                content_h = 56
            else
                content_h = #data.apps * 112 + math.max(0, #data.apps - 1) * 8
            end
        else
            local list = if tab_idx == 0 then data.sinks else data.sources
            if #list == 0 then
                content_h = 56
            else
                -- Section label (20) + gap (8) + device cards
                content_h = 28
                for i, d in ipairs(list) do
                    content_h += 66 + (if d.is_default then 48 else 0)
                    if i < #list then
                        content_h += 8
                    end
                end
            end
        end
        return math.clamp(content_h, 56, 360)
    end

    local function render_tab_body(ctx: any, colors: any, data: any, tab_idx: number, b_alpha: number, view_h: number)
        local function fade(c: { number }): { number }
            return ctx.color_utils.apply_alpha(c, b_alpha)
        end

        local rows: { any } = {}
        if tab_idx == 2 then
            if #data.apps == 0 then
                rows[#rows + 1] = ui.box({
                    width = "100%",
                    height = 56,
                    justify = "center",
                    align = "center",
                }, {
                    ui.text(ctx.tr("No apps playing sound"), {
                        font = ctx.fonts.main,
                        font_size = 14,
                        color = fade(colors.on_surface_variant),
                    }),
                })
            else
                for i = 1, #data.apps do
                    rows[#rows + 1] = render_app_card(ctx, colors, b_alpha, data.apps[i])
                end
            end
        else
            local is_sink = tab_idx == 0
            local list = if is_sink then data.sinks else data.sources
            if #list == 0 then
                rows[#rows + 1] = ui.box({
                    width = "100%",
                    height = 56,
                    justify = "center",
                    align = "center",
                }, {
                    ui.text(if not data.loaded then ctx.tr("Loading") else ctx.tr("No devices"), {
                        font = ctx.fonts.main,
                        font_size = 14,
                        color = fade(colors.on_surface_variant),
                    }),
                })
            else
                rows[#rows + 1] = ui.text(if is_sink then ctx.tr("Play to") else ctx.tr("Record from"), {
                    font = ctx.fonts.bold,
                    font_size = 13,
                    padding_left = 6,
                    color = fade(colors.primary),
                })
                for i = 1, #list do
                    rows[#rows + 1] = render_device_card(ctx, colors, b_alpha, list[i], is_sink)
                end
            end
        end

        return m3e.scroll({
            key = "am_scroll_" .. tostring(tab_idx),
            width = 336,
            height = view_h,
            gap = 8,
        }, rows)
    end

    local spec: popup_mod.PopupSpec = {
        id = "audio",
        width = 336,
        height = 426,
        max_height = 474,
        measure_height = function(ctx: any): number
            local data = ctx.audio_mixer.state:get()
            local tab = tab_sig:get()
            -- header (48) + gap (12) + tab_bar (42) + gap (12) + body
            return 114 + body_height_for(data, tab)
        end,
        render = function(ctx: any, colors: any, alpha: number)
            local data = ctx.audio_mixer.state:get()
            local tab = tab_sig:get()
            local function fade(c: { number }): { number }
                return ctx.color_utils.apply_alpha(c, alpha)
            end

            local default_name = ""
            local active_list = if tab == 1 then data.sources else data.sinks
            for _, d in ipairs(active_list) do
                if d.is_default then
                    default_name = d.title
                    break
                end
            end
            local prefix = if tab == 1 then ctx.tr("Record from") else ctx.tr("Playing on")

            local cookie_svg = m3e.shapes.svg("cookie_9")
            local header = ui.row({
                width = 336,
                height = 48,
                align = "center",
                gap = 12,
            }, {
                ui.stack({
                    width = 48,
                    height = 48,
                    justify = "center",
                    align = "center",
                }, {
                    ui.icon(cookie_svg, {
                        position = "absolute",
                        left = 0,
                        top = 0,
                        size = 48,
                        color = fade(colors.primary_container),
                    }),
                    ui.icon(bar_icons.volume_high, {
                        size = 22,
                        color = fade(colors.on_primary_container),
                    }),
                }),
                ui.column({ flex = 1, justify = "center", gap = 2 }, {
                    ui.text(ctx.tr("Sound"), {
                        font = ctx.fonts.bold,
                        font_size = 21,
                        color = fade(colors.on_surface),
                    }),
                    if default_name ~= ""
                        then ui.row({ gap = 4, align = "center" }, {
                            ui.text(prefix, {
                                font = ctx.fonts.main,
                                font_size = 13,
                                color = fade(colors.on_surface_variant),
                            }),
                            ui.text(truncate_utf8(default_name, 19), {
                                font = ctx.fonts.medium,
                                font_size = 13,
                                color = fade(colors.on_surface),
                            }),
                        })
                        else nil,
                }),
            })

            local tab_w = (336 - 8) / 3
            local tab_pos = ui.spring("am_tab_pos", tab, ctx.appearance.motion.fast_spatial)
            local tab_buttons: { any } = {}
            for i = 0, 2 do
                local tkey = "am_tab_" .. tostring(i)
                local inter = ui.interaction(tkey)
                local is_on = tab == i
                local tab_items: { any } = {
                    ui.text(ctx.tr(TAB_NAMES[i + 1]), {
                        font = if is_on then ctx.fonts.bold else ctx.fonts.main,
                        font_size = 14,
                        color = if is_on then fade(colors.on_secondary_container) else fade(colors.on_surface_variant),
                    }),
                }
                if i == 2 and #data.apps > 0 then
                    tab_items[#tab_items + 1] = ui.box({
                        width = 20,
                        height = 20,
                        radius = 999,
                        background = fade(colors.primary),
                        justify = "center",
                        align = "center",
                    }, {
                        ui.text(tostring(#data.apps), {
                            font = ctx.fonts.bold,
                            font_size = 11,
                            color = fade(colors.on_primary),
                        }),
                    })
                end

                tab_buttons[#tab_buttons + 1] = ui.row({
                    key = tkey,
                    width = tab_w,
                    height = 34,
                    radius = 999,
                    background = if (not is_on) and inter.hovered
                        then ctx.color_utils.apply_alpha(colors.on_surface, alpha * 0.08)
                        else nil,
                    justify = "center",
                    align = "center",
                    gap = 5,
                    cursor = "pointer",
                    on_click = function()
                        set_tab(i)
                    end,
                }, tab_items)
            end

            local tab_bar = ui.stack({
                width = 336,
                height = 42,
                padding = 4,
                radius = 999,
                background = fade(colors.layer3_base),
            }, {
                ui.box({
                    position = "absolute",
                    left = math.floor(4 + tab_pos * tab_w + 0.5),
                    top = 4,
                    width = math.floor(tab_w + 0.5),
                    height = 34,
                    radius = 999,
                    background = fade(colors.secondary_container),
                }),
                ui.row({ width = "100%", height = 34 }, tab_buttons),
            })

            local s_gen = ui.spring("am_tab_gen", trans_gen, { stiffness = 340, damping = 0.88 })
            local t = math.clamp(1 - (trans_gen - s_gen), 0, 1)
            local fading = prev_tab ~= tab and t < 0.99
            local view_h = math.floor(
                ui.spring("am_body_h", body_height_for(data, tab), { damping = 1.0, stiffness = 420.0 }) + 0.5
            )

            local body: any
            if fading then
                local out_dx = math.floor(-slide_dir * 24 * t + 0.5)
                local in_dx = math.floor(slide_dir * 24 * (1 - t) + 0.5)
                local out_a = alpha * (1 - t) * (1 - t)
                local in_a = alpha * t
                local layers: { any } = {}
                if out_a > 0.01 then
                    layers[#layers + 1] = ui.box({
                        position = "absolute",
                        left = out_dx,
                        top = 0,
                        width = 336,
                    }, render_tab_body(ctx, colors, data, prev_tab, out_a, view_h))
                end
                if in_a > 0.01 then
                    layers[#layers + 1] = ui.box({
                        position = "absolute",
                        left = in_dx,
                        top = 0,
                        width = 336,
                    }, render_tab_body(ctx, colors, data, tab, in_a, view_h))
                end
                body = ui.stack({
                    width = 336,
                    height = view_h,
                    clip = true,
                }, layers)
            else
                body = ui.box({
                    width = 336,
                    height = view_h,
                    clip = true,
                }, render_tab_body(ctx, colors, data, tab, alpha, view_h))
            end

            return ui.column({
                width = 336,
                gap = 12,
            }, {
                header,
                tab_bar,
                body,
            })
        end,
    }

    return {
        spec = spec,
    }
end

return audio_popup
