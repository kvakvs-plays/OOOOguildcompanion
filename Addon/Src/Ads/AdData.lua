local addonName, ns = ...

-- The synchronized tables of the guild advertisements feature:
--
-- - `ads`, written by officers (`writers = "officer"`), holds the guild's recruitment and advertisement
--   messages keyed by a stable 11-byte versionId. Only officer accounts may write locally, push, or serve
--   pulls; all `<OO OO>` members receive and store read-only.
-- - `ads_trade`, written by any guild member (`writers = "anyone"`), holds the most recent guild-wide
--   Trade post timestamp per messageId so recruiters avoid overlapping Trade posts.
--
-- This file uses no WoW API, so the host tests load it (Tests/sync_ads.lua).

---@class OOOOAdPayload Wire payload of a record in the `ads` table
---@field t string Advertisement message text (1..255 bytes, trimmed, no ASCII control characters)
---@field pr boolean True when suited for Party / Raid chat
---@field g boolean True when suited for General chat
---@field tr boolean True when suited for Trade chat
---@field a boolean True when active, false when hidden

---@class OOOOAdTradePayload Wire payload of a record in the `ads_trade` table
---@field t integer Server timestamp (GetServerTime) of the most recent guild Trade post

---@class OOOOAdData
local data = {}
ns.adData = data

local versionId = ns.versionId

---Name of the officer-authored advertisement messages table
data.TABLE = "ads"
---Name of the guild-wide shared Trade post timestamp table
data.TRADE_TABLE = "ads_trade"
---Maximum advertisement message length in bytes (WoW chat message limit)
data.MAX_TEXT = 255
---Fixed left-to-right display order of channel keys
data.CHANNELS = { "partyRaid", "general", "trade" }

local AD_FIELDS = { t = true, pr = true, g = true, tr = true, a = true }
local TRADE_FIELDS = { t = true }

---Tells whether every field of a table is in a set of allowed names.
---@param payload table
---@param allowed table<string, boolean>
---@return boolean
local function onlyFields(payload, allowed)
  for field in pairs(payload) do
    if not allowed[field] then
      return false
    end
  end
  return true
end

---Tells whether a value is a valid advertisement message identifier (11-byte base-94 versionId).
---@param value any
---@return boolean
function data.isId(value)
  return versionId.isWellFormed(value)
end

---Tells whether a value is valid advertisement message text: 1 to `MAX_TEXT` bytes, no ASCII control
---characters, and no leading or trailing whitespace.
---@param value any
---@return boolean
function data.isText(value)
  return type(value) == "string" and #value >= 1 and #value <= data.MAX_TEXT
    and not value:find("%c") and not value:find("^%s") and not value:find("%s$")
end

---Cleans user-entered advertisement text by trimming leading and trailing whitespace and validating bounds.
---@param raw any
---@return string|nil text Cleaned text, or nil when invalid
---@return string|nil reason "empty", "too long", or "bad character"
function data.cleanText(raw)
  if type(raw) ~= "string" then
    return nil, "empty"
  end
  local text = raw:match("^%s*(.-)%s*$")
  if text == "" then
    return nil, "empty"
  elseif #text > data.MAX_TEXT then
    return nil, "too long"
  elseif not data.isText(text) then
    return nil, "bad character"
  end
  return text
end

---Validates a record of the `ads` table: key format, exact field set, text bounds, and strict boolean flags.
---Never raises on arbitrary untrusted input.
---@param key any
---@param payload any
---@return boolean
function data.validate(key, payload)
  if not data.isId(key) or type(payload) ~= "table" or not onlyFields(payload, AD_FIELDS) then
    return false
  end
  return data.isText(payload.t)
    and type(payload.pr) == "boolean"
    and type(payload.g) == "boolean"
    and type(payload.tr) == "boolean"
    and type(payload.a) == "boolean"
end

---Validates a record of the `ads_trade` table: key format, exact field set, and positive integer timestamp.
---Never raises on arbitrary untrusted input.
---@param key any
---@param payload any
---@return boolean
function data.validateTrade(key, payload)
  if not data.isId(key) or type(payload) ~= "table" or not onlyFields(payload, TRADE_FIELDS) then
    return false
  end
  local t = payload.t
  return type(t) == "number" and t >= 1 and t < math.huge and t == math.floor(t)
end

ns.sync:RegisterTable({
  name = data.TABLE,
  schema = 1,
  keyKind = "free",
  validate = data.validate,
  maxRecordBytes = 512,
  writers = "officer",
  policy = { when = "nocombat", pushDelay = 5, minInterval = 30 },
})

ns.sync:RegisterTable({
  name = data.TRADE_TABLE,
  schema = 1,
  keyKind = "free",
  validate = data.validateTrade,
  maxRecordBytes = 64,
  writers = "anyone",
  policy = { when = "nocombat", pushDelay = 2, minInterval = 10 },
})
