local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Helpers without UI: money, time, items, db defaults, event bus, events, slash commands, printing.

-- 12345 -> "1g 23s 45c"; compact gives "1g23s" (and "12g" above 100 g).
function W.FormatMoney(copper, compact)
  if not copper then return "-" end
  if copper < 0 then return "-" .. W.FormatMoney(-copper, compact) end
  copper = math.floor(copper + 0.5)
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  local c = copper % 100
  if g > 0 then
    if compact then
      if g >= 100 then return ("%dg"):format(g) end
      return ("%dg%02ds"):format(g, s)
    end
    return ("%dg %02ds %02dc"):format(g, s, c)
  elseif s > 0 then
    if compact and s >= 10 then return ("%ds"):format(s) end
    return ("%ds %02dc"):format(s, c)
  end
  return ("%dc"):format(c)
end

-- Time since t (unix seconds): "never", "12s", "5 min", "3h 10m", "2 d", otherwise a date.
function W.Ago(t, now)
  if not t or t == 0 then return "never" end
  local d = math.floor((now or time()) - t)
  if d < 60 then return ("%ds"):format(d) end
  if d < 3600 then return ("%d min"):format(math.floor(d / 60)) end
  if d < 86400 then return ("%dh %dm"):format(math.floor(d / 3600), math.floor((d % 3600) / 60)) end
  if d < 7 * 86400 then return ("%d d"):format(math.floor(d / 86400)) end
  return date("%Y-%m-%d", t)
end

-- Item name from the client's cache. If it is missing, "item:<id>" is returned and onLoad(itemID, name) runs once the name has arrived.
function W.ItemName(itemID, onLoad)
  if not itemID then return "?" end
  local n
  if C_Item and C_Item.GetItemNameByID then
    local ok, v = pcall(C_Item.GetItemNameByID, itemID)
    if ok then n = v end
  end
  if n and n ~= "" then return n end
  if onLoad and Item and Item.CreateFromItemID then
    local ok, item = pcall(Item.CreateFromItemID, Item, itemID)
    if ok and item and item.ContinueOnItemLoad then
      item:ContinueOnItemLoad(function()
        local nm = C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
        if nm and nm ~= "" then onLoad(itemID, nm) end
      end)
    end
  end
  return "item:" .. tostring(itemID)
end

function W.ItemIcon(itemID)
  if itemID and C_Item and C_Item.GetItemIconByID then
    local ok, icon = pcall(C_Item.GetItemIconByID, itemID)
    if ok and icon then return icon end
  end
  return "Interface\\Icons\\INV_Misc_QuestionMark"
end

function W.SetItemTooltip(tooltip, itemID)
  local ok = pcall(tooltip.SetItemByID, tooltip, itemID)
  if not ok then pcall(tooltip.SetHyperlink, tooltip, "item:" .. tostring(itemID)) end
end

-- Fills in missing keys in dst from src (recursively). Existing values are left alone.
function W.CopyDefaults(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      W.CopyDefaults(dst[k], v)
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
  return dst
end

-- Event bus inside an addon: bus:On(name, fn), bus:Fire(name, ...). An error in one listener does not stop the others;
-- onError(err) receives the error (default: print).
function W.EventBus(onError)
  local bus = { listeners = {} }
  function bus:On(name, fn) self.listeners[name] = self.listeners[name] or {}; table.insert(self.listeners[name], fn) end
  function bus:Fire(name, ...)
    for _, fn in ipairs(self.listeners[name] or {}) do
      local ok, err = pcall(fn, ...)
      if not ok then (onError or print)(tostring(err)) end
    end
  end
  return bus
end

-- Registers events with pcall (unknown events throw errors in the Forever client). Returns the list of those that failed.
function W.RegisterEvents(frame, events)
  local failed = {}
  for _, e in ipairs(events) do
    local ok = pcall(frame.RegisterEvent, frame, e)
    if not ok then failed[#failed + 1] = e end
  end
  return failed
end

-- Slash commands: W.Slash("MYADDON", { "/myaddon", "/ma" }, function(cmd, arg, msg) ... end).
-- cmd is the first word in lower case, arg the rest (trimmed).
function W.Slash(name, commands, handler)
  for i, c in ipairs(commands) do _G["SLASH_" .. name .. i] = c end
  SlashCmdList[name] = function(msg)
    msg = msg or ""
    local cmd, arg = msg:match("^%s*(%S*)%s*(.-)%s*$")
    handler((cmd or ""):lower(), arg or "", msg)
  end
end

-- Chat output with a coloured prefix: local Print = W.Printer("MyAddon", "33ccff").
function W.Printer(prefix, hex)
  return function(msg) print(("|cff%s%s|r: %s"):format(hex or "33ccff", prefix, tostring(msg))) end
end
