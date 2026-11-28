# vendor/samsung/a15

| Dosya | Durum | Açıklama |
|---|---|---|
| `proprietary-files.txt` | **elle** düzenlenir | 2933 blob'un listesi (ekteki liste ile birebir aynı) |
| `a15-vendor.mk` | **otomatik** | `scripts/gen-vendor-makefiles.py` üretir — elle düzenlemeyin |
| `BoardConfigVendor.mk` | **otomatik** | aynı script |
| `props/props.mk` | **elle** | IMS/kamera/stabilite property'leri |
| `extract-files.sh` | **elle** | klasik `extract_utils` yolu (blob'lar yerindeyken, modül tabanlı makefile üretir) |
| `setup-makefiles.sh` | **elle** | `extract_utils` makefile üreticisi |
| `proprietary/` | **git'e girmez** | blob'lar stok ROM'dan çıkarılır (`scripts/03-extract-blobs.sh`) |

## Blob'ları çıkar

```bash
sudo -E bash scripts/03-extract-blobs.sh
python3 scripts/verify-blobs.py --stock .work/stock/mnt \
    --report .work/reports/blob-coverage.md
```

## Makefile üretimini yenile

```bash
python3 scripts/gen-vendor-makefiles.py \
  --list vendor/samsung/a15/proprietary-files.txt \
  --out  vendor/samsung/a15
```

Üretilen `a15-vendor.mk` (özet):

| Hedef | Blob |
|---|---:|
| `$(TARGET_COPY_OUT_VENDOR)` | 2841 |
| `$(TARGET_COPY_OUT_SYSTEM_EXT)` | 47 |
| `$(TARGET_COPY_OUT_SYSTEM)` | 36 |
| `$(TARGET_COPY_OUT_ODM)` | 9 |

## Klasik yol (isteğe bağlı)

`extract_utils` blob'ları ELF başlığından okuyup `BUILD_PREBUILT` modülleri
üretir (32/64 ayrımı, `LOCAL_MODULE` isimleri). Aynı sonucu verir; ama
blob'ların yerinde olmasını gerektirir:

```bash
cd ~/infinity-x
./vendor/samsung/a15/extract-files.sh .
./vendor/samsung/a15/setup-makefiles.sh
```
