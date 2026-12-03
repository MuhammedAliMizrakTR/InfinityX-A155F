#!/usr/bin/env bash
# 25-repo-shim.sh — derleme ortamı için `repo` şimi kurar (kalıcı çözüm).
#
# Problem: ninja ortasında bir adım `repo manifest` çağırıyor. Manifestte
# tanımlı bir projenin dizini diskte yoksa repo Python istisnası atıyor ve
# derleme düşüyor (repo manifest HER projenin HEAD'ini çözer).
#
# 24-repo-fix eksik dizinleri onarır; bu şim ise adımın **hiç düşmemesini**
# garanti eder:
#   1. gerçek repo'yu çağırır (args aynen),
#   2. başarılıysa biter,
#   3. `manifest` alt komutu başarısızsa a15_manifest_fallback.py ile eksik
#      projeleri atlayan geçerli bir manifest yazar ve **0** döner.
#
# Kurulan dosya: $SRC/.a15-bin/repo   (20-resume PATH'in başına ekler)
#
# Kullanım: bash scripts/25-repo-shim.sh [--src ~/infinity-x] [--remove] [--dry-run]

set -uo pipefail

SRC="${SRC:-$HOME/infinity-x}"
DRY=0
REMOVE=0
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"

while [ $# -gt 0 ]; do
    case "$1" in
        --src) SRC="$2"; shift 2 ;;
        --dry-run) DRY=1; shift ;;
        --remove) REMOVE=1; shift ;;
        -h|--help) sed -n '1,22p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "bilinmeyen argüman: $1" >&2; exit 2 ;;
    esac
done

say()  { printf '\033[1m▸ %s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }

BIN="$SRC/.a15-bin"
TARGET="$BIN/repo"

if [ "$REMOVE" = "1" ]; then
    if [ -e "$TARGET" ]; then
        rm -f "$TARGET"
        ok "şim kaldırıldı: $TARGET"
    else
        warn "şim zaten yok"
    fi
    rmdir "$BIN" 2>/dev/null || true
    exit 0
fi

[ -d "$SRC/.repo" ] || { warn "repo ağacı yok: $SRC/.repo"; exit 2; }

FALLBACK="$SELF_DIR/a15_manifest_fallback.py"
[ -f "$FALLBACK" ] || { warn "fallback yok: $FALLBACK"; exit 2; }

# gerçek repo'yu bul (şim dizinini atlayarak)
REAL=""
IFS=':' read -r -a _dirs <<< "${PATH:-/usr/local/bin:/usr/bin:/bin}"
for d in "${_dirs[@]}"; do
    [ -n "$d" ] || continue
    case "$d" in "$BIN"|"$BIN"/*)  continue ;; esac
    if [ -x "$d/repo" ]; then REAL="$d/repo"; break; fi
done
if [ -z "$REAL" ]; then
    warn "'repo' bulunamadı (PATH'te gerçek repo yok) → şim kurulmadı"
    exit 2
fi
ok "gerçek repo: $REAL"

if [ "$DRY" = "1" ]; then
    say "dry-run: $TARGET yazılacaktı (real=$REAL, fallback=$FALLBACK)"
    exit 0
fi

mkdir -p "$BIN" || exit 1
cat > "$TARGET.tmp" <<SHIM
#!/bin/bash
# a15 repo şimi — 25-repo-shim.sh tarafından üretildi. Elle düzenlemeyin.
# Gerçek repo başarısız olursa 'manifest' için yedek manifest üretir.
REAL_REPO="$REAL"
FALLBACK="$FALLBACK"
SRC_DIR="\$(cd "\$(dirname "\$0")/.." && pwd)"
LOG="\$SRC_DIR/.a15-bin/invocations.log"

# her çağrıyı kaydet (teşhis: adım repo'yu bizim şimden mi çağırıyor?)
if [ -n "\${A15_SHIM_LOG:-1}" ]; then
    printf '%s | cwd=%s | argv=%s\n' "\$(date -u +%H:%M:%S)" "\$PWD" "\$*" >> "\$LOG" 2>/dev/null || true
fi

"\$REAL_REPO" "\$@"
rc=\$?
[ "\$rc" -eq 0 ] && exit 0

case "\${1:-}" in
    manifest) ;;
    *) exit "\$rc" ;;
esac

# -o DOSYA (veya -oDOSYA) bul
out=""
want=0
for a in "\$@"; do
    if [ "\$want" = "1" ]; then out="\$a"; want=0; continue; fi
    case "\$a" in
        -o) want=1 ;;
        -o*) out="\${a#-o}" ;;
    esac
done

ROOT="\${ANDROID_BUILD_TOP:-\$PWD}"
if [ -n "\$out" ]; then
    python3 "\$FALLBACK" --src "\$ROOT" --out "\$out" >&2 || exit "\$rc"
    echo "a15-repo-shim: gerçek 'repo manifest' başarısız (rc=\$rc) → yedek manifest: \$out" >&2
    printf '%s | FALLBACK kullanıldı → %s\n' "\$(date -u +%H:%M:%S)" "\$out" >> "\$LOG" 2>/dev/null || true
    exit 0
fi
python3 "\$FALLBACK" --src "\$ROOT" || exit "\$rc"
exit 0
SHIM
chmod +x "$TARGET.tmp" && mv "$TARGET.tmp" "$TARGET" || { warn "şim yazılamadı"; exit 1; }
ok "şim kuruldu: $TARGET"
say "doğrulama: \$ $TARGET manifest -o /tmp/a15-shim-test.xml"
if ( cd "$SRC" && ANDROID_BUILD_TOP="$SRC" "$TARGET" manifest -o /tmp/a15-shim-test.xml ); then
    [ -s /tmp/a15-shim-test.xml ] && ok "manifest üretildi ($(wc -c < /tmp/a15-shim-test.xml) bayt)" || warn "dosya boş"
else
    warn "şim çalıştırılamadı (repo + fallback ikisi de başarısız)"
    exit 1
fi
