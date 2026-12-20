# 격리된 로컬 CA와 가짜 API로 HTTPS 전환, 헤더와 인증서 재사용을 검사한다.
import http.client
import http.server
import json
import os
from pathlib import Path
import socket
import ssl
import subprocess
import tempfile
import threading
import time
import unittest
import uuid


class Api(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.end_headers()
        self.wfile.write(json.dumps(dict(self.headers)).encode())

    def log_message(self, *args):
        pass


def port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


class Edge(unittest.TestCase):
    def test_invalid_hosts(self):
        with tempfile.TemporaryDirectory() as tmp:
            Path(tmp, "caddy").symlink_to("/usr/bin/true")

            def start(host):
                return subprocess.run(["sh", "edge/start.sh"], env={
                    "ROOMAROUND_HOST": host, "PATH": f"{tmp}:/usr/bin:/bin"}).returncode

            self.assertEqual(0, start("api.example.org"))
            for host in ["", "localhost", "127.0.0.1", "abc.dev\nother.dev", "*.dev", "bad-.dev", "a.dev:88"]:
                self.assertNotEqual(0, start(host))

    def test_tls(self):
        with tempfile.TemporaryDirectory() as tmp, http.server.HTTPServer(("127.0.0.1", 0), Api) as api:
            threading.Thread(target=api.serve_forever, daemon=True).start()
            self.addCleanup(api.shutdown)
            http_port, https_port = port(), port()
            env = dict(HOME=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp, PATH=os.environ["PATH"],
                       ROOMAROUND_HOST="localhost")
            source = Path("edge/Caddyfile").read_text()
            config = Path(tmp, "Caddyfile")
            config.write_text(source.replace("admin off", f"""admin off
    skip_install_trust
    default_bind 127.0.0.1
    http_port {http_port}
    https_port {https_port}""").replace("api:8080", f"127.0.0.1:{api.server_port}"))
            certs = []
            for _ in range(2):
                with subprocess.Popen(["caddy", "run", "--config", config], env=env,
                                      stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
                    try:
                        for _ in range(100):
                            if proc.poll() is not None:
                                self.fail(proc.stderr.read().decode())
                            try:
                                root = next(Path(tmp).rglob("root.crt"))
                                ctx = ssl.create_default_context(cafile=str(root))
                                with socket.create_connection(("127.0.0.1", https_port), .5) as sock:
                                    with ctx.wrap_socket(sock, server_hostname="localhost"):
                                        break
                            except (OSError, StopIteration):
                                time.sleep(.05)
                        else:
                            self.fail("TLS handshake timed out")
                        plain = http.client.HTTPConnection("localhost", http_port, timeout=3)
                        plain.request("GET", "/api/v1/auth/login")
                        redirect = plain.getresponse()
                        self.assertEqual(308, redirect.status)
                        self.assertEqual("https://localhost/api/v1/auth/login", redirect.getheader("Location"))
                        redirect.read()
                        plain.request("GET", "/?token=SYNTHETIC", headers={"Host": "unknown.test"})
                        self.assertEqual(421, plain.getresponse().status)
                        plain.close()
                        conn = http.client.HTTPSConnection("localhost", https_port, context=ctx, timeout=3)
                        conn.request("GET", "/api/v1/auth/login?token=SYNTHETIC",
                                     headers={key: "SYNTHETIC" for key in
                                              ["Forwarded", "X-Real-IP", "X-Forwarded-For", "X-Request-ID"]})
                        certs.append(conn.sock.getpeercert(binary_form=True))
                        res = conn.getresponse()
                        self.assertEqual(200, res.status)
                        headers = {k.lower(): v for k, v in json.loads(res.read()).items()}
                        self.assertEqual("127.0.0.1", headers["x-forwarded-for"])
                        self.assertNotIn("forwarded", headers)
                        self.assertNotIn("x-real-ip", headers)
                        rid = str(uuid.UUID(res.getheader("X-Request-ID")))
                        self.assertEqual(rid, headers["x-request-id"])
                        for path in ["/", "/actuator/health", "/swagger-ui/", "/api/v1/../../actuator",
                                     "/api/v1/%2e%2e/%2e%2e/actuator", "/api/v1/..;/..;/actuator"]:
                            conn.request("GET", path)
                            denied = conn.getresponse()
                            self.assertEqual(404, denied.status)
                            denied.read()
                        conn.request("GET", "/api/v1/test?token=SYNTHETIC", headers={"Host": "unknown.test"})
                        self.assertEqual(421, conn.getresponse().status)
                        conn.close()
                    finally:
                        proc.terminate()
                        logs, errors = proc.communicate(timeout=10)
                self.assertNotIn(b"SYNTHETIC", logs + errors)
                self.assertIn(rid.encode(), logs)
            self.assertEqual(*certs)


if __name__ == "__main__":
    unittest.main()
