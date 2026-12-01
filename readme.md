# Poemwc Alpine linux dotfiles o "cualquier otra distro"

Configuración ligera y minimalista basada en el compositor **Labwc** para Wayland, diseñada específicamente para entornos en **Alpine Linux** y compatible con otras distribuciones (**Arch Linux**, **Void Linux** y **NixOS**), optimizada con `waybar`, `fuzzel`, `foot`, `swaybg`, `pywal` y tematización limpia sin bordes.

## 🚀 Características

* **Labwc**: Compositor rápido y altamente personalizable estilo Openbox con detección automática del usuario (`$USER` y `$HOME`) al instalar.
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
* **Tematización, fuentes y wallpapers:** `pywal` (vía `pip` en Alpine/Void o AUR en Arch), `imagemagick`, `fzf`, `chafa`, `psmisc` (`killall` / `pkill`), `fontconfig` (`fc-list`, `fc-cache`), `libnotify` (`notify-send`), `python3`, `py3-pip`
* **Audio y capturas:** `pipewire`, `wireplumber` (`wpctl`), `pipewire-pulse`, `grim`, `slurp`
* **Sistema y portales:** `xdg-desktop-portal`, `xdg-desktop-portal-wlr`, `dbus`, `dbus-x11` (`dbus-launch`), `networkmanager` (`nmtui`)
* **Utilidades y fuentes:** `htop`, `fastfetch`, `JetBrains Mono` (obligatoria), `Xanh Mono` y `EB Garamond` (incluidas para `Super + Shift + B`), `git`, `curl`

### 🏔️ Alpine Linux

En Alpine Linux se utiliza `doas` por defecto. Instala los paquetes oficiales disponibles en los repositorios de `apk`:

```sh
doas apk update
doas apk add \
  labwc waybar foot fuzzel swaybg \
  imagemagick fzf chafa psmisc fontconfig libnotify python3 py3-pip \
  pipewire wireplumber pipewire-pulse \
  grim slurp \
  xdg-desktop-portal xdg-desktop-portal-wlr dbus dbus-x11 \
  networkmanager networkmanager-tui htop fastfetch \
  font-jetbrains-mono font-eb-garamond git curl
```

Instala `pywal` mediante `pip` y enlázalo en `/usr/local/bin/wal` para que cualquier script lo encuentre sin importar el `PATH`:

```sh
python3 -m pip install --user --break-system-packages pywal
doas ln -sf "$HOME/.local/bin/wal" /usr/local/bin/wal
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

### 🏹 Arch Linux

Instala los paquetes y las 3 fuentes (`JetBrains Mono`, `Xanh Mono` y `EB Garamond`) desde los repositorios oficiales:

```sh
sudo pacman -S --needed \
  labwc waybar foot fuzzel swaybg \
  fzf chafa imagemagick psmisc fontconfig libnotify python python-pip \
  pipewire wireplumber pipewire-pulse \
  grim slurp \
  xdg-desktop-portal xdg-desktop-portal-wlr dbus \
  networkmanager htop cava fastfetch \
  ttf-jetbrains-mono ttf-xanh-mono ttf-eb-garamond git curl
```

Habilita `dbus` y `NetworkManager` para que funcione `nmtui` (`Super + N`):

```sh
sudo systemctl enable --now dbus NetworkManager
```

Si aún no tienes un asistente de AUR, instala `yay` y luego `python-pywal`:

```sh
if ! command -v yay >/dev/null 2>&1; then
  sudo pacman -S --needed git base-devel
  git clone https://aur.archlinux.org/yay.git
  cd yay
  makepkg -si
  cd ..
  rm -rf yay
fi
yay -S --needed python-pywal
```

> **Nota para Arch:** El menú de energía detecta automáticamente `loginctl`, `sudo` o `doas` (si prefieres `doas`, puedes instalar `opendoas` opcionalmente). Además, en `.config/labwc/autostart` los portales en Arch están en `/usr/lib/` en lugar de `/usr/libexec/`.

### 🌀 Void Linux

Instala los paquetes desde `xbps`:

```sh
sudo xbps-install -S \
  labwc Waybar foot fuzzel swaybg \
  ImageMagick fzf chafa psmisc fontconfig libnotify python3 python3-pip \
  pipewire wireplumber \
  grim slurp \
  xdg-desktop-portal xdg-desktop-portal-wlr dbus dbus-x11 \
  NetworkManager htop cava fastfetch \
  nerd-fonts-ttf font-eb-garamond git curl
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

Habilita los servicios `dbus` y `NetworkManager` en `runit` para que funcione `nmtui` (`Super + N`):

```sh
sudo ln -sf /etc/sv/dbus /var/service/
sudo ln -sf /etc/sv/NetworkManager /var/service/
```

### ❄️ NixOS

Agrega los paquetes, las 3 fuentes (`jetbrains-mono`, `xanh-mono` y `eb-garamond`) y los servicios en tu `/etc/nixos/configuration.nix` (la opción `networking.networkmanager.enable = true;` ya habilita e inicia el servicio de red para `nmtui`):

```nix
{ pkgs, ... }:

{
  # Servicios base necesarios
  networking.networkmanager.enable = true;

  services.dbus.enable = true;

  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
    wireplumber.enable = true;
  };

  xdg.portal = {
    enable = true;
    wlr.enable = true;
  };

  # Paquetes del entorno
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
    fastfetch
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

Luego aplica la configuración con:

```sh
sudo nixos-rebuild switch
```

## 🛠️ Instalación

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

## ⌨️ Uso y Atajos de Teclado (Keybindings)

| Atajo | Acción |
| :--- | :--- |
| `Super` + `D` | Abre el lanzador de aplicaciones **Fuzzel**. |
| `Super` + `W` | Lanza el selector dinámico de fondos de pantalla. |
| `Super` + `B` | Abre el selector de **Waybar** (`Barra pequeña`, `Barra larga`, `Ocultar barra`). |
| `Super` + `Shift` + `B` | Abre el selector global de **Fuentes** (`JetBrains Mono`, `Xanh Mono Italic`, `EB Garamond`). |
| `Super` + `M` | Abre el **Menú de Energía**. |
| `Super` + `N` | Abre el gestor de red (`nmtui`). |
| `Super` + `Enter` | Abre la terminal **Foot**. |
