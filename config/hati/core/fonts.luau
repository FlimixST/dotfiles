--!strict

local fs = require("@hati/fs")
local dirs = require("./dirs")

local function first_existing(paths: { string }): string?
    for _, p in ipairs(paths) do
        if fs.exists(p) then
            return p
        end
    end
    return nil
end

local function find_user_font(filename: string): string?
    local base = dirs.home .. "/.local/share/fonts"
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

local google_sans_path = find_user_font("GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf")
    or first_existing({
        "/usr/share/fonts/TTF/GoogleSansFlex.ttf",
        "/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf",
        "/usr/share/fonts/noto/NotoSans-Regular.ttf",
    })

local mono_path = first_existing({
    "/usr/share/fonts/TTF/JetBrainsMonoNerdFont-Regular.ttf",
    "/usr/share/fonts/TTF/JetBrainsMono-Regular.ttf",
    "/usr/share/fonts/Adwaita/AdwaitaMono-Regular.ttf",
})

local function with_axes(path: string?, axes: string): string?
    if path == nil then
        return nil
    end
    if path:find("VariableFont", 1, true) ~= nil then
        return path .. "#" .. axes
    end
    return path
end

local fonts = {
    main_file = google_sans_path,
    mono_file = mono_path,
    main = with_axes(google_sans_path, "wght=450,wdth=102,opsz=11"),
    medium = with_axes(google_sans_path, "wght=500,wdth=102,opsz=11"),
    title = with_axes(google_sans_path, "wght=550,wdth=102,opsz=11"),
    bold = with_axes(google_sans_path, "wght=600,wdth=102,opsz=11"),
    numbers = with_axes(google_sans_path, "wght=450,wdth=102,opsz=11"),
    mono = mono_path,
}

return fonts
