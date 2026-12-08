# Anthropic provider notes

- Destroy **archives** workspaces, agents, service accounts, federation issuers and rules; it **deletes** environments, vaults, skills and memory stores.
- `deletion_protection` defaults to `true` on most resources. A plan that sets it to `false` is the step before a destroy.
- Changing a skill's `display_name` replaces it and deletes every published version.
- Agents, skills and tunnels can't move between workspaces.
- State and plans hold system prompts, tool schemas, memory content, skill files and MCP URLs in plain text.
