--!strict

local m3e = require("@hati/m3e")
local ui = require("@hati/ui")

local bar_icons = require("./icons")
local popup_mod = require("./popup")

local weather_popup = {}

local function shaped_symbol(
    shape_name: string,
    icon_svg: string,
    box_size: number,
    icon_size: number,
    shape_col: { number },
    symbol_col: { number }
)
    local shape_svg = m3e.shapes.svg(shape_name)
    return ui.stack({
        width = box_size,
        height = box_size,
        justify = "center",
        align = "center",
    }, {
        ui.icon(shape_svg, {
            position = "absolute",
            left = 0,
            top = 0,
            size = box_size,
            color = shape_col,
        }),
        ui.icon(icon_svg, {
            size = icon_size,
            color = symbol_col,
        }),
    })
end

local function sun_chip(
    ctx: any,
    icon_svg: string,
    label: string,
    bg: { number },
    fg: { number }
)
    return ui.row({
        height = 28,
        padding_x = 10,
        radius = 999,
        background = bg,
        align = "center",
        justify = "center",
        gap = 5,
    }, {
        ui.icon(icon_svg, {
            size = 15,
            color = fg,
        }),
        ui.text(label, {
            font = ctx.fonts.medium,
            font_size = ctx.appearance.font_sizes.smaller,
            color = fg,
        }),
    })
end

local function metric_card(
    ctx: any,
    title: string,
    value: string,
    icon_svg: string,
    shape_name: string,
    shape_col: { number },
    symbol_col: { number },
    val_col: { number },
    sub_col: { number }
)
    return m3e.card({
        variant = "filled",
        flex = 1,
        height = 56,
        direction = "row",
        padding_left = 8,
        padding_right = 10,
        align = "center",
        gap = 10,
    }, {
        shaped_symbol(shape_name, icon_svg, 36, 17, shape_col, symbol_col),
        ui.column({
            flex = 1,
            justify = "center",
        }, {
            ui.text(value, {
                font = ctx.fonts.bold,
                font_size = ctx.appearance.font_sizes.small,
                color = val_col,
            }),
            ui.text(title, {
                font = ctx.fonts.main,
                font_size = ctx.appearance.font_sizes.smaller,
                margin_top = -2,
                color = sub_col,
            }),
        }),
    })
end

function weather_popup.spec(): popup_mod.PopupSpec
    return {
        id = "weather",
        width = 340,
        height = 376,
        render = function(ctx: any, colors: any, alpha: number)
            local w = ctx.weather.data:get()
            local rounding = ctx.appearance.rounding

            local on_pc = colors.on_primary_container
            local on_pc_dim = ui.with_alpha(colors.on_primary_container, 0.75)
            local primary = colors.primary
            local on_primary = colors.on_primary
            local val_col = colors.on_surface
            local sub_col = colors.subtext

            local weather_svg = bar_icons.weather_for_code(w.w_code)
            local city_text = if w.city ~= "" then w.city else ctx.tr("Weather")
            local feels_text = if w.temp_feels_like ~= ""
                then (ctx.tr("Feels like") .. " " .. w.temp_feels_like)
                else ""

            local hero_left_items: { any } = {
                ui.row({ align = "center", gap = 4 }, {
                    ui.icon(bar_icons.location, {
                        size = 15,
                        color = on_pc,
                    }),
                    ui.text(city_text, {
                        font = ctx.fonts.bold,
                        font_size = ctx.appearance.font_sizes.normal,
                        color = on_pc,
                    }),
                }),
                ui.text(w.temp, {
                    font = ctx.fonts.medium,
                    font_size = 52,
                    margin_top = -2,
                    color = on_pc,
                }),
            }

            if w.description ~= "" then
                hero_left_items[#hero_left_items + 1] = ui.text(w.description, {
                    font = ctx.fonts.medium,
                    font_size = ctx.appearance.font_sizes.small,
                    margin_top = -4,
                    color = on_pc,
                })
            end
            if feels_text ~= "" then
                hero_left_items[#hero_left_items + 1] = ui.text(feels_text, {
                    font = ctx.fonts.main,
                    font_size = ctx.appearance.font_sizes.smaller,
                    color = on_pc_dim,
                })
            end

            local hero = ui.column({
                width = "100%",
                height = 196,
                padding = 16,
                radius = { rounding.large, rounding.large, rounding.small, rounding.small },
                background = colors.primary_container,
                justify = "space_between",
            }, {
                ui.row({
                    width = "100%",
                    justify = "space_between",
                    align = "start",
                    gap = 10,
                }, {
                    ui.column({ flex = 1 }, hero_left_items),
                    shaped_symbol("sunny", weather_svg, 88, 40, primary, on_primary),
                }),
                ui.row({
                    width = "100%",
                    gap = 6,
                    align = "center",
                }, {
                    sun_chip(ctx, bar_icons.sunrise, w.sunrise, primary, on_primary),
                    sun_chip(ctx, bar_icons.sunset, w.sunset, primary, on_primary),
                }),
            })

            local pc = colors.primary_container
            local sc = colors.secondary_container
            local on_sc = colors.on_secondary_container
            local tc = colors.tertiary_container
            local on_tc = colors.on_tertiary_container

            return ui.column({
                width = 340,
                gap = 4,
                opacity = alpha,
            }, {
                hero,
                ui.row({ width = "100%", gap = 4 }, {
                    metric_card(ctx, ctx.tr("Rain?"), w.cr, bar_icons.rainy, "pentagon", sc, on_sc, val_col, sub_col),
                    metric_card(ctx, ctx.tr("Wind"), w.wind, bar_icons.wind, "clover_4", tc, on_tc, val_col, sub_col),
                }),
                ui.row({ width = "100%", gap = 4 }, {
                    metric_card(ctx, ctx.tr("Precipitation"), w.precip, bar_icons.precip, "cookie_6", pc, on_pc, val_col, sub_col),
                    metric_card(ctx, ctx.tr("Humidity"), w.humidity, bar_icons.humidity, "puffy", sc, on_sc, val_col, sub_col),
                }),
                ui.row({ width = "100%", gap = 4 }, {
                    metric_card(ctx, ctx.tr("Visibility"), w.visib, bar_icons.visibility, "gem", tc, on_tc, val_col, sub_col),
                    metric_card(ctx, ctx.tr("Pressure"), w.press, bar_icons.pressure, "cookie_4", pc, on_pc, val_col, sub_col),
                }),
            })
        end,
    }
end

return weather_popup
