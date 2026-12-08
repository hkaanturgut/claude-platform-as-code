Lessons learned (append new ones, newest last):
- 2026-12-08: Workspace spend limits via the Admin API return 403 unless the org has early access.
- 2026-12-08: An org:admin login can't be combined with provider workspace_id; the provider stops before planning.
- 2026-12-08: GitHub OIDC tokens carry a jti and are single-use; CI must use a federation profile file, not env vars.
