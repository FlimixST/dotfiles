--!strict

local mpris = require("@hati/mpris")
local ui = require("@hati/ui")

local shell_state = require("../../services/shell_state")
local theme = require("../../theme")
local sheet = require("../../ui/sheet")

local art_theme = require("./art_theme")
local render_player_card = require("./player_card")

local MAX_CARDS = 4

local function start(): (() -> ())?
    local ctrl = sheet.controller({
        key = "mc",
        open_signal = shell_state.media_controls,
        motion_opts = { shift_max = 14 },
        window_options = function(): ui.WindowOptions
            return {
                layer = "overlay",
                anchor = { "top", "right", "bottom", "left" },
                exclusive_zone = 0,
                keyboard = "on_demand",
                namespace = "hati:mediaControls",
                on_key = function(name: string)
                    if name == "Escape" then
                        shell_state.media_controls:set(false)
                    end
                end,
            }
        end,
        render = function(_win: ui.Window, anim: sheet.SheetMotion, _is_open: boolean): ui.Node?
            if not anim.visible then
                return ui.box({ width = "100%", height = "100%" })
            end

            local base_theme = theme.m3e:get()
            local colors = theme.colors:get()
            local players = mpris.players:get()

            local cards: { ui.Node } = {}
            if #players == 0 then
                cards[1] = render_player_card(mpris.player:get(), "mc_empty", base_theme, colors, anim)
            else
                local count = math.min(#players, MAX_CARDS)
                for i = 1, count do
                    local p = players[i]
                    cards[#cards + 1] = render_player_card(p, "mc_" .. p.name, base_theme, colors, anim)
                end
            end

            return ui.column({
                key = "mc_backdrop",
                width = "100%",
                height = "100%",
                padding_top = 6,
                padding_left = 10,
                gap = 10,
                justify = "start",
                align = "start",
                cursor = "default",
                on_click = function()
                    shell_state.media_controls:set(false)
                end,
            }, cards)
        end,
    })

    return function()
        ctrl.stop()
        art_theme.clear()
    end
end

return {
    name = "media_controls",
    start = start,
}
