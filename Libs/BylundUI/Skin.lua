local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Skins: another UI suite's look on BylundUI's components. A provider (this file: EllesmereUI; SuiteSkin.lua,
-- FlatSkin.lua) paints what the components make; only one is active per session, and without one nothing changes.
--
-- Components call W.Skin(kind, obj) when they create something (kinds: "window", "tabs", "button", "checkbox",
-- "editbox", "select" (W.Select), "font"). Before a provider is active the objects wait in a weak queue; after, they are painted at once.
-- Every painter runs in pcall: an error is counted (W.SkinErrors, W.SkinLastError), never thrown.
-- On activation the provider's flat theme (key = its name) is applied, and W.ApplyTheme keeps it from then on, so an
-- addon's own theme setting does not undo it (the requested key is kept in W.SkinWantedTheme).
--
-- W.SkinName() -> "eui" / "suite" / "flat" / "blizzard" / nil. W.OnSkin(fn) runs fn(name) when one becomes active (at once if one is).
--
-- EllesmereUI (EllesmereUI\SKINNING_API.md, S.apiVersion 4): W.UseEllesmere(addonName) registers with
-- EllesmereUI.RegisterSkin; EllesmereUI calls back at PLAYER_LOGIN when the user has skinning on for the addon
-- (Blizzard Skins+ > Window Skins > Third-Party Addons). W.EUI() gives its facade S.

local P                                           -- the active provider { name, ctx, skinners }
local queue = setmetatable({}, { __mode = "k" })  -- [obj] = kind
local listeners = {}
local PASSES = { "window", "tabs", "button", "checkbox", "editbox", "select", "font" }

local function run(kind, obj)
  local fn = P.skinners[kind]
  if not fn then return end
  local ok, err = pcall(fn, P.ctx, obj)
  if not ok then W.SkinErrors = (W.SkinErrors or 0) + 1; W.SkinLastError = tostring(err) end
end

function W.Skin(kind, obj)
  if obj == nil then return obj end
  if P then run(kind, obj) else queue[obj] = kind end
  return obj
end

function W.SkinName() return P and P.name end
function W.OnSkin(fn)
  listeners[#listeners + 1] = fn
  if P then pcall(fn, P.name) end
end

local applyTheme = W.ApplyTheme
function W.ApplyTheme(key, force)
  if P and key ~= P.name then W.SkinWantedTheme = key; key = P.name end
  return applyTheme(key, force)
end

-- provider = { name, ctx (handed to every painter), skinners = { kind = fn(ctx, obj) }, theme = fn() -> theme table,
-- watch = fn(refresh) (optional: calls refresh when the suite's colours change) }. Returns false if one is active.
function W.ActivateSkin(provider)
  if P or type(provider) ~= "table" then return false end
  P = provider
  local ok, t = pcall(provider.theme)
  if ok and type(t) == "table" then
    W.THEMES[provider.name] = t
    applyTheme(provider.name, true)
  else
    W.SkinErrors = (W.SkinErrors or 0) + 1; W.SkinLastError = tostring(t)
  end
  for _, pass in ipairs(PASSES) do
    for obj, kind in pairs(queue) do
      if kind == pass then run(kind, obj) end
    end
  end
  for obj in pairs(queue) do queue[obj] = nil end
  if provider.watch then
    pcall(provider.watch, function()
      local ok2, t2 = pcall(provider.theme)
      if ok2 and type(t2) == "table" then W.THEMES[provider.name] = t2; applyTheme(provider.name, true) end
    end)
  end
  for _, fn in ipairs(listeners) do pcall(fn, provider.name) end
  return true
end

local function clamp(x) return math.max(0, math.min(1, x)) end
W.SkinClamp = clamp

-- EllesmereUI ----------------------------------------------------------------------------------------------------------

-- The "eui" theme from EllesmereUI's colours (neutral greys, the user's accent for titles and lines).
function W.EUITheme(facade)
  local pr, pg, pb, pa = 0.08, 0.08, 0.08, 0.92
  if facade and facade.GetPanelColor then
    local ok, r, g, b, a = pcall(facade.GetPanelColor)
    if ok and type(r) == "number" then pr, pg, pb, pa = r, g, b, a or pa end
  end
  local ar, ag, ab = 0.047, 0.824, 0.616
  if facade and facade.GetAccentColor then
    local ok, r, g, b = pcall(facade.GetAccentColor)
    if ok and type(r) == "number" then ar, ag, ab = r, g, b end
  end
  local edge = { 0.2, 0.2, 0.2, 1 }
  local function fill(d, a) return { clamp(pr + d), clamp(pg + d), clamp(pb + d), a } end
  local t = {
    flat = true,
    frame = fill(-0.04, 0.97), topBand = { 0, 0, 0, 0.5 }, goldLine = { ar, ag, ab },
    content = { 0, 0, 0, 0.25 }, contentEdge = edge,
    header = fill(0, pa), headerEdge = edge,
    left = fill(0, pa), leftEdge = edge, right = fill(0.01, pa), rightEdge = edge,
    row = fill(0, 0.9), rowEdge = { 0.16, 0.16, 0.16, 1 },
    rowSelected = { clamp(pr + ar * 0.22), clamp(pg + ag * 0.22), clamp(pb + ab * 0.22), 0.95 },
    plot = fill(-0.04, 0.85), plotEdge = edge,
    tabOn = fill(0.04, 1), tabOff = fill(-0.02, 1),
    popup = fill(0, 0.98), popupEdge = edge,
    title = { ar, ag, ab }, titleBright = { 1, 1, 1 }, buttonText = { 1, 1, 1 },
    text = { 0.92, 0.92, 0.92 }, muted = { 0.78, 0.78, 0.78 }, dim = { 0.58, 0.58, 0.58 }, tabText = { 0.72, 0.72, 0.72 },
  }
  return setmetatable(t, { __index = W.THEMES.default })
end

-- Painters (s = EllesmereUI's facade S).
W.EUI_SKINNERS = {
  font = function(s, fs) s.Font(fs) end,
  button = function(s, b) s.Button(b) end,          -- the label keeps BylundUI's colour (buttonText = white in "eui")
  checkbox = function(s, cb)
    -- EllesmereUI tints the check with the accent colour, but Blizzard's check is yellow: yellow x blue = green
    -- (seen in game 2026-12-01). A grey check takes the accent as it is.
    for _, get in ipairs({ "GetCheckedTexture", "GetDisabledCheckedTexture" }) do
      local tex = cb[get] and cb[get](cb)
      if tex and tex.SetDesaturated then tex:SetDesaturated(true) end
    end
    s.Checkbox(cb)
  end,
  editbox = function(s, e) s.EditBox(e) end,
  window = function(s, f)
    s.Shell(f)                                       -- fades the rock, the band and the gold lines; dark top bar 25 px
    if f.close then s.CloseButton(f.close) end
    if f.title then f.title:ClearAllPoints(); f.title:SetPoint("TOP", 0, -6) end
    if f.content then
      f.content:ClearAllPoints()
      f.content:SetPoint("TOPLEFT", 8, -32)
      f.content:SetPoint("BOTTOMRIGHT", -8, 8)
    end
    if f.grip then f.grip:SetFrameLevel(f:GetFrameLevel() + 8) end   -- above EllesmereUI's border overlay (+6)
  end,
  tabs = function(s, tabs)                           -- flat house tabs side by side (Blizzard's overlap by 14 px)
    for i, b in ipairs(tabs.buttons or {}) do
      if b.blizzard then
        s.Tab(b)
        b:ClearAllPoints()
        if i == 1 then
          b:SetPoint("TOPLEFT", tabs.frame, "BOTTOMLEFT", 6, -2)
        else
          b:SetPoint("TOPLEFT", tabs.buttons[i - 1], "TOPRIGHT", 2, 0)
        end
      end
    end
  end,
}

function W.EUI() return P and P.name == "eui" and P.ctx or nil end

local function activateEllesmere(facade)
  if type(facade) ~= "table" then return end
  W.ActivateSkin({
    name = "eui", ctx = facade, skinners = W.EUI_SKINNERS,
    theme = function() return W.EUITheme(facade) end,
    watch = facade.OnLooksChanged and function(refresh) facade.OnLooksChanged(refresh) end or nil,
  })
end
W.ActivateEllesmere = activateEllesmere   -- for tests

-- Returns true when EllesmereUI took the registration (the look itself only starts at its callback).
function W.UseEllesmere(addonName)
  local E = _G.EllesmereUI
  if type(E) ~= "table" or type(E.RegisterSkin) ~= "function" then return false end
  local ok, res = pcall(E.RegisterSkin, addonName, activateEllesmere)
  return ok and res and true or false
end
