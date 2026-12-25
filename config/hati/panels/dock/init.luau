--!strict

local state = require("@hati/state")
local time = require("@hati/time")
local ui = require("@hati/ui")

local round_corner = require("../bar/round_corner")
local taskbar_mod = require("./taskbar")

local ICON_SIZE = 33
local BTN_SIZE = ICON_SIZE + 13
local BTN_BASE = ICON_SIZE + 17
local BG_PAD = 6
local SPACING = 4
local RADIUS = 23
local THICKNESS = 75
local HOVER_STRIP = 3
local DOT_WIDTH = 10
local DOT_HEIGHT = 4
local DOT_SPACING = 3

local APPS_ICON_SVG = table.concat({
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">',
    '<rect x="3" y="3" width="4.5" height="4.5" rx="1.2" fill="#ffffff"/>',
    '<rect x="9.75" y="3" width="4.5" height="4.5" rx="1.2" fill="#ffffff"/>',
    '<rect x="16.5" y="3" width="4.5" height="4.5" rx="1.2" fill="#ffffff"/>',
    '<rect x="3" y="9.75" width="4.5" height="4.5" rx="1.2" fill="#ffffff"/>',
    '<rect x="9.75" y="9.75" width="4.5" height="4.5" rx="1.2" fill="#ffffff"/>',
    '<rect x="16.5" y="9.75" width="4.5" height="4.5" rx="1.2" fill="#ffffff"/>',
    '<rect x="3" y="16.5" width="4.5" height="4.5" rx="1.2" fill="#ffffff"/>',
    '<rect x="9.75" y="16.5" width="4.5" height="4.5" rx="1.2" fill="#ffffff"/>',
    '<rect x="16.5" y="16.5" width="4.5" height="4.5" rx="1.2" fill="#ffffff"/>',
    '</svg>',
})

local function has_fullscreen_on_output(wm: any, output_name: string?): boolean
    local windows = wm.windows:get() or {}
    for _, w in ipairs(windows) do
        if w.fullscreen then
            if output_name == nil or w.output == "" or w.output == output_name then
                return true
            end
        end
    end
    return false
end

local function has_active_window(wm: any): boolean
    local active = wm.active_window:get()
    return active ~= nil and active.app_id ~= nil and active.app_id ~= ""
end

local function compute_window_size(pinned_count: number, active_count: number): (number, number)
    local item_count = pinned_count + active_count + 1
    local sep_count = 0
    if pinned_count > 0 and active_count > 0 then
        sep_count += 1
    end
    if pinned_count > 0 or active_count > 0 then
        sep_count += 1
    end
    local along = math.max(
        BTN_BASE + BG_PAD * 2,
        item_count * BTN_BASE + sep_count * 12 + BG_PAD * 2 + 16
    ) + RADIUS * 2
    return along, THICKNESS
end

local function render_dots(window_count: number, active: boolean, colors: any)
    if window_count <= 0 then
        return nil
    end
    local shown = math.min(window_count, 3)
    local dots: { any } = {}
    for i = 1, shown do
        local is_primary = active and i == 1
        dots[#dots + 1] = ui.box({
            width = if is_primary then DOT_WIDTH + 4 else DOT_WIDTH,
            height = DOT_HEIGHT,
            radius = 999,
            background = if active then colors.primary else colors.on_layer1_inactive,
        })
    end
    return ui.row({
        gap = DOT_SPACING,
        align = "center",
        justify = "center",
    }, dots)
end

local function render_app_icon(entry: taskbar_mod.DockEntry, colors: any)
    if entry.icon_path ~= nil then
        return ui.icon(entry.icon_path, {
            size = ICON_SIZE,
            radius = math.floor(ICON_SIZE * 0.2),
        })
    end
    local glyph = (entry.label:sub(1, 1) or "?"):upper()
    return ui.box({
        width = ICON_SIZE,
        height = ICON_SIZE,
        radius = math.floor(ICON_SIZE * 0.28),
        background = colors.primary_container,
        justify = "center",
        align = "center",
    }, {
        ui.text(glyph, {
            font_size = math.max(12, math.floor(ICON_SIZE * 0.48)),
            color = colors.on_primary_container,
        }),
    })
end

local function spawn_dock_window(ctx: any, output_name: string?, taskbar: any)
    local wm = ctx.services.wm()
    local hovered = state.signal(false)

    local init_entries = taskbar.entries:peek()
    local init_w, init_h = compute_window_size(#init_entries.pinned, #init_entries.active)

    local win: any = nil

    local function is_revealed(): boolean
        if has_fullscreen_on_output(wm, output_name) then
            return hovered:get()
        end
        return hovered:get() or (not has_active_window(wm))
    end

    local function render_app_button(entry: taskbar_mod.DockEntry, idx: number, colors: any)
        local key = "dock_app_" .. entry.app_id .. "_" .. tostring(idx)
        local inter = ui.interaction(key)
        local bg = if inter.pressed
            then colors.layer1_active
            elseif inter.hovered then colors.layer1_hover
            elseif entry.active then ctx.color_utils.transparentize(colors.primary_container, 0.45)
            else nil

        local dots = render_dots(#entry.windows, entry.active, colors)
        local content_children: { any } = { render_app_icon(entry, colors) }
        if dots ~= nil then
            content_children[#content_children + 1] = dots
        end

        return ui.box({
            key = key,
            width = BTN_SIZE,
            height = BTN_SIZE + 4,
            radius = ctx.appearance.rounding.small,
            background = bg,
            justify = "center",
            align = "center",
            cursor = "pointer",
            on_click = function()
                taskbar.focus_or_launch(entry)
            end,
            on_middle_click = function()
                taskbar.launch(entry)
            end,
            on_right_click = function()
                taskbar.toggle_pin(entry.app_id)
            end,
        }, ui.column({
            align = "center",
            justify = "center",
            gap = 3,
        }, content_children))
    end

    local function render_separator(colors: any)
        return ui.box({
            width = 1,
            height = ICON_SIZE,
            margin_x = 4,
            align_self = "center",
            background = colors.outline_variant,
        })
    end

    local function render_apps_button(colors: any)
        local key = "dock_apps_button"
        local inter = ui.interaction(key)
        local overview_open = ctx.states.overview_open:get()
        local bg = if inter.pressed
            then colors.layer1_active
            elseif inter.hovered then colors.layer1_hover
            elseif overview_open then colors.primary_container
            else nil

        return ui.box({
            key = key,
            width = BTN_SIZE,
            height = BTN_SIZE + 4,
            radius = ctx.appearance.rounding.small,
            background = bg,
            justify = "center",
            align = "center",
            cursor = "pointer",
            on_click = function()
                ctx.states.toggle("overview_open", true)
            end,
        }, {
            ui.icon(APPS_ICON_SVG, {
                size = math.floor(ICON_SIZE * 0.68),
                color = if overview_open then colors.on_primary_container else colors.on_layer0,
            }),
        })
    end

    local function render()
        local colors = ctx.appearance.colors:get()
        local entries = taskbar.entries:get()
        local revealed = is_revealed()

        local hidden_offset = THICKNESS + 17
        local slide = ui.spring("dock_slide", if revealed then 0 else hidden_offset, ctx.appearance.motion.fast_effects)
        local slide_px = math.max(0, math.floor(slide + 0.5))

        local children: { any } = {}
        local idx = 0

        for _, e in ipairs(entries.pinned) do
            idx += 1
            children[#children + 1] = render_app_button(e, idx, colors)
        end

        if #entries.pinned > 0 and #entries.active > 0 then
            children[#children + 1] = render_separator(colors)
        end

        for _, e in ipairs(entries.active) do
            idx += 1
            children[#children + 1] = render_app_button(e, idx, colors)
        end

        if #entries.pinned > 0 or #entries.active > 0 then
            children[#children + 1] = render_separator(colors)
        end
        children[#children + 1] = render_apps_button(colors)

        local bg_color = colors.layer0
        local pill = ui.row({
            padding = BG_PAD,
            gap = SPACING,
            align = "end",
            justify = "center",
            radius = { RADIUS, RADIUS, 0, 0 },
            background = bg_color,
        }, children)

        local dock_body = ui.row({
            align = "end",
            margin_bottom = -slide_px,
        }, {
            ui.box({ align_self = "end" }, round_corner("bottom_right", RADIUS, bg_color)),
            pill,
            ui.box({ align_self = "end" }, round_corner("bottom_left", RADIUS, bg_color)),
        })

        return ui.column({
            width = "100%",
            height = "100%",
            clip = true,
            justify = "end",
            align = "center",
        }, dock_body)
    end

    win = ui.window({
        layer = "top",
        anchor = { "bottom" },
        width = init_w,
        height = init_h,
        exclusive_zone = 0,
        keyboard = "none",
        namespace = "hati:dock",
        output = output_name,
    }, render)

    win:on("move", function()
        if not hovered:peek() then
            hovered:set(true)
        end
    end)

    win:on("leave", function()
        hovered:set(false)
    end)

    local last_w = init_w
    local last_h = init_h
    local collapsed_sig = state.signal(false)
    local collapse_timer: number? = nil

    local function cancel_collapse()
        if collapse_timer ~= nil then
            time.cancel(collapse_timer)
            collapse_timer = nil
        end
    end

    local stop_collapse = state.effect(function()
        local rev = is_revealed()
        cancel_collapse()
        if rev then
            collapsed_sig:set(false)
        else
            collapse_timer = time.after(240, function()
                collapse_timer = nil
                if not is_revealed() then
                    collapsed_sig:set(true)
                end
            end)
        end
        return nil
    end)

    local stop_layout = state.effect(function()
        local entries = taskbar.entries:get()
        local collapsed = collapsed_sig:get()
        local w, h = compute_window_size(#entries.pinned, #entries.active)
        if collapsed then
            h = HOVER_STRIP
        end
        if w ~= last_w or h ~= last_h then
            last_w = w
            last_h = h
            win:configure({
                anchor = { "bottom" },
                width = w,
                height = h,
                exclusive_zone = 0,
            })
        end
        return nil
    end)

    return function()
        cancel_collapse()
        stop_collapse()
        stop_layout()
        win:delete()
    end
end

local dock_panel = {
    name = "dock",
}

function dock_panel.create(_ctx: any)
    return {
        name = "dock",
        enabled = function()
            return true
        end,
        start = function(shell: any)
            local taskbar = taskbar_mod.create(shell)
            local active_windows: { [string]: () -> () } = {}

            local function sync_outputs(names: { string })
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
                        active_windows[key] = spawn_dock_window(shell, out_arg, taskbar)
                    end
                end
            end

            local stop_outputs = state.effect(function()
                sync_outputs(shell.outputs:get())
                return nil
            end)

            return function()
                stop_outputs()
                for key, cleanup in pairs(active_windows) do
                    cleanup()
                    active_windows[key] = nil
                end
                taskbar.destroy()
            end
        end,
    }
end

return dock_panel
