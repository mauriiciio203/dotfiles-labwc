#!/bin/sh
set -e
echo "===> Instalando configuraciones definitivas de Labwc..."

TARGET_HOME="$HOME"
TARGET_USER="${USER:-$(id -un)}"

mkdir -p "$TARGET_HOME/.config/labwc"
mkdir -p "$TARGET_HOME/.config/foot"
mkdir -p "$TARGET_HOME/.config/fuzzel"
mkdir -p "$TARGET_HOME/.config/waybar/larga"
mkdir -p "$TARGET_HOME/.config/waybar/pequena"
mkdir -p "$TARGET_HOME/.config/fastfetch"
mkdir -p "$TARGET_HOME/.config/wal/templates"
mkdir -p "$TARGET_HOME/.local/bin"
mkdir -p "$TARGET_HOME/.local/share/themes/sin-bordes/openbox-3"
mkdir -p "$TARGET_HOME/Pictures/Wallpapers"

if [ -f "dotfiles-labwc.tar.gz" ]; then
    tar -xzvf dotfiles-labwc.tar.gz -C "$TARGET_HOME/"
    echo "===> Archivos extraídos correctamente para $TARGET_USER."
else
    echo "[!] No se encontró el paquete de respaldo en este directorio."
fi

# Adaptar rutas hardcodeadas de usuarios anteriores al usuario actual
for dir in "$TARGET_HOME/.config" "$TARGET_HOME/.local/bin"; do
    if [ -d "$dir" ]; then
        find "$dir" -type f -exec sed -i \
            -e "s|/home/eniplax|$TARGET_HOME|g" \
            -e "s|/home/han|$TARGET_HOME|g" \
            -e "s|\\\$HOME|$TARGET_HOME|g" {} +
    fi
done

# Enlazar tema del menú Labwc con la paleta dinámica de Pywal
ln -sf "$TARGET_HOME/.cache/wal/labwc-themerc" "$TARGET_HOME/.local/share/themes/sin-bordes/openbox-3/themerc"

# Generar paleta inicial si hay fondos disponibles
if [ ! -f "$TARGET_HOME/.cache/wal/colors-foot.ini" ] || [ ! -f "$TARGET_HOME/.cache/wal/colors-waybar.css" ]; then
    IMG=$(find "$TARGET_HOME/Pictures/Wallpapers" "$TARGET_HOME/Pictures" -type f \( -iname "*.jpg" -o -iname "*.png" -o -iname "*.jpeg" -o -iname "*.webp" \) 2>/dev/null | head -n1)
    if [ -n "$IMG" ] && command -v wal >/dev/null 2>&1; then
        wal -n -q -i "$IMG" || true
    fi
fi

[ -f "$TARGET_HOME/.config/labwc/wallpaper-selector.sh" ] && chmod +x "$TARGET_HOME/.config/labwc/wallpaper-selector.sh"
[ -f "$TARGET_HOME/.config/labwc/autostart" ] && chmod +x "$TARGET_HOME/.config/labwc/autostart"
[ -f "$TARGET_HOME/.config/labwc/power-menu.sh" ] && chmod +x "$TARGET_HOME/.config/labwc/power-menu.sh"
[ -f "$TARGET_HOME/.config/labwc/screenshot-menu.sh" ] && chmod +x "$TARGET_HOME/.config/labwc/screenshot-menu.sh"
chmod +x "$TARGET_HOME/.local/bin/"* 2>/dev/null || true

# Configurar permisos de apagado/reinicio sin contraseña si no hay loginctl
if ! command -v loginctl >/dev/null 2>&1; then
    echo "===> Configurando permisos de apagado/reinicio para el menú de energía..."
    POWEROFF_BIN=$(command -v poweroff || echo "/sbin/poweroff")
    REBOOT_BIN=$(command -v reboot || echo "/sbin/reboot")
    if command -v sudo >/dev/null 2>&1; then
        echo "$TARGET_USER ALL=(ALL) NOPASSWD: $POWEROFF_BIN, $REBOOT_BIN" | sudo tee /etc/sudoers.d/labwc-power >/dev/null
        sudo chmod 0440 /etc/sudoers.d/labwc-power
    elif command -v doas >/dev/null 2>&1; then
        echo "permit nopass $TARGET_USER cmd $POWEROFF_BIN" | doas tee -a /etc/doas.conf >/dev/null
        echo "permit nopass $TARGET_USER cmd $REBOOT_BIN" | doas tee -a /etc/doas.conf >/dev/null
    fi
fi

echo "===> ¡Instalación completa para $TARGET_USER! Ejecuta 'labwc --reconfigure'."
