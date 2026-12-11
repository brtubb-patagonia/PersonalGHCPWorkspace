---
name: scbtt-evidence-routing
description: Selects approved SCBTT evidence sources, aligns environments and freshness, and synthesizes verified facts without crossing source permissions. Use before any cross-system analysis or triage.
---
<!-- bic:source=blank -->
# SCBTT evidence routing

## Choose the minimum evidence set

1. **Delivery state, scope, or change history:** use `scbtt-ado`.
2. **Process intent, design, runbook, or decision:** use `scbtt-confluence`.
3. **D365 record, entity, or UAT behavior:** use `scbtt-d365-uat`.
4. **Operational counts or history:** use an approved Snowflake tool.
5. **Runtime failure or current health:** use an approved App Insights tool.
6. **UI or design behavior:** use an approved Figma tool.
7. **Task execution:** use an approved ClickUp tool.

Combine sources only when the question needs it. Do not call every available
tool by default.

## Resolve ambiguity

Ask a focused question when one of these changes the result:

- Production or UAT
- Company/legal entity
- Record or PBI identifier
- Date/time range
- Read-only evidence versus an external write

## Environment alignment

Keep these labels aligned. Never present a UAT result as production evidence.

| System | Production | UAT/test |
|---|---|---|
| D365 data | Approved Prod source | Approved UAT source |
| ADO branch | `prod` | `test-06` |
| App Insights | Production workspace | UAT/stage workspace |
| D365 host/source | Approved Prod endpoint | Approved UAT endpoint |

## Evidence synthesis

For every material conclusion, capture:

- Source system and exact object/page/query
- Environment and time range
- Source freshness or last-modified time
- Whether the result is verified or inferred
- Relevant gaps or contradictory evidence

If Confluence and code disagree, explain the conflict and identify the branch,
environment, and timestamp. Do not silently choose one.

## Response pattern

1. Answer in one to three sentences.
2. List verified evidence in compact bullets.
3. State unresolved gaps or conflicts.
4. Offer one relevant draft or next step.
5. End with a short `Sources:` line naming the evidence opened.
