local ADDON, ns = ...
-- Scan: the search engine for the AH (one query at a time) and the price scan for a profession. Only searches, never buys.
--   Scan.Run()  1 all recipes of the profession (category filter)  2 all materials, many per search  3 exact price ladders
--               for what the route buys; a new route is calculated and new materials searched until it has only exact prices
-- The engine is shared with Probe.lua: Begin/Ready/End and the steps Recipes, Materials, One.
local W, L = ns.W, ns.L
local Prices, Live = ns.Prices, ns.Live
local Scan = {}
ns.Scan = Scan

local TIMEOUT, CHUNK = 8, 50
local SINGLE_TIMEOUT = 2.5     -- s; an item without auctions never answers, one with auctions took 0.13 s
local LOAD_WAIT = 4            -- s to wait for the game to load the items
local EXACT_ROUNDS = 5
Scan.TIMEOUT = TIMEOUT
Scan.MAX = ns.Planner.MAX
local ahOpen, job = false, nil

function Scan.AHOpen() return ahOpen end
function Scan.Busy() return job ~= nil end
function Scan.Clock() return GetTime and GetTime() or 0 end
local clock = Scan.Clock

function Scan.Sorts()
  local o = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
  return { { sortOrder = o, reverseSort = false } }
end

-- new job j = { prof, skill, onAbort }, nil if the AH is closed or a job is already running
function Scan.Begin(j)
  if not ahOpen or job then return nil end
  job = j
  return j
end
function Scan.End(j) if job == j then job = nil end end

-- runs fn(j) when the AH accepts queries again, if the same job is still current
function Scan.Ready(j, fn)
  if job ~= j then return end
  local ok, ready = pcall(C_AuctionHouse.IsThrottledMessageSystemReady)
  if ok and not ready then C_Timer.After(0.2, function() Scan.Ready(j, fn) end) return end
  fn(j)
end
local whenReady = Scan.Ready

-- waits for an answer: done(answer) runs once, done(nil) on timeout
local function await(j, kind, id, done, timeout)
  local w = { kind = kind, id = id }
  function w.finish(ok) if j.wait == w then j.wait = nil; done(ok) end end
  function w.arm()
    w.seq = (w.seq or 0) + 1
    local seq = w.seq
    C_Timer.After(timeout or TIMEOUT, function() if job == j and w.seq == seq then w.finish(nil) end end)
  end
  j.wait = w
  w.arm()
end

local function readBrowse(into, wanted)
  local ok, list = pcall(C_AuctionHouse.GetBrowseResults)
  if not ok or type(list) ~= "table" then return end
  for _, r in ipairs(list) do
    local id = r.itemKey and r.itemKey.itemID
    if id and wanted[id] and r.minPrice and r.minPrice > 0 and (r.totalQuantity or 0) > 0 then
      local old = into[id]
      if not old or r.minPrice <= old.p then into[id] = { p = r.minPrice, n = r.totalQuantity, key = r.itemKey } end
    end
  end
end

local function onBrowse()
  local w = job and job.wait
  if not w or w.kind ~= "browse" then return end
  local ok, full = pcall(C_AuctionHouse.HasFullBrowseResults)
  if ok and full == false and (w.pages or 0) < 40 then
    w.pages = (w.pages or 0) + 1
    w.arm()
    pcall(C_AuctionHouse.RequestMoreBrowseResults)
    return
  end
  job.full = not (ok and full == false)
  w.finish(true)
end
ns:On("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", onBrowse)
ns:On("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", onBrowse)
ns:On("AUCTION_HOUSE_BROWSE_FAILURE", function() local w = job and job.wait; if w and w.kind == "browse" then w.finish(nil) end end)
ns:On("COMMODITY_SEARCH_RESULTS_UPDATED", function(id) local w = job and job.wait; if w and w.kind == "item" and w.id == id then w.finish("commodity") end end)
ns:On("ITEM_SEARCH_RESULTS_UPDATED", function(key) local w = job and job.wait; if w and w.kind == "item" and type(key) == "table" and key.itemID == w.id then w.finish("item") end end)

ns:On("AUCTION_HOUSE_SHOW", function() ahOpen = true; ns:Fire("AHChanged") end)
ns:On("AUCTION_HOUSE_CLOSED", function()
  ahOpen = false
  local j = job
  job = nil
  if j and j.onAbort then j.onAbort(j) end
  ns:Fire("AHChanged")
end)

-- ---------------------------------------------------------------- the steps
-- Prices of all recipes of the profession. done({ ok, found, of, secs, full }); j.scrolls = { [item] = { p, n, key } }
function Scan.Recipes(j, done)
  local wanted, total, t0 = {}, 0, clock()
  for _, r in pairs(ns.Recipes) do
    if r.p == j.prof and r.scroll and not r.bop and not wanted[r.scroll] then wanted[r.scroll] = true; total = total + 1 end
  end
  await(j, "browse", nil, function(ok)
    local got, n, m = {}, 0, Prices.Market()
    if ok then
      readBrowse(got, wanted)
      for id in pairs(wanted) do m.scrolls[id] = nil end
    end
    for id, v in pairs(got) do n = n + 1; m.scrolls[id] = { p = v.p, n = v.n, at = ns.Now(), lvl = v.key.itemLevel, suf = v.key.itemSuffix } end
    j.scrolls = got
    done({ ok = ok and true or false, found = n, of = total, secs = clock() - t0, full = j.full })
  end)
  local sent = pcall(C_AuctionHouse.SendBrowseQuery, { searchString = "", sorts = Scan.Sorts(), filters = {},
    itemClassFilters = { { classID = 9, subClassID = ns.Professions[j.prof].sub } } })
  if not sent then j.wait.finish(nil) end
end

-- reads the answer to a search: ladder and count for sale (empty ladder = nothing for sale). Your own goods do not count.
local function readItem(id, kind, key)
  local ladder, units = {}, 0
  local A = C_AuctionHouse
  local function add(price, qty)
    if price and qty > 0 then units = units + qty; ladder[#ladder + 1] = { price, qty } end
  end
  if kind == "commodity" then
    local ok, n = pcall(A.GetNumCommoditySearchResults, id)
    for k = 1, ok and n or 0 do
      local ok2, r = pcall(A.GetCommoditySearchResultInfo, id, k)
      if ok2 and r then add(r.unitPrice, (r.quantity or 0) - (r.numOwnerItems or 0)) end
    end
  elseif kind == "item" then
    local ok, n = pcall(A.GetNumItemSearchResults, key)
    for k = 1, ok and n or 0 do
      local ok2, r = pcall(A.GetItemSearchResultInfo, key, k)
      if ok2 and r and not r.containsOwnerItem then add(r.buyoutAmount, r.quantity or 1) end
    end
  end
  table.sort(ladder, function(a, b) return a[1] < b[1] end)
  return ladder, units
end

-- the cheapest auction with a buyout in the latest answer, never your own (nor one from another of your characters)
function Scan.Cheapest(key)
  local best
  local ok, n = pcall(C_AuctionHouse.GetNumItemSearchResults, key)
  for k = 1, ok and n or 0 do
    local ok2, r = pcall(C_AuctionHouse.GetItemSearchResultInfo, key, k)
    if ok2 and r and r.buyoutAmount and r.auctionID and not r.containsOwnerItem and not r.containsAccountItem
      and (not best or r.buyoutAmount < best.buyoutAmount) then best = r end
  end
  return best
end

-- Searches for one item and saves the ladder. key = the key from the bulk search if there is one. done(ladder, count, kind)
function Scan.One(j, id, key, done)
  local ok = true
  if not key then ok, key = pcall(C_AuctionHouse.MakeItemKey, id) end
  await(j, "item", id, function(kind)
    local ladder, units = readItem(id, kind, key)
    if ladder[1] then Prices.Market().prices[id] = { p = ladder[1][1], n = units, at = ns.Now(), ladder = ladder } end
    done(ladder, units, kind)
  end, SINGLE_TIMEOUT)
  if not (ok and key and pcall(C_AuctionHouse.SendSearchQuery, key, Scan.Sorts(), false)) then j.wait.finish(nil) end
end

-- Asks the game to load the items and waits. A key for an item that is not loaded does not match in SearchForItemKeys
-- (2026-12-23: 12 of 28 without loading, 28 of 28 with). done(items loaded before, after).
local function loadItems(j, ids, done)
  local function cached()
    local n = 0
    for _, id in ipairs(ids) do
      local ok, v = pcall(C_Item.IsItemDataCachedByID, id)
      if not ok or v then n = n + 1 end
    end
    return n
  end
  local before, t0 = cached(), clock()
  for _, id in ipairs(ids) do pcall(C_Item.RequestLoadItemDataByID, id) end
  local function poll()
    if job ~= j then return end
    local n = cached()
    if n >= #ids or clock() - t0 > LOAD_WAIT then return done(before, n) end
    C_Timer.After(0.2, poll)
  end
  poll()
end

-- Prices of all materials between j.skill and 300: many per search, once more for what is missing, and finally
-- one by one. Only when the single search is empty too does the item count as "not for sale".
-- done({ ok, of, pass1, bulk, bulkSecs, singles, found, none = { id }, searches, secs, err }); j.prices = { [id] = { p, n, key } }
function Scan.Materials(j, done)
  local ids = ns.Catalog.Materials(ns.Planner.Recipes(j.prof, j.skill), j.skill, Scan.MAX)
  local t0, got, wanted, err = clock(), {}, {}, nil
  local stat = { of = #ids, searches = 0, pass1 = 0, none = {} }
  for _, id in ipairs(ids) do wanted[id] = true end
  j.prices = got
  local function count() local n = 0; for _ in pairs(got) do n = n + 1 end return n end
  local function missing()
    local m = {}
    for _, id in ipairs(ids) do if not got[id] then m[#m + 1] = id end end
    return m
  end
  local function finish()
    local m = Prices.Market()
    for _, id in ipairs(stat.none) do m.prices[id] = nil end
    stat.found, stat.secs, stat.err = count(), clock() - t0, err
    stat.ok = stat.bulk > 0
    done(stat)
  end
  local function singles()
    local m = Prices.Market()
    for id, v in pairs(got) do m.prices[id] = { p = v.p, n = v.n, at = ns.Now() } end
    stat.bulk, stat.bulkSecs = count(), clock() - t0
    local left = missing()
    stat.singles = #left
    local function one(i)
      local id = left[i]
      if not id then return finish() end
      if j.onStep then j.onStep("single", i, #left) end
      Scan.One(j, id, nil, function(ladder, units)
        if ladder[1] then got[id] = { p = ladder[1][1], n = units } else stat.none[#stat.none + 1] = id end
        whenReady(j, function() one(i + 1) end)
      end)
    end
    whenReady(j, function() one(1) end)
  end
  local function bulk(list, after)
    local function chunk(from)
      if from > #list then return after() end
      local keys = {}
      for i = from, math.min(#list, from + CHUNK - 1) do
        local ok, key = pcall(C_AuctionHouse.MakeItemKey, list[i])
        if ok and key then keys[#keys + 1] = key end
      end
      await(j, "browse", nil, function(ok)
        if not ok then err = err or L.NO_ANSWER; return after() end
        readBrowse(got, wanted)
        whenReady(j, function() chunk(from + CHUNK) end)
      end)
      stat.searches = stat.searches + 1
      local ok, e = pcall(C_AuctionHouse.SearchForItemKeys, keys, Scan.Sorts())
      if not ok then err = tostring(e); j.wait.finish(nil) end
    end
    chunk(1)
  end
  loadItems(j, ids, function(before, after)
    stat.cachedBefore, stat.cachedAfter = before, after
    whenReady(j, function()
      bulk(ids, function()
        stat.pass1 = count()
        local m = missing()
        if err or #m == 0 then return singles() end
        whenReady(j, function() bulk(m, singles) end)
      end)
    end)
  end)
end

-- ---------------------------------------------------------------- the scan for the Plan tab
local progress, failed
function Scan.Progress() return progress end      -- text while a scan is running, otherwise nil
function Scan.Failed() return failed end          -- text about the latest scan if it did not finish
local function setProgress(text) progress = text; ns:Fire("ScanProgress") end

function Scan.Run()
  local P = ns.Planner
  local prof = P.Prof()
  if ns.Route.Get(prof) then return false end
  local j = Scan.Begin({ prof = prof, skill = (Live.Skill(prof)) or 1 })
  if not j then return false end
  failed = nil
  local function stop(why)
    failed = why
    Scan.End(j)
    P.Dirty()
    setProgress(nil)
  end
  j.onAbort = function() stop(L.SCAN_ABORTED) end
  j.onStep = function(_, i, n) setProgress(L.SCAN_SINGLE:format(i, n)) end
  setProgress(L.SCAN_RECIPES)

  local noRecipes, tried = false, {}
  local function exact(round)
    P.Dirty()
    local res = P.Compute(prof)
    P.Compare(res, function()              -- exact prices for all three routes, otherwise they are not compared fairly
      if job ~= j then return end
      local list = {}
      for _, plan in pairs(res.alts or { res.plan }) do
        for _, b in ipairs(plan.safeBuy) do
          local p = Prices.Get(b.item)
          if p and not p.ladder and not tried[b.item] then list[#list + 1] = b.item; tried[b.item] = true end
        end
      end
      if #list == 0 or round > EXACT_ROUNDS then return stop(nil) end
      local function one(i)
        if not list[i] then return exact(round + 1) end
        setProgress(L.SCAN_EXACT:format(i, #list))
        Scan.One(j, list[i], j.prices[list[i]] and j.prices[list[i]].key, function() whenReady(j, function() one(i + 1) end) end)
      end
      one(1)
    end)
  end

  whenReady(j, function()
    Scan.Recipes(j, function(r)
      noRecipes = not r.ok
      setProgress(L.SCAN_MATERIALS)
      whenReady(j, function()
        Scan.Materials(j, function(m)
          if m.of > 0 and m.found == 0 then return stop(L.SCAN_NO_ANSWER) end
          Prices.Market().scans[prof] = { at = ns.Now(), from = j.skill, noRecipes = noRecipes or nil }
          whenReady(j, function() exact(1) end)
        end)
      end)
    end)
  end)
  return true
end
