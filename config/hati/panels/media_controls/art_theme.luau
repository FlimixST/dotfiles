--!strict

local m3e = require("@hati/m3e")
local ui = require("@hati/ui")

local theme = require("../../theme")

export type ArtPalette = {
    layer0: theme.RGBA,
    layer2: theme.RGBA,
    on_layer0: theme.RGBA,
    subtext: theme.RGBA,
    primary: theme.RGBA,
    on_primary: theme.RGBA,
    primary_hover: theme.RGBA,
    primary_active: theme.RGBA,
    primary_container: theme.RGBA,
    on_primary_container: theme.RGBA,
    secondary_container: theme.RGBA,
    on_secondary_container: theme.RGBA,
    secondary_container_hover: theme.RGBA,
    secondary_container_active: theme.RGBA,
    track_inactive: theme.RGBA,
}

export type ResolvedArtTheme = {
    theme: m3e.Theme,
    palette: ArtPalette,
}

local CACHE_MAX = 16

local cache: { [string]: ResolvedArtTheme } = {}
local cache_count = 0

local function mix(c1: theme.RGBA, c2: theme.RGBA, ratio: number): theme.RGBA
    return ui.blend(c2, c1, math.clamp(ratio, 0, 1))
end

local function fallback_palette(colors: theme.Palette): ArtPalette
    return {
        layer0 = colors.ui_popup_background,
        layer2 = colors.layer2,
        on_layer0 = colors.on_layer0,
        subtext = colors.subtext,
        primary = colors.primary,
        on_primary = colors.on_primary,
        primary_hover = colors.primary_hover,
        primary_active = colors.primary_active,
        primary_container = colors.primary_container,
        on_primary_container = colors.on_primary_container,
        secondary_container = colors.secondary_container,
        on_secondary_container = colors.on_secondary_container,
        secondary_container_hover = colors.secondary_container_hover,
        secondary_container_active = colors.secondary_container_active,
        track_inactive = ui.with_alpha(colors.on_surface_variant, 0.30),
    }
end

local art_theme = {}

function art_theme.for_art(
    art_path: string?,
    base_theme: m3e.Theme,
    colors: theme.Palette
): ResolvedArtTheme
    if art_path == nil or art_path == "" then
        return {
            theme = base_theme,
            palette = fallback_palette(colors),
        }
    end

    local cached = cache[art_path]
    if cached ~= nil then
        return cached
    end

    local ok, generated = pcall(m3e.theme, {
        wallpaper = art_path,
        mode = "dark",
        variant = "tonal_spot",
    })
    if not ok or type(generated) ~= "table" or type(generated.colors) ~= "table" then
        return {
            theme = base_theme,
            palette = fallback_palette(colors),
        }
    end

    local t = generated :: m3e.Theme
    local c = t.colors
    local layer0 = mix(c.primary_container, c.surface_container_lowest, 0.24)
    local muted_primary = mix(c.primary, c.surface_container_high, 0.46)
    local sc = mix(c.secondary_container, c.surface_container_high, 0.55)
    local on_sc = mix(c.on_surface, c.surface, 0.68)

    local entry: ResolvedArtTheme = {
        theme = t,
        palette = {
            layer0 = layer0,
            layer2 = c.surface_container_high,
            on_layer0 = mix(c.on_surface, c.surface, 0.70),
            subtext = ui.with_alpha(c.on_surface_variant, 0.70),
            primary = muted_primary,
            on_primary = c.surface_container_lowest,
            primary_hover = mix(muted_primary, c.on_surface, 0.88),
            primary_active = mix(muted_primary, c.on_surface, 0.78),
            primary_container = c.primary_container,
            on_primary_container = c.on_primary_container,
            secondary_container = sc,
            on_secondary_container = on_sc,
            secondary_container_hover = mix(sc, on_sc, 0.88),
            secondary_container_active = mix(sc, on_sc, 0.78),
            track_inactive = ui.with_alpha(c.on_surface_variant, 0.24),
        },
    }

    if cache_count >= CACHE_MAX then
        table.clear(cache)
        cache_count = 0
    end
    cache[art_path] = entry
    cache_count += 1
    return entry
end

function art_theme.clear()
    table.clear(cache)
    cache_count = 0
end

return art_theme
