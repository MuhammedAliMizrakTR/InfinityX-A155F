#!/usr/bin/env python3
"""27-drop-target.py — kati çakışmasını ("overriding commands for target") çözer.

Belirti:
  build/make/core/Makefile:139: error: overriding commands for target
  `out/target/product/a15/system/etc/audio_effects.xml', previously defined at
  out/soong/installs-infinity_a15.mk:...

Sebep: aynı çıktı dosyasını hem bir soong modülü hem bir PRODUCT_COPY_FILES
satırı üretiyor. Soong tarafı (installs-*.mk) dokunulmaz; bizim taraftaki
copy satırı kaldırılır.

Bu araç: hedef yolun sonekini (system/etc/audio_effects.xml) alır, device/ ve
vendor/ altındaki .mk dosyalarında o sonekle biten kopyalama satırlarını
yorumlar (`.bak-drop` yedeğiyle) ve ne yaptığını tek satırda söyler.

Kullanım:
  27-drop-target.py --src ~/infinity-x --target out/target/product/a15/system/etc/audio_effects.xml
  27-drop-target.py --src ~/infinity-x --target system/etc/audio_effects.xml --dry-run
"""
import argparse
import os
import re
import sys

ROOTS = ("device", "vendor")
SKIP_DIRS = {"out", ".repo", ".git", "obj", "intermediates"}
MARK = "# [a15-drop] "


def suffix_of(target: str, product: str):
    t = target.strip().strip("`'\"")
    m = re.search(r"out/target/product/([^/]+)/(.+)$", t)
    if m:
        return m.group(1), m.group(2)
    if "/" in t:
        return product, t.lstrip("/")
    return product, None


def mk_files(src, product):
    for root in ROOTS:
        base = os.path.join(src, root)
        if not os.path.isdir(base):
            continue
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
            for fn in filenames:
                if fn.endswith((".mk", ".mk.disabled-a15")):
                    yield os.path.join(dirpath, fn)


def dest_of(line: str):
    """bir kopyalama satırının hedefi (yoksa None)"""
    s = line.split("#", 1)[0].rstrip().rstrip("\\").strip()
    if not s or s.count(":") != 1:
        return None
    src_, dst = s.split(":", 1)
    dst = dst.strip()
    if not dst or " " in dst:
        return None
    return dst


def norm(dst: str, product: str, suffix: str):
    variants = {dst.lstrip("/")}
    tokens = {
        "$(TARGET_COPY_OUT_SYSTEM)": "system",
        "${TARGET_COPY_OUT_SYSTEM}": "system",
        "$(TARGET_OUT)": "system",
        "${TARGET_OUT}": "system",
        "$(TARGET_OUT_ETC)": "system/etc",
        "$(TARGET_COPY_OUT_PRODUCT)": "product",
        "$(TARGET_COPY_OUT_SYSTEM_EXT)": "system_ext",
        "$(TARGET_COPY_OUT_VENDOR)": "vendor",
        "$(TARGET_COPY_OUT_ODM)": "odm",
        "$(PRODUCT_OUT)": "",
    }
    for tok, rep in tokens.items():
        if tok in variants.copy() or any(tok in v for v in variants):
            variants |= {v.replace(tok, rep).lstrip("/") for v in variants}
    variants = {re.sub(r"/{2,}", "/", v) for v in variants}
    want = suffix.lstrip("/")
    return any(v == want or v.endswith("/" + want) for v in variants)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=os.environ.get("ANDROID_BUILD_TOP", os.getcwd()))
    ap.add_argument("--target", required=True, help="çakışan çıktı hedefi")
    ap.add_argument("--product", default=os.environ.get("TARGET_PRODUCT", "a15"))
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--max", type=int, default=20, help="en fazla kaç satır düşürülsün")
    a = ap.parse_args()

    product, suffix = suffix_of(a.target, a.product)
    if not suffix:
        print(f"✗ hedef ayrıştırılamadı: {a.target}")
        return 2

    hits = []
    for path in mk_files(a.src, product):
        try:
            with open(path, errors="replace") as fh:
                lines = fh.readlines()
        except OSError:
            continue
        for i, line in enumerate(lines, 1):
            if line.lstrip().startswith("#"):
                continue
            dst = dest_of(line)
            if dst and norm(dst, product, suffix):
                hits.append((path, i, line.rstrip()))

    rel = lambda p: os.path.relpath(p, a.src)
    if not hits:
        print(f"  ! kopyalama satırı bulunamadı: {suffix}")
        print(f"    (bu hedefi soong dışında başka bir make kuralı tanımlıyor olabilir)")
        return 1

    print(f"  ▸ hedef: {suffix} · {len(hits)} satır" + (" (dry-run)" if a.dry_run else ""))
    by_file = {}
    for path, i, line in hits[: a.max]:
        print(f"    - {rel(path)}:{i}: {line.strip()[:110]}")
        by_file.setdefault(path, []).append(i)

    if a.dry_run:
        return 0

    for path, idxs in by_file.items():
        bak = path + ".bak-drop"
        if not os.path.exists(bak):
            with open(path) as fh:
                data = fh.read()
            with open(bak, "w") as fh:
                fh.write(data)
        with open(path, errors="replace") as fh:
            lines = fh.readlines()
        for i in idxs:
            if i - 1 < len(lines) and not lines[i - 1].lstrip().startswith("#"):
                # satır sonundaki "\" KALDIRILIR: make'de "# ... \" yorumu bir
                # sonraki satıra taşır ve o kopyalama satırını da yutar.
                body = lines[i - 1].rstrip("\n").rstrip().rstrip("\\").rstrip()
                lines[i - 1] = MARK + body + "\n"
        with open(path, "w") as fh:
            fh.writelines(lines)
    print(f"  ✓ {sum(len(v) for v in by_file.values())} satır yorumlandı "
          f"({len(by_file)} dosya) · geri alma: .bak-drop")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
