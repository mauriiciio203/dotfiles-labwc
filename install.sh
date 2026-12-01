#!/bin/sh
set -e
echo "===> Instalando configuraciones definitivas de Labwc..."

TARGET_HOME="$HOME"
TARGET_USER="${USER:-$(id -un)}"
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"

mkdir -p "$TARGET_HOME/.config/labwc"
mkdir -p "$TARGET_HOME/.config/foot"
mkdir -p "$TARGET_HOME/.config/fuzzel"
mkdir -p "$TARGET_HOME/.config/waybar/larga"
mkdir -p "$TARGET_HOME/.config/waybar/pequena"
mkdir -p "$TARGET_HOME/.config/fastfetch"
mkdir -p "$TARGET_HOME/.config/wal/templates"
mkdir -p "$TARGET_HOME/.config/cava"
mkdir -p "$TARGET_HOME/.cache/wal"
mkdir -p "$TARGET_HOME/.local/bin"
mkdir -p "$TARGET_HOME/.local/share/themes/sin-bordes/openbox-3"
mkdir -p "$TARGET_HOME/Pictures/Wallpapers"

if [ -f "$SCRIPT_DIR/dotfiles-labwc.tar.gz" ]; then
    tar -xzvf "$SCRIPT_DIR/dotfiles-labwc.tar.gz" -C "$TARGET_HOME/"
    echo "===> Archivos extraídos correctamente para $TARGET_USER."
else
    echo "[!] No se encontró dotfiles-labwc.tar.gz en $SCRIPT_DIR."
    exit 1
fi

# Adaptar rutas hardcodeadas solo en los archivos de los dotfiles (sin recorrer carpetas pesadas)
for dir in \
    "$TARGET_HOME/.config/labwc" \
    "$TARGET_HOME/.config/foot" \
    "$TARGET_HOME/.config/fuzzel" \
    "$TARGET_HOME/.config/waybar" \
    "$TARGET_HOME/.config/fastfetch" \
    "$TARGET_HOME/.config/wal" \
    "$TARGET_HOME/.local/bin"; do
    if [ -d "$dir" ]; then
        find "$dir" -maxdepth 3 -type f -exec sed -i \
            -e "s|/home/eniplax|$TARGET_HOME|g" \
            -e "s|/home/han|$TARGET_HOME|g" \
            -e 's|\$HOME|'"$TARGET_HOME"'|g' {} +
    fi
done

# Asegurar que exista el estado de barra por defecto sin sobrescribir una elección previa
[ -f "$TARGET_HOME/.config/waybar/estado" ] || printf "larga\n" > "$TARGET_HOME/.config/waybar/estado"

# Garantizar que autostart llame a bar-aplicar y no lance una barra duplicada
if [ -f "$TARGET_HOME/.config/labwc/autostart" ]; then
    sed -i 's|.*waybar -c.*|setsid "$HOME/.local/bin/bar-aplicar" >/dev/null 2>\&1 < /dev/null \&|' "$TARGET_HOME/.config/labwc/autostart"
fi

# Configuración de cava sin separación entre barras si no existe
if [ ! -f "$TARGET_HOME/.config/cava/config" ]; then
    cat << 'CAVAEOF' > "$TARGET_HOME/.config/cava/config"
[general]
framerate = 60
bars = 0
bar_width = 1
bar_spacing = 0
autosens = 1

[input]
method = pipewire
source = auto

[output]
method = ncurses
channels = stereo
mono_option = average

[color]
foreground = 'white'
CAVAEOF
fi

# Localizar pywal
WAL_BIN=""
if command -v wal >/dev/null 2>&1; then
    WAL_BIN="$(command -v wal)"
elif [ -x "$TARGET_HOME/.local/bin/wal" ]; then
    WAL_BIN="$TARGET_HOME/.local/bin/wal"
fi

# Generar paleta inicial si faltan archivos en ~/.cache/wal/
if [ ! -f "$TARGET_HOME/.cache/wal/colors-foot.ini" ] || [ ! -f "$TARGET_HOME/.cache/wal/colors-waybar.css" ] || [ ! -f "$TARGET_HOME/.cache/wal/labwc-themerc" ]; then
    IMG=$(find "$TARGET_HOME/Pictures/Wallpapers" "$TARGET_HOME/Pictures" -maxdepth 2 -type f \( -iname "*.jpg" -o -iname "*.png" -o -iname "*.jpeg" -o -iname "*.webp" \) 2>/dev/null | head -n1)
    if [ -n "$IMG" ] && [ -n "$WAL_BIN" ]; then
        "$WAL_BIN" -n -q -i "$IMG" || true
    fi
fi

[ -f "$TARGET_HOME/.cache/wal/colors-foot.ini" ] || printf "[colors]\nbackground=141417\nforeground=e6e6eb\n" > "$TARGET_HOME/.cache/wal/colors-foot.ini"
[ -f "$TARGET_HOME/.cache/wal/colors-waybar.css" ] || printf "@define-color background #141417;\n@define-color foreground #e6e6eb;\n@define-color color1 #888892;\n" > "$TARGET_HOME/.cache/wal/colors-waybar.css"
[ -f "$TARGET_HOME/.cache/wal/labwc-themerc" ] || printf "menu.items.bg.color: #141417\nmenu.items.text.color: #e6e6eb\n" > "$TARGET_HOME/.cache/wal/labwc-themerc"

# Enlazar tema del menú Labwc con la paleta dinámica de Pywal
ln -sf "$TARGET_HOME/.cache/wal/labwc-themerc" "$TARGET_HOME/.local/share/themes/sin-bordes/openbox-3/themerc"

# Permisos de ejecución
for script in \
    "$TARGET_HOME/.config/labwc/wallpaper-selector.sh" \
    "$TARGET_HOME/.config/labwc/autostart" \
    "$TARGET_HOME/.config/labwc/power-menu.sh" \
    "$TARGET_HOME/.config/labwc/screenshot-menu.sh"; do
    [ -f "$script" ] && chmod +x "$script"
done
chmod +x "$TARGET_HOME/.local/bin/"* 2>/dev/null || true

# Configurar permisos de apagado/reinicio sin contraseña si no hay loginctl
if ! command -v loginctl >/dev/null 2>&1; then
    echo "===> Configurando permisos de apagado/reinicio para el menú de energía..."
    POWEROFF_BIN=$(command -v poweroff || echo "/sbin/poweroff")
    REBOOT_BIN=$(command -v reboot || echo "/sbin/reboot")
    if command -v sudo >/dev/null 2>&1; then
        printf "%s ALL=(ALL) NOPASSWD: %s, %s\n" "$TARGET_USER" "$POWEROFF_BIN" "$REBOOT_BIN" | sudo tee /etc/sudoers.d/labwc-power >/dev/null
        sudo chmod 0440 /etc/sudoers.d/labwc-power
    elif command -v doas >/dev/null 2>&1 && [ -f /etc/doas.conf ]; then
        grep -qxF "permit nopass $TARGET_USER cmd $POWEROFF_BIN" /etc/doas.conf 2>/dev/null || \
            echo "permit nopass $TARGET_USER cmd $POWEROFF_BIN" | doas tee -a /etc/doas.conf >/dev/null
        grep -qxF "permit nopass $TARGET_USER cmd $REBOOT_BIN" /etc/doas.conf 2>/dev/null || \
            echo "permit nopass $TARGET_USER cmd $REBOOT_BIN" | doas tee -a /etc/doas.conf >/dev/null
    fi
fi

echo "===> ¡Instalación completa para $TARGET_USER! Ejecuta 'labwc --reconfigure'."
