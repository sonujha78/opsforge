import hashlib
import io
import socket
import tarfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pytest


class _Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/ok":
            code, body = 200, b'{"status":"ok"}'
        elif self.path == "/fail":
            code, body = 500, b'{"status":"error"}'
        else:
            code, body = 404, b"not found"
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *args):
        pass


@pytest.fixture(scope="session")
def server():
    """A throwaway local HTTP server with /ok (200), /fail (500) and anything else 404."""
    httpd = ThreadingHTTPServer(("127.0.0.1", 0), _Handler)
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    yield f"http://127.0.0.1:{httpd.server_address[1]}"
    httpd.shutdown()
    httpd.server_close()


@pytest.fixture
def closed_port_url():
    """A URL on a port where nothing is listening."""
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    return f"http://127.0.0.1:{port}/health"


@pytest.fixture
def make_archive():
    """Factory that builds a backup archive (and optional checksum file) in a folder."""

    def _make(directory, name="opsforge-backup-20261202-120000.tar.gz",
              members=None, with_checksum=True):
        if members is None:
            members = {"manifest.txt": "host: test", "config/compose.yaml": "services: {}"}
        archive = directory / name
        with tarfile.open(archive, "w:gz") as tar:
            for member, content in members.items():
                data = content.encode()
                info = tarfile.TarInfo(name=f"./{member}")
                info.size = len(data)
                tar.addfile(info, io.BytesIO(data))
        if with_checksum:
            digest = hashlib.sha256(archive.read_bytes()).hexdigest()
            (directory / f"{name}.sha256").write_text(f"{digest}  {name}\n")
        return archive

    return _make
