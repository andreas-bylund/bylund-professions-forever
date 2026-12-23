local ADDON, ns = ...
-- Buy: purchases from the shopping list. Two clicks per row: the first gets the server's price, the second pays it.
--   material (commodity): StartCommoditiesPurchase -> COMMODITY_PRICE_UPDATED -> ConfirmCommoditiesPurchase
--   recipes and other things sold one by one: find the cheapest auction -> PlaceBid at the buyout price
--   at a vendor: everything on the list that the vendor sells, one click, the price is on the button
--   selling: what the route has made (Route.Sellable), one click, the sum is on the button
-- If it costs more than 10 % (db.settings.maxOver) over the plan the purchase stops; the next click accepts the new price.
local L = ns.L
local Scan, Prices, Live, Route = ns.Scan, ns.Prices, ns.Live, ns.Route
local Buy = {}
ns.Buy = Buy

local QUOTE_TIMEOUT, QUOTE_LIFE, PAY_TIMEOUT = 10, 25, 15
local DOUBLE = 0.4             -- s; a double click must not become a payment
function Buy.MaxOver() return 1 + ns.db.settings.maxOver / 100 end
local cur                      -- { prof, e, item, qty, phase = "quote"/"ready"/"paying", total, at, auction, before }
local message, role = nil, nil
local soldOut, kinds = {}, {}  -- [item] = nothing for sale right now / "item" or "commodity" according to the server
local fewer = {}               -- [item] = how many there were when the server just refused the quantity; good for one attempt
local merchant = false
local unsure                   -- a paid purchase that got no answer in time; the answer may come later

local function name(item) return ns.Items[item] and ns.Items[item].n or ns.W.ItemName(item) end
local function amount(item, n) return n == 1 and name(item) or L.SHOP_ROW:format(name(item), n) end
local function say(text, r) message, role = text, r or "text"; ns:Fire("BuyChanged") end
function Buy.Status() return message, role end
function Buy.Pending() return cur end
function Buy.AtMerchant() return merchant end

local function gold()
  local ok, m = pcall(GetMoney)
  return ok and type(m) == "number" and m or math.huge
end
local function stop(text, r)
  if cur and not cur.auction and cur.phase ~= "paying" then pcall(C_AuctionHouse.CancelCommoditiesPurchase) end
  cur = nil
  say(text, r)
end
function Buy.Cancel() if cur and cur.phase ~= "paying" then stop(L.BUY_CANCELLED, "muted") end end

-- a timeout that only counts if the purchase is still in the same phase
local function expire(c, phase, secs, text)
  C_Timer.After(secs, function() if cur == c and c.phase == phase then stop(text, "warn") end end)
end

local function isCommodity(item)
  if kinds[item] then return kinds[item] == "commodity" end
  return ns.Items[item] and (ns.Items[item].st or 1) > 1
end

-- the rows left to buy on the AH, recipes first
function Buy.Left(prof, src)
  local list = {}
  for _, e in ipairs(Route.Entries(prof)) do
    if e.src == src and Route.Remaining(e) > 0 then list[#list + 1] = e end
  end
  return list
end
local function nextRow(prof)
  for _, e in ipairs(Buy.Left(prof, "ah")) do if not soldOut[e.item] then return e end end
end

-- searches for the item again, so the next attempt knows how many there are
local function refresh(item, after)
  local j = Scan.Begin({ onAbort = function() end })
  if not j then return end
  Scan.Ready(j, function()
    Scan.One(j, item, nil, function(ladder, units, kind)
      Scan.End(j)
      if kind then kinds[item] = kind end
      if not ladder[1] then soldOut[item] = true end
      after(units)
      ns:Fire("BuyChanged")
    end)
  end)
end

-- the price is known: accept it, or stop if it is too far over the plan
local function quoted(c, total)
  local e = c.e
  local unit, plan = total / c.qty, e.cost / math.max(1, e.qty)
  if plan > 0 and unit > plan * Buy.MaxOver() + 0.5 and unit > (e.accept or 0) then
    e.accept = unit * 1.02
    return stop(L.BUY_DEARER:format(name(c.item), ns.Money(total), math.floor((unit / plan - 1) * 100 + 0.5)), "warn")
  end
  if total > gold() then return stop(L.BUY_NO_MONEY:format(ns.Money(total)), "bad") end
  c.total, c.phase, c.at = total, "ready", Scan.Clock()
  expire(c, "ready", QUOTE_LIFE, L.BUY_EXPIRED)
  say(L.BUY_READY:format(amount(c.item, c.qty), ns.Money(total)), "title")
end

local function start(prof, e)
  local item, qty = e.item, Route.Remaining(e)
  if qty <= 0 then return say(L.BUY_HAVE:format(name(item)), "muted") end
  local ok, ready = pcall(C_AuctionHouse.IsThrottledMessageSystemReady)
  if ok and not ready then return say(L.BUY_WAIT, "muted") end
  local c = { prof = prof, e = e, item = item, qty = qty, phase = "quote" }
  if isCommodity(item) then
    c.qty, fewer[item] = math.min(qty, fewer[item] or qty), nil
    cur = c
    local sent, err = pcall(C_AuctionHouse.StartCommoditiesPurchase, item, c.qty)
    if not sent then return stop(L.BUY_FAILED:format(name(item), tostring(err)), "bad") end
    say(L.BUY_ASKING:format(name(item)), "muted")
    expire(c, "quote", QUOTE_TIMEOUT, L.BUY_NO_ANSWER)
    return
  end
  c.qty = 1
  local s = Prices.Market().scrolls[item]
  local okKey, key = pcall(C_AuctionHouse.MakeItemKey, item, s and s.lvl or 0, s and s.suf or 0)
  local j = Scan.Begin({ onAbort = function() if cur == c then cur = nil end end })
  if not j then return say(L.BUY_WAIT, "muted") end
  cur = c
  say(L.BUY_ASKING:format(name(item)), "muted")
  Scan.One(j, item, okKey and key or nil, function(_, _, kind)
    Scan.End(j)
    if cur ~= c then return end
    if kind == "commodity" then kinds[item] = kind; cur = nil; return say(L.BUY_AGAIN:format(name(item)), "text") end
    local best = kind == "item" and Scan.Cheapest(key)
    if not best then
      soldOut[item], cur = true, nil
      return say((e.recipe and L.BUY_GONE_RECIPE or L.BUY_GONE):format(name(item)), "warn")
    end
    -- best.quantity is how many of the same are listed in this row. The price is for one, and PlaceBid buys one.
    c.auction, c.qty = best.auctionID, 1
    quoted(c, best.buyoutAmount)
  end)
end

local function pay(c)
  c.phase, c.before = "paying", Live.Count(c.item)
  local ok, err
  if c.auction then ok, err = pcall(C_AuctionHouse.PlaceBid, c.auction, c.total)
  else ok, err = pcall(C_AuctionHouse.ConfirmCommoditiesPurchase, c.item, c.qty) end
  if not ok then cur = nil; return say(L.BUY_FAILED:format(name(c.item), tostring(err)), "bad") end
  say(L.BUY_PAYING:format(name(c.item)), "muted")
  C_Timer.After(PAY_TIMEOUT, function()
    if cur == c then unsure, cur = c, nil; say(L.BUY_UNSURE:format(name(c.item)), "warn") end
  end)
end

-- From a button click. e = the row you clicked (nil = the next one on the list). The first purchase locks the route.
function Buy.Click(prof, e)
  local c = cur
  if c and c.phase ~= "ready" then return end
  if c and c.prof == prof and (not e or e.item == c.item) then
    if Scan.Clock() - c.at >= DOUBLE then pay(c) end
    return
  end
  if not Scan.AHOpen() then return say(L.BUY_NEED_AH, "warn") end
  unsure = nil
  if Scan.Busy() then return say(L.BUY_WAIT, "muted") end
  if c then pcall(C_AuctionHouse.CancelCommoditiesPurchase); cur = nil end
  local item = e and e.item
  if not Route.Start(prof) then return end
  e = item and Route.Find(prof, item) or nextRow(prof)
  if not e then return end
  if e.src == "vendor" then return say(L.BUY_IS_VENDOR:format(name(e.item)), "muted") end
  start(prof, e)
end

local function done(c)
  cur = nil
  Route.Bought(c.item, c.qty, c.before)
  say(L.BUY_DONE:format(amount(c.item, c.qty), ns.Money(c.total)), "good")
end
ns:On("COMMODITY_PRICE_UPDATED", function(_, total)
  if not cur or cur.auction or type(total) ~= "number" then return end
  -- also when the price changes before you have paid: the button always shows what the next click costs
  if cur.phase == "quote" or cur.phase == "ready" and total ~= cur.total then quoted(cur, total) end
end)
ns:On("COMMODITY_PRICE_UNAVAILABLE", function()
  local c = cur
  if not c or c.auction or c.phase == "paying" then return end
  cur = nil
  say(L.BUY_WAIT, "muted")
  refresh(c.item, function(units)
    fewer[c.item] = units > 0 and units or nil
    say(units > 0 and L.BUY_FEWER:format(units, name(c.item)) or L.BUY_GONE:format(name(c.item)), "warn")
  end)
end)
ns:On("COMMODITY_PURCHASE_SUCCEEDED", function()
  local c = cur or unsure
  if c and c.phase == "paying" and not c.auction then unsure = nil; done(c) end
end)
ns:On("COMMODITY_PURCHASE_FAILED", function()
  local c = cur
  if not c or c.auction then return end
  cur = nil
  say(L.BUY_FAILED:format(name(c.item), L.BUY_FAILED_WHY), "bad")
  refresh(c.item, function() end)
end)
ns:On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(id)
  local c = cur or unsure
  if c and c.phase == "paying" and c.auction and (id == nil or id == c.auction) then unsure = nil; done(c) end
end)
ns:On("AUCTION_HOUSE_SHOW_ERROR", function(code)
  if cur and cur.phase == "paying" then local c = cur; cur = nil; say(L.BUY_FAILED:format(name(c.item), "error " .. tostring(code)), "bad") end
end)
ns:On("AUCTION_HOUSE_SHOW", function() soldOut, fewer = {}, {}; message = nil end)
ns:On("AUCTION_HOUSE_CLOSED", function()
  if cur and cur.phase == "paying" then unsure = cur end      -- already paid: the answer may still come
  cur, message = nil, nil
end)

-- ---------------------------------------------------------------- vendor
-- { { index, count, cost, item } }, sum: what the open vendor sells of the rows. BuyMerchantItem counts items.
function Buy.VendorPlan(prof)
  local list, total = {}, 0
  if not merchant then return list, total end
  local need = {}
  for _, e in ipairs(Buy.Left(prof, "vendor")) do need[e.item] = Route.Remaining(e) end
  local ok, n = pcall(GetMerchantNumItems)
  for i = 1, ok and n or 0 do
    local okId, id = pcall(GetMerchantItemID, i)
    local want = okId and id and need[id]
    local okInfo, info = pcall(C_MerchantFrame.GetItemInfo, i)
    if want and okInfo and type(info) == "table" and (info.price or 0) > 0 and not info.hasExtendedCost then
      local stack = math.max(1, info.stackCount or 1)
      local lots = math.ceil(want / stack)
      if (info.numAvailable or -1) >= 0 then lots = math.min(lots, info.numAvailable) end
      if lots > 0 then
        list[#list + 1] = { index = i, item = id, count = lots * stack, cost = lots * info.price }
        total = total + lots * info.price
        need[id] = nil
      end
    end
  end
  return list, total
end

function Buy.VendorClick(prof)
  local list, total = Buy.VendorPlan(prof)
  if #list == 0 then return end
  if total > gold() then return say(L.BUY_NO_MONEY:format(ns.Money(total)), "bad") end
  if not Route.Start(prof) then return end
  for _, b in ipairs(list) do
    local ok, most = pcall(GetMerchantItemMaxStack, b.index)
    most = ok and type(most) == "number" and most > 0 and most or b.count
    local left = b.count
    while left > 0 do
      local n = math.min(left, most)
      if not pcall(BuyMerchantItem, b.index, n) then break end
      left = left - n
    end
  end
  say(L.BUY_VENDOR_DONE:format(ns.Money(total)), "good")
end
-- ---------------------------------------------------------------- selling
local selling
function Buy.Selling() return selling ~= nil end
-- enchanted or otherwise changed items are yours, not something the route just made
local function plain(link) return not (type(link) == "string" and (tonumber(link:match("item:%d+:(%d+)")) or 0) > 0) end
function Buy.SellClick(prof)
  local r = Route.Get(prof)
  if not (merchant and r) or selling then return end
  local list, sum = Route.Sellable(r)
  if #list == 0 then return end
  local quota = {}
  for _, e in ipairs(list) do quota[e.item] = e.n end
  local job, sent = {}, {}
  selling = job
  -- a few at a time: the server drops some if all are sent at once
  local function step()
    if selling ~= job then return end
    local n = 0
    for bag = 0, 4 do
      local ok, slots = pcall(C_Container.GetContainerNumSlots, bag)
      for slot = 1, ok and slots or 0 do
        local ok2, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        info = ok2 and type(info) == "table" and info or nil
        local left, key = info and quota[info.itemID], bag * 100 + slot
        if n < 5 and merchant and left and not sent[key] and not info.isLocked and info.stackCount <= left and plain(info.hyperlink) then
          sent[key], quota[info.itemID], n = true, left - info.stackCount, n + 1
          pcall(C_Container.UseContainerItem, bag, slot)
        end
      end
    end
    if n > 0 and merchant then return C_Timer.After(0.2, step) end
    selling = nil
    say(L.SELL_DONE:format(ns.Money(sum)), "good")
  end
  step()
end

ns:On("MERCHANT_SHOW", function() merchant = true; message = nil; ns.Debounce("Merchant", 0.2, function() ns:Fire("BuyChanged") end) end)
ns:On("MERCHANT_UPDATE", function() ns.Debounce("Merchant", 0.2, function() ns:Fire("BuyChanged") end) end)
ns:On("MERCHANT_CLOSED", function() merchant, selling = false, nil; ns:Fire("BuyChanged") end)

-- ---------------------------------------------------------------- the button (the same in the Plan tab and in the guide)
-- text, whether it can be pressed, what a click does, a shorter text for the guide box (nil = the same)
-- ah = true: the step is about the Auction House, so an open vendor does not matter
function Buy.Button(prof, ah)
  local c = cur
  if c and c.prof == prof then
    if c.phase == "ready" then return L.BTN_PAY:format(ns.Money(c.total), amount(c.item, c.qty)), true, function() Buy.Click(prof) end, L.BTN_PAY_SHORT:format(ns.Money(c.total)) end
    return c.phase == "paying" and L.BTN_PAYING or L.BTN_ASKING, false
  end
  local list, total = Buy.VendorPlan(prof)
  if #list > 0 and not ah then
    return #list == 1 and L.BTN_VENDOR_ONE:format(amount(list[1].item, list[1].count), ns.Money(total)) or L.BTN_VENDOR:format(#list, ns.Money(total)),
      true, function() Buy.VendorClick(prof) end
  end
  local left, vendor = Buy.Left(prof, "ah"), Buy.Left(prof, "vendor")
  if #left == 0 then return #vendor > 0 and L.BTN_VENDOR_LEFT or L.BTN_ALL, false end
  if not Scan.AHOpen() then return L.BTN_NEED_AH, false end
  local e = nextRow(prof)
  if not e then return L.BTN_SOLD_OUT, false end
  return (e.recipe and L.BTN_BUY_ONE or L.BTN_BUY):format(name(e.item), Route.Remaining(e)), not Scan.Busy(), function() Buy.Click(prof) end
end
