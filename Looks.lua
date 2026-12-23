local ADDON, ns = ...
-- Looks: which skin the windows wear (db.settings.look). A skin can only be put on once per session, so a change between
-- families needs a reload; colours inside a family change at once.
--   auto        the look of the player's UI addon when we support it, otherwise Blizzard
--   blizzard    the game's own frames       journal / profession   the Adventure Guide, in brown or the profession's colour
--   dark / midnight / slate                 flat, with the accent colour from db.settings.accent
local W, L = ns.W, ns.L
local Looks = {}
ns.Looks = Looks

Looks.LIST = { "auto", "blizzard", "journal", "profession", "dark", "midnight", "slate" }
Looks.ACCENTS = { "class", "gold", "blue", "teal", "green", "purple", "red" }
local FAMILY = { auto = "auto", blizzard = "blizzard", journal = "journal", profession = "journal", dark = "flat", midnight = "flat", slate = "flat" }
local BASE = { dark = { 0.055, 0.055, 0.060 }, midnight = { 0.035, 0.050, 0.095 }, slate = { 0.115, 0.125, 0.140 } }
local COLOR = { gold = { 1.00, 0.80, 0.25 }, blue = { 0.30, 0.65, 1.00 }, teal = { 0.20, 0.82, 0.72 }, green = { 0.45, 0.85, 0.40 },
  purple = { 0.72, 0.52, 1.00 }, red = { 1.00, 0.42, 0.40 } }

local worn                          -- the family put on this session

function Looks.Get()
  local look = ns.db.settings.look
  return FAMILY[look] and look or "auto"
end
function Looks.HasAccent() return FAMILY[Looks.Get()] == "flat" end
function Looks.NeedsReload() return worn ~= nil and worn ~= FAMILY[Looks.Get()] end

function Looks.Accent()
  local key = ns.db.settings.accent
  if key == "class" then
    local ok, c = pcall(function() return (CUSTOM_CLASS_COLORS or RAID_CLASS_COLORS)[select(2, UnitClass("player"))] end)
    if ok and c then return { c.r, c.g, c.b } end
  end
  return COLOR[key] or COLOR.blue
end

-- The empty part of a skill bar: the edge colour, but always dark. In looks with bright edges an empty bar looked full.
function Looks.Track()
  local e = W.Theme().rowEdge
  local f = math.min(1, 0.17 / math.max(e[1], e[2], e[3], 0.01))
  return e[1] * f, e[2] * f, e[3] * f, 1
end

-- colours that can change while the windows are up
function Looks.Paint()
  if worn == "flat" then
    W.RefreshFlat()
  elseif worn == "journal" then
    W.ApplyTheme(Looks.Get() == "profession" and W.THEME_BY_SKILLLINE[ns.Planner.Prof()] or "default")
  end
end

-- before login: a UI addon that wants to be asked early
function Looks.Prepare()
  if Looks.Get() == "auto" and not W.HasSuite() then W.UseEllesmere(ADDON) end
end

-- when the first window is made: put the look on
function Looks.Wear()
  if worn then return end
  local family = FAMILY[Looks.Get()]
  worn = family
  if family == "auto" then
    if not W.SkinName() and not W.UseSuite(ADDON) then W.UseBlizzard() end
  elseif family == "blizzard" then W.UseBlizzard()
  elseif family == "flat" then
    W.UseFlat(function()
      local t = W.FlatTheme(BASE[Looks.Get()] or BASE.dark, Looks.Accent())
      t.frame[4] = 1                                     -- nothing behind the window shines through
      return t
    end)
  end
  Looks.Paint()
end

function Looks.Set(look) ns.db.settings.look = look; Looks.Paint(); ns:Fire("SettingsChanged") end
function Looks.SetAccent(key) ns.db.settings.accent = key; Looks.Paint(); ns:Fire("SettingsChanged") end
ns:On("PlanChanged", function() if worn == "journal" then Looks.Paint() end end)
