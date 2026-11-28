#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Infinity-X 17 kaynağından A155F ROM derlemesi.
#
#   bash scripts/04-build-rom.sh              # userdebug, GApps'li
#   WITH_GAPPS=false bash scripts/04-build-rom.sh
#   JOBS=8 bash scripts/04-build-rom.sh
#
# Not: İlk derleme 3-6 saat sürer (16 çekirdek, 32 GB RAM, ccache açık).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

[ -d "$SRC/build" ] || die "kaynak yok: $SRC (önce scripts/01-sync.sh)"
[ -d "$SRC/vendor/$VENDOR/$DEVICE/proprietary" ] || \
    c_ylw "vendor blob'ları yok gibi — 03-extract-blobs.sh çalıştı mı?"

MISSING=$(python3 "$ROOT/scripts/verify-blobs.py" \
            --stock "$WORK/stock/mnt" \
            --list "$ROOT/vendor/$VENDOR/$DEVICE/proprietary-files.txt" \
            --report "$WORK/reports/blob-coverage.md" 2>&1 | tail -1 || true)
c_blu "$MISSING"

export WITH_GAPPS="${WITH_GAPPS:-true}"
export INFINITY_MAINTAINER="${INFINITY_MAINTAINER:-A155F-bringup}"
export JOBS="${JOBS:-$(nproc --all)}"
export USE_CCACHE="${USE_CCACHE:-1}"
export CCACHE_DIR="${CCACHE_DIR:-$HOME/.ccache}"
if [ "$USE_CCACHE" = "1" ] && command -v ccache >/dev/null; then
    ccache -M 60G >/dev/null || true
fi

cd "$SRC"
set +u
# shellcheck disable=SC1091
source build/envsetup.sh
c_blu "lunch $PRODUCT-userdebug"
lunch "$PRODUCT-userdebug"
set -u

c_blu "derleme başlıyor (j=$JOBS)"
m bacon -j"$JOBS" 2>&1 | tee "$OUT/build-$(date +%Y%m%dT%H%M%S).log"

ZIP="$(find out/target/product/$DEVICE -maxdepth 1 -name '*.zip' -printf '%T@ %p\n' | sort -n | tail -1 | cut -d' ' -f2-)"
[ -n "$ZIP" ] && c_grn "ROM zip: $SRC/$ZIP"

c_blu "AP tar için imajlar hazırlanıyor"
mkdir -p "$OUT/images"
for f in boot.img vendor_boot.img dtbo.img recovery.img super.img vbmeta.img vbmeta_system.img; do
    src="out/target/product/$DEVICE/$f"
    [ -f "$src" ] && cp "$src" "$OUT/images/$f" && c_grn "  $f"
done
c_grn "sıradaki: python3 scripts/05-make-ap-tar.py --images $OUT/images --stock-ap ... --out ..."
