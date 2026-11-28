# sepolicy/vendor

Burada **yalnız** gerçekten gerekli kurallar tutulur. Kural yazmadan önce:

1. `adb shell dmesg | grep avc` ile ihlali gör.
2. Hangi domain'in hangi type'a eriştiğini yaz.
3. En dar kuralı ekle (`allow a b:class perm;`), `permissive` **kullanma**.

`BoardConfig.mk` içinde `BOARD_SEPOLICY_DIRS += $(DEVICE_PATH)/sepolicy/vendor`
tanımlı; bu klasördeki `.te` / `file_contexts` dosyaları derlemeye girer.

## Şu an planlanan kurallar

| Dosya | Ne zaman gerekir |
|---|---|
| `simguard.te` | SimGuard bir init servisi olsaydı (şu an **uygulama**, gerek yok) |
| `camera_bridge.te` | Kamera köprüsü (`tools/bridge/camera`) yazıldığında |
| `fingerprint_bridge.te` | Biyometri köprüsü yazıldığında |

> Not: `*.te.txt` uzantılı dosyalar derlemeye **girmez**; taslak olarak durur.

## Köprü servisleri için tipik gereksinimler

```
type hal_camera_bridge, domain;
type hal_camera_bridge_exec, exec_type, vendor_file_type, file_type;
init_daemon_domain(hal_camera_bridge)
hal_server_domain(hal_camera_bridge, hal_camera)
allow hal_camera_bridge hal_camera_default:service_manager find;
```
(Tam kural seti, gerçek `avc` ihlallerine göre yazılacak.)
