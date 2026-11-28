#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# OrangeFox (TWRP 12.1) recovery derlemesi — SM-A155F
#
#   bash recovery/build-orangefox.sh
#
# Gereksinim: ~120 GB disk, 16 GB RAM. Süre: 40-90 dk.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="${FOX_SRC:-$HOME/orangefox}"
JOBS="${JOBS:-$(nproc --all)}"

command -v repo >/dev/null || { echo "repo yok"; exit 1; }

mkdir -p "$SRC" && cd "$SRC"
if [ ! -d .repo ]; then
    repo init --depth=1 -u https://gitlab.com/OrangeFox/Manifest.git -b fox_12.1
fi
repo sync -c -j"$JOBS" --force-sync --no-clone-bundle --no-tags

# Cihaz ağacı
if [ ! -d device/samsung/a15 ]; then
    git clone --depth=1 -b twrp-12.1 \
        https://github.com/MTKMainline/twrp_device_samsung_a15 device/samsung/a15
fi

export ALLOW_MISSING_DEPENDENCIES=true
set +u
# shellcheck disable=SC1091
source build/envsetup.sh
lunch twrp_a15-eng
set -u

mka recoveryimage -j"$JOBS"

IMG="out/target/product/a15/recovery.img"
[ -f "$IMG" ] || { echo "recovery.img üretilmedi"; exit 1; }
SZ=$(stat -c%s "$IMG")
echo "recovery.img: $SZ bayt (sınır 83886080)"
[ "$SZ" -le 83886080 ] || { echo "BÖLÜME SIĞMIYOR — TW_EXCLUDE_* bayraklarını kullan"; exit 1; }

OUT="$ROOT/recovery/out"
mkdir -p "$OUT"
cp "$IMG" "$OUT/recovery.img"
( cd "$OUT" && tar --format=gnu -cf recovery_orangeFox_a15.tar recovery.img \
   && sha256sum recovery_orangeFox_a15.tar > recovery_orangeFox_a15.tar.sha256 )

# AVB kapatılmış vbmeta (Samsung bootloader'ı için)
AVBTOOL="$(find "$SRC" -name avbtool.py 2>/dev/null | head -1)"
if [ -n "$AVBTOOL" ]; then
    python3 "$AVBTOOL" make_vbmeta_image --flags 3 --output "$OUT/vbmeta.img"
    ( cd "$OUT" && tar --format=gnu -cf vbmeta_disable_a15.tar vbmeta.img )
    echo "vbmeta (flags 3) hazır"
fi

echo
echo "Odin AP olarak yazılacak dosyalar:"
ls -la "$OUT"
