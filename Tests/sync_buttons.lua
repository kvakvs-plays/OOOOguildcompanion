-- Use the embedded AceGUI pool and Button widget with only the client frames stubbed.
local T = dofile("Tests/harness.lua")
local function noop() end

_G.CreateFrame = function()
  local font = { ClearAllPoints = noop, SetPoint = noop, SetJustifyV = noop, SetText = noop }
  return {
    GetFontString = function() return font end,
    Hide = noop, EnableMouse = noop, SetScript = noop, SetParent = noop, ClearAllPoints = noop,
    SetWidth = noop, SetHeight = noop, Enable = noop, Disable = noop,
  }
end

T.loadLibraries()
T.loadAll({
  "Addon/Ace3/AceGUI-3.0/AceGUI-3.0.lua",
  "Addon/Ace3/AceGUI-3.0/widgets/AceGUIWidget-Button.lua",
  "Addon/Src/Window/MainWindow.lua",
}, { slash = { SetDefault = noop } })
local gui = _G.LibStub("AceGUI-3.0")

-- A different addon returns a decorated button to the shared pool.
local toggle = gui:Create("Button")
toggle.frame.icon = "ReadyCheck-Ready"
toggle:Release()
local shared = gui:Create("Button")
T.eq(shared.frame.icon, "ReadyCheck-Ready", "the shared pool retains the previous owner's icon")
shared:Release()

local save = gui:Create("OOOOButton")
T.eq(save.frame.icon, nil, "a guild button starts without the shared icon")
save:SetDisabled(true)
save:Release()
local delete = gui:Create("OOOOButton")
T.ok(delete == save, "guild buttons return to their own pool")
T.eq(delete.disabled, false, "the stock button still resets on reuse")
T.ok(gui:Create("Button") == toggle, "other addons keep their original button")

T.finish()
