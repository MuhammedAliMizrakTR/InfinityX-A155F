# 02 — Stok ROM'dan blob çıkarma (uçtan uca)

Girdi: `SAMFW.COM_SM-A155F_XSG_A155FXXS7CYG4_fac.zip`
(6.904.157.493 B, md5 `bea1131d9bddabc5630411a982059b57` — Drive'daki üç kopyada aynı)

## 0. Özet akış

```
fac.zip
 ├─ BL_*.tar.md5   -> bootloader (DOKUNMA)
 ├─ AP_*.tar.md5   -> boot/vendor_boot/dtbo/recovery/super/vbmeta + korumalı imajlar
 ├─ CP_*.tar.md5   -> modem (md1img) — DOKUNMA
 ├─ CSC_*.tar.md5  -> bölge/ürün (DOKUNMA)
 └─ HOME_CSC_*.tar.md5

AP tar
 └─ super.img.lz4   -> simg2img -> lpdump / lpunpack
      ├─ system.img        -> ROM ile DEĞİŞECEK (blob'ları buradan da alınır)
      ├─ vendor.img        -> AYNEN korunur (blob'ların %97'si)
      ├─ odm.img           -> AYNEN korunur
      ├─ product.img       -> AYNEN korunur
      ├─ system_ext.img    -> AYNEN korunur (47 blob)
      └─ vendor_dlkm.img   -> AYNEN korunur (kernel modülleri)
```

## 1. Aç ve AP'yi bul

```bash
bash scripts/02-unpack-stock.sh
# veya elle:
unzip -o SAMFW.COM_SM-A155F_XSG_A155FXXS7CYG4_fac.zip -d stock/zip
cd stock/zip && md5sum -c AP_*.tar.md5      # uzun sürer, bir kez yap
```

## 2. AP üyelerini çıkar

```bash
tar -xf AP_A155FXXS7CYG4_..._OS15.tar.md5
lz4 -d super.img.lz4 super.img
lz4 -d boot.img.lz4 boot.img
lz4 -d vendor_boot.img.lz4 vendor_boot.img
```

`tar -tf` çıktısı şu üyeleri göstermeli (Odin sözleşmesi; **stok AP'de hepsi
`.lz4` sıkıştırmalı** — 2026-11-28'de doğrulandı):

```
boot.img.lz4  vendor_boot.img.lz4  dtbo.img.lz4  recovery.img.lz4  super.img.lz4
userdata.img.lz4  misc.bin.lz4
spmfw-verified.img  dpm-verified.img  scp-verified.img  sspm-verified.img
mcupm-verified.img  gz-verified.img   tee-verified.img  tzar.img
pi_img-verified.img vbmeta.img       vbmeta_system.img
meta-data/fota.zip
```

## 3. super'ı parçala

```bash
simg2img super.img super.raw.img         # sparse ise
lpdump super.raw.img | tee super-lpdump.txt
mkdir parts && lpunpack super.raw.img parts/
ls -la parts/
```

Beklenen (cihazdan okunan gerçek değerler):

| Bölüm | Boyut (B) | Not |
|---|---:|---|
| super (blok cihazı) | 11.744.051.200 | `--device super:` |
| grup `main` (max) | 11.739.856.896 | `--group main:` |
| system | 5.769.207.808 | ROM/GSI ile değişir |
| vendor | 1.184.497.664 | korunur |
| product | 1.837.219.840 | korunur |
| system_ext | 525.639.680 | korunur |
| vendor_dlkm | 36.745.216 | korunur |
| odm | 1.650.688 | korunur |

## 4. Mount et ve blob'ları çıkar

```bash
sudo mkdir -p .work/stock/mnt/{system,vendor,odm,product,system_ext,vendor_dlkm}
for p in system vendor odm product system_ext vendor_dlkm; do
  sudo mount -o ro,loop .work/stock/parts/$p.img .work/stock/mnt/$p
done

# TÜM blob'lar (2933 dosya) — listeye göre
sudo -E bash scripts/03-extract-blobs.sh

# sadece kamera zinciri
sudo -E bash scripts/03-extract-blobs.sh --section Camera

# sadece rapor (kopyalamadan)
bash scripts/03-extract-blobs.sh --dry-run
```

Çıktı düzeni:

```
vendor/samsung/a15/proprietary/vendor/lib64/libmtkcam_metadata.so
vendor/samsung/a15/proprietary/vendor/bin/hw/vendor.samsung.hardware.camera.provider@4.0-service_64
vendor/samsung/a15/proprietary/vendor/apex/com.samsung.android.camera.unihal.signed.apex
...
```

Script sonunda `gen-vendor-makefiles.py` otomatik çalışır ve
`vendor/samsung/a15/a15-vendor.mk` **tam** olarak yeniden üretilir.

## 5. Çapraz denetim

```bash
python3 scripts/verify-blobs.py \
  --stock .work/stock/mnt \
  --list  vendor/samsung/a15/proprietary-files.txt \
  --report .work/reports/blob-coverage.md
```

Rapor özellik bazında kapsam verir (kamera, parmak izi, yüz, IMS, RIL,
BT, Wi-Fi, GNSS, NFC, ses, ekran, DRM) ve eksik dosyaları bölüm bölüm listeler.
`docs/03-CROSSCHECK-RAPORU.md` bu raporun yorumudur.

## 6. Nelere dokunulmaz

| Bölüm | Neden |
|---|---|
| `preloader`, `lk`, `bootloader` | yanlış yazım = tuğla; sadece stok BL ile dönülür |
| `md1img` (CP) | IMEI/şebeke; stok dışı modem = kalıcı hasar riski |
| `persist`, `nvram`, `nvdata`, `protect1/2` | kalibrasyon, IMEI, sensör fabrika verisi |
| `keystorage`, `efs` | Knox/DRM anahtarları |
| `pit` | bölüm tablosu |

## 7. Doğruluk kontrol listesi

- [ ] `lpdump` çıktısındaki `super` boyutu **11.744.051.200**
- [ ] `lpunpack` 6 bölüm üretti
- [ ] `03-extract-blobs.sh` "eksik: 0" dedi
- [ ] `a15-vendor.mk` içinde `PRODUCT_COPY_FILES` sayısı **2933**
- [ ] `verify-blobs.py` kamera kapsamı **%100**

## Kapsam — ROM'a giren Samsung proprietary (2933 dosya)

| Kategori | Sayı | Not |
|---|---|---|
| SIM / telephony / RIL | 37 | `rild`, `libmtk-ril.so`, `libsec-ril.so`; ayrıca `SimGuard` (privapp) |
| Kamera | 596 | MTK isphal/atms/unihal, `camera.device@3.2/3.3-impl`, `libcameracustom`, arcsoft (MFNR/beauty/face/hand) |
| Ses / codec | 357 | audio HAL, codec2 |
| Sensör | 39 | sensors multihal |
| VINTF manifest | 56 | 47 → `DEVICE_MANIFEST_FILE`, 9 → `ODM_MANIFEST_FILES` |
| APK | 3 | TetheringResOverlay → `apks.mk` (BUILD_PREBUILT, PRESIGNED) |
| Kopya (diğer) | 2874 | wifi/BT, NFC, thermal, power, display, keymaster… |
| Kernel | 3 imaj | bakasu tar → `boot.img`, `dtbo.img`, `vendor_boot.img` (MTK modülleri vendor ramdisk'te) |

Dağıtım yolu: `vendor/samsung/a15/proprietary/` → `PRODUCT_COPY_FILES`
(+ vintf/apk için özel değişkenler) → `super.img` içindeki `vendor`/`odm`/`system_ext`.

**Bilinen risk:** `vendor_dlkm`/`odm_dlkm` blob listesinde yok; kernel modülleri
`vendor_boot.img` ramdisk'inden gelir. İlk açılışta donanım (kamera/wifi/touch)
çalışmazsa: `dmesg | grep -i "module.*not found"` ve `ls /vendor/lib/modules`.
