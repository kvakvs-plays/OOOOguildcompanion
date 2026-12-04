local addonName, ns = ...

-- The model of the guild advertisements feature, without frames (the tables are in Ads/AdData.lua).
-- Officers create, edit, toggle, and delete messages in the protected `ads` table; all `<OO OO>` members
-- read active messages and track per-channel post timestamps.
--
-- This file uses no WoW API at file scope, so the host tests load it (Tests/sync_ads.lua).

---@class OOOOAdMessage Normalized guild advertisement message returned by read methods
---@field id string Stable 11-byte versionId record key
---@field text string Advertisement message text (1..255 bytes)
---@field partyRaid boolean Configured for Party / Raid chat
---@field general boolean Configured for General chat
---@field trade boolean Configured for Trade chat
---@field active boolean True if active, false if hidden

---@class OOOOAdSpec Input specification for creating or updating an advertisement message
---@field text string Advertisement message text as entered
---@field partyRaid boolean? Configured for Party / Raid chat
---@field general boolean? Configured for General chat
---@field trade boolean? Configured for Trade chat
---@field active boolean? Active (true) or hidden (false)

---@class OOOOAdsParts What an ads model is built from
---@field sync OOOOSync
---@field localStore OOOOGlobalAdsStore|nil Account-wide local store (`db.global.ads`)
---@field now (fun(): integer)|nil Server time in seconds

---@class OOOOAdsModule
---@field current OOOOAdsModel|nil The model of the game, made by `Start`
local ads = {}
ns.ads = ads

local data = ns.adData
local TABLE, TRADE_TABLE = data.TABLE, data.TRADE_TABLE

---@class OOOOAdsModel
---@field sync OOOOSync
---@field localStore OOOOGlobalAdsStore
---@field now fun(): integer
local Model = {}
Model.__index = Model

---Converts a stored wire payload into a normalized message table.
---@param id string
---@param payload OOOOAdPayload
---@return OOOOAdMessage
local function toMessage(id, payload)
  return {
    id = id,
    text = payload.t,
    partyRaid = payload.pr == true,
    general = payload.g == true,
    trade = payload.tr == true,
    active = payload.a == true,
  }
end

---Makes an ads model from its parts.
---@param parts OOOOAdsParts
---@return OOOOAdsModel
function ads.new(parts)
  local localStore = parts.localStore or { posted = {} }
  if type(localStore.posted) ~= "table" then
    localStore.posted = {}
  end
  return setmetatable({
    sync = parts.sync,
    localStore = localStore,
    now = parts.now or function()
      return 0
    end,
  }, Model)
end

---Builds the model of the game as `ads.current`, replacing an earlier one. Called after login, never at file
---scope.
---@return OOOOAdsModel
function ads.Start()
  if ads.current then
    ads.current:Stop()
  end
  ads.current = ads.new({
    sync = ns.sync,
    localStore = ns.db and ns.db.global and ns.db.global.ads or { posted = {} },
    now = GetServerTime,
  })
  return ads.current
end

---Stops the model.
function Model:Stop()
end

--------------------------------------------------------------------------------
-- Reading
--------------------------------------------------------------------------------

---Returns one advertisement message by its id, or nil if absent.
---@param id string
---@return OOOOAdMessage|nil
function Model:Get(id)
  if type(id) ~= "string" then
    return nil
  end
  local payload = self.sync:Get(TABLE, id)
  if type(payload) ~= "table" then
    return nil
  end
  return toMessage(id, payload)
end

---Returns advertisement messages sorted deterministically by id ascending (oldest created first).
---@param includeHidden boolean? When true, includes hidden messages; otherwise only active messages
---@return OOOOAdMessage[]
function Model:List(includeHidden)
  local list = {}
  for id, payload in self.sync:Iterate(TABLE) do
    if type(payload) == "table" and (includeHidden or payload.a == true) then
      list[#list + 1] = toMessage(id, payload)
    end
  end
  table.sort(list, function(a, b)
    return a.id < b.id
  end)
  return list
end

local CHANNEL_WIRE = {
  partyRaid = "pr",
  general = "g",
  trade = "tr",
}

---Returns active advertisement messages, optionally filtered to those enabled for a given channel.
---Returns an empty list for an unknown channel key.
---@param channel ("partyRaid"|"general"|"trade"|string)|nil
---@return OOOOAdMessage[]
function Model:Active(channel)
  local wireKey
  if channel ~= nil then
    wireKey = CHANNEL_WIRE[channel]
    if not wireKey then
      return {}
    end
  end
  local list = {}
  for id, payload in self.sync:Iterate(TABLE) do
    if type(payload) == "table" and payload.a == true and (not wireKey or payload[wireKey] == true) then
      list[#list + 1] = toMessage(id, payload)
    end
  end
  table.sort(list, function(a, b)
    return a.id < b.id
  end)
  return list
end

---Returns active advertisement messages that have at least one target channel configured, sorted by id ascending.
---@return OOOOAdMessage[]
function Model:Postable()
  local list = {}
  for id, payload in self.sync:Iterate(TABLE) do
    if type(payload) == "table" and payload.a == true
      and (payload.pr == true or payload.g == true or payload.tr == true) then
      list[#list + 1] = toMessage(id, payload)
    end
  end
  table.sort(list, function(a, b)
    return a.id < b.id
  end)
  return list
end

---Returns the number of advertisement messages.
---@param includeHidden boolean? When true, counts hidden messages too; otherwise only active messages
---@return integer
function Model:Count(includeHidden)
  local count = 0
  for _, payload in self.sync:Iterate(TABLE) do
    if type(payload) == "table" and (includeHidden or payload.a == true) then
      count = count + 1
    end
  end
  return count
end

--------------------------------------------------------------------------------
-- Post timestamps (local for Party/Raid & General, guild-synced for Trade)
--------------------------------------------------------------------------------

---Returns the server timestamp of the most recent post for `(id, channel)`, or nil if never posted.
---@param id string
---@param channel "partyRaid"|"general"|"trade"|string
---@return integer|nil
function Model:LastPosted(id, channel)
  if type(id) ~= "string" then
    return nil
  end
  if channel == "trade" then
    local record = self.sync:Get(TRADE_TABLE, id)
    if type(record) == "table" and type(record.t) == "number" then
      return record.t
    end
    return nil
  elseif channel == "partyRaid" or channel == "general" then
    local entry = self.localStore.posted[id]
    if type(entry) == "table" and type(entry[channel]) == "number" then
      return entry[channel]
    end
    return nil
  end
  return nil
end

---Records a post timestamp for `(id, channel)`. Writes locally for `partyRaid`/`general`, and to the
---guild-synced `ads_trade` table for `trade`.
---@param id string
---@param channel "partyRaid"|"general"|"trade"|string
---@param timestamp integer? Server timestamp; defaults to `self.now()`
---@return boolean|nil ok true on success, nil on refusal
---@return string|nil reason "no message", "bad channel", "bad time", or engine refusal
function Model:RecordPost(id, channel, timestamp)
  local msg = self:Get(id)
  if not msg then
    return nil, "no message"
  end
  if not CHANNEL_WIRE[channel] or not msg[channel] then
    return nil, "bad channel"
  end
  local ts = timestamp or self.now()
  if type(ts) ~= "number" or ts < 1 or ts >= math.huge then
    return nil, "bad time"
  end
  ts = math.floor(ts)
  if channel == "trade" then
    local written, reason = self.sync:Put(TRADE_TABLE, id, { t = ts })
    if written == nil then
      return nil, reason
    end
    return true
  end
  local entry = self.localStore.posted[id]
  if type(entry) ~= "table" then
    entry = {}
    self.localStore.posted[id] = entry
  end
  entry[channel] = ts
  return true
end

---Removes local post timestamp entries for messages that no longer exist in `ads`.
function Model:PruneLocalTimers()
  for id in pairs(self.localStore.posted) do
    if not self.sync:Get(TABLE, id) then
      self.localStore.posted[id] = nil
    end
  end
end

--------------------------------------------------------------------------------
-- Writing: officers
--------------------------------------------------------------------------------

---Tells why the logged-in character may not modify advertisement messages.
---@return string|nil reason nil for an officer; "not an officer" otherwise
function Model:Refusal()
  return (not self.sync:IsOfficer()) and "not an officer" or nil
end

---Creates a new advertisement message.
---@param spec OOOOAdSpec
---@return string|nil id Stable id of the created message, or nil on refusal
---@return string|nil reason "not an officer", "not ready", "empty", "too long", "bad character", or engine refusal
function Model:Create(spec)
  local refusal = self:Refusal()
  if refusal then
    return nil, refusal
  end
  local text, textReason = data.cleanText(type(spec) == "table" and spec.text or nil)
  if not text then
    return nil, textReason
  end
  local id = self.sync:NewId(TABLE)
  if not id then
    return nil, "not ready"
  end
  ---@type OOOOAdPayload
  local payload = {
    t = text,
    pr = spec.partyRaid == true,
    g = spec.general == true,
    tr = spec.trade == true,
    a = spec.active ~= false,
  }
  local written, putReason = self.sync:Put(TABLE, id, payload)
  if written == nil then
    return nil, putReason
  end
  return id
end

---Updates an existing advertisement message.
---@param id string
---@param spec OOOOAdSpec
---@return boolean|nil ok true on success, nil on refusal
---@return string|nil reason "not an officer", "no message", "empty", "too long", "bad character", or engine refusal
function Model:Update(id, spec)
  local refusal = self:Refusal()
  if refusal then
    return nil, refusal
  end
  local existing = type(id) == "string" and self.sync:Get(TABLE, id) or nil
  if type(existing) ~= "table" then
    return nil, "no message"
  end
  local text, textReason = data.cleanText(type(spec) == "table" and spec.text or nil)
  if not text then
    return nil, textReason
  end
  ---@type OOOOAdPayload
  local payload = {
    t = text,
    pr = spec.partyRaid == true,
    g = spec.general == true,
    tr = spec.trade == true,
    a = spec.active ~= nil and (spec.active == true) or (existing.a == true),
  }
  local written, putReason = self.sync:Put(TABLE, id, payload)
  if written == nil then
    return nil, putReason
  end
  return true
end

---Sets the active/hidden status of an existing advertisement message.
---@param id string
---@param active boolean
---@return boolean|nil ok true on success, nil on refusal
---@return string|nil reason "not an officer", "no message", or engine refusal
function Model:SetActive(id, active)
  local refusal = self:Refusal()
  if refusal then
    return nil, refusal
  end
  local existing = type(id) == "string" and self.sync:Get(TABLE, id) or nil
  if type(existing) ~= "table" then
    return nil, "no message"
  end
  ---@type OOOOAdPayload
  local payload = {
    t = existing.t,
    pr = existing.pr == true,
    g = existing.g == true,
    tr = existing.tr == true,
    a = active == true,
  }
  local written, putReason = self.sync:Put(TABLE, id, payload)
  if written == nil then
    return nil, putReason
  end
  return true
end

---Deletes an advertisement message.
---@param id string
---@return boolean|nil ok true on success, nil on refusal
---@return string|nil reason "not an officer", "no message", or engine refusal
function Model:Delete(id)
  local refusal = self:Refusal()
  if refusal then
    return nil, refusal
  end
  local existing = type(id) == "string" and self.sync:Get(TABLE, id) or nil
  if type(existing) ~= "table" then
    return nil, "no message"
  end
  local deleted, reason = self.sync:Delete(TABLE, id)
  if deleted == nil then
    return nil, reason
  end
  return true
end
