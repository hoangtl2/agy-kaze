#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$REPO_ROOT/scripts/lib.sh"
source "$REPO_ROOT/scripts/tx-helpers.sh"

AUTO_YES=0
DRY_RUN=0

usage() {
  cat <<'EOF'
Usage: rollback.sh [--yes] [--dry-run]
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --yes|-y) AUTO_YES=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *)
      log_err "Tham số không hợp lệ: $1"
      usage >&2
      exit 2
      ;;
  esac
done

if [ "$DRY_RUN" -eq 1 ]; then
  init_preview_paths
  log_info "[dry-run] Kiểm tra rollback (không thay đổi file hay dịch vụ)."
else
  init_paths
  acquire_lock
fi

# Recover interrupted directory swap leftovers first if any exist
recover_stale_dir_leftovers() {
  local old_dir="$AGY_PLUGIN_DIR.agy-old"
  if [ -d "$old_dir" ] || [ -L "$old_dir" ]; then
    if [ ! -e "$AGY_PLUGIN_DIR" ] && [ ! -L "$AGY_PLUGIN_DIR" ]; then
      log_warn "Phát hiện thiếu thư mục plugin trong khi còn $old_dir; đang khôi phục..."
      python3 - "$old_dir" "$AGY_PLUGIN_DIR" <<'PY'
import os, sys
os.rename(sys.argv[1], sys.argv[2])
PY
    else
      rm -rf "$old_dir"
    fi
  fi
  find "$AGY_PLUGIN_ROOT" -maxdepth 1 -name '.agy-stage-*' -exec rm -rf {} + 2>/dev/null || true
}

restore_config_snapshot() {
  local name="$1" target="$2" snapshot="$3"
  if [ -f "$snapshot/$name.json" ]; then
    atomic_write_file "$snapshot/$name.json" "$target" "$(stat -c %a "$snapshot/$name.json")"
  elif jq -e --arg name "$name" '.absentConfigs | arrays | index($name) != null' "$snapshot/manifest.json" >/dev/null; then
    if [ "$name" = host_config ] && [ -f "$target" ] &&
       ! jq -e '. == {"plugins":{"agy-claude-studio":{"enabled":true}}}' "$target" >/dev/null; then
      "$REPO_ROOT/scripts/apply-config.sh" --restore-host-plugin "$target" absent
    else
      rm -f -- "$target"
    fi
  fi
}

recover_pending_tx() {
  local tx_id tx_dir op svc_exists svc_enabled svc_active
  tx_id="$(jq -r '.pending.txId // ""' "$AGY_STATE_FILE")"
  op="$(jq -r '.pending.op // ""' "$AGY_STATE_FILE")"
  tx_dir="$AGY_TX_BACKUPS_DIR/$tx_id"

  log_info "Kế hoạch phục hồi pending: txId=$tx_id, op=$op"
  if [[ -z "$tx_id" || "$tx_id" = */* || "$tx_id" = . || "$tx_id" = .. || -z "$op" ]] ||
     [[ -L "$tx_dir" || -L "$tx_dir/manifest.json" || ! -f "$tx_dir/manifest.json" ]] ||
     ! jq -es --arg tx "$tx_id" --arg op "$op" \
       'length == 1 and (.[0] | type) == "object" and .[0].txId == $tx and .[0].op == $op' "$tx_dir/manifest.json" >/dev/null 2>&1; then
    log_err "Không tìm thấy snapshot hợp lệ cho $tx_id. Giữ giao dịch pending để phục hồi."
    log_hint "Khôi phục snapshot gốc tại $tx_dir (gồm manifest.json) rồi chạy lại ./rollback.sh."
    exit 1
  fi
  if [ "$DRY_RUN" -eq 1 ]; then
    log_ok "Snapshot hợp lệ: $tx_dir"
    return 0
  fi

  log_warn "Đang phục hồi giao dịch dang dở ($tx_id, op=$op)..."
  check_host_closed
  recover_stale_dir_leftovers

  if [ -d "$tx_dir" ]; then
    if systemctl --user is-active "$AGY_UNIT_NAME" >/dev/null 2>&1; then
      systemctl --user stop "$AGY_UNIT_NAME" >/dev/null 2>&1 || true
    fi

    if [ -d "$tx_dir/plugin" ]; then
      local stage_rec="$AGY_PLUGIN_ROOT/.agy-stage-rec-$$"
      rm -rf "$stage_rec"
      cp -a "$tx_dir/plugin" "$stage_rec"
      python3 "$REPO_ROOT/scripts/extract-studio-zip.py" swap --stage "$stage_rec" --target "$AGY_PLUGIN_DIR"
    elif [ "$op" = "setup" ] && [ -d "$AGY_PLUGIN_DIR" ]; then
      rm -rf "$AGY_PLUGIN_DIR"
    fi

    restore_config_snapshot theme_config "$AGY_THEME_CONFIG" "$tx_dir"
    restore_config_snapshot studio_config "$AGY_STUDIO_CONFIG" "$tx_dir"
    restore_config_snapshot host_config "$AGY_HOST_CONFIG" "$tx_dir"
    [ -f "$tx_dir/antigravity.desktop" ] && atomic_write_file "$tx_dir/antigravity.desktop" "$AGY_DESKTOP_FILE" 0644

    local prev_fc
    prev_fc="$(jq -r '.active.furinaBuildId // .active.furinaCommit // empty' "$AGY_STATE_FILE")"
    if [ -n "$prev_fc" ] && [ -d "$AGY_FURINA_RELEASES/$prev_fc" ]; then
      atomic_symlink_replace "$AGY_FURINA_RELEASES/$prev_fc" "$AGY_FURINA_CURRENT"
    fi

    svc_exists="$(jq -r '.pending.serviceBefore.exists // false' "$AGY_STATE_FILE")"
    svc_enabled="$(jq -r '.pending.serviceBefore.enabled // false' "$AGY_STATE_FILE")"
    svc_active="$(jq -r '.pending.serviceBefore.active // false' "$AGY_STATE_FILE")"

    if [ "$svc_exists" = "true" ] && [ -f "$tx_dir/antigravity-custom-theme.service" ]; then
      atomic_write_file "$tx_dir/antigravity-custom-theme.service" "$AGY_UNIT_PATH" 0644
      systemctl --user daemon-reload
      systemctl --user reset-failed "$AGY_UNIT_NAME" >/dev/null 2>&1 || true
      if [ "$svc_enabled" = "true" ]; then
        systemctl --user enable "$AGY_UNIT_NAME" >/dev/null 2>&1 || true
      else
        systemctl --user disable "$AGY_UNIT_NAME" >/dev/null 2>&1 || true
      fi
      if [ "$svc_active" = "true" ]; then
        systemctl --user start "$AGY_UNIT_NAME"
      fi
    elif [ "$op" = "setup" ]; then
      systemctl --user disable "$AGY_UNIT_NAME" >/dev/null 2>&1 || true
      rm -f "$AGY_UNIT_PATH"
      systemctl --user daemon-reload || true
    fi
  else
    log_hint "Khôi phục snapshot gốc tại $tx_dir rồi chạy lại ./rollback.sh."
    die "Thiếu snapshot $tx_dir. Giữ giao dịch pending để phục hồi."
  fi

  if [ "$op" = "setup" ] && jq -e '.active == null' "$AGY_STATE_FILE" >/dev/null; then
    [ ! -L "$AGY_FURINA_CURRENT" ] || rm -- "$AGY_FURINA_CURRENT"
    rm -- "$AGY_STATE_FILE"
    log_ok "Đã hoàn tác lần cài đầu."
    return
  fi

  local cleared
  cleared="$(jq '.pending = null' "$AGY_STATE_FILE")"
  write_state_json "$cleared"
  log_ok "Đã phục hồi xong giao dịch $tx_id và xóa cờ pending."
}

if [ ! -f "$AGY_STATE_FILE" ]; then
  if [ "$DRY_RUN" -eq 1 ]; then
    log_info "Chưa cài đặt (không có state.json). Chỉ dọn thư mục tạm còn sót nếu có."
    exit 0
  fi
  recover_stale_dir_leftovers
  log_info "Chưa có state.json; đã dọn sạch thư mục tạm (nếu có)."
  exit 0
fi

if ! jq -es 'length == 1 and (.[0] | type) == "object"' "$AGY_STATE_FILE" >/dev/null 2>&1; then
  log_err "state.json không hợp lệ. Không thể quay lui."
  log_hint "./status.sh"
  exit 1
fi

PENDING_VAL="$(jq -c '.pending' "$AGY_STATE_FILE")"
if [ "$PENDING_VAL" != "null" ]; then
  recover_pending_tx
  exit 0
fi

if [ "$DRY_RUN" -eq 0 ]; then
  recover_stale_dir_leftovers
fi

# Case 2: Proactive offline rollback from active -> previous
PREV_OBJ="$(jq -c '.previous // null' "$AGY_STATE_FILE")"
if [ "$PREV_OBJ" = "null" ]; then
  log_info "Không có phiên bản previous để quay lui."
  log_hint "Chạy ./uninstall.sh nếu muốn gỡ cài đặt."
  exit 0
fi

CUR_ID="$(jq -r '.active.releaseId' "$AGY_STATE_FILE")"
PREV_ID="$(jq -r '.previous.releaseId' "$AGY_STATE_FILE")"
PREV_FC="$(jq -r '(.previous.furinaBuildId // .previous.furinaCommit) | strings' "$AGY_STATE_FILE")"
PREV_SV="$(jq -r '.previous.studioVersion' "$AGY_STATE_FILE")"
PREV_SC="$(jq -r '.previous.studioCommit' "$AGY_STATE_FILE")"
PREV_SRD="$(jq -r '.previous.studioReleaseDir | strings' "$AGY_STATE_FILE")"
PREV_HASH="$(jq -r '.previous.deployedHash' "$AGY_STATE_FILE")"

previous_error() {
  log_err "$1"
  if [ "$#" -eq 1 ]; then
    log_hint "./status.sh"
  else
    log_hint "Khôi phục artifact gốc của $PREV_ID từ bản sao lưu vào $2 rồi kiểm tra lại bằng ./rollback.sh --dry-run."
  fi
  exit 1
}

if [[ -z "$PREV_FC" || "$PREV_FC" == /* || "/$PREV_FC/" == */../* ]]; then
  previous_error "Đường dẫn Furina của previous không hợp lệ."
fi
if [[ -z "$PREV_SRD" || "$PREV_SRD" == /* || "/$PREV_SRD/" == */../* ]]; then
  previous_error "Đường dẫn Studio của previous không hợp lệ."
fi

PREV_FURINA_DIR="$AGY_FURINA_RELEASES/$PREV_FC"
PREV_STUDIO_DIR="$AGY_DATA_DIR/$PREV_SRD"

printf 'Quay lui phiên bản: %s -> %s\n' "$CUR_ID" "$PREV_ID"
daemon="$PREV_FURINA_DIR/target/release/agy-theme-daemon"
[ -f "$daemon" ] && [ -x "$daemon" ] ||
  previous_error "Thiếu daemon Furina hoặc không thể thực thi ($daemon)." "$PREV_FURINA_DIR"
[ -f "$PREV_STUDIO_DIR/plugin.json" ] ||
  previous_error "Thiếu plugin.json của Studio ($PREV_STUDIO_DIR)." "$PREV_STUDIO_DIR"
VERIFY_PREV_HASH="$(python3 "$REPO_ROOT/scripts/extract-studio-zip.py" hash --dir "$PREV_STUDIO_DIR")" ||
  previous_error "Không đọc được checksum Studio." "$PREV_STUDIO_DIR"
[ "$VERIFY_PREV_HASH" = "$PREV_HASH" ] ||
  previous_error "Sai checksum deployedHash của Studio ($VERIFY_PREV_HASH != $PREV_HASH)." "$PREV_STUDIO_DIR"

if [ "$DRY_RUN" -eq 1 ]; then
  log_ok "Daemon Furina, Studio plugin.json và checksum deployedHash hợp lệ."
  exit 0
fi
if [ "$AUTO_YES" -ne 1 ]; then
  read -r -p "Xác nhận quay lui về phiên bản trước? [y/N] " ans
  case "${ans:-N}" in
    y|Y|yes|YES) ;;
    *) die "Đã hủy quay lui." ;;
  esac
fi

check_prereqs
check_host_closed

TX_ID="tx-rb-$(date -u +%Y%m%d%H%M%S)-$$"
capture_tx_snapshot "$TX_ID" "rollback"

on_rb_err() {
  log_err "rollback.sh gặp lỗi giữa chừng ở $TX_ID. Chạy lại './rollback.sh' để phục hồi."
}
trap on_rb_err ERR

if systemctl --user is-active "$AGY_UNIT_NAME" >/dev/null 2>&1; then
  systemctl --user stop "$AGY_UNIT_NAME" >/dev/null 2>&1 || true
fi

# Preserve current user scripts/ops across rollback
STAGE_PLUGIN_DIR="$AGY_PLUGIN_ROOT/.agy-stage-$TX_ID"
OPS_SRC=""
if [ -d "$AGY_TX_BACKUPS_DIR/$TX_ID/scripts_ops" ]; then
  OPS_SRC="$AGY_TX_BACKUPS_DIR/$TX_ID/scripts_ops"
fi
python3 "$REPO_ROOT/scripts/extract-studio-zip.py" stage \
  --release "$PREV_STUDIO_DIR" \
  --stage "$STAGE_PLUGIN_DIR" \
  --ops-from "$OPS_SRC" >/dev/null

check_host_closed

python3 "$REPO_ROOT/scripts/extract-studio-zip.py" swap \
  --stage "$STAGE_PLUGIN_DIR" \
  --target "$AGY_PLUGIN_DIR"

ensure_furina_media_link "$PREV_FURINA_DIR"
atomic_symlink_replace "$PREV_FURINA_DIR" "$AGY_FURINA_CURRENT"

UNIT_TMP="$(mktemp)"
render_systemd_unit "$AGY_FURINA_CURRENT" "$AGY_THEME_CONFIG" "$UNIT_TMP"
atomic_write_file "$UNIT_TMP" "$AGY_UNIT_PATH" 0644
UNIT_HASH="$(sha256_file "$UNIT_TMP")"
rm -f "$UNIT_TMP"
activate_systemd_unit

"$REPO_ROOT/scripts/apply-config.sh" --enforce-guardrails "$AGY_STUDIO_CONFIG"
"$REPO_ROOT/scripts/apply-config.sh" --set-host-plugin "$AGY_HOST_CONFIG" true

# Verify installed layers
"$REPO_ROOT/scripts/apply-config.sh" --check "$AGY_STUDIO_CONFIG"
ACTUAL_HASH="$(python3 "$REPO_ROOT/scripts/extract-studio-zip.py" hash --dir "$AGY_PLUGIN_DIR")"
if [ "$ACTUAL_HASH" != "$PREV_HASH" ]; then
  log_err "deployedHash không khớp sau khi quay lui."
  log_hint "Chạy lại ./rollback.sh để phục hồi snapshot của $TX_ID."
  exit 1
fi

# Swap active <-> previous cleanly and clear pending
OLD_ACTIVE="$(jq -c '.active' "$AGY_STATE_FILE")"
NEW_ACTIVE="$(jq -c --arg uh "$UNIT_HASH" '.previous + {appliedUnitHash: $uh}' "$AGY_STATE_FILE")"
FINAL_STATE="$(jq -n \
  --slurpfile st "$AGY_STATE_FILE" \
  --argjson na "$NEW_ACTIVE" \
  --argjson oa "$OLD_ACTIVE" \
  '$st[0] | .active = $na | .previous = $oa | .pending = null')"
write_state_json "$FINAL_STATE"
trap - ERR

log_ok "Đã quay lui hoàn tất về $PREV_ID (hỗ trợ quay lui đảo chiều tiếp nếu cần)."
"$REPO_ROOT/status.sh" || true
