#!/bin/sh
# Instala dotfiles Poemwc (Labwc + Waybar + Infinite Desktop) con backup reversible.
# Uso: sh install.sh [--full|--no-deps|--no-system|--enable-network|--with-infinite|--without-infinite|--restore ID|--restore-net ID]
set -eu
umask 077

root=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
[ "$(id -u)" -ne 0 ] || { echo 'No ejecutes como root.' >&2; exit 1; }

state="$HOME/.local/state/poemwc/backups"
netstate="$HOME/.local/state/poemwc/network"
distro=unknown
dotbackup=
net_id=none

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }

priv() {
    command -v doas >/dev/null 2>&1 && { doas "$@"; return; }
    command -v sudo >/dev/null 2>&1 && { sudo "$@"; return; }
    warn "Falta doas/sudo para: $*"; return 1
}

have_priv() {
    command -v doas >/dev/null 2>&1 || command -v sudo >/dev/null 2>&1
}

have_wal() {
    command -v wal >/dev/null 2>&1 || [ -x "$HOME/.local/bin/wal" ]
}

wal_run() {
    if command -v wal >/dev/null 2>&1; then
        wal "$@"
    elif [ -x "$HOME/.local/bin/wal" ]; then
        "$HOME/.local/bin/wal" "$@"
    else
        return 127
    fi
}

have_cmd() {
    command -v "$1" >/dev/null 2>&1 && return 0
    [ "$1" = wal ] && [ -x "$HOME/.local/bin/wal" ]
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

# ---------- Alpine: repositorio community ----------
ensure_alpine_community() {
    [ "$distro" = alpine ] || return 0
    [ -r /etc/apk/repositories ] || return 0
    grep -qE '^[[:space:]]*[^#].*/community([[:space:]]|$)' /etc/apk/repositories 2>/dev/null && return 0
    line=$(grep -E '^[[:space:]]*[^#].*/main([[:space:]]|$)' /etc/apk/repositories 2>/dev/null | sed -n '1p')
    [ -n "$line" ] || { warn 'No se pudo detectar el repo main de Alpine.'; return 0; }
    repo=$(printf '%s\n' "$line" | sed 's#/main[[:space:]]*$#/community#')
    log "Habilitando repositorio community: $repo"
    priv sh -c 'printf "%s\n" "$1" >> /etc/apk/repositories' sh "$repo" || warn 'No se pudo habilitar community'
}

# ---------- Herramientas base (git, curl, compilador) ----------
install_core_tools() {
    need=
    command -v git >/dev/null 2>&1 || need="$need git"
    command -v curl >/dev/null 2>&1 || need="$need curl"
    case "$distro" in
        arch|void|alpine)
            command -v cc >/dev/null 2>&1 || need="$need cc"
            command -v make >/dev/null 2>&1 || need="$need make"
            ;;
    esac
    [ -n "$need" ] || return 0
    if [ "$want_deps" = no ]; then
        warn "Faltan herramientas base:$need (modo sin dependencias; no se instalan)."
        return 0
    fi
    log "Instalando herramientas base:$need"
    case "$distro" in
        arch)
            priv pacman -Sy --needed --noconfirm git curl ca-certificates base-devel || warn 'No se pudieron instalar las herramientas base'
            ;;
        void)
            priv xbps-install -Sy git curl ca-certificates base-devel || warn 'No se pudieron instalar las herramientas base'
            ;;
        alpine)
            ensure_alpine_community
            priv apk update || warn 'apk update falló'
            priv apk add git curl ca-certificates build-base || warn 'No se pudieron instalar las herramientas base'
            ;;
    esac
}

# ---------- AUR ----------
install_aur_packages() {
    [ "$distro" = arch ] || return 0
    aur=
    if command -v yay >/dev/null 2>&1; then
        aur=yay
    elif command -v paru >/dev/null 2>&1; then
        aur=paru
    else
        log 'Instalando yay-bin desde AUR...'
        rm -rf /tmp/yay-bin 2>/dev/null || :
        if git clone --depth 1 https://aur.archlinux.org/yay-bin.git /tmp/yay-bin >/dev/null 2>&1; then
            if ( cd /tmp/yay-bin && makepkg -si --noconfirm ); then
                aur=yay
            else
                warn 'No se pudo compilar/instalar yay-bin'
            fi
        else
            warn 'No se pudo clonar yay-bin'
        fi
        rm -rf /tmp/yay-bin 2>/dev/null || :
    fi
    [ -n "$aur" ] || { warn 'Sin helper AUR: se omite python-pywal (se intentará con pip) y eb-garamond (se descargará la fuente).'; return 0; }
    for p in python-pywal eb-garamond; do
        "$aur" -S --needed --noconfirm "$p" || warn "No se pudo instalar desde AUR: $p"
    done
}

# ---------- pywal / pfetch / fuentes ----------
install_pywal_fallback() {
    have_wal && return 0
    [ "$want_deps" = yes ] || return 0
    command -v python3 >/dev/null 2>&1 || { warn 'python3 no disponible para instalar pywal'; return 0; }
    log 'Instalando pywal con pip...'
    python3 -m pip install --user --break-system-packages pywal >/dev/null 2>&1 ||
        python3 -m pip install --user pywal >/dev/null 2>&1 ||
        warn 'No se pudo instalar pywal con pip'
}

install_pfetch_fallback() {
    command -v pfetch >/dev/null 2>&1 && return 0
    [ "$want_deps" = yes ] || return 0
    command -v curl >/dev/null 2>&1 || return 0
    tmp=$(mktemp)
    if curl -fL --retry 2 "https://raw.githubusercontent.com/dylanaraps/pfetch/master/pfetch" -o "$tmp" &&
        priv install -m 755 "$tmp" /usr/local/bin/pfetch; then
        :
    else
        warn 'No se pudo instalar pfetch'
    fi
    rm -f "$tmp"
}

install_fonts() {
    [ "$want_deps" = yes ] || return 0
    command -v fc-list >/dev/null 2>&1 || return 0
    fc-cache -f >/dev/null 2>&1 || :
    dir="$HOME/.local/share/fonts"
    mkdir -p "$dir"
    changed=no
    have_font() { fc-list : family 2>/dev/null | grep -qi "$1"; }
    dl() {
        url=$1; out=$2
        [ -s "$dir/$out" ] && return 0
        if curl -fL --retry 2 "$url" -o "$dir/$out"; then
            changed=yes
        else
            rm -f "$dir/$out"
            warn "No se pudo descargar la fuente: $out"
            return 1
        fi
    }
    have_font 'JetBrains Mono' || {
        dl 'https://github.com/JetBrains/JetBrainsMono/raw/master/fonts/ttf/JetBrainsMono-Regular.ttf' 'JetBrainsMono-Regular.ttf' || :
        dl 'https://github.com/JetBrains/JetBrainsMono/raw/master/fonts/ttf/JetBrainsMono-Bold.ttf' 'JetBrainsMono-Bold.ttf' || :
    }
    have_font 'EB Garamond' || {
        dl 'https://github.com/google/fonts/raw/main/ofl/ebgaramond/EBGaramond%5Bwght%5D.ttf' 'EBGaramond-Variable.ttf' || :
        dl 'https://github.com/google/fonts/raw/main/ofl/ebgaramond/EBGaramond-Italic%5Bwght%5D.ttf' 'EBGaramond-Italic-Variable.ttf' || :
    }
    have_font 'Xanh Mono' || {
        dl 'https://github.com/google/fonts/raw/main/ofl/xanhmono/XanhMono-Regular.ttf' 'XanhMono-Regular.ttf' || :
        dl 'https://github.com/google/fonts/raw/main/ofl/xanhmono/XanhMono-Italic.ttf' 'XanhMono-Italic.ttf' || :
    }
    [ "$changed" = no ] || fc-cache -f >/dev/null 2>&1 || :
}

# ---------- cava (Alpine) ----------
build_cava() {
    pm_add_many cmake fftw-dev alsa-lib-dev pulseaudio-dev pipewire-dev iniparser-dev ncurses-dev autoconf automake libtool pkgconf || return 1
    ctmp=$(mktemp -d)
    jobs=$(nproc 2>/dev/null || echo 2)
    ( git clone --depth 1 https://github.com/karlstav/cava.git "$ctmp/cava" &&
      cd "$ctmp/cava" && ./autogen.sh && ./configure && make -j"$jobs" && priv make install ) || { rm -rf "$ctmp"; return 1; }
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

pm_add_many() {
    pm_add "$@" && return 0
    warn 'Fallo en bloque; instalando uno a uno...'
    for p in "$@"; do
        pm_add "$p" || warn "No se pudo instalar: $p"
    done
    return 0
}

# ---------- Instalar dependencias ----------
install_deps() {
    case "$distro" in
    alpine)
        pm_add() { priv apk add "$@"; }
        ensure_alpine_community
        priv apk update || warn 'apk update falló'
        pm_add_many labwc waybar foot fuzzel swaybg fzf chafa imagemagick psmisc fontconfig libnotify python3 py3-pip \
            pipewire wireplumber pipewire-pulse pipewire-alsa alsa-utils grim slurp \
            xdg-desktop-portal xdg-desktop-portal-wlr dbus dbus-x11 htop fastfetch \
            font-jetbrains-mono font-eb-garamond git curl ca-certificates cargo rust build-base \
            networkmanager networkmanager-tui networkmanager-openrc dbus-openrc seatd seatd-openrc \
            util-linux procps-ng libxml2-utils iproute2
        command -v cava >/dev/null 2>&1 || pm_add cava 2>/dev/null || build_cava || warn 'No se pudo instalar cava'
        ;;
    arch)
        pm_add() { priv pacman -S --needed --noconfirm "$@"; }
        priv pacman -Sy --noconfirm || warn 'No se pudo sincronizar pacman'
        pm_add_many labwc waybar foot fuzzel swaybg fzf chafa imagemagick psmisc fontconfig libnotify python python-pip \
            pipewire pipewire-audio pipewire-pulse pipewire-alsa wireplumber alsa-utils grim slurp \
            xdg-desktop-portal xdg-desktop-portal-wlr dbus htop cava fastfetch \
            ttf-jetbrains-mono git curl ca-certificates rust base-devel networkmanager polkit \
            realtime-privileges util-linux procps-ng iproute2 ydotool pfetch-rs libxml2
        install_aur_packages
        ;;
    void)
        pm_add() { priv xbps-install -y "$@"; }
        priv xbps-install -Suy >/dev/null 2>&1 || warn 'No se pudo sincronizar/actualizar xbps'
        pm_add_many labwc Waybar foot fuzzel swaybg fzf chafa ImageMagick psmisc fontconfig libnotify python3 python3-pip \
            pipewire wireplumber alsa-pipewire alsa-utils grim slurp \
            xdg-desktop-portal xdg-desktop-portal-wlr dbus dbus-x11 htop cava pfetch fastfetch pywal \
            git curl ca-certificates rust cargo base-devel NetworkManager seatd util-linux procps-ng iproute2 libxml2
        ;;
    esac

    install_pywal_fallback
    install_pfetch_fallback
    install_fonts
}

# ---------- Audio, grupos y servicios base ----------
group_exists() { grep -q "^$1:" /etc/group 2>/dev/null; }
in_group() { id -nG "$1" 2>/dev/null | tr ' ' '\n' | grep -qx "$2"; }

setup_audio() {
    me=$(id -un)
    for g in audio video input seat realtime; do
        group_exists "$g" || continue
        in_group "$me" "$g" && continue
        case "$distro" in
            alpine) priv addgroup "$me" "$g" || warn "No se pudo añadir a $g";;
            arch|void) priv usermod -aG "$g" "$me" || warn "No se pudo añadir a $g";;
        esac
    done
    case "$distro" in
    alpine)
        priv rc-update add dbus default >/dev/null 2>&1 || :
        pgrep -x dbus-daemon >/dev/null 2>&1 || priv rc-service dbus start || :
        if [ -x /etc/init.d/seatd ]; then
            priv rc-update add seatd default >/dev/null 2>&1 || :
            pgrep -x seatd >/dev/null 2>&1 || priv rc-service seatd start || :
        elif [ -x /etc/init.d/elogind ]; then
            priv rc-update add elogind default >/dev/null 2>&1 || :
            pgrep -x elogind >/dev/null 2>&1 || priv rc-service elogind start || :
        else
            warn 'Instala seatd o elogind para que labwc acceda al asiento gráfico.'
        fi;;
    arch)
        priv systemctl enable dbus >/dev/null 2>&1 || :
        if command -v systemctl >/dev/null 2>&1; then
            for u in pipewire.socket pipewire-pulse.socket wireplumber.service; do
                systemctl --user enable "$u" >/dev/null 2>&1 || :
            done
            if systemctl --user show-environment >/dev/null 2>&1; then
                for u in pipewire.socket pipewire-pulse.socket wireplumber.service; do
                    systemctl --user start "$u" >/dev/null 2>&1 || :
                done
            fi
        fi;;
    void)
        priv mkdir -p /etc/alsa/conf.d || :
        priv ln -sf /usr/share/alsa/alsa.conf.d/50-pipewire.conf /etc/alsa/conf.d/ || :
        priv ln -sf /usr/share/alsa/alsa.conf.d/99-pipewire-default.conf /etc/alsa/conf.d/ || :
        if [ -x /etc/sv/dbus/run ]; then
            [ -e /var/service/dbus ] || priv ln -sf /etc/sv/dbus /var/service/ || :
        else
            warn 'dbus no instalado: no se enlaza en /var/service/.'
        fi
        if [ -x /etc/sv/seatd/run ]; then
            [ -e /var/service/seatd ] || priv ln -sf /etc/sv/seatd /var/service/ || :
        elif [ -x /etc/sv/elogind/run ]; then
            [ -e /var/service/elogind ] || priv ln -sf /etc/sv/elogind /var/service/ || :
        else
            warn 'Instala seatd o elogind para que labwc acceda al asiento gráfico.'
        fi;;
    esac
    case "$distro" in
        arch) log 'Audio listo (servicios de usuario PipeWire/WirePlumber habilitados).';;
        *) log 'Audio listo (PipeWire arranca desde la sesión de Labwc).';;
    esac
}

# ---------- Red (último, no corta conexión) ----------
setup_network() {
    nm_running=no
    pgrep -x NetworkManager >/dev/null 2>&1 && nm_running=yes
    command -v nmtui >/dev/null 2>&1 || warn 'nmtui no instalado: Super+N no funcionará hasta instalar NetworkManager.'
    case "$distro" in
    arch)
        if ! command -v NetworkManager >/dev/null 2>&1; then
            warn 'NetworkManager no instalado: se omite la configuración de red.'
        elif [ "$nm_running" = yes ]; then
            priv systemctl enable NetworkManager >/dev/null 2>&1 || :
            log 'NetworkManager ya activo: no se reinicia.'
        elif ! has_connection || [ "$force_net" = yes ]; then
            priv systemctl enable NetworkManager >/dev/null 2>&1 || warn 'No se pudo habilitar NetworkManager'
            priv systemctl start NetworkManager >/dev/null 2>&1 || warn 'No se pudo iniciar NetworkManager'
            log 'NetworkManager activado.'
        else
            warn 'Conexión con otro gestor: NO se activa NetworkManager para no cortarla.'
            warn 'Para cambiar: sudo systemctl enable --now NetworkManager  (o repite con --enable-network).'
        fi
        priv systemctl enable polkit >/dev/null 2>&1 || :
        priv systemctl start polkit >/dev/null 2>&1 || :
        ;;
    void)
        if [ ! -x /etc/sv/NetworkManager/run ]; then
            warn 'NetworkManager no instalado: se omite la configuración de red.'
        else
            conflict=no
            [ -e /var/service/dhcpcd ] && conflict=yes
            [ -e /var/service/wpa_supplicant ] && conflict=yes
            if [ "$nm_running" = yes ] || [ -e /var/service/NetworkManager ]; then
                [ -e /var/service/NetworkManager ] || priv ln -sf /etc/sv/NetworkManager /var/service/ || warn 'No se pudo enlazar NetworkManager'
                log 'NetworkManager ya activo: no se reinicia.'
            elif [ "$conflict" = yes ] && [ "$force_net" != yes ]; then
                warn 'dhcpcd/wpa_supplicant activos: NO se activa NetworkManager para no cortar la red.'
                warn 'Para cambiar: sudo rm -f /var/service/dhcpcd /var/service/wpa_supplicant'
                warn '              sudo ln -s /etc/sv/NetworkManager /var/service/'
                warn 'O repite con --enable-network.'
            elif ! has_connection || [ "$force_net" = yes ]; then
                if [ "$conflict" = yes ]; then
                    warn 'Desactivando dhcpcd/wpa_supplicant para usar NetworkManager (forzado).'
                    priv rm -f /var/service/dhcpcd /var/service/wpa_supplicant || :
                fi
                priv ln -sf /etc/sv/NetworkManager /var/service/ || warn 'No se pudo enlazar NetworkManager'
                log 'NetworkManager activado.'
            else
                warn 'Conexión con otro gestor: NO se activa NetworkManager para no cortarla.'
                warn 'Para cambiar: sudo ln -s /etc/sv/NetworkManager /var/service/  (o repite con --enable-network).'
            fi
        fi
        ;;
    alpine)
        if [ ! -x /etc/init.d/networkmanager ]; then
            warn 'NetworkManager no instalado: se omite la configuración de red.'
        elif [ "$nm_running" = yes ]; then
            priv rc-update add networkmanager default >/dev/null 2>&1 || :
            log 'NetworkManager ya activo: no se reinicia.'
        elif ! has_connection || [ "$force_net" = yes ]; then
            priv rc-update add networkmanager default >/dev/null 2>&1 || warn 'No se pudo habilitar NetworkManager'
            priv rc-service networkmanager start >/dev/null 2>&1 || warn 'No se pudo iniciar NetworkManager'
            log 'NetworkManager activado.'
        else
            priv rc-update add networkmanager default >/dev/null 2>&1 || :
            warn 'Conexión activa con otro gestor: NetworkManager queda habilitado pero NO se inicia.'
            warn 'Reinicia o usa --enable-network para activarlo ahora.'
        fi
        ;;
    esac
    log "Red anterior guardada: sh install.sh --restore-net $net_id"
}

# ---------- pywal inicial y colores ----------
find_wallpaper() {
    dir="$HOME/Pictures/Wallpapers"
    mkdir -p "$dir"
    for f in "$dir"/*.png "$dir"/*.jpg "$dir"/*.jpeg "$dir"/*.webp; do
        [ -f "$f" ] && { printf '%s\n' "$f"; return 0; }
    done
    return 1
}

make_default_wallpaper() {
    dir="$HOME/Pictures/Wallpapers"
    out="$dir/wallhaven-21j38m_1366x768.png"
    mkdir -p "$dir"
    [ -f "$out" ] && { printf '%s\n' "$out"; return 0; }
    if command -v magick >/dev/null 2>&1; then
        magick -size 1920x1080 gradient:'#141417-#3b3d3c' "$out" 2>/dev/null && { printf '%s\n' "$out"; return 0; }
    elif command -v convert >/dev/null 2>&1; then
        convert -size 1920x1080 gradient:'#141417-#3b3d3c' "$out" 2>/dev/null && { printf '%s\n' "$out"; return 0; }
    fi
    return 1
}

init_pywal() {
    mkdir -p "$HOME/.cache/wal"
    if [ ! -s "$HOME/.cache/wal/poem-wallpaper" ]; then
        wall=$(find_wallpaper || make_default_wallpaper || :)
        [ -n "$wall" ] && printf '%s\n' "$wall" > "$HOME/.cache/wal/poem-wallpaper"
    fi
    [ -s "$HOME/.cache/wal/colors-waybar.css" ] && return 0
    have_wal || { warn 'pywal no disponible: se usan los colores de respaldo.'; return 0; }
    wall=$(find_wallpaper || make_default_wallpaper || :)
    [ -n "$wall" ] || { warn 'Sin wallpaper para inicializar pywal.'; return 0; }
    log "Inicializando pywal con: $wall"
    if wal_run -n -q -t -i "$wall"; then
        [ -f "$HOME/.cache/wal/wal" ] || printf '%s\n' "$wall" > "$HOME/.cache/wal/wal"
    else
        warn 'pywal falló; se usarán los colores de respaldo.'
    fi
}

apply_pywal() {
    cache="$HOME/.cache/wal"
    mkdir -p "$cache" "$HOME/.local/share/themes/sin-bordes/openbox-3"
    if [ ! -s "$cache/colors-foot.ini" ]; then
        printf '[colors]\nbackground=141417\nforeground=e6e6eb\n' > "$cache/colors-foot.ini"
    fi
    if [ ! -s "$cache/labwc-themerc" ] && [ -f "$HOME/.config/labwc/themerc" ]; then
        cp "$HOME/.config/labwc/themerc" "$cache/labwc-themerc"
    fi
    f="$HOME/.config/fuzzel/fuzzel.ini"
    if [ -s "$cache/colors-fuzzel.ini" ] && grep -q '^\[colors\]' "$cache/colors-fuzzel.ini" && [ -f "$f" ]; then
        tmp=$(mktemp "$f.XXXXXX")
        awk '/^\[colors\]/{exit} {print}' "$f" > "$tmp"
        sed -n '/^\[colors\]/,$p' "$cache/colors-fuzzel.ini" >> "$tmp"
        mv -f "$tmp" "$f"
    fi
    if [ -s "$cache/labwc-themerc" ]; then
        tmp=$(mktemp "$cache/.labwc-themerc.XXXXXX")
        awk '/^border.width:|^window\.(active|inactive)\.border\.color:|^window.border.width:/ {next} {print}' \
            "$cache/labwc-themerc" > "$tmp"
        color=$(awk -F= '/^border=[0-9a-fA-F]+$/ && length($2)==8 { print "#" substr($2,1,6); exit }' "$cache/colors-fuzzel.ini" 2>/dev/null || :)
        [ -n "$color" ] || color='#515151'
        printf '\nborder.width: 2\nwindow.active.border.color: %s\nwindow.inactive.border.color: %s\n' "$color" "$color" >> "$tmp"
        mv -f "$tmp" "$cache/labwc-themerc"
    fi
    ln -sf ../../../../../.cache/wal/labwc-themerc "$HOME/.local/share/themes/sin-bordes/openbox-3/themerc"
    [ ! -x "$HOME/.local/bin/wal-waybar" ] || "$HOME/.local/bin/wal-waybar" --no-reload || :
    [ ! -x "$HOME/.local/bin/fuente-aplicar" ] || "$HOME/.local/bin/fuente-aplicar" --no-reload || :
}

# ---------- Resumen ----------
summary() {
    printf '\n'
    log 'Resumen de instalación'
    printf '  Distro: %s\n' "$distro"
    printf '  Dotfiles instalados en: %s\n' "$HOME"
    [ -z "$dotbackup" ] || printf '  Respaldo de configuración previa: %s\n' "$dotbackup"
    printf '  Backups reversibles: %s\n' "$state"
    printf '\n  Binarios clave:\n'
    for c in labwc waybar foot fuzzel swaybg nmtui pipewire pipewire-pulse wireplumber wpctl \
        fzf chafa grim slurp ydotool wal htop cava pfetch notify-send; do
        if have_cmd "$c"; then
            printf '   [x] %s\n' "$c"
        else
            printf '   [ ] %s\n' "$c"
        fi
    done
    if [ -x "$HOME/.local/bin/labwc-infinite" ]; then
        printf '   [x] labwc-infinite\n'
    else
        printf '   [ ] labwc-infinite\n'
    fi
    if [ "$want_system" = yes ]; then
        printf '\n  Servicios:\n'
        case "$distro" in
        arch)
            for s in NetworkManager polkit; do
                en=$(systemctl is-enabled "$s" 2>/dev/null || echo no)
                act=$(systemctl is-active "$s" 2>/dev/null || echo no)
                printf '   %-16s enabled=%s active=%s\n' "$s" "$en" "$act"
            done
            for u in pipewire.socket pipewire-pulse.socket wireplumber.service; do
                en=$(systemctl --user is-enabled "$u" 2>/dev/null || echo no)
                act=$(systemctl --user is-active "$u" 2>/dev/null || echo no)
                printf '   %-16s enabled=%s active=%s\n' "$u" "$en" "$act"
            done
            ;;
        void)
            for s in dbus NetworkManager seatd elogind; do
                [ -e "/var/service/$s" ] && printf '   %-16s activo (runit)\n' "$s"
            done
            ;;
        alpine)
            for s in dbus networkmanager seatd elogind; do
                rc-update show default 2>/dev/null | grep -q "^[[:space:]]*$s[[:space:]]" &&
                    printf '   %-16s habilitado (OpenRC)\n' "$s"
            done
            ;;
        esac
    fi
    printf '\n  Entra al entorno con: labwc\n'
    printf '  (desde una TTY: inicia sesión y ejecuta labwc)\n\n'
}

# =====================================================================
# EJECUCIÓN PRINCIPAL
# =====================================================================

if [ "$mode" = full ]; then
    detect_distro
    log "Distro: $distro"
    case "$distro" in
        alpine|arch|void) ;;
        nixos) warn 'NixOS: usa la sección del README en configuration.nix.'; want_deps=no; want_system=no;;
        *) warn 'Distro no soportada para deps/servicios: solo dotfiles.'; want_deps=no; want_system=no;;
    esac
    if { [ "$want_deps" = yes ] || [ "$want_system" = yes ]; } && ! have_priv; then
        die 'Se necesita sudo o doas para instalar paquetes/servicios. Usa --no-deps --no-system si solo quieres copiar dotfiles.'
    fi
    install_core_tools
    if [ "$want_deps" = yes ] || [ "$want_system" = yes ]; then backup_network; fi
    if [ "$want_deps" = yes ]; then log 'Instalando dependencias...'; install_deps; fi
fi

if [ "$infinite" = yes ] && ! command -v "${CARGO:-cargo}" >/dev/null 2>&1; then
    warn 'Falta Cargo: instalando sin Infinite Desktop.'
    infinite=no
fi

# Stage temporal
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
trap 'exit 1' HUP INT TERM

cp -R "$root/.config" "$root/.local" "$stage/"

# Infinite Desktop
if [ "$infinite" = yes ]; then
    cargo_bin="${CARGO:-cargo}"
    build_target="${CARGO_TARGET_DIR:-$HOME/.cache/poemwc/cargo-target}"
    mkdir -p "$build_target"
    if ( cd "$root/labwc-infinite" && CARGO_TARGET_DIR="$build_target" "$cargo_bin" build --release --locked ); then
        cp "$build_target/release/labwc-infinite" "$stage/.local/bin/labwc-infinite"
        bin="sh -c 'exec \"\$HOME/.local/bin/labwc-infinite\" \"\$@\"' poemwc"
        if "$stage/.local/bin/labwc-infinite" print-keybinds --bin "$bin" > "$stage/kb" &&
           "$stage/.local/bin/labwc-infinite" print-mouse --fragment --bin "$bin" > "$stage/ms"; then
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
            warn 'labwc-infinite no pudo generar atajos; se instala sin Infinite Desktop.'
            infinite=no
            rm -f "$stage/.local/bin/labwc-infinite" "$stage/kb" "$stage/ms"
        fi
    else
        warn 'No se pudo compilar labwc-infinite; se instala sin Infinite Desktop.'
        infinite=no
    fi
fi

if [ "$infinite" != yes ]; then
    sed '/^# BEGIN labwc-infinite$/,/^# END labwc-infinite$/d' "$stage/.config/labwc/autostart" > "$stage/autostart"
    mv "$stage/autostart" "$stage/.config/labwc/autostart"
    chmod 755 "$stage/.config/labwc/autostart"
fi

# Validar XML
if command -v xmllint >/dev/null 2>&1; then
    xmllint --noout "$stage/.config/labwc/rc.xml" "$stage/.config/labwc/menu.xml" || warn 'XML inválido en labwc'
fi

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

# Respaldo legible de la configuración previa gestionada
dotbackup="$HOME/.dotfiles-backup-$(date +%Y%m%d-%H%M%S)"
[ ! -e "$dotbackup" ] || dotbackup="$dotbackup-$$"
mkdir -p "$dotbackup"
for rel in .config/cava .config/fontconfig .config/foot .config/fuzzel .config/labwc .config/wal .config/waybar .config/xdg-desktop-portal .local/bin .cache/wal; do
    [ -e "$HOME/$rel" ] || continue
    mkdir -p "$dotbackup/$(dirname "$rel")"
    cp -a "$HOME/$rel" "$dotbackup/$rel" 2>/dev/null || cp -R "$HOME/$rel" "$dotbackup/$rel" 2>/dev/null || warn "No se pudo respaldar $rel"
done
log "Respaldo de configuración previa: $dotbackup"

# Instalar archivos (atomic mv)
while IFS= read -r rel; do
    target="$HOME/$rel"
    mkdir -p "${target%/*}"
    tmp=$(mktemp -d "${target%/*}/.poemwc.XXXXXX")
    cp -pP "$stage/$rel" "$tmp/new"
    mv -f "$tmp/new" "$target"
    rmdir "$tmp"
done < "$backup/manifest"

chmod +x "$HOME/.local/bin"/* 2>/dev/null || :

# Inicializar pywal y aplicar colores/fuentes
init_pywal
apply_pywal

mkdir -p "$HOME/Pictures/Wallpapers"
command -v fc-cache >/dev/null 2>&1 && fc-cache -f >/dev/null 2>&1 || :

# Sistema al final
if [ "$want_system" = yes ]; then
    setup_audio
    setup_network
fi

summary
log '¡Listo! Cierra sesión y vuelve a entrar.'
