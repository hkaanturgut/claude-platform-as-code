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
