# 05 — Samsung Camera + RAW/GCam: fizibilite raporu

> **Durum (2026-11-28):** Kamera **olmazsa olmaz**. Bu belge artık bir
> "fizibilite" değil, **yapılacak iş listesi**dir.
>
> Ölçüm: GSI üzerinde SIM + parmak izi çalıştı, **kamera çalışmadı** →
> `android.hardware.camera.provider` arayüzü vendor'da yok, köprü **şart**.
>
> İki ayrı iş var; karıştırılmasın:
> 1. **Kamera çalışsın** → `tools/bridge/camera/` köprüsü (C0→C5). Bu, ROM'un
>    kendi işi ve yapılacak.
> 2. **Samsung Camera APK'sı** → One UI framework'ü olmadan çalışmaz, bu
>    yüzden ROM'a gömülmez. Kamera *kalitesi* köprüyle gelir, APK ile değil.
>
> RAW: köprü metadata çevirisini biz yaptığımız için, Samsung HAL'i RAW
> üretiyorsa **köprüde ilan edilir** ve GCam DNG alır.

---

## 1. Kanıt: bu cihazın kamera yığını Samsung'a özel

`proprietary-files.txt` içindeki kamera zinciri (807 dosya):

```
vendor/bin/hw/vendor.samsung.hardware.camera.provider@4.0-service_64
vendor/lib64/vendor.samsung.hardware.camera.provider@4.0.so
vendor/lib64/vendor.samsung.hardware.camera.provider@4.0-legacy.so
vendor/lib64/vendor.samsung.hardware.camera.device@5.0-impl.so
vendor/lib64/hw/camera.unihal.default.so
vendor/apex/com.samsung.android.camera.unihal.signed.apex
vendor/etc/vintf/manifest/manifest_cameraprovider.xml
vendor/lib64/hw/vendor.mediatek.hardware.camera.atms@1.0-impl.so
system_ext/lib64/vendor.mediatek.hardware.camera.isphal@1.0.so
vendor/lib/mt6789/libmtkcam_metadata.so  (+ 800+ MTK kamera .so)
```

Kritik nokta: **`android.hardware.camera.provider@2.x` / `android.hardware.camera.provider`
AIDL servisi listede YOK.** AOSP `CameraService`, HAL'i yalnızca bu iki
arayüzden bulur. Vendor yalnızca `vendor.samsung.hardware.camera.provider@4.0`
sunuyor → AOSP/Infinity-X framework'ü kamerayı **hiç görmez**.

## 2. Samsung Camera APK'sı neden taşınamaz

| Bağımlılık | Ne demek |
|---|---|
| `com.sec.android.app.camera` → `SemCamera*`, `SecCamera*` framework sınıfları | One UI `framework.jar`'ında; AOSP'de yok → `NoClassDefFoundError` |
| Samsung `CameraService` uzantıları (`vendor.samsung.hardware.camera.device@5.0`) | AOSP `CameraService` bu arayüzü tanımaz |
| `unihal` APEX (Samsung imzalı) | Kendi anahtarıyla doğrulanır; AOSP vendor'unda güven zinciri farklı |
| Knox / DRM / Secure Camera anahtarları | Şifreleme anahtarları donanım anahtarına bağlı |
| One UI izinleri, `SecIms`, `SmartThings` servisleri | Uygulama açılışta servis arar, bulamaz |

➡️ Pratik sonuç: APK'yı `/system/priv-app`'e kopyalamak **boot loop veya
anında çökme** üretir. Denenmiş ve bilinen bir başarısızlık kalıbıdır.

## 3. RAW / Camera2 API (GCam için)

Camera2'de RAW yeteneği, HAL'in statik metadata'sındaki
`android.request.availableCapabilities` içinde **RAW (3)** bitiyle ilan edilir.
Bu bit yoksa:

- Hiçbir property, hiçbir Java/LSPosed yaması **gerçek** RAW üretemez.
- Metadata'yı yalan söyleyerek RAW eklemek, GCam'de siyah/yeşil/bozuk kare üretir.

**Ölçüm (tek doğru yol):**
```bash
bash scripts/camera-caps.sh
# içinde: adb shell dumpsys media.camera
#   android.request.availableCapabilities: [0, 1, 3, ...]  -> 3 varsa RAW VAR
#   info.device.version: 3.x -> FULL/LIMITED HAL3, 2.x -> eski
```

Üç olası sonuç ve yapılacak:

| Ölçüm | Anlam | Aksiyon |
|---|---|---|
| RAW (3) ilan edilmiş | HAL destekliyor | GCam/BSG'de RAW açılır; test fotoğrafı DNG olarak doğrulanır |
| RAW yok, HAL3 var | HAL kısıtlı | RAW **yok**; GCam'in HDR+/NightMode'u (RAW'sız) kullanılır |
| Kamera hiç görünmüyor | Provider köprüsü yok | §5'teki köprü projesi şart |

`props/props.mk` içindeki `persist.vendor.camera.raw.enable=1` bir **deneme**
bayrağıdır; MTK HAL'lerinin bir kısmı bu property'yi okur, çoğu okumaz.
Bu yüzden "RAW açıldı" raporu **yalnızca** DNG çıktısıyla verilir.

## 4. Karar: kamera **çalışacak** — sıra

| # | İş | Çıktı | Durum |
|---|---|---|---|
| 1 | `probe.sh --open` + `analyze.py` | hangi arayüz, kaç kamera, RAW var mı | ⏳ cihaz verisi bekliyor |
| 2 | `analyze.py` planı `write-bridge` derse C1: `camprobe` | Samsung sağlayıcısından kamera listesi | sırada |
| 3 | C2: `ICameraProvider` + VINTF | `lshal`/`dumpsys media.camera` köprüyü görür | sırada |
| 4 | C3: preview (YUV) | Aperture'da canlı görüntü | sırada |
| 5 | C4: JPEG + 3A | fotoğraf | sırada |
| 6 | C4b: **RAW** (HAL destekliyorsa) | DNG | sırada |
| 7 | C5: video | 1080p30 | sırada |

Uygulama tarafı: **Aperture** sistem kamerası; GCam/BSG kullanıcı tarafından
kurulur (RAW varsa `Camera2 API` seviyesi FULL/LIMITED olur).

Samsung Camera APK'sı: **yalnızca opsiyonel, deneysel Magisk modülü**
(`modules/samsung-camera-port/`, uyarılı, desteklenmez). Kamera *deneyimi*
değil, kamera *kalitesi* hedeflenir — bunun yolu köprü.

## 5. Köprü projesi (M2) — gerçekçi plan

Amaç: `android.hardware.camera.provider` AIDL servisi yazıp, içinde
`vendor.samsung.hardware.camera.provider@4.0`'ı çağırmak.

```
AOSP CameraService
      │  (AIDL, android.hardware.camera.provider.ICameraProvider/internal/0)
      ▼
[camera_provider_bridge]  ← bizim yazacağımız ~2-4k satır C++ servis
      │  (HIDL/AIDL, vendor.samsung.hardware.camera.provider@4.0)
      ▼
vendor.samsung.hardware.camera.provider@4.0-service_64 (stok, dokunulmaz)
      │
      ▼
MTK isphal / libmtkcam (stok)
```

Adımlar:
1. `lshal`/`service list` ile Samsung sağlayıcısının ayakta olduğunu doğrula.
2. Samsung AIDL/HIDL arayüz tanımlarını (`vendor.samsung.hardware.camera.*`)
   stub olarak üret (`.so` içindeki stable AIDL tanımları).
3. `ICameraProvider` + `ICameraDevice` + `ICameraDeviceSession` eşlemesini yaz
   (capture request → Samsung request; metadata çevirisi en zor kısım).
4. `vendor/etc/vintf/manifest.xml`'e AIDL servis ilanı ekle.
5. SELinux politikası: `hal_camera_default` yerine kendi domainin.

Tahmini efor: 3-6 hafta, 1 deneyimli C++/HAL geliştirici. Risk: yüksek
(metadata uyumsuzluğu, buffer akışı). Bu yüzden v1'i bloke etmez.

## 6. Alternatifler (karşılaştırma)

| Seçenek | Çalışır mı | Efor | Karar |
|---|---|---|---|
| Samsung Camera APK'sını gömmek | ❌ | — | Reddedildi (kanıtlı) |
| One UI tabanlı ROM + Infinity-X teması | ✅ | Orta | Yedek plan (One UI debloat) |
| GSI + Aperture/GCam | ⚠️ (HAL görünürse) | Düşük | **v1** |
| Kamera köprüsü (M2) | ✅ (teorik) | Yüksek | Yol haritası |
| Kamera uygulamasını kerneldan sürme (MIPI) | ❌ | Aşırı | Reddedildi |

## 7. Kullanıcıya söylenmesi gereken tek cümle

> "Samsung Camera uygulaması, One UI çekirdeği olmadan çalışmaz; bu yüzden
> ROM'da GCam/Aperture var. RAW, cihazın HAL'i ilan ediyorsa açılır —
> ölçüm komutu hazır. Samsung kamera *kalitesini* hedefliyorsak doğru iş
> kamera köprüsüdür, APK kopyalamak değil."
