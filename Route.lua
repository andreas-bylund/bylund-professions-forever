local ADDON, ns = ...
-- Route: the route you have started. It is locked (luck changes counts, not recipes) and saved per character and profession:
--   db.chars[name].routes[profession] = { prof, from, target, reached, stopped, pay, back, net, crafts, matCost, feeCost, rankCost, at,
--     shop = { { item, qty, cost, src = "ah"/"vendor", recipe, spell, base, peak } }, makers = { [item] = spell }, steps }
--   steps (k): start | fetch (r.stock from other characters) | buy | mail | vendor | train { learn = { { spell, cost } / { rank, cost } } } | book / quest { rank }
--   rounds = { { from, to } }, round = the current one: shop is then the list for that round, and every step has .round.
--     | sell                                 what the route has made, before the next round and at the end
--     | getrecipe { spell } | use { spell } | sub { spell, n, item, to } | craft { spell, from, to, n }
--   db.chars[name].mail[item] = bought on the AH, waiting in the mailbox.   .taken[item] = collected of that delivery.   db.chars[name].active = the profession the guide shows
-- A step ticks itself off when the game says it is done, and stays ticked off.
local Live, Planner = ns.Live, ns.Planner
local Route = {}
ns.Route = Route

local function char()
  Planner.State()                        -- creates the record for the character
  local c = ns.db.chars[ns.PlayerKey()]
  c.routes, c.mail, c.taken = c.routes or {}, c.mail or {}, c.taken or {}
  return c
end
local function changed() Planner.Dirty(); ns:Fire("RouteChanged") end

function Route.Get(prof) return char().routes[prof] end
function Route.Active() local c = char(); return c.active and c.routes[c.active] or nil end
function Route.SetActive(prof) char().active = prof; changed() end
function Route.Mail(item) return char().mail[item] or 0 end
function Route.Taken(item) return char().taken[item] or 0 end
-- bought but not collected, or what Syndicator has seen in your mailbox
function Route.InMail(item) return math.max(Route.Mail(item), ns.Stash.Get(item).mail) end
-- what the character owns: bags, bank and mailbox. Have also counts other characters when that is chosen (Stash.lua).
function Route.Own(item) return Live.Count(item, true) + Route.InMail(item) end
function Route.Have(item) return Route.Own(item) + ns.Stash.Count(item) end

-- ---------------------------------------------------------------- the purchases
-- How many are left to buy. Counted from the most you have had, so crafting does not make the row unbought again.
function Route.Remaining(e)
  if e.recipe and e.spell and Live.Known(e.spell) then return 0 end
  if not e.base then return e.qty end    -- a proposal that is not locked
  return math.max(0, e.qty - (e.peak - e.base))
end
function Route.Entries(prof)
  local r = Route.Get(prof)
  if r then return r.shop end
  local res = Planner.Compute(prof)
  return (res.state == "ok" or res.state == "lowscan") and res.shop or {}
end
function Route.Find(prof, item)
  for _, e in ipairs(Route.Entries(prof)) do if e.item == item then return e end end
end

-- A purchase on the AH is done. before = how many you had; what is already in the bags is not in the mailbox.
function Route.Bought(item, qty, before)
  local m = char().mail
  if not next(m) then wipe(char().taken) end                -- a new delivery
  local left = qty - math.max(0, Live.Count(item) - before)
  if left > 0 then m[item] = (m[item] or 0) + left end
  Planner.Dirty()
  Route.Update()
end

-- The materials were not enough: the row is bought again with the count that is missing.
function Route.Need(r, item, n)
  local e
  for _, x in ipairs(r.shop) do if x.item == item and not x.recipe then e = x break end end
  if e and Route.Remaining(e) >= n then return end
  if not e then e = { item = item, src = ns.Items[item] and ns.Items[item].v and "vendor" or "ah" }; r.shop[#r.shop + 1] = e end
  e.qty, e.cost = n, ns.Prices.Cost(item, n) or 0
  e.base = Route.Have(item); e.peak = e.base
  e.short, e.rough = nil, nil
end

-- ---------------------------------------------------------------- rounds
-- number of crafts to buy for, from the skill you have to the end of a craft step. In rounds the expected number, and a few
-- more if the materials are cheap. margin = the safety margin of All at once.
local function crafts(st, skill, margin)
  if skill >= st.to then return 0 end
  local rec, from = ns.Recipes[st.spell], math.max(skill, st.from)
  local m = { y = rec.y, x = rec.x, su = rec.su }
  local e, cost = ns.Model.Expected(m, from, st.to), 0
  if not e then return math.ceil((st.to - from) / (rec.su or 1)) end
  if margin then return ns.Model.SafeCrafts(m, from, st.to, margin) or math.ceil(e - 1e-9) end
  e = math.ceil(e - 1e-9)
  for i = 1, #rec.r, 2 do
    local c = ns.Prices.Cost(rec.r[i], rec.r[i + 1])
    cost = cost and c and cost + c or nil
  end
  return e + ns.Model.Spare(m, from, st.to, e, cost)
end

-- What round k still needs, counted from your skill and what you have right now: leftovers from the round before are used
-- first. The guide sends you for more if luck is bad. Also sets how many intermediates the round makes.
function Route.RoundShop(r, k)
  local skill = Live.Skill(r.prof) or 1
  local view, need, made, makers, shop = {}, {}, {}, {}, {}
  local function have(item) if view[item] == nil then view[item] = Route.Have(item) end return view[item] end
  for _, st in ipairs(r.steps) do if st.round == k and st.k == "sub" then makers[st.item] = st.spell end end
  local function take(spell, n, depth)
    local m = ns.Recipes[spell].r
    for i = 1, #m, 2 do
      local item, q = m[i], m[i + 1] * n
      local use = math.min(have(item), q)
      view[item] = view[item] - use
      local short = q - use
      if short > 0 and makers[item] and depth < 4 then
        local per = ns.Recipes[makers[item]].q or 1
        local c = math.ceil(short / per)
        made[item] = (made[item] or 0) + c
        take(makers[item], c, depth + 1)
        view[item] = have(item) + c * per - short
      elseif short > 0 then need[item] = (need[item] or 0) + short end
    end
  end
  for _, st in ipairs(r.steps) do
    if st.round == k and st.k == "craft" then
      local n, rec = crafts(st, skill, r.margin), ns.Recipes[st.spell]
      if n > 0 then
        take(st.spell, n, 0)
        if rec.out then view[rec.out] = have(rec.out) + n * (rec.q or 1) end      -- a later step may use it
      end
    elseif st.round == k and st.k == "use" and (st.src == "ah" or st.src == "vendor") and not Live.Known(st.spell) then
      local scroll = ns.Recipes[st.spell].scroll
      if Route.Have(scroll) == 0 then
        shop[#shop + 1] = { item = scroll, qty = 1, cost = st.src == "ah" and ns.Prices.Scroll(scroll) or st.cost or 0, src = st.src, recipe = true, spell = st.spell }
      end
    end
  end
  for _, st in ipairs(r.steps) do
    if st.round == k and st.k == "sub" and not st.done and not st.base then st.n = made[st.item] or 0 end
  end
  local mats = {}
  for item, n in pairs(need) do
    local cost, short = ns.Prices.Cost(item, n)
    mats[#mats + 1] = { item = item, qty = n, cost = cost or 0, short = short and short > 0 and short or nil,
      src = ns.Items[item] and ns.Items[item].v and "vendor" or "ah" }
  end
  table.sort(mats, function(a, b) if a.cost ~= b.cost then return a.cost > b.cost end return a.item < b.item end)
  for _, e in ipairs(mats) do shop[#shop + 1] = e end
  for _, e in ipairs(shop) do e.base = Route.Have(e.item); e.peak = e.base end
  return shop
end

-- The materials ran out: need = { [item] = count } for this step. In rounds the rest of the round is counted again, so one
-- trip is enough for all of it.
function Route.NeedAll(r, need)
  local function covered()
    for item, n in pairs(need) do
      local ok
      for _, e in ipairs(r.shop) do if e.item == item and not e.recipe and Route.Remaining(e) >= n then ok = true break end end
      if not ok then return false end
    end
    return true
  end
  if r.rounds and not covered() then r.shop = Route.RoundShop(r, r.round) end
  if not covered() then for item, n in pairs(need) do Route.Need(r, item, n) end end
end

-- ---------------------------------------------------------------- starting and dropping
local function buildSteps(r, plan, learned)
  local steps, taken, round = {}, {}, plan.rounds and 1 or nil
  local function add(st) st.round = round; steps[#steps + 1] = st end
  if not learned then add({ k = "start" }) end
  for _, e in ipairs(r.stock) do if e.alts > 0 then add({ k = "fetch" }) break end end
  local function shopping(ah, vendor)
    if ah then add({ k = "buy" }); add({ k = "mail" }) end
    if vendor then add({ k = "vendor" }) end
  end
  local ah, vendor
  for _, e in ipairs(r.shop) do
    if e.src == "ah" then ah = true elseif not e.recipe then vendor = true end
  end
  shopping(ah, vendor)
  -- a later round starts with its own shopping; the list itself is made when you get there (RoundShop)
  local function sell() if r.own then for _, st in ipairs(steps) do if st.round == round and st.k == "craft" and ns.Recipes[st.spell].out then add({ k = "sell" }) return end end end end
  local function nextRound(k)
    sell()
    round = k
    local fromAH, fromVendor
    for _, b in ipairs(plan.rounds[k].buy) do if ns.Items[b.item] and ns.Items[b.item].v then fromVendor = true else fromAH = true end end
    for _, st in ipairs(plan.steps) do if st.round == k and st.kind == "learn" and st.recipe.src == "ah" then fromAH = true end end
    shopping(fromAH, fromVendor)
  end

  -- what a trainer teaches, and the skill it requires (nil = not at a trainer)
  local function lesson(st)
    if st.kind == "learn" and st.recipe.src == "trainer" then
      return { spell = st.recipe.id, cost = st.cost }, ns.Recipes[st.recipe.id].need or 0
    elseif st.kind == "rank" and not st.rank.book and not st.rank.quest then
      return { rank = st.rank.cap, cost = st.cost }, st.rank.skill or 0
    end
  end
  for i, st in ipairs(plan.steps) do
    if not taken[i] then
      if round and st.round > round then nextRound(st.round) end
      if lesson(st) then
        -- one visit to the trainer: take along everything further ahead that you already qualify for
        local learn = {}
        for n = i, #plan.steps do
          local l, need = lesson(plan.steps[n])
          if l and not taken[n] and (n == i or need <= st.at) then learn[#learn + 1] = l; taken[n] = true end
        end
        add({ k = "train", learn = learn, at = st.at })
      elseif st.kind == "rank" then
        add({ k = st.rank.quest and "quest" or "book", rank = st.rank.cap, at = st.at })
      elseif st.kind == "learn" then
        if st.recipe.src == "vendor" then add({ k = "getrecipe", spell = st.recipe.id }) end
        if st.recipe.src ~= "auto" then add({ k = "use", spell = st.recipe.id, src = st.recipe.src, cost = st.cost }) end
      elseif st.kind == "sub" then
        r.makers[st.item] = st.recipe.id
        local to
        for n = i + 1, #plan.steps do if plan.steps[n].kind == "craft" then to = plan.steps[n].to break end end
        add({ k = "sub", spell = st.recipe.id, n = st.crafts, item = st.item, to = to or r.reached })
      else
        add({ k = "craft", spell = st.recipe.id, from = st.from, to = st.to, n = st.crafts })
      end
    end
  end
  sell()
  return steps
end

-- Locks the route the Plan tab shows. nil if there is none.
function Route.Start(prof)
  local old = Route.Get(prof)
  if old then return old end
  Planner.Dirty()
  local res = Planner.Compute(prof)
  local plan = res.plan
  if not (plan and (res.state == "ok" or res.state == "lowscan") and #plan.steps > 0) then return nil end
  local r = { prof = prof, from = res.skill, target = res.target, reached = plan.reached, stopped = plan.stopped, at = ns.Now(),
    pay = plan.pay, back = plan.back, net = plan.net, crafts = plan.crafts,
    matCost = plan.matCost, feeCost = plan.feeCost, rankCost = plan.rankCost, shop = {}, makers = {} }
  for i, e in ipairs(res.shop) do
    local have = Route.Have(e.item)
    r.shop[i] = { item = e.item, qty = e.qty, cost = e.cost, src = e.src, recipe = e.recipe, spell = e.spell,
      short = e.short, rough = e.rough, base = have, peak = have }
  end
  r.stock = {}
  for i, e in ipairs(res.stock) do
    r.stock[i] = { have = true, item = e.item, qty = e.qty, own = e.own, alts = e.alts, who = e.who, goal = Live.Count(e.item, true) + e.alts }
  end
  if plan.rounds then
    r.rounds, r.round = {}, 1
    if ns.db.settings.mode ~= "rounds" then r.margin = Planner.Confidence() end
    for i, x in ipairs(plan.rounds) do r.rounds[i] = { from = x.from, to = x.to } end
  end
  r.own = {}                             -- what you had before of the things the route makes: never sold
  for _, st in ipairs(plan.steps) do
    local out = st.kind == "craft" and ns.Recipes[st.recipe.id].out
    if out then r.own[out] = Live.Count(out, true) end
  end
  r.steps = buildSteps(r, plan, res.learned)
  local c = char()
  c.routes[prof], c.active = r, prof
  Planner.Dirty()
  Route.Update()
  return r
end

-- Drops the route. What you have bought counts as yours when a new plan is made.
function Route.Drop(prof)
  local c = char()
  c.routes[prof] = nil
  if c.active == prof then c.active = next(c.routes) end
  changed()
end

-- What the route has made and does not need any more: { { item, n, value } }, sum, number of items.
function Route.Sellable(r)
  local list, sum, count, keep = {}, 0, 0, {}
  if not r.own then return list, 0, 0 end                   -- started before 2.8.0
  for _, st in ipairs(r.steps) do
    if not st.done and (st.k == "craft" or st.k == "sub") then
      local m = ns.Recipes[st.spell].r
      for i = 1, #m, 2 do keep[m[i]] = true end
    end
  end
  for item, own in pairs(r.own) do
    local price = ns.Prices.Sell(item) or 0
    -- stacks: yours and the new ones cannot be told apart
    local n = (own == 0 or Live.Stack(item) == 1) and Live.Count(item) - own or 0
    if n > 0 and price > 0 and not keep[item] then
      list[#list + 1] = { item = item, n = n, value = n * price }
      sum, count = sum + n * price, count + n
    end
  end
  table.sort(list, function(a, b) if a.value ~= b.value then return a.value > b.value end return a.item < b.item end)
  return list, sum, count
end

-- ---------------------------------------------------------------- progress
function Route.Rank(prof, cap)
  for _, x in ipairs(ns.Ranks[prof] or {}) do if x.cap == cap then return x end end
end
function Route.Learned(r, l)
  if l.spell then return Live.Known(l.spell) end
  local _, cap = Live.Skill(r.prof)
  return (cap or 0) >= l.rank
end

-- has what another character held arrived?
function Route.Fetched(e) return Live.Count(e.item, true) >= e.goal end

local function shopDone(r, want)
  for _, e in ipairs(r.shop) do if want(e) and Route.Remaining(e) > 0 then return false end end
  return true
end

local function satisfied(r, st)
  local skill, cap = Live.Skill(r.prof)
  local k = st.k
  if k == "start" then return skill ~= nil
  elseif k == "fetch" then
    for _, e in ipairs(r.stock) do if e.alts > 0 and not Route.Fetched(e) then return false end end
    return true
  elseif k == "buy" then return shopDone(r, function(e) return e.src == "ah" end)
  elseif k == "vendor" then
    if shopDone(r, function(e) return e.src == "vendor" and not e.recipe end) then return true end
    -- full bags and nothing to sell: start with what you have, the guide sends you for the rest
    if Live.FreeSlots() ~= 0 or (select(3, Route.Sellable(r))) > 0 then return false end
    for _, e in ipairs(r.shop) do if e.src == "vendor" and not e.recipe and Live.Count(e.item) == 0 then return false end end
    return true
  elseif k == "mail" then
    local waiting, taken
    for _, e in ipairs(r.shop) do
      if Route.Mail(e.item) > 0 then waiting = true end
      if Route.Taken(e.item) > 0 then taken = true end
    end
    return not waiting or taken and Live.FreeSlots() == 0      -- full bags: the rest stays in the mailbox until it is needed
  elseif k == "train" then
    for _, l in ipairs(st.learn) do if not Route.Learned(r, l) then return false end end
    return true
  elseif k == "book" or k == "quest" then return (cap or 0) >= st.rank
  elseif k == "sell" then return (select(3, Route.Sellable(r))) == 0
  elseif k == "getrecipe" then return Live.Known(st.spell) or Route.Have(ns.Recipes[st.spell].scroll) > 0
  elseif k == "use" then return Live.Known(st.spell)
  elseif k == "sub" then
    if (skill or 0) >= st.to then return true end
    if not st.base then st.base = Live.Count(st.item) end
    return Live.Count(st.item) >= st.base + st.n * (ns.Recipes[st.spell].q or 1)
  elseif k == "craft" then return (skill or 0) >= st.to end
  return false
end

-- current step: number and step, nil when everything is done
function Route.Current(r)
  for i, st in ipairs(r.steps) do if not st.done then return i, st end end
end

-- Jump to a step: everything before it counts as done, it and the rest are done again. hold = you chose the step yourself,
-- so it is not ticked off until you move on.
function Route.Goto(r, i)
  local buyInstead
  for n, st in ipairs(r.steps) do
    if n < i and not st.done and st.k == "mail" then wipe(char().mail); wipe(char().taken) end   -- "I have already emptied the mailbox"
    if n < i and not st.done and st.k == "fetch" then buyInstead = true end
    st.done, st.hold = n < i or nil, nil
    if n >= i then st.base = nil end
  end
  if buyInstead then                     -- the fetch was skipped: do not count on other characters, buy instead
    ns.Stash.Set(false)
    for _, e in ipairs(r.stock) do
      if e.alts > 0 and not Route.Fetched(e) then Route.Need(r, e.item, e.goal - Live.Count(e.item, true)) end
    end
  end
  local st = r.steps[i]
  if st and satisfied(r, st) then st.hold = true end
  Route.Update()
end

function Route.Update()
  if not ns.db then return end
  ns.Skillup.Apply()
  local c = char()
  for _, r in pairs(c.routes) do
    for _, e in ipairs(r.shop) do                          -- up to 2.6.1 a recipe could be noted as many when one was bought
      if e.recipe and (c.mail[e.item] or 0) > 1 then
        c.mail[e.item] = Live.Count(e.item) == 0 and (c.taken[e.item] or 0) == 0 and not (e.spell and Live.Known(e.spell)) and 1 or nil
      end
    end
    for _, e in ipairs(r.shop) do e.peak = math.max(e.peak, Route.Have(e.item)) end
    for _, st in ipairs(r.steps) do
      if not st.done then
        if st.round and st.round ~= r.round then r.round = st.round; r.shop = Route.RoundShop(r, st.round) end
        if st.hold or not satisfied(r, st) then break end
        st.done = true
      end
    end
  end
  ns:Fire("RouteChanged")                -- not Dirty: a proposal is not recalculated for every thing that lands in the bags
end
local function later() ns.Debounce("RouteUpdate", 0.2, Route.Update) end

-- The mailbox: what lands in the bags while it is open is no longer on its way.
local mailOpen, seen = 0, {}
local function mailCounts()
  for item in pairs(char().mail) do seen[item] = Live.Count(item) end
end
ns:On("MAIL_SHOW", function() mailOpen = math.huge; wipe(seen); mailCounts() end)
ns:On("MAIL_CLOSED", function() if mailOpen > 0 then mailOpen = ns.Scan.Clock() + 3 end end)
ns:On("BAG_UPDATE_DELAYED", function()
  if ns.Scan.Clock() <= mailOpen then
    local m, taken = char().mail, char().taken
    for item, n in pairs(m) do
      local got = Live.Count(item) - (seen[item] or 0)
      if got > 0 then taken[item] = (taken[item] or 0) + math.min(got, n) end
      if got > 0 then m[item] = n > got and n - got or nil end
    end
    mailCounts()
  end
  later()
end)
for _, e in ipairs({ "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "UPDATE_TRADESKILL_CAST_STOPPED", "PLAYER_LEVEL_UP", "TRAIT_CONFIG_UPDATED", "ZONE_CHANGED_NEW_AREA" }) do ns:On(e, later) end
