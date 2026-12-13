#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$REPO_ROOT/scripts/lib.sh"
source "$REPO_ROOT/scripts/tx-helpers.sh"

PURGE=0
AUTO_YES=0
DRY_RUN=0

usage() {
  cat <<'EOF'
Usage: uninstall.sh [--purge] [--yes] [--dry-run]
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --purge) PURGE=1; shift ;;
    --yes|-y) AUTO_YES=1; shift ;;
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
  log_info "[dry-run] Không thay đổi file, lockfile hay systemd."
  if [ -f "$AGY_STATE_FILE" ] && ! jq -es 'length == 1 and (.[0] | type) == "object" and .[0].pending == null' "$AGY_STATE_FILE" >/dev/null 2>&1; then
    log_err "Giao dịch còn pending hoặc state.json không hợp lệ."
    log_hint "./rollback.sh"
    exit 1
  fi
else
  init_paths
  acquire_lock
  check_fail_closed_gate
fi
if [ ! -f "$AGY_STATE_FILE" ]; then
  if [ "$PURGE" -eq 0 ] || [ ! -f "$AGY_BASELINE_DIR/manifest.json" ]; then
    log_info "Không có bản cài agy-kaze đang quản lý."
    exit 0
  fi
elif [ "$DRY_RUN" -eq 0 ]; then
  check_host_closed
fi

MANIFEST="$AGY_BASELINE_DIR/manifest.json"
if [ ! -f "$MANIFEST" ]; then
  log_err "Thiếu baseline để khôi phục bản cài trước."
  log_hint "Khôi phục $AGY_BASELINE_DIR từ bản sao lưu rồi chạy lại ./uninstall.sh."
  exit 1
fi
if ! jq -es 'length == 1 and (.[0] | type) == "object"' "$MANIFEST" >/dev/null 2>&1; then
  log_err "manifest.json của baseline không hợp lệ."
  log_hint "Khôi phục $AGY_BASELINE_DIR từ bản sao lưu rồi chạy lại ./uninstall.sh."
  exit 1
fi

if [ "$PURGE" -eq 1 ]; then
  printf 'Chế độ --purge sẽ xóa vĩnh viễn các đường dẫn dữ liệu do agy-kaze quản lý:\n'
  printf '  - %s (gồm theme_config.json, user_media, releases, backups)\n' "$AGY_DATA_DIR"
  if [ -f "$AGY_STATE_FILE" ] && jq -e '.ownership.plugin == true' "$AGY_STATE_FILE" >/dev/null; then
    printf '  - %s\n' "$(dirname "$AGY_STUDIO_CONFIG")"
  fi
  if [ "$DRY_RUN" -eq 0 ] && [ "$AUTO_YES" -ne 1 ]; then
    read -r -p "Bạn chắc chắn muốn xóa toàn bộ dữ liệu cá nhân ở trên? [y/N] " ans
    case "${ans:-N}" in
      y|Y|yes|YES) ;;
      *) die "Đã hủy gỡ cài đặt --purge." ;;
    esac
  fi
fi

if [ ! -f "$AGY_STATE_FILE" ]; then
  if [ "$DRY_RUN" -eq 1 ]; then exit 0; fi
  rm -rf -- "$AGY_DATA_DIR"
  log_ok "Đã xóa dữ liệu còn lại của agy-kaze."
  exit 0
fi

OWN_UNIT="$(jq -r '.ownership.unit == true' "$AGY_STATE_FILE")"
OWN_PLUGIN="$(jq -r '.ownership.plugin == true' "$AGY_STATE_FILE")"
OWN_DESKTOP="$(jq -r '.ownership.desktop == true' "$AGY_STATE_FILE")"

restore_unit_available() {
  [ -f "$MANIFEST" ] && [ "$(jq -r '.serviceBefore.exists // false' "$MANIFEST")" = true ] &&
    [ -f "$AGY_BASELINE_DIR/$AGY_UNIT_NAME" ]
}

preserve_ops() {
  [ "$PURGE" -eq 0 ] && [ -d "$AGY_PLUGIN_DIR/scripts/ops" ] && [ ! -L "$AGY_PLUGIN_DIR/scripts/ops" ]
}

previous_host_state() {
  if [ -f "$MANIFEST" ]; then
    jq -r '.hostPluginBefore // "absent"' "$MANIFEST"
  else
    printf 'absent'
  fi
}

should_restore_desktop() {
  [ "$OWN_DESKTOP" = "true" ] && [ -f "$AGY_DESKTOP_FILE" ] &&
    ! jq -e '.desktopHadFlag == true' "$MANIFEST" >/dev/null
}

restore_desktop() {
  local expected_hash=""
  [ -f "$AGY_STATE_FILE" ] && expected_hash="$(jq -r '.active.appliedDesktopHash // ""' "$AGY_STATE_FILE")"
  "$REPO_ROOT/scripts/pin-linux-desktop.py" --restore "$@" \
    --file "$AGY_DESKTOP_FILE" \
    --backup "$AGY_BASELINE_DIR/antigravity.desktop.orig" \
    --expected-hash "$expected_hash"
}

if [ "$DRY_RUN" -eq 1 ]; then
  if [ "$OWN_UNIT" = true ]; then
    if restore_unit_available; then
      service="$(jq -r '.serviceBefore | "enabled=\(.enabled // false), active=\(.active // false)"' "$MANIFEST")"
      log_info "Khôi phục systemd unit $AGY_UNIT_PATH ($service)"
    else
      log_info "Dừng, vô hiệu hóa và gỡ systemd unit $AGY_UNIT_PATH"
    fi
  else
    log_info "Giữ nguyên systemd unit $AGY_UNIT_PATH"
  fi

  if [ "$OWN_PLUGIN" = true ]; then
    if preserve_ops; then
      log_info "Bảo lưu scripts/ops vào $AGY_PERSIST_DATA/preserved-scripts-ops/"
    elif [ "$PURGE" -eq 1 ]; then
      log_info "Không bảo lưu scripts/ops (--purge)"
    fi
    if [ -d "$AGY_BASELINE_DIR/plugin" ]; then
      log_info "Khôi phục plugin $AGY_PLUGIN_DIR từ baseline"
    elif [ -d "$AGY_PLUGIN_DIR" ] || [ -L "$AGY_PLUGIN_DIR" ]; then
      log_info "Gỡ plugin $AGY_PLUGIN_DIR"
    else
      log_info "Không có plugin tại $AGY_PLUGIN_DIR để gỡ"
    fi
    log_info "Khôi phục host config $AGY_HOST_CONFIG (hostPluginBefore=$(previous_host_state))"
  else
    log_info "Giữ nguyên plugin và host config"
  fi

  if should_restore_desktop; then
    if desktop_plan="$(restore_desktop --dry-run --json)"; then
      mode="$(jq -er '.mode' <<<"$desktop_plan")"
      log_info "Desktop $AGY_DESKTOP_FILE (restore: $mode)"
    else
      log_warn "Không thể khôi phục desktop $AGY_DESKTOP_FILE: $(jq -r '.error' <<<"$desktop_plan")"
      exit 1
    fi
  else
    log_info "Giữ nguyên desktop $AGY_DESKTOP_FILE"
  fi
  if [ "$PURGE" -eq 0 ]; then
    log_info "Xóa $AGY_STATE_FILE, $AGY_FURINA_DIR, $AGY_DATA_DIR/studio và $AGY_STAGING_ROOT"
    log_info "Giữ dữ liệu cá nhân tại $AGY_PERSIST_DATA, $AGY_STUDIO_CONFIG và bản sao lưu tại $AGY_BACKUPS_DIR"
  fi
  exit 0
fi

TX_ID="tx-un-$(date -u +%Y%m%d%H%M%S)-$$"
capture_tx_snapshot "$TX_ID" "uninstall"

on_un_err() {
  log_err "uninstall.sh gặp lỗi ở $TX_ID."
  log_hint "./rollback.sh"
}
trap on_un_err ERR

if [ "$OWN_UNIT" = "true" ]; then
  systemctl --user stop "$AGY_UNIT_NAME" >/dev/null 2>&1 || true
  if restore_unit_available; then
    atomic_write_file "$AGY_BASELINE_DIR/$AGY_UNIT_NAME" "$AGY_UNIT_PATH" 0644
    systemctl --user daemon-reload >/dev/null 2>&1 || true
    if [ "$(jq -r '.serviceBefore.enabled // false' "$AGY_BASELINE_DIR/manifest.json")" = "true" ]; then
      systemctl --user enable "$AGY_UNIT_NAME" >/dev/null 2>&1 || true
    else
      systemctl --user disable "$AGY_UNIT_NAME" >/dev/null 2>&1 || true
    fi
    if [ "$(jq -r '.serviceBefore.active // false' "$AGY_BASELINE_DIR/manifest.json")" = "true" ]; then
      systemctl --user start "$AGY_UNIT_NAME" >/dev/null 2>&1 || true
    fi
    log_ok "Đã khôi phục systemd unit $AGY_UNIT_NAME về trạng thái baseline"
  else
    systemctl --user disable "$AGY_UNIT_NAME" >/dev/null 2>&1 || true
    rm -f "$AGY_UNIT_PATH"
    systemctl --user daemon-reload >/dev/null 2>&1 || true
    log_ok "Đã gỡ systemd unit $AGY_UNIT_NAME"
  fi
fi

if [ "$OWN_PLUGIN" = "true" ]; then
  # Preserve user scripts/ops before removing plugin dir (unless --purge)
  if preserve_ops; then
    mkdir -p "$AGY_PERSIST_DATA/preserved-scripts-ops"
    cp -a "$AGY_PLUGIN_DIR/scripts/ops/." "$AGY_PERSIST_DATA/preserved-scripts-ops/"
    log_info "Đã bảo lưu scripts/ops vào $AGY_PERSIST_DATA/preserved-scripts-ops/"
  fi

  if [ -d "$AGY_BASELINE_DIR/plugin" ]; then
    stage="$AGY_PLUGIN_ROOT/.agy-stage-$TX_ID"
    cp -aT "$AGY_BASELINE_DIR/plugin" "$stage"
    python3 "$REPO_ROOT/scripts/extract-studio-zip.py" swap --stage "$stage" --target "$AGY_PLUGIN_DIR"
    log_ok "Đã khôi phục bản Studio có trước khi cài."
  elif [ -d "$AGY_PLUGIN_DIR" ] || [ -L "$AGY_PLUGIN_DIR" ]; then
    rm -rf "$AGY_PLUGIN_DIR"
    log_ok "Đã gỡ thư mục plugin $AGY_PLUGIN_DIR"
  fi

  PREV_HOST_EN="$(previous_host_state)"
  "$REPO_ROOT/scripts/apply-config.sh" --restore-host-plugin "$AGY_HOST_CONFIG" "$PREV_HOST_EN"
fi

if should_restore_desktop; then
  restore_desktop
fi

# Clear pending & active state
if [ "$PURGE" -eq 1 ]; then
  if [ "$OWN_PLUGIN" = "true" ]; then
    rm -rf "$(dirname "$AGY_STUDIO_CONFIG")"
  fi
  rm -rf "$AGY_DATA_DIR"
  log_ok "Đã xóa sạch toàn bộ dữ liệu agy-kaze (--purge)."
else
  if [ -f "$AGY_STATE_FILE" ]; then
    rm -f "$AGY_STATE_FILE"
  fi
  rm -rf "$AGY_FURINA_DIR" "$AGY_DATA_DIR/studio" "$AGY_STAGING_ROOT" 2>/dev/null || true
  log_ok "Đã gỡ cài đặt agy-kaze (vẫn giữ nguyên dữ liệu cá nhân tại $AGY_PERSIST_DATA)."
fi
trap - ERR
