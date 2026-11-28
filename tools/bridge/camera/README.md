# camera bridge — kamera "olmazsa olmaz" işinin merkezi

Durum: **C0 hazırlığı** (veri toplama). Kod iskeleti + taslak dosyalar burada.

| Dosya | Ne |
|---|---|
| `probe.sh` | Cihazdan **tüm** kamera verisini toplar (servisler, VINTF, dumpsys, APEX, binary strings, logcat) |
| `analyze.py` | Probe çıktısını yorumlar → `bridge-config.json` + `ANALYSIS.md` + **plan** |
| `Android.bp.sketch` | Köprü servisinin derleme tanımı (taslak) |
| `manifest_camera_bridge.xml.sketch` | VINTF ilanı (AIDL `ICameraProvider/internal/0`) |
| `camprovider_bridge.rc.sketch` | init servisi |
| `sepolicy/camera_bridge.te.txt` | SELinux taslağı |
| `src/probe_main.cpp` | Cihaz içi probe (C0) — vendor'a `camprobe` olarak kurulur |

## İlk komut (cihaz bağlıyken)

```bash
bash tools/bridge/camera/probe.sh --open      # kamera aç + log topla
python3 tools/bridge/camera/analyze.py .work/reports/camera-probe-*
```

`analyze.py` üç plandan birini seçer:

| Plan | Anlam | Sonraki iş |
|---|---|---|
| `no-bridge-needed` | AOSP kamerayı görüyor | RAW ilanı + GCam yapılandırması (C4) |
| `select-standard-provider` | Standart provider var ama bağlanmıyor | `logcat`/SELinux/APEX incelemesi (1-2 gün) |
| `write-bridge` | Yalnız Samsung sağlayıcısı var | C1→C5 köprü projesi |
| `collect-more` | Probe eksik | `lshal`, `service list` doğrula |

## Neden bu?

AOSP `CameraService` yalnız şu iki arayüzü arar:

```
android.hardware.camera.provider.ICameraProvider/internal/0     (AIDL)
android.hardware.camera.provider@2.4::ICameraProvider            (HIDL)
```

Vendor'da (blob listesinden):

```
vendor.samsung.hardware.camera.provider@4.0-service_64
vendor.samsung.hardware.camera.device@5.0-impl.so
vendor/lib64/hw/camera.unihal.default.so
vendor/apex/com.samsung.android.camera.unihal.signed.apex
```

Arayüzler farklı → kamera görünmez. Köprü, aradaki çevirici.

## Aşamalar ve çıktılar

| Aşama | Çıktı | Süre | Bloke eden |
|---|---|---|---|
| **C0** | `probe` verisi + `bridge-config.json` | 1 gün | cihaz erişimi |
| **C1** | `camprobe` (vendor aracı) Samsung sağlayıcısına bağlanıp kamera listesini yazdırır | 2-3 gün | C0 |
| **C2** | `ICameraProvider` iskeleti + VINTF; `lshal`/`dumpsys` köprüyü görür | 1 hafta | C1 |
| **C3** | `open()` + YUV preview → Aperture'da canlı görüntü | 2-3 hafta | C2 |
| **C4** | JPEG capture + 3A (AF/AE/AWB) + **RAW** | 2 hafta | C3 |
| **C5** | Video, ön/arka eşzamanlı, 60 fps | 1-2 hafta | C4 |

## RAW/Camera2 aktivasyonu — net kural

1. RAW, `android.request.availableCapabilities` içindeki **RAW (3)** bitidir.
2. Bu bit **HAL'in static metadata'sından** gelir; framework'te "aç" düğmesi yok.
3. Köprü yazılınca metadata çevirisi bizim elimizde olur:
   Samsung metadata'sında RAW varsa → köprüde ilan edilir → GCam DNG alır.
   Yoksa → **yalan söylenmez**; GCam'in RAW'sız modları kullanılır.
4. `props/props.mk` içindeki `persist.vendor.camera.raw.enable=1` yalnızca
   deneme bayrağıdır; başarı **DNG dosyası** ile kanıtlanır.

## Probe verisi olmadan yazılan köprü

Tahmin üzerine kurulur ve çalışmaz. Bu yüzden C0, projenin **ilk** adımı:
`probe.sh` çıktısını Drive'a yükleyin, `analyze.py` planı söylesin.
