#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Hetzner web konsoluna yapıştırılacak cloud-init dosyasını üretir.
#
#   bash cloud/gen-userdata.sh \
#       --sa-json ~/sa-a15.json \
#       --ap-uri     "$(cat /tmp/upload-ap.uri)" \
#       --report-uri "$(cat /tmp/upload-report.uri)" \
#       --kernel bakasu --gapps true
#
# Çıktı: cloud/userdata.yaml  (git'e girmez — service account anahtarı içerir)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

SA_JSON=""; AP_URI=""; REPORT_URI=""
REPO_URL="${REPO_URL:-https://github.com/MuhammedAliMizrakTR/InfinityX-A155F.git}"
BRANCH="${BRANCH:-$(git rev-parse --abbrev-ref HEAD)}"
DRIVE_PATH="${DRIVE_PATH:-InfinityX-A155F}"
KERNEL_VARIANT="bakasu"
WITH_GAPPS="true"
OUT="cloud/userdata.yaml"

while [ $# -gt 0 ]; do
    case "$1" in
        --sa-json)     SA_JSON="$2"; shift 2 ;;
        --ap-uri)      AP_URI="$2"; shift 2 ;;
        --report-uri)  REPORT_URI="$2"; shift 2 ;;
        --branch)      BRANCH="$2"; shift 2 ;;
        --kernel)      KERNEL_VARIANT="$2"; shift 2 ;;
        --gapps)       WITH_GAPPS="$2"; shift 2 ;;
        --drive-path)  DRIVE_PATH="$2"; shift 2 ;;
        --out)         OUT="$2"; shift 2 ;;
        -h|--help)     sed -n '2,12p' "$0"; exit 0 ;;
        *) echo "bilinmeyen argüman: $1" >&2; exit 2 ;;
    esac
done

[ -n "$SA_JSON" ] && [ -f "$SA_JSON" ] || { echo "hata: --sa-json verilmedi" >&2; exit 2; }
python3 - "$SA_JSON" <<'PY' || exit 2
import json, sys
d = json.load(open(sys.argv[1]))
for k in ("client_email", "private_key", "type"):
    if k not in d:
        sys.exit(f"hata: service account JSON'unda '{k}' yok")
print(f"service account: {d['client_email']}")
PY

SA_JSON_B64="$(base64 -w0 < "$SA_JSON")"
[ -n "$AP_URI" ] || echo "uyarı: --ap-uri boş → AP Drive'a yüklenmeyecek (sunucuda kalır)"
[ -n "$REPORT_URI" ] || echo "uyarı: --report-uri boş → rapor yüklenmeyecek"

# envsubst her yerde yok → python ile sınırlı (ve güvenli) yerine koyma
REPO_URL="$REPO_URL" BRANCH="$BRANCH" DRIVE_PATH="$DRIVE_PATH" \
KERNEL_VARIANT="$KERNEL_VARIANT" WITH_GAPPS="$WITH_GAPPS" \
SA_JSON_B64="$SA_JSON_B64" UPLOAD_AP_URI="$AP_URI" UPLOAD_REPORT_URI="$REPORT_URI" \
python3 - "$OUT" <<'PYSUB'
import os, re, sys
keys = ["REPO_URL", "BRANCH", "DRIVE_PATH", "KERNEL_VARIANT", "WITH_GAPPS",
        "SA_JSON_B64", "UPLOAD_AP_URI", "UPLOAD_REPORT_URI"]
src = open("cloud/cloud-init.yaml", encoding="utf-8").read()
def sub(m):
    k = m.group(1)
    return os.environ.get(k, m.group(0)) if k in keys else m.group(0)
out = re.sub(r"\$\{([A-Z0-9_]+)\}", sub, src)
open(sys.argv[1], "w", encoding="utf-8").write(out)
PYSUB
chmod 600 "$OUT"

# doğrulama: şablon değişkeni kalmadı mı?
if grep -qE '\$\{[A-Z_]+\}' "$OUT"; then
    echo "hata: doldurulmamış şablon değişkeni kaldı:" >&2
    grep -oE '\$\{[A-Z_]+\}' "$OUT" | sort -u | sed 's/^/  /' >&2
    exit 2
fi
# base64 satırı tek satır mı?
lines=$(awk '/sa.json.b64/{f=1;next} f&&/content:/{print;exit}' "$OUT" | wc -l)
[ "$lines" -ge 1 ] || true

echo "yazıldı: $OUT  ($(stat -c%s "$OUT") bayt)"
echo "  branch     : $BRANCH"
echo "  kernel     : $KERNEL_VARIANT"
echo "  gapps      : $WITH_GAPPS"
echo "  drive      : $DRIVE_PATH"
echo
echo "Sıradaki adım: bu dosyanın içeriğini Hetzner 'Cloud config' alanına yapıştır."
echo "  cat $OUT | pbcopy   # veya:  xclip -sel clip < $OUT"
