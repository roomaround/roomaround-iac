# 승인된 환경과 기존 상태를 대조한 뒤 해당 루트의 Terraform 백엔드만 초기화한다.
import argparse
import json
import os
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
REGION = "ap-northeast-2"


def require(ok, reason):
    if not ok:
        raise SystemExit(reason)


def aws(*args, absent=None):
    result = subprocess.run(
        ["aws", *args, "--region", REGION, "--output", "json", "--no-cli-pager"],
        capture_output=True, text=True, timeout=60,
    )
    if absent and f"({absent})" in result.stderr and result.returncode:
        return None
    require(result.returncode == 0, f"{args[1]} 조회 실패. 자격 증명과 조회 권한을 확인하세요.")
    return json.loads(result.stdout or "{}")


def check_owner(bucket, account):
    owner = ["--bucket", bucket, "--expected-bucket-owner", account]
    require(aws("s3api", "get-bucket-location", *owner)["LocationConstraint"] == REGION,
            "서울 리전 버킷이 아닙니다.")
    return owner


def check_remote(bucket, account, key, existing):
    owner = check_owner(bucket, account)
    require(aws("s3api", "get-bucket-versioning", *owner).get("Status") == "Enabled",
            "버킷 버전 관리가 필요합니다.")
    if not existing:
        history = aws("s3api", "list-object-versions", *owner, "--prefix", key,
                      "--max-keys", "1", "--no-paginate")
        require(not history.get("Versions") and not history.get("DeleteMarkers"),
                "상태 또는 잠금 이력이 있습니다. 원본과 이전 여부를 먼저 확인하세요.")
        return
    current = aws("s3api", "head-object", *owner, "--key", key, absent="404")
    require(current and current.get("ContentLength", 0) > 0,
            "현재 상태가 없거나 비어 있습니다. 버전 복구 여부를 확인하세요.")
    require(aws("s3api", "head-object", *owner, "--key", key + ".tflock", absent="404") is None,
            "활성 잠금이 있습니다. 실행 중인 작업을 확인하세요.")


def check_local(path, bucket, account, role, existing):
    if existing:
        require(path.is_file(), "기존 부트스트랩 상태와 백업을 확인하세요.")
        state = json.loads(path.read_text())
        resources = state["resources"]
        owners = [i["attributes"]["account_id"] for r in resources
                  if r["type"] == "aws_caller_identity" for i in r["instances"]]
        buckets = [i["attributes"] for r in resources if r["type"] == "aws_s3_bucket"
                   and r["name"] == "state" for i in r["instances"]]
        require(owners == [account] and len(buckets) == 1 and buckets[0]["bucket"] == bucket
                and buckets[0]["region"] == REGION, "부트스트랩 계정과 버킷, 리전을 확인하세요.")
        check_owner(bucket, account)
    else:
        require(not list(path.parent.glob(path.name + "*")), "기존 상태 또는 백업을 확인하세요.")
        require(aws("s3api", "head-bucket", "--bucket", bucket, absent="404") is None,
                "이미 존재하는 버킷입니다. 소유권과 백업을 확인하세요.")
        require(aws("iam", "get-role-policy", "--role-name", role,
                    "--policy-name", "roomaround-state", absent="NoSuchEntity") is None,
                "기존 상태 접근 정책이 있습니다. 관리 주체를 확인하세요.")


def check_cache(base, kind, expected):
    cache = base / "data/terraform.tfstate"
    if cache.exists():
        backend = json.loads(cache.read_text()).get("backend") or {}
        config = backend.get("config") or {}
        require(backend.get("type") == kind and all(config.get(k) == v for k, v in expected.items()),
                "이전 초기화 대상이 다릅니다. 소유자와 이전 여부를 먼저 확인하세요.")


def initialize(target, existing):
    env = os.environ
    stage = env.get("TF_VAR_environment", "")
    account = env.get("TF_VAR_aws_account_id", "")
    suffix = env.get("TF_VAR_bucket_suffix", "")
    require(stage in ("dev", "prod") and re.fullmatch("[0-9]{12}", account) and
            re.fullmatch("[a-z0-9]{12,24}", suffix), "환경, 계정, 버킷 구분자를 확인하세요.")
    require(env.get("AWS_PROFILE") and env.get("AWS_REGION") == REGION and
            env.get("AWS_DEFAULT_REGION", REGION) == env.get("TF_VAR_aws_region", REGION) == REGION,
            "전용 프로필과 서울 리전을 명시하세요.")
    require(env.get("TF_WORKSPACE") == "default" and not any(
        k.startswith(("TF_CLI_ARGS", "AWS_ENDPOINT_URL")) for k in env),
        "기본 작업 공간을 사용하고 추가 인수와 엔드포인트 재정의를 제거하세요.")
    base = Path.home() / ".local/state/roomaround" / stage / target
    require(env.get("TF_DATA_DIR") == str(base / "data"), "환경별 TF_DATA_DIR을 확인하세요.")
    root = ROOT / "bootstrap" if target == "bootstrap" else ROOT
    require(not any(root.glob("*.tfstate*")) and not (root / ".terraform/terraform.tfstate").exists(),
            "기본 경로에 기존 상태나 초기화 기록이 있습니다. 이전 여부를 먼저 확인하세요.")
    require(not any(root.glob("terraform.tfvars*")) and not any(root.glob("*.auto.tfvars*")),
            "환경 입력보다 우선하는 자동 변수 파일을 분리하세요.")
    prefix = f"roomaround-{stage}"
    bucket = f"{prefix}-tfstate-{suffix}"
    role = prefix + ("-bootstrap" if target == "bootstrap" else "-terraform")
    caller = aws("sts", "get-caller-identity")
    require(caller["Account"] == account and caller["Arn"].startswith(
        f"arn:aws:sts::{account}:assumed-role/{role}/"), "승인된 계정과 전용 역할이 필요합니다.")
    if target == "bootstrap":
        path = base / "terraform.tfstate"
        check_cache(base, "local", {"path": str(path)})
        check_local(path, bucket, account, prefix + "-terraform", existing)
        config = [f"path={path}"]
    else:
        key = f"{stage}/terraform.tfstate"
        check_cache(base, "s3", {"bucket": bucket, "key": key, "region": REGION,
                                 "allowed_account_ids": [account]})
        check_remote(bucket, account, key, existing)
        config = [f"bucket={bucket}", f"key={key}", f'allowed_account_ids=["{account}"]']
    base.mkdir(mode=0o700, parents=True, exist_ok=True)
    subprocess.run(["terraform", "init", "-reconfigure", "-input=false", "-lockfile=readonly",
                    *["-backend-config=" + c for c in config]], cwd=root, check=True)


if __name__ == "__main__":
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("target", choices=("bootstrap", "app"))
    parser.add_argument("mode", choices=("new", "existing"))
    args = parser.parse_args()
    initialize(args.target, args.mode == "existing")
