# claude-platform-as-code

Manage a Claude Platform organization and its Claude Managed Agents with the official
[Anthropic Terraform provider](https://registry.terraform.io/providers/anthropics/anthropic/latest/docs)
(`anthropics/anthropic`, public beta since 2026-12-03, v0.1.0).

Companion repo for the blog post at https://www.hkaanturgut.com/blog/.

> The provider is in beta. Resource types and arguments can change, so this repo pins `~> 0.1.0`
> and commits `.terraform.lock.hcl`.

## What it builds

```
01-org  (org:admin login)                      02-agents  (workspace credential)
┌─────────────────────────────────┐            ┌──────────────────────────────────┐
│ anthropic_workspace  agents-lab │──────────▶ │ anthropic_beta_environment       │
│ anthropic_service_account  ci   │ workspace  │   locked-down egress             │
│ anthropic_workspace_service_acct│    id      │ anthropic_beta_vault             │
│ anthropic_federation_issuer     │            │ anthropic_beta_vault_credential  │
│   GitHub OIDC                   │            │   (optional, write-only token)   │
│ anthropic_federation_rule       │            │ anthropic_beta_agent             │
│   push to main, repo IDs only   │            │   iac-reviewer                   │
│ telemetry / spend limit (opt.)  │            └──────────────────────────────────┘
└─────────────────────────────────┘                          ▲
                                                             │ keyless plan
                     GitHub Actions ── OIDC token ──▶ federation rule ──▶ short-lived token
```

There are two configurations because one apply can't create a workspace and then manage Managed
Agents inside it. The provider authenticates before it plans, and the credential decides the
workspace.

## Requirements

- Terraform 1.11 or later, for write-only arguments
- The [`ant` CLI](https://github.com/anthropics/anthropic-cli): `brew install anthropics/tap/ant`
- A Claude Console **team** organization. An individual org has no Admin API access, and a
  Claude.ai Pro or Max plan alone doesn't include Console access. You don't need Enterprise for
  anything in this repo.

## Run it

```sh
unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN   # these override ant logins silently

# 1. Organization: workspace, CI identity, federation
ant auth login --profile admin --scope org:admin
cd 01-org
cat > terraform.tfvars <<EOF
organization_id            = "<uuid from: ant auth status>"
github_repository_id       = "<gh api repos/OWNER/NAME --jq .id>"
github_repository_owner_id = "<gh api repos/OWNER/NAME --jq .owner.id>"
EOF
terraform init && terraform apply

# 2. Managed Agents in that workspace
ant auth login --profile lab --workspace-id "$(terraform output -raw workspace_id)"
cd ../02-agents
cat > terraform.tfvars <<EOF
organization_id = "<uuid>"
workspace_id    = "<workspace_id output>"
EOF
terraform init && terraform apply
```

## CI (keyless)

`.github/workflows/terraform.yml` runs `fmt` and `validate` on every PR. On a push to `main`, it
exchanges the GitHub OIDC token for a short-lived workspace token and runs `terraform plan` on
`02-agents`. It stores no Anthropic key.

Set these repository **variables** (not secrets; they are IDs):

| Variable | From |
|---|---|
| `ANTHROPIC_ORGANIZATION_ID` | `ant auth status` |
| `ANTHROPIC_WORKSPACE_ID` | `01-org` output `workspace_id` |
| `ANTHROPIC_SERVICE_ACCOUNT_ID` | `01-org` output `service_account_id` |
| `ANTHROPIC_FEDERATION_RULE_ID` | `01-org` output `federation_rule_id` |

The job writes a federation **profile** instead of using the `ANTHROPIC_FEDERATION_*` environment
variables. GitHub tokens carry a `jti` and can be exchanged only once, and plan and apply each
connect.

CI uses local state on an ephemeral runner, so it plans only. Add a remote backend that's
encrypted, versioned and locked before you let it apply.

## What's deployed (evidence)

Applied to a real Claude Console **team** organization on **2026-12-08** with provider `v0.1.0` and
Terraform `1.12.2`. Each resource below is shown three ways: in Terraform state, read back from the
Anthropic API with the `ant` CLI (independent of Terraform), and in the Claude Console.

> User actor IDs are replaced with `user_REDACTED` and the organization UUID with `<org-id>`.
> Resource IDs are kept as captured. Resources created by an admin can't do anything without a
> credential, and the federation rule only accepts tokens from this repo's `main` branch.

### Resources

| # | Terraform address | ID | API read-back | Console |
|---|---|---|---|---|
| 1 | `anthropic_workspace.lab` | `wrkspc_01ST83aYE66JtKRsNeRfQj9q` | [api/ant-workspace.json](docs/evidence/api/ant-workspace.json) | [01-workspaces.png](docs/evidence/console/01-workspaces.png) |
| 2 | `anthropic_service_account.ci` | `svac_01E2Ds89FbCp2SH53Rk9Romi` | [api/ant-service-account.json](docs/evidence/api/ant-service-account.json) | [02-service-account.png](docs/evidence/console/02-service-account.png) |
| 3 | `anthropic_workspace_service_account.ci` | `svac_…` in `wrkspc_…` as `workspace_developer` | [api/ant-workspace-service-accounts.json](docs/evidence/api/ant-workspace-service-accounts.json) | (shown as Rules/Role on 02) |
| 4 | `anthropic_federation_issuer.github` | `fdis_01RbxpDVALc2LQZQ7Eo97SN5` | [api/ant-federation-issuers.json](docs/evidence/api/ant-federation-issuers.json) | [03-federation-issuer.png](docs/evidence/console/03-federation-issuer.png) |
| 5 | `anthropic_federation_rule.deploy` | `fdrl_01H92gRAGmZvG3xHdMumHSAs` | [api/ant-federation-rule.json](docs/evidence/api/ant-federation-rule.json) | [04-federation-rule.png](docs/evidence/console/04-federation-rule.png) |
| 6 | `anthropic_beta_agent.reviewer` | `agent_018nwhB8Ev7KvpyWyX9RSQJN` (v1) | [api/ant-agent.json](docs/evidence/api/ant-agent.json) | [06-agent.png](docs/evidence/console/06-agent.png) |
| 7 | `anthropic_beta_environment.locked` | `env_019zrzDbc1SfbsMG5XyFt2Gj` | [api/ant-environment.json](docs/evidence/api/ant-environment.json) | [07-environment.png](docs/evidence/console/07-environment.png) |
| 8 | `anthropic_beta_vault.tools` | `vlt_011Chp8joNWbLUA7JJyo7KgS` | [api/ant-vault.json](docs/evidence/api/ant-vault.json) | [08-vault.png](docs/evidence/console/08-vault.png) |

Rows 1–5 come from `01-org` with the `org:admin` login. Rows 6–8 come from `02-agents` with a login
bound to the `agents-lab` workspace.

#### Console

![Workspaces: agents-lab with Terraform tags](docs/evidence/console/01-workspaces.png)
![Service account agents-lab-ci, Developer role, 1 rule](docs/evidence/console/02-service-account.png)
![Federation issuer github-actions, JWKS via discovery](docs/evidence/console/03-federation-issuer.png)
![Federation rule agents-lab-deploy targeting agents-lab-ci](docs/evidence/console/04-federation-rule.png)
![Agent iac-reviewer on claude-sonnet-5-5 in agents-lab](docs/evidence/console/06-agent.png)
![Environment locked-down](docs/evidence/console/07-environment.png)
![Credential vault agents-lab tools](docs/evidence/console/08-vault.png)

### Terraform runs

| Run | Result | Evidence |
|---|---|---|
| `01-org` apply | ✅ 5 added, 0 changed, 0 destroyed | [01-org-state-and-outputs.txt](docs/evidence/terraform/01-org-state-and-outputs.txt) |
| `02-agents` apply | ✅ 3 added, 0 changed, 0 destroyed | [02-agents-state-and-outputs.txt](docs/evidence/terraform/02-agents-state-and-outputs.txt) |
| Drift check, both stages | ✅ `plan -detailed-exitcode` exit 0, so the org matches the code | [01-org](docs/evidence/terraform/01-org-drift-check.txt), [02-agents](docs/evidence/terraform/02-agents-drift-check.txt) |
| `02-agents` `plan -destroy` | 🛡️ Blocked at plan time by `deletion_protection` | [02-agents-destroy-blocked.txt](docs/evidence/terraform/02-agents-destroy-blocked.txt) |
| `02-agents` with an org-level login | 🛑 Refused: an org credential can't be combined with `workspace_id` | [02-agents-org-credential-refused.txt](docs/evidence/terraform/02-agents-org-credential-refused.txt) |
| Workspace spend limit | ❌ 403: not enabled for this organization (early access) | [01-org-spend-limit-403.txt](docs/evidence/terraform/01-org-spend-limit-403.txt) |

### Keyless CI

The `plan-agents` job ran on a push to `main` with **no Anthropic secret**. It exchanged its
GitHub OIDC token through `agents-lab-deploy` and planned `02-agents` (3 to add, because the runner
has no state). See [ci/plan-agents-keyless.txt](docs/evidence/ci/plan-agents-keyless.txt).

The Console's *Authentication events* tab logs the exchange as a **Success** at
`Dec 08 05:51:24 EST` (10:51:24Z). That's the same second the job's plan ran:

![Federation authentication event: Success, rule agents-lab-deploy, service account agents-lab-ci](docs/evidence/console/05-federation-auth-event.png)

### Read back from the API, not just from state

A few things the API returned that the config doesn't set:

| Field | Value | Note |
|---|---|---|
| agent `model.effort` | `high` | API default when only `model.id` is set |
| agent `execution_identity.type` | `service_account` | |
| environment `scope` | `organization` | Default scope, even though it was created with a workspace credential |
| workspace `data_residency` | `us` / `unrestricted` / `global` | API defaults |
| issuer `check_jti` | `true` | Replay protection, and the reason CI uses a profile file |
| rule `token_lifetime_seconds` | `900` | Set here; the default is 3600 |

## Things that bit or surprised me

| Finding | Detail |
|---|---|
| `deletion_protection = true` by default | It's on workspaces, agents, environments, vaults, service accounts, issuers and rules. Set `deletion_protection = false`, apply, then destroy. Destroy **archives** most of them. |
| Org credential + `workspace_id` = hard stop | The provider refuses an `org:admin` login when `workspace_id` is set. That's a good guard. |
| Workspace spend limits | 403 `Managing spend limits through the Admin API is not enabled for this organization.` Early access only. |
| State holds plaintext | System prompts, tool schemas, memory content, skill files and MCP URLs all end up in state. Only `_wo` arguments stay out. |
| `_wo` secrets need a version bump | Terraform can't see a write-only value change. Bump `token_wo_version` to rotate. |
| Federation rule match | Pin `repository_id` and `repository_owner_id`, not names. A renamed or recreated repo can't hijack the rule. |

## Tear down

```sh
# both folders: protection off first, then destroy
terraform apply -var deletion_protection=false
terraform destroy -var deletion_protection=false
```

## License

MIT
