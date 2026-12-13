# agy-kaze Evolution Progress

MODE: CODEX_LEAD
NEW_FEATURES_CREATED: 4/4

## Branch & Environment
- Branch: `feat/kaze-evolution` (from `origin/main` at `c7fd3d6`)
- Verification commands (wrapped in `timeout -k 15 180`):
  - `bash ./tests/run-tests.sh`
  - `node ./tests/composer-cues.mjs`

---

## Round 1 — Tối ưu lõi Runtime, DOM & Payload
- [x] DONE **R1.1**: Optimize `scripts/itachi-crow-rig.js` (`visibilitychange` pause/resume for idle blink/breath, fast-path `MutationObserver`, reduced reflows) + zero-leak VM tests in `tests/run-tests.sh`
- [x] DONE **R1.2**: Optimize `scripts/liz-stage-rig.js` (`visibilitychange` pause/resume for idle blink & WAAPI pulses, fast-path `MutationObserver` skipping `.liz-*` subtrees, reduced reflows) + zero-leak VM tests in `tests/run-tests.sh`
- [x] DONE **R1.3**: Optimize `scripts/composer-cues.js` (visibility/hidden cleanup, lighter DOM lookup on submit click, zero-leak verification) + VM tests in `tests/run-tests.sh`
- [x] DONE **R1.4**: Optimize `scripts/patch-furina-no-video.py` (safe CSS minification & safe SVG whitespace/comment compaction before base64 inlining to reduce `themes.json` payload) + tests verifying reduction, XML integrity & guardrails

## Round 2 — Nâng cấp chiều sâu Preset `1-Liz` & `Itachi` (Motion & Visual Polish)
- [x] DONE **R2.1**: Polish `1-Liz` narrow viewport (320px–540px), contrast (text/code blocks/blockquotes), and pose transitions in `assets/1-liz-extra.css` & `assets/1-liz-composer.css`
- [x] DONE **R2.2**: Polish `Itachi` narrow viewport (320px–540px), contrast (text/code blocks/blockquotes), and pose transitions in `assets/itachi-extra.css` & `assets/itachi-composer.css`
- [x] DONE **R2.3**: Harden rapid-click, overlapping gesture & rapid state-transition handling in `scripts/liz-stage-rig.js`, `scripts/itachi-crow-rig.js`, and `scripts/composer-cues.js` + stress tests in `tests/run-tests.sh`

## Round 3 — Nâng cấp CLI vận hành (`status.sh`, `lib.sh`, `apply-config.sh`, `update.sh`, `rollback.sh`)
- [x] DONE **R3.1**: Add `--json` machine-readable 4-tier health output to `status.sh` + actionable remediation hints
- [x] DONE **R3.2**: Enhance diagnostics, drift detection, and actionable recovery hints in `scripts/lib.sh` & `scripts/apply-config.sh`
- [x] DONE **R3.3**: Harden safe old-release cleanup (always preserving `active` + `previous`) & drift/rollback diagnostics in `update.sh` and `rollback.sh` + isolated unit tests in `tests/run-tests.sh`

## Audit 1 (sau Vòng 3)
- [x] DONE **A1.1**: Comprehensive audit (payload budget, 10 guardrails, CSS guardrails, zero-leak, dead code cleanup, `README.md` update)

## Round 4 — Nâng cấp `docs/preview.html` thành Sandbox kiểm thử tương tác (`NEW_FEATURES_CREATED: 1/4`)
- [x] DONE **R4.1**: Upgrade `docs/preview.html` into a 100% offline interactive testing sandbox for `1-Liz` & `Itachi` (quick gesture/pose buttons, `prefers-reduced-motion` toggle, live DOM node & rig state telemetry panel) + static/DOM verification tests

## Round 5 — Công cụ kiểm tra & phân tích ngân sách Preset (`NEW_FEATURES_CREATED: 2/4`)
- [x] DONE **R5.1**: Create `scripts/inspect-presets.py` CLI to inspect all presets in `config/custom-themes.json` (asset sizes, inlined `extraCss`/`composerCss` budgets, CSS/XML/schema guardrails, orphan/duplicate asset detection, table + `--json` output) and integrate into `tests/run-tests.sh`

## Round 6 — Giảm dung lượng SVG/Payload, Doctor CLI (`NEW_FEATURES_CREATED: 3/4`) & Gia cố Security/Parser
- [x] DONE **R6.1**: Optimize heavy SVG vector assets (`itachi-susanoo-aura.svg`, `itachi-amaterasu.svg`, and other SVGs) & safe CSS redundancy cleanup to shrink `themes.json` inlined payload while preserving exact visual appearance and valid XML
- [x] DONE **R6.2**: Create read-only `scripts/doctor.sh` preflight & diagnostic CLI (`NEW_FEATURES_CREATED: 3/4`) combining environment/Wayland/IME/preset/guardrail/status checks with human + `--json` output + isolated tests in `tests/run-tests.sh`
- [x] DONE **R6.3**: Harden `scripts/extract-studio-zip.py` (ZIP entry count & uncompressed size bomb guards, path/permission checks) and `scripts/pin-linux-desktop.py` (edge-case Exec/quoting checks) + unit tests in `tests/run-tests.sh`

## Audit 2 (sau Vòng 6)
- [x] DONE **A2.1**: Comprehensive audit (payload budget via `inspect-presets.py --strict`, 10 guardrails, CSS guardrails, zero-leak, dead code check, `README.md` update)

## Round 7 — Runtime Benchmark Gate (`NEW_FEATURES_CREATED: 4/4`), CSS Minifier Polish & Preset Micro-Interactions
- [x] DONE **R7.1**: Create `scripts/bench-runtime.mjs` (`NEW_FEATURES_CREATED: 4/4` — final new tool, hard cap reached) zero-dependency Node VM runtime & zero-leak benchmark for `itachi-crow-rig.js`, `liz-stage-rig.js`, and `composer-cues.js` (table + `--json` + `--strict`) and integrate into `tests/run-tests.sh`
- [x] DONE **R7.2**: Enhance `scripts/patch-furina-no-video.py` CSS minifier (safe hex shortening `#aabbcc -> #abc`, leading-zero removal `0.5 -> .5`, safe combinator whitespace compaction outside `calc()`/strings) + unit tests verifying visual equivalence and extra byte savings
- [x] DONE **R7.3**: Refine subtle GPU-only micro-interactions & keyboard focus polish for `1-Liz` & `Itachi` (`assets/1-liz-*.css`, `assets/itachi-*.css`) while staying strictly within CSS guardrails and `inspect-presets.py --strict`

## Round 8 — Tối ưu cấp phát DOM/RAM Runtime & Gia cố `setup.sh` / `uninstall.sh`
- [x] DONE **R8.1**: Optimize `scripts/itachi-crow-rig.js` hot paths (zero-alloc `for..of` over `hosts.values()` instead of `[...hosts.values()]`, batch `burningLayers`/`bunshin`/`susanoo` subtree assembly before single DOM insertion) + verify via `bench-runtime.mjs --strict` & `tests/run-tests.sh`
- [x] DONE **R8.2**: Optimize `scripts/liz-stage-rig.js` hot paths (single-pass `sync(frame)` with zero array allocation, assemble `glint`/`encore`/`finale` children into detached `show` root before appending once to `host`) + verify via `bench-runtime.mjs --strict` & `tests/run-tests.sh`
- [x] DONE **R8.3**: Harden `setup.sh --dry-run` (strictly zero-mutation via `init_preview_paths` + actionable preflight summary) and add read-only `--dry-run` support + recovery hints to `uninstall.sh` + isolated unit tests in `tests/run-tests.sh`

## Round 9 — Gia cố Edge-Case CDP/Lifecycle, Tối ưu `docs/preview.html` & Mở rộng Regression Tests
- [x] DONE **R9.1**: Polish `docs/preview.html` sandbox lifecycle (cleanly cancel pending long-press/done timers across preset/minimal/reduced-motion switches, pause telemetry when hidden, add `400 px` width option for narrow-pane testing) + verify in `tests/run-tests.sh`
- [x] DONE **R9.2**: Harden `probe_cdp_runtime()` in `scripts/lib.sh` (defensive `/proc/net/tcp` & bounded HTTP `/json/version` + `/json/list` parsing, safe invalid-JSON handling) + isolated local loopback mock HTTP tests in `tests/run-tests.sh`
- [x] DONE **R9.3**: Expand `tests/lifecycle-fixture.sh` & `tests/run-tests.sh` coverage (reverse rollback `active -> previous -> active`, no-op update vs guardrail-drift update, clean residual stdout check in `extract-studio-zip.py` tests)

## Audit 3 (sau Vòng 9)
- [x] DONE **A3.1**: Comprehensive Audit 3 (`inspect-presets.py --strict`, `bench-runtime.mjs --strict`, 10/10 guardrails, CSS guardrails, zero-leak, dead code/debug output cleanup, `README.md` update)

## Round 10 — Tối ưu sâu Dung lượng SVG & CSS Payload (Pixel-Exact & Zero-Regression)
- [x] DONE **R10.1**: Audit & losslessly optimize remaining SVG assets in `assets/` (`1-liz-*.svg`, `itachi-*.svg`, verified 0-pixel diff at 1x–4x via `librsvg`/`cairo` and valid XML) to shrink inlined `themes.json` payload further
- [x] DONE **R10.2**: Enhance `scripts/patch-furina-no-video.py` safe CSS & SVG compaction (strip redundant CSS `0px`/`0em`/`0rem` units safely outside `calc()`/custom properties, compact trailing semicolons & numeric precision where exact, deduplicate repeated inline asset data-URI encoding) + regression tests
- [x] DONE **R10.3**: Audit & deduplicate redundant CSS rules/shorthands in `assets/1-liz-*.css` and `assets/itachi-*.css` while keeping identical visuals, narrow-viewport support, contrast, and 100% CSS guardrails

## Round 11 — Gia cố Đa khung, IME Tiếng Việt, Resize/Focus & Hiệu năng Runtime 60fps
- [x] DONE **R11.1**: Harden `scripts/composer-cues.js` edge cases (nested elements inside `contenteditable`/`plaintext-only`, `compositionstart`/`compositionend` + `isComposing`/`keyCode===229` Vietnamese IME safety, multi-composer isolation, detached/reparented frame cleanup) + VM tests
- [x] DONE **R11.2**: Optimize `scripts/itachi-crow-rig.js` and `scripts/liz-stage-rig.js` for multi-host & dynamic frame reparenting/removal mid-gesture (eliminate residual reflows, guard `window.blur` / `visibilitychange` mid-charge, avoid redundant attribute/class mutations) + expand `scripts/bench-runtime.mjs` checks
- [x] DONE **R11.3**: Polish subtle GPU-only visual details & reduced-motion transitions in `assets/1-liz-*.css`, `assets/itachi-*.css`, and `assets/minimal-composer.css` (zero layout shift on state changes, `prefers-contrast: more` legibility polish, crisp 320px–540px alignment)

## Round 12 — Gia cố Độ bền CLI/Shell/Python Edge-Cases (Paths, Env, Error Recovery)
- [x] DONE **R12.1**: Harden `scripts/lib.sh` & `scripts/tx-helpers.sh` for edge-case paths (spaces/special chars in `XDG_*`/`HOME`, `NO_COLOR`, missing optional tools, corrupted baseline/manifest diagnostics with actionable hints) + isolated tests
- [x] DONE **R12.2**: Harden `scripts/apply-config.sh`, `status.sh`, and `scripts/doctor.sh` edge cases (empty/corrupted `theme_config.json`, broken symlinks, non-UTF8 files, consistent JSON schema & exit codes) + isolated tests
- [x] DONE **R12.3**: Harden `scripts/inspect-presets.py` & `scripts/bench-runtime.mjs` edge cases (corrupt/truncated SVG/WebP handling, CLI arg validation, deterministic sorted output) + isolated tests

## Audit 4 (sau Vòng 12)
- [x] DONE **A4.1**: Comprehensive Audit 4 (`inspect-presets.py --strict`, `bench-runtime.mjs --strict`, 10/10 guardrails, CSS guardrails, zero-leak, dead code check, `README.md` & `PROGRESS.md` update)

## Round 13 — Gia cố Patcher, Nâng cấp Sandbox `prefers-contrast` & Tối ưu Keyframes CSS
- [x] DONE **R13.1**: Audit & harden `scripts/patch-furina-no-video.py` (`patch_core_js` & `patch_studio_js` resilience, strict UTF-8/symlink/error checks, clean failure messages) + isolated unit tests in `tests/run-tests.sh`
- [x] DONE **R13.2**: Polish `docs/preview.html` & `docs/preview.css` sandbox (add offline `prefers-contrast: more` toggle matching R11.3, skip redundant telemetry DOM writes when values are unchanged, keep 100% offline & CSS guardrails) + static checks in `tests/run-tests.sh`
- [x] DONE **R13.3**: Deep-audit `assets/1-liz-composer.css` & `assets/itachi-composer.css` keyframes and duplicate declarations (shrink inlined CSS payload further with 100% visual & reduced-motion parity) + verify via `inspect-presets.py --strict`

## Round 14 — Gia cố Sâu Lifecycle CLI (`setup.sh`, `update.sh`, `rollback.sh`, `uninstall.sh`) & Desktop Parser
- [x] DONE **R14.1**: Harden `setup.sh` & `update.sh` CLI argument validation (`-h`/`--help`, unknown flag exit 2, `--save-pin` validation, actionable hints) + isolated tests in `tests/run-tests.sh`
- [x] DONE **R14.2**: Harden `rollback.sh` & `uninstall.sh` edge cases (corrupted `manifest.json`, missing `tx` backup dir, unknown flags exit 2, actionable hints) + isolated tests in `tests/run-tests.sh`
- [x] DONE **R14.3**: Harden `scripts/pin-linux-desktop.py` edge cases (multiple `[Desktop Action]` groups, escaped quotes/spaces in `Exec=`, missing trailing newline, strict `--dry-run` immutability) + unit tests in `tests/run-tests.sh`

## Round 15 — Tối ưu Sâu Runtime Memory/CPU, Benchmark Stress & Accessibility Polish
- [x] DONE **R15.1**: Optimize `scripts/itachi-crow-rig.js` & `scripts/liz-stage-rig.js` closure/node-creation overhead while preserving exact behavior, 0 leaks, and 0 internal DOM traversals
- [x] DONE **R15.2**: Expand `scripts/bench-runtime.mjs` to cover `blur` mid-charge, Vietnamese IME `compositionstart`/`compositionend`, and multi-host stress checks in `--strict` mode
- [x] DONE **R15.3**: Polish subtle keyboard `:focus-visible` contrast & narrow-pane (320px) readability in `assets/1-liz-*.css` & `assets/itachi-*.css` within strict CSS guardrails & payload budget

## Audit 5 (sau Vòng 15)
- [x] DONE **A5.1**: Comprehensive Audit 5 (`inspect-presets.py --strict`, `bench-runtime.mjs --strict`, 10/10 guardrails, CSS guardrails, zero-leak, dead code check, `README.md` & `PROGRESS.md` update)

## Runtime compatibility
- [x] DONE **CDP.1**: Recognize Antigravity HTTP pages on Linux and rebuild Furina when the selector changes.

## Round 16 — Runtime CPU & memory
- [x] DONE **R16.1**: Profile gestures and eliminate redundant cleanup.
- [x] DONE **R16.2**: Measure and reduce transient node allocations with bounded reuse.
- [x] DONE **R16.3**: Reduce pose/timer and composer scheduling overhead.
- [x] DONE **R16.4**: Reduce Linux HTTP target verification work without weakening socket checks.

## Round 17 — Rendering and frame pacing
- [x] DONE **R17.1**: Reduce unnecessary Itachi animation and layout work.
- [x] DONE **R17.2**: Optimize 1-Liz stage and typing effects.
- [x] DONE **R17.3**: Audit CSS repaint, compositing and selector cost.
- [x] DONE **R17.4**: Extend runtime benchmark with gesture, allocation and latency metrics.

## Audit 6
- [x] DONE **A6.1**: Compare results against main and the pre-round snapshot, check guardrails and record limitations.

### Audit 6 measurements

| Metric | main c7fd3d6 | Before R16 8a2636a | After R17 60c93f8 |
| --- | ---: | ---: | ---: |
| Liz mixed JS time (ms) | 83.84 | 101.38 | 61.57 |
| Itachi mixed JS time (ms) | 122.28 | 145.72 | 87.31 |
| Liz Node peak RSS (MiB) | 73.26 | 72.83 | 72.53 |
| Itachi Node peak RSS (MiB) | 87.87 | 86.41 | 77.50 |
| Liz estimated allocations / live heap after GC (MiB) | 169.19 / 4.24 | 93.40 / 4.27 | 72.02 / 4.27 |
| Itachi estimated allocations / live heap after GC (MiB) | 194.23 / 4.32 | 145.10 / 4.37 | 99.91 / 4.37 |
| Liz Firefox FPS / P95 interval (ms) | 60.0 / 18 | 60.0 / 18 | 60.0 / 18 |
| Itachi Firefox FPS / P95 interval (ms) | 50.73 / 39 | 51.14 / 38 | 50.67 / 39 |

- Common Node v22.23.4 VM workload from 8a2636a, one preset per process, 3,000 cycles. Time and peak RSS are medians of 12 runs rotating all three versions. V8 allocation estimates and live heap are medians of five separate GC-traced runs. Weak references stay live within a synchronous job. Real browser reuse depends on GC.
- Offline Firefox headless, six orders, 720 frame intervals per preset and version. Itachi missed the 58 FPS and 25 ms P95 goals. The short R17.1 gain did not reproduce. Three consecutive double-clicks replayed all 15 Liz and 22 Itachi subtree animations. These measurements do not establish Antigravity RAM, GPU load or FPS.
- Strict VM stress (10,000 cycles per preset) passed IME, blur, multi-frame isolation and teardown. Zero internal traversals, hidden timers and leaks. One layout read per cycle. All 10 guardrails unchanged, 59 transform/opacity keyframes, no forbidden CSS or Python caches in audited paths.

---

## Execution Log
- Initialized `feat/kaze-evolution` from `origin/main` (`c7fd3d6`), verified baseline (`95 passed, 0 failed`).
- Completed **R1.1**: `scripts/itachi-crow-rig.js` visibility pause/resume, fast-path `MutationObserver`, reduced reflows + VM zero-leak tests (`95 passed, 0 failed`).
- Completed **R1.2**: `scripts/liz-stage-rig.js` visibility pause/resume (blink + WAAPI pulses), fast-path `MutationObserver`, reduced glint reflow + VM zero-leak tests (`95 passed, 0 failed`).
- Completed **R1.3**: `scripts/composer-cues.js` hidden self-guard, passive capture listeners, zero-alloc DOM lookup with early exit, stale `done` cleanup + VM tests (`95 passed, 0 failed`).
- Completed **R1.4**: `scripts/patch-furina-no-video.py` safe CSS minification + validated SVG compaction + transition guardrails, saving 11,721 bytes across inlined CSS payloads (`94 passed, 0 failed`). Round 1 complete!
- Completed **R2.1**: Polished `1-Liz` contrast (code/blockquote/table), narrow-viewport layout (320px–540px), charge crouch, GPU-only stage/body transitions, and layout/style containment (`94 passed, 0 failed`).
- Completed **R2.2**: Polished `Itachi` contrast (blockquote/code/table), narrow-viewport layout (320px–540px), layout/style containment, Amaterasu opacity transition, and reduced-motion transition reset (`94 passed, 0 failed`).
- Completed **R2.3**: Hardened multi-pointer tracking, rapid gesture/pose thrashing, and detached/missing-WAAPI edge cases across `itachi-crow-rig.js`, `liz-stage-rig.js`, and `composer-cues.js` + 20-step/10-cycle VM stress tests (`94 passed, 0 failed`). Round 2 complete!
- Completed **R3.1**: Added `--json` 4-tier health report & actionable Vietnamese remediation hints to `status.sh` + 11 isolated tests (`105 passed, 0 failed`).
- Completed **R3.2**: Added `log_hint`, traceback-free `check_fail_closed_gate`, safe `prune_old_releases` helper in `scripts/lib.sh`, and `--check --json` + recovery hints in `scripts/apply-config.sh` + 15 new isolated unit tests (`120 passed, 0 failed`).
- Completed **R3.3**: Hardened `run_gc_cleanup` in `scripts/tx-helpers.sh` (always preserving active/previous/live target & 2 newest tx backups), added read-only drift diagnostics to `update.sh --dry-run` and `--dry-run` preview + recovery hints to `rollback.sh` (`121 passed, 0 failed`). Round 3 complete!
- Completed **A1.1 (Audit 1)**: Verified 10/10 Studio guardrails unchanged (`config/guardrails.json`), 100% CSS guardrails & zero-leak teardown pass; removed orphaned 28,144B `assets/itachi-crow-pet.webp` (total `assets/` reduced from 518,393B to 490,249B; inlined CSS total 206,464B); updated `README.md` (`121 passed, 0 failed`).
- Completed **R4.1 (`NEW_FEATURES_CREATED: 1/4`)**: Upgraded `docs/preview.html` into a 100% offline interactive testing sandbox for `1-Liz` & `Itachi` with gesture/pose buttons, `prefers-reduced-motion` simulator, and live DOM/rig telemetry outside `.agy-shell` + static/CSS/JS/snapshot checks (`124 passed, 0 failed`). Round 4 complete!
- Completed **R5.1 (`NEW_FEATURES_CREATED: 2/4`)**: Created `scripts/inspect-presets.py` CLI (human table + `--json` + `--strict`, inlined CSS/SVG budget, schema/CSS/XML guardrails, orphan/duplicate detection) + 15 tests in `tests/run-tests.sh` (`140 passed, 0 failed`). Round 5 complete!
- Completed **R6.1**: Losslessly optimized `itachi-susanoo-aura.svg`, `itachi-amaterasu.svg`, and `1-liz-corner.svg` (verified pixel-for-pixel identical at 1x–4x via librsvg), saving 1,076 bytes in inlined `Itachi.composerCss` (`140 passed, 0 failed`).
- Completed **R6.2 (`NEW_FEATURES_CREATED: 3/4`)**: Created strictly read-only `scripts/doctor.sh` preflight & diagnostic CLI (toolchain, Wayland/XDG/systemd/IME, guardrails/presets, install status, human + `--json`) + 10 isolated tests (`151 passed, 0 failed`).
- Completed **R6.3**: Hardened `scripts/extract-studio-zip.py` (entry/byte/stream bomb limits, duplicate/control-char rejection, `_write_all`, randomized temp dir) and `scripts/pin-linux-desktop.py` (symlink backup `O_NOFOLLOW`, `Type=Application` check, UTF-8 error handling, CRLF preservation) + unit tests (`153 passed, 0 failed`). Round 6 complete!
- Completed **A2.1 (Audit 2)**: Verified `inspect-presets.py --strict` (26 assets, 477.94 KiB, `1-Liz` 46.77 KiB, `Itachi` 153.80 KiB, 0 orphans/duplicates/errors/warnings), 10/10 Studio guardrails unchanged, zero-leak pass, updated `README.md` (`153 passed, 0 failed`).
- Completed **R7.1 (`NEW_FEATURES_CREATED: 4/4` — cap reached)**: Created `scripts/bench-runtime.mjs` zero-dependency Node VM benchmark & strict leak/traversal gate (`1-Liz`: peak 26 DOM / 3 timers / 0 leaks; `Itachi`: peak 72 DOM / 7 timers / 0 leaks) + 4 tests in `tests/run-tests.sh` (`157 passed, 0 failed`).
- Completed **R7.2**: Enhanced `_minify_css` (declaration-only hex shortening, leading-zero removal, combinator/paren/`!important` compaction) and compact `themes.json` serialization in `scripts/patch-furina-no-video.py` (`1-Liz`: 46.63 KiB, `Itachi`: 153.70 KiB; `157 passed, 0 failed`).
- Completed **R7.3**: Refined GPU-only micro-interactions (`:active` press feedback, reduced-motion-safe Liz hover lift, Itachi crow-eye hover glint), keyboard `:focus-visible` on `pre`/`.md-table-scroll`, and layout/style containment on `.itachi-mangekyo`/`.itachi-susanoo` (`157 passed, 0 failed`). Round 7 complete!
- Completed **R8.1**: Eliminated hot-path array spreads & hoisted constant collections/regex in `scripts/itachi-crow-rig.js`, guarded redundant `flame.dataset.flame` writes (`157 passed, 0 failed`, `bench-runtime.mjs --strict` 0 leaks).
- Completed **R8.2**: Optimized `scripts/liz-stage-rig.js` with zero-alloc single-pass `sync(frame)`, detached DOM subtree batching (1 live append per gesture instead of 15), and hoisted WAAPI/duration constants (`157 passed, 0 failed`, `bench-runtime.mjs --strict` 0 leaks).
- Completed **R8.3**: Extended `init_preview_paths()` in `scripts/tx-helpers.sh`, hardened `setup.sh --dry-run` (zero-mutation even without `XDG_RUNTIME_DIR`), added read-only `--dry-run` preview & recovery hints to `uninstall.sh` + isolated zero-mutation tests (`156 passed, 0 failed`). Round 8 complete!
- Completed **R9.1**: Polished `docs/preview.html` sandbox lifecycle (paused telemetry `MutationObserver`/rAF & cancelled active press when `document.hidden`, guarded async `done` microtask with monotonic `actionSeq`, added `400 px` narrow-pane width option) + static checks in `tests/run-tests.sh` (`156 passed, 0 failed`).
- Completed **R9.2**: Hardened `probe_cdp_runtime()` in `scripts/lib.sh` (bounded 4 KiB `DevToolsActivePort` read + 1..65535 port validation, defensive `/proc/net/tcp*` & `ss` parsing, 1 MiB HTTP response cap, strict JSON schema validation, fixed partial-failure `endpoint_alive`/status state bug) + 9 isolated loopback HTTP tests (`165 passed, 0 failed`).
- Completed **R9.3**: Expanded `tests/lifecycle-fixture.sh` with guardrail-drift dry-run & auto-repair update checks (preserving user preferences & `previous.releaseId`) and reverse rollback (`active -> previous -> active`) preview & execution checks; silenced stray `limits-out` stdout in Section 4 (`165 passed, 0 failed`). Round 9 complete!
- Completed **A3.1 (Audit 3)**: Verified `inspect-presets.py --strict` (26 assets, 479.07 KiB, `1-Liz` 47.24 KiB, `Itachi` 154.12 KiB, SVG compaction 1,555 B saved, 0 orphans/duplicates/errors/warnings), `bench-runtime.mjs --strict` (`1-Liz` peak 26 DOM / 3 timers / 0 leaks; `Itachi` peak 72 DOM / 7 timers / 0 leaks), 10/10 Studio guardrails untouched, 0 forbidden CSS constructs, clean permissions & zero `__pycache__`, updated `README.md` (`165 passed, 0 failed`).
- Completed **R10.1**: Losslessly optimized all 16 SVG vector assets in `assets/` (64/64 renders pixel-for-pixel identical at 1x–4x via `librsvg`+`cairo`), reducing SVG source by 1,049 B (23,157 B -> 22,108 B) and total inlined CSS payload by 488 B (206,190 B -> 205,702 B; `165 passed, 0 failed`).
- Completed **R10.2**: Hardened `atomic_write_text` against short writes, added CSS-spec-safe numeric/unit/ms compaction & shared base64 asset cache in `scripts/patch-furina-no-video.py` (total inlined CSS 205,702 B -> 205,599 B, -103 B) + unit tests (`165 passed, 0 failed`).
- Completed **R10.3**: Deduplicated redundant CSS rules, `@media` wrappers, and exact shorthands across `assets/1-liz-*.css` and `assets/itachi-*.css` (total inlined CSS 205,599 B -> 205,238 B, -361 B; Round 10 total -952 B inlined CSS; `165 passed, 0 failed`). Round 10 complete!
- Completed **R11.1**: Hardened `scripts/composer-cues.js` with `compositionstart`/`compositionend` Vietnamese IME tracking, `[contenteditable="plaintext-only"|""]` + nested `Text` node resolution, disabled/readonly control guards, and detached-node/multi-composer isolation + VM tests (`166 passed, 0 failed`, `bench-runtime.mjs --strict` 0 leaks).
- Completed **R11.2**: Eliminated `MutationObserver` DOM traversals on transient internal additions/removals (`internalClosestCalls`: 200 -> 0 for both rigs), added `window.blur` mid-charge cancellation, passive `input` + single-reflow replay + detached/reparenting guards in `scripts/itachi-crow-rig.js` & `scripts/liz-stage-rig.js`, tightened `scripts/bench-runtime.mjs --strict`, and added multi-host/reparenting/blur VM tests (`166 passed, 0 failed`).
- Completed **R11.3**: Added palette-faithful `@media (prefers-contrast: more)` legibility rules (`--liz-surface`/`--itachi-surface`), `overscroll-behavior-x: contain` for wide code blocks & tables, and `@media (max-width: 400px)` toolbar alignment in `assets/minimal-composer.css` (`166 passed, 0 failed`, `inspect-presets.py --strict` 0 errors/warnings). Round 11 complete!
- Completed **R12.1**: Hardened `scripts/lib.sh` (`HOME` & control-char path validation, zero-progress write guard) and `scripts/tx-helpers.sh` (validated `HOME` in `init_preview_paths`, actionable Vietnamese diagnostics on malformed `$AGY_HOST_CONFIG`, `O_DIRECTORY|O_NOFOLLOW` staging cleanup including hidden `.agy-stage-*`) + isolated special-char/NO_COLOR/short-write tests (`168 passed, 0 failed`).
- Completed **R12.2**: Hardened `scripts/apply-config.sh` (single-object `jq -es` host validation, explicit `false` drift reporting, non-UTF-8 structured JSON errors), `status.sh` (corrupt/dangling `theme_config.json` & broken `furina/current` symlink detection), and `scripts/doctor.sh` (dangling `state.json` symlink detection while strictly read-only) + 14 isolated tests (`182 passed, 0 failed`).
- Completed **R12.3**: Hardened `scripts/inspect-presets.py` (cached WebP RIFF container/truncation check, `<svg>` root validation, `RecursionError` catch, sorted duplicate groups) and `scripts/bench-runtime.mjs` (`--iterations=N` support & `1..100000` integer bounds) + 12 isolated tests (`194 passed, 0 failed`). Round 12 complete!
- Completed **A4.1 (Audit 4)**: Verified `inspect-presets.py --strict` (26 assets, 479.09 KiB, `1-Liz` 47.26 KiB, `Itachi` 154.18 KiB, SVG compaction 22,108 -> 21,062 B, 0 orphans/duplicates/errors/warnings), `bench-runtime.mjs --strict` (0 leaks, 0 internal DOM traversals for both rigs), 10/10 Studio guardrails untouched, 0 forbidden CSS constructs, zero `__pycache__`, updated `README.md` (`194 passed, 0 failed`).
- Completed **R13.1**: Hardened `scripts/patch-furina-no-video.py` with strict non-finite JSON rejection, symlink guards on themes/assets, fail-closed `removeCustomTheme()` & unterminated rig marker checks, and pre-replace `node --check` validation leaving originals intact on syntax failure + 6 isolated unit tests (`195 passed, 0 failed`).
- Completed **R13.2**: Added offline `Tương phản cao` (`prefers-contrast: more`) simulator with URL persistence & preset-specific palettes, cached telemetry element + unchanged-text skip, and composition-safe Enter handling in `docs/preview.html` + static checks (`195 passed, 0 failed`).
- Completed **R13.3**: Deduplicated overlay declarations, consolidated compatible motion blocks, and compacted exact keyframe stops in `assets/1-liz-composer.css` & `assets/itachi-composer.css` (1,329 normalized selector/property entries verified 100% identical, total inlined CSS 206,272 B -> 205,994 B, -278 B; `195 passed, 0 failed`). Round 13 complete!
- Completed **R14.1**: Standardized CLI argument validation (exit 2 + usage on stderr, `--save-pin` requires `--latest`) and added read-only malformed `state.json` & pending-tx diagnostics with actionable `./rollback.sh` hints to `setup.sh` & `update.sh` + isolated fingerprint-checked tests (`195 passed, 0 failed`).
- Completed **R14.2**: Hardened `rollback.sh` & `uninstall.sh` (exit-2 usage on unknown flags, single-object `jq -es` validation of `state.json`/baseline `manifest.json`/tx `manifest.json`, symlink snapshot rejection, and `..`/absolute path traversal guards on `previous` release paths) + isolated read-only tests (`195 passed, 0 failed`).
- Completed **R14.3**: Preserved Exec line endings and multiple action groups, normalized escaped quotes/spaces and verified immutable apply/restore previews (195 passed, 0 failed, composer cues and git diff --check passed).
- Completed **R15.1**: Shared rig helpers and listener lists, precomputed layer classes and reduced per-host closures. Strict benchmark recorded zero leaks and zero internal traversals (195 passed, 0 failed, composer cues and git diff --check passed).
- Completed **R15.2**: Added strict blur cancellation, Vietnamese composition and alternating two-frame hold checks with JSON assertions. Both presets passed 200 isolated cycles (195 passed, 0 failed, composer cues and git diff --check passed).
- Completed **R15.3**: Brightened gold and rose keyboard outlines, enabled long-word wrapping and increased usable bubble width at 320px. Inlined CSS 205,994 -> 206,191 B (+197 B), strict inspection passed (195 passed, 0 failed, composer cues and git diff --check passed).
- Completed **A5.1**: Audit 5 verified 26 assets (478.97 KiB), 206,191 B inline (1-Liz 47.21 KiB, Itachi 154.15 KiB), no orphans, duplicates, errors or warnings. Peak DOM/timers 26/3 and 72/7, 200 two-frame cycles each, zero leaks and internal traversals. 10/10 guardrails unchanged, 58 transform/opacity keyframes, no forbidden CSS or Python caches. Updated Vietnamese README (195 passed, 0 failed, composer cues and git diff --check passed).
- Completed **CDP.1**: Patched the shared Furina selector before Cargo builds. Verified the HTTP URL, title, WebSocket ID and port, and both listener owners via /proc. Offline release build passed in an isolated copy. The read-only filter matched exactly one live Antigravity page. No deployment or service restart. 196 passed, 0 failed, composer cues, strict inspector, strict benchmark and git diff --check passed.
- Completed **R16.1**: Skip inactive gesture cleanup. Median of 5 VM runs, 1,000 holds: Liz 5.83 -> 4.54 ms, Itachi 7.95 -> 6.40 ms (196 passed, 0 failed, composer cues and diff checks passed).
- Completed **R16.2**: Weakly reuse detached artwork, one slot per effect. Estimated V8 allocations over 3,000 synchronous cycles: 92.7 -> 73.2 MiB Liz, 144.8 -> 106.3 MiB Itachi. Post-GC heap within 8 KiB. Browser GC may reclaim between gestures (196 passed, 0 failed, composer cues and diff checks passed).
- Completed **R16.3**: Reuse per-host pose callbacks, skip inactive blink resets and check submit eligibility once. VM pose batches Liz 3.36 -> 2.84 ms, Itachi 4.70 -> 4.29 ms. Itachi peak RSS 82.5 -> 79.3 MiB, estimated allocations 106.4 -> 114.0 MiB (196 passed, 0 failed, composer cues and diff checks passed).
- Completed **R16.4**: Scan TCP rows once and revalidate cached FD numbers. 1,000 optimized Rust fixture polls (512 background rows, 200 extra FDs per process) 258 -> 55 ms. Duplicate, malformed and reused descriptor checks and isolated offline release build passed (196 passed, 0 failed, composer cues and diff checks passed).
- Completed **R17.1**: Separate Bunshin ripple and release transparent finished animations. Layout reads 400 -> 200 per 200 cycles. Firefox headless, 480 frames each vs R16: >25 ms 102 -> 71, average 41.6 -> 47.9 fps, below target (196 passed, 0 failed, composer cues and diff checks passed).
- Completed **R17.2**: Rewind running Liz typing pulses and retire transparent arc/motes. Firefox headless WAAPI calls 5 -> 1 per run, ~60 fps and 18 ms P95 both sides. Verified 100 inputs and hidden cleanup (196 passed, 0 failed, composer cues and diff checks passed).
- Completed **R17.3**: Contain paint only on the previously clipped crow and stage. Consolidate responsive toolbar rules. Inlined CSS 206,323 -> 205,566 bytes. Firefox matched toolbar and artwork geometry at 320, 400, 401, 540, 541 and 860 px for both presets (196 passed, 0 failed, composer cues and diff checks passed).
- Completed **R17.4**: Report six VM action profiles with median/P95/P99, allocation counters, peak RSS and optional post-GC samples. 10,000 cycles passed. Disabling reuse in isolated copies correctly triggered four failures (196 passed, 0 failed, composer cues and diff checks passed).
- Completed **A6.1**: Recorded three-way Node and Firefox comparisons, including unmet Itachi FPS and P95 goals. Strict inspector passed with 26 assets, 205,566 inline bytes, no warnings, duplicates or orphans. No installation or merge (196 passed, 0 failed, composer cues and diff checks passed).
