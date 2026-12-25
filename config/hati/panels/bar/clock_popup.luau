--!strict

local m3e = require("@hati/m3e")
local ui = require("@hati/ui")

local bar_icons = require("./icons")
local popup_mod = require("./popup")

local clock_popup = {}

function clock_popup.spec(): popup_mod.PopupSpec
    return {
        id = "clock",
        width = 340,
        height = 122,
        render = function(ctx: any, colors: any, alpha: number)
            local snap = ctx.clock.now:get()
            local uptime = ctx.clock.uptime:get()
            local ts = snap.timestamp or os.time()
            local today_t = os.date("*t", ts) :: any
            local dow = (today_t.wday or 1) - 1

            local month_name = os.date("%B", ts) :: string
            local year_str = os.date("%Y", ts) :: string

            local day_cards: { any } = {}
            for i = 0, 6 do
                local day_ts = ts + (i - dow) * 86400
                local dt = os.date("*t", day_ts) :: any
                local wday_short = (os.date("%a", day_ts) :: string):sub(1, 2)
                local is_today = i == dow

                local dow_col = if is_today then colors.primary else colors.on_surface_variant
                local num_col = if is_today then colors.primary else colors.on_layer1

                day_cards[#day_cards + 1] = m3e.card({
                    variant = if is_today then "filled" else "elevated",
                    flex = 1,
                    height = 56,
                    padding = 4,
                    gap = 2,
                    align = "center",
                    justify = "center",
                    background = if is_today then colors.primary_container else nil,
                }, {
                    ui.text(wday_short, {
                        font = if is_today then ctx.fonts.bold else ctx.fonts.main,
                        font_size = ctx.appearance.font_sizes.smaller,
                        color = dow_col,
                    }),
                    ui.text(tostring(dt.day), {
                        font = if is_today then ctx.fonts.bold else ctx.fonts.main,
                        font_size = if is_today then ctx.appearance.font_sizes.normal else ctx.appearance.font_sizes.small,
                        color = num_col,
                    }),
                })
            end

            local sub_col = colors.on_surface_variant

            return ui.column({
                width = 340,
                gap = 8,
                opacity = alpha,
            }, {
                ui.row({
                    width = "100%",
                    padding_left = 4,
                    align = "center",
                }, {
                    ui.text(month_name, {
                        font = ctx.fonts.bold,
                        font_size = ctx.appearance.font_sizes.huge,
                        color = colors.on_layer1,
                    }),
                    ui.text(" " .. year_str, {
                        font = ctx.fonts.main,
                        font_size = ctx.appearance.font_sizes.huge,
                        color = sub_col,
                    }),
                }),
                ui.row({
                    width = "100%",
                    gap = 4,
                }, day_cards),
                ui.row({
                    width = "100%",
                    height = 18,
                    justify = "center",
                    align = "center",
                    gap = 6,
                }, {
                    ui.icon(bar_icons.timelapse, {
                        size = 14,
                        color = sub_col,
                    }),
                    ui.text(ctx.tr("System Uptime"), {
                        font = ctx.fonts.main,
                        font_size = ctx.appearance.font_sizes.smaller,
                        color = sub_col,
                    }),
                    ui.box({
                        width = 3,
                        height = 3,
                        radius = 999,
                        background = sub_col,
                    }),
                    ui.text(uptime, {
                        font = ctx.fonts.main,
                        font_size = ctx.appearance.font_sizes.smaller,
                        color = sub_col,
                    }),
                }),
            })
        end,
    }
end

return clock_popup
