#!/system/bin/sh
# SPDX-License-Identifier: Apache-2.0
# A155F SIM watchdog — root (Magisk/KernelSU) sürümü.
# SimGuard uygulamasının kabuk eşdeğeri.

MODDIR=${0%/*}
LOG=/data/local/tmp/simfix.log
GRACE=90            # OOS bu kadar sürerse döngü (sn)
INTERVAL=30         # kontrol aralığı (sn)
MAX_PER_HOUR=3

log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

radio_power_cycle() {
    log "radyo dongusu baslatiliyor"
    cmd phone set-radio-power false >/dev/null 2>&1 \
        || svc data disable >/dev/null 2>&1
    sleep 4
    cmd phone set-radio-power true >/dev/null 2>&1 \
        || svc data enable >/dev/null 2>&1
    log "radyo yeniden acildi"
}

oos_since=0
last_cycle=0
cycled=0
hour_start=$(date +%s)

log "simfix basladi (grace=${GRACE}s interval=${INTERVAL}s)"

while true; do
    now=$(date +%s)

    # saatlik sayaci sifirla
    if [ $((now - hour_start)) -ge 3600 ]; then
        hour_start=$now
        cycled=0
    fi

    state=$(dumpsys telephony.registry 2>/dev/null | grep -m1 'mServiceState=' )
    sim=$(getprop gsm.sim.state)
    airplane=$(settings get global airplane_mode_on 2>/dev/null)

    case "$state" in
        *OUT_OF_SERVICE*)
            if [ "$sim" = "READY" ] && [ "$airplane" != "1" ]; then
                [ "$oos_since" -eq 0 ] && { oos_since=$now; log "OOS tespit edildi"; }
                if [ $((now - oos_since)) -ge "$GRACE" ] \
                   && [ $((now - last_cycle)) -ge 600 ] \
                   && [ "$cycled" -lt "$MAX_PER_HOUR" ]; then
                    radio_power_cycle
                    last_cycle=$now
                    cycled=$((cycled + 1))
                    oos_since=0
                fi
            fi
            ;;
        *)
            if [ "$oos_since" -ne 0 ]; then
                log "sebeke geri geldi"
                oos_since=0
            fi
            ;;
    esac

    sleep "$INTERVAL"
done
