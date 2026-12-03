#!/bin/sh
# Instala dotfiles Poemwc (Labwc + Waybar + Infinite Desktop) con backup reversible.
# Uso: sh install.sh [--full|--no-deps|--no-system|--enable-network|--with-infinite|--without-infinite|--restore ID|--restore-net ID]
set -eu
umask 077

root=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
[ "$(id -u)" -ne 0 ] || { echo 'No ejecutes como root.' >&2; exit 1; }

state="$HOME/.local/state/poemwc/backups"
netstate="$HOME/.local/state/poemwc/network"
log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }

# Privilegios: doas (Alpine) o sudo
priv() {
    command -v doas >/dev/null 2>&1 && { doas "$@"; return; }
    command -v sudo >/dev/null 2>&1 && { sudo "$@"; return; }
    warn "Falta doas/sudo para: $*"; return 1
}

# ---------- Modos ----------
mode=full
infinite=yes
want_deps=yes
want_system=yes
force_net=no

case "${1:-}" in
    --restore)
        [ "$#" -eq 2 ] || die "Uso: sh install.sh --restore ID"
        case "$2" in ''|*[!a-zA-Z0-9.-]*|.*) die 'ID inválido';; esac
        backup="$state/$2"
        [ -f "$backup/manifest" ] || die "Backup no encontrado: $2"
        while IFS= read -r rel; do
            case "$rel" in .config/*|.local/bin/*|.local/share/themes/*|.cache/wal/*) ;; *) die "Ruta no permitida: $rel";; esac
            case "/$rel/" in */../*) die "Travesía de directorio: $rel";; esac
            if [ -f "$backup/files/$rel" ] || [ -L "$backup/files/$rel" ]; then
                mkdir -p "$HOME/${rel%/*}"
                rm -f "$HOME/$rel"
                cp -pP "$backup/files/$rel" "$HOME/$rel"
            else
                rm -f "$HOME/$rel"
            fi
        done < "$backup/manifest"
        log 'Restaurado. Cierra sesión y vuelve a entrar.'
        exit 0;;
    --restore-net)
        [ "$#" -eq 2 ] || die "Uso: sh install.sh --restore-net ID"
        case "$2" in ''|*[!a-zA-Z0-9.-]*|.*) die 'ID inválido';; esac
        nb="$netstate/$2"
        [ -d "$nb" ] || die "Backup de red no encontrado: $2"
        if [ -d "$nb/system-connections" ]; then
            priv mkdir -p /etc/NetworkManager/system-connections
            priv cp -a "$nb/system-connections/." /etc/NetworkManager/system-connections/
            priv chown -R root:root /etc/NetworkManager/system-connections 2>/dev/null || :
            priv chmod 600 /etc/NetworkManager/system-connections/* 2>/dev/null || :
        fi
        [ ! -f "$nb/wpa_supplicant.conf" ] || { priv mkdir -p /etc/wpa_supplicant; priv cp -a "$nb/wpa_supplicant.conf" /etc/wpa_supplicant/wpa_supplicant.conf; }
        log 'Red restaurada. Usa Super+N (nmtui) si hace falta.'
        exit 0;;
esac

for arg in "$@"; do
    case "$arg" in
        --with-infinite) infinite=yes; mode=dotfiles;;
        --without-infinite) infinite=no; mode=dotfiles;;
        --full) mode=full;;
        --no-deps) want_deps=no;;
        --no-system) want_system=no;;
        --enable-network) force_net=yes;;
        *) die "Opción desconocida: $arg\nUso: sh install.sh [--full] [--no-deps] [--no-system] [--enable-network] [--with-infinite|--without-infinite]\n       sh install.sh --restore ID | --restore-net ID";;
    esac
done

[ "$mode" = full ] || { want_deps=no; want_system=no; }

# ---------- Detectar distro ----------
detect_distro() {
    id=''; like=''
    [ -r /etc/os-release ] && { . /etc/os-release; id="${ID:-}"; like="${ID_LIKE:-}"; }
    case " $id $like " in
        *" alpine "*) distro=alpine;;
        *" arch "*|*" archlinux "*) distro=arch;;
        *" void "*) distro=void;;
        *" nixos "*) distro=nixos;;
        *) distro=unknown;;
    esac
}

pm_add_many() {
    pm_add "$@" && return 0
    warn 'Fallo en bloque; instalando uno a uno...'
    for p in "$@"; do pm_add "$p" || warn "No se pudo instalar: $p"; done
}

build_cava() {
    pm_add_many cmake fftw-dev alsa-lib-dev pulseaudio-dev pipewire-dev iniparser-dev ncurses-dev autoconf automake libtool || return 1
    ctmp=$(mktemp -d)
    ( git clone --depth 1 https://github.com/karlstav/cava.git "$ctmp/cava" &&
      cd "$ctmp/cava" && ./autogen.sh && ./configure && make -j"$(nproc)" && priv make install ) || { rm -rf "$ctmp"; return 1; }
    rm -rf "$ctmp"
}

# ---------- Backup de red ----------
backup_network() {
    net_id=$(date +%Y%m%d-%H%M%S)
    nb="$netstate/$net_id"
    mkdir -p "$nb"; chmod 700 "$netstate" "$nb"
    saved=
    if [ -d /etc/NetworkManager/system-connections ]; then
        mkdir -p "$nb/system-connections"
        if priv cp -a /etc/NetworkManager/system-connections/. "$nb/system-connections/" 2>/dev/null; then
            priv chown -R "$(id -u):$(id -g)" "$nb/system-connections" 2>/dev/null || :
            saved="$saved NetworkManager"
        fi
    fi
    if priv cp -a /etc/wpa_supplicant/wpa_supplicant.conf "$nb/wpa_supplicant.conf" 2>/dev/null; then
        priv chown "$(id -u):$(id -g)" "$nb/wpa_supplicant.conf" 2>/dev/null || :
        saved="$saved wpa_supplicant"
    fi
    for f in /etc/network/interfaces /etc/resolv.conf; do
        [ ! -r "$f" ] || cp -p "$f" "$nb/$(basename "$f")" 2>/dev/null || :
    done
    { ip -br addr; ip route; } > "$nb/estado-red.txt" 2>/dev/null || :
    log "Red respaldada (${saved:- solo estado}): ID $net_id"
}

has_connection() { ip route 2>/dev/null | grep -q '^default'; }

# ---------- Instalar dependencias ----------
install_deps() {
    case "$distro" in
    alpine)
        pm_add() { priv apk add "$@"; }
        priv apk update || warn 'apk update falló'
        pm_add_many labwc waybar foot fuzzel swaybg imagemagick fzf chafa psmisc fontconfig libnotify python3 py3-pip \
            pipewire wireplumber pipewire-pulse pipewire-alsa alsa-utils grim slurp \
            xdg-desktop-portal xdg-desktop-portal-wlr dbus dbus-x11 htop fastfetch \
            font-jetbrains-mono font-eb-garamond git curl cargo rust build-base
        command -v cava >/dev/null || pm_add cava 2>/dev/null || build_cava || warn 'No se pudo instalar cava'
        ;;
    arch)
        pm_add() { priv pacman -S --needed --noconfirm "$@"; }
        pm_add_many labwc waybar foot fuzzel swaybg fzf chafa imagemagick psmisc fontconfig libnotify python python-pip \
            pipewire wireplumber pipewire-pulse pipewire-alsa alsa-utils grim slurp \
            xdg-desktop-portal xdg-desktop-portal-wlr dbus htop cava fastfetch \
            ttf-jetbrains-mono git curl rust base-devel
        ;;
    void)
        pm_add() { priv xbps-install -y "$@"; }
        priv xbps-install -Sy xbps >/dev/null 2>&1 || :
        priv xbps-install -Sy >/dev/null 2>&1 || warn 'No se pudo sincronizar xbps'
        pm_add_many labwc Waybar foot fuzzel swaybg ImageMagick fzf chafa psmisc fontconfig libnotify python3 python3-pip \
            pipewire wireplumber alsa-pipewire alsa-utils grim slurp \
            xdg-desktop-portal xdg-desktop-portal-wlr dbus dbus-x11 htop cava pfetch fastfetch \
            nerd-fonts-ttf font-eb-garamond git curl rust cargo base-devel
        ;;
    esac

    # Comunes a todas (sin AUR ni compilar)
    command -v wal >/dev/null 2>&1 || [ -x "$HOME/.local/bin/wal" ] || {
        python3 -m pip install --user --break-system-packages pywal 2>/dev/null ||
            python3 -m pip install --user pywal || warn 'No se pudo instalar pywal'
    }

    command -v pfetch >/dev/null 2>&1 || {
        ptmp=$(mktemp)
        curl -fL --retry 2 "https://raw.githubusercontent.com/dylanaraps/pfetch/master/pfetch" -o "$ptmp" &&
            priv install -m 755 "$ptmp" /usr/local/bin/pfetch || warn 'No se pudo instalar pfetch'
        rm -f "$ptmp"
    }

    command -v fc-list >/dev/null 2>&1 && ! fc-list : family | grep -qi 'Xanh Mono' && {
        mkdir -p "$HOME/.local/share/fonts"
        for v in Regular Italic; do
            curl -fL --retry 2 "https://github.com/google/fonts/raw/main/ofl/xanhmono/XanhMono-$v.ttf" \
                -o "$HOME/.local/share/fonts/XanhMono-$v.ttf" || warn "No se pudo descargar Xanh Mono $v"
        done
        fc-cache -f >/dev/null 2>&1 || :
    }
}

# ---------- Audio y permisos ----------
setup_audio() {
    me=$(id -un)
    for g in audio video input; do
        getent group "$g" >/dev/null 2>&1 || continue
        id -nG "$me" | tr ' ' '\n' | grep -qx "$g" && continue
        case "$distro" in
            alpine) priv addgroup "$me" "$g" || warn "No se pudo añadir a $g";;
            *) priv usermod -aG "$g" "$me" || warn "No se pudo añadir a $g";;
        esac
    done
    case "$distro" in
    alpine)
        priv rc-update add dbus default >/dev/null 2>&1 || :
        pgrep -x dbus-daemon >/dev/null 2>&1 || priv rc-service dbus start || :;;
    arch)
        priv systemctl enable dbus >/dev/null 2>&1 || :;;
    void)
        priv mkdir -p /etc/alsa/conf.d
        priv ln -sf /usr/share/alsa/alsa.conf.d/50-pipewire.conf /etc/alsa/conf.d/ || :
        priv ln -sf /usr/share/alsa/alsa.conf.d/99-pipewire-default.conf /etc/alsa/conf.d/ || :
        [ -e /var/service/dbus ] || priv ln -sf /etc/sv/dbus /var/service/ || :;;
    esac
    log 'Audio listo (PipeWire arranca desde la sesión de Labwc).'
}

# ---------- Red (último, no corta conexión) ----------
setup_network() {
    nm_running=no
    pgrep -x NetworkManager >/dev/null 2>&1 && nm_running=yes
    case "$distro" in
        alpine) nm_enable='priv rc-update add networkmanager default'; nm_start='priv rc-service networkmanager start';;
        arch) nm_enable='priv systemctl enable NetworkManager'; nm_start='priv systemctl start NetworkManager';;
        void) nm_enable='priv ln -sf /etc/sv/NetworkManager /var/service/'; nm_start=':';;
    esac
    command -v nmtui >/dev/null 2>&1 || warn 'nmtui no instalado: Super+N no funcionará hasta instalar NetworkManager.'
    if [ "$nm_running" = yes ]; then
        case "$distro" in void) :;; *) $nm_enable >/dev/null 2>&1 || :;; esac
        log 'NetworkManager ya activo: no se reinicia.'
    elif ! has_connection || [ "$force_net" = yes ]; then
        $nm_enable || warn 'No se pudo habilitar NetworkManager'
        $nm_start || warn 'No se pudo iniciar NetworkManager'
        log 'NetworkManager activado. Si falla: Super+N (nmtui).'
    else
        warn 'Conexión con otro gestor: NO se activa NetworkManager para no cortarla.'
        warn "Para cambiar: ${nm_enable#priv } && ${nm_start#priv }  (o repite con --enable-network)."
    fi
    log "Red anterior guardada: sh install.sh --restore-net $net_id"
}

# =====================================================================
# EJECUCIÓN PRINCIPAL
# =====================================================================

net_id=none
if [ "$mode" = full ]; then
    detect_distro
    log "Distro: $distro"
    case "$distro" in
        alpine|arch|void) ;;
        nixos) warn 'NixOS: usa la sección del README en configuration.nix.'; want_deps=no; want_system=no;;
        *) warn 'Distro no soportada para deps/servicios: solo dotfiles.'; want_deps=no; want_system=no;;
    esac
    if [ "$want_deps" = yes ] || [ "$want_system" = yes ]; then backup_network; fi
    if [ "$want_deps" = yes ]; then log 'Instalando dependencias...'; install_deps; fi
    if [ "$infinite" = yes ] && ! command -v "${CARGO:-cargo}" >/dev/null 2>&1; then
        warn 'Falta Cargo: instalando sin infinite.'; infinite=no
    fi
fi

# Stage temporal
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
trap 'exit 1' HUP INT TERM

cp -R "$root/.config" "$root/.local" "$stage/"

# Infinite Desktop
if [ "$infinite" = yes ]; then
    command -v "${CARGO:-cargo}" >/dev/null || die 'Falta Cargo.'
    (cd "$root/labwc-infinite" && "${CARGO:-cargo}" build --release --locked)
    cp "${CARGO_TARGET_DIR:-$root/labwc-infinite/target}/release/labwc-infinite" "$stage/.local/bin/labwc-infinite"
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
    [ ! -e "$HOME/.config/labwc-infinite/config" ] && \
        "$stage/.local/bin/labwc-infinite" print-config > "$stage/.config/labwc-infinite/config"
else
    sed '/^# BEGIN labwc-infinite$/,/^# END labwc-infinite$/d' "$stage/.config/labwc/autostart" > "$stage/autostart"
    mv "$stage/autostart" "$stage/.config/labwc/autostart"
    chmod 755 "$stage/.config/labwc/autostart"
fi

# Validar XML
command -v xmllint >/dev/null && xmllint --noout "$stage/.config/labwc/rc.xml" "$stage/.config/labwc/menu.xml"

# Temas y cachés
mkdir -p "$stage/.cache/wal" "$stage/.local/share/themes/sin-bordes/openbox-3"

# colors-foot.ini solo si no existe
[ ! -s "$HOME/.cache/wal/colors-foot.ini" ] && printf '[colors]\nbackground=141417\nforeground=e6e6eb\n' > "$stage/.cache/wal/colors-foot.ini"

# labwc-themerc: fusionar con colores de pywal si existe, si no usar themerc base
if [ -s "$HOME/.cache/wal/labwc-themerc" ]; then
    awk '/^border.width:|^window\.(active|inactive)\.border\.color:|^window.border.width:/ {next} {print}' \
        "$HOME/.cache/wal/labwc-themerc" > "$stage/.cache/wal/labwc-themerc"
    color=$(awk -F= '/^border=[0-9a-fA-F]+$/ && length($2)==8 { print "#" substr($2,1,6); exit }' "$HOME/.cache/wal/colors-fuzzel.ini" 2>/dev/null || :)
    [ -n "$color" ] || color='#515151'
    printf '\nborder.width: 2\nwindow.active.border.color: %s\nwindow.inactive.border.color: %s\n' "$color" "$color" >> "$stage/.cache/wal/labwc-themerc"
else
    cp "$stage/.config/labwc/themerc" "$stage/.cache/wal/labwc-themerc"
fi

# Enlace relativo al tema
ln -sf ../../../../../.cache/wal/labwc-themerc "$stage/.local/share/themes/sin-bordes/openbox-3/themerc"

# Fuzzel: preservar colores de pywal
f="$stage/.config/fuzzel/fuzzel.ini"
if [ -s "$HOME/.cache/wal/colors-fuzzel.ini" ] && grep -q '^\[colors\]' "$HOME/.cache/wal/colors-fuzzel.ini"; then
    awk '/^\[colors\]/{exit} {print}' "$f" > "$stage/fuzzel"
    sed -n '/^\[colors\]/,$p' "$HOME/.cache/wal/colors-fuzzel.ini" >> "$stage/fuzzel"
    mv "$stage/fuzzel" "$f"
fi

# Backup reversible
mkdir -p "$state"
backup=$(mktemp -d "$state/$(date +%Y%m%d-%H%M%S).XXXXXX")
(cd "$stage" && find .config .local .cache \( -type f -o -type l \) -print | LC_ALL=C sort) > "$backup/manifest"

while IFS= read -r rel; do
    target="$HOME/$rel"
    if [ -f "$target" ] || [ -L "$target" ]; then
        mkdir -p "$backup/files/${rel%/*}"
        cp -pP "$target" "$backup/files/$rel"
    elif [ -e "$target" ]; then
        die "No puedo reemplazar $target: no es archivo ni enlace."
    fi
done < "$backup/manifest"

log "Backup ID: ${backup##*/}"

# Instalar archivos (atomic mv)
while IFS= read -r rel; do
    target="$HOME/$rel"
    mkdir -p "${target%/*}"
    tmp=$(mktemp -d "${target%/*}/.poemwc.XXXXXX")
    cp -pP "$stage/$rel" "$tmp/new"
    mv -f "$tmp/new" "$target"
    rmdir "$tmp"
done < "$backup/manifest"

# Aplicar tema y recargar waybar
"$HOME/.local/bin/fuente-aplicar" --no-reload
"$HOME/.local/bin/wal-waybar" --no-reload

mkdir -p "$HOME/Pictures/Wallpapers"
command -v fc-cache >/dev/null 2>&1 && fc-cache -f >/dev/null 2>&1 || :

# Sistema al final
if [ "$want_system" = yes ]; then
    setup_audio
    setup_network
fi

log '¡Listo! Cierra sesión y vuelve a entrar.'