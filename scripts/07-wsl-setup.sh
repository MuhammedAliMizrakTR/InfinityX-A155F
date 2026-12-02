#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# WSL2 Ubuntu'yu A155F derlemesine hazırlar (idempotent, tekrar çalıştırılabilir).
#
#   bash scripts/07-wsl-setup.sh \
#        --stock /mnt/c/Users/<kullanici>/Downloads/SAMFW.COM_SM-A155F_XSG_..._fac.zip \
#        --kernel /mnt/c/Users/<kullanici>/Downloads/bakasu_..._GKI.tar
#
# Yaptıkları:
#   1. Ortam denetimi (WSL mi, disk, RAM, CPU) + .wslconfig önerisi
#   2. AOSP 17 bağımlılıkları (paket bazında toleranslı — 24.04'te bazıları yok)
#   3. `repo` launcher
#   4. ccache 100 GB
#   5. Statik lpmake/lpdump/lpunpack (apt'te yok)
#   6. Kit deposunu ~/a15-kit'e klonlar
#   7. Stok ROM + kernel tar'ını ~/a15-in'e kopyalar
set -uo pipefail

KIT_BRANCH="${KIT_BRANCH:-arena/d8424e6a-infinityx-a155f}"
KIT_REPO="${KIT_REPO:-https://github.com/MuhammedAliMizrakTR/InfinityX-A155F.git}"
KIT_DIR="${KIT_DIR:-$HOME/a15-kit}"
IN_DIR="$HOME/a15-in"
STOCK=""; KERNEL=""; DO_SWAP="${DO_SWAP:-}"

while [ $# -gt 0 ]; do
    case "$1" in
        --stock)   STOCK="$2"; shift 2 ;;
        --kernel)  KERNEL="$2"; shift 2 ;;
        --swap)    DO_SWAP="$2"; shift 2 ;;      # ör. --swap 32G (RAM < 32 GB ise önerilir)
        --skip-apt) SKIP_APT=1; shift ;;
        -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
        *) echo "bilinmeyen argüman: $1"; exit 2 ;;
    esac
done

say()  { printf '\n\033[1;36m== %s\033[0m\n' "$*"; }
ok()   { printf '\033[32m  ✓ %s\033[0m\n' "$*"; }
warn() { printf '\033[33m  ! %s\033[0m\n' "$*"; }
die()  { printf '\033[31m  ✗ %s\033[0m\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
say "1/7  Ortam"
grep -qi microsoft /proc/version && ok "WSL2 algılandı" || warn "WSL değil gibi (yine de devam)"
if pwd | grep -q '^/mnt/'; then
    die "/mnt/... altında çalışmayın. Ev dizinine geçin:  cd ~"
fi
ok "çalışma dizini: $(pwd)"
DISTRO="$(. /etc/os-release && echo "$PRETTY_NAME")"
KERNELV="$(uname -r)"
ok "dağıtım: $DISTRO   çekirdek: $KERNELV"

RAM_GB=$(( $(awk '/MemTotal/{print $2}' /proc/meminfo) / 1024 / 1024 ))
CPUS=$(nproc)
FREE_GB=$(df -BG --output=avail "$HOME" | tail -1 | tr -dc '0-9')
ok "RAM: ${RAM_GB} GB   CPU: ${CPUS}   boş disk: ${FREE_GB} GB"

if [ "${FREE_GB:-0}" -lt 300 ]; then
    warn "300 GB'ın altında boş alan: kaynak ~130 GB + out ~120 GB + çalışma ~25 GB"
    warn "Windows'ta yer açın veya VHDX'i büyük diske taşıyın (docs/14 §2)"
else
    ok "disk yeterli"
fi
if [ "$RAM_GB" -lt 16 ]; then
    warn "16 GB altı RAM: derleme çok yavaşlar; --swap 32G ile takas ekleyin"
fi
# AOSP'de iş başına ~2-2,5 GB RAM gerekir; çekirdek sayısı tek başına yeterli değil
# AOSP'de iş başına tepe noktada ~3.5 GB: RAM*2/5 formülü 29 GB'da 11 iş
# veriyor ve soong_build ile birlikte OOM'a giriyor. RAM/4 (+swap varsa +1).
SW_GB=$(( $(awk '/SwapTotal/{print $2}' /proc/meminfo) / 1024 / 1024 ))
JOBS=$(( RAM_GB / 4 ))
[ "$SW_GB" -ge 16 ] && [ "$RAM_GB" -ge 24 ] && JOBS=$(( RAM_GB / 4 + 1 ))
[ "$JOBS" -gt "$CPUS" ] && JOBS=$CPUS
[ "$JOBS" -gt 16 ] && JOBS=16
[ "$JOBS" -lt 4 ] && JOBS=4
ok "önerilen -j$JOBS  (RAM/4 kuralı; $CPUS çekirdek, ${RAM_GB} GB RAM, ${SW_GB} GB swap)"

if [ "$RAM_GB" -lt 32 ] && ! swapon --show | grep -q . ; then
    warn "takas yok ve RAM ${RAM_GB} GB < 32 GB → --swap 32G ile tekrar çalıştırmak OOM riskini düşürür"
fi

# --- bellek ayarları: soong_build OOM'unu engeller -------------------------
# Linux varsayılan swappiness=60: RAM dolunca OOM killer devreye girer.
# soong_build bu ağaçta ~19 GB RSS istiyor (GOMEMLIMIT yumuşak sınır, aşabiliyor).
# swappiness=100 → anonim sayfalar takasa itilir, OOM yerine yavaşlama olur.
if swapon --show=NAME --noheadings | grep -q . ; then
    SYSCTL_CONF=/etc/sysctl.d/99-a15-build.conf
    WANT_SYSCTL='vm.swappiness=100
vm.overcommit_memory=1
vm.vfs_cache_pressure=50'
    if [ "$(cat "$SYSCTL_CONF" 2>/dev/null)" != "$WANT_SYSCTL" ]; then
        printf '%s\n' "$WANT_SYSCTL" | sudo tee "$SYSCTL_CONF" >/dev/null 2>&1 \
            && ok "sysctl: $SYSCTL_CONF (swappiness=100, overcommit=1)" \
            || warn "sysctl yazılamadı (sudo?)"
    fi
    sudo sysctl --system >/dev/null 2>&1 || true
    ok "bellek: swappiness=$(cat /proc/sys/vm/swappiness) overcommit=$(cat /proc/sys/vm/overcommit_memory)"
fi

if [ -n "$DO_SWAP" ]; then
    # WSL kendi takasını (.wslconfig swap=) /dev/sdX olarak açmış olabilir;
    # o zaman ikinci bir /swapfile yaratmak gereksiz (disk + karışıklık).
    TOT_SWAP_GB=$(free -g | awk '/Swap:/{print $2}')
    WANT_ONLY=${DO_SWAP%[Gg]}; WANT_ONLY=${WANT_ONLY//[^0-9]/}
    if [ "${TOT_SWAP_GB:-0}" -ge "${WANT_ONLY:-0}" ] && [ "${WANT_ONLY:-0}" -gt 0 ] \
       && ! swapon --show=NAME --noheadings | grep -q '/swapfile'; then
        ok "takas zaten yeterli: ${TOT_SWAP_GB}GB ($(swapon --show=NAME --noheadings | tr '\n' ' ')) → /swapfile oluşturulmadı"
        DO_SWAP=""
    fi
fi

if [ -n "$DO_SWAP" ]; then
    CUR_SWAP_GB=0
    [ -f /swapfile ] && CUR_SWAP_GB=$(( $(stat -c%s /swapfile) / 1024 / 1024 / 1024 ))
    WANT_SWAP_GB=$(( ${DO_SWAP//[^0-9]/} * 1 ))
    case "$DO_SWAP" in *G|*g) WANT_SWAP_GB=${DO_SWAP%[Gg]}; WANT_SWAP_GB=${WANT_SWAP_GB//[^0-9]/} ;; esac
    if [ -f /swapfile ] && [ "${CUR_SWAP_GB:-0}" -ge "${WANT_SWAP_GB:-32}" ]; then
        # Dosya doğru boyutta OLSA DA aktif olmayabilir (WSL yeniden başlayınca
        # /swapfile kapanır) — "var" demek yetmez, swapon şart.
        if ! swapon --show=NAME --noheadings | grep -q '/swapfile'; then
            sudo chmod 600 /swapfile 2>/dev/null
            sudo swapon /swapfile 2>/dev/null && ok "takas etkinleştirildi: /swapfile ${CUR_SWAP_GB}GB" \
                || warn "swapon /swapfile başarısız (dosya bozuk olabilir: sudo swapoff -a; sudo rm /swapfile; tekrar --swap 32G)"
            grep -q '^/swapfile' /etc/fstab 2>/dev/null || \
                echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null
        fi
        ok "takas: $(swapon --show=NAME,SIZE --noheadings | tr '\n' ' ')"
    else
        say "takas ekleniyor: $DO_SWAP"
        # mevcut (küçük) swapfile aktifse önce kapat, yoksa fallocate başarısız olur
        if [ -f /swapfile ] && swapon --show=NAME --noheadings | grep -q '/swapfile'; then
            sudo swapoff /swapfile || warn "swapoff başarısız"
            sudo rm -f /swapfile
        fi
        if sudo fallocate -l "$DO_SWAP" /swapfile && sudo chmod 600 /swapfile \
           && sudo mkswap /swapfile >/dev/null && sudo swapon /swapfile; then
            grep -q '^/swapfile' /etc/fstab || \
                echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab >/dev/null
            ok "takas: $(swapon --show=NAME,SIZE --noheadings | head -1)"
        else
            warn "takas eklenemedi (Windows diskinde yer var mı?)"
        fi
    fi
fi

# ---------------------------------------------------------------------------
say "2/7  Bağımlılıklar (paket bazında toleranslı)"
if [ -z "${SKIP_APT:-}" ]; then
    sudo apt-get -qq update || warn "apt update sorunlu, devam"
    PKGS="bc bison build-essential ccache curl flex g++-multilib gcc-multilib git git-lfs
          gnupg gperf imagemagick libelf-dev liblz4-tool libssl-dev libxml2 libxml2-utils
          lzop pngcrush rsync schedtool squashfs-tools xsltproc zip zlib1g-dev
          python3 python3-pip openjdk-21-jdk unzip lz4 pv android-sdk-libsparse-utils
          lib32z1-dev lib32readline-dev libswitch-perl jq htop tmux
          e2fsprogs erofs-utils p7zip-full file"
    MISSING=""
    for p in $PKGS; do
        if dpkg -s "$p" >/dev/null 2>&1; then continue; fi
        if sudo DEBIAN_FRONTEND=noninteractive apt-get -qq install -y "$p" >/dev/null 2>&1; then
            :
        else
            MISSING="$MISSING $p"
        fi
    done
    [ -z "$MISSING" ] && ok "tüm paketler kurulu" || warn "kurulamayanlar:$MISSING  (genelde zararsız)"

    # --- JDK: AOSP 17 kesinlikle 21 ister; 26.04'te varsayılan 25 olabilir ---
    if ! java -version 2>&1 | grep -q 'version "21'; then
        warn "varsayılan java 21 değil ($(java -version 2>&1 | head -1))"
        sudo DEBIAN_FRONTEND=noninteractive apt-get -qq install -y openjdk-21-jdk >/dev/null 2>&1 \
            || warn "openjdk-21-jdk kurulamadı (paket adı değişmiş olabilir: apt-cache search openjdk)"
    fi
    J21="$(ls -d /usr/lib/jvm/java-21-openjdk* 2>/dev/null | head -1)"
    if [ -n "$J21" ]; then
        sudo update-alternatives --set java  "$J21/bin/java"  >/dev/null 2>&1 || true
        sudo update-alternatives --set javac "$J21/bin/javac" >/dev/null 2>&1 || true
        export JAVA_HOME="$J21"
        grep -q 'JAVA_HOME' "$HOME/.bashrc" || echo "export JAVA_HOME=$J21" >> "$HOME/.bashrc"
        ok "JAVA_HOME=$J21"
    fi
    if java -version 2>&1 | grep -q 'version "21'; then
        ok "java: $(java -version 2>&1 | head -1)"
    else
        warn "java 21 ayarlanamadı — derleme 'requires java 21' ile durabilir"
        warn "  çözüm: sudo apt install openjdk-21-jdk && sudo update-alternatives --config java"
    fi

    # --- python: 3.13+ bazı AOSP araçlarını bozabilir ---
    PYV="$(python3 -c 'import sys;print("%d.%d"%sys.version_info[:2])')"
    case "$PYV" in
        3.8|3.9|3.10|3.11|3.12) ok "python $PYV" ;;
        *) warn "python $PYV çok yeni; sorun çıkarsa python3.12 kurulabilir" ;;
    esac
else
    warn "apt adımı atlandı (--skip-apt)"
fi
sudo sysctl -w fs.inotify.max_user_watches=524288 >/dev/null 2>&1 && ok "inotify limiti"

# ---------------------------------------------------------------------------
say "3/7  git kimliği + repo launcher"
# repo init, git kimliği yoksa "unable to auto-detect email address" ile ölür
git config --global user.name  >/dev/null 2>&1 || git config --global user.name  "A155F Builder"
git config --global user.email >/dev/null 2>&1 || git config --global user.email "builder@localhost"
git config --global color.ui false
ok "git: $(git config --global user.name) <$(git config --global user.email)>"
git lfs install >/dev/null 2>&1 && ok "git-lfs etkin" || warn "git-lfs kurulamadı (repo --git-lfs isteyecek)"
if command -v repo >/dev/null; then
    ok "repo: $(command -v repo)"
else
    mkdir -p "$HOME/bin"
    curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o "$HOME/bin/repo" \
        && chmod +x "$HOME/bin/repo" && ok "repo → ~/bin/repo" || die "repo indirilemedi (internet?)"
fi
export PATH="$HOME/bin:$PATH"
grep -q 'HOME/bin' "$HOME/.bashrc" || echo 'export PATH="$HOME/bin:$PATH"' >> "$HOME/.bashrc"

# ---------------------------------------------------------------------------
say "4/7  ccache"
export CCACHE_DIR="$HOME/.ccache"
if command -v ccache >/dev/null; then
    ccache -M 100G >/dev/null && ok "ccache: $(ccache -s 2>/dev/null | awk '/max cache size/{print $NF; exit}')"
else
    warn "ccache yok"
fi
grep -q 'CCACHE_DIR' "$HOME/.bashrc" || cat >> "$HOME/.bashrc" <<'EOF'
export USE_CCACHE=1
export CCACHE_DIR="$HOME/.ccache"
export CCACHE_EXEC=/usr/bin/ccache
export PATH="$HOME/bin:$PATH"
EOF

# ---------------------------------------------------------------------------
say "5/7  statik lpmake / lpdump / lpunpack"
mkdir -p "$HOME/bin"
for b in lpmake lpdump lpunpack; do
    [ -x "$HOME/bin/$b" ] && { ok "$b (var)"; continue; }
    got=0
    for url in \
        "https://raw.githubusercontent.com/ravindu644/android-lptools-static-x86_64/main/$b" \
        "https://raw.githubusercontent.com/Rprop/aosp15_partition_tools/main/linux_glibc_x86_64/$b"; do
        if curl -fsSL "$url" -o "$HOME/bin/$b" && chmod +x "$HOME/bin/$b" \
           && "$HOME/bin/$b" --help >/dev/null 2>&1; then
            ok "$b"; got=1; break
        fi
    done
    [ "$got" = 1 ] || warn "$b indirilemedi — super.img adımı çalışmaz"
done
command -v simg2img >/dev/null && ok "simg2img" || warn "simg2img yok (android-sdk-libsparse-utils)"

# ---------------------------------------------------------------------------
say "6/7  kit deposu"
if [ -d "$KIT_DIR/.git" ]; then
    git -C "$KIT_DIR" fetch --depth 1 origin "$KIT_BRANCH" >/dev/null 2>&1 \
        && git -C "$KIT_DIR" checkout -q FETCH_HEAD && ok "güncellendi: $KIT_DIR"
else
    git clone --depth 1 --branch "$KIT_BRANCH" "$KIT_REPO" "$KIT_DIR" \
        && ok "klonlandı: $KIT_DIR" || die "klon başarısız (dal adı değişmiş olabilir)"
fi
git -C "$KIT_DIR" log --oneline -1 | sed 's/^/     /'

# ---------------------------------------------------------------------------
say "7/7  girdiler"
mkdir -p "$IN_DIR"
copy_in() {   # $1 = kaynak (varsa), $2 = hedef adı deseni
    local src="$1"
    [ -n "$src" ] || return 0
    [ -f "$src" ] || { warn "bulunamadı: $src"; return 0; }
    local dst="$IN_DIR/$(basename "$src")"
    if [ -f "$dst" ]; then ok "zaten var: $(basename "$dst")"; return 0; fi
    say "kopyalanıyor: $(basename "$src") ($(du -h "$src" | cut -f1))"
    cp -f "$src" "$dst" && ok "→ $dst"
}
# argüman verilmediyse yaygın yerlerde ara (C:\a15, Downloads, ~/a15-in)
autofind() {   # $1 = desen, $2 = hariç desen
    local pat="$1" found=""
    for dir in /mnt/c/a15 "$IN_DIR" /mnt/c/Users/*/Downloads; do
        [ -d "$dir" ] || continue
        found="$(find "$dir" -maxdepth 1 -iname "$pat" -type f -printf '%s %p\n' 2>/dev/null \
                 | sort -rn | head -1 | cut -d' ' -f2-)"
        [ -n "$found" ] && { echo "$found"; return 0; }
    done
    return 1
}
[ -n "$STOCK" ]  || { STOCK="$(autofind '*_fac.zip')"  && ok "stok zip bulundu: $STOCK"  || warn "stok zip bulunamadı"; }
[ -n "$KERNEL" ] || { KERNEL="$(autofind '*GKI.tar*')" && ok "kernel bulundu: $KERNEL"    || warn "kernel tar bulunamadı"; }

copy_in "$STOCK"
copy_in "$KERNEL"

if ! ls "$IN_DIR"/*_fac.zip >/dev/null 2>&1; then
    warn "stok ROM yok: Drive'dan indirip şuraya koy → $IN_DIR/"
    warn "  InfinityX-A155F/SAMFW.COM_SM-A155F_XSG_A155FXXS7CYG4_fac.zip  (6,9 GB)"
fi
if ! ls "$IN_DIR"/*GKI.tar* >/dev/null 2>&1; then
    warn "kernel tar yok: Drive'dan indirip şuraya koy → $IN_DIR/  (67 MB)"
fi

# ---------------------------------------------------------------------------
cat <<EOF

────────────────────────────────────────────────────────────────
 hazır. sıradaki komut:

   cd \$HOME && bash $KIT_DIR/scripts/08-wsl-build.sh --all

 (tek tek:  --sync  --unpack  --blobs  --build  --package)

 tahmini süreler (${CPUS} çekirdek / ${RAM_GB} GB RAM):
   repo sync      40-90 dk
   stok açma+blob 30-45 dk
   m bacon        3-6 saat
   paketleme      25-40 dk

 PC'yi uyutmayın:  powercfg /change standby-timeout-ac 0
────────────────────────────────────────────────────────────────
EOF
