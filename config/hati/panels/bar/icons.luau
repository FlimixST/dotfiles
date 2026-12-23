--!strict

local icon_pack = require("../../core/icon_pack")

local function outline(name: string): string
    return icon_pack.get(name, "broken")
end

local function bold(name: string): string
    return icon_pack.get(name, "bold")
end

local icons = {
    search = outline("magnifer"),
    volume_high = outline("volume-loud"),
    volume_low = outline("volume-small"),
    volume_mute = outline("volume-cross"),
    mic = outline("microphone"),
    mic_off = outline("muted"),
    headphones = outline("headphones-round"),
    check_circle = outline("check-circle"),
    wifi = outline("home-wifi"),
    wifi_off = outline("wi-fi-router"),
    ethernet = outline("wi-fi-router"),
    bell = outline("bell"),
    bell_off = outline("bell-off"),
    screenshot = outline("crop"),
    keyboard = outline("keyboard"),
    wallpaper = outline("gallery"),
    power_leaf = outline("leaf"),
    power_balanced = outline("spedometer-middle"),
    power_perf = outline("bolt"),
    cpu = outline("cpu"),
    ram = outline("server-square"),
    temp = outline("thermometer"),
    disk = outline("database"),
    swap = outline("transfer-horizontal"),
    router = outline("wi-fi-router"),
    arrow_up_right = outline("arrow-right-up"),
    cloud = outline("cloud"),
    weather_clear_day = bold("sun-2"),
    weather_clear_night = bold("moon"),
    weather_partly_cloudy = bold("cloud-sun"),
    weather_rain = bold("cloud-rain"),
    weather_snow = bold("cloud-snowfall"),
    weather_storm = bold("cloud-storm"),
    weather_fog = outline("fog"),
    location = bold("map-point"),
    sunrise = bold("sunrise"),
    sunset = bold("sunset"),
    rainy = bold("waterdrop"),
    wind = outline("wind"),
    precip = bold("waterdrops"),
    humidity = bold("waterdrop"),
    visibility = bold("eye"),
    pressure = outline("spedometer-max"),
    timelapse = outline("clock-circle"),
    play = bold("play"),
    pause = bold("pause"),
    music_note = bold("music-note"),
    skip_next = bold("skip-next"),
    skip_previous = bold("skip-previous"),
}

function icons.get(name: string, style: icon_pack.IconStyle?): string
    return icon_pack.get(name, style)
end

function icons.weather_for_code(code: number): string
    local hour = tonumber(os.date("%H")) or 12
    local is_night = hour < 6 or hour >= 20
    if code >= 200 and code < 300 then
        return icons.weather_storm
    elseif code >= 300 and code < 600 then
        return icons.weather_rain
    elseif code >= 600 and code < 700 then
        return icons.weather_snow
    elseif code >= 700 and code < 800 then
        return icons.weather_fog
    elseif code == 800 then
        return if is_night then icons.weather_clear_night else icons.weather_clear_day
    elseif code == 801 or code == 802 then
        return if is_night then icons.cloud else icons.weather_partly_cloudy
    elseif code > 802 then
        return icons.cloud
    end
    return icons.cloud
end

return icons
