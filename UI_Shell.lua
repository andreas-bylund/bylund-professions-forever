local ADDON, ns = ...
-- UI_Shell: the main window (W.Window + W.Tabs) and the minimap tooltip. Never opens by itself.
local W, L = ns.W, ns.L
local UI = {}
ns.UI = UI

local pages = {
  { key = "plan", label = L.TAB_PLAN, build = function(page) return ns.UI_Plan.Build(page) end },
  { key = "settings", label = L.TAB_SETTINGS, build = function(page) return ns.UI_Settings.Build(page) end },
  { key = "about", label = L.TAB_ABOUT, build = function(page) return ns.UI_About.Build(page) end },
  { key = "test", label = L.TAB_TEST, build = function(page) return ns.UI_Test.Build(page) end },
}

function UI:Build()
  if self.frame then return end
  local db = ns.db
  ns.Looks.Wear()
  self.testTab = db.settings.debug and true or false
  local shown = {}
  for _, p in ipairs(pages) do if p.key ~= "test" or self.testTab then shown[#shown + 1] = p end end
  local f = W.Window(ADDON .. "Frame", L.TITLE, 860, 580, {
    db = db.window, resizable = true, minSize = { 740, 440 }, version = ns.VERSION,
    onResize = function() if UI.tabs then UI.tabs:Refresh() end end,
  })
  self.frame = f
  self.tabs = W.Tabs(f, shown, { db = db })
  f:Hide()
end

-- A page whose content can be higher than the window: returns the frame to build in. Call :Fit(height) when the height of the
-- content is known. What does not fit is cut off and reached with the mouse wheel or the bar on the right.
function UI.Scroll(page)
  local s = CreateFrame("ScrollFrame", nil, page)
  s:SetPoint("TOPLEFT", 0, 0); s:SetPoint("BOTTOMRIGHT", 0, 0)
  local child = CreateFrame("Frame", nil, s)
  child:SetSize(1, 1)
  s:SetScrollChild(child)
  local bar = CreateFrame("Slider", nil, page)
  bar:SetOrientation("VERTICAL"); bar:SetWidth(8)
  bar:SetPoint("TOPRIGHT", 0, 0); bar:SetPoint("BOTTOMRIGHT", 0, 0)
  bar.track = bar:CreateTexture(nil, "BACKGROUND"); bar.track:SetAllPoints()
  bar:SetThumbTexture(W.WHITE)
  function bar:Restyle()
    local t, thumb = W.Theme(), self:GetThumbTexture()
    self.track:SetColorTexture(t.rowEdge[1], t.rowEdge[2], t.rowEdge[3], 0.5)
    if thumb then thumb:SetSize(8, 40); thumb:SetColorTexture(t.title[1], t.title[2], t.title[3], 0.8) end
  end
  bar:Restyle(); W.Register(bar, "restyle")
  bar:SetMinMaxValues(0, 0); bar:SetValue(0); bar:Hide()
  bar:SetScript("OnValueChanged", function(_, v) s:SetVerticalScroll(v) end)
  s:EnableMouseWheel(true)
  s:SetScript("OnMouseWheel", function(_, delta)
    bar:SetValue(math.max(0, math.min(child.over or 0, (bar:GetValue() or 0) - delta * 40)))
  end)
  -- the width the content may use; leaves room for the bar only when it is shown
  function child:Room() return math.max(1, (page:GetWidth() or 0) - ((self.over or 0) > 0 and 14 or 0)) end
  -- true = the bar came or went, so the width changed: lay out once more
  function child:Fit(h)
    local had = (self.over or 0) > 0
    self:SetSize(self:Room(), math.max(1, h))
    self.over = math.max(0, math.ceil(h - (page:GetHeight() or 0)))
    bar:SetMinMaxValues(0, self.over)
    bar:SetValue(math.min(bar:GetValue() or 0, self.over))
    bar:SetShown(self.over > 0)
    return had ~= (self.over > 0)
  end
  child.bar = bar
  return child
end

function UI:Show() self:Build(); self.frame:Show(); self.tabs:Show(ns.db.tab) end
function UI:Hide() if self.frame then self.frame:Hide() end end
function UI:Toggle() if self.frame and self.frame:IsShown() then self:Hide() else self:Show() end end
function UI:FillTooltip(tt)
  tt:AddLine(L.TITLE, 0.5, 0.82, 0.68)
  tt:AddLine(L.MINIMAP_TIP_1, 0.8, 0.8, 0.8)
  tt:AddLine(L.MINIMAP_TIP_2, 0.8, 0.8, 0.8)
  tt:AddLine(L.MINIMAP_TIP_3, 0.8, 0.8, 0.8)
end

local function refresh() ns.Debounce("RefreshUI", 0.1, function() if UI.tabs and UI.frame:IsShown() then UI.tabs:Refresh() end end) end
for _, e in ipairs({ "TestChanged", "PlanChanged", "PlanCompared", "ScanProgress", "AHChanged", "RouteChanged", "BuyChanged", "GuideShown", "SettingsChanged", "CraftChanged" }) do ns:On(e, refresh) end
