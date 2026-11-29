#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# WSL2/Linux üzerinde tüm hattı aşama aşama çalıştırır.
#
#   bash scripts/08-wsl-build.sh --all
#   bash scripts/08-wsl-build.sh --sync        # repo init + sync
#   bash scripts/08-wsl-build.sh --unpack      # stok zip → imajlar + bölümler
#   bash scripts/08-wsl-build.sh --blobs       # 2933 blob + denetim
#   bash scripts/08-wsl-build.sh --build       # lunch + m bacon
#   bash scripts/08-wsl-build.sh --package     # super.img + AP tar
#
# Her aşama kaldığı yerden devam eder; tekrar çalıştırmak güvenlidir.
# Ortam değişkenleri: SRC (kaynak ağacı), WORK, OUT, KIT, JOBS, WITH_GAPPS, KERNEL_VARIANT
set -uo pipefail

KIT="${KIT:-$HOME/a15-kit}"
SRC="${SRC:-$HOME/infinity-x}"
WORK="${WORK:-$HOME/a15-work}"
OUT="${OUT:-$HOME/a15-out}"
IN_DIR="${IN_DIR:-$HOME/a15-in}"
RAM_GB=$(( $(awk '/MemTotal/{print $2}' /proc/meminfo) / 1024 / 1024 ))
AUTO_JOBS=$(( RAM_GB * 2 / 5 )); [ "$AUTO_JOBS" -gt "$(nproc)" ] && AUTO_JOBS=$(nproc)
[ "$AUTO_JOBS" -lt 4 ] && AUTO_JOBS=4
JOBS="${JOBS:-$AUTO_JOBS}"
WITH_GAPPS="${WITH_GAPPS:-true}"
KERNEL_VARIANT="${KERNEL_VARIANT:-bakasu}"
REPO_URL="${REPO_URL:-https://github.com/ProjectInfinity-X/manifest}"
BRANCH="${BRANCH:-17}"
LOGDIR="${LOGDIR:-$HOME/a15-logs}"

STAGES=()
while [ $# -gt 0 ]; do
    case "$1" in
        --all) STAGES=(sync unpack blobs build package); shift ;;
        --sync|--unpack|--blobs|--build|--package) STAGES+=("${1#--}"); shift ;;
        --jobs) JOBS="$2"; shift 2 ;;
        --gapps) WITH_GAPPS="$2"; shift 2 ;;
        --kernel-variant) KERNEL_VARIANT="$2"; shift 2 ;;
        -h|--help) sed -n '2,18p' "$0"; exit 0 ;;
        *) echo "bilinmeyen argüman: $1"; exit 2 ;;
    esac
done
[ ${#STAGES[@]} -gt 0 ] || { sed -n '2,18p' "$0"; exit 2; }

mkdir -p "$LOGDIR" "$WORK" "$OUT"
say()  { printf '\n\033[1;36m═══ %s ═══\033[0m\n' "$*"; }
ok()   { printf '\033[32m✓ %s\033[0m\n' "$*"; }
warn() { printf '\033[33m! %s\033[0m\n' "$*"; }
die()  { printf '\033[31m✗ %s\033[0m\n' "$*" >&2; exit 1; }
elapsed() { local s=$1; printf '%d dk %02d sn' $((s/60)) $((s%60)); }

# her aşamada disk tablosu: VHDX şişmesini erken yakalamak için
space_report() {
    local free; free=$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')
    printf '   disk: %s GB boş  |  ' "$free"
    for d in "$SRC/.repo" "$SRC/out" "$WORK" "$CCACHE_DIR" "$OUT"; do
        [ -d "$d" ] && printf '%s %s  ' "$(basename "$d")" "$(du -sh "$d" 2>/dev/null | cut -f1)"
    done
    echo
}
need_space() {   # $1 = GB, $2 = aşama
    local free; free=$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')
    if [ "${free:-0}" -lt "$1" ]; then
        die "$2 için en az $1 GB boş yer gerekir (şu an ${free} GB).
   Temizlik: rm -rf $SRC/out/soong/.intermediates   veya   m clean"
    fi
}

[ -d "$KIT" ] || die "kit yok: $KIT  → önce scripts/07-wsl-setup.sh"
export WORK
export PATH="$HOME/bin:$PATH"
export CCACHE_DIR="${CCACHE_DIR:-$HOME/.ccache}"
export USE_CCACHE=1

find_input() {   # $1 = desen
    find "$IN_DIR" -maxdepth 1 -name "$1" -printf '%s %p\n' 2>/dev/null | sort -rn | head -1 | cut -d' ' -f2-
}

sync_stage() {
    say "repo sync (Infinity-X $BRANCH)"
    mkdir -p "$SRC"; cd "$SRC" || die "cd $SRC"
    if [ ! -d .repo ]; then
        repo init --no-repo-verify --git-lfs -u "$REPO_URL" -b "$BRANCH" \
            -g default,-mips,-darwin,-notdefault || die "repo init"
    fi
    local t0=$SECONDS
    repo sync -c -j"$JOBS" --no-clone-bundle --no-tags --optimized-fetch --fail-fast \
        2>&1 | tee "$LOGDIR/sync.log" || die "repo sync (log: $LOGDIR/sync.log)"
    ok "sync bitti: $(elapsed $((SECONDS-t0)))  boyut: $(du -sh .repo 2>/dev/null | cut -f1)"

    # cihaz + vendor ağaçları (kit'ten)
    mkdir -p device/samsung vendor/samsung .repo/local_manifests
    rm -rf device/samsung/a15 vendor/samsung/a15
    cp -a "$KIT/device/samsung/a15" device/samsung/a15
    cp -a "$KIT/vendor/samsung/a15" vendor/samsung/a15
    cp -a "$KIT/local_manifests/a15.xml" .repo/local_manifests/a15.xml
    ok "cihaz ağacı yerleşti"
}

unpack_stage() {
    say "stok ROM açılıyor"
    local zip; zip="$(find_input '*_fac.zip')"
    [ -n "$zip" ] || die "stok zip yok: $IN_DIR/*_fac.zip"
    ok "girdi: $(basename "$zip") ($(du -h "$zip" | cut -f1))"
    bash "$KIT/scripts/02-unpack-stock.sh" "$zip" 2>&1 | tee "$LOGDIR/unpack.log" \
        || die "stok açma (log: $LOGDIR/unpack.log)"
    ok "imajlar: $WORK/stock/images"
}

blobs_stage() {
    say "2933 blob çıkarılıyor"
    [ -d "$WORK/stock/mnt" ] || die "önce --unpack"
    bash "$KIT/scripts/03-extract-blobs.sh" --strict 2>&1 | tee "$LOGDIR/blobs.log" \
        || die "blob çıkarma (log: $LOGDIR/blobs.log)"
    python3 "$KIT/scripts/verify-blobs.py" \
        --stock "$WORK/stock/mnt" \
        --list  "$KIT/vendor/samsung/a15/proprietary-files.txt" \
        --report "$WORK/reports/blob-coverage.md" || warn "bazı blob'lar eksik (rapor: $WORK/reports)"
    ok "blob'lar hazır: $SRC/vendor/samsung/a15/proprietary"
}

build_stage() {
    say "m bacon (WITH_GAPPS=$WITH_GAPPS, -j$JOBS)"
    [ -d "$SRC/build" ] || die "kaynak yok: $SRC (önce --sync)"
    [ -d "$SRC/vendor/samsung/a15/proprietary" ] || die "blob'lar yok (önce --blobs)"
    cd "$SRC" || die "cd"
    set +u
    # shellcheck disable=SC1091
    source build/envsetup.sh >/dev/null
    lunch infinity_a15-userdebug >/dev/null || die "lunch (cihaz ağacı hatalı)"
    set -u
    command -v m >/dev/null || die "m komutu yok — envsetup yüklenmedi"
    local t0=$SECONDS
    WITH_GAPPS="$WITH_GAPPS" m bacon -j"$JOBS" 2>&1 | tee "$LOGDIR/build.log" \
        || die "derleme (log: $LOGDIR/build.log — son 40 satır: tail -40 $LOGDIR/build.log)"
    ok "derleme bitti: $(elapsed $((SECONDS-t0)))"
    ls -la out/target/product/a15/*.zip 2>/dev/null | tail -3
}

package_stage() {
    say "super.img + AP tar"
    local prod="$SRC/out/target/product/a15"
    local img="$OUT/images"
    mkdir -p "$img"
    for f in boot.img vendor_boot.img dtbo.img recovery.img vbmeta.img vbmeta_system.img; do
        [ -f "$prod/$f" ] && cp -f "$prod/$f" "$img/"
    done
    # prebuilt boot (kernel tar'ından) — derleme boot.img üretmediyse
    if [ ! -f "$img/boot.img" ] && [ -f "$SRC/device/samsung/a15/prebuilts/boot.img" ]; then
        cp -f "$SRC/device/samsung/a15/prebuilts/boot.img" "$img/boot.img"
        warn "boot.img prebuilt'ten alındı (kaynaktan derlenmedi)"
    fi
    [ -f "$img/boot.img" ] || die "boot.img yok"

    if [ -f "$prod/super.img" ]; then
        cp -f "$prod/super.img" "$img/super.img"; ok "super.img (derlemeden)"
    else
        python3 "$KIT/scripts/05-make-super.py" --from-out "$prod" --out "$img/super.img" \
            || die "super.img üretilemedi"
        ok "super.img üretildi"
    fi

    local stock_ap; stock_ap="$(find "$WORK/stock/ap" -maxdepth 1 -name 'AP_*.tar' | head -1)"
    [ -n "$stock_ap" ] || die "stok AP yok: $WORK/stock/ap (önce --unpack)"

    local out_ap="$OUT/AP_SM-A155F_InfinityX-A17_${KERNEL_VARIANT}_$(date +%Y%m%d).tar"
    python3 "$KIT/scripts/05-make-ap-tar.py" --images "$img" --stock-ap "$stock_ap" --out "$out_ap" \
        2>&1 | tee "$LOGDIR/package.log" || die "AP tar (log: $LOGDIR/package.log)"
    grep -q 'VERDICT: clean' "$out_ap.audit.txt" || warn "audit temiz değil — $out_ap.audit.txt"
    ok "AP tar: $out_ap  ($(du -h "$out_ap" | cut -f1))"
    echo "   sha256: $(sha256sum "$out_ap" | cut -d' ' -f1)"
}

for st in "${STAGES[@]}"; do
    case "$st" in
        build)   need_space 150 "m bacon" ;;
        package) need_space 45 "paketleme" ;;
    esac
    space_report
    case "$st" in
        sync)    sync_stage ;;
        unpack)  unpack_stage ;;
        blobs)   blobs_stage ;;
        build)   build_stage ;;
        package) package_stage ;;
        *) die "bilinmeyen aşama: $st" ;;
    esac
done

printf '\n\033[1;32mTAMAM\033[0m  çıktılar: %s\n' "$OUT"
[ -d "$OUT" ] && ls -la "$OUT" | head -8
