# Poemwc

Dotfiles para **labwc**: escritorio infinito, Waybar, pywal y una estética
rectangular sin bordes redondeados. Pensado para funcionar en Alpine, Arch,
Debian/Ubuntu, Fedora, Void, openSUSE y sistemas BSD, con un único instalador.

## Características

- Labwc con `gap` 24, `cornerRadius` 0 y tema `sin-bordes`.
- Waybar inferior con batería, usuario, coordenadas del lienzo, hora y
  workspaces. Solo dos divisorias verticales y doble línea concéntrica.
- `labwc-infinite`: lienzo desplazable, zoom real de cámara (`scale` + `pan`)
  con `Super + rueda`, pellizco de dos dedos y `Super + Shift + H` para volver
  a `1.0x` conservando las coordenadas lógicas.
- Coordenadas del lienzo en tiempo real (`[x0 y0]`) sin depender de la ventana
  activa.
- Paleta en vivo con pywal/pywal16: fondo, Waybar, fuzzel y bordes de labwc se
  actualizan sin mover ventanas flotantes ni pestañas de `foot`.
- Menús de red y Bluetooth integrados con `nmtui`, `nmcli` y `bluetoothctl`.
- Fuentes Xanh Mono Italic, EB Garamond y opción **System Default**.
- Poema original instalado en `~/.local/share/poemwc/poem.txt` y comando
  `poem` (`fuzzel` por defecto, `--term`, `--nano`).

## Instalación

Desde el repositorio:

```sh
sh install.sh
```

Desde `curl` (el script se descarga y se autoejecuta):

```sh
curl -fsSL https://raw.githubusercontent.com/mauriiciio203/dotfiles-labwc/main/install.sh | sh
```

Opciones útiles:

```sh
sh install.sh --check              # valida scripts, XML y Rust
sh install.sh --dry-run            # muestra el plan sin cambios
sh install.sh --no-deps --no-system
```

El instalador detecta `$USER`, `$HOME`, el gestor de paquetes (`apk`, `pacman`,
`apt`, `dnf`, `xbps`, `zypper`, `emerge`, `pkg`...), el init y el elevador
disponible (`sudo`, `doas`, `pkexec` o `su`). Antes de tocar nada guarda un
backup reversible en `~/.local/state/poemwc/backups`. Si `cava` o `pfetch` no
están en los repositorios, se compilan o descargan desde Git.

En Alpine, si falta el repositorio `community`, se avisa y se intenta añadir
antes de instalar las dependencias.

Para restaurar:

```sh
sh install.sh --restore ID
sh install.sh --restore-net ID
```

## Atajos

| Atajo | Acción |
| --- | --- |
| `Super + Return` | Terminal `foot` |
| `Super + D` | Lanzador `fuzzel` |
| `Super + W` | Selector de fondo |
| `Super + 1..4` | Cambiar de workspace |
| `Super + Shift + 1..4` | Mover ventana al workspace |
| `Super + N` | Menú de red |
| `Super + Shift + N` | Menú Bluetooth |
| `Super + J` | Activar/desactivar lienzo infinito |
| `Super + H` | Volver al origen del lienzo |
| `Super + rueda` | Zoom real centrado en el puntero |
| `Super + +` / `Super + -` | Zoom in/out |
| `Super + Shift + H` | Volver a `1.0x` |
| `Super + Shift + V` | Restaurar y acomodar ventanas |
| `Super + B` / `Super + Shift + B` | Barra / tipografía |

## Estructura

```
.config/labwc/        rc.xml, autostart, conf.d, themerc, scripts
.config/waybar/       perfiles larga/pequena, módulos y CSS
.config/wal/          plantillas de color para Waybar, foot, fuzzel y labwc
.local/bin/           poem, poem-exec, bar-*, net-menu, bt-menu, labwc-infinite*
labwc-infinite/       daemon Rust: lienzo, zoom, teclado virtual
share/poemwc/         poema original
install.sh            instalador único multi-distro
```

Los binarios se instalan en `~/.local/bin`; la configuración respeta
`XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_CACHE_HOME` y `XDG_STATE_HOME`.

## Notas

- El zoom usa `wlr-randr` (protocolo `zwlr_output_manager_v1`) y compensa el
  desplazamiento para mantener fijo el punto bajo el cursor.
- `tema-aplicar` usa `SIGHUP` sobre labwc: recarga colores sin recolocar
  ventanas flotantes. Waybar recarga su CSS con `reload_style_on_change`, sin
  reiniciar el proceso.
- labwc 0.20 solo dibuja un borde SSD por ventana: Poemwc usa 2 px más el
  separador del título; la doble línea concéntrica se aplica en Waybar. Fuzzel
  también admite un único borde.
- `poem-exec` crea un bus D-Bus privado si la sesión no lo trae; así Waybar
  arranca también desde un TTY o un gestor de sesión mínimo.
- Los respaldos y la restauración son locales y verificables antes de aplicar.

## Licencia

MIT.

