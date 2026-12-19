-- Drive the real panel and sync callbacks with fake frames. No timer ticks or manual panel refreshes.
local T = dofile("Tests/harness.lua")
local Fakenet = dofile("Tests/fakenet.lua")
local Replica = dofile("Tests/fixtures/replica.lua")(T)
local random = T.newRandom()
local net = Fakenet.new({ random = random })
local function noop() end

local pending = {}
_G.C_Timer = {
  After = function(_, fn) pending[#pending + 1] = fn end,
  NewTicker = function() return { Cancel = noop } end,
}
local function nextFrame()
  local callbacks = pending
  pending = {}
  for _, fn in ipairs(callbacks) do
    fn()
  end
end
_G.wipe = function(t)
  for k in pairs(t) do
    t[k] = nil
  end
end
_G.GetServerTime = function() return math.floor(net:Now()) end
_G.C_EventUtils = { IsEventValid = function() return false end }
_G.C_ChatInfo = { GetGeneralChannelLocalID = function() return 1 end }
_G.GetChannelList = function() return 2, "Trade", false end
_G.InCombatLockdown = function() return false end
_G.IsInGroup = function() return true end
_G.IsInRaid = function() return false end
_G.UIParent = { GetWidth = function() return 1920 end, GetHeight = function() return 1080 end }
local tooltipOwner
_G.GameTooltip = {
  SetOwner = function(_, owner) tooltipOwner = owner end,
  IsOwned = function(_, owner) return tooltipOwner == owner end,
  Hide = function() tooltipOwner = nil end,
  AddLine = noop, Show = noop,
}
_G.CreateFrame = function()
  return {
    SetScript = function(self, name, fn) self[name] = fn end,
    SetSize = function(self, w, h) self.width, self.height = w, h end,
    GetWidth = function(self) return self.width end,
    GetHeight = function(self) return self.height end,
    Show = function(self) self.shown = true end,
    Hide = function(self) self.shown = false end,
    IsShown = function(self) return self.shown end,
    SetEnabled = function(self, enabled) self.enabled = enabled end,
    IsEnabled = function(self) return self.enabled end,
    CreateFontString = function()
      return { SetPoint = noop, GetFont = noop, SetTextColor = noop, SetText = noop }
    end,
    SetFrameStrata = noop, SetClampedToScreen = noop, SetMovable = noop, EnableMouse = noop, RegisterForDrag = noop,
    SetBackdrop = noop, SetBackdropColor = noop, SetBackdropBorderColor = noop, SetPoint = noop, ClearAllPoints = noop,
    SetWidth = noop, SetHeight = noop,
  }
end

local function login(name, rank)
  local r = Replica.new(net, name, { random = random, rankIndex = rank })
  local ns = r.ns
  ns.guildState.state = "in"
  ns.db = {
    profile = { ads = { panelEnabled = true, panel = {} } },
    global = { ads = { posted = {}, personal = {}, nextPersonalId = 1 } },
  }
  T.loadAll({
    "Addon/Src/Ads/AdData.lua", "Addon/Src/Ads/Ads.lua",
    "Addon/Src/Ads/AdsPanelLayout.lua", "Addon/Src/Ads/AdsPanel.lua",
  }, ns)
  local model = ns.ads.Start()
  r:Login()
  ns.adsPanel.Start()
  return model, ns.adsPanel
end

-- Check the actual pooled frames as well as the data driving timers and blinking.
local function expect(panel, expected, description)
  local shown = {}
  for _, btn in ipairs(panel.buttons) do
    if btn:IsShown() then
      shown[#shown + 1] = { btn.ooooId, btn.ooooChannel }
    else
      T.ok(not btn.ooooId and not btn.ooooChannel, "unused button has no stale binding")
    end
  end
  T.eq(shown, expected, description)
  T.eq(#panel.activeButtons, #expected, "active button count follows visible buttons")
  T.eq(panel.frame:IsShown(), #expected > 0, "panel hides when empty")
  T.eq(panel.ticker ~= nil, #expected > 0, "ticker only runs while populated")
end

local officer, ownPanel = login("Officer One", 0)
local member, otherPanel = login("Member One", 5)
net:Advance(100)
local id = officer:Create({ text = "Guild", general = true, trade = true })
local channels = { { id, "general" }, { id, "trade" } }
nextFrame()
expect(ownPanel, channels, "local creation shows both channels")
net:Advance(100)
nextFrame()
expect(otherPanel, channels, "remote creation shows both channels")
local personal = member:CreatePersonal({ text = "Personal", partyRaid = true })
nextFrame()
expect(otherPanel, { channels[1], channels[2], { personal, "partyRaid" } }, "personal ad adds a row")

local hovered = otherPanel.buttons[1]
hovered:OnEnter()
T.ok(tooltipOwner == hovered, "tooltip starts on a guild button")
local draft = officer:Get(id)
draft.active = false
T.ok(officer:Update(id, draft), "save the hidden guild ad")
nextFrame()
expect(ownPanel, {}, "hiding the last guild ad releases every button")
net:Advance(100)
nextFrame()
expect(otherPanel, { { personal, "partyRaid" } }, "remote hide removes only the guild buttons")
T.eq(tooltipOwner, nil, "reused button no longer advertises the old message")
T.ok(hovered.ooooPersonal, "the first pooled button now belongs to the personal ad")

local mine = member:Get(personal)
mine.active = false
T.ok(member:Update(personal, mine), "save the hidden personal ad")
nextFrame()
expect(otherPanel, {}, "hiding the last personal ad clears the panel")
draft.active = true
T.ok(officer:Update(id, draft), "save the visible guild ad")
nextFrame()
expect(ownPanel, channels, "local reactivation restores the panel")
net:Advance(100)
nextFrame()
expect(otherPanel, channels, "remote reactivation restores the panel with no ticker running")
mine.active = true
T.ok(member:Update(personal, mine), "save the visible personal ad")
nextFrame()
expect(otherPanel, { channels[1], channels[2], { personal, "partyRaid" } }, "personal reactivation restores its row")

-- A burst of saves should show the final channel selection without overriding a user's panel preference.
otherPanel:SetEnabled(false)
mine.active = false
T.ok(member:Update(personal, mine), "hide personal ad while panel disabled")
mine.active, mine.partyRaid, mine.trade = true, false, true
T.ok(member:Update(personal, mine), "replace the personal channel and reactivate")
T.eq(#pending, 1, "two updates queue a single panel rebuild")
nextFrame()
expect(otherPanel, {}, "a save respects the disabled panel preference")
otherPanel:SetEnabled(true)
expect(otherPanel, { channels[1], channels[2], { personal, "trade" } }, "enabling shows the final channel list")
T.ok(officer:Delete(id), "delete guild ad")
net:Advance(100)
nextFrame()
expect(otherPanel, { { personal, "trade" } }, "remote deletion leaves only the personal Trade button")
T.ok(member:Delete(personal), "delete personal ad")
nextFrame()
expect(otherPanel, {}, "deleting the last personal ad clears the panel")
T.finish()
