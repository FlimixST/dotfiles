--!strict

local apps = require("@hati/apps")
local fs = require("@hati/fs")
local process = require("@hati/process")
local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")
local wm = require("@hati/wm")

local config = require("../../config")
local paths = require("../../lib/paths")
local text = require("../../lib/text")
local shell_state = require("../../services/shell_state")
local math_eval = require("./math_eval")

export type ResultKind = "app" | "math" | "clip" | "action" | "file" | "command" | "web" | "emoji"

export type ClipImageInfo = {
    ext: string,
    size: string,
    width: number,
    height: number,
}

export type SearchResult = {
    kind: ResultKind,
    name: string,
    type_label: string,
    verb: string,
    icon: string,
    payload: string,
    app_entry: apps.AppEntry?,
    footer: boolean?,
    clip_id: string?,
    clip_image: ClipImageInfo?,
}

export type PrefixStyle = {
    shape: string,
    icon: string,
}

export type SearchEngine = {
    results: state.Signal<{ SearchResult }>,
    clip_img_ver: state.Signal<number>,
    clip_image_path: (r: SearchResult) -> string?,
    reset: () -> (),
    update: (query: string) -> (),
    delete_clip: (line: string, query: string) -> (),
    activate: (r: SearchResult, set_query: (string) -> (), close_fn: () -> ()) -> (),
}

local M = {}

local MAX_APPS = 15
local MAX_DECODE_CONCURRENCY = 3

local IMAGE_EXTS: { [string]: boolean } = {
    png = true,
    jpg = true,
    jpeg = true,
    webp = true,
    bmp = true,
    gif = true,
}

local BUILTIN_ACTIONS = {
    { id = "wallpaper", label = "/wallpaper", desc = "Open wallpaper selector" },
    { id = "screenshot", label = "/screenshot", desc = "Capture screen region" },
    { id = "osk", label = "/osk", desc = "Toggle on-screen keyboard" },
    { id = "sidebar", label = "/sidebar", desc = "Toggle right sidebar" },
    { id = "reload", label = "/reload", desc = "Reload shell configuration" },
    { id = "wipeclipboard", label = "/wipeclipboard", desc = "Clear clipboard history" },
    { id = "recent", label = "/recent", desc = "Browse recent files" },
}

local EMOJI_LIST = {
    { code = ":)", name = "smile happy" },
    { code = "<3", name = "heart love" },
    { code = ":D", name = "grin laugh" },
    { code = ";)", name = "wink" },
    { code = ":(", name = "sad frown" },
    { code = ":/", name = "meh confused" },
    { code = "xD", name = "lol laugh" },
    { code = "o_O", name = "surprised shock" },
    { code = "^_^", name = "joy cute" },
    { code = "-_-", name = "blank tired" },
    { code = ">_<", name = "frustrated" },
    { code = "\\o/", name = "cheer celebrate" },
}

local function parse_clip_image(label: string): ClipImageInfo?
    local size_str, ext, w_str, h_str = label:match("^%[%[ binary data (.-) (%a+) (%d+)x(%d+) %]%]$")
    if size_str == nil or ext == nil or w_str == nil or h_str == nil then
        return nil
    end
    local ext_lower = ext:lower()
    if not IMAGE_EXTS[ext_lower] then
        return nil
    end
    return {
        ext = ext_lower,
        size = size_str,
        width = tonumber(w_str) or 0,
        height = tonumber(h_str) or 0,
    }
end

local function clean_prefix(q: string, pfx: string): string
    if #q > 0 and q:sub(1, 1) == pfx then
        return text.trim(q:sub(2))
    end
    return q
end

local function fuzzy_score(needle: string, hay_raw: string): number
    if #needle == 0 or #hay_raw == 0 then
        return -1
    end
    return apps.fuzzy_score(needle, hay_raw:lower())
end

local function percent_decode(s: string): string
    local out = s:gsub("%%(%x%x)", function(hex: string): string
        local n = tonumber(hex, 16)
        if n == nil then
            return ""
        end
        return string.char(n)
    end)
    return out
end

local function terminal_argv(extra: { string }): { string }
    local argv: { string } = {}
    local raw = config.apps.terminal
    for part in raw:gmatch("%S+") do
        argv[#argv + 1] = part
    end
    if #argv == 0 then
        argv[1] = "kitty"
    end
    for _, arg in ipairs(extra) do
        argv[#argv + 1] = arg
    end
    return argv
end

function M.prefix_style(q: string): PrefixStyle
    local c = if #q > 0 then q:sub(1, 1) else ""
    if c == "/" then
        return { shape = "pill", icon = "settings" }
    elseif c == ">" then
        return { shape = "clover_4", icon = "apps" }
    elseif c == ";" then
        return { shape = "gem", icon = "content_paste" }
    elseif c == ":" then
        return { shape = "sunny", icon = "mood" }
    elseif c == "=" then
        return { shape = "puffy_diamond", icon = "calculate" }
    elseif c == "$" then
        return { shape = "pixel_circle", icon = "code" }
    elseif c == "?" then
        return { shape = "soft_burst", icon = "public" }
    end
    return { shape = "cookie_7", icon = "search" }
end

function M.create(): SearchEngine
    local results_sig = state.signal({} :: { SearchResult })
    local clip_img_ver = state.signal(0)

    local clip_lines: { string } = {}
    local clip_loaded = false
    local clip_dir_ready = false
    local clip_img_paths: { [string]: string } = {}
    local clip_img_state: { [string]: string } = {}
    local decode_queue: { { id: string, line: string, path: string } } = {}
    local decode_active = 0

    local recent_files: { string } = {}
    local recent_loaded = false

    local file_hits: { string } = {}
    local file_for = ""
    local file_seq = 0
    local file_timer: number? = nil

    local last_query = ""

    local function cancel_t(id: number?): nil
        if id ~= nil then
            time.cancel(id)
        end
        return nil
    end

    local function pump_decode_queue()
        if not clip_dir_ready then
            paths.ensure_dir(paths.clip_cache)
            clip_dir_ready = true
        end
        while decode_active < MAX_DECODE_CONCURRENCY and #decode_queue > 0 do
            local job = table.remove(decode_queue, 1)
            if job == nil then
                break
            end
            clip_img_state[job.id] = "loading"
            decode_active += 1
            -- CLI: cliphist - decode binary clipboard image to cache file for preview
            process.exec({
                "sh",
                "-c",
                'printf "%s" "$1" | cliphist decode > "$2.tmp" && mv -f "$2.tmp" "$2"',
                "sh",
                job.line,
                job.path,
            }, function(ok: boolean)
                decode_active -= 1
                if ok and fs.exists(job.path) then
                    clip_img_paths[job.id] = job.path
                    clip_img_state[job.id] = "ready"
                    clip_img_ver:set(clip_img_ver:peek() + 1)
                else
                    clip_img_state[job.id] = "error"
                end
                pump_decode_queue()
            end)
        end
    end

    local function clip_image_path(r: SearchResult): string?
        local img = r.clip_image
        local cid = r.clip_id
        if img == nil or cid == nil or #cid == 0 then
            return nil
        end
        local cached = clip_img_paths[cid]
        if cached ~= nil then
            return cached
        end
        local path = paths.clip_cache .. "/" .. cid .. "." .. img.ext
        if fs.exists(path) then
            clip_img_paths[cid] = path
            clip_img_state[cid] = "ready"
            return path
        end
        if clip_img_state[cid] == nil then
            clip_img_state[cid] = "queued"
            decode_queue[#decode_queue + 1] = {
                id = cid,
                line = r.payload,
                path = path,
            }
            pump_decode_queue()
        end
        return nil
    end

    local function load_recent_files()
        recent_loaded = true
        recent_files = {}
        local xdg = fs.env("XDG_DATA_HOME")
        local base = if xdg ~= nil and #xdg > 0 then xdg else (paths.home .. "/.local/share")
        local xml = fs.read(base .. "/recently-used.xbel")
        if xml == nil or #xml == 0 then
            return
        end
        local found: { { mod: string, path: string } } = {}
        local pos = 1
        while true do
            local s = xml:find('<bookmark href="file://', pos, true)
            if s == nil then
                break
            end
            local tag_end = xml:find(">", s, true)
            if tag_end == nil then
                break
            end
            local tag = xml:sub(s, tag_end)
            local href = tag:match('href="file://([^"]+)"')
            local mod = tag:match('modified="([^"]+)"') or ""
            if href ~= nil then
                local p = percent_decode(href)
                if fs.exists(p) then
                    found[#found + 1] = { mod = mod, path = p }
                end
            end
            pos = tag_end + 1
        end
        table.sort(found, function(a, b)
            return a.mod > b.mod
        end)
        for i = 1, math.min(#found, 80) do
            recent_files[#recent_files + 1] = found[i].path
        end
    end

    local function load_clipboard(cb: () -> ())
        clip_loaded = true
        -- CLI: cliphist - list clipboard history entries
        process.exec({ "cliphist", "list" }, function(ok: boolean, res: process.ExecResult)
            clip_lines = {}
            if ok and type(res.stdout) == "string" then
                for line in res.stdout:gmatch("[^\r\n]+") do
                    if #line > 0 then
                        clip_lines[#clip_lines + 1] = line
                    end
                    if #clip_lines >= 200 then
                        break
                    end
                end
            end
            cb()
        end)
    end

    local function file_row(path: string): SearchResult
        local name = path:match("([^/]+)$") or path
        local home = paths.home
        local dir = path:match("^(.*)/[^/]+$") or "/"
        if #home > 0 and dir:sub(1, #home) == home then
            dir = "~" .. dir:sub(#home + 1)
        end
        return {
            kind = "file",
            name = name,
            type_label = dir,
            verb = "Open",
            icon = "description",
            payload = path,
        }
    end

    local function rebuild(query: string)
        last_query = query
        local q = text.trim(query)
        if #q == 0 then
            results_sig:set({})
            return
        end

        local out: { SearchResult } = {}
        local first = q:sub(1, 1)

        local function push(r: SearchResult)
            out[#out + 1] = r
        end

        local function push_actions()
            for _, act in ipairs(BUILTIN_ACTIONS) do
                if act.label:sub(1, #q) == q or q:sub(1, #act.label) == act.label then
                    push({
                        kind = "action",
                        name = if q:sub(1, #act.label) == act.label then q else act.label,
                        type_label = act.desc,
                        verb = "Run",
                        icon = "settings",
                        payload = act.id,
                    })
                end
            end
        end

        if first == ";" then
            if not clip_loaded then
                load_clipboard(function()
                    if last_query == query then
                        rebuild(query)
                    end
                end)
            end
            local needle = clean_prefix(q, ";"):lower()
            local hits: { { score: number, line: string } } = {}
            for _, line in ipairs(clip_lines) do
                local tab = line:find("\t", 1, true)
                local label = if tab then line:sub(tab + 1) else line
                local img = parse_clip_image(label)
                local hay = if img ~= nil then ("image " .. img.ext .. " " .. label) else label
                local sc = if #needle == 0 then 1 else fuzzy_score(needle, hay)
                if sc > 0 then
                    hits[#hits + 1] = { score = sc, line = line }
                end
            end
            if #needle > 0 then
                table.sort(hits, function(a, b)
                    return a.score > b.score
                end)
            end
            for i = 1, math.min(#hits, 100) do
                local line = hits[i].line
                local tab = line:find("\t", 1, true)
                local cid = if tab then line:sub(1, tab - 1) else tostring(i)
                local label = if tab then line:sub(tab + 1) else line
                local img = parse_clip_image(label)
                if img ~= nil then
                    push({
                        kind = "clip",
                        name = img.ext:upper() .. " " .. tostring(img.width) .. "x" .. tostring(img.height),
                        type_label = "#" .. cid .. " - " .. img.size,
                        verb = "Copy",
                        icon = "image",
                        payload = line,
                        clip_id = cid,
                        clip_image = img,
                    })
                else
                    if #label > 160 then
                        label = label:sub(1, 160) .. "..."
                    end
                    push({
                        kind = "clip",
                        name = label,
                        type_label = "#" .. cid,
                        verb = "Copy",
                        icon = "content_paste",
                        payload = line,
                        clip_id = cid,
                    })
                end
            end
        elseif first == ":" then
            local needle = clean_prefix(q, ":"):lower()
            for _, item in ipairs(EMOJI_LIST) do
                if #needle == 0 or fuzzy_score(needle, item.name) > 0 then
                    push({
                        kind = "emoji",
                        name = item.code .. "  " .. item.name,
                        type_label = "Kaomoji",
                        verb = "Copy",
                        icon = "mood",
                        payload = item.code,
                    })
                end
            end
        elseif first == "/" and q:sub(1, 7) == "/recent" then
            if not recent_loaded then
                load_recent_files()
            end
            local needle = text.trim(q:sub(8)):lower()
            for _, path in ipairs(recent_files) do
                local base = path:match("([^/]+)$") or path
                if #needle == 0 or fuzzy_score(needle, base) > 0 then
                    push(file_row(path))
                end
                if #out >= 40 then
                    break
                end
            end
        elseif first == "/" then
            push_actions()
        else
            local is_math = math_eval.looks_like_math(q)
            local is_shell = first == "$"
            local is_web = first == "?"

            if is_math then
                local expr = if first == "=" then clean_prefix(q, "=") else q
                local math_val = math_eval.eval(expr)
                if math_val ~= nil and #math_val > 0 then
                    push({
                        kind = "math",
                        name = math_val,
                        type_label = "Math result",
                        verb = "Copy",
                        icon = "calculate",
                        payload = math_val,
                    })
                end
            end

            if is_shell then
                local cmd = clean_prefix(q, "$")
                if #cmd > 0 then
                    push({
                        kind = "command",
                        name = cmd,
                        type_label = "Command",
                        verb = "Run",
                        icon = "code",
                        payload = cmd,
                    })
                end
            elseif is_web then
                local term = clean_prefix(q, "?")
                if #term > 0 then
                    push({
                        kind = "web",
                        name = term,
                        type_label = "Web search",
                        verb = "Search",
                        icon = "public",
                        payload = term,
                    })
                end
            end

            local app_needle = clean_prefix(q, ">"):lower()
            local matched_apps = apps.search(app_needle, MAX_APPS)
            local app_count = #matched_apps
            local first_batch = math.min(app_count, 4)
            for i = 1, first_batch do
                local e = matched_apps[i]
                push({
                    kind = "app",
                    name = e.name,
                    type_label = "App",
                    verb = "Open",
                    icon = e.icon,
                    payload = e.id,
                    app_entry = e,
                })
            end

            if not is_math and not is_shell and not is_web and #app_needle >= 2 then
                if not recent_loaded then
                    load_recent_files()
                end
                local seen_files: { [string]: boolean } = {}
                local recent_shown = 0
                for _, path in ipairs(recent_files) do
                    if recent_shown >= 3 then
                        break
                    end
                    local base = path:match("([^/]+)$") or path
                    if fuzzy_score(app_needle, base) > 0 then
                        seen_files[path] = true
                        push(file_row(path))
                        recent_shown += 1
                    end
                end

                if #app_needle >= 3 then
                    if app_needle ~= file_for then
                        file_for = app_needle
                        file_seq += 1
                        local seq = file_seq
                        file_timer = cancel_t(file_timer)
                        file_timer = time.after(140, function()
                            file_timer = nil
                            -- CLI: fd - search files under home directory
                            process.exec({
                                "fd",
                                "--max-results",
                                "6",
                                "--max-depth",
                                "4",
                                "--ignore-case",
                                "--fixed-strings",
                                app_needle,
                                paths.home,
                            }, function(ok: boolean, res: process.ExecResult)
                                if seq ~= file_seq then
                                    return
                                end
                                file_hits = {}
                                if ok and type(res.stdout) == "string" then
                                    for line in res.stdout:gmatch("[^\r\n]+") do
                                        if #line > 0 then
                                            file_hits[#file_hits + 1] = line
                                        end
                                    end
                                end
                                if last_query == query then
                                    rebuild(query)
                                end
                            end)
                        end)
                    end
                    for _, path in ipairs(file_hits) do
                        if not seen_files[path] then
                            seen_files[path] = true
                            push(file_row(path))
                        end
                    end
                end
            end

            for i = first_batch + 1, app_count do
                local e = matched_apps[i]
                push({
                    kind = "app",
                    name = e.name,
                    type_label = "App",
                    verb = "Open",
                    icon = e.icon,
                    payload = e.id,
                    app_entry = e,
                })
            end

            if not is_shell then
                push({
                    kind = "command",
                    name = q,
                    type_label = "Command",
                    verb = "Run",
                    icon = "code",
                    payload = q,
                    footer = true,
                })
            end
            if not is_web then
                push({
                    kind = "web",
                    name = q,
                    type_label = "Web search",
                    verb = "Search",
                    icon = "public",
                    payload = q,
                    footer = true,
                })
            end
        end

        results_sig:set(out)
    end

    local function reset()
        last_query = ""
        clip_loaded = false
        recent_loaded = false
        for id, st in pairs(clip_img_state) do
            if st == "error" then
                clip_img_state[id] = nil
            end
        end
        file_hits = {}
        file_for = ""
        file_timer = cancel_t(file_timer)
        results_sig:set({})
    end

    local function delete_clip(line: string, query: string)
        local tab = line:find("\t", 1, true)
        local cid = if tab then line:sub(1, tab - 1) else nil
        if cid ~= nil then
            local cached = clip_img_paths[cid]
            clip_img_paths[cid] = nil
            clip_img_state[cid] = nil
            if cached ~= nil then
                fs.remove(cached)
            end
        end
        -- CLI: cliphist - remove entry from clipboard history
        process.exec({
            "sh",
            "-c",
            'printf "%s" "$1" | cliphist delete',
            "sh",
            line,
        }, function()
            clip_loaded = false
            rebuild(query)
        end)
    end

    local function activate(r: SearchResult, set_query: (string) -> (), close_fn: () -> ())
        if r.kind == "action" and r.payload == "recent" then
            set_query("/recent ")
            return
        end

        if r.kind == "app" and r.app_entry ~= nil then
            local entry = r.app_entry
            if entry.terminal then
                local cmd = entry.exec:gsub("%%[fFuUdDnNickvm]", "")
                -- CLI: terminal - launch terminal desktop entry
                process.spawn(terminal_argv({ "-e", "sh", "-c", cmd }), { detached = true })
            else
                apps.launch(entry)
            end
            close_fn()
        elseif r.kind == "math" or r.kind == "emoji" then
            ui.clipboard_set(r.payload)
            close_fn()
        elseif r.kind == "clip" then
            if r.clip_image ~= nil then
                -- CLI: cliphist, wl-copy - decode and copy binary clipboard image
                process.spawn({
                    "sh",
                    "-c",
                    'printf "%s" "$1" | cliphist decode | wl-copy',
                    "sh",
                    r.payload,
                })
            else
                -- CLI: cliphist - decode text clipboard entry before setting clipboard
                process.exec({
                    "sh",
                    "-c",
                    'printf "%s" "$1" | cliphist decode',
                    "sh",
                    r.payload,
                }, function(ok: boolean, res: process.ExecResult)
                    if ok and type(res.stdout) == "string" then
                        ui.clipboard_set(res.stdout)
                    end
                end)
            end
            close_fn()
        elseif r.kind == "file" then
            -- CLI: xdg-open - open file with default desktop handler
            process.spawn({ "xdg-open", r.payload }, { detached = true })
            close_fn()
        elseif r.kind == "command" then
            local cmd = r.payload
            if cmd:sub(1, 4) == "sudo" then
                -- CLI: terminal - run privileged command in interactive shell
                process.spawn(terminal_argv({ "-e", "sh", "-c", cmd .. "; exec sh" }), { detached = true })
            else
                -- CLI: sh - run shell command from launcher
                process.spawn({ "sh", "-c", cmd }, { detached = true })
            end
            close_fn()
        elseif r.kind == "web" then
            local url = "https://www.google.com/search?q=" .. text.url_encode(r.payload)
            -- CLI: xdg-open - open web search URL in default browser
            process.spawn({ "xdg-open", url }, { detached = true })
            close_fn()
        elseif r.kind == "action" then
            local act = r.payload
            if act == "wallpaper" then
                close_fn()
                shell_state.open("wallpaper_selector", true)
            elseif act == "screenshot" then
                close_fn()
                shell_state.open("region_selector", false)
            elseif act == "osk" then
                close_fn()
                shell_state.toggle("osk", false)
            elseif act == "sidebar" then
                close_fn()
                shell_state.open("sidebar_right", true)
            elseif act == "reload" then
                close_fn()
                wm.reload()
            elseif act == "wipeclipboard" then
                clip_img_paths = {}
                clip_img_state = {}
                clip_dir_ready = false
                -- CLI: cliphist - wipe clipboard history database and image cache
                process.spawn({ "sh", "-c", 'cliphist wipe && rm -rf "$1"', "sh", paths.clip_cache })
                close_fn()
            end
        end
    end

    return {
        results = results_sig,
        clip_img_ver = clip_img_ver,
        clip_image_path = clip_image_path,
        reset = reset,
        update = rebuild,
        delete_clip = delete_clip,
        activate = activate,
    }
end

return M
