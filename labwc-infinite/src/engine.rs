//! Demonio: lee evdev, interpreta gestos y mueve las ventanas.

use std::fs::File;
use std::io::{Read, Write};
use std::os::fd::AsRawFd;
use std::os::unix::net::UnixListener;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use crate::config::Config;
use crate::evdev::{self, Ev, Kind};
use crate::keys;
use crate::wl::{ForeignToplevels, VirtualKeyboard, get_output_geometry};

const MAX_SLOTS: usize = 16;
static STOP: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

#[derive(Clone, Copy, Default)]
struct Slot {
    active: bool,
    x: i32,
    y: i32,
    has_x: bool,
    has_y: bool,
}

struct Tp {
    mt: bool,
    slots: [Slot; MAX_SLOTS],
    cur: usize,
    tool: usize, // dedos según BTN_TOOL_*
    touch: bool,
    st_x: i32,
    st_y: i32,
    mm_x: f64, // unidades de dispositivo por mm
    mm_y: f64,
    last: Option<(f64, f64)>,
    last_fingers: usize,
    panning: bool,
    pinch_last: Option<f64>,
}

struct Dev {
    path: PathBuf,
    file: File,
    kind: Kind,
    meta: [bool; 2],
    btns: u32, // botones pulsados (BTN_LEFT.. como bits desde 0x110)
    rel: (i32, i32),
    tp: Tp,
    dead: bool,
}

impl Dev {
    fn fingers(&self) -> usize {
        let t = &self.tp;
        if t.mt {
            t.slots.iter().filter(|s| s.active).count().max(t.tool)
        } else {
            t.tool
        }
    }
}

#[derive(Clone, Copy)]
struct Anim {
    start: Instant,
    dur: Duration,
    target: (f64, f64),
    done: (f64, f64),
}

struct Shared {
    cfg: Config,
    super_down: bool,
    infinite: bool,
    desk_armed: bool,
    pending: (f64, f64),
    offset: (i64, i64),
    vel: (f64, f64),
    last_move: Instant,
    inertia: Option<(f64, f64)>,
    touch_active: bool,
    anim: Option<Anim>,
    vk: Option<VirtualKeyboard>,
    vk_retry: Instant,
    last_tick: Instant,
    state_file: PathBuf,
    layout_tiled: bool,
    quit: bool,
    // Zoom real de cámara: escala de salida + pan compensado.
    zoom: f64,
    zoom_pan: (f64, f64),
    cursor: (f64, f64),
    cursor_valid: bool,
    out_size: (f64, f64),
    last_zoom: Instant,
}

impl Shared {
    fn new(cfg: Config, state_file: PathBuf) -> Shared {
        let now = Instant::now();
        Shared {
            cfg,
            super_down: false,
            infinite: false,
            desk_armed: false,
            pending: (0.0, 0.0),
            offset: (0, 0),
            vel: (0.0, 0.0),
            last_move: now,
            inertia: None,
            touch_active: false,
            anim: None,
            vk: None,
            vk_retry: now,
            last_tick: now,
            state_file,
            layout_tiled: false,
            quit: false,
            zoom: 1.0,
            zoom_pan: (0.0, 0.0),
            cursor: (0.0, 0.0),
            cursor_valid: false,
            out_size: (0.0, 0.0),
            last_zoom: now,
        }
    }


    fn add_pan(&mut self, dx: f64, dy: f64, touch: bool) {
        if dx == 0.0 && dy == 0.0 {
            return;
        }
        let now = Instant::now();
        self.pending.0 += dx;
        self.pending.1 += dy;
        self.inertia = None;
        self.anim = None;
        if touch {
            let dt = now.duration_since(self.last_move).as_secs_f64().clamp(0.002, 0.1);
            self.vel.0 = 0.6 * self.vel.0 + 0.4 * dx / dt;
            self.vel.1 = 0.6 * self.vel.1 + 0.4 * dy / dt;
            self.touch_active = true;
        }
        self.last_move = now;
    }

    fn gesture_end(&mut self) {
        if !self.touch_active {
            return;
        }
        self.touch_active = false;
        let speed = (self.vel.0.powi(2) + self.vel.1.powi(2)).sqrt();
        let fresh = self.last_move.elapsed() < Duration::from_millis(70);
        if self.cfg.inertia && fresh && speed > 150.0 {
            self.inertia = Some(self.vel);
        }
        self.vel = (0.0, 0.0);
    }

    fn busy(&self) -> bool {
        self.inertia.is_some()
            || self.anim.is_some()
            || self.pending.0.abs() >= 1.0
            || self.pending.1.abs() >= 1.0
    }

    fn home(&mut self) {
        let target = (-(self.offset.0 as f64) - self.pending.0, -(self.offset.1 as f64) - self.pending.1);
        self.zoom_pan = (0.0, 0.0);
        self.inertia = None;
        self.anim = Some(Anim { start: Instant::now(), dur: Duration::from_millis(280), target, done: (0.0, 0.0) });
    }

    fn tick(&mut self) {
        let now = Instant::now();
        let dt = now.duration_since(self.last_tick).as_secs_f64().clamp(0.001, 0.1);
        self.last_tick = now;

        if let Some((vx, vy)) = self.inertia {
            let k = (-dt * 1000.0 / self.cfg.inertia_tau_ms).exp();
            let (nvx, nvy) = (vx * k, vy * k);
            self.pending.0 += nvx * dt;
            self.pending.1 += nvy * dt;
            self.inertia = if (nvx * nvx + nvy * nvy).sqrt() < 20.0 { None } else { Some((nvx, nvy)) };
        }
        if let Some(mut a) = self.anim {
            let t = (now.duration_since(a.start).as_secs_f64() / a.dur.as_secs_f64()).min(1.0);
            let p = 1.0 - (1.0 - t).powi(3);
            let want = (a.target.0 * p, a.target.1 * p);
            self.pending.0 += want.0 - a.done.0;
            self.pending.1 += want.1 - a.done.1;
            a.done = want;
            self.anim = if t >= 1.0 { None } else { Some(a) };
        }
        self.flush();
    }

    fn flush(&mut self) {
        let lim = keys::MAX_PER_TICK as f64;
        let ix = self.pending.0.clamp(-lim, lim).trunc() as i32;
        let iy = self.pending.1.clamp(-lim, lim).trunc() as i32;
        if ix == 0 && iy == 0 {
            return;
        }
        self.pending.0 -= ix as f64;
        self.pending.1 -= iy as f64;

        if self.vk.is_none() && Instant::now() >= self.vk_retry {
            match VirtualKeyboard::connect() {
                Ok(v) => self.vk = Some(v),
                Err(e) => {
                    eprintln!("labwc-infinite: sin teclado virtual: {e}");
                    self.vk_retry = Instant::now() + Duration::from_secs(2);
                }
            }
        }
        let Some(vk) = self.vk.as_mut() else {
            self.pending = (0.0, 0.0);
            return;
        };
        match vk.tap(&keys::decompose(ix, iy)) {
            Ok(()) => {
                self.offset.0 += ix as i64;
                self.offset.1 += iy as i64;
            }
            Err(e) => {
                eprintln!("labwc-infinite: error enviando teclas: {e}");
                self.vk = None;
                self.vk_retry = Instant::now() + Duration::from_secs(1);
                self.pending = (0.0, 0.0);
            }
        }
    }

    fn move_cursor(&mut self, dx: f64, dy: f64) {
        if !self.cursor_valid {
            if let Ok(g) = get_output_geometry() {
                self.out_size = (g.width as f64, g.height as f64);
                self.cursor = (self.out_size.0 / 2.0, self.out_size.1 / 2.0);
                self.cursor_valid = true;
            } else {
                return;
            }
        }
        self.cursor.0 = (self.cursor.0 + dx).clamp(0.0, self.out_size.0.max(1.0));
        self.cursor.1 = (self.cursor.1 + dy).clamp(0.0, self.out_size.1.max(1.0));
    }

    /// Cambia la escala de la salida y desplaza el lienzo para que el punto
    /// bajo el puntero (o el centro si aún no se movió) quede fijo en pantalla.
    fn zoom_by(&mut self, factor: f64) {
        if !(factor.is_finite() && factor > 0.0) {
            return;
        }
        if self.last_zoom.elapsed() < Duration::from_millis(120) {
            return;
        }
        let new = (self.zoom * factor).clamp(0.5, 2.0);
        if (new - self.zoom).abs() < 0.005 {
            return;
        }
        let Ok(geo) = get_output_geometry() else { return };
        if !self.cursor_valid {
            self.cursor = (geo.width as f64 / 2.0, geo.height as f64 / 2.0);
            self.cursor_valid = true;
            self.out_size = (geo.width as f64, geo.height as f64);
        }
        if !set_output_scale(&geo.name, new) {
            eprintln!(
                "labwc-infinite: wlr-randr no pudo aplicar output={:?} scale={new:.3}",
                geo.name
            );
            return;
        }
        let old = self.zoom;
        let dx = self.cursor.0 * (old / new - 1.0);
        let dy = self.cursor.1 * (old / new - 1.0);
        self.zoom = new;
        self.zoom_pan.0 += dx;
        self.zoom_pan.1 += dy;
        self.out_size = (geo.width as f64 * old / new, geo.height as f64 * old / new);
        self.cursor.0 = (self.cursor.0 * old / new).clamp(0.0, self.out_size.0.max(1.0));
        self.cursor.1 = (self.cursor.1 * old / new).clamp(0.0, self.out_size.1.max(1.0));
        self.last_zoom = Instant::now();
        self.add_pan(dx, dy, false);
        let _ = std::fs::write(&self.state_file, format!("on\nzoom={:.3}\n", self.zoom));
    }

    /// Vuelve a 1.0x deshaciendo el pan acumulado por el zoom, pero sin tocar
    /// el desplazamiento manual del lienzo ni las coordenadas lógicas.
    fn zoom_reset(&mut self) {
        if (self.zoom - 1.0).abs() < 0.005 {
            return;
        }
        let Ok(geo) = get_output_geometry() else { return };
        let old = self.zoom;
        if !set_output_scale(&geo.name, 1.0) {
            eprintln!("labwc-infinite: wlr-randr no pudo volver a scale=1.0");
            return;
        }
        let undo = self.zoom_pan;
        self.zoom = 1.0;
        self.zoom_pan = (0.0, 0.0);
        self.add_pan(-undo.0, -undo.1, false);
        self.out_size = (geo.width as f64 * old, geo.height as f64 * old);
        self.cursor.0 = (self.cursor.0 * old).clamp(0.0, self.out_size.0.max(1.0));
        self.cursor.1 = (self.cursor.1 * old).clamp(0.0, self.out_size.1.max(1.0));
        self.last_zoom = Instant::now();
        let _ = std::fs::write(&self.state_file, "off\n");
        notify(&self.cfg, "Zoom 1.0x; coordenadas lógicas restauradas");
    }

    fn set_infinite(&mut self, on: bool) {
        if self.infinite == on {
            return;
        }
        self.infinite = on;
        self.desk_armed = false;
        let _ = std::fs::write(&self.state_file, if on { "on\n" } else { "off\n" });
        if self.cfg.notify {
            let msg = if on { "Escritorio infinito: ACTIVADO" } else { "Escritorio infinito: desactivado" };
            if let Ok(mut child) = std::process::Command::new("notify-send")
                .args(["-a", "labwc-infinite", "-u", "low", "-t", "1500", msg])
                .stdin(std::process::Stdio::null())
                .stdout(std::process::Stdio::null())
                .stderr(std::process::Stdio::null())
                .spawn()
            {
                std::thread::spawn(move || {
                    let _ = child.wait();
                });
            }
        }
    }
}

fn open_dev(path: PathBuf) -> Option<Dev> {
    let o = evdev::open_classify(&path)?;
    let mut tp = Tp {
        mt: o.multitouch,
        slots: [Slot::default(); MAX_SLOTS],
        cur: 0,
        tool: 0,
        touch: false,
        st_x: 0,
        st_y: 0,
        mm_x: 0.0,
        mm_y: 0.0,
        last: None,
        last_fingers: 0,
        panning: false,
        pinch_last: None,
    };
    let mut meta = [false; 2];
    if o.kind == Kind::Touchpad {
        let (cx, cy) = if o.multitouch {
            (evdev::ABS_MT_POSITION_X, evdev::ABS_MT_POSITION_Y)
        } else {
            (evdev::ABS_X, evdev::ABS_Y)
        };
        let (rx, ry) = (evdev::abs_range(&o.file, cx), evdev::abs_range(&o.file, cy));
        // Sin resolución declarada: suponer un touchpad de ~90 x 55 mm.
        tp.mm_x = if rx.res > 0 { rx.res as f64 } else { ((rx.max - rx.min).max(1)) as f64 / 90.0 };
        tp.mm_y = if ry.res > 0 { ry.res as f64 } else { ((ry.max - ry.min).max(1)) as f64 / 55.0 };
    }
    if o.kind == Kind::Keyboard {
        meta = [evdev::key_is_down(&o.file, evdev::KEY_LEFTMETA), evdev::key_is_down(&o.file, evdev::KEY_RIGHTMETA)];
    }
    Some(Dev { path, file: o.file, kind: o.kind, meta, btns: 0, rel: (0, 0), tp, dead: false })
}

fn handle_events(d: &mut Dev, evs: &[Ev], sh: &mut Shared) {
    for e in evs {
        if sh.super_down && d.kind != Kind::Keyboard && e.typ == evdev::EV_KEY
            && (0x110..0x118).contains(&e.code) && e.value == 1
        {
            sh.pending = (0.0, 0.0);
            sh.inertia = None;
            sh.anim = None;
        }
        match (e.typ, d.kind) {
            (evdev::EV_KEY, Kind::Keyboard) => {
                if e.value != 2 {
                    match e.code {
                        evdev::KEY_LEFTMETA => d.meta[0] = e.value != 0,
                        evdev::KEY_RIGHTMETA => d.meta[1] = e.value != 0,
                        _ => {}
                    }
                }
            }
            (evdev::EV_KEY, Kind::Mouse) | (evdev::EV_KEY, Kind::Touchpad) => {
                let down = e.value != 0;
                if (0x110..0x118).contains(&e.code) {
                    let bit = 1u32 << (e.code - 0x110);
                    if down { d.btns |= bit } else { d.btns &= !bit }
                } else if d.kind == Kind::Touchpad {
                    match e.code {
                        evdev::BTN_TOUCH => d.tp.touch = down,
                        evdev::BTN_TOOL_FINGER if down => d.tp.tool = 1,
                        evdev::BTN_TOOL_DOUBLETAP if down => d.tp.tool = 2,
                        evdev::BTN_TOOL_TRIPLETAP if down => d.tp.tool = 3,
                        evdev::BTN_TOOL_QUADTAP if down => d.tp.tool = 4,
                        evdev::BTN_TOOL_QUINTTAP if down => d.tp.tool = 5,
                        evdev::BTN_TOOL_FINGER
                        | evdev::BTN_TOOL_DOUBLETAP
                        | evdev::BTN_TOOL_TRIPLETAP
                        | evdev::BTN_TOOL_QUADTAP
                        | evdev::BTN_TOOL_QUINTTAP => {
                            // Al soltar un nivel, el siguiente BTN_TOOL activo lo fija; si era el actual, 0.
                            let lvl = match e.code {
                                evdev::BTN_TOOL_FINGER => 1,
                                evdev::BTN_TOOL_DOUBLETAP => 2,
                                evdev::BTN_TOOL_TRIPLETAP => 3,
                                evdev::BTN_TOOL_QUADTAP => 4,
                                _ => 5,
                            };
                            if d.tp.tool == lvl {
                                d.tp.tool = 0;
                            }
                        }
                        _ => {}
                    }
                }
            }
            (evdev::EV_REL, Kind::Mouse | Kind::Touchpad) => match e.code {
                evdev::REL_X => d.rel.0 += e.value,
                evdev::REL_Y => d.rel.1 += e.value,
                // Super + rueda: zoom real centrado en el puntero.
                0x08 => {
                    if sh.super_down && e.value != 0 {
                        let f = if e.value > 0 { 1.15 } else { 1.0 / 1.15 };
                        sh.zoom_by(f);
                    }
                }
                // REL_WHEEL_HI_RES (0x0b): alta resolución, 120 = una muesca.
                0x0b => {
                    if sh.super_down && e.value != 0 {
                        let f = if e.value > 0 { 1.15 } else { 1.0 / 1.15 };
                        sh.zoom_by(f);
                    }
                }
                _ => {}
            },
            (evdev::EV_ABS, Kind::Touchpad) => {
                let t = &mut d.tp;
                match e.code {
                    evdev::ABS_MT_SLOT if t.mt => t.cur = (e.value.max(0) as usize).min(MAX_SLOTS - 1),
                    evdev::ABS_MT_TRACKING_ID if t.mt => {
                        let s = &mut t.slots[t.cur];
                        if e.value < 0 {
                            *s = Slot::default();
                        } else {
                            *s = Slot { active: true, ..Slot::default() };
                        }
                    }
                    evdev::ABS_MT_POSITION_X if t.mt => {
                        let s = &mut t.slots[t.cur];
                        s.x = e.value;
                        s.has_x = true;
                    }
                    evdev::ABS_MT_POSITION_Y if t.mt => {
                        let s = &mut t.slots[t.cur];
                        s.y = e.value;
                        s.has_y = true;
                    }
                    evdev::ABS_X if !t.mt => t.st_x = e.value,
                    evdev::ABS_Y if !t.mt => t.st_y = e.value,
                    _ => {}
                }
            }
            (evdev::EV_SYN, _) if e.code == evdev::SYN_DROPPED => {
                // Se perdieron eventos: reiniciar el estado del gesto.
                d.tp.slots = [Slot::default(); MAX_SLOTS];
                d.tp.tool = 0;
                d.tp.last = None;
                d.btns = 0;
                d.rel = (0, 0);
            }
            (evdev::EV_SYN, _) if e.code == evdev::SYN_REPORT => on_report(d, sh),
            _ => {}
        }
    }
}

fn on_report(d: &mut Dev, sh: &mut Shared) {
    match d.kind {
        Kind::Touchpad => {
            let fingers = d.fingers();
            // Pellizco de dos dedos (en modo infinito o con Super): zoom real.
            if fingers == 2 && d.btns == 0 && (sh.super_down || sh.infinite) {
                let mut pts = [(0.0f64, 0.0f64); 2];
                let mut n = 0usize;
                if d.tp.mt {
                    for s in d.tp.slots.iter().filter(|s| s.active && s.has_x && s.has_y) {
                        if n < 2 {
                            pts[n] = (s.x as f64, s.y as f64);
                            n += 1;
                        }
                    }
                }
                if n == 2 {
                    let dist = ((pts[1].0 - pts[0].0).powi(2) + (pts[1].1 - pts[0].1).powi(2)).sqrt();
                    if let Some(last) = d.tp.pinch_last {
                        if last > 1.0 && dist > 0.0 {
                            let ratio = dist / last;
                            if ratio > 1.07 {
                                sh.zoom_by(1.15);
                            } else if ratio < 0.93 {
                                sh.zoom_by(1.0 / 1.15);
                            }
                        }
                    }
                    d.tp.pinch_last = Some(dist);
                }
                d.tp.last = None;
                d.tp.last_fingers = 0;
                d.tp.panning = false;
                return;
            }
            d.tp.pinch_last = None;
            let gesture = fingers == 3 && d.btns == 0 && (sh.super_down || sh.infinite);
            let cen = if d.tp.mt {
                let (mut n, mut sx, mut sy) = (0.0, 0.0, 0.0);
                for s in d.tp.slots.iter().filter(|s| s.active && s.has_x && s.has_y) {
                    n += 1.0;
                    sx += s.x as f64;
                    sy += s.y as f64;
                }
                if n > 0.0 { Some((sx / n, sy / n)) } else { None }
            } else if fingers > 0 {
                Some((d.tp.st_x as f64, d.tp.st_y as f64))
            } else {
                None
            };
            if gesture {
                if let (Some(c), Some(l)) = (cen, d.tp.last) {
                    if d.tp.last_fingers == fingers {
                        let sign = if sh.cfg.natural { 1.0 } else { -1.0 };
                        let k = sh.cfg.touchpad_speed * sign;
                        sh.add_pan((c.0 - l.0) / d.tp.mm_x * k, (c.1 - l.1) / d.tp.mm_y * k, true);
                    }
                }
                d.tp.last = cen;
                d.tp.last_fingers = fingers;
                d.tp.panning = true;
            } else {
                d.tp.last = None;
                d.tp.last_fingers = 0;
                if d.tp.panning {
                    d.tp.panning = false;
                    sh.gesture_end();
                }
            }
        }
        Kind::Mouse => {
            let (rx, ry) = std::mem::take(&mut d.rel);
            if rx != 0 || ry != 0 {
                sh.move_cursor(rx as f64, ry as f64);
            }
            let mask = sh.cfg.mouse_buttons.iter().fold(0u32, |m, c| m | 1 << (c - 0x110));
            let pressed = d.btns & mask != 0;
            if !pressed {
                sh.desk_armed = false;
            }
            if pressed && (!sh.super_down && sh.infinite && sh.desk_armed) && (rx != 0 || ry != 0) {
                sh.add_pan(rx as f64 * sh.cfg.mouse_speed, ry as f64 * sh.cfg.mouse_speed, false);
            }
        }
        Kind::Keyboard => {}
    }
}


/// Aplica la escala de una salida con wlr-randr (protocolo output-management).
/// Se usa una utilidad externa pequeña para no duplicar todo el cliente
/// zwlr_output_manager_v1 dentro del demonio.
fn output_scale_with(cmd: &Path, name: &str) -> Option<f64> {
    let out = std::process::Command::new(cmd)
        .args(["--output", name])
        .stdin(std::process::Stdio::null())
        .output()
        .ok()?;
    let text = String::from_utf8_lossy(&out.stdout);
    text.lines()
        .find_map(|line| line.trim().strip_prefix("Scale:"))
        .and_then(|v| v.trim().parse::<f64>().ok())
}

fn set_output_scale(name: &str, scale: f64) -> bool {
    let value = format!("{scale:.4}");
    let mut candidates: Vec<PathBuf> = vec![PathBuf::from("wlr-randr")];
    if let Some(home) = std::env::var_os("HOME") {
        candidates.push(PathBuf::from(home).join(".local/bin/wlr-randr"));
    }
    for cmd in candidates {
        let _ = std::process::Command::new(&cmd)
            .args(["--output", name, "--scale", &value])
            .stdin(std::process::Stdio::null())
            .output();
        // labwc/wlroots aplica la escala de forma asíncrona y algunas
        // versiones de wlr-randr devuelven un código distinto de cero aunque
        // el cambio ya se haya aplicado: se comprueba leyendo la escala.
        for _ in 0..5 {
            std::thread::sleep(Duration::from_millis(40));
            if let Some(actual) = output_scale_with(&cmd, name) {
                if (actual - scale).abs() <= 0.02 {
                    return true;
                }
            }
        }
    }
    false
}

pub fn socket_path() -> PathBuf {
    let rt = std::env::var_os("XDG_RUNTIME_DIR").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("/dev/null"));
    rt.join("labwc-infinite.sock")
}

fn notify(cfg: &Config, msg: &str) {
    if !cfg.notify {
        return;
    }
    if let Ok(mut child) = std::process::Command::new("notify-send")
        .args(["-a", "labwc-infinite", "-u", "low", "-t", "2000", msg])
        .stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null())
        .spawn()
    {
        std::thread::spawn(move || {
            let _ = child.wait();
        });
    }
}

/// Restaura el lienzo y acomoda las ventanas del escritorio actual en tiling.
/// Se ejecuta en un hilo aparte para no bloquear los gestos del demonio.
fn config_home() -> PathBuf {
    std::env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .filter(|p| p.is_absolute())
        .unwrap_or_else(|| {
            let home = std::env::var_os("HOME").unwrap_or_default();
            PathBuf::from(home).join(".config")
        })
}

/// Último `<gap>` de un fragmento XML (labwc permite repetirlo).
fn xml_gap(text: &str) -> Option<i32> {
    let mut rest = text;
    let mut last = None;
    while let Some(i) = rest.find("<gap>") {
        let after = &rest[i + 5..];
        let Some(end) = after.find('<') else { break };
        if let Ok(v) = after[..end].trim().parse::<i32>() {
            last = Some(v);
        }
        rest = after;
    }
    last
}

/// rc.gap real: rc.xml y después conf.d/*.xml en orden alfabético (el último
/// valor es el que labwc aplica). Nunca se asume un valor fijo.
fn detect_gap() -> i32 {
    let dir = config_home().join("labwc");
    let mut gap = 4;
    if let Ok(text) = std::fs::read_to_string(dir.join("rc.xml")) {
        if let Some(v) = xml_gap(&text) {
            gap = v;
        }
    }
    let mut files: Vec<PathBuf> = std::fs::read_dir(dir.join("conf.d"))
        .map(|rd| {
            rd.flatten()
                .map(|e| e.path())
                .filter(|p| p.extension().is_some_and(|x| x == "xml"))
                .collect()
        })
        .unwrap_or_default();
    files.sort();
    for f in files {
        if let Ok(text) = std::fs::read_to_string(f) {
            if let Some(v) = xml_gap(&text) {
                gap = v;
            }
        }
    }
    gap.clamp(0, 64)
}

fn json_number(text: &str, key: &str) -> Option<i32> {
    let pat = format!("\"{key}\"");
    let mut rest = text;
    while let Some(i) = rest.find(&pat) {
        let after = &rest[i + pat.len()..];
        if let Some(colon) = after.find(':') {
            let value = &after[colon + 1..];
            let start = value
                .find(|c: char| c == '-' || c.is_ascii_digit())?;
            let v = &value[start..];
            let end = v
                .find(|c: char| !(c == '-' || c.is_ascii_digit()))
                .unwrap_or(v.len());
            if let Ok(n) = v[..end].parse::<i32>() {
                return Some(n);
            }
        }
        rest = after;
    }
    None
}

fn json_string(text: &str, key: &str) -> Option<String> {
    let pat = format!("\"{key}\"");
    let i = text.find(&pat)?;
    let after = &text[i + pat.len()..];
    let colon = after.find(':')?;
    let value = &after[colon + 1..];
    let q1 = value.find('"')?;
    let value = &value[q1 + 1..];
    let q2 = value.find('"')?;
    Some(value[..q2].to_string())
}

fn process_running(name: &str) -> bool {
    let Ok(rd) = std::fs::read_dir("/proc") else {
        return false;
    };
    for entry in rd.flatten() {
        let pid = entry.file_name();
        if !pid.to_string_lossy().chars().all(|c| c.is_ascii_digit()) {
            continue;
        }
        if std::fs::read_to_string(entry.path().join("comm"))
            .map(|s| s.trim() == name)
            .unwrap_or(false)
        {
            return true;
        }
    }
    false
}

/// Espacio que Waybar reserva (altura + margen). Solo se descuenta si Waybar
/// está ejecutándose; si está oculta, el área usable es toda la salida.
fn waybar_inset(output_height: i32) -> (i32, bool) {
    if !process_running("waybar") {
        return (0, false);
    }
    let dir = config_home().join("waybar");
    let mode = std::fs::read_to_string(dir.join("estado"))
        .map(|s| s.trim().to_string())
        .unwrap_or_default();
    let mut cfg = match mode.as_str() {
        "pequena" | "pequeña" | "small" => dir.join("pequena/config.jsonc"),
        _ => dir.join("larga/config.jsonc"),
    };
    if !cfg.is_file() {
        cfg = dir.join("config.jsonc");
    }
    let Ok(text) = std::fs::read_to_string(cfg) else {
        return (32, false);
    };
    let height = json_number(&text, "height")
        .unwrap_or(26)
        .clamp(0, output_height / 2);
    let top = json_string(&text, "position").as_deref() == Some("top");
    let margin = json_number(
        &text,
        if top { "margin-top" } else { "margin-bottom" },
    )
    .unwrap_or(0)
    .max(0);
    ((height + margin).clamp(0, output_height / 2), top)
}

fn tap_sync(vk: &mut VirtualKeyboard, taps: &[usize]) -> Result<(), String> {
    vk.tap(taps)?;
    vk.sync()
}

fn tap_shift_sync(vk: &mut VirtualKeyboard, taps: &[usize]) -> Result<(), String> {
    vk.tap_shift(taps)?;
    vk.sync()
}

fn tap_ctrl_sync(vk: &mut VirtualKeyboard, taps: &[usize]) -> Result<(), String> {
    vk.tap_ctrl(taps)?;
    vk.sync()
}

fn reset_desktop(cfg: Config, offset: (i64, i64)) {
    let mut vk = match VirtualKeyboard::connect() {
        Ok(v) => v,
        Err(e) => {
            eprintln!("labwc-infinite: reset sin teclado virtual: {e}");
            notify(&cfg, &format!("No se pudo preparar el reset: {e}"));
            return;
        }
    };

    // 1. Deshace maximizados, mosaicos y devuelve cada ventana a su
    //    geometría flotante original (sin perderla: SnapToEdge center la
    //    guarda como natural_geometry antes de acomodar).
    if let Err(e) = tap_sync(&mut vk, &[keys::RESET_ALL]) {
        eprintln!("labwc-infinite: reset al restaurar: {e}");
        notify(&cfg, "No se pudieron restaurar las ventanas");
        return;
    }

    // 2. Vuelve al origen del lienzo. El desplazamiento total se aplica en
    //    trozos de 1023 px para no desbordar la codificación de teclas.
    let (mut dx, mut dy) = offset;
    while dx != 0 || dy != 0 {
        let sx = (-dx).clamp(-1023, 1023) as i32;
        let sy = (-dy).clamp(-1023, 1023) as i32;
        let taps = keys::decompose(sx, sy);
        if !taps.is_empty() {
            if let Err(e) = tap_sync(&mut vk, &taps) {
                eprintln!("labwc-infinite: reset al volver al origen: {e}");
                break;
            }
        }
        dx += sx as i64;
        dy += sy as i64;
    }

    let mut ft = match ForeignToplevels::connect() {
        Ok(f) => f,
        Err(e) => {
            eprintln!("labwc-infinite: reset sin foreign-toplevel: {e}");
            notify(&cfg, "Escritorio restaurado; no se pudo acomodar");
            return;
        }
    };
    if let Err(e) = ft.refresh() {
        eprintln!("labwc-infinite: reset al refrescar: {e}");
        notify(&cfg, "No se pudo leer el estado de las ventanas");
        return;
    }

    // 3. Enumera TODAS las ventanas del escritorio actual (sin tope fijo).
    //    NextWindowImmediate con workspace=current solo recorre este
    //    escritorio, así que el ciclo termina al volver a la primera.
    let mut start = ft.active();
    if start.is_none() && tap_sync(&mut vk, &[keys::NEXT_WINDOW]).is_ok() {
        let _ = ft.refresh();
        start = ft.active();
    }
    let Some(start) = start else {
        notify(&cfg, "No hay ventanas que acomodar");
        return;
    };
    let mut order = vec![start];
    let mut guard = 0usize;
    loop {
        guard += 1;
        if guard > 4096 {
            break;
        }
        if tap_sync(&mut vk, &[keys::NEXT_WINDOW]).is_err() || ft.refresh().is_err() {
            break;
        }
        match ft.active() {
            Some(next) if next != start && !order.contains(&next) => order.push(next),
            _ => break,
        }
    }

    let n = order.len();
    if n == 0 {
        notify(&cfg, "No hay ventanas que acomodar");
        return;
    }
    eprintln!("labwc-infinite: reset: {n} ventana(s) en el escritorio actual");

    // 4. Geometría real de la salida (lógica, escalado incluido). Nada de
    //    1366x768 fijo: si no se puede leer, se avisa y no se toca nada más.
    let output = match get_output_geometry() {
        Ok(g) => g,
        Err(e) => {
            eprintln!("labwc-infinite: reset sin geometría de salida: {e}");
            notify(&cfg, "Escritorio restaurado; no se pudo detectar la pantalla");
            return;
        }
    };
    let gap = detect_gap();
    let (inset, top) = waybar_inset(output.height);
    let ux = output.x;
    let mut uy = output.y;
    let uw = output.width;
    let mut uh = output.height;
    if top {
        uy += inset;
        uh -= inset;
    } else {
        uh -= inset;
    }
    let outer_w = uw - 2 * gap;
    let outer_h = uh - 2 * gap;
    if outer_w <= 0 || outer_h <= 0 {
        notify(&cfg, "Área usable demasiado pequeña");
        return;
    }

    let (cols, rows) = calculate_grid(n, outer_w, outer_h, gap);
    let tile_w = (outer_w - (cols - 1) * gap) / cols;
    let tile_h = (outer_h - (rows - 1) * gap) / rows;
    if tile_w <= 0 || tile_h <= 0 {
        notify(&cfg, "Área usable demasiado pequeña");
        return;
    }
    eprintln!(
        "labwc-infinite: salida {} {}x{} en ({},{}), grid {}x{}, tile {}x{}, usable {}x{} en ({},{}), gap {}",
        output.name, output.width, output.height, output.x, output.y,
        cols, rows, tile_w, tile_h, uw, uh, ux, uy, gap
    );

    for (idx, id) in order.iter().enumerate() {
        if let Err(e) = ft.activate(*id) {
            eprintln!("labwc-infinite: reset: no se pudo activar {id}: {e}");
            continue;
        }
        // SnapToEdge center llena el área usable y guarda la posición
        // flotante actual como geometría natural.
        if let Err(e) = tap_sync(&mut vk, &[keys::SNAP_CENTER]) {
            eprintln!("labwc-infinite: reset: SnapToEdge falló: {e}");
            break;
        }
        let col = idx as i32 % cols;
        let row = idx as i32 / cols;

        // Achica desde el área completa al tamaño de baldosa. Ambos ejes se
        // ajustan desde la esquina superior izquierda con ResizeRelative.
        let shrink_r = outer_w - tile_w;
        let shrink_b = outer_h - tile_h;
        if shrink_r > 0 || shrink_b > 0 {
            let taps = keys::decompose_resize(0, shrink_r, 0, shrink_b);
            if let Err(e) = tap_ctrl_sync(&mut vk, &taps) {
                eprintln!("labwc-infinite: reset: ResizeRelative falló: {e}");
                break;
            }
        }

        // Mueve solo la ventana activa (S-F13..S-F32) a su celda, respetando
        // el hueco actual entre baldosas.
        let mx = col * (tile_w + gap);
        let my = row * (tile_h + gap);
        if mx > 0 || my > 0 {
            let taps = keys::decompose(mx, my);
            if let Err(e) = tap_shift_sync(&mut vk, &taps) {
                eprintln!("labwc-infinite: reset: MoveRelative falló: {e}");
                break;
            }
        }
    }

    let _ = ft.activate(start);
    notify(
        &cfg,
        &format!("{n} ventana(s) acomodada(s) en grid {}x{}", cols, rows),
    );
}

/// Calcula el grid óptimo (cols, rows) para n ventanas en un área exterior
/// `outer_w x outer_h`, descontando `gap` entre baldosas. Sin límite de n.
fn calculate_grid(n: usize, outer_w: i32, outer_h: i32, gap: i32) -> (i32, i32) {
    if n == 0 {
        return (1, 1);
    }
    let mut best = (1, n as i32);
    let mut best_score = f64::MAX;
    for cols in 1..=n {
        let cols_i = cols as i32;
        let rows_i = ((n + cols - 1) / cols) as i32;
        let tw = (outer_w - (cols_i - 1) * gap) / cols_i;
        let th = (outer_h - (rows_i - 1) * gap) / rows_i;
        if tw <= 0 || th <= 0 {
            continue;
        }
        let ar = tw as f64 / th as f64;
        let aspect = (ar - 16.0 / 9.0).abs();
        let empty = (cols_i * rows_i - n as i32) as f64;
        let score = aspect * 1000.0 + empty * 50.0;
        if score < best_score {
            best_score = score;
            best = (cols_i, rows_i);
        }
    }
    best
}

fn handle_ctl(line: &str, devs: &[Dev], sh: &mut Shared) -> String {
    let mut it = line.split_whitespace();
    match it.next() {
        Some("toggle") => {
            let on = !sh.infinite;
            sh.set_infinite(on);
            format!("infinite={}", if sh.infinite { "on" } else { "off" })
        }
        Some("on") => {
            sh.set_infinite(true);
            "infinite=on".into()
        }
        Some("off") => {
            sh.set_infinite(false);
            "infinite=off".into()
        }
        Some("home") => {
            sh.home();
            "ok".into()
        }
        Some("reset") => {
            // Siempre restaura y acomoda en tiling (una sola pulsación).
            // El desplazamiento del lienzo se aplica dentro del hilo con las
            // teclas reales, no animado: así el mosaico parte de posiciones
            // estables y no se mezcla con la animación.
            sh.layout_tiled = true;
            let offset = (sh.offset.0, sh.offset.1);
            sh.offset = (0, 0);
            sh.zoom_pan = (0.0, 0.0);
            sh.pending = (0.0, 0.0);
            sh.inertia = None;
            sh.anim = None;
            sh.touch_active = false;
            sh.vel = (0.0, 0.0);
            let cfg = sh.cfg.clone();
            std::thread::spawn(move || reset_desktop(cfg, offset));
            "reset=tiling".into()
        }
        Some("zoom-in") => {
            sh.zoom_by(1.15);
            format!("zoom={:.3}", sh.zoom)
        }
        Some("zoom-out") => {
            sh.zoom_by(1.0 / 1.15);
            format!("zoom={:.3}", sh.zoom)
        }
        Some("zoom-reset") => {
            sh.zoom_reset();
            format!("zoom={:.3}", sh.zoom)
        }
        Some("zoom") => match it.next() {
            Some("in") => { sh.zoom_by(1.15); format!("zoom={:.3}", sh.zoom) }
            Some("out") => { sh.zoom_by(1.0 / 1.15); format!("zoom={:.3}", sh.zoom) }
            Some("reset") => { sh.zoom_reset(); format!("zoom={:.3}", sh.zoom) }
            Some(v) => match v.parse::<f64>() {
                Ok(f) if f.is_finite() && (0.5..=2.0).contains(&f) => {
                    sh.zoom_by(f / sh.zoom);
                    format!("zoom={:.3}", sh.zoom)
                }
                _ => "error: uso: zoom in|out|reset|FACTOR".into(),
            },
            None => "error: uso: zoom in|out|reset|FACTOR".into(),
        },
        Some("coords") => format!("[x{} y{}]", -sh.offset.0, -sh.offset.1),
        Some("pan") => {
            let dx = it.next().and_then(|s| s.parse::<f64>().ok());
            let dy = it.next().and_then(|s| s.parse::<f64>().ok());
            match (dx, dy) {
                (Some(x), Some(y)) if x.is_finite() && y.is_finite() => {
                    sh.add_pan(x, y, false);
                    "ok".into()
                }
                _ => "error: uso: pan DX DY".into(),
            }
        }
        Some("desktop-press") => {
            // labwc avisa de que se pulsó el botón sobre el escritorio vacío.
            let mask = sh.cfg.mouse_buttons.iter().fold(0u32, |m, c| m | 1 << (c - 0x110));
            if sh.infinite && !sh.super_down && devs.iter().any(|d| d.kind == Kind::Mouse && d.btns & mask != 0) {
                sh.desk_armed = true;
            }
            "ok".into()
        }
        Some("windows") => match ForeignToplevels::connect() {
            Ok(mut ft) => match ft.refresh() {
                Ok(()) => {
                    let dump = ft.dump();
                    if dump.is_empty() {
                        "sin ventanas".into()
                    } else {
                        dump
                    }
                }
                Err(e) => format!("error: {e}"),
            },
            Err(e) => format!("error: {e}"),
        },
        Some("status") => format!(
            "infinite={} layout={} super={} offset={},{} zoom={:.3} cursor={:.0},{:.0} devices={}",
            if sh.infinite { "on" } else { "off" },
            if sh.layout_tiled { "tiling" } else { "floating" },
            sh.super_down,
            sh.offset.0,
            sh.offset.1,
            sh.zoom,
            sh.cursor.0,
            sh.cursor.1,
            devs.iter()
                .map(|d| format!("{:?}:{}", d.kind, d.path.display()))
                .collect::<Vec<_>>()
                .join(",")
        ),
        Some("quit") => {
            sh.quit = true;
            "bye".into()
        }
        _ => "error: comando desconocido (toggle|on|off|home|reset|pan DX DY|zoom in|out|reset|FACTOR|coords|status|quit)".into(),
    }
}

pub fn run(cfg: Config) -> Result<(), String> {
    unsafe {
        // SIGCHLD en SIG_DFL permite que Command::output() espere a wlr-randr.
        // Los notify-send se recogen en un hilo aparte para no dejar zombis.
        libc::signal(libc::SIGCHLD, libc::SIG_DFL);
        libc::signal(libc::SIGPIPE, libc::SIG_IGN);
    }
    let sock = socket_path();
    if !sock.parent().is_some_and(|p| p.is_absolute() && p.is_dir()) {
        return Err("XDG_RUNTIME_DIR no está disponible; inicia una sesión Wayland normal".into());
    }
    if std::os::unix::net::UnixStream::connect(&sock).is_ok() {
        return Err("ya hay un demonio en ejecución".into());
    }
    let _ = std::fs::remove_file(&sock);
    let listener = UnixListener::bind(&sock).map_err(|e| format!("no se pudo crear {}: {e}", sock.display()))?;
    use std::os::unix::fs::PermissionsExt;
    std::fs::set_permissions(&sock, std::fs::Permissions::from_mode(0o600)).map_err(|e| e.to_string())?;
    listener.set_nonblocking(true).map_err(|e| e.to_string())?;

    let state_file = sock.with_file_name("labwc-infinite.state");
    let _ = std::fs::write(&state_file, "off\n");

    let now = Instant::now();
    let mut sh = Shared::new(cfg, state_file);
    let mut devs: Vec<Dev> = Vec::new();
    let mut next_scan = now;
    let mut warned_perm = false;

    // SIGTERM/SIGINT: salir limpiamente (el kernel libera los EVIOCGRAB al cerrar los fds).
    extern "C" fn on_sig(_: libc::c_int) {
        STOP.store(true, std::sync::atomic::Ordering::Relaxed);
    }
    unsafe {
        libc::signal(libc::SIGTERM, on_sig as *const () as usize);
        libc::signal(libc::SIGINT, on_sig as *const () as usize);
    }

    eprintln!("labwc-infinite: demonio iniciado ({})", sock.display());
    let mut evbuf: Vec<Ev> = Vec::new();
    let mut fds: Vec<libc::pollfd> = Vec::new();

    while !sh.quit && !STOP.load(std::sync::atomic::Ordering::Relaxed) {
        if Instant::now() >= next_scan {
            next_scan = Instant::now() + Duration::from_secs(5);
            let nodes = evdev::list_event_nodes();
            let mut denied = 0;
            for p in nodes {
                if devs.iter().any(|d| d.path == p) {
                    continue;
                }
                if std::fs::File::open(&p).is_err() {
                    denied += 1;
                    continue;
                }
                if let Some(d) = open_dev(p) {
                    eprintln!("labwc-infinite: {:?} -> {}", d.kind, d.path.display());
                    devs.push(d);
                }
            }
            if denied > 0 && devs.is_empty() && !warned_perm {
                warned_perm = true;
                eprintln!("labwc-infinite: sin permiso para leer /dev/input/event* — añade tu usuario al grupo 'input' y vuelve a iniciar sesión");
            }
            sh.super_down = devs.iter().any(|d| d.meta[0] || d.meta[1]);
        }

        fds.clear();
        fds.push(libc::pollfd { fd: listener.as_raw_fd(), events: libc::POLLIN, revents: 0 });
        for d in &devs {
            fds.push(libc::pollfd { fd: d.file.as_raw_fd(), events: libc::POLLIN, revents: 0 });
        }
        let timeout = if sh.busy() {
            sh.cfg.tick_ms as i32
        } else {
            let left = next_scan.saturating_duration_since(Instant::now());
            left.as_millis().min(5000) as i32 + 1
        };
        let r = unsafe { libc::poll(fds.as_mut_ptr(), fds.len() as _, timeout) };
        if r < 0 {
            if std::io::Error::last_os_error().kind() == std::io::ErrorKind::Interrupted {
                continue;
            }
            return Err("poll falló".into());
        }

        // Lee el modificador antes de procesar los eventos del puntero.
        let was_super = sh.super_down;
        for (i, d) in devs.iter_mut().enumerate().filter(|(_, d)| d.kind == Kind::Keyboard) {
            let re = fds[i + 1].revents;
            if re & (libc::POLLERR | libc::POLLHUP | libc::POLLNVAL) != 0 {
                d.dead = true;
            } else if re & libc::POLLIN != 0 {
                evbuf.clear();
                match evdev::read_events(&d.file, &mut evbuf) {
                    Ok(()) => handle_events(d, &evbuf, &mut sh),
                    Err(_) => d.dead = true,
                }
            }
        }
        sh.super_down = devs.iter().any(|d| !d.dead && (d.meta[0] || d.meta[1]));
        if sh.super_down && !was_super {
            sh.desk_armed = false;
            sh.pending = (0.0, 0.0);
            sh.inertia = None;
            sh.anim = None;
        }
        for (i, d) in devs.iter_mut().enumerate().filter(|(_, d)| d.kind != Kind::Keyboard) {
            let re = fds[i + 1].revents;
            if re & (libc::POLLERR | libc::POLLHUP | libc::POLLNVAL) != 0 {
                d.dead = true;
                continue;
            }
            if re & libc::POLLIN != 0 {
                evbuf.clear();
                match evdev::read_events(&d.file, &mut evbuf) {
                    Ok(()) => handle_events(d, &evbuf, &mut sh),
                    Err(_) => d.dead = true,
                }
            }
        }
        if devs.iter().any(|d| d.dead) {
            for d in devs.iter().filter(|d| d.dead) {
                eprintln!("labwc-infinite: dispositivo retirado {}", d.path.display());
            }
            devs.retain(|d| !d.dead);
        }
        sh.super_down = devs.iter().any(|d| d.meta[0] || d.meta[1]);
        if sh.super_down != was_super && !sh.super_down {
            // Soltar Super termina el gesto en curso (con inercia).
            sh.gesture_end();
            for d in devs.iter_mut() {
                d.tp.last = None;
                d.tp.panning = false;
            }
        }

        // Control
        if fds[0].revents & libc::POLLIN != 0 {
            while let Ok((mut s, _)) = listener.accept() {
                s.set_nonblocking(false).ok();
                s.set_read_timeout(Some(Duration::from_millis(200))).ok();
                let mut buf = [0u8; 256];
                let n = s.read(&mut buf).unwrap_or(0);
                let line = String::from_utf8_lossy(&buf[..n]).to_string();
                let reply = handle_ctl(line.trim(), &devs, &mut sh);
                let _ = s.write_all(format!("{reply}\n").as_bytes());
            }
        }

        if sh.busy() || sh.touch_active {
            sh.tick();
        } else {
            sh.last_tick = Instant::now();
        }
    }
    let _ = std::fs::remove_file(&sock);
    let _ = std::fs::remove_file(&sh.state_file);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::evdev::*;

    fn dev(kind: Kind, mt: bool) -> Dev {
        let tp = Tp {
            mt,
            slots: [Slot::default(); MAX_SLOTS],
            cur: 0,
            tool: 0,
            touch: false,
            st_x: 0,
            st_y: 0,
            mm_x: 20.0,
            mm_y: 20.0,
            last: None,
            last_fingers: 0,
            panning: false,
            pinch_last: None,
        };
        Dev {
            path: "/dev/null".into(),
            file: File::open("/dev/null").unwrap(),
            kind,

            meta: [false; 2],
            btns: 0,
            rel: (0, 0),
            tp,
            dead: false,
        }
    }

    fn sh() -> Shared {
        Shared::new(Config::default(), "/tmp/labwc-infinite-test.state".into())
    }

    fn ev(typ: u16, code: u16, value: i32) -> Ev {
        Ev { typ, code, value }
    }

    /// Dedos `n` en (x0 + i*300, y0), con BTN_TOOL correspondiente.
    fn touch_down(n: usize, x0: i32, y0: i32) -> Vec<Ev> {
        let tool = [BTN_TOOL_FINGER, BTN_TOOL_DOUBLETAP, BTN_TOOL_TRIPLETAP, BTN_TOOL_QUADTAP][n - 1];
        let mut v = vec![ev(EV_KEY, BTN_TOUCH, 1), ev(EV_KEY, tool, 1)];
        for i in 0..n {
            v.push(ev(EV_ABS, ABS_MT_SLOT, i as i32));
            v.push(ev(EV_ABS, ABS_MT_TRACKING_ID, 100 + i as i32));
            v.push(ev(EV_ABS, ABS_MT_POSITION_X, x0 + 300 * i as i32));
            v.push(ev(EV_ABS, ABS_MT_POSITION_Y, y0));
        }
        v.push(ev(EV_SYN, SYN_REPORT, 0));
        v
    }

    fn move_all(n: usize, x: i32, y: i32) -> Vec<Ev> {
        let mut v = Vec::new();
        for i in 0..n {
            v.push(ev(EV_ABS, ABS_MT_SLOT, i as i32));
            v.push(ev(EV_ABS, ABS_MT_POSITION_X, x + 300 * i as i32));
            v.push(ev(EV_ABS, ABS_MT_POSITION_Y, y));
        }
        v.push(ev(EV_SYN, SYN_REPORT, 0));
        v
    }

    fn lift_all(n: usize) -> Vec<Ev> {
        let tool = [BTN_TOOL_FINGER, BTN_TOOL_DOUBLETAP, BTN_TOOL_TRIPLETAP, BTN_TOOL_QUADTAP][n - 1];
        let mut v = vec![ev(EV_KEY, BTN_TOUCH, 0), ev(EV_KEY, tool, 0)];
        for i in 0..n {
            v.push(ev(EV_ABS, ABS_MT_SLOT, i as i32));
            v.push(ev(EV_ABS, ABS_MT_TRACKING_ID, -1));
        }
        v.push(ev(EV_SYN, SYN_REPORT, 0));
        v
    }

    #[test]
    fn three_fingers_with_super_pan() {
        let (mut d, mut s) = (dev(Kind::Touchpad, true), sh());
        s.super_down = true;
        handle_events(&mut d, &touch_down(3, 1000, 1000), &mut s);
        assert_eq!(s.pending, (0.0, 0.0), "tocar no desplaza");
        // 1000 unidades / 20 por mm = 50 mm * 12 px/mm = 600 px
        handle_events(&mut d, &move_all(3, 2000, 1200), &mut s);
        assert!((s.pending.0 - 600.0).abs() < 1e-6, "{:?}", s.pending);
        assert!((s.pending.1 - 120.0).abs() < 1e-6, "{:?}", s.pending);
    }

    #[test]
    fn natural_false_inverts() {
        let (mut d, mut s) = (dev(Kind::Touchpad, true), sh());
        s.cfg.natural = false;
        s.super_down = true;
        handle_events(&mut d, &touch_down(3, 1000, 1000), &mut s);
        handle_events(&mut d, &move_all(3, 1200, 1000), &mut s);
        assert!(s.pending.0 < 0.0);
    }

    #[test]
    fn one_finger_never_pans() {
        let (mut d, mut s) = (dev(Kind::Touchpad, true), sh());
        s.super_down = true;
        handle_events(&mut d, &touch_down(1, 1000, 1000), &mut s);
        handle_events(&mut d, &move_all(1, 3000, 1000), &mut s);
        assert_eq!(s.pending, (0.0, 0.0));
    }

    #[test]
    fn no_super_no_infinite_no_pan() {
        let (mut d, mut s) = (dev(Kind::Touchpad, true), sh());
        handle_events(&mut d, &touch_down(3, 1000, 1000), &mut s);
        handle_events(&mut d, &move_all(3, 2000, 1000), &mut s);
        assert_eq!(s.pending, (0.0, 0.0));
    }

    #[test]
    fn infinite_needs_three_fingers_by_default() {
        let mut s = sh();
        s.infinite = true;
        let mut d2 = dev(Kind::Touchpad, true);
        handle_events(&mut d2, &touch_down(2, 1000, 1000), &mut s);
        handle_events(&mut d2, &move_all(2, 2000, 1000), &mut s);
        assert_eq!(s.pending, (0.0, 0.0), "2 dedos = scroll normal");
        let mut d3 = dev(Kind::Touchpad, true);
        handle_events(&mut d3, &touch_down(3, 1000, 1000), &mut s);
        handle_events(&mut d3, &move_all(3, 1500, 1000), &mut s);
        assert!(s.pending.0 > 100.0);
    }

    #[test]
    fn old_options_cannot_enable_two_fingers_or_four() {
        let mut s = Shared::new(Config::parse("infinite_two_finger = yes\nsuper_fingers = 2"), "/tmp/x".into());
        s.super_down = true;
        for n in [2, 4] {
            let mut d = dev(Kind::Touchpad, true);
            handle_events(&mut d, &touch_down(n, 1000, 1000), &mut s);
            handle_events(&mut d, &move_all(n, 1500, 1000), &mut s);
        }
        assert_eq!(s.pending, (0.0, 0.0));
    }

    #[test]
    fn finger_count_change_does_not_jump() {
        let (mut d, mut s) = (dev(Kind::Touchpad, true), sh());
        s.super_down = true;
        handle_events(&mut d, &touch_down(2, 1000, 1000), &mut s);
        handle_events(&mut d, &move_all(2, 1100, 1000), &mut s);
        let before = s.pending.0;
        // aterriza un tercer dedo lejos: el centroide salta, pero no debe moverse nada
        let third = vec![
            ev(EV_KEY, BTN_TOOL_DOUBLETAP, 0),
            ev(EV_KEY, BTN_TOOL_TRIPLETAP, 1),
            ev(EV_ABS, ABS_MT_SLOT, 2),
            ev(EV_ABS, ABS_MT_TRACKING_ID, 300),
            ev(EV_ABS, ABS_MT_POSITION_X, 5000),
            ev(EV_ABS, ABS_MT_POSITION_Y, 1000),
            ev(EV_SYN, SYN_REPORT, 0),
        ];
        handle_events(&mut d, &third, &mut s);
        assert_eq!(s.pending.0, before);
    }

    #[test]
    fn inertia_after_fast_swipe() {
        let (mut d, mut s) = (dev(Kind::Touchpad, true), sh());
        s.super_down = true;
        handle_events(&mut d, &touch_down(3, 1000, 1000), &mut s);
        for i in 1..6 {
            std::thread::sleep(Duration::from_millis(8));
            handle_events(&mut d, &move_all(3, 1000 + 100 * i, 1000), &mut s);
        }
        handle_events(&mut d, &lift_all(3), &mut s);
        assert!(s.inertia.is_some(), "debe haber inercia");
        // sin inercia configurada
        let (mut d, mut s) = (dev(Kind::Touchpad, true), sh());
        s.cfg.inertia = false;
        s.super_down = true;
        handle_events(&mut d, &touch_down(3, 1000, 1000), &mut s);
        for i in 1..6 {
            std::thread::sleep(Duration::from_millis(8));
            handle_events(&mut d, &move_all(3, 1000 + 100 * i, 1000), &mut s);
        }
        handle_events(&mut d, &lift_all(3), &mut s);
        assert!(s.inertia.is_none());
    }


    #[test]
    fn mouse_super_drag_is_reserved_for_labwc() {
        let (mut d, mut s) = (dev(Kind::Mouse, false), sh());
        let drag = vec![ev(EV_REL, REL_X, 7), ev(EV_REL, REL_Y, -3), ev(EV_SYN, SYN_REPORT, 0)];
        handle_events(&mut d, &[ev(EV_KEY, BTN_LEFT, 1), ev(EV_SYN, SYN_REPORT, 0)], &mut s);
        handle_events(&mut d, &drag, &mut s);
        assert_eq!(s.pending, (0.0, 0.0), "sin Super no hay pan");
        s.super_down = true;
        handle_events(&mut d, &drag, &mut s);
        assert_eq!(s.pending, (0.0, 0.0));
        handle_events(&mut d, &[ev(EV_KEY, BTN_LEFT, 0), ev(EV_SYN, SYN_REPORT, 0)], &mut s);
        handle_events(&mut d, &drag, &mut s);
        assert_eq!(s.pending, (0.0, 0.0), "soltado: no se mueve");
    }

    #[test]
    fn mouse_desktop_drag_in_infinite_mode() {
        let (mut d, mut s) = (dev(Kind::Mouse, false), sh());
        let drag = vec![ev(EV_REL, REL_X, 5), ev(EV_SYN, SYN_REPORT, 0)];
        handle_events(&mut d, &[ev(EV_KEY, BTN_LEFT, 1), ev(EV_SYN, SYN_REPORT, 0)], &mut s);
        s.infinite = true;
        handle_events(&mut d, &drag, &mut s);
        assert_eq!(s.pending.0, 0.0, "sin 'desktop-press' no se arrastra (el clic fue sobre una ventana)");
        let devs = vec![d];
        assert_eq!(handle_ctl("desktop-press", &devs, &mut s), "ok");
        let mut d = devs.into_iter().next().unwrap();
        handle_events(&mut d, &drag, &mut s);
        assert_eq!(s.pending.0, 5.0);
        handle_events(&mut d, &[ev(EV_KEY, BTN_LEFT, 0), ev(EV_SYN, SYN_REPORT, 0)], &mut s);
        assert!(!s.desk_armed);
    }

    #[test]
    fn ctl_toggle_and_pan() {
        let mut s = Shared::new(Config::parse("notify = no"), "/tmp/labwc-infinite-test.state".into());
        assert_eq!(handle_ctl("toggle", &[], &mut s), "infinite=on");
        assert_eq!(handle_ctl("toggle", &[], &mut s), "infinite=off");
        assert_eq!(handle_ctl("pan 10 -4", &[], &mut s), "ok");
        assert_eq!(s.pending, (10.0, -4.0));
        assert!(handle_ctl("pan x", &[], &mut s).starts_with("error"));
        assert!(handle_ctl("pan nan 1", &[], &mut s).starts_with("error"));
    }

    #[test]
    fn home_animation_returns_offset() {
        let mut s = sh();
        s.offset = (300, -120);
        s.home();
        let a = s.anim.unwrap();
        assert_eq!(a.target, (-300.0, 120.0));
    }

    #[test]
    fn gap_uses_last_override() {
        assert_eq!(
            xml_gap("<core><gap>24</gap></core><core><gap>4</gap></core>"),
            Some(4)
        );
        assert_eq!(xml_gap("<core></core>"), None);
    }

    #[test]
    fn json_values_are_read() {
        let text = r#"{"position": "bottom", "height": 26, "margin-bottom": 6}"#;
        assert_eq!(json_number(text, "height"), Some(26));
        assert_eq!(json_number(text, "margin-bottom"), Some(6));
        assert_eq!(json_string(text, "position").as_deref(), Some("bottom"));
    }

    #[test]
    fn grid_fits_every_window_without_cap() {
        for n in [1usize, 2, 3, 4, 5, 9, 16, 31, 100] {
            let (cols, rows) = calculate_grid(n, 1358, 728, 4);
            assert!(cols >= 1 && rows >= 1);
            assert!(cols as usize * rows as usize >= n, "n={n}");
            let tw = (1358 - (cols - 1) * 4) / cols;
            let th = (728 - (rows - 1) * 4) / rows;
            assert!(tw > 0 && th > 0, "n={n} grid={cols}x{rows}");
        }
    }
}
