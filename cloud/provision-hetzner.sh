#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Hetzner Cloud'da tek komutla Infinity-X 17 (A155F) derlemesi.
#
#   export HCLOUD_TOKEN=...
#   export RCLONE_REMOTE=gdrive:
#   bash cloud/provision-hetzner.sh            # derle, yükle, sil
#   bash cloud/provision-hetzner.sh --keep     # sunucuyu sakla (debug)
#
# Gerekli: hcloud CLI, ssh, envsubst (gettext), rclone (yerelde, config'i taşımak için)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NAME="${NAME:-a15-builder}"
TYPE="${TYPE:-ccx53}"                 # 32 vCPU / 128 GB / 600 GB
IMAGE="${IMAGE:-ubuntu-24.04}"
LOCATION="${LOCATION:-fsn1}"
KEEP=0
[ "${1:-}" = "--keep" ] && KEEP=1

need() { command -v "$1" >/dev/null || { echo "eksik: $1"; exit 1; }; }
need hcloud
need ssh
need envsubst

[ -n "${HCLOUD_TOKEN:-}" ] || { echo "HCLOUD_TOKEN yok"; exit 1; }
[ -n "${RCLONE_REMOTE:-}" ] || { echo "RCLONE_REMOTE yok (örn: gdrive:)"; exit 1; }
RCLONE_CONF="${RCLONE_CONF:-$HOME/.config/rclone/rclone.conf}"
[ -f "$RCLONE_CONF" ] || { echo "rclone config yok: $RCLONE_CONF"; exit 1; }

REPO_URL="${REPO_URL:-$(git -C "$ROOT" remote get-url origin)}"
BRANCH="${BRANCH:-$(git -C "$ROOT" rev-parse --abbrev-ref HEAD)}"
# Drive düzeni 2026-11-28'de doğrulandı: dosyalar klasörün KÖKÜNDE ve
# adlarında "adlı dosyanın kopyası" eki olabilir → birebir yol değil,
# desenle bulunur (remote-build.sh: *GKI.tar*, *_fac.zip*).
DRIVE_PATH="${DRIVE_PATH:-InfinityX-A155F}"
DRIVE_BUILD_DIR="${DRIVE_BUILD_DIR:-$DRIVE_PATH/builds/$(date +%Y%m%dT%H%M%S)}"
KERNEL_VARIANT="${KERNEL_VARIANT:-stock}"     # stock | bakasu | kernelsunext
WITH_GAPPS="${WITH_GAPPS:-false}"
# Geriye dönük: tek dosya adı vermek isteyenler için (boş = desenle bul)
KERNEL_DRIVE_FILE="${KERNEL_DRIVE_FILE:-}"
STOCK_DRIVE_FILE="${STOCK_DRIVE_FILE:-}"

echo "== plan"
echo "  sunucu    : $NAME ($TYPE, $LOCATION)"
echo "  repo      : $REPO_URL ($BRANCH)"
echo "  drive çıkış: $RCLONE_REMOTE$DRIVE_BUILD_DIR"

# ---------------------------------------------------------------------------
# SSH anahtarı (yoksa üret)
# ---------------------------------------------------------------------------
KEY="$HOME/.ssh/a15_builder_ed25519"
[ -f "$KEY" ] || ssh-keygen -t ed25519 -N "" -C "a15-builder" -f "$KEY" >/dev/null

hcloud ssh-key describe a15-builder >/dev/null 2>&1 || \
    hcloud ssh-key create --name a15-builder --public-key-from-file "$KEY.pub" >/dev/null

# ---------------------------------------------------------------------------
# cloud-init şablonunu doldur
# ---------------------------------------------------------------------------
TMPL="$ROOT/cloud/cloud-init.yaml"
USER_DATA="$(mktemp)"
export REPO_URL BRANCH DRIVE_PATH DRIVE_BUILD_DIR KERNEL_VARIANT WITH_GAPPS \
       KERNEL_DRIVE_FILE STOCK_DRIVE_FILE
export RCLONE_REMOTE RCLONE_CONF_B64="$(base64 -w0 "$RCLONE_CONF")"
envsubst '${REPO_URL} ${BRANCH} ${DRIVE_PATH} ${DRIVE_BUILD_DIR} ${KERNEL_VARIANT} ${WITH_GAPPS} ${RCLONE_REMOTE} ${RCLONE_CONF_B64}' < "$TMPL" > "$USER_DATA"

# ---------------------------------------------------------------------------
# Sunucu
# ---------------------------------------------------------------------------
hcloud server describe "$NAME" >/dev/null 2>&1 && {
    echo "sunucu zaten var: $NAME — silmek için: hcloud server delete $NAME"
    exit 1
}

echo "== sunucu açılıyor"
hcloud server create \
    --name "$NAME" --type "$TYPE" --image "$IMAGE" --location "$LOCATION" \
    --ssh-key a15-builder --user-data-from-file "$USER_DATA" >/dev/null

cleanup() { rm -f "$USER_DATA"; }
trap cleanup EXIT

IP="$(hcloud server ip "$NAME")"
echo "  IP: $IP"
echo "  bekle (cloud-init ~3-5 dk)..."
for i in $(seq 1 60); do
    if ssh -o StrictHostKeyChecking=no -o ConnectTimeout=5 -i "$KEY" "root@$IP" \
        'test -f /root/STATUS' 2>/dev/null; then break; fi
    sleep 10
done

echo "== kurulum durumu"
ssh -o StrictHostKeyChecking=no -i "$KEY" "root@$IP" 'cat /root/STATUS || true'

if [ "$KEEP" -eq 1 ]; then
    echo "sunucu saklandı. izleme:"
    echo "  ssh -i $KEY root@$IP 'journalctl -u a15-build -f'"
    echo "  ssh -i $KEY root@$IP 'cat /root/STATUS'"
    exit 0
fi

echo "== derleme izleniyor (Ctrl-C ile ayrılabilirsiniz; sunucu derlemeye devam eder)"
ssh -o StrictHostKeyChecking=no -i "$KEY" "root@$IP" 'journalctl -u a15-build -f' || true

STATUS="$(ssh -o StrictHostKeyChecking=no -i "$KEY" "root@$IP" 'cat /root/STATUS' || true)"
echo "== son durum: $STATUS"

case "$STATUS" in
    *OK*) echo "== sunucu siliniyor (çıktılar Drive'da)"; hcloud server delete "$NAME" >/dev/null ;;
    *)    echo "== HATA: sunucu saklandı, inceleyin:"; echo "   ssh -i $KEY root@$IP" ;;
esac
