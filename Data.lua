-- ProfitCraft: Data
-- Loads ProfitCraftDB, fills in default settings and upgrades older layouts step by step (DESIGN.md section 6).

local ADDON_NAME, PC = ...

local DB_VERSION = 4

local DEFAULT_SETTINGS = {
  debug = false,        -- show errors in chat as they happen
  profitMode = "craft", -- side panel: "craft", "stack" (per full stack) or "disenchant" (craft, then disenchant)
  ahCut = 0.05,         -- share of the sale price the AH keeps (web sources: 5%; to confirm in game)
  panelShown = true,    -- side panel open next to the profession window
  profitableOnly = false, -- side panel: list only recipes with a known profit above 0 (in the chosen mode)
  tooltipDisenchant = false, -- disenchant estimate line in item tooltips (off by default, as in Auctionator)
  tooltipPrice = true,  -- usual AH price and vendor price in item tooltips (UI/Tooltip.lua)
  freeSlots = "none",   -- ProfitCraft's free bag slot count: "none", "reagent" or "backpack" (UI/BagSpace.lua)
  staleDays = 2,        -- side panel warns when AH prices are this many days old; 0 = off
  moneyWindow = false,  -- currencies bar shown (UI/MoneyWindow.lua)
  crumbPercent = 1,     -- stackable items: price levels under this % of all units listed are ignored (Prices.lua)
  onSaleGear = 70,      -- On Sale: single items (gear, recipes) on sale this many % below their usual price (OnSale.lua)
  onSaleReagent = 45,   -- On Sale: stackable goods, % below the usual price
  onSaleMinProfit = 5000, -- On Sale: a find must earn at least this much (copper) after the AH cut
  onSaleMaxProfit = -1, -- On Sale: ...and at most this much (copper); -1 = Auto (1.5x the character's gold), 0 = no limit
  onSaleInterval = 10,  -- On Sale: seconds between two searches
  onSaleSound = true,   -- On Sale: sound on each new find
  onSaleGlow = true,    -- On Sale: screen glow on a new find, 5 s or until the mouse is over the AH or the panel
  summaryScanWarning = true,  -- chat notice when Auctionator runs a summary scan, once per session (Scan.lua)
  onSaleMode = "off",         -- On Sale Finder: "off", "manual" (alerts only for the user's searches) or "auto" (the
                              -- whole AH, experimental); off by default until it's tested
  historyReminder = true,     -- On Sale: chat line after a full scan while price history is under 3 of 7 days
  recipesProfitMode = "stack",  -- Recipes panel at the AH: profit per "stack" or per "craft" (UI/AHRecipes.lua)
  recipesHideKnown = false,  -- Recipes panel at the AH: hide recipes the character knows (UI/AHRecipes.lua)
  ahTabSize = 24,       -- size (px) of the icons of ProfitCraft's tabs at the AH window (UI/AHTabs.lua), 24-44
  opportunityExpiry = 30, -- Opportunities: Vendor and On Sale finds expire after this many minutes (10/30/60/120/240)
  quickScanChecks = 10, -- Vendor quick scan: how many of the most promising items get a detailed check (5/10/20)
  quickScanDetail = true, -- Vendor quick scan: do those detailed checks at all ("Check top items" on the Vendor page)
  vendorStackableOnly = false, -- Vendor list: hide items that don't stack ("Stackable only" on the Vendor page)
  vendorMinSingleProfit = 1000, -- Vendor list: items that don't stack only when each earns at least this (copper)
  buyMaxPerPurchase = 50000, -- Vendor and On Sale buy dialog: one purchase costs at most this (copper; 0 = no limit)
}

-- upgrades[n] turns a version n-1 database into version n.
local upgrades = {}

-- 0.1-rc.0: the reagent bag checkbox became the free bag slots choice; "on" keeps the count on the reagent bag.
upgrades[2] = function(db)
  if type(db.settings) ~= "table" then return end
  if db.settings.reagentBagFreeSlots then db.settings.freeSlots = "reagent" end
  db.settings.reagentBagFreeSlots = nil
end

-- 0.3.8: On Sale's defaults went from 65% / 40% to 70% / 45%; settings still at the old
-- defaults move along (a deliberate 65% or 40% can't be told from the default and moves too).
upgrades[3] = function(db)
  if type(db.settings) ~= "table" then return end
  if db.settings.onSaleGear == 65 then db.settings.onSaleGear = 70 end
  if db.settings.onSaleReagent == 40 then db.settings.onSaleReagent = 45 end
  -- The one "scanWarning" checkbox became two (summary scan: General page; thin history: On Sale page).
  if db.settings.scanWarning ~= nil then
    db.settings.summaryScanWarning = db.settings.scanWarning
    db.settings.historyReminder = db.settings.scanWarning
    db.settings.scanWarning = nil
  end
end

-- 0.3.9: the On Sale Finder checkbox became a mode: ticked -> Full Auto, unticked -> Off.
upgrades[4] = function(db)
  if type(db.settings) ~= "table" then return end
  if db.settings.onSaleEnabled ~= nil then
    db.settings.onSaleMode = db.settings.onSaleEnabled and "auto" or "off"
    db.settings.onSaleEnabled = nil
  end
end

local function FillDefaults(target, defaults)
  for key, value in pairs(defaults) do
    if target[key] == nil then target[key] = value end
  end
end

PC:RegisterEvent("ADDON_LOADED", function(name)
  if name ~= ADDON_NAME then return end
  local db = type(ProfitCraftDB) == "table" and ProfitCraftDB or {}
  db.version = db.version or DB_VERSION
  for v = db.version + 1, DB_VERSION do
    upgrades[v](db)
    db.version = v
  end
  db.settings = type(db.settings) == "table" and db.settings or {}
  FillDefaults(db.settings, DEFAULT_SETTINGS)
  db.errors = type(db.errors) == "table" and db.errors or {}
  db.lastScan = type(db.lastScan) == "table" and db.lastScan or {}  -- AH key -> time of the last Auctionator scan seen
  -- The newest AH key per side ("Alliance", "Horde", "Neutral"): used while the game hasn't given the game mode yet
  -- (Scan.lua, Scan:KeyFor).
  db.lastKey = type(db.lastKey) == "table" and db.lastKey or {}
  -- Money window (UI/MoneyWindow.lua), account-wide: position (x, y of its top-right corner), locked, background
  -- colour and opacity, tracked currency IDs.
  local money = type(db.money) == "table" and db.money or {}
  money.currencies = type(money.currencies) == "table" and money.currencies or {}
  money.bg = type(money.bg) == "table" and money.bg or { r = 0, g = 0, b = 0, a = 0.5 }
  money.locked = money.locked == true
  db.money = money
  -- AH scan data (Scan.lua, DESIGN.md section 9): the latest detailed scan per ruleset key, the reagents and
  -- products of every recipe seen on the account, and the time of ProfitCraft's own last full scan.
  db.snapshot = type(db.snapshot) == "table" and db.snapshot or {}
  db.livePrices = type(db.livePrices) == "table" and db.livePrices or {}  -- from AH searches (Scan.lua, Scan:GetLive)
  db.readings = type(db.readings) == "table" and db.readings or {}  -- reagent price readings (Prices.lua)
  db.recipeItems = type(db.recipeItems) == "table" and db.recipeItems or {}
  db.recipeOfItem = type(db.recipeOfItem) == "table" and db.recipeOfItem or {}  -- recipe item ID -> recipe it teaches
  -- RapidFire (UI/Rapid.lua), account-wide: watch list { itemID, max (copper per unit), on }, the money to keep,
  -- seconds between checks of each item, sound, buy key.
  local rapidFire = type(db.rapidFire) == "table" and db.rapidFire or {}
  rapidFire.items = type(rapidFire.items) == "table" and rapidFire.items or {}
  rapidFire.minBalance = rapidFire.minBalance or 5000  -- 50s on a fresh install
  rapidFire.interval = rapidFire.interval or 0  -- seconds between rounds at least; 0 = as fast as the AH answers
  if rapidFire.sound == nil then rapidFire.sound = true end
  rapidFire.key = rapidFire.key or "SPACE"
  rapidFire.tolerance = rapidFire.tolerance or 0  -- % above the max a purchase may cost on average if the price moved
  db.rapidFire = rapidFire
  -- On Sale (OnSale.lua, DESIGN.md section 13), account-wide: the searches { id, name, term, on } (term in Auctionator's
  -- text format) and the next search id. The price history and scan days live in the companion ProfitCraft_History's
  -- own file (History.lua); db.history / db.scanDays only from older versions (moved out at login) or while the
  -- companion is missing.
  local onSale = type(db.onSale) == "table" and db.onSale or {}
  onSale.searches = type(onSale.searches) == "table" and onSale.searches or {}
  onSale.nextID = onSale.nextID or 1
  db.onSale = onSale
  -- Items no merchant takes although the item data gives them a sell price (Sources/ItemData.lua): itemID -> how it was
  -- learned ("bags": the game's no-value flag; "merchant": a merchant refused it).
  db.unsellable = type(db.unsellable) == "table" and db.unsellable or {}
  -- Items seen in the bags with a sell price that the game says a merchant takes (itemID -> true): only their vendor
  -- price is trusted for buying (Vendor page, RapidFire vendor flips).
  db.sellable = type(db.sellable) == "table" and db.sellable or {}
  ProfitCraftDB = db
  PC.db = db
  PC:Send("DATA_READY")
end)

-- Changes a setting and tells the other parts. Settings that don't affect anything else are just stored.
function PC:SetSetting(key, value)
  if self.db.settings[key] == value then return end
  self.db.settings[key] = value
  self:Send("SETTINGS_CHANGED", key, value)
end
