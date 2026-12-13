#!/usr/bin/env python3
"""Freedesktop Desktop Entry Exec= parser and safe CDP flag manager."""

import argparse
import difflib
import hashlib
import json
import os
import re
import secrets
import shutil
import stat
import subprocess
import sys


DEFAULT_FLAG = "--remote-debugging-port=0"
FIELD_CODES = {"%f", "%F", "%u", "%U", "%d", "%D", "%n", "%N", "%i", "%c", "%k", "%v", "%m"}
ENV_VAR_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*=.*$")
PORT_ARG_RE = re.compile(r"^--remote-debugging-port(?:=(.*))?$")


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def unescape_desktop_string(raw: str) -> str:
    """Layer 1: Freedesktop Desktop Entry string unescaping."""
    out: list[str] = []
    i = 0
    n = len(raw)
    while i < n:
        ch = raw[i]
        if ch == "\\":
            if i + 1 >= n:
                raise ValueError("Trailing backslash in Desktop Entry string")
            nxt = raw[i + 1]
            if nxt == "s":
                out.append(" ")
            elif nxt == "n":
                out.append("\n")
            elif nxt == "t":
                out.append("\t")
            elif nxt == "r":
                out.append("\r")
            elif nxt == "\\":
                out.append("\\")
            else:
                # Preserve unrecognized escapes literally for Exec Layer 2 (e.g., \" \$)
                out.append("\\" + nxt)
            i += 2
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def escape_desktop_string(val: str) -> str:
    """Layer 1: Encode string back to Desktop Entry Exec= value."""
    out: list[str] = []
    for ch in val:
        if ch == "\\":
            out.append("\\\\")
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\t":
            out.append("\\t")
        elif ch == "\r":
            out.append("\\r")
        else:
            out.append(ch)
    return "".join(out)


def parse_exec_tokens(exec_str: str) -> list[str]:
    """Layer 2: Split Desktop Entry Exec value into arguments per specification."""
    tokens: list[str] = []
    buf: list[str] = []
    in_token = False
    in_quote = False
    i = 0
    n = len(exec_str)

    while i < n:
        ch = exec_str[i]
        if in_quote:
            if ch == '"':
                in_quote = False
                i += 1
                continue
            if ch == "\\":
                if i + 1 >= n:
                    raise ValueError("Dangling escape inside Exec quote")
                nxt = exec_str[i + 1]
                if nxt in ('"', "`", "$", "\\", " "):
                    buf.append(nxt)
                    i += 2
                    continue
                raise ValueError(f"Unsupported escape \\{nxt} inside Exec quote")
            buf.append(ch)
            i += 1
        else:
            if ch in (" ", "\t"):
                if in_token:
                    tokens.append("".join(buf))
                    buf.clear()
                    in_token = False
                i += 1
            elif ch == '"':
                in_quote = True
                in_token = True
                i += 1
            elif ch == "'":
                raise ValueError("Single quotes are unsupported/non-standard in Desktop Exec=")
            elif ch == "\\":
                # Normalize escaped spaces/quotes to a quoted argument on output.
                if i + 1 >= n or exec_str[i + 1] not in (' ', '"'):
                    raise ValueError("Unquoted backslash in Exec= is unsafe to rewrite automatically")
                buf.append(exec_str[i + 1])
                in_token = True
                i += 2
            else:
                buf.append(ch)
                in_token = True
                i += 1

    if in_quote:
        raise ValueError("Unterminated double quote in Exec=")
    if in_token:
        tokens.append("".join(buf))
    return tokens


def format_exec_token(tok: str) -> str:
    """Layer 2: Quote an argument if required by Desktop Entry Exec Spec."""
    needs_quote = any(c in tok for c in ' \t\n"\'\\><~|&;$*?(#)`')
    if not needs_quote and tok != "":
        return tok
    escaped: list[str] = ['"']
    for ch in tok:
        if ch in ('"', "`", "$", "\\"):
            escaped.append("\\" + ch)
        else:
            escaped.append(ch)
    escaped.append('"')
    return "".join(escaped)


def locate_antigravity_exec_index(tokens: list[str]) -> int:
    if not tokens:
        raise ValueError("Empty Exec= command")
    idx = 0
    first_base = os.path.basename(tokens[0])
    if first_base == "env":
        idx = 1
        while idx < len(tokens):
            tok = tokens[idx]
            if tok.startswith("-"):
                raise ValueError(f"Unsupported env option in Exec=: {tok}")
            if ENV_VAR_RE.match(tok):
                idx += 1
                continue
            break
    if idx >= len(tokens):
        raise ValueError("No executable found after env assignments")

    exe = tokens[idx]
    exe_lower = exe.lower()
    base_lower = os.path.basename(exe_lower)
    if base_lower in ("sh", "bash", "zsh", "dash", "fish"):
        raise ValueError(f"Refusing shell-wrapped Exec= command ({exe})")
    if "antigravity" in base_lower or (
        base_lower == "apprun" and "antigravity" in exe_lower
    ):
        return idx
    raise ValueError(f"Unrecognized Antigravity executable in Exec=: {exe}")


def desktop_lines(raw: bytes) -> list[str]:
    try:
        return raw.decode("utf-8").splitlines(keepends=True)
    except UnicodeDecodeError as exc:
        raise ValueError("Desktop file is not valid UTF-8") from exc


def inspect_desktop_lines(lines: list[str]) -> dict:
    in_desktop_entry = False
    exec_line_idx = None
    exec_raw_val = None
    dbus_activatable = False

    for idx, line in enumerate(lines):
        stripped = line.strip()
        if not stripped or stripped.startswith("#"):
            continue
        if stripped.startswith("[") and stripped.endswith("]"):
            in_desktop_entry = stripped == "[Desktop Entry]"
            continue
        if not in_desktop_entry or "=" not in line:
            continue
        key, val = line.split("=", 1)
        key = key.strip()
        if key == "Type":
            val = val.strip()
            if val != "Application":
                raise ValueError(f"Unsupported desktop entry Type={val!r} (expected Application)")
        elif key == "DBusActivatable" and val.strip().lower() == "true":
            dbus_activatable = True
        elif key == "Exec":
            if exec_line_idx is not None:
                raise ValueError("Multiple Exec= lines found in [Desktop Entry]")
            exec_line_idx = idx
            exec_raw_val = val.rstrip("\r\n")

    if dbus_activatable:
        raise ValueError("DBusActivatable=true is unsupported for automatic CDP flag injection")
    if exec_line_idx is None or exec_raw_val is None:
        raise ValueError("No Exec= line found in [Desktop Entry]")

    layer1 = unescape_desktop_string(exec_raw_val)
    tokens = parse_exec_tokens(layer1)
    exe_idx = locate_antigravity_exec_index(tokens)

    # Scan arguments after executable (until `--` if present, though port flags are before `--`)
    port_indices: list[tuple[int, str]] = []
    double_dash_idx = None
    for i in range(exe_idx + 1, len(tokens)):
        tok = tokens[i]
        if tok == "--" and double_dash_idx is None:
            double_dash_idx = i
            break
        m = PORT_ARG_RE.match(tok)
        if m:
            val = m.group(1)
            if val is None and i + 1 < len(tokens):
                val = tokens[i + 1]
            port_indices.append((i, "" if val is None else val))

    return {
        "exec_line_idx": exec_line_idx,
        "exec_raw_val": exec_raw_val,
        "tokens": tokens,
        "exe_idx": exe_idx,
        "double_dash_idx": double_dash_idx,
        "port_indices": port_indices,
    }


def atomic_write_bytes(target: str, data: bytes, mode: int | None = None) -> None:
    if os.path.islink(target):
        raise RuntimeError(f"Refusing to overwrite symlink desktop file: {target}")
    parent = os.path.dirname(os.path.abspath(target))
    os.makedirs(parent, mode=0o755, exist_ok=True)
    if mode is None and os.path.exists(target):
        mode = stat.S_IMODE(os.lstat(target).st_mode)
    if mode is None:
        mode = 0o644

    tmp = os.path.join(parent, f".{os.path.basename(target)}.tmp.{os.getpid()}.{secrets.token_hex(4)}")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, mode)
    try:
        view = memoryview(data)
        total = 0
        while total < len(view):
            total += os.write(fd, view[total:])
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


def update_desktop_db(desktop_file: str) -> None:
    db_cmd = shutil.which("update-desktop-database")
    if not db_cmd:
        return
    apps_dir = os.path.dirname(os.path.abspath(desktop_file))
    subprocess.run([db_cmd, apps_dir], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


def render_exec_line(tokens: list[str], original: str) -> str:
    exec_str = " ".join(format_exec_token(t) for t in tokens)
    ending = original[len(original.rstrip("\r\n")):]
    return "Exec=" + escape_desktop_string(exec_str) + ending


def cmd_status(args: argparse.Namespace) -> int:
    if not os.path.exists(args.file):
        out = {
            "exists": False,
            "file": args.file,
            "is_symlink": os.path.islink(args.file),
            "has_flag": False,
            "backup_exists": bool(args.backup and os.path.exists(args.backup)),
            "error": "Desktop file not found",
        }
        print(json.dumps(out, ensure_ascii=False) if args.json else f"MISSING: {args.file}")
        return 1

    if os.path.islink(args.file):
        out = {"exists": True, "file": args.file, "is_symlink": True, "has_flag": False, "error": "Target is symlink"}
        print(json.dumps(out, ensure_ascii=False) if args.json else f"SYMLINK (refused): {args.file}")
        return 1

    with open(args.file, "rb") as f:
        raw = f.read()
    try:
        info = inspect_desktop_lines(desktop_lines(raw))
        has_expected = any(
            info["tokens"][idx] == args.flag for idx, _ in info["port_indices"]
        )
        other_ports = [
            f"{info['tokens'][idx]}" for idx, _ in info["port_indices"] if info["tokens"][idx] != args.flag
        ]
        out = {
            "exists": True,
            "file": args.file,
            "is_symlink": False,
            "has_flag": has_expected,
            "other_ports": other_ports,
            "sha256": sha256_bytes(raw),
            "backup_exists": bool(args.backup and os.path.exists(args.backup)),
            "exec_line": info["exec_raw_val"],
        }
        if args.json:
            print(json.dumps(out, ensure_ascii=False))
        else:
            state = "OK (có cờ CDP)" if has_expected else ("CONFLICT" if other_ports else "CHƯA CÓ CỜ")
            print(f"{state}: {args.file}")
            print(f"  Exec={info['exec_raw_val']}")
        return 0 if has_expected else 1
    except Exception as exc:
        out = {"exists": True, "file": args.file, "has_flag": False, "error": str(exc)}
        print(json.dumps(out, ensure_ascii=False) if args.json else f"UNSUPPORTED: {exc}")
        return 1


def cmd_apply(args: argparse.Namespace) -> int:
    if args.backup and os.path.islink(args.backup):
        raise RuntimeError(f"Refusing symlink backup: {args.backup}")
    if not os.path.exists(args.file):
        raise RuntimeError(f"Desktop entry does not exist: {args.file}")
    if os.path.islink(args.file):
        raise RuntimeError(f"Refusing symlink desktop entry: {args.file}")

    with open(args.file, "rb") as f:
        raw = f.read()
    orig_hash = sha256_bytes(raw)
    lines = desktop_lines(raw)
    info = inspect_desktop_lines(lines)

    if info["port_indices"]:
        exact_matches = [idx for idx, _ in info["port_indices"] if info["tokens"][idx] == args.flag]
        if len(exact_matches) == len(info["port_indices"]) and len(exact_matches) == 1:
            result = {
                "changed": False,
                "already_present": True,
                "sha256": orig_hash,
                "exec_line": info["exec_raw_val"],
            }
            print(json.dumps(result, ensure_ascii=False) if args.json else f"[desktop] Already pinned: {args.file}")
            return 0
        raise RuntimeError(
            f"Conflicting or multiple --remote-debugging-port flags present in {args.file}"
        )

    # Insert right after executable (before any app args, `--`, or field codes)
    tokens = list(info["tokens"])
    insert_at = info["exe_idx"] + 1
    tokens.insert(insert_at, args.flag)

    new_lines = list(lines)
    idx = info["exec_line_idx"]
    new_lines[idx] = render_exec_line(tokens, lines[idx])
    new_bytes = "".join(new_lines).encode("utf-8")
    new_hash = sha256_bytes(new_bytes)

    if args.dry_run:
        result = {
            "changed": True,
            "dry_run": True,
            "sha256": new_hash,
            "exec_line": new_lines[info["exec_line_idx"]].strip(),
        }
        print(json.dumps(result, ensure_ascii=False) if args.json else f"[dry-run] Would update {args.file}: {new_lines[info['exec_line_idx']].strip()}")
        return 0

    if args.backup and not os.path.exists(args.backup):
        atomic_write_bytes(args.backup, raw, mode=stat.S_IMODE(os.lstat(args.file).st_mode))
    atomic_write_bytes(args.file, new_bytes)
    update_desktop_db(args.file)
    result = {
        "changed": True,
        "already_present": False,
        "sha256": new_hash,
        "exec_line": new_lines[info["exec_line_idx"]].strip(),
    }
    print(json.dumps(result, ensure_ascii=False) if args.json else f"[desktop] Patched {args.flag} into {args.file}")
    return 0


def read_backup(path: str) -> bytes:
    with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW), "rb") as bf:
        return bf.read()


def cmd_restore(args: argparse.Namespace) -> int:
    if args.backup and os.path.islink(args.backup):
        raise RuntimeError(f"Refusing symlink backup: {args.backup}")
    if not os.path.exists(args.file):
        if args.json:
            print(json.dumps({"restored": False, "reason": "target missing"}))
        else:
            print(f"[desktop] Target missing, nothing to restore: {args.file}")
        return 0
    if os.path.islink(args.file):
        raise RuntimeError(f"Refusing symlink desktop entry during restore: {args.file}")

    with open(args.file, "rb") as f:
        cur_raw = f.read()
    cur_hash = sha256_bytes(cur_raw)
    lines = desktop_lines(cur_raw)

    # Case 1: Untouched since wrapper applied -> restore exact baseline backup
    if args.expected_hash and cur_hash == args.expected_hash and args.backup and os.path.exists(args.backup):
        bak_raw = read_backup(args.backup)
        desktop_lines(bak_raw)
        if not args.dry_run:
            atomic_write_bytes(args.file, bak_raw)
            update_desktop_db(args.file)
        res = {"restored": True, "mode": "backup", "sha256": sha256_bytes(bak_raw)}
        print(json.dumps(res) if args.json else f"[desktop] Restored original desktop file from {args.backup}")
        return 0

    # Case 2: User or host modified file later -> surgically remove only args.flag when unambiguous
    try:
        info = inspect_desktop_lines(lines)
    except Exception as exc:
        if args.backup and os.path.exists(args.backup):
            bak_lines = desktop_lines(read_backup(args.backup))
            diff = "".join(difflib.unified_diff(bak_lines, lines, fromfile="baseline", tofile="current"))
            print(diff, file=sys.stderr)
        raise RuntimeError(f"Ambiguous modified desktop file, keeping intact: {exc}")

    matches = [idx for idx, _ in info["port_indices"] if info["tokens"][idx] == args.flag]
    if len(matches) == 0:
        res = {"restored": False, "mode": "noop", "reason": "flag not present"}
        print(json.dumps(res) if args.json else f"[desktop] Flag already absent in {args.file}")
        return 0
    if len(matches) != 1 or len(info["port_indices"]) != 1:
        raise RuntimeError(f"Multiple or ambiguous port flags in {args.file}; keeping file intact")

    tokens = list(info["tokens"])
    del tokens[matches[0]]
    new_lines = list(lines)
    idx = info["exec_line_idx"]
    new_lines[idx] = render_exec_line(tokens, lines[idx])
    new_bytes = "".join(new_lines).encode("utf-8")

    if not args.dry_run:
        atomic_write_bytes(args.file, new_bytes)
        update_desktop_db(args.file)
    res = {"restored": True, "mode": "surgical", "sha256": sha256_bytes(new_bytes)}
    print(json.dumps(res) if args.json else f"[desktop] Surgically removed {args.flag} while preserving user edits in {args.file}")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Safe Freedesktop .desktop CDP flag manager")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--apply", action="store_true")
    mode.add_argument("--status", action="store_true")
    mode.add_argument("--restore", action="store_true")

    parser.add_argument("--file", required=True)
    parser.add_argument("--backup", default="")
    parser.add_argument("--expected-hash", default="")
    parser.add_argument("--flag", default=DEFAULT_FLAG)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--json", action="store_true")

    args = parser.parse_args()
    try:
        if args.status:
            return cmd_status(args)
        if args.apply:
            return cmd_apply(args)
        if args.restore:
            return cmd_restore(args)
    except Exception as exc:
        if args.json:
            print(json.dumps({"error": str(exc)}, ensure_ascii=False))
        else:
            print(f"[pin-linux-desktop] ERROR: {exc}", file=sys.stderr)
        return 1
    return 1


if __name__ == "__main__":
    sys.exit(main())
