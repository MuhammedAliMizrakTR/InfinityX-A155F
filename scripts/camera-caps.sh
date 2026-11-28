#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Kamera yetenek dökümü: RAW var mı, kaç kamera, hangi HAL seviyesi?
# GCam / RAW tartışmasının TEK nesnel dayanağı budur.
#
#   bash scripts/camera-caps.sh
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

need adb "apt install android-tools-adb"
mkdir -p "$WORK/reports"
R="$WORK/reports/camera-caps-$(date +%Y%m%dT%H%M%S).txt"

{
  echo "=== dumpsys media.camera ==="
  adb shell dumpsys media.camera 2>/dev/null
  echo
  echo "=== VINTF: kamera HAL ilanları ==="
  adb shell 'cat /vendor/etc/vintf/manifest/manifest_cameraprovider.xml 2>/dev/null || true'
  adb shell 'cat /vendor/etc/vintf/manifest.xml 2>/dev/null | grep -A3 -i camera'
  echo
  echo "=== servisler ==="
  adb shell 'ps -A | grep -i -E "camera|unihal"'
  echo
  echo "=== APEX (unihal) ==="
  adb shell 'ls -la /vendor/apex | grep -i camera'
  adb shell 'pm list packages -f | grep -i -E "camera|unihal"'
} | tee "$R"

c_grn "döküm: $R"

echo
c_blu "Yorum kuralları:"
echo "  * 'Device 0' ... satırları kamera sayısı."
echo "  * android.request.availableCapabilities içinde 3 varsa -> RAW (manuel) VAR."
echo "  * Sadece 0/1 (BACKWARD_COMPATIBLE / MANUAL_SENSOR) varsa RAW YOK;"
echo "    HAL üretmiyorsa hiçbir property/Java yaması bunu gerçekten açamaz."
echo "  * info.device.version 3.x ise tam HAL3, 2.x ise LIMITED."
