--!strict

local tray = require("@hati/tray")
local ui = require("@hati/ui")

local wm_helpers = require("../../../lib/wm_helpers")
local theme = require("../../../theme")
local fonts = require("../../../theme/fonts")
local icons = require("../../../theme/icons")

local popup_mod = require("../popup")
local tray_menu = require("../tray_menu")

local systray = {}

local function resolve_tray_icon(item: tray.TrayItem): string?
    if item.icon ~= nil and item.icon ~= "" then
        local by_name = icons.resolve(item.icon, item.icon_theme_path)
        if by_name ~= nil then
            return by_name
        end
    end
    if item.icon_pixmap ~= nil and item.icon_pixmap ~= "" then
        return item.icon_pixmap
    end
    return icons.for_app(item.id, nil, item.icon_theme_path)
end

function systray.create(popups: popup_mod.PopupManager)
    local started = false
    local menu = tray_menu.create()

    local function ensure_started()
        if started then
            return
        end
        started = true
        tray.start()
    end

    return {
        render = function(output_name: string?, colors: theme.Palette): ui.Node?
            ensure_started()
            local items = tray.items:get()
            if #items == 0 then
                return nil
            end

            local out_key = output_name or "__default__"
            local nodes: { ui.Node } = {}
            for idx, item in ipairs(items) do
                if item.status ~= "Passive" then
                    local key = wm_helpers.output_key(out_key, "bar_tray_" .. tostring(idx) .. "_" .. item.id)
                    local inter = ui.interaction(key)
                    local icon_src = resolve_tray_icon(item)
                    local child: ui.Node = if icon_src ~= nil
                        then ui.icon(icon_src, { size = 16 })
                        else ui.text((if item.id ~= "" then item.id else "?"):sub(1, 1):upper(), {
                            font = fonts.main,
                            font_size = theme.font_sizes.smallest,
                            color = colors.on_layer1,
                        })

                    nodes[#nodes + 1] = ui.box({
                        key = key,
                        width = 24,
                        height = 24,
                        radius = 999,
                        background = if inter.hovered then colors.layer2_hover else nil,
                        justify = "center",
                        align = "center",
                        cursor = "pointer",
                        on_click = function(x: number, y: number)
                            menu.close()
                            tray.activate(item, math.floor(x), math.floor(y))
                        end,
                        on_right_click = function(x: number, y: number, box: ui.Box)
                            if menu.is_open_for(item) then
                                menu.close()
                                return
                            end
                            local parent_win = popups.get_output_window(output_name)
                            if item.menu_path ~= nil and parent_win ~= nil then
                                local anchor: tray_menu.TrayMenuAnchor = {
                                    x = box.x,
                                    y = box.y,
                                    w = box.w,
                                    h = box.h,
                                }
                                tray.menu(item, function(entries: { tray.TrayMenuItem }?)
                                    if entries ~= nil and #entries > 0 then
                                        menu.open(parent_win, item, entries, anchor, icon_src)
                                    else
                                        tray.context_menu(item, math.floor(x), math.floor(y))
                                    end
                                end)
                            else
                                tray.context_menu(item, math.floor(x), math.floor(y))
                            end
                        end,
                        on_middle_click = function(x: number, y: number)
                            menu.close()
                            tray.secondary_activate(item, math.floor(x), math.floor(y))
                        end,
                    }, child)
                end
            end

            if #nodes == 0 then
                return nil
            end
            return ui.row({ gap = 2, align = "center" }, nodes)
        end,
        destroy = menu.destroy,
    }
end

return systray
