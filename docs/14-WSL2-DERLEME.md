# 14 — Windows + WSL2'de gerçek derleme

Karar: **PC'de WSL2 Ubuntu** (600 GB boş alan var, kaynak+çıktı ≈ 285 GB).
Bu belge sırayla yapılacakları verir. Toplam: **5–8 saat** (donanıma göre).

```
Windows (PowerShell)      WSL2 (Ubuntu)                sonuç
────────────────────      ─────────────                ─────
wsl --install          →  apt + repo + ccache      →   hazır ortam
.wslconfig             →  repo sync (~100 GB)      →   kaynak ağacı
PowerShell: uyku=kapalı→  stok aç + 2933 blob      →   vendor ağacı
                          m bacon (3-6 saat)       →   ROM zip + imajlar
                          05-make-super + AP tar   →   AP_*.tar  ← Odin
```

## 1. Windows tarafı (PowerShell, yönetici)

```powershell
# 1) WSL2 + Ubuntu 24.04
wsl --install -d Ubuntu-24.04
wsl --update
wsl -l -v            # VERSION sütunu 2 olmalı; 1 ise: wsl --set-version Ubuntu-24.04 2

# 2) PC uyumasın (derleme gece sürer)
powercfg /change standby-timeout-ac 0
powercfg /change hibernate-timeout-ac 0
powercfg /change monitor-timeout-ac 15
```

### 2. Bellek / CPU sınırı — `C:\Users\<kullanıcı>\.wslconfig`

WSL2 varsayılan olarak RAM'in %80'ini alır ve Windows'u boğabilir. Dosyayı
Not Defteri ile oluştur:

```ini
[wsl2]
memory=24GB          # PC'de 32 GB varsa 24GB, 16 GB varsa 12GB
processors=8         # fiziksel çekirdek sayısı kadar
swap=16GB
localhostForwarding=true
```

Kaydettikten sonra PowerShell'de `wsl --shutdown` → Ubuntu'yu yeniden aç.

> **RAM 16 GB'ın altındaysa:** derleme aşırı yavaşlar ve `Killed` hatası
> verebilir. `scripts/07-wsl-setup.sh --swap 32G` ile Ubuntu içinde takas
> dosyası açarız; `-j` sayısını 4'e düşürürüz.

### 3. Antivirüs istisnası (isteğe bağlı, çok hızlandırır)

Windows Güvenliği → Virüs ve tehdit koruması → Ayarları yönet → **Dışlamalar** →
şu klasörü ekle:

```
%LOCALAPPDATA%\Packages\CanonicalGroupLimited.Ubuntu24.04LTS_79rhkp1fndgsc\LocalState
```

(Defender, `ext4.vhdx` içindeki her yazmayı taramaya çalışıp derlemeyi 2-3 kat
yavaşlatıyor.)

### 4. Disk yeri

WSL diski `ext4.vhdx` dinamik büyür, üst sınırı 1 TB. 600 GB boş alan yeter:
kaynak ~130 GB + `out/` ~120 GB + çalışma ~25 GB + girdiler 7 GB ≈ **285 GB**.
C: darsa VHDX'i D:'ye taşı:

```powershell
wsl --export Ubuntu-24.04 D:\ubuntu-backup.tar
wsl --unregister Ubuntu-24.04
wsl --import Ubuntu-24.04 D:\wsl\ubuntu D:\ubuntu-backup.tar
```

## 2. Ubuntu tarafı (WSL terminali)

```bash
cd ~
sudo apt-get update && sudo apt-get install -y git curl

# kit deposu
git clone --depth 1 --branch arena/d8424e6a-infinityx-a155f \
    https://github.com/MuhammedAliMizrakTR/InfinityX-A155F.git ~/a15-kit

# ortamı kur (bağımlılıklar, repo, ccache, lpmake/lpdump/lpunpack)
cd ~/a15-kit
bash scripts/07-wsl-setup.sh
```

**En kolay yol:** Windows'ta `C:\a15` klasörü aç, Drive'dan indirdiğin iki dosyayı
içine at (`*_fac.zip` + `*GKI.tar`). Script bunları `C:\a15`, `Downloads` ve
`~/a15-in` içinde **kendi bulur** — yol yazmana gerek yok. Bulamazsa elle:

```bash
bash scripts/07-wsl-setup.sh \
  --stock  /mnt/c/a15/SAMFW.COM_SM-A155F_XSG_A155FXXS7CYG4_fac.zip \
  --kernel /mnt/c/a15/bakasu_35262_susfs_v2.4.0_A155FXXS7CYG4_A15_GKI.tar
```

> Dosyaları Drive'dan **Windows'a** indir (tarayıcıyla), sonra yukarıdaki
> `/mnt/c/...` yolu ile WSL'e kopyalıyoruz. Doğrudan `/mnt/c` üzerinde
> derleme **yapmıyoruz** (dosya sistemi yavaş ve büyük/küçük harf duyarsız).

Script bitince `~/a15-in` içinde zip + kernel tar, `~/bin` içinde `lpmake`,
`lpdump`, `lpunpack` olur.

## 3. Derleme

```bash
cd ~/a15-kit
bash scripts/08-wsl-build.sh --all
```

| Aşama | Ne yapar | Süre (8 çekirdek) | Log |
|---|---|---:|---|
| `--sync` | `repo init/sync` + cihaz ağacını yerleştirir | 40–90 dk | `~/a15-logs/sync.log` |
| `--unpack` | stok zip → AP tar → imajlar → `super` → bölümler | 15–25 dk | `unpack.log` |
| `--blobs` | 2933 blob + çapraz denetim | 15–20 dk | `blobs.log` |
| `--build` | `lunch infinity_a15-userdebug` + `m bacon` | 3–6 saat | `build.log` |
| `--package` | `super.img` + **AP tar** + audit | 25–40 dk | `package.log` |

Aşamalar tek tek de çalıştırılabilir ve **kaldığı yerden devam eder**:

```bash
bash scripts/08-wsl-build.sh --sync
bash scripts/08-wsl-build.sh --unpack --blobs
bash scripts/08-wsl-build.sh --build                 # gece bırak
bash scripts/08-wsl-build.sh --package
```

Seçenekler: `--jobs 8`, `--gapps false`, `--kernel-variant stock|bakasu|kernelsunext`.

Çıktı: `~/a15-out/AP_SM-A155F_InfinityX-A17_bakasu_<tarih>.tar` + `.audit.txt`
+ `.SHA256SUMS.txt`.

## 4. Sık karşılaşılan hatalar

| Hata | Sebep / çözüm |
|---|---|
| `repo: command not found` | `export PATH="$HOME/bin:$PATH"` (script `.bashrc`'ye ekliyor; terminali yeniden aç) |
| `ninja: build stopped: subcommand failed` | `grep -n -A20 'FAILED:' ~/a15-logs/build.log \| head -60` → ilk `error:` satırı gerçek sebeptir |
| `Killed` / `virtual memory exhausted` | RAM az: `--jobs 4` ile tekrar, `.wslconfig`de `swap=32GB`, `--swap 32G` |
| `No space left on device` | `rm -rf ~/infinity-x/out/soong/.intermediates` veya `m clean`; VHDX büyümesi Windows diskinde yer istiyor |
| `error: external/jdk ...` / java sürümü | `sudo apt install openjdk-21-jdk` ve `sudo update-alternatives --config java` → 21 |
| `curl: (6) Could not resolve host` | WSL'de DNS: `sudo sh -c 'echo "nameserver 1.1.1.1" > /etc/resolv.conf'` |
| Derleme bitiyor ama `super.img` yok | Normal: `--package` aşaması `05-make-super.py` ile üretir |
| `md5sum: ... no properly formatted checksum lines found` | Normal — Samsung `.tar.md5` içinde checksum **listesi** yok, MD5 dosyanın **son 16 baytında ikili** durur. Script bunu kendisi doğrular; bu satır eski sürümden kalma. Doğrulamayı atlamak için `--no-md5`, bozuk indirmede sert durmak için `--strict-md5` |
| `Could not find partition: system,vendor,...` | Eski sürüm `lpunpack -p`'ye **virgüllü liste** veriyordu; `-p` tek isim alır. Güncel script önce filtresiz çıkarır, olmazsa tek tek dener |
| `2933 blob eksik` + `vendor ağacı ... (4.0K)` | `$WORK/stock/mnt/*` boş = 5/5 adımı hiçbir bölümü açamadı (erofs araçları yok). `sudo apt install -y erofs-utils e2fsprogs p7zip-full` → `bash scripts/02-unpack-stock.sh --populate-only` → tabloda hepsi `✓ açık` olmalı |
| `lpmake bulunamadı` | `~/bin/lpmake` yok → `07-wsl-setup.sh` tekrar çalıştır (internet gerekir) |

Yardım isterken şunları gönder: `tail -60 ~/a15-logs/build.log` ve
`grep -n 'FAILED:' ~/a15-logs/build.log | head`.

## 5. AP tar'ı cihaza atma

1. Telefon kapalı → **Ses Açma + Ses Kısma** basılı tut, USB'ye tak → uyarıyı onayla
2. Odin 3.14.x (Windows) → **AP** alanına `AP_SM-A155F_...tar`
3. `Auto Reboot` ✅ · `F. Reset Time` ✅ · `Nand Erase` ❌ · `Repartition` ❌
4. **Start** (ilk açılış 5–15 dk sürebilir)

> Bir şey ters giderse: aynı Odin ile **stok AP + CSC (HOME_CSC değil)** yükleyip
> cihazı stok hâle döndürebilirsin — elindeki `*_fac.zip` bu yüzden silinmemeli.

## 6. İlk build sonrası sıra

1. Açılış testi: SIM hattı, parmak izi, kamera, Wi-Fi/BT, VoLTE
2. Kamera açılmazsa: `tools/bridge/camera/probe.sh --open` → çıktı → `analyze.py`
   (C0→C5 planı, `docs/05`)
3. SIM düşmesi olursa: `tools/soak-sim.sh` + `modules/simfix`
4. `docs/09-TEST.md` kontrol listesi

## Derlemeyi izleme (yeni)

`m bacon` 4–6 saat sürer; tmux pane'inde beklemek yerine ayrı terminalde:

```bash
bash ~/a15-kit2/scripts/15-watch.sh        # 15 sn'de bir: ilerleme, RAM, swap, disk, OOM
bash ~/a15-kit2/scripts/15-watch.sh 15 1   # tek seferlik rapor
```

İzleyici şunları basar: son `[ NN% x/y]` satırı, soong/kati aşaması, `out` boyutu,
`MemAvailable`, swap, disk ve dmesg'deki OOM sayısı. RAM 2 GB'ın altına inerse
`GOGC=15 GOMEMLIMIT=9GiB JOBS=4` önerir; `last-failure.txt` tazeyse derlemenin
öldüğünü söyler.

`Running globs...` satırı normaldir (blueprint taraması, 1–3 dk); ardından
`[ 1% ...]` derleme satırları gelir.

## Windows boğuluyorsa: WSL'e RAM tavanı (`16-wslconfig.sh`)

Belirti: Windows Görev Yöneticisi'nde bellek %98, WSL'de
`memory stall ...ms/s`, `MemAvailable` 0–1 GB. WSL2 VM'i host RAM'ine kadar
şişer ve kendiliğinden geri vermez.

```bash
bash ~/a15-kit2/scripts/16-wslconfig.sh --show    # ölçüm + mevcut dosya
bash ~/a15-kit2/scripts/16-wslconfig.sh           # host'un %60'ı RAM, aynı swap
# sonra PowerShell'de:  wsl --shutdown   → 10 sn bekle → WSL'i yeniden aç
```

`32 GB` host için üretilen dosya (`C:\Users\<kullanıcı>\.wslconfig`):

```ini
[wsl2]
memory=19G
processors=10
swap=19G
autoMemoryReclaim=gradual
sparseVhd=true
```

`wsl --shutdown` çalışan derlemeyi kapatır ama `out/` korunur; `m bacon`
kaldığı yerden devam eder (soong analizi ~10–20 dk yeniden). `--doctor` artık
"WSL host RAM'inin neredeyse tamamını alıyor" kontrolünü de yapar.

## Neden Windows hep "%99 dolu" görünüyor? (Vmmem / Mem Reduct)

WSL2, Linux'a verdiği RAM'i Windows'ta **tek bir süreç** olarak gösterir:
`Vmmem` / `vmmemWSL`. Boyutu = Linux VM'inin RAM'i. Yani:

| Linux'ta | Windows'ta |
|---|---|
| `Mem total 30Gi used 30Gi` | `Vmmem ≈ 30 GB` → "in use 30/31.7 GB" |

Bu bir sızıntı değil, **tasarımdır**: WSL2 VM'i büyür ve varsayılan olarak
kendiliğinden küçülmez. `autoMemoryReclaim=gradual` ayarlanmışsa boşta ~5 dk
sonra geri verir (WSL 2.0+).

### Mem Reduct / "boş bellek temizleyici" derleme sırasında ZARARLI

1. Temizleyici `Vmmem`'in çalışma setini kırpar → sayfalar Windows pagefile'ına
   yazılır, "4 GB boşaldı" görünür.
2. soong aynı sayfalara dokunur → Linux hemen geri fault eder (10–30 saniye).
3. Net kazanç ~0; üstelik pagefile'dan geri okuma **derlemeyi yavaşlatır**.

Gerçek çözüm: `.wslconfig`'de `memory=` tavanı (bkz. `16-wslconfig.sh`) +
`autoMemoryReclaim=gradual`. Bu ayarlar **yalnız `wsl --shutdown` sonrası**
etkili olur; derleme sürerken değiştirme.

### `out` boyutu neden bazen AZALIYOR?

`m bacon` sırasında `-329 MB/30s` gibi eksi değerler normaldir: soong/ninja
bayat ara dosyaları silip yeniden üretir. Kilitlenme kriteri şudur:

```
10 dakika boyunca +0 MB   VE   log yaşı > 600 s
```

## soong_build bellek davranışı (ölçülmüş)

Bu ağaçta (70.214 hedef) saha ölçümleri:

| Koşu | RAM | GOGC | GOMEMLIMIT | Sonuç |
|---|---|---|---|---|
| A | 29 GB | – | – | analiz 30 dk'da bitti, RSS ~30 GB |
| B | 18 GB | 25 | 9GiB | **OOM** (anon-rss 18.7 GB) |
| C | 30 GB | 15 | 12GiB | RSS 28.6 GB, CPU 604%, `stall` 1.0 s/s, **çalışıyor** |

Dersler:

1. **`GOMEMLIMIT` yumuşak sınırdır.** Canlı heap limitin üstündeyse Go GC sürekli
   çalışır ama belleği geri veremez → "GC ölüm sarmalı" (`memory stall` saniyede
   1 s'ye kadar). Limiti canlı heap'in **altına** indirmek işi kötüleştirir.
2. **`ps` RSS, mmap'lenmiş dosyaları da sayar.** soong on binlerce `Android.bp`
   dosyasını haritalar; bu sayfalar file-backed'dır, heap değildir. Gerçek heap
   `GODEBUG=gctrace=1` ile görülür.
3. **Analiz aşamasında `out` büyümez** (bellekte yürür). İlerleme göstergesi
   `soong_build`'in **%CPU**'sudur, disk değil.
4. `pgrep -f soong_build` → `/bin/sh -c ...` sarmalayıcısını yakalar (`comm=sh`,
   `%CPU 0`, `env` boş). Doğrusu: `pgrep -x soong_build`.

Pratik strateji: 32 GB host'ta **RAM 22–24 GB + 32 GB `/swapfile` + sabır**.
`GOMEMLIMIT`'i 12 GiB civarında tut, daha aşağı indirme. OOM tekrarlarsa
`WITH_GAPPS=false` ile ilk derleme yap (modül sayısı düşer).

## ⚠️ Kanıt: `GOGC` / `GOMEMLIMIT` soong_build'e ULAŞMIYOR

`ps` çıktısı (2026-12-02, gerçek koşu):

```
/bin/sh -c cd "$(dirname "out/host/linux-x86/bin/soong_build")" \
  && BUILDER="$PWD/$(basename ...)" && cd / && env -i "$BUILDER" \
  --top /home/neo/infinity-x --soong_out out/soong ... Android.bp
                                        ^^^^^^
```

`soong_ui`, `soong_build`'i **`env -i`** (boş ortam) ile başlatır; ortam
değişkenleri `--available_env` / `--used_env` mekanizmasıyla süzülür.
Sonuç: `GOGC` ve `GOMEMLIMIT` **soong_build sürecine geçmez**.

| Denenen | Sonuç |
|---|---|
| `GOMEMLIMIT=6/9/12/20GiB`, `GOGC=10/15/25/60` | RSS her seferinde ~28–30 GB |
| Değişen tek şey | analiz süresi 59–63 dk (gürültü) |

**Tek gerçek kaldıraçlar:** fiziksel RAM, takas boyutu, ve `Android.bp`/`*.mk`
dosyalarını **değiştirmemek** (analiz cache'i korunur). `tune_go()` bu yüzden
artık yalnız soong_ui/ninja için ipucu basar; soong_build için etkisizdir.

## Kati: "overriding commands for target ..." (2026-12-03)

Belirti (soong analizi bittikten sonra, kati aşamasında):

```
FAILED: build/make/core/Makefile:139: error: overriding commands for target
`out/target/product/a15/system/etc/audio_effects.xml',
previously defined at out/soong/installs-infinity_a15.mk:233601
```

Sebep: aynı çıktı yoluna **iki** kaynak kuruyor — soong modülü (`prebuilt_etc` vb.)
**ve** bizim `vendor/samsung/a15/a15-vendor.mk` içindeki `PRODUCT_COPY_FILES`
satırımız. Kati aynı hedefe iki kez komut yazıldığını görüp durur.

Çözüm (otomatik, hepsini birden bulur):

```bash
python3 ~/a15-kit2/scripts/19-dedupe.py --src ~/infinity-x --dry-run   # rapor
python3 ~/a15-kit2/scripts/19-dedupe.py --src ~/infinity-x             # uygula
```

- `out/soong/installs-*.mk` içindeki **tüm** hedef yolları çıkarılır
- `vendor/samsung/a15/*.mk` içindeki kopya hedefleriyle karşılaştırılır
- çakışan satırlar silinir (`.bak-dedupe` yedeği kalır) → soong'un kurulumu geçerli
- `08-wsl-build.sh --build` artık bunu **her derlemeden önce** kendisi çalıştırır
  (`maybe_sync` sonrası, `prebuilts` öncesi), ayrıca `--dedupe` ile tek başına

Elle tek satır (kit güncel değilse):

```bash
sed -i '\#proprietary/etc/audio_effects.xml:$(TARGET_COPY_OUT_SYSTEM)/etc/audio_effects.xml#d' \
  ~/infinity-x/vendor/samsung/a15/a15-vendor.mk
```

Not: soong analizi (~54 dk) bu hatada **kaybolmaz**; `out/soong/build.*.ninja` yerinde
kaldığı için tekrar `m bacon` kati'ye dakikalar içinde döner.

## Soong analizini atlayarak devam etme (2026-12-03)

`m bacon` her çağrıda soong_build'i **baştan** çalıştırır (~50-60 dk). Ama Make
katmanındaki bir düzeltme (`PRODUCT_COPY_FILES` satırı, `device.mk`, `BoardConfig`)
soong'un ürettiği `out/soong/build.<product>.ninja` dosyasını **değiştirmez**.
Bu durumda soong_ui'nin yaptığı işi elle yapabiliriz:

```bash
bash ~/a15-kit2/scripts/20-resume.sh --check     # sadece Make grafiği (~2-4 dk)
bash ~/a15-kit2/scripts/20-resume.sh --resume    # kati + ninja, soong YOK → derleme
bash ~/a15-kit2/scripts/20-resume.sh --dry-run   # komutları göster
```

Yaptığı iş (argümanlar LineageOS 22.2 kaynağından birebir alındı —
`build/soong/ui/build/kati.go`, `build.go`, `ninja.go`):

1. `ckati --ninja ... -f build/make/core/main.mk` → `out/build-<product>.ninja`
   (`--check` modunda `--ninja_suffix=-<product>-katicheck`: gerçek dosya bozulmaz)
2. `ckati ... -f build/make/packaging/main.mk` → `out/build-<product>-package.ninja`
3. `out/combined-<product>.ninja` (soong_ui şablonu: `builddir`, `highmem_pool`,
   `subninja` ×3)
4. `ninja -j4 -f out/combined-<product>.ninja -w missingoutfile=err bacon`
   + ortam `out/env-<product>.sh` dosyasından yüklenir

Ne zaman kullanılır:

| Durum | Yol |
|---|---|
| Yalnız Make/kopya hatası düzeltildi | `--resume` (≈50 dk kazanç) |
| Android.bp / kaynak kodu değişti | normal `m bacon` (soong şart) |
| Kati hatasını hızlı doğrulamak | `--check` (≈3 dk, her denemede) |

Sınırlar: bu yol deneysel. Başarısız olursa hiçbir şey bozulmaz (ninja durumu
korunur), normal yola dönülür: `08-wsl-build.sh --build`. `--resume` sonrası
`--package` aşaması normal şekilde çalışır.
