#
# Copyright (C) 2025 The LineageOS Project
# Copyright (C) 2026 Infinity-X / A155F bring-up
#
# SPDX-License-Identifier: Apache-2.0
#

# BoardConfig.mk'daki DEVICE_PATH product bağlamında GÖRÜNMEZ (board config
# ayrı aşamada okunur). Burada tanımlanmazsa $(DEVICE_PATH)/... boş stringle
# birleşip "/apps/SimGuard/..." gibi kaynak kökü dışı yol üretir ve soong patlar:
#   error: module "soong_filesystem_creator": /apps/SimGuard/... outside of source root
# LOCAL_PATH de product makefile'larında boş stringdir.
DEVICE_PATH := device/samsung/a15

# Güncellenebilir APEX'ler
$(call inherit-product, $(SRC_TARGET_DIR)/product/updatable_apex.mk)

# API seviyesi (cihaz Android 14 / One UI 6 ile çıktı -> shipping 34)
PRODUCT_SHIPPING_API_LEVEL := 34
PRODUCT_TARGET_VNDK_VERSION := 34

# fastbootd (Samsung MTK'da fastboot yok ama fastbootd vendor_boot'ta çalışır)
PRODUCT_PACKAGES += \
    android.hardware.fastboot@1.1-impl-mock \
    fastbootd

# Health
PRODUCT_PACKAGES += \
    android.hardware.health@2.1-impl \
    android.hardware.health@2.1-impl.recovery \
    android.hardware.health@2.1-service

# RRO zorunlu
PRODUCT_ENFORCE_RRO_TARGETS := *

# Dinamik bölümler
PRODUCT_USE_DYNAMIC_PARTITIONS := true
PRODUCT_BUILD_SUPER_PARTITION := true

# Ürün özellikleri
PRODUCT_CHARACTERISTICS := phone

# ---------------------------------------------------------------------------
# Rootdir / init
# ---------------------------------------------------------------------------
PRODUCT_PACKAGES += \
    init.insmod.sh \
    install-recovery.sh

PRODUCT_PACKAGES += \
    fstab.emmc \
    factory_init.connectivity.common.rc \
    factory_init.connectivity.rc \
    factory_init.project.rc \
    factory_init.rc \
    init.aee.rc \
    init.audio.samsung.rc \
    init.cgroup.rc \
    init.connectivity.common.rc \
    init.connectivity.rc \
    init.modem.rc \
    init.mt6789.rc \
    init.mt6789.usb.rc \
    init.mtkgki.rc \
    init.project.rc \
    init.sec.rc \
    init_connectivity.rc \
    meta_init.connectivity.common.rc \
    meta_init.connectivity.rc \
    meta_init.modem.rc \
    meta_init.project.rc \
    meta_init.rc \
    meta_init.vendor.rc \
    multi_init.rc \
    init.recovery.mt6789.rc \
    init.recovery.samsung.rc

PRODUCT_COPY_FILES += \
    $(DEVICE_PATH)/rootdir/etc/fstab.emmc:$(TARGET_COPY_OUT_RAMDISK)/fstab.emmc

# Infinity-X / A155F özelleştirmeleri (SIM watchdog, IMS, biometri, kamera, güç)
PRODUCT_PACKAGES += \
    simguard

PRODUCT_COPY_FILES += \
    $(DEVICE_PATH)/apps/SimGuard/privapp-permissions-simguard.xml:$(TARGET_COPY_OUT_SYSTEM)/etc/permissions/privapp-permissions-simguard.xml

$(call inherit-product, vendor/samsung/a15/props/props.mk)

# ---------------------------------------------------------------------------
# Soong
# ---------------------------------------------------------------------------
PRODUCT_SOONG_NAMESPACES += \
    $(DEVICE_PATH)

# Proprietary
$(call inherit-product, vendor/samsung/a15/a15-vendor.mk)
