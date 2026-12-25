--!strict

local m3e = require("@hati/m3e")
local ui = require("@hati/ui")

local fonts = require("../theme/fonts")
local theme = require("../theme")

export type TabSpec = {
    label: string,
    badge: number?,
}

export type PillTabsState = {
    tab: number,
    prev_tab: number,
    slide_dir: number,
    gen: number,
    set_tab: (index: number) -> (),
}

export type PillTabsProps = {
    key: string,
    width: number,
    tabs: { TabSpec },
    active: number,
    alpha: number,
    on_change: (index: number) -> (),
}

export type CrossfadeBodyProps = {
    key: string,
    width: number,
    height: number,
    state: PillTabsState,
    alpha: number,
    render_tab: (tab_index: number, alpha: number, height: number) -> ui.Node,
}

local pill_tabs = {}

function pill_tabs.create_state(initial: number?): PillTabsState
    local self: PillTabsState
    self = {
        tab = initial or 0,
        prev_tab = initial or 0,
        slide_dir = 1,
        gen = 0,
        set_tab = function(next_index: number)
            if next_index == self.tab then
                return
            end
            self.prev_tab = self.tab
            self.slide_dir = if next_index > self.tab then 1 else -1
            self.tab = next_index
            self.gen += 1
        end,
    }
    return self
end

function pill_tabs.bar(props: PillTabsProps): ui.Node
    local colors = theme.colors:get()
    local alpha = props.alpha
    local count = math.max(1, #props.tabs)
    local tab_w = (props.width - 8) / count
    local tab_pos = ui.spring(props.key .. "_pos", props.active, m3e.motion.expressive.fast_spatial)

    local buttons: { ui.Node } = {}
    for i, item in ipairs(props.tabs) do
        local idx = i - 1
        local tkey = props.key .. "_btn_" .. tostring(idx)
        local inter = ui.interaction(tkey)
        local is_on = props.active == idx

        local content: { ui.Node } = {
            ui.text(item.label, {
                font = if is_on then fonts.bold else fonts.main,
                font_size = 14,
                color = ui.with_alpha(
                    if is_on then colors.on_secondary_container else colors.on_surface_variant,
                    alpha
                ),
            }),
        }

        if item.badge ~= nil and item.badge > 0 then
            content[#content + 1] = ui.box({
                width = 20,
                height = 20,
                radius = 999,
                background = ui.with_alpha(colors.primary, alpha),
                justify = "center",
                align = "center",
            }, {
                ui.text(tostring(item.badge), {
                    font = fonts.bold,
                    font_size = 11,
                    color = ui.with_alpha(colors.on_primary, alpha),
                }),
            })
        end

        buttons[#buttons + 1] = ui.row({
            key = tkey,
            width = tab_w,
            height = 34,
            radius = 999,
            background = if (not is_on) and inter.hovered
                then ui.with_alpha(colors.on_surface, alpha * 0.08)
                else nil,
            justify = "center",
            align = "center",
            gap = 5,
            cursor = "pointer",
            on_click = function()
                props.on_change(idx)
            end,
        }, content)
    end

    return ui.stack({
        width = props.width,
        height = 42,
        padding = 4,
        radius = 999,
        background = ui.with_alpha(colors.layer3, alpha),
    }, {
        ui.box({
            position = "absolute",
            left = math.floor(4 + tab_pos * tab_w + 0.5),
            top = 4,
            width = math.floor(tab_w + 0.5),
            height = 34,
            radius = 999,
            background = ui.with_alpha(colors.secondary_container, alpha),
        }),
        ui.row({ width = "100%", height = 34 }, buttons),
    })
end

function pill_tabs.body(props: CrossfadeBodyProps): ui.Node
    local st = props.state
    local s_gen = ui.spring(props.key .. "_gen", st.gen, { stiffness = 340, damping = 0.88 })
    local t = math.clamp(1 - (st.gen - s_gen), 0, 1)
    local fading = st.prev_tab ~= st.tab and t < 0.99
    local view_h = math.floor(
        ui.spring(props.key .. "_h", props.height, { damping = 1.0, stiffness = 420.0 }) + 0.5
    )

    if fading then
        local out_dx = math.floor(-st.slide_dir * 24 * t + 0.5)
        local in_dx = math.floor(st.slide_dir * 24 * (1 - t) + 0.5)
        local out_a = props.alpha * (1 - t) * (1 - t)
        local in_a = props.alpha * t
        local layers: { ui.Node } = {}
        if out_a > 0.01 then
            layers[#layers + 1] = ui.box({
                position = "absolute",
                left = out_dx,
                top = 0,
                width = props.width,
            }, props.render_tab(st.prev_tab, out_a, view_h))
        end
        if in_a > 0.01 then
            layers[#layers + 1] = ui.box({
                position = "absolute",
                left = in_dx,
                top = 0,
                width = props.width,
            }, props.render_tab(st.tab, in_a, view_h))
        end
        return ui.stack({
            width = props.width,
            height = view_h,
            clip = true,
        }, layers)
    end

    return ui.box({
        width = props.width,
        height = view_h,
        clip = true,
    }, props.render_tab(st.tab, props.alpha, view_h))
end

return pill_tabs
