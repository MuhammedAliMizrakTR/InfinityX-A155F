# Tamamen ücretsiz bulut seçenekleri — gerçek sayılar

> Özet: **süresiz bedava + bu işi yapan** makine yok. En yakın iki gerçek:
> **Google Cloud $300 deneme** (90 gün, 16-32 vCPU ile 1-2 saatte biter) ve
> **Oracle Always Free ARM** (süresiz ama 4 çekirdek → 10-16 saat).

## Gereksinim (bu ROM için)

| Kaynak | Minimum | Rahat |
|---|---|---|
| Disk | 300 GB | 500 GB SSD |
| RAM | 16 GB | 32-64 GB |
| CPU | 4 | 16-32 vCPU |
| Süre | ~4 saat | ~1,5 saat |

## Karşılaştırma

| Platform | RAM | Disk | Süre | Bedava mı | Sonuç |
|---|---|---|---|---|---|
| **GCP e2-standard-16** | 64 GB | 500 GB | 96 sa | **$300 kredi / 90 gün** | ✅ Bir derleme ~$4-6 |
| **Azure B16ms** | 64 GB | 512 GB | — | $200 kredi / 30 gün | ✅ Benzer |
| **Oracle A1 (Always Free)** | 24 GB | 200 GB | ∞ | **süresiz** | ⚠️ 10-16 saat, disk sınırda |
| Hetzner AX41 | 64 GB | 1 TB | ∞ | €40/ay | ✅ En stabil (ücretli) |
| Colab Pro+ | 52 GB | ~150 GB | 12 sa | — | ❌ oturumda silinir |
| Kaggle | 30 GB | 20 GB | 12 sa | — | ❌ disk yok |
| GitHub Actions | 16 GB | 14 GB | 6 sa | — | ❌ disk yok |

## Plan A — Google Cloud (önerilen)

### 1) WSL'de gcloud kur (tek seferlik)

```bash
curl -fsSL https://sdk.cloud.google.com | bash
exec -l $SHELL
gcloud init          # tarayıcıda Google hesabı
gcloud auth login
```

### 2) VM oluştur

```bash
PROJECT=$(gcloud config get-value project)
ZONE=europe-west4-a        # İstanbul'a en yakın

gcloud compute instances create a15 \
  --project=$PROJECT --zone=$ZONE \
  --machine-type=e2-standard-16 \
  --image-family=ubuntu-2204-lts --image-project=ubuntu-os-cloud \
  --boot-disk-size=500GB --boot-disk-type=pd-ssd \
  --metadata=startup-script='#!/bin/bash
apt-get update -qq
apt-get install -y -qq git curl python3 unzip zip rsync bc bison build-essential ccache flex g++-multilib gcc-multilib gperf imagemagick lib32readline-dev lib32z1-dev libelf-dev liblz4-tool libsdl1.2-dev libssl-dev libxml2 libxml2-utils lzop pngcrush schedtool squashfs-tools xsltproc zlib1g-dev openjdk-21-jdk-headless'
```

> Maliyet: VM ~$0.55/saat → 3 saat ≈ **$1,7**. Disk 500 GB ≈ $0,09/saat.
> Bir tam derleme (sync + build + package) ≈ **$5-8**. $300 kredi ≈ **35-50 derleme**.

### 3) Bağlan

```bash
gcloud compute ssh a15 --zone=europe-west4-a
```

### 4) VM içinde

```bash
git clone -b arena/d8424e6a-infinityx-a155f \
  https://github.com/MuhammedAliMizrakTR/InfinityX-A155F a15-kit
cd a15-kit
bash scripts/40-cloud-vm.sh --check    # RAM/disk doğrula
bash scripts/40-cloud-vm.sh --deps     # eksik paketler (idempotent)
```

### 5) Stok ROM'u yükle (blob'lar için)

Kendi makinen (WSL) içinde, yeni bir terminalde:

```bash
gcloud compute scp --zone=europe-west4-a \
  ~/a15-in/*.zip a15:~/a15-in/ --recurse
```
> ~5 GB; 30 Mbps upload ile ~25 dk. **Blob'ları hazır göndermek daha hızlı:**
> ```bash
> tar -C ~/infinity-x/vendor/samsung/a15 -czf /tmp/proprietary.tar.gz proprietary
> gcloud compute scp /tmp/proprietary.tar.gz a15:~/
> # VM'de: tar -C ~/infinity-x/vendor/samsung/a15 -xzf ~/proprietary.tar.gz
> ```

### 6) Tam hat

```bash
bash scripts/08-wsl-build.sh --sync      # repo init + sync (~40-70 dk)
bash scripts/08-wsl-build.sh --blobs     # blob çıkarma/doğrulama
bash scripts/08-wsl-build.sh --build      # lunch + m bacon
bash scripts/08-wsl-build.sh --package    # super.img + AP tar
```

veya tek komut:

```bash
nohup bash -c 'bash scripts/08-wsl-build.sh --sync --blobs --build --package' \
  > ~/build.log 2>&1 &
tail -f ~/build.log
```

### 7) Çıktıyı indir

```bash
# kendi makinende
gcloud compute scp --zone=europe-west4-a \
  a15:~/a15-out/AP_SM-A155F_*.tar ./
```

### 8) VM'i sil (para durmasın!)

```bash
gcloud compute instances delete a15 --zone=europe-west4-a --quiet
```

> Disk silinmezse aylık ~$45 yazar. `delete` diski de siler.
> Ara çıktıyı saklamak istersen önce `--package` çıktısını indir.

## Plan B — Oracle Always Free (süresiz, yavaş)

4 OCPU / 24 GB RAM, 200 GB blok depolama. Süresiz bedava ama:

- Disk 200 GB: `repo sync --depth=1` + `OUT_DIR` temizliği şart
- 4 ARM çekirdek → tam derleme **10-16 saat**
- ARM'de derleme destekli (Android 11+), ama büyük şans işi
- `swap` 8 GB ekle, `-j3` kullan

Ansible/CLI ile kurulum uzun; pratikte **Plan A'nın $300 kredisi bitince** yedek.

## Bilinen tuzaklar

| Tuzak | Çözüm |
|---|---|
| VM'i silmeyi unutmak | aylık $45+ fatura; iş bitince `delete` |
| 20 GB boot disk seçmek | `--boot-disk-size=500GB` zorunlu |
| `pd-standard` (HDD) kullanmak | `pd-ssd` seç; yoksa derleme 2× yavaş |
| sync sırasında bağlantı kopması | `tmux new -s a15` içinde çalıştır |
| $300 kredi bitmesi | ~50 derleme sonrası; `gcloud billing` ile izle |

---

# Ek: GitHub Student Developer Pack (onaylandı → 72 saat sonra aktif)

Öğrenci doğrulaması geçtiyse sırayla **şunları** al; bu iş için değerli olan ikisi:

## 1) DigitalOcean $200 — ilk tercih

`github.com/settings/education/benefits` → DigitalOcean → "Get access" → hesap bağla.

| Ayar | Değer | Not |
|---|---|---|
| Droplet | **General Purpose · 8 vCPU / 32 GB** | g-8vcpu-32gb |
| Disk | 256 GB dahili + **250 GB volume** | toplam ~500 GB |
| Bölge | **Frankfurt (fra1)** veya Amsterdam | İstanbul'a yakın |
| OS | Ubuntu 24.04 LTS | |

> DO'da 8 vCPU/32 GB droplet ≈ **$0.95/saat** (krediden). 4 saatlik tam iş ≈ $4.

## 2) Azure $100 — yedek

Azure for Students: B16ms (16 vCPU / 64 GB), geçici disk ~600 GB.
`out/`'u geçici diske koy (kalıcı disk kotası düşük):

```bash
export OUT_DIR=/mnt/out
```

## 3) Diğerleri (bu iş için gereksiz ama al)

- JetBrains ürünleri (1 yıl)
- Namecheap domain (1 yıl)
- MongoDB Atlas kredisi
- Copilot (doğrulandıysa)

## Kredi gelince tek komut

```bash
ssh root@<IP>
git clone -b arena/d8424e6a-infinityx-a155f \
  https://github.com/MuhammedAliMizrakTR/InfinityX-A155F a15-kit
cd a15-kit
bash scripts/40-cloud-vm.sh --check && bash scripts/40-cloud-vm.sh --deps
nohup bash -c 'bash scripts/08-wsl-build.sh --sync --blobs --build --package' > ~/b.log 2>&1 &
tail -f ~/b.log
```

## Kredi bitmeden / süresi dolmadan

- Çıktıyı **indir** (`scp`), sonra Droplet'i **destroy** et.
- `out/`'u saklamak istiyorsan Droplet'i "power off" yeterli (disk ücreti devam eder ama az).
