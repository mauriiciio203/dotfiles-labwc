#!/bin/sh
# Prueba de integración sin pantalla: arranca un labwc headless, una ventana de foot,
# lanza el demonio y comprueba con grim que `ctl pan` mueve la ventana exactamente.
# Requiere: labwc foot grim python3 (con PIL) — p. ej. apt install labwc foot grim python3-pil
set -e
BIN="${1:-$(dirname "$0")/../target/release/labwc-infinite}"
BIN="$(cd "$(dirname "$BIN")" && pwd)/$(basename "$BIN")"
T="$(mktemp -d)"; trap 'for pid in ${p1:-} ${p2:-} ${p3:-}; do kill "$pid" 2>/dev/null || :; done; rm -rf "$T"' EXIT
export XDG_RUNTIME_DIR="$T/xdg"; mkdir -m700 "$XDG_RUNTIME_DIR" "$T/cfg"
export WLR_HEADLESS_OUTPUTS=1 WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 WAYLAND_DISPLAY=wayland-0
{ echo '<?xml version="1.0"?><labwc_config><keyboard><default />'; "$BIN" print-keybinds --bin "$BIN"; echo '</keyboard></labwc_config>'; } > "$T/cfg/rc.xml"
labwc -C "$T/cfg" >"$T/labwc.log" 2>&1 & p1=$!; sleep 2
foot -o colors.background=ff0000 -o colors.alpha=1.0 -W 40x10 sleep 600 >/dev/null 2>&1 & p2=$!; sleep 2
"$BIN" daemon >"$T/daemon.log" 2>&1 & p3=$!; sleep 1
bbox() { grim "$T/s.png"; python3 - "$T/s.png" <<'PY'
import sys
from PIL import Image
im=Image.open(sys.argv[1]).convert('RGB'); px=im.load(); W,H=im.size
p=[(x,y) for x in range(0,W,2) for y in range(0,H,2) if px[x,y][0]>200 and px[x,y][1]<60 and px[x,y][2]<60]
print(min(a for a,_ in p), min(b for _,b in p))
PY
}
check() { # dx dy
    set -- "$1" "$2" $(bbox)
    "$BIN" ctl pan "$1" "$2" >/dev/null; sleep 0.6
    NEW="$(bbox)"; set -- "$1" "$2" "$3" "$4" $NEW
    gx=$((${5} - ${3})); gy=$((${6} - ${4}))
    # el muestreo del bbox es de 2 px
    ax=$((gx - $1)); ay=$((gy - $2)); [ $ax -lt 0 ] && ax=$((-ax)); [ $ay -lt 0 ] && ay=$((-ay))
    if [ $ax -le 2 ] && [ $ay -le 2 ]; then echo "OK   pan $1 $2 -> movió $gx,$gy"; else echo "FAIL pan $1 $2 -> movió $gx,$gy"; exit 1; fi
}
check 100 50; check -137 -300; check 1 1; check 300 0; check -380 255; check 64 -17
echo "Todas las pruebas pasaron."

