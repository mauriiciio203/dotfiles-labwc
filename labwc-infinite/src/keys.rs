//! Tabla de teclas virtuales usadas para mover ventanas.
//!
//! labwc no tiene IPC, así que el demonio "pulsa" teclas F13..F32 a través del
//! protocolo `zwp_virtual_keyboard_v1`. Cada tecla está enlazada en rc.xml a
//! `ForEach` + `MoveRelative` con un paso fijo. Un desplazamiento arbitrario se
//! descompone en dígitos de base 4 (pasos 1, 4, 16, 64, 256 px).

pub const SIZES: [i32; 5] = [1, 4, 16, 64, 256];
pub const NDIRS: usize = 4; // 0=izq 1=der 2=arriba 3=abajo
pub const NKEYS: usize = NDIRS * SIZES.len();
/// Teclas virtuales de zoom (F33 = acercar, F34 = alejar), tras las de movimiento.
pub const KEY_ZOOM_IN: usize = NKEYS;
pub const KEY_ZOOM_OUT: usize = NKEYS + 1;
/// Total de teclas del keymap virtual.
pub const TOTAL_KEYS: usize = NKEYS + 2;
/// Máximo de píxeles por eje y por "tick".
pub const MAX_PER_TICK: i32 = 1023;

/// Código evdev (el que viaja en el protocolo) de la tecla `idx`.
pub fn evdev_code(idx: usize) -> u32 {
    190 + idx as u32
}

pub fn keysym_name(idx: usize) -> String {
    format!("F{}", 13 + idx)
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

/// Keymap XKB mínimo (sin `include`, no depende de xkeyboard-config).
pub fn keymap() -> String {
    let mut codes = String::new();
    let mut syms = String::new();
    for i in 0..TOTAL_KEYS {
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
         xkb_symbols \"li\" {{\n  name[Group1] = \"labwc-infinite\";\n{syms}}};\n\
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
    }

    #[test]
    fn zoom_keys_are_distinct_and_in_keymap() {
        assert!(KEY_ZOOM_IN >= NKEYS && KEY_ZOOM_OUT > KEY_ZOOM_IN && KEY_ZOOM_OUT < TOTAL_KEYS);
        assert_eq!(keysym_name(KEY_ZOOM_IN), "F33");
        assert_eq!(keysym_name(KEY_ZOOM_OUT), "F34");
        let k = keymap();
        assert!(k.contains("F33") && k.contains("F34"));
        // el código evdev + 8 debe caber en el keymap (máximo 255)
        assert!(evdev_code(KEY_ZOOM_OUT) + 8 <= 255);
    }
}
