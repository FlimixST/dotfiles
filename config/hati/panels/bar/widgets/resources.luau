--!strict

local m3e = require("@hati/m3e")
local sysinfo = require("@hati/sysinfo")
local ui = require("@hati/ui")

local wm_helpers = require("../../../lib/wm_helpers")
local theme = require("../../../theme")
local icons = require("../../../theme/icons")

local popup_mod = require("../popup")
local resources_popup = require("../popups/resources")
local anchor_mod = require("./anchor")

local function resource_ring(
    key: string,
    icon_name: string,
    ratio: number,
    fg: theme.RGBA,
    track_col: theme.RGBA
): ui.Node
    local clamped = math.clamp(ratio, 0, 1)
    return ui.stack({
        width = 24,
        height = 24,
        align = "center",
        justify = "center",
    }, {
        ui.box({
            position = "absolute",
            left = 0,
            top = 0,
        }, {
            m3e.circular_progress({
                key = key .. "_ring",
                value = clamped,
                size = 24,
                thickness = 2.2,
                color = fg,
                track_color = track_col,
            }),
        }),
        icons.node(icon_name, {
            size = 13,
            color = fg,
        }),
    })
end

local resources_widget = {}

function resources_widget.create(popups: popup_mod.PopupManager)
    local popup_ctrl = resources_popup.create()
    local boxes: { [string]: popup_mod.AnchorBox } = {}

    return {
        render = function(output_name: string?, colors: theme.Palette): ui.Node
            local r = sysinfo.state:get()
            local track = ui.with_alpha(colors.outline_variant, 0.55)
            local out_key = output_name or "__default__"
            local key = wm_helpers.output_key(out_key, "bar_resources")
            local box_ref, tracker = anchor_mod.tracker(boxes, out_key, key)

            local items: { ui.Node } = { tracker }

            local ram_pct = math.floor(r.ram + 0.5)
            items[#items + 1] = resource_ring(
                key .. "_ram",
                "memory",
                r.ram / 100,
                if ram_pct >= 95 then colors.error else colors.on_layer1,
                track
            )

            local cpu_pct = math.floor(r.cpu + 0.5)
            items[#items + 1] = resource_ring(
                key .. "_cpu",
                "developer_board",
                r.cpu / 100,
                if cpu_pct >= 90 then colors.error else colors.on_layer1,
                track
            )

            local disk_pct = math.floor(r.disk + 0.5)
            items[#items + 1] = resource_ring(
                key .. "_dsk",
                "storage",
                r.disk / 100,
                if disk_pct >= 90 then colors.error else colors.on_layer1,
                track
            )

            if r.swap_total_gb > 0 then
                local swap_pct = math.floor(r.swap + 0.5)
                items[#items + 1] = resource_ring(
                    key .. "_swp",
                    "swap_horiz",
                    r.swap / 100,
                    if swap_pct >= 85 then colors.error else colors.on_layer1,
                    track
                )
            end

            return ui.row({
                key = key,
                gap = 6,
                padding_x = 4,
                align = "center",
                cursor = "pointer",
                on_hover = function(is_over: boolean)
                    popups.set_hover(popup_ctrl.spec, is_over, output_name, box_ref)
                end,
            }, items)
        end,
    }
end

return resources_widget
