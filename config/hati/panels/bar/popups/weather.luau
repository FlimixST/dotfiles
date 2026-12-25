--!strict

local ui = require("@hati/ui")

local weather_svc = require("../../../services/weather")
local theme = require("../../../theme")
local fonts = require("../../../theme/fonts")
local icons = require("../../../theme/icons")
local shaped_badge = require("../../../ui/shaped_badge")

local popup_mod = require("../popup")

local POPUP_W = 340
local HERO_H = 152
local TILE_H = 72

local weather_popup = {}

function weather_popup.icon_for_code(code: number): (string, boolean)
    local hour = tonumber(os.date("%H")) or 12
    local is_night = hour < 6 or hour >= 20
    if code >= 200 and code < 300 then
        return "thunderstorm", true
    elseif code >= 300 and code < 600 then
        return "rainy", true
    elseif code >= 600 and code < 700 then
        return "weather_snowy", false
    elseif code >= 700 and code < 800 then
        return "foggy", false
    elseif code == 800 then
        return if is_night then "clear_night" else "sunny", true
    elseif code == 801 or code == 802 then
        if is_night then
            return "cloud", false
        end
        return "partly_cloudy_day", true
    end
    return "cloud", true
end

local function split_value_unit(formatted: string): (string, string)
    local val, unit = formatted:match("^(%S+)%s+(.+)$")
    if val ~= nil and unit ~= nil then
        return val, unit
    end
    return formatted, ""
end

local function sun_chip(
    icon_name: string,
    label: string,
    bg: theme.RGBA,
    fg: theme.RGBA
): ui.Node
    return ui.row({
        height = 24,
        padding_x = 10,
        radius = 999,
        background = bg,
        align = "center",
        justify = "center",
        gap = 5,
    }, {
        icons.node(icon_name, {
            size = 14,
            color = fg,
            filled = true,
        }),
        ui.text(label, {
            font = fonts.numbers,
            font_size = 12,
            color = fg,
        }),
    })
end

local function metric_tile(
    colors: theme.Palette,
    alpha: number,
    title: string,
    raw_value: string,
    icon_name: string
): ui.Node
    local val, unit = split_value_unit(raw_value)
    local val_row: { ui.Node } = {
        ui.text(val, {
            font = fonts.numbers,
            font_size = 24,
            color = ui.with_alpha(colors.on_surface, alpha),
        }),
    }
    if unit ~= "" then
        val_row[#val_row + 1] = ui.text(unit, {
            font = fonts.main,
            font_size = 13,
            margin_bottom = 2,
            color = ui.with_alpha(colors.on_surface_variant, alpha),
        })
    end

    return ui.column({
        flex = 1,
        height = TILE_H,
        padding = 12,
        radius = 18,
        background = ui.with_alpha(colors.layer3, alpha),
        justify = "space_between",
    }, {
        ui.row({ width = "100%", justify = "space_between", align = "center" }, {
            ui.text(title, {
                font = fonts.medium,
                font_size = 12,
                color = ui.with_alpha(colors.on_surface_variant, alpha),
            }),
            icons.node(icon_name, {
                size = 16,
                color = ui.with_alpha(colors.on_surface_variant, alpha * 0.8),
            }),
        }),
        ui.row({ align = "end", gap = 4 }, val_row),
    })
end

function weather_popup.spec(): popup_mod.PopupSpec
    return {
        id = "weather",
        width = POPUP_W,
        height = HERO_H + 8 + TILE_H * 2 + 8,
        render = function(colors: theme.Palette, alpha: number): ui.Node
            local w = weather_svc.data:get()

            local ink = ui.with_alpha(colors.on_primary_container, alpha)
            local ink_sub = ui.with_alpha(colors.on_primary_container, alpha * 0.78)
            local chip_bg = ui.with_alpha(colors.on_primary_container, alpha * 0.14)

            local weather_icon, weather_filled = weather_popup.icon_for_code(w.w_code)
            local city_text = if w.city ~= "" then w.city else "Weather"

            local sub_parts: { string } = {}
            if w.description ~= "" then
                sub_parts[#sub_parts + 1] = w.description
            end
            if w.temp_feels_like ~= "" then
                sub_parts[#sub_parts + 1] = "Feels " .. w.temp_feels_like
            end
            local sub_line = table.concat(sub_parts, " - ")

            local hero = ui.stack({
                width = POPUP_W,
                height = HERO_H,
                radius = 22,
                background = ui.with_alpha(colors.primary_container, alpha),
                clip = true,
            }, {
                ui.box({
                    position = "absolute",
                    right = 16,
                    top = 24,
                }, shaped_badge({
                    shape = "sunny",
                    icon = weather_icon,
                    filled = weather_filled,
                    size = 82,
                    icon_size = 38,
                    bg = ui.with_alpha(colors.primary, alpha * 0.22),
                    fg = ink,
                })),
                ui.column({
                    width = "100%",
                    height = "100%",
                    padding_x = 16,
                    padding_y = 14,
                    justify = "space_between",
                }, {
                    ui.row({ align = "center", gap = 4 }, {
                        icons.node("location_on", {
                            size = 14,
                            color = ink,
                            filled = true,
                        }),
                        ui.text(city_text, {
                            font = fonts.bold,
                            font_size = 13,
                            color = ink,
                        }),
                    }),
                    ui.column({ gap = 0 }, {
                        ui.text(w.temp, {
                            font = fonts.numbers,
                            font_size = 46,
                            color = ink,
                        }),
                        if sub_line ~= ""
                            then ui.text(sub_line, {
                                font = fonts.main,
                                font_size = 12,
                                color = ink_sub,
                            })
                            else ui.box({ width = 0, height = 0 }),
                    }),
                    ui.row({ gap = 6, align = "center" }, {
                        sun_chip("wb_sunny", w.sunrise, chip_bg, ink),
                        sun_chip("wb_twilight", w.sunset, chip_bg, ink),
                    }),
                }),
            })

            local has_precip = w.precip ~= "" and w.precip ~= "0 mm" and w.precip ~= "0.0 mm" and w.precip ~= "-"
            local fourth_title = if has_precip then "Precipitation" else "Visibility"
            local fourth_val = if has_precip then w.precip else w.visib
            local fourth_icon = if has_precip then "rainy" else "visibility"

            return ui.column({
                width = POPUP_W,
                gap = 8,
            }, {
                hero,
                ui.row({ width = POPUP_W, gap = 8 }, {
                    metric_tile(colors, alpha, "Wind", w.wind, "air"),
                    metric_tile(colors, alpha, "Humidity", w.humidity, "water_drop"),
                }),
                ui.row({ width = POPUP_W, gap = 8 }, {
                    metric_tile(colors, alpha, "Pressure", w.press, "speed"),
                    metric_tile(colors, alpha, fourth_title, fourth_val, fourth_icon),
                }),
            })
        end,
    }
end

return weather_popup
