# 10 — Riskler ve geri dönüş planı

## 1. Risk matrisi

| # | Risk | Olasılık | Etki | Azaltma |
|---|---|---|---|---|
| R1 | RIL/telefon AOSP'de çalışmaz | **Orta-Yüksek** | ROM "telefonsuz" kalır | Ölçüm (`docs/04` §0) + radyo köprüsü; yedek plan One UI debloat |
| R2 | Kamera görünmez (provider köprüsü yok) | **Yüksek** | GCam/RAW imkânsız | Aperture/GCam + köprü projesi; "kamera yok" beklentisiyle yayınla |
| R3 | Biyometri çalışmaz | **Yüksek** | Parmak izi/yüz yok | Köprü (M3); aksi halde PIN/desen |
| R4 | super boyutu yetmez | Orta | Derleme durur | vanilla build, GApps'siz |
| R5 | AVB/vbmeta uyuşmazlığı → boot loop | Orta | Cihaz açılmaz | `vbmeta` flags 3; stok vbmeta ile dönüş |
| R6 | Yanlış bölüme yazım (preloader/modem) | Düşük | **Tuğla** | AP tar'ına asla BL/CP/preloader koymayız |
| R7 | Veri şifreleme uyuşmazlığı | Yüksek (veri korunursa) | `/data` bozulur | Varsayılan temiz kurulum |
| R8 | GSI + A14 vendor uyumsuzluğu | Orta | boot loop | bilinen çalışan GSI sürümüne pin (sha256) |
| R9 | Isınma/pil | Orta | Kullanım keyfi düşer | stok thermal blob'ları korunur |
| R10 | 6 saat SIM düşmesi sürer | Orta | Kesintisiz kullanım bozulur | SimGuard + soak testi |

## 2. Tuğla senaryoları ve kurtarma

### A. Sadece boot loop (download modu var) — %95 durum
```bash
# Odin: stok BL + AP + CP + CSC (CSC_ = veri siler)
# Bu her zaman çalışır; bootloader imzalıdır.
```

### B. Recovery açılmıyor, download açılıyor
Aynı: stok AP ile dön. Ardından `HOME_CSC` ile veri koruyarak.

### C. Siyah ekran, download yok, cihaz tepkisiz
MTK **BROM/Preloader** modu (son çare):

```bash
pip install mtkclient
python -m mtkclient gui                 # veya
python -m mtkclient r boot preloader.bin
```
Gerekli: `preloader_a15.bin` **stok firmware'den** (kendi cihazının
preloader'ı — başka cihazınkiyle açma!). Cihazı USB'ye takarken
**Ses Kısma + Ses Açma + Güç** ile BROM'a zorla.

> BROM modu Samsung'da genelde kapalıdır (secure boot). Çalışmıyorsa
> yetkili servis / JTAG. Bu yüzden `preloader`/`lk` bölümlerine **hiç**
> dokunmuyoruz.

## 3. Veri kurtarma

| Durum | Yol |
|---|---|
| ROM açılıyor, veri lazım | OrangeFox → `adb pull /data/media/0` (şifreliyse PIN ile) |
| ROM açılmıyor, veri lazım | OrangeFox → MTP ile kopyala |
| `/data` bozuk | `fastboot -w` karşılığı yok → OrangeFox "Format Data" (veri gider) |

## 4. Geri dönüş paketi (her zaman hazır tut)

```
rollback/
  BL_A155FXXS7CYG4_....tar.md5      # stok bootloader
  AP_A155FXXS7CYG4_....tar.md5      # stok AP (system/vendor her şey)
  CP_A155FXXS7CYG4_....tar.md5      # modem
  CSC_A155FXXS7CYG4_....tar.md5     # bölge (veri siler)
  HOME_CSC_A155FXXS7CYG4_....tar.md5 # bölge (veri korur)
```
Bunlar `SAMFW.COM_SM-A155F_XSG_A155FXXS7CYG4_fac.zip` içinden çıkar ve
**asla** silinmez. md5: `bea1131d9bddabc5630411a982059b57`.

## 5. Yasal / Garanti notu

- Bootloader kilidi açmak **garantiyi** ve **Knox**'u (Samsung Pay, Secure
  Folder, bazı banka uygulamaları) kalıcı olarak etkiler.
- Bu ROM **resmî değildir**; "unofficial" olarak etiketlenir.
- Samsung imzalı blob'ların yeniden dağıtımı lisans koşullarına tabidir:
  bu repo **blob içermez**, yalnızca cihazın kendi stok yazılımından
  çıkarma script'lerini içerir.

## 6. Yayın öncesi son kontrol

- [ ] `05-make-ap-tar.py` audit: `VERDICT: clean`
- [ ] 19 üye, `plain tar`, md5 footer yok
- [ ] sha256 `.SHA256SUMS.txt` üretildi
- [ ] `rollback/` klasörü hazır
- [ ] `docs/09` test tablosu cihazda dolduruldu (ölçüldü!)
- [ ] Bilinen çalışmayanlar yayın notunda yazıldı (kamera/biometri/IMS)
