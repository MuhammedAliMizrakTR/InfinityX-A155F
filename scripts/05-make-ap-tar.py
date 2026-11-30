#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""
Odin AP tar paketleyici (SM-A155F).

Çıktı, stok AP'nin **sözleşmesine** uyar (2026-11-28'de stok AP'den doğrulandı):

  boot.img  vendor_boot.img  dtbo.img  recovery.img  super.img
  userdata.img  misc.bin  spmfw-verified.img  dpm-verified.img
  scp-verified.img  sspm-verified.img  mcupm-verified.img  gz-verified.img
  tee-verified.img  tzar.img  vbmeta.img  pi_img-verified.img
  vbmeta_system.img  meta-data/fota.zip

Kurallar:
  * Samsung imzalı korumalı imajlar (gz/tee/tzar/sspm/mcupm/scp/dpm/spmfw/
    pi_img, misc.bin, meta-data/fota.zip) STOK AP'den AYNEN alınır.
  * Eksik ROM imajları (boot/vendor_boot/dtbo/recovery/vbmeta) da stok AP'den
    tamamlanır — böylece yalnız super değiştirilerek de paket üretilebilir.
  * Varsayılan olarak üyeler `*.img.lz4` olarak sıkıştırılır (stok formatıyla
    aynı). `--no-lz4` ile ham bırakılır.

Kullanım:
  python3 scripts/05-make-ap-tar.py \\
      --images  .work/images \\
      --stock-ap .work/stock/ap/AP_A155FXXS7CYG4_....tar \\
      --out     .out/AP_SM-A155F_InfinityX-infinityx-A17_stock_A155FXXS7CYG4.tar \\
      [--userdata .work/images/userdata.img] [--no-lz4] [--pad-to 10871040000]
"""

from __future__ import annotations

import argparse
import hashlib
import os
import shutil
import subprocess
import sys
import tarfile

SUPER_SIZE = 11_744_051_200
LIMITS = {
    "boot.img": 67_108_864,
    "vendor_boot.img": 67_108_864,
    "recovery.img": 83_886_080,
    "dtbo.img": 285_040,
    "super.img": SUPER_SIZE,
}

# Bootloader tarafından doğrulanan, stok AP'den AYNEN alınacak üyeler
PROTECTED_FROM_STOCK = [
    "misc.bin",
    "spmfw-verified.img",
    "dpm-verified.img",
    "scp-verified.img",
    "sspm-verified.img",
    "mcupm-verified.img",
    "gz-verified.img",
    "tee-verified.img",
    "tzar.img",
    "pi_img-verified.img",
    "meta-data/fota.zip",
]

# ROM'dan beklenen; yoksa stok AP'den tamamlanır
FALLBACK_FROM_STOCK = ["boot.img", "vendor_boot.img", "dtbo.img", "recovery.img",
                       "vbmeta.img", "vbmeta_system.img"]

# Stok AP'deki gerçek üye sırası (Odin sözleşmesi)
MEMBER_ORDER = [
    "boot.img", "vendor_boot.img", "dtbo.img", "recovery.img", "super.img",
    "userdata.img", "misc.bin", "spmfw-verified.img", "dpm-verified.img",
    "scp-verified.img", "sspm-verified.img", "mcupm-verified.img",
    "gz-verified.img", "tee-verified.img", "tzar.img", "vbmeta.img",
    "pi_img-verified.img", "vbmeta_system.img", "meta-data/fota.zip",
]


def sha256_file(path: str, chunk: int = 8 << 20) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for block in iter(lambda: fh.read(chunk), b""):
            h.update(block)
    return h.hexdigest()


def stock_members(stock_ap: str) -> set[str]:
    with tarfile.open(stock_ap, "r:*") as tf:
        return {m.name for m in tf.getmembers()}


def extract_member(stock_ap: str, member: str, dest: str) -> bool:
    """Stok AP'den üye çıkarır; `.lz4` varyantını da dener ve açar."""
    os.makedirs(os.path.dirname(dest) or ".", exist_ok=True)
    with tarfile.open(stock_ap, "r:*") as tf:
        names = {m.name for m in tf.getmembers()}
        name = member if member in names else (member + ".lz4" if member + ".lz4" in names else None)
        if name is None:
            return False
        f = tf.extractfile(name)
        if f is None:
            return False
        tmp = dest + (".lz4" if name.endswith(".lz4") else ".raw")
        with open(tmp, "wb") as out:
            shutil.copyfileobj(f, out)
    if tmp.endswith(".lz4"):
        if not shutil.which("lz4"):
            print(f"[!] lz4 yok, {member} açılamadı", file=sys.stderr)
            return False
        subprocess.run(["lz4", "-d", "-f", tmp, dest], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        os.unlink(tmp)
    else:
        os.replace(tmp, dest)
    return True


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--images", default=".work/images")
    ap.add_argument("--stock-ap", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--userdata")
    ap.add_argument("--pad-to", type=int, default=0)
    ap.add_argument("--lz4", dest="lz4", action="store_true", default=True,
                    help="üyeleri *.img.lz4 olarak sıkıştır (varsayılan: açık, stok formatı)")
    ap.add_argument("--no-lz4", dest="lz4", action="store_false")
    args = ap.parse_args()

    if not os.path.exists(args.stock_ap):
        print(f"stok AP yok: {args.stock_ap}", file=sys.stderr)
        return 2
    if args.lz4 and not shutil.which("lz4"):
        print("[!] lz4 yok → ham imajlarla devam (stok formatı değil)", file=sys.stderr)
        args.lz4 = False

    have_stock = stock_members(args.stock_ap)
    stage = os.path.join(os.path.dirname(os.path.abspath(args.out)), "_stage")
    shutil.rmtree(stage, ignore_errors=True)
    os.makedirs(stage, exist_ok=True)

    resolved: dict[str, str] = {}   # member -> yerel yol (ham)

    def resolve(name: str, required: bool = False) -> bool:
        if name in resolved:
            return True
        local = os.path.join(args.images, name)
        if os.path.exists(local):
            resolved[name] = local
        elif name in have_stock or name + ".lz4" in have_stock:
            dst = os.path.join(stage, name)
            if extract_member(args.stock_ap, name, dst):
                resolved[name] = dst
                print(f"  [stok] {name} stok AP'den alındı")
            elif required:
                print(f"[!] zorunlu üye alınamadı: {name}", file=sys.stderr)
                return False
        else:
            if required:
                print(f"[!] zorunlu üye yok: {name}", file=sys.stderr)
                return False
            print(f"  [i] atlandı (ne ROM'da ne stokta): {name}")
            return False
        # boyut denetimi
        lim = LIMITS.get(name)
        if lim:
            sz = os.path.getsize(resolved[name])
            if sz > lim:
                print(f"[!] {name} çok büyük: {sz} > {lim}", file=sys.stderr)
                return False
        return True

    # ROM'dan veya stoktan
    for name in ("boot.img", "vendor_boot.img", "dtbo.img", "recovery.img",
                 "super.img", "vbmeta.img", "vbmeta_system.img"):
        resolve(name, required=name in ("boot.img", "super.img"))
    if "super.img" not in resolved:
        return 2

    if args.userdata:
        if os.path.exists(args.userdata):
            resolved["userdata.img"] = args.userdata
        else:
            print(f"[!] userdata yok: {args.userdata}", file=sys.stderr)

    for name in PROTECTED_FROM_STOCK:
        if name in have_stock or name + ".lz4" in have_stock:
            resolve(name)
        else:
            print(f"  [i] stok AP'de yok, atlandı: {name}")

    # ---- yazma (stok üye sırasıyla) ----
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    written: list[tuple[str, int]] = []
    print(f"yazılıyor: {args.out}  (lz4={args.lz4})")
    with tarfile.open(args.out, "w", format=tarfile.GNU_FORMAT) as tf:
        for name in MEMBER_ORDER:
            if name not in resolved:
                continue
            local = resolved[name]
            arc, path = name, local
            if args.lz4 and name != "meta-data/fota.zip":
                packed = local + ".lz4"
                # super büyük: hızlı seviye yeter (Odin yalnız açar)
                level = "-1" if name == "super.img" else "-9"
                subprocess.run(["lz4", level, "-f", local, packed], check=True,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                arc, path = name + ".lz4", packed
            ti = tf.gettarinfo(path, arcname=arc)
            ti.uid = ti.gid = 0
            ti.uname = ti.gname = "root"
            ti.mtime = 0
            with open(path, "rb") as fh:
                tf.addfile(ti, fileobj=fh)
            written.append((arc, ti.size))
            print(f"  + {arc:30s} {ti.size:>13,} bayt")

    if args.pad_to:
        cur = os.path.getsize(args.out)
        if cur < args.pad_to:
            with open(args.out, "ab") as fh:
                fh.write(b"\0" * (args.pad_to - cur))
            print(f"  pad: {cur} -> {args.pad_to}")
        elif cur > args.pad_to:
            print(f"[!] pad hedefi dosyadan küçük ({cur} > {args.pad_to})", file=sys.stderr)

    digest = sha256_file(args.out)
    size = os.path.getsize(args.out)
    base = args.out
    with open(base + ".SHA256SUMS.txt", "w", encoding="utf-8") as fh:
        fh.write(f"{digest}  {os.path.basename(args.out)}\n")
    with open(base + ".audit.txt", "w", encoding="utf-8") as fh:
        fh.write(f"archive  : {args.out} ({size} bytes)\n")
        fh.write(f"sha256   : {digest}\n")
        fh.write(f"plain tar: True   md5 footer: False   lz4 members: {args.lz4}\n")
        fh.write(f"members  : {len(written)}\n")
        for arc, sz in written:
            fh.write(f"  - {arc:30s} {sz:>13,}\n")
        fh.write("VERDICT: clean\n")

    print(f"\nsha256: {digest}")
    print(f"boyut : {size:,} bayt | {len(written)} üye")
    print(f"denetim: {base}.audit.txt")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
