#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS_COUNT=0
FAIL_COUNT=0

TMP_ROOT="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

export HOME="$TMP_ROOT/home"
export XDG_DATA_HOME="$TMP_ROOT/xdg_data"
export XDG_CONFIG_HOME="$TMP_ROOT/xdg_config"
export XDG_RUNTIME_DIR="$TMP_ROOT/xdg_runtime"
export TMPDIR="$TMP_ROOT/tmp"
export PYTHONPYCACHEPREFIX="$TMP_ROOT/pycache"
mkdir -p "$HOME" "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$TMPDIR" "$PYTHONPYCACHEPREFIX"
mkdir -m 0700 -p "$XDG_RUNTIME_DIR"

ok() {
  PASS_COUNT=$((PASS_COUNT + 1))
  printf '[PASS] %s\n' "$1"
}

fail() {
  FAIL_COUNT=$((FAIL_COUNT + 1))
  printf '[FAIL] %s\n' "$1" >&2
}

assert_eq() {
  local expected="$1" actual="$2" label="$3"
  if [ "$expected" = "$actual" ]; then
    ok "$label"
  else
    fail "$label (expected='$expected', actual='$actual')"
  fi
}

# ── 1. Static checks ─────────────────────────────────────────────────────────
printf '\n=== 1. Static Checks ===\n'
while IFS= read -r shf; do
  if bash -n "$shf"; then
    ok "bash -n $(basename "$shf")"
  else
    fail "bash -n $(basename "$shf")"
  fi
done < <(find "$REPO_ROOT" -maxdepth 2 -name '*.sh' | sort)

if node --check "$REPO_ROOT/scripts/bench-runtime.mjs"; then
  ok "node --check bench-runtime.mjs"
else
  fail "node --check bench-runtime.mjs"
fi
if node --check "$REPO_ROOT/scripts/composer-cues.js"; then
  ok "node --check composer-cues.js"
else
  fail "node --check composer-cues.js"
fi

if node - "$REPO_ROOT/scripts/composer-cues.js" <<'JS'
const assert = require('node:assert/strict');
const vm = require('node:vm');
const listeners = new Map();
const timers = new Set();
const nodes = new Set();
const root = {
  addEventListener(type, fn, options) {
    assert.ok(options.capture && options.passive);
    assert.ok(!listeners.has(type));
    listeners.set(type, fn);
  },
  removeEventListener(type, fn, capture) {
    assert.equal(capture, true);
    assert.equal(listeners.get(type), fn);
    listeners.delete(type);
  }
};
const [mount, reusableArtwork] = vm.runInNewContext(require('node:fs').readFileSync(process.argv[2], 'utf8') +
  '\n[mountComposerCues, reusableArtwork]', {
  document: {createElement() {
    const node = {setAttribute() {}, remove() { nodes.delete(node); }};
    nodes.add(node);
    return node;
  }},
  setTimeout(fn) { timers.add(fn); return fn; },
  clearTimeout(fn) { timers.delete(fn); }
});
const artwork = reusableArtwork(() => ({parentNode:null}));
const firstLayer = artwork();
firstLayer.parentNode = root;
assert.notEqual(artwork(), firstLayer, 'a second host gets its own live layer');
firstLayer.parentNode = null;
assert.equal(artwork(), firstLayer, 'detached artwork can be replayed');
const cues = mount(root, {matches:true}, 'liz', () => false);
function composer(selector) {
  const frame = {dataset:{}, append() {}, querySelectorAll:() => [field]};
  const host = {append() {}};
  const field = {
    value:'Chào', textContent:'Chào',
    matches:query => query === selector,
    closest:query => query === '.surface-composer' ? frame :
      query.split(', ').includes(selector) ? field : null
  };
  const btn = {
    closest:query => query === '.surface-composer' ? frame : btn,
    getAttribute:name => name === 'aria-disabled' ? btn.ariaDisabled : null
  };
  const text = parentElement => ({nodeType:3, parentElement});
  return {
    frame, field, btn, host,
    enter:() => listeners.get('keydown')({key:'Enter', isComposing:false, target:text(field)}),
    click:() => listeners.get('click')({target:text(btn)}),
    done:() => cues.pose(host, frame, 'thinking', 'happy')
  };
}
function check(count) {
  assert.equal(timers.size, count);
  assert.equal(nodes.size, count);
}
const a = composer('textarea');
listeners.get('compositionstart')();
a.enter();
check(0);
listeners.get('compositionend')();
a.enter();
check(1);
listeners.get('compositionstart')();
cues.reset();
a.enter();
check(1);
cues.reset();

a.btn.disabled = true;
a.click();
a.btn.disabled = false;
a.btn.ariaDisabled = 'true';
a.click();
a.btn.ariaDisabled = 'false';
for (const prop of ['disabled', 'readOnly']) {
  a.field[prop] = true;
  a.enter();
  a.click();
  a.field[prop] = false;
}
check(0);
a.frame.isConnected = false;
a.enter();
a.click();
a.done();
check(0);
assert.equal(a.frame.dataset.send, undefined);
a.frame.isConnected = true;
a.host.isConnected = false;
a.done();
check(0);
a.click();
check(1);
cues.reset();

const b = composer('[contenteditable="plaintext-only"]');
const c = composer('[contenteditable=""]');
for (const item of [b, c]) {
  item.enter();
  assert.equal(item.frame.dataset.send, '1');
  item.done();
}
check(4);
cues.cancel(b.host, b.frame);
check(2);
assert.equal(b.frame.dataset.send, undefined);
assert.equal(c.frame.dataset.send, '1');
const scene = {toggleAttribute(key, value) { this[key] = value; }};
root.getElementById = id => id === 'agy-atmosphere' ? scene : null;
for (const item of [b, c]) cues.pose(item.host, item.frame, 'idle', 'thinking');
cues.pose(b.host, b.frame, 'thinking', 'idle');
assert.equal(scene['data-thinking'], true, 'second pane is still thinking');
cues.detach(c.host);
assert.equal(scene['data-thinking'], false);
cues.pose(b.host, b.frame, 'idle', 'thinking');
cues.destroy();
assert.equal(scene['data-thinking'], false);
check(0);
assert.equal(c.frame.dataset.send, undefined);
assert.equal(listeners.size, 0);
JS
then
  ok "Composer VM handles IME, text targets, disabled controls and isolated teardown"
else
  fail "Composer VM handles IME, text targets, disabled controls and isolated teardown"
fi

if node --check "$REPO_ROOT/scripts/itachi-crow-rig.js"; then
  ok "node --check itachi-crow-rig.js"
else
  fail "node --check itachi-crow-rig.js"
fi
if node --check "$REPO_ROOT/scripts/liz-stage-rig.js"; then
  ok "node --check liz-stage-rig.js"
else
  fail "node --check liz-stage-rig.js"
fi

while IFS= read -r pyf; do
  if python3 -m py_compile "$pyf"; then
    ok "py_compile $(basename "$pyf")"
  else
    fail "py_compile $(basename "$pyf")"
  fi
done < <(find "$REPO_ROOT" -maxdepth 2 -name '*.py' | sort)

while IFS= read -r jsf; do
  if jq empty "$jsf" >/dev/null 2>&1; then
    ok "jq empty $(basename "$jsf")"
  else
    fail "jq empty $(basename "$jsf")"
  fi
done < <(find "$REPO_ROOT/config" -name '*.json' | sort)

while IFS= read -r svgf; do
  if python3 -c 'import xml.etree.ElementTree as ET, sys; ET.parse(sys.argv[1])' "$svgf"; then
    ok "xml valid $(basename "$svgf")"
  else
    fail "xml valid $(basename "$svgf")"
  fi
done < <(find "$REPO_ROOT/assets" -name '*.svg' | sort)

# Extract preview assets so the inline CSS uses the same checks as preset files.
if python3 - "$REPO_ROOT" "$TMP_ROOT" <<'PY'
import json
from pathlib import Path
import re
import sys

root, out = map(Path, sys.argv[1:])
html = (root / "docs/preview.html").read_text(encoding="utf-8")
if re.search(r"https?://", html, re.I):
    sys.exit("External URL in preview")
styles = re.findall(r"<style\b[^>]*>(.*?)</style>", html, re.S | re.I)
module = re.search(r'<script type="module">(.*?)</script>', html, re.S)
if not styles or not module:
    sys.exit("Missing preview style or module")
width_select = re.search(r'<select\b[^>]*name="width"[^>]*>(.*?)</select>', html, re.S)
for width in ("320", "400", "540"):
    if not width_select or f'<option value="{width}">{width} px</option>' not in width_select[1]:
        sys.exit(f"Missing preview width: {width} px")
for action in ("click", "dblclick", "longpress", "send", "done", "error", "reset"):
    if f'<button type="button" data-action="{action}"' not in html:
        sys.exit(f"Missing sandbox button: {action}")
for hook in ('name="reducedMotion"', 'id="sandbox-telemetry"', 'name="highContrast"',
             '[data-high-contrast="1"]', 'dataset.highContrast = "1"', 'delete document.documentElement.dataset.highContrast',
             'shell.dataset.mainPreset = controls.main.value', 'if (text !== lastMetrics)',
             'editor.addEventListener("compositionstart"', 'editor.addEventListener("compositionend"',
             'composing || event.isComposing || event.keyCode === 229'):
    if hook not in html:
        sys.exit(f"Missing sandbox hook: {hook}")
snapshot = re.search(r"const offlineThemes\s*=\s*(\{.*?\});", module[1], re.S)
if not snapshot:
    sys.exit("Missing offline themes")
themes = json.loads(snapshot[1])
config = json.loads((root / "config/custom-themes.json").read_text(encoding="utf-8"))
for name in ("1-Liz", "Itachi"):
    if name not in themes or themes[name] != config[name]:
        sys.exit(f"Missing or stale offline preset: {name}")
(out / "preview.css").write_text("\n".join(styles), encoding="utf-8")
(out / "preview.mjs").write_text(module[1], encoding="utf-8")
PY
then
  ok "preview: offline assets, sandbox hooks and preset snapshot"
  if node --check "$TMP_ROOT/preview.mjs"; then
    ok "node --check preview module"
  else
    fail "node --check preview module"
  fi
else
  fail "preview: offline assets, sandbox hooks and preset snapshot"
fi

for css_file in "$REPO_ROOT"/assets/*.css "$TMP_ROOT/preview.css"; do
  if python3 - "$css_file" <<'PY'
from pathlib import Path
import re
import sys

css = Path(sys.argv[1]).read_text(encoding="utf-8")
if re.search(r":has\(", css, re.I):
    sys.exit("Forbidden :has() selector")
# Ignore punctuation in comments, strings (including image URLs), and escapes.
literal = r'''/\*.*?\*/|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\\.'''
css = re.sub(literal, " ", css, flags=re.S)
if re.search(r"backdrop-filter\s*:[^;{}]*\bblur\(", css, re.I):
    sys.exit("Forbidden live backdrop blur")
if re.search(r"transition(?:-property)?\s*:[^;{}]*\b(?:filter|all)\b", css, re.I):
    sys.exit("Forbidden filter or unbounded transition")
if re.search(r",\s*}", css):
    sys.exit("Dangling comma before closing brace")
depth = 0
for brace in re.findall(r"[{}]", css):
    depth += 1 if brace == "{" else -1
    if depth < 0:
        sys.exit("Unexpected closing brace")
if depth:
    sys.exit("Missing closing brace")
PY
  then
    ok "CSS syntax, selector and blur guardrails: $(basename "$css_file")"
  else
    fail "CSS syntax, selector and blur guardrails: $(basename "$css_file")"
  fi
done

if command -v shellcheck >/dev/null 2>&1; then
  if shellcheck -x "$REPO_ROOT"/*.sh "$REPO_ROOT"/scripts/*.sh; then
    ok "shellcheck passed"
  else
    fail "shellcheck reported issues"
  fi
else
  printf '[INFO] shellcheck not installed; skipped\n'
fi

# ── 2. Desktop Parser Tests ──────────────────────────────────────────────────
printf '\n=== 2. Desktop Parser (pin-linux-desktop.py) ===\n'
DPY="$REPO_ROOT/scripts/pin-linux-desktop.py"
DTEST="$TMP_ROOT/desktop_tests"
mkdir -p "$DTEST"

# 2a. Standard + %U + Desktop Action preservation + idempotency
cat > "$DTEST/std.desktop" <<'EOF'
[Desktop Entry]
Name=Antigravity
Exec=/home/user/.local/bin/antigravity %U
Type=Application

[Desktop Action new-window]
Name=New Window
Exec=/home/user/.local/bin/antigravity --new-window
EOF

python3 "$DPY" --apply --file "$DTEST/std.desktop" --backup "$DTEST/std.orig" >/dev/null
ACT_HASH="$(sha256sum "$DTEST/std.desktop" | awk '{print $1}')"
grep -q '^Exec=/home/user/.local/bin/antigravity --remote-debugging-port=0 %U$' "$DTEST/std.desktop" \
  && ok "desktop: inserts flag before %U" || fail "desktop: inserts flag before %U"
grep -q '^Exec=/home/user/.local/bin/antigravity --new-window$' "$DTEST/std.desktop" \
  && ok "desktop: preserves [Desktop Action]" || fail "desktop: preserves [Desktop Action]"

# Second --apply must be idempotent
OUT2="$(python3 "$DPY" --apply --file "$DTEST/std.desktop" --backup "$DTEST/std.orig" --json)"
assert_eq "true" "$(printf '%s' "$OUT2" | jq -r '.already_present')" "desktop: second --apply is idempotent"

# Restore from backup when untouched
python3 "$DPY" --restore --file "$DTEST/std.desktop" --backup "$DTEST/std.orig" --expected-hash "$ACT_HASH" >/dev/null
grep -q '^Exec=/home/user/.local/bin/antigravity %U$' "$DTEST/std.desktop" \
  && ok "desktop: restores exact baseline when untouched" || fail "desktop: restores baseline"

# 2b. Spaces in path + quotes + %F + env VAR=VAL + -- separator + surgical restore
cat > "$DTEST/quoted.desktop" <<'EOF'
[Desktop Entry]
Name=Antigravity
Exec=env FOO=bar "/opt/My Apps/Antigravity/antigravity" --ozone-platform=wayland -- %F
EOF
python3 "$DPY" --apply --file "$DTEST/quoted.desktop" --backup "$DTEST/quoted.orig" >/dev/null
grep -q 'Exec=env FOO=bar "/opt/My Apps/Antigravity/antigravity" --remote-debugging-port=0 --ozone-platform=wayland -- %F' "$DTEST/quoted.desktop" \
  && ok "desktop: handles env VAR=VAL, quoted spaces, and --" || fail "desktop: quoted/env handling"

# User edits Name= after install -> restore must preserve Name= edit and remove only CDP flag
sed -i 's/Name=Antigravity/Name=My Custom Antigravity/' "$DTEST/quoted.desktop"
python3 "$DPY" --restore --file "$DTEST/quoted.desktop" --backup "$DTEST/quoted.orig" --expected-hash "$ACT_HASH" >/dev/null
grep -q '^Name=My Custom Antigravity$' "$DTEST/quoted.desktop" && \
! grep -q -- '--remote-debugging-port=0' "$DTEST/quoted.desktop" \
  && ok "desktop: surgical restore preserves user edits" || fail "desktop: surgical restore"

# 2c. Negative refusals: env -S, DBusActivatable=true, conflicting port
cat > "$DTEST/env_s.desktop" <<'EOF'
[Desktop Entry]
Exec=env -S "FOO=1" /usr/bin/antigravity %U
EOF
if python3 "$DPY" --apply --file "$DTEST/env_s.desktop" >/dev/null 2>&1; then
  fail "desktop: should refuse env -S"
else
  ok "desktop: refuses unsupported env -S"
fi

cat > "$DTEST/dbus.desktop" <<'EOF'
[Desktop Entry]
DBusActivatable=true
Exec=/usr/bin/antigravity %U
EOF
if python3 "$DPY" --apply --file "$DTEST/dbus.desktop" >/dev/null 2>&1; then
  fail "desktop: should refuse DBusActivatable=true"
else
  ok "desktop: refuses DBusActivatable=true"
fi

cat > "$DTEST/conflict.desktop" <<'EOF'
[Desktop Entry]
Exec=/usr/bin/antigravity --remote-debugging-port=9222 %U
EOF
if python3 "$DPY" --apply --file "$DTEST/conflict.desktop" >/dev/null 2>&1; then
  fail "desktop: should refuse conflicting port"
else
  ok "desktop: refuses conflicting port"
fi

# 2d. Desktop validation, backup safety, and dry-run behavior
if python3 - "$DPY" "$DTEST" <<'PY'
import hashlib, json, subprocess, sys
from pathlib import Path

script, root = sys.argv[1], Path(sys.argv[2])
desktop = root / "edge.desktop"
backup = root / "edge.orig"
baseline = b"[Desktop Entry]\r\nType=Application\r\nExec=antigravity %U\r\n"

def run(*args, error=None):
    result = subprocess.run(
        [sys.executable, script, "--file", desktop, "--backup", backup, "--json", *args],
        capture_output=True, text=True,
    )
    assert result.returncode == (1 if error else 0), result
    data = json.loads(result.stdout)
    if error:
        assert error in data["error"], data
    return data

desktop.write_bytes(baseline.replace(b"Application", b" Link "))
run("--apply", error="Unsupported desktop entry Type='Link' (expected Application)")
desktop.write_bytes(baseline + b"Name=\xff\r\n")
for mode in ("--status", "--apply", "--restore"):
    run(mode, error="Desktop file is not valid UTF-8")

desktop.write_bytes(baseline)
preview = run("--apply", "--dry-run")
assert preview["changed"] is True and preview["dry_run"] is True
assert desktop.read_bytes() == baseline and not backup.exists() and not backup.is_symlink()

target = root / "backup-target"
target.write_bytes(baseline + b"Name=Other\r\n")
backup.symlink_to(target)
run("--apply", error="symlink backup")
run("--restore", "--expected-hash", hashlib.sha256(baseline).hexdigest(), error="symlink backup")
assert desktop.read_bytes() == baseline and backup.is_symlink()
backup.unlink()

run("--apply")
assert desktop.read_bytes() == baseline.replace(b" %U", b" --remote-debugging-port=0 %U")
assert preview["sha256"] == hashlib.sha256(desktop.read_bytes()).hexdigest()
assert run("--restore")["mode"] == "surgical"
assert desktop.read_bytes() == baseline

# Include directory mtime to catch even a temporary file removed before exit.
def snapshot():
    return (root.stat().st_mtime_ns,
            {p.name: (p.stat().st_mtime_ns, p.read_bytes()) for p in root.iterdir() if p.is_file()})

def preview_only(*args):
    before = snapshot()
    result = run(*args, "--dry-run")
    assert snapshot() == before
    return result

actions = (b"\r\n[Desktop Action New]\r\nExec=antigravity --new-window %F\r\n"
           b"[Desktop Action Other]\nExec=other --remote-debugging-port=123")
for suffix in (actions, b""):
    backup.unlink()
    prefix = b"[Desktop Entry]\nExec="
    raw = rb'/opt/My\ Apps/antigravity "say\s\"hi\"" a\ b %U'
    canonical = rb'"/opt/My Apps/antigravity" "say \\"hi\\"" "a b" %U'
    desktop.write_bytes(prefix + raw + suffix)
    predicted = preview_only("--apply")
    pinned = run("--apply")
    assert predicted["sha256"] == pinned["sha256"]
    assert desktop.read_bytes() == prefix + canonical.replace(
        b' "say', b' --remote-debugging-port=0 "say') + suffix
    assert preview_only("--apply")["already_present"]
    assert preview_only("--restore", "--expected-hash", pinned["sha256"])["mode"] == "backup"
    assert preview_only("--restore")["mode"] == "surgical"
    run("--restore")
    assert desktop.read_bytes() == prefix + canonical + suffix
PY
then
  ok "desktop: Type, UTF-8, symlink backup, dry-run and CRLF checks"
else
  fail "desktop: Type, UTF-8, symlink backup, dry-run and CRLF checks"
fi

# ── 3. Config Merge & Guardrails Tests ───────────────────────────────────────
printf '\n=== 3. Config Merge (apply-config.sh) ===\n'
ACFG="$REPO_ROOT/scripts/apply-config.sh"
CTEST="$TMP_ROOT/cfg_tests"
mkdir -p "$CTEST"

"$ACFG" --init "$CTEST/studio.json" >/dev/null
"$ACFG" --check "$CTEST/studio.json" >/dev/null && ok "config: --init passes --check" || fail "config: --init"

if "$ACFG" --check --json "$CTEST/studio.json" > "$CTEST/report" &&
  jq -se --arg path "$CTEST/studio.json" 'length == 1 and .[0] == {
    ok:true, configPath:$path, checkedCount:10, drift:[], error:null, remediation:null
  }' "$CTEST/report" >/dev/null; then
  ok "config: JSON check passes all ten guardrails"
else
  fail "config: JSON check of preset"
fi

# Modify user preferences AND drift a guardrail AND add unknown key
jq '.palette = "claude" | .glassEffect = true | .mascot = "off" | .smoothCaret = false | .customUserKey = 42' \
  "$CTEST/studio.json" > "$CTEST/studio.tmp" && mv "$CTEST/studio.tmp" "$CTEST/studio.json"

rc=0
"$ACFG" --check "$CTEST/studio.json" --json > "$CTEST/report" || rc=$?
if [ "$rc" -eq 1 ] && jq -e '
  .ok == false and .checkedCount == 10 and (.remediation | contains("--enforce-guardrails")) and
  (.drift | map([.key, .current, .expected]) | sort) ==
    [["glassEffect", true, false], ["palette", "claude", "host"]] and
  all(.drift[]; .reason | length > 0)
' "$CTEST/report" >/dev/null; then
  ok "config: JSON check reports exact drift"
else
  fail "config: JSON drift report or exit status"
fi

for name in studio missing; do
  action=--enforce-guardrails
  if [ "$name" = missing ]; then action=--init; fi
  rc=0
  "$ACFG" --check "$CTEST/$name.json" 2>"$CTEST/err" || rc=$?
  if [ "$rc" -eq 1 ] && grep -Fq "Gợi ý: ./scripts/apply-config.sh $action $CTEST/$name.json" "$CTEST/err"; then
    ok "config: hint for $action"
  else
    fail "config: missing hint for $action"
  fi
done

"$ACFG" --enforce-guardrails "$CTEST/studio.json" >/dev/null 2>&1
assert_eq "host" "$(jq -r '.palette' "$CTEST/studio.json")" "config: guardrail palette enforced to host"
assert_eq "false" "$(jq -r '.glassEffect' "$CTEST/studio.json")" "config: guardrail glassEffect enforced to false"
assert_eq "off" "$(jq -r '.mascot' "$CTEST/studio.json")" "config: preserves user mascot=off"
assert_eq "false" "$(jq -r '.smoothCaret' "$CTEST/studio.json")" "config: preserves user smoothCaret=false"
assert_eq "42" "$(jq -r '.customUserKey' "$CTEST/studio.json")" "config: preserves unknown user key"

printf '{"palette":false}' > "$CTEST/false.json"
"$ACFG" --enforce-guardrails "$CTEST/false.json" 2>"$CTEST/err"
if grep -Fq 'palette: false -> "host"' "$CTEST/err"; then
  ok "config: guardrail reports explicit false"
else
  fail "config: guardrail reports explicit false"
fi

printf '{"palette":"\xff"}' > "$CTEST/invalid-utf8.json"
rc=0
"$ACFG" --check --json "$CTEST/invalid-utf8.json" >"$CTEST/report" 2>"$CTEST/err" || rc=$?
if [[ $rc == 1 && ! -s $CTEST/err ]] &&
  jq -es 'length == 1 and (.[0] | .ok == false and (.error | length > 0) and (.remediation | contains("--reset-config")))' "$CTEST/report" >/dev/null; then
  ok "config: structured error for invalid UTF-8"
else
  fail "config: structured error for invalid UTF-8"
fi

for content in '' '{}{}'; do
  for op in --set-host-plugin --restore-host-plugin; do
    printf '%s' "$content" > "$CTEST/invalid-host.json"
    rc=0
    "$ACFG" "$op" "$CTEST/invalid-host.json" true 2>"$CTEST/err" || rc=$?
    if [[ $rc != 0 ]] && grep -Fq 'Gợi ý: jq' "$CTEST/err" &&
      printf '%s' "$content" | cmp -s - "$CTEST/invalid-host.json"; then
      ok "config: $op rejects ${content:-empty} without changes"
    else
      fail "config: $op rejects ${content:-empty} without changes"
    fi
  done
done

# Malformed JSON / array / unsupported schema must abort
printf '{bad json' > "$CTEST/bad.json"
if "$ACFG" --enforce-guardrails "$CTEST/bad.json" >/dev/null 2>&1; then
  fail "config: should abort on malformed JSON"
else
  ok "config: aborts safely on malformed JSON"
fi

printf '[]' > "$CTEST/arr.json"
if "$ACFG" --enforce-guardrails "$CTEST/arr.json" >/dev/null 2>&1; then
  fail "config: should abort on array root"
else
  ok "config: aborts safely on array root"
fi

jq '.configSchemaVersion = 99' "$CTEST/studio.json" > "$CTEST/highver.json"
if "$ACFG" --enforce-guardrails "$CTEST/highver.json" >/dev/null 2>&1; then
  fail "config: should abort on higher schemaVersion"
else
  ok "config: aborts safely on unsupported configSchemaVersion"
fi

for name in missing bad arr highver; do
  rc=0
  "$ACFG" --check --json "$CTEST/$name.json" > "$CTEST/report" || rc=$?
  if [ "$rc" -eq 1 ] && jq -e '
    .ok == false and .checkedCount == 0 and .drift == [] and
    (.error | length > 0) and (.remediation | length > 0)
  ' "$CTEST/report" >/dev/null; then
    ok "config: structured error for $name"
  else
    fail "config: structured error for $name"
  fi
done

# Host config preservation
cat > "$CTEST/host.json" <<'EOF'
{
  "sidecars": {"swarm/swarm_board": {"projectId": "abc"}},
  "userSettings": {"voiceName": "Tari"}
}
EOF
"$ACFG" --set-host-plugin "$CTEST/host.json" true
assert_eq "true" "$(jq -r '.plugins["agy-claude-studio"].enabled' "$CTEST/host.json")" "config: enables host plugin"
assert_eq "Tari" "$(jq -r '.userSettings.voiceName' "$CTEST/host.json")" "config: preserves host userSettings"
"$ACFG" --restore-host-plugin "$CTEST/host.json" absent
assert_eq "false" "$(jq 'has("plugins")' "$CTEST/host.json")" "config: cleanly removes added plugins key on restore"

# ── 4. Extractor, Zip Slip, Hash & Swap Tests ────────────────────────────────
printf '\n=== 4. Studio Extractor & Atomic Swap (extract-studio-zip.py) ===\n'
EPY="$REPO_ROOT/scripts/extract-studio-zip.py"
ETEST="$TMP_ROOT/ext_tests"
mkdir -p "$ETEST"

python3 - "$ETEST" <<'PY'
import json, os, stat, zipfile, sys
d = sys.argv[1]

# Valid ZIP
with zipfile.ZipFile(os.path.join(d, "valid.zip"), "w") as zf:
    zi = zipfile.ZipInfo("agy-claude-studio/plugin.json")
    zi.external_attr = (stat.S_IFREG | 0o644) << 16
    zf.writestr(zi, json.dumps({"name": "agy-claude-studio", "version": "2.3.1"}))
    zi2 = zipfile.ZipInfo("agy-claude-studio/src/hello world.js")
    zi2.external_attr = (stat.S_IFREG | 0o755) << 16
    zf.writestr(zi2, b"console.log('hi');\n")

# Zip Slip
with zipfile.ZipFile(os.path.join(d, "slip.zip"), "w") as zf:
    zf.writestr("../evil.txt", b"pwned")

# Symlink inside zip
with zipfile.ZipFile(os.path.join(d, "symlink.zip"), "w") as zf:
    zi = zipfile.ZipInfo("agy-claude-studio/badlink")
    zi.external_attr = (stat.S_IFLNK | 0o777) << 16
    zf.writestr(zi, "/etc/passwd")

# Wrong version
with zipfile.ZipFile(os.path.join(d, "badver.zip"), "w") as zf:
    zf.writestr("agy-claude-studio/plugin.json", json.dumps({"name": "agy-claude-studio", "version": "9.9.9"}))
PY

VALID_SHA="$(sha256sum "$ETEST/valid.zip" | awk '{print $1}')"
BAD_SHA="0000000000000000000000000000000000000000000000000000000000000000"

if python3 "$EPY" extract --zip "$ETEST/valid.zip" --sha256 "$BAD_SHA" --version "v2.3.1" --dest "$ETEST/rel_badsha" >/dev/null 2>&1; then
  fail "extract: should fail on SHA mismatch"
else
  ok "extract: rejects SHA-256 mismatch"
fi

for badz in slip.zip symlink.zip badver.zip; do
  bsha="$(sha256sum "$ETEST/$badz" | awk '{print $1}')"
  if python3 "$EPY" extract --zip "$ETEST/$badz" --sha256 "$bsha" --version "v2.3.1" --dest "$ETEST/rel_$badz" >/dev/null 2>&1; then
    fail "extract: should reject $badz"
  else
    ok "extract: rejects $badz"
  fi
done

# Exercise each limit independently, including a stream larger than its metadata.
if python3 - "$EPY" "$ETEST" <<'PY'
import hashlib, io, runpy, stat, subprocess, sys, zipfile
from pathlib import Path
from unittest.mock import patch

script, root = sys.argv[1], Path(sys.argv[2])
archive = root / "limits.zip"
dest = root / "limits-out"
manifest = b'{"name":"agy-claude-studio","version":"2.3.1"}'

def make_zip(*names):
    with zipfile.ZipFile(archive, "w") as zf:
        for name in ("plugin.json", *names):
            entry = zipfile.ZipInfo(name)
            entry.external_attr = (stat.S_IFREG | 0o644) << 16
            zf.writestr(entry, manifest if name == "plugin.json" else b"x")

def command(*args):
    return [script, "extract", "--zip", str(archive), "--dest", str(dest),
            "--sha256", hashlib.sha256(archive.read_bytes()).hexdigest(),
            "--version", "2.3.1", *args]

def rejected(message, *args):
    result = subprocess.run([sys.executable, *command(*args)], capture_output=True, text=True)
    assert result.returncode == 1 and message in result.stderr, result
    assert not dest.exists() and not list(root.glob("limits-out.tmp.*"))

make_zip("src/file", "src//file")
rejected("Duplicate archive file: src/file")
make_zip("bad\nname")
rejected("Unsafe archive entry name")
make_zip("payload")
rejected("exceeds entry limit", "--max-entries", "1")
rejected("Declared archive size exceeds byte limit", "--max-bytes", str(len(manifest)))

# Let the declared total fit exactly, then return one extra byte in file two.
module = runpy.run_path(script)
argv = command("--max-entries", "2", "--max-bytes", str(len(manifest) + 1))
with patch.object(sys, "argv", argv), patch.object(
    zipfile.ZipFile, "open", side_effect=[io.BytesIO(manifest), io.BytesIO(b"xx")]
), patch.object(sys, "stderr", new_callable=io.StringIO) as errors:
    assert module["main"]() == 1
    assert "Streamed archive size exceeds byte limit" in errors.getvalue()
assert not dest.exists() and not list(root.glob("limits-out.tmp.*"))

# Force repeated short writes while extracting and staging at the exact limits.
import os
write = os.write
with patch.object(sys, "argv", argv), patch.object(os, "write", lambda fd, buf: write(fd, buf[:3])):
    with patch.object(sys, "stdout", new_callable=io.StringIO) as output:
        assert module["main"]() == 0
    assert output.getvalue().strip() == str(dest)
    stage = root / "short-stage"
    module["_copy_tree_safe"](str(dest), str(stage), str(stage.resolve()), False)
assert (stage / "plugin.json").read_bytes() == manifest
PY
then
  ok "extract: entry and byte limits, duplicate and unsafe names, short writes"
else
  fail "extract: entry and byte limits, duplicate and unsafe names, short writes"
fi

python3 "$EPY" extract --zip "$ETEST/valid.zip" --sha256 "$VALID_SHA" --version "v2.3.1" --dest "$ETEST/rel_ok" >/dev/null
[ -f "$ETEST/rel_ok/plugin.json" ] && ok "extract: valid ZIP flattened cleanly" || fail "extract: valid ZIP"

HASH_C="$(LC_ALL=C python3 "$EPY" hash --dir "$ETEST/rel_ok")"
HASH_UTF8="$(LC_ALL=en_US.UTF-8 python3 "$EPY" hash --dir "$ETEST/rel_ok")"
assert_eq "$HASH_C" "$HASH_UTF8" "hash: locale-independent NUL-delimited deployedHash"

# Stage merging scripts/ops including dotfiles + swap
mkdir -p "$ETEST/user_ops"
printf 'custom=1\n' > "$ETEST/user_ops/.hidden-rc"
printf 'echo user\n' > "$ETEST/user_ops/my-op.sh"

python3 "$EPY" stage --release "$ETEST/rel_ok" --stage "$ETEST/stage1" --ops-from "$ETEST/user_ops" >/dev/null
HASH_WITH_OPS="$(python3 "$EPY" hash --dir "$ETEST/stage1")"
assert_eq "$HASH_C" "$HASH_WITH_OPS" "hash: excludes user scripts/ops"

python3 "$EPY" swap --stage "$ETEST/stage1" --target "$ETEST/live_plugin"
[ -f "$ETEST/live_plugin/scripts/ops/.hidden-rc" ] && ok "swap: fresh install preserves hidden ops file" || fail "swap: fresh"

# Second swap onto existing dir
python3 "$EPY" stage --release "$ETEST/rel_ok" --stage "$ETEST/stage2" --ops-from "$ETEST/user_ops" >/dev/null
python3 "$EPY" swap --stage "$ETEST/stage2" --target "$ETEST/live_plugin"
[ -f "$ETEST/live_plugin/scripts/ops/my-op.sh" ] && ok "swap: replaces existing target cleanly" || fail "swap: existing"

# Fail-closed when .agy-old exists
mkdir -p "$ETEST/live_plugin.agy-old"
python3 "$EPY" stage --release "$ETEST/rel_ok" --stage "$ETEST/stage3" >/dev/null
if python3 "$EPY" swap --stage "$ETEST/stage3" --target "$ETEST/live_plugin" >/dev/null 2>&1; then
  fail "swap: should fail-closed when .agy-old exists"
else
  ok "swap: fail-closed when .agy-old exists"
fi

# ── 5. lib.sh Atomic IO, Escaping & Dry-Run ──────────────────────────────────
printf '\n=== 5. lib.sh & Dry-Run ===\n'
source "$REPO_ROOT/scripts/lib.sh"
init_paths
test_cdp_probe() (
  local mode="$1" expected="$2" pid="" actual
  local dir="$TMP_ROOT/cdp-$mode"
  local AGY_ANTIGRAVITY_CFG_UPPER="$dir/upper" AGY_ANTIGRAVITY_CFG_LOWER="$dir/lower"
  mkdir -p "$dir/upper" "$dir/lower" || return 1
  local port_file="$dir/lower/DevToolsActivePort"
  if [[ "$mode" =~ ^[0-9]+$ ]]; then
    printf '%s\n' "$mode" > "$port_file"
  else
    cat > "$dir/server.py" <<'PY'
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

mode, filename = sys.argv[1:3]
path = Path(filename)

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.path == "/json/version":
            body = b'{"webSocketDebuggerUrl":"ws://127.0.0.1/devtools/browser/test"}'
            if mode == "oversized":
                body += b" " * (1024 * 1024)
            elif mode == "bad-url":
                body = b'{"webSocketDebuggerUrl":null}'
        elif self.path == "/json/list":
            if mode == "http-error":
                self.send_error(503)
                return
            body = {
                "malformed": b"[",
                "non-list": b"{}",
                "nonfinite": b"[NaN]",
            }.get(mode, b'''[null, {"type":"page","url":"devtools://inspect"},
                            {"type":"worker"}, {"type":"page","url":"https://example.test"}]''')
        else:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

if len(sys.argv) == 3:
    try:
        server = HTTPServer(("127.0.0.1", 0), Handler)
    except PermissionError:
        path.with_suffix(".restricted").touch()
        sys.exit()
    with server:
        tmp = path.with_suffix(".tmp")
        tmp.write_text(f"{server.server_port}\n/devtools/browser/test\n")
        tmp.replace(path)
        server.serve_forever()
else:
    # When TCP is forbidden, run the same handler against in-memory streams.
    import io, urllib.error
    from unittest.mock import patch
    from urllib.parse import urlsplit

    def respond(opener, url, timeout):
        handler = Handler.__new__(Handler)
        handler.path = urlsplit(url).path
        handler.wfile = io.BytesIO()
        def check_status(code, message=None):
            if code != 200:
                raise urllib.error.HTTPError(url, code, message, {}, None)
        handler.send_response = check_status
        handler.send_header = lambda *args: None
        handler.end_headers = lambda: None
        handler.do_GET()
        handler.wfile.seek(0)
        return handler.wfile

    def open_fixture(name, *args, **kwargs):
        if name == "/proc/net/tcp":
            return io.StringIO("header\n0: 0100007F:3039 0 0A 0 0 0 0 0 123\n")
        if name == "/proc/net/tcp6":
            return io.StringIO()
        return real_open(name, *args, **kwargs)

    real_open = open
    sys.argv = sys.argv[3:]
    with patch("builtins.open", open_fixture), patch("urllib.request.OpenerDirector.open", respond):
        exec(sys.stdin.read(), {"__name__": "__main__"})
PY
    python3 "$dir/server.py" "$mode" "$port_file" &
    pid=$!
    trap 'kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true' EXIT
    for ((i=0; i<250; i++)); do
      [[ -f "$port_file" || -f "$port_file.restricted" ]] && break
      sleep 0.02
    done
    if [[ -f "$port_file.restricted" ]]; then
      printf '12345\n/devtools/browser/test\n' > "$port_file"
      python3() { command python3 "$dir/server.py" "$mode" "$port_file" "$@"; }
    fi
    [[ -f "$port_file" ]] || return 1
  fi

  actual=$(probe_cdp_runtime) || return 1
  command python3 - "$expected" "$actual" <<'PY'
import json, sys
expected, raw = sys.argv[1:]
data = json.loads(raw)
alive = expected == "alive"
assert data["status"] == expected, data
assert data["endpoint_alive"] is alive, data
assert data["ws_match"] is alive, data
assert data["page_targets"] == int(alive), data
assert data["insecure_bind"] is False, data
if expected == "invalid_port_file":
    assert data["port"] is None, data
PY
)

for mode in 99999 0 valid malformed non-list nonfinite bad-url oversized http-error; do
  case "$mode" in
    99999|0) expected=invalid_port_file ;;
    valid) expected=alive ;;
    http-error) expected=unreachable ;;
    *) expected=invalid_response ;;
  esac
  if test_cdp_probe "$mode" "$expected"; then
    ok "probe_cdp_runtime: $mode -> $expected"
  else
    fail "probe_cdp_runtime: $mode -> $expected"
  fi
done

for invalid in '{bad' '[]' '{"value":NaN}'; do
  printf '%s\n' "$invalid" > "$TMP_ROOT/state.json"
  rc=0
  ( AGY_STATE_FILE="$TMP_ROOT/state.json" AGY_PLUGIN_ROOT="$TMP_ROOT/plugins" check_fail_closed_gate ) 2>"$TMP_ROOT/gate.err" || rc=$?
  if [ "$rc" -eq 1 ] && grep -q 'Gợi ý:.*rollback.sh' "$TMP_ROOT/gate.err" &&
    grep -q 'state.json' "$TMP_ROOT/gate.err" && ! grep -q Traceback "$TMP_ROOT/gate.err"; then
    ok "gate: rejects $invalid without traceback"
  else
    fail "gate: invalid state diagnostics for $invalid"
  fi
done

releases="$TMP_ROOT/releases"
assert_eq 0 "$(prune_old_releases "$releases" "" active)" "prune: missing directory"
mkdir -p "$releases"/{active,previous,live,stale/subdir,.hidden}
touch "$releases/file" "$releases/.dotfile"
ln -s releases/live "$TMP_ROOT/current"
ln -s active "$releases/alias"
ln -s releases "$TMP_ROOT/releases-link"
if prune_old_releases "$TMP_ROOT/releases-link" "" active >/dev/null 2>&1 || [ ! -d "$releases/stale" ]; then
  fail "prune: must refuse symlink root before deletion"
else
  ok "prune: refuses symlink root"
fi
assert_eq 1 "$(prune_old_releases "$releases" "$TMP_ROOT/current" active previous "")" "prune: count"
if [ ! -e "$releases/stale" ] && [ -d "$releases/active" ] && [ -d "$releases/previous" ] &&
  [ -L "$TMP_ROOT/current" ] && [ -d "$TMP_ROOT/current" ] && [ -L "$releases/alias" ] &&
  [ -d "$releases/.hidden" ] && [ -f "$releases/file" ] && [ -f "$releases/.dotfile" ]; then
  ok "prune: protects explicit releases, current target, symlinks, files and hidden entries"
else
  fail "prune: unexpected release contents"
fi

# atomic_write_file refuses symlink target
printf 'orig\n' > "$TMP_ROOT/real_target"
ln -s "$TMP_ROOT/real_target" "$TMP_ROOT/sym_target"
printf 'new\n' > "$TMP_ROOT/src_payload"
if atomic_write_file "$TMP_ROOT/src_payload" "$TMP_ROOT/sym_target" >/dev/null 2>&1; then
  fail "atomic_write_file: should refuse symlink target"
else
  ok "atomic_write_file: refuses symlink target (fail-closed)"
fi

# systemd escaping with spaces, %, $
render_systemd_unit '/tmp/dir with % and $path' '/tmp/cfg % $1.json' "$TMP_ROOT/test.service"
grep -q 'WorkingDirectory=/tmp/dir with %% and \$path' "$TMP_ROOT/test.service" \
  && grep -q 'ExecStart="/tmp/dir with %% and \$\$path/target/release/agy-theme-daemon"' "$TMP_ROOT/test.service" \
  && ok "render_systemd_unit: escapes % and \$ properly" || fail "render_systemd_unit: escaping"

if bash -eu -o pipefail -s -- "$REPO_ROOT" "$TMP_ROOT" <<'EDGE'
trap 'echo "Edge case failed at line $LINENO: $BASH_COMMAND" >&2' ERR
repo=$1
root="$2/space dir/a&b \$1"
export HOME="$root/home" XDG_DATA_HOME="$root/data" XDG_CONFIG_HOME="$root/config"
export XDG_RUNTIME_DIR="$root/runtime"
mkdir -p "$HOME" "$XDG_DATA_HOME" "$XDG_CONFIG_HOME"
mkdir -m 0700 "$XDG_RUNTIME_DIR"
cd "$root"
source "$repo/scripts/lib.sh"
source "$repo/scripts/tx-helpers.sh"
for fn in init_paths init_preview_paths; do
  for bad in '' relative "$root/"$'bad\npath' "$root/"$'bad\tpath'; do
    if (HOME="$bad"; "$fn") 2>err; then exit 1; fi
    grep -q HOME err
  done
  "$fn"
  [[ "$AGY_HOST_CONFIG" == "$HOME/.gemini/config/config.json" ]]
  [[ "$AGY_DATA_DIR" == "$XDG_DATA_HOME/agy-kaze" && "$AGY_UNIT_DIR" == "$XDG_CONFIG_HOME/systemd/user" ]]
done
"$repo/setup.sh" --dry-run >setup.out
"$repo/uninstall.sh" --dry-run >uninstall.out
grep -q 'Release ID' setup.out
grep -q 'Không có bản cài' uninstall.out

render_systemd_unit "$HOME" "$XDG_CONFIG_HOME/theme" "$root/unit"
grep -Fq 'a&b $$1/home/target' unit
grep -Fq "$XDG_CONFIG_HOME/theme" unit
cat >sitecustomize.py <<'PY'
import os
write = os.write
os.write = lambda fd, data: write(fd, data[:int(os.environ["WRITE_LIMIT"])])
PY
export -f atomic_write_file
PYTHONPATH="$root" WRITE_LIMIT=7 atomic_write_file "$root/unit" "$AGY_UNIT_PATH"
cmp unit "$AGY_UNIT_PATH"
if PYTHONPATH="$root" WRITE_LIMIT=0 timeout 5 bash -c 'atomic_write_file "$1" "$2"' _ sitecustomize.py "$AGY_UNIT_PATH" 2>err; then exit 1; fi
grep -q 'Write made no progress' err
cmp unit "$AGY_UNIT_PATH"
mkdir -p "$AGY_FURINA_RELEASES"/{keep,old}
prune_old_releases "$AGY_FURINA_RELEASES" "" keep >/dev/null
[[ -d "$AGY_FURINA_RELEASES/keep" && ! -e "$AGY_FURINA_RELEASES/old" ]]

mkdir -p "$(dirname "$AGY_HOST_CONFIG")"
for invalid in '{' '[]' 'null' '' '{} {}'; do
  printf '%s' "$invalid" >"$AGY_HOST_CONFIG"
  if (get_host_plugin_state) 2>err; then exit 1; fi
  grep -Fq "jq . \"$AGY_HOST_CONFIG\"" err
  grep -q 'ERROR.*JSON' err
  [[ $(wc -l <err) == 2 ]]
done

mkdir -p "$AGY_STAGING_ROOT/.agy-stage-test/sub" "$root/outside"
touch "$root/outside/keep" "$AGY_STAGING_ROOT/file" "$AGY_STAGING_ROOT/.agy-stage-test/sub/file"
ln -s "$root/outside" "$AGY_STAGING_ROOT/link"
printf '%s' '{"active":{"releaseId":"keep","furinaBuildId":"keep"}}' >"$AGY_STATE_FILE"
run_gc_cleanup
[[ -z $(ls -A "$AGY_STAGING_ROOT") && -f outside/keep ]]
rmdir "$AGY_STAGING_ROOT"
ln -s "$root/outside" "$AGY_STAGING_ROOT"
if run_gc_cleanup 2>err; then exit 1; fi
[[ -f outside/keep && -L "$AGY_STAGING_ROOT" ]]
EDGE
then
  ok "special paths, invalid HOME, short writes, host diagnostics and staging cleanup"
else
  fail "path and transaction edge cases"
fi

if python3 - "$REPO_ROOT/scripts/lib.sh" <<'PY'
import os, pty, subprocess, sys
cmd = ["bash", "-c", 'source "$1"; log_info a; log_ok b; log_warn c; log_err d', "_", sys.argv[1]]
env = os.environ.copy()
env.pop("NO_COLOR", None)
plain = subprocess.check_output(cmd, stderr=subprocess.STDOUT, env=env)
master, slave = pty.openpty()
subprocess.run(cmd, stdout=slave, stderr=slave, env=dict(env, NO_COLOR="1"), check=True)
os.close(slave)
colored_disabled = os.read(master, 4096).replace(b"\r\n", b"\n")
os.close(master)
assert len(plain.splitlines()) == 4 and b"\x1b" not in plain and colored_disabled == plain
PY
then
  ok "logging suppresses ANSI on non-TTY and NO_COLOR=1 on TTY"
else
  fail "logging ANSI suppression"
fi

# Separate installation so these checks cannot affect the lifecycle fixture.
test_transactions() (
  local root="$TMP_ROOT/transactions"
  export HOME="$root/home" XDG_DATA_HOME="$root/data" XDG_CONFIG_HOME="$root/config"
  export XDG_RUNTIME_DIR="$root/runtime" PATH="$root/bin:$PATH"
  mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$root/bin"
  mkdir -m 0700 "$XDG_RUNTIME_DIR"
  printf '#!/bin/sh\ntouch "$HOME/systemctl-called"\nexit 1\n' > "$root/bin/systemctl"
  chmod +x "$root/bin/systemctl"
  source "$REPO_ROOT/scripts/tx-helpers.sh"
  fingerprint() {
    (cd "$root" && {
      find . -printf '%p %y %m %i %T@ %C@ %l\n' | LC_ALL=C sort
      find . -type f -print0 | LC_ALL=C sort -z | xargs -0 -r sha256sum
    }) | sha256sum
  }

  preview() {
    local expected="$1" script="$2" before output rc=0 pattern
    shift 2
    local -a args=()
    if [ "${1:-}" = --purge ]; then args+=(--purge); shift; fi
    before="$(fingerprint)"
    output="$("$REPO_ROOT/$script" --dry-run "${args[@]}" </dev/null 2>&1)" || rc=$?
    if [ "$rc" != "$expected" ] || [ "$before" != "$(fingerprint)" ] ||
       [[ "$output" == *"jq:"* || "$output" == *"parse error:"* ]]; then
      printf 'Preview failed or mutated files (%s, rc=%s): %s\n' "$script" "$rc" "$output" >&2
      return 1
    fi
    for pattern in "$@"; do
      grep -Fq -- "$pattern" <<<"$output" || { echo "Missing $pattern in $output" >&2; return 1; }
    done
  }

  local script flag rc before
  for script in setup.sh update.sh rollback.sh uninstall.sh; do
    for flag in -h --help --bogus --save-pin; do
      if [[ "$flag" == --save-pin && ( "$script" == rollback.sh || "$script" == uninstall.sh ) ]]; then
        continue
      fi
      before="$(fingerprint)"
      rc=0
      "$REPO_ROOT/$script" "$flag" </dev/null >"$TMP_ROOT/cli.out" 2>"$TMP_ROOT/cli.err" || rc=$?
      [[ "$before" == "$(fingerprint)" ]] || return 1
      case "$flag" in
        -h|--help)
          [[ $rc == 0 && ! -s "$TMP_ROOT/cli.err" ]] || return 1
          grep -Fq 'Usage:' "$TMP_ROOT/cli.out" || return 1
          ;;
        *)
          [[ $rc == 2 ]] || return 1
          grep -Fq 'Usage:' "$TMP_ROOT/cli.err" || return 1
          if [[ "$flag" == --save-pin ]]; then
            grep -Fq -- '--save-pin chỉ dùng cùng --latest.' "$TMP_ROOT/cli.err" || return 1
          else
            grep -Fq 'Tham số không hợp lệ: --bogus' "$TMP_ROOT/cli.err" || return 1
          fi
          ;;
      esac
    done
  done
  ok "setup, update, rollback and uninstall: help and invalid arguments use correct streams and exit codes"

  # Trap fallback runtime resolution before it can create anything in /tmp.
  unset XDG_RUNTIME_DIR
  printf '#!/bin/sh\ntouch "$HOME/id-called"\nexit 1\n' > "$root/bin/id"
  chmod +x "$root/bin/id"
  mkdir -p "$XDG_DATA_HOME"
  preview 0 setup.sh "Release ID" "Desktop launcher: missing" "Skip desktop" || return 1
  preview 0 uninstall.sh "Không có bản cài" || return 1
  ok "setup and uninstall: empty XDG paths untouched without XDG_RUNTIME_DIR"

  export XDG_RUNTIME_DIR="$root/runtime"
  rm "$root/bin/id"
  # Exercise the installed and residual cases in their own XDG tree.
  (
    export XDG_DATA_HOME="$root/installed" HOME="$root/installed-home" XDG_CONFIG_HOME="$root/installed-config"
    init_preview_paths
    mkdir -p "$AGY_BASELINE_DIR/plugin" "$AGY_PLUGIN_DIR/scripts/ops" "$AGY_PERSIST_DATA" \
      "$AGY_UNIT_DIR" "$(dirname "$AGY_DESKTOP_FILE")" "$(dirname "$AGY_STUDIO_CONFIG")"
    echo original > "$AGY_BASELINE_DIR/$AGY_UNIT_NAME"
    echo managed > "$AGY_UNIT_PATH"
    echo personal > "$AGY_PLUGIN_DIR/scripts/ops/custom"
    echo '{}' > "$AGY_HOST_CONFIG"
    echo '{}' > "$AGY_STUDIO_CONFIG"
    echo '{}' > "$AGY_PERSIST_DATA/theme_config.json"
    printf '[Desktop Entry]\nType=Application\nExec=antigravity %%U\n' > "$AGY_BASELINE_DIR/antigravity.desktop.orig"
    printf '[Desktop Entry]\nType=Application\nExec=antigravity --remote-debugging-port=9222 %%U\n' > "$AGY_DESKTOP_FILE"
    echo '{"serviceBefore":{"exists":true,"enabled":true},"hostPluginBefore":"unset","desktopHadFlag":false}' > "$AGY_BASELINE_DIR/manifest.json"
    jq -n --arg hash "$(sha256_file "$AGY_DESKTOP_FILE")" \
      '{active:{releaseId:"A",appliedDesktopHash:$hash},ownership:{unit:true,plugin:true,desktop:true},pending:null}' > "$AGY_STATE_FILE"
    preview 0 setup.sh "Desktop launcher: present" "Active release: A" "./update.sh" || exit 1
    preview 0 uninstall.sh "Khôi phục systemd unit" "enabled=true" "Khôi phục plugin" \
      "Bảo lưu scripts/ops" "hostPluginBefore=unset" "restore: backup" "Giữ dữ liệu cá nhân" "$AGY_PERSIST_DATA" || exit 1
    preview 0 uninstall.sh --purge "Khôi phục systemd unit" "Khôi phục plugin" "Không bảo lưu scripts/ops" \
      "restore: backup" "  - $AGY_DATA_DIR" "  - ${AGY_STUDIO_CONFIG%/*}" || exit 1
    rm "$AGY_BASELINE_DIR/$AGY_UNIT_NAME"
    rmdir "$AGY_BASELINE_DIR/plugin"
    preview 0 uninstall.sh "gỡ systemd unit" "Gỡ plugin" || exit 1
    printf 'invalid desktop' > "$AGY_DESKTOP_FILE"
    preview 1 uninstall.sh "Không thể khôi phục desktop" || exit 1
    rm "$AGY_BASELINE_DIR/manifest.json"
    preview 1 uninstall.sh "Thiếu baseline" "Gợi ý" || exit 1
    echo '{}' > "$AGY_BASELINE_DIR/manifest.json"
    echo '{"pending":{"txId":"interrupted"}}' > "$AGY_STATE_FILE"
    preview 1 uninstall.sh "pending" "Gợi ý: ./rollback.sh" || exit 1
    for script in setup.sh update.sh; do
      preview 0 "$script" "Pending tx: interrupted" "Gợi ý: ./rollback.sh" || exit 1
    done
    for invalid_state in '{broken' '' '[]' '{}{}'; do
      printf '%s' "$invalid_state" > "$AGY_STATE_FILE"
      preview 1 rollback.sh "state.json không hợp lệ" "Gợi ý: ./status.sh" || exit 1
      for script in setup.sh update.sh uninstall.sh; do
        preview 1 "$script" "state.json không hợp lệ" "Gợi ý: ./rollback.sh" || exit 1
      done
    done
    echo '{}' > "$AGY_STATE_FILE"
    for invalid_manifest in '{broken' '' '[]' '{}{}'; do
      printf '%s' "$invalid_manifest" > "$AGY_BASELINE_DIR/manifest.json"
      preview 1 uninstall.sh "manifest.json của baseline không hợp lệ" "Gợi ý" || exit 1
    done
    echo '{}' > "$AGY_BASELINE_DIR/manifest.json"
    ok "rollback and uninstall: malformed state and baseline previews are read-only"
    rm "$AGY_STATE_FILE"
    preview 0 uninstall.sh --purge "  - $AGY_DATA_DIR" || exit 1
  ) || return 1
  ok "setup and update: malformed state and pending recovery previews are read-only"
  ok "uninstall: restore, removal, purge and pending recovery previews are read-only"

  init_paths
  local f="$AGY_FURINA_RELEASES" s="$AGY_STUDIO_RELEASES" tx="$AGY_TX_BACKUPS_DIR"
  mkdir -p "$f"/{a,b,c,d,live,old} "$s"/{active,previous,old} "$tx"/{old,new,newer,.hidden}
  ln -s releases/live "$AGY_FURINA_CURRENT"
  ln -s old "$tx/link"
  touch "$tx/file"
  touch -d @100 "$tx/old"
  touch -d @200 "$tx/new"
  touch -d @300 "$tx/newer"
  mkdir -p "$AGY_PLUGIN_DIR.agy-old" "$AGY_PLUGIN_ROOT/.agy-stage-test"

  preview 0 rollback.sh "Chưa cài đặt" || return 1
  preview 1 update.sh "./setup.sh" || return 1
  local invalid before
  for invalid in '' '{bad' '[]' '{"active":{}}' '{"active":{"releaseId":"a"},"extra":NaN}' \
    '{"active":{"releaseId":"a"},"pending":{"txId":"old","op":"update"}}'; do
    if [ -n "$invalid" ]; then printf '%s' "$invalid" > "$AGY_STATE_FILE"; fi
    before="$(fingerprint)"
    run_gc_cleanup 2>"$TMP_ROOT/gc.warn" || return 1
    grep -q WARN "$TMP_ROOT/gc.warn" && [ "$before" = "$(fingerprint)" ] || return 1
  done
  preview 1 rollback.sh "txId=old" "snapshot" "Gợi ý" || return 1
  for invalid in '{broken' '' '[]' '{}{"txId":"old","op":"update"}'; do
    printf '%s' "$invalid" > "$tx/old/manifest.json"
    preview 1 rollback.sh "txId=old" "snapshot" "Gợi ý" || return 1
  done
  echo '{"pending":{"txId":"missing","op":"update"}}' > "$AGY_STATE_FILE"
  preview 1 rollback.sh "txId=missing" "snapshot" "Gợi ý" || return 1
  echo '{"pending":{"txId":"link","op":"update"}}' > "$AGY_STATE_FILE"
  echo '{"txId":"link","op":"update"}' > "$tx/old/manifest.json"
  preview 1 rollback.sh "txId=link" "snapshot" "Gợi ý" || return 1
  echo '{"pending":{"txId":"old","op":"update"}}' > "$AGY_STATE_FILE"
  echo '{"txId":"old","op":"update"}' > "$tx/old/original"
  ln -sf original "$tx/old/manifest.json"
  preview 1 rollback.sh "txId=old" "snapshot" "Gợi ý" || return 1
  mv -f "$tx/old/original" "$tx/old/manifest.json"
  ok "rollback: missing, corrupt and symlinked snapshots rejected without writes"
  preview 0 rollback.sh "txId=old" "op=update" "Snapshot hợp lệ" || return 1
  touch -d @100 "$tx/old"

  echo '{"active":{"releaseId":"A"}}' > "$AGY_STATE_FILE"
  preview 0 rollback.sh "previous" "./uninstall.sh" || return 1
  mkdir -p "$AGY_PLUGIN_DIR" "$f/b/target/release"
  echo '{}' > "$s/previous/plugin.json"
  cp "$s/previous/plugin.json" "$AGY_PLUGIN_DIR/"
  local hash
  hash="$(python3 "$EPY" hash --dir "$s/previous")"
  jq -n --arg hash "$hash" '{
    active:{releaseId:"A",furinaBuildId:"a",furinaCommit:"c",studioVersion:"old",
            studioReleaseDir:"studio/releases/active",deployedHash:$hash},
    previous:{releaseId:"B",furinaBuildId:"b",furinaCommit:"d",
              studioReleaseDir:"studio/releases/previous",deployedHash:$hash},pending:null
  }' > "$AGY_STATE_FILE"
  run_gc_cleanup || return 1
  local dir
  for dir in "$f"/{a,b,c,d} "$AGY_FURINA_CURRENT" "$s"/{active,previous} "$tx"/{new,newer,.hidden}; do
    [ -d "$dir" ] || return 1
  done
  [[ ! -e "$f/old" && ! -e "$s/old" && ! -e "$tx/old" && -L "$tx/link" && -f "$tx/file" ]] || return 1

  preview 1 rollback.sh "daemon" "Gợi ý" || return 1
  touch "$f/b/target/release/agy-theme-daemon"
  chmod +x "$f/b/target/release/agy-theme-daemon"
  preview 0 rollback.sh "A -> B" "deployedHash hợp lệ" || return 1
  cp "$AGY_STATE_FILE" "$TMP_ROOT/valid-previous.json"
  for invalid in '' '/absolute' 'studio/releases/../releases/previous'; do
    jq --arg path "$invalid" '.previous.studioReleaseDir = $path' "$TMP_ROOT/valid-previous.json" > "$AGY_STATE_FILE"
    preview 1 rollback.sh "Đường dẫn Studio" "Gợi ý" || return 1
    jq --arg path "$invalid" '.previous.furinaBuildId = $path' "$TMP_ROOT/valid-previous.json" > "$AGY_STATE_FILE"
    preview 1 rollback.sh "Đường dẫn Furina" "Gợi ý" || return 1
  done
  cp "$TMP_ROOT/valid-previous.json" "$AGY_STATE_FILE"
  ok "rollback: unsafe previous release paths rejected without writes"
  echo changed >> "$s/previous/plugin.json"
  preview 1 rollback.sh "checksum" "Gợi ý" || return 1
  rm "$s/previous/plugin.json"
  preview 1 rollback.sh "plugin.json" "Gợi ý" || return 1

  "$ACFG" --init "$AGY_STUDIO_CONFIG" >/dev/null || return 1
  preview 0 update.sh "Current release : A" "Target release" "Pin drift       : yes" \
    "Furina commit   : c ->" "Studio version  : old ->" "guardrails: ok" "deployedHash: match" "Update needed   : yes" || return 1
  resolve_upstream_pins 0 1 || return 1
  resolve_build_ids || return 1
  jq --arg id "$RELEASE_ID" --arg fc "$RESOLVED_FURINA_COMMIT" --arg sv "$RESOLVED_EOS_VERSION" \
    '.active |= (.releaseId = $id | .furinaCommit = $fc | .studioVersion = $sv)' \
    "$AGY_STATE_FILE" > "$root/current.json" || return 1
  mv "$root/current.json" "$AGY_STATE_FILE"
  preview 0 update.sh "Pin drift       : no" "guardrails: ok" "deployedHash: match" "Update needed   : no" || return 1
  echo '{}' > "$AGY_STUDIO_CONFIG"
  preview 0 update.sh "guardrails: failed" "glassEffect" "Update needed   : yes" || return 1
  echo changed >> "$AGY_PLUGIN_DIR/plugin.json"
  preview 0 update.sh "deployedHash: mismatch" "Gợi ý" || return 1
)

if test_transactions; then
  ok "transactions: safe cleanup, pending recovery, artifact verification and read-only previews"
else
  fail "transactions: cleanup or dry-run regression"
fi

# ── 6. Furina No-Video Patch Tests ───────────────────────────────────────────
printf '\n=== 6. Furina No-Video Patch (patch-furina-no-video.py) ===\n'
FPATCH="$REPO_ROOT/scripts/patch-furina-no-video.py"
FTEST="$TMP_ROOT/furina_patch_test"
mkdir -p "$FTEST/themes/assets" "$FTEST/engine" "$FTEST/src"
cp "$REPO_ROOT/tests/furina-http.rs" "$FTEST/src/cdp.rs"

cat > "$FTEST/themes/themes.json" <<'EOF'
{
  "Gemini-chan Live": {
    "wallpaper": "assets/wallpapergeminichan-poster.webp",
    "wallpaperVideo": "assets/wallpapergeminichan.mp4",
    "mediaType": "video"
  }
}
EOF
printf 'dummy mp4' > "$FTEST/themes/assets/wallpapergeminichan.mp4"
printf 'dummy webp' > "$FTEST/themes/assets/wallpapergeminichan-poster.webp"

cat > "$FTEST/engine/core.js" <<'EOF'
(() => {
  function getState() {
    const storedMode = localStorage.getItem('agy_wp_mode_v3');
    const wpMode = (storedMode === 'video' || storedMode === 'image')
      ? storedMode
      : ((init.wpMode === 'video' || init.wpMode === 'image') ? init.wpMode : (activeThObj.wallpaperVideo ? 'video' : 'image'));
    const rawCustomVid = localStorage.getItem('agy_custom_video_v3');
    const customVideo = rawCustomVid !== null ? rawCustomVid : (init.customVideo || '');
    return { wpMode, customVideo };
  }
  function applyTheme(st, wpVideoUrl, bubbleTheme, mainTheme) {
    const isVideoMode = Boolean(st.wpEnabled && st.wpMode === 'video' && wpVideoUrl);
    const inputStickerCss = `
      .surface-composer::before {
        content: "";
        position: absolute;
        top: ${bubbleTheme.stickerTop}px;
        right: 16px;
      }
    `;
    const styleEl = {};
    styleEl.textContent = `
      ${inputStickerCss}
    `;
    syncTitleBarOverlay(st);
    return { isVideoMode, styleEl };
  }
  function removeCustomTheme() {
  }
  window.removeCustomTheme = removeCustomTheme;
  window.applyFixtureTheme = applyTheme;
})();
EOF

cat > "$FTEST/engine/studio.js" <<'EOF'
window.__AGY_LAZY_STUDIO__ = function(ctx) {
  const html = `
    <button id="agy-mode-image" type="button">Ảnh tĩnh</button>
    <button id="agy-mode-video" type="button" style="padding: 4px 10px;">Video động</button>
    <label>Chọn Ảnh / Video<input id="agy-wp-upload" type="file" accept="image/*,video/mp4,video/webm,video/quicktime,video/*" /></label>
  `;
  function renderThemePanels(container) {
    const slider = container.querySelector('#agy-dim-slider');
    function reset() {
      localStorage.removeItem(STORAGE_DIMMING);
    }
    return reset;
  }
  return renderThemePanels;
};
EOF

if python3 -B - "$FPATCH" "$FTEST/engine/core.js" <<'PY'
import importlib.util
from pathlib import Path
import sys
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("patch", sys.argv[1])
patch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(patch)
fixture = Path(sys.argv[2]).read_text()


class PatchSafety(unittest.TestCase):
    def test_cdp_rejects_unknown_filter_and_symlinks(self):
        src = self.root / "src"
        src.mkdir()
        path = src / "cdp.rs"
        path.write_text("pub fn filter_antigravity_pages() {}")
        with self.assertRaisesRegex(RuntimeError, "Unsupported Furina"):
            patch.patch_cdp(self.root)
        self.assertEqual(path.read_text(), "pub fn filter_antigravity_pages() {}")
        path.unlink()
        path.symlink_to(self.custom)
        with self.assertRaisesRegex(RuntimeError, "symlink"):
            patch.patch_cdp(self.root)

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.themes = self.root / "themes" / "themes.json"
        self.custom = self.root / "custom.json"
        self.core = self.root / "engine" / "core.js"
        self.themes.parent.mkdir()
        self.core.parent.mkdir()

    def test_nonfinite_json(self):
        for path in (self.themes, self.custom):
            for token in ("NaN", "Infinity", "-Infinity", "1e999"):
                with self.subTest(path=path, token=token):
                    self.themes.write_text("{}")
                    self.custom.write_text("{}")
                    path.write_text('{"theme":{"value":' + token + '}}')
                    original = self.themes.read_bytes()
                    with self.assertRaises(ValueError):
                        patch.patch_themes_json(self.root, self.custom)
                    self.assertEqual(self.themes.read_bytes(), original)

    def test_theme_symlinks(self):
        self.themes.write_text("{}")
        self.custom.symlink_to(self.themes)
        with self.assertRaisesRegex(RuntimeError, "symlink"):
            patch.patch_themes_json(self.root, self.custom)
        self.themes.unlink()
        self.themes.symlink_to(self.root / "missing")
        with self.assertRaisesRegex(RuntimeError, "symlink"):
            patch.patch_themes_json(self.root)

    def test_asset_symlink(self):
        outside = self.root / "outside"
        outside.mkdir()
        (outside / "keep.mp4").touch()
        (self.root / "image.png").touch()
        (self.themes.parent / "assets").symlink_to(outside)
        with self.assertRaisesRegex(RuntimeError, "symlink"):
            patch.copy_custom_assets(self.root, self.root)
        with self.assertRaisesRegex(RuntimeError, "symlink"):
            patch.remove_video_assets(self.root)
        self.assertEqual(list(outside.iterdir()), [outside / "keep.mp4"])

    def test_core_anchors(self):
        for source, message in (
            (fixture + "    /* agy companion rig start */", "Unterminated agy companion rig block"),
            (fixture.replace("removeCustomTheme", "other"), "Could not locate removeCustomTheme"),
        ):
            with self.subTest(message=message):
                self.core.write_text(source)
                with self.assertRaisesRegex(RuntimeError, message):
                    patch.patch_core_js(self.root)
                self.assertEqual(self.core.read_text(), source)

    def test_marker_suffix(self):
        block = "    /* agy crow rig start */    /* agy crow rig end */"
        self.core.write_text(fixture + block + "window.keep = true;")
        patch.patch_core_js(self.root)
        self.assertTrue(self.core.read_text().endswith("window.keep = true;"))

    def test_invalid_js(self):
        self.core.write_text(fixture)
        with self.assertRaisesRegex(RuntimeError, "SyntaxError"):
            patch.atomic_write_text(self.core, "const broken = ;", validate=patch.node_check)
        self.assertEqual(self.core.read_text(), fixture)
        self.assertEqual(list(self.core.parent.glob(".*.tmp.*")), [])


import io
buf = io.StringIO()
res = unittest.main(argv=[sys.argv[0]], exit=False, testRunner=unittest.TextTestRunner(stream=buf, verbosity=1)).result
if not res.wasSuccessful():
    sys.stderr.write(buf.getvalue())
    sys.exit(1)
PY
then
  ok "patch-no-video: isolated JSON, symlink, anchor and atomic write checks"
else
  fail "patch-no-video: isolated safety checks"
fi

python3 "$FPATCH" --dir "$FTEST" \
  --custom-themes "$REPO_ROOT/config/custom-themes.json" \
  --custom-assets "$REPO_ROOT/assets" >/dev/null
if (
  cd "$FTEST" &&
  sed 's|Path::new("/proc")|Path::new("proc")|' src/cdp.rs > filter.rs &&
  rustc --edition=2021 --test filter.rs -o filter-tests &&
  ./filter-tests
); then
  ok "Furina CDP: verified HTTP UI, dev server rejection, PID reuse and legacy targets"
else
  fail "Furina CDP: HTTP target filter"
fi
[ ! -e "$FTEST/themes/assets/wallpapergeminichan.mp4" ] && [ -f "$FTEST/themes/assets/wallpapergeminichan-poster.webp" ] \
  && ok "patch-no-video: removes mp4 while keeping webp" || fail "patch-no-video: asset cleanup"
[ -f "$FTEST/themes/assets/1-liz.webp" ] && ok "patch-no-video: copies custom 1-liz.webp asset" || fail "patch-no-video: custom asset copy"
[ -f "$FTEST/themes/assets/1-liz-ornament.svg" ] && [ -f "$FTEST/themes/assets/1-liz-corner.svg" ] \
  && ok "patch-no-video: copies custom 1-liz SVG ornaments" || fail "patch-no-video: custom svg copy"
assert_eq "1-Liz" "$(jq -r 'keys_unsorted[0]' "$FTEST/themes/themes.json")" "patch-no-video: prepends 1-Liz as first preset"
assert_eq "true" "$(jq -r '.["1-Liz"].isOrnament' "$FTEST/themes/themes.json")" "patch-no-video: 1-Liz enables isOrnament"
assert_eq "false" "$(jq -r '.["1-Liz"] | has("extraCssFile")' "$FTEST/themes/themes.json")" "patch-no-video: resolves extraCssFile"
jq -e '.["1-Liz"].extraCss | length > 100' "$FTEST/themes/themes.json" >/dev/null \
  && ok "patch-no-video: inlines extraCss into themes.json" || fail "patch-no-video: extraCss inline"
if python3 -B - "$FTEST/themes/themes.json" "$REPO_ROOT" "$TMP_ROOT" <<'PY'
import importlib.util
import json
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

root = Path(sys.argv[2])
spec = importlib.util.spec_from_file_location("patch", root / "scripts/patch-furina-no-video.py")
patch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(patch)

themes = Path(sys.argv[1]).read_text(encoding="utf-8")
assert themes == json.dumps(json.loads(themes), separators=(",", ":"), ensure_ascii=False) + "\n"

css = """/* remove */
@media ( max-width: 540px ) {
  .a :hover, .b :where(i) {
    width: calc(100% - 12px);
    content: "; { }";
    background: url("a  /*keep*/ ; b");
  }
}"""
assert patch._minify_css(css) == (
    '@media (max-width:540px){.a :hover,.b :where(i){width:calc(100% - 12px);'
    'content:"; { }";background:url("a  /*keep*/ ; b")}}'
)
assert patch._minify_css("a { content: 'a  /*b*/'; }") == "a{content:'a  /*b*/'}"

assert patch._minify_css("""
    #aabbcc { color: #ffffff !important; background: #aabbccdd; }
    a > b ~ c { opacity: 0.5; margin: -0.25px 10.5px 0; }
    a:is(#aabbcc), div #ffffff { background: linear-gradient( #FfAa00, #abcdef ); }
""") == (
    "#aabbcc{color:#fff!important;background:#abcd}"
    "a>b~c{opacity:.5;margin:-.25px 10.5px 0}"
    "a:is(#aabbcc),div #ffffff{background:linear-gradient(#fa0,#abcdef)}"
)
literal = 'a{content:"( 0.5 > #ffffff !important )";background:url(icon-0.5.svg#aabbcc)}'
assert patch._minify_css(literal) == literal

assert patch._minify_css("""
    a:hover { margin : 0px 4px; padding: 0em 0rem 0vh 0vw;
        inset: 0vmin 0vmax 0ch 0ex; width: calc(0px + 4px);
        --gap : 0px; flex: 1 1 0px; flex-basis: 0px;
        left: 0%; transform: rotate(0deg); transition-delay: 0s, 0ms;
        border-width: 1.00px; opacity: 0.50; line-height: 1.20;
        animation-delay: 1000ms, 1500ms, 600ms, 150ms, 125ms; }
""") == (
    "a:hover{margin:0 4px;padding:0 0 0 0;inset:0 0 0 0;width:calc(0px + 4px);"
    "--gap:0px;flex:1 1 0px;flex-basis:0px;left:0%;transform:rotate(0deg);"
    "transition-delay:0s,0ms;border-width:1px;opacity:.5;line-height:1.2;"
    "animation-delay:1s,1.5s,.6s,.15s,125ms}"
)
for value in ("MIN(0px,1em)", "max(0px,1em)", "clamp(0px,1em,2em)"):
    rule = f"a{{width:{value}}}"
    assert patch._minify_css(rule) == rule
literal = 'a{--delay:1500ms;content:"0px 1.00 600ms";background:url("0px 1.00 600ms")}'
assert patch._minify_css(literal) == literal

from unittest.mock import patch as mock_patch

target = Path(sys.argv[3]) / "short-write.txt"
write = patch.os.write
with mock_patch.object(patch.os, "write", lambda fd, data: write(fd, data[:3])):
    patch.atomic_write_text(str(target), "ab🌊cd")
assert target.read_text(encoding="utf-8") == "ab🌊cd"

theme_dir = Path(sys.argv[3]) / "cache-test" / "themes"
theme_dir.mkdir(parents=True)
(theme_dir / "shared.webp").write_bytes(b"shared")
for name in ("extra.css", "composer.css"):
    (theme_dir / name).write_text('a{background:url("shared.webp")}')
(theme_dir / "themes.json").write_text(json.dumps({
    "test": {"extraCssFile": "extra.css", "composerCssFile": "composer.css"}
}))
with mock_patch.object(patch.base64, "b64encode", wraps=patch.base64.b64encode) as encode:
    patch.patch_themes_json(str(theme_dir.parent))
    encode.assert_called_once_with(b"shared")

raw = b"""<svg   >
    <!-- remove -->
    <path   id = "a  b"   d  = 'M0  1' />
</svg>"""
compact = patch._compact_svg_bytes(raw)
assert len(compact) < len(raw)
assert compact == b"""<svg><path id="a  b" d='M0  1'/></svg>"""
ET.fromstring(compact)
sensitive = b'<svg><text><tspan>A</tspan>  <tspan>B</tspan></text></svg>'
assert patch._compact_svg_bytes(sensitive) == sensitive
try:
    patch._compact_svg_bytes(b"<svg><path></svg>")
except ET.ParseError:
    pass
else:
    raise AssertionError("Malformed XML accepted")

fixture = Path(sys.argv[3]) / "guard.css"
for rule in (".a:has(b) {}", "a { backdrop-filter: blur(3px); }",
             "a { transition: all 1s; }", "a { transition: filter 1s; }",
             "a { transition-property: opacity, filter; }"):
    fixture.write_text(rule)
    try:
        patch._load_safe_extra_css(fixture)
    except RuntimeError as error:
        assert "Forbidden" in str(error)
    else:
        raise AssertionError(rule)
PY
then
  ok "patch-no-video: CSS and SVG compaction and CSS guardrails"
else
  fail "patch-no-video: CSS and SVG compaction and CSS guardrails"
fi
if python3 -B - "$FTEST/themes/themes.json" "$REPO_ROOT" <<'PY'
import base64
import importlib.util
import json
from pathlib import Path
import re
import sys

root = Path(sys.argv[2])
spec = importlib.util.spec_from_file_location("patch", root / "scripts/patch-furina-no-video.py")
patch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(patch)
themes = json.loads(Path(sys.argv[1]).read_text())
liz = themes["1-Liz"]
assert liz["sidebarBlur"] == liz["headerBlur"] == "0px"
for preset, assets in {
    "Itachi": "rim.svg amaterasu.svg mangekyo.svg crow-rig.webp susanoo-aura.svg susanoo.webp",
    "1-Liz": "wave.svg tiara.svg lids.svg crest.svg mascot.webp",
}.items():
    for field, suffix in (("extraCss", "extra"), ("composerCss", "composer")):
        source = root / "assets" / f"{preset.lower()}-{suffix}.css"
        raw_css = source.read_text()
        actual = themes[preset][field]
        names = re.findall(r'url\("([\w.-]+\.(?:webp|svg))"\)', raw_css)
        required = ["greeting.svg"] if suffix == "extra" else assets.split()
        for name in required:
            assert names.count(f"{preset.lower()}-{name}") == 1, name
        baseline = raw_css
        for name in set(names):
            raw = (source.parent / name).read_bytes()
            subtype = "svg+xml" if name.endswith(".svg") else "webp"
            expected = patch._compact_svg_bytes(raw) if name.endswith(".svg") else raw
            prefix = f'url("data:image/{subtype};base64,'
            url = prefix + base64.b64encode(expected).decode() + '")'
            assert actual.count(url) == names.count(name), (preset, field, name)
            original = prefix + base64.b64encode(raw).decode() + '")'
            baseline = baseline.replace(f'url("{name}")', original)
        assert len(actual.encode()) < len(baseline.encode()), (preset, field)
PY
then
  ok "patch-no-video: both themes shrink each CSS field with compact SVGs and exact WebPs"
else
  fail "patch-no-video: theme CSS size or inlined assets"
fi
assert_eq "" "$(jq -r '.["1-Liz"].wallpaperVideo' "$FTEST/themes/themes.json")" "patch-no-video: 1-Liz has empty wallpaperVideo"
assert_eq "" "$(jq -r '.["Gemini-chan Live"].wallpaperVideo' "$FTEST/themes/themes.json")" "patch-no-video: clears wallpaperVideo"
assert_eq "image" "$(jq -r '.["Gemini-chan Live"].mediaType' "$FTEST/themes/themes.json")" "patch-no-video: sets mediaType=image"
grep -q "const wpMode = 'image';" "$FTEST/engine/core.js" && grep -q "const isVideoMode = false;" "$FTEST/engine/core.js" \
  && ok "patch-no-video: forces image mode in core.js" || fail "patch-no-video: core.js"
grep -q "left: 18px;" "$FTEST/engine/core.js" && grep -q "right: auto;" "$FTEST/engine/core.js" \
  && ok "patch-no-video: moves composer ornament to top-left (avoids Clawd)" || fail "patch-no-video: composer ornament pos"
grep -q '\${mainTheme\.extraCss' "$FTEST/engine/core.js" \
  && ok "patch-no-video: injects extraCss hook in core.js" || fail "patch-no-video: extraCss hook"
grep -q 'id="agy-mode-video" type="button" style="display: none;' "$FTEST/engine/studio.js" \
  && grep -q 'accept="image/\*"' "$FTEST/engine/studio.js" \
  && grep -q "atmosphereMode.id = 'agy-atmosphere-mode'" "$FTEST/engine/studio.js" \
  && ok "patch-no-video: hides video button and restricts upload in studio.js" || fail "patch-no-video: studio.js"

# Test the generated hook with Furina's hidden reveal sibling, independent of the bubble rig.
if node - "$FTEST/engine/core.js" "$FTEST/engine/studio.js" <<'JS'
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const document = new EventTarget();
const store = new Map();
const localStorage = {getItem:key => store.get(key), setItem:(key,value) => store.set(key,value),
  removeItem:key => store.delete(key)};
document.defaultView = {localStorage};
const shell = new EventTarget();
shell.ownerDocument = document;
const scenes = new Set();
shell.append = node => scenes.add(node);
document.getElementById = id => id === 'agy-live-bg-layer' ? {parentElement: shell} : [...scenes][0];
document.createElement = () => Object.assign(new EventTarget(), {
  dataset: {}, style: {}, add() {}, append(child) { this.child = child; }, setAttribute() {},
  toggleAttribute(name, value) { this[name] = value; },
  remove() { scenes.delete(this); }
});
const window = {};
vm.runInNewContext(fs.readFileSync(process.argv[2], 'utf8'), {document, window, syncTitleBarOverlay() {}});
function apply(overrides) {
  const state = {wpEnabled:true, themeName:'1-Liz', inputStyle:'minimal', ...overrides};
  return window.applyFixtureTheme(state, '', {}, {}).styleEl.textContent;
}
assert.match(apply(), /--dust:url\("data:image\/svg\+xml;base64,/);
assert.equal(scenes.size, 1);
apply({themeName:'Itachi'});
assert.equal(scenes.size, 1);
const [scene] = scenes;
assert.equal(scene.dataset.preset, 'Itachi');
assert.equal(scene.dataset.mode, 'cinematic');
scene.dataset.cue = 'send';
document.hidden = true;
document.dispatchEvent(new Event('visibilitychange'));
assert.equal(scene['data-paused'], true);
assert.equal(scene.dataset.cue, undefined);
window.removeCustomTheme();
assert.equal(scenes.size, 0);
document.hidden = false;
document.dispatchEvent(new Event('visibilitychange'));
assert.equal(scene['data-paused'], true);
// The panel and core run in separate scopes, sharing only desktop storage.
let select;
const panel = {querySelector:() => ({closest:() => ({after(label) { select = label.child; }})})};
function Option(title,value) { Object.assign(this,{title,value}); }
vm.runInNewContext(fs.readFileSync(process.argv[3], 'utf8'),
  {window, document, localStorage, Option, STORAGE_DIMMING:'dim'});
const render = window.__AGY_LAZY_STUDIO__();
apply();
render(panel);
for (const value of ['off','reactive','soft']) {
  select.value = value;
  select.dispatchEvent(new Event('change'));
  assert.equal([...scenes][0].dataset.mode, value);
  apply({themeName:'Itachi'});
  assert.equal([...scenes][0].dataset.mode, value);
}
const reset = render(panel);
assert.equal(select.value, 'soft');
reset();
apply();
assert.equal(select.value, 'cinematic');
assert.equal([...scenes][0].dataset.mode, 'cinematic');
for (const state of [{customWp:'personal.webp'}, {wpEnabled:false}, {themeName:'other'}]) {
  apply(state);
  assert.equal(scenes.size, 0);
}
JS
then
  ok "atmosphere: generated CSS, main preset, visibility, teardown and wallpaper exclusions"
else
  fail "atmosphere: generated theme lifecycle"
fi

# Exercise the generated applyTheme hook itself, including reapplication mid-wingbeat.
if node - "$FTEST/engine/core.js" <<'JS'
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const live = {observers: new Set(), timers: new Set(), listeners: new Set(), rigs: new Set(), flames: new Set()};
class Observer {
  constructor(callback) { this.notify = callback; }
  observe() { live.observers.add(this); }
  disconnect() { live.observers.delete(this); }
}
const composer = {dataset:{}, querySelector() { return [...live.flames][0]; }, append(el) { live.flames.add(el); }};
const host = {closest() { return composer; }, dataset: {animation:'typing'}, append(...nodes) { nodes.forEach(el => { el.parentNode = this; live.rigs.add(el); }); }};
const context = {
  window: {}, syncTitleBarOverlay() {}, MutationObserver: Observer,
  setTimeout(fn, delay) { fn.delay = delay; live.timers.add(fn); return fn; },
  clearTimeout(fn) { live.timers.delete(fn); },
  matchMedia() { return context.media = {matches:true,
    addEventListener(_, fn) { this.change = fn; live.listeners.add(fn); },
    removeEventListener(_, fn) { live.listeners.delete(fn); }
  }; },
  document: {
    hidden: false,
    registrations: new Map(),
    contains(el) { return el === host; },
    querySelectorAll() { return [host]; },
    createElement() {
      return {
        dataset:{}, children:[],
        registrations: new Map(),
        addEventListener(type, fn) {
          this[type] = fn;
          const registration = {type, fn};
          this.registrations.set(type, registration);
          live.listeners.add(registration);
        },
        removeEventListener(type, fn) {
          assert.equal(this[type], fn);
          delete this[type];
          assert.ok(live.listeners.delete(this.registrations.get(type)));
          this.registrations.delete(type);
        },
        append(...nodes) { this.children.push(...nodes); nodes.forEach(n => { n.parent = this; }); },
        setAttribute() {},
        remove() {
          live.rigs.delete(this); live.flames.delete(this);
          if (this.parent) this.parent.children = this.parent.children.filter(n => n !== this);
        }
      };
    },
    addEventListener(type, fn, options) {
      if (type === 'input') {
        assert.equal(options?.capture, true);
        assert.equal(options?.passive, true);
      }
      if (!this.registrations.has(type)) this.registrations.set(type, new Map());
      const listeners = this.registrations.get(type);
      if (listeners.has(fn)) return;
      const registration = {type, fn};
      listeners.set(fn, registration);
      live.listeners.add(registration);
    },
    removeEventListener(type, fn, options) {
      if (type === 'input') assert.equal(options, true);
      const listeners = this.registrations.get(type);
      assert.ok(live.listeners.delete(listeners?.get(fn)));
      listeners.delete(fn);
      if (!listeners.size) this.registrations.delete(type);
    },
    dispatchEvent(event) {
      for (const fn of this.registrations.get(event.type)?.keys() || []) fn.call(this, event);
    },
    keydown(event) { this.dispatchEvent({...event, type:'keydown'}); },
    click(event) { this.dispatchEvent({...event, type:'click'}); },
    input(event) { this.dispatchEvent({...event, type:'input'}); }
  }
};
vm.runInNewContext(fs.readFileSync(process.argv[2], 'utf8'), context);
for (const [idx, [bubbleName,inputStyle,count]] of [
  ['Itachi','sync',1], ['Itachi','sync',1], ['1-Liz','sync',0],
  ['Itachi','sync',1], ['Itachi','minimal',0]
].entries()) {
  context.window.applyFixtureTheme({bubbleName,inputStyle}, '', {}, {});
  assert.equal(composer.dataset.bunshin, undefined);
  assert.equal(composer.dataset.susanoo, undefined);
  if (bubbleName === '1-Liz') {
    const find = name => [...live.rigs].find(el => el.className === 'liz-' + name);
    const hit = find('cat-hit');
    let stopped = 0;
    const event = {button:0, isPrimary:true, clientX:10, clientY:10, stopPropagation() { stopped += 1; }};
    const fire = delay => {
      const timers = [...live.timers].filter(fn => fn.delay === delay);
      assert.equal(timers.length, 1);
      live.timers.delete(timers[0]);
      timers[0]();
    };
    assert.equal(live.observers.size, 1);
    assert.equal(live.flames.size, 1);
    assert.equal(live.rigs.size, 2);
    stopped = 0;
    hit.click(event);
    assert.ok(stopped > 0, 'liz click must call stopPropagation');
    for (const target of [null, {}, {nodeType:3}, context.document]) {
      assert.doesNotThrow(() => context.document.input({target}));
    }
    const first = find('glint');
    assert.ok(first);
    hit.click(event);
    assert.ok(find('glint') && !live.rigs.has(first));
    fire(1100);
    assert.ok(!find('glint'));
    stopped = 0;
    hit.dblclick(event);
    assert.ok(stopped > 0, 'liz dblclick must call stopPropagation');
    assert.equal(composer.dataset.encore, '1');
    const encore = find('encore');
    hit.click({...event, detail:3});
    assert.equal(find('encore'), encore);
    assert.ok(!find('glint'));
    hit.dblclick(event);
    assert.ok(find('encore') && !live.rigs.has(encore));
    fire(1500);
    assert.ok(!find('encore') && !composer.dataset.encore);
    for (const cancel of ['pointerup','pointermove','pointercancel','pointerleave']) {
      stopped = 0;
      hit.pointerdown(event);
      assert.ok(stopped > 0, 'liz pointerdown must call stopPropagation');
      fire(110);
      assert.ok(find('charge'));
      hit[cancel]({...event,clientX:19});
      assert.ok(!find('charge') && ![...live.timers].some(fn => fn.delay === 450));
    }
    for (const leave of ['pointerleave', 'pointercancel']) {
      for (const action of ['drag', 'hold']) {
        hit.pointerdown(event);
        if (action === 'drag') hit.pointermove({...event, clientX:19});
        else fire(450);
        hit[leave](event);
        hit.click({...event, detail:1});
        assert.ok(find('glint'), action + ' followed by ' + leave);
        fire(1100);
      }
    }
    const finale = () => {
      hit.pointerdown(event);
      fire(110);
      fire(450);
      hit.pointerup(event);
      hit.click(event);
      assert.ok(find('finale') && !find('charge') && !find('glint'));
      assert.equal(composer.dataset.finale, '1');
    };
    finale();
    fire(2200);
    assert.ok(!find('finale') && !composer.dataset.finale);
    finale();
    hit.dblclick(event);
    assert.ok(find('encore') && !find('finale') && !composer.dataset.finale);
    assert.equal(live.timers.size, 1);
    continue;
  }
  assert.ok(!composer.dataset.encore && !composer.dataset.finale);
  let midSusanoo = false;
  if (count) {
    const find = name => [...live.rigs].find(el => el.className === name);
    const hit = find('itachi-crow-hit');
    let stopped = 0;
    const event = {stopPropagation() { stopped += 1; }};
    const flame = [...live.flames][0];
    assert.equal(flame.dataset.flame, host.dataset.animation === 'typing' ? 'stoke' : 'off');
    assert.deepEqual(flame.children.map(n => n.className), ['ash-base']);
    assert.equal(live.rigs.size, 3);
    if (host.dataset.animation === 'idle') {
      const blink = [...live.timers].find(fn => fn.delay >= 3600);
      live.timers.delete(blink);
      blink();
      assert.equal(find('itachi-crow').dataset.blink, '1');
    }
    stopped = 0;
    hit.click(event);
    assert.ok(stopped > 0, 'itachi click must call stopPropagation');
    assert.equal(find('itachi-mangekyo').dataset.active, '1');
    assert.equal(find('itachi-bunshin'), undefined);
    hit.click(event);
    assert.equal(find('itachi-mangekyo').dataset.active, undefined);
    assert.equal(find('itachi-crow').dataset.cast, undefined);
    assert.ok(![...live.timers].some(fn => fn.delay === 1200));
    const burst = find('itachi-bunshin');
    stopped = 0;
    hit.dblclick(event);
    assert.ok(stopped > 0, 'itachi dblclick must call stopPropagation');
    assert.equal(find('itachi-bunshin'), burst);
    assert.equal(burst.children.filter(n => n.className === 'bunshin-clone').length, 5);
    assert.equal(burst.children.filter(n => n.className === 'bunshin-feather').length, 6);
    hit.dblclick(event);
    assert.ok(!live.rigs.has(burst));
    assert.equal(composer.dataset.bunshin, '1');
    assert.equal(live.timers.size, host.dataset.animation === 'idle' ? 5 : 4);
    const release = [...live.timers].find(fn => fn.delay === 850);
    live.timers.delete(release);
    release();
    assert.equal(composer.dataset.bunshin, undefined);
    assert.ok(find('itachi-bunshin'));
    const finish = [...live.timers].find(fn => fn.delay === 1500);
    live.timers.delete(finish);
    finish();
    assert.equal(find('itachi-bunshin'), undefined);
    assert.equal(find('itachi-crow').dataset.bunshin, undefined);
    assert.deepEqual(flame.children.map(n => n.className), ['ash-base', 'ash-surge']);
    const decay = [...live.timers].find(fn => fn.delay === 2050);
    live.timers.delete(decay);
    decay();
    assert.deepEqual(flame.children.map(n => n.className), ['ash-base']);

    // Short press (<450ms): enters charge after 110ms, cancels cleanly on pointerup.
    stopped = 0;
    hit.pointerdown(event);
    assert.ok(stopped > 0, 'itachi pointerdown must call stopPropagation');
    const chargeDelay = [...live.timers].filter(fn => fn.delay === 110).at(-1);
    live.timers.delete(chargeDelay);
    chargeDelay();
    assert.equal(find('itachi-crow').dataset.charge, '1');
    assert.ok(find('itachi-charge'));
    hit.pointerup(event);
    assert.equal(find('itachi-crow').dataset.charge, undefined);
    assert.equal(find('itachi-charge'), undefined);
    assert.equal(find('itachi-susanoo'), undefined);
    assert.ok(![...live.timers].some(fn => fn.delay === 450));

    // Long press (>=450ms): awakens Susanoo, suppresses trailing click, and cleans up.
    const triggerLongPress = () => {
      hit.pointerdown(event);
      const hold = [...live.timers].find(fn => fn.delay === 450);
      live.timers.delete(hold);
      hold();
    };
    triggerLongPress();
    assert.equal(find('itachi-crow').dataset.charge, undefined);
    assert.equal(find('itachi-charge'), undefined);
    assert.equal(find('itachi-crow').dataset.susanoo, '1');
    assert.equal(find('itachi-mangekyo').dataset.susanoo, '1');
    assert.equal(composer.dataset.susanoo, '1');
    const susanoo = find('itachi-susanoo');
    assert.ok(susanoo);
    assert.equal(susanoo.children.find(n => n.className === 'susanoo-flames').children.length, 3);
    hit.pointerup(event);
    hit.click(event);
    assert.equal(find('itachi-mangekyo').dataset.active, undefined);
    assert.equal(find('itachi-susanoo'), susanoo);
    const releaseSusanoo = [...live.timers].find(fn => fn.delay === 1400);
    live.timers.delete(releaseSusanoo);
    releaseSusanoo();
    assert.equal(composer.dataset.susanoo, undefined);
    assert.ok(find('itachi-susanoo'));
    const finishSusanoo = [...live.timers].find(fn => fn.delay === 2250);
    live.timers.delete(finishSusanoo);
    finishSusanoo();
    assert.equal(find('itachi-susanoo'), undefined);
    assert.equal(find('itachi-crow').dataset.susanoo, undefined);
    assert.equal(find('itachi-mangekyo').dataset.susanoo, undefined);

    // Double-click cancels active Susanoo cleanly.
    triggerLongPress();
    hit.pointerup(event);
    hit.click(event);
    hit.dblclick(event);
    assert.equal(find('itachi-susanoo'), undefined);
    assert.equal(composer.dataset.susanoo, undefined);
    assert.ok(find('itachi-bunshin'));

    if (idx === 3) {
      triggerLongPress();
      hit.pointerup(event);
      midSusanoo = true;
    }
  }
  const expectedTimers = midSusanoo
    ? (host.dataset.animation === 'idle' ? 4 : 3)
    : (host.dataset.animation === 'idle' ? 5 : 4);
  for (const [key, resources] of Object.entries(live)) {
    const expected = {rigs: 4, timers: expectedTimers, listeners: 13}[key] || 1;
    assert.equal(resources.size, count * expected);
  }
  host.dataset.animation = 'idle';
}
for (const mode of ['minimal','remove','motion']) {
  for (let repeat = 0; repeat < 2; repeat++) {
    context.window.applyFixtureTheme({bubbleName:'1-Liz'}, '', {}, {});
    const hit = [...live.rigs].find(el => el.className === 'liz-cat-hit');
    hit.dblclick({stopPropagation() {}});
    hit.pointerdown({button:0,stopPropagation() {}});
  }
  if (mode === 'motion') {
    context.media.matches = false;
    context.media.change();
    const hit = [...live.rigs].find(el => el.className === 'liz-cat-hit');
    hit.click({stopPropagation() {}});
    hit.pointerdown({button:0,stopPropagation() {}});
    assert.equal(live.timers.size, 0);
    assert.equal(live.rigs.size, 2);
    assert.deepEqual(composer.dataset, {});
  }
  if (mode === 'minimal') context.window.applyFixtureTheme({bubbleName:'1-Liz',inputStyle:mode}, '', {}, {});
  else context.window.removeCustomTheme();
  for (const [key, resources] of Object.entries(live)) assert.equal(resources.size, 0, key);
  assert.deepEqual(composer.dataset, {});
}
// These events omit preventDefault and stopPropagation so interception fails the test.
const field = {
  value:'  ', matches(selector) { return selector === 'textarea'; },
  closest(selector) { return selector === '.surface-composer' ? composer : this; }
};
let editorQueries = 0;
composer.querySelectorAll = () => {
  editorQueries++;
  return [field];
};
const submit = {closest() { return {closest() { return composer; }}; }};
const enter = (options = {}) => context.document.keydown({target:field, key:'Enter', ...options});
const clickSend = (options = {}) => context.document.click({target:submit, ...options});
function assertNoEditorQuery(options) {
  const before = editorQueries;
  clickSend(options);
  assert.equal(editorQueries, before);
}
function pose(animation) {
  host.dataset.animation = animation;
  for (const observer of live.observers) observer.notify([{type:'attributes', target:host}]);
}

const setHidden = hidden => {
  context.document.hidden = hidden;
  context.document.dispatchEvent({type:'visibilitychange'});
};
const fire = delay => {
  const timer = [...live.timers].find(fn => fn.delay === delay);
  assert.ok(live.timers.delete(timer), 'expected timer at ' + delay + 'ms');
  timer();
};

{
  pose('idle');
  context.window.applyFixtureTheme({bubbleName:'1-Liz'}, '', {}, {});
  const find = name => [...live.rigs].find(el => el.className === 'liz-' + name);
  const hit = find('cat-hit');
  const cat = find('cat');
  const event = {button:0, pointerId:1, stopPropagation() {}};
  let pulses = 0, cancellations = 0, rewinds = 0;
  composer.animate = () => {
    pulses++;
    return {
      playState:'running',
      set currentTime(t) { assert.equal(t, 0); rewinds++; },
      cancel() { cancellations++; }
    };
  };
  field.value = 'Xin chào';
  const checkIdle = () => {
    assert.equal(live.timers.size, 1);
    const [timer] = live.timers;
    assert.ok(timer.delay >= 3200 && timer.delay < 6300);
  };
  const checkPaused = () => {
    assert.equal(live.timers.size, 0);
    assert.deepEqual(composer.dataset, {});
    assert.deepEqual([...live.rigs], [hit, cat]);
    assert.equal(live.flames.size, 1);
    assert.equal(cat.dataset.effect, undefined);
    assert.equal(cat.dataset.charge, undefined);
  };
  checkIdle();
  for (let i = 0; i < 100; i++) context.document.input({target:field});
  assert.equal(rewinds, 99);
  assert.equal(pulses, 1);
  assert.equal(cancellations, 0);
  setHidden(true);
  assert.equal(cancellations, 1);
  checkPaused();
  for (const action of [
    () => context.document.input({target:field}),
    () => hit.click(event), () => hit.dblclick(event),
    () => hit.pointerdown(event), () => enter(), clickSend
  ]) {
    action();
    checkPaused();
    assert.equal(pulses, 1);
  }
  setHidden(false);
  checkIdle();
  for (const effect of ['glint', 'encore', 'charge', 'finale', 'send']) {
    if (effect === 'glint') hit.click(event);
    else if (effect === 'encore') hit.dblclick(event);
    else if (effect === 'send') enter();
    else {
      hit.pointerdown(event);
      fire(110);
      if (effect === 'finale') fire(450);
    }
    if (effect === 'send') assert.equal(composer.dataset.send, '1');
    else assert.ok(find(effect), effect);
    setHidden(true);
    checkPaused();
    setHidden(false);
    checkIdle();
  }
  context.window.removeCustomTheme();
  for (const [key, resources] of Object.entries(live)) assert.equal(resources.size, 0, key);
  delete composer.animate;
}

{
  pose('idle');
  context.window.applyFixtureTheme({bubbleName:'Itachi'}, '', {}, {});
  const find = name => [...live.rigs].find(el => el.className === 'itachi-' + name);
  const hit = find('crow-hit');
  const rig = find('crow');
  const mangekyo = find('mangekyo');
  const flame = [...live.flames][0];
  const event = {button:0, stopPropagation() {}};
  const checkIdleTimers = () => {
    assert.equal(live.timers.size, 2);
    const delays = [...live.timers].map(fn => fn.delay);
    assert.ok(delays.includes(32), 'idle breath timer');
    assert.ok(delays.some(delay => delay >= 3600 && delay < 7000), 'idle blink timer');
  };
  const checkPaused = () => {
    assert.equal(live.timers.size, 0);
    assert.equal(live.rigs.size, 3);
    assert.equal(live.flames.size, 1);
    assert.deepEqual(flame.children.map(node => node.className), ['ash-base']);
    assert.deepEqual(composer.dataset, {});
    assert.deepEqual(rig.dataset, {pose:'idle'});
    assert.deepEqual(mangekyo.dataset, {});
  };

  checkIdleTimers();
  fire(32);
  hit.dblclick(event);
  hit.click(event);
  hit.pointerdown(event);
  fire(110);
  fire([...live.timers].find(fn => fn.delay >= 3600).delay);
  assert.equal(rig.dataset.beat, 'inhale');
  assert.equal(rig.dataset.blink, '1');
  assert.ok(find('bunshin') && find('charge'));
  assert.equal(mangekyo.dataset.active, '1');
  assert.equal(rig.dataset.cast, '1');
  setHidden(true);
  checkPaused();
  setHidden(false);
  checkIdleTimers();

  hit.pointerdown(event);
  fire(450);
  assert.ok(find('susanoo'));
  setHidden(true);
  checkPaused();
  hit.pointerdown(event);
  hit.click(event);
  hit.dblclick(event);
  field.value = 'Xin chào';
  enter();
  clickSend();
  pose('thinking');
  assert.equal(flame.dataset.flame, 'smolder');
  pose('happy');
  assert.equal(rig.dataset.pose, 'happy');
  assert.equal(rig.dataset.plume, undefined);
  pose('idle');
  checkPaused();
  setHidden(false);
  checkIdleTimers();

  enter();
  pose('thinking');
  pose('happy');
  assert.ok(composer.dataset.send && find('done'));
  pose('idle');
  setHidden(true);
  checkPaused();
  setHidden(false);
  checkIdleTimers();
  context.window.removeCustomTheme();
  for (const [key, resources] of Object.entries(live)) assert.equal(resources.size, 0, key);
}

for (const [bubbleName, prefix, duration] of [['1-Liz','liz',440], ['Itachi','itachi',420]]) {
  const send = () => [...live.flames].find(el => el.className === prefix+'-send');
  const done = () => [...live.rigs].find(el => el.className === prefix+'-done');
  const expire = delay => {
    const timers = [...live.timers].filter(fn => fn.delay === delay);
    assert.equal(timers.length, 1);
    live.timers.delete(timers[0]);
    timers[0]();
  };
  for (const teardown of ['motion','minimal','switch','remove']) {
    host.dataset.animation = 'idle';
    context.window.applyFixtureTheme({bubbleName}, '', {}, {});
    field.value = '  ';
    enter();
    clickSend();
    field.value = 'Xin chào';
    for (const option of ['shiftKey','ctrlKey','metaKey','altKey','repeat','isComposing']) enter({[option]:true});
    enter({keyCode:229});
    enter({key:'Tab'});
    enter({target:null});
    assertNoEditorQuery({button:2});
    context.document.hidden = true;
    enter();
    assertNoEditorQuery();
    context.document.hidden = false;
    assert.ok(!send() && !composer.dataset.send);
    enter();
    const original = send();
    assert.ok(original);
    assert.equal(composer.dataset.send,'1');
    assertNoEditorQuery();
    assert.equal(send(), original);
    expire(duration);
    assert.ok(!send() && !composer.dataset.send);
    clickSend();
    assert.ok(send());
    expire(duration);
    pose('happy');
    assert.ok(!done());
    for (const next of ['error', 'thinking']) {
      pose('thinking');
      pose('happy');
      assert.ok(done());
      const timer = [...live.timers].find(fn => fn.delay === 950);
      assert.ok(timer);
      pose(next);
      assert.ok(!done());
      assert.ok(!live.timers.has(timer));
    }
    pose('happy');
    assert.ok(done());
    expire(950);
    assert.ok(!done());
    const hit = [...live.rigs].find(el => el.className.endsWith('-hit'));
    hit.dblclick({button:0, stopPropagation() {}});
    pose('thinking');
    pose('happy');
    enter();
    assertNoEditorQuery();
    assert.ok(!done() && !send());
    context.window.applyFixtureTheme({bubbleName}, '', {}, {});
    pose('thinking');
    pose('happy');
    enter({target:{...field, matches:()=>false, textContent:'Viết tiếp'}});
    assert.ok(done() && send());
    if (teardown === 'motion') {
      context.media.matches = false;
      context.media.change();
      pose('thinking');
      pose('happy');
      enter();
      clickSend();
      assert.equal(live.timers.size,0);
    } else if (teardown === 'switch') {
      context.window.applyFixtureTheme({bubbleName:prefix === 'liz' ? 'Itachi' : '1-Liz'}, '', {}, {});
    } else if (teardown === 'minimal') {
      context.window.applyFixtureTheme({bubbleName, inputStyle:'minimal'}, '', {}, {});
    } else context.window.removeCustomTheme();
    assert.ok(!send() && !done() && !composer.dataset.send);
    context.window.removeCustomTheme();
    for (const [key, resources] of Object.entries(live)) assert.equal(resources.size,0,key);
  }
}

// Advance the generated hook's clock without sleeping. Each timeout gets its own
// handle, even when the same callback is scheduled more than once.
let now = 0;
context.Date = {now: () => now};
context.Math = Object.assign(Object.create(Math), {random: () => .5});
context.setTimeout = (fn, delay) => {
  const timer = {fn, delay, due:now + delay};
  live.timers.add(timer);
  return timer;
};
function advance(ms) {
  const until = now + ms;
  while (live.timers.size) {
    const [timer] = [...live.timers].sort((a,b) => a.due - b.due);
    if (timer.due > until) break;
    now = timer.due;
    live.timers.delete(timer);
    timer.fn();
  }
  now = until;
}

for (const [bubbleName, prefix] of [['1-Liz','liz'], ['Itachi','itachi']]) {
  const liz = prefix === 'liz';
  pose('idle');
  context.window.applyFixtureTheme({bubbleName}, '', {}, {});
  const find = name => [...live.rigs].find(el => el.className === prefix+'-'+name);
  const hit = find(liz ? 'cat-hit' : 'crow-hit');
  const rig = find(liz ? 'cat' : 'crow');
  const base = liz ? 2 : 3;
  const primary = {button:0, pointerId:1, isPrimary:true, clientX:0, clientY:0, stopPropagation() {}};
  const other = {...primary, pointerId:2, isPrimary:false, clientX:50};
  const idleTimers = [...live.timers];
  pose('idle');
  assert.deepEqual([...live.timers], idleTimers);
  pose('waking'); // No background timers while checking exact gesture lifetimes.
  const checkShow = (name, delays, charging = false) => {
    const rim = name && name !== 'glint';
    assert.deepEqual(composer.dataset, rim ? {[name]:'1'} : {});
    assert.equal(live.rigs.size, base + Number(!!name) + Number(charging));
    assert.equal(live.flames.size, 1);
    assert.equal(!!find('charge'), charging);
    assert.equal(rig.dataset.charge, charging ? '1' : undefined);
    if (name) assert.ok(find(name));
    if (liz) assert.equal(rig.dataset.effect, name);
    else {
      const flame = [...live.flames][0];
      assert.deepEqual(flame.children.map(el => el.className),
        name === 'bunshin' ? ['ash-base','ash-surge'] : ['ash-base']);
      assert.deepEqual(find('mangekyo').dataset, name ? {[name]:'1'} : {});
    }
    assert.deepEqual([...live.timers].map(t => t.delay).sort((a,b) => a-b), delays);
  };
  const double = liz ? 'encore' : 'bunshin';
  const long = liz ? 'finale' : 'susanoo';
  const doubleTimers = liz ? [1500] : [850,1500,2050];
  for (let step = 0; step < 20; step++) {
    switch (step % 5) {
      case 0:
        hit.click(primary);
        if (liz) checkShow('glint', [1100]);
        else {
          assert.deepEqual(rig.dataset, {pose:'waking', cast:'1'});
          assert.deepEqual(composer.dataset, {});
          assert.equal(live.rigs.size, base);
          assert.deepEqual([...live.timers].map(t => t.delay), [1200]);
        }
        break;
      case 1:
        hit.dblclick(primary);
        checkShow(double, doubleTimers);
        break;
      case 2:
        hit.pointerdown(primary);
        advance(110);
        checkShow(double, [450,...doubleTimers], true);
        hit.pointercancel(primary);
        checkShow(double, doubleTimers);
        break;
      case 3:
        hit.pointerdown(primary);
        advance(110);
        const ring = find('charge');
        hit.pointerdown(other);
        hit.pointermove(other);
        for (const type of ['pointerup','pointercancel','pointerleave']) hit[type](other);
        checkShow(double, [450,...doubleTimers], true);
        assert.equal(find('charge'), ring);
        hit.pointerup(primary);
        checkShow(double, doubleTimers);
        break;
      case 4:
        hit.pointerdown(primary);
        advance(450);
        hit.pointerup(primary);
        hit.click(primary);
        checkShow(long, liz ? [2200] : [1400,2250]);
        break;
    }
  }
  // The previous show ends while a fresh press is charging.
  advance(2000);
  hit.pointerdown(primary);
  advance(250);
  checkShow(undefined, [450], true);
  advance(200);
  hit.pointerup(primary);
  hit.click(primary);
  checkShow(long, liz ? [2200] : [1400,2250]);
  advance(2250);
  checkShow(undefined, []);
  assert.deepEqual(rig.dataset, {pose:'waking'});

  field.value = 'Xin chào';
  for (const target of [{...field, matches:undefined}, {...field, isConnected:false}, {...field, value:42}]) {
    enter({target});
  }
  assert.deepEqual(composer.dataset, {});
  for (let cycle = 0; cycle < 10; cycle++) {
    composer.animate = cycle % 2 ? () => ({cancel() {}}) : undefined;
    context.document.input({target:field});
    enter({isComposing:true});
    enter({keyCode:229});
    assert.deepEqual(composer.dataset, {});
    let lastSend, lastStarted;
    for (const state of ['idle','typing','thinking','happy','error','thinking','happy','error','sleeping','waking','idle']) {
      pose(state);
      context.document.input({target:field});
      if (cycle % 2) { clickSend(); enter(); }
      else { enter(); clickSend(); }
      assert.deepEqual(composer.dataset, {send:'1'});
      assert.equal(live.flames.size, 2);
      const send = [...live.flames].find(el => el.className === prefix+'-send');
      assert.ok(send);
      if (!lastSend || now - lastStarted >= 120) {
        assert.notEqual(send, lastSend);
        lastSend = send;
        lastStarted = now;
      } else assert.equal(send, lastSend);
      assert.equal(!!find('done'), state === 'happy');
      assert.equal(live.rigs.size, base + Number(state === 'happy'));
      const background = liz ? Number(state === 'idle') :
        ({idle:2, typing:1, happy:1, error:1, sleeping:1}[state] || 0);
      assert.equal(live.timers.size, background + 1 + Number(state === 'happy'));
      advance(40);
    }
    pose('thinking');
    pose('happy');
    advance(950);
    assert.deepEqual(composer.dataset, {});
    assert.equal(live.rigs.size, base);
    assert.equal(live.flames.size, 1);
    assert.equal(live.timers.size, 0);
    assert.deepEqual(rig.dataset, liz ? {pose:'happy'} : {pose:'happy', beat:'settle'});
  }
  delete composer.animate;
  enter();
  pose('thinking');
  pose('happy');
  hit.pointerdown(primary);
  advance(110);
  context.window.removeCustomTheme();
  assert.deepEqual(composer.dataset, {});
  for (const [key, resources] of Object.entries(live)) assert.equal(resources.size, 0, key);
}

// Separate frame ownership from host ownership so a move can preserve the host.
const doc = context.document;
doc.defaultView = context.window;
Object.assign(context.window, {
  registrations:new Map(), addEventListener:doc.addEventListener,
  removeEventListener:doc.removeEventListener, dispatchEvent:doc.dispatchEvent
});
for (const [bubbleName, rootName, stageName] of [
  ['1-Liz','liz-cat','liz-stage'], ['Itachi','itachi-crow','itachi-amaterasu']
]) {
  const liz = bubbleName === '1-Liz';
  const charge = liz ? 'liz-charge' : 'itachi-charge';
  let traversals = 0;
  const frame = () => ({
    dataset:{}, isConnected:true,
    append(node) { node.parentNode = this; live.flames.add(node); },
    querySelector() { return [...live.flames].find(n => n.parentNode === this && n.className === stageName); }
  });
  const perch = parentNode => ({
    parentNode, nodeType:1, className:'ag-cs-crab', isConnected:true, dataset:{animation:'waking'},
    append:host.append, matches:s => s === '.ag-cs-crab',
    closest(s) { traversals++; return s === '.surface-composer' ? this.parentNode : null; }
  });
  const first = frame(), second = frame(), third = frame();
  const a = perch(first), b = perch(second);
  doc.contains = node => { traversals++; return node.isConnected; };
  doc.querySelectorAll = () => { traversals++; return [a,b]; };
  const find = (parent, name) => [...live.rigs].find(n => n.parentNode === parent && n.className === name);
  const hit = parent => find(parent, rootName+'-hit');
  const press = parent => hit(parent).pointerdown({button:0, pointerId:1, stopPropagation() {}});
  const notify = (...records) => {
    for (const observer of live.observers) observer.notify(records);
  };
  context.window.applyFixtureTheme({bubbleName}, '', {}, {});
  assert.equal(context.window.registrations.get('blur')?.size, 1);
  if (liz) {
    let pulses = 0;
    first.animate = () => { pulses++; return {cancel() { pulses--; }}; };
    const target = {nodeType:3, parentElement:{isContentEditable:true, matches:() => false, closest:() => first}};
    first.isConnected = false;
    doc.input({target});
    assert.equal(pulses, 0);
    first.isConnected = true;
    doc.input({target});
    assert.equal(pulses, 1);
  }
  const base = liz ? 4 : 6;
  assert.equal(live.rigs.size, base);
  const oldHit = hit(a), otherHit = hit(b);
  press(a);
  press(b);
  advance(110);
  const ring = find(a, charge);
  assert.ok(ring && find(b, charge));
  ring.nodeType = 1;
  traversals = 0;
  notify({type:'childList', target:a, addedNodes:[ring]});
  notify({type:'childList', target:a, addedNodes:[find(a, rootName)], removedNodes:[]});
  oldHit.pointerup({pointerId:1});
  notify({type:'childList', target:a, addedNodes:[], removedNodes:[ring]});
  assert.equal(traversals, 0);
  assert.ok(!find(a, charge) && find(b, charge));

  press(a);
  advance(110);
  a.parentNode = third;
  notify({type:'childList', target:first, removedNodes:[a], addedNodes:[]},
         {type:'childList', target:third, removedNodes:[], addedNodes:[a]});
  assert.ok(hit(a) && hit(a) !== oldHit && !oldHit.registrations.size);
  assert.equal(hit(b), otherHit);
  assert.ok(!first.querySelector() && second.querySelector() && third.querySelector());
  assert.equal(live.flames.size, 2);
  assert.equal(live.rigs.size, base + 1);
  assert.ok(!find(a, charge) && find(b, charge));
  assert.deepEqual([...live.timers].map(t => t.delay), [450]);
  context.window.dispatchEvent({type:'blur'});
  assert.equal(live.timers.size, 0);
  assert.ok(!find(b, charge) && !find(b, rootName).dataset.charge);
  advance(450);
  assert.equal(live.rigs.size, base);
  assert.deepEqual(second.dataset, {});

  for (const name of [rootName, rootName+'-hit', ...(liz ? [] : ['itachi-mangekyo']), stageName]) {
    const parent = name === stageName ? third : a;
    const get = () => parent === third ? third.querySelector() : find(a, name);
    const removed = get();
    removed.remove();
    removed.parentNode = null;
    notify({type:'childList', target:parent, removedNodes:[removed], addedNodes:[]});
    assert.ok(get() && get() !== removed, name);
    assert.equal(hit(b), otherHit);
    assert.equal(live.rigs.size, base);
    assert.equal(live.flames.size, 2);
  }

  // Timers can fire before the observer delivers a removal.
  for (const delay of [0, 110]) {
    press(a);
    advance(delay);
    const detached = liz && delay ? third : a;
    detached.isConnected = false;
    advance(450);
    hit(a).dblclick({stopPropagation() {}});
    assert.equal(live.timers.size, 0);
    assert.equal(live.rigs.size, base);
    assert.deepEqual(third.dataset, {});
    detached.isConnected = true;
  }
  context.window.removeCustomTheme();
  assert.equal(context.window.registrations.size, 0);
  for (const [key, resources] of Object.entries(live)) assert.equal(resources.size, 0, key);
}
JS
then
  ok "patch-no-video: Liz and crow gestures, visibility pause, IME-safe cues and teardown"
else
  fail "patch-no-video: companion lifecycle"
fi

# Second run must be idempotent
python3 "$FPATCH" --dir "$FTEST" \
  --custom-themes "$REPO_ROOT/config/custom-themes.json" \
  --custom-assets "$REPO_ROOT/assets" >/dev/null && ok "patch-no-video: idempotent on second run" || fail "patch-no-video: idempotency"

# Simulate a prior install with the dual-theme listener already injected.
cp "$FTEST/engine/core.js" "$FTEST/core.expected.js"
python3 - "$FTEST/engine/core.js" <<'PYFIX'
from pathlib import Path
import sys

core = Path(sys.argv[1])
legacy = """
    const ornament = st.inputStyle === 'minimal' ? '' : st.bubbleName;
    if (window.__agyComposerInput?.ornament !== ornament && window.__agyComposerInput) {
      document.removeEventListener('input', window.__agyComposerInput, true);
      delete window.__agyComposerInput;
    }
    if (!window.__agyComposerInput && (ornament === 'Itachi' || ornament === '1-Liz')) {
      window.__agyComposerInput = event => {
        const frame = event.target.closest('.surface-composer');
        if (ornament === 'Itachi') {
          const angle = parseFloat(frame.style.getPropertyValue('--itachi-turn')) || 0;
          frame.style.setProperty('--itachi-turn', (angle + 120) + 'deg');
          return;
        }
        if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
      };
      window.__agyComposerInput.ornament = ornament;
      document.addEventListener('input', window.__agyComposerInput, true);
    }
"""
anchor = "    /* agy companion rig start */"
src = core.read_text().replace(anchor, legacy + anchor)
core.write_text(src)
PYFIX
if ! cmp -s "$FTEST/core.expected.js" "$FTEST/engine/core.js" &&
  python3 "$FPATCH" --dir "$FTEST" --custom-themes "$REPO_ROOT/config/custom-themes.json" \
    --custom-assets "$REPO_ROOT/assets" >/dev/null &&
  cmp -s "$FTEST/core.expected.js" "$FTEST/engine/core.js"; then
  ok "patch-no-video: migrates legacy Itachi listener to fresh-install output"
else
  fail "patch-no-video: legacy composer listener migration"
fi

if bash "$REPO_ROOT/tests/lifecycle-fixture.sh" "$REPO_ROOT" "$TMP_ROOT/lifecycle" > "$TMP_ROOT/lifecycle.log" 2>&1; then
  ok "lifecycle: failed setup recovery, legacy update, guardrail drift repair on update, offline and reverse rollback, and repeat uninstall"
else
  cat "$TMP_ROOT/lifecycle.log"
  fail "lifecycle regression"
fi

# ── 7. Status ───────────────────────────────────────────────────────────────
printf '\n=== 7. Status ===\n'
source "$REPO_ROOT/config/upstream.env"
export HOME="$TMP_ROOT/status-home" XDG_DATA_HOME="$TMP_ROOT/status-data"
export XDG_CONFIG_HOME="$TMP_ROOT/status-config" XDG_RUNTIME_DIR="$TMP_ROOT/status-runtime"
mkdir -m 0700 "$HOME" "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_RUNTIME_DIR"
init_paths
STATUS_BIN="$TMP_ROOT/status-bin"
mkdir -m 0700 "$STATUS_BIN"
cat > "$STATUS_BIN/systemctl" <<'MOCK'
#!/usr/bin/env bash
[ "$1" = --user ] || exit 1
case "$2" in
  is-system-running) echo degraded; exit 1 ;;
  is-enabled)
    if [ -n "${MOCK_MASKED:-}" ]; then echo masked; exit 1; fi
    echo enabled ;;
  show)
    case "$5" in
      ActiveState) echo active ;;
      SubState) echo running ;;
      MainPID) echo "$STATUS_PID" ;;
      NRestarts) echo 0 ;;
      FragmentPath) echo "$XDG_CONFIG_HOME/systemd/user/$3" ;;
      *) exit 1 ;;
    esac ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$STATUS_BIN/systemctl"

run_status() {
  STATUS_RC=0
  PATH="$STATUS_BIN:$PATH" STATUS_PID="$$" "$REPO_ROOT/status.sh" "$@" \
    > "$TMP_ROOT/status.out" 2> "$TMP_ROOT/status.err" || STATUS_RC=$?
}

check_status_json() {
  local expected="$1" label="$2" predicate="$3"
  run_status --json
  if [ "$STATUS_RC" = "$expected" ] &&
    jq -es --argjson rc "$expected" 'length == 1 and (.[0] |
      .schemaVersion == 1 and .exitCode == $rc and
      (.tiers | keys == ["artifacts","config","runtime","systemd"]) and
      all(.tiers[]; (.ok|type) == "boolean" and (.errors|type) == "array" and (.warnings|type) == "array") and
      ('"$predicate"'))' "$TMP_ROOT/status.out" >/dev/null; then
    ok "status: $label"
  else
    cat "$TMP_ROOT/status.out" "$TMP_ROOT/status.err" >&2
    fail "status: $label (exit $STATUS_RC)"
  fi
}

run_status --unknown-flag
if [ "$STATUS_RC" = 2 ] && grep -q 'Usage:' "$TMP_ROOT/status.err" && [ ! -s "$TMP_ROOT/status.out" ]; then
  ok "status: unknown option prints usage to stderr"
else
  fail "status: unknown option"
fi
XDG_RUNTIME_DIR="$TMP_ROOT/missing-runtime" check_status_json 1 "invalid XDG runtime directory" '.overall == "error"'
check_status_json 1 "uninstalled" '
  .installed == false and .overall == "error" and any(.remediations[]; .command == "./setup.sh")'

mkdir -p "$AGY_FURINA_CURRENT/target/release" "$AGY_PLUGIN_ROOT" "$(dirname "$AGY_STUDIO_CONFIG")"
ln -s "/proc/$$/exe" "$AGY_FURINA_CURRENT/target/release/agy-theme-daemon"
mkdir -p "$AGY_PLUGIN_DIR"
cp -a "$ETEST/rel_ok/." "$AGY_PLUGIN_DIR/"
test -f "$AGY_PLUGIN_DIR/plugin.json"
"$ACFG" --init "$AGY_STUDIO_CONFIG" >/dev/null
"$ACFG" --set-host-plugin "$AGY_HOST_CONFIG" true >/dev/null
jq -n --arg fc "$FURINA_COMMIT" --arg sv "$EOSGLYPH_VERSION" --arg dh "$HASH_C" '
  {schemaVersion:2, skipDesktop:true, previous:null, pending:null,
   active:{releaseId:"fixture", furinaCommit:$fc, studioVersion:$sv, deployedHash:$dh}}
' > "$AGY_STATE_FILE"
check_status_json 2 "healthy installation awaiting CDP" '
  .installed == true and .overall == "unverified" and
  .tiers.artifacts.ok and .tiers.systemd.ok and .tiers.config.ok and
  .tiers.runtime.verified == false and .tiers.runtime.cdp.status == "no_port_file" and
  .tiers.runtime.furinaVerify == "skipped"'
mkdir -p "$AGY_PERSIST_DATA"
for content in '{broken' '' '{}{}' '[]' dangling; do
  if [[ $content == dangling ]]; then
    ln -s missing-theme "$AGY_THEME_CONFIG"
  else
    printf '%s' "$content" > "$AGY_THEME_CONFIG"
  fi
  check_status_json 1 "invalid theme ${content:-empty}" '
    .tiers.config.ok == false and any(.remediations[];
      .tier == "config" and (.command | startswith("jq . ") and contains("theme_config.json")))'
  rm "$AGY_THEME_CONFIG"
done
mv "$AGY_FURINA_CURRENT" "$AGY_FURINA_CURRENT.saved"
ln -s missing-release "$AGY_FURINA_CURRENT"
check_status_json 1 "dangling Furina current" '
  .tiers.artifacts.ok == false and any(.remediations[]; .tier == "artifacts" and .command == "./rollback.sh")'
rm "$AGY_FURINA_CURRENT"
mv "$AGY_FURINA_CURRENT.saved" "$AGY_FURINA_CURRENT"

if PATH="$STATUS_BIN:$PATH" STATUS_PID="$$" "$REPO_ROOT/scripts/doctor.sh" --json |
  jq -e '.ok and .checks.session.systemd == "degraded" and .checks.install.ok and
    .checks.install.overall == "unverified" and .checks.install.exitCode == 2 and
    any(.hints[]; contains("--remote-debugging-port"))' >/dev/null; then
  ok "doctor accepts degraded systemd and unverified runtime"
else
  fail "doctor accepts degraded systemd and unverified runtime"
fi
MOCK_MASKED=1 check_status_json 1 "masked unit" '
  .tiers.systemd.ok == false and any(.remediations[]; .command == "systemctl --user unmask antigravity-custom-theme.service")'

# Simulate a live probe without opening a socket. Delegate all other Python calls.
export STATUS_PYTHON="$(command -v python3)"
cat > "$STATUS_BIN/python3" <<'MOCK'
#!/usr/bin/env bash
if [ "$1" = - ] && [ "$2" = "$XDG_CONFIG_HOME/Antigravity" ]; then
  echo '{"status":"alive","listen_addrs":["127.0.0.1"],"owner_pid_match":true,"insecure_bind":false,"page_targets":1}'
else
  exec "$STATUS_PYTHON" "$@"
fi
MOCK
cat > "$AGY_FURINA_CURRENT/target/release/agy-theme" <<'MOCK'
#!/usr/bin/env bash
echo "verify stdout"
echo "verify stderr" >&2
exit "${MOCK_VERIFY_RC:-0}"
MOCK
chmod +x "$STATUS_BIN/python3" "$AGY_FURINA_CURRENT/target/release/agy-theme"
check_status_json 0 "verified runtime with noisy Furina" '
  .overall == "ok" and .tiers.runtime.verified and .tiers.runtime.furinaVerify == "pass" and .remediations == []'
MOCK_VERIFY_RC=1 check_status_json 1 "failed Furina verification" '
  .overall == "error" and .tiers.runtime.ok == false and .tiers.runtime.furinaVerify == "fail"'
rm "$STATUS_BIN/python3"

jq '.pending = {txId:"tx-test"}' "$AGY_STATE_FILE" > "$TMP_ROOT/pending.json"
mv "$TMP_ROOT/pending.json" "$AGY_STATE_FILE"
jq '.glassEffect = true' "$AGY_STUDIO_CONFIG" > "$TMP_ROOT/drift.json"
mv "$TMP_ROOT/drift.json" "$AGY_STUDIO_CONFIG"
check_status_json 1 "pending transaction and guardrail drift" '
  .overall == "error" and .tiers.artifacts.ok == false and .tiers.config.ok == false and
  any(.remediations[]; .command == "./rollback.sh") and
  any(.remediations[]; .command | contains("--enforce-guardrails"))'
run_status
if [ "$STATUS_RC" = 1 ] && grep -q 'Gợi ý: ./rollback.sh' "$TMP_ROOT/status.err" &&
  grep -q 'Gợi ý: .*--enforce-guardrails' "$TMP_ROOT/status.err"; then
  ok "status: human remediation hints"
else
  fail "status: human remediation hints"
fi
printf '{"active":null,"pending":{"txId":"initial"}}' > "$AGY_STATE_FILE"
check_status_json 1 "interrupted first install" 'any(.remediations[]; .command == "./rollback.sh")'
printf '{broken' > "$AGY_STATE_FILE"
check_status_json 1 "malformed state" '.overall == "error" and (.tiers.artifacts.errors | length > 0)'

printf '\n=== 8. Preset Inspector ===\n'
INSPECT="$REPO_ROOT/scripts/inspect-presets.py"
INSPECT_DIR="$TMP_ROOT/inspect"
mkdir -p "$INSPECT_DIR"

check_inspection() {
  local expected="$1" label="$2" filter="$3" rc=0
  shift 3
  "$INSPECT" --json "$@" > "$INSPECT_DIR/report.json" || rc=$?
  if [ "$rc" -eq "$expected" ] && jq -e "$filter" "$INSPECT_DIR/report.json" >/dev/null; then
    ok "inspect: $label"
  else
    fail "inspect: $label (exit $rc, expected $expected)"
    jq '{errors, warnings}' "$INSPECT_DIR/report.json" >&2 || true
  fi
}

check_inspection 0 "strict repository report" '
  .schemaVersion == 1 and .ok == true and .strict == true and
  .assets.orphans == [] and .assets.duplicates == [] and
  all(.presets["1-Liz"], .presets.Itachi; .extraCssBytes > 0 and .composerCssBytes > 0 and
      .totalInlinedCssBytes == (.extraCssBytes + .composerCssBytes))' --strict
if "$INSPECT" > "$INSPECT_DIR/table" && grep -q '1-Liz' "$INSPECT_DIR/table" &&
  grep -q 'Itachi' "$INSPECT_DIR/table"; then
  ok "inspect: human table"
else
  fail "inspect: human table"
fi

check_inspection 1 "CSS budget" '
  .ok == false and .errors == [] and (.warnings | length > 0)' --strict --max-inlined-kb 1
cp -R "$REPO_ROOT/assets" "$INSPECT_DIR/assets"
fixture_assets="$INSPECT_DIR/assets"
printf 'unused' > "$fixture_assets/orphan.txt"
check_inspection 0 "orphan warning" '
  .ok and .assets.orphans == [{"file":"orphan.txt","bytes":6}] and (.warnings | length > 0)' \
  --assets "$fixture_assets"
check_inspection 1 "strict orphan" '
  .ok == false and .errors == [] and .assets.orphans[0].file == "orphan.txt"' \
  --assets "$fixture_assets" --strict
rm "$fixture_assets/orphan.txt"

# Duplicate two referenced assets so the strict failure cannot be caused by an orphan.
cp "$fixture_assets/1-liz.webp" "$fixture_assets/itachi.webp"
check_inspection 1 "strict duplicate" '
  .errors == [] and .assets.orphans == [] and
  .assets.duplicates[0].files == ["1-liz.webp","itachi.webp"]' --assets "$fixture_assets" --strict
cp "$REPO_ROOT/assets/itachi.webp" "$fixture_assets/itachi.webp"

printf 'RIFF\004\000\000\000WEBP' > "$fixture_assets/itachi.webp"
check_inspection 0 "minimal WebP header" '.ok' --assets "$fixture_assets"
printf 'FAIL\004\000\000\000WEBP' > "$fixture_assets/itachi.webp"
check_inspection 1 "corrupt WebP magic" 'any(.errors[]; contains("itachi.webp: invalid or truncated WebP"))' --assets "$fixture_assets"
printf 'RIFF\010\000\000\000WEBP' > "$fixture_assets/itachi.webp"
check_inspection 1 "truncated WebP" 'any(.errors[]; contains("itachi.webp: invalid or truncated WebP"))' --assets "$fixture_assets"
cp "$REPO_ROOT/assets/itachi.webp" "$fixture_assets/itachi.webp"

python3 -c 'print("[" * 5000 + "]" * 5000)' > "$INSPECT_DIR/deep.json"
check_inspection 1 "deeply nested JSON" 'any(.errors[]; contains("deep.json"))' --themes "$INSPECT_DIR/deep.json"
printf '{broken' > "$INSPECT_DIR/bad.json"
check_inspection 1 "invalid JSON" '.ok == false and (.errors | length > 0)' --themes "$INSPECT_DIR/bad.json"
jq '.Itachi.wallpaperVideo = "foo.mp4"' "$REPO_ROOT/config/custom-themes.json" > "$INSPECT_DIR/video.json"
check_inspection 1 "video guard" 'any(.errors[]; contains("wallpaperVideo"))' --themes "$INSPECT_DIR/video.json"
for style in minimal-composer.css itachi-extra.css; do
  printf 'div:has(div) {}' >> "$fixture_assets/$style"
  check_inspection 1 "selector guard in $style" 'any(.errors[]; contains(":has"))' --assets "$fixture_assets"
  cp "$REPO_ROOT/assets/$style" "$fixture_assets/$style"
done
cat > "$fixture_assets/minimal-composer.css" <<'CSS'
/* :has(div) { url("missing.svg") */
.example { content: "transition: all, }"; }
CSS
check_inspection 0 "ignore CSS comments and strings" '.ok' --strict --assets "$fixture_assets"
printf '.bad { color: red, }' >> "$fixture_assets/minimal-composer.css"
check_inspection 1 "dangling comma" 'any(.errors[]; contains("dangling comma"))' --assets "$fixture_assets"
printf '.bad {' > "$fixture_assets/minimal-composer.css"
check_inspection 1 "unbalanced braces" 'any(.errors[]; contains("braces"))' --assets "$fixture_assets"
cp "$REPO_ROOT/assets/minimal-composer.css" "$fixture_assets/minimal-composer.css"
mv "$fixture_assets/1-liz-corner.svg" "$INSPECT_DIR/corner.svg"
ln -s "$INSPECT_DIR/corner.svg" "$fixture_assets/1-liz-corner.svg"
check_inspection 1 "symlink asset" 'any(.errors[]; contains("symlink"))' --assets "$fixture_assets"
rm "$fixture_assets/1-liz-corner.svg"
printf '<html></html>' > "$fixture_assets/1-liz-corner.svg"
check_inspection 1 "non-SVG XML" 'any(.errors[]; contains("expected <svg> root"))' --assets "$fixture_assets"
printf '<svg>' > "$fixture_assets/1-liz-corner.svg"
check_inspection 1 "invalid SVG" 'any(.errors[]; contains("1-liz-corner.svg"))' --assets "$fixture_assets"

printf '\n=== 9. Doctor ===\n'
doctor_bin="$TMP_ROOT/doctor-bin"
doctor_home="$TMP_ROOT/doctor-home"
doctor_out="$TMP_ROOT/doctor.out"
doctor_err="$TMP_ROOT/doctor.err"
mkdir -m 0700 "$doctor_bin" "$doctor_home" "$TMP_ROOT/doctor-runtime" "$TMP_ROOT/doctor-old"
cat > "$doctor_bin/systemctl" <<'MOCK'
#!/usr/bin/env bash
[[ $1 == --user && $2 == is-system-running ]] || exit 1
echo running
MOCK
printf '#!/usr/bin/env bash\necho v18.19.0\n' > "$TMP_ROOT/doctor-old/node"
chmod +x "$doctor_bin/systemctl" "$TMP_ROOT/doctor-old/node"

run_doctor() {
  doctor_rc=0
  env -i HOME="$doctor_home" XDG_DATA_HOME="$doctor_home/data" XDG_CONFIG_HOME="$doctor_home/config" \
    XDG_CACHE_HOME="$doctor_home/cache" XDG_RUNTIME_DIR="$TMP_ROOT/doctor-runtime" XDG_SESSION_TYPE=wayland \
    TMPDIR="$TMPDIR" PATH="$doctor_bin:$PATH" "$@" "$REPO_ROOT/scripts/doctor.sh" "${doctor_args[@]}" \
    > "$doctor_out" 2> "$doctor_err" || doctor_rc=$?
}

check_doctor() {
  local expected=$1 label=$2 predicate=$3
  shift 3
  doctor_args=(--json)
  run_doctor "$@"
  if [[ $doctor_rc == "$expected" && ! -s $doctor_err ]] &&
    jq -es --argjson rc "$expected" "length == 1 and (.[0] | .schemaVersion == 1 and .exitCode == \$rc and ($predicate))" "$doctor_out" >/dev/null; then
    ok "doctor $label"
  else
    fail "doctor $label (rc=$doctor_rc)"
    cat "$doctor_out" "$doctor_err" >&2
  fi
}

doctor_args=(--unknown)
run_doctor
assert_eq 2 "$doctor_rc" 'doctor rejects unknown flags'
if grep -q 'Usage:' "$doctor_err" && [[ ! -s $doctor_out ]]; then
  ok 'doctor usage on stderr'
else
  fail 'doctor usage on stderr'
fi
check_doctor 0 'healthy preflight' '
  .ok and .checks.toolchain.ok and .checks.session.ok and .checks.presets.ok and
  .checks.install.ok and .checks.install.installed == false and .checks.install.status == "not_installed"'
doctor_args=()
run_doctor
if [[ $doctor_rc == 0 && ! -s $doctor_err ]] && grep -q 'chưa cài đặt' "$doctor_out"; then
  ok 'doctor human preflight'
else
  fail 'doctor human preflight'
fi
check_doctor 0 'unset runtime' '.ok and any(.warnings[]; contains("XDG_RUNTIME_DIR"))' XDG_RUNTIME_DIR=
check_doctor 1 'old Node' '
  .ok == false and .checks.toolchain.ok == false and
  any(.errors[]; contains("Node.js >= 22")) and any(.hints[]; contains(">= 22"))' "PATH=$TMP_ROOT/doctor-old:$doctor_bin:$PATH"
assert_eq '' "$(find "$doctor_home" -mindepth 1 -print -quit)" 'doctor leaves HOME empty'

doctor_studio="$doctor_home/.gemini/antigravity/plugin_data/agy-claude-studio"
mkdir -p "$doctor_studio"
printf '{"smoothCaret":true}\n' > "$doctor_studio/config.json"
check_doctor 0 'IME advisory' '
  .ok and any(.warnings[]; contains("smoothCaret")) and any(.hints[]; contains("false"))' GTK_IM_MODULE=fcitx
mkdir -p "$doctor_home/data/agy-kaze"
ln -s missing-state "$doctor_home/data/agy-kaze/state.json"
doctor_snapshot() {
  find "$doctor_home" "$TMP_ROOT/doctor-runtime" "$TMPDIR" -printf '%p %y %l %s %T@ %C@\n' | sort
}
snapshot="$(doctor_snapshot)"
check_doctor 1 'dangling state link' '
  .checks.install.ok == false and any(.hints[]; startswith("ls -l ") and contains("state.json"))'
assert_eq "$snapshot" "$(doctor_snapshot)" 'doctor preserves HOME, runtime and tmp with dangling state'
rm "$doctor_home/data/agy-kaze/state.json"
printf '{broken' > "$doctor_home/data/agy-kaze/state.json"
check_doctor 1 'installed status failure' '
  .checks.install.installed and .checks.install.ok == false and .checks.install.overall == "error" and
  .checks.install.exitCode == 1 and any(.hints[]; . == "./setup.sh")'

printf '\n=== 10. Runtime Benchmark ===\n'
bench="$REPO_ROOT/scripts/bench-runtime.mjs"
bench_rc=0
node "$bench" --unknown >"$TMP_ROOT/bench.out" 2>&1 || bench_rc=$?
assert_eq 2 "$bench_rc" 'benchmark rejects unknown flags'

if node "$bench" --iterations=10 --json >"$TMP_ROOT/bench.json" &&
  jq -e '.iterations == 10 and .memory.finalPostGcBytes == null' "$TMP_ROOT/bench.json" >/dev/null; then
  ok 'benchmark accepts --iterations=10'
else
  fail 'benchmark accepts --iterations=10'
fi

for value in 0 -1 abc 100001 1.5 ''; do
  bench_rc=0
  node "$bench" --iterations ${value:+"$value"} >"$TMP_ROOT/bench.out" 2>"$TMP_ROOT/bench.err" || bench_rc=$?
  if [ "$bench_rc" -eq 2 ] && grep -q 'Usage:' "$TMP_ROOT/bench.err"; then
    ok "benchmark rejects --iterations ${value:-<missing>}"
  else
    fail "benchmark rejects --iterations ${value:-<missing>} (exit $bench_rc)"
  fi
done

if node --expose-gc "$bench" --strict --json --iterations 50 >"$TMP_ROOT/bench.json" &&
  jq -es 'length == 1 and (.[0] |
    .schemaVersion == 1 and .iterations == 50 and .ok == true and .failures == [] and
    .memory.initialPostGcBytes > 0 and .memory.finalPostGcBytes > 0 and .memory.peakRssKiB > 0 and
    .presets["1-Liz"].phases.doubleClick.createdNodes == 15 and
    .presets.Itachi.phases.doubleClick.createdNodes == 42 and
    all(.presets["1-Liz"], .presets.Itachi;
      (.phases | keys) == ["click","doubleClick","idle","longPress","pointerMove","typing"] and
      all(.phases[]; (.medianUs | type) == "number" and .medianUs >= 0 and
        .p95Us >= .medianUs and .p99Us >= .p95Us and .timerStarts >= 0) and
      .phases.pointerMove.createdNodes == 0 and .phases.longPress.detachedNodes >= 50 and
      .stress.imeBlocked == true and .stress.imeResumed == true and
      .stress.blurCancelled == true and .stress.blurTimers == 0 and
      .stress.isolatedCycles == 50 and
      .leaks.total == 0 and .hiddenTimers == 0 and .resumedTimers > 0 and
      .noise.closestCalls == 0 and .noise.querySelectorAllCalls == 0 and
      .noise.internalClosestCalls == 0 and .noise.internalQuerySelectorAllCalls == 0 and .thrash.reflowReads == 50))' \
    "$TMP_ROOT/bench.json" >/dev/null; then
  ok 'benchmark strict JSON passes noise, visibility, IME, blur, two-frame and teardown checks'
else
  fail 'benchmark strict JSON'
  cat "$TMP_ROOT/bench.json" >&2
fi

if node "$bench" --iterations 20 >"$TMP_ROOT/bench.out" &&
  grep -q '1-Liz' "$TMP_ROOT/bench.out" && grep -q 'Itachi' "$TMP_ROOT/bench.out"; then
  ok 'benchmark human summary includes both presets'
else
  fail 'benchmark human summary'
fi

printf '\n=== SUMMARY: %d passed, %d failed ===\n' "$PASS_COUNT" "$FAIL_COUNT"
[ "$FAIL_COUNT" -eq 0 ]
