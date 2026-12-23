--!strict

local fs = require("@hati/fs")
local json = require("@hati/json")
local state = require("@hati/state")
local time = require("@hati/time")
local dirs = require("./dirs")

export type PersistentData = {
    compositor_signature: string,
    [string]: any,
}

local function make_defaults(): PersistentData
    return {
        compositor_signature = "",
    }
end

local data_signal = state.signal(make_defaults())
local ready_signal = state.signal(false)
local is_new_session_signal = state.signal(true)

local write_timer: number? = nil

local persistent = {
    data = data_signal,
    ready = ready_signal,
    is_new_session = is_new_session_signal,
}

local function write_now()
    write_timer = nil
    dirs.ensure_dir(dirs.shell_state)
    local encoded = json.encode(data_signal:peek())
    if encoded ~= nil then
        fs.write(dirs.states_file, encoded .. "\n")
    end
end

local function schedule_write()
    if write_timer ~= nil then
        time.cancel(write_timer)
    end
    write_timer = time.after(100, write_now)
end

function persistent.get(key: string): any
    return data_signal:get()[key]
end

function persistent.set(key: string, value: any)
    local current = data_signal:peek()
    local copy: any = {}
    for k, v in pairs(current) do
        copy[k] = v
    end
    copy[key] = value
    data_signal:set(copy)
    schedule_write()
end

function persistent.init()
    dirs.init()
    local next_data: any = make_defaults()
    local raw = fs.read(dirs.states_file)
    if raw ~= nil then
        local parsed = json.decode(raw)
        if type(parsed) == "table" then
            for k, v in pairs(parsed) do
                next_data[k] = v
            end
        end
    end

    local current_sig = fs.env("WAYLAND_DISPLAY") or ""
    local prev_sig = tostring(next_data.compositor_signature or "")
    is_new_session_signal:set(prev_sig ~= current_sig)
    next_data.compositor_signature = current_sig

    data_signal:set(next_data)
    ready_signal:set(true)
    schedule_write()
end

return persistent
