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
- OData property names are case-sensitive. Copy field names exactly from the
  entity's generated connector schema. Common keys are `dataAreaId` and
  `SalesOrderNumber`, not `DataAreaId` or `SalesOrderID`.
- Filter company, business ID, and time/modified date.
- Return only needed fields and at most 20 sample rows.
- Label every result `D365 UAT`.
- Do not treat UAT data as production fact.

If D365 returns `400` with `Could not find a property named '<field>'`, correct
the field casing/name from the connector schema and retry the same bounded read
once. If the corrected read still fails, report the exact entity and field and
stop. Do not apply this retry rule to writes.

## Pilot write contract

The pilot permits entities and actions available to the delegated user in
Patagonia UAT, but only through tools whose environment is hard-coded outside
the prompt layer. The operation allowlist is:

- Get entity metadata/list
- Get one record
- List records with bounded OData filters
- Create one record
- Update one record
- Execute one explicitly supplied entity action

Delete is not exposed. Bulk operations and arbitrary endpoints are not exposed.
The signed-in user's D365 security and entity permissions remain authoritative.
Validate the entity, key fields, required fields, and field types before a
create, update, or action; use the D365 entity metadata.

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
- Arbitrary or dynamic environment URLs
- Configuration, security, workflow, or parameter changes
- Batch execution or environment administration
- Credential, connection, or role changes
- Imports when a dedicated approved update operation exists
