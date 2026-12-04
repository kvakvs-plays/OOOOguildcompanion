local addonName, ns = ...

-- Compact floating posting panel for active guild advertisements (Ads/AdData.lua, Ads/Ads.lua,
-- Ads/AdsPanelLayout.lua). Available to all `<OO OO>` members: enabled by default for officers
-- (ranks 1-2), disabled by default for regular members, toggled in Options or via `/oooo ads`.
--
-- Non-protected native BackdropTemplate frame on MEDIUM strata; zero OnUpdate polling (uses a 1s
-- C_Timer.NewTicker only while shown) and a single event frame with a handler table.

---@class OOOOAdsPanelButtonEntry Active button binding in the floating panel
---@field button table WoW Button frame
---@field label table WoW FontString
---@field id string Message id
---@field channel "partyRaid"|"general"|"trade"

---@class OOOOAdsPanel
---@field frame table|nil Root BackdropTemplate frame, created lazily
---@field dragBar table|nil Narrow drag handle frame
---@field buttons table[] Pooled Button frames
---@field activeButtons OOOOAdsPanelButtonEntry[] Currently displayed buttons
---@field ticker table|nil Active 1s C_Timer.NewTicker while shown
---@field eventFrame table|nil Single event frame for channel/group/viewport updates
---@field started boolean true once `Start` has registered callbacks and events
local panel = { buttons = {}, activeButtons = {}, started = false }
ns.adsPanel = panel

local data = ns.adData
local layout = ns.adsPanelLayout

local DRAG_BAR = 10
local PADDING = 4
local BUTTON_WIDTH = 46
local BUTTON_HEIGHT = 20
local BUTTON_GAP = 3
local ROW_GAP = 3

local BACKDROP = {
  bgFile = "Interface\\Buttons\\WHITE8x8",
  edgeFile = "Interface\\Buttons\\WHITE8x8",
  edgeSize = 1,
}

local CHANNEL_LABELS = {
  partyRaid = "Party / Raid",
  general = "General",
  trade = "Trade",
}

local CHANNEL_COLORS = {
  party = { 0.40, 0.55, 0.95 },
  raid = { 0.95, 0.48, 0.15 },
  general = { 0.95, 0.72, 0.52 },
  trade = { 0.95, 0.80, 0.30 },
}

---Escapes `|` so arbitrary message text displays safely in tooltips.
---@param text string
---@return string
local function plain(text)
  return (text:gsub("|", "||"))
end

---Returns the profile ads settings table, initializing missing fields safely.
---@return OOOOAdsProfileSettings|nil
local function profileSettings()
  if not (ns.db and ns.db.profile) then
    return nil
  end
  if type(ns.db.profile.ads) ~= "table" then
    ns.db.profile.ads = { panelEnabled = nil, panel = {} }
  end
  if type(ns.db.profile.ads.panel) ~= "table" then
    ns.db.profile.ads.panel = {}
  end
  return ns.db.profile.ads
end

---Returns true when chat messaging is currently locked down.
---@return boolean
local function isChatLocked()
  return C_ChatInfo.InChatMessagingLockdown ~= nil and C_ChatInfo.InChatMessagingLockdown() == true
end

---Finds the local channel number of the active Trade channel, or nil if not joined.
---@return integer|nil
local function findTradeChannel()
  local list = { GetChannelList() }
  for i = 1, #list, 3 do
    local id, name, disabled = list[i], list[i + 1], list[i + 2]
    if type(id) == "number" and not disabled then
      if C_ChatInfo.GetChannelInfoFromIdentifier then
        local info = C_ChatInfo.GetChannelInfoFromIdentifier(id)
        if type(info) == "table" and info.zoneChannelID == 2 then
          return id
        end
      end
      if type(name) == "string" and name:lower():find("^trade") then
        return id
      end
    end
  end
  return nil
end

---Resolves a channel key to `(chatType, target)` for `C_ChatInfo.SendChatMessage`, or `nil, nil` when unavailable.
---@param channel "partyRaid"|"general"|"trade"
---@return string|nil chatType
---@return string|nil target
local function resolveChannel(channel)
  if isChatLocked() then
    return nil, nil
  end
  if channel == "partyRaid" then
    if IsInRaid() then
      return "RAID", nil
    elseif IsInGroup() then
      return "PARTY", nil
    end
    return nil, nil
  elseif channel == "general" then
    local id = C_ChatInfo.GetGeneralChannelLocalID and C_ChatInfo.GetGeneralChannelLocalID() or nil
    if id then
      return "CHANNEL", tostring(id)
    end
    return nil, nil
  elseif channel == "trade" then
    local id = findTradeChannel()
    if id then
      return "CHANNEL", tostring(id)
    end
    return nil, nil
  end
  return nil, nil
end

---Returns the RGB color table for a channel button (Party blue vs. Raid orange for `partyRaid`).
---@param channel "partyRaid"|"general"|"trade"
---@return number[] rgb
local function channelColor(channel)
  if channel == "partyRaid" then
    return IsInRaid() and CHANNEL_COLORS.raid or CHANNEL_COLORS.party
  end
  return CHANNEL_COLORS[channel] or CHANNEL_COLORS.general
end

---Returns the human-readable channel title for tooltips.
---@param channel "partyRaid"|"general"|"trade"
---@return string
local function channelDisplayName(channel)
  if channel == "partyRaid" then
    if IsInRaid() then
      return "Raid"
    elseif IsInGroup() then
      return "Party"
    end
  end
  return CHANNEL_LABELS[channel] or channel
end

---Applies visual styling to a channel button for its enabled/hovered state.
---@param btn table
---@param label table
---@param channel "partyRaid"|"general"|"trade"
---@param enabled boolean
---@param hovered boolean
local function styleButton(btn, label, channel, enabled, hovered)
  local c = channelColor(channel)
  if enabled then
    local bgAlpha = hovered and 0.55 or 0.32
    btn:SetBackdropColor(c[1], c[2], c[3], bgAlpha)
    btn:SetBackdropBorderColor(c[1], c[2], c[3], 0.90)
    label:SetTextColor(1, 1, 1, 1)
  else
    btn:SetBackdropColor(c[1] * 0.35, c[2] * 0.35, c[3] * 0.35, 0.22)
    btn:SetBackdropBorderColor(0.35, 0.35, 0.35, 0.45)
    label:SetTextColor(0.50, 0.50, 0.50, 0.90)
  end
end

---Starts the 1s timer ticker if not already running.
function panel:StartTicker()
  if not self.ticker then
    self.ticker = C_Timer.NewTicker(1, function()
      panel:UpdateTimers()
    end)
  end
end

---Stops the 1s timer ticker if running.
function panel:StopTicker()
  if self.ticker then
    self.ticker:Cancel()
    self.ticker = nil
  end
end

---Returns whether the floating posting panel is enabled for this profile (explicit user choice, or rank default).
---@return boolean
function panel:IsEnabled()
  local settings = profileSettings()
  if settings and settings.panelEnabled ~= nil then
    return settings.panelEnabled == true
  end
  return ns.sync:IsOfficer() == true
end

---Persists the user's panel visibility preference and updates the panel immediately.
---@param enabled boolean
function panel:SetEnabled(enabled)
  local settings = profileSettings()
  if settings then
    settings.panelEnabled = enabled == true
  end
  self:Refresh()
end

---Applies the persisted (or default) position, clamped to the current viewport.
function panel:ApplyPosition()
  local frame = self.frame
  if not frame then
    return
  end
  local screenW, screenH = UIParent:GetWidth(), UIParent:GetHeight()
  local w, h = frame:GetWidth(), frame:GetHeight()
  local settings = profileSettings()
  local pos = settings and settings.panel
  local x, y
  if pos and type(pos.x) == "number" and type(pos.y) == "number" then
    x, y = layout.clampPosition(pos.x, pos.y, w, h, screenW, screenH, pos.edge)
  else
    x, y = layout.clampPosition(screenW - w, math.floor(screenH * 0.5), w, h, screenW, screenH, "RIGHT")
  end
  frame:ClearAllPoints()
  frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y)
end

---Creates the root frame and drag bar lazily on first use.
function panel:EnsureFrame()
  if self.frame then
    return
  end
  local frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  frame:SetFrameStrata("MEDIUM")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:SetBackdrop(BACKDROP)
  frame:SetBackdropColor(0.06, 0.06, 0.08, 0.85)
  frame:SetBackdropBorderColor(0.35, 0.35, 0.40, 0.90)
  frame:Hide()

  local dragBar = CreateFrame("Frame", nil, frame, "BackdropTemplate")
  dragBar:EnableMouse(true)
  dragBar:RegisterForDrag("LeftButton")
  dragBar:SetBackdrop(BACKDROP)
  dragBar:SetBackdropColor(0.22, 0.22, 0.26, 0.95)
  dragBar:SetBackdropBorderColor(0.42, 0.42, 0.48, 0.95)
  dragBar:SetScript("OnDragStart", function()
    frame:StartMoving()
  end)
  dragBar:SetScript("OnDragStop", function()
    frame:StopMovingOrSizing()
    local left, bottom, width, height = frame:GetRect()
    if left and bottom and width and height then
      local snapped = layout.snapToEdge(
        { left = left, right = left + width, top = bottom + height, bottom = bottom },
        UIParent:GetWidth(),
        UIParent:GetHeight()
      )
      local settings = profileSettings()
      if settings then
        settings.panel.edge = snapped.edge
        settings.panel.x = snapped.x
        settings.panel.y = snapped.y
      end
      frame:ClearAllPoints()
      frame:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", snapped.x, snapped.y)
    end
  end)
  dragBar:SetScript("OnEnter", function(selfBar)
    selfBar:SetBackdropColor(0.34, 0.34, 0.40, 0.98)
    GameTooltip:SetOwner(selfBar, "ANCHOR_TOP")
    GameTooltip:AddLine("Guild Ads", 1, 0.82, 0)
    GameTooltip:AddLine("Drag to move (snaps to screen edges).", 0.85, 0.85, 0.85)
    GameTooltip:Show()
  end)
  dragBar:SetScript("OnLeave", function(selfBar)
    selfBar:SetBackdropColor(0.22, 0.22, 0.26, 0.95)
    GameTooltip:Hide()
  end)

  self.frame = frame
  self.dragBar = dragBar
end

---Gets or creates a pooled channel button at the given 1-based index.
---@param index integer
---@return table button
---@return table label
function panel:AcquireButton(index)
  local btn = self.buttons[index]
  if btn then
    return btn, btn.ooooLabel
  end
  btn = CreateFrame("Button", nil, self.frame, "BackdropTemplate")
  btn:SetSize(BUTTON_WIDTH, BUTTON_HEIGHT)
  btn:SetBackdrop(BACKDROP)
  local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  local fontPath, _, fontFlags = label:GetFont()
  if fontPath then
    label:SetFont(fontPath, 10, fontFlags)
  end
  label:SetPoint("CENTER", btn, "CENTER", 0, 0)
  btn.ooooLabel = label

  btn:SetScript("OnClick", function(selfBtn)
    if selfBtn.ooooId and selfBtn.ooooChannel then
      panel:Post(selfBtn.ooooId, selfBtn.ooooChannel)
    end
  end)
  btn:SetScript("OnEnter", function(selfBtn)
    selfBtn.ooooHovered = true
    if selfBtn.ooooChannel then
      styleButton(selfBtn, selfBtn.ooooLabel, selfBtn.ooooChannel, selfBtn:IsEnabled(), true)
    end
    local model = ns.ads.current
    local msg = model and selfBtn.ooooId and model:Get(selfBtn.ooooId)
    if not msg then
      return
    end
    local c = channelColor(selfBtn.ooooChannel)
    local title = channelDisplayName(selfBtn.ooooChannel)
    if not selfBtn:IsEnabled() then
      title = title .. " (unavailable)"
    end
    GameTooltip:SetOwner(selfBtn, "ANCHOR_RIGHT")
    GameTooltip:AddLine(title, c[1], c[2], c[3])
    GameTooltip:AddLine(plain(msg.text), 1, 1, 1, true)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function(selfBtn)
    selfBtn.ooooHovered = false
    if selfBtn.ooooChannel then
      styleButton(selfBtn, selfBtn.ooooLabel, selfBtn.ooooChannel, selfBtn:IsEnabled(), false)
    end
    GameTooltip:Hide()
  end)

  self.buttons[index] = btn
  return btn, label
end

---Posts an advertisement message to the given channel if available, then updates its timer.
---@param id string
---@param channel "partyRaid"|"general"|"trade"
---@return boolean posted
function panel:Post(id, channel)
  local model = ns.ads.current
  local msg = model and model:Get(id)
  if not (msg and msg.active and msg[channel]) then
    return false
  end
  local chatType, target = resolveChannel(channel)
  if not chatType then
    self:UpdateAvailability()
    return false
  end
  C_ChatInfo.SendChatMessage(msg.text, chatType, nil, target)
  model:RecordPost(id, channel)
  self:UpdateTimers()
  return true
end

---Updates the elapsed-time text on all visible channel buttons.
function panel:UpdateTimers()
  local model = ns.ads.current
  if not (model and self.frame and self.frame:IsShown()) then
    return
  end
  local now = GetServerTime()
  for _, entry in ipairs(self.activeButtons) do
    local last = model:LastPosted(entry.id, entry.channel)
    local elapsed = last and (now - last) or nil
    entry.label:SetText(layout.formatElapsed(elapsed))
  end
end

---Updates enabled/disabled visual state on all visible channel buttons based on current chat availability.
function panel:UpdateAvailability()
  if not (self.frame and self.frame:IsShown()) then
    return
  end
  local available = {
    partyRaid = resolveChannel("partyRaid") ~= nil,
    general = resolveChannel("general") ~= nil,
    trade = resolveChannel("trade") ~= nil,
  }
  for _, entry in ipairs(self.activeButtons) do
    local enabled = available[entry.channel] == true
    entry.button:SetEnabled(enabled)
    styleButton(entry.button, entry.label, entry.channel, enabled, entry.button.ooooHovered == true)
  end
end

---Rebuilds rows, positions the drag bar on the smaller side, updates availability/timers, and shows or hides.
function panel:Refresh()
  local model = ns.ads.current
  local postable = (ns.guildState:IsInGuild() and self:IsEnabled() and model) and model:Postable() or nil
  if not postable or #postable == 0 then
    if self.frame then
      self.frame:Hide()
    end
    self:StopTicker()
    return
  end

  self:EnsureFrame()
  local frame = self.frame
  local dragBar = self.dragBar

  -- Compute content dimensions from active postable messages
  local maxCols = 0
  for _, msg in ipairs(postable) do
    local cols = 0
    for _, ch in ipairs(data.CHANNELS) do
      if msg[ch] then
        cols = cols + 1
      end
    end
    if cols > maxCols then
      maxCols = cols
    end
  end

  local contentW = PADDING * 2 + maxCols * BUTTON_WIDTH + math.max(0, maxCols - 1) * BUTTON_GAP
  local contentH = PADDING * 2 + #postable * BUTTON_HEIGHT + math.max(0, #postable - 1) * ROW_GAP
  local side = layout.dragBarSide(contentW, contentH)

  local totalW = contentW + (side == "LEFT" and DRAG_BAR or 0)
  local totalH = contentH + (side == "TOP" and DRAG_BAR or 0)
  frame:SetSize(totalW, totalH)

  dragBar:ClearAllPoints()
  if side == "TOP" then
    dragBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    dragBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -1)
    dragBar:SetHeight(DRAG_BAR)
  else
    dragBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    dragBar:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 1, 1)
    dragBar:SetWidth(DRAG_BAR)
  end

  local originX = PADDING + (side == "LEFT" and DRAG_BAR or 0)
  local originY = PADDING + (side == "TOP" and DRAG_BAR or 0)

  wipe(self.activeButtons)
  local btnIndex = 0
  for rowIndex, msg in ipairs(postable) do
    local colIndex = 0
    for _, ch in ipairs(data.CHANNELS) do
      if msg[ch] then
        colIndex = colIndex + 1
        btnIndex = btnIndex + 1
        local btn, label = self:AcquireButton(btnIndex)
        btn.ooooId = msg.id
        btn.ooooChannel = ch
        btn.ooooHovered = false
        btn:ClearAllPoints()
        local x = originX + (colIndex - 1) * (BUTTON_WIDTH + BUTTON_GAP)
        local y = -(originY + (rowIndex - 1) * (BUTTON_HEIGHT + ROW_GAP))
        btn:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y)
        btn:Show()
        self.activeButtons[#self.activeButtons + 1] = {
          button = btn,
          label = label,
          id = msg.id,
          channel = ch,
        }
      end
    end
  end

  for i = btnIndex + 1, #self.buttons do
    self.buttons[i]:Hide()
  end

  self:ApplyPosition()
  frame:Show()
  self:UpdateAvailability()
  self:UpdateTimers()
  self:StartTicker()
end

local eventHandlers = {
  GROUP_ROSTER_UPDATE = function()
    panel:UpdateAvailability()
  end,
  CHANNEL_UI_UPDATE = function()
    panel:UpdateAvailability()
  end,
  ZONE_CHANGED_NEW_AREA = function()
    panel:UpdateAvailability()
  end,
  PLAYER_ENTERING_WORLD = function()
    panel:Refresh()
  end,
  DISPLAY_SIZE_CHANGED = function()
    panel:ApplyPosition()
  end,
}

---Registers guild, sync, and WoW channel/group events for the floating panel. Called once in `Core.lua`.
function panel.Start()
  if panel.started then
    return
  end
  panel.started = true

  ns.sync.RegisterCallback(panel, "OnRecordChanged", function(_event, tableName)
    if tableName == data.TABLE then
      if ns.ads.current then
        ns.ads.current:PruneLocalTimers()
      end
      panel:Refresh()
    elseif tableName == data.TRADE_TABLE then
      panel:UpdateTimers()
    end
  end)

  ns.guildState.RegisterCallback(panel, "OnGuildStateChanged", function()
    panel:Refresh()
  end)
  ns.guildState.RegisterCallback(panel, "OnRosterChanged", function()
    panel:Refresh()
  end)

  local eventFrame = CreateFrame("Frame")
  for eventName in pairs(eventHandlers) do
    if C_EventUtils.IsEventValid(eventName) then
      eventFrame:RegisterEvent(eventName)
    end
  end
  eventFrame:SetScript("OnEvent", function(_selfFrame, eventName)
    local handler = eventHandlers[eventName]
    if handler then
      handler()
    end
  end)
  panel.eventFrame = eventFrame

  panel:Refresh()
end

ns.slash:Register("ads", "ads - toggle the floating guild advertisement panel", function()
  local nextState = not panel:IsEnabled()
  panel:SetEnabled(nextState)
  ns.print(nextState and "Floating guild advertisement panel enabled." or "Floating guild advertisement panel hidden.")
end)
