#!/usr/bin/env bash
# 20-resume.sh — soong analizini ATLAYARAK devam et (kati + ninja)
#
# Neden: `m bacon` her çağrıda soong_build'i baştan çalıştırır (~50-60 dk).
# Ama Make katmanındaki bir düzeltme (PRODUCT_COPY_FILES satırı, device.mk ...)
# soong'un ürettiği ninja'yı DEĞİŞTİRMEZ. Bu script soong_ui'nin yaptığı işi
# elle yapar:
#   1) ckati  → out/build-infinity_a15.ninja        (Make grafiği, ~2-4 dk)
#   2) ckati  → out/build-infinity_a15-package.ninja (paketleme, ~10 sn)
#   3) combined-*.ninja (soong_ui şablonu birebir)
#   4) ninja  → bacon                                (derleme, mevcut soong ninja'sı ile)
#
# Kullanım:
#   bash scripts/20-resume.sh --check      # SADECE Make grafiğini doğrula (scratch suffix, ~3 dk)
#   bash scripts/20-resume.sh --resume     # kati + ninja ile derlemeye devam et (soong YOK)
#   bash scripts/20-resume.sh --dry-run    # komutları yaz, çalıştırma
#
# Argüman seti LineageOS 22.2 kaynağından alındı:
#   build/soong/ui/build/kati.go   (runKatiBuild / runKatiPackage)
#   build/soong/ui/build/build.go  (combinedBuildNinjaTemplate)
#   build/soong/ui/build/ninja.go  (-j, -w missingoutfile=err, env-*.sh)
set -uo pipefail

SRC="${SRC:-$HOME/infinity-x}"
PRODUCT="${PRODUCT:-infinity_a15}"
DEVICE="${DEVICE:-a15}"
DEVICE_DIR="${DEVICE_DIR:-device/samsung/$DEVICE}"
JOBS="${JOBS:-4}"
HOST_TAG="linux-x86"
OUT="out"
MODE="check"

for a in "$@"; do
    case "$a" in
        --check)  MODE="check" ;;
        --resume) MODE="resume" ;;
        --dry-run) MODE="dry" ;;
        -h|--help) sed -n '2,26p' "$0"; exit 0 ;;
        *) echo "bilinmeyen: $a" >&2; exit 2 ;;
    esac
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
say "ön koşullar"
if [ "$MODE" != "dry" ]; then
[ -x "$CKATI" ] || die "$CKATI yok (prebuilts/build-tools eksik)"
[ -f "$OUT/soong/make_vars-$PRODUCT.mk" ] || die "$OUT/soong/make_vars-$PRODUCT.mk yok → önce bir kez 'm' çalışmış olmalı"
[ -f "$OUT/soong/Android-$PRODUCT.mk" ]   || die "$OUT/soong/Android-$PRODUCT.mk yok → soong çıktısı eksik"
if [ "$MODE" = "resume" ]; then
    [ -f "$SOONG_NINJA" ] || die "$SOONG_NINJA yok → soong hiç bitmemiş; normal 'm bacon' gerekir"
fi
ok "ckati: $("$CKATI" --version 2>/dev/null | head -1 || echo var)"
[ -f "$SOONG_NINJA" ] && ok "soong ninja mevcut: $(du -h "$SOONG_NINJA" | cut -f1)"
[ -f "$OUT/soong/installs-$PRODUCT.mk" ] && ok "installs-$PRODUCT.mk mevcut (dedupe çalışabilir)"
else
  printf '%s  (kuru çalıştırma: ön koşullar atlandı)%s\n' "$D" "$R"
fi

# ── ortam ──────────────────────────────────────────────────────────────────
# soong_ui, kati'yi lunch ortamıyla çağırır. envsetup yüklemek 'm'yi de
# getirebilir; biz yalnız gerekli değişkenleri kuruyoruz (hızlı ve yan etkisiz).
export TARGET_PRODUCT="$PRODUCT"
export TARGET_BUILD_VARIANT="userdebug"
export OUT_DIR="$OUT"
export ANDROID_BUILD_TOP="$PWD"
export TMPDIR="${TMPDIR:-/tmp}"
export LANG=C.UTF-8 LC_ALL=C.UTF-8
export PATH="$PWD/prebuilts/build-tools/path/$HOST_TAG:$PWD/prebuilts/build-tools/$HOST_TAG/bin:$PATH"
: "${TARGET_RELEASE:=}" ; export TARGET_RELEASE

# ── soong_ui'nin kati'ye VERDİĞİ env değişkenleri (config.go / kati.go) ────
# Bunlar olmadan kati "unknown variable: BUILD_DATETIME_FILE" gibi hatalarla düşer.
export BUILD_DATETIME_FILE="$PWD/$OUT/build_date.txt"
if [ ! -f "$BUILD_DATETIME_FILE" ]; then
    mkdir -p "$(dirname "$BUILD_DATETIME_FILE")"
    date +%s > "$BUILD_DATETIME_FILE"
fi
export HAS_BUILD_NUMBER="false"      # kati.go: BUILD_NUMBER yerine dosyadan okur
unset BUILD_NUMBER
export BUILD_USERNAME="${USER:-unknown}"
export DIST_DIR="$PWD/$OUT/dist"
export SHELL=/bin/bash
export PYTHONDONTWRITEBYTECODE=1
export UNZIP_DISABLE_ZIPBOMB_DETECTION=TRUE
export LC_MESSAGES=C
for _jdk in prebuilts/jdk/jdk21 prebuilts/jdk/jdk17 prebuilts/jdk/jdk11; do
    if [ -d "$_jdk/$HOST_TAG" ]; then
        export JAVA_HOME="$PWD/$_jdk/$HOST_TAG"
        export ANDROID_JAVA_HOME="$JAVA_HOME"
        export ANDROID_JAVA8_HOME="$JAVA_HOME"
        break
    fi
done
[ -n "${JAVA_HOME:-}" ] && printf '   %sjava: %s%s\n' "$D" "${JAVA_HOME#$PWD/}" "$R"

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

if [ "$MODE" = "check" ]; then
    SUFFIX="-$PRODUCT-katicheck"
else
    SUFFIX="-$PRODUCT"
fi

CMD_BUILD=("$CKATI" "${KATI_COMMON[@]}" "--ninja_suffix=$SUFFIX" "${BUILD_ARGS[@]}")
CMD_PKG=("$CKATI"   "${KATI_COMMON[@]}" "--ninja_suffix=$SUFFIX-package" "${PACKAGE_ARGS[@]}")

if [ "$MODE" = "dry" ]; then
    say "çalıştırılacak komutlar (kuru çalıştırma)"
    printf '%s\n' "${CMD_BUILD[*]}" | fold -w 150 -s | sed 's/^/   /'
    echo
    printf '%s\n' "${CMD_PKG[*]}" | fold -w 150 -s | sed 's/^/   /'
    echo
    printf '   %s\n' "$NINJA -j$JOBS -f $OUT/combined$SUFFIX.ninja -w missingoutfile=err bacon"
    exit 0
fi

# ── 1) kati: Make grafiği ──────────────────────────────────────────────────
say "kati: Make grafiği üretiliyor (soong YOK)"
[ "$MODE" = "check" ] && printf '%s  scratch suffix %s → gerçek build ninja bozulmaz%s\n' "$D" "$SUFFIX" "$R"
mkdir -p "$HOME/a15-logs"

kati_build() {   # Make grafiği; çıkış kodu ckati'nin kendisinden
    "${CMD_BUILD[@]}" 2>&1 | tee "$HOME/a15-logs/kati-resume.log" | tail -25
    local rc=${PIPESTATUS[0]}
    return "$rc"
}

t0=$SECONDS
if ! kati_build; then
    # Eksik ortam değişkeni (TARGET_RELEASE vb.) en sık sebep → lunch ile tekrar
    if [ -f build/envsetup.sh ] && [ "${LUNCHED:-0}" != "1" ]; then
        warn "kati ilk denemede düştü → lunch ortamıyla tekrar deneniyor (~1-2 dk ek)"
        set +u
        # shellcheck disable=SC1091
        source build/envsetup.sh >/dev/null 2>&1
        lunch "$PRODUCT-userdebug" >/dev/null 2>&1 || warn "lunch başarısız"
        set -u
        LUNCHED=1
        export TARGET_PRODUCT="$PRODUCT" TARGET_BUILD_VARIANT=userdebug OUT_DIR="$OUT"
        kati_build || kfail=1
    else
        kfail=1
    fi
fi
if [ "${kfail:-0}" = "1" ]; then
    printf '\n'
    printf '%s── ilk hatalar ──%s\n' "$D" "$R"
    grep -nE "error:|unknown variable|No such file|werror" "$HOME/a15-logs/kati-resume.log" 2>/dev/null | head -8 | sed 's/^/   /'
    die "kati başarısız — ayrıntı: ~/a15-logs/kati-resume.log (hataları 'grep -n error' ile gör)
   Not: bu betik hataları SOONG ANALİZİ OLMADAN gösterir, yani her düzeltme
   denemesi ~3 dk sürer, ~55 dk değil."
fi
ok "kati temiz: Make grafiği çakışmasız ($((SECONDS-t0)) sn)"

[ "$MODE" = "check" ] && { say "sonuç"; ok "Make katmanı SAĞLAM — şimdi normal derlemeyi başlatabilirsin"; 
    printf '   %sama soong yine ~50 dk çalışır. Bunu da atlamak için: --resume%s\n' "$D" "$R"; exit 0; }

# ── 2) kati: paketleme ─────────────────────────────────────────────────────
say "kati: paketleme grafiği"
if ! "${CMD_PKG[@]}" >"$HOME/a15-logs/kati-package.log" 2>&1; then
    warn "paketleme grafiği başarısız → ~/a15-logs/kati-package.log (build devam edebilir)"
fi

# ── 3) combined ninja (soong_ui şablonu) ───────────────────────────────────
say "combined ninja yazılıyor"
COMBINED="$OUT/combined$SUFFIX.ninja"
[ -f "$COMBINED" ] && cp -a "$COMBINED" "$COMBINED.bak"
{
    echo "builddir = $OUT"
    echo "pool highmem_pool"
    echo " depth = 2"
    echo "subninja $OUT/build$SUFFIX.ninja"
    [ -f "$OUT/build$SUFFIX-package.ninja" ] && echo "subninja $OUT/build$SUFFIX-package.ninja"
    echo "subninja $SOONG_NINJA"
} > "$COMBINED"
ok "yazıldı: $COMBINED"
sed 's/^/   /' "$COMBINED"

# ── 4) ninja ───────────────────────────────────────────────────────────────
say "ninja: derleme (soong analizi YOK, -j$JOBS)"
if [ -f "$OUT/env$SUFFIX.sh" ]; then
    # soong_ui, ninja ortamını kati'nin yazdığı env dosyasından kurar
    # shellcheck disable=SC1090
    set +u; . "$OUT/env$SUFFIX.sh" >/dev/null 2>&1 || true; set -u
    ok "ortam: $OUT/env$SUFFIX.sh yüklendi"
fi
LOG="$HOME/a15-logs/build.log"
mkdir -p "$HOME/a15-logs"
t0=$SECONDS
"$NINJA" -j"$JOBS" -f "$COMBINED" -w missingoutfile=err bacon 2>&1 | tee -a "$LOG"
rc=${PIPESTATUS[0]}
if [ "$rc" -ne 0 ]; then
    printf '\n'
    die "ninja başarısız (rc=$rc). Bu yol deneysel: normal yola dönmek için
   cd ~ && bash ~/a15-kit2/scripts/08-wsl-build.sh --build"
fi
ok "derleme bitti: $(( (SECONDS-t0)/60 )) dk"
cat <<EOF

${B}sonraki adım${R}   paketleme (super.img + AP tar):

   cd ~ && bash ~/a15-kit2/scripts/08-wsl-build.sh --package

${D}Not: bundan sonra normal 'm' çağırırsan soong yine analiz yapar; zararsız,
sadece yavaş. Bu script'i kati/dedupe/device.mk düzeltmelerinden sonra kullan.${R}
EOF
