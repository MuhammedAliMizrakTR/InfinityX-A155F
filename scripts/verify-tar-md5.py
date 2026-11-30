#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Samsung .tar.md5 doğrulayıcı — kuyruk biçimini otomatik tanır.

Samsung/Odin paketlerinde MD5 her zaman aynı yerde değildir:

  a) dosyanın son 16 baytı ikili MD5               (klasik Odin biçimi)
  b) son 32 bayt ASCII hex                          (bazı araçlar)
  c) "<hex>  dosya_adi" (md5sum çıktısı)            (araya yapıştırılmış)
  d) ikili MD5 + ardından dosya adı satırı          (AP_..._meta_OS15.tar)
  e) hiç hash yok                                   (düz tar / yalnız ad)

`md5sum -c` bu dosyalarda ÇALIŞMAZ ("no properly formatted checksum lines
found") — dosyada checksum listesi yoktur, hash ikili gömülüdür.

Tek geçişte okur: adaylar için md5 nesnesi .copy() ile saklanır, 8 GB dosya
bir kez taranır (~30-90 sn).

Çıkış kodları:
  0  hash bulundu ve EŞLEŞTİ
  1  güçlü bir hash adayı var ama EŞLEŞMEDİ (indirme bozuk olabilir)
  2  hash yok / biçim tanınmadı (doğrulama anlamsız — hata DEĞİL)
"""
from __future__ import annotations

import hashlib
import os
import re
import sys

CHUNK = 1 << 22  # 4 MiB
TAIL = 1 << 16   # kuyrukta bakılacak azami bayt

STRONG = {"16B ikili kuyruk", "32B ascii kuyruk", "md5sum satırı"}


def _printable(bs: bytes) -> bool:
    return all(0x20 <= b <= 0x7E or b in (0x09, 0x0A, 0x0D) for b in bs)


def candidates(size: int, tail: bytes) -> list[tuple[str, int, str]]:
    """(etiket, hash'in başladığı ofset, beklenen hex) — ofsete göre tekilleşir."""
    out: list[tuple[str, int, str]] = []
    base = size - len(tail)

    # Sondaki "metin kuyruğu" (dosya adı satırı) — a/(d) ayrımı için önce
    # hesaplanır: 0x00 dolgu + kısa ad → son 16 bayt yarı sıfır yarı metin olur.
    k = len(tail)
    while k > 0 and tail[k - 1] in (0x0A, 0x0D):
        k -= 1
    j = k - 1
    while j >= 0 and 0x20 <= tail[j] <= 0x7E:
        j -= 1
    text = tail[j + 1:k]
    zero_then_text = (4 <= len(text) <= 512 and j + 1 >= 16
                      and set(tail[j - 15:j + 1]) == {0})

    last16 = tail[-16:]
    printable16 = _printable(last16)

    # a) son 16 bayt ikili; yazdırılabilir metin, sıfır dolgusu ya da tek bayt
    #    tekrarı ise hash DEĞİL
    if (size > 16 and not printable16 and not zero_then_text
            and len(set(last16)) > 1):
        out.append(("16B ikili kuyruk", size - 16, last16.hex()))

    # b) son 32 bayt ASCII hex
    m = re.search(rb"([0-9a-fA-F]{32})\s*$", tail)
    if m:
        out.append(("32B ascii kuyruk", base + m.start(1),
                    m.group(1).decode().lower()))

    # c) "<hex>  ad" — md5sum çıktısı, satır başında olmayabilir
    for m in re.finditer(rb"([0-9a-fA-F]{32})[ \t]{1,2}\S", tail):
        out.append(("md5sum satırı", base + m.start(1),
                    m.group(1).decode().lower()))

    # d) ikili MD5 + dosya adı satırı: 16 baytlık hash [j-15, j] aralığında
    if 0 < len(text) <= 512 and j + 1 >= 16:
        cand = tail[j - 15:j + 1]
        if len(set(cand)) > 1:      # sıfır dolgu değilse gerçek aday
            out.append(("ikili hash + ad satırı", base + j - 15, cand.hex()))

    seen, uniq = set(), []
    for c in out:
        if c[1] not in seen:
            seen.add(c[1])
            uniq.append(c)
    return uniq


def hash_at(path: str, cuts: list[int]) -> dict[int, str]:
    """md5(data[:cut]) her kesim noktası için — dosya TEK kez okunur."""
    res: dict[int, str] = {}
    h = hashlib.md5()
    pos = 0
    with open(path, "rb") as fh:
        for cut in sorted(set(cuts)):
            while pos < cut:
                buf = fh.read(min(CHUNK, cut - pos))
                if not buf:
                    break
                h.update(buf)
                pos += len(buf)
            res[cut] = h.copy().hexdigest()
    return res


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print("kullanım: verify-tar-md5.py <dosya.tar.md5>", file=sys.stderr)
        return 2
    path = argv[1]
    try:
        size = os.path.getsize(path)
        with open(path, "rb") as fh:
            fh.seek(max(0, size - TAIL))
            tail = fh.read(TAIL)
    except OSError as e:
        print(f"  okunamadı: {e}", file=sys.stderr)
        return 2

    cands = candidates(size, tail)
    if not cands:
        print("  kuyrukta hash yok — doğrulama atlandı (normal: düz tar ya da"
              " yalnız dosya adı)")
        return 2

    digests = hash_at(path, [c[1] for c in cands])
    hits, misses, weak_only = [], [], True
    for label, off, want in cands:
        got = digests[off]
        (hits if got == want.lower() else misses).append((label, want, got))
        if label in STRONG:
            weak_only = False

    for label, want, got in hits:
        print(f"  {label:22s} beklenen={want}  hesaplanan={got}  ✓")
    if hits:
        print("  ✓ MD5 eşleşti")
        if misses:
            print(f"  ({len(misses)} zayıf aday tutmadı — yok sayıldı)")
        return 0

    for label, want, got in misses:
        print(f"  {label:22s} beklenen={want}  hesaplanan={got}  ✗")
    if weak_only:
        print("  kuyruk biçimi tanınmadı (yalnız zayıf aday) — atlandı")
        return 2
    print("  ✗ MD5 EŞLEŞMEDİ — indirme bozuk olabilir")
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
