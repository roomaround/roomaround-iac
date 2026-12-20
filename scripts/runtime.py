# 검증한 설정 버전을 개발 API 또는 일회성 이행 프로세스 하나에만 전달한다.
import base64
import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

RUN = Path("/run")
ROOT = Path("/opt/roomaround")
REGION = "ap-northeast-2"
PATH = "/usr/local/bin:/usr/bin:/bin"
COMPOSE = ["docker", "compose", "-p", "roomaround", "-f", "compose.api.yaml", "-f", "compose.edge.yaml",
           "-f", "compose.tls.yaml"]


def require(condition):
    if not condition:
        raise ValueError("invalid configuration")


def unique(pairs):
    require(len(dict(pairs)) == len(pairs))
    return dict(pairs)


def string(value):
    require(isinstance(value, str) and value and value == value.strip()
            and all(ch.isprintable() for ch in value) and "${" not in value)
    return value


def auth_json(auth):
    clients = auth["clients"]
    require(clients and set(clients) <= {"google-android", "google-ios", "kakao-ios",
                                         "kakao-android", "apple-ios"})
    for value in [*clients.values(), auth["terms-version"], auth["privacy-version"]]:
        string(value)
    for field in ("terms-version", "privacy-version"):
        require(len(auth[field].encode("utf-16-le")) <= 128)
    keys = {"clients", "terms-version", "privacy-version"}
    if "google-presenters" in auth:
        keys.add("google-presenters")
        for platform, ids in auth["google-presenters"].items():
            require(platform in ("android", "ios") and isinstance(ids, list) and ids)
            for value in ids:
                string(value)
    if "apple-ios" in clients:
        keys.add("apple")
        apple = auth["apple"]
        require(set(apple) == {"secrets", "key"} and set(apple["secrets"]) == {"ios"})
        string(apple["secrets"]["ios"])
        require(len(base64.b64decode(apple["key"], validate=True)) == 32)
    require(set(auth) == keys)
    return json.dumps({"roomaround": {"auth": auth}}, separators=(",", ":"))


def aws(*args):
    result = subprocess.run(["aws", *args, "--region", REGION, "--output", "json", "--no-cli-pager"],
                            check=True, capture_output=True, timeout=15)
    return json.loads(result.stdout)


def fetch(scope, account, user, version):
    require(scope in ("api", "migrate") and re.fullmatch("[0-9]{12}", account))
    require(re.fullmatch("[1-9][0-9]*", version))
    arn = aws("sts", "get-caller-identity")["Arn"]
    require(arn.startswith(f"arn:aws:sts::{account}:assumed-role/roomaround-dev-{scope}/"))
    name = f"/roomaround/dev/{scope}/config"
    p = aws("ssm", "get-parameter", "--with-decryption", "--name", f"{name}:{version}")["Parameter"]
    require(p["Type"] == "SecureString" and p["Name"] == name and p["Version"] == int(version))
    data = json.loads(p["Value"], object_pairs_hook=unique)
    require(set(data) == ({"host", "username", "password", "auth"} if scope == "api"
                          else {"host", "username", "password"}))
    require(data["username"] == string(user) and re.fullmatch("[a-z0-9_.-]+", user))
    host = data["host"]
    require(re.fullmatch(r"aws-[0-9]+-ap-northeast-2\.pooler\.supabase\.com", host))
    url = (f"jdbc:postgresql://{host}:5432/postgres?sslmode=verify-full"
           "&sslrootcert=/opt/roomaround/db-ca.crt&currentSchema=roomaround&connectTimeout=10")
    password = string(data["password"])
    if scope == "migrate":
        return {"FLYWAY_URL": url, "FLYWAY_USER": user, "FLYWAY_PASSWORD": password}
    return {"SPRING_DATASOURCE_URL": url, "SPRING_DATASOURCE_USERNAME": user,
            "SPRING_DATASOURCE_PASSWORD": password, "SPRING_PROFILES_ACTIVE": "dev",
            "ROOMAROUND_PROXY_ADDRESS": "172.28.0.2", "SPRING_APPLICATION_JSON": auth_json(data["auth"])}


def restart(values, image, hostname):
    with tempfile.TemporaryDirectory(dir=RUN) as tmp:
        path = Path(tmp, "api.env")
        with open(path, "x", opener=lambda p, flags: os.open(p, flags, 0o600)) as file:
            for key, value in values.items():
                file.write(f"{key}={value}\n")
        result = subprocess.run(["timeout", "-k", "5", "160", *COMPOSE, "up", "-d", "--no-deps", "--force-recreate",
                               "--pull", "never", "--wait", "--wait-timeout", "120", "api"],
                              env={"PATH": PATH, "HOME": "/root", "ROOMAROUND_IMAGE": image,
                                   "ROOMAROUND_HOST": hostname, "ROOMAROUND_ENV_FILE": str(path)}, cwd=ROOT, capture_output=True)
        return result.returncode


def execute(scope, account, user, version, *args):
    if scope == "migrate":
        require(len(args) == 1 and args[0] in ("check", "ready", "migrate"))
        values = fetch(scope, account, user, version)
        if args[0] == "migrate":
            for key, expected in (("APPROVED_TARGET", "V5"), ("RESTORE_POINT", "confirmed"),
                                  ("LEGACY_WRITERS", "stopped")):
                require(os.environ.get(key) == expected)
                values[key] = expected
        subprocess.run([str(ROOT / "scripts/dev_db.sh"), args[0]], check=True, capture_output=True,
                       env={"PATH": PATH, **values}, cwd=ROOT, timeout=600)
        return
    require(scope == "api" and len(args) in (2, 4))
    digest, hostname = args[:2]
    require(len(hostname) <= 253 and re.fullmatch(
        r"([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}", hostname))
    require(re.fullmatch("sha256:[0-9a-f]{64}", digest))
    image = f"{account}.dkr.ecr.{REGION}.amazonaws.com/roomaround-dev-api@{digest}"
    with open(RUN / "roomaround-runtime.lock", "a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        current = fetch(scope, account, user, version)
        previous = fetch(scope, account, args[3], args[2]) if len(args) == 4 else None
        if previous:
            def apple_key(values):
                auth = json.loads(values["SPRING_APPLICATION_JSON"])["roomaround"]["auth"]
                return auth.get("apple", {}).get("key")

            if apple_key(previous):
                require(apple_key(current) == apple_key(previous))
        if restart(current, image, hostname):
            if previous and not restart(previous, image, hostname):
                print("previous configuration restored", file=sys.stderr)
            raise RuntimeError("deployment failed")


if __name__ == "__main__":
    try:
        execute(*sys.argv[1:])
    except Exception:
        sys.exit("runtime configuration failed")
