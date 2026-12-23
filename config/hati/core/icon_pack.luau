--!strict

local fs = require("@hati/fs")

local dirs = require("./dirs")

export type IconStyle = "broken" | "bold"

local FALLBACK_SVG = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><circle cx="12" cy="12" r="8" fill="#ffffff"/></svg>'

local cache: { [string]: string } = {}
local material_to_solar: { [string]: string }? = nil

local function load_material_map(): { [string]: string }
    if material_to_solar ~= nil then
        return material_to_solar
    end
    local map: { [string]: string } = {}
    local raw = fs.read(dirs.icons .. "/material-map.tsv")
    if raw ~= nil then
        for line in raw:gmatch("[^\n]+") do
            if line:sub(1, 1) ~= "#" then
                local solar, material = line:match("^([^\t]+)\t([^\t]+)")
                if solar ~= nil and material ~= nil and map[material] == nil then
                    map[material] = solar
                end
            end
        end
    end
    material_to_solar = map
    return map
end

local function normalize_for_tint(svg: string): string
    local s = svg
    s = s:gsub('fill="black"', 'fill="#ffffff"')
    s = s:gsub('fill="#000000"', 'fill="#ffffff"')
    s = s:gsub('fill="#000"', 'fill="#ffffff"')
    s = s:gsub('fill="#1C274C"', 'fill="#ffffff"')
    s = s:gsub('fill="#1c274c"', 'fill="#ffffff"')
    s = s:gsub('fill="currentColor"', 'fill="#ffffff"')
    s = s:gsub('stroke="black"', 'stroke="#ffffff"')
    s = s:gsub('stroke="#000000"', 'stroke="#ffffff"')
    s = s:gsub('stroke="#000"', 'stroke="#ffffff"')
    s = s:gsub('stroke="#1C274C"', 'stroke="#ffffff"')
    s = s:gsub('stroke="#1c274c"', 'stroke="#ffffff"')
    s = s:gsub('stroke="currentColor"', 'stroke="#ffffff"')
    return s
end

local function read_svg(style: string, name: string): string?
    local path = dirs.icons .. "/" .. style .. "/" .. name .. ".svg"
    local raw = fs.read(path)
    if raw == nil or raw == "" then
        return nil
    end
    return normalize_for_tint(raw)
end

local icon_pack = {}

function icon_pack.get(name: string, style: IconStyle?): string
    local st: string = style or "broken"
    local key = st .. ":" .. name
    local hit = cache[key]
    if hit ~= nil then
        return hit
    end

    local svg = read_svg(st, name)
    if svg == nil and st ~= "broken" then
        svg = read_svg("broken", name)
    end
    if svg == nil then
        local map = load_material_map()
        local mapped = map[name]
        if mapped ~= nil then
            svg = read_svg(st, mapped) or read_svg("broken", mapped)
        end
    end
    if svg == nil then
        local direct = fs.read(dirs.icon_path(name))
        if direct ~= nil and direct ~= "" then
            svg = normalize_for_tint(direct)
        end
    end

    local result = svg or FALLBACK_SVG
    cache[key] = result
    return result
end

function icon_pack.clear_cache()
    table.clear(cache)
end

return icon_pack
