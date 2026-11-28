# 08 — AP tar üretimi ve Odin ile flash

## 1. AP tar sözleşmesi (stok AP'den türetildi)

| Sıra | Üye | Kaynak | Boyut (bayt) |
|---:|---|---|---:|
| 1 | `boot.img` | Drive kernel paketi / `out/` | 67.108.864 |
| 2 | `vendor_boot.img` | aynı | 67.108.864 |
| 3 | `dtbo.img` | aynı | 285.040 |
| 4 | `recovery.img` | OrangeFox veya `out/` | 83.886.080 |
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

---

## 2. Yol A — GSI ile ilk build (bugün flash edilebilir)

```bash
# 0) Ortam
source scripts/env.sh

# 1) GSI'ı indir + doğrula (sha256 pinli)
bash scripts/00-fetch-gsi.sh
#    -> .work/gsi/Infinity-X-4.2-GSI_treble_arm64-ab-GAPPS-Official-20261120.img

# 2) Stok ROM'u aç, super'ı parçala, mount et
bash scripts/02-unpack-stock.sh
sudo -E bash scripts/03-extract-blobs.sh        # blob'ları vendor ağacına al

# 3) super.img: GSI system + stok vendor/odm/product/system_ext/vendor_dlkm
python3 scripts/05-make-super.py \
  --parts .work/stock/parts \
  --gsi   .work/gsi/Infinity-X-4.2-GSI_treble_arm64-ab-GAPPS-Official-20261120.img \
  --out   .work/images/super.img

# 4) boot / vendor_boot / dtbo  (kernel Drive paketinden)
mkdir -p .work/images
tar -xf "$WORK/kernel/stock_optimized_5.10.226_A155FXXS7CYG4_A15_GKI.tar" -C .work/kernel-x
#   boot.img ve vendor_boot.img doğrudan kullanılır:
cp .work/kernel-x/boot.img        .work/images/boot.img
cp .work/kernel-x/vendor_boot.img .work/images/vendor_boot.img
cp .work/stock/images/dtbo.img    .work/images/dtbo.img

# 5) recovery: OrangeFox varsa onu, yoksa ROM'un kendi recovery'si
cp recovery/recovery_orangeFox_a15.img .work/images/recovery.img 2>/dev/null || true

# 6) AP tar
python3 scripts/05-make-ap-tar.py \
  --images .work/images \
  --stock-ap .work/stock/ap/AP_A155FXXS7CYG4_..._OS15.tar \
  --userdata .work/stock/parts/userdata.img \
  --out .out/AP_SM-A155F_InfinityX-infinityx-A17_bakasu_A155FXXS7CYG4.tar
```

Çıktı:
```
.out/AP_SM-A155F_InfinityX-..._bakasu_A155FXXS7CYG4.tar
.out/AP_SM-A155F_InfinityX-..._bakasu_A155FXXS7CYG4.tar.SHA256SUMS.txt
.out/AP_SM-A155F_InfinityX-..._bakasu_A155FXXS7CYG4.tar.audit.txt
```

### GSI'ın `system` boyutu sorunu

```bash
# GSI açıldıktan sonra gerçek boyut:
stat -c%s .work/gsi/Infinity-X-4.2-GSI_*.img
```
5,7 GB'den büyükse `05-make-super.py` "yer yok" der; o zaman:
- GSI'ın **vanilla** (GApps'siz) varyantını kullan, veya
- `vendor_dlkm`/`odm` gibi küçük bölümleri stok boyutlarında tutup
  `system` için kalan tüm alanı vermek yerine `lpmake --partition system:readonly:<gerçek>` ile
  **tam** boyutu kullan (script bunu zaten yapar).

---

## 3. Yol B — kaynak derlemesinden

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
