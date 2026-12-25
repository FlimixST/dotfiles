--!strict

local math_eval = {}

local CONSTANTS: { [string]: number } = {
    pi = math.pi,
    e = math.exp(1),
}

local FUNCTIONS: { [string]: (number) -> number } = {
    sqrt = math.sqrt,
    abs = math.abs,
    sin = math.sin,
    cos = math.cos,
    tan = math.tan,
    log = math.log,
    floor = math.floor,
    ceil = math.ceil,
    round = function(x: number): number
        return if x >= 0 then math.floor(x + 0.5) else math.ceil(x - 0.5)
    end,
}

type Parser = {
    src: string,
    len: number,
    pos: number,
    failed: boolean,
}

local function skip_ws(p: Parser)
    while p.pos <= p.len do
        local b = string.byte(p.src, p.pos)
        if b == 32 or b == 9 or b == 10 or b == 13 then
            p.pos += 1
        else
            break
        end
    end
end

local function peek(p: Parser): string
    skip_ws(p)
    if p.pos > p.len then
        return ""
    end
    return p.src:sub(p.pos, p.pos)
end

local parse_expr: (p: Parser) -> number
local parse_unary: (p: Parser) -> number

local function parse_number(p: Parser): number
    skip_ws(p)
    local start = p.pos
    local has_digit = false
    while p.pos <= p.len do
        local b = string.byte(p.src, p.pos)
        if b >= 48 and b <= 57 then
            has_digit = true
            p.pos += 1
        else
            break
        end
    end
    if p.pos <= p.len and p.src:sub(p.pos, p.pos) == "." then
        p.pos += 1
        while p.pos <= p.len do
            local b = string.byte(p.src, p.pos)
            if b >= 48 and b <= 57 then
                has_digit = true
                p.pos += 1
            else
                break
            end
        end
    end
    if not has_digit then
        p.failed = true
        return 0
    end
    if p.pos <= p.len then
        local e = p.src:sub(p.pos, p.pos)
        if e == "e" or e == "E" then
            local save = p.pos
            p.pos += 1
            if p.pos <= p.len then
                local sign = p.src:sub(p.pos, p.pos)
                if sign == "+" or sign == "-" then
                    p.pos += 1
                end
            end
            local exp_digits = false
            while p.pos <= p.len do
                local b = string.byte(p.src, p.pos)
                if b >= 48 and b <= 57 then
                    exp_digits = true
                    p.pos += 1
                else
                    break
                end
            end
            if not exp_digits then
                p.pos = save
            end
        end
    end
    local val = tonumber(p.src:sub(start, p.pos - 1))
    if val == nil then
        p.failed = true
        return 0
    end
    return val
end

local function parse_primary(p: Parser): number
    local ch = peek(p)
    if ch == "" then
        p.failed = true
        return 0
    end

    if ch == "(" then
        p.pos += 1
        local val = parse_expr(p)
        if peek(p) ~= ")" then
            p.failed = true
            return 0
        end
        p.pos += 1
        return val
    end

    local b = string.byte(ch, 1)
    if (b >= 48 and b <= 57) or ch == "." then
        return parse_number(p)
    end

    if (b >= 65 and b <= 90) or (b >= 97 and b <= 122) or b == 95 then
        local start = p.pos
        while p.pos <= p.len do
            local cb = string.byte(p.src, p.pos)
            if (cb >= 65 and cb <= 90) or (cb >= 97 and cb <= 122) or (cb >= 48 and cb <= 57) or cb == 95 then
                p.pos += 1
            else
                break
            end
        end
        local ident = p.src:sub(start, p.pos - 1):lower()
        if peek(p) == "(" then
            local fn = FUNCTIONS[ident]
            if fn == nil then
                p.failed = true
                return 0
            end
            p.pos += 1
            local arg = parse_expr(p)
            if peek(p) ~= ")" then
                p.failed = true
                return 0
            end
            p.pos += 1
            return fn(arg)
        end
        local cval = CONSTANTS[ident]
        if cval ~= nil then
            return cval
        end
        p.failed = true
        return 0
    end

    p.failed = true
    return 0
end

local function parse_power(p: Parser): number
    local left = parse_primary(p)
    if not p.failed and peek(p) == "^" then
        p.pos += 1
        local right = parse_unary(p)
        return left ^ right
    end
    return left
end

parse_unary = function(p: Parser): number
    local ch = peek(p)
    if ch == "-" then
        p.pos += 1
        return -parse_unary(p)
    elseif ch == "+" then
        p.pos += 1
        return parse_unary(p)
    end
    return parse_power(p)
end

local function parse_term(p: Parser): number
    local left = parse_unary(p)
    while not p.failed do
        local ch = peek(p)
        if ch == "*" then
            p.pos += 1
            left = left * parse_unary(p)
        elseif ch == "/" then
            p.pos += 1
            local denom = parse_unary(p)
            if denom == 0 then
                p.failed = true
                return 0
            end
            left = left / denom
        elseif ch == "%" then
            p.pos += 1
            local denom = parse_unary(p)
            if denom == 0 then
                p.failed = true
                return 0
            end
            left = left % denom
        else
            break
        end
    end
    return left
end

parse_expr = function(p: Parser): number
    local left = parse_term(p)
    while not p.failed do
        local ch = peek(p)
        if ch == "+" then
            p.pos += 1
            left = left + parse_term(p)
        elseif ch == "-" then
            p.pos += 1
            left = left - parse_term(p)
        else
            break
        end
    end
    return left
end

local function format_result(v: number): string?
    if v ~= v or math.abs(v) == math.huge then
        return nil
    end
    if v == 0 then
        return "0"
    end
    local rounded = math.floor(v + 0.5)
    if math.abs(v) < 1e15 and math.abs(v - rounded) < 1e-12 then
        if rounded == 0 then
            return "0"
        end
        return string.format("%.0f", rounded)
    end
    return string.format("%.10g", v)
end

function math_eval.looks_like_math(q: string): boolean
    if #q == 0 then
        return false
    end
    local first = q:sub(1, 1)
    if first == "=" then
        return true
    end
    if first == "/" or first == ">" or first == ";" or first == ":" or first == "$" or first == "?" then
        return false
    end
    if first:match("%d") ~= nil then
        return true
    end
    return q:find("[%+%-%*/%^%%%(%)]") ~= nil and q:find("%d") ~= nil
end

function math_eval.eval(expr: string): string?
    if #expr == 0 then
        return nil
    end
    local p: Parser = {
        src = expr,
        len = #expr,
        pos = 1,
        failed = false,
    }
    local val = parse_expr(p)
    skip_ws(p)
    if p.failed or p.pos <= p.len then
        return nil
    end
    return format_result(val)
end

return math_eval
