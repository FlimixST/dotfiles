--!strict

local json = require("@hati/json")
local net = require("@hati/net")
local state = require("@hati/state")
local time = require("@hati/time")

local config = require("./config")

export type WeatherData = {
    loaded: boolean,
    w_code: number,
    city: string,
    description: string,
    temp: string,
    temp_feels_like: string,
    sunrise: string,
    sunset: string,
    cr: string,
    wind: string,
    precip: string,
    humidity: string,
    visib: string,
    press: string,
}

local API_KEY = "8b05d62206f459e1d298cbe5844d7d87"
local DEG = "\u{00B0}"

local function default_data(): WeatherData
    return {
        loaded = false,
        w_code = 0,
        city = "",
        description = "",
        temp = "--" .. DEG,
        temp_feels_like = "",
        sunrise = "--",
        sunset = "--",
        cr = "--",
        wind = "--",
        precip = "--",
        humidity = "--",
        visib = "--",
        press = "--",
    }
end

local data_sig = state.signal(default_data())
local poll_timer: number? = nil
local cfg_stop: (() -> ())? = nil
local running = false
local fetching = false
local last_city = ""
local last_uscs = false

local function format_city_query(raw: string): string
    local trimmed = raw:gsub("^%s+", ""):gsub("%s+$", "")
    return (trimmed:gsub("%s+", "+"))
end

local function format_sun_time(unix_ts: any): string
    if type(unix_ts) ~= "number" or unix_ts <= 0 then
        return "--"
    end
    return os.date("%H:%M", unix_ts) :: string
end

local function refine_data(raw: any, use_uscs: boolean): WeatherData
    local rain_mm = 0
    if type(raw.rain) == "table" then
        rain_mm = tonumber(raw.rain["1h"]) or tonumber(raw.rain["3h"]) or 0
    end
    local snow_mm = 0
    if type(raw.snow) == "table" then
        snow_mm = tonumber(raw.snow["1h"]) or tonumber(raw.snow["3h"]) or 0
    end

    local w_entry = if type(raw.weather) == "table" then raw.weather[1] else nil
    local desc = if type(w_entry) == "table" and type(w_entry.description) == "string" then w_entry.description else ""
    if #desc > 0 then
        desc = desc:sub(1, 1):upper() .. desc:sub(2)
    end
    local w_code = if type(w_entry) == "table" and type(w_entry.id) == "number" then w_entry.id else 0

    local clouds_all = if type(raw.clouds) == "table" and type(raw.clouds.all) == "number" then raw.clouds.all else nil
    local cr = if clouds_all ~= nil then tostring(math.floor(clouds_all * 0.8 + 0.5)) .. "%" else "0%"

    local main_tbl = if type(raw.main) == "table" then raw.main else {}
    local wind_tbl = if type(raw.wind) == "table" then raw.wind else {}
    local sys_tbl = if type(raw.sys) == "table" then raw.sys else {}

    local humidity = tostring(math.floor((tonumber(main_tbl.humidity) or 0) + 0.5)) .. "%"
    local press = tostring(math.floor((tonumber(main_tbl.pressure) or 0) + 0.5)) .. " hPa"
    local wind_speed = tonumber(wind_tbl.speed) or 0
    local visib_m = tonumber(raw.visibility) or 0
    local temp_num = math.floor((tonumber(main_tbl.temp) or 0) + 0.5)
    local feels_num = math.floor((tonumber(main_tbl.feels_like) or 0) + 0.5)

    local wind_str: string
    local precip_str: string
    local visib_str: string
    local temp_str: string
    local feels_str: string

    if use_uscs then
        wind_str = string.format("%.1f mph", wind_speed)
        precip_str = string.format("%.2f in", (rain_mm + snow_mm) * 0.0394)
        visib_str = string.format("%.1f mi", visib_m / 1609.0)
        temp_str = tostring(temp_num) .. DEG .. "F"
        feels_str = tostring(feels_num) .. DEG .. "F"
    else
        wind_str = string.format("%.1f m/s", wind_speed)
        precip_str = string.format("%.1f mm", rain_mm + snow_mm)
        visib_str = string.format("%.1f km", visib_m / 1000.0)
        temp_str = tostring(temp_num) .. DEG .. "C"
        feels_str = tostring(feels_num) .. DEG .. "C"
    end

    return {
        loaded = true,
        w_code = w_code,
        city = if type(raw.name) == "string" and raw.name ~= "" then raw.name else "City",
        description = desc,
        temp = temp_str,
        temp_feels_like = feels_str,
        sunrise = format_sun_time(sys_tbl.sunrise),
        sunset = format_sun_time(sys_tbl.sunset),
        cr = cr,
        wind = wind_str,
        precip = precip_str,
        humidity = humidity,
        visib = visib_str,
        press = press,
    }
end

local weather = {
    data = data_sig,
}

local function fetch_for_city(city: string, use_uscs: boolean)
    if fetching then
        return
    end
    local q = format_city_query(city)
    if q == "" then
        return
    end
    fetching = true
    local units = if use_uscs then "imperial" else "metric"
    local url = "https://api.openweathermap.org/data/2.5/weather?q=" .. q .. "&units=" .. units .. "&appid=" .. API_KEY
    net.get(url, function(ok: boolean, res: any)
        fetching = false
        if
            not ok
            or type(res) ~= "table"
            or res.status < 200
            or res.status >= 300
            or type(res.body) ~= "string"
            or res.body == ""
        then
            return
        end
        local parsed = json.decode(res.body)
        if type(parsed) ~= "table" then
            return
        end
        if parsed.cod ~= nil and tonumber(parsed.cod) ~= 200 then
            return
        end
        data_sig:set(refine_data(parsed, use_uscs))
    end)
end

function weather.refresh()
    local wcfg = config.peek("bar.weather") or {}
    local city = if type(wcfg.city) == "string" and wcfg.city ~= "" then wcfg.city else "Comrat"
    local use_uscs = wcfg.use_uscs == true
    fetch_for_city(city, use_uscs)
end

local function reschedule_poll()
    if poll_timer ~= nil then
        time.cancel(poll_timer)
        poll_timer = nil
    end
    if not running then
        return
    end
    local wcfg = config.peek("bar.weather") or {}
    local mins = math.max(1, tonumber(wcfg.fetch_interval) or 10)
    poll_timer = time.every(mins * 60 * 1000, function()
        weather.refresh()
    end)
end

function weather.start()
    if running then
        return
    end
    running = true
    local wcfg = config.peek("bar.weather") or {}
    last_city = if type(wcfg.city) == "string" then wcfg.city else ""
    last_uscs = wcfg.use_uscs == true
    weather.refresh()
    reschedule_poll()

    cfg_stop = state.effect(function()
        local cur = config.get("bar.weather") or {}
        local city = if type(cur.city) == "string" then cur.city else ""
        local uscs = cur.use_uscs == true
        if city ~= last_city or uscs ~= last_uscs then
            last_city = city
            last_uscs = uscs
            weather.refresh()
        end
        return nil
    end)
end

function weather.stop()
    running = false
    if cfg_stop ~= nil then
        cfg_stop()
        cfg_stop = nil
    end
    if poll_timer ~= nil then
        time.cancel(poll_timer)
        poll_timer = nil
    end
end

return weather
