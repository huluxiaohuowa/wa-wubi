#!/usr/bin/env python3
"""Exercise the real HTTP client against an isolated loopback service, without credentials."""
import json
import os
from pathlib import Path
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

requests = []


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        requests.append((self.path, body, self.headers.get("Authorization")))
        model = body["model"]
        if model == "failure":
            self.send_response(503)
            self.end_headers()
            return
        content = body["messages"][1]["content"].replace("请看", "请查看")
        if model == "too-long":
            content = "x" * 4001
        response = json.dumps({"choices": [{"message": {"content": content},
            "finish_reason": "length" if model == "truncated" else "stop"}]}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(response)))
        self.end_headers()
        self.wfile.write(response)


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    build = Path.home() / "dev/build/wa-wubi"
    (build / "tmp").mkdir(parents=True, exist_ok=True)
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    env = dict(os.environ, WAWUBI_TEST_SERVER=f"http://127.0.0.1:{server.server_port}/v1", TMPDIR=str(build / "tmp"))
    try:
        result = subprocess.run(["swift", "test", "--package-path", str(root), "--scratch-path", str(build / "swift"),
                                 "--filter", "TextActionTransportTests"], env=env)
        if result.returncode:
            raise SystemExit(result.returncode)
        assert len(requests) == 4
        assert all(path == "/v1/chat/completions" and auth is None for path, _, auth in requests)
        sent = requests[0][1]["messages"][1]["content"]
        assert "Figma" not in sent and " 12。" not in sent
        assert requests[0][1]["max_tokens"] == 4096
        print("PASS: 4 loopback requests; protected selection, truncated/oversized output and HTTP failure verified.")
    finally:
        server.shutdown()
        server.server_close()
