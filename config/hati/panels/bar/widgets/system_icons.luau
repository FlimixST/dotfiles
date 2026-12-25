--!strict

local state = require("@hati/state")
local ui = require("@hati/ui")
local audio_popup = require("../audio_popup")
local bar_icons = require("../icons")
local popup_mod = require("../popup")
local anchor_mod = require("./anchor")

local system_icons = {}

function system_icons.create(ctx: any, popups: any)
    local popup_ctrl = audio_popup.create()
    local audio_boxes: { [string]: popup_mod.AnchorBox } = {}
    local audio_sig = state.signal({ available = false, volume = 0, muted = false })
    local audio_started = false
    local stop_audio: (() -> ())? = nil

    local function ensure_audio()
        if audio_started then
            return
        end
        audio_started = true
        local audio = ctx.services.audio()
        local stop = audio.state:watch(function(snap)
            audio_sig:set(snap)
        end)
        if type(stop) == "function" then
            stop_audio = stop
        end
    end

    return {
        render = function(output_name: string?, colors: any)
            ensure_audio()
            local audio = ctx.services.audio()
            local a_state = audio_sig:get()
            local net_state = ctx.services.network().state:get()
            local notifs = ctx.services.notifications()
            local notif_list = notifs.list:get() or {}
            local dnd = notifs.dnd:get() == true

            local out_key = output_name or "__default__"
            local vol_key = "bar_sys_vol_" .. out_key
            local vol_anchor, vol_tracker = anchor_mod.tracker(audio_boxes, out_key, vol_key)

            local fg = colors.on_layer1
            local vol_svg = if a_state.muted or (a_state.volume or 0) <= 0
                then bar_icons.volume_mute
                elseif (a_state.volume or 0) < 0.5 then bar_icons.volume_low
                else bar_icons.volume_high

            local net_svg = if net_state.kind == "ethernet"
                then bar_icons.ethernet
                elseif net_state.connected then bar_icons.wifi
                else bar_icons.wifi_off

            local nodes: { any } = {
                ui.stack({
                    key = vol_key,
                    width = 22,
                    height = 24,
                    justify = "center",
                    align = "center",
                    cursor = "pointer",
                    on_hover = function(is_over: boolean)
                        if is_over then
                            ctx.audio_mixer.refresh()
                        end
                        popups.set_hover(popup_ctrl.spec, is_over, output_name, vol_anchor)
                    end,
                    on_click = function()
                        ctx.audio_mixer.refresh()
                        popups.set_hover(popup_ctrl.spec, true, output_name, vol_anchor)
                    end,
                    on_middle_click = function()
                        audio.toggle_mute()
                    end,
                    on_scroll = function(dy: number)
                        if dy ~= 0 then
                            audio.adjust_volume(if dy > 0 then 0.05 else -0.05)
                        end
                    end,
                }, {
                    vol_tracker,
                    ui.icon(vol_svg, { size = 17, color = fg }),
                }),
                ui.box({
                    key = "bar_sys_net",
                    width = 22,
                    height = 24,
                    justify = "center",
                    align = "center",
                    cursor = "pointer",
                    on_click = function()
                        ctx.states.toggle("sidebar_right_open", true)
                    end,
                }, {
                    ui.icon(net_svg, { size = 17, color = fg }),
                }),
            }

            if dnd or #notif_list > 0 then
                local badge_children: { any } = {
                    ui.icon(if dnd then bar_icons.bell_off else bar_icons.bell, { size = 15, color = fg }),
                }
                if #notif_list > 0 and ctx.config.get("bar.notifications.show_unread_count") then
                    badge_children[#badge_children + 1] = ui.text(tostring(#notif_list), {
                        font = ctx.fonts.numbers,
                        font_size = ctx.appearance.font_sizes.smallest,
                        color = fg,
                    })
                end
                nodes[#nodes + 1] = ui.row({
                    key = "bar_sys_notif",
                    gap = 3,
                    align = "center",
                    cursor = "pointer",
                    on_click = function()
                        ctx.states.toggle("sidebar_right_open", true)
                    end,
                }, badge_children)
            end

            return ui.row({
                gap = 6,
                padding_x = 2,
                align = "center",
            }, nodes)
        end,
        destroy = function()
            if stop_audio ~= nil then
                pcall(stop_audio)
                stop_audio = nil
            end
        end,
    }
end

return system_icons
