/*
 * SPDX-License-Identifier: Apache-2.0
 *
 * camprobe — cihaz içi kamera HAL probe aracı (aşama C0).
 *
 * Ne yapar:
 *   1. Servis yöneticisinde kamera ile ilgili servisleri listeler.
 *   2. Her servis için AIDL/HIDL arayüz tanımlayıcısını yazdırır.
 *   3. Samsung sağlayıcısına erişilebiliyorsa kamera ID listesini ister.
 *
 * NEDEN GEREKLİ: köprü yazmak için hangi arayüzün hangi sürümünün ayakta
 * olduğunu bilmek zorunlu. `lshal` HIDL tarafını gösterir, AIDL tarafı için
 * bu araç gerekir (AIDL servisleri `service list`te görünür ama descriptor
 * bilgisi sınırlıdır).
 *
 * DURUM: iskelet. Samsung arayüz başlıkları (vendor.samsung.hardware.camera.*)
 * cihazdan toplandıktan sonra `querySamsungCameras()` doldurulacak.
 * Bu dosya AOSP ağacına kopyalanana kadar derlenmez (tools/ altında duruyor).
 */

#include <android-base/logging.h>
#include <android/binder_ibinder.h>
#include <android/binder_manager.h>
#include <android/binder_status.h>

#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

namespace {

/**
 * AIDL servis listesini gezer ve kamera ile ilgili olanları yazdırır.
 * Not: AServiceManager_foreach henüz her sürümde yok; bu yüzden
 * bilinen servis adlarını denemek + `service list` çıktısını ayrıştırmak
 * daha taşınabilir. Burada bilinen adlar denenir.
 */
void probeKnownServices() {
    static const char* kCandidates[] = {
        "android.hardware.camera.provider.ICameraProvider/internal/0",
        "android.hardware.camera.provider.ICameraProvider/legacy/0",
        "android.hardware.camera.provider.ICameraProvider/external/0",
        "vendor.samsung.hardware.camera.provider.ICameraProvider/default",
    };

    for (const char* name : kCandidates) {
        AIBinder* binder = AServiceManager_checkService(name);
        if (binder == nullptr) {
            printf("[ ] %-70s yok\n", name);
            continue;
        }
        const char* desc = AIBinder_getInterfaceDescriptor(binder);
        printf("[x] %-70s descriptor=%s\n", name, desc ? desc : "(yok)");
        AIBinder_decStrong(binder);
    }
}

/**
 * Samsung sağlayıcısından kamera ID listesini ister.
 *
 * TODO(C1): vendor.samsung.hardware.camera.provider@4.0 arayüz başlıkları
 * eklendiğinde burada ICameraProvider::getCameraIdList() çağrılacak.
 * Şimdilik yalnızca servisin varlığını raporlar.
 */
void querySamsungCameras() {
    const char* kSamsung =
        "vendor.samsung.hardware.camera.provider.ICameraProvider/default";
    AIBinder* binder = AServiceManager_checkService(kSamsung);
    if (binder == nullptr) {
        printf("\nSamsung sağlayıcısı AIDL adıyla bulunamadı.\n");
        printf("HIDL olabilir: `lshal --types=camera` çıktısına bakın.\n");
        return;
    }
    printf("\nSamsung sağlayıcısı ayakta (AIDL). Kamera listesi için C1 gerekli.\n");
    AIBinder_decStrong(binder);
}

}  // namespace

int main() {
    android::base::InitLogging(nullptr, android::base::StderrLogger);

    printf("=== camprobe (A155F kamera HAL probe) ===\n\n");
    printf("-- bilinen AIDL servis adları --\n");
    probeKnownServices();
    querySamsungCameras();

    printf("\n-- sıradaki adım --\n");
    printf("1. `lshal --types=camera` ve `service list | grep -i camera`\n");
    printf("2. Bu aracın çıktısını tools/bridge/camera/probe.sh ile birleştir\n");
    printf("3. analyze.py -> bridge-config.json\n");
    return 0;
}
