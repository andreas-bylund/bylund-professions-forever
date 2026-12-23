local ADDON, ns = ...
-- Live: what the game says about the character: professions, skill, known recipes, bags. All through pcall.
local Live = {}
ns.Live = Live

function Live.Known(spell)
  if IsPlayerSpell then
    local ok, v = pcall(IsPlayerSpell, spell)
    if ok and v then return true end
  end
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local ok, v = pcall(C_SpellBook.IsSpellKnown, spell)
    if ok and v then return true end
  end
  return false
end

-- skill and cap for a profession, nil if you do not have it
function Live.Skill(prof)
  if not (GetProfessions and GetProfessionInfo) then return nil end
  local idx = { pcall(GetProfessions) }
  for i = 2, 7 do
    if idx[1] and idx[i] then
      local ok, _, _, skill, cap, _, _, line = pcall(GetProfessionInfo, idx[i])
      if ok and line == prof then return skill, cap end
    end
  end
end

function Live.Faction()
  local ok, f = pcall(UnitFactionGroup, "player")
  return ok and ((f == "Horde" and "H") or (f == "Alliance" and "A")) or nil
end

function Live.Level()
  local ok, v = pcall(UnitLevel, "player")
  return ok and type(v) == "number" and v > 0 and v or nil
end

-- count in the bags, with bank = true in the bank too
function Live.Count(item, bank)
  local ok, n = pcall(C_Item.GetItemCount, item, bank or false)
  return ok and type(n) == "number" and n or 0
end

-- free slots in the ordinary bags (not a herb bag and the like), nil if the game does not say
function Live.FreeSlots()
  local ok, n = pcall(function()
    local sum = 0
    for bag = 0, 4 do
      local free, kind = C_Container.GetContainerNumFreeSlots(bag)
      if (kind or 0) == 0 then sum = sum + (free or 0) end
    end
    return sum
  end)
  return ok and n or nil
end
-- how many of an item fit in one slot
function Live.Stack(item) return ns.Items[item] and ns.Items[item].st or 1 end

-- the professions Bylund Professions can level: yours first, then the rest in alphabetical order
function Live.Professions()
  local list = {}
  for id, p in pairs(ns.Professions) do
    if p.sub then
      local skill, cap = Live.Skill(id)
      list[#list + 1] = { id = id, name = p.n, skill = skill, cap = cap }
    end
  end
  table.sort(list, function(a, b)
    if (a.skill ~= nil) ~= (b.skill ~= nil) then return a.skill ~= nil end
    return a.name < b.name
  end)
  return list
end
