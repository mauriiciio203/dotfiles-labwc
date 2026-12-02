//! Cliente Wayland mínimo (solo el protocolo de cable) para crear un teclado
//! virtual (`zwp_virtual_keyboard_v1`) y pulsar teclas. Sin dependencias.

use std::io::{Read, Write};
use std::os::fd::{AsRawFd, FromRawFd, OwnedFd};
use std::os::unix::net::UnixStream;
use std::path::PathBuf;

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
        Ok(VirtualKeyboard { sock, t0: std::time::Instant::now() })
    }

    /// Pulsa y suelta cada tecla de `taps` (índices de `keys`).
    pub fn tap(&mut self, taps: &[usize]) -> Result<(), String> {
        if taps.is_empty() {
            return Ok(());
        }
        // Vaciar mensajes entrantes (errores / delete_id).
        let mut buf = Vec::new();
        match read_messages(&mut self.sock, &mut buf) {
            Ok(m) => check_error(&m)?,
            Err(e) => return Err(e.to_string()),
        }
        let t = self.t0.elapsed().as_millis() as u32;
        let mut out = Vec::with_capacity(taps.len() * 64);
        for &k in taps {
            let code = keys::evdev_code(k);
            out.extend(Msg::new(VKBD, 1).u32(t).u32(code).u32(1).done());
            out.extend(Msg::new(VKBD, 1).u32(t).u32(code).u32(0).done());
        }
        // El socket es no bloqueante: reintentar si el búfer está lleno.
        let mut off = 0;
        let start = std::time::Instant::now();
        while off < out.len() {
            match self.sock.write(&out[off..]) {
                Ok(n) => off += n,
                Err(e) if e.kind() == std::io::ErrorKind::WouldBlock => {
                    if start.elapsed().as_millis() > 200 {
                        return Err("el compositor no consume los eventos".into());
                    }
                    std::thread::sleep(std::time::Duration::from_millis(1));
                }
                Err(e) => return Err(e.to_string()),
            }
        }
        Ok(())
    }
}
