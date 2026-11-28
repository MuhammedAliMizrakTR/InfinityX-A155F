# 07 — Derleme (Yol B: Infinity-X 17 kaynağından ROM)

> Yol A (GSI) için derleme gerekmez: `docs/08` §2.

## 1. Ön kontrol listesi

- [ ] `bash scripts/01-sync.sh` tamam (kaynak + local manifest)
- [ ] `sudo -E bash scripts/03-extract-blobs.sh` → "eksik: 0"
- [ ] `python3 scripts/verify-blobs.py ...` → kamera %100
- [ ] `device/samsung/a15/prebuilts/{kernel,dtb.img,dtbo.img}` mevcut
- [ ] JDK 21, `ccache` 60 GB, en az 300 GB boş alan

## 2. Prebuilt kernel yerleştirme

Drive'daki kernel paketi (`stock_optimized_5.10.226_..._GKI.tar`) veya
`AP_*.tar.md5` içindeki imajlardan:

```bash
mkdir -p device/samsung/a15/prebuilts
tar -xf stock_optimized_5.10.226_A155FXXS7CYG4_A15_GKI.tar -C /tmp/k
cp /tmp/k/Image  device/samsung/a15/prebuilts/kernel     # veya boot.img'den unpack
cp /tmp/k/dtb.img    device/samsung/a15/prebuilts/dtb.img
cp /tmp/k/dtbo.img   device/samsung/a15/prebuilts/dtbo.img
```

`prebuilts/` içindeki ikili dosyalar **git'e girmez** (`.gitignore`).

## 3. Derleme

```bash
bash scripts/04-build-rom.sh
# eşdeğeri:
cd ~/infinity-x && source build/envsetup.sh
lunch infinity_a15-userdebug
WITH_GAPPS=true m bacon -j16
```

Çıktılar:

```
out/target/product/a15/
  boot.img  vendor_boot.img  dtbo.img  recovery.img
  super.img  vbmeta.img  vbmeta_system.img
  Infinity-X-4.2-a15-*.zip
```

## 4. Bölüm boyutu — en sık kırılan yer

Cihazın gerçek bütçesi (lpdump):

| | Boyut |
|---|---:|
| super | 11.744.051.200 |
| grup `main` | 11.739.856.896 |
| system (stok) | 5.769.207.808 |
| vendor (stok) | 1.184.497.664 |

GApps'li bir A17 `system` imajı genelde 4.5-5.5 GB'dir; stok `system`
5.77 GB olduğu için genelde **sığar**. Sığmazsa:

1. `WITH_GAPPS=false` ile vanilla derle (en hızlı çözüm).
2. `PRODUCT_PACKAGES`'ten gereksiz uygulamaları çıkar.
3. **`BOARD_SUPER_PARTITION_SIZE`'ı ASLA büyütme** — cihazın fiziksel
   super bölümü 11.744.051.200 bayttır.

Hata örneği:
```
ninja: error: ... system.img (6200000000) is too large for the 5769207808-byte partition
```
→ vanilla derle ya da boyut küçült.

## 5. SELinux

İlk boot'ta `enforcing` kalmalı. Denetim:

```bash
adb shell dmesg | grep -i avc | head -50
adb shell 'logcat -b all -d | grep avc' | head -50
```

`device/samsung/a15/sepolicy/vendor/` altında yalnız **gerekli** kurallar
tutulur. `permissive` göndermek son çare ve ayrı bir build varyantı olmalı.

## 6. AP tar'a geçiş

```bash
mkdir -p .work/images
cp out/target/product/a15/{boot,vendor_boot,dtbo,recovery,super,vbmeta,vbmeta_system}.img .work/images/
python3 scripts/05-make-ap-tar.py \
  --images .work/images \
  --stock-ap .work/stock/ap/AP_A155FXXS7CYG4_..._OS15.tar \
  --out .out/AP_SM-A155F_InfinityX-infinityx-A17_srcbuild_A155FXXS7CYG4.tar
```

## 7. Derleme hataları → çözüm

| Hata | Çözüm |
|---|---|
| `error: device/samsung/a15/Android.mk: No such file` | symlink kırık; `scripts/01-sync.sh` tekrar |
| `ninja: unknown module simguard` | `device/samsung/a15/apps/SimGuard/Android.bp` yok / symlink |
| `BoardConfigVendor.mk not found` | `vendor/samsung/a15/BoardConfigVendor.mk` üretilmemiş → generator çalıştır |
| `super_empty.img` boyut hatası | `BOARD_SUPER_PARTITION_SIZE` değerini cihazdan al (11.744.051.200) |
| `VNDK` uyumsuzluğu | `PRODUCT_TARGET_VNDK_VERSION := 34` (vendor A14) |
| `APEX` doğrulama hatası | stok vendor APEX'leri değiştirilmemeli |
| Out of memory (`ninja: fatal: posix_spawn`) | `-j` düşür, swap aç |

## 8. Tekrarlanabilirlik

Her build'de şunları sakla (`inputs.lock` şeması):

```bash
repo manifest -r -o .out/manifest-pinned-$(date +%s).xml   # tam revizyonlar
sha256sum vendor/samsung/a15/proprietary-files.txt
sha256sum device/samsung/a15/prebuilts/* 2>/dev/null
```
