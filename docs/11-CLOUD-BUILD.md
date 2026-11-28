# 11 — Bulutta derleme (PC yok, GSI yok)

Bu proje **kaynaktan** derlenir: `repo init -u https://github.com/ProjectInfinity-X/manifest -b 17`
→ `lunch infinity_a15-userdebug` → `m bacon`. GSI yolu **kullanılmaz**;
Drive'daki GSI imajı yalnızca arıza karşılaştırması (teşhis) için durur.

## 1. Nerede derlenir?

| Yol | Disk | RAM | Tam derleme? | Maliyet |
|---|---|---|---|---|
| **Hetzner `ccx53`** (32 vCPU / 128 GB / 600 GB) | ✅ | ✅ | ✅ **önerilen** | ≈ 0,65 €/saat → 2-3 €/build |
| Hetzner `ccx43` (16/64/360) | ✅ (sınırda) | ✅ | ✅ | ≈ 0,40 €/saat |
| Google Colab Pro+ | ~225 GB | 51 GB | ⚠️ sınırda | abonelik |
| Colab ücretsiz | ~70 GB | 12 GB | ❌ | — |
| GitHub hosted runner | ~70 GB | 14 GB | ❌ | — |
| GitHub self-hosted (kendi VM) | ✅ | ✅ | ✅ | VM maliyeti |
| Oracle Always Free | 200 GB | 24 GB | ❌ (ARM) | — |

**Karar:** birincil = Hetzner `cloud/provision-hetzner.sh`, ikincil = Colab
notebook (paketleme + doğrulama), sürekli doğrulama = GitHub Actions
`validate.yml`.

## 2. Tek komut (Hetzner)

```bash
export HCLOUD_TOKEN=...        # console.hetzner.cloud → API token
export RCLONE_REMOTE=gdrive:   # rclone remote (Drive)
export DRIVE_PATH=infinityX-A155F
bash cloud/provision-hetzner.sh
```

Zincir (sunucuda, `cloud/remote-build.sh`):

```
repo init/sync (17)
  → cihaz+vendor ağacı (bu repodan)
  → kernel  ← Drive (prebuilt Image/dtb VEYA kaynak tarball)
  → stok ZIP ← Drive  → 02-unpack-stock  → 03-extract-blobs (2933)
  → lunch infinity_a15-userdebug
  → m bacon -j$(nproc)
  → 05-make-super.py --from-out
  → 05-make-ap-tar.py  (audit: VERDICT clean)
  → rclone → Drive: infinityX-A155F/builds/<tarih>/
  → sunucu silinir
```

Çıktılar Drive'da: `AP_*.tar`, `.audit.txt`, `.SHA256SUMS.txt`, `build.log`,
`reports/blob-coverage.md`.

## 3. Colab

`cloud/colab/infinityx_a15_build.ipynb`

- 1. hücre disk/RAM denetimi → yetersizse **uyarır ve tam derlemeyi kapatır**.
- 2-8. hücreler: Drive bağla → deps → sync → kernel/blobs → build → super/AP → Drive'a kopyala.
- Disk yetersizse bile 7. hücre **paketleme provası** yapar (stok imajlarla
  AP tar üretir) → boru hattı doğrulanmış olur.

## 4. GitHub Actions

| Workflow | Runner | Ne yapar |
|---|---|---|
| `validate.yml` | hosted (ücretsiz) | her push: sözdizimi, python, üretici (2933), AP paketleyici testi, doküman bağlantıları |
| `cloud-build.yml` | `[self-hosted, a15-builder]` | manuel: tam derleme + artifact |

Kurulum: repo → Settings → Actions → Runners → New self-hosted runner →
label `a15-builder`. Secrets: `RCLONE_CONF_B64`; Variables: `DRIVE_PATH`.

## 5. Drive düzeni — **doğrulandı** (2026-11-28)

Klasör: **`InfinityX-A155F`** (`184SfXD3X5-9jBgB5YnAsvgV2Sjg4Si6W`)

```
InfinityX-A155F/
├── stock_optimized_5.10.226_A155FXXS7CYG4_A15_GKI.tar   (67.112.960 B) vanilla
├── bakasu_35262_susfs_v2.4.0_..._GKI.tar                (67.112.960 B) SUSFS
├── kernelsunext_33548_susfs_v2.4.0_..._GKI.tar          (67.112.960 B) KernelSU-Next
└── SAMFW.COM_SM-A155F_XSG_A155FXXS7CYG4_fac.zip         (6.904.157.493 B)
```

Dosya adlarında `adlı dosyanın kopyası` ekleri var; script **desenle** bulur
(`*GKI.tar*`, `*_fac.zip*`), birebir ada bağlı değildir.

### Kernel gerçeği (önemli)

Üç tar'ın hepsi **hazır `boot.img`** (67.108.864 B) içeriyor — kernel
**kaynağı yok**, derlenmiş boot imajı var (log: `boot.img: 67108864 bytes,
sha256=2eb87130…`). Bu yüzden:

- `prebuilts/boot.img` → `BOARD_PREBUILT_BOOTIMAGE` (mkbootimg çalışmaz)
- `prebuilts/vendor_boot.img` + `dtbo.img` → stok AP'den
- `KERNEL_VARIANT=stock|bakasu|kernelsunext` ile seçilir (varsayılan: `stock`)

### Stok AP sözleşmesi (doğrulandı)

```
boot.img.lz4  vendor_boot.img.lz4  dtbo.img.lz4  recovery.img.lz4  super.img.lz4
userdata.img.lz4  misc.bin.lz4  spmfw/dpm/scp/sspm/mcupm-verified.img.lz4
gz-verified.img.lz4  tee-verified.img.lz4  tzar.img.lz4  vbmeta.img.lz4
pi_img-verified.img.lz4  vbmeta_system.img.lz4  meta-data/fota.zip
```

Paketleyici bu sırayı izler ve üyeleri **`.img.lz4`** olarak sıkıştırır
(stok formatı). `--no-lz4` ile ham bırakılabilir.

### Host araçları

`lpmake`, `lpunpack`, `lpdump`, `simg2img` apt'te yok → AOSP'nin kendi host
hedefleri derlenir (`m lpmake lpdump lpunpack simg2img`) ve `PATH`'e eklenir.
`cloud/remote-build.sh` bunu blob çıkarmadan **önce** yapar.

## 6. Sorun giderme

| Belirti | Sebep | Çözüm |
|---|---|---|
| `repo sync` ortada `No space left` | disk | `ccx53` (600 GB) kullan, `--depth=1` zaten açık |
| `m bacon` OOM (`posix_spawn`) | RAM | `-j` düşür (`JOBS=8`), swap ekle |
| `java: command not found` | JDK | Ubuntu 24.04'te `openjdk-21-jdk` |
| `rclone: config not found` | base64 geçmedi | `RCLONE_CONF_B64` > 100 KB ise kısalt (sadece gdrive remote) |
| kernel yerleşmedi | tarball düzeni farklı | `tar -tf` ile bak; script `boot.img`/`Image`+`dtb` desenlerinin ikisini de arar |
| `lpmake: not found` | host araçları derlenmedi | `cd $SRC && m lpmake lpunpack` çıktısını incele (host java/clang) |
| AP audit `clean` değil | eksik stok üye | stok AP'nin tam olduğunu doğrula (`misc.bin`, `*-verified.img`, `meta-data/fota.zip`) |

## 7. Maliyet kontrolü

- Derleme bitince sunucu **otomatik silinir** (script).
- `--keep` ile saklarsanız saatlik ücret işlemeye devam eder.
- ccache diski sunucuyla birlikte gider; kalıcı cache için 100 GB volume
  bağlayıp `CCACHE_DIR`'ı oraya alın (ikinci build ~%60 daha hızlı).

## 8. "PC'de hiçbir şey kurmak istemiyorum" modu

Bu modda gereken tek şey tarayıcı:

1. Hetzner konsolunda API token oluştur (tarayıcı).
2. rclone config'i Drive için bir kez oluştur (tarayıcı + OAuth) — ya da
   `cloud-init` içine base64 olarak ver.
3. Sunucuyu Hetzner **web konsolundan** açıp `cloud/remote-build.sh`'i
   tek satırla çalıştır:

```bash
curl -sL https://raw.githubusercontent.com/<kullanici>/InfinityX-A155F/<dal>/cloud/remote-build.sh -o /root/rb.sh
bash /root/rb.sh
```

Hatta hiç terminal istemiyorsanız: Hetzner'de sunucu açarken "Cloud config"
alanına `cloud/cloud-init.yaml` dosyasını (değişkenleri doldurarak) yapıştırın
→ sunucu açılır, derler, Drive'a yükler.
