local ADDON, ns = ...
-- Stash: materials on your other characters, read from the addon Syndicator (used by Baganator). Off by default;
-- the choice is saved per character (plan.alts). Only the same faction and ruleset, and only bags, bank and mailbox.
-- Syndicator saves per WoW account: characters on another account do not show up.
local Stash = {}
ns.Stash = Stash

local cache = {}
function Stash.Clear() cache = {} end
local function api() return type(Syndicator) == "table" and type(Syndicator.API) == "table" and Syndicator.API or nil end

function Stash.Available()
  local A = api()
  if not (A and A.GetInventoryInfoByItemID and A.GetCurrentCharacter) then return false end
  local ok, ready = pcall(A.IsReady)
  return ok and ready and true or false
end
function Stash.On() return ns.Planner.State().alts == true and Stash.Available() end
function Stash.Set(on) ns.Planner.State().alts = on and true or nil; Stash.Clear(); ns.Planner.Dirty(); ns.Route.Update(); ns:Fire("PlanChanged") end

local NONE = { n = 0, mail = 0, who = {} }
-- { n = count on others, mail = count in your own mailbox, who = { { name, count } } most first }
function Stash.Get(item)
  local hit = cache[item]
  if hit then return hit end
  local out = NONE
  if Stash.On() then
    local ok, res = pcall(function()
      local A = api()
      local me = A.GetCharacter(A.GetCurrentCharacter()).details
      local info = A.GetInventoryInfoByItemID(item, false, true)
      local r = { n = 0, mail = 0, who = {} }
      local function add(name, n) if n > 0 then r.n = r.n + n; r.who[#r.who + 1] = { name, n } end end
      for _, c in ipairs(info.characters or {}) do
        if c.realmNormalized == me.realmNormalized then
          if c.character == me.character then r.mail = c.mail or 0
          elseif not (ns.Items[item] and ns.Items[item].bop) then add(c.character, (c.bags or 0) + (c.bank or 0) + (c.mail or 0)) end
        end
      end
      add(ns.L.WARBAND, info.warband and info.warband[1] or 0)
      table.sort(r.who, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
      return r
    end)
    if ok then out = res end
  end
  cache[item] = out
  return out
end
function Stash.Count(item) return Stash.Get(item).n end

-- the first n of the item: { { name, count } }
function Stash.Take(item, n)
  local list = {}
  for _, w in ipairs(Stash.Get(item).who) do
    if n <= 0 then break end
    list[#list + 1] = { w[1], math.min(n, w[2]) }
    n = n - w[2]
  end
  return list
end
for _, e in ipairs({ "BAG_UPDATE_DELAYED", "MAIL_SHOW", "MAIL_CLOSED" }) do ns:On(e, Stash.Clear) end
