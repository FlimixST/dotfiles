--!strict

local audio = require("@hati/audio")
local m3e = require("@hati/m3e")
local state = require("@hati/state")
local ui = require("@hati/ui")

local text = require("../../../lib/text")
local theme = require("../../../theme")
local fonts = require("../../../theme/fonts")
local icons = require("../../../theme/icons")
local pill_tabs = require("../../../ui/pill_tabs")
local shaped_badge = require("../../../ui/shaped_badge")

local popup_mod = require("../popup")

local POPUP_W = 336

local audio_popup = {}

function audio_popup.create(): { spec: popup_mod.PopupSpec }
    local tabs_state = pill_tabs.create_state(0)
    local tab_sig = state.signal(0)

    local function set_tab(idx: number)
        local target = math.clamp(idx, 0, 2)
        if target == tab_sig:peek() then
            return
        end
        tabs_state.set_tab(target)
        tab_sig:set(target)
    end

    local function render_volume_row(
        colors: theme.Palette,
        alpha: number,
        key_prefix: string,
        vol: number,
        muted: boolean,
        is_source: boolean,
        on_toggle_mute: () -> (),
        on_set_vol: (number) -> ()
    ): ui.Node
        local mute_icon = if is_source
            then (if muted then "mic_off" else "mic")
            elseif muted or vol <= 0 then "volume_off"
            elseif vol < 50 then "volume_down"
            else "volume_up"

        return ui.row({
            width = "100%",
            height = 42,
            padding_x = 12,
            align = "center",
            gap = 8,
            opacity = alpha,
        }, {
            m3e.icon_button({
                key = key_prefix .. "_mute",
                glyph = icons.glyph(mute_icon),
                font = icons.font(muted),
                size = 34,
                icon_size = 22,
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
                ui.text(if muted then "Muted" else (tostring(vol) .. "%"), {
                    font = fonts.numbers,
                    font_size = 14,
                    color = if muted then colors.outline else colors.on_surface_variant,
                }),
            }),
        })
    end

    local function render_device_card(
        colors: theme.Palette,
        alpha: number,
        dev: audio.AudioDevice,
        is_sink: boolean
    ): ui.Node
        local is_def = dev.is_default
        local row_key = "am_dev_" .. (if is_sink then "s_" else "i_") .. tostring(dev.id)
        local inter = ui.interaction(row_key)
        local card_bg = if is_def
            then colors.layer3
            elseif inter.hovered then colors.layer2_hover
            else colors.layer2

        local icon_name = if dev.icon == "mic"
            then "mic"
            elseif dev.icon == "headphones" then "headphones"
            else "volume_up"
        local icon_bg = if is_def then colors.primary_container else colors.secondary_container
        local icon_fg = if is_def then colors.primary else colors.on_secondary_container

        local right_indicator: ui.Node
        if is_def then
            right_indicator = icons.node("check_circle", {
                size = 20,
                color = ui.with_alpha(colors.primary, alpha),
                filled = true,
            })
        else
            right_indicator = ui.box({
                width = 18,
                height = 18,
                radius = 999,
                border_width = 2,
                border_color = ui.with_alpha(colors.outline, alpha),
            })
        end

        local icon_w = math.floor(
            ui.spring("am_ic_w_" .. row_key, if is_def then 52 else 42, theme.motion.expressive.fast_spatial) + 0.5
        )
        local vol_h = math.floor(
            ui.spring("am_vol_h_" .. row_key, if is_def then 48 else 0, theme.motion.expressive.fast_spatial) + 0.5
        )

        local title_col_children: { ui.Node } = {
            ui.text(text.truncate_utf8(dev.title, 20), {
                font = fonts.medium,
                font_size = 16,
                color = ui.with_alpha(colors.on_surface, alpha),
            }),
        }
        if dev.sub ~= nil and dev.sub ~= "" then
            title_col_children[#title_col_children + 1] = ui.text(dev.sub, {
                font = fonts.main,
                font_size = 13,
                color = ui.with_alpha(colors.on_surface_variant, alpha),
            })
        end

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
                        audio.mixer.set_default_sink(dev.name)
                    else
                        audio.mixer.set_default_source(dev.name)
                    end
                end
            end,
        }, {
            ui.box({
                width = icon_w,
                height = 42,
                radius = 21,
                background = ui.with_alpha(icon_bg, alpha),
                justify = "center",
                align = "center",
            }, {
                icons.node(icon_name, {
                    size = 20,
                    color = ui.with_alpha(icon_fg, alpha),
                }),
            }),
            ui.column({ flex = 1, justify = "center", gap = 2 }, title_col_children),
            right_indicator,
        })

        local children: { ui.Node } = { top_row }
        if vol_h > 1 then
            local vol_alpha = alpha * math.clamp(vol_h / 48, 0, 1)
            children[#children + 1] = ui.box({
                width = "100%",
                height = vol_h,
                clip = true,
                justify = "start",
            }, render_volume_row(
                colors,
                vol_alpha,
                row_key,
                dev.vol,
                dev.muted,
                not is_sink,
                function()
                    if is_sink then
                        audio.mixer.toggle_sink_mute(dev.name)
                    else
                        audio.mixer.toggle_source_mute(dev.name)
                    end
                end,
                function(pct: number)
                    if is_sink then
                        audio.mixer.set_sink_volume(dev.name, pct)
                    else
                        audio.mixer.set_source_volume(dev.name, pct)
                    end
                end
            ))
        end

        return ui.column({
            width = "100%",
            radius = 22,
            background = ui.with_alpha(card_bg, alpha),
            clip = true,
        }, children)
    end

    local function render_app_card(colors: theme.Palette, alpha: number, app_item: audio.AudioApp): ui.Node
        local app_key = "am_app_" .. tostring(app_item.id)
        local resolved_icon = icons.for_app(app_item.name, app_item.icon)
        local icon_node: ui.Node
        if resolved_icon ~= nil then
            icon_node = ui.icon(resolved_icon, {
                size = 24,
                color = { 255, 255, 255, math.floor(255 * alpha) },
            })
        else
            icon_node = icons.node("volume_up", {
                size = 20,
                color = ui.with_alpha(colors.on_secondary_container, alpha),
            })
        end

        local sub_text = if app_item.corked
            then "Paused"
            elseif app_item.media ~= nil and app_item.media ~= "" then text.truncate_utf8(app_item.media, 26)
            else "Playing"

        return ui.column({
            width = "100%",
            padding_bottom = 6,
            radius = 22,
            background = ui.with_alpha(colors.layer2, alpha),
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
                    background = ui.with_alpha(colors.secondary_container, alpha),
                    justify = "center",
                    align = "center",
                }, icon_node),
                ui.column({ flex = 1, justify = "center", gap = 2 }, {
                    ui.text(text.truncate_utf8(app_item.name, 20), {
                        font = fonts.medium,
                        font_size = 16,
                        color = ui.with_alpha(colors.on_surface, alpha),
                    }),
                    ui.text(sub_text, {
                        font = fonts.main,
                        font_size = 13,
                        color = ui.with_alpha(colors.on_surface_variant, alpha),
                    }),
                }),
            }),
            render_volume_row(
                colors,
                alpha,
                app_key,
                app_item.vol,
                app_item.muted,
                false,
                function()
                    audio.mixer.toggle_app_mute(app_item.id)
                end,
                function(pct: number)
                    audio.mixer.set_app_volume(app_item.id, pct)
                end
            ),
        })
    end

    local function body_height_for(data: audio.AudioMixerState, tab_idx: number): number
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
                -- Section label (20) + gap (8) + device cards.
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

    local function render_tab_body(
        colors: theme.Palette,
        data: audio.AudioMixerState,
        tab_idx: number,
        b_alpha: number,
        view_h: number
    ): ui.Node
        local rows: { ui.Node } = {}
        if tab_idx == 2 then
            if #data.apps == 0 then
                rows[#rows + 1] = ui.box({
                    width = "100%",
                    height = 56,
                    justify = "center",
                    align = "center",
                }, {
                    ui.text("No apps playing sound", {
                        font = fonts.main,
                        font_size = 14,
                        color = ui.with_alpha(colors.on_surface_variant, b_alpha),
                    }),
                })
            else
                for i = 1, #data.apps do
                    rows[#rows + 1] = render_app_card(colors, b_alpha, data.apps[i])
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
                    ui.text(if not data.loaded then "Loading" else "No devices", {
                        font = fonts.main,
                        font_size = 14,
                        color = ui.with_alpha(colors.on_surface_variant, b_alpha),
                    }),
                })
            else
                rows[#rows + 1] = ui.text(if is_sink then "Play to" else "Record from", {
                    font = fonts.bold,
                    font_size = 13,
                    padding_left = 6,
                    color = ui.with_alpha(colors.primary, b_alpha),
                })
                for i = 1, #list do
                    rows[#rows + 1] = render_device_card(colors, b_alpha, list[i], is_sink)
                end
            end
        end

        return m3e.scroll({
            key = "am_scroll_" .. tostring(tab_idx),
            width = POPUP_W,
            height = view_h,
            gap = 8,
        }, rows)
    end

    local spec: popup_mod.PopupSpec = {
        id = "audio",
        width = POPUP_W,
        height = 426,
        max_height = 474,
        measure_height = function(): number
            local data = audio.mixer.state:get()
            local tab = tab_sig:get()
            -- Header (48) + gap (12) + tab_bar (42) + gap (12) + body.
            return 114 + body_height_for(data, tab)
        end,
        render = function(colors: theme.Palette, alpha: number): ui.Node
            local data = audio.mixer.state:get()
            local tab = tab_sig:get()

            local default_name = ""
            local active_list = if tab == 1 then data.sources else data.sinks
            for _, d in ipairs(active_list) do
                if d.is_default then
                    default_name = d.title
                    break
                end
            end
            local prefix = if tab == 1 then "Record from" else "Playing on"

            local header_sub: { ui.Node } = {
                ui.text("Sound", {
                    font = fonts.bold,
                    font_size = 21,
                    color = ui.with_alpha(colors.on_surface, alpha),
                }),
            }
            if default_name ~= "" then
                header_sub[#header_sub + 1] = ui.row({ gap = 4, align = "center" }, {
                    ui.text(prefix, {
                        font = fonts.main,
                        font_size = 13,
                        color = ui.with_alpha(colors.on_surface_variant, alpha),
                    }),
                    ui.text(text.truncate_utf8(default_name, 19), {
                        font = fonts.medium,
                        font_size = 13,
                        color = ui.with_alpha(colors.on_surface, alpha),
                    }),
                })
            end

            local header = ui.row({
                width = POPUP_W,
                height = 48,
                align = "center",
                gap = 12,
            }, {
                shaped_badge({
                    shape = "cookie_9",
                    icon = "volume_up",
                    size = 48,
                    icon_size = 22,
                    bg = ui.with_alpha(colors.primary_container, alpha),
                    fg = ui.with_alpha(colors.on_primary_container, alpha),
                }),
                ui.column({ flex = 1, justify = "center", gap = 2 }, header_sub),
            })

            local tab_bar = pill_tabs.bar({
                key = "am_tabs",
                width = POPUP_W,
                tabs = {
                    { label = "Output" },
                    { label = "Input" },
                    { label = "Apps", badge = if #data.apps > 0 then #data.apps else nil },
                },
                active = tab,
                alpha = alpha,
                on_change = set_tab,
            })

            local body = pill_tabs.body({
                key = "am_body",
                width = POPUP_W,
                height = body_height_for(data, tab),
                state = tabs_state,
                alpha = alpha,
                render_tab = function(tab_index: number, b_alpha: number, view_h: number): ui.Node
                    return render_tab_body(colors, data, tab_index, b_alpha, view_h)
                end,
            })

            return ui.column({
                width = POPUP_W,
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
