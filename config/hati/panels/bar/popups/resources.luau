--!strict

local fs = require("@hati/fs")
local m3e = require("@hati/m3e")
local network = require("@hati/network")
local state = require("@hati/state")
local sysinfo = require("@hati/sysinfo")
local ui = require("@hati/ui")

local text = require("../../../lib/text")
local theme = require("../../../theme")
local fonts = require("../../../theme/fonts")
local pill_tabs = require("../../../ui/pill_tabs")
local shaped_badge = require("../../../ui/shaped_badge")

local popup_mod = require("../popup")

local DEG = "\u{00B0}"
local POPUP_W = 340
local HERO_H = 136
local TILE_H = 78
local BODY_H = TILE_H * 2 + 8

local function split_value_unit(formatted: string): (string, string)
    local val, unit = formatted:match("^(%S+)%s+(.+)$")
    if val ~= nil and unit ~= nil then
        return val, unit
    end
    return formatted, ""
end

local function format_bytes(bytes: number): (string, string)
    if bytes < 1024 * 1024 then
        return tostring(math.floor(bytes / 1024 + 0.5)), "KB"
    elseif bytes < 1024 * 1024 * 1024 then
        return string.format("%.1f", bytes / (1024 * 1024)), "MB"
    end
    local gb = bytes / (1024 * 1024 * 1024)
    if gb >= 100 then
        return tostring(math.floor(gb + 0.5)), "GB"
    end
    return string.format("%.1f", gb), "GB"
end

local function is_virtual_iface(name: string): boolean
    return name == "lo"
        or name:sub(1, 3) == "br-"
        or name:sub(1, 4) == "veth"
        or name:sub(1, 5) == "virbr"
        or name:sub(1, 6) == "docker"
end

local function read_session_traffic(): (number, number)
    local raw = fs.read("/proc/net/dev")
    if raw == nil then
        return 0, 0
    end
    local rx_total = 0
    local tx_total = 0
    for line in raw:gmatch("[^\n]+") do
        local iface, rest = line:match("^%s*([^:]+):%s*(.+)$")
        if iface ~= nil and rest ~= nil and not is_virtual_iface(iface) then
            local cols: { number } = {}
            for num_str in rest:gmatch("%d+") do
                cols[#cols + 1] = tonumber(num_str) or 0
                if #cols >= 9 then
                    break
                end
            end
            if #cols >= 9 then
                rx_total += cols[1]
                tx_total += cols[9]
            end
        end
    end
    return rx_total, tx_total
end

local resources_popup = {}

function resources_popup.create(): { spec: popup_mod.PopupSpec, set_tab: (idx: number) -> () }
    local tabs_state = pill_tabs.create_state(0)
    local tab_sig = state.signal(0)
    local cached_rx = 0
    local cached_tx = 0
    local last_net_read = -10

    local function get_session_traffic(): (number, number)
        local now = os.clock()
        if now - last_net_read >= 1.0 then
            last_net_read = now
            cached_rx, cached_tx = read_session_traffic()
        end
        return cached_rx, cached_tx
    end

    local function set_tab(idx: number)
        local target = math.clamp(idx, 0, 3)
        if target == tab_sig:peek() then
            return
        end
        tabs_state.set_tab(target)
        tab_sig:set(target)
    end

    local function render_metric_tile(
        colors: theme.Palette,
        alpha: number,
        label: string,
        value: string,
        unit: string
    ): ui.Node
        local val_row: { ui.Node } = {
            ui.text(value, {
                font = fonts.numbers,
                font_size = 26,
                color = ui.with_alpha(colors.on_surface, alpha),
            }),
        }
        if unit ~= "" then
            val_row[#val_row + 1] = ui.text(unit, {
                font = fonts.main,
                font_size = 13,
                margin_bottom = 3,
                color = ui.with_alpha(colors.on_surface_variant, alpha),
            })
        end

        return ui.column({
            flex = 1,
            height = TILE_H,
            padding = 12,
            radius = 18,
            background = ui.with_alpha(colors.layer3, alpha),
            justify = "space_between",
        }, {
            ui.text(label, {
                font = fonts.medium,
                font_size = 12,
                color = ui.with_alpha(colors.on_surface_variant, alpha),
            }),
            ui.row({
                align = "end",
                gap = 4,
            }, val_row),
        })
    end

    local function render_ring_tile(
        colors: theme.Palette,
        alpha: number,
        key: string,
        label: string,
        fraction: number,
        accent: theme.RGBA
    ): ui.Node
        local clamped = math.clamp(fraction, 0, 1)

        return ui.row({
            flex = 1,
            height = TILE_H,
            padding = 12,
            radius = 18,
            background = ui.with_alpha(colors.layer3, alpha),
            justify = "space_between",
            align = "center",
        }, {
            ui.column({ height = "100%", justify = "space_between" }, {
                ui.text(label, {
                    font = fonts.medium,
                    font_size = 12,
                    color = ui.with_alpha(colors.on_surface_variant, alpha),
                }),
                ui.row({ align = "end", gap = 2 }, {
                    ui.text(tostring(math.floor(clamped * 100 + 0.5)), {
                        font = fonts.numbers,
                        font_size = 26,
                        color = ui.with_alpha(colors.on_surface, alpha),
                    }),
                    ui.text("%", {
                        font = fonts.main,
                        font_size = 13,
                        margin_bottom = 3,
                        color = ui.with_alpha(colors.on_surface_variant, alpha),
                    }),
                }),
            }),
            ui.box({ opacity = alpha }, {
                m3e.circular_progress({
                    key = key .. "_ring",
                    value = clamped,
                    size = 46,
                    thickness = 5,
                    color = accent,
                    track_color = colors.layer4,
                }),
            }),
        })
    end

    local function render_cores_tile(colors: theme.Palette, alpha: number, cores: { number }): ui.Node
        local primary = ui.with_alpha(colors.primary, alpha)
        local err_col = ui.with_alpha(colors.error, alpha)
        local track = ui.with_alpha(colors.layer4, alpha)

        return ui.column({
            flex = 1,
            height = TILE_H,
            padding = 12,
            radius = 18,
            background = ui.with_alpha(colors.layer3, alpha),
            justify = "space_between",
        }, {
            ui.text("Cores", {
                font = fonts.medium,
                font_size = 12,
                color = ui.with_alpha(colors.on_surface_variant, alpha),
            }),
            ui.canvas({
                key = "res_cores_bars",
                width = "100%",
                height = 36,
            }, function(draw_ctx, box)
                local n = math.max(1, #cores)
                local gap = if n > 16 then 2 else 3
                local bw = math.max(2, (box.w - (n - 1) * gap) / n)
                local r = math.min(bw * 0.5, 4)
                for i = 1, #cores do
                    local v = math.clamp(cores[i] / 100, 0, 1)
                    local x = box.x + (i - 1) * (bw + gap)
                    draw_ctx:rect(x, box.y, bw, box.h, track, { radius = r })
                    local bh = math.max(4, box.h * v)
                    local col = if v >= 0.9 then err_col else primary
                    draw_ctx:rect(x, box.y + box.h - bh, bw, bh, col, { radius = r })
                end
            end),
        })
    end

    local function render_hero_content(
        colors: theme.Palette,
        r: sysinfo.SysSnapshot,
        net: network.NetworkState,
        tab_idx: number,
        h_alpha: number
    ): ui.Node
        local pct = 0
        local title = "CPU"
        local number = "0"
        local unit = "%"
        local info = ""
        local hero_icon = "developer_board"
        local is_network = false

        if tab_idx == 0 then
            pct = r.cpu
            title = "CPU"
            number = tostring(math.floor(math.clamp(pct, 0, 100) + 0.5))
            unit = "%"
            local core_cnt = math.max(1, #r.cores)
            if r.temp_c ~= nil and r.temp_c >= 0 then
                info = tostring(math.floor(r.temp_c + 0.5)) .. " " .. DEG .. "C - " .. tostring(core_cnt) .. " cores"
            else
                info = tostring(core_cnt) .. " cores"
            end
        elseif tab_idx == 1 then
            pct = r.ram
            hero_icon = "memory"
            title = "Memory"
            number = tostring(math.floor(math.clamp(pct, 0, 100) + 0.5))
            unit = "%"
            info = text.format_gb(r.ram_used_gb) .. " of " .. text.format_gb(r.ram_total_gb)
        elseif tab_idx == 2 then
            pct = r.disk
            hero_icon = "storage"
            title = "Disk"
            number = tostring(math.floor(math.clamp(pct, 0, 100) + 0.5))
            unit = "%"
            info = text.format_gb(r.disk_used_gb) .. " of " .. text.format_gb(r.disk_total_gb)
        else
            is_network = true
            hero_icon = if net.kind == "ethernet"
                then "lan"
                elseif net.connected then "wifi"
                else "wifi_off"
            title = "Network"
            number, unit = split_value_unit(text.format_rate(r.net_down))
            if net.kind == "ethernet" then
                info = "Ethernet"
            elseif net.connected and net.ssid ~= nil and net.ssid ~= "" then
                info = text.truncate_utf8(net.ssid, 16) .. " - " .. tostring(math.floor(net.strength + 0.5)) .. "%"
            elseif net.connected then
                info = "Wi-Fi - " .. tostring(math.floor(net.strength + 0.5)) .. "%"
            else
                info = "Disconnected"
            end
        end

        local critical = (not is_network) and pct >= 90
        local state_label = if is_network
            then (if not net.connected then "Offline" elseif r.net_down + r.net_up > 20000 then "Active" else "Idle")
            elseif critical then "Critical"
            elseif pct >= 70 then "High"
            else "Normal"

        local ink = ui.with_alpha(colors.on_primary_container, h_alpha)
        local ink_sub = ui.with_alpha(colors.on_primary_container, h_alpha * 0.78)
        local chip_bg = if critical
            then ui.with_alpha(colors.error, h_alpha * 0.30)
            else ui.with_alpha(colors.on_primary_container, h_alpha * 0.14)

        return ui.stack({
            position = "absolute",
            left = 0,
            top = 0,
            width = POPUP_W,
            height = HERO_H,
        }, {
            ui.box({
                position = "absolute",
                right = 16,
                top = 26,
            }, shaped_badge({
                shape = "cookie_9",
                icon = hero_icon,
                size = 82,
                icon_size = 38,
                bg = ui.with_alpha(colors.primary, h_alpha * 0.22),
                fg = ink,
            })),
            ui.column({
                width = "100%",
                height = "100%",
                padding_x = 16,
                padding_y = 14,
                justify = "space_between",
            }, {
                ui.text(title, {
                    font = fonts.bold,
                    font_size = 13,
                    color = ink,
                }),
                ui.row({
                    align = "end",
                    gap = 4,
                    margin_top = -4,
                }, {
                    ui.text(number, {
                        font = fonts.numbers,
                        font_size = 48,
                        color = ink,
                    }),
                    ui.text(unit, {
                        font = fonts.main,
                        font_size = if unit == "%" then 22 else 16,
                        margin_bottom = 7,
                        color = ui.with_alpha(colors.on_primary_container, h_alpha * 0.85),
                    }),
                }),
                ui.row({ align = "center", gap = 8 }, {
                    ui.box({
                        height = 24,
                        padding_x = 10,
                        radius = 999,
                        background = chip_bg,
                        justify = "center",
                        align = "center",
                    }, {
                        ui.text(state_label, {
                            font = fonts.bold,
                            font_size = 11,
                            color = ink,
                        }),
                    }),
                    ui.text(info, {
                        font = fonts.main,
                        font_size = 12,
                        color = ink_sub,
                    }),
                }),
            }),
        })
    end

    local function render_body_for_tab(
        colors: theme.Palette,
        r: sysinfo.SysSnapshot,
        net: network.NetworkState,
        tab_idx: number,
        b_alpha: number
    ): ui.Node
        if tab_idx == 0 then
            local has_temp = r.temp_c ~= nil and r.temp_c >= 0
            local temp_val = if has_temp and r.temp_c ~= nil then tostring(math.floor(r.temp_c + 0.5)) else "-"
            local temp_unit = if has_temp then (DEG .. "C") else ""

            return ui.column({ width = POPUP_W, gap = 8 }, {
                ui.row({ width = POPUP_W, gap = 8 }, {
                    render_metric_tile(colors, b_alpha, "Temperature", temp_val, temp_unit),
                    render_cores_tile(colors, b_alpha, r.cores),
                }),
                ui.row({ width = POPUP_W, gap = 8 }, {
                    render_metric_tile(colors, b_alpha, "Uptime", text.format_uptime(r.uptime_s), ""),
                    render_metric_tile(colors, b_alpha, "Processes", tostring(r.procs), ""),
                }),
            })
        elseif tab_idx == 1 then
            local swap_col = if r.swap >= 85 then colors.error else colors.tertiary
            local used_v, used_u = split_value_unit(text.format_gb(r.ram_used_gb))
            local free_v, free_u = split_value_unit(text.format_gb(r.ram_free_gb))
            local swap_v, swap_u = split_value_unit(text.format_gb(r.swap_used_gb))
            return ui.column({ width = POPUP_W, gap = 8 }, {
                ui.row({ width = POPUP_W, gap = 8 }, {
                    render_metric_tile(colors, b_alpha, "Used", used_v, used_u),
                    render_metric_tile(colors, b_alpha, "Free", free_v, free_u),
                }),
                ui.row({ width = POPUP_W, gap = 8 }, {
                    render_ring_tile(colors, b_alpha, "res_swap_" .. tostring(tab_idx), "Swap", r.swap / 100, swap_col),
                    render_metric_tile(colors, b_alpha, "Swap used", swap_v, swap_u),
                }),
            })
        elseif tab_idx == 2 then
            local disk_col = if r.disk >= 90 then colors.error else colors.primary
            local used_v, used_u = split_value_unit(text.format_gb(r.disk_used_gb))
            local free_v, free_u = split_value_unit(text.format_gb(r.disk_free_gb))
            local total_v, total_u = split_value_unit(text.format_gb(r.disk_total_gb))
            return ui.column({ width = POPUP_W, gap = 8 }, {
                ui.row({ width = POPUP_W, gap = 8 }, {
                    render_metric_tile(colors, b_alpha, "Used", used_v, used_u),
                    render_metric_tile(colors, b_alpha, "Free", free_v, free_u),
                }),
                ui.row({ width = POPUP_W, gap = 8 }, {
                    render_metric_tile(colors, b_alpha, "Total", total_v, total_u),
                    render_ring_tile(colors, b_alpha, "res_disk_" .. tostring(tab_idx), "Occupied", r.disk / 100, disk_col),
                }),
            })
        end

        local dv, du = split_value_unit(text.format_rate(r.net_down))
        local uv, uu = split_value_unit(text.format_rate(r.net_up))
        local rx_bytes, tx_bytes = get_session_traffic()
        local rx_v, rx_u = format_bytes(rx_bytes)
        local tx_v, tx_u = format_bytes(tx_bytes)

        return ui.column({ width = POPUP_W, gap = 8 }, {
            ui.row({ width = POPUP_W, gap = 8 }, {
                render_metric_tile(colors, b_alpha, "Download", dv, du),
                render_metric_tile(colors, b_alpha, "Upload", uv, uu),
            }),
            ui.row({ width = POPUP_W, gap = 8 }, {
                render_metric_tile(colors, b_alpha, "Received", rx_v, rx_u),
                render_metric_tile(colors, b_alpha, "Sent", tx_v, tx_u),
            }),
        })
    end

    local spec: popup_mod.PopupSpec = {
        id = "resources",
        width = POPUP_W,
        height = HERO_H + 8 + 42 + 8 + BODY_H,
        render = function(colors: theme.Palette, alpha: number): ui.Node
            local r = sysinfo.state:get()
            local net = network.state:get()
            local tab = tab_sig:get()

            local s_gen = ui.spring("res_hero_gen", tabs_state.gen, { stiffness = 340, damping = 0.88 })
            local t = math.clamp(1 - (tabs_state.gen - s_gen), 0, 1)
            local fading = tabs_state.prev_tab ~= tab and t < 0.99

            local hero_layers: { ui.Node } = {}
            if fading then
                local out_a = alpha * (1 - t)
                if out_a > 0.01 then
                    hero_layers[#hero_layers + 1] = render_hero_content(colors, r, net, tabs_state.prev_tab, out_a)
                end
                local in_a = alpha * t
                if in_a > 0.01 then
                    hero_layers[#hero_layers + 1] = render_hero_content(colors, r, net, tab, in_a)
                end
            else
                hero_layers[#hero_layers + 1] = render_hero_content(colors, r, net, tab, alpha)
            end

            local hero = ui.stack({
                width = POPUP_W,
                height = HERO_H,
                radius = 22,
                background = ui.with_alpha(colors.primary_container, alpha),
                clip = true,
            }, hero_layers)

            local tab_bar = pill_tabs.bar({
                key = "res_tabs",
                width = POPUP_W,
                tabs = {
                    { label = "CPU" },
                    { label = "Memory" },
                    { label = "Disk" },
                    { label = "Network" },
                },
                active = tab,
                alpha = alpha,
                on_change = set_tab,
            })

            local body = pill_tabs.body({
                key = "res_body",
                width = POPUP_W,
                height = BODY_H,
                state = tabs_state,
                alpha = alpha,
                render_tab = function(tab_index: number, b_alpha: number, _view_h: number): ui.Node
                    return render_body_for_tab(colors, r, net, tab_index, b_alpha)
                end,
            })

            return ui.column({
                width = POPUP_W,
                gap = 8,
            }, {
                hero,
                tab_bar,
                body,
            })
        end,
    }

    return {
        spec = spec,
        set_tab = set_tab,
    }
end

return resources_popup
