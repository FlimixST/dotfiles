--!strict

local fs = require("@hati/fs")

local config = require("../config")
local paths = require("../lib/paths")

local function first_existing(candidates: { string }): string?
    for _, p in ipairs(candidates) do
        if fs.exists(p) then
            return p
        end
    end
    return nil
end

local function find_user_font(filename: string): string?
    local base = paths.home .. "/.local/share/fonts"
    local direct = base .. "/" .. filename
    if fs.exists(direct) then
        return direct
    end
    local entries = fs.list(base)
    if entries ~= nil then
        for _, entry in ipairs(entries) do
            local candidate = base .. "/" .. entry .. "/" .. filename
            if fs.exists(candidate) then
                return candidate
            end
        end
    end
    return nil
end

local function resolve_main_file(): string?
    if config.fonts.main_file ~= nil and fs.exists(config.fonts.main_file) then
        return config.fonts.main_file
    end
    return find_user_font("GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf")
        or first_existing({
            "/usr/share/fonts/TTF/GoogleSansFlex.ttf",
            "/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf",
            "/usr/share/fonts/noto/NotoSans-Regular.ttf",
        })
end

local function resolve_mono_file(): string?
    if config.fonts.mono_file ~= nil and fs.exists(config.fonts.mono_file) then
        return config.fonts.mono_file
    end
    return first_existing({
        "/usr/share/fonts/TTF/JetBrainsMonoNerdFont-Regular.ttf",
        "/usr/share/fonts/TTF/JetBrainsMono-Regular.ttf",
        "/usr/share/fonts/Adwaita/AdwaitaMono-Regular.ttf",
    })
end

local function resolve_icon_file(): string?
    return find_user_font("MaterialSymbolsRounded[FILL,GRAD,opsz,wght].ttf")
        or first_existing({
            "/usr/share/fonts/ttf-material-symbols-variable/MaterialSymbolsRounded[FILL,GRAD,opsz,wght].ttf",
            "/usr/share/fonts/TTF/MaterialSymbolsRounded[FILL,GRAD,opsz,wght].ttf",
            "/usr/share/fonts/TTF/MaterialSymbolsRounded.ttf",
        })
end

local function with_axes(path: string?, axes: string): string?
    if path == nil then
        return nil
    end
    if path:find("VariableFont", 1, true) ~= nil or path:find("[", 1, true) ~= nil then
        return path .. "#" .. axes
    end
    return path
end

local main_file = resolve_main_file()
local mono_file = resolve_mono_file()
local icon_file = resolve_icon_file()
local icon_base = icon_file or "Material Symbols Rounded"

local fonts = {
    main = with_axes(main_file, "wght=450,wdth=102,opsz=11") or config.fonts.main,
    medium = with_axes(main_file, "wght=500,wdth=102,opsz=11") or config.fonts.main,
    title = with_axes(main_file, "wght=550,wdth=102,opsz=11") or config.fonts.title,
    bold = with_axes(main_file, "wght=600,wdth=102,opsz=11") or config.fonts.title,
    numbers = with_axes(main_file, "wght=450,wdth=102,opsz=11") or config.fonts.main,
    mono = mono_file or config.fonts.mono,
    icons = icon_base .. "#FILL=0,wght=400,GRAD=0,opsz=24",
    icons_filled = icon_base .. "#FILL=1,wght=400,GRAD=0,opsz=24",
}

return fonts
