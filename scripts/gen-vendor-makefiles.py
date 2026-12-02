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

VINTF_MANIFEST_RE = re.compile(r"(^|/)etc/vintf/manifest/[^/]+\.xml$")
VINTF_MATRIX_RE = re.compile(r"(^|/)etc/vintf/compatibility_matrix[^/]*\.xml$")


def is_vintf_manifest(src: str) -> bool:
    return bool(VINTF_MANIFEST_RE.search(src))


def is_odm_vintf(src: str) -> bool:
    """ODM bölümündeki vintf/manifest xml'leri → ODM_MANIFEST_FILES."""
    return src.startswith("odm/") and ("/etc/vintf/" in src or src.startswith("odm/etc/manifest"))


def is_vintf_matrix(src: str) -> bool:
    return bool(VINTF_MATRIX_RE.search(src))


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

    # AOSP kati: "VINTF metadata found in PRODUCT_COPY_FILES" → HATA.
    # Manifest/matrix XML'leri DEVICE_MANIFEST_FILE / DEVICE_MATRIX_FILE ile
    # kurulur (otomatik olarak /vendor/etc/vintf/ altına iner).
    odm_vintf = [src for src, _ in entries if is_odm_vintf(src)]
    vintf_manifests = [src for src, _ in entries if is_vintf_manifest(src) and not is_odm_vintf(src)]
    vintf_matrices = [src for src, _ in entries if is_vintf_matrix(src)]
    # APK'lar PRODUCT_COPY_FILES'a konamaz (kati hatası) → BUILD_PREBUILT modülü
    apk_entries = [(s_, d_) for s_, d_ in entries if is_apk(s_)]
    if apk_entries:
        entries = [(s_, d_) for s_, d_ in entries if not is_apk(s_)]

    if odm_vintf:
        entries = [(s_, d_) for s_, d_ in entries if not is_odm_vintf(s_)]
    if vintf_manifests or vintf_matrices or odm_vintf:
        # sadece vintf xml'ler çıkar; Not: eşleşenler ikisine birden giremez
        entries = [(s_, d_) for s_, d_ in entries
                   if not (is_vintf_manifest(s_) or is_vintf_matrix(s_) or is_odm_vintf(s_))]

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

    def _vintf_block(var: str, files: list[str], comment: str) -> str:
        if not files:
            return ""
        head = "# %s\n# (PRODUCT_COPY_FILES'a konulamaz: kati reddeder)\n%s += \\\n" % (comment, var)
        body = " \\\n".join(
            "    vendor/%s/%s/proprietary/%s" % (args.vendor, args.device, f) for f in sorted(files)
        )
        return head + body + "\n\n"

    vintf_txt = (
        _vintf_block("DEVICE_MANIFEST_FILE", vintf_manifests,
                     "VINTF manifest'leri (vendor/etc/vintf/manifest/*.xml)")
        + _vintf_block("DEVICE_MATRIX_FILE", vintf_matrices,
                       "VINTF compatibility matrix (vendor/etc/vintf/compatibility_matrix*.xml)")
        + _vintf_block("ODM_MANIFEST_FILES", odm_vintf,
                       "ODM VINTF manifest'leri (odm/etc/vintf/*.xml)")
    )

    with open(os.path.join(args.out, "BoardConfigVendor.mk"), "w", encoding="utf-8") as fh:
        fh.write(vintf_txt)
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

    # --- APK'lar: BUILD_PREBUILT modülleri ---------------------------------
    apk_modules = []
    if apk_entries:
        mk = ["#", "# Otomatik üretildi: scripts/gen-vendor-makefiles.py",
              "# APK'lar PRODUCT_COPY_FILES'a konamaz; BUILD_PREBUILT modülü olarak",
              "# kurulurlar (kati: 'Prebuilt apk found in PRODUCT_COPY_FILES').",
              "# SPDX-License-Identifier: Apache-2.0", "", "LOCAL_PATH := $(call my-dir)", ""]
        seen = set()
        for src, dst in apk_entries:
            name = os.path.basename(src)[:-4]
            if name in seen:
                continue
            seen.add(name)
            apk_modules.append(name)
            dst_dir = os.path.dirname(dst)          # ör. vendor/app/TetheringResOverlay
            part = partition_of(src)
            mk += [
                "include $(CLEAR_VARS)",
                "LOCAL_MODULE := %s" % name,
                "LOCAL_MODULE_CLASS := APPS",
                "LOCAL_MODULE_SUFFIX := .apk",
                "LOCAL_SRC_FILES := proprietary/%s" % src,
                "LOCAL_CERTIFICATE := PRESIGNED",
                "LOCAL_DEX_PREOPT := false",
                "LOCAL_MODULE_PATH := $(TARGET_OUT_%s)/%s" % (
                    {"vendor": "VENDOR", "odm": "ODM", "product": "PRODUCT",
                     "system_ext": "SYSTEM_EXT", "system": "SYSTEM"}.get(part, "VENDOR"),
                    dst_dir.split("/", 1)[1] if "/" in dst_dir else dst_dir),
                "include $(BUILD_PREBUILT)",
                "",
            ]
        with open(os.path.join(args.out, "apks.mk"), "w", encoding="utf-8") as fh:
            fh.write("\n".join(mk) + "\n")
        # a15-vendor.mk'ye PRODUCT_PACKAGES satırı
        with open(os.path.join(args.out, "%s-vendor.mk" % args.device), "a", encoding="utf-8") as fh:
            fh.write("\n# APK modülleri (vendor/%s/%s/apks.mk)\nPRODUCT_PACKAGES += %s\n"
                     % (args.vendor, args.device, " ".join(apk_modules)))
        print("APK modülleri: %s → apks.mk + PRODUCT_PACKAGES" % ", ".join(apk_modules))

    print("yazıldı: %s/%s-vendor.mk  (%d blob)" % (args.out, args.device, len(entries)))
    print("bölüm dağılımı:")
    for part, rows in by_part.items():
        print("  %-12s %4d" % (part, len(rows)))
    print("APK: %d" % len(apks))
    if vintf_manifests or vintf_matrices:
        print("VINTF: %d vendor manifest + %d odm manifest + %d matrix → BoardConfigVendor.mk"
              % (len(vintf_manifests), len(odm_vintf), len(vintf_matrices)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
