#!/usr/bin/env bash
# 34-night.sh — gece döngüsü: derle → onar → atla → tekrar dene.
#
# Mantık: `20-resume --resume` zaten -k 0 + hata çözücü ile çalışır (bir tur =
# derleme + onarım). Bu betik turları OTOMATİK tekrarlar:
#   - her turdan sonra out/.ninja_log'daki tamamlanan hedef sayısına bakar,
#   - ilerleme varsa devam eder (yeni derlenen paketler bir sonraki turda
#     kalanların önünü açar),
#   - ilerleme yoksa (gerçekten takıldı) durur ve raporu basar.
#
# Örnek: 20 bozuk paket yüzünden 200 hedef atlandı; onarılamayanlar kaldı.
# Sonraki tur, o 20'nin engellemediği her şeyi derler; her turda engel sayısı
# azalır. En sonda yalnız gerçek engeller kalır.
#
# Kullanım:
#   bash scripts/34-night.sh                    # en fazla 6 tur
#   bash scripts/34-night.sh --rounds 10
#   bash scripts/34-night.sh --jobs 4 --rounds 8
#
# Çıkış: 0 = derleme tamam (bacon bitti) · 1 = engeller kaldı (rapor basılır)

set -uo pipefail

KIT_REPO="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${SRC:-$HOME/infinity-x}"
ROUNDS=6
JOBS_ARG=()
LOGDIR="${LOGDIR:-$HOME/a15-logs}"

while [ $# -gt 0 ]; do
    case "$1" in
        --rounds) ROUNDS="$2"; shift 2 ;;
        --jobs|-j) JOBS_ARG=(--jobs "$2"); shift 2 ;;
        --src) SRC="$2"; shift 2 ;;
        -h|--help) sed -n '1,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "bilinmeyen argüman: $1" >&2; exit 2 ;;
    esac
done

say()  { printf '\033[1m▸ %s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
bad()  { printf '  \033[31m✗\033[0m %s\n' "$*"; }

# .ninja_log her turda sıfırlanabiliyor (kati/scratch). Ham sayı "ilerleme"
# ölçütü olarak GÜVENİLMEZ. İki güvenilir sinyal kullanılır:
#   1) düşen kenar sayısı azaldı mı (unresolved.txt satır sayısı)
#   2) 20-resume bir onarım uyguladı mı (.resume-last-fix tazelendi mi)
built() {
    local f="$SRC/out/.ninja_log"
    if [ -s "$f" ]; then echo $(( $(wc -l < "$f") - 1 )); else echo 0; fi
}
fails() { local f="$LOGDIR/unresolved.txt"; [ -s "$f" ] && wc -l < "$f" || echo 0; }
fixstamp() { local f="$LOGDIR/.resume-last-fix"; [ -s "$f" ] && cat "$f" || echo 0; }

mkdir -p "$LOGDIR"
prev=0
round=0
while [ "$round" -lt "$ROUNDS" ]; do
    round=$(( round + 1 ))
    say "tur $round/$ROUNDS — derleme başlıyor ($(built) hedef tamam)"
    if bash "$KIT_REPO/scripts/20-resume.sh" --resume "${JOBS_ARG[@]}" \
            > >(tee -a "$LOGDIR/night.log") 2>&1; then
        ok "bacon TAMAMLANDI 🎉"
        printf '\n  paketleme: bash %s/scripts/08-wsl-build.sh --package\n' "$KIT_REPO"
        exit 0
    fi

    if grep -q '^FAILED:' "$LOGDIR/build.log" 2>/dev/null; then
        printf '  \033[2mson düşen kenarlar:\033[0m\n'
        grep -A4 '^FAILED:' "$LOGDIR/build.log" 2>/dev/null | tail -14 | sed 's/^/    /'
    fi
    cur=$(built); nf=$(fails); fx=$(fixstamp)
    say "tur $round bitti · hedef: $cur · engel: $nf · onarım damgası: $fx"
    # ilerleme = engel azaldı VEYA yeni onarım uygulandı
    if [ "$nf" -lt "${prev_f:-999999}" ] || [ "$fx" != "${prev_fx:-0}" ]; then
        ok "ilerleme var (engel $nf, önceki ${prev_f:-?}) → sonraki tur"
    else
        bad "yeni onarım yok, engel sayısı aynı ($nf) → döngü duruyor"
        break
    fi
    prev=$cur; prev_f=$nf; prev_fx=$fx
done

printf '\n%s── ÖZET ──%s\n' "$(printf '\033[1m')" "$(printf '\033[0m')"
printf '  tamamlanan hedef : %s\n' "$(built)"
if [ -s "$LOGDIR/unresolved.txt" ]; then
    printf '  çözülemeyen      : %s hedef\n' "$(wc -l < "$LOGDIR/unresolved.txt")"
    head -10 "$LOGDIR/unresolved.txt" | sed 's/^/     - /'
    printf '  tamamı           : %s\n' "$LOGDIR/unresolved.txt"
fi
printf '  ayrıntı          : %s/build.log · %s/last-failure.txt\n' "$LOGDIR" "$LOGDIR"
printf '\n  tekrar dene: bash %s/scripts/34-night.sh\n' "$KIT_REPO"
exit 1
