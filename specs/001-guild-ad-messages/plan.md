# Implementation Plan: Synchronized Guild Advertisement Messages

**Branch**: `001-guild-ad-messages` | **Date**: 2026-12-03 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/001-guild-ad-messages/spec.md`

## Summary

Add a guild-wide synchronized advertisement system for `<OO OO>` consisting of:
1. **Officer-authored synced message table (`ads`, `writers = "officer"`)** and **guild-wide shared Trade timer table (`ads_trade`, `writers = "anyone"`)** on the existing `ns.sync` engine, plus account-wide local timers (`db.global.ads.posted`) for `General` and `Party/Raid`.
2. **Host-testable model (`ns.ads`) and layout math (`ns.adsPanelLayout`)** for officer CRUD, active/postable queries, dual-scope post timers, drag-bar placement, edge snapping, and elapsed-time formatting.
3. **Officer-only editor tab (`Ads`)** in `MainWindow` (crown-prefixed, `order = 95`) to add, edit, toggle channels/active state, and delete messages.
4. **Compact floating posting panel (`ns.adsPanel`)** accessible to all `<OO OO>` members (default on for officer ranks 1–2, default off for regular members, toggled via Options General tab checkbox and `/oooo ads`), with one row per active postable message, color-coded channel buttons showing only `"post"` or elapsed time, hover tooltips with channel + full message, narrow drag bar on the smaller side (top/left), screen-edge snapping, and channel availability gating.

## Technical Context

**Language/Version**: Lua 5.1 (WoW: Forever runtime) with LuaLS type annotations; host tests run on Lua 5.4  
**Primary Dependencies**: Embedded Ace3 (`AceAddon-3.0`, `AceDB-3.0`, `AceGUI-3.0`, `AceConfig-3.0`, `AceComm-3.0`, `AceSerializer-3.0`, `CallbackHandler-1.0`, `LibStub`), `ns.sync`, `ns.guildState`, `ns.mainWindow`, `ns.optionsWindow`  
**Storage**: Account-wide `OOOOguildcompanionDB` — `db.global.sync.tables.ads`, `db.global.sync.tables.ads_trade`, `db.global.ads.posted` (schema v5), and `db.profile.ads` (`panelEnabled`, `panel`)  
**Testing**: Host unit & `fakenet` multi-replica sync tests (`lua Tests/sync_ads.lua`, `lua Tests/sync_migrate.lua`, `lua Tests/run_all.lua`), `luacheck` (0 warnings), plus two-account in-client verification on WoW: Forever  
**Target Platform**: World of Warcraft: Forever (patch 1.60.x, TOC `## Interface: 16001`), EU Normal (PvE), guild `OO OO`  
**Project Type**: World of Warcraft Lua addon  
**Performance Goals**: Instant local UI updates; `1s` `C_Timer.NewTicker` active only while floating panel is shown (zero `OnUpdate` polling); debounced editor refresh (`0.3s`, `2s` while typing); `ads` push delay `5s` / min interval `30s`; `ads_trade` push delay `2s` / min interval `10s`  
**Constraints**: Lua 5.1 only; 255-byte WoW chat limit; untrusted payload validation on both tables; `C_ChatInfo.SendChatMessage` called only from hardware button `OnClick` and guarded by `InChatMessagingLockdown`; no protected chat edit-box APIs; combat-safe non-protected frames  
**Scale/Scope**: 1 guild (`OO OO`), ~2–20 advertisement messages, 5 new source files under `Addon/Src/Ads/` + 1 new host test file + targeted integration updates

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Forever-Only & Guild-Scoped Target**: PASS — Targets only WoW: Forever (`16001`); sync, editor tab, and floating panel activate only inside `<OO OO>` via `ns.guildState`; no realm-name assumptions.
- **II. Lua 5.1 & Forever API Compliance**: PASS — Pure Lua 5.1 in `AdData.lua`, `Ads.lua`, and `AdsPanelLayout.lua`; game UI uses verified Forever APIs (`C_ChatInfo.SendChatMessage`, `C_ChatInfo.GetGeneralChannelLocalID`, `C_ChatInfo.InChatMessagingLockdown`, `C_Timer.NewTicker`, `BackdropTemplate`, `GameTooltip`). Unchecked live behaviors (e.g., Trade channel posting from button click) are explicitly listed for in-client verification in `quickstart.md`.
- **III. Untrusted Sync Input & Authority Boundaries**: PASS — Uses registered `OOOO` prefix via `ns.sync`; `ads` enforces `writers = "officer"` (only officer accounts write/push/serve pulls); `ads_trade` uses `writers = "anyone"` with strict integer timestamp validation; both validators enforce exact field sets; no protected `ChatFrame_OpenChat`/`ChatEdit_ActivateChat` calls.
- **IV. Combat Lockdown, Taint & Performance Discipline**: PASS — Both `AdsTab` and `AdsPanel` use non-protected frames, zero Blizzard frame taint, single event frame with handler table in `AdsPanel`, no `OnUpdate` polling (`C_Timer.NewTicker` only while shown), and debounced refreshes.
- **V. Modular Source, Typed Lua & Verified Quality**: PASS — All new files live under `Addon/Src/Ads/`, registered in `Addon/toc_template.toc`, follow LuaLS typing and style rules, separate pure logic (`AdData.lua`, `Ads.lua`, `AdsPanelLayout.lua`) from WoW UI (`AdsTab.lua`, `AdsPanel.lua`), and include `Tests/sync_ads.lua`, `Tests/sync_migrate.lua`, `luacheck`, and `.agents/project-map.md` updates.
- **Additional Constraints (Saved Variables, Packaging, UI)**: PASS — Schema v4 → v5 migration in `Database.lua` adds `db.global.ads.posted` safely without overwriting existing data; `AdsPanel` uses `BackdropTemplate` on `MEDIUM` strata; `Addon/Src/Ads/` is automatically packaged under `Src` in `release_tool.py`.

*Post-Phase 1 Re-check*: All gates remain PASS with zero violations.

## Project Structure

### Documentation (this feature)

```text
specs/001-guild-ad-messages/
├── plan.md              # This file (/speckit-plan command output)
├── research.md          # Phase 0 output (/speckit-plan command)
├── data-model.md        # Phase 1 output (/speckit-plan command)
├── quickstart.md        # Phase 1 output (/speckit-plan command)
├── contracts/
│   └── ads-api.md       # Phase 1 output (/speckit-plan command)
└── tasks.md             # Phase 2 output (/speckit-tasks command - NOT created by /speckit-plan)
```

### Source Code (repository root)

```text
Addon/
├── toc_template.toc             # Register Src\Ads\AdData.lua, Ads.lua, AdsPanelLayout.lua, AdsTab.lua, AdsPanel.lua
└── Src/
    ├── Database.lua             # Bump SCHEMA_VERSION 4 -> 5, add db.global.ads = { posted = {} }
    ├── Core.lua                 # Add profile.ads defaults, LuaLS namespace fields, start ns.ads & ns.adsPanel
    ├── Options/
    │   └── OptionsWindow.lua    # Add "Guild Ads" header & "Show floating advertisement panel" checkbox in General tab
    ├── Sync/
    │   └── SyncSession.lua      # Add ads = "guild ads" and ads_trade = "trade ad timers" to TABLE_TITLES
    └── Ads/
        ├── AdData.lua           # Schema, constants, validators, RegisterTable("ads" & "ads_trade")
        ├── Ads.lua              # Host-loadable model (officer CRUD, Postable/Active queries, local & Trade timers)
        ├── AdsPanelLayout.lua   # Pure Lua 5.1 layout math (formatElapsed, dragBarSide, snapToEdge, clampPosition)
        ├── AdsTab.lua           # Officer-only AceGUI tab in MainWindow (two-column list + editor)
        └── AdsPanel.lua         # Compact floating posting panel (drag bar, edge snap, channel buttons, tooltips, posting)

Tests/
├── sync_ads.lua                 # Host tests: AdData, Ads, AdsPanelLayout, officer authority, ads_trade convergence
└── sync_migrate.lua             # Update migration tests for SCHEMA_VERSION = 5

.luacheckrc                      # Add verified Forever globals (e.g., IsInGroup, GetChannelList) if needed
.agents/
└── project-map.md               # Document Src/Ads/* and Tests/sync_ads.lua
```

**Structure Decision**: Extends the established three-layer feature architecture (`*Data.lua`, `*.lua`, `*Tab.lua`) with a dedicated host-testable layout helper (`AdsPanelLayout.lua`) and a lightweight native `BackdropTemplate` HUD (`AdsPanel.lua`) so both business logic and geometry/snapping math are verified on host Lua before in-client testing.

## Complexity Tracking

No constitution violations — no exceptions required.
