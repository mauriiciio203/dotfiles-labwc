#!/bin/sh
# Poemwc remote bootstrap: clones/updates the repo and runs install.sh.
# Uso / usage:
#   curl -fsSL https://raw.githubusercontent.com/mauriiciio203/dotfiles-labwc/main/bootstrap.sh | sh
#   curl -fsSL ... | sh -s -- --check
set -u
(set -o pipefail) 2>/dev/null && set -o pipefail

repo_url="${DOTFILES_REPO:-https://github.com/mauriiciio203/dotfiles-labwc.git}"
dest="${DOTFILES_DIR:-$HOME/dotfiles-labwc}"
branch="${DOTFILES_BRANCH:-main}"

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
Uso: curl -fsSL .../bootstrap.sh | sh -s -- [opciones de install.sh]
     sh bootstrap.sh [opciones de install.sh]

Opciones propias:
  --check       Clona si hace falta y ejecuta install.sh --check
  --dry-run     Muestra el plan sin clonar ni instalar
  -h, --help    Muestra esta ayuda

El resto de opciones se pasan a install.sh:
  --full --no-deps --no-system --enable-network
  --with-infinite --without-infinite --restore ID --restore-net ID

Variables: DOTFILES_REPO, DOTFILES_DIR, DOTFILES_BRANCH
EOF
    else
        cat <<'EOF'
Usage: curl -fsSL .../bootstrap.sh | sh -s -- [install.sh options]
       sh bootstrap.sh [install.sh options]

Bootstrap options:
  --check       Clone if needed and run install.sh --check
  --dry-run     Print the plan without cloning or installing
  -h, --help    Show this help

All other options are passed to install.sh:
  --full --no-deps --no-system --enable-network
  --with-infinite --without-infinite --restore ID --restore-net ID

Variables: DOTFILES_REPO, DOTFILES_DIR, DOTFILES_BRANCH
EOF
    fi
}

[ "$(id -u)" -ne 0 ] || die 'No ejecutes bootstrap.sh como root.' 'Do not run bootstrap.sh as root.'

priv() {
    if [ "${dry:-no}" = yes ]; then
        printf '  [dry] root: %s\n' "$*"
        return 0
    fi
    if [ "$(id -u)" -eq 0 ]; then "$@"; return $?; fi
    if command -v sudo >/dev/null 2>&1; then sudo "$@"; return $?; fi
    if command -v doas >/dev/null 2>&1; then doas "$@"; return $?; fi
    if command -v su >/dev/null 2>&1; then
        _cmd=
        for _a in "$@"; do
            _esc=$(printf '%s' "$_a" | sed "s/'/'\\\\''/g")
            _cmd="$_cmd '$_esc'"
        done
        su -c "$_cmd" root
        return $?
    fi
    warn 'No hay sudo, doas ni su.' 'No sudo, doas or su available.'
    return 1
}

detect_pm() {
    pm=unknown
    for _c in pacman xbps-install apk apt-get zypper emerge cave pkg pkg_add pkgin nix; do
        if command -v "$_c" >/dev/null 2>&1; then
            case "$_c" in
                pacman) pm=pacman ;;
                xbps-install) pm=xbps ;;
                apk) pm=apk ;;
                apt-get) pm=apt ;;
                zypper) pm=zypper ;;
                emerge) pm=emerge ;;
                cave) pm=cave ;;
                pkg) pm=pkg ;;
                pkg_add) pm=pkg_add ;;
                pkgin) pm=pkgin ;;
                nix) pm=nix ;;
            esac
            break
        fi
    done
}

pkg_install() {
    [ "$#" -gt 0 ] || return 0
    case "$pm" in
        pacman)  priv pacman -S --needed --noconfirm "$@" ;;
        xbps)    priv xbps-install -Sy "$@" ;;
        apk)     priv apk add "$@" ;;
        apt)     priv env DEBIAN_FRONTEND=noninteractive apt-get install -y "$@" ;;
        zypper)  priv zypper --non-interactive install "$@" ;;
        emerge)  priv emerge --noreplace "$@" ;;
        cave)    priv cave resolve -x "$@" ;;
        pkg)     priv pkg install -y "$@" ;;
        pkg_add) priv pkg_add -I "$@" ;;
        pkgin)   priv pkgin -y install "$@" ;;
        *)       return 1 ;;
    esac
}

ensure_tools() {
    need=
    command -v git >/dev/null 2>&1 || need="$need git"
    command -v curl >/dev/null 2>&1 || need="$need curl"
    if [ ! -f /etc/ssl/certs/ca-certificates.crt ] &&
       [ ! -f /etc/ssl/cert.pem ] &&
       [ ! -f /etc/pki/tls/certs/ca-bundle.crt ] &&
       [ ! -f /usr/local/etc/ssl/cert.pem ] &&
       [ ! -f /usr/local/share/certs/ca-root-nss.crt ]; then
        case "$pm" in
            emerge|cave) need="$need app-misc/ca-certificates" ;;
            pkg) need="$need ca_root_nss" ;;
            pkgin) need="$need mozilla-rootcerts" ;;
            *) need="$need ca-certificates" ;;
        esac
    fi
    [ -n "$need" ] || return 0

    if [ "$pm" = nix ]; then
        log 'Instalando herramientas con Nix / installing tools with Nix...'
        _nix_install() {
            if command -v nix >/dev/null 2>&1; then
                nix profile install "nixpkgs#$1" >/dev/null 2>&1
            elif command -v nix-env >/dev/null 2>&1; then
                nix-env -iA "nixpkgs.$1" >/dev/null 2>&1
            else
                return 1
            fi
        }
        case " $need " in
            *" git "*) _nix_install git || warn 'No se pudo instalar git con Nix.' 'Could not install git with Nix.' ;;
        esac
        case " $need " in
            *" curl "*) _nix_install curl || warn 'No se pudo instalar curl con Nix.' 'Could not install curl with Nix.' ;;
        esac
        case " $need " in
            *" ca-certificates "*) _nix_install cacert || warn 'No se pudo instalar cacert con Nix.' 'Could not install cacert with Nix.' ;;
        esac
        return 0
    fi

    [ "$pm" != unknown ] ||
        die 'Gestor de paquetes no soportado. Instala git y curl manualmente.' \
            'Unsupported package manager. Install git and curl manually.'
    case "$pm" in
        pacman) priv pacman -Sy --noconfirm ;;
        xbps)   priv xbps-install -Sy ;;
        apk)    priv apk update ;;
        apt)    priv env DEBIAN_FRONTEND=noninteractive apt-get update ;;
        zypper) priv zypper --non-interactive refresh ;;
    esac
    log "Instalando herramientas base / installing base tools:$need"
    # shellcheck disable=SC2086
    pkg_install $need || warn 'No se pudieron instalar todas las herramientas.' \
                                'Could not install all base tools.'
}

same_repo() {
    [ -n "${1:-}" ] || return 1
    [ "$1" = "$repo_url" ] && return 0
    case "$1" in
        *mauriiciio203/dotfiles-labwc|*mauriiciio203/dotfiles-labwc.git) return 0 ;;
        *) return 1 ;;
    esac
}

dry=no
check=no
install_args=
for _arg in "$@"; do
    case "$_arg" in
        --dry-run) dry=yes ;;
        --check) check=yes ;;
        -h|--help) usage; exit 0 ;;
        *) install_args="$install_args $_arg" ;;
    esac
done

detect_pm
if [ "$dry" = yes ]; then
    log 'Simulación / dry run (sin cambios)' 'Dry run (no changes)'
    printf '  repo=%s\n  dest=%s\n  branch=%s\n  pm=%s\n' "$repo_url" "$dest" "$branch" "$pm"
    printf '  git=%s curl=%s\n' "$(command -v git 2>/dev/null || echo missing)" \
        "$(command -v curl 2>/dev/null || echo missing)"
    log 'Se clonaría/actualizaría el repo y se ejecutaría install.sh.' \
         'The repo would be cloned/updated and install.sh would run.'
    exit 0
fi

# Si ya estamos dentro del repo, no lo sobrescribimos. Tampoco actualizamos
# durante --check si ya hay una copia utilizable: la comprobación no modifica.
skip_update=no
if [ -f "$PWD/install.sh" ] && [ -d "$PWD/.git" ] &&
   same_repo "$(git -C "$PWD" remote get-url origin 2>/dev/null || :)"; then
    dest=$PWD
    skip_update=yes
elif [ "$check" = yes ] && [ -f "$dest/install.sh" ] && [ -d "$dest/.git" ] &&
     same_repo "$(git -C "$dest" remote get-url origin 2>/dev/null || :)"; then
    skip_update=yes
fi

if [ "$check" = no ]; then
    ensure_tools
elif [ ! -f "$dest/install.sh" ]; then
    # En modo comprobación no instalamos nada: solo avisamos si falta lo básico.
    command -v git >/dev/null 2>&1 && command -v curl >/dev/null 2>&1 ||
        die 'Para --check necesitas git y curl instalados.' \
            '--check requires git and curl to be installed.'
fi

if [ "$skip_update" = no ]; then
    if [ -d "$dest/.git" ]; then
        remote=$(git -C "$dest" remote get-url origin 2>/dev/null || :)
        if ! same_repo "$remote"; then
            backup="$dest.bak.$(date +%Y%m%d-%H%M%S)"
            warn "El repo existente apunta a '$remote'; moviéndolo a $backup" \
                 "Existing repo points to '$remote'; moving it to $backup"
            mv "$dest" "$backup"
            log "Clonando / cloning $repo_url en $dest..."
            git clone --depth 1 --branch "$branch" "$repo_url" "$dest" ||
                die 'No se pudo clonar el repositorio.' 'Could not clone the repository.'
        elif [ -n "$(git -C "$dest" status --porcelain 2>/dev/null || :)" ]; then
            warn "Hay cambios locales en $dest; se usa la copia actual." \
                 "Local changes in $dest; using the current checkout."
        else
            log "Actualizando / updating $dest ($branch)..."
            git -C "$dest" fetch --depth 1 origin "$branch" ||
                die 'No se pudo actualizar el repositorio.' 'Could not update the repository.'
            git -C "$dest" checkout -B "$branch" "origin/$branch" >/dev/null 2>&1 ||
                die 'No se pudo cambiar a la rama actualizada.' 'Could not switch to the updated branch.'
        fi
    elif [ -e "$dest" ]; then
        backup="$dest.bak.$(date +%Y%m%d-%H%M%S)"
        warn "$dest existe y no es un repo git; moviéndolo a $backup" \
             "$dest exists and is not a git repo; moving it to $backup"
        mv "$dest" "$backup"
        log "Clonando / cloning $repo_url en $dest..."
        git clone --depth 1 --branch "$branch" "$repo_url" "$dest" ||
            die 'No se pudo clonar el repositorio.' 'Could not clone the repository.'
    else
        log "Clonando / cloning $repo_url en $dest..."
        git clone --depth 1 --branch "$branch" "$repo_url" "$dest" ||
            die 'No se pudo clonar el repositorio.' 'Could not clone the repository.'
    fi
fi

[ -f "$dest/install.sh" ] || die "No se encontró / not found: $dest/install.sh"
[ "$check" = yes ] || chmod +x "$dest/install.sh" "$dest/bootstrap.sh" 2>/dev/null || :

cd "$dest" || die "No se pudo entrar en / could not enter: $dest"

if [ "$check" = yes ]; then
    log 'Ejecutando comprobaciones / running checks...'
    exec sh ./install.sh --check
fi

log 'Ejecutando install.sh / running install.sh...'
# shellcheck disable=SC2086
if ( : </dev/tty ) 2>/dev/null; then
    exec sh ./install.sh $install_args </dev/tty
else
    exec sh ./install.sh $install_args
fi
