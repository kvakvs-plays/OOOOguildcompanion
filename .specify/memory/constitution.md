<!--
Sync Impact Report
- Version change: template → 1.0.0
- Modified principles:
  - [PRINCIPLE_1_NAME] → I. Forever-Only & Guild-Scoped Target
  - [PRINCIPLE_2_NAME] → II. Lua 5.1 & Forever API Compliance
  - [PRINCIPLE_3_NAME] → III. Untrusted Sync Input & Authority Boundaries
  - [PRINCIPLE_4_NAME] → IV. Combat Lockdown, Taint & Performance Discipline
  - [PRINCIPLE_5_NAME] → V. Modular Source, Typed Lua & Verified Quality
- Added sections:
  - Additional Constraints
  - Development Workflow & Quality Gates
- Removed sections: None
- Follow-up TODOs: None
-->

# OOOOguildcompanion Constitution

## Core Principles

### I. Forever-Only & Guild-Scoped Target
The addon MUST target exclusively **World of Warcraft: Forever** (patch 1.60.x, TOC `## Interface: 16001`) for the single guild **OO OO** on the EU Normal (PvE) mega-realm. Classic Era, TBC, and Retail TOC files or code paths MUST NOT be added. Guild features MUST activate only after `PLAYER_GUILD_UPDATE` or `GUILD_ROSTER_UPDATE` confirms membership in `OO OO`; characters outside the guild receive a single notice and no guild features. Features MUST NOT rely on realm name suffixes, and character names MUST NOT be split on whitespace (Forever characters have first and last names separated by a space).

### II. Lua 5.1 & Forever API Compliance
All addon code MUST remain valid Lua 5.1 with WoW additions (no `goto`, `//`, bitwise operators, `bit32`, `_ENV`, `require`, `dofile`, `loadfile`, `io`, or `os`; use the `bit` library and the shared addon namespace `local addonName, ns = ...`). Code MUST use verified Forever (Retail 12.x-architecture) APIs (`C_Spell`, `C_Item`, `C_AddOns`, `C_TradeSkillUI`, `PlaySound` with `SOUNDKIT`) and MUST NOT use removed globals, `COMBAT_LOG_EVENT_UNFILTERED`, or unverified `C_` functions. Any value that can be a Midnight secret value MUST be guarded with `issecretvalue` before comparison, branching, concatenation, or printing. Unknown events MUST be checked with `C_EventUtils.IsEventValid`.

### III. Untrusted Sync Input & Authority Boundaries
Addon-to-addon communication MUST use the single registered prefix (`OOOO`) on `GUILD` and `WHISPER` channels, include a protocol version in every message, and whisper only to members shown online in the guild roster. Every message received from another guild member MUST be treated as untrusted input: validate types, ranges, and sender authority (e.g., officer rank checks against the guild roster) on receipt, and NEVER execute received text as code. Protected chat or UI actions (such as `ChatFrame_OpenChat` or `ChatEdit_ActivateChat`) MUST NOT be called programmatically.

### IV. Combat Lockdown, Taint & Performance Discipline
Protected frame operations (show, hide, move) MUST check `InCombatLockdown()` and defer to `PLAYER_REGEN_ENABLED` when in combat. Blizzard frames MUST NOT be tainted; use `hooksecurefunc` when hooking is necessary, and name frames only when external `_G` access is required. Event handling MUST use one event frame with a handler table keyed by event name rather than `if`/`elseif` chains, prefer `RegisterUnitEvent` when units are known, avoid `OnUpdate` polling when an event exists (and throttle when required), and reuse tables (`wipe`) in hot paths.

### V. Modular Source, Typed Lua & Verified Quality
All addon Lua source files MUST live under `Addon/Src/` and be registered in `Addon/toc_template.toc` (never edit the generated `OOOOguildcompanion.toc`). Every file MUST start with `local addonName, ns = ...`, use local-by-default declarations, 2-space indentation without tabs, lines up to 120 characters, and LuaLS type annotations (`---@class`, `---@param`, `---@return`) with doc comments on public or non-obvious functions. Pure logic MUST be separated from WoW API calls so it is testable under host Lua (`Tests/`).

## Additional Constraints

- **Saved Variables**: Declare in `toc_template.toc`, read/initialize only on `ADDON_LOADED` for this addon (never at file scope), and migrate schemas via an explicit version field without silently overwriting user data.
- **Packaging & Release**: `scripts/release_tool.py` packages only entries listed in `COPY_DIRS` and `COPY_FILES`; any new top-level entry in `Addon/` MUST be registered there. `CHANGELOG.md` MUST preserve its structured format (`## <version> (<date>)`, `### <title>`, `**bold heading**` items) because `release_tool.py` generates `Src/Changelog/ChangelogData.lua` from it.
- **UI Conventions**: Frames with backdrops MUST use `BackdropTemplate`, normal UI MUST NOT use `TOOLTIP` strata, and third-party libraries MUST be embedded and accessed via `LibStub` (`embeds.xml` lists only libraries in active use).

## Development Workflow & Quality Gates

- **Static Analysis**: `luacheck` MUST report 0 warnings against `.luacheckrc`. New WoW API globals MUST be added to `stds.wow` in `.luacheckrc` only after verifying they exist on Forever.
- **Host Unit Tests**: `lua Tests/run_all.lua` MUST pass before completing any feature or fix. Because host tests run on Lua 5.4 without the WoW client, every change MUST also explicitly list what requires live in-client verification (e.g., `/reload` and multi-account testing on Forever).
- **Project Map**: `.agents/project-map.md` MUST be kept up to date when adding or moving directories or source files.
- **Commits**: Commit messages MUST NOT include a `Co-Authored-By` line.

## Governance

This constitution supersedes ad-hoc practices for planning, specification, and implementation within `OOOOguildcompanion`. All feature plans (`plan.md`) MUST include a Constitution Check verifying compliance with Core Principles I–V and Additional Constraints; any justified exception MUST be documented explicitly. Amendments follow semantic versioning (MAJOR for incompatible principle changes/removals, MINOR for new principles or material expansions, PATCH for clarifications) and require updating `Last Amended` and the Sync Impact Report. Runtime development guidance and verified Forever API facts live in `AGENTS.md`.

**Version**: 1.0.0 | **Ratified**: 2026-12-03 | **Last Amended**: 2026-12-03
