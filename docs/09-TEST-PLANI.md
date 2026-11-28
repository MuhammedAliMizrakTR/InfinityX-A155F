# 09 — Cihaz üstü test planı (kabul kriterleri)

Her satır: **ne**, **nasıl**, **geçme kriteri**. Otomatik kısım:
`bash scripts/06-device-check.sh --full`.

## 0. Açılış

| Test | Komut | Geçme |
|---|---|---|
| Boot tamamlandı | `adb shell getprop sys.boot_completed` | `1` |
| Doğru ürün | `getprop ro.product.device` | `a15` |
| Sürüm | `getprop ro.infinity.version` | `4.2` |
| SELinux | `getenforce` | `Enforcing` |
| Kernel | `uname -r` | `5.10.226-*` |

## 1. Telefon / SIM / VoLTE  ← en kritik

| Test | Komut | Geçme |
|---|---|---|
| SIM algılandı | `getprop gsm.sim.state` | `READY` |
| Şebeke kaydı | `dumpsys telephony.registry \| grep mServiceState` | `IN_SERVICE` |
| Arama | manuel arama | ses her iki yön |
| SMS/MMS | manuel | gönder/al |
| Mobil veri | manuel | hız testi çalışır |
| VoLTE | `dumpsys ims \| grep -i volte` | `available` (op. destekliyorsa) |
| **6 saat soak** | `bash tools/soak-sim.sh 6` | düşme yok, ya da SimGuard döngüsü ile döndü |

> VoLTE/RIL çalışmıyorsa: `dumpsys telephony.registry` + `logcat -b radio`
> çıktısını sakla. Bu, radyo köprüsü işinin girdisi olur (`docs/04` §0).

## 2. Kamera

| Test | Komut | Geçme |
|---|---|---|
| **Probe** | `bash tools/bridge/camera/probe.sh --open` | veri toplandı |
| **Analiz** | `python3 tools/bridge/camera/analyze.py <dir>` | plan belirlendi |
| HAL görünür | `dumpsys media.camera \| grep 'Device [0-9]'` | ≥ 1 cihaz |
| Kamera açılışı | Aperture | önizleme 30 sn akıcı |
| Fotoğraf | Aperture | 12 MP, bozulma yok |
| Video | Aperture | 1080p30, ses var |
| RAW | `dumpsys media.camera \| grep -c RAW` | >0 ise DNG testi |
| GCam | BSG kurulumu | açılıyor + fotoğraf |

## 3. Biyometri

| Test | Komut | Geçme |
|---|---|---|
| HAL ayakta | `lshal \| grep -i biometrics` | servis listelenir |
| Parmak izi kaydı | Ayarlar | 5/5 denemede açılır |
| Yüz | Ayarlar | kayıt + kilit açma |
| Yanlış parmak | 10 deneme | %0 kabul |

*(Köprü yoksa bu bölüm "bilinçli olarak desteklenmiyor" diye işaretlenir.)*

## 4. Bağlantı

| Test | Komut | Geçme |
|---|---|---|
| Wi-Fi 2.4 GHz | manuel | bağlanır, ping |
| Wi-Fi 5 GHz | manuel | bağlanır |
| Hotspot | manuel | istemci internet alır |
| BT eşleşme | `cmd bluetooth_manager get-state` | `ON` + kulaklık |
| BLE | Mi Band vb. | bağlanır |
| GNSS | `dumpsys location` | 60 sn'de fix |
| NFC | etiket okuma | algılar |

## 5. Ses / ekran / dokunmatik

| Test | Geçme |
|---|---|
| Hoparlör + kulaklık + BT ses | temiz, cızırtı yok |
| Mikrofon (arama + kayıt) | net |
| Dokunmatik çoklu (10 parmak) | atlama yok |
| 90/120 Hz (destekliyorsa) | seçilebilir, kalıcı |
| Parlaklık eğrisi + otomatik | yumuşak |
| Parmak izi okuyucu bölgesi | dokunma algılar |

## 6. Stabilite (24 saat)

```bash
# logcat'te çökme avı
adb logcat -b crash -d | tee .work/reports/crash-$(date +%s).txt
adb shell 'dmesg | grep -i -E "panic|oops|watchdog"' | tee .work/reports/kernel-$(date +%s).txt
```

Geçme: 24 saatte **0** yeniden başlama, **0** `FATAL EXCEPTION` (sistem
uygulamalarında), ısınma < 43 °C (gövde).

## 7. Pil

| Test | Geçme |
|---|---|
| Boşta 8 saat tüketim | < %5 |
| Ekran açık 1 saat video | < %12 |
| Şarj 0→100 | < 2 saat, ısınma normal |

## 8. Raporlama

Her test sonrası:
```bash
cp .work/reports/device-check-*.txt  .work/reports/A155F-test-$(date +%F).txt
```
Bu dosyalar `inputs.lock` ile birlikte build kaydına eklenir — "ölçüldü mü?"
sorusunun tek cevabı budur.
