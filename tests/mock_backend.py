#!/usr/bin/env python3
"""Test double for the local image backends and a Matrix homeserver (bot-cli tests only).
usage: mock_backend.py PORTFILE LOGFILE PNGFILE   -> serves on 127.0.0.1:<random>, writes the port to PORTFILE"""
import base64, json, sys, threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

portfile, logfile, pngfile = sys.argv[1:4]
PNG = open(pngfile, "rb").read()
done = {}


def log(rec):
    with open(logfile, "a") as f:
        f.write(json.dumps(rec) + "\n")


class H(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def _send(self, code, body, ctype="application/json"):
        if isinstance(body, (dict, list)):
            body = json.dumps(body).encode()
        self.send_response(code); self.send_header("Content-Type", ctype); self.send_header("Content-Length", str(len(body)))
        self.end_headers(); self.wfile.write(body)

    def do_GET(self):
        log({"m": "GET", "p": self.path, "auth": bool(self.headers.get("Authorization"))})
        if self.path.startswith("/history/"):
            pid = self.path.rsplit("/", 1)[1]
            if pid in done:
                return self._send(200, {pid: {"outputs": {"9": {"images": [{"filename": "bot_00001_.png", "subfolder": "", "type": "output"}]}}}})
            done[pid] = 1
            return self._send(200, {})
        if self.path.startswith("/view"):
            return self._send(200, PNG, "image/png")
        return self._send(200, {"ok": True})

    def do_POST(self):
        n = int(self.headers.get("Content-Length", 0)); body = self.rfile.read(n)
        rec = {"m": "POST", "p": self.path, "auth": bool(self.headers.get("Authorization")), "ctype": self.headers.get("Content-Type")}
        if self.path.endswith("/images/generations"):
            rec["body"] = json.loads(body); log(rec)
            return self._send(200, {"created": 1, "data": [{"b64_json": base64.b64encode(PNG).decode()}]})
        if self.path == "/prompt":
            rec["body"] = json.loads(body); log(rec)
            return self._send(200, {"prompt_id": "abc123", "number": 1})
        if self.path.startswith("/_matrix/media/v3/upload"):
            rec["len"] = len(body); log(rec)
            return self._send(200, {"content_uri": "mxc://example.test/abc"})
        log(rec); return self._send(404, {"error": "no"})

    def do_PUT(self):
        n = int(self.headers.get("Content-Length", 0)); body = self.rfile.read(n)
        log({"m": "PUT", "p": self.path, "auth": bool(self.headers.get("Authorization")), "body": json.loads(body or b"{}")})
        return self._send(200, {})


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
open(portfile, "w").write(str(srv.server_address[1]))
srv.serve_forever()
