local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Minimap button. Uses LibDBIcon/LibDataBroker if some other addon happens to have loaded them (then the button lands in
-- collectors like Leatrix/Bazooka), otherwise its own button with the same look and frame name (LibDBIcon10_<name>).
-- Left-click: opts.onClick(button, mouseButton). Right-click: opts.onRightClick or hide the button. Drag to move.
--
-- W.MinimapButton(name, icon, db, opts): db = { hide = false, angle = 200 } (LibDBIcon adds minimapPos).
--   opts.tooltip = { "Title", "line", ... } or function(tooltip); opts.hiddenMessage is printed when it is hidden
--   (through opts.print, default print). Call after PLAYER_LOGIN (Minimap has to exist).
-- Returns m: m:Show(), m:Hide(), m:Toggle(), m:IsShown(), m.button (own button) or m.usingLib.
local atan2 = math.atan2 or math.atan

function W.MinimapButton(name, icon, db, opts)
  opts = opts or {}
  db = db or {}
  local m = { name = name, db = db, usingLib = false }
  local button

  local function OnClick(self, mouseButton)
    if mouseButton == "RightButton" then
      if opts.onRightClick then opts.onRightClick(self) else m:Hide() end
    elseif opts.onClick then
      opts.onClick(self, mouseButton)
    end
  end

  local function FillTooltip(tt)
    if type(opts.tooltip) == "function" then opts.tooltip(tt) return end
    local lines = opts.tooltip or { name }
    tt:AddLine(lines[1] or name, 1, 0.82, 0.25)
    for i = 2, #lines do tt:AddLine(lines[i], 0.8, 0.8, 0.8) end
  end

  local function Position()
    if not button or not _G.Minimap or m.usingLib then return end
    local mm = _G.Minimap
    local angle = math.rad(db.angle or 200)
    local radius = (math.max(mm:GetWidth() or 140, mm:GetHeight() or 140) * 0.5) + 8
    button:ClearAllPoints()
    button:SetPoint("CENTER", mm, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
  end

  local function TryLibrary()
    local LibStub = _G.LibStub
    if not LibStub then return false end
    local ldb = LibStub("LibDataBroker-1.1", true)
    local lib = LibStub("LibDBIcon-1.0", true)
    if not (ldb and lib) then return false end
    local obj = ldb:NewDataObject(name, {
      type = "launcher", text = name, icon = icon,
      OnClick = OnClick,
      OnTooltipShow = FillTooltip,
    })
    lib:Register(name, obj, db)
    m.usingLib, m.lib = true, lib
    return true
  end

  local function CreateFallback()
    if not _G.Minimap then return end
    button = _G["LibDBIcon10_" .. name] or CreateFrame("Button", "LibDBIcon10_" .. name, _G.Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel((_G.Minimap:GetFrameLevel() or 0) + 8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button.dataObject = { type = "launcher", text = name, icon = icon }

    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20); bg:SetPoint("CENTER")
    local tex = button:CreateTexture(nil, "ARTWORK")
    tex:SetTexture(icon)
    tex:SetSize(20, 20); tex:SetPoint("CENTER")
    tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.icon = tex
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(54, 54); border:SetPoint("TOPLEFT", -1, 1)
    button.border = border
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    button:SetScript("OnClick", OnClick)
    button:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      FillTooltip(GameTooltip)
      GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:SetScript("OnDragStart", function(self)
      self:SetScript("OnUpdate", function()
        local mx, my = _G.Minimap:GetCenter()
        if not mx or not my then return end
        local x, y = GetCursorPosition()
        local scale = UIParent:GetEffectiveScale()
        x, y = x / scale, y / scale
        db.angle = math.deg(atan2(y - my, x - mx))
        Position()
      end)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    Position()
    if db.hide then button:Hide() else button:Show() end
    m.button = button
  end

  function m:Show()
    db.hide = false
    if self.usingLib then self.lib:Show(name) elseif button then button:Show() end
  end
  function m:Hide()
    db.hide = true
    if self.usingLib then self.lib:Hide(name) elseif button then button:Hide() end
    if opts.hiddenMessage then (opts.print or print)(opts.hiddenMessage) end
  end
  function m:Toggle() if db.hide then self:Show() else self:Hide() end end
  function m:IsShown() return not db.hide end

  if not TryLibrary() then CreateFallback() end
  return m
end
