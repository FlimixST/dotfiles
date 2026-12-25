--!strict

local m3e = require("@hati/m3e")
local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")

local bar_icons = require("../bar/icons")
local sheet_motion = require("../../core/sheet_motion")

local media_controls = {}

local art_palettes: { [string]: any } = {}
local art_palette_count = 0

local function palette_for_art(ctx: any, art_path: string?, fallback_colors: any): any
    if art_path == nil or art_path == "" then
        return fallback_colors
    end
    local cached = art_palettes[art_path]
    if cached ~= nil then
        return cached
    end
    local ok, theme = pcall(m3e.theme, {
        wallpaper = art_path,
        mode = "dark",
        variant = "tonal_spot",
    })
    if not ok or type(theme) ~= "table" or type(theme.colors) ~= "table" then
        return fallback_colors
    end
    local c = theme.colors
    local cu = ctx.color_utils
    local layer0 = cu.mix(c.primary_container, c.surface_container_lowest, 0.24)
    local muted_primary = cu.mix(c.primary, c.surface_container_high, 0.46)
    local sc = cu.mix(c.secondary_container, c.surface_container_high, 0.55)
    local on_sc = cu.mix(c.on_surface, c.surface, 0.68)
    local adapted = {
        layer0 = layer0,
        layer2 = c.surface_container_high,
        on_layer0 = cu.mix(c.on_surface, c.surface, 0.70),
        subtext = cu.apply_alpha(c.on_surface_variant, 0.70),
        primary = muted_primary,
        on_primary = c.surface_container_lowest,
        primary_hover = cu.mix(muted_primary, c.on_surface, 0.88),
        primary_active = cu.mix(muted_primary, c.on_surface, 0.78),
        secondary_container = sc,
        on_secondary_container = on_sc,
        secondary_container_hover = cu.mix(sc, on_sc, 0.88),
        secondary_container_active = cu.mix(sc, on_sc, 0.78),
        track_inactive = cu.apply_alpha(c.on_surface_variant, 0.24),
    }
    if art_palette_count >= 16 then
        table.clear(art_palettes)
        art_palette_count = 0
    end
    art_palettes[art_path] = adapted
    art_palette_count += 1
    return adapted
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

local function track_button(
    key: string,
    icon_svg: string,
    pal: any,
    alpha: number,
    on_click: () -> ()
)
    local inter = ui.interaction(key)
    local bg: { number }? = nil
    if inter.pressed then
        bg = pal.secondary_container_active
    elseif inter.hovered then
        bg = pal.secondary_container_hover
    end

    return ui.box({
        key = key,
        width = 24,
        height = 24,
        radius = 999,
        background = if bg ~= nil then ui.with_alpha(bg, alpha) else nil,
        justify = "center",
        align = "center",
        cursor = "pointer",
        on_click = on_click,
    }, {
        ui.icon(icon_svg, {
            size = 18,
            color = ui.with_alpha(pal.on_secondary_container, alpha),
        }),
    })
end

local function render_player_card(
    ctx: any,
    data: any,
    key_prefix: string,
    colors: any,
    card_alpha: number,
    alpha: number,
    sx: number,
    sy: number,
    shift_px: number
)
    local rounding = ctx.appearance.rounding
    local sizes = ctx.appearance.sizes:get()
    local card_r = rounding.screen - sizes.gaps_out + 1
    local card_w = 420
    local card_h = 140
    local cur_w = math.max(48, math.floor(card_w * sx * 0.5 + 0.5) * 2)
    local cur_h = math.max(48, math.floor(card_h * sy * 0.5 + 0.5) * 2)

    local function fade(col: { number }): { number }
        return ctx.color_utils.apply_alpha(col, alpha)
    end

    if not data.active then
        local empty_children: { any } = {}
        if alpha > 0.01 then
            local cookie_svg = m3e.shapes.svg("cookie_9")
            empty_children[1] = ui.column({
                width = card_w - 32,
                align = "center",
                justify = "center",
                gap = 8,
                margin_top = shift_px,
            }, {
                ui.stack({
                    width = 44,
                    height = 44,
                    justify = "center",
                    align = "center",
                }, {
                    ui.icon(cookie_svg, {
                        position = "absolute",
                        left = 0,
                        top = 0,
                        size = 44,
                        color = fade(colors.secondary_container),
                    }),
                    ui.icon(bar_icons.music_note, {
                        size = 20,
                        color = fade(colors.on_secondary_container),
                    }),
                }),
                ui.column({ align = "center", gap = 4 }, {
                    ui.text(ctx.tr("No active player"), {
                        font = ctx.fonts.bold,
                        font_size = ctx.appearance.font_sizes.large,
                        color = fade(colors.on_layer0),
                    }),
                    ui.text(ctx.tr("Make sure your player has MPRIS support"), {
                        font = ctx.fonts.main,
                        font_size = ctx.appearance.font_sizes.smallie,
                        color = fade(colors.outline),
                    }),
                }),
            })
        end
        return ui.column({
            key = key_prefix .. "_card",
            width = cur_w,
            height = cur_h,
            padding = 16,
            radius = card_r,
            background = ctx.color_utils.apply_alpha(colors.ui_popup_background, card_alpha),
            align = "center",
            justify = "center",
            clip = true,
            shadow = {
                blur = 16,
                offset_y = 6,
                color = { 0, 0, 0, math.floor(110 * card_alpha) },
            },
            cursor = "default",
            on_click = function() end,
        }, empty_children)
    end

    local pal = palette_for_art(ctx, data.art_path, {
        layer0 = colors.ui_popup_background,
        layer2 = colors.layer2,
        on_layer0 = colors.on_layer0,
        subtext = colors.subtext,
        primary = colors.primary,
        on_primary = colors.on_primary,
        primary_hover = colors.primary_hover,
        primary_active = colors.primary_active,
        secondary_container = colors.secondary_container,
        on_secondary_container = colors.on_secondary_container,
        secondary_container_hover = colors.secondary_container_hover,
        secondary_container_active = colors.secondary_container_active,
        track_inactive = ctx.color_utils.apply_alpha(colors.on_surface_variant, 0.30),
    })

    local live_pos = data.position_s
    if data.playing and type(data.position_ts) == "number" and data.position_ts > 0 then
        live_pos += math.max(0, os.clock() - data.position_ts)
        if data.length_s > 0 then
            live_pos = math.min(data.length_s, live_pos)
        end
    end
    local ratio = if data.length_s > 0 then math.clamp(live_pos / data.length_s, 0, 1) else 0
    local time_text = if data.length_s > 0
        then (ctx.media.format_time(live_pos) .. " / " .. ctx.media.format_time(data.length_s))
        else ctx.media.format_time(live_pos)

    local player_name = data.name
    local play_key = key_prefix .. "_play"
    local play_inter = ui.interaction(play_key)
    local play_r = ui.spring(key_prefix .. "_play_r", if data.playing then rounding.normal else 22, ctx.appearance.motion.fast_spatial)
    local play_bg_base = if data.playing
        then (if play_inter.pressed then pal.primary_active elseif play_inter.hovered then pal.primary_hover else pal.primary)
        else (if play_inter.pressed then pal.secondary_container_active elseif play_inter.hovered then pal.secondary_container_hover else pal.secondary_container)
    local play_fg = if data.playing then pal.on_primary else pal.on_secondary_container

    local art_base: any
    if data.art_path ~= nil and data.art_path ~= "" then
        art_base = ui.image(data.art_path, {
            position = "absolute",
            left = 0,
            top = 0,
            width = 114,
            height = 114,
            radius = 14,
            fit = "cover",
            tint = { 255, 255, 255, math.floor(255 * alpha) },
        })
    else
        art_base = ui.box({
            position = "absolute",
            left = 0,
            top = 0,
            width = 114,
            height = 114,
            radius = 14,
            background = fade(pal.layer2),
            justify = "center",
            align = "center",
        }, {
            ui.icon(bar_icons.music_note, {
                size = 36,
                color = fade(pal.on_layer0),
            }),
        })
    end

    local art_key = key_prefix .. "_art_vol"
    local art_inter = ui.interaction(art_key)
    local art_hov = ui.spring(
        key_prefix .. "_art_hov",
        if art_inter.hovered or art_inter.dragging then 1.0 else 0.0,
        ctx.appearance.motion.fast_spatial
    )
    local hov_a = math.clamp(art_hov * alpha, 0, 1)
    local vol_pct = math.clamp(if data.volume ~= nil then data.volume else 100, 0, 100)
    local vol = vol_pct / 100
    local vol_icon = if vol <= 0.01
        then bar_icons.volume_mute
        elseif vol < 0.5 then bar_icons.volume_low
        else bar_icons.volume_high

    local function set_vol_from_point(px: number, py: number, box: any)
        if box == nil or box.w <= 0 then
            return
        end
        local cx = box.x + box.w * 0.5
        local cy = box.y + box.h * 0.5
        local ang = math.atan2(py - cy, px - cx) + math.pi * 0.5
        if ang < 0 then
            ang += math.pi * 2
        end
        ctx.media.set_volume(math.clamp(ang / (math.pi * 2), 0, 1) * 100, player_name)
    end

    local art_layers: { any } = { art_base }
    if hov_a > 0.01 then
        local dial_primary = ctx.color_utils.apply_alpha(pal.primary, hov_a)
        local dial_track = ctx.color_utils.apply_alpha(pal.secondary_container, hov_a)
        local dial_fg = ctx.color_utils.apply_alpha(pal.on_layer0, hov_a)
        art_layers[#art_layers + 1] = ui.box({
            position = "absolute",
            left = 0,
            top = 0,
            width = 114,
            height = 114,
            radius = 14,
            background = { 0, 0, 0, math.floor(155 * hov_a) },
        })
        art_layers[#art_layers + 1] = ui.canvas({
            key = key_prefix .. "_vol_dial",
            position = "absolute",
            left = 14,
            top = 14,
            width = 86,
            height = 86,
        }, function(draw_ctx, box)
            local start_a = -math.pi * 0.5
            local active_sweep = vol * math.pi * 2
            draw_ctx:arc(box.x, box.y, box.w, box.h, dial_track, {
                start_angle = 0,
                sweep_angle = math.pi * 2,
                thickness = 4.0,
            })
            if active_sweep > 0.02 then
                draw_ctx:arc(box.x, box.y, box.w, box.h, dial_primary, {
                    start_angle = start_a,
                    sweep_angle = active_sweep,
                    thickness = 4.0,
                })
            end
            local cx = box.x + box.w * 0.5
            local cy = box.y + box.h * 0.5
            local r = box.w * 0.5 - 2.0
            local ang = start_a + active_sweep
            local kx = cx + r * math.cos(ang)
            local ky = cy + r * math.sin(ang)
            draw_ctx:rect(kx - 5, ky - 5, 10, 10, dial_primary, { radius = 5 })
        end)
        art_layers[#art_layers + 1] = ui.icon(vol_icon, {
            size = 18,
            color = dial_fg,
        })
    end

    local art_node = ui.stack({
        key = art_key,
        width = 114,
        height = 114,
        radius = 14,
        clip = true,
        justify = "center",
        align = "center",
        cursor = "pointer",
        on_scroll = function(dy: number)
            if dy == 0 then
                return
            end
            local step = if dy > 0 then 5 else -5
            ctx.media.set_volume(math.clamp(vol_pct + step, 0, 100), player_name)
        end,
        on_click = function(px: number, py: number, box: any)
            set_vol_from_point(px, py, box)
        end,
        on_drag = function(px: number, py: number, box: any)
            set_vol_from_point(px, py, box)
        end,
        on_middle_click = function()
            ctx.media.set_volume(if vol_pct > 1 then 0 else 100, player_name)
        end,
    }, art_layers)

    local wave_phase = if data.playing then ui.clock() * 2.5 else 0
    local primary_col = fade(pal.primary)
    local track_col = fade(pal.secondary_container)

    local function seek_from_x(x: number, box: any)
        if box ~= nil and box.w > 8 then
            local pad = 4
            ctx.media.seek_ratio((x - (box.x + pad)) / (box.w - pad * 2), player_name)
        end
    end

    local progress_bar = ui.box({
        key = key_prefix .. "_seek_bar",
        flex = 1,
        height = 24,
        cursor = "pointer",
        on_click = function(x: number, _, box: any)
            seek_from_x(x, box)
        end,
        on_drag = function(x: number, _, box: any)
            seek_from_x(x, box)
        end,
    }, {
        ui.canvas({
            key = key_prefix .. "_seek_canvas",
            width = "100%",
            height = "100%",
        }, function(draw_ctx, box)
            local cy = box.y + box.h * 0.5
            local pad = 4
            local x0 = box.x + pad
            local x1 = box.x + box.w - pad
            local span = math.max(1, x1 - x0)
            local split_x = x0 + span * ratio
            local handle_w = 3
            local thumb_gap = 4 + handle_w * 0.5

            local active_w = split_x - thumb_gap - x0
            if active_w > 1 then
                if data.playing and active_w >= 8 then
                    draw_ctx:wave(x0, box.y, active_w, box.h, primary_col, {
                        amplitude = 2.0,
                        wavelength = math.max(18, span / 6),
                        phase = wave_phase,
                        thickness = 4.0,
                    })
                else
                    draw_ctx:rect(x0, cy - 2, active_w, 4, primary_col, { radius = 2 })
                end
            end

            local inact_x = split_x + thumb_gap
            if inact_x < x1 then
                draw_ctx:rect(inact_x, cy - 2, x1 - inact_x, 4, track_col, { radius = 2 })
                draw_ctx:rect(x1 - 3, cy - 1.5, 3, 3, primary_col, { radius = 1.5 })
            end

            draw_ctx:rect(split_x - handle_w * 0.5, cy - 12, handle_w, 24, primary_col, { radius = handle_w * 0.5 })
        end),
    })

    local title_display = truncate_utf8(
        if data.clean_title ~= nil and data.clean_title ~= "" then data.clean_title else ctx.tr("Untitled"),
        25
    )
    local artist_display = if data.artist ~= nil then truncate_utf8(data.artist, 24) else ""

    local card_children: { any } = {}
    if alpha > 0.01 then
        card_children[1] = ui.row({
            width = card_w - 26,
            height = 114,
            gap = 15,
            align = "center",
            margin_top = shift_px,
        }, {
            art_node,
            ui.column({
                flex = 1,
                height = 114,
                justify = "space_between",
            }, {
                ui.column({ width = "100%", gap = 2 }, {
                    ui.text(title_display, {
                        font = ctx.fonts.bold,
                        font_size = ctx.appearance.font_sizes.large,
                        color = fade(pal.on_layer0),
                    }),
                    ui.text(artist_display, {
                        font = ctx.fonts.medium,
                        font_size = ctx.appearance.font_sizes.smaller,
                        color = fade(pal.subtext),
                    }),
                }),
                ui.row({
                    width = "100%",
                    justify = "space_between",
                    align = "end",
                    margin_top = -14,
                    gap = 8,
                }, {
                    ui.text(time_text, {
                        font = ctx.fonts.numbers,
                        font_size = ctx.appearance.font_sizes.small,
                        color = fade(pal.subtext),
                    }),
                    ui.box({
                        key = play_key,
                        width = 44,
                        height = 44,
                        radius = play_r,
                        background = fade(play_bg_base),
                        justify = "center",
                        align = "center",
                        cursor = "pointer",
                        on_click = function()
                            ctx.media.play_pause(player_name)
                        end,
                    }, {
                        ui.icon(if data.playing then bar_icons.pause else bar_icons.play, {
                            size = 20,
                            color = fade(play_fg),
                        }),
                    }),
                }),
                ui.row({
                    width = "100%",
                    align = "center",
                    gap = 5,
                }, {
                    track_button(key_prefix .. "_prev", bar_icons.skip_previous, pal, alpha, function()
                        ctx.media.previous(player_name)
                    end),
                    progress_bar,
                    track_button(key_prefix .. "_next", bar_icons.skip_next, pal, alpha, function()
                        ctx.media.next(player_name)
                    end),
                }),
            }),
        })
    end

    return ui.row({
        key = key_prefix .. "_card",
        width = cur_w,
        height = cur_h,
        padding = 13,
        radius = card_r,
        background = ctx.color_utils.apply_alpha(pal.layer0, card_alpha),
        align = "center",
        justify = "center",
        clip = true,
        shadow = {
            blur = 16,
            offset_y = 6,
            color = { 0, 0, 0, math.floor(110 * card_alpha) },
        },
        cursor = "default",
        on_click = function() end,
    }, card_children)
end

function media_controls.create(ctx: any)
    return {
        name = "media_controls",
        enabled = function()
            return true
        end,
        start = function(shell: any)
            local win: any = nil
            local open_sig = state.signal(false)
            local content_sig = state.signal(false)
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

            local function open_win()
                destroy_timer = cancel_t(destroy_timer)
                if win ~= nil then
                    start_open_sequence()
                    return
                end

                open_sig:set(false)
                content_sig:set(false)

                win = ui.window({
                    layer = "overlay",
                    anchor = { "top", "right", "bottom", "left" },
                    exclusive_zone = 0,
                    keyboard = "on_demand",
                    namespace = "hati:mediaControls",
                }, function()
                    local is_open = open_sig:get()
                    local show_content = content_sig:get()
                    local colors = shell.appearance.colors:get()
                    local players = shell.media.players:get()

                    local anim = sheet_motion("mc", is_open, show_content, { shift_max = 14 })
                    if not anim.visible then
                        return ui.box({ width = "100%", height = "100%" })
                    end

                    local cards: { any } = {}
                    if #players == 0 then
                        local empty_player = shell.media.player:get() or {
                            active = false,
                            playing = false,
                            status = "Stopped",
                            title = "",
                            clean_title = "",
                            artist = "",
                            album = "",
                            art_url = "",
                            art_path = "",
                            position_us = 0,
                            length_us = 0,
                            can_go_next = false,
                            can_go_previous = false,
                            can_play = false,
                            can_pause = false,
                            can_seek = false,
                            name = "",
                            identity = "",
                        }
                        cards[1] = render_player_card(
                            shell,
                            empty_player,
                            "mc_empty",
                            colors,
                            anim.alpha,
                            anim.content_alpha,
                            anim.sx,
                            anim.sy,
                            anim.shift_px
                        )
                    else
                        local max_cards = math.min(#players, 4)
                        for i = 1, max_cards do
                            local p = players[i]
                            cards[#cards + 1] = render_player_card(
                                shell,
                                p,
                                "mc_" .. p.name,
                                colors,
                                anim.alpha,
                                anim.content_alpha,
                                anim.sx,
                                anim.sy,
                                anim.shift_px
                            )
                        end
                    end

                    return ui.column({
                        key = "mc_backdrop",
                        width = "100%",
                        height = "100%",
                        padding_top = 6,
                        padding_left = 10,
                        gap = 10,
                        justify = "start",
                        align = "start",
                        cursor = "default",
                        on_click = function()
                            shell.states.media_controls_open:set(false)
                        end,
                    }, cards)
                end)

                win:on("key", function(name: string)
                    if name == "Escape" then
                        shell.states.media_controls_open:set(false)
                    end
                end)

                launch_timer = cancel_t(launch_timer)
                launch_timer = time.after(16, function()
                    launch_timer = nil
                    if shell.states.media_controls_open:get() then
                        start_open_sequence()
                    end
                end)
            end

            local stop_effect = state.effect(function()
                local want = shell.states.media_controls_open:get()
                if want then
                    open_win()
                else
                    launch_timer = cancel_t(launch_timer)
                    content_timer = cancel_t(content_timer)
                    content_sig:set(false)
                    open_sig:set(false)
                    destroy_timer = cancel_t(destroy_timer)
                    destroy_timer = time.after(260, function()
                        destroy_timer = nil
                        if not shell.states.media_controls_open:get() then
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

return media_controls
