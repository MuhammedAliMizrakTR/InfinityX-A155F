#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# TEK PROJEYİ sıfırdan indirir (bozuk/eksik projeler için nokta atışı onarım).
#
#   bash scripts/12-sync-project.sh external/exfatprogs platform/external/exoplayer
#
# Neden ayrı script: "fatal: not a git repository: .repo/projects/X.git" hatasında
# repo, yarım kalmış git dizinini "var" sanıp pack-refs çalıştırıyor ve sonsuz
# retry'a giriyor. Bu script bir projenin TÜM izlerini (projects, project-objects,
# çalışma ağacı) silip repo sync ile yeniden klonlar.
set -uo pipefail
SRC="${SRC:-$HOME/infinity-x}"
JOBS="${JOBS:-4}"
export PATH="$HOME/bin:/usr/local/bin:$PATH"

say()  { printf '\n\033[1;36m═══ %s ═══\033[0m\n' "$*"; }
ok()   { printf '\033[32m✓ %s\033[0m\n' "$*"; }
warn() { printf '\033[33m! %s\033[0m\n' "$*"; }
die()  { printf '\033[31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

[ $# -gt 0 ] || { sed -n '2,10p' "$0"; exit 2; }
[ -d "$SRC/.repo" ] || die "$SRC/.repo yok"
command -v repo >/dev/null || die "repo yok (export PATH=\$HOME/bin:\$PATH)"
cd "$SRC" || die "cd $SRC"

for proj in "$@"; do
    say "temizleniyor: $proj"
    # 1) çalışma ağacı
    [ -e "$proj" ] && { rm -rf "$proj"; echo "   çalışma ağacı silindi"; }
    # 2) yerel git dizini (her iki adlandırma biçimi)
    for g in ".repo/projects/$proj.git" ".repo/projects/${proj//\//_}.git"; do
        [ -e "$g" ] && { rm -rf "$g"; echo "   silindi: $g"; }
    done
    # 3) ortak nesne deposu — adlandırma sürüme göre değişiyor, desenle bul
    base="$(basename "$proj")"
    while IFS= read -r o; do
        [ -n "$o" ] || continue
        rm -rf "$o"; echo "   silindi: $o"
    done < <(find .repo/project-objects -maxdepth 3 -name "${base}.git" 2>/dev/null)
    # 4) repo'nun proje listesinde kalıntı
    [ -f .repo/project.list ] && sed -i "\#^$proj\$#d" .repo/project.list
    ok "temiz"
done

say "yeniden indiriliyor: $*"
if ! repo sync -c -j"$JOBS" --no-clone-bundle --retry-fetches 5 "$@"; then
    warn "ilk deneme başarısız → --force-sync ile tekrar"
    if ! repo sync --force-sync -j1 --fail-fast "$@"; then
        warn "ikinci deneme de başarısız. Gerçek hata için:"
        echo "   cd $SRC && repo sync -j1 --fail-fast $*"
        for pj in "$@"; do
            echo "--- repo info $pj ---"
            repo info "$pj" 2>/dev/null | sed 's/^/   /' | head -12
        done
        echo
        echo "   Elle klonlama (örnek):"
        echo "     rm -rf $SRC/.repo/projects/<proje>.git $SRC/<proje>"
        echo "     repo sync -j1 --fail-fast <proje>"
        die "onarım tamamlanamadı"
    fi
fi
ok "tamam"
for proj in "$@"; do
    if git -C "$proj" rev-parse --git-dir >/dev/null 2>&1; then
        ok "$proj: $(git -C "$proj" log --oneline -1 2>/dev/null | cut -c1-60)"
    else
        warn "$proj: hâlâ bozuk"
    fi
done
