# Ghost CMS — AWS one-click deployment

Assignment: deploy Ghost with one script, without public SSH; use tunnels for administration.

Terraform creates a dedicated VPC, public subnet, Internet Gateway, route table,
Elastic IP, security group, IAM instance profile and Amazon Linux 2023 EC2 instance.
Docker Compose runs Ghost 5, MySQL 8.0 and Caddy. The default t3.small has 2 GiB RAM;
30 GiB encrypted gp3 root storage holds all persistent volumes.

Only TCP 80 (and 443 when a domain is configured) is allowed inbound. No key pair
or SSH rule exists; bootstrap disables sshd. MySQL has no published port. Ghost
2368 is bound only to host loopback. Outbound internet access permits package
downloads, image pulls and SSM HTTPS connections. IMDSv2 is required with hop
limit 1: application containers do not need instance-role credentials.

## Prerequisites and configuration

Install Terraform >=1.6, AWS CLI v2, Bash and curl locally. For interactive access,
install the [Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html).
Docker is installed automatically on EC2. Use an AWS identity permitted to manage
EC2/VPC/EIP, IAM roles/profiles and pass roles, read public SSM parameters, and
run SSM commands/sessions. Never put AWS credentials in this repository.

Configure credentials with your organization's AWS SSO profile, for example:

```bash
aws configure sso
aws sso login --profile demo
export AWS_PROFILE=demo
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
./deploy.sh
```

Edit the ignored tfvars file or export Terraform variables such as
`TF_VAR_region=eu-west-1`, `TF_VAR_instance_type=t3.small`,
`TF_VAR_disk_size=30`, `TF_VAR_project_name=ghost-demo`, and `TF_VAR_domain`.
Use x86_64 instance types. Environment variables do not override explicit tfvars.
The script creates and automatically applies a saved plan: running it authorizes
billable infrastructure. It polls SSM, cloud-init and container health, then
checks the public blog, denied admin routes and private admin availability via SSM. Failures retain resources for inspection.

The public blog remains available at the printed URL. Caddy denies `/ghost`
and `/ghost/*` with 403, except `/ghost/api/content/*` (public, API-key
authenticated Content API). This blocks owner registration, login, admin assets
and Admin API access publicly. The separate Members API is unchanged.

Ghost also mounts the Content API on its admin origin. Caddy overrides
`Host` and `X-Forwarded-Host` to `localhost:2368` **only** for
`/ghost/api/content/*`. A Host-only override still returns 404 with Ghost 5.130.5.
The route also sets `X-Forwarded-Proto: http` to match that private origin
(HTTPS forwarding did not cause a redirect in local tests). These are upstream
headers, not changes to the visitor's connection or canonical blog URL.
Admin denials run before proxying and do not depend on client Host headers.
The general blog proxy and private admin URL remain unchanged.

For initial owner registration, run `./tunnel.sh`, keep it open and visit
**http://localhost:2368/ghost/**. Create the owner there. Always use that exact
hostname and port for administration, including subsequent logins. Ghost's
`admin__url` points there; the blog's canonical public URL stays unchanged.
The SSM connection encrypts transport to AWS even though the loopback URL is HTTP.
Anyone granted SSM access can reach setup, so restrict IAM access accordingly.

For HTTPS, point a DNS A record at the Elastic IP, then configure the domain.
For an initial domain deployment, arrange DNS while deployment waits (the IP is
available through `terraform -chdir=terraform output -raw public_ip` after apply).
Caddy obtains and renews certificates automatically; DNS must resolve correctly
and ports 80/443 must be reachable. Remove conflicting AAAA records.

## Sessions, tunnels and health

```bash
./connect.sh
./tunnel.sh
```

The tunnel forwards localhost:2368 directly to Ghost, bypassing Caddy.
Admin navigation, assets and API requests use the localhost admin origin.
Public blog previews and content images may intentionally use the public blog URL.
Do not change the local port without also changing Ghost's admin URL.

Inside an SSM session:

```bash
sudo cloud-init status --long
sudo tail -n 100 /var/log/cloud-init-output.log
sudo bash -c 'cd /opt/ghost && docker compose --env-file public.env --env-file secrets.env ps'
sudo ss -lnt
```

Do not print `secrets.env` or run Compose config on the live machine: rendered
configuration contains passwords. Credentials are generated atomically once with
OpenSSL and stored in root-owned mode-600 files under /opt/ghost. Root and Docker
administrators can inspect container credentials. Bootstrap uses a lock and preserves
credentials and named volumes when rerun with `sudo bash /opt/ghost/bootstrap.sh`.

Check ingress with `aws ec2 describe-security-groups --region REGION --group-ids GROUP_ID`;
the group ID is a Terraform output. No rule should permit 22, 3306 or 2368.
From an external machine, verify those ports are closed with
`nmap -Pn -p 22,3306,2368 PUBLIC_IP`. Check the public URL with `curl -fI URL`.

## Persistence, updates and cleanup

Named volumes survive container restarts and ordinary repeated deployments.
Destroying/replacing EC2 deletes its root disk and all application data. Back up
MySQL and Ghost content before destructive changes; no backup system is included.
The AMI is selected on creation and ignored thereafter to avoid automatic replacement.
User Data runs on first boot only: editing bootstrap/Compose/domain is not an
application update mechanism. For an existing host, deliver reviewed updated files
through SSM and rerun bootstrap; do not replace the instance to update the app.

```bash
./destroy.sh
```

Cleanup requires typing DESTROY and Terraform's confirmation. It is never invoked
after a failed deployment. All managed resources including the EIP and root disk
are deleted; manually created backups/snapshots and external DNS records remain.
Keep local Terraform state safe: it is required to manage and destroy resources.
Use an encrypted remote backend with locking for shared work.

EC2, EBS, public IPv4 and internet transfer incur charges; burstable CPU surplus
credits can also cost money. A stopped instance still incurs storage/IP charges.
This is a single-node demonstration, without HA, backups, SMTP, monitoring,
private subnets, session logging or automated patching. Image tags are pinned but
not immutable digests; review releases and security updates before production.
Container health checks mark failures; restart policies restart exited processes,
not merely unhealthy containers.

## Validation and live acceptance

Local checks:

```bash
terraform fmt -check -recursive
terraform -chdir=terraform init -backend=false
terraform -chdir=terraform validate
for script in deploy.sh connect.sh tunnel.sh destroy.sh scripts/*.sh; do
  bash -n "$script" || exit 1
done
shellcheck -x deploy.sh connect.sh tunnel.sh destroy.sh scripts/*.sh
MYSQL_PASSWORD=validation MYSQL_ROOT_PASSWORD=validation PUBLIC_URL=http://localhost docker compose -f docker/compose.yml config --quiet
```

Live acceptance checklist (requires an approved deployment; not performed here):

- [ ] Public blog returns successfully; public admin GET/POST routes return 403.
- [ ] Through the tunnel, create the owner, log out/in, upload and edit a post.
- [ ] Browser Network panel shows admin assets, setup, session and authenticated API requests at localhost:2368 with no public redirects.
- [ ] EC2 appears Online in Systems Manager.
- [ ] ./connect.sh opens a session; ./tunnel.sh forwards port 2368.
- [ ] Security group and external scan confirm 22, 3306 and 2368 are closed.
- [ ] Compose reports healthy Ghost and MySQL.
- [ ] Create a post/upload, restart containers, and verify both persist.
- [ ] Repeat ./deploy.sh; verify no replacement and existing content/owner persist.
- [ ] Reboot and confirm Docker/SSM and the website recover.
- [ ] With backups secured, verify explicit cleanup removes managed resources.

References: [Ghost hosting requirements](https://docs.ghost.org/hosting/),
[Compose readiness ordering](https://docs.docker.com/compose/how-tos/startup-order/),
[Terraform EC2 resource](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/instance),
[AWS sessions and port forwarding](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-sessions-start.html).

## Update the existing eu-west-3 deployment without replacement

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

Finish the browser checklist above. Authentication is intentionally not automated
against a live owner account. Public Content API verification uses the missing-key
JSON 403 response; additionally test with your existing Content API key if integrations
use it. SSM availability alone does not prove a browser login works.

Configuration references: [Ghost admin URL](https://docs.ghost.org/config#admin-url)
and [Caddy matchers](https://caddyserver.com/docs/caddyfile/matchers).
