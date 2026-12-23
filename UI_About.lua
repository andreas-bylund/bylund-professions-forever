local ADDON, ns = ...
-- The About tab: version, recipe data, how the skill-up chance is counted, materials on other characters, sources.
local W, L = ns.W, ns.L
local UI_About = {}
ns.UI_About = UI_About

local function meta(key)
  local ok, v = pcall(C_AddOns.GetAddOnMetadata, ADDON, key)
  return ok and v or "?"
end

-- { { heading, { line, ... } }, ... }
function UI_About.Sections()
  local recipes, profs = 0, {}
  for _ in pairs(ns.Recipes) do recipes = recipes + 1 end
  for _, p in pairs(ns.Professions) do if p.sub then profs[#profs + 1] = p.n end end
  table.sort(profs)

  local S = ns.Skillup
  local rank = S.Rank()
  local chance = { L.ABOUT_CHANCE, ns.db.settings.mode == "rounds" and L.ABOUT_ROUNDS or L.ABOUT_MARGIN:format(ns.db.settings.margin),
    rank == nil and L.ABOUT_WO_UNKNOWN or rank == 0 and L.ABOUT_WO_NONE
      or L.ABOUT_WO:format(rank, S.MAX_RANK, math.floor(S.Bonus() * 100 + 0.5)) }
  local n, got, want = 0, 0, 0
  for _, t in pairs(ns.db.skillups) do n, got, want = n + t.n, got + t.got, want + t.rel end
  chance[4] = n > 0 and L.ABOUT_LOG:format(n, got, math.floor(want + 0.5)) or L.ABOUT_LOG_NONE

  return {
    { L.TITLE, { L.ABOUT_VERSION:format(ns.VERSION, meta("Author")), meta("X-Website"), "Discord: " .. meta("X-Discord"), L.ABOUT_LICENSE } },
    { L.ABOUT_DATA, { L.ABOUT_BUILD:format(ns.DATA_BUILD, recipes), table.concat(profs, ", "), L.ABOUT_SOURCES } },
    { L.ABOUT_SKILL, chance },
    { L.ABOUT_ALTS, { ns.Stash.Available() and L.ABOUT_SYND or L.ABOUT_SYND_NONE } },
  }
end

-- two columns: 1 and 4 on the left, 2 and 3 on the right
local COLUMN, GAP = { 1, 2, 2, 1 }, 14
function UI_About.Build(page)
  local api = { texts = {}, blocks = {} }
  local body = ns.UI.Scroll(page)
  api.body = body
  local function draw(again)
    if (page:GetWidth() or 0) <= 0 then return end
    local cw = math.floor((body:Room() - GAP) / 2)
    local y = { 0, 0 }
    for i, s in ipairs(UI_About.Sections()) do
      local b = api.blocks[i]
      if not b then
        b = W.Panel(body, "row", 10, 2)
        b.title = W.Label(b, "", "GameFontNormal", "title")
        b.title:SetPoint("TOPLEFT", 14, -10)
        b.text = W.Label(b, "", "GameFontHighlight", "text")
        b.text:SetPoint("TOPLEFT", 14, -30)
        b.text:SetWordWrap(true)
        if b.text.SetSpacing then b.text:SetSpacing(4) end
        api.blocks[i] = b
      end
      b.title:SetText(s[1])
      b.text:SetWidth(cw - 28)
      b.text:SetText(table.concat(s[2], "\n"))
      local h, c = 42 + math.max(14, math.ceil(b.text:GetStringHeight() or 0)), COLUMN[i]
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", (c - 1) * (cw + GAP), -y[c])
      b:SetSize(cw, h)
      y[c] = y[c] + h + 10
      api.texts[i] = b.text
    end
    if body:Fit(math.max(y[1], y[2]) - 10) and not again then draw(true) end
  end
  function api.Refresh() draw() end
  api.OnShow = api.Refresh
  page:SetScript("OnSizeChanged", api.Refresh)
  return api
end
