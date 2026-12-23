--!strict

local state = require("@hati/state")

export type PanelDef = {
    name: string,
    enabled: (() -> boolean)?,
    start: (ctx: any) -> (() -> ())?,
}

type ActivePanel = {
    def: PanelDef,
    stop_effect: (() -> ())?,
    cleanup: (() -> ())?,
    running: boolean,
}

local registry: { [string]: ActivePanel } = {}
local order: { string } = {}
local started_ctx: any = nil

local panels = {}

local function stop_instance(entry: ActivePanel)
    if not entry.running then
        return
    end
    entry.running = false
    if entry.cleanup ~= nil then
        local ok, err = pcall(entry.cleanup)
        if not ok then
            print("[panels] stop error in " .. entry.def.name .. ": " .. tostring(err))
        end
        entry.cleanup = nil
    end
end

local function start_instance(entry: ActivePanel, ctx: any)
    if entry.running then
        return
    end
    entry.running = true
    local ok, cleanup = pcall(entry.def.start, ctx)
    if not ok then
        entry.running = false
        print("[panels] start error in " .. entry.def.name .. ": " .. tostring(cleanup))
        return
    end
    if type(cleanup) == "function" then
        entry.cleanup = cleanup
    end
end

local function mount_entry(entry: ActivePanel, ctx: any)
    if entry.stop_effect ~= nil then
        return
    end
    if entry.def.enabled == nil then
        start_instance(entry, ctx)
        return
    end
    local enabled_fn = entry.def.enabled
    entry.stop_effect = state.effect(function()
        local should_run = enabled_fn()
        if should_run then
            start_instance(entry, ctx)
        else
            stop_instance(entry)
        end
        return nil
    end)
end

function panels.register(def: PanelDef)
    assert(type(def.name) == "string" and def.name ~= "", "panel requires a name")
    assert(type(def.start) == "function", "panel requires a start function")
    if registry[def.name] ~= nil then
        panels.unregister(def.name)
    end
    local entry: ActivePanel = {
        def = def,
        stop_effect = nil,
        cleanup = nil,
        running = false,
    }
    registry[def.name] = entry
    order[#order + 1] = def.name
    if started_ctx ~= nil then
        mount_entry(entry, started_ctx)
    end
end

function panels.unregister(name: string)
    local entry = registry[name]
    if entry == nil then
        return
    end
    if entry.stop_effect ~= nil then
        entry.stop_effect()
        entry.stop_effect = nil
    end
    stop_instance(entry)
    registry[name] = nil
    for i, item in ipairs(order) do
        if item == name then
            table.remove(order, i)
            break
        end
    end
end

function panels.start_all(ctx: any)
    started_ctx = ctx
    for _, name in ipairs(order) do
        local entry = registry[name]
        if entry ~= nil then
            mount_entry(entry, ctx)
        end
    end
end

function panels.stop_all()
    for i = #order, 1, -1 do
        local entry = registry[order[i]]
        if entry ~= nil then
            if entry.stop_effect ~= nil then
                entry.stop_effect()
                entry.stop_effect = nil
            end
            stop_instance(entry)
        end
    end
    started_ctx = nil
end

function panels.list(): { string }
    local out = {}
    for i, name in ipairs(order) do
        out[i] = name
    end
    return out
end

function panels.is_running(name: string): boolean
    local entry = registry[name]
    return entry ~= nil and entry.running
end

return panels
