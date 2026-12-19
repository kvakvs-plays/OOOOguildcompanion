local addonName, ns = ...

-- The tab "Ads" of the addon window: a two-column editor for synchronized guild
-- advertisements and locally saved personal advertisements (Ads/AdData.lua, Ads/Ads.lua).
--
-- A widget is never released inside its own callback: buttons mutate state and schedule a refresh.
-- The editor pane is not rebuilt while the user is typing in the message box.

---@class OOOOAdsTabDraft Unsaved editor form state
---@field text string
---@field partyRaid boolean
---@field general boolean
---@field trade boolean
---@field active boolean
---@field personal boolean True for a locally saved personal advertisement

---@class OOOOAdsTab
---@field model OOOOAdsModel|nil The model while the tab is shown
---@field list table|nil AceGUI ScrollFrame for the message list; nil while closed
---@field detail table|nil AceGUI ScrollFrame for the editor form
---@field rows table<string, table> Message id -> AceGUI InteractiveLabel
---@field textBox table|nil Current AceGUI MultiLineEditBox
---@field counterLabel table|nil Current AceGUI Label for `N / 255`
---@field selected string|nil Selected message id
---@field creating boolean true when creating a new message
---@field draft OOOOAdsTabDraft|nil Current form draft
---@field message string|nil Feedback line from the last action
---@field confirmDelete string|nil Id of the message whose Delete button was clicked once
---@field token integer Counts scheduled refreshes so only the latest runs
local tab = { rows = {}, creating = false, token = 0 }
ns.adsTab = tab

local AceGUI = LibStub("AceGUI-3.0")
local data = ns.adData

local TAB_ID = "ads"
local LIST_WIDTH = 300
local BUTTON_WIDTH = 220
local PREVIEW_MAX = 48
local REFRESH_DELAY = 0.3
local BUSY_DELAY = 2

local HIDDEN_COLOR = "|cff808080"
local GUILD_COLOR = "|cffe0b45c"
local PERSONAL_COLOR = "|cff87ceeb"
local MESSAGE_COLOR = "|cffffd100"
local SELECTION_COLOR = { 0.75, 0.75, 0.75, 0.25 }
local ROW_HIGHLIGHT = "Interface\\QuestFrame\\UI-QuestTitleHighlight"

---@type table<string, string>
local REFUSALS = {
  ["not an officer"] = "Only an officer can edit guild advertisements.",
  ["not in guild"] = "Only guild members can manage advertisements.",
  ["not ready"] = "The shared database is not ready.",
  ["empty"] = "Enter message text before saving.",
  ["too long"] = "Message text exceeds " .. data.MAX_TEXT .. " bytes.",
  ["bad character"] = "Message text contains a control character that is not allowed.",
  ["no message"] = "That advertisement no longer exists.",
}

---Escapes `|` so untrusted or arbitrary text cannot inject chat/UI formatting sequences.
---@param text string
---@return string
local function plain(text)
  return (text:gsub("|", "||"))
end

---Returns a user-facing refusal sentence.
---@param reason string|nil
---@return string
local function refusalText(reason)
  return REFUSALS[reason or ""] or ("Refused: " .. tostring(reason) .. ".")
end

---Hides the selection background texture when AceGUI recycles a label.
---@param label table AceGUI InteractiveLabel
local function hideSelection(label)
  label.frame.ooooSelection:Hide()
end

---Shows or hides the silver selection background on an InteractiveLabel row.
---@param label table AceGUI InteractiveLabel
---@param selected boolean
local function setSelection(label, selected)
  local frame = label.frame
  local selection = frame.ooooSelection
  if not selection then
    if not selected then
      return
    end
    selection = frame:CreateTexture(nil, "BACKGROUND")
    selection:SetAllPoints(frame)
    frame.ooooSelection = selection
  end
  selection:SetColorTexture(SELECTION_COLOR[1], SELECTION_COLOR[2], SELECTION_COLOR[3], SELECTION_COLOR[4])
  selection:SetShown(selected)
  label:SetCallback("OnRelease", hideSelection)
end

---Adds a full-width label.
---@param container table
---@param text string
---@param disabled boolean?
---@return table
local function addLabel(container, text, disabled)
  local label = AceGUI:Create("Label")
  label:SetFullWidth(true)
  label:SetFontObject(disabled and GameFontDisable or GameFontHighlight)
  label:SetText(text)
  container:AddChild(label)
  return label
end

---Adds a full-width heading.
---@param container table
---@param text string
local function addHeading(container, text)
  local heading = AceGUI:Create("Heading")
  heading:SetText(text)
  heading:SetFullWidth(true)
  container:AddChild(heading)
end

---Adds a button whose click mutates state and schedules a deferred refresh.
---@param container table
---@param text string
---@param onClick fun()
---@param width number?
---@return table button
local function addButton(container, text, onClick, width)
  local button = AceGUI:Create("OOOOButton")
  button:SetText(text)
  if width then
    button:SetWidth(width)
  else
    button:SetFullWidth(true)
  end
  button:SetCallback("OnClick", function()
    onClick()
    tab:ScheduleRefresh(0)
  end)
  container:AddChild(button)
  return button
end

---Formats the channel tags of a message, e.g. "[P/R] [G] [T]".
---@param msg OOOOAdMessage
---@return string
local function channelTags(msg)
  local tags = {}
  if msg.partyRaid then
    tags[#tags + 1] = "[P/R]"
  end
  if msg.general then
    tags[#tags + 1] = "[G]"
  end
  if msg.trade then
    tags[#tags + 1] = "[T]"
  end
  if #tags == 0 then
    return "|cff808080(no channel)|r"
  end
  return (msg.personal and PERSONAL_COLOR or GUILD_COLOR) .. table.concat(tags, " ") .. "|r"
end

---Builds the display string for one row in the message list.
---@param msg OOOOAdMessage
---@return string
local function rowText(msg)
  local color = msg.personal and PERSONAL_COLOR or GUILD_COLOR
  local scope = msg.personal and "Personal" or "Guild"
  local status = msg.active and (color .. "Active|r") or (HIDDEN_COLOR .. "Hidden|r")
  local preview = msg.text
  if #preview > PREVIEW_MAX then
    preview = preview:sub(1, PREVIEW_MAX - 3) .. "..."
  end
  return color .. scope .. "|r " .. status .. " " .. channelTags(msg) .. "\n" .. color .. plain(preview) .. "|r"
end

---Populates the draft from an existing message or empty defaults.
---@param msg OOOOAdMessage|nil
---@param personal boolean? Scope of a new advertisement
function tab:LoadDraft(msg, personal)
  if msg then
    self.draft = {
      text = msg.text,
      partyRaid = msg.partyRaid,
      general = msg.general,
      trade = msg.trade,
      active = msg.active,
      personal = msg.personal == true,
    }
  else
    self.draft = {
      text = "",
      partyRaid = false,
      general = false,
      trade = false,
      active = true,
      personal = personal == true,
    }
  end
end

---Tells whether the user is currently typing in the message box.
---@return boolean
function tab:IsTyping()
  local box = self.textBox
  if not box then
    return false
  end
  local edit = box.editBox or box.editbox
  return edit ~= nil and edit:HasFocus() == true
end

--------------------------------------------------------------------------------
-- The list
--------------------------------------------------------------------------------

---Rebuilds the left-hand message list.
function tab:UpdateList()
  local scroll = self.list
  local officer = ns.sync:IsOfficer()
  local messages = self.model:List(true, not officer)
  scroll:ReleaseChildren()
  scroll:PauseLayout()
  self.rows = {}

  local function startDraft(personal)
    tab.creating = true
    tab.selected, tab.confirmDelete, tab.message = nil, nil, nil
    tab:LoadDraft(nil, personal)
  end
  local newButtons = AceGUI:Create("SimpleGroup")
  newButtons:SetFullWidth(true)
  newButtons:SetLayout("OOOOLine")
  scroll:AddChild(newButtons)
  if officer then
    local newGuild = addButton(newButtons, "+ New message", function()
      startDraft(false)
    end)
    newGuild:SetUserData("width", 130)
  end
  addButton(newButtons, "+ New personal", function()
    startDraft(true)
  end)

  local activeCount = 0
  for _, msg in ipairs(messages) do
    local label = AceGUI:Create("InteractiveLabel")
    label:SetFullWidth(true)
    label:SetFontObject(GameFontHighlight)
    label:SetText(rowText(msg))
    label:SetHighlight(ROW_HIGHLIGHT)
    setSelection(label, (not self.creating) and msg.id == self.selected)
    local id = msg.id
    label:SetCallback("OnClick", function()
      tab:OnRowClick(id)
    end)
    self.rows[id] = label
    scroll:AddChild(label)
    if msg.active then
      activeCount = activeCount + 1
    end
  end

  if #messages == 0 then
    addLabel(scroll, "No advertisement messages yet.", true)
  end

  scroll:ResumeLayout()
  scroll:DoLayout()
  ns.mainWindow:SetStatus(#messages .. " messages, " .. activeCount .. " active.")
end

---Handles a click on a message row without releasing any list widget.
---@param id string
function tab:OnRowClick(id)
  if not self.list then
    return
  end
  local msg = self.model:Get(id)
  if not msg or (not msg.personal and not ns.sync:IsOfficer()) then
    return
  end
  local previous = (not self.creating) and self.selected and self.rows[self.selected]
  if previous then
    setSelection(previous, false)
  end
  self.creating = false
  self.selected = id
  self.confirmDelete = nil
  self.message = nil
  if self.rows[id] then
    setSelection(self.rows[id], true)
  end
  self:LoadDraft(msg)
  self:UpdateDetail()
end

--------------------------------------------------------------------------------
-- The editor detail
--------------------------------------------------------------------------------

---Adds a bound checkbox to the editor pane.
---@param container table
---@param label string
---@param value boolean
---@param onChanged fun(checked: boolean)
local function addCheckBox(container, label, value, onChanged)
  local check = AceGUI:Create("CheckBox")
  check:SetFullWidth(true)
  check:SetLabel(label)
  check:SetValue(value == true)
  check:SetCallback("OnValueChanged", function(_widget, _event, checked)
    onChanged(checked == true)
  end)
  container:AddChild(check)
end

---Updates the byte counter label for the current draft text.
function tab:UpdateCounter()
  if not self.counterLabel or not self.draft then
    return
  end
  local len = #self.draft.text
  local color = len > data.MAX_TEXT and "|cffff4040" or "|cffc0c0c0"
  self.counterLabel:SetText(color .. len .. " / " .. data.MAX_TEXT .. "|r")
end

---Rebuilds the right-hand editor pane.
function tab:UpdateDetail()
  local scroll = self.detail
  if not scroll then
    return
  end
  scroll:ReleaseChildren()
  scroll:PauseLayout()
  self.textBox = nil
  self.counterLabel = nil

  if self.message then
    addLabel(scroll, MESSAGE_COLOR .. self.message .. "|r")
  end

  if not self.creating and not self.selected then
    local hint = ns.sync:IsOfficer()
      and "Select a message, or add one with \"+ New message\" or \"+ New personal\"."
      or "Select a personal message, or click \"+ New personal\" to add one."
    addLabel(scroll, hint, true)
    addLabel(scroll, "Use /oooo ads to show or hide your posting panel.", true)
    scroll:ResumeLayout()
    scroll:DoLayout()
    return
  end

  if not self.draft then
    self:LoadDraft(self.selected and self.model:Get(self.selected) or nil)
  end
  local draft = self.draft

  local scope = draft.personal and "personal" or "guild"
  addHeading(scroll, (self.creating and "New " or "Edit ") .. scope .. " advertisement")
  addLabel(scroll, draft.personal
    and (PERSONAL_COLOR .. "Saved only on this account. Click a posting button to send it to chat.|r")
    or (GUILD_COLOR .. "Shared with guild members.|r"))

  local box = AceGUI:Create("MultiLineEditBox")
  box:SetLabel("Message text")
  box:SetFullWidth(true)
  box:SetNumLines(4)
  box:SetMaxLetters(data.MAX_TEXT)
  box:DisableButton(true)
  box:SetText(draft.text)
  box:SetCallback("OnTextChanged", function(_widget, _event, value)
    if tab.draft then
      tab.draft.text = value or ""
      tab:UpdateCounter()
    end
  end)
  scroll:AddChild(box)
  self.textBox = box

  self.counterLabel = addLabel(scroll, "", true)
  self:UpdateCounter()

  addHeading(scroll, "Channels")
  addCheckBox(scroll, "Party / Raid", draft.partyRaid, function(checked)
    if tab.draft then
      tab.draft.partyRaid = checked
    end
  end)
  addCheckBox(scroll, "General", draft.general, function(checked)
    if tab.draft then
      tab.draft.general = checked
    end
  end)
  addCheckBox(scroll, "Trade", draft.trade, function(checked)
    if tab.draft then
      tab.draft.trade = checked
    end
  end)

  addHeading(scroll, "Visibility")
  local activeLabel = draft.personal and "Active (visible on your posting panel)" or "Active (visible to guild members)"
  addCheckBox(scroll, activeLabel, draft.active, function(checked)
    if tab.draft then
      tab.draft.active = checked
    end
  end)

  addHeading(scroll, "Actions")
  addButton(scroll, "Save", function()
    if not tab.draft or not tab.model then
      return
    end
    if tab.creating then
      local id, reason
      if tab.draft.personal then
        id, reason = tab.model:CreatePersonal(tab.draft)
      else
        id, reason = tab.model:Create(tab.draft)
      end
      if id then
        tab.creating = false
        tab.selected = id
        tab.confirmDelete = nil
        tab.message = "Saved new advertisement."
        if not ns.adsPanel:IsEnabled() then
          tab.message = tab.message .. " Use /oooo ads to show the posting panel."
        end
        tab:LoadDraft(tab.model:Get(id))
      else
        tab.message = refusalText(reason)
      end
    else
      local ok, reason = tab.model:Update(tab.selected, tab.draft)
      if ok then
        -- Saving an already hidden ad can be a no-op, which fires no sync callback.
        ns.adsPanel:ScheduleRefresh()
        tab.confirmDelete = nil
        tab.message = "Saved changes."
        tab:LoadDraft(tab.model:Get(tab.selected))
      else
        tab.message = refusalText(reason)
      end
    end
  end, BUTTON_WIDTH)

  if self.creating then
    addButton(scroll, "Cancel", function()
      tab.creating = false
      tab.draft = nil
      tab.message = nil
    end, BUTTON_WIDTH)
  else
    local selectedId = self.selected
    local deleteText = self.confirmDelete == selectedId and "Really delete? Click again" or "Delete"
    addButton(scroll, deleteText, function()
      if tab.confirmDelete ~= selectedId then
        tab.confirmDelete = selectedId
        return
      end
      local ok, reason = tab.model:Delete(selectedId)
      if ok then
        tab.selected = nil
        tab.draft = nil
        tab.confirmDelete = nil
        tab.message = "Deleted advertisement."
      else
        tab.message = refusalText(reason)
      end
    end, BUTTON_WIDTH)
  end

  scroll:ResumeLayout()
  scroll:DoLayout()
end

--------------------------------------------------------------------------------
-- The tab
--------------------------------------------------------------------------------

---Rebuilds the list and (when not typing) the detail pane.
function tab:Refresh()
  if not self.list then
    return
  end
  if not ns.guildState:IsInGuild() then
    ns.mainWindow:Open()
    return
  end
  -- Losing officer rank must discard an open guild draft before the editor is rebuilt.
  if not ns.sync:IsOfficer() then
    local selected = self.selected and self.model:Get(self.selected)
    if (self.creating and self.draft and not self.draft.personal) or (selected and not selected.personal) then
      self.selected, self.draft, self.confirmDelete = nil, nil, nil
      self.creating = false
    end
  end
  if self.selected and not self.model:Get(self.selected) then
    self.selected = nil
    if not self.creating then
      self.draft = nil
    end
    self.confirmDelete = nil
  end
  self:UpdateList()
  if self.draft and self:IsTyping() then
    self:ScheduleRefresh(BUSY_DELAY)
  else
    if not self.creating and self.selected and not self.draft then
      self:LoadDraft(self.model:Get(self.selected))
    end
    self:UpdateDetail()
  end
end

---Schedules a debounced refresh; a later call supersedes an earlier one.
---@param delay number? Seconds; defaults to `REFRESH_DELAY`
function tab:ScheduleRefresh(delay)
  self.token = self.token + 1
  local token = self.token
  C_Timer.After(delay or REFRESH_DELAY, function()
    if token == tab.token then
      tab:Refresh()
    end
  end)
end

---Builds the tab content inside `MainWindow`.
---@param container table AceGUI tab group
function tab:Build(container)
  self.token = self.token + 1
  local model = ns.ads.current
  if not model or not ns.guildState:IsInGuild() then
    addLabel(container, model and "This tab is for guild members." or "The shared database is not ready.", true)
    return
  end
  self.model = model

  local root = AceGUI:Create("SimpleGroup")
  root:SetLayout("OOOOColumns")
  root:SetAutoAdjustHeight(false)

  local left = AceGUI:Create("InlineGroup")
  left:SetTitle("Messages")
  left:SetLayout("Fill")
  left:SetAutoAdjustHeight(false)
  left:SetUserData("width", LIST_WIDTH)
  local list = AceGUI:Create("ScrollFrame")
  list:SetLayout("List")
  left:AddChild(list)
  root:AddChild(left)

  local right = AceGUI:Create("InlineGroup")
  right:SetTitle("Editor")
  right:SetLayout("Fill")
  right:SetAutoAdjustHeight(false)
  local detail = AceGUI:Create("ScrollFrame")
  detail:SetLayout("List")
  right:AddChild(detail)
  root:AddChild(right)

  container:AddChild(root)
  root:DoLayout()

  self.list, self.detail = list, detail
  self.creating, self.confirmDelete, self.message = false, nil, nil
  if self.selected then
    self:LoadDraft(model:Get(self.selected))
  else
    self.draft = nil
  end

  ns.sync.RegisterCallback(tab, "OnRecordChanged", function(_event, tableName)
    if tableName == data.TABLE then
      tab:ScheduleRefresh()
    end
  end)
  ns.guildState.RegisterCallback(tab, "OnRosterChanged", function()
    tab:ScheduleRefresh()
  end)
  ns.guildState.RegisterCallback(tab, "OnGuildStateChanged", function()
    tab:ScheduleRefresh(0)
  end)
  self:Refresh()
end

---Cleans up widget references and callbacks when the tab closes.
function tab:Close()
  self.token = self.token + 1
  if self.list then
    ns.sync.UnregisterCallback(tab, "OnRecordChanged")
    ns.guildState.UnregisterCallback(tab, "OnRosterChanged")
    ns.guildState.UnregisterCallback(tab, "OnGuildStateChanged")
  end
  self.list, self.detail, self.model = nil, nil, nil
  self.rows, self.textBox, self.counterLabel = {}, nil, nil
end

ns.mainWindow:RegisterTab({
  id = TAB_ID,
  title = "Ads",
  order = 95,
  Build = function(container)
    tab:Build(container)
  end,
  Close = function()
    tab:Close()
  end,
  IsVisible = function()
    return ns.guildState:IsInGuild()
  end,
})
