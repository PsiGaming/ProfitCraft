-- ProfitCraft: item tooltip
-- Adds to item tooltips:
-- * ProfitCraft's usual price (Prices:GetAuctionPrice: the lower of today's price and the history's usual price; gear
--   per random suffix, from the name in the tooltip's item link) at the AH in use, labelled "neutral AH" for the
--   neutral one; with Alt held, the other AH's (Scan:OtherKey); then the vendor price, or that no merchant takes the
--   item (Items:IsUnsellable). Setting tooltipPrice, on by default.
-- * the disenchant estimate and the possible materials (chance, amount): off by default; /pcraft tooltip on|off.
-- Uses Blizzard's TooltipDataProcessor post-call for item tooltips, as Blizzard's own code does; the item ID
-- is tooltipData.id (Forever source: Blizzard_SharedXMLGame/Tooltip/TooltipUtil.lua).

local _, PC = ...

-- What the price is based on, in grey in front of it, kept short so the tooltip doesn't widen: nothing for a usual
-- price from ProfitCraft's own history; "(Auctionator)" for Auctionator's history or last price; for ProfitCraft's own
-- prices on fewer days than a usual price needs, how many it has, e.g. "(1/3 days)".
local AUCTIONATOR_SOURCES = { ["usual-auctionator"] = true, Auctionator = true }
local function PriceNote(source, days)
  if source == "usual" then return nil end
  if AUCTIONATOR_SOURCES[source] then return "Auctionator" end
  return string.format("%d/%d days", days or 0, PC.History.MIN_DAYS)
end

local function AddPriceLines(tooltip, tooltipData)
  if not (PC.db and PC.db.settings.tooltipPrice) then return end
  if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
  local itemID = tooltipData and tooltipData.id
  if type(itemID) ~= "number" then return end
  local link = tooltip.GetItem and select(2, tooltip:GetItem()) or nil
  local name = link and link:match("|h%[(.-)%]|h")
  -- The AH in use (the neutral one while it's open, else the faction's); Alt held: the other one. The game redraws
  -- the tooltip a few times a second while it shows (GameTooltip_OnUpdate), so pressing Alt switches it.
  local alt = IsAltKeyDown()
  local key = alt and PC.Scan:OtherKey() or PC.Scan:RulesetKey()
  local price, source, days
  if alt then
    price, source, days = PC.Scan:WithKey(key, PC.Prices.GetAuctionPrice, PC.Prices, itemID, name)
  else
    price, source, days = PC.Prices:GetAuctionPrice(itemID, name)
  end
  local sell = PC.Items:GetSellPrice(itemID)
  local unsellable = PC.Items:IsUnsellable(itemID)
  local vendor = sell and sell > 0
  if not price and not vendor and not unsellable and not alt then return end
  local label = PC.Scan:IsNeutralKey(key) and "|cff4fc3f7ProfitCraft|r neutral AH" or "|cff4fc3f7ProfitCraft|r usual price"
  if price then
    local note = PriceNote(source, days)
    tooltip:AddDoubleLine(label, (note and "|cff888888(" .. note .. ")|r " or "") .. PC:FormatMoney(price),
      1, 1, 1, 1, 1, 1)
  elseif alt then
    tooltip:AddDoubleLine(label, "|cff888888no prices yet|r", 1, 1, 1)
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
