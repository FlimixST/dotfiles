--!strict

local ui = require("@hati/ui")
local bar_icons = require("../icons")

local MAX_WIDTH = 280
local DISC_SIZE = 20
local GAP = 6
local PADDING_X = 5
local FONT_SIZE = 14
local MAX_TEXT_WIDTH = MAX_WIDTH - DISC_SIZE - GAP - PADDING_X * 2 - 4

local function fit_text(text: string, max_width: number, font_size: number, font: string?): string
    local w = ui.measure_text(text, font_size, font)
    if w <= max_width then
        return text
    end

    local ellipsis = "..."
    local ell_w = ui.measure_text(ellipsis, font_size, font)
    if ell_w >= max_width then
        return ellipsis
    end

    local offsets: { number } = {}
    if utf8.len(text) ~= nil then
        for pos in utf8.codes(text) do
            offsets[#offsets + 1] = pos
        end
    else
        for i = 1, #text do
            offsets[i] = i
        end
    end
    if #offsets == 0 then
        return text
    end

    local lo = 1
    local hi = #offsets
    local best = 0
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        local end_byte = if mid < #offsets then (offsets[mid + 1] - 1) else #text
        local candidate = text:sub(1, end_byte) .. ellipsis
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
    return text:sub(1, best) .. ellipsis
end

local media = {}

function media.create(ctx: any)
    local cached_label: string? = nil
    local cached_font: string? = nil
    local cached_fitted = ""

    return {
        render = function(_output_name: string?, colors: any)
            local data = ctx.media.player:get()
            local active = data ~= nil and data.active
            local playing = data ~= nil and data.playing
            local clean_title = if data ~= nil and data.clean_title ~= nil then data.clean_title else ""
            local artist = if data ~= nil and data.artist ~= nil then data.artist else ""
            local title = if clean_title ~= "" then clean_title else ctx.tr("No media")
            local label = if active and artist ~= "" then (title .. " - " .. artist) else title
            local font = ctx.fonts.main
            if label ~= cached_label or font ~= cached_font then
                cached_label = label
                cached_font = font
                cached_fitted = fit_text(label, MAX_TEXT_WIDTH, FONT_SIZE, font)
            end

            local disc = ui.stack({
                width = DISC_SIZE,
                height = DISC_SIZE,
                radius = 999,
                background = colors.on_secondary_container,
                align = "center",
                justify = "center",
            }, {
                ui.icon(if playing then bar_icons.pause else bar_icons.music_note, {
                    size = 12,
                    color = colors.layer1_base,
                }),
            })

            return ui.row({
                key = "bar_media",
                min_width = 100,
                max_width = MAX_WIDTH,
                gap = GAP,
                padding_x = PADDING_X,
                align = "center",
                justify = "center",
                clip = true,
                cursor = "pointer",
                on_click = function()
                    ctx.states.toggle("media_controls_open", true)
                end,
                on_middle_click = function()
                    ctx.media.play_pause()
                end,
                on_right_click = function()
                    ctx.media.next()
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
