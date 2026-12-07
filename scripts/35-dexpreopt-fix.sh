#!/usr/bin/env bash
# 35-dexpreopt-fix.sh — "Dex2oat failed to compile a boot image" onarımı.
#
# Hata:
#   E dex2oat.cc: Failed to write ELF file out/soong/dexpreopt_arm64/dex_bootjars/
#     android/system/framework/arm/boot-ext.oat
#   ERROR: Dex2oat failed to compile a boot image. It is likely that the boot
#     classpath is inconsistent.
#
# İki gerçek sebep olur:
#   1) BAYAT dexpreopt çıktısı: boot classpath'teki bir jar (bizim ağaçta
#      kapatılan/değişen bir modül) yeniden derlendi ama dex_bootjars eski
#      kaldı → dex2oat doğrulamada takılır, ELF yazımı yarıda kalır.
#   2) Disk/inode: yazacak yer kalmamış → "write failed" olarak görünür.
#
# Kullanım:
#   bash 35-dexpreopt-fix.sh --check    # teşhis (hiçbir şey değiştirmez)
#   bash 35-dexpreopt-fix.sh --clean    # bayat dexpreopt çıktılarını sil (ÖNERİLEN)
#   bash 35-dexpreopt-fix.sh --off      # dexpreopt'u tamamen kapat (cihazda ilk açılışta yapılır)
#
# --clean sonrası: bash 20-resume.sh --resume
# --off   sonrası: kati yenilenir (20-resume kendisi yapar), ROM açılışta dex2oat çalıştırır
#                  (ilk boot 2-5 dk uzar, sonrası normal).

set -uo pipefail
SRC="${SRC:-$HOME/infinity-x}"
KIT_REPO="$(cd "$(dirname "$0")/.." && pwd)"
BC="$SRC/device/samsung/a15/BoardConfig.mk"
MODE=""

say()  { printf '\033[1m▸ %s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
bad()  { printf '  \033[31m✗\033[0m %s\n' "$*"; }

while [ $# -gt 0 ]; do
    case "$1" in
        --check) MODE=check; shift ;;
        --clean) MODE=clean; shift ;;
        --off)   MODE=off;   shift ;;
        --src)   SRC="$2"; BC="$SRC/device/samsung/a15/BoardConfig.mk"; shift 2 ;;
        -h|--help) sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "bilinmeyen argüman: $1" >&2; exit 2 ;;
    esac
done
[ -z "$MODE" ] && MODE=check
[ -d "$SRC" ] || { bad "kaynak ağaç yok: $SRC"; exit 2; }

OUT="$SRC/out"

diagnose() {
    say "disk / inode"
    df -h "$SRC" 2>/dev/null | awk 'NR==1{print "   "$0} NR==2{print "   "$0}'
    local inodes
    inodes=$(df -i "$SRC" 2>/dev/null | awk 'NR==2{print $4}')
    if [ -n "${inodes:-}" ] && [ "${inodes:-0}" -lt 20000 ] 2>/dev/null; then
        bad "boş inode: $inodes (dosya sayısı sınırı!)"
    else
        ok "boş inode: ${inodes:-?}"
    fi

    say "dexpreopt çıktıları"
    local d="$OUT/soong/dexpreopt_arm64"
    if [ -d "$d" ]; then
        ok "var: $(du -sh "$d" 2>/dev/null | cut -f1)  $d"
    else
        warn "yok (henüz üretilmemiş): $d"
    fi
    local f="$d/dex_bootjars/android/system/framework/arm/boot-ext.oat"
    if [ -f "$f" ]; then
        printf '   boot-ext.oat: %s bayt\n' "$(stat -c %s "$f" 2>/dev/null)"
        [ "$(stat -c %s "$f" 2>/dev/null)" -lt 4096 ] && bad "0/yarım yazılmış → BAYAT, silinmeli"
    else
        printf '   boot-ext.oat: yok\n'
    fi

    say "boot classpath kaynakları"
    local missing=0 j
    for j in core-oj core-libart core-icu4j okhttp bouncycastle apache-xml framework \
             framework-graphics framework-location ext telephony-common voip-common ims-common; do
        if ls "$OUT/target/common/obj/JAVA_LIBRARIES/${j}_intermediates/classes.jar" >/dev/null 2>&1 \
           || ls "$OUT/soong/.intermediates/"*"/${j}/android_common/"*".jar" >/dev/null 2>&1; then :; else
            missing=$((missing+1)); printf '   · eksik: %s\n' "$j"
        fi
    done
    [ "$missing" -eq 0 ] && ok "boot classpath jar'ları yerinde" || warn "$missing jar bulunamadı (isim farkı olabilir, kritik değil)"

    say "yapılandırma"
    if grep -q '^WITH_DEXPREOPT' "$BC" 2>/dev/null; then
        grep -n '^WITH_DEXPREOPT' "$BC" | sed 's/^/   /'
    else
        printf '   WITH_DEXPREOPT tanımsız → varsayılan (açık)\n'
    fi
}

case "$MODE" in
check)
    diagnose
    printf '\n öneri: bash %s --clean   (bayat çıktıyı sil, tekrar dene)\n' "$0"
    printf '        bash %s --off     (hâlâ düşerse: dexpreopt kapalı)\n' "$0"
    ;;
clean)
    diagnose
    say "bayat dexpreopt çıktıları siliniyor"
    local_before=$(du -sm "$OUT" 2>/dev/null | cut -f1)
    rm -rf "$OUT/soong/dexpreopt_arm64" "$OUT/soong/dexpreopt_arm" 2>/dev/null
    rm -f  "$OUT/target/product/a15/system/framework/arm/"*.oat \
           "$OUT/target/product/a15/system/framework/arm/"*.odex \
           "$OUT/target/product/a15/system/framework/arm/"*.vdex \
           "$OUT/target/product/a15/system/framework/arm64/"*.oat \
           "$OUT/target/product/a15/system/framework/arm64/"*.odex \
           "$OUT/target/product/a15/system/framework/arm64/"*.vdex 2>/dev/null
    # dex2oat'ın yarım bıraktığı geçici dosyalar
    find "$OUT" -maxdepth 6 -name '*.oat.tmp' -o -maxdepth 6 -name '*.oat.tmp.*' 2>/dev/null | head -50 | while read -r f; do rm -f "$f"; done
    local_after=$(du -sm "$OUT" 2>/dev/null | cut -f1)
    ok "silindi · out: ${local_before:-?} MB → ${local_after:-?} MB"
    printf '\n sonraki adım: bash %s/scripts/20-resume.sh --resume\n' "$KIT_REPO"
    ;;
off)
    say "dexpreopt kapatılıyor (ROM açılışta kendisi yapar)"
    if grep -q '^WITH_DEXPREOPT *:= *false' "$BC" 2>/dev/null; then
        ok "zaten kapalı"
    else
        [ -f "$BC.bak-dex" ] || cp "$BC" "$BC.bak-dex"
        # varsa eski satırı güncelle, yoksa ekle
        if grep -q '^WITH_DEXPREOPT' "$BC" 2>/dev/null; then
            sed -i 's/^WITH_DEXPREOPT *:=.*/WITH_DEXPREOPT := false  # [a15-dexoff] ilk açılışta dex2oat/' "$BC"
        else
            printf '\n# [a15-dexoff] derleme sırasında dex2oat boot image çöküyordu;\n# cihaz ilk açılışta kendisi yapar (ilk boot 2-5 dk uzar)\nWITH_DEXPREOPT := false\n' >> "$BC"
        fi
        grep -n 'WITH_DEXPREOPT' "$BC" | sed 's/^/   /'
        ok "yazıldı: $BC (yedek: $BC.bak-dex)"
    fi
    printf '\n sonraki adım: bash %s/scripts/20-resume.sh --resume   (kati yenilenecek)\n' "$KIT_REPO"
    ;;
esac
