#!/usr/bin/env bash
# 16-wslconfig.sh — WSL2'ye RAM/CPU tavanı koyar (Windows boğulmasın)
#
#   bash scripts/16-wslconfig.sh            # önerilen: host'un %60'ı RAM, aynı swap
#   bash scripts/16-wslconfig.sh --show     # mevcut .wslconfig + ölçümler
#   bash scripts/16-wslconfig.sh --memory 20G --swap 24G
#   bash scripts/16-wslconfig.sh --dry-run  # yazmadan göster
#
# Neden: WSL2 VM'i host RAM'ine kadar şişer ve kendiliğinden geri vermez.
# 32 GB Windows + 29 GB WSL = Windows'a 3 GB kalır → soong 'memory stall',
# Windows memory compression, klavye/dosya erişimi kilitlenir.
set -uo pipefail

CFG_ARGS=(); DRY=0; SHOW=0; FORCE_PROFILE=""
while [ $# -gt 0 ]; do
    case "$1" in
        --memory)  CFG_ARGS+=("MEM=$2"); shift 2 ;;
        --swap)    CFG_ARGS+=("SWAP=$2"); shift 2 ;;
        --cpu)     CFG_ARGS+=("CPU=$2"); shift 2 ;;
        --profile) FORCE_PROFILE="$2"; shift 2 ;;
        --dry-run) DRY=1; shift ;;
        --show)    SHOW=1; shift ;;
        -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
        *) echo "bilinmeyen: $1" >&2; exit 2 ;;
    esac
done

say()  { printf '\033[36m%s\033[0m\n' "$*"; }
ok()   { printf '\033[32m✓ %s\033[0m\n' "$*"; }
warn() { printf '\033[33m! %s\033[0m\n' "$*"; }
bad()  { printf '\033[31m✗ %s\033[0m\n' "$*"; }

# --- Windows profil dizini
profile_dir() {
    local p
    if [ -n "${FORCE_PROFILE:-}" ]; then
        [ -f "$FORCE_PROFILE/NTUSER.DAT" ] && { printf '%s' "$FORCE_PROFILE"; return; }
        warn "--profile $FORCE_PROFILE geçersiz (NTUSER.DAT yok)" >&2
    fi
    if command -v cmd.exe >/dev/null 2>&1; then
        p="$(cmd.exe /c 'echo %USERPROFILE%' 2>/dev/null | tr -d '\r\n')"
        [ -n "$p" ] && p="$(wslpath -u "$p" 2>/dev/null)"
    fi
    if [ -z "${p:-}" ] || [ ! -f "$p/NTUSER.DAT" ]; then
        for d in /mnt/c/Users/*/; do
            [ -f "${d}NTUSER.DAT" ] && { p="${d%/}"; break; }
        done
    fi
    [ -n "${p:-}" ] && [ -f "$p/NTUSER.DAT" ] && printf '%s' "$p"
}

# --- host (Windows) RAM
host_gb() {
    local g b
    if command -v powershell.exe >/dev/null 2>&1; then
        b="$(timeout 20 powershell.exe -NoProfile -Command \
             '(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory' 2>/dev/null | tr -dc '0-9')"
        [ -n "$b" ] && { g=$(( b / 1073741824 )); [ "$g" -gt 0 ] && { echo "$g"; return; }; }
    fi
    if command -v wmic.exe >/dev/null 2>&1; then
        b="$(timeout 20 wmic.exe ComputerSystem get TotalPhysicalMemory 2>/dev/null | tr -dc '0-9')"
        [ -n "$b" ] && { g=$(( b / 1073741824 )); [ "$g" -gt 0 ] && { echo "$g"; return; }; }
    fi
    # son çare: WSL'in gördüğü + 3 GB (WSL2 varsayılanı host'un ~%50-90'ı)
    awk '/MemTotal/{printf "%d", $2/1048576 + 3}' /proc/meminfo
}

wsl_gb()  { awk '/MemTotal/{printf "%d", $2/1048576}' /proc/meminfo; }
cpus()    { nproc; }

DIR="$(profile_dir || true)"
HOST="$(host_gb)"
WSLGB="$(wsl_gb)"
CPUS="$(cpus)"

MEM=""; SWAP=""; CPU=""
for kv in "${CFG_ARGS[@]:-}"; do
    case "$kv" in
        MEM=*)  MEM="${kv#MEM=}" ;;
        SWAP=*) SWAP="${kv#SWAP=}" ;;
        CPU=*)  CPU="${kv#CPU=}" ;;
    esac
done
[ -n "$MEM" ]  || MEM="$(( HOST * 6 / 10 ))GB"
# WSL'in kendi takası (C: üzerinde swap.vhdx) yerine /swapfile kullanıyoruz;
# ikisi birlikte çift disk + çift vhdx demek. /swapfile varsa swap=0.
if [ -z "$SWAP" ]; then
    if [ -f /swapfile ]; then SWAP="0"; else SWAP="$(( HOST * 6 / 10 ))GB"; fi
fi
[ -n "$CPU" ]  || CPU="$(( CPUS > 4 ? CPUS - 2 : CPUS ))"

say "── ölçüm ──────────────────────────────────────────"
printf '  Windows profili : %s\n' "${DIR:-BULUNAMADI}"
printf '  host RAM        : %s GB\n' "$HOST"
printf '  WSL görüyor     : %s GB   (host kölesi: %s GB)\n' "$WSLGB" "$(( HOST - WSLGB ))"
printf '  CPU             : %s\n' "$CPUS"

if [ "$SHOW" = "1" ]; then
    say "── mevcut .wslconfig ──────────────────────────────"
    if [ -n "${DIR:-}" ] && [ -f "$DIR/.wslconfig" ]; then cat "$DIR/.wslconfig"; else warn "yok"; fi
    exit 0
fi

[ -n "${DIR:-}" ] || { bad "Windows profil dizini bulunamadı (--show ile kontrol et)"; exit 1; }

NEW="$DIR/.wslconfig"
BODY="[wsl2]
# 16-wslconfig.sh: Windows'a nefes payı bırakır (satır sonu yorumu KULLANMA,
# WSL parser'ı değerin parçası sayabilir)
memory=${MEM}
processors=${CPU}
# swap=0 → WSL kendi takas vhdx'ini açmaz; /swapfile (varsa) kullanılır
swap=${SWAP}
# boşta RAM'i Windows'a geri verir (WSL 2.0+; desteklemiyorsa yok sayılır)
autoMemoryReclaim=gradual
sparseVhd=true"

# mevcut dosyada byte cinsinden memory= varsa uyar (ör. 33500000000 = 31 GiB)
if [ -f "$NEW" ]; then
    CUR_MEM="$(grep -iE '^\s*memory\s*=' "$NEW" | tail -1 | cut -d= -f2 | tr -d ' \r')"
    case "${CUR_MEM:-}" in
        *[Gg]|*[Mm]) : ;;
        [0-9]*)  if [ "${CUR_MEM:-0}" -gt 1073741824 ]; then
                     warn "mevcut memory=$CUR_MEM byte cinsinden (= $(( CUR_MEM / 1073741824 )) GiB)! '24G' biçimi kullanılmalı"
                 fi ;;
    esac
fi

say "── yazılacak: $NEW ──────────────────────────────"
printf '%s\n' "$BODY"

if [ "$DRY" = "1" ]; then warn "--dry-run: yazılmadı"; exit 0; fi

if [ -f "$NEW" ]; then
    cp -f "$NEW" "$NEW.bak.$(date +%Y%m%d-%H%M%S)" && ok "yedek: $NEW.bak.*"
fi
printf '%s\n' "$BODY" > "$NEW" && ok "yazıldı: $NEW"

cat <<'EOF'

── sıradaki adımlar ───────────────────────────────────
1) PowerShell (yönetici GEREKMEZ):
     wsl --shutdown
2) 10 saniye bekle, WSL terminalini yeniden aç
3) doğrula:  free -h     → toplam ~<memory>, swap ~<swap>
4) takas:    bash ~/a15-kit2/scripts/07-wsl-setup.sh --swap 32G --skip-apt
   derle:    JOBS=4 bash ~/a15-kit2/scripts/08-wsl-build.sh --build --package

Not: wsl --shutdown çalışan derlemeyi de kapatır (out/ silinmez, m bacon
kaldığı yerden devam eder — soong analizi baştan yapılır, ~10-20 dk).
EOF
