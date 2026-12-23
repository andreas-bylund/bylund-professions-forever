local ADDON, ns = ...
-- Model: the cheapest way from one skill to another. Pure Lua without WoW calls, tested in Tools/tests/model_tests.lua.
--
-- Model.Plan(ctx) -> plan
-- ctx = {
--   skill, cap, target   current skill, the cap of the current rank, target skill
--   level                the character's level (nil = not checked)
--   recipes = { [id] = { id, name, y, x, su, r = { { item, count }, ... }, out, q,
--                learned = bool, fee = copper to learn the recipe (nil and not learned = cannot be had),
--                need = skill required to learn it, helper = true: another profession, only for intermediates,
--                trip = the part of fee that only counts when routes are compared (the walk to a vendor) } }
--   cost(item, count) -> copper, count missing on the market; nil = unknown price (never free)
--   sell(item)  -> what a vendor pays for one, or nil
--   have(item)  -> count already owned
--   ranks = { { cap, skill, level, cost, name }, ... }
--   timeCost    copper your time is worth per craft: 0 = cheapest, higher = fewer crafts
--   confidence  probability that the shopping list is enough, per craft step (0.9)
--   stopCost    copper that one more recipe to learn counts as: another errand (chooses the route, never shown as a cost)
--   round       skill points per round of shopping (nil = as much as possible at once)
--   slots       bag slots the materials of one round may take (nil = no limit), stack(item) = how many fit in one slot
-- }
-- plan = {
--   steps  = { { kind = "rank", rank, cost, at } | { kind = "learn", recipe, cost, at }
--            | { kind = "sub", recipe, crafts, item, at, to } | { kind = "craft", recipe, from, to, crafts, safe } }
--   reached, stopped (nil | "rank" | "level" | "recipes"), stoppedAt, stoppedRank
--   crafts, matCost, feeCost, rankCost, pay (the sum), back (vendor value of what is left over), net,
--   buy      = { { item, qty, cost, short }, ... } for the expected number of crafts
--   safeBuy, safePay = the same list with a margin
--   rounds   = { { from, to, buy }, ... } with ctx.round, or when the bags do not hold everything: buy = what that part of
--              the route needs. With ctx.round a margin only where it is cheap (Model.Spare), otherwise the usual margin.
--              Every step has .round, its number in the list.
--   unpriced = { item, ... } materials without a price that rule out recipes
-- }
local Model = {}
ns.Model = Model

Model.CONFIDENCE = 0.9
Model.PRICE_ROUNDS = 5      -- rounds of recalculating the price along the AH ladders
Model.MERGE_POINTS = 6      -- steps shorter than this are merged with a neighbour if it is cheap
Model.MERGE_SLACK = 0.01    -- how much more expensive the whole route may get per merge
Model.SPARE = 10000         -- copper: what the margin of a craft step may cost when you shop in rounds
local SUB_DEPTH = 4
local GAP = 1e12            -- the "cost" of a skill point that no recipe gives
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min

-- ---------------------------------------------------------------- chance
-- 1 before yellow, 0 from grey, falling in a straight line between. With y == x the recipe goes from orange to grey.
-- PlainChance is the recipe's own chance; Chance includes Model.bonus (Working Overtime, 0.2 = 20 % better chance).
Model.bonus = 0
function Model.PlainChance(rec, s)
  local y, x = rec.y, rec.x
  if not y or not x or s >= x then return 0 end
  if s < y then return 1 end
  return (x - s) / (x - y)
end
function Model.Chance(rec, s)
  local p = Model.PlainChance(rec, s)
  return p > 0 and min(1, p * (1 + Model.bonus)) or 0
end
local Chance = Model.Chance

function Model.Color(rec, s)
  if not rec.y or not rec.x or s >= rec.x then return "grey" end
  if s < rec.y then return "orange" end
  return s < floor((rec.y + rec.x) / 2) and "yellow" or "green"
end

-- expected number of crafts from skill a to b (nil if the recipe turns grey on the way)
function Model.Expected(rec, a, b)
  local e, s, su = 0, a, rec.su or 1
  while s < b do
    local p = Chance(rec, s)
    if p <= 0 then return nil end
    e, s = e + 1 / p, s + su
  end
  return e
end

-- number of crafts that is enough from a to b with probability conf
function Model.SafeCrafts(rec, a, b, conf)
  local e = Model.Expected(rec, a, b)
  if not e or b <= a then return e and 0 end
  if e <= ceil((b - a) / (rec.su or 1)) + 1e-9 then return ceil(e - 1e-9) end   -- all orange: exact
  local need, su = b - a, rec.su or 1
  local dist, k, limit = { [0] = 1 }, 0, ceil(e * 20) + 20
  while (dist[need] or 0) < conf and k < limit do
    k = k + 1
    for g = need - 1, 0, -1 do
      local pv = dist[g]
      if pv and pv > 0 then
        local p = Chance(rec, a + g)
        local to = min(need, g + su)
        dist[to] = (dist[to] or 0) + pv * p
        dist[g] = pv * (1 - p)
      end
    end
  end
  return k
end

-- Shopping in rounds: extra crafts to buy for, so cheap materials do not cost you a trip. e = expected crafts, cost = the
-- materials of one craft in copper (nil = unknown: nothing extra).
function Model.Spare(rec, a, b, e, cost)
  if not cost or b <= a then return 0 end
  local safe = Model.SafeCrafts(rec, a, b, Model.CONFIDENCE) or e
  return max(0, min(safe - e, floor(Model.SPARE / max(1, cost))))
end

-- expected skill after n crafts from skill s (an integer), never above lim
local function advance(rec, s, n, lim)
  local f = s
  for _ = 1, n do
    if f >= lim then break end
    local p = Chance(rec, floor(f))
    if p <= 0 then break end
    f = f + p * (rec.su or 1)
  end
  return min(lim, floor(f + 1e-9))
end

-- ---------------------------------------------------------------- material prices
-- P = { ctx, unit = { [item] = price each right now }, makers, stages, banned, memo }
local function buyUnit(P, item)
  local u = P.unit[item]
  if u == nil then
    local c = P.ctx.cost(item, 1)
    u = c or false
    P.unit[item] = u
  end
  return u or nil
end

local craftCost
-- the cheapest way to get a material at skill s: price, recipe if it should be crafted
local function unitCost(P, item, s, depth, stack)
  local memo = depth == 0 and P.memo[P.stageOf[s]]
  if memo and memo[item] ~= nil then
    local m = memo[item]
    if not m then return nil end
    return m[1], m[2]
  end
  local best, via = buyUnit(P, item), nil
  if depth < SUB_DEPTH then
    for _, rec in ipairs(P.makers[item] or {}) do
      if not stack[rec] and not P.banned[rec] and (rec.learned or (rec.need or 0) <= s) then
        stack[rec] = true
        local c = craftCost(P, rec, s, depth + 1, stack)
        stack[rec] = nil
        if c then
          c = (c + (P.ctx.timeCost or 0)) / (rec.q or 1)
          if not best or c < best - 1e-9 then best, via = c, rec end
        end
      end
    end
  end
  if memo then memo[item] = best and { best, via } or false end
  if not best then return nil end
  return best, via
end

craftCost = function(P, rec, s, depth, stack)
  local total = 0
  for _, m in ipairs(rec.r) do
    local u = unitCost(P, m[1], s, depth or 0, stack or {})
    if not u then return nil end
    total = total + u * m[2]
  end
  return total
end

-- Set by the caller to share the time with the game: called often, may yield if the plan runs in a coroutine.
Model.tick = nil
local function breathe() if Model.tick then Model.tick() end end

-- ---------------------------------------------------------------- choosing recipes
-- eff[rec][s] = cost of the point s -> s+1. open = the set of recipes in use. The problem: choose open so that the
-- sum of the cheapest recipe per point + the fees for open is as small as possible (facility location).
-- Local search: add, remove, swap. Returns owner[s].
local function choose(cands, eff, s0, s1)
  local open, best, own, second = {}, {}, {}, {}
  local function rebuild()
    breathe()
    for s = s0, s1 - 1 do best[s], own[s], second[s] = GAP, false, GAP end
    for _, r in ipairs(cands) do
      if open[r] then
        local e = eff[r]
        for s = e.a, e.b do
          local v = e[s]
          if v then
            if v < best[s] then second[s] = best[s]; best[s], own[s] = v, r elseif v < second[s] then second[s] = v end
          end
        end
      end
    end
  end
  local function total()
    local t = 0
    for s = s0, s1 - 1 do t = t + best[s] end
    for r in pairs(open) do if not r.learned then t = t + r.fee end end
    return t
  end
  local function gainOf(r)
    breathe()
    local e, g = eff[r], r.learned and 0 or -r.fee
    for s = e.a, e.b do
      local v = e[s]
      if v and v < best[s] then g = g + best[s] - v end
    end
    return g
  end
  local function dropDelta(r)            -- how much more the route costs without r, minus the fee
    local e, d = eff[r], -r.fee
    for s = e.a, e.b do if own[s] == r then d = d + second[s] - best[s] end end
    return d
  end
  -- close recipes whose fee does not pay off, the worst first. keep is never closed.
  local function prune(keep)
    local any
    while true do
      local w, wd = nil, -1e-6
      for _, r in ipairs(cands) do
        if open[r] and not r.learned and r ~= keep then
          local d = dropDelta(r)
          if d < wd then w, wd = r, d end
        end
      end
      if not w then return any end
      open[w] = nil; rebuild(); any = true
    end
  end
  local function improve()
    for _ = 1, 400 do
      local changed
      local br, bg = nil, 1e-6
      for _, r in ipairs(cands) do
        if not open[r] then
          local g = gainOf(r)
          if g > bg then br, bg = r, g end
        end
      end
      if br then open[br] = true; rebuild(); changed = true end
      if prune() then changed = true end
      if not changed then
        -- swaps: one out, another in
        local bo, bi, bd = nil, nil, -1e-6
        for _, r in ipairs(cands) do
          if open[r] and not r.learned then
            local d0 = dropDelta(r)
            for _, z in ipairs(cands) do
              if not open[z] and z.fee and eff[z].a <= eff[r].b and eff[r].a <= eff[z].b then
                local e, d = eff[z], d0 + z.fee
                for s = e.a, e.b do
                  local v = e[s]
                  if v then
                    local cur = own[s] == r and second[s] or best[s]
                    if v < cur then d = d - (cur - v) end
                  end
                end
                if d < bd then bo, bi, bd = r, z, d end
              end
            end
          end
        end
        if not bo then return end
        open[bo], open[bi] = nil, true
        rebuild()
      end
    end
  end
  -- Stuck? Force in one recipe at a time and see if several others can then be closed (one recipe replaces two or more),
  -- and force out one at a time.
  local function shake()
    for _ = 1, 20 do
      local t0, saved, hit = total(), {}, false
      for r in pairs(open) do saved[r] = true end
      for _, z in ipairs(cands) do
        if not z.learned then
          open[z] = not saved[z] or nil
          rebuild()
          if saved[z] then
            for _ = 1, 3 do                    -- fill the gap after the closed recipe
              local br, bg = nil, 1e-6
              for _, r in ipairs(cands) do
                if not open[r] and r ~= z then local g = gainOf(r); if g > bg then br, bg = r, g end end
              end
              if not br then break end
              open[br] = true; rebuild()
            end
          end
          prune(z)
          if total() < t0 - 1e-6 then hit = true break end
          open = {}
          for r in pairs(saved) do open[r] = true end
        end
      end
      if not hit then rebuild() return end
      improve()
    end
  end
  -- two starting points: only what you know, and everything that can be had
  local bestT, bestOwn
  for start = 1, 2 do
    open = {}
    for _, r in ipairs(cands) do if r.learned or start == 2 then open[r] = true end end
    rebuild(); improve(); shake()
    local t = total()
    if not bestT or t < bestT - 1e-6 then
      bestT, bestOwn = t, {}
      for s = s0, s1 - 1 do bestOwn[s] = own[s] end
    end
  end
  return bestOwn, bestT
end
Model._choose = choose

-- ---------------------------------------------------------------- simulating the route
-- { [item] = count } -> { { item, qty, cost, short } } with the dearest first, and the sum
local function shopList(ctx, bought)
  local list, sum = {}, 0
  for item, q in pairs(bought) do
    q = ceil(q - 1e-9)
    local c, short = ctx.cost(item, q)
    list[#list + 1] = { item = item, qty = q, cost = c or 0, short = short and short > 0 and short or nil }
    sum = sum + (c or 0)
  end
  table.sort(list, function(a, b) if a.cost ~= b.cost then return a.cost > b.cost end return a.item < b.item end)
  return list, sum
end

-- the number of the round that skill s belongs to. rounds = the skills where a new round starts.
function Model.RoundAt(rounds, s)
  local n = 1
  for _, at in ipairs(rounds or {}) do if s >= at then n = n + 1 end end
  return n
end

-- Where the rounds start: about size points apart, moved a little to where the route changes recipe or rank anyway.
-- The last round may be up to half as long again, so it never ends with a tiny one.
local function splitRounds(P, own, s0, s1, size)
  local list, at = {}, s0
  while s1 - at > size * 1.5 do
    local want, best = at + size, nil
    local slack = floor(size * 0.2)
    for s = want - slack, want + slack do
      if s > at and s < s1 and (own[s] ~= own[s - 1] or P.breaks[s]) and (not best or math.abs(s - want) < math.abs(best - want)) then best = s end
    end
    at = best or want
    list[#list + 1] = at
  end
  return list
end

-- Walks through the route with stock in hand: buying, intermediates, fees, surplus. conf = the shopping list's margin,
-- spare = true: the margin of the rounds instead.
local function simulate(P, own, s0, s1, conf, spare)
  local ctx = P.ctx
  local steps, avail, bought, made, learned = {}, {}, {}, {}, {}
  local out = { steps = steps, crafts = 0, feeCost = 0, trips = 0, demand = {}, perRound = {} }
  local round = 1
  local function stock(view, item)
    local v = view[item]
    if v == nil then v = avail[item]; if v == nil then v = ctx.have(item) or 0; avail[item] = v end end
    return v
  end
  -- what n crafts of rec need at skill s. Fills subs (in craft order), buys and the stock view.
  local function need(rec, n, s, view, subs, buys, depth)
    for _, m in ipairs(rec.r) do
      local item, q = m[1], m[2] * n
      if depth == 0 or not rec.helper then buys.want[item] = (buys.want[item] or 0) + q end
      local a = stock(view, item)
      local take = min(a, q)
      view[item] = a - take
      local short = q - take
      if short > 0 then
        local _, via = unitCost(P, item, s, 0, {})
        if via and depth < SUB_DEPTH then
          local c = ceil(short / (via.q or 1) - 1e-9)
          need(via, c, s, view, subs, buys, depth + 1)
          subs[#subs + 1] = { rec = via, n = c, item = item }
          view[item] = stock(view, item) + c * (via.q or 1) - short
        else
          buys[item] = (buys[item] or 0) + short
        end
      end
    end
  end
  local function learn(rec, s)
    if rec.learned or learned[rec] then return end
    learned[rec] = true
    local trip = rec.trip or 0
    out.feeCost, out.trips = out.feeCost + rec.fee - trip, out.trips + trip
    steps[#steps + 1] = { kind = "learn", recipe = rec, cost = rec.fee - trip, at = s, round = round }
  end
  local function try(rec, n, s, to)      -- skill after the intermediates for n crafts are made
    local view, subs, buys = {}, {}, { want = {} }
    need(rec, n, s, view, subs, buys, 0)
    local at = s
    for _, sub in ipairs(subs) do
      sub.at = at
      if not sub.rec.helper then at = advance(sub.rec, at, sub.n, to) end
      sub.to = at
    end
    return at, view, subs, buys
  end
  local function craftsFrom(rec, a, b)
    if a >= b then return 0 end
    if conf then return Model.SafeCrafts(rec, a, b, conf) end
    local e = Model.Expected(rec, a, b)
    e = e and ceil(e - 1e-9)
    return e and spare and e + Model.Spare(rec, a, b, e, craftCost(P, rec, a)) or e
  end

  local s = s0
  while s < s1 do
    local rec = own[s]
    if not rec then break end
    breathe()
    round = Model.RoundAt(P.rounds, s)
    local to = s + 1
    while to < s1 and own[to] == rec and not P.breaks[to] do to = to + 1 end   -- a new step at every rank cap
    local full = craftsFrom(rec, s, to)
    if not full then break end
    -- The intermediates can give skill themselves: the smallest n that is enough with their points included.
    local lo, hi = 0, full
    while lo < hi do
      local mid = floor((lo + hi) / 2)
      local at = try(rec, mid, s, to)
      if mid >= craftsFrom(rec, at, to) then hi = mid else lo = mid + 1 end
    end
    local at, view, subs, buys = try(rec, lo, s, to)
    learn(rec, s)
    for _, sub in ipairs(subs) do
      learn(sub.rec, s)
      steps[#steps + 1] = { kind = "sub", recipe = sub.rec, crafts = sub.n, item = sub.item, at = sub.at, to = sub.to, round = round }
      out.crafts = out.crafts + sub.n
    end
    for item, q in pairs(buys.want) do
      out.demand[item] = out.demand[item] or {}
      table.insert(out.demand[item], { s, q })
    end
    buys.want = nil
    local part = out.perRound[round] or {}
    out.perRound[round] = part
    for item, q in pairs(buys) do bought[item] = (bought[item] or 0) + q; part[item] = (part[item] or 0) + q end
    for item, v in pairs(view) do avail[item] = v end
    if lo > 0 then
      steps[#steps + 1] = { kind = "craft", recipe = rec, from = at, to = to, crafts = lo, round = round }
      out.crafts = out.crafts + lo
      if rec.out then
        avail[rec.out] = stock(avail, rec.out) + lo * (rec.q or 1)
        made[rec.out] = true
      end
    end
    for _, sub in ipairs(subs) do made[sub.item] = true end
    s = to
  end
  out.reached = s

  out.buy, out.matCost = shopList(ctx, bought)
  out.back = 0
  for item in pairs(made) do
    local left = (avail[item] or 0) - (ctx.have(item) or 0)
    if left > 0 then out.back = out.back + left * (ctx.sell(item) or 0) end
  end
  out.score = out.matCost + out.feeCost + out.trips - out.back + out.crafts * (ctx.timeCost or 0)
  return out
end

-- More rounds where the materials of one do not fit in the bags. starts is changed in place.
local function fitBags(P, own, s0, s1, starts, conf)
  local ctx = P.ctx
  local function used(to, k)
    local n, sim = 0, simulate(P, own, s0, to, conf, true)
    for _, st in ipairs(sim.steps) do      -- the recipes you buy take a slot each
      if st.kind == "learn" and st.round == k and (st.recipe.src == "ah" or st.recipe.src == "vendor") then n = n + 1 end
    end
    for item, q in pairs(sim.perRound[k] or {}) do
      n = n + ceil(q / max(1, ctx.stack and ctx.stack(item) or 20) - 1e-9)
    end
    return n
  end
  local k = 1
  while k <= #starts + 1 and k <= 60 do
    local from, to = starts[k - 1] or s0, starts[k] or s1
    local n = to - from > 1 and used(to, k) or 0
    if n > ctx.slots then
      local limit = min(ctx.slots, ceil(n / ceil(n / ctx.slots) * 1.1))      -- even parts, not a full one and a scrap
      local lo, hi = from + 1, to - 1
      while lo < hi do
        local mid = ceil((lo + hi) / 2)
        if used(mid, k) <= limit then lo = mid else hi = mid - 1 end
      end
      for s = lo, from + ceil((lo - from) * 0.7), -1 do      -- rather where the recipe changes
        if s > from and own[s] ~= own[s - 1] then lo = s break end
      end
      table.insert(starts, k, lo)
      P.breaks[lo] = true
    end
    k = k + 1
  end
end

-- A recipe that is crafted for skill and then again as an intermediate, with only something to learn in between, becomes one
-- step: 5 bolts, the trainer, 47 more bolts -> 52 bolts, the trainer.
local function joinSubs(steps)
  local i = 1
  while i <= #steps do
    local a = steps[i]
    if a.kind == "craft" then
      local n = i + 1
      while steps[n] and steps[n].kind == "learn" and steps[n].round == a.round do n = n + 1 end
      local b = steps[n]
      if b and b.kind == "sub" and b.recipe == a.recipe and b.round == a.round then
        local safe = Model.SafeCrafts(a.recipe, a.from, a.to, 0.98)
        if safe and safe <= a.crafts + b.crafts then
          table.remove(steps, n)
          b.crafts, b.at = a.crafts + b.crafts, a.from
          steps[i] = b
        end
      end
    end
    i = i + 1
  end
end

-- ---------------------------------------------------------------- the plan
local function copyOwn(own, s0, s1)
  local t = {}
  for s = s0, s1 - 1 do t[s] = own[s] end
  return t
end

-- Merge short steps with a neighbour when the whole route hardly gets more expensive.
local function merge(P, eff, own, sim, s0, s1)
  local tries = 0
  local s = s0
  while s < s1 and own[s] and tries < 60 do
    local e = s + 1
    while e < s1 and own[e] == own[s] do e = e + 1 end
    if e - s < Model.MERGE_POINTS then
      local bestO, bestSim
      for _, r in ipairs({ s > s0 and own[s - 1] or false, e < s1 and own[e] or false }) do
        local ok = r and true
        if r then for i = s, e - 1 do if not (eff[r] and eff[r][i]) then ok = false break end end end
        if ok then
          tries = tries + 1
          local o = copyOwn(own, s0, s1)
          for i = s, e - 1 do o[i] = r end
          local t = simulate(P, o, s0, s1)
          if t.score <= sim.score + max(50, math.abs(sim.score) * Model.MERGE_SLACK) and (not bestSim or t.score < bestSim.score) then
            bestO, bestSim = o, t
          end
        end
      end
      if bestO then
        own, sim = bestO, bestSim
        while s > s0 and own[s - 1] == own[s] do s = s - 1 end
        e = s + 1
        while e < s1 and own[e] == own[s] do e = e + 1 end
      end
    end
    s = e
  end
  return own, sim
end

function Model.Plan(ctx)
  ctx.have = ctx.have or function() return 0 end
  ctx.sell = ctx.sell or function() end
  local list = {}
  for id, r in pairs(ctx.recipes) do r.id = r.id or id; if r.learned or r.fee then list[#list + 1] = r end end
  table.sort(list, function(a, b) return a.id < b.id end)
  if ctx.stopCost then
    for _, r in ipairs(list) do
      if not r.learned and r.src ~= "auto" then r.fee, r.trip = r.fee + ctx.stopCost, (r.trip or 0) + ctx.stopCost end
    end
  end

  -- ranks: how far is it possible to get?
  local s0, s1, cap = ctx.skill, ctx.target, ctx.cap or ctx.target
  local plan = { target = ctx.target, from = s0, rankCost = 0 }
  local rankAt = {}
  while cap < s1 do
    local nxt
    for _, r in ipairs(ctx.ranks or {}) do if r.cap > cap and (not nxt or r.cap < nxt.cap) then nxt = r end end
    if not nxt or (ctx.level and (nxt.level or 0) > ctx.level) then
      plan.stopped, plan.stoppedAt, plan.stoppedRank = nxt and "level" or "rank", cap, nxt
      s1 = cap
      break
    end
    -- learned as soon as the skill allows it, not first at the cap: otherwise crafts are wasted at the cap
    rankAt[#rankAt + 1] = { at = max(min(nxt.skill or cap, cap), s0), last = max(cap, s0), rank = nxt }
    plan.rankCost = plan.rankCost + (nxt.cost or 0)
    cap = nxt.cap
  end
  s1 = max(s0, s1)

  -- intermediates can be made with what you know and with trainer recipes; not with recipes that must be bought on the AH
  local P = { ctx = ctx, unit = {}, makers = {}, banned = {}, stageOf = {}, breaks = {} }
  for _, ra in ipairs(rankAt) do P.breaks[ra.at] = true end
  local marks = {}
  for _, r in ipairs(list) do
    if r.out and (r.learned or r.trainer) and #r.r > 0 then
      P.makers[r.out] = P.makers[r.out] or {}
      table.insert(P.makers[r.out], r)
      if not r.learned then marks[#marks + 1] = r.need or 0 end
    end
  end
  for s = s0, s1 do
    local n = 0
    for _, m in ipairs(marks) do if m <= s then n = n + 1 end end
    P.stageOf[s] = n
  end
  local function reset() P.memo = setmetatable({}, { __index = function(t, k) local v = {}; t[k] = v; return v end }) end
  reset()

  local function effects(credit)
    local eff, cands = {}, {}
    for _, r in ipairs(list) do
      local a = max(s0, r.learned and 0 or (r.need or 0))
      if not r.helper and r.x and a < min(s1, r.x) then
        local e, any, stage, base = { a = a, b = min(s1, r.x) - 1 }, false, nil, nil
        local sale = (r.out and ctx.sell(r.out) or 0) * (r.q or 1)
        local budget = credit and credit[r]
        for s = a, e.b do
          if P.stageOf[s] ~= stage then
            stage = P.stageOf[s]
            local c = craftCost(P, r, s)
            base = c and max(0, c - sale) + (ctx.timeCost or 0)
          end
          local p = Chance(r, s)
          if base and p > 0 then
            local v = base
            if budget and budget.crafts > 0 and s < budget.last then
              v = max(0, base - max(0, budget.value - sale))
              budget.crafts = budget.crafts - 1 / p
            end
            e[s] = v / (p * (r.su or 1)) + 1e-4 / p          -- same price: the highest chance wins
            any = true
          end
        end
        if any then eff[r] = e; cands[#cands + 1] = r end
      end
    end
    return eff, cands
  end

  local best, bestOwn, bestUnit, bestEff
  local function consider(own, eff)
    local sim = simulate(P, own, s0, s1)
    if not best or sim.reached > best.reached or (sim.reached == best.reached and sim.score < best.score - 1e-6) then
      best, bestOwn, bestEff, bestUnit = sim, own, eff, {}
      for k, v in pairs(P.unit) do bestUnit[k] = v end
    end
    return sim
  end
  -- What a later part of the route needs is worth its material price when a recipe in the profession makes it earlier.
  local function creditFrom(sim)
    local credit
    for _, r in ipairs(list) do
      local d = r.out and r.x and not r.helper and sim.demand[r.out]
      if d then
        local q, last = 0, 0
        for _, x in ipairs(d) do q = q + x[2]; last = max(last, x[1]) end
        local u = unitCost(P, r.out, min(s1, max(s0, last)), 0, {})
        if u and q > 0 then
          credit = credit or {}
          credit[r] = { crafts = q / (r.q or 1), value = u * (r.q or 1), last = last }
        end
      end
    end
    return credit
  end

  if s1 > s0 then
    for _ = 1, Model.PRICE_ROUNDS do
      reset()
      local eff, cands = effects()
      if #cands == 0 then break end
      local before = best and best.score
      local own = choose(cands, eff, s0, s1)
      local sim = consider(own, eff)
      local credit = creditFrom(sim)
      if credit then
        local eff2, cands2 = effects(credit)
        local sim2 = consider(choose(cands2, eff2, s0, s1), eff)
        if sim2.score < sim.score then sim = sim2 end
      end
      -- new price each = the average for the quantity the route actually buys
      local moved = false
      for _, b in ipairs(sim.buy) do
        local u = b.cost / b.qty
        local old = P.unit[b.item]
        if old and math.abs(u - old) > 0.02 * max(1, old) then P.unit[b.item] = (u + old) / 2; moved = true end
      end
      if not moved or (before and math.abs(before - best.score) < 1) then break end
    end
  end

  if best then
    P.unit = bestUnit; reset()
    -- does the fee pay off for recipes that only make intermediates?
    for _, st in ipairs(best.steps) do
      if st.kind == "sub" and not st.recipe.learned and st.recipe.fee > 0 then
        P.banned[st.recipe] = true; reset()
        local t = simulate(P, bestOwn, s0, s1)
        if t.reached >= best.reached and t.score < best.score then best = t else P.banned[st.recipe] = nil; reset() end
      end
    end
    bestOwn, best = merge(P, bestEff, bestOwn, best, s0, s1)
    -- a rank waits a few points if the route changes recipe there anyway
    P.breaks = {}
    for _, ra in ipairs(rankAt) do
      for s = ra.at, min(ra.at + 10, ra.last) do
        if s == s0 or bestOwn[s] ~= bestOwn[s - 1] then ra.at = s break end
      end
      P.breaks[ra.at] = true
    end
    best = simulate(P, bestOwn, s0, s1)
    local starts = ctx.round and splitRounds(P, bestOwn, s0, best.reached, ctx.round) or {}
    local margin = not ctx.round and (ctx.confidence or Model.CONFIDENCE) or nil
    P.rounds = starts
    for _, at in ipairs(starts) do P.breaks[at] = true end
    if ctx.slots then fitBags(P, bestOwn, s0, best.reached, starts, margin) end
    if ctx.round or #starts > 0 then
      best = simulate(P, bestOwn, s0, s1)
      local lists = simulate(P, bestOwn, s0, s1, margin, true).perRound
      plan.rounds = {}
      for i = 1, #starts + 1 do
        plan.rounds[i] = { from = starts[i - 1] or s0, to = starts[i] or best.reached, buy = (shopList(ctx, lists[i] or {})) }
      end
    end
    joinSubs(best.steps)
    for k, v in pairs(best) do plan[k] = v end
    local safe = simulate(P, bestOwn, s0, s1, ctx.confidence or Model.CONFIDENCE)
    plan.safeBuy, plan.safePay = safe.buy, safe.matCost + safe.feeCost + plan.rankCost
    local n = {}
    for _, st in ipairs(safe.steps) do if st.kind == "craft" then n[st.to] = st.crafts end end
    for _, st in ipairs(plan.steps) do if st.kind == "craft" then st.safe = max(n[st.to] or 0, st.crafts) end end
  else
    plan.steps, plan.buy, plan.safeBuy = {}, {}, {}
    plan.reached, plan.crafts, plan.matCost, plan.feeCost, plan.back, plan.safePay = s0, 0, 0, 0, 0, plan.rankCost
  end
  if plan.reached < s1 then plan.stopped, plan.stoppedAt = "recipes", plan.reached end

  -- add the rank steps, and count only those the route reaches
  local allRanks = plan.rankCost
  plan.rankCost = 0
  for _, ra in ipairs(rankAt) do
    if ra.at < plan.reached or (ra.at == plan.reached and plan.reached == s0 and s1 > s0) then
      local pos = #plan.steps + 1
      for i, st in ipairs(plan.steps) do
        if (st.at or st.from) >= ra.at then pos = i break end
      end
      table.insert(plan.steps, pos, { kind = "rank", rank = ra.rank, cost = ra.rank.cost or 0, at = ra.at,
        round = Model.RoundAt(P.rounds, max(s0, ra.at - 1)) })      -- before the shopping of a round that starts there
      plan.rankCost = plan.rankCost + (ra.rank.cost or 0)
    end
  end
  plan.safePay = plan.safePay - allRanks + plan.rankCost
  plan.pay = plan.matCost + plan.feeCost + plan.rankCost
  plan.net = plan.pay - plan.back

  -- materials without a price that rule out recipes in the range
  local seen = {}
  plan.unpriced = {}
  for _, r in ipairs(list) do
    if not r.helper and r.x and r.x > s0 and (r.learned or (r.need or 0) < s1) then
      for _, m in ipairs(r.r) do
        if not seen[m[1]] then
          seen[m[1]] = true
          if not unitCost(P, m[1], s1, 0, {}) then plan.unpriced[#plan.unpriced + 1] = m[1] end
        end
      end
    end
  end
  table.sort(plan.unpriced)
  return plan
end

-- The price of the first qty units along a ladder { { price each, count }, ... }. If the supply is too small, the rest
-- is counted at 1.5 x the highest price and the missing count is returned as the second value.
function Model.LadderCost(ladder, qty)
  if not ladder or not ladder[1] then return nil end
  local left, total, last = qty, 0, 0
  for _, l in ipairs(ladder) do
    local n = min(left, l[2])
    total, left, last = total + n * l[1], left - n, l[1]
    if left <= 0 then return total, 0 end
  end
  return total + left * last * 1.5, left
end
