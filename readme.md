# Poemwc Alpine linux dotfiles o "cualquier otra distro"

Configuración ligera y minimalista basada en el compositor **Labwc** para Wayland, diseñada específicamente para entornos en **Alpine Linux** y compatible con otras distribuciones (**Arch Linux**, **Void Linux** y **NixOS**), optimizada con `waybar`, `fuzzel`, `foot`, `swaybg`, `pywal`, tematización limpia sin bordes y soporte para **Infinite Desktop** (`labwc-infinite`).

## 🚀 Características

* **Labwc**: Compositor rápido y altamente personalizable estilo Openbox con detección automática del usuario (`$USER` y `$HOME`) al instalar.
* **Infinite Desktop (`labwc-infinite`)**: Demonio en Rust que lee directamente `/dev/input` (touchpad y ratón) y envía teclas virtuales `F13–F32` por Wayland para desplazar todas las ventanas del escritorio actual con inercia, alternar un modo infinito y regresar al origen.
* **Waybar Dual (`Super + B`)**: Selector interactivo en `fuzzel` para alternar entre **Barra pequeña** (bloque compacto centrado abajo), **Barra larga** (barra compacta de ancho completo abajo) u **Ocultar barra**, guardando el estado en `~/.config/waybar/estado` para mantenerlo al reiniciar o cambiar de fondo.
* **Selector Global de Fuentes (`Super + Shift + B`)**: Menú en `fuzzel` que cambia la tipografía en `foot`, `fuzzel`, `waybar` y `fontconfig` de forma persistente entre reinicios, detectando automáticamente con `fc-list` si tienes instaladas **Xanh Mono** (Italic) o **EB Garamond**, junto con **Original (JetBrains Mono)**.
* **Fuzzel**: Lanzador de aplicaciones y menús contextuales rápido y ligero sincronizado con `pywal`.
* **Foot**: Emulador de terminal rápido basado en Wayland con colores dinámicos.
* **Swaybg & Pywal (`Super + W`)**: Administrador de fondos de pantalla con generación automática de paleta y restauración al iniciar sesión.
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

Instala `pywal` mediante `pip` y enlázalo en `/usr/local/bin/wal`:

```sh
python3 -m pip install --user --break-system-packages pywal
doas ln -sf "$HOME/.local/bin/wal" /usr/local/bin/wal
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

Instala `pywal` con `pip` y enlázalo en `/usr/local/bin/wal`:

```sh
python3 -m pip install --user --break-system-packages pywal
sudo ln -sf "$HOME/.local/bin/wal" /usr/local/bin/wal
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

## 🛠️ Instalación de los Dotfiles

```sh
# 1. Clona el repositorio en tu equipo
git clone https://github.com/mauriiciio203/dotfiles-labwc.git
cd dotfiles-labwc

# 2. Dale permisos de ejecución al script instalador
chmod +x install.sh

# 3. Ejecuta el instalador (adapta automáticamente rutas, paleta inicial y permisos)
./install.sh
```

IMPORTANTE: AL FINAL UTILIZA ESTE COMANDO PARA REINICIAR TODA LA CONFIGURACIÓN DE LABWC:

```sh
labwc --reconfigure
```

> **Compatibilidad entre distros:** El instalador detecta automáticamente tu `$HOME` y `$USER`, actualiza todas las rutas internas, asegura que exista una paleta inicial de `pywal` en `~/.cache/wal/` para que `foot` y `waybar` no fallen al abrir, y deja lista la barra. Si en tu distro los portales (`xdg-desktop-portal-wlr`) o el `polkit-agent` están en `/usr/lib/` en lugar de `/usr/libexec/`, ajusta esas dos líneas en `~/.config/labwc/autostart` si es necesario.

---

## ♾️ Instalación y Aplicación de Infinite Desktop (`labwc-infinite`)

Una vez instalados los dotfiles y habiendo añadido tu usuario al grupo `input` (si acabas de agregarte a `input`, **cierra e inicia sesión** antes de arrancarlo para que tome permisos sobre `/dev/input`), compila e instala `labwc-infinite` desde la carpeta del repositorio `dotfiles-labwc`:

### En Alpine, Arch, Void y NixOS

```sh
# 1. Extrae el código fuente de labwc-infinite
mkdir -p /tmp/labwc-infinite-src
tar -xzvf labwc-infinite.tar.gz -C /tmp/labwc-infinite-src

# 2. Compila e instala el demonio y los atajos en rc.xml / autostart
cd /tmp/labwc-infinite-src/labwc-infinite
chmod +x install.sh
./install.sh

# 3. Recarga labwc para activar los atajos virtuales
labwc --reconfigure
```

> **¿Cómo funciona?** `labwc-infinite` lee el touchpad y el ratón desde `/dev/input` y envía teclas virtuales `F13–F32` mediante el protocolo Wayland de teclado virtual, enlazadas en `~/.config/labwc/rc.xml` a acciones `ForEach + MoveRelative`. El instalador guarda respaldos `.bak-infinite` antes de editar `rc.xml` y `autostart`.

### Desinstalar Infinite Desktop

Si en algún momento deseas quitar `labwc-infinite` y limpiar sus bloques de `rc.xml` y `autostart`:

```sh
cd /tmp/labwc-infinite-src/labwc-infinite
./install.sh --uninstall
labwc --reconfigure
```

---

## ⌨️ Uso y Atajos de Teclado (Keybindings)

### Entorno General

| Atajo | Acción |
| :--- | :--- |
| `Super` + `D` | Abre el lanzador de aplicaciones **Fuzzel**. |
| `Super` + `W` | Lanza el selector dinámico de fondos de pantalla. |
| `Super` + `B` | Abre el selector de **Waybar** (`Barra pequeña`, `Barra larga`, `Ocultar barra`). |
| `Super` + `Shift` + `B` | Abre el selector global de **Fuentes** (`JetBrains Mono`, `Xanh Mono Italic`, `EB Garamond`). |
| `Super` + `M` | Abre el **Menú de Energía**. |
| `Super` + `N` | Abre el gestor de red (`nmtui`). |
| `Super` + `Enter` | Abre la terminal **Foot**. |

### Infinite Desktop (`labwc-infinite`)

| Atajo / Gesto | Acción |
| :--- | :--- |
| `Super` + `2 o 3 dedos` (touchpad) | Desplaza todas las ventanas del escritorio actual con inercia. |
| `Super` + `Clic izquierdo y arrastrar` | Desplaza todas las ventanas con el ratón e inercia. |
| `Super` + `J` | Activa o desactiva el **modo infinito** (sin tener que mantener `Super`). |
| `3 dedos` o `arrastrar escritorio vacío` | En **modo infinito**, desplaza las ventanas libremente. *(Opcional: añade `infinite_two_finger = yes` en `~/.config/labwc-infinite/config` para usar 2 dedos).* |
| `Super` + `H` | Devuelve todas las ventanas a su posición original *(exacto dentro del mismo escritorio virtual)*. |
