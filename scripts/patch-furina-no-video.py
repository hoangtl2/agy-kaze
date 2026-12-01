#!/usr/bin/env python3
"""Strip video wallpaper assets and disable video mode in a Furina theme directory."""

import argparse
import json
import os
import re
import secrets
import shutil
import stat
import subprocess
import sys


def atomic_write_text(target: str, text: str) -> None:
    if os.path.islink(target):
        raise RuntimeError(f"Refusing symlink target: {target}")
    parent = os.path.dirname(os.path.abspath(target))
    mode = stat.S_IMODE(os.lstat(target).st_mode) if os.path.exists(target) else 0o644
    tmp = os.path.join(parent, f".{os.path.basename(target)}.tmp.{os.getpid()}.{secrets.token_hex(4)}")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, mode)
    try:
        os.write(fd, text.encode("utf-8"))
        os.fchmod(fd, mode)
        os.fsync(fd)
    except Exception:
        os.close(fd)
        if os.path.lexists(tmp):
            os.unlink(tmp)
        raise
    os.close(fd)
    os.replace(tmp, target)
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


def patch_themes_json(furina_dir: str) -> None:
    themes_path = os.path.join(furina_dir, "themes", "themes.json")
    if not os.path.isfile(themes_path):
        raise RuntimeError(f"Missing themes.json: {themes_path}")
    with open(themes_path, "r", encoding="utf-8") as f:
        data = json.load(f)
    if not isinstance(data, dict):
        raise RuntimeError("themes.json root is not an object")

    for name, cfg in data.items():
        if isinstance(cfg, dict):
            cfg["wallpaperVideo"] = ""
            if cfg.get("mediaType") == "video" or "mediaType" in cfg:
                cfg["mediaType"] = "image"

    out = json.dumps(data, indent=2, ensure_ascii=False) + "\n"
    # Validate serialized JSON parses cleanly before writing
    json.loads(out)
    atomic_write_text(themes_path, out)


def remove_video_assets(furina_dir: str) -> int:
    assets_dir = os.path.join(furina_dir, "themes", "assets")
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

    atomic_write_text(core_path, src)
    node_check(core_path)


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

    atomic_write_text(studio_path, src)
    node_check(studio_path)


def main() -> int:
    parser = argparse.ArgumentParser(description="Remove video wallpaper support from Furina")
    parser.add_argument("--dir", required=True, help="Furina directory root")
    args = parser.parse_args()

    furina_dir = os.path.abspath(args.dir)
    if not os.path.isdir(furina_dir):
        print(f"[patch-furina-no-video] ERROR: Directory not found: {furina_dir}", file=sys.stderr)
        return 1

    try:
        patch_themes_json(furina_dir)
        removed = remove_video_assets(furina_dir)
        patch_core_js(furina_dir)
        patch_studio_js(furina_dir)
    except Exception as exc:
        print(f"[patch-furina-no-video] ERROR: {exc}", file=sys.stderr)
        return 1

    print(f"[patch-furina-no-video] Patched {furina_dir} (removed {removed} video asset(s))")
    return 0


if __name__ == "__main__":
    sys.exit(main())
