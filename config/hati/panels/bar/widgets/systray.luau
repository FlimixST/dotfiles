--!strict

local ui = require("@hati/ui")
local tray_menu = require("../tray_menu")

local systray = {}

local function resolve_app_icon(ctx: any, item: any): string?
    local id_lower = (item.id or ""):lower()
    if id_lower == "" then
        return nil
    end

    local direct = ctx.icons.resolve(item.id)
    if direct ~= nil then
        return direct
    end

    local apps_svc = ctx.services.apps()
    local list = apps_svc.list()
    for _, app in ipairs(list) do
        local wm = (app.wm_class or ""):lower()
        local name = (app.name or ""):lower()
        local app_id = (app.id or ""):lower()
        if
            wm == id_lower
            or name == id_lower
            or app_id == id_lower
            or app_id:sub(-(#id_lower + 1)) == "." .. id_lower
        then
            local resolved = ctx.icons.resolve(app.icon)
            if resolved ~= nil then
                return resolved
            end
        end
    end
    return nil
end

local function resolve_tray_icon(ctx: any, item: any): string?
    if item.icon_name ~= nil and item.icon_name ~= "" then
        local by_name = ctx.icons.resolve(item.icon_name, item.icon_theme_path)
        if by_name ~= nil then
            return by_name
        end
    end
    if item.icon_pixmap ~= nil and item.icon_pixmap ~= "" then
        return item.icon_pixmap
    end
    return resolve_app_icon(ctx, item)
end

function systray.create(ctx: any, popups: any)
    local started = false
    local menu = tray_menu.create(ctx)

    local function ensure_started()
        if started then
            return
        end
        started = true
        ctx.services.tray().start()
    end

    return {
        render = function(output_name: string?, colors: any)
            ensure_started()
            local tray = ctx.services.tray()
            local items = tray.items:get() or {}
            if #items == 0 then
                return nil
            end

            local nodes: { any } = {}
            for idx, item in ipairs(items) do
                if item.status ~= "Passive" then
                    local key = "bar_tray_" .. tostring(idx) .. "_" .. (item.id or "")
                    local inter = ui.interaction(key)
                    local icon_src = resolve_tray_icon(ctx, item)
                    local child = if icon_src ~= nil
                        then ui.icon(icon_src, { size = 16 })
                        else ui.text((item.id or "?"):sub(1, 1):upper(), {
                            font = ctx.fonts.main,
                            size = ctx.appearance.font_sizes.smallest,
                            color = colors.on_layer1,
                        })

                    nodes[#nodes + 1] = ui.box({
                        key = key,
                        width = 24,
                        height = 24,
                        radius = 999,
                        bg = if inter.hovered then colors.layer2_hover else nil,
                        justify = "center",
                        align = "center",
                        cursor = "pointer",
                        on_click = function(x: number, y: number)
                            menu.close()
                            tray.activate(item, math.floor(x), math.floor(y))
                        end,
                        on_right_click = function(x: number, y: number, box: any)
                            if menu.is_open_for(item) then
                                menu.close()
                                return
                            end
                            local parent_win = popups.get_output_window(output_name)
                            if item.menu_path ~= nil and parent_win ~= nil then
                                local anchor = box or { x = x, y = y, w = 24, h = 24 }
                                tray.menu(item, function(entries: any)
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
