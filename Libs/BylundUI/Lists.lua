local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- List row (the journal's boss/quest row), a virtual list with pooled rows and mouse wheel, and a log.

-- List row: icon on the left, title and sub line, badge on the right. row:SetSelected(bool), row:SetBadge(text, role).
-- Set row.tipItem (itemID) or row.tipSpell (spellID) for an item tooltip on hover.
function W.ListRow(parent, h)
  local r = CreateFrame("Button", nil, parent, "BackdropTemplate")
  h = h or 44
  r:SetHeight(h)
  W.SetBackdrop(r, W.WHITE, W.TOOLTIP_EDGE, 10, 2)
  local iconSize = math.max(18, h - 12)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(iconSize, iconSize)
  r.icon:SetPoint("LEFT", 8, 0)
  r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  r.badge = W.Label(r, "", "GameFontNormalSmall", "dim", "RIGHT")
  r.badge:SetPoint("RIGHT", -10, 0)
  r.badge:SetWidth(64)
  -- the title and the sub line are anchored to the row's centre line (+-8 px), not to the icon: then they never overlap
  r.title = W.Label(r, "", "GameFontNormal", "text")
  r.title:SetPoint("LEFT", r.icon, "RIGHT", 9, 8)
  r.title:SetPoint("RIGHT", r.badge, "LEFT", -4, 8)
  r.title:SetWordWrap(false)
  r.sub = W.Label(r, "", "GameFontHighlightSmall", "muted")
  r.sub:SetPoint("LEFT", r.icon, "RIGHT", 9, -8)
  r.sub:SetPoint("RIGHT", r.badge, "LEFT", -4, -8)
  r.sub:SetWordWrap(false)
  r:SetHighlightTexture(W.HIGHLIGHT, "ADD")
  r.selected = false
  function r:Restyle()
    local t = W.Theme()
    if self.selected then
      self:SetBackdropColor(unpack(t.rowSelected)); self:SetBackdropBorderColor(unpack(t.title))
    else
      self:SetBackdropColor(unpack(t.row)); self:SetBackdropBorderColor(unpack(t.rowEdge))
    end
  end
  function r:SetSelected(sel) self.selected = sel and true or false; self:Restyle() end
  function r:SetBadge(text, role)
    self.badge:SetText(text or "")
    self.badge.role = role or "dim"
    W.Color(self.badge, self.badge.role)
  end
  r:Restyle()
  W.AttachItemTooltip(r)
  W.Register(r, "restyle")
  return r
end

-- Virtual list: rows are pooled, the mouse wheel scrolls, the height follows the frame. list:Render(entries, fill) where
-- fill(row, entry) fills the row. opts.onClick(entry, row, button), opts.onCreate(row) runs once per pooled row,
-- opts.moreText ("%d more, scroll"), opts.upText ("scroll up").
function W.VirtualList(parent, rowH, opts)
  opts = opts or {}
  local list = CreateFrame("Frame", nil, parent)
  list.rowH, list.rows, list.offset, list.entries = rowH or 44, {}, 0, {}
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(self, delta)
    self.offset = self.offset - delta * 2
    self:Render(self.entries, self.fill)
  end)
  list:SetScript("OnSizeChanged", function(self) if self.fill then self:Render(self.entries, self.fill) end end)
  list.more = W.Label(list, "", "GameFontHighlightSmall", "dim", "RIGHT")
  list.more:SetPoint("BOTTOMRIGHT", 0, -12)
  function list:Render(entries, fill)
    self.entries, self.fill = entries or {}, fill
    entries = self.entries
    local h = self:GetHeight() or 0
    local n = math.max(1, math.floor(h / self.rowH))
    local maxOffset = math.max(0, #entries - n)
    self.offset = math.max(0, math.min(maxOffset, self.offset or 0))
    local below = #entries - (self.offset + n)
    self.more:SetText(below > 0 and (opts.moreText or "%d more, scroll"):format(below)
      or (self.offset > 0 and (opts.upText or "scroll up") or ""))
    for i = 1, n do
      local r = self.rows[i]
      if not r then
        r = W.ListRow(self, self.rowH - 4)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * self.rowH)
        r:SetPoint("TOPRIGHT", 0, -(i - 1) * self.rowH)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r:SetScript("OnClick", function(self, button) if self.entry and opts.onClick then opts.onClick(self.entry, self, button) end end)
        if opts.onCreate then opts.onCreate(r) end
        self.rows[i] = r
      end
      local e = entries[self.offset + i]
      if e then
        r.entry = e
        r.tipItem, r.tipSpell = nil, nil
        if fill then fill(r, e) end
        r:Show()
      else
        r.entry = nil
        r:Hide()
      end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
  end
  function list:Refresh() if self.fill then self:Render(self.entries, self.fill) end end
  function list:ScrollTo(index)
    self.offset = math.max(0, (index or 1) - 1)
    self:Refresh()
  end
  return list
end

-- Log: a ScrollingMessageFrame in a dark panel. log:Add(line), log:Clear().
function W.Log(parent)
  local panel = W.Panel(parent, "plot", 10, 2)
  local smf = CreateFrame("ScrollingMessageFrame", nil, panel)
  smf:SetPoint("TOPLEFT", 8, -6)
  smf:SetPoint("BOTTOMRIGHT", -8, 6)
  local font = ChatFontSmall or ChatFontNormal or GameFontHighlightSmall
  if font then smf:SetFontObject(font) end
  smf:SetJustifyH("LEFT")
  smf:SetFading(false)
  smf:SetMaxLines(400)
  smf:EnableMouseWheel(true)
  smf:SetScript("OnMouseWheel", function(self, delta) if delta > 0 then self:ScrollUp() else self:ScrollDown() end end)
  panel.smf = smf
  function panel:Add(line) self.smf:AddMessage(tostring(line)) end
  function panel:Clear() if self.smf.Clear then self.smf:Clear() end end
  return panel
end
