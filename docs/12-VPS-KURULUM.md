> **Durum:** Kullanıcı kendi PC'sinde WSL2 ile derlemeye karar verdi →
> **`docs/14-WSL2-DERLEME.md`**. Bu belge, ücretli bir VM'e geçilirse diye
> saklanıyor (kod ve cloud-init hazır).

# 12 — Sunucuyu kurma (yalnızca tarayıcı, PC yok)

Bu belge, ROM'u **senin makinene hiç dokunmadan** derlemek için gereken
tıklama sırasını verir. Toplam el emeği: ~10 dakika. Derleme kendi kendine
döner, sonucu Drive'a bırakır.

```
[1] Google Cloud'da service account (5 dk)
        │
[2] Drive klasörünü bu hesaba "Görüntüleyici" olarak paylaş (30 sn)
        │
[3] JSON anahtarını Arena'ya ver  ──►  ben yükleme oturumlarını açar,
        │                              cloud/userdata.yaml üretirim
[4] Hetzner'de sunucuyu aç + cloud-init'i yapıştır (3 dk)
        │
[5] http://<IP>:8080  → canlı ilerleme (3-5 saat)
        │
[6] Drive: InfinityX-A155F/builds/<tarih>/AP_*.tar  ✅
```

---

## 1. Service account (Google Cloud)

Service account, sunucunun **senin Drive'ını yalnızca okuması** için gereken
kimliktir. Drive'a yazma yapmaz — çıktıyı benim açtığım ön-yetkilendirilmiş
yükleme oturumu taşır (service account'ların Drive kotası 0 olduğu için yazma
zaten mümkün değil; bu yüzden bu tasarım).

1. <https://console.cloud.google.com> → üstte **Select a project** →
   **New project** → ad: `a15-rom` → **Create**
2. Sol menü → **APIs & Services** → **Library** → ara: `Google Drive API` →
   **Enable**
3. Sol menü → **IAM & Admin** → **Service Accounts** → **Create service
   account**
   - Name: `a15-builder`
   - Rol **gerekmez** (boş bırak) → **Done**
4. Listede `a15-builder@...iam.gserviceaccount.com` satırına tıkla →
   **Keys** sekmesi → **Add key** → **Create new key** → **JSON** → **Create**
5. İnen `.json` dosyası senin anahtarın. İçindeki
   `client_email` değerini (ör. `a15-builder@a15-rom.iam.gserviceaccount.com`)
   not al.

## 2. Drive klasörünü paylaş

Drive'da **`InfinityX-A155F`** klasörü → sağ tık → **Paylaş** → service account
e-postasını yapıştır → izin: **Görüntüleyici (Viewer)** → **Gönder**.

> Görüntüleyici yeterli: sunucu yalnızca stok ROM + kernel tar'larını indirir.
> Derleme çıktısı Drive'a ayrı bir mekanizmayla (aşağıda) yazılır.

## 3. Anahtarı Arena'ya ver

JSON dosyasının **içeriğini** sohbete yapıştır (tek mesaj, kod bloğu içinde).

Bununla ben:

- Drive'da `InfinityX-A155F/builds/<tarih>/` klasörünü açarım,
- AP tar ve rapor için **ön-yetkilendirilmiş yükleme oturumu** başlatırım
  (7 gün geçerli, tahmin edilemez, yalnızca o dosyaya yazar),
- `cloud/userdata.yaml` dosyasını üretirim (yapıştıracağın metin).

> **Güvenlik:** anahtar yalnızca tek klasöre görüntüleyici. Derleme bitince
> Google Cloud → Service Accounts → Keys → anahtarı **sil**. Anahtar sızdıysa
> yapılabilecek tek şey o klasörü okumaktır.

## 4. Sunucuyu aç (Hetzner)

<https://console.hetzner.cloud> → projen → **Add server**

| Alan | Değer |
|---|---|
| Location | **Nuremberg** (veya Falkenstein) |
| Image | **Ubuntu 24.04** |
| Type | **CCX53** — 32 vCPU / 128 GB RAM / 600 GB disk (dedicated) |
| Networking | Public IPv4 **açık** (izleme sayfası için) |
| SSH keys | **atlanabilir** (gerekmiyor) |
| Firewalls | **yok** (veya 8080/tcp'e izin ver) |
| Name | `a15-builder` |
| **Cloud config** | `cloud/userdata.yaml` içeriğinin **tamamını** yapıştır |

→ **Create & Buy now**. Maliyet ≈ **0,65 €/saat**; 3-5 saatlik derleme
≈ **2-3 €**. Derleme bitip çıktı Drive'a düştükten sonra sunucuyu **Delete**
etmeyi unutma (kapalı sunucu da ücretlendirilir).

## 5. İzleme (SSH yok)

Sunucu açıldıktan ~5-10 dakika sonra (paket kurulumu + `git clone`):

```
http://<SUNUCU-IP>:8080            → durum paneli (10 sn'de yenilenir)
http://<SUNUCU-IP>:8080/log        → build.log tamamı
http://<SUNUCU-IP>:8080/status     → yalnızca /root/STATUS
```

Panelde göreceğin aşamalar:

```
bagimliliklar → repo sync → host araçları → Drive: kernel + stok ROM
→ stok ROM açılıyor → blob çıkarma (2933) → m bacon → super + AP tar
→ yükleme
```

`OK: bitti: AP_...tar` yazısı işin bittiği anlamına gelir.

## 6. Sonuç

Drive → `InfinityX-A155F/builds/<tarih>/`

| Dosya | Ne |
|---|---|
| `AP_...tar` | Odin'e vereceğin AP (≈ 8-10 GB) |
| `build-report.tar.gz` | build.log + AP audit + sha256 + blob raporu |

Ben bu klasörü Drive'dan okuyup doğrularım (audit `VERDICT: clean`, sha256,
üye sayısı 19, boyut sınırları) ve Odin adımlarını veririm.

## Sorun çıkarsa

| Belirti | Anlamı / çözüm |
|---|---|
| Panelde `FAIL: repo sync` | Disk/RAM ya da GitHub kesintisi; `/log` son 50 satır yeterli |
| `FAIL: stok zip yok` | Service account klasörü görmüyor: paylaşımı ve `client_email`'i kontrol et |
| `FAIL: lunch` | Cihaz ağacı hatası — log'daki satırı bana ilet |
| Panel hiç açılmıyor | Hetzner firewall 8080'i kapatmış; firewall'ı kaldır |
| `UYARI: AP yüklenemedi` | Oturum süresi dolmuş; AP sunucuda kalır — yeni oturum açarım, tek komutla yükleriz |

Sunucuya bağlanmadan müdahale gerekiyorsa Hetzner panelindeki **Console**
(tarayıcı terminali) ile şu komutlar çalışır:

```bash
cat /root/STATUS            # son aşama
tail -50 /root/build.log    # son satırlar
systemctl status a15-build  # servis durumu
```
