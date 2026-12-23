local ADDON, ns = ...
-- Prices: saved AH prices. One auction house per faction: db.market[faction] = {
--   scrolls = { [recipe item] = { p, n, at } },
--   prices  = { [material] = { p = lowest price, n = for sale, at, ladder = { { price each, count }, ... } or nil } },
--   scans   = { [profession] = { at, from = the skill the scan was made at, noRecipes } } }
local Prices = {}
ns.Prices = Prices

function Prices.Market()
  local f = ns.Live.Faction() or "N"
  local m = ns.db.market[f]
  if not m then m = {}; ns.db.market[f] = m end
  m.scrolls, m.prices, m.scans = m.scrolls or {}, m.prices or {}, m.scans or {}
  return m
end

function Prices.Scroll(item) local s = Prices.Market().scrolls[item]; return s and s.p end
function Prices.Get(item) return Prices.Market().prices[item] end
function Prices.Scan(prof) return Prices.Market().scans[prof] end

-- cost for the model: vendor, ladder, otherwise the rough price. Second value = the count that is not for sale.
function Prices.Cost(item, qty)
  local it = ns.Items[item]
  if it and it.v then return it.b * qty, 0 end
  local p = Prices.Get(item)
  if not p then return nil end
  return ns.Model.LadderCost(p.ladder or { { p.p, p.n } }, qty)
end

function Prices.Sell(item) return ns.Items[item] and ns.Items[item].s end

function ns.Money(c)
  c = math.floor((c or 0) + 0.5)
  if c < 0 then return "-" .. ns.Money(-c) end
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return ("%dg %ds"):format(g, s) elseif s > 0 then return ("%ds %dc"):format(s, k) end
  return ("%dc"):format(k)
end
