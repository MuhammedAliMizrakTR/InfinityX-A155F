# SPDX-License-Identifier: Apache-2.0
# shellcheck shell=bash
#
# Bölüm imajlarını ($ST/parts/<ad>.img) dosya ağacına açar ($ST/mnt/<ad>).
# ROOT GEREKTİRMEZ: mount → debugfs (ext4) → fsck.erofs → 7z sırası denenir.
# WSL2'de loop mount çoğu zaman çalışmadığı için sıra bu şekilde.
#
# Kullanan: 02-unpack-stock.sh (5/5), 03-extract-blobs.sh (kendini onarma)
#
# Gerekli ortam: $ST (= $WORK/stock), c_grn/c_ylw/c_red/die fonksiyonları.

PARTS_ALL="${PARTS_ALL:-system system_ext product vendor odm vendor_dlkm}"

fs_kind() {   # $1 = imaj → erofs | ext4 | bilinmiyor
    local m
    m=$(dd if="$1" bs=1 skip=1024 count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')
    [ "$m" = "e2e1f5e0" ] && { echo erofs; return; }
    m=$(dd if="$1" bs=1 skip=1080 count=2 2>/dev/null | od -An -tx1 | tr -d ' \n')
    [ "$m" = "53ef" ] && { echo ext4; return; }
    echo bilinmiyor
}

_mnt_empty() { [ -z "$(ls -A "$1" 2>/dev/null)" ]; }

populate_part() {   # $1 = bölüm adı; dönüş 0 = içerik var
    local name="$1"
    local img="$ST/parts/$name.img" dest="$ST/mnt/$name"
    mkdir -p "$dest"
    if ! _mnt_empty "$dest"; then      # imaj gerekmez: ağaç zaten açık
        c_grn "$name: zaten açık ($(du -sh "$dest" | cut -f1))"
        return 0
    fi
    [ -f "$img" ] || { c_ylw "$name.img yok (atlandı)"; return 1; }

    local kind; kind="$(fs_kind "$img")"

    # 1) root isek en hızlısı: salt-okunur loop mount
    if [ "$(id -u)" -eq 0 ] && mount -o ro,loop "$img" "$dest" 2>/dev/null; then
        c_grn "$name: mount (root)"; return 0
    fi
    # 2) parolasız sudo varsa
    if [ "$(id -u)" -ne 0 ] && sudo -n true 2>/dev/null \
       && sudo -n mount -o ro,loop "$img" "$dest" 2>/dev/null; then
        c_grn "$name: mount (sudo -n)"; return 0
    fi
    # 3) ext4 → debugfs (root gerekmez)
    if [ "$kind" != "erofs" ] && command -v debugfs >/dev/null 2>&1; then
        c_ylw "$name: $kind → debugfs ile açılıyor (~1-3 dk)"
        debugfs -R "rdump / $dest" "$img" >/dev/null 2>&1 || true
    fi
    # 4) erofs → fsck.erofs (erofs-utils)
    if _mnt_empty "$dest" && command -v fsck.erofs >/dev/null 2>&1; then
        c_ylw "$name: $kind → fsck.erofs ile açılıyor"
        fsck.erofs --extract="$dest" --overwrite "$img" >/dev/null 2>&1 || true
    fi
    # 5) son çare: 7z (p7zip 21+ erofs okur; 16.02 okumaz)
    if _mnt_empty "$dest" && command -v 7z >/dev/null 2>&1; then
        c_ylw "$name: 7z ile deneniyor"
        7z x -y -o"$dest" "$img" >/dev/null 2>&1 || true
    fi

    if _mnt_empty "$dest"; then
        c_red "$name: AÇILAMADI (fs=$kind)"
        return 1
    fi
    c_grn "$name: $(du -sh "$dest" | cut -f1) açıldı"
    return 0
}

populate_all() {
    local p
    for p in $PARTS_ALL; do populate_part "$p" || true; done
}

# Kaç bölüm hazır? (en az $1 dosya içeren)
count_ready_parts() {
    local min="${1:-100}" n=0 p
    for p in $PARTS_ALL; do
        [ -d "$ST/mnt/$p" ] || continue
        [ "$(find "$ST/mnt/$p" -type f -print -quit 2>/dev/null | wc -l)" -ge 1 ] || continue
        n=$((n + 1))
    done
    echo "$n"
}

diagnose_mnt() {
    local p f tool
    printf '\n%-14s %-8s %s\n' "BÖLÜM" "BOYUT" "DURUM"
    for p in $PARTS_ALL; do
        f="$(find "$ST/mnt/$p" -type f -print -quit 2>/dev/null | wc -l)"
        if [ "$f" -ge 1 ]; then
            printf '%-14s %-8s %s\n' "$p" "$(du -sh "$ST/mnt/$p" 2>/dev/null | cut -f1)" "✓ açık"
        elif [ -f "$ST/parts/$p.img" ]; then
            printf '%-14s %-8s %s\n' "$p" "$(du -h "$ST/parts/$p.img" | cut -f1)" \
                "✗ BOŞ ($(fs_kind "$ST/parts/$p.img"))"
        else
            printf '%-14s %-8s %s\n' "$p" "-" "✗ imaj yok"
        fi
    done
    printf '\naraçlar:'
    for tool in debugfs fsck.erofs 7z; do
        if command -v "$tool" >/dev/null 2>&1; then printf ' %s ✓' "$tool"
        else printf ' %s ✗' "$tool"; fi
    done
    echo
}
