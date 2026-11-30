#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# proprietary-files.txt'deki TÜM blob'ları stok imajlardan vendor ağacına kopyalar.
#
#   sudo -E bash scripts/03-extract-blobs.sh              # hepsi
#   sudo -E bash scripts/03-extract-blobs.sh --section Camera
#   bash scripts/03-extract-blobs.sh --dry-run            # sadece rapor
#
# Ön koşul: scripts/02-unpack-stock.sh çalışmış ve $WORK/stock/mnt/* mount edilmiş.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
source "$ROOT/scripts/lib/populate-parts.sh"

LIST="$ROOT/vendor/$VENDOR/$DEVICE/proprietary-files.txt"
DEST="$ROOT/vendor/$VENDOR/$DEVICE/proprietary"
ST="$WORK/stock"
[ -f "$LIST" ] || die "liste yok: $LIST"

DRY=0; SECTION=""; STRICT=0
while [ "$#" -gt 0 ]; do
    case "$1" in
        --dry-run) DRY=1 ;;
        --strict)  STRICT=1 ;;
        --section) SECTION="${2:-}"; shift ;;
        *) die "bilinmeyen argüman: $1" ;;
    esac
    shift
done

PARTS=(system system_ext product vendor odm vendor_dlkm)

# --- kendini onarma -------------------------------------------------------
# 02'nin 5/5 adımı atlanmış/başarısız olmuşsa mnt/* boş olur ve TÜM blob'lar
# "eksik" görünür. Burada önce eksik bölümler açılır; hâlâ boşsa anlaşılır
# bir hata verilir (eskiden 2933 eksik yazıp geçiyordu).
if [ "$DRY" != "1" ]; then
    ready="$(count_ready_parts)"
    total=0
    for p in "${PARTS[@]}"; do [ -f "$ST/parts/$p.img" ] && total=$((total+1)); done
    if [ "$ready" -lt "$total" ]; then
        c_ylw "mnt ağaçları eksik ($ready/$total bölüm hazır) — açılmaya çalışılıyor"
        populate_all
        diagnose_mnt
        ready="$(count_ready_parts)"
    fi
    if [ "$total" -eq 0 ]; then
        die "stok bölüm imajları yok ($ST/parts/*.img).
   Çözüm: bash scripts/02-unpack-stock.sh     (stok zip'i açar, lpunpack çalışır)"
    fi
    if [ "$ready" -eq 0 ]; then
        die "stok bölümleri açılamadı → hiçbir blob kopyalanamaz.
   Çözüm: sudo apt install -y erofs-utils e2fsprogs p7zip-full
          bash scripts/02-unpack-stock.sh --populate-only
          sonra tekrar: bash scripts/03-extract-blobs.sh"
    fi
fi
find_src() {
    local rel="$1"
    local head="${rel%%/*}"
    if printf '%s\n' "${PARTS[@]}" | grep -qx "$head"; then
        local p="$head"; local r="${rel#*/}"
        [ -f "$ST/mnt/$p/$r" ] && { echo "$ST/mnt/$p/$r"; return 0; }
        return 1
    fi
    for p in "${PARTS[@]}"; do
        [ -f "$ST/mnt/$p/$rel" ] && { echo "$ST/mnt/$p/$rel"; return 0; }
    done
    return 1
}

found=0; missing=0; skipped=0
declare -a MISSING=()
cur_section="(basliksiz)"
mkdir -p "$DEST"

while IFS= read -r line || [ -n "$line" ]; do
    if [[ "$line" =~ ^[[:space:]]*$ ]]; then continue; fi
    if [[ "$line" =~ ^# ]]; then
        cur_section="${line#\# }"
        continue
    fi
    [ -n "$SECTION" ] && [ "$SECTION" != "$cur_section" ] && continue

    # path|sha1:dest  ->  path
    rel="${line%%|*}"
    rel="${rel%%:*}"
    rel="$(echo "$rel" | xargs)"
    [ -z "$rel" ] && continue
    [[ "$rel" == -* ]] && { skipped=$((skipped+1)); continue; }

    target="$DEST/$rel"
    if src="$(find_src "$rel")"; then
        found=$((found+1))
        if [ "$DRY" -eq 0 ]; then
            mkdir -p "$(dirname "$target")"
            if [ -L "$src" ]; then
                ln -sfn "$(readlink "$src")" "$target"
            else
                cp -a "$src" "$target"
                chmod u+w "$target"
            fi
        fi
    else
        missing=$((missing+1))
        MISSING+=("$cur_section :: $rel")
    fi
done < "$LIST"

c_grn "kopyalanan/var: $found    eksik: $missing    atlanan: $skipped"
if [ "$missing" -gt 0 ]; then
    c_ylw "eksik dosyalar (ilk 40):"
    printf '  %s\n' "${MISSING[@]:0:40}"
    c_ylw "tam liste: $WORK/reports/blobs-missing.txt"
    mkdir -p "$WORK/reports"
    printf '%s\n' "${MISSING[@]}" > "$WORK/reports/blobs-missing.txt"
    [ "$STRICT" -eq 1 ] && die "$missing blob eksik (--strict)"
fi

if [ "$DRY" -eq 0 ]; then
    c_blu "vendor makefile'ları yeniden üretiliyor"
    python3 "$ROOT/scripts/gen-vendor-makefiles.py" \
        --list "$LIST" --out "$ROOT/vendor/$VENDOR/$DEVICE"
    c_grn "bitti. vendor ağacı: $DEST ($(du -sh "$DEST" | cut -f1))"
fi
