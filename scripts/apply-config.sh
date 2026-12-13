#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
source "$SCRIPT_DIR/lib.sh"

PRESET_FILE="$REPO_ROOT/config/claude-studio.json"
GUARDRAILS_FILE="$REPO_ROOT/config/guardrails.json"

usage() {
  cat <<'EOF'
Usage:
  apply-config.sh --init <studio_config>
  apply-config.sh --enforce-guardrails <studio_config>
  apply-config.sh --reset-config <studio_config>
  apply-config.sh --check [--json] <studio_config>
  apply-config.sh --check <studio_config> --json
  apply-config.sh --set-host-plugin <host_config> <true|false>
  apply-config.sh --restore-host-plugin <host_config> <absent|unset|true|false>
EOF
}

validate_studio_json() {
  local target="$1" mode="${2:-validate}" report rc=0
  report="$(python3 - "$target" "$mode" "$GUARDRAILS_FILE" <<'PY'
import json, shlex, sys

path, mode, guardrails_file = sys.argv[1:]
result = dict(ok=False, configPath=path, checkedCount=0, drift=[], error=None, remediation=None)

def finish(error=None, action=None):
    result["error"] = error
    result["ok"] = not error and not result["drift"]
    if action:
        result["remediation"] = f"./scripts/apply-config.sh {action} {shlex.quote(path)}"
    try:
        print(json.dumps(result, allow_nan=False))
    except (ValueError, RecursionError):
        result.update(ok=False, drift=[], error="Giá trị JSON vượt giới hạn hỗ trợ.", remediation="Sửa giá trị trong " + path)
        print(json.dumps(result))
    sys.exit(0 if result["ok"] else 1)

def invalid_number(value):
    raise ValueError(value)

try:
    with open(path, encoding="utf-8") as f:
        config = json.load(f, parse_constant=invalid_number)
except FileNotFoundError:
    finish(f"Thiếu file cấu hình Studio: {path}", "--init")
except OSError as exc:
    finish(f"Không đọc được cấu hình Studio: {exc}")
except (ValueError, RecursionError):
    finish(f"Sai cú pháp JSON trong {path}. Hãy sửa JSON hoặc đặt lại cấu hình.", "--reset-config")
if not isinstance(config, dict):
    finish(f"Gốc của {path} phải là một đối tượng JSON.", "--reset-config")
version = config.get("configSchemaVersion", 2)
if type(version) is not int or not 0 <= version <= 2:
    finish(f"configSchemaVersion={version} trong {path} không được hỗ trợ (tối đa 2).", "--reset-config")

if mode != "validate":
    with open(guardrails_file, encoding="utf-8") as f:
        rules = json.load(f)["guardrails"]
    result["checkedCount"] = len(rules)
    for key, rule in rules.items():
        current, expected = config.get(key), rule["value"]
        # JSON false and numeric zero are distinct.
        if type(current) is not type(expected) or current != expected:
            result["drift"].append(dict(key=key, current=current, expected=expected, reason=rule["reason"]))
    if result["drift"]:
        finish(action="--enforce-guardrails")
finish()
PY
)" || rc=$?
  if [ "$mode" = "--json" ]; then
    printf '%s\n' "$report"
  elif [ "$rc" -ne 0 ]; then
    log_err "$(jq -r '.error // "Các khóa guardrail bị lệch trong \(.configPath):"' <<<"$report")"
    jq -r '.drift[] | "  - \(.key): hiện tại=\(.current | tojson), yêu cầu=\(.expected | tojson) (\(.reason))"' <<<"$report" >&2
    local hint
    hint="$(jq -r '.remediation // empty' <<<"$report")"
    if [ -n "$hint" ]; then
      log_hint "$hint"
    fi
  fi
  return "$rc"
}

cmd_init() {
  local target="$1"
  local tmp
  tmp="$(mktemp)"
  trap 'rm -f "$tmp"' RETURN

  if [ ! -f "$target" ]; then
    cp "$PRESET_FILE" "$tmp"
    atomic_write_file "$tmp" "$target"
    log_ok "Đã tạo cấu hình Claude Studio tối giản tại $target"
    return 0
  fi

  validate_studio_json "$target"
  cmd_enforce_guardrails "$target"
}

cmd_enforce_guardrails() {
  local target="$1"
  if [ ! -f "$target" ]; then
    cmd_init "$target"
    return 0
  fi
  validate_studio_json "$target"

  local changed_report
  changed_report="$(jq -r -n --slurpfile cur "$target" --slurpfile gr "$GUARDRAILS_FILE" '
    ($cur[0]) as $c |
    ($gr[0].guardrails) as $g |
    [ $g | to_entries[] | select($c[.key] != .value.value) | .key as $key |
      "  - \(.key): \(if ($c | has($key)) then $c[$key] else "<unset>" end | tojson) -> \(.value.value | tojson) (\(.value.reason))"
    ] | .[]
  ')"

  if [ -n "$changed_report" ]; then
    log_warn "Áp lại các khóa guardrail chống xung đột trong $target:"
    printf '%s\n' "$changed_report" >&2
  fi

  local tmp
  tmp="$(mktemp)"
  trap 'rm -f "$tmp"' RETURN

  jq -n --slurpfile preset "$PRESET_FILE" --slurpfile cur "$target" --slurpfile gr "$GUARDRAILS_FILE" '
    ($preset[0]) + ($cur[0]) + (
      $gr[0].guardrails | with_entries(.value = .value.value)
    )
  ' > "$tmp"

  atomic_write_file "$tmp" "$target"
}

cmd_reset_config() {
  local target="$1"
  local tmp
  tmp="$(mktemp)"
  trap 'rm -f "$tmp"' RETURN
  jq '.' "$PRESET_FILE" > "$tmp"
  atomic_write_file "$tmp" "$target"
  log_ok "Đã đặt lại toàn bộ cấu hình Studio theo preset mặc định: $target"
}

cmd_set_host_plugin() {
  local host_cfg="$1"
  local enabled="$2"
  if [ "$enabled" != "true" ] && [ "$enabled" != "false" ]; then
    die "Giá trị enabled phải là true hoặc false (nhận: $enabled)"
  fi

  if [ -f "$host_cfg" ]; then
    if ! jq -es 'length == 1 and (.[0] | type) == "object"' "$host_cfg" >/dev/null 2>&1; then
      log_hint "jq -s . \"$host_cfg\""
      die "Host config không phải JSON object hợp lệ: $host_cfg"
    fi
  fi

  local tmp
  tmp="$(mktemp)"
  trap 'rm -f "$tmp"' RETURN
  if [ -f "$host_cfg" ]; then
    jq --argjson en "$enabled" '
      .plugins = (if (.plugins | type) == "object" then .plugins else {} end) |
      .plugins["agy-claude-studio"] = (
        if (.plugins["agy-claude-studio"] | type) == "object"
        then .plugins["agy-claude-studio"] + {enabled: $en}
        else {enabled: $en}
        end
      )
    ' "$host_cfg" > "$tmp"
  else
    jq -n --argjson en "$enabled" '{plugins: {"agy-claude-studio": {enabled: $en}}}' > "$tmp"
  fi
  atomic_write_file "$tmp" "$host_cfg"
}

cmd_restore_host_plugin() {
  local host_cfg="$1"
  local prev_state="$2"
  if [ ! -f "$host_cfg" ]; then
    return 0
  fi
  if ! jq -es 'length == 1 and (.[0] | type) == "object"' "$host_cfg" >/dev/null 2>&1; then
    log_hint "jq -s . \"$host_cfg\""
    die "Host config bị lỗi JSON, không dám sửa: $host_cfg"
  fi

  local tmp
  tmp="$(mktemp)"
  trap 'rm -f "$tmp"' RETURN

  case "$prev_state" in
    absent)
      jq '
        if (.plugins | type) == "object" then
          del(.plugins["agy-claude-studio"].enabled) |
          if .plugins["agy-claude-studio"] == {} then del(.plugins["agy-claude-studio"]) else . end |
          if (.plugins | length) == 0 then del(.plugins) else . end
        else . end
      ' "$host_cfg" > "$tmp"
      ;;
    unset)
      jq 'del(.plugins["agy-claude-studio"].enabled)' "$host_cfg" > "$tmp"
      ;;
    true|false)
      jq --argjson en "$prev_state" '
        .plugins = (if (.plugins | type) == "object" then .plugins else {} end) |
        .plugins["agy-claude-studio"] = (
          if (.plugins["agy-claude-studio"] | type) == "object"
          then .plugins["agy-claude-studio"] + {enabled: $en}
          else {enabled: $en}
          end
        )
      ' "$host_cfg" > "$tmp"
      ;;
    *)
      die "Trạng thái prev_state không hợp lệ: $prev_state"
      ;;
  esac
  atomic_write_file "$tmp" "$host_cfg"
}

[ "$#" -ge 2 ] || { usage >&2; exit 2; }
case "$1" in
  --init)
    [ "$#" -eq 2 ] || { usage >&2; exit 2; }
    cmd_init "$2"
    ;;
  --enforce-guardrails)
    [ "$#" -eq 2 ] || { usage >&2; exit 2; }
    cmd_enforce_guardrails "$2"
    ;;
  --reset-config)
    [ "$#" -eq 2 ] || { usage >&2; exit 2; }
    cmd_reset_config "$2"
    ;;
  --check)
    if [ "$#" -eq 2 ] && [ "$2" != "--json" ]; then
      validate_studio_json "$2" check
    elif [ "$#" -eq 3 ] && [ "$2" = "--json" ]; then
      validate_studio_json "$3" --json
    elif [ "$#" -eq 3 ] && [ "$3" = "--json" ]; then
      validate_studio_json "$2" --json
    else
      usage >&2
      exit 2
    fi
    ;;
  --set-host-plugin)
    [ "$#" -eq 3 ] || { usage >&2; exit 2; }
    cmd_set_host_plugin "$2" "$3"
    ;;
  --restore-host-plugin)
    [ "$#" -eq 3 ] || { usage >&2; exit 2; }
    cmd_restore_host_plugin "$2" "$3"
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac
