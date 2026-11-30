"""Serve the existing POS demo without exposing other project files."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit


INDEX = Path(__file__).with_name("index.html")


class Handler(BaseHTTPRequestHandler):
    def do_HEAD(self):
        self.serve_page(body=False)

    def do_GET(self):
        self.serve_page(body=True)

    def serve_page(self, body):
        path = urlsplit(self.path).path
        if path not in ("/", "/index.html"):
            self.send_error(404)
            return
        page = INDEX.read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(page)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        if body:
            self.wfile.write(page)


if __name__ == "__main__":
    print("POS demo listening on 0.0.0.0:5000", flush=True)
    ThreadingHTTPServer(("0.0.0.0", 5000), Handler).serve_forever()
