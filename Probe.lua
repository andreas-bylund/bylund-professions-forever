local ADDON, ns = ...
-- Probe: what may an addon do on Forever's AH? Started only from the buttons in the Test tab, uses the search engine in Scan.lua.
--   1 recipe search with a category filter   2 many materials per search (SearchForItemKeys)   3 exact price ladder
--   4 the route model on those prices        5 buying a recipe (PlaceBid, own click and confirmation)
-- The results are saved in db.test.result.
local W, L = ns.W, ns.L
local Scan, Live, Prices = ns.Scan, ns.Live, ns.Prices
local Probe = {}
ns.Probe = Probe

local TIMEOUT, EXACT = Scan.TIMEOUT, 3
local job, found, buying = nil, nil, nil
local whenReady, clock, money = Scan.Ready, Scan.Clock, ns.Money

local function log(text)
  local t = ns.db.test.log
  t[#t + 1] = text
  while #t > 80 do table.remove(t, 1) end
  ns:Fire("TestChanged")
end
local function result(key, v) ns.db.test.result = ns.db.test.result or {}; ns.db.test.result[key] = v end

function Probe.Running() return job ~= nil end
function Probe.CanBuy() return Scan.AHOpen() and found ~= nil and buying == nil and not Scan.Busy() end

function Probe.Prof()
  local t = ns.db.test
  if not t.prof then t.prof = Live.Professions()[1].id end
  return t.prof
end
function Probe.SetProf(id) ns.db.test.prof = id; found = nil; ns:Fire("TestChanged") end

local function finish()
  Scan.End(job)
  job = nil
  ns:Fire("AHChanged")
end

-- ---------------------------------------------------------------- the tests
local testBrowse, testBulk, testExact, testRoute, testFind

function testBrowse(j)
  Scan.Recipes(j, function(s)
    result("browse", s)
    log(s.ok and L.R_BROWSE:format(s.found, s.of, j.name, s.secs, s.full and "" or L.R_NOT_FULL) or L.R_BROWSE_NONE:format(TIMEOUT))
    whenReady(j, testBulk)
  end)
end

function testBulk(j)
  Scan.Materials(j, function(stat)
    result("bulk", stat)
    log(stat.ok and L.R_BULK:format(stat.bulk, stat.of, stat.searches, stat.bulkSecs) or L.R_BULK_BAD:format(stat.err or L.NO_ANSWER))
    if stat.singles > 0 then log(L.R_SINGLES:format(stat.found - stat.bulk, stat.singles)) end
    if stat.none[1] then
      local names = {}
      for i, id in ipairs(stat.none) do names[i] = ns.Items[id].n end
      log(L.R_NONE:format(table.concat(names, ", ")))
    end
    local got = j.prices
    j.exact = {}
    for id in pairs(got) do j.exact[#j.exact + 1] = id end
    table.sort(j.exact, function(a, b)
      if got[a].n ~= got[b].n then return got[a].n > got[b].n end
      return a < b
    end)
    whenReady(j, testExact)
  end)
end

function testExact(j, i)
  i = i or 1
  local id = j.exact[i]
  if not id or i > EXACT then return testRoute(j) end
  local name, t0, bulk = ns.Items[id].n, clock(), j.prices[id].p
  Scan.One(j, id, j.prices[id].key, function(ladder, units, kind)
    if ladder[1] then
      log(L.R_EXACT:format(name, #ladder, units, money(ladder[1][1]), clock() - t0))
      if bulk ~= ladder[1][1] then log(L.R_EXACT_DIFF:format(money(bulk))) end
    else
      log(L.R_EXACT_NONE:format(name))
    end
    result("exact" .. i, { item = id, kind = kind, levels = #ladder, units = units, secs = clock() - t0, bulk = bulk })
    whenReady(j, function() testExact(j, i + 1) end)
  end)
end

function testRoute(j)
  local target = 300
  if j.skill >= target then
    log(L.R_ROUTE_SKIP:format(j.name))
  else
    local ms = debugprofilestop and debugprofilestop() or 0
    local ok, plan = pcall(ns.Planner.Route, j.prof, target)
    ms = (debugprofilestop and debugprofilestop() or 0) - ms
    if ok then
      log(L.R_ROUTE:format(j.name, j.skill, plan.reached, money(plan.pay), money(plan.back), plan.crafts, #plan.steps, math.floor(ms)))
      for _, st in ipairs(plan.steps) do
        if st.kind == "craft" then log(L.R_STEP:format(st.recipe.name, st.crafts, st.from, st.to)) end
      end
      if plan.stopped then log(L.R_ROUTE_STOP:format(plan.stoppedAt, L["STOP_" .. plan.stopped])) end
      result("route", { prof = j.prof, from = j.skill, to = plan.reached, pay = plan.pay, back = plan.back, crafts = plan.crafts, ms = ms })
    else
      log("|cffff4444" .. tostring(plan) .. "|r")
      result("route", { err = tostring(plan) })
    end
  end
  whenReady(j, testFind)
end

-- finds the cheapest recipe you do not know and gets the auction's id
function testFind(j)
  local list = {}
  for spell, r in pairs(ns.Recipes) do
    local s = r.p == j.prof and r.scroll and j.scrolls[r.scroll]
    if s and s.key and not Live.Known(spell) then list[#list + 1] = { item = r.scroll, p = s.p, key = s.key } end
  end
  table.sort(list, function(a, b) if a.p ~= b.p then return a.p < b.p end return a.item < b.item end)
  local pick = list[1]
  if not pick then log(L.R_FOUND_NONE); return finish() end
  Scan.One(j, pick.item, pick.key, function(_, _, kind)
    local best = kind == "item" and Scan.Cheapest(pick.key) or nil
    if best then
      found = { item = pick.item, auction = best.auctionID, price = best.buyoutAmount, name = ns.Items[pick.item].n }
      log(L.R_FOUND:format(found.name, money(found.price)))
    else
      log(L.R_FOUND_NONE)
    end
    result("find", { item = pick.item, kind = kind, price = best and best.buyoutAmount })
    finish()
  end)
end

function Probe.Run()
  if not Scan.AHOpen() then log(L.NEED_AH) return false end
  if Scan.Busy() or buying then log(L.BUSY) return false end
  ns.db.test.log, ns.db.test.result, found = {}, { build = ns.DATA_BUILD, at = ns.Now(), events = ns.failedEvents }, nil
  if #ns.failedEvents > 0 then log(L.R_EVENTS:format(table.concat(ns.failedEvents, ", "))) end
  local prof = Probe.Prof()
  local skill, cap = Live.Skill(prof)
  job = Scan.Begin({ prof = prof, name = ns.Professions[prof].n, skill = skill or 1, cap = cap or 75,
    onAbort = function() job = nil; log(L.ABORTED) end })
  whenReady(job, testBrowse)
  ns:Fire("AHChanged")
  return true
end

-- From the button: ask with the price, then buy exactly that auction. PlaceBid must come from a click (the Yes button).
function Probe.Buy()
  if not Probe.CanBuy() then log(L.NEED_AH) return false end
  local f = found
  W.Confirm(L.R_BUY_ASK:format(f.name, money(f.price)), function()
    if found ~= f or not Probe.CanBuy() then return end
    buying = f
    found = nil
    local ok, err = pcall(C_AuctionHouse.PlaceBid, f.auction, f.price)
    if not ok then Probe.BuyDone(false, tostring(err)) return end
    log(L.R_BUY_SENT)
    C_Timer.After(TIMEOUT, function() if buying == f then Probe.BuyDone(false, L.NO_ANSWER) end end)
  end)
  return true
end
function Probe.BuyDone(ok, err)
  local f = buying
  if not f then return end
  buying = nil
  result("buy", { ok = ok, item = f.item, price = f.price, err = err })
  log(ok and L.R_BUY_OK:format(f.name, money(f.price)) or L.R_BUY_FAIL:format(tostring(err)))
end
ns:On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(id) if buying and (id == nil or id == buying.auction) then Probe.BuyDone(true) end end)
ns:On("AUCTION_HOUSE_SHOW_ERROR", function(code) if buying then Probe.BuyDone(false, "error " .. tostring(code)) end end)

ns:On("AUCTION_HOUSE_CLOSED", function() found = nil end)
ns:On("AHChanged", function() ns:Fire("TestChanged") end)
ns:On("ScanProgress", function() ns:Fire("TestChanged") end)

-- ---------------------------------------------------------------- recipe data against the game
function Probe.CheckData()
  local T = C_TradeSkillUI
  local okI, info = pcall(function() return T.GetBaseProfessionInfo() end)
  local prof = okI and info and info.professionID
  if not (prof and ns.Professions[prof]) then log(L.NEED_PROF) return false end
  local okA, ids = pcall(T.GetAllRecipeIDs)
  local n, mats, grey, missing, diffs = 0, 0, 0, 0, {}
  for _, id in ipairs(okA and ids or {}) do
    local r = ns.Recipes[id]
    local okR, ri = pcall(T.GetRecipeInfo, id)
    local okS, sch = pcall(T.GetRecipeSchematic, id, false)
    if not r then
      if okR and ri and ri.learned then missing = missing + 1; diffs[#diffs + 1] = { id = id, name = ri.name, why = "missing" } end
    elseif okS and sch then
      n = n + 1
      local want, same, seen = {}, true, 0
      for i = 1, #r.r, 2 do want[r.r[i]] = r.r[i + 1] end
      for _, slot in ipairs(sch.reagentSlotSchematics or {}) do
        local first = slot.reagents and slot.reagents[1]
        if first and first.itemID and slot.required ~= false then
          seen = seen + 1
          if want[first.itemID] ~= slot.quantityRequired then same = false end
        end
      end
      if seen ~= #r.r / 2 then same = false end
      if not same then mats = mats + 1; diffs[#diffs + 1] = { id = id, name = r.n, why = "materials" } end
      local g = okR and ri and ri.maxTrivialLevel
      if r.x and g and g > 0 and g ~= r.x then grey = grey + 1; diffs[#diffs + 1] = { id = id, name = r.n, why = "grey", game = g, data = r.x } end
    end
  end
  log(L.R_CHECK:format(ns.Professions[prof].n, n, mats, grey, missing))
  local names = {}
  for i = 1, math.min(6, #diffs) do names[i] = tostring(diffs[i].name) .. " (" .. diffs[i].why .. ")" end
  if names[1] then log(L.R_CHECK_DIFF:format(table.concat(names, ", "))) end
  result("check" .. prof, { compared = n, mats = mats, grey = grey, missing = missing, diffs = diffs })
  return true
end
