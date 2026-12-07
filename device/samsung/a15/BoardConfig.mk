#
# Copyright (C) 2025 The LineageOS Project
# Copyright (C) 2026 Infinity-X / A155F bring-up
#
# SPDX-License-Identifier: Apache-2.0
#
# Samsung Galaxy A15 4G  (SM-A155F / a15nsxx / MT6789 Helio G99 / One UI 15 base)
# Kaynak: cihazın kendi lpdump + lpunpack çıktıları (Drive: a155f-super-metadata.json)
#

DEVICE_PATH := device/samsung/a15

# ---------------------------------------------------------------------------
# Mimari
# ---------------------------------------------------------------------------
TARGET_ARCH := arm64
TARGET_ARCH_VARIANT := armv8-a
TARGET_CPU_ABI := arm64-v8a
TARGET_CPU_ABI2 :=
TARGET_CPU_VARIANT := generic
TARGET_CPU_VARIANT_RUNTIME := cortex-a55

TARGET_2ND_ARCH := arm
TARGET_2ND_ARCH_VARIANT := armv7-a-neon
TARGET_2ND_CPU_ABI := armeabi-v7a
TARGET_2ND_CPU_ABI2 := armeabi
TARGET_2ND_CPU_VARIANT := generic
TARGET_2ND_CPU_VARIANT_RUNTIME := cortex-a55

# ---------------------------------------------------------------------------
# Bootloader / platform
# ---------------------------------------------------------------------------
TARGET_BOOTLOADER_BOARD_NAME := a15
TARGET_NO_BOOTLOADER := true
TARGET_BOARD_PLATFORM := mt6789

# ---------------------------------------------------------------------------
# Ekran
# ---------------------------------------------------------------------------
TARGET_SCREEN_DENSITY := 450

# ---------------------------------------------------------------------------
# Kernel  (5.10.226 GKI — stock A155FXXS7CYG4)
#
# İki mod:
#   TARGET_FORCE_PREBUILT_KERNEL := true   -> Drive'daki derlenmiş kernel/dtb/dtbo
#   TARGET_FORCE_PREBUILT_KERNEL := false  -> kernel/samsung/a15 kaynağından derle
#
# Prebuilt dosyaları repoda TUTULMAZ (bkz. device/samsung/a15/prebuilts/README.md).
# ---------------------------------------------------------------------------
BOARD_BOOTIMG_HEADER_VERSION := 4
BOARD_KERNEL_BASE := 0x3fff8000
BOARD_KERNEL_CMDLINE := bootopt=64S3,32N2,64N2 loop.max_part=7
BOARD_KERNEL_PAGESIZE := 4096
BOARD_MKBOOTIMG_ARGS += --header_version $(BOARD_BOOTIMG_HEADER_VERSION)
BOARD_KERNEL_IMAGE_NAME := Image
BOARD_INCLUDE_DTB_IN_BOOTIMG := true
BOARD_KERNEL_SEPARATED_DTBO := true
TARGET_KERNEL_CONFIG := a15_defconfig
TARGET_KERNEL_SOURCE := kernel/samsung/a15
TARGET_KERNEL_CLANG_COMPILE := true

TARGET_FORCE_PREBUILT_KERNEL := true
ifeq ($(TARGET_FORCE_PREBUILT_KERNEL),true)
TARGET_PREBUILT_KERNEL := $(DEVICE_PATH)/prebuilts/kernel
TARGET_PREBUILT_DTB := $(DEVICE_PATH)/prebuilts/dtb.img
BOARD_MKBOOTIMG_ARGS += --dtb $(TARGET_PREBUILT_DTB)
BOARD_INCLUDE_DTB_IN_BOOTIMG :=
BOARD_PREBUILT_DTBOIMAGE := $(DEVICE_PATH)/prebuilts/dtbo.img
BOARD_KERNEL_SEPARATED_DTBO :=
endif

# ---------------------------------------------------------------------------
# HAZIR BOOT İMAJLARI (Drive'daki kernel tar'ları böyle geliyor)
#
# Drive'daki `*_GKI.tar` dosyaları 67.108.864 B'lik HAZIR bir boot.img
# içeriyor (log: "boot.img: 67108864 bytes, sha256=2eb87130..."). Yani
# kernel kaynağı YOK; derlenmiş boot imajı var. Bu durumda mkbootimg
# çalıştırılmaz, imaj doğrudan paketlenir:
#
#   prebuilts/boot.img        -> BOARD_PREBUILT_BOOTIMAGE
#   prebuilts/vendor_boot.img -> BOARD_PREBUILT_VENDOR_BOOTIMAGE (stok AP'den)
#   prebuilts/dtbo.img        -> BOARD_PREBUILT_DTBOIMAGE      (stok AP'den)
#
# Kernel kaynağı derlemek isterseniz bu dosyaları SİLİN ve
# TARGET_FORCE_PREBUILT_KERNEL := false yapın.
# ---------------------------------------------------------------------------
ifneq ($(wildcard $(DEVICE_PATH)/prebuilts/boot.img),)
BOARD_PREBUILT_BOOTIMAGE := $(DEVICE_PATH)/prebuilts/boot.img
endif
ifneq ($(wildcard $(DEVICE_PATH)/prebuilts/vendor_boot.img),)
BOARD_PREBUILT_VENDOR_BOOTIMAGE := $(DEVICE_PATH)/prebuilts/vendor_boot.img
endif

# ---------------------------------------------------------------------------
# Bölümler  (a155f-super-metadata.json — CIHAZDAN OKUNDU, tahmin değil)
#
#   block_devices:
#     super   size 11744051200  block 4096  alignment 1048576
#   groups:
#     main    maximum_size 11739856896
#   lp partitions (stock):
#     system 5769207808 | odm 1650688 | product 1837219840
#     system_ext 525639680 | vendor 1184497664 | vendor_dlkm 36745216
# ---------------------------------------------------------------------------
BOARD_FLASH_BLOCK_SIZE := 262144
BOARD_BOOTIMAGE_PARTITION_SIZE := 67108864
BOARD_VENDOR_BOOTIMAGE_PARTITION_SIZE := 67108864
BOARD_RECOVERYIMAGE_PARTITION_SIZE := 83886080
# avbtool bölüm boyutunun 4096'nın katı olmasını ister; 285040 (imaj boyutu)
# değil, yukarı yuvarlanmış 286720 kullanılır (fark 1680 bayt; gerçek dtbo
# bölümü MB mertebesinde olduğu için güvenli).
BOARD_DTBOIMG_PARTITION_SIZE := 286720

BOARD_SUPER_PARTITION_SIZE := 11744051200
BOARD_SUPER_PARTITION_GROUPS := samsung_dynamic_partitions
BOARD_SAMSUNG_DYNAMIC_PARTITIONS_PARTITION_LIST := \
    system \
    vendor \
    odm \
    product \
    system_ext \
    vendor_dlkm
BOARD_SAMSUNG_DYNAMIC_PARTITIONS_SIZE := 11739856896
# Her lp bölümünün minimum boyutu (lpmake "undefined" bölüm üretmesin)
BOARD_VENDORIMAGE_PARTITION_RESERVED_SIZE := 8388608

# ---------------------------------------------------------------------------
# Özellikler (prop dosyaları)
# ---------------------------------------------------------------------------
TARGET_SYSTEM_PROP += $(DEVICE_PATH)/system.prop
TARGET_VENDOR_PROP += $(DEVICE_PATH)/vendor.prop
TARGET_PRODUCT_PROP += $(DEVICE_PATH)/product.prop
TARGET_SYSTEM_EXT_PROP += $(DEVICE_PATH)/system_ext.prop
TARGET_ODM_PROP += $(DEVICE_PATH)/odm.prop
TARGET_ODM_DLKM_PROP += $(DEVICE_PATH)/odm_dlkm.prop
TARGET_VENDOR_DLKM_PROP += $(DEVICE_PATH)/vendor_dlkm.prop

# ---------------------------------------------------------------------------
# Recovery
#
# NOT: Bu ağaç AOSP/Infinity-X recovery'sini üretir. Günlük kullanımda asıl
# kurtarma aracı OrangeFox/TWRP'dir (bkz. docs/06-RECOVERY.md, recovery/).
# ---------------------------------------------------------------------------
TARGET_RECOVERY_FSTAB := $(DEVICE_PATH)/rootdir/etc/fstab.emmc
BOARD_INCLUDE_RECOVERY_DTBO := true
TARGET_RECOVERY_PIXEL_FORMAT := BGRA_8888
TARGET_USERIMAGES_USE_EXT4 := true
TARGET_USERIMAGES_USE_F2FS := true
TARGET_RECOVERY_UI_MARGIN_HEIGHT := 120

# ---------------------------------------------------------------------------
# Verified Boot
#
# Samsung bootloader'ı vbmeta ile oynanmışsa boot ETMEZ. flags 3 =
# HASHTREE_DISABLED | VERIFICATION_DISABLED. Odin paketine mutlaka vbmeta.img ve
# vbmeta_system.img girmelidir (bkz. scripts/05-make-ap-tar.py).
# ---------------------------------------------------------------------------
# KAPALI: dtbo/boot/vendor_boot imajları stok ROM'dan geliyor (Samsung imzalı).
# Üzerlerine AOSP test anahtarıyla hash footer eklenince avbtool sığmıyor:
#   Image size of 285040 exceeds maximum image size of 217088 ...
# Ayrıca stok imzayı kendi anahtarımızla değiştirmek yanlış olur. Bootloader
# açık olduğu için AVB zorunlu değil; imajlar ham kopyalanır.
BOARD_AVB_ENABLE := false
BOARD_AVB_MAKE_VBMETA_IMAGE_ARGS += --flags 3
BOARD_AVB_RECOVERY_KEY_PATH := external/avb/test/data/testkey_rsa4096.pem
BOARD_AVB_RECOVERY_ALGORITHM := SHA256_RSA4096
BOARD_AVB_RECOVERY_ROLLBACK_INDEX := 1
BOARD_AVB_RECOVERY_ROLLBACK_INDEX_LOCATION := 1
BOARD_AVB_VENDOR_BOOT_KEY_PATH := external/avb/test/data/testkey_rsa4096.pem
BOARD_AVB_VENDOR_BOOT_ALGORITHM := SHA256_RSA4096
BOARD_AVB_VENDOR_BOOT_ROLLBACK_INDEX := 1
BOARD_AVB_VENDOR_BOOT_ROLLBACK_INDEX_LOCATION := 1

# ---------------------------------------------------------------------------
# VINTF / SELinux
# ---------------------------------------------------------------------------
DEVICE_MANIFEST_FILE += $(DEVICE_PATH)/manifest.xml
BOARD_SEPOLICY_DIRS += $(DEVICE_PATH)/sepolicy/vendor

# ---------------------------------------------------------------------------
# exFAT araçları (fsck.exfat / mkfs.exfat → external/exfatprogs)
# ---------------------------------------------------------------------------
# AOSP'nin shell_and_utilities_system modülü bu ikisini ZORUNLU ister.
# external/exfatprogs projesi yoksa (bozuk sync, silinmiş ağaç) kati şu hatayla
# durur:
#   main.mk:497: TARGET module shell_and_utilities_system requires
#                non-existent TARGET module: fsck.exfat
# Ağaç varsa gerçek araçlar derlenir; yoksa derlemeyi kırmamak için kontrol
# kapatılır (exFAT SD kart desteği o ROM'da olmaz).
ifeq ($(wildcard external/exfatprogs/Android.bp),)
    BUILD_BROKEN_MISSING_REQUIRED_MODULES := true
endif

# Blob'lar (2874 dosya, .so dahil) PRODUCT_COPY_FILES ile yerleştiriliyor.
# AOSP'nin "check-non-elf-file" denetimi ELF prebuilt'leri kopyalamayı yasaklar
# (cc_prebuilt_library_shared kullanın der). Stok blob dağıtımı bu yolu
# gerektirdiği için denetim kapatılır; aksi halde ilk .so'da derleme durur:
#   found ELF prebuilt in PRODUCT_COPY_FILES, use cc_prebuilt_binary /
#   cc_prebuilt_library_shared instead.
BUILD_BROKEN_ELF_PREBUILT_PRODUCT_COPY_FILES := true

# ---------------------------------------------------------------------------
# Proprietary
# ---------------------------------------------------------------------------
include vendor/samsung/a15/BoardConfigVendor.mk
