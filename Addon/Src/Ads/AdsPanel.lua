local addonName, ns = ...

-- Compact floating posting panel for active guild and personal advertisements (Ads/AdData.lua, Ads/Ads.lua,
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
---@field prefix string Channel initial, updated when the group changes
---@field enabled boolean Whether the channel is currently available
---@field elapsed number|nil Seconds since last post, or nil when never posted

---@class OOOOAdsPanel
---@field frame table|nil Root BackdropTemplate frame, created lazily
---@field dragBar table|nil Narrow drag handle frame
---@field buttons table[] Pooled Button frames
---@field activeButtons OOOOAdsPanelButtonEntry[] Currently displayed buttons
---@field blinkEntry OOOOAdsPanelButtonEntry|nil Currently blinking button entry, at most one
---@field blinkTime number Elapsed seconds in the active blink cycle
---@field blinkAccum number Accumulator for throttling the blink OnUpdate
---@field ticker table|nil Active 1s C_Timer.NewTicker while shown
---@field eventFrame table|nil Single event frame for channel/group/viewport updates
---@field started boolean true once `Start` has registered callbacks and events
---@field refreshPending boolean? One rebuild is queued for the next frame
local panel = { buttons = {}, activeButtons = {}, blinkTime = 0, blinkAccum = 0, started = false }
ns.adsPanel = panel

local data = ns.adData
local layout = ns.adsPanelLayout

local DRAG_BAR = 10
local PADDING = 4
local BUTTON_WIDTH = 46
local BUTTON_HEIGHT = 20
local BUTTON_GAP = 3
local ROW_GAP = 3
---Throttle interval (~30 fps) for the blink OnUpdate, which only runs while a button is blinking
local BLINK_UPDATE_INTERVAL = 0.033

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

local GUILD_COLORS = {
  partyRaid = { 0.72, 0.49, 0.22 },
  general = { 0.86, 0.64, 0.30 },
  trade = { 0.95, 0.80, 0.30 },
}

local PERSONAL_COLORS = {
  partyRaid = { 0.35, 0.68, 0.92 },
  general = { 0.45, 0.78, 1.00 },
  trade = { 0.60, 0.85, 1.00 },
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

---Returns a channel shade within the personal sky blue or guild brown/yellow palette.
---@param channel "partyRaid"|"general"|"trade"
---@param personal boolean
---@return number[] rgb
local function channelColor(channel, personal)
  local colors = personal and PERSONAL_COLORS or GUILD_COLORS
  return colors[channel] or colors.general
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

---Applies visual styling to a channel button for its enabled/hovered/blink state.
---@param btn table
---@param label table
---@param channel "partyRaid"|"general"|"trade"
---@param enabled boolean
---@param hovered boolean
---@param blinkFactor number? Blend toward white in `[0, 1]` for the active blink pulse
local function styleButton(btn, label, channel, enabled, hovered, blinkFactor)
  local c = channelColor(channel, btn.ooooPersonal == true)
  if enabled then
    local factor = blinkFactor or 0
    local r, g, b = layout.blendToWhite(c[1], c[2], c[3], factor)
    local baseBgAlpha = hovered and 0.55 or 0.32
    local bgAlpha = baseBgAlpha + (0.85 - baseBgAlpha) * factor
    local borderAlpha = 0.90 + (1.0 - 0.90) * factor
    btn:SetBackdropColor(r, g, b, bgAlpha)
    btn:SetBackdropBorderColor(r, g, b, borderAlpha)
    -- Keep the timer readable at the white peak of the reminder pulse.
    local ink = factor > 0.45 and 0.10 or 1
    label:SetTextColor(ink, ink, ink, 1)
  else
    btn:SetBackdropColor(c[1] * 0.45, c[2] * 0.45, c[3] * 0.45, 0.30)
    btn:SetBackdropBorderColor(c[1] * 0.65, c[2] * 0.65, c[3] * 0.65, 0.60)
    label:SetTextColor(0.50, 0.50, 0.50, 0.90)
  end
end

---Throttled OnUpdate handler that animates the currently blinking button; detached when idle.
---@param _frame table
---@param elapsed number
local function onBlinkUpdate(_frame, elapsed)
  panel.blinkTime = panel.blinkTime + elapsed
  panel.blinkAccum = panel.blinkAccum + elapsed
  if panel.blinkAccum < BLINK_UPDATE_INTERVAL then
    return
  end
  panel.blinkAccum = 0
  local entry = panel.blinkEntry
  if not entry then
    panel:StopBlink()
    return
  end
  local factor = layout.blinkFactor(panel.blinkTime)
  styleButton(entry.button, entry.label, entry.channel, entry.enabled == true, entry.button.ooooHovered == true, factor)
end

---Stops any active blink animation, detaches OnUpdate, and restores the button's normal color.
function panel:StopBlink()
  if self.frame then
    self.frame:SetScript("OnUpdate", nil)
  end
  local entry = self.blinkEntry
  self.blinkEntry = nil
  self.blinkTime = 0
  self.blinkAccum = 0
  if entry then
    styleButton(entry.button, entry.label, entry.channel, entry.enabled == true, entry.button.ooooHovered == true, 0)
  end
end

---Selects at most one overdue Trade or General button to blink out of combat (preferring Trade).
function panel:UpdateBlink()
  if not (self.frame and self.frame:IsShown()) then
    self:StopBlink()
    return
  end
  local target = layout.selectBlinkTarget(self.activeButtons, InCombatLockdown() == true)
  if target == self.blinkEntry then
    return
  end
  local previous = self.blinkEntry
  self.blinkEntry = target
  if previous then
    styleButton(previous.button, previous.label, previous.channel, previous.enabled == true,
      previous.button.ooooHovered == true, 0)
  end
  if not target then
    self.frame:SetScript("OnUpdate", nil)
    self.blinkTime = 0
    self.blinkAccum = 0
    return
  end
  self.blinkTime = 0
  self.blinkAccum = 0
  styleButton(target.button, target.label, target.channel, target.enabled == true,
    target.button.ooooHovered == true, 0)
  self.frame:SetScript("OnUpdate", onBlinkUpdate)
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
    GameTooltip:AddLine("Advertisements", 1, 0.82, 0)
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
      local factor = (panel.blinkEntry and panel.blinkEntry.button == selfBtn)
        and layout.blinkFactor(panel.blinkTime) or 0
      styleButton(selfBtn, selfBtn.ooooLabel, selfBtn.ooooChannel, selfBtn:IsEnabled(), true, factor)
    end
    local model = ns.ads.current
    local msg = model and selfBtn.ooooId and model:Get(selfBtn.ooooId)
    if not msg then
      return
    end
    local c = channelColor(selfBtn.ooooChannel, msg.personal == true)
    local title = (msg.personal and "Personal - " or "Guild - ") .. channelDisplayName(selfBtn.ooooChannel)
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
      local factor = (panel.blinkEntry and panel.blinkEntry.button == selfBtn)
        and layout.blinkFactor(panel.blinkTime) or 0
      styleButton(selfBtn, selfBtn.ooooLabel, selfBtn.ooooChannel, selfBtn:IsEnabled(), false, factor)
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

---Updates the elapsed-time text on all visible channel buttons and re-evaluates blinking.
function panel:UpdateTimers()
  local model = ns.ads.current
  if not (model and self.frame and self.frame:IsShown()) then
    return
  end
  local now = GetServerTime()
  for _, entry in ipairs(self.activeButtons) do
    local last = model:LastPosted(entry.id, entry.channel)
    local elapsed = last and (now - last) or nil
    entry.elapsed = elapsed
    entry.label:SetText(entry.prefix .. layout.formatElapsed(elapsed))
  end
  self:UpdateBlink()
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
    -- Color identifies the scope, so a single-channel row also needs a visible channel cue.
    entry.prefix = channelDisplayName(entry.channel):sub(1, 1) .. " "
    entry.enabled = enabled
    entry.button:SetEnabled(enabled)
    local factor = (entry == self.blinkEntry) and layout.blinkFactor(self.blinkTime) or 0
    styleButton(entry.button, entry.label, entry.channel, enabled, entry.button.ooooHovered == true, factor)
  end
  self:UpdateTimers()
end

---Drop the old bindings before a button can be reused for a different ad under the cursor.
---Hiding the parent alone leaves its children shown and their old click targets intact.
function panel:ReleaseButtons()
  self:StopBlink()
  for _, entry in ipairs(self.activeButtons) do
    local btn = entry.button
    if GameTooltip:IsOwned(btn) then
      GameTooltip:Hide()
    end
    btn.ooooId, btn.ooooChannel, btn.ooooPersonal, btn.ooooHovered = nil, nil, nil, false
    btn:Hide()
  end
  wipe(self.activeButtons)
end

---A Save and the callbacks for a batch of incoming records can request the same rebuild.
---Read the final state once on the next frame, even when the panel has no buttons or ticker.
function panel:ScheduleRefresh()
  if self.refreshPending then
    return
  end
  self.refreshPending = true
  C_Timer.After(0, function()
    if self.refreshPending then
      self:Refresh()
    end
  end)
end

---Rebuilds rows, positions the drag bar on the smaller side, updates availability/timers, and shows or hides.
function panel:Refresh()
  self.refreshPending = false
  local model = ns.ads.current
  local postable = (ns.guildState:IsInGuild() and self:IsEnabled() and model) and model:Postable() or nil
  self:ReleaseButtons()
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
        btn.ooooPersonal = msg.personal == true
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
          prefix = "",
          enabled = false,
          elapsed = nil,
        }
      end
    end
  end

  self:ApplyPosition()
  frame:Show()
  self:UpdateAvailability()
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
  PLAYER_REGEN_DISABLED = function()
    panel:UpdateBlink()
  end,
  PLAYER_REGEN_ENABLED = function()
    panel:UpdateBlink()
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
      panel:ScheduleRefresh()
      if ns.ads.current then
        ns.ads.current:PruneLocalTimers()
      end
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

ns.slash:Register("ads", "ads - toggle the floating advertisement panel", function()
  local nextState = not panel:IsEnabled()
  panel:SetEnabled(nextState)
  ns.print(nextState and "Floating advertisement panel enabled." or "Floating advertisement panel hidden.")
end)
