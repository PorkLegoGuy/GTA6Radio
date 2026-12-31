"""Local fixtures for WorkerScannerIntegrationTest. No images leave this machine.

Run this script, then `adb reverse tcp:8765 tcp:8765` before instrumentation.
"""

import base64
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class ScannerFixture(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200 if self.path == "/health" else 404)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def do_POST(self):
        try:
            assert self.headers.get("Authorization") == "Bearer worker-regression-token"
            assert self.headers.get("X-Scanner-Client") == "ViceRadio-Android"
            assert self.headers.get("X-Device-Id")
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            assert body["currency"] == "USD" and body["isChinese"] is False
            image = base64.b64decode(body["imageBase64"], validate=True)
            assert image.startswith(b"\xff\xd8") and image.endswith(b"\xff\xd9")
            fixtures = {
                "/success/api/v2/identify": (200, {
                    "v": 1, "l": 1, "mk": "BMW", "md": "M3", "ch": "G80",
                    "yr": "2021-2026", "sc": 2, "tr": 2, "pr": "85,000",
                    "ft": "Large front grille", "cl": "Sports sedan",
                }),
                "/no-car/api/v2/identify": (200, {"v": 0, "reason": "No vehicle detected."}),
                "/unavailable/api/v2/identify": (503, {"detail": "Scanner temporarily unavailable."}),
            }
            status, payload = fixtures.get(self.path, (404, {"error": "Unknown fixture"}))
        except (AssertionError, KeyError, ValueError, TypeError):
            status, payload = 400, {"error": "Invalid test request"}
        encoded = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(encoded)))
        self.end_headers()
        self.wfile.write(encoded)


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 8765), ScannerFixture).serve_forever()
