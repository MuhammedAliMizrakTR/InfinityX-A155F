#!/usr/bin/env python3
"""31-partition-size.py — avbtool "partition size 4096'nın katı değil" hatasını çözer.

Belirti:
  FAILED: out/target/product/a15/dtbo.img
  avbtool: Partition size of 285040 is not a multiple of the image block size 4096.

Sebep: BoardConfig'teki `*_PARTITION_SIZE` değeri blok boyutunun katı değil
(çoğu zaman değer, imajın kendi boyutundan kopyalanmış oluyor).

Çözüm: değeri yukarı yuvarlar (285040 → 286720). Bölüm zaten çok daha büyük
olduğu için (Samsung dtbo/boot bölümleri MB mertebesinde) bu güvenlidir.

Kullanım:
  31-partition-size.py --src ~/infinity-x --size 285040 [--block 4096] [--dry-run]
  31-partition-size.py --src ~/infinity-x --all          # tüm *_PARTITION_SIZE'ları tara
"""
import argparse
import os
import re
import shutil
import sys

MARK = "# [a15-partsize]"
VAR_RE = re.compile(r"^\s*(BOARD_[A-Z0-9_]*PARTITION_SIZE)\s*(\?=|:=|\+=|=)\s*([0-9]+)\s*$")


def find_boardconfigs(src):
    out = []
    for root, dirs, files in os.walk(src):
        if "/out" in root or "/.repo" in root:
            dirs[:] = [d for d in dirs if d not in ("out", ".repo", ".git")]
            continue
        dirs[:] = [d for d in dirs if d not in ("out", ".repo", ".git")]
        for f in files:
            if f == "BoardConfig.mk" or f.endswith("BoardConfig.mk"):
                out.append(os.path.join(root, f))
        if root.count(os.sep) - src.count(os.sep) > 6:
            dirs[:] = []
    return sorted(set(out))


def round_up(v, block):
    return -(-v // block) * block


def process(path, size, block, dry, fix_all):
    try:
        with open(path, errors="replace") as fh:
            lines = fh.readlines()
    except OSError:
        return []
    changes = []
    for i, line in enumerate(lines):
        m = VAR_RE.match(line.rstrip("\n"))
        if not m:
            continue
        var, op, val = m.group(1), m.group(2), int(m.group(3))
        if fix_all:
            if val % block == 0 or val == 0:
                continue
        else:
            if val != size:
                continue
        new = round_up(val, block)
        if new == val:
            continue
        changes.append((i, var, val, new))
        if not dry:
            lines[i] = f"{var} {op} {new}   {MARK} (önce {val}, 4096 katı)\n"
    if changes and not dry:
        bak = path + ".bak-partsize"
        if not os.path.exists(bak):
            shutil.copy2(path, bak)
        with open(path, "w") as fh:
            fh.writelines(lines)
    return changes


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=os.environ.get("ANDROID_BUILD_TOP", os.path.expanduser("~/infinity-x")))
    ap.add_argument("--size", type=int, help="hata mesajındaki bölüm boyutu")
    ap.add_argument("--block", type=int, default=4096)
    ap.add_argument("--all", action="store_true", help="tüm PARTITION_SIZE değerlerini hizala")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--avb-off", action="store_true",
                    help="BOARD_AVB_ENABLE'ı false yap (footer sığmıyorsa)")
    a = ap.parse_args()

    if a.avb_off:
        n = 0
        for cfg in find_boardconfigs(a.src):
            try:
                with open(cfg, errors="replace") as fh:
                    txt = fh.readlines()
            except OSError:
                continue
            for i, line in enumerate(txt):
                m = re.match(r"^\s*BOARD_AVB_ENABLE\s*:?=\s*(\S+)", line)
                if m and m.group(1).startswith("true"):
                    if not a.dry_run:
                        bak = cfg + ".bak-partsize"
                        if not os.path.exists(bak):
                            shutil.copy2(cfg, bak)
                        txt[i] = f"BOARD_AVB_ENABLE := false   {MARK} (avbtool footer sığmıyor)\n"
                    print(f"  {'▸' if a.dry_run else '✓'} {os.path.relpath(cfg, a.src)}: BOARD_AVB_ENABLE true → false")
                    n += 1
                    if not a.dry_run:
                        with open(cfg, "w") as fh:
                            fh.writelines(txt)
                    break
        if n == 0:
            print("  ! BOARD_AVB_ENABLE := true bulunamadı")
            return 1
        return 0

    if not a.all and not a.size:
        print("✗ --size ya da --all gerekli", file=sys.stderr)
        return 2

    configs = find_boardconfigs(a.src)
    total = 0
    for cfg in configs:
        ch = process(cfg, a.size, a.block, a.dry_run, a.all)
        for i, var, old, new in ch:
            rel = os.path.relpath(cfg, a.src)
            print(f"  {'▸' if a.dry_run else '✓'} {rel}: {var} {old} → {new}")
            total += 1
    if total == 0:
        print("  ! değişecek satır yok (değer zaten hizalı ya da değişken bulunamadı)")
        return 1
    print(f"  {'dry-run: ' if a.dry_run else ''}{total} değer güncellendi "
          f"({len(configs)} BoardConfig tarandı)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
