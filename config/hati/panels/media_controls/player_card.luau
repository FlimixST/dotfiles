--!strict

local m3e = require("@hati/m3e")
local mpris = require("@hati/mpris")
local ui = require("@hati/ui")

local theme = require("../../theme")
local fonts = require("../../theme/fonts")
local icons = require("../../theme/icons")
local shaped_badge = require("../../ui/shaped_badge")
local sheet = require("../../ui/sheet")

local art_theme = require("./art_theme")

local CARD_WIDTH = 420
local CARD_HEIGHT = 140
local ART_SIZE = 114
local RIGHT_W = CARD_WIDTH - 26 - ART_SIZE - 15

local function fit_text(value: string, max_width: number, font_size: number, font: string?): string
    if value == "" or ui.measure_text(value, font_size, font) <= max_width then
        return value
    end
    local ellipsis = "..."
    if ui.measure_text(ellipsis, font_size, font) >= max_width then
        return ellipsis
    end
    local offsets: { number } = {}
    if utf8.len(value) ~= nil then
        for pos in utf8.codes(value) do
            offsets[#offsets + 1] = pos
        end
    else
        for i = 1, #value do
            offsets[i] = i
        end
    end
    local lo = 1
    local hi = #offsets
    local best = 0
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        local end_byte = if mid < #offsets then (offsets[mid + 1] - 1) else #value
        local candidate = value:sub(1, end_byte) .. ellipsis
        if ui.measure_text(candidate, font_size, font) <= max_width then
            best = end_byte
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    return if best == 0 then ellipsis else (value:sub(1, best) .. ellipsis)
end

local function render_empty_card(
    key_prefix: string,
    colors: theme.Palette,
    anim: sheet.SheetMotion
): ui.Node
    local card_r = theme.rounding.screen - theme.sizes.gaps_out + 1
    local cur_w = anim.w(CARD_WIDTH, 48)
    local cur_h = anim.h(CARD_HEIGHT, 48)
    local alpha = anim.content_alpha

    local ink = ui.with_alpha(colors.on_primary_container, alpha)
    local ink_sub = ui.with_alpha(colors.on_primary_container, alpha * 0.78)
    local chip_bg = ui.with_alpha(colors.on_primary_container, alpha * 0.14)

    local layers: { ui.Node } = {}
    if alpha > 0.01 then
        layers[#layers + 1] = ui.box({
            position = "absolute",
            right = 18,
            top = 26,
        }, shaped_badge({
            shape = "cookie_9",
            icon = "album",
            size = 88,
            icon_size = 40,
            bg = ui.with_alpha(colors.primary, alpha * 0.22),
            fg = ink,
        }))

        layers[#layers + 1] = ui.column({
            width = "100%",
            height = "100%",
            padding_x = 18,
            padding_y = 16,
            justify = "space_between",
            margin_top = anim.shift_px,
        }, {
            ui.text("Media", {
                font = fonts.bold,
                font_size = 13,
                color = ink,
            }),
            ui.text("No active player", {
                font = fonts.bold,
                font_size = 20,
                color = ink,
            }),
            ui.row({
                align = "center",
                gap = 8,
            }, {
                ui.box({
                    height = 24,
                    padding_x = 10,
                    radius = 999,
                    background = chip_bg,
                    justify = "center",
                    align = "center",
                }, {
                    ui.text("Idle", {
                        font = fonts.bold,
                        font_size = 11,
                        color = ink,
                    }),
                }),
                ui.text("Waiting for MPRIS", {
                    font = fonts.main,
                    font_size = 12,
                    color = ink_sub,
                }),
            }),
        })
    end

    return ui.stack({
        key = key_prefix .. "_card",
        width = cur_w,
        height = cur_h,
        radius = card_r,
        background = ui.with_alpha(colors.primary_container, anim.alpha),
        clip = true,
        shadow = theme.shadow(3, anim.alpha),
        cursor = "default",
        on_click = function() end,
    }, layers)
end

local function render_player_card(
    data: mpris.Player?,
    key_prefix: string,
    base_theme: m3e.Theme,
    colors: theme.Palette,
    anim: sheet.SheetMotion
): ui.Node
    if data == nil or not data.active then
        return render_empty_card(key_prefix, colors, anim)
    end

    local rounding = theme.rounding
    local card_r = rounding.screen - theme.sizes.gaps_out + 1
    local cur_w = anim.w(CARD_WIDTH, 48)
    local cur_h = anim.h(CARD_HEIGHT, 48)
    local alpha = anim.content_alpha

    local function fade(col: theme.RGBA): theme.RGBA
        return ui.with_alpha(col, alpha)
    end

    local resolved = art_theme.for_art(data.art_path, base_theme, colors)
    local pal = resolved.palette

    local live_pos = data.position_s
    if data.playing and data.position_ts > 0 then
        live_pos += math.max(0, os.clock() - data.position_ts)
        if data.length_s > 0 then
            live_pos = math.min(data.length_s, live_pos)
        end
    end
    local ratio = if data.length_s > 0 then math.clamp(live_pos / data.length_s, 0, 1) else 0
    local time_text = if data.length_s > 0
        then (mpris.format_time(live_pos) .. " / " .. mpris.format_time(data.length_s))
        else mpris.format_time(live_pos)

    local player_name = data.name
    local play_key = key_prefix .. "_play"
    local play_inter = ui.interaction(play_key)
    local play_r = ui.spring(
        key_prefix .. "_play_r",
        if data.playing then rounding.normal else 22,
        base_theme.motion.fast_spatial
    )
    local play_bg_base = if data.playing
        then (if play_inter.pressed then pal.primary_active elseif play_inter.hovered then pal.primary_hover else pal.primary)
        else (if play_inter.pressed then pal.secondary_container_active elseif play_inter.hovered then pal.secondary_container_hover else pal.secondary_container)
    local play_fg = if data.playing then pal.on_primary else pal.on_secondary_container

    local art_base: ui.Node
    if data.art_path ~= nil and data.art_path ~= "" then
        art_base = ui.image(data.art_path, {
            position = "absolute",
            left = 0,
            top = 0,
            width = ART_SIZE,
            height = ART_SIZE,
            radius = 14,
            fit = "cover",
            tint = { 255, 255, 255, math.floor(255 * alpha) },
        })
    else
        art_base = ui.box({
            position = "absolute",
            left = 0,
            top = 0,
            width = ART_SIZE,
            height = ART_SIZE,
            radius = 16,
            background = fade(pal.primary_container),
            justify = "center",
            align = "center",
        }, {
            shaped_badge({
                shape = "cookie_9",
                icon = "album",
                size = 78,
                icon_size = 36,
                bg = ui.with_alpha(pal.primary, alpha * 0.22),
                fg = fade(pal.on_primary_container),
            }),
        })
    end

    local art_key = key_prefix .. "_art_vol"
    local art_inter = ui.interaction(art_key)
    local art_hov = ui.spring(
        key_prefix .. "_art_hov",
        if art_inter.hovered or art_inter.dragging then 1.0 else 0.0,
        base_theme.motion.fast_spatial
    )
    local hov_a = math.clamp(art_hov * alpha, 0, 1)
    local vol_pct = math.clamp(data.volume, 0, 100)
    local vol = vol_pct / 100
    local vol_icon = if vol <= 0.01
        then "volume_off"
        elseif vol < 0.5 then "volume_down"
        else "volume_up"

    local function set_vol_from_point(px: number, py: number, box: ui.Box)
        if box.w <= 0 then
            return
        end
        local cx = box.x + box.w * 0.5
        local cy = box.y + box.h * 0.5
        local ang = math.atan2(py - cy, px - cx) + math.pi * 0.5
        if ang < 0 then
            ang += math.pi * 2
        end
        mpris.set_volume(math.clamp(ang / (math.pi * 2), 0, 1) * 100, player_name)
    end

    local art_layers: { ui.Node } = { art_base }
    if hov_a > 0.01 then
        local dial_primary = ui.with_alpha(pal.primary, hov_a)
        local dial_track = ui.with_alpha(pal.secondary_container, hov_a)
        local dial_fg = ui.with_alpha(pal.on_layer0, hov_a)
        art_layers[#art_layers + 1] = ui.box({
            position = "absolute",
            left = 0,
            top = 0,
            width = ART_SIZE,
            height = ART_SIZE,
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
        }, function(draw_ctx: ui.DrawCtx, box: ui.Box)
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
        art_layers[#art_layers + 1] = icons.node(vol_icon, {
            size = 18,
            color = dial_fg,
        })
    end

    local art_node = ui.stack({
        key = art_key,
        width = ART_SIZE,
        height = ART_SIZE,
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
            mpris.set_volume(math.clamp(vol_pct + step, 0, 100), player_name)
        end,
        on_click = function(px: number, py: number, box: ui.Box)
            set_vol_from_point(px, py, box)
        end,
        on_drag = function(px: number, py: number, box: ui.Box)
            set_vol_from_point(px, py, box)
        end,
        on_middle_click = function()
            mpris.set_volume(if vol_pct > 1 then 0 else 100, player_name)
        end,
    }, art_layers)

    local wave_phase = if data.playing then ui.clock() * 2.5 else 0
    local primary_col = fade(pal.primary)
    local track_col = fade(pal.secondary_container)

    local function seek_from_x(x: number, box: ui.Box)
        if box.w > 8 then
            local pad = 4
            mpris.seek_ratio((x - (box.x + pad)) / (box.w - pad * 2), player_name)
        end
    end

    local progress_bar = ui.box({
        key = key_prefix .. "_seek_bar",
        flex = 1,
        height = 24,
        cursor = "pointer",
        on_click = function(x: number, _y: number, box: ui.Box)
            seek_from_x(x, box)
        end,
        on_drag = function(x: number, _y: number, box: ui.Box)
            seek_from_x(x, box)
        end,
    }, {
        ui.canvas({
            key = key_prefix .. "_seek_canvas",
            width = "100%",
            height = "100%",
        }, function(draw_ctx: ui.DrawCtx, box: ui.Box)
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

            draw_ctx:rect(
                split_x - handle_w * 0.5,
                cy - 12,
                handle_w,
                24,
                primary_col,
                { radius = handle_w * 0.5 }
            )
        end),
    })

    local raw_title = if data.clean_title ~= nil and data.clean_title ~= ""
        then data.clean_title
        elseif data.title ~= nil and data.title ~= "" then data.title
        else "Untitled"
    local title_display = fit_text(raw_title, RIGHT_W, theme.font_sizes.large, fonts.bold)
    local artist_display = if data.artist ~= nil
        then fit_text(data.artist, RIGHT_W, theme.font_sizes.smaller, fonts.medium)
        else ""

    local has_art = data.art_path ~= nil and data.art_path ~= ""
    local card_layers: { ui.Node } = {}
    if has_art and anim.alpha > 0.01 then
        card_layers[#card_layers + 1] = ui.image(data.art_path :: string, {
            position = "absolute",
            left = 0,
            top = 0,
            width = "100%",
            height = "100%",
            fit = "cover",
            blur = 28,
            tint = { 255, 255, 255, math.floor(255 * anim.alpha) },
        })
        card_layers[#card_layers + 1] = ui.box({
            position = "absolute",
            left = 0,
            top = 0,
            width = "100%",
            height = "100%",
            background = ui.with_alpha(pal.layer0, anim.alpha * 0.62),
        })
    end

    if alpha > 0.01 then
        card_layers[#card_layers + 1] = ui.row({
            width = "100%",
            height = "100%",
            padding = 13,
            align = "center",
            justify = "center",
        }, {
            ui.row({
                width = CARD_WIDTH - 26,
                height = ART_SIZE,
                gap = 15,
                align = "center",
                margin_top = anim.shift_px,
            }, {
                art_node,
                ui.column({
                    width = RIGHT_W,
                    height = ART_SIZE,
                    justify = "space_between",
                    clip = true,
                }, {
                    ui.column({ width = "100%", gap = 2 }, {
                        ui.text(title_display, {
                            font = fonts.bold,
                            font_size = theme.font_sizes.large,
                            color = fade(pal.on_layer0),
                        }),
                        ui.text(artist_display, {
                            font = fonts.medium,
                            font_size = theme.font_sizes.smaller,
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
                            font = fonts.numbers,
                            font_size = theme.font_sizes.small,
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
                                mpris.play_pause(player_name)
                            end,
                        }, {
                            icons.node(if data.playing then "pause" else "play_arrow", {
                                size = 22,
                                color = fade(play_fg),
                                filled = true,
                            }),
                        }),
                    }),
                    ui.row({
                        width = "100%",
                        align = "center",
                        gap = 6,
                    }, {
                        ui.box({ opacity = alpha }, {
                            m3e.icon_button({
                                key = key_prefix .. "_prev",
                                theme = resolved.theme,
                                icon = icons.symbol("skip_previous", true),
                                size = 30,
                                icon_size = 17,
                                variant = "tonal",
                                on_click = function()
                                    mpris.previous(player_name)
                                end,
                            }),
                        }),
                        progress_bar,
                        ui.box({ opacity = alpha }, {
                            m3e.icon_button({
                                key = key_prefix .. "_next",
                                theme = resolved.theme,
                                icon = icons.symbol("skip_next", true),
                                size = 30,
                                icon_size = 17,
                                variant = "tonal",
                                on_click = function()
                                    mpris.next(player_name)
                                end,
                            }),
                        }),
                    }),
                }),
            }),
        })
    end

    return ui.stack({
        key = key_prefix .. "_card",
        width = cur_w,
        height = cur_h,
        radius = card_r,
        background = ui.with_alpha(pal.layer0, anim.alpha),
        clip = true,
        shadow = theme.shadow(3, anim.alpha),
        cursor = "default",
        on_click = function() end,
    }, card_layers)
end

return render_player_card
