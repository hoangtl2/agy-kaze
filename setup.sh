#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$REPO_ROOT/scripts/lib.sh"
source "$REPO_ROOT/scripts/tx-helpers.sh"

USE_LATEST=0
AUTO_YES=0
DRY_RUN=0
SKIP_DESKTOP=0
SAVE_PIN=0

usage() {
  cat <<'EOF'
Usage: setup.sh [--latest] [--yes] [--dry-run] [--skip-desktop] [--save-pin]
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --latest) USE_LATEST=1; shift ;;
    --yes|-y) AUTO_YES=1; shift ;;
    --dry-run) DRY_RUN=1; shift ;;
    --skip-desktop) SKIP_DESKTOP=1; shift ;;
    --save-pin) SAVE_PIN=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *)
      log_err "Tham số không hợp lệ: $1"
      usage >&2
      exit 2
      ;;
  esac
done

if [ "$SAVE_PIN" -eq 1 ] && [ "$USE_LATEST" -ne 1 ]; then
  log_err "--save-pin chỉ dùng cùng --latest."
  usage >&2
  exit 2
fi

if [ "$DRY_RUN" -eq 1 ]; then
  init_preview_paths
else
  init_paths
fi
resolve_upstream_pins "$USE_LATEST" "$AUTO_YES"

resolve_build_ids

if [ "$DRY_RUN" -eq 1 ]; then
  log_info "[dry-run] Không thay đổi file, lockfile hay systemd."
  printf '  Data root   : %s\n' "$AGY_DATA_DIR"
  printf '  Config root : %s\n' "$AGY_XDG_CONFIG"
  printf '  Furina pin  : %s\n' "$RESOLVED_FURINA_COMMIT"
  printf '  Studio pin  : %s (%s, sha256=%s)\n' "$RESOLVED_EOS_VERSION" "$RESOLVED_EOS_COMMIT" "$RESOLVED_EOS_SHA256"
  printf '  Skip desktop: %s\n' "$SKIP_DESKTOP"
  printf '  Release ID  : %s\n' "$RELEASE_ID"
  desktop_status=missing
  if [ -f "$AGY_DESKTOP_FILE" ]; then desktop_status=present; fi
  printf '  Desktop launcher: %s (%s)\n' "$desktop_status" "$AGY_DESKTOP_FILE"
  if [ -f "$AGY_STATE_FILE" ]; then
    if ! jq -es 'length == 1 and (.[0] | type) == "object"' "$AGY_STATE_FILE" >/dev/null 2>&1; then
      log_err "state.json không hợp lệ ($AGY_STATE_FILE)."
      log_hint "./rollback.sh"
      exit 1
    fi
    pending_tx="$(jq -r '.pending.txId // empty' "$AGY_STATE_FILE")"
    active_release="$(jq -r '.active.releaseId // "unknown"' "$AGY_STATE_FILE")"
    printf '  Active release: %s\n' "$active_release"
    if [ -n "$pending_tx" ]; then
      printf '  Pending tx: %s\n' "$pending_tx"
      log_hint "./rollback.sh"
    else
      log_hint "./update.sh"
    fi
  fi
  exit 0
fi

acquire_lock
check_fail_closed_gate
check_prereqs
check_preexisting_ownership "$AUTO_YES"

TX_ID="tx-$(date -u +%Y%m%d%H%M%S)-$$"
TX_STAGE="$AGY_STAGING_ROOT/$TX_ID"
mkdir -p "$TX_STAGE" "$AGY_DATA_DIR" "$AGY_BACKUPS_DIR" "$AGY_TX_BACKUPS_DIR"

# Phase 1: Stage & verify artifacts offline/in staging while old system is untouched
prepare_furina_release "$TX_STAGE" "$RESOLVED_FURINA_COMMIT"
prepare_studio_release "$TX_STAGE" "$RESOLVED_EOS_VERSION" "$RESOLVED_EOS_SHA256" "$STUDIO_RELEASE_ID"

STUDIO_RELEASE_DIR="$AGY_STUDIO_RELEASES/$STUDIO_RELEASE_ID"
FURINA_RELEASE_DIR="$AGY_FURINA_RELEASES/$FURINA_BUILD_ID"
DEPLOYED_HASH="$(python3 "$REPO_ROOT/scripts/extract-studio-zip.py" hash --dir "$STUDIO_RELEASE_DIR")"

# Check host closed before snapshot & disk mutations
check_host_closed

capture_baseline_once
capture_tx_snapshot "$TX_ID" "setup"

on_setup_err() {
  log_err "setup.sh gặp lỗi ở giao dịch $TX_ID."
  log_hint "./rollback.sh"
}
trap on_setup_err ERR

init_theme_config

if systemctl --user is-active "$AGY_UNIT_NAME" >/dev/null 2>&1; then
  systemctl --user stop "$AGY_UNIT_NAME" >/dev/null 2>&1 || true
fi

# Stage plugin directory on target filesystem + merge existing scripts/ops
STAGE_PLUGIN_DIR="$AGY_PLUGIN_ROOT/.agy-stage-$TX_ID"
OPS_SRC=""
if [ -d "$AGY_TX_BACKUPS_DIR/$TX_ID/scripts_ops" ]; then
  OPS_SRC="$AGY_TX_BACKUPS_DIR/$TX_ID/scripts_ops"
fi
python3 "$REPO_ROOT/scripts/extract-studio-zip.py" stage \
  --release "$STUDIO_RELEASE_DIR" \
  --stage "$STAGE_PLUGIN_DIR" \
  --ops-from "$OPS_SRC" >/dev/null

# Anti-TOCTOU host closed re-check right before first live disk swap into ~/.gemini
check_host_closed

python3 "$REPO_ROOT/scripts/extract-studio-zip.py" swap \
  --stage "$STAGE_PLUGIN_DIR" \
  --target "$AGY_PLUGIN_DIR"

# Apply Studio preset config
"$REPO_ROOT/scripts/apply-config.sh" --init "$AGY_STUDIO_CONFIG"

# Verify host config wasn't modified externally since snapshot before enabling plugin
if [ -f "$AGY_TX_BACKUPS_DIR/$TX_ID/host_config.json" ] && [ -f "$AGY_HOST_CONFIG" ]; then
  snap_hh="$(jq -r '.hostConfigSha256' "$AGY_TX_BACKUPS_DIR/$TX_ID/manifest.json")"
  cur_hh="$(sha256_file "$AGY_HOST_CONFIG")"
  if [ "$snap_hh" != "$cur_hh" ]; then
    log_hint "./rollback.sh"
    die "Phát hiện $AGY_HOST_CONFIG vừa bị tiến trình khác sửa đổi."
  fi
fi
"$REPO_ROOT/scripts/apply-config.sh" --set-host-plugin "$AGY_HOST_CONFIG" true

# Activate Furina current symlink & systemd unit
atomic_symlink_replace "$FURINA_RELEASE_DIR" "$AGY_FURINA_CURRENT"
UNIT_TMP="$(mktemp)"
render_systemd_unit "$AGY_FURINA_CURRENT" "$AGY_THEME_CONFIG" "$UNIT_TMP"
atomic_write_file "$UNIT_TMP" "$AGY_UNIT_PATH" 0644
UNIT_HASH="$(sha256_file "$UNIT_TMP")"
rm -f "$UNIT_TMP"
activate_systemd_unit

# Desktop launcher CDP flag
DESKTOP_HASH=""
if [ "$SKIP_DESKTOP" -eq 0 ]; then
  if [ -f "$AGY_DESKTOP_FILE" ]; then
    "$REPO_ROOT/scripts/pin-linux-desktop.py" --apply \
      --file "$AGY_DESKTOP_FILE" \
      --backup "$AGY_BASELINE_DIR/antigravity.desktop.orig" >/dev/null
    DESKTOP_HASH="$(sha256_file "$AGY_DESKTOP_FILE")"
  else
    log_warn "Không tìm thấy $AGY_DESKTOP_FILE; bỏ qua gắn cờ desktop."
  fi
fi

# Verify 3 installed layers before committing state
"$REPO_ROOT/scripts/apply-config.sh" --check "$AGY_STUDIO_CONFIG"
ACTUAL_HASH="$(python3 "$REPO_ROOT/scripts/extract-studio-zip.py" hash --dir "$AGY_PLUGIN_DIR")"
if [ "$ACTUAL_HASH" != "$DEPLOYED_HASH" ]; then
  log_hint "./rollback.sh"
  die "deployedHash không khớp sau swap."
fi

PREV_ACTIVE="$(jq -c '.active // null' "$AGY_STATE_FILE")"
APPLIED_CFG="$(jq -c '.' "$AGY_STUDIO_CONFIG")"
FINAL_STATE="$(jq -n \
  --arg d "$AGY_XDG_DATA" \
  --arg c "$AGY_XDG_CONFIG" \
  --argjson sd "$([ "$SKIP_DESKTOP" -eq 1 ] && echo true || echo false)" \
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
  --argjson prev "$PREV_ACTIVE" \
  '{
    schemaVersion: 2,
    xdgRoots: {data: $d, config: $c},
    skipDesktop: $sd,
    ownership: {unit: true, desktop: ($sd | not), plugin: true},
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

log_ok "Cài đặt agy-kaze hoàn tất ($RELEASE_ID)!"
"$REPO_ROOT/status.sh" || true
printf '\nBước tiếp theo: Mở Antigravity từ menu ứng dụng để tận hưởng giao diện mới.\n'
