# Data Model: Synchronized Guild Advertisement Messages

**Feature**: [spec.md](./spec.md) | **Date**: 2026-12-03

## Synced Tables

### Table 1: `ads` (`ns.adData.TABLE`)

- **Schema version**: `1`
- **Key kind**: `"free"`
- **Writers**: `"officer"` (protected officer table: only officers in `ns.OFFICER_RANKS` may write locally, push, or answer pulls; all `<OO OO>` members receive and store read-only)
- **Max record bytes**: `512`
- **Max age**: `nil` (messages persist until deleted by an officer)
- **Sync policy**: `{ when = "nocombat", pushDelay = 5, minInterval = 30 }`

#### Wire Record (`OOOOAdPayload`)

Stored in `db.global.sync.tables.ads.records[id] = { v = versionId, d = payload }`.

- **Record Key (`id`)**: `string` — 11-byte base-94 `versionId` generated via `ns.sync:NewId("ads")` at message creation time. Stable across edits and toggles; plain `<` orders by creation time.
- **Payload Fields**:

| Wire Key | Type | Required | Constraints | Description |
| --- | --- | --- | --- | --- |
| `t` | `string` | Yes | `1 <= #t <= 255`, no ASCII control chars (`%c`), trimmed | Advertisement message text |
| `pr` | `boolean` | Yes | Strictly `true` or `false` | Post in Party / Raid chat |
| `g` | `boolean` | Yes | Strictly `true` or `false` | Post in General chat |
| `tr` | `boolean` | Yes | Strictly `true` or `false` | Post in Trade chat |
| `a` | `boolean` | Yes | Strictly `true` or `false` | Active (`true`) vs. hidden (`false`) |

### Table 2: `ads_trade` (`ns.adData.TRADE_TABLE`)

- **Schema version**: `1`
- **Key kind**: `"free"`
- **Writers**: `"anyone"` (any `<OO OO>` member who posts an ad to Trade updates its shared guild Trade timestamp)
- **Max record bytes**: `64`
- **Max age**: `nil`
- **Sync policy**: `{ when = "nocombat", pushDelay = 2, minInterval = 10 }`

#### Wire Record (`OOOOAdTradePayload`)

Stored in `db.global.sync.tables.ads_trade.records[messageId] = { v = versionId, d = payload }`.

- **Record Key (`messageId`)**: `string` — well-formed 11-byte `versionId` corresponding to a message in `ads`.
- **Payload Fields**:

| Wire Key | Type | Required | Constraints | Description |
| --- | --- | --- | --- | --- |
| `t` | `integer` | Yes | Positive integer (`>= 1`, `t == math.floor(t)`) | Server timestamp (`GetServerTime()`) of the most recent guild Trade post for `messageId` |

**Strictness**: Both validators enforce exact field sets (`onlyFields`) and never raise on arbitrary untrusted input.

## Local Saved Variables

### Account-Wide State (`db.global.ads`, `Database.SCHEMA_VERSION = 5`)

Initialized by migration step `[5]` in `Addon/Src/Database.lua`:

```lua
db.global.ads = {
  -- messageId -> { partyRaid = serverTime|nil, general = serverTime|nil }
  posted = {},
}
```

- Stores personal per-account post timestamps for `partyRaid` and `general` (since groups and zone layers differ per player).
- Persists across `/reload` and relogs; entries for deleted `messageId`s may be pruned lazily.

### Profile Settings (`db.profile.ads`, defaults in `Core.lua`)

```lua
db.profile.ads = {
  -- nil: use rank default (true for ns.OFFICER_RANKS [ranks 1–2], false for members)
  -- boolean: explicit user override from Options checkbox or /oooo ads
  panelEnabled = nil,
  -- Persisted floating panel dock/position
  panel = {
    edge = nil, -- "LEFT" | "RIGHT" | "TOP" | "BOTTOM" | nil
    x = nil,    -- number: left offset in UIParent coordinates
    y = nil,    -- number: bottom offset in UIParent coordinates
  },
}
```

## Model Views

### `OOOOAdMessage`

Normalized message object returned by `ns.ads` read methods:

| Field | Type | Description |
| --- | --- | --- |
| `id` | `string` | Stable 11-byte `versionId` record key |
| `text` | `string` | Advertisement message text (1..255 bytes) |
| `partyRaid` | `boolean` | Configured for Party / Raid |
| `general` | `boolean` | Configured for General |
| `trade` | `boolean` | Configured for Trade |
| `active` | `boolean` | `true` if active, `false` if hidden |

### Channel Definitions (`ns.adData.CHANNELS`)

Fixed left-to-right column order on the floating posting panel:

| Order | Channel Key | Wire Key | Display Label | Timer Scope | Color Cue |
| --- | --- | --- | --- | --- | --- |
| 1 | `"partyRaid"` | `pr` | `"Party / Raid"` | Local (`db.global.ads.posted`) | Party blue / Raid orange |
| 2 | `"general"` | `g` | `"General"` | Local (`db.global.ads.posted`) | General peach |
| 3 | `"trade"` | `tr` | `"Trade"` | Guild-synced (`ads_trade`) | Trade gold |

## State Transitions

```text
[Not Created]
    │  Create(spec) [officer only]
    ▼
[Active (active = true)]  ◄── SetActive / Update [officer] ──►  [Hidden (active = false)]
    │  (if >=1 channel checked, shown as row in floating panel)          │
    └────────────────────────── Delete(id) [officer only] ───────────────┘
                                            │
                                            ▼
                                 [Deleted (tombstone)]
```

- **Posting a row button**: When the target channel is available and not in chat lockdown, clicking the button sends `text` to that channel and records `serverTime`:
  - `partyRaid` / `general` → writes `db.global.ads.posted[id][channel] = now`.
  - `trade` → writes `ns.sync:Put("ads_trade", id, { t = now })`.
- **Ordering**: `List()`, `Active()`, and `Postable()` return messages sorted deterministically by `id` ascending (oldest created first).
