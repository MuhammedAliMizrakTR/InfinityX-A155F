#
# Copyright (C) 2025 The LineageOS Project
# Copyright (C) 2026 Infinity-X / A155F bring-up
#
# SPDX-License-Identifier: Apache-2.0
#

# Infinity-X ortak yapılandırması
$(call inherit-product, vendor/infinity/config/common_full_phone.mk)

# 64-bit + telefon temeli
$(call inherit-product, $(SRC_TARGET_DIR)/product/core_64_bit.mk)
$(call inherit-product, $(SRC_TARGET_DIR)/product/full_base_telephony.mk)

# Cihaz
$(call inherit-product, device/samsung/a15/device.mk)

# ---------------------------------------------------------------------------
# Kimlik
# ---------------------------------------------------------------------------
PRODUCT_DEVICE := a15
PRODUCT_NAME := infinity_a15
PRODUCT_BRAND := samsung
PRODUCT_MODEL := SM-A155F
PRODUCT_MANUFACTURER := samsung
PRODUCT_GMS_CLIENTID_BASE := android-samsung-ss

# ---------------------------------------------------------------------------
# Parmak izi ekran altında değil (yan tuş) -> UDFPS kapalı
# ---------------------------------------------------------------------------
TARGET_HAS_UDFPS := false

# Derleme kimliği (stok: A155FXXS7CYG4 / One UI 15)
PRODUCT_BUILD_PROP_OVERRIDES += \
    PRIVATE_BUILD_DESC="a15nsxx-user 15 AP3A.240905.015.A2 A155FXXS7CYG4 release-keys"

BUILD_FINGERPRINT := samsung/a15nsxx/a15:15/AP3A.240905.015.A2/A155FXXS7CYG4:user/release-keys

# ---------------------------------------------------------------------------
# Maintainer (Infinity-X derleme meta verisi)
# ---------------------------------------------------------------------------
INFINITY_MAINTAINER := "Mualiy (github.com/Mualiy)"
