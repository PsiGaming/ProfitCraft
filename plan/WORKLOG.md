# ProfitCraft: work log

What was done and when, newest first. `FEATURES.md` describes what ProfitCraft does now and what is planned; `DESIGN.md` how it is built. Everything that is history (releases, fixes, replaced designs, decisions that were later changed) is here.

All releases are GitHub pre-releases at github.com/PsiGaming/ProfitCraft. Version names: `0.1-alpha.0` style until `0.3-beta.0`; three numbers since 2026-11-19 (`0.3-beta.0` counts as 0.3.0). Zip names: `ProfitCraft-v<version>-forever.zip` up to `v0.2`, without the `v` from `0.3-beta.0` on.

## 0.4.1 (2026-12-04): RapidFire Buy up to, 30 items with scrolling, "Turbo"
- **Buy up to** (the author: "I only want 400 leather", when 1000 show up at 25g): a target per item in the history panel, RapidFire's purchases counted towards it (saved, Reset), never more bought than still wanted. Purchases rather than bags, because AH purchases arrive by mail.
- **Up to 30 watch-list items** (the author asked for a scroll bar): 10 rows shown, mouse wheel and Blizzard's `MinimalScrollBar`; the cap of 30 is our choice (one list search could carry far more).
- **"Turbo"** instead of "Fastest" on the slider's first step (the author: the word ran off the panel's edge); that slider 14 px narrower, the window unchanged.
- Open from 0.4.0: whether ProfitCraft reads the whole full scan. The author saw ProfitCraft's scan finish "WAY before" Crafter's Journal's; Crafter's Journal's code says the data arrives in batches and the event comes with the first (it waits until the count is steady for 4 s), while ProfitCraft and Auctionator read at the first event. Waiting for the author's numbers ("scan read: N listings" vs `/run print(C_AuctionHouse.GetNumReplicateItems())` after the scan).
- Harness: 619 checks + 25 without Auctionator (`harness.0.4.1.lua`).
- **Price scale on the history chart** (the author: "Where's my numbers on the chart?"; asked about before but not built with the rest): the prices at the chart's top, middle and bottom, inside its left edge. Released under the same version (the author's choice, reinstalled by hand): tag moved, zip replaced. Harness then 620 + 25.

## 0.4.0 (2026-12-03): end of the 0.4.0 betas; RapidFire searches in rounds, Send price, scan percentage
- **0.4.0 final** (the author: "ready to drop the Beta label for 0.4.0"; no more `-beta` until work on 0.5 starts). Everything from the 0.4.0 betas (Opportunities with the Vendor page and Quick scan, RapidFire's buy safety and speed, the usual price everywhere, the History companion, AH keys by game mode, the Full scan button) is in it; still a GitHub pre-release (every release is).
- **RapidFire's list searches always on** (the author: keys mode "seems to work quite well", rounds of about 0.15 s, the same for 3 and 4 items): the Keys mode checkbox and the one-item-at-a-time mode are gone. The interval slider stays as a slow-down (the author's choice) with a new first step "Fastest" (0 s), the default on fresh installs; existing installs keep their saved value, which now applies again (keys mode ignored it).
- **Send price (experimental)** checkbox in its place (the author): the expected price per unit as `StartCommoditiesPurchase`'s third argument, as Blizzard's Buy tab and Forever Sniper pass it; undocumented, effect unknown.
- **Full scan button percentage** (the author, from Crafter's Journal's button): "ProfitCraft: scanning... N%", 0 while waiting for the AH, then listings read.
- Harness: 604 checks + 25 without Auctionator (`harness.0.4.0.lua`).

## 0.4.0-beta.18 (2026-12-03): RapidFire keys mode (experimental)
- **Asked** (the author): whether a purchase can skip the quote ("a huge delay on the actual trade"). No: `StartCommoditiesPurchase` has no price argument and `ConfirmCommoditiesPurchase` buys at the quote (Forever API docs, Blizzard's buy dialog); Point Blank Sniper (`Source/Buy/Main.lua`) and Forever Sniper confirm on `COMMODITY_PRICE_UPDATED` exactly as RapidFire does, and TSM / ForeverForge are reported to call the purchase the same way (better-ah issue #112).
- **Found in Point Blank Sniper** (plusmouse, MIT, downloaded at the author's request): its speed is in finding deals: `SearchForItemKeys` with up to 100 item keys per request, the next sent as soon as the answer arrives; the 100-a-minute note in the docs is only on `SendSearchQuery` / `SendSellSearchQuery`.
- **Keys mode (experimental)** (the author asked for a toggle between the two): checkbox in the RapidFire panel, off by default; the interval slider doesn't apply in it (the author asked; no change wanted). DESIGN.md section 15.
- **Fix, both modes:** a deal could be offered from an item's listings left over from an earlier search when another item's results came in (found by the keys-mode test); Start now drops old listings, and in keys mode a list answer above the max drops that item's.
- Harness: 604 checks + 25 without Auctionator (`harness.beta18.lua`).

## 0.4.0-beta.17 (2026-12-01): RapidFire faster, armed buy key, recent deals, reordering
- **Why** (the author): about 90% of RapidFire's deals were gone by the time of the press, though only 1-2 items are watched at a time. Asked whether a price feed exists: no; every AH price comes from a request (item search, browse search, full scan), checked in the Forever API docs and Blizzard's AH window code. The earlier DESIGN.md claim that the AH pushes changes to an open search was an unconfirmed inference and was corrected. Anything beyond one key press per purchase would need software outside the game (Blizzard's EULA bans bots); not considered.
- **0.6 s pacing:** interval slider down to 0.6 s (Blizzard's documented 100 searches a minute), 0.6 s per active item at least, the popup's item every 0.6 s; each search waits for `IsThrottledMessageSystemReady` (RapidFire didn't check it before).
- **Armed buy key** (the author chose it over a separate key; Space doesn't jump while RapidFire runs): bound from Start to Stop, a press without a deal does nothing.
- **No 1.5 s wait** after "Opportunity gone" / "Bought" when a new deal arrives.
- **Recent deals** (the author: "keep it super simple", no new saved data, in the price-history panel under a separator): last 5 deals with press and outcome times.
- **Drag to reorder** the watch list (the author: to keep like items together, e.g. Silk Cloth and Bolt of Silk Cloth).
- Not considered further for now: browse searches to check many items per request (option 2, a redesign; its rate is unknown).
- Harness: 595 checks + 25 without Auctionator (`harness.beta17.lua`).
- **Full scan button tooltip shortened** (the author: "WAY too verbose"; no Crafter's Journal mention): title plus "Runs Auctionator's full scan; both addons save it." (without Auctionator: "Scans every auction for ProfitCraft's prices.") and "Once every 15 minutes (Blizzard's limit).". Released under the same version (the author's choice, reinstalled by hand): tag moved, zip replaced.

## 0.4.0-beta.16 (2026-12-01): AH keys by game mode, neutral AH apart, shorter tooltip notes
- **Tooltip notes shortened** (the author: "not 3 days of prices yet" made the tooltip very wide): "(Auctionator)" or the days so far, "(1/3 days)" (`History:CountDays`, third value of `Prices:GetAuctionPrice`).
- **RapidFire layout** (the author: the deal popup covered the session summary): the session summary now sits right above the bottom line (36 px above the inset's bottom, growing upward to two lines); the popup's default place moved up from 70 to 92 px above the panel's bottom. A popup the player dragged keeps its saved place.
- **Realm name, settled:** `GetRealmName()`, `GetNormalizedRealmName()`, `GetRealmID()` give "", "", 0, and `GetServerName()`, `GetCVar("realmName")` and the player's Battle.net game-account realm fields are all nil (the author in game). **The ruleset is the game mode** instead: `C_GameRules.GetCurrentGameModeRecordID()` = 15 on Normal (the author in game; found in Crafter's Journal's `Keys.lua`, which also says 14 = PvP and that the realm name went empty with the client patch of 2026-11-21). 
- **AH keys by game mode, neutral AH apart** (built; DESIGN.md section 6 "AH keys"): key `gm<mode>|<side>` (`gm15|Alliance`); the neutral AH (faction-less auctioneer in Stranglethorn Vale, Tanaris or Winterspring) is its own side, `gm15|Neutral`, with its own prices and a 15% cut (unconfirmed), and Auctionator's prices are never used for it. Without the game mode early at login: the side's last key, else a pending one that's never saved. The author chose the neutral AH tracked separately, and a one-line tooltip where **Alt** shows the other AH (Ctrl is held for Ctrl+click: dressing room, AutoVendor marking; Shift is Auctionator's).
- **Migration of the old keys** (`Migrate.lua`; the author: from either earlier version, kept until 0.5): realm-name keys renamed into game-mode keys and merged in every table keyed by AH. On copies of the author's 2026-11-27 file, in both layouts (history still in ProfitCraftDB, or already in the companion with realm keys): 17,337 + 17,924 history items became 24,361 under `gm15|Alliance` (the exact union), scan days, snapshot, 100 live prices and the newer Auctionator scan time moved, old fields gone.
- Harness: 586 checks + 25 without Auctionator (`harness.beta16.lua`).

## 0.4.0-beta.15 (2026-12-01): AddOns list category and icons
- The author: other profession addons (ForeverRecipes, Crafter's Journal) sit under a "Professions" heading with an icon. Forever's AddOns list (Gethe/wow-ui-source `forever`, 1.60.1 (71139), `Blizzard_AddOnList/AddonList.lua`) groups addons by the `.toc` `## Category` text (exact match), shows `## IconTexture` / `## IconAtlas` (else a question mark), and nests an addon under the one named in `## Group` (also set automatically for similar names and dependencies).
- ProfitCraft: `## Category: Professions` (English only, like ForeverRecipes and Crafter's Journal; localized categories would separate it from them on other clients), icon `INV_Misc_Bag_10`, the icon Forever's coin sacks use ("A Sack of Coins", "Fat Sack of Coins", ...; Item / ManifestInterfaceData tables, wago.tools `wowf`). Runner-up: `INV_Misc_Bag_17` ("Bag of Gold"). The author can't preview icons outside the game; will say if it doesn't look right.
- ProfitCraft History: `## Group: ProfitCraft` (nested under ProfitCraft), the same category, icon `INV_Misc_Book_09`.

## 0.4.0-beta.14 (2026-12-01): usual price everywhere, history in its own file
- **Why** (the author, after comparing history designs with Crafter's Journal): ProfitCraft's profit list used only today's cheapest listing as the sale price, so a pump looked "mega profitable"; its history (built for On Sale) was never used there. And the item tooltip prices the author reads for BoE drops turned out to be Auctionator's, which mixes random suffixes.
- **Usual price** (`Prices:GetAuctionPrice`): the lower of today's price and the history's usual price, for every sale price; gear per suffix, ahead of Auctionator's mixed price. The author: no pump warning, just a realistic number named "usual price".
- **History recorded always** (full scans in every On Sale mode, single-item searches from anyone; not browse results), **in its own file** via the companion addon `ProfitCraft_History` (the author's idea, like Procable's debug companion), with a **migrator** that moves the old history out of ProfitCraftDB, checks it, deletes it there and asks for a `/reload` in a noticeable chat block (the author's requirement). Zip now built by `plan/tools/build-zip.sh` (two folders).
- **Item tooltip block**: "ProfitCraft usual price" and "Vendor" (or "no merchant takes it") on every item with a price; setting on by default.
- **Checked on a copy of the author's real saved file** (2026-11-27 copy, 3.43 MB): the migrator moved all 35,261 items and both scan days and deleted the old fields. **Found there:** the data is split over two ruleset keys. `CAMWOW US2 PvE|Alliance` (17,337 history items, 3 snapshot entries, an older `lastScan`) and `|Alliance` with an empty realm name (17,924 history items, all 100 live search prices, both scan days, the newer `lastScan`, newest history one day later). So `GetRealmName()` gave the full name earlier (PsiLab, 2026-11-13) and an empty string later, during play, and everything since is filed under `|Alliance`; the named key's data is the orphan. 10,900 items are under both, 7,024 only under `|Alliance`. Not fixed yet: needs an in-game check of what `GetRealmName()`, `GetNormalizedRealmName()` and `GetRealmID()` return now, then a stable key and a merge.
- Harness: 564 checks + 25 without Auctionator (that run also covers a missing companion) pass. Not yet seen in game.

## 0.4.0-beta.13 (2026-12-01): scan button on top of the AH window
- **"ProfitCraft: Full scan" button** (the author's request, after comparing with Crafter's Journal): a wide button above the AH window, stacked right on top of Crafter's Journal's button when that addon is installed, otherwise in its place. With Auctionator it starts Auctionator's own full scan whatever Auctionator's scan setting is (so Auctionator can stay on its summary scan), without Auctionator ProfitCraft's own. Replaces the old "Full scan" button by the money display (shown only without Auctionator). The 15-minute lock (the author: it's an account limit, obey the other addons' scans too) counts every addon's full-scan request seen while ProfitCraft runs, plus the times Auctionator and Crafter's Journal saved (scans made while ProfitCraft wasn't loaded); a request the server never answers is given up after 2 minutes. FEATURES.md "AH scan", DESIGN.md section 9. Built and tested in the harness, not yet seen in game.
- **Summary-scan notice:** no raid warning any more; three bright cyan chat lines, once per session (the author: a noticeable block of text in the chat instead).
- **Decided:** no "profession items only" scan (a full scan always downloads everything; Crafter's Journal's option only keeps fewer items). The author's idea of a quick scan that "deep dives" on suspicious dips is noted under FEATURES.md "Later / maybe", to discuss first.
- Also in this change set: code comments without dates or "the author" (all files), and the plan docs' pointers to the author's private notes reworded.

## 0.4.0-beta.12 (2026-11-29): low-price fixes, crate line moved
- The author (beta.11, in game): the "Cheapest fill" line "looks great"; asked to move it right under the bundle list (no release just for this). Built with a line post-call on the Use line (DESIGN.md section 18); falls back to the bottom if the list isn't part of that line. Not yet seen in game.
- **Low-price fixes** (the author's decisions, 2026-11-29; FEATURES.md "Prices", DESIGN.md section 19): browse results can only make a recipe look less profitable; reagent prices from readings (cheapest 5%, one per clock hour, 24 h) with the author's dip filter (more than 20% under the median left out), weighted by age (the author: recent ones heavier, several scans a day count if reasonably far apart: one per clock hour, half-life 6 h); the "cheapest quarter" rule for real drops (the author: try it as proposed); the crumb limit no longer for reagent costs (the author: if optimal).
- **Two changes made while building, told to the author:** (1) the real-drop check uses the price where the cheapest quarter ends instead of its average: with the average, a deep dip filling the cheapest 5% (1s 25c against 2s) drags it 7.5% down and would count as a real drop. (2) A reagent's price is never below the latest reading: an average would make rises lag, and reagents would look cheaper than they can be bought.
- On the author's data (Silk Cloth, 2026-11-29 full scan, 18,132 listed, cheapest 18 at 1s 35c): reading 2s 02c, old rule 2s.
- README: the crate tooltips and the reagent price rules.
- Tests: 533 checks + 22 without Auctionator (old reagent-cost checks updated to the new rule; new: readings, browse rule, crate line position).
- The author on the open items (2026-11-29, after the build; they wait until after this release): self-crafted reagents from other professions too, but only what the character can actually make; Journeyman Textiles' Wool Cloth: the author doesn't know which amount is right (has seen crates with odd amounts), so 40 stays. Merchant prices and the gear rule re-explained; no decision yet.

## 0.4.0-beta.11 (2026-11-29): Waylaid Crate tooltips
- The author: ProfitCraft "has been working rather well". The `.toc` Notes line was already right (it says "Auctionator optional" since beta.9); BRIEF.md's open item about it was stale and is gone.
- **Waylaid Crate tooltips** (the author: "one very very simple thing"): which bundle is cheapest to fill a crate with. Bundles from the game data (`Sources/Crates.lua`, `plan/tools/crates.py`, build 1.60.1.71139); crate materials now kept by scans and searches like recipe reagents. The author's background on crates, favor coins and writs is in FEATURES.md ("Crafting faction"); a fuller feature might be 0.5.
- **Found in the author's saved data:** browse results price every unit at the cheapest listing (Silk Cloth: 19,256 units at 1s 95c), bypassing the crumb limit; with the Quick scan pressed often, the profit list mostly used the absolute cheapest listing. Not fixed yet (FEATURES.md "Discussed 2026-11-29").
- **Discussed, not built** (FEATURES.md "Discussed 2026-11-29"): reagent price with dip protection (the author's 20%-below-median filter on a weighted average; real drops must come through), merchant prices per character (reputation discounts), a self-crafted reagents view (reverses the 2026-11-24 "Not doing" entry as an optional view), the gear sale-price rule (explained; the author to decide).
- Also seen in the saved data: the realm name the game reports changed between 2026-11-20 and now (from a name to empty), so data saved before sits under an older ruleset key and isn't used. On Sale was off, so its history stopped on 2026-11-20 (as designed).
- Tests: 520 checks + 18 without Auctionator (9 new: crate tooltips).

## 0.4.0-beta.10 (2026-11-27)
- 2026-11-27: repository recreated with a clean history; version `0.4.0-beta.10` published (same addon as beta.9).

## 0.4.0-beta.9 (2026-11-24): shipped list of items no merchant takes, quieter "!", gap above settings headings
- The author (beta.8, in game): settings window improved, but the yellow headings sat too close to the row above. A heading now takes a full row with 10 px above its text (was 0.8 row, 4 px); window 700 x 628.
- **Where a list of unsellable items comes from** (the author asked): wago.tools exports Forever's game data tables (product `wowf`, build 1.60.1.71091). In `ItemSparse`, Blinding Powder has a sell price (125c) and bit `0x1000` of `Flags_1`, which ordinary sellable goods lack; 328 items have both. The author expected enchanting dust to be vendorable, but the data flags Strange Dust too; a Strange Dust the author bought was learned as unsellable at once (bag `hasNoValue`), which confirmed the flag on a second item. So ProfitCraft now ships the list (`Sources/NoVendorValue.lua`, generated by `plan/tools/no_vendor_value.py`), a block list rather than a list of safe items (the same information, 328 entries instead of about 19,000). Bags overrule it.
- **Orange "!" less intrusive** (the author chose it from my recommendation): the game data now counts as verification, so the "!" and the "not verified" notes only show for items with an ID above the highest in the data (291874; newer than the list) that were never carried. Before, every item never carried had it, which would have trained the author to ignore it.
- Addon API checked for a way to ask by item ID (the author asked): none. Forever's API docs (1.60.1) have `sellPrice` only in item info; the one no-value field is `hasNoValue` on bag-slot info.
- Tests: 512 checks + 18 without Auctionator.

## 0.4.0-beta.8 (2026-11-24): spend settings as money boxes, chat note on limits, tidier settings
- The author (2026-11-24): almost ready to drop `-beta`, after a day or two of use. First:
  - **Max per purchase** and **Keep at least** in the settings are gold and silver boxes instead of sliders (sliders too restrictive). Defaults on a fresh install: keep at least 50s (was 25s), max per purchase 5g (was 1g). Saved values are kept (not upgraded).
  - **Chat note** when either limit stops a purchase or makes it smaller than what's listed, saying where to change it; once per buy dialog. RapidFire unchanged.
  - **Settings layout:** the Opportunities page has Finds and Buying on the left and every On Sale section on the right (a heading can now start a column: `newColumn`); rows tighter (a slider, dropdown or money box takes 1.5 rows instead of 2), sliders 200 px instead of 220, columns 320 px; the window is 700 x 604 (was 740 x up to 628). Section headings in normal case instead of capitals.
- Tests: 504 checks + 18 without Auctionator.

## 0.4.0-beta.7 (2026-11-24): live prices from browse searches, recipe clicks the way Blizzard's list does it
- **Confirmed in game** (2026-11-24): price updates from Auctionator's Shopping tab happen immediately, and clicking a recipe in the profit list selects it immediately. Not yet reported: whether Blizzard's Create button still works after a ProfitCraft click.
- The author (beta.6, in game): **neither fix worked.** (1) The profit list still showed Bolt of Mageweave profitable after searching in Auctionator's Shopping tab. Cause: Auctionator's searches are browse searches (`SendBrowseQuery`), and beta.6 only read single-item search results. Claimed "fixed" from the tests alone. Fix: browse results are read too. (2) The long delay before a profit-list click opens a recipe is still there. The author's checks: `IsDataSourceChanging()` false, no "Profession still loading" line, Blizzard's own list selects at once. So beta.6's waiting (which never triggered) is removed, and a click now selects the recipe the way Blizzard's list does (`RecipeList:SelectRecipe`), with `OpenRecipe` only for recipes hidden from Blizzard's list.
- Tests: 496 checks + 18 without Auctionator.

## 0.4.0-beta.6 (2026-11-24): verified vendor prices, live search prices, recipe clicks while loading, settings layout
- The author: "are you going to fix this vendor bug that just cost me 2G?" beta.5 only limited the damage (learning after the fact, the 1g cap); the cause was trusting the item data's vendor price, which nothing on Forever lets an addon check for an item not in the bags. First fix tried (built, not released): buy unverified items only as a test of 1 unit. **Rejected by the author** ("buy one single item of every single item I ever come across? No."). Built instead: an account-wide verified list from bags and bank (every character), and a warning ("!", tooltip, dialog note) on unverified Vendor finds; buying isn't blocked. Researching a shipped list of items no merchant takes stays open.
- **Settings window**: 10 px padding; long pages flow into two columns (Opportunities ran off the window).
- **Clicking a recipe in the profit list did nothing for 10-20 s after opening a profession** (the author; since 0.3 at least). ProfitCraft's click code (`C_TradeSkillUI.OpenRecipe`) unchanged since 0.1, Blizzard's profession window code unchanged since 2026-11-02 (Gethe/wow-ui-source history); Blizzard sets the request aside while `C_TradeSkillUI.IsDataSourceChanging()` is true. Now a click while loading is kept and sent once loading is done, with a status line. Whether the game was really still loading is unconfirmed (the author can run `/run print(C_TradeSkillUI.IsDataSourceChanging())` during the dead time).
- Also in this release: the `hasNoValue` confirmation in the docs and one code comment.
- **The profit list ignored fresh search prices** (Bolt of Mageweave +28s per stack in the list, but after Auctionator's Search the recipe details said -58c per craft). Cause: on a same-day tie ProfitCraft's scan data wins over Auctionator's (whose age is only in whole days), so the morning's full scan beat the fresh search. Now ProfitCraft reads the results of any single-item AH search itself (live prices), and the newer of those and the full scan counts.
- Tests: 497 checks + 17 without Auctionator.

## 0.4.0-beta.5 (2026-11-24): spend protection, items no merchant takes, filters, buying during a scan
- The author (beta.4): right-click buying didn't work during a quick scan (it was refused on purpose, to keep one AH job at a time), so a good find could be gone before the scan ended. Now buying and left-click work during the scan; the scan pauses while the buy dialog is open and carries on when it closes.
- **Loss in game:** the author bought 200 Blinding Powder for 2.4g (1s 24c each; item data and Auctionator's "Vendor" line: 1s 25c), most of the character's money; the merchant refused it ("doesn't want this item"). The vendor safety checks couldn't catch it: the vendor price itself was wrong. Tooltips show no sell price outside a merchant on Forever, so no tooltip check. Built: learning such items (bag "no value" flag, merchant refusals; `/pcraft unsellable`), **max per purchase** (default 1g) and the shared **keep at least** in the settings (the author asked for both).
- **Filters** (188 Rough Bronze Cuirass for 3s total; asked for both options): "Stackable only" checkbox and "Single items: min profit each" (default 10s). Tooltip says whether an item stacks and how far.
- **Confirmed after release** (2026-11-24, Blinding Powder back in the bags): the bag "no value" flag (`hasNoValue`) is `true` for every stack. Recorded in the author's private notes. Check used: `/run for b=0,5 do for s=1,C_Container.GetContainerNumSlots(b) do local i=C_Container.GetContainerItemInfo(b,s) if i and (i.hasNoValue or (i.itemName or ""):find("Blinding")) then print(i.hyperlink, i.hasNoValue) end end end`.
- Tests: 484 checks + 16 without Auctionator.

## 0.4.0-beta.4 (2026-11-24): live quick-scan list, "Check top items", Vendor finds to RapidFire
- The author (beta.3): checks work decently, prices accurate; but the list should fill live during the browse pass, sorted by profit per unit, to react to good finds. Built: unchecked rows per page, turned into full rows as their checks answer, dropped at the end. The author's idea: a **"Check top items"** checkbox to turn the detailed checks off (then the unchecked rows stay).
- The author: a "deep dive" on one find isn't needed (left-click does that).
- **Vendor finds -> RapidFire** (the author's idea; e.g. 130 Sharpening Stones at 2c, vendor 3c): Shift + left-click (the author chose left over right: right-click buys) watches a stackable find with RapidFire at vendor price - 1c. RapidFire's price tolerance could have bought at or above the vendor price; for such items it now never does. The author asked whether to reset the (account-wide) tolerance to 0 when an item is sent over; not done, since the cap already covers vendor flips and a reset would change the other watched items too. No "vendor flip" tag in the RapidFire panel (not needed).
- Tests: 465 checks + 16 without Auctionator.

## 0.4.0-beta.3 (2026-11-24): quick scan checks don't wait on a wrong commodity guess
- The author (beta.2): prices now accurate, but the quick scan's top-10 checks still take very long. Likely cause (to be confirmed by the "gave no answer" count in the "Quick scan done" line): commodity-or-not was judged by stack size; an item answering with the other kind of event waited out the 10 s timeout. Now the game's `isCommodity` decides (`Vendor:IsCommodity`, also for the buy dialog), and a check takes either kind of answer for its item.
- Tests: 458 checks + 16 without Auctionator.

## 0.4.0-beta.2 (2026-11-24): left-click fix, quick scan lists checked items only, buy next
- **Bug:** left-click only searched on the first click; later clicks swapped the item in Blizzard's Buy tab without searching. Cause: Blizzard's listing panel searches only in its `OnShow`. Fix: back to the browse view before each selection.
- The author's scale numbers from beta.1: 45 browse pages, over 22,000 results; even the top-10 check is slow. The unchecked rows (profit per unit, "?" units) were no use to the author and are gone: a quick scan lists only checked items, each as soon as its check finishes; new setting "Quick scan checks" 5 / 10 / 20 (default 10).
- **Buy next** for items that don't stack (the author asked to buy all 10 boots in one click; not done: each is its own auction and Blizzard requires a click per purchase; instead the dialog offers the next one after each purchase), with the author's two safety checks: never more than the price shown, never at or above the vendor price.
- Tests: 455 checks + 16 without Auctionator.

## 0.4.0-beta.1 (2026-11-24): Quick scan fixes, left-click shows the item
- **Bug found by the author's first Quick scan:** item-search rows were counted as "quantity items for buyoutAmount in total", but `buyoutAmount` is the price of one item (screenshot: Small Blue Pouch, 106 "units" for 30s 3c while Blizzard's list showed 22 at 2s 49c each, vendor price 2s 50c; also 84 Gooey Spider Cake recipes where only 4 were there). Almost every row of non-stacking items looked like a find. Full scans were not affected.
- **Quick scan too slow:** 40+ browse pages, then 171 candidate checks, about as long as a full scan. Now only the top 10 candidates are checked; the rest are listed unchecked (the author's idea).
- **Left-click shows the item in Blizzard's Buy tab, right-click buys** (verify the price before buying).
- Tests: 443 checks + 16 without Auctionator.

## 0.4.0-beta.0 (2026-11-24): Opportunities
- Everything designed below, built and tested (437 checks + 16 without Auctionator). New files `Vendor.lua`, `UI/Vendor.lua`. The `.toc` `## Notes` line no longer says Auctionator's prices are required.
- Version name: the author corrected the versioning rule (the author's private notes had it as "no stage suffix"): a new milestone starts as `-beta.N` until its feature set is tested and locked in, then the suffix is dropped.
- Changed during the build: Opportunities can't be switched off, only its On Sale part; Vendor finds print **one chat line per scan** with how many there are and the total profit (replacing "no chat line"); AH tabs reordered top to bottom Recipes, Opportunities, RapidFire last (an `order` field per tab); **finds expire** on both lists (one setting, 10 min to 4 h, default 30 min, Claude's pick; Vendor finds had no expiry, On Sale finds were only cleared when the AH closed); a **Quick scan** button on the Vendor page, modelled on Auctionator's summary scan (the author asked for it to test by pressing it every few minutes at the AH; Auto quick scan left for after the first tests).
- Test harness: per-item vendor prices (`SELL`), search boxes, Shift; old checks updated where the intended behaviour changed (pants per stack now x10, the "Sale price" label, the Opportunities settings page and tab).

## 2026-11-24: 0.4.0 designed: Opportunities
- The author found 10 yellow shirts on the AH at 4s 99c each that a vendor buys for 5s each, and asked for a **vendor check**: listings below vendor price as a new major feature.
- Decided: **On Sale is renamed Opportunities** and gets a **Vendor** page, the main one; On Sale can stay Off while Vendor is used. A separate Vendor tab was considered and dropped: one place for buy-cheap finds, and Opportunities keeps its Vendor page if On Sale is dropped later. Vendor finds: from every full scan, **no alerts**, a list sorted by profit, quick buy through On Sale's buy dialog. The game's vendor price is taken as correct; the author's testing will show if it isn't.
- On Sale's screen glow will stop by itself after 5 seconds (it kept pulsing until the On Sale tab was opened).
- The author is tired of refining On Sale and unhappy with its design; it stays as it is (Off by default) for now.
- Also in 0.4.0: products count at whichever of AH (after the cut) and vendor pays more, one list ("profit is profit"; a separate vendor mode was proposed and rejected); a search box in the profit list; the row tooltip as a per-craft breakdown, with **Shift** showing it for a stack or 10 (the author's idea, replacing the "Profit per stack" line); Per stack mode counts 10 for products that don't stack.
- Dropped: pricing craftable reagents at their crafting cost (the list already covers it), the shopping list (Auctionator does it).

## 2026-11-24: docs checked against the code
- FEATURES.md, DESIGN.md, COMPARISON.md, BRIEF.md and README.md brought up to date with 0.3.9.
- **Two 0.2 features were marked as built but never were** (no code for them, checked in the code): our own merchant buy-price recording (merchant prices come only from Auctionator) and the gear sale-price rule that skips a listing far below the usual price (gear's sale price is the cheapest listing). Nothing in the code calls Auctionator's `GetMeanPrice`.
- The 0.4 list had used `[x]` for "keep this feature" (from the first draft's "check the features to keep"); only "Profitable only" is built.
- Release notes moved out of FEATURES.md and DESIGN.md into this log (no release-by-release notes in those files, no duplicates).

## 0.3.9 (2026-11-21): On Sale modes, quick check on opening the AH, "Profitable only"
- **On Sale Finder modes** Off (default) / Manual List / Full Auto (Experimental) replace 0.3.8's checkbox. Why (the author, after testing 0.3.0-0.3.7): judging the whole AH in every full scan produced most of the false finds (price drops, price discovery, thinly traded items); the user's own searches are predictable. The author first proposed "Manual only" without automatic scanning, then: Manual still scans, but only alerts on the manual list. Saved-data upgrade 4: the 0.3.8 checkbox ticked -> Full Auto, unticked -> Off.
- **Quick check on opening the AH** (not "the watch starts by itself", rather one pass on opening the AH): one pass through the switched-on searches, at most once a minute.
- **"Profitable only"** checkbox row at the top of the profession window's profit list (from the 0.4 list).
- Recorded as plans: Discovery mode, On Sale from shared prices.
- Tests: 390 checks + 16 without Auctionator. Not yet tested in game.

## 0.3.8 (2026-11-21): settings pages, On Sale off by default, stricter On Sale, Recipes per stack
- **Settings in three pages** (General / Crafting profit / On Sale), one column wide for small screens (the author approved the text-diagram layout).
- **"Enable On Sale Finder (Experimental)"**, **off by default**, also for existing users (the author tests it before it is on for everyone; the author had asked for a way to turn On Sale off). The combined `scanWarning` setting split into `summaryScanWarning` and `historyReminder` (upgrade 3 copies an existing choice to both).
- **Stricter On Sale** after the author's feedback on 0.3.7: 20 recipes listed at 8g that "used to sell for 40g" (the market price fell), a pattern at 600g yesterday and 175g today (price discovery), and finds shown while the panel said "History: 2 of 7". Cause of the last: that line counts only ProfitCraft's own full-scan days, while those finds' usual prices came from Auctionator's history, whose daily lows for thin markets are mostly one seller's asking price. Changes:
  - Auctionator's history only for stackable goods; single items need 3 days of ProfitCraft's own history.
  - **Bug fixed:** unloaded recipes counted as stackable goods (the "stackable unless weapon/armour" guess), so they got the reagent rule, the units check and Auctionator's history.
  - More than 3 listings at or under the On Sale price = not on sale (single items, percent rule).
  - **Maximum profit per find**, default Auto = 1.5x the character's gold.
  - New defaults: single items 70% (was 65%), stackable goods 45% (was 40%); upgrade 3 moves settings still at 65 / 40.
- **Recipes panel: Per stack / Per craft** dropdown, per stack by default (one profit column with a switch, not two columns).

## 0.3.7 (2026-11-20): Recipes panel at the AH, tab fixes
- **Recipes panel** (third AH tab). Why: finding profitable recipes on the AH meant hovering hundreds of recipe items one by one. A profit column inside Blizzard's browse list was rejected (server-side sorting, taint risk next to protected buying; DESIGN.md).
- Tabs 1 unit from the AH window's edge (0.3.6 had "a big gap": 4 plus centring).
- **Bug fixed: the selected tab was blacked out** (0.3.6): `SetCheckedTexture` takes only the texture, so the "ADD" blend mode passed as a second argument was ignored. The open panel's tab also gets a gold frame now.
- **Bug fixed: history notice colour.** `Scan.lua` (0.3.3-0.3.6) used `NOTICE_COLOR` before defining it; WoW's Lua 5.1 errors on `string.format("%s", nil)`, so the line was likely never shown. The test harness's `string.format` now errors on nil like Lua 5.1 (LuaJIT prints "nil").

## 0.3.6 (2026-11-20): AH tabs at the bottom, tab size setting
- Tabs moved to the bottom of the AH window's right edge (more visible there; 0.3.5 had them 60 px from the top).
- **Tab size setting**, icon 24 px by default (was 22), first planned as 24-128 px, capped by the author at Forever's own side-tab size: 24-44. Forever's side-tab atlas measured in game: 55 x 60 px (the author's `/dump` and a screenshot).

## 0.3.5 (2026-11-20): thin, always-visible AH tabs
- 0.3.4's tabs were "absolutely massive" (Forever's `LargeSideTabButtonTemplate` is wider: "Camelot tabs are wider") and hid while a panel was open, which made switching panels awkward. Replaced by a thin column of small icon buttons, always visible, 60 px from the top; panels open right of the column.

## 0.3.4 (2026-11-20): AH side tabs, profit % in recipe tooltips
- **AH side tabs** instead of the RapidFire and On Sale buttons in the AH window's bottom-right corner, where Blizzard's Auctions tab (Cancel Auction) and Auctionator's Shopping and Cancelling tabs put their own buttons and covered ours. First version: `LargeSideTabButtonTemplate` tabs, hidden while a panel was open, with page buttons in the panel header.
- **Profit percentage** of the reagent cost in trainer and recipe item tooltips (to compare recipes' efficiency).

## 0.3.3 (2026-11-20): scan notices, 3 days in the last 7, local days
- **Summary-scan notice** (Auctionator's detailed scan is vital; no pop-up boxes, never on just opening the AH). Setting `scanWarning` in the ON SALE column (split in 0.3.8).
- **History notice** after scans and "History: N of 7 days" in the On Sale panel.
- Usual price needs 3 days with prices **within the last 7** (was any 3 of up to 14 stored days); Auctionator's history limited to its last 7 days too.
- Days and hours follow the local clock (were UTC: the day changed in the local evening).
- Tests: 318 checks + 15 without Auctionator.

## 0.3.2 (2026-11-20): smarter usual price, sorting, scroll bars
- The author: keep looking for deals across all items, but stop reporting prices that have simply come down (stacks of craftable potions), and sort the list.
- **Usual price = the lower of the 7-day and 2-day medians** (was the 7-day median). **Recorded price of stackable goods = the floor without crumbs.**
- Rejected idea: comparing with "the current market" weighted by units listed (3000 Silk Cloth at 2s among 10,000 higher is the real price, not a sale).
- Finds sorted by minute, then profit. **Scroll bars** on Finds and Searches (were fixed rows scrolled only by the mouse wheel; the author wanted to see how long the list is).
- Tests: 309 checks + 15 without Auctionator.

## 0.3.1 (2026-11-19): fixes after the author's first full scan, per-search rule
- The author's first full scan gave 311 finds (screenshot). Fixes:
  - **Suffix from the name, not the link:** "Engraved Cape of the Beast" got Auctionator's suffix-mixed usual price, so the link's suffixID field doesn't carry Forever's random suffix. Gear is keyed by its full name now (was `itemID:suffix` in 0.3-beta.0) and never uses Auctionator's history.
  - **Blank names** (the scan returns "" for items whose data isn't loaded).
  - **Market check** (more than half the units or listings under the On Sale price = the market moved). Cause seen: prices fell since launch, and placeholder prices (99g 99s 98c) as an item's daily low.
  - **Rounding:** `usual * (1 - 0.8)` gave 19s 99c for a 1g usual price; whole numbers now.
- **Per-search rule**: fixed price or percent, either/or. Why: the history needs 3 separate days per item and suffix, so a discount search for suffixed gear finds nothing for the first days.
- Tab / Shift-Tab between the editor's fields; Searches is now the left page button, Finds the right.
- Code indented with 2 spaces instead of tabs.
- Tests: 303 checks + 15 without Auctionator.

## 2026-11-19: version scheme
- Three-part versions without stage suffixes (`0.3.1`, `0.3.2`, ...; next milestone `0.4.0`), still GitHub pre-releases. Why: WowUp ignores "beta" in names (only GitHub's pre-release flag counts), and GitHub sorts the text after a `-` alphabetically (beta.10 below beta.9). Zip names without `v` from `0.3-beta.0` on.

## 0.3-beta.0 (2026-11-19): On Sale
- Goal: RapidFire works but needs constant speed and attention, and others take cheap cloth within seconds. Instead: a character waits at the AH with the game in the background; ProfitCraft checks broad searches and plays a sound on a find.
- **Decided:** On Sale gets its own searches (Auctionator's text format, paste-in) and **its own price history per item and suffix**, so it works without Auctionator and keeps random suffixes apart; Auctionator only as fallback. This replaced the 2026-11-17 decisions "history from Auctionator" and "without Auctionator no On Sale". Checked first: Auctionator keeps one history per item ID on Forever (all 7,096 keys in the author's Auctionator data; suffix keys only for Classic's old AH).
- Built: `History.lua`, `OnSale.lua`, `UI/OnSale.lua`; small changes in `Scan.lua`, `UI/Rapid.lua`, `UI/Settings.lua`, `Data.lua`. RapidFire and On Sale never run together (instead of sharing the pace).
- **Design as released, changed since:** usual price = the median of the last 7 daily prices once there are 3 days (any 3 of 14 stored); Auctionator's history as fallback for stackable goods and gear without a random suffix; history keys `itemID:suffix`; thresholds gear 65%, reagents 40%, minimum profit 50s; settings in a second column of the settings window; an "On Sale" button on the AH window left of RapidFire's, "On Sale (3)" with finds; On Sale always available (no on/off).
- The old 0.3 list (filters, hover breakdown, vendor comparison, crafted reagents, shopping list) moved to 0.4.
- WowUp (Stable) didn't offer it while `v0.2` was a normal release, as WowUp's source predicted; `v0.2` was switched back to a pre-release the same day.
- Tests: 283 checks + 15 without Auctionator in the old BRIEF; DESIGN.md said "66 checks in the harness (286 in all, 15 without Auctionator)". The two counts disagree; harness `/tmp/pcraft-test/harness.lua`, the pre-0.3 one kept as `harness.v02.lua`.

## 0.2 (2026-11-19): final
- Same code as 0.2-beta.10, used by the author for several days. Briefly a normal (not pre-) release for a WowUp test; confirmed that WowUp's Stable channel then offers no pre-releases.

## 0.2-beta.10 (2026-11-17): RapidFire purchase fix, price tolerance
- **The purchase call comes first in the Buy click**, before the button is greyed or anything printed: Forever blocks it otherwise (cause found; the author's private notes; beta.8's argument change was not it).
- The same request is sent only once per state of the listings (spamming Space or the mouse sends nothing more).
- **Price tolerance** slider 0-25%, default 0%. Panel 580 px tall.

## 0.2-beta.9 (2026-11-17): RapidFire session summary
- Panel line with what RapidFire bought during this AH visit; chat totals when the AH closes. RapidFire purchases only: the game reports purchases made with Blizzard's or Auctionator's buttons without item, quantity or price.

## 0.2-beta.8 (2026-11-17)
- Blizzard blocked mouse clicks on Buy as a protected call ("tried to call the protected function StartCommoditiesPurchase()"; Space mostly worked, the author in beta.7). The purchase call made identical to Auctionator's (two arguments, straight from the click, no error catcher in between). Not the cause (see beta.10).

## 0.2-beta.7 (2026-11-17): renamed RapidFire
- The AH quick-buy mode renamed **RapidFire** everywhere (a name without the negative ring of the usual AH-addon term); files `UI/Rapid.lua`, `PC.Rapid`, saved data `rapidFire`; the watch list saved under the earlier name is not carried over. Start/Stop right-aligned.

## 0.2-beta.6 (2026-11-17)
- History chart bars fixed to 15-second clock slots (the author saw bars jump up and back in beta.5).

## 0.2-beta.5 (2026-11-17)
- Fix: the history panel was built but never shown (`PC:CreateWindow` creates windows hidden).

## 0.2-beta.4 (2026-11-17): RapidFire fixes after the first test
- **A purchase could hang** (Buy greyed out, popup stuck, scanning paused): no quote ever arrived and there was no time limit. Now Blizzard's exact call, a search focused on the offered item, 5 s / 10 s time limits, block reports, a debug trace. Cause still unknown at the time (found in beta.10).
- Interval slider 1 s to 5 m (was 3 / 5 / 10 s) with a per-item limit; the 15-minute history panel; smaller rows; movable popup.
- Tests: 207 checks.

## 0.2-beta.3 (2026-11-17): watch list & quick buy (RapidFire)
- Built as designed (FEATURES.md "RapidFire"), as a button in the AH window's bottom-right corner. Up to 10 items; new items start with max 0; "Opportunity gone" / "Bought N for X" flashes.
- Tests: 200 checks + 14 without Auctionator.

## 0.2-beta.2 (2026-11-17)
- Re-reads recipe-item listings delivered incomplete, after their item data loads (10 s limit). ProfitCraft still reports before Auctionator finishes, on purpose (immediate On Sale; the author).

## 0.2-beta.1 (2026-11-17): AH scan data, pricing rules
- PCraft macro tooltip lines; AH scan data (`Scan.lua`: reads Auctionator's detailed scans, summary-scan notice, own Full scan button without Auctionator; hooks seen working in game 2026-11-17); pricing rules (crumb limit, reagent cost for the needed quantity, stack profit with stack-sized reagent purchases); "PRICES" settings heading and crumb slider; "Money window" renamed "Currencies bar".
- **Decided 2026-11-17, later changed:** price history from Auctionator, no own history (replaced 2026-11-19); without Auctionator no On Sale (replaced 2026-11-19). The crumb limit goes in a "Prices" section, not the On Sale area, because it changes profit numbers too. Dropped: a "cheapest 20%" average (a share of all supply is the wrong measure for crafting profit).
- Tests: 169 checks + 14 without Auctionator.

## 0.2-beta.0 (2026-11-17): money window, profit macro
- Money window and the "Create Profit Macro" button. The beta.0 release was replaced once to add the macro, before the author installed it.
- 0.1 stayed at rc.0 (no separate final; every release is a pre-release anyway). From 0.2 on, no alphas: betas add features, rc = fixes only (the author; replaced 2026-11-19 by three-part versions).
- Tests: 140 checks + 4 without Auctionator + an upgrade check.

## 0.1-rc.0 (2026-11-17): free bag slots split
- Blizzard's free-slot count on the backpack includes the reagent bag (seen in game). The reagent bag checkbox and the Blizzard-mirror checkbox were replaced by one "Free bag slots" dropdown; installs that had the reagent bag count start on "ProfitCraft + Blizzard". Saved-data version 2 (`reagentBagFreeSlots` -> `freeSlots`).
- Tests: 109 checks (103 + 4 without Auctionator + the settings upgrade).

## 2026-11-17: every release a pre-release
- Every release is a GitHub pre-release, finals included: one normal release stops WowUp's Stable channel from offering later pre-releases. Every commit of addon code is published (the author can only test through WowUp).

## 0.1-beta.1 (2026-11-14)
- Trainer and recipe item tooltips list each reagent with its price and source in front ("4 x Copper Bar   (AH) 3s 80c"); replaces the "No AH price: ..." line.
- Wording: "AH price" -> **"Auction price"**; reagent sources **"(AH)"** / **"(Vend)"**, in front of the amount, everywhere.
- First published as "0.1-beta.0a", then replaced by beta.1 at the author's request. Before it, the same code was published once more as a recreated beta.0 to test WowUp: no update offered, as predicted (WowUp decides by zip name).

## 0.1-beta.0 (2026-11-14): price warning banner
- Price warning banner (Auctionator missing / no prices / prices too old) and the age slider (Off, 1-4 days, default 2; whole days because Auctionator's price age counts whole days). The author: the addon works well enough to leave alpha; 0.1 is feature-complete, betas get fixes only and new features go to 0.2.
- Tests: 99 checks. Not seen in game at release: the banner and the slider.

## 0.1-alpha.5 (2026-11-14): trainer and recipe tooltips, BoP
- Disenchant tooltip lists what the item can disenchant into (keep it always shown); trainer and recipe item tooltips with reagent cost, AH price, profit per craft and craft-and-disenchant (`UI/RecipeTooltip.lua`); bind-on-pickup products get no sale profit anywhere ("BoP"), craft-and-disenchant still shown.
- Forever facts behind the tooltips: PsiLab 0.1-alpha.2 results (kept with the author's private data). Unchecked: recipes of professions the character doesn't have.
- All confirmed working in game by the author (2026-11-14). Tests: 84 checks.

## 2026-11-14: decisions
- No pre-filled vendor price table (no Forever source for buy prices found).
- Feeding our scan into Auctionator's data: not possible through its public API.
- Price sharing first noted (FEATURES.md).
- The shopping list must not interfere with Auctionator's crafting tools.

## 0.1-alpha.4 (2026-11-13): own disenchant estimate
- Auctionator's disenchant values are empty on Forever (its Retail code; DESIGN.md section 12). Decision: no separate addon; ProfitCraft builds its own estimate (`Disenchant.lua`). Essences at the better of lesser/greater. The disenchant tooltip line off by default for new installs (as in Auctionator).
- Confirmed working in game by the author (2026-11-14).

## 0.1-alpha.3 (2026-11-13)
- The side tab takes the next free slot **from the bottom** of the profession window's right edge (like What's Training's) instead of under Blizzard's profession tabs.
- Settings: a "Free slots on the backpack button (Blizzard)" checkbox mirroring Blizzard's `displayFreeBagSlots` (replaced in rc.0).
- Tests: 64 checks.

## 0.1-alpha.2 (2026-11-13)
- The side tab takes the next free slot under Blizzard's profession tabs (it overlapped What's Training's tab).
- Settings button in the panel's top-right corner; the bag window renamed "D/E Bags".
- Settings also in Blizzard's Options > AddOns, built from one option list (the approach Questie uses; reimplemented).

## 0.1-alpha.1 (2026-11-13): fixes after the author's first test
- Mode switch is a dropdown instead of a cycling button.
- Windows use Blizzard's current frame style (`ButtonFrameTemplate` with portrait; the first version used `BasicFrameTemplateWithInset`; the author asked for the current look).
- The recipe-details block moved to the bottom of the recipe details: it overlapped Auctionator's "To Craft" / "Profit" lines (the author's screenshots).
- A ProfitCraft side tab on the profession window; green "+" on profits.
- Disenchant lookup also tried Auctionator's item-link function (every item showed "not disenchantable"; replaced in alpha.4).

## 0.1-alpha.0 (2026-11-13): first release
- The 0.1 feature set (FEATURES.md): ranked profit list, recipe details, per craft / per stack, Auctionator prices, disenchant via Auctionator, `/pcraft`, debug mode. Added before the first install: the reagent bag free slots count and the settings window (brought forward from 0.3).
- Decided 2026-11-13: standalone with Auctionator optional; written from scratch (ForeverProfit and CraftProfit studied, not forked); slash command `/pcraft`; listing deposit left out of profit.
