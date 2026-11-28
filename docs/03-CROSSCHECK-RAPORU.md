# 03 — `proprietary-files.txt` çapraz denetim raporu

Denetlenen dosya: ekteki `proprietary-files.txt` (3008 satır)
Karşılaştırma: LineageOS A155F `lineage-23.0` ağacının listesi
(`MTKMainline/android_device_samsung_a15`)

## 1. Sonuç: **liste birebir aynı ve kullanılabilir**

```
$ diff proprietary-files.txt lineage-23.0/proprietary-files.txt
# çıktı yok  ->  IDENTICAL
```

- Toplam **2933 blob** (35 başlık satırı, 40 boş satır).
- `-` (fixup/kaldır) satırı yok → kaynaktan silinecek dosya yok.
- Yani liste, bu cihazda **çalıştığı bilinen** bir ağacın listesi; uydurma
  ya da eksik bir döküm değil.

**Karar:** listenin tamamı taşınır (seçici taşıma yok). Gerekçe:
kamera/biometri/IMS zincirlerinde tek eksik `.so` servisi düşürür.

## 2. Bölüm dağılımı

| Bölüm | Adet | Bölüm | Adet |
|---|---:|---|---:|
| Camera | 943 | Power | 23 |
| Miscellaneous | 1255 | DRM | 18 |
| Display | 151 | GNSS configs | 18 |
| Audio calibration | 125 | Fingerprint | 16 |
| Media | 81 | Thermal configs | 9 |
| Audio | 70 | Security | 9 |
| Audio (FX modules) | 36 | Sensors | 9 |
| Audio configs | 30 | Health | 7 |
| Bluetooth (A2DP) | 24 | Neural networks | 7 |
| Bluetooth | 12 | Gatekeeper | 6 |
| GNSS | 3 | NFC | 5 |
| NFC configs | 3 | Radio (IMS) | 5 |
| Radio | 11 | Soundtrigger | 5 |
| Wi-Fi | 16 | USB | 3 |
| Wi-Fi configs | 4 | CAS / Dumpstate | 6 |
| Vibrator | 2 | RenderScript | 2 |
| Local time | 2 | Media configs | 10 |

*(Tam liste: `scripts/verify-blobs.py` çıktısı, `--report`)*

## 3. Hedef bölüm dağılımı (üretilen makefile'dan)

| Hedef | Blob | Ne giriyor |
|---|---:|---|
| `vendor/` | 2841 | HAL servisleri, MTK kamera/audio/graphics, modem arayüzleri, vendor APEX'leri |
| `system_ext/` | 47 | MTK camera isphal, system_ext servisleri, izin dosyaları |
| `system/` | 36 | `libmpbase.so`, `libarcsoft_photoeditor.arcsoft.so`, audio effects, mediacodec policy |
| `odm/` | 9 | ODM prop/servis dosyaları |

## 4. Özellik kapsamı (liste içinde ne kadar var?)

Sayılar `scripts/verify-blobs.py` çıktısıdır (yol adı eşleşmesi).

| Özellik | Eşleşen dosya | Durum |
|---|---:|---|
| Kamera (HAL + MTK türevleri) | 807 | Tam |
| Ses | 311 | Tam |
| Yüz tarama (SecureBiometric) | 106 | Tam (`com.samsung.android.biometrics.face.signed.apex` dahil) |
| Ekran / GPU | 64 | Tam |
| RIL / modem | 55 | Tam (arayüz adı sorunu ayrı — `docs/04` §0) |
| Wi-Fi | 53 | Tam |
| Bluetooth | 52 | Tam |
| GNSS | 43 | Tam |
| IMS / VoLTE | 38 | **Kısmen** — IMS APK'sı /system'de (bkz. `docs/04` §2) |
| DRM | 24 | Tam (Widevine + keyprov) |
| NFC | 22 | Tam |
| Parmak izi | 13 | Tam (`...fingerprint@3.0-service`, APEX) |

## 5. Listenin **taşıyamadığı** şeyler (önemli)

| Eksik | Nerede | Sonuç |
|---|---|---|
| `system/priv-app/SamsungCamera/…` | system | Samsung Camera uygulaması vendor listesinde **yok**; /system'de yaşar → ROM değişince kaybolur (bkz. `docs/05`) |
| `org.codeaurora.ims` / MtkIms APK'ları | system / product | AOSP ROM kendi IMS uygulamasını getirir; **MTK IMS servis bağlantısı** ayrı iş (bkz. `docs/04` §2) |
| `vendor/etc/vintf/manifest.xml` | vendor | Listede **yok**; cihaz ağacı kendi `manifest.xml`'ini sağlıyor (`DEVICE_MANIFEST_FILE`) — doğru yaklaşım |
| Kernel (`boot.img`, `vendor_boot.img`) | ayrı bölüm | Imajlar stok AP'den/Drive'dan geliyor |
| `preloader`, `md1img`, `pit` | ayrı bölümler | **Asla** ROM paketine girmez |
| `super.img` içindeki `system` | lp bölümü | ROM/GSI ile değiştirilir, blob'ları yukarıdaki listeden alınır |

## 6. Kritik tek tek dosyalar (boot/kamera/biometri kilitleri)

```
vendor/bin/hw/vendor.samsung.hardware.camera.provider@4.0-service_64
vendor/lib64/vendor.samsung.hardware.camera.provider@4.0.so
vendor/lib64/vendor.samsung.hardware.camera.device@5.0-impl.so
vendor/lib64/hw/camera.unihal.default.so
vendor/apex/com.samsung.android.camera.unihal.signed.apex
vendor/etc/vintf/manifest/manifest_cameraprovider.xml
vendor/lib64/vendor.mediatek.hardware.camera.atms@1.0-impl.so
vendor/bin/hw/vendor.samsung.hardware.biometrics.fingerprint@3.0-service
vendor/apex/com.samsung.android.biometrics.fingerprint.signed.apex
vendor/apex/com.samsung.android.biometrics.face.signed.apex
vendor/bin/hw/vendor.samsung.hardware.tlc.kg-service
vendor/lib64/libsecril-client.so
```

> Bu dosyalar **var olmalarına rağmen** AOSP framework'ünün aradığı
> `android.hardware.camera.provider` / `android.hardware.biometrics.fingerprint`
> arayüzlerini sağlamaz (arayüz adları `vendor.samsung.*`). Yani
> "kamera çalışır" varsayımı yalnızca ölçümle doğrulanabilir:
> `scripts/camera-caps.sh`.

## 7. Denetimi yeniden üretmek

```bash
# 1) liste ile stok imajları karşılaştır
python3 scripts/verify-blobs.py --stock .work/stock/mnt \
    --report .work/reports/blob-coverage.md

# 2) makefile üretimini doğrula (2933 satır olmalı)
python3 scripts/gen-vendor-makefiles.py --out vendor/samsung/a15
grep -c 'PRODUCT_COPY_FILES\|^    vendor/samsung/a15/proprietary' \
    vendor/samsung/a15/a15-vendor.mk
```

## 8. Karar

1. Liste **değiştirilmeden** kabul edilir; kaynağı belgelenir (lyntaxqq / mee11).
2. Tüm blob'lar `PRODUCT_COPY_FILES` ile taşınır → `a15-vendor.mk` (2933 giriş).
3. `verify-blobs.py` her derleme öncesi çalışır; "eksik 0" olmadan build alınmaz.
4. Kapsam dışı (system APK'ları, kernel, imzalı firmware) ayrı yollarla ele alınır.
