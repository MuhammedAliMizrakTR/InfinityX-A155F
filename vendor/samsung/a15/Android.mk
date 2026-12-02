#
# SPDX-License-Identifier: Apache-2.0
#
# Bu ağaç blob'ları PRODUCT_COPY_FILES ile yerleştirir (bkz. a15-vendor.mk).
# Modül tabanlı üretim için extract-files.sh + setup-makefiles.sh kullanın.
#
LOCAL_PATH := $(call my-dir)

ifeq ($(TARGET_DEVICE),a15)
include $(call all-subdir-makefiles,$(LOCAL_PATH))
# APK'lar (PRODUCT_COPY_FILES'a konamaz → BUILD_PREBUILT). Üretilen dosya:
# scripts/gen-vendor-makefiles.py → vendor/samsung/a15/apks.mk
include $(call my-dir)/apks.mk
endif
