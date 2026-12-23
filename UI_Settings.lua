local ADDON, ns = ...
-- The Settings tab: look, guide, buying, general. Everything takes effect at once, except a new family of looks and the
-- Test tab, which need the Reload button.
local W, L = ns.W, ns.L
local UI_Settings = {}
ns.UI_Settings = UI_Settings

local ROW, LABEL = 32, 120

local function options(keys, prefix)
  local t = {}
  for i, k in ipairs(keys) do t[i] = { value = k, label = L[prefix .. k] } end
  return t
end

function UI_Settings.Build(page)
  local S, Looks = ns.db.settings, ns.Looks
  local api = { refresh = {} }
  local body = ns.UI.Scroll(page)
  api.body = body
  local left, right = CreateFrame("Frame", nil, body), CreateFrame("Frame", nil, body)
  local function changed() ns:Fire("SettingsChanged") end

  -- a box with a heading; rows are added from the top
  local function group(parent, title, rows, after)
    local g = W.Panel(parent, "row", 10, 2)
    g:SetHeight(42 + rows * ROW)
    parent.high = (parent.high or -10) + 10 + 42 + rows * ROW
    if after then
      g:SetPoint("TOPLEFT", after, "BOTTOMLEFT", 0, -10); g:SetPoint("TOPRIGHT", after, "BOTTOMRIGHT", 0, -10)
    else
      g:SetPoint("TOPLEFT", 0, 0); g:SetPoint("TOPRIGHT", 0, 0)
    end
    local h = W.Label(g, title, "GameFontNormal", "title")
    h:SetPoint("TOPLEFT", 14, -12)
    g.n = 0
    function g:Next() self.n = self.n + 1; return -(34 + (self.n - 1) * ROW) end
    return g
  end
  local function caption(g, y, text, tip)
    local f = CreateFrame("Frame", nil, g)
    f:SetPoint("TOPLEFT", 14, y); f:SetSize(LABEL, 24)
    local l = W.Label(f, text, "GameFontHighlight", "text")
    l:SetPoint("LEFT", 0, 0)
    if tip then W.Tooltip(f, text, tip) end
  end
  local function select(g, text, tip, opts, get, set)
    local y = g:Next()
    caption(g, y, text, tip)
    local s = W.Select(g, 170, opts, get(), set)
    s:ClearAllPoints(); s:SetPoint("TOPLEFT", 14 + LABEL, y); s:SetPoint("TOPRIGHT", -14, y)
    api.refresh[#api.refresh + 1] = function() s:SetValue(get()) end
    return s
  end
  local function slider(g, text, tip, lo, hi, fmt, get, set)
    local y = g:Next()
    caption(g, y, text, tip)
    local value = W.Label(g, "", "GameFontHighlight", "muted", "RIGHT")
    value:SetPoint("TOPRIGHT", -14, y - 5); value:SetWidth(56)
    local s = ns.UI_Plan.Slider(g, function(v) value:SetText(fmt:format(v)); set(v) end)
    s:SetPoint("TOPLEFT", 14 + LABEL, y - 2); s:SetPoint("TOPRIGHT", -78, y - 2)
    s:SetMinMaxValues(lo, hi)
    api.refresh[#api.refresh + 1] = function() s:SetValue(get()); value:SetText(fmt:format(get())) end
    return s
  end
  local function check(g, text, tip, get, set)
    local c = W.Checkbox(g, text, get(), set, tip)
    c:SetPoint("TOPLEFT", 10, g:Next())
    api.refresh[#api.refresh + 1] = function() c:SetValue(get()) end
    return c
  end

  local look = group(left, L.SET_LOOK, 5)
  api.look = select(look, L.SET_SKIN, L.SET_SKIN_TIP, options(Looks.LIST, "LOOK_"), Looks.Get, Looks.Set)
  api.accent = select(look, L.SET_ACCENT, L.SET_ACCENT_TIP, options(Looks.ACCENTS, "ACCENT_"), function() return S.accent end, Looks.SetAccent)
  api.scale = slider(look, L.SET_SCALE, nil, 60, 150, "%d%%", function() return math.floor((ns.db.window.scale or 1) * 100 + 0.5) end,
    function(v) api.newScale = v end)
  -- on release: resizing the window during the drag would move the slider away from the mouse
  api.scale:HookScript("OnMouseUp", function()
    if api.newScale then ns.UI.frame:SetWindowScale(api.newScale / 100); api.newScale = nil end
  end)
  api.guideScale = slider(look, L.SET_GUIDE_SCALE, nil, 60, 150, "%d%%", function() return math.floor(S.guideScale * 100 + 0.5) end,
    function(v) ns.UI_Guide:SetScale(v / 100) end)
  local y = look:Next()
  api.reload = W.GoldButton(look, L.SET_RELOAD, 110, 24, function() ReloadUI() end)
  api.reload:SetPoint("TOPRIGHT", -14, y)
  api.reloadText = W.Label(look, L.SET_RELOAD_TEXT, "GameFontHighlightSmall", "warn")
  api.reloadText:SetPoint("TOPLEFT", 14, y - 6); api.reloadText:SetPoint("RIGHT", api.reload, "LEFT", -10, 0)

  local general = group(left, L.SET_GENERAL, 3, look)
  api.minimap = check(general, L.SET_MINIMAP, L.SET_MINIMAP_TIP, function() return not ns.db.minimap.hide end,
    function(on) if ns.minimap then if on then ns.minimap:Show() else ns.minimap:Hide() end end end)
  api.debug = check(general, L.SET_TEST, L.SET_TEST_TIP, function() return S.debug end, function(on) S.debug = on; changed() end)
  api.reset = W.GoldButton(general, L.SET_RESET, 160, 24, function() ns.UI.frame:ResetPosition(); ns.UI_Guide:ResetPosition(); api.Refresh() end)
  api.reset:SetPoint("TOPLEFT", 14, general:Next())

  local guide = group(right, L.SET_GUIDE, 2)
  api.alpha = slider(guide, L.SET_ALPHA, nil, 20, 100, "%d%%", function() return math.floor(S.guideAlpha * 100 + 0.5) end,
    function(v) S.guideAlpha = v / 100; changed() end)
  api.reopen = check(guide, L.SET_REOPEN, L.SET_REOPEN_TIP, function() return S.reopen end, function(on) S.reopen = on end)

  local buying = group(right, L.SET_BUYING, 7, guide)
  local function replan() ns.Debounce("SettingsPlan", 0.4, function() ns.Planner.Dirty(); ns:Fire("PlanChanged") end) end
  api.mode = select(buying, L.SET_MODE, L.SET_MODE_TIP, options({ "rounds", "once" }, "MODE_"), function() return S.mode end,
    function(v) S.mode = v; replan(); api.Refresh() end)
  api.round = slider(buying, L.SET_ROUND, L.SET_ROUND_TIP, 10, 100, "%d", function() return S.round end, function(v) S.round = v; replan() end)
  api.margin = slider(buying, L.SET_MARGIN, L.SET_MARGIN_TIP, 60, 99, "%d%%", function() return S.margin end, function(v) S.margin = v; replan() end)
  api.vendor = select(buying, L.SET_VENDOR, L.SET_VENDOR_TIP, options({ "worth", "cheapest", "never" }, "VENDOR_"), function() return S.vendor end,
    function(v) S.vendor = v; replan(); api.Refresh() end)
  api.trip = slider(buying, L.SET_TRIP, L.SET_TRIP_TIP, 1, 50, "%dg", function() return S.trip end, function(v) S.trip = v; replan() end)
  api.maxOver = slider(buying, L.SET_OVER, L.SET_OVER_TIP, 0, 50, "%d%%", function() return S.maxOver end, function(v) S.maxOver = v end)
  api.timeCost = slider(buying, L.SET_TIME, L.SET_TIME_TIP, 1, 50, "%ds", function() return S.timeCost end, function(v) S.timeCost = v; replan() end)

  -- the row with the Reload button only takes room when it is needed
  local full = left.high
  local function layout(again)
    local spare = api.reload:IsShown() and 0 or ROW
    look:SetHeight(42 + 5 * ROW - spare); left.high = full - spare
    local w = math.floor((body:Room() - 14) / 2)
    if (page:GetWidth() or 0) <= 0 then return end
    left:ClearAllPoints(); left:SetPoint("TOPLEFT", 0, 0); left:SetSize(w, left.high)
    right:ClearAllPoints(); right:SetPoint("TOPLEFT", w + 14, 0); right:SetSize(w, right.high)
    if body:Fit(math.max(left.high, right.high)) and again ~= true then layout(true) end
  end
  page:SetScript("OnSizeChanged", layout)

  function api.Refresh()
    for _, fn in ipairs(api.refresh) do fn() end
    api.accent:SetEnabled(Looks.HasAccent()); api.accent:SetAlpha(Looks.HasAccent() and 1 or 0.45)
    local rounds = S.mode == "rounds"
    api.round:SetEnabled(rounds); api.round:SetAlpha(rounds and 1 or 0.45)
    api.margin:SetEnabled(not rounds); api.margin:SetAlpha(rounds and 0.45 or 1)
    api.trip:SetEnabled(S.vendor == "worth"); api.trip:SetAlpha(S.vendor == "worth" and 1 or 0.45)
    local need = Looks.NeedsReload() or ns.UI.testTab ~= (S.debug and true or false)
    api.reload:SetShown(need); api.reloadText:SetShown(need)
    layout()
  end
  api.OnShow = api.Refresh
  return api
end
