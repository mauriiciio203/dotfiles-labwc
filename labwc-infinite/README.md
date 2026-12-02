# labwc-infinite

Demonio opcional de Poemwc para Labwc >= 0.9.2. Desde la raíz del repo:

```sh
cargo test --locked --manifest-path labwc-infinite/Cargo.toml
sh install.sh --with-infinite
```

Vuelve a iniciar sesión. Usa `Super` y exactamente tres dedos para desplazar las ventanas, `Super+J` para alternar el modo infinito y `Super+H` para deshacer el desplazamiento en el mismo escritorio, antes de cambiar de escritorio. En modo infinito, también puedes mover el escritorio con tres dedos sin Super o arrastrando desde el fondo vacío. El ratón y el touchpad nunca se capturan en exclusiva. `Super` con clic izquierdo o derecho queda para Labwc.

El demonio observa eventos evdev y genera `F13–F32` por Wayland, enlazadas a `ForEach` + `MoveRelative` para ventanas del escritorio actual (excepto las maximizadas, minimizadas o a pantalla completa). No registra el contenido de las teclas. La configuración usa `~/.config/labwc-infinite/config`; las opciones antiguas `grab_mouse`, `grab_touchpad`, `super_fingers`, `infinite_fingers` e `infinite_two_finger` se aceptan pero se ignoran. Requiere permiso para leer los dispositivos de entrada correspondientes. No lo ejecutes como root.

**Zoom.** Con `Super` pulsado, un pellizco de dos dedos o la rueda del ratón envían `F33` (acercar) y `F34` (alejar), enlazadas a `ZoomIn`/`ZoomOut`: la lupa de pantalla completa de Labwc. Es una lupa de pantalla, no escala las ventanas. Opciones en la config: `zoom = yes|no` y `zoom_pinch_mm` (milímetros de pellizco por paso, 6 por defecto).

**Ventanas acopladas.** Las teclas de movimiento saltan las ventanas acopladas con `Super` + flechas (`<query tiled="any" />`), porque moverlas las desacopla.

Diagnóstico: `~/.local/bin/labwc-infinite ctl status`. Prueba automatizada opcional dentro de un entorno con Labwc >= 0.9.2, Foot, Grim y Python con Pillow:

```sh
cargo build --release --locked --manifest-path labwc-infinite/Cargo.toml
sh labwc-infinite/tests/headless.sh
```
