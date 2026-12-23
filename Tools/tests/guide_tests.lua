-- Buying and the guide against a simulated game with bags, mailbox, gold, AH, vendor, trainer and luck in crafting.
-- The test does only what the guide says, with the guide's own buttons.
local mock = dofile(MOCK_PATH)
mock.install()
local pass, fail = 0, 0
local function check(c, msg) if c then pass = pass + 1 else fail = fail + 1; print("FAIL: " .. msg) end end
_G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
_G.GetServerTime = function() return mock.now() end
local clicked = false       -- PlaceBid, StartCommoditiesPurchase and others need a click
local function run(s) clicked = false; for _ = 1, math.ceil(s / 0.1) do mock.advance(0.1) end end
local function click(w) clicked = true; mock.click(w); clicked = false end
local function later(e, ...) local a = { ... }; C_Timer.After(0.1, function() mock.fire(e, unpack(a)) end) end

local PROF = 197
local W = { bag = {}, mail = {}, known = {}, skill = nil, cap = 75, gold = 1e9, spent = 0, side = "Horde", open = nil, up = 1, stock = {}, silent = false }
_G.UnitFactionGroup = function() return W.side end
_G.UnitLevel = function() return 60 end
_G.GetMoney = function() return W.gold end
_G.IsPlayerSpell = function(s) return W.known[s] == true end
_G.GetProfessions = function() if W.skill then return 1 end end
_G.GetProfessionInfo = function() return "X", 1, W.skill, W.cap, 0, 0, PROF end
_G.C_Item.GetItemCount = function(id) return W.bag[id] or 0 end
_G.C_Item.IsItemDataCachedByID = function() return true end
_G.C_Item.RequestLoadItemDataByID = function() end
_G.C_Container = { GetContainerNumFreeSlots = function() return 10 end }
local function add(id, n) W.bag[id] = (W.bag[id] or 0) + n end

local markup, results, quote, starts, bids = 1, {}, nil, 0, 0
local function price(id) return id % 97 + 3 end
local function left(id) return W.stock[id] or 100000 end
_G.C_AuctionHouse = {
  IsThrottledMessageSystemReady = function() return true end, HasFullBrowseResults = function() return true end,
  MakeItemKey = function(id) return { itemID = id } end, GetBrowseResults = function() return results end,
  SendBrowseQuery = function()
    results = {}
    for _, r in pairs(NS.Recipes) do
      if r.p == PROF and r.scroll then results[#results + 1] = { itemKey = { itemID = r.scroll }, minPrice = r.scroll % 900 + 100, totalQuantity = 2 } end
    end
    later("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  end,
  SearchForItemKeys = function(keys)
    results = {}
    for _, k in ipairs(keys) do results[#results + 1] = { itemKey = k, minPrice = price(k.itemID), totalQuantity = 100000 } end
    later("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  end,
  SendSearchQuery = function(key)
    if NS.Items[key.itemID].st then later("COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID) else later("ITEM_SEARCH_RESULTS_UPDATED", key) end
  end,
  GetNumCommoditySearchResults = function(id) return left(id) > 0 and 1 or 0 end,
  GetCommoditySearchResultInfo = function(id) return { unitPrice = price(id), quantity = left(id) } end,
  GetNumItemSearchResults = function(key) return left(key.itemID) > 0 and 2 or 0 end,
  GetItemSearchResultInfo = function(key, i)
    return { auctionID = key.itemID * 10 + i, buyoutAmount = (NS.Items[key.itemID].st and price(key.itemID) or key.itemID % 900 + 100) + (i == 1 and 50 or 0), quantity = 20 }
  end,
  StartCommoditiesPurchase = function(id, n)
    assert(clicked, "needs a click"); starts = starts + 1
    if W.silent then return end
    if n > left(id) then later("COMMODITY_PRICE_UNAVAILABLE") return end
    quote = { id, n, math.floor(price(id) * markup * n) }
    later("COMMODITY_PRICE_UPDATED", quote[3] / n, quote[3])
  end,
  CancelCommoditiesPurchase = function() quote = nil end,
  ConfirmCommoditiesPurchase = function(id, n)
    assert(clicked and quote and quote[1] == id and quote[2] == n, "confirm must match the quote")
    W.gold = W.gold - quote[3]; W.mail[id] = (W.mail[id] or 0) + n; quote = nil
    if not W.silent then later("COMMODITY_PURCHASE_SUCCEEDED") end
  end,
  PlaceBid = function(id, amount)
    assert(clicked, "needs a click"); bids = bids + 1
    W.gold = W.gold - amount
    local item = math.floor(id / 10)
    W.mail[item] = (W.mail[item] or 0) + 1
    later("AUCTION_HOUSE_PURCHASE_COMPLETED", id)
  end,
}
-- the vendor sells all vendor goods and vendor recipes
local goods
_G.GetMerchantNumItems = function() return #goods end
_G.GetMerchantItemID = function(i) return goods[i] end
_G.GetMerchantItemMaxStack = function() return 20 end
_G.C_MerchantFrame = { GetItemInfo = function(i) return { price = NS.Items[goods[i]].b or 1, stackCount = 1, numAvailable = -1 } end }
_G.BuyMerchantItem = function(i, n) assert(clicked and n <= 20); W.gold = W.gold - n * NS.Items[goods[i]].b; add(goods[i], n) end
-- crafting: the random numbers are portable (LCG)
local seed = 7
local function rnd() seed = (seed * 16807) % 2147483647; return seed / 2147483647 end
local craftClicks, crafts, opened = 0, 0, nil
_G.C_TradeSkillUI = {
  IsTradeSkillReady = function() return opened ~= nil end, GetBaseProfessionInfo = function() return { professionID = opened } end,
  OpenTradeSkill = function(p) assert(clicked); opened = p; later("TRADE_SKILL_SHOW") end,
  GetRecipeRequirements = function() return { { name = "Anvil", met = true } } end, GetRemainingRecasts = function() return 0 end,
  OpenRecipe = function(s) W.shown = s end,
  CraftRecipe = function(spell, n)
    assert(clicked and opened == NS.Recipes[spell].p, "profession window"); assert(W.known[spell], "not learned " .. spell)
    craftClicks = craftClicks + 1
    local r = NS.Recipes[spell]
    for _ = 1, n do
      for i = 1, #r.r, 2 do
        assert((W.bag[r.r[i]] or 0) >= r.r[i + 1], "the button offered more than the bags hold")
        W.bag[r.r[i]] = W.bag[r.r[i]] - r.r[i + 1]
      end
      if r.out then add(r.out, r.q or 1) end
      crafts = crafts + 1
      if W.skill < W.cap and rnd() < NS.Model.Chance(r, W.skill) * W.up then W.skill = math.min(W.cap, W.skill + (r.su or 1)) end
    end
    later("SKILL_LINES_CHANGED"); later("BAG_UPDATE_DELAYED")
  end,
}
_G.CreateVector2D = function(x, y) return { x = x, y = y } end
_G.C_Map = { GetBestMapForUnit = function() return 1454 end, GetPlayerMapPosition = function() return { x = 0.5, y = 0.5 } end,
  GetWorldPosFromMapPos = function(m, p) return 1, { x = m * 10 + p.x, y = p.y } end, GetMapInfo = function(m) return { name = "Zone " .. m } end,
  SetUserWaypoint = function(p) W.pin = p end }
_G.UiMapPoint = { CreateFromCoordinates = function(m, x, y) return { m, x, y } end }
_G.C_SuperTrack = { SetSuperTrackedUserWaypoint = function() end }

local ns = {}
_G.NS = ns
for raw in io.lines(ADDON_DIR .. "/BylundProfessions.toc") do
  local line = raw:gsub("%s+$", "")
  if line ~= "" and not line:match("^#") then assert(loadfile(ADDON_DIR .. "/" .. line:gsub("\\", "/")))("BylundProfessions", ns) end
end
mock.fire("ADDON_LOADED", "BylundProfessions"); mock.fire("PLAYER_LOGIN")
goods = {}
for id, it in pairs(ns.Items) do if it.v then goods[#goods + 1] = id end end
for _, r in pairs(ns.Recipes) do if r.sold and r.scroll then goods[#goods + 1] = r.scroll end end
table.sort(goods)
local L, R, G, B = ns.L, ns.Route, ns.UI_Guide, ns.Buy
local function plan() return ns.UI.tabs:Page("plan") end
local function goTo(place)
  if W.open == place then return end
  if W.open then mock.fire(({ ah = "AUCTION_HOUSE_CLOSED", vendor = "MERCHANT_CLOSED", mail = "MAIL_CLOSED" })[W.open]) end
  W.open = place
  if place then mock.fire(({ ah = "AUCTION_HOUSE_SHOW", vendor = "MERCHANT_SHOW", mail = "MAIL_SHOW" })[place]) end
  run(0.5)
end
local function emptyMail()
  goTo("mail")
  for id, n in pairs(W.mail) do add(id, n) end
  W.mail = {}
  mock.fire("BAG_UPDATE_DELAYED"); run(0.5)
end

-- a click on a step in the list of the guide box
local function stepTo(i)
  for _, b in ipairs(G.frame.rows) do
    if b:IsShown() and b.index == i then
      check(b.tipText:find(i == R.Current(R.Active()) and L.G_STEP_NOW or L.G_STEP_GO, 1, true), "the step says that it can be clicked")
      click(b); run(0.3); return
    end
  end
  check(false, "step " .. i .. " is not in the list")
end

-- follows the guide to the end. Returns the number of rounds.
local function follow(prof, trace)
  local seenStep
  local r = R.Active()
  local seen
  for n = 1, 4000 do
    run(0.3)
    local i, st = R.Current(r)
    if not st then return n end
    local v = ns.Guide.View(r)
    if trace and i ~= seen then seen = i; print(("%2d %s | %s"):format(i, v.title, v.lines[1] and v.lines[1].text or "")) end
    if ns.UI.frame and ns.UI.frame:IsShown() and i ~= seenStep then
      seenStep = i
      local p = ns.UI.tabs:Page("plan")
      if ns.UI_Plan.view == "plan" and ns.Planner.Prof() == prof then
        p.Refresh()
        local run = p.run
        assert(p.runPage:IsShown() and run.card.title:GetText() == v.title, "window and guide differ: " .. tostring(run.card.title:GetText()) .. " / " .. v.title)
        assert((run.card:GetHeight() or 0) < 260, "the card is too high at " .. v.title .. ": " .. run.card:GetHeight())
        for _, l in ipairs(run.card.lines) do assert(not l:IsShown() or l.text:GetText() ~= "", "empty line") end
        if v.button and not run.buying then assert(run.buy:IsShown() and run.buy:GetText() == v.button.text, "same button") end
        W.windowSteps = (W.windowSteps or 0) + 1
      end
    end
    local b = G.frame.card.button
    local shortage = (st.k == "craft" or st.k == "sub") and v.buy
    if st.k == "start" then W.skill, W.cap = 1, 75; mock.fire("SKILL_LINES_CHANGED")
      for id, x in pairs(ns.Recipes) do if x.p == prof and x.auto and x.need <= 1 then W.known[id] = true end end
    elseif st.k == "train" then
      for _, l in ipairs(st.learn) do
        if l.spell then assert(ns.Recipes[l.spell].need <= W.skill, "sent to the trainer too early"); W.known[l.spell] = true
        else assert(R.Rank(prof, l.rank).skill <= W.skill, "rank too early"); W.cap = math.max(W.cap, l.rank) end
      end
      mock.fire("NEW_RECIPE_LEARNED")
    elseif st.k == "book" or st.k == "quest" then W.cap = st.rank; mock.fire("SKILL_LINES_CHANGED")
    elseif st.k == "use" then
      local s = ns.Recipes[st.spell]
      if (W.bag[s.scroll] or 0) == 0 then print("no scroll", s.n) return nil end
      assert(s.need <= W.skill, "recipe used too early: " .. s.n)
      W.bag[s.scroll] = W.bag[s.scroll] - 1; W.known[st.spell] = true; mock.fire("NEW_RECIPE_LEARNED")
    elseif st.k == "mail" then emptyMail()
    elseif st.k == "vendor" or st.k == "getrecipe" then goTo("vendor"); click(b); mock.fire("BAG_UPDATE_DELAYED")
    elseif st.k == "buy" then goTo("ah"); run(0.5); click(b); run(0.6); click(b); run(0.6)
    elseif shortage then
      W.shortages = (W.shortages or 0) + 1
      if #B.Left(prof, "ah") > 0 then goTo("ah"); click(b); run(0.6); click(b); run(0.6) else goTo("vendor"); click(b); mock.fire("BAG_UPDATE_DELAYED") end
    elseif v.button then click(b)
    elseif next(W.mail) then emptyMail()
    else print("stuck at", i, st.k, v.title); for _, l in ipairs(v.lines) do print("   " .. l.text) end return nil end
  end
  print("never finished")
end

-- ---------------------------------------------------------------- Tailoring from unlearned
ns.UI:Show(); run(0.3)
local cards = plan().start.cards
check(ns.UI_Plan.view == "start" and plan().startPage:IsShown() and not plan().planPage:IsShown() and #cards == 8, "opens on the start page")
for _, c in ipairs(cards) do check(c.title:GetText() == ns.Professions[c.prof].n and c.sub:GetText() ~= "", "card " .. c.prof .. " " .. tostring(c.title:GetText()) .. " " .. tostring(c.sub:GetText())) end
for _, c in ipairs(cards) do if c.prof == PROF then click(c) break end end
run(0.5)
check(ns.UI_Plan.view == "plan" and ns.Planner.Prof() == PROF and plan().planPage:IsShown() and not plan().startPage:IsShown(), "a card opens the profession")
check(not plan().guide:IsShown() and not plan().buy:IsShown(), "no route: no guide or buy button")
G:Show(); check(G.frame.card.lines[1].text:GetText() == L.G_NONE, "the guide says how to start"); G:Hide()
goTo("ah"); click(plan().scan); run(40)
local res = ns.Planner.Compute()
check(res.state == "ok" and res.plan.reached == 300, "route ready")
check(plan().guide:IsShown() and plan().buy:IsEnabled() and plan().buy:GetText():find("^Buy "), "buttons shown: " .. plan().buy:GetText())

-- one click asks, the next one pays
local g0 = W.gold
click(plan().buy); run(0.5)
local r = R.Get(PROF)
check(r and W.gold == g0 and B.Pending().phase == "ready", "first click only asks for the price and starts the route")
check(plan().buy:GetText():find("^Pay ") and plan().cancel:IsShown(), "the price is on the button")
click(plan().cancel); run(0.5)
check(W.gold == g0 and not B.Pending() and plan().buy:GetText():find("^Buy "), "cancel buys nothing")
click(plan().buy); run(0.3); B.Pending().at = ns.Scan.Clock(); click(plan().buy)
check(W.gold == g0, "a double click does not pay"); run(26)
check(not B.Pending() and W.gold == g0 and B.Status() == L.BUY_EXPIRED, "an old price is dropped")
-- a click on a material row
local mat
for _, e in ipairs(r.shop) do if e.src == "ah" and not e.recipe and ns.Items[e.item].st then mat = e break end end
check(mat, "a stackable material on the list")
markup = 1.5; clicked = true; B.Click(PROF, mat); run(0.5)
check(not B.Pending() and W.gold == g0 and B.Status():find("over the plan", 1, true), "50 % dearer is stopped: " .. tostring(B.Status()))
clicked = true; B.Click(PROF, mat); run(0.5)
check(B.Pending() and B.Pending().phase == "ready", "the second try accepts the new price"); B.Cancel()
markup, mat.accept = 1, nil
W.stock[mat.item] = 3; clicked = true; B.Click(PROF, mat); run(1)
check(B.Status():find("Only 3", 1, true), "fewer for sale is said: " .. tostring(B.Status()))
clicked = true; B.Click(PROF, mat); run(0.8); clicked = true; B.Click(PROF, mat); run(0.5)
check(R.Mail(mat.item) == 3 and R.Remaining(mat) == mat.qty - 3, "a part of the row can be bought")
W.stock[mat.item] = 0; clicked = true; B.Click(PROF, mat); run(1)
check(B.Status():find("not for sale", 1, true) and B.Button(PROF):find(ns.Items[mat.item].n, 1, true) == nil, "sold out: goes on with the next")
W.stock = {}; W.gold = 0; goTo(nil); goTo("ah")
clicked = true; B.Click(PROF, mat); run(0.5); check(not B.Pending() and B.Status():find("You need", 1, true), "not enough gold"); W.gold = g0
W.silent = true; clicked = true; B.Click(PROF, mat); run(11); check(not B.Pending() and B.Status() == L.BUY_NO_ANSWER, "no answer"); W.silent = false
clicked = true; B.Click(PROF, mat); run(0.8); W.silent = true; clicked = true; B.Click(PROF, mat); run(16)
check(B.Status():find("mailbox", 1, true), "a payment without an answer is not called failed")
W.silent = false; mock.fire("COMMODITY_PURCHASE_SUCCEEDED"); run(0.3)
check(R.Remaining(mat) == 0, "a late answer still counts")
do
  local e
  for _, x in ipairs(B.Left(PROF, "ah")) do if not x.recipe then e = x break end end
  clicked = true; B.Click(PROF, e); run(0.8)
  local total = B.Pending().total
  quote[3] = total + 1; mock.fire("COMMODITY_PRICE_UPDATED", 0, total + 1); run(0.1)
  check(B.Pending().total == total + 1 and B.Button(PROF):find(ns.Money(total + 1), 1, true), "a new price before you pay is shown")
  mock.fire("COMMODITY_PRICE_UPDATED", 0, total * 3); run(0.1)
  check(not B.Pending() and B.Status():find("over the plan", 1, true), "and stopped when it is far over the plan")
  e.accept = nil
  clicked = true; B.Click(PROF, e); run(0.8); W.silent = true; clicked = true; B.Click(PROF, e); goTo(nil)
  W.silent = false; mock.fire("COMMODITY_PURCHASE_SUCCEEDED"); run(0.3); goTo("ah")
  check(R.Remaining(e) == 0 and R.Mail(e.item) == e.qty, "a purchase counts even if you closed the Auction House before the answer")
end
check(ns.Scan.Run() == false and plan().runPage:IsShown() and not plan().planPage:IsShown(), "a started route has its own page")
do
  local run2 = plan().run
  check(run2.title:GetText() == "Tailoring 1 to 300" and run2.card.title:GetText() == "Learn Tailoring", "the page shows the current step: " .. run2.title:GetText())
  local parts = ns.UI_Run.Parts(r)
  check(#parts > 1 and parts[1].from == 1 and parts[#parts].to == 300, "the skill bar covers the route")
  for i = 2, #parts do check(parts[i].from == parts[i - 1].to, "no gaps in the skill bar") end
  local left, ready = 0, #r.stock
  for _, e in ipairs(r.shop) do if R.Remaining(e) > 0 then left = left + 1 else ready = ready + 1 end end
  check(#run2.shop.entries == left and ready > 0 and run2.foldShop.text:GetText() == ready .. " ready, show", "only what is left to buy")
  click(run2.foldShop); check(#run2.shop.entries == left + ready, "the rest on a click"); click(run2.foldShop)
  check(#run2.steps.entries == #r.steps - 1 and not run2.foldSteps:IsShown(), "the next steps, nothing is done yet")
end

click(plan().guide); run(0.3)
check(G:IsShown() and G.frame.card.title:GetText() == "Learn Tailoring", "guide opens on the first step: " .. G.frame.card.title:GetText())
local vw = ns.Guide.View(r)
check(vw.npc and vw.npc.zone:find("Zone") and G.frame.card.map:IsShown(), "shows where the trainer is")
click(G.frame.card.map); check(W.pin and W.pin[1] == vw.npc.map, "map pin")
-- jump and go back
stepTo(2); check(R.Current(r) == 2, "a click on the next step goes on")
stepTo(1); check(R.Current(r) == 1, "a click on the step before goes back")
goTo(nil)
local n = follow(PROF, true)
check(n and W.skill >= 300, "following the guide reaches 300: " .. tostring(W.skill))
print(("%d rounds, %d craft clicks, %d crafts (plan %d), %d shortages, paid %s (plan %s)"):format(n or -1, craftClicks, crafts, r.crafts, W.shortages or 0, ns.Money(g0 - W.gold), ns.Money(r.pay)))
run(0.3); check(G.frame.card.title:GetText() == L.G_FINISHED, "says finished")
G:Hide(); check(not G:IsShown(), "closes")

-- ---------------------------------------------------------------- bad luck: the materials run out
for _, case in ipairs({ { 197, 0.55 }, { 171, 1 }, { 164, 0.8 }, { 202, 1 }, { 165, 1 }, { 185, 1 }, { 129, 1 } }) do
  goTo(nil)
  PROF, W.up, W.skill, W.cap, W.known, W.bag, W.mail, W.shortages, opened, crafts = case[1], case[2], nil, 75, {}, {}, {}, 0, nil, 0
  for _, id in ipairs({ PROF }) do if R.Get(id) then R.Drop(id) end end
  ns.db.chars[ns.PlayerKey()].mail = {}
  ns.UI:Show(); ns.Planner.SetProf(PROF); goTo("ah"); run(0.3); click(plan().scan); run(60)
  click(plan().guide); run(0.3)
  local ok = R.Active() and R.Active().prof == PROF and follow(PROF)
  check(ok and W.skill >= R.Get(PROF).reached, ("%s, luck %.2f: reached %s of %s"):format(ns.Professions[PROF].n, W.up, tostring(W.skill), tostring(R.Get(PROF) and R.Get(PROF).reached)))
  print(("%s: skill %d, %d crafts (plan %d), %d steps, %d trips for more"):format(ns.Professions[PROF].n, W.skill or 0, crafts, R.Get(PROF).crafts, #R.Get(PROF).steps, W.shortages))
end

-- enchanting: a recipe without an item is shown in the profession window instead of crafted
PROF, W.skill, W.cap, W.known = 333, 290, 300, {}
for id, x in pairs(ns.Recipes) do if x.p == 333 then W.known[id] = true end end
ns.Planner.SetProf(333); goTo("ah"); run(0.3); click(plan().scan); run(60)
local e = R.Start(333)
check(e, "enchanting route")
if e then
  for i, st in ipairs(e.steps) do if st.k == "craft" and not ns.Recipes[st.spell].out then
    R.Goto(e, i)
    local rec = ns.Recipes[st.spell].r
    for k = 1, #rec, 2 do add(rec[k], 100) end
    opened = 333
    local v = ns.Guide.View(e)
    v.button.click(); check(W.shown == st.spell and v.button.text:find("^Show"), "enchant is shown, not cast")
    break
  end end
end
R.Drop(333)

-- ---------------------------------------------------------------- Working Overtime and the log
local S = ns.Skillup
check(S.Rank() == nil and S.Bonus() == 0, "no Legacy tree: no bonus")
PROF, W.up, W.skill, W.cap, W.known, W.bag, W.mail, opened = 171, 1, 200, 300, {}, {}, {}, nil
ns.db.chars[ns.PlayerKey()].mail = {}
R.Drop(171); ns.Planner.SetProf(171); goTo("ah"); run(0.3); click(plan().scan); run(60)
local plain = ns.Planner.Compute().plan
local rank = 5
_G.C_Traits = { GetConfigIDByTreeID = function(t) return t == 1187 and 7 end, GetNodeInfo = function(c, n) return c == 7 and n == 110290 and { activeRank = rank } end }
mock.fire("TRAIT_CONFIG_UPDATED"); run(2)
local better = ns.Planner.Compute().plan
check(S.Bonus() == 0.2 and better.crafts < plain.crafts and better.pay < plain.pay, ("perk counted: %d -> %d crafts"):format(plain.crafts, better.crafts))
local someone
for id, x in pairs(ns.Recipes) do if x.p == 171 and x.y and x.y < 200 and x.x > 210 then someone = id break end end
ns.db.skillups = {}
for i = 1, 4 do S.OnCast(someone); if i % 2 == 0 then W.skill = W.skill + 1 end; run(0.5) end
run(3)
check(ns.db.skillups[5].n == 4 and ns.db.skillups[5].got == 2 and ns.db.skillups[5].plain < ns.db.skillups[5].rel, "own crafts are logged")
W.skill = 200; mock.fire("SKILL_LINES_CHANGED"); run(2)

-- ---------------------------------------------------------------- Syndicator: materials on other characters
ns.UI.tabs:Show("plan"); run(0.3)
local function altsRow() for _, e in ipairs((plan().Options())) do if e.text == ns.L.ALTS then return e end end end
check(not altsRow(), "no Syndicator: the option is off")
local alone = ns.Planner.Compute()
local mat, matQty
for _, e in ipairs(alone.shop) do if e.src == "ah" and not e.recipe and e.qty >= 10 then mat, matQty = e.item, e.qty break end end
local altBags = { ["Bylund Alt"] = { [mat] = matQty * 3 }, ["Bylund Pve"] = { [mat] = 500 }, Testchar = { [mat] = 0 } }
_G.Syndicator = { API = { IsReady = function() return true end, GetCurrentCharacter = function() return "Testchar-PvP" end,
  GetCharacter = function() return { details = { character = "Testchar", realmNormalized = "PvP" } } end,
  GetInventoryInfoByItemID = function(id, _, faction)
    assert(faction == true, "same faction only")
    local out = { characters = {}, guilds = { { guild = "G", bank = 999 } }, warband = { 0 } }
    for name, bags in pairs(altBags) do
      if bags[id] then out.characters[#out.characters + 1] = { character = name, realmNormalized = name == "Bylund Pve" and "Normal" or "PvP", bags = bags[id], bank = 0, mail = 0, equipped = 7, auctions = 9 } end
    end
    return out
  end } }
plan().OnShow()
check(altsRow() and not altsRow().checked and ns.Stash.Count(mat) == 0, "off until you tick it")
altsRow().onClick(); run(0.5); check(altsRow().checked, "ticked")
check(ns.Stash.Count(mat) == matQty * 3, "counts the alt, not the other ruleset, the guild, auctions or worn items")
local with = ns.Planner.Compute()
local still
for _, e in ipairs(with.shop) do if e.item == mat then still = true end end
local have
for _, e in ipairs(with.stock) do if e.item == mat then have = e end end
check(not still and with.plan.pay < alone.plan.pay and have and have.alts == have.qty and have.who[1][1] == "Bylund Alt", "less to buy, and says who has it")
R.Start(171); run(0.3); local ra = R.Get(171)
check(ra.steps[1].k == "fetch" and R.Current(ra) == 1, "the guide starts with fetching")
local fv = ns.Guide.View(ra)
check(fv.lines[2].text:find("Bylund Alt", 1, true), "fetch line: " .. fv.lines[2].text)
-- fetched: the step is ticked off
for _, x in ipairs(ra.stock) do if x.alts > 0 then add(x.item, x.alts); altBags["Bylund Alt"][x.item] = altBags["Bylund Alt"][x.item] - x.alts end end
mock.fire("BAG_UPDATE_DELAYED"); run(0.5)
check(ra.steps[1].done, "ticked off when the items arrive")
-- skipped: bought instead
R.Drop(171); W.bag = {}; altBags["Bylund Alt"][mat] = matQty * 3; mock.fire("BAG_UPDATE_DELAYED"); ns.Planner.Dirty(); run(0.5)
R.Start(171); ra = R.Get(171)
check(ra.steps[1].k == "fetch", "fetch again"); G:Show(); stepTo(2); run(0.2)
local e2 = R.Find(171, mat)
check(e2 and R.Remaining(e2) > 0 and not ns.Stash.On(), "skipping the fetch puts it on the shopping list")
goTo(nil)
W.known = {}
check(follow(171) and W.skill >= ra.reached, "and the route still finishes at " .. W.skill)
_G.Syndicator.API.GetInventoryInfoByItemID = function() error("broken") end
ns.Stash.Set(true); check(ns.Stash.Count(mat) == 0, "an error in Syndicator is no error here"); ns.Stash.Set(false)

-- ---------------------------------------------------------------- the mailbox: (taken) of total
do
  PROF, W.skill, W.cap, W.known, W.bag, W.mail = 171, 200, 300, {}, {}, {}
  R.Drop(171); ns.db.chars[ns.PlayerKey()].mail = {}; ns.Planner.Dirty(); goTo(nil); R.Start(171)
  local rm = R.Get(171)
  local x
  for _, e in ipairs(rm.shop) do if e.src == "ah" and not e.recipe and e.qty >= 10 then x = e break end end
  local own = W.bag[x.item] or 0
  R.Bought(x.item, 10, own)
  for i, st in ipairs(rm.steps) do st.done = nil; if st.k == "mail" then R.Goto(rm, 1); for n = 1, i - 1 do rm.steps[n].done = true end end end
  local function text() return ns.Guide.View(rm).lines[1] end
  local nm = ns.Items[x.item].n
  check(text().text == "(0) of 10 " .. nm and not text().done, "mail: " .. text().text)
  goTo("mail"); add(x.item, 4); mock.fire("BAG_UPDATE_DELAYED"); run(0.5)
  check(text().text == "(4) of 10 " .. nm, "a part is taken: " .. text().text)
  add(x.item, 6); mock.fire("BAG_UPDATE_DELAYED"); run(0.5)
  check(R.Mail(x.item) == 0 and R.Taken(x.item) == 10, "all taken")
  R.Bought(x.item, 2, W.bag[x.item]); check(R.Taken(x.item) == 0 and R.Mail(x.item) == 2, "a new delivery starts from 0")
  ns.db.chars[ns.PlayerKey()].mail = {}; goTo(nil)
end

-- ---------------------------------------------------------------- a recipe with 20 copies listed is one recipe
do
  local rr, e
  for _, p in ipairs({ 171, 197, 165, 164, 202 }) do
    PROF, W.skill, W.cap, W.known, W.bag, W.mail, W.gold = p, 200, 300, {}, {}, {}, 1e8
    R.Drop(p); ns.db.chars[ns.PlayerKey()].mail = {}; ns.Planner.Dirty(); goTo(nil); goTo("ah"); R.Start(p); rr = R.Get(p)
    for _, x in ipairs(rr and rr.shop or {}) do if x.src == "ah" and x.recipe then e = x break end end
    if e then break end
  end
  check(e, "a route with a recipe from the AH")
  clicked = true; B.Click(PROF, e); run(0.6)
  if not B.Pending() then clicked = true; B.Click(PROF, e); run(0.6) end
  if B.Pending() and B.Pending().phase ~= "ready" then run(1) end
  check(B.Pending() and B.Pending().qty == 1, "one is bought, not the 20 that are listed")
  check(not B.Status():find("x20", 1, true) and not B.Status():find("x1 ", 1, true), "no count: " .. B.Status())
  local text, _, _, short = B.Button(PROF)
  check(short and #short < 24 and #short < #text, "short button in the guide: " .. tostring(short))
  clicked = true; B.Click(PROF, e); run(0.6)
  check(R.Mail(e.item) == 1 and R.Remaining(e) == 0, "one in the mail")
  local m = ns.db.chars[ns.PlayerKey()]
  m.mail[e.item] = 20; m.taken[e.item] = nil; R.Update(); check(R.Mail(e.item) == 1, "an old note of 20 becomes 1")
  m.mail[e.item] = 19; m.taken[e.item] = 1; R.Update(); check(R.Mail(e.item) == 0, "and 0 when it is collected")
  m.mail, m.taken = {}, {}; R.Drop(PROF); goTo(nil)
end

-- ---------------------------------------------------------------- the time left while crafting
do
  local queued, from = 0, nil
  local T, old = C_TradeSkillUI, C_TradeSkillUI.GetRemainingRecasts
  T.GetRemainingRecasts = function() return queued end
  _G.UnitCastingInfo = function() if from then return "x", "x", 1, from * 1000, (from + 3) * 1000, true, "id", false, 1 end end
  check(ns.Guide.Casting() == nil, "not crafting")
  queued, from = 11, GetTime(); run(1)
  local left, secs = ns.Guide.Casting()
  check(left == 12 and math.abs(secs - 35) < 0.11, ("12 left, %.1f s"):format(secs))
  queued, from = 0, GetTime(); left, secs = ns.Guide.Casting(); check(left == 1 and secs == 3, "the last craft counts")
  queued, from = 5, nil; left, secs = ns.Guide.Casting(); check(left == 5 and secs == 15, "between two crafts")
  check(ns.Guide.Clock(35.2) == "0:36" and ns.Guide.Clock(725) == "12:05" and ns.Guide.Clock(3725) == "1:02:05", "clock")
  T.GetRemainingRecasts, _G.UnitCastingInfo = old, nil
end

-- ---------------------------------------------------------------- recipes from vendors
do
  local C = ns.Catalog
  local far, city
  for id, x in pairs(ns.Recipes) do
    if x.sold and x.scroll and x.v and not x.fee and not x.bop and not x.vfac and not x.spec and not x.fac and ns.Items[x.scroll] and ns.Items[x.scroll].b then
      if C.InCity(x.v, "H") then city = x else far = x end
    end
  end
  local price = ns.Items[far.scroll].b
  local function fee(x, mode, ah) return C.Fee(x, { faction = "H", known = function() return false end, scrollPrice = function() return ah end, vendor = mode and { mode = mode, trip = 50000 } }) end
  local f1, s1, t1 = fee(far, "worth", price + 40000); check(s1 == "ah" and f1 == price + 40000 and t1 == 0, "the AH beats a trip")
  local f2, s2, t2 = fee(far, "worth", price + 60000); check(s2 == "vendor" and f2 == price + 50000 and t2 == 50000, "unless the trip saves more")
  check(select(2, fee(far, "cheapest", price + 1)) == "vendor", "cheapest: the vendor")
  check(select(2, fee(far, "never", price + 60000)) == "ah" and fee(far, "never") == nil, "never: AH or nothing")
  if city then local fc, sc, tc = fee(city, "worth"); check(sc == "vendor" and tc == 0, "a city is no trip") else check(false, "no city recipe in the data") end
  R.Drop(171)
  local st, n = ns.db.settings, {}
  for _, mode in ipairs({ "cheapest", "worth", "never" }) do
    st.vendor = mode; ns.Planner.Dirty()
    for _, prof in ipairs({ 171, 165, 197, 185 }) do
      local p, k = ns.Planner.Route(prof, 300, {vendor = nil}), 0
      local sum = 0
      for _, x in ipairs(p.steps) do if x.kind == "learn" then sum = sum + x.cost; if x.recipe.src == "vendor" then k = k + 1 end end end
      check(math.abs(sum - p.feeCost) < 1, "the trip is never shown as a cost")
      n[mode] = (n[mode] or 0) + k
      if mode == "never" then check(k == 0, "never: no vendor recipe") end
    end
  end
  print(("vendor recipes in four routes: cheapest %d, worth %d, never %d"):format(n.cheapest, n.worth, n.never))
  check(n.worth <= n.cheapest, "fewer trips")
  st.vendor = "worth"; ns.Planner.Dirty()
end

check((W.windowSteps or 0) > 20, "the window followed the guide: " .. tostring(W.windowSteps))

-- About
ns.UI.tabs:Show("about"); run(0.3)
local about = ns.UI.tabs:Page("about")
check(about.texts[2]:GetText():find("2154 recipes", 1, true) and about.texts[3]:GetText():find("rank 5 of 5, 20%", 1, true), "about tab: " .. about.texts[3]:GetText())
print(about.texts[1]:GetText() .. "\n" .. about.texts[3]:GetText())
ns.UI.tabs:Show("plan")
PROF, W.skill = 333, 290; ns.Planner.SetProf(333); goTo("ah"); R.Start(333)
-- New plan: everything goes back to the start
ns.Planner.State().targets[333] = 295; ns.Planner.State().fewer = true
ns.Planner.State().blocked[333] = { [next(ns.Recipes)] = true }
ns.UI.tabs:Show("plan"); G:Show(); run(0.3); click(plan().new); run(0.3)
local st = ns.Planner.State()
check(not R.Get(333) and not G:IsShown() and not st.fewer and not st.targets[333] and not st.blocked[333], "New plan resets the choices")
check(ns.UI_Plan.view == "start" and plan().startPage:IsShown(), "New plan goes to the start page")
for _, c in ipairs(plan().start.cards) do if c.prof == 333 then click(c) break end end
run(0.3)
check(not plan().sum:IsShown() and not plan().route:IsVisible() and not plan().new:IsVisible() and not plan().buy:IsShown()
  and plan().empty:GetText() == ns.L.EMPTY_FRESH and plan().status:GetText() == ns.L.PLAN_FRESH, "New plan empties the tab")
check(ns.Prices.Scan(333) and plan().guide:GetText() == "Show plan" and R.Start(333) == nil, "prices are kept, nothing starts")
ns.Planner.SetTarget(296); run(0.3); check(not plan().sum:IsShown(), "still empty while choosing")
click(plan().guide); run(0.3)
check(plan().sum:IsShown() and plan().guide:GetText() == "Start guide" and not R.Get(333), "Show plan shows the proposal")
click(plan().guide); run(0.3); check(R.Get(333) and R.Get(333).target == 296, "and it can be started")
click(plan().back); run(0.3)
for _, c in ipairs(plan().start.cards) do if c.prof == 333 then check(c.sub:GetText():find("Route started: step", 1, true), "the card shows the route: " .. c.sub:GetText()); click(c) break end end
run(0.3); check(R.Get(333) and plan().runPage:IsShown(), "going back keeps the route")
-- new plan
R.Drop(333); run(0.3); check(not R.Get(333) and plan().planPage:IsShown() and plan().scan:IsEnabled(), "new plan unlocks")
check(#ns.failedEvents == 0, "events registered")
for _, l in ipairs(mock.prints) do if l:find("ff4444", 1, true) then check(false, "error printed: " .. l) end end
print(("guide: %d passed, %d failed"):format(pass, fail))
return fail == 0
