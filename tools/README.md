# tools/ — yardımcı araçlar

Script'lerin ihtiyaç duyduğu ama dağıtımlarda standart olmayan araçlar.

## 1. `lpunpack` / `lpdump` (super.img parçalama)

Ubuntu'da hazır paket yok. Üç seçenek:

```bash
# A) AOSP prebuilt (en hızlı)
mkdir -p tools/bin
curl -L -o tools/bin/lpunpack https://github.com/MTK-Smartphone-Toolbox/lpunpack/releases/latest/download/lpunpack
chmod +x tools/bin/lpunpack
# lpdump genelde aynı arşivde gelir

# B) Kaynaktan derle (AOSP system/core/libsparse + fs_mgr)
git clone https://android.googlesource.com/platform/system/core
git clone https://android.googlesource.com/platform/system/fs_mgr
# (NDK/clang ile: liblp, libsparse, lpunpack)

# C) Python alternatifi (salt-okunur inceleme)
pip install lpunpack-py   # varsa
```

`05-make-super.py` için **`lpmake`** gerekir (paketleme yönü):

```bash
# AOSP prebuilt veya:
sudo apt install android-sdk-libsparse-utils   # simg2img/img2simg
# lpmake: AOSP prebuilt binary kullanın (tools/bin/lpmake)
```

## 2. Diğer

| Araç | Paket |
|---|---|
| `simg2img`, `img2simg` | `android-sdk-libsparse-utils` |
| `unpack_bootimg`, `mkbootimg` | `pip install mkbootimg` veya AOSP prebuilt |
| `avbtool` | AOSP `external/avb` (python3 avbtool.py) |
| `mtkclient` | `pip install mtkclient` (son çare kurtarma) |
| `lz4` | `apt install lz4` |
| `adb`, `fastboot` | `android-tools-adb`, `android-tools-fastboot` |

## 3. `bin/` içeriği git'e girmez

`tools/bin/*` ikili dosyalar repoya eklenmez (`.gitignore`), her ortamda
yeniden indirilir. Bu bilinçli: platforma özgü binary'ler repoyu şişirir.
