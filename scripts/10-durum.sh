#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Tek komutla teşhis özeti:  bash scripts/10-durum.sh
# Çıktıyı olduğu gibi paylaşabilirsin (dosya içerikleri/loglar dışında sır yok).
set -uo pipefail
KIT="${KIT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
SRC="${SRC:-$HOME/infinity-x}"
WORK="${WORK:-$HOME/a15-work}"
LOGDIR="${LOGDIR:-$HOME/a15-logs}"
OUT="${OUT:-$HOME/a15-out}"

hr() { printf '\n──── %s ────\n' "$*"; }

hr "sistem"
(. /etc/os-release && echo "dağıtım : $PRETTY_NAME")
echo "çekirdek: $(uname -r)"
echo "RAM     : $(( $(awk '/MemTotal/{print $2}' /proc/meminfo) / 1024 / 1024 )) GB   CPU: $(nproc)"
echo "disk    : $(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9') GB boş / $HOME"
swapon --show=NAME,SIZE --noheadings 2>/dev/null | sed 's/^/takas   : /' || echo "takas   : yok"

hr "araçlar"
for t in repo git java python3 lpmake lpdump lpunpack simg2img lz4 debugfs 7z ccache tmux; do
    p="$(command -v "$t" 2>/dev/null)"
    printf '%-10s %s\n' "$t" "${p:-YOK}"
done
echo "java    : $(java -version 2>&1 | head -1)"
echo "python  : $(python3 -V 2>&1)"
echo "git kim.: $(git config --global user.name 2>/dev/null) <$(git config --global user.email 2>/dev/null)>"

hr "depolar"
for d in "$KIT" "$HOME/a15-kit2" "$SRC"; do
    [ -d "$d" ] || { echo "$d : yok"; continue; }
    printf '%-28s %s  %s\n' "$d" "$(du -sh "$d" 2>/dev/null | cut -f1)" \
        "$(git -C "$d" log --oneline -1 2>/dev/null)"
done

hr "çalışma dizinleri"
for d in "$WORK" "$OUT" "$HOME/a15-in" "$HOME/.ccache"; do
    [ -d "$d" ] && printf '%-28s %s\n' "$d" "$(du -sh "$d" 2>/dev/null | cut -f1)"
done
[ -d "$WORK/stock/mnt" ] && echo "açılmış bölümler: $(ls "$WORK/stock/mnt" | tr '\n' ' ')"
[ -d "$SRC/device/samsung/a15/prebuilts" ] && ls -la "$SRC/device/samsung/a15/prebuilts" | sed 's/^/  prebuilts: /'
[ -d "$SRC/vendor/samsung/a15/proprietary" ] && \
    echo "blob sayısı: $(find "$SRC/vendor/samsung/a15/proprietary" -type f | wc -l)"

hr "repo sağlığı"
if [ -d "$SRC/.repo/projects" ]; then
    tot=0; bad=0
    while IFS= read -r g; do
        tot=$((tot+1))
        git --git-dir="$g" rev-parse --git-dir >/dev/null 2>&1 || bad=$((bad+1))
    done < <(find "$SRC/.repo/projects" -name '*.git' -type d 2>/dev/null)
    echo "proje: $tot   bozuk: $bad"
    # manifest'te olup yerelde git dizini olmayanlar (indirilmemiş/bozuk)
    if command -v repo >/dev/null 2>&1; then
        miss=$(repo list -p 2>/dev/null | while read -r prj; do
                   [ -d "$SRC/.repo/projects/$prj.git" ] || echo "$prj"
               done | head -10)
        [ -n "$miss" ] && { echo "eksik/bozuk projeler (ilk 10):"; echo "$miss" | sed 's/^/    /'; }
    fi
    [ "$bad" -gt 0 ] && echo "  → onarım: bash scripts/11-sync-repair.sh"
else
    echo "$SRC/.repo/projects yok (sync başlamamış)"
fi

hr "tmux"
tmux ls 2>/dev/null || echo "çalışan oturum yok"

hr "log kuyrukları"
for f in "$LOGDIR"/all*.log "$LOGDIR"/sync.log "$LOGDIR"/unpack.log \
         "$LOGDIR"/blobs.log "$LOGDIR"/build.log "$LOGDIR"/package.log; do
    [ -f "$f" ] || continue
    printf '\n--- %s (%s) ---\n' "$(basename "$f")" "$(du -h "$f" | cut -f1)"
    grep -nE 'error:|Error:|FAILED:|fatal:|✗|die |AÇILAMADI|Killed' "$f" 2>/dev/null | tail -8 \
        || true
    tail -6 "$f"
done

hr "sonuç"
echo "IPUCU: 'error:'/'FAILED:' satırları yukarıda. Bu çıktıyı paylaş."
