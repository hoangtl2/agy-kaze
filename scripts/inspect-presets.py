#!/usr/bin/env python3
"""Inspect static theme payloads and asset hygiene without patching Electron."""

import argparse
from collections import defaultdict
import hashlib
import importlib.util
import json
import math
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location(
    "furina_patch", Path(__file__).with_name("patch-furina-no-video.py")
)
patch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(patch)

GUARDS = {"wallpaperVideo": "", "mediaType": "image", "sidebarBlur": "0px", "headerBlur": "0px"}
IMAGES = ("wallpaper", "cornerSvg", "sticker")
STYLES = {"extraCssFile": "extraCss", "composerCssFile": "composerCss"}
VIDEO = re.compile(r"\.(?:mp4|webm)\b", re.I)
READ_ERRORS = (OSError, ValueError, LookupError, ET.ParseError, RuntimeError)


def reject_constant(value):
    # Python's JSON decoder otherwise accepts NaN and Infinity.
    raise ValueError(f"invalid JSON constant {value}")


def inventory(directory, errors):
    files = {}
    groups = defaultdict(list)
    if not directory.is_dir() or directory.is_symlink():
        errors.append(f"Expected a non-symlink assets directory: {directory}")
        return files, []
    try:
        for path in sorted(directory.rglob("*")):
            name = path.relative_to(directory).as_posix()
            if path.is_symlink():
                errors.append(f"{name}: symlink in assets directory")
                continue
            if path.is_dir():
                continue
            if not path.is_file():
                errors.append(f"{name}: expected a regular file")
                continue
            try:
                raw = path.read_bytes()
            except OSError as exc:
                errors.append(f"{name}: {exc}")
                continue
            digest = hashlib.sha256(raw).hexdigest()
            files[name] = {"file": name, "bytes": len(raw), "sha256": digest}
            groups[digest].append(name)
    except OSError as exc:
        errors.append(str(exc))
    duplicates = [
        {"sha256": digest, "bytes": files[names[0]]["bytes"], "files": sorted(names)}
        for digest, names in groups.items() if len(names) > 1
    ]
    duplicates.sort(key=lambda d: d["files"])
    return files, duplicates


def css_references(css, errors):
    # Use the patcher's literal boundaries so quoted examples aren't dependencies.
    urls = set()

    def mask(match):
        literal = match.group()
        if literal.lower().startswith("url("):
            url = literal[4:-1].strip().strip("\"'")
            if not url.lower().startswith(("data:", "#")):
                urls.add(url)
        return '""'

    rules = re.sub(patch._CSS_LITERAL + r"|\\.", mask, patch._minify_css(css), flags=re.I | re.S)
    if re.search(r",\s*}", rules):
        errors.append("dangling comma before closing brace")
    depth = 0
    for brace in re.findall(r"[{}]", rules):
        depth += 1 if brace == "{" else -1
        if depth < 0:
            break
    if depth:
        errors.append("unbalanced CSS braces")
    return sorted(urls)


class Inspector:
    def __init__(self, directory, limit):
        self.directory = directory
        self.limit = limit
        self.errors = []
        self.warnings = []
        self.files, self.duplicates = inventory(directory, self.errors)
        self.used = set()
        self.webp_errors = {}

    def asset(self, path, refs, errors):
        # Only allow paths indexed under --assets, including for CSS dependencies.
        name = path.as_posix()
        if name not in self.files:
            errors.append(f"missing or unsafe asset {name!r}")
            return 0
        refs.add(name)
        info = self.files[name]
        if path.suffix.lower() == ".webp":
            if name not in self.webp_errors:
                error = None
                try:
                    raw = (self.directory / path).read_bytes()
                    if (len(raw) < 12 or raw[:4] != b"RIFF" or raw[8:12] != b"WEBP"
                            or int.from_bytes(raw[4:8], "little") + 8 != len(raw)):
                        error = f"{name}: invalid or truncated WebP"
                except OSError as exc:
                    error = f"{name}: {exc}"
                self.webp_errors[name] = error
            if self.webp_errors[name] and self.webp_errors[name] not in errors:
                errors.append(self.webp_errors[name])
        elif path.suffix.lower() == ".svg" and "compactedBytes" not in info:
            try:
                # The patcher parses both original and compacted XML with ElementTree.
                compact = patch._compact_svg_bytes((self.directory / path).read_bytes())
                root = ET.fromstring(compact)
                if root.tag != "svg" and not root.tag.endswith("}svg"):
                    raise ValueError("expected <svg> root element")
                info["compactedBytes"] = len(compact)
            except READ_ERRORS as exc:
                errors.append(f"{name}: invalid SVG: {exc}")
        return info["bytes"]

    def stylesheet(self, path, refs, errors):
        if path.as_posix() not in self.files:
            return 0
        source = self.directory / path
        issues = []
        try:
            css = source.read_text(encoding="utf-8")
            for url in css_references(css, issues):
                if VIDEO.search(url):
                    issues.append(f"video reference {url!r}")
                self.asset(path.parent / re.split(r"[?#]", url)[0], refs, issues)
            # Also checks selectors, live blur and transition properties.
            size = len(patch._load_safe_extra_css(str(source)).encode("utf-8"))
        except READ_ERRORS as exc:
            issues.append(str(exc))
            size = 0
        errors.extend(f"{path}: {issue}" for issue in issues)
        return size

    def preset(self, name, cfg):
        refs = set()
        errors = []
        if not isinstance(cfg, dict):
            errors.append("expected a preset object")
            cfg = {}
        else:
            for field, expected in GUARDS.items():
                if cfg.get(field) != expected:
                    errors.append(f"{field} must be {expected!r}")
            if VIDEO.search(json.dumps(cfg)):
                errors.append("forbidden .mp4 or .webm reference")

        sizes = {}
        raw = 0
        for field in (*IMAGES, *STYLES):
            value = cfg.get(field)
            if not isinstance(value, str) or not value:
                errors.append(f"missing or invalid {field}")
                continue
            path = Path(value)
            if path.parts[:1] == ("assets",):
                path = path.relative_to("assets")
            size = self.asset(path, refs, errors)
            if field in STYLES:
                raw += size
                sizes[STYLES[field]] = self.stylesheet(path, refs, errors)
            else:
                sizes[field] = size

        total = sum(sizes.get(key, 0) for key in STYLES.values())
        over = total > self.limit * 1024
        if over:
            self.warnings.append(f"{name}: inlined CSS {total / 1024:.2f} KiB exceeds {self.limit:g} KiB")
        self.used.update(refs)
        self.errors.extend(f"{name}: {error}" for error in errors)
        return {
            "wallpaperBytes": sizes.get("wallpaper", 0), "rawCssBytes": raw,
            "extraCssBytes": sizes.get("extraCss", 0), "composerCssBytes": sizes.get("composerCss", 0),
            "totalInlinedCssBytes": total, "assetCount": len(refs), "assets": sorted(refs),
            "status": "ERROR" if errors else "WARN" if over else "OK",
        }

    def report(self, themes, strict):
        try:
            data = json.loads(themes.read_text(encoding="utf-8"), parse_constant=reject_constant)
            if not isinstance(data, dict):
                raise ValueError("themes JSON root must be an object")
        except (OSError, ValueError, RecursionError) as exc:
            self.errors.append(f"{themes}: {exc}")
            data = {}
        presets = {name: self.preset(name, cfg) for name, cfg in data.items()}
        for shared in (Path("minimal-composer.css"), Path("atmosphere.css")):
            if shared.name in self.files:
                self.used.add(shared.name)
                self.stylesheet(shared, self.used, self.errors)

        files = list(self.files.values())
        orphans = [{"file": f["file"], "bytes": f["bytes"]} for f in files if f["file"] not in self.used]
        self.warnings.extend(f"Orphan: {f['file']}" for f in orphans)
        self.warnings.extend("Duplicate: " + ", ".join(d["files"]) for d in self.duplicates)
        svgs = [f for f in files if "compactedBytes" in f]
        return {
            "schemaVersion": 1, "ok": not self.errors and not (strict and self.warnings),
            "strict": strict,
            "summary": {
                "presetCount": len(presets), "assetCount": len(files),
                "totalAssetsBytes": sum(f["bytes"] for f in files),
                "totalInlinedCssBytes": sum(p["totalInlinedCssBytes"] for p in presets.values()),
                "svgRawBytes": sum(f["bytes"] for f in svgs),
                "svgCompactedBytes": sum(f["compactedBytes"] for f in svgs),
            },
            "presets": presets,
            "assets": {"files": files, "orphans": orphans, "duplicates": self.duplicates},
            "warnings": self.warnings, "errors": self.errors,
        }


def print_table(report):
    presets = report["presets"]
    width = max([len("Preset")] + [len(name) for name in presets])
    print("Preset payloads (KiB)")
    print(f"{'Preset':<{width}}  Wallpaper  Raw CSS  extraCss  composerCss  Total inline  Assets  Status")
    for name, p in presets.items():
        print(f"{name:<{width}}  {p['wallpaperBytes']/1024:9.2f}  {p['rawCssBytes']/1024:7.2f}"
              f"  {p['extraCssBytes']/1024:8.2f}  {p['composerCssBytes']/1024:11.2f}"
              f"  {p['totalInlinedCssBytes']/1024:12.2f}  {p['assetCount']:6}  {p['status']}")
    s = report["summary"]
    print(f"\nAssets: {s['assetCount']} files, {s['totalAssetsBytes']/1024:.2f} KiB")
    print(f"SVG compaction: {s['svgRawBytes']} -> {s['svgCompactedBytes']} bytes"
          f" ({s['svgRawBytes'] - s['svgCompactedBytes']} saved)")
    print(f"Orphans: {len(report['assets']['orphans'])}  Duplicate groups: {len(report['assets']['duplicates'])}")
    for key in ("errors", "warnings"):
        print(f"{key.title()}: {len(report[key])}")
        for message in report[key]:
            print(f"  {message}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--themes", type=Path, default=ROOT / "config/custom-themes.json")
    parser.add_argument("--assets", type=Path, default=ROOT / "assets")
    parser.add_argument("--json", action="store_true", help="emit a JSON report")
    parser.add_argument("--strict", action="store_true", help="fail on warnings too")
    parser.add_argument("--max-inlined-kb", type=float, default=200.0,
                        help="warn above this many KiB of inlined CSS per preset (default: 200)")
    args = parser.parse_args()
    if not math.isfinite(args.max_inlined_kb) or args.max_inlined_kb < 0:
        parser.error("--max-inlined-kb must be finite and nonnegative")
    report = Inspector(args.assets, args.max_inlined_kb).report(args.themes, args.strict)
    if args.json:
        print(json.dumps(report, indent=2))
    else:
        print_table(report)
    return int(not report["ok"])


if __name__ == "__main__":
    sys.exit(main())
