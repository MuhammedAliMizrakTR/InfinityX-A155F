# Bugün burada kaldı — 03.12.2026

> Yarın ilk komut: `bash ~/a15-kit2/scripts/20-resume.sh --resume`

## Durum özeti

| Aşama | Durum | Süre |
|---|---|---|
| Soong analizi (55 dk) | ✅ Yapıldı, `out/` içinde duruyor | atlanıyor |
| Ürün listesi guard | ✅ Agresif mod, a15 korundu | <5 sn |
| Kati (make grafiği) | ✅ Temiz (çakışma düşürme otomatik) | ~170 sn |
| Ninja derleme | ⏳ 218k adımın başında, repo adımı düşüyor | 4-6 sa |
| Paketleme | ⬜ | 25-40 dk |

**Açık tek sorun:** ninja ortasında bir adım `repo manifest` çağırıyor; manifest'teki bir
projenin dizini (`external/lfi/lfi-bind`) diskte yok → repo Python istisnası atıyor.

**Bugün eklenen üç katmanlı çözüm:**

1. `24-repo-fix.sh` — eksik proje dizinlerini boş git deposu olarak onarır
2. `25-repo-shim.sh` — `/home/neo/bin/repo` dosyasının kendisini sarmalar;
   `manifest` düşerse yedek manifest yazıp **0** döner (mutlak yol çağrıları da korunur)
3. `28-repo-patch.py` — **kök çözüm**: repo'nun `manifest_xml.py` dosyasını yamar;
   `ResolveCommit` istisna atarsa projenin bildirilen revizyonu yazılır.
   Çağrı PATH'ten, mutlak yoldan veya `python3 .repo/repo/main.py` ile gelse de etkilidir.

Geri alma: `28-repo-patch.py --undo` · `25-repo-shim.sh --undo`.

## Yarın — sırayla

```bash
# 1) kit'i güncelle
cd ~/a15-kit2 && git fetch --depth 1 origin arena/d8424e6a-infinityx-a155f -q && git checkout -q FETCH_HEAD

# 2) durumu gör (tek ekran)
bash ~/a15-kit2/scripts/26-doctor.sh 2>&1 | tee ~/a15-logs/doctor.txt

# 3) devam
bash ~/a15-kit2/scripts/20-resume.sh --resume 2>&1 | tee -a ~/a15-logs/all8.log
```

Beklenen ilk satırlar:

```
20-resume sürümü: <commit>
▸ kit ağaçları eşitleniyor ... ✓
▸ repo manifest deniyor ... ✓ (veya stub)
✓ sarmalayıcı zorunlu: /home/neo/bin/repo
  ✓ manifest_xml.py: 1 nokta yamalandı
✓ kati temiz (~170 sn)
▸ ninja: derleme (-j4)
```

## Pahalı adımı dondurma (isteğe bağlı, gün sonunda)

```bash
bash ~/a15-kit2/scripts/29-snapshot.sh --save       # ~/a15-out/soong-state-*.tar.gz
bash ~/a15-kit2/scripts/29-snapshot.sh --list
bash ~/a15-kit2/scripts/29-snapshot.sh --restore <arşiv>   # analiz bozulursa
```

Arşivde `STATE.txt` var: hangi aşamada kalındığı, soong hedef sayısı, disk durumu, son hata.

## Bilinen tuzaklar (tekrar düşmemek için)

| Tuzak | Belirti | Çözüm |
|---|---|---|
| Bayat kit kopyası | `24-repo-fix.sh YOK` uyarısı | fetch + checkout |
| kati `overriding commands` | `audio_effects.xml` çift tanım | `27-drop-target.py` otomatik (20-resume içinde) |
| `PRODUCT_COPY_FILES` içinde ELF | `check-non-elf` hatası | `BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES := true` (BoardConfig'de) |
| Ürün listesi / `COMMON_LUNCH_CHOICES` | cuttlefish hatası | `23-products-guard.py --aggressive` (otomatik) |
| Prune edilmiş blob ipucu | "eksik girdi: audio_effects.conf" | yanıltıcı; prune kaydıyla çelişiyor, yok say |

## Sıradaki kilometre taşları

- [ ] ninja repo adımını geç (bugünkü yamalarla bekleniyor)
- [ ] ilk `system.img` üretimi (~%40)
- [ ] `bacon` tamamlanması (~%100)
- [ ] `08-wsl-build.sh --package` → `~/a15-out/AP_SM-A155F_*.tar` → Odin3 3.14.4

## Doğrulanmış ortam

- WSL2 6.18.58.1, Ubuntu 26.04.1, 12 CPU / 32 GB (19-20 GB WSL), 96 Gi swap `/dev/sdc`
- `swappiness=100`, `overcommit_memory=1`, `vfs_cache_pressure=50`
- Windows: bellek %93, C: %92 → yeni arşivler alırken disk kontrolü şart

## Gerekli env (20-resume kendisi kurar)

`PATH` (prebuilts/build-tools + `.a15-bin` şim), `HOME`, `TMPDIR`, `LANG`,
`TARGET_PRODUCT=infinity_a15`, `TARGET_BUILD_VARIANT=userdebug`, `OUT_DIR=out`,
`TARGET_RELEASE=cp2a`, `JAVA_HOME=prebuilts/jdk/jdk21/linux-x86` (göreli).
