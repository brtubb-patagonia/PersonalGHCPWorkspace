---
name: msagent-cli
description: Create, inspect, test, and deploy Microsoft Copilot Studio agents with the msagent CLI. Use for MCS agent projects, Power Platform environments, deployments, connections, evaluations, and guarded publishing.
---

# Microsoft Copilot Studio Agents CLI

Use the `msagent` CLI for local authoring and lifecycle operations on Copilot
Studio agents and managed standalone workflows. This is the Microsoft
`AgentHosting` .NET tool, not GitHub Copilot CLI or the CLI for Microsoft 365.

The CLI is currently in preview. Verify the installed command and the options
for the exact version before relying on an older example:

```powershell
msagent --version
msagent --help
msagent <command-group> <command> --help
```

## Prerequisites and Setup

`msagent` is installed as the .NET global tool
`Microsoft.Agents.Hosting.CLI`. Confirm the .NET SDK is available before using
the skill:

```powershell
dotnet --info
dotnet tool list --global
```

If the command is missing, install the preview tool:

```powershell
dotnet tool install --global --prerelease Microsoft.Agents.Hosting.CLI
```

If it is already installed but needs an update:

```powershell
dotnet tool update --global --prerelease Microsoft.Agents.Hosting.CLI
```

Ensure `%USERPROFILE%\.dotnet\tools` is on `PATH`, then start a new terminal
and verify:

```powershell
msagent --version
msagent auth status --json
```

The first cloud operation requires an authentication profile and a Power
Platform environment. The profile and tokens remain in the CLI's
user-managed cache, not in this repository:

```powershell
msagent auth create
msagent env list --json
msagent env select '<environment-id>'
```

Installation, update, sign-in, and environment selection are user-level setup
changes. Do not perform them silently on behalf of another account or tenant.
Run local, read-only commands with `--non-interactive` when available; omit it
for the intentional interactive `auth create` flow.

Add `--json` for machine-readable inspection. Use `--non-interactive` in
automation to fail instead of opening a browser or broker sign-in. It does not
establish authentication, complete consent, or make a command fully
unattended.

## Safety

- Treat `agent deploy`, `agent delete`, `agent share`, `agent unshare`,
  deployment writes, connection writes, publishing, live testing, and
  evaluation runs as cloud mutations. Obtain explicit confirmation unless the
  user already requested that exact operation.
- Confirm the account, project, agent, environment, deployment name or ID,
  deployment stage, and target cloud agent before a mutation.
- Deploy to a draft first. Require separate confirmation for `--publish`.
- Treat `deployment delete`, `agent delete`, connection deletion, and
  `connection remove --force` as destructive operations. Verify dependencies
  and require target-specific confirmation.
- Never use `--overwrite` or `--retarget` merely to clear an error. Review cloud
  and local drift, preserve an approved backup, and obtain explicit
  confirmation.
- Connection changes can bind credentials and can partially apply. Draft
  deployment or connection updates can also activate eligible workflows.
  Review references, owners, scopes, and intended effects before changing
  them.
- Live `msagent test ask` or playground operations can execute agent actions
  against real systems. Do not substitute a live query for an isolated check.
- Evaluations consume Copilot Credits and are real agent runs. Confirm the
  test set, environment, connection, and expected cost before starting one.
- Never print, export, or ask for access tokens, refresh tokens, or service
  credentials. `--debug` can expose request and response details; avoid it
  unless troubleshooting explicitly requires it, then sanitize the output.

## Authenticate and Select an Environment

Start with read-only identity checks:

```powershell
msagent auth status --json
msagent auth who --json
msagent env list --json
```

If authentication is missing, direct the user to:

```powershell
msagent auth create
```

Select an environment only after identifying it by both display name and
environment ID:

```powershell
msagent env select '<environment-id>'
```

Environment selection is saved CLI state, but deployment commands do not
automatically target the selected environment. Inspect the saved deployment
instead.

## Find and Inspect Agents

List agents before choosing one:

```powershell
msagent agent list --json
msagent agent list --environment-id '<environment-id>' --json
```

Inspect a local project and registered records:

```powershell
msagent agent show --project '<project-path>' --json
msagent deployment list --project '<project-path>' --agent-name '<agent-name>' --json
msagent deployment show --project '<project-path>' `
  --agent-name '<agent-name>' --deployment-name '<deployment-name>' --json
```

Prefer IDs over display names when ambiguity is possible. If multiple records
match, stop and ask which one to use rather than relying on the first result.

## Create, Clone, or Register a Project

Scaffold a new Copilot Studio agent:

```powershell
msagent agent create --agent-type MCSAgent `
  --agent-name '<agent-name>' `
  --description '<description>' `
  --initial-prompt '<initial-instructions>' `
  --project '<project-path>'
```

Clone an existing agent when the source ID and environment are known:

```powershell
msagent agent create --agent-type MCSAgent `
  --mcs-clone-agent-id '<source-agent-id>' `
  --mcs-clone-environment-id '<source-environment-id>' `
  --project '<project-path>'
```

Register an existing local definition without creating cloud resources:

```powershell
msagent agent init --agent-name '<agent-name>' `
  --agent-type MCSAgent `
  --mcs-agent-source '<project-path>'
```

Run the command's help before `init`; the CLI distinguishes MCS agent projects
from standalone workflow projects, and project shape may change across
preview versions.

## Pull Cloud Changes Safely

Check the Git status and preserve local work before pulling:

```powershell
git --no-pager status --short
msagent agent show --project '<project-path>' --json
msagent agent pull --project '<project-path>' --agent-name '<agent-name>'
```

Review the resulting diff:

```powershell
git --no-pager diff --stat
git --no-pager diff
```

Do not add `--overwrite` to discard local edits. Resolve and review local and
cloud differences first. A pull can affect knowledge files and several
component collections, not just the agent manifest.

## Deployment Workflow

Create a named deployment only when the target environment and stage have been
approved:

```powershell
msagent deployment create --project '<project-path>' `
  --agent-name '<agent-name>' `
  --deployment-name '<deployment-name>' `
  --deployment-type '<dev|test|prod>' `
  --environment-id '<environment-id>'
```

Run help for `deployment create`; valid names, types, and preview options are
version-specific. Creating a deployment record saves a local target and does
not deploy an agent.

Before every deploy:

1. Confirm the reviewed source version with `git status` and `git diff`.
2. Show the deployment and confirm environment ID, stage, agent, and cloud
   target.
3. Check connection readiness.
4. Deploy the draft without `--publish`.
5. Inspect the command output and verify the draft in Copilot Studio.
6. Publish only as a separately approved operation.

Draft deployment:

```powershell
msagent agent deploy --project '<project-path>' `
  --agent-name '<agent-name>' `
  --deployment-name '<deployment-name>'
```

Publish:

```powershell
msagent agent deploy --project '<project-path>' `
  --agent-name '<agent-name>' `
  --deployment-name '<deployment-name>' --publish
```

For test and production promotion, redeploy the same reviewed local definition
and record the source version, CLI version, target environment, target cloud
agent, and evaluation result.

If a deployment fails, inspect the reported partial state before retrying. A
cloud agent or workflow may already exist and some components or bindings may
already be saved.

## Connections

Use read-only discovery first:

```powershell
msagent deployment connection list --project '<project-path>' `
  --agent-name '<agent-name>' `
  --deployment-name '<deployment-name>' `
  --by-reference --json

msagent deployment connection connectors --project '<project-path>' `
  --agent-name '<agent-name>' `
  --deployment-name '<deployment-name>' --json
```

Check the connector ID, exact logical reference name, connection ID, owner,
binding, readiness, and diagnostics. Prefer an explicit approved
`--connection-id` and narrow `--connection-reference` selector:

```powershell
msagent deployment connection update --project '<project-path>' `
  --agent-name '<agent-name>' `
  --deployment-name '<deployment-name>' `
  --connection-reference '<logical-reference-name>' `
  --connection-id '<approved-connection-id>' `
  --by-reference --json --non-interactive
```

Binding a reference, authorizing a connection, and configuring user or author
authentication are distinct concerns. After a change, re-run connection list,
retry the draft deployment if needed, and independently test the affected
tool and workflow.

`connection remove` can remove a local reference and attempt cloud removal.
Deleting a cloud connection is broader than removing its reference and can
affect other projects. Do not use either without checking dependencies, and
do not add `--force` unless the user explicitly approves removal while the
named component is still in use.

## Test and Evaluate

Ask one question only when live effects are acceptable:

```powershell
msagent test ask --help
```

Use evaluation workflows for a repeatable test set:

```powershell
msagent agent eval --help
msagent agent eval run --help
msagent agent eval testset --help
```

Review all run options, because evaluation may require an environment, test
set, connection, or watched progress. Report the result, including any
Copilot Credit cost. Cancellation does not undo actions already performed by
the tested agent.

## Destructive Operations

`msagent agent delete` deletes cloud resources and local agent records but
leaves local files untouched. Adding `--all-resources` also targets flows, AI
prompts, connection references, and custom connectors. Use the most specific
agent ID and deployment selector, repeat the target in the approval request,
and never run from an ambiguous display name.

`msagent deployment delete` removes a saved deployment record and may have
cloud effects depending on the installed preview version. Inspect its help
and the matching deployment before use.

## Troubleshooting

- If a command is unrecognized, run `msagent --help` and the subgroup help.
  Do not guess preview flags.
- If authentication fails, use `msagent auth status --json` and `auth who`;
  do not retry sign-in silently.
- If a deployment target is ambiguous, list and show all matching records.
- If a connection reports unready, inspect `ready`, `connectionsReady`,
  `workflowsReady`, and diagnostics separately.
- If output is incomplete, prefer `--json` for a narrow follow-up inspection.
  Use `--debug` only with explicit troubleshooting intent because HTTP
  details may contain sensitive metadata.

## References

- [msagent CLI command reference](https://learn.microsoft.com/en-us/copilot/managed-runtime/developer/agents/cli/command-reference?view=o365-worldwide)
- [Deploy and promote a Copilot Studio agent](https://learn.microsoft.com/en-us/copilot/managed-runtime/developer/agents/cli/deploy?view=o365-worldwide)
- [Manage agent connections](https://learn.microsoft.com/en-us/copilot/managed-runtime/developer/agents/cli/connections?view=o365-worldwide)
