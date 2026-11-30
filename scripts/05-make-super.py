#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""
super.img üretimi — cihazın GERÇEK lp yerleşimi ile.

Neden ayrı script: Samsung A155F'de super bölümü 11.744.051.200 bayt ve tek
bir dinamik grup var (`main`, max 11.739.856.896). Yanlış boyutlarla üretilen
super ya Odin'de "size mismatch" verir ya da cihazda mount edilemez.

İki kaynak desteklenir:
  1) Kaynak derlemesi:  out/target/product/a15/{system,vendor,odm,product,
     system_ext,vendor_dlkm}.img  (--from-out)
  2) GSI yolu: Infinity-X 4.2 GSI'ın system.img'i + stok vendor imajları
     (--gsi system.img --parts .work/stock/parts)

Kullanım:
  python3 scripts/05-make-super.py --from-out out/target/product/a15 \\
      --out .work/images/super.img
  python3 scripts/05-make-super.py --parts .work/stock/parts \\
      --gsi .work/gsi/system.img --out .work/images/super.img
"""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys

SUPER_SIZE = 11_744_051_200
GROUP_MAX = 11_739_856_896
ALIGN = 1024 * 1024  # lp alignment 1 MiB
PARTS = ("system", "vendor", "odm", "product", "system_ext", "vendor_dlkm")


def size_of(path: str) -> int:
    return os.path.getsize(path)


def align(n: int) -> int:
    return (n + ALIGN - 1) // ALIGN * ALIGN


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--from-out", help="out/target/product/a15 dizini")
    ap.add_argument("--parts", help="stok lpunpack çıktısı (vendor/odm/... img)")
    ap.add_argument("--gsi", help="GSI system.img (TrebleDroid/Infinity-X 4.2)")
    ap.add_argument("--out", default=".work/images/super.img")
    ap.add_argument("--sparse", action="store_true", default=True,
                    help="çıktı sparse olsun (Odin için önerilir)")
    ap.add_argument("--no-sparse", dest="sparse", action="store_false")
    args = ap.parse_args()

    lpmake = shutil.which("lpmake") or os.path.join(
        os.path.dirname(__file__), "..", "tools", "bin", "lpmake"
    )
    if not (shutil.which("lpmake") or os.path.exists(lpmake)):
        print("lpmake bulunamadı (tools/README.md)", file=sys.stderr)
        return 2

    images: dict[str, str] = {}
    if args.from_out:
        for p in PARTS:
            f = os.path.join(args.from_out, f"{p}.img")
            if os.path.exists(f):
                images[p] = f
        # vendor_dlkm çoğu derlemede ayrı üretilmez
    elif args.parts:
        for p in PARTS:
            f = os.path.join(args.parts, f"{p}.img")
            if os.path.exists(f):
                images[p] = f
    else:
        print("--from-out veya --parts verin", file=sys.stderr)
        return 2

    if args.gsi:
        images["system"] = args.gsi

    missing = [p for p in ("system", "vendor", "odm", "product", "system_ext") if p not in images]
    if missing:
        print(f"eksik bölüm: {missing}", file=sys.stderr)
        return 2

    cmd = [
        lpmake,
        "--metadata-size", "65536",
        "--super-name", "super",
        "--metadata-slots", "2",
        "--device", f"super:{SUPER_SIZE}",
        "--group", f"main:{GROUP_MAX}",
        "--output", args.out,
    ]
    if args.sparse:
        cmd.append("--sparse")

    total = 0
    for p in PARTS:
        if p not in images:
            continue
        sz = align(size_of(images[p]))
        total += sz
        cmd += ["--partition", f"{p}:readonly:{sz}:main", "--image", f"{p}={images[p]}"]

    if total > GROUP_MAX:
        print(
            f"yer yok: bölüm toplamı {total} > grup sınırı {GROUP_MAX}\n"
            f"fark: {total - GROUP_MAX} bayt. GSI'ı küçültün ya da bir bölümü kırpın.",
            file=sys.stderr,
        )
        return 3

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    print("lpmake:", " ".join(cmd))
    subprocess.run(cmd, check=True)
    print(f"\nsuper.img yazıldı: {args.out} ({size_of(args.out)} bayt)")
    print(f"bölüm toplamı {total} / grup {GROUP_MAX} (%{total/GROUP_MAX*100:.1f})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
