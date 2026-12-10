#!/bin/sh
set -eu
bin="$HOME/.local/bin"
cache="$HOME/.cache/wal"
dir="$HOME/Pictures/Wallpapers"
apply() { "$bin/poem-process" swaybg -i "$1" -m fill; }

# Al iniciar sesión solo se restaura el fondo. No se ejecuta pywal ni se
# recarga labwc: así ninguna ventana flotante cambia de posición.
if [ "${1:-}" = --restore ]; then
    image=
    [ ! -r "$cache/poem-wallpaper" ] || read -r image < "$cache/poem-wallpaper" || :
    if [ ! -f "$image" ] && [ -r "$cache/wal" ]; then read -r image < "$cache/wal" || :; fi
    [ -f "$image" ] || image="$dir/wallhaven-21j38m_1366x768.png"
    [ ! -f "$image" ] || apply "$image"
    exit 0
fi

mkdir -p "$dir" "$cache"
if [ "${1:-}" = --set ]; then
    [ "$#" -ge 2 ] || { echo "uso: $0 --set IMAGEN" >&2; exit 2; }
    image=$2
else
    image=$(find "$dir" -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \) |
        fzf --prompt="Wallpaper > " --preview="$bin/wallpaper-preview {}" \
            --preview-window=right:60%:wrap) || exit 0
fi
[ -f "$image" ] || exit 0
export PATH="$bin:$PATH"

prev=
[ ! -r "$cache/poem-wallpaper" ] || read -r prev < "$cache/poem-wallpaper" || :
[ "$image" != "$prev" ] || exit 0
printf '%s\n' "$image" > "$cache/poem-wallpaper"

# El fondo se aplica primero: cambio inmediato y sin tocar labwc/Waybar.
apply "$image"

if command -v wal >/dev/null 2>&1; then
    wal -n -q -t -e -i "$image" || :
    if [ -s "$cache/colors-fuzzel.ini" ]; then
        # Conserva la fuente y la geometría; reemplaza solo [colors].
        f="$HOME/.config/fuzzel/fuzzel.ini"
        if [ -f "$f" ]; then
            tmp=$(mktemp "$f.XXXXXX")
            trap 'rm -f "$tmp"' EXIT
            awk '/^\[colors\]/{exit} {print}' "$f" > "$tmp"
            sed -n '/^\[colors\]/,$p' "$cache/colors-fuzzel.ini" >> "$tmp"
            mv -f "$tmp" "$f"
            trap - EXIT
        fi
    fi
fi

# wal-waybar actualiza Waybar y tema-aplicar recarga los bordes de labwc con
# SIGHUP (equivalente seguro a --reconfigure: no recoloca ventanas flotantes).
exec "$bin/wal-waybar"

