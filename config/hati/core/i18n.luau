--!strict

local fs = require("@hati/fs")
local json = require("@hati/json")
local state = require("@hati/state")

local config = require("./config")
local dirs = require("./dirs")

local KEEP_SUFFIX = "/*keep*/"

local table_signal = state.signal({} :: { [string]: string })
local lang_signal = state.signal("en_US")

local function detect_system_lang(): string
    local raw = fs.env("LC_ALL") or fs.env("LC_MESSAGES") or fs.env("LANG") or "en_US"
    local cleaned = raw:match("^([%a]+_[%a]+)") or raw:match("^([%a]+)") or "en_US"
    if cleaned == "C" or cleaned == "POSIX" then
        return "en_US"
    end
    return cleaned
end

local function list_languages(): { string }
    local entries = fs.list(dirs.translations)
    if entries == nil then
        return { "en_US" }
    end
    local langs: { string } = {}
    for _, name in ipairs(entries) do
        local stem = name:match("^(.+)%.json$")
        if stem ~= nil then
            langs[#langs + 1] = stem
        end
    end
    if #langs == 0 then
        return { "en_US" }
    end
    table.sort(langs)
    return langs
end

local function resolve_language(wanted: string, available: { string }): string
    for _, lang in ipairs(available) do
        if lang == wanted then
            return lang
        end
    end
    local prefix = wanted:match("^([^_.@-]+)")
    if prefix ~= nil then
        for _, lang in ipairs(available) do
            if lang:match("^([^_.@-]+)") == prefix then
                return lang
            end
        end
    end
    return "en_US"
end

local function load_file(lang: string): { [string]: string }
    local path = dirs.translations .. "/" .. lang .. ".json"
    local raw = fs.read(path)
    if raw == nil then
        return {}
    end
    local decoded = json.decode(raw)
    if type(decoded) ~= "table" then
        return {}
    end
    return decoded
end

local i18n = {
    language = lang_signal,
    available = list_languages,
}

function i18n.reload()
    local ui_lang = config.peek("language.ui")
    local wanted = if type(ui_lang) == "string" and ui_lang ~= "" and ui_lang ~= "auto"
        then ui_lang
        else detect_system_lang()
    local resolved = resolve_language(wanted, list_languages())
    lang_signal:set(resolved)
    table_signal:set(load_file(resolved))
end

function i18n.tr(key: string?): string
    if key == nil or key == "" then
        return ""
    end
    local dict = table_signal:get()
    local value = dict[key]
    if type(value) ~= "string" or value == "" then
        return key
    end
    if value:sub(-#KEEP_SUFFIX) == KEEP_SUFFIX then
        return (value:sub(1, -#KEEP_SUFFIX - 1):gsub("%s+$", ""))
    end
    return value
end

local stop_effect: (() -> ())? = nil

function i18n.init()
    i18n.reload()
    if stop_effect == nil then
        stop_effect = state.effect(function()
            local _ = config.get("language.ui")
            i18n.reload()
            return nil
        end)
    end
end

function i18n.stop()
    if stop_effect ~= nil then
        stop_effect()
        stop_effect = nil
    end
end

return i18n
