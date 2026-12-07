#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/scripts/common.sh"
trap 'echo "Deployment failed at line $LINENO. Resources are retained; inspect cloud-init logs via SSM." >&2' ERR
require curl
aws sts get-caller-identity >/dev/null
tf init -input=false
tf validate
plan="$(mktemp)"
trap 'rm -f "$plan"' EXIT
tf plan -input=false -out="$plan"
tf apply -input=false "$plan"
outputs
echo "Waiting for SSM: $INSTANCE_ID ($REGION)"
deadline=$((SECONDS + 900))
until [[ "$(aws ssm describe-instance-information --region "$REGION" --filters "Key=InstanceIds,Values=$INSTANCE_ID" --query 'InstanceInformationList[0].PingStatus' --output text)" == Online ]]; do
  (( SECONDS < deadline )) || { echo "SSM registration timed out" >&2; exit 1; }
  sleep 10
done
# Expand curl substitutions on the instance, not on the deployment machine.
# shellcheck disable=SC2016
command_id="$(aws ssm send-command --region "$REGION" --instance-ids "$INSTANCE_ID" --document-name AWS-RunShellScript --parameters '{"commands":["timeout 1200 cloud-init status --wait >/dev/null && test -f /opt/ghost/ready && cd /opt/ghost && docker compose --env-file public.env --env-file secrets.env up -d --wait --wait-timeout 120 && test $(curl -sS -o /dev/null -w %{http_code} --max-time 20 http://localhost:2368/ghost/) = 200 && test $(curl -sS -o /dev/null -w %{http_code} --max-time 20 http://localhost:2368/ghost/api/admin/authentication/setup/) = 200"],"executionTimeout":["1350"]}' --query 'Command.CommandId' --output text)"
deadline=$((SECONDS + 1400))
while :; do
  status="$(aws ssm get-command-invocation --region "$REGION" --command-id "$command_id" --instance-id "$INSTANCE_ID" --query Status --output text 2>/dev/null || true)"
  case "$status" in
    Success) break ;;
    Failed|Cancelled|TimedOut) echo "Bootstrap failed: SSM command $command_id ($status)" >&2; exit 1 ;;
  esac
  (( SECONDS < deadline )) || { echo "Bootstrap timed out: $command_id" >&2; exit 1; }
  sleep 10
done
curl --fail --location --retry 12 --retry-all-errors --retry-delay 10 --connect-timeout 10 --max-time 20 "$URL/" >/dev/null
bash "$ROOT/scripts/check-public.sh" "$URL"
printf 'Instance: %s\nRegion: %s\nGhost: %s\nSetup/admin (open ./tunnel.sh first): http://localhost:2368/ghost/\n' "$INSTANCE_ID" "$REGION" "$URL"
printf 'Session: aws ssm start-session --region %s --target %s\n' "$REGION" "$INSTANCE_ID"
printf 'Tunnel: aws ssm start-session --region %s --target %s --document-name AWS-StartPortForwardingSession --parameters '\''{"portNumber":["2368"],"localPortNumber":["2368"]}'\''\n' "$REGION" "$INSTANCE_ID"
