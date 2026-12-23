local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Follows a UI suite the player has installed, as a Skin.lua provider: it is built from the suite's own parts, colours and
-- font, so a theme picked there reaches BylundUI after a /reload. Nothing is copied from the suite; without it installed
-- this file does nothing. W.HasSuite() tells whether it is loaded, W.UseSuite(addonName) puts the look on (from PLAYER_LOGIN).

local function suite()
  local NF = _G.NaowhForever
  local Sh = type(NF) == "table" and NF.Shared
  if type(Sh) == "table" and type(Sh.Parts) == "table" and type(Sh.Style) == "table" and type(NF.THEME) == "table"
    and NF.Font and NF.Solid and NF.Border and Sh.Parts.Backdrop and Sh.Parts.TitleBar then
    return NF, Sh.Parts, Sh.Style
  end
end

local BLACK = { r = 0, g = 0, b = 0 }
local CARD = 6
local TAB_PAD, TAB_GAP, MARK_ROOM = 14, 2, 10

local function c4(c, a) return { c.r, c.g, c.b, a } end
local function mix(a, b, f)
  return { r = a.r + (b.r - a.r) * f, g = a.g + (b.g - a.g) * f, b = a.b + (b.b - a.b) * f }
end

-- The "suite" theme from the suite's colours.
function W.SuiteTheme(NF)
  local T = NF.THEME
  local bg, panel, line, fg, muted, accent = T.bg, T.panel, T.line, T.fg, T.muted, T.accent
  local t = {
    flat = true,
    frame = c4(bg, 0.97), topBand = c4(panel, 1), goldLine = c4(line, 1),
    content = { 0, 0, 0, 0 }, contentEdge = { 0, 0, 0, 0 },      -- the window's card is the content's box
    header = c4(panel, 0.9), headerEdge = c4(line, 1),
    left = c4(panel, 0.9), leftEdge = c4(line, 1), right = c4(panel, 0.9), rightEdge = c4(line, 1),
    row = c4(panel, 0.9), rowEdge = { 0, 0, 0, 1 },
    rowSelected = c4(mix(panel, accent, 0.3), 0.95),
    plot = c4(bg, 0.6), plotEdge = { 0, 0, 0, 1 },
    tabOn = c4(panel, 1), tabOff = c4(bg, 1),
    popup = c4(bg, 0.98), popupEdge = { 0, 0, 0, 1 },
    title = c4(accent, 1), titleBright = c4(fg, 1), buttonText = c4(fg, 1),
    text = c4(fg, 1), muted = c4(muted, 1), dim = c4(mix(muted, bg, 0.2), 1), tabText = c4(muted, 1),
  }
  return setmetatable(t, { __index = W.THEMES.default })
end

local function fadeTextures(frame)
  for _, r in ipairs({ frame:GetRegions() }) do
    if type(r) == "table" and r.IsObjectType and r:IsObjectType("Texture") then r:SetAlpha(0) end
  end
end
local function fadeButtonArt(b)
  fadeTextures(b)
  for _, get in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture", "GetHighlightTexture" }) do
    local t = b[get] and b[get](b)
    if t and t.SetAlpha then t:SetAlpha(0) end
  end
  for _, k in ipairs({ "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive",
    "LeftDisabled", "MiddleDisabled", "RightDisabled", "LeftHighlight", "MiddleHighlight", "RightHighlight" }) do
    local r = b[k]
    if type(r) == "table" and r.SetAlpha then r:SetAlpha(0) end
  end
end

local function hairline(NF, tex)
  if NF.Hairline then NF.Hairline(tex, "h") else tex:SetHeight(1) end
end

local function fontPath(NF, heading)
  local fn = heading and NF.HeadingFontPath or NF.UIFontPath
  local ok, p = pcall(fn or NF.UIFontPath)
  if ok and type(p) == "string" then return p end
  return STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end

-- Font objects for buttons, so a button's state changes (normal / disabled) keep the suite's font.
local buttonFonts
local function getButtonFonts(NF)
  if buttonFonts or not CreateFont then return buttonFonts end
  local T, path = NF.THEME, fontPath(NF, true)
  local on = CreateFont(ADDON .. "SuiteButtonFont")
  on:SetFont(path, 12, "")
  on:SetTextColor(T.fg.r, T.fg.g, T.fg.b)
  local off = CreateFont(ADDON .. "SuiteButtonFontOff")
  off:SetFont(path, 12, "")
  local d = mix(T.muted, T.bg, 0.3)
  off:SetTextColor(d.r, d.g, d.b)
  buttonFonts = { on = on, off = off }
  return buttonFonts
end

local function addonIcon(addon)
  local get = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
  if not get then return nil end
  local ok, icon = pcall(get, addon, "IconTexture")
  if ok and type(icon) == "string" and icon ~= "" then return icon end
end

local function paintTab(c, b, on)
  local T = c.NF.THEME
  local text = on and T.fg or T.muted
  b.nwText:SetTextColor(text.r, text.g, text.b)
  local edge = on and T.accent or T.line
  b.nwBorder:SetColor(edge.r, edge.g, edge.b, 1)
  b.nwWash:SetShown(on)
  b.nwMark:SetShown(on)
  b.nwText:ClearAllPoints()
  b.nwText:SetPoint("CENTER", on and MARK_ROOM / 2 or 0, 0)
end

W.SUITE_SKINNERS = {
  font = function(c, fs)
    local _, size, flags = fs:GetFont()
    fs:SetFont(fontPath(c.NF, false), size or 12, flags or "")
  end,

  button = function(c, b)
    local NF, T = c.NF, c.NF.THEME
    fadeButtonArt(b)
    local bg = NF.Solid(b, "BACKGROUND", T.panel, 0.9)
    bg:SetAllPoints()
    local border = NF.Border(b, T.line)
    local fonts = getButtonFonts(NF)
    if fonts then
      if b.SetNormalFontObject then b:SetNormalFontObject(fonts.on) end
      if b.SetHighlightFontObject then b:SetHighlightFontObject(fonts.on) end
      if b.SetDisabledFontObject then b:SetDisabledFontObject(fonts.off) end
    end
    b:HookScript("OnEnter", function(self)
      if self.IsEnabled and not self:IsEnabled() then return end
      bg:SetColorTexture(T.panel.r, T.panel.g, T.panel.b, 1)
      border:SetColor(T.accent.r, T.accent.g, T.accent.b, 1)
    end)
    b:HookScript("OnLeave", function()
      bg:SetColorTexture(T.panel.r, T.panel.g, T.panel.b, 0.9)
      border:SetColor(T.line.r, T.line.g, T.line.b, 1)
    end)
    b.nwBorder = border
  end,

  checkbox = function(c, cb)
    local NF, T = c.NF, c.NF.THEME
    for _, get in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetHighlightTexture", "GetDisabledTexture" }) do
      local t = cb[get] and cb[get](cb)
      if t and t.SetAlpha then t:SetAlpha(0) end
    end
    local box = CreateFrame("Frame", nil, cb)
    box:SetPoint("TOPLEFT", 4, -4)
    box:SetPoint("BOTTOMRIGHT", -4, 4)
    local fill = NF.Solid(cb, "BACKGROUND", T.bg, 1)
    fill:SetAllPoints(box)
    local border = NF.Border(box, T.line)
    for _, get in ipairs({ "GetCheckedTexture", "GetDisabledCheckedTexture" }) do
      local t = cb[get] and cb[get](cb)
      if t then
        if t.SetDesaturated then t:SetDesaturated(true) end
        if t.SetVertexColor then t:SetVertexColor(T.accent.r, T.accent.g, T.accent.b, 1) end
      end
    end
    cb:HookScript("OnEnter", function() border:SetColor(T.accent.r, T.accent.g, T.accent.b, 1) end)
    cb:HookScript("OnLeave", function() border:SetColor(T.line.r, T.line.g, T.line.b, 1) end)
    cb.nwBorder = border
  end,

  editbox = function(c, e)
    local NF, T = c.NF, c.NF.THEME
    fadeTextures(e)
    for _, k in ipairs({ "Left", "Middle", "Right", "Mid" }) do
      local r = e[k]
      if type(r) == "table" and r.SetAlpha then r:SetAlpha(0) end
    end
    local fill = NF.Solid(e, "BACKGROUND", T.bg, 1)
    fill:SetAllPoints()
    local border = NF.Border(e, BLACK)
    if e.SetTextInsets then e:SetTextInsets(6, 6, 0, 0) end
    if e.SetFont then e:SetFont(fontPath(NF, false), 12, "") end
    if e.hint then e.hint:ClearAllPoints(); e.hint:SetPoint("LEFT", 6, 0) end
    e:HookScript("OnEnter", function() border:SetColor(T.accent.r, T.accent.g, T.accent.b, 1) end)
    e:HookScript("OnLeave", function() border:SetColor(0, 0, 0, 1) end)
    e.nwBorder = border
  end,

  -- W.Select: a field like the edit box (bg in a line edge, text in fg) with a small chevron in place of
  -- Blizzard's yellow round arrow button; accent edge under the mouse
  select = function(c, b)
    local NF, T = c.NF, c.NF.THEME
    if b.arrow then b.arrow:SetAlpha(0); b.arrow:Hide() end
    local hl = b.GetHighlightTexture and b:GetHighlightTexture()
    if hl and hl.SetAlpha then hl:SetAlpha(0) end
    local hover = false
    function b:Restyle()
      local edge = hover and T.accent or T.line
      self:SetBackdropColor(T.bg.r, T.bg.g, T.bg.b, 1)
      self:SetBackdropBorderColor(edge.r, edge.g, edge.b, 1)
      self.text:SetTextColor(T.fg.r, T.fg.g, T.fg.b)
      local arm = hover and T.fg or T.muted
      for _, t in ipairs(self.nwChevron or {}) do t:SetColorTexture(arm.r, arm.g, arm.b, 1) end
    end
    b.nwChevron = {}
    for i, side in ipairs({ -1, 1 }) do              -- "\" then "/", meeting at the bottom
      local t = NF.Solid(b, "OVERLAY", T.muted, 1)
      t:SetSize(6, 1.5)
      t:SetPoint("CENTER", b, "RIGHT", -12 + side * 2, 1)
      if t.SetRotation then t:SetRotation(side * math.pi / 4) end
      b.nwChevron[i] = t
    end
    b.text:SetPoint("LEFT", 8, 0)
    b:HookScript("OnEnter", function(self) hover = true; self:Restyle() end)
    b:HookScript("OnLeave", function(self) hover = false; self:Restyle() end)
    b:Restyle()
  end,

  window = function(c, f)
    local NF, Parts, St = c.NF, c.Parts, c.St
    local HEADER = St.WINDOW_HEADER or 52
    fadeTextures(f)                                  -- the rock and dialog edge, the title band, the gold lines
    local oldTitle = f.title
    local text = oldTitle and oldTitle.GetText and oldTitle:GetText() or ""
    if oldTitle then oldTitle:Hide() end
    if f.close then f.close:Hide() end
    f.backdrop = Parts.Backdrop(f)
    if f.backdrop.Card then f.backdrop:Card(CARD, HEADER + CARD, CARD, CARD) end
    NF.Border(f, St.BORDER_RGB or BLACK)
    local rule = NF.Solid(f, "ARTWORK", St.BORDER_RGB or BLACK, 1)
    rule:SetPoint("TOPLEFT", 0, -HEADER)
    rule:SetPoint("TOPRIGHT", 0, -HEADER)
    hairline(NF, rule)
    f.suiteClose = Parts.TitleBar(f, text, nil)      -- sets f.title (f:SetTitle keeps working), f.logo, f.subtitle
    local logo = f.logo
    if logo then
      local icon = addonIcon(c.addon)
      if icon and logo.icon then
        logo.icon:SetTexture(icon)
        logo.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        logo.icon:SetAlpha(1)
      end
      logo:SetScript("OnClick", nil)                 -- the suite's logo opens the suite's options; ours is only the brand
      logo:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:AddLine(f.title and f.title:GetText() or text)
        GameTooltip:Show()
      end)
      logo:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    if f.version and f.title then
      local T = NF.THEME
      f.version:ClearAllPoints()
      f.version:SetPoint("BOTTOMLEFT", f.title, "BOTTOMRIGHT", 8, 2)
      f.version:SetTextColor(T.muted.r, T.muted.g, T.muted.b)
    end
    if f.content then
      f.content:ClearAllPoints()
      f.content:SetPoint("TOPLEFT", CARD, -(HEADER + CARD))
      f.content:SetPoint("BOTTOMRIGHT", -CARD, CARD)
    end
    if f.grip then f.grip:SetFrameLevel(f:GetFrameLevel() + 20) end
    local function paint() if f.backdrop.Paint then f.backdrop:Paint(1) end end
    paint()
    f:HookScript("OnShow", paint)
  end,

  tabs = function(c, tabs)
    local NF, St = c.NF, c.St
    local T = NF.THEME
    local prev
    for _, b in ipairs(tabs.buttons or {}) do
      if b.blizzard then
        fadeButtonArt(b)
        local label = b.GetText and b:GetText() or ""
        -- Blizzard's label must go for good: a state change (hover, select) brought it back over ours when it was
        -- only faded (seen in game 2026-12-01), so it is emptied and hidden, and b:SetText reaches our label.
        local blizText = type(b.Text) == "table" and b.Text or (b.GetFontString and b:GetFontString())
        if b.SetText then b:SetText("") end
        if blizText then blizText:SetAlpha(0); blizText:Hide() end
        b:SetHeight(St.TAB_H or 26)
        local fill = NF.Solid(b, "BACKGROUND", T.panel, 0.9)
        fill:SetAllPoints()
        b.nwWash = NF.Solid(b, "BORDER", T.accent, St.TAB_SELECTED_FILL or 0.22)
        b.nwWash:SetAllPoints()
        b.nwBorder = NF.Border(b, T.line)
        b.nwText = NF.Font(b, St.TAB_SIZE or 12, nil, T.muted, true)
        b.nwText:SetText(label)
        b.nwMark = NF.Solid(b, "ARTWORK", T.accent, 1)
        b.nwMark:SetSize(5, 5)
        if b.nwMark.SetRotation then b.nwMark:SetRotation(St.TAB_MARK_ROTATION or math.pi / 4) end
        b.nwMark:SetPoint("RIGHT", b.nwText, "LEFT", -5, 0)
        local function size(self) self:SetWidth(math.ceil(self.nwText:GetStringWidth() or 0) + TAB_PAD * 2 + MARK_ROOM) end
        size(b)
        b.SetText = function(self, s) self.nwText:SetText(s or ""); size(self) end
        b.GetText = function(self) return self.nwText:GetText() end
        -- Blizzard's tab resizes itself on show and on a display change (to its art's minimum width); ours sizes to
        -- the label
        if b.UnregisterEvent then b:UnregisterEvent("DISPLAY_SIZE_CHANGED") end
        b:SetScript("OnShow", size)
        b:ClearAllPoints()
        if prev then
          b:SetPoint("TOPLEFT", prev, "TOPRIGHT", TAB_GAP, 0)
        else
          b:SetPoint("TOPLEFT", tabs.frame, "BOTTOMLEFT", 0, -2)
        end
        prev = b
        b:HookScript("OnEnter", function(self)
          if self.nwOn then return end
          self.nwText:SetTextColor(T.fg.r, T.fg.g, T.fg.b)
          self.nwBorder:SetColor(T.accent.r, T.accent.g, T.accent.b, 1)
        end)
        b:HookScript("OnLeave", function(self) paintTab(c, self, self.nwOn) end)
      end
    end
    tabs.onPaint = function(t)
      for i, key in ipairs(t.order or {}) do
        local b = t.buttons[i]
        if b and b.nwText then
          b.nwOn = key == t.current
          paintTab(c, b, b.nwOn)
        end
      end
    end
    tabs.onPaint(tabs)
  end,
}


local function activateSuite(addonName)
  local NF, Parts, St = suite()
  if not NF then return false end
  return W.ActivateSkin({
    name = "suite", ctx = { NF = NF, Parts = Parts, St = St, addon = addonName }, skinners = W.SUITE_SKINNERS,
    theme = function() return W.SuiteTheme(NF) end,
  })
end

function W.HasSuite() return suite() ~= nil end
W.UseSuite = activateSuite
