# 일회용 로컬 S3에서 Terraform 잠금 경합과 이전 버전 복구를 재현한다.
import json
import logging
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import time
import unittest

import boto3
from moto.server import ThreadedMotoServer

from init_state import check_cache

ROOT = Path(__file__).resolve().parents[1]


class BackendTest(unittest.TestCase):
    def test_lock_and_restore(self):
        logging.getLogger("werkzeug").setLevel(logging.ERROR)
        server = ThreadedMotoServer(ip_address="127.0.0.1", port=0, verbose=False)
        server.start()
        self.addCleanup(server.stop)
        endpoint = "http://127.0.0.1:" + str(server.get_host_and_port()[1])
        s3 = boto3.client("s3", endpoint_url=endpoint, region_name="ap-northeast-2",
                          aws_access_key_id="test", aws_secret_access_key="test")
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            env = dict(PATH=os.environ["PATH"], HOME=tmp, CHECKPOINT_DISABLE="1",
                       AWS_EC2_METADATA_DISABLED="true", AWS_ACCESS_KEY_ID="test",
                       AWS_SECRET_ACCESS_KEY="test")
            (root / "backend.tf").write_bytes((ROOT / "backend.tf").read_bytes())
            (root / "probe.tf").write_text('''
variable "marker" { default = "first" }
output "marker" { value = var.marker }
resource "terraform_data" "probe" {
  provisioner "local-exec" {
    command = "touch locked; for i in $(seq 1 300); do test -f release && exit 0; sleep 0.1; done; exit 1"
  }
}
''')

            def run(target, *args, background=False):
                process = subprocess.Popen(
                    ["terraform", *args, "-no-color", "-input=false"], cwd=tmp,
                    env=dict(env, TF_DATA_DIR=str(root / target / 'data')), text=True,
                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                )
                if background:
                    return process
                output, _ = process.communicate(timeout=45)
                return process.returncode, output

            for target in ("dev", "prod"):
                bucket = "roomaround-" + target + "-tfstate-testonly0000"
                s3.create_bucket(Bucket=bucket, CreateBucketConfiguration={"LocationConstraint": "ap-northeast-2"})
                s3.put_bucket_versioning(Bucket=bucket, VersioningConfiguration={"Status": "Enabled"})
                (root / "local.tfbackend").write_text(f'''
bucket = "{bucket}"
key = "{target}/terraform.tfstate"
endpoints = {{ s3 = "{endpoint}", sts = "{endpoint}" }}
use_path_style = true
skip_metadata_api_check = true
''')
                status, output = run(target, "init", "-backend-config=local.tfbackend",
                                     '-backend-config=allowed_account_ids=["123456789012"]')
                self.assertEqual(status, 0, output)
                check_cache(root / target, "s3", {"bucket": bucket, "key": target + "/terraform.tfstate",
                                                  "allowed_account_ids": ["123456789012"],
                                                  "region": "ap-northeast-2"})

            obj = dict(Bucket="roomaround-dev-tfstate-testonly0000", Key="dev/terraform.tfstate")
            writer = run("dev", "apply", "-auto-approve", background=True)
            try:
                for _ in range(150):
                    if (root / "locked").exists() or writer.poll() is not None:
                        break
                    time.sleep(0.1)
                self.assertTrue((root / "locked").exists(), "첫 쓰기가 잠금을 얻지 못했습니다.")
                status, output = run("dev", "plan", "-lock-timeout=0s")
                self.assertNotEqual(status, 0, output)
                self.assertIn("Error acquiring the state lock", output)
                status, output = run("prod", "plan", "-lock-timeout=0s")
                self.assertEqual(status, 0, output)
            finally:
                (root / "release").touch()
                output, _ = writer.communicate(timeout=40)
            self.assertEqual(writer.returncode, 0, output)
            first = s3.get_object(**obj)
            data = first["Body"].read()
            self.assertEqual(json.loads(data)["outputs"]["marker"]["value"], "first")
            status, output = run("dev", "apply", "-auto-approve", "-var=marker=second")
            self.assertEqual(status, 0, output)
            second = s3.get_object(**obj)
            self.assertEqual(json.loads(second["Body"].read())["outputs"]["marker"]["value"], "second")
            restored = s3.copy_object(**obj, CopySource=dict(obj, VersionId=first["VersionId"]))
            self.assertEqual(len({first["VersionId"], second["VersionId"], restored["VersionId"]}), 3)
            self.assertEqual(s3.get_object(**obj)["Body"].read(), data)
            self.assertTrue(s3.head_object(**obj, VersionId=second["VersionId"]))
            status, output = run("dev", "plan", "-detailed-exitcode")
            self.assertEqual(status, 0, output)


if __name__ == "__main__":
    unittest.main()
