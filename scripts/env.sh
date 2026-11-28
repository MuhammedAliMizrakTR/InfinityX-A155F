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
export WORK="${WORK:-$ROOT/.work}"
export SRC="${SRC:-$HOME/infinity-x}"
export OUT="${OUT:-$ROOT/.out}"

export DEVICE=a15
export VENDOR=samsung
export PRODUCT=infinity_a15

# Stok yazılım (Drive: PixelOSA155F / infinityX-A155F)
export STOCK_ZIP="${STOCK_ZIP:-$WORK/stock/SAMFW.COM_SM-A155F_XSG_A155FXXS7CYG4_fac.zip}"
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
