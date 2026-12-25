--!strict

local fs = require("@hati/fs")

local function trim_slash(path: string): string
    if #path > 1 and path:sub(-1) == "/" then
        return path:sub(1, -2)
    end
    return path
end

local function env_or(name: string, fallback: string): string
    local value = fs.env(name)
    if value ~= nil and value ~= "" then
        return trim_slash(value)
    end
    return trim_slash(fallback)
end

local function ensure_dir(path: string): boolean
    if fs.exists(path) then
        return true
    end
    local acc = if path:sub(1, 1) == "/" then "" else "."
    for part in path:gmatch("[^/]+") do
        acc = acc .. "/" .. part
        if not fs.exists(acc) then
            local ok = fs.mkdir(acc)
            if not ok and not fs.exists(acc) then
                return false
            end
        end
    end
    return true
end

local home = env_or("HOME", "/tmp")
local xdg_config = env_or("XDG_CONFIG_HOME", home .. "/.config")
local xdg_state = env_or("XDG_STATE_HOME", home .. "/.local/state")
local xdg_cache = env_or("XDG_CACHE_HOME", home .. "/.cache")
local xdg_runtime = env_or("XDG_RUNTIME_DIR", "/tmp")
local cwd = fs.cwd() or "."

local default_root = if fs.exists(xdg_config .. "/hati/assets/icons")
    then (xdg_config .. "/hati")
    elseif fs.exists(cwd .. "/assets/icons") then cwd
    elseif fs.exists(cwd .. "/config/hati/assets/icons") then (cwd .. "/config/hati")
    else cwd

local shell_root = env_or("HATI_DOTS_ROOT", default_root)
local shell_state = xdg_state .. "/hati"
local shell_cache = xdg_cache .. "/hati"

local paths = {
    home = home,
    config = xdg_config,
    runtime = xdg_runtime,
    pictures = env_or("XDG_PICTURES_DIR", home .. "/Pictures"),
    wallpapers = env_or("XDG_PICTURES_DIR", home .. "/Pictures") .. "/Wallpapers",

    shell_root = shell_root,
    fonts = shell_root .. "/assets/fonts",
    icons = shell_root .. "/assets/icons",

    shell_state = shell_state,
    state_file = shell_state .. "/state.json",
    shell_cache = shell_cache,
    online_thumbs = shell_cache .. "/online_thumbs",
    clip_cache = shell_cache .. "/cliphist",

    ensure_dir = ensure_dir,
}

function paths.icon_file(name: string): string
    if name:sub(-4) == ".svg" then
        return paths.icons .. "/" .. name
    end
    return paths.icons .. "/" .. name .. ".svg"
end

function paths.init()
    ensure_dir(paths.shell_state)
    ensure_dir(paths.shell_cache)
end

return paths
