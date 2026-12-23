-- Looks and the Settings tab: the whole addon is loaded again for every look, all tabs and the guide are drawn.
local pass, fail = 0, 0
local function check(c, msg) if c then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. msg) end end
local mock
local function boot(settings, prepare)
  mock = dofile(MOCK_PATH); mock.install()
  _G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
  _G.UnitFactionGroup = function() return "Horde" end
  _G.UnitLevel = function() return 60 end
  _G.GetServerTime = function() return mock.now() end
  _G.IsPlayerSpell = function() return false end
  _G.GetProfessions = function() return 1, nil end
  _G.GetProfessionInfo = function() return "Tailoring", 1, 60, 75, 0, 0, 197 end
  _G.C_Item.GetItemCount = function() return 0 end
  _G.RAID_CLASS_COLORS = { SHAMAN = { r = 0, g = 0.44, b = 0.87 } }
  _G.UnitClass = function() return "Shaman", "SHAMAN" end
  _G.EllesmereUI = nil
  _G.reloads = 0; _G.ReloadUI = function() reloads = reloads + 1 end
  _G.BylundProfessionsDB = { version = 3, settings = settings }
  local make = CreateFrame
  _G.CreateFrame = function(kind, name, parent, template)
    local f = make(kind, name, parent, template)
    if template == "DefaultPanelTemplate" then
      f.TitleContainer = make("Frame", nil, f); f.TitleContainer.TitleText = f.TitleContainer:CreateFontString()
    end
    return f
  end
  if prepare then prepare() end
  local ns = {}
  for raw in io.lines(ADDON_DIR .. "/BylundProfessions.toc") do
    local line = raw:gsub("%s+$", "")
    if line ~= "" and not line:match("^#") then assert(loadfile(ADDON_DIR .. "/" .. line:gsub("\\", "/")))("BylundProfessions", ns) end
  end
  mock.fire("ADDON_LOADED", "BylundProfessions"); mock.fire("PLAYER_LOGIN")
  return ns
end
local function run(s) for _ = 1, math.ceil(s / 0.1) do mock.advance(0.1) end end
local function click(b) b:GetScript("OnClick")(b, "LeftButton") end
local function draw(ns, name)
  ns.UI:Show()
  ns.UI_Plan.view = "start"; ns.UI.tabs:Show("plan"); run(0.3); ns.UI_Plan.view = "plan"
  for _, key in ipairs({ "plan", "settings", "about" }) do ns.UI.tabs:Show(key); run(0.3) end
  ns.UI_Guide:Show(); run(0.3)
  check((ns.W.SkinErrors or 0) == 0, name .. ": skin error " .. tostring(ns.W.SkinLastError))
end

local EXPECT = { auto = "blizzard", blizzard = "blizzard", dark = "flat", midnight = "flat", slate = "flat" }
local frames = {}
for _, look in ipairs({ "auto", "blizzard", "journal", "profession", "dark", "midnight", "slate" }) do
  local ns = boot({ look = look })
  draw(ns, look)
  check(ns.W.SkinName() == EXPECT[look], look .. " wears " .. tostring(ns.W.SkinName()))
  check(not ns.Looks.NeedsReload(), look .. ": no reload needed at start")
  frames[look] = ns.W.Theme().frame[3]
  local a, b, c = ns.Looks.Track()
  local fill = ns.W.Theme().title
  check(math.max(a, b, c) <= 0.171 and math.max(fill[1], fill[2], fill[3]) > 0.5, look .. ": an empty skill bar is dark, a full one bright")
  if EXPECT[look] == "flat" then check(ns.W.Theme().frame[4] == 1, look .. ": the window is solid") end
  for _, k in ipairs(ns.Looks.LIST) do check(rawget(ns.L, "LOOK_" .. k), "name for " .. k) end
  for _, k in ipairs(ns.Looks.ACCENTS) do check(rawget(ns.L, "ACCENT_" .. k), "name for " .. k) end
  if look == "profession" then check(ns.W.ThemeKey() == ns.W.THEME_BY_SKILLLINE[ns.Planner.Prof()], "the profession's theme: " .. ns.W.ThemeKey()) end
end
check(frames.dark ~= frames.midnight and frames.dark ~= frames.slate, "flat looks differ")

-- an unknown setting and a missing template do not crash
draw(boot({ look = "gone" }), "unknown look")
draw(boot({ look = "blizzard" }, function() mock.failTemplates = { DefaultPanelTemplate = true } end), "no template")
-- EllesmereUI is only asked with "Match my UI"
for _, look in ipairs({ "auto", "dark" }) do
  local asked = 0
  boot({ look = look }, function() _G.EllesmereUI = { RegisterSkin = function() asked = asked + 1; return true end } end)
  check(asked == (look == "auto" and 1 or 0), look .. ": EllesmereUI asked " .. asked)
end

-- Settings
local ns = boot({ look = "dark" })
ns.UI:Show(); ns.UI.tabs:Show("settings"); run(0.3)
local S, api = ns.db.settings, ns.UI.tabs:Page("settings")
check(ns.UI.tabs.pages.test == nil, "no Test tab by default")
check(not api.reload:IsShown(), "no reload button at start")
local low = api.reload:GetParent():GetHeight()
local blue = ns.W.Theme().title[1]
ns.Looks.SetAccent("red"); run(0.3)
check(ns.W.Theme().title[1] == 1 and blue < 1 and not api.reload:IsShown(), "accent changes at once")
ns.Looks.SetAccent("class"); check(ns.W.Theme().title[3] == 0.87, "class colour")
local before = ns.W.Theme().frame[3]
ns.Looks.Set("midnight"); run(0.3)
check(ns.W.Theme().frame[3] ~= before and not api.reload:IsShown(), "same family: at once")
ns.Looks.Set("blizzard"); run(0.3)
check(api.reload:IsShown() and not api.accent:IsEnabled(), "another family: reload"); click(api.reload); check(reloads == 1, "reloads")
check(api.reload:GetParent():GetHeight() == low + 32, "room for the reload row only when it is shown: " .. low .. " " .. api.reload:GetParent():GetHeight())
ns.Looks.Set("dark"); run(0.3); check(not api.reload:IsShown(), "back again: no reload")
api.debug:SetChecked(true); click(api.debug); run(0.3)
check(S.debug and api.reload:IsShown(), "Test tab after a reload")
api.newScale = 120; api.scale:GetScript("OnMouseUp")(api.scale)
check(ns.db.window.scale == 1.2, "window size")
ns.UI_Guide:Show(); ns.UI_Guide:SetScale(1.3); check(S.guideScale == 1.3 and ns.db.guide.open, "guide size")
api.minimap:SetChecked(false); click(api.minimap); check(ns.db.minimap.hide, "minimap button off")
click(api.reset); check(ns.db.window.scale == 1, "reset")
S.maxOver = 25; check(math.abs(ns.Buy.MaxOver() - 1.25) < 1e-9, "price limit")
S.margin = 95; check(ns.Planner.Confidence() == 0.95 and ns.Planner.TimeCost() == 500, "margin and time")
ns.UI_Guide:Hide(); check(not ns.db.guide.open, "closing is remembered")

-- About and Settings fit in the smallest window: what is too high can be scrolled to
for _, key in ipairs({ "about", "settings" }) do
  ns.UI.tabs:Show(key); run(0.3)
  local p = ns.UI.tabs:Page(key)
  local host = p.body:GetParent():GetParent()
  local oldW, oldH = host:GetWidth(), host:GetHeight()
  -- the mock has no slider values: the same rules as in the game
  local bar, lo, hi, value = p.body.bar, 0, 0, 0
  function bar:SetMinMaxValues(l, h) lo, hi = l, h; self:SetValue(value) end
  function bar:SetValue(v) value = math.max(lo, math.min(hi, v)); self:GetScript("OnValueChanged")(self, value) end
  function bar:GetValue() return value end
  local scrolled = 0
  p.body:GetParent().SetVerticalScroll = function(_, v) scrolled = v end
  host:SetSize(700, 60); p.Refresh()
  check(p.body.over == math.ceil(p.body:GetHeight() - 60) and p.body.over > 0 and p.body.bar:IsShown(), key .. " scrolls when low: " .. tostring(p.body.over))
  local wheel = p.body:GetParent()
  for _ = 1, 50 do wheel:GetScript("OnMouseWheel")(wheel, -1) end
  check(p.body.bar:GetValue() == p.body.over and scrolled == p.body.over, key .. " stops at the end")
  host:SetSize(700, 2000); p.Refresh()
  check(p.body.over == 0 and scrolled == 0 and not p.body.bar:IsShown(), key .. " has no bar when it fits")
  check(p.body:Room() == 700 and p.body:GetWidth() == 700, key .. " uses the whole width when there is no bar: " .. p.body:GetWidth())
  host:SetSize(oldW, oldH)
end
local book = 0
for raw in io.lines(ADDON_DIR .. "/BylundProfessions.toc") do if raw:find("INV_Hammer_20", 1, true) then book = book + 1 end end
check(book == 1 and ns.ICON:find("INV_Hammer_20", 1, true), "the same icon in the addon list and in the game")

-- no other UI addon is named in what the player sees
local suiteName = io.open(ADDON_DIR .. "/Libs/BylundUI/SuiteSkin.lua"):read("*a"):match("_G%.(%u%l+)"):lower()
for k, v in pairs(ns.L) do
  if type(v) == "string" then check(not v:lower():find(suiteName, 1, true) and not v:lower():find("ellesmere"), "names a UI addon: " .. k) end
end
-- a key written twice in Locale.lua silently replaces the first text
local seenKey = {}
for line in io.lines(ADDON_DIR .. "/Locale.lua") do
  local key = line:match("^  ([%w_]+) = ")
  if key then check(not seenKey[key], "text defined twice: " .. key); seenKey[key] = true end
end
check(ns.L.G_COUNT:format(0, 40, "Runecloth") == "(0) of 40 Runecloth", "shopping line")
print(("looks: %d passed, %d failed"):format(pass, fail))
return fail == 0
