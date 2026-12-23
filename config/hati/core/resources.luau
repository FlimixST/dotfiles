--!strict

local sysinfo = require("@hati/sysinfo")

export type ResourcesSnapshot = sysinfo.SysSnapshot

local resources = {
    data = sysinfo.snapshot,
}

function resources.format_gb(gb: number): string
    if gb >= 100 then
        return string.format("%.0f", gb)
    end
    return string.format("%.1f", gb)
end

function resources.format_rate(bps: number): (string, string)
    local units = { "B/s", "KB/s", "MB/s", "GB/s" }
    local v = math.max(0, bps)
    local u = 1
    while v >= 1000 and u < 4 do
        v /= 1000
        u += 1
    end
    local num = if u >= 3 and v < 100 then string.format("%.1f", v) else string.format("%.0f", v)
    return num, units[u]
end

function resources.start()
    sysinfo.set_interval(1500)
    sysinfo.snapshot:peek()
end

function resources.stop()
    sysinfo.stop()
end

return resources
