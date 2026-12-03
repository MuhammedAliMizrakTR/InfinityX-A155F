#!/usr/bin/env bash
# 17-go.sh — YARIN TEK KOMUT: ön kontroller + tam derleme (tmux, canlı log)
#
#   bash ~/a15-kit2/scripts/17-go.sh            # kontroller + derleme başlat
#   bash ~/a15-kit2/scripts/17-go.sh --check    # sadece kontrol (derleme yok)
#   bash ~/a15-kit2/scripts/17-go.sh --gapps0   # GAPPS'sız (daha hafif/hızlı)
#
# Tasarım kararları (2026-12-02 saha kanıtları):
#   * GOMEMLIMIT/GOGC soong_build'e ULAŞMIYOR (soong_ui 'env -i') → kullanılmaz
#   * Tek kaldıraç: RAM tavanı + büyük takas + swappiness=100
#   * Her 'm' çağrısı soong analizini baştan yapar (~60-90 dk): boşa tekrar yok
set -uo pipefail

KIT="${KIT:-$HOME/a15-kit2}"
SRC="${SRC:-$HOME/infinity-x}"
LOGDIR="${LOGDIR:-$HOME/a15-logs}"
RAM_MAX_GB="${RAM_MAX_GB:-20}"      # WSL tavanı: Windows'a ~12 GB kalır
SWAP_TARGET="${SWAP_TARGET:-96G}"   # /swapfile: analiz 28 GB RSS istiyor
JOBS="${JOBS:-4}"
MODE="run"; WITH_GAPPS="${WITH_GAPPS:-true}"

for a in "$@"; do
    case "$a" in
        --check)   MODE="check" ;;
        --gapps0)  WITH_GAPPS="false" ;;
        -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
        *) echo "bilinmeyen: $a" >&2; exit 2 ;;
    esac
done

say()  { printf '\n\033[1;36m═══ %s ═══\033[0m\n' "$*"; }
ok()   { printf '\033[32m✓ %s\033[0m\n' "$*"; }
warn() { printf '\033[33m! %s\033[0m\n' "$*"; }
bad()  { printf '\033[31m✗ %s\033[0m\n' "$*"; }
PROBLEMS=0

RAM_GB=$(awk '/MemTotal/{printf "%d", $2/1048576}' /proc/meminfo)
SWAP_GB=$(free -g | awk '/Swap:/{print $2}')
AVAIL_GB=$(awk '/MemAvailable/{printf "%d", $2/1048576}' /proc/meminfo)
DISK_GB=$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')
SWAPPINESS=$(cat /proc/sys/vm/swappiness 2>/dev/null || echo 0)

# GAPPS'lı analiz 28 GB RSS ister; 20 GB'da ~8-12 GB takasa gider (70-100 dk)
if [ "$RAM_GB" -le 18 ] && [ "$WITH_GAPPS" = "true" ] && [ "$MODE" = "run" ]; then
    warn "RAM ${RAM_GB} GB + GAPPS: analiz uzun sürer; sıkışırsa '--gapps0' ile hafif mod"
fi

case "$PWD" in
    /mnt/*) bad "şu an $PWD → takas/rsync için 'cd ~' gerekli"; PROBLEMS=$((PROBLEMS+1)) ;;
esac

say "1/6  Ortam"
printf '  RAM %s GB (available %s)   swap %s GB   swappiness %s   disk %s GB\n' \
    "$RAM_GB" "$AVAIL_GB" "$SWAP_GB" "$SWAPPINESS" "$DISK_GB"
printf '  KIT=%s  SRC=%s  LOGDIR=%s\n' "$KIT" "$SRC" "$LOGDIR"

if [ "$RAM_GB" -gt "$RAM_MAX_GB" ]; then
    bad "WSL RAM ${RAM_GB} GB > hedef ${RAM_MAX_GB} GB → PC boğulur"
    printf '   çözüm: bash %s/scripts/16-wslconfig.sh --memory %sG --cpu 10\n' "$KIT" "$RAM_MAX_GB"
    printf '          PowerShell: wsl --shutdown    (10 sn)    sonra bu script tekrar\n'
    PROBLEMS=$((PROBLEMS+1))
else
    ok "RAM tavanı uygun (${RAM_GB} GB ≤ ${RAM_MAX_GB} GB)"
fi

say "2/6  Takas"
if [ "$SWAP_GB" -lt 48 ]; then
    bad "swap yalnız ${SWAP_GB} GB → ${RAM_GB} GB RAM ile analiz (28 GB RSS) için az; $SWAP_TARGET önerilir"
    printf '   çözüm: cd ~ && bash %s/scripts/07-wsl-setup.sh --swap %s --skip-apt\n' "$KIT" "$SWAP_TARGET"
    PROBLEMS=$((PROBLEMS+1))
else
    ok "swap ${SWAP_GB} GB yeterli"
fi
if [ "${SWAP_GB:-0}" -eq 0 ]; then
    warn "swap yok → swappiness anlamsız (önce takas kur)"
elif [ "$SWAPPINESS" -lt 100 ]; then
    bad "vm.swappiness=$SWAPPINESS (100 olmalı; RAM dolunca OOM killer devreye girer)"
    printf '   çözüm: cd ~ && bash %s/scripts/07-wsl-setup.sh --swap %s --skip-apt\n' "$KIT" "$SWAP_TARGET"
    printf '   hızlı : printf "vm.swappiness=100\\nvm.overcommit_memory=1\\nvm.vfs_cache_pressure=50\\n" | sudo tee /etc/sysctl.d/99-a15-build.conf && sudo sysctl --system\n'
    PROBLEMS=$((PROBLEMS+1))
else
    ok "vm.swappiness=$SWAPPINESS (RAM dolunca takasa iter, OOM yok)"
fi

say "3/6  Kaynak ağacı"
if [ -f "$SRC/build/envsetup.sh" ]; then ok "kaynak: $SRC"; else bad "kaynak yok: $SRC"; PROBLEMS=$((PROBLEMS+1)); fi
if [ -d "$SRC/vendor/samsung/a15/proprietary" ]; then
    ok "blob'lar: $(du -sh "$SRC/vendor/samsung/a15/proprietary" 2>/dev/null | cut -f1) ($(find "$SRC/vendor/samsung/a15/proprietary" -type f 2>/dev/null | wc -l) dosya)"
else
    bad "blob'lar yok → önce: bash $KIT/scripts/08-wsl-build.sh --blobs"
    PROBLEMS=$((PROBLEMS+1))
fi
VINTF_N="$(awk '/etc\/vintf/{n++} END{print n+0}' "$SRC/vendor/samsung/a15/a15-vendor.mk" 2>/dev/null)"
[ -z "${VINTF_N:-}" ] && VINTF_N=999
if [ -f "$SRC/vendor/samsung/a15/a15-vendor.mk" ] && [ "$VINTF_N" -eq 0 ]; then
    ok "vintf xml PRODUCT_COPY_FILES'ta değil (kati temiz)"
else
    bad "a15-vendor.mk eski (vintf copy'de) → önce: SKIP_SYNC=0 bash 08 --soong"
    PROBLEMS=$((PROBLEMS+1))
fi

say "4/6  WebView + exFAT + kernel"
WV_MISS=0
for a in arm arm64 x86 x86_64; do
    f="$SRC/external/chromium-webview/prebuilt/$a/webview.apk"
    [ -f "$f" ] && [ "$(stat -c%s "$f")" -gt 10000000 ] || { bad "webview eksik: $a"; WV_MISS=$((WV_MISS+1)); }
done
[ "$WV_MISS" -eq 0 ] && ok "webview: 4 mimari hazır" || PROBLEMS=$((PROBLEMS+1))

if [ -f "$SRC/external/exfatprogs/Android.bp" ]; then ok "exfatprogs hazır"; else
    bad "external/exfatprogs yok (fsck.exfat hatası)"; PROBLEMS=$((PROBLEMS+1)); fi

if [ -f "$KIT/device/samsung/a15/prebuilts/boot.img" ] || [ -f "$SRC/device/samsung/a15/prebuilts/boot.img" ]; then
    B=$( [ -f "$KIT/device/samsung/a15/prebuilts/boot.img" ] && stat -c%s "$KIT/device/samsung/a15/prebuilts/boot.img" \
         || stat -c%s "$SRC/device/samsung/a15/prebuilts/boot.img" )
    ok "boot.img hazır ($B B)"
else
    bad "boot.img yok → kernel tar'ı ~/a15-in içine koy (bakasu)"; PROBLEMS=$((PROBLEMS+1)); fi

say "5/6  Çakışan süreç"
if pgrep -f "08-wsl-build.sh|soong_ui|soong_build" >/dev/null 2>&1; then
    bad "çalışan derleme var (aynı out/ üzerinde ikinci koşu YAPMA)"; pgrep -af "soong_ui|08-wsl-build" | head -3
    PROBLEMS=$((PROBLEMS+1))
else
    ok "temiz — başka derleme yok"
fi

say "6/6  Sonuç"
if [ "$PROBLEMS" -gt 0 ]; then
    bad "$PROBLEMS sorun var → yukarıdaki 'çözüm' satırlarını uygula, sonra tekrar çalıştır"
    exit 1
fi
ok "tüm kontroller geçti"
[ "$MODE" = "check" ] && { printf '\n  --check modu: derleme başlatılmadı\n'; exit 0; }

mkdir -p "$LOGDIR"
LOG="$LOGDIR/all8.log"
tmux kill-session -t a15 2>/dev/null || true
printf '\n  tarih : %s\n  RAM %s GB + swap %s GB, JOBS=%s, GAPPS=%s\n  log   : %s\n' \
    "$(date '+%F %T')" "$RAM_GB" "$SWAP_GB" "$JOBS" "$WITH_GAPPS" "$LOG"

tmux new-session -d -s a15 \
  "cd '$SRC' && WITH_GAPPS=$WITH_GAPPS JOBS=$JOBS bash '$KIT/scripts/08-wsl-build.sh' --build --package 2>&1 | tee -a '$LOG'; echo '--- BITTI ---' >> '$LOG'; exec bash"

sleep 2
ok "tmux oturumu 'a15' başlatıldı"
cat <<EOF

  izlemek için : tmux attach -t a15
  kokpit       : bash $KIT/scripts/18-health.sh -w 30   (faz · % · ETA · CPU · RAM)
  özet         : bash $KIT/scripts/15-watch.sh 30
  canlı log    : tail -f $LOG
  ölüm özeti   : cat $LOGDIR/last-failure.txt $LOGDIR/last-exit.txt

  beklenen    : analiz 60-90 dk → kati 3 dk → derleme 4-6 sa → paketleme 30 dk
EOF
