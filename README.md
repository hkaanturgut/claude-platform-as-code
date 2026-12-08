# claude-platform-as-code

An end-to-end, enterprise-style setup for a **Claude Platform** organization and its
**Claude Managed Agents**, managed with the official
[Anthropic Terraform provider](https://registry.terraform.io/providers/anthropics/anthropic/latest/docs)
(`anthropics/anthropic`, public beta since 2026-12-03, v0.1.0).

- Every change goes through a pull request.
- **GitHub Actions applies the changes.** No laptop runs `apply`, and no long-lived key is stored anywhere.
- Terraform state is in **Azure Blob Storage**, reached through Entra ID and OIDC.
- Claude Platform credentials come from **Workload Identity Federation**: a short-lived token for each job.

Companion repo for the blog post at https://www.hkaanturgut.com/blog/.

> The provider is in beta. Resource types and arguments can change, so this repo pins `~> 0.1.0`
> and commits `.terraform.lock.hcl`.

## Architecture

![Architecture: GitHub Actions applies Terraform to the Claude Platform org and workspace, with state in Azure Blob](docs/diagrams/architecture.png)

### Delivery flow

![Delivery flow: PR validation, then agents plan → approve → apply and org approve → apply](docs/diagrams/pipeline.png)

Both diagrams are code: [`docs/diagrams/architecture.py`](docs/diagrams/architecture.py). The
GitHub, Terraform, Azure and Entra icons are official. Anthropic and Claude marks come from
[Simple Icons](https://simpleicons.org). The Claude resource tiles were drawn for this repo because
Anthropic doesn't publish service icons.

## What it deploys

| Layer | Terraform resource | What it is | Console |
|---|---|---|---|
| Org | `anthropic_workspace.lab` | `agents-lab` workspace, the blast-radius boundary | Settings → Workspaces |
| Org | `anthropic_service_account.ci` + `anthropic_workspace_service_account.ci` | Identity the agents pipeline acts as (`workspace_developer`) | Keys → Service accounts |
| Org | `anthropic_service_account.org_ci` | Identity the org pipeline acts as (org role `admin`) | Keys → Service accounts |
| Org | `anthropic_federation_issuer.github` | Trusts GitHub's OIDC issuer | Keys → Workload identity → Issuers |
| Org | `anthropic_federation_rule.deploy` | GitHub `push` to `main` in this repo → `agents-lab-ci`, `workspace:developer`, 15-min tokens | … → Rules |
| Org | *Console-only* `agents-lab-org-apply` | GitHub `org-admin` environment → `agents-lab-org-ci`, `org:admin`, 10-min tokens. The API can't create `org:admin` rules | … → Rules |
| Agents | `anthropic_beta_agent.reviewer` | `iac-reviewer` on `claude-sonnet-5-5`, built-in toolset with web search and web fetch off | Agents → Agents |
| Agents | `anthropic_skill.plan_risk` | Custom skill `tf-plan-risk` built from [`02-agents/skills/`](02-agents/skills/tf-plan-risk/SKILL.md) | Agent → Skills |
| Agents | `anthropic_beta_memory_store.playbook` + 2 × `anthropic_beta_memory` | `iac-playbook`, seeded with conventions and lessons. The agent appends to it, and Terraform ignores later content drift | Agents → Memory |
| Agents | MCP servers on the agent | Microsoft Learn (public, `always_allow`). GitHub MCP is optional (read tools `always_allow`, the rest `always_ask`) | Agent → Tools |
| Agents | `anthropic_beta_vault` + `anthropic_beta_vault_credential.github` | Vault for MCP credentials. The GitHub token is **write-only**, so it never appears in state or plan | Agents → Credential vaults |
| Agents | `anthropic_beta_environment.locked` | Cloud sandbox: no package registries, no hosts, only the agent's MCP servers | Agents → Environments |
| Agents | `anthropic_beta_deployment.weekly_review` | Runs every Monday at 09:00 America/Toronto with the vault and memory store mounted, capped at **$0.50 list cost per session** | Agents → Deployments |

Not covered, because they need **Claude Enterprise**: RBAC groups, plugin marketplaces and Claude
Tag. Webhooks and telemetry destinations are next on the list (see [Roadmap](#roadmap)).

## How the pipeline gets its credentials

| Job | GitHub environment | Azure (state) | Claude Platform | Approval |
|---|---|---|---|---|
| `ci.yml` validate | none | none | none | none |
| `agents.yml` plan | `plan` | Entra federated credential | rule `agents-lab-deploy` → `workspace:developer` | none |
| `agents.yml` apply | `production` | Entra federated credential | rule `agents-lab-deploy` → `workspace:developer` | required reviewer* |
| `org.yml` plan + apply | `org-admin` | Entra federated credential | Console rule `agents-lab-org-apply` → `org:admin` | required reviewer* |

\* Required reviewers on GitHub environments need a public repo or a paid plan. They're configured
once this repo is public. Until then, the environments are limited to `main` by branch policy.

Each job requests a GitHub OIDC token twice: once with audience `api://AzureADTokenExchange` for
the state backend (`ARM_USE_OIDC=true`), and once with audience `https://api.anthropic.com` for the
Claude Platform. The second one goes through
[`.github/actions/anthropic-federation`](.github/actions/anthropic-federation/action.yml), which
writes a federation **profile** rather than setting the `ANTHROPIC_FEDERATION_*` variables. GitHub
tokens carry a `jti` and can be exchanged only once, and `plan` and `apply` each connect.

> **GitHub's OIDC subject now embeds IDs:**
> `repo:hkaanturgut@113396342/claude-platform-as-code@1488317344:environment:plan`.
> A subject written as `repo:owner/name:…` doesn't match, in Entra or in a Claude federation
> rule. Matching on IDs is safer anyway, because a renamed or re-created repo can't reuse them.

## Bootstrap (once, by an org admin)

Every enterprise pipeline has a chicken-and-egg step. These are the only actions that ran outside
CI:

1. **Azure state backend and GitHub identity:**
   `SUBSCRIPTION_ID=… GITHUB_REPO=owner/name ./bootstrap/azure-state.sh` creates a ZRS storage
   account with versioning and 30-day soft delete, with shared keys and public access disabled. It
   also creates an Entra app with one federated credential per GitHub environment and **Storage Blob
   Data Contributor on the `tfstate` container only**.
2. **First `01-org` apply at a terminal:** `ant auth login --profile admin --scope org:admin`, then
   `terraform apply`. This creates the workspace, both service accounts, the issuer and the
   workspace rule.
3. **`org:admin` rule in the Console:** Keys → Workload identity → Rules → New rule, with subject
   `repo:<owner>@<owner_id>/<repo>@<repo_id>:environment:org-admin`, claims `repository_id`,
   `repository_owner_id` and `ref=refs/heads/main`, target `agents-lab-org-ci`, scope `org:admin`.
   The API refuses to create rules with `org:admin`.
4. **GitHub:** environments `plan`, `production` and `org-admin`, plus these repository
   **variables** (none of them are secrets):

   | Variable | Value from |
   |---|---|
   | `ARM_CLIENT_ID`, `ARM_TENANT_ID`, `ARM_SUBSCRIPTION_ID` | bootstrap script output |
   | `ANTHROPIC_ORGANIZATION_ID` | `ant auth status` |
   | `ANTHROPIC_WORKSPACE_ID`, `ANTHROPIC_SERVICE_ACCOUNT_ID`, `ANTHROPIC_FEDERATION_RULE_ID` | `01-org` outputs |
   | `ANTHROPIC_ORG_SERVICE_ACCOUNT_ID` | `01-org` output `org_ci_service_account_id` |
   | `ANTHROPIC_ORG_FEDERATION_RULE_ID` | the Console rule's ID |
   | `GH_MCP_TOKEN_VERSION` | `0` = no GitHub MCP. Set it to `1` and add secret `GH_MCP_TOKEN` (fine-grained, read-only) to enable it |

From then on, every change is a pull request.

## Evidence

Everything below was captured on **2026-12-08** from the live organization. User actor IDs are
replaced with `user_REDACTED` and the org UUID with `<org-id>`.

### Applied by GitHub Actions

| Run | Result |
|---|---|
| `org (01-org)`, environment `org-admin`, `org:admin` federation token | ✅ `No changes. Your infrastructure matches the configuration.` ([log](docs/evidence/ci/org-plan-apply.txt)) |
| `agents (02-agents)`, plan → apply in `production`, `workspace:developer` federation token | ✅ `Apply complete! Resources: 5 added, 2 changed, 0 destroyed.`: skill, memory store, 2 memories, deployment; agent and environment updated ([log](docs/evidence/ci/agents-apply.txt)) |
| `agents (02-agents)`, MCP permission fix | ✅ `0 added, 2 changed`: agent moved to **version 3**, and the deployment followed it ([log](docs/evidence/ci/agents-apply-mcp-fix.txt)) |

The Console shows that the CI service account created the deployment, not a person:

![Deployment weekly-iac-review, created by agents-lab-ci](docs/evidence/console/10-deployment.png)

### Resources, read back from the API

| Resource | ID | API (`ant` CLI) | Console |
|---|---|---|---|
| Workspace `agents-lab` | `wrkspc_01ST83aYE66JtKRsNeRfQj9q` | [json](docs/evidence/api/ant-workspace.json) | [png](docs/evidence/console/01-workspaces.png) |
| Service account `agents-lab-ci` | `svac_01E2Ds89FbCp2SH53Rk9Romi` | [json](docs/evidence/api/ant-service-account.json) · [membership](docs/evidence/api/ant-workspace-service-accounts.json) | [png](docs/evidence/console/02-service-account.png) |
| Service account `agents-lab-org-ci` (admin) | `svac_01Q9zjvPxVBKp6WZRsYzdM5v` | [json](docs/evidence/api/ant-service-account-org-ci.json) | (as above) |
| Issuer `github-actions` | `fdis_01RbxpDVALc2LQZQ7Eo97SN5` | [json](docs/evidence/api/ant-federation-issuers.json) | [png](docs/evidence/console/03-federation-issuer.png) |
| Rule `agents-lab-deploy` | `fdrl_01H92gRAGmZvG3xHdMumHSAs` | [json](docs/evidence/api/ant-federation-rule.json) | [png](docs/evidence/console/04-federation-rule.png) |
| Rule `agents-lab-org-apply` (Console) | `fdrl_01Q3B2aRn7FEnSKmp9ZfnaBz` | [json](docs/evidence/api/ant-federation-rule-org-apply.json) | [png](docs/evidence/console/09-org-admin-rule.png) |
| Agent `iac-reviewer` | `agent_018nwhB8Ev7KvpyWyX9RSQJN` | [json](docs/evidence/api/ant-agent.json) · [versions](docs/evidence/api/ant-agent-versions.json) | [config](docs/evidence/console/12-agent-v2-config.png) · [tools + skill](docs/evidence/console/13-agent-tools-skills.png) |
| Skill `tf-plan-risk` | `skill_01CGuA5uv1wkdyk5pDT7HQL3` | [json](docs/evidence/api/ant-skill.json) | [png](docs/evidence/console/13-agent-tools-skills.png) |
| Memory store `iac-playbook` | `memstore_01JvEadGdMfdj2eFAuq1yCNf` | [json](docs/evidence/api/ant-memory-store.json) · [memories](docs/evidence/api/ant-memories.json) | [png](docs/evidence/console/11-memory-store.png) |
| Environment `locked-down` | `env_019zrzDbc1SfbsMG5XyFt2Gj` | [json](docs/evidence/api/ant-environment.json) | [png](docs/evidence/console/07-environment.png) |
| Vault `agents-lab tools` | `vlt_011Chp8joNWbLUA7JJyo7KgS` | [json](docs/evidence/api/ant-vault.json) | [png](docs/evidence/console/08-vault.png) |
| Deployment `weekly-iac-review` | `depl_01U4EFyv6ud7Gn4inJuxuTTG` | [json](docs/evidence/api/ant-deployment.json) | [png](docs/evidence/console/10-deployment.png) |

<details>
<summary>Console screenshots</summary>

![Workspaces](docs/evidence/console/01-workspaces.png)
![Service accounts](docs/evidence/console/02-service-account.png)
![Federation issuer](docs/evidence/console/03-federation-issuer.png)
![Federation rules](docs/evidence/console/09-org-admin-rule.png)
![Federation authentication event](docs/evidence/console/05-federation-auth-event.png)
![Agent configuration, version 2](docs/evidence/console/12-agent-v2-config.png)
![Agent tools and skill](docs/evidence/console/13-agent-tools-skills.png)
![Memory store](docs/evidence/console/11-memory-store.png)
![Environment](docs/evidence/console/07-environment.png)
![Vault](docs/evidence/console/08-vault.png)
![Deployment](docs/evidence/console/10-deployment.png)

</details>

### Guardrails, proven

| Check | Result | Evidence |
|---|---|---|
| Drift check, both stages | ✅ `plan -detailed-exitcode` exits 0 | [01-org](docs/evidence/terraform/01-org-drift-check.txt) · [02-agents](docs/evidence/terraform/02-agents-drift-check.txt) |
| `terraform plan -destroy` | 🛡️ Blocked at plan time by `deletion_protection` | [txt](docs/evidence/terraform/02-agents-destroy-blocked.txt) |
| Org-level login + `workspace_id` | 🛑 Provider refuses before planning | [txt](docs/evidence/terraform/02-agents-org-credential-refused.txt) |
| Workspace spend limit via API | ❌ 403: early access only | [txt](docs/evidence/terraform/01-org-spend-limit-403.txt) |
| Keyless token exchange | ✅ Logged as Success in the Console | [png](docs/evidence/console/05-federation-auth-event.png) |

## Findings

| Finding | Detail |
|---|---|
| Two configurations, not one | The provider authenticates before it plans, and the credential decides the workspace. One apply can't create a workspace and then fill it. |
| `org:admin` rules are Console-only | API-created rules can only grant `workspace:developer` or `workspace:inference`, so the org pipeline always needs one manual bootstrap object. |
| GitHub OIDC subjects use IDs | `repo:owner@id/name@id:…`. Subjects written the old way fail with Entra `AADSTS700213`. |
| `deletion_protection = true` by default | It's on workspaces, agents, environments, vaults, skills, memory stores, service accounts, issuers and rules. Destroy archives some of these and deletes others. |
| MCP toolsets default to `always_ask` | An unattended deployment needs explicit `always_allow` for the tools it should use without a human. |
| Every agent change is a new version | v1 came from the first laptop apply; v2 and v3 came from CI ([versions](docs/evidence/api/ant-agent-versions.json)). The deployment pins `agent.version`, so it moves forward only through Terraform. |
| Deployments can cap spend for each session | `budget.limit.max_list_cost`, in list price, so the cap fires at or before the real charge. |
| State holds plaintext | Prompts, tool schemas, memory content, skill files and MCP URLs all end up in state, so the backend is encrypted, versioned and Entra-only. `_wo` values never land in state. |
| Workspace spend limits | 403 "not enabled for this organization": early access only. |

## Cost

- Creating everything here cost **$0** in API usage. Agents, skills, vaults and memory are configuration.
- The weekly deployment starts a session each Monday. Each run is capped at **$0.50 list cost**, and
  it needs API credits in the org; without them the run fails. Turn it off with
  `enable_schedule = false`.
- Azure: one ZRS storage account holding a few KB of state, a few cents a month.

## Roadmap

- Organization webhook (`anthropic_beta_organization_webhook`) delivered to an Azure Function
- Telemetry destination (`anthropic_beta_telemetry_destination`) feeding an OpenTelemetry collector and then Azure Monitor
- PR plan comments, once there's a read-only workspace scope

## Tear down

```sh
# via PR: set deletion_protection = false, merge (apply), then remove the resources, merge again.
```

## License

MIT
