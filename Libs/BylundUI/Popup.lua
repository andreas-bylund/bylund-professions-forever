local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Popup menu in the row style (our own, not UIDropDownMenu) and a select button that opens it.
--
-- W.ShowPopup(anchor, entries, width): entries = { { text, onClick, checked, header, separator, role }, ... }
--   header = true gives a muted heading row, separator = true a line, checked = true a check mark. A click outside closes it.
-- W.ClosePopup()
-- W.Select(parent, w, options, value, onChange): a button that shows the choice and opens a popup with the options.
--   options = { { value, label }, ... } or strings. b:SetValue(v), b.value.
local popup
local POPUP_ROW_H = 22
local POPUP_MAX_ROWS = 22

function W.ClosePopup() if popup then popup:Hide() end end
local ClosePopup = W.ClosePopup

local function MakePopupRow(parent, index)
  local r = CreateFrame("Button", nil, parent, "BackdropTemplate")
  r:SetHeight(POPUP_ROW_H)
  r:SetPoint("TOPLEFT", 6, -6 - (index - 1) * POPUP_ROW_H)
  r:SetPoint("TOPRIGHT", -6, -6 - (index - 1) * POPUP_ROW_H)
  W.SetBackdrop(r, W.WHITE, W.TOOLTIP_EDGE, 8, 2)
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 8, 0); r.text:SetPoint("RIGHT", -22, 0)
  r.text:SetJustifyH("LEFT")
  r.text:SetWordWrap(false)
  if W.Skin then W.Skin("font", r.text) end
  r.check = r:CreateTexture(nil, "OVERLAY")
  r.check:SetSize(14, 14); r.check:SetPoint("RIGHT", -6, 0)
  r.check:SetTexture(W.CHECK)
  r.line = r:CreateTexture(nil, "ARTWORK")
  r.line:SetTexture(W.WHITE); r.line:SetHeight(1)
  r.line:SetPoint("LEFT", 4, 0); r.line:SetPoint("RIGHT", -4, 0)
  r:SetHighlightTexture(W.HIGHLIGHT, "ADD")
  r:SetScript("OnClick", function(self)
    if self.entry and self.entry.onClick then
      ClosePopup()
      self.entry.onClick(self.entry)
    end
  end)
  return r
end

local function RenderPopup()
  local t = W.Theme()
  local entries = popup.entries
  local total = #entries
  local maxOffset = math.max(0, total - POPUP_MAX_ROWS)
  popup.offset = math.max(0, math.min(maxOffset, popup.offset or 0))
  local shown = math.min(total, POPUP_MAX_ROWS)
  for i = 1, shown do
    local e = entries[popup.offset + i]
    local r = popup.rows[i] or MakePopupRow(popup, i)
    popup.rows[i] = r
    r.entry = e
    r.text:SetText(e.text or "")
    r.check:SetShown(e.checked == true)
    r.line:SetShown(e.separator == true)
    r.line:SetColorTexture(t.goldLine[1], t.goldLine[2], t.goldLine[3], 0.5)
    if e.separator then
      r.text:SetText(""); r:SetBackdropColor(0, 0, 0, 0); r:SetBackdropBorderColor(0, 0, 0, 0); r:Disable()
    elseif e.header then
      W.Color(r.text, "dim"); r:SetBackdropColor(0, 0, 0, 0); r:SetBackdropBorderColor(0, 0, 0, 0); r:Disable()
    else
      W.Color(r.text, e.role or (e.checked and "title" or "text"))
      r:SetBackdropColor(unpack(e.checked and t.rowSelected or t.row))
      r:SetBackdropBorderColor(unpack(t.rowEdge))
      r:Enable()
    end
    r:Show()
  end
  for i = shown + 1, #popup.rows do popup.rows[i]:Hide() end
  popup:SetHeight(shown * POPUP_ROW_H + 12)
  if total > shown then popup.more:SetText(("%d more, scroll"):format(total - shown - popup.offset)) else popup.more:SetText("") end
end

function W.ShowPopup(anchor, entries, width)
  if not popup then
    popup = W.Panel(UIParent, "popup", 12, 3)
    popup:SetFrameStrata("TOOLTIP")
    popup:SetClampedToScreen(true)
    popup:EnableMouse(true)
    popup:EnableMouseWheel(true)
    popup.rows = {}
    popup.more = W.Label(popup, "", "GameFontHighlightSmall", "dim", "RIGHT")
    popup.more:SetPoint("BOTTOMRIGHT", -8, -12)
    popup:SetScript("OnMouseWheel", function(self, delta) self.offset = (self.offset or 0) - delta * 3; RenderPopup() end)
    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("TOOLTIP")
    catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    catcher:SetScript("OnClick", ClosePopup)
    catcher:Hide()
    popup.catcher = catcher
    popup:SetScript("OnHide", function() catcher:Hide() end)
    popup:SetScript("OnShow", function()
      catcher:Show()
      popup:SetFrameLevel((catcher:GetFrameLevel() or 0) + 10)
    end)
  end
  popup.entries = entries or {}
  popup.offset = 0
  popup:SetWidth(width or 240)
  popup:ClearAllPoints()
  popup:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  RenderPopup()
  popup:Show()
  return popup
end
function W.IsPopupShown() return popup ~= nil and popup:IsShown() end

function W.Select(parent, w, options, value, onChange)
  local b = W.TabButton(parent, "", w or 160, 24)
  b.options = {}
  for i, o in ipairs(options or {}) do
    b.options[i] = type(o) == "table" and o or { value = o, label = tostring(o) }
  end
  b.arrow = b:CreateTexture(nil, "OVERLAY")
  b.arrow:SetSize(16, 16); b.arrow:SetPoint("RIGHT", -6, 0)
  b.arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
  b.text:SetPoint("RIGHT", -24, 0)
  function b:SetValue(v)
    self.value = v
    for _, o in ipairs(self.options) do
      if o.value == v then self.text:SetText(o.label or tostring(o.value)); return end
    end
    self.text:SetText(v == nil and "" or tostring(v))
  end
  b:SetScript("OnClick", function(self)
    if W.IsPopupShown() then ClosePopup() return end
    local entries = {}
    for _, o in ipairs(self.options) do
      entries[#entries + 1] = { text = o.label or tostring(o.value), checked = o.value == self.value,
        onClick = function() self:SetValue(o.value); if onChange then onChange(o.value, self) end end }
    end
    W.ShowPopup(self, entries, self:GetWidth())
  end)
  if value == nil and b.options[1] then value = b.options[1].value end
  b:SetValue(value)
  if W.Skin then W.Skin("select", b) end
  return b
end
