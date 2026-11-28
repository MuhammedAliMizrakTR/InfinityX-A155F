# InfinityX A155F — bulutta derlenen unofficial ROM

**Cihaz:** Samsung Galaxy A15 4G — `SM-A155F` / `a15` / MediaTek **MT6789** (Helio G99)
One UI 15 tabanı (`A155FXXS7CYG4`) / kernel **5.10.226 GKI**
**ROM:** Project Infinity-X **4.2** (Android **17**) — **kaynaktan derlenir**
**Derleme yeri:** bulut (PC'de kurulum yok) — `docs/11-CLOUD-BUILD.md`
**Çıktı:** Odin ile flash edilebilir **AP tar** (Drive'a otomatik yüklenir)

> ⚠️ `A155F` bir **Samsung** model kodudur, Infinix değil (kanıt: `docs/00` §1).
>
> ❌ **GSI yolu ROM üretmek için kullanılmaz.** Drive'daki GSI imajı yalnızca
> teşhis/kıyas içindir. ROM: `repo init … -b 17` → `lunch infinity_a15-userdebug`
> → `m bacon`.

---

## Tek komut (bulut, PC'de hiçbir şey kurmadan)

```bash
export HCLOUD_TOKEN=...        # console.hetzner.cloud → API token
export RCLONE_REMOTE=gdrive:   # rclone remote
export DRIVE_PATH=infinityX-A155F
bash cloud/provision-hetzner.sh
```

Sunucu (32 vCPU / 128 GB / 600 GB, ≈0,65 €/saat) açılır →
`repo sync` → kernel (Drive) → stok ROM'dan 2933 blob → `m bacon` →
`super.img` → **AP tar** → Drive → sunucu silinir. Süre ≈ 4 saat, maliyet ≈ 2,6 €.

Alternatifler: Colab notebook (paketleme/doğrulama), GitHub Actions
(`validate.yml` ücretsiz doğrulama, `cloud-build.yml` self-hosted tam derleme).
Karşılaştırma: `cloud/README.md`.

---

## Kalan işler — kullanıcının verdiği ölçüm(ler)le

| İş | Durum | Nerede |
|---|---|---|
| **SIM 6 saat düşmesi** | ✅ çözüm hazır: `SimGuard` (radyo watchdog) + root modülü | `device/samsung/a15/apps/SimGuard/`, `modules/simfix/` |
| SIM hattı / RIL | ✅ GSI'da çalıştı (ölçüm) → kaynak derlemede de beklenir | `docs/04` §0 |
| Parmak izi | ✅ GSI'da çalıştı (ölçüm) | `docs/04` §4 |
| **Kamera** | 🔴 **olmazsa olmaz** — köprü şart | `tools/bridge/camera/` |
| **RAW / Camera2** | 🔴 köprüde metadata çevirisiyle açılır (HAL destekliyorsa) | `docs/05` §3-4 |
| Samsung Camera APK'sı | ⛔ ROM'a gömülmez (One UI framework'ü) | `docs/05` |
| Recovery | ✅ karar: OrangeFox (TWRP 12.1) | `docs/06`, `recovery/` |
| AP tar / Odin | ✅ paketleyici + audit hazır | `scripts/05-make-ap-tar.py`, `docs/08` |

### Kamera için ilk komut (cihaz bağlıyken)

```bash
bash tools/bridge/camera/probe.sh --open
python3 tools/bridge/camera/analyze.py .work/reports/camera-probe-*
```

`analyze.py` planı söyler: `no-bridge-needed` / `select-standard-provider` /
`write-bridge` / `collect-more`. Köprü iskeleti (VINTF, init, sepolicy,
`Android.bp`) `tools/bridge/camera/` altında hazır.

---

## Repo içeriği

| Yol | Ne |
|---|---|
| `device/samsung/a15/` | Infinity-X 17 cihaz ağacı (gerçek lpdump boyutlarıyla) |
| `vendor/samsung/a15/` | `proprietary-files.txt` (2933 blob) + üretilmiş `a15-vendor.mk` |
| `cloud/` | Hetzner provision + `cloud-init` + `remote-build.sh` + Colab notebook |
| `.github/workflows/` | `validate.yml` (ücretsiz), `cloud-build.yml` (self-hosted) |
| `scripts/` | sync, stok ROM açma, blob çıkarma, super, **AP tar**, cihaz doğrulama, selftest |
| `tools/bridge/camera/` | kamera köprüsü: probe, analiz, taslaklar |
| `recovery/` | OrangeFox derleme + Odin tar + vbmeta |
| `modules/` | `simfix` (root), `samsung-camera-port` (deneysel) |
| `docs/` | 12 belge (TR) |

Repoda **ikili dosya yoktur** (telif + boyut): blob'lar stok ROM'dan,
kernel Drive'dan, imajlar derlemeden gelir. Boru hattının kendisi
`bash scripts/selftest.sh` ile cihaz olmadan test edilir (CI'da her push'ta).

---

## Doküman haritası

| Belge | İçerik |
|---|---|
| `docs/00-KARARLAR.md` | kararlar + kanıtlar (kaynak derleme, GSI değil) |
| `docs/01-KAYNAK-SYNC.md` | Infinity-X 17 kaynağı, local manifest |
| `docs/02-STOK-ROM-BLOB.md` | fac.zip → AP → super → 2933 blob |
| `docs/03-CROSSCHECK-RAPORU.md` | listenin çapraz denetimi |
| `docs/04-OZELLIKLER-VE-YAMALAR.md` | SIM/VoLTE/BT/WiFi/stabilite + ölçüm tablosu |
| `docs/05-SAMSUNG-KAMERA.md` | kamera + RAW iş listesi (köprü) |
| `docs/06-RECOVERY.md` | OrangeFox |
| `docs/07-BUILD.md` | derleme, bölüm boyutları, hatalar |
| `docs/08-AP-TAR-ODIN.md` | AP tar sözleşmesi + Odin |
| `docs/09-TEST-PLANI.md` | kabul kriterleri |
| `docs/10-RISK-VE-GERI-DONUS.md` | tuğla senaryoları, rollback |
| `docs/11-CLOUD-BUILD.md` | bulut derleme (Hetzner/Colab/GHA) |

## Lisans

Kod: Apache-2.0. Blob'lar ve Samsung imajları kendi sahiplerinin lisansına
tabidir; repo onları içermez, yalnızca çıkarma araçlarını sağlar.
