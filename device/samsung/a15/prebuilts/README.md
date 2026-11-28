# prebuilts/ — kernel / boot / dtbo (repoda TUTULMAZ)

Drive'daki `InfinityX-A155F` klasöründe **üç hazır kernel tar'ı** var ve
üçü de aynı boyutta (67.112.960 B). İçlerinde **hazır `boot.img`
(67.108.864 B)** bulunuyor — kernel kaynağı değil:

| Drive dosyası | İçerik | Ne zaman |
|---|---|---|
| `stock_optimized_5.10.226_A155FXXS7CYG4_A15_GKI.tar` | vanilla boot.img | **varsayılan** (root yok) |
| `bakasu_35262_susfs_v2.4.0_..._GKI.tar` | boot.img + SUSFS v2.4.0 | root/SUSFS isteyen |
| `kernelsunext_33548_susfs_v2.4.0_..._GKI.tar` | boot.img + KernelSU-Next | KernelSU isteyen |

Doğrulanmış değerler (eski build log'undan):

```
bakasu tar md5        : 39800312d85035ff2c8f94bdf5f38054
boot.img (bakasu)     : 67108864 B
boot.img sha256       : 2eb87130a35ec255c9f5af7b1d9b5fffdbd826d6fb4aa211d4336d5be2628d81
```

## Yerleşim

| Dosya | Boyut | Kaynak | Kullanım |
|---|---:|---|---|
| `prebuilts/boot.img` | 67.108.864 | kernel tar'ı (yukarıdaki 3'ten biri) | `BOARD_PREBUILT_BOOTIMAGE` → mkbootimg **çalışmaz** |
| `prebuilts/vendor_boot.img` | 67.108.864 | stok AP (`vendor_boot.img.lz4`) | `BOARD_PREBUILT_VENDOR_BOOTIMAGE` |
| `prebuilts/dtbo.img` | 285.040 | stok AP (`dtbo.img.lz4`) | `BOARD_PREBUILT_DTBOIMAGE` |
| `prebuilts/kernel` + `dtb.img` | — | **sadece** kernel kaynağı derlenirse | `TARGET_PREBUILT_KERNEL` |

`boot.img` varsa `BoardConfig.mk` otomatik olarak `BOARD_PREBUILT_BOOTIMAGE`
yolunu seçer; `vendor_boot.img` varsa aynı şekilde. **Dosya yoksa** klasik
yol (mbootimg + kernel/dtb) devreye girer.

## Neden git'e girmiyor?

- 64 MB × 3 dosya her commit'te repoyu şişirir.
- Kernel, cihazın **kendi** stok yazılımından gelmeli (yanlış kernel = boot loop).
- Samsung derlenmiş imajı yeniden dağıtıma uygun değil.

## Elle yerleştirme

```bash
mkdir -p device/samsung/a15/prebuilts
tar -xf stock_optimized_5.10.226_A155FXXS7CYG4_A15_GKI.tar -C /tmp/k
find /tmp/k -name 'boot.img' -exec cp {} device/samsung/a15/prebuilts/boot.img \;

# stok AP'den vendor_boot + dtbo
bash scripts/02-unpack-stock.sh
cp .work/stock/images/vendor_boot.img device/samsung/a15/prebuilts/
cp .work/stock/images/dtbo.img        device/samsung/a15/prebuilts/
```

## Kernel **kaynağından** derlemek

`local_manifests/a15.xml` içindeki kernel projesini açın,
`BoardConfig.mk`'de `TARGET_FORCE_PREBUILT_KERNEL := false` yapın ve
`prebuilts/boot.img` + `prebuilts/vendor_boot.img` dosyalarını **silin**
(aksi halde prebuilt boot kullanılır). GKI 5.10 olduğu için `vendor_dlkm`
modülleri stok kalmalı; kernel `vermagic`'i uyuşmazsa Wi-Fi/kamera/dokunmatik
çalışmaz.
