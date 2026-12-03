#!/usr/bin/env python3
"""a15_manifest_fallback.py — `repo manifest` çöktüğünde yedek manifest üretir.

Gerçek repo, manifestte tanımlı bir projenin dizini diskte yoksa Python
istisnası atıp manifest yazamaz (bkz. 24-repo-fix.sh). Bu araç, derlemenin
ihtiyaç duyduğu manifest dosyasını **eksik projeleri atlayarak** üretir;
böylece manifest üretim adımı derlemeyi düşürmez.

Okuduğu kaynaklar: .repo/manifest.xml (+ include zinciri) ve
.repo/local_manifests/*.xml. Her proje için diskte git varsa HEAD sha'sı,
yoksa bildirilen revizyon yazılır; dizin hiç yoksa proje atlanır.

Kullanım: a15_manifest_fallback.py --src <ağaç> [--out DOSYA]
"""
import argparse
import glob
import os
import subprocess
import sys
import xml.etree.ElementTree as ET


def parse(path, base, depth=0, seen=None, acc=None):
    if seen is None:
        seen, acc = set(), {"remotes": {}, "default": {}, "projects": {}}
    if depth > 12:
        return acc
    real = os.path.realpath(path)
    if real in seen or not os.path.exists(real):
        return acc
    seen.add(real)
    try:
        root = ET.parse(real).getroot()
    except Exception:
        return acc
    for ch in root:
        if ch.tag == "include":
            name = ch.get("name")
            if name:
                parse(os.path.join(base, name), base, depth + 1, seen, acc)
        elif ch.tag == "remote":
            acc["remotes"][ch.get("name")] = ch.attrib
        elif ch.tag == "default":
            acc["default"] = ch.attrib
        elif ch.tag == "project":
            pkey = (ch.get("path") or ch.get("name") or "").strip()
            if pkey:
                acc["projects"][pkey] = ch.attrib
    return acc


def head_sha(path):
    try:
        r = subprocess.run(
            ["git", "-C", path, "rev-parse", "HEAD"],
            capture_output=True, text=True, timeout=20,
        )
        if r.returncode == 0:
            return r.stdout.strip()
    except Exception:
        pass
    return None


def build(src):
    base = os.path.join(src, ".repo")
    entry = os.path.join(base, "manifest.xml")
    acc = parse(entry, os.path.dirname(os.path.realpath(entry)))
    for lm in sorted(glob.glob(os.path.join(base, "local_manifests", "*.xml"))):
        acc = parse(lm, base, 0, set(), acc)

    out = ET.Element("manifest")
    for name, attrs in acc["remotes"].items():
        ET.SubElement(out, "remote", dict(attrs))
    d = dict(acc["default"])
    d.setdefault("remote", next(iter(acc["remotes"]), "origin"))
    d.setdefault("revision", "refs/heads/main")
    ET.SubElement(out, "default", d)

    skipped, kept = [], 0
    for path, attrs in sorted(acc["projects"].items()):
        full = os.path.join(src, path)
        exists = os.path.isdir(os.path.join(full, ".git")) or os.path.isfile(os.path.join(full, ".git"))
        if not exists:
            skipped.append(path)
            continue
        a = dict(attrs)
        a.setdefault("path", path)
        a.setdefault("name", a.get("path"))
        sha = head_sha(full)
        a["revision"] = sha or a.get("revision") or "refs/heads/main"
        a.pop("upstream", None)       # repo'nun peg-rev alanları gereksiz
        ET.SubElement(out, "project", a)
        kept += 1

    try:
        ET.indent(out, space="  ")
    except Exception:
        pass
    body = ET.tostring(out, encoding="utf-8").decode()
    head = ("<!-- ÜRETİLMİŞ manifest (a15-repo-shim): gerçek `repo manifest` "
            "başarısız olduğu için eksik projeler atlandı.\n"
            f"     proje: {kept} · atlanan: {len(skipped)}"
            + (": " + ", ".join(skipped[:8]) + (" ..." if len(skipped) > 8 else "") if skipped else "")
            + " -->\n")
    return head + body + "\n", kept, skipped


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=os.environ.get("ANDROID_BUILD_TOP", os.getcwd()))
    ap.add_argument("--out", default="-")
    ap.add_argument("--quiet", action="store_true")
    a = ap.parse_args()

    text, kept, skipped = build(a.src)
    if a.out in ("-", ""):
        sys.stdout.write(text)
    else:
        tmp = a.out + ".tmp"
        with open(tmp, "w") as f:
            f.write(text)
        os.replace(tmp, a.out)
    if not a.quiet:
        sys.stderr.write(
            f"a15_manifest_fallback: {kept} proje yazıldı"
            + (f", {len(skipped)} atlandı" if skipped else "")
            + f" → {a.out}\n"
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
