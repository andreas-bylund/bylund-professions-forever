local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Buttons and input: gold button, tab button (our own), checkbox, number box, search box, cycle button.

-- Button in the journal style: UIPanelButtonTemplate with gold text in every state.
function W.GoldButton(parent, text, w, h, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w or 96, h or 22)
  b:SetText(text or "")
  if b.SetNormalFontObject then b:SetNormalFontObject("GameFontNormal") end
  if b.SetHighlightFontObject then b:SetHighlightFontObject("GameFontNormal") end
  if b.SetDisabledFontObject then b:SetDisabledFontObject("GameFontDisable") end   -- disabled = grey (W.SetActive recolours by itself)
  b.text = b.GetFontString and b:GetFontString() or nil
  if b.text then
    b.text.role = "buttonText"
    W.Color(b.text, "buttonText")
    W.Register(b.text, "label", "buttonText")
  end
  if onClick then b:SetScript("OnClick", onClick) end
  if W.Skin then W.Skin("button", b) end
  return b
end

-- Active = locked (Disable) with bright gold text; inactive = clickable with muted text. For button rows that work as tabs.
function W.SetActive(btn, active)
  if active then
    if btn.Disable then btn:Disable() end
    btn:SetAlpha(1)
    if btn.text then btn.text.role = "buttonText"; W.Color(btn.text, "buttonText") end
  else
    if btn.Enable then btn:Enable() end
    btn:SetAlpha(0.95)
    if btn.text then btn.text.role = "tabText"; W.Color(btn.text, "tabText") end
  end
end

-- Our own tab/row button (BackdropTemplate): brown with a gold edge when selected. b:SetSelected(bool).
function W.TabButton(parent, text, w, h, onClick)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(w or 96, h or 26)
  W.SetBackdrop(b, W.WHITE, W.TOOLTIP_EDGE, 9, 2)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  b.text:SetPoint("LEFT", 10, 0); b.text:SetPoint("RIGHT", -10, 0)
  b.text:SetJustifyH("LEFT")
  b.text:SetWordWrap(false)
  b.text:SetText(text or "")
  if W.Skin then W.Skin("font", b.text) end
  b.selected = false
  function b:Restyle()
    local t = W.Theme()
    self:SetBackdropColor(unpack(self.selected and t.tabOn or t.tabOff))
    self:SetBackdropBorderColor(unpack(self.selected and t.title or t.rowEdge))
    W.Color(self.text, "title")
  end
  function b:SetSelected(sel) self.selected = sel and true or false; self:Restyle() end
  b:SetHighlightTexture(W.HIGHLIGHT, "ADD")
  if onClick then b:SetScript("OnClick", onClick) end
  b:Restyle()
  W.Register(b, "restyle")
  return b
end
function W.SetTabSelected(b, selected) b:SetSelected(selected) end

-- Checkbox with a label. onChange(checked, self). tip = tooltip text.
function W.Checkbox(parent, label, checked, onChange, tip)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  cb:SetChecked(checked and true or false)
  cb.label = W.Label(cb, label, "GameFontHighlight", "text")
  cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
  cb:SetScript("OnClick", function(self) if onChange then onChange(self:GetChecked() and true or false, self) end end)
  if tip then W.Tooltip(cb, label, tip) end
  function cb:SetValue(v) self:SetChecked(v and true or false) end
  if W.Skin then W.Skin("checkbox", cb) end
  return cb
end

-- Number box. onChange(number) when Enter is pressed or focus is lost with a valid value; otherwise the text is restored.
-- fmt(v) formats the value (default tostring). e:Value(fallback) reads the number, e:SetValue(v) sets it.
function W.NumberBox(parent, w, value, onChange, fmt)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(w or 70, 22)
  e:SetAutoFocus(false)
  e:SetMaxLetters(12)
  e.fmt = fmt or function(v) return tostring(v) end
  e.value = value
  e:SetText(value ~= nil and e.fmt(value) or "")
  local function commit(self)
    local v = tonumber(((self:GetText() or ""):gsub(",", ".")))  -- extra parentheses: gsub returns two values
    if v then self.value = v; if onChange then onChange(v, self) end end
    self:SetText(self.value ~= nil and self.fmt(self.value) or "")
    self:ClearFocus()
  end
  e:SetScript("OnEnterPressed", commit)
  e:SetScript("OnEditFocusLost", commit)
  e:SetScript("OnEscapePressed", function(self) self:SetText(self.value ~= nil and self.fmt(self.value) or ""); self:ClearFocus() end)
  function e:Value(fallback) return tonumber(((self:GetText() or ""):gsub(",", "."))) or fallback end
  function e:SetValue(v) self.value = v; self:SetText(v ~= nil and self.fmt(v) or "") end
  if W.Skin then W.Skin("editbox", e) end
  return e
end

-- Search box with placeholder text that disappears when something is typed. onChange(text, userInput). e:Query() gives the text in lower case.
function W.SearchBox(parent, w, placeholder, onChange)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(w or 160, 22)
  e:SetAutoFocus(false)
  e.hint = W.Label(e, placeholder or "Search", "GameFontHighlightSmall", "dim")
  e.hint:SetPoint("LEFT", 2, 0)
  e:SetScript("OnTextChanged", function(self, user)
    self.hint:SetShown((self:GetText() or "") == "")
    if onChange then onChange(self:GetText() or "", user) end
  end)
  e:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  function e:Query() return (self:GetText() or ""):lower() end
  if W.Skin then W.Skin("editbox", e) end
  return e
end

-- Single-line text box with a placeholder (settings, names, subject lines). onChange(text, userInput) on every change,
-- including SetText; Esc and Enter only release focus (the text stays, unlike W.SearchBox). e:SetValue(text).
function W.TextBox(parent, w, placeholder, onChange, maxLetters)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(w or 160, 22)
  e:SetAutoFocus(false)
  if maxLetters then e:SetMaxLetters(maxLetters) end
  e.hint = W.Label(e, placeholder or "", "GameFontHighlightSmall", "dim")
  e.hint:SetPoint("LEFT", 2, 0)
  e:SetScript("OnTextChanged", function(self, user)
    self.hint:SetShown((self:GetText() or "") == "")
    if onChange then onChange(self:GetText() or "", user) end
  end)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  function e:SetValue(text)
    self:SetText(text or "")
    self.hint:SetShown((text or "") == "")
  end
  if W.Skin then W.Skin("editbox", e) end
  return e
end

-- Cycle button: shows the current choice, left-click next, right-click previous. options = { {value=, label=}, ... }
-- or a list of strings. onChange(value, self). b:SetValue(v).
function W.Cycle(parent, w, options, value, onChange)
  local b = W.GoldButton(parent, "", w or 120, 22)
  b.options = {}
  for i, o in ipairs(options or {}) do
    b.options[i] = type(o) == "table" and o or { value = o, label = tostring(o) }
  end
  function b:SetValue(v)
    self.value = v
    for _, o in ipairs(self.options) do
      if o.value == v then self:SetText(o.label or tostring(o.value)); return end
    end
    self:SetText(tostring(v))
  end
  function b:Index()
    for i, o in ipairs(self.options) do if o.value == self.value then return i end end
    return 1
  end
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:SetScript("OnClick", function(self, button)
    local n = #self.options
    if n == 0 then return end
    local i = self:Index() + (button == "RightButton" and -1 or 1)
    if i < 1 then i = n elseif i > n then i = 1 end
    self:SetValue(self.options[i].value)
    if onChange then onChange(self.value, self) end
  end)
  if value == nil and b.options[1] then value = b.options[1].value end
  b:SetValue(value)
  return b
end
