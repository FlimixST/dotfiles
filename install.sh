#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"

PREFIX="/usr/local"
SRC_DIR="$XDG_DATA_HOME/skoll-dots/src"
SKIP_DEPS=0
SKIP_BUILD=0
SKIP_SESSION=0
USE_SYMLINK=0

SKOLL_REPO="https://github.com/FlimixST/skoll.git"
HATI_REPO="https://github.com/FlimixST/hati.git"

ARCH_PACKAGES=(
    git
    base-devel
    meson
    ninja
    pkgconf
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
    wl-clipboard
    cliphist
    libnotify
    wireplumber
    brightnessctl
)

usage() {
    cat <<'EOF'
Usage: ./install.sh [options]

Options:
  --prefix DIR     Install binaries under DIR/bin and libs under DIR/lib (default: /usr/local)
  --src-dir DIR    Directory for skoll and hati checkouts (default: ~/.local/share/skoll-dots/src)
  --link           Symlink config/hati and config/skoll into ~/.config instead of copying
  --skip-deps      Skip installing system packages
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

install_deps() {
    if [[ "$SKIP_DEPS" -eq 1 ]]; then
        log "Skipping dependency installation"
        return
    fi

    if command -v pacman >/dev/null 2>&1; then
        log "Installing Arch/CachyOS packages via pacman"
        sudo pacman -S --needed --noconfirm "${ARCH_PACKAGES[@]}"
    else
        cat <<'EOF'
[install] Non-Arch distro detected. Install these dependencies manually, then re-run with --skip-deps:
  - zig 0.17.1, git, bash, meson, ninja, pkg-config, ar
  - skoll: wayland-server, wayland-client, wayland-protocols, xkbcommon, pixman-1, libdrm,
           egl, gbm, glesv2, lcms2, xcb, xcb-ewmh, xcb-icccm, xcb-composite, xcb-render,
           xcb-res, xcb-xfixes, libinput, libseat, libudev, libliftoff, libdisplay-info, xwayland
  - hati:  libpipewire-0.3, libsystemd (sd-bus), freetype2, harfbuzz, libwebp, fontconfig
  - shell helpers: wl-clipboard, cliphist, libnotify, wireplumber, brightnessctl
EOF
        exit 1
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
    mkdir -p "$SRC_DIR"

    sync_repo "$SKOLL_REPO" "$SRC_DIR/skoll"
    sync_repo "$HATI_REPO" "$SRC_DIR/hati"

    log "Building skoll (ReleaseSafe)"
    (cd "$SRC_DIR/skoll" && zig build -Doptimize=ReleaseSafe)

    log "Building hati (ReleaseSafe)"
    (cd "$SRC_DIR/hati" && zig build -Doptimize=ReleaseSafe)

    local bin_dir="$PREFIX/bin"
    local lib_dir="$PREFIX/lib"

    log "Installing binaries to $bin_dir"
    run_as_target "$bin_dir" mkdir -p "$bin_dir" "$lib_dir"
    run_as_target "$bin_dir" install -Dm755 "$SRC_DIR/skoll/zig-out/bin/skoll" "$bin_dir/skoll"
    run_as_target "$bin_dir" install -Dm755 "$SRC_DIR/hati/zig-out/bin/hati" "$bin_dir/hati"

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

    local hati_dst="$XDG_CONFIG_HOME/hati"
    local skoll_dst="$XDG_CONFIG_HOME/skoll"

    backup_if_exists "$hati_dst"
    backup_if_exists "$skoll_dst"

    if [[ "$USE_SYMLINK" -eq 1 ]]; then
        log "Symlinking configs into $XDG_CONFIG_HOME"
        ln -s "$REPO_DIR/config/hati" "$hati_dst"
        ln -s "$REPO_DIR/config/skoll" "$skoll_dst"
    else
        log "Copying configs into $XDG_CONFIG_HOME"
        cp -a "$REPO_DIR/config/hati" "$hati_dst"
        cp -a "$REPO_DIR/config/skoll" "$skoll_dst"
        if [[ "$HOME" != "/home/flimixst" ]]; then
            sed -i "s|/home/flimixst|$HOME|g" "$skoll_dst/compositor.kdl"
        fi
    fi

    if [[ -d "$SRC_DIR/hati/types" && "$USE_SYMLINK" -eq 0 ]]; then
        cat >"$hati_dst/.luaurc" <<EOF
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
