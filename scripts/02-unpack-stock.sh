#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Stok firmware'i (SAMFW ..._fac.zip) açar, içinden AP tar'ını alır ve
# vendor/odm/product/system_ext/system imajlarını çıkarır.
#
#   bash scripts/02-unpack-stock.sh [fac.zip yolu]
#
# Çıktı:
#   $WORK/stock/ap/AP_*.tar.md5          (stok AP)
#   $WORK/stock/images/{boot,vendor_boot,dtbo,recovery,super}.img ...
#   $WORK/stock/parts/{system,vendor,odm,product,system_ext,vendor_dlkm}/...
#
# Gerekli araçlar: unzip, lz4, simg2img, lpdump, lpunpack (+ python3)
#   Ubuntu: sudo apt install lz4 android-sdk-libsparse-utils
#   lpunpack/lpdump: https://github.com/LonelyFool/lpunpack veya AOSP prebuilt
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

ZIP="${1:-$STOCK_ZIP}"
[ -f "$ZIP" ] || die "stok zip bulunamadı: $ZIP (STOCK_ZIP=... ile verin)"

need unzip   "apt install unzip"
need python3 "apt install python3"

ST="$WORK/stock"
mkdir -p "$ST/zip" "$ST/images" "$ST/parts"

c_blu "== 1/5  ZIP açılıyor"
if [ ! -f "$ST/zip/.done" ]; then
    unzip -o -q "$ZIP" -d "$ST/zip"
    touch "$ST/zip/.done"
fi
ls -la "$ST/zip"

c_blu "== 2/5  AP tar bulunuyor"
AP_INNER="$(find "$ST/zip" -maxdepth 1 -name 'AP_*.tar*' | head -1)"
[ -n "$AP_INNER" ] || die "AP_*.tar(.md5) bulunamadı"
c_grn "AP: $(basename "$AP_INNER")  ($(stat -c%s "$AP_INNER") bayt)"

# .tar.md5 -> .tar (Odin md5 sonekini kopyalarken sorun çıkarabilir)
AP_PLAIN="$ST/ap/$(basename "${AP_INNER%.md5}")"
mkdir -p "$ST/ap"
if [ ! -f "$AP_PLAIN" ]; then
    if [[ "$AP_INNER" == *.md5 ]]; then
        c_ylw "md5 soneki doğrulanıyor (uzun sürer)"
        ( cd "$(dirname "$AP_INNER")" && md5sum -c "$(basename "$AP_INNER")" ) || die "AP md5 doğrulaması başarısız"
        # 8 GB'ı kopyalamak yerine hardlink (aynı dosya sistemi varsayımı)
        ln -f "$AP_INNER" "$AP_PLAIN" 2>/dev/null || cp "$AP_INNER" "$AP_PLAIN"
    else
        cp "$AP_INNER" "$AP_PLAIN"
    fi
fi

c_blu "== 3/5  AP üyeleri çıkarılıyor"
mkdir -p "$ST/images"
tar -tf "$AP_PLAIN" | sed 's/^/    /' | head -40

extract_member() {
    local want="$1" dest="$2"
    if [ -f "$dest" ]; then return 0; fi
    tar -xf "$AP_PLAIN" -C "$ST/images" "$want" 2>/dev/null || return 1
    mv "$ST/images/$want" "$dest"
}
for m in boot.img.lz4 boot.img vendor_boot.img.lz4 vendor_boot.img dtbo.img.lz4 dtbo.img \
         recovery.img.lz4 recovery.img super.img.lz4 super.img vbmeta.img vbmeta_system.img.lz4 vbmeta_system.img; do
    tar -xf "$AP_PLAIN" -C "$ST/images" "$m" 2>/dev/null || true
done
for f in "$ST"/images/*.lz4; do
    [ -e "$f" ] || continue
    c_ylw "lz4 açılıyor: $(basename "$f")"
    lz4 -d -f "$f" "${f%.lz4}" >/dev/null 2>&1 || die "lz4 açılamadı: $f"
done
ls -la "$ST/images"

# disk tasarrufu: zip'ten çıkan AP kopyası + BL/CP/CSC artık gerekmiyor
if [ -f "$ST/zip/.done" ] && [ "${KEEP_STOCK_ZIP_DIR:-0}" != "1" ]; then
    c_ylw "zip açılımı siliniyor (AP zaten $ST/ap altında)"
    rm -rf "$ST/zip"
fi

c_blu "== 4/5  super.img -> mantıksal bölümler"
SUPER="$ST/images/super.img"
[ -f "$SUPER" ] || die "super.img yok"
if command -v simg2img >/dev/null 2>&1; then
    simg2img "$SUPER" "$ST/images/super.raw.img" 2>/dev/null || cp "$SUPER" "$ST/images/super.raw.img"
else
    cp "$SUPER" "$ST/images/super.raw.img"
fi
RAW="$ST/images/super.raw.img"

if command -v lpdump >/dev/null 2>&1; then
    lpdump "$RAW" | tee "$ST/super-lpdump.txt"
else
    c_ylw "lpdump yok — super-metadata.json (Drive) kullanılacak"
fi

if [ ! -d "$ST/parts/vendor" ]; then
    if command -v lpunpack >/dev/null 2>&1; then
        mkdir -p "$ST/parts"
        lpunpack -p system,vendor,odm,product,system_ext,vendor_dlkm "$RAW" "$ST/parts"
    elif [ -x "$ROOT/tools/bin/lpunpack" ]; then
        "$ROOT/tools/bin/lpunpack" "$RAW" "$ST/parts"
    else
        die "lpunpack yok. tools/README.md içindeki kurulumu izleyin."
    fi
fi

c_blu "== 5/5  bölümler mount edilebilir hale geliyor (root gerekir)"
for p in system vendor odm product system_ext vendor_dlkm; do
    img="$ST/parts/$p.img"
    [ -f "$img" ] || { c_ylw "$p.img yok (atlandı)"; continue; }
    mnt="$ST/mnt/$p"
    if ! mountpoint -q "$mnt"; then
        mkdir -p "$mnt"
        if [ "$(id -u)" -eq 0 ]; then
            mount -o ro,loop "$img" "$mnt" || c_ylw "$p mount edilemedi (ext4 değil mi?)"
        else
            c_ylw "$p mount için root gerekli: sudo mount -o ro,loop $img $mnt"
        fi
    fi
done

c_grn "== Stok ROM hazır: $ST"
echo "   Sıradaki: sudo -E bash scripts/03-extract-blobs.sh"
