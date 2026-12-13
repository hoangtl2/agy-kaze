#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf 'Usage: ./status.sh [--json] [-h|--help]\n  --json  Xuất trạng thái 4 tầng dưới dạng JSON.\n'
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

# Reserve the original stdout exclusively for the report, including when
# helpers print their own diagnostics or Furina writes to both streams.
if $JSON; then exec 3>&1 >/dev/null 2>&1; fi

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$REPO_ROOT/scripts/lib.sh"
source "$REPO_ROOT/config/upstream.env"

INSTALLED=false
EXIT_CODE=0
TIER=artifacts
ISSUES=()
CDP_JSON='{"status":"skipped"}'
VERIFY=skipped
BINARY_OK=false
GUARD_OK=false
HOST_EN=false
SKIP_D=false
DESKTOP_OK=null

issue() {
  local level="$1" message="$2" command="$3"
  ISSUES+=("$TIER" "$level" "$message" "$command")
  if [ "$level" = errors ]; then
    EXIT_CODE=1
    log_err "$message"
  else
    log_warn "$message"
  fi
  printf '  Gợi ý: %s\n' "$command" >&2
}

finish() {
  if $JSON; then
    jq --argjson installed "$INSTALLED" --argjson code "$EXIT_CODE" \
      --arg active "${ACT_ID:-none}" --arg previous "${PREV_ID:-none}" --arg pending "${PEND_TX:-none}" \
      --arg commit "${ACT_FC:-}" --arg version "${ACT_SV:-}" --arg hash "${ACT_DH:-}" --arg actual "${CUR_DH:-}" \
      --arg unit "${UNIT_STATE:-unknown}" --arg state "${ACTIVE_STATE:-unknown}" --arg sub "${SUB_STATE:-unknown}" \
      --arg pid "${MAIN_PID:-0}" --arg restarts "${NRESTARTS:-0}" --argjson binary "$BINARY_OK" \
      --argjson guard "$GUARD_OK" --argjson host "$HOST_EN" \
      --argjson skip "$SKIP_D" --argjson desktop "$DESKTOP_OK" \
      --arg verify "$VERIFY" --args '
      . as $cdp |
      $ARGS.positional as $args |
      [range(0; $args|length; 4) as $i |
        {tier:$args[$i], level:$args[$i+1], issue:$args[$i+2], command:$args[$i+3]}] as $issues |
      def tier($name; $checked):
        [$issues[] | select(.tier == $name)] as $items |
        {errors: [$items[] | select(.level == "errors").issue],
         warnings: [$items[] | select(.level == "warnings").issue]} |
        .ok = ($checked and (.errors|length == 0));
      ($cdp.status == "alive" and $verify != "fail") as $verified |
      {schemaVersion:1, installed:$installed, exitCode:$code,
       overall:["ok","error","unverified"][$code],
       tiers:{
         artifacts:(tier("artifacts"; $installed) + {
           activeRelease:$active, previousRelease:$previous, pendingTx:$pending,
           furinaCommit:$commit, studioVersion:$version, deployedHash:$hash, currentHash:$actual}),
         systemd:(tier("systemd"; $binary) + {
           unitState:$unit, activeState:$state, subState:$sub, mainPID:($pid|tonumber? // 0),
           nRestarts:($restarts|tonumber? // 0), binaryMatches:$binary}),
         config:(tier("config"; $guard) + {
           guardrailsOk:$guard, hostPluginEnabled:$host, skipDesktop:$skip, desktopOk:$desktop}),
         runtime:(tier("runtime"; $verified) + {verified:$verified, cdp:$cdp, furinaVerify:$verify})
       }, remediations:[$issues[] | del(.level)]}
    ' -- "${ISSUES[@]}" <<< "$CDP_JSON" >&3
  fi
  exit "$EXIT_CODE"
}

# init_paths can exit the shell directly when XDG validation fails.
path_error() {
  issue errors "Không khởi tạo được đường dẫn XDG. Kiểm tra các biến môi trường và quyền của thư mục runtime." 'env | grep "^XDG_"'
  finish
}
if $JSON; then trap path_error EXIT; fi
init_paths
trap - EXIT
printf '=== AGY-KAZE STATUS ===\n'
printf '\n[1/4] Phiên bản & Artifact\n'
if [ ! -f "$AGY_STATE_FILE" ]; then
  issue errors "Chưa cài đặt agy-kaze ($AGY_STATE_FILE không tồn tại)." './setup.sh'
  finish
fi
INSTALLED=true
if [ -L "$AGY_FURINA_CURRENT" ] && [ ! -d "$AGY_FURINA_CURRENT" ]; then
  issue errors "Liên kết Furina bị hỏng: $AGY_FURINA_CURRENT" './rollback.sh'
fi

# Read one snapshot. Keep malformed state and embedded line breaks out of
# the field list, and only pass validated booleans to jq --argjson.
if ! fields="$(jq -ers '
  select(length == 1) | .[0] |
  select(.skipDesktop | type == "boolean" or type == "null") |
  def field: type == "string" and length > 0 and length < 4096 and (test("[\\x00-\\x1f]")|not);
  select(.pending == null or (.pending.txId | field)) |
  select(.previous.releaseId == null or (.previous.releaseId | field)) |
  (if .active == null and .pending != null then ["none", "", "", ""]
   else [.active.releaseId, .active.furinaCommit, .active.studioVersion, .active.deployedHash]
     | select(all(.[]; field))
   end) as $active |
  $active[], (.previous.releaseId // "none"), (.pending.txId // "none"), (.skipDesktop // false | tostring)
' "$AGY_STATE_FILE" 2>/dev/null)"; then
  issue errors "Không đọc được trạng thái hợp lệ từ $AGY_STATE_FILE." './setup.sh'
  finish
fi
mapfile -t values <<< "$fields"
ACT_ID="${values[0]}"
ACT_FC="${values[1]}"
ACT_SV="${values[2]}"
ACT_DH="${values[3]}"
PREV_ID="${values[4]}"
PEND_TX="${values[5]}"
SKIP_D="${values[6]}"

printf '  Active release : %s\n' "$ACT_ID"
printf '  Previous       : %s\n' "$PREV_ID"
printf '  Pending tx     : %s\n' "$PEND_TX"
if [ "$PEND_TX" != none ]; then
  issue errors "Còn giao dịch dang dở ($PEND_TX)." './rollback.sh'
  if [ "$ACT_ID" = none ]; then finish; fi
fi
if [ "$ACT_FC" != "$FURINA_COMMIT" ] || [ "$ACT_SV" != "$EOSGLYPH_VERSION" ]; then
  issue warnings "Pin repo (Furina=${FURINA_COMMIT:0:12}, Studio=$EOSGLYPH_VERSION) khác bản đang active." './update.sh'
fi

if [ -f "$AGY_PLUGIN_DIR/plugin.json" ]; then
  if CUR_DH="$(python3 "$REPO_ROOT/scripts/extract-studio-zip.py" hash --dir "$AGY_PLUGIN_DIR" 2>/dev/null)" &&
     [ "$CUR_DH" = "$ACT_DH" ]; then
    log_ok "Plugin Studio khớp deployedHash (${CUR_DH:0:12})."
  else
    issue errors "deployedHash của plugin Studio bị lệch (${CUR_DH:-error} != $ACT_DH)." './update.sh'
  fi
  if [ -d "$AGY_PLUGIN_DIR/scripts/ops" ]; then
    OPS_CNT="$(find "$AGY_PLUGIN_DIR/scripts/ops" -maxdepth 2 -type f 2>/dev/null | wc -l | tr -d ' ' || true)"
    printf '  scripts/ops    : %s file cá nhân (được loại trừ khỏi hash upstream)\n' "$OPS_CNT"
  fi
else
  issue errors "Thiếu plugin Studio tại $AGY_PLUGIN_DIR" './update.sh'
fi

TIER=systemd
printf '\n[2/4] Dịch vụ Systemd (%s)\n' "$AGY_UNIT_NAME"
unit_property() {
  systemctl --user show "$AGY_UNIT_NAME" -p "$1" --value 2>/dev/null || true
}
UNIT_STATE="$(systemctl --user is-enabled "$AGY_UNIT_NAME" 2>/dev/null || true)"
UNIT_STATE="${UNIT_STATE:-missing}"
ACTIVE_STATE="$(unit_property ActiveState)"
SUB_STATE="$(unit_property SubState)"
MAIN_PID="$(unit_property MainPID)"
NRESTARTS="$(unit_property NRestarts)"
FRAG_PATH="$(unit_property FragmentPath)"

printf '  Unit state     : enabled=%s active=%s/%s MainPID=%s NRestarts=%s\n' \
  "$UNIT_STATE" "$ACTIVE_STATE" "$SUB_STATE" "$MAIN_PID" "$NRESTARTS"

RESTART="systemctl --user restart $AGY_UNIT_NAME"
if [[ "$UNIT_STATE" == masked* ]]; then
  issue errors "Dịch vụ $AGY_UNIT_NAME bị khóa (masked)." "systemctl --user unmask $AGY_UNIT_NAME"
elif [ "$ACTIVE_STATE" != active ] || [ "$SUB_STATE" != running ]; then
  issue errors "Daemon Furina chưa chạy ổn định." "$RESTART"
else
  EXP_EXE="$(realpath -m "$AGY_FURINA_CURRENT/target/release/agy-theme-daemon" || true)"
  ACT_EXE="$(realpath -e "/proc/$MAIN_PID/exe" 2>/dev/null || true)"
  if [ -z "$ACT_EXE" ] || [ "$ACT_EXE" != "$EXP_EXE" ]; then
    issue errors "MainPID $MAIN_PID chạy sai binary ($ACT_EXE != $EXP_EXE)." "$RESTART"
  else
    BINARY_OK=true
    log_ok "Daemon binary khớp furina/current ($FRAG_PATH)."
  fi
  if [ "${NRESTARTS:-0}" -gt 0 ] 2>/dev/null; then
    issue warnings "Daemon từng khởi động lại $NRESTARTS lần." "journalctl --user -u $AGY_UNIT_NAME"
  fi
fi

TIER=config
printf '\n[3/4] Cấu hình & Launcher\n'
if [ -e "$AGY_THEME_CONFIG" ] || [ -L "$AGY_THEME_CONFIG" ]; then
  if [ ! -f "$AGY_THEME_CONFIG" ] || ! jq -es 'length == 1 and (.[0] | type) == "object"' "$AGY_THEME_CONFIG" >/dev/null 2>&1; then
    issue errors "Không đọc được cấu hình theme hợp lệ: $AGY_THEME_CONFIG" "jq . \"$AGY_THEME_CONFIG\""
  fi
fi

if "$REPO_ROOT/scripts/apply-config.sh" --check "$AGY_STUDIO_CONFIG"; then
  GUARD_OK=true
  log_ok "10 khóa guardrail Studio đạt chuẩn."
else
  issue errors "Cấu hình guardrail Studio không đạt chuẩn." "./scripts/apply-config.sh --enforce-guardrails \"$AGY_STUDIO_CONFIG\""
fi

if jq -es 'length == 1 and .[0].plugins["agy-claude-studio"].enabled == true' "$AGY_HOST_CONFIG" >/dev/null 2>&1; then
  HOST_EN=true
  log_ok "Plugin agy-claude-studio đã bật trong $AGY_HOST_CONFIG."
else
  issue errors "Plugin agy-claude-studio chưa bật trong host config." "./scripts/apply-config.sh --set-host-plugin \"$AGY_HOST_CONFIG\" true"
fi

if [ "$SKIP_D" = true ]; then
  printf '  Launcher       : skipDesktop=true (người dùng tự quản lý cờ CDP)\n'
else
  if python3 "$REPO_ROOT/scripts/pin-linux-desktop.py" --status --file "$AGY_DESKTOP_FILE"; then
    DESKTOP_OK=true
  else
    DESKTOP_OK=false
    issue errors "Launcher desktop chưa gắn cờ CDP." './setup.sh'
  fi
  printf '  Lưu ý CLI      : Mở từ menu ứng dụng sẽ dùng cờ trên; mở qua terminal cần tự thêm --remote-debugging-port=0.\n'
fi

TIER=runtime
printf '\n[4/4] Runtime CDP & Kết nối trực tiếp\n'
if ! CDP_JSON="$(probe_cdp_runtime | jq -ces 'select(length == 1) | .[0] | select(.status | type == "string")')"; then
  CDP_JSON='{"status":"probe_failed"}'
fi
CDP_STATUS="$(jq -r '.status' <<< "$CDP_JSON")"
CDP_ADDRS="$(jq -r '(.listen_addrs // []) | join(",")' <<< "$CDP_JSON")"
if [ "$CDP_STATUS" = alive ]; then
  if jq -e '.insecure_bind' <<< "$CDP_JSON" >/dev/null; then
    issue warnings "CẢNH BÁO BẢO MẬT: Cổng CDP đang lắng nghe ngoài loopback ($CDP_ADDRS)!" 'antigravity --remote-debugging-address=127.0.0.1 --remote-debugging-port=0'
  fi
  if ! jq -e '.owner_pid_match' <<< "$CDP_JSON" >/dev/null; then
    issue warnings "Không xác nhận được PID sở hữu socket CDP trùng với Antigravity." 'ss -ltnp'
  fi
  printf '  CDP Endpoint   : alive (%s, page_targets=%s)\n' "$CDP_ADDRS" "$(jq -r '.page_targets' <<< "$CDP_JSON")"
  if [ -x "$AGY_FURINA_CURRENT/target/release/agy-theme" ]; then
    if "$AGY_FURINA_CURRENT/target/release/agy-theme" --root "$AGY_FURINA_CURRENT" verify; then
      VERIFY=pass
      log_ok "Furina verify PASS (lưu ý: chỉ xác nhận lớp Furina; widget Clawd/Effort cần nghiệm thu trực quan)."
    else
      VERIFY=fail
      issue errors "Furina verify thất bại dù cổng CDP đang sống." "$RESTART"
    fi
  fi
else
  case "$CDP_STATUS" in
    no_port_file|stale_port_file) reason="Chờ mở ứng dụng từ menu ($CDP_STATUS). Tầng runtime chưa xác minh." ;;
    *) reason="Không thể kết nối CDP ($CDP_STATUS, addrs=${CDP_ADDRS:-none})." ;;
  esac
  issue warnings "$reason Mở Antigravity từ menu ứng dụng hoặc chạy lệnh sau." 'antigravity --remote-debugging-port=0'
  if [ "$EXIT_CODE" = 0 ]; then EXIT_CODE=2; fi
fi
finish
