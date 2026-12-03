# Poemwc — Dotfiles para Labwc (Alpine, Arch, Void, NixOS)

Configuración ligera y minimalista basada en el compositor **Labwc** para Wayland. Diseñada para **Alpine Linux** y compatible con **Arch Linux**, **Void Linux** y **NixOS**. Incluye `waybar`, `fuzzel`, `foot`, `swaybg`, `pywal`, tematización cuadrada con marco fino sin barra de título y soporte para **Infinite Desktop** (`labwc-infinite`).

---

## ⚡ Instalación rápida (un solo comando)

```sh
curl -fsSL https://raw.githubusercontent.com/mauriiciio203/dotfiles-labwc/main/bootstrap.sh | bash
```

`bootstrap.sh` detecta el gestor de paquetes, instala `git` y `ca-certificates` si faltan, clona o actualiza `~/dotfiles-labwc` y lanza `install.sh` de forma interactiva (`</dev/tty`).

| Distro | Automatiza |
|--------|------------|
| **Arch** | `pacman -Sy`, paquetes oficiales, `yay-bin` si falta, AUR (`python-pywal`, `eb-garamond`), `NetworkManager`, `polkit` y unidades de usuario PipeWire/WirePlumber. |
| **Void** | `xbps-install -Su`, paquetes oficiales (`pywal`, `seatd`, etc.), `dbus`/`seatd` en runit y `NetworkManager` sin cortar la conexión si detecta `dhcpcd`/`wpa_supplicant`. |
| **Alpine** | Habilita `community`, `apk update`, paquetes oficiales, compila `cava` si falta y configura `dbus`, `seatd` y `NetworkManager` con OpenRC. |
| **NixOS** | Solo copia dotfiles y compila `labwc-infinite`; paquetes y servicios se declaran en `configuration.nix` (ver abajo). |

---

## 🚀 Características

| Componente | Descripción |
|------------|-------------|
| **Labwc** | Compositor rápido estilo Openbox con detección automática de `$USER` y `$HOME` |
| **Infinite Desktop** | Demonio en Rust que lee `/dev/input` y envía teclas virtuales `F13–F32` para desplazar ventanas con inercia |
| **Centrar ventana** | `Super + V` — coloca la ventana activa en el centro de la pantalla |
| **Waybar Dual** | `Super + B` — Selector interactivo (fuzzel): **Barra pequeña**, **Barra larga** u **Ocultar**. Estado persistente en `~/.config/waybar/estado` |
| **Selector de fuentes** | `Super + Shift + B` — Cambia tipografía en foot, fuzzel, waybar y fontconfig. Detecta Xanh Mono (Italic), EB Garamond, JetBrains Mono |
| **Fuzzel** | Lanzador y menús contextuales rápido, sincronizado con pywal |
| **Foot** | Terminal Wayland rápida con colores dinámicos |
| **Swaybg + Pywal** | `Super + W` — Gestor de fondos con paleta automática. Recolorea foot abierto y restaura al iniciar sesión |
| **Menú de energía** | `Super + M` — Apagar, reiniciar, cerrar sesión (loginctl, sudo, doas) |

---

## 📦 Dependencias

### Core (todas las distros)
- **Wayland/Barra**: `labwc`, `waybar`, `foot`, `fuzzel`, `swaybg`
- **Infinite Desktop**: `rust`, `cargo`, compilador C (`build-base`/`base-devel`/`gcc`), grupo `input`
- **Tematización**: `pywal` (`python-pywal` en Arch/AUR, `pywal` en Void, pip en Alpine), `imagemagick`, `fzf`, `chafa`, `psmisc`, `fontconfig`, `libnotify`, `python3`, `python3-pip`
- **Audio/Capturas**: `pipewire`, `pipewire-pulse`/`alsa-pipewire`, `pipewire-audio` (Arch), `pipewire-alsa`, `wireplumber` (`wpctl`), `alsa-utils`, `realtime-privileges` (Arch, grupo `realtime`), `grim`, `slurp`
- **Sistema/Portales**: `xdg-desktop-portal`, `xdg-desktop-portal-wlr`, `dbus`, `dbus-x11`, `networkmanager`/`networkmanager-tui`, `seatd` o `elogind`, `polkit` (Arch)
- **Utilidades**: `htop`, `cava`, `pfetch`/`pfetch-rs`, `fastfetch`, `git`, `curl`, `ca-certificates`, `iproute2` (`ip`), `util-linux` (`flock`), `procps-ng` (`pgrep`), `ydotool` (Arch, opcional)
- **Fuentes**: `JetBrains Mono` (paquete o descarga), `EB Garamond` (paquete/AUR o descarga), `Xanh Mono` (descarga desde Google Fonts)

---

## 🏔️ Alpine Linux

```sh
doas apk update
doas apk add \
  labwc waybar foot fuzzel swaybg \
  imagemagick fzf chafa psmisc fontconfig libnotify python3 py3-pip \
  pipewire wireplumber pipewire-pulse pipewire-alsa alsa-utils \
  grim slurp \
  xdg-desktop-portal xdg-desktop-portal-wlr dbus dbus-x11 \
  networkmanager networkmanager-tui networkmanager-openrc dbus-openrc \
  seatd seatd-openrc util-linux procps-ng libxml2-utils iproute2 \
  htop fastfetch font-jetbrains-mono font-eb-garamond \
  git curl ca-certificates cargo rust build-base
```

```sh
doas addgroup "$USER" audio
doas addgroup "$USER" video
doas addgroup "$USER" input
doas addgroup "$USER" seat
```

> Alpine: `pipewire-pulse` y `pipewire-alsa` son paquetes separados. El autostart de Labwc arranca PipeWire, WirePlumber y PipeWire-Pulse dentro de la sesión de usuario.

```sh
python3 -m pip install --user --break-system-packages pywal
```

```sh
curl -fL "https://raw.githubusercontent.com/dylanaraps/pfetch/master/pfetch" -o /tmp/pfetch
chmod +x /tmp/pfetch
doas mv /tmp/pfetch /usr/local/bin/pfetch
```

```sh
doas apk add cmake fftw-dev alsa-lib-dev pulseaudio-dev pipewire-dev iniparser-dev ncurses-dev autoconf automake libtool pkgconf
git clone https://github.com/karlstav/cava.git /tmp/cava
cd /tmp/cava && ./autogen.sh && ./configure && make -j"$(nproc 2>/dev/null || echo 2)" && doas make install
cd - && rm -rf /tmp/cava

mkdir -p "$HOME/.config/cava"
cat << 'EOF' > "$HOME/.config/cava/config"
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
EOF
```

```sh
mkdir -p "$HOME/.local/share/fonts"
curl -fL "https://github.com/google/fonts/raw/main/ofl/xanhmono/XanhMono-Regular.ttf" -o "$HOME/.local/share/fonts/XanhMono-Regular.ttf"
curl -fL "https://github.com/google/fonts/raw/main/ofl/xanhmono/XanhMono-Italic.ttf" -o "$HOME/.local/share/fonts/XanhMono-Italic.ttf"
fc-cache -fv
```

```sh
doas rc-update add dbus default
doas rc-update add seatd default
doas rc-update add networkmanager default
doas rc-service dbus start
doas rc-service seatd start
doas rc-service networkmanager start
```

---

## 🏹 Arch Linux

```sh
sudo pacman -S --needed \
  labwc waybar foot fuzzel swaybg \
  fzf chafa imagemagick psmisc fontconfig libnotify python python-pip \
  pipewire pipewire-audio pipewire-pulse pipewire-alsa wireplumber alsa-utils \
  grim slurp \
  xdg-desktop-portal xdg-desktop-portal-wlr dbus \
  networkmanager polkit htop cava fastfetch pfetch-rs ydotool realtime-privileges \
  util-linux procps-ng iproute2 libxml2 \
  ttf-jetbrains-mono git curl ca-certificates \
  rust base-devel
```

```sh
sudo usermod -aG input,realtime "$USER"
```

```sh
sudo systemctl enable --now NetworkManager
sudo systemctl start polkit
systemctl --user enable --now pipewire.socket pipewire-pulse.socket wireplumber.service
```

```sh
if ! command -v yay >/dev/null 2>&1 && ! command -v paru >/dev/null 2>&1; then
  sudo pacman -S --needed git base-devel
  git clone https://aur.archlinux.org/yay-bin.git /tmp/yay-bin
  cd /tmp/yay-bin && makepkg -si && cd - && rm -rf /tmp/yay-bin
fi
yay -S --needed python-pywal eb-garamond
```

> **Fuentes**: `ttf-jetbrains-mono` viene de los repos oficiales; `eb-garamond` de AUR. `Xanh Mono` no está empaquetada y `install.sh` la descarga desde Google Fonts si falta.

> **Nota**: El menú de energía detecta `loginctl`, `sudo` o `doas` automáticamente. En Arch los portales están en `/usr/lib/` (no `/usr/libexec/`).

---

## 🌀 Void Linux

```sh
sudo xbps-install -S \
  labwc Waybar foot fuzzel swaybg \
  ImageMagick fzf chafa psmisc fontconfig libnotify python3 python3-pip \
  pipewire wireplumber alsa-pipewire alsa-utils \
  grim slurp \
  xdg-desktop-portal xdg-desktop-portal-wlr dbus dbus-x11 \
  NetworkManager seatd htop cava pfetch fastfetch pywal \
  util-linux procps-ng iproute2 libxml2 git curl ca-certificates \
  rust cargo base-devel
```

```sh
sudo usermod -aG audio,video,input,seat "$USER"
sudo mkdir -p /etc/alsa/conf.d
sudo ln -sf /usr/share/alsa/alsa.conf.d/50-pipewire.conf /etc/alsa/conf.d/
sudo ln -sf /usr/share/alsa/alsa.conf.d/99-pipewire-default.conf /etc/alsa/conf.d/
```

> Void: el paquete `pipewire` ya incluye `pipewire-pulse`; `alsa-pipewire` aporta la compatibilidad ALSA. El autostart de Labwc inicia PipeWire y WirePlumber en la sesión de usuario.

> `install.sh` descarga `JetBrains Mono`, `EB Garamond` y `Xanh Mono` en `~/.local/share/fonts` si no están disponibles.

```sh
sudo ln -sf /etc/sv/dbus /var/service/
sudo ln -sf /etc/sv/seatd /var/service/
sudo ln -sf /etc/sv/NetworkManager /var/service/
```

> Si usas `dhcpcd` o `wpa_supplicant` en `/var/service/`, no actives `NetworkManager` a la vez: retira esos enlaces primero para evitar conflictos.

---

## ❄️ NixOS

Agrega a `/etc/nixos/configuration.nix`:

```nix
{ pkgs, ... }:
{
  # Grupos de usuario (incluye "input" para labwc-infinite)
  # users.users.<tu-usuario>.extraGroups = [ "wheel" "networkmanager" "audio" "video" "input" ];

  networking.networkmanager.enable = true;
  services.dbus.enable = true;
  security.rtkit.enable = true;

  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    wireplumber.enable = true;
  };

  xdg.portal = { enable = true; wlr.enable = true; };

  environment.systemPackages = with pkgs; [
    labwc waybar foot fuzzel swaybg
    pywal imagemagick fzf chafa psmisc fontconfig libnotify python3
    grim slurp htop cava pfetch-rs fastfetch alsa-utils ydotool
    rustc cargo gcc git curl
  ];

  fonts.packages = with pkgs; [ jetbrains-mono eb-garamond ];
}
```

> Nixpkgs no empaqueta `Xanh Mono`; `install.sh` la descarga en `~/.local/share/fonts` si falta.

```sh
sudo nixos-rebuild switch
```

---

## ⚡ Instalación automática (recomendada)

```sh
curl -fsSL https://raw.githubusercontent.com/mauriiciio203/dotfiles-labwc/main/bootstrap.sh | bash
```

También puedes hacerlo manualmente:

```sh
git clone https://github.com/mauriiciio203/dotfiles-labwc.git
cd dotfiles-labwc
sh install.sh
```

### Qué hace `install.sh` (modo completo, por defecto)

1. **Detecta la distro** (Alpine, Arch, Void; en NixOS solo instala dotfiles)
2. **Respaldar red** en `~/.local/state/poemwc/network/ID` (NetworkManager, wpa_supplicant, interfaces, resolv.conf, estado de interfaces)
3. **Instala dependencias** (paquetes oficiales, AUR en Arch con `yay-bin` automático, pywal, pfetch, cava y fuentes que falten)
4. **Instala dotfiles** con respaldo fechado en `~/.dotfiles-backup-YYYYMMDD-HHMMSS`, `chmod +x` en `~/.local/bin`, e inicializa pywal con un wallpaper por defecto para que Waybar/foot/fuzzel tengan color desde el primer inicio
5. **Compila `labwc-infinite`** si Cargo está disponible (sin escribir `target/` dentro del repo)
6. **Configura sistema** (grupos audio/video/input/seat, D-Bus/audio, `seatd` o `elogind`, `NetworkManager` y `polkit`; red **al final** para no cortar conexión)

### Gestión de red (segura)
- Si NetworkManager ya está activo → **no se toca**
- Si no hay conexión → lo habilita e inicia
- Si hay conexión con otro gestor → **no activa NetworkManager** y te muestra el comando exacto para hacerlo luego (o usa `--enable-network`)
- Rollback: `sh install.sh --restore-net ID`

### Opciones
| Opción | Efecto |
|--------|--------|
| `--full` | Instalación completa (default) |
| `--no-deps` | No instala paquetes |
| `--no-system` | No toca grupos ni servicios |
| `--enable-network` | Fuerza activar NetworkManager |
| `--without-infinite` | Solo dotfiles, sin labwc-infinite |
| `--with-infinite` | Solo dotfiles + labwc-infinite |
| `--restore ID` | Restaura dotfiles de backup ID |
| `--restore-net ID` | Restaura configuración de red de backup ID |

> El instalador pide `doas`/`sudo` solo para paquetes, grupos y servicios. **No lo ejecutes como root**.

---

## 🔧 Instalación solo dotfiles + Infinite Desktop

Requiere: Labwc ≥ 0.9.2, Cargo/Rust ≥ 1.75, enlazador C.

```sh
git clone https://github.com/mauriiciio203/dotfiles-labwc.git
cd dotfiles-labwc
cargo test --locked --manifest-path labwc-infinite/Cargo.toml
sh install.sh --with-infinite
```

> **Recomendado**: Reiniciar sesión tras la instalación (audio, etc.). No es obligatorio.

---

## ⌨️ Atajos de teclado

| Atajo | Acción |
|-------|--------|
| `Super` + clic izq. + arrastrar | Mover ventana |
| `Super` + clic der. + arrastrar | Redimensionar ventana |
| `Super` + tres dedos | Desplazar ventanas flotantes del escritorio actual |
| `Super` + `J` | Alternar modo infinito (activo: 3 dedos sin Super o arrastrar fondo vacío) |
| `Super` + `H` | Deshacer desplazamiento acumulado (mismo escritorio) |
| `Super` + `V` | Centrar ventana activa |
| `Super` + `Enter` / `D` / `W` | Foot / Fuzzel / Fondos |
| `Super` + `B` / `Shift+B` | Perfil Waybar / Selector de fuente |
| `Super` + `M` / `N` | Energía / Red (nmtui) |

**Notas**:
- Marcos de 2 px solo en ventanas normales de Labwc (no pestañas internas ni fullscreen)
- El demonio no captura dispositivos; permisos de lectura en `/dev/input` permiten eventos de bajo nivel (incl. teclado) — úsalo solo en cuenta de confianza
- Touchpads con 3 contactos compatibles soportan el gesto; scroll de 2 dedos queda a cargo de las apps
- Estado del demonio: `~/.local/bin/labwc-infinite ctl status` — Log: `$XDG_RUNTIME_DIR/labwc-infinite.log`

---

## 🔄 Restaurar configuración anterior

```sh
# Listar backups disponibles
ls ~/.local/state/poemwc/backups/

# Restaurar dotfiles
sh install.sh --restore 20250115-143022.abc123

# Restaurar red
sh install.sh --restore-net 20250115-143022.abc123
```

---

## 📁 Estructura del repositorio

```
dotfiles-labwc/
├── .config/
│   ├── cava/              # Config visualizador de audio
│   ├── foot/              # Terminal
│   ├── fuzzel/            # Lanzador/menús
│   ├── labwc/             # Compositor (rc.xml, menu.xml, autostart, scripts)
│   ├── waybar/            # Barra (base, colors, font, style, modules, larga/, pequena/)
│   ├── wal/               # Templates pywal
│   └── ...
├── .local/bin/            # Scripts (bar-selector, fuente-selector, wal-waybar, poem-process, etc.)
├── labwc-infinite/        # Demonio Infinite Desktop (Rust)
├── bootstrap.sh           # Instalador remoto de un solo comando
├── install.sh             # Instalador principal
└── readme.md              # Este archivo
```

Los respaldos legibles de la configuración previa quedan en `~/.dotfiles-backup-YYYYMMDD-HHMMSS/`; los respaldos reversibles para `--restore` quedan en `~/.local/state/poemwc/backups/`.

---

## 📄 Licencia

MIT — Libre para usar, modificar y distribuir.