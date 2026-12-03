#!/usr/bin/env python3
"""28-repo-patch.py — repo aracını KÖKTEN yamar (eksik proje dizini çökmesin).

Belirti (ninja ortasında, her turda):
  .repo/repo/manifest_xml.py", line 713, in output_project
      value = p.work_git.ResolveCommit(git_refs.HEAD)
  git_command.GitPopenCommandError: rev-parse: [Errno 2] No such file or
  directory: '.../external/lfi/lfi-bind'

Şim/sarmalayıcı yaklaşımları çağrının nasıl yapıldığına bağlı; bu yama ise
repo'nun KENDİ kaynağını düzeltir, dolayısıyla çağrı hangi yoldan gelirse
gelsin (PATH, mutlak yol, `python3 .repo/repo/main.py`) etkilidir:

  değer çözülemezse (proje dizini yok) istisna atmak yerine projenin bildirilen
  revizyonu yazılır. Manifest yine üretilir, adım düşmez.

Kullanım:
  python3 scripts/28-repo-patch.py --src ~/infinity-x [--dry-run|--undo|--check]
"""
import argparse
import os
import shutil
import sys

MARK = "# a15-repo-patch"
TARGET_LINE = "ResolveCommit(git_refs.HEAD)"


def patch_file(path, dry):
    try:
        with open(path, errors="replace") as fh:
            lines = fh.readlines()
    except OSError as e:
        return ("err", f"{path}: {e}")

    if any(MARK in l for l in lines):
        return ("done", "zaten yamalı")

    out, hits = [], 0
    for line in lines:
        stripped = line.strip()
        if TARGET_LINE in stripped and stripped.startswith("value") and "=" in stripped:
            ind = len(line) - len(line.lstrip())
            pad = " " * ind
            body = stripped
            out.append(f"{pad}try:  {MARK}\n")
            out.append(f"{pad}    {body}\n")
            out.append(f"{pad}except Exception:\n")
            out.append(f"{pad}    value = project.revision or ''  {MARK}\n")
            hits += 1
        else:
            out.append(line)

    if hits == 0:
        return ("miss", "hedef satır bulunamadı (repo sürümü farklı olabilir)")

    rel = os.path.basename(path)
    if dry:
        return ("dry", f"{rel}: {hits} satır yamalanacak")

    bak = path + ".bak-a15"
    if not os.path.exists(bak):
        shutil.copy2(path, bak)
    tmp = path + ".tmp"
    with open(tmp, "w") as fh:
        fh.writelines(out)
    os.replace(tmp, path)
    return ("ok", f"{rel}: {hits} nokta yamalandı (yedek: {os.path.basename(bak)})")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", default=os.environ.get("ANDROID_BUILD_TOP", os.path.expanduser("~/infinity-x")))
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--undo", action="store_true")
    ap.add_argument("--check", action="store_true", help="yalnız durum")
    a = ap.parse_args()

    base = os.path.join(a.src, ".repo", "repo")
    if not os.path.isdir(base):
        print(f"✗ repo kaynağı yok: {base}")
        return 2

    files = [os.path.join(base, "manifest_xml.py")]
    files += sorted(
        os.path.join(base, f) for f in os.listdir(base)
        if f.endswith(".py") and f != "manifest_xml.py"
    )

    if a.undo:
        n = 0
        for f in files:
            bak = f + ".bak-a15"
            if os.path.exists(bak):
                shutil.copy2(bak, f)
                os.remove(bak)
                print(f"  ✓ geri alındı: {os.path.basename(f)}")
                n += 1
        print("  ! yedek yok" if n == 0 else f"  ✓ {n} dosya geri alındı")
        return 0

    if a.check:
        patched = [os.path.basename(f) for f in files
                   if os.path.exists(f) and MARK in open(f, errors="replace").read()]
        print("  ✓ yamalı: " + ", ".join(patched) if patched else "  ! yama yok")
        return 0

    print(f"▸ repo kaynağı: {base} ({len(files)} .py)")
    changed = 0
    for f in files:
        if not os.path.exists(f):
            continue
        state, msg = patch_file(f, a.dry_run)
        if state in ("ok", "dry", "miss"):
            icon = {"ok": "✓", "dry": "▸", "miss": "!"}[state]
            print(f"  {icon} {msg}")
        if state == "ok":
            changed += 1

    if changed and not a.dry_run:
        # sözdizimi doğrulaması (bozuk yama repo'yu tamamen kırar)
        import py_compile, tempfile
        for f in files:
            if MARK in open(f, errors="replace").read() if os.path.exists(f) else False:
                try:
                    with tempfile.NamedTemporaryFile(suffix=".pyc", delete=True) as tf:
                        py_compile.compile(f, doraise=True, cfile=tf.name)
                except Exception as e:
                    print(f"  ✗ DERLEME HATASI {os.path.basename(f)}: {e}")
                    shutil.copy2(f + ".bak-a15", f)
                    print("  ! dosya yedekten geri alındı")
                    return 1
        print("  ✓ python sözdizimi doğrulandı")
    elif not changed and not a.dry_run:
        print("  ! hiçbir dosya değişmedi")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
