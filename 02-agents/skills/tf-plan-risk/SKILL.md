---
name: tf-plan-risk
description: Classify the risk of a Terraform plan. Use when asked to review `terraform plan` output, a plan JSON, or a pull request that changes .tf files.
---

# Terraform plan risk review

Work through the plan resource by resource. For each change decide a risk level:

| Level | When |
|---|---|
| HIGH | destroy or replace of a stateful or identity resource (workspace, service account, federation rule, vault, memory store, storage, database, key) · `deletion_protection` turned off · IAM/RBAC widened · network opened to `0.0.0.0/0` or `allow_package_managers`/`allow_mcp_servers` switched on · secrets in plain-text arguments instead of `_wo` |
| MEDIUM | in-place update of a system prompt, tool permission policy, model, schedule or budget · new MCP server · new egress host |
| LOW | tags, descriptions, display names, metadata |

Rules:
- A `-/+` (replace) on anything with an ID other systems reference is at least HIGH: the new resource gets a new ID.
- `token_wo_version` / `*_wo_version` bumps are expected secret rotations: LOW, but say so.
- Never approve. End with a table `resource | change | risk | why` and a one-line verdict: `needs human review` or `routine`.

See [reference.md](reference.md) for provider-specific notes.
