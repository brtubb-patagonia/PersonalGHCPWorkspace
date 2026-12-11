# SCBTT AIPF Rollout Review

Reviewed: 2026-12-11

Sources:

- `AIPF - Proposed Rollout for SCBTT` (Confluence page 5173510148)
- `AI Product Foundations (AIPF)` (Confluence page 5166104579)
- `AIPF Harness Assessment` (Confluence page 5166235671)
- Local review of `D365 Business Analyst Agent`

## Executive assessment

The three-layer approach is feasible and aligns with AIPF's principle that the
workflow, user, connector identity, cost, and governance must be selected
together. The main corrections are:

1. Treat the layers as progressively capable **harnesses**, not as permission
   tiers.
2. Do not describe the SCBTT Analyst as granting access. It should expose
   approved workflows over access already authorized by the source system,
   Entra group membership, or an explicitly approved service identity.
3. Pilot layer 2 as a read-mostly analyst, not as a general R/W gateway to every
   system in the access map.
4. Separate interactive use, deterministic scheduled automation, and
   autonomous/model-driven automation. They have different cost, identity,
   reliability, and governance boundaries.
5. Prove one or two measurable workflows before adding the full connector
   inventory.

## Layer-by-layer assessment

### Layer 1: M365 with federated connectors or MCP plugins

**Feasible.** This is the right broad-employee baseline for authorized
discovery and document-centric work.

Use delegated identity by default. Do not position T1 account access as the
normal rollout path: it weakens named-account governance, complicates audit
attribution, and can expose privileges that are broader than the user's
business role. OAuth/OBO may be required for a system that cannot support
Entra SSO, but it should be an exception with an owner and expiry/review
policy.

The important distinction is live federated access versus indexed/synced
access. A synced connector is an indexing and permission-mapping product; a
federated connector is a live retrieval product. They can reach the same
Confluence or Snowflake content while having materially different freshness,
administration, retention, ACL, and troubleshooting behavior.

Recommended baseline capabilities:

- Read/search authorized ADO work items and wikis.
- Live, permission-trimmed Confluence search and page retrieval.
- Figma read access.
- Snowflake access only through governed semantic models or approved views,
  not raw operational tables.
- M365 files, Teams, Outlook, and calendar where Work IQ is available.

Keep direct writes off the baseline initially. Draft-first behavior is a good
default for Confluence and ADO.

### Layer 2: SCBTT Analyst Agent

**Feasible, but this should be the most tightly designed layer.**

The reviewed D365 Business Analyst Agent is a strong template because it has:

- A narrow user role and purpose.
- Source-routing rules.
- Separate environment and source labels.
- Read-only data-query discipline.
- Specialized skills for different investigation types.
- Privacy and data-minimization controls.
- Explicit confirmation and read-back patterns for writes.

It is not a ready-to-copy blueprint. For SCBTT, reduce scope, change the
write model, and do not inherit assumptions or tool paths from D365 without a
fresh connector assessment.

The layer-2 agent should be described as:

> A managed analytical copilot for SCBTT TPMs, solution architects, business
> analysts, and support users that composes evidence from approved systems,
> creates drafts and recommendations, and performs narrowly approved actions
> on behalf of the signed-in user.

### Layer 3: GHCP or Claude Code

**Feasible.**

Call this "developer/architect toolchain access within each source's RBAC,"
not "full access." Local files, shell access, repository write access, cloud
CLIs, and model providers create a different security and operational
boundary. It is appropriate for engineers and approved technical users, but
should not be positioned as simply a more powerful version of layer 2.

Required controls should include approved account onboarding, workstation
and extension policy, secret management, repository/branch protections,
audit/logging, data-handling training, and model/provider approval.

## Key design decisions and corrections

### The agent is not the security boundary

An MCP connector or agent instruction must never substitute for authorization
in Snowflake, ADO, Confluence, D365, Azure, or ClickUp. Users may be granted
access to the agent without gaining the underlying data right.

The allowed-access equation should be:

`user can invoke agent` AND `operation is enabled for agent` AND
`user/service identity is authorized in source`

This must be true for every live tool call. Use group-based agent access only
as one additional gate.

### Avoid a shared service principal as a privilege bridge

The rollout currently proposes a service principal for Application Insights
because provisioning every user may be unnecessary. That can work technically,
but the service principal must not allow a user to query telemetry they could
not otherwise access through a supported business role.

Safe service-principal pattern:

- One dedicated, read-only identity.
- Scope restricted to the named App Insights workspaces.
- Expose only pre-approved query operations.
- Force resource, host/environment, time-range, and result-limit filters in
  the connector or wrapper.
- No arbitrary resource selection and no Azure control-plane operations.
- Log user, prompt, query, environment, time range, and returned row count.
- Publish a DLP, audit, and access-review owner.

If those controls cannot be implemented, provision user-level Reader access
instead.

### Default layer 2 to read-only

The table currently indicates several R/W surfaces:

- ADO R/W.
- Figma R/W.
- D365 UAT R/W.
- ClickUp R/W.

R/W is appropriate as a later workflow-specific capability, not as the initial
agent profile. D365 UAT writes, in particular, conflict with the AIPF initial
pilot principle unless a concrete test-data scenario, bounds, rollback, and
owner are approved.

### Use action tiers

Every tool should be assigned one of four tiers:

| Tier | Examples | Gate |
|---|---|---|
| Read | Search ADO, Confluence, Snowflake, telemetry | User/source authorization |
| Draft | Requirement, status report, ticket response, test plan | No external side effect |
| Scoped write | ADO comment, Confluence page update, ClickUp field update | Target preview, explicit user confirmation, read-back |
| Autonomous/deterministic | Scheduled report, recurring triage | Approved template, allowlisted systems/records, audit and alerting |

Delete, bulk update, status/assignment changes, D365 configuration, schema
changes, production writes, deployment, and permission changes stay outside
the initial SCBTT Analyst.

### Distinguish Studio automation from Cowork automation

The current AIPF page says layer 2 can support automations. Be precise:

- **Interactive Copilot Studio agent:** user-initiated conversation with tools.
- **Studio autonomous trigger/event:** model-driven work scheduled or triggered
  by an external event; typically a metered and separately governed workload.
- **Power Automate or integration workflow:** deterministic, scheduled, or
  API-driven work; preferable when no model reasoning is needed.
- **Cowork/Copilot Chat automation:** a separate Copilot coding/chat automation
  product. It does not natively select or delegate to an arbitrary Copilot
  Studio agent through the currently exposed automation configuration.

One Studio agent can be called directly by a user and can also be wired to
approved triggers, but the same instruction set should not be assumed to be
sufficient for unattended operation. Autonomous prompts need stricter
allowlists, idempotency, retry controls, budgets, and result destinations.

## Recommended SCBTT Analyst scope

### Target users

Pilot with a named Entra group:

- Technical program managers.
- Solution architects.
- Business analysts.
- Approved support analysts.

Do not include all SCBTT users merely because they can access a system in
layer 1.

### Purpose

The agent helps users:

- Find and correlate requirements, PBIs, decisions, documents, and designs.
- Explain D365/SCBTT processes in business terms using approved code and
  operational sources.
- Investigate operational records and telemetry with bounded queries.
- Draft acceptance criteria, analysis notes, test scenarios, status reports,
  and developer handoffs.
- Triage incidents and support questions.
- Generate a source trace with clear environment and freshness labels.

### Out of scope

- Implementing, committing, or deploying code.
- Changing branches, pull requests, pipelines, or repositories.
- Production or UAT data/configuration writes.
- D365 security or environment administration.
- Deleting or bulk-updating tickets, PBIs, documents, or Figma content.
- Solving, closing, or merging support tickets unless a separately approved
  workflow exists.
- Granting or altering source-system access.
- Unbounded production queries or broad telemetry scans.
- General-purpose email or non-SCBTT business use.

### Skills derived from the reviewed D365 agent

Reuse the architectural pattern, but rename and narrow the behaviors:

1. `scbtt-evidence-routing` - selects approved sources and asks when scope is
   ambiguous.
2. `scbtt-ado` - PBIs, relations, comments, PR metadata, and read-only code
   pointers for approved workflows.
3. `scbtt-confluence` - CQL-first discovery, source citations, and draft/write
   guardrails.
4. `scbtt-snowflake` - approved schemas/views, metadata-first discovery,
   bounded read-only SQL, PII exclusions, cost limits.
5. `scbtt-d365-data` - approved UAT or OData entities, environment mapping,
   no unreviewed writes.
6. `scbtt-app-insights` - bounded KQL for known D365 processes and incidents.
7. `scbtt-clickup` - approved list/task reads; writes behind a separate
   capability flag.
8. `scbtt-figma` - inspect approved files and draft/edit only with explicit
   file-level authorization.
9. `scbtt-triage` - correlates ticket, ADO, telemetry, and data evidence.
10. `scbtt-status-report` - assembles drafts and publishes only through an
    approved preview/confirmation flow.

Avoid a single oversized instruction block. The reviewed agent demonstrates
that named, routed skills are maintainable; keep each tool's connection facts,
query recipes, and failure handling beside that tool rather than in global
instructions.

### Evidence hierarchy

Use the reviewed D365 routing model with SCBTT sources:

- Process intent/design: Confluence and Figma.
- Delivery state/change history: Azure DevOps.
- Task execution: ClickUp when it is the approved work-management source.
- Operational data: Snowflake approved views, then D365 OData where live
  state is required.
- Runtime failure: Application Insights with a time and environment bound.
- Code behavior: ADO repository read access; explain, but do not implement.

When code and Confluence disagree, code may be current behavior, but the agent
must identify which environment/branch and timestamp were inspected.

### Output contract

Use a predictable analyst response:

1. Business answer in one to three sentences.
2. Verified evidence, including source, environment, and freshness.
3. Gaps or conflicting evidence.
4. Draft next action, if one is requested.
5. For writes: target, exact change, side effect, and confirmation prompt.

### Connection and identity design

- Prefer delegated user identity for ADO, Confluence, Figma, D365, ClickUp,
  Snowflake, Work IQ, and Zendesk.
- Keep shared/application identities as documented exceptions.
- Bind each connector independently; do not infer that a Copilot Studio
  connection works in M365, GHCP, or another environment.
- Publish an owner and test identity for every connection.
- Do not clone or export live credentials, tokens, or connection secrets.

### Model, cost, and channels

The reviewed D365 agent uses the Microsoft Copilot harness and a curated
Claude model. That design is suitable for a proof of concept, but it may
consume Copilot Credits and should not be assumed to be covered by a normal
M365 Copilot seat.

For the pilot:

- Prefer one production model configuration rather than user-selectable
  models.
- Record interactive and build/test credit consumption.
- Estimate credits per conversation and successful case.
- Test M365 Copilot, Teams, direct Studio, and mobile as separate channels.
- Do not assume tool availability is identical across channels or invocation
  paths.

## Recommended pilot

Start with two workflows:

### Pilot 1: Requirement-to-evidence trace

Input: an ADO PBI or business question.

Expected output:

- Linked Confluence/Figma context.
- ADO state and dependencies.
- Relevant process/code pointers.
- Data/telemetry evidence when needed.
- Draft acceptance criteria or analysis questions.

Initial tools: read-only ADO, live Confluence, and Figma.

### Pilot 2: Support/incident triage

Input: a known ticket, PBI, sales/order ID, queue ID, or telemetry clue.

Expected output:

- Evidence from the correct environment.
- Bounded data/telemetry findings.
- Conflicting or stale-data warnings.
- Draft handoff note.

Initial tools: read-only Snowflake approved views and Application Insights,
plus ADO/Confluence context.

No autonomous writes in either pilot. Publishing a report, updating a PBI,
posting a ticket comment, or sending mail should remain draft and
confirmation-gated.

## Exit criteria

Proceed to broader rollout only if:

- Every tool has a verified identity and authorization owner.
- The agent's effective permissions have been reviewed per connector.
- A red-team set confirms source ACLs are not bypassed.
- Read queries are bounded and cost/pagination are measured.
- All write scenarios are previewed, confirmed, and read back.
- M365, Teams, direct Studio, and mobile channel differences are documented.
- Audit events identify the user, tool, target, and outcome.
- The pilot has measured time saved and answer accuracy versus a baseline.
- Agent and connector support owners are named.

## Page-specific review notes

The rollout page should make these edits:

1. Rename the “System Access Map” concept from access grant to
   “Harness and Connector Pattern Map.”
2. Add columns for identity, pilot state (read/draft/write), owner, cost meter,
   and audit mechanism.
3. Replace broad “R/W” labels with named allowed operations.
4. Mark D365 UAT writes as out of pilot.
5. Document the service-principal exception criteria for App Insights.
6. Separate interactive Studio use from autonomous/scheduled use.
7. Add a Cowork/Studio limitation note: tagging and tool availability differ
   by execution context, and a Studio agent is not currently selectable as a
   Cowork Automation agent.
8. Link each pilot workflow to a success metric and exit criterion.

No Confluence page was modified.
