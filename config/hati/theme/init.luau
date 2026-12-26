--!strict

local fs = require("@hati/fs")
local m3e = require("@hati/m3e")
local state = require("@hati/state")
local ui = require("@hati/ui")

local config = require("../config")
local paths = require("../lib/paths")
local store = require("../lib/store")
local fonts = require("./fonts")

export type RGBA = { number }

export type Palette = {
    subtext: RGBA,
    ui_background: RGBA,
    ui_popup_background: RGBA,
    ui_surface_container: RGBA,

    layer0: RGBA,
    on_layer0: RGBA,
    layer0_hover: RGBA,
    layer0_active: RGBA,
    layer0_border: RGBA,

    layer1: RGBA,
    on_layer1: RGBA,
    on_layer1_inactive: RGBA,
    layer1_hover: RGBA,
    layer1_active: RGBA,

    layer2: RGBA,
    on_layer2: RGBA,
    on_layer2_disabled: RGBA,
    layer2_hover: RGBA,
    layer2_active: RGBA,
    layer2_disabled: RGBA,

    layer3: RGBA,
    on_layer3: RGBA,
    layer3_hover: RGBA,
    layer3_active: RGBA,

    layer4: RGBA,
    on_layer4: RGBA,

    primary: RGBA,
    on_primary: RGBA,
    primary_hover: RGBA,
    primary_active: RGBA,
    primary_container: RGBA,
    on_primary_container: RGBA,
    primary_container_hover: RGBA,
    primary_container_active: RGBA,

    secondary: RGBA,
    on_secondary: RGBA,
    secondary_hover: RGBA,
    secondary_active: RGBA,
    secondary_container: RGBA,
    on_secondary_container: RGBA,
    secondary_container_hover: RGBA,
    secondary_container_active: RGBA,

    tertiary: RGBA,
    on_tertiary: RGBA,
    tertiary_container: RGBA,
    on_tertiary_container: RGBA,

    surface: RGBA,
    on_surface: RGBA,
    on_surface_variant: RGBA,
    tooltip: RGBA,
    on_tooltip: RGBA,
    scrim: RGBA,
    shadow: RGBA,
    outline: RGBA,
    outline_variant: RGBA,

    error: RGBA,
    on_error: RGBA,
    error_container: RGBA,
    on_error_container: RGBA,
}

local theme_signal = state.computed(function(): m3e.Theme
    local tcfg = config.theme
    local wall = store.wallpaper_path:get()

    local opts: m3e.ThemeOptions = {
        mode = tcfg.mode,
        variant = tcfg.variant,
        contrast = tcfg.contrast,
        motion = tcfg.motion,
        font = config.fonts.main,
        font_emphasized = config.fonts.title,
        icon_font = fonts.icons,
    }

    if wall ~= "" and fs.exists(wall) then
        opts.wallpaper = wall
    else
        opts.seed = tcfg.fallback_seed
    end

    return m3e.theme(opts)
end)

local colors_signal = state.computed(function(): Palette
    local t = theme_signal:get()
    local m3 = t.colors

    local layer0 = ui.blend(m3.background, m3.primary, 0.01)
    local on_layer0 = m3.on_background
    local layer0_hover = ui.blend(layer0, on_layer0, 0.10)
    local layer0_active = ui.blend(layer0, on_layer0, 0.20)
    local layer0_border = ui.blend(layer0, m3.outline_variant, 0.40)

    local layer1 = m3.surface_container_low
    local on_layer1 = m3.on_surface_variant
    local layer1_hover = ui.blend(layer1, on_layer1, 0.08)
    local layer1_active = ui.blend(layer1, on_layer1, 0.15)

    local layer2 = m3.surface_container
    local on_layer2 = m3.on_surface
    local layer2_hover = ui.blend(layer2, on_layer2, 0.10)
    local layer2_active = ui.blend(layer2, on_layer2, 0.20)

    local layer3 = m3.surface_container_high
    local on_layer3 = m3.on_surface
    local layer3_hover = ui.blend(layer3, on_layer3, 0.10)
    local layer3_active = ui.blend(layer3, on_layer3, 0.20)

    local layer4 = m3.surface_container_highest
    local on_layer4 = m3.on_surface

    return {
        subtext = m3.outline,
        ui_background = layer0,
        ui_popup_background = layer1,
        ui_surface_container = layer2,

        layer0 = layer0,
        on_layer0 = on_layer0,
        layer0_hover = layer0_hover,
        layer0_active = layer0_active,
        layer0_border = layer0_border,

        layer1 = layer1,
        on_layer1 = on_layer1,
        on_layer1_inactive = ui.blend(layer1, on_layer1, 0.45),
        layer1_hover = layer1_hover,
        layer1_active = layer1_active,

        layer2 = layer2,
        on_layer2 = on_layer2,
        on_layer2_disabled = ui.blend(m3.background, on_layer2, 0.40),
        layer2_hover = layer2_hover,
        layer2_active = layer2_active,
        layer2_disabled = ui.blend(m3.background, layer2, 0.80),

        layer3 = layer3,
        on_layer3 = on_layer3,
        layer3_hover = layer3_hover,
        layer3_active = layer3_active,

        layer4 = layer4,
        on_layer4 = on_layer4,

        primary = m3.primary,
        on_primary = m3.on_primary,
        primary_hover = ui.blend(m3.primary, layer1_hover, 0.13),
        primary_active = ui.blend(m3.primary, layer1_active, 0.30),
        primary_container = m3.primary_container,
        on_primary_container = m3.on_primary_container,
        primary_container_hover = ui.blend(m3.primary_container, m3.on_primary_container, 0.10),
        primary_container_active = ui.blend(m3.primary_container, m3.on_primary_container, 0.20),

        secondary = m3.secondary,
        on_secondary = m3.on_secondary,
        secondary_hover = ui.blend(m3.secondary, layer1_hover, 0.15),
        secondary_active = ui.blend(m3.secondary, layer1_active, 0.60),
        secondary_container = m3.secondary_container,
        on_secondary_container = m3.on_secondary_container,
        secondary_container_hover = ui.blend(m3.secondary_container, m3.on_secondary_container, 0.10),
        secondary_container_active = ui.blend(m3.secondary_container, m3.on_secondary_container, 0.46),

        tertiary = m3.tertiary,
        on_tertiary = m3.on_tertiary,
        tertiary_container = m3.tertiary_container,
        on_tertiary_container = m3.on_tertiary_container,

        surface = m3.surface,
        on_surface = m3.on_surface,
        on_surface_variant = m3.on_surface_variant,
        tooltip = m3.inverse_surface,
        on_tooltip = m3.inverse_on_surface,
        scrim = ui.with_alpha(m3.scrim, 0.50),
        shadow = ui.with_alpha(m3.shadow, 0.30),
        outline = m3.outline,
        outline_variant = m3.outline_variant,

        error = m3.error,
        on_error = m3.on_error,
        error_container = m3.error_container,
        on_error_container = m3.on_error_container,
    }
end)

local sizes = {
    base_bar_height = 40,
    bar_height = 44,
    elevation_margin = 10,
    gaps_out = 5,
}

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

export type ShadowLevel = number

local SHADOW_LEVELS: { [number]: { blur: number, offset_y: number, alpha: number } } = {
    [1] = { blur = 6, offset_y = 2, alpha = 42 },
    [2] = { blur = 10, offset_y = 3, alpha = 54 },
    [3] = { blur = 16, offset_y = 5, alpha = 66 },
    [4] = { blur = 22, offset_y = 7, alpha = 76 },
    [5] = { blur = 28, offset_y = 10, alpha = 86 },
}

local theme = {
    m3e = theme_signal,
    colors = colors_signal,
    sizes = sizes,
    rounding = rounding,
    font_sizes = font_sizes,
    motion = m3e.motion,
}

function theme.shadow(level: ShadowLevel, alpha: number?): ui.Shadow?
    local a = if alpha ~= nil then math.clamp(alpha, 0, 1) else 1
    if a <= 0.01 then
        return nil
    end
    local spec = SHADOW_LEVELS[level] or SHADOW_LEVELS[3]
    return {
        blur = spec.blur,
        offset_y = spec.offset_y,
        color = { 0, 0, 0, math.floor(spec.alpha * a + 0.5) },
    }
end

local stop_theme_effect: (() -> ())? = nil

function theme.init()
    if stop_theme_effect == nil then
        stop_theme_effect = state.effect(function()
            m3e.set_theme(theme_signal:get())
            return nil
        end)
    end
end

function theme.stop()
    if stop_theme_effect ~= nil then
        stop_theme_effect()
        stop_theme_effect = nil
    end
end

return theme
