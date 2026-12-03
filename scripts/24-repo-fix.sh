#!/usr/bin/env bash
# 24-repo-fix.sh — `repo manifest` çökmesini onarır (v2: manifest taraması).
#
# Belirti (derleme sırasında, ninja ortasında):
#   git_command.GitPopenCommandError: rev-parse:
#   [Errno 2] No such file or directory:
#   '/home/neo/infinity-x/external/lfi/lfi-bind'
#
# Sebep: manifestte tanımlı bir projenin dizini diskte yok. `repo manifest`
# her projenin HEAD'ini çözer; dizin yoksa Python istisnası atar ve o derleme
# adımı düşer.
#
# v2 yaklaşımı: hatayı bekleyip tek tek onarmak yerine .repo/manifest.xml
# (include'lar dahil) okunur ve manifestteki TÜM projelerin dizini kontrol
# edilir. Eksik olanlar boş bir git deposu (init + empty commit) olarak
# oluşturulur → HEAD çözülebilir → `repo manifest` her zaman çalışır.
#
# Kullanım:
#   bash scripts/24-repo-fix.sh [--src ~/infinity-x] [--dry-run] [--max 40]
# Çıkış: 0 = tamam (veya onarım gerekmedi) · 1 = onarılamadı · 2 = repo yok

set -uo pipefail

SRC="${SRC:-$HOME/infinity-x}"
MAX=40
DRY=0
OUT="${TMPDIR:-/tmp}/a15-repo-manifest.xml"

while [ $# -gt 0 ]; do
    case "$1" in
        --src)  SRC="$2"; shift 2 ;;
        --max)  MAX="$2"; shift 2 ;;
        --dry-run) DRY=1; shift ;;
        --out)  OUT="$2"; shift 2 ;;
        -h|--help) sed -n '1,25p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "bilinmeyen argüman: $1" >&2; exit 2 ;;
    esac
done

say()  { printf '\033[1m▸ %s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
bad()  { printf '  \033[31m✗\033[0m %s\n' "$*"; }

[ -d "$SRC/.repo" ] || { warn "repo ağacı yok: $SRC/.repo"; exit 2; }
command -v python3 >/dev/null 2>&1 || { warn "python3 yok"; exit 2; }

# ── 1) manifestteki tüm proje yollarını çıkar (include'lar çözülür) ──────────
projects_file="$(mktemp)"
python3 - "$SRC" > "$projects_file" <<'PY'
import os, sys, xml.etree.ElementTree as ET

src = sys.argv[1]
mroot = os.path.join(src, ".repo", "manifests")

# .repo/manifest.xml çoğu zaman manifests/ altına symlink'tir; include'lar
# göreli olduğu için taban dizini doğru seç.
entry = os.path.join(src, ".repo", "manifest.xml")
if not os.path.exists(entry):
    sys.exit(0)
base = os.path.dirname(os.path.realpath(entry))

seen_files, paths = set(), []

def walk(fname, depth=0):
    if depth > 12:
        return
    real = os.path.realpath(fname)
    if real in seen_files or not os.path.exists(real):
        return
    seen_files.add(real)
    try:
        root = ET.parse(real).getroot()
    except Exception:
        return
    for ch in root:
        if ch.tag == "include":
            name = ch.get("name")
            if name:
                walk(os.path.join(base, name), depth + 1)
        elif ch.tag == "project":
            p = ch.get("path")
            if p:
                paths.append(p)

walk(entry)
for p in sorted(set(paths)):
    print(p)
PY
total=$(wc -l < "$projects_file")

say "manifest projeleri: $total · taranıyor ($SRC)"
missing_file="$(mktemp)"
while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    d="$SRC/$rel"
    if [ -d "$d/.git" ] || [ -f "$d/.git" ]; then
        continue
    fi
    printf '%s\n' "$rel" >> "$missing_file"
done < "$projects_file"
n_missing=$(wc -l < "$missing_file" 2>/dev/null || echo 0)

stub() { # $1 = göreli yol
    local d="$SRC/$1"
    if [ "$DRY" = "1" ]; then
        printf '     (dry-run) stub: %s\n' "$1"
        return 0
    fi
    mkdir -p "$d" || return 1
    (
        cd "$d" || exit 1
        [ -e .git ] || git init -q . || exit 1
        if ! git rev-parse --verify -q HEAD >/dev/null 2>&1; then
            git -c user.name="a15-repo-fix" -c user.email="a15@localhost" \
                commit -q --allow-empty -m "placeholder: repo manifest onarımı" || exit 1
        fi
    )
}

fixed=0
if [ "$n_missing" -gt 0 ]; then
    warn "$n_missing proje dizini eksik/geçersiz:"
    head -20 "$missing_file" | sed 's/^/     - /'
    [ "$n_missing" -gt 20 ] && printf '     ... (+%s)\n' "$((n_missing - 20))"
    while IFS= read -r rel; do
        [ -n "$rel" ] || continue
        if stub "$rel"; then
            fixed=$((fixed + 1))
        else
            bad "stub oluşturulamadı: $rel"
        fi
    done < "$missing_file"
    [ "$DRY" = "1" ] && { ok "dry-run bitti ($n_missing stub oluşturulacaktı)"; exit 0; }
    [ "$fixed" -gt 0 ] && ok "$fixed dizin onarıldı"
else
    ok "eksik proje dizini yok ($total proje yerinde)"
fi

# ── 2) doğrula: repo manifest gerçekten çalışıyor mu? ───────────────────────
if command -v repo >/dev/null 2>&1; then
    i=0
    while [ "$i" -lt "$MAX" ]; do
        i=$((i + 1))
        if out="$(cd "$SRC" && repo manifest -o "$OUT" 2>&1)"; then
            ok "repo manifest çalışıyor → $OUT"
            exit 0
        fi
        p="$(printf '%s' "$out" | grep -oE "No such file or directory: '[^']+'" | head -1 | sed "s/.*'\(.*\)'/\1/")"
        if [ -n "$p" ] && [ "${p#/}" != "$p" ]; then
            rel="${p#$SRC/}"
            warn "repo hâlâ eksik diyor → ek stub: $rel"
            stub "$rel" && fixed=$((fixed + 1)) && continue
        fi
        bad "repo manifest onarılamadı; son satırlar:"
        printf '%s\n' "$out" | tail -5 | sed 's/^/     /'
        exit 1
    done
    bad "$MAX denemede onarılamadı"
    exit 1
else
    warn "'repo' PATH'te yok → doğrulama atlandı"
    exit 0
fi
