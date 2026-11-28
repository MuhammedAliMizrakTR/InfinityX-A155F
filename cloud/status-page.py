#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""
Sunucuda canlı durum sayfası (tarayıcıdan izleme, SSH gerekmez).

  http://<sunucu-ip>:8080/        → /root/STATUS + build.log kuyruğu + out/ listesi
  http://<sunucu-ip>:8080/log     → build.log'un tamamı (düz metin)
  http://<sunucu-ip>:8080/status  → yalnızca STATUS

Panelde 5 saniyede bir otomatik yenilenir.
"""
from __future__ import annotations

import http.server
import os
import socketserver

STATUS = "/root/STATUS"
LOG = "/root/build.log"
OUT = "/root/out"

PAGE = """<!doctype html><meta charset="utf-8">
<meta http-equiv="refresh" content="10">
<title>A155F derleme</title>
<style>
 body{{background:#111;color:#ddd;font:14px/1.5 ui-monospace,monospace;margin:0;padding:20px}}
 h1{{font-size:16px;color:#7cf;margin:0 0 12px}}
 .st{{background:#1b2b1b;border-left:4px solid #4c4;padding:10px 14px;white-space:pre-wrap;margin-bottom:16px}}
 .st.fail{{background:#2b1b1b;border-color:#c44}}
 pre{{background:#181818;padding:14px;overflow-x:auto;white-space:pre-wrap;margin:0}}
 .muted{{color:#777;font-size:12px}}
</style>
<h1>A155F — Infinity-X 17 kaynak derlemesi</h1>
<div class="st{cls}">{status}</div>
<div class="muted">son güncelleme: {mtime} &middot; <a href="/log" style="color:#7cf">tam log</a></div>
<pre>{log}</pre>
<pre>{out}</pre>
"""


def read(path: str, limit: int | None = None) -> str:
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            data = fh.read()
    except OSError as exc:
        return f"(okunamadı: {exc})"
    if limit:
        return data[-limit:]
    return data


def tail(path: str, lines: int = 60) -> str:
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            return "".join(fh.readlines()[-lines:])
    except OSError as exc:
        return f"(okunamadı: {exc})"


def listing() -> str:
    if not os.path.isdir(OUT):
        return ""
    rows = ["\n--- /root/out ---"]
    for root, _dirs, files in os.walk(OUT):
        for name in sorted(files):
            full = os.path.join(root, name)
            try:
                size = os.path.getsize(full)
            except OSError:
                continue
            rows.append(f"{size / 1e9:9.2f} GB  {full}")
    return "\n".join(rows)


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _send(self, code: int, body: str, ctype: str = "text/html; charset=utf-8") -> None:
        raw = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(raw)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self) -> None:                       # noqa: N802
        path = self.path.split("?")[0]
        if path == "/status":
            self._send(200, read(STATUS) or "(henüz yok)", "text/plain; charset=utf-8")
            return
        if path == "/log":
            self._send(200, read(LOG) or "(henüz yok)", "text/plain; charset=utf-8")
            return
        status = read(STATUS) or "(henüz yok)"
        cls = " fail" if status.startswith("FAIL") else ""
        try:
            mtime = __import__("time").strftime("%H:%M:%S", __import__("time").localtime(os.path.getmtime(LOG)))
        except OSError:
            mtime = "-"
        self._send(200, PAGE.format(cls=cls, status=status, mtime=mtime,
                                    log=tail(LOG), out=listing()))

    def log_message(self, *args) -> None:           # sessiz
        pass


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    with Server(("0.0.0.0", 8080), Handler) as httpd:
        print("durum sayfası: http://0.0.0.0:8080", flush=True)
        httpd.serve_forever()
