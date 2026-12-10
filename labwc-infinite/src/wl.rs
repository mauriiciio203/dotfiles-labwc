//! Cliente Wayland mínimo (solo el protocolo de cable) para crear un teclado
//! virtual (`zwp_virtual_keyboard_v1`) y pulsar teclas. Sin dependencias.
//!
//! También expone detección de geometría de salida vía `zxdg_output_manager_v1`.

use std::io::{Read, Write};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;
use std::time::{Duration, Instant};

use crate::keys;

const DISPLAY: u32 = 1;
const REGISTRY: u32 = 2;
const CALLBACK: u32 = 3;
const SEAT: u32 = 4;
const MANAGER: u32 = 5;
const VKBD: u32 = 6;
const SYNC2: u32 = 7;

pub struct VirtualKeyboard {
    sock: UnixStream,
    t0: std::time::Instant,
    buf: Vec<u8>,
    next_sync: u32,
}

struct Msg(Vec<u8>);

impl Msg {
    fn new(obj: u32, opcode: u16) -> Msg {
        let mut v = Vec::with_capacity(32);
        v.extend_from_slice(&obj.to_ne_bytes());
        v.extend_from_slice(&(opcode as u32).to_ne_bytes()); // tamaño se rellena al final
        Msg(v)
    }
    fn u32(mut self, x: u32) -> Msg {
        self.0.extend_from_slice(&x.to_ne_bytes());
        self
    }
    fn string(mut self, s: &str) -> Msg {
        let len = s.len() as u32 + 1;
        self.0.extend_from_slice(&len.to_ne_bytes());
        self.0.extend_from_slice(s.as_bytes());
        self.0.push(0);
        while self.0.len() % 4 != 0 {
            self.0.push(0);
        }
        self
    }
    fn done(mut self) -> Vec<u8> {
        let size = self.0.len() as u32;
        let op = u32::from_ne_bytes(self.0[4..8].try_into().unwrap()) & 0xffff;
        self.0[4..8].copy_from_slice(&((size << 16) | op).to_ne_bytes());
        self.0
    }
}

fn socket_path() -> Result<PathBuf, String> {
    let name = std::env::var_os("WAYLAND_DISPLAY").ok_or("WAYLAND_DISPLAY no está definido")?;
    let p = PathBuf::from(&name);
    if p.is_absolute() {
        return Ok(p);
    }
    let rt = std::env::var_os("XDG_RUNTIME_DIR").ok_or("XDG_RUNTIME_DIR no está definido")?;
    Ok(PathBuf::from(rt).join(p))
}

/// Envía `data` junto con un descriptor de archivo (SCM_RIGHTS).
fn send_with_fd(sock: &UnixStream, data: &[u8], fd: i32) -> std::io::Result<()> {
    unsafe {
        let mut iov = libc::iovec { iov_base: data.as_ptr() as *mut _, iov_len: data.len() };
        let space = libc::CMSG_SPACE(std::mem::size_of::<i32>() as u32) as usize;
        let mut cbuf = vec![0u8; space];
        let mut mh: libc::msghdr = std::mem::zeroed();
        mh.msg_iov = &mut iov;
        mh.msg_iovlen = 1;
        mh.msg_control = cbuf.as_mut_ptr() as *mut _;
        mh.msg_controllen = space as _;
        let c = libc::CMSG_FIRSTHDR(&mh);
        (*c).cmsg_level = libc::SOL_SOCKET;
        (*c).cmsg_type = libc::SCM_RIGHTS;
        (*c).cmsg_len = libc::CMSG_LEN(std::mem::size_of::<i32>() as u32) as _;
        std::ptr::copy_nonoverlapping(&fd as *const i32 as *const u8, libc::CMSG_DATA(c), 4);
        let n = libc::sendmsg(sock.as_raw_fd(), &mh, libc::MSG_NOSIGNAL);
        if n < 0 {
            return Err(std::io::Error::last_os_error());
        }
        if n as usize != data.len() {
            return Err(std::io::Error::new(std::io::ErrorKind::WriteZero, "sendmsg parcial"));
        }
    }
    Ok(())
}

fn memfd_with(contents: &[u8]) -> std::io::Result<OwnedFd> {
    unsafe {
        let fd = libc::memfd_create(b"labwc-infinite-keymap\0".as_ptr() as *const _, libc::MFD_CLOEXEC);
        if fd < 0 {
            return Err(std::io::Error::last_os_error());
        }
        let owned = OwnedFd::from_raw_fd(fd);
        let mut f = std::fs::File::from(owned.try_clone()?);
        f.write_all(contents)?;
        Ok(owned)
    }
}

/// Lee todo lo disponible y devuelve los mensajes (objeto, opcode, cuerpo).
fn read_messages(sock: &mut UnixStream, buf: &mut Vec<u8>) -> std::io::Result<Vec<(u32, u16, Vec<u8>)>> {
    let mut tmp = [0u8; 4096];
    match sock.read(&mut tmp) {
        Ok(0) => return Err(std::io::Error::new(std::io::ErrorKind::UnexpectedEof, "compositor cerró la conexión")),
        Ok(n) => buf.extend_from_slice(&tmp[..n]),
        Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {}
        Err(e) => return Err(e),
    }
    let mut out = Vec::new();
    loop {
        if buf.len() < 8 {
            break;
        }
        let obj = u32::from_ne_bytes(buf[0..4].try_into().unwrap());
        let w = u32::from_ne_bytes(buf[4..8].try_into().unwrap());
        let size = (w >> 16) as usize;
        let op = (w & 0xffff) as u16;
        if size < 8 || buf.len() < size {
            break;
        }
        out.push((obj, op, buf[8..size].to_vec()));
        buf.drain(..size);
    }
    Ok(out)
}

fn rd_u32(b: &[u8], off: usize) -> u32 {
    u32::from_ne_bytes(b[off..off + 4].try_into().unwrap())
}

fn check_error(msgs: &[(u32, u16, Vec<u8>)]) -> Result<(), String> {
    for (obj, op, body) in msgs {
        if *obj == DISPLAY && *op == 0 && body.len() >= 12 {
            let slen = rd_u32(body, 8) as usize;
            let s = body.get(12..12 + slen.saturating_sub(1)).unwrap_or(&[]);
            return Err(format!(
                "error de protocolo (objeto {}, código {}): {}",
                rd_u32(body, 0),
                rd_u32(body, 4),
                String::from_utf8_lossy(s)
            ));
        }
    }
    Ok(())
}

impl VirtualKeyboard {
    pub fn connect() -> Result<VirtualKeyboard, String> {
        let path = socket_path()?;
        let mut sock = UnixStream::connect(&path).map_err(|e| format!("no se pudo conectar a {}: {e}", path.display()))?;
        sock.set_read_timeout(Some(std::time::Duration::from_secs(3))).ok();

        // get_registry + sync
        let mut out = Msg::new(DISPLAY, 1).u32(REGISTRY).done();
        out.extend(Msg::new(DISPLAY, 0).u32(CALLBACK).done());
        sock.write_all(&out).map_err(|e| e.to_string())?;

        let mut buf = Vec::new();
        let (mut seat, mut manager) = (None, None);
        'outer: loop {
            let msgs = read_messages(&mut sock, &mut buf).map_err(|e| format!("leyendo el registro: {e}"))?;
            check_error(&msgs)?;
            for (obj, op, body) in msgs {
                if obj == REGISTRY && op == 0 && body.len() >= 12 {
                    let name = rd_u32(&body, 0);
                    let slen = rd_u32(&body, 4) as usize;
                    let iface = String::from_utf8_lossy(&body[8..8 + slen.saturating_sub(1)]).to_string();
                    let ver = rd_u32(&body, 8 + ((slen + 3) & !3));
                    match iface.as_str() {
                        "wl_seat" if seat.is_none() => seat = Some((name, ver)),
                        "zwp_virtual_keyboard_manager_v1" => manager = Some((name, ver)),
                        _ => {}
                    }
                } else if obj == CALLBACK && op == 0 {
                    break 'outer;
                }
            }
        }
        let (seat_name, _) = seat.ok_or("el compositor no expone wl_seat")?;
        let (man_name, _) = manager.ok_or("el compositor no expone zwp_virtual_keyboard_manager_v1")?;

        let mut out = Msg::new(REGISTRY, 0).u32(seat_name).string("wl_seat").u32(1).u32(SEAT).done();
        out.extend(Msg::new(REGISTRY, 0).u32(man_name).string("zwp_virtual_keyboard_manager_v1").u32(1).u32(MANAGER).done());
        out.extend(Msg::new(MANAGER, 0).u32(SEAT).u32(VKBD).done());
        sock.write_all(&out).map_err(|e| e.to_string())?;

        // keymap(format=1 xkb_v1, fd, size)
        let mut km = keys::keymap().into_bytes();
        km.push(0);
        let fd = memfd_with(&km).map_err(|e| format!("memfd: {e}"))?;
        let m = Msg::new(VKBD, 0).u32(1).u32(km.len() as u32).done();
        send_with_fd(&sock, &m, fd.as_raw_fd()).map_err(|e| format!("enviando keymap: {e}"))?;

        // Comprobar que el compositor no respondió con un error.
        let out = Msg::new(DISPLAY, 0).u32(SYNC2).done();
        sock.write_all(&out).map_err(|e| e.to_string())?;
        let mut waited = false;
        while !waited {
            let msgs = read_messages(&mut sock, &mut buf).map_err(|e| format!("tras el keymap: {e}"))?;
            check_error(&msgs)?;
            waited = msgs.iter().any(|(o, op, _)| *o == SYNC2 && *op == 0);
        }
        sock.set_nonblocking(true).ok();
        // Los IDs de objetos Wayland deben asignarse sin huecos: el cliente
        // ya usó 1..7 (display, registry, callback, seat, manager, teclado y
        // el sync del keymap), así que el siguiente libre es 8.
        Ok(VirtualKeyboard { sock, t0: std::time::Instant::now(), buf, next_sync: 8 })
    }

    fn write_all(&mut self, mut data: &[u8]) -> Result<(), String> {
        let start = std::time::Instant::now();
        while !data.is_empty() {
            match self.sock.write(data) {
                Ok(0) => return Err("el compositor cerró la conexión".into()),
                Ok(n) => data = &data[n..],
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                    if start.elapsed().as_millis() > 500 {
                        return Err("el compositor no consume los eventos".into());
                    }
                    std::thread::sleep(std::time::Duration::from_millis(1));
                }
                Err(e) => return Err(e.to_string()),
            }
        }
        Ok(())
    }

    /// Pulsa y suelta cada tecla de `taps` (índices de `keys`).
    pub fn tap(&mut self, taps: &[usize]) -> Result<(), String> {
        if taps.is_empty() {
            return Ok(());
        }
        // Vaciar mensajes entrantes (errores / delete_id).
        match read_messages(&mut self.sock, &mut self.buf) {
            Ok(m) => check_error(&m)?,
            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {}
            Err(e) => return Err(e.to_string()),
        }
        let t = self.t0.elapsed().as_millis() as u32;
        let mut out = Vec::with_capacity(taps.len() * 64);
        for &k in taps {
            let code = keys::evdev_code(k);
            out.extend(Msg::new(VKBD, 1).u32(t).u32(code).u32(1).done());
            out.extend(Msg::new(VKBD, 1).u32(t).u32(code).u32(0).done());
        }
        self.write_all(&out)
    }

    fn tap_mod(&mut self, mod_code: u32, taps: &[usize]) -> Result<(), String> {
        if taps.is_empty() {
            return Ok(());
        }
        match read_messages(&mut self.sock, &mut self.buf) {
            Ok(m) => check_error(&m)?,
            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {}
            Err(e) => return Err(e.to_string()),
        }
        // En el protocolo virtual-keyboard el teclado NO actualiza su estado
        // XKB con los eventos `key` (wlroots usa update_state=false). Hay que
        // enviar `modifiers` explícitamente; si no, Shift/Ctrl nunca se
        // aplican y los atajos S-F13/C-F13 no coinciden.
        // Índices estándar de nuestro keymap: Shift=bit0, Control=bit2.
        let mask: u32 = if mod_code == 42 { 1 } else { 4 };
        let t = self.t0.elapsed().as_millis() as u32;
        let mut out = Vec::with_capacity(taps.len() * 64 + 128);
        out.extend(Msg::new(VKBD, 1).u32(t).u32(mod_code).u32(1).done());
        out.extend(Msg::new(VKBD, 2).u32(mask).u32(0).u32(0).u32(0).done());
        for &k in taps {
            let code = keys::evdev_code(k);
            out.extend(Msg::new(VKBD, 1).u32(t).u32(code).u32(1).done());
            out.extend(Msg::new(VKBD, 1).u32(t).u32(code).u32(0).done());
        }
        out.extend(Msg::new(VKBD, 2).u32(0).u32(0).u32(0).u32(0).done());
        out.extend(Msg::new(VKBD, 1).u32(t).u32(mod_code).u32(0).done());
        self.write_all(&out)
    }

    /// Como `tap`, pero manteniendo Shift pulsado durante toda la secuencia.
    /// Se usa para las teclas S-F13..S-F32, que en rc.xml mueven solo la
    /// ventana activa (las F13..F32 sin Shift mueven todo el lienzo).
    pub fn tap_shift(&mut self, taps: &[usize]) -> Result<(), String> {
        const LEFTSHIFT: u32 = 42;
        self.tap_mod(LEFTSHIFT, taps)
    }

    /// Como `tap`, pero con Ctrl pulsado: recorta la ventana activa con
    /// ResizeRelative (C-F13..C-F32).
    pub fn tap_ctrl(&mut self, taps: &[usize]) -> Result<(), String> {
        const LEFTCTRL: u32 = 29;
        self.tap_mod(LEFTCTRL, taps)
    }

    /// Espera a que el compositor haya procesado todo lo enviado hasta ahora.
    pub fn sync(&mut self) -> Result<(), String> {
        let id = self.next_sync;
        self.next_sync += 1;
        let out = Msg::new(DISPLAY, 0).u32(id).done();
        self.write_all(&out)?;
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        loop {
            match read_messages(&mut self.sock, &mut self.buf) {
                Ok(msgs) => {
                    check_error(&msgs)?;
                    if msgs.iter().any(|(o, op, _)| *o == id && *op == 0) {
                        return Ok(());
                    }
                }
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {}
                Err(e) => return Err(e.to_string()),
            }
            if std::time::Instant::now() >= deadline {
                return Err("tiempo de espera agotado".into());
            }
            std::thread::sleep(std::time::Duration::from_millis(1));
        }
    }
}

// --- zwlr_foreign_toplevel_management_v1 -----------------------------------
//
// Se usa solo para observar qué ventana está activa y activar las que se van
// a acomodar. No se toca la geometría desde aquí: eso lo hacen las acciones
// de labwc (SnapToEdge) al pulsar las teclas internas.

const FT_SEAT: u32 = 4;
const FT_MANAGER: u32 = 5;

#[derive(Clone, Debug, Default)]
pub struct Toplevel {
    pub id: u32,
    pub title: String,
    pub app_id: String,
    pub activated: bool,
    pub closed: bool,
    pub done: bool,
}

pub struct ForeignToplevels {
    sock: UnixStream,
    seat: u32,
    manager: u32,
    handles: Vec<Toplevel>,
    next_sync: u32,
    buf: Vec<u8>,
}

fn rd_string(b: &[u8], off: usize) -> String {
    if b.len() < off + 4 {
        return String::new();
    }
    let len = rd_u32(b, off) as usize;
    if len == 0 {
        return String::new();
    }
    let start = off + 4;
    let end = (start + len - 1).min(b.len());
    String::from_utf8_lossy(&b[start..end]).to_string()
}

impl ForeignToplevels {
    pub fn connect() -> Result<ForeignToplevels, String> {
        let path = socket_path()?;
        let mut sock = UnixStream::connect(&path)
            .map_err(|e| format!("no se pudo conectar a {}: {e}", path.display()))?;
        sock.set_read_timeout(Some(std::time::Duration::from_millis(500))).ok();

        let mut out = Msg::new(DISPLAY, 1).u32(REGISTRY).done();
        out.extend(Msg::new(DISPLAY, 0).u32(CALLBACK).done());
        sock.write_all(&out).map_err(|e| e.to_string())?;

        let mut buf = Vec::new();
        let (mut seat, mut manager) = (None, None);
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
        'outer: loop {
            let msgs = match read_messages(&mut sock, &mut buf) {
                Ok(m) => m,
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => Vec::new(),
                Err(e) => return Err(format!("leyendo el registro: {e}")),
            };
            check_error(&msgs)?;
            for (obj, op, body) in msgs {
                if obj == REGISTRY && op == 0 && body.len() >= 12 {
                    let name = rd_u32(&body, 0);
                    let slen = rd_u32(&body, 4) as usize;
                    let iface = String::from_utf8_lossy(&body[8..8 + slen.saturating_sub(1)]).to_string();
                    let ver = rd_u32(&body, 8 + ((slen + 3) & !3));
                    match iface.as_str() {
                        "wl_seat" if seat.is_none() => seat = Some((name, ver)),
                        "zwlr_foreign_toplevel_manager_v1" => manager = Some((name, ver)),
                        _ => {}
                    }
                } else if obj == CALLBACK && op == 0 {
                    break 'outer;
                }
            }
            if std::time::Instant::now() >= deadline {
                return Err("el compositor no respondió al registro".into());
            }
        }
        let (seat_name, _) = seat.ok_or("el compositor no expone wl_seat")?;
        let (man_name, man_ver) =
            manager.ok_or("el compositor no expone wlr-foreign-toplevel-management")?;

        let mut out = Msg::new(REGISTRY, 0).u32(seat_name).string("wl_seat").u32(1).u32(FT_SEAT).done();
        out.extend(
            Msg::new(REGISTRY, 0)
                .u32(man_name)
                .string("zwlr_foreign_toplevel_manager_v1")
                .u32(man_ver.min(3))
                .u32(FT_MANAGER)
                .done(),
        );
        sock.write_all(&out).map_err(|e| e.to_string())?;

        let mut ft = ForeignToplevels {
            sock,
            seat: FT_SEAT,
            manager: FT_MANAGER,
            handles: Vec::new(),
            // IDs 1..5 ya usados (display, registry, callback, seat, manager).
            next_sync: 6,
            buf: Vec::new(),
        };
        ft.roundtrip()?;
        Ok(ft)
    }

    fn dispatch(&mut self, obj: u32, op: u16, body: &[u8]) {
        if obj == self.manager && op == 0 {
            if body.len() >= 4 {
                let id = rd_u32(body, 0);
                if !self.handles.iter().any(|h| h.id == id) {
                    self.handles.push(Toplevel { id, ..Toplevel::default() });
                }
            }
            return;
        }
        let Some(h) = self.handles.iter_mut().find(|h| h.id == obj) else {
            return;
        };
        match op {
            0 => h.title = rd_string(body, 0),
            1 => h.app_id = rd_string(body, 0),
            4 => {
                // wl_array de uint32 con los estados (2 = activated).
                let n = body.len().saturating_sub(4) / 4;
                h.activated = false;
                for i in 0..n {
                    if rd_u32(body, 4 + i * 4) == 2 {
                        h.activated = true;
                    }
                }
            }
            5 => h.done = true,
            6 => h.closed = true,
            _ => {}
        }
    }

    fn read_until(&mut self, sync_id: u32) -> Result<(), String> {
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(3);
        loop {
            match read_messages(&mut self.sock, &mut self.buf) {
                Ok(msgs) => {
                    check_error(&msgs)?;
                    let mut done = false;
                    for (obj, op, body) in msgs {
                        if obj == sync_id && op == 0 {
                            done = true;
                        } else {
                            self.dispatch(obj, op, &body);
                        }
                    }
                    if done {
                        return Ok(());
                    }
                }
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {}
                Err(e) => return Err(e.to_string()),
            }
            if std::time::Instant::now() >= deadline {
                return Err("tiempo de espera agotado".into());
            }
        }
    }

    pub fn roundtrip(&mut self) -> Result<(), String> {
        let id = self.next_sync;
        self.next_sync += 1;
        let out = Msg::new(DISPLAY, 0).u32(id).done();
        self.sock.write_all(&out).map_err(|e| e.to_string())?;
        self.read_until(id)
    }

    pub fn refresh(&mut self) -> Result<(), String> {
        self.roundtrip()?;
        self.handles.retain(|h| !h.closed);
        Ok(())
    }

    pub fn active(&self) -> Option<u32> {
        self.handles
            .iter()
            .find(|h| h.activated && !h.closed)
            .map(|h| h.id)
    }

    /// Volcado legible para diagnósticos (`ctl windows`).
    pub fn dump(&self) -> String {
        self.handles
            .iter()
            .filter(|h| !h.closed)
            .map(|h| {
                format!(
                    "{} activated={} app={:?} title={:?}",
                    h.id, h.activated, h.app_id, h.title
                )
            })
            .collect::<Vec<_>>()
            .join("\n")
    }

    pub fn activate(&mut self, id: u32) -> Result<(), String> {
        let out = Msg::new(id, 4).u32(self.seat).done();
        self.sock.write_all(&out).map_err(|e| e.to_string())?;
        self.roundtrip()?;
        // La activación es asíncrona: esperar el evento "activated" evita
        // enviar acciones al teclado virtual antes de que el foco cambie.
        if self.handles.iter().any(|h| h.id == id && h.activated) {
            return Ok(());
        }
        let deadline = Instant::now() + Duration::from_millis(250);
        while Instant::now() < deadline {
            match read_messages(&mut self.sock, &mut self.buf) {
                Ok(msgs) => {
                    check_error(&msgs)?;
                    for (obj, op, body) in msgs {
                        if obj == self.manager && op == 0 {
                            // Nuevo toplevel: ignorarlo aquí.
                        } else {
                            self.dispatch(obj, op, &body);
                        }
                    }
                }
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {}
                Err(e) => return Err(e.to_string()),
            }
            if self.handles.iter().any(|h| h.id == id && h.activated) {
                return Ok(());
            }
            std::thread::sleep(Duration::from_millis(2));
        }
        Ok(())
    }
}

/// Geometría lógica de una salida (en coordenadas del compositor global).
#[derive(Clone, Debug, Default)]
pub struct OutputGeometry {
    pub name: String,
    pub x: i32,
    pub y: i32,
    pub width: i32,
    pub height: i32,
}

/// Obtiene la geometría de la primera salida disponible vía `zxdg_output_manager_v1`.
pub fn get_output_geometry() -> Result<OutputGeometry, String> {
    let path = socket_path()?;
    let mut sock = UnixStream::connect(&path)
        .map_err(|e| format!("no se pudo conectar a {}: {e}", path.display()))?;
    sock.set_read_timeout(Some(Duration::from_millis(800))).ok();

    // IDs propios y sin colisiones: display=1, registry=2, callback=3,
    // wl_output=4, manager=5, xdg_output=6, sync=7.
    const OUTPUT: u32 = 4;
    const OUT_MANAGER: u32 = 5;
    const XDG_OUTPUT: u32 = 6;
    const SYNC: u32 = 7;

    let mut out = Msg::new(DISPLAY, 1).u32(REGISTRY).done();
    out.extend(Msg::new(DISPLAY, 0).u32(CALLBACK).done());
    sock.write_all(&out).map_err(|e| e.to_string())?;

    let mut buf = Vec::new();
    let mut manager: Option<(u32, u32)> = None;
    let mut output: Option<(u32, u32)> = None;
    let deadline = Instant::now() + Duration::from_secs(3);

    'registry: loop {
        let msgs = match read_messages(&mut sock, &mut buf) {
            Ok(m) => m,
            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => Vec::new(),
            Err(e) => return Err(format!("leyendo registry: {e}")),
        };
        check_error(&msgs)?;
        for (obj, op, body) in msgs {
            if obj == REGISTRY && op == 0 && body.len() >= 12 {
                let name = rd_u32(&body, 0);
                let slen = rd_u32(&body, 4) as usize;
                if body.len() < 8 + slen {
                    continue;
                }
                let iface =
                    String::from_utf8_lossy(&body[8..8 + slen.saturating_sub(1)]).to_string();
                let ver_off = 8 + ((slen + 3) & !3);
                if body.len() < ver_off + 4 {
                    continue;
                }
                let ver = rd_u32(&body, ver_off);
                match iface.as_str() {
                    "zxdg_output_manager_v1" if manager.is_none() => {
                        manager = Some((name, ver))
                    }
                    "wl_output" if output.is_none() => output = Some((name, ver)),
                    _ => {}
                }
            } else if obj == CALLBACK && op == 0 {
                break 'registry;
            }
        }
        if Instant::now() >= deadline {
            return Err("timeout esperando el registro de Wayland".into());
        }
    }

    let (output_name, output_ver) =
        output.ok_or("el compositor no expone wl_output")?;

    // Se enlaza wl_output SIEMPRE: sirve de respaldo si no hay xdg-output
    // y es un objeto necesario para crear zxdg_output_v1.
    let mut out = Msg::new(REGISTRY, 0)
        .u32(output_name)
        .string("wl_output")
        .u32(output_ver.min(4))
        .u32(OUTPUT)
        .done();
    if let Some((mgr_name, mgr_ver)) = manager {
        out.extend(
            Msg::new(REGISTRY, 0)
                .u32(mgr_name)
                .string("zxdg_output_manager_v1")
                .u32(mgr_ver.min(3))
                .u32(OUT_MANAGER)
                .done(),
        );
        // get_xdg_output(new_id, wl_output)
        out.extend(
            Msg::new(OUT_MANAGER, 1)
                .u32(XDG_OUTPUT)
                .u32(OUTPUT)
                .done(),
        );
    }
    out.extend(Msg::new(DISPLAY, 0).u32(SYNC).done());
    sock.write_all(&out).map_err(|e| e.to_string())?;

    let mut geometry = OutputGeometry::default();
    let mut mode = (0i32, 0i32);
    let mut scale = 1i32;
    let mut logical_pos = (0i32, 0i32);
    let mut logical_size = (0i32, 0i32);
    let mut got_name = false;
    let deadline = Instant::now() + Duration::from_secs(2);

    loop {
        let msgs = match read_messages(&mut sock, &mut buf) {
            Ok(m) => m,
            Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                if Instant::now() >= deadline {
                    return Err("timeout esperando la geometría de salida".into());
                }
                std::thread::sleep(Duration::from_millis(1));
                continue;
            }
            Err(e) => return Err(format!("leyendo geometría: {e}")),
        };
        check_error(&msgs)?;
        let mut synced = false;
        for (obj, op, body) in msgs {
            if obj == OUTPUT {
                match op {
                    0 if body.len() >= 8 => {
                        // wl_output.geometry: x, y (int) al principio.
                        geometry.x = rd_u32(&body, 0) as i32;
                        geometry.y = rd_u32(&body, 4) as i32;
                    }
                    1 if body.len() >= 12 => {
                        // wl_output.mode: flags, width, height, refresh.
                        mode = (rd_u32(&body, 4) as i32, rd_u32(&body, 8) as i32);
                    }
                    3 if body.len() >= 4 => {
                        scale = (rd_u32(&body, 0) as i32).max(1);
                    }
                    4 if body.len() >= 4 => {
                        if !got_name {
                            geometry.name = rd_string(&body, 0);
                            got_name = !geometry.name.is_empty();
                        }
                    }
                    _ => {}
                }
            } else if obj == XDG_OUTPUT {
                match op {
                    0 if body.len() >= 8 => {
                        logical_pos = (rd_u32(&body, 0) as i32, rd_u32(&body, 4) as i32);
                    }
                    1 if body.len() >= 8 => {
                        logical_size = (rd_u32(&body, 0) as i32, rd_u32(&body, 4) as i32);
                    }
                    3 => {
                        geometry.name = rd_string(&body, 0);
                        got_name = !geometry.name.is_empty();
                    }
                    _ => {}
                }
            } else if obj == SYNC && op == 0 {
                synced = true;
            }
        }
        if synced {
            break;
        }
        if Instant::now() >= deadline {
            return Err("timeout esperando la geometría de salida".into());
        }
    }

    // xdg-output da el tamaño lógico (incluye escalado fraccional). Si el
    // compositor no lo ofrece, se calcula desde el modo y la escala.
    let (mut width, mut height) = logical_size;
    if width <= 0 || height <= 0 {
        width = (mode.0 as f64 / scale as f64).round() as i32;
        height = (mode.1 as f64 / scale as f64).round() as i32;
    }
    if width <= 0 || height <= 0 {
        return Err("no se pudo obtener el tamaño de la salida".into());
    }
    if logical_pos.0 != 0 || logical_pos.1 != 0 {
        geometry.x = logical_pos.0;
        geometry.y = logical_pos.1;
    }
    if geometry.name.is_empty() {
        geometry.name = "output".into();
    }
    geometry.width = width;
    geometry.height = height;
    Ok(geometry)
}

