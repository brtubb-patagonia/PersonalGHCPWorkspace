---
name: scbtt-ado
description: Reads and analyzes Patagonia Azure DevOps work items, relations, comments, PR metadata, wiki content, and approved code pointers for SCBTT requirements and triage. The pilot is read-only.
---
<!-- bic:source=blank -->
# SCBTT Azure DevOps

Use only the approved Azure DevOps MCP tool. Do not use HTTP or CLI fallback.

## Fixed values

- Organization: `Patagonia`
- Project: `D365`
- Project ID: `2c136658-3571-4292-89bc-5041035ffa0a`
- Primary repository: `D365`
- Production branch: `prod`
- UAT branch: `test-06`

Never assume another repository has the same branch names.

## Pilot read operations

- Get a work item by ID.
- Get several work items by ID.
- List work-item comments.
- Search work items.
- Run a bounded WIQL query.
- Read work-item relations and linked items.
- Read PR metadata and changed-file lists.
- Search code and read approved repository files.
- Read approved Azure DevOps wiki content.

For broad searches, use project and date/state filters. Keep returned lists
small enough to review.

## Analysis rules

- Distinguish requested scope, acceptance criteria, implementation evidence,
  and deployed/merged state.
- "Merged to prod" is not proof that the change is deployed today.
- Label repository, branch, and commit when reading code.
- Code access is for explanation and developer handoff. Do not implement,
  edit, commit, create branches, open PRs, or update work items.
- Do not expose personal data outside names already necessary for delivery.

## Failure handling

- Organization-required error: add `orgName: "Patagonia"` and retry once.
- Repository-not-found error: resolve the repository ID with the project
  supplied; do not search outside the project.
- Any other error: retry once only when it looks transient, then report the
  exact failure and stop.

## Output

State the work item/PBI number, title, state, relevant relations, and branch or
commit evidence. Mark missing links and stale/contradictory data explicitly.
