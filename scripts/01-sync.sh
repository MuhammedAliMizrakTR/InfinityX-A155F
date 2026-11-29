#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Infinity-X 17 (Android 17) kaynak ağacını çeker ve A155F local manifest'ini
# yerleştirir.
#
#   bash scripts/01-sync.sh            # ilk sync (tam)
#   bash scripts/01-sync.sh --resume   # yarıda kalan sync'i sürdür
#
# Gereksinim: ~450 GB boş disk, 32 GB RAM (ccache'siz), 16+ çekirdek önerilir.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

need repo    "https://storage.googleapis.com/git-repo-downloads/repo"
need git     "apt install git"
need python3 "apt install python3"

MANIFEST_URL="https://github.com/ProjectInfinity-X/manifest"
MANIFEST_BRANCH="17"

c_blu "== Infinity-X 17 kaynağı: $SRC"
mkdir -p "$SRC"
cd "$SRC"

if [ ! -d .repo ]; then
    c_ylw "repo init ($MANIFEST_URL -b $MANIFEST_BRANCH)"
    repo init --no-repo-verify --git-lfs \
        -u "$MANIFEST_URL" -b "$MANIFEST_BRANCH" \
        -g default,-mips,-darwin,-notdefault
else
    c_grn ".repo mevcut — sadece manifest güncellenecek"
    repo init --no-repo-verify --git-lfs \
        -u "$MANIFEST_URL" -b "$MANIFEST_BRANCH" \
        -g default,-mips,-darwin,-notdefault >/dev/null
fi

# ---------------------------------------------------------------------------
# Local manifest: cihaz ağacı + vendor + (gerekirse) kernel
# ---------------------------------------------------------------------------
mkdir -p .repo/local_manifests
install -m 644 "$ROOT/local_manifests/a15.xml" .repo/local_manifests/a15.xml
c_grn "local manifest kuruldu: .repo/local_manifests/a15.xml"

# Cihaz ağacını bu repodan sembolik/ kopya olarak yerleştir
if [ ! -e device/samsung/a15 ]; then
    mkdir -p device/samsung
    ln -sfn "$ROOT/device/samsung/a15" device/samsung/a15
    c_grn "device/samsung/a15 -> $ROOT/device/samsung/a15 (symlink)"
fi
if [ ! -e vendor/samsung/a15 ]; then
    mkdir -p vendor/samsung
    ln -sfn "$ROOT/vendor/samsung/a15" vendor/samsung/a15
    c_grn "vendor/samsung/a15 -> $ROOT/vendor/samsung/a15 (symlink)"
fi

# ---------------------------------------------------------------------------
# Sync
# ---------------------------------------------------------------------------
JOBS="${JOBS:-$(nproc --all)}"
if [ "${1:-}" = "--resume" ]; then
    c_blu "repo sync --resume ($JOBS iş)"
    repo sync -c -j"$JOBS" --no-clone-bundle --no-tags --optimized-fetch --retry-fetches 5 --resume
else
    c_blu "repo sync -c ($JOBS iş) — bu saatler sürebilir"
    repo sync -c -j"$JOBS" --no-clone-bundle --no-tags --optimized-fetch --retry-fetches 5
fi

c_grn "== Sync tamam. Sonraki adım:"
echo "   cd $SRC && source build/envsetup.sh && lunch $PRODUCT-userdebug"
echo "   (blob'lar henüz yoksa: bash scripts/03-extract-blobs.sh)"
