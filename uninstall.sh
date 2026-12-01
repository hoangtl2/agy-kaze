#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$REPO_ROOT/scripts/lib.sh"
source "$REPO_ROOT/scripts/tx-helpers.sh"

PURGE=0
AUTO_YES=0

usage() {
  cat <<'EOF'
Usage: uninstall.sh [--purge] [--yes]
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --purge) PURGE=1; shift ;;
    --yes|-y) AUTO_YES=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Tham số không hợp lệ: $1" ;;
  esac
done

init_paths
acquire_lock
check_fail_closed_gate
if [ ! -f "$AGY_STATE_FILE" ]; then
  if [ "$PURGE" -eq 0 ] || [ ! -f "$AGY_BASELINE_DIR/manifest.json" ]; then
    log_info "Không có bản cài agy-kaze đang quản lý."
    exit 0
  fi
else
  check_host_closed
fi

if [ "$PURGE" -eq 1 ]; then
  printf 'Chế độ --purge sẽ xóa vĩnh viễn các đường dẫn dữ liệu do agy-kaze quản lý:\n'
  printf '  - %s (gồm theme_config.json, user_media, releases, backups)\n' "$AGY_DATA_DIR"
  if [ -f "$AGY_STATE_FILE" ] && jq -e '.ownership.plugin == true' "$AGY_STATE_FILE" >/dev/null; then
    printf '  - %s\n' "$(dirname "$AGY_STUDIO_CONFIG")"
  fi
  if [ "$AUTO_YES" -ne 1 ]; then
    read -r -p "Bạn chắc chắn muốn xóa toàn bộ dữ liệu cá nhân ở trên? [y/N] " ans
    case "${ans:-N}" in
      y|Y|yes|YES) ;;
      *) die "Đã hủy gỡ cài đặt --purge." ;;
    esac
  fi
fi

if [ ! -f "$AGY_STATE_FILE" ]; then
  rm -rf -- "$AGY_DATA_DIR"
  log_ok "Đã xóa dữ liệu còn lại của agy-kaze."
  exit 0
fi

OWN_UNIT="$(jq -r '.ownership.unit == true' "$AGY_STATE_FILE")"
OWN_PLUGIN="$(jq -r '.ownership.plugin == true' "$AGY_STATE_FILE")"
OWN_DESKTOP="$(jq -r '.ownership.desktop == true' "$AGY_STATE_FILE")"
[ -f "$AGY_BASELINE_DIR/manifest.json" ] || die "Thiếu baseline để khôi phục bản cài trước."

TX_ID="tx-un-$(date -u +%Y%m%d%H%M%S)-$$"
capture_tx_snapshot "$TX_ID" "uninstall"

on_un_err() {
  log_err "uninstall.sh gặp lỗi ở $TX_ID. Chạy './rollback.sh' để phục hồi."
}
trap on_un_err ERR

if [ "$OWN_UNIT" = "true" ]; then
  systemctl --user stop "$AGY_UNIT_NAME" >/dev/null 2>&1 || true
  if [ -f "$AGY_BASELINE_DIR/manifest.json" ] && \
     [ "$(jq -r '.serviceBefore.exists // false' "$AGY_BASELINE_DIR/manifest.json")" = "true" ] && \
     [ -f "$AGY_BASELINE_DIR/antigravity-custom-theme.service" ]; then
    atomic_write_file "$AGY_BASELINE_DIR/antigravity-custom-theme.service" "$AGY_UNIT_PATH" 0644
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
  if [ "$PURGE" -eq 0 ] && [ -d "$AGY_PLUGIN_DIR/scripts/ops" ] && [ ! -L "$AGY_PLUGIN_DIR/scripts/ops" ]; then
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

  PREV_HOST_EN="absent"
  if [ -f "$AGY_BASELINE_DIR/manifest.json" ]; then
    PREV_HOST_EN="$(jq -r '.hostPluginBefore // "absent"' "$AGY_BASELINE_DIR/manifest.json")"
  fi
  "$REPO_ROOT/scripts/apply-config.sh" --restore-host-plugin "$AGY_HOST_CONFIG" "$PREV_HOST_EN"
fi

if [ "$OWN_DESKTOP" = "true" ] && [ -f "$AGY_DESKTOP_FILE" ] &&
   ! jq -e '.desktopHadFlag == true' "$AGY_BASELINE_DIR/manifest.json" >/dev/null; then
  EXP_DH=""
  [ -f "$AGY_STATE_FILE" ] && EXP_DH="$(jq -r '.active.appliedDesktopHash // ""' "$AGY_STATE_FILE")"
  "$REPO_ROOT/scripts/pin-linux-desktop.py" --restore \
    --file "$AGY_DESKTOP_FILE" \
    --backup "$AGY_BASELINE_DIR/antigravity.desktop.orig" \
    --expected-hash "$EXP_DH"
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
