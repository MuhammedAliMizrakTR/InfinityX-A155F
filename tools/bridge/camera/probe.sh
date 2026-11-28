#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Kamera köprüsü için GEREKLİ VERİYİ cihazdan toplar.
# Köprü yazmanın ilk adımı bu: hangi arayüz, kaç kamera, hangi metadata.
#
#   bash tools/bridge/camera/probe.sh            # cihaz adb ile bağlı
#   bash tools/bridge/camera/probe.sh --open     # kamera uygulamasını da açar
#
# Çıktı: .work/reports/camera-probe-<tarih>/ (+ .tar.gz)
#        Bu klasörü Drive'a yükleyin; köprü tasarımı bu veriye göre yapılır.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
TS="$(date +%Y%m%dT%H%M%S)"
OUT="$ROOT/.work/reports/camera-probe-$TS"
mkdir -p "$OUT"
OPEN=0; [ "${1:-}" = "--open" ] && OPEN=1

say() { printf '\033[36m== %s\033[0m\n' "$*"; }
sh_() { echo "\$ $*" >>"$OUT/cmd.log"; adb shell "$@" >"$OUT/$2" 2>&1 || true; }

adb get-state >/dev/null 2>&1 || { echo "adb cihaz yok"; exit 1; }

say "1/6 kimlik ve prop"
{
  echo "## getprop (camera/mediacodec)"
  adb shell 'getprop | grep -i -E "camera|mediacodec|samsung|vendor.hardware"' 2>&1
} > "$OUT/props.txt"

say "2/6 HAL servisleri (lshal / service list)"
{
  echo "## lshal (camera)"
  adb shell 'lshal --types=camera 2>/dev/null || lshal 2>/dev/null | grep -i camera'
  echo
  echo "## lshal (samsung)"
  adb shell 'lshal 2>/dev/null | grep -i samsung'
  echo
  echo "## service list"
  adb shell 'service list 2>/dev/null | grep -i -E "camera|unihal|samsung"'
  echo
  echo "## ps"
  adb shell 'ps -A 2>/dev/null | grep -i -E "camera|unihal|provider"'
} > "$OUT/services.txt" 2>&1

say "3/6 VINTF ilanları"
adb shell 'for f in /vendor/etc/vintf/manifest*.xml /vendor/etc/vintf/manifest/*.xml; do [ -f "$f" ] && { echo "### $f"; cat "$f"; }; done' \
    > "$OUT/vintf.txt" 2>&1

say "4/6 CameraService görünümü (dumpsys)"
adb shell 'dumpsys media.camera' > "$OUT/dumpsys-media-camera.txt" 2>&1
adb shell 'dumpsys media.camera -v' > "$OUT/dumpsys-media-camera-verbose.txt" 2>&1

say "5/6 APEX / paketler / dosyalar"
{
  echo "## vendor/apex"
  adb shell 'ls -la /vendor/apex 2>/dev/null'
  echo "## apex list"
  adb shell 'apexctl --list 2>/dev/null || pm list packages 2>/dev/null | grep -i apex'
  echo "## kamera paketleri"
  adb shell 'pm list packages -f 2>/dev/null | grep -i -E "camera|unihal|gcam"'
  echo "## vendor lib sembolleri (kamera)"
  adb shell 'ls -la /vendor/lib64/hw | grep -i camera'
  adb shell 'ls -la /vendor/bin/hw | grep -i camera'
} > "$OUT/packages.txt" 2>&1

# provider binary'sini çekip strings ile incele (arayüz adları için)
say "6/6 sağlayıcı binary analizi"
mkdir -p "$OUT/binaries"
for b in /vendor/bin/hw/vendor.samsung.hardware.camera.provider@4.0-service_64; do
    adb pull "$b" "$OUT/binaries/" >/dev/null 2>&1 || true
done
if [ -f "$OUT/binaries/$(basename "${b:-x}")" ] && command -v strings >/dev/null; then
    strings "$OUT/binaries/"* 2>/dev/null | grep -i -E 'android\.hardware\.camera|vendor\.samsung\.hardware\.camera|ICamera|RAW|availableCapabilities' \
        | sort -u > "$OUT/binaries/interface-strings.txt" || true
fi

# Kamera uygulamasını aç ve logları topla (RAW/capability kanıtı için)
if [ "$OPEN" -eq 1 ]; then
    say "kamera uygulaması açılıyor (10 sn log)"
    adb logcat -c >/dev/null 2>&1 || true
    adb shell 'am start -a android.media.action.STILL_IMAGE_CAMERA' >/dev/null 2>&1 || true
    sleep 10
    adb logcat -b all -d > "$OUT/logcat-camera.txt" 2>&1
    adb shell 'dumpsys media.camera' > "$OUT/dumpsys-after-camera.txt" 2>&1
fi

# Özet
{
  echo "# Kamera probe özeti — $(date)"
  echo
  echo "## AOSP'nin gördüğü kamera sayısı"
  grep -c 'Device [0-9]' "$OUT/dumpsys-media-camera.txt" 2>/dev/null || echo 0
  echo
  echo "## RAW (capabilities içinde 3) var mı?"
  grep -o 'availableCapabilities[^]]*]' "$OUT/dumpsys-media-camera.txt" 2>/dev/null | head -5 || echo "bulunamadı"
  echo
  echo "## Servisler"
  head -40 "$OUT/services.txt"
} > "$OUT/SUMMARY.md"

tar -C "$(dirname "$OUT")" -czf "$OUT.tar.gz" "$(basename "$OUT")"
printf '\033[32mçıktı: %s\033[0m\n%s\n' "$OUT" "$OUT.tar.gz"
echo "Bu klasörü Drive'a yükleyin — köprü tasarımı bununla yapılacak."
