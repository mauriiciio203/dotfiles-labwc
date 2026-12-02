//! Acceso mínimo a /dev/input/event* (evdev) con libc.

use std::fs::{File, OpenOptions};
use std::os::fd::AsRawFd;
use std::os::unix::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};

pub const EV_SYN: u16 = 0;
pub const EV_KEY: u16 = 1;
pub const EV_REL: u16 = 2;
pub const EV_ABS: u16 = 3;

pub const SYN_REPORT: u16 = 0;
pub const SYN_DROPPED: u16 = 3;
pub const REL_X: u16 = 0;
pub const REL_Y: u16 = 1;
pub const REL_WHEEL: u16 = 8;
pub const ABS_X: u16 = 0;
pub const ABS_Y: u16 = 1;
pub const ABS_MT_SLOT: u16 = 0x2f;
pub const ABS_MT_POSITION_X: u16 = 0x35;
pub const ABS_MT_POSITION_Y: u16 = 0x36;
pub const ABS_MT_TRACKING_ID: u16 = 0x39;
pub const KEY_LEFTMETA: u16 = 125;
pub const KEY_RIGHTMETA: u16 = 126;
pub const BTN_LEFT: u16 = 0x110;
pub const BTN_TOUCH: u16 = 0x14a;
pub const BTN_TOOL_FINGER: u16 = 0x145;
pub const BTN_TOOL_DOUBLETAP: u16 = 0x14d;
pub const BTN_TOOL_TRIPLETAP: u16 = 0x14e;
pub const BTN_TOOL_QUADTAP: u16 = 0x14f;
pub const BTN_TOOL_QUINTTAP: u16 = 0x148;
const INPUT_PROP_DIRECT: usize = 1;

const fn ioc(dir: u32, nr: u32, size: u32) -> u64 {
    ((dir << 30) | (size << 16) | ((b'E' as u32) << 8) | nr) as u64
}
const READ: u32 = 2;

fn eviocgbit(ev: u32, len: u32) -> u64 { ioc(READ, 0x20 + ev, len) }
fn eviocgabs(abs: u32) -> u64 { ioc(READ, 0x40 + abs, std::mem::size_of::<libc::input_absinfo>() as u32) }
fn eviocgprop(len: u32) -> u64 { ioc(READ, 0x09, len) }
fn eviocgkey(len: u32) -> u64 { ioc(READ, 0x18, len) }

fn test_bit(buf: &[u8], bit: usize) -> bool {
    buf.get(bit / 8).map_or(false, |b| b & (1 << (bit % 8)) != 0)
}

fn get_bits(f: &File, ev: u32, len: usize) -> Vec<u8> {
    let mut b = vec![0u8; len];
    unsafe { libc::ioctl(f.as_raw_fd(), eviocgbit(ev, len as u32) as _, b.as_mut_ptr()) };
    b
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Kind {
    Keyboard,
    Touchpad,
    Mouse,
}

#[derive(Clone, Copy, Debug, Default)]
pub struct AbsRange {
    pub min: i32,
    pub max: i32,
    pub res: i32,
}

pub fn abs_range(f: &File, code: u16) -> AbsRange {
    let mut a: libc::input_absinfo = unsafe { std::mem::zeroed() };
    let r = unsafe { libc::ioctl(f.as_raw_fd(), eviocgabs(code as u32) as _, &mut a as *mut _) };
    if r < 0 {
        return AbsRange::default();
    }
    AbsRange { min: a.minimum, max: a.maximum, res: a.resolution }
}

pub struct Opened {
    pub file: File,
    pub kind: Kind,
    pub multitouch: bool,
}

/// Abre y clasifica un dispositivo. `None` si no nos interesa o no hay permiso.
pub fn open_classify(path: &Path) -> Option<Opened> {
    let file = OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NONBLOCK | libc::O_CLOEXEC)
        .open(path)
        .ok()?;
    let types = get_bits(&file, 0, 8);
    let has = |t: u16| test_bit(&types, t as usize);

    let mut props = [0u8; 4];
    unsafe { libc::ioctl(file.as_raw_fd(), eviocgprop(4) as _, props.as_mut_ptr()) };
    let direct = test_bit(&props, INPUT_PROP_DIRECT);

    if has(EV_ABS) && !direct {
        let abs = get_bits(&file, EV_ABS as u32, 8);
        let key = get_bits(&file, EV_KEY as u32, 96);
        let mt = test_bit(&abs, ABS_MT_POSITION_X as usize) && test_bit(&abs, ABS_MT_POSITION_Y as usize);
        let st = test_bit(&abs, ABS_X as usize) && test_bit(&abs, ABS_Y as usize);
        if (mt || st) && test_bit(&key, BTN_TOOL_FINGER as usize) && !has(EV_REL) {
            return Some(Opened { file, kind: Kind::Touchpad, multitouch: mt && test_bit(&abs, ABS_MT_SLOT as usize) });
        }
    }
    if has(EV_REL) && has(EV_KEY) {
        let rel = get_bits(&file, EV_REL as u32, 2);
        let key = get_bits(&file, EV_KEY as u32, 96);
        if test_bit(&rel, REL_X as usize) && test_bit(&rel, REL_Y as usize) && test_bit(&key, BTN_LEFT as usize) {
            return Some(Opened { file, kind: Kind::Mouse, multitouch: false });
        }
    }
    if has(EV_KEY) {
        let key = get_bits(&file, EV_KEY as u32, 96);
        if test_bit(&key, KEY_LEFTMETA as usize) || test_bit(&key, KEY_RIGHTMETA as usize) {
            return Some(Opened { file, kind: Kind::Keyboard, multitouch: false });
        }
    }
    None
}

/// ¿Está pulsada la tecla/botón `code` ahora mismo?
pub fn key_is_down(f: &File, code: u16) -> bool {
    let mut b = [0u8; 96];
    let r = unsafe { libc::ioctl(f.as_raw_fd(), eviocgkey(96) as _, b.as_mut_ptr()) };
    r >= 0 && test_bit(&b, code as usize)
}


pub struct Ev {
    pub typ: u16,
    pub code: u16,
    pub value: i32,
}

/// Lee todos los eventos disponibles. `Err` si el dispositivo desapareció.
pub fn read_events(f: &File, out: &mut Vec<Ev>) -> std::io::Result<()> {
    const N: usize = 64;
    let mut buf: [libc::input_event; N] = unsafe { std::mem::zeroed() };
    loop {
        let r = unsafe {
            libc::read(f.as_raw_fd(), buf.as_mut_ptr() as *mut _, std::mem::size_of_val(&buf))
        };
        if r < 0 {
            let e = std::io::Error::last_os_error();
            return match e.kind() {
                std::io::ErrorKind::WouldBlock => Ok(()),
                std::io::ErrorKind::Interrupted => continue,
                _ => Err(e),
            };
        }
        if r == 0 {
            return Err(std::io::Error::new(std::io::ErrorKind::UnexpectedEof, "eof"));
        }
        let n = r as usize / std::mem::size_of::<libc::input_event>();
        for e in &buf[..n] {
            out.push(Ev { typ: e.type_, code: e.code, value: e.value });
        }
    }
}

pub fn list_event_nodes() -> Vec<PathBuf> {
    let mut v: Vec<PathBuf> = std::fs::read_dir("/dev/input")
        .map(|d| {
            d.filter_map(|e| e.ok())
                .map(|e| e.path())
                .filter(|p| p.file_name().and_then(|n| n.to_str()).map_or(false, |n| n.starts_with("event")))
                .collect()
        })
        .unwrap_or_default();
    v.sort();
    v
}
