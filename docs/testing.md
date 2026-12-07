# Testing record — December 7, 2026

These results were supplied by the repository owner from actual AWS testing.
Submission preparation reran local validation only; it did not modify AWS resources.
Some manual checks occurred on the initial deployment before the final clean
deployment. All test infrastructure has been destroyed.

## Static validation

- Terraform formatting checked; initialization successful; validation passed.
- Bash syntax validation passed for all scripts.
- ShellCheck passed with exit code 0.
- Docker Compose configuration validation passed with dummy environment values.
- Pinned Docker image availability verified.

## AWS deployment

Region: **eu-west-3**. Amazon Linux 2023 on **t3.small**, with an encrypted
**30 GiB gp3 root volume**.

Initial deployment created 12 Terraform-managed AWS resources. Docker, MySQL,
Ghost and Caddy were automatically configured and started; MySQL and Ghost
reported healthy status. The public blog returned HTTP 200. No manual server
configuration was required for a clean deployment of the final version.

## Security and SSM

External checks in HTTP demo mode:

| TCP port | Result |
| --- | --- |
| 22 | Inaccessible |
| 80 | Accessible |
| 443 | Inaccessible |
| 3306 | Inaccessible |
| 2368 | Inaccessible |

The Security Group allowed public inbound TCP 80 only. The SSH daemon was
inactive and disabled; SSM Agent and Docker were active. MySQL was not exposed
publicly. Ghost was bound to `127.0.0.1:2368` on the host.

- `./connect.sh` successfully opened an SSM shell.
- `./tunnel.sh` successfully established port forwarding.
- `http://localhost:2368/ghost/` and the Admin setup API returned HTTP 200.
- An administrator account was created through the tunnel.
- The Admin dashboard opened successfully in a browser.

## Public routes

| Endpoint | Result |
| --- | --- |
| Ghost homepage | HTTP 200 |
| Ghost Admin | HTTP 403 |
| Ghost Admin API | HTTP 403 |
| Content API without an API key | HTTP 403, JSON `NoPermissionError` |

Automated public checks, including the implemented bypass-attempt checks, passed:

```bash
bash scripts/check-public.sh "$PUBLIC_URL"
```

```text
Public blog and admin restrictions verified.
Exit code: 0
```

## Data persistence

A test record was created in a separate MySQL test database. Compose containers
were stopped and removed **without deleting named volumes**, then started again.
The record remained available and Ghost remained publicly accessible.

This verifies MySQL volume persistence across container recreation, not
persistence after EC2 replacement or infrastructure destruction. It does not
constitute a Ghost article creation/publication test.

## Infrastructure lifecycle

The complete sequence was successfully tested:

1. Initial AWS deployment.
2. Security and connectivity verification.
3. Infrastructure destruction.
4. Clean deployment of the final version from scratch.
5. Repeated deployment without infrastructure changes.
6. Final infrastructure destruction.

Clean deployment:

```text
Apply complete! Resources: 12 added, 0 changed, 0 destroyed.
```

Repeated deployment:

```text
No changes. Your infrastructure matches the configuration.

Apply complete! Resources: 0 added, 0 changed, 0 destroyed.
```

The EC2 instance ID and public IP remained unchanged during repeated deployment.

Destruction:

```text
Destroy complete! Resources: 12 destroyed.
```

After the initial destruction, Terraform state was empty and outputs were absent.
The final deployment was also successfully destroyed.

## Limitations

- Public blog testing used HTTP demo mode; HTTPS with a custom domain was not tested.
- Ghost article creation and publication were not tested.
- Content API access with a valid API key was not tested.
- Persistence testing did not cover EC2 replacement or infrastructure destruction.
- Some manual checks predated the final clean deployment.
- No AWS infrastructure remains running from these tests.
