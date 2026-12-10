"""Serve an Owner-only AltStore catalogue behind Tailscale Serve."""
from functools import partial
from http import HTTPStatus
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
import sys
from urllib.parse import urlsplit

ALLOWED_FILE = re.compile(r"(?:source\.json|icon\.png|AxiomINT-[0-9.]+-[0-9.]+-[a-f0-9]{12}\.ipa)")


class Catalogue(SimpleHTTPRequestHandler):
    def __init__(self, *args, owner, catalogue, **kwargs):
        self.owner = owner
        self.catalogue = catalogue
        super().__init__(*args, directory=str(catalogue), **kwargs)

    def send_head(self):
        if self.headers.get_all("Tailscale-User-Login") != [self.owner]:
            self.send_error(HTTPStatus.FORBIDDEN)
            return None
        path = urlsplit(self.path).path
        if not path.startswith("/") or not ALLOWED_FILE.fullmatch(path[1:]):
            self.send_error(HTTPStatus.NOT_FOUND)
            return None
        file = self.catalogue / path[1:]
        if file.is_symlink() or not file.is_file():
            self.send_error(HTTPStatus.NOT_FOUND)
            return None
        return super().send_head()

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        super().end_headers()


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    owner = Path(sys.argv[2]).read_text().strip()
    port = int(sys.argv[3])
    if not owner or not (folder / "source.json").is_file():
        raise SystemExit("Catalogue or Owner missing")
    with ThreadingHTTPServer(("127.0.0.1", port), partial(Catalogue, owner=owner, catalogue=folder)) as server:
        server.serve_forever()
