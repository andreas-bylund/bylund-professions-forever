local ADDON, ns = ...
-- The started route in the Plan tab: a skill bar with the recipes, the current step with its button, the steps that are
-- next and what is left to buy. What is done or bought is folded away. Planning is in UI_Plan.lua, the text and the
-- button of a step come from Guide.lua. Nothing is calculated here.
local W, L = ns.W, ns.L
local UI_Run = {}
ns.UI_Run = UI_Run

local ROW, GAP, LINES, PER_COLUMN = 40, 14, 8, 3
local KIND = { buy = "INV_Misc_Coin_01", vendor = "INV_Misc_Bag_08", mail = "INV_Letter_15", sell = "INV_Misc_Coin_02", fetch = "INV_Letter_15",
  start = "INV_Misc_Book_11", train = "INV_Misc_Book_11", book = "INV_Misc_Book_09", quest = "INV_Misc_Book_09" }

-- ---------------------------------------------------------------- the skill bar
-- the parts of the route that give skill: { { spell, from, to } }, the same recipe twice in a row is one part
function UI_Run.Parts(r)
  local out = {}
  for _, st in ipairs(r.steps) do
    local last = out[#out]
    if st.k == "craft" and last and last.spell == st.spell and last.to == st.from then last.to = st.to
    elseif st.k == "craft" then out[#out + 1] = { spell = st.spell, from = st.from, to = st.to } end
  end
  return out
end

local function Meter(parent)
  local m = CreateFrame("Frame", nil, parent)
  m:SetHeight(28)
  m.parts = {}
  m.stop = W.Label(m, "", "GameFontHighlightSmall", "muted", "RIGHT")
  m.stop:SetPoint("TOPRIGHT", 0, -13)
  local function part(i)
    local p = m.parts[i]
    if p then return p end
    p = CreateFrame("Frame", nil, m)
    p:SetHeight(28)
    p.track = p:CreateTexture(nil, "BACKGROUND"); p.track:SetHeight(8)
    p.track:SetPoint("TOPLEFT", 0, 0); p.track:SetPoint("TOPRIGHT", -2, 0)
    p.fill = p:CreateTexture(nil, "ARTWORK"); p.fill:SetHeight(8); p.fill:SetPoint("TOPLEFT", 0, 0)
    p.text = W.Label(p, "", "GameFontHighlightSmall", "muted")
    p.text:SetPoint("TOPLEFT", 0, -13); p.text:SetWordWrap(false)
    W.Tooltip(p, function(self) return self.name, L.G_SKILL:format(self.from, self.to) end)
    m.parts[i] = p
    return p
  end
  function m:Render(r, skill)
    local w, t = self:GetWidth() or 0, W.Theme()
    local list = UI_Run.Parts(r)
    local from, to = list[1] and list[1].from or r.from or 1, list[#list] and list[#list].to or r.target
    local scale = w / math.max(1, to - from)
    self.stop:SetText(#list > 0 and tostring(to) or "")
    for i, e in ipairs(list) do
      local p = part(i)
      local pw = math.max(1, (e.to - e.from) * scale)
      p.name, p.from, p.to = ns.Recipes[e.spell].n, e.from, e.to
      p:ClearAllPoints(); p:SetPoint("TOPLEFT", (e.from - from) * scale, 0); p:SetWidth(pw)
      p.track:SetColorTexture(ns.Looks.Track())
      p.fill:SetColorTexture(t.title[1], t.title[2], t.title[3], 0.9)
      local done = math.max(0, math.min(1, (skill - e.from) / math.max(1, e.to - e.from)))
      p.fill:SetShown(done > 0); p.fill:SetWidth(math.max(1, (pw - 2) * done))
      local room = pw - (i == #list and 34 or 6)
      p.text:SetText(room >= 80 and ("%d %s"):format(e.from, p.name) or room >= 18 and tostring(e.from) or "")
      p.text:SetWidth(math.max(1, room))
      W.Color(p.text, skill >= e.from and skill < e.to and "text" or "muted")
      p:Show()
    end
    for i = #list + 1, #self.parts do self.parts[i]:Hide() end
  end
  return m
end

-- ---------------------------------------------------------------- the page
-- on = { back, guide, new } (clicks). The page shows Route.Get(prof).
function UI_Run.Build(page, on)
  local api = { page = page, all = false, ready = false }       -- all / ready: the folded steps / items are shown
  local prof

  local head = CreateFrame("Frame", nil, page)
  head:SetPoint("TOPLEFT", 0, 0); head:SetPoint("TOPRIGHT", 0, 0); head:SetHeight(26)
  local back = W.GoldButton(head, L.ALL_PROFS, 100, 24, on.back)
  back:SetPoint("LEFT", 0, 0)
  W.Tooltip(back, L.ALL_PROFS, L.ALL_PROFS_TIP)
  local new = W.GoldButton(head, L.NEW_PLAN, 100, 24, on.new)
  new:SetPoint("RIGHT", 0, 0)
  W.Tooltip(new, L.NEW_PLAN, L.NEW_PLAN_TIP)
  local guide = W.GoldButton(head, L.OPEN_GUIDE, 110, 24, on.guide)
  guide:SetPoint("RIGHT", new, "LEFT", -8, 0)
  W.Tooltip(guide, L.G_BOX, L.G_BOX_TIP)
  local title = W.Label(head, "", "GameFontNormalLarge", "title")
  title:SetPoint("LEFT", back, "RIGHT", 14, 0); title:SetPoint("RIGHT", guide, "LEFT", -10, 0)
  title:SetWordWrap(false)

  local meter = Meter(page)
  meter:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -12); meter:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", 0, -12)

  -- the current step
  local card = W.Panel(page, "row", 10, 2)
  card:SetPoint("TOPLEFT", meter, "BOTTOMLEFT", 0, -8); card:SetPoint("TOPRIGHT", meter, "BOTTOMRIGHT", 0, -8)
  card.step = W.Label(card, "", "GameFontHighlightSmall", "muted")
  card.step:SetPoint("TOPLEFT", 14, -10)
  card.lines = {}
  local click, tick, npc
  local button = W.GoldButton(card, "", 230, 28, function() if click then click() end end)
  button:SetPoint("TOPRIGHT", -12, -12)
  if button.text and button.text.SetPoint then
    button.text:ClearAllPoints(); button.text:SetPoint("LEFT", 8, 0); button.text:SetPoint("RIGHT", -8, 0); button.text:SetWordWrap(false)
  end
  W.Tooltip(button, function() return button:GetText(), api.buying and L.BUY_TIP or nil end)
  local cancel = W.GoldButton(card, L.CANCEL, 80, 28, function() ns.Buy.Cancel() end)
  cancel:SetPoint("RIGHT", button, "LEFT", -8, 0)
  local map = W.GoldButton(card, L.G_MAP, 80, 28, function() if npc then ns.Guide.ShowOnMap(npc) end end)
  W.Tooltip(map, L.G_MAP, L.G_MAP_TIP)
  card.title = W.Label(card, "", "GameFontNormalLarge", "title")
  card.title:SetWordWrap(false)
  card.message = W.Label(card, "", "GameFontHighlightSmall", "muted")
  card.message:SetWordWrap(true)
  local wait = 0
  card:SetScript("OnUpdate", function(_, dt)                    -- the time left while crafting
    if not tick then return end
    wait = wait + dt
    if wait >= 0.25 then wait = 0; button:SetText(tick()) end
  end)

  -- the lists
  local sum = W.Label(page, "", "GameFontHighlightSmall", "muted")
  sum:SetPoint("BOTTOMLEFT", 0, 2); sum:SetPoint("BOTTOMRIGHT", -20, 2)
  sum:SetWordWrap(false)
  local function column(heading, tip, toggle)
    local c = CreateFrame("Frame", nil, page)
    c.head = W.Heading(c, heading)
    c.head:SetPoint("TOPLEFT", 0, 0)
    c.fold = CreateFrame("Button", nil, c)
    c.fold:SetPoint("TOPRIGHT", 0, 2); c.fold:SetSize(90, 18)
    c.fold.text = W.Label(c.fold, "", "GameFontHighlightSmall", "muted", "RIGHT")
    c.fold.text:SetPoint("RIGHT", 0, 0)
    c.fold:SetScript("OnClick", toggle)
    c.fold:HookScript("OnEnter", function(self) W.Color(self.text, "title") end)
    c.fold:HookScript("OnLeave", function(self) W.Color(self.text, "muted") end)
    c.hint = W.Label(c, tip, "GameFontHighlightSmall", "dim")
    c.hint:SetPoint("LEFT", c.head, "RIGHT", 10, 0)
    c.hint:SetWordWrap(false)
    return c
  end
  local left = column(L.RUN_NEXT, L.ROUTE_HINT_LOCKED, function() api.all = not api.all; api.steps.offset = 0; api.Refresh(prof) end)
  local right = column(L.RUN_LEFT, L.SHOP_HINT, function() api.ready = not api.ready; api.shop.offset = 0; api.Refresh(prof) end)
  left:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -10); left:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 26)
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", GAP, 0); right:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 26)
  api.steps = W.VirtualList(left, ROW, { onClick = function(x, _, mouse)
    local r = ns.Route.Get(prof)
    if mouse == "LeftButton" and r then ns.Route.Goto(r, x.index) end
  end })
  api.shop = W.VirtualList(right, ROW, { onClick = function(e, _, mouse)
    if mouse == "LeftButton" and not e.have and not e.none and not ns.Buy.AtMerchant() then ns.Buy.Click(prof, e) end
  end })
  for _, list in ipairs({ api.steps, api.shop }) do list:SetPoint("TOPLEFT", 0, -22); list:SetPoint("BOTTOMRIGHT", 0, -4) end   -- the last row has no gap below it

  local function fillStep(row, x)
    local st = x.st
    local text, sub = ns.Guide.Title(x.r, st)
    row.title:SetText(text); row.sub:SetText(sub)
    W.Color(row.title, x.now and "title" or (st.done and "dim") or "text")
    row:SetSelected(x.now)
    row:SetBadge(st.done and L.STEP_DONE or tostring(x.index), st.done and "good" or "dim")
    local item, spell = ns.Guide.Icon(st)
    row.icon:SetTexture(item and W.ItemIcon(item) or spell and ns.UI_Plan.SpellIcon(spell)
      or KIND[st.k] and "Interface\\Icons\\" .. KIND[st.k] or ns.ICON)
    row.tipItem, row.tipSpell = item, not item and spell or nil
  end
  local function fillShop(row, e)
    if not e.none then return ns.UI_Plan.FillShop(row, e) end
    row.icon:SetTexture(W.CHECK); row:SetSelected(false); row:SetBadge("", "text")
    row.title:SetText(L.BTN_ALL); W.Color(row.title, "text"); row.sub:SetText(e.at and L.RUN_NEXT_LIST:format(e.at) or L.RUN_ALL_SUB); W.Color(row.sub, "muted")
  end

  -- the card: heading and button on top, the lines below in one or two columns
  local function drawCard(r, w)
    local v, B = ns.Guide.View(r), ns.Buy
    local c = B.Pending()
    if c and c.prof ~= prof then c = nil end
    local b = v.button
    -- the button buys in a buying step, and also when you stand at the seller and the step has no button of its own
    api.buying = v.buy or c ~= nil
      or (not b and v.index ~= nil and ns.Scan.AHOpen() and #B.Left(prof, "ah") > 0)
    if api.buying then
      local text, enabled, fn, short = B.Button(prof, v.ah)
      b = { text = short or text, on = enabled, click = fn }
    end
    ns.UseButton.Set(button, b and b.item)
    click, tick, npc = b and b.click, b and b.tick, v.npc
    button:SetShown(b ~= nil)
    if b then button:SetText(b.text); button:SetEnabled(b.on and ns.Scan.Progress() == nil or false) end
    cancel:SetShown(c ~= nil and c.phase == "ready")
    map:SetShown(npc ~= nil)
    map:ClearAllPoints()
    if cancel:IsShown() then map:SetPoint("RIGHT", cancel, "LEFT", -8, 0)
    elseif b then map:SetPoint("RIGHT", button, "LEFT", -8, 0)
    else map:SetPoint("TOPRIGHT", -12, -12) end
    local used = (b and 238 or 0) + (cancel:IsShown() and 88 or 0) + (npc and 88 or 0)
    card.step:SetText(v.index and L.G_STEP:format(v.index, v.of) or "")
    card.title:SetText(v.title)
    card.title:ClearAllPoints(); card.title:SetPoint("TOPLEFT", 14, v.index and -24 or -14)
    card.title:SetWidth(math.max(80, w - 28 - used))

    local st = v.index and r.steps[v.index]
    local lines = st and st.k == "buy" and {} or v.lines        -- the shopping list below says the same
    local shown = {}
    for i, e in ipairs(lines) do
      if i == LINES and #lines > LINES then shown[i] = { text = L.RUN_MORE:format(#lines - LINES + 1), npc = true } break end
      shown[i] = e
    end
    local cols = #shown > PER_COLUMN and 2 or 1
    local cw = math.floor((w - 28) / cols)
    local rows, y = math.ceil(#shown / cols), 50
    for i = 1, math.max(#shown, #card.lines) do
      local e, l = shown[i], card.lines[i]
      if e then
        if not l then l = ns.UI_Guide.CardLine(card); card.lines[i] = l end
        ns.UI_Guide.FillLine(l, e, cw - 8)
        l.text:SetWordWrap(cols == 1)
        l:ClearAllPoints()
      elseif l then l:Hide() end
    end
    for n = 1, rows do
      local h = 18
      for col = 0, cols - 1 do
        local l = shown[n + col * rows] and card.lines[n + col * rows]
        if l then l:SetPoint("TOPLEFT", 14 + col * cw, -y); h = math.max(h, l:GetHeight() or 0) end
      end
      y = y + h
    end
    local text, role = ns.Scan.Progress(), "title"
    if not text then text, role = B.Status() end
    card.message:SetShown(text ~= nil)
    if text then
      card.message:SetText(text); W.Color(card.message, role)
      card.message:ClearAllPoints(); card.message:SetPoint("TOPLEFT", 14, -(y + 2)); card.message:SetWidth(w - 28)
      y = y + 6 + math.max(12, math.ceil(card.message:GetStringHeight() or 0))
    end
    card:SetHeight(y + 8)
  end

  local function draw()
    local r = prof and ns.Route.Get(prof)
    local w = page:GetWidth() or 0
    if not r or w <= 0 then return end
    title:SetText(L.G_TITLE:format(ns.Professions[prof].n, r.from or 1, r.target))
    guide:SetText(ns.UI_Guide:IsShown() and ns.Route.Active() == r and L.CLOSE_GUIDE or L.OPEN_GUIDE)
    back:SetEnabled(ns.Buy.Pending() == nil)
    meter:Render(r, ns.Live.Skill(prof) or 0)
    drawCard(r, w)
    local lw = math.floor((w - GAP) / 2)
    left:SetWidth(lw); left.head.line:SetWidth(lw); right.head.line:SetWidth(w - GAP - lw)

    local now, done, rows = ns.Route.Current(r), 0, {}
    for i, st in ipairs(r.steps) do
      if st.done then done = done + 1 end
      if api.all or (not st.done and i ~= now) then rows[#rows + 1] = { r = r, st = st, index = i, now = i == now } end
    end
    left.head:SetText(api.all and L.RUN_STEPS or L.RUN_NEXT)
    left.fold:SetShown(done > 0 or api.all)
    left.fold.text:SetText(api.all and L.RUN_HIDE or L.RUN_DONE:format(done))
    api.steps:Render(rows, fillStep)

    local buy, ready, cost = {}, {}, 0
    for _, e in ipairs(r.shop) do
      local n = ns.Route.Remaining(e)
      if n > 0 then buy[#buy + 1] = e; cost = cost + e.cost * n / math.max(1, e.qty) else ready[#ready + 1] = e end
    end
    for _, e in ipairs(r.stock or {}) do ready[#ready + 1] = e end
    if #buy == 0 then
      local x = r.rounds and r.rounds[(r.round or 1) + 1]
      buy[1] = { none = true, at = x and x.from }
    end
    if api.ready then for _, e in ipairs(ready) do buy[#buy + 1] = e end end
    right.head:SetText(cost > 0 and L.SHOP_LEFT:format(ns.Money(cost)) or L.RUN_LEFT)
    right.hint:SetShown(cost > 0 and lw >= 370)
    right.fold:SetShown(#ready > 0)
    right.fold.text:SetText(api.ready and L.RUN_HIDE or L.RUN_READY:format(#ready))
    api.shop:Render(buy, fillShop)
    sum:SetText(L.RUN_SUM:format(ns.Money(r.pay), ns.Money(r.back), r.crafts))
  end
  function api.Refresh(p)
    if p ~= prof then prof, api.all, api.ready, api.steps.offset, api.shop.offset = p, false, false, 0, 0 end
    draw()
  end
  page:SetScript("OnSizeChanged", draw)
  api.back, api.new, api.guide, api.buy, api.cancel, api.map = back, new, guide, button, cancel, map
  api.card, api.meter, api.title, api.sum, api.foldSteps, api.foldShop = card, meter, title, sum, left.fold, right.fold
  return api
end
