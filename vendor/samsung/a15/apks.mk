#
# Otomatik üretildi: scripts/gen-vendor-makefiles.py
# APK'lar PRODUCT_COPY_FILES'a konamaz; BUILD_PREBUILT modülü olarak
# kurulurlar (kati: 'Prebuilt apk found in PRODUCT_COPY_FILES').
# SPDX-License-Identifier: Apache-2.0

LOCAL_PATH := $(call my-dir)

include $(CLEAR_VARS)
LOCAL_MODULE := GoogleTetheringResOverlay
LOCAL_MODULE_CLASS := APPS
LOCAL_MODULE_SUFFIX := .apk
LOCAL_SRC_FILES := proprietary/vendor/app/GoogleTetheringResOverlay/GoogleTetheringResOverlay.apk
LOCAL_CERTIFICATE := PRESIGNED
LOCAL_DEX_PREOPT := false
LOCAL_MODULE_PATH := $(TARGET_OUT_VENDOR)/app/GoogleTetheringResOverlay
include $(BUILD_PREBUILT)

include $(CLEAR_VARS)
LOCAL_MODULE := InProcessTetheringResOverlay
LOCAL_MODULE_CLASS := APPS
LOCAL_MODULE_SUFFIX := .apk
LOCAL_SRC_FILES := proprietary/vendor/app/InProcessTetheringResOverlay/InProcessTetheringResOverlay.apk
LOCAL_CERTIFICATE := PRESIGNED
LOCAL_DEX_PREOPT := false
LOCAL_MODULE_PATH := $(TARGET_OUT_VENDOR)/app/InProcessTetheringResOverlay
include $(BUILD_PREBUILT)

include $(CLEAR_VARS)
LOCAL_MODULE := TetheringResOverlay
LOCAL_MODULE_CLASS := APPS
LOCAL_MODULE_SUFFIX := .apk
LOCAL_SRC_FILES := proprietary/vendor/app/TetheringResOverlay/TetheringResOverlay.apk
LOCAL_CERTIFICATE := PRESIGNED
LOCAL_DEX_PREOPT := false
LOCAL_MODULE_PATH := $(TARGET_OUT_VENDOR)/app/TetheringResOverlay
include $(BUILD_PREBUILT)

