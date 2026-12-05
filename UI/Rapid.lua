-- ProfitCraft: RapidFire (watch list & quick buy; FEATURES.md "RapidFire: watch list & quick buy")
-- While the AH is open and RapidFire runs, all watched items are checked together in rounds (how Point Blank Sniper
-- searches, Source/Scan/KeyCache.lua): one list search (C_AuctionHouse.SearchForItemKeys: each item's cheapest price),
-- the next sent as soon as the answer arrives, or `interval` seconds after the last one was sent if that is later
-- (0 = as fast as the AH answers). Every request waits until the AH's throttle says it may be sent
-- (C_AuctionHouse.IsThrottledMessageSystemReady). An item at or under its max gets one item search
-- (C_AuctionHouse.SendSearchQuery; 100 a minute, Forever API docs) for its quantities, read on
-- COMMODITY_SEARCH_RESULTS_UPDATED / _ADDED, which shows the popup. While the popup shows, only that item is
-- searched (item searches, every MIN_SPACING), so the AH's current search is the item being bought, as when buying
-- through Blizzard's own window. The buy key (default Space) is armed for as long as RapidFire runs
-- (SetOverrideBindingClick): a press buys when the popup offers a deal and does nothing otherwise, so it can be pressed
-- ahead of a deal.
-- Recent deals (seen, pressed, outcome) are listed at the bottom of the history panel, in memory only.
-- Buying: StartCommoditiesPurchase(itemID, quantity) straight from the click, as Auctionator calls it (with "Send
-- price", experimental: a third argument, the expected price per unit, as Blizzard's Buy tab passes it); then
-- COMMODITY_PRICE_UPDATED and ConfirmCommoditiesPurchase (Blizzard's buy dialog does the same, Forever source:
-- Blizzard_AuctionHouseUI/Shared/Blizzard_AuctionHouseBuyDialog.lua). Starting needs the player's key press or click (HasRestrictions, Forever docs).
-- The quantity is taken from the live listings at that moment, capped by the money to keep; the quote must not
-- exceed the expected cost of exactly those units, else it is cancelled. No quote within QUOTE_TIMEOUT or no result
-- within RESULT_TIMEOUT: cancelled, scanning goes on. A Blizzard block (ADDON_ACTION_BLOCKED/FORBIDDEN) is reported.
-- Short-term history: the cheapest price at each check, last HISTORY_SECONDS, in memory only.
-- Stackable goods only (bought by quantity); the player's own units are left out (numOwnerItems).

local ADDON_NAME, PC = ...

local Rapid = {}
PC.Rapid = Rapid

local MAX_ITEMS = 30
local VISIBLE_ROWS = 10         -- watch-list rows shown; more items scroll
local FLASH_SECONDS = 1.5
local MIN_SPACING = 0.6         -- seconds between two item searches at most: Blizzard's 100 searches a minute
local THROTTLE_RETRY = 0.1      -- seconds to wait when the AH's throttle isn't ready
local KEYS_TIMEOUT = 2          -- seconds to wait for a list search's answer before sending the next
local QUOTE_TIMEOUT = 5
local RESULT_TIMEOUT = 10
local HISTORY_SECONDS = 15 * 60
local HISTORY_BARS = 60
local LOG_LINES = 5
local INTERVALS = { 0, 0.6, 1, 3, 5, 10, 30, 60, 300 }  -- seconds between rounds at least; 0 = Turbo (as fast as the AH answers)
local TOLERANCES = { 0, 5, 10, 15, 20, 25 }  -- % above the max price a purchase may still cost on average
local ROW_HEIGHT = 24
local BUY_BUTTON_NAME = "ProfitCraftRapidFireBuy"
local SORT_BY_PRICE = { { sortOrder = Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } }

local panel, historyPanel, popup, buyButton, statusText, startButton, idBox, keyButton, keepInput
local intervalSlider, scrollBar, targetBox, targetText, resetButton
local rows = {}
local offset = 0     -- watch-list items scrolled past (row 1 shows item offset + 1)
local running, generation, lastCheck = false, 0, nil
local listings = {}  -- itemID -> { {unit price, units of other sellers}, ... } cheapest first, from the live search
local history = {}   -- itemID -> { {time, cheapest unit price}, ... } oldest first
local pending        -- the purchase in progress: { itemID, quantity, expected, confirmed, token, cost }
local lastRequest     -- the last purchase request sent: { itemID, version of the item's listings then }
local listingsVersion = {}  -- itemID -> count of listing updates (a new state of the listings allows a new request)
local session = { spent = 0, items = {}, order = {} }  -- RapidFire purchases during this AH visit (itemID -> {units, cost})
local sessionText
local popupItemID    -- the item the popup offers
local selectedItemID -- the item the history panel shows
local log = {}       -- recent deals, newest first (text lines)
local seen           -- the deal the popup shows: { itemID, at (GetTime), pressed (seconds after `at`) }
local cheapest = {}  -- itemID -> cheapest unit price last seen (0 = none listed), for the list's "now" column
local checked = {}   -- itemID -> the cheapest price its last item search was sent for
local keysSent       -- GetTime() when the list search in flight was sent
local keysRound      -- seconds the last list search took to answer

local function Data() return PC.db.rapidFire end

local function Debug(message)
  if PC.db.settings.debug then PC:Print("RapidFire: " .. message) end
end

local function Entry(itemID)
  for _, entry in ipairs(Data().items) do
    if entry.itemID == itemID then return entry end
  end
end

local function ActiveItems()
  local list = {}
  for _, entry in ipairs(Data().items) do
    if entry.on then list[#list + 1] = entry end
  end
  return list
end

local function ItemName(itemID)
  return PC.Items:GetName(itemID) or ("item " .. itemID)
end

local function DurationText(seconds)
  if seconds == 0 then return "Turbo" end
  if seconds >= 60 then return (seconds / 60) .. " m" end
  return string.format("%g s", math.floor(seconds * 10 + 0.5) / 10)
end

-- The highest price per unit RapidFire may pay for an item: its max, and for items added from the Vendor page
-- (entry.vendorPrice) never as much as a vendor pays, so a vendor flip never loses money.
local function Ceiling(entry)
  if entry.vendorPrice then
    if PC.Items:IsUnsellable(entry.itemID) then return 0 end  -- learned since: no merchant takes it
    return math.min(entry.max or 0, entry.vendorPrice - 1)
  end
  return entry.max or 0
end

-- Units still to buy for an item's target (entry.target, "Buy up to"; entry.bought counts RapidFire's purchases of
-- it until reset); math.huge without a target.
local function Remaining(entry)
  if not entry.target then return math.huge end
  return math.max(entry.target - (entry.bought or 0), 0)
end

-- What buying now gets: units at or under the max, cheapest first, as many as the money above the amount to keep
-- pays for and the target still needs. Returns quantity and total cost (0, 0 when nothing).
function Rapid:GetDeal(itemID)
  local entry, levels = Entry(itemID), listings[itemID]
  if not (entry and entry.on and levels and (entry.max or 0) > 0) then return 0, 0 end
  local budget = GetMoney() - Data().minBalance
  local wanted = Remaining(entry)
  local quantity, total = 0, 0
  local ceiling = Ceiling(entry)
  for _, level in ipairs(levels) do
    local price, available = level[1], level[2]
    if price > ceiling then break end
    available = math.min(available, wanted - quantity)
    local take = math.min(available, math.floor((budget - total) / price))
    if take <= 0 then break end
    quantity, total = quantity + take, total + take * price
    if take < available then break end
  end
  return quantity, total
end

local function Search(itemID)
  C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(itemID), SORT_BY_PRICE, true)
  lastCheck = GetTime()
end

---------------------------------------------------------------------------
-- History
---------------------------------------------------------------------------

local function Record(itemID, price)
  local list = history[itemID]
  if not list then
    list = {}
    history[itemID] = list
  end
  local now = GetTime()
  list[#list + 1] = { now, price }
  while list[1] and list[1][1] < now - HISTORY_SECONDS do table.remove(list, 1) end
end

-- now, average, lowest (and when), highest, trend ("up"/"down"/"flat"), number of checks; nil without data.
function Rapid:GetHistoryStats(itemID)
  local list = history[itemID]
  if not list or #list == 0 then return nil end
  local sum, low, lowTime, high = 0, math.huge, nil, 0
  for _, point in ipairs(list) do
    sum = sum + point[2]
    if point[2] < low then low, lowTime = point[2], point[1] end
    if point[2] > high then high = point[2] end
  end
  local quarter = math.max(1, math.floor(#list / 4))
  local first, last = 0, 0
  for i = 1, quarter do
    first = first + list[i][2]
    last = last + list[#list - quarter + i][2]
  end
  local change = (last - first) / first
  local trend = change > 0.02 and "up" or (change < -0.02 and "down" or "flat")
  return { now = list[#list][2], average = sum / #list, low = low, lowAgo = GetTime() - lowTime, high = high,
    trend = trend, checks = #list }
end

-- The chart's bars: bar index (1 = oldest, HISTORY_BARS = now) -> the lowest price checked in that bar's time slot.
-- Slots are fixed to the clock (every check stays in its slot for good); counting them back from "now" made checks
-- slide between neighbouring bars, so bars jumped up and back. Only the newest bar changes.
function Rapid:GetHistoryBars(itemID)
  local slotLength = HISTORY_SECONDS / HISTORY_BARS
  local current = math.floor(GetTime() / slotLength)
  local bars = {}
  for _, point in ipairs(history[itemID] or {}) do
    local index = HISTORY_BARS - (current - math.floor(point[1] / slotLength))
    if index >= 1 and index <= HISTORY_BARS and (not bars[index] or point[2] < bars[index]) then
      bars[index] = point[2]
    end
  end
  return bars
end

---------------------------------------------------------------------------
-- Popup
---------------------------------------------------------------------------

local Refresh, UpdateHistoryPanel  -- defined below

local function ClearBinding()
  if popup and not InCombatLockdown() then ClearOverrideBindings(popup) end
end

-- The buy key belongs to RapidFire while it runs, whether or not the popup shows (Buy does nothing without a deal).
local function Arm()
  ClearBinding()
  if running and popup and not InCombatLockdown() then
    SetOverrideBindingClick(popup, true, Data().key, BUY_BUTTON_NAME)
  end
end

-- One line in the recent-deals list for the popup's deal: time, item, the press, the outcome (seconds since the popup
-- showed it). Ends the deal's logging, unless `open` (not bought, the popup stays: the next press gets its own line).
local function LogDeal(outcome, open)
  if not seen then return end
  local press = seen.pressed and string.format("pressed at %.1f s", seen.pressed) or "no press"
  table.insert(log, 1, string.format("%s  %s: %s, %s at %.1f s", date("%H:%M:%S"), ItemName(seen.itemID), press,
    outcome, GetTime() - seen.at))
  log[LOG_LINES + 1] = nil
  if open then seen.pressed = nil else seen = nil end
  if UpdateHistoryPanel then UpdateHistoryPanel() end
end

local function HidePopup()
  popupItemID = nil
  if popup then
    popup.flashing = false
    popup:Hide()
  end
end

local function UpdatePopup()
  local quantity, total = Rapid:GetDeal(popupItemID)
  popup.icon:SetTexture(PC.Items:GetIcon(popupItemID) or 134400)
  popup.title:SetText(ItemName(popupItemID))
  popup.text:SetText(string.format("%d at <= %s  -  total %s", quantity,
    PC:FormatMoney(Entry(popupItemID).max), PC:FormatMoney(total)))
  popup.note:SetText("You keep " .. PC:FormatMoney(GetMoney() - total) .. " (at least "
    .. PC:FormatMoney(Data().minBalance) .. ").")
  buyButton:SetText("BUY  (" .. GetBindingText(Data().key) .. ")")
  -- Greyed while a purchase runs or the same request was just sent (until fresh listings arrive). Done here, outside
  -- the click, never inside it before the purchase call.
  local repeated = lastRequest and lastRequest.itemID == popupItemID
    and lastRequest.version == (listingsVersion[popupItemID] or 0)
  buyButton:SetEnabled(pending == nil and not repeated)
end

local function PlacePopup()
  popup:ClearAllPoints()
  local saved = Data().popupPosition
  if saved then
    popup:SetPoint("CENTER", UIParent, "BOTTOMLEFT", saved.x, saved.y)
  elseif panel and panel:IsShown() then
    -- 92 px up: above the session summary (the panel's inset starts 26 px up, the summary ends ~60 px above that)
    popup:SetPoint("BOTTOM", panel, "BOTTOM", 0, 92)
  else
    popup:SetPoint("RIGHT", AuctionHouseFrame, "RIGHT", -20, 0)
  end
end

local Reschedule

local function ShowPopup(itemID)
  popupItemID = itemID
  popup.flashing = false
  UpdatePopup()
  PlacePopup()
  popup:Show()
  if Data().sound then PlaySound(SOUNDKIT.RAID_WARNING) end
  seen = { itemID = itemID, at = GetTime() }
  Reschedule()  -- focus the searches on this item
end

-- The next watched item with a deal, if any, gets the popup.
local function OfferNext()
  if popupItemID then return end
  for _, entry in ipairs(ActiveItems()) do
    if Rapid:GetDeal(entry.itemID) > 0 then
      ShowPopup(entry.itemID)
      return
    end
  end
end

-- A short message in the popup ("Opportunity gone", "Bought ..."), then it closes and offers the next deal. A new deal
-- arriving meanwhile replaces the message at once (Evaluate).
local function Flash(message)
  popup.flashing = true
  popup.text:SetText(message)
  popup.note:SetText("")
  buyButton:SetEnabled(false)
  local shown = popupItemID
  C_Timer.After(FLASH_SECONDS, function()
    if popup.flashing and popupItemID == shown then
      HidePopup()
      Reschedule()  -- back to checking every item
      OfferNext()
    end
  end)
end

-- New listings for an item: update the panels and the popup.
local function Evaluate(itemID)
  if Refresh then Refresh() end
  if pending then return end
  if popupItemID and popup.flashing then
    if Rapid:GetDeal(itemID) > 0 then ShowPopup(itemID) end
  elseif popupItemID == itemID then
    if Rapid:GetDeal(itemID) > 0 then
      UpdatePopup()
    else
      LogDeal("gone")
      Flash("Opportunity gone")
    end
  elseif not popupItemID then
    OfferNext()
  end
end

local function ReadListings(itemID)
  if not Entry(itemID) then return end
  local levels = {}
  for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) or 0 do
    local result = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
    if result then
      local units = result.quantity - (result.numOwnerItems or 0)
      if units > 0 then levels[#levels + 1] = { result.unitPrice, units } end
    end
  end
  table.sort(levels, function(a, b) return a[1] < b[1] end)
  listings[itemID] = levels
  listingsVersion[itemID] = (listingsVersion[itemID] or 0) + 1
  cheapest[itemID] = levels[1] and levels[1][1] or 0
  if levels[1] then Record(itemID, levels[1][1]) end
  Evaluate(itemID)
  if UpdateHistoryPanel and itemID == selectedItemID then UpdateHistoryPanel() end
end

for _, event in ipairs({ "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED" }) do
  PC:RegisterEvent(event, function(itemID)
    if running then ReadListings(itemID) end
  end)
end

---------------------------------------------------------------------------
-- Buying
---------------------------------------------------------------------------

-- Ends the purchase in progress without buying: says why, searches the item again, scanning goes on.
local function Abandon(message, cancel)
  local p = pending
  if not p then return end
  pending = nil
  if cancel then C_AuctionHouse.CancelCommoditiesPurchase() end
  PC:Print(message)
  LogDeal("not bought", true)
  if running then Search(p.itemID) end
  Evaluate(p.itemID)
end

-- The purchase call comes FIRST in the click: Forever blocks it when the click has already disabled its own button
-- ("tried to call the protected function StartCommoditiesPurchase()"; same finding and fix in
-- other Forever AH addons: Goldbook PR #90, GoldCap PR #22). Before it only plain checks; button, chat and timers after.
-- A request is sent once per state of the listings: pressing again does nothing until fresh listings for the item
-- arrive (no repeated requests to the server, also after a blocked or refused one).
local function Buy()
  if pending or not popupItemID or popup.flashing then return end
  local itemID = popupItemID
  if lastRequest and lastRequest.itemID == itemID and lastRequest.version == (listingsVersion[itemID] or 0) then return end
  local quantity, total = Rapid:GetDeal(itemID)
  if quantity == 0 then return end
  if Data().sendPrice then
    -- The average price per unit, rounded up (to whole silver where the AH takes no copper), as Blizzard's Buy tab
    -- passes it (AuctionHouseUtil.SanitizeAuctionHousePrice). Undocumented argument: experimental.
    local step = C_AuctionHouse.SupportsCopperValues and not C_AuctionHouse.SupportsCopperValues() and 100 or 1
    C_AuctionHouse.StartCommoditiesPurchase(itemID, quantity, math.ceil(total / quantity / step) * step)
  else
    C_AuctionHouse.StartCommoditiesPurchase(itemID, quantity)  -- two arguments, as Auctionator calls it
  end
  lastRequest = { itemID = itemID, version = listingsVersion[itemID] or 0 }
  if seen and seen.itemID == itemID and not seen.pressed then seen.pressed = GetTime() - seen.at end
  local token = {}
  pending = { itemID = itemID, quantity = quantity, expected = total, token = token }
  buyButton:SetEnabled(false)
  Debug(string.format("asked the AH for a quote: %d x %s, expected %s", quantity, ItemName(itemID),
    PC:FormatMoney(total)))
  C_Timer.After(QUOTE_TIMEOUT, function()
    if pending and pending.token == token and not pending.confirmed then
      Abandon("not bought: the Auction House didn't answer the purchase request within " .. QUOTE_TIMEOUT
        .. " seconds.", true)
    end
  end)
end

PC:RegisterEvent("COMMODITY_PRICE_UPDATED", function(unitPrice, totalPrice)
  local p = pending
  if not p or p.confirmed then return end
  Debug(string.format("quote: %s each, %s in total", PC:FormatMoney(unitPrice), PC:FormatMoney(totalPrice)))
  -- Accepted when it costs what was expected, or (price tolerance) when the average per unit stays within the
  -- tolerance above the max price (triggered at the max, it still buys if the price moved a little).
  -- 0% stays strict: exactly the expected cost (no unit above the max).
  local limit = p.expected
  local entry = Entry(p.itemID)
  if Data().tolerance > 0 then
    limit = math.max(limit, math.floor(entry.max * (1 + Data().tolerance / 100)) * p.quantity)
  end
  -- Items added from the Vendor page: never at or above what a vendor pays, whatever the tolerance (nothing at all
  -- once the item is known to be unsellable).
  if entry.vendorPrice then limit = math.min(limit, Ceiling(entry) * p.quantity) end
  if totalPrice <= limit and GetMoney() - totalPrice >= Data().minBalance then
    p.confirmed = true
    p.cost = totalPrice  -- what the AH charges; counted in the session summary
    Debug("confirming")
    C_AuctionHouse.ConfirmCommoditiesPurchase(p.itemID, p.quantity)
    local token = p.token
    C_Timer.After(RESULT_TIMEOUT, function()
      if pending and pending.token == token then
        Abandon("no answer from the Auction House after confirming; check your bags and mail.", false)
      end
    end)
  else
    Abandon(string.format("not bought: %d would now cost %s (%s each), more than allowed (%s).", p.quantity,
      PC:FormatMoney(totalPrice), PC:FormatMoney(math.floor(totalPrice / p.quantity + 0.5)), PC:FormatMoney(limit)), true)
  end
end)

PC:RegisterEvent("COMMODITY_PRICE_UNAVAILABLE", function()
  Abandon("not bought: no longer available.", true)
end)

PC:RegisterEvent("COMMODITY_PURCHASE_FAILED", function()
  Abandon("the purchase failed.", false)
end)

PC:RegisterEvent("COMMODITY_PURCHASE_SUCCEEDED", function()
  local p = pending
  if not p then return end
  pending = nil
  PC:Print(string.format("bought %d %s for %s.", p.quantity, ItemName(p.itemID), PC:FormatMoney(p.cost or p.expected)))
  local entry = Entry(p.itemID)
  if entry and entry.target then entry.bought = (entry.bought or 0) + p.quantity end
  Rapid:AddToSession(p.itemID, p.quantity, p.cost or p.expected)
  LogDeal("bought " .. p.quantity)
  if popupItemID == p.itemID then Flash(string.format("Bought %d for %s", p.quantity, PC:FormatMoney(p.expected))) end
  if running then Search(p.itemID) end
end)

-- Blizzard blocking one of ProfitCraft's calls (shown by Blizzard only as a brief "Interface action failed").
for _, event in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
  PC:RegisterEvent(event, function(addon, functionName)
    if addon ~= ADDON_NAME then return end
    PC:Print("Blizzard blocked ProfitCraft from " .. tostring(functionName) .. ".")
    if pending then Abandon("purchase stopped.", false) end
  end)
end

---------------------------------------------------------------------------
-- Scanning
---------------------------------------------------------------------------

local function UpdateStatus()
  if not statusText then return end
  local active = #ActiveItems()
  if running then
    -- How often the items are really checked: the slider's pause, or the AH's answer time if that is longer.
    local pace = "waiting for the first answer"
    if keysRound then
      pace = string.format("checked every %.2f s", keysRound)
      if Data().interval > keysRound then
        pace = string.format("checked every %s (answers in %.2f s)", DurationText(Data().interval), keysRound)
      end
    end
    statusText:SetText(string.format("RapidFire: %d items, %s. %s buys.", active, pace, GetBindingText(Data().key)))
    startButton:SetText("Stop")
  else
    statusText:SetText("Stopped.")
    startButton:SetText("Start")
  end
end

local Stop

local function Tick(myGeneration)
  if myGeneration ~= generation or not running then return end
  if C_AuctionHouse.IsThrottledMessageSystemReady and not C_AuctionHouse.IsThrottledMessageSystemReady() then
    C_Timer.After(THROTTLE_RETRY, function() PC:Call("rapidfire", Tick, myGeneration) end)
    return
  end
  local spacing
  if popupItemID and not popup.flashing then
    if not pending then Search(popupItemID) end  -- no new search while a purchase is in progress
    spacing = MIN_SPACING
  else
    local active = ActiveItems()
    if #active == 0 then
      Stop("nothing to watch: add an item and set its max price.")
      return
    end
    if not pending then
      local keys = {}
      for i, entry in ipairs(active) do keys[i] = C_AuctionHouse.MakeItemKey(entry.itemID) end
      C_AuctionHouse.SearchForItemKeys(keys, SORT_BY_PRICE)
      keysSent = GetTime()
    end
    spacing = KEYS_TIMEOUT  -- normally the answer sends the next one sooner (ReadKeys)
  end
  UpdateStatus()
  C_Timer.After(spacing, function() PC:Call("rapidfire", Tick, myGeneration) end)
end

-- Restarts the search timing now (interval changed, popup shown or closed).
function Reschedule()
  if not running then return end
  generation = generation + 1
  Tick(generation)
end

-- The answer to a list search. Notes each watched item's cheapest price; the first item at or under its max whose
-- cheapest price changed since its last check gets one item search (a list row has no quantities); the popup comes
-- from that search's results. The next list search goes out at once, or when the slider's pause since the last one
-- has passed, and at least MIN_SPACING after an item search. Answers to other addons' list searches arriving
-- meanwhile are read too (the prices are just as current).
local function ReadKeys(results)
  if not (running and keysSent) then return end
  local sentAt = keysSent
  keysRound = GetTime() - sentAt
  keysSent = nil
  local found = {}
  for _, row in ipairs(results or {}) do
    if row.itemKey then found[row.itemKey.itemID] = row.minPrice end
  end
  local hit
  for _, entry in ipairs(ActiveItems()) do
    local price = found[entry.itemID] or 0
    cheapest[entry.itemID] = price
    if price > 0 then Record(entry.itemID, price) end
    if price > 0 and price <= Ceiling(entry) and Remaining(entry) > 0 then
      if not hit and checked[entry.itemID] ~= price then hit = entry.itemID end
    else
      checked[entry.itemID] = nil  -- above the max (or target reached): the next dip is checked again
      listings[entry.itemID] = nil  -- older listings can't offer a deal any more
    end
  end
  if Refresh then Refresh() end
  if popupItemID and not popup.flashing then return end  -- the popup's own searches run meanwhile
  local wait = sentAt + Data().interval - GetTime()
  if hit and not pending then
    checked[hit] = cheapest[hit]
    Search(hit)
    wait = math.max(wait, MIN_SPACING)
  end
  if wait > 0 then
    generation = generation + 1
    local myGeneration = generation
    C_Timer.After(wait, function() PC:Call("rapidfire", Tick, myGeneration) end)
  else
    Reschedule()
  end
end

PC:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function() ReadKeys(C_AuctionHouse.GetBrowseResults()) end)
PC:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(added) ReadKeys(added) end)

local function Start()
  if running then return end
  if PC.Vendor:IsQuickScanning() then
    PC:Print("RapidFire: wait for the quick scan to finish (both search the Auction House).")
    return
  end
  if PC.OnSale and PC.OnSale:IsRunning() then PC.OnSale:Stop("RapidFire started (only one can search at a time).") end
  running = true
  keysSent, keysRound, checked = nil, nil, {}
  listings = {}  -- listings from an earlier run are out of date: no deal is offered from them
  Arm()
  Reschedule()
end

function Stop(reason)
  running = false
  generation = generation + 1
  if pending then Abandon("purchase stopped.", not pending.confirmed) end
  seen = nil
  ClearBinding()
  HidePopup()
  UpdateStatus()
  if reason then PC:Print("RapidFire stopped: " .. reason) end
end

function Rapid:IsRunning() return running end
function Rapid:Stop(reason) if running then Stop(reason) end end
function Rapid:GetPopupItem() return popupItemID end
function Rapid:IsFlashing() return popup and popup.flashing end
function Rapid:IsBuying() return pending ~= nil end

---------------------------------------------------------------------------
-- Session summary: what RapidFire bought during this AH visit. Shown on the panel; printed to chat and reset when
-- the AH closes. Purchases made with Blizzard's or Auctionator's buttons are not included: the
-- game reports those without item, quantity or price.
---------------------------------------------------------------------------

local function SessionLines()
  local parts = {}
  for _, itemID in ipairs(session.order) do
    local item = session.items[itemID]
    parts[#parts + 1] = string.format("%d %s (%s)", item.units, ItemName(itemID), PC:FormatMoney(item.cost))
  end
  return parts
end

function Rapid:AddToSession(itemID, units, cost)
  local item = session.items[itemID]
  if not item then
    item = { units = 0, cost = 0 }
    session.items[itemID] = item
    session.order[#session.order + 1] = itemID
  end
  item.units = item.units + units
  item.cost = item.cost + cost
  session.spent = session.spent + cost
  if Refresh then Refresh() end
end

function Rapid:GetSession() return session end

local function UpdateSessionText()
  if not sessionText then return end
  if #session.order == 0 then
    sessionText:SetText("This session: nothing bought yet.")
  else
    sessionText:SetText("This session: spent " .. PC:FormatMoney(session.spent) .. "  -  "
      .. table.concat(SessionLines(), ", "))
  end
end

local function ResetSession()
  session = { spent = 0, items = {}, order = {} }
  UpdateSessionText()
end

PC:RegisterEvent("AUCTION_HOUSE_CLOSED", function()
  if running then Stop() end
  HidePopup()
  if #session.order > 0 then
    PC:Print("RapidFire session: spent " .. PC:FormatMoney(session.spent) .. " on " .. table.concat(SessionLines(), ", ")
      .. ".")
  end
  ResetSession()
end)

---------------------------------------------------------------------------
-- Watch list
---------------------------------------------------------------------------

-- Adds an item by ID. Only stackable goods (the AH sells them by quantity); while the item's data is still loading
-- (stack size unknown) it is added. From the Vendor page (Shift + left-click): with a max of one
-- copper below the vendor price and that vendor price kept (entry.vendorPrice), so RapidFire never pays as much as a
-- vendor gives (Ceiling, and the quote check); an item already watched gets that max and vendor price. Returns true
-- when the item is on the list afterwards.
function Rapid:AddItem(itemID, vendorPrice)
  itemID = tonumber(itemID)
  if not itemID then return end
  local data = Data()
  local existing = Entry(itemID)
  if existing and vendorPrice then
    existing.max, existing.vendorPrice = vendorPrice - 1, vendorPrice
    if Refresh then Refresh() end
    return true
  end
  if existing then
    PC:Print("already on the watch list.")
    return
  end
  if #data.items >= MAX_ITEMS then
    PC:Print("the watch list holds up to " .. MAX_ITEMS .. " items.")
    return
  end
  if C_Item.DoesItemExistByID and not C_Item.DoesItemExistByID(itemID) then
    PC:Print("there is no item with ID " .. itemID .. ".")
    return
  end
  if PC.Items:GetStackSize(itemID) == 1 then
    PC:Print("only stackable goods (reagents, cloth, bars...) can be watched for now.")
    return
  end
  table.insert(data.items, { itemID = itemID, max = vendorPrice and vendorPrice - 1 or 0, on = true,
    vendorPrice = vendorPrice })
  selectedItemID = selectedItemID or itemID
  offset = math.max(#data.items - VISIBLE_ROWS, 0)  -- scrolled to the end, so the new item shows
  C_Item.RequestLoadItemDataByID(itemID)
  if Refresh then Refresh() end
  return true
end

local function AddFromCursor()
  local kind, itemID = GetCursorInfo()
  if kind == "item" and itemID then
    ClearCursor()
    Rapid:AddItem(itemID)
  end
end

-- Shift-clicking an item link while the "Add item ID" box has focus puts the item's ID there (Forever source:
-- shift-clicks go through ChatFrameUtil.InsertLink, Blizzard_ChatFrameBase/Mainline/ChatFrameUtilOverrides.lua).
if type(ChatFrameUtil) == "table" and type(ChatFrameUtil.InsertLink) == "function" then
  hooksecurefunc(ChatFrameUtil, "InsertLink", function(text)
    PC:Call("rapidfire link", function()
      if idBox and idBox:HasFocus() and type(text) == "string" then
        local itemID = text:match("item:(%d+)")
        if itemID then idBox:SetText(itemID) end
      end
    end)
  end)
end

---------------------------------------------------------------------------
-- Panels
---------------------------------------------------------------------------

local function MoneyInput(name, parent, onChange)
  local input = CreateFrame("Frame", name, parent, "MoneyInputFrameTemplate")
  MoneyInputFrame_SetOnValueChangedFunc(input, function()
    if not input.updating then PC:Call("rapidfire money", onChange, MoneyInputFrame_GetCopper(input)) end
  end)
  return input
end

local function SetMoney(input, copper)
  input.updating = true
  MoneyInputFrame_SetCopper(input, copper or 0)
  input.updating = false
end

local function Label(parent, text, x, y, font)
  local label = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  label:SetPoint("TOPLEFT", x, y)
  label:SetText(text)
  return label
end

-- Row `index` (1 to VISIBLE_ROWS) shows the watch list's item `offset + index` (the list scrolls).
local function CreateRow(index, parent)
  local function Item() return offset + index end
  local row = CreateFrame("Button", nil, parent)
  row:SetSize(414, ROW_HEIGHT)
  row:SetPoint("TOPLEFT", 6, -24 - (index - 1) * ROW_HEIGHT)
  row:SetScript("OnClick", function()  -- clicking a row shows its history
    local entry = Data().items[Item()]
    if entry then
      selectedItemID = entry.itemID
      Refresh()
    end
  end)
  -- Dragging a row (by its name or icon) onto another shown row moves its item to that place.
  row:RegisterForDrag("LeftButton")
  row:SetScript("OnDragStart", function(self) self:SetAlpha(0.5) end)
  row:SetScript("OnDragStop", function(self)
    self:SetAlpha(1)
    local items = Data().items
    for to, other in ipairs(rows) do
      if other:IsShown() and other:IsMouseOver() and to ~= index and items[Item()] and items[offset + to] then
        table.insert(items, offset + to, table.remove(items, Item()))
        Refresh()
        return
      end
    end
  end)
  row.highlight = row:CreateTexture(nil, "BACKGROUND")
  row.highlight:SetAllPoints()
  row.highlight:SetColorTexture(1, 1, 1, 0.08)
  row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
  row.check:SetSize(20, 20)
  row.check:SetPoint("LEFT")
  row.check:SetScript("OnClick", function(self)
    local entry = Data().items[Item()]
    if entry then entry.on = self:GetChecked() and true or false end
    Refresh()
    Reschedule()
  end)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(16, 16)
  row.icon:SetPoint("LEFT", 22, 0)
  row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.name:SetSize(100, ROW_HEIGHT)
  row.name:SetJustifyH("LEFT")
  row.name:SetPoint("LEFT", 42, 0)
  row.max = MoneyInput("ProfitCraftRapidFireMax" .. index, row, function(copper)
    local entry = Data().items[Item()]
    if entry then entry.max = copper end
    Refresh()
  end)
  row.max:SetPoint("LEFT", 146, 0)
  row.now = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.now:SetSize(70, ROW_HEIGHT)
  row.now:SetJustifyH("RIGHT")
  row.now:SetPoint("LEFT", 316, 0)
  row.remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
  row.remove:SetSize(20, 18)
  row.remove:SetPoint("LEFT", 392, 0)
  row.remove:SetText("x")
  row.remove:SetScript("OnClick", function()
    local entry = table.remove(Data().items, Item())
    if entry then
      if popupItemID == entry.itemID then HidePopup() end
      if selectedItemID == entry.itemID then selectedItemID = Data().items[1] and Data().items[1].itemID end
    end
    Refresh()
    Reschedule()
  end)
  return row
end

-- The history panel: a bar chart of the cheapest price at each check (last 15 minutes, in time slots), the max price
-- as a line, and the numbers below it.
local function CreateHistoryPanel()
  historyPanel = PC:CreateWindow("ProfitCraftRapidFireHistory", panel, 300, 580, "Price history")
  historyPanel:SetPoint("TOPLEFT", panel, "TOPRIGHT", 2, 0)
  local inset = historyPanel.Inset
  historyPanel.itemName = Label(inset, "", 10, -8, "GameFontNormal")
  -- "Buy up to": the selected item's target (empty = no limit), how much RapidFire has bought towards it, and Reset.
  historyPanel.targetLabel = Label(inset, "Buy up to:", 10, -36)
  targetBox = CreateFrame("EditBox", nil, inset, "InputBoxTemplate")
  targetBox:SetSize(50, 20)
  targetBox:SetPoint("LEFT", historyPanel.targetLabel, "RIGHT", 10, 0)
  targetBox:SetAutoFocus(false)
  targetBox:SetNumeric(true)
  targetBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  targetBox:SetScript("OnEscapePressed", function(self)
    self.cancelled = true  -- Esc keeps the old target
    self:ClearFocus()
  end)
  targetBox:SetScript("OnEditFocusLost", function(self)
    PC:Call("rapidfire target", function()
      local entry = selectedItemID and Entry(selectedItemID)
      if entry and not self.cancelled then
        local value = tonumber(self:GetText())
        entry.target = value and value > 0 and value or nil
      end
      self.cancelled = nil
      Refresh()
    end)
  end)
  targetText = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  targetText:SetPoint("LEFT", targetBox, "RIGHT", 8, 0)
  resetButton = CreateFrame("Button", nil, inset, "UIPanelButtonTemplate")
  resetButton:SetSize(50, 20)
  resetButton:SetPoint("TOPRIGHT", -10, -32)
  resetButton:SetText("Reset")
  resetButton:SetScript("OnClick", function()
    local entry = selectedItemID and Entry(selectedItemID)
    if entry then entry.bought = 0 end
    Refresh()
  end)
  resetButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Count from 0 again", 1, 1, 1)
    GameTooltip:AddLine("RapidFire counts what it buys of this item towards \"Buy up to\", across visits and logins, "
      .. "until you reset it.", nil, nil, nil, true)
    GameTooltip:Show()
  end)
  resetButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
  local chart = CreateFrame("Frame", nil, inset)
  chart:SetSize(270, 140)
  chart:SetPoint("TOPLEFT", 10, -58)
  local background = chart:CreateTexture(nil, "BACKGROUND")
  background:SetAllPoints()
  background:SetColorTexture(0, 0, 0, 0.35)
  chart.bars = {}
  local width = 270 / HISTORY_BARS
  for i = 1, HISTORY_BARS do
    local bar = chart:CreateTexture(nil, "ARTWORK")
    bar:SetWidth(math.max(width - 1, 1))
    bar:SetPoint("BOTTOMLEFT", (i - 1) * width, 0)
    bar:Hide()
    chart.bars[i] = bar
  end
  chart.maxLine = chart:CreateTexture(nil, "OVERLAY")
  chart.maxLine:SetHeight(1)
  chart.maxLine:SetWidth(270)
  chart.maxLine:SetColorTexture(1, 0.82, 0, 0.9)
  -- The price scale: the price at the chart's top, middle and bottom bar heights, inside its left edge (drawn above
  -- the bars; the font's shadow keeps them readable over a bar).
  chart.scale = {}
  for i = 1, 3 do
    chart.scale[i] = chart:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    chart.scale[i]:Hide()
  end
  Label(inset, "15 min ago", 10, -202, "GameFontDisableSmall")
  local nowLabel = Label(inset, "now", 0, -202, "GameFontDisableSmall")
  nowLabel:ClearAllPoints()
  nowLabel:SetPoint("TOPRIGHT", chart, "BOTTOMRIGHT", 0, -4)
  historyPanel.chart = chart
  historyPanel.stats = Label(inset, "", 10, -226)
  historyPanel.stats:SetJustifyH("LEFT")
  historyPanel.stats:SetSpacing(4)
  -- Recent deals (all items), below a separator; anchored to the bottom too, so long lines can't spill out.
  local separator = inset:CreateTexture(nil, "ARTWORK")
  separator:SetColorTexture(1, 1, 1, 0.15)
  separator:SetHeight(1)
  separator:SetPoint("TOPLEFT", 10, -354)
  separator:SetPoint("TOPRIGHT", -10, -354)
  Label(inset, "RECENT DEALS", 10, -362, "GameFontNormal")
  historyPanel.log = Label(inset, "", 10, -382)
  historyPanel.log:SetPoint("BOTTOMRIGHT", -10, 8)
  historyPanel.log:SetJustifyH("LEFT")
  historyPanel.log:SetJustifyV("TOP")
  historyPanel.log:SetSpacing(2)
end

function UpdateHistoryPanel()
  if not (historyPanel and historyPanel:IsShown()) then return end
  historyPanel.log:SetText(#log > 0 and table.concat(log, "\n")
    or "|cff888888Each deal the popup shows adds a line: when you pressed, what happened.|r")
  local itemID = selectedItemID
  local entry = itemID and Entry(itemID)
  for _, element in ipairs({ historyPanel.targetLabel, targetBox, targetText, resetButton }) do
    element:SetShown(entry ~= nil)
  end
  if entry then
    if not targetBox:HasFocus() then targetBox:SetText(entry.target and tostring(entry.target) or "") end
    if not entry.target then
      targetText:SetText("|cff888888no limit|r")
    elseif Remaining(entry) == 0 then
      targetText:SetText(string.format("|cff55ff55done|r, %d of %d", entry.bought or 0, entry.target))
    else
      targetText:SetText(string.format("bought %d of %d", entry.bought or 0, entry.target))
    end
    resetButton:SetEnabled((entry.bought or 0) > 0)
  end
  local chart = historyPanel.chart
  for _, bar in ipairs(chart.bars) do bar:Hide() end
  for _, label in ipairs(chart.scale) do label:Hide() end
  chart.maxLine:Hide()
  if not itemID then
    historyPanel.itemName:SetText("No item selected")
    historyPanel.stats:SetText("Click an item on the watch list.")
    return
  end
  historyPanel.itemName:SetText(ItemName(itemID))
  local stats = Rapid:GetHistoryStats(itemID)
  if not stats then
    historyPanel.stats:SetText("No checks yet. Press Start to collect prices.")
    return
  end
  local slots = Rapid:GetHistoryBars(itemID)
  local max = Entry(itemID) and Entry(itemID).max or 0
  local low, high = stats.low, math.max(stats.high, max)
  if max > 0 then low = math.min(low, max) end
  local range = math.max(high - low, 1)
  local function Height(price) return 10 + (price - low) / range * 120 end
  for index, price in pairs(slots) do
    local bar = chart.bars[index]
    bar:SetHeight(Height(price))
    if max > 0 and price <= max then bar:SetColorTexture(0.3, 1, 0.3, 0.9) else bar:SetColorTexture(0.6, 0.6, 0.9, 0.9) end
    bar:Show()
  end
  if max > 0 then
    chart.maxLine:ClearAllPoints()
    chart.maxLine:SetPoint("BOTTOMLEFT", 0, Height(max))
    chart.maxLine:Show()
  end
  for i, price in ipairs({ high, math.floor((low + high) / 2 + 0.5), low }) do
    local label = chart.scale[i]
    label:SetText(PC:FormatMoney(price))
    label:ClearAllPoints()
    label:SetPoint("LEFT", chart, "BOTTOMLEFT", 3, Height(price))
    label:Show()
  end
  local arrow = stats.trend == "up" and "|cffff5555rising|r" or (stats.trend == "down" and "|cff55ff55falling|r" or "steady")
  historyPanel.stats:SetText(table.concat({
    "Now:  " .. PC:FormatMoney(stats.now),
    "Average:  " .. PC:FormatMoney(math.floor(stats.average + 0.5)),
    "Lowest dip:  " .. PC:FormatMoney(stats.low) .. "  (" .. math.floor(stats.lowAgo / 60) .. " min ago)",
    "Highest:  " .. PC:FormatMoney(stats.high),
    "Trend:  " .. arrow,
    "Your max:  " .. (max > 0 and PC:FormatMoney(max) or "not set") .. "  (yellow line)",
    stats.checks .. " checks in the last 15 minutes",
  }, "\n"))
end

function Refresh()
  if not panel then return end
  local items = Data().items
  local hidden = math.max(#items - VISIBLE_ROWS, 0)  -- items that don't fit
  offset = math.min(offset, hidden)
  for index = 1, VISIBLE_ROWS do
    local row, entry = rows[index], items[offset + index]
    row:SetShown(entry ~= nil)
    if entry then
      row.check:SetChecked(entry.on)
      row.icon:SetTexture(PC.Items:GetIcon(entry.itemID) or 134400)
      row.name:SetText(ItemName(entry.itemID))
      row.highlight:SetShown(entry.itemID == selectedItemID)
      if not row.max.gold:HasFocus() and not row.max.silver:HasFocus() and not row.max.copper:HasFocus() then
        SetMoney(row.max, entry.max)
      end
      local now = cheapest[entry.itemID]
      if Remaining(entry) == 0 then
        row.now:SetText("|cff888888done|r")  -- its target is reached
      elseif now and now > 0 then
        local cheap = now <= (entry.max or 0)
        row.now:SetText((cheap and "|cff55ff55" or "") .. PC:FormatMoney(now) .. (cheap and "|r" or ""))
      elseif now then
        row.now:SetText("|cff888888none listed|r")
      else
        row.now:SetText("|cff888888-|r")
      end
    end
  end
  scrollBar:SetShown(hidden > 0)
  if hidden > 0 then
    scrollBar.syncing = true  -- setting the position fires OnScroll, which must not move the list again
    scrollBar:SetVisibleExtentPercentage(VISIBLE_ROWS / #items)
    scrollBar:SetPanExtentPercentage(1 / hidden)
    scrollBar:SetScrollPercentage(offset / hidden, true)
    scrollBar.syncing = false
  end
  keyButton:SetText("Buy key: " .. GetBindingText(Data().key))
  UpdateStatus()
  UpdateSessionText()
  UpdateHistoryPanel()
end

local function IntervalPosition()
  for position, seconds in ipairs(INTERVALS) do
    if seconds >= Data().interval then return position end
  end
  return #INTERVALS
end

local function CreateIntervalSlider(parent, y)
  Label(parent, "Check each item every", 10, y)
  local slider = CreateFrame("Frame", nil, parent, "MinimalSliderWithSteppersTemplate")
  slider:SetWidth(226)  -- narrower than the tolerance slider, so the value label ("Turbo") stays inside the panel
  slider:SetPoint("TOPLEFT", 160, y + 4)
  slider:Init(IntervalPosition(), 1, #INTERVALS, #INTERVALS - 1, { [MinimalSliderWithSteppersMixin.Label.Right] =
    function(position) return DurationText(INTERVALS[math.floor(position + 0.5)]) end })
  slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, position)
    PC:Call("rapidfire interval", function()
      Data().interval = INTERVALS[math.floor(position + 0.5)]
      UpdateStatus()
      Reschedule()  -- takes effect now
    end)
  end, parent)
  return slider
end

local function CreateToleranceSlider(parent, y)
  Label(parent, "Price tolerance at purchase", 10, y)
  local position = 1
  for index, percent in ipairs(TOLERANCES) do
    if percent == Data().tolerance then position = index end
  end
  local slider = CreateFrame("Frame", nil, parent, "MinimalSliderWithSteppersTemplate")
  slider:SetWidth(240)
  slider:SetPoint("TOPLEFT", 160, y + 4)
  slider:Init(position, 1, #TOLERANCES, #TOLERANCES - 1, { [MinimalSliderWithSteppersMixin.Label.Right] =
    function(p) return "+" .. TOLERANCES[math.floor(p + 0.5)] .. "%" end })
  slider:RegisterCallback(MinimalSliderWithSteppersMixin.Event.OnValueChanged, function(_, p)
    Data().tolerance = TOLERANCES[math.floor(p + 0.5)]
  end, parent)
  slider.Slider:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Price tolerance at purchase", 1, 1, 1)
    GameTooltip:AddLine("A deal is offered when units are at or under your max price. If the price moved before the "
      .. "Auction House answers, the purchase still goes through as long as the average per unit is at most this "
      .. "much above your max. 0% = never above your max.", nil, nil, nil, true)
    GameTooltip:Show()
  end)
  slider.Slider:HookScript("OnLeave", function() GameTooltip:Hide() end)
  return slider
end

local function CreateKeyButton(parent)
  local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  button:SetSize(130, 20)
  button:SetScript("OnClick", function(self)
    self.capturing = true
    self:SetText("Press a key...")
    self:EnableKeyboard(true)
  end)
  button:SetScript("OnKeyDown", function(self, key)
    if not self.capturing then
      self:SetPropagateKeyboardInput(true)
      return
    end
    self:SetPropagateKeyboardInput(false)
    if key:find("SHIFT") or key:find("CTRL") or key:find("ALT") then return end  -- wait for a real key
    self.capturing = false
    self:EnableKeyboard(false)
    if key ~= "ESCAPE" then Data().key = key end
    Arm()  -- the new key takes over at once while RapidFire runs
    Refresh()
  end)
  return button
end

local function CreatePanel()
  panel = PC:CreateWindow("ProfitCraftRapidFire", AuctionHouseFrame, 440, 580, "ProfitCraft RapidFire")
  PC.AHTabs:Place(panel)  -- right of the tabs
  local inset = panel.Inset
  inset:EnableMouse(true)
  inset:SetScript("OnReceiveDrag", function() PC:Call("rapidfire drop", AddFromCursor) end)
  inset:SetScript("OnMouseUp", function() PC:Call("rapidfire drop", AddFromCursor) end)

  Label(inset, "WATCH LIST", 10, -6, "GameFontNormal")
  local hint = inset:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("TOPRIGHT", -10, -8)
  hint:SetText("max price per unit; click a row for its history, drag to move")
  -- More than VISIBLE_ROWS items: the list scrolls, with the mouse wheel over it (this frame, behind the rows, takes
  -- only the wheel, so clicks still reach the rows) or Blizzard's scroll bar on its right.
  local wheelArea = CreateFrame("Frame", nil, inset)
  wheelArea:SetPoint("TOPLEFT", 6, -24)
  wheelArea:SetSize(414, VISIBLE_ROWS * ROW_HEIGHT)
  wheelArea:EnableMouseWheel(true)
  wheelArea:SetScript("OnMouseWheel", function(_, delta)
    offset = math.max(offset - delta, 0)  -- Refresh keeps it within the list
    Refresh()
  end)
  for index = 1, VISIBLE_ROWS do rows[index] = CreateRow(index, inset) end
  scrollBar = CreateFrame("EventFrame", nil, inset, "MinimalScrollBar")
  scrollBar:SetPoint("TOPLEFT", rows[1], "TOPRIGHT", 2, 0)
  scrollBar:SetPoint("BOTTOMLEFT", rows[VISIBLE_ROWS], "BOTTOMRIGHT", 2, 0)
  scrollBar:RegisterCallback("OnScroll", function(_, percentage)
    if scrollBar.syncing then return end
    local hidden = math.max(#Data().items - VISIBLE_ROWS, 0)
    local new = math.floor(percentage * hidden + 0.5)
    if new ~= offset then
      offset = new
      Refresh()
    end
  end, panel)

  local y = -30 - VISIBLE_ROWS * ROW_HEIGHT  -- below the rows
  local addLabel = Label(inset, "Add item ID:", 10, y - 4)
  idBox = CreateFrame("EditBox", nil, inset, "InputBoxTemplate")
  idBox:SetSize(70, 20)
  idBox:SetPoint("LEFT", addLabel, "RIGHT", 10, 0)
  idBox:SetAutoFocus(false)
  idBox:SetNumeric(true)
  local function AddTyped()
    Rapid:AddItem(idBox:GetText())
    idBox:SetText("")
    idBox:ClearFocus()
  end
  idBox:SetScript("OnEnterPressed", function() PC:Call("rapidfire add", AddTyped) end)
  local addButton = CreateFrame("Button", nil, inset, "UIPanelButtonTemplate")
  addButton:SetSize(50, 20)
  addButton:SetPoint("LEFT", idBox, "RIGHT", 6, 0)
  addButton:SetText("Add")
  addButton:SetScript("OnClick", function() PC:Call("rapidfire add", AddTyped) end)
  local addHint = inset:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  addHint:SetPoint("LEFT", addButton, "RIGHT", 8, 0)
  addHint:SetText("or drop / shift-click an item")

  y = y - 32
  local keepLabel = Label(inset, "Keep at least", 10, y - 4)
  keepInput = MoneyInput("ProfitCraftRapidFireKeep", inset, function(copper) Data().minBalance = copper end)
  keepInput:SetPoint("LEFT", keepLabel, "RIGHT", 10, 0)
  SetMoney(keepInput, Data().minBalance)

  y = y - 30
  intervalSlider = CreateIntervalSlider(inset, y)

  y = y - 30
  CreateToleranceSlider(inset, y)

  y = y - 30
  local sound = CreateFrame("CheckButton", nil, inset, "UICheckButtonTemplate")
  sound:SetSize(22, 22)
  sound:SetPoint("TOPLEFT", 6, y + 2)
  sound.Text:SetText("Sound")
  sound.Text:SetFontObject("GameFontHighlightSmall")
  sound:SetChecked(Data().sound)
  sound:SetScript("OnClick", function(self) Data().sound = self:GetChecked() and true or false end)
  keyButton = CreateKeyButton(inset)
  keyButton:SetPoint("TOPLEFT", 160, y)
  local sendPrice = CreateFrame("CheckButton", nil, inset, "UICheckButtonTemplate")
  sendPrice:SetSize(22, 22)
  sendPrice:SetPoint("TOPLEFT", 300, y + 2)
  sendPrice.Text:SetText("Send price")
  sendPrice.Text:SetFontObject("GameFontHighlightSmall")
  sendPrice:SetChecked(Data().sendPrice == true)
  sendPrice:SetScript("OnClick", function(self) Data().sendPrice = self:GetChecked() and true or false end)
  sendPrice:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Send price (experimental)", 1, 1, 1)
    GameTooltip:AddLine("When buying, also tells the Auction House the expected price per unit, as Blizzard's own Buy "
      .. "tab does. Blizzard doesn't document this, so whether it changes anything is unknown.", nil, nil, nil, true)
    GameTooltip:Show()
  end)
  sendPrice:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- The session summary sits right above the bottom line (status and Start/Stop, 8-30 px up), growing upward to
  -- two lines, clear of the popup's default place (PlacePopup).
  sessionText = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sessionText:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", 10, 36)
  sessionText:SetPoint("RIGHT", inset, "RIGHT", -10, 0)
  sessionText:SetJustifyH("LEFT")
  sessionText:SetMaxLines(2)

  -- Bottom line: the status, and Start/Stop at the right.
  startButton = CreateFrame("Button", nil, inset, "UIPanelButtonTemplate")
  startButton:SetSize(80, 22)
  startButton:SetPoint("BOTTOMRIGHT", -8, 8)
  startButton:SetScript("OnClick", function()
    PC:Call("rapidfire start", function() if running then Stop() else Start() end end)
  end)
  statusText = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  statusText:SetPoint("LEFT", inset, "BOTTOMLEFT", 10, 19)
  statusText:SetPoint("RIGHT", startButton, "LEFT", -10, 0)
  statusText:SetJustifyH("LEFT")

  CreateHistoryPanel()
  historyPanel:Show()  -- PC:CreateWindow creates windows hidden; it shows and hides with the RapidFire panel (its parent)
  panel:HookScript("OnShow", Refresh)
  historyPanel:HookScript("OnShow", UpdateHistoryPanel)
  selectedItemID = selectedItemID or (Data().items[1] and Data().items[1].itemID)
end

local function CreatePopup()
  popup = CreateFrame("Frame", "ProfitCraftRapidFirePopup", UIParent, "BasicFrameTemplateWithInset")
  popup:SetSize(360, 140)
  popup:SetFrameStrata("DIALOG")
  popup:SetClampedToScreen(true)
  popup:SetMovable(true)
  popup:EnableMouse(true)
  popup:RegisterForDrag("LeftButton")
  popup:SetScript("OnDragStart", popup.StartMoving)
  popup:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local x, y = self:GetCenter()
    Data().popupPosition = { x = x, y = y }  -- remembered from now on
  end)
  popup:Hide()
  popup.TitleText:SetText("ProfitCraft RapidFire")
  popup.icon = popup:CreateTexture(nil, "ARTWORK")
  popup.icon:SetSize(32, 32)
  popup.icon:SetPoint("TOPLEFT", 14, -32)
  popup.title = popup:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  popup.title:SetPoint("TOPLEFT", popup.icon, "TOPRIGHT", 8, 0)
  popup.text = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  popup.text:SetPoint("TOPLEFT", popup.title, "BOTTOMLEFT", 0, -4)
  popup.note = popup:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  popup.note:SetPoint("TOPLEFT", popup.text, "BOTTOMLEFT", 0, -4)
  buyButton = CreateFrame("Button", BUY_BUTTON_NAME, popup, "UIPanelButtonTemplate")
  buyButton:SetSize(220, 32)
  buyButton:SetPoint("BOTTOM", 0, 12)
  buyButton:SetScript("OnClick", Buy)  -- no error catcher in between: the purchase must start straight from the click
  popup.CloseButton:SetScript("OnClick", function()
    HidePopup()
    Reschedule()
  end)
end

PC.AHTabs:Register({
  key = "rapidfire",
  title = "RapidFire",
  order = 3,
  icon = "Interface\\Icons\\Ability_Hunter_RunningShot",
  help = "Watch a few items closely and buy them at your price with one key.",
  panel = function() return panel end,
  open = function()
    if not panel then CreatePanel() end
    panel:Show()
    PC:Send("AH_PANEL_SHOWN", "rapid")  -- one panel at the AH's edge at a time
  end,
})

PC:RegisterEvent("AUCTION_HOUSE_SHOW", function()
  ResetSession()  -- a new AH visit (also if the last one ended without the closing event)
  if AuctionHouseFrame and not popup then CreatePopup() end
end)

PC:Listen("AH_PANEL_SHOWN", function(which)
  if which ~= "rapid" and panel then panel:Hide() end
end)

PC:Listen("ITEM_DATA_CHANGED", function()
  if panel and panel:IsShown() then Refresh() end
  if popupItemID and not popup.flashing then UpdatePopup() end
end)

-- "Keep at least" changed in ProfitCraft's settings (the same amount, Settings > Opportunities).
PC:Listen("SETTINGS_CHANGED", function(key)
  if key == "keepAtLeast" and keepInput then SetMoney(keepInput, Data().minBalance) end
end)
