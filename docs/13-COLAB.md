# 13 — Google Colab ile ne yapılır, ne yapılamaz

> **Güncel karar (2026-11-28):** Kullanıcı kendi PC'sinde **WSL2** ile derleyecek
> → `docs/14-WSL2-DERLEME.md`. Bu belge yalnızca Colab'ın ne yapabildiğini ve
> PC'siz senaryodaki yedek yolu kaydeder (D0 paketleme hâlâ geçerli bir sınav).

Kullanıcı kararı: **Hetzner yok, ücret yok → Colab.** Bu belge Colab'ın sınırını
sayıyla koyar ve sınırın içinde kalan işi tarif eder.

## 1. Aritmetik (neden tam derleme Colab'a sığmaz)

| Kalem | Boyut |
|---|---|
| Infinity-X 17 kaynak ağacı (`repo sync --depth 1 -c`) | ~110–140 GB |
| `out/target/product/a15` (`m bacon`, GApps dahil) | ~90–140 GB |
| ccache (isteğe bağlı) | 20–50 GB |
| **Gereken** | **≥ 210 GB, rahat çalışma için ~300 GB** |
| **Colab ücretsiz disk** | **~107 GB** (senin eski log: 107,6 GiB) |
| Colab Pro / Pro+ disk | ~166 / ~225 GB |

`repo sync` tek başına disk doldurur; `m bacon` hiç başlamaz. Bu bir yapılandırma
sorunu değil, kota sorunudur — `--depth 1`, `--partial-clone`, `rm -rf .repo`
hepsi denenmiş kısıntılardır ve 107 GB'a inmez.

## 2. Colab'ın *yapabildiği* ve bu projede işe yarayan kısım

`cloud/colab/infinityx_a15_build.ipynb` (hücreler sırayla):

| # | İş | Süre | Disk tepe |
|---|---|---:|---:|
| 1 | Ortam denetimi, mod kararı | sn | — |
| 2 | Drive bağla, kit deposunu klonla | 1 dk | ~50 MB |
| 3 | `lz4`, `simg2img`, **statik `lpmake/lpdump/lpunpack`** | 2 dk | ~30 MB |
| 4 | Stok zip → AP tar → imajlar → `super` → mantıksal bölümler | ~20 dk | ~35 GB |
| 5 | **2933 blob** çıkar + denetle + `vendor-tree.tar.gz` Drive'a | ~25 dk | ~5 GB |
| 6 | Kernel tar → `prebuilts/boot.img` (+ stok `vendor_boot`, `dtbo`) | 1 dk | 130 MB |
| 7 | **D0: stok-eşdeğer AP tar** (Odin sınavı) | ~25 dk | ~45 GB |
| 8 | Drive'a kopyala + özet | 5-15 dk | — |

Toplam ~**60–75 dk**, Drive'da ~**12 GB** boşluk yeter.

> Statik `lpmake/lpdump/lpunpack` bu repoda **doğrulandı**: 8 MB'lık bir super
> oluşturuldu, `lpdump` ile okundu, `lpunpack` ile geri açıldı → **byte-exact**.
> Yani AOSP ağacı olmadan `super.img` üretmek mümkün; Colab'da araç derlemek
> gerekmiyor.

### D0 neden önemli

Bugüne kadar üretilen hiçbir AP tar **cihazda denenmedi**. D0, paketleyicinin
(`05-make-ap-tar.py`) ürettiği tar'ın Odin tarafından gerçekten kabul edildiğini
kanıtlar: **hiçbir imaj değişmez**, tüm üyeler stok AP'den gelir (`super.img`
dahil). Yani:

- Yanlış giderse sonuç stok ROM'un aynısıdır (veri kaybı beklenmez, yine de yedek al),
- Doğru giderse elimizde "bu boru hattı flashlanabilir" kanıtı olur,
- Ondan sonra `super.img`'yi kaynak derlemesiyle değiştirmek tek adım kalır.

## 3. Derleme makinesi: gerçek seçenekler

| Seçenek | Disk | Ücret | Durum |
|---|---|---|---|
| **Google Cloud $300 deneme kredisi** (90 gün) | 400 GB SSD | **0 €** (krediden ~$3–5 yanar) | ✅ Önerilen. Kart doğrulaması ister, çekim yapmaz |
| Azure $200 kredisi (30 gün) | 400 GB | 0 € | ✅ Alternatif, süresi kısa |
| Oracle Always Free | 200 GB | 0 € (süresiz) | ❌ **ARM** — AOSP'nin clang/lptools x86 ön-derlemeleri yok |
| Colab Pro+ | 225 GB | paralı | ❌ 260 GB gereksinimin altında + 24 saat limiti |
| Hetzner CCX53 | 600 GB | ~2–3 €/derleme | ⛔ Kullanıcı reddetti |
| **Kartsız + ücretsiz + 250 GB x86** | — | — | ❌ Böyle bir hizmet yok |

Sen "kart istemiyorum" dersen cevap net: kaynak derlemesi **ertelenir**, D0 ve
blob hazırlığı yine tamamlanır — çünkü onlar Colab'da sığıyor.

## 4. Colab'da nasıl çalıştırılır

1. Colab'da **File → Upload notebook** → `cloud/colab/infinityx_a15_build.ipynb`
2. **Runtime → Change runtime type → CPU** (GPU gerekmez)
3. **Runtime → Run all**
4. Hücre 2'de Drive izni ister → izin ver (Drive zaten bağlı hesap)
5. Hücre 7 bitince `AP_SM-A155F_D0_stock-verify_A155FXXS7CYG4.tar` + `.audit.txt`
   + `.SHA256SUMS.txt` Drive'da `builds/colab-D0-<tarih>/` altına düşer

Kopma olursa: **Runtime → Restart** → hücre 3'ten devam (Drive'daki
`vendor-tree.tar.gz` ve `prebuilts` korunur, baştan indirme yok).

## 5. D0'ı cihaza atma (Odin)

1. Telefonu **Download mode**: kapalıyken `Ses Açma + Ses Kısma` basılı tut, USB'ye tak
2. Odin 3.14.x → **AP** alanına `.tar` dosyasını seç (sadece AP; BL/CP/CSC'ye dokunma)
3. **Options:** `Auto Reboot` ✅, `F. Reset Time` ✅, `Nand Erase` ❌, `Repartition` ❌
4. **Start** → cihaz kendini yeniden başlatır

Bu adım başarılıysa bir sonraki turda aynı hattan **kaynak derlemesinden gelen
`super.img`** geçer.

## 6. VM bulunduğunda ne olacak (tek tur)

```bash
# 1) repo sync (~40 dk, 400 GB disk)
repo init --no-repo-verify --git-lfs -u https://github.com/ProjectInfinity-X/manifest -b 17 \
     -g default,-mips,-darwin,-notdefault
repo sync -c -j$(nproc) --no-clone-bundle --optimized-fetch

# 2) Colab'ın hazırladığı ağacı geri koy (blob çıkarma turu atlanır)
git clone --depth 1 https://github.com/MuhammedAliMizrakTR/InfinityX-A155F.git kit
cp -a kit/device/samsung/a15 device/samsung/a15
cp -a kit/vendor/samsung/a15 vendor/samsung/a15
# Drive'dan vendor-tree.tar.gz → vendor/samsung/a15/proprietary/

# 3) derle (~2-4 saat)
source build/envsetup.sh && lunch infinity_a15-userdebug && WITH_GAPPS=true m bacon -j$(nproc)

# 4) paketle (~25 dk)
python3 kit/scripts/05-make-super.py --from-out out/target/product/a15 --out out/images/super.img
python3 kit/scripts/05-make-ap-tar.py --images out/images \
    --stock-ap .work/stock/ap/AP_A155FXXS7CG4_....tar --out AP_InfinityX-A17_bakasu.tar
```

Google Cloud deneme kredisi seçilirse **aynı** `cloud/userdata.yaml` kullanılır:
GCE'de VM oluştururken **Automation → Startup script** değil,
**Metadata → `user-data`** alanına yapıştırılır (Ubuntu imajları cloud-init
çalıştırır). Sunucu açıldığında geriye `http://<IP>:8080` panelini izlemek kalır.
Makine tipi: `e2-standard-8` (8 vCPU / 32 GB) + **400 GB** `pd-ssd` disk;
yeni hesaplarda varsayılan 8 vCPU kotası buna tam yeter.
