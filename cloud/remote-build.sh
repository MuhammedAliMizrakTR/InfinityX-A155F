#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Bulut sunucusunda çalışan gerçek derleme.
#   - Infinity-X 17 kaynağını çeker (GSI YOK)
#   - Kernel'i Drive'dan alır (prebuilt veya kaynak tarball)
#   - Stok ROM'dan blob'ları çıkarır
#   - lunch infinity_a15-userdebug && m bacon
#   - super.img + AP tar üretir, hepsini Drive'a yükler
#
# Elle de çalıştırılabilir (herhangi bir Ubuntu 24.04, root):
#   bash cloud/remote-build.sh
#
set -uo pipefail   # -e yok: hataları kendimiz raporlamak istiyoruz

# ---------------------------------------------------------------------------
# 0. Ortam
# ---------------------------------------------------------------------------
if [ -f /root/build.env ]; then
    # shellcheck disable=SC1091
    source /root/build.env
fi
KIT_DIR="${KIT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SRC_DIR="${SRC_DIR:-/root/infinity-x}"
LOG="${LOG:-/root/build.log}"
DRIVE_BUILD_DIR="${DRIVE_BUILD_DIR:-infinityX-A155F/builds/$(date +%Y%m%dT%H%M%S)}"
STATUS_FILE=/root/STATUS
JOBS="${JOBS:-$(nproc)}"

mkdir -p "$(dirname "$LOG")"
exec > >(tee -a "$LOG") 2>&1

stage() { echo; echo "===== [$(date +%H:%M:%S)] $* ====="; echo "$*" > "$STATUS_FILE"; }
ok()    { echo "OK: $*"; echo "OK: $*" > "$STATUS_FILE"; }
fail()  { echo "FAIL: $*"; echo "FAIL: $*" > "$STATUS_FILE"; exit 1; }

trap 'echo "FAIL: beklenmeyen hata (satir $LINENO)"; echo "FAIL: satir $LINENO" > /root/STATUS' ERR

echo "kit=$KIT_DIR src=$SRC_DIR jobs=$JOBS"
nproc; free -g | head -2; df -h / | tail -1

# ---------------------------------------------------------------------------
# 1. Bağımlılık kontrolü
# ---------------------------------------------------------------------------
stage "bagimliliklar"
for t in repo git python3 lz4 unzip curl rclone java; do
    command -v "$t" >/dev/null || fail "eksik araç: $t"
done
java -version 2>&1 | head -1

# lpunpack/lpmake (varsa tools/bin içinde)
if ! command -v lpmake >/dev/null; then
    if [ -x "$KIT_DIR/tools/bin/lpmake" ]; then
        export PATH="$KIT_DIR/tools/bin:$PATH"
    else
        echo "UYARI: lpmake yok — super.img üretilemeyecek (tools/README.md)"
    fi
fi

# ---------------------------------------------------------------------------
# 2. Kaynak sync (GSI YOK — gerçek kaynak derlemesi)
# ---------------------------------------------------------------------------
stage "repo sync (Infinity-X 17)"
mkdir -p "$SRC_DIR"
cd "$SRC_DIR"
if [ ! -d .repo ]; then
    repo init --no-repo-verify --git-lfs \
        -u https://github.com/ProjectInfinity-X/manifest -b 17 \
        -g default,-mips,-darwin,-notdefault || fail "repo init"
fi
# ccache
export USE_CCACHE=1
export CCACHE_DIR=/root/.ccache
export CCACHE_EXEC="$(command -v ccache)"
ccache -M 100G >/dev/null 2>&1 || true

repo sync -c -j"$JOBS" --fail-fast --no-clone-bundle --no-tags --optimized-fetch \
    || fail "repo sync (disk yetersiz olabilir: df -h)"

# cihaz/vendor ağaçları (bu repodan)
mkdir -p device/samsung vendor/samsung .repo/local_manifests
rm -rf device/samsung/a15 vendor/samsung/a15
cp -a "$KIT_DIR/device/samsung/a15" device/samsung/a15
cp -a "$KIT_DIR/vendor/samsung/a15" vendor/samsung/a15
cp -a "$KIT_DIR/local_manifests/a15.xml" .repo/local_manifests/a15.xml
ok "kaynak + cihaz ağacı hazır"

# ---------------------------------------------------------------------------
# 3. Kernel (Drive'dan)
# ---------------------------------------------------------------------------
stage "kernel"
mkdir -p /root/kernel
if [ -n "${KERNEL_DRIVE_FILE:-}" ] && [ -n "${RCLONE_REMOTE:-}" ]; then
    rclone copy "$RCLONE_REMOTE$KERNEL_DRIVE_FILE" /root/kernel/ --progress \
        || echo "UYARI: kernel Drive'dan alınamadı"
fi

KERNEL_TAR="$(find /root/kernel -maxdepth 1 -name '*.tar*' -o -maxdepth 1 -name '*.zip' | head -1 || true)"
mkdir -p device/samsung/a15/prebuilts
if [ -n "$KERNEL_TAR" ]; then
    mkdir -p /root/kernel/x
    case "$KERNEL_TAR" in
        *.zip) unzip -oq "$KERNEL_TAR" -d /root/kernel/x ;;
        *)     tar -xf "$KERNEL_TAR" -C /root/kernel/x 2>/dev/null || true ;;
    esac


    # (a) prebuilt imajlar mı?
    IMG="$(find /root/kernel/x -name 'Image' -o -name 'kernel' -type f | head -1 || true)"
    DTB="$(find /root/kernel/x -name 'dtb.img' -o -name 'dtb' -type f | head -1 || true)"
    DTBO="$(find /root/kernel/x -name 'dtbo.img' | head -1 || true)"

    if [ -n "$IMG" ] && [ -n "$DTB" ]; then
        cp -f "$IMG"  device/samsung/a15/prebuilts/kernel
        cp -f "$DTB"  device/samsung/a15/prebuilts/dtb.img
        [ -n "$DTBO" ] && cp -f "$DTBO" device/samsung/a15/prebuilts/dtbo.img
        echo "prebuilt kernel yerleşti: $(du -h device/samsung/a15/prebuilts/* | tr '\n' ' ')"
    else
        # (b) kernel KAYNAĞI mı? (arch/arm64 + Makefile)
        if [ -d /root/kernel/x/arch ] || find /root/kernel/x -name 'Makefile' -path '*arch*' -quit | grep -q .; then
            SRCK="$(dirname "$(find /root/kernel/x -maxdepth 3 -name 'Makefile' -path '*/arch/*' -printf '%h\n' | head -1)")"
            rm -rf kernel/samsung/a15
            mkdir -p kernel/samsung
            cp -a "$SRCK" kernel/samsung/a15
            sed -i 's/^TARGET_FORCE_PREBUILT_KERNEL := true/TARGET_FORCE_PREBUILT_KERNEL := false/' \
                device/samsung/a15/BoardConfig.mk
            echo "kernel kaynağı yerleşti, prebuilt kapatıldı"
        else
            echo "UYARI: kernel paketinde ne Image+dtb ne kaynak bulundu"
        fi
    fi
else
    echo "UYARI: kernel paketi yok — boot.img stok AP'den alınacak"
fi

# ---------------------------------------------------------------------------
# 4. Stok ROM → blob'lar
# ---------------------------------------------------------------------------
stage "stok ROM ve bloblar"
mkdir -p /root/stock
if [ -n "${STOCK_DRIVE_FILE:-}" ] && [ -n "${RCLONE_REMOTE:-}" ]; then
    rclone copy "$RCLONE_REMOTE$STOCK_DRIVE_FILE" /root/stock/ --progress || true
fi
STOCK_ZIP="$(find /root/stock -maxdepth 1 -name '*.zip' | head -1 || true)"
if [ -n "$STOCK_ZIP" ]; then
    export WORK=/root/work
    export STOCK_ZIP
    bash "$KIT_DIR/scripts/02-unpack-stock.sh" "$STOCK_ZIP" || fail "stok ROM açılamadı"
    bash "$KIT_DIR/scripts/03-extract-blobs.sh" --strict || fail "blob çıkarma"
    python3 "$KIT_DIR/scripts/verify-blobs.py" \
        --stock /root/work/stock/mnt \
        --list  "$KIT_DIR/vendor/samsung/a15/proprietary-files.txt" \
        --report "/root/work/reports/blob-coverage.md" || echo "UYARI: bazı blob'lar eksik"
else
    fail "stok zip bulunamadı (DRIVE_PATH/stock yolunu kontrol edin)"
fi

# ---------------------------------------------------------------------------
# 5. Derleme
# ---------------------------------------------------------------------------
stage "lunch + m bacon"
cd "$SRC_DIR"
set +u
# shellcheck disable=SC1091
source build/envsetup.sh
lunch infinity_a15-userdebug || fail "lunch"
set -u
m bacon -j"$JOBS" || fail "derleme (build.log sonuna bakın)"

ZIP="$(find out/target/product/a15 -maxdepth 1 -name '*.zip' -printf '%T@ %p\n' | sort -n | tail -1 | cut -d' ' -f2-)"
echo "ROM zip: ${ZIP:-YOK}"

# ---------------------------------------------------------------------------
# 6. super.img + AP tar
# ---------------------------------------------------------------------------
stage "super + AP tar"
mkdir -p /root/out/images
for f in boot.img vendor_boot.img dtbo.img recovery.img vbmeta.img vbmeta_system.img; do
    [ -f "out/target/product/a15/$f" ] && cp "out/target/product/a15/$f" /root/out/images/
done
# kernel prebuilt yoksa stok boot.img kullan
[ -f /root/out/images/boot.img ] || cp /root/work/stock/images/boot.img /root/out/images/ 2>/dev/null || true

python3 "$KIT_DIR/scripts/05-make-super.py" \
    --from-out out/target/product/a15 \
    --out /root/out/images/super.img || fail "super.img"

STOCK_AP="$(find /root/work/stock/ap -maxdepth 1 -name 'AP_*.tar' | head -1 || true)"
OUT_AP="/root/out/AP_SM-A155F_InfinityX-infinityx-A17_src_$(date +%Y%m%d).tar"
python3 "$KIT_DIR/scripts/05-make-ap-tar.py" \
    --images /root/out/images \
    --stock-ap "$STOCK_AP" \
    --out "$OUT_AP" || fail "AP tar"

grep -q 'VERDICT: clean' "$OUT_AP.audit.txt" || fail "AP audit temiz değil"

# ---------------------------------------------------------------------------
# 7. Drive'a yükle
# ---------------------------------------------------------------------------
stage "Drive'a yükleme: $DRIVE_BUILD_DIR"
rclone copy /root/out/ "$RCLONE_REMOTE$DRIVE_BUILD_DIR/" \
    --include 'AP_*.tar*' --include '*.audit.txt' --include '*.SHA256SUMS.txt' \
    --progress || fail "rclone yükleme"
[ -n "${ZIP:-}" ] && rclone copy "$SRC_DIR/$ZIP" "$RCLONE_REMOTE$DRIVE_BUILD_DIR/" --progress
rclone copy /root/build.log "$RCLONE_REMOTE$DRIVE_BUILD_DIR/" --progress || true
rclone copy /root/work/reports "$RCLONE_REMOTE$DRIVE_BUILD_DIR/reports/" --progress || true

ok "AP tar hazır: $DRIVE_BUILD_DIR/$(basename "$OUT_AP")"
echo "sha256: $(sha256sum "$OUT_AP" | cut -d' ' -f1)"
