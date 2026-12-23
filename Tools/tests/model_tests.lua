-- Tests for Model.lua (pure Lua). Run by run.py.
local ns = {}
assert(loadfile(ADDON_DIR .. "/Model.lua"))("BylundProfessions", ns)
local M = ns.Model
local pass, fail = 0, 0
local function check(c, msg) if c then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. msg) end end
local function near(a, b, eps) return math.abs(a - b) <= (eps or 1e-6) end
local function ctxOf(t, prices)
  t.cost = t.cost or function(i, q) local p = prices[i]; if type(p) == "table" then return M.LadderCost(p, q) end return p and p * q end
  for id, r in pairs(t.recipes) do r.id = id end
  return t
end
local function crafts(plan, id) local n = 0; for _, s in ipairs(plan.steps) do if s.recipe and s.recipe.id == id and s.crafts then n = n + s.crafts end end return n end
local function has(plan, kind, id) for i, s in ipairs(plan.steps) do if s.kind == kind and (not id or (s.recipe and s.recipe.id == id)) then return i, s end end end
local function qtyOf(list, item) for _, b in ipairs(list) do if b.item == item then return b.qty end end return 0 end

-- chance and number of crafts
local r = { y = 20, x = 40 }
check(M.Chance(r, 19) == 1 and M.Chance(r, 20) == 1 and near(M.Chance(r, 30), 0.5) and M.Chance(r, 40) == 0, "chance ramp")
check(M.Chance({ y = 20, x = 20 }, 19) == 1 and M.Chance({ y = 20, x = 20 }, 20) == 0, "orange then grey")
check(M.Color(r, 5) == "orange" and M.Color(r, 25) == "yellow" and M.Color(r, 35) == "green" and M.Color(r, 40) == "grey", "colors")
check(near(M.Expected(r, 30, 31), 2) and M.Expected(r, 30, 41) == nil, "expected crafts")
check(M.SafeCrafts(r, 0, 20, 0.9) == 20, "orange needs no margin")
check(M.SafeCrafts(r, 30, 31, 0.9) == 4, "90 % at 50 % chance is 4 crafts")
check(M.SafeCrafts({ y = 50, x = 60, su = 2 }, 0, 9, 0.9) == 5, "several points per craft")

-- Working Overtime: a relatively better chance, never above 1, grey stays grey
M.bonus = 0.2
check(near(M.Chance(r, 30), 0.6) and M.Chance(r, 21) == 1 and M.Chance(r, 40) == 0 and near(M.PlainChance(r, 30), 0.5), "better skill-up chance")
check(M.Expected(r, 30, 31) < 2 and M.SafeCrafts(r, 30, 31, 0.9) == 3, "fewer crafts with the perk")
M.bonus = 0

-- price ladder
local c, short = M.LadderCost({ { 10, 5 }, { 20, 5 } }, 8)
check(c == 110 and short == 0, "ladder cost")
c, short = M.LadderCost({ { 10, 5 } }, 7)
check(c == 80 and short == 2, "ladder too short")
check(M.LadderCost({}, 1) == nil, "empty ladder has no price")

-- one recipe is enough
local p = M.Plan(ctxOf({ skill = 1, cap = 75, target = 20, recipes = { [1] = { y = 30, x = 50, r = { { 100, 2 } }, learned = true } } }, { [100] = 5 }))
check(p.reached == 20 and p.crafts == 19 and p.matCost == 190 and p.pay == 190 and qtyOf(p.buy, 100) == 38, "single recipe")

-- the fee pays off over many points but not over a few
local function feeCase(target)
  return M.Plan(ctxOf({ skill = 1, cap = 300, target = target, recipes = {
    [1] = { y = 200, x = 220, r = { { 100, 1 } }, learned = true },
    [2] = { y = 200, x = 220, r = { { 101, 1 } }, fee = 500, need = 1 } } }, { [100] = 20, [101] = 5 }))
end
check(has(feeCase(100), "learn", 2) and crafts(feeCase(100), 1) == 0, "fee worth it over 99 points")
check(not has(feeCase(20), "learn", 2), "fee not worth it over 19 points")

-- an unknown price is never free
p = M.Plan(ctxOf({ skill = 1, cap = 75, target = 10, recipes = {
  [1] = { y = 30, x = 50, r = { { 100, 1 } }, learned = true }, [2] = { y = 30, x = 50, r = { { 999, 1 } }, learned = true } } }, { [100] = 50 }))
check(crafts(p, 2) == 0 and p.unpriced[1] == 999, "unpriced recipe is left out and listed")
-- a recipe without a fee that is not learned cannot be had
p = M.Plan(ctxOf({ skill = 1, cap = 75, target = 10, recipes = { [1] = { y = 30, x = 50, r = { { 100, 1 } } } } }, { [100] = 50 }))
check(p.stopped == "recipes" and p.reached == 1 and p.pay == 0, "nothing obtainable")

-- a gap: stops where no recipe gives skill
p = M.Plan(ctxOf({ skill = 1, cap = 300, target = 100, recipes = { [1] = { y = 30, x = 50, r = { { 100, 1 } }, learned = true } } }, { [100] = 1 }))
check(p.stopped == "recipes" and p.stoppedAt == 50 and p.reached == 50, "stops at the gap")

-- ranks
local ranks = { { cap = 150, skill = 50, level = 10, cost = 500, name = "J" }, { cap = 225, skill = 125, level = 20, cost = 5000, name = "E" } }
local long = function() return { [1] = { y = 300, x = 310, r = { { 100, 1 } }, learned = true } } end
p = M.Plan(ctxOf({ skill = 60, cap = 75, target = 160, level = 60, ranks = ranks, recipes = long() }, { [100] = 1 }))
check(p.reached == 160 and p.rankCost == 5500 and p.pay == 5600, "both ranks paid: " .. p.pay)
local i1 = has(p, "rank")
check(i1 and i1 == 1 or p.steps[i1].at == 60, "a rank is learned as soon as the skill allows it")
local e1 for i, s in ipairs(p.steps) do if s.kind == "rank" and s.rank.name == "E" then e1 = i end end
check(p.steps[e1].at == 125 and p.steps[e1 - 1].to == 125 and p.steps[e1 + 1].from == 125, "and the craft step is split there")
p = M.Plan(ctxOf({ skill = 60, cap = 75, target = 160, level = 15, ranks = ranks, recipes = long() }, { [100] = 1 }))
check(p.stopped == "level" and p.reached == 150 and p.stoppedRank.name == "E" and p.rankCost == 500, "level blocks expert")
p = M.Plan(ctxOf({ skill = 75, cap = 75, target = 80, level = 60, ranks = ranks, recipes = long() }, { [100] = 1 }))
check(p.steps[1].kind == "rank" and p.reached == 80, "starts at the cap")

-- rounds when the bags do not hold everything
do
  local ctx = ctxOf({ skill = 1, cap = 300, target = 101, recipes = { [1] = { y = 300, x = 310, r = { { 100, 10 } }, learned = true } } }, { [100] = 1 })
  ctx.slots, ctx.stack = 16, function() return 20 end
  local x = M.Plan(ctx)
  check(#x.rounds >= 4 and #x.rounds <= 5, "1000 items in 16 slots: " .. #x.rounds .. " rounds")
  local sum = 0
  for i, r in ipairs(x.rounds) do sum = sum + r.buy[1].qty; check(r.buy[1].qty <= 320 and (i == 1 or r.from == x.rounds[i - 1].to), "fits: " .. r.buy[1].qty) end
  check(sum == 1000, "and all of it is bought: " .. sum)
  ctx.slots = 100; check(M.Plan(ctx).rounds == nil, "one list when it fits")
end
-- bolts for skill and bolts to use become one step
do
  local x = M.Plan(ctxOf({ skill = 1, cap = 75, target = 40, recipes = { [1] = { y = 60, x = 70, r = { { 100, 1 } }, out = 200, learned = true },
    [2] = { need = 5, y = 60, x = 70, r = { { 200, 3 } }, out = 201, fee = 1, trainer = true } } }, { [100] = 5 }, { [201] = 15 }))
  local n = 0
  for i, s in ipairs(x.steps) do if s.recipe and s.recipe.id == 1 then n = n + 1 end end
  check(n <= 1, "never the same recipe twice in a row: " .. n)
end

-- intermediate: crafted when that is cheaper, otherwise bought
local function subCase(barPrice, extra)
  local t = { skill = 60, cap = 75, target = 70, recipes = {
    [1] = { y = 100, x = 120, r = { { 200, 2 } }, learned = true },
    [2] = { out = 200, q = 1, r = { { 300, 1 } }, learned = true, helper = true } } }
  for k, v in pairs(extra or {}) do t[k] = v end
  return M.Plan(ctxOf(t, { [200] = barPrice, [300] = 10 }))
end
p = subCase(50)
check(crafts(p, 2) == 20 and qtyOf(p.buy, 300) == 20 and p.matCost == 200, "smelts its own bars")
check(has(p, "sub", 2) < has(p, "craft", 1), "sub step comes first")
p = subCase(5)
check(crafts(p, 2) == 0 and qtyOf(p.buy, 200) == 20, "buys cheap bars")
p = subCase(50, { have = function(i) return i == 200 and 12 or 0 end })
check(crafts(p, 2) == 8 and p.matCost == 80, "owned bars are used first")

-- the intermediate gives skill itself (bolts in Tailoring)
p = M.Plan(ctxOf({ skill = 1, cap = 75, target = 40, recipes = {
  [1] = { y = 100, x = 120, r = { { 200, 1 } }, learned = true },
  [2] = { y = 100, x = 120, out = 200, q = 1, r = { { 300, 1 } }, learned = true } } }, { [300] = 10 }))
check(p.reached == 40 and p.matCost <= 200 + 10, "bolts count as skill-ups: " .. p.matCost .. " (39 without)")

-- vendor value
p = M.Plan(ctxOf({ skill = 1, cap = 75, target = 11, sell = function(i) return i == 500 and 8 end, recipes = {
  [1] = { y = 30, x = 50, r = { { 100, 1 } }, learned = true }, [2] = { y = 30, x = 50, r = { { 101, 1 } }, out = 500, q = 1, learned = true } } }, { [100] = 5, [101] = 10 }))
check(crafts(p, 2) == 10 and p.pay == 100 and p.back == 80 and p.net == 20, "vendor value decides, pay is still shown in full")

-- rising price: cheapest at first, too expensive in bulk
p = M.Plan(ctxOf({ skill = 1, cap = 300, target = 101, recipes = {
  [1] = { y = 200, x = 220, r = { { 100, 1 } }, learned = true }, [2] = { y = 200, x = 220, r = { { 101, 1 } }, learned = true } } },
  { [100] = { { 1, 3 }, { 500, 1000 } }, [101] = 20 }))
check(p.matCost <= 2000, "does not fall for a cheap first listing: " .. p.matCost)

-- fewer crafts when time costs
local function timeCase(tc) return M.Plan(ctxOf({ skill = 30, cap = 75, target = 40, timeCost = tc, recipes = {
  [1] = { y = 20, x = 45, r = { { 100, 1 } }, learned = true }, [2] = { y = 60, x = 80, r = { { 101, 1 } }, learned = true } } }, { [100] = 1, [101] = 30 })) end
check(timeCase(1000).crafts == 10 and timeCase(0).crafts > 10, "time cost gives fewer crafts")
check(timeCase(0).safePay >= timeCase(0).pay, "shopping list has a margin")

-- against exhaustive search: every subset of the recipes that can be bought
local seed = 7
local function rnd(n) seed = (seed * 16807) % 2147483647; return seed % n + 1 end
local worst, exact, N = 0, 0, 1500   -- the random numbers are the same in every Lua version (the product fits in 2^53)
for case = 1, N do
  local s0, s1, cands, eff = 0, 60, {}, {}
  for i = 1, 11 do
    local rec = { id = i, learned = i == 1, fee = i > 1 and rnd(3000) or nil, y = i == 1 and 70 or rnd(60), need = i == 1 and 0 or rnd(45) - 1 }
    rec.x = i == 1 and 90 or rec.y + rnd(35)
    local cost, e = i == 1 and 200 or rnd(180), { a = rec.need, b = math.min(s1, rec.x) - 1 }
    for s = e.a, e.b do e[s] = cost / M.Chance(rec, s) end
    if e.b >= e.a then eff[rec] = e; cands[#cands + 1] = rec end
  end
  local bestT = math.huge
  for mask = 0, 2 ^ (#cands - 1) - 1 do
    local t, use, m = 0, { cands[1] }, mask
    for i = 2, #cands do if m % 2 == 1 then use[#use + 1] = cands[i]; t = t + cands[i].fee end m = math.floor(m / 2) end
    for s = s0, s1 - 1 do
      local b = math.huge
      for _, u in ipairs(use) do local v = eff[u][s]; if v and v < b then b = v end end
      t = t + b
      if t >= bestT then break end
    end
    if t < bestT then bestT = t end
  end
  local _, got = M._choose(cands, eff, s0, s1)
  local gap = got / bestT - 1
  check(gap > -1e-9, "never better than exhaustive")
  if gap < 1e-9 then exact = exact + 1 end
  if gap > worst then worst = gap end
end
print(("exhaustive: %d of %d exact, worst gap %.2f %%"):format(exact, N, worst * 100))
check(exact >= N * 0.99 and worst < 0.03, "close to the true optimum")

print(("model: %d passed, %d failed"):format(pass, fail))
return fail == 0
