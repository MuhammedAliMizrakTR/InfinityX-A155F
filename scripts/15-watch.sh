#!/usr/bin/env bash
# 15-watch.sh — m bacon canlı izleyici (RAM/swap/disk/ilerleme/OOM uyarısı)
#   bash scripts/15-watch.sh              # 15 sn'de bir, Ctrl+C ile çık
#   bash scripts/15-watch.sh 5            # 5 sn'de bir
#   bash scripts/15-watch.sh 15 1         # tek seferlik rapor (döngüsüz)
set -uo pipefail
INTERVAL="${1:-15}"; ONCE="${2:-0}"
LOGDIR="${LOGDIR:-$HOME/a15-logs}"; LOG="$LOGDIR/build.log"
SRC="${SRC:-$HOME/infinity-x}"

say()  { printf '\033[36m%s\033[0m\n' "$*"; }
warn() { printf '\033[33m%s\033[0m\n' "$*"; }
bad()  { printf '\033[31m%s\033[0m\n' "$*"; }

report() {
    local pct step avail sw disk outsz last oom stall laststall

    pct="$(grep -oE '\[ *[0-9]+% [0-9]+/[0-9]+\]' "$LOG" 2>/dev/null | tail -1)"
    # 'ninja: SISO_EXPERIMENTS=...' / 'ignore missing out error in depfile'
    # satırları HATA DEĞİL, soong_ui bilgi mesajıdır → aşama sanılmasın
    step="$(grep -iE 'soong|kati|ninja|Running globs|Build Succeeded|FAILED' "$LOG" 2>/dev/null \
              | grep -viE 'SISO_EXPERIMENTS|ignore missing out|SISO_|^ninja:$' \
              | tail -1 | cut -c1-90)"
    # gerçek derleme satırı varsa onu göster ('[ 12% 8431/70214] building ...')
    local bline
    bline="$(grep -E '^\[ *[0-9]+% ' "$LOG" 2>/dev/null | grep -vE '[0-9]+/[0-9]+\]$' | tail -1 | cut -c1-90)"
    [ -n "$bline" ] && step="$bline"
    stall="$(awk '/memory stall/{n++} END{printf "%d", n+0}' "$LOG" 2>/dev/null)"
    laststall="$(grep 'memory stall' "$LOG" 2>/dev/null | tail -1 | grep -oE 'memory stall [0-9.]+ms/s')"
    avail="$(awk '/MemAvailable/{printf "%d", $2/1024/1024}' /proc/meminfo)"
    sw="$(free -g | awk '/Swap:/{print $2}')"
    disk="$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')"
    outsz="$(du -sh "$SRC/out" 2>/dev/null | cut -f1)"
    last="$(tail -1 "$LOG" 2>/dev/null | cut -c1-90)"
    oom="$(dmesg 2>/dev/null | awk '/Out of memory: Killed process/{n++} END{printf "%d", n+0}')"

    say "── $(date '+%T') ──────────────────────────────────────────"
    printf '  ilerleme : %s\n' "${pct:-— (soong/kati henüz)}"
    printf '  aşama    : %s\n' "${step:-—}"
    printf '  RAM      : available %s GB   swap %s GB   out %s\n' "$avail" "$sw" "${outsz:-?}"
    printf '  disk     : %s GB boş\n' "$disk"
    printf '  log      : %s\n' "$last"
    [ "${stall:-0}" -gt 0 ] && printf '  stall    : %s kez  (%s) — soong GC\n' "$stall" "${laststall:-?}"

    [ "$oom" -gt 0 ] && bad "  !! dmesg: $oom kez OOM kill görüldü → GOGC/GOMEMLIMIT/JOBS düşür"
    if [ "${avail:-99}" -lt 2 ]; then
        bad "  !! RAM kritik (<2 GB): Ctrl+C → GOGC=15 GOMEMLIMIT=9GiB JOBS=4 ile devam"
    elif [ "${avail:-99}" -lt 4 ]; then
        warn "  ! RAM azalıyor (<4 GB) — swap gerçekten aktif mi? swapon --show"
    fi
    if [ -f "$LOGDIR/last-failure.txt" ] && [ "$LOGDIR/last-failure.txt" -nt "$LOG" ]; then
        bad "  !! derleme ölmüş: cat $LOGDIR/last-failure.txt"
        return 1
    fi
    grep -q -- '--- BITTI ---' "$LOG" 2>/dev/null && { say "  ✓ DERLEME BİTTİ"; return 1; }
    return 0
}

[ "$ONCE" = "1" ] && { report; exit 0; }
trap 'echo; exit 0' INT
while report; do sleep "$INTERVAL"; done
