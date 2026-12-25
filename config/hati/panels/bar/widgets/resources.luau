--!strict

local ui = require("@hati/ui")
local bar_icons = require("../icons")
local popup_mod = require("../popup")
local resources_popup = require("../resources_popup")
local anchor_mod = require("./anchor")

local function resource_ring(key: string, icon_svg: string, ratio: number, fg: { number }, track_col: { number })
    local clamped = math.clamp(ratio, 0, 1)
    return ui.stack({
        width = 24,
        height = 24,
        align = "center",
        justify = "center",
    }, {
        ui.canvas({
            key = key .. "_arc",
            position = "absolute",
            left = 0,
            top = 0,
            width = 24,
            height = 24,
        }, function(draw_ctx, box)
            draw_ctx:arc(box.x, box.y, box.w, box.h, track_col, {
                start_angle = 0,
                sweep_angle = math.pi * 2,
                thickness = 2.2,
            })
            if clamped > 0.01 then
                draw_ctx:arc(box.x, box.y, box.w, box.h, fg, {
                    start_angle = -math.pi * 0.5,
                    sweep_angle = clamped * math.pi * 2,
                    thickness = 2.2,
                })
            end
        end),
        ui.icon(icon_svg, {
            size = 11,
            color = fg,
        }),
    })
end

local resources_widget = {}

function resources_widget.create(ctx: any, popups: any)
    local popup_ctrl = resources_popup.create()
    local boxes: { [string]: popup_mod.AnchorBox } = {}

    return {
        render = function(output_name: string?, colors: any)
            local r = ctx.resources.data:get()
            local track = ctx.color_utils.transparentize(colors.outline_variant, 0.45)
            local out_key = output_name or "__default__"
            local key = "bar_resources_" .. out_key
            local box_ref, tracker = anchor_mod.tracker(boxes, out_key, key)

            local items: { any } = { tracker }

            local ram_pct = math.floor(r.ram + 0.5)
            items[#items + 1] = resource_ring(
                key .. "_ram",
                bar_icons.ram,
                r.ram / 100,
                if ram_pct >= 95 then colors.error else colors.on_layer1,
                track
            )

            local cpu_pct = math.floor(r.cpu + 0.5)
            items[#items + 1] = resource_ring(
                key .. "_cpu",
                bar_icons.cpu,
                r.cpu / 100,
                if cpu_pct >= 90 then colors.error else colors.on_layer1,
                track
            )

            local disk_pct = math.floor(r.disk + 0.5)
            items[#items + 1] = resource_ring(
                key .. "_dsk",
                bar_icons.disk,
                r.disk / 100,
                if disk_pct >= 90 then colors.error else colors.on_layer1,
                track
            )

            if r.swap_total_gb > 0 then
                local swap_pct = math.floor(r.swap + 0.5)
                items[#items + 1] = resource_ring(
                    key .. "_swp",
                    bar_icons.swap,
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
