#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# SIM soak testi: N saat boyunca şebeke durumunu izler.
#
#   bash tools/soak-sim.sh 6        # 6 saat
#
set -uo pipefail
HOURS="${1:-6}"
OUT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.work/reports"
mkdir -p "$OUT_DIR"
LOG="$OUT_DIR/sim-soak-$(date +%Y%m%dT%H%M%S).txt"
END=$(( $(date +%s) + HOURS*3600 ))

echo "# SIM soak — $HOURS saat — $(date)" | tee -a "$LOG"
printf '%-19s %-16s %-14s %-10s %s\n' "zaman" "sim" "servis" "veri" "not" | tee -a "$LOG"

drops=0; cycles=0
while [ "$(date +%s)" -lt "$END" ]; do
    sim=$(adb shell getprop gsm.sim.state 2>/dev/null | tr -d '\r')
    st=$(adb shell dumpsys telephony.registry 2>/dev/null | grep -m1 -o 'mServiceState=[A-Z_]*')
    dc=$(adb shell dumpsys telephony.registry 2>/dev/null | grep -m1 -o 'mDataConnectionState=[0-9-]*')
    cyc=$(adb logcat -d -s SimGuard 2>/dev/null | grep -c 'cycling radio' || true)
    note=""
    case "$st" in
        *OUT_OF_SERVICE*) drops=$((drops+1)); note="DUSME" ;;
    esac
    printf '%-19s %-16s %-14s %-10s %s\n' "$(date +%H:%M:%S)" "$sim" "${st:-?}" "${dc:-?}" "$note" | tee -a "$LOG"
    cycles=$cyc
    sleep 300
done

{
  echo
  echo "== özet =="
  echo "OOS gözlemi : $drops"
  echo "SimGuard döngüsü: $cycles"
  echo "log: $LOG"
} | tee -a "$LOG"
