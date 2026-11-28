#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""
Google Drive'a ön-yetkilendirilmiş (resumable) oturumla dosya yükler.

Neden bu yol?
  * Service account'ların Drive kotası 0 → SA ile My Drive'a yazılamaz.
  * Sunucuda OAuth akışı tarayıcı ister → PC'siz senaryoda çalışmaz.
  * Çözüm: oturum URI'si Arena tarafında (kullanıcının hesabıyla) açılır,
    sunucu yalnızca HTTP PUT ile parça gönderir. Sır paylaşımı gerekmez;
    URI tahmin edilemez ve 7 gün sonra ölür.

Kullanım:
  python3 cloud/drive-upload.py --uri-file /root/upload-ap.uri \\
      --file /root/out/AP_....tar [--chunk-mib 32] [--retries 5]

  URI şu biçimde olmalı: https://www.googleapis.com/upload/...
"""
from __future__ import annotations

import argparse
import hashlib
import http.client
import json
import os
import ssl
import sys
import time
import urllib.parse

CHUNK_ALIGN = 256 * 1024          # Google kuralı: 256 KiB'ın katı


def log(msg: str) -> None:
    print(msg, flush=True)


def put_chunk(uri: str, data: bytes, offset: int, total: int,
              final: bool, timeout: int = 600) -> tuple[str, str, int]:
    """Tek parça gönderir. Döner: (status: active|final|error, body, alınan_bayt)"""
    u = urllib.parse.urlsplit(uri)
    conn_cls = http.client.HTTPSConnection if u.scheme == "https" else http.client.HTTPConnection
    conn = conn_cls(u.netloc, timeout=timeout,
                    context=ssl.create_default_context()) if u.scheme == "https" else conn_cls(u.netloc, timeout=timeout)
    path = u.path + (("?" + u.query) if u.query else "")
    headers = {
        "Content-Length": str(len(data)),
        "X-Goog-Upload-Offset": str(offset),
        "X-Goog-Upload-Command": "upload, finalize" if final else "upload",
        "X-Goog-Upload-Total-Size": str(total),
        "Content-Type": "application/octet-stream",
    }
    conn.putrequest("PUT", path, skip_accept_encoding=True)
    for k, v in headers.items():
        conn.putheader(k, v)
    conn.endheaders()
    conn.send(data)
    resp = conn.getresponse()
    body = resp.read().decode("utf-8", "replace")
    status = resp.getheader("X-Goog-Upload-Status", "")
    received = resp.getheader("X-Goog-Upload-Size-Received", "")
    conn.close()
    if resp.status >= 400:
        return "error", f"HTTP {resp.status}: {body[:400]}", -1
    if status not in ("active", "final"):
        # bazı yanıtlarda başlık yoksa HTTP kodu ile karar ver
        status = "final" if resp.status in (200, 201) else "active"
    return status, body, int(received) if received.isdigit() and received else offset + len(data)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--uri", help="oturum URI'si")
    ap.add_argument("--uri-file", help="URI'yi içeren dosya")
    ap.add_argument("--file", required=True)
    ap.add_argument("--chunk-mib", type=int, default=32)
    ap.add_argument("--retries", type=int, default=5)
    ap.add_argument("--state", help="kaldığı yerden devam için durum dosyası")
    args = ap.parse_args()

    uri = args.uri or ""
    if args.uri_file:
        with open(args.uri_file, encoding="utf-8") as fh:
            uri = fh.read().strip()
    if not uri.startswith("http"):
        log(f"[!] oturum URI'si yok ({args.uri_file or '--uri'}): yükleme atlandı")
        return 3

    path = args.file
    total = os.path.getsize(path)
    chunk = max(CHUNK_ALIGN, args.chunk_mib * 1024 * 1024)
    chunk -= chunk % CHUNK_ALIGN
    log(f"yükleniyor: {path}  ({total:,} B)  parça={chunk // 1024 // 1024} MiB")

    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for block in iter(lambda: fh.read(8 << 20), b""):
            h.update(block)
    log(f"sha256 (yerel): {h.hexdigest()}")

    offset = 0
    if args.state and os.path.exists(args.state):
        try:
            with open(args.state, encoding="utf-8") as fh:
                offset = int(fh.read().strip() or 0)
            log(f"devam ediliyor: offset={offset:,}")
        except ValueError:
            offset = 0

    t0 = time.time()
    with open(path, "rb") as fh:
        if offset:
            fh.seek(offset)
        while offset < total:
            data = fh.read(min(chunk, total - offset))
            if not data:
                break
            final = offset + len(data) >= total
            for attempt in range(1, args.retries + 1):
                try:
                    status, body, received = put_chunk(uri, data, offset, total, final)
                except Exception as exc:                      # noqa: BLE001
                    log(f"  [{attempt}/{args.retries}] ağ hatası: {exc}")
                    time.sleep(min(60, 5 * attempt))
                    continue
                if status == "error":
                    log(f"  [{attempt}/{args.retries}] sunucu hatası: {body}")
                    if "400" in body or "403" in body:
                        return 2
                    time.sleep(min(60, 5 * attempt))
                    continue
                offset = received if received >= 0 else offset + len(data)
                if args.state:
                    with open(args.state, "w", encoding="utf-8") as sf:
                        sf.write(str(offset))
                if status == "final":
                    elapsed = max(1e-6, time.time() - t0)
                    log(f"TAMAM: {total:,} B, {elapsed / 60:.1f} dk, "
                        f"{total / elapsed / 1e6:.1f} MB/s")
                    if body.strip():
                        try:
                            meta = json.loads(body)
                            log(f"  id={meta.get('id')}  name={meta.get('name')}")
                        except json.JSONDecodeError:
                            pass
                    return 0
                log(f"  ilerleme: {offset / total * 100:5.1f}%  ({offset:,}/{total:,})")
                break
            else:
                log("[!] parça gönderilemedi, pes edildi")
                return 2
    log("[!] akış beklenmedik şekilde bitti")
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
