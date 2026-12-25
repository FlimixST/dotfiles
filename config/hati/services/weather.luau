--!strict

local json = require("@hati/json")
local net = require("@hati/net")
local state = require("@hati/state")
local time = require("@hati/time")

local config = require("../config")
local text = require("../lib/text")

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

type ResolvedLocation = {
    query: string,
    lat: number,
    lon: number,
    city: string,
}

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

-- Map WMO weather codes from Open-Meteo to OWM-style buckets used by the UI.
local function wmo_to_code_and_desc(wmo: number): (number, string)
    if wmo == 0 then
        return 800, "Clear sky"
    elseif wmo == 1 then
        return 801, "Mainly clear"
    elseif wmo == 2 then
        return 802, "Partly cloudy"
    elseif wmo == 3 then
        return 804, "Overcast"
    elseif wmo == 45 or wmo == 48 then
        return 741, "Fog"
    elseif wmo >= 51 and wmo <= 57 then
        return 300, "Drizzle"
    elseif (wmo >= 61 and wmo <= 67) or (wmo >= 80 and wmo <= 82) then
        return 500, "Rain"
    elseif (wmo >= 71 and wmo <= 77) or wmo == 85 or wmo == 86 then
        return 600, "Snow"
    elseif wmo >= 95 then
        return 200, "Thunderstorm"
    end
    return 804, "Cloudy"
end

local function extract_hhmm(iso_str: any): string
    if type(iso_str) ~= "string" then
        return "--"
    end
    local hhmm = iso_str:match("T(%d%d:%d%d)")
    return hhmm or "--"
end

local function refine_data(raw: { [string]: any }, city_name: string, use_uscs: boolean): WeatherData
    local cur = if type(raw.current) == "table" then raw.current else {}
    local daily = if type(raw.daily) == "table" then raw.daily else {}
    local hourly = if type(raw.hourly) == "table" then raw.hourly else {}

    local wmo = tonumber(cur.weather_code) or 3
    local w_code, desc = wmo_to_code_and_desc(wmo)

    local temp_num = math.floor((tonumber(cur.temperature_2m) or 0) + 0.5)
    local feels_num = math.floor((tonumber(cur.apparent_temperature) or temp_num) + 0.5)
    local humidity_num = math.floor((tonumber(cur.relative_humidity_2m) or 0) + 0.5)
    local press_num = math.floor((tonumber(cur.surface_pressure) or 0) + 0.5)
    local wind_speed = tonumber(cur.wind_speed_10m) or 0
    local precip = tonumber(cur.precipitation) or 0

    local visib_m = 0
    if type(hourly.visibility) == "table" then
        local hour = tonumber(os.date("%H")) or 0
        visib_m = tonumber(hourly.visibility[hour + 1]) or tonumber(hourly.visibility[1]) or 0
    end

    local sunrise = if type(daily.sunrise) == "table" then extract_hhmm(daily.sunrise[1]) else "--"
    local sunset = if type(daily.sunset) == "table" then extract_hhmm(daily.sunset[1]) else "--"

    local wind_str: string
    local precip_str: string
    local visib_str: string
    local temp_str: string
    local feels_str: string

    if use_uscs then
        wind_str = string.format("%.1f mph", wind_speed)
        precip_str = string.format("%.2f in", precip)
        visib_str = string.format("%.1f mi", visib_m / 1609.0)
        temp_str = tostring(temp_num) .. DEG .. "F"
        feels_str = tostring(feels_num) .. DEG .. "F"
    else
        wind_str = string.format("%.1f m/s", wind_speed)
        precip_str = string.format("%.1f mm", precip)
        visib_str = string.format("%.1f km", visib_m / 1000.0)
        temp_str = tostring(temp_num) .. DEG .. "C"
        feels_str = tostring(feels_num) .. DEG .. "C"
    end

    return {
        loaded = true,
        w_code = w_code,
        city = if city_name ~= "" then city_name else "Weather",
        description = desc,
        temp = temp_str,
        temp_feels_like = feels_str,
        sunrise = sunrise,
        sunset = sunset,
        cr = if precip > 0 then "Yes" else "No",
        wind = wind_str,
        precip = precip_str,
        humidity = tostring(humidity_num) .. "%",
        visib = visib_str,
        press = tostring(press_num) .. " hPa",
    }
end

local data_sig = state.signal(default_data())
local poll_timer: number? = nil
local running = false
local fetching = false
local fetch_seq = 0
local cached_loc: ResolvedLocation? = nil

local function decode_json_response(ok: boolean, res: any): { [string]: any }?
    if not ok or type(res) ~= "table" or res.status < 200 or res.status >= 300 or type(res.body) ~= "string" then
        return nil
    end
    local dec_ok, parsed = pcall(json.decode, res.body)
    if not dec_ok or type(parsed) ~= "table" then
        return nil
    end
    return parsed :: { [string]: any }
end

local function fetch_forecast(loc: ResolvedLocation, use_uscs: boolean, seq: number)
    local unit_params = if use_uscs
        then "&temperature_unit=fahrenheit&wind_speed_unit=mph&precipitation_unit=inch"
        else "&wind_speed_unit=ms"
    local url = "https://api.open-meteo.com/v1/forecast"
        .. "?latitude=" .. string.format("%.4f", loc.lat)
        .. "&longitude=" .. string.format("%.4f", loc.lon)
        .. "&current=temperature_2m,apparent_temperature,relative_humidity_2m,precipitation,weather_code,surface_pressure,wind_speed_10m"
        .. "&daily=sunrise,sunset"
        .. "&hourly=visibility"
        .. "&timezone=auto&forecast_days=1"
        .. unit_params

    net.get(url, function(ok: boolean, res: any)
        fetching = false
        if not running or seq ~= fetch_seq then
            return
        end
        local tbl = decode_json_response(ok, res)
        if tbl == nil then
            return
        end
        data_sig:set(refine_data(tbl, loc.city, use_uscs))
    end)
end

local function resolve_location(city_query: string, seq: number, on_done: (ResolvedLocation?) -> ())
    if cached_loc ~= nil and cached_loc.query == city_query then
        on_done(cached_loc)
        return
    end

    if city_query ~= "" then
        local url = "https://geocoding-api.open-meteo.com/v1/search?name="
            .. text.url_encode(city_query)
            .. "&count=1&language=en&format=json"
        net.get(url, function(ok: boolean, res: any)
            if not running or seq ~= fetch_seq then
                return
            end
            local tbl = decode_json_response(ok, res)
            local results = if tbl ~= nil and type(tbl.results) == "table" then tbl.results else nil
            local first = if results ~= nil then results[1] else nil
            if type(first) ~= "table" or type(first.latitude) ~= "number" or type(first.longitude) ~= "number" then
                on_done(nil)
                return
            end
            local loc: ResolvedLocation = {
                query = city_query,
                lat = first.latitude,
                lon = first.longitude,
                city = if type(first.name) == "string" and first.name ~= "" then first.name else city_query,
            }
            cached_loc = loc
            on_done(loc)
        end)
        return
    end

    net.get("https://ipwho.is/", function(ok: boolean, res: any)
        if not running or seq ~= fetch_seq then
            return
        end
        local tbl = decode_json_response(ok, res)
        if tbl == nil or tbl.success == false or type(tbl.latitude) ~= "number" or type(tbl.longitude) ~= "number" then
            on_done(nil)
            return
        end
        local loc: ResolvedLocation = {
            query = city_query,
            lat = tbl.latitude,
            lon = tbl.longitude,
            city = if type(tbl.city) == "string" and tbl.city ~= "" then tbl.city else "Weather",
        }
        cached_loc = loc
        on_done(loc)
    end)
end

local weather = {
    data = data_sig,
}

function weather.refresh()
    local wcfg = config.bar.weather
    if not wcfg.enable or fetching then
        return
    end

    fetching = true
    fetch_seq += 1
    local seq = fetch_seq
    local city_query = text.trim(wcfg.city)

    resolve_location(city_query, seq, function(loc: ResolvedLocation?)
        if not running or seq ~= fetch_seq then
            fetching = false
            return
        end
        if loc == nil then
            fetching = false
            return
        end
        fetch_forecast(loc, wcfg.use_uscs, seq)
    end)
end

function weather.start()
    if running or not config.bar.weather.enable then
        return
    end
    running = true
    weather.refresh()
    local mins = math.max(1, config.bar.weather.fetch_interval)
    poll_timer = time.every(mins * 60 * 1000, function()
        weather.refresh()
    end)
end

function weather.stop()
    running = false
    fetching = false
    fetch_seq += 1
    cached_loc = nil
    if poll_timer ~= nil then
        time.cancel(poll_timer)
        poll_timer = nil
    end
end

return weather
