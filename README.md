# InfinityX A155F — unofficial bring-up kit

**Hedef cihaz:** Samsung Galaxy A15 4G — `SM-A155F` / `a15` / MediaTek **MT6789**
(Helio G99) / One UI 15 tabanı (`A155FXXS7CYG4`) / kernel **5.10.226 GKI**
**ROM:** Project Infinity-X **4.2** (Android **17**), unofficial
**Çıktı:** Odin ile flash edilebilir **AP tar**

> ⚠️ Önce şu netleşsin: `A155F` bir **Samsung** model kodudur, Infinix değil.
> Blob listesindeki `lib_SamsungRec`, `vendor.samsung.hardware.camera.provider@4.0`,
> `com.samsung.android.biometrics.*.apex` ve Odin AP sözleşmesi bunu kanıtlıyor.
> Tüm isimlendirme buna göre yapıldı (`docs/00-KARARLAR.md` §1).

---

## Ne var bu repoda?

| Bileşen | Yol | Durum |
|---|---|---|
| Cihaz ağacı (Infinity-X 17) | `device/samsung/a15/` | ✅ yazıldı |
| Vendor ağacı (2933 blob) | `vendor/samsung/a15/` | ✅ liste + üretilmiş makefile |
| Blob çıkarma + çapraz denetim | `scripts/02`, `03`, `verify-blobs.py` | ✅ |
| super.img üretimi (gerçek lp yerleşimi) | `scripts/05-make-super.py` | ✅ |
| **AP tar paketleyici (Odin)** | `scripts/05-make-ap-tar.py` | ✅ |
| SIM düşmesi watchdog'u (sistem uygulaması) | `device/samsung/a15/apps/SimGuard/` | ✅ |
| SIM watchdog (root modülü) | `modules/simfix/` | ✅ |
| Kamera/biometri köprü tasarımı | `tools/bridge/`, `docs/05` | 📐 tasarım |
| OrangeFox recovery derleme | `recovery/build-orangefox.sh` | ✅ script |
| Dokümantasyon (10 belge, TR) | `docs/` | ✅ |
| Blob'ların kendisi | `vendor/samsung/a15/proprietary/` | ❌ stok ROM'dan çıkarılır |
| Kernel imajları | `device/samsung/a15/prebuilts/` | ❌ Drive'dan konur |

**Repoda ikili dosya yok** — telif ve boyut nedeniyle. Her ikili, kendi stok
yazılımınızdan script'lerle üretilir. Bu, yeniden üretilebilirliğin şartı.

---

## Hızlı başlangıç — Yol A (GSI + stok vendor → AP tar)

```bash
source scripts/env.sh

bash scripts/00-fetch-gsi.sh          # Infinity-X 4.2 GSI (sha256 pinli)
bash scripts/02-unpack-stock.sh       # stok ROM -> super -> parçalar
sudo -E bash scripts/03-extract-blobs.sh

python3 scripts/05-make-super.py --parts .work/stock/parts \
  --gsi .work/gsi/Infinity-X-4.2-GSI_treble_arm64-ab-GAPPS-Official-20261120.img \
  --out .work/images/super.img

# boot/vendor_boot/dtbo: Drive'daki kernel paketi veya stok AP
mkdir -p .work/images
cp .work/kernel/boot.img .work/kernel/vendor_boot.img .work/stock/images/dtbo.img .work/images/

python3 scripts/05-make-ap-tar.py --images .work/images \
  --stock-ap .work/stock/ap/AP_A155FXXS7CYG4_..._OS15.tar \
  --userdata .work/stock/parts/userdata.img \
  --out .out/AP_SM-A155F_InfinityX-infinityx-A17_bakasu_A155FXXS7CYG4.tar
```

Sonra: `docs/08-AP-TAR-ODIN.md` §4 (paket doğrulama) → §5 (Odin).

## Hızlı başlangıç — Yol B (kaynaktan)

```bash
bash scripts/01-sync.sh               # Infinity-X 17 manifest + local manifest
bash scripts/04-build-rom.sh          # lunch infinity_a15-userdebug && m bacon
```

---

## Kararlar (özet)

| Konu | Karar | Gerekçe |
|---|---|---|
| Cihaz | Samsung SM-A155F / a15 / MT6789 | blob + Odin kanıtı |
| Strateji | Yol A birincil, Yol B paralel | A bugün flash edilebilir, B gerçek ROM |
| **Samsung Camera** | **v1'de yok** — GCam/Aperture | One UI framework'ü olmadan imkânsız (`docs/05`) |
| **RAW/GCam** | HAL ilan ediyorsa açılır; ölçüm zorunlu | `scripts/camera-caps.sh` |
| **Recovery** | **OrangeFox** (TWRP 12.1) + ROM'da AOSP recovery | Samsung MTK'da fastboot yok, zip flash gerekli |
| Bloblar | 2933 dosyanın **tamamı** | seçici taşıma zinciri kırar |
| Veri | varsayılan **temiz kurulum** | FBE anahtar uyuşmazlığı |
| Paket | plain tar, md5 söküğü yok, sha256 ayrı | Drive'daki çalışan format |

### Dürüst uyarı: en yüksek iki risk

1. **RIL/telefon:** vendor yalnız `vendor.samsung.hardware.radio@2.x` sunuyor;
   AOSP `android.hardware.radio` arar. Kamera/biyometride olduğu gibi burada da
   köprü gerekebilir. Ölçüm: `scripts/06-device-check.sh --full`
   → `dumpsys telephony.registry`. Çalışmıyorsa yedek plan One UI debloat.
2. **Kamera/biyometri:** arayüz uyuşmazlığı. Köprü projesi: `tools/bridge/camera/`.

Bu iki maddeyi "çalışıyor" diye sunmak yanlış olur; **ölçülene kadar
"bilinmiyor"** kabul ediyoruz (`docs/09-TEST-PLANI.md`).

---

## İlk build'i almadan önce sizden gerekenler

1. **Stok ROM** (`SAMFW.COM_SM-A155F_XSG_A155FXXS7CYG4_fac.zip`) → `scripts/02`.
2. **Kernel paketi** (`stock_optimized_5.10.226_..._GKI.tar`) → `prebuilts/`.
3. `lpdump`/`lpunpack`/`lpmake` araçları (`tools/README.md`).
4. Cihazda **bootloader kilidi açık** + `KG State: Checking` (bekleme bitmiş).
5. Cihazda USB hata ayıklama (ilk boot doğrulaması için).

---

## Doküman haritası

| Belge | İçerik |
|---|---|
| `docs/00-KARARLAR.md` | mimari kararlar + kanıtlar |
| `docs/01-KAYNAK-SYNC.md` | Infinity-X 17 kaynağı, local manifest |
| `docs/02-STOK-ROM-BLOB.md` | fac.zip → AP → super → blob |
| `docs/03-CROSSCHECK-RAPORU.md` | 2933 blob'un çapraz denetimi |
| `docs/04-OZELLIKLER-VE-YAMALAR.md` | SIM/VoLTE/BT/WiFi/stabilite |
| `docs/05-SAMSUNG-KAMERA.md` | Samsung Camera + RAW fizibilitesi |
| `docs/06-RECOVERY.md` | OrangeFox kararı ve derlemesi |
| `docs/07-BUILD.md` | kaynak derleme, bölüm boyutları |
| `docs/08-AP-TAR-ODIN.md` | AP tar + Odin + hata kalıpları |
| `docs/09-TEST-PLANI.md` | kabul kriterleri |
| `docs/10-RISK-VE-GERI-DONUS.md` | tuğla senaryoları, rollback |

## Lisans

Kod: Apache-2.0. Blob'lar ve Samsung imajları kendi sahiplerinin lisansına
tabidir; bu repo onları **içermez**, yalnızca çıkarma araçlarını sağlar.
