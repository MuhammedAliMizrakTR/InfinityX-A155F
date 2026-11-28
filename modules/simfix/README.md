# simfix (Magisk / KernelSU modülü)

Kaynak derlemesi yapmayan (stok/GSI + root) kullanıcı için **SIM watchdog**.
`SimGuard` uygulamasının root eşdeğeri: şebeke düşerse radyoyu döngüye sokar.

## Kurulum

```bash
# modülü paketle
cd modules/simfix
zip -r ../simfix.zip . -x '*.git*'

# cihaza at
adb push ../simfix.zip /sdcard/Download/
# Magisk/KernelSU -> Modules -> Install from storage
```

## Ne yapar

- `service.sh`: 90 saniyede bir `dumpsys telephony.registry` okur.
- `mServiceState=OUT_OF_SERVICE` ve SIM hazır ise:
  `cmd phone set-radio-power false` → 4 sn → `true`
  (alternatif: `svc wifi`/`svc data` dokunulmaz, sadece radyo).
- Saatte en fazla 3 döngü. Log: `/data/local/tmp/simfix.log`

## Ayarlar

`service.sh` başında:

| Değişken | Varsayılan | Anlam |
|---|---|---|
| `GRACE` | 90 | OOS süresi (sn) |
| `INTERVAL` | 30 | kontrol aralığı (sn) |
| `MAX_PER_HOUR` | 3 | saatlik döngü limiti |

## Kaldırma

Magisk uygulaması → Modules → simfix → Remove → reboot.

## Uyarı

Bu bir **workaround**'dur, modem firmware hatasının kalıcı çözümü değildir.
Kök nedenin düzeltilmesi modem/NV tarafındadır; SIM'in fiziksel temas
sorunlarını da maskeleyebilir (SIM yuvası arızası ayrı bir konudur).
