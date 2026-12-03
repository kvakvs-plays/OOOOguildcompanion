# Quickstart & Validation Guide: Synchronized Guild Advertisement Messages

**Feature**: [spec.md](./spec.md) | **Data Model**: [data-model.md](./data-model.md) | **Contracts**: [ads-api.md](./contracts/ads-api.md)

## Prerequisites

- Repository root: `f:\Projects\WowAddons\OOOOguildcompanion`
- Host Lua 5.4 (`lua`) and `luacheck` via luarocks
- Python 3 (for `scripts/release_tool.py`)
- For live multi-account verification: WoW: Forever client (`F:\SSDGames\World of Warcraft\_forever_\`) with one officer account (rank 1–2) and one non-officer guild member account in `<OO OO>`.

## 1. Host Verification (Automated)

Run static analysis (`luacheck` must report 0 warnings):

```powershell
$env:LUA_PATH = "$env:APPDATA\luarocks\share\lua\5.4\?.lua;$env:APPDATA\luarocks\share\lua\5.4\?\init.lua;;"
$env:LUA_CPATH = "$env:APPDATA\luarocks\lib\lua\5.4\?.dll;;"
lua "$env:APPDATA\luarocks\bin\luacheck" . --codes
```

Run the feature host test suite and full regression suite:

```powershell
lua Tests/sync_ads.lua
lua Tests/sync_migrate.lua
lua Tests/run_all.lua
```

**Expected outcome**: All tests pass with exit code 0, covering:
- `Database.migrate` v4 → v5 (`db.global.ads.posted`).
- `AdData.validate` and `AdData.validateTrade` (bounds, control chars, unknown fields, strict types).
- `Ads` officer CRUD (`Create`, `Update`, `SetActive`, `Delete`), `Postable()` filtering, local vs. Trade timers (`LastPosted`, `RecordPost`).
- `AdsPanelLayout` (`formatElapsed`, `dragBarSide`, `snapToEdge`, `clampPosition`).
- Officer-only write/source enforcement on `ads` and guild-wide convergence on `ads_trade` over `fakenet`.

## 2. Install Into WoW: Forever Client

```powershell
python scripts/release_tool.py --dst="F:\SSDGames\World of Warcraft\_forever_\Interface\AddOns" install
```

Reload UI (`/reload`) on both test clients (or restart the client on first install of `Src\Ads\`).

## 3. Live In-Client Validation Scenarios

### Scenario A — Officer Editor & Persistence (US1)
1. Log in on an **officer** character (rank 1–2) in `<OO OO>` and open `/oooo`.
2. Confirm the crown-prefixed **Ads** tab is visible beside **Roster**.
3. Create message #1 (checked: **General**, **Trade**; **Active** checked) and message #2 (checked: **Party / Raid**; **Active** unchecked/hidden).
4. Edit message #1, reload UI (`/reload`), and confirm both messages persist accurately.

### Scenario B — Floating Panel Defaults, Options Toggle & Posting (US4)
1. On the **officer** character, confirm the floating compact panel appears by default with 1 row (message #1, since #2 is hidden) and 2 color-coded buttons (`General` and `Trade`) labeled `"post"`.
2. Hover each button and confirm the tooltip shows the target channel name and full message text.
3. Verify the narrow drag bar sits on the smaller side (top or left). Drag the panel to the left, right, top, and bottom edges of the screen and confirm it snaps cleanly and stays snapped after `/reload`.
4. Outside a city, confirm the `Trade` button is dimmed/disabled; inside a city, confirm `Trade` is enabled. Solo, confirm a `Party / Raid` button (after activating message #2) is dimmed/disabled; in a party/raid, confirm it is enabled.
5. Click an enabled `General` button → confirm the message posts to General chat and the button label changes from `"post"` to elapsed time (`0s`, `1s`, ..., `1m`). Reload and confirm the timer persists.

### Scenario C — Officer-Only Authority & Shared Guild Trade Timer (US2, US3, US4)
1. Log in on a **non-officer** `<OO OO>` character on the second account.
2. Confirm the **Ads** editor tab in `/oooo` is **not visible**, and the floating posting panel is **hidden by default**.
3. Open `/oooo opt` → **General** → **Guild Ads** and check **Show floating advertisement panel**. Confirm the panel appears with the synced active messages.
4. Click the `Trade` button on message #1 on the member (or officer) account while in a city. Confirm the message posts to Trade, updates the button timer immediately locally, and updates the `Trade` button timer for message #1 on the other account once `ads_trade` syncs.
5. Confirm that posting `General` on one account does **not** change the `General` timer on the other account.
6. On the officer account, hide or delete message #1 and confirm it disappears from the member's floating panel.
