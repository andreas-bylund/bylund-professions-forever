-- The model on the real data, with made-up but fixed prices. Checks that every profession gives a valid route.
local ns = {}
for _, f in ipairs({ "Data/Recipes", "Data/Items", "Data/Npcs", "Model", "Catalog" }) do assert(loadfile(ADDON_DIR .. "/" .. f .. ".lua"))("BylundProfessions", ns) end
local pass, fail = 0, 0
local function check(c, msg) if c then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. msg) end end

-- the data hangs together
for id, r in pairs(ns.Recipes) do
  for i = 1, #r.r, 2 do if not ns.Items[r.r[i]] then check(false, "reagent without item " .. id) end end
  if r.scroll and not ns.Items[r.scroll] then check(false, "scroll without item " .. id) end
  for _, g in ipairs({ r.t or false, r.v or false }) do if g and not ns.NpcGroups[g] then check(false, "npc group " .. id) end end
end
for _, g in ipairs(ns.NpcGroups) do for _, id in ipairs(g) do if not ns.Npcs[id] then check(false, "npc " .. id) end end end

function Run(prof, skill, target, price, scroll, opts)
  opts = opts or {}
  local recipes = ns.Catalog.Build({ prof = prof, skill = skill, faction = "H", known = opts.known or function() return false end, scrollPrice = scroll })
  local cap = skill < 75 and 75 or skill < 150 and 150 or skill < 225 and 225 or 300
  local t = os.clock()
  local plan = ns.Model.Plan({ recipes = recipes, skill = skill, cap = cap, target = target, level = 60, ranks = ns.Ranks[prof],
    sell = function(i) return ns.Items[i] and ns.Items[i].s end, timeCost = opts.timeCost, cost = function(i, q)
      local it = ns.Items[i]
      if it and it.v then return it.b * q end
      local p = price(i); return p and p * q
    end })
  return plan, os.clock() - t, recipes
end

for prof, info in pairs(ns.Professions) do
  if info.sub then
    local price = function(i) local it = ns.Items[i]; return it and not it.bop and (it.s or 25) * 4 end
    local plan, secs = Run(prof, 1, 300, price, function(i) local it = ns.Items[i]; return i % 3 == 0 and (it.b or 1000) * 2 end)
    local at, cap = 1, 75
    local learned = {}
    for _, st in ipairs(plan.steps) do
      if st.kind == "rank" then cap = st.rank.cap
      elseif st.kind == "learn" then learned[st.recipe.id] = true; check((st.recipe.need or 0) <= st.at, info.n .. ": learns too early") end
      if st.kind == "craft" or st.kind == "sub" then check(st.recipe.learned or learned[st.recipe.id], info.n .. ": crafts before learning " .. st.recipe.name) end
      if st.kind == "craft" then
        check(st.from >= at and st.to <= cap, ("%s: %s %d-%d outside %d-%d"):format(info.n, st.recipe.name, st.from, st.to, at, cap))
        check(st.safe >= st.crafts, info.n .. ": margin below expected")
        at = st.to
      end
    end
    check(plan.reached == 300 or plan.stopped, info.n .. ": stops without a reason")
    print(("%-15s to %d%s  %d steps  %d crafts  %.0f ms"):format(info.n, plan.reached, plan.stopped and " (" .. plan.stopped .. ")" or "", #plan.steps, plan.crafts, secs * 1000))
  end
end
print(("real: %d passed, %d failed"):format(pass, fail))
return fail == 0
