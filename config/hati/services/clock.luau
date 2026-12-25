--!strict

local state = require("@hati/state")
local time = require("@hati/time")

local config = require("../config")

export type ClockSnapshot = {
    time: string,
    date: string,
    short_date: string,
    date_with_year: string,
    unix: number,
}

local function format_now(): ClockSnapshot
    local tcfg = config.time
    local ts = os.time()
    return {
        time = os.date(tcfg.format, ts) :: string,
        date = os.date(tcfg.date_format, ts) :: string,
        short_date = os.date(tcfg.short_date_format, ts) :: string,
        date_with_year = os.date(tcfg.date_with_year_format, ts) :: string,
        unix = ts,
    }
end

local now_sig = state.signal(format_now())
local tick_timer: number? = nil
local running = false

local clock = {
    now = now_sig,
}

local function schedule_next()
    if not running then
        return
    end
    local delay_ms: number
    if config.time.second_precision then
        delay_ms = 1000
    else
        local sec = tonumber(os.date("%S")) or 0
        delay_ms = math.max(250, (60 - sec) * 1000)
    end
    tick_timer = time.after(delay_ms, function()
        tick_timer = nil
        if not running then
            return
        end
        now_sig:set(format_now())
        schedule_next()
    end)
end

function clock.start()
    if running then
        return
    end
    running = true
    now_sig:set(format_now())
    schedule_next()
end

function clock.stop()
    running = false
    if tick_timer ~= nil then
        time.cancel(tick_timer)
        tick_timer = nil
    end
end

return clock
