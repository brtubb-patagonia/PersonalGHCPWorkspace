---
name: d365-development
description: Use for D365FO implementation across CHE and UDE. Explains repository ownership, the split between Microsoft OOB metadata and tracked custom/ISV models, and which build/configuration paths to use.
---

# D365FO Development Across CHE and UDE

Use this before modifying or building D365FO metadata. The implementation
repository owns Patagonia and tracked ISV model source; it does not own the
Microsoft out-of-box source.

## Detect the Active Mode

Do not infer CHE versus UDE from URLs, repo paths, or the presence of a model
folder. Run the shared detector:

```powershell
. ".\scripts\lib-config.ps1"
Get-D365DevelopmentMode -Required
```

The configured legacy registry indicator is:

```text
HKLM\SOFTWARE\Microsoft\Dynamics\AX\Development
CompatibilityMode
```

Interpretation:

| `CompatibilityMode` | Development environment |
|---|---|
| `0` | UDE |
| `1` | CHE |

Current UDE installs can omit that legacy key. The detector then checks
`HKCU\SOFTWARE\Microsoft\Dynamics\AX7\Development\Configurations` for the
selected `CurrentMetadataConfig` JSON and matching `FrameworkDirectory`. It
accepts the current configuration as UDE only when the file exists and reports
runtime host type `4`.

The legacy marker is evaluated first and wins in a mixed installation. A CHE
may retain `CurrentMetadataConfig`, `FrameworkDirectory`, and UDE runtime
packages even though its active development mode is still CHE.

For UDE, the detector result directly exposes the selected roots:

- `FrameworkDirectory` and `ReferencePackagesPaths`: Microsoft OOB/reference
  packages
- `ModelStoreFolder` and `DebugSourceFolder`: tracked custom/ISV source
- `RuntimePackagesDirectory`: active UDE runtime package symlink directory
- `XppConfigPath`: selected XPP configuration used to resolve those paths

If neither detection path is valid, stop and have the user verify the active
D365 development installation. Do not silently select a mode from directory
names.

## Repository Ownership

The D365 repository contains:

- `PatExtensions` as the primary customization model
- Other tracked Patagonia and third-party model folders under
  `PackagesLocalDirectory`
- Visual Studio projects and solutions under `PatProjects`
- Build files under `Build`
- Custom scripts under `Scripts`

All new Patagonia extensions go in `PatExtensions`. Never modify Microsoft OOB
model source directly.

Tracked Patagonia models include:

- `PatExtensions`
- `TAS-PatExtensions`
- `VPEDIAX7-PatExtension`

Other tracked model folders are third-party or ISV packages. All remaining
models are Microsoft out-of-box and ignored by Git.

## CHE Layout

A Cloud Hosted Environment uses a combined metadata root, normally:

```text
K:\AosService\PackagesLocalDirectory\
```

Microsoft OOB, Patagonia custom, and ISV model folders can coexist there.
`git status` and the repository `.gitignore`, not filesystem presence, determine
which models are owned by source control.

Typical active configuration:

```text
D365_METADATA_BIN=C:\...\PackagesLocalDirectory\bin
```

On a CHE, the development configuration is read from
`DynamicsDevConfig.xml` and its active registry `DefaultConfig`.

## UDE Layout

A Unified Developer Environment deliberately separates the installed runtime
and custom source:

```text
%LOCALAPPDATA%\Microsoft\Dynamics365\10.x...\PackagesLocalDirectory\bin
%LOCALAPPDATA%\Microsoft\Dynamics365\RuntimeSymLinks\<ude>\PackagesLocalDirectory
```

Microsoft OOB models live in the local Dynamics 365 installation/runtime
layout and are not part of the D365 Git checkout. The tracked custom and ISV
source remains in:

```text
<D365_Cutover repo>\PackagesLocalDirectory\
```

The active UDE X++ configuration lives under:

```text
%LOCALAPPDATA%\Microsoft\Dynamics365\XPPConfig\<active-name>.json
```

Use the active registry/XPP configuration to resolve the OOB root. Do not copy
OOB models into Git merely because they are needed for compilation or XRef.

## Working Rules

1. Resolve the external D365 repo from `personal.code-workspace`.
2. Read that repo's `CLAUDE.md` and current local skill guidance before coding.
3. Identify whether the task targets `CHE`, `UDE`, or another hosted sandbox.
4. Treat Git-tracked model folders as custom/ISV source.
5. Treat installed Microsoft model folders as read-only reference/OOB metadata.
6. Add Patagonia customizations to `PatExtensions`, normally as:
   - new `pat*` objects
   - table/form extensions
   - class extensions or Chain of Command
   - event handlers where extension points require them
7. Do not hand-edit OOB base objects.
8. For a standard form, table, or class, extend it from `PatExtensions`.
9. Run the owning D365 repository's build or dev-loop tooling after each change.
10. Confirm generated bin, XPP metadata, labels, and report artifacts remain
    excluded unless that model's documented policy explicitly tracks them.

## Choosing Metadata Paths

First call `Get-D365DevelopmentMode -Required`. Then use `config/tooling.json`
and the D365 repo's local environment helper rather than hard-coding one path
for every machine.

- OOB binaries/tooling: active Dynamics 365 AppData runtime on UDE, combined
  metadata root on CHE.
- Custom source: `<D365_Cutover>\PackagesLocalDirectory`.
- Primary model: `<D365_Cutover>\PackagesLocalDirectory\PatExtensions`.
- Build output: temporary, generated, or ignored model output as directed by
  the owning repo.

If `D365_METADATA_BIN` exists but the custom model is not found, do not assume
the environment is missing. On UDE, the OOB binary root and custom source root
are intentionally different locations.

## Verification

Before editing:

- Confirm the active UDE/CHE configuration.
- Confirm the PatExtensions source directory exists in Git.
- Confirm the target object is not an OOB model object being edited directly.

After editing:

- Build PatExtensions with the D365 repo's supported build skill/script.
- Verify extension metadata deserializes where the tooling supports `--verify`.
- Inspect `git status` to ensure only intentional source files changed.

