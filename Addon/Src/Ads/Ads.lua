local addonName, ns = ...

-- The model of the guild advertisements feature, without frames (the tables are in Ads/AdData.lua).
-- Officers create, edit, toggle, and delete messages in the protected `ads` table; all `<OO OO>` members
-- can also manage personal messages and their post timers in the account's local saved variables.
--
-- This file uses no WoW API at file scope, so the host tests load it (Tests/sync_ads.lua).

---@class OOOOAdMessage Normalized guild advertisement message returned by read methods
---@field id string Guild version id or account-local personal id
---@field personal boolean? True only for this account's private messages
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
---@field active boolean? Defaults to true on creation and keeps the current visibility when omitted on update

---@class OOOOAdsParts What an ads model is built from
---@field sync OOOOSync
---@field localStore OOOOGlobalAdsStore|nil Account-wide local store (`db.global.ads`)
---@field onPersonalChanged (fun())? Refreshes the posting panel after local changes
---@field now (fun(): integer)|nil Server time in seconds

---@class OOOOAdsModule
---@field current OOOOAdsModel|nil The model of the game, made by `Start`
local ads = {}
ns.ads = ads

local data = ns.adData
local TABLE, TRADE_TABLE = data.TABLE, data.TRADE_TABLE

-- Longer than any 11-byte guild key, even before the number. Scope never comes from editable fields.
local PERSONAL_PREFIX = "personal-ad:"

---@param id string
---@return boolean
local function isPersonal(id)
  return type(id) == "string" and id:sub(1, #PERSONAL_PREFIX) == PERSONAL_PREFIX
end

---@class OOOOAdsModel
---@field sync OOOOSync
---@field localStore OOOOGlobalAdsStore
---@field onPersonalChanged (fun())?
---@field now fun(): integer
local Model = {}
Model.__index = Model

---Returns a copy so editing a draft cannot change a stored message before Save.
---@param id string
---@param payload OOOOAdPayload
---@return OOOOAdMessage
local function toMessage(id, payload)
  return {
    id = id,
    personal = isPersonal(id) or nil,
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
  local localStore = parts.localStore or { posted = {}, personal = {}, nextPersonalId = 1 }
  return setmetatable({
    sync = parts.sync,
    localStore = localStore,
    onPersonalChanged = parts.onPersonalChanged,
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
    localStore = ns.db.global.ads,
    onPersonalChanged = function()
      ns.adsPanel:ScheduleRefresh()
    end,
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
  local payload
  if isPersonal(id) then
    payload = self.localStore.personal[id]
  else
    payload = self.sync:Get(TABLE, id)
  end
  if type(payload) ~= "table" then
    return nil
  end
  return toMessage(id, payload)
end

---Lists guild messages first, then personal messages, oldest first within each group.
---@param includeHidden boolean? When true, includes hidden messages; otherwise only active messages
---@param personalOnly boolean? Limit the editor to the account's own messages
---@return OOOOAdMessage[]
function Model:List(includeHidden, personalOnly)
  local list = {}
  local function add(id, payload)
    if type(payload) == "table" and (includeHidden or payload.a == true) then
      list[#list + 1] = toMessage(id, payload)
    end
  end
  if not personalOnly then
    for id, payload in self.sync:Iterate(TABLE) do
      add(id, payload)
    end
  end
  for id, payload in pairs(self.localStore.personal) do
    add(id, payload)
  end
  table.sort(list, function(a, b)
    if a.personal ~= b.personal then
      return not a.personal
    end
    return a.id < b.id
  end)
  return list
end

local CHANNELS = { partyRaid = true, general = true, trade = true }

---Returns active advertisement messages, optionally filtered to those enabled for a given channel.
---Returns an empty list for an unknown channel key.
---@param channel ("partyRaid"|"general"|"trade"|string)|nil
---@return OOOOAdMessage[]
function Model:Active(channel)
  if channel == nil then
    return self:List()
  elseif not CHANNELS[channel] then
    return {}
  end
  local list = {}
  for _, msg in ipairs(self:List()) do
    if msg[channel] then
      list[#list + 1] = msg
    end
  end
  return list
end

---Returns active advertisements with at least one target channel in editor order.
---@return OOOOAdMessage[]
function Model:Postable()
  local list = {}
  for _, msg in ipairs(self:List()) do
    if msg.partyRaid or msg.general or msg.trade then
      list[#list + 1] = msg
    end
  end
  return list
end

---Returns the number of advertisement messages.
---@param includeHidden boolean? When true, counts hidden messages too; otherwise only active messages
---@return integer
function Model:Count(includeHidden)
  return #self:List(includeHidden)
end

--------------------------------------------------------------------------------
-- Post timestamps (only Trade posts of guild ads are synchronized)
--------------------------------------------------------------------------------

---Returns the server timestamp of the most recent post for `(id, channel)`, or nil if never posted.
---@param id string
---@param channel "partyRaid"|"general"|"trade"|string
---@return integer|nil
function Model:LastPosted(id, channel)
  if type(id) ~= "string" or not CHANNELS[channel] then
    return nil
  end
  if channel == "trade" and not isPersonal(id) then
    local record = self.sync:Get(TRADE_TABLE, id)
    if type(record) == "table" and type(record.t) == "number" then
      return record.t
    end
    return nil
  end
  local entry = self.localStore.posted[id]
  if type(entry) == "table" and type(entry[channel]) == "number" then
    return entry[channel]
  end
  return nil
end

---Records a post locally unless it is a guild advertisement posted to Trade.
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
  if not CHANNELS[channel] or not msg[channel] then
    return nil, "bad channel"
  end
  local ts = timestamp or self.now()
  if type(ts) ~= "number" or ts < 1 or ts >= math.huge then
    return nil, "bad time"
  end
  ts = math.floor(ts)
  if channel == "trade" and not msg.personal then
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

---Removes local post timestamps only when the corresponding guild or personal ad is gone.
function Model:PruneLocalTimers()
  for id in pairs(self.localStore.posted) do
    if not self:Get(id) then
      self.localStore.posted[id] = nil
    end
  end
end

--------------------------------------------------------------------------------
-- Writing
--------------------------------------------------------------------------------

---Checks membership for personal ads and officer permissions for guild ads.
---@param personal boolean?
---@return string|nil reason
function Model:Refusal(personal)
  if personal then
    if not ns.guildState:IsInGuild() then
      return "not in guild"
    end
  elseif not self.sync:IsOfficer() then
    return "not an officer"
  end
  return nil
end

---Applies the same validation, channel flags, and visibility defaults to both kinds of ad.
---@param spec OOOOAdSpec
---@param defaultActive boolean
---@return OOOOAdPayload|nil
---@return string|nil reason
local function makePayload(spec, defaultActive)
  local text, reason = data.cleanText(type(spec) == "table" and spec.text or nil)
  if not text then
    return nil, reason
  end
  local active = spec.active
  if active == nil then
    active = defaultActive
  end
  return {
    t = text,
    pr = spec.partyRaid == true,
    g = spec.general == true,
    tr = spec.trade == true,
    a = active == true,
  }
end

---Personal writes bypass the sync engine, so they also need to refresh the panel directly.
---@param self OOOOAdsModel
---@param id string
---@param payload OOOOAdPayload|nil Nil deletes the message and all its timers
local function savePersonal(self, id, payload)
  self.localStore.personal[id] = payload
  if not payload then
    self.localStore.posted[id] = nil
  end
  if self.onPersonalChanged then
    self.onPersonalChanged()
  end
end

---Creates an advertisement shared with the guild.
---@param spec OOOOAdSpec
---@return string|nil id
---@return string|nil reason
function Model:Create(spec)
  local refusal = self:Refusal()
  if refusal then
    return nil, refusal
  end
  local payload, reason = makePayload(spec, true)
  if not payload then
    return nil, reason
  end
  local id = self.sync:NewId(TABLE)
  if not id then
    return nil, "not ready"
  end
  local written, putReason = self.sync:Put(TABLE, id, payload)
  if written == nil then
    return nil, putReason
  end
  return id
end

---Creates an account-wide personal advertisement without allocating a guild record or version.
---@param spec OOOOAdSpec
---@return string|nil id
---@return string|nil reason
function Model:CreatePersonal(spec)
  local refusal = self:Refusal(true)
  if refusal then
    return nil, refusal
  end
  local payload, reason = makePayload(spec, true)
  if not payload then
    return nil, reason
  end
  local store = self.localStore
  local id
  repeat
    id = PERSONAL_PREFIX .. string.format("%010d", store.nextPersonalId)
    store.nextPersonalId = store.nextPersonalId + 1
  until not store.personal[id]
  savePersonal(self, id, payload)
  return id
end

---Updates a message in its original store, regardless of any scope fields in the draft.
---@param id string
---@param spec OOOOAdSpec
---@return boolean|nil ok
---@return string|nil reason
function Model:Update(id, spec)
  local refusal = self:Refusal(isPersonal(id))
  if refusal then
    return nil, refusal
  end
  local existing = self:Get(id)
  if not existing then
    return nil, "no message"
  end
  local payload, reason = makePayload(spec, existing.active)
  if not payload then
    return nil, reason
  end
  if existing.personal then
    savePersonal(self, id, payload)
    return true
  end
  local written, putReason = self.sync:Put(TABLE, id, payload)
  if written == nil then
    return nil, putReason
  end
  return true
end

---Sets the active/hidden status of an existing advertisement message.
---@param id string
---@param active boolean
---@return boolean|nil ok
---@return string|nil reason
function Model:SetActive(id, active)
  local msg = self:Get(id)
  if not msg then
    return nil, self:Refusal(isPersonal(id)) or "no message"
  end
  msg.active = active == true
  return self:Update(id, msg)
end

---Deletes an advertisement from its original store.
---@param id string
---@return boolean|nil ok
---@return string|nil reason
function Model:Delete(id)
  local personal = isPersonal(id)
  local refusal = self:Refusal(personal)
  if refusal then
    return nil, refusal
  end
  if not self:Get(id) then
    return nil, "no message"
  end
  if personal then
    savePersonal(self, id, nil)
    return true
  end
  local deleted, reason = self.sync:Delete(TABLE, id)
  if deleted == nil then
    return nil, reason
  end
  return true
end
