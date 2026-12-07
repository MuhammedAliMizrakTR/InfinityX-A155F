#!/usr/bin/env bash
# 20-resume.sh — soong analizini ATLAYARAK devam et (kati + ninja)
#
# Neden: `m bacon` her çağrıda soong_build'i baştan çalıştırır (~50-60 dk).
# Ama Make katmanındaki bir düzeltme (PRODUCT_COPY_FILES satırı, device.mk ...)
# soong'un ürettiği ninja'yı DEĞİŞTİRMEZ. Bu script soong_ui'nin yaptığı işi
# temiz bir ortamda (env -i) elle yapar:
#   1) ckati  → out/build-infinity_a15.ninja        (Make grafiği, ~2-4 dk)
#   2) ckati  → out/build-infinity_a15-package.ninja (paketleme, ~10 sn)
#   3) combined-*.ninja (soong_ui şablonu birebir)
#   4) ninja  → bacon                                (mevcut soong ninja'sı ile)
#
# Kullanım:
#   bash scripts/20-resume.sh --check            # SADECE Make grafiği (scratch suffix, ~3 dk)
#   bash scripts/20-resume.sh --resume           # kati + ninja ile derlemeye devam (soong YOK)
#   bash scripts/20-resume.sh --dry-run          # komutları yaz, çalıştırma
#   bash scripts/20-resume.sh --release <ad>     # TARGET_RELEASE'i elle seç
#
# Neden env -i: kabuğunda kalan TARGET_RELEASE / OUT gibi değişkenler kati'yi
# bozuyor ("No release config found for TARGET_RELEASE: cp2a",
# "out/target/product/a15/release-config: No such file"). soong_ui de kati'yi
# kendi kurduğu kontrollü ortamla çalıştırır.
#
# Argüman seti LineageOS 22.2 kaynağından alındı:
#   build/soong/ui/build/kati.go   (runKatiBuild / runKatiPackage)
#   build/soong/ui/build/build.go  (combinedBuildNinjaTemplate)
#   build/soong/ui/build/ninja.go  (-j, -w missingoutfile=err, env-*.sh)
#   build/soong/ui/build/config.go (BUILD_DATETIME_FILE, DIST_DIR, JAVA_HOME ...)
set -uo pipefail

SRC="${SRC:-$HOME/infinity-x}"
PRODUCT="${PRODUCT:-infinity_a15}"
DEVICE="${DEVICE:-a15}"
DEVICE_DIR="${DEVICE_DIR:-device/samsung/$DEVICE}"
JOBS="${JOBS:-4}"
HOST_TAG="linux-x86"
OUT="out"
MODE="check"
REL_OVERRIDE=""
NO_KATI=0
NO_SYNC=0
NO_REPO_FIX=0
NO_SHIM=0
NO_REPO_PATCH=0
NO_LFI_FIX=0

while [ $# -gt 0 ]; do
    case "$1" in
        --check)   MODE="check" ;;
        --resume)  MODE="resume" ;;
        --dry-run) MODE="dry" ;;
        --release) REL_OVERRIDE="${2:-}"; shift ;;
        --no-kati) NO_KATI=1 ;;
        --no-sync) NO_SYNC=1 ;;
        --no-repo-fix) NO_REPO_FIX=1 ;;
        --no-shim) NO_SHIM=1 ;;
        --no-repo-patch) NO_REPO_PATCH=1 ;;
        --no-lfi-fix) NO_LFI_FIX=1 ;;
        -j|--jobs) JOBS="$2"; shift 2 ;;
        -h|--help) sed -n '2,30p' "$0"; exit 0 ;;
        *) echo "bilinmeyen: $1" >&2; exit 2 ;;
    esac
    shift
done

B=$'\033[1m'; R=$'\033[0m'; G=$'\033[32m'; Y=$'\033[33m'; RD=$'\033[31m'; D=$'\033[90m'
say() { printf '\n%s▸ %s%s\n' "$B" "$*" "$R"; }
ok()  { printf '%s✓ %s%s\n' "$G" "$*" "$R"; }
warn(){ printf '%s! %s%s\n' "$Y" "$*" "$R"; }
die() { printf '%s✗ %s%s\n' "$RD" "$*" "$R" >&2; exit 1; }

[ -d "$SRC/build/make" ] || die "kaynak yok: $SRC"
cd "$SRC" || die "cd $SRC"

CKATI="prebuilts/build-tools/$HOST_TAG/bin/ckati"
NINJA="prebuilts/build-tools/$HOST_TAG/bin/ninja"
SOONG_NINJA="$OUT/soong/build.$PRODUCT.ninja"

# ── ön koşullar ────────────────────────────────────────────────────────────
KIT_REPO="$(cd "$(dirname "$0")/.." && pwd)"
VER="$(git -C "$KIT_REPO" rev-parse --short HEAD 2>/dev/null || echo yerel)"
printf '%s20-resume sürümü: %s%s\n' "$D" "$VER" "$R"
say "ön koşullar"
if [ "$MODE" != "dry" ]; then
    [ -x "$CKATI" ] || die "$CKATI yok (prebuilts/build-tools eksik)"
    [ -f "$OUT/soong/make_vars-$PRODUCT.mk" ] || die "$OUT/soong/make_vars-$PRODUCT.mk yok → önce bir kez 'm' çalışmış olmalı"
    [ -f "$OUT/soong/Android-$PRODUCT.mk" ]   || die "$OUT/soong/Android-$PRODUCT.mk yok → soong çıktısı eksik"
    if [ "$MODE" = "resume" ]; then
        [ -f "$SOONG_NINJA" ] || die "$SOONG_NINJA yok → soong hiç bitmemiş; normal 'm bacon' gerekir"
    fi
    ok "ckati var"
    [ -f "$SOONG_NINJA" ] && ok "soong ninja mevcut: $(du -h "$SOONG_NINJA" | cut -f1)"
    [ -f "$OUT/soong/installs-$PRODUCT.mk" ] && ok "installs-$PRODUCT.mk mevcut (dedupe çalışabilir)"
else
    printf '%s  (kuru çalıştırma: ön koşullar atlandı)%s\n' "$D" "$R"
fi

# ── 00) kit ağaçlarını $SRC'ye eşitle ──────────────────────────────────────
# 20-resume soong_ui'yi atladığı için 08'in yaptığı sync'i kendisi yapmalı;
# yoksa kit'teki BoardConfig/device.mk değişiklikleri derlemeye hiç ulaşmaz.
if [ "$MODE" != "dry" ] && [ "${NO_SYNC:-0}" != "1" ]; then
    say "kit ağaçları eşitleniyor (device/samsung/$DEVICE + vendor/samsung/$DEVICE)"
    if command -v rsync >/dev/null 2>&1; then
        for t in "device/samsung/$DEVICE" "vendor/samsung/$DEVICE"; do
            [ -d "$KIT_REPO/$t" ] || continue
            mkdir -p "$SRC/$t"
            rsync -a --exclude 'proprietary/' "$KIT_REPO/$t/" "$SRC/$t/"
            printf '   ✓ %s\n' "$t"
        done
    else
        warn "rsync yok → sync atlandı (kit değişiklikleri uygulanmaz!)"
    fi
fi

# ── 000) repo manifest sağlığı ─────────────────────────────────────────────
# Derleme sırasında bir adım `repo manifest` çağırıyor; manifestteki bir proje
# diskte yoksa Python istisnası atıp ninja'yı düşürüyor. Eksik dizinler boş git
# deposu olarak onarılır (projenin içeriği bu derlemede kullanılmıyor).
if [ "$MODE" != "dry" ] && [ "${NO_REPO_FIX:-0}" != "1" ] && [ -d "$SRC/.repo" ]; then
    if [ ! -f "$KIT_REPO/scripts/24-repo-fix.sh" ]; then
        warn "24-repo-fix.sh YOK → kit kopyası güncel değil!"
        warn "   düzelt: cd $KIT_REPO && git fetch --depth 1 && git checkout FETCH_HEAD"
    elif bash "$KIT_REPO/scripts/24-repo-fix.sh" --src "$SRC" 2>&1 | sed 's/^/   /'; then
        :
    else
        warn "repo manifest onarılamadı → şim devreye girecek"
    fi

    # Kalıcı koruma: derleme PATH'inin başına repo şimi (gerçek repo düşerse
    # 'manifest' için yedek manifest üretip 0 döner).
    if [ "${NO_SHIM:-0}" != "1" ]; then
        bash "$KIT_REPO/scripts/25-repo-shim.sh" --src "$SRC" 2>&1 | sed 's/^/   /' || \
            warn "repo şimi kurulamadı → repo manifest hatası derlemeyi düşürebilir"
    fi

    # Kök çözüm: repo aracının kendisini yamala (eksik proje dizininde istisna
    # atmasın). Çağrı hangi yoldan gelirse gelsin etkilidir.
    if [ "${NO_REPO_PATCH:-0}" != "1" ] && [ -f "$KIT_REPO/scripts/28-repo-patch.py" ]; then
        python3 "$KIT_REPO/scripts/28-repo-patch.py" --src "$SRC" 2>&1 | sed 's/^/   /' || \
            warn "repo yaması uygulanamadı (şim devrede kalır)"
    fi
fi

# ── 0) kopya çakışmalarını temizle (idempotent, ~2 sn) ─────────────────────
DEDUPE="$(cd "$(dirname "$0")" && pwd)/19-dedupe.py"
if [ -f "$DEDUPE" ] && [ -f "$OUT/soong/installs-$PRODUCT.mk" ]; then
    say "kopya çakışması taraması (PRODUCT_COPY_FILES ↔ soong)"
    python3 "$DEDUPE" --src "$SRC" --product "$DEVICE" --prune-missing 2>&1 | sed 's/^/   /'
else
    warn "dedupe atlandı (19-dedupe.py veya installs-*.mk yok)"
fi

# ── kırık ürün listeleri (yarım sync) ──────────────────────────────────────
GUARD="$(cd "$(dirname "$0")" && pwd)/23-products-guard.py"
if [ -f "$GUARD" ] && [ "$MODE" != "dry" ]; then
    say "ürün listesi denetimi (AndroidProducts.mk)"
    python3 "$GUARD" --src "$SRC" 2>&1 | sed 's/^/   /'
fi

# ── prebuilts: boot.img / kernel / dtbo / vendor_boot ──────────────────────
PRE_SCRIPT="$(cd "$(dirname "$0")" && pwd)/21-prebuilts.sh"
if [ -f "$PRE_SCRIPT" ] && [ "$MODE" != "dry" ]; then
    say "prebuilts hazırlığı (BoardConfig'in beklediği imajlar)"
    bash "$PRE_SCRIPT" --src "$SRC" 2>&1 | sed 's/^/   /'
else
    warn "21-prebuilts.sh yok → imaj hazırlığı atlandı"
fi

# ── TARGET_RELEASE: önceki BAŞARILI derlemenin izinden ─────────────────────
# release_config.mk, adı "$OUT/soong/release-config/release_config-<ürün>-<release>.vars"
# olan dosyayı üretir. Kabuktaki değere GÜVENMİYORUZ (sahada "cp2a" sızıyordu).
REL=""
if [ -n "$REL_OVERRIDE" ]; then
    REL="$REL_OVERRIDE"
    ok "TARGET_RELEASE (elle): $REL"
else
    for f in "$OUT"/soong/release-config/release_config-"$PRODUCT"-*.vars; do
        [ -e "$f" ] || continue
        b="$(basename "$f")"
        REL="${b#release_config-$PRODUCT-}"; REL="${REL%.vars}"
    done
    if [ -z "$REL" ]; then
        # make_vars içinde listelenmiş olabilir (ALL_RELEASE_CONFIGS_FOR_PRODUCT)
        if [ -f "$OUT/soong/make_vars-$PRODUCT.mk" ]; then
            REL="$(grep -m1 -oE 'ALL_RELEASE_CONFIGS_FOR_PRODUCT[[:space:]]*:=[[:space:]]*[A-Za-z0-9_. -]+' \
                    "$OUT/soong/make_vars-$PRODUCT.mk" 2>/dev/null \
                    | sed 's/.*:=[[:space:]]*//' | awk '{print $1}')"
        fi
    fi
    if [ -n "$REL" ]; then ok "TARGET_RELEASE: $REL (önceki derlemeden)";
    else warn "TARGET_RELEASE tespit edilemedi — kati kendisi listeleyecek (--release <ad> ile seç)"; fi
fi

# ── out/release-config ikilisi (soong üretir, kati çağırır) ────────────────
if [ ! -x "$OUT/release-config" ]; then
    for cand in "$OUT/host/$HOST_TAG/bin/release-config" "$OUT/soong/host/$HOST_TAG/release-config"; do
        if [ -x "$cand" ]; then
            ln -sf "$PWD/$cand" "$OUT/release-config" 2>/dev/null && ok "out/release-config → $cand"
            break
        fi
    done
    [ -x "$OUT/release-config" ] || warn "out/release-config yok (kati üretmek zorunda kalabilir)"
else
    ok "out/release-config mevcut"
fi

# ── JAVA: soong/make_vars-*.mk ile BİREBİR aynı olmalı ────────────────────
# make_vars "Soong variable check failed" verir; Soong bu yolları RELATIVE saklar
# (ör. ANDROID_JAVA8_HOME=prebuilts/jdk/jdk8/linux-x86). Absolute verirsek uyuşmaz.
JH=""; J8=""
for _jdk in prebuilts/jdk/jdk21 prebuilts/jdk/jdk17 prebuilts/jdk/jdk11; do
    if [ -d "$PWD/$_jdk/$HOST_TAG" ]; then JH="$_jdk/$HOST_TAG"; break; fi
done
J8="$JH"
[ -d "$PWD/prebuilts/jdk/jdk8/$HOST_TAG" ] && J8="prebuilts/jdk/jdk8/$HOST_TAG"
[ -n "$JH" ] && ok "java: $JH  ·  java8: $J8"

# BUILD_DATETIME_FILE (kati bunu okur; soong_ui config.go:489)
BDT="$PWD/$OUT/build_date.txt"
[ -f "$BDT" ] || { mkdir -p "$(dirname "$BDT")"; date +%s > "$BDT"; }

# ── TEMİZ ORTAM (env -i) ───────────────────────────────────────────────────
# Kabuktaki TARGET_RELEASE/OUT/OUT_DIR gibi artıklar kati'yi bozuyor.
SYS_PATH="$PWD/prebuilts/build-tools/path/$HOST_TAG:$PWD/prebuilts/build-tools/$HOST_TAG/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
# repo şimi (derleme adımlarının 'repo manifest' çağrısı asla düşmesin)
[ -x "$SRC/.a15-bin/repo" ] && SYS_PATH="$SRC/.a15-bin:$SYS_PATH"
ENVV=(
  "PATH=$SYS_PATH"
  "HOME=$HOME"
  "USER=${USER:-builder}"
  "LOGNAME=${USER:-builder}"
  "TMPDIR=${TMPDIR:-/tmp}"
  "LANG=C.UTF-8" "LC_ALL=C.UTF-8" "LC_MESSAGES=C"
  "SHELL=/bin/bash"
  "TARGET_PRODUCT=$PRODUCT"
  "TARGET_BUILD_VARIANT=userdebug"
  "OUT_DIR=$OUT"
  "ANDROID_BUILD_TOP=$PWD"
  "BUILD_DATETIME_FILE=$BDT"
  "HAS_BUILD_NUMBER=false"
  "BUILD_USERNAME=${USER:-builder}"
  "DIST_DIR=$PWD/$OUT/dist"
  "PYTHONDONTWRITEBYTECODE=1"
  "UNZIP_DISABLE_ZIPBOMB_DETECTION=TRUE"
)
[ -n "$REL" ] && ENVV+=("TARGET_RELEASE=$REL")
[ -n "$JH" ]  && ENVV+=("JAVA_HOME=$JH" "ANDROID_JAVA_HOME=$JH" "ANDROID_JAVA8_HOME=$J8")

KATI_COMMON=(
  --ninja
  "--ninja_dir=$OUT"
  --no_ninja_prelude
  --use_ninja_phony_output
  --regen
  "--ignore_optional_include=$OUT/%.P"
  --detect_android_echo
  --color_warnings
  --gen_all_targets
  --use_find_emulator
  --werror_find_emulator
  --no_builtin_rules
  --werror_suffix_rules
  --werror_real_to_phony
  --top_level_phony
  --werror_phony_looks_real
  --werror_writable
  --kati_stats
)

BUILD_ARGS=(
  "--writable" "$OUT/"
  --werror_implicit_rules
  -f build/make/core/main.mk
  --werror_overriding_commands
  "SOONG_MAKEVARS_MK=$OUT/soong/make_vars-$PRODUCT.mk"
  "SOONG_ANDROID_MK=$OUT/soong/Android-$PRODUCT.mk"
  "TARGET_DEVICE_DIR=$DEVICE_DIR"
  "KATI_PACKAGE_MK_DIR=$OUT/target/product/$DEVICE/obj/CONFIG/kati_packaging"
)

PACKAGE_ARGS=(
  "--writable" "$OUT/dist/"
  --werror_implicit_rules
  --werror_overriding_commands
  -f build/make/packaging/main.mk
  "KATI_PACKAGE_MK_DIR=$OUT/target/product/$DEVICE/obj/CONFIG/kati_packaging"
)

if [ "$MODE" = "check" ]; then SUFFIX="-$PRODUCT-katicheck"; else SUFFIX="-$PRODUCT"; fi

CMD_BUILD=(env -i "${ENVV[@]}" "$CKATI" "${KATI_COMMON[@]}" "--ninja_suffix=$SUFFIX" "${BUILD_ARGS[@]}")
CMD_PKG=(env -i "${ENVV[@]}" "$CKATI" "${KATI_COMMON[@]}" "--ninja_suffix=$SUFFIX-package" "${PACKAGE_ARGS[@]}")

if [ "$MODE" = "dry" ]; then
    say "çalıştırılacak komutlar (kuru çalıştırma)"
    printf '%s\n' "${ENVV[*]}" | tr ' ' '\n' | grep -E '^(TARGET|OUT_DIR|BUILD_|JAVA|DIST)' | sed 's/^/   env /'
    echo
    printf '%s\n' "${CMD_BUILD[*]}" | fold -w 150 -s | sed 's/^/   /'
    echo
    printf '%s\n' "${CMD_PKG[*]}" | fold -w 150 -s | sed 's/^/   /'
    echo
    printf '   %s\n' "$NINJA -j$JOBS -f $OUT/combined$SUFFIX.ninja -w missingoutfile=err bacon"
    exit 0
fi

# ── 1) kati: Make grafiği ──────────────────────────────────────────────────
if [ "$NO_KATI" = "1" ]; then
    say "kati ATLANDI (--no-kati): mevcut ninja kullanılacak"
    if [ "$MODE" = "check" ]; then
        [ -f "$OUT/build$SUFFIX.ninja" ] || die "$OUT/build$SUFFIX.ninja yok — --no-kati kullanılamaz"
        ok "mevcut grafik: $(du -h "$OUT/build$SUFFIX.ninja" | cut -f1)"
        exit 0
    fi
    [ -f "$OUT/build$SUFFIX.ninja" ] || die "$OUT/build$SUFFIX.ninja yok → kati'yi atlayamazsın"
    ok "mevcut grafik: $(du -h "$OUT/build$SUFFIX.ninja" | cut -f1)"
    KATI_DONE=1
else
say "kati: Make grafiği üretiliyor (soong YOK, temiz env)"
[ "$MODE" = "check" ] && printf '%s  scratch suffix %s → gerçek build ninja bozulmaz%s\n' "$D" "$SUFFIX" "$R"
mkdir -p "$HOME/a15-logs"
# kati'yi çalıştır; "COMMON_LUNCH_CHOICES" hatasında kırık AndroidProducts.mk'yi
# devre dışı bırakıp tekrar dene (yarım repo sync'in klasik sonucu; bizi ilgilendirmeyen
# cihazların ürün listesi bozuk oluyor).
kati_run() {
    "${CMD_BUILD[@]}" 2>&1 | tee "$HOME/a15-logs/kati-resume.log" | tail -25
    local r=${PIPESTATUS[0]}
    return "$r"
}
t0=$SECONDS
krc=1
AGGR=0
for attempt in 1 2 3 4 5 6 7 8; do
    kati_run
    krc=$?
    [ "$krc" -eq 0 ] && break
    if grep -q "AndroidProducts\.mk" "$HOME/a15-logs/kati-resume.log" 2>/dev/null; then
        if [ "${AGGR:-0}" = "0" ] && [ -f "${GUARD:-/nonexistent}" ]; then
            warn "ürün listesi sorunları sürüyor → agresif mod: a15 dışı TÜM AndroidProducts.mk kapatılır"
            python3 "$GUARD" --src "$SRC" --aggressive 2>&1 | sed 's/^/   /'
            AGGR=1
            continue
        fi
    fi
    # çift tanımlı çıktı: soong install ↔ PRODUCT_COPY_FILES ("overriding commands")
    targets="$(grep -oE "overriding commands for target .[^']+." "$HOME/a15-logs/kati-resume.log" 2>/dev/null \
               | sed "s/.*\`//;s/'$//" | sort -u | head -20)"
    if [ -n "$targets" ]; then
        nt=$(printf '%s\n' "$targets" | wc -l)
        warn "kati çakışması: $nt hedef (soong ↔ PRODUCT_COPY_FILES) → çakışan satırlar düşürülüyor (deneme $attempt)"
        printf '%s\n' "$targets" | while IFS= read -r tg; do
            [ -n "$tg" ] || continue
            python3 "$KIT_REPO/scripts/27-drop-target.py" --src "$SRC" --product "$PRODUCT" --target "$tg" 2>&1 | sed 's/^/   /'
        done
        continue
    fi

    # eksik HOST ARACI: "out/host/linux-x86/bin/<araç>: not found"
    # (proje ağaçta yoksa soong aracı hiç üretmez; elle derleyip koyarız,
    #  soong yeniden analizi gerekmez → 55 dk kazanç)
    notfound="$(grep -oE 'out/host/linux-x86/bin/[A-Za-z0-9._-]+: not found' "$NLOG" 2>/dev/null | head -1 | sed 's/: not found//')"
    if [ -n "$notfound" ]; then
        tool="$(basename "$notfound")"
        warn "eksik host aracı: $notfound (deneme $attempt)"
        case "$tool" in
            lfi-bind)
                if [ "${NO_LFI_FIX:-0}" != "1" ] && [ -f "$KIT_REPO/scripts/30-build-lfi-bind.sh" ]; then
                    bash "$KIT_REPO/scripts/30-build-lfi-bind.sh" --src "$SRC" 2>&1 | sed 's/^/   /' \
                        && { ok "araç kuruldu → ninja tekrar denenecek"; continue; }
                fi
                ;;
        esac
        warn "otomatik kurulum yok → elle: bash $KIT_REPO/scripts/30-build-lfi-bind.sh"
        break
    fi

    # avbtool: "Adding hash_footer failed: Image size of X exceeds maximum ..."
    # → footer sığmıyor (stok Samsung imajı). AVB'yi kapat, kati'yi yenile, devam.
    if grep -q 'Adding hash_footer failed\|exceeds maximum image size' "$NLOG" 2>/dev/null; then
        warn "avbtool footer sığmıyor → BOARD_AVB_ENABLE := false (imajlar ham kopyalanacak)"
        if python3 "$KIT_REPO/scripts/31-partition-size.py" --src "$SRC" --avb-off 2>&1 | sed 's/^/   /'; then
            say "kati yeniden üretiliyor (BoardConfig değişti)"
            if "${CMD_BUILD[@]}" >"$HOME/a15-logs/kati-avb.log" 2>&1; then
                ok "kati temiz → ninja tekrar deneniyor"
                continue
            fi
            warn "kati başarısız → ayrıntı: ~/a15-logs/kati-avb.log"
            break
        fi
    fi

    # avbtool: "Partition size of N is not a multiple of the image block size B"
    # → BoardConfig'teki *_PARTITION_SIZE'ı yukarı yuvarla, kati'yi yenile, devam et.
    if grep -q 'is not a multiple of the image block size' "$NLOG" 2>/dev/null; then
        bs="$(grep -oE 'image block size [0-9]+' "$NLOG" | tail -1 | grep -oE '[0-9]+')"
        sz="$(grep -oE 'Partition size of [0-9]+' "$NLOG" | tail -1 | grep -oE '[0-9]+')"
        if [ -n "${sz:-}" ] && [ -f "$KIT_REPO/scripts/31-partition-size.py" ]; then
            warn "avbtool: bölüm boyutu $sz → ${bs:-4096} katına yuvarlanıyor (deneme $attempt)"
            python3 "$KIT_REPO/scripts/31-partition-size.py" --src "$SRC" \
                --size "$sz" --block "${bs:-4096}" 2>&1 | sed 's/^/   /'
            say "kati yeniden üretiliyor (BoardConfig değişti)"
            if "${CMD_BUILD[@]}" >"$HOME/a15-logs/kati-partsize.log" 2>&1; then
                ok "kati temiz → ninja tekrar deneniyor"
                continue
            fi
            warn "kati başarısız → ayrıntı: ~/a15-logs/kati-partsize.log"
            break
        fi
    fi

    failed_edge="$(grep -m1 '^FAILED: ' "$NLOG" 2>/dev/null | sed 's/^FAILED: //')"
    if [ -n "$failed_edge" ]; then
        warn "düşen kenar: $failed_edge"
        grep -A2 -m1 '^FAILED: ' "$NLOG" 2>/dev/null | sed -n '2,3p' | cut -c1-200 | sed 's/^/   komut: /'
        grep -m2 'GitPopenCommandError\|a15-repo-shim' "$NLOG" 2>/dev/null | cut -c1-160 | sed 's/^/   repo:  /'
    fi
    break
done
if [ "$krc" -ne 0 ]; then
    printf '\n%s── ilk hatalar ──%s\n' "$D" "$R"
    grep -nE "error:|unknown variable|No such file|werror" "$HOME/a15-logs/kati-resume.log" 2>/dev/null | head -8 | sed 's/^/   /'
    if grep -q "No release config found" "$HOME/a15-logs/kati-resume.log" 2>/dev/null; then
        printf '\n%sİpucu:%s geçerli release adları yukarıdaki satırda listelendi.\n' "$Y" "$R"
        printf '   bash %s --check --release <ad>\n' "$0"
    fi
    die "kati başarısız (ayrıntı: ~/a15-logs/kati-resume.log)"
fi
ok "kati temiz: Make grafiği çakışmasız ($((SECONDS-t0)) sn)"
fi

if [ "$MODE" = "check" ]; then
    say "sonuç"
    ok "Make katmanı SAĞLAM — çakışma yok"
    printf "   %ssoong'u da atlayıp derlemeye geçmek için: --resume%s\n" "$D" "$R"
    exit 0
fi

# ── 2) kati: paketleme ─────────────────────────────────────────────────────
if [ "${KATI_DONE:-0}" = "1" ]; then
    say "kati: paketleme grafiği ATLANDI (--no-kati)"
elif ! "${CMD_PKG[@]}" >"$HOME/a15-logs/kati-package.log" 2>&1; then
    say "kati: paketleme grafiği"
    warn "paketleme grafiği başarısız → ~/a15-logs/kati-package.log (build devam edebilir)"
fi

# ── 3) combined ninja (soong_ui şablonu) ───────────────────────────────────
say "combined ninja yazılıyor"
COMBINED="$OUT/combined$SUFFIX.ninja"
STUBS="$OUT/phony-stubs$SUFFIX.ninja"
[ -f "$COMBINED" ] && cp -a "$COMBINED" "$COMBINED.bak"
{
    echo "builddir = $OUT"
    echo "pool highmem_pool"
    echo " depth = 2"
    echo "subninja $OUT/build$SUFFIX.ninja"
    [ -f "$OUT/build$SUFFIX-package.ninja" ] && echo "subninja $OUT/build$SUFFIX-package.ninja"
    echo "subninja $SOONG_NINJA"
    [ -f "$STUBS" ] && echo "include $STUBS"
} > "$COMBINED"
ok "yazıldı: $COMBINED"
sed 's/^/   /' "$COMBINED"

# ── 4) ninja ───────────────────────────────────────────────────────────────
# RAM güvenlik kontrolü: clang derlemesi tepe anında iş başına ~1.5-2 GB,
# java/dex/apex işleri 2-3 GB isteyebilir. Aşarsan çekirdek swap'a (disk) taşar
# ve derleme 3-10 kat YAVAŞLAR; ağır durumda OOM kill olur.
RAM_GB=$(( $(awk '/MemTotal/{printf "%d", $2/1048576}' /proc/meminfo) ))
CPUS=$(nproc)
[ "$JOBS" -gt "$CPUS" ] && { warn "-j$JOBS > $CPUS çekirdek → -j$CPUS yapıldı"; JOBS="$CPUS"; }
SAFE_JOBS=$(( RAM_GB / 4 )); [ "$SAFE_JOBS" -lt 2 ] && SAFE_JOBS=2
if [ "$JOBS" -gt "$SAFE_JOBS" ]; then
    warn "-j$JOBS: RAM ${RAM_GB} GB → güvenli sınır -j$SAFE_JOBS. Swap'a taşma riski var."
    warn "   izle: free -g · dmesg | grep -c 'Out of memory'   (artarsa -j$SAFE_JOBS ile tekrar başlat)"
fi

say "ninja: derleme (soong analizi YOK, -j$JOBS)"
# soong_ui, ninja ortamını kati'nin yazdığı env dosyasından kurar (ninja.go)
if [ -f "$OUT/env$SUFFIX.sh" ]; then
    set +u
    # shellcheck disable=SC1090
    . "$OUT/env$SUFFIX.sh" >/dev/null 2>&1 || true
    set -u
    ok "ortam: $OUT/env$SUFFIX.sh yüklendi"
fi
LOG="$HOME/a15-logs/build.log"
t0=$SECONDS
rc=0
NLOG="$(mktemp)"
# kokpit (18-health) için başlangıç işareti ve CANLI log:
# çıktı hem tur dosyasına (NLOG) hem birikimli build.log'a anında yazılır,
# böylece sağlık paneli "log X s önce" yerine gerçek ilerlemeyi görür.
date +%s > "$HOME/a15-logs/build.start" 2>/dev/null || true
for attempt in 1 2 3 4 5 6 7 8; do
    : > "$NLOG"
    env -i "${ENVV[@]}" "$NINJA" -j"$JOBS" -f "$COMBINED" -w missingoutfile=err bacon 2>&1 \
        | tee "$NLOG" | tee -a "$LOG"
    rc=${PIPESTATUS[0]}
    [ "$rc" -eq 0 ] && break
    # soong'un üretmesi gereken phony araç hedefi mi? (order-only, boş phony ile geçilir)
    # YALNIZ bu turun çıktısına bakılır (log birikimli; eski hatalar tekrar gösterilmesin)
    missing="$(grep -oE "ninja: error: '[^']+', needed by" "$NLOG" 2>/dev/null | tail -1 | sed "s/ninja: error: '//;s/', needed by//")"
    if [ -n "$missing" ] && printf '%s' "$missing" | grep -qE '^hostTool-.*-deps$'; then
        warn "eksik phony hedef: $missing → boş phony olarak tanımlanıp devam ediliyor (deneme $attempt)"
        echo "build $missing: phony" >> "$STUBS"
        grep -q "^include $STUBS" "$COMBINED" || echo "include $STUBS" >> "$COMBINED"
        continue
    fi
    break
done
if [ "$rc" -ne 0 ]; then
    printf '\n'
    if [ -n "${missing:-}" ]; then
        printf '%s  eksik girdi: %s%s\n' "$D" "$missing" "$R"
        printf '%s  Bu hedef ağaçta tanımlı değil (modül kapalı). Kaynağını bul:%s\n' "$D" "$R"
        printf '    grep -rn "%s" ~/infinity-x --include=Android.bp | head\n' "$missing"
    fi
    die "ninja başarısız (rc=$rc). Yedek yol:
   cd ~ && bash ~/a15-kit2/scripts/08-wsl-build.sh --build"
fi
ok "derleme bitti: $(( (SECONDS-t0)/60 )) dk"
cat <<EOF

${B}sonraki adım${R}   paketleme (super.img + AP tar):

   cd ~ && bash ~/a15-kit2/scripts/08-wsl-build.sh --package

${D}Not: bundan sonra normal 'm' çağırırsan soong yine analiz yapar; zararsız,
sadece yavaş. Bu script'i kati/dedupe/device.mk düzeltmelerinden sonra kullan.${R}
EOF
