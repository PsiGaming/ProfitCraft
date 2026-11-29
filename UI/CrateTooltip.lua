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

local function AddCrateLines(tooltip, tooltipData)
  if not PC.db then return end
  if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
  local bundles = PC.CRATES[tooltipData and tooltipData.id]
  if not bundles then return end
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
  tooltip:AddLine(" ")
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

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, tooltipData)
    PC:Call("crate tooltip", AddCrateLines, tooltip, tooltipData)
  end)
end
