-- Minimal mock of the WoW UI API, enough to run BylundUI (and addons built on it) outside the game with
-- Python + lupa. Unknown capitalised methods are no-ops; the state that the components read back is kept.
local M = {}
local frames = {}
local timers, tickers = {}, {}
local now = 1760000000
M.prints = {}

local Widget = {}
Widget.__index = function(t, k)
  local v = rawget(Widget, k)
  if v ~= nil then return v end
  if type(k) == "string" and k:match("^%u") then return function() end end -- unknown method = no-op
  return nil -- plain fields (text, entry, ...) are nil as in WoW
end

local function newWidget(kind, parent, name)
  local w = setmetatable({
    _kind = kind, _parent = parent, _name = name, _shown = true, _w = 700, _h = 400, _scripts = {}, _events = {},
    _text = "", _points = {}, _children = {}, _id = 0, _enabled = true, _scale = 1, _alpha = 1, _strata = "MEDIUM",
    _level = parent and ((parent._level or 0) + 1) or 0, _lines = {},
  }, Widget)
  if kind ~= "Texture" and kind ~= "FontString" and kind ~= "Line" then frames[#frames + 1] = w end
  if parent and parent._children then parent._children[#parent._children + 1] = w end
  if name then _G[name] = w end
  return w
end
M.newWidget = newWidget

local function runScript(w, name, ...)
  local s = w._scripts[name]
  if s then return s(w, ...) end
end

function Widget:Show() if not self._shown then self._shown = true; runScript(self, "OnShow") end end
function Widget:Hide() if self._shown then self._shown = false; runScript(self, "OnHide") end end
function Widget:SetShown(b) if b then self:Show() else self:Hide() end end
function Widget:IsShown() return self._shown end
function Widget:IsVisible()
  local w = self
  while w do if not w._shown then return false end; w = w._parent end
  return true
end
function Widget:SetSize(w, h) self._w, self._h = w, h end
function Widget:SetAttribute(k, v) self._attr = self._attr or {}; self._attr[k] = v end
function Widget:SetWidth(w) self._w = w end
function Widget:SetHeight(h) self._h = h end
function Widget:GetWidth() return self._w end
function Widget:GetHeight() return self._h end
function Widget:GetLeft() return 100 end
function Widget:GetBottom() return 100 end
function Widget:GetCenter() return 500, 500 end
function Widget:GetEffectiveScale() return 1 end
function Widget:SetScale(s) self._scale = s end
function Widget:GetScale() return self._scale end
function Widget:SetPoint(p, rel, rp, x, y)
  -- the short forms SetPoint(point, x, y) and SetPoint(point, rel, x, y) as in the client
  if type(rel) == "number" then x, y, rel, rp = rel, rp, nil, nil
  elseif type(rp) == "number" then x, y, rp = rp, x, nil end
  self._points[#self._points + 1] = { p, rel, rp, x, y }
end
function Widget:SetAllPoints() self._points = { { "ALL" } } end
function Widget:GetPoint() local p = self._points[1]; if p then return p[1], p[2], p[3], p[4] or 0, p[5] or 0 end return "CENTER", nil, "CENTER", 0, 0 end
function Widget:GetNumPoints() return #self._points end
function Widget:ClearAllPoints() self._points = {} end
function Widget:SetText(t) self._text = t == nil and "" or tostring(t) end
function Widget:GetText() return self._text end
function Widget:SetScript(name, fn) self._scripts[name] = fn end
function Widget:GetScript(name) return self._scripts[name] end
function Widget:HookScript(name, fn)
  local old = self._scripts[name]
  self._scripts[name] = function(...) if old then old(...) end fn(...) end
end
function Widget:RegisterEvent(e)
  if M.unknownEvents and M.unknownEvents[e] then error("Unknown event " .. e) end
  self._events[e] = true
end
function Widget:UnregisterEvent(e) self._events[e] = nil end
function Widget:CreateTexture() return newWidget("Texture", self) end
function Widget:CreateLine() return newWidget("Line", self) end
function Widget:CreateFontString() return newWidget("FontString", self) end
function Widget:GetFontString() self._fs = self._fs or newWidget("FontString", self); return self._fs end
function Widget:SetColorTexture(r, g, b, a)
  assert(type(r) == "number" and type(g) == "number" and type(b) == "number", "SetColorTexture needs numbers")
  self._color = { r, g, b, a }
end
function Widget:SetTexture(t) self._tex = t end
function Widget:SetBackdrop(b) self._bdinfo = b end
function Widget:SetBackdropColor(r, g, b, a) assert(type(r) == "number", "SetBackdropColor needs numbers"); self._backdrop = { r, g, b, a } end
function Widget:SetBackdropBorderColor(r, g, b, a) assert(type(r) == "number", "SetBackdropBorderColor needs numbers"); self._border = { r, g, b, a } end
function Widget:SetTextColor(r, g, b) assert(type(r) == "number", "SetTextColor needs numbers"); self._textColor = { r, g, b } end
function Widget:SetEnabled(b) self._enabled = b and true or false end
function Widget:Enable() self._enabled = true end
function Widget:Disable() self._enabled = false end
function Widget:IsEnabled() return self._enabled end
function Widget:SetChecked(b) self._checked = b and true or false end
function Widget:GetChecked() return self._checked end
function Widget:SetID(id) self._id = id end
function Widget:GetID() return self._id end
function Widget:GetParent() return self._parent end
function Widget:GetName() return self._name end
function Widget:GetObjectType() return self._kind end
function Widget:GetFrameLevel() return self._level end
function Widget:SetFrameLevel(l) self._level = l end
function Widget:GetFrameStrata() return self._strata end
function Widget:SetFrameStrata(s) self._strata = s end
function Widget:SetAlpha(a) self._alpha = a end
function Widget:GetAlpha() return self._alpha end
function Widget:SetScrollChild(c) self._scrollChild = c end
function Widget:GetScrollChild() return self._scrollChild end
function Widget:GetVerticalScrollRange() return 0 end
function Widget:GetHorizontalScrollRange() return 0 end
function Widget:GetVerticalScroll() return 0 end
function Widget:GetHorizontalScroll() return 0 end
function Widget:AddMessage(line) self._lines[#self._lines + 1] = line end
function Widget:Clear() self._lines = {} end
function Widget:GetChildren() return unpack(self._children) end
function Widget:IsMouseOver() return false end

-- GameTooltip keeps its lines so tests can read them
local function newTooltip()
  local tt = newWidget("GameTooltip", nil, "GameTooltip")
  tt._shown = false
  function tt:SetOwner(owner, anchor) self._owner, self._anchor = owner, anchor; self._lines = {} end
  function tt:AddLine(text) self._lines[#self._lines + 1] = tostring(text) end
  function tt:SetText(text) self._lines = { tostring(text) } end
  function tt:SetItemByID(id) self._item = id; self._lines[#self._lines + 1] = "Item " .. tostring(id) end
  function tt:SetSpellByID(id) self._spell = id end
  function tt:SetHyperlink(link) self._link = link end
  function tt:Hide() self._shown = false; self._lines = {}; self._item = nil end
  function tt:Show() self._shown = true end
  return tt
end

function M.install()
  -- like the client: the AH tab template registers itself in the parent's Tabs list (parentArray); templates listed
  -- in M.failTemplates cannot be created (to exercise fallbacks)
  _G.CreateFrame = function(kind, name, parent, template)
    if template and M.failTemplates and M.failTemplates[template] then error("Couldn't find inherited node: " .. template) end
    local w = newWidget(kind, parent, name)
    w._template = template
    if template == "AuctionHouseFrameDisplayModeTabTemplate" and parent and type(parent.Tabs) == "table" then
      table.insert(parent.Tabs, w)
    end
    return w
  end
  _G.UIParent = newWidget("Frame", nil, "UIParent")
  _G.UISpecialFrames = {}
  _G.GameTooltip = newTooltip()
  _G.Minimap = newWidget("Frame", nil, "Minimap"); _G.Minimap._w, _G.Minimap._h = 140, 140
  _G.CharacterFrame = newWidget("Frame", _G.UIParent, "CharacterFrame"); _G.CharacterFrame._shown = false
  _G.ToggleCharacter = function() _G.CharacterFrame:SetShown(not _G.CharacterFrame:IsShown()) end
  _G.tinsert = table.insert
  _G.unpack = _G.unpack or table.unpack
  _G.date = os.date
  _G.GetTime = function() return now end
  _G.time = function() return now end
  _G.GetCursorPosition = function() return M.cursorX or 300, M.cursorY or 250 end
  _G.GetBuildInfo = function() return "1.60.1", "70338", "2026-10-09", 16001 end
  _G.UnitName = function() return "Testchar" end
  _G.C_Timer = {
    After = function(s, fn) timers[#timers + 1] = { at = now + s, fn = fn } end,
    NewTicker = function(s, fn)
      local t = { every = s, fn = fn }
      function t:Cancel() self.cancelled = true end
      tickers[#tickers + 1] = t
      return t
    end,
  }
  _G.C_Item = {
    GetItemNameByID = function(id) if id == 999999 then return nil end return "Item " .. id end,
    GetItemIconByID = function(id) return 1000 + id end,
    GetItemInfo = function(id) return "Item " .. id, "link", 1, 1, 1, "T", "S", 20, "", 1, id % 50 + 1 end,
  }
  _G.ACCEPT, _G.CANCEL, _G.YES, _G.NO, _G.OKAY = "Accept", "Cancel", "Yes", "No", "Okay"
  _G.StaticPopupDialogs = {}
  _G.StaticPopup_Show = function(which, a1, a2, data)
    local def = assert(StaticPopupDialogs[which], "unknown popup " .. tostring(which))
    local dialog = newWidget("Frame", nil, nil)
    dialog.editBox = newWidget("EditBox", dialog)
    dialog.data = data
    M.lastPopup = { which = which, text = def.text, data = data, a1 = a1, dialog = dialog, def = def }
    if def.OnShow then def.OnShow(dialog, data) end
    return dialog
  end
  M.acceptPopup = function()
    local p = M.lastPopup
    if p and p.def.OnAccept then p.def.OnAccept(p.dialog, p.data) end
  end
  M.cancelPopup = function()
    local p = M.lastPopup
    if p and p.def.OnCancel then p.def.OnCancel(p.dialog, p.data) end
  end
  _G.SlashCmdList = {}
  M.loadedAddons = {}
  _G.C_AddOns = {
    GetAddOnMetadata = function() return "test" end,
    DoesAddOnExist = function() return true end,
    IsAddOnLoaded = function(name) return M.loadedAddons[name] == true end,
    -- M.loadAddOn(name) lets a test create the frames an on-demand addon would define
    LoadAddOn = function(name)
      if M.loadAddOn then M.loadAddOn(name) end
      M.loadedAddons[name] = true
      return true
    end,
  }
  _G.Enum = {}
  _G.PlaySound = function() end
  _G.SOUNDKIT = { IG_CHARACTER_INFO_TAB = 841 }
  _G.IsControlKeyDown = function() return M.ctrl == true end
  _G.IsShiftKeyDown = function() return M.shift == true end
  _G.hooksecurefunc = function(a, b, c)
    if type(a) == "table" then
      local orig = a[b]
      a[b] = function(...) local r = { orig(...) }; c(...); return unpack(r) end
    else
      local orig = _G[a]
      _G[a] = function(...) local r = { orig(...) }; b(...); return unpack(r) end
    end
  end
  _G.PanelTemplates_SetNumTabs = function(frame, n) frame.numTabs = n end
  _G.PanelTemplates_SelectTab = function(tab) tab._selected = true end
  _G.PanelTemplates_DeselectTab = function(tab) tab._selected = false end
  _G.PanelTemplates_TabResize = function() end
  _G.PanelTemplates_SetTab = function(frame, id)
    frame.selectedTab = id
    for i, tab in ipairs(frame.Tabs or {}) do tab._selected = (i == id) end
  end
  _G.print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[i] = tostring(select(i, ...)) end
    local line = table.concat(t, " ")
    M.prints[#M.prints + 1] = line
    io.write("[print] ", line, "\n")
  end
end

function M.advance(seconds)
  now = now + seconds
  local due = {}
  for i = #timers, 1, -1 do
    if timers[i].at <= now then table.insert(due, 1, timers[i]); table.remove(timers, i) end
  end
  for _, tm in ipairs(due) do tm.fn() end
  for _, tk in ipairs(tickers) do if not tk.cancelled then tk.fn() end end
end
function M.now() return now end

function M.fire(event, ...)
  for _, f in ipairs(frames) do
    if f._events[event] and f._scripts.OnEvent then f._scripts.OnEvent(f, event, ...) end
  end
end

-- user actions
function M.click(w, button)
  if w._kind == "CheckButton" then w._checked = not w._checked end
  return runScript(w, "OnClick", button or "LeftButton")
end
function M.enter(w) return runScript(w, "OnEnter") end
function M.leave(w) return runScript(w, "OnLeave") end
function M.wheel(w, delta) return runScript(w, "OnMouseWheel", delta or 1) end
function M.typeText(w, text) w:SetText(text); runScript(w, "OnTextChanged", true) end
function M.enterPressed(w) return runScript(w, "OnEnterPressed") end
function M.lastPrint() return M.prints[#M.prints] end

M.frames = frames
return M
