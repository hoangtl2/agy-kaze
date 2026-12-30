#!/usr/bin/env python3
"""Strip video wallpaper assets and disable video mode in a Furina theme directory."""

import argparse
import base64
import json
import os
import re
import secrets
import shutil
import stat
import subprocess
import sys
import xml.etree.ElementTree as ET


def atomic_write_text(target: str, text: str, validate=None) -> None:
    if os.path.islink(target):
        raise RuntimeError(f"Refusing symlink target: {target}")
    parent = os.path.dirname(os.path.abspath(target))
    mode = stat.S_IMODE(os.lstat(target).st_mode) if os.path.exists(target) else 0o644
    tmp = os.path.join(parent, f".{os.path.basename(target)}.tmp.{os.getpid()}.{secrets.token_hex(4)}{os.path.splitext(target)[1]}")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, mode)
    try:
        try:
            view = memoryview(text.encode("utf-8"))
            written = 0
            while written < len(view):
                count = os.write(fd, view[written:])
                if count <= 0:
                    raise OSError("Write made no progress")
                written += count
            os.fchmod(fd, mode)
            os.fsync(fd)
        finally:
            os.close(fd)
        if validate is not None:
            validate(tmp)
        os.replace(tmp, target)
    except BaseException:
        if os.path.lexists(tmp):
            os.unlink(tmp)
        raise
    dfd = os.open(parent, os.O_RDONLY)
    try:
        os.fsync(dfd)
    finally:
        os.close(dfd)


def node_check(js_path: str) -> None:
    node = shutil.which("node")
    if not node:
        return
    res = subprocess.run([node, "--check", js_path], capture_output=True, text=True, check=False)
    if res.returncode != 0:
        raise RuntimeError(f"node --check failed for {js_path}: {res.stderr.strip()}")


def _resolve_extra_css_path(rel_path: str, furina_dir: str, custom_themes_path: str, custom_assets_dir: str) -> str:
    if os.path.isabs(rel_path):
        return rel_path
    candidates = []
    if custom_themes_path:
        ct_dir = os.path.dirname(os.path.abspath(custom_themes_path))
        candidates.append(os.path.join(os.path.dirname(ct_dir), rel_path))
        candidates.append(os.path.join(ct_dir, rel_path))
    if custom_assets_dir:
        ca_abs = os.path.abspath(custom_assets_dir)
        candidates.append(os.path.join(os.path.dirname(ca_abs), rel_path))
        candidates.append(os.path.join(ca_abs, os.path.basename(rel_path)))
    candidates.append(os.path.join(furina_dir, "themes", rel_path))
    for cand in candidates:
        if cand and os.path.isfile(cand):
            return cand
    raise RuntimeError(f"Missing extraCssFile {rel_path!r} (checked {candidates})")


def _compact_svg_bytes(raw: bytes) -> bytes:
    ET.fromstring(raw)
    svg = raw.decode("utf-8")
    # Keep opaque XML sections intact, including any literal comment markers.
    if "<!DOCTYPE" in svg:
        return raw

    def compact_tag(match):
        parts = re.split(r"""("[^"]*"|'[^']*')""", match.group())
        for i in range(0, len(parts), 2):
            parts[i] = re.sub(r"\s+", " ", parts[i])
            parts[i] = re.sub(r"\s*=\s*", "=", parts[i])
            parts[i] = re.sub(r"\s+>", ">", parts[i])
        parts[-1] = parts[-1].replace(" />", "/>")
        return "".join(parts)

    opaque = r"(<!\[CDATA\[.*?\]\]>|<\?.*?\?>)"
    svg = re.sub(opaque + r"|<!--.*?-->", lambda m: m[1] or "", svg, flags=re.S)
    sections = re.split(opaque, svg, flags=re.S)
    preserve_space = "<text" in svg or "xml:space" in svg
    for i in range(0, len(sections), 2):
        section = sections[i]
        if not preserve_space:
            section = re.sub(r">\s+<", "><", section)
        sections[i] = re.sub(r"""<[\w:](?:[^"'<>]|"[^"]*"|'[^']*')*>""", compact_tag, section)
    compacted = "".join(sections).strip().encode("utf-8")
    ET.fromstring(compacted)
    return compacted if len(compacted) <= len(raw) else raw


_CSS_STRING = r""""(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'"""
_CSS_LITERAL = rf"""\burl\((?:{_CSS_STRING}|\\.|[^"'\\)])*\)|{_CSS_STRING}"""


# Start only at value boundaries so digits in identifiers and hashes stay intact.
_CSS_NUMBER = re.compile(
    r"(?<![^ (,/])([+-]?)([0-9]*\.[0-9]+|[0-9]+)([a-zA-Z]+|%)?(?=$|[ ,/)!])"
)
_ZERO_LENGTH_UNITS = {"px", "em", "rem", "vh", "vw", "vmin", "vmax", "ch", "ex"}


def _compact_css_value(prop: str, value: str) -> str:
    custom = prop.startswith("--")
    strip_length = (
        not custom and prop.lower() not in {"flex", "flex-basis"}
        and not re.search(r"(?:calc|min|max|clamp)\(", value, re.I)
    )

    def compact_number(match: re.Match) -> str:
        sign, number, unit = match.groups("")
        whole, _, fraction = number.partition(".")
        whole = whole.lstrip("0")
        fraction = fraction.rstrip("0")
        number = (whole + "." + fraction) if fraction else (whole or "0")
        if number == "0" and strip_length and unit.lower() in _ZERO_LENGTH_UNITS:
            return sign + "0"
        if not custom and unit.lower() == "ms" and number != "0":
            # Shift the decimal point exactly, even for fractional milliseconds.
            digits = whole.zfill(3)
            tail = (digits[-3:] + fraction).rstrip("0")
            seconds = digits[:-3] + ("." + tail if tail else "") + "s"
            if len(seconds) < len(number + unit):
                return sign + seconds
        return sign + number + unit

    return _CSS_NUMBER.sub(compact_number, value)


def _minify_css(css: str) -> str:
    # Match literals first so comment delimiters inside them remain data.
    css = re.sub(rf"({_CSS_LITERAL})|/\*.*?\*/", lambda m: m[1] or "", css, flags=re.I | re.S)
    parts = re.split(f"({_CSS_LITERAL})", css, flags=re.I | re.S)
    # Keep declaration boundaries visible across literals, even when a string
    # contains braces or semicolons. Use a marker absent from the input.
    marker = "\0"
    while marker in css:
        marker += "\0"
    chunk = marker.join(parts[::2])
    chunk = re.sub(r"\s+", " ", chunk)
    chunk = re.sub(r" *([{};,>~]) *", r"\1", chunk)
    chunk = chunk.replace(": ", ":").replace(";}", "}")
    chunk = chunk.replace("( ", "(").replace(" )", ")").replace(" !important", "!important")

    def shorten_color(match: re.Match) -> str:
        digits = match[1].lower()
        return "#" + digits[::2] if digits[::2] == digits[1::2] else match[0]

    # A segment ending in "{" is a selector or at-rule, even if it has
    # colons and hashes (e.g. a:is(#aabbcc)).
    segments = re.split(r"([{};])", chunk)
    for i in range(0, len(segments) - 1, 2):
        if segments[i + 1] == "{":
            continue
        prop, colon, value = segments[i].partition(":")
        if not colon or prop.lstrip().startswith("@"):
            continue
        prop = prop.rstrip()
        value = _compact_css_value(prop.strip(), value.lstrip())
        declaration = prop + ":" + value
        if "#" in value:
            declaration = re.sub(
                r"(?<=[:,(/ ])#([a-fA-F0-9]{8}|[a-fA-F0-9]{6})(?![\w-])",
                shorten_color, declaration,
            )
        segments[i] = declaration
    parts[::2] = "".join(segments).split(marker)
    return "".join(parts).strip()


def _load_safe_extra_css(css_path: str, asset_cache: dict | None = None) -> str:
    with open(css_path, "r", encoding="utf-8") as f:
        css = _minify_css(f.read())
    rules = re.sub(_CSS_LITERAL, '""', css, flags=re.I | re.S)
    if ":has(" in rules.lower():
        raise RuntimeError(f"Forbidden :has() selector in {css_path}")
    if re.search(r"backdrop-filter\s*:\s*(?!none\b)[^;{}]*blur\(", rules, re.I):
        raise RuntimeError(f"Forbidden live backdrop-filter blur() in {css_path}")
    if re.search(r"transition(?:-property)?\s*:[^;{}]*\b(?:filter|all)\b", rules, re.I):
        raise RuntimeError(f"Forbidden filter or unbounded transition in {css_path}")

    # Injected styles have no stylesheet URL to resolve sibling assets against.
    cache = {} if asset_cache is None else asset_cache

    def inline_image(match):
        local = re.fullmatch(r'url\("([\w.-]+\.(?:webp|svg))"\)', match.group())
        if not local:
            return match.group()
        asset = os.path.join(os.path.dirname(css_path), local[1])
        if asset not in cache:
            if os.path.islink(asset) or not os.path.isfile(asset):
                raise RuntimeError(f"Missing or unsafe CSS asset: {asset}")
            with open(asset, "rb") as image:
                raw = image.read()
            if asset.endswith(".svg"):
                raw = _compact_svg_bytes(raw)
            cache[asset] = base64.b64encode(raw).decode("ascii")
        subtype = "svg+xml" if asset.endswith(".svg") else "webp"
        return f'url("data:image/{subtype};base64,{cache[asset]}")'

    return re.sub(_CSS_LITERAL, inline_image, css, flags=re.I | re.S)


def _reject_constant(value: str):
    raise ValueError(f"Invalid JSON constant: {value}")


def patch_themes_json(furina_dir: str, custom_themes_path: str = "", custom_assets_dir: str = "") -> int:
    themes_path = os.path.join(furina_dir, "themes", "themes.json")
    for path in (themes_path, custom_themes_path):
        if path and os.path.islink(path):
            raise RuntimeError(f"Refusing symlink theme file: {path}")
    if not os.path.isfile(themes_path):
        raise RuntimeError(f"Missing themes.json: {themes_path}")
    with open(themes_path, "r", encoding="utf-8") as f:
        data = json.load(f, parse_constant=_reject_constant)
    if not isinstance(data, dict):
        raise RuntimeError("themes.json root is not an object")

    merged: dict = {}
    added = 0
    if custom_themes_path and os.path.isfile(custom_themes_path):
        with open(custom_themes_path, "r", encoding="utf-8") as cf:
            custom_data = json.load(cf, parse_constant=_reject_constant)
        if not isinstance(custom_data, dict):
            raise RuntimeError(f"Custom themes JSON root is not an object: {custom_themes_path}")
        for k, v in custom_data.items():
            merged[k] = v
            added += 1

    for k, v in data.items():
        if k not in merged:
            merged[k] = v

    asset_cache = {}
    for _name, cfg in merged.items():
        if isinstance(cfg, dict):
            cfg["wallpaperVideo"] = ""
            if cfg.get("mediaType") == "video" or "mediaType" in cfg:
                cfg["mediaType"] = "image"
            for field in ("extraCss", "composerCss"):
                css_file = cfg.pop(field + "File", "")
                if css_file:
                    resolved_css = _resolve_extra_css_path(
                        css_file, furina_dir, custom_themes_path, custom_assets_dir
                    )
                    cfg[field] = _load_safe_extra_css(resolved_css, asset_cache)

    out = json.dumps(merged, separators=(",", ":"), ensure_ascii=False, allow_nan=False) + "\n"
    # Validate serialized JSON parses cleanly before writing
    json.loads(out)
    atomic_write_text(themes_path, out)
    return added


def _assets_dir(furina_dir: str) -> str:
    path = os.path.join(furina_dir, "themes", "assets")
    if os.path.islink(path):
        raise RuntimeError(f"Refusing symlink assets directory: {path}")
    return path


def copy_custom_assets(furina_dir: str, custom_assets_dir: str = "") -> int:
    dest_assets = _assets_dir(furina_dir)
    if not custom_assets_dir or not os.path.isdir(custom_assets_dir):
        return 0
    os.makedirs(dest_assets, mode=0o755, exist_ok=True)
    allowed_exts = (".webp", ".png", ".jpg", ".jpeg", ".svg", ".gif")
    copied = 0
    for fname in sorted(os.listdir(custom_assets_dir)):
        if not fname.lower().endswith(allowed_exts):
            continue
        src = os.path.join(custom_assets_dir, fname)
        if os.path.islink(src) or not os.path.isfile(src):
            continue
        dst = os.path.join(dest_assets, fname)
        if os.path.islink(dst):
            os.unlink(dst)
        shutil.copy2(src, dst)
        copied += 1
    return copied


def remove_video_assets(furina_dir: str) -> int:
    assets_dir = _assets_dir(furina_dir)
    removed = 0
    if not os.path.isdir(assets_dir):
        return 0
    for cur, _dirs, files in os.walk(assets_dir, followlinks=False):
        for fname in files:
            if fname.lower().endswith((".mp4", ".webm")):
                os.unlink(os.path.join(cur, fname))
                removed += 1
    return removed


def patch_core_js(furina_dir: str) -> None:
    core_path = os.path.join(furina_dir, "engine", "core.js")
    if not os.path.isfile(core_path):
        raise RuntimeError(f"Missing engine/core.js: {core_path}")
    with open(core_path, "r", encoding="utf-8") as f:
        src = f.read()

    # 1) Force wpMode = 'image'
    wpmode_rx = re.compile(
        r"const\s+wpMode\s*=\s*\(storedMode\s*===\s*'video'\s*\|\|\s*storedMode\s*===\s*'image'\)\s*"
        r"\?\s*storedMode\s*"
        r":\s*\(\(init\.wpMode\s*===\s*'video'\s*\|\|\s*init\.wpMode\s*===\s*'image'\)\s*"
        r"\?\s*init\.wpMode\s*:\s*\(activeThObj\.wallpaperVideo\s*\?\s*'video'\s*:\s*'image'\)\);"
    )
    if wpmode_rx.search(src):
        src = wpmode_rx.sub("const wpMode = 'image';", src, count=1)
    elif not re.search(r"const\s+wpMode\s*=\s*'image'\s*;", src):
        raise RuntimeError("Could not locate wpMode declaration in engine/core.js")

    # 2) Force customVideo = ''
    cust_rx = re.compile(
        r"const\s+customVideo\s*=\s*rawCustomVid\s*!==\s*null\s*\?\s*rawCustomVid\s*:\s*\(init\.customVideo\s*\|\|\s*''\);"
    )
    if cust_rx.search(src):
        src = cust_rx.sub("const customVideo = '';", src, count=1)
    elif not re.search(r"const\s+customVideo\s*=\s*''\s*;", src):
        raise RuntimeError("Could not locate customVideo declaration in engine/core.js")

    # 3) Force isVideoMode = false inside applyTheme
    ivm_rx = re.compile(
        r"const\s+isVideoMode\s*=\s*Boolean\(st\.wpEnabled\s*&&\s*st\.wpMode\s*===\s*'video'\s*&&\s*wpVideoUrl\);"
    )
    if ivm_rx.search(src):
        src = ivm_rx.sub("const isVideoMode = false;", src, count=1)
    elif not re.search(r"const\s+isVideoMode\s*=\s*false\s*;", src):
        raise RuntimeError("Could not locate isVideoMode declaration in engine/core.js")

    # 4) Move .surface-composer::before ornament to top-left so it doesn't collide with Clawd crab on top-right
    comp_rx = re.compile(
        r"(\.surface-composer::before\s*\{\s*content:\s*\"\";\s*position:\s*absolute;\s*top:\s*\$\{bubbleTheme\.stickerTop\}px;\s*)right:\s*16px;"
    )
    comp_done_rx = re.compile(
        r"\.surface-composer::before\s*\{\s*content:\s*\"\";\s*position:\s*absolute;\s*top:\s*\$\{bubbleTheme\.stickerTop\}px;\s*left:\s*18px;\s*right:\s*auto;"
    )
    if comp_rx.search(src):
        src = comp_rx.sub(r"\1left: 18px;\n        right: auto;", src, count=1)
    elif not comp_done_rx.search(src):
        raise RuntimeError("Could not locate .surface-composer::before ornament block in engine/core.js")

    # 5) Inject per-theme extraCss right before styleEl.textContent closing backtick
    extra_rx = re.compile(r"(\n\s*`;\s*\n\s*syncTitleBarOverlay\(st\);)")
    if "${mainTheme.extraCss || ''}" not in src:
        if not extra_rx.search(src):
            raise RuntimeError("Could not locate styleEl.textContent closing anchor in engine/core.js")
        src = extra_rx.sub("\n      ${mainTheme.extraCss || ''}" + r"\1", src, count=1)

    # The composer follows the selected bubble, including in mixed presets.
    ornament_hook = "${st.inputStyle !== 'minimal' ? (bubbleTheme.composerCss || '') : ''}"
    if ornament_hook not in src:
        main_hook = "${mainTheme.extraCss || ''}"
        src = src.replace(main_hook, main_hook + "\n      " + ornament_hook, 1)

    minimal_path = os.path.join(os.path.dirname(__file__), "../assets/minimal-composer.css")
    minimal_css = json.dumps(_load_safe_extra_css(minimal_path))
    # Keep the legacy composer hook recognizable on repeated patching.
    minimal_prefix = "${st.inputStyle === 'minimal' ? "
    src = re.sub(r"\n      \$\{st\.inputStyle === 'minimal' \? [^\n]+? : ''\}", "", src, count=1)
    src = src.replace(ornament_hook, ornament_hook + "\n      " + minimal_prefix + minimal_css + " : ''}", 1)

    # Keep shared scene styles outside the bubble CSS, including in minimal mode.
    scene_path = os.path.join(os.path.dirname(__file__), "../assets/atmosphere.css")
    scene_css = json.dumps(_load_safe_extra_css(scene_path))
    src = re.sub(r"\n      \$\{/\* agy atmosphere \*/ [^\n]+\}", "", src, count=1)
    src = src.replace(ornament_hook, ornament_hook + "\n      ${/* agy atmosphere */ " + scene_css + "}", 1)

    # Retire both versions of the standalone waveform listener. Its lifetime
    # now belongs to the same controller as the stage.
    src = re.sub(
        r"\n    const ornament = st\.inputStyle === 'minimal' \? '' : st\.bubbleName;\n"
        r"    if \(window\.__agyComposerInput\?\.ornament.*?"
        r"document\.addEventListener\('input', window\.__agyComposerInput, true\);\n    }\n",
        "", src, count=1, flags=re.DOTALL,
    )
    if "window.__agyComposerInput" in src:
        raise RuntimeError("Could not migrate legacy composer input listener")
    src = re.sub(
        r"\n    const spinEye = st\.bubbleName.*?delete window\.__agyItachiInput;\n    }\n",
        "", src, count=1, flags=re.DOTALL,
    )
    for marker in ("crow", "companion"):
        start = f"    /* agy {marker} rig start */"
        end = f"    /* agy {marker} rig end */"
        begin = src.find(start)
        if begin != -1:
            finish = src.find(end, begin + len(start))
            if finish == -1:
                raise RuntimeError(f"Unterminated agy {marker} rig block in engine/core.js")
            finish += len(end)
            if src.startswith("\n", finish):
                finish += 1
            src = src[:begin] + src[finish:]

    registry = {
        "Itachi": ("itachi-crow-rig.js", "mountItachiCrowRig"),
        "1-Liz": ("liz-stage-rig.js", "mountLizStageRig"),
    }
    lines = ["    /* agy companion rig start */"]
    with open(os.path.join(os.path.dirname(__file__), "atmosphere.js"), encoding="utf-8") as scene:
        lines.append(scene.read())
    with open(os.path.join(os.path.dirname(__file__), "composer-cues.js"), encoding="utf-8") as cues:
        lines.append(cues.read())
    entries = []
    for preset, (filename, mount) in registry.items():
        with open(os.path.join(os.path.dirname(__file__), filename), encoding="utf-8") as rig:
            lines.append(rig.read())
        entries.append(f"[{json.dumps(preset)}, {mount}]")
    cleanup = "    window.__agyUnmountCompanion?.();\n    delete window.__agyUnmountCompanion;"
    lines.extend([
        cleanup,
        "    const unmountAtmosphere = mountAtmosphere(st);",
        "    if (st.inputStyle !== 'minimal') {",
        "      const mount = new Map([" + ", ".join(entries) + "]).get(st.bubbleName);",
        "      if (mount) window.__agyUnmountCompanion = mount();",
        "    }",
        "    if (unmountAtmosphere) {",
        "      const stopRig = window.__agyUnmountCompanion;",
        "      window.__agyUnmountCompanion = () => { unmountAtmosphere(); stopRig?.(); };",
        "    }",
        "    /* agy companion rig end */",
    ])
    anchor = extra_rx.search(src)
    if not anchor:
        raise RuntimeError("Missing companion theme apply anchor")
    pos = anchor.end() + 1
    src = src[:pos] + "\n".join(lines) + "\n" + src[pos:]

    remove_anchor = "  function removeCustomTheme() {"
    if remove_anchor not in src:
        raise RuntimeError("Could not locate removeCustomTheme() in engine/core.js")
    src = src.replace(remove_anchor + "\n" + cleanup.replace("Companion", "Crow"), remove_anchor, 1)
    if remove_anchor + "\n" + cleanup not in src:
        src = src.replace(remove_anchor, remove_anchor + "\n" + cleanup, 1)

    atomic_write_text(core_path, src, validate=node_check)


def patch_studio_js(furina_dir: str) -> None:
    studio_path = os.path.join(furina_dir, "engine", "studio.js")
    if not os.path.isfile(studio_path):
        raise RuntimeError(f"Missing engine/studio.js: {studio_path}")
    with open(studio_path, "r", encoding="utf-8") as f:
        src = f.read()

    # 1) Hide #agy-mode-video button cleanly while keeping DOM element for listeners
    btn_rx = re.compile(r'(<button\s+id="agy-mode-video"[^>]*\bstyle=")(?!display:\s*none;)')
    if btn_rx.search(src):
        src = btn_rx.sub(r"\1display: none; ", src, count=1)
    elif not re.search(r'<button\s+id="agy-mode-video"[^>]*\bstyle="display:\s*none;', src):
        raise RuntimeError("Could not locate #agy-mode-video button in engine/studio.js")

    # 2) Update label & file input accept attribute
    if "Chọn Ảnh / Video" in src:
        src = src.replace("Chọn Ảnh / Video", "Chọn Ảnh nền")
    elif "Chọn Ảnh nền" not in src:
        raise RuntimeError("Could not locate upload button label in engine/studio.js")

    old_accept = 'accept="image/*,video/mp4,video/webm,video/quicktime,video/*"'
    if old_accept in src:
        src = src.replace(old_accept, 'accept="image/*"')
    elif 'id="agy-wp-upload" type="file" accept="image/*"' not in src:
        raise RuntimeError("Could not locate #agy-wp-upload accept attribute in engine/studio.js")

    # Keep the preference local to this desktop. Changing intensity does not
    # need to remount the wallpaper, composer, or mascot.
    dim = "    const slider = container.querySelector('#agy-dim-slider');"
    reset = "      localStorage.removeItem(STORAGE_DIMMING);"
    if "/* agy atmosphere controls */" not in src:
        if src.count(dim) != 1 or src.count(reset) != 1:
            raise RuntimeError("Missing wallpaper controls in engine/studio.js")
        controls = """
    /* agy atmosphere controls */
    const atmosphereLabel = document.createElement('label');
    atmosphereLabel.style.cssText = 'display:flex;align-items:center;gap:8px;font-size:12px;color:#f4f4f5';
    atmosphereLabel.textContent = 'Hiệu ứng nền';
    const atmosphereMode = document.createElement('select');
    atmosphereMode.id = 'agy-atmosphere-mode';
    atmosphereMode.style.cssText = 'padding:6px 8px;color:#fafafa;background:#24242b;border:1px solid #757580;border-radius:7px;cursor:pointer';
    for (const [value, title] of [['cinematic','Điện ảnh'], ['soft','Dịu nhẹ'], ['reactive','Chỉ phản hồi'], ['off','Tắt']]) {
      atmosphereMode.add(new Option(title, value));
    }
    const motionKey = 'agy_kaze_motion_v1';
    atmosphereMode.value = localStorage.getItem(motionKey) || 'cinematic';
    if (!atmosphereMode.value) atmosphereMode.value = 'cinematic';
    atmosphereMode.addEventListener('change', () => {
      const scene = document.getElementById('agy-atmosphere');
      if (scene) {
        delete scene.dataset.cue;
        scene.dataset.mode = atmosphereMode.value;
      }
      localStorage.setItem(motionKey, atmosphereMode.value);
    });
    atmosphereLabel.append(atmosphereMode);
    slider.closest('label').after(atmosphereLabel);
"""
        src = src.replace(dim, dim + controls, 1)
        src = src.replace(reset, reset + """
      localStorage.removeItem(motionKey);
      atmosphereMode.value = 'cinematic';""", 1)

    atomic_write_text(studio_path, src, validate=node_check)


def patch_cdp(furina_dir: str) -> None:
    """Route plain HTTP through the Linux UI check before the legacy substring tests."""
    directory = os.path.join(furina_dir, "src")
    path = os.path.join(directory, "cdp.rs")
    if os.path.islink(directory) or os.path.islink(path):
        raise RuntimeError("Refusing symlink in src/cdp.rs")
    with open(path, encoding="utf-8") as f:
        src = f.read()
    with open(os.path.join(os.path.dirname(__file__), "furina-http.rs"), encoding="utf-8") as f:
        helper = f.read()
    signature = "pub fn filter_antigravity_pages(targets: Vec<CdpTarget>) -> Vec<CdpTarget> {"
    legacy = '''            t.url.starts_with("https://127.0.0.1:")
                || t.url.contains("workbench")
                || t.url.contains("launchpad")'''
    branch = '''            if t.url.starts_with("http:") {
                return agy_http::matches(t);
            }
'''
    if src.count(signature) != 1 or src.count(legacy) != 1 or src.index(legacy) < src.index(signature):
        raise RuntimeError("Unsupported Furina page filter in src/cdp.rs")
    if "mod agy_http" in src or "agy_http::matches" in src:
        if helper + "\n" + signature in src and branch + legacy in src:
            return
        raise RuntimeError("Inconsistent HTTP patch in src/cdp.rs")
    src = src.replace(signature, helper + "\n" + signature).replace(legacy, branch + legacy)
    atomic_write_text(path, src)


def main() -> int:
    parser = argparse.ArgumentParser(description="Remove video wallpaper support and inject custom presets into Furina")
    parser.add_argument("--dir", required=True, help="Furina directory root")
    parser.add_argument("--custom-themes", default="", help="Optional JSON file of custom themes to prepend")
    parser.add_argument("--custom-assets", default="", help="Optional directory of image assets to copy into themes/assets")
    args = parser.parse_args()

    furina_dir = os.path.abspath(args.dir)
    if not os.path.isdir(furina_dir):
        print(f"[patch-furina-no-video] ERROR: Directory not found: {furina_dir}", file=sys.stderr)
        return 1

    try:
        patch_cdp(furina_dir)
        added = patch_themes_json(furina_dir, args.custom_themes, args.custom_assets)
        copied = copy_custom_assets(furina_dir, args.custom_assets)
        removed = remove_video_assets(furina_dir)
        patch_core_js(furina_dir)
        patch_studio_js(furina_dir)
    except Exception as exc:
        print(f"[patch-furina-no-video] ERROR: {exc}", file=sys.stderr)
        return 1

    print(f"[patch-furina-no-video] Patched {furina_dir} (custom_themes={added}, copied_assets={copied}, removed_videos={removed})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
