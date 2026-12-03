---

description: "Actionable, dependency-ordered task list for Synchronized Guild Advertisement Messages"
---

# Tasks: Synchronized Guild Advertisement Messages

**Input**: Design documents from `/specs/001-guild-ad-messages/`

**Prerequisites**: `plan.md`, `spec.md`, `research.md`, `data-model.md`, `contracts/ads-api.md`, `quickstart.md`

**Tests**: Host unit and `fakenet` multi-replica tests (`Tests/sync_ads.lua`, `Tests/sync_migrate.lua`) are included per project constitution (Principle V & Development Workflow Quality Gates).

**Organization**: Tasks are grouped by user story to enable independent implementation and testing of each story.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[Story]**: Which user story this task belongs to (`US1`, `US2`, `US3`, `US4`)
- Exact file paths are included in every task description.

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Wire addon load order, profile defaults, sync status titles, and luacheck globals for the new `Ads` feature module.

- [ ] T001 Register `Src\Ads\AdData.lua`, `Src\Ads\Ads.lua`, `Src\Ads\AdsPanelLayout.lua`, `Src\Ads\AdsTab.lua`, and `Src\Ads\AdsPanel.lua` in load order after `Src\Teams\TeamRosterTab.lua` in `Addon/toc_template.toc`
- [ ] T002 [P] Add `adData`, `ads`, `adsPanelLayout`, `adsTab`, `adsPanel` LuaLS fields to `OOOONamespace`, add `OOOOGlobalAdsStore` / `OOOOAdsProfileSettings` classes, and add `profile.ads` defaults (`db.profile.ads.panelEnabled` and `db.profile.ads.panel` per `data-model.md`) in `Addon/Src/Core.lua`
- [ ] T003 [P] Add `ads = "guild ads"` and `ads_trade = "trade ad timers"` entries to `session.TABLE_TITLES` in `Addon/Src/Sync/SyncSession.lua`
- [ ] T004 [P] Add verified Forever globals (`IsInGroup`, `GetChannelList`) to `stds.wow.read_globals` in `.luacheckrc`

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Schema migration for local post timestamps and the pure Lua data/validation/table-registration module required by all user stories.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete.

- [ ] T005 Bump `database.SCHEMA_VERSION` from `4` to `5` and add migration step `[5]` initializing `db.global.ads.posted` (per `data-model.md`) in `Addon/Src/Database.lua`
- [ ] T006 Update migration assertions for `SCHEMA_VERSION = 5` and `db.global.ads.posted` in `Tests/sync_migrate.lua`
- [ ] T007 [P] Implement `ns.adData` (`TABLE`, `TRADE_TABLE`, `MAX_TEXT`, `CHANNELS`, `isId`, `isText`, `cleanText`, `validate`, `validateTrade`) enforcing `OOOOAdPayload.t`, `OOOOAdPayload.pr`, `OOOOAdPayload.g`, `OOOOAdPayload.tr`, `OOOOAdPayload.a`, and `OOOOAdTradePayload.t` constraints (per `data-model.md` and `contracts/ads-api.md`) and register both `ads` (`writers = "officer"`) and `ads_trade` (`writers = "anyone"`) via `ns.sync:RegisterTable` in `Addon/Src/Ads/AdData.lua`

**Checkpoint**: Foundation ready — `Database.migrate` v5 and `ns.adData` synced table definitions are in place; user story implementation can begin.

---

## Phase 3: User Story 1 - Officers Create and Manage Guild Advertisement Messages (Priority: P1) 🎯 MVP

**Goal**: Officers of `<OO OO>` can add, edit, toggle channel checkboxes and active/hidden status, and delete two or more advertisement messages in an officer-only `MainWindow` tab, persisted across reloads.

**Independent Test**: Log in on an officer character (or run host CRUD tests), create 2+ messages with different text, channel flags, and active/hidden states, edit one, delete one, and verify persistence and non-officer invisibility/refusal.

### Implementation for User Story 1

- [ ] T008 [US1] Implement `ns.ads` model (`new`, `Start`, `Get`, `List`, `Count`, `Create`, `Update`, `SetActive`, `Delete`) enforcing officer-only writes and `OOOOAdPayload.t`, `OOOOAdPayload.pr`, `OOOOAdPayload.g`, `OOOOAdPayload.tr`, `OOOOAdPayload.a` (per `data-model.md` and `contracts/ads-api.md`) in `Addon/Src/Ads/Ads.lua`
- [ ] T009 [US1] Call `ns.ads.Start()` in `addon:OnEnable()` before `ns.syncSession.Start()` in `Addon/Src/Core.lua`
- [ ] T010 [US1] Implement officer-only `MainWindow` tab `ns.adsTab` (`id = "ads"`, crown-prefixed title, `order = 95`, `IsVisible = ns.sync:IsOfficer`, `OOOOColumns` two-column list + editor form with `N / 255` counter, `Party / Raid`, `General`, `Trade`, `Active` checkboxes, `Save`, two-click `Delete`, debounced refresh while not typing, `|` display escaping) per `contracts/ads-api.md` in `Addon/Src/Ads/AdsTab.lua`
- [ ] T011 [P] [US1] Create `Tests/sync_ads.lua` with host tests for `AdData.cleanText`, `AdData.validate`, `AdData.validateTrade`, `Ads` officer CRUD (`Create`, `Update`, `SetActive`, `Delete` with 2+ messages and deletion of last message), and non-officer write refusals (`"not an officer"`)

**Checkpoint**: User Story 1 (MVP) is complete and independently testable via host tests and officer login.

---

## Phase 4: User Story 2 - Officer-Authoritative Synchronization to All Guild Members (Priority: P1)

**Goal**: Officer edits, toggles, and deletions propagate automatically to all `<OO OO>` guild members while ensuring only officer accounts can push updates or serve as sync sources for `ads`.

**Independent Test**: Run `fakenet` multi-replica tests with officer and non-officer replicas (plus two-account client test) verifying live propagation, offline catch-up from an officer, concurrent officer edit convergence, tombstone deletion propagation, and rejection of non-officer writes/sources.

### Implementation for User Story 2

- [ ] T012 [US2] Add `fakenet` multi-replica synchronization tests in `Tests/sync_ads.lua` verifying: officer→member live push/pull convergence for `ads`, offline member catch-up from online officer, concurrent edits by two officers, tombstone deletion propagation, rejection of non-officer push/delta/source offers, and no pull when only non-officer peers are online

**Checkpoint**: User Stories 1 and 2 are verified end-to-end on host `fakenet` replicas.

---

## Phase 5: User Story 3 - Active vs. Hidden Visibility and Channel Tagging (Priority: P2)

**Goal**: Active messages with their channel flags are exposed via clean read-only queries while hidden messages remain visible only to officers.

**Independent Test**: Create active and hidden messages with distinct channel subsets and verify `Active()`, `Active(channel)`, `Postable()`, and `List(false)` return only active messages with exact channel flags while `List(true)` includes hidden messages.

### Implementation for User Story 3

- [ ] T013 [US3] Implement `Active(channel)` and `Postable()` read-only query methods on `ns.ads` (per `contracts/ads-api.md`, deterministic ascending `id` order, excluding `active == false` and 0-channel messages from `Postable()`) in `Addon/Src/Ads/Ads.lua`
- [ ] T014 [US3] Add host unit tests for `List(false)`/`List(true)`, `Active(nil|"partyRaid"|"general"|"trade"|"unknown")`, `Postable()`, and hiding/re-activating messages in `Tests/sync_ads.lua`

**Checkpoint**: Active vs. hidden visibility and channel tagging queries are complete and verified.

---

## Phase 6: User Story 4 - Compact Floating Posting Panel (Priority: P2)

**Goal**: Provide a small, floating posting panel accessible to all `<OO OO>` members (default on for officer ranks 1–2, default off for regular members, with an Options checkbox and `/oooo ads` toggle), displaying one row per active postable message, color-coded channel buttons showing only `"post"` or elapsed time (local for `Party/Raid` & `General`, guild-synced per message for `Trade`), hover tooltips with channel + full text, narrow drag bar on the smaller side (top/left), and screen-edge snapping.

**Independent Test**: Verify `AdsPanelLayout` and dual-scope timer tests on host Lua, then test in-client on officer and non-officer accounts for rank defaults, Options toggle, drag-bar placement, edge snapping, channel availability dimming, tooltips, chat posting, and `Trade` timer sync.

### Implementation for User Story 4

- [ ] T015 [P] [US4] Implement pure Lua 5.1 layout and formatting helpers `ns.adsPanelLayout` (`formatElapsed`, `dragBarSide`, `snapToEdge`, `clampPosition`) per `contracts/ads-api.md` in `Addon/Src/Ads/AdsPanelLayout.lua`
- [ ] T016 [US4] Implement post timestamp tracking (`LastPosted`, `RecordPost`, `PruneLocalTimers`) on `ns.ads` using `db.global.ads.posted` for `partyRaid`/`general` and `ads_trade` (`OOOOAdTradePayload.t` per `data-model.md`) for `trade` in `Addon/Src/Ads/Ads.lua`
- [ ] T017 [US4] Implement compact floating panel `ns.adsPanel` (`Start`, `IsEnabled`, `SetEnabled`, `Refresh`, `UpdateTimers`, `UpdateAvailability`, `Post`) using a native `BackdropTemplate` frame, narrow drag bar positioned via `dragBarSide`, screen-edge snapping persisted to `db.profile.ads.panel` (per `data-model.md`), color-coded channel buttons in fixed order (`partyRaid`, `general`, `trade`), channel availability checks (`IsInRaid`, `IsInGroup`, `C_ChatInfo.GetGeneralChannelLocalID`, `GetChannelList`, `C_ChatInfo.InChatMessagingLockdown`), `GameTooltip` with channel + sanitized full text, `C_ChatInfo.SendChatMessage` on click, `1s` `C_Timer.NewTicker` only while shown, single event frame with handler table, rank-based default visibility (`db.profile.ads.panelEnabled` per `data-model.md`), and `/oooo ads` slash command in `Addon/Src/Ads/AdsPanel.lua`
- [ ] T018 [P] [US4] Add `"Guild Ads"` header and `"Show floating advertisement panel"` toggle checkbox wired to `ns.adsPanel:IsEnabled()` / `ns.adsPanel:SetEnabled(value)` to the General tab in `Addon/Src/Options/OptionsWindow.lua`
- [ ] T019 [US4] Call `ns.adsPanel.Start()` in `addon:OnEnable()` in `Addon/Src/Core.lua`
- [ ] T020 [US4] Add host tests in `Tests/sync_ads.lua` for `AdsPanelLayout` (`formatElapsed`, `dragBarSide`, `snapToEdge`, `clampPosition`) and dual-scope timers (local `partyRaid`/`general` isolation vs. guild-synced per-message `ads_trade` convergence across officer and member replicas on `fakenet`)

**Checkpoint**: All 4 user stories are complete and independently verified on host Lua.

---

## Phase 7: Polish & Cross-Cutting Concerns

**Purpose**: Documentation, static analysis, full host regression, and packaging verification.

- [ ] T021 [P] Document `Addon/Src/Ads/*` (`AdData.lua`, `Ads.lua`, `AdsPanelLayout.lua`, `AdsTab.lua`, `AdsPanel.lua`) and `Tests/sync_ads.lua` in `.agents/project-map.md`
- [ ] T022 Run `luacheck . --codes` and fix any warnings until 0 warnings are reported across the repository
- [ ] T023 Run `lua Tests/run_all.lua` and verify 100% of host test suites pass
- [ ] T024 Run `python scripts/release_tool.py --dst="F:\SSDGames\World of Warcraft\_forever_\Interface\AddOns" install` to verify TOC generation and packaging, and report the live in-client checks from `specs/001-guild-ad-messages/quickstart.md`

---

## Dependencies & Execution Order

### Phase Dependencies

- **Phase 1 (Setup)**: No dependencies — can start immediately.
- **Phase 2 (Foundational)**: Depends on Phase 1 — **blocks all user stories**.
- **Phase 3 (US1 — Officer Editor & CRUD, P1)**: Depends on Phase 2.
- **Phase 4 (US2 — Officer-Authoritative Sync, P1)**: Depends on Phase 3 (`Ads.lua` & `Tests/sync_ads.lua`).
- **Phase 5 (US3 — Active/Hidden & Channel Queries, P2)**: Depends on Phase 3 (`Ads.lua`).
- **Phase 6 (US4 — Floating Compact Posting Panel, P2)**: Depends on Phase 5 (`Postable()` query).
- **Phase 7 (Polish)**: Depends on Phases 3–6 completion.

### Parallel Opportunities

- **Phase 1**: `T002`, `T003`, `T004` can run in parallel (distinct files: `Core.lua`, `SyncSession.lua`, `.luacheckrc`).
- **Phase 2**: `T007` (`AdData.lua`) can run in parallel with `T005` + `T006` (`Database.lua` + `sync_migrate.lua`).
- **Phase 3**: `T010` (`AdsTab.lua`) and `T011` (`Tests/sync_ads.lua`) can run in parallel once `T008` (`Ads.lua`) is written.
- **Phase 6**: `T015` (`AdsPanelLayout.lua`) and `T018` (`OptionsWindow.lua`) can run in parallel with `T016` (`Ads.lua` timers) before `T017` (`AdsPanel.lua`) integrates them.

### Parallel Example: Phase 6 (User Story 4)

```text
Parallel batch 1:
- T015 [P] [US4] Implement Addon/Src/Ads/AdsPanelLayout.lua
- T016 [US4] Add LastPosted / RecordPost / PruneLocalTimers to Addon/Src/Ads/Ads.lua
- T018 [P] [US4] Add Guild Ads toggle to Addon/Src/Options/OptionsWindow.lua

Sequential integration:
- T017 [US4] Implement Addon/Src/Ads/AdsPanel.lua
- T019 [US4] Start ns.adsPanel in Addon/Src/Core.lua
- T020 [US4] Add layout & dual-scope timer sync tests to Tests/sync_ads.lua
```

## Implementation Strategy

### MVP First (User Stories 1 & 2)

1. Complete Phase 1 (Setup) + Phase 2 (Foundational).
2. Complete Phase 3 (US1: Officer CRUD + `AdsTab`) and Phase 4 (US2: Officer-authoritative sync tests).
3. Validate with `luacheck` and `lua Tests/sync_ads.lua` — at this point officers can create/edit/delete synced guild ads and all members receive them.

### Incremental Delivery

1. Add Phase 5 (US3: `Active(channel)` & `Postable()` queries).
2. Add Phase 6 (US4: `AdsPanelLayout` + `AdsPanel` floating HUD + Options checkbox + `ads_trade` timer sync).
3. Complete Phase 7 (Polish: `project-map.md`, `luacheck`, `Tests/run_all.lua`, `release_tool.py install`, and live two-account client verification).
