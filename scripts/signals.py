# 호스트에서 한 분의 상태와 허용된 요청 메타데이터만 서울 CloudWatch에 보낸다.
import datetime
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time
import uuid


def docker(*args):
    try:
        return subprocess.run(["docker", *args], capture_output=True, text=True,
                              timeout=5, check=True).stdout.strip()
    except (subprocess.SubprocessError, OSError):
        return None


def container():
    status = (docker("inspect", "--format",
                    "{{.State.Running}} {{.State.Health.Status}} {{.Config.Image}} {{.State.StartedAt}}",
                    "roomaround-api-1") or "").split()
    edge = docker("inspect", "--format", "{{.State.Running}}", "roomaround-caddy-1")
    if len(status) != 4:
        return 1, None, None
    running, health, image, started = status
    match = re.fullmatch(r"[0-9]{12}\.dkr\.ecr\.ap-northeast-2\.amazonaws\.com/"
                         r"roomaround-dev-api@(sha256:[0-9a-f]{64})", image)
    if not match or running != "true":
        return 1, None, None
    since = datetime.datetime.fromisoformat(started.split(".")[0].rstrip("Z") + "+00:00")
    failed = edge != "true" or health != "healthy"
    return int(failed), match[1], since.timestamp() + 1


def metrics(failed):
    available = next(line.split()[1] for line in Path("/proc/meminfo").read_text().splitlines()
                     if line.startswith("MemAvailable:"))
    disk = shutil.disk_usage("/")
    return {"MemoryAvailableMiB": int(available) / 1024, "DiskUsedPercent": 100 * (1 - disk.free / disk.total),
            "ContainerFailed": failed}


def events(lines, end, digest, started, failed):
    result = []
    for line in lines.splitlines():
        try:
            record = json.loads(line)
            rid = str(uuid.UUID(record["request_id"]))
            ts, status = record["ts"], record["status"]
            began = ts - record["duration"]
            if not (end - 60 <= ts < end and type(status) is int and 100 <= status <= 599):
                continue
        except (ValueError, TypeError, AttributeError, KeyError):
            continue
        attributable = started and began >= started and status not in (404, 421, 502, 504)
        event = {"request_id": rid, "status": status, "image": digest if attributable else None}
        result.append({"timestamp": int(ts * 1000), "message": json.dumps(event)})
    result.append({"timestamp": end * 1000, "message": json.dumps({"image": digest, "failed": failed})})
    return sorted(result, key=lambda item: item["timestamp"])


def send(data, *args):
    subprocess.run(["aws", "--region", "ap-northeast-2", "--no-cli-pager", *args, "file:///dev/stdin"],
                   input=json.dumps(data), capture_output=True, text=True, timeout=15, check=True)


def collect():
    end = int(time.time()) // 60 * 60
    failed, digest, started = container()
    send([{"MetricName": key, "Value": value} for key, value in metrics(failed).items()],
         "cloudwatch", "put-metric-data", "--namespace", "Roomaround/Dev", "--metric-data")
    lines = docker("logs", "--tail", "200", "--since", str(end - 60), "--until", str(end), "roomaround-caddy-1")
    if lines is None:
        raise RuntimeError("proxy logs unavailable")
    send(events(lines, end, digest, started, failed), "logs", "put-log-events",
         "--log-group-name", "/roomaround/dev/events", "--log-stream-name", "api", "--log-events")


if __name__ == "__main__":
    try:
        collect()
    except Exception:
        sys.exit("signal collection failed")
