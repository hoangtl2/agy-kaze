#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$REPO_ROOT/scripts/lib.sh"

init_paths
# shellcheck disable=SC1091
source "$REPO_ROOT/config/upstream.env"

HAS_ERR=0
RUNTIME_UNVERIFIED=0

printf '=== AGY-KAZE STATUS ===\n'

# ── Tầng 1: Phiên bản & Artifact ─────────────────────────────────────────────
printf '\n[1/4] Phiên bản & Artifact\n'
if [ ! -f "$AGY_STATE_FILE" ]; then
  log_err "Chưa cài đặt agy-kaze ($AGY_STATE_FILE không tồn tại)."
  exit 1
fi

ACT_ID="$(jq -r '.active.releaseId // "none"' "$AGY_STATE_FILE")"
ACT_FC="$(jq -r '.active.furinaCommit // ""' "$AGY_STATE_FILE")"
ACT_SV="$(jq -r '.active.studioVersion // ""' "$AGY_STATE_FILE")"
ACT_DH="$(jq -r '.active.deployedHash // ""' "$AGY_STATE_FILE")"
PREV_ID="$(jq -r '.previous.releaseId // "none"' "$AGY_STATE_FILE")"
PEND_TX="$(jq -r '.pending.txId // "none"' "$AGY_STATE_FILE")"

printf '  Active release : %s\n' "$ACT_ID"
printf '  Previous       : %s\n' "$PREV_ID"
printf '  Pending tx     : %s\n' "$PEND_TX"

if [ "$PEND_TX" != "none" ]; then
  log_err "Còn giao dịch dang dở ($PEND_TX). Hãy chạy './rollback.sh'."
  HAS_ERR=1
fi

if [ "$ACT_FC" != "$FURINA_COMMIT" ] || [ "$ACT_SV" != "$EOSGLYPH_VERSION" ]; then
  log_warn "Pin repo (Furina=${FURINA_COMMIT:0:12}, Studio=$EOSGLYPH_VERSION) khác bản đang active."
fi

if [ -f "$AGY_PLUGIN_DIR/plugin.json" ]; then
  CUR_DH="$(python3 "$REPO_ROOT/scripts/extract-studio-zip.py" hash --dir "$AGY_PLUGIN_DIR" 2>/dev/null || echo "error")"
  if [ "$CUR_DH" = "$ACT_DH" ]; then
    log_ok "Plugin Studio khớp deployedHash (${CUR_DH:0:12})."
  else
    log_err "deployedHash của plugin Studio bị lệch ($CUR_DH != $ACT_DH)."
    HAS_ERR=1
  fi
  if [ -d "$AGY_PLUGIN_DIR/scripts/ops" ]; then
    OPS_CNT="$(find "$AGY_PLUGIN_DIR/scripts/ops" -maxdepth 2 -type f 2>/dev/null | wc -l | tr -d ' ')"
    printf '  scripts/ops    : %s file cá nhân (được loại trừ khỏi hash upstream)\n' "$OPS_CNT"
  fi
else
  log_err "Thiếu plugin Studio tại $AGY_PLUGIN_DIR"
  HAS_ERR=1
fi

# ── Tầng 2: Dịch vụ systemd ──────────────────────────────────────────────────
printf '\n[2/4] Dịch vụ Systemd (%s)\n' "$AGY_UNIT_NAME"
UNIT_STATE="$(systemctl --user is-enabled "$AGY_UNIT_NAME" 2>/dev/null || echo "missing")"
ACTIVE_STATE="$(systemctl --user show "$AGY_UNIT_NAME" -p ActiveState --value 2>/dev/null || echo "unknown")"
SUB_STATE="$(systemctl --user show "$AGY_UNIT_NAME" -p SubState --value 2>/dev/null || echo "unknown")"
MAIN_PID="$(systemctl --user show "$AGY_UNIT_NAME" -p MainPID --value 2>/dev/null || echo "0")"
NRESTARTS="$(systemctl --user show "$AGY_UNIT_NAME" -p NRestarts --value 2>/dev/null || echo "0")"
FRAG_PATH="$(systemctl --user show "$AGY_UNIT_NAME" -p FragmentPath --value 2>/dev/null || echo "")"

printf '  Unit state     : enabled=%s active=%s/%s MainPID=%s NRestarts=%s\n' \
  "$UNIT_STATE" "$ACTIVE_STATE" "$SUB_STATE" "$MAIN_PID" "$NRESTARTS"

if [ "$UNIT_STATE" = "masked" ] || [ "$ACTIVE_STATE" != "active" ] || [ "$SUB_STATE" != "running" ]; then
  log_err "Daemon Furina chưa chạy ổn định."
  HAS_ERR=1
else
  EXP_EXE="$(realpath -m "$AGY_FURINA_CURRENT/target/release/agy-theme-daemon")"
  ACT_EXE="$(realpath "/proc/$MAIN_PID/exe" 2>/dev/null || true)"
  if [ "$ACT_EXE" != "$EXP_EXE" ]; then
    log_err "MainPID $MAIN_PID chạy sai binary ($ACT_EXE != $EXP_EXE)."
    HAS_ERR=1
  else
    log_ok "Daemon binary khớp furina/current ($FRAG_PATH)."
  fi
  if [ "${NRESTARTS:-0}" -gt 0 ] 2>/dev/null; then
    log_warn "Daemon từng khởi động lại $NRESTARTS lần."
  fi
fi

# ── Tầng 3: Cấu hình & Launcher ──────────────────────────────────────────────
printf '\n[3/4] Cấu hình & Launcher\n'
if "$REPO_ROOT/scripts/apply-config.sh" --check "$AGY_STUDIO_CONFIG"; then
  log_ok "10 khóa guardrail Studio đạt chuẩn."
else
  HAS_ERR=1
fi

HOST_EN="$(jq -r '.plugins["agy-claude-studio"].enabled // "missing"' "$AGY_HOST_CONFIG" 2>/dev/null || echo "missing")"
if [ "$HOST_EN" = "true" ]; then
  log_ok "Plugin agy-claude-studio đã bật trong $AGY_HOST_CONFIG."
else
  log_err "Plugin agy-claude-studio chưa bật trong host config ($HOST_EN)."
  HAS_ERR=1
fi

SKIP_D="$(jq -r '.skipDesktop // false' "$AGY_STATE_FILE")"
if [ "$SKIP_D" = "true" ]; then
  printf '  Launcher       : skipDesktop=true (người dùng tự quản lý cờ CDP)\n'
else
  if python3 "$REPO_ROOT/scripts/pin-linux-desktop.py" --status --file "$AGY_DESKTOP_FILE"; then
    :
  else
    log_warn "Launcher desktop chưa gắn cờ CDP (hãy chạy lại './setup.sh' hoặc mở bằng --remote-debugging-port=0)."
    HAS_ERR=1
  fi
  printf '  Lưu ý CLI      : Mở từ menu ứng dụng sẽ dùng cờ trên; mở qua terminal cần tự thêm --remote-debugging-port=0.\n'
fi

# ── Tầng 4: Runtime CDP thực tế ──────────────────────────────────────────────
printf '\n[4/4] Runtime CDP & Kết nối trực tiếp\n'
CDP_JSON="$(probe_cdp_runtime)"
CDP_STATUS="$(printf '%s' "$CDP_JSON" | jq -r '.status')"
CDP_ADDRS="$(printf '%s' "$CDP_JSON" | jq -r '.listen_addrs | join(",")')"
CDP_INSEC="$(printf '%s' "$CDP_JSON" | jq -r '.insecure_bind')"
CDP_OWNER="$(printf '%s' "$CDP_JSON" | jq -r '.owner_pid_match')"
CDP_PAGES="$(printf '%s' "$CDP_JSON" | jq -r '.page_targets')"

case "$CDP_STATUS" in
  alive)
    if [ "$CDP_INSEC" = "true" ]; then
      log_warn "CẢNH BÁO BẢO MẬT: Cổng CDP đang lắng nghe ngoài loopback ($CDP_ADDRS)!"
    fi
    if [ "$CDP_OWNER" != "true" ]; then
      log_warn "Không xác nhận được PID sở hữu socket CDP trùng với Antigravity."
    fi
    printf '  CDP Endpoint   : alive (%s, page_targets=%s)\n' "$CDP_ADDRS" "$CDP_PAGES"
    if [ -x "$AGY_FURINA_CURRENT/target/release/agy-theme" ]; then
      if "$AGY_FURINA_CURRENT/target/release/agy-theme" --root "$AGY_FURINA_CURRENT" verify; then
        log_ok "Furina verify PASS (lưu ý: chỉ xác nhận lớp Furina; widget Clawd/Effort cần nghiệm thu trực quan)."
      else
        log_err "Furina verify thất bại dù cổng CDP đang sống."
        HAS_ERR=1
      fi
    fi
    ;;
  no_port_file|stale_port_file)
    log_warn "Chờ mở ứng dụng từ menu ($CDP_STATUS). Cài đặt đạt nhưng tầng runtime chưa xác minh."
    RUNTIME_UNVERIFIED=1
    ;;
  *)
    log_warn "Không thể kết nối CDP ($CDP_STATUS, addrs=${CDP_ADDRS:-none})."
    RUNTIME_UNVERIFIED=1
    ;;
esac

if [ "$HAS_ERR" -ne 0 ]; then
  exit 1
fi
if [ "$RUNTIME_UNVERIFIED" -ne 0 ]; then
  exit 2
fi
exit 0
