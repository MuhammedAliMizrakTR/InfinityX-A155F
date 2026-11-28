# 06 — Custom recovery kararı ve derlemesi

## 1. Karar: **OrangeFox (TWRP 12.1 tabanlı) birincil**

| Kriter | Infinity-X / AOSP recovery | OrangeFox (TWRP) |
|---|---|---|
| `.zip` flash (modül, GApps) | ❌ | ✅ |
| Şifreli `/data` erişimi (FBE) | ❌ | ⚠️ (kısmi, One UI şifrelemesinde sınırlı) |
| Nandroid yedek | ❌ | ✅ |
| MTP ile dosya kopyalama | ❌ | ✅ |
| `adb sideload` / OTA | ✅ | ✅ |
| Odin tar ile flash | ✅ | ✅ (resmî yöntem) |
| A155F için hazır ağaç | — | ✅ (`twrp-12.1` ağacı mevcut) |

Kullanıcı senaryosu: Odin ile ROM flash + ara sıra modül/yedek → **OrangeFox**
doğru araç. Infinity-X recovery ROM zip'inde kalır (OTA/`sideload` için).

> Samsung MTK'da **fastboot yoktur**: `recovery` ayrı bir bölümdür
> (`BOARD_RECOVERYIMAGE_PARTITION_SIZE := 83886080`) ve yalnız
> Odin/Heimdall ile yazılır. Bu yüzden "sadece fastboot ile flash" varsayan
> TWRP talimatları bu cihazda geçersizdir.

## 2. Ön koşullar (bootloader)

1. `Ayarlar → Telefon hakkında → Yapı numarası` 7 kez → geliştirici seçenekleri.
2. `OEM kilidi açma` + `USB hata ayıklama` aç.
3. Cihazı kapat, **Ses Kısma + Ses Açma + USB** ile download moduna gir.
4. Uzun basış ile "Device unlock mode" onayı → **tüm veri silinir**.
5. `KG State: Checking` → birkaç saat/7 gün bekleme gerekebilir. `Prenormal`
   durumunda Odin **özel imaj yazmayı reddeder** — bu bir hata değil, korumadır.

Kontrol:
```bash
adb shell getprop ro.boot.verifiedbootstate   # orange = açık
adb shell getprop ro.boot.flash.locked        # 0 olmalı
```

## 3. OrangeFox derlemesi

```bash
mkdir -p ~/fox && cd ~/fox
repo init --depth=1 -u https://gitlab.com/OrangeFox/Manifest.git -b fox_12.1
repo sync -c -j"$(nproc)" --force-sync --no-clone-bundle --no-tags

# Cihaz ağacı (twrp 12.1 dalı — A155F için hazır)
git clone --depth=1 -b twrp-12.1 \
  https://github.com/MTKMainline/twrp_device_samsung_a15 device/samsung/a15

source build/envsetup.sh
export ALLOW_MISSING_DEPENDENCIES=true
lunch twrp_a15-eng
mka recoveryimage -j"$(nproc)"
```

Çıktı: `out/target/product/a15/recovery.img`

### Bölüm boyutu denetimi

```bash
stat -c%s out/target/product/a15/recovery.img   # <= 83886080 olmalı
```
Sığmıyorsa: `TW_USE_TOOLBOX := true`, `TW_EXCLUDE_*` bayrakları, ya da
`BOARD_RECOVERYIMAGE_PARTITION_SIZE` **değiştirilmez** — imaj küçültülür.

## 4. Odin için recovery tar'ı

```bash
cd out/target/product/a15
cp recovery.img recovery.img
tar --format=gnu -cf recovery_orangeFox_a15.tar recovery.img
sha256sum recovery_orangeFox_a15.tar > recovery_orangeFox_a15.tar.sha256
```

Ek olarak **vbmeta** gerekir (Samsung bootloader'ı doğrular):

```bash
# AVB kapatılmış vbmeta (flags 3 = hashtree + verification disabled)
avbtool make_vbmeta_image --flags 3 --output vbmeta.img
tar --format=gnu -cf vbmeta_disable_a15.tar vbmeta.img
```

> ⚠️ `vbmeta` yazımı geri alınabilir: stok `AP_*.tar.md5` içindeki
> `vbmeta.img` ile dönülür. Ama **BL/CP'ye dokunma**.

## 5. Flash sırası (Odin)

| Sıra | Slot | Dosya | Not |
|---|---|---|---|
| 1 | AP | `vbmeta_disable_a15.tar` | yalnız ilk seferde |
| 2 | AP | `recovery_orangeFox_a15.tar` | Auto Reboot **kapalı** |
| 3 | — | Ses Açma + Güç ile recovery'ye gir | ilk açılışta "keep system read-only?" → **no** |

Recovery açıldıktan sonra ROM'u ya Odin ile (AP) ya da OrangeFox'tan
`install zip` ile kurabilirsin.

## 6. Infinity-X kendi recovery'si?

Infinity-X manifest'i `bootable/recovery` kullanır (AOSP minimal recovery).
Samsung MTK'da:
- `recovery.img` üretir ama `.zip` flashlayamaz (imza doğrulaması yok).
- OTA için yeterli, günlük kurtarma için yetersiz.
➡️ ROM zip'inde kalır; **birincil kurtarma OrangeFox**.

## 7. Kurtarma senaryoları

| Durum | Yol |
|---|---|
| Boot loop, recovery açılıyor | OrangeFox → format data → ROM zip |
| Recovery de açılmıyor | Odin → stok `fac.zip` AP+BL+CP+CSC (temiz dönüş) |
| Sadece download modu | Odin ile stok ROM |
| Hiçbir şey yok (siyah ekran) | MTK BROM/Preloader modu → `mtkclient` (bkz. `docs/10`) |
