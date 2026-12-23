local ADDON, ns = ...
local W = ns.W or {}; ns.W = W

-- Blizzard dialogs (StaticPopup) for confirmation and text input. The dialog names are prefixed with the addon's name
-- so two addons with a copy of this file each do not overwrite one another.
--   W.Confirm(text, onYes, onNo)                     Yes/No
--   W.Prompt(text, default, onAccept, maxLetters)    text box, Enter accepts, Esc closes
local PREFIX = (ADDON or "BYLUNDUI"):upper():gsub("[^%w]", "_")
local CONFIRM, PROMPT = PREFIX .. "_CONFIRM", PREFIX .. "_PROMPT"

local function editBox(dialog)
  local e = dialog.EditBox
  if type(e) ~= "table" then e = dialog.editBox end
  return type(e) == "table" and e or nil
end

local function ensure()
  if StaticPopupDialogs[CONFIRM] then return end
  StaticPopupDialogs[CONFIRM] = {
    text = "%s", button1 = YES or "Yes", button2 = NO or "No",
    OnAccept = function(self, data) if data and data.yes then data.yes() end end,
    OnCancel = function(self, data) if data and data.no then data.no() end end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopupDialogs[PROMPT] = {
    text = "%s", button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel", hasEditBox = true, maxLetters = 64,
    OnShow = function(self, data)
      local e = editBox(self)
      if e then
        e:SetText(data and data.default or "")
        if data and data.maxLetters then e:SetMaxLetters(data.maxLetters) end
        e:HighlightText()
        e:SetFocus()
      end
    end,
    OnAccept = function(self, data)
      local e = editBox(self)
      if data and data.fn then data.fn(e and e:GetText() or "") end
    end,
    EditBoxOnEnterPressed = function(self, data)
      local d = self:GetParent()
      if data and data.fn then data.fn(self:GetText() or "") end
      d:Hide()
    end,
    EditBoxOnEscapePressed = function(self) self:GetParent():Hide() end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
end

function W.Confirm(text, onYes, onNo)
  ensure()
  return StaticPopup_Show(CONFIRM, text, nil, { yes = onYes, no = onNo })
end

function W.Prompt(text, default, onAccept, maxLetters)
  ensure()
  return StaticPopup_Show(PROMPT, text, nil, { default = default, fn = onAccept, maxLetters = maxLetters })
end
