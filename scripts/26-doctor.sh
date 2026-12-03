#!/usr/bin/env bash
# 26-doctor.sh — derleme takıldığında TEK EKRAN teşhis.
#
# Amaç: "hangi sürüm çalışıyor, şim kurulu mu, düşen kenar ne, repo neden
# çöküyor" sorularını tek çıktıda yanıtlamak. Çıktıyı olduğu gibi paylaş.
#
# Kullanım: bash scripts/26-doctor.sh [--src ~/infinity-x]

set -uo pipefail
SRC="${SRC:-$HOME/infinity-x}"
KIT_REPO="$(cd "$(dirname "$0")/.." && pwd)"
LOGDIR="${LOGDIR:-$HOME/a15-logs}"

while [ $# -gt 0 ]; do
    case "$1" in
        --src) SRC="$2"; shift 2 ;;
        -h|--help) sed -n '1,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "bilinmeyen argüman: $1" >&2; exit 2 ;;
    esac
done

H() { printf '\033[1;36m── %s %s\n\033[0m' "$1" "$(printf '─%.0s' $(seq 1 $((60 - ${#1}))))"; }
row() { printf '  %-26s %s\n' "$1" "$2"; }

H "1. KİT"
row "kit yolu" "$KIT_REPO"
row "kit commit" "$(git -C "$KIT_REPO" rev-parse --short HEAD 2>/dev/null || echo '?')"
row "kit commit tarihi" "$(git -C "$KIT_REPO" log -1 --format=%cd --date=format:'%d.%m %H:%M' 2>/dev/null || echo '?')"
for f in 20-resume.sh 24-repo-fix.sh 25-repo-shim.sh a15_manifest_fallback.py 26-doctor.sh; do
    if [ -e "$KIT_REPO/scripts/$f" ]; then row "scripts/$f" "✓"; else row "scripts/$f" "✗ YOK (bayat kopya!)"; fi
done

H "2. AĞAÇ"
row "kaynak" "$SRC"
row ".repo var mı" "$([ -d "$SRC/.repo" ] && echo ✓ || echo '✗')"
row "manifest.xml" "$(readlink -f "$SRC/.repo/manifest.xml" 2>/dev/null | sed "s|$SRC/||" || echo '✗')"
row "local_manifests" "$(ls "$SRC"/.repo/local_manifests/*.xml 2>/dev/null | wc -l) dosya"
row "sorunlu dizin" "$([ -d "$SRC/external/lfi/lfi-bind" ] && echo '✓ VAR' || echo '✗ YOK')"
row "boardconfig bayrak" "$(grep -c 'BUILD_BROKEN_ELF_PREBUILT' "$SRC/device/samsung/a15/BoardConfig.mk" 2>/dev/null) satır"

H "3. ŞİM"
row ".a15-bin/repo" "$([ -x "$SRC/.a15-bin/repo" ] && echo ✓ || echo '✗ YOK')"
if command -v repo >/dev/null 2>&1 && grep -q A15_REPO_SHIM "$(command -v repo)" 2>/dev/null; then
    row "repo sarmalayıcı" "✓ KURULU ($(command -v repo) → .a15real)"
else
    row "repo sarmalayıcı" "✗ yok (mutlak yol çağrıları korunmuyor)"
fi
if [ -f "$SRC/.a15-bin/repo" ]; then
    row "gerçek repo" "$(grep -m1 '^REAL_REPO=' "$SRC/.a15-bin/repo" | cut -d'"' -f2)"
fi
row "çağrı kaydı" "$(cat "$SRC/.a15-bin/invocations.log" 2>/dev/null | wc -l) satır"
if [ -s "$SRC/.a15-bin/invocations.log" ]; then
    printf '     son 3:\n'; tail -3 "$SRC/.a15-bin/invocations.log" | sed 's/^/       /'
fi

row "repo yaması" "$(python3 "$KIT_REPO/scripts/28-repo-patch.py" --src "$SRC" --check 2>/dev/null | sed 's/^ *//' || echo '?')"
row "arşivler" "$(ls -1 "$HOME/a15-out"/soong-state-*.tar.gz 2>/dev/null | wc -l) adet"

H "4. repo manifest testi"
if command -v repo >/dev/null 2>&1; then
    row "repo yolu" "$(command -v repo)"
    if out="$(cd "$SRC" && repo manifest -o /tmp/a15-doc.xml 2>&1)"; then
        row "sonuç" "✓ ÇALIŞIYOR"
    else
        row "sonuç" "✗ ÇÖKÜYOR"
        printf '     son satır: %s\n' "$(printf '%s' "$out" | tail -1 | cut -c1-160)"
        miss="$(printf '%s' "$out" | grep -oE "No such file or directory: '[^']+'" | sed "s/.*'\(.*\)'/\1/" | head -1)"
        [ -n "$miss" ] && row "eksik dizin" "${miss#$SRC/}"
    fi
else
    row "repo yolu" "✗ PATH'te yok"
fi

H "5. SON KOŞU"
if [ -f "$LOGDIR/last-failure.txt" ]; then
    row "last-failure" "$(wc -l < "$LOGDIR/last-failure.txt") satır"
    printf '     FAILED kenarı:\n'
    grep -A2 -m2 '^FAILED: ' "$LOGDIR/last-failure.txt" 2>/dev/null | cut -c1-170 | sed 's/^/       /' || echo '       (yok)'
    printf '     repo izleri:\n'
    grep -m3 -n 'repo manifest\|a15-repo-shim\|GitPopenCommandError' "$LOGDIR/last-failure.txt" 2>/dev/null | cut -c1-150 | sed 's/^/       /' || echo '       (yok)'
else
    row "last-failure" "✗ yok"
fi
if [ -f "$LOGDIR/build.log" ]; then
    row "build.log" "$(du -h "$LOGDIR/build.log" | cut -f1) · son değişiklik $(date -r "$LOGDIR/build.log" '+%d.%m %H:%M')"
fi

H "6. ÖZET"
issues=0
[ -x "$SRC/.a15-bin/repo" ] || { echo "  ✗ şim kurulu değil → bash $KIT_REPO/scripts/25-repo-shim.sh --src $SRC"; issues=$((issues+1)); }
[ -d "$SRC/external/lfi/lfi-bind" ] || { echo "  ✗ external/lfi/lfi-bind yok → bash $KIT_REPO/scripts/24-repo-fix.sh --src $SRC"; issues=$((issues+1)); }
[ "$issues" -eq 0 ] && echo "  ✓ yapılandırma tamam — sorun başka yerde; bu çıktıyı paylaş"
exit 0
