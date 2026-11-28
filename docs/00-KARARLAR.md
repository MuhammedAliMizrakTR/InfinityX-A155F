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

## 2. Strateji: **kaynaktan derleme (GSI YOK)** — 2026-11-28 güncellemesi

| | Kaynak derlemesi (**tek yol**) | GSI |
|---|---|---|
| Girdi | Infinity-X **17 kaynağı** + `device/samsung/a15` + kernel | hazır GSI imajı |
| Nerede | **bulut** (Hetzner/Colab/GHA) — `docs/11-CLOUD-BUILD.md` | aynı |
| Durum | **karar: birincil ve tek ROM yolu** | **ROM olarak kullanılmaz**; yalnız teşhis |
| Neden | Gerçek Infinity-X deneyimi, OTA/overlay kontrolü, kernel bizim | Vendor'a bağımlı, kısıtlı |

**Karar (2026-11-28):** ROM **kesinlikle kaynaktan** derlenir; GSI yolu ROM
üretmek için kullanılmaz. Drive'daki GSI imajı yalnızca *kıyas/teşhis*
amaçlı saklanır (hangi özelliğin vendor'dan mı ROM'dan mı geldiğini anlamak).

**Kullanıcı ölçümü (GSI üzerinde, 2026-11-28):** SIM hattı ve **parmak izi
çalışıyor**, kamera çalışmıyor. Bu iki sonuç:
1. RIL ve biyometri için AOSP'nin vendor HAL'e **ulaşabildiğini** kanıtlar
   (`docs/04` §0'daki ❗ riskleri düşürür; SIM hattı görünüyor ⇒ radyo hattı
   ayakta).
2. Kameranın çalışmaması, `android.hardware.camera.provider` arayüzünün
   vendor'da **olmadığını** doğrular → köprü şart (`tools/bridge/camera/`).

---

## 3. Kamera: **çalışacak** (köprü) — Samsung Camera APK'sı ROM'a girmez

Samsung Camera (`com.sec.android.app.camera`) One UI framework'üne
(SemCamera, `vendor.samsung.hardware.camera.provider@4.0`, `unihal` APEX,
Knox/DRM anahtarları) bağlıdır. APK'yı ROM'a kopyalamak çalışmaz — uygulama
açılışta framework sınıflarını bulamaz.

**Karar (2026-11-28): kamera zorunlu, köprü zorunlu.**
- Ölçüm: GSI'da kamera **çalışmadı** → `android.hardware.camera.provider`
  arayüzü vendor'da yok. Köprü olmadan kaynak derlemede de çalışmaz.
- İlk adım: `tools/bridge/camera/probe.sh --open` + `analyze.py` (C0).
- Köprü aşamaları C1→C5: `docs/05` §4-5.
- RAW: köprü metadata çevirisini biz yaptığımız için HAL'in RAW desteği
  ilan edilir; HAL üretmiyorsa **yalan söylenmez** (DNG kanıtı şart).
- Samsung Camera APK'sı ROM'a **gömülmez** (One UI framework'ü); yalnızca
  `modules/samsung-camera-port/` altında deneysel modül olarak durur.
- Kamera *kalitesi* hedefi: MTK 3A/HDR kütüphaneleri vendor'da; köprü bunları
  AOSP camera2 akışına bağlar.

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

## 4b. Bulut derleme: **PC'de kurulum yok**

ROM, bulut sunucuda derlenir (`cloud/`, `docs/11`). Gerekçe: AOSP 17 için
250-400 GB disk + 32 GB RAM gerekir; kullanıcı makinesinde kurulum yapılmaz.
Çıktı Drive'a otomatik yüklenir, sunucu iş bitince silinir.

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
