# Auto start skoll on tty1
if test -z "$DISPLAY" ;and test -z "$WAYLAND_DISPLAY" ;and test "$XDG_VTNR" -eq 1
    mkdir -p ~/.cache
    exec skoll > ~/.cache/skoll.log 2>&1
end
