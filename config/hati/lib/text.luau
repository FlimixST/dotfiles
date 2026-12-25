--!strict

local text = {}

function text.trim(s: string): string
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

function text.truncate_utf8(s: string, max_chars: number): string
    if max_chars <= 0 then
        return ""
    end
    local ok, len = pcall(utf8.len, s)
    if not ok or len == nil then
        if #s <= max_chars then
            return s
        end
        if max_chars <= 3 then
            return s:sub(1, max_chars)
        end
        return s:sub(1, max_chars - 3) .. "..."
    end
    if len <= max_chars then
        return s
    end
    local keep = math.max(1, max_chars - 1)
    local offset = utf8.offset(s, keep + 1)
    if offset == nil then
        return s
    end
    return s:sub(1, offset - 1) .. "..."
end

function text.format_gb(gb: number): string
    if gb >= 100 then
        return string.format("%.0f GB", gb)
    end
    return string.format("%.1f GB", gb)
end

function text.format_rate(bps: number): string
    local v = math.max(0, bps)
    if v >= 1024 * 1024 then
        return string.format("%.1f MB/s", v / (1024 * 1024))
    elseif v >= 1024 then
        return string.format("%.0f KB/s", v / 1024)
    end
    return string.format("%.0f B/s", v)
end

function text.format_uptime(seconds: number): string
    local total = math.max(0, math.floor(seconds))
    local days = math.floor(total / 86400)
    local hours = math.floor((total % 86400) / 3600)
    local mins = math.floor((total % 3600) / 60)
    local parts: { string } = {}
    if days > 0 then
        parts[#parts + 1] = tostring(days) .. "d"
    end
    if hours > 0 then
        parts[#parts + 1] = tostring(hours) .. "h"
    end
    if mins > 0 or #parts == 0 then
        parts[#parts + 1] = tostring(mins) .. "m"
    end
    return table.concat(parts, ", ")
end

function text.hash_key(s: string): string
    local h1 = 5381
    local h2 = 2166136261
    for i = 1, #s do
        local b = string.byte(s, i)
        h1 = (h1 * 33 + b) % 4294967296
        h2 = ((h2 * 16777619) + b) % 4294967296
    end
    return string.format("%08x%08x", h1, h2)
end

function text.url_encode(s: string): string
    return (s:gsub("([^%w%-_%.~])", function(c: string): string
        return string.format("%%%02X", string.byte(c))
    end))
end

function text.shell_quote(s: string): string
    return "'" .. s:gsub("'", "'\\''") .. "'"
end

return text
