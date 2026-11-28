# prebuilts/ — kernel, dtb, dtbo (repoda TUTULMAZ)

`BoardConfig.mk` şu üç dosyayı bekler:

| Dosya | Boyut (stok) | Kaynak |
|---|---:|---|
| `kernel` | ~18 MB | Drive: `stock_optimized_5.10.226_A155FXXS7CYG4_A15_GKI.tar` içindeki `Image` |
| `dtb.img` | 188.009 B | aynı paket |
| `dtbo.img` | 285.040 B | aynı paket veya `AP_*.tar.md5` içindeki `dtbo.img` |

## Neden git'e girmiyor?

- İkili dosyalar (18 MB+) her commit'te repoyu şişirir.
- Kernel, cihazın **kendi** stok yazılımından/stok kernel'inden gelmeli;
  yanlış kernel = boot loop.
- Lisans: Samsung derlenmiş kernel imajı yeniden dağıtıma uygun değil.

## Yerleştirme

```bash
mkdir -p device/samsung/a15/prebuilts
tar -xf stock_optimized_5.10.226_A155FXXS7CYG4_A15_GKI.tar -C /tmp/k
cp /tmp/k/Image    device/samsung/a15/prebuilts/kernel
cp /tmp/k/dtb.img  device/samsung/a15/prebuilts/dtb.img
cp /tmp/k/dtbo.img device/samsung/a15/prebuilts/dtbo.img
```

`boot.img` içinden ayıklamak gerekirse:

```bash
unpack_bootimg --boot_img boot.img --out /tmp/boot
cp /tmp/boot/kernel  device/samsung/a15/prebuilts/kernel
# dtb genelde boot.img içinde ayrı bölüm olarak: /tmp/boot/dtb
```

## Kaynak derlemesi alternatifi

`BoardConfig.mk` içinde `TARGET_FORCE_PREBUILT_KERNEL := false` yapın,
`local_manifests/a15.xml` içindeki `kernel/samsung/a15` projesini açın ve
`TARGET_KERNEL_CONFIG := a15_defconfig` ile derleyin. GKI 5.10 olduğu için
vendor modülleri (`vendor_dlkm`) **stok** kalmalıdır — kernel ile modül
sürümü (`vermagic`) uyuşmazsa Wi-Fi/kamera/dokunmatik çalışmaz.
