--!strict

local state = require("@hati/state")
local wm = require("@hati/wm")

local wm_helpers = {}
local fullscreen_by_output: { [string]: state.ReadonlySignal<boolean> } = {}

function wm_helpers.focused_output(): string?
    local outs = wm.outputs:peek()
    for _, o in ipairs(outs) do
        if o.focused and o.name ~= "" then
            return o.name
        end
    end
    if #outs > 0 and outs[1].name ~= "" then
        return outs[1].name
    end
    return nil
end

function wm_helpers.has_fullscreen_on_output(output_name: string): boolean
    local sig = fullscreen_by_output[output_name]
    if sig == nil then
        sig = state.computed(function(): boolean
            local active_ws: number? = nil
            for _, o in ipairs(wm.outputs:get()) do
                if o.name == output_name then
                    active_ws = o.active_workspace
                    break
                end
            end
            for _, w in ipairs(wm.windows:get()) do
                if w.fullscreen and w.output == output_name then
                    if active_ws == nil or w.pinned or w.workspace == active_ws then
                        return true
                    end
                end
            end
            return false
        end)
        fullscreen_by_output[output_name] = sig
    end
    return sig:get()
end

function wm_helpers.output_key(output_name: string, base: string): string
    return base .. "@" .. output_name
end

return wm_helpers
