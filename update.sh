#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$REPO_ROOT/scripts/lib.sh"
source "$REPO_ROOT/scripts/tx-helpers.sh"

USE_LATEST=0
AUTO_YES=0
DRY_RUN=0
RESET_CONFIG=0
SAVE_PIN=0

usage() {
  cat <<'EOF'
Usage: update.sh [--latest] [--yes] [--dry-run] [--reset-config] [--save-pin]
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --latest) USE_LATEST=1; shift ;;
    --yes|-y) AUTO_YES=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --reset-config) RESET_CONFIG=1; shift ;;
    --save-pin) SAVE_PIN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Tham số không hợp lệ: $1" ;;
  esac
done

init_paths
[ -f "$AGY_STATE_FILE" ] || die "Chưa thấy bản cài đặt nào ($AGY_STATE_FILE). Hãy chạy './setup.sh' trước."

resolve_upstream_pins "$USE_LATEST" "$AUTO_YES"
resolve_build_ids

if [ "$DRY_RUN" -eq 1 ]; then
  cur_id="$(jq -r '.active.releaseId // "none"' "$AGY_STATE_FILE")"
  skip_d="$(jq -r '.skipDesktop // false' "$AGY_STATE_FILE")"
  log_info "[dry-run] Kiểm tra update (không thay đổi file hay dịch vụ)."
  printf '  Current release : %s\n' "$cur_id"
  printf '  Target release  : %s\n' "$RELEASE_ID"
  printf '  Skip desktop    : %s\n' "$skip_d"
  printf '  Reset config    : %s\n' "$RESET_CONFIG"
  exit 0
fi

acquire_lock
check_fail_closed_gate
check_prereqs

CUR_RELEASE_ID="$(jq -r '.active.releaseId // ""' "$AGY_STATE_FILE")"
SKIP_DESKTOP="$(jq -r '.skipDesktop // false' "$AGY_STATE_FILE")"

if [ "$CUR_RELEASE_ID" = "$RELEASE_ID" ] && [ "$RESET_CONFIG" -eq 0 ]; then
  if "$REPO_ROOT/scripts/apply-config.sh" --check "$AGY_STUDIO_CONFIG" >/dev/null 2>&1; then
    log_ok "Đang ở đúng phiên bản ($RELEASE_ID) và các guardrail đều đạt. Không cần xoay previous."
    exit 0
  fi
fi

TX_ID="tx-$(date -u +%Y%m%d%H%M%S)-$$"
TX_STAGE="$AGY_STAGING_ROOT/$TX_ID"
mkdir -p "$TX_STAGE"

# Stage & build while old daemon continues running normally
prepare_furina_release "$TX_STAGE" "$RESOLVED_FURINA_COMMIT"
prepare_studio_release "$TX_STAGE" "$RESOLVED_EOS_VERSION" "$RESOLVED_EOS_SHA256" "$STUDIO_RELEASE_ID"

STUDIO_RELEASE_DIR="$AGY_STUDIO_RELEASES/$STUDIO_RELEASE_ID"
FURINA_RELEASE_DIR="$AGY_FURINA_RELEASES/$FURINA_BUILD_ID"
DEPLOYED_HASH="$(python3 "$REPO_ROOT/scripts/extract-studio-zip.py" hash --dir "$STUDIO_RELEASE_DIR")"

check_host_closed
capture_tx_snapshot "$TX_ID" "update"

on_update_err() {
  log_err "update.sh gặp lỗi ở giao dịch $TX_ID. Chạy './rollback.sh' để phục hồi về trạng thái trước update."
}
trap on_update_err ERR

init_theme_config

if systemctl --user is-active "$AGY_UNIT_NAME" >/dev/null 2>&1; then
  systemctl --user stop "$AGY_UNIT_NAME" >/dev/null 2>&1 || true
fi

STAGE_PLUGIN_DIR="$AGY_PLUGIN_ROOT/.agy-stage-$TX_ID"
OPS_SRC=""
if [ -d "$AGY_TX_BACKUPS_DIR/$TX_ID/scripts_ops" ]; then
  OPS_SRC="$AGY_TX_BACKUPS_DIR/$TX_ID/scripts_ops"
fi
python3 "$REPO_ROOT/scripts/extract-studio-zip.py" stage \
  --release "$STUDIO_RELEASE_DIR" \
  --stage "$STAGE_PLUGIN_DIR" \
  --ops-from "$OPS_SRC" >/dev/null

# Anti-TOCTOU check right before mutating ~/.gemini
check_host_closed

python3 "$REPO_ROOT/scripts/extract-studio-zip.py" swap \
  --stage "$STAGE_PLUGIN_DIR" \
  --target "$AGY_PLUGIN_DIR"

if [ "$RESET_CONFIG" -eq 1 ]; then
  "$REPO_ROOT/scripts/apply-config.sh" --reset-config "$AGY_STUDIO_CONFIG"
else
  "$REPO_ROOT/scripts/apply-config.sh" --enforce-guardrails "$AGY_STUDIO_CONFIG"
fi

if [ -f "$AGY_TX_BACKUPS_DIR/$TX_ID/host_config.json" ] && [ -f "$AGY_HOST_CONFIG" ]; then
  snap_hh="$(jq -r '.hostConfigSha256' "$AGY_TX_BACKUPS_DIR/$TX_ID/manifest.json")"
  cur_hh="$(sha256_file "$AGY_HOST_CONFIG")"
  [ "$snap_hh" = "$cur_hh" ] || die "Phát hiện $AGY_HOST_CONFIG bị sửa ngoài luồng."
fi
"$REPO_ROOT/scripts/apply-config.sh" --set-host-plugin "$AGY_HOST_CONFIG" true

atomic_symlink_replace "$FURINA_RELEASE_DIR" "$AGY_FURINA_CURRENT"
UNIT_TMP="$(mktemp)"
render_systemd_unit "$AGY_FURINA_CURRENT" "$AGY_THEME_CONFIG" "$UNIT_TMP"
atomic_write_file "$UNIT_TMP" "$AGY_UNIT_PATH" 0644
UNIT_HASH="$(sha256_file "$UNIT_TMP")"
rm -f "$UNIT_TMP"
activate_systemd_unit

DESKTOP_HASH="$(jq -r '.active.appliedDesktopHash // ""' "$AGY_STATE_FILE")"
if [ "$SKIP_DESKTOP" != "true" ] && [ -f "$AGY_DESKTOP_FILE" ]; then
  "$REPO_ROOT/scripts/pin-linux-desktop.py" --apply \
    --file "$AGY_DESKTOP_FILE" \
    --backup "$AGY_BASELINE_DIR/antigravity.desktop.orig" >/dev/null
  DESKTOP_HASH="$(sha256_file "$AGY_DESKTOP_FILE")"
fi

"$REPO_ROOT/scripts/apply-config.sh" --check "$AGY_STUDIO_CONFIG"
ACTUAL_HASH="$(python3 "$REPO_ROOT/scripts/extract-studio-zip.py" hash --dir "$AGY_PLUGIN_DIR")"
[ "$ACTUAL_HASH" = "$DEPLOYED_HASH" ] || die "deployedHash không khớp sau update."

OLD_ACTIVE="$(jq -c '.active // null' "$AGY_STATE_FILE")"
if [ "$CUR_RELEASE_ID" = "$RELEASE_ID" ]; then
  OLD_ACTIVE="$(jq -c '.previous // null' "$AGY_STATE_FILE")"
fi

APPLIED_CFG="$(jq -c '.' "$AGY_STUDIO_CONFIG")"
OWNERSHIP_JSON="$(jq -c '.ownership // {"unit":true,"desktop":true,"plugin":true}' "$AGY_STATE_FILE")"

FINAL_STATE="$(jq -n \
  --arg d "$AGY_XDG_DATA" \
  --arg c "$AGY_XDG_CONFIG" \
  --argjson sd "$SKIP_DESKTOP" \
  --argjson own "$OWNERSHIP_JSON" \
  --arg rid "$RELEASE_ID" \
  --arg fb "$FURINA_BUILD_ID" \
  --arg fc "$RESOLVED_FURINA_COMMIT" \
  --arg sv "$RESOLVED_EOS_VERSION" \
  --arg sc "$RESOLVED_EOS_COMMIT" \
  --arg srd "studio/releases/$STUDIO_RELEASE_ID" \
  --arg dh "$DEPLOYED_HASH" \
  --argjson ac "$APPLIED_CFG" \
  --arg uh "$UNIT_HASH" \
  --arg dsk "$DESKTOP_HASH" \
  --argjson prev "$OLD_ACTIVE" \
  '{
    schemaVersion: 2,
    xdgRoots: {data: $d, config: $c},
    skipDesktop: $sd,
    ownership: $own,
    active: {
      releaseId: $rid,
      furinaCommit: $fc,
      furinaBuildId: $fb,
      studioVersion: $sv,
      studioCommit: $sc,
      studioReleaseDir: $srd,
      deployedHash: $dh,
      appliedConfig: $ac,
      appliedUnitHash: $uh,
      appliedDesktopHash: $dsk
    },
    previous: $prev,
    pending: null
  }')"
write_state_json "$FINAL_STATE"
trap - ERR

run_gc_cleanup
if [ "$SAVE_PIN" -eq 1 ]; then
  save_pin_to_repo
fi

log_ok "Cập nhật thành công: $CUR_RELEASE_ID -> $RELEASE_ID"
"$REPO_ROOT/status.sh" || true
