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
#   bash scripts/08-wsl-build.sh --doctor      # 5 sn'lik teşhis (hiçbir şey kurmaz)
#   bash scripts/08-wsl-build.sh --soong       # yalnız soong bootstrap (bellek sınavı)
#   bash scripts/08-wsl-build.sh --dedupe      # PRODUCT_COPY_FILES ↔ soong çakışması temizle
#
# Her aşama kaldığı yerden devam eder; tekrar çalıştırmak güvenlidir.
# Ortam değişkenleri: SRC (kaynak ağacı), WORK, OUT, KIT, JOBS, WITH_GAPPS, KERNEL_VARIANT
set -uo pipefail

KIT="${KIT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"   # kit kendi dizininden
SRC="${SRC:-$HOME/infinity-x}"
WORK="${WORK:-$HOME/a15-work}"
OUT="${OUT:-$HOME/a15-out}"
IN_DIR="${IN_DIR:-$HOME/a15-in}"
RAM_GB=$(( $(awk '/MemTotal/{print $2}' /proc/meminfo) / 1024 / 1024 ))
SWAP_GB=$(( $(awk '/SwapTotal/{print $2}' /proc/meminfo) / 1024 / 1024 ))
# AOSP'de bir ninja işi tepe noktada ~3.5 GB ister. Swap'ı RAM gibi saymak
# ölümcül: kernel sürekli takas yapar (siso 'memory stall 1m/s') ve OOM killer
# derlemeyi SESSİZCE öldürür — log'da hata satırı görünmez. Bu yüzden swap
# yalnızca emniyet yastığı; iş sayısı RAM'e göre hesaplanır: RAM/4.
AUTO_JOBS=$(( RAM_GB / 4 ))
[ "$SWAP_GB" -ge 16 ] && [ "$RAM_GB" -ge 24 ] && AUTO_JOBS=$(( RAM_GB / 4 + 1 ))
[ "$AUTO_JOBS" -gt "$(nproc)" ] && AUTO_JOBS=$(nproc)
[ "$AUTO_JOBS" -lt 4 ] && AUTO_JOBS=4
JOBS="${JOBS:-$AUTO_JOBS}"
WITH_GAPPS="${WITH_GAPPS:-true}"
KERNEL_VARIANT="${KERNEL_VARIANT:-bakasu}"
REPO_URL="${REPO_URL:-https://github.com/ProjectInfinity-X/manifest}"
BRANCH="${BRANCH:-17}"
LOGDIR="${LOGDIR:-$HOME/a15-logs}"
ORIG_ARGS="$*"
trap on_exit EXIT

STAGES=()
while [ $# -gt 0 ]; do
    case "$1" in
        --all) STAGES=(sync unpack blobs build package); shift ;;
        --sync|--unpack|--blobs|--build|--package|--doctor|--soong|--dedupe) STAGES+=("${1#--}"); shift ;;
        --jobs) JOBS="$2"; shift 2 ;;
        --gapps) WITH_GAPPS="$2"; shift 2 ;;
        --kernel-variant) KERNEL_VARIANT="$2"; shift 2 ;;
        -h|--help) sed -n '2,18p' "$0"; exit 0 ;;
        *) echo "bilinmeyen argüman: $1"; exit 2 ;;
    esac
done
[ ${#STAGES[@]} -gt 0 ] || { sed -n '2,18p' "$0"; exit 2; }

mkdir -p "$LOGDIR" "$WORK" "$OUT"
# Her çıkışta iz bırak: 'tmux [exited]' olup ekranda hiçbir şey kalmadığında
# da sebep görülebilsin (die() ayrıca last-failure.txt yazar).
on_exit() {
    local rc=$? ; [ "$rc" -eq 0 ] && return 0
    {
        printf '%s · aşama=%s · çıkış=%s\n' "$(date '+%F %T')" "${STAGE:-?}" "$rc"
        printf 'komut: %s %s\n' "$(basename "${BASH_SOURCE[0]}")" "${ORIG_ARGS:-}"
        printf 'RAM=%sGB swap=%sGB JOBS=%s\n' "${RAM_GB:-?}" "${SWAP_GB:-?}" "${JOBS:-?}"
        for lf in build soong blobs unpack package; do
            [ -s "$LOGDIR/$lf.log" ] || continue
            printf '\n--- %s.log (son 8) ---\n' "$lf"
            tail -n 8 "$LOGDIR/$lf.log"
        done
    } > "$LOGDIR/last-exit.txt" 2>/dev/null || true
    [ -z "${_DIE_RAN:-}" ] && \
        printf '\033[33m  özet: %s (çıkış=%s)\033[0m\n' "$LOGDIR/last-exit.txt" "$rc" >&2
}

say()  { printf '\n\033[1;36m═══ %s ═══\033[0m\n' "$*"; }
ok()   { printf '\033[32m✓ %s\033[0m\n' "$*"; }
note() { printf '\033[90m· %s\033[0m\n' "$*"; }
warn() { printf '\033[33m! %s\033[0m\n' "$*"; }
die()  {
    _DIE_RAN=1
    printf '\033[31m✗ %s\033[0m\n' "$*" >&2
    # Tek dosyada özet: 'cat ~/a15-logs/last-failure.txt' ile paylaşılabilir
    # (tmux pane kapanınca kanıt kayboluyordu).
    {
        printf '=== %s · aşama: %s ===\n%s\n' "$(date '+%F %T')" "${STAGE:-?}" "$*"
        printf '\n--- ortam ---\nRAM=%sGB swap=%sGB JOBS=%s GOGC=%s GOMEMLIMIT=%s\n' \
            "$RAM_GB" "$SWAP_GB" "${JOBS:-?}" "${GOGC:-?}" "${GOMEMLIMIT:-?}"
        printf 'disk: %s\n' "$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')GB"
        for lf in build soong blobs unpack package; do
            [ -s "$LOGDIR/$lf.log" ] || continue
            printf '\n--- %s.log (son 20) ---\n' "$lf"
            tail -n 20 "$LOGDIR/$lf.log"
        done
    } > "$LOGDIR/last-failure.txt" 2>/dev/null || true
    printf '\033[33m  özet: %s\033[0m\n' "$LOGDIR/last-failure.txt" >&2
    exit 1
}
# Aşama başarısız olduğunda log'un kuyruğunu ekrana basar: aksi halde tmux
# oturumu sessizce '[exited]' oluyor ve sebep görünmüyordu.
die_log() {   # $1 = log dosyası, $2 = açıklama
    printf '\n\033[33m--- %s: son 20 satır ---\033[0m\n' "$(basename "$1")" >&2
    tail -n 20 "$1" >&2 2>/dev/null || true
    die "$2 (tam log: $1)"
}
# soong_build (Go) tek başına ~30 GB'a çıkabiliyor. GOMEMLIMIT sınıra yaklaşınca
# GC'yi sıklaştırır; GOGC küçük = daha erken/daha sık GC = daha az RSS.
# RAM < 32 GB makinelerde bu, build'in ölmesini engelleyen tek pratik yol.
tune_go() {
    # ⚠️  KANIT (2026-12-02): soong_ui, soong_build'i `env -i` ile başlatıyor
    #     (ps: /bin/sh -c ... && cd / && env -i "$BUILDER" --top ...).
    #     Yani GOGC/GOMEMLIMIT **soong_build'e ULAŞMIYOR**; bu değişkenler
    #     yalnız soong_ui'nin kendi sürecini (küçük) etkiler.
    #     Tek gerçek kaldıraç: fiziksel RAM + takas (+ makefile değiştirmemek).
    # ÖLÇÜLMÜŞ DERS (bkz. docs/14): GOMEMLIMIT canlı heap'in ALTINDA kalırsa Go
    # sürekli GC yapar ama belleği geri veremez → "GC ölüm sarmalı":
    #   GOGC=15 GOMEMLIMIT=12GiB → RSS 30GB + swap 32GB DOLU, stall 6.2 s/s
    #   GOGC=40 GOMEMLIMIT=19GiB → analiz 30 dk'da BİTTİ
    # Bu yüzden limit yüksek tutulur (RAM'in ~3/4'ü, en fazla 20GiB), GOGC da
    # düşürülmez. Kullanıcı env ile ezebilir.
    GOGC="${GOGC:-60}"
    if [ -z "${GOMEMLIMIT:-}" ]; then
        local gb=$(( RAM_GB * 3 / 4 ))
        [ "$gb" -gt 20 ] && gb=20
        [ "$gb" -lt 8 ] && gb=8
        GOMEMLIMIT="${gb}GiB"
    fi
    export GOGC GOMEMLIMIT
    printf '  soong: GOGC=%s GOMEMLIMIT=%s (RAM=%sGB swap=%sGB JOBS=%s)\n' \
        "$GOGC" "$GOMEMLIMIT" "$RAM_GB" "$SWAP_GB" "$JOBS"
    return 0
}

elapsed() { local s=$1; printf '%d dk %02d sn' $((s/60)) $((s%60)); }

# her aşamada disk tablosu: VHDX şişmesini erken yakalamak için
space_report() {
    printf '  bellek: %sGB RAM + %sGB swap (önerilen JOBS=%s, şu an %s)\n' \
        "$RAM_GB" "$SWAP_GB" "$AUTO_JOBS" "$JOBS"
    if pgrep -x soong_ui >/dev/null 2>&1 || pgrep -x ninja >/dev/null 2>&1 \
       || pgrep -x siso >/dev/null 2>&1; then
        printf '\033[33m  ! çalışan bir derleme var (pgrep) — ikinci derleme başlatma\033[0m\n'
    fi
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

prebuilts_stage() {
    local pre="$SRC/device/samsung/a15/prebuilts"
    mkdir -p "$pre"
    # 1) kernel tar → boot.img (hazır imaj; kaynak yok)
    if [ ! -f "$pre/boot.img" ] && [ -f "$KIT/device/samsung/a15/prebuilts/boot.img" ]; then
        cp -f "$KIT/device/samsung/a15/prebuilts/boot.img" "$pre/boot.img"
        ok "prebuilts/boot.img ← kit ($(stat -c%s "$pre/boot.img") B)"
    fi
    if [ ! -f "$pre/boot.img" ]; then
        local ktar=""
        case "$KERNEL_VARIANT" in
            stock)       ktar="$(find_input '*stock_optimized*GKI.tar*')" ;;
            bakasu)      ktar="$(find_input '*bakasu*GKI.tar*')" ;;
            kernelsunext) ktar="$(find_input '*kernelsunext*GKI.tar*')" ;;
        esac
        if [ -z "$ktar" ]; then
            ktar="$(find_input '*GKI.tar*')"
            [ -n "$ktar" ] && warn "KERNEL_VARIANT=$KERNEL_VARIANT tar'ı yok → $(basename "$ktar") kullanılıyor"
            [ "$KERNEL_VARIANT" != "stock" ] && [ -n "$ktar" ] \
                && warn "dikkat: bu çekirdek SUSFS/bakasu içermiyor (istenen: $KERNEL_VARIANT)"
        fi
        if [ -n "$ktar" ]; then
            local tmp; tmp="$(mktemp -d)"
            tar -xf "$ktar" -C "$tmp" 2>/dev/null || warn "kernel tar açılamadı: $ktar"
            local boot; boot="$(find "$tmp" -name 'boot.img' -print -quit)"
            if [ -n "$boot" ]; then
                cp -f "$boot" "$pre/boot.img"
                ok "prebuilts/boot.img ← $(basename "$ktar") ($(stat -c%s "$pre/boot.img") B)"
            else
                local img dtb
                img="$(find "$tmp" \( -name Image -o -name kernel \) -type f -print -quit)"
                dtb="$(find "$tmp" \( -name 'dtb.img' -o -name dtb \) -type f -print -quit)"
                [ -n "$img" ] && cp -f "$img" "$pre/kernel"
                [ -n "$dtb" ] && cp -f "$dtb" "$pre/dtb.img"
                [ -n "$img" ] || warn "kernel tar'ında boot.img/Image yok: $(ls "$tmp")"
            fi
            rm -rf "$tmp"
        else
            warn "kernel tar yok ($IN_DIR) — boot.img derlenemez"
        fi
    fi
    # 2) stok vendor_boot + dtbo (açılmış stok imajlardan)
    for f in vendor_boot.img dtbo.img; do
        if [ ! -f "$pre/$f" ] && [ -f "$WORK/stock/images/$f" ]; then
            cp -f "$WORK/stock/images/$f" "$pre/$f"; ok "prebuilts/$f ← stok ROM"
        fi
    done
    ls -la "$pre" 2>/dev/null | sed 's/^/     /'
    return 0
}

sync_stage() {
    say "repo sync (Infinity-X $BRANCH)"
    mkdir -p "$SRC"; cd "$SRC" || die "cd $SRC"
    command -v repo >/dev/null || die "repo yok → export PATH=\"\$HOME/bin:\$PATH\" (veya 07-wsl-setup.sh)"
    git config --global user.email >/dev/null 2>&1 || git config --global user.email "builder@localhost"
    git config --global user.name  >/dev/null 2>&1 || git config --global user.name  "A155F Builder"
    if [ ! -d .repo ]; then
        repo init --no-repo-verify --git-lfs -u "$REPO_URL" -b "$BRANCH" \
            -g default,-mips,-darwin,-notdefault \
            || { warn "repo init --git-lfs başarısız, lfs olmadan tekrar"; \
                 repo init --no-repo-verify -u "$REPO_URL" -b "$BRANCH" \
                     -g default,-mips,-darwin,-notdefault || die "repo init"; }
    fi
    local t0=$SECONDS
    repo sync -c -j"$JOBS" --no-clone-bundle --no-tags --optimized-fetch --retry-fetches 5 \
        2>&1 | tee "$LOGDIR/sync.log" || {
        warn "repo sync hata verdi — bozuk projeler onarılıp tekrar denenecek"
        bash "$KIT/scripts/11-sync-repair.sh" || die "repo sync (log: $LOGDIR/sync.log)"
    }
    ok "sync bitti: $(elapsed $((SECONDS-t0)))  boyut: $(du -sh .repo 2>/dev/null | cut -f1)"

    # cihaz + vendor ağaçları (kit'ten)
    mkdir -p device/samsung vendor/samsung .repo/local_manifests
    rm -rf device/samsung/a15 vendor/samsung/a15
    cp -a "$KIT/device/samsung/a15" device/samsung/a15
    cp -a "$KIT/vendor/samsung/a15" vendor/samsung/a15
    mkdir -p .repo/local_manifests
    cp -a "$KIT/local_manifests/a15.xml" .repo/local_manifests/a15.xml
    ok "cihaz ağacı yerleşti"
    prebuilts_stage
}

_wv_fill_arch() {   # $1=proje $2=kaynak apk → arm/arm64/x86/x86_64 eksiklerini doldur
    local proj="$1" src="$2" a dst
    for a in arm64 arm x86 x86_64; do
        dst="$proj/prebuilt/$a/webview.apk"
        [ -f "$dst" ] && [ "$(stat -c%s "$dst")" -gt 1000000 ] && continue
        mkdir -p "$(dirname "$dst")"
        cp -f "$src" "$dst" && warn "webview.apk → $a varyantına da kopyalandı"
    done
    return 0
}

ensure_exfat_progs() {   # fsck.exfat / mkfs.exfat modülleri (shell_and_utilities_system)
    local proj="$SRC/external/exfatprogs"
    if [ -f "$proj/Android.bp" ]; then
        return 0
    fi
    warn "external/exfatprogs yok (fsck.exfat/mkfs.exfat modülleri eksik) → klonlanıyor"
    mkdir -p "$SRC/external"
    local url br okc=1
    for url in https://android.googlesource.com/platform/external/exfatprogs \
               https://github.com/LineageOS/android_external_exfatprogs; do
        for br in main lineage-24.0 master; do
            if git clone --depth 1 -b "$br" "$url" "$proj" >/dev/null 2>&1; then
                okc=0; break 2
            fi
        done
        rm -rf "$proj"
        if git clone --depth 1 "$url" "$proj" >/dev/null 2>&1; then okc=0; break; fi
        rm -rf "$proj"
    done
    if [ "$okc" -eq 0 ] && [ -f "$proj/Android.bp" ]; then
        ok "external/exfatprogs ← $(git -C "$proj" log --oneline -1 | cut -c1-40)"
    else
        warn "exfatprogs klonlanamadı → BUILD_BROKEN_MISSING_REQUIRED_MODULES ile devam"
        warn " (ROM'exFAT SD kart desteği olmaz; düzeltmek için: bash $KIT/scripts/14-manual-clone.sh external/exfatprogs)"
    fi
    return 0
}

ensure_webview_apk() {   # soong: external/chromium-webview ... webview.apk does not exist
    local proj="$SRC/external/chromium-webview"
    local apk="$proj/prebuilt/arm64/webview.apk"
    if [ -f "$apk" ] && [ "$(stat -c%s "$apk")" -gt 1000000 ]; then
        return 0
    fi
    warn "webview.apk eksik/küçük (git-lfs dosyası) → düzeltiliyor"
    if [ -d "$proj/.git" ] || [ -f "$proj/.git" ]; then
        if git lfs version >/dev/null 2>&1; then
            ( cd "$proj" && git lfs install --local >/dev/null 2>&1 \
                && git lfs pull >/dev/null 2>&1 ) || true
            if [ -f "$apk" ] && [ "$(stat -c%s "$apk")" -gt 1000000 ]; then
                ok "webview.apk ← git lfs ($(stat -c%s "$apk") B)"
                _wv_fill_arch "$proj" "$apk"
                return 0
            fi
            warn "git lfs pull başarısız (ağ/yetki) → stok ROM APK'sı denenecek"
        else
            warn "git-lfs kurulu değil (sudo apt install -y git-lfs)"
        fi
    fi
    local stock
    stock="$(find "$WORK/stock/mnt" -type f -iname '*webview*.apk' -print -quit 2>/dev/null)"
    if [ -n "$stock" ] && [ "$(stat -c%s "$stock")" -gt 1000000 ]; then
        mkdir -p "$(dirname "$apk")"
        cp -f "$stock" "$apk"
        ok "webview.apk ← stok ROM: $(basename "$stock") ($(stat -c%s "$apk") B)"
        _wv_fill_arch "$proj" "$apk"
        return 0
    fi
    # proje git deposu değilse (repo'nun .git'i kırık) buraya düşülür
    [ -d "$proj" ] || warn "dizin yok: $proj (repo sync external/chromium-webview)"
    warn "proje deposu yok → git lfs çalıştırılamıyor"
    die "webview.apk temin edilemedi: $apk
   Seçenekler:
     1) sudo apt install -y git-lfs && cd $proj && git lfs pull
     2) Stok ROM'da WebView APK'sı bulunamadı; stock mnt'nin açık olduğundan emin ol:
        bash $KIT/scripts/02-unpack-stock.sh --populate-only"
    return 0
}

maybe_sync() {   # SKIP_SYNC=1 → ağaca hiç dokunma (soong cache'i korunur)
    if [ "${SKIP_SYNC:-0}" = "1" ]; then
        ok "SKIP_SYNC=1 → kit ağaçları senkronize EDİLMEDİ (soong cache'i korunur)"
        return 0
    fi
    sync_trees
}

sync_trees() {   # kit ağaçlarını (device + vendor) kaynak ağacına kopyalar
    # NEDEN DAMGA: rsync -a dosyaları kit'teki mtime ile yazar. 'git checkout'
    # her dosyanın mtime'ını değiştirdiği için, kit güncellemesi olmasa bile
    # rsync tüm ağacı yeniden yazıyor → soong "Android.bp/.mk değişti" sanıp
    # 60 DAKİKALIK analizi baştan yapıyor. Ağaç aynıysa rsync'i ATLIYORUZ.
    local stamp="$WORK/.kit-sync.stamp" want
    want="$(git -C "$KIT" rev-parse HEAD 2>/dev/null || echo yok)"
    want="$want-$( { git -C "$KIT" status --porcelain device vendor 2>/dev/null || true; } | md5sum | cut -c1-8)"
    if [ -f "$stamp" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$want" ] \
       && [ -f "$SRC/device/samsung/a15/device.mk" ] && [ -f "$SRC/vendor/samsung/a15/a15-vendor.mk" ]; then
        ok "ağaçlar zaten eşit (kit $want) — rsync atlandı (soong yeniden analiz etmez)"
        return 0
    fi

    mkdir -p "$SRC/device/samsung" "$SRC/vendor/samsung"
    if command -v rsync >/dev/null 2>&1; then
        rsync -a --delete "$KIT/vendor/samsung/a15/" "$SRC/vendor/samsung/a15/"
        # --exclude=prebuilts/: kit'te boot.img yoksa $SRC'de üretilmiş olanı
        # SİLMESİN (yoksa her --build "boot.img yok" ile ölüyordu)
        rsync -a --delete --exclude=prebuilts/ \
            "$KIT/device/samsung/a15/" "$SRC/device/samsung/a15/"
    else
        rm -rf "$SRC/vendor/samsung/a15" "$SRC/device/samsung/a15"
        cp -a "$KIT/vendor/samsung/a15" "$SRC/vendor/samsung/a15"
        cp -a "$KIT/device/samsung/a15" "$SRC/device/samsung/a15"
    fi
    mkdir -p "$WORK"; printf '%s\n' "$want" > "$stamp" 2>/dev/null || true
    [ -d "$SRC/vendor/samsung/a15" ] || die "vendor ağacı $SRC'ye kopyalanamadı"
    return 0
}

doctor_stage() {   # hiçbir şey kurmaz/derlemez; neyin eksik olduğunu söyler
    say "teşhis"
    local bad=0
    chk() {  # $1=durum(0/1) $2=etiket $3=çözüm
        if [ "$1" -eq 0 ]; then printf '\033[32m  ✓ %s\033[0m\n' "$2"
        else printf '\033[31m  ✗ %s\033[0m\n' "$2"; [ -n "$3" ] && printf '      → %s\n' "$3"
             bad=$((bad+1)); fi
    }
    chk $([ -d "$SRC/build" ] && echo 0 || echo 1) "kaynak ağacı: $SRC/build" "bash $KIT/scripts/08-wsl-build.sh --sync"

    local dev="$SRC/device/samsung/a15" ven="$SRC/vendor/samsung/a15"
    chk $([ -d "$dev" ] && echo 0 || echo 1) "cihaz ağacı: device/samsung/a15" "08 --blobs (sync_trees) veya elle kopyala"
    chk $([ -d "$ven" ] && echo 0 || echo 1) "vendor ağacı: vendor/samsung/a15" "08 --blobs"
    if [ -d "$dev" ]; then
        grep -q '^DEVICE_PATH := device/samsung/a15' "$dev/device.mk" \
            && chk 0 "device.mk: DEVICE_PATH tanımlı" \
            || chk 1 "device.mk: DEVICE_PATH YOK (soong '/apps/...' hatası)" "kit'i güncelle (git checkout FETCH_HEAD)"
    fi

    local wv="$SRC/external/chromium-webview/prebuilt/arm64/webview.apk"
    if [ -f "$wv" ] && [ "$(stat -c%s "$wv")" -gt 1000000 ]; then
        chk 0 "webview.apk ($(stat -c%s "$wv") B)"
    else
        chk 1 "webview.apk eksik (git-lfs)" "sudo apt install -y git-lfs; cd $SRC/external/chromium-webview && git lfs pull"
    fi

    # Windows'a nefes payı: WSL host RAM'inin neredeyse tamamını alıyorsa
    # soong 'memory stall' + Windows memory compression kaçınılmaz.
    local host_gb=0
    if command -v powershell.exe >/dev/null 2>&1; then
        host_gb="$(timeout 20 powershell.exe -NoProfile -Command \
            '(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory' 2>/dev/null \
            | tr -dc '0-9')"
        host_gb=$(( ${host_gb:-0} / 1073741824 ))
    fi
    if [ "$host_gb" -gt 0 ] && [ "$RAM_GB" -ge $(( host_gb - 3 )) ]; then
        chk 1 "WSL host RAM'inin neredeyse tamamını alıyor (host ${host_gb}GB, WSL ${RAM_GB}GB) → Windows boğulur" \
            "bash $KIT/scripts/16-wslconfig.sh && wsl --shutdown (PowerShell)"
    elif [ "$host_gb" -gt 0 ]; then
        chk 0 "WSL/host RAM dengesi (host ${host_gb}GB, WSL ${RAM_GB}GB)"
    fi

    # OOM killer: soong_build takasa itilmezse öldürülür (swappiness=100 şart)
    if swapon --show=NAME --noheadings 2>/dev/null | grep -q . ; then
        local swp; swp="$(cat /proc/sys/vm/swappiness)"
        if [ "${swp:-0}" -lt 100 ]; then
            chk 1 "vm.swappiness=$swp → RAM dolunca OOM killer soong_build'i öldürür" \
                "bash $KIT/scripts/07-wsl-setup.sh --swap 32G --skip-apt"
        else
            chk 0 "vm.swappiness=$swp (OOM yerine takas)"
        fi
    fi

    if [ -f "$SRC/external/exfatprogs/Android.bp" ]; then
        chk 0 "exfatprogs (fsck.exfat/mkfs.exfat)"
    else
        chk 1 "exfatprogs yok → kati 'fsck.exfat' hatası" \
            "bash $KIT/scripts/14-manual-clone.sh external/exfatprogs"
    fi

    local want have
    want="$(grep -cvE '^\s*(#|$)' "$KIT/vendor/samsung/a15/proprietary-files.txt" 2>/dev/null || echo 0)"
    have="$(find "$ven/proprietary" -type f 2>/dev/null | wc -l)"
    # %85 eşiği: APEX iç yolları ve manifest'te olup hiçbir stok imajda
    # bulunmayan birkaç giriş normaldir (03 'eksik: N' raporuna bak).
    if [ "$have" -ge $((want * 85 / 100)) ] && [ "$want" -gt 0 ]; then
        chk 0 "blob'lar: $have dosya (liste $want, eksik ~$((want - have)))"
    else
        chk 1 "blob'lar: $have/$want dosya" "bash $KIT/scripts/03-extract-blobs.sh"
    fi

    local pre="$dev/prebuilts"
    if [ -f "$pre/boot.img" ] && [ "$(stat -c%s "$pre/boot.img")" -gt 10000000 ]; then
        chk 0 "prebuilts/boot.img ($(stat -c%s "$pre/boot.img") B)"
    else
        chk 1 "prebuilts/boot.img yok/çok küçük" "kernel tar'ı ~/a15-in içine koy (07 --kernel)"
    fi

    local jv=1; command -v java >/dev/null 2>&1 && java -version 2>&1 | head -1 | grep -q '\"21' && jv=0
    chk "$jv" "JDK 21" "sudo apt install openjdk-21-jdk"
    chk "$(command -v lpmake >/dev/null 2>&1 && echo 0 || echo 1)" "lpmake" "bash $KIT/scripts/07-wsl-setup.sh"
    chk "$(command -v lpunpack >/dev/null 2>&1 && echo 0 || echo 1)" "lpunpack" "bash $KIT/scripts/07-wsl-setup.sh"
    chk "$([ -f "$WORK/stock/parts/vendor.img" ] && echo 0 || echo 1)" "stok bölüm imajları" "bash $KIT/scripts/02-unpack-stock.sh"
    chk "$([ -n "$(ls -A "$WORK/stock/mnt/vendor" 2>/dev/null)" ] && echo 0 || echo 1)" "mnt açık (vendor)" "sudo apt install -y erofs-utils e2fsprogs p7zip-full; 02 --populate-only"
    chk "$([ -f "$WORK/stock/ap/$(ls "$WORK/stock/ap" 2>/dev/null | grep -m1 '^AP_.*\.tar$')" ] && echo 0 || echo 1)" "stok AP tar" "08 --unpack"

    if [ "$SWAP_GB" -lt 24 ]; then
        chk 1 "swap ${SWAP_GB}GB (<24GB) — soong_build tek başına ~30GB istiyor" \
            "bash $KIT/scripts/07-wsl-setup.sh --swap 32G"
    else
        chk 0 "swap ${SWAP_GB}GB"
    fi
    printf '  RAM=%sGB → önerilen JOBS=%s (şu an %s)\n' "$RAM_GB" "$AUTO_JOBS" "$JOBS"
    if [ "$JOBS" -gt "$AUTO_JOBS" ]; then
        chk 1 "JOBS=$JOBS RAM'e göre fazla (OOM riski)" "JOBS=$AUTO_JOBS ile çalıştır"
    else
        chk 0 "JOBS=$JOBS (RAM'e uygun)"
    fi
    local oomc; oomc="$(dmesg 2>/dev/null | grep -ci 'out of memory\|oom-kill' || true)"
    if [ "${oomc:-0}" -gt 0 ]; then
        chk 1 "dmesg: ${oomc} OOM kaydı — derleme öldürülmüş olabilir" "JOBS=6 ile tekrar dene"
    else
        chk 0 "OOM kaydı yok"
    fi

    local free; free=$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')
    chk "$([ "${free:-0}" -ge 200 ] && echo 0 || echo 1)" "boş disk: ${free}GB (>=200)" "m clean / ccache temizliği"

    say "son loglar"
    local any=0 f
    for f in build blobs unpack package; do
        [ -f "$LOGDIR/$f.log" ] || continue
        any=1
        printf '\n\033[33m--- %s.log (son 12 hata/hata yoksa son 8 satır) ---\033[0m\n' "$f"
        local hits
        hits="$(grep -En 'error:|ERROR|✗|HATA|FAILED|fatal:|ninja: build stopped' "$LOGDIR/$f.log" | tail -12)"
        if [ -n "$hits" ]; then printf '%s\n' "$hits"; else tail -8 "$LOGDIR/$f.log"; fi
    done
    [ "$any" -eq 1 ] || printf '  (henüz log yok)\n'
    if [ -f "$LOGDIR/all2.log" ]; then
        printf '\n\033[33m--- all2.log (son 8) ---\033[0m\n'; tail -8 "$LOGDIR/all2.log"
    fi
    echo
    if [ "$bad" -eq 0 ]; then ok "her şey yerinde — derlemeye hazır"
    else die "$bad eksik var (yukarıdaki → satırlarına bak)"; fi
    return 0
}

unpack_stage() {
    say "stok ROM açılıyor"
    local zip; zip="$(find_input '*_fac.zip')"
    [ -n "$zip" ] || die "stok zip yok: $IN_DIR/*_fac.zip"
    ok "girdi: $(basename "$zip") ($(du -h "$zip" | cut -f1))"
    bash "$KIT/scripts/02-unpack-stock.sh" "$zip" 2>&1 | tee "$LOGDIR/unpack.log"
    [ "${PIPESTATUS[0]}" -eq 0 ] || die_log "$LOGDIR/unpack.log" "stok açma"
    ok "imajlar: $WORK/stock/images"
    return 0
}

blobs_stage() {
    say "2933 blob çıkarılıyor"
    [ -d "$WORK/stock/mnt" ] || die "stok imajları açılmamış → bash $KIT/scripts/02-unpack-stock.sh"
    [ -f "$WORK/stock/parts/vendor.img" ] || die "bölüm imajları yok ($WORK/stock/parts/*.img) → bash $KIT/scripts/02-unpack-stock.sh"
    # --strict YOK: APEX içindeki birkaç yol hiçbir stok imajda bulunmaz,
    # bu yüzden katı mod tüm derlemeyi iptal ediyordu. Eksik sayısına göre karar:
    bash "$KIT/scripts/03-extract-blobs.sh" 2>&1 | tee "$LOGDIR/blobs.log"
    [ "${PIPESTATUS[0]}" -eq 0 ] || die_log "$LOGDIR/blobs.log" "blob çıkarma"
    local miss
    miss=$(grep -o 'eksik: [0-9]*' "$LOGDIR/blobs.log" | tail -1 | tr -dc '0-9')
    if [ "${miss:-0}" -gt 150 ]; then
        die "${miss} blob eksik — stok imajlar açılmamış olabilir. Log: $LOGDIR/blobs.log"
    elif [ "${miss:-0}" -gt 0 ]; then
        warn "${miss} blob eksik (APEX/iç içerik); rapor: $WORK/reports/blobs-missing.txt"
    else
        ok "tüm blob'lar çıkarıldı"
    fi
    python3 "$KIT/scripts/verify-blobs.py" \
        --stock "$WORK/stock/mnt" \
        --list  "$KIT/vendor/samsung/a15/proprietary-files.txt" \
        --report "$WORK/reports/blob-coverage.md" || warn "bazı blob'lar eksik (rapor: $WORK/reports)"
    # 03, blob'ları KİT ağacına yazar; derleme $SRC'yi okur → senkronla.
    # (Eskiden bu kopyalama yoktu: "hazır" yazıyordu ama $SRC/vendor boştu.)
    sync_trees
    ok "blob'lar hazır: $SRC/vendor/samsung/a15/proprietary ($(du -sh "$SRC/vendor/samsung/a15/proprietary" 2>/dev/null | cut -f1))"
    return 0
}

# Kati: "overriding commands for target out/target/product/a15/..." → aynı hedefe
# hem soong modülü hem PRODUCT_COPY_FILES kuruyor. Kaynağı bizim vendor .mk'si
# olduğunda satırı sileriz (soong zaten kuruyor). 2026-12-03: audio_effects.xml.
dedupe_stage() {
    local py="$KIT/scripts/19-dedupe.py"
    [ -f "$py" ] || { warn "19-dedupe.py yok (kit eski) → atlandı"; return 0; }
    if ! ls "$SRC"/out/soong/installs-*.mk >/dev/null 2>&1; then
        warn "installs-*.mk yok (soong henüz üretmedi) → çakışma taraması atlandı"
        return 0
    fi
    say "kopya hedef çakışması taraması (PRODUCT_COPY_FILES ↔ soong)"
    python3 "$py" --src "$SRC" --product a15 2>&1 | sed 's/^/   /'
}

build_stage() {
    say "m bacon (WITH_GAPPS=$WITH_GAPPS, -j$JOBS)"
    [ -d "$SRC/build" ] || die "kaynak yok: $SRC (önce --sync)"
    # SIRA ÖNEMLİ: önce kit ağaçlarını $SRC'ye eşitle (device.mk/BoardConfig
    # düzeltmeleri buradan geçer), sonra prebuilts (boot.img) üret — aksi halde
    # rsync --delete taze boot.img'i siler.
    maybe_sync
    ensure_webview_apk
    ensure_exfat_progs
    [ -d "$SRC/vendor/samsung/a15/proprietary" ] || die "blob'lar yok (önce --blobs)"
    dedupe_stage        # kati "overriding commands" hatasını önler (idempotent)
    prebuilts_stage
    [ -f "$SRC/device/samsung/a15/prebuilts/boot.img" ] \
        || die "prebuilts/boot.img yok → m bacon boot üretemez (kernel tar'ı $IN_DIR içinde mi?)"
    cd "$SRC" || die "cd"
    set +u
    # shellcheck disable=SC1091
    source build/envsetup.sh >/dev/null
    lunch infinity_a15-userdebug >/dev/null || die "lunch (cihaz ağacı hatalı)"
    set -u
    command -v m >/dev/null || die "m komutu yok — envsetup yüklenmedi"
    local t0=$SECONDS
    if [ "$JOBS" -gt "$AUTO_JOBS" ]; then
        warn "JOBS=$JOBS RAM(${RAM_GB}GB) için fazla → $AUTO_JOBS kullanılacak"
        JOBS="$AUTO_JOBS"
    fi
    tune_go
    WITH_GAPPS="$WITH_GAPPS" m bacon -j"$JOBS" 2>&1 | tee "$LOGDIR/build.log"
    local brc=${PIPESTATUS[0]}
    if [ "$brc" -ne 0 ]; then
        # Sessiz ölüm (log'da error yok + süreç kayboldu) = OOM killer
        if ! grep -qE 'error:|FAILED:|ninja: build stopped' "$LOGDIR/build.log" \
           && grep -qE 'memory stall|trace_sys_linux' "$LOGDIR/build.log"; then
            printf '\n\033[31m✗ derleme sessizce öldü — OOM killer imzası\033[0m\n'
            printf '   RAM=%sGB swap=%sGB JOBS=%s → daha az iş ile tekrar dene:\n' \
                "$RAM_GB" "$SWAP_GB" "$JOBS"
            printf '     JOBS=6 bash %s --build --package\n' "$KIT/scripts/08-wsl-build.sh"
            printf '   swap artır:  bash %s --swap 32G\n' "$KIT/scripts/07-wsl-setup.sh"
            printf '   soong_build -j'den bağımsız 30GB'a çıkabilir; GOMEMLIMIT=%sGiB\n' \
                "$(( RAM_GB * 2 / 3 ))"
        fi
        die_log "$LOGDIR/build.log" "derleme"
    fi
    ok "derleme bitti: $(elapsed $((SECONDS-t0)))"
    ls -la out/target/product/a15/*.zip 2>/dev/null | tail -3
}

soong_stage() {   # yalnızca blueprint/soong ayrıştırma: "m nothing"
    say "soong bootstrap (m nothing) — 5-15 dk, bellek sınavı"
    [ -d "$SRC/build" ] || die "kaynak yok: $SRC (önce --sync)"
    maybe_sync
    ensure_webview_apk
    ensure_exfat_progs
    cd "$SRC" || die "cd $SRC"
    set +u
    # shellcheck disable=SC1091
    source build/envsetup.sh >/dev/null
    lunch infinity_a15-userdebug >/dev/null || die "lunch (cihaz ağacı hatalı)"
    set -u
    tune_go
    local t0=$SECONDS
    m nothing -j"$JOBS" 2>&1 | tee "$LOGDIR/soong.log"
    [ "${PIPESTATUS[0]}" -eq 0 ] || die_log "$LOGDIR/soong.log" "soong bootstrap"
    ok "soong geçti: $(elapsed $((SECONDS-t0))) — ayrıştırma belleğe sığdı"
    echo "   şimdi tam derleme: JOBS=$JOBS bash $KIT/scripts/08-wsl-build.sh --build --package"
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
        2>&1 | tee "$LOGDIR/package.log"
    [ "${PIPESTATUS[0]}" -eq 0 ] || die_log "$LOGDIR/package.log" "AP tar"
    grep -q 'VERDICT: clean' "$out_ap.audit.txt" || warn "audit temiz değil — $out_ap.audit.txt"
    ok "AP tar: $out_ap  ($(du -h "$out_ap" | cut -f1))"
    echo "   sha256: $(sha256sum "$out_ap" | cut -d' ' -f1)"
    return 0
}

# --- ortam/durum özeti: hata alsak bile ilk bakışta durum görünsün --------
printf '\033[36m%s\033[0m\n' "ortam"
printf '  KIT=%s\n  SRC=%s\n  WORK=%s\n  OUT=%s\n  JOBS=%s\n' \
    "$KIT" "$SRC" "$WORK" "$OUT" "$JOBS"
p_img=0; m_open=0
for _p in system system_ext product vendor odm vendor_dlkm; do
    [ -f "$WORK/stock/parts/$_p.img" ] && p_img=$((p_img+1))
    [ -n "$(ls -A "$WORK/stock/mnt/$_p" 2>/dev/null)" ] && m_open=$((m_open+1))
done
printf '  stok: parts=%s/6 imaj, mnt=%s/6 açık, AP tar=%s\n' "$p_img" "$m_open" \
    "$(find "$WORK/stock/ap" -maxdepth 1 -name 'AP_*.tar' -print -quit 2>/dev/null | wc -l)"
printf '  disk: %sGB boş\n' "$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')"
if [ "$m_open" -eq 0 ]; then
    printf '\033[33m! mnt boş → blob çıkarma çalışmaz. Önce:\033[0m\n'
    printf '    sudo apt install -y erofs-utils e2fsprogs p7zip-full\n'
    printf '    bash %s --populate-only\n' "$KIT/scripts/02-unpack-stock.sh"
fi

for st in "${STAGES[@]}"; do
    STAGE="$st"
    case "$st" in
        build)   need_space 150 "m bacon" ;;
        package) need_space 45 "paketleme" ;;
        doctor|soong) : ;;
    esac
    space_report
    case "$st" in
        sync)    sync_stage ;;
        unpack)  unpack_stage ;;
        blobs)   blobs_stage ;;
        build)   build_stage ;;
        dedupe)  dedupe_stage ;;
        package) package_stage ;;
        doctor)  doctor_stage ;;
        soong)   soong_stage ;;
        *) die "bilinmeyen aşama: $st" ;;
    esac
done

printf '\n\033[1;32mTAMAM\033[0m  çıktılar: %s\n' "$OUT"
[ -d "$OUT" ] && ls -la "$OUT" | head -8
