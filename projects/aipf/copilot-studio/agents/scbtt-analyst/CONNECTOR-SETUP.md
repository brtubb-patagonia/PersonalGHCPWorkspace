# SCBTT Analyst Connector Setup

## Requested pilot connectors

| Connector | Local status | Identity | Pilot scope |
|---|---|---|---|
| Azure DevOps MCP | Connected and bound | Delegated/invoker | Read-only work items, comments, relations, PR metadata, approved code and wiki |
| Confluence MCP v2p2 | Connected and bound; custom connector provisioned | Delegated/invoker | Live read/search plus confirmed page/comment writes; no destructive tools |
| D365 UAT OData/API | Connected and bound; six UAT-fixed tools deployed | Delegated/invoker | Public entities/actions available to the user in UAT; single-record create/update/action; no delete |
| Figma MCP | Blocked: not found in Patagonia TEST catalog | Delegated/invoker | Requires a tenant custom/approved connector before it can be declared |

## ADO constraints

The SCBTT pilot skill permits only read behavior, but the underlying Azure
DevOps MCP is broader. Inspect its bound tool inventory in Copilot Studio and
verify that work-item update, PR, pipeline, branch, repository-write, and
code-write operations are not invocable. Until a connector- or gateway-level
read-only boundary is verified, treat ADO as policy-restricted rather than
technically read-only and do not perform writes. If tenant tool blocking cannot
enforce this, replace the generic MCP connection with a narrow read-only
gateway.

## Confluence constraints

The local tool excludes the baseline agent's `executeDestructive` operation.
Page creation and updates remain in the tool list because the pilot requires
confirmed Confluence writes. Every write still requires:

- Exact target/version
- Full preview
- Explicit confirmation
- Read-back verification

## D365 UAT contract

The Fin & Ops Apps connector requires its `dataset`/instance value as a bare
host and is fixed to:

- `patagonia-uat.sandbox.operations.dynamics.com`

Available operations include the Dynamics 365 ERP MCP discovery surface plus
entity list, one-record get, bounded list, one-record create, one-record
update, and one action execution. The MCP layer is used to discover exact
entity names, fields, key order, and actions instead of maintaining entity-
specific key recipes in the prompt. Delete and arbitrary endpoint selection
are not exposed. Entity and field access remains controlled by the delegated
user's D365 permissions. The prompt still requires metadata validation,
current/proposed values, explicit confirmation, a single write, and read-back
verification.

## Figma contract

The draft deployment was used to inspect the Patagonia TEST connector catalog.
No Figma connector candidate was returned. The Figma capability configured in
this VS Code session is a Copilot extension capability, not a Power Platform
connection available to Copilot Studio. A tenant admin or connector owner must
publish or enable a Power Platform/MCP Figma connector before the Studio agent
can reference it. Initial scope should remain read-only.

## Connected references

Deployment: `scbtt-pilot` (development, unpublished)

| Connector | Power Platform connection | Status |
|---|---|---|
| ADO MCP | `9b62eaed999a416ab5e79afa9407d357` | Connected, bound |
| Fin & Ops Apps | `16e19df3486843749b2a9c1d72dca82a` | Connected, bound |
| Confluence MCP v2p2 | `e8f8561633d740a799c3127cae0f55e9` | Connected, bound |

All three are owned by Brian Tubb and run as delegated/invoker connections.
Connection IDs are non-secret identifiers, but remain environment-specific.

## Global environment test deployment

Deployment: `scbtt-global-test` (test, unpublished)

Target environment:
`Default-46827196-0d1a-488c-949e-bb3ea6bdf141`

Cloud agent ID: `56c7f321-aaf5-f111-84ec-0022483360cc`

| Connector | Power Platform connection | Status |
|---|---|---|
| ADO MCP | `shared-adomcpserver-ded828c8-dfea-45a5-86b6-a66cb3c28db2` | Reused existing default-environment connection |
| Fin & Ops Apps | `2fa81e20f2b943be8b512b389fec2688` | Connected, bound; end-user/Invoker authentication; targets the fixed UAT URL |
| Confluence MCP v2p2 | `ecfb97dea875484fb763bdd420cc2e51` | Reused existing default-environment connection |

This global test deployment is separate from `scbtt-pilot` in Patagonia TEST.
It is not published.

## Deployment boundary

The source project defines tool and connection-reference metadata. The current
`scbtt-pilot` development deployment has been created in Copilot Studio but is
not published. The setup does not:

- Publish the agent
- Grant users or connections access

ADO, Confluence, and D365 UAT still require one read-only smoke test each
before any write operation. Figma remains the only requested connector not
attached.
