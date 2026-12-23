#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"

PREFIX="/usr/local"
SRC_DIR="$XDG_DATA_HOME/skoll-dots/src"
SKIP_DEPS=0
SKIP_APPS=0
SKIP_BUILD=0
SKIP_SESSION=0
USE_SYMLINK=0

SKOLL_REPO="https://github.com/FlimixST/skoll.git"
HATI_REPO="https://github.com/FlimixST/hati.git"
MANI_REPO="https://github.com/FlimixST/mani.git"
RMMD_REPO="https://github.com/FlimixST/rmmd.git"

CORE_PACKAGES=(
    git
    base-devel
    clang
    meson
    ninja
    pkgconf
    rust
    zig
    wayland
    wayland-protocols
    libxkbcommon
    pixman
    libdrm
    mesa
    lcms2
    libxcb
    xcb-util-wm
    xcb-util-renderutil
    xcb-util-image
    libinput
    seatd
    systemd-libs
    libliftoff
    libdisplay-info
    xorg-xwayland
    pipewire
    freetype2
    harfbuzz
    libwebp
    fontconfig
)

BASIC_PACKAGES=(
    bc
    coreutils
    cliphist
    cmake
    curl
    wget
    ripgrep
    jq
    xdg-user-dirs
    nautilus
    ghostty
    rsync
    go-yq
    wl-clipboard
    libnotify
    wireplumber
    brightnessctl
    pavucontrol
    fuzzel
    mpv
    breeze
    eza
    fish
    starship
    ttf-jetbrains-mono-nerd
)

THEME_AUR_PACKAGES=(
    adw-gtk-theme-git
    breeze-plus
    otf-space-grotesk
    ttf-material-symbols-variable-git
    ttf-readex-pro
    ttf-rubik-vf
    ttf-twemoji
    bibata-cursor-theme-bin
)

PERSONAL_PACKAGES=(
    firefox
    code
    opencode
    nodejs
    rustup
    docker
    github-cli
    steam
    gamemode
    gamescope
    qbittorrent
    opentabletdriver
    tabby-bin
    throne-bin
    timeswitch
    pear-desktop
    filelight
    vesktop-bin
    materialgram-bin
)

usage() {
    cat <<'EOF'
Usage: ./install.sh [options]

Options:
  --prefix DIR     Install binaries under DIR/bin and libs under DIR/lib (default: /usr/local)
  --src-dir DIR    Directory for skoll and hati checkouts (default: ~/.local/share/skoll-dots/src)
  --link           Symlink all entries from config/ into ~/.config instead of copying
  --skip-deps      Skip installing system packages and fonts/themes
  --skip-apps      Skip installing personal desktop apps (firefox, steam, vesktop, etc.)
  --skip-build     Skip cloning and building skoll and hati
  --skip-session   Skip installing /usr/share/wayland-sessions/skoll.desktop
  -h, --help       Show this help
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --prefix)
            PREFIX="$2"
            shift 2
            ;;
        --src-dir)
            SRC_DIR="$2"
            shift 2
            ;;
        --link)
            USE_SYMLINK=1
            shift
            ;;
        --skip-deps)
            SKIP_DEPS=1
            shift
            ;;
        --skip-apps)
            SKIP_APPS=1
            shift
            ;;
        --skip-build)
            SKIP_BUILD=1
            shift
            ;;
        --skip-session)
            SKIP_SESSION=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

log() {
    printf '[install] %s\n' "$*"
}

need_sudo_for() {
    local target="$1"
    if [[ -e "$target" ]]; then
        [[ ! -w "$target" ]]
    else
        [[ ! -w "$(dirname "$target")" ]]
    fi
}

run_as_target() {
    local target="$1"
    shift
    if need_sudo_for "$target"; then
        sudo "$@"
    else
        "$@"
    fi
}

find_aur_helper() {
    if command -v paru >/dev/null 2>&1; then
        echo "paru"
    elif command -v yay >/dev/null 2>&1; then
        echo "yay"
    else
        echo ""
    fi
}

install_aur_missing() {
    local aur="$1"
    shift
    local missing=()
    local pkg
    for pkg in "$@"; do
        if ! pacman -T "$pkg" >/dev/null 2>&1; then
            missing+=("$pkg")
        fi
    done
    if [[ ${#missing[@]} -eq 0 ]]; then
        log "All requested AUR packages already satisfied"
        return
    fi
    "$aur" -S --needed --noconfirm "${missing[@]}"
}

install_deps() {
    if [[ "$SKIP_DEPS" -eq 1 ]]; then
        log "Skipping dependency installation"
        return
    fi

    if ! command -v pacman >/dev/null 2>&1; then
        cat <<'EOF'
[install] Non-Arch distro detected. Install these dependencies manually, then re-run with --skip-deps:
  - zig 0.17.1, rust/cargo, clang, git, bash, meson, ninja, pkg-config, ar
  - skoll: wayland-server, wayland-client, wayland-protocols, xkbcommon, pixman-1, libdrm,
           egl, gbm, glesv2, lcms2, xcb, xcb-ewmh, xcb-icccm, xcb-composite, xcb-render,
           xcb-res, xcb-xfixes, libinput, libseat, libudev, libliftoff, libdisplay-info, xwayland
  - hati:  wayland-client, xkbcommon, gbm, libdrm, libpipewire-0.3
  - shell/apps: ghostty, fish, starship, eza, fuzzel, mpv, nautilus,
                wl-clipboard, cliphist, libnotify, wireplumber, brightnessctl, pavucontrol
EOF
        exit 1
    fi

    log "Installing core build/runtime packages via pacman"
    sudo pacman -S --needed --noconfirm "${CORE_PACKAGES[@]}" "${BASIC_PACKAGES[@]}"

    local aur
    aur="$(find_aur_helper)"

    if [[ -n "$aur" ]]; then
        log "Installing fonts and theme packages via $aur"
        install_aur_missing "$aur" "${THEME_AUR_PACKAGES[@]}"
        if [[ "$SKIP_APPS" -eq 0 ]]; then
            log "Installing personal apps via $aur"
            install_aur_missing "$aur" "${PERSONAL_PACKAGES[@]}"
        else
            log "Skipping personal apps (--skip-apps)"
        fi
    else
        log "No AUR helper (paru/yay) found; skipping AUR theme/font packages:"
        printf '  %s\n' "${THEME_AUR_PACKAGES[@]}"
        if [[ "$SKIP_APPS" -eq 0 ]]; then
            log "Install paru or yay and re-run to install personal apps:"
            printf '  %s\n' "${PERSONAL_PACKAGES[@]}"
        fi
    fi
}

check_zig() {
    if ! command -v zig >/dev/null 2>&1; then
        echo "[install] zig not found in PATH (requires Zig 0.17.1)" >&2
        exit 1
    fi
    local ver
    ver="$(zig version)"
    log "Using zig $ver"
}

check_rust() {
    if ! command -v cargo >/dev/null 2>&1; then
        echo "[install] cargo not found in PATH (requires Rust toolchain)" >&2
        exit 1
    fi
    local ver
    ver="$(rustc --version)"
    log "Using $ver"
}

sync_repo() {
    local url="$1"
    local dir="$2"
    if [[ -d "$dir/.git" ]]; then
        log "Updating $dir"
        git -C "$dir" pull --ff-only
    else
        log "Cloning $url -> $dir"
        mkdir -p "$(dirname "$dir")"
        git clone "$url" "$dir"
    fi
}

build_and_install_binaries() {
    if [[ "$SKIP_BUILD" -eq 1 ]]; then
        log "Skipping skoll and hati build"
        return
    fi

    check_zig
    check_rust
    mkdir -p "$SRC_DIR"

    sync_repo "$SKOLL_REPO" "$SRC_DIR/skoll"
    sync_repo "$RMMD_REPO" "$SRC_DIR/rmmd"
    sync_repo "$MANI_REPO" "$SRC_DIR/mani"
    sync_repo "$HATI_REPO" "$SRC_DIR/hati"

    log "Building skoll (ReleaseSafe)"
    (cd "$SRC_DIR/skoll" && zig build -Doptimize=ReleaseSafe)

    log "Building hati (release)"
    (cd "$SRC_DIR/hati" && cargo build --release)

    local bin_dir="$PREFIX/bin"
    local lib_dir="$PREFIX/lib"

    log "Installing binaries to $bin_dir"
    run_as_target "$bin_dir" mkdir -p "$bin_dir" "$lib_dir"
    run_as_target "$bin_dir" install -Dm755 "$SRC_DIR/skoll/zig-out/bin/skoll" "$bin_dir/skoll"
    run_as_target "$bin_dir" install -Dm755 "$SRC_DIR/hati/target/release/hati" "$bin_dir/hati"

    if [[ -f "$SRC_DIR/skoll/zig-out/lib/libskoll_vram_layer.so" ]]; then
        run_as_target "$lib_dir" install -Dm755 \
            "$SRC_DIR/skoll/zig-out/lib/libskoll_vram_layer.so" \
            "$lib_dir/libskoll_vram_layer.so"
    fi
}

backup_if_exists() {
    local dst="$1"
    if [[ -e "$dst" || -L "$dst" ]]; then
        local ts
        ts="$(date +%Y%m%d-%H%M%S)"
        local bak="${dst}.bak.${ts}"
        log "Backing up $dst -> $bak"
        mv "$dst" "$bak"
    fi
}

install_configs() {
    mkdir -p "$XDG_CONFIG_HOME"

    for src in "$REPO_DIR"/config/*; do
        local name
        name="$(basename "$src")"
        local dst="$XDG_CONFIG_HOME/$name"
        backup_if_exists "$dst"

        if [[ "$USE_SYMLINK" -eq 1 ]]; then
            log "Symlinking $name -> $dst"
            ln -s "$src" "$dst"
        else
            log "Copying $name -> $dst"
            cp -a "$src" "$dst"
        fi
    done

    if [[ "$USE_SYMLINK" -eq 0 && "$HOME" != "/home/flimixst" ]]; then
        sed -i "s|/home/flimixst|$HOME|g" "$XDG_CONFIG_HOME/skoll/compositor.kdl"
    fi

    if [[ -d "$SRC_DIR/hati/types" && "$USE_SYMLINK" -eq 0 ]]; then
        cat >"$XDG_CONFIG_HOME/hati/.luaurc" <<EOF
{
    "languageMode": "strict",
    "aliases": {
        "hati": "$SRC_DIR/hati/types"
    }
}
EOF
    fi
}

install_session() {
    if [[ "$SKIP_SESSION" -eq 1 ]]; then
        log "Skipping Wayland session entry"
        return
    fi

    local dst="/usr/share/wayland-sessions/skoll.desktop"
    log "Installing Wayland session entry to $dst"
    sudo install -Dm644 "$REPO_DIR/skoll.desktop" "$dst"
}

verify_config() {
    local hati_bin=""
    if [[ -x "$PREFIX/bin/hati" ]]; then
        hati_bin="$PREFIX/bin/hati"
    elif command -v hati >/dev/null 2>&1; then
        hati_bin="$(command -v hati)"
    fi

    if [[ -n "$hati_bin" ]]; then
        log "Checking hati config with $hati_bin"
        "$hati_bin" check "$XDG_CONFIG_HOME/hati/init.luau"
    fi
}

install_deps
build_and_install_binaries
install_configs
install_session
verify_config

log "Done. Select 'skoll' in your display manager or run 'skoll' from a TTY."
