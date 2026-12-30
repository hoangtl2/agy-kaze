// Standalone fixture for the pinned Furina selector. The suite runs the patched
// copy under rustc, with /proc redirected to its own disposable directory.
#[derive(Clone)]
pub struct CdpTarget {
    id: String,
    target_type: String,
    title: String,
    url: String,
    web_socket_debugger_url: String,
}

struct PortInfo { port: u16 }
fn read_port_info() -> Option<PortInfo> { Some(PortInfo { port: 9000 }) }

pub fn filter_antigravity_pages(targets: Vec<CdpTarget>) -> Vec<CdpTarget> {
    targets
        .into_iter()
        .filter(|t| {
            if t.target_type != "page" || t.web_socket_debugger_url.is_empty() {
                return false;
            }
            if t.url.starts_with("devtools://")
                || t.url.starts_with("chrome-extension://")
                || t.url.starts_with("data:")
            {
                return false;
            }
            // Strictly attach only to Antigravity UI (`https://127.0.0.1:` or workbench/launchpad),
            // never to user localhost dev servers (`http://127.0.0.1:8787/`, etc.).
            t.url.starts_with("https://127.0.0.1:")
                || t.url.contains("workbench")
                || t.url.contains("launchpad")
        })
        .collect()
}

fn page(url: &str) -> CdpTarget {
    CdpTarget {
        id: "A01F".into(),
        target_type: "page".into(),
        title: "Antigravity".into(),
        url: url.into(),
        web_socket_debugger_url: "ws://127.0.0.1:9000/devtools/page/A01F".into(),
    }
}

fn accepted(t: CdpTarget) -> bool {
    !filter_antigravity_pages(vec![t]).is_empty()
}

#[test]
fn http_ui_requires_both_live_listeners() {
    use std::fs;
    use std::os::unix::fs::symlink;
    for dir in ["proc/net", "proc/123/fd", "proc/456/fd"] {
        fs::create_dir_all(dir).unwrap();
    }
    let addr = u32::from_ne_bytes([127, 0, 0, 1]);
    let tcp = format!("0: {addr:08X}:2328 0 0A 0 0 0 0 0 11\n1: {addr:08X}:1F90 0 0A 0 0 0 0 0 22\n");
    fs::write("proc/net/tcp", &tcp).unwrap();
    fs::write("proc/123/comm", "antigravity\n").unwrap();
    fs::write("proc/456/comm", "language_server\n").unwrap();
    fs::write("proc/456/status", "PPid:\t123\n").unwrap();
    symlink("socket:[11]", "proc/123/fd/4").unwrap();
    symlink("socket:[22]", "proc/456/fd/5").unwrap();

    let ui = page("http://127.0.0.1:8080/");
    assert!(accepted(ui.clone()));
    assert!(accepted(page("http://127.0.0.1:8080/?project=outside-of-project")));
    // Also accept the renamed Antigravity App 2.43.1+ executable comm name and chat route URL/title.
    fs::write("proc/123/comm", "antigravity-app\n").unwrap();
    assert!(accepted(page("http://127.0.0.1:8080/?project=outside-of-project")));
    assert!(accepted(CdpTarget {
        title: "My Chat - Outside of Project - Antigravity".into(),
        ..page("http://127.0.0.1:8080/c/5437bfbc-944a-4041-9993-1974575b6662?project=outside-of-project")
    }));
    fs::write("proc/123/comm", "antigravity\n").unwrap();
    for url in [
        "data:text/html,Antigravity", "http://localhost:8080/", "http://127.0.0.1:8080@other/",
        "http://127.0.0.1:0/", "http://127.0.0.1:65536/", "http://127.0.0.1:8787/",
        "http://127.0.0.1:8080/workbench", "http://127.0.0.1:8080/?launchpad",
        "http://127.0.0.1:8080/?project=foo#bar", "http://127.0.0.1:08080/",
        "http://127.0.0.1:8080/c/not-a-uuid!", "http://127.0.0.1:8080/c/abc#frag",
    ] {
        assert!(!accepted(page(url)), "{url}");
    }
    assert!(!accepted(CdpTarget { title: "Antigravity preview".into(), ..ui.clone() }));
    assert!(!accepted(CdpTarget { target_type: "worker".into(), ..ui.clone() }));
    assert!(!accepted(CdpTarget { id: "ABC".into(), ..ui.clone() }));
    for ws in ["", "ws://127.0.0.1:9001/devtools/page/A01F", "ws://other:9000/devtools/page/A01F"] {
        assert!(!accepted(CdpTarget { web_socket_debugger_url: ws.into(), ..ui.clone() }));
    }
    // A file descriptor can move, then be reused for an unrelated socket.
    fs::rename("proc/456/fd/5", "proc/456/fd/6").unwrap();
    symlink("socket:[99]", "proc/456/fd/5").unwrap();
    assert!(accepted(ui.clone()));
    fs::write("proc/net/tcp", tcp.repeat(2)).unwrap();
    assert!(!accepted(ui.clone()));
    fs::write("proc/net/tcp", tcp.replace(" 22", " invalid")).unwrap();
    assert!(!accepted(ui.clone()));
    // A cached PID must never authorize a different listener or parent.
    fs::write("proc/net/tcp", tcp.replace(" 22", " 33")).unwrap();
    assert!(!accepted(ui.clone()));
    fs::write("proc/net/tcp", &tcp).unwrap();
    fs::write("proc/456/status", "PPid:\t789\n").unwrap();
    assert!(!accepted(ui.clone()));
    fs::write("proc/456/status", "PPid:\t123\n").unwrap();
    assert!(accepted(ui.clone()));
    fs::remove_file("proc/123/fd/4").unwrap();
    assert!(!accepted(ui));
}

#[test]
fn legacy_targets_still_match() {
    for url in ["https://127.0.0.1:8000/", "vscode-file://vscode-app/workbench.html", "https://localhost/launchpad"] {
        assert!(accepted(page(url)));
    }
}
