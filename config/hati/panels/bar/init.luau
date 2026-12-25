--!strict

local state = require("@hati/state")
local ui = require("@hati/ui")

local group_mod = require("./group")
local round_corner = require("./round_corner")
local widgets_mod = require("./widgets")

local LEFT_WIDGETS = { "launcher", "media" }
local MIDDLE_WIDGETS = { "resources", "workspaces", "clock", "weather" }
local RIGHT_WIDGETS = { "systray", "utils", "xkb", "system_icons" }

local function render_zone(
    ctx: any,
    widgets: any,
    names: { string },
    output_name: string?,
    colors: any
): { any }
    local rendered: { any } = {}
    for _, name in ipairs(names) do
        local node = widgets.render(name, output_name, colors)
        if node ~= nil then
            rendered[#rendered + 1] = node
        end
    end

    local out: { any } = {}
    local total = #rendered
    for i, node in ipairs(rendered) do
        out[#out + 1] = group_mod.wrap(colors, ctx.appearance.rounding, i, total, node)
    end
    return out
end

local function wrap_tab(
    side: "left" | "center" | "right",
    nodes: { any },
    bar_h: number,
    sr: number,
    colors: any
): any
    if #nodes == 0 then
        return ui.box({ width = 0, height = bar_h })
    end

    local bg = colors.ui_background
    local radii: { number }
    if side == "left" then
        radii = { 0, 0, sr, 0 }
    elseif side == "right" then
        radii = { 0, 0, 0, sr }
    else
        radii = { 0, 0, sr, sr }
    end

    local pill = ui.row({
        height = bar_h,
        padding_x = 10,
        gap = 2,
        align = "center",
        justify = "center",
        radius = radii,
        background = bg,
    }, nodes)

    local items: { any } = {}
    if side == "center" or side == "right" then
        items[#items + 1] = ui.box({ align_self = "start" }, round_corner("top_right", sr, bg))
    end
    items[#items + 1] = pill
    if side == "left" or side == "center" then
        items[#items + 1] = ui.box({ align_self = "start" }, round_corner("top_left", sr, bg))
    end

    return ui.row({
        height = bar_h,
        align = "start",
    }, items)
end

local function spawn_bar_window(ctx: any, output_name: string?, widgets: any)
    local sizes = ctx.appearance.sizes:peek()
    local sr = ctx.appearance.rounding.screen
    local bar_h = sizes.bar_height
    local exclusive = sizes.base_bar_height + 4

    local function render(win: any)
        if win ~= nil then
            widgets.set_output_window(output_name, win)
            if type(win.width) == "number" and win.width > 0 then
                widgets.set_output_width(output_name, win.width)
            end
        end
        local colors = ctx.appearance.colors:get()

        local left_nodes = render_zone(ctx, widgets, LEFT_WIDGETS, output_name, colors)
        local middle_nodes = render_zone(ctx, widgets, MIDDLE_WIDGETS, output_name, colors)
        local right_nodes = render_zone(ctx, widgets, RIGHT_WIDGETS, output_name, colors)

        return ui.row({
            width = "100%",
            height = bar_h,
            align = "center",
            justify = "space_between",
        }, {
            ui.row({ flex = 1, justify = "start", align = "center" }, wrap_tab("left", left_nodes, bar_h, sr, colors)),
            ui.row({ justify = "center", align = "center" }, wrap_tab("center", middle_nodes, bar_h, sr, colors)),
            ui.row({ flex = 1, justify = "end", align = "center" }, wrap_tab("right", right_nodes, bar_h, sr, colors)),
        })
    end

    local win = ui.window({
        layer = "top",
        anchor = { "top", "left", "right" },
        height = bar_h,
        exclusive_zone = exclusive,
        keyboard = "none",
        namespace = "hati:bar",
        output = output_name,
    }, render)

    -- Keep decorative under-bar corners click-through so they do not swallow clicks on windows below.
    local left_corner = ui.window({
        layer = "top",
        anchor = { "top", "left" },
        width = sr,
        height = sr,
        margin = { top = bar_h },
        exclusive_zone = -1,
        keyboard = "none",
        input = "passthrough",
        namespace = "hati:barCorners",
        output = output_name,
    }, function()
        local colors = ctx.appearance.colors:get()
        return round_corner("top_left", sr, colors.ui_background)
    end)

    local right_corner = ui.window({
        layer = "top",
        anchor = { "top", "right" },
        width = sr,
        height = sr,
        margin = { top = bar_h },
        exclusive_zone = -1,
        keyboard = "none",
        input = "passthrough",
        namespace = "hati:barCorners",
        output = output_name,
    }, function()
        local colors = ctx.appearance.colors:get()
        return round_corner("top_right", sr, colors.ui_background)
    end)

    return function()
        win:delete()
        left_corner:delete()
        right_corner:delete()
    end
end

local bar_panel = {}

function bar_panel.create(ctx: any)
    return {
        name = "bar",
        enabled = function()
            return ctx.states.bar_open:get()
        end,
        start = function(shell: any)
            local widgets = widgets_mod.create(shell)
            local active_windows: { [string]: () -> () } = {}

            local function sync_outputs()
                local names = shell.outputs:get()
                local wanted: { [string]: boolean } = {}

                if #names == 0 then
                    wanted["__default__"] = true
                else
                    for _, name in ipairs(names) do
                        wanted[name] = true
                    end
                end

                for key, cleanup in pairs(active_windows) do
                    if not wanted[key] then
                        cleanup()
                        active_windows[key] = nil
                    end
                end

                for key in pairs(wanted) do
                    if active_windows[key] == nil then
                        local out_arg = if key == "__default__" then nil else key
                        active_windows[key] = spawn_bar_window(shell, out_arg, widgets)
                    end
                end
            end

            local stop_outputs = state.effect(function()
                sync_outputs()
                return nil
            end)

            return function()
                stop_outputs()
                for key, cleanup in pairs(active_windows) do
                    cleanup()
                    active_windows[key] = nil
                end
                widgets.destroy()
            end
        end,
    }
end

return bar_panel
