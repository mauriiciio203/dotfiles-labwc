# Poemwc Alpine linux dotfiles o "cualquier otra distro"

Configuración ligera y minimalista basada en el compositor **Labwc** para Wayland, diseñada específicamente para entornos en **Alpine Linux** y compatible con otras distribuciones (**Arch Linux**, **Void Linux** y **NixOS**), optimizada con `waybar`, `fuzzel`, `foot`, `swaybg`, `pywal`, tematización cuadrada con marco fino sin barra de título y soporte para **Infinite Desktop** (`labwc-infinite`).

## 🚀 Características

* **Labwc**: Compositor rápido y altamente personalizable estilo Openbox con detección automática del usuario (`$USER` y `$HOME`) al instalar.
* **Infinite Desktop (`labwc-infinite`)**: Demonio en Rust que lee directamente `/dev/input` (touchpad y ratón) y envía teclas virtuales `F13–F32` por Wayland para desplazar todas las ventanas del escritorio actual con inercia, alternar un modo infinito y regresar al origen.
* **Zoom de pantalla**: con `Super` + pellizco de dos dedos en el touchpad o `Super` + rueda del ratón, el demonio maneja la lupa de pantalla completa de Labwc. Es una lupa: no escala ni reordena las ventanas.
* **Centrar ventana (`Super + V`)**: coloca la ventana activa en el centro de la pantalla.
* **Waybar Dual (`Super + B`)**: Selector interactivo en `fuzzel` para alternar entre **Barra pequeña** (bloque compacto centrado abajo), **Barra larga** (barra compacta de ancho completo abajo) u **Ocultar barra**, guardando el estado en `~/.config/waybar/estado` para mantenerlo al reiniciar o cambiar de fondo.
* **Selector Global de Fuentes (`Super + Shift + B`)**: Menú en `fuzzel` que cambia la tipografía en `foot`, `fuzzel`, `waybar` y `fontconfig` de forma persistente entre reinicios, detectando automáticamente con `fc-list` si tienes instaladas **Xanh Mono** (Italic) o **EB Garamond**, junto con **Original (JetBrains Mono)**.
* **Fuzzel**: Lanzador de aplicaciones y menús contextuales rápido y ligero sincronizado con `pywal`.
* **Foot**: Emulador de terminal rápido basado en Wayland con colores dinámicos.
* **Swaybg & Pywal (`Super + W`)**: Administrador de fondos de pantalla con generación automática de paleta, que también recolorea las terminales `foot` ya abiertas, y restauración al iniciar sesión.
* **Menú de Energía (`Super + M`)**: Script interactivo con `fuzzel` para apagar, reiniciar o cerrar sesión compatible con `loginctl`, `sudo` y `doas`.

## 📦 Dependencias Necesarias

Antes de instalar los dotfiles, asegúrate de tener conexión a internet (en Alpine o en cualquier sistema con `NetworkManager`, puedes conectarte con `nmtui`) y copia y pega los comandos de tu distribución.

### Dependencias incluidas

* **Entorno Wayland y barra:** `labwc`, `waybar`, `foot`, `fuzzel`, `swaybg`
* **Infinite Desktop (compilación y permisos):** `rust`, `cargo`, compilador C (`build-base` / `base-devel` / `gcc`) y pertenecer al grupo `input`
* **Tematización, fuentes y wallpapers:** `pywal` (vía `pip` en Alpine/Void o AUR en Arch), `imagemagick`, `fzf`, `chafa`, `psmisc` (`killall` / `pkill`), `fontconfig` (`fc-list`, `fc-cache`), `libnotify` (`notify-send`), `python3`, `py3-pip`
* **Audio y capturas:** `pipewire`, `wireplumber` (`wpctl`), `pipewire-pulse`, `pipewire-alsa`, `alsa-utils`, `grim`, `slurp`
* **Sistema y portales:** `xdg-desktop-portal`, `xdg-desktop-portal-wlr`, `dbus`, `dbus-x11` (`dbus-launch`), `networkmanager` (`nmtui`)
* **Utilidades y fuentes:** `htop`, `cava`, `pfetch`, `fastfetch`, `JetBrains Mono` (obligatoria), `Xanh Mono` y `EB Garamond` (incluidas para `Super + Shift + B`), `git`, `curl`

---

### 🏔️ Alpine Linux

En Alpine Linux se utiliza `doas` por defecto. Instala los paquetes oficiales disponibles en los repositorios de `apk` (incluyendo Rust/Cargo para compilar `labwc-infinite` y soporte completo de audio con `pipewire-alsa` y `alsa-utils`):

```sh
doas apk update
doas apk add \
  labwc waybar foot fuzzel swaybg \
  imagemagick fzf chafa psmisc fontconfig libnotify python3 py3-pip \
  pipewire wireplumber pipewire-pulse pipewire-alsa alsa-utils \
  grim slurp \
  xdg-desktop-portal xdg-desktop-portal-wlr dbus dbus-x11 \
  networkmanager networkmanager-tui htop fastfetch \
  font-jetbrains-mono font-eb-garamond git curl \
  cargo rust build-base
```

Añade tu usuario a los grupos `audio`, `video` e `input` (necesario para que `labwc-infinite` lea `/dev/input`):

```sh
doas addgroup "$USER" audio
doas addgroup "$USER" video
doas addgroup "$USER" input
```

Instala `pywal` en tu usuario:

```sh
python3 -m pip install --user --break-system-packages pywal
```

Instala `pfetch` en `/usr/local/bin/pfetch`:

```sh
curl -fL "https://raw.githubusercontent.com/dylanaraps/pfetch/master/pfetch" -o /tmp/pfetch
chmod +x /tmp/pfetch
doas mv /tmp/pfetch /usr/local/bin/pfetch
```

Instala y configura `cava`:

```sh
doas apk add cmake fftw-dev alsa-lib-dev pulseaudio-dev pipewire-dev iniparser-dev ncurses-dev autoconf automake libtool
git clone https://github.com/karlstav/cava.git /tmp/cava
cd /tmp/cava
./autogen.sh
./configure
make -j"$(nproc)"
doas make install
cd -
rm -rf /tmp/cava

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

Instala **Xanh Mono** para que funcione en el selector `Super + Shift + B`:

```sh
mkdir -p "$HOME/.local/share/fonts"
curl -fL "https://github.com/google/fonts/raw/main/ofl/xanhmono/XanhMono-Regular.ttf" -o "$HOME/.local/share/fonts/XanhMono-Regular.ttf"
curl -fL "https://github.com/google/fonts/raw/main/ofl/xanhmono/XanhMono-Italic.ttf" -o "$HOME/.local/share/fonts/XanhMono-Italic.ttf"
fc-cache -fv
```

Habilita `dbus` y `networkmanager` para que funcione `nmtui` (`Super + N`):

```sh
doas rc-update add dbus default
doas rc-update add networkmanager default
doas rc-service dbus start
doas rc-service networkmanager start
```

---

### 🏹 Arch Linux

Instala los paquetes (`htop`, `cava`, `fastfetch`, `rust`), audio completo (`pipewire-alsa`, `alsa-utils`) y las 3 fuentes (`JetBrains Mono`, `Xanh Mono` y `EB Garamond`) desde los repositorios oficiales:

```sh
sudo pacman -S --needed \
  labwc waybar foot fuzzel swaybg \
  fzf chafa imagemagick psmisc fontconfig libnotify python python-pip \
  pipewire wireplumber pipewire-pulse pipewire-alsa alsa-utils \
  grim slurp \
  xdg-desktop-portal xdg-desktop-portal-wlr dbus \
  networkmanager htop cava fastfetch \
  ttf-jetbrains-mono ttf-xanh-mono ttf-eb-garamond git curl \
  rust base-devel
```

Añade tu usuario al grupo `input` para `labwc-infinite`:

```sh
sudo usermod -aG input "$USER"
```

Habilita `dbus` y `NetworkManager` para que funcione `nmtui` (`Super + N`):

```sh
sudo systemctl enable --now dbus NetworkManager
```

Si aún no tienes un asistente de AUR, instala `yay` y luego `python-pywal` y `pfetch` (`pfetch-rs`):

```sh
if ! command -v yay >/dev/null 2>&1; then
  sudo pacman -S --needed git base-devel
  git clone https://aur.archlinux.org/yay.git
  cd yay
  makepkg -si
  cd ..
  rm -rf yay
fi
yay -S --needed python-pywal pfetch-rs
```

> **Nota para Arch:** El menú de energía detecta automáticamente `loginctl`, `sudo` o `doas` (si prefieres `doas`, puedes instalar `opendoas` opcionalmente). Además, en `.config/labwc/autostart` los portales en Arch están en `/usr/lib/` en lugar de `/usr/libexec/`.

---

### 🌀 Void Linux

Instala los paquetes (`htop`, `cava`, `pfetch`, `fastfetch`, `rust`, `cargo`) y soporte de audio (`pipewire`, `wireplumber`, `alsa-pipewire`, `alsa-utils`) desde `xbps`:

```sh
sudo xbps-install -S \
  labwc Waybar foot fuzzel swaybg \
  ImageMagick fzf chafa psmisc fontconfig libnotify python3 python3-pip \
  pipewire wireplumber alsa-pipewire alsa-utils \
  grim slurp \
  xdg-desktop-portal xdg-desktop-portal-wlr dbus dbus-x11 \
  NetworkManager htop cava pfetch fastfetch \
  nerd-fonts-ttf font-eb-garamond git curl \
  rust cargo base-devel
```

Añade tu usuario a los grupos `audio`, `video` e `input`, y enlaza la configuración ALSA de PipeWire:

```sh
sudo usermod -aG audio,video,input "$USER"
sudo mkdir -p /etc/alsa/conf.d
sudo ln -sf /usr/share/alsa/alsa.conf.d/50-pipewire.conf /etc/alsa/conf.d/
sudo ln -sf /usr/share/alsa/alsa.conf.d/99-pipewire-default.conf /etc/alsa/conf.d/
```

Instala `pywal` en tu usuario:

```sh
python3 -m pip install --user --break-system-packages pywal
```

Instala **Xanh Mono** para que funcione en el selector `Super + Shift + B`:

```sh
mkdir -p "$HOME/.local/share/fonts"
curl -fL "https://github.com/google/fonts/raw/main/ofl/xanhmono/XanhMono-Regular.ttf" -o "$HOME/.local/share/fonts/XanhMono-Regular.ttf"
curl -fL "https://github.com/google/fonts/raw/main/ofl/xanhmono/XanhMono-Italic.ttf" -o "$HOME/.local/share/fonts/XanhMono-Italic.ttf"
fc-cache -fv
```

Habilita los servicios `dbus` y `NetworkManager` en `runit`:

```sh
sudo ln -sf /etc/sv/dbus /var/service/
sudo ln -sf /etc/sv/NetworkManager /var/service/
```

---

### ❄️ NixOS

Agrega los paquetes (`htop`, `cava`, `pfetch`, `pfetch-rs`, `fastfetch`, `rustc`, `cargo`, `gcc`), las 3 fuentes (`jetbrains-mono`, `xanh-mono` y `eb-garamond`), el grupo `input` en tu usuario y los servicios de red, D-Bus y audio en tu `/etc/nixos/configuration.nix`:

```nix
{ pkgs, ... }:

{
  # Asegúrate de incluir "input" en los grupos de tu usuario para labwc-infinite:
  # users.users.<tu-usuario>.extraGroups = [ "wheel" "networkmanager" "audio" "video" "input" ];

  # Servicios base necesarios
  networking.networkmanager.enable = true;

  services.dbus.enable = true;

  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    wireplumber.enable = true;
  };

  xdg.portal = {
    enable = true;
    wlr.enable = true;
  };

  # Paquetes del entorno y toolchain para labwc-infinite
  environment.systemPackages = with pkgs; [
    labwc
    waybar
    foot
    fuzzel
    swaybg
    python3Packages.pywal
    imagemagick
    fzf
    chafa
    psmisc
    fontconfig
    libnotify
    python3
    grim
    slurp
    htop
    cava
    pfetch
    pfetch-rs
    fastfetch
    alsa-utils
    rustc
    cargo
    gcc
    git
    curl
  ];

  # Fuentes configuradas para el sistema y el selector (Super + Shift + B)
  fonts.packages = with pkgs; [
    jetbrains-mono
    xanh-mono
    eb-garamond
  ];
}
```

Aplica la configuración con:

```sh
sudo nixos-rebuild switch
```

---

## Instalación automática (recomendada)

```sh
git clone https://github.com/mauriiciio203/dotfiles-labwc.git
cd dotfiles-labwc
sh install.sh
```

Sin opciones, `install.sh` hace una instalación completa en este orden:

1. Detecta tu distribución (**Alpine**, **Arch** y derivadas, **Void**; en **NixOS** solo instala los dotfiles y te indica la sección de `configuration.nix`).
2. **Guarda tu red** en `~/.local/state/poemwc/network/ID` (perfiles de NetworkManager, `wpa_supplicant.conf`, `interfaces`, `resolv.conf` y el estado de las interfaces) antes de tocar nada.
3. Instala las dependencias, **sin activar ni reiniciar servicios de red**: paquetes oficiales, `pywal` y `pfetch`, la fuente Xanh Mono y `cava` (en Alpine lo compila si no está en los repositorios).
4. Instala los dotfiles (con copia reversible, ver más abajo), la configuración de `cava` y compila `labwc-infinite`.
5. **Al final**: grupos `audio`, `video` e `input`, servicios de D-Bus y audio, y por último la red.

Para no dejarte sin conexión, la red se trata así: si NetworkManager ya está activo no se reinicia; si no hay conexión se activa y se inicia; si ya tienes conexión con otro gestor **no se activa** y el instalador te muestra el comando exacto para hacerlo cuando quieras (o repite con `--enable-network`). Si algo falla, abre `nmtui` con `Super + N`, o devuelve tu configuración con `sh install.sh --restore-net ID`. El instalador no convierte perfiles de un gestor de red a otro: solo los respalda.

Opciones: `--no-deps` (no instala paquetes), `--no-system` (no toca grupos ni servicios), `--enable-network`, `--without-infinite`.

El instalador pide `doas` o `sudo` solo para paquetes, grupos y servicios. No lo ejecutes como root.

## Instalación y prueba (solo dotfiles)

Labwc **0.9.2 o posterior**. Con Infinite Desktop, también Cargo/Rust **1.75 o posterior** y un enlazador C. `sh install.sh --with-infinite` o `--without-infinite` instalan solo los dotfiles: usan `HOME` con las rutas XDG por defecto, no tocan `/etc`, no necesitan root y no cambian permisos de apagado. Si tu configuración es un árbol de enlaces administrado por Home Manager, integra los archivos allí en vez de ejecutar este instalador encima.

```sh
git clone https://github.com/mauriiciio203/dotfiles-labwc.git
cd dotfiles-labwc
cargo test --locked --manifest-path labwc-infinite/Cargo.toml
sh install.sh --with-infinite
```

Guarda el **ID de copia** que imprime el instalador. Cierra sesión y vuelve a entrar: recargar Labwc no vuelve a ejecutar `autostart`. El instalador reemplaza los archivos administrados, pero guarda una copia de cada archivo previo, conserva la preferencia de barra/fuente y respeta la configuración existente del demonio. `sh install.sh --without-infinite` instala los dotfiles sin arrancar el demonio ni asignar sus atajos. Para volver a tu instalación previa: `sh install.sh --restore ID`; después vuelve a iniciar sesión. Hazlo solo con la copia correspondiente a esta instalación.

Los módulos de Waybar se editan por separado en `~/.config/waybar/modules.json`; cada perfil mantiene su JSON y CSS. El alto es un mínimo sujeto a GTK; `bar-aplicar` calcula el tamaño de fuente como dos tercios del alto configurado, con 8 px como mínimo (17 px para los 26 px de serie). No se usan márgenes laterales fijos para centrar la barra pequeña.

## Atajos

| Atajo | Acción |
| --- | --- |
| `Super` + clic izquierdo y arrastrar | Mueve solo la ventana. |
| `Super` + clic derecho y arrastrar | Redimensiona solo la ventana. |
| `Super` + tres dedos | Desplaza las ventanas flotantes del escritorio actual. |
| `Super` + `J` | Alterna el modo infinito. Activo: tres dedos sin `Super`, o arrastra el fondo vacío con el ratón. |
| `Super` + `H` | Deshace el desplazamiento acumulado. Úsalo en el mismo escritorio antes de cambiar al siguiente. Las ventanas acopladas con `Super` + flechas no se mueven con el escritorio infinito. |
| `Super` + `Ctrl` + `=` / `-` | Amplía o reduce con la lupa de pantalla completa de Labwc. |
| `Super` + pellizco de dos dedos | Acerca o aleja con la misma lupa (requiere `labwc-infinite`). |
| `Super` + rueda del ratón | Acerca (arriba) o aleja (abajo) con la lupa. |
| `Super` + `V` | Centra la ventana activa. |
| `Super` + `Ctrl` + `0` | Alterna la lupa. |
| `Super` + `Enter` / `D` / `W` | Foot / Fuzzel / fondos. |
| `Super` + `B` / `Shift+B` | Perfil de Waybar / selector de fuente. |
| `Super` + `M` / `N` | Energía / gestor de red. |

Los marcos de 2 px son para ventanas normales administradas por Labwc; no se dibujan alrededor de pestañas internas de una aplicación. Las decoraciones propias de cada app y las ventanas a pantalla completa pueden comportarse distinto.

El demonio no captura dispositivos. Los permisos de lectura sobre `/dev/input` permiten leer eventos de entrada de bajo nivel (incluido teclado); concédelos solo a una cuenta de confianza. Los touchpads que reportan tres contactos compatibles pueden hacer el gesto; el scroll de dos dedos queda a cargo de las aplicaciones. `~/.local/bin/labwc-infinite ctl status` muestra qué detectó el demonio. El log está en `$XDG_RUNTIME_DIR/labwc-infinite.log`.
