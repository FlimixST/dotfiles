--!strict

local m3e = require("@hati/m3e")
local mpris = require("@hati/mpris")
local ui = require("@hati/ui")

local wm_helpers = require("../../../lib/wm_helpers")
local shell_state = require("../../../services/shell_state")
local theme = require("../../../theme")
local fonts = require("../../../theme/fonts")
local icons = require("../../../theme/icons")

local MAX_WIDTH = 280
local DISC_SIZE = 24
local GAP = 6
local PADDING_X = 5
local FONT_SIZE = 14
local MAX_TEXT_WIDTH = MAX_WIDTH - DISC_SIZE - GAP - PADDING_X * 2 - 4

local function fit_text(value: string, max_width: number, font_size: number, font: string?): string
    local w = ui.measure_text(value, font_size, font)
    if w <= max_width then
        return value
    end

    local ellipsis = "..."
    local ell_w = ui.measure_text(ellipsis, font_size, font)
    if ell_w >= max_width then
        return ellipsis
    end

    local offsets: { number } = {}
    if utf8.len(value) ~= nil then
        for pos in utf8.codes(value) do
            offsets[#offsets + 1] = pos
        end
    else
        for i = 1, #value do
            offsets[i] = i
        end
    end
    if #offsets == 0 then
        return value
    end

    local lo = 1
    local hi = #offsets
    local best = 0
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        local end_byte = if mid < #offsets then (offsets[mid + 1] - 1) else #value
        local candidate = value:sub(1, end_byte) .. ellipsis
        local cw = ui.measure_text(candidate, font_size, font)
        if cw <= max_width then
            best = end_byte
            lo = mid + 1
        else
            hi = mid - 1
        end
    end

    if best == 0 then
        return ellipsis
    end
    return value:sub(1, best) .. ellipsis
end

local media = {}

function media.create()
    local cached_label: string? = nil
    local cached_font: string? = nil
    local cached_fitted = ""

    return {
        render = function(output_name: string?, colors: theme.Palette): ui.Node
            local out_key = output_name or "__default__"
            local data = mpris.player:get()
            local active = data ~= nil and data.active
            local playing = data ~= nil and data.playing
            local clean_title = if data ~= nil and data.clean_title ~= nil then data.clean_title else ""
            local artist = if data ~= nil and data.artist ~= nil then data.artist else ""
            local title = if clean_title ~= "" then clean_title else "No media"
            local label = if active and artist ~= "" then (title .. " - " .. artist) else title
            local font = fonts.main
            if label ~= cached_label or font ~= cached_font then
                cached_label = label
                cached_font = font
                cached_fitted = fit_text(label, MAX_TEXT_WIDTH, FONT_SIZE, font)
            end

            local ratio = 0
            if active and data ~= nil and data.length_s > 0 then
                local live_pos = data.position_s
                if playing and data.position_ts > 0 then
                    live_pos += math.max(0, os.clock() - data.position_ts)
                end
                ratio = math.clamp(live_pos / data.length_s, 0, 1)
            end

            local icon_name = if playing
                then "pause"
                elseif active then "play_arrow"
                else "music_note"
            local fg = colors.on_layer1
            local track = ui.with_alpha(colors.outline_variant, 0.55)
            local ring_key = wm_helpers.output_key(out_key, "bar_media_ring")

            local disc = ui.stack({
                width = DISC_SIZE,
                height = DISC_SIZE,
                align = "center",
                justify = "center",
            }, {
                ui.box({
                    position = "absolute",
                    left = 0,
                    top = 0,
                }, {
                    m3e.circular_progress({
                        key = ring_key,
                        value = ratio,
                        size = DISC_SIZE,
                        thickness = 2.2,
                        color = fg,
                        track_color = track,
                    }),
                }),
                icons.node(icon_name, {
                    size = 13,
                    color = fg,
                    filled = true,
                }),
            })

            return ui.row({
                key = wm_helpers.output_key(out_key, "bar_media"),
                min_width = 100,
                max_width = MAX_WIDTH,
                gap = GAP,
                padding_x = PADDING_X,
                align = "center",
                justify = "center",
                clip = true,
                cursor = "pointer",
                on_click = function()
                    shell_state.toggle("media_controls", true)
                end,
                on_middle_click = function()
                    mpris.play_pause()
                end,
                on_right_click = function()
                    mpris.next()
                end,
            }, {
                disc,
                ui.text(cached_fitted, {
                    font = font,
                    font_size = FONT_SIZE,
                    color = colors.on_layer1,
                }),
            })
        end,
    }
end

return media
