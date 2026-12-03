# YARIN — tek komutluk derleme planı

> Hazırlandı: 2026-12-02 gecesi. Hedef: **hiç sürpriz olmadan** ROM derlemesini bitirmek.

## Sabah: 4 komut (toplam ~5 dakika hazırlık)

```bash
# 1) kit'i güncelle
cd ~/a15-kit2 && git fetch --depth 1 origin arena/d8424e6a-infinityx-a155f -q && git checkout -q FETCH_HEAD

# 2) WSL'e RAM tavanı koy — 20 GB (Windows idle 12-14 GB kullanıyor, ~12 GB ona kalır)
bash ~/a15-kit2/scripts/16-wslconfig.sh --memory 20G --cpu 10
```

**PowerShell'de:**

```powershell
wsl --shutdown
```

10 saniye bekle, WSL terminalini **yeniden aç**, sonra:

```bash
# 3) büyük takas (96 GB, swappiness=100) — sudo şifresi ister
bash ~/a15-kit2/scripts/07-wsl-setup.sh --swap 96G --skip-apt
free -h && swapon --show          # 20 GB RAM + 96 GB /swapfile görmelisin

# 4) tam derleme (GAPPS dahil) — TEK KOMUT
bash ~/a15-kit2/scripts/17-go.sh              # WITH_GAPPS=true (varsayılan)
#    acil hafif mod gerekirse: bash ~/a15-kit2/scripts/17-go.sh --gapps0
```

`17-go.sh` 6 kontrol yapar; **biri bile geçmezse derleme başlatmaz** ve çözüm
komutunu basar. `--check` ile sadece kontrol edebilirsin:

```bash
bash ~/a15-kit2/scripts/17-go.sh --check
```

## Ne olacak (tahmini süre)

| Aşama | Süre | Gösterge |
|---|---|---|
| soong analizi | 70–100 dk (20 GB'da ~8-12 GB takasta) | `Running globs...` → `[100% 2/2] analyzing Android.bp` |
| kati/make | ~3 dk | `[100% 43/43] finishing Make packaging rules` |
| derleme (ninja, -j4) | 4–6 sa | `[ 1% ...]` → `[ 99% ...]` |
| paketleme | 25–40 dk | `✓ AP tar: ~/a15-out/AP_SM-A155F_....tar` |

Toplam: **6–8 saat** (GAPPS dahil, 20 GB RAM).
Bilgisayarı prize tak, uyku kapalı:

```powershell
powercfg /change standby-timeout-ac 0
powercfg /change monitor-timeout-ac 15
```

## İzleme

```bash
tmux attach -t a15                       # canlı ekran (Ctrl+B sonra D ile ayrıl)
bash ~/a15-kit2/scripts/18-health.sh -w 30   # KOKPİT: faz · % · ETA · CPU · RAM/swap · out
bash ~/a15-kit2/scripts/15-watch.sh 30       # sade özet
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

## RAM kararı: 20 GB WSL + GAPPS'lı derleme (seçilen)

| | **20 GB WSL** (seçilen) | 16 GB | 24 GB |
|---|---|---|---|
| Windows'a kalan | ~12 GB | 16 GB | 8 GB |
| Analiz | 70–100 dk | 90–120 dk | 60–90 dk |
| GAPPS | ✅ dahil | sıkışık | ✅ rahat |

Windows idle 12-14 GB kullandığı için toplam tavanın hemen üstündeyiz;
`autoMemoryReclaim=gradual` boşta WSL'in RAM'ini Windows'a geri verir.
Sıkışma olursa: `16-wslconfig.sh --memory 18G` + `wsl --shutdown`.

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
