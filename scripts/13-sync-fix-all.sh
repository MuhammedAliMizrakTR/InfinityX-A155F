#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Sync bittikten sonra TÜM eksik/bozuk projeleri bulur ve tek tek yeniden indirir.
#
#   bash scripts/13-sync-fix-all.sh              # bul + onar
#   bash scripts/13-sync-fix-all.sh --dry-run    # sadece listele
#
# "fatal: not a git repository: .repo/projects/X.git" hatası sync sırasında
# proje proje ortaya çıkar (her biri ~65 sn retry ile vakit kaybettirir).
# Bu script hepsini bir kerede toplar ve 12-sync-project.sh ile onarır.
set -uo pipefail
SRC="${SRC:-$HOME/infinity-x}"
KIT="${KIT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
JOBS="${JOBS:-6}"
export PATH="$HOME/bin:/usr/local/bin:$PATH"

DRY=0
[ "${1:-}" = "--dry-run" ] && DRY=1

say()  { printf '\n\033[1;36m═══ %s ═══\033[0m\n' "$*"; }
ok()   { printf '\033[32m✓ %s\033[0m\n' "$*"; }
warn() { printf '\033[33m! %s\033[0m\n' "$*"; }
die()  { printf '\033[31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

[ -d "$SRC/.repo" ] || die "$SRC/.repo yok"
command -v repo >/dev/null || die "repo yok (export PATH=\$HOME/bin:\$PATH)"
cd "$SRC" || die "cd $SRC"

say "proje listesi alınıyor"
LIST="$(mktemp)"
repo list -p > "$LIST" 2>/dev/null || die "repo list -p başarısız (manifest bozuk olabilir)"
TOTAL=$(wc -l < "$LIST")
ok "$TOTAL proje"

say "eksik / bozuk projeler taranıyor"
BAD=()
while IFS= read -r p; do
    [ -n "$p" ] || continue
    g=".repo/projects/$p.git"
    if [ ! -d "$g" ]; then
        BAD+=("$p"); continue
    fi
    git --git-dir="$g" rev-parse --git-dir >/dev/null 2>&1 || BAD+=("$p")
done < "$LIST"
rm -f "$LIST"

if [ ${#BAD[@]} -eq 0 ]; then
    ok "eksik/bozuk proje yok — ağaç temiz"
    exit 0
fi
warn "${#BAD[@]} proje sorunlu:"
printf '   %s\n' "${BAD[@]}"

if [ "$DRY" = 1 ]; then
    echo
    echo "kuru çalışma — onarmak için: bash scripts/13-sync-fix-all.sh"
    exit 0
fi

say "onarım (12-sync-project.sh, ${#BAD[@]} proje)"
rc=0
# 20'lik gruplar hâlinde: tek komutta çok argüman olmasın
CHUNK=()
for p in "${BAD[@]}"; do
    CHUNK+=("$p")
    if [ ${#CHUNK[@]} -ge 20 ]; then
        bash "$KIT/scripts/12-sync-project.sh" "${CHUNK[@]}" || rc=1
        CHUNK=()
    fi
done
[ ${#CHUNK[@]} -gt 0 ] && { bash "$KIT/scripts/12-sync-project.sh" "${CHUNK[@]}" || rc=1; }

say "son durum"
BAD2=0
for p in "${BAD[@]}"; do
    git -C "$p" rev-parse --git-dir >/dev/null 2>&1 || { warn "hâlâ bozuk: $p"; BAD2=$((BAD2+1)); }
done
if [ "$BAD2" -eq 0 ]; then
    ok "hepsi onarıldı"
else
    warn "$BAD2 proje hâlâ bozuk — internet/DNS kontrol et, sonra tekrar çalıştır"
fi
exit "$rc"
