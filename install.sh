#!/bin/sh
set -e

echo "===> Instalando configuraciones definitivas de Labwc para el usuario: $USER ($HOME)..."

mkdir -p "$HOME/.config/labwc"
mkdir -p "$HOME/.config/labwc/scripts"
mkdir -p "$HOME/.config/foot"
mkdir -p "$HOME/.config/fuzzel"
mkdir -p "$HOME/.config/fastfetch"
mkdir -p "$HOME/.config/wal/templates"
mkdir -p "$HOME/.cache/wal"
mkdir -p "$HOME/.local/share/themes/sin-bordes/openbox-3"
mkdir -p "$HOME/Pictures/Wallpapers"

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

if [ -f "$SCRIPT_DIR/dotfiles-labwc.tar.gz" ]; then
    tar -xzvf "$SCRIPT_DIR/dotfiles-labwc.tar.gz" -C "$HOME/"
    echo "===> Archivos extraídos correctamente en $HOME."
else
    echo "[!] No se encontró dotfiles-labwc.tar.gz en $SCRIPT_DIR."
    exit 1
fi

for cfg in "$HOME/.config/labwc/rc.xml" "$HOME/.config/labwc/autostart" "$HOME/.config/foot/foot.ini"; do
    if [ -f "$cfg" ]; then
        sed -i "s|/home/eniplax|$HOME|g" "$cfg"
    fi
done

if [ ! -f "$HOME/.cache/wal/colors-foot.ini" ]; then
    cat <<'EOF' > "$HOME/.cache/wal/colors-foot.ini"
[colors-dark]
foreground=e0d2bb
background=0b0d0d
regular0=0b0d0d
regular1=736A4C
regular2=956E32
regular3=7F806E
regular4=7F806E
regular5=956E32
regular6=736A4C
regular7=e0d2bb
bright0=555555
bright1=736A4C
bright2=956E32
bright3=7F806E
bright4=7F806E
bright5=956E32
bright6=736A4C
bright7=e0d2bb
EOF
fi

if [ ! -f "$HOME/.cache/wal/labwc-themerc" ] && [ -f "$HOME/.config/labwc/themerc" ]; then
    cp "$HOME/.config/labwc/themerc" "$HOME/.cache/wal/labwc-themerc"
fi

ln -sf "$HOME/.cache/wal/labwc-themerc" "$HOME/.local/share/themes/sin-bordes/openbox-3/themerc"

for script in \
    "$HOME/.config/labwc/wallpaper-selector.sh" \
    "$HOME/.config/labwc/autostart" \
    "$HOME/.config/labwc/power-menu.sh" \
    "$HOME/.config/labwc/scripts/powermenu.sh" \
    "$HOME/.config/labwc/screenshot-menu.sh"; do
    [ -f "$script" ] && chmod +x "$script"
done

echo "===> Configurando permisos de apagado/reinicio para el menú de energía..."
if [ -f /etc/NIXOS ] || grep -q "ID=nixos" /etc/os-release 2>/dev/null; then
    echo "===> NixOS detectado: en NixOS /etc/sudoers.d es declarativo."
    echo "     El menú de energía usará systemctl/loginctl automáticamente."
else
    SUDO_CMDS=""
    for cmd in poweroff reboot; do
        for p in "$(command -v "$cmd" 2>/dev/null)" "/sbin/$cmd" "/usr/sbin/$cmd" "/bin/$cmd" "/usr/bin/$cmd"; do
            if [ -n "$p" ] && [ -x "$p" ]; then
                case ",$SUDO_CMDS," in
                    *",$p,"*) ;;
                    *) SUDO_CMDS="${SUDO_CMDS:+$SUDO_CMDS, }$p" ;;
                esac
            fi
        done
    done

    if command -v sudo >/dev/null 2>&1 && [ -n "$SUDO_CMDS" ]; then
        SUDOERS_TMP=$(mktemp)
        echo "ALL ALL=(ALL) NOPASSWD: $SUDO_CMDS" > "$SUDOERS_TMP"
        if ! command -v visudo >/dev/null 2>&1 || visudo -cf "$SUDOERS_TMP" >/dev/null 2>&1; then
            sudo mkdir -p /etc/sudoers.d
            sudo cp "$SUDOERS_TMP" /etc/sudoers.d/labwc-power
            sudo chmod 0440 /etc/sudoers.d/labwc-power
            echo "===> Permisos sudo configurados en /etc/sudoers.d/labwc-power para todos los usuarios."
        else
            echo "[!] No se pudo validar la regla sudoers; omitiendo /etc/sudoers.d/labwc-power."
        fi
        rm -f "$SUDOERS_TMP"
    fi

    if command -v doas >/dev/null 2>&1; then
        POWEROFF_BIN=$(command -v poweroff 2>/dev/null || echo "/sbin/poweroff")
        REBOOT_BIN=$(command -v reboot 2>/dev/null || echo "/sbin/reboot")
        for rule in \
            "permit nopass :wheel cmd $POWEROFF_BIN" \
            "permit nopass :wheel cmd $REBOOT_BIN" \
            "permit nopass $USER cmd $POWEROFF_BIN" \
            "permit nopass $USER cmd $REBOOT_BIN"; do
            if ! grep -qxF "$rule" /etc/doas.conf 2>/dev/null; then
                echo "$rule" | doas tee -a /etc/doas.conf >/dev/null
            fi
        done
        echo "===> Permisos doas configurados en /etc/doas.conf."
    fi
fi

echo "===> ¡Instalación completa! Ejecuta 'labwc --reconfigure' (si estás dentro de Labwc)."
