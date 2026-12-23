local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Two self-contained looks as Skin.lua providers:
--   W.UseFlat(getTheme)   flat dark panels with 1 px edges and an accent colour. getTheme() returns W.FlatTheme(...);
--                         W.RefreshFlat() asks for it again, so colours can change without a reload.
--   W.UseBlizzard()       the game's own window frame (DefaultPanelTemplate), red buttons, neutral greys and gold.

local function mix(a, b, f)
  return { a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f, a[3] + (b[3] - a[3]) * f, 1 }
end
local function alpha(c, a) return { c[1], c[2], c[3], a } end
local BLACK, WHITE3 = { 0, 0, 0, 1 }, { 1, 1, 1, 1 }

-- base = the window colour, accent = titles, picked things and hovered edges; both { r, g, b }
function W.FlatTheme(base, accent)
  local line = mix(base, WHITE3, 0.14)
  local panel = mix(base, WHITE3, 0.045)
  return setmetatable({
    flat = true,
    frame = alpha(base, 0.97), topBand = alpha(panel, 1), goldLine = accent,
    content = { 0, 0, 0, 0 }, contentEdge = { 0, 0, 0, 0 },
    header = alpha(panel, 0.95), headerEdge = line,
    left = alpha(panel, 0.95), leftEdge = line, right = alpha(panel, 0.95), rightEdge = line,
    row = alpha(panel, 0.95), rowEdge = line, rowSelected = alpha(mix(panel, accent, 0.25), 0.97),
    plot = alpha(mix(base, BLACK, 0.3), 0.9), plotEdge = line,
    tabOn = alpha(mix(panel, accent, 0.25), 1), tabOff = alpha(panel, 1),
    popup = alpha(base, 0.99), popupEdge = line, field = alpha(mix(base, BLACK, 0.4), 1),
    title = accent, titleBright = { 0.96, 0.96, 0.97 }, buttonText = { 0.92, 0.92, 0.94 },
    text = { 0.90, 0.90, 0.92 }, muted = { 0.68, 0.69, 0.73 }, dim = { 0.52, 0.53, 0.57 }, tabText = { 0.68, 0.69, 0.73 },
  }, { __index = W.THEMES.default })
end

local function fade(f)
  for _, r in ipairs({ f:GetRegions() }) do
    if type(r) == "table" and r.IsObjectType and r:IsObjectType("Texture") then r:SetAlpha(0) end
  end
  for _, get in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
    local t = f[get] and f[get](f)
    if t and t.SetAlpha then t:SetAlpha(0) end
  end
  for _, k in ipairs({ "Left", "Middle", "Right", "Mid" }) do
    local r = f[k]
    if type(r) == "table" and r.SetAlpha then r:SetAlpha(0) end
  end
end

-- background and four 1 px edges on f itself; paint() is called now, on a theme change and on hover
local function box(f, inset, paint)
  inset = inset or 0
  local b = { edges = {} }
  local function tex(layer) local t = f:CreateTexture(nil, layer); t:SetTexture(W.WHITE); return t end
  b.bg = tex("BACKGROUND")
  b.bg:SetPoint("TOPLEFT", inset, -inset); b.bg:SetPoint("BOTTOMRIGHT", -inset, inset)
  for i, p in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
    local t = tex("BORDER")
    t:SetPoint(p[1], b.bg, p[1], 0, 0); t:SetPoint(p[2], b.bg, p[2], 0, 0)
    if i <= 2 then t:SetHeight(1) else t:SetWidth(1) end
    b.edges[i] = t
  end
  function b:Set(bg, edge)
    self.bg:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 1)
    for _, t in ipairs(self.edges) do t:SetColorTexture(edge[1], edge[2], edge[3], edge[4] or 1) end
  end
  function b:Restyle() paint(self, W.Theme()) end
  f:HookScript("OnEnter", function() b.hover = true; b:Restyle() end)
  f:HookScript("OnLeave", function() b.hover = false; b:Restyle() end)
  f.flatBox = b                      -- keeps b alive: the theme registry holds it weakly
  W.Register(b, "restyle")
  b:Restyle()
  return b
end

local FLAT = {}
function FLAT.button(_, b)
  fade(b)
  box(b, 0, function(s, t)
    local on = s.hover and not (b.IsEnabled and not b:IsEnabled())
    s:Set(on and t.rowSelected or t.header, on and t.title or t.headerEdge)
  end)
  b:HookScript("OnDisable", function(self) self:SetAlpha(0.5) end)
  b:HookScript("OnEnable", function(self) self:SetAlpha(1) end)
  if b.IsEnabled and not b:IsEnabled() then b:SetAlpha(0.5) end
end
function FLAT.checkbox(_, cb)
  fade(cb)
  box(cb, 4, function(s, t)
    s:Set(t.field, s.hover and t.title or t.headerEdge)
    for _, get in ipairs({ "GetCheckedTexture", "GetDisabledCheckedTexture" }) do
      local c = cb[get] and cb[get](cb)
      if c then
        if c.SetDesaturated then c:SetDesaturated(true) end
        if c.SetVertexColor then c:SetVertexColor(t.title[1], t.title[2], t.title[3], 1) end
        c:SetAlpha(1)
      end
    end
  end)
end
function FLAT.editbox(_, e)
  fade(e)
  box(e, 0, function(s, t) s:Set(t.field, s.hover and t.title or t.headerEdge) end)
  if e.SetTextInsets then e:SetTextInsets(6, 6, 0, 0) end
  if e.hint then e.hint:ClearAllPoints(); e.hint:SetPoint("LEFT", 6, 0) end
end
function FLAT.select(_, b)
  local hover = false
  function b:Restyle()
    local t = W.Theme()
    local edge = hover and t.title or t.headerEdge
    self:SetBackdropColor(unpack(t.field or t.tabOff))
    self:SetBackdropBorderColor(unpack(edge))
    W.Color(self.text, "text")
  end
  b:HookScript("OnEnter", function(self) hover = true; self:Restyle() end)
  b:HookScript("OnLeave", function(self) hover = false; self:Restyle() end)
  if b.arrow and b.arrow.SetDesaturated then b.arrow:SetDesaturated(true) end
  b:Restyle()
end
function FLAT.window(_, f)
  W.SetBackdrop(f, W.WHITE, W.WHITE, 1, 1)
  f:SetBackdropColor(unpack(W.Theme().frame)); f:SetBackdropBorderColor(0, 0, 0, 1)
  f.band:ClearAllPoints(); f.band:SetPoint("TOPLEFT", 1, -1); f.band:SetPoint("TOPRIGHT", -1, -1); f.band:SetHeight(32)
  f.lineTop:Hide()
  f.title:ClearAllPoints(); f.title:SetPoint("LEFT", f.band, "LEFT", 12, 0)
  if f.version then f.version:ClearAllPoints(); f.version:SetPoint("LEFT", f.title, "RIGHT", 8, -1) end
  f.close:Hide()
  f.flatClose = W.GoldButton(f, "x", 22, 20, function() f:Hide() end)
  f.flatClose:SetPoint("RIGHT", f.band, "RIGHT", -6, 0)
  f.content:ClearAllPoints(); f.content:SetPoint("TOPLEFT", 4, -36); f.content:SetPoint("BOTTOMRIGHT", -4, 4)
end
-- Our own label on Blizzard's tab: its label comes back on every state change when it is only faded.
function FLAT.tabs(_, tabs)
  local prev
  for _, b in ipairs(tabs.buttons or {}) do
    if b.blizzard then
      fade(b)
      for _, k in ipairs({ "LeftActive", "MiddleActive", "RightActive", "LeftDisabled", "MiddleDisabled", "RightDisabled",
        "LeftHighlight", "MiddleHighlight", "RightHighlight" }) do
        local r = b[k]
        if type(r) == "table" and r.SetAlpha then r:SetAlpha(0) end
      end
      local label = b:GetText() or ""
      local old = type(b.Text) == "table" and b.Text or b:GetFontString()
      b:SetText("")
      if old then old:SetAlpha(0); old:Hide() end
      b:SetHeight(26)
      b.flatText = W.Label(b, label, "GameFontNormal", "tabText", "CENTER")
      b.flatText:SetPoint("CENTER")
      local function size() b:SetWidth(math.ceil(b.flatText:GetStringWidth() or 60) + 28) end
      size()
      b.SetText = function(_, s) b.flatText:SetText(s or ""); size() end
      b.GetText = function() return b.flatText:GetText() end
      if b.UnregisterEvent then b:UnregisterEvent("DISPLAY_SIZE_CHANGED") end
      b:SetScript("OnShow", size)
      b:ClearAllPoints()
      if prev then b:SetPoint("TOPLEFT", prev, "TOPRIGHT", 2, 0) else b:SetPoint("TOPLEFT", tabs.frame, "BOTTOMLEFT", 0, -2) end
      prev = b
      box(b, 0, function(s, t)
        s:Set(b.flatOn and t.tabOn or t.tabOff, (b.flatOn or s.hover) and t.title or t.headerEdge)
        b.flatText.role = b.flatOn and "titleBright" or "tabText"
        W.Color(b.flatText, b.flatText.role)
      end)
    end
  end
  tabs.onPaint = function(t)
    for i, key in ipairs(t.order) do
      local b = t.buttons[i]
      if b and b.flatBox then b.flatOn = key == t.current; b.flatBox:Restyle() end
    end
  end
  tabs.onPaint(tabs)
end

local refresh
function W.UseFlat(getTheme)
  return W.ActivateSkin({ name = "flat", ctx = {}, skinners = FLAT, theme = getTheme, watch = function(fn) refresh = fn end })
end
function W.RefreshFlat() if refresh then refresh() end end

-- Blizzard -------------------------------------------------------------------------------------------------------------
function W.BlizzardTheme()
  return setmetatable({
    frame = { 0.10, 0.10, 0.10, 1 }, topBand = { 0, 0, 0, 0 }, goldLine = { 0.55, 0.48, 0.28 },
    content = { 0, 0, 0, 0.30 }, contentEdge = { 0.36, 0.35, 0.33, 0.8 },
    header = { 0.06, 0.06, 0.06, 0.85 }, headerEdge = { 0.40, 0.39, 0.36, 1 },
    left = { 0.06, 0.06, 0.06, 0.85 }, leftEdge = { 0.40, 0.39, 0.36, 1 },
    right = { 0.06, 0.06, 0.06, 0.85 }, rightEdge = { 0.40, 0.39, 0.36, 1 },
    row = { 0.07, 0.07, 0.075, 0.88 }, rowEdge = { 0.40, 0.39, 0.36, 1 }, rowSelected = { 0.27, 0.21, 0.05, 0.95 },
    plot = { 0.02, 0.02, 0.02, 0.9 }, plotEdge = { 0.40, 0.39, 0.36, 1 },
    tabOn = { 0.27, 0.21, 0.05, 1 }, tabOff = { 0.06, 0.06, 0.06, 0.95 },
    popup = { 0.04, 0.04, 0.05, 0.98 }, popupEdge = { 0.60, 0.60, 0.60, 1 },
    title = { 1.00, 0.82, 0.00 }, titleBright = { 1.00, 0.82, 0.00 }, buttonText = { 1.00, 0.82, 0.00 },
    text = { 1.00, 1.00, 1.00 }, muted = { 0.78, 0.78, 0.78 }, dim = { 0.55, 0.55, 0.55 }, tabText = { 1.00, 0.82, 0.00 },
    good = { 0.12, 1.00, 0.12 }, bad = { 1.00, 0.25, 0.25 }, warn = { 1.00, 0.55, 0.15 },
  }, { __index = W.THEMES.default })
end

local BLIZZARD = {}
function BLIZZARD.window(_, f)
  if f.content.parchment then f.content.parchment:SetAlpha(0) end
  local ok, shell = pcall(CreateFrame, "Frame", (f:GetName() or ADDON .. "Window") .. "Shell", f, "DefaultPanelTemplate")
  if not ok or not shell then return end                         -- no template: the plain rock window stays
  shell:SetAllPoints()
  shell:SetFrameLevel(f:GetFrameLevel())
  shell:EnableMouse(false)
  f:SetBackdrop(nil)
  f.band:Hide(); f.lineTop:Hide(); f.lineBottom:Hide()
  local head = shell.TitleContainer
  if type(head) == "table" then
    local text = f.title:GetText()
    f.title:Hide()
    f.title = head.TitleText or f.title
    f.title:SetText(text)
    if f.version then f.version:SetParent(head); f.version:ClearAllPoints(); f.version:SetPoint("RIGHT", head, "RIGHT", -6, 0) end
    f.close:SetFrameLevel(head:GetFrameLevel() + 10)
  end
  f.close:ClearAllPoints(); f.close:SetPoint("TOPRIGHT", 1, 0)
  if f.grip then f.grip:SetFrameLevel(f.close:GetFrameLevel()) end
  f.content:ClearAllPoints(); f.content:SetPoint("TOPLEFT", 10, -28); f.content:SetPoint("BOTTOMRIGHT", -8, 8)
end
function W.UseBlizzard()
  return W.ActivateSkin({ name = "blizzard", ctx = {}, skinners = BLIZZARD, theme = W.BlizzardTheme })
end
