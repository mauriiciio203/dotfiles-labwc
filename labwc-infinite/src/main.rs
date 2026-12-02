//! labwc-infinite — escritorio infinito para labwc.

mod config;
mod engine;
mod evdev;
mod keys;
mod wl;

use std::io::{Read, Write};
use std::os::unix::net::UnixStream;
use std::time::Duration;

pub const BEGIN: &str = "<!-- BEGIN labwc-infinite (no editar: lo gestiona install.sh) -->";
pub const END: &str = "<!-- END labwc-infinite -->";

fn usage() -> ! {
    eprintln!(
        "labwc-infinite {}\n\n\
         USO:\n  \
         labwc-infinite daemon [--config RUTA]   inicia el demonio (poner en autostart)\n  \
         labwc-infinite ctl COMANDO              toggle | on | off | home | pan DX DY | status | quit\n  \
         labwc-infinite print-keybinds [--minimal] [--bin RUTA]\n                                          \
         bloque <keybind> para rc.xml\n  \
         labwc-infinite print-mouse [--fragment] [--bin RUTA]  bloque <mouse> para rc.xml\n  \
         labwc-infinite print-config             configuración de ejemplo",
        env!("CARGO_PKG_VERSION")
    );
    std::process::exit(2)
}

fn xml_escape(s: &str) -> String {
    s.replace('&', "&amp;").replace('<', "&lt;").replace('>', "&gt;").replace('"', "&quot;")
}

fn print_keybinds(minimal: bool, bin: &str) {
    let bin = xml_escape(bin);
    let query = if minimal {
        r#"<query identifier="*" />"#
    } else {
        r#"<query desktop="current" maximized="none" iconified="no" fullscreen="no" />"#
    };
    println!("    {BEGIN}");
    println!("    <!-- Alternar modo infinito: Super + J ; volver al origen: Super + H -->");
    println!(r#"    <keybind key="W-j"><action name="Execute" command="{bin} ctl toggle" /></keybind>"#);
    println!(r#"    <keybind key="W-h"><action name="Execute" command="{bin} ctl home" /></keybind>"#);
    println!("    <!-- Teclas virtuales internas (F13-F32) que usa el demonio para mover las ventanas -->");
    for i in 0..keys::NKEYS {
        let (dx, dy) = keys::key_delta(i);
        let mv = format!(r#"<action name="MoveRelative" x="{dx}" y="{dy}" />"#);
        // Las ventanas acopladas (Super + flechas) se quedan donde están: mover una ventana
        // acoplada la desacopla y la devuelve a su posición libre anterior.
        let body = if minimal {
            mv
        } else {
            format!(r#"<action name="If"><query tiled="any" /><else>{mv}</else></action>"#)
        };
        println!(
            r#"    <keybind key="{}"><action name="ForEach">{query}<then>{body}</then></action></keybind>"#,
            keys::keysym_name(i)
        );
    }
    println!("    <!-- Zoom (F33/F34): lupa de Labwc; la usan Super + pellizco y Super + rueda -->");
    println!(r#"    <keybind key="{}"><action name="ZoomIn" /></keybind>"#, keys::keysym_name(keys::KEY_ZOOM_IN));
    println!(r#"    <keybind key="{}"><action name="ZoomOut" /></keybind>"#, keys::keysym_name(keys::KEY_ZOOM_OUT));
    println!("    {END}");
}

fn print_mouse(bin: &str, fragment: bool) {
    let bin = xml_escape(bin);
    println!("  {BEGIN}");
    if !fragment { println!("  <mouse>\n    <default />"); }
    println!("    <!-- Clic izquierdo sobre el escritorio vacío: avisa al demonio (modo infinito) -->");
    for ctx in ["Desktop"] {
        println!(r#"    <context name="{ctx}">"#);
        println!(r#"      <mousebind button="Left" action="Press"><action name="Execute" command="{bin} ctl desktop-press" /></mousebind>"#);
        println!("    </context>");
    }
    if !fragment { println!("  </mouse>"); }
    println!("  {END}");
}

fn ctl(args: &[String]) -> i32 {
    if args.is_empty() {
        usage();
    }
    let path = engine::socket_path();
    let mut s = match UnixStream::connect(&path) {
        Ok(s) => s,
        Err(e) => {
            eprintln!("labwc-infinite: el demonio no responde ({}): {e}", path.display());
            return 1;
        }
    };
    s.set_read_timeout(Some(Duration::from_secs(2))).ok();
    if s.write_all(args.join(" ").as_bytes()).is_err() {
        return 1;
    }
    let mut out = String::new();
    if s.read_to_string(&mut out).is_err() { return 1; }
    print!("{out}");
    if out.starts_with("error") { 1 } else { 0 }
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let flag = |name: &str| -> Option<String> {
        args.iter().position(|a| a == name).and_then(|i| args.get(i + 1)).cloned()
    };
    match args.first().map(String::as_str) {
        Some("daemon") => {
            let path = flag("--config").map(Into::into).unwrap_or_else(config::default_path);
            let cfg = config::Config::load(&path);
            if let Err(e) = engine::run(cfg) {
                eprintln!("labwc-infinite: {e}");
                std::process::exit(1);
            }
        }
        Some("ctl") => std::process::exit(ctl(&args[1..])),
        Some("print-keybinds") => {
            let bin = flag("--bin").unwrap_or_else(|| "labwc-infinite".into());
            print_keybinds(args.iter().any(|a| a == "--minimal"), &bin);
        }
        Some("print-mouse") => print_mouse(&flag("--bin").unwrap_or_else(|| "labwc-infinite".into()), args.iter().any(|a| a == "--fragment")),
        Some("print-config") => print!("{}", config::EXAMPLE),
        Some("--version") | Some("-V") => println!("labwc-infinite {}", env!("CARGO_PKG_VERSION")),
        _ => usage(),
    }
}
