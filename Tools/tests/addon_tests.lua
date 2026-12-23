-- The whole addon against a mocked game: loading in toc order, the window, the AH tests, the test purchase and the data check.
local mock = dofile(MOCK_PATH)
mock.install()
local pass, fail = 0, 0
local function check(c, msg) if c then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. msg) end end
_G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
_G.UnitFactionGroup = function() return "Horde" end
_G.UnitLevel = function() return 60 end
_G.GetServerTime = function() return mock.now() end
_G.IsPlayerSpell = function(s) return s == 2963 or s == 2387 end
_G.GetProfessions = function() return 1, nil end
_G.GetProfessionInfo = function() return "Tailoring", 1, 60, 75, 0, 0, 197 end
_G.C_Item.GetItemCount = function() return 0 end

-- AH: answers on the next tick
local bulkWorks, sold, bids, silent = true, true, {}, false
local results = {}
-- items not loaded give a key the bulk search does not find; 14047 is never found in bulk, 14342 is not for sale
local cached, loadWorks = {}, true
_G.C_Item.IsItemDataCachedByID = function(id) return cached[id] == true end
_G.C_Item.RequestLoadItemDataByID = function(id) if loadWorks then C_Timer.After(0.3, function() cached[id] = true end) end end
local function later(e, ...) local a = { ... }; if not silent then C_Timer.After(0.1, function() mock.fire(e, unpack(a)) end) end end
_G.C_AuctionHouse = {
  IsThrottledMessageSystemReady = function() return true end,
  MakeItemKey = function(id) return { itemID = id } end,
  HasFullBrowseResults = function() return true end,
  RequestMoreBrowseResults = function() end,
  GetBrowseResults = function() return results end,
  SendBrowseQuery = function(q)
    assert(q.itemClassFilters[1].classID == 9 and q.itemClassFilters[1].subClassID == 2, "tailoring filter")
    results = {}
    for _, r in pairs(NS.Recipes) do
      if r.p == 197 and r.scroll then results[#results + 1] = { itemKey = { itemID = r.scroll }, minPrice = r.scroll % 900 + 100, totalQuantity = 2 } end
    end
    later("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  end,
  SearchForItemKeys = function(keys)
    if not bulkWorks then error("blocked") end
    assert(#keys <= 50, "chunk size")
    results = {}
    for _, k in ipairs(keys) do
      if cached[k.itemID] and k.itemID ~= 14047 and k.itemID ~= 14342 then results[#results + 1] = { itemKey = k, minPrice = k.itemID % 97 + 3, totalQuantity = 500 } end
    end
    later("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  end,
  SendSearchQuery = function(key)
    local it = NS.Items[key.itemID]
    if key.itemID == 14342 then return end
    if it.st then later("COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID) else later("ITEM_SEARCH_RESULTS_UPDATED", key) end
  end,
  GetNumCommoditySearchResults = function() return 2 end,
  GetCommoditySearchResultInfo = function(id, i) return { unitPrice = id % 97 + 2 + i, quantity = 100 } end,
  GetNumItemSearchResults = function() return 2 end,
  GetItemSearchResultInfo = function(key, i) return { auctionID = 70 + i, buyoutAmount = i == 1 and 400 or 300 } end,
  PlaceBid = function(id, amount) bids[#bids + 1] = { id, amount }; if sold then later("AUCTION_HOUSE_PURCHASE_COMPLETED", id) else later("AUCTION_HOUSE_SHOW_ERROR", 4) end end,
}

_G.BylundProfessionsDB = { version = 1, chars = { old = true } }   -- saved by 0.5.0
local ns = {}
_G.NS = ns
for raw in io.lines(ADDON_DIR .. "/BylundProfessions.toc") do
  local line = raw:gsub("%s+$", "")
  if line ~= "" and not line:match("^#") then assert(loadfile(ADDON_DIR .. "/" .. line:gsub("\\", "/")))("BylundProfessions", ns) end
end
local function run(s) for _ = 1, math.ceil(s / 0.1) do mock.advance(0.1) end end
mock.fire("ADDON_LOADED", "BylundProfessions"); mock.fire("PLAYER_LOGIN")
check(BylundProfessionsDB.version == 3 and BylundProfessionsDB.chars.old == nil, "old beta data is replaced")
check(ns.minimap and not (ns.UI.frame and ns.UI.frame:IsShown()), "window does not open by itself")
ns.db.settings.debug = true
check(ns.db.settings.mode == "rounds" and ns.db.settings.round == 50, "shopping in rounds is the default")
ns.db.settings.mode = "once"
ns.UI_Plan.view = "plan"
ns.UI:Toggle()
check(ns.UI.frame:IsShown(), "window opens")
check(ns.UI.tabs:Current() == "plan", "opens on the plan")
ns.UI.tabs:Show("test")
local page = ns.UI.tabs.pages.test
local api = page and (page.api or page)
if not (api and api.run) then api = ns.UI_Test.Build(CreateFrame("Frame")) end
local function text() return table.concat(ns.db.test.log, "\n") end
check(ns.Probe.Prof() == 197, "starts on a profession you have")
check(ns.Probe.Run() == false and text():find("Open the Auction House", 1, true), "needs the AH")

mock.fire("AUCTION_HOUSE_SHOW"); run(0.5); api.Refresh()
check(api.run:IsEnabled() and not api.buy:IsEnabled(), "run enabled, buy not yet")
mock.click(api.run); run(20)
local R = ns.db.test.result
print(text())
check(not ns.Probe.Running(), "finished")
check(R.browse.ok and R.browse.found == R.browse.of and R.browse.found > 100, "recipes priced")
check(R.bulk.ok and R.bulk.bulk == R.bulk.of - 2 and R.bulk.cachedBefore == 0 and R.bulk.cachedAfter == R.bulk.of, "items loaded, then priced in chunks")
check(R.bulk.found == R.bulk.of - 1 and ns.Prices.Market().prices[14047] and ns.Prices.Market().prices[14047].ladder, "what bulk missed is found one by one")
check(#R.bulk.none == 1 and R.bulk.none[1] == 14342 and not ns.Prices.Market().prices[14342] and text():find("Not for sale: Mooncloth", 1, true), "not for sale is named")
check(R.exact1.levels == 2 and R.exact3.levels == 2, "exact ladders")
check(R.route and not R.route.err and R.route.to == 300 and R.route.pay > 0, "route planned: " .. tostring(R.route and R.route.err))
check(R.find.price == 300 and #bids == 0, "cheapest auction found, nothing bought")
api.Refresh()
check(api.buy:IsEnabled(), "buy enabled")
mock.click(api.buy)
check(#bids == 0 and mock.lastPopup, "asks before buying")
mock.cancelPopup(); check(#bids == 0, "no means no")
mock.click(api.buy); mock.acceptPopup(); run(1)
check(#bids == 1 and bids[1][1] == 72 and bids[1][2] == 300, "bids the buyout on that auction")
check(ns.db.test.result.buy.ok == true and not ns.Probe.CanBuy(), "purchase confirmed once")

-- failure paths
bulkWorks = false; sold = false
mock.click(api.run); run(60)
check(ns.db.test.result.bulk.ok == false and text():find("one by one", 1, true), "bulk search blocked is reported")
check(ns.db.test.result.bulk.found == ns.db.test.result.bulk.of - 1, "still prices everything one by one")
api.Refresh(); mock.click(api.buy); mock.acceptPopup(); run(1)
check(ns.db.test.result.buy.ok == false and text():find("error 4", 1, true), "failed purchase is reported")
silent, bulkWorks = true, true
mock.click(api.run); run(400)
check(not ns.Probe.Running() and ns.db.test.result.browse.ok == false, "no answers: ends by timeout")
silent = false
cached, loadWorks = {}, false
mock.click(api.run); run(120)
check(ns.db.test.result.bulk.pass1 == 0 and ns.db.test.result.bulk.found == ns.db.test.result.bulk.of - 1, "items that never load are still priced")
mock.click(api.run); run(0.05); mock.fire("AUCTION_HOUSE_CLOSED"); run(20)
check(not ns.Probe.Running() and text():find("closed", 1, true), "closing the AH stops the test")

-- ---------------------------------------------------------------- the Plan tab
local function plan() return ns.UI.tabs:Page("plan") end
ns.db.market = {}; ns.Planner.Dirty()
cached, loadWorks = {}, true
local prices = {}                    -- [item] = ladder; otherwise 1000 at the bulk price
C_AuctionHouse.GetNumCommoditySearchResults = function(id) return prices[id] and #prices[id] or 1 end
C_AuctionHouse.GetCommoditySearchResultInfo = function(id, i)
  local l = prices[id] and prices[id][i] or { id % 97 + 3, 1000 }
  return { unitPrice = l[1], quantity = l[2] }
end
ns.UI.tabs:Show("plan"); run(0.3)
local p = plan()
check(p.status:GetText() == ns.L.PLAN_NOSCAN and not p.scan:IsEnabled() and not p.sum:IsShown() and not p.runPage:IsShown(), "no scan: no invented numbers")
check(p.empty:GetText():find("Tailoring", 1, true) ~= nil, "says what to do")
local sent = 0
local oldBuyCount = #bids
mock.fire("AUCTION_HOUSE_SHOW"); run(0.3)
check(p.scan:IsEnabled(), "scan enabled at the AH")
mock.click(p.scan); run(0.2)
check(not p.scan:IsEnabled() and p.status:GetText():find("Scanning", 1, true), "shows progress")
check(ns.Probe.Run() == false, "test and scan do not run at once")
run(60)
check(not ns.Scan.Busy() and ns.Scan.Failed() == nil, "scan finished: " .. tostring(ns.Scan.Failed()))
local res = ns.Planner.Compute()
check(res.state == "ok" and res.plan.reached == 300 and res.rough == 0, "route to 300 with exact prices, rough " .. tostring(res.rough))
check(#bids == oldBuyCount, "scanning buys nothing")
check(p.sum:IsShown() and p.sum.line:GetText():find(ns.Money(res.plan.pay), 1, true) and p.styles[2].badge:GetText() == ns.Money(res.plan.pay - res.plan.back) and p.styles[2]:IsShown(), "totals shown")
local total = 0
for _, e in ipairs(res.shop) do total = total + e.cost; check(e.cost and e.qty > 0 and e.item, "shop row complete") end
check(math.abs(total + (res.plan.rankCost) + (function() local f = 0 for _, st in ipairs(res.plan.steps) do
  if st.kind == "learn" and st.recipe.src == "trainer" then f = f + st.cost end end return f end)() - res.plan.safePay) < 1, "shopping list + trainer = price with margin")
check(p.route.rows[1]:IsShown() and p.route.rows[1].title:GetText() ~= "", "route rows")
for _, st in ipairs(res.plan.steps) do
  local a, b, c = ns.UI_Plan.StepText(st, res)
  check(a and b and c and not (a .. b .. c):find("nil", 1, true), "step text")
end
print(p.status:GetText())
for i = 1, 6 do if p.route.rows[i] and p.route.rows[i]:IsShown() then print(p.route.rows[i].title:GetText() .. " | " .. p.route.rows[i].sub:GetText() .. " | " .. p.route.rows[i].badge:GetText()) end end
for i = 1, 4 do if p.shop.rows[i] and p.shop.rows[i]:IsShown() then print(p.shop.rows[i].title:GetText() .. " | " .. p.shop.rows[i].sub:GetText() .. " | " .. p.shop.rows[i].badge:GetText()) end end

-- the target: the slider and the box
do
  local n, real = 0, ns.Model.Plan
  ns.Model.Plan = function(...) n = n + 1; return real(...) end
  for v = 299, 120, -1 do p.slider:GetScript("OnValueChanged")(p.slider, v, true); mock.advance(0.02) end
  check(n == 0 and p.box:GetText() == "120" and p.sum:GetAlpha() < 1, "dragging only moves the number: " .. n .. " calculations")
  p.slider:GetScript("OnMouseUp")(p.slider); run(1)
  check(n == 3 and p.sum:GetAlpha() == 1, "one calculation per route when you let go: " .. n)
  ns.Model.Plan = real
end
check(ns.Planner.Compute().target == 120 and ns.Planner.Compute().plan.reached == 120 and p.box:GetText() == "120", "slider sets the goal")
p.slider:GetScript("OnValueChanged")(p.slider, 290, false); run(1)
check(ns.Planner.Compute().target == 120, "the addon moving the slider is not a choice")
p.box:SetText("5000"); p.box:GetScript("OnEnterPressed")(p.box); run(1)
check(ns.Planner.Compute().target == 300 and p.box:GetText() == "300", "goal is capped at 300")
p.box:SetText("10"); p.box:GetScript("OnEnterPressed")(p.box); run(1)
check(ns.Planner.Compute().target == 61, "goal is never below your skill")
p.box:SetText("200"); p.box:GetScript("OnEnterPressed")(p.box); run(1)

-- rule out a recipe
local before = ns.Planner.Compute()
local pick, row
for i, rw in ipairs(p.route.rows) do if rw:IsShown() and rw.entry.kind == "craft" then pick, row = rw.entry.recipe, rw break end end
row:GetScript("OnClick")(row, "LeftButton")
check(not ns.W.IsPopupShown(), "left click does nothing")
row:GetScript("OnClick")(row, "RightButton")
check(ns.W.IsPopupShown(), "right click opens the menu")
ns.W.ClosePopup()
ns.Planner.Block(197, pick.id, true); run(0.3)
local after = ns.Planner.Compute()
local used = false
for _, st in ipairs(after.plan.steps) do if st.recipe and st.recipe.id == pick.id then used = true end end
check(not used and after.plan.net >= before.plan.net - 100, "blocked recipe is gone and the route is not cheaper")
check(p.options:GetText() == "Options (2)", "shows that something is chosen: " .. p.options:GetText())
p.options:GetScript("OnClick")(p.options); check(ns.W.IsPopupShown(), "the options open"); ns.W.ClosePopup()
local listed; for _, e in ipairs((p.Options())) do if e.text == pick.name and e.onClick then listed = true end end
check(listed, "left out recipes are in the options")
ns.Planner.UnblockAll(197); run(0.3)
check(p.options:GetText() == "Options (1)" and math.abs(ns.Planner.Compute().plan.net - before.plan.net) < 1, "unblocking gives the same route back")

-- shopping in rounds
do
  local all = ns.Planner.Compute()
  ns.db.settings.mode = "rounds"; ns.Planner.Dirty(); ns.Planner.SetTarget(300); run(0.3)
  local rs = ns.Planner.Compute()
  local list = rs.plan.rounds
  check(#list >= 4 and list[1].from == 60 and list[#list].to == 300, "rounds cover the route: " .. #list)
  for i, x in ipairs(list) do
    check(i == 1 or x.from == list[i - 1].to, "rounds follow each other")
    check(x.to - x.from >= 25 and x.to - x.from <= 76, "a round is about 50 points: " .. x.to - x.from)
  end
  for _, st in ipairs(rs.plan.steps) do
    local x = list[st.round]
    check(x and (st.kind ~= "craft" or (st.from >= x.from and st.to <= x.to)), "every step is inside its round")
  end
  check(rs.shopTotal < rs.plan.pay / 2, "the first list is only a part")
  check(p.shopNote:GetText():find("Round 1 of " .. #list, 1, true), "says which round: " .. p.shopNote:GetText())
  local more
  for _, e in ipairs(p.shop.entries) do if e.more then more = e end end
  check(more and more.at == list[2].from and more.more == #list - 1, "says that more is coming")
  ns.db.settings.mode = "once"; ns.Planner.Dirty(); ns.Planner.SetTarget(200); run(0.3)
  check(ns.Planner.Compute().plan.rounds == nil and math.abs(ns.Planner.Compute().plan.net - all.plan.net) < 1, "all at once as before")
end

-- the three routes
do
  local P = ns.Planner
  check(P.Style() == "balanced", "balanced is the standard")
  P.Dirty(); run(0.3); p.Refresh()
  check(p.styles[1].sub:GetText() == ns.L.STYLE_WAIT and p.styles[2].sub:GetText() ~= ns.L.STYLE_WAIT, "the chosen route is there at once, the others follow")
  -- a clock that runs: the work is spread over many frames
  local ms, frames, tick = 0, 0, C_Timer.After
  _G.debugprofilestop = function() ms = ms + 0.5; return ms end
  C_Timer.After = function(s, fn) if s == 0 then frames = frames + 1 end return tick(s, fn) end
  P.Dirty(); local rs = P.Compute(); P.Compare(rs)
  for _ = 1, 5000 do if rs.alts then break end mock.advance(0.02) end
  C_Timer.After, _G.debugprofilestop = tick, nil
  local a, asked = rs.alts, 0
  P.Compare(rs, function() asked = asked + 1 end)
  local gone = {}; for k, v in pairs(rs) do gone[k] = v end; gone.alts, gone.waiting = nil, nil      -- replaced while it works
  P.Compare(gone, function() asked = asked + 1 end); run(0.2)
  check(asked == 2 and gone.alts == nil, "whoever waits for the comparison always gets an answer")
  check(a and frames > 10, "worked out in small parts: " .. frames)
  check(a.cheapest.net <= a.balanced.net and a.cheapest.net <= a.fastest.net, "cheapest costs the least")
  check(P.Effort(a.fastest) <= P.Effort(a.balanced) and P.Effort(a.fastest) <= P.Effort(a.cheapest), "fastest is the least work")
  print(("three routes: %s %d crafts, %s %d crafts, %s %d crafts"):format(ns.Money(a.cheapest.net), a.cheapest.crafts, ns.Money(a.balanced.net), a.balanced.crafts, ns.Money(a.fastest.net), a.fastest.crafts))
  run(0.5); p.Refresh()
  for i, k in ipairs(P.STYLES) do
    check(p.styles[i].badge:GetText() == ns.Money(a[k].net) and p.styles[i].sub:GetText():find(a[k].crafts .. " crafts", 1, true), "card " .. k)
  end
  local n, real = 0, ns.Model.Plan
  ns.Model.Plan = function(...) n = n + 1; return real(...) end
  mock.click(p.styles[1]); mock.advance(0.3)
  check(n == 0 and P.Style() == "cheapest" and P.Compute().plan == a.cheapest and p.sum.line:GetText():find(ns.Money(a.cheapest.pay), 1, true), "a click changes the route at once")
  ns.Model.Plan = real
  P.SetStyle("balanced"); P.Dirty(); run(0.3)
  check(P.Style() == "balanced" and P.State().style == nil, "and back")
end

-- too few for sale
local mat = ns.Planner.Compute().plan.safeBuy
for _, b in ipairs(mat) do if not ns.Items[b.item].v then prices[b.item] = { { 1, 1 } } end end
mock.click(p.scan); run(90)
prices = {}
do
  local m = ns.Prices.Market().prices
  local keep = m[2592]
  m[2592] = { p = 10, n = 5 }
  local c, s = ns.Prices.Cost(2592, 8)
  check(c == 50 + 3 * 15 and s == 3, "too few for sale costs more and is reported")
  m[2592] = keep
  check(ns.Prices.Cost(999999, 1) == nil, "an unknown price is never free")
end
check(ns.Planner.Compute().rough == 0, "exact prices after the second scan")

-- a lower level stops the route, with the reason
_G.UnitLevel = function() return 12 end
ns.Planner.SetTarget(300); run(0.3)
check(p.status:GetText():find("level 20", 1, true) ~= nil, "level stop: " .. p.status:GetText())
_G.UnitLevel = function() return 60 end

-- old prices, another faction, a profession you do not have
ns.Planner.Dirty(); ns.Prices.Scan(197).at = ns.Now() - 7200; p.Refresh()
check(p.status:GetText():find("old", 1, true) ~= nil, "old prices are flagged")
_G.UnitFactionGroup = function() return "Alliance" end
p.OnShow()
check(p.status:GetText() == ns.L.PLAN_NOSCAN_AH, "the other faction has its own prices")
_G.UnitFactionGroup = function() return "Horde" end
ns.Planner.SetProf(171); run(0.3)
check(ns.Planner.Compute().skill == 1 and not ns.Planner.Compute().learned and p.empty:GetText():find("Alchemy", 1, true), "a profession you do not have")
silent = true
mock.click(p.scan); run(400)
check(not ns.Scan.Busy() and ns.Scan.Failed() == ns.L.SCAN_NO_ANSWER and not ns.Prices.Scan(171), "no answers: says so, saves no scan")
silent = false
C_AuctionHouse.SendBrowseQuery = function() results = {}; later("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end
mock.click(p.scan); run(90)
check(ns.Planner.Compute().state == "ok" and p.route.rows[1].title:GetText() == "Learn Alchemy", "plans from 1 and starts at the trainer")
mock.click(p.scan); run(0.2); mock.fire("AUCTION_HOUSE_CLOSED"); run(20)
check(not ns.Scan.Busy() and p.status:GetText() == ns.L.SCAN_ABORTED, "closing the AH stops the scan")
_G.GetProfessionInfo = function() return "Tailoring", 1, 300, 300, 0, 0, 197 end
ns.Planner.SetProf(197); mock.fire("SKILL_LINES_CHANGED"); run(2)
check(ns.Planner.Compute().state == "done" and not p.scan:IsEnabled(), "300 is done")
_G.GetProfessionInfo = function() return "Tailoring", 1, 60, 75, 0, 0, 197 end

-- upgrade from 2.0.1
do
  local new = ns.db
  ns.db = nil
  _G.BylundProfessionsDB = { version = 2, scrolls = { [1] = {} }, prices = {}, tab = "test", window = { w = 760, h = 460 }, test = { log = { "kept" }, prof = 171 }, minimap = { hide = false, angle = 12 } }
  ns.InitDB()
  check(ns.db.version == 3 and ns.db.tab == "plan" and ns.db.window.w == 860 and ns.db.scrolls == nil, "2.0.1 is upgraded")
  check(ns.db.test.log[1] == "kept" and ns.db.minimap.angle == 12, "the rest is kept")
  ns.db, _G.BylundProfessionsDB = new, new
end

-- recipe data against the profession window
_G.C_TradeSkillUI = {
  GetBaseProfessionInfo = function() return { professionID = 197 } end,
  GetAllRecipeIDs = function() return { 2963, 2387, 5 } end,
  GetRecipeInfo = function(id) return { learned = true, name = "R" .. id, maxTrivialLevel = id == 2387 and 99 or 50 } end,
  GetRecipeSchematic = function(id)
    if id == 2963 then return { reagentSlotSchematics = { { reagents = { { itemID = 2589 } }, quantityRequired = 2, required = true } } } end
    return { reagentSlotSchematics = {} }
  end }
ns.Probe.CheckData()
local c = ns.db.test.result.check197
check(c.compared == 2 and c.mats == 1 and c.grey == 1 and c.missing == 1, "data check counts")
check(#ns.failedEvents == 0, "events registered")
for _, l in ipairs(mock.prints) do if l:find("ff4444", 1, true) then check(false, "error printed: " .. l) end end
print(("addon: %d passed, %d failed"):format(pass, fail))
return fail == 0
