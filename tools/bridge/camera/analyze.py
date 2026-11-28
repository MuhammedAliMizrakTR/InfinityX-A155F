#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""
camera probe çıktısını analiz eder ve köprü için ilk yapılandırmayı üretir.

  python3 tools/bridge/camera/analyze.py .work/reports/camera-probe-XXXX

Üretir:
  bridge-config.json   — servis adları, kamera sayısı, RAW durumu, seçenekler
  ANALYSIS.md          — insan okunur özet + öneri
"""

from __future__ import annotations

import argparse
import glob
import json
import os
import re
import sys


def read(path: str) -> str:
    try:
        with open(path, "r", errors="ignore") as fh:
            return fh.read()
    except OSError:
        return ""


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("probe_dir")
    args = ap.parse_args()
    d = args.probe_dir
    if not os.path.isdir(d):
        print(f"yok: {d}", file=sys.stderr)
        return 2

    services = read(os.path.join(d, "services.txt"))
    vintf = read(os.path.join(d, "vintf.txt"))
    dumpsys = read(os.path.join(d, "dumpsys-media-camera.txt"))
    strings = ""
    for f in glob.glob(os.path.join(d, "binaries", "*.txt")):
        strings += read(f)

    blob = "\n".join([services, vintf, strings])

    # 1) AOSP tarafında kaç kamera görünüyor?
    cam_ids = sorted(set(re.findall(r"Device (\d+)", dumpsys)))
    caps = re.findall(r"availableCapabilities[^\]]*\]", dumpsys)
    has_raw = any(re.search(r"\b3\b", c) for c in caps)

    # 2) hangi arayüzler ilan edilmiş?
    samsung_provider = bool(re.search(r"vendor\.samsung\.hardware\.camera\.provider@?([\d.]+)?", blob))
    samsung_device = bool(re.search(r"vendor\.samsung\.hardware\.camera\.device@?([\d.]+)?", blob))
    aosp_provider_aidl = bool(re.search(r"android\.hardware\.camera\.provider\.ICameraProvider", blob))
    aosp_provider_hidl = bool(re.search(r"android\.hardware\.camera\.provider@2\.[0-9]", blob))
    mtk_isp = bool(re.search(r"mediatek\.hardware\.camera", blob))

    def ver(pat: str) -> str | None:
        m = re.search(pat, blob)
        return m.group(1) if m and m.group(1) else None

    config = {
        "generated_from": os.path.abspath(d),
        "aosp_camera_ids": cam_ids,
        "aosp_camera_count": len(cam_ids),
        "raw_capability": has_raw,
        "available_capabilities_raw": caps[:4],
        "interfaces": {
            "samsung_provider": samsung_provider,
            "samsung_provider_version": ver(r"vendor\.samsung\.hardware\.camera\.provider@([\d.]+)"),
            "samsung_device": samsung_device,
            "samsung_device_version": ver(r"vendor\.samsung\.hardware\.camera\.device@([\d.]+)"),
            "aosp_provider_aidl": aosp_provider_aidl,
            "aosp_provider_hidl": aosp_provider_hidl,
            "mtk_isp": mtk_isp,
        },
        "bridge_needed": len(cam_ids) == 0,
        "plan": None,
        "notes": [],
    }

    if len(cam_ids) > 0:
        config["plan"] = "no-bridge-needed"
        config["notes"].append(
            "AOSP CameraService kamerayı görüyor: kamera zaten çalışıyor. "
            "Bu durumda yapılacak iş RAW yeteneğinin ilan edilip edilmediğini "
            "doğrulamak ve GCam yapılandırması."
        )
    elif samsung_provider and (aosp_provider_aidl or aosp_provider_hidl):
        config["plan"] = "select-standard-provider"
        config["notes"].append(
            "Standart bir AOSP provider ilanı da var. Kamera servisi neden "
            "bağlanmıyor? `logcat -b all | grep -i camera` incelenmeli "
            "(selinux, apex, servis ölümü)."
        )
    elif samsung_provider:
        config["plan"] = "write-bridge"
        config["notes"].append(
            "Yalnızca Samsung sağlayıcısı var → `camprovider_bridge` yazılmalı: "
            "android.hardware.camera.provider (AIDL) ↔ "
            "vendor.samsung.hardware.camera.provider@4.0."
        )
    else:
        config["plan"] = "collect-more"
        config["notes"].append(
            "Kamera HAL'i tespit edilemedi. Probe çıktısı eksik olabilir: "
            "`lshal` ve `service list` komutlarının cihazda çalıştığını doğrulayın."
        )

    if has_raw:
        config["notes"].append("RAW (capabilities=3) ilan edilmiş → RAW/GCam yolu açık.")
    else:
        config["notes"].append(
            "RAW ilan edilmemiş. Köprü yazılırsa Samsung metadata'sındaki RAW "
            "desteği köprüde ilan edilir; HAL üretmiyorsa RAW yine olmaz."
        )

    out_json = os.path.join(d, "bridge-config.json")
    with open(out_json, "w", encoding="utf-8") as fh:
        json.dump(config, fh, ensure_ascii=False, indent=2)

    lines = ["# Kamera analiz raporu", "", f"Kaynak: `{d}`", ""]
    lines.append(f"- AOSP'nin gördüğü kamera: **{len(cam_ids)}** "
                 f"({', '.join(cam_ids) or 'yok'})")
    lines.append(f"- RAW ilanı: **{'EVET' if has_raw else 'HAYIR'}**")
    lines.append("")
    lines.append("## Arayüzler")
    for k, v in config["interfaces"].items():
        lines.append(f"- `{k}`: {v}")
    lines.append("")
    lines.append(f"## Plan: **{config['plan']}**")
    for n in config["notes"]:
        lines.append(f"- {n}")
    lines.append("")
    lines.append("## Sıradaki komut")
    lines.append("```bash")
    lines.append("bash tools/bridge/camera/probe.sh --open   # kamera açıkken log topla")
    lines.append("python3 tools/bridge/camera/analyze.py <probe-dizini>")
    lines.append("```")

    out_md = os.path.join(d, "ANALYSIS.md")
    with open(out_md, "w", encoding="utf-8") as fh:
        fh.write("\n".join(lines) + "\n")

    print(f"yazıldı: {out_json}")
    print(f"yazıldı: {out_md}")
    print(f"plan: {config['plan']} | kamera: {len(cam_ids)} | RAW: {has_raw}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
