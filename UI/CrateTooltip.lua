-- ProfitCraft: Waylaid Crate tooltips
-- A crate is filled with one of the bundles its tooltip lists (Sources/Crates.lua). This adds which bundle costs the
-- least to buy, priced as a recipe's reagents are (Prices:GetReagentCost: merchant or AH, for the whole amount).

local _, PC = ...

-- Scans and AH searches keep prices only for the items in recipeItems; adding the crate materials there gives them
-- prices without Auctionator too.
PC:Listen("DATA_READY", function()
  for _, bundles in pairs(PC.CRATES) do
    for _, bundle in ipairs(bundles) do PC.db.recipeItems[bundle[1]] = true end
  end
end)

local USE_LINE = Enum.TooltipDataLineType and Enum.TooltipDataLineType.ItemSpellTriggerOnUse or 44

-- Tooltips that already got the lines under their "Use:" line while being built (the tooltip post-call then skips).
local added = {}

local function CrateBundles(tooltip, tooltipData)
  if not PC.db then return end
  if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
  return PC.CRATES[tooltipData and tooltipData.id]
end

local function AddCrateLines(tooltip, bundles)
  local best, bestCost, bestHow, bestListed
  local unpriced = {}
  for _, bundle in ipairs(bundles) do
    local cost, how, listed = PC.Prices:GetReagentCost(bundle[1], bundle[2])
    if not cost then
      unpriced[#unpriced + 1] = PC.Items:GetName(bundle[1])
    elseif not bestCost or cost < bestCost then
      best, bestCost, bestHow, bestListed = bundle, cost, how, listed
    end
  end
  local label = "|cff4fc3f7Cheapest fill|r"
  if not best then
    tooltip:AddDoubleLine(label, PC.Prices:FormatReagent(nil), 1, 1, 1)
    return
  end
  tooltip:AddDoubleLine(label .. "  " .. best[2] .. " x " .. PC.Items:GetName(best[1]),
    PC.Prices:FormatReagent(bestCost, bestHow, bestListed), 1, 1, 1)
  -- A bundle without a price might be cheaper still.
  if #unpriced > 0 then
    tooltip:AddLine("   no price for " .. table.concat(unpriced, ", "), 0.53, 0.53, 0.53)
  end
end

-- Right under the bundle list (the author, 2026-11-29): a line post-call runs as soon as a line has been added
-- (Forever source: Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua, ProcessLineData), so lines added there come
-- straight after it. Only when the "Use:" line holds the list itself (its text contains the last bundle's name);
-- otherwise the lines go at the bottom, after a blank line.
local function OnUseLine(tooltip, lineData)
  local info = tooltip.GetProcessingTooltipInfo and tooltip:GetProcessingTooltipInfo()
  local bundles = CrateBundles(tooltip, info and info.tooltipData)
  if not bundles then return end
  local text = lineData and lineData.leftText
  local last = PC.Items:GetName(bundles[#bundles][1])
  if type(text) ~= "string" or not text:find(last, 1, true) then return end
  AddCrateLines(tooltip, bundles)
  added[tooltip] = true
end

local function OnItemTooltip(tooltip, tooltipData)
  local done = added[tooltip]
  added[tooltip] = nil
  local bundles = CrateBundles(tooltip, tooltipData)
  if not bundles or done then return end
  tooltip:AddLine(" ")
  AddCrateLines(tooltip, bundles)
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
  if TooltipDataProcessor.AddLinePostCall then
    TooltipDataProcessor.AddLinePostCall(USE_LINE, function(tooltip, lineData)
      PC:Call("crate tooltip", OnUseLine, tooltip, lineData)
    end)
  end
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, tooltipData)
    PC:Call("crate tooltip", OnItemTooltip, tooltip, tooltipData)
  end)
end
