#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# repo'nun klonlayamadığı projeleri DOĞRUDAN git clone ile yerine koyar.
#
#   bash scripts/14-manual-clone.sh external/exfatprogs external/lfi/lfi-bind
#
# Ne zaman gerekir: `repo sync` bir projede sürekli
#   "fatal: not a git repository: .repo/projects/X.git"
# diyorsa (repo o projenin git dizinini hiç oluşturmuyor). repo defterini
# düzeltmek yerine dosyaları yerine koyarız; derleme için yeterlidir.
#
# ÖNEMLİ: bu script'ten sonra `repo sync` ÇALIŞTIRMAYIN — repo bu dizinleri
# kendi yönetimine alıp yeniden bozabilir. Blob/derleme adımları etkilenmez.
set -uo pipefail
SRC="${SRC:-$HOME/infinity-x}"
export PATH="$HOME/bin:/usr/local/bin:$PATH"

say()  { printf '\n\033[1;36m═══ %s ═══\033[0m\n' "$*"; }
ok()   { printf '\033[32m✓ %s\033[0m\n' "$*"; }
warn() { printf '\033[33m! %s\033[0m\n' "$*"; }
die()  { printf '\033[31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

[ $# -gt 0 ] || { sed -n '2,12p' "$0"; exit 2; }
[ -d "$SRC/.repo" ] || die "$SRC/.repo yok"
cd "$SRC" || die "cd $SRC"

# proje yolu → depo adı eşlemesi (repo list -f: "yol : ad")
MAP="$(repo list -f 2>/dev/null | sed 's/[[:space:]]*: /|/')"

name_of() {
    printf '%s\n' "$MAP" | awk -F'|' -v p="$1" '$1==p {print $2; exit}'
}

url_of() {   # $1 = depo adı
    case "$1" in
        platform/*|toolchain/*|kernel/*) echo "https://android.googlesource.com/$1" ;;
        */*)                              echo "https://github.com/$1" ;;
        *)                                echo "" ;;
    esac
}

BRANCH="${BRANCH:-lineage-24.0}"
rc=0
for proj in "$@"; do
    say "elle klonlanıyor: $proj"
    name="$(name_of "$proj")"
    if [ -z "$name" ]; then
        warn "'repo list -f' bu yolu tanımıyor; depo adı tahmin edilecek"
        name="$(echo "$proj" | sed 's#^external/#LineageOS/android_external_#; s#/#_#g')"
    fi
    url="$(url_of "$name")"
    [ -n "$url" ] || { warn "URL türetilemedi: $proj"; rc=1; continue; }
    echo "   depo: $name"
    echo "   url : $url"

    rm -rf "$proj"
    mkdir -p "$(dirname "$proj")"
    if git clone --depth 1 -b "$BRANCH" "$url" "$proj" 2>/dev/null; then
        ok "$proj ← $BRANCH"
    elif git clone --depth 1 "$url" "$proj" 2>/dev/null; then
        ok "$proj ← varsayılan dal ($(git -C "$proj" rev-parse --abbrev-ref HEAD))"
    else
        warn "$proj klonlanamadı — içeriksiz kalacak (derleme istemezse sorun değil)"
        rc=1
        continue
    fi
    # repo'nun .git dosyası beklentisini bozmasın diye normal klon bırakılır
    echo "   $(git -C "$proj" log --oneline -1 | cut -c1-70)"
done

say "doğrulama"
for proj in "$@"; do
    if [ -d "$proj/.git" ] || [ -f "$proj/.git" ]; then
        ok "$proj hazır"
    else
        warn "$proj yok"
    fi
done
echo
echo "not: bundan sonra 'repo sync' çalıştırmayın. Sıradaki adım:"
echo "   bash scripts/08-wsl-build.sh --unpack --blobs"
exit "$rc"
