-- ProfitCraft: item tooltip
-- Adds to item tooltips:
-- * ProfitCraft's usual price (Prices:GetAuctionPrice: the lower of today's price and the history's usual price; gear
--   per random suffix, from the name in the tooltip's item link) and the vendor price, or that no merchant takes the
--   item (Items:IsUnsellable). Setting tooltipPrice, on by default.
-- * the disenchant estimate and the possible materials (chance, amount): off by default; /pcraft tooltip on|off.
-- Uses Blizzard's TooltipDataProcessor post-call for item tooltips, as Blizzard's own code does; the item ID
-- is tooltipData.id (Forever source: Blizzard_SharedXMLGame/Tooltip/TooltipUtil.lua).

local _, PC = ...

-- What the price is based on, after it in grey; nothing for a usual price from ProfitCraft's own history.
local PRICE_NOTES = {
  ["usual-auctionator"] = "Auctionator's history",
  scan = "today; not 3 days of prices yet",
  history = "newest; not 3 days of prices yet",
  Auctionator = "Auctionator; not 3 days of prices yet",
}

local function AddPriceLines(tooltip, tooltipData)
  if not (PC.db and PC.db.settings.tooltipPrice) then return end
  if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
  local itemID = tooltipData and tooltipData.id
  if type(itemID) ~= "number" then return end
  local link = tooltip.GetItem and select(2, tooltip:GetItem()) or nil
  local name = link and link:match("|h%[(.-)%]|h")
  local price, source = PC.Prices:GetAuctionPrice(itemID, name)
  local sell = PC.Items:GetSellPrice(itemID)
  local unsellable = PC.Items:IsUnsellable(itemID)
  local vendor = sell and sell > 0
  if not price and not vendor and not unsellable then return end
  if price then
    local note = PRICE_NOTES[source]
    tooltip:AddDoubleLine("|cff4fc3f7ProfitCraft|r usual price",
      (note and "|cff888888(" .. note .. ")|r " or "") .. PC:FormatMoney(price), 1, 1, 1, 1, 1, 1)
  end
  if unsellable then
    tooltip:AddDoubleLine(price and "   Vendor" or "|cff4fc3f7ProfitCraft|r vendor", "|cffff5555no merchant takes it|r",
      0.8, 0.8, 0.8)
  elseif vendor then
    tooltip:AddDoubleLine(price and "   Vendor" or "|cff4fc3f7ProfitCraft|r vendor", PC:FormatMoney(sell), 0.8, 0.8, 0.8,
      1, 1, 1)
  end
end

local function AddDisenchantLine(tooltip, tooltipData)
  if not (PC.db and PC.db.settings.tooltipDisenchant) then return end
  if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
  local itemID = tooltipData and tooltipData.id
  if type(itemID) ~= "number" then return end
  local link = tooltip.GetItem and select(2, tooltip:GetItem()) or nil
  local outcomes = PC.Disenchant:GetOutcomes(itemID, link)
  if not outcomes then return end
  -- "?" when a material has no AH price yet; the possible materials are listed either way.
  tooltip:AddDoubleLine("|cff4fc3f7Disenchant|r (est.)", PC:FormatMoney(PC.Disenchant:GetValue(itemID, link)))
  for _, outcome in ipairs(outcomes) do
    local material, chance, low, high = unpack(outcome)
    local amount = low == high and tostring(low) or (low .. "-" .. high)
    tooltip:AddLine(string.format("   |cffffffff%s%%|r  %s  %s", chance, amount, PC.Items:GetName(material)),
      0.8, 0.8, 0.8)
  end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, tooltipData)
    PC:Call("item price tooltip", AddPriceLines, tooltip, tooltipData)
    PC:Call("item tooltip", AddDisenchantLine, tooltip, tooltipData)
  end)
end
