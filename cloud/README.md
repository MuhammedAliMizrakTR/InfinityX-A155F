# cloud/ — PC olmadan derleme

Bu klasör, ROM'u **bulutta** derleyip AP tar'ı doğrudan Google Drive'a
bırakmak için gereken her şeyi içerir. Yerel makinede `repo`, `java`,
`lpunpack` kurmanız gerekmez.

## Neden GitHub Actions tek başına yetmiyor?

AOSP 17 derlemesi için ~**250-400 GB disk**, 32 GB+ RAM, 8+ çekirdek gerekir.
GitHub'ın ücretsiz `ubuntu-latest` runner'ı 14 GB RAM / ~70 GB disk verir →
**derleme sığmaz**. Bu yüzden:

| Yol | Nerede çalışır | Disk | RAM | Ne için |
|---|---|---|---|---|
| **A. Hetzner Cloud** (önerilen) | `provision-hetzner.sh` | 600 GB NVMe | 64-128 GB | **Tam ROM derlemesi** |
| B. Google Colab | `colab/infinityx_a15_build.ipynb` | 70-225 GB | 12-51 GB | Deneme / parça derleme / paketleme |
| C. GitHub Actions (hosted) | `.github/workflows/validate.yml` | 70 GB | 14 GB | Sadece **doğrulama** (lint, üretici testleri, AP paketleyici testi) |
| D. GitHub Actions (self-hosted) | `.github/workflows/cloud-build.yml` | — | — | Kendi bulut VM'inizi runner yaparsanız |
| E. Oracle Cloud Always Free | `provision-oci.sh` | 200 GB | 24 GB | Ücretsiz ama **ARM** (x86 imajı derlenemez) → sadece `lpmake`/paketleme |

## Yol W — **WSL2 (güncel karar)** → `docs/14-WSL2-DERLEME.md`

Kullanıcı kendi PC'sinde derliyor: `scripts/07-wsl-setup.sh` + `scripts/08-wsl-build.sh`.
Bulut yolları (aşağıdakiler) artık yedek.

## Yol 0 — Google Colab (ücretsiz)

`cloud/colab/infinityx_a15_build.ipynb` → stok ROM açma, **2933 blob** çıkarma,
`super.img` üretimi (statik lpmake, AOSP gerekmez), **stok-eşdeğer D0 AP tar**
ve Drive'a yazma. Tam derleme Colab'a sığmaz; sayılar ve gerekçe:
**`docs/13-COLAB.md`**.

## Yol A — Hetzner + tarayıcı (ücretli, isteğe bağlı)

Ayrıntılı tıklama sırası: **`docs/12-VPS-KURULUM.md`**. Özet:

1. Google Cloud'da service account + JSON anahtar (5 dk), Drive klasörünü
   **Görüntüleyici** olarak paylaş.
2. `cloud/gen-userdata.sh` ile cloud-init üret (içinde SA anahtarı base64,
   yükleme oturumları, kernel/gapps seçimi).
3. Hetzner konsolunda **Cloud config** alanına yapıştır → sunucu kendini kurar.
4. `http://<IP>:8080` → canlı durum; sonuç Drive `builds/<tarih>/`.

Service account Drive'a **yazamaz** (0 kota). Bu yüzden çıktı, Arena
tarafında açılan **ön-yetkilendirilmiş resumable oturumla** yüklenir
(`cloud/drive-upload.py`, 256 KiB hizalı parçalar, kesintiden devam).

## Yol A2 — API token'ı olanlar için tek komut

```bash
export HCLOUD_TOKEN=...              # https://console.hetzner.cloud → API token
export RCLONE_CONF_B64=$(base64 -w0 ~/.config/rclone/rclone.conf)
export RCLONE_REMOTE=gdrive:         # rclone remote adı (Drive)
export KERNEL_VARIANT=stock          # stock | bakasu | kernelsunext
export WITH_GAPPS=false              # true → GApps dahil
bash cloud/provision-hetzner.sh
```

Drive'da beklenen klasör: **`InfinityX-A155F`** (dosyalar kökte, adlarında
`adlı dosyanın kopyası` eki olabilir — script desenle bulur).

Ne yapar:

1. `ccx53` (32 vCPU / 128 GB / 600 GB) sunucu açar — maliyet ≈ **0,65 €/saat**
   (3-5 saatlik derleme ≈ 2-3 €).
2. `cloud-init` ile tüm bağımlılıkları kurar (`repo`, JDK 21, ccache, lz4,
   `lpunpack`/`lpmake`, rclone).
3. `cloud/remote-build.sh`'i systemd servisi olarak çalıştırır:
   sync → **AOSP host araçları** (`m lpmake lpdump lpunpack simg2img`) →
   kernel (Drive) → stok ROM → blob çıkarma → `lunch infinity_a15-userdebug` →
   `m bacon` → `super.img` → **AP tar** → Drive'a yükleme.
4. Bitince sunucuyu **otomatik siler** (`--keep` ile saklanır).

İzleme:

```bash
hcloud server ip a15-builder
ssh root@<ip> 'journalctl -u a15-build -f'
ssh root@<ip> 'cat /root/STATUS'
```

Çıktı Drive'da: `InfinityX-A155F/builds/<tarih>/AP_...tar` + `.audit.txt` +
`.SHA256SUMS.txt` + `build.log`.

## Yol B — Google Colab

`colab/infinityx_a15_build.ipynb` → Colab'a yükle → Drive'ı bağla → hücreleri
sırayla çalıştır. Disk denetimi ilk hücrede; 300 GB yoksa uyarıp durur
(Colab Pro+ ~225 GB). Colab **paketleme ve doğrulama** için idealdir
(AP tar üretmek 10-20 dk), tam AOSP derlemesi için sınırda.

## Yol C — GitHub Actions doğrulama

`.github/workflows/validate.yml` her push'ta çalışır (ücretsiz, 2-4 dk):

- `bash -n` tüm script'ler
- `python3 -m py_compile` tüm araçlar
- `gen-vendor-makefiles.py` → 2933 giriş üretiyor mu
- `05-make-ap-tar.py` sahte imajlarla AP tar üretiyor mu (audit `clean` mi)
- `verify-blobs.py` sahte ağaçla çalışıyor mu

Bu, "bulutta derleme başlamadan önce boru hattı sağlam mı" sorusunu cevaplar.

## Gizli bilgiler

| Değişken | Nerede |
|---|---|
| `HCLOUD_TOKEN` | yerel ortam (asla repoya girmez) |
| rclone config (`~/.config/rclone/rclone.conf`) | sunucuya `cloud-init` içinde base64 ile geçer |
| GitHub token | Actions secret (`secrets.GITHUB_TOKEN` otomatik) |

`cloud-init.yaml` içinde **hiçbir token düz metin yoktur**; şablon
`envsubst` ile doldurulur, sunucu `--keep` edilmediği sürece silinir.

## Maliyet özeti

| İş | Süre | Maliyet |
|---|---|---|
| `validate.yml` (her push) | 3 dk | ücretsiz |
| Colab paketleme | 15 dk | ücretsiz |
| Hetzner tam derleme | 4 saat | ≈ 2,60 € |
| Hetzner + ccache (2. derleme) | 1,5 saat | ≈ 1,00 € |

## Sıradaki adım

1. Drive'da `infinityX-A155F` klasörünün yolu netleşsin (`DRIVE_PATH`).
2. `kernel/` altındaki dosyanın adı ve türü (prebuilt `Image` mi, kaynak
   tarball mı) — buna göre `remote-build.sh` kernel adımını seçer.
3. İlk derleme → AP tar → Drive → cihazda ölçüm (`docs/09`).
