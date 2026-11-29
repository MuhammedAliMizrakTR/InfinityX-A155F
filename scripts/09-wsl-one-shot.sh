#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# TEK ATIŞ: WSL2 Ubuntu'da sıfırdan AP tar'a kadar her şeyi kurar ve başlatır.
#
# Ön koşul: C:\a15 içinde
#   * SAMFW.COM_SM-A155F_XSG_A155FXXS7CYG4_fac.zip   (6,9 GB)
#   * *_GKI.tar                                       (67 MB, bakasu/stock/kernelsunext)
#
# Kullanım (Ubuntu terminalinde, ev dizininde):
#   curl -fsSL https://raw.githubusercontent.com/.../09-wsl-one-shot.sh | bash
# veya kopyala-yapıştır olarak doğrudan çalıştır.
#
# Yaptıkları: girdi kontrolü → git/curl/tmux → kit klonu → 07-wsl-setup.sh
# (bağımlılıklar, repo, ccache, lpmake/lpdump/lpunpack, girdileri kopyalama) →
# 08-wsl-build.sh --all'u tmux oturumunda başlatma.
set -uo pipefail

BR="${BR:-arena/d8424e6a-infinityx-a155f}"
REPO="${REPO:-https://github.com/MuhammedAliMizrakTR/InfinityX-A155F.git}"
KIT="${KIT:-$HOME/a15-kit}"
IN_WIN="${IN_WIN:-/mnt/c/a15}"

step() { printf '\n\033[1;36m▶ %s\033[0m\n' "$*"; }
ok()   { printf '\033[32m  ✓ %s\033[0m\n' "$*"; }
bad()  { printf '\033[31m  ✗ %s\033[0m\n' "$*" >&2; exit 1; }

step "0/4  girdiler ($IN_WIN)"
if ! ls "$IN_WIN"/*_fac.zip >/dev/null 2>&1; then
    bad "$IN_WIN içinde *_fac.zip yok. Drive'dan indirip C:\\a15 klasörüne koy."
fi
if ! ls "$IN_WIN"/*GKI.tar* >/dev/null 2>&1; then
    bad "$IN_WIN içinde *GKI.tar yok. Drive'dan indirip C:\\a15 klasörüne koy."
fi
ls -lh "$IN_WIN"/*_fac.zip "$IN_WIN"/*GKI.tar* | sed 's/^/     /'
FREE_GB=$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')
RAM_GB=$(( $(awk '/MemTotal/{print $2}' /proc/meminfo) / 1024 / 1024 ))
ok "boş disk: ${FREE_GB} GB   RAM: ${RAM_GB} GB   CPU: $(nproc)"
[ "${FREE_GB:-0}" -ge 300 ] || printf '\033[33m  ! 300 GB altı: derleme sığmayabilir\033[0m\n'

step "1/4  temel paketler"
sudo apt-get update -qq && sudo apt-get install -y -qq git curl tmux ca-certificates || bad "apt başarısız"
ok "git/curl/tmux hazır"

step "2/4  kit deposu"
if [ -d "$KIT/.git" ]; then
    git -C "$KIT" fetch --depth 1 origin "$BR" -q && git -C "$KIT" checkout -q FETCH_HEAD \
        && ok "güncellendi: $KIT" || bad "kit güncellenemedi (dal: $BR)"
else
    git clone --depth 1 --branch "$BR" "$REPO" "$KIT" -q && ok "klonlandı: $KIT" \
        || bad "klon başarısız — dal adı değişmiş olabilir ($BR)"
fi

step "3/4  ortam kurulumu (bağımlılıklar, repo, ccache, lp araçları)"
cd "$KIT" || bad "cd $KIT"
bash scripts/07-wsl-setup.sh || bad "kurulum başarısız (yukarıdaki ! satırlarına bak)"

step "4/4  derleme başlatılıyor (tmux: oturum adı 'rom')"
mkdir -p "$HOME/a15-logs"
tmux kill-session -t rom 2>/dev/null || true
EXTRA=""
[ -n "${JOBS:-}" ] && EXTRA="--jobs $JOBS"
tmux new-session -d -s rom \
    "cd '$KIT' && JOBS=${JOBS:-} bash scripts/08-wsl-build.sh --all $EXTRA 2>&1 | tee '$HOME/a15-logs/all.log'"
sleep 2
tmux has-session -t rom 2>/dev/null && ok "tmux oturumu açıldı" || bad "tmux oturumu açılamadı"

cat <<EOF

────────────────────────────────────────────────────────────────
 derleme arka planda çalışıyor. terminal kapansa da sürer.

   canlı izle      : tail -f ~/a15-logs/all.log
   oturuma gir     : tmux attach -t rom        (çıkmak: Ctrl-B, sonra D)
   aşama logları   : ~/a15-logs/{sync,unpack,blobs,build,package}.log
   çıktı           : ~/a15-out/AP_SM-A155F_InfinityX-A17_bakasu_<tarih>.tar

 süre: sync 40-90 dk · stok+blob 30-45 dk · m bacon 3-6 saat · paket 25-40 dk

 PC uyumasın  : (PowerShell) powercfg /change standby-timeout-ac 0
 Windows kalsın: Ubuntu penceresini kapatabilirsin, WSL arka planda sürer;
                 'wsl --shutdown' YAPMA.
────────────────────────────────────────────────────────────────
EOF
