--!strict

local m3e = require("@hati/m3e")
local state = require("@hati/state")
local ui = require("@hati/ui")

local bar_icons = require("./icons")
local popup_mod = require("./popup")

local DEG = "\u{00B0}"
local TAB_NAMES = { "CPU", "Memory", "Disk", "Network" }

local resources_popup = {}

function resources_popup.create()
    local tab_sig = state.signal(0)
    local prev_tab = 0
    local slide_dir = 1
    local trans_gen = 0

    local function set_tab(idx: number)
        local target = math.clamp(idx, 0, 3)
        local cur = tab_sig:peek()
        if target == cur then
            return
        end
        prev_tab = cur
        slide_dir = if target > cur then 1 else -1
        trans_gen += 1
        tab_sig:set(target)
    end

    local function render_metric_tile(
        ctx: any,
        colors: any,
        alpha: number,
        label: string,
        value: string,
        unit: string
    )
        local function fade(c: { number }): { number }
            return ctx.color_utils.apply_alpha(c, alpha)
        end

        local val_row: { any } = {
            ui.text(value, {
                font = ctx.fonts.numbers,
                font_size = 32,
                color = fade(colors.on_surface),
            }),
        }
        if unit ~= "" then
            val_row[#val_row + 1] = ui.text(unit, {
                font = ctx.fonts.main,
                font_size = 14,
                margin_bottom = 4,
                color = fade(colors.on_surface_variant),
            })
        end

        return ui.column({
            flex = 1,
            height = 104,
            padding = 14,
            radius = 20,
            background = fade(colors.layer3_base),
            justify = "space_between",
        }, {
            ui.text(label, {
                font = ctx.fonts.medium,
                font_size = 13,
                color = fade(colors.on_surface_variant),
            }),
            ui.row({
                align = "end",
                gap = 4,
            }, val_row),
        })
    end

    local function render_ring_tile(
        ctx: any,
        colors: any,
        alpha: number,
        key: string,
        label: string,
        fraction: number,
        accent: { number }
    )
        local function fade(c: { number }): { number }
            return ctx.color_utils.apply_alpha(c, alpha)
        end
        local clamped = math.clamp(fraction, 0, 1)

        return ui.column({
            flex = 1,
            height = 104,
            padding = 14,
            radius = 20,
            background = fade(colors.layer3_base),
            justify = "space_between",
        }, {
            ui.text(label, {
                font = ctx.fonts.medium,
                font_size = 13,
                color = fade(colors.on_surface_variant),
            }),
            ui.row({
                width = "100%",
                justify = "center",
                align = "center",
            }, {
                ui.stack({
                    width = 58,
                    height = 58,
                    justify = "center",
                    align = "center",
                    opacity = alpha,
                }, {
                    ui.box({
                        position = "absolute",
                        left = 0,
                        top = 0,
                    }, {
                        m3e.circular_progress({
                            key = key .. "_ring",
                            value = clamped,
                            size = 58,
                            thickness = 6,
                            color = accent,
                            track_color = colors.layer4_base,
                        }),
                    }),
                    ui.text(tostring(math.floor(clamped * 100 + 0.5)) .. "%", {
                        font = ctx.fonts.bold,
                        font_size = 13,
                        color = fade(colors.on_surface),
                    }),
                }),
            }),
        })
    end

    local function render_bar_tile(
        ctx: any,
        colors: any,
        alpha: number,
        label: string,
        fraction: number,
        accent: { number }
    )
        local function fade(c: { number }): { number }
            return ctx.color_utils.apply_alpha(c, alpha)
        end
        local clamped = math.clamp(fraction, 0, 1)
        local track = fade(colors.layer4_base)
        local fg = fade(accent)

        return ui.column({
            flex = 1,
            height = 104,
            padding = 14,
            radius = 20,
            background = fade(colors.layer3_base),
            justify = "space_between",
        }, {
            ui.text(label, {
                font = ctx.fonts.medium,
                font_size = 13,
                color = fade(colors.on_surface_variant),
            }),
            ui.canvas({
                key = "res_bar_" .. label,
                width = "100%",
                height = 16,
            }, function(draw_ctx, box)
                draw_ctx:rect(box.x, box.y, box.w, box.h, track, { radius = 8 })
                local fill_w = math.max(16, box.w * clamped)
                draw_ctx:rect(box.x, box.y, math.min(box.w, fill_w), box.h, fg, { radius = 8 })
            end),
        })
    end

    local function render_cores_tile(ctx: any, colors: any, alpha: number, cores: { number })
        local function fade(c: { number }): { number }
            return ctx.color_utils.apply_alpha(c, alpha)
        end
        local primary = fade(colors.primary)
        local err_col = fade(colors.error)
        local track = fade(colors.layer4_base)

        return ui.column({
            flex = 1,
            height = 104,
            padding = 14,
            radius = 20,
            background = fade(colors.layer3_base),
            justify = "space_between",
        }, {
            ui.text(ctx.tr("Cores"), {
                font = ctx.fonts.medium,
                font_size = 13,
                color = fade(colors.on_surface_variant),
            }),
            ui.canvas({
                key = "res_cores_bars",
                width = "100%",
                height = 54,
            }, function(draw_ctx, box)
                local n = math.max(1, #cores)
                local gap = if n > 16 then 2 else 3
                local bw = math.max(2, (box.w - (n - 1) * gap) / n)
                local r = math.min(bw * 0.5, 4)
                for i = 1, #cores do
                    local v = math.clamp(cores[i] / 100, 0, 1)
                    local x = box.x + (i - 1) * (bw + gap)
                    draw_ctx:rect(x, box.y, bw, box.h, track, { radius = r })
                    local bh = math.max(4, box.h * v)
                    local col = if v >= 0.9 then err_col else primary
                    draw_ctx:rect(x, box.y + box.h - bh, bw, bh, col, { radius = r })
                end
            end),
        })
    end

    local function render_hero_content(ctx: any, colors: any, r: any, tab_idx: number, h_alpha: number, interactive: boolean)
        local function fade(c: { number }): { number }
            return ctx.color_utils.apply_alpha(c, h_alpha)
        end

        local pct = 0
        local title = "CPU"
        local number = "0"
        local unit = "%"
        local info = ""
        local hero_icon = bar_icons.cpu
        local is_network = false

        if tab_idx == 0 then
            pct = r.cpu
            title = "CPU"
            number = tostring(math.floor(math.clamp(pct, 0, 100) + 0.5))
            unit = "%"
            local core_cnt = math.max(1, #r.cores)
            if r.temp_c ~= nil and r.temp_c >= 0 then
                info = tostring(math.floor(r.temp_c + 0.5)) .. " " .. DEG .. "C - " .. tostring(core_cnt) .. " " .. ctx.tr("cores")
            else
                info = tostring(core_cnt) .. " " .. ctx.tr("cores")
            end
        elseif tab_idx == 1 then
            pct = r.ram
            hero_icon = bar_icons.ram
            title = ctx.tr("Memory")
            number = tostring(math.floor(math.clamp(pct, 0, 100) + 0.5))
            unit = "%"
            info = ctx.resources.format_gb(r.ram_used_gb) .. " " .. ctx.tr("of") .. " " .. ctx.resources.format_gb(r.ram_total_gb) .. " GB"
        elseif tab_idx == 2 then
            pct = r.disk
            hero_icon = bar_icons.disk
            title = ctx.tr("Disk")
            number = tostring(math.floor(math.clamp(pct, 0, 100) + 0.5))
            unit = "%"
            info = ctx.resources.format_gb(r.disk_used_gb) .. " " .. ctx.tr("of") .. " " .. ctx.resources.format_gb(r.disk_total_gb) .. " GB"
        else
            is_network = true
            hero_icon = bar_icons.router
            title = ctx.tr("Network")
            number, unit = ctx.resources.format_rate(r.net_down)
            local up_v, up_u = ctx.resources.format_rate(r.net_up)
            info = ctx.tr("Upload") .. " " .. up_v .. " " .. up_u
        end

        local critical = (not is_network) and pct >= 90
        local state_label = if is_network
            then (if r.net_down + r.net_up > 20000 then ctx.tr("Active") else ctx.tr("Idle"))
            elseif critical then ctx.tr("Critical")
            elseif pct >= 70 then ctx.tr("High")
            else ctx.tr("Normal")

        local ink = fade(colors.on_primary_container)
        local ink_sub = ctx.color_utils.apply_alpha(colors.on_primary_container, h_alpha * 0.78)
        local chip_bg = if critical
            then ctx.color_utils.apply_alpha(colors.error, h_alpha * 0.30)
            else ctx.color_utils.apply_alpha(colors.on_primary_container, h_alpha * 0.14)

        return ui.stack({
            position = "absolute",
            left = 0,
            top = 0,
            width = 356,
            height = 192,
        }, {
            ui.icon(hero_icon, {
                position = "absolute",
                right = 40,
                top = 44,
                size = 54,
                color = ink,
            }),
            ui.column({
                width = "100%",
                height = "100%",
                padding_x = 18,
                padding_y = 16,
                justify = "space_between",
            }, {
                ui.text(title, {
                    font = ctx.fonts.bold,
                    font_size = 14,
                    color = ink,
                }),
                ui.row({
                    align = "end",
                    gap = 5,
                    margin_top = -6,
                }, {
                    ui.text(number, {
                        font = ctx.fonts.numbers,
                        font_size = 64,
                        color = ink,
                    }),
                    ui.text(unit, {
                        font = ctx.fonts.main,
                        font_size = if unit == "%" then 26 else 18,
                        margin_bottom = 10,
                        color = ctx.color_utils.apply_alpha(colors.on_primary_container, h_alpha * 0.85),
                    }),
                }),
                ui.column({ gap = 6 }, {
                    ui.row({}, {
                        ui.box({
                            height = 26,
                            padding_x = 12,
                            radius = 999,
                            background = chip_bg,
                            justify = "center",
                            align = "center",
                        }, {
                            ui.text(state_label, {
                                font = ctx.fonts.bold,
                                font_size = 12,
                                color = ink,
                            }),
                        }),
                    }),
                    ui.text(info, {
                        font = ctx.fonts.main,
                        font_size = 13,
                        color = ink_sub,
                    }),
                }),
            }),
        })
    end

    local function render_body_for_tab(ctx: any, colors: any, r: any, tab_idx: number, b_alpha: number)
        if tab_idx == 0 then
            local up = math.floor(r.uptime_s)
            local days = math.floor(up / 86400)
            local hours = math.floor((up % 86400) / 3600)
            local mins = math.floor((up % 3600) / 60)
            local up_str = if days > 0
                then (tostring(days) .. "d " .. tostring(hours) .. "h")
                else (tostring(hours) .. "h " .. tostring(mins) .. "m")
            local has_temp = r.temp_c ~= nil and r.temp_c >= 0
            local temp_val = if has_temp then tostring(math.floor(r.temp_c + 0.5)) else "-"
            local temp_unit = if has_temp then (DEG .. "C") else ""

            return ui.column({ width = 356, gap = 8 }, {
                ui.row({ width = 356, gap = 8 }, {
                    render_metric_tile(ctx, colors, b_alpha, ctx.tr("Temperature"), temp_val, temp_unit),
                    render_cores_tile(ctx, colors, b_alpha, r.cores),
                }),
                ui.row({ width = 356, gap = 8 }, {
                    render_metric_tile(ctx, colors, b_alpha, ctx.tr("Uptime"), up_str, ""),
                    render_metric_tile(ctx, colors, b_alpha, ctx.tr("Processes"), tostring(r.procs), ""),
                }),
            })
        elseif tab_idx == 1 then
            local swap_col = if r.swap >= 85 then colors.error else colors.tertiary
            return ui.column({ width = 356, gap = 8 }, {
                ui.row({ width = 356, gap = 8 }, {
                    render_metric_tile(ctx, colors, b_alpha, ctx.tr("Used"), ctx.resources.format_gb(r.ram_used_gb), "GB"),
                    render_metric_tile(ctx, colors, b_alpha, ctx.tr("Free"), ctx.resources.format_gb(r.ram_free_gb), "GB"),
                }),
                ui.row({ width = 356, gap = 8 }, {
                    render_ring_tile(ctx, colors, b_alpha, "res_swap_" .. tostring(tab_idx), ctx.tr("Swap"), r.swap / 100, swap_col),
                    render_metric_tile(ctx, colors, b_alpha, ctx.tr("Swap used"), ctx.resources.format_gb(r.swap_used_gb), "GB"),
                }),
            })
        elseif tab_idx == 2 then
            local disk_col = if r.disk >= 90 then colors.error else colors.primary
            return ui.column({ width = 356, gap = 8 }, {
                ui.row({ width = 356, gap = 8 }, {
                    render_metric_tile(ctx, colors, b_alpha, ctx.tr("Used"), ctx.resources.format_gb(r.disk_used_gb), "GB"),
                    render_metric_tile(ctx, colors, b_alpha, ctx.tr("Free"), ctx.resources.format_gb(r.disk_free_gb), "GB"),
                }),
                ui.row({ width = 356, gap = 8 }, {
                    render_metric_tile(ctx, colors, b_alpha, ctx.tr("Total"), ctx.resources.format_gb(r.disk_total_gb), "GB"),
                    render_ring_tile(ctx, colors, b_alpha, "res_disk_" .. tostring(tab_idx), ctx.tr("Occupied"), r.disk / 100, disk_col),
                }),
            })
        end

        local dv, du = ctx.resources.format_rate(r.net_down)
        local uv, uu = ctx.resources.format_rate(r.net_up)
        local peak = math.max(1, r.net_peak)
        return ui.column({ width = 356, gap = 8 }, {
            ui.row({ width = 356, gap = 8 }, {
                render_metric_tile(ctx, colors, b_alpha, ctx.tr("Download"), dv, du),
                render_metric_tile(ctx, colors, b_alpha, ctx.tr("Upload"), uv, uu),
            }),
            ui.row({ width = 356, gap = 8 }, {
                render_bar_tile(ctx, colors, b_alpha, ctx.tr("Download"), r.net_down / peak, colors.primary),
                render_bar_tile(ctx, colors, b_alpha, ctx.tr("Upload"), r.net_up / peak, colors.tertiary),
            }),
        })
    end

    local spec: popup_mod.PopupSpec = {
        id = "resources",
        width = 356,
        height = 468,
        render = function(ctx: any, colors: any, alpha: number)
            local r = ctx.resources.data:get()
            local tab = tab_sig:get()
            local function fade(c: { number }): { number }
                return ctx.color_utils.apply_alpha(c, alpha)
            end

            local s_gen = ui.spring("res_tab_gen", trans_gen, { stiffness = 340, damping = 0.88 })
            local t = math.clamp(1 - (trans_gen - s_gen), 0, 1)
            local fading = prev_tab ~= tab and t < 0.99

            local cookie_svg = m3e.shapes.svg("cookie_9")
            local hero_layers: { any } = {
                ui.icon(cookie_svg, {
                    position = "absolute",
                    right = -34,
                    top = -28,
                    size = 210,
                    color = ctx.color_utils.apply_alpha(colors.primary, alpha * 0.20),
                }),
            }
            if fading then
                local out_a = alpha * (1 - t)
                if out_a > 0.01 then
                    hero_layers[#hero_layers + 1] = render_hero_content(ctx, colors, r, prev_tab, out_a, false)
                end
                local in_a = alpha * t
                if in_a > 0.01 then
                    hero_layers[#hero_layers + 1] = render_hero_content(ctx, colors, r, tab, in_a, true)
                end
            else
                hero_layers[#hero_layers + 1] = render_hero_content(ctx, colors, r, tab, alpha, true)
            end

            local hero = ui.stack({
                width = 356,
                height = 192,
                radius = 24,
                background = fade(colors.primary_container),
                clip = true,
            }, hero_layers)

            local tab_w = (356 - 8) / 4
            local tab_pos = ui.spring("res_tab_pos", tab, ctx.appearance.motion.fast_spatial)
            local tab_buttons: { any } = {}
            for i = 0, 3 do
                local tkey = "res_tab_" .. tostring(i)
                local inter = ui.interaction(tkey)
                local is_on = tab == i
                tab_buttons[#tab_buttons + 1] = ui.box({
                    key = tkey,
                    width = tab_w,
                    height = 32,
                    radius = 999,
                    background = if (not is_on) and inter.hovered
                        then ctx.color_utils.apply_alpha(colors.on_surface, alpha * 0.08)
                        else nil,
                    justify = "center",
                    align = "center",
                    cursor = "pointer",
                    on_click = function()
                        set_tab(i)
                    end,
                }, {
                    ui.text(ctx.tr(TAB_NAMES[i + 1]), {
                        font = ctx.fonts.bold,
                        font_size = 13,
                        color = if is_on then fade(colors.on_primary) else fade(colors.on_surface_variant),
                    }),
                })
            end

            local tab_bar = ui.stack({
                width = 356,
                height = 40,
                padding = 4,
                radius = 999,
                background = fade(colors.layer3_base),
            }, {
                ui.box({
                    position = "absolute",
                    left = math.floor(4 + tab_pos * tab_w + 0.5),
                    top = 4,
                    width = math.floor(tab_w + 0.5),
                    height = 32,
                    radius = 999,
                    background = fade(colors.primary),
                }),
                ui.row({ width = "100%", height = 32 }, tab_buttons),
            })

            local body: any
            if fading then
                local out_dx = math.floor(-slide_dir * 28 * t + 0.5)
                local in_dx = math.floor(slide_dir * 28 * (1 - t) + 0.5)
                local out_a = alpha * (1 - t) * (1 - t)
                local in_a = alpha * t
                local body_layers: { any } = {}
                if out_a > 0.01 then
                    body_layers[#body_layers + 1] = ui.box({
                        position = "absolute",
                        left = out_dx,
                        top = 0,
                        width = 356,
                        height = 216,
                    }, render_body_for_tab(ctx, colors, r, prev_tab, out_a))
                end
                if in_a > 0.01 then
                    body_layers[#body_layers + 1] = ui.box({
                        position = "absolute",
                        left = in_dx,
                        top = 0,
                        width = 356,
                        height = 216,
                    }, render_body_for_tab(ctx, colors, r, tab, in_a))
                end
                body = ui.stack({
                    width = 356,
                    height = 216,
                    clip = true,
                }, body_layers)
            else
                body = ui.box({
                    width = 356,
                    height = 216,
                }, render_body_for_tab(ctx, colors, r, tab, alpha))
            end

            return ui.column({
                width = 356,
                gap = 10,
            }, {
                hero,
                tab_bar,
                body,
            })
        end,
    }

    return {
        spec = spec,
        set_tab = set_tab,
    }
end

return resources_popup
