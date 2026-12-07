#!/usr/bin/env python3
"""33-triage.py — ninja hatalarını sınıflandırır ve uygulanabilir onarım önerir.

20-resume her turda ninja çıktısını bu araçla analiz eder:
  - bilinen hata sınıfı → onarım komutu (FIX satırı) uygulanır, derleme sürer
  - bilinmeyen hata      → "ATLANDI" olarak işaretlenir, derleme DURMAZ
    (ninja -k 0 zaten bağımsız hedeflere devam eder)

Çıktı biçimi (sekmeyle ayrılmış, bash'in okuması için):
  FIX<TAB>avb-off<TAB><örnek kenar>
  FIX<TAB>partsize<TAB>285040<TAB>4096<TAB><kenar>
  FIX<TAB>hosttool<TAB>lfi-bind<TAB><kenar>
  FIX<TAB>phony<TAB>hostTool-x-deps<TAB><kenar>
  FIX<TAB>repo-patch<TAB><kenar>
  SKIP<TAB><sınıf><TAB><kenar>

Kullanım:
  33-triage.py --log build.log [--summary] [--max 40]
"""
import argparse
import re
import sys

FAILED_RE = re.compile(r"^FAILED:\s*(.+?)\s*$")
ERROR_RE = re.compile(r"^ninja: error:\s*(.+?)\s*$")

CLASSES = [
    # (ad, regex, açıklama)
    ("simguard", re.compile(r"apps/SimGuard/.*?error:|simguard/.*?\.java:\d+: error:")),
    ("mkdir-dest", re.compile(r"cannot create (?:regular )?file '([^']+)': No such file or directory")),
    ("dexpreopt", re.compile(r"Dex2oat failed to compile a boot image|Failed to write ELF file|dex2oat\.cc:\d+:")),
    ("phony", re.compile(r"ninja: error: '(hostTool-[^']*-deps)', needed by")),
    ("avb-footer", re.compile(r"Adding hash_footer failed|exceeds maximum image size")),
    ("partsize", re.compile(r"Partition size of (\d+) is not a multiple of the image block size (\d+)")),
    ("hosttool", re.compile(r"out/host/linux-x86/bin/([A-Za-z0-9._+-]+): not found")),
    ("repo", re.compile(r"GitPopenCommandError|AttributeError: 'Project'|manifest_xml\.py")),
    ("missing-dir", re.compile(r"No such file or directory")),
    ("java", re.compile(r"error: cannot find symbol|javac|Kotlin|kotlinc")),
    ("python", re.compile(r"Traceback \(most recent call last\)")),
    ("sepolicy", re.compile(r"sepolicy|neverallow")),
    ("linker", re.compile(r"undefined reference|ld\.lld: error|ld: error")),
    ("compile", re.compile(r"error: |FAILED:.*clang\+\+|fatal error:")),
]


def parse_blocks(lines):
    """FAILED: kenarlarını ve altındaki mesaj bloğunu toplar."""
    blocks = []
    cur = None
    for raw in lines:
        line = raw.rstrip("\n")
        m = FAILED_RE.match(line)
        if m:
            if cur:
                blocks.append(cur)
            cur = {"edge": m.group(1), "text": []}
            continue
        m = ERROR_RE.match(line)
        if m:
            if cur:
                blocks.append(cur)
                cur = None
            blocks.append({"edge": "(ninja error)", "text": [m.group(1)]})
            continue
        if cur is not None:
            # yeni bir ilerleme satırı bloğu bitirir
            if re.match(r"^\[\d+/\d+\]", line):
                blocks.append(cur)
                cur = None
                continue
            if len(cur["text"]) < 40:
                cur["text"].append(line)
    if cur:
        blocks.append(cur)
    return blocks


def classify(block):
    text = "\n".join(block["text"])
    edge = block["edge"]
    for name, rx in CLASSES:
        m = rx.search(text)
        if not m:
            continue
        if name == "simguard":
            return ("FIX", "simguard", "", "", edge, name)
        if name == "mkdir-dest":
            return ("FIX", "mkdir-dest", m.group(1), "", edge, name)
        if name == "dexpreopt":
            return ("FIX", "dexpreopt", "", "", edge, name)
        if name == "phony":
            return ("FIX", "phony", m.group(1), "", edge, name)
        if name == "avb-footer":
            return ("FIX", "avb-off", "", "", edge, name)
        if name == "partsize":
            return ("FIX", "partsize", m.group(1), m.group(2), edge, name)
        if name == "hosttool":
            return ("FIX", "hosttool", m.group(1), "", edge, name)
        if name == "missing-dir":
            return ("SKIP", name, "", "", edge, name)
        if name == "repo":
            return ("FIX", "repo-patch", "", "", edge, name)
        return ("SKIP", name, "", "", edge, name)
    # sınıflandırılamadı
    head = next((t for t in block["text"] if t.strip()), "")
    return ("SKIP", "unknown", head[:100], "", edge, "unknown")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--log", required=True)
    ap.add_argument("--max", type=int, default=60)
    ap.add_argument("--summary", action="store_true", help="insan okur özet")
    ap.add_argument("--detail", action="store_true", help="her kenar için hata metni")
    a = ap.parse_args()

    try:
        with open(a.log, errors="replace") as fh:
            lines = fh.readlines()
    except OSError as e:
        print(f"log okunamadı: {e}", file=sys.stderr)
        return 2

    blocks = parse_blocks(lines)[: a.max]
    if not blocks:
        return 1  # hata bloğu yok

    rows = [classify(b) for b in blocks]

    if a.detail:
        for b, r in zip(blocks, rows):
            kind, name, k1, k2, edge, cls = r
            print(f"### {edge}")
            print(f"    sınıf: {cls}  ({kind})")
            shown = 0
            for ln in b["text"]:
                t = ln.strip()
                if not t or "ninja: Entering" in t or t.startswith("["):
                    continue
                print(f"    {t[:200]}")
                shown += 1
                if shown >= 8:
                    break
            if shown == 0:
                print("    (hata metni log'da yok — komutun kendi çıktısına bak)")
            print()
        return 0

    if a.summary:
        from collections import Counter
        c = Counter((r[0], r[1]) for r in rows)
        print(f"  {len(rows)} hata bloğu · {len(c)} sınıf")
        for (kind, name), n in c.most_common():
            icon = "✓" if kind == "FIX" else "·"
            print(f"   {icon} {name:14s} ×{n}")
        # atlananların ilk birkaç örneği
        skips = [r for r in rows if r[0] == "SKIP"]
        if skips:
            print("  atlananlar (ilk 5):")
            for r in skips[:5]:
                print(f"   - {r[4][:90]}")
        return 0

    seen = set()
    for kind, name, k1, k2, edge, cls in rows:
        key = (kind, name, k1, k2)
        if key in seen:
            continue
        seen.add(key)
        print("\t".join([kind, name, k1, k2, edge[:120]]))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
