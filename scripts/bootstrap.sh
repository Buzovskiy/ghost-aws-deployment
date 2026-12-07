#!/bin/bash
set -euo pipefail
umask 077
cd /opt/ghost
exec 9>/opt/ghost/bootstrap.lock
flock -n 9 || exit 1
rm -f ready
# EIP association and DNS connectivity can lag instance startup.
for attempt in {1..30}; do
  printf 'Installing Docker and OpenSSL (attempt %s/30)\n' "$attempt" >&2
  dnf install -y docker openssl && break
  sleep 10
done
rpm -q docker openssl >/dev/null
mkdir -p /usr/local/lib/docker/cli-plugins
curl --fail --location --retry 5 --connect-timeout 10 --max-time 180 \
  https://github.com/docker/compose/releases/download/v2.40.3/docker-compose-linux-x86_64 \
  -o /usr/local/lib/docker/cli-plugins/docker-compose
chmod 755 /usr/local/lib/docker/cli-plugins/docker-compose
systemctl enable --now docker
rpm -q amazon-ssm-agent >/dev/null || dnf install -y amazon-ssm-agent
systemctl enable --now amazon-ssm-agent
systemctl disable --now sshd.service || true
if [[ ! -f secrets.env ]]; then
  {
    printf 'MYSQL_ROOT_PASSWORD=%s\n' "$(openssl rand -hex 32)"
    printf 'MYSQL_PASSWORD=%s\n' "$(openssl rand -hex 32)"
  } > secrets.env.tmp
  mv secrets.env.tmp secrets.env
fi
chmod 600 secrets.env public.env
# public.env contains only validated Terraform-generated values.
# shellcheck source=/dev/null
source public.env
# Write in place so an existing bind mount sees the updated file.
{
  printf '%s {\n' "$SITE_ADDRESS"
  cat <<'CADDY'
  @admin {
    path /ghost /ghost/*
    not path /ghost/api/content/*
  }
  respond @admin "Ghost Admin requires the SSM tunnel." 403
  # Ghost mounts Content API on the admin origin. Override only this route.
  reverse_proxy /ghost/api/content/* ghost:2368 {
    header_up Host localhost:2368
    header_up X-Forwarded-Host localhost:2368
    header_up X-Forwarded-Proto http
  }
  reverse_proxy ghost:2368
}
CADDY
} > Caddyfile
# Validate before starting/reloading the public proxy.
docker compose --env-file public.env --env-file secrets.env run --rm --no-deps proxy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
# Apply the restriction before restarting Ghost on an existing installation.
if docker compose --env-file public.env --env-file secrets.env ps --status running --services | grep -qx proxy; then
  docker compose --env-file public.env --env-file secrets.env exec -T proxy caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile
fi
docker compose --env-file public.env --env-file secrets.env up -d --wait --wait-timeout 900
touch ready
