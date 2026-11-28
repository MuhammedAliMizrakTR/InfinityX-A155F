# camera bridge — `android.hardware.camera.provider` ↔ Samsung `provider@4.0`

Bu klasör **tasarım** içindir; kod henüz yok. Amaç: AOSP `CameraService`'in
kamerayı görebilmesi için standart bir sağlayıcı servisi yazmak.

## Problem özeti

```
AOSP CameraService
  arar:  android.hardware.camera.provider.ICameraProvider/internal/0   (AIDL)
         veya android.hardware.camera.provider@2.4::ICameraProvider   (HIDL)

Vendor sunar:
         vendor.samsung.hardware.camera.provider@4.0::ICameraProvider (Samsung AIDL/HIDL)
         vendor.samsung.hardware.camera.device@5.0
```

Arayüzler farklı → kamera "yok" görünür.

## Tasarım

```
frameworks/av CameraService
        │ AIDL ICameraProvider (stable V1)
        ▼
camprovider_bridge  (yeni servis, /vendor/bin/hw)
        │ Samsung IFace (vendor lib'leri doğrudan bağlanır:
        │  vendor.samsung.hardware.camera.provider@4.0.so)
        ▼
stok servis (dokunulmaz)
```

### Dosya planı

```
Android.bp
camprovider_bridge.xml          # VINTF ilanı (AIDL, internal/0)
src/main.cpp                    # servis kaydı, ICameraProvider
src/provider.cpp                # getCameraIdList / getCameraDevice
src/device.cpp                  # ICameraDevice: open/close, configureStreams
src/session.cpp                 # ICameraDeviceSession: processCaptureRequest
src/metadata.cpp                # Samsung <-> AOSP metadata çevirisi (EN ZOR)
src/buffer.cpp                  # gralloc/ION buffer köprüsü
sepolicy/                       # hal_camera_bridge domain
```

### Zorunlu bilgi (cihazdan toplanacak)

`scripts/camera-caps.sh` + `lshal --types=camera` çıktısı:

1. Samsung sağlayıcısının **tam** arayüz adı ve sürümü
2. `getCameraIdList()` sonucu (kaç fiziksel kamera, hangi ID'ler)
3. Samsung `CameraMetadata` anahtar uzayı (vendor tag'ler)
4. Stream konfigürasyonları (YUV/RAW/JPEG formatları, çözünürlükler)
5. Buffer kullanımı (gralloc usage bitleri)

Bunlar olmadan yazılan köprü tahmin üzerine kurulur.

### Aşamalar

| Aşama | Çıktı | Süre |
|---|---|---|
| C0 | Samsung sağlayıcısına bağlanıp kamera listesini okuyan CLI | 2-3 gün |
| C1 | `ICameraProvider` iskeleti + VINTF ilanı (`lshal` görür) | 1 hafta |
| C2 | `open()` + preview stream (YUV) → Aperture'da görüntü | 2-3 hafta |
| C3 | JPEG capture, 3A (AF/AE/AWB) | 2 hafta |
| C4 | RAW (varsa) → GCam | 1-2 hafta |
| C5 | Video/60fps/ön-arka eşzamanlı | 1-2 hafta |

### Neden bu, "APK kopyalamaktan" iyi?

Çünkü Samsung kamera *donanım* yığını (MTK isphal + Samsung 3A tuning)
vendor'da **duruyor** ve sağlam. Sorun yalnızca arayüz. Köprü yazıldığında
AOSP kamera uygulamaları bu kaliteyi kullanabilir.

### Referanslar

- `hardware/interfaces/camera/provider/aidl/`
- `frameworks/av/services/camera/libcameraservice/`
- LineageOS `hardware/samsung` (Samsung HAL sarmalayıcı örnekleri)
