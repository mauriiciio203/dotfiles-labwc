//! Tabla de teclas virtuales usadas para mover ventanas.
//!
//! labwc no tiene IPC, así que el demonio "pulsa" teclas F13..F32 a través del
//! protocolo `zwp_virtual_keyboard_v1`. Cada tecla está enlazada en rc.xml a
//! `ForEach` + `MoveRelative` con un paso fijo. Un desplazamiento arbitrario se
//! descompone en dígitos de base 4 (pasos 1, 4, 16, 64, 256 px).

pub const SIZES: [i32; 5] = [1, 4, 16, 64, 256];
pub const NDIRS: usize = 4; // 0=izq 1=der 2=arriba 3=abajo
pub const NKEYS: usize = NDIRS * SIZES.len();
/// Máximo de píxeles por eje y por "tick".
pub const MAX_PER_TICK: i32 = 1023;

// Teclas internas para restaurar y acomodar ventanas. No son para uso manual:
// el demonio las pulsa con el teclado virtual y rc.xml las enlaza a acciones.
pub const RESET_ALL: usize = NKEYS;
pub const NEXT_WINDOW: usize = NKEYS + 1;
pub const SNAP_CENTER: usize = NKEYS + 2;
pub const NKEYS_TOTAL: usize = NKEYS + 3;

/// Código evdev (el que viaja en el protocolo) de la tecla `idx`.
pub fn evdev_code(idx: usize) -> u32 {
    190 + idx as u32
}

pub fn keysym_name(idx: usize) -> String {
    match idx {
        RESET_ALL => "F33".into(),
        NEXT_WINDOW => "F34".into(),
        SNAP_CENTER => "F35".into(),
        _ => format!("F{}", 13 + idx),
    }
}

pub fn key_index(dir: usize, size_idx: usize) -> usize {
    dir * SIZES.len() + size_idx
}

/// (dx, dy) que aplica la tecla `idx`.
pub fn key_delta(idx: usize) -> (i32, i32) {
    let dir = idx / SIZES.len();
    let s = SIZES[idx % SIZES.len()];
    match dir {
        0 => (-s, 0),
        1 => (s, 0),
        2 => (0, -s),
        _ => (0, s),
    }
}

/// Descompone un valor de un eje en una lista de pulsaciones (índices de tecla).
fn axis_taps(v: i32, neg_dir: usize, pos_dir: usize, out: &mut Vec<usize>) {
    if v == 0 {
        return;
    }
    let dir = if v < 0 { neg_dir } else { pos_dir };
    let mut a = v.unsigned_abs() as i32;
    for si in (0..SIZES.len()).rev() {
        let s = SIZES[si];
        let n = if si == SIZES.len() - 1 { a / s } else { (a / s).min(3) };
        for _ in 0..n {
            out.push(key_index(dir, si));
        }
        a -= n * s;
    }
}

/// Pulsaciones necesarias para desplazar (dx, dy). Se asume |d| <= MAX_PER_TICK.
pub fn decompose(dx: i32, dy: i32) -> Vec<usize> {
    let mut v = Vec::new();
    axis_taps(dx, 0, 1, &mut v);
    axis_taps(dy, 2, 3, &mut v);
    v
}

/// Pulsaciones para recortar la ventana activa. Los valores son píxeles a
/// recortar por cada lado (todos >= 0). Las teclas C-F13..C-F32 están
/// enlazadas a `ResizeRelative left|right|top|bottom` con valor negativo:
/// recortar el lado derecho, por ejemplo, reduce el ancho.
pub fn decompose_resize(left: i32, right: i32, top: i32, bottom: i32) -> Vec<usize> {
    let mut v = Vec::new();
    axis_taps_resize(left, 0, &mut v);   // dir 0 = left
    axis_taps_resize(right, 1, &mut v);  // dir 1 = right
    axis_taps_resize(top, 2, &mut v);    // dir 2 = top
    axis_taps_resize(bottom, 3, &mut v); // dir 3 = bottom
    v
}

fn axis_taps_resize(v: i32, dir: usize, out: &mut Vec<usize>) {
    if v <= 0 {
        return;
    }
    let mut a = v;
    for si in (0..SIZES.len()).rev() {
        let s = SIZES[si];
        let n = if si == SIZES.len() - 1 { a / s } else { (a / s).min(3) };
        for _ in 0..n {
            out.push(key_index(dir, si));
        }
        a -= n * s;
    }
}

/// Keymap XKB mínimo (sin `include`, no depende de xkeyboard-config).
pub fn keymap() -> String {
    let mut codes = String::new();
    let mut syms = String::new();
    // Shift y Ctrl izquierdos (evdev 42/29): imprescindibles para las
    // variantes S-F13..S-F32 (mover la ventana activa) y C-F13..C-F32
    // (recortar el tamaño de la ventana activa).
    codes.push_str("    <LSHIFT> = 50;\n    <LCTRL> = 37;\n");
    syms.push_str(
        "    key <LSHIFT> { type=\"ONE_LEVEL\", symbols[Group1]=[ Shift_L ] };\n    key <LCTRL> { type=\"ONE_LEVEL\", symbols[Group1]=[ Control_L ] };\n",
    );
    for i in 0..NKEYS_TOTAL {
        let kc = evdev_code(i) + 8;
        codes.push_str(&format!("    <K{i}> = {kc};\n"));
        syms.push_str(&format!(
            "    key <K{i}> {{ type=\"ONE_LEVEL\", symbols[Group1]=[ {} ] }};\n",
            keysym_name(i)
        ));
    }
    format!(
        "xkb_keymap {{\n\
         xkb_keycodes \"li\" {{\n  minimum = 8;\n  maximum = 255;\n{codes}}};\n\
         xkb_types \"li\" {{\n  virtual_modifiers NumLock;\n  type \"ONE_LEVEL\" {{\n    modifiers = none;\n    map[none] = Level1;\n    level_name[Level1] = \"Any\";\n  }};\n}};\n\
         xkb_compat \"li\" {{\n  interpret Any+AnyOf(all) {{ action = SetMods(modifiers=modMapMods,clearLocks); }};\n}};\n\
         xkb_symbols \"li\" {{\n  name[Group1] = \"labwc-infinite\";\n{syms}\n  modifier_map Shift {{ <LSHIFT> }};\n  modifier_map Control {{ <LCTRL> }};\n}};\n\
         }};\n"
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn apply(taps: &[usize]) -> (i32, i32) {
        taps.iter().fold((0, 0), |(x, y), &k| {
            let (dx, dy) = key_delta(k);
            (x + dx, y + dy)
        })
    }

    #[test]
    fn decompose_exact() {
        for dx in (-1023..=1023).step_by(7) {
            for dy in [-1023, -300, -17, -1, 0, 2, 63, 64, 255, 256, 1023] {
                assert_eq!(apply(&decompose(dx, dy)), (dx, dy), "dx={dx} dy={dy}");
            }
        }
    }

    #[test]
    fn few_taps() {
        // 1023 = 3*256 + 3*64 + 3*16 + 3*4 + 3 -> 15 pulsaciones como máximo por eje
        assert!(decompose(1023, 0).len() <= 15);
    }

    #[test]
    fn keymap_has_all_keys() {
        let k = keymap();
        assert!(k.contains("F13") && k.contains("F32"));
        assert!(k.contains("F33") && k.contains("F35"));
        assert!(!k.contains("XF86Launch9"));
        assert!(k.contains("<LSHIFT> = 50") && k.contains("Shift_L"));
        assert!(k.contains("<LCTRL> = 37") && k.contains("Control_L"));
    }

    #[test]
    fn resize_uses_movement_key_indices() {
        let taps = decompose_resize(0, 681, 0, 728);
        assert!(taps.iter().all(|&i| i < NKEYS));
        assert!(taps.iter().any(|&i| i / SIZES.len() == 1));
        assert!(taps.iter().any(|&i| i / SIZES.len() == 3));
    }

    #[test]
    fn tiling_keys_are_unique() {
        let mut names: Vec<String> = (0..NKEYS_TOTAL).map(keysym_name).collect();
        names.sort();
        names.dedup();
        assert_eq!(names.len(), NKEYS_TOTAL);
    }
}

