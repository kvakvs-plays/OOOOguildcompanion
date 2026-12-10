local addonName, ns = ...

-- Pure Lua 5.1 layout, drag-bar placement, screen-edge snapping, and elapsed-time formatting helpers
-- for the compact floating guild advertisement panel (Ads/AdsPanel.lua).
--
-- Uses no WoW API so all geometry and formatting behavior is unit-tested on host Lua (Tests/sync_ads.lua).

---@class OOOOAdsPanelRect Bounding rectangle in UIParent coordinates (origin at bottom-left)
---@field left number
---@field right number
---@field top number
---@field bottom number

---@class OOOOAdsSnapResult Result of `snapToEdge`
---@field edge "LEFT"|"RIGHT"|"TOP"|"BOTTOM"|nil Snapped screen edge, or nil when floating freely
---@field x number Clamped left offset
---@field y number Clamped bottom offset

---@class OOOOAdsPanelLayout
local layout = {}
ns.adsPanelLayout = layout

---Default distance in pixels within which dragging snaps the panel flush to a screen edge
layout.SNAP_THRESHOLD = 24
---Elapsed seconds after which an available Trade or General button begins blinking (20 minutes)
layout.BLINK_THRESHOLD = 1200
---Seconds for a blink pulse to ramp up to white
layout.BLINK_RISE = 0.2
---Seconds for a blink pulse to return from white to the button's current color
layout.BLINK_FALL = 0.8
---Total duration of one blink cycle in seconds
layout.BLINK_PERIOD = layout.BLINK_RISE + layout.BLINK_FALL

---Clamps a numeric value to the inclusive range `[low, high]`.
---@param value number
---@param low number
---@param high number
---@return number
local function clamp(value, low, high)
  if value < low then
    return low
  elseif value > high then
    return high
  end
  return value
end

---Formats elapsed seconds since the last post into a compact button label.
---Returns `"post"` when never posted (`nil`) or negative.
---@param elapsedSeconds number|nil
---@return string
function layout.formatElapsed(elapsedSeconds)
  if type(elapsedSeconds) ~= "number" or elapsedSeconds < 0 then
    return "post"
  end
  local seconds = math.floor(elapsedSeconds)
  if seconds < 60 then
    return seconds .. "s"
  elseif seconds < 3600 then
    return math.floor(seconds / 60) .. "m"
  elseif seconds < 86400 then
    return math.floor(seconds / 3600) .. "h"
  end
  return math.floor(seconds / 86400) .. "d"
end

---Chooses which side holds the narrow drag bar: `"TOP"` when the content width is less than or equal to
---its height, or `"LEFT"` when the content height is strictly smaller (places the bar on the smaller side).
---@param contentWidth number
---@param contentHeight number
---@return "TOP"|"LEFT"
function layout.dragBarSide(contentWidth, contentHeight)
  if contentWidth <= contentHeight then
    return "TOP"
  end
  return "LEFT"
end

---Snaps a dragged panel rectangle flush to the nearest screen edge when within `threshold` pixels, and
---clamps coordinates within the visible viewport `[0, screenWidth - width]` and `[0, screenHeight - height]`.
---@param rect OOOOAdsPanelRect
---@param screenWidth number
---@param screenHeight number
---@param threshold number? Defaults to `layout.SNAP_THRESHOLD`
---@return OOOOAdsSnapResult
function layout.snapToEdge(rect, screenWidth, screenHeight, threshold)
  local snap = threshold or layout.SNAP_THRESHOLD
  local width = math.max(0, rect.right - rect.left)
  local height = math.max(0, rect.top - rect.bottom)
  local maxX = math.max(0, screenWidth - width)
  local maxY = math.max(0, screenHeight - height)

  local distLeft = math.max(0, rect.left)
  local distRight = math.max(0, screenWidth - rect.right)
  local distBottom = math.max(0, rect.bottom)
  local distTop = math.max(0, screenHeight - rect.top)

  ---@type "LEFT"|"RIGHT"|"TOP"|"BOTTOM"|nil
  local bestEdge = nil
  local bestDist = snap + 1

  local candidates = {
    { edge = "LEFT", dist = distLeft },
    { edge = "RIGHT", dist = distRight },
    { edge = "BOTTOM", dist = distBottom },
    { edge = "TOP", dist = distTop },
  }
  for _, candidate in ipairs(candidates) do
    if candidate.dist <= snap and candidate.dist < bestDist then
      bestDist = candidate.dist
      bestEdge = candidate.edge
    end
  end

  local x = clamp(rect.left, 0, maxX)
  local y = clamp(rect.bottom, 0, maxY)
  if bestEdge == "LEFT" then
    x = 0
  elseif bestEdge == "RIGHT" then
    x = maxX
  elseif bestEdge == "BOTTOM" then
    y = 0
  elseif bestEdge == "TOP" then
    y = maxY
  end

  return { edge = bestEdge, x = x, y = y }
end

---Re-clamps a persisted position within the current viewport, preserving flush contact on `edge` when set.
---@param x number|nil
---@param y number|nil
---@param width number
---@param height number
---@param screenWidth number
---@param screenHeight number
---@param edge "LEFT"|"RIGHT"|"TOP"|"BOTTOM"|nil
---@return number clampedX
---@return number clampedY
function layout.clampPosition(x, y, width, height, screenWidth, screenHeight, edge)
  local maxX = math.max(0, screenWidth - width)
  local maxY = math.max(0, screenHeight - height)
  local clampedX = clamp(x or 0, 0, maxX)
  local clampedY = clamp(y or 0, 0, maxY)

  if edge == "LEFT" then
    clampedX = 0
  elseif edge == "RIGHT" then
    clampedX = maxX
  elseif edge == "BOTTOM" then
    clampedY = 0
  elseif edge == "TOP" then
    clampedY = maxY
  end

  return clampedX, clampedY
end

---Returns true when `candidate` is more overdue than `best` (never posted beats any elapsed time,
---otherwise larger elapsed time wins).
---@param candidateElapsed number|nil
---@param bestElapsed number|nil
---@return boolean
local function isMoreOverdue(candidateElapsed, bestElapsed)
  if bestElapsed == nil then
    return false
  end
  if candidateElapsed == nil then
    return true
  end
  return candidateElapsed > bestElapsed
end

---Selects the single button entry that should blink, or nil when none qualifies.
---Only runs out of combat, considers only enabled `trade` or `general` buttons whose elapsed time is
---nil (never posted) or strictly over `threshold` (default 20 minutes), and prefers `trade` over `general`.
---@param entries { channel: string, enabled: boolean, elapsed: number|nil }[]
---@param inCombat boolean
---@param threshold number? Defaults to `layout.BLINK_THRESHOLD`
---@return table|nil selected
function layout.selectBlinkTarget(entries, inCombat, threshold)
  if inCombat then
    return nil
  end
  local limit = threshold or layout.BLINK_THRESHOLD
  local bestTrade, bestGeneral = nil, nil
  for _, entry in ipairs(entries) do
    local overdue = entry.elapsed == nil or entry.elapsed > limit
    if entry.enabled and overdue then
      if entry.channel == "trade" then
        if not bestTrade or isMoreOverdue(entry.elapsed, bestTrade.elapsed) then
          bestTrade = entry
        end
      elseif entry.channel == "general" then
        if not bestGeneral or isMoreOverdue(entry.elapsed, bestGeneral.elapsed) then
          bestGeneral = entry
        end
      end
    end
  end
  return bestTrade or bestGeneral
end

---Computes the white-blend factor in `[0, 1]` at `cycleSeconds` into a repeating blink cycle:
---ramps from 0 to 1 over `BLINK_RISE` (0.2s), then returns from 1 to 0 over `BLINK_FALL` (0.8s).
---@param cycleSeconds number
---@return number factor
function layout.blinkFactor(cycleSeconds)
  if type(cycleSeconds) ~= "number" or cycleSeconds < 0 then
    return 0
  end
  local phase = cycleSeconds % layout.BLINK_PERIOD
  if phase < layout.BLINK_RISE then
    return phase / layout.BLINK_RISE
  end
  return 1 - (phase - layout.BLINK_RISE) / layout.BLINK_FALL
end

---Blends an RGB color toward pure white `(1, 1, 1)` by `factor` in `[0, 1]`.
---@param r number
---@param g number
---@param b number
---@param factor number
---@return number outR
---@return number outG
---@return number outB
function layout.blendToWhite(r, g, b, factor)
  local t = clamp(factor or 0, 0, 1)
  return r + (1 - r) * t, g + (1 - g) * t, b + (1 - b) * t
end
