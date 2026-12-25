--!strict

local audio = require("@hati/audio")
local network = require("@hati/network")
local notifications = require("@hati/notifications")
local ui = require("@hati/ui")

local config = require("../../../config")
local wm_helpers = require("../../../lib/wm_helpers")
local shell_state = require("../../../services/shell_state")
local theme = require("../../../theme")
local fonts = require("../../../theme/fonts")
local icons = require("../../../theme/icons")

local popup_mod = require("../popup")
local audio_popup = require("../popups/audio")
local anchor_mod = require("./anchor")

local system_icons = {}

function system_icons.create(popups: popup_mod.PopupManager)
    local popup_ctrl = audio_popup.create()
    local audio_boxes: { [string]: popup_mod.AnchorBox } = {}

    return {
        render = function(output_name: string?, colors: theme.Palette): ui.Node
            local a_state = audio.state:get()
            local net_state = network.state:get()
            local notif_list = notifications.list:get()
            local dnd = notifications.dnd:get()

            local out_key = output_name or "__default__"
            local vol_key = wm_helpers.output_key(out_key, "bar_sys_vol")
            local vol_anchor, vol_tracker = anchor_mod.tracker(audio_boxes, out_key, vol_key)

            local fg = colors.on_layer1
            local vol_icon = if a_state.muted or a_state.volume <= 0
                then "volume_off"
                elseif a_state.volume < 50 then "volume_down"
                else "volume_up"

            local net_icon = if net_state.kind == "ethernet"
                then "lan"
                elseif net_state.connected then "wifi"
                else "wifi_off"

            local nodes: { ui.Node } = {
                ui.stack({
                    key = vol_key,
                    width = 22,
                    height = 24,
                    justify = "center",
                    align = "center",
                    cursor = "pointer",
                    on_hover = function(is_over: boolean)
                        if is_over then
                            audio.mixer.refresh()
                        end
                        popups.set_hover(popup_ctrl.spec, is_over, output_name, vol_anchor)
                    end,
                    on_click = function()
                        audio.mixer.refresh()
                        popups.set_hover(popup_ctrl.spec, true, output_name, vol_anchor)
                    end,
                    on_middle_click = function()
                        audio.toggle_mute()
                    end,
                    on_scroll = function(dy: number)
                        if dy ~= 0 then
                            audio.adjust_volume(if dy > 0 then 5 else -5)
                        end
                    end,
                }, {
                    vol_tracker,
                    icons.node(vol_icon, { size = 18, color = fg }),
                }),
                ui.box({
                    key = wm_helpers.output_key(out_key, "bar_sys_net"),
                    width = 22,
                    height = 24,
                    justify = "center",
                    align = "center",
                    cursor = "pointer",
                    on_click = function()
                        shell_state.toggle("sidebar_right", true)
                    end,
                }, {
                    icons.node(net_icon, { size = 18, color = fg }),
                }),
            }

            if dnd or #notif_list > 0 then
                local badge_children: { ui.Node } = {
                    icons.node(if dnd then "notifications_off" else "notifications", { size = 17, color = fg }),
                }
                if #notif_list > 0 and config.bar.show_unread_count then
                    badge_children[#badge_children + 1] = ui.text(tostring(#notif_list), {
                        font = fonts.numbers,
                        font_size = theme.font_sizes.smallest,
                        color = fg,
                    })
                end
                nodes[#nodes + 1] = ui.row({
                    key = wm_helpers.output_key(out_key, "bar_sys_notif"),
                    gap = 3,
                    align = "center",
                    cursor = "pointer",
                    on_click = function()
                        shell_state.toggle("sidebar_right", true)
                    end,
                }, badge_children)
            end

            return ui.row({
                gap = 6,
                padding_x = 2,
                align = "center",
            }, nodes)
        end,
    }
end

return system_icons
