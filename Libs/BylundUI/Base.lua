local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Basic helpers: backdrop, panels, lines, labels, headings, tooltips. Everything takes roles from the theme (Theme.lua).

W.WHITE        = "Interface\\Buttons\\WHITE8X8"
W.TOOLTIP_EDGE = "Interface\\Tooltips\\UI-Tooltip-Border"
W.ROCK         = "Interface\\FrameGeneral\\UI-Background-Rock"
W.DIALOG_EDGE  = "Interface\\DialogFrame\\UI-DialogBox-Border"
W.PARCHMENT    = "Interface\\QuestFrame\\QuestBG"
W.HIGHLIGHT    = "Interface\\QuestFrame\\UI-QuestTitleHighlight"
W.CHECK        = "Interface\\Buttons\\UI-CheckBox-Check"

local function c3(c) return c[1], c[2], c[3] end

-- A flat theme (W.Theme().flat, e.g. EllesmereUI) swaps the tooltip edge for a 1 px line. Every backdrop is
-- remembered (weak table), so W.RedoBackdrops() can redraw them all when the flatness changes.
local backdrops = setmetatable({}, { __mode = "k" })
local function applyBackdrop(f, bg, edge, edgeSize, inset)
  if edge == W.TOOLTIP_EDGE and W.Theme and W.Theme().flat then edge, edgeSize, inset = W.WHITE, 1, 1 end
  f:SetBackdrop({
    bgFile = bg, edgeFile = edge, tile = true, tileSize = 16, edgeSize = edgeSize or 12,
    insets = { left = inset or 3, right = inset or 3, top = inset or 3, bottom = inset or 3 },
  })
end
function W.SetBackdrop(f, bg, edge, edgeSize, inset)
  backdrops[f] = { bg, edge, edgeSize, inset }
  applyBackdrop(f, bg, edge, edgeSize, inset)
end
function W.RedoBackdrops()
  for f, b in pairs(backdrops) do
    if b[2] == W.TOOLTIP_EDGE then pcall(applyBackdrop, f, b[1], b[2], b[3], b[4]) end
  end
end

-- Parchment overlay (the journal's paper feel) at the very back of a panel.
function W.Parchment(f, alpha)
  local tex = f:CreateTexture(nil, "BACKGROUND", nil, -2)
  tex:SetPoint("TOPLEFT", 3, -3)
  tex:SetPoint("BOTTOMRIGHT", -3, 3)
  tex:SetTexture(W.PARCHMENT)
  tex:SetTexCoord(0, 1, 0, 1)
  tex:SetVertexColor(1.00, 0.95, 0.84)
  tex:SetAlpha(alpha or 0.16)
  -- a panel made while a flat theme is on (a window first opened after a skin took over) has no paper either
  if W.Theme and W.Theme().flat then tex:Hide() end
  return tex
end

-- Panel with a role ("content", "header", "left", "right", "row", "plot", "popup" ...). The colours follow the theme.
-- parchment = alpha for the parchment overlay (nil = none). p:SetRole(role) changes the role.
function W.Panel(parent, role, edgeSize, inset, parchment)
  local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  W.SetBackdrop(p, W.WHITE, W.TOOLTIP_EDGE, edgeSize or 12, inset or 3)
  p.role = role or "content"
  function p:SetRole(r)
    local t = W.Theme()
    self.role = r or "content"
    self:SetBackdropColor(unpack(t[self.role] or t.content))
    self:SetBackdropBorderColor(unpack(t[self.role .. "Edge"] or t.contentEdge))
  end
  p:SetRole(p.role)
  if parchment then p.parchment = W.Parchment(p, parchment) end
  W.Register(p, "panel", p.role)
  return p
end

-- Thin gold line (1 px high). Anchor it yourself: line:SetPoint("TOPLEFT", ...); line:SetPoint("TOPRIGHT", ...).
function W.GoldLine(parent, alpha)
  local t = W.Theme()
  local line = parent:CreateTexture(nil, "ARTWORK")
  line:SetTexture(W.WHITE)
  line:SetHeight(1)
  line.alpha = alpha or 0.65
  line:SetColorTexture(t.goldLine[1], t.goldLine[2], t.goldLine[3], line.alpha)
  W.Register(line, "line")
  return line
end

-- Text colour from a role or a colour table.
function W.Color(fs, role)
  local t = W.Theme()
  local c = type(role) == "table" and role or t[role] or t.text
  fs:SetTextColor(c3(c))
end
function W.Shadow(fs) fs:SetShadowColor(0, 0, 0, 1); fs:SetShadowOffset(1, -1) end

-- Label with a theme role ("title", "text", "muted", "dim", "good", "bad", "warn") or a colour table.
function W.Label(parent, text, font, role, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  fs:SetJustifyH(justify or "LEFT")
  if text then fs:SetText(text) end
  fs.role = role or "text"
  W.Color(fs, fs.role)
  if type(fs.role) == "string" then W.Register(fs, "label", fs.role) end
  if W.Skin then W.Skin("font", fs) end
  return fs
end

-- Heading: gold text with a line below. width sets the line's width (otherwise you anchor fs.line yourself).
function W.Heading(parent, text, width)
  local fs = W.Label(parent, text, "GameFontNormal", "title")
  W.Shadow(fs)
  fs.line = W.GoldLine(parent, 0.5)
  fs.line:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -3)
  if width then fs.line:SetWidth(width) end
  return fs
end

-- GameTooltip on hover: title (gold) + word-wrapped text. title and text may be functions (self as the argument);
-- a title function may return both the title and the text.
function W.Tooltip(f, title, text, anchor)
  f:EnableMouse(true)
  f:HookScript("OnEnter", function(self)
    local t, x = title, text
    if type(title) == "function" then t, x = title(self) end
    if type(x) == "function" then x = x(self) end
    if not t and not x then return end
    GameTooltip:SetOwner(self, anchor or "ANCHOR_RIGHT")
    if t then GameTooltip:AddLine(t, 1, 0.82, 0.25) end
    if x then GameTooltip:AddLine(x, 0.9, 0.9, 0.9, true) end
    GameTooltip:Show()
  end)
  f:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Item tooltip on hover, as in Blizzard's profession window: whoever fills the row sets f.tipItem (itemID) or
-- f.tipSpell (spell ID). Neither set = no tooltip.
local function showItemTip(self)
  if not GameTooltip then return end
  if self.tipItem then
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    W.SetItemTooltip(GameTooltip, self.tipItem)
    GameTooltip:Show()
  elseif self.tipSpell then
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local ok = pcall(GameTooltip.SetSpellByID, GameTooltip, self.tipSpell)
    if not ok then GameTooltip:SetText("spell:" .. tostring(self.tipSpell)) end
    GameTooltip:Show()
  end
end
function W.AttachItemTooltip(f)
  f:HookScript("OnEnter", showItemTip)
  f:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end
