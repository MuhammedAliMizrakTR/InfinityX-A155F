#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# repo'nun klonlayamadığı projeleri DOĞRUDAN git clone ile yerine koyar.
#
#   bash scripts/14-manual-clone.sh external/exfatprogs external/lfi/lfi-bind
#   bash scripts/14-manual-clone.sh --list          # ad+URL tablosunu göster
#
# Ne zaman gerekir: `repo sync` bir projede sürekli
#   "fatal: not a git repository: .repo/projects/X.git"
# diyorsa. Kaynaklarda kabul görmüş çözüm `.repo/projects/X.git` +
# `.repo/project-objects/<ad>.git` + çalışma ağacını silip `repo sync <yol>`
# çalıştırmaktır (11/12/13 bunu yapar). Repo hâlâ git dizinini oluşturmuyorsa
# bu script devreye girer: dosyaları yerine koyar, derleme için yeterlidir.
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

[ $# -gt 0 ] || { sed -n '2,14p' "$0"; exit 2; }
[ -d "$SRC/.repo" ] || die "$SRC/.repo yok"
cd "$SRC" || die "cd $SRC"

# repo list (varsayılan çıktı: "<yol> : <ad>"); -a → checkout'ta olmayanlar da
# NOT: `repo list -f` MUTLAK yol basar, bu yüzden kullanılmaz (man: repo-list(1))
MAP="$(repo list -a 2>/dev/null | sed 's/[[:space:]]*: /|/')"

name_of() { printf '%s\n' "$MAP" | awk -F'|' -v p="$1" '$1==p {print $2; exit}'; }

# AOSP/GoogleSource mu, GitHub mı?
url_of() {
    case "$1" in
        platform/*|toolchain/*|kernel/*|device/*|build/*|system/*|hardware/*|\
        packages/*|frameworks/*|external/*|cts|mirror/*)
            echo "https://android.googlesource.com/$1" ;;
        */*) echo "https://github.com/$1" ;;
        *)   echo "" ;;
    esac
}

branches_for() {   # $1 = url → denenecek dallar (öncelik sırası)
    case "$1" in
        *googlesource.com*) echo "main android-17.0.0_r1 master" ;;
        *)                  echo "lineage-24.0 lineage-23.0 main master" ;;
    esac
}

if [ "$1" = "--list" ]; then
    printf '%-34s %-46s %s\n' "YOL" "DEPO ADI" "URL"
    for proj in "${@:2}"; do
        n="$(name_of "$proj")"; [ -n "$n" ] || n="platform/$proj"
        printf '%-34s %-46s %s\n' "$proj" "$n" "$(url_of "$n")"
    done
    exit 0
fi

rc=0
for proj in "$@"; do
    say "elle klonlanıyor: $proj"
    name="$(name_of "$proj")"
    if [ -z "$name" ]; then
        # repo list bu yolu tanımıyorsa AOSP düzenini varsay (platform/<yol>)
        name="platform/$proj"
        warn "manifest'te bulunamadı → AOSP varsayımı: $name"
    fi
    url="$(url_of "$name")"
    [ -n "$url" ] || { warn "URL türetilemedi: $name"; rc=1; continue; }
    echo "   depo: $name"
    echo "   url : $url"

    rm -rf "$proj"; mkdir -p "$(dirname "$proj")"
    done_ok=0
    for br in $(branches_for "$url"); do
        if git clone --depth 1 -b "$br" "$url" "$proj" 2>/dev/null; then
            ok "$proj ← $br"; done_ok=1; break
        fi
    done
    if [ "$done_ok" = 0 ] && git clone --depth 1 "$url" "$proj" 2>/dev/null; then
        ok "$proj ← varsayılan dal ($(git -C "$proj" rev-parse --abbrev-ref HEAD))"
        done_ok=1
    fi
    if [ "$done_ok" = 0 ]; then
        # son şans: LineageOS aynası
        mirror="LineageOS/android_$(printf '%s' "$proj" | tr '/' '_')"
        if git clone --depth 1 "https://github.com/$mirror" "$proj" 2>/dev/null; then
            ok "$proj ← ayna: $mirror"
        else
            warn "$proj klonlanamadı (içeriksiz kalacak — derleme istemezse sorun değil)"
            rc=1; continue
        fi
    fi
    echo "   $(git -C "$proj" log --oneline -1 | cut -c1-70)"
done

say "doğrulama"
for proj in "$@"; do
    [ -d "$proj/.git" ] && ok "$proj hazır" || { warn "$proj yok"; rc=1; }
done
echo
echo "not: bundan sonra 'repo sync' çalıştırmayın. Sıradaki adım:"
echo "   bash scripts/08-wsl-build.sh --unpack --blobs"
exit "$rc"
