#!/usr/bin/env bash
set -uo pipefail
export PYTHONDONTWRITEBYTECODE=1

usage() {
  printf 'Usage: ./scripts/doctor.sh [--json] [-h|--help]\n  Kiểm tra môi trường và bản cài đặt agy-kaze (chỉ đọc).\n'
}

JSON=false
HELP=false
for arg in "$@"; do
  case "$arg" in
    --json) JSON=true ;;
    -h|--help) HELP=true ;;
    *) usage >&2; exit 2 ;;
  esac
done
if $HELP; then usage; exit 0; fi
if $JSON; then exec 3>&1 >/dev/null 2>&1; else exec 3>&1; fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$REPO_ROOT/scripts/lib.sh"

# Python is also the report encoder. Keep a valid report if it is unavailable.
if ! command -v python3 >/dev/null; then
  if $JSON; then
    printf '%s\n' '{"schemaVersion":1,"ok":false,"exitCode":1,"checks":{"toolchain":{"ok":false,"missing":["python3"]},"session":{"ok":false},"presets":{"ok":false},"install":{"ok":false,"status":"unknown"}},"warnings":[],"errors":["Thiếu python3"],"hints":["Cài Python 3 rồi chạy lại."]}' >&3
  else
    printf 'Công cụ: Thiếu python3. Chưa kiểm tra phiên, preset và bản cài đặt.\n  Gợi ý: Cài Python 3 rồi chạy lại.\n'
  fi
  exit 1
fi

issues=()
issue() { issues+=("$section" "$1" "$2" "$3"); }

# Keep the report descriptor out of every probe, including nested status calls.
{
  section=toolchain
  missing=()
  for tool in bash flock git cargo rustc node curl sha256sum jq python3 systemctl; do
    if ! command -v "$tool" >/dev/null; then
      missing+=("$tool")
      if [[ $tool != node ]]; then
        issue errors "Thiếu lệnh $tool." "Cài $tool và kiểm tra PATH."
      fi
    fi
  done
  node_version="$(node -v 2>/dev/null)" || node_version=''
  rust_version="$(rustc --version 2>/dev/null)" || rust_version=''
  if ! [[ $node_version =~ ^v?([0-9]+)(\.|$) ]] || (( 10#${BASH_REMATCH[1]} < 22 )); then
    issue errors "Cần Node.js >= 22 (hiện tại: ${node_version:-không xác định})." 'Cài Node.js >= 22 và kiểm tra node -v.'
  fi

  section=session
  runtime="${XDG_RUNTIME_DIR:-}"
  while [[ $runtime == */ && $runtime != / ]]; do runtime=${runtime%/}; done
  if [[ -z $runtime ]]; then
    issue warnings 'Chưa đặt XDG_RUNTIME_DIR.' 'Đăng nhập lại phiên người dùng để nhận XDG_RUNTIME_DIR.'
  elif [[ $runtime != /* || ! -d $runtime || -L $runtime ||
          $(stat -c '%u:%a' -- "$runtime" 2>/dev/null) != "$UID:700" ]]; then
    issue errors 'XDG_RUNTIME_DIR không hợp lệ.' "Chọn thư mục tuyệt đối, không phải liên kết, thuộc UID $UID với quyền 0700."
  fi
  systemd="$(systemctl --user is-system-running 2>/dev/null)"
  case "$systemd" in
    running|degraded) ;;
    *)
      if systemctl --user list-units --no-pager >/dev/null 2>&1; then
        systemd=reachable
      else
        systemd=unreachable
        issue errors 'Không kết nối được systemd của người dùng.' 'Kiểm tra phiên đăng nhập và chạy systemctl --user list-units.'
      fi ;;
  esac

  ime_env="${GTK_IM_MODULE:-} ${QT_IM_MODULE:-} ${XMODIFIERS:-}"
  ime=''
  AGY_STUDIO_CONFIG="${HOME:-}/.gemini/antigravity/plugin_data/agy-claude-studio/config.json"
  if [[ ${ime_env,,} =~ (fcitx|ibus|bamboo|unikey) ]]; then
    ime=${BASH_REMATCH[1]}
    if [[ -f $AGY_STUDIO_CONFIG ]] && jq -e '.smoothCaret == true' "$AGY_STUDIO_CONFIG" >/dev/null 2>&1; then
      issue warnings "smoothCaret có thể gây lỗi gõ tiếng Việt với $ime." 'Đặt "smoothCaret": false trong cấu hình Studio.'
    fi
  fi

  section=presets
  guardrails="$(jq -ers 'select(length == 1) | .[0].guardrails | objects | length' "$REPO_ROOT/config/guardrails.json" 2>/dev/null)" || guardrails=''
  if [[ $guardrails != 10 ]]; then
    issue errors 'Cấu hình guardrail không hợp lệ.' 'Kiểm tra cú pháp và 10 khóa guardrails trong config/guardrails.json.'
  fi
  if ! python3 -B "$REPO_ROOT/scripts/inspect-presets.py" --strict --json >/dev/null 2>&1; then
    issue errors 'Preset hoặc tài nguyên không đạt yêu cầu.' 'Chạy python3 -B scripts/inspect-presets.py --strict để xem chi tiết.'
  fi

  section=install
  status=unknown
  report=''
  if data="$(_validate_abs_clean_path XDG_DATA_HOME "${XDG_DATA_HOME:-${HOME:-}/.local/share}" 2>/dev/null)"; then
    AGY_STATE_FILE="$data/agy-kaze/state.json"
    if [[ -L $AGY_STATE_FILE && ! -e $AGY_STATE_FILE ]]; then
      issue errors "Liên kết trạng thái bị hỏng: $AGY_STATE_FILE" "ls -l \"$AGY_STATE_FILE\""
    elif [[ -f $AGY_STATE_FILE ]]; then
      # Never let status.sh enter init_paths' mkdir branch.
      status=0
      report="$(XDG_RUNTIME_DIR="${runtime:-/run/user/$UID}" "$REPO_ROOT/status.sh" --json 2>/dev/null)" || status=$?
    else
      status=not_installed
    fi
  else
    issue errors 'XDG_DATA_HOME không hợp lệ.' 'Dùng đường dẫn tuyệt đối cho XDG_DATA_HOME.'
  fi
} 3>&-

# Stream the status report without a temporary file or argument size limit.
printf '%s' "$report" | python3 -B -c '
import json, os, sys

mode, missing, node, rust, systemd, ime, guards, status, *issues = sys.argv[1:]
session = os.getenv("XDG_SESSION_TYPE") or "unknown"
install = {"installed": status not in ("unknown", "not_installed"), "status": status}
checks = {
    "toolchain": dict(missing=missing.split(), nodeVersion=node, rustcVersion=rust),
    "session": dict(type=session, runtimeDir=os.getenv("XDG_RUNTIME_DIR"), systemd=systemd, ime=ime),
    "presets": dict(guardrailCount=int(guards) if guards else None),
    "install": install,
}
result = dict(schemaVersion=1, checks=checks, errors=[], warnings=[], hints=[])
if install["installed"]:
    code = int(status)
    try:
        report = json.load(sys.stdin)
        overall = report["overall"]
        if code not in (0, 1, 2) or overall != ("ok", "error", "unverified")[code]:
            raise ValueError
    except (ValueError, TypeError, KeyError):
        report = {}
        overall = "unknown"
    install.update(status=overall, overall=overall, exitCode=code)
    has_error = False
    for item in report.get("remediations", []):
        message = item["issue"]
        tier = report.get("tiers", {}).get(item.get("tier"), {})
        level = "errors" if code == 1 and message in tier.get("errors", []) else "warnings"
        has_error |= level == "errors"
        issues.extend(("install", level, message, item["command"]))
    if (code == 1 and not has_error) or overall == "unknown":
        issues.extend(("install", "errors", "Kiểm tra bản cài đặt thất bại.", "./status.sh"))
    elif code == 2 and not report.get("remediations"):
        issues.extend(("install", "warnings", "Chưa xác minh phiên chạy.", "./status.sh"))

details = {
    "toolchain": "Node.js {}, {}".format(node or "?", rust or "rustc ?"),
    "session": f"{session}, systemd {systemd}" + (f", IME {ime}" if ime else ""),
    "presets": f"{guards or 0}/10 guardrail, kiểm tra nghiêm ngặt",
    "install": {"not_installed":"chưa cài đặt", "ok":"đã cài đặt", "error":"có lỗi",
                "unverified":"chưa xác minh"}.get(install["status"], "không rõ"),
}
labels = dict(toolchain="Công cụ", session="Phiên làm việc", presets="Preset", install="Bản cài đặt")
by_section = {key: [] for key in checks}
for i in range(0, len(issues), 4):
    section, level, message, hint = issues[i:i+4]
    by_section[section].append((level, message, hint))
for key, check in checks.items():
    items = by_section[key]
    check["ok"] = all(level != "errors" for level, _, _ in items)
    if mode != "true":
        state = "Lỗi" if not check["ok"] else "Cảnh báo" if items else "OK"
        print(f"[{state}] {labels[key]}: {details[key]}")
    for level, message, hint in items:
        result[level].append(message)
        result["hints"].append(hint)
        if mode != "true":
            print(f"  {message}\n  Gợi ý: {hint}")
code = int(bool(result["errors"]))
if mode == "true":
    print(json.dumps(dict(result, ok=not code, exitCode=code), ensure_ascii=False))
sys.exit(code)
' "$JSON" "${missing[*]}" "$node_version" "$rust_version" "$systemd" "$ime" "$guardrails" "$status" "${issues[@]}" >&3
