"""Loopback fault-injecting HTTP proxy for the Brew Bench x BeanLog E2E tests.

  /__proxy/offline?on=1|0     refuse every forwarded request (simulated no network)
  /__proxy/drop_ops?n=N       forward the next N POST /api/v1/sync/operations to the server,
                              then drop the answer (the server applied it; the client never hears)
  /__proxy/stats              JSON counters
  POST /__proxy/hook?name=NAME (header X-Hook-Token = BB_PROXY_HOOK_TOKEN, required)
                              run the host script named by the environment variable BB_PROXY_HOOK_<NAME>
                              (for example a backup or a restore of a disposable test instance); the app
                              under test can then drive a whole restore. Nothing runs unless the variable is set.
Listens on 127.0.0.1 only. Never logs headers or bodies (tokens stay out of logs).
"""
import http.client
import http.server
import json
import sys
import os
import subprocess
import threading
from urllib.parse import urlparse, parse_qs

UPSTREAM = ("127.0.0.1", int(sys.argv[2]) if len(sys.argv) > 2 else 8071)
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8072
state = {"offline": False, "drop_ops": 0, "forwarded": 0, "refused": 0, "dropped": 0, "ops_posts": 0}
lock = threading.Lock()


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):  # method + path only
        sys.stderr.write("%s %s\n" % (self.command, urlparse(self.path).path))

    def _control(self):
        u = urlparse(self.path)
        q = parse_qs(u.query)
        with lock:
            if u.path == "/__proxy/offline":
                state["offline"] = q.get("on", ["1"])[0] == "1"
            elif u.path == "/__proxy/drop_ops":
                state["drop_ops"] = int(q.get("n", ["1"])[0])
            elif u.path == "/__proxy/hook":
                token = os.environ.get("BB_PROXY_HOOK_TOKEN", "")
                if self.command != "POST" or not token or self.headers.get("X-Hook-Token") != token:
                    self.send_response(403); self.send_header("Content-Length", "0"); self.end_headers()
                    return
                name = "".join(c for c in q.get("name", [""])[0] if c.isalnum()).upper()
                script = os.environ.get("BB_PROXY_HOOK_" + name)
                if not name or not script:
                    state["hook"] = {"name": name, "ran": False}
                else:
                    try:
                        rc = subprocess.run([script], timeout=90, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
                    except Exception:
                        rc = -1
                    state["hook"] = {"name": name, "ran": True, "rc": rc}
            body = json.dumps(state).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _forward(self):
        if self.path.startswith("/__proxy/"):
            return self._control()
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length) if length else None
        with lock:
            if state["offline"]:
                state["refused"] += 1
                self.close_connection = True
                self.connection.close()  # like a dead network: no HTTP answer
                return
            is_ops = self.command == "POST" and urlparse(self.path).path == "/api/v1/sync/operations"
            drop = False
            if is_ops:
                state["ops_posts"] += 1
                if state["drop_ops"] > 0:
                    state["drop_ops"] -= 1
                    drop = True
        conn = http.client.HTTPConnection(*UPSTREAM, timeout=30)
        headers = {k: v for k, v in self.headers.items() if k.lower() not in ("host", "connection", "content-length")}
        headers["Host"] = "%s:%d" % UPSTREAM
        conn.request(self.command, self.path, body=body, headers=headers)
        resp = conn.getresponse()
        data = resp.read()
        conn.close()
        with lock:
            state["forwarded"] += 1
            if drop:
                state["dropped"] += 1
        if drop:
            self.close_connection = True
            self.connection.close()
            return
        self.send_response(resp.status)
        for k, v in resp.getheaders():
            if k.lower() not in ("transfer-encoding", "connection", "content-length"):
                self.send_header(k, v)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    do_GET = do_POST = do_PUT = do_PATCH = do_DELETE = _forward


class Server(http.server.ThreadingHTTPServer):
    def server_bind(self):  # skip HTTPServer's getfqdn() reverse lookup
        import socketserver
        socketserver.TCPServer.server_bind(self)
        self.server_name, self.server_port = "127.0.0.1", PORT


if __name__ == "__main__":
    srv = Server(("127.0.0.1", PORT), Handler)
    print("faultproxy on 127.0.0.1:%d -> %s:%d" % ((PORT,) + UPSTREAM), flush=True)
    srv.serve_forever()
