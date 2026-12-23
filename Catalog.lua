local ADDON, ns = ...
-- Catalog: turns ns.Recipes into the model's recipes: what you know, what can be learned and what it costs. No WoW calls;
-- everything about the character comes in through opts, so the tests run the same code.
-- opts = { prof, skill, faction = "A"/"H", known(spell) -> bool, scrollPrice(item) -> copper or nil (AH),
--          owned(item) -> count, blocked = { [spell] = true },
--          vendor = { mode = "worth"/"cheapest"/"never", trip = copper } or nil: recipes sold by vendors }
local Catalog = {}
ns.Catalog = Catalog

-- Stormwind, Orgrimmar, Ironforge, Thunder Bluff, Darnassus, Undercity: you pass those anyway
local CITY = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }
function Catalog.InCity(group, faction)
  for _, id in ipairs(ns.NpcGroups[group] or {}) do
    local n = ns.Npcs[id]
    if n and CITY[n[3]] and (not n[2] or not faction or n[2] == faction) then return true end
  end
  return false
end

-- The cheapest way to learn the recipe: fee, source ("trainer", "vendor", "ah", "bag"), trip; nil if it is not possible.
-- trip = what the walk to the vendor counts as. It is part of the fee when routes are compared, but nobody pays it.
function Catalog.Fee(r, opts)
  if r.fac and opts.faction and r.fac ~= opts.faction then return nil end
  if r.spec and not opts.known(r.spec) then return nil end
  if r.scroll and opts.owned and (opts.owned(r.scroll) or 0) > 0 then return 0, "bag" end
  local fee, src = r.fee, r.fee and "trainer" or nil
  local item = r.scroll and ns.Items[r.scroll]
  local how, trip = opts.vendor, 0
  if how and how.mode == "worth" and not Catalog.InCity(r.v, opts.faction) then trip = how.trip end
  if r.sold and not (how and how.mode == "never") and item and item.b and (not r.vfac or not opts.faction or r.vfac == opts.faction) and (not fee or item.b + trip < fee) then
    fee, src = item.b + trip, "vendor"
  end
  if r.scroll and not r.bop and opts.scrollPrice then
    local p = opts.scrollPrice(r.scroll)
    if p and (not fee or p < fee) then fee, src = p, "ah" end
  end
  return fee, src, src == "vendor" and trip or 0
end

function Catalog.Build(opts)
  local out = {}
  for spell, r in pairs(ns.Recipes) do
    local own = r.p == opts.prof
    local known = opts.known(spell) or (own and r.auto and r.need <= math.max(1, opts.skill or 1))
    if not r.cd and not (opts.blocked and opts.blocked[spell]) and (own or (known and r.out)) then
      local m = { id = spell, name = r.n, y = r.y, x = r.x, su = r.su, out = r.out, q = r.q, need = r.need, r = {}, helper = not own or nil }
      for i = 1, #r.r, 2 do m.r[#m.r + 1] = { r.r[i], r.r[i + 1] } end
      if known then
        m.learned = true
      elseif r.auto then
        m.fee, m.src, m.trainer = 0, "auto", true
      else
        m.fee, m.src, m.trip = Catalog.Fee(r, opts)
        m.trainer = m.src == "trainer" or m.src == "bag" or nil
      end
      if m.learned or m.fee then out[spell] = m end
    end
  end
  return out
end

-- Every item that needs an AH price to plan prof between skill and target: materials, and materials for the
-- intermediates. Vendor goods and soulbound items are skipped.
function Catalog.Materials(recipes, skill, target)
  local makers, seen, list = {}, {}, {}
  for _, m in pairs(recipes) do
    if m.out then makers[m.out] = makers[m.out] or {}; table.insert(makers[m.out], m) end
  end
  local function add(id, depth)
    if seen[id] then return end
    seen[id] = true
    local it = ns.Items[id]
    if it and not it.v and not it.bop then list[#list + 1] = id end
    if depth < 4 then
      for _, m in ipairs(makers[id] or {}) do for _, x in ipairs(m.r) do add(x[1], depth + 1) end end
    end
  end
  for _, m in pairs(recipes) do
    if not m.helper and m.x and m.x > skill and (m.learned or (m.need or 0) < target) then
      for _, x in ipairs(m.r) do add(x[1], 0) end
    end
  end
  table.sort(list)
  return list
end
