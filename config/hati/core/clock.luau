--!strict

local fs = require("@hati/fs")
local state = require("@hati/state")
local time = require("@hati/time")
local config = require("./config")

export type ClockSnapshot = {
    time: string,
    short_date: string,
    date: string,
    long_date: string,
    hour: string,
    minute: string,
    second: string,
    timestamp: number,
}

local function format_uptime(): string
    local raw = fs.read("/proc/uptime")
    if raw == nil then
        return "0m"
    end
    local secs = tonumber(raw:match("^([%d%.]+)")) or 0
    local days = math.floor(secs / 86400)
    local hours = math.floor((secs % 86400) / 3600)
    local minutes = math.floor((secs % 3600) / 60)

    local parts = {}
    if days > 0 then
        parts[#parts + 1] = tostring(days) .. "d"
    end
    if hours > 0 then
        parts[#parts + 1] = tostring(hours) .. "h"
    end
    if minutes > 0 or #parts == 0 then
        parts[#parts + 1] = tostring(minutes) .. "m"
    end
    return table.concat(parts, ", ")
end

local function build_snapshot(): ClockSnapshot
    local tcfg = config.peek("time") or {}
    local now = os.time()
    local fmt = if type(tcfg.format) == "string" and tcfg.format ~= "" then tcfg.format else "%H:%M"
    local short_fmt = if type(tcfg.short_date_format) == "string" and tcfg.short_date_format ~= "" then tcfg.short_date_format else "%d/%m"
    local date_fmt = if type(tcfg.date_with_year_format) == "string" and tcfg.date_with_year_format ~= "" then tcfg.date_with_year_format else "%d/%m/%Y"
    local long_fmt = if type(tcfg.date_format) == "string" and tcfg.date_format ~= "" then tcfg.date_format else "%a, %d/%m"

    return {
        time = os.date(fmt, now) :: string,
        short_date = os.date(short_fmt, now) :: string,
        date = os.date(date_fmt, now) :: string,
        long_date = os.date(long_fmt, now) :: string,
        hour = os.date("%H", now) :: string,
        minute = os.date("%M", now) :: string,
        second = os.date("%S", now) :: string,
        timestamp = now,
    }
end

local now_signal = state.signal(build_snapshot())
local uptime_signal = state.signal("0m")

local clock_timer: number? = nil
local uptime_timer: number? = nil
local running = false

local clock = {
    now = now_signal,
    uptime = uptime_signal,
}

local function schedule_clock_tick()
    if not running then
        return
    end
    local second_prec = config.peek("time.second_precision") == true
    local now_sec = os.time()
    local wait_ms = if second_prec then 1000 else ((60 - (now_sec % 60)) * 1000)
    if wait_ms < 250 then
        wait_ms = 1000
    end
    clock_timer = time.after(wait_ms, function()
        clock_timer = nil
        now_signal:set(build_snapshot())
        schedule_clock_tick()
    end)
end

function clock.start()
    if running then
        return
    end
    running = true
    now_signal:set(build_snapshot())
    uptime_signal:set(format_uptime())
    schedule_clock_tick()
    uptime_timer = time.every(30000, function()
        uptime_signal:set(format_uptime())
    end)
end

function clock.stop()
    running = false
    if clock_timer ~= nil then
        time.cancel(clock_timer)
        clock_timer = nil
    end
    if uptime_timer ~= nil then
        time.cancel(uptime_timer)
        uptime_timer = nil
    end
end

return clock
