# Poemwc — Dotfiles para Labwc (multidistribución)

Configuración ligera y minimalista basada en **Labwc** para Wayland. Incluye `waybar`, `fuzzel`, `foot`, `swaybg`, `pywal`, tematización cuadrada con marco fino sin barra de título y **Infinite Desktop** (`labwc-infinite`).

El diseño, los colores, los bordes, los huecos y la disposición de Waybar se mantienen intactos. El instalador solo añade lo necesario para que el conjunto funcione en más distribuciones y para que cambiar el fondo no mueva las ventanas flotantes.

---

## ⚡ Instalación rápida

```sh
# Comprobar sin instalar nada
curl -fsSL https://raw.githubusercontent.com/mauriiciio203/dotfiles-labwc/main/bootstrap.sh | sh -s -- --check

# Instalación completa
curl -fsSL https://raw.githubusercontent.com/mauriiciio203/dotfiles-labwc/main/bootstrap.sh | sh
```

También puedes clonar el repositorio:

```sh
git clone https://github.com/mauriiciio203/dotfiles-labwc.git
cd dotfiles-labwc
sh install.sh
```

`bootstrap.sh` detecta el gestor de paquetes, instala `git`/`curl`/certificados si faltan, clona o actualiza `~/dotfiles-labwc` y ejecuta `install.sh`. Los mensajes del instalador se muestran en español o inglés según `LANG`, `LC_ALL` o `LC_MESSAGES`.

### Opciones del instalador

| Opción | Efecto |
|--------|--------|
| `--full` | Instalación completa (por defecto) |
| `--no-deps` | No instala paquetes ni fuentes |
| `--no-system` | No toca grupos, servicios ni reglas udev |
| `--enable-network` | Fuerza el arranque de NetworkManager |
| `--with-infinite` | Solo dotfiles + `labwc-infinite` |
| `--without-infinite` | Solo dotfiles, sin `labwc-infinite` |
| `--dry-run` | Muestra el plan sin cambiar nada |
| `--check` | Comprueba scripts, XML y Rust sin instalar |
| `--restore ID` | Restaura los dotfiles de un backup |
| `--restore-net ID` | Restaura la configuración de red de un backup |
| `-h`, `--help` | Ayuda |

El instalador **no debe ejecutarse como root**. Pide `sudo`, `doas` o `su` solo cuando necesita paquetes, grupos, servicios o reglas udev.

---

## 🚀 Características

| Componente | Descripción |
|------------|-------------|
| **Labwc** | Compositor rápido estilo Openbox con detección automática de `$USER` y `$HOME` |
| **Infinite Desktop** | Demonio en Rust que lee `/dev/input` y envía teclas virtuales `F13–F32` para desplazar ventanas con inercia |
| **Reset + mosaico** | `Super + Shift + V` — vuelve al origen, deshace maximizados/acoplados y acomoda **todas** las ventanas del escritorio actual en tiling dinámico |
| **Centrar ventana** | `Super + V` — coloca la ventana activa en el centro de la pantalla |
| **Waybar dual** | `Super + B` — selector interactivo (fuzzel): barra pequeña, barra larga u ocultar. Estado persistente en `~/.config/waybar/estado` |
| **Selector de fuentes** | `Super + Shift + B` — alterna entre **Xanh Mono Italic** y **EB Garamond**; solo aparecen las fuentes instaladas |
| **Fuzzel** | Lanzador y menús contextuales rápido, sincronizado con pywal |
| **Foot** | Terminal Wayland rápida con colores dinámicos |
| **Swaybg + Pywal** | `Super + W` — gestor de fondos con paleta automática. Recolorea foot abierto y restaura al iniciar sesión |
| **Menú de red** | `Super + N` — estado, escaneo/conexión Wi-Fi, `nmtui`, diagnóstico y reinicio seguro de NetworkManager |
| **Menú Bluetooth** | `Super + Shift + N` — conectados primero, escanear, emparejar, conectar/desconectar y diagnóstico |
| **Brillo** | Teclas `XF86MonBrightnessUp`/`Down`; usa `brightnessctl`, `light`, `backlight`, `wsconsctl` o sysfs |
| **Menú de energía** | `Super + M` — apagar, reiniciar, cerrar sesión (loginctl, sudo, doas) |

### Cambio de fondo sin mover ventanas

Al cambiar el fondo, `wal-waybar` ya no reinicia Waybar: `bar-reload` envía `SIGUSR2` al proceso vivo para recargar la barra. Reiniciar Waybar libera y vuelve a crear su zona exclusiva, lo que hace que Labwc reajuste las ventanas flotantes; la recarga por señal evita ese salto. Si no hay una barra viva, `bar-reload` usa `bar-aplicar` como respaldo.

---

## 📦 Dependencias

### Núcleo
- **Wayland/Barra**: `labwc`, `waybar`, `foot`, `fuzzel`, `swaybg`
- **Infinite Desktop**: `rust`, `cargo`, compilador C, grupo `input`
- **Tematización**: `pywal`, `imagemagick`, `fzf`, `chafa`, `psmisc`, `fontconfig`, `libnotify`, `python3`, `pip`
- **Audio/Capturas**: `pipewire`, `wireplumber`, `pipewire-pulse`/`alsa-pipewire`, `alsa-utils`, `grim`, `slurp`
- **Sistema/Portales**: `xdg-desktop-portal`, `xdg-desktop-portal-wlr`, `dbus`, `seatd` o `elogind`, `polkit`
- **Red/Bluetooth**: `NetworkManager` (`nmcli`/`nmtui`), `bluez` (`bluetoothctl`)
- **Brillo**: `brightnessctl` (Linux) o `wsconsctl`/`backlight` (BSD)
- **Utilidades**: `htop`, `cava`, `fastfetch`, `git`, `curl`, `ca-certificates`, `iproute2`, `util-linux`, `procps`, `libxml2` (`xmllint`)

### Fuentes
El instalador descarga **solo** estas dos familias en `~/.local/share/fonts` si no están disponibles:

- **Xanh Mono Italic** (`XanhMono-Italic.ttf`)
- **EB Garamond** (variable regular + italic)

No se descargan Nerd Fonts ni JetBrains Mono, y no se empaqueta nada con `.woff`. La caché de fuentes se ejecuta **una sola vez** al final del instalador.

---

## 🌍 Distribuciones soportadas

| Distribución | Gestor | Init detectado | Notas |
|--------------|--------|----------------|-------|
| Arch Linux | `pacman` | systemd | Paquetes oficiales; pywal por `pip` si falta |
| Artix Linux | `pacman` | OpenRC/runit/systemd | Igual que Arch, sin asumir systemd |
| Void Linux | `xbps` | runit | `alsa-pipewire`, `NetworkManager`, `seatd` |
| Alpine Linux | `apk` | OpenRC | Habilita `community`; `cava` se compila si falta |
| Chimera Linux | `apk` | dinit | Lista de paquetes best-effort; los que falten se omiten |
| Debian/Ubuntu | `apt` | systemd | `labwc` puede requerir testing/sid o backports |
| openSUSE | `zypper` | systemd | Tumbleweed/Leap; `pipewire-pulseaudio` |
| Gentoo | `emerge` | OpenRC/systemd | Átomos completos; paquetes enmascarados se omiten |
| Exherbo | `cave` | systemd | Lista best-effort; revisa los nombres de tu árbol |
| NixOS | `nix` | systemd | Solo dotfiles; paquetes en `configuration.nix` |
| FreeBSD | `pkg` | BSD rc | `pkg install`; red/Bluetooth según disponibilidad |
| OpenBSD | `pkg_add` | BSD rc | Nombres con versión de Python; best-effort |
| NetBSD | `pkgin` | BSD rc | `pkgsrc`; best-effort |

El instalador usa `pkg_install_many`: primero intenta el bloque completo y, si falla, instala uno a uno y omite los paquetes opcionales que no existan. En distros muy concretas puede que necesites instalar a mano algún paquete; el resto de los dotfiles se instala igualmente.

### NixOS

Añade a `/etc/nixos/configuration.nix`:

```nix
{ pkgs, ... }:
{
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

  users.users.TU_USUARIO.extraGroups = [
    "wheel" "networkmanager" "audio" "video" "input" "seat" "realtime"
  ];

  environment.systemPackages = with pkgs; [
    labwc waybar foot fuzzel swaybg
    pywal imagemagick fzf chafa psmisc fontconfig libnotify python3
    grim slurp htop cava pfetch-rs fastfetch alsa-utils
    brightnessctl bluez networkmanager
    rustc cargo gcc git curl
  ];

  fonts.packages = with pkgs; [ eb-garamond ];
}
```

`install.sh` descarga Xanh Mono Italic en `~/.local/share/fonts`; no instala JetBrains Mono.

```sh
sudo nixos-rebuild switch
```

---

## 🏔️ Alpine Linux (manual)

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
  brightnessctl bluez bluez-openrc \
  htop fastfetch git curl ca-certificates cargo rust build-base
```

```sh
doas addgroup "$USER" audio
doas addgroup "$USER" video
doas addgroup "$USER" input
doas addgroup "$USER" seat
```

```sh
python3 -m pip install --user --break-system-packages pywal
```

```sh
doas rc-update add dbus default
doas rc-update add seatd default
doas rc-update add networkmanager default
doas rc-service dbus start
doas rc-service seatd start
doas rc-service networkmanager start
```

> Alpine: `pipewire-pulse` y `pipewire-alsa` son paquetes separados. El autostart de Labwc arranca PipeWire, WirePlumber y PipeWire-Pulse dentro de la sesión de usuario. `cava` se compila desde fuente si el paquete no está disponible.

---

## 🏹 Arch Linux / Artix (manual)

```sh
sudo pacman -S --needed \
  labwc waybar foot fuzzel swaybg \
  fzf chafa imagemagick psmisc fontconfig libnotify python python-pip \
  pipewire pipewire-audio pipewire-pulse pipewire-alsa wireplumber alsa-utils \
  grim slurp \
  xdg-desktop-portal xdg-desktop-portal-wlr dbus \
  networkmanager polkit htop cava fastfetch \
  brightnessctl bluez bluez-utils \
  util-linux procps-ng iproute2 libxml2 \
  git curl ca-certificates rust base-devel
```

```sh
sudo usermod -aG audio,video,input,seat,realtime "$USER"
sudo systemctl enable --now NetworkManager
sudo systemctl start polkit
systemctl --user enable --now pipewire.socket pipewire-pulse.socket wireplumber.service
```

```sh
python3 -m pip install --user --break-system-packages pywal
```

> Ya no se instala `yay-bin` automáticamente ni se descargan fuentes de AUR. Si prefieres el paquete, instala `python-pywal` con tu helper AUR; el instalador usa `pip` como respaldo. `brightnessctl` y `bluez` son opcionales para el menú de brillo y Bluetooth.

---

## 🌀 Void Linux (manual)

```sh
sudo xbps-install -S \
  labwc Waybar foot fuzzel swaybg \
  ImageMagick fzf chafa psmisc fontconfig libnotify python3 python3-pip \
  pipewire wireplumber alsa-pipewire alsa-utils \
  grim slurp \
  xdg-desktop-portal xdg-desktop-portal-wlr dbus \
  NetworkManager seatd htop cava fastfetch \
  brightnessctl bluez \
  util-linux procps-ng iproute2 libxml2 git curl ca-certificates \
  rust cargo base-devel
```

```sh
sudo usermod -aG audio,video,input,seat "$USER"
sudo mkdir -p /etc/alsa/conf.d
sudo ln -sf /usr/share/alsa/alsa.conf.d/50-pipewire.conf /etc/alsa/conf.d/
sudo ln -sf /usr/share/alsa/alsa.conf.d/99-pipewire-default.conf /etc/alsa/conf.d/
sudo ln -sf /etc/sv/dbus /var/service/
sudo ln -sf /etc/sv/seatd /var/service/
sudo ln -sf /etc/sv/NetworkManager /var/service/
```

> Void: el paquete `pipewire` ya incluye `pipewire-pulse`; `alsa-pipewire` aporta la compatibilidad ALSA. Si usas `dhcpcd` o `wpa_supplicant` en `/var/service/`, retira esos enlaces antes de activar NetworkManager.

---

## 🐧 Debian / Ubuntu (manual)

```sh
sudo apt update
sudo apt install \
  labwc waybar foot fuzzel swaybg \
  fzf chafa imagemagick psmisc fontconfig libnotify-bin python3 python3-pip \
  pipewire wireplumber pipewire-pulse pipewire-audio alsa-utils \
  grim slurp xdg-desktop-portal xdg-desktop-portal-wlr dbus \
  network-manager policykit-1 rtkit htop cava fastfetch \
  brightnessctl bluez util-linux procps iproute2 libxml2-utils \
  git curl ca-certificates cargo rustc build-essential
```

> En Debian estable puede que `labwc`, `waybar` o `fuzzel` no estén en los repositorios principales; usa testing/sid o backports. El instalador omite los paquetes que no encuentre.

---

## 🦎 openSUSE (manual)

```sh
sudo zypper install \
  labwc waybar foot fuzzel swaybg \
  fzf chafa ImageMagick psmisc fontconfig libnotify-tools python3 python3-pip \
  pipewire wireplumber pipewire-pulseaudio alsa-utils \
  grim slurp xdg-desktop-portal xdg-desktop-portal-wlr dbus-1 \
  NetworkManager polkit htop cava fastfetch brightnessctl bluez \
  util-linux procps iproute2 libxml2-tools \
  git curl ca-certificates rust cargo gcc make
```

---

## 🧱 Gentoo / Exherbo (manual)

```sh
sudo emerge --noreplace \
  gui-wm/labwc gui-apps/waybar gui-apps/foot gui-apps/fuzzel gui-apps/swaybg \
  app-misc/fzf media-gfx/chafa media-gfx/imagemagick sys-apps/psmisc \
  media-libs/fontconfig x11-libs/libnotify dev-lang/python dev-python/pip \
  media-video/pipewire media-video/wireplumber media-sound/alsa-utils \
  gui-apps/grim gui-apps/slurp x11-misc/xdg-desktop-portal \
  x11-misc/xdg-desktop-portal-wlr sys-apps/dbus sys-process/htop media-sound/cava \
  app-misc/fastfetch dev-vcs/git net-misc/curl app-misc/ca-certificates \
  dev-lang/rust sys-devel/gcc net-misc/networkmanager sys-auth/polkit \
  sys-apps/util-linux sys-process/procps sys-apps/iproute2 dev-libs/libxml2 \
  app-misc/brightnessctl net-wireless/bluez sys-auth/seatd
```

> En Exherbo usa `cave resolve -x` con los mismos átomos. Los nombres pueden variar según el árbol; el instalador prueba uno a uno y omite lo que no exista.

---

## 🐡 BSD (FreeBSD / OpenBSD / NetBSD)

```sh
# FreeBSD
sudo pkg install labwc waybar foot fuzzel swaybg fzf chafa ImageMagick7 \
  psmisc fontconfig libnotify python3 pipewire wireplumber alsa-utils \
  grim slurp xdg-desktop-portal xdg-desktop-portal-wlr dbus htop cava fastfetch \
  git curl ca_root_nss rust cargo gmake pkgconf polkit libxml2 brightnessctl

# OpenBSD
doas pkg_add labwc waybar foot fuzzel swaybg fzf chafa ImageMagick \
  psmisc fontconfig libnotify python%3.12 py3-pip dbus htop cava fastfetch \
  git curl rust cargo polkit libxml2 brightnessctl

# NetBSD
sudo pkgin install labwc waybar foot fuzzel swaybg fzf chafa ImageMagick \
  psmisc fontconfig libnotify python312 py312-pip dbus htop cava fastfetch \
  git curl mozilla-rootcerts rust cargo gcc networkmanager polkit libxml2 brightnessctl
```

> En BSD, NetworkManager y BlueZ no están disponibles en todas las versiones. `net-menu` y `bt-menu` degradan a diagnóstico si faltan `nmcli`/`bluetoothctl`. El brillo usa `wsconsctl` o `backlight` cuando existen.

---

## 🔧 Instalación solo dotfiles + Infinite Desktop

Requisitos: Labwc ≥ 0.9.2, Cargo/Rust ≥ 1.75, enlazador C.

```sh
git clone https://github.com/mauriiciio203/dotfiles-labwc.git
cd dotfiles-labwc
cargo test --locked --manifest-path labwc-infinite/Cargo.toml
sh install.sh --with-infinite
```

La compilación usa `CARGO_TARGET_DIR` si está definido; si no, `~/.cache/poemwc/cargo-target`, para no escribir `target/` dentro del repositorio. El log queda en `~/.cache/poemwc/build.log`.

---

## ⌨️ Atajos de teclado

| Atajo | Acción |
|-------|--------|
| `Super` + clic izq. + arrastrar | Mover ventana |
| `Super` + clic der. + arrastrar | Redimensionar ventana |
| `Super` + tres dedos | Desplazar ventanas flotantes del escritorio actual |
| `Super` + `J` | Alternar modo infinito (activo: 3 dedos sin Super o arrastrar fondo vacío) |
| `Super` + `H` | Deshacer desplazamiento acumulado (mismo escritorio) |
| `Super` + `Shift` + `V` | Volver al origen + deshacer maximizados/acoplados + mosaico dinámico (todas las ventanas) |
| `Super` + `V` | Centrar ventana activa |
| `Super` + `Enter` / `D` / `W` | Foot / Fuzzel / Fondos |
| `Super` + `B` / `Shift` + `B` | Perfil Waybar / Selector de fuente |
| `Super` + `N` | Menú de red (estado, Wi-Fi, `nmtui`, diagnóstico) |
| `Super` + `Shift` + `N` | Menú Bluetooth (conectados, escanear, emparejar) |
| `Super` + `M` | Menú de energía |
| `XF86MonBrightnessUp` / `Down` | Subir / bajar brillo |
| `Super` + `Ctrl` + `=` / `-` / `0` | Zoom / restaurar |

**Notas**
- Los marcos de 2 px se aplican solo a ventanas normales de Labwc (no a pestañas internas ni fullscreen).
- El demonio no captura dispositivos: solo lee `/dev/input`, así que necesita permisos de lectura (grupo `input`). Úsalo solo en una cuenta de confianza.
- Touchpads con 3 contactos soportan el gesto; el scroll de 2 dedos queda a cargo de las aplicaciones.
- Las teclas `F33–F35`, `XF86Launch1–9` y `XF86LaunchA–E` son internas del demonio para resetear, acomodar y redimensionar ventanas; no están pensadas para uso manual.
- Estado del demonio: `~/.local/bin/labwc-infinite ctl status`; log: `$XDG_RUNTIME_DIR/labwc-infinite.log`.

---

## 🛠️ Qué hace `install.sh`

1. Detecta distribución, gestor de paquetes e init (systemd, OpenRC, runit, s6, dinit o BSD rc).
2. Comprueba `HOME`, espacio libre, herramientas base y red; añade `~/.local/bin` al `PATH` de la sesión (`~/.config/environment.d` y `~/.profile`).
3. Respalda la red en `~/.local/state/poemwc/network/ID` (NetworkManager, wpa_supplicant, interfaces, resolv.conf y estado).
4. Instala dependencias con reintento individual y omite paquetes opcionales que no existan.
5. Descarga solo Xanh Mono Italic y EB Garamond si faltan; ejecuta `fc-cache -f` una vez al final.
6. Compila `labwc-infinite` (si Cargo está disponible), inyecta sus atajos en `rc.xml` y genera su configuración inicial.
7. Instala los dotfiles con backup fechado en `~/.dotfiles-backup-YYYYMMDD-HHMMSS` y backup reversible en `~/.local/state/poemwc/backups/`.
8. Inicializa pywal con un wallpaper por defecto para que Waybar/foot/fuzzel tengan color desde el primer inicio.
9. Configura grupos (`audio`, `video`, `input`, `seat`, `realtime`), PipeWire, D-Bus, `seatd`/`elogind`, regla udev de brillo, Bluetooth y NetworkManager **al final**, para no cortar la conexión.

### Gestión de red segura

- Si NetworkManager ya está activo → **no se reinicia**.
- Si no hay conexión → lo habilita e inicia.
- Si hay conexión con otro gestor → **no activa NetworkManager** y muestra el comando exacto para hacerlo luego (o usa `--enable-network`).
- Rollback: `sh install.sh --restore-net ID`.

### Comprobaciones

```sh
sh install.sh --check      # scripts, XML, cargo check y herramientas
sh install.sh --dry-run    # plan sin cambios
```

`--check` no instala ni modifica nada. `--dry-run` tampoco escribe backups ni archivos.

---

## 📁 Estructura del repositorio

```text
dotfiles-labwc/
├── .config/
│   ├── cava/              # Visualizador de audio
│   ├── fontconfig/        # Preferencias de fuentes
│   ├── foot/              # Terminal
│   ├── fuzzel/            # Lanzador y menús
│   ├── labwc/             # Compositor (rc.xml, menu.xml, autostart, scripts)
│   ├── wal/               # Templates de pywal
│   ├── waybar/            # Barra (base, colors, font, style, larga/, pequena/)
│   └── xdg-desktop-portal/
├── .local/bin/            # bar-reload, brillo, bt-menu, net-menu, poem-service,
│                          # reset-desktop, fuente-*, wal-waybar, etc.
├── labwc-infinite/        # Demonio Infinite Desktop (Rust)
├── bootstrap.sh           # Instalador remoto
├── install.sh             # Instalador principal
└── readme.md
```

Los respaldos legibles de la configuración previa quedan en `~/.dotfiles-backup-YYYYMMDD-HHMMSS/`; los respaldos reversibles para `--restore` quedan en `~/.local/state/poemwc/backups/`.

---

## 🧭 Solución de problemas

**Las ventanas flotantes se mueven al cambiar el fondo**

Comprueba que `~/.local/bin/bar-reload` existe y que `wal-waybar` termina llamándolo. No reinicies Waybar manualmente con `bar-aplicar` mientras haya ventanas flotantes: usa `bar-reload` (SIGUSR2) para recargar sin liberar la zona exclusiva.

**`labwc-infinite` no responde**

```sh
~/.local/bin/labwc-infinite ctl status
cat "$XDG_RUNTIME_DIR/labwc-infinite.log"
```
Asegúrate de que tu usuario está en el grupo `input` y de que has vuelto a iniciar sesión tras añadirlo.

**El menú Bluetooth está vacío**

```sh
rfkill list bluetooth
bluetoothctl show
```
Si el controlador está bloqueado: `rfkill unblock bluetooth`. Si el servicio no está activo, `bt-menu` intenta iniciarlo; también puedes usar `poem-service ensure bt`.

**El brillo no cambia**

```sh
~/.local/bin/brillo get
~/.local/bin/brillo up 5
```
En Linux necesitas el grupo `video` y la regla `/etc/udev/rules.d/90-poemwc-backlight.rules`; en BSD, `wsconsctl` o `backlight`.

**Quiero validar antes de instalar**

```sh
sh install.sh --check
sh install.sh --dry-run
```

---

## 📄 Licencia

MIT — Libre para usar, modificar y distribuir.
