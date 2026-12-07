#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/scripts/common.sh"
require session-manager-plugin
outputs
exec aws ssm start-session --region "$REGION" --target "$INSTANCE_ID"
