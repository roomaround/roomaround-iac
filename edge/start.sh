#!/bin/sh
# 승인된 단일 ASCII 호스트명만 Caddy 설정에 삽입한다.
set -eu
case "$ROOMAROUND_HOST" in
  ''|*[!a-z0-9.-]*) exit 2 ;;
esac
test "${#ROOMAROUND_HOST}" -le 253
printf '%s\n' "$ROOMAROUND_HOST" | grep -Eq '^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$'
exec caddy run --config /etc/caddy/Caddyfile --adapter caddyfile
