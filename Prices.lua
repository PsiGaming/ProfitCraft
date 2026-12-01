-- ProfitCraft: Prices
-- The one place that answers "what does item X cost / sell for?" (DESIGN.md sections 5 and 9).
-- AH prices come from ProfitCraft's scan snapshot (Scan.lua) when it is at least as recent as Auctionator's price,
-- else from Auctionator.
-- * Today's price (GetCurrentPrice) = the cheapest level of the snapshot or the newer AH search, after the crumb
--   limit: price levels holding less than crumbPercent % of all units listed are ignored for stackable items.
-- * Sale price, the "usual price" shown everywhere (GetAuctionPrice) = the lower of today's price and the price
--   history's usual price (History.lua: the lower of the 7-day and 2-day medians of daily prices, 3 days needed;
--   stackable goods may use Auctionator's history meanwhile). You can't sell above today's cheapest listing, and a
--   short pump doesn't make the usual price; a real rise counts within about two days. Without enough history:
--   today's price; with nothing listed today: the usual price. Gear has its history per random suffix.
-- * Reagent cost = a per-unit price from the readings (below) times the quantity, but never less than buying that
--   quantity from the latest listings, cheapest first (reagents can be bought by quantity on Forever). No crumb
--   limit: the readings do that job. Until an item has a reading: the old rule, the listings after the crumb limit.
-- * Browse results (cheapest price only) never count for reagent costs, except to raise the price (Scan.lua).
--
-- Readings (DESIGN.md section 19): each time all of an item's listings are seen (a full scan, a single-item
-- search), the average price of its cheapest 5% of units, and the price at which its cheapest quarter of units ends
-- (the quarter mark: a deep dip in the cheapest 5% doesn't move it, half the market moving does). One per clock
-- hour (a later one replaces it), the last 24 hours kept, per ruleset key: ProfitCraftDB.readings[key][itemID] =
-- { {time, price, quarter mark}, ... }. A reagent's price = their average weighted by age (half-life 6 hours), leaving out dips: readings
-- more than 20% below their median; never below the latest reading (a rise counts at once: the cheap units are
-- gone); with fewer than 3 readings, the latest. A real drop: when a new reading's quarter mark is at least 5%
-- below the price in use (a quarter of all units listed that much cheaper), the market has moved, and the readings
-- start again from it.

local _, PC = ...

local Prices = {}
PC.Prices = Prices

local SCAN_DAY_0 = time({ year = 2020, month = 1, day = 1, hour = 0 })  -- Auctionator's day numbering

local function DayNumber(t)
  return math.floor((t - SCAN_DAY_0) / 86400)
end

-- ProfitCraft's own price levels for an item ({ {price per unit, quantity}, ... }, cheapest first) and the total units
-- listed: from the newer of the last full scan and the last AH search that showed the item (Scan:GetLive); nil when
-- there are none or Auctionator's price is from a later day (same day: ours).
-- mode nil: sale prices (crumb limit); "reagent": without browse results, crumb limit; "raw": without browse
-- results, every level.
local function ScanLevels(itemID, mode)
  local snapshot = PC.Scan:GetSnapshot()
  local live = PC.Scan:GetLive(itemID)
  if live and live.browse and mode then live = nil end
  local levels, total, seen
  if live and not (snapshot and snapshot.levels[itemID] and snapshot.time > live.time) then
    levels, total, seen = live.levels, live.total, live.time
  elseif snapshot then
    levels, total, seen = snapshot.levels[itemID], snapshot.totals[itemID] or 0, snapshot.time
  end
  if not levels or #levels == 0 then return nil end
  -- (Auctionator's prices aren't the neutral AH's: there only ProfitCraft's own data counts)
  local age = not PC.Scan:IsNeutralKey() and PC.Auctionator:GetAuctionAge(itemID)
  if age and age < DayNumber(time()) - DayNumber(seen) then return nil end
  if mode == "raw" or PC.Items:GetStackSize(itemID) == 1 then return levels, total end  -- gear: every listing counts
  local minimum = total * PC.db.settings.crumbPercent / 100
  local kept = {}
  for _, level in ipairs(levels) do
    if level[2] >= minimum then kept[#kept + 1] = level end
  end
  if #kept == 0 then return levels, total end  -- every level is tiny: a scattered market, use it as it is
  return kept, total
end

-- AH price per item in copper (what a sale fetches) and its source; or nil.
function Prices:GetCurrentPrice(itemID)
  local levels = ScanLevels(itemID)
  if levels then return levels[1][1], "scan" end
  if PC.Scan:IsNeutralKey() then return nil end  -- Auctionator's prices aren't the neutral AH's
  local price = PC.Auctionator:GetAuctionPrice(itemID)
  if price then return price, "Auctionator" end
  return nil
end

-- name: the item's full name for gear (it carries the random suffix, e.g. from a bag item's link); without it the
-- item's base name is used, right for crafted gear. Returns the price and where it came from: "usual" (own history),
-- "usual-auctionator" (Auctionator's history, stackable goods while ours is short), "scan" (today's listings),
-- "history" (gear: its own newest daily price) or "Auctionator" (Auctionator's last price); nil when nothing is known.
-- Third value: the days of ProfitCraft's own prices for it in the last 7 (History:CountDays; 0 when not known).
-- Gear: Auctionator's price mixes every random suffix of the item (one price per item ID on Forever), so the suffix's
-- own newest price comes first.
function Prices:GetAuctionPrice(itemID, name)
  local now, source = self:GetCurrentPrice(itemID)
  local variant = PC.OnSale:Variant(itemID, name or (C_Item.GetItemInfo(itemID)))
  if variant == nil then return now, source, 0 end  -- gear whose name isn't loaded yet: no history to look up
  if variant ~= 0 and source ~= "scan" then
    local newest = PC.History:GetDays(itemID, variant)[1]
    if newest then now, source = newest[2], "history" end
  end
  local days = PC.History:CountDays(itemID, variant)
  local usual, usualSource = PC.History:GetUsual(itemID, variant, PC.OnSale:IsStackable(itemID))
  if usual and (not now or usual <= now) then
    return usual, usualSource == "own" and "usual" or "usual-auctionator", days
  end
  return now, source, days
end

-- How each price source is named on screen, in front of a reagent's price: "(Vend)" / "(AH)".
Prices.SOURCE_LABEL = { vendor = "Vend", ah = "AH", ["ah-cheaper"] = "AH" }

-- A reagent's price with its source in front, e.g. "(Vend) 10c", so the amounts stay right-aligned; "only N listed"
-- after it when the AH has fewer than needed; or a grey "no price".
function Prices:FormatReagent(total, how, listed)
  if not total then return "|cff888888no price|r" end
  local text = "|cff888888(" .. (self.SOURCE_LABEL[how] or "?") .. ")|r " .. PC:FormatMoney(total)
  if listed then text = text .. " |cffff8888(only " .. listed .. " listed)|r" end
  return text
end

---------------------------------------------------------------------------
-- Readings: reagent prices with dip protection (see the top of this file)
---------------------------------------------------------------------------

local BAND_SHARE = 0.05       -- a reading's price: the cheapest 5% of units
local QUARTER_SHARE = 0.25    -- and where the cheapest quarter ends, to tell a real drop from a dip
local DIP_LIMIT = 0.8         -- readings under 80% of the median are left out
local MOVE_LIMIT = 0.95       -- quarter mark at least 5% under the price in use: the market has moved
local KEEP_SECONDS = 24 * 3600
local HALF_LIFE = 6 * 3600    -- a reading 6 hours old counts half as much as a new one
local MIN_READINGS = 3

-- Average price per unit of the cheapest `share` of `total` units (of all the levels hold, if fewer).
local function CheapestAverage(levels, total, share)
  local want = math.max(1, math.ceil(total * share))
  local need, cost = want, 0
  for _, level in ipairs(levels) do
    local take = math.min(need, level[2])
    cost = cost + take * level[1]
    need = need - take
    if need == 0 then return cost / want end
  end
  return cost / (want - need)
end

-- Price of the unit at which the cheapest `share` of `total` units ends; nil when the levels hold fewer.
local function MarkPrice(levels, total, share)
  local want, seen = math.max(1, math.ceil(total * share)), 0
  for _, level in ipairs(levels) do
    seen = seen + level[2]
    if seen >= want then return level[1] end
  end
  return nil
end

-- What buying `quantity` from the levels costs, cheapest first; beyond the levels at the dearest one.
local function LadderCost(levels, quantity)
  local need, cost = quantity, 0
  for _, level in ipairs(levels) do
    local take = math.min(need, level[2])
    cost = cost + take * level[1]
    need = need - take
    if need == 0 then break end
  end
  if need > 0 then cost = cost + need * levels[#levels][1] end
  return cost
end

local function Readings(itemID, create)
  local key = PC.Scan:RulesetKey()
  local all = PC.db.readings
  if create then
    all[key] = all[key] or {}
    all[key][itemID] = all[key][itemID] or {}
  end
  local list = all[key] and all[key][itemID]
  local now = time()
  while list and list[1] and list[1][1] < now - KEEP_SECONDS do table.remove(list, 1) end
  return list
end

-- Price per unit from a list of readings (oldest first) and the time of the latest; nil when there are none.
local function ReadingPrice(list)
  local count = list and #list or 0
  if count == 0 then return nil end
  local latest = list[count]
  if count < MIN_READINGS then return latest[2], latest[1] end
  local values = {}
  for i, reading in ipairs(list) do values[i] = reading[2] end
  local floor = PC.History.Median(values) * DIP_LIMIT
  local now, sum, weights = time(), 0, 0
  for _, reading in ipairs(list) do
    if reading[2] >= floor then
      local weight = 0.5 ^ ((now - reading[1]) / HALF_LIFE)
      sum, weights = sum + reading[2] * weight, weights + weight
    end
  end
  local average = weights > 0 and sum / weights or latest[2]
  return math.max(average, latest[2]), latest[1]
end

local function StoreReading(itemID, price, quarter)
  local list = Readings(itemID, true)
  local current = ReadingPrice(list)
  if current and quarter and quarter <= current * MOVE_LIMIT then
    for i = #list, 1, -1 do list[i] = nil end
  end
  local now, last = time(), list[#list]
  if last and math.floor(last[1] / 3600) == math.floor(now / 3600) then
    last[1], last[2], last[3] = now, price, quarter
  else
    list[#list + 1] = { now, price, quarter }
  end
end

-- All of an item's listings were seen: levels cheapest first ({ {price per unit, quantity}, ... }), total units.
function Prices:AddReading(itemID, levels, total)
  local units = 0
  for _, level in ipairs(levels) do units = units + level[2] end
  if units == 0 then return end
  total = math.max(total or 0, units)
  StoreReading(itemID, CheapestAverage(levels, total, BAND_SHARE), MarkPrice(levels, total, QUARTER_SHARE))
end

-- A browse result showed the item's cheapest price: when that's above the reagent price, the cheap units are gone,
-- so it counts as a reading. A lower one doesn't count (it says nothing about how many are that cheap).
function Prices:NoteCheapest(itemID, price)
  local current = ReadingPrice(Readings(itemID))
  if current and price > current then StoreReading(itemID, price, nil) end
end

-- A reagent's price per unit from the readings; nil without readings or when Auctionator's price is from a later day.
function Prices:GetReadingPrice(itemID)
  local price, seen = ReadingPrice(Readings(itemID))
  if not price then return nil end
  local age = not PC.Scan:IsNeutralKey() and PC.Auctionator:GetAuctionAge(itemID)
  if age and age < DayNumber(time()) - DayNumber(seen) then return nil end
  return price
end

-- Cost of `quantity` (default 1) of one reagent: the lower of the merchant price and the AH cost for that quantity.
-- Returns the total cost, how it was priced ("vendor", "ah" when no merchant price is known, "ah-cheaper"), and,
-- when the AH lists fewer units than needed, how many it lists (the rest is counted at its dearest kept price).
-- Returns nil if neither price is known.
function Prices:GetReagentCost(itemID, quantity)
  quantity = quantity or 1
  local vendor = PC.Auctionator:GetVendorPrice(itemID)
  local auction, listed
  local unit = self:GetReadingPrice(itemID)
  local levels, total = ScanLevels(itemID, unit and "raw" or "reagent")
  if levels then
    auction = LadderCost(levels, quantity)
    if unit then auction = math.max(auction, unit * quantity) end
    if total < quantity then listed = total end
  elseif unit then
    auction = unit * quantity
  elseif not PC.Scan:IsNeutralKey() then  -- (Auctionator's prices aren't the neutral AH's)
    local price = PC.Auctionator:GetAuctionPrice(itemID)
    auction = price and price * quantity
  end
  if vendor and (not auction or vendor * quantity <= auction) then return vendor * quantity, "vendor" end
  if auction then return auction, vendor and "ah-cheaper" or "ah", listed end
  return nil
end
