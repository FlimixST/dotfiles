--!strict

local ui = require("@hati/ui")

local theme = require("../../../theme")

local popup_mod = require("../popup")

local clock_widget = require("./clock")
local launcher_widget = require("./launcher")
local media_widget = require("./media")
local resources_widget = require("./resources")
local system_icons_widget = require("./system_icons")
local systray_widget = require("./systray")
local utils_widget = require("./utils")
local weather_widget = require("./weather")
local workspaces_widget = require("./workspaces")
local xkb_widget = require("./xkb")

export type BarWidget = {
    render: (output_name: string?, colors: theme.Palette) -> ui.Node?,
    destroy: (() -> ())?,
}

export type WidgetRegistry = {
    render: (name: string, output_name: string?, colors: theme.Palette) -> ui.Node?,
    set_output_width: (out_name: string?, width: number) -> (),
    set_output_window: (out_name: string?, target_win: ui.Window) -> (),
    destroy: () -> (),
}

local factories: { [string]: (popups: popup_mod.PopupManager) -> BarWidget } = {
    launcher = function()
        return launcher_widget.create()
    end,
    media = function()
        return media_widget.create()
    end,
    resources = resources_widget.create,
    workspaces = function()
        return workspaces_widget.create()
    end,
    clock = clock_widget.create,
    weather = weather_widget.create,
    systray = systray_widget.create,
    utils = function()
        return utils_widget.create()
    end,
    xkb = function()
        return xkb_widget.create()
    end,
    system_icons = system_icons_widget.create,
}

local widgets = {}

function widgets.create(): WidgetRegistry
    local popups = popup_mod.create_manager()
    local instances: { [string]: BarWidget } = {}

    for name, factory in pairs(factories) do
        instances[name] = factory(popups)
    end

    local function render(name: string, output_name: string?, colors: theme.Palette): ui.Node?
        local widget = instances[name]
        if widget == nil then
            return nil
        end
        return widget.render(output_name, colors)
    end

    local function destroy()
        popups.destroy()
        for _, widget in pairs(instances) do
            if widget.destroy ~= nil then
                pcall(widget.destroy)
            end
        end
        table.clear(instances)
    end

    return {
        render = render,
        set_output_width = popups.set_output_width,
        set_output_window = popups.set_output_window,
        destroy = destroy,
    }
end

return widgets
