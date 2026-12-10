#!/bin/sh
# Poemwc installer: Labwc + Waybar + Infinite Desktop.
# Uso / Usage:
#   sh install.sh [opciones]
#   curl -fsSL https://raw.githubusercontent.com/mauriiciio203/dotfiles-labwc/main/install.sh | sh
#   sh install.sh --restore ID | --restore-net ID
set -u
(set -o pipefail) 2>/dev/null && set -o pipefail
umask 022

# ---------- Idioma / Language ----------
lang=en
case "${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}" in
    es|es_*|*_ES|*_ES.*) lang=es ;;
esac
msg() {
    _es=$1
    if [ "$#" -ge 2 ]; then _en=$2; shift 2; else _en=$1; shift 1; fi
    if [ "$lang" = es ]; then _fmt=$_es; else _fmt=$_en; fi
    # shellcheck disable=SC2059
    printf "$_fmt" "$@"
}
log()  { printf '\033[1;34m==>\033[0m '; msg "$@"; printf '\n'; }
warn() { printf '\033[1;33m!!\033[0m ' >&2; msg "$@" >&2; printf '\n' >&2; }
die()  { printf '\033[1;31mxx\033[0m ' >&2; msg "$@" >&2; printf '\n' >&2; exit 1; }

usage() {
    if [ "$lang" = es ]; then
        cat <<'EOF'
Uso: sh install.sh [opciones]
     curl -fsSL .../install.sh | sh -s -- [opciones]
     sh install.sh --restore ID | --restore-net ID

Opciones:
  --full                 Instalación completa (por defecto)
  --no-deps              No instala paquetes ni fuentes
  --no-system            No toca grupos, servicios ni reglas udev
  --enable-network       Fuerza el arranque de NetworkManager
  --with-infinite        Solo dotfiles + labwc-infinite
  --without-infinite     Solo dotfiles, sin labwc-infinite
  --dry-run              Muestra el plan sin cambiar nada
  --check                Comprueba scripts, XML y Rust sin instalar
  --restore ID           Restaura los dotfiles de un backup
  --restore-net ID       Restaura la configuración de red de un backup
  -h, --help             Muestra esta ayuda

Variables: CARGO, CARGO_TARGET_DIR, DOTFILES_REPO, DOTFILES_DIR,
           DOTFILES_BRANCH, DOTFILES_TARBALL
EOF
    else
        cat <<'EOF'
Usage: sh install.sh [options]
       curl -fsSL .../install.sh | sh -s -- [options]
       sh install.sh --restore ID | --restore-net ID

Options:
  --full                 Full installation (default)
  --no-deps              Do not install packages or fonts
  --no-system            Do not touch groups, services or udev rules
  --enable-network       Force NetworkManager to start
  --with-infinite        Dotfiles + labwc-infinite only
  --without-infinite     Dotfiles only, without labwc-infinite
  --dry-run              Print the plan without changing anything
  --check                Check scripts, XML and Rust without installing
  --restore ID           Restore dotfiles from a backup
  --restore-net ID       Restore network configuration from a backup
  -h, --help             Show this help

Variables: CARGO, CARGO_TARGET_DIR, DOTFILES_REPO, DOTFILES_DIR,
           DOTFILES_BRANCH, DOTFILES_TARBALL
EOF
    fi
}

# ---------- Rutas XDG / XDG paths ----------
home=${HOME:-}
config_dir=${XDG_CONFIG_HOME:-$home/.config}
data_dir=${XDG_DATA_HOME:-$home/.local/share}
cache_dir=${XDG_CACHE_HOME:-$home/.cache}
state_base=${XDG_STATE_HOME:-$home/.local/state}
bin_dir=$home/.local/bin
state="$state_base/poemwc/backups"
netstate="$state_base/poemwc/network"

# ---------- Argumentos / arguments ----------
mode=full
infinite=yes
want_deps=yes
want_system=yes
force_net=no
dry=no
check=no
restore_id=
restore_net_id=

while [ "$#" -gt 0 ]; do
    case "$1" in
        --restore)
            [ "$#" -ge 2 ] || die 'Uso: sh install.sh --restore ID' 'Usage: sh install.sh --restore ID'
            restore_id=$2; shift ;;
        --restore-net)
            [ "$#" -ge 2 ] || die 'Uso: sh install.sh --restore-net ID' 'Usage: sh install.sh --restore-net ID'
            restore_net_id=$2; shift ;;
        --full) mode=full ;;
        --no-deps) want_deps=no ;;
        --no-system) want_system=no ;;
        --enable-network) force_net=yes ;;
        --with-infinite) infinite=yes; mode=dotfiles ;;
        --without-infinite) infinite=no; mode=dotfiles ;;
        --dry-run) dry=yes ;;
        --check) check=yes ;;
        -h|--help) usage; exit 0 ;;
        --) ;;
        *) die "Opción desconocida / unknown option: $1" "Opción desconocida / unknown option: $1" ;;
    esac
    shift
done

[ "$mode" = full ] || { want_deps=no; want_system=no; }

[ -n "$home" ] && [ -d "$home" ] || die 'HOME no está definido.' 'HOME is not set.'
[ -w "$home" ] || die 'No puedo escribir en HOME.' 'Cannot write to HOME.'

# ---------- Privilegios / Privileges ----------
priv() {
    if [ "${dry:-no}" = yes ]; then
        printf '  [dry] root: %s\n' "$*"
        return 0
    fi
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
        return $?
    fi
    if command -v sudo >/dev/null 2>&1; then
        sudo "$@"
        return $?
    fi
    if command -v doas >/dev/null 2>&1; then
        doas "$@"
        return $?
    fi
    if command -v pkexec >/dev/null 2>&1; then
        pkexec "$@"
        return $?
    fi
    if command -v su >/dev/null 2>&1; then
        _cmd=
        for _a in "$@"; do
            _esc=$(printf '%s' "$_a" | sed "s/'/'\\\\''/g")
            _cmd="$_cmd '$_esc'"
        done
        su -c "$_cmd" root
        return $?
    fi
    warn 'No hay sudo, doas, pkexec ni su para ejecutar como root.' \
         'No sudo, doas, pkexec or su available to run as root.'
    return 1
}

have_priv() {
    [ "$(id -u)" -eq 0 ] ||
        command -v sudo >/dev/null 2>&1 ||
        command -v doas >/dev/null 2>&1 ||
        command -v pkexec >/dev/null 2>&1 ||
        command -v su >/dev/null 2>&1
}

# ---------- Detección / Detection ----------
detect_distro() {
    _uname=$(uname -s 2>/dev/null || echo unknown)
    case "$_uname" in
        FreeBSD) distro=freebsd; return ;;
        OpenBSD) distro=openbsd; return ;;
        NetBSD)  distro=netbsd; return ;;
    esac
    _id=; _like=
    if [ -r /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        _id=${ID:-}; _like=${ID_LIKE:-}
    fi
    case " $_id $_like " in
        *" artix "*) distro=artix ;;
        *" chimera "*) distro=chimera ;;
        *" alpine "*) distro=alpine ;;
        *" arch "*|*" archlinux "*) distro=arch ;;
        *" void "*) distro=void ;;
        *" nixos "*) distro=nixos ;;
        *opensuse*|*" suse "*) distro=opensuse ;;
        *" gentoo "*) distro=gentoo ;;
        *" exherbo "*) distro=exherbo ;;
        *" fedora "*|*" rhel "*|*" centos "*|*" almalinux "*|*" rocky "*) distro=fedora ;;
        *" debian "*|*" ubuntu "*|*" linuxmint "*) distro=debian ;;
        *) distro=unknown ;;
    esac
}

detect_pm() {
    case "$distro" in
        arch|artix) pm=pacman ;;
        void) pm=xbps ;;
        alpine|chimera) pm=apk ;;
        debian) pm=apt ;;
        fedora) pm=dnf ;;
        opensuse) pm=zypper ;;
        gentoo) pm=emerge ;;
        exherbo) pm=cave ;;
        nixos) pm=nix ;;
        freebsd) pm=pkg ;;
        openbsd) pm=pkg_add ;;
        netbsd) pm=pkgin ;;
        *)
            for _c in pacman xbps-install apk apt-get dnf zypper emerge cave nix pkg pkg_add pkgin; do
                if command -v "$_c" >/dev/null 2>&1; then
                    case "$_c" in
                        pacman) pm=pacman ;; xbps-install) pm=xbps ;; apk) pm=apk ;;
                        apt-get) pm=apt ;; dnf) pm=dnf ;; zypper) pm=zypper ;;
                        emerge) pm=emerge ;; cave) pm=cave ;; nix) pm=nix ;;
                        pkg) pm=pkg ;; pkg_add) pm=pkg_add ;; pkgin) pm=pkgin ;;
                    esac
                    break
                fi
            done ;;
    esac
}

detect_init() {
    case "$(uname -s 2>/dev/null || echo unknown)" in
        FreeBSD|OpenBSD|NetBSD) init=bsd; return ;;
    esac
    if [ -d /run/systemd/system ] && command -v systemctl >/dev/null 2>&1; then
        init=systemd
    elif command -v rc-service >/dev/null 2>&1 && [ -d /etc/init.d ]; then
        init=openrc
    elif [ -d /etc/sv ] || [ -d /var/service ]; then
        init=runit
    elif command -v s6-rc >/dev/null 2>&1; then
        init=s6
    elif command -v dinitctl >/dev/null 2>&1; then
        init=dinit
    else
        init=unknown
    fi
}

detect_distro
detect_pm
detect_init

# ---------- Paquetes / Packages ----------
pkg_sync() {
    [ "${dry:-no}" = yes ] && return 0
    case "$pm" in
        pacman) priv pacman -Sy --noconfirm ;;
        xbps)   priv xbps-install -S >/dev/null 2>&1 ;;
        apk)    priv apk update ;;
        apt)    priv env DEBIAN_FRONTEND=noninteractive apt-get update ;;
        dnf)    priv dnf -y makecache ;;
        zypper) priv zypper --non-interactive refresh ;;
        emerge) priv emaint sync -a ;;
        cave)   priv cave sync ;;
        pkg)    priv pkg update ;;
        pkg_add) return 0 ;;
        pkgin)  priv pkgin update ;;
        *)      return 0 ;;
    esac
}

pkg_install() {
    [ "$#" -gt 0 ] || return 0
    if [ "${dry:-no}" = yes ]; then
        printf '  [dry] %s %s\n' "$pm" "$*"
        return 0
    fi
    case "$pm" in
        pacman)  priv pacman -S --needed --noconfirm "$@" ;;
        xbps)    priv xbps-install -y "$@" ;;
        apk)     priv apk add "$@" ;;
        apt)     priv env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$@" ;;
        dnf)     priv dnf install -y "$@" ;;
        zypper)  priv zypper --non-interactive install "$@" ;;
        emerge)  priv emerge --noreplace "$@" ;;
        cave)    priv cave resolve -x "$@" ;;
        nix)     return 1 ;;
        pkg)     priv pkg install -y "$@" ;;
        pkg_add) priv pkg_add -I "$@" ;;
        pkgin)   priv pkgin -y install "$@" ;;
        *)       return 1 ;;
    esac
}

pkg_installed() {
    [ "$#" -gt 0 ] || return 1
    case "$pm" in
        pacman)  pacman -Q "$1" >/dev/null 2>&1 ;;
        xbps)    xbps-query "$1" >/dev/null 2>&1 ;;
        apk)     apk info -e "$1" >/dev/null 2>&1 ;;
        apt)     dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed' ;;
        dnf|zypper) rpm -q "$1" >/dev/null 2>&1 ;;
        emerge)  portageq has_version / "$1" >/dev/null 2>&1 ;;
        pkg)     pkg info -e "$1" >/dev/null 2>&1 ;;
        pkg_add|pkgin) pkg_info -e "$1" >/dev/null 2>&1 ;;
        *)       return 1 ;;
    esac
}

pkg_available() {
    [ "$#" -gt 0 ] || return 1
    [ "${offline:-no}" = yes ] && return 0
    case "$pm" in
        pacman)  pacman -Si "$1" >/dev/null 2>&1 || pacman -Sg "$1" >/dev/null 2>&1 ;;
        xbps)    xbps-query -R "$1" >/dev/null 2>&1 ;;
        apk)     apk search -x -q "$1" >/dev/null 2>&1 ;;
        apt)     apt-cache show "$1" >/dev/null 2>&1 ;;
        dnf)     dnf -q info "$1" >/dev/null 2>&1 ;;
        zypper)  zypper --non-interactive info "$1" >/dev/null 2>&1 ;;
        emerge)  [ -n "$(portageq best_version / "$1" 2>/dev/null)" ] ;;
        pkg|pkg_add|pkgin|cave) return 0 ;;
        nix)     return 1 ;;
        *)       return 0 ;;
    esac
}

pkg_available_list() {
    [ "$#" -gt 0 ] || return 0
    if [ "${offline:-no}" = yes ]; then
        printf '%s\n' "$@"
        return 0
    fi
    case "$pm" in
        apk)
            _list=$(apk search -x -q "$@" 2>/dev/null || :)
            for _p in "$@"; do
                printf '%s\n' "$_list" | grep -Fqx "$_p" && printf '%s\n' "$_p"
            done ;;
        *)
            for _p in "$@"; do
                pkg_available "$_p" && printf '%s\n' "$_p"
            done ;;
    esac
}

pkg_install_many() {
    [ "$#" -gt 0 ] || return 0
    if [ "${dry:-no}" = yes ]; then
        pkg_install "$@"
        return 0
    fi
    _want=
    for _p in "$@"; do
        pkg_installed "$_p" || _want="$_want $_p"
    done
    [ -n "$_want" ] || return 0
    # shellcheck disable=SC2086
    if pkg_install $_want; then
        return 0
    fi
    warn 'Fallo el bloque de paquetes; comprobando disponibilidad...' \
         'Package batch failed; checking availability...'
    # shellcheck disable=SC2086
    _avail=$(pkg_available_list $_want)
    for _p in $_want; do
        if ! printf '%s\n' "$_avail" | grep -Fqx "$_p"; then
            warn "No disponible en repos / unavailable in repositories: $_p"
            continue
        fi
        pkg_install "$_p" || warn "No se pudo instalar / could not install: $_p"
    done
    return 0
}

enable_alpine_community() {
    [ "$pm" = apk ] || return 0
    [ "${dry:-no}" = no ] || return 0
    if grep -qE '/community([[:space:]]|$)' /etc/apk/repositories 2>/dev/null; then
        return 0
    fi
    _repo=
    _main=$(grep -E '^https?://[^ ]*/alpine/[^/]+/main$' /etc/apk/repositories 2>/dev/null | head -n1)
    if [ -n "$_main" ]; then
        _repo="${_main%/main}/community"
    else
        _ver=$(sed -n 's/^VERSION_ID="\{0,1\}\([0-9][0-9.]*\).*/\1/p' /etc/os-release 2>/dev/null | head -n1)
        [ -n "$_ver" ] && _repo="https://dl-cdn.alpinelinux.org/alpine/v$_ver/community"
    fi
    [ -n "$_repo" ] || {
        warn 'No pude detectar el repositorio community de Alpine.' \
             'Could not detect the Alpine community repository.'
        return 1
    }
    log "Habilitando Alpine community / enabling Alpine community: $_repo"
    if priv sh -c "printf '%s\n' '$_repo' >> /etc/apk/repositories"; then
        priv apk update || warn 'apk update falló tras añadir community.' 'apk update failed after enabling community.'
    else
        warn 'No se pudo escribir /etc/apk/repositories (faltan permisos).' \
             'Could not write /etc/apk/repositories (missing permissions).'
        warn 'Añade manualmente / add manually: echo '"$_repo"' | sudo tee -a /etc/apk/repositories' \
             'Then run: sudo apk update'
        return 1
    fi
}

# ---------- Autocarga vía curl / self-bootstrap ----------
root=$(CDPATH='' cd -- "$(dirname -- "$0")" 2>/dev/null && pwd || printf '.')
sane_root=yes
[ -d "$root/.config" ] && [ -d "$root/.local" ] || sane_root=no

bootstrap_remote() {
    [ "$sane_root" = no ] || return 0
    [ "${POEMWC_BOOTSTRAPPED:-no}" = no ] || die 'Repositorio incompleto tras la descarga.' 'Repository incomplete after download.'
    if [ "${dry:-no}" = yes ]; then
        printf '  [dry] descargaría el repositorio y ejecutaría install.sh\n'
        return 0
    fi
    _repo=${DOTFILES_REPO:-https://github.com/mauriiciio203/dotfiles-labwc.git}
    _branch=${DOTFILES_BRANCH:-main}
    _dest=${DOTFILES_DIR:-$data_dir/poemwc/src}

    # Si ya hay una copia utilizable, se usa (aunque no haya red).
    if [ -d "$_dest/.config" ] && [ -d "$_dest/.local" ]; then
        exec env POEMWC_BOOTSTRAPPED=yes sh "$_dest/install.sh" "$@"
    fi

    # Herramientas mínimas para descargar.
    _need=
    command -v tar >/dev/null 2>&1 || _need="$_need tar"
    if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
        _need="$_need curl"
    fi
    if [ -n "$_need" ]; then
        log "Instalando herramientas de descarga / installing download tools:$_need"
        pkg_sync >/dev/null 2>&1 || :
        # shellcheck disable=SC2086
        pkg_install_many $_need || :
    fi

    _tmp=$(mktemp -d "${TMPDIR:-/tmp}/poemwc.XXXXXX") || die 'No se pudo crear un temporal.' 'Could not create a temp dir.'
    trap 'rm -rf "$_tmp"' EXIT HUP INT TERM
    _base=${_repo%.git}
    _tar=${DOTFILES_TARBALL:-https://codeload.github.com/${_base#https://github.com/}/tar.gz/refs/heads/$_branch}
    _archive="$_tmp/repo.tar.gz"
    log "Descargando / downloading: $_tar"
    if command -v curl >/dev/null 2>&1; then
        curl -fL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 300 "$_tar" -o "$_archive" ||
            die 'No se pudo descargar el repositorio.' 'Could not download the repository.'
    elif command -v wget >/dev/null 2>&1; then
        wget -O "$_archive" "$_tar" ||
            die 'No se pudo descargar el repositorio.' 'Could not download the repository.'
    else
        die 'Necesitas curl o wget.' 'curl or wget is required.'
    fi
    mkdir -p "$_tmp/unpack"
    tar -xzf "$_archive" -C "$_tmp/unpack" ||
        die 'No se pudo extraer el repositorio.' 'Could not extract the repository.'
    _src=$(find "$_tmp/unpack" -mindepth 1 -maxdepth 1 -type d | head -n1)
    [ -n "$_src" ] && [ -d "$_src/.config" ] && [ -d "$_src/.local" ] ||
        die 'El archivo descargado no contiene las dotfiles.' 'Downloaded archive does not contain the dotfiles.'

    mkdir -p "$(dirname "$_dest")"
    if [ -e "$_dest" ]; then
        _bak="$_dest.bak.$(date +%Y%m%d-%H%M%S)"
        warn "Moviendo copia anterior / moving previous copy: $_bak"
        mv "$_dest" "$_bak" || die "No se pudo mover $_dest" "Could not move $_dest"
    fi
    mv "$_src" "$_dest" || die "No se pudo instalar en $_dest" "Could not install to $_dest"
    rm -rf "$_tmp"
    trap - EXIT HUP INT TERM
    exec env POEMWC_BOOTSTRAPPED=yes sh "$_dest/install.sh" "$@"
}

# Repetición de argumentos para el bootstrap.
bootstrap_remote "$@"

# ---------- Preflight ----------
preflight() {
    case ":$PATH:" in
        *":$bin_dir:"*) ;;
        *) PATH="$bin_dir:$PATH"; export PATH ;;
    esac
    [ -d "$root/.config" ] && [ -d "$root/.local" ] ||
        die "Repositorio incompleto: $root" "Incomplete repository: $root"

    _avail=$(df -Pk "$home" 2>/dev/null | awk 'NR==2 {print $4}')
    case "$_avail" in
        ''|*[!0-9]*) ;;
        *) [ "$_avail" -ge 262144 ] ||
               warn 'Quedan menos de 256 MB libres en HOME.' \
                    'Less than 256 MB free in HOME.' ;;
    esac

    if [ "${dry:-no}" = no ] && [ "${check:-no}" = no ] &&
       { [ "$want_deps" = yes ] || [ "$want_system" = yes ]; } && ! have_priv; then
        warn 'Sin sudo/doas/pkexec/su: se instalarán solo los archivos de usuario.' \
             'No sudo/doas/pkexec/su: only user files will be installed.'
        warn 'Usa --no-deps --no-system para evitar este aviso.' \
             'Use --no-deps --no-system to silence this warning.'
        want_deps=no
        want_system=no
    fi

    if [ "${check:-no}" = no ] && { [ "$want_deps" = yes ] || [ "$infinite" = yes ]; }; then
        if command -v curl >/dev/null 2>&1; then
            if ! curl -fsI --retry 2 --retry-delay 1 --connect-timeout 8 --max-time 15 \
                https://github.com >/dev/null 2>&1; then
                offline=yes
                warn 'Sin red: se omitirán descargas y se usará lo que ya esté en caché.' \
                     'No network: downloads will be skipped and existing caches used.'
            fi
        fi
    fi
}

# ---------- Comprobación / Check mode ----------
run_checks() {
    _fail=0
    log 'Comprobando scripts...' 'Checking scripts...'
    for _f in "$root/install.sh" "$root"/.config/labwc/*.sh "$root"/.config/labwc/scripts/*.sh "$root"/.local/bin/*; do
        [ -f "$_f" ] || continue
        case "$_f" in
            *.sh|*/install.sh|*/.local/bin/*) ;;
            *) continue ;;
        esac
        if sh -n "$_f" 2>/dev/null; then
            printf '   [ok] %s\n' "${_f#"$root"/}"
        else
            printf '   [!!] %s\n' "${_f#"$root"/}"
            _fail=1
        fi
    done

    log 'Comprobando XML...' 'Checking XML...'
    if command -v xmllint >/dev/null 2>&1; then
        for _f in "$root"/.config/labwc/*.xml "$root"/.config/labwc/conf.d/*.xml; do
            [ -f "$_f" ] || continue
            if xmllint --noout "$_f" 2>/dev/null; then
                printf '   [ok] %s\n' "${_f#"$root"/}"
            else
                printf '   [!!] %s\n' "${_f#"$root"/}"
                _fail=1
            fi
        done
    else
        warn 'xmllint no está instalado; se omite la validación XML.' \
             'xmllint is not installed; skipping XML validation.'
    fi

    if [ -s "$root/share/poemwc/poem.txt" ]; then
        printf '   [ok] %s\n' "share/poemwc/poem.txt"
    else
        printf '   [!!] %s\n' "share/poemwc/poem.txt"
        _fail=1
    fi

    log 'Comprobando Rust...' 'Checking Rust...'
    if command -v cargo >/dev/null 2>&1; then
        if ( cd "$root/labwc-infinite" && cargo check --locked ); then
            printf '   [ok] labwc-infinite\n'
        else
            printf '   [!!] labwc-infinite\n'
            _fail=1
        fi
    else
        warn 'cargo no está instalado; se omite labwc-infinite.' \
             'cargo is not installed; skipping labwc-infinite.'
    fi

    log 'Herramientas / Tools'
    for _c in labwc waybar foot fuzzel swaybg fzf chafa grim slurp nmtui nmcli \
        bluetoothctl brightnessctl fc-list notify-send xmllint wal htop cava \
        dbus-daemon dbus-launch wlr-randr poem; do
        if command -v "$_c" >/dev/null 2>&1; then
            printf '   [x] %s\n' "$_c"
        else
            printf '   [ ] %s\n' "$_c"
        fi
    done
    printf '   distro=%s pm=%s init=%s\n' "$distro" "$pm" "$init"

    if [ "$_fail" -eq 0 ]; then
        log 'Todo correcto.' 'All checks passed.'
    else
        warn 'Hay comprobaciones fallidas.' 'Some checks failed.'
    fi
    return "$_fail"
}

dry_run_plan() {
    log 'Simulación / Dry run (sin cambios)' 'Dry run (no changes)'
    printf '  distro=%s pm=%s init=%s\n' "$distro" "$pm" "$init"
    printf '  mode=%s infinite=%s deps=%s system=%s\n' "$mode" "$infinite" "$want_deps" "$want_system"
    printf '  repo=%s\n' "$root"
    printf '  home=%s\n' "$home"
    printf '  config=%s data=%s cache=%s state=%s\n' "$config_dir" "$data_dir" "$cache_dir" "$state_base"
    printf '  backups=%s\n' "$state"
    printf '  fonts=Xanh Mono Italic, EB Garamond\n'
    printf '  files=.config .local .local/share/poemwc/poem.txt\n'
    printf '  build=labwc-infinite (cargo build --release --locked)\n'
    printf '  services=NetworkManager, bluetooth, PipeWire, brightness\n'
    log 'Ejecuta sin --dry-run para instalar.' 'Run without --dry-run to install.'
}

# ---------- Backup de red / Network backup ----------
backup_network() {
    [ "$want_system" = yes ] || return 0
    [ "${dry:-no}" = no ] || return 0
    net_id=$(date +%Y%m%d-%H%M%S)
    _nb="$netstate/$net_id"
    mkdir -p "$_nb"; chmod 700 "$netstate" "$_nb"
    _saved=
    if [ -d /etc/NetworkManager/system-connections ]; then
        mkdir -p "$_nb/system-connections"
        if priv cp -a /etc/NetworkManager/system-connections/. "$_nb/system-connections/" 2>/dev/null; then
            priv chown -R "$(id -u):$(id -g)" "$_nb/system-connections" 2>/dev/null || :
            _saved="$_saved NetworkManager"
        fi
    fi
    if priv cp -a /etc/wpa_supplicant/wpa_supplicant.conf "$_nb/wpa_supplicant.conf" 2>/dev/null; then
        priv chown "$(id -u):$(id -g)" "$_nb/wpa_supplicant.conf" 2>/dev/null || :
        _saved="$_saved wpa_supplicant"
    fi
    for _f in /etc/network/interfaces /etc/resolv.conf; do
        [ ! -r "$_f" ] || cp -p "$_f" "$_nb/$(basename "$_f")" 2>/dev/null || :
    done
    { ip -br addr 2>/dev/null || ifconfig -a 2>/dev/null; ip route 2>/dev/null || route -n get default 2>/dev/null; } \
        > "$_nb/estado-red.txt" 2>/dev/null || :
    log "Red respaldada / network backed up (${_saved:-solo estado}): $net_id"
}

has_connection() {
    if command -v ip >/dev/null 2>&1; then
        ip route 2>/dev/null | grep -q '^default'
    else
        route -n get default >/dev/null 2>&1
    fi
}

# ---------- Herramientas base / Core tools ----------
install_core_tools() {
    [ "$want_deps" = yes ] || return 0
    _need=
    for _c in git curl tar gzip; do
        command -v "$_c" >/dev/null 2>&1 || _need="$_need $_c"
    done
    if ! command -v cc >/dev/null 2>&1 && ! command -v gcc >/dev/null 2>&1 &&
       ! command -v clang >/dev/null 2>&1; then
        case "$pm" in
            pacman) _need="$_need base-devel" ;;
            xbps)   _need="$_need base-devel" ;;
            apk)    _need="$_need build-base" ;;
            apt)    _need="$_need build-essential" ;;
            dnf)    _need="$_need gcc gcc-c++ make" ;;
            zypper) _need="$_need gcc make" ;;
            emerge) _need="$_need sys-devel/gcc" ;;
            cave)   _need="$_need sys-devel/gcc" ;;
            pkg)    _need="$_need clang" ;;
            pkg_add) _need="$_need clang" ;;
            pkgin)  _need="$_need gcc" ;;
        esac
    fi
    if [ ! -f /etc/ssl/certs/ca-certificates.crt ] &&
       [ ! -f /etc/ssl/cert.pem ] &&
       [ ! -f /etc/pki/tls/certs/ca-bundle.crt ] &&
       [ ! -f /usr/local/etc/ssl/cert.pem ] &&
       [ ! -f /usr/local/share/certs/ca-root-nss.crt ]; then
        case "$pm" in
            emerge|cave) _need="$_need app-misc/ca-certificates" ;;
            pkg) _need="$_need ca_root_nss" ;;
            pkgin) _need="$_need mozilla-rootcerts" ;;
            *) _need="$_need ca-certificates" ;;
        esac
    fi
    [ -n "$_need" ] || return 0
    log "Herramientas base / core tools:$_need"
    # shellcheck disable=SC2086
    pkg_install_many $_need
}

# ---------- Dependencias por distro ----------
deps_arch() {
    pkg_install_many \
        labwc waybar foot fuzzel swaybg fzf chafa imagemagick psmisc fontconfig libnotify \
        python python-pip pipewire pipewire-audio pipewire-pulse pipewire-alsa wireplumber \
        alsa-utils grim slurp wl-clipboard xdg-desktop-portal xdg-desktop-portal-wlr \
        xdg-utils dbus htop cava fastfetch networkmanager polkit util-linux procps-ng \
        iproute2 libxml2 brightnessctl wlr-randr bluez bluez-utils xorg-xwayland
    pkg_install_many realtime-privileges || :
}

deps_alpine() {
    pkg_install_many \
        labwc waybar foot fuzzel swaybg fzf chafa imagemagick psmisc fontconfig libnotify \
        python3 py3-pip pipewire wireplumber pipewire-pulse pipewire-alsa alsa-utils \
        grim slurp wl-clipboard xdg-desktop-portal xdg-desktop-portal-wlr xdg-utils \
        dbus dbus-x11 htop cava fastfetch git curl ca-certificates cargo rust build-base \
        networkmanager networkmanager-cli networkmanager-tui networkmanager-wifi \
        dbus-openrc seatd seatd-openrc util-linux procps-ng libxml2-utils iproute2 \
        brightnessctl wlr-randr bluez bluez-openrc xwayland
}

deps_debian() {
    pkg_install_many \
        labwc waybar foot fuzzel swaybg fzf chafa imagemagick psmisc fontconfig libnotify-bin \
        python3 python3-pip pipewire wireplumber pipewire-pulse pipewire-audio alsa-utils \
        grim slurp wl-clipboard xdg-desktop-portal xdg-desktop-portal-wlr xdg-utils \
        dbus dbus-x11 htop cava fastfetch network-manager policykit-1 polkitd rtkit \
        util-linux procps iproute2 libxml2-utils brightnessctl wlr-randr bluez xwayland \
        git curl ca-certificates cargo rustc build-essential
}

deps_fedora() {
    pkg_install_many \
        labwc waybar foot fuzzel swaybg fzf chafa ImageMagick psmisc fontconfig libnotify \
        python3 python3-pip pipewire wireplumber pipewire-pulseaudio alsa-utils \
        grim slurp wl-clipboard xdg-desktop-portal xdg-desktop-portal-wlr xdg-utils \
        dbus-daemon dbus-tools htop cava fastfetch NetworkManager polkit rtkit \
        util-linux procps-ng iproute libxml2 brightnessctl wlr-randr bluez xwayland \
        git curl ca-certificates cargo rust gcc gcc-c++ make
}

deps_void() {
    pkg_install_many \
        labwc Waybar foot fuzzel swaybg fzf chafa ImageMagick psmisc fontconfig libnotify \
        python3 python3-pip pipewire wireplumber alsa-pipewire alsa-utils \
        grim slurp wl-clipboard xdg-desktop-portal xdg-desktop-portal-wlr xdg-utils \
        dbus dbus-x11 htop cava fastfetch NetworkManager polkit rtkit util-linux \
        procps-ng iproute2 libxml2 brightnessctl wlr-randr bluez seatd xorg-server-xwayland \
        git curl ca-certificates rust cargo base-devel
}

deps_suse() {
    pkg_install_many \
        labwc waybar foot fuzzel swaybg fzf chafa ImageMagick psmisc fontconfig libnotify-tools \
        python3 python3-pip pipewire wireplumber pipewire-pulseaudio alsa-utils \
        grim slurp wl-clipboard xdg-desktop-portal xdg-desktop-portal-wlr xdg-utils \
        dbus-1 dbus-1-x11 htop cava fastfetch \
        git curl ca-certificates rust cargo gcc make NetworkManager polkit \
        util-linux procps iproute2 libxml2-tools brightnessctl wlr-randr bluez xwayland
}

deps_gentoo() {
    pkg_install_many \
        gui-wm/labwc gui-apps/waybar gui-apps/foot gui-apps/fuzzel gui-apps/swaybg \
        app-misc/fzf media-gfx/chafa media-gfx/imagemagick sys-apps/psmisc media-libs/fontconfig \
        x11-libs/libnotify dev-lang/python dev-python/pip media-video/pipewire media-video/wireplumber \
        media-sound/alsa-utils gui-apps/grim gui-apps/slurp x11-misc/xdg-desktop-portal \
        x11-misc/xdg-desktop-portal-wlr sys-apps/dbus sys-process/htop media-sound/cava \
        app-misc/fastfetch dev-vcs/git net-misc/curl app-misc/ca-certificates dev-lang/rust \
        sys-devel/gcc net-misc/networkmanager sys-auth/polkit sys-apps/util-linux \
        sys-process/procps sys-apps/iproute2 dev-libs/libxml2 app-misc/brightnessctl gui-apps/wlr-randr \
        net-wireless/bluez sys-auth/seatd x11-base/xwayland
}

deps_exherbo() {
    pkg_install_many \
        sys-apps/labwc gui-apps/waybar gui-apps/foot gui-apps/fuzzel gui-apps/swaybg \
        app-misc/fzf media-gfx/chafa media-gfx/imagemagick sys-apps/psmisc media-libs/fontconfig \
        x11-libs/libnotify dev-lang/python dev-python/pip media-video/pipewire media-video/wireplumber \
        media-sound/alsa-utils gui-apps/grim gui-apps/slurp x11-misc/xdg-desktop-portal \
        x11-misc/xdg-desktop-portal-wlr sys-apps/dbus sys-process/htop media-sound/cava \
        dev-vcs/git net-misc/curl app-misc/ca-certificates dev-lang/rust sys-devel/gcc \
        net-misc/networkmanager sys-auth/polkit sys-apps/util-linux sys-process/procps \
        sys-apps/iproute2 dev-libs/libxml2 app-misc/brightnessctl gui-apps/wlr-randr net-wireless/bluez sys-auth/seatd
}

deps_freebsd() {
    pkg_install_many \
        labwc waybar foot fuzzel swaybg fzf chafa ImageMagick7 psmisc fontconfig libnotify \
        python3 pipewire wireplumber alsa-utils grim slurp xdg-desktop-portal \
        xdg-desktop-portal-wlr dbus htop cava fastfetch git curl ca_root_nss rust cargo \
        gmake pkgconf networkmgr polkit libxml2 brightnessctl wlr-randr seatd
}

deps_openbsd() {
    pkg_install_many \
        labwc waybar foot fuzzel swaybg fzf chafa ImageMagick psmisc fontconfig libnotify \
        python%3.12 py3-pip dbus htop cava fastfetch git curl rust cargo polkit libxml2 \
        brightnessctl wlr-randr
}

deps_netbsd() {
    pkg_install_many \
        labwc waybar foot fuzzel swaybg fzf chafa ImageMagick psmisc fontconfig libnotify \
        python312 py312-pip dbus htop cava fastfetch git curl mozilla-rootcerts rust cargo \
        gcc networkmanager polkit libxml2 brightnessctl wlr-randr
}

install_deps() {
    [ "$want_deps" = yes ] || return 0
    log "Instalando dependencias / installing dependencies ($distro)..."
    if [ "$distro" = nixos ]; then
        warn 'NixOS: instala los paquetes desde configuration.nix (ver README).' \
             'NixOS: install packages from configuration.nix (see README).'
    else
        enable_alpine_community || :
        pkg_sync || warn 'No se pudo sincronizar el gestor de paquetes.' \
                          'Could not sync the package manager.'
        case "$distro" in
            arch|artix) deps_arch ;;
            alpine|chimera) deps_alpine ;;
            debian) deps_debian ;;
            fedora) deps_fedora ;;
            void) deps_void ;;
            opensuse) deps_suse ;;
            gentoo) deps_gentoo ;;
            exherbo) deps_exherbo ;;
            freebsd) deps_freebsd ;;
            openbsd) deps_openbsd ;;
            netbsd) deps_netbsd ;;
            *) warn "Distro no reconocida; instala las dependencias manualmente: $distro" \
                    "Unknown distro; install dependencies manually: $distro" ;;
        esac
        if [ "$distro" != nixos ] && ! command -v cava >/dev/null 2>&1; then
            log 'cava no disponible; compilando desde Git...' \
                'cava unavailable; building from Git...'
            build_cava || warn 'cava no disponible / cava unavailable'
        fi
    fi
    install_pywal_fallback
    install_pfetch_fallback
    install_fonts
}

# ---------- pywal, pfetch y fuentes ----------
have_wal() {
    command -v wal >/dev/null 2>&1 || [ -x "$bin_dir/wal" ]
}

wal_run() {
    if command -v wal >/dev/null 2>&1; then
        wal "$@"
    elif [ -x "$bin_dir/wal" ]; then
        "$bin_dir/wal" "$@"
    else
        return 127
    fi
}

install_pywal_fallback() {
    have_wal && return 0
    [ "$want_deps" = yes ] || return 0
    command -v python3 >/dev/null 2>&1 ||
        { warn 'python3 no disponible para pywal.' 'python3 unavailable for pywal.'; return 0; }
    log 'Instalando pywal con pip / installing pywal with pip...'
    python3 -m pip install --user --break-system-packages pywal >/dev/null 2>&1 ||
        python3 -m pip install --user pywal >/dev/null 2>&1 ||
        python3 -m pip install --user --break-system-packages pywal16 >/dev/null 2>&1 ||
        warn 'No se pudo instalar pywal con pip.' 'Could not install pywal with pip.'
    PATH="$bin_dir:$PATH"; export PATH
}

install_pfetch_fallback() {
    command -v pfetch >/dev/null 2>&1 && return 0
    command -v fastfetch >/dev/null 2>&1 && return 0
    [ "$want_deps" = yes ] || return 0
    command -v curl >/dev/null 2>&1 || return 0
    [ "${offline:-no}" = no ] || return 0
    _tmp=$(mktemp)
    if curl -fL --retry 3 --retry-delay 2 --connect-timeout 15 \
        "https://raw.githubusercontent.com/dylanaraps/pfetch/master/pfetch" -o "$_tmp" &&
        priv install -m 755 "$_tmp" /usr/local/bin/pfetch; then
        :
    else
        warn 'No se pudo instalar pfetch.' 'Could not install pfetch.'
    fi
    rm -f "$_tmp"
}

install_fonts() {
    [ "$want_deps" = yes ] || return 0
    command -v fc-list >/dev/null 2>&1 || return 0
    _dir="$data_dir/fonts"
    mkdir -p "$_dir"
    have_font() { fc-list : family 2>/dev/null | grep -qi "$1"; }
    dl() {
        _url=$1; _out=$2
        [ -s "$_dir/$_out" ] && return 0
        [ "${offline:-no}" = yes ] && return 1
        if curl -fL --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 180 \
            "$_url" -o "$_dir/$_out.part"; then
            mv "$_dir/$_out.part" "$_dir/$_out"
            return 0
        fi
        rm -f "$_dir/$_out.part"
        warn "No se pudo descargar / could not download: $_out"
        return 1
    }
    if ! have_font 'Xanh Mono'; then
        dl 'https://github.com/google/fonts/raw/main/ofl/xanhmono/XanhMono-Italic.ttf' 'XanhMono-Italic.ttf' &&
            fonts_changed=yes
    fi
    if ! have_font 'EB Garamond'; then
        dl 'https://github.com/google/fonts/raw/main/ofl/ebgaramond/EBGaramond%5Bwght%5D.ttf' 'EBGaramond-Variable.ttf' &&
            fonts_changed=yes
        dl 'https://github.com/google/fonts/raw/main/ofl/ebgaramond/EBGaramond-Italic%5Bwght%5D.ttf' 'EBGaramond-Italic-Variable.ttf' &&
            fonts_changed=yes
    fi
}

# ---------- cava desde Git / cava from Git ----------
build_cava() {
    command -v cava >/dev/null 2>&1 && return 0
    [ "${offline:-no}" = no ] || return 1
    command -v git >/dev/null 2>&1 || pkg_install_many git
    command -v git >/dev/null 2>&1 || {
        warn 'git no disponible para compilar cava.' 'git unavailable to build cava.'
        return 1
    }
    case "$pm" in
        pacman)
            pkg_install_many cmake fftw alsa-lib libpulse pipewire iniparser ncurses \
                autoconf automake libtool pkgconf ;;
        xbps)
            pkg_install_many cmake fftw-devel alsa-lib-devel pulseaudio-devel pipewire-devel \
                iniparser-devel ncurses-devel autoconf automake libtool pkg-config ;;
        apk)
            pkg_install_many cmake fftw-dev alsa-lib-dev pulseaudio-dev pipewire-dev \
                iniparser-dev ncurses-dev autoconf automake libtool pkgconf ;;
        apt)
            pkg_install_many cmake libfftw3-dev libasound2-dev libpulse-dev \
                libpipewire-0.3-dev libiniparser-dev libncurses-dev autoconf automake \
                libtool pkg-config ;;
        dnf)
            pkg_install_many cmake fftw-devel alsa-lib-devel pulseaudio-libs-devel \
                pipewire-devel iniparser-devel ncurses-devel autoconf automake libtool \
                pkgconf ;;
        zypper)
            pkg_install_many cmake fftw3-devel alsa-devel pulseaudio-devel pipewire-devel \
                libiniparser-devel ncurses-devel autoconf automake libtool pkg-config ;;
        emerge|cave)
            pkg_install_many dev-util/cmake sci-libs/fftw media-libs/alsa-lib \
                media-libs/libpulse media-video/pipewire dev-libs/iniparser sys-libs/ncurses \
                sys-devel/autoconf sys-devel/automake sys-devel/libtool dev-util/pkgconf ;;
        pkg)
            pkg_install_many cmake fftw3 alsa-lib pulseaudio pipewire iniparser ncurses \
                autoconf automake libtool pkgconf ;;
        pkg_add|pkgin)
            pkg_install_many cmake fftw3 alsa-lib ncurses autoconf automake libtool pkgconf ;;
        *)
            return 1 ;;
    esac
    _ctmp=$(mktemp -d "${TMPDIR:-/tmp}/poemwc-cava.XXXXXX") || return 1
    _jobs=$(nproc 2>/dev/null || echo 2)
    _log="$cache_dir/poemwc/cava-build.log"
    mkdir -p "${_log%/*}"
    if ( git clone --depth 1 https://github.com/karlstav/cava.git "$_ctmp/cava" &&
         cd "$_ctmp/cava" && ./autogen.sh && ./configure &&
         make -j"$_jobs" && priv make install ) >"$_log" 2>&1; then
        rm -rf "$_ctmp"
        return 0
    fi
    warn 'Falló la compilación de cava; revisa el log.' 'cava build failed; see the log.'
    tail -n 20 "$_log" >&2 2>/dev/null || :
    rm -rf "$_ctmp"
    return 1
}

# ---------- Servicios / Services ----------
group_exists() { grep -q "^$1:" /etc/group 2>/dev/null; }
in_group() { id -nG "$1" 2>/dev/null | tr ' ' '\n' | grep -qx "$2"; }

svc_name() {
    case "$init:$1" in
        systemd:nm) echo NetworkManager ;;
        systemd:bt) echo bluetooth ;;
        systemd:dbus) echo dbus ;;
        systemd:seatd) echo seatd ;;
        systemd:elogind) echo elogind ;;
        openrc:nm) echo networkmanager ;;
        openrc:bt) echo bluetooth ;;
        openrc:dbus) echo dbus ;;
        openrc:seatd) echo seatd ;;
        openrc:elogind) echo elogind ;;
        runit:nm) echo NetworkManager ;;
        runit:bt) echo bluetoothd ;;
        runit:dbus) echo dbus ;;
        runit:seatd) echo seatd ;;
        runit:elogind) echo elogind ;;
        s6:nm) echo NetworkManager ;;
        s6:bt) echo bluetoothd ;;
        s6:dbus) echo dbus ;;
        s6:seatd) echo seatd ;;
        s6:elogind) echo elogind ;;
        dinit:nm) echo NetworkManager ;;
        dinit:bt) echo bluetoothd ;;
        dinit:dbus) echo dbus ;;
        dinit:seatd) echo seatd ;;
        dinit:elogind) echo elogind ;;
        bsd:nm) echo networkmanager ;;
        bsd:bt) echo hcsecd ;;
        bsd:dbus) echo dbus ;;
        *) return 1 ;;
    esac
}

svc_active() {
    _name=$(svc_name "$1") || return 1
    [ -n "$_name" ] || return 1
    case "$init" in
        systemd) systemctl is-active --quiet "$_name" ;;
        openrc)  rc-service "$_name" status >/dev/null 2>&1 ;;
        runit)   sv status "$_name" 2>/dev/null | grep -q '^run:' ;;
        s6)      s6-svstat "/run/service/$_name" 2>/dev/null | grep -q '^up' ;;
        dinit)   dinitctl status "$_name" 2>/dev/null | grep -qi started ;;
        bsd)     service "$_name" status >/dev/null 2>&1 ;;
        *) return 1 ;;
    esac
}

svc_enable() {
    _name=$(svc_name "$1") || return 1
    [ -n "$_name" ] || return 1
    [ "${dry:-no}" = yes ] && return 0
    case "$init" in
        systemd) priv systemctl enable "$_name" >/dev/null 2>&1 ;;
        openrc)  priv rc-update add "$_name" default >/dev/null 2>&1 ;;
        runit)
            for _d in "/etc/sv/$_name" "/etc/sv/$(printf '%s' "$_name" | tr 'A-Z' 'a-z')"; do
                if [ -d "$_d" ]; then
                    [ -e "/var/service/${_d##*/}" ] || priv ln -sf "$_d" /var/service/ || return 1
                    return 0
                fi
            done
            return 1 ;;
        s6) return 0 ;;
        dinit) priv dinitctl enable "$_name" >/dev/null 2>&1 ;;
        bsd) priv sysrc "${_name}_enable=YES" >/dev/null 2>&1 ;;
        *) return 1 ;;
    esac
}

svc_start() {
    _name=$(svc_name "$1") || return 1
    [ -n "$_name" ] || return 1
    [ "${dry:-no}" = yes ] && return 0
    case "$init" in
        systemd) priv systemctl start "$_name" ;;
        openrc)  priv rc-service "$_name" start ;;
        runit)   priv sv start "$_name" 2>/dev/null || priv sv up "$_name" ;;
        s6)      priv s6-rc -u change "$_name" ;;
        dinit)   priv dinitctl start "$_name" ;;
        bsd)     priv service "$_name" start ;;
        *) return 1 ;;
    esac
}

enable_start() {
    svc_enable "$1" || warn "No se pudo habilitar / could not enable: $1"
    svc_active "$1" || svc_start "$1" || warn "No se pudo iniciar / could not start: $1"
}

setup_audio() {
    [ "$want_system" = yes ] || return 0
    _me=$(id -un)
    for _g in audio video input seat realtime; do
        group_exists "$_g" || continue
        in_group "$_me" "$_g" && continue
        case "$pm" in
            apk) priv addgroup "$_me" "$_g" || warn "No se pudo añadir a $_g" "Could not add to $_g" ;;
            *)   priv usermod -aG "$_g" "$_me" || warn "No se pudo añadir a $_g" "Could not add to $_g" ;;
        esac
    done
    case "$init" in
        systemd)
            priv systemctl enable dbus >/dev/null 2>&1 || :
            if command -v systemctl >/dev/null 2>&1; then
                for _u in pipewire.socket pipewire-pulse.socket wireplumber.service; do
                    systemctl --user enable "$_u" >/dev/null 2>&1 || :
                    systemctl --user start "$_u" >/dev/null 2>&1 || :
                done
            fi ;;
        openrc)
            enable_start dbus
            if [ -x /etc/init.d/seatd ]; then enable_start seatd
            elif [ -x /etc/init.d/elogind ]; then enable_start elogind
            fi ;;
        runit)
            enable_start dbus
            if [ -d /etc/sv/seatd ]; then enable_start seatd
            elif [ -d /etc/sv/elogind ]; then enable_start elogind
            fi ;;
        s6|dinit)
            enable_start dbus || :
            enable_start seatd 2>/dev/null || enable_start elogind 2>/dev/null || : ;;
        bsd)
            enable_start dbus || : ;;
        *)
            warn 'Init no reconocido: configura dbus/seatd manualmente.' \
                 'Unknown init: configure dbus/seatd manually.' ;;
    esac
    log 'Audio y grupos listos / audio and groups ready.'
}

setup_network() {
    [ "$want_system" = yes ] || return 0
    if ! command -v nmcli >/dev/null 2>&1 && ! command -v nmtui >/dev/null 2>&1; then
        warn 'NetworkManager no instalado: se omite la red.' \
             'NetworkManager is not installed: skipping network setup.'
        return 0
    fi
    _nm=$(svc_name nm) || { warn 'No hay servicio de red para este init.' 'No network service for this init.'; return 0; }
    if svc_active nm; then
        svc_enable nm || :
        log 'NetworkManager ya activo: no se reinicia.' \
             'NetworkManager already active: not restarting.'
        return 0
    fi
    if has_connection && [ "$force_net" != yes ]; then
        svc_enable nm || :
        warn 'Hay conexión con otro gestor: NO se inicia NetworkManager.' \
             'Another manager has connectivity: NOT starting NetworkManager.'
        warn 'Usa --enable-network para forzarlo.' 'Use --enable-network to force it.'
        return 0
    fi
    svc_enable nm || warn 'No se pudo habilitar NetworkManager.' 'Could not enable NetworkManager.'
    svc_start nm || warn 'No se pudo iniciar NetworkManager.' 'Could not start NetworkManager.'
    log 'NetworkManager activado / enabled.'
}

setup_bluetooth() {
    [ "$want_system" = yes ] || return 0
    if ! command -v bluetoothctl >/dev/null 2>&1; then
        warn 'Bluetooth opcional: instala bluez para el menú Super+Shift+N.' \
             'Bluetooth optional: install bluez for the Super+Shift+N menu.'
        return 0
    fi
    _present=no
    [ -d /sys/class/bluetooth ] && [ -n "$(ls -A /sys/class/bluetooth 2>/dev/null)" ] && _present=yes
    if command -v rfkill >/dev/null 2>&1 && rfkill list bluetooth 2>/dev/null | grep -q .; then
        _present=yes
    fi
    [ "$_present" = yes ] || {
        warn 'No se detectó adaptador Bluetooth.' 'No Bluetooth adapter detected.'
        return 0
    }
    svc_enable bt || { warn 'No se pudo habilitar Bluetooth.' 'Could not enable Bluetooth.'; return 0; }
    svc_active bt || svc_start bt || warn 'No se pudo iniciar Bluetooth.' 'Could not start Bluetooth.'
    if command -v rfkill >/dev/null 2>&1; then
        priv rfkill unblock bluetooth 2>/dev/null || :
    fi
    log 'Bluetooth listo / ready.'
}

setup_brightness() {
    [ "$want_system" = yes ] || return 0
    if [ "$(uname -s 2>/dev/null || echo unknown)" = Linux ]; then
        if [ -d /sys/class/backlight ] && [ -n "$(ls -A /sys/class/backlight 2>/dev/null)" ]; then
            if [ "${dry:-no}" = no ]; then
                _tmp=$(mktemp)
                printf '%s\n' \
                    'ACTION=="add", SUBSYSTEM=="backlight", RUN+="/bin/chgrp video /sys/class/backlight/%k/brightness", RUN+="/bin/chmod 0660 /sys/class/backlight/%k/brightness"' \
                    > "$_tmp"
                priv install -m 644 "$_tmp" /etc/udev/rules.d/90-poemwc-backlight.rules ||
                    warn 'No se pudo escribir la regla udev.' 'Could not write the udev rule.'
                rm -f "$_tmp"
                if command -v udevadm >/dev/null 2>&1; then
                    priv udevadm control --reload-rules >/dev/null 2>&1 || :
                    priv udevadm trigger --subsystem-match=backlight >/dev/null 2>&1 || :
                fi
            fi
            log 'Brillo: regla udev para el grupo video / brightness udev rule ready.'
        else
            warn 'No hay retroiluminación en /sys/class/backlight.' \
                 'No backlight found in /sys/class/backlight.'
        fi
    else
        if command -v wsconsctl >/dev/null 2>&1 || command -v backlight >/dev/null 2>&1; then
            log 'Brillo BSD detectado / BSD brightness detected.'
        else
            warn 'Sin herramienta de brillo BSD; revisa brillo.' \
                 'No BSD brightness tool found; check brillo.'
        fi
    fi
}

# ---------- PATH persistente ----------
ensure_path() {
    case ":$PATH:" in
        *":$bin_dir:"*) ;;
        *) PATH="$bin_dir:$PATH"; export PATH ;;
    esac
    [ "${dry:-no}" = no ] || return 0
    _envdir="$config_dir/environment.d"
    mkdir -p "$_envdir"
    _envf="$_envdir/90-poemwc.conf"
    if ! grep -q 'poemwc' "$_envf" 2>/dev/null; then
        printf 'PATH=%s:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin\n' \
            "$bin_dir" > "$_envf"
    fi
    _prof="$home/.profile"
    if ! grep -q 'poemwc PATH' "$_prof" 2>/dev/null; then
        printf '\n# poemwc PATH\ncase ":$PATH:" in *":%s:"*) ;; *) PATH="%s:$PATH";; esac\nexport PATH\n' \
            "$bin_dir" "$bin_dir" >> "$_prof"
    fi
}

# ---------- pywal inicial y colores ----------
find_wallpaper() {
    _dir="$home/Pictures/Wallpapers"
    mkdir -p "$_dir"
    for _f in "$_dir"/*.png "$_dir"/*.jpg "$_dir"/*.jpeg "$_dir"/*.webp; do
        [ -f "$_f" ] && { printf '%s\n' "$_f"; return 0; }
    done
    return 1
}

make_default_wallpaper() {
    _dir="$home/Pictures/Wallpapers"
    _out="$_dir/wallhaven-21j38m_1366x768.png"
    mkdir -p "$_dir"
    [ -f "$_out" ] && { printf '%s\n' "$_out"; return 0; }
    if command -v magick >/dev/null 2>&1; then
        magick -size 1920x1080 gradient:'#141417-#3b3d3c' "$_out" 2>/dev/null &&
            { printf '%s\n' "$_out"; return 0; }
    elif command -v convert >/dev/null 2>&1; then
        convert -size 1920x1080 gradient:'#141417-#3b3d3c' "$_out" 2>/dev/null &&
            { printf '%s\n' "$_out"; return 0; }
    fi
    return 1
}

init_pywal() {
    mkdir -p "$cache_dir/wal"
    if [ ! -s "$cache_dir/wal/poem-wallpaper" ]; then
        _wall=$(find_wallpaper || make_default_wallpaper || :)
        [ -n "$_wall" ] && printf '%s\n' "$_wall" > "$cache_dir/wal/poem-wallpaper"
    fi
    [ -s "$cache_dir/wal/colors-waybar.css" ] && return 0
    have_wal || { warn 'pywal no disponible: se usan colores de respaldo.' 'pywal unavailable: using fallback colors.'; return 0; }
    _wall=$(find_wallpaper || make_default_wallpaper || :)
    [ -n "$_wall" ] || { warn 'Sin wallpaper para inicializar pywal.' 'No wallpaper to initialize pywal.'; return 0; }
    log "Inicializando pywal con / with: $_wall"
    if wal_run -n -q -t -e -i "$_wall"; then
        [ -f "$cache_dir/wal/wal" ] || printf '%s\n' "$_wall" > "$cache_dir/wal/wal"
    else
        warn 'pywal falló; se usan colores de respaldo.' 'pywal failed; using fallback colors.'
    fi
}

apply_pywal() {
    _cache="$cache_dir/wal"
    mkdir -p "$_cache" "$data_dir/themes/sin-bordes/openbox-3"
    if [ ! -s "$_cache/colors-foot.ini" ]; then
        printf '[colors]\nbackground=141417\nforeground=e6e6eb\n' > "$_cache/colors-foot.ini"
    fi
    if [ ! -s "$_cache/labwc-themerc" ] && [ -f "$config_dir/labwc/themerc" ]; then
        cp "$config_dir/labwc/themerc" "$_cache/labwc-themerc"
    fi
    _f="$config_dir/fuzzel/fuzzel.ini"
    if [ -s "$_cache/colors-fuzzel.ini" ] && grep -q '^\[colors\]' "$_cache/colors-fuzzel.ini" && [ -f "$_f" ]; then
        _tmp=$(mktemp "$_f.XXXXXX")
        awk '/^\[colors\]/{exit} {print}' "$_f" > "$_tmp"
        sed -n '/^\[colors\]/,$p' "$_cache/colors-fuzzel.ini" >> "$_tmp"
        mv -f "$_tmp" "$_f"
    fi
    ln -sfn "$_cache/labwc-themerc" "$data_dir/themes/sin-bordes/openbox-3/themerc"
    [ ! -x "$bin_dir/wal-waybar" ] || "$bin_dir/wal-waybar" --no-reload || :
    [ ! -x "$bin_dir/fuente-aplicar" ] || "$bin_dir/fuente-aplicar" --no-reload || :
}

# ---------- Resumen ----------
summary() {
    printf '\n'
    log 'Resumen / summary'
    printf '  Distro: %s   pm=%s   init=%s\n' "$distro" "$pm" "$init"
    printf '  Usuario: %s   HOME: %s\n' "$(id -un)" "$home"
    printf '  Dotfiles: %s\n' "$config_dir"
    [ -z "$dotbackup" ] || printf '  Backup previo / previous backup: %s\n' "$dotbackup"
    printf '  Backups reversibles / reversible backups: %s\n' "$state"
    printf '\n  Binarios clave / key binaries:\n'
    for _c in labwc waybar foot fuzzel swaybg nmtui nmcli bluetoothctl brightnessctl \
        fzf chafa grim slurp wal htop cava pfetch notify-send dbus-launch wlr-randr poem; do
        if command -v "$_c" >/dev/null 2>&1; then
            printf '   [x] %s\n' "$_c"
        else
            printf '   [ ] %s\n' "$_c"
        fi
    done
    if [ -x "$bin_dir/labwc-infinite" ]; then
        printf '   [x] labwc-infinite\n'
    else
        printf '   [ ] labwc-infinite\n'
    fi
    printf '\n  Fuentes / fonts: '
    if command -v fc-list >/dev/null 2>&1; then
        _fonts=
        fc-list : family 2>/dev/null | grep -qi 'Xanh Mono' && _fonts="Xanh Mono Italic"
        fc-list : family 2>/dev/null | grep -qi 'EB Garamond' && _fonts="${_fonts:+$_fonts, }EB Garamond"
        printf '%s\n' "${_fonts:-ninguna / none}"
    else
        printf 'fontconfig no disponible / unavailable\n'
    fi
    if [ "$want_system" = yes ]; then
        printf '\n  Servicios / services:\n'
        for _s in nm bt; do
            _n=$(svc_name "$_s" 2>/dev/null || :)
            if [ -n "$_n" ]; then
                if svc_active "$_s" 2>/dev/null; then
                    printf '   %-16s activo / active\n' "$_n"
                else
                    printf '   %-16s inactivo / inactive\n' "$_n"
                fi
            fi
        done
    fi
    printf '\n  Entra al entorno con / enter the session with: labwc\n'
    printf '  Atajos / shortcuts: Super+H home, Super+Shift+H zoom 1.0, Super+Shift+V reset/tile,\n'
    printf '                     Super+rueda zoom, Super+N red, Super+Shift+N Bluetooth,\n'
    printf '                     Super+V centro, Super+Shift+B fuente, Super+B barra.\n\n'
}

# =====================================================================
# Acciones / actions
# =====================================================================
do_restore() {
    _id=$1
    case "$_id" in ''|*[!a-zA-Z0-9.-]*|.*) die 'ID inválido.' 'Invalid ID.' ;; esac
    _backup="$state/$_id"
    [ -f "$_backup/manifest" ] || die "Backup no encontrado / not found: $_id"
    while IFS= read -r _rel; do
        case "$_rel" in
            .config/*|.local/bin/*|.local/share/*|share/*|share) ;;
            *) die "Ruta no permitida / not allowed: $_rel" ;;
        esac
        case "/$_rel/" in */../*) die "Travesía de directorio / path traversal: $_rel" ;; esac
        if [ -f "$_backup/files/$_rel" ] || [ -L "$_backup/files/$_rel" ]; then
            mkdir -p "$home/${_rel%/*}"
            rm -f "$home/$_rel"
            cp -pP "$_backup/files/$_rel" "$home/$_rel"
        else
            rm -f "$home/$_rel"
        fi
    done < "$_backup/manifest"
    log 'Restaurado. Cierra sesión y vuelve a entrar.' \
         'Restored. Log out and back in.'
}

do_restore_net() {
    _id=$1
    case "$_id" in ''|*[!a-zA-Z0-9.-]*|.*) die 'ID inválido.' 'Invalid ID.' ;; esac
    _nb="$netstate/$_id"
    [ -d "$_nb" ] || die "Backup de red no encontrado / network backup not found: $_id"
    if [ -d "$_nb/system-connections" ]; then
        priv mkdir -p /etc/NetworkManager/system-connections
        priv cp -a "$_nb/system-connections/." /etc/NetworkManager/system-connections/
        priv chown -R root:root /etc/NetworkManager/system-connections 2>/dev/null || :
        priv chmod 600 /etc/NetworkManager/system-connections/* 2>/dev/null || :
    fi
    if [ -f "$_nb/wpa_supplicant.conf" ]; then
        priv mkdir -p /etc/wpa_supplicant
        priv cp -a "$_nb/wpa_supplicant.conf" /etc/wpa_supplicant/wpa_supplicant.conf
    fi
    log 'Red restaurada. Usa Super+N para abrir el menú de red.' \
         'Network restored. Use Super+N to open the network menu.'
}

preflight

if [ -n "$restore_id" ]; then
    do_restore "$restore_id"
    exit $?
fi
if [ -n "$restore_net_id" ]; then
    do_restore_net "$restore_net_id"
    exit $?
fi

if [ "$check" = yes ]; then
    run_checks
    exit $?
fi

if [ "$dry" = yes ]; then
    dry_run_plan
    exit 0
fi

log "Distro: $distro   pm=$pm   init=$init   user=$(id -un)   home=$home"

# =====================================================================
# Fase de sistema / system phase
# =====================================================================
if [ "$mode" = full ]; then
    install_core_tools
    if [ "$want_system" = yes ]; then
        backup_network
    fi
    install_deps
fi

if [ "$infinite" = yes ] && ! command -v "${CARGO:-cargo}" >/dev/null 2>&1; then
    warn 'Falta Cargo: se instala sin Infinite Desktop.' \
         'Cargo missing: installing without Infinite Desktop.'
    infinite=no
fi

# =====================================================================
# Stage temporal / staging
# =====================================================================
stage=$(mktemp -d "${TMPDIR:-/tmp}/poemwc-stage.XXXXXX")
trap 'rm -rf "$stage"' EXIT HUP INT TERM

cp -R "$root/.config" "$root/.local" "$stage/"
mkdir -p "$stage/.local/bin" "$stage/.config/labwc" "$stage/.config/waybar"
if [ -f "$root/share/poemwc/poem.txt" ]; then
    mkdir -p "$stage/.local/share/poemwc"
    cp "$root/share/poemwc/poem.txt" "$stage/.local/share/poemwc/poem.txt"
fi

# Infinite Desktop
if [ "$infinite" = yes ]; then
    cargo_bin="${CARGO:-cargo}"
    build_target="${CARGO_TARGET_DIR:-$cache_dir/poemwc/cargo-target}"
    build_log="$cache_dir/poemwc/build.log"
    mkdir -p "$build_target" "$(dirname "$build_log")"
    log 'Compilando labwc-infinite / building labwc-infinite...'
    if ( cd "$root/labwc-infinite" &&
         CARGO_TARGET_DIR="$build_target" "$cargo_bin" build --release --locked ) \
         >"$build_log" 2>&1; then
        cp "$build_target/release/labwc-infinite" "$stage/.local/bin/labwc-infinite"
        chmod 755 "$stage/.local/bin/labwc-infinite"
        bin="sh -c 'exec \"\$HOME/.local/bin/labwc-infinite\" \"\$@\"' poemwc"
        if "$stage/.local/bin/labwc-infinite" print-keybinds --bin "$bin" > "$stage/kb" &&
           "$stage/.local/bin/labwc-infinite" print-mouse --fragment --bin "$bin" > "$stage/ms"; then
            _rc="$stage/.config/labwc/rc.xml"
            # Elimina una inyección previa antes de generar la nueva.
            awk '
              /BEGIN labwc-infinite/ {skip=1; next}
              /END labwc-infinite/ {skip=0; next}
              !skip {print}
            ' "$_rc" > "$stage/rc.clean" && mv "$stage/rc.clean" "$_rc"
            awk -v kb="$stage/kb" -v ms="$stage/ms" '
              /<\/keyboard>/ {while ((getline line < kb)>0) print line; close(kb)}
              /<\/mouse>/ {while ((getline line < ms)>0) print line; close(ms)}
              {print}' "$_rc" > "$stage/rc.xml"
            mv "$stage/rc.xml" "$_rc"
            if [ ! -e "$home/.config/labwc-infinite/config" ]; then
                mkdir -p "$stage/.config/labwc-infinite"
                "$stage/.local/bin/labwc-infinite" print-config > "$stage/.config/labwc-infinite/config"
            fi
        else
            warn 'labwc-infinite no pudo generar atajos; se omite.' \
                 'labwc-infinite could not generate keybinds; skipping.'
            infinite=no
            rm -f "$stage/.local/bin/labwc-infinite" "$stage/kb" "$stage/ms"
        fi
    else
        warn 'No se pudo compilar labwc-infinite; se omite.' \
             'Could not build labwc-infinite; skipping.'
        warn "Log: $build_log" "Log: $build_log"
        tail -n 20 "$build_log" >&2 2>/dev/null || :
        infinite=no
    fi
fi
rm -f "$stage/kb" "$stage/ms"

if [ "$infinite" != yes ]; then
    sed '/^# BEGIN labwc-infinite$/,/^# END labwc-infinite$/d' \
        "$stage/.config/labwc/autostart" > "$stage/autostart"
    mv "$stage/autostart" "$stage/.config/labwc/autostart"
fi
chmod 755 "$stage/.config/labwc/autostart"

# Validar XML / validate XML
if command -v xmllint >/dev/null 2>&1; then
    for _x in "$stage/.config/labwc/rc.xml" "$stage/.config/labwc/menu.xml" "$stage"/.config/labwc/conf.d/*.xml; do
        [ -f "$_x" ] || continue
        xmllint --noout "$_x" || die "XML inválido / invalid XML: $_x"
    done
fi

# Temas y cachés / themes and caches
mkdir -p "$stage/.cache/wal" "$stage/.local/share/themes/sin-bordes/openbox-3"
[ -s "$cache_dir/wal/colors-foot.ini" ] ||
    printf '[colors]\nbackground=141417\nforeground=e6e6eb\n' > "$stage/.cache/wal/colors-foot.ini"

if [ -s "$cache_dir/wal/labwc-themerc" ]; then
    cp "$cache_dir/wal/labwc-themerc" "$stage/.cache/wal/labwc-themerc"
else
    cp "$stage/.config/labwc/themerc" "$stage/.cache/wal/labwc-themerc"
fi
ln -sfn "$cache_dir/wal/labwc-themerc" "$stage/.local/share/themes/sin-bordes/openbox-3/themerc"

_f="$stage/.config/fuzzel/fuzzel.ini"
if [ -s "$cache_dir/wal/colors-fuzzel.ini" ] && grep -q '^\[colors\]' "$cache_dir/wal/colors-fuzzel.ini"; then
    awk '/^\[colors\]/{exit} {print}' "$_f" > "$stage/fuzzel"
    sed -n '/^\[colors\]/,$p' "$cache_dir/wal/colors-fuzzel.ini" >> "$stage/fuzzel"
    mv "$stage/fuzzel" "$_f"
fi

# Estado inicial de la barra/fuente sin pisar el del usuario.
mkdir -p "$stage/.config/waybar"
[ -e "$home/.config/waybar/estado" ] ||
    printf '%s\n' larga > "$stage/.config/waybar/estado"
[ -e "$home/.config/waybar/fuente-estado" ] ||
    printf '%s\n' xanh > "$stage/.config/waybar/fuente-estado"

# =====================================================================
# Backup reversible / reversible backup
# =====================================================================
mkdir -p "$state"; chmod 700 "$state"
backup=$(mktemp -d "$state/$(date +%Y%m%d-%H%M%S).XXXXXX")
(cd "$stage" && find .config .local \( -type f -o -type l \) -print 2>/dev/null | LC_ALL=C sort) \
    > "$backup/manifest"

while IFS= read -r rel; do
    target="$home/$rel"
    if [ -f "$target" ] || [ -L "$target" ]; then
        mkdir -p "$backup/files/${rel%/*}"
        cp -pP "$target" "$backup/files/$rel"
    elif [ -e "$target" ]; then
        die "No puedo reemplazar $target: no es archivo ni enlace." \
            "Cannot replace $target: not a file or symlink."
    fi
done < "$backup/manifest"

log "Backup ID: ${backup##*/}"

dotbackup="$home/.dotfiles-backup-$(date +%Y%m%d-%H%M%S)"
[ ! -e "$dotbackup" ] || dotbackup="$dotbackup-$$"
mkdir -p "$dotbackup"
for rel in .config/cava .config/fontconfig .config/foot .config/fuzzel .config/labwc \
    .config/labwc-infinite .config/wal .config/waybar .config/xdg-desktop-portal \
    .local/bin .local/share/themes .local/share/poemwc .cache/wal; do
    [ -e "$home/$rel" ] || continue
    mkdir -p "$dotbackup/$(dirname "$rel")"
    cp -a "$home/$rel" "$dotbackup/$rel" 2>/dev/null ||
        cp -R "$home/$rel" "$dotbackup/$rel" 2>/dev/null ||
        warn "No se pudo respaldar / could not back up: $rel"
done
log "Respaldo previo / previous config: $dotbackup"

# Instalar archivos (mv atómico) / install files (atomic mv)
while IFS= read -r rel; do
    target="$home/$rel"
    mkdir -p "${target%/*}"
    tmp=$(mktemp -d "${target%/*}/.poemwc.XXXXXX")
    cp -pP "$stage/$rel" "$tmp/new"
    mv -f "$tmp/new" "$target"
    rmdir "$tmp"
done < "$backup/manifest"

rm -f "$config_dir/labwc/conf.d/workspaces.xml"

# Permisos explícitos / explicit permissions
chmod 755 "$bin_dir" 2>/dev/null || :
find "$bin_dir" -maxdepth 1 -type f -exec chmod 755 {} + 2>/dev/null || :
find "$config_dir/labwc" -maxdepth 2 -type f -name '*.sh' -exec chmod 755 {} + 2>/dev/null || :
chmod 644 "$data_dir/poemwc/poem.txt" 2>/dev/null || :
ensure_path

# Inicializar pywal y aplicar colores/fuentes
init_pywal
apply_pywal

mkdir -p "$home/Pictures/Wallpapers"
if command -v fc-cache >/dev/null 2>&1; then
    if [ "${fonts_changed:-no}" = yes ] || [ -d "$data_dir/fonts" ]; then
        fc-cache -f >/dev/null 2>&1 || warn 'fc-cache falló.' 'fc-cache failed.'
    fi
fi

# Recargar Waybar (reinicia una vez si la instancia no vigila el CSS)
if [ -n "${WAYLAND_DISPLAY:-}" ] && [ -x "$bin_dir/bar-reload" ]; then
    "$bin_dir/bar-reload" >/dev/null 2>&1 || :
fi

# Sistema al final / system at the end
if [ "$want_system" = yes ]; then
    setup_audio
    setup_brightness
    setup_bluetooth
    setup_network
fi

# Aviso claro si falta algo esencial / clear warning if something essential is missing
_missing=
for _c in labwc waybar foot fuzzel swaybg; do
    command -v "$_c" >/dev/null 2>&1 || _missing="$_missing $_c"
done
if [ -n "$_missing" ]; then
    warn "Faltan binarios esenciales:$_missing"
    case "$pm" in
        apk) warn 'Alpine: habilita community con: doas apk update && doas apk add labwc waybar foot fuzzel swaybg' \
                       'Alpine: enable community with: doas apk update && doas apk add labwc waybar foot fuzzel swaybg' ;;
        *) warn 'Revisa el gestor de paquetes o ejecuta install.sh sin --no-deps.' \
                'Check your package manager or run install.sh without --no-deps.' ;;
    esac
fi

summary
log '¡Listo! Cierra sesión y vuelve a entrar.' \
     'Done! Log out and back in.'

