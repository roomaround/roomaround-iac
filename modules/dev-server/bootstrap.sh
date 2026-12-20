#!/bin/bash
# 고정 IP가 연결된 뒤 Docker와 검증한 ARM64 Compose 플러그인을 설치한다.
set -euo pipefail
systemctl enable --now amazon-ssm-agent
install -d -m 0755 /usr/local/lib/docker/cli-plugins
plugin=/usr/local/lib/docker/cli-plugins/docker-compose
temp=$(mktemp)
trap 'rm -f "$temp"' EXIT
curl --proto '=https' --proto-redir '=https' -fsSL --connect-timeout 10 --max-time 90 \
  --retry 20 --retry-delay 10 --retry-all-errors \
  https://github.com/docker/compose/releases/download/v5.8.1/docker-compose-linux-aarch64 -o "$temp"
echo "e169103deb35aa6633a78eca0a2a0658275d573dd689a33c839c71badfa00cce  $temp" | sha256sum -c -
dnf -y install docker
install -m 0755 "$temp" "$plugin"
systemctl enable --now docker
docker compose version
docker info >/dev/null
