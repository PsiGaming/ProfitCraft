-- ProfitCraft: moving saved data to the current AH keys (DESIGN.md section 6, "AH keys"). Keep until 0.5, then remove
-- this file (and its line in the .toc): it only reads data saved by older versions.
-- Versions before 0.4.0-beta.16 keyed everything per AH by the realm name: "<realm>|<faction>" (e.g. "CAMWOW US2
-- PvE|Alliance"), and since Forever's client patch of 2026-11-21 (empty realm name) "|<faction>"; Auctionator's scan
-- time by the plain realm name. Now the key is "gm<game mode>|<side>" (Scan.lua). At login, once the game gives the
-- game mode, every older key is renamed in every table keyed by AH, merging with what the new key already holds:
--   * a realm name ending in "PvE" (Normal) -> game mode 15, in "PvP" -> 14 (Crafter's Journal's number, not
--     confirmed); any other (the empty one) -> the current game mode;
--   * "pending|<side>" (data recorded while the game mode wasn't known yet) -> the current game mode.
-- Works on both earlier layouts: before beta.14 the history was still in ProfitCraftDB; History.lua moves it into the
-- companion's file first (at the companion's ADDON_LOADED, before login), and this then renames its keys there. The
-- game saves the result on /reload or logout; until then the old keys are still on disk, so nothing can be lost.

local _, PC = ...

local NORMAL_MODE, PVP_MODE = 15, 14

-- The new key for an old one, or nil when it's already new. sideless: Auctionator's scan times, keyed by the plain
-- realm name (no side): they get the player's faction.
local function NewKey(old, mode, sideless)
  if type(old) ~= "string" or old:match("^gm%d+|") then return nil end
  local pendingSide = old:match("^pending|(.+)$")
  if pendingSide then return "gm" .. mode .. "|" .. pendingSide end
  local realm, side = old, nil
  if not sideless then
    realm, side = old:match("^(.*)|([^|]+)$")
    if not side then return nil end
  else
    side = UnitFactionGroup("player") or "?"
  end
  local m = mode
  if realm:find("PvE$") then m = NORMAL_MODE elseif realm:find("PvP$") then m = PVP_MODE end
  return "gm" .. m .. "|" .. side
end

-- How two tables of one key are joined (into `dst`, from `src`), per kind of data.
local MERGE = {}

-- Price history per item: day by day (History.MergeEntry).
function MERGE.history(dst, src)
  for key, entry in pairs(src) do
    if type(entry) == "table" then
      if type(dst[key]) == "table" then PC.History.MergeEntry(dst[key], entry) else dst[key] = entry end
    end
  end
end

-- Scan days: all of them.
function MERGE.scanDays(dst, src)
  for day, seen in pairs(src) do
    if seen then dst[day] = true end
  end
end

-- Snapshot of a full scan: the newer one (a snapshot is one moment; two aren't mixed).
local function Newer(a, b) return (type(b) == "table" and (b.time or 0) > (type(a) == "table" and a.time or 0)) and b or a end

-- Live search prices: per item, the newer one.
function MERGE.livePrices(dst, src)
  for itemID, entry in pairs(src) do dst[itemID] = Newer(dst[itemID], entry) end
end

-- Reagent price readings: per item every reading, oldest first, one per clock hour (the later one, as Prices.lua keeps
-- them).
function MERGE.readings(dst, src)
  for itemID, list in pairs(src) do
    if type(list) == "table" then
      local all = {}
      for _, reading in ipairs(type(dst[itemID]) == "table" and dst[itemID] or {}) do all[#all + 1] = reading end
      for _, reading in ipairs(list) do all[#all + 1] = reading end
      table.sort(all, function(a, b) return a[1] < b[1] end)
      local kept = {}
      for _, reading in ipairs(all) do
        local last = kept[#kept]
        if last and math.floor(last[1] / 3600) == math.floor(reading[1] / 3600) then kept[#kept] = reading
        else kept[#kept + 1] = reading end
      end
      dst[itemID] = kept
    end
  end
end

-- Renames the old keys of one table keyed by AH: root[old] goes to root[new], merged. kind: a MERGE function's name,
-- "snapshot" (the newer wins) or "lastScan" (the later time wins). Returns how many keys moved.
local function Rename(root, kind, mode)
  if type(root) ~= "table" then return 0 end
  local moved, old = 0, {}
  for key in pairs(root) do old[#old + 1] = key end
  for _, key in ipairs(old) do
    local new = NewKey(key, mode, kind == "lastScan")
    if new then
      local value = root[key]
      if kind == "snapshot" then
        root[new] = Newer(root[new], value)
      elseif kind == "lastScan" then
        if type(value) == "number" and value > (root[new] or 0) then root[new] = value end
      elseif type(value) == "table" then
        root[new] = type(root[new]) == "table" and root[new] or {}
        MERGE[kind](root[new], value)
      end
      root[key] = nil
      moved = moved + 1
    end
  end
  return moved
end

-- Renames every older key, once the game gives the game mode. Returns how many keys moved.
local function RenameAll()
  local mode = PC.Scan:GameMode()
  if not (mode and PC.db) then return 0 end
  local history, scanDays = PC.History:Roots()
  return Rename(history, "history", mode) + Rename(scanDays, "scanDays", mode)
    + Rename(PC.db.snapshot, "snapshot", mode) + Rename(PC.db.livePrices, "livePrices", mode)
    + Rename(PC.db.readings, "readings", mode) + Rename(PC.db.lastScan, "lastScan", mode)
end
PC.Migrate = { RenameAll = RenameAll, NewKey = NewKey }

-- At login and after each loading screen (the game mode may come a little later); once it has run with the game mode
-- known, only data recorded meanwhile under a pending key is left, and the next run moves that.
for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD" }) do
  PC:RegisterEvent(event, function()
    if RenameAll() > 0 then PC:Send("PRICES_CHANGED") end
  end)
end

-- Data still under a pending key at logout (the game mode never came) is dropped, so a guessed key is never saved.
PC:RegisterEvent("PLAYER_LOGOUT", function()
  if not PC.db then return end
  local history, scanDays = PC.History:Roots()
  for _, root in ipairs({ history, scanDays, PC.db.snapshot, PC.db.livePrices, PC.db.readings, PC.db.lastScan }) do
    for key in pairs(type(root) == "table" and root or {}) do
      if type(key) == "string" and key:match("^pending|") then root[key] = nil end
    end
  end
end)
