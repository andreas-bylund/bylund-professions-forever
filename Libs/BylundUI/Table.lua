local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Sortable table with column headers, pooled rows, mouse wheel, row click, tooltip and empty text.
--
-- W.Table(parent, columns, opts)
--   columns = { { key = "name", label = "Name", w = 0, align = "LEFT", defaultDesc = false, tip = "..." }, ... }
--             w = 0 is a flexible width (at least 60 px); align "LEFT" | "RIGHT" | "CENTER"; tip = the header's tooltip
--   opts.sort       table { key, desc } holding the sort order (pass a db table to save it)
--   opts.onClick(entry, button, row), opts.tooltipFn(entry, tooltip), opts.rowTip (grey last tooltip line)
--   opts.rowH (20), opts.noTitle (no title line), opts.idKey ("id": field that identifies a row for selection and stable order)
-- t:Render(entries, title, cellFn, sortValue, emptyText)
--   cellFn(entry, key) gives the cell text, sortValue(entry, key) the compare value (nil last). entries are sorted in place.
-- t:Refresh() redraws with the last arguments, t:SetSelected(id), t.selectedID.
local ROW_H = 20
W.TABLE_ROW_H = ROW_H

local function LayoutColumns(tbl)
  local total = tbl.colFrame:GetWidth() or 0
  local fixed = 0
  for _, col in ipairs(tbl.columns) do if (col.w or 0) > 0 then fixed = fixed + col.w + 4 end end
  local x = 0
  tbl.colX = {}
  for i, col in ipairs(tbl.columns) do
    local w = (col.w or 0) > 0 and col.w or math.max(60, total - fixed)
    tbl.colX[i] = { x, w }
    local h = tbl.headers[i]
    h:ClearAllPoints(); h:SetPoint("LEFT", tbl.colFrame, "LEFT", x, 0); h:SetWidth(w)
    x = x + w + 4
  end
end

local function StyleRow(tbl, r)
  local t = W.Theme()
  local id = r.entry and r.entry[tbl.idKey]
  if id ~= nil and id == tbl.selectedID then
    r:SetBackdropColor(unpack(t.rowSelected)); r:SetBackdropBorderColor(unpack(t.title))
  else
    r:SetBackdropColor(unpack(t.row)); r:SetBackdropBorderColor(unpack(t.rowEdge))
  end
end

local function MakeRow(tbl, index)
  local r = CreateFrame("Button", nil, tbl, "BackdropTemplate")
  r:SetHeight(tbl.rowH - 1)
  r:SetPoint("TOPLEFT", tbl.line, "BOTTOMLEFT", 0, -4 - (index - 1) * tbl.rowH)
  r:SetPoint("TOPRIGHT", tbl.line, "BOTTOMRIGHT", 0, -4 - (index - 1) * tbl.rowH)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  W.SetBackdrop(r, W.WHITE, W.TOOLTIP_EDGE, 8, 2)
  r.cells = {}
  for i, col in ipairs(tbl.columns) do
    local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetJustifyH(col.align or "LEFT")
    fs:SetWordWrap(false)
    if W.Skin then W.Skin("font", fs) end
    r.cells[i] = fs
  end
  r:SetScript("OnClick", function(self, button)
    if not self.entry then return end
    if tbl.onClick then tbl.onClick(self.entry, button, self) end
  end)
  r:SetScript("OnEnter", function(self)
    if not self.entry then return end
    local t = W.Theme()
    self:SetBackdropColor(t.rowSelected[1], t.rowSelected[2], t.rowSelected[3], 1)
    if tbl.tooltipFn or tbl.rowTip then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if tbl.tooltipFn then tbl.tooltipFn(self.entry, GameTooltip) end
      if tbl.rowTip then GameTooltip:AddLine(tbl.rowTip, 0.6, 0.6, 0.6, true) end
      GameTooltip:Show()
    end
  end)
  r:SetScript("OnLeave", function(self) GameTooltip:Hide(); StyleRow(tbl, self) end)
  return r
end

function W.Table(parent, columns, opts)
  opts = opts or {}
  local tbl = W.Panel(parent, "plot", 10, 2)
  tbl.columns, tbl.rows, tbl.headers, tbl.offset = columns, {}, {}, 0
  tbl.sort = opts.sort or { key = columns[1] and columns[1].key, desc = columns[1] and columns[1].defaultDesc == true }
  tbl.rowH = opts.rowH or ROW_H
  tbl.onClick, tbl.tooltipFn, tbl.rowTip, tbl.idKey = opts.onClick, opts.tooltipFn, opts.rowTip, opts.idKey or "id"
  tbl:EnableMouseWheel(true)
  tbl:SetScript("OnMouseWheel", function(self, delta) self.offset = self.offset - delta * 3; self:Refresh() end)

  local top = 6
  tbl.title = W.Label(tbl, "", "GameFontHighlightSmall", "dim")
  tbl.title:SetPoint("TOPLEFT", 8, -6); tbl.title:SetPoint("TOPRIGHT", -8, -6)
  tbl.title:SetWordWrap(false)
  if opts.noTitle then tbl.title:Hide() else top = 22 end
  tbl.headerTop = top

  tbl.colFrame = CreateFrame("Frame", nil, tbl)
  tbl.colFrame:SetPoint("TOPLEFT", 8, -top); tbl.colFrame:SetPoint("TOPRIGHT", -8, -top)
  tbl.colFrame:SetHeight(tbl.rowH)
  for i, col in ipairs(columns) do
    local h = CreateFrame("Button", nil, tbl.colFrame)
    h:SetHeight(tbl.rowH)
    h.text = W.Label(h, col.label or col.key, "GameFontNormalSmall", "title", col.align or "LEFT")
    h.text:SetAllPoints()
    h.key = col.key
    if col.tip then W.Tooltip(h, col.label or col.key, col.tip) end
    h:SetScript("OnClick", function(self)
      local st = tbl.sort
      if st.key == self.key then st.desc = not st.desc else st.key = self.key; st.desc = col.defaultDesc == true end
      tbl.offset = 0
      tbl:Refresh()
    end)
    tbl.headers[i] = h
  end
  tbl.line = W.GoldLine(tbl, 0.5)
  tbl.line:SetPoint("TOPLEFT", tbl.colFrame, "BOTTOMLEFT", 0, -2); tbl.line:SetPoint("TOPRIGHT", tbl.colFrame, "BOTTOMRIGHT", 0, -2)
  tbl.empty = W.Label(tbl, "", "GameFontHighlightSmall", "dim")
  tbl.empty:SetPoint("TOPLEFT", tbl.line, "BOTTOMLEFT", 4, -8); tbl.empty:SetPoint("RIGHT", -8, 0)

  local function stableID(e) local v = e[tbl.idKey]; return v == nil and "" or tostring(v) end
  function tbl:Render(entries, title, cellFn, sortValue, emptyText)
    entries = entries or {}
    self.last = { entries = entries, title = title, cellFn = cellFn, sortValue = sortValue, emptyText = emptyText }
    local key, desc = self.sort.key, self.sort.desc
    if sortValue and key then
      table.sort(entries, function(a, b)
        local va, vb = sortValue(a, key), sortValue(b, key)
        if va == nil and vb == nil then return stableID(a) < stableID(b) end
        if va == nil then return false end
        if vb == nil then return true end
        if type(va) ~= type(vb) then va, vb = tostring(va), tostring(vb) end
        if va == vb then return stableID(a) < stableID(b) end
        if desc then return va > vb end
        return va < vb
      end)
    end
    if title then self.title:SetText(title) end
    for i, col in ipairs(self.columns) do
      local h = self.headers[i]
      local label = col.label or col.key
      h.text:SetText(label .. (col.key == key and (desc and " v" or " ^") or ""))
      h.text.role = col.key == key and "title" or "tabText"
      W.Color(h.text, h.text.role)
    end
    LayoutColumns(self)
    local n = math.max(1, math.floor(((self:GetHeight() or 0) - self.headerTop - 30) / self.rowH))
    if self.maxRows then n = math.min(n, self.maxRows) end
    local maxOffset = math.max(0, #entries - n)
    self.offset = math.max(0, math.min(maxOffset, self.offset or 0))
    for i = 1, n do
      local r = self.rows[i]
      if not r then r = MakeRow(self, i); self.rows[i] = r end
      local e = entries[self.offset + i]
      if e then
        r.entry = e
        for ci, col in ipairs(self.columns) do
          local fs = r.cells[ci]
          local pos = self.colX[ci]
          fs:ClearAllPoints(); fs:SetPoint("LEFT", r, "LEFT", pos[1] + 4, 0); fs:SetWidth(pos[2] - 4)
          fs:SetText(cellFn and cellFn(e, col.key) or tostring(e[col.key] or ""))
        end
        StyleRow(self, r)
        r:Show()
      else
        r.entry = nil
        r:Hide()
      end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
    self.empty:SetText(#entries == 0 and (emptyText or "") or "")
  end
  function tbl:Refresh()
    local l = self.last
    if l then self:Render(l.entries, l.title, l.cellFn, l.sortValue, l.emptyText) end
  end
  function tbl:SetSelected(id)
    self.selectedID = id
    for _, r in ipairs(self.rows) do if r.entry then StyleRow(self, r) end end
  end
  tbl:SetScript("OnSizeChanged", function(self) if self:IsShown() and self.last then self:Refresh() end end)
  -- theme change: rows and headers are recoloured by a redraw (W.Panel handles the panel itself)
  tbl.themeProxy = { Restyle = function() if tbl.last then tbl:Refresh() end end }
  W.Register(tbl.themeProxy, "restyle")
  return tbl
end
