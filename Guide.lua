local ADDON, ns = ...
-- Guide: turns a step of the locked route into text and a button. Draws nothing (UI_Guide.lua). When the materials run
-- out, what is missing goes on the shopping list (Route.Need).
--   Guide.Title(r, st) -> heading, sub line                     one row in the lists
--   Guide.View(r) -> { index, of, title, lines = { { text, done, warn, item, spell } }, button = { text, on, click }, npc }
local L = ns.L
local Live, Route, Buy, Model = ns.Live, ns.Route, ns.Buy, ns.Model
local Guide = {}
ns.Guide = Guide

local function item(id) return ns.Items[id] and ns.Items[id].n or ns.W.ItemName(id) end
local function recipe(spell) return ns.Recipes[spell].n end
local function profName(id) return ns.Professions[id].n end
local function lesson(r, l)
  if l.spell then return recipe(l.spell) end
  return Route.Rank(r.prof, l.rank).name .. " " .. profName(r.prof)
end

-- ---------------------------------------------------------------- where the NPCs are
local function spot(map, x, y)
  if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return end
  local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
  if ok and continent and pos then return continent, pos.x, pos.y end
end
local function player()
  local ok, map = pcall(function() return C_Map.GetBestMapForUnit("player") end)
  if not (ok and map) then return end
  local ok2, p = pcall(C_Map.GetPlayerMapPosition, map, "player")
  if ok2 and p then return map, spot(map, p.x, p.y) end
  return map
end

-- The NPC that covers most of the groups, and the nearest of those. { name, map, x, y, zone }
function Guide.FindNpc(groups)
  local side, score = Live.Faction(), {}
  for _, g in ipairs(groups) do
    for _, id in ipairs(ns.NpcGroups[g] or {}) do
      local n = ns.Npcs[id]
      if n and n[3] and (not n[2] or not side or n[2] == side) then score[id] = (score[id] or 0) + 1 end
    end
  end
  local map, continent, px, py = player()
  local best, bestScore, bestDist
  for id, s in pairs(score) do
    local n = ns.Npcs[id]
    local d = n[3] == map and 1e8 or 1e12
    if continent then
      local c, x, y = spot(n[3], n[4] / 100, n[5] / 100)
      if c == continent then d = math.sqrt((x - px) ^ 2 + (y - py) ^ 2) end
    end
    if not best or s > bestScore or (s == bestScore and (d < bestDist or (d == bestDist and id < best))) then
      best, bestScore, bestDist = id, s, d
    end
  end
  if not best then return nil end
  local n = ns.Npcs[best]
  local ok, info = pcall(function() return C_Map.GetMapInfo(n[3]) end)
  return { name = n[1], map = n[3], x = n[4], y = n[5], zone = ok and info and info.name or "?" }
end

function Guide.ShowOnMap(npc)
  if type(TomTom) == "table" and TomTom.AddWaypoint then
    pcall(TomTom.AddWaypoint, TomTom, npc.map, npc.x / 100, npc.y / 100, { title = npc.name, from = ADDON })
  end
  pcall(function()
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(npc.map, npc.x / 100, npc.y / 100))
    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
  end)
end

-- ---------------------------------------------------------------- crafting
local function openProf()
  local T = C_TradeSkillUI
  local ok, info = pcall(function() return T.IsTradeSkillReady() and T.GetBaseProfessionInfo() end)
  return ok and type(info) == "table" and info.professionID or nil
end

-- how many you can make with what is in your bags
local function possible(spell)
  local r, n = ns.Recipes[spell].r, math.huge
  for i = 1, #r, 2 do n = math.min(n, math.floor(Live.Count(r[i]) / r[i + 1])) end
  return n == math.huge and 0 or n
end

-- the next craft that is possible: the recipe itself, otherwise a missing intermediate. spell, count
local function nextCraft(r, spell, want, depth)
  local n = possible(spell)
  if n > 0 then return spell, math.min(n, want) end
  if (depth or 0) >= 4 then return nil end
  local m = ns.Recipes[spell].r
  for i = 1, #m, 2 do
    local maker, short = r.makers[m[i]], want * m[i + 1] - Live.Count(m[i])
    if maker and short > 0 then
      local s, k = nextCraft(r, maker, math.ceil(short / (ns.Recipes[maker].q or 1)), (depth or 0) + 1)
      if s then return s, k end
    end
  end
end

-- what is missing even with the bank and the mailbox. need[item] = count, elsewhere[item] = true: it is there
local function missing(r, spell, want, need, elsewhere, depth)
  local m = ns.Recipes[spell].r
  for i = 1, #m, 2 do
    local id, q = m[i], m[i + 1] * want
    local bags, all = Live.Count(id), Route.Have(id)
    if bags < q and all > bags then elsewhere[id] = true end
    if all < q then
      local maker = depth < 4 and r.makers[id]
      if maker then missing(r, maker, math.ceil((q - all) / (ns.Recipes[maker].q or 1)), need, elsewhere, depth + 1)
      else need[id] = (need[id] or 0) + q - all end
    end
  end
end

-- expected number of crafts left, the number that is enough 9 times out of 10, and how many one click starts: at least the
-- crafts that are certainly needed, and more as long as the risk of making one too many stays under 10 %. An addon cannot
-- stop a row of crafts once it has started.
local function craftsLeft(spell, skill, to)
  local rec = ns.Recipes[spell]
  local m = { y = rec.y, x = rec.x, su = rec.su }
  local e = Model.Expected(m, skill, to)
  local points = math.ceil((to - skill) / (rec.su or 1))
  return e and math.ceil(e - 1e-9) or points, e and Model.SafeCrafts(m, skill, to, ns.Planner.Confidence()) or points,
    e and math.max(points, Model.SafeCrafts(m, skill, to, 0.1)) or points
end
Guide.CraftsLeft = craftsLeft

-- a button that uses an item in the bags. A click on it goes to the game's own secure button (UseButton in UI_Guide.lua),
-- which cannot be used in combat. At a vendor, using an item sells it.
local function useButton(id, text)
  if Live.Count(id) == 0 then return nil end
  if Buy.AtMerchant() then return { text = L.BTN_CLOSE_VENDOR, on = false } end
  local fight = InCombatLockdown and InCombatLockdown()
  return { text = fight and L.BTN_COMBAT or text, on = not fight, item = not fight and id or nil }
end

function Guide.Clock(s)
  s = math.max(0, math.ceil(s))
  if s >= 3600 then return ("%d:%02d:%02d"):format(math.floor(s / 3600), math.floor(s % 3600 / 60), s % 60) end
  return ("%d:%02d"):format(math.floor(s / 60), s % 60)
end
-- while crafting: crafts left with the current one, and seconds left (nil if unknown). GetRemainingRecasts leaves out the
-- craft in progress.
function Guide.Casting()
  local ok, queued = pcall(C_TradeSkillUI.GetRemainingRecasts)
  queued = ok and type(queued) == "number" and queued or 0
  local ok2, now, each = pcall(function()
    local _, _, _, from, to, trade = UnitCastingInfo("player")
    if trade then return math.max(0, to / 1000 - GetTime()), (to - from) / 1000 end
  end)
  if ok2 and now then
    Guide.each = each
    return queued + 1, now + queued * each
  end
  if queued > 0 then return queued, Guide.each and queued * Guide.each end      -- between two crafts
end

local function craftButton(spell, n)
  local rec = ns.Recipes[spell]
  if openProf() ~= rec.p then
    return { text = L.BTN_OPEN:format(profName(rec.p)), on = true, click = function() pcall(C_TradeSkillUI.OpenTradeSkill, rec.p) end }
  end
  if not rec.out then     -- an enchant needs an item as its target: show the recipe, the rest is done in the profession window
    return { text = L.BTN_ENCHANT:format(rec.n), on = true, click = function() pcall(C_TradeSkillUI.OpenRecipe, spell) end }
  end
  local function text()
    local left, secs = Guide.Casting()
    if not left then return L.BTN_CRAFT:format(rec.n, n) end
    return secs and L.BTN_CASTING_TIME:format(left, Guide.Clock(secs)) or L.BTN_CASTING:format(left)
  end
  return { text = text(), tick = Guide.Casting() and text or nil, on = true,
    click = function() pcall(C_TradeSkillUI.CraftRecipe, spell, n) end }
end

-- the lines and the button for a craft step. want = how many one click may start, safe = how many the materials should last for
local function craftView(r, v, spell, want, safe)
  local function line(text, o) o = o or {}; o.text = text; v.lines[#v.lines + 1] = o end
  if not Live.Known(spell) and not ns.Recipes[spell].auto then line(L.G_NOT_LEARNED:format(recipe(spell)), { warn = true }) return end
  local s, n = nextCraft(r, spell, want)
  local free = Live.FreeSlots()
  local out = s and ns.Recipes[s].out
  if free and out and Live.Stack(out) == 1 then n = math.min(n, math.max(1, free)) end      -- one slot each: not more than fit
  local m = ns.Recipes[s or spell].r
  local lot = s and n or want
  for i = 1, #m, 2 do
    local have = Live.Count(m[i])
    line(L.G_COUNT:format(have, m[i + 1] * lot, item(m[i])), { item = m[i], done = have >= m[i + 1] * lot })
  end
  if s then
    v.button = craftButton(s, n)
    if openProf() == ns.Recipes[s].p then
      local ok, reqs = pcall(C_TradeSkillUI.GetRecipeRequirements, s)
      for _, q in ipairs(ok and type(reqs) == "table" and reqs or {}) do
        if q.met == false and q.name then line(L.G_REQUIRES:format(q.name), { warn = true }) end
      end
    end
    if free == 0 then line(L.G_BAGS, { warn = true }) end
    return
  end
  local need, elsewhere = {}, {}
  missing(r, spell, 1, need, elsewhere, 0)
  if next(need) then                       -- not even enough for one: buy enough for the whole step
    need = {}
    missing(r, spell, safe, need, {}, 0)
    Route.NeedAll(r, need)
    local ids = {}
    for id in pairs(need) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do line(L.G_NEED_MORE:format(need[id], item(id)), { warn = true, item = id }) end
    v.buy = true
    return
  end
  for id in pairs(elsewhere) do
    local alt = ns.Stash.Get(id).who[1]
    line(Route.InMail(id) > 0 and L.G_FETCH_MAIL:format(item(id))
      or (Live.Count(id, true) > Live.Count(id) or not alt) and L.G_FETCH_BANK:format(item(id))
      or L.G_FETCH_ALT:format(item(id), alt[1]), { warn = true, item = id })
  end
end

-- ---------------------------------------------------------------- the steps
function Guide.Title(r, st)
  local k = st.k
  if k == "start" then return L.G_START:format(profName(r.prof)), L.BY_TRAINER
  elseif k == "buy" or k == "vendor" then
    local title, many = k == "buy" and L.G_BUY or L.G_VENDOR, r.rounds and #r.rounds > 1 and st.round
    if many then
      local x = r.rounds[many]
      return L.G_ROUND_TITLE:format(title, many, #r.rounds), L.G_ROUND_SUB:format(x.from, x.to)
    end
    local n = 0
    for _, e in ipairs(r.shop) do
      if (k == "buy" and e.src == "ah") or (k == "vendor" and e.src == "vendor" and not e.recipe) then n = n + 1 end
    end
    return title, L.G_BUY_SUB:format(n)
  elseif k == "mail" then return L.G_MAIL, ""
  elseif k == "sell" then return L.G_SELL, L.G_SELL_SUB
  elseif k == "fetch" then return L.G_FETCH, L.G_FETCH_SUB
  elseif k == "train" then
    local names = {}
    for i, l in ipairs(st.learn) do names[i] = lesson(r, l) end
    return L.G_TRAIN, table.concat(names, ", ")
  elseif k == "book" then return L.G_BOOK:format(Route.Rank(r.prof, st.rank).name, profName(r.prof)), L.BY_BOOK
  elseif k == "quest" then return L.G_QUEST:format(Route.Rank(r.prof, st.rank).name, profName(r.prof)), L.G_QUEST_SUB
  elseif k == "getrecipe" then return L.G_GET:format(item(ns.Recipes[st.spell].scroll)), L.SRC_vendor
  elseif k == "use" then return L.G_USE:format(item(ns.Recipes[st.spell].scroll)), L.G_USE_SUB
  elseif k == "sub" then return L.G_SUB:format(recipe(st.spell), st.n), L.STEP_SUB_SUB end
  return L.G_CRAFT:format(recipe(st.spell), st.to), L.G_SKILL:format(st.from, st.to)
end

-- the icon: spellID or item for a step, nil = generic
function Guide.Icon(st)
  if st.k == "craft" or st.k == "sub" then return ns.Recipes[st.spell].out, st.spell end
  if st.k == "use" or st.k == "getrecipe" then return ns.Recipes[st.spell].scroll, nil end
end

local function shopLines(r, v, want)
  for _, e in ipairs(r.shop) do
    if want(e) then
      local left = Route.Remaining(e)
      v.lines[#v.lines + 1] = { text = L.G_COUNT:format(e.qty - left, e.qty, item(e.item)),
        done = left <= 0, item = e.item }
    end
  end
end

function Guide.View(r)
  local skill, cap = Live.Skill(r.prof)
  skill = skill or 0
  local i, st = Route.Current(r)
  local v = { index = i, of = #r.steps, lines = {} }
  local function line(text, o) o = o or {}; o.text = text; v.lines[#v.lines + 1] = o end
  if not st then
    v.title = L.G_FINISHED
    line(skill >= r.target and L.G_FINISHED_SUB:format(profName(r.prof), skill)
      or L.G_ENDED_SUB:format(profName(r.prof), skill, r.target), { done = skill >= r.target })
    return v
  end
  v.title = Guide.Title(r, st)
  local function roundLine()
    local x = r.rounds and #r.rounds > 1 and st.round and r.rounds[st.round]
    if x then line(L.G_ROUND_SUB:format(x.from, x.to), { npc = true }) end
  end
  local k, groups = st.k, {}
  if k == "start" then
    line(L.STEP_START_SUB)
    local first = ns.Ranks[r.prof] and ns.Ranks[r.prof][1]
    if first and first.t then groups[1] = first.t end
  elseif k == "fetch" then
    line(L.G_FETCH_SUB)
    for _, e in ipairs(r.stock) do
      if e.alts > 0 then
        for _, w in ipairs(e.who) do line(L.G_FETCH_LINE:format(w[2], item(e.item), w[1]), { item = e.item, done = Route.Fetched(e) }) end
      end
    end
  elseif k == "buy" then
    roundLine()
    shopLines(r, v, function(e) return e.src == "ah" end)
    v.buy = true
  elseif k == "vendor" then
    line(L.G_VENDOR_ANY)
    if Live.FreeSlots() == 0 then line(L.G_BAGS, { warn = true }) end
    roundLine()
    shopLines(r, v, function(e) return e.src == "vendor" and not e.recipe end)
    v.buy = true
  elseif k == "sell" then
    for _, e in ipairs((Route.Sellable(r))) do line(L.G_SELL_LINE:format(e.n, item(e.item), ns.Money(e.value)), { item = e.item }) end
    line(L.G_SELL_KEEP, { npc = true })
    v.button = { text = L.BTN_NEED_VENDOR, on = false }
  elseif k == "mail" then
    if Live.FreeSlots() == 0 then line(L.G_BAGS, { warn = true }) end
    for _, e in ipairs(r.shop) do
      local left, got = Route.Mail(e.item), Route.Taken(e.item)
      if left + got > 0 then line(L.G_COUNT:format(got, got + left, item(e.item)), { item = e.item, done = left <= 0 }) end
    end
  elseif k == "train" then
    for _, l in ipairs(st.learn) do
      local rank = l.rank and Route.Rank(r.prof, l.rank)
      local ok = Route.Learned(r, l)
      line(((l.cost or 0) > 0 and L.G_TRAIN_ONE or L.G_TRAIN_FREE):format(lesson(r, l), ns.Money(l.cost)), { done = ok, spell = l.spell })
      if rank and not ok and (rank.level or 0) > (Live.Level() or 99) then line(L.G_LEVEL:format(rank.level), { warn = true }) end
      local g = rank and rank.t or l.spell and ns.Recipes[l.spell].t
      if g and not ok then groups[#groups + 1] = g end
    end
  elseif k == "book" or k == "quest" then
    local rank = Route.Rank(r.prof, st.rank)
    line(rank.book and L.G_BOOK_BUY:format(item(rank.book)) or L.G_QUEST_SUB, { item = rank.book })
    if rank.book then v.button = useButton(rank.book, L.BTN_USE:format(rank.name)) end
    if (rank.level or 0) > (Live.Level() or 99) then line(L.G_LEVEL:format(rank.level), { warn = true }) end
    if rank.v or rank.t then groups[1] = rank.v or rank.t end
  elseif k == "getrecipe" then
    local e = Route.Find(r.prof, ns.Recipes[st.spell].scroll)
    line(L.SRC_vendor .. (e and (", " .. ns.Money(e.cost)) or ""), { item = ns.Recipes[st.spell].scroll })
    groups[1] = ns.Recipes[st.spell].v
    v.buy = true
  elseif k == "use" then
    local scroll = ns.Recipes[st.spell].scroll
    local where = Live.Count(scroll) > 0 and L.G_USE_SUB or Route.InMail(scroll) > 0 and L.G_USE_MAIL
      or Live.Count(scroll, true) > 0 and L.G_USE_BANK or ns.Stash.Count(scroll) > 0 and L.G_USE_ALT:format(ns.Stash.Get(scroll).who[1][1]) or L.G_USE_NONE
    line(where, { item = scroll, warn = where == L.G_USE_NONE })
    v.button = useButton(scroll, L.BTN_USE:format(recipe(st.spell)))
  elseif k == "sub" then
    local q = ns.Recipes[st.spell].q or 1
    local made = math.max(0, Live.Count(st.item) - (st.base or Live.Count(st.item)))
    line(L.G_COUNT:format(made, st.n * q, item(st.item)), { item = st.item })
    local left = math.max(1, math.ceil((st.n * q - made) / q))
    craftView(r, v, st.spell, left, left)
  else
    local e, safe, click = craftsLeft(st.spell, math.max(skill, 1), st.to)
    line(L.G_CRAFT_LINE:format(skill, st.to, e), { spell = st.spell })
    local p = Model.Chance(ns.Recipes[st.spell], math.max(skill, 1))
    if p < 1 and p > 0 then line(L.G_CHANCE:format(math.floor(p * 100 + 0.5)), { npc = true }) end
    if cap and skill >= cap and skill < st.to then line(L.G_CAP:format(cap), { warn = true }) end
    if not ns.Recipes[st.spell].out then line(L.G_ENCHANT_LINE) end
    craftView(r, v, st.spell, math.max(1, click), math.max(1, r.rounds and e or safe))
  end
  if #groups > 0 then
    v.npc = Guide.FindNpc(groups)
    if v.npc then line(L.G_WHERE:format(v.npc.name, v.npc.zone, v.npc.x, v.npc.y), { npc = true }) end
  end
  -- at a vendor, whatever the step is: buy what the list needs, then sell what the route has made. Sell first in the selling
  -- step and when the bags are full. The button never changes while you craft, and a craft that can start is not replaced by
  -- selling as long as there is room.
  local crafting = k == "craft" or k == "sub"
  if Buy.AtMerchant() and not Buy.Pending() and not (crafting and v.button and Guide.Casting()) then
    local _, sum, n = Route.Sellable(r)
    if crafting and v.button and Live.FreeSlots() ~= 0 then n = 0 end
    if k ~= "buy" and k ~= "sell" and #Buy.VendorPlan(r.prof) > 0 and not (n > 0 and Live.FreeSlots() == 0) then v.buy, v.button = true, nil
    else
      if n > 0 then
        v.buy = nil
        v.button = { text = Buy.Selling() and L.BTN_SELLING or L.BTN_SELL:format(n, ns.Money(sum)), on = not Buy.Selling(), click = function() Buy.SellClick(r.prof) end }
      end
    end
  end
  if v.buy and not v.button then
    local text, on, click, short = Buy.Button(r.prof, k == "buy")
    v.ah = k == "buy"
    text = short or text
    v.button = { text = text, on = on, click = click }
  end
  return v
end

-- the guide shows a craft as soon as it starts and stops
local f = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do pcall(f.RegisterEvent, f, e) end
for _, e in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_INTERRUPTED" }) do pcall(f.RegisterUnitEvent, f, e, "player") end
f:SetScript("OnEvent", function() if ns.db then ns:Fire("CraftChanged") end end)
