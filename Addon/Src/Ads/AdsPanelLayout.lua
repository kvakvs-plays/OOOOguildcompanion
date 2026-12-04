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
