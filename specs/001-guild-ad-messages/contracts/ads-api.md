# Internal Module & UI Contracts: Guild Advertisement Messages

**Feature**: [spec.md](./spec.md) | **Date**: 2026-12-03

## 1. `ns.adData` (`Addon/Src/Ads/AdData.lua`)

Pure Lua 5.1 schema, validation, and table registration (no WoW API).

- **Constants**:
  - `TABLE = "ads"`
  - `TRADE_TABLE = "ads_trade"`
  - `MAX_TEXT = 255`
  - `CHANNELS = { "partyRaid", "general", "trade" }` (fixed display order)
- **Functions**:
  - `isId(value) -> boolean`
  - `isText(value) -> boolean`
  - `cleanText(raw) -> string|nil, string|nil` (`"empty" | "too long" | "bad character"`)
  - `validate(key, payload) -> boolean` (for `ads`)
  - `validateTrade(key, payload) -> boolean` (for `ads_trade`)

## 2. `ns.ads` (`Addon/Src/Ads/Ads.lua`)

Host-loadable model over `ns.sync` and `db.global.ads`.

- **Construction & Lifecycle**:
  - `ns.ads.new(parts) -> OOOOAdsModel` where `parts = { sync, localStore, now }`
  - `ns.ads.Start() -> OOOOAdsModel` sets `ns.ads.current` (called in `Core.lua` `OnEnable` before `ns.syncSession.Start()`).
- **Read-Only Queries (All Guild Members)**:
  - `model:Get(id) -> OOOOAdMessage|nil`
  - `model:List(includeHidden) -> OOOOAdMessage[]` (sorted by `id` ascending)
  - `model:Active(channel) -> OOOOAdMessage[]` (active messages, optionally filtered by `"partyRaid" | "general" | "trade"`)
  - `model:Postable() -> OOOOAdMessage[]` (active messages with at least one channel checkbox `true`, sorted by `id` ascending — drives the floating panel rows)
  - `model:Count(includeHidden) -> integer`
- **Post Timestamp API (All Guild Members)**:
  - `model:LastPosted(id, channel) -> integer|nil`
    - For `"partyRaid"` / `"general"`: reads `localStore.posted[id][channel]`.
    - For `"trade"`: reads `sync:Get("ads_trade", id).t`.
  - `model:RecordPost(id, channel, timestamp?) -> boolean|nil, string|nil`
    - Validates `id` exists and `channel` is enabled on that message; records `timestamp or now()` locally (`partyRaid`/`general`) or in `ads_trade` (`trade`).
  - `model:PruneLocalTimers()` — removes `localStore.posted` entries for deleted `id`s.
- **Officer Mutation API (Officers Only)**:
  - `model:Create(spec) -> string|nil id, string|nil reason`
  - `model:Update(id, spec) -> boolean|nil ok, string|nil reason`
  - `model:SetActive(id, active) -> boolean|nil ok, string|nil reason`
  - `model:Delete(id) -> boolean|nil ok, string|nil reason`
  - Refusal reasons: `"not an officer" | "not ready" | "empty" | "too long" | "bad character" | "no message"`.

## 3. `ns.adsPanelLayout` (`Addon/Src/Ads/AdsPanelLayout.lua`)

Pure Lua 5.1 layout, drag-bar placement, edge-snapping, and timer formatting (no WoW API, host-testable).

- `formatElapsed(elapsedSeconds) -> string`
  - `nil` or `< 0` → `"post"`
  - `< 60` → `"<N>s"`
  - `< 3600` → `"<N>m"`
  - `< 86400` → `"<N>h"`
  - `>= 86400` → `"<N>d"`
- `dragBarSide(contentWidth, contentHeight) -> "TOP"|"LEFT"`
  - Returns `"TOP"` when `contentWidth <= contentHeight`, else `"LEFT"` (places the narrow drag bar along the smaller side).
- `snapToEdge(rect, screenWidth, screenHeight, threshold) -> { edge: "LEFT"|"RIGHT"|"TOP"|"BOTTOM"|nil, x: number, y: number }`
  - `rect = { left, right, top, bottom }`
  - Snaps flush to the closest screen edge if distance `<= threshold` (default `24` px); always clamps within `[0, screenWidth - width]` and `[0, screenHeight - height]`.
- `clampPosition(x, y, width, height, screenWidth, screenHeight, edge) -> number, number`
  - Re-clamps a persisted position (preserving flush contact on `edge` when set) after screen resize or reload.

## 4. `ns.adsTab` (`Addon/Src/Ads/AdsTab.lua`)

Officer-only editor tab registered on `ns.mainWindow`.

- `id = "ads"`, `title = CROWN .. "Ads"`, `order = 95`, `IsVisible = function() return ns.sync:IsOfficer() end`.
- Two-column `OOOOColumns` layout:
  - Left: `+ New message` button + selectable list of all messages (Active/Hidden status, `[P/R] [G] [T]` tags, sanitized preview).
  - Right: message text input with `N / 255` counter, `Party / Raid`, `General`, `Trade` checkboxes, `Active` checkbox, `Save` button, and two-click confirm `Delete` button.
- Debounced refresh (`0.3s`, `2s` while typing), never releases widgets inside own callbacks, escapes `|` on display.

## 5. `ns.adsPanel` (`Addon/Src/Ads/AdsPanel.lua`)

Compact floating posting panel available to all `<OO OO>` guild members.

- **Visibility & Options Integration**:
  - `ns.adsPanel:IsEnabled() -> boolean`: if `db.profile.ads.panelEnabled ~= nil` returns that boolean; otherwise returns `ns.sync:IsOfficer()` (default on for officer ranks 1–2, default off for regular members).
  - `ns.adsPanel:SetEnabled(enabled)`: persists `db.profile.ads.panelEnabled = enabled` and updates panel visibility immediately.
  - Wired to a `"Show floating advertisement panel"` checkbox under a `"Guild Ads"` header in `OptionsWindow.lua` (General tab) and `/oooo ads` slash command.
  - Automatically hidden when outside `<OO OO>` or when `ns.ads.current:Postable()` is empty.
- **Panel Geometry & Interaction**:
  - Compact `BackdropTemplate` frame (`MEDIUM` strata), vertical stack with one row per postable message.
  - Narrow drag bar (10 px) dynamically positioned on `"TOP"` or `"LEFT"` via `dragBarSide(w, h)`.
  - Dragging snaps to `LEFT`, `RIGHT`, `TOP`, or `BOTTOM` screen edge via `snapToEdge` and saves `{ edge, x, y }` to `db.profile.ads.panel`.
  - Each row renders one compact button per configured channel in fixed order (`partyRaid`, `general`, `trade`), color-coded by channel, showing only `formatElapsed(elapsed)` (`"post"` or elapsed time).
  - Buttons are disabled/dimmed when the channel is unavailable (`Party/Raid`: not in party/raid; `General`: `GetGeneralChannelLocalID() == nil`; `Trade`: no active Trade channel; or `C_ChatInfo.InChatMessagingLockdown()`).
  - Hovering any button opens `GameTooltip` showing the colored channel label and full sanitized message text.
  - Clicking an enabled button sends via `C_ChatInfo.SendChatMessage` and immediately calls `ns.ads.current:RecordPost(id, channel)`.
  - Uses a `1s` `C_Timer.NewTicker` only while shown (cancelled on hide) and a single event frame with handler table for channel/group/roster updates.
