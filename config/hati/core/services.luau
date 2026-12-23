--!strict

local fs = require("@hati/fs")

export type SystemInfo = {
    username: string,
    hostname: string,
    distro_name: string,
    distro_id: string,
    desktop: string,
    session: string,
}

local cache: { [string]: any } = {}

local function lazy_builtin(name: string): () -> any
    return function()
        local mod = cache[name]
        if mod == nil then
            mod = require("@hati/" .. name)
            cache[name] = mod
        end
        return mod
    end
end

local cached_sysinfo: SystemInfo? = nil

local function read_system_info(): SystemInfo
    if cached_sysinfo ~= nil then
        return cached_sysinfo
    end

    local os_release = fs.read("/etc/os-release") or ""
    local pretty = os_release:match('PRETTY_NAME="([^"]+)"')
    local name = os_release:match('\nNAME="([^"]+)"') or os_release:match('^NAME="([^"]+)"')
    local id = os_release:match('\nID="?([%w_%-]+)"?') or os_release:match('^ID="?([%w_%-]+)"?') or "unknown"
    local hostname = (fs.read("/etc/hostname") or "localhost"):gsub("%s+$", "")
    local username = fs.env("USER") or "user"
    local wayland = fs.env("WAYLAND_DISPLAY") or ""

    local info: SystemInfo = {
        username = username,
        hostname = hostname,
        distro_name = pretty or name or "Linux",
        distro_id = id,
        desktop = fs.env("XDG_CURRENT_DESKTOP") or "",
        session = if wayland ~= "" then "Wayland" else "X11",
    }
    cached_sysinfo = info
    return info
end

local services = {
    wm = lazy_builtin("wm"),
    audio = lazy_builtin("audio"),
    battery = lazy_builtin("battery"),
    brightness = lazy_builtin("brightness"),
    notifications = lazy_builtin("notifications"),
    apps = lazy_builtin("apps"),
    sysinfo = lazy_builtin("sysinfo"),
    network = lazy_builtin("network"),
    bluetooth = lazy_builtin("bluetooth"),
    power = lazy_builtin("power"),
    tray = lazy_builtin("tray"),
    mpris = lazy_builtin("mpris"),
    system_info = read_system_info,
}

return services
