#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Bulut sunucusunda çalışan GERÇEK derleme (GSI YOK).
#
#   repo sync (Infinity-X 17)
#   → AOSP host araçları (lpmake/lpunpack/lpdump/simg2img)
#   → kernel (Drive: hazır boot.img) + stok ROM (Drive)
#   → 2933 blob çıkarma + çapraz denetim
#   → lunch infinity_a15-userdebug → m bacon
#   → super.img (gerçek lp yerleşimi) → AP tar (Odin sözleşmesi)
#   → Drive'a yükleme
#
# Drive düzeni (doğrulandı, 2026-11-28):
#   InfinityX-A155F/
#     stock_optimized_5.10.226_..._GKI.tar      (vanilla boot.img)
#     bakasu_35262_susfs_v2.4.0_..._GKI.tar     (SUSFS)
#     kernelsunext_33548_susfs_v2.4.0_..._GKI.tar
#     SAMFW.COM_SM-A155F_XSG_A155FXXS7CYG4_fac.zip
#
# Ortam değişkenleri (cloud-init / build.env):
#   DRIVE_PATH, RCLONE_REMOTE, KERNEL_VARIANT=stock|bakasu|kernelsunext
set -uo pipefail

if [ -f /root/build.env ]; then
    # shellcheck disable=SC1091
    source /root/build.env
fi
KIT_DIR="${KIT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SRC_DIR="${SRC_DIR:-/root/infinity-x}"
LOG="${LOG:-/root/build.log}"
WORK_DIR="${WORK_DIR:-/root/work}"
OUT_DIR="${OUT_DIR:-/root/out}"
DRIVE_PATH="${DRIVE_PATH:-InfinityX-A155F}"
DRIVE_BUILD_DIR="${DRIVE_BUILD_DIR:-$DRIVE_PATH/builds/$(date +%Y%m%dT%H%M%S)}"
KERNEL_VARIANT="${KERNEL_VARIANT:-bakasu}"        # kullanıcı seçimi: SUSFS
WITH_GAPPS="${WITH_GAPPS:-true}"              # kullanıcı seçimi: GApps dahil
STATUS_FILE=/root/STATUS
JOBS="${JOBS:-$(nproc)}"

mkdir -p "$(dirname "$LOG")" "$WORK_DIR" "$OUT_DIR/images"
exec > >(tee -a "$LOG") 2>&1

stage() { echo; echo "===== [$(date +%H:%M:%S)] $* ====="; echo "$*" > "$STATUS_FILE"; }
ok()    { echo "OK: $*"; echo "OK: $*" > "$STATUS_FILE"; }
fail()  { echo "FAIL: $*"; echo "FAIL: $*" > "$STATUS_FILE"; exit 1; }
# Rapor (log + audit + sha) her senaryoda yüklenir: hata olsa da teşhis verisi kaybolmaz
upload_report() {
    local tarball=/root/out/build-report.tar.gz stage=/root/.report
    rm -rf "$stage"; mkdir -p "$stage"
    cp -f /root/build.log "$stage/" 2>/dev/null || true
    cp -f /root/STATUS    "$stage/" 2>/dev/null || true
    mkdir -p "$stage/out"
    cp -f /root/out/*.txt /root/out/*.tar* /root/out/*.SHA256SUMS.txt "$stage/out/" 2>/dev/null || true
    cp -rf /root/work/reports "$stage/out/reports" 2>/dev/null || true
    tar -czf "$tarball" -C "$stage" . 2>/dev/null || true
    if [ -s /root/upload-report.uri ]; then
        python3 "$KIT_DIR/cloud/drive-upload.py" --uri-file /root/upload-report.uri \
            --file "$tarball" || echo "UYARI: rapor yüklenemedi"
    else
        echo "rapor yerel: $tarball"
    fi
}
trap 'upload_report; echo "FAIL: beklenmeyen hata (satir $LINENO)"; echo "FAIL: satir $LINENO" > /root/STATUS' ERR

echo "kit=$KIT_DIR src=$SRC_DIR jobs=$JOBS kernel=$KERNEL_VARIANT"
nproc; free -g | head -2; df -h / | tail -1

# ---------------------------------------------------------------------------
# 1. Bağımlılıklar
# ---------------------------------------------------------------------------
stage "bagimliliklar"
for t in repo git python3 lz4 unzip curl rclone java; do
    command -v "$t" >/dev/null || fail "eksik araç: $t"
done
# rclone config
mkdir -p /root/.config/rclone
if [ -n "${RCLONE_CONF_B64:-}" ] && [ ! -f /root/.config/rclone/rclone.conf ]; then
    echo "$RCLONE_CONF_B64" | base64 -d > /root/.config/rclone/rclone.conf
    chmod 600 /root/.config/rclone/rclone.conf
fi
export CCACHE_DIR=/root/.ccache USE_CCACHE=1
ccache -M 100G >/dev/null 2>&1 || true

# ---------------------------------------------------------------------------
# 2. Kaynak sync
# ---------------------------------------------------------------------------
stage "repo sync (Infinity-X 17)"
mkdir -p "$SRC_DIR"; cd "$SRC_DIR"
if [ ! -d .repo ]; then
    repo init --no-repo-verify --git-lfs \
        -u https://github.com/ProjectInfinity-X/manifest -b 17 \
        -g default,-mips,-darwin,-notdefault || fail "repo init"
fi
repo sync -c -j"$JOBS" --fail-fast --no-clone-bundle --no-tags --optimized-fetch \
    || fail "repo sync (disk? df -h)"

# cihaz + vendor ağaçları
mkdir -p device/samsung vendor/samsung .repo/local_manifests
rm -rf device/samsung/a15 vendor/samsung/a15
cp -a "$KIT_DIR/device/samsung/a15" device/samsung/a15
cp -a "$KIT_DIR/vendor/samsung/a15" vendor/samsung/a15
cp -a "$KIT_DIR/local_manifests/a15.xml" .repo/local_manifests/a15.xml
ok "kaynak + cihaz ağacı"

# ---------------------------------------------------------------------------
# 3. AOSP host araçları (lpmake/lpunpack/lpdump/simg2img)
#    apt'te lpmake/lpunpack yok → AOSP'nin kendi host hedefleri
# ---------------------------------------------------------------------------
stage "host araçları (lpmake/lpunpack)"
set +u
# shellcheck disable=SC1091
source build/envsetup.sh >/dev/null
lunch infinity_a15-userdebug >/dev/null || fail "lunch (cihaz ağacı hatalı)"
set -u
HOSTBIN="$SRC_DIR/out/host/linux-x86/bin"
if m lpmake lpdump lpunpack simg2img -j"$JOBS"; then
    export PATH="$HOSTBIN:$PATH"
    command -v lpmake >/dev/null && echo "lpmake: $(command -v lpmake)"
    command -v lpunpack >/dev/null && echo "lpunpack: $(command -v lpunpack)"
else
    echo "UYARI: AOSP host araçları derlenemedi; apt sürümleri denenecek"
    export PATH="$KIT_DIR/tools/bin:$PATH"
fi
ok "host araçları hazır"

# ---------------------------------------------------------------------------
# 4. Drive: kernel + stok ROM
# ---------------------------------------------------------------------------
stage "Drive: kernel + stok ROM"
mkdir -p /root/drive-kernel /root/drive-fw
if command -v rclone >/dev/null && [ -n "${RCLONE_REMOTE:-}" ]; then
    # tüm GKI tar'ları (isimlerinde "adlı dosyanın kopyası" olabilir → desen)
    rclone copy "$RCLONE_REMOTE$DRIVE_PATH" /root/drive-kernel/ \
        --include "*GKI.tar*" --transfers 3 || echo "UYARI: kernel indirilemedi"
    rclone copy "$RCLONE_REMOTE$DRIVE_PATH" /root/drive-fw/ \
        --include "*_fac.zip*" --transfers 1 || echo "UYARI: stok ROM indirilemedi"
else
    echo "UYARI: rclone/remote yok — Drive adımı atlandı"
fi
ls -la /root/drive-kernel /root/drive-fw 2>/dev/null | head -20

# kernel tar seçimi
case "$KERNEL_VARIANT" in
    stock)       PATTERN="stock_optimized" ;;
    bakasu)      PATTERN="bakasu" ;;
    kernelsunext) PATTERN="kernelsunext" ;;
    *)           PATTERN="stock_optimized" ;;
esac
KERNEL_TAR="$(find /root/drive-kernel -maxdepth 1 -name "*${PATTERN}*" | head -1)"
[ -n "$KERNEL_TAR" ] || KERNEL_TAR="$(find /root/drive-kernel -maxdepth 1 -name '*.tar*' | head -1)"
STOCK_ZIP="$(find /root/drive-fw -maxdepth 1 -name '*_fac.zip*' | head -1)"
echo "kernel : ${KERNEL_TAR:-YOK}"
echo "stock  : ${STOCK_ZIP:-YOK} ($( [ -n "$STOCK_ZIP" ] && stat -c%s "$STOCK_ZIP" || echo 0) B)"

# ---------------------------------------------------------------------------
# 5. Kernel → prebuilts (hazır boot.img)
# ---------------------------------------------------------------------------
stage "kernel yerleşimi"
mkdir -p device/samsung/a15/prebuilts
if [ -n "${KERNEL_TAR:-}" ]; then
    rm -rf /root/kx && mkdir -p /root/kx
    tar -xf "$KERNEL_TAR" -C /root/kx 2>/dev/null || echo "UYARI: kernel tar açılamadı"
    BOOTIMG="$(find /root/kx -name 'boot.img' | head -1)"
    DTBO="$(find /root/kx -name 'dtbo.img' | head -1)"
    IMAGE="$(find /root/kx -name 'Image' -o -name 'kernel' -type f | head -1)"
    DTB="$(find /root/kx -name 'dtb.img' -o -name 'dtb' -type f | head -1)"
    if [ -n "$BOOTIMG" ]; then
        cp -f "$BOOTIMG" device/samsung/a15/prebuilts/boot.img
        cp -f "$BOOTIMG" "$OUT_DIR/images/boot.img"
        echo "boot.img hazır: $(stat -c%s "$BOOTIMG") B, sha256=$(sha256sum "$BOOTIMG" | cut -d' ' -f1)"
    elif [ -n "$IMAGE" ] && [ -n "$DTB" ]; then
        cp -f "$IMAGE" device/samsung/a15/prebuilts/kernel
        cp -f "$DTB"   device/samsung/a15/prebuilts/dtb.img
        echo "kernel Image + dtb yerleşti (mbootimg yolu)"
    else
        echo "UYARI: kernel paketinde boot.img/Image bulunamadı"
    fi
    [ -n "$DTBO" ] && cp -f "$DTBO" device/samsung/a15/prebuilts/dtbo.img
fi

# ---------------------------------------------------------------------------
# 6. Stok ROM → blob'lar
# ---------------------------------------------------------------------------
stage "stok ROM açılıyor"
[ -n "${STOCK_ZIP:-}" ] || fail "stok zip yok (Drive: $DRIVE_PATH)"
export WORK="$WORK_DIR"
export STOCK_ZIP
bash "$KIT_DIR/scripts/02-unpack-stock.sh" "$STOCK_ZIP" || fail "02-unpack-stock"

# vendor_boot + dtbo stok AP'den prebuilts'a
if [ -f "$WORK_DIR/stock/images/vendor_boot.img" ]; then
    cp -f "$WORK_DIR/stock/images/vendor_boot.img" device/samsung/a15/prebuilts/
fi
if [ ! -f device/samsung/a15/prebuilts/dtbo.img ] && [ -f "$WORK_DIR/stock/images/dtbo.img" ]; then
    cp -f "$WORK_DIR/stock/images/dtbo.img" device/samsung/a15/prebuilts/
fi
ls -la device/samsung/a15/prebuilts

stage "blob çıkarma (2933)"
bash "$KIT_DIR/scripts/03-extract-blobs.sh" --strict || fail "03-extract-blobs"
python3 "$KIT_DIR/scripts/verify-blobs.py" \
    --stock "$WORK_DIR/stock/mnt" \
    --list  "$KIT_DIR/vendor/samsung/a15/proprietary-files.txt" \
    --report "$WORK_DIR/reports/blob-coverage.md" || echo "UYARI: bazı blob'lar eksik"

# ---------------------------------------------------------------------------
# 7. Derleme
# ---------------------------------------------------------------------------
# disk koruması: AOSP out ~150 GB ister
FREE_GB=$(df -BG --output=avail / | tail -1 | tr -dc '0-9')
echo "boş disk: ${FREE_GB} GB"
[ "${FREE_GB:-0}" -ge 200 ] || echo "UYARI: disk ${FREE_GB} GB — out/ sığmayabilir"
# stok zip açılımı zaten silindi; AP + parts kalıyor
du -sh "$WORK_DIR" "$SRC_DIR" 2>/dev/null | tail -2

stage "m bacon"
cd "$SRC_DIR"
set +u; source build/envsetup.sh >/dev/null; lunch infinity_a15-userdebug >/dev/null; set -u
m bacon -j"$JOBS" || fail "derleme (log sonuna bakın)"

ZIP="$(find out/target/product/a15 -maxdepth 1 -name '*.zip' -printf '%T@ %p\n' | sort -n | tail -1 | cut -d' ' -f2-)"
echo "ROM zip: ${ZIP:-YOK}"

# ---------------------------------------------------------------------------
# 8. super + AP tar
# ---------------------------------------------------------------------------
stage "super + AP tar"
for f in boot.img vendor_boot.img dtbo.img recovery.img vbmeta.img vbmeta_system.img; do
    [ -f "out/target/product/a15/$f" ] && cp -f "out/target/product/a15/$f" "$OUT_DIR/images/"
done
# hazır boot.img'yi koru (BoardConfig prebuilt kullanmadıysa bile)
[ -f "$OUT_DIR/images/boot.img" ] || fail "boot.img yok"

if [ -f "out/target/product/a15/super.img" ]; then
    cp -f "out/target/product/a15/super.img" "$OUT_DIR/images/super.img"
else
    python3 "$KIT_DIR/scripts/05-make-super.py" \
        --from-out out/target/product/a15 \
        --out "$OUT_DIR/images/super.img" || fail "super.img"
fi

STOCK_AP="$(find "$WORK_DIR/stock/ap" -maxdepth 1 -name 'AP_*.tar' | head -1)"
[ -n "$STOCK_AP" ] || fail "stok AP bulunamadı"
OUT_AP="$OUT_DIR/AP_SM-A155F_InfinityX-infinityx-A17_src_${KERNEL_VARIANT}_$(date +%Y%m%d).tar"
python3 "$KIT_DIR/scripts/05-make-ap-tar.py" \
    --images "$OUT_DIR/images" \
    --stock-ap "$STOCK_AP" \
    --out "$OUT_AP" || fail "AP tar"
grep -q 'VERDICT: clean' "$OUT_AP.audit.txt" || fail "AP audit temiz değil"

# ---------------------------------------------------------------------------
# 9. Drive'a yükle
# ---------------------------------------------------------------------------
stage "Drive'a yükleme: $DRIVE_BUILD_DIR"
if [ -n "${RCLONE_REMOTE:-}" ]; then
        rclone copy /root/build.log "$RCLONE_REMOTE$DRIVE_BUILD_DIR/" --progress || true
    rclone copy "$WORK_DIR/reports" "$RCLONE_REMOTE$DRIVE_BUILD_DIR/reports/" --progress || true
fi

# --- ön-yetkilendirilmiş oturumlarla yükleme (SA yazamaz; oturum kullanıcı adına) ---
AP_URI=/root/upload-ap.uri
REPORT_URI=/root/upload-report.uri
if [ -s "$AP_URI" ]; then
    python3 "$KIT_DIR/cloud/drive-upload.py" --uri-file "$AP_URI" --file "$OUT_AP" \
        --state /root/.upload-ap.state || echo "UYARI: AP yüklenemedi (dosya sunucuda kalıyor)"
else
    echo "UYARI: /root/upload-ap.uri yok → AP yüklenmedi"
fi
echo "AP tar: $OUT_AP  ($(stat -c%s "$OUT_AP" 2>/dev/null) B)"
echo "sha256: $(sha256sum "$OUT_AP" | cut -d' ' -f1)"
upload_report
ok "bitti: $(basename "$OUT_AP")"
