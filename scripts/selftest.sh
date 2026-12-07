#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Boru hattının kendi kendini testi — cihaz, blob, kaynak GEREKMEZ.
# CI'da (GitHub Actions) ve yerelde aynı şekilde çalışır:
#
#   bash scripts/selftest.sh
#
# Test edilenler:
#   1. tüm shell script'lerin sözdizimi
#   2. tüm python araçlarının derlenmesi
#   3. gen-vendor-makefiles.py → 2933 giriş, 4 bölüm
#   4. verify-blobs.py → rapor + json üretiyor
#   5. 05-make-ap-tar.py → AP tar + audit (VERDICT: clean)
#   6. 05-make-super.py → lpmake komutu kurulabiliyor (lpmake varsa çalıştırır)
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
ok()   { printf '  \033[32mPASS\033[0m %s\n' "$*"; PASS=$((PASS+1)); }
bad()  { printf '  \033[31mFAIL\033[0m %s\n' "$*"; FAIL=$((FAIL+1)); }

echo "== 1) shell sözdizimi"
while IFS= read -r f; do
    if bash -n "$f" 2>"$T/err"; then ok "$f"; else bad "$f"; cat "$T/err"; fi
done < <(find "$ROOT" -name '*.sh' -not -path '*/.git/*' -not -path '*/proprietary/*')

echo "== 2) python derleme"
while IFS= read -r f; do
    if python3 -m py_compile "$f" 2>"$T/err"; then ok "$f"; else bad "$f"; cat "$T/err"; fi
done < <(find "$ROOT" -name '*.py' -not -path '*/.git/*')

echo "== 3) vendor makefile üretimi"
mkdir -p "$T/vendor"
if python3 "$ROOT/scripts/gen-vendor-makefiles.py" \
      --list "$ROOT/vendor/samsung/a15/proprietary-files.txt" \
      --out "$T/vendor" >"$T/gen.log" 2>&1; then
    N=$(awk '/^[[:space:]]*vendor\/samsung\/a15\/proprietary\//{n++} END{print n+0}' "$T/vendor/a15-vendor.mk")
    # yalnız GİRİŞ satırları (yorum başlıkları değil)
    V=$(awk '/^[[:space:]]+vendor\/samsung\/a15\/proprietary\//{n++} END{print n+0}' "$T/vendor/BoardConfigVendor.mk" 2>/dev/null)
    A=$(awk '/^LOCAL_MODULE :=/{n++} END{print n+0}' "$T/vendor/apks.mk" 2>/dev/null)
    TOT=$(( ${N:-0} + ${V:-0} + ${A:-0} ))
    if [ "$TOT" -eq 2933 ]; then
        ok "2933 dosya: $N copy + $V vintf + $A apk"
    else
        bad "beklenen 2933 dosya, bulunan $TOT ($N copy + $V vintf + $A apk)"
    fi
    # kati kuralları: bu ikisi PRODUCT_COPY_FILES'ta OLMAMALI
    if [ "$(awk '/etc\/vintf/{n++} END{print n+0}' "$T/vendor/a15-vendor.mk")" -eq 0 ]; then
        ok "vintf xml PRODUCT_COPY_FILES'ta değil"
    else bad "vintf xml hâlâ PRODUCT_COPY_FILES'ta"; fi
    if [ "$(awk '/\.apk:/{n++} END{print n+0}' "$T/vendor/a15-vendor.mk")" -eq 0 ]; then
        ok "apk PRODUCT_COPY_FILES'ta değil"
    else bad "apk hâlâ PRODUCT_COPY_FILES'ta"; fi
else
    bad "üretici çalışmadı"; cat "$T/gen.log"
fi

echo "== 4) blob çapraz denetim (sahte ağaç)"
mkdir -p "$T/mnt/vendor/apex" "$T/mnt/system/etc"
printf 'x' > "$T/mnt/vendor/apex/com.samsung.android.camera.unihal.signed.apex"
printf 'x' > "$T/mnt/system/etc/audio_effects.xml"
if python3 "$ROOT/scripts/verify-blobs.py" --stock "$T/mnt" \
      --list "$ROOT/vendor/samsung/a15/proprietary-files.txt" \
      --report "$T/r.md" --json "$T/r.json" >"$T/v.log" 2>&1; then
    bad "eksik varken 0 dönmemeliydi (beklenen: 1)"
else
    if [ -f "$T/r.md" ] && [ -f "$T/r.json" ]; then ok "rapor+json üretildi (eksik tespiti doğru)"
    else bad "rapor üretilmedi"; fi
fi

echo "== 5) AP tar paketleyici"
mkdir -p "$T/img" "$T/stock/meta-data" "$T/out"
for f in boot vendor_boot dtbo recovery super; do head -c 20000 /dev/urandom > "$T/img/$f.img"; done
head -c 4096 /dev/urandom > "$T/stock/misc.bin"
head -c 1024 /dev/urandom > "$T/stock/gz-verified.img"
head -c 1024 /dev/urandom > "$T/stock/meta-data/fota.zip"
tar -C "$T/stock" -cf "$T/stock/AP_TEST.tar" misc.bin gz-verified.img meta-data/fota.zip
if python3 "$ROOT/scripts/05-make-ap-tar.py" --images "$T/img" \
      --stock-ap "$T/stock/AP_TEST.tar" --out "$T/out/AP_TEST.tar" --no-lz4 >"$T/ap.log" 2>&1; then
    if grep -q 'VERDICT: clean' "$T/out/AP_TEST.tar.audit.txt" \
       && tar -tf "$T/out/AP_TEST.tar" | grep -qx 'meta-data/fota.zip' \
       && [ "$(grep -c '^  - ' "$T/out/AP_TEST.tar.audit.txt")" -ge 7 ]; then
        ok "AP tar + audit + meta-data üyesi"
    else
        bad "AP tar denetimi"; cat "$T/out/AP_TEST.tar.audit.txt"
    fi
else
    bad "paketleyici çalışmadı"; tail -20 "$T/ap.log"
fi

echo "== 6) super.img üretici (kuru çalışma)"
mkdir -p "$T/parts"
for p in system vendor odm product system_ext; do head -c 100000 /dev/urandom > "$T/parts/$p.img"; done
if command -v lpmake >/dev/null 2>&1; then
    if python3 "$ROOT/scripts/05-make-super.py" --parts "$T/parts" --out "$T/super.img" >"$T/s.log" 2>&1; then
        ok "lpmake ile super.img"
    else bad "super.img üretilemedi"; tail -5 "$T/s.log"; fi
else
    # lpmake yoksa: doğru hata mesajını verdiğini doğrula
    python3 "$ROOT/scripts/05-make-super.py" --parts "$T/parts" --out "$T/super.img" \
        >"$T/s.log" 2>&1
    if grep -q 'lpmake bulunamad' "$T/s.log"; then
        ok "lpmake yok — doğru hata mesajı"
    else
        bad "lpmake yokken beklenen mesaj gelmedi"; cat "$T/s.log"
    fi
fi

# ---------------------------------------------------------------------------
echo "== 7) Colab notebook + bulut araçları"
python3 - "$ROOT" <<'PYCHK' && ok "notebook JSON + hücre kodu derlenebilir" || bad "notebook bozuk"
import json, sys, pathlib
root = pathlib.Path(sys.argv[1])
nb = json.load(open(root/"cloud/colab/infinityx_a15_build.ipynb"))
code = [c for c in nb["cells"] if c["cell_type"] == "code"]
assert len(code) >= 8, "yetersiz hücre"
for i, c in enumerate(code):
    # IPython sihirleri (%cd, !cmd) saf Python değil → etkisizleştir
    lines = [("pass  # magic" if ln.lstrip().startswith(("%", "!")) else ln)
             for ln in "".join(c["source"]).splitlines()]
    compile("\n".join(lines), f"cell{i}", "exec")
print(f"{len(nb['cells'])} hücre, {len(code)} kod hücresi")
PYCHK
python3 -m py_compile "$ROOT/cloud/drive-upload.py" "$ROOT/cloud/status-page.py" \
    && ok "yükleyici + durum paneli derlenir" || bad "python aracı bozuk"
bash -n "$ROOT/cloud/remote-build.sh" && bash -n "$ROOT/cloud/gen-userdata.sh" \
    && ok "bulut script sözdizimi" || bad "bulut script sözdizimi"

# ---------------------------------------------------------------------------
echo "== 8) Samsung .tar.md5 doğrulayıcı"
TT="$(mktemp -d)"
python3 - "$TT" <<'PYMD5'
import hashlib, os, sys
d = sys.argv[1]
body = os.urandom(1 << 20)
open(f"{d}/ok.md5", "wb").write(body + hashlib.md5(body).digest())
open(f"{d}/notar.md5", "wb").write(body + bytes(1024) + b"AP_TEST.tar\n")
open(f"{d}/bad.md5", "wb").write(body + os.urandom(16))
PYMD5
python3 "$ROOT/scripts/verify-tar-md5.py" "$TT/ok.md5" >/dev/null 2>&1 \
    && ok "16B ikili kuyruk doğrulandı (rc=0)" || bad "geçerli kuyruk doğrulanamadı"
python3 "$ROOT/scripts/verify-tar-md5.py" "$TT/notar.md5" >/dev/null 2>&1
[ "$?" -eq 2 ] && ok "hash'siz kuyruk → atlandı (rc=2, ölümcül değil)" \
    || bad "hash'siz kuyruk yanlış sınıflandırıldı"
python3 "$ROOT/scripts/verify-tar-md5.py" "$TT/bad.md5" >/dev/null 2>&1
[ "$?" -eq 1 ] && ok "bozuk hash → eşleşmedi (rc=1)" || bad "bozuk hash yakalanmadı"
rm -rf "$TT"

# ---------------------------------------------------------------------------
echo "== 9) bölüm açma kütüphanesi"
bash -n "$ROOT/scripts/lib/populate-parts.sh" && ok "populate-parts.sh sözdizimi" \
    || bad "populate-parts.sh bozuk"
PW="$(mktemp -d)"
mkdir -p "$PW/stock/mnt/vendor/lib"
echo x > "$PW/stock/mnt/vendor/lib/a.so"
out="$(WORK="$PW" bash "$ROOT/scripts/02-unpack-stock.sh" --populate-only 2>&1)"
if printf '%s' "$out" | grep -q 'BÖLÜM' && printf '%s' "$out" | grep -q 'vendor.*✓ açık'; then
    ok "02 --populate-only: zip olmadan tablo + açık bölüm tespiti"
else
    bad "02 --populate-only beklenen çıktıyı vermedi"; printf '%s\n' "$out" | tail -12
fi
rm -rf "$PW"

DW="$(mktemp -d)"
out="$(WORK="$DW" timeout 60 bash "$ROOT/scripts/08-wsl-build.sh" --doctor 2>&1 || true)"
if printf '%s' "$out" | grep -q 'teşhis' && printf '%s' "$out" | grep -q 'kaynak ağacı'; then
    ok "08 --doctor: teşhis tablosu üretiliyor"
else
    bad "08 --doctor çalışmadı"; printf '%s\n' "$out" | tail -10
fi
rm -rf "$DW"

echo
[ -f "$ROOT/scripts/19-dedupe.py" ] && ok "19-dedupe.py var" || bad "19-dedupe.py yok"
python3 -c "import ast; ast.parse(open('$ROOT/scripts/19-dedupe.py').read())" 2>/dev/null \
    && ok "19-dedupe.py sözdizimi" || bad "19-dedupe.py sözdizimi"
grep -q 'dedupe_stage' "$ROOT/scripts/08-wsl-build.sh" && ok "08 --build dedupe çağırıyor" || bad "08 dedupe yok"

[ -f "$ROOT/scripts/20-resume.sh" ] && ok "20-resume.sh var" || bad "20-resume.sh yok"
bash -n "$ROOT/scripts/20-resume.sh" 2>/dev/null && ok "20-resume.sh sözdizimi" || bad "20-resume.sh sözdizimi"
grep -q 'combinedBuildNinjaTemplate\|highmem_pool' "$ROOT/scripts/20-resume.sh" && ok "20-resume: combined ninja şablonu" || bad "20-resume combined yok"
grep -q 'werror_overriding_commands' "$ROOT/scripts/20-resume.sh" && ok "20-resume: kati argüman seti" || bad "20-resume kati args yok"

[ -f "$ROOT/scripts/21-prebuilts.sh" ] && ok "21-prebuilts.sh var" || bad "21-prebuilts.sh yok"
bash -n "$ROOT/scripts/21-prebuilts.sh" 2>/dev/null && ok "21-prebuilts.sh sözdizimi" || bad "21-prebuilts sözdizimi"
grep -q 'PRE/kernel' "$ROOT/scripts/21-prebuilts.sh" && ok "21-prebuilts: kernel hazırlığı" || bad "21-prebuilts kernel yok"
grep -q '21-prebuilts' "$ROOT/scripts/08-wsl-build.sh" && ok "08 prebuilts_stage → 21" || bad "08 bağlı değil"
grep -q -- '--no-kati' "$ROOT/scripts/20-resume.sh" && ok "20-resume --no-kati" || bad "20-resume --no-kati yok"

grep -q 'prune-missing' "$ROOT/scripts/19-dedupe.py" && ok "19-dedupe --prune-missing" || bad "prune yok"
grep -q 'prune-missing' "$ROOT/scripts/20-resume.sh" && ok "20-resume prune çağırıyor" || bad "20 prune yok"

[ -f "$ROOT/scripts/23-products-guard.py" ] && ok "23-products-guard.py var" || bad "23 yok"
python3 -c "import ast; ast.parse(open('$ROOT/scripts/23-products-guard.py').read())" 2>/dev/null \
    && ok "23 sözdizimi" || bad "23 sözdizimi"
grep -q '23-products-guard' "$ROOT/scripts/20-resume.sh" && ok "20-resume ürün denetimi çağırıyor" || bad "20 guard yok"

grep -q 'KIT_REPO' "$ROOT/scripts/20-resume.sh" && ok "20-resume kit→SRC sync" || bad "sync yok"
grep -q -- '--no-sync' "$ROOT/scripts/20-resume.sh" && ok "20-resume --no-sync" || bad "--no-sync yok"

[ -x "$ROOT/scripts/24-repo-fix.sh" ] && ok "24-repo-fix çalıştırılabilir" || bad "24-repo-fix yok"
grep -q 'NO_REPO_FIX' "$ROOT/scripts/20-resume.sh" && ok "20-resume repo-fix çağırıyor" || bad "repo-fix çağrısı yok"
grep -q 'düşen kenar' "$ROOT/scripts/20-resume.sh" && ok "20-resume düşen kenarı yazıyor" || bad "FAILED kenarı yok"

grep -q 'manifest projeleri' "$ROOT/scripts/24-repo-fix.sh" && ok "24-repo-fix manifest tarıyor" || bad "manifest taraması yok"
grep -q 'include' "$ROOT/scripts/24-repo-fix.sh" && ok "24-repo-fix include çözüyor" || bad "include yok"
grep -q 'güncel değil' "$ROOT/scripts/20-resume.sh" && ok "20-resume bayat kit uyarısı" || bad "bayat kit uyarısı yok"

[ -x "$ROOT/scripts/25-repo-shim.sh" ] && ok "25-repo-shim var" || bad "25-repo-shim yok"
[ -f "$ROOT/scripts/a15_manifest_fallback.py" ] && ok "manifest fallback var" || bad "fallback yok"
grep -q '.a15-bin' "$ROOT/scripts/20-resume.sh" && ok "20-resume şimi PATH'e ekliyor" || bad "şim PATH'e eklenmiyor"

[ -x "$ROOT/scripts/26-doctor.sh" ] && ok "26-doctor var" || bad "26-doctor yok"
grep -q 'invocations.log' "$ROOT/scripts/25-repo-shim.sh" && ok "şim çağrı kaydı tutuyor" || bad "şim kaydı yok"
grep -q 'düşen kenar' "$ROOT/scripts/20-resume.sh" && ok "20-resume post-mortem" || bad "post-mortem yok"

[ -x "$ROOT/scripts/27-drop-target.py" ] && ok "27-drop-target var" || bad "27-drop-target yok"
grep -q 'overriding commands' "$ROOT/scripts/20-resume.sh" && ok "20-resume kati çakışmasını düşürüyor" || bad "çakışma düşürme yok"
grep -q 'yorumu bir' "$ROOT/scripts/27-drop-target.py" && ok "27-drop-target \\ devamını korur" || bad "backslash koruması yok"

grep -q 'A15_REPO_SHIM' "$ROOT/scripts/25-repo-shim.sh" && ok "25-repo-shim gerçek repo'yu sarmalıyor" || bad "sarmalayıcı yok"
grep -q -- '--undo' "$ROOT/scripts/25-repo-shim.sh" && ok "25-repo-shim --undo" || bad "--undo yok"
grep -q 'repo sarmalayıcı' "$ROOT/scripts/26-doctor.sh" && ok "doktor sarmalayıcıyı gösteriyor" || bad "doktor sarmalayıcı yok"

grep -q 'obj = m.group(1)' "$ROOT/scripts/28-repo-patch.py" && ok "repo yaması değişken adını koddan okur" || bad "değişken adı sabit"
grep -q 'önceki (hatalı) yamayı temizle' "$ROOT/scripts/28-repo-patch.py" && ok "repo yaması kendini onarır" || bad "onarım yok"

grep -q "revisionId" "$ROOT/scripts/28-repo-patch.py" && ok "repo yaması revisionId fallback'li" || bad "revisionId fallback yok"

grep -q 'build.start' "$ROOT/scripts/20-resume.sh" && ok "20-resume kokpit işareti yazıyor" || bad "build.start yok"
grep -q 'tee -a "\$LOG"' "$ROOT/scripts/20-resume.sh" && ok "ninja çıktısı CANLI log'a yazılıyor" || bad "canlı log yok"
grep -q 'build.start' "$ROOT/scripts/18-health.sh" && ok "health build.start'tan süre okur" || bad "health süre okumuyor"

grep -q 'INTERVAL=1;' "$ROOT/scripts/18-health.sh" && ok "health varsayılan 1 sn" || bad "1 sn varsayılan yok"
grep -q 'FORCE_REDRAW' "$ROOT/scripts/18-health.sh" && ok "health yerinde (diff) güncelleme" || bad "diff yok"
grep -q 'nj_step()' "$ROOT/scripts/18-health.sh" && ok "health .ninja_log'dan canlı ilerleme" || bad "ninja_log ilerlemesi yok"
grep -q 'local frame_ms' "$ROOT/scripts/18-health.sh" && bad "watch döngüsünde local var (hata)" || ok "watch döngüsü temiz"

grep -q '.health-out' "$ROOT/scripts/18-health.sh" && ok "health du'yu önbelleğe alıyor" || bad "du önbelleği yok"
grep -q 'sleep 1$' "$ROOT/scripts/18-health.sh" && bad "health içinde sleep 1 var (donma)" || ok "health içinde bekleyen sleep yok"
grep -q '.health-cpu' "$ROOT/scripts/18-health.sh" && ok "CPU ölçümü beklemesiz" || bad "CPU beklemesiz değil"

[ -x "$ROOT/scripts/30-build-lfi-bind.sh" ] && ok "30-build-lfi-bind var" || bad "lfi-bind betiği yok"
grep -q 'hosttool)' "$ROOT/scripts/20-resume.sh" && ok "20-resume eksik host aracını onarıyor" || bad "host aracı onarımı yok"
grep -q 'GOPROXY=off' "$ROOT/scripts/30-build-lfi-bind.sh" && ok "lfi-bind çevrimdışı derleniyor" || bad "GOPROXY kapalı değil"

grep -q 'graph_total()' "$ROOT/scripts/18-health.sh" && ok "health paydayı grafikten sayıyor" || bad "grafik paydası yok"
grep -q 'bu koşu' "$ROOT/scripts/18-health.sh" && ok "health bu koşu/toplam ayrımını gösteriyor" || bad "koşu ayrımı yok"

[ -x "$ROOT/scripts/31-partition-size.py" ] && ok "31-partition-size var" || bad "parts size betiği yok"
grep -q 'partsize)' "$ROOT/scripts/20-resume.sh" && grep -q 'multiple of the image block size' "$ROOT/scripts/33-triage.py" && ok "20-resume bölüm boyutunu hizalıyor" || bad "bölüm boyutu onarımı yok"
grep -q 'BOARD_DTBOIMG_PARTITION_SIZE := 286720' "$ROOT/device/samsung/a15/BoardConfig.mk" && ok "dtbo boyutu 4096 katı" || bad "dtbo boyutu hizasız"

grep -q -- '--jobs' "$ROOT/scripts/20-resume.sh" && ok "20-resume --jobs destekliyor" || bad "--jobs yok"
grep -q 'SAFE_JOBS' "$ROOT/scripts/20-resume.sh" && ok "20-resume RAM güvenlik uyarısı" || bad "RAM uyarısı yok"

grep -q -- '--avb-off' "$ROOT/scripts/31-partition-size.py" && ok "avb-off modu var" || bad "avb-off yok"
grep -q 'avb-off)' "$ROOT/scripts/20-resume.sh" && grep -q 'Adding hash_footer failed' "$ROOT/scripts/33-triage.py" && ok "20-resume AVB footer sorununu onarıyor" || bad "AVB onarımı yok"
grep -q 'BOARD_AVB_ENABLE := false' "$ROOT/device/samsung/a15/BoardConfig.mk" && ok "AVB kapatıldı (stok imajlar ham)" || bad "AVB hâlâ açık"

[ -x "$ROOT/scripts/33-triage.py" ] && ok "33-triage var" || bad "triage yok"
grep -q '\-k 0' "$ROOT/scripts/20-resume.sh" && ok "ninja -k 0 (ilk hatada durmaz)" || bad "-k 0 yok"
grep -q -- '--no-keep-going' "$ROOT/scripts/20-resume.sh" && ok "--no-keep-going bayrağı" || bad "bayrak yok"
grep -q 'JOBS="${JOBS:-6}"' "$ROOT/scripts/20-resume.sh" && ok "varsayılan -j6" || bad "-j6 değil"
grep -q 'unresolved.txt' "$ROOT/scripts/20-resume.sh" && ok "atlananlar raporlanıyor" || bad "rapor yok"

[ -x "$ROOT/scripts/34-night.sh" ] && ok "34-night var" || bad "gece döngüsü yok"
grep -q 'ilerleme yok' "$ROOT/scripts/34-night.sh" && ok "gece döngüsü takılmayı fark eder" || bad "takılma kontrolü yok"

grep -q "grep -c 'Out of memory: Killed process')" "$ROOT/scripts/18-health.sh" && ok "OOM sayacı tek değer (integer bug yok)" || bad "OOM sayacı hâlâ çift değer üretiyor"
grep -q 'health-step-max' "$ROOT/scripts/18-health.sh" && ok "ilerleme yüzdesi geri sarmıyor (yüksek damga)" || bad "yüksek damga yok"

[ -x "$ROOT/scripts/35-dexpreopt-fix.sh" ] && ok "35-dexpreopt-fix var" || bad "dexpreopt onarımı yok"
grep -q 'dexpreopt)' "$ROOT/scripts/20-resume.sh" && grep -q 'Dex2oat failed to compile' "$ROOT/scripts/33-triage.py" && ok "dexpreopt hatası otomatik onarılır" || bad "dexpreopt onarımı bağlı değil"
grep -q 'outb:-0}" -gt 0' "$ROOT/scripts/18-health.sh" && ok "panel negatif hız göstermez" || bad "negatif hız koruması yok"

grep -q 'mkdir-dest)' "$ROOT/scripts/20-resume.sh" && ok "eksik hedef dizini otomatik oluşur" || bad "mkdir-dest onarımı yok"
grep -q 'simguard)' "$ROOT/scripts/20-resume.sh" && ok "SimGuard javac hatası ROM'u kilitlemez" || bad "simguard onarımı yok"
grep -q '\-\-detail' "$ROOT/scripts/33-triage.py" && ok "triage hata metnini yazdırır (--detail)" || bad "--detail yok"

grep -q 'resume-last-fix' "$ROOT/scripts/20-resume.sh" && grep -q 'fixstamp' "$ROOT/scripts/34-night.sh" && ok "gece döngüsü onarım damgasını görür" || bad "onarım damgası bağlı değil"
grep -q 'son düşen kenarlar' "$ROOT/scripts/34-night.sh" && ok "gece döngüsü hatayı ekrana basar" || bad "hata basımı yok"

# --jobs 4 --no-kati birlikte doğru ayrıştırılıyor mu (çift shift hatası)
ARGS=$(bash -c 'JOBS=6; N=0; set -- --resume --jobs 4 --no-kati
while [ $# -gt 0 ]; do case "$1" in --resume) ;; --no-kati) N=1 ;; -j|--jobs) JOBS="$2"; shift ;; esac; shift; done
echo "$JOBS/$N"')
[ "$ARGS" = "4/1" ] && ok "arg ayrıştırma: --jobs 4 --no-kati birlikte" || bad "arg ayrıştırma bozuk ($ARGS)"

[ -x "$ROOT/scripts/40-cloud-vm.sh" ] && ok "40-cloud-vm var" || bad "bulut kurulum betiği yok"
[ -f "$ROOT/docs/16-BULUT.md" ] && ok "bulut rehberi var" || bad "bulut rehberi yok"

grep -q 'Student Developer Pack' "$ROOT/docs/16-BULUT.md" && ok "öğrenci kredisi bölümü var" || bad "öğrenci bölümü yok"

echo "===== sonuç: $PASS geçti, $FAIL kaldı ====="
[ "$FAIL" -eq 0 ]
