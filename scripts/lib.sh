#!/usr/bin/env bash
# Shared utilities, XDG validation, atomic IO, host checks, systemd, and CDP probe for agy-kaze.

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  _C_RESET=$'\033[0m'
  _C_INFO=$'\033[1;34m'
  _C_OK=$'\033[1;32m'
  _C_WARN=$'\033[1;33m'
  _C_ERR=$'\033[1;31m'
else
  _C_RESET=''
  _C_INFO=''
  _C_OK=''
  _C_WARN=''
  _C_ERR=''
fi

log_info() { printf '%s[agy-kaze]%s %s\n' "$_C_INFO" "$_C_RESET" "$*"; }
log_ok()   { printf '%s[agy-kaze OK]%s %s\n' "$_C_OK" "$_C_RESET" "$*"; }
log_warn() { printf '%s[agy-kaze WARN]%s %s\n' "$_C_WARN" "$_C_RESET" "$*" >&2; }
log_err()  { printf '%s[agy-kaze ERROR]%s %s\n' "$_C_ERR" "$_C_RESET" "$*" >&2; }
log_hint() { printf '  Gợi ý: %s\n' "$*" >&2; }

die() {
  log_err "$*"
  exit 1
}

_validate_abs_clean_path() {
  local label="$1"
  local val="$2"
  python3 - "$label" "$val" <<'PY'
import os, sys
label, val = sys.argv[1], sys.argv[2]
if any(ord(c) < 32 or ord(c) == 127 for c in val):
    sys.stderr.write(f"Invalid control character in {label}\n")
    sys.exit(1)
if not val.startswith("/"):
    sys.stderr.write(f"{label} must be an absolute path: {val!r}\n")
    sys.exit(1)
print(os.path.realpath(os.path.abspath(val)).rstrip("/") or "/")
PY
}

init_paths() {
  local home_real
  home_real="$(_validate_abs_clean_path "HOME" "${HOME:-}")" || exit 1
  local raw_data="${XDG_DATA_HOME:-$HOME/.local/share}"
  local raw_cfg="${XDG_CONFIG_HOME:-$HOME/.config}"

  AGY_XDG_DATA="$(_validate_abs_clean_path "XDG_DATA_HOME" "$raw_data")" || exit 1
  AGY_XDG_CONFIG="$(_validate_abs_clean_path "XDG_CONFIG_HOME" "$raw_cfg")" || exit 1

  if [ -n "${XDG_RUNTIME_DIR:-}" ]; then
    AGY_XDG_RUNTIME="$(_validate_abs_clean_path "XDG_RUNTIME_DIR" "$XDG_RUNTIME_DIR")" || exit 1
    python3 - "$AGY_XDG_RUNTIME" <<'PY'
import os, stat, sys
p = sys.argv[1]
if not os.path.exists(p):
    sys.stderr.write(f"XDG_RUNTIME_DIR does not exist: {p}\n")
    sys.exit(1)
st = os.lstat(p)
if stat.S_ISLNK(st.st_mode) or not stat.S_ISDIR(st.st_mode):
    sys.stderr.write(f"XDG_RUNTIME_DIR must be a real directory: {p}\n")
    sys.exit(1)
if st.st_uid != os.getuid():
    sys.stderr.write(f"XDG_RUNTIME_DIR owner mismatch: {p}\n")
    sys.exit(1)
if stat.S_IMODE(st.st_mode) != 0o700:
    sys.stderr.write(f"XDG_RUNTIME_DIR permissions must be 0700 (got {oct(stat.S_IMODE(st.st_mode))}): {p}\n")
    sys.exit(1)
PY
  else
    local fallback_rt="/tmp/agy-kaze-$(id -u)"
    if [ ! -e "$fallback_rt" ] && [ ! -L "$fallback_rt" ]; then
      mkdir -m 0700 -p "$fallback_rt"
    fi
    python3 - "$fallback_rt" <<'PY'
import os, stat, sys
p = sys.argv[1]
st = os.lstat(p)
if stat.S_ISLNK(st.st_mode) or not stat.S_ISDIR(st.st_mode):
    sys.stderr.write(f"Fallback runtime dir is not a real directory: {p}\n")
    sys.exit(1)
if st.st_uid != os.getuid() or stat.S_IMODE(st.st_mode) != 0o700:
    sys.stderr.write(f"Fallback runtime dir unsafe owner/mode: {p}\n")
    sys.exit(1)
PY
    AGY_XDG_RUNTIME="$(realpath -m "$fallback_rt")"
  fi

  AGY_DATA_DIR="$AGY_XDG_DATA/agy-kaze"
  AGY_STATE_FILE="$AGY_DATA_DIR/state.json"
  AGY_STAGING_ROOT="$AGY_DATA_DIR/staging"
  AGY_FURINA_DIR="$AGY_DATA_DIR/furina"
  AGY_FURINA_RELEASES="$AGY_FURINA_DIR/releases"
  AGY_FURINA_CURRENT="$AGY_FURINA_DIR/current"
  AGY_STUDIO_RELEASES="$AGY_DATA_DIR/studio/releases"
  AGY_PERSIST_DATA="$AGY_DATA_DIR/data"
  AGY_THEME_CONFIG="$AGY_PERSIST_DATA/theme_config.json"
  AGY_USER_MEDIA="$AGY_PERSIST_DATA/user_media"
  AGY_BACKUPS_DIR="$AGY_DATA_DIR/backups"
  AGY_BASELINE_DIR="$AGY_BACKUPS_DIR/baseline"
  AGY_TX_BACKUPS_DIR="$AGY_BACKUPS_DIR/tx"

  AGY_LOCK_FILE="$AGY_XDG_RUNTIME/agy-kaze.lock"
  AGY_UNIT_NAME="antigravity-custom-theme.service"
  AGY_UNIT_DIR="$AGY_XDG_CONFIG/systemd/user"
  AGY_UNIT_PATH="$AGY_UNIT_DIR/$AGY_UNIT_NAME"
  AGY_DROPIN_DIR="$AGY_UNIT_DIR/$AGY_UNIT_NAME.d"
  AGY_DESKTOP_FILE="$AGY_XDG_DATA/applications/antigravity.desktop"

  AGY_PLUGIN_ROOT="$home_real/.gemini/config/plugins"
  AGY_PLUGIN_DIR="$AGY_PLUGIN_ROOT/agy-claude-studio"
  AGY_STUDIO_CONFIG="$home_real/.gemini/antigravity/plugin_data/agy-claude-studio/config.json"
  AGY_HOST_CONFIG="$home_real/.gemini/config/config.json"
  AGY_ANTIGRAVITY_CFG_UPPER="$AGY_XDG_CONFIG/Antigravity"
  AGY_ANTIGRAVITY_CFG_LOWER="$AGY_XDG_CONFIG/antigravity"
}

acquire_lock() {
  exec 9>"$AGY_LOCK_FILE"
  if ! flock -n 9; then
    die "Một tiến trình agy-kaze khác đang chạy (lock: $AGY_LOCK_FILE)."
  fi
}

atomic_write_file() {
  local src_file="$1"
  local dest_file="$2"
  local mode="${3:-}"
  python3 - "$src_file" "$dest_file" "$mode" <<'PY'
import os, secrets, stat, sys
src_file, dest_file, mode_arg = sys.argv[1], sys.argv[2], sys.argv[3]
dest_abs = os.path.abspath(dest_file)
parent = os.path.dirname(dest_abs)
os.makedirs(parent, mode=0o755, exist_ok=True)

if os.path.islink(dest_abs):
    sys.stderr.write(f"Refusing to overwrite symlink target (fail-closed): {dest_abs}\n")
    sys.exit(1)

if mode_arg:
    mode = int(mode_arg, 8)
elif os.path.exists(dest_abs):
    mode = stat.S_IMODE(os.lstat(dest_abs).st_mode)
else:
    mode = 0o644

with open(src_file, "rb") as sf:
    data = sf.read()

tmp = os.path.join(parent, f".{os.path.basename(dest_abs)}.tmp.{os.getpid()}.{secrets.token_hex(4)}")
fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, mode)
try:
    view = memoryview(data)
    written = 0
    while written < len(view):
        count = os.write(fd, view[written:])
        if count <= 0:
            raise OSError("Write made no progress")
        written += count
    os.fchmod(fd, mode)
    os.fsync(fd)
except Exception:
    os.close(fd)
    if os.path.lexists(tmp):
        os.unlink(tmp)
    raise
os.close(fd)
os.replace(tmp, dest_abs)
dfd = os.open(parent, os.O_RDONLY)
try:
    os.fsync(dfd)
finally:
    os.close(dfd)
PY
}

atomic_symlink_replace() {
  local target_dest="$1"
  local link_path="$2"
  python3 - "$target_dest" "$link_path" <<'PY'
import os, secrets, sys
target_dest, link_path = sys.argv[1], os.path.abspath(sys.argv[2])
parent = os.path.dirname(link_path)
os.makedirs(parent, mode=0o755, exist_ok=True)
if os.path.lexists(link_path) and not os.path.islink(link_path):
    sys.stderr.write(f"Refusing to replace non-symlink path with symlink: {link_path}\n")
    sys.exit(1)
tmp = os.path.join(parent, f".{os.path.basename(link_path)}.lnk.{os.getpid()}.{secrets.token_hex(4)}")
os.symlink(target_dest, tmp)
os.replace(tmp, link_path)
dfd = os.open(parent, os.O_RDONLY)
try:
    os.fsync(dfd)
finally:
    os.close(dfd)
PY
}

sha256_file() {
  sha256sum "$1" | awk '{print $1}'
}

curl_secure() {
  curl --fail --show-error --location \
    --proto '=https' --proto-redir '=https' \
    --tlsv1.2 --max-redirs 5 \
    --connect-timeout 15 --max-time 120 "$@"
}

check_prereqs() {
  local missing=()
  local cmd
  for cmd in bash flock git cargo rustc node curl sha256sum jq python3 systemctl; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      missing+=("$cmd")
    fi
  done
  if [ "${#missing[@]}" -gt 0 ]; then
    log_hint "Cài các công cụ còn thiếu rồi kiểm tra bằng: command -v ${missing[*]}"
    die "Thiếu công cụ bắt buộc: ${missing[*]}"
  fi

  local node_ver node_major
  node_ver="$(node -v | sed 's/^v//')"
  node_major="${node_ver%%.*}"
  if [ -z "$node_major" ] || [ "$node_major" -lt 22 ]; then
    log_hint "Cài Node.js 22 trở lên rồi kiểm tra bằng: node -v"
    die "Yêu cầu Node.js >= 22 (hiện có v$node_ver)."
  fi

  local sys_state
  sys_state="$(systemctl --user is-system-running 2>/dev/null || true)"
  case "$sys_state" in
    running|degraded) ;;
    *)
      if ! systemctl --user list-units >/dev/null 2>&1; then
        log_hint "Đăng nhập lại bằng tài khoản người dùng rồi chạy: systemctl --user list-units"
        die "Không kết nối được systemd --user manager (trạng thái: ${sys_state:-unknown})."
      fi
      ;;
  esac

  local unit_file_state
  unit_file_state="$(systemctl --user is-enabled "$AGY_UNIT_NAME" 2>/dev/null || true)"
  if [[ "$unit_file_state" == masked || "$unit_file_state" == masked-runtime ]]; then
    log_hint "systemctl --user unmask $AGY_UNIT_NAME"
    die "Unit $AGY_UNIT_NAME đang bị masked."
  fi
}

check_fail_closed_gate() {
  if [ -d "$AGY_PLUGIN_ROOT" ]; then
    local leftovers
    leftovers="$(find "$AGY_PLUGIN_ROOT" -maxdepth 1 \( -name 'agy-claude-studio.agy-old' -o -name '.agy-stage-*' \) 2>/dev/null || true)"
    if [ -n "$leftovers" ]; then
      log_hint "Chạy ./rollback.sh rồi kiểm tra lại các thư mục .agy-old và .agy-stage-*."
      die "Phát hiện thư mục dở dang ($leftovers)."
    fi
  fi

  if [ -f "$AGY_STATE_FILE" ]; then
    python3 - "$AGY_STATE_FILE" "$AGY_XDG_DATA" "$AGY_XDG_CONFIG" <<'PY'
import json, os, shlex, sys
sf, cur_data, cur_cfg = sys.argv[1:]

def reject(message, hint):
    print(message, file=sys.stderr)
    sys.exit(f"  Gợi ý: {hint}")

def invalid_number(value):
    raise ValueError(value)

inspect = f"Kiểm tra bằng jq . {shlex.quote(sf)} hoặc chạy ./rollback.sh."
try:
    with open(sf, encoding="utf-8") as f:
        st = json.load(f, parse_constant=invalid_number)
except (OSError, ValueError, RecursionError):
    reject("Không đọc được state.json hoặc sai cú pháp JSON.", inspect)
if not isinstance(st, dict):
    reject("Gốc của state.json phải là một đối tượng JSON.", inspect)
sv = st.get("schemaVersion", 0)
if type(sv) is not int or sv > 2:
    reject(f"state.json có schemaVersion={sv} không được hỗ trợ.", "Nâng cấp agy-kaze.")
roots = st.get("xdgRoots", {})
if not isinstance(roots, dict):
    reject("xdgRoots trong state.json không hợp lệ.", inspect)
for key, var, current in (("data", "XDG_DATA_HOME", cur_data), ("config", "XDG_CONFIG_HOME", cur_cfg)):
    old = roots.get(key, "")
    if not isinstance(old, str) or "\x00" in old:
        reject(f"Đường dẫn {var} trong state.json không hợp lệ.", inspect)
    if old and os.path.realpath(old) != os.path.realpath(current):
        reject(f"Lệch {var} so với bản đang cài ({old} != {current}).",
               f"Khôi phục đường dẫn cũ bằng: export {var}={shlex.quote(old)}")
pending = st.get("pending")
if pending is not None:
    if not isinstance(pending, dict):
        reject("Trường pending trong state.json không hợp lệ.", inspect)
    reject(f"Giao dịch trước chưa hoàn tất (tx={pending.get('txId', '?')}, op={pending.get('op', '?')}).",
           "Chạy ./rollback.sh trước khi tiếp tục.")
PY
  fi
}

# prune_old_releases <releases_dir> <current_link_or_empty> <keep_id_1> [keep_id_2 ...]
prune_old_releases() {
  [ "$#" -ge 3 ] && [ -n "$1" ] || return 2
  python3 - "$@" <<'PY'
import os, shutil, sys
from pathlib import Path

root, current, *ids = sys.argv[1:]
keep = set(filter(None, ids))
try:
    root = Path(root)
    if root.is_symlink():
        sys.exit("Từ chối dọn thư mục releases là liên kết tượng trưng.")
    if not root.exists():
        print(0)
        sys.exit(0)
    resolved_root = root.resolve()
    if resolved_root == Path("/"):
        sys.exit("Từ chối dọn thư mục gốc.")
    if current and Path(current).is_symlink():
        target = Path(current).resolve()
        if resolved_root in target.parents:
            # A nested target also needs its top-level release to survive.
            keep.update((target.name, target.relative_to(resolved_root).parts[0]))

    # Pin the directory and refuse to follow a replaced symlink.
    fd = os.open(root, os.O_DIRECTORY | os.O_NOFOLLOW)
    os.fchdir(fd)
    os.close(fd)
    count = 0
    with os.scandir(".") as entries:
        for entry in entries:
            if entry.name.startswith(".") or entry.name in keep:
                continue
            if entry.is_dir(follow_symlinks=False):
                shutil.rmtree(entry.name)
                count += 1
    print(count)
except (OSError, RuntimeError) as exc:
    sys.exit(f"Không thể dọn các bản phát hành cũ: {exc}")
PY
}

check_host_closed() {
  python3 - "$AGY_ANTIGRAVITY_CFG_UPPER" "$AGY_ANTIGRAVITY_CFG_LOWER" <<'PY'
import os, socket, sys

cfg_dirs = [os.path.realpath(p) for p in sys.argv[1:]]
uid = os.getuid()
hostname = socket.gethostname()
self_pid = os.getpid()

def is_antigravity_pid(pid: int) -> tuple[bool, str]:
    try:
        st = os.stat(f"/proc/{pid}")
    except OSError:
        return False, ""
    if st.st_uid != uid:
        return False, ""

    exe = ""
    try:
        exe = os.readlink(f"/proc/{pid}/exe")
        if exe.endswith(" (deleted)"):
            exe = exe[:-10]
    except OSError:
        pass

    cmdline = []
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            raw = f.read()
        cmdline = [x.decode("utf-8", "replace") for x in raw.split(b"\x00") if x]
    except OSError:
        pass

    exe_base = os.path.basename(exe).lower()
    if "agy-theme-daemon" in exe_base or "agy-theme" == exe_base:
        return False, ""

    if "antigravity" in exe_base:
        return True, exe or " ".join(cmdline[:2])
    if exe_base == "apprun" and "antigravity" in exe.lower():
        return True, exe
    if "electron" in exe_base:
        for arg in cmdline:
            if arg.startswith("--user-data-dir="):
                ud = os.path.realpath(arg.split("=", 1)[1])
                if ud in cfg_dirs:
                    return True, exe
        for i, arg in enumerate(cmdline):
            if arg == "--user-data-dir" and i + 1 < len(cmdline):
                ud = os.path.realpath(cmdline[i + 1])
                if ud in cfg_dirs:
                    return True, exe
    return False, ""

# Signal (a): SingletonLock
for d in cfg_dirs:
    lock_path = os.path.join(d, "SingletonLock")
    if os.path.lexists(lock_path):
        target = ""
        if os.path.islink(lock_path):
            try:
                target = os.readlink(lock_path)
            except OSError:
                target = ""
        elif os.path.isfile(lock_path):
            try:
                with open(lock_path, "r", encoding="utf-8", errors="ignore") as f:
                    target = f.read().strip()
            except OSError:
                target = ""
        if "-" in target:
            lock_host, pid_s = target.rsplit("-", 1)
            if lock_host == hostname and pid_s.isdigit():
                pid = int(pid_s)
                if pid != self_pid:
                    ok, desc = is_antigravity_pid(pid)
                    if ok:
                        sys.stderr.write(
                            f"Antigravity vẫn đang chạy (SingletonLock PID {pid}: {desc}). "
                            "Hãy lưu công việc và thoát hẳn Antigravity trước khi chạy lệnh này.\n"
                        )
                        sys.exit(1)

# Signal (b): /proc scan for current UID
for entry in os.listdir("/proc"):
    if not entry.isdigit():
        continue
    pid = int(entry)
    if pid == self_pid:
        continue
    ok, desc = is_antigravity_pid(pid)
    if ok:
        sys.stderr.write(
            f"Phát hiện tiến trình Antigravity đang chạy (PID {pid}: {desc}). "
            "Hãy lưu công việc và thoát hẳn Antigravity trước khi tiếp tục.\n"
        )
        sys.exit(1)
PY
}

render_systemd_unit() {
  local current_dir="$1"
  local theme_cfg="$2"
  local out_file="$3"
  python3 - "$current_dir" "$theme_cfg" "$out_file" <<'PY'
import os, sys

current_dir, theme_cfg, out_file = sys.argv[1], sys.argv[2], sys.argv[3]
for label, val in (("current_dir", current_dir), ("theme_cfg", theme_cfg)):
    if any(c in val for c in ("\n", "\r", "\x00")):
        sys.stderr.write(f"Control characters forbidden in systemd path ({label})\n")
        sys.exit(1)

daemon_bin = os.path.join(current_dir, "target", "release", "agy-theme-daemon")

def esc_pct(s: str) -> str:
    return s.replace("%", "%%")

def esc_systemd_arg(s: str, escape_dollar: bool = False) -> str:
    s = esc_pct(s)
    s = s.replace("\\", "\\\\").replace('"', '\\"')
    if escape_dollar:
        s = s.replace("$", "$$")
    return '"' + s + '"'

unit_text = "\n".join([
    "[Unit]",
    "Description=Antigravity Custom Theme Rust Daemon (managed by agy-kaze)",
    "After=default.target",
    "StartLimitIntervalSec=60",
    "StartLimitBurst=5",
    "",
    "[Service]",
    "Type=simple",
    f"WorkingDirectory={esc_pct(current_dir)}",
    f"Environment={esc_systemd_arg('AGY_CONFIG_PATH=' + theme_cfg, escape_dollar=False)}",
    'Environment="AGY_DAEMON_STDOUT=1"',
    f"ExecStart={esc_systemd_arg(daemon_bin, escape_dollar=True)} --root {esc_systemd_arg(current_dir, escape_dollar=True)}",
    "Restart=on-failure",
    "RestartSec=2",
    "StandardOutput=journal",
    "StandardError=journal",
    "",
    "[Install]",
    "WantedBy=default.target",
    "",
])

with open(out_file, "w", encoding="utf-8") as f:
    f.write(unit_text)
PY
}

activate_systemd_unit() {
  systemctl --user daemon-reload
  local unit_state
  unit_state="$(systemctl --user is-enabled "$AGY_UNIT_NAME" 2>/dev/null || true)"
  if [ "$unit_state" = "masked" ]; then
    die "Unit $AGY_UNIT_NAME đang bị masked."
  fi
  systemctl --user reset-failed "$AGY_UNIT_NAME" >/dev/null 2>&1 || true

  local prev_ts
  prev_ts="$(systemctl --user show "$AGY_UNIT_NAME" -p ExecMainStartTimestampMonotonic --value 2>/dev/null || echo 0)"
  prev_ts="${prev_ts:-0}"

  systemctl --user enable "$AGY_UNIT_NAME" >/dev/null
  systemctl --user restart "$AGY_UNIT_NAME"

  sleep 1.5
  local active sub main_pid new_ts restarts expected_exe actual_exe
  active="$(systemctl --user show "$AGY_UNIT_NAME" -p ActiveState --value 2>/dev/null || echo unknown)"
  sub="$(systemctl --user show "$AGY_UNIT_NAME" -p SubState --value 2>/dev/null || echo unknown)"
  main_pid="$(systemctl --user show "$AGY_UNIT_NAME" -p MainPID --value 2>/dev/null || echo 0)"
  new_ts="$(systemctl --user show "$AGY_UNIT_NAME" -p ExecMainStartTimestampMonotonic --value 2>/dev/null || echo 0)"
  restarts="$(systemctl --user show "$AGY_UNIT_NAME" -p NRestarts --value 2>/dev/null || echo 0)"

  if [ "$active" != "active" ] || [ "$sub" != "running" ] || [ "$main_pid" -le 0 ] 2>/dev/null; then
    die "Dịch vụ $AGY_UNIT_NAME không ổn định (ActiveState=$active, SubState=$sub, MainPID=$main_pid)."
  fi
  if [ "${new_ts:-0}" -le "${prev_ts:-0}" ] 2>/dev/null && [ "$prev_ts" != "0" ]; then
    die "Dịch vụ $AGY_UNIT_NAME chưa khởi động tiến trình mới (timestamp không tăng)."
  fi
  if [ "${restarts:-0}" -gt 0 ] 2>/dev/null; then
    die "Dịch vụ $AGY_UNIT_NAME bị restart loop (NRestarts=$restarts)."
  fi

  expected_exe="$(realpath "$AGY_FURINA_CURRENT/target/release/agy-theme-daemon")"
  actual_exe="$(realpath "/proc/$main_pid/exe" 2>/dev/null || true)"
  if [ "$actual_exe" != "$expected_exe" ]; then
    die "Daemon PID $main_pid đang chạy sai binary ($actual_exe != $expected_exe)."
  fi
}

probe_cdp_runtime() {
  python3 - "$AGY_ANTIGRAVITY_CFG_UPPER" "$AGY_ANTIGRAVITY_CFG_LOWER" <<'PY'
import http.client, json, os, re, shutil, subprocess, sys, urllib.request

cfg_dirs = [os.path.realpath(p) for p in sys.argv[1:]]
port_file = None
for d in cfg_dirs:
    cand = os.path.join(d, "DevToolsActivePort")
    if os.path.isfile(cand):
        port_file = cand
        break

result = {
    "port_file": port_file,
    "port": None,
    "ws_path": None,
    "listen_addrs": [],
    "insecure_bind": False,
    "owner_pid_match": False,
    "endpoint_alive": False,
    "ws_match": False,
    "page_targets": 0,
    "status": "no_port_file",
}

if not port_file:
    print(json.dumps(result))
    sys.exit(0)

try:
    with open(port_file, "rb") as f:
        lines = f.read(4096).decode("utf-8", errors="replace").splitlines()
    token = lines[0].strip() if lines else ""
    if not re.fullmatch(r"[0-9]+", token):
        raise ValueError
    port = int(token)
    if not 1 <= port <= 65535:
        raise ValueError
except (OSError, ValueError):
    result["status"] = "invalid_port_file"
    print(json.dumps(result))
    sys.exit(0)

ws_path = lines[1].strip() if len(lines) > 1 else ""
result["port"] = port
result["ws_path"] = ws_path

# Parse /proc/net/tcp and /proc/net/tcp6 for listening sockets on `port`
def decode_ipv4(hex_ip: str) -> str:
    b = bytes.fromhex(hex_ip)
    return ".".join(str(x) for x in reversed(b))

def decode_ipv6(hex_ip: str) -> str:
    raw = bytes.fromhex(hex_ip)
    words = []
    for i in range(0, 16, 4):
        words.append(raw[i:i+4][::-1])
    ip_bytes = b"".join(words)
    if ip_bytes == b"\x00" * 16:
        return "::"
    if ip_bytes == b"\x00" * 15 + b"\x01":
        return "::1"
    if ip_bytes[:12] == b"\x00" * 10 + b"\xff\xff":
        return "::ffff:" + ".".join(str(x) for x in ip_bytes[12:])
    parts = [f"{int.from_bytes(ip_bytes[i:i+2], 'big'):x}" for i in range(0, 16, 2)]
    return ":".join(parts)

listen_inodes = set()
addrs = []
for proc_net, is_v6 in (("/proc/net/tcp", False), ("/proc/net/tcp6", True)):
    try:
        with open(proc_net, "r", encoding="utf-8") as f:
            next(f, None)
            for ln in f:
                cols = ln.split()
                if len(cols) < 10 or cols[3] != "0A":
                    continue
                local_addr = cols[1]
                if ":" not in local_addr:
                    continue
                ip_hex, port_hex = local_addr.split(":", 1)
                if len(ip_hex) != (32 if is_v6 else 8):
                    continue
                try:
                    if int(port_hex, 16) != port:
                        continue
                    ip_str = decode_ipv6(ip_hex) if is_v6 else decode_ipv4(ip_hex)
                except ValueError:
                    continue
                addrs.append(ip_str)
                listen_inodes.add(cols[9])
    except (OSError, ValueError):
        continue

# Fallback / enrichment via ss if available
ss_cmd = shutil.which("ss")
if not addrs and ss_cmd:
    try:
        out = subprocess.run(
            [ss_cmd, "-H", "-ltnp"], capture_output=True, text=True,
            errors="replace", check=False, timeout=3,
        ).stdout
    except (OSError, subprocess.SubprocessError):
        out = ""
    for ln in out.splitlines():
        m = re.search(rf"(\S+):{port}\b", ln)
        if m:
            addrs.append(m.group(1).strip("[]"))

result["listen_addrs"] = sorted(set(addrs))
for a in result["listen_addrs"]:
    if a in ("0.0.0.0", "::", "*") or (a not in ("127.0.0.1", "::1", "::ffff:127.0.0.1")):
        result["insecure_bind"] = True

# Check socket inode ownership against current user's Antigravity PIDs
uid = os.getuid()
if listen_inodes:
    try:
        entries = os.listdir("/proc")
    except OSError:
        entries = []
    for entry in entries:
        if not entry.isdigit():
            continue
        pid = int(entry)
        try:
            if os.stat(f"/proc/{pid}").st_uid != uid:
                continue
            exe = os.readlink(f"/proc/{pid}/exe").lower()
        except OSError:
            continue
        if "antigravity" not in exe and "electron" not in exe:
            continue
        fd_dir = f"/proc/{pid}/fd"
        try:
            for fdname in os.listdir(fd_dir):
                try:
                    lnk = os.readlink(f"{fd_dir}/{fdname}")
                except OSError:
                    continue
                if lnk.startswith("socket:[") and lnk[8:-1] in listen_inodes:
                    result["owner_pid_match"] = True
                    break
        except OSError:
            continue
        if result["owner_pid_match"]:
            break

if not result["listen_addrs"]:
    result["status"] = "stale_port_file"
    print(json.dumps(result))
    sys.exit(0)

# Pick loopback address to probe
probe_hosts = []
if "127.0.0.1" in result["listen_addrs"] or "::ffff:127.0.0.1" in result["listen_addrs"]:
    probe_hosts.append("127.0.0.1")
if "::1" in result["listen_addrs"]:
    probe_hosts.append("[::1]")
if not probe_hosts:
    probe_hosts.append("127.0.0.1")

opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
MAX_HTTP_BYTES = 1024 * 1024

def reject_constant(value):
    raise ValueError(value)

def read_json(url):
    with opener.open(url, timeout=2.0) as resp:
        body = resp.read(MAX_HTTP_BYTES + 1)
    if len(body) > MAX_HTTP_BYTES:
        raise ValueError("CDP response too large")
    return json.loads(body.decode("utf-8"), parse_constant=reject_constant)

result["status"] = "unreachable"
for host in probe_hosts:
    base = f"http://{host}:{port}/json"
    try:
        ver_data = read_json(f"{base}/version")
        if not isinstance(ver_data, dict):
            raise ValueError("Expected version object")
        ws_url = ver_data.get("webSocketDebuggerUrl", "")
        if not isinstance(ws_url, str):
            raise ValueError("Expected WebSocket URL string")
        targets = read_json(f"{base}/list")
        if not isinstance(targets, list):
            raise ValueError("Expected target list")
    except (ValueError, RecursionError):
        result["status"] = "invalid_response"
        continue
    except (OSError, http.client.HTTPException):
        continue

    result["page_targets"] = sum(
        1 for t in targets
        if isinstance(t, dict) and t.get("type") == "page"
        and not str(t.get("url", "")).startswith("devtools://")
    )
    result["ws_match"] = bool(ws_url) and ws_path in ws_url
    result["endpoint_alive"] = True
    result["status"] = "alive"
    break

print(json.dumps(result))
PY
}
