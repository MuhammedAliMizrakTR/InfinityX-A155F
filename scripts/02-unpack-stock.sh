#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Stok firmware'i (SAMFW ..._fac.zip) açar, içinden AP tar'ını alır ve
# vendor/odm/product/system_ext/system imajlarını çıkarır.
#
#   bash scripts/02-unpack-stock.sh [fac.zip yolu] [--no-md5|--strict-md5]
#
#   --no-md5      AP doğrulamasını tamamen atla (en hızlı)
#   --strict-md5  MD5 eşleşmezse öl (varsayılan: uyar + devam)
#
# Not: Samsung .tar.md5 içinde checksum listesi YOKTUR; MD5 dosyanın son
# 16 baytında ikili durur, Odin ilk (size-16) baytı doğrular. `md5sum -c`
# bu yüzden "no properly formatted checksum lines" verir — normaldir.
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

ZIP=""; STRICT_MD5="${STRICT_MD5:-0}"; SKIP_MD5="${SKIP_MD5:-0}"
for a in "$@"; do
    case "$a" in
        --strict-md5) STRICT_MD5=1 ;;
        --no-md5)     SKIP_MD5=1 ;;
        -h|--help)    awk 'NR>1 && /^set -euo/{exit} NR>1' "$0"; exit 0 ;;
        *)            [ -z "$ZIP" ] && ZIP="$a" ;;
    esac
done
ZIP="${ZIP:-$STOCK_ZIP}"

# Samsung .tar.md5 doğrulaması: dosyanın SONUNDA 16 bayt ikili MD5 durur
# (Odin ilk size-16 baytı hash'ler). `md5sum -c` bu yüzden çalışmaz:
# "no properly formatted checksum lines found".
# Dönüş: 0 eşleşti, 1 eşleşmedi (bozuk indirme), 2 trailer yok / tanınmadı
verify_tar_md5() {
    local f="$1" sz head calc ascii calc32 tailzero
    sz=$(stat -c%s "$f" 2>/dev/null) || return 2
    [ "$sz" -gt 1048576 ] || return 2
    # a) 16 bayt ikili trailer (Samsung/Odin biçimi)
    head=$(tail -c 16 "$f" | od -An -v -tx1 | tr -d ' \n')
    calc=$(head -c $((sz-16)) "$f" | md5sum | cut -d' ' -f1)
    printf '    gömülü MD5 (son 16B)  : %s\n    hesaplanan (ilk %dB) : %s\n' \
        "$head" $((sz-16)) "$calc"
    [ "$head" = "$calc" ] && return 0
    # b) 32 karakter ASCII trailer (bazı araçlar) — NUL'lar sessizce atılır
    ascii=$( { tail -c 32 "$f" | tr -d '\000\r\n'; } 2>/dev/null )
    if [[ "$ascii" =~ ^[0-9a-fA-F]{32}$ ]]; then
        calc32=$(head -c $((sz-32)) "$f" | md5sum | cut -d' ' -f1)
        printf '    gömülü MD5 (ascii)    : %s\n    hesaplanan (ilk %dB) : %s\n' \
            "${ascii,,}" $((sz-32)) "$calc32"
        if [ "${ascii,,}" = "$calc32" ]; then return 0; else return 1; fi
    fi
    # c) trailer hiç yok: düz tar sonu 1024 bayt sıfırdır → doğrulama anlamsız
    tailzero=$(tail -c 1024 "$f" | od -An -v -tx1 | tr -d ' \n')
    [[ "$tailzero" =~ ^0+$ ]] && return 2
    return 1
}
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
    if [[ "$AP_INNER" == *.md5 && "$SKIP_MD5" != "1" ]]; then
        apid="$(basename "$AP_INNER") $(stat -c%s "$AP_INNER")"
        if [ -f "$ST/ap/.md5.ok" ] && [ "$(cat "$ST/ap/.md5.ok" 2>/dev/null)" = "$apid" ]; then
            c_grn "md5 daha önce doğrulandı (.md5.ok)"
        else
            c_ylw "gömülü MD5 doğrulanıyor (8 GB okunur, ~1-3 dk)"
            set +e; verify_tar_md5 "$AP_INNER"; md5rc=$?; set -e
            case "$md5rc" in
                0) c_grn "MD5 eşleşti"; printf '%s\n' "$apid" > "$ST/ap/.md5.ok" ;;
                1) c_ylw "MD5 EŞLEŞMEDİ — indirme bozuk olabilir." ;;
                *) c_ylw "MD5 trailer'ı tanınmadı (düz tar olabilir) — atlanıyor." ;;
            esac
            if [ "$md5rc" = "1" ] && [ "$STRICT_MD5" = "1" ]; then
                die "AP md5 doğrulaması başarısız (--strict-md5). zip'i yeniden indirin."
            fi
            [ "$md5rc" = "1" ] && c_ylw "devam ediliyor; tar/lz4 hatası çıkarsa zip'i yeniden indirin (--strict-md5 ile sertleştirin)"
        fi
    fi
    # 8 GB'ı kopyalamak yerine hardlink (aynı dosya sistemi varsayımı)
    ln -f "$AP_INNER" "$AP_PLAIN" 2>/dev/null || cp "$AP_INNER" "$AP_PLAIN"
fi

c_blu "== 3/5  AP üyeleri çıkarılıyor"
mkdir -p "$ST/images"

# NOT: 'tar -tf ... | head' KULLANILMAZ — pipefail + SIGPIPE script'i öldürür.
LIST="$ST/ap/list.txt"
if tar -tf "$AP_PLAIN" >"$LIST" 2>/dev/null; then
    LISTER="tar"
elif command -v 7z >/dev/null 2>&1 && 7z l -ba "$AP_PLAIN" 2>/dev/null \
        | awk 'NF{print $NF}' >"$LIST"; then
    LISTER="7z"
else
    die "AP tar okunamadı — indirme bozuk olabilir: $AP_PLAIN"
fi
echo "    ($LISTER ile okundu, $(wc -l <"$LIST") üye)"
head -40 "$LIST" | sed 's/^/    /'

# tar.md5'in sonundaki 16 bayt trailer bazı tar sürümlerinde hataya yol açar;
# başarısız olursa 7z yedeği devreye girer.
ap_extract() {   # $1 = üye adı
    local m="$1"
    [ -f "$ST/images/$m" ] && return 0
    tar -xf "$AP_PLAIN" -C "$ST/images" "$m" 2>/dev/null && return 0
    command -v 7z >/dev/null 2>&1 || return 1
    ( cd "$ST/images" && 7z x -y "$AP_PLAIN" "$m" >/dev/null 2>&1 )
}
for m in boot.img.lz4 boot.img vendor_boot.img.lz4 vendor_boot.img dtbo.img.lz4 dtbo.img \
         recovery.img.lz4 recovery.img super.img.lz4 super.img vbmeta.img \
         vbmeta_system.img.lz4 vbmeta_system.img; do
    ap_extract "$m" || true
done
for f in "$ST"/images/*.lz4; do
    [ -e "$f" ] || continue
    c_ylw "lz4 açılıyor: $(basename "$f")"
    lz4 -d -f "$f" "${f%.lz4}" >/dev/null 2>&1 || die "lz4 açılamadı: $f"
done
ls -la "$ST/images"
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

c_blu "== 5/5  bölümler dosya sistemine açılıyor"

# ROOT GEREKTİRMEYEN açma: mount → debugfs (ext4) → fsck.erofs → 7z
# WSL2'de loop mount her zaman çalışmaz ve script sudo ile çağrılmayabilir.
fs_kind() {
    local m4 m2
    m4=$(dd if="$1" bs=1 skip=1024 count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')
    [ "$m4" = "e2e1f5e0" ] && { echo erofs; return; }
    m2=$(dd if="$1" bs=1 skip=1080 count=2 2>/dev/null | od -An -tx1 | tr -d ' \n')
    [ "$m2" = "53ef" ] && { echo ext4; return; }
    echo bilinmiyor
}

populate() {
    local name="$1"
    local img="$ST/parts/$name.img" dest="$ST/mnt/$name"
    if [ ! -f "$img" ]; then c_ylw "$name.img yok (atlandı)"; return 0; fi
    mkdir -p "$dest"
    if [ -n "$(ls -A "$dest" 2>/dev/null)" ]; then
        c_grn "$name: zaten açık ($(du -sh "$dest" | cut -f1))"; return 0
    fi

    local kind; kind="$(fs_kind "$img")"

    # 1) root varsa en hızlısı: salt-okunur loop mount
    if [ "$(id -u)" -eq 0 ] && mount -o ro,loop "$img" "$dest" 2>/dev/null; then
        c_grn "$name: mount (root)"; return 0
    fi
    # 2) parolasız sudo varsa
    if [ "$(id -u)" -ne 0 ] && sudo -n true 2>/dev/null \
       && sudo -n mount -o ro,loop "$img" "$dest" 2>/dev/null; then
        c_grn "$name: mount (sudo -n)"; return 0
    fi
    # 3) ext4 → debugfs (root gerekmez)
    case "$kind" in
        ext4|bilinmiyor)
            if command -v debugfs >/dev/null 2>&1; then
                c_ylw "$name: ext4 → debugfs ile açılıyor (~1-3 dk)"
                debugfs -R "rdump / $dest" "$img" >/dev/null 2>&1 || true
            fi ;;
    esac
    # 4) erofs → fsck.erofs
    if [ -z "$(ls -A "$dest" 2>/dev/null)" ] && [ "$kind" = "erofs" ] \
       && command -v fsck.erofs >/dev/null 2>&1; then
        c_ylw "$name: erofs → fsck.erofs ile açılıyor"
        fsck.erofs --extract="$dest" --overwrite "$img" >/dev/null 2>&1 || true
    fi
    # 5) son çare: 7z (ext4/erofs okur)
    if [ -z "$(ls -A "$dest" 2>/dev/null)" ] && command -v 7z >/dev/null 2>&1; then
        c_ylw "$name: 7z ile deneniyor"
        7z x -y -o"$dest" "$img" >/dev/null 2>&1 || true
    fi

    if [ -z "$(ls -A "$dest" 2>/dev/null)" ]; then
        c_ylw "$name: AÇILAMADI (fs=$kind). Çözüm: sudo apt install e2fsprogs erofs-utils p7zip-full"
    else
        c_grn "$name: $(du -sh "$dest" | cut -f1) açıldı"
    fi
}

for p in system vendor odm product system_ext vendor_dlkm; do populate "$p"; done

c_grn "== Stok ROM hazır: $ST"
echo "   Sıradaki: bash scripts/03-extract-blobs.sh   (root gerekmez)"
