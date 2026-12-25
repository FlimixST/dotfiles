--!strict

local state = require("@hati/state")
local ui = require("@hati/ui")

local shell_state = require("../../services/shell_state")
local theme = require("../../theme")
local round_corner = require("../../ui/round_corner")

local group_mod = require("./group")
local widgets_mod = require("./widgets")

local LEFT_WIDGETS = { "launcher", "media" }
local MIDDLE_WIDGETS = { "resources", "workspaces", "clock", "weather" }
local RIGHT_WIDGETS = { "systray", "utils", "xkb", "system_icons" }

local function render_zone(
    widgets: widgets_mod.WidgetRegistry,
    names: { string },
    output_name: string?,
    colors: theme.Palette
): { ui.Node }
    local rendered: { ui.Node } = {}
    for _, name in ipairs(names) do
        local node = widgets.render(name, output_name, colors)
        if node ~= nil then
            rendered[#rendered + 1] = node
        end
    end

    local out: { ui.Node } = {}
    local total = #rendered
    for i, node in ipairs(rendered) do
        out[#out + 1] = group_mod.wrap(colors, i, total, node)
    end
    return out
end

local function wrap_tab(
    side: "left" | "center" | "right",
    nodes: { ui.Node },
    bar_h: number,
    sr: number,
    colors: theme.Palette
): ui.Node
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

    local items: { ui.Node } = {}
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

local function spawn_bar_window(output_name: string?, widgets: widgets_mod.WidgetRegistry): () -> ()
    local sr = theme.rounding.screen
    local bar_h = theme.sizes.bar_height
    local exclusive = theme.sizes.base_bar_height + 4

    local function render(win: ui.Window): ui.Node
        widgets.set_output_window(output_name, win)
        if win.width > 0 then
            widgets.set_output_width(output_name, win.width)
        end
        local colors = theme.colors:get()

        local left_nodes = render_zone(widgets, LEFT_WIDGETS, output_name, colors)
        local middle_nodes = render_zone(widgets, MIDDLE_WIDGETS, output_name, colors)
        local right_nodes = render_zone(widgets, RIGHT_WIDGETS, output_name, colors)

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

    -- Keep decorative under-bar corners click-through so windows below stay clickable.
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
        local colors = theme.colors:get()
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
        local colors = theme.colors:get()
        return round_corner("top_right", sr, colors.ui_background)
    end)

    return function()
        win:delete()
        left_corner:delete()
        right_corner:delete()
    end
end

local bar = {
    name = "bar",
    start = function(): (() -> ())?
        local widgets = widgets_mod.create()
        local active_windows: { [string]: () -> () } = {}

        local function sync_outputs()
            local enabled = shell_state.bar:get()
            local names = shell_state.outputs:get()
            local wanted: { [string]: boolean } = {}

            if enabled then
                if #names == 0 then
                    wanted["__default__"] = true
                else
                    for _, name in ipairs(names) do
                        wanted[name] = true
                    end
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
                    local out_arg: string? = if key == "__default__" then nil else key
                    active_windows[key] = spawn_bar_window(out_arg, widgets)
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

return bar
