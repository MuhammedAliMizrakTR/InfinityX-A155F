#
# A155F / Infinity-X — ek özellik property'leri
# SPDX-License-Identifier: Apache-2.0
#
# KURAL: Buraya yalnızca (a) stok ROM'da zaten var olan, ya da (b) bilinen
# MTK/AOSP property'leri girer. Her satırın yanındaki [DOGRULA] etiketi,
# cihazda `getprop` / `dumpsys` ile teyit edilmesi gerektiğini söyler.
# Doğrulanmamış bir property boot'u bozmaz (bilinmeyen property yok sayılır)
# ama "düzeldi" diye de varsayılmaz.
#

# ---------------------------------------------------------------------------
# IMS / VoLTE / VoWiFi  (MTK IMS — vendor/bin/hw/mtk_ims? stok: MtkIms)
# ---------------------------------------------------------------------------
# MTK IMS yığınını açık tut (stok One UI'da zaten açık)          [DOGRULA]
PRODUCT_VENDOR_PROPERTIES += persist.vendor.mtk.volte.enable=1
# Operatör VoLTE provizyonunu zorla (AOSP ImsManager tarafı)      [DOGRULA]
PRODUCT_VENDOR_PROPERTIES += persist.dbg.ims_volte_enable=1
PRODUCT_VENDOR_PROPERTIES += persist.dbg.volte_avail_ovr=1
PRODUCT_VENDOR_PROPERTIES += persist.dbg.vt_avail_ovr=1
PRODUCT_VENDOR_PROPERTIES += persist.dbg.wfc_avail_ovr=1
# IMS servis paketi: One UI'da com.samsung.ims; AOSP'de MtkIms'ye düşer
PRODUCT_VENDOR_PROPERTIES += persist.vendor.ims.mtk.carrier_config=1

# ---------------------------------------------------------------------------
# Radyo / SIM düşmesi (6 saat sorunu) — watchdog ile birlikte çalışır
# ---------------------------------------------------------------------------
# Modem watchdog'u kapatma: MTK'da aee/mdreset davranışını etkiler      [DOGRULA]
PRODUCT_VENDOR_PROPERTIES += persist.vendor.radio.aosp_phone_app=1
PRODUCT_VENDOR_PROPERTIES += persist.vendor.radio.enable_modem_watchdog=1
# SIM algılama gecikmesini kısalt
PRODUCT_VENDOR_PROPERTIES += persist.vendor.radio.sim_detection_delay=5

# ---------------------------------------------------------------------------
# Kamera  (bkz. docs/05-SAMSUNG-KAMERA.md — deneysel)
# ---------------------------------------------------------------------------
# RAW akışı isteği; HAL gerçekten RAW üretmiyorsa etkisizdir.
PRODUCT_VENDOR_PROPERTIES += persist.vendor.camera.raw.enable=1
# MTK: 3. taraf kamera uygulamalarına ek (aux) kamera listesi
PRODUCT_VENDOR_PROPERTIES += persist.vendor.camera.aux.packagelist=org.codeaurora.snapcam,com.google.android.GoogleCamera,com.android.camera2

# ---------------------------------------------------------------------------
# Bluetooth / Wi-Fi
# ---------------------------------------------------------------------------
# A2DP offload'u stok vendor.prop ile aynı tut (sbc-aac)
PRODUCT_VENDOR_PROPERTIES += persist.vendor.bluetooth.a2dp_offload.disabled=false

# ---------------------------------------------------------------------------
# Stabilite / güç
# ---------------------------------------------------------------------------
# MTK termal + performans servisleri stok vendor'da; AOSP tarafında
# "vendor.system_health" kullanılabilir olsun diye kapatılmaz.
PRODUCT_VENDOR_PROPERTIES += ro.vendor.mtk.system_health.enable=1
