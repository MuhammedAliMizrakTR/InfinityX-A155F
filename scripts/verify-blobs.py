#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""
proprietary-files.txt <-> stok imajlar  çapraz denetim (cross-check).

Ne yapar:
  * Her satırı bölümüne (Audio/Camera/Fingerprint/...) göre gruplar.
  * Stok bölüm ağacında (mount edilmiş system/vendor/odm/product/system_ext)
    dosyanın var/yok olduğunu söyler.
  * Öncelikli özellikler için kapsam yüzdesi hesaplar:
        kamera, parmak izi, yüz, IMS/VoLTE, RIL/modem, BT, Wi-Fi, GNSS, NFC
  * Markdown rapor + JSON yazar.

Kullanım:
  python3 scripts/verify-blobs.py --stock .work/stock/mnt \\
      --list vendor/samsung/a15/proprietary-files.txt \\
      --report .work/reports/blob-coverage.md
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
from collections import Counter, OrderedDict, defaultdict

PARTITIONS = ("system", "system_ext", "product", "vendor", "odm", "vendor_dlkm")

FEATURES = OrderedDict(
    [
        ("Kamera (HAL + MTK türevleri)", r"camera|unihal|arcsoft|mtkcam|lib3a|isphal|atms"),
        ("Parmak izi", r"fingerprint|biometric"),
        ("Yüz tarama", r"face|securebiometric|iris"),
        ("IMS / VoLTE", r"ims|volte|rcs|virtual-spn|carrier"),
        ("RIL / modem", r"\bril\b|radio|modem|nvram|mux|ccci|sim"),
        ("Bluetooth", r"bluetooth|libbt|bt_|a2dp|hci"),
        ("Wi-Fi", r"wifi|wlan|wpa|p2p|nan|hostapd"),
        ("GNSS", r"gnss|gps|agps|epo"),
        ("NFC", r"nfc|ese|hce|sec_nfc"),
        ("Ses", r"audio|sound|acdb|alsa|halaidl|secaudio"),
        ("Ekran / GPU", r"gralloc|composer|display|pq_|hwm|mali|gpu"),
        ("DRM / Widevine", r"drm|widevine|clearkey|securevideo"),
    ]
)


def parse_list(path: str):
    """-> [(section, src, dst)]"""
    out = []
    section = "(basliksiz)"
    with open(path, encoding="utf-8") as fh:
        for raw in fh:
            line = raw.rstrip("\n")
            if not line.strip():
                continue
            if line.lstrip().startswith("#"):
                section = line.lstrip("# ").strip() or section
                continue
            if line.startswith("-"):
                continue
            src = line.split("|")[0].split(":")[0].strip()
            if src:
                out.append((section, src, src))
    return out


def locate(root: str, rel: str) -> str | None:
    head = rel.split("/", 1)[0]
    if head in PARTITIONS and "/" in rel:
        cand = os.path.join(root, head, rel.split("/", 1)[1])
        return cand if os.path.exists(cand) else None
    for part in PARTITIONS:
        cand = os.path.join(root, part, rel)
        if os.path.exists(cand):
            return cand
    return None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--stock", default=".work/stock/mnt")
    ap.add_argument("--list", default="vendor/samsung/a15/proprietary-files.txt")
    ap.add_argument("--report", default=".work/reports/blob-coverage.md")
    ap.add_argument("--json", default=".work/reports/blob-coverage.json")
    args = ap.parse_args()

    if not os.path.isdir(args.stock):
        print(f"[!] stok ağaç yok: {args.stock} (02-unpack-stock.sh + mount gerekli)", file=sys.stderr)
        return 2

    entries = parse_list(args.list)
    total = len(entries)
    per_section_total = Counter(s for s, _, _ in entries)
    per_section_ok = Counter()
    missing = defaultdict(list)
    checked = 0

    for section, src, _ in entries:
        checked += 1
        if locate(args.stock, src):
            per_section_ok[section] += 1
        else:
            missing[section].append(src)

    missing_total = sum(len(v) for v in missing.values())
    ok_total = total - missing_total

    # özellik kapsamı
    feature_stats = OrderedDict()
    for name, pat in FEATURES.items():
        rx = re.compile(pat, re.I)
        hits = [(s, p) for s, p, _ in entries if rx.search(p)]
        ok = sum(1 for s, p in hits if locate(args.stock, p))
        feature_stats[name] = (ok, len(hits))

    os.makedirs(os.path.dirname(os.path.abspath(args.report)), exist_ok=True)
    os.makedirs(os.path.dirname(os.path.abspath(args.json)), exist_ok=True)
    with open(args.report, "w", encoding="utf-8") as fh:
        w = fh.write
        w("# A155F blob çapraz denetim raporu\n\n")
        w("| | |\n|---|---|\n")
        w(f"| Liste | `{args.list}` |\n")
        w(f"| Stok kök | `{args.stock}` |\n")
        w(f"| Toplam satır | {total} |\n")
        w(f"| Bulunan | {ok_total} ({ok_total/max(total,1)*100:.1f}%) |\n")
        w(f"| Eksik | {missing_total} |\n\n")

        w("## Öncelikli özellik kapsamı\n\n")
        w("| Özellik | Var | Liste | Kapsam |\n|---|---|---|---|\n")
        for name, (ok, n) in feature_stats.items():
            pct = (ok / n * 100) if n else 0.0
            flag = "OK" if ok == n else ("KISMEN" if ok else "YOK")
            w(f"| {name} | {ok} | {n} | {pct:.0f}% {flag} |\n")

        w("\n## Bölüm bazında\n\n")
        w("| Bölüm | Var | Toplam | Eksik |\n|---|---|---|---|\n")
        for sec, n in per_section_total.items():
            ok = per_section_ok[sec]
            w(f"| {sec} | {ok} | {n} | {n-ok} |\n")

        if missing_total:
            w("\n## Eksik dosyalar\n\n")
            for sec, items in missing.items():
                w(f"### {sec} ({len(items)})\n\n")
                for it in items:
                    w(f"- `{it}`\n")
                w("\n")

    with open(args.json, "w", encoding="utf-8") as fh:
        json.dump(
            {
                "list": args.list,
                "total": total,
                "found": ok_total,
                "missing": missing_total,
                "features": {k: {"found": v[0], "total": v[1]} for k, v in feature_stats.items()},
                "sections": {
                    s: {"found": per_section_ok[s], "total": n} for s, n in per_section_total.items()
                },
            },
            fh,
            ensure_ascii=False,
            indent=2,
        )

    print(f"rapor: {args.report}")
    print(f"  toplam {total} | bulunan {ok_total} | eksik {missing_total}")
    for name, (ok, n) in feature_stats.items():
        print(f"  {name:32s} {ok:4d}/{n:<4d}")
    return 0 if missing_total == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
