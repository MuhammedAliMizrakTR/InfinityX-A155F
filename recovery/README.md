# recovery/ — OrangeFox kararı ve derleme

Karar ve gerekçe: `docs/06-RECOVERY.md`.

## Kimlik

| | |
|---|---|
| Cihaz | Samsung Galaxy A15 4G (SM-A155F / a15) |
| Recovery sürümü | OrangeFox R12.x (TWRP 12.1 tabanlı) |
| Cihaz ağacı | `MTKMainline/twrp_device_samsung_a15` (dal: `twrp-12.1`) |
| Bölüm | `recovery` (83.886.080 B) |
| Flash | Odin / Heimdall (Samsung MTK'da fastboot **yok**) |

## Derleme

```bash
bash recovery/build-orangefox.sh
# çıktı: recovery/out/recovery_orangeFox_a15.tar (+ .sha256)
```

## Notlar

- `avbmeta` (flags 3) olmadan Samsung bootloader'ı custom recovery'yi
  **çalıştırmaz** (`vbmeta` doğrulaması).
- TWRP/OrangeFox ilk açılışta "Keep system read-only?" sorar → **No**.
- Şifreli `/data` (One UI FBE) TWRP'de tam açılmayabilir; bu bilinen bir
  sınırdır, ROM'un kendi şifrelemesi (AOSP FBE) ile uyum daha iyidir.
- ROM güncellemesi Odin (AP) ile yapılır; OrangeFox `.zip` flash için
  modül/GApps senaryolarında kullanılır.
