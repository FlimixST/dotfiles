--!strict

local apps = require("@hati/apps")
local fs = require("@hati/fs")
local ipc = require("@hati/ipc")
local m3e = require("@hati/m3e")
local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")
local wm = require("@hati/wm")

local screencast_picker = {}

type MonitorItem = {
    raw: string,
    output_name: string,
    name: string,
    shot: any?,
}

type WindowItem = {
    raw: string,
    title: string,
    foreign_id: string,
    win_id: string,
    app_id: string,
    icon_path: string?,
}

local function focused_output(outputs: { any }): any
    for _, o in ipairs(outputs) do
        if o.focused then
            return o
        end
    end
    return outputs[1]
end

local function normalize_id(s: string): string
    return s:lower():gsub("%.desktop$", "")
end

local function resolve_app_icon(ctx: any, app_id: string, explicit_icon: string?): string?
    if type(explicit_icon) == "string" and explicit_icon ~= "" then
        local found = ctx.icons.resolve(explicit_icon)
        if found ~= nil then
            return found
        end
    end
    if app_id ~= "" then
        local norm = normalize_id(app_id)
        for _, entry in ipairs(apps.list()) do
            local eid = normalize_id(entry.id or "")
            local ewm = normalize_id(entry.wm_class or "")
            if eid == norm or (ewm ~= "" and ewm == norm) then
                if type(entry.icon) == "string" and entry.icon ~= "" then
                    local found = ctx.icons.resolve(entry.icon)
                    if found ~= nil then
                        return found
                    end
                end
                break
            end
        end
        local direct = ctx.icons.resolve(app_id)
        if direct ~= nil then
            return direct
        end
        local tail = norm:match("([^%.]+)$")
        if tail ~= nil and tail ~= norm then
            return ctx.icons.resolve(tail)
        end
    end
    return nil
end

local function truncate_utf8(text: string, max_chars: number): string
    local len = utf8.len(text)
    if len == nil then
        if #text <= max_chars then
            return text
        end
        return text:sub(1, math.max(1, max_chars - 3)) .. "..."
    end
    if len <= max_chars then
        return text
    end
    local cut = utf8.offset(text, math.max(2, max_chars - 2))
    if cut == nil then
        return text
    end
    return text:sub(1, cut - 1) .. "..."
end

local function trim(s: string): string
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function clean_monitor_desc(raw_desc: string): string
    local d = trim(raw_desc)
    d = d:gsub("%s*%([^()]*%)%s*$", "")
    d = d:gsub("%s+0x[%da-fA-F]+$", "")
    return trim(d)
end

local function find_matching_window(windows: { any }, foreign_id: string, title: string): any
    if foreign_id ~= "" then
        for _, w in ipairs(windows) do
            if tostring(w.id or "") == foreign_id then
                return w
            end
        end
    end
    if title ~= "" then
        for _, w in ipairs(windows) do
            if tostring(w.title or "") == title then
                return w
            end
        end
    end
    return nil
end

local function parse_entries(ctx: any, raw_text: string): ({ MonitorItem }, { WindowItem })
    local mons: { MonitorItem } = {}
    local wins: { WindowItem } = {}
    local wm_windows = wm.windows:peek()

    for line in (raw_text .. "\n"):gmatch("([^\r\n]*)\r?\n") do
        local stripped = trim(line)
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
                    title = trim(m_title)
                    foreign_id = trim(m_id)
                end
                local meta = find_matching_window(wm_windows, foreign_id, title)
                local app_id = if meta ~= nil then tostring(meta.app_id or "") else ""
                local win_id = if meta ~= nil then tostring(meta.id or "") else foreign_id
                local icon_path = resolve_app_icon(ctx, app_id, if meta ~= nil then meta.icon else nil)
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

function screencast_picker.create(shell: any)
    return {
        name = "screencast_picker",
        start = function(_ctx: any)
            local runtime_dir = fs.env("XDG_RUNTIME_DIR") or "/tmp"
            local sock_path = runtime_dir .. "/hati-screencast-picker.sock"

            local active_tab_sig = state.signal(0)
            local monitors_sig = state.signal({} :: { MonitorItem })
            local windows_sig = state.signal({} :: { WindowItem })

            local win: any = nil
            local pending_conn: any = nil
            local active_mons: { MonitorItem } = {}
            local previews_running = false

            local function release_shots()
                for _, m in ipairs(active_mons) do
                    if m.shot ~= nil and m.shot.release ~= nil then
                        pcall(function()
                            m.shot:release()
                        end)
                        m.shot = nil
                    end
                end
                active_mons = {}
            end

            local function close_ui()
                if previews_running then
                    previews_running = false
                    pcall(wm.stop_previews)
                end
                if win ~= nil then
                    local w = win
                    win = nil
                    pcall(function()
                        w:delete()
                    end)
                end
                release_shots()
                monitors_sig:set({})
                windows_sig:set({})
            end

            local function finish_selection(raw_line: string)
                local conn = pending_conn
                pending_conn = nil
                close_ui()
                if conn ~= nil then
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
            end

            local function cancel_selection()
                finish_selection("")
            end

            local function open_picker(conn: any, raw_text: string)
                if pending_conn ~= nil then
                    cancel_selection()
                end
                pending_conn = conn

                local mons, wins = parse_entries(shell, raw_text)
                if #mons == 0 and #wins == 0 then
                    cancel_selection()
                    return
                end

                active_mons = mons
                monitors_sig:set(mons)
                windows_sig:set(wins)
                active_tab_sig:set(if #mons > 0 then 0 else 1)

                if #wins > 0 and wm.previews_available() then
                    wm.start_previews()
                    previews_running = true
                end

                local out_list = wm.outputs:peek()
                local mon = focused_output(out_list)
                local out_name = if mon ~= nil and type(mon.name) == "string" and mon.name ~= "" then mon.name else nil
                local scr_w = if mon ~= nil and mon.width and mon.width > 0 then mon.width else 1920
                local scr_h = if mon ~= nil and mon.height and mon.height > 0 then mon.height else 1080
                local card_w = math.min(scr_w - 64, 780)
                local max_card_h = math.min(scr_h - 96, 640)

                win = ui.window({
                    layer = "overlay",
                    anchor = { "top", "bottom", "left", "right" },
                    exclusive_zone = -1,
                    keyboard = "exclusive",
                    background = { 0, 0, 0, 0 },
                    output = out_name,
                    namespace = "hati:screencastPicker",
                }, function()
                    local colors = shell.appearance.colors:get()
                    local rounding = shell.appearance.rounding
                    local fonts = shell.fonts
                    local cur_tab = active_tab_sig:get()
                    local cur_mons = monitors_sig:get()
                    local cur_wins = windows_sig:get()
                    local _rev = wm.previews_revision:get()

                    local pad = 20
                    local gap = 16
                    local col_gap = 14
                    local grid_w = card_w - pad * 2
                    local chrome_h = pad * 2 + 38 + 36 + gap * 2
                    local max_grid_h = math.max(220, max_card_h - chrome_h)

                    local function render_tab(idx: number, label: string, icon_name: string)
                        local selected = cur_tab == idx
                        local t_key = "scp_tab_" .. tostring(idx)
                        local inter = ui.interaction(t_key)
                        local bg_col = if selected
                            then (if inter.hovered then colors.primary_container_hover else colors.primary_container)
                            else (if inter.hovered then colors.layer2_hover else { 0, 0, 0, 0 })
                        local fg_col = if selected then colors.on_primary_container else colors.on_layer1

                        return ui.row({
                            key = t_key,
                            height = 30,
                            padding_x = 14,
                            radius = rounding.full,
                            background = bg_col,
                            gap = 6,
                            align = "center",
                            justify = "center",
                            on_click = function()
                                active_tab_sig:set(idx)
                            end,
                        }, {
                            ui.icon(shell.icon_pack.get(icon_name, "broken"), {
                                size = 16,
                                color = fg_col,
                            }),
                            ui.text(label, {
                                font = if selected then fonts.medium else fonts.main,
                                font_size = 13,
                                color = fg_col,
                            }),
                        })
                    end

                    local header = ui.row({
                        width = "100%",
                        height = 38,
                        align = "center",
                        justify = "space_between",
                    }, {
                        ui.row({
                            gap = 10,
                            align = "center",
                        }, {
                            ui.icon(shell.icon_pack.get("screencast", "broken"), {
                                size = 22,
                                color = colors.primary,
                            }),
                            ui.text("Share screen", {
                                font = fonts.title,
                                font_size = 18,
                                color = colors.on_layer0,
                            }),
                        }),
                        ui.row({
                            gap = 10,
                            align = "center",
                        }, {
                            ui.row({
                                height = 38,
                                padding = 4,
                                radius = rounding.full,
                                background = colors.layer1,
                                border_width = 1,
                                border_color = colors.layer0_border,
                                gap = 4,
                                align = "center",
                            }, {
                                render_tab(0, "Screens (" .. tostring(#cur_mons) .. ")", "monitor"),
                                render_tab(1, "Windows (" .. tostring(#cur_wins) .. ")", "window-frame"),
                            }),
                            m3e.icon_button({
                                key = "scp_close_btn",
                                icon = shell.icon_pack.get("close-circle", "broken"),
                                size = 36,
                                icon_size = 20,
                                variant = "tonal",
                                on_click = cancel_selection,
                            }),
                        }),
                    })

                    local grid_rows: { any } = {}
                    local natural_grid_h = 240

                    if cur_tab == 0 then
                        local cols = if #cur_mons <= 1 then 1 else 2
                        local cell_w = math.floor((grid_w - (cols - 1) * col_gap) / cols)
                        local preview_w = math.max(120, cell_w - 20)
                        local preview_h = math.floor(preview_w * 9 / 16)
                        local cell_h = preview_h + 50
                        local row_count = math.max(1, math.ceil(#cur_mons / cols))
                        natural_grid_h = row_count * cell_h + (row_count - 1) * col_gap

                        for i = 1, #cur_mons, cols do
                            local row_items: { any } = {}
                            for c = 0, cols - 1 do
                                local item = cur_mons[i + c]
                                if item ~= nil then
                                    local k = "scp_mon_" .. tostring(i + c)
                                    local inter = ui.interaction(k)
                                    local card_bg = if inter.pressed
                                        then colors.primary_container
                                        elseif inter.hovered then colors.layer2_hover
                                        else colors.layer1
                                    local card_border = if inter.hovered or inter.pressed
                                        then colors.primary
                                        else colors.layer0_border
                                    local preview_child: any
                                    if item.shot ~= nil then
                                        preview_child = ui.image(item.shot.uri, {
                                            width = preview_w - 2,
                                            height = preview_h - 2,
                                            fit = "cover",
                                            radius = rounding.small - 1,
                                        })
                                    else
                                        preview_child = ui.icon(shell.icon_pack.get("monitor", "broken"), {
                                            size = 40,
                                            color = colors.on_layer1,
                                        })
                                    end
                                    row_items[#row_items + 1] = ui.column({
                                        key = k,
                                        width = cell_w,
                                        height = cell_h,
                                        padding = 10,
                                        gap = 8,
                                        radius = rounding.normal,
                                        background = card_bg,
                                        border_width = 1,
                                        border_color = card_border,
                                        on_click = function()
                                            finish_selection(item.raw)
                                        end,
                                    }, {
                                        ui.box({
                                            width = preview_w,
                                            height = preview_h,
                                            radius = rounding.small,
                                            background = colors.layer2,
                                            border_width = 1,
                                            border_color = colors.layer0_border,
                                            align = "center",
                                            justify = "center",
                                            clip = true,
                                        }, { preview_child }),
                                        ui.row({
                                            width = "100%",
                                            height = 22,
                                            gap = 8,
                                            align = "center",
                                        }, {
                                            ui.icon(shell.icon_pack.get("monitor", "broken"), {
                                                size = 18,
                                                color = colors.primary,
                                            }),
                                            ui.text(truncate_utf8(item.name, 34), {
                                                font = fonts.medium,
                                                font_size = 14,
                                                color = colors.on_layer0,
                                            }),
                                        }),
                                    })
                                else
                                    row_items[#row_items + 1] = ui.box({ width = cell_w, height = cell_h })
                                end
                            end
                            grid_rows[#grid_rows + 1] = ui.row({
                                width = "100%",
                                gap = col_gap,
                            }, row_items)
                        end
                    else
                        local cols = 2
                        local cell_w = math.floor((grid_w - col_gap) / cols)
                        local preview_w = math.max(120, cell_w - 20)
                        local preview_h = math.floor(preview_w * 9 / 16)
                        local cell_h = preview_h + 50

                        if #cur_wins == 0 then
                            natural_grid_h = 220
                            grid_rows[#grid_rows + 1] = ui.box({
                                width = "100%",
                                height = natural_grid_h,
                                align = "center",
                                justify = "center",
                            }, {
                                ui.text("No windows available", {
                                    font = fonts.main,
                                    font_size = 14,
                                    color = colors.subtext,
                                }),
                            })
                        else
                            local row_count = math.max(1, math.ceil(#cur_wins / cols))
                            natural_grid_h = row_count * cell_h + (row_count - 1) * col_gap

                            for i = 1, #cur_wins, cols do
                                local row_items: { any } = {}
                                for c = 0, cols - 1 do
                                    local item = cur_wins[i + c]
                                    if item ~= nil then
                                        local k = "scp_win_" .. tostring(i + c)
                                        local inter = ui.interaction(k)
                                        local card_bg = if inter.pressed
                                            then colors.primary_container
                                            elseif inter.hovered then colors.layer2_hover
                                            else colors.layer1
                                        local card_border = if inter.hovered or inter.pressed
                                            then colors.primary
                                            else colors.layer0_border

                                        local fallback_icon: any = if item.icon_path ~= nil
                                            then ui.image(item.icon_path, {
                                                width = 42,
                                                height = 42,
                                                fit = "contain",
                                            })
                                            else ui.icon(shell.icon_pack.get("window-frame", "broken"), {
                                                size = 36,
                                                color = colors.on_layer1,
                                            })

                                        local small_icon: any = if item.icon_path ~= nil
                                            then ui.image(item.icon_path, {
                                                width = 20,
                                                height = 20,
                                                fit = "contain",
                                            })
                                            else ui.icon(shell.icon_pack.get("window-frame", "broken"), {
                                                size = 18,
                                                color = colors.primary,
                                            })

                                        row_items[#row_items + 1] = ui.column({
                                            key = k,
                                            width = cell_w,
                                            height = cell_h,
                                            padding = 10,
                                            gap = 8,
                                            radius = rounding.normal,
                                            background = card_bg,
                                            border_width = 1,
                                            border_color = card_border,
                                            on_click = function()
                                                finish_selection(item.raw)
                                            end,
                                        }, {
                                            ui.box({
                                                width = preview_w,
                                                height = preview_h,
                                                radius = rounding.small,
                                                background = colors.layer2,
                                                border_width = 1,
                                                border_color = colors.layer0_border,
                                                align = "center",
                                                justify = "center",
                                                clip = true,
                                            }, {
                                                ui.window_preview({
                                                    id = item.win_id,
                                                    app_id = item.app_id,
                                                    title = item.title,
                                                }, {
                                                    width = preview_w - 2,
                                                    height = preview_h - 2,
                                                    radius = rounding.small - 1,
                                                    fit = "cover",
                                                }, {
                                                    ui.box({
                                                        width = preview_w - 2,
                                                        height = preview_h - 2,
                                                        align = "center",
                                                        justify = "center",
                                                    }, { fallback_icon }),
                                                }),
                                            }),
                                            ui.row({
                                                width = "100%",
                                                height = 22,
                                                gap = 8,
                                                align = "center",
                                            }, {
                                                small_icon,
                                                ui.text(truncate_utf8(item.title, 34), {
                                                    font = fonts.medium,
                                                    font_size = 14,
                                                    color = colors.on_layer0,
                                                }),
                                            }),
                                        })
                                    else
                                        row_items[#row_items + 1] = ui.box({ width = cell_w, height = cell_h })
                                    end
                                end
                                grid_rows[#grid_rows + 1] = ui.row({
                                    width = "100%",
                                    gap = col_gap,
                                }, row_items)
                            end
                        end
                    end

                    local grid_h = math.min(max_grid_h, natural_grid_h)
                    local card_h = grid_h + chrome_h
                    local cancel_inter = ui.interaction("scp_cancel_btn")

                    local footer = ui.row({
                        width = "100%",
                        height = 36,
                        align = "center",
                        justify = "space_between",
                    }, {
                        ui.text("Esc to cancel, Tab to switch", {
                            font = fonts.main,
                            font_size = 12,
                            color = colors.subtext,
                        }),
                        ui.box({
                            key = "scp_cancel_btn",
                            height = 36,
                            padding_x = 20,
                            radius = rounding.full,
                            background = if cancel_inter.hovered then colors.layer2_hover else colors.layer1,
                            border_width = 1,
                            border_color = colors.layer0_border,
                            align = "center",
                            justify = "center",
                            on_click = cancel_selection,
                        }, {
                            ui.text("Cancel", {
                                font = fonts.medium,
                                font_size = 14,
                                color = colors.on_layer1,
                            }),
                        }),
                    })

                    return ui.box({
                        key = "scp_backdrop",
                        width = "100%",
                        height = "100%",
                        background = { 0, 0, 0, 115 },
                        align = "center",
                        justify = "center",
                        on_click = cancel_selection,
                        on_key = function(name: string, _text: string, _mods: any)
                            if name == "Escape" then
                                cancel_selection()
                            elseif name == "Tab" or name == "ISO_Left_Tab" then
                                active_tab_sig:set(if active_tab_sig:peek() == 0 then 1 else 0)
                            end
                        end,
                    }, {
                        ui.column({
                            key = "scp_dialog_card",
                            width = card_w,
                            height = card_h,
                            padding = pad,
                            gap = gap,
                            radius = rounding.screen,
                            background = colors.layer0,
                            border_width = 1,
                            border_color = colors.layer0_border,
                            -- Absorb clicks inside the dialog so backdrop click does not cancel.
                            on_click = function() end,
                        }, {
                            header,
                            ui.scroll({
                                key = "scp_scroll_" .. tostring(cur_tab),
                                width = "100%",
                                height = grid_h,
                                gap = col_gap,
                            }, grid_rows),
                            footer,
                        }),
                    })
                end)
            end

            local srv = ipc.listen(sock_path, function(conn: any)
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
                        open_picker(conn, payload)
                    end
                end)
                conn:on_close(function()
                    if pending_conn == conn then
                        pending_conn = nil
                        close_ui()
                    end
                end)
            end)

            return function()
                cancel_selection()
                if srv ~= nil then
                    pcall(function()
                        srv:close()
                    end)
                end
            end
        end,
    }
end

return screencast_picker
