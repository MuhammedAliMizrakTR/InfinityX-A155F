#!/usr/bin/env bash
# 29-snapshot.sh — pahalı derleme durumunu (soong analizi ~1 saat + ninja
# ilerlemesi) arşivler; yarın kaldığı yerden devam etmek için geri yükler.
#
# Neden: `20-resume` soong analizini atlar, ama analiz çıktıları
# (out/soong/build.ninja + *.mk) kaybolur/bozulursa 55 dakika yeniden gider.
# Bu arşiv onları dondurur.
#
# Kullanım:
#   bash scripts/29-snapshot.sh --save          # arşivle (~/a15-out/)
#   bash scripts/29-snapshot.sh --save --with-deps   # .ninja_deps dahil (büyük)
#   bash scripts/29-snapshot.sh --list
#   bash scripts/29-snapshot.sh --restore ~/a15-out/soong-state-XXXX.tar.gz
#
# Arşivde ayrıca STATE.txt var: hangi aşamada kalındığı, ortam, yarınki komut.

set -uo pipefail

SRC="${SRC:-$HOME/infinity-x}"
OUT="${OUT_DIR:-out}"
DEST="${DEST:-$HOME/a15-out}"
KIT_REPO="$(cd "$(dirname "$0")/.." && pwd)"
WITH_DEPS=0
MODE=""

while [ $# -gt 0 ]; do
    case "$1" in
        --save) MODE=save; shift ;;
        --list) MODE=list; shift ;;
        --restore) MODE=restore; TARGET="$2"; shift 2 ;;
        --src) SRC="$2"; shift 2 ;;
        --dest) DEST="$2"; shift 2 ;;
        --with-deps) WITH_DEPS=1; shift ;;
        -h|--help) sed -n '1,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "bilinmeyen argüman: $1" >&2; exit 2 ;;
    esac
done

say()  { printf '\033[1m▸ %s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
row()  { printf '  %-28s %s\n' "$1" "$2"; }

[ -n "$MODE" ] || { echo "kullanım: $0 --save|--list|--restore DOSYA" >&2; exit 2; }
cd "$SRC" 2>/dev/null || { warn "ağaç yok: $SRC"; exit 2; }

collect() {  # arşive girecek dosyalar (yoksa atlanır)
    local f
    for f in \
        "$OUT/soong/build.ninja" \
        "$OUT/combined-"*.ninja \
        "$OUT/build-"*.ninja \
        "$OUT/phony-stubs-"*.ninja \
        "$OUT/soong/Android-"*.mk \
        "$OUT/soong/late-"*.mk \
        "$OUT/soong/installs-"*.mk \
        "$OUT/soong/release-config/"* \
        "$OUT/.ninja_log" \
        "$OUT/env-"*.sh
    do
        [ -f "$f" ] && printf '%s\n' "$f"
    done
    # .ninja_deps = başlık (#include) bağımlılık veritabanı. Küçükse (<=100 MB)
    # her zaman dahil et: yoksa geri yüklemede depfile'lı TÜM C++ nesneleri
    # "deps missing" sayılıp yeniden derlenir (saatler).
    if [ -f "$OUT/.ninja_deps" ]; then
        deps_kb=$(du -k "$OUT/.ninja_deps" 2>/dev/null | cut -f1)
        if [ "$WITH_DEPS" = "1" ] || [ "${deps_kb:-0}" -le 102400 ]; then
            printf '%s\n' "$OUT/.ninja_deps"
        fi
    fi
}

case "$MODE" in
list)
    mkdir -p "$DEST"
    say "arşivler: $DEST"
    ls -lh "$DEST"/soong-state-*.tar.* 2>/dev/null | awk '{printf "  %-46s %s\n", $9, $5}' || warn "arşiv yok"
    exit 0
    ;;
esac

if [ "$MODE" = "restore" ]; then
    [ -f "$TARGET" ] || { warn "arşiv yok: $TARGET"; exit 2; }
    say "geri yükleniyor: $TARGET"
    tar xf "$TARGET" && ok "açıldı" || { warn "açılamadı"; exit 1; }
    # elle yazılan .mk'lerin mtime'ı arşivden gelir → soong analizi tetiklenmez
    ok "yarın: bash $KIT_REPO/scripts/20-resume.sh --resume"
    exit 0
fi

# ── --save ────────────────────────────────────────────────────────────────
mkdir -p "$DEST" || exit 1
mapfile -t FILES < <(collect)
[ "${#FILES[@]}" -gt 0 ] || { warn "arşivlenecek dosya yok ($OUT/soong boş?)"; exit 1; }

total_kb=$(du -ck "${FILES[@]}" 2>/dev/null | tail -1 | awk '{print $1}')
say "arşivlenecek: ${#FILES[@]} dosya · $((total_kb / 1024)) MB"
if [ -f "$OUT/.ninja_deps" ]; then
    deps_kb=$(du -k "$OUT/.ninja_deps" 2>/dev/null | cut -f1)
    if [ "$WITH_DEPS" = "1" ] || [ "${deps_kb:-0}" -le 102400 ]; then
        row ".ninja_deps" "$(du -h "$OUT/.ninja_deps" | cut -f1) — dahil (başlık bağımlılıkları korunur)"
    else
        row ".ninja_deps" "$(du -h "$OUT/.ninja_deps" | cut -f1) — 100 MB üzeri, dahil DEĞİL (--with-deps)"
    fi
fi
if [ "$((total_kb / 1024))" -gt 4096 ]; then
    warn "4 GB üzeri — disk doluysa --with-deps kullanma / arşivi sil"
fi

stamp="$(date +%F-%H%M)"
archive="$DEST/soong-state-$stamp.tar.gz"

statefile="$(mktemp)"
{
    echo "A15 DERLEME DURUMU — $(date '+%d.%m.%Y %H:%M')"
    echo "kit            : $KIT_REPO ($(git -C "$KIT_REPO" rev-parse --short HEAD 2>/dev/null))"
    echo "ağaç           : $SRC"
    num=$(grep -c '^build ' "$OUT/soong/build.ninja" 2>/dev/null || echo 0)
    echo "soong hedefi   : $num"
    [ -f "$OUT/combined-infinity_a15.ninja" ] && \
        echo "combined edge  : $(grep -c '^build ' "$OUT/combined-infinity_a15.ninja" 2>/dev/null)"
    [ -f "$OUT/.ninja_log" ] && echo "ninja log satır: $(wc -l < "$OUT/.ninja_log")"
    echo "out boyutu     : $(du -sh "$OUT" 2>/dev/null | cut -f1)"
    echo "disk (C:)      : $(df -h /mnt/c 2>/dev/null | tail -1 | awk '{print $5" dolu, "$4" boş"}')"
    echo
    echo "SON HATA (varsa):"
    if [ -f "$HOME/a15-logs/last-failure.txt" ]; then
        grep -m2 -E '^FAILED:|error:' "$HOME/a15-logs/last-failure.txt" 2>/dev/null | cut -c1-160 | sed 's/^/  /'
    else
        echo "  (kayıt yok)"
    fi
    echo
    echo "YARIN DEVAM:"
    echo "  bash $KIT_REPO/scripts/20-resume.sh --resume"
    echo "  # analiz bozulduysa: bash $KIT_REPO/scripts/29-snapshot.sh --restore $archive"
} > "$statefile"

say "sıkıştırılıyor → $archive"
if tar czf "$archive" -C "$SRC" "${FILES[@]}" -C "$(dirname "$statefile")" "$(basename "$statefile")" 2>/dev/null; then
    ok "$(du -h "$archive" | cut -f1) · $(basename "$archive")"
    # STATE.txt'yi arşivden dışarı da bırak (hızlı bakış için)
    cp "$statefile" "$DEST/STATE.txt"
    ok "özet: $DEST/STATE.txt"
else
    warn "arşiv oluşturulamadı (disk?)"
    rm -f "$archive"; rm -f "$statefile"; exit 1
fi
rm -f "$statefile"

ls -1t "$DEST"/soong-state-*.tar.gz 2>/dev/null | tail -n +4 | while read -r old; do
    warn "eski arşiv silindi: $(basename "$old")"
    rm -f "$old"
done
exit 0
