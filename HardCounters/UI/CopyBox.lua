-- CopyBox: a text box that selects everything on show, for Ctrl+A, Ctrl+C (WoW has no clipboard API).
-- (0.5.0) Nothing of ours opens it any more: the report is the Problems & Feedback tab (UI/ReportTab.lua) and text to
-- copy shows in the browser's detail pane (Browser's ShowText). It stays for other authors, through the bridge for a
-- Diagnostics newer than its core. Built without templates beyond the standard close button and scroll frame, which
-- exist on every client.
local ADDON, ns = ...

local box

local function build()
  local f = CreateFrame("Frame", "HardCountersCopyBox", UIParent)
  f:SetSize(640, 420)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetClampedToScreen(true)

  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.05, 0.05, 0.07, 0.92)

  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", 12, -10)

  f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.hint:SetPoint("BOTTOMLEFT", 12, 8)
  f.hint:SetText(ns.L["Ctrl+A, Ctrl+C to copy. Esc closes."])

  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)

  local scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -32)
  scroll:SetPoint("BOTTOMRIGHT", -32, 26)

  local edit = CreateFrame("EditBox", nil, scroll)
  edit:SetMultiLine(true)
  edit:SetMaxLetters(0)
  edit:SetAutoFocus(false)
  edit:SetFontObject(ChatFontNormal)
  edit:SetWidth(580)
  edit:SetScript("OnEscapePressed", function() f:Hide() end)
  edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  edit:SetScript("OnMouseUp", function(self) self:HighlightText() end)
  -- keep the text as given: typing into the box doesn't change what gets copied
  edit:SetScript("OnTextChanged", function(self, userInput)
    if userInput and f.text then self:SetText(f.text); self:HighlightText() end
  end)
  scroll:SetScrollChild(edit)
  f.edit = edit

  -- resizable, BlizzMove-aware, remembered (ns.Widgets loads after this file, but before anything shows the box)
  ns.Widgets.Remember(f, "copyBox", 360, 200, function(self) edit:SetWidth(math.max(self:GetWidth() - 60, 100)) end)
  tinsert(UISpecialFrames, "HardCountersCopyBox")
  return f
end

---------------------------------------------------------------------------
-- (2026-12-18, the first look: the dark box over What's new's paper. The user: "popup panels should probably
-- follow the theme of their parent panels".) Asked for from a Sword Coast tab (`opener`: the control that opened
-- it), the box is a kit dialog on that tab's ground, one per ground. Asked for with no opener (Diagnostics, another
-- author through the bridge) it is the plain box above, which stays as bare as it is.
---------------------------------------------------------------------------

local kitBoxes = {}

local function buildKit(K, ground)
  local L = ns.L
  local f = K.Dialog("HardCountersCopyBox" .. ground, { width = 560, height = 190, ground = ground })
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
  local p, M = f.inside, K.M
  f.hint = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  K.Face(f.hint, "body", ground)
  f.hint:SetTextColor(K.Color("faint", ground))
  f.hint:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", M.margin, M.margin + 4)
  f.hint:SetText(L["Ctrl+A, Ctrl+C to copy. Esc closes."])
  f.done = K.Action(p, L["Close"], { title = L["Close"], text = L["Close this box (Escape does too)."] },
    function() f:Hide() end, { ground = ground, width = 80 })
  f.done:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -M.margin, M.margin)
  local well = CreateFrame("Frame", nil, p)
  well:SetPoint("TOPLEFT", p, "TOPLEFT", M.margin, -M.margin)
  well:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -M.margin, M.margin + M.control + M.gap)
  local fill = well:CreateTexture(nil, "BACKGROUND")
  fill:SetAllPoints()
  fill:SetColorTexture(K.Color("field", ground))
  local r, g, b = K.Color("rule", ground)
  K.PaintEdges(K.Edges(well, well, "BORDER"), r, g, b, 1)
  local scroll = CreateFrame("ScrollFrame", nil, well)
  scroll:SetPoint("TOPLEFT", well, "TOPLEFT", 6, -6)
  scroll:SetPoint("BOTTOMRIGHT", well, "BOTTOMRIGHT", -16, 6)
  local bar = K.Scroll(well, function(off) scroll:SetVerticalScroll(off) end, { ground = ground })
  bar:SetPoint("TOPRIGHT", well, "TOPRIGHT", -2, -2)
  bar:SetPoint("BOTTOMRIGHT", well, "BOTTOMRIGHT", -2, 2)
  local function scrollTo(off)
    local range = scroll.GetVerticalScrollRange and scroll:GetVerticalScrollRange() or 0
    if type(range) ~= "number" then range = 0 end
    off = math.max(0, math.min(off, range))
    scroll:SetVerticalScroll(off)
    bar:SetRange(range)
    bar:SetOffset(off)
  end
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(sf, delta)
    local at = sf.GetVerticalScroll and sf:GetVerticalScroll() or 0
    scrollTo((type(at) == "number" and at or 0) - (delta or 0) * 48)
  end)
  scroll:SetScript("OnScrollRangeChanged", function() scrollTo(0) end)
  local edit = CreateFrame("EditBox", nil, scroll)
  edit:SetMultiLine(true)
  edit:SetMaxLetters(0)
  edit:SetAutoFocus(false)
  edit:SetFontObject(ChatFontNormal)
  edit:SetTextColor(K.Color("text", ground))
  edit:SetWidth(560 - 2 * M.margin - 44)
  edit:SetScript("OnEscapePressed", function() f:Hide() end)
  edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  edit:SetScript("OnMouseUp", function(self) self:HighlightText() end)
  -- keep the text as given: typing into the box doesn't change what gets copied
  edit:SetScript("OnTextChanged", function(self, userInput)
    if userInput and f.text then self:SetText(f.text); self:HighlightText() end
  end)
  scroll:SetScrollChild(edit)
  f.edit, f.scroll, f.bar = edit, scroll, bar
  f.title = { SetText = function(_, s) f:SetDialogTitle(s) end }       -- (the plain box's field, by the same name)
  return f
end

--- A box holding `text`, all selected, to copy with Ctrl+C. `opener` (optional): the control that asked; the box
--- takes its ground. Returns the box.
function ns.ShowCopyBox(title, text, opener)
  local K = ns.Kit
  local ground = K and opener and K.GroundOf(opener) or nil
  if ground then
    local kb = kitBoxes[ground]
    if not kb then kb = buildKit(K, ground); kitBoxes[ground] = kb end
    kb.title:SetText(title or ns.L["Hard Counters"])
    kb.text = text or ""
    kb.edit:SetText(kb.text)
    kb:Show()
    kb:Raise()
    kb.edit:SetFocus()
    kb.edit:HighlightText()
    return kb
  end
  box = box or build()
  box.title:SetText(title or ns.L["Hard Counters"])
  box.text = text or ""
  box.edit:SetText(box.text)
  box:Show()
  box.edit:SetFocus()
  box.edit:HighlightText()
end
