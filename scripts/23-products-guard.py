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
import argparse, glob, os, re, shutil, sys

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


def prune_module_list(src, outdir="out"):
    """soong'un ürettiği out/.module_paths/AndroidProducts.mk.list içindeki
    artık var olmayan yolları çıkar (product_config.mk:151 bu dosyayı okur)."""
    p = os.path.join(src, outdir, ".module_paths", "AndroidProducts.mk.list")
    if not os.path.exists(p):
        return 0, 0
    try:
        lines = [l.rstrip("\n") for l in open(p, errors="replace")]
    except OSError:
        return 0, 0
    keep, dropped = [], []
    for l in lines:
        t = l.strip()
        if not t:
            keep.append(l); continue
        rel = t[2:] if t.startswith("./") else t
        if os.path.exists(os.path.join(src, rel)):
            keep.append(l)
        else:
            dropped.append(t)
    if dropped:
        shutil.copy2(p, p + ".bak-a15")
        with open(p, "w") as fh:
            fh.write("\n".join(keep) + ("\n" if keep else ""))
    return len(dropped), len(keep)


def includes_of(path):
    """dosyanın include ettiği yollar (göreli çözülmüş)"""
    out = []
    try:
        for line in open(path, errors="replace"):
            ls = line.strip()
            if ls.startswith("#"):
                continue
            m = re.match(r"^(?:-)?include\s+(\S+)", ls)
            if not m:
                continue
            t = m.group(1)
            t = t.replace("$(LOCAL_DIR)", os.path.dirname(path))
            t = t.replace("$(LOCAL_PATH)", os.path.dirname(path))
            if "$(" in t or "${" in t:
                continue          # çözemediğimiz değişken → yanlış pozitif verme
            out.append(t)
    except OSError:
        pass
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=os.path.expanduser("~/infinity-x"))
    ap.add_argument("--roots", default="device,vendor")
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--restore", action="store_true")
    ap.add_argument("--aggressive", action="store_true",
                    help="bizim cihaz dışındaki TÜM AndroidProducts.mk'yi devre dışı bırak")
    ap.add_argument("--keep", default="device/samsung/a15",
                    help="--aggressive modunda korunacak dizin (varsayılan: device/samsung/a15)")
    ap.add_argument("--verbose", action="store_true")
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

    if a.verbose or a.aggressive:
        print("· bulunan AndroidProducts.mk: %d" % len(files))
        for f in files:
            print("   %s" % os.path.relpath(f, src))

    # ── agresif mod: bizim cihaz dışındakileri kapat ──────────────────────
    if a.aggressive:
        keep = os.path.normpath(os.path.join(src, a.keep))
        n = 0
        for f in files:
            if os.path.normpath(f).startswith(keep):
                print("· korundu: %s" % os.path.relpath(f, src))
                continue
            rel = os.path.relpath(f, src)
            if a.dry_run:
                print("✗ (dry-run) kapatılacak: %s" % rel); continue
            os.rename(f, f + ".disabled-a15")
            print("✓ kapatıldı: %s.disabled-a15" % rel)
            n += 1
        if not a.dry_run:
            dropped, kept = prune_module_list(src)
            if dropped:
                print("· out/.module_paths/AndroidProducts.mk.list: %d eski yol çıkarıldı (%d kaldı)"
                      % (dropped, kept))
        print("\n%d dosya kapatıldı (geri: --restore)" % n if not a.dry_run else "\n(dry-run)")
        return 0

    # 1) tanımsız ürün içerenler
    broken = {}
    for f in files:
        missing, products = analyse(f)
        if products and missing:
            broken[f] = "tanımsız ürün: " + " ".join(missing[:6]) + (" ..." if len(missing) > 6 else "")

    # 2) include zinciri: kırık/eksik dosyayı include edenleri de ekle (10 tura kadar)
    for _ in range(10):
        changed = False
        for f in files:
            if f in broken:
                continue
            for inc in includes_of(f):
                inc_abs = inc if os.path.isabs(inc) else os.path.join(src, inc)
                inc_abs = os.path.normpath(inc_abs)
                if (inc_abs in broken) or (not os.path.exists(inc_abs)):
                    broken[f] = "include edilen dosya yok/kaçak: %s" % inc
                    changed = True
                    break
        if not changed:
            break

    if not broken:
        print("✓ tüm AndroidProducts.mk tutarlı (%d dosya)" % len(files))
        dropped, kept = prune_module_list(src)
        if dropped:
            print("· out/.module_paths/AndroidProducts.mk.list: %d eski yol çıkarıldı (%d kaldı)"
                  % (dropped, kept))
        return 0

    for f, why in sorted(broken.items()):
        rel = os.path.relpath(f, src)
        print("✗ %s" % rel)
        print("    %s" % why)
        if a.dry_run:
            print("    (dry-run: taşınmadı)")
            continue
        os.rename(f, f + ".disabled-a15")
        print("    ✓ %s.disabled-a15 (geri: --restore)" % rel)

    if not a.dry_run:
        print("\n%d kırık dosya devre dışı bırakıldı" % len(broken))
        dropped, kept = prune_module_list(src)
        if dropped:
            print("· out/.module_paths/AndroidProducts.mk.list: %d eski yol çıkarıldı (%d kaldı)"
                  % (dropped, kept))
    return 0


if __name__ == "__main__":
    sys.exit(main())
