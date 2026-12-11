# AI Product Foundations (AIPF)

Source-controlled working area for the AIPF program while it remains in this
repository. The target Power Platform, Power Automate, and Microsoft 365
resources still belong to their configured tenant and environments.

## Layout

- `docs/`: durable AIPF design and review documents. Raw Confluence storage,
  conversion sidecars, and one-off publish files remain under `tmp/`.
- `copilot-studio/agents/`: Copilot Studio CLI agent projects.

## Current projects

### SCBTT Analyst Agent

- Project:
  `copilot-studio/agents/scbtt-analyst`
- Target environment: Patagonia TEST
- Environment ID: `dbbeacfa-8068-4567-9ac6-7ccf0a494921`
- Current state: local scaffold; no cloud deployment

The implementation plan and evaluation cases define the pilot boundary,
connector work, and eventual draft deployment sequence.

## Source-control safety

Commit agent instructions, skills, tool definitions, non-secret connection
references, environment IDs, implementation plans, and evaluations.

Do not commit:

- Access tokens, refresh tokens, passwords, or client secrets
- Connection strings or credentials
- User/session caches
- `.mcs` runtime cache files or change tokens
- Downloaded Confluence storage sidecars
- Query results or operational datasets

Cloud deployment and publishing are separate approved actions. Moving an
agent project into this folder does not create or modify a cloud agent.
