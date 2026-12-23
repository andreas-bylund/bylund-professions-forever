local ADDON, ns = ...
-- Bylund Professions: the cheapest way to a target skill in a profession: scan, plan, buy and follow the guide (PLAN.md).
-- Built on BylundUI (embedded under Libs\BylundUI, fills ns.W). ns.db = SavedVariables, ns:On/ns:Fire = event bus
-- (game events are passed on under their own name), all UI text in Locale.lua, game API through pcall.
local W = ns.W
local L = ns.L
ns.Print = W.Printer(ADDON, "7fd1ae")
ns.ICON = "Interface\\Icons\\INV_Hammer_20"

local function metaVersion()
  if C_AddOns and C_AddOns.GetAddOnMetadata then
    local ok, v = pcall(C_AddOns.GetAddOnMetadata, ADDON, "Version")
    if ok and type(v) == "string" and v ~= "" and v ~= "test" then return v end
  end
  return "?"
end
ns.VERSION = metaVersion()

function ns.Now()
  if GetServerTime then
    local ok, t = pcall(GetServerTime)
    if ok and type(t) == "number" and t > 0 then return math.floor(t) end
  end
  return math.floor(time())
end

-- Forever: a name is "First Surname" without a realm. Key = the whole name.
function ns.PlayerKey()
  local first, second = (UnitNameUnmodified or UnitName)("player")
  if second and second ~= "" then return first .. " " .. second end
  return first or "?"
end

local DB_NAME = ADDON .. "DB"
local DEFAULTS = {
  version = 3,
  window = { point = "CENTER", x = 0, y = 0, w = 860, h = 580, scale = 1 },
  tab = "plan",
  minimap = { hide = false, angle = 190 },
  -- look, accent: Looks.lua. maxOver: % over the plan that stops a purchase. margin: % certainty per craft step.
  -- mode: "rounds" = shopping for round skill points at a time, with a margin only where it is cheap / "once" = everything, with the margin.
  -- timeCost: silver that one craft counts as in the balanced route. debug: shows the Test tab.
  -- vendor: recipes sold by vendors, "worth" / "cheapest" / "never" (Catalog.lua). trip: gold a walk to a vendor counts as.
  settings = { debug = false, look = "auto", accent = "blue", guideScale = 1, guideAlpha = 0.94, reopen = false,
    maxOver = 10, mode = "rounds", round = 50, margin = 90, timeCost = 5, vendor = "worth", trip = 5 },
  test = { log = {} },             -- Probe.lua: the lines in the test window, the results and the chosen profession
  market = {},                     -- AH prices per faction, see Prices.lua
  chars = {},                      -- [name] = { plan, routes, mail, active }, see Planner.lua and Route.lua
  skillups = {},                   -- your own yellow and green crafts, see Skillup.lua
  guide = { x = -260, y = 60 },    -- where the guide box is; right/top once you have moved it
}

local function onError(err) ns.Print("|cffff4444" .. tostring(err) .. "|r") end
local bus = W.EventBus(onError)
function ns:On(name, fn) bus:On(name, fn) end
function ns:Fire(name, ...) bus:Fire(name, ...) end

local pending = {}
function ns.Debounce(key, delay, fn)
  if pending[key] then return end
  pending[key] = true
  if C_Timer and C_Timer.After then
    C_Timer.After(delay or 0.2, function() pending[key] = nil; fn() end)
  else
    pending[key] = nil; fn()
  end
end

local function InitDB()
  if ns.db then return end
  if type(_G[DB_NAME]) ~= "table" then _G[DB_NAME] = {} end
  local db = _G[DB_NAME]
  if (tonumber(db.version) or 0) < 2 then wipe(db) end   -- version 0.x from the beta had another format
  if db.version == 2 then                                 -- 2.0.x: prices without faction, a smaller window, only the Test tab
    db.scrolls, db.prices, db.window, db.tab, db.version = nil, nil, nil, nil, 3
  end
  W.CopyDefaults(db, DEFAULTS)
  db.addonVersion = ns.VERSION
  ns.db = db
  ns:Fire("Loaded")
end
ns.InitDB = InitDB

-- Unknown events throw an error on Forever, hence W.RegisterEvents (pcall).
ns.GAME_EVENTS = {
  "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
  "AUCTION_HOUSE_BROWSE_FAILURE", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED",
  "AUCTION_HOUSE_PURCHASE_COMPLETED", "AUCTION_HOUSE_SHOW_ERROR", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE",
  "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED", "PLAYER_LEVEL_UP",
  "COMMODITY_PRICE_UPDATED", "COMMODITY_PRICE_UNAVAILABLE", "COMMODITY_PURCHASE_SUCCEEDED", "COMMODITY_PURCHASE_FAILED",
  "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED", "BAG_UPDATE_DELAYED",
  "UPDATE_TRADESKILL_CAST_STOPPED", "ZONE_CHANGED_NEW_AREA", "TRAIT_CONFIG_UPDATED",
}
local f = CreateFrame("Frame")
ns.eventFrame = f
ns.failedEvents = W.RegisterEvents(f, { "ADDON_LOADED", "PLAYER_LOGIN" })
for _, e in ipairs(W.RegisterEvents(f, ns.GAME_EVENTS)) do table.insert(ns.failedEvents, e) end

f:SetScript("OnEvent", function(self, event, ...)
  if event == "ADDON_LOADED" then
    if ... == ADDON then InitDB(); ns.Looks.Prepare() end
    return
  elseif event == "PLAYER_LOGIN" then
    InitDB()
    ns.minimap = W.MinimapButton(ADDON, ns.ICON, ns.db.minimap, {
      onClick = function() ns.UI:Toggle() end,
      onRightClick = function() ns.UI_Guide:Toggle() end,
      tooltip = function(tt) ns.UI:FillTooltip(tt) end,
      hiddenMessage = L.MINIMAP_HIDDEN,
      print = ns.Print,
    })
    if ns.db.settings.reopen and ns.db.guide.open then C_Timer.After(1, function() if ns.Route.Active() then ns.UI_Guide:Show() end end) end
    ns:Fire("Login")
    return
  end
  if not ns.db then return end
  ns:Fire(event, ...)
end)

-- /bprof is the fallback; the window and the minimap button are the normal way.
W.Slash("BYLUNDPROFESSIONS", { "/bprof", "/bylundprofessions" }, function(cmd)
  if not ns.db then InitDB() end
  if cmd == "" then
    ns.UI:Toggle()
  elseif cmd == "guide" then
    ns.UI_Guide:Toggle()
  elseif cmd == "minimap" then
    if ns.minimap then ns.minimap:Toggle() end
  elseif cmd == "debug" then
    ns.db.settings.debug = not ns.db.settings.debug
    ns.Print("debug " .. (ns.db.settings.debug and "on" or "off"))
  else
    ns.Print(L.SLASH_HELP)
  end
end)
