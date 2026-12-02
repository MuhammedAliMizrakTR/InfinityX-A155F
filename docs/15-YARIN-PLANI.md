# YARIN — tek komutluk derleme planı

> Hazırlandı: 2026-12-02 gecesi. Hedef: **hiç sürpriz olmadan** ROM derlemesini bitirmek.

## Sabah: 4 komut (toplam ~5 dakika hazırlık)

```bash
# 1) kit'i güncelle
cd ~/a15-kit2 && git fetch --depth 1 origin arena/d8424e6a-infinityx-a155f -q && git checkout -q FETCH_HEAD

# 2) WSL'e RAM tavanı koy — 16 GB (Windows idle'da 12-14 GB kullanıyor, 16 GB ona kalır)
bash ~/a15-kit2/scripts/16-wslconfig.sh --memory 16G --cpu 10
```

**PowerShell'de:**

```powershell
wsl --shutdown
```

10 saniye bekle, WSL terminalini **yeniden aç**, sonra:

```bash
# 3) büyük takas (96 GB, swappiness=100) — sudo şifresi ister
bash ~/a15-kit2/scripts/07-wsl-setup.sh --swap 96G --skip-apt
free -h && swapon --show          # 16 GB RAM + 96 GB /swapfile görmelisin

# 4) tam derleme — TEK KOMUT
bash ~/a15-kit2/scripts/17-go.sh --gapps0     # İLK derleme: GApps'sız (önerilen, ~2 sa kısa)
#    GApps'lı istersen:  bash ~/a15-kit2/scripts/17-go.sh
```

`17-go.sh` 6 kontrol yapar; **biri bile geçmezse derleme başlatmaz** ve çözüm
komutunu basar. `--check` ile sadece kontrol edebilirsin:

```bash
bash ~/a15-kit2/scripts/17-go.sh --check
```

## Ne olacak (tahmini süre)

| Aşama | Süre | Gösterge |
|---|---|---|
| soong analizi | 60–90 dk (16 GB'da **90–120 dk**) | `Running globs...` → `[100% 2/2] analyzing Android.bp` |
| kati/make | ~3 dk | `[100% 43/43] finishing Make packaging rules` |
| derleme (ninja, -j4) | 4–6 sa | `[ 1% ...]` → `[ 99% ...]` |
| paketleme | 25–40 dk | `✓ AP tar: ~/a15-out/AP_SM-A155F_....tar` |

Toplam: **6–8 saat** (GApps'sız ~5–6 saat; 16 GB RAM yüzünden analiz uzar).
Bilgisayarı prize tak, uyku kapalı:

```powershell
powercfg /change standby-timeout-ac 0
powercfg /change monitor-timeout-ac 15
```

## İzleme

```bash
tmux attach -t a15                    # canlı ekran (Ctrl+B sonra D ile ayrıl)
bash ~/a15-kit2/scripts/15-watch.sh 30   # ilerleme + RAM + swap + OOM
tail -f ~/a15-logs/all8.log           # ham log
```

## Hata olursa (kanıt toplama)

```bash
cat ~/a15-logs/last-failure.txt       # die() özeti: aşama, ortam, log kuyrukları
cat ~/a15-logs/last-exit.txt          # die dışı çıkışlar (set -e, sinyal)
tail -40 ~/a15-logs/build.log
```

## DOKUNMA listesi (derleme sürerken)

- ❌ `Ctrl+C` (sadece `tail -f`'e bas)
- ❌ İkinci bir `08-wsl-build.sh` çağrısı
- ❌ `wsl --shutdown`
- ❌ `03 --blobs`, `02 --unpack` (dosya dokunuşu = analiz baştan)
- ⚠️ Kit güncellemesi yalnız derleme bittikten sonra

## 16 GB RAM kararının bedeli (kullanıcı şartı: Windows'a 16 GB kalsın)

| | 16 GB WSL (seçilen) | 24 GB WSL |
|---|---|---|
| Windows'a kalan | **16 GB** (idle 12-14 GB → rahat) | 8 GB (sıkışık) |
| Analiz süresi | 90–120 dk (12+ GB takasta) | 60–90 dk |
| OOM riski | Yok (96 GB takas) | Yok (64 GB takas) |
| Öneri | **İlk derleme `--gapps0`** → modül az, süre kısalır | — |

`--gapps0` çıktısı: GApps'sız ama **boot eden** ROM. GApps'lı ikinci derleme,
ROM açıldıktan sonra (veya gece boyu) yapılır.

## Bugün kanıtlanan gerçekler (tekrar denemeyelim)

| Bulgu | Kanıt |
|---|---|
| `GOMEMLIMIT`/`GOGC` soong_build'e **ulaşmıyor** | `ps`: `env -i "$BUILDER" --top ...` |
| Analiz ~28–30 GB RSS istiyor | 3 koşuda da aynı |
| Her `m` çağrısı analizi **baştan** yapar | 59:09 / 62:00 / 63:27 (3 kez) |
| `memory stall 6.0 s/s` = son faz, ~1 dk sonra bitiyor | 20:21 → 21:37 |
| kati hataları: vintf xml + APK `PRODUCT_COPY_FILES`'ta olamaz | düzeltildi (`4930850`) |
| Kernel `boot.img` `rsync --delete` ile siliniyordu | `--exclude=prebuilts/` |
| `tmux` pane `sleep` bitince `[exited]` | artık `exec bash` |

## Çıktı nerede olacak

```
~/a15-out/AP_SM-A155F_<tarih>.tar          ← Odin'e verilecek (AP)
~/a15-out/                                 ← BL/CP/CSC stok zip'ten
~/infinity-x/out/target/product/a15/*.zip  ← ROM zip (istenirse)
```

ROM çıktığında Odin adımları `docs/08-AP-TAR-ODIN.md`'de.
