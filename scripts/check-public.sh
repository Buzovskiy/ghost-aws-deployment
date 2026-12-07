#!/usr/bin/env bash
set -euo pipefail
url="${1:?Usage: check-public.sh PUBLIC_URL}"
curl --fail --location --connect-timeout 10 --max-time 30 "$url/" >/dev/null
for path in /ghost /ghost/ /ghost/assets/ghost.js /ghost/api/admin/site/ /ghost/api/admin/authentication/setup/ /ghost/api/admin/session/; do
  for method in GET POST; do
    code="$(curl --silent --show-error --path-as-is --request "$method" --output /dev/null --write-out '%{http_code}' --connect-timeout 10 --max-time 20 "$url$path")"
    [[ "$code" == 403 ]] || { echo "Expected public $method $path to return 403; got $code" >&2; exit 1; }
  done
done
# Ghost 5 returns a JSON 403 for a missing Content API key; distinguish it
# from our plain-text Caddy denial.
body="$(mktemp)"
trap 'rm -f "$body"' EXIT
code="$(curl --silent --show-error --output "$body" --write-out '%{http_code}' --connect-timeout 10 --max-time 20 "$url/ghost/api/content/posts/")"
if [[ "$code" != 403 ]] || ! grep -q '"type":"NoPermissionError"' "$body"; then
  echo "Expected Ghost Content API missing-key JSON response; got $code" >&2
  exit 1
fi
echo "Public blog and admin restrictions verified."
