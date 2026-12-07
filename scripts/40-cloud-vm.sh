#!/usr/bin/env bash
# 40-cloud-vm.sh — TAZE Ubuntu 22.04/24.04 VM'de derleme ortamını kurar.
#
# Neden: 32 GB RAM'li ev makinesi bu boyutta (209k hedef) yetersiz kalıyor.
# Bu betik bulut VM'inde TEK komutla ortamı hazırlar (kaynak hariç).
#
# Kullanım (VM içinde):
#   curl -fsSL https://raw.githubusercontent.com/MuhammedAliMizrakTR/InfinityX-A155F/arena/d8424e6a-infinityx-a155f/scripts/40-cloud-vm.sh | bash
# veya klonladıktan sonra:
#   bash scripts/40-cloud-vm.sh --deps      # paketler + repo + git-lfs
#   bash scripts/40-cloud-vm.sh --check     # RAM/CPU/disk raporu + öneri
#
# Sonrası (kit içinde):
#   bash scripts/08-wsl-build.sh --sync --blobs --build --package
set -uo pipefail

say()  { printf '\033[1m▸ %s\033[0m\n' "$*"; }
ok()   { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m %s\n' "$*"; }
bad()  { printf '  \033[31m✗\033[0m %s\n' "$*"; }

check() {
    RAM_GB=$(( $(awk '/MemTotal/{print $2}' /proc/meminfo) / 1048576 ))
    CPUS=$(nproc)
    AVAIL_GB=$(df -BG --output=avail "${HOME}" | tail -1 | tr -dc 0-9)
    say "donanım"
    printf '   RAM    : %s GB\n' "$RAM_GB"
    printf '   CPU    : %s çekirdek\n' "$CPUS"
    printf '   disk   : %s GB boş\n' "$AVAIL_GB"
    printf '   swap   : %s GB\n' "$(( $(awk '/SwapTotal/{print $2}' /proc/meminfo) / 1048576 ))"
    echo
    say "yeterlilik"
    [ "$AVAIL_GB" -ge 300 ] && ok "disk yeterli (≥300 GB)" || bad "disk yetersiz: $AVAIL_GB GB (≥300 GB gerek)"
    [ "$RAM_GB" -ge 16 ] && ok "RAM yeterli (≥16 GB)" || bad "RAM düşük: $RAM_GB GB"
    JOBS=$(( RAM_GB / 4 )); [ "$JOBS" -gt "$CPUS" ] && JOBS="$CPUS"
    [ "$JOBS" -lt 2 ] && JOBS=2
    ok "önerilen iş sayısı: -j$JOBS"
    [ "$RAM_GB" -ge 32 ] && ok "32+ GB → tam derleme ~1-2 saat" || warn "16-24 GB → derleme ~2-4 saat, -j$JOBS"
    echo
    say "sonraki adım"
    printf '   bash scripts/40-cloud-vm.sh --deps\n'
    printf '   bash scripts/08-wsl-build.sh --sync --blobs --build --package\n'
}

deps() {
    say "apt paketleri (AOSP 15 derleme bağımlılıkları)"
    export DEBIAN_FRONTEND=noninteractive
    sudo apt-get update -qq
    sudo apt-get install -y -qq \
        git git-lfs curl wget unzip zip python3 python3-pip rsync \
        bc bison build-essential ccache flex g++-multilib gcc-multilib \
        gnupg gperf imagemagick lib32readline-dev lib32z1-dev libelf-dev \
        liblz4-tool libsdl1.2-dev libssl-dev libxml2 libxml2-utils lzop \
        pngcrush schedtool squashfs-tools xsltproc zlib1g-dev \
        openjdk-21-jdk-headless 2>&1 | tail -3
    ok "apt tamam"

    say "repo aracı"
    if ! command -v repo >/dev/null 2>&1; then
        mkdir -p "$HOME/bin"
        curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo > "$HOME/bin/repo"
        chmod +x "$HOME/bin/repo"
        grep -q 'HOME/bin' "$HOME/.bashrc" 2>/dev/null || echo 'export PATH="$HOME/bin:$PATH"' >> "$HOME/.bashrc"
        export PATH="$HOME/bin:$PATH"
    fi
    ok "repo: $(command -v repo)"

    say "git kimliği"
    git config --global user.name  >/dev/null 2>&1 || git config --global user.name  "a15-builder"
    git config --global user.email >/dev/null 2>&1 || git config --global user.email "a15@localhost"
    git config --global lfs.activitytimeout 1800 2>/dev/null || true
    ok "git hazır"

    say "ccache (tekrar derlemelerde %60-80 hız)"
    ccache -M 30G >/dev/null 2>&1 && ok "ccache 30 GB" || warn "ccache ayarlanamadı"

    echo
    ok "ortam hazır — şimdi: bash scripts/08-wsl-build.sh --sync"
}

case "${1:-check}" in
    --check|check) check ;;
    --deps|deps)   deps ;;
    -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//' ;;
    *) echo "bilinmeyen: $1" >&2; exit 2 ;;
esac
