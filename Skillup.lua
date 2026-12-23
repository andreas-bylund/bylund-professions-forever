local ADDON, ns = ...
-- Skillup: the chance that a craft gives skill. The Legacy perk Working Overtime ("increases your chance to gain a skill
-- increase ... by X%"), and a log of your own yellow and green crafts that shows whether the model's chance is right.
-- The perk counts as relative (50 % becomes 60 % at rank 5). The game does not say if it adds percentage points instead;
-- relative is the careful choice, the materials are enough in both cases. The log keeps both, so it can be settled.
local Live, Model = ns.Live, ns.Model
local Skillup = {}
ns.Skillup = Skillup

local TREE, NODE = 1187, 110290          -- the Legacy tree Professions, spell 1225451 (DB2 1.60.1.71619)
Skillup.PER_RANK, Skillup.MAX_RANK = 0.04, 5

-- 0-5, nil if the Legacy tree cannot be read
function Skillup.Rank()
  local ok, rank = pcall(function() return C_Traits.GetNodeInfo(C_Traits.GetConfigIDByTreeID(TREE), NODE).activeRank end)
  if not ok or type(rank) ~= "number" then return nil end
  return math.max(0, math.min(Skillup.MAX_RANK, rank))
end
function Skillup.Bonus() return (Skillup.Rank() or 0) * Skillup.PER_RANK end
-- the model uses the character's bonus
function Skillup.Apply() Model.bonus = Skillup.Bonus() end

-- ---------------------------------------------------------------- the log
-- db.skillups[rank] = { n, got, plain, rel, add }: crafts, skill points, and expected without the perk / relative / percentage points
local last
local function settle(c)
  if last ~= c then return end
  last = nil
  local skill = Live.Skill(c.prof)
  if not skill then return end
  local t = ns.db.skillups[c.rank] or { n = 0, got = 0, plain = 0, rel = 0, add = 0 }
  ns.db.skillups[c.rank] = t
  local b = c.rank * Skillup.PER_RANK
  t.n, t.got = t.n + 1, t.got + (skill > c.skill and 1 or 0)
  t.plain, t.rel, t.add = t.plain + c.p, t.rel + math.min(1, c.p * (1 + b)), t.add + math.min(1, c.p + b)
end
function Skillup.OnCast(spell)
  if last then settle(last) end
  if issecretvalue and issecretvalue(spell) then return end
  local r = ns.db and ns.Recipes[spell]
  if not r or not r.x then return end
  local skill, cap = Live.Skill(r.p)
  if not skill or skill >= (cap or 0) then return end
  local p = Model.PlainChance(r, skill)
  if p <= 0 or p >= 1 then return end      -- orange and grey say nothing about the chance
  local c = { prof = r.p, skill = skill, p = p, rank = Skillup.Rank() or 0 }
  last = c
  C_Timer.After(2, function() settle(c) end)
end

local f = CreateFrame("Frame")
pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_SUCCEEDED", "player")
f:SetScript("OnEvent", function(_, _, _, _, spell) Skillup.OnCast(spell) end)
