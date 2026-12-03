#!/usr/bin/env bash
# 25-repo-shim.sh — `repo` şimi (v2: gerçek repo dosyasının kendisine takılır).
#
# Problem: derleme sırasında bir adım `repo manifest` çağırıyor; manifestte
# tanımlı bir projenin dizini diskte yoksa repo Python istisnası atıyor:
#   GitPopenCommandError: rev-parse: [Errno 2] No such file or directory:
#   '.../external/lfi/lfi-bind'
#
# v1 yalnız PATH'e şim koyuyordu; adım repo'yu MUTLAK yolla çağırıyorsa
# (ör. /home/neo/bin/repo) devreye girmiyordu. v2 gerçek repo dosyasını
# `<repo>.a15real` olarak yedekleyip yerine sarmalayıcı koyar:
#   1. gerçek repo'yu çağırır (argümanlar aynen),
#   2. başarılıysa biter,
#   3. `manifest` düşerse a15_manifest_fallback.py ile geçerli manifest yazıp
#      **0** döner → hiçbir derleme adımı bu yüzden düşmez.
#
# Kullanım:
#   bash scripts/25-repo-shim.sh [--src ~/infinity-x] [--undo] [--dry-run]
#   --undo : gerçek repo'yu yerine geri koyar (yedekten)

set -uo pipefail

SRC="${SRC:-$HOME/infinity-x}"
DRY=0
UNDO=0
SELF_DIR="$(cd "$(dirname "$0")" && pwd)"

while [ $# -gt 0 ]; do
    case "$1" in
        --src) SRC="$2"; shift 2 ;;
        --dry-run) DRY=1; shift ;;
        --undo) UNDO=1; shift ;;
        -h|--help) sed -n '1,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "bilinmeyen argüman: $1" >&2; exit 2 ;;
    esac
done

say()  { printf '\033[1m▸ %s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }

FALLBACK="$SELF_DIR/a15_manifest_fallback.py"
MARKER="# A15_REPO_SHIM"

# ── gerçek repo'yu bul (sarmalayıcı olmayan ilk aday) ──────────────────────
find_real() {
    local cand
    for cand in "$HOME/bin/repo" /usr/local/bin/repo /usr/bin/repo $(command -v -a repo 2>/dev/null); do
        [ -n "$cand" ] && [ -f "$cand" ] && [ -x "$cand" ] || continue
        grep -q "$MARKER" "$cand" 2>/dev/null && continue
        printf '%s\n' "$cand"; return 0
    done
    return 1
}

# ── geri alma ─────────────────────────────────────────────────────────────
undo_all() {
    local n=0 real
    for real in "$HOME/bin/repo" /usr/local/bin/repo /usr/bin/repo; do
        [ -f "$real" ] || continue
        if grep -q "$MARKER" "$real" 2>/dev/null && [ -f "$real.a15real" ]; then
            mv -f "$real.a15real" "$real" && ok "geri alındı: $real" && n=$((n+1))
        fi
    done
    [ -e "$SRC/.a15-bin/repo" ] && rm -f "$SRC/.a15-bin/repo" && ok "PATH şimi silindi"
    [ "$n" -eq 0 ] && warn "sarmalayıcı bulunamadı (zaten yok)"
    return 0
}

if [ "$UNDO" = "1" ]; then undo_all; exit 0; fi

[ -f "$FALLBACK" ] || { warn "fallback yok: $FALLBACK"; exit 2; }
WRAPPED=""
for cand in "$HOME/bin/repo" /usr/local/bin/repo /usr/bin/repo; do
    if [ -f "$cand" ] && grep -q "$MARKER" "$cand" 2>/dev/null && [ -f "$cand.a15real" ]; then
        WRAPPED="$cand"; break
    fi
done
if [ -n "$WRAPPED" ]; then
    REAL="$WRAPPED"; REALTARGET="$WRAPPED.a15real"
    ok "sarmalayıcı zaten kurulu: $REAL"
else
    REAL="$(find_real)" || { warn "'repo' bulunamadı → şim kurulmadı"; exit 2; }
    REALTARGET="$REAL"
    ok "gerçek repo: $REAL"
fi

# ── sarmalayıcı üretici ───────────────────────────────────────────────────
emit() { # $1 = yazılacak yol · $2 = çağrılacak gerçek repo · $3 = log dizini
    cat > "$1" <<SHIM
#!/bin/bash
$MARKER — 25-repo-shim.sh üretir; elle düzenlemeyin. Geri alma: --undo
REAL_REPO="$2"
FALLBACK="$FALLBACK"
LOG_DIR="$3"


# her çağrıyı kaydet (teşhis)
if [ -n "\${A15_SHIM_LOG:-1}" ]; then
    mkdir -p "\$LOG_DIR" 2>/dev/null && \\
    printf '%s | %s | cwd=%s | argv=%s\\n' "\$(date -u +%H:%M:%S)" "\$0" "\$PWD" "\$*" >> "\$LOG_DIR/invocations.log" 2>/dev/null || true
fi

"\$REAL_REPO" "\$@"
rc=\$?
[ "\$rc" -eq 0 ] && exit 0

case "\${1:-}" in
    manifest) ;;
    *) exit "\$rc" ;;
esac

# -o DOSYA (veya -oDOSYA)
out=""; want=0
for a in "\$@"; do
    if [ "\$want" = "1" ]; then out="\$a"; want=0; continue; fi
    case "\$a" in
        -o) want=1 ;;
        -o*) out="\${a#-o}" ;;
    esac
done

ROOT="\${ANDROID_BUILD_TOP:-\$PWD}"
if [ -n "\$out" ]; then
    python3 "\$FALLBACK" --src "\$ROOT" --out "\$out" --quiet 2>/dev/null || exit "\$rc"
    echo "a15-repo-shim: gerçek 'repo manifest' başarısız (rc=\$rc) → yedek manifest: \$out" >&2
    mkdir -p "\$LOG_DIR" 2>/dev/null && printf '%s | FALLBACK → %s\\n' "\$(date -u +%H:%M:%S)" "\$out" >> "\$LOG_DIR/invocations.log" 2>/dev/null || true
    exit 0
fi
python3 "\$FALLBACK" --src "\$ROOT" --quiet || exit "\$rc"
exit 0
SHIM
    chmod +x "$1"
}

if [ "$DRY" = "1" ]; then
    say "dry-run: $REAL → $REAL.a15real + sarmalayıcı; $SRC/.a15-bin/repo"
    exit 0
fi

# ── 1) gerçek repo dosyasını sarmala ──────────────────────────────────────
if [ -n "$WRAPPED" ]; then
    :
else
    if [ -w "$REAL" ] && [ -w "$(dirname "$REAL")" ]; then
        cp -a "$REAL" "$REAL.a15real" || { warn "yedek alınamadı: $REAL"; exit 1; }
        emit "$REAL.tmp" "$REAL.a15real" "$SRC/.a15-bin" && mv -f "$REAL.tmp" "$REAL" \
            && ok "sarmalayıcı kuruldu: $REAL (gerçek: $REAL.a15real)"
    else
        warn "yazma izni yok: $REAL → yalnız PATH şimi kurulacak"
    fi
fi

# ── 2) PATH şimi (mutlak yol dışı çağrılar için) ──────────────────────────
mkdir -p "$SRC/.a15-bin" || exit 1
emit "$SRC/.a15-bin/repo.tmp" "$REALTARGET" "$SRC/.a15-bin" && mv -f "$SRC/.a15-bin/repo.tmp" "$SRC/.a15-bin/repo" \
    && ok "PATH şimi: $SRC/.a15-bin/repo"

# ── 3) doğrulama ──────────────────────────────────────────────────────────
VERIFY_BIN="${WRAPPED:-$REAL}"
say "doğrulama: $VERIFY_BIN manifest -o /tmp/a15-shim-test.xml"
if ( cd "$SRC" && ANDROID_BUILD_TOP="$SRC" "$VERIFY_BIN" manifest -o /tmp/a15-shim-test.xml >/dev/null 2>&1 ); then
    if [ -s /tmp/a15-shim-test.xml ]; then
        ok "manifest üretildi ($(wc -c < /tmp/a15-shim-test.xml) bayt)"
    else
        warn "manifest boş"
    fi
else
    warn "repo manifest hâlâ başarısız — sarmalayıcı devrede değil olabilir"
    exit 1
fi

if [ -s "$SRC/.a15-bin/invocations.log" ]; then
    say "çağrı kaydı (son 3)"
    tail -3 "$SRC/.a15-bin/invocations.log" | sed 's/^/   /'
fi
