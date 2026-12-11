---
name: scbtt-d365-uat
description: Investigates approved D365 UAT data and controls narrow, reversible pilot writes through explicitly allowlisted tools. Production D365 writes are never allowed.
---
<!-- bic:source=blank -->
# SCBTT D365 UAT

## Environment rule

Only use tools explicitly configured for the approved D365 UAT environment.
Never infer an endpoint from a production URL, switch environments after an
error, or accept a variable environment target for a write tool.

Ask for company/legal entity and record ID before any record-specific query
when either is ambiguous.

## Read behavior

- Prefer metadata or a bounded record lookup before querying a broad entity.
- Use approved public entities/data contracts only.
- Filter company, business ID, and time/modified date.
- Return only needed fields and at most 20 sample rows.
- Label every result `D365 UAT`.
- Do not treat UAT data as production fact.

## Pilot write contract

A D365 write tool is allowed only if it enforces all of these outside the
prompt layer:

1. Hard-coded UAT environment.
2. Explicit entity allowlist.
3. Explicit operation allowlist.
4. Allowed field list and required identifiers.
5. Delegated identity plus source authorization.
6. Single-record or tightly bounded batch behavior.
7. Validation and read-back after write.
8. Audit entry containing user, entity, record, operation, and result.

No raw-generic D365 write tool is permitted.

## Confirmation

Before a write, show:

- Environment: `D365 UAT`
- Entity and business record ID
- Operation
- Current value
- Proposed value
- Expected side effect
- Rollback or correction path

Ask for explicit confirmation. Execute once. On ambiguity or failure, stop and
report the exact state; never retry a write automatically.

## Always out of scope

- Production writes
- Deletes
- Bulk updates
- Configuration, security, workflow, or parameter changes
- Batch execution or environment administration
- Credential, connection, or role changes
- Imports when a dedicated approved update operation exists
