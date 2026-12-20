# 외부 서비스 없이 버전 교체 실패, 역할 경계와 비밀값의 수명을 검사한다.
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import runtime

ACCOUNT = "0" * 12
DIGEST = "sha256:" + "a" * 64


class Runtime(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.role = "api"
        self.config = dict(host="aws-0-ap-northeast-2.pooler.supabase.com", username="app.test",
                           password="synthetic$#", auth={"clients": {"google-ios": "id"},
                                                         "terms-version": "1", "privacy-version": "2"})
        for fake in (patch.object(runtime, "RUN", Path(tmp.name)),
                     patch.object(runtime, "aws", self.aws), patch("runtime.subprocess.run")):
            result = fake.start()
            self.addCleanup(fake.stop)
        self.run_command = result

    def aws(self, service, *args):
        if service == "sts":
            return {"Arn": f"arn:aws:sts::{ACCOUNT}:assumed-role/roomaround-dev-{self.role}/test"}
        name, version = args[-1].split(":")
        self.assertEqual(f"/roomaround/dev/{self.role}/config", name)
        data = dict(self.config)
        if version == "1":
            data["password"] = "old"
            if self.role == "api":
                data["username"] = "prior.test"
                if "apple" in data["auth"]:
                    data["auth"] = dict(data["auth"], apple={"key": "A" * 43 + "=", "secrets": {"ios": "id"}})
        return {"Parameter": dict(Name=name, Type="SecureString", Version=int(version), Value=json.dumps(data))}

    def test_rotate(self):
        seen = []

        def compose(cmd, env, **kwargs):
            path = Path(env["ROOMAROUND_ENV_FILE"])
            self.assertEqual(0o600, path.stat().st_mode & 0o777)
            self.assertEqual(0o700, path.parent.stat().st_mode & 0o777)
            self.assertEqual(["timeout", "-k", "5", "160", "docker", "compose"], cmd[:6])
            self.assertIn("--force-recreate", cmd)
            self.assertIn("--wait", cmd)
            self.assertIn("compose.edge.yaml", cmd)
            self.assertIn("compose.tls.yaml", cmd)
            self.assertIn("currentSchema=roomaround", path.read_text())
            self.assertEqual("api.example.org", env["ROOMAROUND_HOST"])
            self.assertNotIn("synthetic", repr((cmd, env)))
            self.assertNotIn("FLYWAY", path.read_text())
            seen.append((path, path.read_text()))
            return runtime.subprocess.CompletedProcess(cmd, 124 if len(seen) == 1 else 0)

        self.run_command.side_effect = compose
        with self.assertRaises(RuntimeError):
            runtime.execute("api", ACCOUNT, "app.test", "2", DIGEST, "api.example.org", "1", "prior.test")
        self.assertIn("PASSWORD=synthetic$#", seen[0][1])
        self.assertIn("PASSWORD=old", seen[1][1])
        self.assertFalse(any(path.exists() for path, _ in seen))
        runtime.execute("api", ACCOUNT, "prior.test", "1", DIGEST, "api.example.org")

    def test_auth_boundaries(self):
        auth = self.config["auth"]
        auth["privacy-version"] = "a" * 64
        runtime.auth_json(auth)
        auth["privacy-version"] += "b"
        with self.assertRaises(ValueError):
            runtime.auth_json(auth)
        auth["privacy-version"] = "2"
        auth["clients"]["apple-ios"] = "ios"
        auth["apple"] = {"key": "B" * 42 + "A=", "secrets": {"ios": "id"}}
        with self.assertRaises(ValueError):
            runtime.execute("api", ACCOUNT, "app.test", "2", DIGEST, "api.example.org", "1", "prior.test")
        self.run_command.assert_not_called()

    def test_migration(self):
        self.role = "migrate"
        del self.config["auth"]
        self.config["username"] = "migration.test"
        runtime.execute("migrate", ACCOUNT, "migration.test", "1", "ready")
        self.assertEqual(["/opt/roomaround/scripts/dev_db.sh", "ready"], self.run_command.call_args.args[0])
        self.assertEqual({"PATH", "FLYWAY_URL", "FLYWAY_USER", "FLYWAY_PASSWORD"},
                         set(self.run_command.call_args.kwargs["env"]))
        self.assertNotIn("FLYWAY_PASSWORD", runtime.os.environ)
        with patch.dict(runtime.os.environ, {}, clear=True), self.assertRaises(ValueError):
            runtime.execute("migrate", ACCOUNT, "migration.test", "1", "migrate")
        url = self.run_command.call_args.kwargs["env"]["FLYWAY_URL"]
        self.assertIn("sslmode=verify-full&sslrootcert=/opt/roomaround/db-ca.crt", url)
        self.assertIn("currentSchema=roomaround", url)

    def test_reject(self):
        for scope in ["api", "migrate"]:
            self.role = scope
            with self.assertRaises(ValueError):
                runtime.fetch("api" if scope == "migrate" else "migrate", ACCOUNT, "app.test", "1")
        self.role = "api"
        for bad in [dict(username="migration.test"), dict(password="x\nA=B"), dict(host="wrong"),
                    dict(auth={}), dict(auth={**self.config["auth"], "spring": {}}),
                    dict(auth={**self.config["auth"], "clients": {"apple-ios": "id"}})]:
            with patch.dict(self.config, bad), self.assertRaises((ValueError, KeyError)):
                runtime.execute("api", ACCOUNT, "app.test", "2", DIGEST, "api.example.org")
        self.run_command.assert_not_called()


if __name__ == "__main__":
    unittest.main()
