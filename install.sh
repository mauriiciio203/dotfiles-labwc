#!/bin/sh
# Instala únicamente archivos administrados por Poemwc y guarda una copia reversible.
set -eu
umask 077
root=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
[ "$(id -u)" -ne 0 ] || { echo 'No ejecutes el instalador como root.' >&2; exit 1; }
[ "${XDG_CONFIG_HOME:-$HOME/.config}" = "$HOME/.config" ] &&
[ "${XDG_CACHE_HOME:-$HOME/.cache}" = "$HOME/.cache" ] &&
[ "${XDG_DATA_HOME:-$HOME/.local/share}" = "$HOME/.local/share" ] || {
    echo 'Esta versión requiere las rutas XDG predeterminadas del usuario.' >&2; exit 1;
}
state="$HOME/.local/state/poemwc/backups"
case "${1:-}" in
    --restore)
        [ "$#" -eq 2 ] || exit 2
        case "$2" in ''|*[!a-zA-Z0-9.-]*|.*) echo 'ID de copia inválido' >&2; exit 2;; esac
        backup="$state/$2"
        [ -f "$backup/manifest" ] || { echo 'Copia no encontrada' >&2; exit 1; }
        while IFS= read -r rel; do
            case "$rel" in .config/*|.local/bin/*|.local/share/themes/*|.cache/wal/*) ;; *) exit 1;; esac
            case "/$rel/" in */../*) exit 1;; esac
            if [ -f "$backup/files/$rel" ] || [ -L "$backup/files/$rel" ]; then
                mkdir -p "$HOME/${rel%/*}"
                rm -f "$HOME/$rel"
                cp -pP "$backup/files/$rel" "$HOME/$rel"
            else
                rm -f "$HOME/$rel"
            fi
        done < "$backup/manifest"
        echo 'Copia restaurada. Cierra sesión y vuelve a entrar.'
        exit 0;;
    --with-infinite) infinite=yes;;
    --without-infinite|"") infinite=no;;
    *) printf '%s\n' 'Uso: sh install.sh [--with-infinite|--without-infinite|--restore ID]' >&2; exit 2;;
esac
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
trap 'exit 1' HUP INT TERM
cp -R "$root/.config" "$root/.local" "$stage/"
if [ "$infinite" = yes ]; then
    command -v "${CARGO:-cargo}" >/dev/null || { echo 'Falta Cargo.' >&2; exit 1; }
    (cd "$root/labwc-infinite" && "${CARGO:-cargo}" build --release --locked)
    cp "${CARGO_TARGET_DIR:-$root/labwc-infinite/target}/release/labwc-infinite" "$stage/.local/bin/labwc-infinite"
    # Labwc no expande $HOME: delegar en sh y pasar el subcomando como argumentos.
    bin="sh -c 'exec \"\$HOME/.local/bin/labwc-infinite\" \"\$@\"' poemwc"
    "$stage/.local/bin/labwc-infinite" print-keybinds --bin "$bin" > "$stage/kb"
    "$stage/.local/bin/labwc-infinite" print-mouse --fragment --bin "$bin" > "$stage/ms"
    rc="$stage/.config/labwc/rc.xml"
    awk -v kb="$stage/kb" -v ms="$stage/ms" '
      /<\/keyboard>/ {while ((getline line < kb)>0) print line; close(kb)}
      /<\/mouse>/ {while ((getline line < ms)>0) print line; close(ms)}
      {print}' "$rc" > "$stage/rc.xml"
    mv "$stage/rc.xml" "$rc"
    mkdir -p "$stage/.config/labwc-infinite"
    if [ ! -e "$HOME/.config/labwc-infinite/config" ]; then
        "$stage/.local/bin/labwc-infinite" print-config > "$stage/.config/labwc-infinite/config"
    fi
else
    # Sin infinito no se ejecuta un binario antiguo dejado por otra instalación.
    sed '/^# BEGIN labwc-infinite$/,/^# END labwc-infinite$/d' "$stage/.config/labwc/autostart" > "$stage/autostart"
    mv "$stage/autostart" "$stage/.config/labwc/autostart"
    chmod 755 "$stage/.config/labwc/autostart"
fi
if command -v xmllint >/dev/null; then
    xmllint --noout "$stage/.config/labwc/rc.xml" "$stage/.config/labwc/menu.xml"
fi
mkdir -p "$stage/.cache/wal" "$stage/.local/share/themes/sin-bordes/openbox-3"
# No se escribe sobre una paleta del usuario. Añade únicamente el borde faltante en paletas antiguas.
if [ ! -s "$HOME/.cache/wal/colors-foot.ini" ]; then
    printf '[colors]\nbackground=141417\nforeground=e6e6eb\n' > "$stage/.cache/wal/colors-foot.ini"
fi
if [ -s "$HOME/.cache/wal/labwc-themerc" ]; then
    awk '/^border.width:|^window\.(active|inactive)\.border\.color:|^window.border.width:/ {next} {print}' \
        "$HOME/.cache/wal/labwc-themerc" > "$stage/.cache/wal/labwc-themerc"
    color=$(awk -F= '/^border=[0-9a-fA-F]+$/ && length($2)==8 { print "#" substr($2,1,6); exit }' "$HOME/.cache/wal/colors-fuzzel.ini" 2>/dev/null || :)
    [ -n "$color" ] || color='#515151'
    printf '\nborder.width: 2\nwindow.active.border.color: %s\nwindow.inactive.border.color: %s\n' "$color" "$color" >> "$stage/.cache/wal/labwc-themerc"
else
    cp "$stage/.config/labwc/themerc" "$stage/.cache/wal/labwc-themerc"
fi
# Enlace relativo: no contiene el usuario del autor ni depende de /home/.
ln -s ../../../../../.cache/wal/labwc-themerc "$stage/.local/share/themes/sin-bordes/openbox-3/themerc"
# Conserva los colores actuales de Fuzzel y deja intactos sus controles y geometría.
f="$stage/.config/fuzzel/fuzzel.ini"
if [ -s "$HOME/.cache/wal/colors-fuzzel.ini" ] && grep -q '^\[colors\]' "$HOME/.cache/wal/colors-fuzzel.ini"; then
    awk '/^\[colors\]/{exit} {print}' "$f" > "$stage/fuzzel"
    sed -n '/^\[colors\]/,$p' "$HOME/.cache/wal/colors-fuzzel.ini" >> "$stage/fuzzel"
    mv "$stage/fuzzel" "$f"
fi
mkdir -p "$state"
backup=$(mktemp -d "$state/$(date +%Y%m%d-%H%M%S).XXXXXX")
(cd "$stage" && find .config .local .cache \( -type f -o -type l \) -print | LC_ALL=C sort) > "$backup/manifest"
# No se instalan los estados de barra/fuente, ni se tocan scripts ajenos.
while IFS= read -r rel; do
    target="$HOME/$rel"
    if [ -f "$target" ] || [ -L "$target" ]; then
        mkdir -p "$backup/files/${rel%/*}"
        cp -pP "$target" "$backup/files/$rel"
    elif [ -e "$target" ]; then
        echo "No puedo reemplazar $target: no es un archivo." >&2; exit 1
    fi
done < "$backup/manifest"
printf 'ID de copia: %s\n' "${backup##*/}"
while IFS= read -r rel; do
    target="$HOME/$rel"
    mkdir -p "${target%/*}"
    tmp=$(mktemp -d "${target%/*}/.poemwc.XXXXXX")
    cp -pP "$stage/$rel" "$tmp/new"
    mv -f "$tmp/new" "$target"
    rmdir "$tmp"
done < "$backup/manifest"
"$HOME/.local/bin/fuente-aplicar" --no-reload
"$HOME/.local/bin/wal-waybar" --no-reload
mkdir -p "$HOME/Pictures/Wallpapers"
echo 'Instalado. Cierra sesión y vuelve a entrar para no mezclar procesos antiguos y nuevos.'
