#!/usr/bin/env bash
# 24-repo-fix.sh — `repo manifest` çökmesini onarır.
#
# Belirti (derleme sırasında, ninja ortasında):
#   git_command.GitPopenCommandError: rev-parse:
#   [Errno 2] No such file or directory:
#   '/home/neo/infinity-x/external/lfi/lfi-bind'
#   ninja: build stopped: subcommand failed.
#
# Sebep: manifestte tanımlı bir projenin dizini diskte yok (kısmi/patch'li
# repo sync). repo, manifest yazarken her projenin HEAD'ini çözer; dizin
# yoksa Python istisnası atar ve o derleme adımı düşer.
#
# Çözüm: eksik dizini boş bir git deposu olarak oluştur (HEAD çözülebilir
# olsun), sonra `repo manifest -o` başarılı olana kadar tekrarla. Projenin
# gerçek içeriği bu ROM derlemesi için kullanılmıyor (yalnız manifest
# üretiminde adı geçiyor).
#
# Kullanım:
#   bash scripts/24-repo-fix.sh [--src ~/infinity-x] [--dry-run] [--max 40]
# Çıkış: 0 = repo manifest çalışıyor · 1 = onarılamadı · 2 = repo yok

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
        -h|--help)
            sed -n '1,30p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "bilinmeyen argüman: $1" >&2; exit 2 ;;
    esac
done

say()  { printf '\033[1m▸ %s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }

[ -d "$SRC/.repo" ] || { warn "repo ağacı yok: $SRC/.repo"; exit 2; }
command -v repo >/dev/null 2>&1 || { warn "'repo' komutu PATH'te yok"; exit 2; }

cd "$SRC" || exit 2

make_stub() { # $1 = mutlak yol
    local d="$1"
    if [ "$DRY" = "1" ]; then
        printf '     (dry-run) oluşturulacak: %s\n' "$d"
        DO_STUB=1          # dry-run'da gerçek oluşturma yok; döngü sınırsız dönmesin
        return 0
    fi
    mkdir -p "$d" || return 1
    (
        cd "$d" || exit 1
        [ -d .git ] || git init -q . || exit 1
        if ! git rev-parse --verify -q HEAD >/dev/null 2>&1; then
            git -c user.name="a15-repo-fix" -c user.email="a15@localhost" \
                commit -q --allow-empty -m "placeholder: repo manifest onarımı" || exit 1
        fi
    )
}

say "repo manifest deneniyor ($SRC)"
fixed=0
i=0
while [ "$i" -lt "$MAX" ]; do
    i=$((i + 1))
    if out="$(repo manifest -o "$OUT" 2>&1)"; then
        ok "repo manifest çalışıyor → $OUT"
        [ "$fixed" -gt 0 ] && ok "$fixed eksik proje dizini onarıldı"
        exit 0
    fi
    # iki olası hata: dizin yok / git deposu değil
    p="$(printf '%s' "$out" | grep -oE "No such file or directory: '[^']+'" | head -1 | sed "s/.*'\(.*\)'/\1/")"
    if [ -z "$p" ]; then
        p="$(printf '%s' "$out" | grep -oE "not a git repository[^']*'?[^']*" | head -1)"
    fi
    if [ -z "$p" ] || [ "${p#/}" = "$p" ]; then
        warn "tanınmayan repo hatası (ilk sürpriz satırlar):"
        printf '%s\n' "$out" | tail -6 | sed 's/^/     /'
        exit 1
    fi
    if [ "$DRY" = "1" ]; then
        printf '     (dry-run) eksik proje: %s\n' "${p#$SRC/}"
        fixed=$((fixed + 1))
        [ "$fixed" -ge 5 ] && { warn "dry-run: daha fazla denemeden çıkılıyor"; exit 0; }
        # dry-run'da gerçek dosya oluşmadığı için aynı hata gelir; döngüyü kır
        exit 0
    fi
    printf '  \033[33m!\033[0m eksik proje → stub: %s\n' "${p#$SRC/}"
    if ! make_stub "$p"; then
        warn "stub oluşturulamadı: $p"
        exit 1
    fi
    fixed=$((fixed + 1))
done

warn "$MAX denemede onarılamadı"
exit 1
