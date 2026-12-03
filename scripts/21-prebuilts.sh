#!/usr/bin/env bash
# 21-prebuilts.sh — device/samsung/a15/prebuilts/ altındaki imajları hazırla
#
# BoardConfig.mk şunları bekler:
#   prebuilts/boot.img        → BOARD_PREBUILT_BOOTIMAGE
#   prebuilts/kernel          → TARGET_PREBUILT_KERNEL   (kernel.mk → out/.../kernel)
#   prebuilts/dtbo.img        → BOARD_PREBUILT_DTBOIMAGE
#   prebuilts/vendor_boot.img → BOARD_PREBUILT_VENDOR_BOOTIMAGE
#
# Sıra (her dosya için):
#   boot.img   : kit'te hazır varsa onu, yoksa kernel tar'ından
#   kernel     : tar'da Image/kernel varsa onu, yoksa boot.img'den unpack_bootimg
#   dtbo.img   : stok açılmış imajlardan
#   vendor_boot: stok açılmış imajlardan
#
# Kullanım: bash 21-prebuilts.sh [--in-dir DIR] [--work DIR] [--variant bakasu|stock]
set -uo pipefail

KIT="${KIT:-$(cd "$(dirname "$0")/.." && pwd)}"
SRC="${SRC:-$HOME/infinity-x}"
DEVICE="${DEVICE:-a15}"
IN_DIR="${IN_DIR:-$HOME/a15-in}"
WORK="${WORK:-$HOME/a15-work}"
VARIANT="${KERNEL_VARIANT:-bakasu}"

while [ $# -gt 0 ]; do
    case "$1" in
        --in-dir)  IN_DIR="$2"; shift 2 ;;
        --work)    WORK="$2"; shift 2 ;;
        --variant) VARIANT="$2"; shift 2 ;;
        --src)     SRC="$2"; shift 2 ;;
        -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
        *) echo "bilinmeyen: $1" >&2; exit 2 ;;
    esac
done

G=$'\033[32m'; Y=$'\033[33m'; RD=$'\033[31m'; R=$'\033[0m'; D=$'\033[90m'
ok()  { printf '%s✓%s %s\n' "$G" "$R" "$*"; }
warn(){ printf '%s!%s %s\n' "$Y" "$R" "$*"; }
err() { printf '%s✗%s %s\n' "$RD" "$R" "$*"; }
PRE="$SRC/device/samsung/$DEVICE/prebuilts"
mkdir -p "$PRE" || { err "$PRE yazılamıyor"; exit 1; }

find_input() {   # $1 = glob deseni
    local f
    for f in "$IN_DIR"/$1; do [ -e "$f" ] && { printf '%s' "$f"; return 0; }; done
    return 1
}

kernel_tar() {
    local t=""
    case "$VARIANT" in
        stock)       t="$(find_input '*stock_optimized*GKI.tar*')" ;;
        bakasu)      t="$(find_input '*bakasu*GKI.tar*')" ;;
        kernelsunext) t="$(find_input '*kernelsunext*GKI.tar*')" ;;
    esac
    [ -z "$t" ] && t="$(find_input '*GKI.tar*')"
    printf '%s' "$t"
}

# ── 1) boot.img ────────────────────────────────────────────────────────────
BOOT_FROM_TAR=""
if [ -f "$PRE/boot.img" ]; then
    ok "boot.img var ($(stat -c%s "$PRE/boot.img") B)"
elif [ -f "$KIT/device/samsung/$DEVICE/prebuilts/boot.img" ]; then
    cp -f "$KIT/device/samsung/$DEVICE/prebuilts/boot.img" "$PRE/boot.img"
    ok "boot.img ← kit"
else
    KT="$(kernel_tar)"
    if [ -n "$KT" ]; then
        TMP="$(mktemp -d)"
        tar -xf "$KT" -C "$TMP" 2>/dev/null || warn "tar açılamadı: $(basename "$KT")"
        B="$(find "$TMP" -name 'boot.img' -print -quit)"
        if [ -n "$B" ]; then
            cp -f "$B" "$PRE/boot.img"; BOOT_FROM_TAR="$TMP"
            ok "boot.img ← $(basename "$KT") ($(stat -c%s "$PRE/boot.img") B)"
        else
            IMG="$(find "$TMP" \( -name Image -o -name kernel \) -type f -print -quit)"
            [ -n "$IMG" ] && { cp -f "$IMG" "$PRE/kernel"; ok "kernel ← $(basename "$KT")"; }
            [ -n "$IMG" ] || warn "tar'da boot.img/Image yok: $(ls "$TMP" 2>/dev/null | head -5 | tr '\n' ' ')"
        fi
        KERNEL_TAR_TMP="$TMP"
    else
        warn "kernel tar yok ($IN_DIR)"
    fi
fi

# ── 2) kernel (TARGET_PREBUILT_KERNEL) ─────────────────────────────────────
if [ -f "$PRE/kernel" ]; then
    ok "kernel var ($(stat -c%s "$PRE/kernel") B)"
else
    # 2a) tar'ın içinde Image/kernel var mı?
    KT="${KERNEL_TAR_TMP:-}"
    if [ -z "$KT" ]; then
        kt2="$(kernel_tar)"
        if [ -n "$kt2" ]; then
            KT="$(mktemp -d)"; tar -xf "$kt2" -C "$KT" 2>/dev/null || true; KERNEL_TAR_TMP="$KT"
        fi
    fi
    if [ -n "$KT" ]; then
        IMG="$(find "$KT" \( -name Image -o -name kernel \) -type f -print -quit)"
        [ -n "$IMG" ] && { cp -f "$IMG" "$PRE/kernel"; ok "kernel ← tar ($(stat -c%s "$PRE/kernel") B)"; }
    fi
fi
# 2b) stok açılmış imajlarda kernel varsa (unpack sırasında çıkmış olabilir)
if [ ! -f "$PRE/kernel" ] && [ -f "$WORK/stock/images/kernel" ]; then
    cp -f "$WORK/stock/images/kernel" "$PRE/kernel"
    ok "kernel ← stok imaj (unpack)"
fi
if [ ! -f "$PRE/kernel" ] && [ -f "$PRE/boot.img" ]; then
    UB=""
    for c in "$SRC/system/tools/mkbootimg/unpack_bootimg.py" \
             "$SRC/prebuilts/misc/common/mkbootimg/unpack_bootimg.py"; do
        [ -f "$c" ] && { UB="$c"; break; }
    done
    if [ -n "$UB" ]; then
        T="$(mktemp -d)"
        if python3 "$UB" --boot_img "$PRE/boot.img" --out "$T" >/dev/null 2>&1 && [ -f "$T/kernel" ]; then
            cp -f "$T/kernel" "$PRE/kernel"
            ok "kernel ← boot.img (unpack_bootimg, $(stat -c%s "$PRE/kernel") B)"
        else
            warn "unpack_bootimg başarısız"
        fi
        rm -rf "$T"
    else
        warn "unpack_bootimg.py bulunamadı (system/tools/mkbootimg)"
    fi
fi
[ -f "$PRE/kernel" ] || err "kernel YOK → kernel.mk hedefi derlenemez (ninja: 'prebuilts/kernel missing')"

# ── 3) dtbo / vendor_boot (stok imajlardan) ────────────────────────────────
for f in dtbo.img vendor_boot.img; do
    if [ -f "$PRE/$f" ]; then
        ok "$f var"
    elif [ -f "$WORK/stock/images/$f" ]; then
        cp -f "$WORK/stock/images/$f" "$PRE/$f"; ok "$f ← stok ROM"
    else
        warn "$f yok (stok: $WORK/stock/images/$f)"
    fi
done

[ -n "${KERNEL_TAR_TMP:-}" ] && rm -rf "$KERNEL_TAR_TMP"
printf '\n%s%s%s\n' "$D" "özet:" "$R"
ls -la "$PRE" 2>/dev/null | tail -n +2 | awk '{printf "   %-22s %10s B\n", $9, $5}'
