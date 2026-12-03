#!/usr/bin/env python3
"""23-products-guard.py — kırık AndroidProducts.mk dosyalarını önceden bul/devre dışı bırak.

Kati hatası:
  device/google/cuttlefish/AndroidProducts.mk:19: error: COMMON_LUNCH_CHOICES
  contains products(s) not defined in this file: aosp_cf_arm64_auto ...

Sebep: yarım repo sync — dosya, .mk'si ağaçta olmayan ürünleri listeliyor.
build/make/core/product_config.mk tüm listeleri koşulsuz okuduğu için kati durur;
bu cihazlar bizim derlememizi ilgilendirmez.

Bu script her AndroidProducts.mk için:
  - PRODUCT_MAKEFILES'taki ürün adlarını (.mk dosya adları)
  - COMMON_LUNCH_CHOICES'taki <ürün>-<variant> girdilerini
karşılaştırır; tanımsız ürün varsa dosyayı <dosya>.disabled-a15 yapar.

Kullanım:
  python3 23-products-guard.py                 # bul + devre dışı bırak
  python3 23-products-guard.py --dry-run       # sadece raporla
  python3 23-products-guard.py --restore       # .disabled-a15 dosyalarını geri al
"""
import argparse, glob, os, re, sys

VARIANTS = ("userdebug", "user", "eng")


def analyse(path):
    """(eksik_ürünler, tanımlı_ürünler) döndür"""
    try:
        text = open(path, errors="replace").read()
    except OSError:
        return [], []
    # yorumları at
    text = "\n".join(l for l in text.splitlines() if not l.lstrip().startswith("#"))

    products = set()
    for m in re.finditer(r"([\w.+-]+)\.mk\b", text):
        products.add(m.group(1))

    choices = set()
    for m in re.finditer(r"\b([\w.+-]+)-(?:%s)\b" % "|".join(VARIANTS), text):
        choices.add(m.group(1))

    missing = sorted(c for c in choices if c not in products)
    return missing, sorted(products)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=os.path.expanduser("~/infinity-x"))
    ap.add_argument("--roots", default="device,vendor")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--restore", action="store_true")
    a = ap.parse_args()

    src = os.path.abspath(os.path.expanduser(a.src))
    if not os.path.isdir(src):
        sys.exit("✗ kaynak yok: %s" % src)

    if a.restore:
        n = 0
        for f in glob.glob(os.path.join(src, "**", "*.mk.disabled-a15"), recursive=True):
            os.rename(f, f[: -len(".disabled-a15")])
            print("↩ geri alındı: %s" % os.path.relpath(f, src))
            n += 1
        print("%d dosya geri alındı" % n)
        return 0

    files = []
    for r in a.roots.split(","):
        files += glob.glob(os.path.join(src, r, "**", "AndroidProducts.mk"), recursive=True)
    files = sorted(set(f for f in files if "/out/" not in f))

    bad = 0
    for f in files:
        rel = os.path.relpath(f, src)
        missing, products = analyse(f)
        if not products:
            continue                          # ürün tanımlamıyor → karışma
        if not missing:
            continue
        bad += 1
        print("✗ %s" % rel)
        print("    tanımsız ürün: %s" % " ".join(missing[:6]) + (" ..." if len(missing) > 6 else ""))
        if a.dry_run:
            print("    (dry-run: taşınmadı)")
            continue
        os.rename(f, f + ".disabled-a15")
        print("    ✓ %s.disabled-a15 (geri: --restore)" % rel)

    if bad == 0:
        print("✓ tüm AndroidProducts.mk tutarlı (%d dosya)" % len(files))
    elif not a.dry_run:
        print("\n%d kırık dosya devre dışı bırakıldı" % bad)
    return 0


if __name__ == "__main__":
    sys.exit(main())
