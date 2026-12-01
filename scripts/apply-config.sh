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
  apply-config.sh --check <studio_config>
  apply-config.sh --set-host-plugin <host_config> <true|false>
  apply-config.sh --restore-host-plugin <host_config> <absent|unset|true|false>
EOF
}

validate_studio_json() {
  local target="$1"
  if ! jq -e 'type == "object"' "$target" >/dev/null 2>&1; then
    die "File cấu hình không hợp lệ hoặc không phải JSON object: $target"
  fi
  local sv
  sv="$(jq -r '.configSchemaVersion // 2' "$target")"
  if ! [[ "$sv" =~ ^[0-9]+$ ]] || [ "$sv" -gt 2 ]; then
    die "configSchemaVersion=$sv trong $target vượt quá mức hỗ trợ (2). Hãy kiểm tra lại trước khi ghi."
  fi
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
    [ $g | to_entries[] | select($c[.key] != .value.value) |
      "  - \(.key): \($c[.key] // "<unset>" | tojson) -> \(.value.value | tojson) (\(.value.reason))"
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

cmd_check() {
  local target="$1"
  if [ ! -f "$target" ]; then
    log_err "Thiếu file cấu hình Studio: $target"
    return 1
  fi
  validate_studio_json "$target"
  local drift
  drift="$(jq -r -n --slurpfile cur "$target" --slurpfile gr "$GUARDRAILS_FILE" '
    ($cur[0]) as $c |
    ($gr[0].guardrails) as $g |
    [ $g | to_entries[] | select($c[.key] != .value.value) |
      "  - \(.key): hiện tại=\($c[.key] // "<unset>" | tojson), yêu cầu=\(.value.value | tojson) (\(.value.reason))"
    ] | .[]
  ')"
  if [ -n "$drift" ]; then
    log_err "Các khóa guardrail bị lệch trong $target:"
    printf '%s\n' "$drift" >&2
    return 1
  fi
  return 0
}

cmd_set_host_plugin() {
  local host_cfg="$1"
  local enabled="$2"
  if [ "$enabled" != "true" ] && [ "$enabled" != "false" ]; then
    die "Giá trị enabled phải là true hoặc false (nhận: $enabled)"
  fi

  local tmp
  tmp="$(mktemp)"
  trap 'rm -f "$tmp"' RETURN

  if [ -f "$host_cfg" ]; then
    if ! jq -e 'type == "object"' "$host_cfg" >/dev/null 2>&1; then
      die "Host config không phải JSON object hợp lệ: $host_cfg"
    fi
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
  if ! jq -e 'type == "object"' "$host_cfg" >/dev/null 2>&1; then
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
    [ "$#" -eq 2 ] || { usage >&2; exit 2; }
    cmd_check "$2"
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
