local ADDON, ns = ...
-- The Plan tab while you plan: profession, target, scan, what it costs, the route and the shopping list. Calculates
-- nothing itself, everything comes from Planner.
-- UI_Plan.view: "start" = the profession cards (UI_Start.lua), "plan" = the chosen profession. A started route is shown by
-- UI_Run.lua instead. api.buy, .cancel, .guide, .new and .back are the buttons of the page that is shown.
local W, L = ns.W, ns.L
local UI_Plan = {}
ns.UI_Plan = UI_Plan

local ROW = 40

-- Slider in BylundUI style: a thin track, the filled part in the theme's title colour. onDrag(value) only when the user drags.
local function Slider(parent, onDrag)
  local s = CreateFrame("Slider", nil, parent)
  s:SetHeight(20)
  s:SetOrientation("HORIZONTAL")
  s:SetValueStep(1)
  s:SetObeyStepOnDrag(true)
  s:EnableMouse(true)
  s.track = s:CreateTexture(nil, "BACKGROUND")
  s.track:SetHeight(4)
  s.track:SetPoint("LEFT", 0, 0); s.track:SetPoint("RIGHT", 0, 0)
  s:SetThumbTexture(W.WHITE)
  s.thumb = s:GetThumbTexture()
  s.fill = s:CreateTexture(nil, "ARTWORK")
  s.fill:SetHeight(4)
  s.fill:SetPoint("LEFT", s.track, "LEFT", 0, 0)
  if s.thumb then
    s.thumb:SetSize(8, 16)
    s.fill:SetPoint("RIGHT", s.thumb, "CENTER", 0, 0)
  end
  function s:Restyle()
    local t = W.Theme()
    self.track:SetColorTexture(t.rowEdge[1], t.rowEdge[2], t.rowEdge[3], 0.9)
    self.fill:SetColorTexture(t.title[1], t.title[2], t.title[3], 0.9)
    if self.thumb then self.thumb:SetColorTexture(t.title[1], t.title[2], t.title[3], 1) end
  end
  s:Restyle()
  W.Register(s, "restyle")
  s:SetScript("OnValueChanged", function(_, v, user) if user then onDrag(math.floor(v + 0.5)) end end)
  return s
end

UI_Plan.Slider = Slider

local function spellIcon(spell)
  if C_Spell and C_Spell.GetSpellTexture then
    local ok, t = pcall(C_Spell.GetSpellTexture, spell)
    if ok and t then return t end
  end
  return ns.ICON
end
UI_Plan.SpellIcon = spellIcon
local function compact(c) return W.FormatMoney(c, true) end

-- ---------------------------------------------------------------- the rows
-- a step of the route -> heading, sub line, badge, role of the sub line
function UI_Plan.StepText(st, res)
  if st.kind == "start" then
    return L.STEP_START:format(res.name), L.STEP_START_SUB, ""
  elseif st.kind == "rank" then
    local how = (st.rank.quest and L.BY_QUEST) or (st.rank.book and L.BY_BOOK) or L.BY_TRAINER
    return L.STEP_RANK:format(st.rank.name, res.name), how .. (st.rank.level > 0 and L.NEEDS_LEVEL:format(st.rank.level) or ""),
      st.cost > 0 and compact(st.cost) or ""
  elseif st.kind == "learn" then
    local how = L["SRC_" .. (st.recipe.src or "trainer")]
    local npc = st.recipe.src == "vendor" and ns.Guide.FindNpc({ ns.Recipes[st.recipe.id].v })
    return L.STEP_LEARN:format(st.recipe.name), npc and L.SRC_PLACE:format(how, npc.name, npc.zone) or how, st.cost > 0 and compact(st.cost) or ""
  elseif st.kind == "sub" then
    return L.STEP_SUB:format(st.recipe.name, st.crafts), L.STEP_SUB_SUB, ""
  end
  return L.STEP_CRAFT:format(st.recipe.name, st.crafts), L.STEP_CRAFT_SUB:format(st.from, st.to), ("%d-%d"):format(st.from, st.to)
end

local function fillStep(row, st, res)
  local title, sub, badge = UI_Plan.StepText(st, res)
  row.title:SetText(title); row.sub:SetText(sub)
  W.Color(row.title, (st.kind == "craft" and "text") or "title")
  row:SetBadge(badge, "text")
  local rec = st.recipe
  if rec then
    row.icon:SetTexture(rec.out and W.ItemIcon(rec.out) or spellIcon(rec.id))
    if rec.out then row.tipItem = rec.out else row.tipSpell = rec.id end
  else
    row.icon:SetTexture(st.rank and spellIcon(st.rank.spell) or ns.ICON)
  end
end

local function fillShop(row, e)
  if e.more then                                     -- the rounds after this one
    row.icon:SetTexture(ns.ICON); row:SetSelected(false); row:SetBadge("", "text")
    row.title:SetText(e.more == 1 and L.ROUND_MORE_ONE or L.ROUND_MORE:format(e.more)); W.Color(row.title, "dim")
    row.sub:SetText(L.RUN_NEXT_LIST:format(e.at)); W.Color(row.sub, "muted")
    return
  end
  if e.have then                                     -- what you already have
    local n = ns.Items[e.item] and ns.Items[e.item].n or W.ItemName(e.item)
    row.icon:SetTexture(W.ItemIcon(e.item)); row.tipItem = e.item
    row:SetSelected(false)
    row.title:SetText(L.SHOP_ROW:format(n, e.qty)); W.Color(row.title, "dim")
    local parts = {}
    for i, w in ipairs(e.who) do parts[i] = L.HAVE_ALT:format(w[1], w[2]) end
    if e.own > 0 then parts[#parts + 1] = L.HAVE_OWN:format(e.own) end
    row.sub:SetText(table.concat(parts, ", ")); W.Color(row.sub, e.alts > 0 and "text" or "muted")
    row:SetBadge(L.HAVE, "good")
    return
  end
  local left = ns.Route.Remaining(e)
  local it = ns.Items[e.item]
  local name = it and it.n or W.ItemName(e.item)
  row.icon:SetTexture(W.ItemIcon(e.item))
  row.tipItem = e.item
  row.title:SetText(e.recipe and name or L.SHOP_ROW:format(name, left > 0 and left or e.qty))
  W.Color(row.title, "text")
  local sub, role = e.src == "vendor" and L.SHOP_VENDOR or L.SHOP_AH, "muted"
  if not e.recipe then sub = sub .. L.SHOP_EACH:format(ns.Money(e.cost / math.max(1, e.qty))) end
  if e.short then sub, role = L.SHOP_SHORT:format(math.max(0, e.qty - e.short), e.qty), "warn"
  elseif e.rough then sub = sub .. L.SHOP_ROUGH end
  local mail = ns.Route.Mail(e.item)
  local c = ns.Buy.Pending()
  row:SetSelected(c ~= nil and c.item == e.item)
  if left <= 0 then
    sub, role = mail > 0 and L.SHOP_MAIL:format(mail) or L.SHOP_GOT, "good"
    W.Color(row.title, "dim")
  end
  row.sub:SetText(sub); W.Color(row.sub, role)
  row:SetBadge(left > 0 and compact(e.cost * left / math.max(1, e.qty)) or "", "text")
end
UI_Plan.FillShop = fillShop

-- ---------------------------------------------------------------- the status line: the most important thing first
function UI_Plan.Status(res)
  local S, P = ns.Scan, ns.Planner
  if S.Progress() then return S.Progress(), "title" end
  local bought, brole = ns.Buy.Status()
  if bought then return bought, brole end
  if res.err then return L.PLAN_ERROR:format(res.err), "bad" end
  if S.Failed() then return S.Failed(), "warn" end
  if res.state == "done" then return L.PLAN_DONE:format(res.name, res.skill), "good" end
  if res.state == "noscan" then return S.AHOpen() and L.PLAN_NOSCAN_AH or L.PLAN_NOSCAN, "text" end
  if res.state == "fresh" then return L.PLAN_FRESH, "text" end
  local plan = res.plan
  if plan.stopped then
    local why
    if plan.stopped == "level" then why = L.STOPS_LEVEL:format(plan.stoppedRank.level, plan.stoppedRank.name)
    elseif plan.stopped == "recipes" and ns.db.settings.vendor == "never" then why = L.STOPS_VENDOR
    elseif #P.Blocked(res.prof) > 0 and plan.stopped == "recipes" then why = L.STOPS_BLOCKED
    else why = L["STOP_" .. plan.stopped] end
    return L.PLAN_STOPS:format(plan.stoppedAt, why), "warn"
  end
  if res.state == "lowscan" then return L.PLAN_LOWSCAN:format(res.scan.from), "warn" end
  if res.scan.noRecipes then return L.PLAN_NORECIPES, "warn" end
  if ns.Now() - res.scan.at > P.OLD then return L.PLAN_OLD:format(W.Ago(res.scan.at, ns.Now())), "warn" end
  if res.rough > 0 then return L.PLAN_ROUGH:format(res.rough), "muted" end
  return L.PLAN_AGE:format(W.Ago(res.scan.at, ns.Now())), "muted"
end

function UI_Plan.Build(host)
  local P = ns.Planner
  local api = {}
  local page, startPage = CreateFrame("Frame", nil, host), CreateFrame("Frame", nil, host)
  local runPage = CreateFrame("Frame", nil, host)
  page:SetAllPoints(); startPage:SetAllPoints(); runPage:SetAllPoints()
  local function toStart() UI_Plan.view = "start"; api.Refresh() end
  local start = ns.UI_Start.Build(startPage, function(id) UI_Plan.view = "plan"; P.SetProf(id); api.Refresh() end)

  -- row 1: profession, target, scan
  local bar = CreateFrame("Frame", nil, page)
  bar:SetPoint("TOPLEFT", 0, 0); bar:SetPoint("TOPRIGHT", 0, 0); bar:SetHeight(26)
  local back = W.GoldButton(bar, L.ALL_PROFS, 100, 24, toStart)
  back:SetPoint("LEFT", 0, 0)
  W.Tooltip(back, L.ALL_PROFS, L.ALL_PROFS_TIP)
  local prof = W.Select(bar, 160, {}, nil, function(id) P.SetProf(id) end)
  prof:SetPoint("LEFT", back, "RIGHT", 8, 0)
  local goal = W.Label(bar, L.GOAL, "GameFontHighlight", "muted")
  goal:SetPoint("LEFT", prof, "RIGHT", 14, 0)
  local scan = W.GoldButton(bar, L.SCAN, 110, 24, function() P.Show(P.Prof()); ns.Scan.Run() end)
  scan:SetPoint("RIGHT", 0, 0)
  W.Tooltip(scan, L.SCAN, function() return ns.Scan.AHOpen() and L.SCAN_TIP or L.SCAN_TIP_CLOSED end)
  if scan.SetMotionScriptsWhileDisabled then scan:SetMotionScriptsWhileDisabled(true) end
  local box = W.NumberBox(bar, 44, nil, function(v) if v ~= P.Target(P.Prof()) then P.SetTarget(v) end end)
  box:SetPoint("RIGHT", scan, "LEFT", -14, 0)
  local dragging
  local slider = Slider(bar, function(v)
    box:SetValue(v)
    dragging = v
    page.stale(true)
  end)
  -- the route is worked out when you let go: doing it during the drag makes the slider stutter
  local function drop() local t = dragging; dragging = nil; page.stale(false); if t then P.SetTarget(t) end end
  slider:HookScript("OnMouseUp", drop); slider:HookScript("OnHide", drop)
  slider:SetPoint("LEFT", goal, "RIGHT", 10, 0)
  slider:SetPoint("RIGHT", box, "LEFT", -14, 0)

  -- row 2: status and choices
  local opts = CreateFrame("Frame", nil, page)
  opts:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6); opts:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, -6); opts:SetHeight(24)
  -- the menu under Options; how many choices differ from the standard
  function api.Options()
    local id, S = P.Prof(), ns.db.settings
    local list = { { header = true, text = L.OPT_ROUTE } }
    local function add(e) list[#list + 1] = e end
    if ns.Stash.Available() then add({ text = L.ALTS, checked = ns.Stash.On(), onClick = function() ns.Stash.Set(not ns.Stash.On()) end })
    else add({ header = true, text = L.ALTS_NONE }) end
    add({ separator = true }); add({ header = true, text = L.SET_MODE })
    for _, k in ipairs({ "rounds", "once" }) do
      add({ text = L["MODE_" .. k], checked = S.mode == k, onClick = function() S.mode = k; P.Dirty(); ns:Fire("PlanChanged") end })
    end
    add({ separator = true }); add({ header = true, text = L.SET_VENDOR })
    for _, k in ipairs({ "worth", "cheapest", "never" }) do
      add({ text = L["VENDOR_" .. k], checked = S.vendor == k, onClick = function() S.vendor = k; P.Dirty(); ns:Fire("PlanChanged") end })
    end
    local out = P.Blocked(id)
    if #out > 0 then
      add({ separator = true }); add({ header = true, text = L.BLOCKED_HEAD })
      for _, b in ipairs(out) do add({ text = b.name, onClick = function() P.Block(id, b.id, false) end }) end
      add({ text = L.BLOCKED_ALL, onClick = function() P.UnblockAll(id) end })
    end
    return list, (ns.Stash.Available() and ns.Stash.On() and 1 or 0) + (S.vendor ~= "worth" and 1 or 0) + (S.mode ~= "rounds" and 1 or 0) + (#out > 0 and 1 or 0)
  end
  local options = W.GoldButton(opts, L.OPTIONS, 110, 22, nil)
  options:SetPoint("RIGHT", 0, 0)
  options:SetScript("OnClick", function(self)
    if W.IsPopupShown() then W.ClosePopup() return end
    W.ShowPopup(self, (api.Options()), 240)
  end)
  W.Tooltip(options, L.OPTIONS, function()
    return table.concat({ L.ALTS .. ": " .. (ns.Stash.Available() and L.ALTS_TIP or L.ALTS_TIP_NONE), L.SET_MODE .. ": " .. L.SET_MODE_TIP, L.SET_VENDOR .. ": " .. L.SET_VENDOR_TIP }, "\n\n")
  end, "ANCHOR_LEFT")
  local status = W.Label(opts, "", "GameFontHighlight", "muted")
  status:SetPoint("LEFT", 2, 0); status:SetPoint("RIGHT", options, "LEFT", -10, 0)
  status:SetWordWrap(false)
  local hover = CreateFrame("Frame", nil, opts)      -- the whole text when the line is too narrow
  hover:SetPoint("TOPLEFT", 0, 0); hover:SetPoint("BOTTOMRIGHT", options, "BOTTOMLEFT", -10, 0)
  W.Tooltip(hover, nil, function() return status:GetText() end, "ANCHOR_BOTTOMLEFT")

  -- the three routes: price on the right, work below the name. A click chooses.
  local styles, CARD_H = {}, 46
  for i, k in ipairs(P.STYLES) do
    local c = W.ListRow(page, CARD_H)
    c.icon:SetTexture("Interface\\Icons\\" .. ({ cheapest = "INV_Misc_Coin_01", balanced = "INV_Misc_PocketWatch_01", fastest = "Ability_Rogue_Sprint" })[k])
    c.title:SetText(L["STYLE_" .. k])
    c.badge:SetWidth(84); c.badge:ClearAllPoints(); c.badge:SetPoint("RIGHT", -10, 8)      -- the line below may use the whole width
    c.title:ClearAllPoints(); c.title:SetPoint("LEFT", c.icon, "RIGHT", 9, 8); c.title:SetPoint("RIGHT", c, "RIGHT", -98, 8)
    c.sub:ClearAllPoints(); c.sub:SetPoint("LEFT", c.icon, "RIGHT", 9, -8); c.sub:SetPoint("RIGHT", c, "RIGHT", -8, -8)
    c:SetScript("OnClick", function() if ns.Scan.Progress() == nil then P.SetStyle(k) end end)
    W.Tooltip(c, L["STYLE_" .. k], function() return L["STYLE_" .. k .. "_TIP"] .. "\n\n" .. L.STYLE_PRICE end, "ANCHOR_BOTTOMLEFT")
    styles[i], c.style = c, k
  end

  -- the sum explains the price of the chosen one
  local sum = W.Panel(page, "row", 10, 2)
  sum:SetPoint("TOPLEFT", opts, "BOTTOMLEFT", 0, -CARD_H - 12); sum:SetPoint("TOPRIGHT", opts, "BOTTOMRIGHT", 0, -CARD_H - 12); sum:SetHeight(28)
  sum.line = W.Label(sum, "", "GameFontHighlight", "text")
  sum.line:SetPoint("LEFT", 14, 0); sum.line:SetPoint("RIGHT", -14, 0); sum.line:SetWordWrap(false)
  local detail = ""
  W.Tooltip(sum, L.NET, function()
    local b = ns.Skillup.Bonus()
    return table.concat({ detail, L.NET_TIP, L.PAY .. ": " .. L.PAY_TIP, L.BACK .. ": " .. L.BACK_TIP,
      L.CRAFTS .. ": " .. L.CRAFTS_TIP .. (b > 0 and " " .. L.CRAFTS_TIP_WO:format(math.floor(b * 100 + 0.5)) or "") }, "\n\n")
  end, "ANCHOR_BOTTOMLEFT")

  -- the lists
  local left = CreateFrame("Frame", nil, page)
  local right = CreateFrame("Frame", nil, page)
  left:SetPoint("TOPLEFT", sum, "BOTTOMLEFT", 0, -10); left:SetPoint("BOTTOMLEFT", 0, 46)
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", 14, 0); right:SetPoint("BOTTOMRIGHT", 0, 46)
  -- the bottom row: the guide on the left, buying on the right
  local function toggleGuide()
    local id = P.Prof()
    if P.Compute().state == "fresh" then P.Show(id) return end
    local r, G = ns.Route.Get(id), ns.UI_Guide
    if r and G:IsShown() and ns.Route.Active() == r then G:Hide() return end
    if not r and not ns.Route.Start(id) then return end
    ns.Route.SetActive(id)
    G:Show()
  end
  local guide = W.GoldButton(page, L.START_GUIDE, 130, 28, toggleGuide)
  guide:SetPoint("BOTTOMLEFT", 0, 4)
  W.Tooltip(guide, function()
    if P.Compute().state == "fresh" then return L.SHOW_PLAN, L.SHOW_PLAN_TIP end
    return L.START_GUIDE, L.START_GUIDE_TIP
  end)
  local function newPlan()
    local id = P.Prof()
    ns.Buy.Cancel()
    if ns.Route.Active() == ns.Route.Get(id) then ns.UI_Guide:Hide() end
    UI_Plan.view = "start"
    P.Reset(id)
    api.Refresh()
  end
  local run = ns.UI_Run.Build(runPage, { back = toStart, guide = toggleGuide, new = newPlan })
  local buyClick
  local buy = W.GoldButton(page, "", 200, 28, function() if buyClick then buyClick() end end)
  if buy.text and buy.text.SetPoint then
    buy.text:ClearAllPoints(); buy.text:SetPoint("LEFT", 8, 0); buy.text:SetPoint("RIGHT", -8, 0); buy.text:SetWordWrap(false)
  end
  W.Tooltip(buy, function() return buy:GetText(), L.BUY_TIP end)
  local function column(parent, title)
    local h = W.Heading(parent, title)
    h:SetPoint("TOPLEFT", 0, 0)
    parent.headLine = h.line            -- the width is set in layout()
    local note = W.Label(parent, "", "GameFontHighlightSmall", "muted", "RIGHT")
    note:SetPoint("TOPRIGHT", 0, -2)
    return h, note
  end
  local _, routeNote = column(left, L.ROUTE)
  routeNote:SetText(L.ROUTE_HINT)
  local shopHead, shopNote = column(right, L.SHOP)
  local shopHint = W.Label(right, L.SHOP_HINT, "GameFontHighlightSmall", "muted")
  shopHint:SetPoint("LEFT", shopHead, "RIGHT", 10, 0)
  local route = W.VirtualList(left, ROW, { onClick = function(st, row, button)
    if button ~= "RightButton" or not st.recipe then return end
    local id, spell = P.Prof(), st.recipe.id
    W.ShowPopup(row, { { header = true, text = st.recipe.name },
      { text = L.BLOCK, onClick = function() P.Block(id, spell, true) end } }, 240)
  end })
  route:SetPoint("TOPLEFT", 0, -22); route:SetPoint("BOTTOMRIGHT", 0, -4)
  local shop = W.VirtualList(right, ROW, { onClick = function(e, _, button)
    if button == "LeftButton" and not e.have and not e.more and not ns.Buy.AtMerchant() then ns.Buy.Click(P.Prof(), e) end
  end })
  shop:SetPoint("TOPLEFT", 0, -22); shop:SetPoint("BOTTOMRIGHT", 0, -4)
  local empty = W.Label(page, "", "GameFontHighlight", "muted", "CENTER")
  empty:SetPoint("TOPLEFT", sum, "BOTTOMLEFT", 40, -60); empty:SetPoint("TOPRIGHT", sum, "BOTTOMRIGHT", -40, -60)
  empty:SetWordWrap(true)

  -- while the goal is being moved the figures are for the old goal: faded
  function page.stale(on) for _, x in ipairs({ sum, left, right, styles[1], styles[2], styles[3] }) do x:SetAlpha(on and 0.4 or 1) end end

  local function layout()
    local w = page:GetWidth() or 0
    if w <= 0 then return end
    local cw = math.floor((w - 16) / 3)
    for i, c in ipairs(styles) do
      c:ClearAllPoints(); c:SetPoint("TOPLEFT", opts, "BOTTOMLEFT", (i - 1) * (cw + 8), -6); c:SetSize(cw, CARD_H)
    end
    local lw = math.floor((w - 14) * 0.54)
    left:SetWidth(lw)
    local bw = w - 14 - lw
    buy:ClearAllPoints(); buy:SetPoint("BOTTOMLEFT", lw + 14, 4); buy:SetWidth(bw)
    left.headLine:SetWidth(lw); right.headLine:SetWidth(w - 14 - lw)
  end
  page:SetScript("OnSizeChanged", layout)

  local shownFor
  function api.Refresh()
    if not UI_Plan.view then UI_Plan.view = ns.Route.Get(P.Prof()) and "plan" or "start" end
    local running = UI_Plan.view == "plan" and ns.Route.Get(P.Prof()) ~= nil
    startPage:SetShown(UI_Plan.view == "start"); runPage:SetShown(running)
    page:SetShown(UI_Plan.view == "plan" and not running)
    local on = running and run or { buy = buy, guide = guide, back = back }
    api.buy, api.cancel, api.guide, api.new, api.back = on.buy, run.cancel, on.guide, run.new, on.back
    if UI_Plan.view == "start" then start.Refresh() return end
    if running then run.Refresh(P.Prof()) return end
    local res = P.Compute()
    local busy = ns.Scan.Progress() ~= nil or ns.Probe.Running()
    layout()
    prof.options = {}
    for i, p in ipairs(ns.Live.Professions()) do
      prof.options[i] = { value = p.id, label = p.skill and L.PROF_SKILL:format(p.name, p.skill) or p.name }
    end
    prof:SetValue(res.prof)
    prof:SetEnabled(not busy); back:SetEnabled(not busy)
    if not dragging then
      slider:SetMinMaxValues(math.min(P.MAX - 1, res.skill), P.MAX)
      slider:SetValue(res.target)
      if not (box.HasFocus and box:HasFocus()) then box:SetValue(res.target) end
    end
    scan:SetEnabled(ns.Scan.AHOpen() and not ns.Scan.Busy() and res.state ~= "done")
    scan:SetText(busy and L.SCANNING or L.SCAN)
    local _, chosen = api.Options()
    options:SetText(chosen > 0 and L.OPTIONS_N:format(chosen) or L.OPTIONS)
    local text, role = UI_Plan.Status(res)
    status:SetText(text); W.Color(status, role)

    -- without prices the figures would be guesses: show nothing at all
    local plan = (res.state == "ok" or res.state == "lowscan") and res.plan or nil
    local any = plan and #plan.steps > 0 or false
    local fresh = res.state == "fresh"
    guide:SetShown(any or fresh); buy:SetShown(any)
    guide:SetText(fresh and L.SHOW_PLAN or L.START_GUIDE)
    guide:SetEnabled(not busy)
    sum:SetShown(any); left:SetShown(any); right:SetShown(any)
    empty:SetText(any and "" or (res.state == "noscan" and L.EMPTY_NOSCAN:format(res.name)) or (res.state == "done" and "") or (fresh and L.EMPTY_FRESH) or L.EMPTY_NOROUTE)
    for _, c in ipairs(styles) do c:SetShown(any) end
    if not any then return end
    P.Compare(res)
    for _, c in ipairs(styles) do
      local x, on = res.alts and res.alts[c.style] or c.style == res.style and plan or nil, c.style == res.style
      local trips = x and P.Trips(x)
      c:SetSelected(on); W.Color(c.title, on and "title" or "text")
      c.sub:SetText(x and (trips == 1 and L.STYLE_SUB_ONE or L.STYLE_SUB):format(x.crafts, trips) or L.STYLE_WAIT); W.Color(c.sub, "muted")
      c:SetBadge(x and ns.Money(x.net) or "", on and "title" or "text")
    end
    local text2, enabled, click = ns.Buy.Button(res.prof)
    buy:SetText(text2); buy:SetEnabled(enabled and not busy); buyClick = click
    local nb, b = #P.Blocked(res.prof), ns.Skillup.Bonus()
    routeNote:SetText(nb > 0 and L.BLOCKED:format(nb) or L.ROUTE_HINT)
    sum.line:SetText(L.SUM_LINE:format(ns.Money(plan.pay), ns.Money(plan.back), plan.crafts))
    detail = L.DETAIL:format(ns.Money(plan.matCost), ns.Money(plan.feeCost), ns.Money(plan.rankCost))
      .. (b > 0 and L.DETAIL_WO:format(math.floor(b * 100 + 0.5)) or "")
    if shownFor ~= res.prof then route.offset, shop.offset, shownFor = 0, 0, res.prof end
    local rows, total = {}, 0
    for _, e in ipairs(res.shop) do rows[#rows + 1] = e; total = total + e.cost end
    local rounds = plan.rounds
    if rounds and #rounds > 1 then rows[#rows + 1] = { more = #rounds - 1, at = rounds[2].from } end
    for _, e in ipairs(res.stock or {}) do rows[#rows + 1] = e end
    shop:Render(rows, fillShop)
    shopNote:SetText(rounds and #rounds > 1 and L.SHOP_ROUND:format(1, #rounds, ns.Money(total))
      or (rounds and L.SHOP_SUM or L.SHOP_TOTAL):format(ns.Money(total)))
    local steps = {}
    if not res.learned then steps[1] = { kind = "start" } end
    for _, st in ipairs(plan.steps) do steps[#steps + 1] = st end
    route:Render(steps, function(row, st) row:SetSelected(false); fillStep(row, st, res) end)
  end
  function api.OnShow() P.Dirty(); ns.Route.Update(); api.Refresh() end
  api.prof, api.box, api.slider, api.scan, api.options = prof, box, slider, scan, options
  api.start, api.startPage, api.planPage, api.runPage, api.run = start, startPage, page, runPage, run
  api.route, api.shop, api.sum, api.status, api.empty, api.shopNote = route, shop, sum, status, empty, shopNote
  api.styles = styles
  return api
end
