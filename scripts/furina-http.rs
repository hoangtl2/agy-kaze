// Included in Furina's cdp.rs by patch-furina-no-video.py.
// An HTTP title and URL alone cannot distinguish the UI from a project preview.
mod agy_http {
    use super::CdpTarget;
    use std::cell::Cell;
    use std::fs;
    use std::path::Path;

    pub(super) fn matches(t: &CdpTarget) -> bool {
        if t.title != "Antigravity" || t.id.is_empty() || !t.id.bytes().all(|c| c.is_ascii_hexdigit()) {
            return false;
        }
        let Some(port) = t.url.strip_prefix("http://127.0.0.1:")
            .and_then(|s| s.strip_suffix('/'))
            .and_then(|s| s.parse::<u16>().ok()) else { return false };
        if port == 0 || t.url != format!("http://127.0.0.1:{port}/") {
            return false;
        }
        let Some(info) = super::read_port_info() else { return false };
        t.web_socket_debugger_url == format!("ws://127.0.0.1:{}/devtools/page/{}", info.port, t.id)
            && owned_by_app(Path::new("/proc"), port, info.port)
    }

    fn owns(pid: &Path, socket: &Path) -> bool {
        let Ok(fds) = fs::read_dir(pid.join("fd")) else { return false };
        fds.flatten().any(|fd| fs::read_link(fd.path()).ok().as_deref() == Some(socket))
    }

    // Cache only the PID hint between daemon polls. Recheck both listeners and
    // the parent relationship each time, including after a port or PID is reused.
    thread_local! { static LAST_SERVER: Cell<Option<u32>> = const { Cell::new(None) }; }

    fn owned_by_app(proc: &Path, ui: u16, cdp: u16) -> bool {
        if ui == cdp { return false }
        let Ok(tcp) = fs::read_to_string(proc.join("net/tcp")) else { return false };
        let listener = |port| {
            // /proc/net/tcp columns 1, 3 and 9 are local address, state and inode.
            let loopback = u32::from_ne_bytes([127, 0, 0, 1]);
            let addr = format!("{loopback:08X}:{port:04X}");
            let mut sockets = tcp.lines().filter_map(|line| {
                let mut fields = line.split_ascii_whitespace();
                if fields.nth(1)? != addr || fields.nth(1)? != "0A" { return None }
                let inode = fields.nth(5)?.parse::<u64>().ok()?;
                Some(format!("socket:[{inode}]"))
            });
            let socket = sockets.next()?;
            sockets.next().is_none().then_some(socket)
        };
        let (Some(ui_fd), Some(cdp_fd)) = (listener(ui), listener(cdp)) else { return false };
        let matches = |pid: u32| {
            let child = proc.join(pid.to_string());
            if fs::read_to_string(child.join("comm")).ok().as_deref() != Some("language_server\n") {
                return false;
            }
            let Ok(status) = fs::read_to_string(child.join("status")) else { return false };
            let Some(parent) = status.lines().find_map(|s| s.strip_prefix("PPid:"))
                .and_then(|s| s.trim().parse::<u32>().ok()) else { return false };
            let app = proc.join(parent.to_string());
            fs::read_to_string(app.join("comm")).ok().as_deref() == Some("antigravity\n")
                && owns(&child, Path::new(&ui_fd)) && owns(&app, Path::new(&cdp_fd))
        };
        LAST_SERVER.with(|last| {
            if last.get().is_some_and(matches) { return true }
            let Ok(entries) = fs::read_dir(proc) else { return false };
            let server = entries.flatten()
                .filter_map(|e| e.file_name().to_str()?.parse::<u32>().ok())
                .find(|&pid| matches(pid));
            last.set(server);
            server.is_some()
        })
    }
}
