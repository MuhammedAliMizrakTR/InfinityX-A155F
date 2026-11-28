# 01 — Infinity-X 17 kaynağını çekmek

## Sürüm haritası

| Infinity-X | Android | Manifest dalı |
|---|---|---|
| 4.2 | 17 | `17` ← **bizim dal** |
| 4.1 | 17 | `17` |
| 3.x | 16 | `16` |
| 2.x | 15 | `15` |

Manifest: <https://github.com/ProjectInfinity-X/manifest> (varsayılan dal `17`).

## Donanım

| | Minimum | Önerilen |
|---|---|---|
| Disk | 350 GB | 500 GB SSD |
| RAM | 16 GB (+16 GB swap) | 32 GB |
| CPU | 8 çekirdek | 16+ çekirdek |
| Süre (ilk sync) | 4-8 saat | 1-3 saat |

## Bağımlılıklar (Ubuntu 22.04/24.04)

```bash
sudo apt update && sudo apt install -y \
  git-core gnupg flex bison build-essential zip curl zlib1g-dev \
  libc6-dev-i386 libncurses-dev lib32ncurses5-dev x11proto-core-dev \
  libx11-dev lib32z1-dev libgl1-mesa-dev libxml2-utils xsltproc unzip \
  fontconfig python3 python3-pip rsync ccache openjdk-21-jdk lz4 \
  android-sdk-libsparse-utils android-tools-adb android-tools-fastboot \
  imagemagick
```

`repo` aracı:

```bash
mkdir -p ~/bin && curl -s https://storage.googleapis.com/git-repo-downloads/repo > ~/bin/repo
chmod +x ~/bin/repo && export PATH="$HOME/bin:$PATH"
```

## Sync (bu repodaki script ile)

```bash
bash scripts/01-sync.sh            # ilk sync
bash scripts/01-sync.sh --resume   # koptuysa devam
```

Script şunları yapar:

1. `repo init -u https://github.com/ProjectInfinity-X/manifest -b 17 -g default,-mips,-darwin,-notdefault`
2. `local_manifests/a15.xml` dosyasını `.repo/local_manifests/` altına koyar.
3. `device/samsung/a15` ve `vendor/samsung/a15` için bu repoya **symlink** kurar
   (böylece ağaçta tek kopya olur, düzenlemeler anında yansır).
4. `repo sync -c -j$(nproc)`.

Elle yapmak isteyenler için aynı komutlar:

```bash
mkdir -p ~/infinity-x && cd ~/infinity-x
repo init --no-repo-verify --git-lfs \
  -u https://github.com/ProjectInfinity-X/manifest -b 17 \
  -g default,-mips,-darwin,-notdefault
git clone --depth=1 https://github.com/<sen>/InfinityX-A155F .repo/local_manifests-kit
cp .repo/local_manifests-kit/local_manifests/a15.xml .repo/local_manifests/
ln -s "$PWD/.repo/local_manifests-kit/device/samsung/a15" device/samsung/a15
ln -s "$PWD/.repo/local_manifests-kit/vendor/samsung/a15"  vendor/samsung/a15
repo sync -c -j16 --fail-fast --no-clone-bundle --no-tags
```

## `device.mk` beklentileri (Yol B)

| Değişken | Nerede | Değer |
|---|---|---|
| `INFINITY_MAINTAINER` | `infinity_a15.mk` | `"A155F-bringup"` |
| `WITH_GAPPS` | ortam | `true` (GApps) / `false` (vanilla) |
| `TARGET_HAS_UDFPS` | `infinity_a15.mk` | `false` (yan tuş okuyucu) |
| `TARGET_FORCE_PREBUILT_KERNEL` | `BoardConfig.mk` | `true` (kernel Drive'dan) |

Lunch hedefi: **`infinity_a15-userdebug`** (`AndroidProducts.mk`).

## Sık karşılaşılan hatalar

| Hata | Sebep / çözüm |
|---|---|
| `repo: command not found` | `~/bin` PATH'te değil |
| `fatal: could not read Username` | özel depo; HTTPS + token ya da SSH kullan |
| `error: no remote 'github'` | `local_manifests/*.xml` içinde `name`'e tam URL yaz (bizde öyle) |
| `ninja: error: unknown target 'droid'` | `source build/envsetup.sh` yapılmamış |
| `Jack server` / `Java heap` | `export _JAVA_OPTIONS="-Xmx8g"`, `openjdk-21` doğru mu? |
| `vendor/samsung/a15/proprietary` boş | `scripts/03-extract-blobs.sh` çalıştırılmamış |
| `super partition size exceeded` | `docs/07-BUILD.md` → bölüm boyutu bölümü |
| `soong: unknown module simguard` | `device/samsung/a15` symlink'i kırık |

## Doğrulama

```bash
cd ~/infinity-x
source build/envsetup.sh
lunch infinity_a15-userdebug
get_build_var TARGET_PRODUCT          # infinity_a15
get_build_var TARGET_DEVICE           # a15
get_build_var TARGET_COPY_OUT_VENDOR  # vendor
```

Bu üç satır doğruysa ağaç yerine oturmuş demektir.
