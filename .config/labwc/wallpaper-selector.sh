#!/bin/sh
set -eu
bin="$HOME/.local/bin"
cache="$HOME/.cache/wal"
dir="$HOME/Pictures/Wallpapers"
apply() { "$bin/poem-process" swaybg -i "$1" -m fill; }
if [ "${1:-}" = --restore ]; then
    image=
    [ ! -r "$cache/poem-wallpaper" ] || read -r image < "$cache/poem-wallpaper" || :
    if [ ! -f "$image" ] && [ -r "$cache/wal" ]; then read -r image < "$cache/wal" || :; fi
    [ -f "$image" ] || image="$dir/wallhaven-21j38m_1366x768.png"
    [ ! -f "$image" ] || apply "$image"
    exit 0
fi
mkdir -p "$dir" "$cache"
image=$(find "$dir" -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.webp' \) | fzf --prompt="Wallpaper > " --preview='chafa -f sixel -s "${FZF_PREVIEW_COLUMNS}x${FZF_PREVIEW_LINES}" {}' --preview-window=right:60%:wrap) || exit 0
[ -f "$image" ] || exit 0
export PATH="$bin:$PATH"
if command -v wal >/dev/null; then
    wal -n -q -s -t -i "$image"
    if [ -s "$cache/colors-fuzzel.ini" ]; then
        # Conserva la fuente y la geometría; reemplaza solo [colors].
        f="$HOME/.config/fuzzel/fuzzel.ini"
        tmp=$(mktemp "$f.XXXXXX")
        trap 'rm -f "$tmp"' EXIT
        awk '/^\[colors\]/{exit} {print}' "$f" > "$tmp"
        sed -n '/^\[colors\]/,$p' "$cache/colors-fuzzel.ini" >> "$tmp"
        mv -f "$tmp" "$f"
    fi
fi
printf '%s\n' "$image" > "$cache/poem-wallpaper"
apply "$image"
labwc --reconfigure
exec "$bin/wal-waybar"
