--!strict

export type ThemeConfig = {
    mode: "dark" | "light",
    variant: "expressive" | "tonal_spot" | "vibrant" | "neutral" | "monochrome" | "content" | "fidelity",
    contrast: number,
    motion: "expressive" | "standard",
    fallback_seed: string,
}

export type FontsConfig = {
    main: string,
    title: string,
    mono: string,
    main_file: string?,
    mono_file: string?,
}

export type WeatherConfig = {
    enable: boolean,
    city: string,
    use_uscs: boolean,
    fetch_interval: number,
}

export type HotkeyBindings = {
    overview: string,
    clipboard: string,
    sidebar: string,
    screenshot: string,
    wallpaper: string,
    media: string,
    osk: string,
}

export type Config = {
    theme: ThemeConfig,
    fonts: FontsConfig,
    apps: {
        terminal: string,
    },
    background: {
        hide_when_fullscreen: boolean,
        animation: string,
    },
    bar: {
        workspaces_shown: number,
        weather: WeatherConfig,
        show_unread_count: boolean,
    },
    dock: {
        default_pinned: { string },
        ignored_app_patterns: { string },
    },
    osd: {
        timeout: number,
    },
    overview: {
        enable: boolean,
        scale: number,
        rows: number,
        columns: number,
    },
    screen_corners: {
        enable: boolean,
        value_scroll: boolean,
        clickless: boolean,
        width: number,
        height: number,
        bottom_left_action: string,
        bottom_right_action: string,
    },
    time: {
        format: string,
        show_date: boolean,
        short_date_format: string,
        date_with_year_format: string,
        date_format: string,
        second_precision: boolean,
    },
    wallpaper_selector: {
        directory: string,
        columns: number,
        close_after_selection: boolean,
        default_sort: string,
    },
    hotkeys: HotkeyBindings,
}

local config: Config = {
    theme = {
        mode = "dark",
        variant = "tonal_spot",
        contrast = 0,
        motion = "expressive",
        fallback_seed = "#6750A4",
    },
    fonts = {
        main = "Google Sans Flex",
        title = "Google Sans Flex",
        mono = "JetBrains Mono",
        main_file = nil,
        mono_file = nil,
    },
    apps = {
        terminal = "kitty -1",
    },
    background = {
        hide_when_fullscreen = true,
        animation = "random",
    },
    bar = {
        workspaces_shown = 10,
        weather = {
            enable = true,
            -- Leave empty to auto-detect location by IP.
            city = "",
            use_uscs = false,
            fetch_interval = 10,
        },
        show_unread_count = false,
    },
    dock = {
        default_pinned = { "org.kde.dolphin", "kitty" },
        ignored_app_patterns = {},
    },
    osd = {
        timeout = 1000,
    },
    overview = {
        enable = true,
        scale = 0.18,
        rows = 2,
        columns = 5,
    },
    screen_corners = {
        enable = true,
        value_scroll = true,
        clickless = false,
        width = 250,
        height = 5,
        bottom_left_action = "none",
        bottom_right_action = "sidebar_right",
    },
    time = {
        format = "%I:%M %p",
        show_date = true,
        short_date_format = "%d/%m",
        date_with_year_format = "%d/%m/%Y",
        date_format = "%a, %d/%m",
        second_precision = false,
    },
    wallpaper_selector = {
        directory = "",
        columns = 4,
        close_after_selection = true,
        default_sort = "time",
    },
    hotkeys = {
        overview = "Super_L",
        clipboard = "Super+V",
        sidebar = "Super+I",
        screenshot = "Home",
        wallpaper = "Super+Ctrl+T",
        media = "Super+Shift+M",
        osk = "Super+Shift+K",
    },
}

return config
