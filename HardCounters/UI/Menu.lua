-- Menu: a small popup menu of our own (right-click on a board tile or strip, the [+] reading picker, the minimap
-- button, a tab, a row of a list). Plain frames only: no dependence on the client's dropdown templates, which
-- differ between clients. One menu at a time; a click outside, Escape or a choice closes it. Every menu of Hard
-- Counters and its packs is this one (HC:ShowMenu), on the HUD and in the window alike.
--
--   ns.Menu.Show(anchorFrame, { { text = "Scope", sub = { ... } }, { text = "Remove", func = fn },
--     { text = "today (needs history)", disabled = true }, { text = "Run", checked = true, func = fn } })
--
-- Its look is Sword Coast's (2026-12-17; UI/Kit.lua): a hairline around it, rows 20 high, a small drawn caret for
-- a submenu (the game's fonts have no arrow), a destructive item (`danger = true`) in the bad colour. Its caption
-- (`title = true`) is not an item: in the heading's colour, a rule under it, and it does not light up under the
-- mouse (the user, 2026-12-17: "an inert entry that acts as its caption; it shouldn't be highlightable"). Nor does
-- a disabled item that a click does nothing to.
-- (2026-12-18, the first look) Two things changed. Its ground is the ground of what opened it (K.GroundOf: paper
-- over a paper tab, leather over a list, dark glass over a HUD board; leather where the opener has none): "popup
-- panels should probably follow the theme of their parent panels". And an item that is ticked or not (`checked`)
-- shows a box: the game's tick in it for true, empty for false. A filled square against a hollow one could not be
-- told apart without both in view: "a bit difficult to say which menu item is toggled on or off".
-- (0.7.4) Three things more, for menus whose items fall into groups: a hairline between them (`separator = true`), a
-- slider in a row (`slider = { min, max, step, get, set, suffix }`: the menu stays open while it is moved), and a
-- swatch at a row's right (`color`). Rows are placed by the height of what is above them, no longer by their number.
local ADDON, ns = ...

local Menu = {}
ns.Menu = Menu

local K = ns.Kit                                    -- (nil only on a client that has not read the TOC again)
local DEFAULT_GROUND = "leather"
local ground = DEFAULT_GROUND                       -- the open menu's
local ROW_H, PAD, MIN_W = K and K.M.pick or 20, 6, 140
local RULE_H = 9                                    -- a separator
local SLIDER_H, SLIDER_W, SLIDER_MENU_W = K and K.M.control + 4 or ROW_H, 140, 260   -- a slider's row, the slider, the menu
local SWATCH = 10
local levels = {}          -- [1] = the menu, [2] = an open submenu
local catcher              -- full-screen click catcher behind the menu

--- A role's colour on the menu's ground; the old dark menu's where the kit is not loaded.
local FALLBACK = { ground = { 0.06, 0.06, 0.08 }, rule = { 0.45, 0.45, 0.5 }, text = { 1, 1, 1 }, faint = { 0.5, 0.5, 0.5 },
  heading = { 1, 0.82, 0 }, bad = { 1, 0.38, 0.38 }, hover = { 1, 1, 1, 0.12 } }
local function color(role)
  if K then return K.Color(role, ground) end
  local c = FALLBACK[role] or FALLBACK.text
  return c[1], c[2], c[3], c[4] or 1
end

local PU = rawget(_G, "PixelUtil")
if type(PU) ~= "table" or type(PU.SetWidth) ~= "function" or type(PU.SetHeight) ~= "function" then PU = nil end
-- (through the kit where it is loaded: its lines have the game's pixel snapping off and can't vanish)
local function hairH(t)
  if K then return K.Hairline(t) end
  if PU then PU.SetHeight(t, 1, 1) else t:SetHeight(1) end
end
local function hairW(t)
  if K then return K.Hairline(t, false) end
  if PU then PU.SetWidth(t, 1, 1) else t:SetWidth(1) end
end

local sliding              -- the slider that moved last: while it is dragged, no other row answers the pointer

local function run(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok and ns.Error then ns.Error(err) end
end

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
--- The ground of the menu that is open (or was last): "leather", "parchment" or "glass".
function Menu.Ground() return ground end

local pool = {}
local function frameFor(level)
  local f = pool[level]
  if f then return f end
  f = CreateFrame("Frame", "HardCountersMenu" .. level, UIParent)
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:SetFrameLevel(10 + level * 5)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  -- a hairline around it: over the game world a dark menu with no edge has no outline at all
  f.edges = {}
  for i = 1, 4 do f.edges[i] = f:CreateTexture(nil, "BORDER") end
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
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints()
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.text:SetJustifyH("LEFT")
  if b.text.SetWordWrap then b.text:SetWordWrap(false) end
  if K then
    -- the mark of an item that is ticked or not: a box, the game's tick in it while on
    b.tick = K.Tick(b, ground)
    b.tick:SetPoint("LEFT", 1, 0)
  else
    b.check = b:CreateTexture(nil, "OVERLAY")
    b.check:SetSize(8, 8)
    b.check:SetPoint("LEFT", 2, 0)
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
  end
  -- the submenu caret: four hairlines side by side, each shorter than the last (the game's fonts have no arrow)
  b.arrow = CreateFrame("Frame", nil, b)
  b.arrow:SetSize(4, 7)
  b.arrow:SetPoint("RIGHT", -2, 0)
  b.arrow.lines = {}
  local last
  for n = 1, 4 do
    local t = b.arrow:CreateTexture(nil, "OVERLAY")
    if last then t:SetPoint("LEFT", last, "RIGHT", 0, 0) else t:SetPoint("LEFT", b.arrow, "LEFT", 0, 0) end
    t:SetHeight(9 - 2 * n)
    hairW(t)
    b.arrow.lines[n] = t
    last = t
  end
  -- the rule under a caption, or the whole of a separator
  b.rule = b:CreateTexture(nil, "ARTWORK")
  hairH(b.rule)
  f.rows[i] = b
  return b
end

-- a menu frame and a row in the open menu's ground (a frame and its rows are reused by the next menu, which may
-- open over another ground)
local function paintFrame(f)
  local r, g, b = color("ground")
  f.bg:SetColorTexture(r, g, b, 0.97)
  for i = 1, 4 do f.edges[i]:SetColorTexture(color("rule")) end
  f.kitGround = K and ground or nil
end

local function paintRow(b)
  if b.kitGround == ground then return end
  b.kitGround = ground
  b.hl:SetColorTexture(color("hover"))
  if K then
    K.Face(b.text, "body", ground)
    b.tick:SetGround(ground)
  else
    b.check:SetColorTexture(color("text"))
  end
  for n = 1, 4 do b.arrow.lines[n]:SetColorTexture(color("text")) end
  b.rule:SetColorTexture(color("rule"))
end

--- Does a click on this item do something: not a caption, a separator or a slider's row, and not a disabled item
--- with nothing to say.
local function acts(item)
  if item.title or item.separator or item.slider then return false end
  if item.disabled and not item.onDisabled then return false end
  return true
end
Menu.Acts = acts

--- The items a menu draws: a separator with nothing over it, nothing under it or another next to it is left out (a
--- group with no item that applies now leaves none behind).
local function drawn(items)
  local out = {}
  for _, item in ipairs(items) do
    if not (item.separator and (#out == 0 or out[#out].separator)) then out[#out + 1] = item end
  end
  if #out > 0 and out[#out].separator then out[#out] = nil end
  return out
end

-- a row's colour: { r, g, b, a }, or { get = function() return r, g, b, a end } (a table from it will do); nil: none
local function colorOf(c)
  if type(c) ~= "table" then return nil end
  if type(c.get) ~= "function" then return c[1], c[2], c[3], c[4] end
  local ok, r, g, b, a = pcall(c.get)
  if not ok then
    if ns.Error then ns.Error(r) end
    return nil
  end
  if type(r) == "table" then return r[1], r[2], r[3], r[4] end
  return r, g, b, a
end

-- the swatch at a row's right (left of the caret where the row has one)
local function paintSwatch(b, item)
  local s = b.swatch
  local r, g, bl, a = colorOf(item.color)
  if type(r) ~= "number" then
    if s then s:Hide() end
    return false
  end
  if not s then
    s = CreateFrame("Frame", nil, b)
    s:SetSize(SWATCH, SWATCH)
    s.fill = s:CreateTexture(nil, "ARTWORK")
    s.fill:SetAllPoints()
    if K then s.edges = K.Edges(s, s, "OVERLAY") end
    b.swatch = s
  end
  s.fill:SetColorTexture(r, g or 0, bl or 0, a or 1)
  if s.edges then K.PaintEdges(s.edges, color("rule")) end
  s:ClearAllPoints()
  s:SetPoint("RIGHT", item.sub and -12 or -2, 0)
  s:Show()
  return true
end

local function sliderValue(item)
  local get = item.slider.get
  local ok, v = pcall(get or function() end)
  if not ok then
    if ns.Error then ns.Error(v) end
    v = nil
  end
  return type(v) == "number" and v or item.slider.min or 0
end

local function sliderTip(s)
  local item = s.kitItem
  if not item then return nil end
  local L = ns.L
  return { title = item.text or "", kind = L["Slider"], state = L["Now: %s"]:format(s:Text()), text = item.tip, anchor = "ANCHOR_RIGHT",
    warn = item.disabled and L["It can't be changed now."] or nil,
    hints = not item.disabled and { L["Drag it, or turn the mouse wheel over it."], L["Type a number, then Enter."] } or nil }
end

-- the slider in a row: one a ground, made when a menu on that ground first wants it there
local function rowSlider(b, item, level)
  b.sliders = b.sliders or {}
  local s = b.sliders[ground]
  if not s then
    s = K.Slider(b, sliderTip, { width = SLIDER_W, ground = ground })
    s:SetPoint("RIGHT", b, "RIGHT", -2, 0)
    -- the pointer may come straight onto its parts: a submenu open beside another row closes, as over any row
    for _, part in ipairs({ s, s.track, s.field }) do
      local enter = part:GetScript("OnEnter")
      part:SetScript("OnEnter", function(self)
        if sliding and sliding.dragging then return end
        hideFrom(s.kitLevel + 1)
        if enter then enter(self) end
      end)
    end
    b.sliders[ground] = s
  end
  s.kitItem, s.kitLevel = item, level
  local d = item.slider
  s:Setup({ min = d.min, max = d.max, step = d.step, suffix = d.suffix, value = sliderValue(item),
    onChange = function(v, final)
      sliding = s
      if d.set then run(d.set, v, final) end
    end })
  s:SetUsable(not item.disabled)
  s:Show()
end

-- how much of a row's right end its text leaves free, by what is drawn there
local function rightOf(item, swatch)
  if item.slider and K then return SLIDER_W + 10 end
  return swatch and (item.sub and 28 or 18) or 12
end

local show
local function fill(level, anchor, items, side)
  items = drawn(items)
  local f = frameFor(level)
  paintFrame(f)
  local w, y = MIN_W, PAD
  for i, item in ipairs(items) do
    local b = row(f, i)
    paintRow(b)
    -- (a row is used again by the next menu, for an item of any kind: everything a kind draws is set or hidden here)
    local h = item.separator and RULE_H or (item.slider and SLIDER_H or ROW_H)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", PAD, -y)
    b:SetPoint("TOPRIGHT", -PAD, -y)
    b:SetHeight(h)
    y = y + h
    if b.sliders then for _, s in pairs(b.sliders) do s:Hide() end end
    local swatch = paintSwatch(b, item)
    local right = rightOf(item, swatch)
    b.text:ClearAllPoints()
    b.text:SetPoint("LEFT", 18, 0)
    b.text:SetPoint("RIGHT", -right, 0)
    local text = item.separator and "" or item.text or ""
    if item.slider then
      if K then rowSlider(b, item, level)
      else text = text .. "  " .. tostring(sliderValue(item)) .. (item.slider.suffix or "") end
      w = math.max(w, SLIDER_MENU_W)
    end
    b.text:SetText(text)
    local tw = b.text.GetStringWidth and b.text:GetStringWidth() or 0
    if type(tw) == "number" then w = math.max(w, tw + 28 + right) end
    local ticks = item.checked ~= nil and not (item.title or item.separator or item.slider)
    if b.tick then
      b.tick:SetShown(ticks)
      if ticks then b.tick:Set(item.checked and true or false, item.disabled and true or false) end
    else
      b.check:SetShown(ticks and item.checked and true or false)
      b.box:SetShown(item.checked == false and ticks)
    end
    b.arrow:SetShown(item.sub ~= nil)
    b.rule:ClearAllPoints()
    if item.separator then
      b.rule:SetPoint("LEFT", 0, 0)
      b.rule:SetPoint("RIGHT", 0, 0)
    else
      b.rule:SetPoint("BOTTOMLEFT", 0, 1)
      b.rule:SetPoint("BOTTOMRIGHT", 0, 1)
    end
    b.rule:SetShown((item.title or item.separator) and true or false)
    -- only what a click or a hover does something to lights up: a caption and a dead item stay still
    b.hl:SetShown(acts(item) or (item.sub ~= nil and not item.disabled))
    if item.title then b.text:SetTextColor(color("heading"))
    elseif item.disabled then b.text:SetTextColor(color("faint"))
    elseif item.danger then b.text:SetTextColor(color("bad"))
    else b.text:SetTextColor(color("text")) end
    b:SetScript("OnEnter", function(self)
      if item.separator or (sliding and sliding.dragging) then return end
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
      if item.title or item.sub or item.separator or item.slider then return end
      if item.disabled and not item.onDisabled then return end
      -- a checkbox in a list of them (the Filters menu): the menu stays up and redraws from its builder
      if item.keepOpen and level == 1 then
        if item.func then run(item.func) end
        if Menu.builder then fill(1, anchor, Menu.builder()) end
        return
      end
      Menu.Hide()
      local fn = item.disabled and item.onDisabled or item.func
      if fn then run(fn) end
    end)
    b:Show()
  end
  for i = #items + 1, #f.rows do f.rows[i]:Hide() end
  f:SetSize(w, y + PAD)
  f:ClearAllPoints()
  if side == "RIGHT" then f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 2, PAD)
  else f:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2) end
  f:Show()
  levels[level] = f
end
show = fill

--- Show a menu under `anchor` (a frame). items: { text, func, disabled, onDisabled, checked (true: a ticked box;
--- false: an empty one), title (the menu's caption: not an item), danger (a destructive item), tip, sub, keepOpen },
--- or a function returning them: then a keepOpen item's click runs it and the menu redraws in place. (0.7.4)
--- { separator = true } is a hairline between two groups; `slider = { min, max, step, get, set(v, final), suffix }` puts
--- a slider in the item's row, live while it is dragged, and the menu stays open; `color = { r, g, b, a }` or
--- `{ get = fn }` is a swatch at the row's right. The menu takes the ground of `anchor` (the kit's K.GroundOf),
--- leather where it has none.
function Menu.Show(anchor, items)
  Menu.Hide()
  Menu.builder = type(items) == "function" and items or nil
  if Menu.builder then items = Menu.builder() end
  if type(items) ~= "table" or #items == 0 then return end
  ground = K and K.GroundOf(anchor) or DEFAULT_GROUND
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
