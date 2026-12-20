#!/usr/bin/env python3
"""Minimal stand-in for Xbox Device Portal's app file API, for testing scripts/xbox/install-game.ps1.

Serves HTTPS on port 11443 with a self-signed certificate. Files land in <root>/LocalState, as on the console.
Usage: mock-device-portal.py <root> <cert.pem> <key.pem>   (user "dev", password "pw")
Like the console, extract=true unzips without replacing existing files and extract=false needs an existing folder.
"""
import base64, cgi, io, json, os, ssl, sys, urllib.parse, zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

ROOT, CERT, KEY = sys.argv[1:4]
PFN = "1e4cf179-f3c2-404f-b9f3-cb2070a5aad8_1.22.2.8492_x64__8ngdn9a6dx1ma"
AUTH = "Basic " + base64.b64encode(b"dev:pw").decode()

def local(path):  # "\LocalState\a\b" -> ROOT/LocalState/a/b
    parts = [p for p in path.split("\\") if p]
    assert ".." not in parts
    return os.path.join(ROOT, *parts)

class H(BaseHTTPRequestHandler):
    def reply(self, code, body=b"", cookie=False):
        self.send_response(code)
        if cookie: self.send_header("Set-Cookie", "CSRF-Token=tok123; Path=/")
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def ok_auth(self):
        if self.headers.get("Authorization") != AUTH: self.reply(401, b"unauthorized"); return False
        return True

    def do_GET(self):
        if not self.ok_auth(): return
        u = urllib.parse.urlparse(self.path); q = urllib.parse.parse_qs(u.query)
        if u.path == "/api/app/packagemanager/packages":
            self.reply(200, json.dumps({"InstalledPackages": [{"Name": "RetroArch", "PackageFullName": PFN}]}).encode(), cookie=True)
        elif u.path == "/api/filesystem/apps/files":
            d = local(q["path"][0])
            if not os.path.isdir(d): self.reply(404, b"not found"); return
            self.reply(200, json.dumps({"Items": [{"Name": n, "Type": 16 if os.path.isdir(os.path.join(d, n)) else 32} for n in sorted(os.listdir(d))]}).encode())
        else: self.reply(404)

    def do_POST(self):
        if not self.ok_auth(): return
        if self.headers.get("X-CSRF-Token") != "tok123": self.reply(403, b"csrf"); return
        u = urllib.parse.urlparse(self.path); q = urllib.parse.parse_qs(u.query)
        assert q["packagefullname"][0] == PFN
        form = cgi.FieldStorage(fp=self.rfile, headers=self.headers, environ={"REQUEST_METHOD": "POST", "CONTENT_TYPE": self.headers["Content-Type"]})
        item = form["file"]; data = item.file.read(); dest = local(q["path"][0])
        if q["extract"][0] == "true":
            with zipfile.ZipFile(io.BytesIO(data)) as z:
                for e in z.infolist():
                    assert "\\" not in e.filename, e.filename
                    t = os.path.join(dest, *e.filename.split("/"))
                    if e.is_dir(): os.makedirs(t, exist_ok=True); continue
                    os.makedirs(os.path.dirname(t), exist_ok=True)
                    if not os.path.exists(t): open(t, "wb").write(z.read(e))
            print(f"[mock] unzipped {item.filename} ({len(data)} bytes) into {q['path'][0]}", flush=True)
        else:
            if not os.path.isdir(dest): self.reply(500, b"folder missing"); return
            open(os.path.join(dest, item.filename), "wb").write(data)
            print(f"[mock] wrote {q['path'][0]}\\{item.filename}", flush=True)
        self.reply(200)

    def log_message(self, *a): pass

os.makedirs(os.path.join(ROOT, "LocalState"), exist_ok=True)
srv = ThreadingHTTPServer(("127.0.0.1", 11443), H)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain(CERT, KEY)
srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
srv.serve_forever()
