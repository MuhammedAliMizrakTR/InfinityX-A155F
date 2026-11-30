#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Flash sonrası cihaz doğrulaması. Cihaz adb ile bağlı olmalı.
#
#   bash scripts/06-device-check.sh            # özet
#   bash scripts/06-device-check.sh --full     # logcat + dumpsys dahil
#
# Çıktı: .work/reports/device-check-<tarih>.txt
set -uo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

need adb "apt install android-tools-adb"
FULL=0; [ "${1:-}" = "--full" ] && FULL=1

mkdir -p "$WORK/reports"
R="$WORK/reports/device-check-$(date +%Y%m%dT%H%M%S).txt"
: > "$R"

sec() { printf '\n===== %s =====\n' "$*" | tee -a "$R"; }
run() { echo "\$ $*" >> "$R"; eval "$@" >> "$R" 2>&1; }
prop() { adb shell getprop "$1" 2>/dev/null | tr -d '\r'; }

[ "$(adb get-state 2>/dev/null)" = "device" ] || die "adb cihaz görmüyor (USB hata ayıklama açık mı?)"

sec "Kimlik"
run "adb shell getprop ro.product.device"
run "adb shell getprop ro.build.version.release"
run "adb shell getprop ro.build.display.id"
run "adb shell getprop ro.infinity.version"
run "adb shell getprop ro.build.fingerprint"
run "adb shell getprop ro.boot.verifiedbootstate"

sec "Boot / kernel"
run "adb shell uname -a"
run "adb shell getprop ro.boot.slot_suffix"

sec "SELinux"
run "adb shell getenforce"

sec "SIM / radyo"
run "adb shell dumpsys telephony.registry | head -40"
run "adb shell getprop gsm.sim.state"
run "adb shell getprop gsm.network.type"
run "adb shell getprop ro.telephony.default_network"
run "adb shell settings get global airplane_mode_on"

sec "IMS / VoLTE"
run "adb shell getprop persist.vendor.mtk.volte.enable"
run "adb shell dumpsys ims 2>/dev/null | head -40"
run "adb shell dumpsys telephony.registry | grep -i -E 'ims|volte|vowifi' | head -20"

sec "Kamera (RAW dahil)"
run "adb shell dumpsys media.camera | grep -i -E 'Device [0-9]|capabilities|RAW|HAL3|api' | head -60"
run "adb shell getprop | grep -i camera"

sec "Biyometri"
run "adb shell dumpsys fingerprint | head -30"
run "adb shell dumpsys biometrics 2>/dev/null | head -30"
run "adb shell getprop ro.boot.fingerprint"

sec "Bluetooth / Wi-Fi"
run "adb shell cmd bluetooth_manager get-state"
run "adb shell dumpsys wifi | grep -m5 -i 'Wi-Fi is'"
run "adb shell dumpsys connectivity | head -20"

sec "Bölümler"
run "adb shell df -h | head -20"
run "adb shell 'ls -la /vendor/apex | head'"

if [ "$FULL" -eq 1 ]; then
    sec "logcat (son 2000 satır)"
    run "adb logcat -b all -d -t 2000"
    sec "dumpsys media.camera (tam)"
    run "adb shell dumpsys media.camera"
fi

c_grn "rapor: $R"
echo
c_blu "Hızlı özet:"
printf '  cihaz    : %s\n' "$(prop ro.product.device)"
printf '  sürüm    : %s (%s)\n' "$(prop ro.build.version.release)" "$(prop ro.infinity.version)"
printf '  SELinux  : %s\n' "$(adb shell getenforce | tr -d '\r')"
printf '  SIM      : %s\n' "$(prop gsm.sim.state)"
printf '  VoLTE    : %s\n' "$(prop persist.vendor.mtk.volte.enable)"
printf '  Kamera   : %s\n' "$(adb shell dumpsys media.camera 2>/dev/null | grep -c 'Device [0-9]') cihaz"
