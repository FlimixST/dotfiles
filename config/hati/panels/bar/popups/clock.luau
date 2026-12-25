--!strict

local m3e = require("@hati/m3e")
local state = require("@hati/state")
local sysinfo = require("@hati/sysinfo")
local ui = require("@hati/ui")

local text = require("../../../lib/text")
local clock_svc = require("../../../services/clock")
local theme = require("../../../theme")
local fonts = require("../../../theme/fonts")
local icons = require("../../../theme/icons")
local shaped_badge = require("../../../ui/shaped_badge")

local popup_mod = require("../popup")

local POPUP_W = 340
local HERO_H = 128
local COLLAPSED_H = 258
local EXPANDED_H = 428
local WEEK_ROWS_H = 32
local MONTH_ROWS_H = 202
local WEEKDAYS = { "Mo", "Tu", "We", "Th", "Fr", "Sa", "Su" }

type DateTable = {
    year: number,
    month: number,
    day: number,
    wday: number,
}

local function normalize_month(year: number, month: number): (number, number, number)
    local ts = os.time({ year = year, month = month, day = 1, hour = 12 })
    local dt = os.date("*t", ts) :: DateTable
    return dt.year, dt.month, ts
end

local function days_in_month(year: number, month: number): number
    local ts = os.time({ year = year, month = month + 1, day = 0, hour = 12 })
    local dt = os.date("*t", ts) :: DateTable
    return dt.day
end

local clock_popup = {}

function clock_popup.spec(): popup_mod.PopupSpec
    local month_offset_sig = state.signal(0)
    local expanded_sig = state.signal(false)

    return {
        id = "clock",
        width = POPUP_W,
        height = COLLAPSED_H,
        max_height = EXPANDED_H,
        measure_height = function(): number
            return if expanded_sig:get() then EXPANDED_H else COLLAPSED_H
        end,
        render = function(colors: theme.Palette, alpha: number): ui.Node
            local snap = clock_svc.now:get()
            local uptime = text.format_uptime(sysinfo.uptime:get())
            local month_offset = month_offset_sig:get()
            local expanded = expanded_sig:get()

            local ts = snap.unix
            local today = os.date("*t", ts) :: DateTable
            local weekday_full = os.date("%A", ts) :: string
            local full_date = os.date("%B %d, %Y", ts) :: string

            local active_offset = if expanded then month_offset else 0
            local view_year, view_month, first_ts = normalize_month(today.year, today.month + active_offset)
            local first_dt = os.date("*t", first_ts) :: DateTable
            local month_title = os.date("%B %Y", first_ts) :: string

            -- Monday = 0, ..., Sunday = 6
            local lead_days = (first_dt.wday - 2) % 7
            local cur_days = days_in_month(view_year, view_month)
            local prev_days = days_in_month(view_year, view_month - 1)
            local today_row = math.floor((lead_days + today.day - 1) / 7)

            local ink = ui.with_alpha(colors.on_primary_container, alpha)
            local ink_sub = ui.with_alpha(colors.on_primary_container, alpha * 0.78)
            local chip_bg = ui.with_alpha(colors.on_primary_container, alpha * 0.14)

            local hero = ui.stack({
                width = POPUP_W,
                height = HERO_H,
                radius = 22,
                background = ui.with_alpha(colors.primary_container, alpha),
                clip = true,
            }, {
                ui.box({
                    position = "absolute",
                    right = 16,
                    top = 22,
                }, shaped_badge({
                    shape = "cookie_9",
                    icon = "calendar_today",
                    size = 84,
                    icon_size = 36,
                    bg = ui.with_alpha(colors.primary, alpha * 0.22),
                    fg = ink,
                })),
                ui.column({
                    width = "100%",
                    height = "100%",
                    padding_x = 18,
                    padding_y = 14,
                    justify = "space_between",
                }, {
                    ui.text(weekday_full, {
                        font = fonts.bold,
                        font_size = 13,
                        color = ink,
                    }),
                    ui.column({ gap = 0 }, {
                        ui.text(snap.time, {
                            font = fonts.numbers,
                            font_size = 38,
                            color = ink,
                        }),
                        ui.text(full_date, {
                            font = fonts.medium,
                            font_size = 13,
                            color = ink_sub,
                        }),
                    }),
                    ui.row({}, {
                        ui.row({
                            height = 24,
                            padding_x = 10,
                            gap = 5,
                            radius = 999,
                            background = chip_bg,
                            align = "center",
                        }, {
                            icons.node("schedule", {
                                size = 14,
                                color = ink,
                            }),
                            ui.text("Up " .. uptime, {
                                font = fonts.medium,
                                font_size = 11,
                                color = ink,
                            }),
                        }),
                    }),
                }),
            })

            local weekday_cells: { ui.Node } = {}
            for i = 1, 7 do
                weekday_cells[i] = ui.box({
                    flex = 1,
                    height = 20,
                    justify = "center",
                    align = "center",
                }, {
                    ui.text(WEEKDAYS[i], {
                        font = fonts.medium,
                        font_size = 11,
                        color = ui.with_alpha(
                            if i >= 6 then colors.primary else colors.on_surface_variant,
                            alpha * 0.85
                        ),
                    }),
                })
            end

            local function build_week_row(row: number): ui.Node
                local cells: { ui.Node } = {}
                for col = 0, 6 do
                    local cell_idx = row * 7 + col
                    local day_num = cell_idx - lead_days + 1
                    local in_month = day_num >= 1 and day_num <= cur_days
                    local display_num = if day_num < 1
                        then (prev_days + day_num)
                        elseif day_num > cur_days then (day_num - cur_days)
                        else day_num

                    local is_today = in_month
                        and view_year == today.year
                        and view_month == today.month
                        and display_num == today.day

                    local is_weekend = col >= 5
                    local fg = if is_today
                        then ui.with_alpha(colors.on_primary, alpha)
                        elseif not in_month then ui.with_alpha(colors.outline, alpha * 0.45)
                        elseif is_weekend then ui.with_alpha(colors.on_surface_variant, alpha)
                        else ui.with_alpha(colors.on_surface, alpha)

                    cells[col + 1] = ui.box({
                        flex = 1,
                        height = 32,
                        justify = "center",
                        align = "center",
                    }, {
                        ui.box({
                            width = 30,
                            height = 30,
                            radius = 15,
                            background = if is_today then ui.with_alpha(colors.primary, alpha) else nil,
                            justify = "center",
                            align = "center",
                        }, {
                            ui.text(tostring(display_num), {
                                font = if is_today then fonts.bold else fonts.numbers,
                                font_size = 13,
                                color = fg,
                            }),
                        }),
                    })
                end

                return ui.row({
                    width = "100%",
                    height = 32,
                }, cells)
            end

            local rows_h = math.floor(
                ui.spring(
                    "clk_cal_h",
                    if expanded then MONTH_ROWS_H else WEEK_ROWS_H,
                    { damping = 1.0, stiffness = 420.0 }
                ) + 0.5
            )
            local show_all_rows = expanded or rows_h > WEEK_ROWS_H + 6
            local week_rows: { ui.Node } = {}
            if show_all_rows then
                for row = 0, 5 do
                    week_rows[row + 1] = build_week_row(row)
                end
            else
                week_rows[1] = build_week_row(today_row)
            end

            local header_btns: { ui.Node } = {}
            if expanded then
                header_btns[#header_btns + 1] = m3e.icon_button({
                    key = "clk_prev_month",
                    glyph = icons.glyph("chevron_left"),
                    font = icons.font(),
                    size = 28,
                    icon_size = 22,
                    variant = "tonal",
                    on_click = function()
                        month_offset_sig:set(month_offset_sig:peek() - 1)
                    end,
                })
                header_btns[#header_btns + 1] = m3e.icon_button({
                    key = "clk_next_month",
                    glyph = icons.glyph("chevron_right"),
                    font = icons.font(),
                    size = 28,
                    icon_size = 22,
                    variant = "tonal",
                    on_click = function()
                        month_offset_sig:set(month_offset_sig:peek() + 1)
                    end,
                })
            end
            header_btns[#header_btns + 1] = m3e.icon_button({
                key = "clk_toggle_expand",
                glyph = icons.glyph(if expanded then "expand_less" else "expand_more"),
                font = icons.font(),
                size = 28,
                icon_size = 22,
                variant = if expanded then "filled" else "tonal",
                selected = expanded,
                on_click = function()
                    local next_exp = not expanded_sig:peek()
                    expanded_sig:set(next_exp)
                    if not next_exp then
                        month_offset_sig:set(0)
                    end
                end,
            })

            local cal_header = ui.row({
                width = "100%",
                height = 30,
                padding_left = 6,
                align = "center",
                justify = "space_between",
            }, {
                ui.box({
                    key = "clk_month_reset",
                    cursor = if active_offset ~= 0 then "pointer" else "default",
                    on_click = function()
                        if month_offset_sig:peek() ~= 0 then
                            month_offset_sig:set(0)
                        end
                    end,
                }, {
                    ui.text(month_title, {
                        font = fonts.bold,
                        font_size = 15,
                        color = ui.with_alpha(colors.on_surface, alpha),
                    }),
                }),
                ui.row({ gap = 4, align = "center", opacity = alpha }, header_btns),
            })

            local calendar_card = ui.column({
                width = POPUP_W,
                padding = 12,
                radius = 22,
                background = ui.with_alpha(colors.layer2, alpha),
                gap = 4,
            }, {
                cal_header,
                ui.box({ height = 4 }),
                ui.row({ width = "100%" }, weekday_cells),
                ui.box({
                    width = "100%",
                    height = math.max(WEEK_ROWS_H, rows_h),
                    clip = true,
                }, {
                    ui.column({ width = "100%", gap = 2 }, week_rows),
                }),
            })

            return ui.column({
                width = POPUP_W,
                gap = 8,
            }, {
                hero,
                calendar_card,
            })
        end,
    }
end

return clock_popup
