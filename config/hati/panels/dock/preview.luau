--!strict

local m3e = require("@hati/m3e")
local ui = require("@hati/ui")
local wm = require("@hati/wm")

local text = require("../../lib/text")
local wm_helpers = require("../../lib/wm_helpers")
local theme = require("../../theme")
local fonts = require("../../theme/fonts")
local icons = require("../../theme/icons")
local taskbar_mod = require("./taskbar")

local MAX_WINDOWS = 4
local CARD_W = 192
local CARD_H = 140
local PREV_W = 176
local PREV_H = 98
local CARD_GAP = 10
local STRIP_PAD = 12

local preview = {}

preview.MAX_WINDOWS = MAX_WINDOWS
preview.STRIP_HEIGHT = CARD_H + STRIP_PAD * 2

function preview.live_windows_for(app_id: string): { wm.WindowInfo }
    local target = app_id:lower()
    local out: { wm.WindowInfo } = {}
    for _, w in ipairs(wm.windows:get()) do
        if w.app_id:lower() == target then
            out[#out + 1] = w
            if #out >= MAX_WINDOWS then
                break
            end
        end
    end
    return out
end

function preview.strip_width(win_count: number): number
    local n = math.clamp(win_count, 1, MAX_WINDOWS)
    return STRIP_PAD * 2 + n * CARD_W + math.max(0, n - 1) * CARD_GAP
end

function preview.render_strip(
    out_key: string,
    entry: taskbar_mod.DockEntry,
    wins: { wm.WindowInfo },
    colors: theme.Palette,
    alpha: number,
    on_select: () -> ()
): ui.Node
    local cards: { ui.Node } = {}
    for i, w in ipairs(wins) do
        local ckey = wm_helpers.output_key(out_key, "dock_prev_card_" .. tostring(w.id) .. "_" .. tostring(i))
        local inter = ui.interaction(ckey)
        local card_bg = if inter.pressed
            then colors.primary_container
            elseif inter.hovered then colors.layer2_hover
            elseif w.focused then ui.with_alpha(colors.secondary_container, 0.72)
            else colors.layer2

        local small_icon: ui.Node = if entry.icon_path ~= nil
            then ui.icon(entry.icon_path, { size = 15, radius = 3 })
            else icons.node("web_asset", { size = 15, color = colors.on_surface_variant })

        local fallback_icon: ui.Node = if entry.icon_path ~= nil
            then ui.icon(entry.icon_path, { size = 34, radius = 8 })
            else icons.node("web_asset", { size = 32, color = colors.on_surface_variant })

        local title_str = if w.title ~= "" then w.title else entry.label

        cards[#cards + 1] = ui.column({
            key = ckey,
            width = CARD_W,
            height = CARD_H,
            padding = 8,
            gap = 6,
            radius = 16,
            background = card_bg,
            cursor = "pointer",
            on_click = function()
                wm.focus_window(w.id)
                on_select()
            end,
        }, {
            ui.row({
                width = "100%",
                height = 20,
                gap = 6,
                align = "center",
            }, {
                small_icon,
                ui.text(text.truncate_utf8(title_str, 15), {
                    flex = 1,
                    font = if w.focused then fonts.bold else fonts.medium,
                    font_size = 12,
                    color = colors.on_surface,
                }),
                m3e.icon_button({
                    key = ckey .. "_close",
                    glyph = icons.glyph("close"),
                    font = icons.font(),
                    size = 20,
                    icon_size = 16,
                    variant = "standard",
                    on_click = function()
                        wm.close_window(w.id)
                    end,
                }),
            }),
            ui.box({
                width = PREV_W,
                height = PREV_H,
                radius = 10,
                background = colors.layer1,
                align = "center",
                justify = "center",
                clip = true,
            }, {
                ui.window_preview({
                    id = w.id,
                    app_id = w.app_id,
                    title = w.title,
                }, {
                    width = PREV_W,
                    height = PREV_H,
                    radius = 10,
                    fit = "cover",
                }, {
                    ui.box({
                        width = PREV_W,
                        height = PREV_H,
                        align = "center",
                        justify = "center",
                    }, { fallback_icon }),
                }),
            }),
        })
    end

    return ui.row({
        padding = STRIP_PAD,
        gap = CARD_GAP,
        align = "center",
        justify = "center",
        opacity = alpha,
    }, cards)
end

return preview
