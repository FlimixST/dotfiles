--!strict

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
    render: (output_name: string?, colors: any) -> any,
    destroy: (() -> ())?,
}

local factories: { [string]: (ctx: any, popups: any) -> BarWidget } = {
    launcher = launcher_widget.create,
    media = media_widget.create,
    resources = resources_widget.create,
    workspaces = workspaces_widget.create,
    clock = clock_widget.create,
    weather = weather_widget.create,
    systray = systray_widget.create,
    utils = utils_widget.create,
    xkb = xkb_widget.create,
    system_icons = system_icons_widget.create,
}

local widgets = {}

function widgets.create(ctx: any)
    local popups = popup_mod.create_manager(ctx)
    local instances: { [string]: BarWidget } = {}

    for name, factory in pairs(factories) do
        instances[name] = factory(ctx, popups)
    end

    local function render(name: string, output_name: string?, colors: any): any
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
