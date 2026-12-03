#!/bin/sh
# Instalador remoto de un solo comando para dotfiles-labwc.
# Uso: curl -fsSL https://raw.githubusercontent.com/mauriiciio203/dotfiles-labwc/main/bootstrap.sh | bash
set -eu

repo_url="${DOTFILES_REPO:-https://github.com/mauriiciio203/dotfiles-labwc.git}"
dest="${DOTFILES_DIR:-$HOME/dotfiles-labwc}"
branch="${DOTFILES_BRANCH:-main}"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || die 'No ejecutes bootstrap.sh como root.'

priv() {
    command -v doas >/dev/null 2>&1 && { doas "$@"; return; }
    command -v sudo >/dev/null 2>&1 && { sudo "$@"; return; }
    warn "Falta doas/sudo para: $*"; return 1
}

have_priv() {
    command -v doas >/dev/null 2>&1 || command -v sudo >/dev/null 2>&1
}

same_repo() {
    [ -n "${1:-}" ] || return 1
    [ "$1" = "$repo_url" ] && return 0
    case "$1" in
        *mauriiciio203/dotfiles-labwc|*mauriiciio203/dotfiles-labwc.git) return 0;;
        *) return 1;;
    esac
}

detect_pm() {
    if command -v pacman >/dev/null 2>&1; then
        pm=arch
    elif command -v xbps-install >/dev/null 2>&1; then
        pm=void
    elif command -v apk >/dev/null 2>&1; then
        pm=alpine
    elif command -v nix-env >/dev/null 2>&1 || command -v nix >/dev/null 2>&1; then
        pm=nix
    else
        pm=unknown
    fi
}

ensure_tools() {
    need_git=no
    need_cert=no
    command -v git >/dev/null 2>&1 || need_git=yes
    [ -f /etc/ssl/certs/ca-certificates.crt ] || [ -f /etc/ssl/cert.pem ] || need_cert=yes
    [ "$need_git" = yes ] || [ "$need_cert" = yes ] || return 0

    case "$pm" in
    arch)
        have_priv || die 'Se necesita sudo/doas para instalar git y ca-certificates.'
        log 'Instalando git y ca-certificates (pacman)...'
        priv pacman -Sy --needed --noconfirm git ca-certificates || die 'No se pudieron instalar git/ca-certificates.'
        ;;
    void)
        have_priv || die 'Se necesita sudo/doas para instalar git y ca-certificates.'
        log 'Instalando git y ca-certificates (xbps)...'
        priv xbps-install -Sy git ca-certificates || die 'No se pudieron instalar git/ca-certificates.'
        ;;
    alpine)
        have_priv || die 'Se necesita sudo/doas para instalar git y ca-certificates.'
        log 'Instalando git y ca-certificates (apk)...'
        priv apk update || warn 'apk update falló'
        priv apk add git ca-certificates || die 'No se pudieron instalar git/ca-certificates.'
        ;;
    nix)
        log 'Instalando herramientas con Nix (perfil de usuario)...'
        if command -v nix-env >/dev/null 2>&1; then
            if [ "$need_git" = yes ]; then
                nix-env -iA nixos.git >/dev/null 2>&1 ||
                    nix-env -iA nixpkgs.git >/dev/null 2>&1 ||
                    die 'No se pudo instalar git con nix-env. Añádelo a configuration.nix.'
            fi
            if [ "$need_cert" = yes ]; then
                nix-env -iA nixos.cacert >/dev/null 2>&1 ||
                    nix-env -iA nixpkgs.cacert >/dev/null 2>&1 ||
                    die 'No se pudo instalar cacert con nix-env. Añádelo a configuration.nix.'
            fi
        else
            if [ "$need_git" = yes ]; then
                nix profile install nixpkgs#git >/dev/null 2>&1 ||
                    die 'No se pudo instalar git con nix profile. Añádelo a configuration.nix.'
            fi
            if [ "$need_cert" = yes ]; then
                nix profile install nixpkgs#cacert >/dev/null 2>&1 ||
                    die 'No se pudo instalar cacert con nix profile. Añádelo a configuration.nix.'
            fi
        fi
        ;;
    *)
        die 'Gestor de paquetes no soportado. Instala git y ca-certificates manualmente.'
        ;;
    esac
}

# Si ya estamos dentro del repo, no lo sobrescribimos.
skip_update=no
if [ -f "$PWD/install.sh" ] && [ -d "$PWD/.git" ] &&
   same_repo "$(git -C "$PWD" remote get-url origin 2>/dev/null || :)"; then
    dest=$PWD
    skip_update=yes
fi

detect_pm
ensure_tools

if [ "$skip_update" = no ]; then
    if [ -d "$dest/.git" ]; then
        remote=$(git -C "$dest" remote get-url origin 2>/dev/null || :)
        if ! same_repo "$remote"; then
            backup="$dest.bak.$(date +%Y%m%d-%H%M%S)"
            warn "El repo existente apunta a '$remote'; moviéndolo a $backup"
            mv "$dest" "$backup"
            log "Clonando $repo_url en $dest..."
            git clone --depth 1 --branch "$branch" "$repo_url" "$dest" || die 'No se pudo clonar el repositorio.'
        else
            log "Actualizando $dest (rama $branch)..."
            git -C "$dest" -c user.name=dotfiles -c user.email=dotfiles@localhost \
                stash push -u -m "bootstrap $(date +%Y%m%d-%H%M%S)" >/dev/null 2>&1 ||
                warn 'No se pudieron guardar cambios locales; se continúa con la actualización.'
            git -C "$dest" fetch --depth 1 origin "$branch" || die 'No se pudo actualizar el repositorio.'
            git -C "$dest" checkout -B "$branch" "origin/$branch" >/dev/null 2>&1 ||
                die 'No se pudo cambiar a la rama actualizada.'
        fi
    elif [ -e "$dest" ]; then
        backup="$dest.bak.$(date +%Y%m%d-%H%M%S)"
        warn "$dest existe y no es un repo git; moviéndolo a $backup"
        mv "$dest" "$backup"
        log "Clonando $repo_url en $dest..."
        git clone --depth 1 --branch "$branch" "$repo_url" "$dest" || die 'No se pudo clonar el repositorio.'
    else
        log "Clonando $repo_url en $dest..."
        git clone --depth 1 --branch "$branch" "$repo_url" "$dest" || die 'No se pudo clonar el repositorio.'
    fi
fi

[ -f "$dest/install.sh" ] || die "No se encontró $dest/install.sh"
chmod +x "$dest/install.sh" "$dest/bootstrap.sh" 2>/dev/null || :

cd "$dest"
log 'Ejecutando install.sh...'
if ( : </dev/tty ) 2>/dev/null; then
    exec sh ./install.sh </dev/tty
else
    exec sh ./install.sh
fi
