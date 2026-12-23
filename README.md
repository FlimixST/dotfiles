# dotfiles

Personal Wayland desktop configuration built around [`skoll`](https://github.com/FlimixST/skoll) (tiling Wayland compositor) and [`hati`](https://github.com/FlimixST/hati) (Rust + Luau desktop shell).

> **Very early stage.** Expect bugs, rough edges, and breaking changes across `skoll`, `hati`, and these configs.

The previous Hyprland + Quickshell setup is preserved on the `legacy` branch.

## What is included

Configs under `config/` (installed into `~/.config/`):
- `hati/` - full Luau desktop shell (top bar with interactive popups, dock, workspace overview with live window previews, media controls, OSD, on-screen keyboard, right sidebar, wallpaper selector, region screenshot/Lens selector, screen corners, Material 3 Expressive theme)
- `skoll/compositor.kdl` - `skoll` compositor configuration (tiling, animations, keybinds, mousebinds, exclusive input for games, window rules, outputs, Vulkan VRAM limits)
- `fish/` - fish shell config (`config.fish`, `auto-skoll.fish` for tty1 autostart)
- `ghostty/`, `starship.toml`, `fuzzel/`, `mpv/`, `fontconfig/`
- `kde-material-you-colors/`, `kdeglobals`, `darklyrc`, `dolphinrc`

Installer and session:
- `install.sh` - automated installer for Arch / CachyOS (core deps, fonts/themes, personal apps, `skoll` + `hati` builds, all configs, Wayland session)
- `skoll.desktop` - display manager Wayland session entry

## Install (Arch / CachyOS)

```sh
git clone https://github.com/FlimixST/dotfiles.git ~/dotfiles
cd ~/dotfiles
./install.sh
```

`install.sh` will:
1. Install core build/runtime dependencies, shell utilities, fonts/themes, and personal apps via `pacman` and `paru`/`yay`
2. Clone and build `skoll` (`ReleaseSafe`) and `hati` (`--release`, along with `mani` and `rmmd`)
3. Install `skoll`, `hati`, and `libskoll_vram_layer.so` into `/usr/local`
4. Back up existing entries in `~/.config/` and install everything from `config/`
5. Install `/usr/share/wayland-sessions/skoll.desktop`
6. Validate `~/.config/hati/init.luau` with `hati check`

### Installer flags

```sh
./install.sh --link                 # symlink configs instead of copying
./install.sh --prefix ~/.local      # install binaries into ~/.local/bin
./install.sh --skip-apps            # skip personal apps (steam, vesktop, code, etc.)
./install.sh --skip-deps            # skip pacman/AUR package install
./install.sh --skip-build           # install configs only
./install.sh --skip-session         # skip /usr/share/wayland-sessions/skoll.desktop
```

## Other distributions

Install **Zig 0.17.1**, **Rust**, `clang`, and the system libraries listed in the [`skoll`](https://github.com/FlimixST/skoll#requirements) and [`hati`](https://github.com/FlimixST/hati#requirements) READMEs, then run:

```sh
./install.sh --skip-deps
```

## Personal settings note

`config/skoll/compositor.kdl` contains my monitor layout (`HDMI-A-1`, `DVI-D-1`, `HDMI-A-2`), autostart apps (`vesktop`, `materialgram`, `opentabletdriver`), audio card profiles, and game rules (`Palworld`, `osu!`). Edit `~/.config/skoll/compositor.kdl` after installation to match your hardware - `skoll` reloads it automatically on save.

## Credits

Design and layout inspiration from:

- [end-4/dots-hyprland](https://github.com/end-4/dots-hyprland)
- [pctrade/end4-pC](https://github.com/pctrade/end4-pC)
- [pctrade/end4pC](https://github.com/pctrade/end4pC)

## License

GPL-3.0. See [LICENSE](LICENSE).
