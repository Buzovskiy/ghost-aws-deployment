#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
export AWS_PAGER=""
export AWS_CLI_CONNECT_TIMEOUT=10
export AWS_CLI_READ_TIMEOUT=30
require() { command -v "$1" >/dev/null || { echo "Required command missing: $1" >&2; exit 1; }; }
require terraform
require aws
tf() { terraform -chdir="$ROOT/terraform" "$@"; }
outputs() {
  INSTANCE_ID="$(tf output -raw instance_id)"
  REGION="$(tf output -raw region)"
  URL="$(tf output -raw public_url)"
}
