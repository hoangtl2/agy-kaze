#!/usr/bin/env bash
# Shared transaction, staging, snapshot, state, and GC helpers for setup/update/rollback/uninstall.

write_state_json() {
  local json_str="$1"
  local tmp
  tmp="$(mktemp)"
  printf '%s\n' "$json_str" > "$tmp"
  atomic_write_file "$tmp" "$AGY_STATE_FILE" 0644
  rm -f "$tmp"
}

get_service_snapshot() {
  local exists=false enabled=false active=false
  if [ -f "$AGY_UNIT_PATH" ]; then
    exists=true
  fi
  if systemctl --user is-enabled "$AGY_UNIT_NAME" >/dev/null 2>&1; then
    enabled=true
  fi
  if systemctl --user is-active "$AGY_UNIT_NAME" >/dev/null 2>&1; then
    active=true
  fi
  printf '{"exists":%s,"enabled":%s,"active":%s}' "$exists" "$enabled" "$active"
}

get_host_plugin_state() {
  if [ ! -f "$AGY_HOST_CONFIG" ]; then
    printf 'absent'
    return 0
  fi
  jq -sr '
    if length != 1 or (.[0] | type) != "object" then error("invalid config") else .[0] end |
    if (.plugins | type) == "object" and (.plugins["agy-claude-studio"] | type) == "object" and (.plugins["agy-claude-studio"] | has("enabled"))
    then (.plugins["agy-claude-studio"].enabled | tostring)
    elif (.plugins | type) == "object" and (.plugins["agy-claude-studio"] | type) == "object" then "unset"
    else "absent" end
  ' "$AGY_HOST_CONFIG" 2>/dev/null || {
    log_hint "Kiểm tra cấu hình bằng: jq . \"$AGY_HOST_CONFIG\""
    die "Không thể đọc cấu hình máy chủ. Tệp phải chứa một đối tượng JSON hợp lệ: $AGY_HOST_CONFIG"
  }
}

capture_baseline_once() {
  if [ -f "$AGY_STATE_FILE" ] && [ -f "$AGY_BASELINE_DIR/manifest.json" ]; then
    return 0
  fi
  if [ -d "$AGY_BASELINE_DIR" ]; then
    mv -T "$AGY_BASELINE_DIR" "$AGY_TX_BACKUPS_DIR/baseline-$TX_ID"
  fi
  mkdir -p "$AGY_BASELINE_DIR"

  local svc_json host_plugin_prev desktop_existed=false desktop_had_flag=false
  svc_json="$(get_service_snapshot)"
  host_plugin_prev="$(get_host_plugin_state)"

  if [ -f "$AGY_UNIT_PATH" ]; then
    cp -a "$AGY_UNIT_PATH" "$AGY_BASELINE_DIR/antigravity-custom-theme.service"
  fi
  if [ -d "$AGY_PLUGIN_DIR" ] && [ ! -L "$AGY_PLUGIN_DIR" ]; then
    cp -a "$AGY_PLUGIN_DIR" "$AGY_BASELINE_DIR/plugin"
  fi
  if [ -f "$AGY_DESKTOP_FILE" ] && [ ! -L "$AGY_DESKTOP_FILE" ]; then
    desktop_existed=true
    cp -a "$AGY_DESKTOP_FILE" "$AGY_BASELINE_DIR/antigravity.desktop.orig"
    if python3 "$REPO_ROOT/scripts/pin-linux-desktop.py" --status --file "$AGY_DESKTOP_FILE" >/dev/null 2>&1; then
      desktop_had_flag=true
    fi
  fi

  local tmp
  tmp="$(mktemp)"
  jq -n \
    --argjson svc "$svc_json" \
    --arg hostPrev "$host_plugin_prev" \
    --argjson dExists "$desktop_existed" \
    --argjson dHadFlag "$desktop_had_flag" \
    '{
      schemaVersion: 2,
      capturedAt: (now | strftime("%Y-%m-%dT%H:%M:%SZ")),
      serviceBefore: $svc,
      hostPluginBefore: $hostPrev,
      desktopExisted: $dExists,
      desktopHadFlag: $dHadFlag
    }' > "$tmp"
  atomic_write_file "$tmp" "$AGY_BASELINE_DIR/manifest.json" 0644
  rm -f "$tmp"
}

check_preexisting_ownership() {
  local auto_yes="$1"
  local warnings=()

  if [ ! -f "$AGY_STATE_FILE" ]; then
    if [ -f "$AGY_UNIT_PATH" ]; then
      warnings+=("Đã tồn tại systemd unit $AGY_UNIT_PATH ngoài quản lý của agy-kaze.")
    fi
    if [ -d "$AGY_PLUGIN_DIR" ]; then
      warnings+=("Đã tồn tại thư mục plugin $AGY_PLUGIN_DIR ngoài quản lý của agy-kaze.")
    fi
  fi

  if [ "${#warnings[@]}" -gt 0 ]; then
    local w
    for w in "${warnings[@]}"; do
      log_warn "$w"
    done
    if [ "$auto_yes" -ne 1 ]; then
      read -r -p "Bạn có muốn agy-kaze tiếp quản và sao lưu tài nguyên trên không? [y/N] " ans
      case "${ans:-N}" in
        y|Y|yes|YES) ;;
        *) die "Đã hủy theo lựa chọn người dùng." ;;
      esac
    fi
  fi
}

resolve_upstream_pins() {
  local use_latest="$1"
  local auto_yes="$2"

  # shellcheck disable=SC1091
  source "$REPO_ROOT/config/upstream.env"

  RESOLVED_FURINA_REPO="$FURINA_REPO"
  RESOLVED_FURINA_COMMIT="$FURINA_COMMIT"
  RESOLVED_EOS_REPO="$EOSGLYPH_REPO"
  RESOLVED_EOS_VERSION="$EOSGLYPH_VERSION"
  RESOLVED_EOS_COMMIT="$EOSGLYPH_COMMIT"
  RESOLVED_EOS_SHA256="$EOSGLYPH_ZIP_SHA256"

  if [ "$use_latest" -ne 1 ]; then
    return 0
  fi

  log_info "Đang tra cứu phiên bản mới nhất từ upstream..."
  local f_json e_rel_json f_new_commit e_new_ver e_new_commit e_sums e_new_sha
  f_json="$(curl_secure "https://api.github.com/repos/furinamikuvn/antigravity-custom-theme-mod/commits/main")"
  f_new_commit="$(printf '%s' "$f_json" | jq -r '.sha // empty')"
  [[ "$f_new_commit" =~ ^[0-9a-f]{40}$ ]] || die "Không lấy được commit SHA hợp lệ cho furinamikuvn."

  e_rel_json="$(curl_secure "https://api.github.com/repos/$EOSGLYPH_REPO/releases/latest")"
  e_new_ver="$(printf '%s' "$e_rel_json" | jq -r '.tag_name // empty')"
  [ -n "$e_new_ver" ] || die "Không lấy được tag release mới nhất cho $EOSGLYPH_REPO."

  e_new_commit="$(curl_secure "https://api.github.com/repos/$EOSGLYPH_REPO/commits/$e_new_ver" | jq -r '.sha // empty')"
  [[ "$e_new_commit" =~ ^[0-9a-f]{40}$ ]] || die "Không lấy được commit SHA cho $EOSGLYPH_REPO@$e_new_ver."

  e_sums="$(curl_secure "https://github.com/$EOSGLYPH_REPO/releases/download/$e_new_ver/SHA256SUMS.txt")"
  e_new_sha="$(printf '%s\n' "$e_sums" | awk -v f="Claude-Studio-${e_new_ver}-plugin.zip" '$2 == f {print $1}')"
  [[ "$e_new_sha" =~ ^[0-9a-f]{64}$ ]] || die "Không tìm thấy SHA-256 trong SHA256SUMS.txt cho $e_new_ver."

  printf '\n--- Bộ pin ứng viên (--latest) ---\n'
  printf '  Furina : %s -> %s\n' "$FURINA_COMMIT" "$f_new_commit"
  printf '  Studio : %s (%s) -> %s (%s)\n' "$EOSGLYPH_VERSION" "${EOSGLYPH_ZIP_SHA256:0:12}" "$e_new_ver" "${e_new_sha:0:12}"
  printf '  SHA256 : %s\n\n' "$e_new_sha"

  if [ "$auto_yes" -ne 1 ]; then
    read -r -p "Xác nhận kích hoạt bộ pin ứng viên này? [y/N] " ans
    case "${ans:-N}" in
      y|Y|yes|YES) ;;
      *) die "Đã hủy cập nhật --latest theo lựa chọn người dùng." ;;
    esac
  fi

  RESOLVED_FURINA_COMMIT="$f_new_commit"
  RESOLVED_EOS_VERSION="$e_new_ver"
  RESOLVED_EOS_COMMIT="$e_new_commit"
  RESOLVED_EOS_SHA256="$e_new_sha"
}

save_pin_to_repo() {
  local env_file="$REPO_ROOT/config/upstream.env"
  if command -v git >/dev/null 2>&1 && git -C "$REPO_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    local dirty
    dirty="$(git -C "$REPO_ROOT" status --porcelain -- config/upstream.env 2>/dev/null || true)"
    if [ -n "$dirty" ]; then
      log_warn "config/upstream.env đang có thay đổi chưa commit; bỏ qua --save-pin để tránh ghi đè."
      return 0
    fi
  fi

  local tmp
  tmp="$(mktemp)"
  cat > "$tmp" <<EOF
# Pinned upstream revisions & verified SHA-256 digests for agy-kaze
FURINA_REPO="$RESOLVED_FURINA_REPO"
FURINA_COMMIT="$RESOLVED_FURINA_COMMIT"

EOSGLYPH_REPO="$RESOLVED_EOS_REPO"
EOSGLYPH_VERSION="$RESOLVED_EOS_VERSION"
EOSGLYPH_COMMIT="$RESOLVED_EOS_COMMIT"
EOSGLYPH_ZIP_SHA256="$RESOLVED_EOS_SHA256"
EOF
  atomic_write_file "$tmp" "$env_file" 0644
  rm -f "$tmp"
  log_ok "Đã lưu bộ pin mới vào $env_file"
}

# Hash relative filenames as well as contents so a renamed asset changes the build.
resolve_build_ids() {
  local digest
  digest="$(cd "$REPO_ROOT" && {
    sha256sum config/custom-themes.json scripts/patch-furina-no-video.py scripts/furina-http.rs scripts/itachi-crow-rig.js scripts/liz-stage-rig.js scripts/composer-cues.js scripts/atmosphere.js &&
    find assets -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum
  } | sha256sum)"
  digest="${digest%% *}"
  FURINA_BUILD_ID="${RESOLVED_FURINA_COMMIT}_${digest}"
  STUDIO_RELEASE_ID="${RESOLVED_FURINA_COMMIT:0:12}_${RESOLVED_EOS_VERSION}_${RESOLVED_EOS_COMMIT:0:12}"
  RELEASE_ID="${STUDIO_RELEASE_ID}_${digest}"
}

init_theme_config() {
  if [ ! -f "$AGY_THEME_CONFIG" ]; then
    local default_cfg
    default_cfg="$(mktemp)"
    cat > "$default_cfg" <<'EOF'
{
  "themeName": "1-Liz",
  "bubbleName": "1-Liz",
  "inputStyle": "sync",
  "dimming": 38,
  "glassBlur": 5,
  "wpMode": "image",
  "sketchReveal": false,
  "bootIntro": false
}
EOF
    atomic_write_file "$default_cfg" "$AGY_THEME_CONFIG" 0644
    rm -f "$default_cfg"
  fi
}

prepare_furina_release() {
  local tx_dir="$1"
  local commit="$2"
  local release_dir="$AGY_FURINA_RELEASES/$FURINA_BUILD_ID"

  mkdir -p "$AGY_PERSIST_DATA" "$AGY_USER_MEDIA" "$AGY_FURINA_RELEASES"

  if [ -x "$release_dir/target/release/agy-theme-daemon" ] && \
     [ -x "$release_dir/target/release/agy-theme" ] && \
     [ -f "$release_dir/dist/theme_payload.js" ]; then
    log_info "Tái sử dụng artifact Furina đã build sẵn ($commit)"
    ensure_furina_media_link "$release_dir"
    return 0
  fi

  local stage_src="$tx_dir/furina-build"
  rm -rf "$stage_src"
  log_info "Đang clone & build Furina ($commit) trong staging..."
  git -c core.hooksPath=/dev/null clone --quiet --no-checkout "$RESOLVED_FURINA_REPO" "$stage_src"
  git -c core.hooksPath=/dev/null -C "$stage_src" fetch --quiet --depth 1 origin "$commit" || true
  git -c core.hooksPath=/dev/null -C "$stage_src" checkout --quiet --detach "$commit"

  local actual_head
  actual_head="$(git -C "$stage_src" rev-parse 'HEAD^{commit}')"
  if [ "$actual_head" != "$commit" ]; then
    die "Commit Furina không khớp: yêu cầu $commit, thực tế $actual_head"
  fi

  python3 "$REPO_ROOT/scripts/patch-furina-no-video.py" \
    --dir "$stage_src" \
    --custom-themes "$REPO_ROOT/config/custom-themes.json" \
    --custom-assets "$REPO_ROOT/assets"
  (cd "$stage_src" && cargo build --release --locked)
  (cd "$stage_src" && ./target/release/agy-theme --root "$stage_src" build)

  [ -x "$stage_src/target/release/agy-theme-daemon" ] || die "Thiếu binary agy-theme-daemon sau build."
  [ -x "$stage_src/target/release/agy-theme" ] || die "Thiếu binary agy-theme sau build."
  [ -f "$stage_src/dist/theme_payload.js" ] || die "Thiếu dist/theme_payload.js sau build."

  ensure_furina_media_link "$stage_src"

  python3 - "$stage_src" "$release_dir" <<'PY'
import os, sys
src, dst = sys.argv[1], sys.argv[2]
os.makedirs(os.path.dirname(dst), mode=0o755, exist_ok=True)
os.rename(src, dst)
dfd = os.open(os.path.dirname(dst), os.O_RDONLY)
try:
    os.fsync(dfd)
finally:
    os.close(dfd)
PY
  log_ok "Đã chốt release Furina bất biến: $release_dir"
}

ensure_furina_media_link() {
  local rel_dir="$1"
  local media_path="$rel_dir/themes/user_media"
  mkdir -p "$rel_dir/themes" "$AGY_USER_MEDIA"

  if [ -L "$media_path" ]; then
    local cur_t
    cur_t="$(realpath -m "$media_path")"
    if [ "$cur_t" != "$AGY_USER_MEDIA" ]; then
      atomic_symlink_replace "$AGY_USER_MEDIA" "$media_path"
    fi
    return 0
  fi

  if [ -d "$media_path" ]; then
    if [ -z "$(ls -A "$media_path")" ]; then
      rmdir "$media_path"
    else
      # Copy non-conflicting upstream media into persistent dir, warn on mismatch
      python3 - "$media_path" "$AGY_USER_MEDIA" <<'PY'
import hashlib, os, shutil, sys
src_d, dst_d = sys.argv[1], sys.argv[2]
def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        while c := f.read(65536): h.update(c)
    return h.hexdigest()
for name in os.listdir(src_d):
    s = os.path.join(src_d, name)
    d = os.path.join(dst_d, name)
    if not os.path.exists(d):
        if os.path.isdir(s): shutil.copytree(s, d)
        else: shutil.copy2(s, d)
    elif os.path.isfile(s) and os.path.isfile(d) and sha(s) != sha(d):
        sys.stderr.write(f"[agy-kaze WARN] Giữ bản user_media hiện có khi trùng tên: {name}\n")
PY
      rm -rf "$media_path"
    fi
  fi
  atomic_symlink_replace "$AGY_USER_MEDIA" "$media_path"
}

prepare_studio_release() {
  local tx_dir="$1"
  local version="$2"
  local zip_sha="$3"
  local release_id="$4"
  local release_dir="$AGY_STUDIO_RELEASES/$release_id"

  mkdir -p "$AGY_STUDIO_RELEASES"
  if [ -f "$release_dir/plugin.json" ]; then
    log_info "Tái sử dụng artifact Studio đã kiểm chứng ($release_id)"
    return 0
  fi

  local zip_path="$tx_dir/studio-${version}.zip"
  local dl_url="https://github.com/${RESOLVED_EOS_REPO}/releases/download/${version}/Claude-Studio-${version}-plugin.zip"
  log_info "Đang tải Claude Studio $version ($dl_url)..."
  curl_secure -o "$zip_path" "$dl_url"

  python3 "$REPO_ROOT/scripts/extract-studio-zip.py" extract \
    --zip "$zip_path" \
    --sha256 "$zip_sha" \
    --version "$version" \
    --dest "$release_dir" >/dev/null
  log_ok "Đã xác thực SHA-256 & giải nén Studio vào $release_dir"
}

capture_tx_snapshot() {
  local tx_id="$1"
  local op="$2"
  local tx_dir="$AGY_TX_BACKUPS_DIR/$tx_id"
  mkdir -p "$tx_dir"

  local svc_json host_hash=""
  svc_json="$(get_service_snapshot)"
  if [ -f "$AGY_HOST_CONFIG" ]; then
    host_hash="$(sha256_file "$AGY_HOST_CONFIG")"
    cp -a "$AGY_HOST_CONFIG" "$tx_dir/host_config.json"
  fi
  if [ -f "$AGY_THEME_CONFIG" ]; then
    cp -a "$AGY_THEME_CONFIG" "$tx_dir/theme_config.json"
  fi
  if [ -f "$AGY_STUDIO_CONFIG" ]; then
    cp -a "$AGY_STUDIO_CONFIG" "$tx_dir/studio_config.json"
  fi
  if [ -f "$AGY_UNIT_PATH" ]; then
    cp -a "$AGY_UNIT_PATH" "$tx_dir/antigravity-custom-theme.service"
  fi
  if [ -f "$AGY_DESKTOP_FILE" ]; then
    cp -a "$AGY_DESKTOP_FILE" "$tx_dir/antigravity.desktop"
  fi
  if [ -d "$AGY_PLUGIN_DIR" ] && [ ! -L "$AGY_PLUGIN_DIR" ]; then
    cp -a "$AGY_PLUGIN_DIR" "$tx_dir/plugin"
    if [ -d "$AGY_PLUGIN_DIR/scripts/ops" ] && [ ! -L "$AGY_PLUGIN_DIR/scripts/ops" ]; then
      cp -a "$AGY_PLUGIN_DIR/scripts/ops" "$tx_dir/scripts_ops"
    fi
  fi

  local active_json="null" prev_json="null" skip_desk=false ownership_json='{"unit":true,"desktop":true,"plugin":true}'
  if [ -f "$AGY_STATE_FILE" ]; then
    active_json="$(jq -c '.active // null' "$AGY_STATE_FILE")"
    prev_json="$(jq -c '.previous // null' "$AGY_STATE_FILE")"
    skip_desk="$(jq -r '.skipDesktop // false' "$AGY_STATE_FILE")"
    ownership_json="$(jq -c '.ownership // {"unit":true,"desktop":true,"plugin":true}' "$AGY_STATE_FILE")"
  fi

  local absent_configs
  absent_configs="$(for name in theme_config studio_config host_config; do
    if [ ! -f "$tx_dir/$name.json" ]; then echo "$name"; fi
  done | jq -Rn '[inputs]')"

  local tmp_m
  tmp_m="$(mktemp)"
  jq -n \
    --arg tx "$tx_id" \
    --arg op "$op" \
    --argjson absent "$absent_configs" \
    --arg hh "$host_hash" \
    --argjson svc "$svc_json" \
    '{schemaVersion: 2, txId: $tx, op: $op, hostConfigSha256: $hh, absentConfigs: $absent, serviceBefore: $svc}' > "$tmp_m"
  atomic_write_file "$tmp_m" "$tx_dir/manifest.json" 0644
  rm -f "$tmp_m"

  local state_str
  state_str="$(jq -n \
    --arg d "$AGY_XDG_DATA" \
    --arg c "$AGY_XDG_CONFIG" \
    --argjson sd "$skip_desk" \
    --argjson own "$ownership_json" \
    --argjson act "$active_json" \
    --argjson prev "$prev_json" \
    --arg tx "$tx_id" \
    --arg op "$op" \
    --arg txd "backups/tx/$tx_id" \
    --argjson svc "$svc_json" \
    '{
      schemaVersion: 2,
      xdgRoots: {data: $d, config: $c},
      skipDesktop: $sd,
      ownership: $own,
      active: $act,
      previous: $prev,
      pending: {
        txId: $tx,
        op: $op,
        txBackupDir: $txd,
        serviceBefore: $svc,
        snapshotReady: true
      }
    }')"
  write_state_json "$state_str"
}

# init_paths may create a fallback runtime directory. Previews need no lock.
init_preview_paths() {
  local home_real
  home_real="$(_validate_abs_clean_path "HOME" "${HOME:-}")" || exit 1
  export PYTHONDONTWRITEBYTECODE=1
  AGY_XDG_DATA="$(_validate_abs_clean_path XDG_DATA_HOME "${XDG_DATA_HOME:-$HOME/.local/share}")"
  AGY_XDG_CONFIG="$(_validate_abs_clean_path XDG_CONFIG_HOME "${XDG_CONFIG_HOME:-$HOME/.config}")"
  AGY_DATA_DIR="$AGY_XDG_DATA/agy-kaze"
  AGY_STATE_FILE="$AGY_DATA_DIR/state.json"
  AGY_STAGING_ROOT="$AGY_DATA_DIR/staging"
  AGY_FURINA_DIR="$AGY_DATA_DIR/furina"
  AGY_FURINA_RELEASES="$AGY_FURINA_DIR/releases"
  AGY_PERSIST_DATA="$AGY_DATA_DIR/data"
  AGY_BACKUPS_DIR="$AGY_DATA_DIR/backups"
  AGY_BASELINE_DIR="$AGY_BACKUPS_DIR/baseline"
  AGY_TX_BACKUPS_DIR="$AGY_BACKUPS_DIR/tx"

  AGY_UNIT_NAME="antigravity-custom-theme.service"
  AGY_UNIT_DIR="$AGY_XDG_CONFIG/systemd/user"
  AGY_UNIT_PATH="$AGY_UNIT_DIR/$AGY_UNIT_NAME"
  AGY_DESKTOP_FILE="$AGY_XDG_DATA/applications/antigravity.desktop"

  AGY_PLUGIN_ROOT="$home_real/.gemini/config/plugins"
  AGY_PLUGIN_DIR="$AGY_PLUGIN_ROOT/agy-claude-studio"
  AGY_STUDIO_CONFIG="$home_real/.gemini/antigravity/plugin_data/agy-claude-studio/config.json"
  AGY_HOST_CONFIG="$home_real/.gemini/config/config.json"
}

run_gc_cleanup() {
  # Read one strict JSON document under the transaction lock. Emit exactly six
  # lines only after validation, including empty slots for legacy releases.
  local -a ids
  mapfile -t ids < <(python3 - "$AGY_STATE_FILE" <<'PY'
import json, os, sys

def invalid_number(value):
    raise ValueError(value)

def field(obj, key):
    value = obj.get(key)
    if value is None:
        return ""
    if not isinstance(value, str) or "\n" in value or "\0" in value:
        raise ValueError(key)
    return value

try:
    if not os.path.isfile(sys.argv[1]):
        sys.exit(1)
    with open(sys.argv[1], encoding="utf-8") as f:
        state = json.load(f, parse_constant=invalid_number)
    if not isinstance(state, dict) or state.get("pending") is not None:
        sys.exit(1)
    active, previous = state.get("active"), state.get("previous")
    if previous is None:
        previous = {}
    if not isinstance(active, dict) or not isinstance(previous, dict) or not field(active, "releaseId").strip():
        sys.exit(1)
    ids = [field(obj, key) for obj in (active, previous) for key in ("furinaBuildId", "furinaCommit")]
    ids += [os.path.basename(field(obj, "studioReleaseDir").rstrip("/")) for obj in (active, previous)]
    print("\n".join(ids))
except (OSError, ValueError, RecursionError):
    sys.exit(1)
PY
)
  if [ "${#ids[@]}" -ne 6 ]; then
    log_warn "Bỏ qua dọn dẹp: thiếu state.json, trạng thái không hợp lệ hoặc có giao dịch pending."
    return 0
  fi

  python3 - "$AGY_STAGING_ROOT" <<'PY' || return 1
import os, shutil, sys

staging = sys.argv[1].rstrip("/")
if not os.path.isabs(staging) or os.path.normpath(staging) != staging:
    sys.exit("Refusing unsafe staging path")
try:
    fd = os.open(staging, os.O_DIRECTORY | os.O_NOFOLLOW)
except FileNotFoundError:
    sys.exit(0)
except OSError as exc:
    sys.exit(f"Refusing staging cleanup: {exc}")
try:
    if os.path.samestat(os.fstat(fd), os.stat("/")):
        sys.exit("Từ chối dọn thư mục gốc.")
    os.fchdir(fd)
    with os.scandir(".") as entries:
        for entry in entries:
            if entry.is_dir(follow_symlinks=False):
                shutil.rmtree(entry.name)
            else:
                os.unlink(entry.name)
except OSError as exc:
    sys.exit(f"Không thể dọn thư mục staging: {exc}")
finally:
    os.close(fd)
PY
  prune_old_releases "$AGY_FURINA_RELEASES" "$AGY_FURINA_CURRENT" "${ids[@]:0:4}" >/dev/null
  prune_old_releases "$AGY_STUDIO_RELEASES" "" "${ids[@]:4:2}" >/dev/null

  # A pending transaction skips all cleanup above, including its snapshot.
  [ -d "$AGY_TX_BACKUPS_DIR" ] || return 0
  python3 - "$AGY_TX_BACKUPS_DIR" <<'PY'
import os, shutil, sys

try:
    fd = os.open(sys.argv[1], os.O_DIRECTORY | os.O_NOFOLLOW)
    os.fchdir(fd)
    os.close(fd)
    if os.getcwd() == "/":
        sys.exit("Từ chối dọn thư mục gốc.")
    with os.scandir(".") as entries:
        dirs = sorted((e.stat(follow_symlinks=False).st_mtime_ns, e.name)
                      for e in entries if not e.name.startswith(".") and e.is_dir(follow_symlinks=False))
    for _, name in dirs[:-2]:
        shutil.rmtree(name)
except OSError as exc:
    sys.exit(f"Không thể dọn các snapshot cũ: {exc}")
PY
}
