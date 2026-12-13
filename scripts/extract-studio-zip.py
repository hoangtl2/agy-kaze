#!/usr/bin/env python3
"""Safe ZIP extractor, deterministic hasher, stager, and atomic dir swapper for Claude Studio."""

import argparse
import ctypes
import errno
import hashlib
import json
import os
import platform
import secrets
import shutil
import stat
import sys
import zipfile


DEFAULT_MAX_ENTRIES = 5000
DEFAULT_MAX_BYTES = 128 * 1024 * 1024

AT_FDCWD = -100
RENAME_NOREPLACE = 1
RENAME_EXCHANGE = 2

SYS_RENAMEAT2 = {
    "x86_64": 316,
    "amd64": 316,
    "aarch64": 276,
    "arm64": 276,
}


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def fsync_dir(path: str) -> None:
    fd = os.open(path, os.O_RDONLY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def _write_all(fd: int, data: bytes) -> None:
    remaining = memoryview(data)
    while remaining:
        written = os.write(fd, remaining)
        if written <= 0:
            raise OSError(errno.EIO, "Write made no progress")
        remaining = remaining[written:]


def _detect_strip_prefix(infos: list[zipfile.ZipInfo]) -> str:
    names = [info.filename for info in infos if info.filename and not info.is_dir()]
    if not names:
        return ""
    if "plugin.json" in names:
        return ""
    first_parts = {n.split("/", 1)[0] for n in names if "/" in n}
    if len(first_parts) == 1:
        candidate = next(iter(first_parts))
        if f"{candidate}/plugin.json" in names and all(
            n == candidate or n.startswith(candidate + "/") for n in names
        ):
            return candidate + "/"
    return ""


def _validate_zip_entry(info: zipfile.ZipInfo) -> None:
    # zipfile truncates filename at the first NUL.
    name = info.orig_filename
    if not name or any(c in name for c in "\r\n\x00\\"):
        raise RuntimeError(f"Unsafe archive entry name: {name!r}")
    if name.startswith("/"):
        raise RuntimeError(f"Absolute path forbidden in archive: {name}")
    parts = [p for p in name.split("/") if p]
    if any(p in (".", "..") for p in parts):
        raise RuntimeError(f"Path traversal component forbidden in archive: {name}")

    mode = (info.external_attr >> 16) & 0xFFFF
    if mode != 0:
        if stat.S_ISLNK(mode):
            raise RuntimeError(f"Symlink forbidden in archive: {name}")
        if (
            stat.S_ISFIFO(mode)
            or stat.S_ISCHR(mode)
            or stat.S_ISBLK(mode)
            or stat.S_ISSOCK(mode)
        ):
            raise RuntimeError(f"Special file forbidden in archive: {name}")
        if not info.is_dir() and not stat.S_ISREG(mode):
            raise RuntimeError(f"Unsupported file type in archive: {name} (mode={oct(mode)})")


def _safe_relpath(raw_name: str, strip_prefix: str) -> str:
    name = raw_name
    if strip_prefix and name.startswith(strip_prefix):
        name = name[len(strip_prefix) :]
    elif strip_prefix and name.rstrip("/") == strip_prefix.rstrip("/"):
        return ""
    return name.strip("/")


def _verify_no_escaping_symlinks(root_dir: str) -> None:
    real_root = os.path.realpath(root_dir)
    for cur, dirs, files in os.walk(root_dir, followlinks=False):
        for name in dirs + files:
            full = os.path.join(cur, name)
            if os.path.islink(full):
                rel = os.path.relpath(full, root_dir)
                if rel == "scripts/ops" or rel.startswith("scripts/ops/"):
                    raise RuntimeError(f"scripts/ops symlink forbidden: {rel}")
                resolved = os.path.realpath(full)
                if not (resolved == real_root or resolved.startswith(real_root + os.sep)):
                    raise RuntimeError(f"Symlink escapes root {real_root}: {rel} -> {resolved}")


def cmd_extract(args: argparse.Namespace) -> int:
    actual_sha = sha256_file(args.zip)
    expected_sha = args.sha256.strip().lower()
    if actual_sha != expected_sha:
        raise RuntimeError(
            f"SHA-256 mismatch for {args.zip}: expected {expected_sha}, got {actual_sha}"
        )

    dest = os.path.abspath(args.dest)
    if os.path.exists(dest):
        raise RuntimeError(f"Destination directory already exists: {dest}")

    tmp_dest = f"{dest}.tmp.{os.getpid()}.{secrets.token_hex(4)}"
    os.makedirs(tmp_dest, mode=0o755, exist_ok=False)

    try:
        with zipfile.ZipFile(args.zip, "r") as zf:
            infos = zf.infolist()
            if len(infos) > args.max_entries:
                raise RuntimeError(f"Archive exceeds entry limit ({args.max_entries})")
            if sum(info.file_size for info in infos) > args.max_bytes:
                raise RuntimeError(f"Declared archive size exceeds byte limit ({args.max_bytes})")
            for info in infos:
                _validate_zip_entry(info)

            strip_prefix = _detect_strip_prefix(infos)
            real_dest = os.path.realpath(tmp_dest)
            seen_files: set[str] = set()
            total_written = 0

            for info in infos:
                rel = _safe_relpath(info.filename, strip_prefix)
                if not rel:
                    continue
                rel = os.path.normpath(rel)
                if not info.is_dir():
                    if rel in seen_files:
                        raise RuntimeError(f"Duplicate archive file: {rel}")
                    seen_files.add(rel)
                if rel == "scripts/ops" or rel.startswith("scripts/ops/"):
                    continue

                target = os.path.abspath(os.path.join(tmp_dest, rel))
                if not (target == tmp_dest or target.startswith(tmp_dest + os.sep)):
                    raise RuntimeError(f"Zip Slip detected: {info.filename}")

                if info.is_dir():
                    os.makedirs(target, mode=0o755, exist_ok=True)
                    continue

                parent = os.path.dirname(target)
                os.makedirs(parent, mode=0o755, exist_ok=True)
                if os.path.islink(parent) or os.path.realpath(parent) != os.path.join(
                    real_dest, os.path.relpath(parent, tmp_dest)
                ) and os.path.relpath(parent, tmp_dest) != ".":
                    raise RuntimeError(f"Unsafe parent directory during extract: {parent}")

                unix_mode = ((info.external_attr >> 16) & 0o777) or 0o644
                safe_mode = unix_mode & 0o777
                if (safe_mode & 0o600) != 0o600:
                    safe_mode |= 0o600

                fd = os.open(target, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, safe_mode)
                try:
                    with zf.open(info, "r") as src:
                        while True:
                            buf = src.read(65536)
                            if not buf:
                                break
                            total_written += len(buf)
                            if total_written > args.max_bytes:
                                raise RuntimeError(f"Streamed archive size exceeds byte limit ({args.max_bytes})")
                            _write_all(fd, buf)
                    os.fchmod(fd, safe_mode)
                finally:
                    os.close(fd)

        _verify_no_escaping_symlinks(tmp_dest)

        pj_path = os.path.join(tmp_dest, "plugin.json")
        if not os.path.isfile(pj_path) or os.path.islink(pj_path):
            raise RuntimeError("Invalid Studio archive: plugin.json missing")
        with open(pj_path, "r", encoding="utf-8") as f:
            pj = json.load(f)
        if pj.get("name") != "agy-claude-studio":
            raise RuntimeError(f"Unexpected plugin name in plugin.json: {pj.get('name')!r}")
        expected_ver = args.version.lstrip("v")
        if str(pj.get("version", "")) != expected_ver:
            raise RuntimeError(
                f"Version mismatch in plugin.json: expected {expected_ver!r}, got {pj.get('version')!r}"
            )

        os.makedirs(os.path.dirname(dest), mode=0o755, exist_ok=True)
        os.rename(tmp_dest, dest)
        fsync_dir(os.path.dirname(dest))
    except Exception:
        if os.path.exists(tmp_dest):
            shutil.rmtree(tmp_dest, ignore_errors=True)
        raise

    print(dest)
    return 0


def compute_deployed_hash(root_dir: str) -> str:
    real_root = os.path.realpath(root_dir)
    entries: list[str] = []
    for cur, dirs, files in os.walk(root_dir, followlinks=False):
        rel_cur = os.path.relpath(cur, root_dir)
        # Exclude scripts/ops subtree from upstream integrity hash
        pruned_dirs = []
        for d in dirs:
            rel_d = d if rel_cur == "." else f"{rel_cur}/{d}"
            full_d = os.path.join(cur, d)
            if rel_d == "scripts/ops" or rel_d.startswith("scripts/ops/"):
                continue
            if os.path.islink(full_d):
                entries.append(rel_d)
            else:
                pruned_dirs.append(d)
        dirs[:] = pruned_dirs

        for f in files:
            rel_f = f if rel_cur == "." else f"{rel_cur}/{f}"
            if rel_f == "scripts/ops" or rel_f.startswith("scripts/ops/"):
                continue
            entries.append(rel_f)

    entries.sort(key=lambda p: p.encode("utf-8"))
    h = hashlib.sha256()
    for rel in entries:
        full = os.path.join(root_dir, rel)
        st = os.lstat(full)
        if stat.S_ISLNK(st.st_mode):
            target = os.readlink(full)
            resolved = os.path.realpath(full)
            if not (resolved == real_root or resolved.startswith(real_root + os.sep)):
                raise RuntimeError(f"Escaping symlink in {root_dir}: {rel} -> {resolved}")
            rec = b"l\x000\x00" + rel.encode("utf-8") + b"\x00" + target.encode("utf-8") + b"\x00"
        elif stat.S_ISREG(st.st_mode):
            exec_bit = b"1" if (st.st_mode & 0o111) else b"0"
            file_sha = sha256_file(full).encode("ascii")
            rec = b"f\x00" + exec_bit + b"\x00" + rel.encode("utf-8") + b"\x00" + file_sha + b"\x00"
        else:
            raise RuntimeError(f"Unsupported file type in {root_dir}: {rel}")
        h.update(rec)
    return h.hexdigest()


def cmd_hash(args: argparse.Namespace) -> int:
    print(compute_deployed_hash(args.dir))
    return 0


def _copy_tree_safe(src_dir: str, dst_dir: str, root_real: str, overwrite_warn: bool) -> None:
    os.makedirs(dst_dir, mode=0o755, exist_ok=True)
    for name in sorted(os.listdir(src_dir)):
        src_item = os.path.join(src_dir, name)
        dst_item = os.path.join(dst_dir, name)
        st = os.lstat(src_item)
        if stat.S_ISLNK(st.st_mode):
            target = os.readlink(src_item)
            # Check where symlink would resolve inside dst_dir
            probe = os.path.realpath(os.path.join(dst_dir, target))
            if not (probe == root_real or probe.startswith(root_real + os.sep)):
                raise RuntimeError(f"Refusing symlink escaping plugin root: {src_item} -> {target}")
            if os.path.lexists(dst_item):
                os.unlink(dst_item)
            os.symlink(target, dst_item)
        elif stat.S_ISDIR(st.st_mode):
            if os.path.islink(dst_item):
                raise RuntimeError(f"Destination dir is a symlink: {dst_item}")
            _copy_tree_safe(src_item, dst_item, root_real, overwrite_warn)
        elif stat.S_ISREG(st.st_mode):
            if overwrite_warn and os.path.lexists(dst_item):
                print(
                    f"[stage] Keeping user scripts/ops file over upstream collision: {dst_item}",
                    file=sys.stderr,
                )
                os.unlink(dst_item)
            mode = st.st_mode & 0o777
            in_fd = os.open(src_item, os.O_RDONLY | os.O_NOFOLLOW)
            try:
                out_fd = os.open(
                    dst_item, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, mode
                )
                try:
                    while True:
                        buf = os.read(in_fd, 65536)
                        if not buf:
                            break
                        _write_all(out_fd, buf)
                    os.fchmod(out_fd, mode)
                finally:
                    os.close(out_fd)
            finally:
                os.close(in_fd)
        else:
            raise RuntimeError(f"Unsupported entry in copy: {src_item}")


def cmd_stage(args: argparse.Namespace) -> int:
    release = os.path.abspath(args.release)
    stage = os.path.abspath(args.stage)
    if os.path.lexists(stage):
        raise RuntimeError(f"Staging directory already exists (fail-closed): {stage}")

    os.makedirs(stage, mode=0o755, exist_ok=False)
    try:
        stage_real = os.path.realpath(stage)
        _copy_tree_safe(release, stage, stage_real, overwrite_warn=False)
        if args.ops_from and os.path.lexists(args.ops_from):
            if os.path.islink(args.ops_from) or not os.path.isdir(args.ops_from):
                raise RuntimeError(f"Refusing non-directory or symlink scripts/ops: {args.ops_from}")
            ops_dst = os.path.join(stage, "scripts", "ops")
            os.makedirs(os.path.dirname(ops_dst), mode=0o755, exist_ok=True)
            _copy_tree_safe(args.ops_from, ops_dst, stage_real, overwrite_warn=True)
    except Exception:
        shutil.rmtree(stage, ignore_errors=True)
        raise
    print(stage)
    return 0


def _renameat2(old: str, new: str, flags: int) -> None:
    arch = platform.machine().lower()
    sys_no = SYS_RENAMEAT2.get(arch)
    if sys_no is None:
        raise OSError(errno.ENOSYS, "renameat2 syscall number unknown for arch")
    libc = ctypes.CDLL(None, use_errno=True)
    res = libc.syscall(
        ctypes.c_long(sys_no),
        ctypes.c_int(AT_FDCWD),
        ctypes.c_char_p(os.fsencode(old)),
        ctypes.c_int(AT_FDCWD),
        ctypes.c_char_p(os.fsencode(new)),
        ctypes.c_uint(flags),
    )
    if res != 0:
        err = ctypes.get_errno()
        raise OSError(err, os.strerror(err))


def _rename_noreplace(src: str, dst: str) -> None:
    try:
        _renameat2(src, dst, RENAME_NOREPLACE)
    except OSError as exc:
        if exc.errno in (errno.ENOSYS, errno.EINVAL, errno.ENOTSUP):
            if os.path.lexists(dst):
                raise FileExistsError(errno.EEXIST, os.strerror(errno.EEXIST), dst)
            os.rename(src, dst)
        else:
            raise


def cmd_swap(args: argparse.Namespace) -> int:
    stage = os.path.abspath(args.stage)
    target = os.path.abspath(args.target)
    old_backup = f"{target}.agy-old"

    if os.path.lexists(old_backup):
        raise RuntimeError(f"Stale .agy-old directory exists (fail-closed): {old_backup}")
    if not os.path.isdir(stage) or os.path.islink(stage):
        raise RuntimeError(f"Invalid staging dir: {stage}")

    parent = os.path.dirname(target)
    os.makedirs(parent, mode=0o755, exist_ok=True)

    if not os.path.lexists(target):
        _rename_noreplace(stage, target)
        fsync_dir(parent)
        return 0

    try:
        _renameat2(stage, target, RENAME_EXCHANGE)
        fsync_dir(parent)
        shutil.rmtree(stage)
        return 0
    except OSError as exc:
        if exc.errno not in (errno.ENOSYS, errno.EINVAL, errno.ENOTSUP):
            raise

    # Safe 2-step fallback when RENAME_EXCHANGE is unsupported on the filesystem
    _rename_noreplace(target, old_backup)
    fsync_dir(parent)
    try:
        _rename_noreplace(stage, target)
        fsync_dir(parent)
    except Exception:
        if not os.path.lexists(target) and os.path.lexists(old_backup):
            os.rename(old_backup, target)
            fsync_dir(parent)
        raise
    shutil.rmtree(old_backup)
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Safe Studio ZIP & dir swap utility")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_ext = sub.add_parser("extract")
    p_ext.add_argument("--zip", required=True)
    p_ext.add_argument("--sha256", required=True)
    p_ext.add_argument("--version", required=True)
    p_ext.add_argument("--dest", required=True)
    p_ext.add_argument("--max-entries", type=int, default=DEFAULT_MAX_ENTRIES)
    p_ext.add_argument("--max-bytes", type=int, default=DEFAULT_MAX_BYTES)

    p_hash = sub.add_parser("hash")
    p_hash.add_argument("--dir", required=True)

    p_stage = sub.add_parser("stage")
    p_stage.add_argument("--release", required=True)
    p_stage.add_argument("--stage", required=True)
    p_stage.add_argument("--ops-from", default="")

    p_swap = sub.add_parser("swap")
    p_swap.add_argument("--stage", required=True)
    p_swap.add_argument("--target", required=True)

    args = parser.parse_args()
    try:
        if args.cmd == "extract":
            return cmd_extract(args)
        if args.cmd == "hash":
            return cmd_hash(args)
        if args.cmd == "stage":
            return cmd_stage(args)
        if args.cmd == "swap":
            return cmd_swap(args)
    except Exception as exc:
        print(f"[extract-studio-zip] ERROR: {exc}", file=sys.stderr)
        return 1
    return 1


if __name__ == "__main__":
    sys.exit(main())
