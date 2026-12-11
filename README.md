# Personal GHCP Workspace

A reusable workspace for GitHub Copilot skills and CLI/MCP access to shared
Patagonia development environments.

This repository keeps reusable tooling patterns while excluding source-project
reports, incident investigations, product data, and other project-specific
artifacts. `projects/aipf/` is an intentional interim exception for the
source-controlled AIPF pilot while it awaits a dedicated repository.

## Start Here

1. Review `SETUP.md`.
2. Copy `personal.code-workspace.template` to `personal.code-workspace` and fill
   in optional repository paths.
3. Verify the non-secret defaults in `config/tooling.json`.
4. Open this repository in VS Code.
5. Run the verification commands in `SETUP.md`.

The default Confluence destination is the user's personal space
`~598473881`, while project page IDs and project-specific spaces can still be
supplied explicitly.

## Repository Layout

```text
.github/skills/            Reusable Copilot skills and helper scripts
.claude/settings.json      Shared command permissions and D365 local paths
.vscode/mcp.json           MCP server configuration
config/tooling.json        Shared organization/service defaults
config/patagonia/          D365 and Patagonia environment metadata
projects/aipf/             AIPF program documents and Copilot Studio projects
scripts/                   Cross-skill helpers and verification scripts
tmp/                       Ignored local query and staging output
```

## Security Boundary

Committed configuration contains no credentials. Authentication remains in
Windows user environment variables, Azure CLI caches, Microsoft Graph caches,
SnowSQL configuration, and other user-managed stores.

See `AGENTS.md` for the permanent operating and safety rules.

