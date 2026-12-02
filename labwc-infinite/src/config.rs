//! Configuración sencilla `clave = valor` (sin dependencias).
//! Archivo: ~/.config/labwc-infinite/config

use std::path::PathBuf;

#[derive(Clone, Debug)]
pub struct Config {
    /// Píxeles de escritorio por milímetro recorrido en el touchpad.
    pub touchpad_speed: f64,
    /// Multiplicador del movimiento relativo del ratón.
    pub mouse_speed: f64,
    /// true: las ventanas siguen a los dedos (como el scroll "natural").
    pub natural: bool,
    /// Inercia al soltar los dedos.
    pub inertia: bool,
    /// Constante de tiempo de la inercia (ms). Más alto = se desliza más.
    pub inertia_tau_ms: f64,
    /// Botones del ratón que arrastran: left, middle, right.
    pub mouse_buttons: Vec<u16>,
    /// notify-send al activar/desactivar el modo infinito.
    pub notify: bool,
    /// Intervalo de actualización (ms) mientras hay movimiento.
    pub tick_ms: u64,
    /// Zoom de pantalla con Super + pellizco (dos dedos) o Super + rueda del ratón.
    pub zoom: bool,
    /// Milímetros de separación entre dedos por cada paso de zoom.
    pub zoom_pinch_mm: f64,
}

impl Default for Config {
    fn default() -> Self {
        Config {
            touchpad_speed: 12.0,
            mouse_speed: 1.0,
            natural: true,
            inertia: true,
            inertia_tau_ms: 220.0,
            mouse_buttons: vec![0x110],
            notify: true,
            tick_ms: 8,
            zoom: true,
            zoom_pinch_mm: 6.0,
        }
    }
}

pub fn default_path() -> PathBuf {
    let base = std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .or_else(|| std::env::var_os("HOME").map(|h| PathBuf::from(h).join(".config")))
        .unwrap_or_else(|| PathBuf::from("/etc"));
    base.join("labwc-infinite").join("config")
}

fn parse_bool(v: &str) -> Option<bool> {
    match v.to_ascii_lowercase().as_str() {
        "1" | "true" | "yes" | "si" | "sí" | "on" => Some(true),
        "0" | "false" | "no" | "off" => Some(false),
        _ => None,
    }
}

impl Config {
    pub fn parse(text: &str) -> Config {
        let mut c = Config::default();
        for (n, line) in text.lines().enumerate() {
            let line = line.split('#').next().unwrap_or("").trim();
            if line.is_empty() {
                continue;
            }
            let Some((k, v)) = line.split_once('=') else {
                eprintln!("config:{}: línea ignorada: {line}", n + 1);
                continue;
            };
            let (k, v) = (k.trim(), v.trim().trim_matches('"'));
            let f = || v.parse::<f64>().ok().filter(|x| x.is_finite());
            let ok = match k {
                "touchpad_speed" => f().filter(|x| *x > 0.0).map(|x| c.touchpad_speed = x),
                "mouse_speed" => f().filter(|x| *x > 0.0).map(|x| c.mouse_speed = x),
                "inertia_tau_ms" => f().filter(|x| *x > 0.0).map(|x| c.inertia_tau_ms = x),
                "natural" => parse_bool(v).map(|b| c.natural = b),
                "inertia" => parse_bool(v).map(|b| c.inertia = b),
                // Se aceptan claves antiguas sin reactivar el secuestro de entrada.
                "infinite_two_finger" | "grab_touchpad" | "grab_mouse" | "super_fingers" | "infinite_fingers" => Some(()),
                "notify" => parse_bool(v).map(|b| c.notify = b),
                "zoom" => parse_bool(v).map(|b| c.zoom = b),
                "zoom_pinch_mm" => f().filter(|x| (1.0..=100.0).contains(x)).map(|x| c.zoom_pinch_mm = x),
                "tick_ms" => v.parse::<u64>().ok().filter(|x| (2..=50).contains(x)).map(|x| c.tick_ms = x),
                "mouse_buttons" => {
                    let b: Vec<u16> = v
                        .split(',')
                        .filter_map(|s| match s.trim() {
                            "left" => Some(0x110),
                            "right" => Some(0x111),
                            "middle" => Some(0x112),
                            _ => None,
                        })
                        .collect();
                    if b.is_empty() { None } else { Some(c.mouse_buttons = b) }
                }
                _ => {
                    eprintln!("config:{}: clave desconocida '{k}'", n + 1);
                    Some(())
                }
            };
            if ok.is_none() {
                eprintln!("config:{}: valor inválido para '{k}': {v}", n + 1);
            }
        }
        c
    }

    pub fn load(path: &std::path::Path) -> Config {
        match std::fs::read_to_string(path) {
            Ok(t) => Config::parse(&t),
            Err(_) => Config::default(),
        }
    }
}

pub const EXAMPLE: &str = "\
# labwc-infinite — configuración (todas las claves son opcionales)

# Píxeles por milímetro de recorrido en el touchpad. Más alto = más rápido.
touchpad_speed = 12.0
# Multiplicador del ratón (arrastre sobre el escritorio vacío).
mouse_speed = 1.0
# true: las ventanas siguen a tus dedos. false: dirección invertida.
natural = true
# Inercia al soltar los dedos y su duración (ms).
inertia = true
inertia_tau_ms = 220

# Desliza exactamente tres dedos con Super o con el modo infinito activo.
# Nunca se captura el ratón ni el touchpad.
# Botones del ratón que arrastran el escritorio: left, middle, right
mouse_buttons = left

# Aviso con notify-send al activar/desactivar el modo infinito.
notify = true
# Intervalo de actualización en ms mientras hay movimiento (2-50).
tick_ms = 8

# Zoom de pantalla (lupa de Labwc): Super + pellizco de dos dedos o Super + rueda.
zoom = true
# Milímetros de pellizco por cada paso de zoom (1-100). Más bajo = más sensible.
zoom_pinch_mm = 6.0
";

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn example_parses_to_defaults() {
        let c = Config::parse(EXAMPLE);
        let d = Config::default();
        assert_eq!(c.touchpad_speed, d.touchpad_speed);
        assert_eq!(c.mouse_buttons, vec![0x110]);
        assert!(c.zoom && c.zoom_pinch_mm == d.zoom_pinch_mm);
    }

    #[test]
    fn zoom_options() {
        let c = Config::parse("zoom = no\nzoom_pinch_mm = 10\n");
        assert!(!c.zoom);
        assert_eq!(c.zoom_pinch_mm, 10.0);
        // valores fuera de rango se ignoran
        let c = Config::parse("zoom_pinch_mm = 0\n");
        assert_eq!(c.zoom_pinch_mm, 6.0);
    }

    #[test]
    fn overrides() {
        let c = Config::parse("natural = no\ninfinite_two_finger = yes\nmouse_buttons = left, middle\n");
        assert!(!c.natural);
        assert_eq!(c.mouse_buttons, vec![0x110, 0x112]);
    }
}
