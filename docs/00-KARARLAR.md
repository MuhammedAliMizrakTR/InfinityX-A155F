# 00 — Kararlar ve gerekçeleri

Bu belge, projenin **mimari kararlarını** ve her kararın *kanıtını* içerir.
Kararlar tartışmaya açıktır; ama gerekçesiz değiştirilmemelidir.

---

## 1. Cihaz kimliği: bu bir **Samsung Galaxy A15 4G (SM-A155F)**

Talepte "Infinex" geçiyor; `A155F` ise Samsung'un model kodudur.

| Kanıt | Kaynak |
|---|---|
| `MT6789` (Helio G99) blobs: `libmtkcam`, `lib3a.*`, `mt6789/*_IdxMgr.so` | `proprietary-files.txt` |
| Samsung'a özgü kütüphaneler: `lib_SamsungRec_07010.so`, `libsecaudioinfo.so`, `libsecril-client.so`, `libsecnativefeature.so` | aynı liste |
| `vendor/bin/hw/vendor.samsung.hardware.camera.provider@4.0-service_64` | aynı liste |
| `com.samsung.android.biometrics.{fingerprint,face}.signed.apex`, `com.samsung.android.camera.unihal.signed.apex` | aynı liste |
| Odin AP tar sözleşmesi (`boot.img`, `super.img`, `*-verified.img`, `meta-data/fota.zip`) | Drive'daki `AP_SM-A155F_*.audit.txt` |
| Cihaz yerleşimi: super 11.744.051.200 B, grup `main` 11.739.856.896 B | Drive: `a155f-super-metadata.json` (cihazdan lpdump) |

➡️ **Sonuç:** Hedef cihaz `a15` / `SM-A155F` / MT6789 / One UI 15
(`A155FXXS7CYG4`, kernel 5.10.226 GKI). Tüm isimlendirme buna göre yapıldı.

---

## 2. Strateji: **iki yol, tek çıktı (AP tar)**

| | Yol A — GSI (birincil) | Yol B — kaynak derlemesi (ikincil) |
|---|---|---|
| Girdi | Infinity-X **4.2 GSI** (Android 17, TrebleDroid tabanlı) + stok vendor | Infinity-X 17 kaynağı + `device/samsung/a15` |
| Süre | ~1 saat (indirme + paketleme) | 3-6 saat derleme + hata ayıklama |
| Risk | Düşük (bilinen GSI, bilinen vendor) | Yüksek (vendor HAL'lar Samsung'a özel) |
| Avantaj | Bugün flash edilebilir | Gerçek "unofficial ROM", OTA/overlay kontrolü |
| Dezavantaj | GSI kısıtları (Samsung servisleri yok) | Kamera/biyometri AOSP tarafında **çalışmaz** (bkz. §3) |

**Karar:** İlk build Yol A ile verilir (kullanıcının "ilk build'i bakasu'dan
vereceğiz" hedefiyle uyumlu; Drive'da bu hattın çalışan boru hattı var).
Yol B için cihaz ağacı bu repoda **tam** duruyor; Yol A oturunca Yol B'ye
geçilir ve aynı AP paketleyici kullanılır.

> Neden Yol B tek başına yeterli değil: cihazın vendor katmanı Samsung'un
> **kendi** HAL arayüzlerini kullanıyor (`vendor.samsung.hardware.camera.provider@4.0`,
> `vendor.samsung.hardware.biometrics.fingerprint@3.0`). AOSP/Infinity-X
> framework'ü `android.hardware.camera.provider` ve
> `android.hardware.biometrics.fingerprint` arar. Arayüz uyuşmazlığı
> kamera ve biyometriyi **kaynak derlemesinde de** kırar. Ayrıntı:
> `docs/05-SAMSUNG-KAMERA.md`.

---

## 3. Kamera: Samsung Camera uygulaması **v1'de yok**

Samsung Camera (`com.sec.android.app.camera`) One UI framework'üne
(SemCamera, `vendor.samsung.hardware.camera.provider@4.0`, `unihal` APEX,
Knox/DRM anahtarları) bağlıdır. APK'yı ROM'a kopyalamak çalışmaz — uygulama
açılışta framework sınıflarını bulamaz.

**Karar:**
- v1: kamera = **GCam/BSG portu + Aperture** (AOSP kamera).
- RAW: **HAL ilan ediyorsa** açılır; edilmiyorsa zorlanmaz (yalancı RAW,
  GCam'de siyah/bozuk kare üretir). Ölçüm: `scripts/camera-caps.sh`.
- İsteğe bağlı "Samsung Camera denemesi": `modules/samsung-camera-port/`
  (deneysel, desteklenmez, cihazı boot loop'a sokabilir → README'de uyarı var).
- Uzun vade: `tools/bridge/` altında kamera sağlayıcı köprüsü (M2).

Gerekçe ve kanıt tablosu: `docs/05-SAMSUNG-KAMERA.md`.

---

## 4. Recovery: **OrangeFox** (birincil) + Infinity-X recovery (ikincil)

| Seçenek | Durum | Karar |
|---|---|---|
| Infinity-X / AOSP recovery | ROM ile gelir, imza/OTA için iyi; zip flashlayamaz, şifreli `/data`'yı açamaz | ROM'un içinde kalır |
| **OrangeFox (TWRP 12.1 tabanlı ağaç mevcut)** | Samsung A15 için hazır ağaç var (`twrp-12.1`), MTP/backup/zip flash çalışır | **Birincil kurtarma** |
| fastbootd | `vendor_boot` içinde var ama Samsung bootloader'ı fastboot'u açmıyor | Yedek yol |

**Karar:** Kullanıcıya giden paket iki parçalı:
1. `AP_..._InfinityX_...tar` → ROM (Odin/AP).
2. `recovery_orangeFox_a15.tar` → Odin/AP (yalnız gerektiğinde).
Ayrıntı ve derleme adımları: `docs/06-RECOVERY.md`.

---

## 5. Bloblar: **2933 dosyanın tamamı** taşınır

- Liste, LineageOS `lineage-23.0` A155F ağacının listesiyle **birebir aynı**
  (3008 satır, 2933 blob; doğrulandı: `diff` temiz).
- `scripts/gen-vendor-makefiles.py` bu listeyi tam bir
  `PRODUCT_COPY_FILES` tablosuna çevirir → `vendor/samsung/a15/a15-vendor.mk`.
- `scripts/verify-blobs.py` stok imajlarla çapraz denetim yapar ve
  özellik bazında kapsam yüzdesi üretir (rapor: `docs/03-CROSSCHECK-RAPORU.md`).

Seçici taşıma **yapılmaz**: kamera/biyometri/IMS gibi zincirlerde tek eksik
`.so` servisi düşürür. Tamamı taşınıp, çalışmayanlar `docs/04` içinde
"doğrulandı/çalışmıyor" olarak işaretlenir.

---

## 6. Veri ve şifreleme: varsayılan **temiz kurulum**

One UI'nin `/data` şifreleme anahtarları (FBE + metadata) Infinity-X ile
uyuşmaz. `EXCLUDE_USERDATA=0` (userdata.img dahil) = temiz kurulum.
Veri koruma denemesi "data corrupt" ve rastgele crash üretir.

---

## 7. Paket formatı: **plain tar, md5 soneki yok, sha256 ayrı**

Drive'daki audit dosyası formatı korunuyor:
`boot → vendor_boot → dtbo → recovery → super → userdata → misc →
*-verified.img → vbmeta → pi_img → vbmeta_system → meta-data/fota.zip`.
Korumalı imajlar (`gz/tee/tzar/sspm/mcupm/scp/dpm/spmfw/pi_img`) **stok
AP'den aynen** alınır; bunlar bootloader imza doğrulamasından geçer,
yeniden üretilemez.

---

## 8. Dokunulmazlar (asla değiştirilmez)

1. `preloader` / `lk` / `bootloader` bölümleri — yanlış yazım = tuğla.
2. `md1img` (modem) — stok dışı modem = IMEI/şebeke kaybı.
3. `persist`, `nvdata`, `nvram`, `protect1/2`, `keystorage` — kalibrasyon/IMEI.
4. `pit` dosyası — bölüm tablosu.

Bu bölümlere **yalnız** stok `fac.zip` ile dönülür (`docs/10`).
