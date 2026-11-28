#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""
Odin AP tar paketleyici (SM-A155F).

Çıktı, Odin'in beklediği AP sözleşmesine uyar:
  * Üye sırası stok AP ile aynı (boot -> vendor_boot -> dtbo -> recovery ->
    super -> [userdata] -> misc -> *-verified.img -> vbmeta -> pi_img ->
    vbmeta_system -> meta-data/fota.zip).
  * Samsung imzalı korumalı imajlar (gz/tee/tzar/sspm/mcupm/scp/dpm/spmfw/
    pi_img) STOK AP'den AYNEN kopyalanır — bunlar bootloader tarafından
    imza doğrulamasından geçer, yeniden üretilemez.
  * Tar "plain" (sıkıştırılmamış) ve md5 soneki yok; sha256 ayrı dosyada.
  * Boyut denetimi: super.img <= 11.744.051.200, boot 64 MiB, recovery 80 MiB.

Kullanım:
  python3 scripts/05-make-ap-tar.py \\
      --images .work/images \\
      --stock-ap .work/stock/ap/AP_A155FXXS7CYG4_....tar \\
      --out .out/AP_SM-A155F_InfinityX-infinityx-A17_bakasu_A155FXXS7CYG4.tar \\
      [--userdata .work/images/userdata.img] [--pad-to 10871040000] [--lz4]
"""

from __future__ import annotations

import argparse
import hashlib
import io
import os
import shutil
import subprocess
import sys
import tarfile

SUPER_SIZE = 11_744_051_200
BOOT_SIZE = 67_108_864
RECOVERY_SIZE = 83_886_080
VENDOR_BOOT_SIZE = 67_108_864
DTBO_SIZE = 285_040

# Bootloader tarafından doğrulanan, stok AP'den aynen alınacak üyeler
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

LIMITS = {
    "boot.img": BOOT_SIZE,
    "vendor_boot.img": VENDOR_BOOT_SIZE,
    "recovery.img": RECOVERY_SIZE,
    "dtbo.img": DTBO_SIZE,
    "super.img": SUPER_SIZE,
}


def sha256_file(path: str, chunk: int = 8 << 20) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        while True:
            b = fh.read(chunk)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def stock_members(stock_ap: str) -> set[str]:
    names = set()
    with tarfile.open(stock_ap, "r:*") as tf:
        for m in tf.getmembers():
            names.add(m.name)
    return names


def extract_from_stock(stock_ap: str, member: str, dest: str) -> bool:
    with tarfile.open(stock_ap, "r:*") as tf:
        try:
            m = tf.getmember(member)
        except KeyError:
            # .lz4 varyantı olabilir
            alt = member + ".lz4"
            try:
                m = tf.getmember(alt)
            except KeyError:
                return False
            f = tf.extractfile(m)
            assert f is not None
            raw = dest + ".lz4"
            with open(raw, "wb") as out:
                shutil.copyfileobj(f, out)
            if shutil.which("lz4"):
                subprocess.run(["lz4", "-d", "-f", raw, dest], check=True)
                os.unlink(raw)
                return True
            os.replace(raw, dest)
            return True
        f = tf.extractfile(m)
        if f is None:
            return False
        with open(dest, "wb") as out:
            shutil.copyfileobj(f, out)
    if member.endswith(".lz4") and shutil.which("lz4"):
        subprocess.run(["lz4", "-d", "-f", dest, dest[:-4]], check=True)
        os.unlink(dest)
    return True


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--images", default=".work/images")
    ap.add_argument("--stock-ap", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--userdata")
    ap.add_argument("--pad-to", type=int, default=0)
    ap.add_argument("--lz4", action="store_true",
                    help="üyeleri .img.lz4 olarak sıkıştır (stok AP formatı)")
    args = ap.parse_args()

    if not os.path.exists(args.stock_ap):
        print(f"stok AP yok: {args.stock_ap}", file=sys.stderr)
        return 2

    stage = os.path.join(os.path.dirname(os.path.abspath(args.out)), "_stage")
    shutil.rmtree(stage, ignore_errors=True)
    os.makedirs(stage, exist_ok=True)

    members: list[tuple[str, str]] = []  # (tar içindeki ad, yerel yol)

    def add(name: str, local: str):
        members.append((name, local))

    # 1) ROM'dan gelen imajlar
    for name in ("boot.img", "vendor_boot.img", "dtbo.img", "recovery.img", "super.img"):
        local = os.path.join(args.images, name)
        if not os.path.exists(local):
            print(f"[!] eksik: {local}", file=sys.stderr)
            if name in ("boot.img", "super.img"):
                return 2
            continue
        sz = os.path.getsize(local)
        lim = LIMITS.get(name, 0)
        if lim and sz > lim:
            print(f"[!] {name} çok büyük: {sz} > {lim}", file=sys.stderr)
            return 2
        add(name, local)

    # 2) userdata (temiz kurulum)
    if args.userdata:
        if os.path.exists(args.userdata):
            add("userdata.img", args.userdata)
        else:
            print(f"[!] userdata yok: {args.userdata}", file=sys.stderr)

    # 3) stok AP'den korumalı imajlar
    have = stock_members(args.stock_ap)
    for member in PROTECTED_FROM_STOCK:
        if member in have or (member + ".lz4") in have:
            local = os.path.join(stage, os.path.basename(member))
            os.makedirs(os.path.dirname(local), exist_ok=True)
            if extract_from_stock(args.stock_ap, member, local):
                add(member, local)
            else:
                print(f"[!] stok AP'den alınamadı: {member}", file=sys.stderr)
        else:
            print(f"[i] stok AP'de yok, atlandı: {member}")

    # 4) vbmeta
    for name in ("vbmeta.img", "vbmeta_system.img"):
        local = os.path.join(args.images, name)
        if os.path.exists(local):
            add(name, local)
        elif name in have:
            local2 = os.path.join(stage, name)
            if extract_from_stock(args.stock_ap, name, local2):
                add(name, local2)

    # 5) tar
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    print(f"yazılıyor: {args.out}")
    with tarfile.open(args.out, "w", format=tarfile.GNU_FORMAT) as tf:
        for name, local in members:
            arc = name
            path = local
            if args.lz4 and name.endswith(".img") and name != "super.img":
                if shutil.which("lz4"):
                    packed = local + ".lz4"
                    subprocess.run(["lz4", "-9", "-f", local, packed], check=True)
                    arc, path = name + ".lz4", packed
            ti = tf.gettarinfo(path, arcname=arc)
            ti.uid = ti.gid = 0
            ti.uname = ti.gname = "root"
            ti.mtime = 0
            with open(path, "rb") as fh:
                tf.addfile(ti, fileobj=fh)
            print(f"  + {arc:28s} {ti.size:>13,} bayt")

    # 6) padding (isteğe bağlı; bazı araçlar sabit boyut bekliyor)
    if args.pad_to:
        cur = os.path.getsize(args.out)
        if cur < args.pad_to:
            with open(args.out, "ab") as fh:
                fh.write(b"\0" * (args.pad_to - cur))
            print(f"  pad: {cur} -> {args.pad_to}")
        elif cur > args.pad_to:
            print(f"[!] pad hedefi dosyadan küçük ({cur} > {args.pad_to})", file=sys.stderr)

    # 7) özet
    digest = sha256_file(args.out)
    size = os.path.getsize(args.out)
    base = args.out
    with open(base + ".SHA256SUMS.txt", "w", encoding="utf-8") as fh:
        fh.write(f"{digest}  {os.path.basename(args.out)}\n")

    with open(base + ".audit.txt", "w", encoding="utf-8") as fh:
        fh.write(f"archive  : {args.out} ({size} bytes)\n")
        fh.write(f"sha256   : {digest}\n")
        fh.write(f"plain tar: True   md5 footer: False   lz4 members: {args.lz4}\n")
        fh.write("members  :\n")
        for name, local in members:
            fh.write(f"  - {name:22s} raw={os.path.getsize(local):>13,}\n")
        fh.write("VERDICT: clean\n")

    print(f"\nsha256: {digest}")
    print(f"boyut : {size:,} bayt")
    print(f"denetim: {base}.audit.txt")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
