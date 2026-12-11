"""A tiny local stand-in for the Static Web App, used only by the smoke test tests.

Serves the files in app/ over plain HTTP and adds the globalHeaders from
app/staticwebapp.config.json, the way Azure Static Web Apps does. A mode
argument breaks one thing on purpose, so the tests can prove the smoke test
notices it:

  good           behaves like the real site
  missing-header leaves out X-Frame-Options
  wrong-value    sends a weaker Content-Security-Policy than the config
  default-404    answers a missing page with a plain 404, not app/404.html
  duplicate      sends Strict-Transport-Security twice (platform + config)

Usage: python3 fake_site.py <port> <mode> <app-dir>
Standard library only, so it runs on any GitHub runner with no installs.
"""

import json
import os
import sys
from http.server import HTTPServer, SimpleHTTPRequestHandler

PORT = int(sys.argv[1])
MODE = sys.argv[2]
APP_DIR = os.path.abspath(sys.argv[3])

with open(os.path.join(APP_DIR, "staticwebapp.config.json"), encoding="utf-8") as f:
    HEADERS = dict(json.load(f).get("globalHeaders", {}))

if MODE == "missing-header":
    HEADERS.pop("X-Frame-Options", None)
elif MODE == "wrong-value":
    HEADERS["Content-Security-Policy"] = "default-src *"


class Handler(SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=APP_DIR, **kwargs)

    def end_headers(self):
        if MODE == "duplicate":
            self.send_header("Strict-Transport-Security", "max-age=10886400")
        for name, value in HEADERS.items():
            self.send_header(name, value)
        super().end_headers()

    def send_error(self, code, message=None, explain=None):
        # Like the "responseOverrides" rewrite: keep the 404 status but serve
        # app/404.html. In default-404 mode, fall back to the stock error page.
        if code == 404 and MODE != "default-404":
            with open(os.path.join(APP_DIR, "404.html"), "rb") as page:
                body = page.read()
            self.send_response(404)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return
        super().send_error(code, message, explain)

    def log_message(self, *args):
        pass  # keep test output readable


HTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
