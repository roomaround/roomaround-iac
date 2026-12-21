# 합성 Docker 상태와 요청으로 장애, 복구, 허용 목록과 전송 경계를 확인한다.
import json
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import uuid

import signals

DIGEST = "sha256:" + "a" * 64
IMAGE = "0" * 12 + ".dkr.ecr.ap-northeast-2.amazonaws.com/roomaround-dev-api@" + DIGEST


class Signals(unittest.TestCase):
    def test_failure_and_recovery(self):
        for health, edge, expected in [("unhealthy", "true", 1), ("healthy", "false", 1), ("healthy", "true", 0)]:
            state = f"true {health} {IMAGE} 2026-12-20T00:00:00.000000123Z"
            with patch("signals.docker", side_effect=[state, edge]):
                failed, digest, _ = signals.container()
                self.assertEqual(expected, failed)
                self.assertEqual(DIGEST, digest)
        with patch("signals.docker", return_value=""):
            self.assertEqual((1, None, None), signals.container())

    def test_no_version_for_unserved_request(self):
        state = f"false unhealthy {IMAGE} 2026-12-20T00:00:00Z"
        with patch("signals.docker", side_effect=[state, "true"]):
            self.assertEqual((1, None, None), signals.container())
        for status, duration in [(502, 0), (404, 0), (200, 10)]:
            line = json.dumps(dict(ts=94, duration=duration, status=status, request_id=str(uuid.uuid4())))
            event = signals.events(line, 120, DIGEST, 90, 1)[0]
            self.assertIsNone(json.loads(event["message"])["image"])

    def test_log_failure(self):
        with patch("signals.metrics", return_value={}), patch("signals.send") as send, \
                patch("signals.docker", return_value=None), self.assertRaises(RuntimeError):
            signals.collect()
        send.assert_called_once()

    def test_allowlist(self):
        rid = str(uuid.uuid4())
        record = dict(ts=94, duration=0.2, request_id=rid, status=503, email="SYNTHETIC", token="SYNTHETIC",
                      request={"uri": "SYNTHETIC"}, message="SYNTHETIC")
        lines = [record, dict(record, ts=75), dict(record, ts=0), dict(record, request_id="SYNTHETIC"),
                 dict(record, status="SYNTHETIC")]
        events = signals.events("broken\n" + "\n".join(map(json.dumps, lines)), 120, DIGEST, 90, 1)
        self.assertEqual(3, len(events))
        self.assertNotIn("SYNTHETIC", json.dumps(events))
        self.assertIsNone(json.loads(events[0]["message"])["image"])
        self.assertEqual({"request_id": rid, "status": 503, "image": DIGEST}, json.loads(events[1]["message"]))

    @patch("signals.Path.read_text", return_value="MemAvailable:  131072 kB")
    @patch("signals.shutil.disk_usage", return_value=SimpleNamespace(free=15, total=100))
    @patch("signals.docker", return_value="")
    @patch("signals.subprocess.run")
    def test_send(self, run, *_):
        signals.collect()
        metrics, logs = run.call_args_list
        self.assertEqual(["aws", "--region", "ap-northeast-2", "--no-cli-pager",
                          "cloudwatch", "put-metric-data", "--namespace", "Roomaround/Dev",
                          "--metric-data", "file:///dev/stdin"], metrics.args[0])
        self.assertEqual({"MemoryAvailableMiB": 128, "DiskUsedPercent": 85, "ContainerFailed": 1},
                         {m["MetricName"]: m["Value"] for m in json.loads(metrics.kwargs["input"])})
        self.assertEqual(["aws", "--region", "ap-northeast-2", "--no-cli-pager",
                          "logs", "put-log-events", "--log-group-name", "/roomaround/dev/events",
                          "--log-stream-name", "api", "--log-events", "file:///dev/stdin"], logs.args[0])
        for call in (metrics, logs):
            self.assertTrue(call.kwargs["check"])
            self.assertEqual(15, call.kwargs["timeout"])


if __name__ == "__main__":
    unittest.main()
