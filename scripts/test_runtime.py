# 외부 서비스 없이 버전 교체 실패, 역할 경계와 비밀값의 수명을 검사한다.
import json
import os
import signal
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
        self.latest_version = "2"
        self.latest_user = None
        self.config = dict(host="aws-0-ap-northeast-2.pooler.supabase.com", username="app.test",
                           password="synthetic$#", auth={"clients": {"google-ios": "id"},
                                                         "terms-version": "1", "privacy-version": "2"})
        self.root = Path(tmp.name)
        self.active = None
        self.inspect = runtime.deployed
        for fake in (patch.object(runtime, "RUN", self.root), patch.object(runtime, "ROOT", self.root),
                     patch.object(runtime, "deployed", lambda: self.active),
                     patch.object(runtime, "aws", self.aws), patch("runtime.subprocess.run")):
            result = fake.start()
            self.addCleanup(fake.stop)
        self.run_command = result

    def aws(self, service, *args):
        if service == "sts":
            return {"Arn": f"arn:aws:sts::{ACCOUNT}:assumed-role/roomaround-dev-{self.role}/test"}
        target = args[-1]
        if ":" in target:
            name, version = target.split(":")
        else:
            name, version = target, self.latest_version
        self.assertEqual(f"/roomaround/dev/{self.role}/config", name)
        data = dict(self.config)
        if self.latest_user is not None:
            data["username"] = self.latest_user
        if version == "1":
            data["password"] = "old"
            if self.role == "api":
                if self.latest_user is None:
                    data["username"] = "prior.test"
                if "apple" in data["auth"]:
                    data["auth"] = dict(data["auth"], apple={
                        "team-id": "TEAM123456",
                        "key-id": "KEY1234567",
                        "private-key": "AAAA",
                        "key": "A" * 43 + "=",
                    })
        return {"Parameter": dict(Name=name, Type="SecureString", Version=int(version), Value=json.dumps(data))}

    def existing(self, user="prior.test", version="1"):
        values = runtime.fetch("api", ACCOUNT, user, version)
        self.active = {"Env": [f"{k}={v}" for k, v in values.items()],
                       "Image": f"{ACCOUNT}.dkr.ecr.ap-northeast-2.amazonaws.com/roomaround-dev-api@{DIGEST}"}
        (self.root / "runtime-version").write_text(version)

    def test_rotate(self):
        self.existing()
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

    def test_inspect(self):
        self.existing()
        container = b"a" * 64
        result = runtime.subprocess.CompletedProcess
        self.run_command.side_effect = [
            result([], 0, b""),
            result([], 0, container + b"\n" + b"b" * 64),
            result([], 0, container + b"\n"),
            result([], 0, json.dumps(self.active).encode()),
        ]
        self.assertIsNone(self.inspect())
        with self.assertRaises(ValueError):
            self.inspect()
        self.assertEqual(self.active, self.inspect())
        commands = self.run_command.call_args_list
        self.assertIn("label=com.docker.compose.service=api", commands[0].args[0])
        self.assertIn("label=com.docker.compose.project=roomaround", commands[0].args[0])
        self.assertEqual(container.decode(), commands[-1].args[0][-1])
        self.assertTrue(all(call.kwargs["check"] and call.kwargs["capture_output"] for call in commands))

    def test_version_failure(self):
        self.existing()
        self.run_command.return_value.returncode = 0
        with patch.object(Path, "replace", side_effect=OSError), self.assertRaises(OSError):
            runtime.execute("api", ACCOUNT, "app.test", "2", DIGEST, "api.example.org", "1", "prior.test")
        self.assertEqual(2, self.run_command.call_count)
        self.assertEqual("1", (self.root / "runtime-version").read_text())
        self.assertFalse((self.root / "runtime-version.new").exists())

    def test_existing(self):
        args = ("api", ACCOUNT, "app.test", "2", DIGEST, "api.example.org")
        self.existing()
        with self.assertRaises(ValueError):
            runtime.execute(*args)
        self.existing("app.test", "2")
        with self.assertRaises(ValueError):
            runtime.execute(*args, "1", "prior.test")
        self.active = None
        with self.assertRaises(ValueError):
            runtime.execute(*args)
        self.run_command.assert_not_called()

    def test_interrupted(self):
        args = ("api", ACCOUNT, "app.test", "2", DIGEST, "api.example.org")
        leftover = self.root / "roomaround-api-abandoned"
        leftover.mkdir()
        with self.assertRaises(ValueError):
            runtime.execute(*args)
        self.run_command.assert_not_called()
        leftover.rmdir()
        paths = []

        def interrupt(cmd, env, pass_fds, **kwargs):
            path = Path(env["ROOMAROUND_ENV_FILE"])
            paths.append(path)
            os.fstat(pass_fds[0])
            os.kill(os.getpid(), signal.SIGTERM)
            self.assertTrue(path.exists())
            return runtime.subprocess.CompletedProcess(cmd, 0)

        original = signal.getsignal(signal.SIGTERM)
        self.run_command.side_effect = interrupt
        with self.assertRaises(SystemExit) as stop:
            runtime.execute(*args)
        self.assertEqual(143, stop.exception.code)
        self.assertEqual(original, signal.getsignal(signal.SIGTERM))
        self.assertFalse(paths[0].parent.exists())
        self.assertEqual("2", (self.root / "runtime-version").read_text())

    def test_auth_boundaries(self):
        auth = self.config["auth"]
        auth["privacy-version"] = "a" * 64
        runtime.auth_json(auth)
        auth["privacy-version"] += "b"
        with self.assertRaises(ValueError):
            runtime.auth_json(auth)
        auth["privacy-version"] = "2"
        auth["clients"]["apple-ios"] = "ios"
        valid_apple = {
            "team-id": "TEAM123456",
            "key-id": "KEY1234567",
            "private-key": "AAAA",
            "key": "B" * 42 + "A=",
        }
        for bad_apple in [
            {"key": "B" * 42 + "A=", "secrets": {"ios": "id"}},
            {k: v for k, v in valid_apple.items() if k != "team-id"},
            {k: v for k, v in valid_apple.items() if k != "key-id"},
            {**valid_apple, "private-key": "not-base64!"},
            {**valid_apple, "private-key": "AA\nAA"},
        ]:
            auth["apple"] = bad_apple
            with self.assertRaises(ValueError):
                runtime.auth_json(auth)
        auth["apple"] = valid_apple
        self.existing()
        with self.assertRaises(ValueError):
            runtime.execute("api", ACCOUNT, "app.test", "2", DIGEST, "api.example.org", "1", "prior.test")
        with self.assertRaises(ValueError):
            runtime.execute("api", ACCOUNT, "app.test", "2", DIGEST, "api.example.org")
        del auth["apple"]
        del auth["clients"]["apple-ios"]
        with self.assertRaises(ValueError):
            runtime.execute("api", ACCOUNT, "prior.test", "1", DIGEST, "api.example.org")
        self.run_command.assert_not_called()

    def test_migration(self):
        self.role = "migrate"
        del self.config["auth"]
        self.config["username"] = "migration.test"
        runtime.execute("migrate", ACCOUNT, "migration.test", "1", "ready")
        self.assertEqual([str(self.root / "scripts/dev_db.sh"), "ready"], self.run_command.call_args.args[0])
        self.assertEqual({"PATH", "FLYWAY_URL", "FLYWAY_USER", "FLYWAY_PASSWORD"},
                         set(self.run_command.call_args.kwargs["env"]))
        self.assertNotIn("FLYWAY_PASSWORD", runtime.os.environ)
        with patch.dict(runtime.os.environ, {}, clear=True), self.assertRaises(ValueError):
            runtime.execute("migrate", ACCOUNT, "migration.test", "1", "migrate")
        url = self.run_command.call_args.kwargs["env"]["FLYWAY_URL"]
        self.assertIn("sslmode=verify-full&sslrootcert=/opt/roomaround/db-ca.crt", url)
        self.assertIn("currentSchema=roomaround", url)

    def test_signal_during_db_check(self):
        self.role = "migrate"
        del self.config["auth"]
        self.config["username"] = "migration.test"
        finished = []

        def interrupt(cmd, start_new_session, **kwargs):
            self.assertTrue(start_new_session)
            os.kill(os.getpid(), signal.SIGTERM)
            finished.append(cmd[-1])
            return runtime.subprocess.CompletedProcess(cmd, 0)

        self.run_command.side_effect = interrupt
        with self.assertRaises(SystemExit) as stop:
            runtime.execute("migrate", ACCOUNT, "migration.test", "1", "ready")
        self.assertEqual(143, stop.exception.code)
        self.assertEqual(["ready"], finished)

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

    def test_latest_auto_transition(self):
        self.latest_user = "app.test"
        self.latest_version = "2"
        new_digest = "sha256:" + "b" * 64
        old_image = f"{ACCOUNT}.dkr.ecr.ap-northeast-2.amazonaws.com/roomaround-dev-api@{DIGEST}"
        new_image = f"{ACCOUNT}.dkr.ecr.ap-northeast-2.amazonaws.com/roomaround-dev-api@{new_digest}"
        self.existing("app.test", "1")
        seen = []

        def compose(cmd, env, **kwargs):
            seen.append((env["ROOMAROUND_IMAGE"], Path(env["ROOMAROUND_ENV_FILE"]).read_text()))
            return runtime.subprocess.CompletedProcess(cmd, 0)

        self.run_command.side_effect = compose
        runtime.execute("api", ACCOUNT, "app.test", "latest", new_digest, "api.example.org")
        self.assertEqual("2", (self.root / "runtime-version").read_text())
        self.assertEqual(1, len(seen))
        self.assertEqual(new_image, seen[0][0])
        self.assertIn("ROOMAROUND_CONFIG_VERSION=2", seen[0][1])
        self.assertIn("PASSWORD=synthetic$#", seen[0][1])
        self.assertNotEqual(old_image, seen[0][0])

    def test_latest_apple_key_change_rejected(self):
        self.latest_user = "app.test"
        self.latest_version = "2"
        new_digest = "sha256:" + "b" * 64
        self.config["auth"]["clients"]["apple-ios"] = "ios"
        self.config["auth"]["apple"] = {
            "team-id": "TEAM123456",
            "key-id": "KEY1234567",
            "private-key": "AAAA",
            "key": "B" * 42 + "A=",
        }
        self.existing("app.test", "1")
        with self.assertRaises(ValueError):
            runtime.execute("api", ACCOUNT, "app.test", "latest", new_digest, "api.example.org")
        self.run_command.assert_not_called()

    def test_latest_failure_restores_previous(self):
        self.latest_user = "app.test"
        self.latest_version = "2"
        new_digest = "sha256:" + "b" * 64
        old_image = f"{ACCOUNT}.dkr.ecr.ap-northeast-2.amazonaws.com/roomaround-dev-api@{DIGEST}"
        new_image = f"{ACCOUNT}.dkr.ecr.ap-northeast-2.amazonaws.com/roomaround-dev-api@{new_digest}"
        self.existing("app.test", "1")
        seen = []

        def compose(cmd, env, **kwargs):
            seen.append((env["ROOMAROUND_IMAGE"], Path(env["ROOMAROUND_ENV_FILE"]).read_text()))
            return runtime.subprocess.CompletedProcess(cmd, 1 if len(seen) == 1 else 0)

        self.run_command.side_effect = compose
        with self.assertRaises(RuntimeError):
            runtime.execute("api", ACCOUNT, "app.test", "latest", new_digest, "api.example.org")
        self.assertEqual(2, len(seen))
        self.assertEqual(new_image, seen[0][0])
        self.assertIn("ROOMAROUND_CONFIG_VERSION=2", seen[0][1])
        self.assertEqual(old_image, seen[1][0])
        self.assertIn("ROOMAROUND_CONFIG_VERSION=1", seen[1][1])
        self.assertIn("PASSWORD=old", seen[1][1])
        self.assertEqual("1", (self.root / "runtime-version").read_text())

    def test_five_arg_rollback(self):
        self.latest_user = "app.test"
        new_digest = "sha256:" + "b" * 64
        old_image = f"{ACCOUNT}.dkr.ecr.ap-northeast-2.amazonaws.com/roomaround-dev-api@{DIGEST}"
        new_image = f"{ACCOUNT}.dkr.ecr.ap-northeast-2.amazonaws.com/roomaround-dev-api@{new_digest}"
        # Start from (NEW, v2) and roll back to (OLD, v1)
        values = runtime.fetch("api", ACCOUNT, "app.test", "2")
        self.active = {"Env": [f"{k}={v}" for k, v in values.items()], "Image": new_image}
        (self.root / "runtime-version").write_text("2")
        seen = []

        def compose(cmd, env, **kwargs):
            seen.append((env["ROOMAROUND_IMAGE"], Path(env["ROOMAROUND_ENV_FILE"]).read_text()))
            return runtime.subprocess.CompletedProcess(cmd, 0)

        self.run_command.side_effect = compose
        runtime.execute("api", ACCOUNT, "app.test", "1", DIGEST, "api.example.org", "2", "app.test", new_digest)
        self.assertEqual("1", (self.root / "runtime-version").read_text())
        self.assertEqual(1, len(seen))
        self.assertEqual(old_image, seen[0][0])
        self.assertIn("ROOMAROUND_CONFIG_VERSION=1", seen[0][1])

        # Failure on 5-arg rollback restores (NEW, v2)
        (self.root / "runtime-version").write_text("2")
        seen.clear()

        def fail_then_ok(cmd, env, **kwargs):
            seen.append((env["ROOMAROUND_IMAGE"], Path(env["ROOMAROUND_ENV_FILE"]).read_text()))
            return runtime.subprocess.CompletedProcess(cmd, 1 if len(seen) == 1 else 0)

        self.run_command.side_effect = fail_then_ok
        with self.assertRaises(RuntimeError):
            runtime.execute("api", ACCOUNT, "app.test", "1", DIGEST, "api.example.org", "2", "app.test", new_digest)
        self.assertEqual(2, len(seen))
        self.assertEqual(old_image, seen[0][0])
        self.assertEqual(new_image, seen[1][0])
        self.assertIn("ROOMAROUND_CONFIG_VERSION=2", seen[1][1])
        self.assertEqual("2", (self.root / "runtime-version").read_text())

    def test_latest_scope_and_prev_version_validation(self):
        self.role = "migrate"
        del self.config["auth"]
        self.config["username"] = "migration.test"
        with self.assertRaises(ValueError):
            runtime.fetch("migrate", ACCOUNT, "migration.test", "latest")
        self.role = "api"
        self.config["username"] = "app.test"
        self.config["auth"] = {"clients": {"google-ios": "id"}, "terms-version": "1", "privacy-version": "2"}
        self.latest_user = "app.test"
        new_digest = "sha256:" + "b" * 64
        with self.assertRaises(ValueError):
            runtime.execute("api", ACCOUNT, "app.test", "2", DIGEST, "api.example.org", "latest", "app.test")
        with self.assertRaises(ValueError):
            runtime.execute("api", ACCOUNT, "app.test", "1", DIGEST, "api.example.org", "2", "app.test", "bad")
        with self.assertRaises(ValueError):
            runtime.execute("api", ACCOUNT, "app.test", "1", DIGEST, "api.example.org", "latest", "app.test", new_digest)
        self.run_command.assert_not_called()


if __name__ == "__main__":
    unittest.main()
