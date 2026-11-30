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

Antes de instalar los dotfiles, instala el compositor, la barra, las utilidades de Wayland, audio, red, tematización y fuentes según tu distribución.

### Dependencias incluidas

* **Entorno Wayland y barra:** `labwc`, `waybar`, `foot`, `fuzzel`, `swaybg`
* **Tematización, fuentes y wallpapers:** `pywal`, `imagemagick`, `fzf`, `chafa`, `psmisc` (`killall` / `pkill`), `fontconfig` (`fc-list`, `fc-cache`), `libnotify` (`notify-send`), `python3`
* **Audio y capturas:** `pipewire`, `wireplumber` (`wpctl`), `pipewire-pulse`, `grim`, `slurp`
* **Sistema y portales:** `xdg-desktop-portal`, `xdg-desktop-portal-wlr`, `dbus`, `networkmanager` (`nmtui`)
* **Utilidades del menú y fuentes:** `htop`, `cava`, `pfetch` / `fastfetch`, `JetBrains Mono` (obligatoria), `Xanh Mono` y `EB Garamond` (opcionales para `Super + Shift + B`), `git`, `curl`

### 🏔️ Alpine Linux

```sh
sudo apk update
sudo apk add \
  labwc waybar foot fuzzel swaybg \
  pywal imagemagick fzf chafa fontconfig libnotify python3 \
  pipewire wireplumber pipewire-pulse \
  grim slurp \
  xdg-desktop-portal xdg-desktop-portal-wlr dbus \
  networkmanager networkmanager-tui htop cava fastfetch \
  font-jetbrains-mono font-xanh-mono font-eb-garamond git curl
```

Habilita `dbus` y `networkmanager` para que funcione `nmtui` (`Super + N`):

```sh
sudo rc-update add dbus default
sudo rc-update add networkmanager default
sudo rc-service dbus start
sudo rc-service networkmanager start
```

### 🏹 Arch Linux

Instala los paquetes principales desde los repositorios oficiales:

```sh
sudo pacman -S --needed \
  labwc waybar foot fuzzel swaybg \
  fzf chafa imagemagick psmisc fontconfig libnotify python \
  pipewire wireplumber pipewire-pulse \
  grim slurp \
  xdg-desktop-portal xdg-desktop-portal-wlr dbus \
  networkmanager htop cava fastfetch \
  ttf-jetbrains-mono ttf-xanh-mono ttf-eb-garamond git curl
```

Habilita `NetworkManager` para que funcione `nmtui` (`Super + N`):

```sh
sudo systemctl enable --now NetworkManager
```

Si aún no tienes un asistente de AUR, instala `yay`:

```sh
sudo pacman -S --needed git base-devel
git clone https://aur.archlinux.org/yay.git
cd yay
makepkg -si
cd ..
rm -rf yay
```

Luego instala `pywal` (y opcionalmente `pfetch-rs`) desde el AUR:

```sh
yay -S python-pywal pfetch-rs
```

> **Nota para Arch:** El menú de energía detecta automáticamente `loginctl`, `sudo` o `doas` (si prefieres `doas`, puedes instalar `opendoas` opcionalmente). Además, en `.config/labwc/autostart` los portales en Arch están en `/usr/lib/` en lugar de `/usr/libexec/`.

### 🌀 Void Linux

```sh
sudo xbps-install -S \
  labwc Waybar foot fuzzel swaybg \
  pywal ImageMagick fzf chafa psmisc fontconfig libnotify python3 \
  pipewire wireplumber \
  grim slurp \
  xdg-desktop-portal xdg-desktop-portal-wlr dbus \
  NetworkManager htop cava fastfetch \
  nerd-fonts-ttf font-eb-garamond git curl
```

Habilita los servicios `dbus` y `NetworkManager` en `runit` para que funcione `nmtui` (`Super + N`):

```sh
sudo ln -s /etc/sv/dbus /var/service/
sudo ln -s /etc/sv/NetworkManager /var/service/
```

> **Nota para Void:** Asegúrate de tener configurada la fuente `JetBrains Mono` (incluida en `nerd-fonts-ttf` o descargándola manualmente en `~/.local/share/fonts/`). Si deseas usar `Xanh Mono` en el selector `Super + Shift + B`, coloca sus `.ttf` en `~/.local/share/fonts/` y ejecuta `fc-cache -fv`.

### ❄️ NixOS

Agrega los paquetes, fuentes y servicios en tu `/etc/nixos/configuration.nix` (la opción `networking.networkmanager.enable = true;` ya habilita e inicia el servicio de red para `nmtui`):

```nix
{ pkgs, ... }:

{
  # Servicios base necesarios
  networking.networkmanager.enable = true;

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
    pywal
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
    pfetch-rs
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

# 3. Ejecuta el instalador (adapta automáticamente rutas y usuario actual)
./install.sh
```

IMPORTANTE: AL FINAL UTILIZA ESTE COMANDO PARA REINICIAR TODA LA CONFIGURACIÓN DE LABWC:

```sh
labwc --reconfigure
```

> **Compatibilidad entre distros:** El instalador detecta automáticamente tu `$HOME` y `$USER` y actualiza todas las rutas internas de `labwc`, `waybar`, `foot`, `fuzzel`, `fontconfig` y `~/.local/bin`. Si en tu distro los portales (`xdg-desktop-portal-wlr`) o el `polkit-agent` están en `/usr/lib/` en lugar de `/usr/libexec/`, ajusta esas dos líneas en `~/.config/labwc/autostart` si es necesario.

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
