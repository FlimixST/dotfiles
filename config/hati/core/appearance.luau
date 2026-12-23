--!strict

local fs = require("@hati/fs")
local m3e = require("@hati/m3e")
local state = require("@hati/state")
local ui = require("@hati/ui")

local color_utils = require("./color_utils")
local config = require("./config")
local dirs = require("./dirs")

local function fast_seed_image(wall: string): string
    local h1 = 5381
    local h2 = 2166136261
    for i = 1, #wall do
        local b = string.byte(wall, i)
        h1 = (h1 * 33 + b) % 4294967296
        h2 = ((h2 * 16777619) + b) % 4294967296
    end
    local cached = dirs.home .. "/.cache/hati/wallpapers/" .. string.format("%08x%08x", h1, h2) .. ".jpg"
    if fs.exists(cached) then
        return cached
    end
    return wall
end

local theme_signal = state.computed(function()
    local cfg = config.options:get()
    local app = cfg.appearance
    local wall = cfg.background.wallpaper_path

    local opts: { [string]: any } = {
        mode = "dark",
        variant = "neutral",
        contrast = 0,
        motion = "expressive",
        font = app.fonts.main,
        font_emphasized = app.fonts.title,
    }

    if type(wall) == "string" and wall ~= "" and fs.exists(wall) then
        opts.wallpaper = fast_seed_image(wall)
    else
        opts.seed = "#6750A4"
    end

    return m3e.theme(opts)
end)

local colors_signal = state.computed(function()
    local t = theme_signal:get()
    local m3 = t.colors

    local layer0_base = color_utils.mix(m3.background, m3.primary, 0.99)
    local layer0 = layer0_base
    local on_layer0 = m3.on_background
    local layer0_hover = color_utils.mix(layer0, on_layer0, 0.9)
    local layer0_active = color_utils.mix(layer0, on_layer0, 0.8)
    local layer0_border = color_utils.mix(m3.outline_variant, layer0, 0.4)

    local layer1_base = m3.surface_container_low
    local layer1 = layer1_base
    local on_layer1 = m3.on_surface_variant
    local layer1_hover = color_utils.mix(layer1, on_layer1, 0.92)
    local layer1_active = color_utils.mix(layer1, on_layer1, 0.85)

    local layer2_base = m3.surface_container
    local layer2 = layer2_base
    local on_layer2 = m3.on_surface
    local layer2_hover = color_utils.mix(layer2_base, on_layer2, 0.90)
    local layer2_active = color_utils.mix(layer2_base, on_layer2, 0.80)

    local layer3_base = m3.surface_container_high
    local layer3 = layer3_base
    local on_layer3 = m3.on_surface
    local layer3_hover = color_utils.mix(layer3_base, on_layer3, 0.90)
    local layer3_active = color_utils.mix(layer3_base, on_layer3, 0.80)

    local layer4_base = m3.surface_container_highest
    local layer4 = layer4_base
    local on_layer4 = m3.on_surface

    local primary_container = m3.primary_container
    local secondary_container = m3.secondary_container
    local tertiary_container = m3.tertiary_container
    local bg_surface_container = m3.surface_container

    return {
        subtext = m3.outline,
        ui_background = layer0,
        ui_popup_background = layer1_base,
        ui_surface_container = bg_surface_container,

        layer0_base = layer0_base,
        layer0 = layer0,
        on_layer0 = on_layer0,
        layer0_hover = layer0_hover,
        layer0_active = layer0_active,
        layer0_border = layer0_border,

        layer1_base = layer1_base,
        layer1 = layer1,
        on_layer1 = on_layer1,
        on_layer1_inactive = color_utils.mix(on_layer1, layer1, 0.45),
        layer1_hover = layer1_hover,
        layer1_active = layer1_active,

        layer2_base = layer2_base,
        layer2 = layer2,
        on_layer2 = on_layer2,
        on_layer2_disabled = color_utils.mix(on_layer2, m3.background, 0.4),
        layer2_hover = layer2_hover,
        layer2_active = layer2_active,
        layer2_disabled = color_utils.mix(layer2_base, m3.background, 0.8),

        layer3_base = layer3_base,
        layer3 = layer3,
        on_layer3 = on_layer3,
        layer3_hover = layer3_hover,
        layer3_active = layer3_active,

        layer4_base = layer4_base,
        layer4 = layer4,
        on_layer4 = on_layer4,

        primary = m3.primary,
        on_primary = m3.on_primary,
        primary_hover = color_utils.mix(m3.primary, layer1_hover, 0.87),
        primary_active = color_utils.mix(m3.primary, layer1_active, 0.7),
        primary_container = primary_container,
        on_primary_container = m3.on_primary_container,
        primary_container_hover = color_utils.mix(primary_container, m3.on_primary_container, 0.9),
        primary_container_active = color_utils.mix(primary_container, m3.on_primary_container, 0.8),

        secondary = m3.secondary,
        on_secondary = m3.on_secondary,
        secondary_hover = color_utils.mix(m3.secondary, layer1_hover, 0.85),
        secondary_active = color_utils.mix(m3.secondary, layer1_active, 0.4),
        secondary_container = secondary_container,
        on_secondary_container = m3.on_secondary_container,
        secondary_container_hover = color_utils.mix(secondary_container, m3.on_secondary_container, 0.90),
        secondary_container_active = color_utils.mix(secondary_container, m3.on_secondary_container, 0.54),

        tertiary = m3.tertiary,
        on_tertiary = m3.on_tertiary,
        tertiary_container = tertiary_container,
        on_tertiary_container = m3.on_tertiary_container,

        surface = m3.surface,
        on_surface = m3.on_surface,
        on_surface_variant = m3.on_surface_variant,
        tooltip = m3.inverse_surface,
        on_tooltip = m3.inverse_on_surface,
        scrim = color_utils.transparentize(m3.scrim, 0.5),
        shadow = color_utils.transparentize(m3.shadow, 0.7),
        outline = m3.outline,
        outline_variant = m3.outline_variant,

        error = m3.error,
        on_error = m3.on_error,
        error_container = m3.error_container,
        on_error_container = m3.on_error_container,
    }
end)

local sizes_signal = state.computed(function()
    local base_bar_h = 40
    return {
        base_bar_height = base_bar_h,
        bar_height = base_bar_h + 4,
        elevation_margin = 10,
        gaps_out = 5,
    }
end)

local rounding = {
    unsharpen = 2,
    unsharpen_more = 6,
    very_small = 8,
    small = 12,
    normal = 17,
    large = 23,
    very_large = 30,
    full = 9999,
    screen = 23,
    window = 18,
}

local font_sizes = {
    smallest = 10,
    smaller = 12,
    smallie = 13,
    small = 15,
    normal = 16,
    large = 17,
    larger = 19,
    huge = 22,
    huge_alt = 23,
    title = 22,
}

local appearance = {
    theme = theme_signal,
    colors = colors_signal,
    sizes = sizes_signal,
    rounding = rounding,
    font_sizes = font_sizes,
    motion = m3e.motion,
}

local stop_theme_effect: (() -> ())? = nil

function appearance.init()
    local material_font = dirs.fonts .. "/MaterialSymbolsLite.ttf"
    if fs.exists(material_font) then
        pcall(ui.load_font, material_font)
    end

    if stop_theme_effect == nil then
        stop_theme_effect = state.effect(function()
            m3e.set_theme(theme_signal:get())
            return nil
        end)
    end
end

function appearance.stop()
    if stop_theme_effect ~= nil then
        stop_theme_effect()
        stop_theme_effect = nil
    end
end

return appearance
