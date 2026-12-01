-- ProfitCraft: own price history per item and variant (DESIGN.md section 13, "History")
-- Auctionator keeps one history per item ID on Forever (all its keys are plain item IDs; suffix keys exist only for
-- Classic's old AH, Auctionator 346 Source/Utilities/DBKeyFromLink.lua), so "of the Knight" and "of the Monkey"
-- would share one price. ProfitCraft records what it sees anyway (On Sale searches, full scans) per item + variant
-- (OnSale:Variant: 0, or for weapons and armour the full item name, which includes a random suffix):
-- * the first price seen in each hour of the day (the cheapest listing of other sellers at that moment);
-- * at the end of a day, the median of that day's hourly prices becomes the day's price;
-- * usual price = the lower of the median of the daily prices of the last 7 days and the median of the last 2 (today's
--   so far included), once at least 3 of the last 7 days have a price. The 2-day part follows a price that has come down to a new regular
--   level, so it stops counting as "on sale" within about two days (otherwise goods that got cheaper keep
--   showing as deals); a single cheap listing barely moves it.
-- Daily lows are not used: a search every minute sees every short-lived cheap listing, which would pull the usual
-- price down. Kept 14 days, per ruleset key (Scan:RulesetKey).
-- Until an item has 3 days: Auctionator's history (internal Auctionator.Database:GetPriceHistory, Auctionator 346
-- Source/Database/Mixin.lua), but only when the caller allows it (not for weapons and armour, whose random suffixes
-- Auctionator mixes); those wait.
--
-- Where it's kept: the companion addon ProfitCraft_History (same zip) has only a saved file,
-- ProfitCraftHistoryDB = { version, history = { [ruleset key] = { [key] = entry } }, scanDays = { [ruleset key] =
-- { [day] = true } } }, so the history (megabytes) stays out of ProfitCraft's settings file. It loads right after
-- ProfitCraft (its .toc: Dependencies: ProfitCraft); its ADDON_LOADED attaches it. History kept in ProfitCraftDB
-- (versions before 0.4.0-beta.14) is moved into it then and deleted from ProfitCraftDB (Migrate). Without the
-- companion (not installed or switched off), the history stays in ProfitCraftDB as before.

local _, PC = ...

local History = {}
PC.History = History

local KEEP_DAYS = 14
local USUAL_DAYS = 7     -- only days within the last 7 count (today included); at least MIN_DAYS of them
local RECENT_DAYS = 2
local MIN_DAYS = 3
local FALLBACK_CACHE_SECONDS = 600
local COMPANION = "ProfitCraft_History"

local attached  -- ProfitCraftHistoryDB once the companion has loaded

-- The tables history and scan days live in: the companion's, else ProfitCraftDB's.
local function HistoryRoot()
  if attached then return attached.history end
  PC.db.history = type(PC.db.history) == "table" and PC.db.history or {}
  return PC.db.history
end

local function ScanDaysRoot()
  if attached then return attached.scanDays end
  PC.db.scanDays = type(PC.db.scanDays) == "table" and PC.db.scanDays or {}
  return PC.db.scanDays
end

function History:IsSeparate() return attached ~= nil end

-- The per-AH-key tables of history and scan days (Migrate.lua renames their keys).
function History:Roots() return HistoryRoot(), ScanDaysRoot() end

-- Days and hours follow the player's local clock: a day ends at local midnight, not UTC.
-- Day number = whole days since 1970 in local time; the offset is worked out from the clock each time (summer time).
local function LocalOffset(now)
  local utc = date("!*t", now)
  utc.isdst = date("*t", now).isdst  -- else the offset is an hour off during summer time
  return now - time(utc)
end
local function Today()
  local now = time()
  return math.floor((now + LocalOffset(now)) / 86400)
end
local function Hour() return date("*t", time()).hour end
History.Today = Today

local function Median(values)
  if #values == 0 then return nil end
  table.sort(values)
  local middle = math.floor((#values + 1) / 2)
  if #values % 2 == 1 then return values[middle] end
  return math.floor((values[middle] + values[middle + 1]) / 2 + 0.5)
end
History.Median = Median

function History:Key(itemID, variant)
  return itemID .. ":" .. (variant or 0)
end

local function Store(create)
  local all = HistoryRoot()
  local key = PC.Scan:RulesetKey()
  if not all[key] and create then all[key] = {} end
  return all[key]
end

-- Turns the samples of an earlier day into that day's price and drops days older than KEEP_DAYS.
local function Roll(entry, today)
  if entry.t ~= today then
    local samples = {}
    for _, price in pairs(entry.s or {}) do samples[#samples + 1] = price end
    if #samples > 0 and entry.t then entry.d[entry.t] = Median(samples) end
    entry.s, entry.t = {}, today
  end
  for day in pairs(entry.d) do
    if day <= today - KEEP_DAYS then entry.d[day] = nil end
  end
end

-- Notes the cheapest price of other sellers seen now for an item (+ variant). Only the first price of each hour counts.
function History:Record(itemID, variant, price)
  if not (itemID and price and price > 0) then return end
  local store = Store(true)
  local key = self:Key(itemID, variant)
  local entry = store[key]
  local today = Today()
  if not entry then
    entry = { t = today, s = {}, d = {} }
    store[key] = entry
  end
  Roll(entry, today)
  local hour = Hour()
  if entry.s[hour] == nil then entry.s[hour] = price end
end

-- Daily prices, newest first: today's median so far (if any), then the stored days.
function History:GetDays(itemID, variant)
  local store = Store(false)
  local entry = store and store[self:Key(itemID, variant)]
  if not entry then return {} end
  local today = Today()
  Roll(entry, today)
  local days = {}
  for day, price in pairs(entry.d) do days[#days + 1] = { day, price } end
  local samples = {}
  for _, price in pairs(entry.s) do samples[#samples + 1] = price end
  if #samples > 0 then days[#days + 1] = { today, Median(samples) } end
  table.sort(days, function(a, b) return a[1] > b[1] end)
  return days
end

-- Auctionator's daily lows for an item ID (no suffixes), newest first; nil when Auctionator or its data is missing.
-- Internal Auctionator code: wrapped so a change in Auctionator only switches this fallback off.
local fallbackCache = {}
local function AuctionatorDays(itemID)
  local cached = fallbackCache[itemID]
  if cached and cached.time > GetTime() - FALLBACK_CACHE_SECONDS then return cached.prices end
  local prices
  local database = type(Auctionator) == "table" and Auctionator.Database
  if type(database) == "table" and type(database.GetPriceHistory) == "function" then
    local ok, result = pcall(database.GetPriceHistory, database, tostring(itemID))
    if ok and type(result) == "table" then
      prices = {}
      -- Only the last 7 of Auctionator's days (its day numbers count from Auctionator.Constants.SCAN_DAY_0).
      local day0 = type(Auctionator.Constants) == "table" and tonumber(Auctionator.Constants.SCAN_DAY_0)
      local first = day0 and (math.floor((time() - day0) / 86400) - USUAL_DAYS + 1)
      for _, day in ipairs(result) do
        if type(day) == "table" and type(day.minSeen) == "number" and day.minSeen > 0
          and not (first and tonumber(day.rawDay) and tonumber(day.rawDay) < first) then
          prices[#prices + 1] = day.minSeen
        end
      end
    end
  end
  fallbackCache[itemID] = { time = GetTime(), prices = prices }
  return prices
end

-- The usual price of an item (+ variant): copper, source ("own" or "Auctionator") and number of days used; nil when
-- there's not enough history. allowFallback: Auctionator's history may fill in while ours has < 3 days.
-- prices: daily prices, newest first. The lower of the week's median and the recent days' median.
local function Usual(prices)
  local week, recent = {}, {}
  for i = 1, math.min(USUAL_DAYS, #prices) do week[i] = prices[i] end
  for i = 1, math.min(RECENT_DAYS, #prices) do recent[i] = prices[i] end
  return math.min(Median(week), Median(recent)), #week
end

function History:GetUsual(itemID, variant, allowFallback)
  local first = Today() - USUAL_DAYS + 1
  local prices = {}
  for _, day in ipairs(self:GetDays(itemID, variant)) do
    if day[1] >= first then prices[#prices + 1] = day[2] end
  end
  if #prices >= MIN_DAYS then
    local usual, count = Usual(prices)
    return usual, "own", count
  end
  if not allowFallback or PC.Scan:IsNeutralKey() then return nil end  -- (Auctionator's aren't the neutral AH's)
  local lows = AuctionatorDays(itemID)
  if lows and #lows >= MIN_DAYS then
    local usual, count = Usual({ unpack(lows) })
    return usual, "Auctionator", count
  end
  return nil
end

-- Number of days with ProfitCraft's own price for an item (+ variant) within the last 7, today included: how far it
-- is from the MIN_DAYS a usual price needs.
function History:CountDays(itemID, variant)
  local first = Today() - USUAL_DAYS + 1
  local count = 0
  for _, day in ipairs(self:GetDays(itemID, variant)) do
    if day[1] >= first then count = count + 1 end
  end
  return count
end

-- Days with a full scan read (Scan.lua), per ruleset key; for the "3 of the last 7 days" notice.
function History:NoteScanDay()
  local all = ScanDaysRoot()
  local key = PC.Scan:RulesetKey()
  all[key] = all[key] or {}
  all[key][Today()] = true
  for day in pairs(all[key]) do
    if day <= Today() - KEEP_DAYS then all[key][day] = nil end
  end
end

-- Number of the last 7 days (today included) with a full scan.
function History:ScanDaysInWeek()
  local days = ScanDaysRoot()[PC.Scan:RulesetKey()] or {}
  local count = 0
  for day in pairs(days) do
    if day > Today() - USUAL_DAYS then count = count + 1 end
  end
  return count
end
History.MIN_DAYS = MIN_DAYS

-- Number of items (+ suffixes) with history on this ruleset.
function History:Count()
  local store = Store(false)
  local count = 0
  for _ in pairs(store or {}) do count = count + 1 end
  return count
end

---------------------------------------------------------------------------
-- The companion's file, and moving the old history into it
---------------------------------------------------------------------------

-- One item's history found in both places (only if a move wasn't saved and the companion's file was): days the
-- companion lacks are added, and the samples of the newer day win (the older day's become that day's price).
local function MergeEntry(into, from)
  into.d, into.s = type(into.d) == "table" and into.d or {}, type(into.s) == "table" and into.s or {}
  from.d, from.s = type(from.d) == "table" and from.d or {}, type(from.s) == "table" and from.s or {}
  if (from.t or 0) > (into.t or 0) then Roll(into, from.t) elseif (into.t or 0) > (from.t or 0) then Roll(from, into.t) end
  for hour, price in pairs(from.s) do
    if into.s[hour] == nil then into.s[hour] = price end
  end
  for day, price in pairs(from.d) do
    if into.d[day] == nil then into.d[day] = price end
  end
end
History.MergeEntry = MergeEntry

local movedCount  -- set when Migrate moved something: the login alert asks for a /reload

-- Moves ProfitCraftDB.history and .scanDays (versions before 0.4.0-beta.14) into the companion's file, checks that
-- every item and scan day arrived, then deletes them from ProfitCraftDB. The game writes both files on /reload or
-- logout; until then the old copy is still in ProfitCraft's file on disk, so nothing can be lost (a crash before
-- that: the move simply runs again at the next login). If the check fails, nothing is deleted and the error is
-- logged.
local function Migrate()
  local oldHistory = type(PC.db.history) == "table" and PC.db.history or nil
  local oldDays = type(PC.db.scanDays) == "table" and PC.db.scanDays or nil
  if not oldHistory and not oldDays then return end
  local moved = 0
  for ruleset, store in pairs(oldHistory or {}) do
    if type(store) == "table" then
      local target = attached.history[ruleset] or {}
      attached.history[ruleset] = target
      for key, entry in pairs(store) do
        if type(entry) == "table" then
          if target[key] then MergeEntry(target[key], entry) else target[key] = entry end
          moved = moved + 1
        end
      end
    end
  end
  for ruleset, days in pairs(oldDays or {}) do
    if type(days) == "table" then
      local target = attached.scanDays[ruleset] or {}
      attached.scanDays[ruleset] = target
      for day, seen in pairs(days) do
        if seen then target[day] = true end
      end
    end
  end
  for ruleset, store in pairs(oldHistory or {}) do
    for key, entry in pairs(type(store) == "table" and store or {}) do
      if type(entry) == "table" and not (attached.history[ruleset] and attached.history[ruleset][key]) then
        PC:ReportError("history move", "item " .. tostring(key) .. " didn't arrive; the old history is kept")
        return
      end
    end
  end
  for ruleset, days in pairs(oldDays or {}) do
    for day, seen in pairs(type(days) == "table" and days or {}) do
      if seen and not (attached.scanDays[ruleset] and attached.scanDays[ruleset][day]) then
        PC:ReportError("history move", "a scan day didn't arrive; the old history is kept")
        return
      end
    end
  end
  PC.db.history, PC.db.scanDays = nil, nil
  movedCount = moved
end

-- The companion's ADDON_LOADED (right after ProfitCraft's): its saved file is there now.
PC:RegisterEvent("ADDON_LOADED", function(name)
  if name ~= COMPANION or not PC.db then return end
  local db = type(ProfitCraftHistoryDB) == "table" and ProfitCraftHistoryDB or {}
  db.version = db.version or 1
  db.history = type(db.history) == "table" and db.history or {}
  db.scanDays = type(db.scanDays) == "table" and db.scanDays or {}
  ProfitCraftHistoryDB = db
  attached = db
  Migrate()
end)

-- A noticeable block in the chat: the move is only saved by a /reload (or logging out).
local function MigrationAlert(moved)
  local bar = "|cffffd100==================================================|r"
  print(bar)
  print(string.format("|cffffd100ProfitCraft: price history moved to its own file (ProfitCraft_History), %d items.|r",
    moved))
  print("|cffff3030>>> Type /reload now to save the move. <<<|r")
  print("|cffffd100Until then the old copy stays in ProfitCraft's settings file. Logging out normally saves it too.|r")
  print(bar)
end

-- At login: drops items not seen for KEEP_DAYS; then the move's alert, or a note that the companion is missing.
-- Both a few seconds after login, so they aren't lost among other addons' login messages.
local LOGIN_MESSAGE_DELAY = 5
PC:RegisterEvent("PLAYER_LOGIN", function()
  local cutoff = Today() - KEEP_DAYS
  for _, store in pairs(HistoryRoot()) do
    for key, entry in pairs(store) do
      local newest = entry.t or 0
      for day in pairs(entry.d or {}) do newest = math.max(newest, day) end
      if newest <= cutoff then store[key] = nil end
    end
  end
  local moved = movedCount
  movedCount = nil
  C_Timer.After(LOGIN_MESSAGE_DELAY, function()
    if moved then
      MigrationAlert(moved)
    elseif not attached then
      PC:Print("ProfitCraft History isn't loaded, so the price history stays in ProfitCraft's own settings file. "
        .. "Enable \"ProfitCraft History\" in the AddOns list (it comes with ProfitCraft).")
    end
  end)
end)
