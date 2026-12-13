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

    // Hints only. Every poll still checks both current listener inodes, the
    // parent relationship and both fd symlinks, even if all numbers are reused.
    thread_local! {
        static LAST_SERVER: Cell<Option<u32>> = const { Cell::new(None) };
        static UI_FD: Cell<Option<u32>> = const { Cell::new(None) };
        static CDP_FD: Cell<Option<u32>> = const { Cell::new(None) };
    }

    fn owns(pid: &Path, socket: &Path, hint: &Cell<Option<u32>>) -> bool {
        let dir = pid.join("fd");
        let matches = |fd: u32| {
            fs::read_link(dir.join(fd.to_string())).ok().as_deref() == Some(socket)
        };
        if hint.get().is_some_and(matches) { return true }
        let Ok(fds) = fs::read_dir(dir.as_path()) else { return false };
        let found = fds.flatten()
            .filter_map(|fd| fd.file_name().to_str()?.parse::<u32>().ok())
            .find(|&fd| matches(fd));
        hint.set(found);
        found.is_some()
    }

    fn listeners(tcp: &str, ui: u16, cdp: u16) -> Option<(String, String)> {
        let loopback = u32::from_ne_bytes([127, 0, 0, 1]);
        let ui_addr = format!("{loopback:08X}:{ui:04X}");
        let cdp_addr = format!("{loopback:08X}:{cdp:04X}");
        let (mut ui_socket, mut cdp_socket) = (None, None);
        // Columns 1, 3 and 9 are local address, state and inode. Scan to EOF
        // even after finding both ports so ambiguous listeners fail closed.
        for line in tcp.lines() {
            let mut fields = line.split_ascii_whitespace();
            let Some(addr) = fields.nth(1) else { continue };
            let slot = if addr == ui_addr {
                &mut ui_socket
            } else if addr == cdp_addr {
                &mut cdp_socket
            } else {
                continue;
            };
            if fields.nth(1)? != "0A" { continue }
            if slot.is_some() { return None }
            let inode = fields.nth(5)?.parse::<u64>().ok()?;
            *slot = Some(format!("socket:[{inode}]"));
        }
        Some((ui_socket?, cdp_socket?))
    }

    fn owned_by_app(proc: &Path, ui: u16, cdp: u16) -> bool {
        if ui == cdp { return false }
        let Ok(tcp) = fs::read_to_string(proc.join("net/tcp")) else { return false };
        let Some((ui_fd, cdp_fd)) = listeners(&tcp, ui, cdp) else { return false };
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
                && UI_FD.with(|hint| owns(&child, Path::new(&ui_fd), hint))
                && CDP_FD.with(|hint| owns(&app, Path::new(&cdp_fd), hint))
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
