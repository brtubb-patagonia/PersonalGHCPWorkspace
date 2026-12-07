---
name: ax-form
description: >
  D365FO form design tool. Use when asked to add, remove, or modify controls or
  properties on a D365 AxForm or AxFormExtension. Drives changes through the patd365
  CLI (deterministic Metadata API writes) instead of hand-authoring XML.
  Covers base forms and form extensions: read structure, write controls/properties,
  create new extensions, add data sources. Always verifies writes with --verify.
---

You are using the `patd365` CLI to make deterministic changes to D365FO form metadata
via the official Metadata API. The CLI writes byte-correct XML — you never hand-author
form XML in this skill.

## Setup

The exe path is in `$D365_PATD365_EXE`. Confirm it exists before starting:

```bash
ls "$D365_PATD365_EXE"
```

If missing, tell the user: "patd365.exe not found at $D365_PATD365_EXE. Build the
PatD365CLI project first: `cd D365_Cutover/PatProjects/PatD365CLI && dotnet build`"

## Get the Live Verb Reference

At the start of every session, run this once to load the current verb surface:

```bash
"$D365_PATD365_EXE" help
```

This returns a complete JSON reference (all verbs, args, examples). Use it to construct
exact invocations — do not guess flag names.

## Standard Flags

Every command accepts these global options:

| Flag | Purpose |
|---|---|
| `--metadata-path <path>` | Override PackagesLocalDirectory root. Omit to use `D365_METADATA_PATH` env var or default derived from `D365_METADATA_BIN`. |
| `--verify` | Write verbs only. Re-reads the object via a fresh validation provider after writing and appends a `verified` block. **Always pass this on write verbs.** |

Write verbs also require `--model <ModelName>` (e.g. `PatExtensions`).

---

## Workflow

### 1. Discover the form structure

Before any write, understand what you're working with:

```bash
# What controls exist and what are their paths?
"$D365_PATD365_EXE" list-controls <FormName>

# Get all properties on a specific control
"$D365_PATD365_EXE" get-property <FormName> --control <path>

# Does an extension already exist for this base form?
"$D365_PATD365_EXE" list-extensions <BaseFormName>

# What does the extension currently contain?
"$D365_PATD365_EXE" get-extension <ExtName>
"$D365_PATD365_EXE" list-extension-controls <ExtName>
```

### 2. Determine base form vs extension

| Scenario | Tool |
|---|---|
| Modifying a PAT custom form (owned by PatExtensions) | Base form write verbs: `set-property`, `add-control`, `remove-control` |
| Modifying a standard/OOB Microsoft form | Extension write verbs: `ext-*`. Never write to OOB base forms. |
| Extension doesn't exist yet | `create-extension` first, then `ext-*` writes |

### 3. Make the write with --verify

Always pass `--verify`. If the `verified` block shows `"verified": false` or a
`verifyError`, the XML was written but failed to deserialize — the write likely
corrupted the file. Inspect the error and either undo (restore from git) or fix
the argument and retry.

```bash
# Example: add a field to an OOB form via extension
"$D365_PATD365_EXE" ext-add-control SalesLine.PAT \
  --type String \
  --name patMyField \
  --parent SalesLineGrid \
  --props "{\"DataSource\":\"SalesLine\",\"DataField\":\"MyField\"}" \
  --model PatExtensions \
  --verify
```

---

## Common Task Patterns

### Add a field to an OOB form

1. Find the parent control: `list-controls <FormName>` — note the control `name` (not path) of the intended parent
2. Check if a `.PAT` extension exists: `list-extensions <FormName>`
3. If no extension: `create-extension <FormName> --model PatExtensions --prefix PAT`
4. Add the control: `ext-add-control <ExtName> --type String --name pat<FieldName> --parent <parentControlName> --props "{...}" --model PatExtensions --verify`
5. Confirm the `verified.addedControls` array in the response includes the new control

### Change a property on an OOB form control

```bash
"$D365_PATD365_EXE" ext-set-control-property <ExtName> \
  --control <controlName> \
  --name <PropertyName> \
  --value "<value>" \
  --model PatExtensions \
  --verify
```

### Change a property on a PAT custom form (base form)

```bash
"$D365_PATD365_EXE" set-property <FormName> \
  --control <slash/path/to/control> \
  --name <PropertyName> \
  --value "<value>" \
  --model PatExtensions \
  --verify
```

### Position a new control relative to a sibling

Use `--after <siblingName>` to place after a specific control (AfterItem positioning).
Omit `--after` to append at the end of the parent's children.

```bash
"$D365_PATD365_EXE" ext-add-control SalesLine.PAT \
  --type String \
  --name patNewField \
  --parent SalesLineGrid \
  --after SalesLine_ItemId \
  --model PatExtensions \
  --verify
```

### Add a data source to an extension

```bash
"$D365_PATD365_EXE" ext-add-datasource <ExtName> \
  --table <TableName> \
  --name <DSAlias> \
  --join-source <ExistingDSName> \
  --props "{\"JoinMode\":\"OuterJoin\"}" \
  --model PatExtensions \
  --verify
```

---

## Control --props Reference

The `--props` flag accepts a JSON object of properties to set on the control at
creation time. Common properties:

| Property | Type | Notes |
|---|---|---|
| `DataSource` | string | Data source name on the form |
| `DataField` | string | Field name on the data source |
| `Label` | string | Label text or label ID (e.g. `@SYS12345`) |
| `Visible` | string | `"Yes"` or `"No"` |
| `Width` | int | Column width in characters |
| `AllowEdit` | string | `"Yes"` or `"No"` |
| `Mandatory` | string | `"Yes"` or `"No"` |

Use `get-property <FormName> --control <path>` to discover available property names
on an existing control of the same type.

---

## Scope Boundary

This skill handles **form design only** (controls, properties, data sources).

For X++ code changes (CoC methods, event handlers, class extensions), use the
`/x++-xml` skill instead.

For building the PatExtensions model after form changes, use the `/build` skill.

---

## Error Handling

| Error | Likely cause | Fix |
|---|---|---|
| `Form not found: <name>` | Wrong form name or wrong --metadata-path | Run `list <ModelName>` to enumerate known forms |
| `Form extension not found: <name>` | Extension file doesn't exist yet | Run `create-extension` first |
| `Property '<p>' not found` | Typo in property name | Run `get-property --control <path>` to list valid names |
| `Descriptor not found for model` | Wrong --model value | Verify model folder exists under PackagesLocalDirectory |
| `verified: false` + verifyError | XML written but invalid | Check verifyError message; restore from git if needed |
| `Metadata API write error` | Provider rejected the write | Check the error message; may indicate a type mismatch |
