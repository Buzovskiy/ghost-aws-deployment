#!/usr/bin/env bash
set -euo pipefail
source "$(dirname "$0")/scripts/common.sh"
echo "WARNING: destroys AWS resources and all Ghost/MySQL data on the instance."
read -r -p 'Type DESTROY to continue: ' confirmation
[[ "$confirmation" == DESTROY ]] || { echo "Cancelled."; exit 1; }
tf init -input=false
tf destroy
