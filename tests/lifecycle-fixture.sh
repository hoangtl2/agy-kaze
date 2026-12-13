#!/usr/bin/env bash
# Called by run-tests.sh inside its disposable HOME and XDG directories.
set -euo pipefail
repo="${1:?repository}"
fixture="${2:?temporary fixture directory}"
sandbox_root="$(dirname "$fixture")"
if [[ "$HOME" != "$sandbox_root/home" || "$XDG_DATA_HOME" != "$sandbox_root/xdg_data" ||
      "$XDG_CONFIG_HOME" != "$sandbox_root/xdg_config" || "$XDG_RUNTIME_DIR" != "$sandbox_root/xdg_runtime" ]]; then
  echo "Run this fixture via tests/run-tests.sh inside the test sandbox." >&2
  exit 2
fi
mkdir -p "$fixture/repo" "$fixture/bin"
cp -a "$repo"/{scripts,config,assets,setup.sh,update.sh,rollback.sh,uninstall.sh,status.sh} "$fixture/repo/"
REPO_ROOT="$fixture/repo"
# Stub only host/process checks, real service activation, and its status report.
cat >> "$REPO_ROOT/scripts/lib.sh" <<'STUB'
check_host_closed() { :; }
check_prereqs() { :; }
activate_systemd_unit() { [ "${SIMULATE_DAEMON_FAILURE:-0}" = 0 ]; }
STUB
printf '#!/usr/bin/env bash\nexit 0\n' > "$REPO_ROOT/status.sh"
printf '#!/usr/bin/env bash\ncase "$2" in is-active|is-enabled) exit 1;; esac\n' > "$fixture/bin/systemctl"
chmod +x "$fixture/bin/systemctl"
export PATH="$fixture/bin:$PATH"
source "$REPO_ROOT/scripts/lib.sh"
source "$REPO_ROOT/scripts/tx-helpers.sh"
init_paths
resolve_upstream_pins 0 1

seed_furina() {
  local dir="$AGY_FURINA_RELEASES/$FURINA_BUILD_ID"
  mkdir -p "$dir/target/release" "$dir/dist"
  touch "$dir/target/release/agy-theme-daemon" "$dir/target/release/agy-theme" "$dir/dist/theme_payload.js"
  chmod +x "$dir/target/release/"*
}

resolve_build_ids
first_furina="$FURINA_BUILD_ID"
first_release="$RELEASE_ID"
for source_file in itachi-crow-rig.js furina-http.rs; do
  cp "$REPO_ROOT/scripts/$source_file" "$fixture/source.original"
  echo '// cache fixture' >> "$REPO_ROOT/scripts/$source_file"
  resolve_build_ids
  [[ "$first_furina" != "$FURINA_BUILD_ID" && "$first_release" != "$RELEASE_ID" ]]
  mv "$fixture/source.original" "$REPO_ROOT/scripts/$source_file"
  resolve_build_ids
  [[ "$first_furina" = "$FURINA_BUILD_ID" && "$first_release" = "$RELEASE_ID" ]]
done
seed_furina
mkdir -p "$AGY_STUDIO_RELEASES/$STUDIO_RELEASE_ID"
printf '{"name":"agy-claude-studio"}\n' > "$AGY_STUDIO_RELEASES/$STUDIO_RELEASE_ID/plugin.json"

# The daemon fails after host config and plugin have been deployed.
if SIMULATE_DAEMON_FAILURE=1 "$REPO_ROOT/setup.sh" --skip-desktop --yes; then exit 1; fi
jq -e '.pending.op == "setup"' "$AGY_STATE_FILE" >/dev/null
"$REPO_ROOT/rollback.sh"
for path in "$AGY_STATE_FILE" "$AGY_THEME_CONFIG" "$AGY_STUDIO_CONFIG" "$AGY_HOST_CONFIG" "$AGY_PLUGIN_DIR" "$AGY_UNIT_PATH" "$AGY_FURINA_CURRENT"; do
  [[ ! -e "$path" && ! -L "$path" ]]
done

mkdir -p "$AGY_PLUGIN_DIR" "$(dirname "$AGY_DESKTOP_FILE")"
echo original > "$AGY_PLUGIN_DIR/original"
echo '{"plugins":{"agy-claude-studio":{"shortcut":"ctrl+k"}}}' > "$AGY_HOST_CONFIG"
chmod 600 "$AGY_HOST_CONFIG"
printf '[Desktop Entry]\nExec=antigravity --remote-debugging-port=0 %%U\n' > "$AGY_DESKTOP_FILE"
"$REPO_ROOT/uninstall.sh"
[[ -e "$AGY_PLUGIN_DIR/original" ]]
"$REPO_ROOT/setup.sh" --skip-desktop --yes

# Convert this install to the legacy disk layout and state before updating it.
mv "$AGY_FURINA_RELEASES/$FURINA_BUILD_ID" "$AGY_FURINA_RELEASES/$RESOLVED_FURINA_COMMIT"
atomic_symlink_replace "$AGY_FURINA_RELEASES/$RESOLVED_FURINA_COMMIT" "$AGY_FURINA_CURRENT"
jq --arg rid "$STUDIO_RELEASE_ID" 'del(.active.furinaBuildId) | .active.releaseId = $rid' "$AGY_STATE_FILE" > "$fixture/legacy.json"
mv "$fixture/legacy.json" "$AGY_STATE_FILE"
first_id="$FURINA_BUILD_ID"
echo '/* fixture change */' >> "$REPO_ROOT/assets/1-liz-extra.css"
resolve_build_ids
[[ "$first_id" != "$FURINA_BUILD_ID" ]]
seed_furina
"$REPO_ROOT/update.sh"
[[ "$(basename "$(readlink "$AGY_FURINA_CURRENT")")" = "$FURINA_BUILD_ID" ]]
"$REPO_ROOT/update.sh"
jq -e --arg rid "$STUDIO_RELEASE_ID" '.previous.releaseId == $rid' "$AGY_STATE_FILE" >/dev/null

# Repair guardrail drift without rotating releases or resetting user preferences.
jq '.glassEffect = true | .palette = "solarized" | .smoothCaret = false' \
  "$AGY_STUDIO_CONFIG" > "$fixture/drift.json"
cp "$fixture/drift.json" "$AGY_STUDIO_CONFIG"
"$REPO_ROOT/update.sh" --dry-run > "$fixture/update-preview"
cmp "$fixture/drift.json" "$AGY_STUDIO_CONFIG"
grep -Fq 'Studio guardrails: failed' "$fixture/update-preview"
grep -q '^Drift: .*glassEffect' "$fixture/update-preview"
grep -q '^Drift: .*palette' "$fixture/update-preview"
"$REPO_ROOT/update.sh"
jq -e '.glassEffect == false and .palette == "host" and .smoothCaret == false' "$AGY_STUDIO_CONFIG" >/dev/null
jq -e --arg rid "$STUDIO_RELEASE_ID" '.previous.releaseId == $rid' "$AGY_STATE_FILE" >/dev/null

"$REPO_ROOT/rollback.sh" --yes
[[ "$(basename "$(readlink "$AGY_FURINA_CURRENT")")" = "$RESOLVED_FURINA_COMMIT" ]]

# The preview names the target release, whose state entry identifies the build.
current_target="$(readlink "$AGY_FURINA_CURRENT")"
cp "$AGY_STATE_FILE" "$fixture/before-rollback.json"
jq -e --arg rid "$RELEASE_ID" --arg build "$FURINA_BUILD_ID" \
  '.previous.releaseId == $rid and .previous.furinaBuildId == $build' "$AGY_STATE_FILE" >/dev/null
"$REPO_ROOT/rollback.sh" --dry-run > "$fixture/rollback-preview"
grep -Fq "$STUDIO_RELEASE_ID -> $RELEASE_ID" "$fixture/rollback-preview"
[[ "$(readlink "$AGY_FURINA_CURRENT")" = "$current_target" ]]
cmp "$fixture/before-rollback.json" "$AGY_STATE_FILE"

"$REPO_ROOT/rollback.sh" --yes
[[ "$(basename "$(readlink "$AGY_FURINA_CURRENT")")" = "$FURINA_BUILD_ID" ]]
jq -e --arg rid "$STUDIO_RELEASE_ID" '.previous.releaseId == $rid' "$AGY_STATE_FILE" >/dev/null

"$REPO_ROOT/uninstall.sh"
"$REPO_ROOT/uninstall.sh"
[[ "$(cat "$AGY_PLUGIN_DIR/original")" = original ]]
[[ "$(stat -c %a "$AGY_HOST_CONFIG")" = 600 ]]
jq -e '.plugins["agy-claude-studio"] == {"shortcut":"ctrl+k"}' "$AGY_HOST_CONFIG" >/dev/null
grep -q -- '--remote-debugging-port=0' "$AGY_DESKTOP_FILE"
