# SPDX-License-Identifier: Apache-2.0
# Ortak ortam değişkenleri — tüm script'ler bunu source eder.
#
#   source scripts/env.sh
#
# Dizinler:
#   $ROOT      bu repo (A155F bring-up kiti)
#   $WORK      çalışma alanı: stok ROM, çıkarılmış imajlar, çıktılar
#   $SRC       Infinity-X 17 kaynak ağacı (repo sync hedefi)

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export ROOT

# WORK/OUT script'in konumuna GÖRE türetilmez: kit ~/a15-kit2'de, kaynak
# ~/infinity-x'te durur; script hangi dizinden çağrılırsa çağrılsın aynı yeri
# göstermeli (08-wsl-build.sh / 10-durum.sh ile aynı varsayılan).
export WORK="${WORK:-$HOME/a15-work}"
export OUT="${OUT:-$HOME/a15-out}"
export SRC="${SRC:-$HOME/infinity-x}"

export DEVICE=a15
export VENDOR=samsung
export PRODUCT=infinity_a15

# Stok yazılım (Drive: PixelOSA155F / infinityX-A155F)
# STOCK_ZIP verilmemişse bilinen yerlerde A155F zip'i aranır (dosya adı
# " adlı dosyanın kopyası" gibi sonekler taşıyabildiği için glob kullanılır).
find_stock_zip() {
    local d hit
    for d in "$WORK/stock" "$WORK" "$HOME/a15-in" "$HOME/a15-work" \
             /mnt/c/a15 /mnt/c/Users/*/Downloads; do
        [ -d "$d" ] || continue
        hit="$(find "$d" -maxdepth 1 -type f -iname '*A155F*.zip' -print -quit 2>/dev/null || true)"
        if [ -n "$hit" ]; then printf '%s' "$hit"; return 0; fi
    done
    return 1
}
if [ -z "${STOCK_ZIP:-}" ]; then
    STOCK_ZIP="$(find_stock_zip || true)"
    [ -n "$STOCK_ZIP" ] || STOCK_ZIP="$WORK/stock/SAMFW.COM_SM-A155F_XSG_A155FXXS7CYG4_fac.zip"
fi
export STOCK_ZIP
export STOCK_BUILD="${STOCK_BUILD:-A155FXXS7CYG4}"

# Infinity-X 17 GSI (kaynak derlemesi yapmadan hızlı yol)
export GSI_URL="${GSI_URL:-https://github.com/Doze-off/ProjectInfinity-X_gsi/releases/download/2026-11-20/Infinity-X-4.2-GSI_treble_arm64-ab-GAPPS-Official-20261120.img.xz}"
export GSI_SHA256="${GSI_SHA256:-85eb62ed88dbe703587ce946d8b2d46bb67e214599694586b4b63e34bf88c6ef}"

# Cihazın gerçek super yerleşimi (lpdump, A155FXXS7CYG4)
export SUPER_SIZE=11744051200
export SUPER_GROUP_MAX=11739856896

mkdir -p "$WORK" "$OUT"

c_red()   { printf '\033[31m%s\033[0m\n' "$*"; }
c_grn()   { printf '\033[32m%s\033[0m\n' "$*"; }
c_ylw()   { printf '\033[33m%s\033[0m\n' "$*"; }
c_blu()   { printf '\033[36m%s\033[0m\n' "$*"; }

die() { c_red "HATA: $*"; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "'$1' bulunamadı. Kur: $2"; }
