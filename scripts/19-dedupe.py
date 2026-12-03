#!/usr/bin/env python3
"""19-dedupe.py — PRODUCT_COPY_FILES ↔ soong install çakışmalarını bul ve temizle.

Kati hatası:
  error: overriding commands for target `out/target/product/a15/system/etc/x.xml',
  previously defined at out/soong/installs-infinity_a15.mk:233601

Sebep: aynı çıktı hedefine hem soong modülü hem bir PRODUCT_COPY_FILES satırı
kuruyor. Kati "overriding commands" ile durur.

Modlar
------
1) Ağaç taraması (varsayılan):
     python3 19-dedupe.py --src ~/infinity-x
   device/ ve vendor/samsung altındaki .mk dosyalarını tarar, soong'un kurduğu
   hedeflerle çakışan satırları siler (.bak-dedupe yedeği).

2) Log tabanlı (kati'nin söylediğini birebir düzeltir):
     python3 19-dedupe.py --src ~/infinity-x --from-log ~/a15-logs/kati-resume.log
   Log'daki "overriding commands for target `X'" satırlarını okur, X'i hangi
   .mk satırının ürettiğini AĞAÇ GENELİNDE bulur ve o satırı siler.

Seçenekler: --dry-run (yazma), --roots device,vendor/samsung, --from-log FILE
"""
import argparse, glob, os, re, shutil, subprocess, sys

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
    # klasik (eski) isimler
    "TARGET_OUT": "system",
    "TARGET_OUT_VENDOR": "vendor",
    "TARGET_OUT_SYSTEM_EXT": "system_ext",
    "TARGET_OUT_PRODUCT": "product",
    "TARGET_OUT_ODM": "odm",
    "TARGET_OUT_DATA": "data",
    "TARGET_OUT_SYSTEM_DLKM": "system_dlkm",
    "TARGET_OUT_VENDOR_DLKM": "vendor_dlkm",
    "TARGET_OUT_ODM_DLKM": "odm_dlkm",
}


# Bazı (eski/özel) ürünlerde TARGET_COPY_OUT_VENDOR = "system/vendor",
# TARGET_COPY_OUT_PRODUCT = "system/product" gibi SYSTEM altına düşer.
# Bu yüzden her token için birden çok olası karşılık üretip HEPSİNİ deneriz.
VENDORISH = {"vendor", "odm", "product", "system_ext", "vendor_dlkm", "odm_dlkm"}


def _clean(d: str) -> str:
    d = d.strip().lstrip("/")
    if d.startswith("./"):
        d = d[2:]
    return re.sub(r"/{2,}", "/", d)


def norm_variants(dest: str):
    """hedef yolun olası tüm normalizasyonları (token → gerçek çıktı yolu)"""
    variants = [dest]
    for token, part in sorted(OUT_TOKENS.items(), key=lambda kv: -len(kv[0])):
        pat_a, pat_b = "$(%s)" % token, "${%s}" % token
        if not any(pat_a in v or pat_b in v for v in variants):
            continue
        reps = [part, "system/" + part] if part in VENDORISH else [part]
        out = []
        for v in variants:
            for rep in reps:
                out.append(v.replace(pat_a, rep).replace(pat_b, rep))
        variants = out
    return {_clean(v) for v in variants}


def suffix_of(path: str, product: str):
    """out/target/product/<dev>/system/etc/x → system/etc/x"""
    m = re.search(r"(?:out/target/product|\$\(PRODUCT_OUT\))/%s/(.+?)$" % re.escape(product), path)
    if m:
        return m.group(1).rstrip(":").strip("`'\"")
    m = re.search(r"\$\(PRODUCT_OUT\)/(.+?)$", path)
    if m:
        return m.group(1).rstrip(":").strip("`'\"")
    return None


def soong_targets(src: str, product: str):
    found = {}
    files = glob.glob(os.path.join(src, "out/soong/**/installs-*.mk"), recursive=True)
    for f in sorted(set(files)):
        try:
            with open(f, errors="replace") as fh:
                for i, line in enumerate(fh, 1):
                    if ":" not in line or line.startswith(("#", " ", "\t")):
                        continue
                    target = line.split(":", 1)[0].strip()
                    if not target or "/" not in target:
                        continue
                    suf = suffix_of(target, product)
                    if suf:
                        found.setdefault(suf, "%s:%d" % (os.path.relpath(f, src), i))
        except OSError:
            pass
    return found


def copy_pairs(line: str):
    """bir .mk satırındaki (kaynak, hedef) çifti — yoksa None"""
    s = line.strip()
    if not s or s.startswith("#") or "PRODUCT_COPY_FILES" in s:
        return None
    s = s.rstrip("\\").strip()
    if s.count(":") != 1:
        return None
    src_, dst = s.split(":", 1)
    dst = dst.strip()
    if not dst:
        return None
    # hedef bir yol mu? ($(TARGET_...) veya letters/ ile başlıyorsa)
    if not (dst.startswith("$(") or re.match(r"^[a-z_][\w.-]*/", dst)):
        return None
    return src_.strip(), dst


SKIP_SRC_PREFIX = ("$(", "out/", "/")   # üretilen/yönlendirilmiş kaynaklar


def src_missing(src_root: str, srcp: str) -> bool:
    """kopyalanacak kaynak dosya ağaçta yok mu? (yalnız literal yollar)"""
    if srcp.startswith(SKIP_SRC_PREFIX) or "$(" in srcp:
        return False
    return not os.path.exists(os.path.join(src_root, srcp))


def scan_file(path, targets, dry, rel, src_root=None, prune=False):
    with open(path, errors="replace") as fh:
        lines = fh.readlines()
    keep, hits = [], []
    for i, line in enumerate(lines, 1):
        pr = copy_pairs(line)
        if pr and prune and src_root and src_missing(src_root, pr[0]):
            hits.append((rel, i, pr[0], "(kaynak yok)", "silindi"))
            continue
        if pr:
            for dst in norm_variants(pr[1]):
                if dst in targets:
                    hits.append((rel, i, pr[0], dst, targets[dst]))
                    break
            else:
                keep.append(line)
            continue
        keep.append(line)
    if not hits:
        return 0
    for rel_, ln, srcf, dst, where in hits:
        print("   - %s:%d  %s → %s   (soong: %s)" % (rel_, ln, srcf, dst, where))
    if dry:
        print("   (dry-run)")
        return 0
    shutil.copy2(path, path + ".bak-dedupe")
    with open(path, "w") as fh:
        fh.writelines(keep)
    print("   ✓ %s: %d satır silindi (yedek: .bak-dedupe)" % (rel, len(hits)))
    return len(hits)


def find_defining_files(src, roots, needle):
    """needle geçen .mk dosyalarını grep ile kısa listele"""
    try:
        out = subprocess.run(["grep", "-rl", "--include=*.mk", "-F", needle,
                              *[os.path.join(src, r) for r in roots]],
                             capture_output=True, text=True, timeout=120)
        return [l for l in out.stdout.splitlines() if l.strip()]
    except Exception:
        return []


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=os.path.expanduser("~/infinity-x"))
    ap.add_argument("--product", default="a15")
    ap.add_argument("--roots", default="device,vendor/samsung")
    ap.add_argument("--from-log", dest="from_log", default=None)
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--prune-missing", action="store_true",
                    help="kaynak dosyası ağaçta olmayan PRODUCT_COPY_FILES satırlarını sil")
    a = ap.parse_args()

    src = os.path.abspath(os.path.expanduser(a.src))
    roots = [r for r in a.roots.split(",") if r]
    if not os.path.isdir(os.path.join(src, "out")):
        sys.exit("✗ %s/out yok — kaynak ağacı yanlış mı?" % src)

    mk_files = glob.glob(os.path.join(src, "out/soong/**/installs-*.mk"), recursive=True)
    if not mk_files:
        sys.exit("✗ installs-*.mk yok — soong hiç çalışmamış olabilir")
    targets = soong_targets(src, a.product)
    if not targets:
        sys.exit("✗ installs-*.mk var (%d) ama --product '%s' ile hedef çıkmadı.\n"
                 "  --product CIHAZ adı olmalı (ör. a15), ürün adı değil (infinity_a15)."
                 % (len(mk_files), a.product))
    print("· soong hedefi: %d yolu (installs-*.mk)" % len(targets))

    # ── mod 2: log'dan hedefler ──
    if a.from_log:
        logp = os.path.expanduser(a.from_log)
        if not os.path.exists(logp):
            sys.exit("✗ log yok: %s" % logp)
        with open(logp, errors="replace") as fh:
            log = fh.read()
        tgts = re.findall(r"overriding commands for target [`'\"]([^`'\"]+)[`'\"]", log)
        suf = [s for s in (suffix_of(t, a.product) for t in tgts) if s]
        suf = list(dict.fromkeys(suf))
        if not suf:
            sys.exit("✓ log'da çakışma yok (overriding commands bulunamadı)")
        print("· log'daki çakışan hedef: %d" % len(suf))
        removed = 0
        for s in suf:
            print("\n▸ %s" % s)
            base = os.path.basename(s)
            cand_files = find_defining_files(src, roots, base)
            hit = False
            for f in cand_files:
                scoped = {s: targets.get(s, "log")}
                removed += scan_file(f, scoped, a.dry_run, os.path.relpath(f, src))
                hit = True
            if not hit:
                print("   ! %s geçen .mk bulunamadı (kökler: %s) — --roots ile genişlet"
                      % (base, ",".join(roots)))
        print("\n✓ toplam %d satır silindi" % removed if removed else "\n(dry-run) yazılmadı")
        return 0

    # ── mod 1: ağaç taraması ──
    files = []
    for r in roots:
        files += glob.glob(os.path.join(src, r, "**", "*.mk"), recursive=True)
    files = sorted(set(f for f in files if "/out/" not in f))
    print("· taranan .mk: %d (kökler: %s)" % (len(files), ",".join(roots)))
    total = 0
    for f in files:
        total += scan_file(f, targets, a.dry_run, os.path.relpath(f, src),
                           src_root=src, prune=a.prune_missing)
    if total:
        print("\n✓ toplam %d çakışan satır silindi" % total)
        print("  geri almak için: mv <dosya>.bak-dedupe <dosya>")
    else:
        print("✓ çakışma yok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
