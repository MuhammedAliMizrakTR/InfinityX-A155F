#!/usr/bin/env bash
# 30-build-lfi-bind.sh — eksik `lfi-bind` host aracını kurar/derler.
#
# Belirti (ninja ortasında):
#   FAILED: .../libopus_lfi_bin/.../gen/lfi_bind_gendir/init.c
#   /bin/sh: 1: out/host/linux-x86/bin/lfi-bind: not found
#
# Sebep: `external/lfi/lfi-bind` projesi ağaçta yok (kısmi repo sync). Bu proje
# LFI (Lightweight Fault Isolation) bağlama üreteci; Go ile yazılmış, go.mod'da
# HARİCİ BAĞIMLILIK YOK → ağ olmadan, ağaçtaki Go ile derlenebilir.
#
# Yaklaşım: soong yeniden analizi (55 dk) GEREKMEZ. Araç elle derlenip
# out/host/linux-x86/bin/lfi-bind konur; grafiktaki adım onu bulur ve devam eder.
#
# Kullanım: bash scripts/30-build-lfi-bind.sh [--src ~/infinity-x] [--force] [--dry-run]

set -uo pipefail

SRC="${SRC:-$HOME/infinity-x}"
FORCE=0
DRY=0
REPO_URL="https://github.com/KleeUI/android_external_lfi_lfi-bind"
REPO_BRANCH="Klee-1.0"
PROJ="$SRC/external/lfi/lfi-bind"
BIN="$SRC/out/host/linux-x86/bin/lfi-bind"

while [ $# -gt 0 ]; do
    case "$1" in
        --src) SRC="$2"; PROJ="$SRC/external/lfi/lfi-bind"; BIN="$SRC/out/host/linux-x86/bin/lfi-bind"; shift 2 ;;
        --force) FORCE=1; shift ;;
        --dry-run) DRY=1; shift ;;
        -h|--help) sed -n '1,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "bilinmeyen argüman: $1" >&2; exit 2 ;;
    esac
done

say()  { printf '\033[1m▸ %s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
bad()  { printf '  \033[31m✗\033[0m %s\n' "$*"; }

# ── 0) zaten var mı? ──────────────────────────────────────────────────────
if [ -x "$BIN" ] && [ "$FORCE" != "1" ]; then
    if [ -d "$PROJ" ] && [ -n "$(find "$PROJ" -newer "$BIN" -name '*.go' -print -quit 2>/dev/null)" ]; then
        warn "araç var ama kaynak daha yeni → yeniden derlenecek"
    else
        ok "lfi-bind zaten kurulu: $BIN"
        "$BIN" -help >/dev/null 2>&1 || "$BIN" 2>/dev/null | head -1
        exit 0
    fi
fi

# ── 1) proje kaynağı ──────────────────────────────────────────────────────
if [ ! -f "$PROJ/main.go" ]; then
    say "kaynak yok → klonlanıyor: $PROJ"
    if [ "$DRY" = "1" ]; then
        printf '     (dry-run) git clone --depth 1 -b %s %s %s\n' "$REPO_BRANCH" "$REPO_URL" "$PROJ"
    else
        mkdir -p "$(dirname "$PROJ")" || exit 1
        if ! git clone --depth 1 -b "$REPO_BRANCH" "$REPO_URL" "$PROJ" 2>&1 | sed 's/^/     /'; then
            warn "Klee-1.0 dalı alınamadı → master deneniyor"
            rm -rf "$PROJ"
            git clone --depth 1 "$REPO_URL" "$PROJ" 2>&1 | sed 's/^/     /' || {
                bad "klonlanamadı (ağ/GitHub?)"; exit 1; }
        fi
        ok "kaynak hazır: $PROJ"
    fi
else
    ok "kaynak yerinde: $PROJ"
fi

# ── 2) Go araç zinciri (ağaçtaki prebuilt) ────────────────────────────────
GO=""
for c in "$SRC/prebuilts/go/linux-x86/bin/go" \
         "$SRC/prebuilts/go/linux-x86/go/bin/go" \
         "$SRC/prebuilts/go/linux-x86/bin/go1.22" \
         "$(command -v go 2>/dev/null)"; do
    [ -n "$c" ] && [ -x "$c" ] && { GO="$c"; break; }
done
if [ -z "$GO" ]; then
    bad "Go bulunamadı (prebuilts/go/linux-x86/bin/go yok, PATH'te de yok)"
    printf '     elle: sudo apt install golang-go  ya da  repoda prebuilts/go olmalı\n'
    exit 1
fi
ok "go: $GO ($("$GO" version 2>/dev/null | cut -d' ' -f3))"

# ── 3) derle (kopya üzerinde; go.mod sürüm satırı yumuşatılır) ────────────
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp -a "$PROJ"/. "$WORK"/ 2>/dev/null || { bad "kaynak kopyalanamadı"; exit 1; }
sed -i 's/^go .*/go 1.21/' "$WORK/go.mod" 2>/dev/null || true

if [ "$DRY" = "1" ]; then
    say "dry-run: $WORK'te derlenip $BIN'e kurulacaktı"
    exit 0
fi

# sabit GOCACHE: her derlemede yeniden inşa olmasın
export GOCACHE="${GOCACHE:-$HOME/.cache/a15-go-build}"
export GOPATH="${GOPATH:-$HOME/.cache/a15-gopath}"
export GOPROXY=off GOTOOLCHAIN=local CGO_ENABLED=0 GOFLAGS=-mod=mod
mkdir -p "$GOCACHE" "$GOPATH" "$(dirname "$BIN")" || exit 1

say "derleniyor (ağ gerekmez, bağımlılık yok)"
if ! ( cd "$WORK" && "$GO" build -trimpath -buildvcs=false -o "$BIN.tmp" . ) 2>&1 | sed 's/^/     /'; then
    bad "derleme başarısız"
    exit 1
fi
mv -f "$BIN.tmp" "$BIN" && chmod +x "$BIN" || { bad "kurulamadı: $BIN"; exit 1; }
ok "kuruldu: $BIN ($(du -h "$BIN" | cut -f1))"

# ── 4) çalışıyor mu? ──────────────────────────────────────────────────────
if out="$("$BIN" -help 2>&1)"; then
    ok "araç çalışıyor: $(printf '%s' "$out" | head -1 | cut -c1-70)"
else
    rc=$?
    if printf '%s' "$out" | grep -qi "usage\|flag"; then
        ok "araç çalışıyor (kullanım çıktısı verdi, rc=$rc)"
    else
        warn "araç beklenmedik çıktı verdi (rc=$rc): $(printf '%s' "$out" | head -1 | cut -c1-80)"
    fi
fi
say "devam: bash $(dirname "$0")/20-resume.sh --resume"
