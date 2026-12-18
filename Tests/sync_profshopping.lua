-- Host coverage of the optional Auctionator button with AceGUI and Auctionator API stubs.
local T = dofile("Tests/harness.lua")

local AceGUI = {}
local function noop() end

---A widget records the text, enabled state, and callbacks used by the recipe detail.
---@param kind string
---@return table
function AceGUI:Create(kind)
  local widget = { type = kind, frame = {}, callbacks = {} }
  for _, method in ipairs({ "SetFullWidth", "SetFontObject", "SetImage", "SetImageSize", "SetWidth" }) do
    widget[method] = noop
  end
  function widget:SetText(text) self.text = text end
  function widget:SetLabel(text) self.label = text end
  function widget:SetDisabled(disabled) self.disabled = disabled end
  function widget:SetCallback(event, callback) self.callbacks[event] = callback end
  return widget
end

_G.LibStub = function() return AceGUI end
_G.issecretvalue = function() return false end
_G.C_Item = { GetItemInfo = function() return nil end }
_G.C_TradeSkillUI = { GetRecipeItemLink = function() return nil end }
local tooltip = {}
_G.GameTooltip = {
  SetOwner = function(_self, owner) tooltip.owner = owner end,
  AddLine = function(_self, text) tooltip.text = text end,
  Show = function() tooltip.shown = true end,
  Hide = function() tooltip.shown = false end,
}

local status
local ns = {
  mainWindow = {
    RegisterTab = noop,
    SetStatus = function(_self, text) status = text end,
  },
  professionRecipes = { ProfessionName = function() return "Tailoring" end },
}
T.load("Addon/Src/Professions/ProfessionSearchTab.lua", ns)
local tab = ns.professionSearchTab
local detail = {
  id = 3757, name = "Woolen Bag", itemId = 4240, count = 2,
  reagents = {
    { itemId = 2997, name = "Bolt of Woolen Cloth", count = 3 },
    { itemId = 2321, name = "Fine Thread", count = 1 },
    { itemId = 2997, name = "Bolt of Woolen Cloth", count = 2 },
  },
  crafters = {}, nonCrafters = {},
}
tab.selectedId = detail.id
tab.model = { Detail = function() return detail end }
local scroll = { children = {} }
function scroll:ReleaseChildren() self.children = {} end
function scroll:AddChild(widget) self.children[#self.children + 1] = widget end
scroll.PauseLayout, scroll.ResumeLayout, scroll.DoLayout = noop, noop, noop
tab.detail = scroll

---Rebuilds the detail and finds the shopping button, if available.
---@return table|nil
local function shoppingButton()
  tab:UpdateDetail()
  for _, widget in ipairs(scroll.children) do
    if widget.type == "OOOOButton" and widget.text == "Shopping list" then
      return widget
    end
  end
end

_G.Auctionator = nil
T.eq(shoppingButton(), nil, "no Auctionator leaves the recipe view available without a shopping button")
_G.Auctionator = { API = { v1 = {} } }
T.eq(shoppingButton(), nil, "missing shopping API hides the button")

local terms, lists, requestedName = {}, {}, nil
local api = {
  ConvertToSearchString = function(caller, term)
    terms[#terms + 1] = { caller = caller, term = term }
    return term.searchString .. ":" .. term.quantity
  end,
  CreateShoppingList = function(caller, name, searches)
    lists[#lists + 1] = { caller = caller, name = name, searches = searches }
  end,
}
_G.Auctionator = {
  API = { v1 = api },
  Shopping = { ListManager = {
    GetUnusedName = function(_self, name)
      requestedName = name
      return name .. " 2"
    end,
  } },
}

local button = shoppingButton()
T.ok(button, "installed Auctionator adds the shopping button")
T.ok(not button.disabled, "loaded reagent names enable the button")
button.callbacks.OnEnter(button)
T.eq(tooltip.owner, button.frame, "shopping tooltip belongs to the button")
T.eq(tooltip.text, "Add to auctionator shopping lists", "shopping tooltip uses the requested text")
T.ok(tooltip.shown, "entering the button shows its tooltip")
button.callbacks.OnLeave(button)
T.eq(tooltip.shown, false, "leaving the button hides its tooltip")
button.callbacks.OnClick(button)
T.eq(requestedName, "Woolen Bag", "the list uses the recipe name with Auctionator's unused-name helper")
T.eq(terms, {
  { caller = "OOOOguildcompanion", term = { searchString = "Bolt of Woolen Cloth", isExact = true, quantity = 5 } },
  { caller = "OOOOguildcompanion", term = { searchString = "Fine Thread", isExact = true, quantity = 1 } },
}, "one craft uses exact material names and combines duplicate material quantities")
T.eq(lists, {
  { caller = "OOOOguildcompanion", name = "Woolen Bag 2", searches = { "Bolt of Woolen Cloth:5", "Fine Thread:1" } },
}, "click creates one list without overwriting an existing recipe list")
T.ok(type(status) == "string" and #status > 0, "adding a list gives status feedback")

local convert = api.ConvertToSearchString
api.ConvertToSearchString = function() error("Auctionator failed") end
status = nil
button = shoppingButton()
button.callbacks.OnClick(button)
T.ok(type(status) == "string" and status:find("Could not", 1, true), "an Auctionator error gives failure feedback")
T.eq(#lists, 1, "a failed conversion creates no incomplete shopping list")
api.ConvertToSearchString = convert

detail.reagents[2].name = nil
button = shoppingButton()
T.ok(button and button.disabled, "an unresolved material name disables the button")
T.eq(#lists, 1, "rendering unresolved materials creates no partial list")
detail.reagents[2].name = "Fine Thread"
T.ok(not shoppingButton().disabled, "a later detail refresh enables the button after names load")
detail.reagents = {}
T.eq(shoppingButton(), nil, "a recipe without materials has no shopping button")
tab.selectedId = nil
T.eq(shoppingButton(), nil, "no recipe selection has no shopping button")

T.finish()
