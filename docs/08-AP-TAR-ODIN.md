# 08 — AP tar üretimi ve Odin ile flash

## 1. AP tar sözleşmesi (stok AP'den türetildi)

> **Stok AP'de tüm imaj üyeleri `.lz4` sıkıştırmalı** (2026-11-28 doğrulandı:
> `boot.img.lz4`, `misc.bin.lz4`, …). Paketleyici varsayılan olarak aynı biçimi
> üretir (`--no-lz4` ile ham). Odin her iki biçimi de kabul eder; stok formatı
> en az sürprizli olandır.

| Sıra | Üye | Kaynak | Boyut (bayt) |
|---:|---|---|---:|
| 1 | `boot.img` | Drive `*_GKI.tar` (hazır boot.img) → `prebuilts/` | 67.108.864 |
| 2 | `vendor_boot.img` | **stok AP** → `prebuilts/` | 67.108.864 |
| 3 | `dtbo.img` | **stok AP** → `prebuilts/` | 285.040 |
| 4 | `recovery.img` | OrangeFox veya `out/` (yoksa stok) | 83.886.080 |
| 5 | `super.img` | `05-make-super.py` | ≤ 11.744.051.200 |
| 6 | `userdata.img` | temiz kurulum (opsiyonel) | — |
| 7 | `misc.bin` | **stok AP** | 520.704 |
| 8 | `spmfw-verified.img` | **stok AP** | 15.200 |
| 9 | `dpm-verified.img` | **stok AP** | 148.800 |
| 10 | `scp-verified.img` | **stok AP** | 428.960 |
| 11 | `sspm-verified.img` | **stok AP** | 723.840 |
| 12 | `mcupm-verified.img` | **stok AP** | 129.888 |
| 13 | `gz-verified.img` | **stok AP** | 2.899.504 |
| 14 | `tee-verified.img` | **stok AP** | 2.097.152 |
| 15 | `tzar.img` | **stok AP** | 3.215.696 |
| 16 | `vbmeta.img` | build / AVB | 256 |
| 17 | `pi_img-verified.img` | **stok AP** | 16.864 |
| 18 | `vbmeta_system.img` | build / AVB | 256 |
| 19 | `meta-data/fota.zip` | **stok AP** | 1.141.288.059 |

**Kural:** 8-12, 15, 17 ve 19 numaralı üyeler **hiç değiştirilmez** — bunlar
Samsung imzası taşır ve bootloader tarafından doğrulanır.
`05-make-ap-tar.py` bunları stok AP'den otomatik kopyalar.

**Eksik imaj tamamlama:** `--images` klasöründe `boot.img`, `vbmeta.img`,
`vendor_boot.img` gibi üyeler yoksa paketleyici bunları da stok AP'den çıkarır
(`.lz4` sürümünü açarak). Yani sadece `super.img` üretip geri kalanı stok
bırakmak geçerli bir paket üretir — ilk get-up testi için bilinçli olarak
tercih edilen yol budur.

---

## 2. Bulutta derle → AP tar (GSI YOK)

ROM **kaynaktan** derlenir; bulut adımları: `docs/11-CLOUD-BUILD.md`.
Hetzner'de tek komut:

```bash
export HCLOUD_TOKEN=... RCLONE_REMOTE=gdrive: DRIVE_PATH=infinityX-A155F
bash cloud/provision-hetzner.sh
```

Sunucuda çalışan zincir (`cloud/remote-build.sh`) şunları üretir ve Drive'a
bırakır: `AP_*.tar`, `.audit.txt`, `.SHA256SUMS.txt`, `build.log`,
`reports/blob-coverage.md`.

Elle paketlemek isterseniz (sunucuda veya yerelde, imajlar hazırsa):

```bash
source scripts/env.sh

python3 scripts/05-make-super.py \
  --from-out out/target/product/a15 \
  --out      .work/images/super.img

python3 scripts/05-make-ap-tar.py \
  --images   .work/images \
  --stock-ap .work/stock/ap/AP_A155FXXS7CYG4_..._OS15.tar \
  --out      .out/AP_SM-A155F_InfinityX-infinityx-A17_src_A155FXXS7CYG4.tar
```

> **GSI notu:** Drive'daki `Infinity-X-4.2-GSI_...img.xz` **ROM olarak
> kullanılmaz**. Yalnızca teşhis/kıyas için durur (hangi özelliğin vendor'dan
> geldiğini anlamak). `scripts/00-fetch-gsi.sh` bu yüzden birincil akışta
> değil.

### super boyutu

```bash
stat -c%s out/target/product/a15/system.img
```
5,76 GB (stok system boyutu) üzerindeyse: `WITH_GAPPS=false` ile vanilla
derleyin, ya da `PRODUCT_PACKAGES`'ten kırpın. **`BOARD_SUPER_PARTITION_SIZE`
büyütülmez** — fiziksel bölüm 11.744.051.200 bayttır.

---

## 3. Kaynak derlemesinde alternatif paketleme

```bash
bash scripts/04-build-rom.sh
cp out/target/product/a15/{boot,vendor_boot,dtbo,recovery,super,vbmeta,vbmeta_system}.img .work/images/
python3 scripts/05-make-ap-tar.py --images .work/images \
  --stock-ap .work/stock/ap/AP_*.tar \
  --out .out/AP_SM-A155F_InfinityX-infinityx-A17_src_A155FXXS7CYG4.tar
```

---

## 4. Paket doğrulama (flash'tan ÖNCE, zorunlu)

```bash
T=.out/AP_SM-A155F_InfinityX-infinityx-A17_bakasu_A155FXXS7CYG4.tar

# 1) tar sağlam mı?
tar -tf "$T" >/dev/null && echo "tar OK"

# 2) üyeler ve boyutlar
tar -tvf "$T"

# 3) sha256
sha256sum -c "$T.SHA256SUMS.txt"

# 4) super gerçekten geçerli mi? (sparse ise)
simg2img <(tar -xOf "$T" super.img) /tmp/super.raw 2>/dev/null && lpdump /tmp/super.raw | head -40

# 5) boot.img header
unpack_bootimg --boot_img <(tar -xOf "$T" boot.img) --out /tmp/boot 2>/dev/null && cat /tmp/boot/info
```

Denetim dosyası (`*.audit.txt`) şunları yazmalı:
```
plain tar: True   md5 footer: False
members  :  ... 19 üye
VERDICT: clean
```

---

## 5. Odin ile flash

**Gerekli:** Odin3 v3.14.1 (Windows; Linux'ta `Heimdall` veya `JOdin`),
Samsung USB driver, **veri kaybı kabulü**.

### Adımlar
1. Cihazı kapat → **Ses Kısma + Ses Açma + USB** (Download mode).
2. Odin'de `ID:COM` mavi yanmalı. Yanmıyorsa kablo/port değiştir.
3. **Options**:
   - ☑ `Auto Reboot`
   - ☑ `F. Reset Time`
   - ☐ `Re-Partition` (**asla**)
   - ☐ `Nand Erase` (**asla**)
4. `AP` alanına `.tar` dosyasını seç (Odin `.tar.md5` de kabul eder).
5. `Start`. Süre: 5-12 dakika (super ~8 GB).
6. `PASS!` → cihaz yeniden başlar. **İlk açılış 3-4 dakika** (ART derlemesi).

### İlk açılıştan sonra
```bash
adb devices
bash scripts/06-device-check.sh --full
bash scripts/camera-caps.sh
```

---

## 6. Hata kalıpları

| Odin çıktısı | Anlamı | Çözüm |
|---|---|---|
| `All threads completed. (succeed 0 / failed 1)` + `SECURE CHECK FAIL : boot` | bootloader kilidi kapalı / KG Prenormal | OEM unlock + bekleme |
| `FAIL! (Size)` | imaj bölüme sığmıyor | super/boot boyutlarını denetle |
| `Complete(Write) operation failed` | kablo/port/sürücü | USB 2.0 portu, orijinal kablo |
| `PASS!` ama boot loop | AVB / vendor uyuşmazlığı | `vbmeta` flags 3, `dmesg`/`last_kmsg` |
| `PASS!` ama siyah ekran | kernel/dtb uyuşmazlığı | stok kernel ile dene |
| `Only official released binaries are allowed` | KG koruması | stok ROM'a dön, bekle |

---

## 7. Geri dönüş (rollback)

```bash
# Stok firmware ile tam dönüş (BL + AP + CP + CSC)
# Odin: BL=BL_*.tar.md5, AP=AP_*.tar.md5, CP=CP_*.tar.md5, CSC=CSC_*.tar.md5
# ⚠️ CSC_ seçilirse veri silinir (bu, "temiz dönüş" için istenen davranıştır).
```

Ayrıntı: `docs/10-RISK-VE-GERI-DONUS.md`.
