# Research: Synchronized Guild Advertisement Messages

**Feature**: [spec.md](./spec.md) | **Date**: 2026-12-03

## 1. Sync Engine Integration & Dual-Table Authority

- **Decision**: Register two synced tables via `ns.sync:RegisterTable`:
  1. `ads` (`writers = "officer"`, `keyKind = "free"`, `schema = 1`, `maxRecordBytes = 512`, `maxAge = nil`, `policy = { when = "nocombat", pushDelay = 5, minInterval = 30 }`) — holds the officer-authored advertisement messages.
  2. `ads_trade` (`writers = "anyone"`, `keyKind = "free"`, `schema = 1`, `maxRecordBytes = 64`, `maxAge = nil`, `policy = { when = "nocombat", pushDelay = 2, minInterval = 10 }`) — holds the guild-wide shared `Trade` last-post timestamp per `messageId`.
- **Rationale**:
  - `ads` uses the existing protected officer-table semantics (`writers = "officer"`, verified by `Tests/sync_officer.lua`): only officers (`ns.OFFICER_RANKS = { [0] = true, [1] = true }`) can write locally, push, or serve as pull sources; non-officer members receive read-only updates and cannot tamper with messages.
  - Because *any* `<OO OO>` guild member may enable the floating posting panel and post an ad to `Trade`, Trade post timestamps cannot live in the officer-only `ads` table. A dedicated `ads_trade` table with `writers = "anyone"` lets any guild member publish `{ t = serverTime }` under `messageId`, with `SyncStore` last-writer-wins ensuring the most recent guild Trade post converges across all members.
  - `General` and `Party/Raid` post timestamps are personal per player (layers and groups differ per player), so they are stored locally in account-wide saved variables (`db.global.ads.posted[messageId][channel]`) with zero sync traffic.
  - Add `ads = "guild ads"` and `ads_trade = "trade ad timers"` to `ns.syncSession.TABLE_TITLES` for clear sync status text.
- **Alternatives considered**:
  - *Storing Trade timestamps inside `ads`*: Rejected because non-officer members cannot write to an `officer` table.
  - *Single global Trade timestamp key*: Rejected per clarification — Trade timers are tracked per message row so each ad has its own Trade cadence.

## 2. Persistence & Schema Migration

- **Decision**:
  - Bump `ns.database.SCHEMA_VERSION` from `4` to `5` in `Addon/Src/Database.lua` to initialize `db.global.ads = { posted = {} }` for account-wide local post timestamps (`General` and `Party/Raid`).
  - Add `profile.ads` defaults in `Addon/Src/Core.lua`:
    - `panelEnabled = nil` (`nil` = inherit rank default: `true` for `ns.OFFICER_RANKS` / top ranks 1–2, `false` for regular members; explicit `true`/`false` when toggled in Options).
    - `panel = {}` (persisted `{ edge, x, y }` screen-edge snap state and position).
- **Rationale**: Matches the exact migration pattern used for `db.global.mentions` (v3) and `db.global.gamble` (v4) in `Database.lua`, and preserves user data without overwriting existing saved variables.
- **Alternatives considered**:
  - *Storing local timers in `db.profile`*: Rejected because `db.global` is where account-wide cross-character state (`sync`, `mentions`, `gamble`) lives, ensuring timers stay consistent across alts on the same account.

## 3. WoW: Forever Chat Posting & Channel Detection APIs

- **Decision**: Use Forever's verified `C_ChatInfo` APIs (confirmed in `BlizzardInterfaceCode/Interface/AddOns/Blizzard_APIDocumentationGenerated/ChatInfoDocumentation.lua`):
  - **Sending**: `C_ChatInfo.SendChatMessage(text, chatType, nil, target)` called directly from the posting button's `OnClick` hardware event handler, guarded by `not (C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown())`.
  - **Party/Raid detection**: `IsInRaid()` → `"RAID"`; else `IsInGroup()` → `"PARTY"`; else unavailable.
  - **General channel detection**: `C_ChatInfo.GetGeneralChannelLocalID()` returns the local channel number (e.g., `1`) when joined to General, or `nil` when unavailable. Send via `C_ChatInfo.SendChatMessage(text, "CHANNEL", nil, tostring(localID))`.
  - **Trade channel detection**: Scan joined channels (`GetChannelList()` / `C_ChatInfo.GetChannelInfoFromIdentifier`) to locate the active Trade channel's local channel index (`zoneChannelID == 2`, or matching localized Trade name fallback). Send via `C_ChatInfo.SendChatMessage(text, "CHANNEL", nil, tostring(localID))`.
  - **Availability refresh events**: Listen on one event frame with a handler table for `GROUP_ROSTER_UPDATE`, `CHANNEL_UI_UPDATE`, `ZONE_CHANGED_NEW_AREA`, `PLAYER_ENTERING_WORLD` (checking `C_EventUtils.IsEventValid` for any uncertain channel event).
- **Rationale**: Calling `C_ChatInfo.SendChatMessage` from a button `OnClick` uses a genuine user hardware event and never touches protected chat edit-box APIs (`ChatFrame_OpenChat`, `ChatEdit_ActivateChat`). Checking availability up front disables/dims buttons cleanly so timers never reset on unavailable channels.
- **Client verification required**: Verify on the live WoW: Forever client that `C_ChatInfo.SendChatMessage` succeeds for `"CHANNEL"` (General/Trade) and `"PARTY"`/`"RAID"` from a button `OnClick`, and that `GetChannelList()` / `C_ChatInfo.GetGeneralChannelLocalID()` accurately reflect Trade availability when entering/leaving a city.

## 4. Officer Editor UI & Options Integration

- **Decision**:
  - **Officer Editor**: Add an officer-only tab (`id = "ads"`, `title = CROWN .. "Ads"`, `order = 95`, `IsVisible = function() return ns.sync:IsOfficer() end`) to `ns.mainWindow` (`Addon/Src/Ads/AdsTab.lua`) using AceGUI-3.0 and the `OOOOColumns` two-column layout from `TeamRosterTab.lua`.
  - **Options Checkbox**: Add a `"Guild Ads"` header and `"Show floating advertisement panel"` toggle checkbox to the General tab in `Addon/Src/Options/OptionsWindow.lua`, wired to `ns.adsPanel:IsEnabled()` / `ns.adsPanel:SetEnabled(value)` (and `/oooo ads` slash command to toggle).
- **Rationale**: Follows existing `MainWindow` officer-tab conventions (`TeamRosterTab.lua` at `order = 90`) and `OptionsWindow.lua` General tab section layout (`Mentions`, `Teams`).

## 5. Floating Compact Panel Architecture, Drag Bar & Snapping

- **Decision**:
  - Build `Addon/Src/Ads/AdsPanel.lua` on a lightweight native `CreateFrame("Frame", nil, UIParent, "BackdropTemplate")` (non-protected, `MEDIUM` strata) instead of an AceGUI window so the panel stays ultra-compact with zero titlebar/status chrome.
  - Extract pure geometry, edge-snapping, drag-bar placement, and elapsed-time formatting into `Addon/Src/Ads/AdsPanelLayout.lua` (zero WoW API, fully host-testable in `Tests/sync_ads.lua`):
    - `dragBarSide(width, height)`: returns `"TOP"` when `width <= height`, `"LEFT"` when `height < width` (places the narrow 10 px drag bar along the smaller side).
    - `snapToEdge(rect, screenW, screenH, threshold)`: snaps flush to `LEFT`, `RIGHT`, `TOP`, or `BOTTOM` when within `threshold` (24 px) of that edge, clamping perpendicular coordinates within viewport bounds.
    - `formatElapsed(seconds)`: returns `"post"` if `nil` or `< 0`, else `"<N>s"` (`< 60s`), `"<N>m"` (`< 1h`), `"<N>h"` (`< 1d`), or `"<N>d"`.
  - Color-code buttons by channel in fixed order (`Party/Raid` blue/orange, `General` light-peach, `Trade` gold), dim/disable when unavailable, show channel name + sanitized full message text in `GameTooltip` on hover, and update timer labels with a `1s` `C_Timer.NewTicker` active only while the panel is shown (zero `OnUpdate` polling).
- **Rationale**: Keeps visual footprint tiny, satisfies every UX requirement cleanly, avoids AceGUI frame bloat, avoids taint/combat lockdown issues, and keeps layout math 100% unit-testable on host Lua.
