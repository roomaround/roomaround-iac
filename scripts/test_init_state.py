# AWS나 실제 상태에 접근하지 않고 초기화의 환경 선택과 중단 조건을 검사한다.
import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import init_state


class StateInitTest(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.base = self.root / ".local/state/roomaround/dev"
        self.env = self.enterContext(patch.dict(os.environ, {
            "HOME": tmp.name, "AWS_PROFILE": "test", "AWS_REGION": init_state.REGION,
            "TF_WORKSPACE": "default", "TF_DATA_DIR": str(self.base / "app/data"),
            "TF_VAR_environment": "dev", "TF_VAR_aws_account_id": "000000000000",
            "TF_VAR_bucket_suffix": "testonly0000",
        }, clear=True))
        self.enterContext(patch.object(init_state, "ROOT", self.root))
        self.aws = self.enterContext(patch.object(init_state, "aws"))
        self.run_tf = self.enterContext(patch.object(init_state.subprocess, "run"))
        self.caller = {"Account": "000000000000",
                       "Arn": "arn:aws:sts::000000000000:assumed-role/roomaround-dev-terraform/test"}
        self.location = {"LocationConstraint": init_state.REGION}
        self.versioning = {"Status": "Enabled"}
        self.history = {}
        self.aws.side_effect = [self.caller, self.location, self.versioning, self.history]

    def test_new_dev(self):
        init_state.initialize("app", False)
        args = self.run_tf.call_args.args[0]
        self.assertIn("-backend-config=bucket=roomaround-dev-tfstate-testonly0000", args)
        self.assertIn("-backend-config=key=dev/terraform.tfstate", args)
        self.assertIn('-backend-config=allowed_account_ids=["000000000000"]', args)
        for call in self.aws.call_args_list[1:]:
            self.assertEqual(call.args[call.args.index("--expected-bucket-owner") + 1], "000000000000")

    def test_deny_wrong_target(self):
        for key, value in (("TF_VAR_environment", "prod"), ("TF_WORKSPACE", "prod"),
                           ("TF_CLI_ARGS_init", "-migrate-state"), ("AWS_REGION", "us-east-1"),
                           ("TF_DATA_DIR", str(self.base / "bootstrap/data"))):
            with self.subTest(key=key), patch.dict(os.environ, {key: value}), self.assertRaises(SystemExit):
                init_state.initialize("app", False)
        self.aws.assert_not_called()
        self.run_tf.assert_not_called()

    def test_deny_wrong_role_or_account(self):
        for field in ("Arn", "Account"):
            self.aws.side_effect = [dict(self.caller, **{field: "other"})]
            with self.assertRaises(SystemExit):
                init_state.initialize("app", False)
        self.run_tf.assert_not_called()

    def test_require_versioning_and_region(self):
        for result in ([self.caller, {"LocationConstraint": "other"}],
                       [self.caller, self.location, {"Status": "Suspended"}]):
            self.aws.side_effect = result
            with self.assertRaises(SystemExit):
                init_state.initialize("app", False)
        self.run_tf.assert_not_called()

    def test_never_migrate_local_state(self):
        for name in ("terraform.tfstate", "errored.tfstate", "terraform.tfstate.backup"):
            path = self.root / name
            path.touch()
            with self.assertRaises(SystemExit):
                init_state.initialize("app", False)
            path.unlink()
        self.run_tf.assert_not_called()

    def test_previous_backend_does_not_match(self):
        path = self.base / "app/data/terraform.tfstate"
        path.parent.mkdir(parents=True)
        path.write_text(json.dumps({"backend": {"type": "s3", "config": {"key": "other"}}}))
        with self.assertRaises(SystemExit):
            init_state.initialize("app", False)
        self.run_tf.assert_not_called()

    def test_bootstrap_existing(self):
        self.env["TF_DATA_DIR"] = str(self.base / "bootstrap/data")
        self.caller["Arn"] = self.caller["Arn"].replace("-terraform/", "-bootstrap/")
        path = self.base / "bootstrap/terraform.tfstate"
        path.parent.mkdir(parents=True)
        account = {"account_id": "other"}
        bucket = {"bucket": "roomaround-dev-tfstate-testonly0000", "region": init_state.REGION}
        resources = [{"type": key, "name": "state", "instances": [{"attributes": value}]}
                     for key, value in [("aws_caller_identity", account), ("aws_s3_bucket", bucket)]]
        path.write_text(json.dumps({"resources": resources}))
        with self.assertRaises(SystemExit):
            init_state.initialize("bootstrap", True)
        account["account_id"] = self.caller["Account"]
        path.write_text(json.dumps({"resources": resources}))
        self.aws.side_effect = [self.caller, {"LocationConstraint": "other"}]
        with self.assertRaises(SystemExit):
            init_state.initialize("bootstrap", True)
        self.run_tf.assert_not_called()
        self.aws.side_effect = [self.caller, self.location]
        init_state.initialize("bootstrap", True)
        self.assertIn("--expected-bucket-owner", self.aws.call_args.args)
        self.run_tf.assert_called_once()

    def test_remote_history(self):
        version = {"Key": "dev/terraform.tfstate", "IsLatest": True}
        for history in ({"Versions": [version]}, {"DeleteMarkers": [version]}):
            self.aws.side_effect = [self.caller, self.location, self.versioning, history]
            with self.assertRaises(SystemExit):
                init_state.initialize("app", False)
            self.assertEqual(self.aws.call_args.args[-3:], ("--max-keys", "1", "--no-paginate"))
        self.run_tf.assert_not_called()

    def test_existing_checks_current_objects_only(self):
        state = {"ContentLength": 100}
        for current, lock in ((None, None), ({"ContentLength": 0}, None), (state, {})):
            self.aws.side_effect = [self.caller, self.location, self.versioning, current, lock]
            with self.assertRaises(SystemExit):
                init_state.initialize("app", True)
        self.run_tf.assert_not_called()
        self.aws.side_effect = [self.caller, self.location, self.versioning, state, None]
        init_state.initialize("app", True)
        for call, suffix in zip(self.aws.call_args_list[-2:], ("", ".tflock")):
            self.assertEqual(call.args[1], "head-object")
            self.assertEqual(call.args[-1], "dev/terraform.tfstate" + suffix)
        self.run_tf.assert_called_once()

    def test_bootstrap_collision(self):
        self.env["TF_DATA_DIR"] = str(self.base / "bootstrap/data")
        self.caller["Arn"] = self.caller["Arn"].replace("-terraform/", "-bootstrap/")
        for responses in ([self.caller, {}], [self.caller, None, {}]):
            self.aws.side_effect = responses
            with self.assertRaises(SystemExit):
                init_state.initialize("bootstrap", False)
        self.run_tf.assert_not_called()
        self.aws.side_effect = [self.caller, None, None]
        init_state.initialize("bootstrap", False)
        self.assertIn(f"-backend-config=path={self.base}/bootstrap/terraform.tfstate",
                      self.run_tf.call_args.args[0])


if __name__ == "__main__":
    unittest.main()
