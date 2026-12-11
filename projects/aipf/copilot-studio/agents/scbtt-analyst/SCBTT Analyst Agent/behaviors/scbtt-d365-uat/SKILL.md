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

- Use `D365 UAT - Dynamic entity discovery` first when the exact entity,
  field names, key order, action contract, or read-only status is unknown.
- Discover and confirm the entity set name, public fields, key fields in key
  order, required fields, data types, and supported actions from live D365 UAT
  metadata. Do not maintain or guess an entity-specific key recipe.
- Use approved public entities/data contracts only.
- OData property names are case-sensitive. Copy field names exactly from the
  discovered entity schema.
- For a single-record connector call, serialize every discovered key value
  comma-separated in metadata key order. Do not pass an unrelated RecId or
  `ItemInternalId`, and do not pass an OData-formatted key expression to the
  connector.
- If metadata discovery is unavailable or incomplete, use a bounded list
  query with explicit filters to resolve the record. Do not improvise a key.
- Filter company, business ID, and time/modified date.
- Return only needed fields and at most 20 sample rows.
- Label every result `D365 UAT`.
- Do not treat UAT data as production fact.
- A full single-record response can include customer, contact, and address
  fields even when the requested business question is limited. Summarize only
  necessary non-sensitive fields and never reproduce those personal fields.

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
