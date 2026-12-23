local ADDON, ns = ...
-- Planner: your choices (profession, target, ruled out recipes, fewer crafts) per character, and the route they give.
-- db.chars[name].plan = { prof, targets = { [profession] = target }, blocked = { [profession] = { [spell] = true } }, fewer,
--   fresh = { [profession] = true } }   after New plan: nothing is shown until you ask for a plan
local L = ns.L
local Live, Prices = ns.Live, ns.Prices
local Planner = {}
ns.Planner = Planner

Planner.MAX = 300
function Planner.TimeCost() return ns.db.settings.timeCost * 100 end       -- "Fewer crafts": copper per craft
function Planner.Confidence() return ns.db.settings.margin / 100 end       -- how certain it should be that the materials last, per step
Planner.OLD = 3600             -- s; older prices give a warning

function Planner.State()
  local key = ns.PlayerKey()
  local c = ns.db.chars[key]
  if not c then c = {}; ns.db.chars[key] = c end
  local s = c.plan
  if not s then s = {}; c.plan = s end
  s.targets, s.blocked, s.fresh = s.targets or {}, s.blocked or {}, s.fresh or {}
  return s
end

local cache
function Planner.Dirty() cache = nil; ns.Stash.Clear() end
local function changed() cache = nil; ns:Fire("PlanChanged") end

function Planner.Prof()
  local s = Planner.State()
  if not s.prof then
    local list = Live.Professions()
    s.prof = list[1].id
    for _, p in ipairs(list) do if p.skill and p.skill < Planner.MAX then s.prof = p.id break end end
  end
  return s.prof
end
function Planner.SetProf(id) Planner.State().prof = id; changed() end

function Planner.Skill(prof) return (Live.Skill(prof)) or 1 end

-- the target is always kept between current skill + 1 and 300
function Planner.Target(prof)
  local lo = math.min(Planner.MAX, Planner.Skill(prof) + 1)
  return math.max(lo, math.min(Planner.MAX, Planner.State().targets[prof] or Planner.MAX))
end
function Planner.SetTarget(v)
  local prof = Planner.Prof()
  v = math.floor((tonumber(v) or Planner.MAX) + 0.5)
  Planner.State().targets[prof] = math.max(1, math.min(Planner.MAX, v))
  changed()
end

function Planner.Fewer() return Planner.State().fewer == true end
function Planner.SetFewer(on) Planner.State().fewer = on and true or nil; changed() end

function Planner.Block(prof, spell, on)
  local b = Planner.State().blocked
  b[prof] = b[prof] or {}
  b[prof][spell] = on and true or nil
  changed()
end
function Planner.UnblockAll(prof) Planner.State().blocked[prof] = nil; changed() end
function Planner.Blocked(prof)
  local list = {}
  for spell in pairs(Planner.State().blocked[prof] or {}) do
    if ns.Recipes[spell] then list[#list + 1] = { id = spell, name = ns.Recipes[spell].n } end
  end
  table.sort(list, function(a, b) return a.name < b.name end)
  return list
end

-- New plan: drops the started route and puts every choice back to its default. The prices and what you have bought are kept.
function Planner.Reset(prof)
  local s = Planner.State()
  s.targets[prof], s.blocked[prof], s.fewer, s.fresh[prof] = nil, nil, nil, true
  ns.Stash.Set(false)
  ns.Route.Drop(prof)
  changed()
end
-- shows the proposal again after Reset
function Planner.Show(prof) Planner.State().fresh[prof] = nil; changed() end

-- the model's recipes for the character. blocked = nil and vendor = nil gives all (the scan should price the ruled out ones too).
function Planner.Recipes(prof, skill, blocked, vendor)
  return ns.Catalog.Build({ prof = prof, skill = skill, faction = Live.Faction(), known = Live.Known,
    owned = ns.Route.Have, scrollPrice = Prices.Scroll, blocked = blocked, vendor = vendor })
end

function Planner.Route(prof, target, opts)
  opts = opts or {}
  ns.Skillup.Apply()
  local skill, cap = Live.Skill(prof)
  return ns.Model.Plan({ recipes = Planner.Recipes(prof, skill or 1, opts.blocked, { mode = ns.db.settings.vendor, trip = ns.db.settings.trip * 10000 }), skill = skill or 1, cap = cap or 75,
    target = target, level = Live.Level(), ranks = ns.Ranks[prof], timeCost = opts.timeCost, confidence = Planner.Confidence(),
    cost = Prices.Cost, sell = Prices.Sell, have = ns.Route.Have })
end

-- The shopping list: the materials with a margin, and the recipes bought as items. rough = only a rough price from the bulk search.
local function shopping(plan)
  local list, total, rough = {}, 0, 0
  for _, st in ipairs(plan.steps) do
    local r = st.kind == "learn" and ns.Recipes[st.recipe.id]
    if r and (st.recipe.src == "ah" or st.recipe.src == "vendor") then
      list[#list + 1] = { item = r.scroll, qty = 1, cost = st.cost, src = st.recipe.src, recipe = true, spell = st.recipe.id }
    end
  end
  for _, b in ipairs(plan.safeBuy) do
    local vendor = ns.Items[b.item] and ns.Items[b.item].v
    local p = not vendor and Prices.Get(b.item)
    local e = { item = b.item, qty = b.qty, cost = b.cost, short = b.short, src = vendor and "vendor" or "ah",
      rough = p and not p.ladder or nil }
    if e.rough then rough = rough + 1 end
    list[#list + 1] = e
  end
  for _, e in ipairs(list) do total = total + e.cost end
  return list, total, rough
end

-- What the route takes from what you already have: { item, qty, own = on you, alts = on other characters, who }, what to fetch first
local function stock(plan)
  local use, list = {}, {}
  local function row(item, n)
    local own, alts = ns.Route.Own(item), ns.Stash.Count(item)
    n = math.min(n, own + alts)
    if n <= 0 then return end
    local fetch = math.max(0, n - own)
    list[#list + 1] = { have = true, item = item, qty = n, own = n - fetch, alts = fetch, who = ns.Stash.Take(item, fetch) }
  end
  for _, st in ipairs(plan.steps) do
    if st.kind == "learn" and st.recipe.src == "bag" then row(ns.Recipes[st.recipe.id].scroll, 1) end
    local n = st.kind == "sub" and st.crafts or st.kind == "craft" and (st.safe or st.crafts)
    if n then
      for _, m in ipairs(st.recipe.r) do use[m[1]] = (use[m[1]] or 0) + m[2] * n end
      if st.kind == "sub" then use[st.item] = (use[st.item] or 0) - n * (st.recipe.q or 1) end
    end
  end
  for _, b in ipairs(plan.safeBuy) do if use[b.item] then use[b.item] = use[b.item] - b.qty end end
  for item, n in pairs(use) do if n > 0 then row(item, n) end end
  table.sort(list, function(a, b)
    if (a.alts > 0) ~= (b.alts > 0) then return a.alts > 0 end
    return a.item < b.item
  end)
  return list
end

-- Everything the Plan tab shows. { prof, name, skill, cap, learned, target, scan, state, plan, shop, shopTotal, rough, stock, err }
-- route = the started route, state: "done" target reached, "locked" route started, "noscan" no prices, "fresh" after New plan, "lowscan" the prices are for a higher skill, "ok"
function Planner.Compute(prof)
  prof = prof or Planner.Prof()
  if cache and cache.prof == prof then return cache end
  local s = Planner.State()
  local skill, cap = Live.Skill(prof)
  local res = { prof = prof, name = ns.Professions[prof].n, skill = skill or 1, cap = cap or 75, learned = skill ~= nil,
    target = Planner.Target(prof), scan = Prices.Scan(prof) }
  res.route = ns.Route.Get(prof)
  if res.skill >= Planner.MAX then
    res.state = "done"
  elseif res.route then
    res.state = "locked"                -- a started route: no new proposal is calculated
  elseif not res.scan then
    res.state = "noscan"
  elseif s.fresh[prof] then
    res.state = "fresh"
  else
    res.state = res.scan.from > res.skill and "lowscan" or "ok"
  end
  if res.state ~= "done" and res.state ~= "locked" and res.state ~= "fresh" then
    local ok, plan = pcall(Planner.Route, prof, res.target, { blocked = s.blocked[prof], timeCost = s.fewer and Planner.TimeCost() or nil })
    if ok then
      res.plan = plan
      res.shop, res.shopTotal, res.rough = shopping(plan)
      res.stock = stock(plan)
    else
      res.err = tostring(plan)
    end
  end
  cache = res
  return res
end

-- skill, recipes or level have changed in the game
local function stale() cache = nil; ns.Debounce("PlanStale", 1, function() ns:Fire("PlanChanged") end) end
ns:On("SKILL_LINES_CHANGED", stale)
ns:On("NEW_RECIPE_LEARNED", stale)
ns:On("PLAYER_LEVEL_UP", stale)
ns:On("TRAIT_CONFIG_UPDATED", stale)
