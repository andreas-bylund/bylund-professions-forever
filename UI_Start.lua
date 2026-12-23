local ADDON, ns = ...
-- The start page in the Plan tab: one card per profession with its icon, your skill and where you left off.
-- onPick(prof) runs on a click. Shown by UI_Plan.lua.
local W, L = ns.W, ns.L
local UI_Start = {}
ns.UI_Start = UI_Start

local TOP, GAP, MAX_H, COLS = 34, 8, 76, 2
local ICONS = { [129] = "Spell_Holy_SealOfSacrifice", [164] = "Trade_BlackSmithing", [165] = "Trade_LeatherWorking",
  [171] = "Trade_Alchemy", [185] = "INV_Misc_Food_15", [197] = "Trade_Tailoring", [202] = "Trade_Engineering",
  [333] = "Trade_Engraving" }

-- what a card says below the name: text, role
function UI_Start.Line(p)
  if (p.skill or 0) >= ns.Planner.MAX then return L.CARD_DONE, "good" end
  local r = ns.Route.Get(p.id)
  if r then
    local i = ns.Route.Current(r)
    if i then return L.CARD_ROUTE:format(i, #r.steps), "title" end
    return L.CARD_ROUTE_DONE, "good"
  end
  local scan = ns.Prices.Scan(p.id)
  if scan then return L.CARD_PRICES:format(W.Ago(scan.at, ns.Now())), "muted" end
  return L.CARD_NOSCAN, "dim"
end

local function makeCard(parent, onPick)
  local c = W.ListRow(parent, MAX_H)
  c.badge:SetWidth(84)
  c.track = c:CreateTexture(nil, "ARTWORK")
  c.track:SetHeight(4)
  c.track:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMRIGHT", 9, 0); c.track:SetPoint("RIGHT", c, "RIGHT", -12, 0)
  c.fill = c:CreateTexture(nil, "OVERLAY")
  c.fill:SetHeight(4)
  c.fill:SetPoint("LEFT", c.track, "LEFT", 0, 0)
  local restyle = c.Restyle
  function c:Restyle()
    restyle(self)
    local t = W.Theme()
    self.track:SetColorTexture(ns.Looks.Track())
    self.fill:SetColorTexture(t.title[1], t.title[2], t.title[3], 0.9)
  end
  c:Restyle()
  c:SetScript("OnClick", function(self) onPick(self.prof) end)
  return c
end

function UI_Start.Build(page, onPick)
  local api = { cards = {} }
  local head = W.Heading(page, L.START_HEAD)
  head:SetPoint("TOPLEFT", 0, 0)
  local function layout()
    local w, h = page:GetWidth() or 0, page:GetHeight() or 0
    if w <= 0 or #api.cards == 0 then return end
    head.line:SetWidth(w)
    local cw = math.floor((w - GAP * (COLS - 1)) / COLS)
    local ch = math.max(44, math.min(MAX_H, math.floor((h - TOP) / math.ceil(#api.cards / COLS)) - GAP))
    for i, c in ipairs(api.cards) do
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", ((i - 1) % COLS) * (cw + GAP), -TOP - math.floor((i - 1) / COLS) * (ch + GAP))
      c:SetSize(cw, ch)
      c.icon:SetSize(ch - 16, ch - 16)
      if c.skill then c.fill:SetWidth(math.max(1, (cw - (ch - 16) - 29) * math.min(1, c.skill / ns.Planner.MAX))) end
    end
  end
  function api.Refresh()
    for i, p in ipairs(ns.Live.Professions()) do
      local c = api.cards[i] or makeCard(page, onPick)
      api.cards[i] = c
      c.prof, c.skill = p.id, p.skill
      c.icon:SetTexture("Interface\\Icons\\" .. ICONS[p.id])
      c.title:SetText(p.name)
      local text, role = UI_Start.Line(p)
      c.sub:SetText(text); c.sub.role = role; W.Color(c.sub, role)
      c:SetBadge(p.skill and L.CARD_SKILL:format(p.skill, ns.Planner.MAX) or L.CARD_UNLEARNED, p.skill and "text" or "dim")
      c.track:SetShown(p.skill ~= nil); c.fill:SetShown(p.skill ~= nil)
    end
    layout()
  end
  page:SetScript("OnSizeChanged", layout)
  return api
end
