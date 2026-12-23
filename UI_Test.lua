local ADDON, ns = ...
-- The Test tab: choice of profession, the buttons for Probe.lua and the list of results.
local W, L = ns.W, ns.L
local UI_Test = {}
ns.UI_Test = UI_Test

function UI_Test.Build(page)
  local intro = W.Label(page, L.TEST_INTRO, "GameFontHighlightSmall", "muted")
  intro:SetPoint("TOPLEFT", 2, 0); intro:SetPoint("TOPRIGHT", -2, 0)
  intro:SetWordWrap(true)

  local bar = CreateFrame("Frame", nil, page)
  bar:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -10); bar:SetPoint("TOPRIGHT", intro, "BOTTOMRIGHT", 0, -10)
  bar:SetHeight(24)
  local options = {}
  for id, p in pairs(ns.Professions) do if p.sub then options[#options + 1] = { value = id, label = p.n } end end
  table.sort(options, function(a, b) return a.label < b.label end)
  local prof = W.Cycle(bar, 130, options, ns.Probe.Prof(), ns.Probe.SetProf)
  prof:SetPoint("LEFT", 0, 0)
  local run = W.GoldButton(bar, L.RUN, 120, 22, function() ns.Probe.Run() end)
  run:SetPoint("LEFT", prof, "RIGHT", 8, 0)
  W.Tooltip(run, L.RUN, L.RUN_TIP)
  local buy = W.GoldButton(bar, L.BUY, 130, 22, function() ns.Probe.Buy() end)
  buy:SetPoint("LEFT", run, "RIGHT", 8, 0)
  W.Tooltip(buy, L.BUY, L.TEST_BUY_TIP)
  local check = W.GoldButton(bar, L.CHECK, 140, 22, function() ns.Probe.CheckData() end)
  check:SetPoint("LEFT", buy, "RIGHT", 8, 0)
  W.Tooltip(check, L.CHECK, L.CHECK_TIP)

  local out = W.Log(page)
  out:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -10)
  out:SetPoint("BOTTOMRIGHT", 0, 0)

  local api = { prof = prof, run = run, buy = buy, check = check, log = out }
  function api.Refresh()
    prof:SetValue(ns.Probe.Prof())
    prof:SetEnabled(not ns.Scan.Busy())
    run:SetEnabled(ns.Scan.AHOpen() and not ns.Scan.Busy())
    buy:SetEnabled(ns.Probe.CanBuy())
    out:Clear()
    local lines = ns.db.test.log
    if #lines == 0 then out:Add(L.LOG_EMPTY) end
    for _, l in ipairs(lines) do out:Add(l) end
  end
  api.OnShow = api.Refresh
  api.Refresh()
  return api
end
