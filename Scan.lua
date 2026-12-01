-- ProfitCraft: AH scan data (DESIGN.md section 9)
-- Reads full AH scans (C_AuctionHouse.ReplicateItems) and keeps a small snapshot: for the reagents and products
-- of every recipe seen on the account, the cheapest price levels {price per unit, quantity} plus the total units
-- listed, without the player's own listings. Replaced by every scan. Every listing of other sellers also goes to On
-- Sale (OnSale.lua: price history per item and suffix, finds), 0.3, and to Vendor (Vendor.lua: listings below
-- vendor price), 0.4.0.
-- * The "ProfitCraft: Full scan" button on top of the AH window (bottom of this file): with Auctionator it starts
--   Auctionator's own full scan, without Auctionator our own. At most one full scan per 15 minutes.
-- * With Auctionator: it hooks Auctionator's two scan routines (internal, Auctionator 346/347:
--   AuctionatorFullScanFrameMixin / AuctionatorIncrementalScanFrameMixin :InitiateScan). A full ("replicate") scan,
--   whoever started it, is read along when the game delivers it; a summary scan only gets a chat notice.
-- Forever API: REPLICATE_ITEM_LIST_UPDATE goes to every addon listening; GetReplicateItemInfo(index), index 0 ..
-- GetNumReplicateItems() - 1 (as Auctionator reads it), returns name, texture, count, qualityID, usable, level,
-- levelType, minBid, minIncrement, buyoutPrice, bidAmount, highBidder, bidderFullName, owner, ownerFullName,
-- saleStatus, itemID, hasAllInfo (AuctionHouseDocumentation.lua).

local _, PC = ...

local NOTICE_COLOR = "|cffff8000"  -- orange: the price-history notice
local SUMMARY_COLOR = "|cff33ddff" -- bright cyan: the summary-scan notice, so it stands out in the chat

local Scan = {}
PC.Scan = Scan

local MAX_LEVELS = 40         -- cheapest price levels kept per item
local BATCH = 1000            -- listings read per frame, so the game doesn't stall
local FULL_SCAN_GAP = 15 * 60 -- seconds between full scans of our own
local LOAD_TIMEOUT = 10        -- seconds to wait for incomplete listings' item data

local reading  -- state while a scan is awaited or read

---------------------------------------------------------------------------
-- Which Auction House the prices belong to (DESIGN.md section 6, "AH keys")
---------------------------------------------------------------------------
-- One AH per ruleset (Normal, PvP, ...) and faction, plus the neutral AH of the goblin towns, a market of its own.
-- The game gives no realm name on Forever any more (GetRealmName() "", GetRealmID() 0, seen in game), but the
-- ruleset is the game mode: C_GameRules.GetCurrentGameModeRecordID() = 15 on Normal (seen in game; 14 = PvP per
-- Crafter's Journal). Key = "gm<mode>|<side>", side = the player's faction, or "Neutral" while a neutral AH is open:
-- everything read and recorded then belongs to the neutral AH. Early at login the mode may not be given yet: then
-- the side's newest key (PC.db.lastKey), else "pending|<side>", which Migrate.lua folds into the real key later and
-- never saves.
local NEUTRAL = "Neutral"
-- The neutral AHs' maps: the goblin towns have none of their own, so their zones (Crafter's Journal's list):
-- Stranglethorn Vale (Booty Bay), Tanaris (Gadgetzan), Winterspring (Everlook). A faction-less auctioneer elsewhere
-- (Forever's one at Valanaar, per Crafter's Journal) connects to the player's faction's AH.
local NEUTRAL_AH_MAPS = { [1434] = true, [1446] = true, [1452] = true }
local NEUTRAL_CUT = 0.15  -- the neutral AH's cut (web sources, not confirmed in game)

local neutralOpen = false
local override  -- Scan:WithKey

function Scan:GameMode()
  local rules = C_GameRules
  if not (rules and rules.GetCurrentGameModeRecordID) then return nil end
  local ok, mode = pcall(rules.GetCurrentGameModeRecordID)
  if ok and type(mode) == "number" and mode > 0 then return mode end
end

local function Faction() return UnitFactionGroup("player") or "?" end

-- The key of a side (a faction, or NEUTRAL) on the current ruleset.
function Scan:KeyFor(side)
  local mode = self:GameMode()
  if mode then
    local key = "gm" .. mode .. "|" .. side
    if PC.db and PC.db.lastKey then PC.db.lastKey[side] = key end
    return key
  end
  return PC.db and PC.db.lastKey and PC.db.lastKey[side] or ("pending|" .. side)
end

function Scan:RulesetKey()
  return override or self:KeyFor(neutralOpen and NEUTRAL or Faction())
end

-- The other market than the one in use: the neutral AH, or at a neutral AH the faction's (tooltip with Alt).
function Scan:OtherKey()
  return self:KeyFor(neutralOpen and Faction() or NEUTRAL)
end

function Scan:IsNeutralKey(key)
  key = key or self:RulesetKey()
  return key:sub(-#NEUTRAL - 1) == "|" .. NEUTRAL
end

function Scan:IsNeutralAH() return neutralOpen end

-- Runs fn(...) as if `key` were the AH in use (the tooltip's Alt view), and returns what it returns.
function Scan:WithKey(key, fn, ...)
  local saved = override
  override = key
  local results = { pcall(fn, ...) }
  override = saved
  if not results[1] then error(results[2], 0) end
  return unpack(results, 2)
end

-- The AH's cut of a sale: the neutral AH's while one is open, else the setting.
function PC:AHCut()
  return neutralOpen and NEUTRAL_CUT or self.db.settings.ahCut
end

-- Opening the AH: neutral when the auctioneer belongs to no faction and the player is in one of the goblin towns'
-- zones (registered before the other AUCTION_HOUSE_SHOW handlers, which may read prices).
PC:RegisterEvent("AUCTION_HOUSE_SHOW", function()
  local present = UnitExists("npc") == true
  local npc = present and UnitFactionGroup("npc")
  local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local neutral = present and npc ~= "Alliance" and npc ~= "Horde" and NEUTRAL_AH_MAPS[map] == true
  if neutral ~= neutralOpen then
    neutralOpen = neutral
    PC:Send("PRICES_CHANGED")
  end
end)

PC:RegisterEvent("AUCTION_HOUSE_CLOSED", function()
  if not neutralOpen then return end
  neutralOpen = false
  PC:Send("PRICES_CHANGED")
end)

function Scan:GetSnapshot()
  return PC.db.snapshot[self:RulesetKey()]
end

-- Live prices (so a fresh AH search beats an older full scan, e.g. one from that morning). Every AH search for one item answers with COMMODITY_SEARCH_RESULTS_UPDATED / _ADDED
-- or ITEM_SEARCH_RESULTS_UPDATED / _ADDED to every addon, whoever searched (Blizzard's Buy tab, ProfitCraft's buy
-- dialog and RapidFire); browse searches (Auctionator's Search button) are read further down (LiveBrowse). For the reagents and products of the recipes seen, the listings of
-- other sellers are kept with the time they were seen (PC.db.livePrices[ruleset key][itemID] = { time, levels,
-- total }, levels as in the snapshot); Prices.lua uses whichever is newer, this or the last full scan.
function Scan:GetLive(itemID)
  local live = PC.db.livePrices[self:RulesetKey()]
  return live and live[itemID]
end

-- quiet: the caller sends PRICES_CHANGED once for many items. kind "commodity": all listings of a stackable item
-- (also a reading for reagent prices, Prices:AddReading); "browse": only the cheapest price (marked, so reagent
-- costs leave it out).
local function StoreLive(itemID, byPrice, total, quiet, kind)
  local levels, units = {}, 0
  for price, quantity in pairs(byPrice) do
    levels[#levels + 1] = { price, quantity }
    units = units + quantity
  end
  table.sort(levels, function(a, b) return a[1] < b[1] end)
  local key = Scan:RulesetKey()
  PC.db.livePrices[key] = PC.db.livePrices[key] or {}
  total = math.max(total or 0, units)
  if kind == "commodity" then PC.Prices:AddReading(itemID, levels, total) end
  for i = MAX_LEVELS + 1, #levels do levels[i] = nil end
  PC.db.livePrices[key][itemID] = { time = time(), levels = levels, total = total, browse = kind == "browse" or nil }
  if not quiet then PC:Send("PRICES_CHANGED") end
end

-- Browse searches (AUCTION_HOUSE_BROWSE_RESULTS_UPDATED / _ADDED): what Auctionator's Search button runs (its shopping
-- searches, Auctionator 346 Source_ModernAH/Search/Mixins/DirectSearchProviderMixin.lua: SendBrowseQuery), Blizzard's
-- own search box, and the Vendor quick scan. A browse result has only an item's cheapest price and the units listed
-- in all, and says nothing about how many are that cheap (stored as is, one cheap stack would price the whole
-- supply). So a browse result may only make a recipe look less profitable: it
-- raises a reagent's price when its cheapest is above it (Prices:NoteCheapest; the cheap units are gone), and it
-- lowers a sale price when its cheapest is below it (stored, counted for every unit, marked as a browse result so
-- reagent costs leave it out). A row that includes the player's own listings is still used: its cheapest price is
-- the price to beat.
local function LiveBrowse(rows)
  if not (PC.db and rows) then return end
  local changed = false
  for _, row in ipairs(rows) do
    local itemID = row.itemKey and row.itemKey.itemID
    if itemID and PC.db.recipeItems[itemID] and row.minPrice and (row.totalQuantity or 0) > 0 then
      PC.Prices:NoteCheapest(itemID, row.minPrice)
      local sale = PC.Prices:GetCurrentPrice(itemID)
      if not sale or row.minPrice < sale then
        StoreLive(itemID, { [row.minPrice] = row.totalQuantity }, row.totalQuantity, true, "browse")
      end
      changed = true
    end
  end
  if changed then PC:Send("PRICES_CHANGED") end
end

PC:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function() LiveBrowse(C_AuctionHouse.GetBrowseResults()) end)
PC:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(added) LiveBrowse(added) end)

-- A single-item search shows that item's whole market, so every item searched also goes into the price history
-- (History.lua): stackable goods at their floor without crumbs (OnSale:Floor), others at the cheapest listing of
-- another seller. Browse results (cheapest price only, the kind a summary scan gives) don't: they catch short dips.
local function LiveCommodity(itemID)
  if not (PC.db and itemID) then return end
  local byPrice, own = {}, 0
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0 do
    local result = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if result then
      local mine = result.numOwnerItems or 0
      own = own + mine
      if result.quantity - mine > 0 then
        byPrice[result.unitPrice] = (byPrice[result.unitPrice] or 0) + result.quantity - mine
      end
    end
  end
  -- All units listed (the results may come in pages; the crumb limit needs the whole market).
  local total = C_AuctionHouse.GetCommoditySearchResultsQuantity
    and (C_AuctionHouse.GetCommoditySearchResultsQuantity(itemID) or 0) - own or 0
  local levels, units = {}, 0
  for price, quantity in pairs(byPrice) do
    levels[#levels + 1] = { price, quantity }
    units = units + quantity
  end
  if #levels > 0 then PC.History:Record(itemID, 0, PC.OnSale:Floor(levels, math.max(total, units))) end
  if PC.db.recipeItems[itemID] then StoreLive(itemID, byPrice, total, false, "commodity") end
end

-- Items that aren't commodities: a row's buyoutAmount is the price of one item and the row stands for `quantity`
-- of them (seen in game). Gear's history is per random suffix (OnSale:Variant, from the item key's name).
local function LiveItems(itemKey)
  local itemID = itemKey and itemKey.itemID
  if not (PC.db and itemID) then return end
  local byPrice, cheapest = {}, nil
  for i = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) or 0 do
    local result = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
    if result and result.buyoutAmount and not result.containsOwnerItem then
      byPrice[result.buyoutAmount] = (byPrice[result.buyoutAmount] or 0) + (result.quantity or 1)
      if not cheapest or result.buyoutAmount < cheapest then cheapest = result.buyoutAmount end
    end
  end
  if cheapest then
    local info = C_AuctionHouse.GetItemKeyInfo and C_AuctionHouse.GetItemKeyInfo(itemKey)
    local variant = PC.OnSale:Variant(itemID, info and info.itemName, itemKey.itemSuffix)
    if variant ~= nil then PC.History:Record(itemID, variant, cheapest) end
  end
  if PC.db.recipeItems[itemID] then StoreLive(itemID, byPrice, 0) end
end

for _, event in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED" }) do
  PC:RegisterEvent(event, function(itemID) LiveCommodity(itemID) end)
end
for _, event in ipairs({ "ITEM_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_ADDED" }) do
  PC:RegisterEvent(event, function(itemKey) LiveItems(itemKey) end)
end

function Scan:IsReading()
  return reading ~= nil
end

-- Remember the reagents and products of every recipe seen, so a scan knows what to keep.
PC:Listen("RECIPES_CHANGED", function()
  local wanted = PC.db.recipeItems
  for _, recipe in ipairs(PC.Recipes.list) do
    if recipe.outputItemID then wanted[recipe.outputItemID] = true end
    for _, reagent in ipairs(recipe.reagents) do
      for _, itemID in ipairs(reagent.items) do wanted[itemID] = true end
    end
  end
end)

-- The forms the player's name may take as a seller: Forever names are "First Last" (seen in game); how the AH
-- writes them isn't known yet, so all likely forms count.
local function OwnNames()
  local names = {}
  local short = UnitName("player")
  if short then names[short] = true end
  local first, last = UnitFullName("player")
  if first then
    names[first] = true
    if last and last ~= "" then
      names[first .. " " .. last] = true
      names[first .. "-" .. last] = true
    end
  end
  return names, first or short
end

local function Finish()
  local r = reading
  reading = nil
  local levels, totals, kept = {}, {}, 0
  for itemID, byPrice in pairs(r.items) do
    local list, total = {}, 0
    for price, quantity in pairs(byPrice) do
      list[#list + 1] = { price, quantity }
      total = total + quantity
    end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    PC.Prices:AddReading(itemID, list, total)
    for i = MAX_LEVELS + 1, #list do list[i] = nil end
    levels[itemID], totals[itemID] = list, total
    kept = kept + 1
  end
  PC.db.snapshot[Scan:RulesetKey()] = { time = r.time, levels = levels, totals = totals }
  local incomplete = r.pendingCount > 0
    and string.format(" %d listings stayed incomplete and were left out.", r.pendingCount) or ""
  PC:Print(string.format("scan read: %s listings, prices for %d of your recipe items (%d of your own listings "
    .. "left out).%s", BreakUpLargeNumbers(r.count), kept, r.ownSkipped, incomplete))
  if next(r.wanted) == nil then
    PC:Print("open each of your professions once, so ProfitCraft knows which items to keep from the next scan.")
  end
  if PC.db.settings.debug then
    local forms = {}
    for name in pairs(r.ownForms) do forms[#forms + 1] = "\"" .. name .. "\"" end
    table.sort(forms)
    PC:Print("debug: sellers named like you: " .. (#forms > 0 and table.concat(forms, ", ") or "none"))
  end
  -- The price history first (every mode; On Sale's finds only when it's on), so the recalculation below already
  -- uses today's prices in the usual prices.
  if r.collector and not r.collector.failed then PC:Call("On Sale scan", r.collector.Finish, r.collector) end
  if r.vendor and not r.vendor.failed then PC:Call("Vendor scan", r.vendor.Finish, r.vendor) end
  PC:Call("scan days", function()
    PC.History:NoteScanDay()
    local days = PC.History:ScanDaysInWeek()
    if days < PC.History.MIN_DAYS and PC.db.settings.historyReminder and PC.OnSale:GetMode() ~= "off" then
      PC:Print(string.format("%sPrice history: full scans on %d of the last 7 days. Gear, recipes and other single items "
        .. "need ProfitCraft's own prices on %d different days.|r", NOTICE_COLOR, days, PC.History.MIN_DAYS))
    end
    PC:Send("ONSALE_STATUS")
  end)
  PC:Send("PRICES_CHANGED")
  PC:Send("SCAN_CHANGED")
end

-- Adds one listing (index into the game's scan list) to the snapshot being built. A listing of a recipe item that
-- the game delivers incomplete (hasAllInfo false) is read again once its item data has loaded, as Auctionator
-- does (Source_ModernAH/FullScan/Mixins/Frame.lua, ProcessBatch); everything else is used right away.
local function ReadListing(r, index, retry)
  local name, _, count, quality, _, _, _, _, _, buyout, _, _, _, owner, ownerFull, _, itemID, hasAllInfo =
    C_AuctionHouse.GetReplicateItemInfo(index)
  if r.first and ((owner and owner:find(r.first, 1, true)) or (ownerFull and ownerFull:find(r.first, 1, true))) then
    r.ownForms[ownerFull or owner] = true
  end
  if not itemID then return end
  local wanted = r.wanted[itemID]
  if wanted and not hasAllInfo and not retry then
    r.pending[index] = itemID
    r.pendingCount = r.pendingCount + 1
    C_Item.RequestLoadItemDataByID(itemID)
    return
  end
  if not (buyout and buyout > 0 and count and count > 0) then return end
  if (owner and r.own[owner]) or (ownerFull and r.own[ownerFull]) then
    if wanted then r.ownSkipped = r.ownSkipped + 1 end
    return
  end
  local price = math.floor(buyout / count + 0.5)
  -- On Sale must never break the scan: its first error switches it off for this scan (and is logged).
  if r.collector and not r.collector.failed then
    local ok, err = pcall(r.collector.Add, r.collector, index, itemID, price, count, name, quality)
    if not ok then
      r.collector.failed = true
      PC:ReportError("On Sale scan", err)
    end
  end
  -- Vendor finds (whatever the On Sale mode); the same guard as On Sale's.
  if r.vendor and not r.vendor.failed then
    local ok, err = pcall(r.vendor.Add, r.vendor, index, itemID, buyout, count, name)
    if not ok then
      r.vendor.failed = true
      PC:ReportError("Vendor scan", err)
    end
  end
  if not wanted then return end
  local byPrice = r.items[itemID]
  if not byPrice then
    byPrice = {}
    r.items[itemID] = byPrice
  end
  byPrice[price] = (byPrice[price] or 0) + count
end

-- Done once every listing is read and no incomplete one is still waiting (or the wait timed out).
local function FinishWhenComplete(r)
  if reading == r and r.next >= r.count and r.pendingCount == 0 then Finish() end
end

local function ReadBatch()
  local r = reading
  if not r then return end  -- AH closed meanwhile
  local last = math.min(r.next + BATCH, r.count) - 1
  for i = r.next, last do ReadListing(r, i) end
  r.next = last + 1
  if r.next < r.count then
    C_Timer.After(0, function() PC:Call("read scan", ReadBatch) end)
  elseif r.pendingCount > 0 then
    C_Timer.After(LOAD_TIMEOUT, function()
      if reading == r then Finish() end  -- give up on what never loaded
    end)
  else
    Finish()
  end
end

PC:RegisterEvent("ITEM_DATA_LOAD_RESULT", function(itemID)
  local r = reading
  if not (r and r.pending and r.pendingCount > 0) then return end
  for index, pendingItemID in pairs(r.pending) do
    if pendingItemID == itemID then
      r.pending[index] = nil
      r.pendingCount = r.pendingCount - 1
      ReadListing(r, index, true)
    end
  end
  FinishWhenComplete(r)
end)

-- A full scan has been requested (by Auctionator or by us): wait for the game's data. The server ignores a request
-- inside its 15 minutes (from any addon, maybe another computer), so without an answer the wait ends after
-- ANSWER_TIMEOUT (Crafter's Journal gives up after the same 2 minutes); the 15 minutes still count from this request.
local ANSWER_TIMEOUT = 120
local function Await(message)
  if reading then return end
  local r = { time = time(), waiting = true }
  reading = r
  PC:Print(message)
  PC:Send("SCAN_CHANGED")
  C_Timer.After(ANSWER_TIMEOUT, function()
    if reading ~= r or not r.waiting then return end
    reading = nil
    PC:Print("the Auction House didn't answer the full scan within 2 minutes, so prices are unchanged. It answers "
      .. "one full scan every 15 minutes, whichever addon (or character) asked; the button shows when to try again.")
    PC:Send("SCAN_CHANGED")
  end)
end

PC:RegisterEvent("REPLICATE_ITEM_LIST_UPDATE", function()
  if not (reading and reading.waiting) then return end
  local own, first = OwnNames()
  reading.waiting = false
  reading.count = C_AuctionHouse.GetNumReplicateItems() or 0
  reading.next = 0
  reading.wanted = PC.db.recipeItems
  reading.own, reading.first = own, first
  reading.items, reading.ownForms, reading.ownSkipped = {}, {}, 0
  reading.pending, reading.pendingCount = {}, 0
  -- Price history from every full scan; On Sale's finds only with the On Sale Finder on (Manual or Full Auto).
  reading.collector = PC.OnSale and PC.OnSale:NewScanCollector() or nil
  reading.vendor = PC.Vendor:NewScanCollector()  -- Vendor finds: every full scan (Opportunities, 0.4.0)
  ReadBatch()
end)

PC:RegisterEvent("AUCTION_HOUSE_CLOSED", function()
  if not reading then return end
  reading = nil
  PC:Print("the Auction House closed before the scan was read; prices unchanged.")
  PC:Send("SCAN_CHANGED")
end)

---------------------------------------------------------------------------
-- With Auctionator: follow its scans
---------------------------------------------------------------------------

local SUMMARY_NOTICE = {
  "Auctionator just ran its quick SUMMARY scan. That gives only each item's lowest price, which ProfitCraft can't "
    .. "use for reagent costs, Opportunities or price history.",
  "For a full scan, click \"ProfitCraft: Full scan\" on top of the Auction House window: it runs Auctionator's full "
    .. "scan whatever Auctionator's scan setting is, and ProfitCraft reads it.",
  "(Once per session. Off: ProfitCraft settings, \"Warn when Auctionator runs a summary scan\".)",
}
local summaryNoticeShown = false

-- Only when Auctionator really runs a summary scan, never on opening the AH, and once per session (Auctionator can
-- run one on every AH visit). A few bright chat lines. Off with the "summaryScanWarning" setting.
local function SummaryNotice()
  if not PC.db.settings.summaryScanWarning or summaryNoticeShown then return end
  summaryNoticeShown = true
  for _, line in ipairs(SUMMARY_NOTICE) do PC:Print(SUMMARY_COLOR .. line .. "|r") end
end

-- Each hook checks that a scan really started now (Auctionator sets its scan time when it starts one and refuses
-- otherwise, e.g. within 15 minutes of the last full scan).
local function HookAuctionator()
  local full = AuctionatorFullScanFrameMixin
  if type(full) == "table" and type(full.InitiateScan) == "function" then
    hooksecurefunc(full, "InitiateScan", function(frame)
      PC:Call("Auctionator full scan", function()
        if frame.inProgress and frame.state and frame.state.TimeOfLastReplicateScan == time() then
          Await("reading Auctionator's full scan...")
        end
      end)
    end)
  end
  local summary = AuctionatorIncrementalScanFrameMixin
  if type(summary) == "table" and type(summary.InitiateScan) == "function" then
    hooksecurefunc(summary, "InitiateScan", function(frame)
      PC:Call("Auctionator summary scan", function()
        if frame.doingFullScan and frame.state and frame.state.TimeOfLastBrowseScan == time() then
          SummaryNotice()
        end
      end)
    end)
  end
end

---------------------------------------------------------------------------
-- The "ProfitCraft: Full scan" button on top of the AH window
---------------------------------------------------------------------------
-- One wide button above the AH window's top right corner, where Crafter's Journal puts its own (its UI.lua:
-- CraftersJournalAHButton, 280 x 24, BOTTOMRIGHT on the AH window's TOPRIGHT, 2 px up, created when the AH opens and
-- hidden at the neutral AH). While that button shows, ours sits right on top of it; otherwise in its place.
-- With Auctionator the click starts Auctionator's own full scan (Auctionator.State.FullScanFrameRef:InitiateScan,
-- internal: the frame Auctionator makes when the AH opens; Crafter's Journal calls it the same way), whatever
-- Auctionator's scan-mode setting says: that setting only picks the routine Auctionator's own button and autoscan
-- run. Auctionator stores the scan, the hook above reads it along, and Crafter's Journal (in its Auctionator scan
-- mode) follows any addon's full scan. Without Auctionator: our own ReplicateItems.
-- The 15-minute lock: the server answers one full scan every 15 minutes whoever asks (Crafter's Journal's
-- finding: per account, so every addon and character shares it), and ignores a request inside it. So the button
-- waits for the latest request known from any source:
--   * ours and any other addon's while ProfitCraft runs: hook on C_AuctionHouse.ReplicateItems, saved in
--     ProfitCraftDB.lastFullScan (account-wide, so it carries over to other characters and /reload);
--   * Auctionator's: its saved Auctionator.SavedState.TimeOfLastReplicateScan (internal; what its full-scan frame
--     checks, Source_ModernAH/FullScan/Mixins/Frame.lua CanInitiate, which wants more than 15 minutes);
--   * Crafter's Journal's: its saved CraftersJournalDB.lastFullScan (internal; request times, its own and other
--     addons' it saw, Scanner.lua LastFullScan), for requests made while ProfitCraft wasn't loaded.

local CJ_BUTTON = "CraftersJournalAHButton"
local button, ticking

local function AuctionatorFrame()
  local st = type(Auctionator) == "table" and Auctionator.State
  local f = type(st) == "table" and st.FullScanFrameRef
  if type(f) == "table" and type(f.InitiateScan) == "function" then return f end
end

local function AuctionatorLastScan()
  local state = type(Auctionator) == "table" and Auctionator.SavedState
  local t = type(state) == "table" and state.TimeOfLastReplicateScan
  return type(t) == "number" and t or nil
end

local function CrafterJournalLastScan()
  local db = type(CraftersJournalDB) == "table" and CraftersJournalDB.lastFullScan
  local last
  if type(db) == "table" then
    for _, t in pairs(db) do
      if type(t) == "number" and (not last or t > last) then last = t end
    end
  end
  return last
end

local function SecondsToWait()
  local unlock = (PC.db.lastFullScan or 0) + FULL_SCAN_GAP
  local auctionator = PC.Auctionator:IsAvailable() and AuctionatorLastScan()
  if auctionator then unlock = math.max(unlock, auctionator + FULL_SCAN_GAP + 1) end
  local cj = CrafterJournalLastScan()
  if cj then unlock = math.max(unlock, cj + FULL_SCAN_GAP) end
  return unlock - time()
end

local function UpdateButton()
  local wait = SecondsToWait()
  if reading then
    button:SetText("ProfitCraft: scanning...")
    button:SetEnabled(false)
  elseif wait > 0 then
    button:SetText(string.format("ProfitCraft: next full scan in %d:%02d", math.floor(wait / 60), wait % 60))
    button:SetEnabled(false)
  else
    button:SetText("ProfitCraft: Full scan")
    button:SetEnabled(true)
  end
end

local function Tick()
  if not (button and button:IsVisible()) then
    ticking = false
    return
  end
  UpdateButton()
  C_Timer.After(1, Tick)
end

-- On top of Crafter's Journal's button while it shows, else in its place.
local function Place()
  if not button then return end
  local cj = _G[CJ_BUTTON]
  button:ClearAllPoints()
  if cj and cj:IsShown() then
    button:SetPoint("BOTTOMRIGHT", cj, "TOPRIGHT", 0, 2)
  else
    button:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "TOPRIGHT", 0, 2)
  end
end

-- Crafter's Journal makes its button when the AH opens (and retries a moment later while the AH window isn't
-- loaded), so it may not exist yet when ours is placed: look again shortly, and follow it showing or hiding.
local cjHooked = false
local function FollowCrafterJournal()
  Place()
  local cj = _G[CJ_BUTTON]
  if cj and not cjHooked and cj.HookScript then
    cjHooked = true
    cj:HookScript("OnShow", Place)
    cj:HookScript("OnHide", Place)
  end
end

local function StartScan()
  if reading or SecondsToWait() > 0 then return end
  if PC.Auctionator:IsAvailable() then
    local f = AuctionatorFrame()
    if not f then
      PC:Print("Auctionator isn't ready to scan yet: wait a moment, or close and reopen the Auction House.")
      return
    end
    f:InitiateScan()
    -- The hook on Auctionator's routine starts reading; this covers a frame made before the hook.
    if f.inProgress and type(f.state) == "table" and f.state.TimeOfLastReplicateScan == time() then
      Await("reading Auctionator's full scan...")
    end
    if not reading then PC:Print("Auctionator didn't start a full scan (it allows one every 15 minutes).") end
  else
    Await("full scan started, waiting for the Auction House...")
    C_AuctionHouse.ReplicateItems()
  end
  UpdateButton()
end

local function CreateButton()
  button = CreateFrame("Button", nil, AuctionHouseFrame, "UIPanelButtonTemplate")
  button:SetSize(280, 24)
  button:SetMotionScriptsWhileDisabled(true)
  button:SetScript("OnClick", function() PC:Call("full scan", StartScan) end)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("ProfitCraft full scan", 1, 1, 1)
    if PC.Auctionator:IsAvailable() then
      GameTooltip:AddLine("Runs Auctionator's full scan, whatever Auctionator's own scan setting is, and reads it: "
        .. "prices for your recipes' reagents and products, Opportunities and price history. Auctionator saves it "
        .. "too.", nil, nil, nil, true)
    else
      GameTooltip:AddLine("Reads every auction once: prices for your recipes' reagents and products, Opportunities "
        .. "and price history.", nil, nil, nil, true)
    end
    if _G[CJ_BUTTON] then
      GameTooltip:AddLine("Crafter's Journal reads this scan too (in its Auctionator scan mode, or without "
        .. "Auctionator).", nil, nil, nil, true)
    end
    GameTooltip:AddLine("The Auction House allows one full scan every 15 minutes, whichever addon asks.", nil, nil,
      nil, true)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

PC:RegisterEvent("AUCTION_HOUSE_SHOW", function()
  if not AuctionHouseFrame then return end
  if not button then CreateButton() end
  button:Show()
  FollowCrafterJournal()
  C_Timer.After(0.2, FollowCrafterJournal)
  C_Timer.After(1, FollowCrafterJournal)
  if not ticking then
    ticking = true
    Tick()
  end
end)

PC:Listen("SCAN_CHANGED", function()
  if button and button:IsVisible() then UpdateButton() end
end)

PC:RegisterEvent("PLAYER_LOGIN", function()
  if PC.Auctionator:IsAvailable() then HookAuctionator() end
  -- Any addon's full-scan request (ours, Auctionator's, Crafter's Journal's, ...) starts the server's 15 minutes.
  if C_AuctionHouse and type(C_AuctionHouse.ReplicateItems) == "function" then
    hooksecurefunc(C_AuctionHouse, "ReplicateItems", function() PC.db.lastFullScan = time() end)
  end
end)
