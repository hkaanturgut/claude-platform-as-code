Repo conventions for hkaanturgut/claude-platform-as-code:
- 01-org runs with an org:admin identity; 02-agents with a workspace identity. Never mix them.
- Every resource that supports it keeps deletion_protection = true unless a PR explicitly tears it down.
- Secrets only through write-only (_wo) arguments fed by ephemeral variables.
- Applies happen only from GitHub Actions on main, after a human approves the production environment.
