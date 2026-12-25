--!strict

local ipc = require("@hati/ipc")
local time = require("@hati/time")
local ui = require("@hati/ui")
local wm = require("@hati/wm")

local paths = require("../../lib/paths")
local text = require("../../lib/text")
local icons = require("../../theme/icons")

export type MonitorItem = {
    raw: string,
    output_name: string,
    name: string,
    shot: ui.Pixmap?,
}

export type WindowItem = {
    raw: string,
    title: string,
    foreign_id: string,
    win_id: string,
    app_id: string,
    icon_path: string?,
}

export type ServerCallbacks = {
    on_request: (conn: ipc.IpcConn, mons: { MonitorItem }, wins: { WindowItem }) -> (),
    on_disconnect: (conn: ipc.IpcConn) -> (),
}

local SOCK_NAME = "hati-screencast-picker.sock"

local function clean_monitor_desc(raw_desc: string): string
    local d = text.trim(raw_desc)
    d = d:gsub("%s*%([^()]*%)%s*$", "")
    d = d:gsub("%s+0x[%da-fA-F]+$", "")
    return text.trim(d)
end

local function find_matching_window(
    windows: { wm.WindowInfo },
    foreign_id: string,
    title: string
): wm.WindowInfo?
    if foreign_id ~= "" then
        for _, w in ipairs(windows) do
            if w.id == foreign_id then
                return w
            end
        end
    end
    if title ~= "" then
        for _, w in ipairs(windows) do
            if w.title == title then
                return w
            end
        end
    end
    return nil
end

local picker_ipc = {}

function picker_ipc.socket_path(): string
    return paths.runtime .. "/" .. SOCK_NAME
end

function picker_ipc.parse_entries(raw_text: string): ({ MonitorItem }, { WindowItem })
    local mons: { MonitorItem } = {}
    local wins: { WindowItem } = {}
    local wm_windows = wm.windows:peek()

    for line in (raw_text .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        local stripped = text.trim(line)
        if stripped ~= "" then
            if line:sub(1, 9) == "Monitor: " then
                local rest = line:sub(10)
                local space_idx = rest:find(" ", 1, true)
                local output_name = if space_idx ~= nil then rest:sub(1, space_idx - 1) else rest
                local raw_desc = if space_idx ~= nil then rest:sub(space_idx + 1) else ""
                local display_name = clean_monitor_desc(raw_desc)
                if display_name == "" then
                    display_name = output_name
                end
                local shot = ui.capture.output(output_name)
                mons[#mons + 1] = {
                    raw = line,
                    output_name = output_name,
                    name = display_name,
                    shot = shot,
                }
            elseif line:sub(1, 8) == "Window: " then
                local rest = line:sub(9)
                local title = rest
                local foreign_id = ""
                local m_title, m_id = rest:match("^(.*)%s+%(([^()]+)%)$")
                if m_title ~= nil and m_id ~= nil then
                    title = text.trim(m_title)
                    foreign_id = text.trim(m_id)
                end
                local meta = find_matching_window(wm_windows, foreign_id, title)
                local app_id = if meta ~= nil then meta.app_id else ""
                local win_id = if meta ~= nil then meta.id else foreign_id
                local icon_path = icons.for_app(app_id, if meta ~= nil then meta.icon else nil)
                local display_title = if title ~= "" then title elseif app_id ~= "" then app_id else "Window"
                wins[#wins + 1] = {
                    raw = line,
                    title = display_title,
                    foreign_id = foreign_id,
                    win_id = win_id,
                    app_id = app_id,
                    icon_path = icon_path,
                }
            end
        end
    end

    return mons, wins
end

function picker_ipc.release_shots(mons: { MonitorItem })
    for _, m in ipairs(mons) do
        local shot = m.shot
        if shot ~= nil then
            pcall(function()
                shot:release()
            end)
            m.shot = nil
        end
    end
end

function picker_ipc.send_reply(conn: ipc.IpcConn, raw_line: string)
    pcall(function()
        conn:write(raw_line .. "\n")
    end)
    -- Delay closing slightly so the peer drains the reply line.
    time.after(60, function()
        pcall(function()
            conn:close()
        end)
    end)
end

function picker_ipc.listen(callbacks: ServerCallbacks): ipc.IpcServer?
    local srv = ipc.listen(picker_ipc.socket_path(), function(conn: ipc.IpcConn)
        local buf = ""
        local opened = false
        conn:on_data(function(chunk: string)
            if opened then
                return
            end
            buf = buf .. chunk
            local nul = buf:find("\0", 1, true)
            if nul ~= nil then
                opened = true
                local payload = buf:sub(1, nul - 1)
                local mons, wins = picker_ipc.parse_entries(payload)
                callbacks.on_request(conn, mons, wins)
            end
        end)
        conn:on_close(function()
            callbacks.on_disconnect(conn)
        end)
    end)
    return srv
end

return picker_ipc
