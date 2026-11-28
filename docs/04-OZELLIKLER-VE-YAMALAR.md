# 04 — Öncelikli özellikler: ne yapıyoruz, nasıl doğruluyoruz

Her başlık şu kalıpta: **belirti → kök neden → yaptığımız → doğrulama → risk**.

---

## 0. Dürüst durum tablosu

Blob listesi (2933 dosya) bize vendor katmanının **ne sunduğunu** söylüyor.
AOSP/Infinity-X framework'ünün aradığı arayüzlerle karşılaştırma:

| Özellik | Vendor'da bulunan arayüz | AOSP'nin aradığı | Durum |
|---|---|---|---|
| Ses | `android.hardware.audio@7.0` (standart) | aynı | ✅ çalışması beklenir |
| Ekran/GPU | `android.hardware.graphics.*` (standart) | aynı | ✅ |
| Wi-Fi | `vendor.samsung.hardware.wifi@2.0` **+** standart `wifi` AIDL | standart | ⚠️ ölçülmeli |
| Bluetooth | `android.hardware.bluetooth@1.1` (standart) | aynı | ✅ |
| GNSS | `vendor.samsung.hardware.gnss@2.0` | `android.hardware.gnss` | ⚠️ |
| **RIL / telefon** | `vendor.samsung.hardware.radio@2.0/2.1/2.2` + `bridge` | `android.hardware.radio` | ✅ **GSI'da SIM hattı görüldü** (kullanıcı ölçümü) |
| **Kamera** | `vendor.samsung.hardware.camera.provider@4.0` + `unihal` APEX | `android.hardware.camera.provider` | ❗**GSI'da çalışmadı → köprü şart** |
| **Parmak izi** | `vendor.samsung.hardware.biometrics.fingerprint@3.0` | `android.hardware.biometrics.fingerprint` | ✅ **GSI'da çalıştı** (kullanıcı ölçümü) |
| **Yüz** | `vendor.samsung.hardware.biometrics.face` (NDK) | `android.hardware.biometrics.face` | ❗**köprü gerekir** |
| NFC | `android.hardware.nfc` (standart) + Samsung ESE | aynı | ⚠️ |
| IMS/VoLTE | MTK `libipsec_ims_shr` + One UI IMS APK'sı | `ImsService` (ROM tarafı) | ⚠️ APK portu gerekir |

> Bu tablo bir *çıkarımdır*, ölçüm değil. Cihazda ilk boot'tan sonra
> `scripts/06-device-check.sh --full` çalıştırıp tabloyu **gerçek** verilerle
> güncelleyeceğiz. "Ölçülmedi" = "çalışıyor" değildir.

---

## 1. SIM düşmesi (≈6 saat sonra "şebeke yok") — **kalan tek telefon işi**

> Durum: SIM hattı GSI'da görülüyor ⇒ RIL çalışıyor. Yani telefon tarafında
> eksik olan **yalnızca** 6 saatlik düşmeye karşı koruma. Aşağıdaki SimGuard
> bunu kapatır; ek bir yama gerekmez.

**Belirti:** Stok One UI'da bile, cihaz 5-6 saat sonra şebekeyi kaybediyor;
uçak modunu aç/kapa düzeltiyor. (Aynı sorun birçok MT6789 Samsung'da raporlu.)

**Kök neden (kuvvetle muhtemel):** modem/RIL tarafında `OOS` (out-of-service)
durumunda kalma; radyo yeniden başlatma tetiklenmiyor. Kalıcı çözüm modem
firmware'inde; kullanıcı alanında çözüm **radyo döngüsü**.

**Yaptığımız:**
1. `device/samsung/a15/apps/SimGuard/` — priv-app, `MODIFY_PHONE_STATE` ile
   `setRadioEnabled(false/true)`. 90 sn OOS + SIM READY ise döngü; saatte en
   fazla 3 kez (spam koruması). Log: `adb logcat -s SimGuard`.
2. `modules/simfix/` — derleme yapmayan (root/Magisk) kullanıcı için shell
   tabanlı eşdeğer watchdog.
3. `props`: `persist.vendor.radio.enable_modem_watchdog=1`,
   `persist.vendor.radio.sim_detection_delay=5` (bkz. `props/props.mk`).

**Doğrulama:**
```bash
adb logcat -s SimGuard                     # döngü kayıtları
adb shell dumpsys telephony.registry | grep -E 'mServiceState|mDataConnectionState'
# 6 saatlik gözlem: .work/reports/sim-soak-*.txt
```

**Risk:** Radyoyu döngüye sokmak, aktif bir aramayı kesebilir. Kod yalnızca
"OOS + SIM hazır" durumunda ve en fazla 3 kez/saat çalışır.

---

## 2. VoLTE / IMS

**Neden zor:** VoLTE, çalışan bir `ImsService` uygulaması ister. One UI'da bu
`com.samsung.android.ims` (SemcIms) — AOSP framework'üne bağlanmaz. AOSP
tarafında MTK cihazlar **MtkIms** benzeri bir APK kullanır ve bu APK,
vendor'daki `vendor.mediatek.hardware.radio` / IMS HAL sürümüyle eşleşmelidir.

**Yaptığımız:**
- `props/props.mk`: `persist.vendor.mtk.volte.enable=1`, `persist.dbg.*_ovr`
  (operatör provizyonunu zorla) — **etkisi ölçülecek**.
- Karrier yapılandırması: ROM'un `CarrierConfig` overlay'leri stok
  `virtual-spn-conf-by-imsi.xml` ile uyumlu tutulur (blob taşındı).
- IMS APK'sı: **ROM'a gömülmez**. Doğru MtkIms APK'sı bulunduğunda
  `/system/priv-app/MtkIms` olarak eklenir ve `AndroidManifest`'te
  `android.telephony.ims.ImsService` intent-filter'ı ile kaydedilir.

**Doğrulama:**
```bash
adb shell dumpsys ims | head -50
adb shell dumpsys telephony.registry | grep -i -E 'volte|ims|vowifi'
adb shell settings get global volte_vt_enabled
```

**Risk:** Yanlış IMS APK'sı telefon sürecini (`com.android.phone`) crash
döngüsüne sokar. Bu yüzden v1'de **kapalı** geliyor; ayrı bir yamayla,
ölçümle açılır.

---

## 3. Kamera + RAW (GCam)

Tam analiz: `docs/05-SAMSUNG-KAMERA.md`. Özet:

- RAW yeteneği **HAL'in ilan ettiği** `android.request.availableCapabilities`
  içindeki `RAW (3)` bitine bağlıdır. Framework'te "zorla aç" düğmesi yoktur;
  HAL üretmiyorsa üretilen kare bozuk olur.
- Yaptığımız: `scripts/camera-caps.sh` ile **ölçüm**, `props` ile RAW isteği
  (`persist.vendor.camera.raw.enable=1`), GCam/BSG kurulum notları.
- Köprü (kalıcı çözüm): `tools/bridge/camera/README.md` — `android.hardware.camera.provider`
  AIDL implementasyonu ↔ `vendor.samsung.hardware.camera.provider@4.0` çevirisi.

---

## 4. Parmak izi ve yüz

**Kök neden:** `vendor.samsung.hardware.biometrics.fingerprint@3.0` Samsung'a
özel bir HIDL arayüzü; AOSP `android.hardware.biometrics.fingerprint`
(AIDL) bekler. Ayrıca asıl algoritma `com.samsung.android.biometrics.*.signed.apex`
içinde ve **Samsung anahtarıyla** imzalı; APEX'in açılması için vendor
tarafındaki anahtarın kabul edilmesi gerekir.

**Yaptığımız (v1):** Tüm blob'lar ve APEX'ler taşındı. Köprü yazılmadığı
sürece ayarlarda biyometri **görünmeyecek** — bu bilinçli bir seçim, "bozuk
özellik" değil.

**Yol haritası (M3):**
1. `vendor.samsung.hardware.biometrics.fingerprint@3.0` HAL'i bir test
   istemcisiyle doğrudan çağır (HIDL servis ayakta mı? `lshal | grep samsung`).
2. LineageOS `hardware/samsung` içindeki biyometri sarmalayıcılarını referans
   alarak AOSP `fingerprint` AIDL ↔ Samsung 3.0 köprüsü yaz.
3. Yüz için `face-V3-ndk_platform.so` benzeri bir NDK köprüsü.

**Doğrulama:**
```bash
adb shell lshal | grep -i biometrics
adb shell dumpsys fingerprint
adb shell dumpsys biometrics
```

---

## 5. Bluetooth / Wi-Fi

- Bluetooth: standart `android.hardware.bluetooth@1.1` mevcut →
  AOSP BT yığını çalışmalı. Stok `vendor.prop` zaten A2DP offload
  (`sbc-aac`) ve profil bayraklarını içeriyor; **aynı** değerler korunur.
- Wi-Fi: `vendor.samsung.hardware.wifi@2.0` + AOSP `WifiService`. Treble
  uyumu için `wpa_supplicant`/`hostapd` vendor'dan gelir; blob'lar tam.
- Yaptığımız: profil bayrakları (`bluetooth.profile.*`) stok değerlerde
  sabitlendi; `persist.bluetooth.a2dp_offload.disabled=false`.
- Doğrulama: `cmd bluetooth_manager get-state`, `dumpsys wifi`, 2.4/5 GHz
  bağlantı + hotspot + BLE cihaz eşleşmesi (bkz. `docs/09`).

---

## 6. Stabilite

| Konu | Aksiyon |
|---|---|
| Thermal | Stok termal HAL + `thermal_*.conf` blob'ları taşındı; AOSP `ThermalService` kullanır |
| LMKD / bellek | `dalvik.vm.*` değerleri stok `system.prop`'tan korunur (agresif değiştirme yok) |
| SELinux | `permissive` **gönderilmez**; enforcing hedef. İlk boot'ta `dmesg | grep avc` ile denetlenir |
| Watchdog | `SimGuard` dışında ek servis yok — az parça = az arıza |
| Loglama | `persist.log.tag.*` stok değerleri korunur (RIL debug gürültüsü) |

---

## 7. "Yama" kelimesi hakkında

Bu projede **kaynak yaması (patch)** yerine üç mekanizma kullanıyoruz:

1. **Device tree / vendor tree** (derleme zamanı) — `device/samsung/a15`, `vendor/samsung/a15`.
2. **Property + overlay** (çalışma zamanı) — `props/props.mk`, RRO'lar.
3. **Sistem uygulaması** (davranış) — `SimGuard`.

Nedeni: A17 framework'üne yama yazmak, her upstream güncellemesinde kırılır ve
hangi davranışın değiştiğini izlemek zorlaşır. Gerçekten framework değişikliği
gereken tek yer kamera/biometri köprüsü; o da `tools/bridge/` altında **ayrı
bir depo** olarak yaşayacak.
