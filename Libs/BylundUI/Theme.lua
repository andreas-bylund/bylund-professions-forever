local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Themes in the Dungeon Journal style (the same recipe as ForeverDungeonJournal, AHTradingView and Bylund Professions).
--
-- The components take a ROLE, never a colour. Background roles: "frame", "topBand", "content", "header", "left",
-- "right", "row", "rowSelected", "plot", "tabOn", "tabOff", "popup" (the edge colour is called "<role>Edge" and falls
-- back on contentEdge). Text roles: "title", "titleBright", "text", "muted", "dim", "tabText", "good", "bad",
-- "warn", "buttonText". "goldLine" is the line colour. A theme with flat = true draws panels and rows with a 1 px edge
-- instead of the tooltip edge (W.SetBackdrop); the EllesmereUI theme "eui" (Skin.lua) is flat.
--
-- W.ApplyTheme(key) recolours everything created through the components: every component registers itself with
-- W.Register(obj, kind, role) where kind is "panel", "label", "line", "window" or "restyle" (obj:Restyle()).

local DEFAULT = {
  frame       = { 0.045, 0.042, 0.037, 0.99 },
  topBand     = { 0.14, 0.10, 0.055, 0.96 },
  goldLine    = { 0.68, 0.52, 0.20 },
  content     = { 0.17, 0.12, 0.07, 0.96 },  contentEdge = { 0.47, 0.34, 0.16, 1 },
  header      = { 0.24, 0.17, 0.09, 0.94 },  headerEdge  = { 0.52, 0.33, 0.11, 1 },
  left        = { 0.19, 0.13, 0.07, 0.94 },  leftEdge    = { 0.39, 0.24, 0.08, 1 },
  right       = { 0.21, 0.15, 0.08, 0.94 },  rightEdge   = { 0.42, 0.27, 0.10, 1 },
  row         = { 0.14, 0.09, 0.045, 0.92 }, rowSelected = { 0.36, 0.22, 0.08, 0.95 }, rowEdge = { 0.46, 0.30, 0.12, 1 },
  plot        = { 0.05, 0.045, 0.04, 0.97 }, plotEdge    = { 0.39, 0.24, 0.08, 1 },
  tabOn       = { 0.43, 0.23, 0.07, 1 },     tabOff      = { 0.07, 0.065, 0.055, 0.98 },
  popup       = { 0.09, 0.07, 0.05, 0.98 },
  title       = { 1.00, 0.82, 0.27 },
  buttonText  = { 1.00, 0.82, 0.27 },
  titleBright = { 0.96, 0.79, 0.25 },
  text        = { 0.93, 0.84, 0.66 },
  muted       = { 0.88, 0.80, 0.66 },
  dim         = { 0.72, 0.67, 0.58 },
  tabText     = { 0.77, 0.71, 0.62 },
  good        = { 0.33, 0.88, 0.44 },
  bad         = { 1.00, 0.38, 0.38 },
  warn        = { 1.00, 0.63, 0.25 },
}

-- Palette: frame, content, border, header, left, right, row, rowSelected, title, text, muted. The rest is inherited from DEFAULT.
local function palette(p)
  local t = {
    frame = p.frame, content = p.content, contentEdge = p.border, header = p.header, headerEdge = p.border,
    left = p.left, leftEdge = p.border, right = p.right, rightEdge = p.border,
    row = p.row, rowSelected = p.rowSelected, rowEdge = p.border, plotEdge = p.border,
    tabOn = p.rowSelected, popup = p.row,
    title = p.title, titleBright = p.title, buttonText = p.title, text = p.text, muted = p.muted,
  }
  return setmetatable(t, { __index = DEFAULT })
end

W.THEMES = {
  default = DEFAULT,
  -- iron: iron and embers (Blacksmithing 164)
  iron = palette({ frame = { 0.020, 0.019, 0.020, 0.99 }, content = { 0.15, 0.14, 0.14, 0.92 }, border = { 0.46, 0.42, 0.40, 1 },
    header = { 0.17, 0.15, 0.15, 0.94 }, left = { 0.11, 0.10, 0.10, 0.94 }, right = { 0.13, 0.12, 0.12, 0.94 },
    row = { 0.085, 0.08, 0.08, 0.92 }, rowSelected = { 0.34, 0.19, 0.08, 0.95 }, title = { 1.00, 0.72, 0.24 }, text = { 0.90, 0.87, 0.84 }, muted = { 0.72, 0.69, 0.66 } }),
  -- leather: Hall of Thanes brown (Leatherworking 165)
  leather = palette({ frame = { 0.030, 0.026, 0.020, 0.99 }, content = { 0.24, 0.18, 0.10, 0.90 }, border = { 0.52, 0.36, 0.16, 1 },
    header = { 0.26, 0.18, 0.09, 0.94 }, left = { 0.18, 0.12, 0.06, 0.94 }, right = { 0.20, 0.14, 0.07, 0.94 },
    row = { 0.14, 0.09, 0.045, 0.92 }, rowSelected = { 0.36, 0.22, 0.08, 0.95 }, title = { 1.00, 0.80, 0.34 }, text = { 0.93, 0.84, 0.66 }, muted = { 0.82, 0.74, 0.60 } }),
  -- forest: Wailing Caverns green (Alchemy 171)
  forest = palette({ frame = { 0.020, 0.028, 0.018, 0.99 }, content = { 0.14, 0.20, 0.10, 0.90 }, border = { 0.36, 0.44, 0.18, 1 },
    header = { 0.15, 0.22, 0.10, 0.94 }, left = { 0.10, 0.15, 0.07, 0.94 }, right = { 0.11, 0.16, 0.08, 0.94 },
    row = { 0.08, 0.12, 0.06, 0.92 }, rowSelected = { 0.22, 0.30, 0.11, 0.95 }, title = { 0.94, 0.92, 0.44 }, text = { 0.88, 0.91, 0.73 }, muted = { 0.70, 0.78, 0.60 } }),
  -- leaf: leaf green (Herbalism 182)
  leaf = palette({ frame = { 0.016, 0.026, 0.018, 0.99 }, content = { 0.11, 0.19, 0.12, 0.90 }, border = { 0.42, 0.62, 0.32, 1 },
    header = { 0.12, 0.21, 0.12, 0.94 }, left = { 0.08, 0.14, 0.085, 0.94 }, right = { 0.09, 0.155, 0.095, 0.94 },
    row = { 0.065, 0.11, 0.07, 0.92 }, rowSelected = { 0.20, 0.34, 0.15, 0.95 }, title = { 0.74, 1.00, 0.52 }, text = { 0.84, 0.94, 0.80 }, muted = { 0.64, 0.76, 0.62 } }),
  -- ember: Ragefire glow (Cooking 185)
  ember = palette({ frame = { 0.032, 0.021, 0.016, 0.99 }, content = { 0.24, 0.12, 0.055, 0.90 }, border = { 0.55, 0.30, 0.10, 1 },
    header = { 0.26, 0.12, 0.045, 0.94 }, left = { 0.18, 0.085, 0.035, 0.94 }, right = { 0.20, 0.095, 0.040, 0.94 },
    row = { 0.14, 0.060, 0.026, 0.92 }, rowSelected = { 0.39, 0.16, 0.045, 0.95 }, title = { 1.00, 0.72, 0.24 }, text = { 0.95, 0.82, 0.64 }, muted = { 0.82, 0.67, 0.52 } }),
  -- stone: Ruins of Lordaeron stone (Mining 186)
  stone = palette({ frame = { 0.028, 0.029, 0.023, 0.99 }, content = { 0.20, 0.18, 0.13, 0.90 }, border = { 0.43, 0.41, 0.30, 1 },
    header = { 0.21, 0.18, 0.13, 0.94 }, left = { 0.15, 0.13, 0.10, 0.94 }, right = { 0.17, 0.15, 0.11, 0.94 },
    row = { 0.12, 0.10, 0.08, 0.92 }, rowSelected = { 0.23, 0.18, 0.10, 0.95 }, title = { 0.83, 0.90, 0.76 }, text = { 0.90, 0.88, 0.80 }, muted = { 0.73, 0.74, 0.68 } }),
  -- linen: linen and Lordaeron olive (Tailoring 197)
  linen = palette({ frame = { 0.028, 0.027, 0.022, 0.99 }, content = { 0.22, 0.19, 0.13, 0.90 }, border = { 0.50, 0.44, 0.28, 1 },
    header = { 0.24, 0.20, 0.13, 0.94 }, left = { 0.17, 0.14, 0.10, 0.94 }, right = { 0.19, 0.16, 0.11, 0.94 },
    row = { 0.13, 0.11, 0.08, 0.92 }, rowSelected = { 0.30, 0.25, 0.12, 0.95 }, title = { 0.98, 0.90, 0.62 }, text = { 0.93, 0.90, 0.80 }, muted = { 0.78, 0.75, 0.66 } }),
  -- gnome: Gnomeregan green (Engineering 202)
  gnome = palette({ frame = { 0.018, 0.024, 0.020, 0.99 }, content = { 0.12, 0.17, 0.13, 0.90 }, border = { 0.40, 0.56, 0.36, 1 },
    header = { 0.13, 0.19, 0.13, 0.94 }, left = { 0.09, 0.13, 0.09, 0.94 }, right = { 0.10, 0.14, 0.10, 0.94 },
    row = { 0.07, 0.10, 0.07, 0.92 }, rowSelected = { 0.20, 0.32, 0.16, 0.95 }, title = { 0.80, 1.00, 0.60 }, text = { 0.86, 0.94, 0.82 }, muted = { 0.66, 0.76, 0.64 } }),
  -- violet: Dalaran violet (Enchanting 333)
  violet = palette({ frame = { 0.024, 0.016, 0.040, 0.99 }, content = { 0.17, 0.10, 0.27, 0.90 }, border = { 0.58, 0.40, 0.86, 1 },
    header = { 0.20, 0.11, 0.32, 0.94 }, left = { 0.12, 0.07, 0.20, 0.94 }, right = { 0.14, 0.08, 0.22, 0.94 },
    row = { 0.10, 0.055, 0.16, 0.92 }, rowSelected = { 0.34, 0.17, 0.52, 0.95 }, title = { 0.90, 0.78, 1.00 }, text = { 0.91, 0.87, 0.97 }, muted = { 0.74, 0.67, 0.84 } }),
  -- tide: Blackfathom turquoise (Fishing 356)
  tide = palette({ frame = { 0.021, 0.027, 0.030, 0.99 }, content = { 0.16, 0.18, 0.18, 0.90 }, border = { 0.28, 0.42, 0.46, 1 },
    header = { 0.15, 0.18, 0.18, 0.94 }, left = { 0.11, 0.14, 0.14, 0.94 }, right = { 0.12, 0.15, 0.15, 0.94 },
    row = { 0.09, 0.11, 0.11, 0.92 }, rowSelected = { 0.14, 0.22, 0.24, 0.95 }, title = { 0.68, 0.90, 0.92 }, text = { 0.86, 0.91, 0.91 }, muted = { 0.67, 0.77, 0.77 } }),
  -- dusk: Shadowfang dusk (Skinning 393)
  dusk = palette({ frame = { 0.022, 0.020, 0.028, 0.99 }, content = { 0.16, 0.13, 0.18, 0.90 }, border = { 0.40, 0.31, 0.48, 1 },
    header = { 0.18, 0.14, 0.20, 0.94 }, left = { 0.12, 0.09, 0.14, 0.94 }, right = { 0.13, 0.10, 0.15, 0.94 },
    row = { 0.095, 0.07, 0.11, 0.92 }, rowSelected = { 0.24, 0.15, 0.28, 0.95 }, title = { 0.88, 0.78, 0.96 }, text = { 0.90, 0.86, 0.93 }, muted = { 0.72, 0.67, 0.76 } }),
  -- crimson: bandage red (First Aid 129)
  crimson = palette({ frame = { 0.030, 0.020, 0.020, 0.99 }, content = { 0.22, 0.10, 0.09, 0.90 }, border = { 0.55, 0.24, 0.20, 1 },
    header = { 0.25, 0.10, 0.09, 0.94 }, left = { 0.17, 0.08, 0.07, 0.94 }, right = { 0.19, 0.09, 0.08, 0.94 },
    row = { 0.13, 0.06, 0.05, 0.92 }, rowSelected = { 0.38, 0.14, 0.12, 0.95 }, title = { 1.00, 0.80, 0.74 }, text = { 0.95, 0.86, 0.84 }, muted = { 0.82, 0.70, 0.68 } }),
}

-- Order for lists (Showcase, settings) and the lookup from a profession's skill line to its theme.
W.THEME_ORDER = { "default", "iron", "leather", "forest", "leaf", "ember", "stone", "linen", "gnome", "violet", "tide", "dusk", "crimson" }
W.THEME_BY_SKILLLINE = {
  [164] = "iron", [165] = "leather", [171] = "forest", [182] = "leaf", [185] = "ember", [186] = "stone",
  [197] = "linen", [202] = "gnome", [333] = "violet", [356] = "tide", [393] = "dusk", [129] = "crimson",
}
-- Background and text roles respectively (for colour swatches and documentation).
W.BACKGROUND_ROLES = { "frame", "topBand", "content", "header", "left", "right", "row", "rowSelected", "plot", "tabOn", "tabOff", "popup" }
W.TEXT_ROLES = { "title", "titleBright", "text", "muted", "dim", "tabText", "good", "bad", "warn", "buttonText" }

local theme, themeKey = DEFAULT, "default"
local themed = setmetatable({}, { __mode = "k" })  -- [obj] = { kind, role }; weak keys, so forgotten frames are cleaned up
local listeners = {}

function W.Theme() return theme end
function W.ThemeKey() return themeKey end
-- The colour of a role in the active theme (a table {r, g, b[, a]}). An unknown role gives the text colour.
function W.ThemeColor(role) return theme[role] or theme.text end

-- Register something to be recoloured on a theme change. kind: "panel" (obj.role), "label" (obj.role), "line" (obj.alpha),
-- "window" (frame + band) or "restyle" (obj:Restyle()).
function W.Register(obj, kind, role) themed[obj] = { kind = kind, role = role } end
function W.Unregister(obj) themed[obj] = nil end
-- fn(themeKey) runs after every theme change.
function W.OnThemeChange(fn) listeners[#listeners + 1] = fn end

function W.Hex(c)
  return ("|cff%02x%02x%02x"):format(math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end
-- Coloured text for inline use: W.Colored("good", "+12 %") or W.Colored({1, 0, 0}, "x").
function W.Colored(roleOrColor, text)
  local c = type(roleOrColor) == "table" and roleOrColor or theme[roleOrColor] or theme.text
  return W.Hex(c) .. tostring(text) .. "|r"
end

function W.ApplyTheme(key, force)
  local t = W.THEMES[key] or DEFAULT
  if t == theme and not force then return end
  local wasFlat = theme.flat
  theme, themeKey = t, (W.THEMES[key] and key or "default")
  if (theme.flat or false) ~= (wasFlat or false) and W.RedoBackdrops then W.RedoBackdrops() end
  for obj, e in pairs(themed) do
    local kind, role = e.kind, obj.role or e.role
    if kind == "panel" then
      obj:SetBackdropColor(unpack(theme[role] or theme.content))
      obj:SetBackdropBorderColor(unpack(theme[role .. "Edge"] or theme.contentEdge))
      if obj.parchment then obj.parchment:SetShown(not theme.flat) end   -- no paper texture in a flat theme
    elseif kind == "label" then
      W.Color(obj, role)
    elseif kind == "line" then
      obj:SetColorTexture(theme.goldLine[1], theme.goldLine[2], theme.goldLine[3], obj.alpha or 0.65)
    elseif kind == "restyle" then
      if obj.Restyle then obj:Restyle() end
    elseif kind == "window" then
      obj:SetBackdropColor(unpack(theme.frame))
      if obj.band then obj.band:SetColorTexture(unpack(theme.topBand)) end
    end
  end
  for _, fn in ipairs(listeners) do pcall(fn, themeKey) end
end
