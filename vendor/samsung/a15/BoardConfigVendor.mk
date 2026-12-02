# VINTF manifest'leri (vendor/etc/vintf/manifest/*.xml)
# (PRODUCT_COPY_FILES'a konulamaz: kati reddeder)
DEVICE_MANIFEST_FILE += \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/android.hardware.cas@1.2-service-lazy.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/android.hardware.dumpstate@1.1-service-lazy.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/android.hardware.health@2.1-samsung.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/android.hardware.neuralnetworks-shim-service-mtk.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/android.hardware.sensors@2.0-multihal.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/android.hardware.usb@1.3-service.coral.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/android.hardware.wifi.hostapd.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/android.hardware.wifi.supplicant.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/android.hardware.wifi@1.0-service.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/deviceManifest.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/face-default-sec.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/hyper-default-sec.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/iweaver_v1_manifest.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/lbs_hidl_service@1.0.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/lights-default-sec.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/manifest_android.hardware.drm@1.4-service.clearkey.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/manifest_android.hardware.drm@1.4-service.widevine.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/manifest_apuware_apusys.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/manifest_apuware_hmp.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/manifest_apuware_utils.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/manifest_cameraprovider.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/manifest_hwcomposer.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/memtrack-mediatek.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/nxp.android.hardware.nfc@1.2-service.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/power-default.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/sec_c2_manifest_default0_1_2.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/secaudiohalaidl_manifest.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.authfw@1.0-manifest.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.biometrics.fingerprint@3.0-service.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.radio.exclude.mediatek.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.radio.exclude_ship.mediatek.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.radio_manifest_2_31.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.security.engmode-manifest.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.security.fkeymaster-service.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.security.hdcp.wifidisplay-default.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.security.hermes.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.security.rtts-manifest.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.security.vaultkeeper-manifest.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.security.widevine.keyprov-service.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.sehradio_manifest_2_31.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.snap-default.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.thermal@1.0-manifest.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.tlc.iccc@1.0-manifest.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.tlc.kg-manifest.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.vibrator-default.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.wifi.hostapd.xml \
    vendor/samsung/a15/proprietary/vendor/etc/vintf/manifest/vendor.samsung.hardware.wifi@2.0-service.xml

# ODM VINTF manifest'leri (odm/etc/vintf/*.xml)
# (PRODUCT_COPY_FILES'a konulamaz: kati reddeder)
ODM_MANIFEST_FILES += \
    vendor/samsung/a15/proprietary/odm/etc/vintf/manifest_disabled.xml \
    vendor/samsung/a15/proprietary/odm/etc/vintf/manifest_dsds.xml \
    vendor/samsung/a15/proprietary/odm/etc/vintf/manifest_hce.xml \
    vendor/samsung/a15/proprietary/odm/etc/vintf/manifest_hceese.xml \
    vendor/samsung/a15/proprietary/odm/etc/vintf/manifest_hcesim.xml \
    vendor/samsung/a15/proprietary/odm/etc/vintf/manifest_hcesimese.xml \
    vendor/samsung/a15/proprietary/odm/etc/vintf/manifest_qsqs.xml \
    vendor/samsung/a15/proprietary/odm/etc/vintf/manifest_ss.xml \
    vendor/samsung/a15/proprietary/odm/etc/vintf/manifest_tsts.xml

# Otomatik üretildi: scripts/gen-vendor-makefiles.py
# SPDX-License-Identifier: Apache-2.0
#
# Vendor bölümünde ekstra bir board ayarı yok: tüm blob'lar
# PRODUCT_COPY_FILES ile yerleştiriliyor. Blob'ları önce
# scripts/03-extract-blobs.sh ile vendor/samsung/a15/proprietary/ altına çıkarın.

TARGET_VENDOR_PATH := vendor/samsung/a15
