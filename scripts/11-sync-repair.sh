#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Yarım kalmış / bozulmuş repo çalışma alanını onarır ve sync'e devam eder.
#
#   bash scripts/11-sync-repair.sh              # onar + sync (indirileni korur)
#   bash scripts/11-sync-repair.sh --reset      # ağır: .repo/projects tamamen atılır
#   bash scripts/11-sync-repair.sh --dry-run    # sadece bozukları listele
#
# Tipik hata: "fatal: not a git repository: .../.repo/projects/X.git"
# Sebep: sync/init ortasında kesinti (Ctrl-C, tmux kill, wsl --shutdown, disk dolması).
set -uo pipefail
SRC="${SRC:-$HOME/infinity-x}"
JOBS="${JOBS:-10}"
MANIFEST_URL="${MANIFEST_URL:-https://github.com/ProjectInfinity-X/manifest}"
BRANCH="${BRANCH:-17}"
DRY=0; RESET=0; RESTORE=0
for a in "$@"; do
    case "$a" in
        --dry-run) DRY=1 ;;
        --reset)   RESET=1 ;;
        --restore) RESTORE=1 ;;
        *) echo "bilinmeyen argüman: $a"; exit 2 ;;
    esac
done

say()  { printf '\n\033[1;36m═══ %s ═══\033[0m\n' "$*"; }
ok()   { printf '\033[32m✓ %s\033[0m\n' "$*"; }
warn() { printf '\033[33m! %s\033[0m\n' "$*"; }
die()  { printf '\033[31m✗ %s\033[0m\n' "$*" >&2; exit 1; }

[ -d "$SRC/.repo" ] || die "$SRC/.repo yok → önce: bash scripts/08-wsl-build.sh --sync"
cd "$SRC" || die "cd $SRC"

# --- repo bulunabilirliği (PATH'te olmayabilir) ---
export PATH="$HOME/bin:/usr/local/bin:$PATH"
if ! command -v repo >/dev/null 2>&1; then
    for c in "$HOME/bin/repo" /usr/local/bin/repo /usr/bin/repo; do
        [ -x "$c" ] && { export PATH="$(dirname "$c"):$PATH"; break; }
    done
fi
if ! command -v repo >/dev/null 2>&1; then
    warn "repo yok → ~/bin/repo kuruluyor"
    mkdir -p "$HOME/bin"
    curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o "$HOME/bin/repo" \
        && chmod +x "$HOME/bin/repo" && export PATH="$HOME/bin:$PATH" \
        || die "repo indirilemedi (internet / DNS?)"
fi
ok "repo: $(command -v repo)"

# --- --restore: yanlışlıkla --reset yapıldıysa projeleri geri koy ---
if [ "$RESTORE" = 1 ]; then
    newest="$(ls -dt .repo/projects.bak.* 2>/dev/null | head -1)"
    [ -n "$newest" ] || die ".repo/projects.bak.* bulunamadı — geri alınacak yedek yok"
    say "GERİ ALMA: $newest → .repo/projects"
    if [ -d .repo/projects ] && [ -n "$(ls -A .repo/projects 2>/dev/null)" ]; then
        warn ".repo/projects dolu; önce yedekleniyor"
        mv .repo/projects ".repo/projects.new.$(date +%s)"
    else
        rm -rf .repo/projects
    fi
    mv "$newest" .repo/projects || die "geri alma başarısız"
    ok "projeler geri kondu: $(du -sh .repo/projects | cut -f1)"
fi

if [ "$RESET" = 1 ]; then
    say "AĞIR ONARIM: .repo/projects atılıyor (indirilen objeler korunur)"
    bak=".repo/projects.bak.$(date +%s)"
    mv -f .repo/projects "$bak" 2>/dev/null || true
    ok "eski projeler yedeklendi: $bak"
    echo "   geri almak için: bash scripts/11-sync-repair.sh --restore"
fi

# --- 1) YETİM çalışma ağaçları: git dizini yok ama proje klasörü var ---
# repo bunları "zaten klonlanmış" sanıp olmayan .git üzerinde komut çalıştırır
# → "fatal: not a git repository" + 4/8/16/33 sn retry fırtınası.
say "yetim çalışma ağaçları taranıyor"
PLIST=""
if command -v repo >/dev/null 2>&1 && repo list -p >/dev/null 2>&1; then
    PLIST="$(mktemp)"; repo list -p > "$PLIST" 2>/dev/null || true
elif [ -f .repo/project.list ]; then
    PLIST=".repo/project.list"
fi
ORPHAN=0; CHECKED=0
if [ -n "$PLIST" ]; then
    while IFS= read -r proj; do
        [ -n "$proj" ] || continue
        CHECKED=$((CHECKED+1))
        [ -d ".repo/projects/$proj.git" ] && continue
        if [ -e "$proj" ]; then
            ORPHAN=$((ORPHAN+1))
            printf '   yetim: %s  (git dizini yok)\n' "$proj"
            [ "$DRY" = 0 ] && rm -rf "$proj"
        fi
    done < "$PLIST"
    [ "$PLIST" != ".repo/project.list" ] && rm -f "$PLIST"
    ok "$CHECKED proje kontrol edildi, $ORPHAN yetim çalışma ağacı"
else
    warn "proje listesi alınamadı (repo list -p başarısız) — yetim taraması atlandı"
fi

# --- 1b) dosya sisteminden bağımsız tarama: .git DOSYASI hedefi yoksa proje yetim ---
# (repo list -p bazen yalnızca bir kısmını döndürür; bu tarama tamdır)
say "'.git' işaretçileri taranıyor (tam tarama)"
STALE=0
while IFS= read -r gf; do
    tgt=$(sed -n 's/^gitdir: //p' "$gf" 2>/dev/null | head -1)
    [ -n "$tgt" ] || continue
    case "$tgt" in /*) ;; *) tgt="$(cd "$(dirname "$gf")" && pwd)/$tgt" ;; esac
    if [ ! -d "$tgt" ]; then
        STALE=$((STALE+1))
        printf '   bayat işaretçi: %s → %s\n' "${gf#./}" "${tgt#$PWD/}"
        [ "$DRY" = 0 ] && rm -rf "$(dirname "$gf")"
    fi
done < <(find . -path ./.repo -prune -o -name .git -type f -print 2>/dev/null)
ok "$STALE bayat .git işaretçisi temizlendi"

# --- 1c) boş (initialize edilmemiş) git dizinleri ---
EMPTY=0
while IFS= read -r g; do
    if [ ! -e "$g/HEAD" ] && [ ! -d "$g/objects" ]; then
        EMPTY=$((EMPTY+1)); printf '   boş git dizini: %s\n' "${g#./}"
        [ "$DRY" = 0 ] && rm -rf "$g"
    fi
done < <(find .repo/projects -name '*.git' -type d 2>/dev/null)
ok "$EMPTY boş git dizini temizlendi"

say "bozuk proje dizinleri taranıyor"
BROKEN=0; TOTAL=0
while IFS= read -r g; do
    TOTAL=$((TOTAL+1))
    if ! git --git-dir="$g" rev-parse --git-dir >/dev/null 2>&1; then
        BROKEN=$((BROKEN+1))
        # .repo/projects/a/b/c.git  →  çalışma ağacı a/b/c
        rel="${g#./.repo/projects/}"; rel="${rel%.git}"
        printf '   bozuk: %s\n' "$rel"
        if [ "$DRY" = 0 ]; then
            rm -rf "$g"
            [ -e "$rel" ] && rm -rf "$rel" && printf '          çalışma ağacı da silindi: %s\n' "$rel"
        fi
    fi
done < <(find .repo/projects -name '*.git' -type d 2>/dev/null)
ok "$TOTAL proje tarandı, $BROKEN bozuk"
[ "$DRY" = 1 ] && { echo "kuru çalışma bitti"; exit 0; }

# manifest eksik/bozuksa yeniden init (idempotent, indirileni silmez)
if [ ! -f .repo/manifest.xml ] && [ ! -f .repo/manifests/default.xml ]; then
    say "manifest yok → repo init tekrar"
    repo init --no-repo-verify -u "$MANIFEST_URL" -b "$BRANCH" \
        -g default,-mips,-darwin,-notdefault || die "repo init"
fi

say "repo sync (kaldığı yerden, -j$JOBS)"
repo sync -c -j"$JOBS" --no-clone-bundle --optimized-fetch --no-tags --retry-fetches 5
rc=$?
if [ "$rc" -ne 0 ]; then
    warn "sync hâlâ hata veriyor (kod $rc). Sıradaki adım:"
    echo "   bash scripts/11-sync-repair.sh --reset"
    echo "   hâlâ olmazsa:  rm -rf $SRC/.repo  ve  bash scripts/08-wsl-build.sh --sync"
    exit "$rc"
fi
ok "sync tamam: $(du -sh .repo 2>/dev/null | cut -f1)"
