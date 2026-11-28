# samsung-camera-port (DENEYSEL — desteklenmez)

> ⚠️ **Bunu flash'lamadan önce `docs/05-SAMSUNG-KAMERA.md` okuyun.**
> Samsung Camera APK'sı One UI framework'üne bağlıdır; AOSP/Infinity-X
> üzerinde çalışması **beklenmiyor**. Bu klasör bir *deney kaydı* tutar,
> çalışan bir çözüm değildir.

## Neden bir "modül" olarak duruyor?

Çünkü denenmesi ucuz: Magisk modülü sistem bölümünü değiştirmeden dosya
ekleyebilir. Çalışmazsa kaldırırsınız, ROM zarar görmez. Ama:

- Uygulama açılışta `com.sec.android.app.camera` sınıflarını arar.
- `SemCamera`/`SecCamera` framework sınıfları AOSP `framework.jar`'da yoktur.
- `vendor.samsung.hardware.camera.provider@4.0` arayüzü AOSP `CameraService`
  tarafından tanınmaz.

Yani APK + `.so` + izinler yerine konsa bile **`NoClassDefFoundError`** ve
`CameraService` bağlanamama hatası alınır.

## Denemek isterseniz (kendi riskiniz)

1. Stok ROM'dan şu dosyaları çıkarın (kendi cihazınızdan):
   ```
   /system/priv-app/SamsungCamera/SamsungCamera.apk
   /system/priv-app/SamsungCamera/oat/...        (varsa)
   /system/framework/semcamera*.jar  (varsa)
   /system/etc/permissions/*camera*.xml
   /system/lib64/libCamera*.so , libsemcamera*.so
   ```
2. `system/` klasörüne aynı yollarla koyun, `module.prop`'u düzenleyin.
3. `customize.sh` içinde `set_perm_recursive` ile izinleri verin.
4. Flash + reboot + `adb logcat -s AndroidRuntime` ile hatayı kaydedin.

Sonuç ne olursa olsun: **hata kaydını `docs/05`'e ekleyin.** Başarısız
denemeler de bilgidir.

## Doğru yol

`tools/bridge/camera/README.md` — kamera sağlayıcı köprüsü. Samsung
kamera *kalitesi* oradan gelir, APK kopyalamaktan değil.
