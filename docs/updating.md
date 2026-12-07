# Updating an existing deployment without replacement

Do not run Terraform apply for this application update. User Data only initializes
new instances; changing its embedded files can otherwise trigger an EC2 stop/start
without applying the new application configuration. Infrastructure definitions,
volumes, `public.env` and `secrets.env` are unchanged. Keep your existing tfvars/state.
Back up application data first using your normal backup procedure.

From the repository root, the following commands deliver only the updated Compose
file and bootstrap script through SSM (no credentials are included). Bootstrap
validates/reloads the Caddy rules before reconciling the Compose services.
For the Content API routing fix, Compose is unchanged: only Caddy needs its new
routing rules, and healthy application containers are retained. It does not delete volumes or regenerate existing passwords. Expect a brief
application interruption. If it fails, leave the public restriction in place and
inspect the SSM output; do not destroy resources.

```bash
INSTANCE_ID="$(terraform -chdir=terraform output -raw instance_id)"
REGION="$(terraform -chdir=terraform output -raw region)"
test "$REGION" = eu-west-3 || { echo "Unexpected region"; exit 1; }
payload="$(mktemp)"
printf '{"commands":["set -eu; umask 077; cd /opt/ghost; printf %%s %s | base64 -d > compose.yml; printf %%s %s | base64 -d > bootstrap.sh; bash bootstrap.sh"],"executionTimeout":["1800"]}'   "$(base64 -w0 docker/compose.yml)" "$(base64 -w0 scripts/bootstrap.sh)" > "$payload"
COMMAND_ID="$(aws ssm send-command --region "$REGION" --instance-ids "$INSTANCE_ID"   --document-name AWS-RunShellScript --parameters "file://$payload"   --query Command.CommandId --output text)"
rm -f "$payload"
echo "$COMMAND_ID"
# Poll this command until Status is Success (bootstrap can take several minutes):
aws ssm get-command-invocation --region "$REGION" --instance-id "$INSTANCE_ID" --command-id "$COMMAND_ID"
```

These upload commands use GNU base64 (Linux). Do not use `docker compose down -v`.
For future instances, Terraform automatically delivers the same updated files.

After Success:

```bash
./scripts/check-public.sh "$(terraform -chdir=terraform output -raw public_url)"
./tunnel.sh
# In another terminal, with the tunnel running:
curl --fail --max-time 20 -o /dev/null http://localhost:2368/ghost/
curl --fail --max-time 20 http://localhost:2368/ghost/api/admin/authentication/setup/
# No -L: neither response should redirect to the public endpoint.
```

Verify tunnel login and the dashboard in a browser. Authentication is intentionally not automated
against a live owner account. Public Content API verification uses the missing-key
JSON 403 response; additionally test with your existing Content API key if integrations
use it. SSM availability alone does not prove a browser login works.

Configuration references: [Ghost admin URL](https://docs.ghost.org/config#admin-url)
and [Caddy matchers](https://caddyserver.com/docs/caddyfile/matchers).
