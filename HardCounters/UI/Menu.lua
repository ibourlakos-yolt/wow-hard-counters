-- Menu: a small popup menu of our own (right-click on a board tile or strip, the [+] reading picker, the minimap
-- button, a tab, a row of a list). Plain frames only: no dependence on the client's dropdown templates, which
-- differ between clients. One menu at a time; a click outside, Escape or a choice closes it. Every menu of Hard
-- Counters and its packs is this one (HC:ShowMenu), on the HUD and in the window alike.
--
--   ns.Menu.Show(anchorFrame, { { text = "Scope", sub = { ... } }, { text = "Remove", func = fn },
--     { text = "today (needs history)", disabled = true }, { text = "Run", checked = true, func = fn } })
--
-- Its look is Sword Coast's (2026-12-17; UI/Kit.lua): always leather, whatever it opens over (a menu belongs to no
-- tab), a brass hairline around it, rows 20 high, a filled square for a tick and a hollow one for an item that is
-- unticked (`checked = false`), a small drawn caret for a submenu (the game's fonts have no arrow), a destructive
-- item (`danger = true`) in the bad colour. Its caption (`title = true`) is not an item: gold, a rule under it,
-- and it does not light up under the mouse (the user, 2026-12-17: "an inert entry that acts as its caption; it
-- shouldn't be highlightable"). Nor does a disabled item that a click does nothing to.
local ADDON, ns = ...

local Menu = {}
ns.Menu = Menu

local K = ns.Kit                                    -- (nil only on a client that has not read the TOC again)
local GROUND = "leather"
local ROW_H, PAD, MIN_W = K and K.M.pick or 20, 6, 140
local levels = {}          -- [1] = the menu, [2] = an open submenu
local catcher              -- full-screen click catcher behind the menu

--- A role's colour on the menu's ground; the old dark menu's where the kit is not loaded.
local FALLBACK = { ground = { 0.06, 0.06, 0.08 }, rule = { 0.45, 0.45, 0.5 }, text = { 1, 1, 1 }, faint = { 0.5, 0.5, 0.5 },
  heading = { 1, 0.82, 0 }, bad = { 1, 0.38, 0.38 }, hover = { 1, 1, 1, 0.12 } }
local function color(role)
  if K then return K.Color(role, GROUND) end
  local c = FALLBACK[role] or FALLBACK.text
  return c[1], c[2], c[3], c[4] or 1
end

local PU = rawget(_G, "PixelUtil")
if type(PU) ~= "table" or type(PU.SetWidth) ~= "function" or type(PU.SetHeight) ~= "function" then PU = nil end
local function hairH(t) if PU then PU.SetHeight(t, 1, 1) else t:SetHeight(1) end end
local function hairW(t) if PU then PU.SetWidth(t, 1, 1) else t:SetWidth(1) end end

local function hideFrom(level)
  for i = #levels, level, -1 do
    local f = levels[i]
    if f then f:Hide() end
    levels[i] = nil
  end
  if level <= 1 and catcher then catcher:Hide() end
end

function Menu.Hide() hideFrom(1) end
function Menu.IsShown() return levels[1] ~= nil and levels[1]:IsShown() end

local pool = {}
local function frameFor(level)
  local f = pool[level]
  if f then return f end
  f = CreateFrame("Frame", "HardCountersMenu" .. level, UIParent)
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:SetFrameLevel(10 + level * 5)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  local r, g, b = color("ground")
  bg:SetColorTexture(r, g, b, 0.97)
  -- a brass hairline around it: over the game world a dark menu with no edge has no outline at all
  f.edges = {}
  for i = 1, 4 do
    local t = f:CreateTexture(nil, "BORDER")
    t:SetColorTexture(color("rule"))
    f.edges[i] = t
  end
  f.edges[1]:SetPoint("TOPLEFT"); f.edges[1]:SetPoint("TOPRIGHT"); hairH(f.edges[1])
  f.edges[2]:SetPoint("BOTTOMLEFT"); f.edges[2]:SetPoint("BOTTOMRIGHT"); hairH(f.edges[2])
  f.edges[3]:SetPoint("TOPLEFT"); f.edges[3]:SetPoint("BOTTOMLEFT"); hairW(f.edges[3])
  f.edges[4]:SetPoint("TOPRIGHT"); f.edges[4]:SetPoint("BOTTOMRIGHT"); hairW(f.edges[4])
  f.rows = {}
  f:Hide()
  if level == 1 then tinsert(UISpecialFrames, f:GetName()) end    -- Escape closes it
  f:SetScript("OnHide", function() if level == 1 then hideFrom(2); if catcher then catcher:Hide() end end end)
  pool[level] = f
  return f
end

local function row(f, i)
  local b = f.rows[i]
  if b then return b end
  b = CreateFrame("Button", nil, f)
  b:SetHeight(ROW_H)
  b:SetPoint("TOPLEFT", PAD, -PAD - (i - 1) * ROW_H)
  b:SetPoint("TOPRIGHT", -PAD, -PAD - (i - 1) * ROW_H)
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints()
  b.hl:SetColorTexture(color("hover"))
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  if K then K.Face(b.text, "body", GROUND) end
  b.text:SetPoint("LEFT", 16, 0)
  b.text:SetPoint("RIGHT", -12, 0)
  b.text:SetJustifyH("LEFT")
  if b.text.SetWordWrap then b.text:SetWordWrap(false) end
  -- the mark: a filled square for a ticked item, a hollow one for an unticked item of a list of ticks
  b.check = b:CreateTexture(nil, "OVERLAY")
  b.check:SetSize(8, 8)
  b.check:SetPoint("LEFT", 2, 0)
  b.check:SetColorTexture(color("text"))
  b.box = CreateFrame("Frame", nil, b)
  b.box:SetSize(8, 8)
  b.box:SetPoint("LEFT", 2, 0)
  for n = 1, 4 do
    local t = b.box:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(color("faint"))
    if n == 1 then t:SetPoint("TOPLEFT"); t:SetPoint("TOPRIGHT"); hairH(t)
    elseif n == 2 then t:SetPoint("BOTTOMLEFT"); t:SetPoint("BOTTOMRIGHT"); hairH(t)
    elseif n == 3 then t:SetPoint("TOPLEFT"); t:SetPoint("BOTTOMLEFT"); hairW(t)
    else t:SetPoint("TOPRIGHT"); t:SetPoint("BOTTOMRIGHT"); hairW(t) end
  end
  -- the submenu caret: four hairlines side by side, each shorter than the last (the game's fonts have no arrow)
  b.arrow = CreateFrame("Frame", nil, b)
  b.arrow:SetSize(4, 7)
  b.arrow:SetPoint("RIGHT", -2, 0)
  local last
  for n = 1, 4 do
    local t = b.arrow:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(color("text"))
    if last then t:SetPoint("LEFT", last, "RIGHT", 0, 0) else t:SetPoint("LEFT", b.arrow, "LEFT", 0, 0) end
    t:SetHeight(9 - 2 * n)
    hairW(t)
    last = t
  end
  -- the rule under a caption
  b.rule = b:CreateTexture(nil, "ARTWORK")
  b.rule:SetPoint("BOTTOMLEFT", 0, 1)
  b.rule:SetPoint("BOTTOMRIGHT", 0, 1)
  hairH(b.rule)
  b.rule:SetColorTexture(color("rule"))
  f.rows[i] = b
  return b
end

--- Does a click on this item do something: not a caption, and not a disabled item with nothing to say.
local function acts(item)
  if item.title then return false end
  if item.disabled and not item.onDisabled then return false end
  return true
end
Menu.Acts = acts

local show
local function fill(level, anchor, items, side)
  local f = frameFor(level)
  local w = MIN_W
  for i, item in ipairs(items) do
    local b = row(f, i)
    b.text:SetText(item.text or "")
    local tw = b.text.GetStringWidth and b.text:GetStringWidth() or 0
    if type(tw) == "number" and tw + 40 > w then w = tw + 40 end
    b.check:SetShown(item.checked and true or false)
    b.box:SetShown(item.checked == false and not item.title)
    b.arrow:SetShown(item.sub ~= nil)
    b.rule:SetShown(item.title and true or false)
    -- only what a click or a hover does something to lights up: a caption and a dead item stay still
    b.hl:SetShown(acts(item) or (item.sub ~= nil and not item.disabled))
    if item.title then b.text:SetTextColor(color("heading"))
    elseif item.disabled then b.text:SetTextColor(color("faint"))
    elseif item.danger then b.text:SetTextColor(color("bad"))
    else b.text:SetTextColor(color("text")) end
    b:SetScript("OnEnter", function(self)
      hideFrom(level + 1)
      if item.sub and not item.disabled then show(level + 1, self, item.sub, "RIGHT") end
      if item.tip and GameTooltip then
        if K then
          K.ShowTip(self, { title = item.text or "", text = item.tip, anchor = "ANCHOR_RIGHT" })
        else
          GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
          GameTooltip:SetText(item.tip, 1, 1, 1, 1, true)
          GameTooltip:Show()
        end
      end
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:SetScript("OnClick", function()
      if item.title or item.sub then return end
      if item.disabled and not item.onDisabled then return end
      -- a checkbox in a list of them (the Filters menu): the menu stays up and redraws from its builder
      if item.keepOpen and level == 1 then
        if item.func then
          local ok, err = pcall(item.func)
          if not ok and ns.Error then ns.Error(err) end
        end
        if Menu.builder then fill(1, anchor, Menu.builder()) end
        return
      end
      Menu.Hide()
      local fn = item.disabled and item.onDisabled or item.func
      if fn then
        local ok, err = pcall(fn)
        if not ok and ns.Error then ns.Error(err) end
      end
    end)
    b:Show()
  end
  for i = #items + 1, #f.rows do f.rows[i]:Hide() end
  f:SetSize(w, #items * ROW_H + 2 * PAD)
  f:ClearAllPoints()
  if side == "RIGHT" then f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 2, PAD)
  else f:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2) end
  f:Show()
  levels[level] = f
end
show = fill

--- Show a menu under `anchor` (a frame). items: { text, func, disabled, onDisabled, checked (true: a filled mark;
--- false: a hollow one), title (the menu's caption: not an item), danger (a destructive item), tip, sub, keepOpen },
--- or a function returning them: then a keepOpen item's click runs it and the menu redraws in place.
function Menu.Show(anchor, items)
  Menu.Hide()
  Menu.builder = type(items) == "function" and items or nil
  if Menu.builder then items = Menu.builder() end
  if type(items) ~= "table" or #items == 0 then return end
  if not catcher then
    catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(1)
    catcher:RegisterForClicks("AnyUp")
    catcher:SetScript("OnClick", function() Menu.Hide() end)
  end
  catcher:Show()
  fill(1, anchor, items)
end

--- (0.5.0, public) The same menu for a pack's own window: HardCounters:ShowMenu(anchor, items) (docs/API.md §7).
function ns.HC:ShowMenu(anchor, items) Menu.Show(anchor, items) end
