#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Infinity-X 4.2 (Android 17) GSI'ı indirir, sha256'sını doğrular, açar.
# Bu, "kaynak derlemesi beklemeden ilk çalışan build" yolunun girdisidir.
#
#   bash scripts/00-fetch-gsi.sh
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

need curl   "apt install curl"
need xz     "apt install xz-utils"

mkdir -p "$WORK/gsi"
IMG="$WORK/gsi/$(basename "${GSI_URL%%\?*}")"
RAW="${IMG%.xz}"

if [ ! -f "$IMG" ]; then
    c_blu "indiriliyor: $GSI_URL"
    curl -L --retry 5 --retry-delay 5 -C - -o "$IMG.part" "$GSI_URL"
    mv "$IMG.part" "$IMG"
fi

c_blu "sha256 doğrulanıyor"
GOT="$(sha256sum "$IMG" | cut -d' ' -f1)"
if [ "$GOT" != "$GSI_SHA256" ]; then
    die "sha256 uyuşmuyor!\n  beklenen: $GSI_SHA256\n  bulunan : $GOT"
fi
c_grn "sha256 OK"

if [ ! -f "$RAW" ]; then
    c_blu "xz açılıyor (2-4 GB, sabır)"
    xz -d -k -T0 "$IMG"
fi

c_grn "GSI hazır: $RAW"
ls -la "$RAW"
echo
echo "system.img olarak kullanmak için:"
echo "  python3 scripts/05-make-super.py --parts $WORK/stock/parts --gsi $RAW --out $OUT/images/super.img"
