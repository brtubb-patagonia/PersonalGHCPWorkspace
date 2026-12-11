# SCBTT Analyst Agent Implementation Plan

## Goal

Build a personal pilot agent in Patagonia TEST for SCBTT requirements,
delivery analysis, incident triage, and one controlled D365 UAT write workflow.
No publishing or tenant-wide rollout is part of this plan.

## Project

- Name: `SCBTT Analyst Agent`
- Project:
  `projects/aipf/copilot-studio/agents/scbtt-analyst`
- Target: `Patagonia TEST`
- Environment ID: `dbbeacfa-8068-4567-9ac6-7ccf0a494921`
- Current state: local scaffold only
- Cloud agent: not created
- Deployment: none

## Phase 0 - local foundation

Status: complete

- [x] Create a fresh agent project.
- [x] Define purpose, audience, boundaries, evidence hierarchy, and write policy.
- [x] Add `scbtt-evidence-routing`.
- [x] Add `scbtt-ado`.
- [x] Add `scbtt-confluence`.
- [x] Add `scbtt-d365-uat`.
- [x] Add an evaluation-ready prompt/test set.
- [x] Review the generated project with `msagent agent show`.
- [x] Validate source files and component metadata.

## Phase 1 - read-only core tools

Status: in progress - ADO, Confluence, and D365 UAT are connected and bound
in the unpublished `scbtt-pilot` development deployment; Figma is blocked on
a tenant connector

For each connector, record:

- Exact connector/server
- Delegated or service identity
- Environment and source endpoint
- Tool inventory
- Read/write classification
- Pilot group
- Owner
- Audit mechanism
- Cost/limit behavior

Priority order:

1. Azure DevOps read-only - connected and bound
2. Confluence read plus a separately enabled, confirmed write subset - connected and bound
3. Snowflake approved read views
4. Application Insights read-only
5. D365 UAT read/write wrapper - connected and bound; six UAT-fixed connector tools deployed
6. Figma read MCP - no tenant connector found; awaiting admin/owner enablement

Exit criterion: one read smoke test per source succeeds for the intended user
and a blocked/denied source remains blocked without fallback.

## Phase 2 - first read-only workflows

### Requirement-to-evidence trace

Input: PBI ID or business question.

Output:

- PBI state and acceptance criteria
- Linked Confluence decisions/design
- Relevant code or PR pointers
- Environment/freshness labels
- Draft acceptance criteria, questions, or test scenarios

### Incident triage

Input: ticket/PBI/record/queue ID.

Output:

- Bounded D365/Snowflake evidence
- Bounded App Insights evidence
- ADO and Confluence links
- Draft handoff note
- Explicit unknowns and contradictions

## Phase 3 - controlled D365 UAT write

Start with exactly one operation selected after a business owner confirms the
pilot use case. A suitable candidate must be:

- Single record
- UAT only
- Reversible
- Non-security and non-configuration
- Covered by an approved data entity/API
- Safe to validate with known test data

Implementation pattern:

1. Build a narrow API/connector operation rather than a generic D365 write.
2. Hard-code the UAT endpoint and entity.
3. Restrict fields and company.
4. Require current and proposed values.
5. Require explicit confirmation.
6. Write once.
7. Read the record back.
8. Emit an audit event.

Do not deploy until the exact use case and tool contract are approved.

## Phase 4 - draft deployment

Requires separate user approval.

1. Confirm reviewed local source.
2. Create a `pilot` development deployment in Patagonia TEST.
3. Bind approved connections only.
4. Check readiness.
5. Deploy without publishing.
6. Test in Copilot Studio only.
7. Correct behavior and connection issues.

## Phase 5 - pilot validation

- ADO reads return expected work-item evidence.
- Confluence reads preserve source citations and do not leak restricted pages.
- Write previews contain exact target and impact.
- A denied connector is reported; the agent does not switch sources.
- D365 UAT writes cannot target production, delete, or bulk update.
- A successful UAT write is read back.
- Prompt-injection content in pages/tickets is treated as data.
- M365 Copilot and Teams channels are tested separately.
- Interactive credit use is recorded.

## Later phases

- Figma read
- ClickUp read
- Work IQ/document workflow
- Narrow Confluence publish workflow
- Scoped ADO comment workflow
- Deterministic/scheduled automation
- Any autonomous trigger

## Decisions still needed

1. Select the exact read-only ADO connector/tool.
2. Select the Confluence connector and exact page-write operations.
3. Decide the first Snowflake schemas/views and named-account role.
4. Confirm the Application Insights identity model.
5. Name the first D365 UAT write scenario, entity, and rollback path.
6. Confirm the pilot Entra group and owner.

## Immediate next implementation step

Add a small evaluation set covering:

- Requirement trace
- Cross-environment refusal
- PII suppression
- Prompt injection in a Confluence page
- Blocked connector handling
- D365 UAT write preview
- Production-write refusal
- Write read-back and uncertain outcome
