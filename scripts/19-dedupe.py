#!/usr/bin/env python3
"""19-dedupe.py — PRODUCT_COPY_FILES ↔ soong install çakışmalarını bul ve temizle.

Kati hatası:
  error: overriding commands for target `out/target/product/a15/system/etc/audio_effects.xml',
  previously defined at out/soong/installs-infinity_a15.mk:233601

Sebep: aynı hedefe hem soong modülü (prebuilt_etc / copy) hem bizim
PRODUCT_COPY_FILES satırımız kuruluyor. Kati "overriding commands" ile durur.

Bu script:
  1) out/soong/installs-*.mk içindeki TÜM hedef yollarını çıkarır
  2) vendor/samsung/a15/*.mk içindeki PRODUCT_COPY_FILES hedefleriyle karşılaştırır
  3) çakışan satırları (varsayılan) siler — çünkü soong zaten kuruyor
  4) yedek bırakır (*.mk.bak-dedupe), --dry-run ile sadece raporlar

Kullanım:
  python3 scripts/19-dedupe.py                 # otomatik bul (SRC=$HOME/infinity-x)
  python3 scripts/19-dedupe.py --dry-run       # sadece göster
  python3 scripts/19-dedupe.py --src ~/infinity-x --mk vendor/samsung/a15/a15-vendor.mk
  python3 scripts/19-dedupe.py --list          # çakışma yoksa da hedef sayısını yaz
"""
import argparse, glob, os, re, shutil, sys

OUT_TOKENS = {
    "TARGET_COPY_OUT_SYSTEM": "system",
    "TARGET_COPY_OUT_SYSTEM_EXT": "system_ext",
    "TARGET_COPY_OUT_VENDOR": "vendor",
    "TARGET_COPY_OUT_PRODUCT": "product",
    "TARGET_COPY_OUT_ODM": "odm",
    "TARGET_COPY_OUT_SYSTEM_DLKM": "system_dlkm",
    "TARGET_COPY_OUT_VENDOR_DLKM": "vendor_dlkm",
    "TARGET_COPY_OUT_ODM_DLKM": "odm_dlkm",
    "TARGET_COPY_OUT_RAMDISK": "ramdisk",
    "TARGET_COPY_OUT_DATA": "data",
    "TARGET_COPY_OUT_ROOT": "root",
    "TARGET_COPY_OUT_RECOVERY": "recovery",
}

def norm_copy_dest(dest: str) -> str:
    d = dest.strip()
    for token, part in OUT_TOKENS.items():
        d = d.replace("$(%s)" % token, part).replace("${%s}" % token, part)
    d = d.lstrip("/")
    return d

def device_suffix(path: str, product: str):
    """.../out/target/product/<dev>/system/etc/x.xml → system/etc/x.xml"""
    m = re.search(r"(?:out/target/product|TARGET_PRODUCT_OUT)/%s/(.+)$" % re.escape(product), path)
    if m:
        return m.group(1).rstrip(":")
    m = re.search(r"\$\(PRODUCT_OUT\)/(.+)$", path)
    if m:
        return m.group(1).rstrip(":")
    return None

def soong_targets(src: str, product: str):
    """installs-*.mk dosyalarındaki hedef yolları → {suffix: 'dosya:satır'}"""
    found = {}
    files = glob.glob(os.path.join(src, "out/soong/**/installs-*.mk"), recursive=True)
    files += glob.glob(os.path.join(src, "out/soong/installs-*.mk"))
    for f in sorted(set(files)):
        try:
            with open(f, errors="replace") as fh:
                for i, line in enumerate(fh, 1):
                    if ":" not in line or line.startswith(("#", " ", "\t")):
                        continue
                    target = line.split(":", 1)[0].strip()
                    if not target or "/" not in target:
                        continue
                    suf = device_suffix(target, product)
                    if suf:
                        found.setdefault(suf, "%s:%d" % (os.path.relpath(f, src), i))
        except OSError:
            pass
    return found

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=os.path.expanduser("~/infinity-x"))
    ap.add_argument("--product", default="a15")
    ap.add_argument("--mk", action="append", default=None,
                    help="taranacak .mk (varsayılan: vendor/samsung/a15/*.mk)")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--list", action="store_true")
    a = ap.parse_args()

    src = os.path.abspath(os.path.expanduser(a.src))
    if not os.path.isdir(os.path.join(src, "out")):
        sys.exit("✗ %s/out yok — kaynak ağacı yanlış mı?" % src)

    targets = soong_targets(src, a.product)
    if not targets:
        sys.exit("✗ installs-*.mk bulunamadı (soong analizi bitmemiş olabilir) — "
                 "önce soong'un üretmesi gerekir: m nothing veya başarısız derleme sonrası çalışır")
    print("· soong hedefi: %d yolu (installs-*.mk)" % len(targets))

    mks = a.mk or [os.path.join("vendor/samsung/a15", x)
                   for x in ("a15-vendor.mk", "apks.mk", "Android.mk")]
    total_removed = 0
    for rel in mks:
        path = rel if os.path.isabs(rel) else os.path.join(src, rel)
        if not os.path.exists(path):
            print("· atlandı (yok): %s" % rel); continue
        with open(path, errors="replace") as fh:
            lines = fh.readlines()

        removed, keep, details = 0, [], []
        for line in lines:
            m = re.search(r"(\S+):(?:\$\(TARGET_COPY_OUT_[A-Z_]+\)|\S)*?/([^\s\\]+)\s*\\?\s*$", line)
            # daha güvenilir: satırdaki "kaynak:hedef" çiftini bul
            if "PRODUCT_COPY_FILES" in line or line.lstrip().startswith("#"):
                keep.append(line); continue
            pair = None
            if ":" in line and not line.strip().startswith(":"):
                pair = line.strip().rstrip("\\").strip()
            if pair and ":" in pair:
                dest = pair.rsplit(":", 1)[1].strip()
                d = norm_copy_dest(dest)
                # hedef "system/etc/x.xml" gibi mi?
                cand = d
                hit = targets.get(cand) or targets.get(cand.lstrip("./"))
                if hit:
                    removed += 1
                    details.append((pair.split(":", 1)[0], d, hit))
                    continue
            keep.append(line)

        if removed == 0:
            print("✓ temiz: %s (çakışma yok)" % rel); continue

        print("\n%s: %d çakışan satır" % (rel, removed))
        for srcf, d, hit in details:
            print("   - %s → %s   (soong: %s)" % (srcf, d, hit))
        if a.dry_run:
            print("   (dry-run: yazılmadı)"); continue

        shutil.copy2(path, path + ".bak-dedupe")
        with open(path, "w") as fh:
            fh.writelines(keep)
        print("   ✓ silindi (yedek: %s.bak-dedupe)" % rel)
        total_removed += removed

    if total_removed:
        print("\n✓ toplam %d satır silindi → kati çakışması giderildi" % total_removed)
        print("  geri almak için: mv <dosya>.bak-dedupe <dosya>")
    elif a.dry_run:
        print("\n(dry-run) değişiklik yazılmadı")
    return 0

if __name__ == "__main__":
    sys.exit(main())
