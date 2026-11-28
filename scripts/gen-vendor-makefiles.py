#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""
proprietary-files.txt  ->  vendor/samsung/a15/a15-vendor.mk  (+ BoardConfigVendor.mk)

Neden bu script var?
  LineageOS'un `extract_utils.sh` çıktısını üretmek için blob'ların (ELF
  başlıkları) yerinde olması gerekir. Biz blob'ları repoda tutmuyoruz; ama
  sandığımız yerleşim (hangi dosya hangi bölüme gider) `proprietary-files.txt`
  içinde zaten yazılı. Bu script o listeyi okuyup **tam** bir vendor makefile
  üretir: 2933 dosyanın tamamı, tek bir PRODUCT_COPY_FILES listesi olarak.

  PRODUCT_COPY_FILES kullanıyoruz çünkü:
    * vendor blob'ları derleme zamanında link edilmez (runtime, vendor namespace),
    * 32/64 lib ayrımı yoluyla zaten belli (lib/ vs lib64/),
    * ve böylece tek satır = tek blob; denetlemesi kolay.

  Modül tabanlı (BUILD_PREBUILT) üretim isteyen olursa klasik yol duruyor:
  `vendor/samsung/a15/extract-files.sh` (extract_utils, blob'lar yerindeyken).

Kullanım:
  python3 scripts/gen-vendor-makefiles.py \\
      --list vendor/samsung/a15/proprietary-files.txt \\
      --out  vendor/samsung/a15
"""

from __future__ import annotations

import argparse
import os
import re
import sys
from collections import Counter, OrderedDict

PARTITION_PREFIXES = ("vendor", "system_ext", "odm", "product", "system", "odm_dlkm", "vendor_dlkm")

COPY_OUT = {
    "system": "$(TARGET_COPY_OUT_SYSTEM)",
    "system_ext": "$(TARGET_COPY_OUT_SYSTEM_EXT)",
    "product": "$(TARGET_COPY_OUT_PRODUCT)",
    "vendor": "$(TARGET_COPY_OUT_VENDOR)",
    "odm": "$(TARGET_COPY_OUT_ODM)",
    "odm_dlkm": "$(TARGET_COPY_OUT_ODM_DLKM)",
    "vendor_dlkm": "$(TARGET_COPY_OUT_VENDOR_DLKM)",
}

# proprietary-files.txt satır sözdizimi (extract_utils):
#   path
#   path|SHA1
#   path:dest
#   path|SHA1:dest
#   -path                 (kaynaktan sil)
#   path;-other.so        (blob'un bağımlılığını zorla ekle/çıkar — şimdilik yok sayılır)
LINE_RE = re.compile(r"^(?P<path>[^#|;:]+?)(?:\|(?P<sha>[0-9a-fA-F]{40}))?(?::(?P<dest>.+))?$")


def parse(path: str) -> tuple[list[tuple[str, str]], list[str]]:
    entries: list[tuple[str, str]] = []
    sections: list[str] = []
    section = "misc"
    with open(path, "r", encoding="utf-8") as fh:
        for raw in fh:
            line = raw.rstrip("\n")
            if not line.strip():
                continue
            if line.lstrip().startswith("#"):
                title = line.lstrip("# ").strip()
                if title:
                    sections.append(title)
                    section = title
                continue
            if line.startswith("-"):
                # fixup / kaldırma satırı: bu ağaçta yok, ama olursa atla
                continue
            m = LINE_RE.match(line.strip())
            if not m:
                print(f"[!] ayrıştırılamadı: {line}", file=sys.stderr)
                continue
            src = m.group("path").strip()
            dst = (m.group("dest") or src).strip()
            entries.append((src, dst))
    return entries, sections


def partition_of(path: str) -> str:
    head = path.split("/", 1)[0]
    if head in PARTITION_PREFIXES:
        return head
    # lib/, lib64/, bin/ gibi çıplak yollar -> system
    return "system"


def is_apk(path: str) -> bool:
    return path.endswith((".apk", ".capex"))


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--list", default="vendor/samsung/a15/proprietary-files.txt")
    ap.add_argument("--out", default="vendor/samsung/a15")
    ap.add_argument("--device", default="a15")
    ap.add_argument("--vendor", default="samsung")
    args = ap.parse_args()

    entries, sections = parse(args.list)
    if not entries:
        print("liste boş", file=sys.stderr)
        return 1

    vendor_mk = [
        "#",
        "# Otomatik üretildi: scripts/gen-vendor-makefiles.py",
        "# Kaynak: %s (%d blob)" % (os.path.basename(args.list), len(entries)),
        "# ELLE DÜZENLEMEYİN — listeyi düzenleyip script'i yeniden çalıştırın.",
        "# SPDX-License-Identifier: Apache-2.0",
        "#",
        "",
        "PRODUCT_SOONG_NAMESPACES += vendor/%s/%s" % (args.vendor, args.device),
        "",
    ]
    apks = [src for src, _ in entries if is_apk(src)]
    vendor_mk.append("# APK'lar aşağıdaki PRODUCT_COPY_FILES listesinde; ayrı bir")
    vendor_mk.append("# BUILD_PREBUILT modülü tanımlanmadığı için PRODUCT_PACKAGES'e")
    vendor_mk.append("# eklenmezler (eklenirse soong 'unknown module' der).")
    vendor_mk.append("")

    # PRODUCT_COPY_FILES: bölüme göre grupla, sırayı koru
    by_part: "OrderedDict[str, list[str]]" = OrderedDict()
    for src, dst in entries:
        part = partition_of(src)
        by_part.setdefault(part, []).append((src, dst))

    vendor_mk.append("#")
    vendor_mk.append("# Proprietary blob'lar")
    vendor_mk.append("#")
    for part in ("system", "system_ext", "product", "vendor", "odm", "odm_dlkm", "vendor_dlkm"):
        rows = by_part.get(part)
        if not rows:
            continue
        vendor_mk.append("")
        vendor_mk.append("# --- %s (%d) ---" % (part, len(rows)))
        vendor_mk.append("PRODUCT_COPY_FILES += \\")
        lines = []
        for src, dst in rows:
            # extract_utils davranışı: hedef, bölüm öneki SOYULMUŞ yoldur
            rel = dst.split("/", 1)[1] if dst.startswith(part + "/") else dst
            src_path = "vendor/%s/%s/proprietary/%s" % (args.vendor, args.device, src)
            dst_path = "%s/%s" % (COPY_OUT[part], rel)
            lines.append("    %s:%s" % (src_path, dst_path))
        vendor_mk.append(" \\\n".join(lines))

    vendor_mk.append("")

    with open(os.path.join(args.out, "%s-vendor.mk" % args.device), "w", encoding="utf-8") as fh:
        fh.write("\n".join(vendor_mk) + "\n")

    with open(os.path.join(args.out, "BoardConfigVendor.mk"), "w", encoding="utf-8") as fh:
        fh.write(
            "# Otomatik üretildi: scripts/gen-vendor-makefiles.py\n"
            "# SPDX-License-Identifier: Apache-2.0\n"
            "#\n"
            "# Vendor bölümünde ekstra bir board ayarı yok: tüm blob'lar\n"
            "# PRODUCT_COPY_FILES ile yerleştiriliyor. Blob'ları önce\n"
            "# scripts/03-extract-blobs.sh ile vendor/%s/%s/proprietary/ altına çıkarın.\n"
            "\n"
            "TARGET_VENDOR_PATH := vendor/%s/%s\n"
            % (args.vendor, args.device, args.vendor, args.device)
        )

    print("yazıldı: %s/%s-vendor.mk  (%d blob)" % (args.out, args.device, len(entries)))
    print("bölüm dağılımı:")
    for part, rows in by_part.items():
        print("  %-12s %4d" % (part, len(rows)))
    print("APK: %d" % len(apks))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
