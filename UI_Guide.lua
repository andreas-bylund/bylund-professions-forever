local ADDON, ns = ...
-- The guide box: a narrow, movable window that stays up while you play. The route at the top, then the card with the
-- current step (lines that get ticked off and a button), and below it the steps in order. Opened only by you: Start guide
-- in the Plan tab, a right click on the minimap button or /bprof guide. Esc does not close it.
local W, L = ns.W, ns.L
local G = {}
ns.UI_Guide = G

local WIDTH, PAD, ROW, ROWS = 310, 10, 24, 6
local HEAD = 30

local function height(fs, least) return math.max(least, math.ceil(fs:GetStringHeight() or 0)) end

-- a line on the card: box with a check mark, text
function G.CardLine(card)
  local b = CreateFrame("Button", nil, card)
  b.box = b:CreateTexture(nil, "ARTWORK")
  b.box:SetSize(5, 5); b.box:SetPoint("TOPLEFT", 5, -6)
  b.check = b:CreateTexture(nil, "OVERLAY")
  b.check:SetTexture(W.CHECK); b.check:SetSize(16, 16); b.check:SetPoint("TOPLEFT", 0, -1)
  b.text = W.Label(b, "", "GameFontHighlight", "text")
  b.text:SetPoint("TOPLEFT", 18, -1)
  b.text:SetWordWrap(true)
  W.AttachItemTooltip(b)
  return b
end
-- fills a line and sets its size; returns the height
function G.FillLine(b, e, w)
  b.text:SetWidth(w - 18)
  b.text:SetText(e.text)
  W.Color(b.text, e.warn and "warn" or (e.done and "dim") or (e.npc and "muted") or "text")
  local t = W.Theme()
  local c = e.warn and t.warn or t.title
  b.box:SetColorTexture(c[1], c[2], c[3], 1)
  b.box:SetShown(not e.done and not e.npc); b.check:SetShown(e.done and true or false)
  b.tipItem, b.tipSpell = e.item, e.spell
  local h = height(b.text, 13) + 5
  b:SetSize(w, h)
  b:Show()
  return h
end

-- ---------------------------------------------------------------- using an item from a button
-- The game only lets its own secure button use an item. Such a button may not sit inside our windows, because they could
-- then not change size in combat. So it is invisible, lies exactly on top of the visible one and follows it.
local Use = { all = {} }
ns.UseButton = Use
local function fight() return InCombatLockdown and InCombatLockdown() end
local function place(host)
  local b = host.secure
  if not b or fight() then return end
  local x, y = host:GetLeft(), host:GetBottom()
  if not (host.useItem and host:IsVisible() and x and y) then b:Hide(); b.key = nil return end
  local s = host:GetEffectiveScale() / UIParent:GetEffectiveScale()
  local key = ("%d %.1f %.1f %.1f %.1f"):format(host.useItem, x * s, y * s, host:GetWidth() * s, host:GetHeight() * s)
  if b.key ~= key then
    b.key = key
    b:SetAttribute("type", "item"); b:SetAttribute("item", "item:" .. host.useItem)
    b:ClearAllPoints(); b:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x * s, y * s)
    b:SetSize(host:GetWidth() * s, host:GetHeight() * s)
  end
  b:SetFrameStrata(host:GetFrameStrata()); b:SetFrameLevel(host:GetFrameLevel() + 5)
  b:Show()
end
-- item = what a click on host uses, nil = nothing
function Use.Set(host, item)
  host.useItem = item
  if item and not host.secure and not fight() then
    local b = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
    host.secure = b
    Use.all[#Use.all + 1] = host
    b:RegisterForClicks("AnyUp", "AnyDown")          -- the game acts on one of them, as your settings say
    for _, s in ipairs({ "OnEnter", "OnLeave" }) do
      b:HookScript(s, function() local fn = host:GetScript(s); if fn then fn(host) end end)
    end
    host:HookScript("OnHide", function() place(host) end)
    local wait = 0
    host:HookScript("OnUpdate", function(_, dt)
      wait = wait + dt
      if wait >= 0.05 and host.useItem then wait = 0; place(host) end
    end)
  end
  place(host)
end
local watch = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do pcall(watch.RegisterEvent, watch, e) end
pcall(watch.RegisterEvent, watch, "MERCHANT_SHOW")      -- gone at once: at a vendor the click would sell the item
watch:SetScript("OnEvent", function(_, e)
  if e == "MERCHANT_SHOW" then for _, host in ipairs(Use.all) do Use.Set(host, nil) end return end
  for _, host in ipairs(Use.all) do
    if e == "PLAYER_REGEN_DISABLED" then if not fight() then host.secure:Hide(); host.secure.key = nil end else place(host) end
  end
end)

local function stepRow(f, i)
  local b = CreateFrame("Button", nil, f, "BackdropTemplate")
  b:SetHeight(ROW - 2)
  W.SetBackdrop(b, W.WHITE, W.TOOLTIP_EDGE, 8, 2)
  b.num = W.Label(b, "", "GameFontHighlightSmall", "dim", "CENTER")
  b.num:SetPoint("LEFT", 4, 0); b.num:SetWidth(20)
  b.text = W.Label(b, "", "GameFontHighlightSmall", "text")
  b.text:SetPoint("LEFT", b.num, "RIGHT", 6, 0); b.text:SetPoint("RIGHT", -8, 0)
  b.text:SetWordWrap(false)
  b:SetHighlightTexture(W.HIGHLIGHT, "ADD")
  function b:Restyle()
    local t = W.Theme()
    self:SetBackdropColor(unpack(self.on and t.rowSelected or t.row))
    self:SetBackdropBorderColor(unpack(self.on and t.title or t.rowEdge))
  end
  b:Restyle()
  W.Register(b, "restyle")
  b:SetScript("OnClick", function(self)
    local r = ns.Route.Active()
    if r and self.index then G.offset = nil; ns.Route.Goto(r, self.index) end
  end)
  W.Tooltip(b, function(self) return self.tipTitle, self.tipText end)
  return b
end

function G:Build()
  if self.frame then return self.frame end
  local db = ns.db.guide
  ns.Looks.Wear()
  local f = CreateFrame("Frame", ADDON .. "GuideFrame", UIParent, "BackdropTemplate")
  self.frame = f
  f:SetSize(WIDTH, 200)
  f:SetFrameStrata("MEDIUM")
  f:SetClampedToScreen(true); f:SetMovable(true); f:EnableMouse(true)
  W.SetBackdrop(f, W.WHITE, W.TOOLTIP_EDGE, 10, 2)
  function f:Restyle()
    local t = W.Theme()
    self:SetBackdropColor(t.frame[1], t.frame[2], t.frame[3], ns.db.settings.guideAlpha)
    self:SetBackdropBorderColor(unpack(t.popupEdge or t.rowEdge))
  end
  f:Restyle()
  W.Register(f, "restyle")
  -- the box grows downwards: it always hangs from its upper right corner
  local function place()
    f:ClearAllPoints()
    if db.top then f:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", db.right, db.top)
    else f:SetPoint("TOPRIGHT", UIParent, "RIGHT", db.x, 200 + db.y) end
  end
  f:SetScale(ns.db.settings.guideScale)
  place()
  f.Place = place
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if self:GetRight() and self:GetTop() then db.right, db.top = self:GetRight(), self:GetTop() end
    place()
  end)

  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetSize(20, 20); f.icon:SetPoint("TOPLEFT", 8, -5); f.icon:SetTexture(ns.ICON)
  f.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  f.title = W.Label(f, "", "GameFontNormal", "titleBright")
  f.title:SetPoint("TOPLEFT", 36, -9); f.title:SetPoint("TOPRIGHT", -36, -9)
  f.title:SetWordWrap(false)
  f.close = W.GoldButton(f, "x", 20, 20, function() G:Hide() end)
  f.close:SetPoint("TOPRIGHT", -6, -5)
  f.line = W.GoldLine(f, 0.6)
  f.line:SetPoint("TOPLEFT", 1, -HEAD); f.line:SetPoint("TOPRIGHT", -1, -HEAD)

  local card = W.Panel(f, "row", 10, 2)
  f.card = card
  card:SetPoint("TOPLEFT", PAD, -(HEAD + 8)); card:SetWidth(WIDTH - 2 * PAD)
  card.step = W.Label(card, "", "GameFontHighlightSmall", "muted")
  card.step:SetPoint("TOPLEFT", 10, -8)
  card.title = W.Label(card, "", "GameFontNormal", "title")
  card.title:SetPoint("TOPLEFT", 10, -22); card.title:SetWidth(WIDTH - 2 * PAD - 20)
  card.title:SetWordWrap(true)
  card.lines = {}
  card.button = W.GoldButton(card, "", WIDTH - 2 * PAD - 20, 26, function() if f.click then f.click() end end)
  -- a long text wraps and the button grows, instead of sticking out on both sides
  if card.button.text and card.button.text.SetWidth then
    card.button.text:SetWidth(WIDTH - 2 * PAD - 36); card.button.text:SetWordWrap(true)
  end
  card.message = W.Label(card, "", "GameFontHighlightSmall", "muted")
  card.message:SetWidth(WIDTH - 2 * PAD - 20); card.message:SetWordWrap(true)
  card.map = W.GoldButton(card, L.G_MAP, 60, 20, function() if f.npc then ns.Guide.ShowOnMap(f.npc) end end)
  W.Tooltip(card.map, L.G_MAP, L.G_MAP_TIP)
  card.map:SetPoint("BOTTOMLEFT", 10, 8)

  f.rows = {}
  for i = 1, ROWS do
    f.rows[i] = stepRow(f, i)
    f.rows[i]:SetPoint("TOPLEFT", card, "BOTTOMLEFT", 0, -8 - (i - 1) * ROW)
    f.rows[i]:SetPoint("TOPRIGHT", card, "BOTTOMRIGHT", 0, -8 - (i - 1) * ROW)
  end
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta) G.offset = (G.offset or G.shown or 0) - delta; G:Refresh() end)
  f:SetScript("OnHide", function() ns:Fire("GuideShown") end)
  local wait = 0
  f:SetScript("OnUpdate", function(_, dt)              -- the time left on the craft button
    if not f.tick then return end
    wait = wait + dt
    if wait >= 0.25 then wait = 0; card.button:SetText(f.tick()) end
  end)
  f:Hide()
  return f
end

function G:IsShown() return self.frame ~= nil and self.frame:IsShown() end
function G:Show()
  self:Build(); self.offset = nil
  ns.Route.Update()
  ns.db.guide.open = true
  self.frame:Show(); self:Refresh()
  ns:Fire("GuideShown")
end
function G:Hide() ns.db.guide.open = nil; if self.frame then self.frame:Hide() end end
function G:Toggle() if self:IsShown() then self:Hide() else self:Show() end end

-- the frame keeps its corner on the screen when the size changes
function G:SetScale(s)
  local db, old = ns.db.guide, ns.db.settings.guideScale
  ns.db.settings.guideScale = s
  if db.top then db.right, db.top = db.right * old / s, db.top * old / s end
  if self.frame then self.frame:SetScale(s); self.frame.Place() end
end
function G:ResetPosition()
  local db = ns.db.guide
  db.right, db.top = nil, nil
  if self.frame then self.frame.Place() end
end

function G:Refresh()
  local f = self.frame
  if not f then return end
  local card, r = f.card, ns.Route.Active()
  local v
  if r then
    v = ns.Guide.View(r)
    f.title:SetText(L.G_TITLE:format(ns.Professions[r.prof].n, ns.Live.Skill(r.prof) or 1, r.target))
    card.step:SetText(v.index and L.G_STEP:format(v.index, v.of) or "")
  else
    v = { title = "", lines = { { text = L.G_NONE } },
      button = { text = L.G_OPEN_PLAN, on = true, click = function() ns.UI:Show() end } }
    f.title:SetText(L.TITLE)
    card.step:SetText("")
  end
  card.title:SetText(v.title)

  local y = 22 + (v.title ~= "" and height(card.title, 14) + 6 or 0)
  for i = 1, math.max(#v.lines, #card.lines) do
    local e, b = v.lines[i], card.lines[i]
    if e then
      if not b then b = G.CardLine(card); card.lines[i] = b end
      local h = G.FillLine(b, e, WIDTH - 2 * PAD - 20)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", 10, -y)
      y = y + h
    elseif b then b:Hide() end
  end
  f.click, f.npc, f.tick = nil, v.npc, v.button and v.button.tick
  card.button:SetShown(v.button ~= nil)
  if v.button then
    y = y + 4
    card.button:ClearAllPoints(); card.button:SetPoint("TOPLEFT", 10, -y)
    card.button:SetText(v.button.text)
    card.button:SetEnabled(v.button.on and true or false)
    f.click = v.button.click
    local h = card.button.text and math.max(26, height(card.button.text, 0) + 12) or 26
    card.button:SetHeight(h)
    y = y + h
  end
  Use.Set(card.button, v.button and v.button.item)
  local text, role = ns.Buy.Status()
  if not (r and v.buy) then text = nil end
  card.message:SetShown(text ~= nil)
  if text then
    card.message:SetText(text); W.Color(card.message, role)
    card.message:ClearAllPoints(); card.message:SetPoint("TOPLEFT", 10, -(y + 6))
    y = y + 6 + height(card.message, 12)
  end
  card.map:SetShown(v.npc ~= nil)
  local cardHeight = y + (v.npc and 36 or 10)
  card:SetHeight(cardHeight)

  -- the steps: the previous one, the current one and the next few; the mouse wheel scrolls, a click goes there
  local n = r and #r.steps or 0
  local first = self.offset or (v.index or n) - 2
  first = math.max(0, math.min(first, n - ROWS))
  self.shown = first
  if self.offset then self.offset = first end
  local used = 0
  for i, b in ipairs(f.rows) do
    local st = r and r.steps[first + i]
    b.index = st and first + i or nil
    b:SetShown(st ~= nil)
    if st then
      used = i
      local title, sub = ns.Guide.Title(r, st)
      b.on = b.index == v.index
      b.num:SetText(tostring(b.index)); b.text:SetText(title)
      b.tipTitle, b.tipText = title, (sub ~= "" and sub .. "\n\n" or "") .. (b.index == v.index and L.G_STEP_NOW or L.G_STEP_GO)
      W.Color(b.text, b.on and "title" or (st.done and "dim") or "text")
      b.text:SetAlpha(st.done and not b.on and W.Theme().dim[1] > 0.6 and 0.6 or 1)      -- some looks have a bright "dim"
      b:Restyle()
    end
  end
  f:SetHeight(HEAD + 8 + cardHeight + (used > 0 and 8 + used * ROW or 0) + 8)
end

ns:On("SettingsChanged", function() if G.frame then G.frame:Restyle() end end)
local function refresh() ns.Debounce("RefreshGuide", 0.1, function() if G:IsShown() then G:Refresh() end end) end
for _, e in ipairs({ "RouteChanged", "BuyChanged", "AHChanged", "ScanProgress", "CraftChanged" }) do ns:On(e, refresh) end
