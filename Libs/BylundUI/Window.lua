local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Window shell in the Dungeon Journal style (rock + dialog border, title band with gold lines, close button, movable, optionally
-- resizable, Esc closes) and Blizzard tabs below the window with lazy pages.

-- W.Window(name, title, w, h, opts)
--   opts.db         table where point/x/y/w/h/scale are saved (e.g. MyAddonDB.window); read when the window is created
--   opts.resizable  true gives a resize grip at the bottom right; opts.minSize = { w, h }
--   opts.version    text after the title ("0.1.0")
--   opts.strip      true gives f.strip: a header panel at the top of the content (status, buttons), opts.stripHeight (36)
--   opts.scale      starting scale when there is no db
--   opts.onShow(f) / opts.onHide(f) / opts.onResize(f)
-- Returns the frame with f.content (the content panel), f.title, f.close, f.band, f.strip, f.grip.
-- f:SetTitle(text), f:Toggle(), f:SetWindowScale(s), f:ResetPosition().
function W.Window(name, title, w, h, opts)
  opts = opts or {}
  local db = opts.db
  local t = W.Theme()
  local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
  f:SetSize(db and db.w or w, db and db.h or h)
  local point = db and db.point or "CENTER"
  f:SetPoint(point, UIParent, point, db and db.x or 0, db and db.y or (point == "CENTER" and 10 or 0))
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if db then
      local p, _, _, x, y = self:GetPoint()
      db.point, db.x, db.y = p, x, y
    end
  end)
  f:SetScale(db and db.scale or opts.scale or 1)
  W.SetBackdrop(f, W.ROCK, W.DIALOG_EDGE, 24, 6)
  f:SetBackdropColor(unpack(t.frame))

  -- title band with gold lines
  f.band = f:CreateTexture(nil, "BACKGROUND")
  f.band:SetTexture(W.WHITE)
  f.band:SetColorTexture(unpack(t.topBand))
  f.band:SetPoint("TOPLEFT", 12, -10)
  f.band:SetPoint("TOPRIGHT", -12, -10)
  f.band:SetHeight(34)
  f.lineTop = W.GoldLine(f, 0.65)
  f.lineTop:SetPoint("TOPLEFT", f.band, "TOPLEFT", 0, 0); f.lineTop:SetPoint("TOPRIGHT", f.band, "TOPRIGHT", 0, 0)
  f.lineBottom = W.GoldLine(f, 0.45)
  f.lineBottom:SetPoint("BOTTOMLEFT", f.band, "BOTTOMLEFT", 0, 0); f.lineBottom:SetPoint("BOTTOMRIGHT", f.band, "BOTTOMRIGHT", 0, 0)
  f.title = W.Label(f, title, "GameFontNormalLarge", "titleBright", "CENTER")
  f.title:SetPoint("TOP", 0, -18)
  W.Shadow(f.title)
  if opts.version then
    f.version = W.Label(f, "v" .. tostring(opts.version), "GameFontHighlightSmall", "dim")
    f.version:SetPoint("LEFT", f.title, "RIGHT", 6, -1)
  end
  function f:SetTitle(text) self.title:SetText(text) end

  f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  f.close:SetPoint("TOPRIGHT", -3, -3)

  -- content panel with parchment
  f.content = W.Panel(f, "content", 14, 4, 0.18)
  f.content:SetPoint("TOPLEFT", 18, -52)
  f.content:SetPoint("BOTTOMRIGHT", -18, 18)

  if opts.strip then
    f.strip = W.Panel(f.content, "header", 10, 2, 0.16)
    f.strip:SetPoint("TOPLEFT", 14, -12)
    f.strip:SetPoint("TOPRIGHT", -14, -12)
    f.strip:SetHeight(opts.stripHeight or 36)
  end

  if opts.resizable then
    f:SetResizable(true)
    local minW = opts.minSize and opts.minSize[1] or 400
    local minH = opts.minSize and opts.minSize[2] or 300
    if f.SetResizeBounds then f:SetResizeBounds(minW, minH) elseif f.SetMinResize then f:SetMinResize(minW, minH) end
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -6, 6)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
      f:StopMovingOrSizing()
      if db then db.w, db.h = f:GetWidth(), f:GetHeight() end
      if opts.onResize then opts.onResize(f) end
    end)
    f.grip = grip
  end

  function f:Toggle() if self:IsShown() then self:Hide() else self:Show() end end
  function f:SetWindowScale(s)
    s = math.max(0.5, math.min(2, tonumber(s) or 1))
    self:SetScale(s)
    if db then db.scale = s end
  end
  function f:ResetPosition()
    self:ClearAllPoints()
    self:SetPoint("CENTER", UIParent, "CENTER", 0, 10)
    self:SetSize(w, h)
    self:SetScale(opts.scale or 1)
    if db then db.point, db.x, db.y, db.w, db.h, db.scale = "CENTER", 0, 10, w, h, opts.scale or 1 end
  end

  f:SetScript("OnShow", function(self) if opts.onShow then opts.onShow(self) end end)
  f:SetScript("OnHide", function(self)
    if W.ClosePopup then W.ClosePopup() end
    if opts.onHide then opts.onHide(self) end
  end)
  if name then tinsert(UISpecialFrames, name) end
  W.Register(f, "window")
  if W.Skin then W.Skin("window", f) end
  f:Hide()
  return f
end

-- Blizzard tabs below a window (PanelTabButtonTemplate, with a fallback to W.TabButton) and lazy pages.
-- pages = { { key = "home", label = "Home", build = function(page) ... return api end }, ... }
--   api (optional): OnShow(), Refresh(). The page is built the first time its tab is shown.
-- opts.db      table where db.tab (the selected tab) is saved; the window opens on it
-- opts.area    the frame the pages fill (default f.content); opts.anchor = a frame whose bottom edge the pages start at (e.g. f.strip)
-- opts.onShow(key)
-- Returns tabs: tabs:Show(key), tabs:Current(), tabs:Page(key) (api), tabs:Refresh(), tabs.buttons, tabs.pages.
function W.Tabs(f, pages, opts)
  opts = opts or {}
  local tabs = { frame = f, pages = {}, order = {}, buttons = {}, db = opts.db }
  local area = opts.area or f.content
  for i, p in ipairs(pages) do
    tabs.pages[p.key] = { key = p.key, label = p.label, build = p.build }
    tabs.order[i] = p.key
  end

  local prefix = (f.GetName and f:GetName() or "BylundUIWindow") .. "Tab"
  local function MakeTab(index, key)
    local name = prefix .. index
    local label = tabs.pages[key].label
    local b
    local ok = pcall(function() b = CreateFrame("Button", name, f, "PanelTabButtonTemplate") end)
    if not ok or not b then
      b = nil
      ok = pcall(function() b = CreateFrame("Button", name, f, "CharacterFrameTabButtonTemplate") end)
    end
    if ok and b then
      b.blizzard = true
      b:SetText(label)
      b:SetID(index)
      if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, b, 4) end
      b:SetScript("OnClick", function()
        if PlaySound then PlaySound(SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841) end
        tabs:Show(key)
      end)
    else
      b = W.TabButton(f, label, 96, 26, function() tabs:Show(key) end)
      b.text:ClearAllPoints(); b.text:SetPoint("CENTER"); b.text:SetJustifyH("CENTER")
    end
    if index == 1 then
      b:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 14, b.blizzard and 2 or -2)
    else
      b:SetPoint("TOPLEFT", tabs.buttons[index - 1], "TOPRIGHT", b.blizzard and -14 or 2, 0)
    end
    return b
  end
  for i, key in ipairs(tabs.order) do tabs.buttons[i] = MakeTab(i, key) end
  if W.Skin then W.Skin("tabs", tabs) end
  if tabs.buttons[1] and tabs.buttons[1].blizzard then
    f.Tabs = tabs.buttons
    if PanelTemplates_SetNumTabs then PanelTemplates_SetNumTabs(f, #tabs.buttons) end
  end

  local function BuildPage(key)
    local p = tabs.pages[key]
    if p.page then return p end
    local page = CreateFrame("Frame", nil, area)
    if opts.anchor then
      page:SetPoint("TOPLEFT", opts.anchor, "BOTTOMLEFT", 0, -8)
    else
      page:SetPoint("TOPLEFT", area, "TOPLEFT", 14, -12)
    end
    page:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -14, 14)
    page:Hide()
    p.page = page
    p.api = p.build and p.build(page, tabs) or {}
    return p
  end

  function tabs:Show(key)
    if not self.pages[key] then key = self.order[1] end
    if not key then return end
    self.current = key
    if self.db then self.db.tab = key end
    for k, p in pairs(self.pages) do
      if p.page and k ~= key then p.page:Hide() end
    end
    local p = BuildPage(key)
    p.page:Show()
    for i, k in ipairs(self.order) do
      local b = self.buttons[i]
      if b.blizzard and PanelTemplates_SelectTab then
        if k == key then PanelTemplates_SelectTab(b) else PanelTemplates_DeselectTab(b) end
      elseif b.SetSelected then
        b:SetSelected(k == key)
      end
    end
    if self.onPaint then pcall(self.onPaint, self) end   -- a skin's own tab look (Skin.lua)
    if p.api.OnShow then p.api.OnShow() end
    if opts.onShow then opts.onShow(key) end
  end
  function tabs:Current() return self.current end
  function tabs:Page(key) local p = self.pages[key]; return p and p.api end
  function tabs:Refresh()
    local p = self.pages[self.current or ""]
    if p and p.page and p.page:IsShown() and p.api.Refresh then p.api.Refresh() end
  end
  function tabs:Has(key) return self.pages[key] ~= nil end

  f:HookScript("OnShow", function()
    if tabs.current then tabs:Refresh() else tabs:Show(tabs.db and tabs.db.tab or tabs.order[1]) end
  end)
  return tabs
end
