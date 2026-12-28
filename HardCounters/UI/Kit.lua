-- The Sword Coast kit (2026-12-17, proposal "Sword Coast", step 1): the character sheet's look made the rule for
-- every tab but Options and Diagnostics (those keep UI/Widgets.lua: the "Blizzard" theme). The user: "give the whole
-- Hard Counters window one look and feel, taken from the character sheet."
--
--   three grounds   "parchment" for pages you read, "leather" for lists you work in, "glass" for what sits over the
--                   game world (the HUD boards and what opens from them). A component names a ROLE
--                   (text, faint, rule, good ...); the ground gives the colour.
--   two faces       the quest log's display face for headings and boxed numbers, the game's text face for the rest
--                   (always taken from the game's font objects: a client in another language keeps its own).
--   measures        K.M: margin 12, gap 6, pad 8, cap 16, a row to read 17, a row to click 20, a control 22; every
--                   edge and rule one pixel at any scale (PixelUtil).
--   a page          K.Ground(frame, ground) paints the ground and returns a page drawn in immediate mode: Begin,
--                   draw what applies, Finish (what was not drawn is hidden: the rest closes up).
--   five controls   told apart by shape: Action (a filled plate), Toggle (a pill with a box: ticked is on),
--                   MenuButton (a field with a caret), Tabs (joined, filled when selected), Link (underlined, ">>").
--                   Each REQUIRES a tooltip: one made without is counted (K.untipped) and logged. Beside them the
--                   fields you fill: Field, Search and, since 0.7.4, Slider (a number), Swatch (a colour) and
--                   ItemSlot (an item, dropped on it).
--   a rail          K.Rail: the tabs of a whole window as a list down its side, in groups (0.7.2).
--   one tooltip     K.Tip: title white, what it is and its state (green on, grey off), description gold, where the
--                   number comes from as pairs, can't in red, caution amber, what a click does in green.
--
-- Public: HardCounters:Kit() returns this table (docs/API.md §10); HardCounters:Supports("kit"). Plain frames and
-- colour textures, no template, no art file. `/hc kit` (not listed) opens the pattern page: every part on both
-- grounds at the window's scale, where a look is judged before a tab is moved onto it.
-- luacheck: no max line length (the pattern page's prose: one sentence, one string)
local ADDON, ns = ...   -- luacheck: ignore 211

local HC = ns.HC
local rawget, type, pairs, ipairs, tostring = rawget, type, pairs, ipairs, tostring
local floor, ceil, max, min, format = math.floor, math.ceil, math.max, math.min, string.format

local K = {}
ns.Kit = K
K.untipped = 0                               -- controls made without a tooltip (tests; each is logged once)

---------------------------------------------------------------------------
-- Tokens: roles by ground, styles, measures
---------------------------------------------------------------------------

local GROUNDS = {
  parchment = {
    ground = { 0.87, 0.79, 0.62 }, field = { 0.93, 0.87, 0.73 }, trough = { 0.76, 0.67, 0.49 },
    text = { 0.18, 0.11, 0.04 }, faint = { 0.46, 0.38, 0.26 }, rule = { 0.36, 0.25, 0.12 },
    heading = { 0.18, 0.11, 0.04 }, name = { 0.36, 0.10, 0 },
    good = { 0.10, 0.36, 0.10 }, bad = { 0.55, 0.08, 0.05 }, caution = { 0.62, 0.44, 0.10 },
    fill = { 0.36, 0.25, 0.12 }, full = { 0.62, 0.44, 0.10 },             -- a bar, and a bar that is full
    plate = { 0.13, 0.08, 0.05 }, plateText = { 1, 0.82, 0 },             -- an action: leather with a gold label
    danger = { 0.55, 0.08, 0.05 }, dangerText = { 0.93, 0.87, 0.73 },
    picked = { 0.36, 0.25, 0.12 }, pickedText = { 0.93, 0.87, 0.73 },     -- the selected tab
    select = { 0.36, 0.25, 0.12, 0.14 }, hover = { 0.36, 0.25, 0.12, 0.12 },
    shadow = false,
  },
  leather = {
    ground = { 0.13, 0.08, 0.05 }, field = { 0.19, 0.13, 0.08 }, trough = { 0.08, 0.05, 0.03 },
    text = { 0.93, 0.87, 0.73 }, faint = { 0.72, 0.62, 0.42 }, rule = { 0.62, 0.44, 0.10 },
    heading = { 1, 0.82, 0 }, name = { 1, 0.82, 0 },
    good = { 0.38, 1, 0.38 }, bad = { 1, 0.38, 0.38 }, caution = { 1, 0.75, 0.10 },
    fill = { 1, 0.82, 0 }, full = { 0.38, 1, 0.38 },
    plate = { 0.62, 0.44, 0.10 }, plateText = { 0.13, 0.08, 0.05 },       -- an action: brass with a dark label
    danger = { 0.55, 0.08, 0.05 }, dangerText = { 0.93, 0.87, 0.73 },
    picked = { 0.62, 0.44, 0.10 }, pickedText = { 0.13, 0.08, 0.05 },
    select = { 1, 0.82, 0, 0.18 }, hover = { 1, 1, 1, 0.08 },
    shadow = true,
  },
  -- (2026-12-18, the user: "we essentially host a third theme which is the more lightweight theme of the on-hud
  -- elements ... call it dark glass") what sits over the game world: the HUD boards and what opens from them. Cold
  -- and near black so the world's colours stay the world's, white text, gold only where something is named or lit;
  -- seen through (alpha) where a ground is painted. Its values are the ones the boards have had since 0.3.
  glass = {
    ground = { 0.04, 0.04, 0.06 }, field = { 0.11, 0.11, 0.14 }, trough = { 0.01, 0.01, 0.02 },
    text = { 1, 1, 1 }, faint = { 0.70, 0.70, 0.74 }, rule = { 0.45, 0.45, 0.50 },
    heading = { 1, 0.82, 0 }, name = { 1, 0.82, 0 },
    good = { 0.38, 1, 0.38 }, bad = { 1, 0.38, 0.38 }, caution = { 1, 0.75, 0.10 },
    fill = { 1, 0.82, 0 }, full = { 0.38, 1, 0.38 },
    plate = { 0.25, 0.19, 0.03 }, plateText = { 1, 0.82, 0 },             -- an action: the edit chrome's dark gold
    danger = { 0.45, 0.07, 0.05 }, dangerText = { 1, 1, 1 },
    picked = { 1, 0.82, 0 }, pickedText = { 0.04, 0.04, 0.06 },
    select = { 1, 0.82, 0, 0.18 }, hover = { 1, 1, 1, 0.08 },
    shadow = true, alpha = 0.92,
  },
}
K.GROUNDS = { "parchment", "leather", "glass" }
K.ROLES = { "ground", "field", "trough", "text", "faint", "rule", "heading", "name", "good", "bad", "caution",
  "fill", "full", "plate", "plateText", "danger", "dangerText", "picked", "pickedText", "select", "hover" }

-- display: the quest log's title face; text: the game's own. `base`: the font object a string is made from.
local STYLES = {
  name = { face = "QuestTitleFont", base = "GameFontNormalLarge", size = 26, h = 30 },
  num = { face = "QuestTitleFont", base = "GameFontNormalLarge", size = 24, h = 28 },
  mid = { face = "QuestTitleFont", base = "GameFontNormalLarge", size = 17, h = 20 },
  head = { face = "QuestTitleFont", base = "GameFontNormalLarge", size = 14, h = 16 },
  -- (a number shown as the HUD shows it, in a window: a card of the Boards tab. The HUD is the game's text face)
  value = { face = "GameFontNormal", base = "GameFontHighlightLarge", size = 16, h = 18 },
  prose = { face = "GameFontNormal", base = "GameFontHighlight", size = 12, h = 14, spacing = 3 },
  body = { face = "GameFontNormal", base = "GameFontHighlightSmall", size = 11, h = 13 },
  cap = { face = "GameFontNormal", base = "GameFontHighlightSmall", size = 10, h = 11 },
}
K.STYLES = { "name", "num", "mid", "head", "value", "prose", "body", "cap" }

-- The one palette of a mix (a number split by its parts: a bar in the HUD, a strip on a card): the parts in
-- order, then "other". Data colours, the same on every ground.
K.MIX = { { 1, 0.82, 0 }, { 0.25, 0.65, 1 }, { 0.38, 1, 0.38 }, { 1, 0.45, 0.3 }, { 0.75, 0.5, 1 } }
K.MIX_OTHER = { 0.55, 0.55, 0.55 }

K.M = { margin = 12, gap = 6, pad = 8, cap = 16, row = 17, pick = 20, control = 22 }
local M = K.M

local function groundOf(g) return GROUNDS[g] and g or "parchment" end

--- A role's colour on a ground: r, g, b, a. An unknown role is the ground's text.
function K.Color(role, ground)
  local G = GROUNDS[groundOf(ground)]
  local c = G[role]
  if type(c) ~= "table" then c = G.text end
  return c[1], c[2], c[3], c[4] or 1
end

--- The same as a colour code for a font string: "|cff5c1a00". Close it with "|r".
function K.Code(role, ground)
  local r, g, b = K.Color(role, ground)
  return format("|cff%02x%02x%02x", floor(r * 255 + 0.5), floor(g * 255 + 0.5), floor(b * 255 + 0.5))
end

--- The size and line height of a style, or nil.
function K.Style(style)
  local st = STYLES[style]
  if not st then return nil end
  return st.size, st.h
end

-- a colour given as a role's name, a table of our own ({ r, g, b }: a spell school, an item's quality), or nothing
local function rgba(G, c, fallback)
  if type(c) == "string" then c = G[c] end
  if type(c) ~= "table" then c = G[fallback or "text"] end
  return c[1], c[2], c[3], c[4] or 1
end

---------------------------------------------------------------------------
-- One pixel, whatever the scale (the sheet's first look, 2026-12-17: at the window's 1.08 a height of "1" came out
-- two pixels thick, one, or none)
---------------------------------------------------------------------------

local PU = rawget(_G, "PixelUtil")
if type(PU) ~= "table" or type(PU.SetSize) ~= "function" or type(PU.SetPoint) ~= "function"
  or type(PU.SetWidth) ~= "function" or type(PU.SetHeight) ~= "function" then
  PU = nil
end

-- (2026-12-18, the first look at steps 5 to 9: a toggle with no right edge, tabs with no line between them, a
-- hollow mark with no top.) A line one pixel thick was still drawn by the game's own snapping, which moves each
-- edge of a texture to the pixel grid by itself: where a control lands between two pixels the line's two edges
-- can snap to the same one, and it is gone (or to two apart: twice as thick). The sheet escaped it because a page
-- places everything on whole pixels; a control anchored by its caller does not. So every texture the kit makes
-- has that snapping off: the card then lights exactly the pixels whose centre the texture covers, which for one
-- pixel of thickness is always exactly one row.
local function unsnap(t)
  if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) end
  if t.SetTexelSnappingBias then t:SetTexelSnappingBias(0) end
  return t
end

local function solid(parent, layer) return unsnap(parent:CreateTexture(nil, layer)) end

-- every hairline made, so a change of scale can cut them to one pixel again (weak: a line dies with its frame)
local hairs = setmetatable({}, { __mode = "k" })

local function hairH(t) hairs[t] = "h"; if PU then PU.SetHeight(t, 1, 1) else t:SetHeight(1) end end
local function hairW(t) hairs[t] = "w"; if PU then PU.SetWidth(t, 1, 1) else t:SetWidth(1) end end

--- Cut every hairline to one pixel again: after the window's scale or the game's UI scale changed (a line keeps
--- the thickness it was given at the scale it was made in). The window calls it; a pack that scales a frame of
--- its own after building it does too.
function K.Resnap()
  for t, way in pairs(hairs) do
    if PU then
      if way == "h" then PU.SetHeight(t, 1, 1) else PU.SetWidth(t, 1, 1) end
    end
  end
end

local function sized(region, w, h) if PU then PU.SetSize(region, w, h, 1, 1) else region:SetSize(w, h) end end
local function at(region, parent, x, y)
  region:ClearAllPoints()
  if PU then PU.SetPoint(region, "TOPLEFT", parent, "TOPLEFT", x, -y)
  else region:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y) end
end

local function snapEdges(t) hairH(t[1]); hairH(t[2]); hairW(t[3]); hairW(t[4]) end

--- Four hairlines around a region, anchored to it.
local function edges(parent, region, layer)
  local t = {}
  for i = 1, 4 do t[i] = solid(parent, layer or "BORDER") end
  t[1]:SetPoint("TOPLEFT", region, "TOPLEFT", 0, 0); t[1]:SetPoint("TOPRIGHT", region, "TOPRIGHT", 0, 0)
  t[2]:SetPoint("BOTTOMLEFT", region, "BOTTOMLEFT", 0, 0); t[2]:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", 0, 0)
  t[3]:SetPoint("TOPLEFT", region, "TOPLEFT", 0, 0); t[3]:SetPoint("BOTTOMLEFT", region, "BOTTOMLEFT", 0, 0)
  t[4]:SetPoint("TOPRIGHT", region, "TOPRIGHT", 0, 0); t[4]:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", 0, 0)
  snapEdges(t)
  return t
end

local function paintEdges(t, r, g, b, a)
  for i = 1, 4 do t[i]:SetColorTexture(r, g, b, a or 1) end
end

local function showEdges(t, on)
  for i = 1, 4 do t[i]:SetShown(on) end
end

--- For a widget of a pack's own (an item slot): four hairlines around `region`, made on `parent`, one pixel each
--- at any scale; K.PaintEdges(edges, r, g, b[, a]) colours them. K.Hairline(texture, horizontal) makes one
--- texture a pixel high (or wide).
function K.Edges(parent, region, layer) return edges(parent, region, layer) end
function K.PaintEdges(t, r, g, b, a) paintEdges(t, r, g, b, a) end
function K.Hairline(texture, horizontal)
  unsnap(texture)
  if horizontal == false then hairW(texture) else hairH(texture) end
end

--- The ground something sits on: its own (a control, a page, a frame K.Ground painted, a HUD board), else the
--- nearest parent's; nil when none of them has one (a frame in the Blizzard theme). What a popup asks of the frame
--- that opened it: a menu, a dialog or a note takes its opener's ground (the user, 2026-12-18: "popup panels should
--- probably follow the theme of their parent panels").
function K.GroundOf(frame)
  for _ = 1, 16 do
    if type(frame) ~= "table" then return nil end
    local g = rawget(frame, "kitGround") or rawget(frame, "ground")
    if type(g) == "string" and GROUNDS[g] then return g end
    if type(frame.GetParent) ~= "function" then return nil end
    frame = frame:GetParent()
  end
  return nil
end

---------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------

--- Give a font string a style's face and size, and the ground's rule for shadows (none on parchment: ink has none;
--- the game's own on leather: light text on dark wants it). The colour is the ground's text.
function K.Face(fs, style, ground)
  local st = STYLES[style] or STYLES.body
  local G = GROUNDS[groundOf(ground)]
  local obj = rawget(_G, st.face)
  if type(obj) == "table" and type(obj.GetFont) == "function" then
    local ok, file = pcall(obj.GetFont, obj)
    if ok and type(file) == "string" then pcall(fs.SetFont, fs, file, st.size, "") end
  end
  if G.shadow then
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 0.8)
  else
    fs:SetShadowOffset(0, 0)
    fs:SetShadowColor(0, 0, 0, 0)
  end
  if st.spacing and fs.SetSpacing then fs:SetSpacing(st.spacing) end
  fs:SetTextColor(G.text[1], G.text[2], G.text[3])
  return fs
end

local function newText(parent, style, ground)
  local st = STYLES[style] or STYLES.body
  local base = rawget(_G, st.base) and st.base or "GameFontHighlightSmall"
  local fs = parent:CreateFontString(nil, "OVERLAY", base)
  K.Face(fs, style, ground)
  fs:SetWordWrap(false)
  return fs
end

--- (2026-12-19, the user: "when readings go secret we correctly grey them out; maybe we could add a watermark like
--- overlay to indicate that it is secret, but still keep the number and the tile name readable") The word SECRET,
--- faint and spaced, centred under what `holder` shows: on a tile, a card or a cell whose value the game hides in
--- combat (the reading's state "stale": the number is the last one read, greyed). Drawn in the ARTWORK layer, so
--- the value and the label (OVERLAY) stay on top and readable; never takes the mouse. on = false hides it. Returns
--- the font string once made (nil while it was never needed).
local SECRET_ALPHA = 0.30
function K.SecretMark(holder, on, ground)
  local m = holder and rawget(holder, "kitSecret")
  if not on then
    if m then m:Hide() end
    return m
  end
  if not holder then return nil end
  if not m then
    m = holder:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    K.Face(m, "cap", ground)
    m:SetText((ns.L and ns.L["S E C R E T"]) or "S E C R E T")
    m:SetPoint("CENTER", holder, "CENTER", 0, 0)
    m:SetWordWrap(false)
    holder.kitSecret = m
  end
  local c = GROUNDS[groundOf(ground)].faint
  m:SetTextColor(c[1], c[2], c[3], SECRET_ALPHA)
  m:Show()
  return m
end

---------------------------------------------------------------------------
-- The tooltip: one grammar (the game's own tooltip frame; its lines are ours)
---------------------------------------------------------------------------

local WHITE, GREY, GREEN, GOLD, RED, AMBER = { 1, 1, 1 }, { 0.5, 0.5, 0.5 }, { 0.1, 1, 0.1 }, { 1, 0.82, 0 },
  { 1, 0.13, 0.13 }, { 1, 0.75, 0.1 }
local CLICK = { 0, 1, 0 }

local function addEach(out, v, c, wrap)
  if type(v) == "string" then
    if v ~= "" then out[#out + 1] = { text = v, c = c, wrap = wrap } end
  elseif type(v) == "table" then
    for _, s in ipairs(v) do if type(s) == "string" and s ~= "" then out[#out + 1] = { text = s, c = c, wrap = wrap } end end
  end
end

--- The lines of a tooltip, in order: { { text, c = { r, g, b }, wrap, right } }.
--- spec = { title, kind ("Toggle"), state ("Now: on your HUD"), on (true, false, "warn"), text (the description),
---   rows = { { "label", "value" }, ... } (where its number comes from), warn (can't, off, needs: red), caution
---   (hidden in combat, an estimate: amber), hints = { "Click: ...", "Right-click: ..." } (or click, right, alt) }.
function K.TipLines(spec)
  local out = {}
  if type(spec) ~= "table" then return out end
  out[1] = { text = tostring(spec.title or ""), c = WHITE }
  local what = spec.kind and spec.state and (spec.kind .. ". " .. spec.state) or spec.kind or spec.state
  if what and what ~= "" then
    out[#out + 1] = { text = what, c = spec.on == true and GREEN or (spec.on == "warn" and AMBER or GREY), wrap = true }
  end
  addEach(out, spec.text, GOLD, true)
  if type(spec.rows) == "table" then
    for _, row in ipairs(spec.rows) do
      if type(row) == "table" and row[1] then
        -- (row.faint: a value not settled yet, as a reading cell draws it)
        out[#out + 1] = { text = tostring(row[1]), right = tostring(row[2] or ""), c = WHITE, rc = row.faint and GREY or nil }
      end
    end
  end
  addEach(out, spec.warn, RED, true)
  addEach(out, spec.caution, AMBER, true)
  addEach(out, spec.hints, CLICK, true)
  addEach(out, spec.click, CLICK, true)
  addEach(out, spec.right, CLICK, true)
  addEach(out, spec.alt, CLICK, true)
  return out
end

-- lines (K.TipLines) into a tooltip, from line `from` on
local function addLines(tt, lines, from)
  for i = from, #lines do
    local l = lines[i]
    local rc = l.rc or l.c
    if l.right and tt.AddDoubleLine then
      tt:AddDoubleLine(l.text, l.right, l.c[1], l.c[2], l.c[3], rc[1], rc[2], rc[3])
    else
      tt:AddLine(l.right and (l.text .. "  " .. l.right) or l.text, l.c[1], l.c[2], l.c[3], l.wrap)
    end
  end
end

--- Show the tooltip of `spec` at `owner` now (buttons above, rows and cells to the right: spec.anchor).
function K.ShowTip(owner, spec)
  local tt = rawget(_G, "GameTooltip")
  if type(tt) ~= "table" or type(spec) ~= "table" then return end
  -- a tooltip the game fills itself (an item, a spell): spec.custom(tooltip, owner)
  if type(spec.custom) == "function" then
    tt:SetOwner(owner, spec.anchor or "ANCHOR_RIGHT")
    spec.custom(tt, owner)
    tt:Show()
    return
  end
  local lines = K.TipLines(spec)
  if #lines == 0 then return end
  tt:SetOwner(owner, spec.anchor or "ANCHOR_TOP")
  tt:SetText(lines[1].text, 1, 1, 1)
  addLines(tt, lines, 2)
  tt:Show()
end

--- Fill a tooltip someone else owns and shows (a broker's, LibDBIcon's) with `spec` in the one grammar, from its
--- first line. The launcher's tooltip is drawn this way.
function K.FillTip(tt, spec)
  if type(tt) ~= "table" or type(spec) ~= "table" then return end
  addLines(tt, K.TipLines(spec), 1)
end

function K.HideTip()
  local tt = rawget(_G, "GameTooltip")
  if type(tt) == "table" then tt:Hide() end
end

local function tipEnter(self)
  local spec = self.kitTip
  if type(spec) == "function" then spec = spec(self) end
  K.ShowTip(self, spec)
end

--- Give a frame its tooltip: a spec, or a function of the frame returning one (asked at each hover).
function K.Tip(frame, spec)
  frame.kitTip = spec
  frame:SetScript("OnEnter", tipEnter)
  frame:SetScript("OnLeave", K.HideTip)
  return frame
end

-- every control comes through here: one made without a tooltip is counted and logged (the user: "make sure every
-- actionable element gets its tooltip")
local function needsTip(control, tip, what)
  if tip == nil then
    K.untipped = K.untipped + 1
    if ns.Log then ns.Log("warn", "UI", "a %s has no tooltip: %s", what, tostring(control.kitLabel or "?")) end
    return
  end
  K.Tip(control, tip)
end

---------------------------------------------------------------------------
-- A page: immediate mode over pools
---------------------------------------------------------------------------

local Page = {}

local function take(p, kind, make)
  local list = p.pool[kind]
  if not list then list = {}; p.pool[kind] = list end
  local n = (p.used[kind] or 0) + 1
  p.used[kind] = n
  local w = list[n]
  if not w then w = make(p); list[n] = w end
  return w
end

--- A widget of a pack's own in the page's pools (an item slot): the next free one of `kind`, made by make(page)
--- when the pool has none. It is yours to place (page:Place) and show; Finish hides the ones a redraw left over
--- (it needs a Hide method).
function Page:Take(kind, make) return take(self, kind, make) end

--- Put a region at x, y from the page's top left, on a whole pixel.
function Page:Place(region, x, y) at(region, self, x, y) end

--- Start a redraw: everything is free again.
function Page:Begin()
  for kind in pairs(self.used) do self.used[kind] = 0 end
end

--- End it: what this redraw did not take is hidden.
function Page:Finish()
  for kind, list in pairs(self.pool) do
    for i = (self.used[kind] or 0) + 1, #list do list[i]:Hide() end
  end
end

local textMakers = {}
for name in pairs(STYLES) do
  textMakers[name] = function(p) return newText(p, name, p.ground) end
end

--- A line of text at x, y (from the page's top left), w wide; cut short, not wrapped. `c`: a role or { r, g, b }.
function Page:Text(style, x, y, w, text, justify, c)
  local st = STYLES[style] and style or "body"
  local fs = take(self, "t:" .. st, textMakers[st])
  at(fs, self, x, y)
  fs:SetWidth(w)
  fs:SetHeight(STYLES[st].h)
  fs:SetJustifyH(justify or "LEFT")
  fs:SetText(text or "")
  fs:SetTextColor(rgba(self.G, c, (st == "head" or st == "name") and "heading" or "text"))
  fs:Show()
  return fs
end

local function newPara(p)
  local fs = newText(p, "prose", p.ground)
  fs:SetWordWrap(true)
  fs:SetJustifyH("LEFT")
  fs:SetJustifyV("TOP")
  return fs
end

--- A paragraph: wrapped text in a w x h room, in the prose style.
function Page:Para(x, y, w, h, text, c)
  local fs = take(self, "para", newPara)
  at(fs, self, x, y)
  fs:SetWidth(w)
  fs:SetHeight(h)
  fs:SetText(text or "")
  fs:SetTextColor(rgba(self.G, c, "text"))
  fs:Show()
  return fs
end

--- A caption: tiny capitals in faint, above what it names.
function Page:Caption(x, y, w, text, justify)
  return self:Text("cap", x, y, w, text, justify or "LEFT", "faint")
end

local function newBox(p)
  local b = {}
  b.fill = solid(p, "BACKGROUND")
  b.edges = edges(p, b.fill, "BORDER")
  b.caption = newText(p, "cap", p.ground)
  b.caption:SetPoint("TOPLEFT", b.fill, "TOPLEFT", 3, -4)
  b.caption:SetPoint("TOPRIGHT", b.fill, "TOPRIGHT", -3, -4)
  b.caption:SetJustifyH("CENTER")
  function b:Show()
    self.fill:Show()
    showEdges(self.edges, true)
    self.caption:Show()
  end
  function b:Hide()
    self.fill:Hide()
    showEdges(self.edges, false)
    self.caption:Hide()
  end
  function b:IsShown() return self.fill:IsShown() and true or false end
  return b
end

--- A boxed field: four hairlines, its caption along the top edge (what it holds starts K.M.cap under its top).
function Page:Box(x, y, w, h, caption)
  local b = take(self, "box", newBox)
  local G = self.G
  at(b.fill, self, x, y)
  sized(b.fill, w, h)
  snapEdges(b.edges)
  b.fill:SetColorTexture(G.field[1], G.field[2], G.field[3], 1)
  paintEdges(b.edges, G.rule[1], G.rule[2], G.rule[3], 1)
  b.caption:SetText(caption or "")
  b.caption:SetTextColor(G.faint[1], G.faint[2], G.faint[3])
  b:Show()
  return b
end

local function newRule(p) return solid(p, "ARTWORK") end

--- A rule (w wide, one pixel) or any block of colour. No colour: the ground's rule at 0.3, a form's line under a
--- row. `over`: drawn over the others of its layer.
function Page:Line(x, y, w, h, c, alpha, over)
  local t = take(self, "rule", newRule)
  at(t, self, x, y)
  sized(t, w, h or 1)
  t:SetDrawLayer("ARTWORK", over and 1 or 0)
  local r, g, b, a = rgba(self.G, c, "rule")
  t:SetColorTexture(r, g, b, alpha or (c and a or 0.3))
  t:Show()
  return t
end

local function newHollow(p)
  local h = {}
  h.outer = solid(p, "ARTWORK")
  h.inner = solid(p, "ARTWORK")
  h.inner:SetDrawLayer("ARTWORK", 1)
  if PU then
    PU.SetPoint(h.inner, "TOPLEFT", h.outer, "TOPLEFT", 1, -1, 1, 1)
    PU.SetPoint(h.inner, "BOTTOMRIGHT", h.outer, "BOTTOMRIGHT", -1, 1, 1, 1)
  else
    h.inner:SetPoint("TOPLEFT", h.outer, "TOPLEFT", 1, -1)
    h.inner:SetPoint("BOTTOMRIGHT", h.outer, "BOTTOMRIGHT", -1, 1)
  end
  function h:Show() self.outer:Show(); self.inner:Show() end
  function h:Hide() self.outer:Hide(); self.inner:Hide() end
  return h
end

--- The mark at the head of a row, 8 square: filled, or hollow (`on` is false). `inside`: the role it sits on
--- ("field" in a box, the default; "ground" on the bare page).
function Page:Mark(x, y, c, on, inside)
  if on ~= false then return self:Line(x, y, 8, 8, c or "text", 1) end
  local h = take(self, "hollow", newHollow)
  at(h.outer, self, x, y)
  sized(h.outer, 8, 8)
  h.outer:SetColorTexture(rgba(self.G, c, "text"))
  h.inner:SetColorTexture(rgba(self.G, inside or "field", "field"))
  h:Show()
  return h
end

--- A darker lozenge ruled above and below: where a bonus or a small count is written.
function Page:Pill(x, y, w, h)
  self:Line(x, y, w, h, "trough", 1)
  self:Line(x, y, w, 1, "rule", 0.8, true)
  self:Line(x, y + h - 1, w, 1, "rule", 0.8, true)
end

local function newBar(p)
  local b = {}
  b.trough = solid(p, "ARTWORK")
  b.fill = solid(p, "OVERLAY")
  b.fill:SetPoint("TOPLEFT", b.trough, "TOPLEFT", 0, 0)
  b.fill:SetPoint("BOTTOMLEFT", b.trough, "BOTTOMLEFT", 0, 0)
  function b:Show() self.trough:Show() end
  function b:Hide() self.trough:Hide(); self.fill:Hide() end
  return b
end

--- A bar filled to `frac` (0 to 1): the fill changes colour when it is full. `c`: its colour while not full.
function Page:Bar(x, y, w, h, frac, c)
  local b = take(self, "bar", newBar)
  local G = self.G
  at(b.trough, self, x, y)
  sized(b.trough, w, h)
  b.trough:SetColorTexture(G.trough[1], G.trough[2], G.trough[3], 1)
  frac = frac or 0
  if frac ~= frac or frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
  local fw = floor(w * frac + 0.5)
  if fw > 0 then
    b.fill:SetWidth(fw)
    if frac >= 1 then b.fill:SetColorTexture(G.full[1], G.full[2], G.full[3], 1)
    else b.fill:SetColorTexture(rgba(G, c, "fill")) end
    b.fill:Show()
  else
    b.fill:Hide()
  end
  b:Show()
  return b
end

local function newIcon(p) return solid(p, "ARTWORK") end

--- An icon, without its own worn border unless `whole`.
function Page:Icon(x, y, size, texture, whole)
  local t = take(self, "icon", newIcon)
  at(t, self, x, y)
  t:SetSize(size, size)
  if whole then t:SetTexCoord(0, 1, 0, 1) else t:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
  t:SetTexture(texture)
  t:Show()
  return t
end

local function hoverClick(self, button)
  if self.kitClick then self.kitClick(self, button) end
end

local function newHover(p)
  local b = CreateFrame("Button", nil, p)
  b.wash = solid(b, "HIGHLIGHT")
  b.wash:SetAllPoints()
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:SetScript("OnEnter", tipEnter)
  b:SetScript("OnLeave", K.HideTip)
  b:SetScript("OnClick", hoverClick)
  return b
end

--- A room that answers the mouse: a tooltip (a spec, or a function of the room) and, with onClick(room, button), a
--- click. Hover washes it. Returns the room (set fields on it for your spec function to read).
function Page:Hover(x, y, w, h, tip, onClick)
  local f = take(self, "hover", newHover)
  at(f, self, x, y)
  f:SetSize(w, h)
  f.wash:SetColorTexture(rgba(self.G, "hover"))
  f.kitTip, f.kitClick = tip, onClick
  if type(tip) == "table" and tip.anchor == nil then tip.anchor = "ANCHOR_RIGHT" end   -- (a row's opens beside it)
  f:Show()
  return f
end

--- A row you read: a label, its value at the right, a faint rule under both. opts = { mark = colour (a mark at
--- its head), valueColor, valueWidth (46) }.
function Page:Row(x, y, w, label, value, opts)
  local lx = x
  if opts and opts.mark then
    self:Mark(x, y + 4, opts.mark, true)
    lx = x + 13
  end
  local vw = opts and opts.valueWidth or 46
  self:Text("body", lx, y + 2, w - vw - (lx - x), label)
  self:Text("body", x + w - vw, y + 2, vw - 2, value, "RIGHT", opts and opts.valueColor)
  self:Line(x, y + M.row - 1, w)
end

---------------------------------------------------------------------------
-- The reading cell: a reading shown the one way (what the sheet calls V)
---------------------------------------------------------------------------

-- (Sword Coast step 13) the key that explains a number (Options, Boards: Alt by default), as on the HUD and the
-- Boards tab's cards; its word for the tooltip ("Alt"), nil when the player switched it off
local function explainKey()
  local B = ns.Boards
  if not (B and B.InfoKeyWord and ns.Synopsis and ns.Synopsis.ShowReading) then return nil end
  return B.InfoKeyWord()
end

local TIP_PARTS = 4                          -- the amounts a cell's tooltip shows before the value; Alt+click: all
local PART_PREFIX = { less = "- ", over = "/ " }

-- where the number comes from, as the tooltip's label and value pairs: the first few, then the value itself
local function partRows(d)
  local rows = HC.ReadingParts and HC:ReadingParts(d.id, d.scope, d.partOpts) or nil
  if not rows then return nil end
  local out, n = {}, #rows
  for i, p in ipairs(rows) do
    if i < n and i <= TIP_PARTS then out[#out + 1] = { p.label, (PART_PREFIX[p.kind] or "") .. tostring(p.text or "") } end
  end
  if n - 1 > TIP_PARTS then out[#out + 1] = { format("and %d more", n - 1 - TIP_PARTS), "" } end
  out[#out + 1] = { rows[n].label, tostring(rows[n].text or "") }
  return out
end

local function readingTip(self)
  local d = self.kitReading
  if not d then return nil end
  local r = HC.GetReading and HC:GetReading(d.id)
  local spec = { title = d.title or (r and r.title) or d.id, text = d.tip or (r and r.description), anchor = "ANCHOR_RIGHT" }
  local key = explainKey()
  if self.kitOff then
    spec.warn = format("Its tracker, %s, is off: you switched it off.", tostring(d.trackerTitle or "?"))
    spec.click = "Click: switch it on."
  else
    if self.kitStale then spec.caution = "In combat the game hides this: the value is the last one read." end
    spec.rows = partRows(d)
    if key then spec.alt = format("%s+click: how this number is made.", key) end
  end
  if HC.Supports and HC:Supports("packMenus") then spec.right = "Right-click: Add tile..., Its tracker." end
  return spec
end

local function readingClick(self, button)
  local d = self.kitReading
  if not d then return end
  -- the explain key held: the note of how the number is made, with the amounts behind it (a tooltip any click closes)
  if button ~= "RightButton" and not self.kitOff and explainKey() and ns.Boards.InfoKeyDown() then
    K.HideTip()
    ns.Synopsis.ShowReading(self, d.id, { scope = d.scope, arg = d.arg }, "tip")
    return
  end
  if button == "RightButton" then
    if not (HC.Supports and HC:Supports("packMenus")) then return end
    HC:ShowMenu(self, {
      { text = d.title or d.id, title = true },
      { text = "Add tile...", tip = "Put it on a board (you pick the board when you have several).",
        func = function() HC:AddTile(d.id, self, d.arg) end },
      { text = "Its tracker", tip = "The Explorer on Trackers, with its tracker selected.",
        func = function() if d.tracker then HC:ShowTracker(d.tracker) end end },
    })
  elseif self.kitOff and d.tracker then
    HC:SetTrackerOn(d.tracker, true)
    if d.changed then d.changed() end
  end
end

local cellMakers = {}
for name in pairs(STYLES) do
  cellMakers[name] = function(p)
    local b = CreateFrame("Button", nil, p)
    b.value = newText(b, name, p.ground)
    b.wash = solid(b, "HIGHLIGHT")
    b.wash:SetAllPoints()
    b.kitReading = {}
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b.kitTip = readingTip
    b:SetScript("OnEnter", tipEnter)
    b:SetScript("OnLeave", K.HideTip)
    b:SetScript("OnClick", readingClick)
    return b
  end
end

--- A cell holding a reading: its value now ("off" in faint while its tracker is off, a click turns it on; the last
--- value, faint, while the game hides it in combat, or the game's own value passed straight through; "-" for no
--- answer). Hover: what it is, and the first amounts behind it (HC:ReadingParts); the explain key with a click
--- (Alt, as on the HUD): how the number is made, in the note; right-click: Add tile..., Its tracker.
--- opts = { arg, scope ("now"), justify ("RIGHT"), title, tip, changed = function() (after a click turned it on) }.
--- Returns true when its tracker is on.
function Page:Reading(style, x, y, w, h, id, opts)
  local st = STYLES[style] and style or "body"
  local b = take(self, "v:" .. st, cellMakers[st])
  local G = self.G
  at(b, self, x, y)
  b:SetSize(w, h)
  b.wash:SetColorTexture(rgba(G, "hover"))
  local justify = opts and opts.justify or "RIGHT"
  local v = b.value
  v:ClearAllPoints()
  if justify == "CENTER" then v:SetPoint("CENTER", b, "CENTER", 0, 0)
  elseif justify == "LEFT" then v:SetPoint("LEFT", b, "LEFT", 2, 0)
  else v:SetPoint("RIGHT", b, "RIGHT", -2, 0) end
  v:SetWidth(max(1, w - 4))
  v:SetJustifyH(justify)
  local arg = opts and opts.arg
  local r = HC.GetReading and HC:GetReading(id)
  local tracker = r and r.tracker
  local d = b.kitReading
  d.id, d.arg, d.tracker, d.title, d.tip, d.changed = id, arg, tracker, opts and opts.title, opts and opts.tip, opts and opts.changed
  d.scope = opts and opts.scope or "now"                -- (the scope the value below is read over)
  d.partOpts = d.partOpts or {}
  d.partOpts.arg = arg
  local t = tracker and HC.GetTracker and HC:GetTracker(tracker)
  d.trackerTitle = t and t.title
  local on = not tracker or HC:IsTrackerOn(tracker)
  b.kitOff, b.kitStale = not on, false
  if not on then
    v:SetText("off")
    v:SetTextColor(G.faint[1], G.faint[2], G.faint[3])
  else
    local _, text, _, state = HC:Reading(id, opts and opts.scope or "now", arg)
    local stale = state == "stale"
    b.kitStale = stale
    local lv, fmt
    if stale and HC.ReadingLive then lv, fmt = HC:ReadingLive(id, arg) end
    if lv ~= nil then
      v:SetFormattedText(fmt, lv)
      v:SetTextColor(G.text[1], G.text[2], G.text[3])
    else
      v:SetText(text or "-")
      local c = stale and G.faint or G.text
      v:SetTextColor(c[1], c[2], c[3])
    end
    K.SecretMark(b, stale and lv == nil, self.ground)
  end
  if not on then K.SecretMark(b, false) end
  b:Show()
  return on
end

--- Paint a frame's ground and return its page. Call once per frame (again: the same page, repainted).
function K.Ground(frame, ground)
  ground = groundOf(ground)
  local G = GROUNDS[ground]
  if not frame.kitPaper then
    frame.kitPaper = solid(frame, "BACKGROUND")
    frame.kitPaper:SetAllPoints()
  end
  frame.kitPaper:SetColorTexture(G.ground[1], G.ground[2], G.ground[3], G.alpha or 1)
  local page = frame.kitPage
  if not page then
    page = CreateFrame("Frame", nil, frame)
    page:SetAllPoints()
    page.pool, page.used = {}, {}
    for name, fn in pairs(Page) do page[name] = fn end
    frame.kitPage = page
  end
  page.ground, page.G = ground, G
  frame.kitGround = ground
  return page
end

---------------------------------------------------------------------------
-- The five controls (retained). `opts.ground`, else the parent's (a page, or a frame K.Ground painted).
---------------------------------------------------------------------------

local function groundFor(parent, opts)
  return groundOf(opts and opts.ground or parent.ground or parent.kitGround)
end

local function control(parent, ground, w)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w or 90, M.control)
  b.kitGround, b.G = ground, GROUNDS[ground]
  b.fill = solid(b, "BACKGROUND")
  b.fill:SetAllPoints()
  b.edges = edges(b, b, "BORDER")
  b.label = newText(b, "body", ground)
  -- a control's label never has a shadow (the user, 2026-12-17, of the pattern page: "the action button labels
  -- have a bit of shadowing that especially in leather makes them read a bit blurred"): a dark label on a brass
  -- plate with a dark shadow under it smears
  b.label:SetShadowOffset(0, 0)
  b.label:SetShadowColor(0, 0, 0, 0)
  b.wash = solid(b, "HIGHLIGHT")
  b.wash:SetAllPoints()
  b.wash:SetColorTexture(rgba(b.G, "hover"))
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  -- a control that can't be used now still answers the pointer: its tooltip is where it says why (the game tells a
  -- disabled button nothing of the mouse unless asked to)
  if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
  return b
end

-- as wide as its label needs, never narrower than minW (a label that got shorter gives the room back)
local function fitWidth(b, pad, minW)
  local w = (b.label.GetStringWidth and b.label:GetStringWidth() or 0) + (pad or 20)
  if type(w) ~= "number" then w = 0 end
  b:SetWidth(max(minW or 0, floor(w + 0.5)))
end

--- An ACTION: it does one thing. A filled plate; opts.danger for Delete and Reset (filled in the bad colour).
--- onClick(button, mouseButton). opts = { width, danger, ground }. Methods: SetText, SetUsable(bool).
function K.Action(parent, label, tip, onClick, opts)
  local ground = groundFor(parent, opts)
  local b = control(parent, ground, opts and opts.width)
  local G = b.G
  local fill, ink = opts and opts.danger and "danger" or "plate", opts and opts.danger and "dangerText" or "plateText"
  b.kitKind, b.kitLabel = "action", label
  b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.wash:SetColorTexture(1, 1, 1, 0.12)
  function b:SetUsable(on)
    self.kitUsable = on and true or false
    self:SetEnabled(on and true or false)
    if on then
      self.fill:SetColorTexture(rgba(G, fill))
      paintEdges(self.edges, rgba(G, fill))
      self.label:SetTextColor(rgba(G, ink))
    else
      self.fill:SetColorTexture(0, 0, 0, 0)
      paintEdges(self.edges, G.faint[1], G.faint[2], G.faint[3], 0.6)
      self.label:SetTextColor(G.faint[1], G.faint[2], G.faint[3])
    end
  end
  function b:SetText(text)
    self.kitLabel = text
    self.label:SetText(text or "")
    if not (opts and opts.width) then fitWidth(self, 20, 60) end
  end
  function b:GetText() return self.kitLabel end
  b:SetUsable(true)
  b:SetText(label)
  b:SetScript("OnMouseDown", function(self) if self:IsEnabled() then self.label:SetPoint("CENTER", self, "CENTER", 0, -1) end end)
  b:SetScript("OnMouseUp", function(self) self.label:SetPoint("CENTER", self, "CENTER", 0, 0) end)
  if onClick then b:SetScript("OnClick", onClick) end
  needsTip(b, tip, "action")
  return b
end

-- the game's own tick (every client has it: the options panel's check boxes), drawn in a role's colour
local TICK_ART = "Interface\\Buttons\\UI-CheckBox-Check"

local Tick = {}

--- Tick it (true), empty it (false), or fill it in the caution colour ("warn": it needs a look). `dead`: faint,
--- for one that can't be switched now.
function Tick:Set(on, dead)
  local G = self.G
  self.kitOn = on
  local edge = dead and G.faint or G.rule
  paintEdges(self.edges, edge[1], edge[2], edge[3], dead and 0.6 or 1)
  if on == "warn" then self.fill:SetColorTexture(rgba(G, "caution"))
  else self.fill:SetColorTexture(G.field[1], G.field[2], G.field[3], 1) end
  self.tick:SetShown(on == true)
  local c = dead and G.faint or (G.shadow and G.heading or G.text)     -- (gold on a dark ground, ink on paper)
  self.tick:SetVertexColor(c[1], c[2], c[3], 1)
end

--- Move it to another ground (a menu's row: the menu takes the ground of what opened it).
function Tick:SetGround(ground)
  self.kitGround, self.G = groundOf(ground), GROUNDS[groundOf(ground)]
  self:Set(self.kitOn, false)
end

--- A TICK BOX's mark by itself (a menu's row, a row of a list of your own): an outlined box, empty while off, the
--- game's tick in it while on. The user, 2026-12-18, of the square that was filled for on and hollow for off: "a
--- bit difficult to say which menu item is toggled on or off; we probably need a better symbol": a tick says on
--- without the other state beside it to compare with. Returns the box (11 square): Place it, box:Set(on[, dead]).
function K.Tick(parent, ground)
  ground = groundOf(ground or K.GroundOf(parent))
  local f = CreateFrame("Frame", nil, parent)
  f.kitKind, f.kitGround, f.G = "tick", ground, GROUNDS[ground]
  sized(f, 11, 11)
  f.fill = solid(f, "BACKGROUND")
  f.fill:SetAllPoints()
  f.edges = edges(f, f, "BORDER")
  f.tick = f:CreateTexture(nil, "OVERLAY")
  f.tick:SetTexture(TICK_ART)
  if f.tick.SetDesaturated then f.tick:SetDesaturated(true) end   -- (the art is gold: grey takes any role's colour)
  f.tick:SetSize(17, 17)                                         -- (a tick overhangs its box, as the game's does)
  f.tick:SetPoint("CENTER", f, "CENTER", 1, 1)
  for name, fn in pairs(Tick) do f[name] = fn end
  f:Set(false)
  return f
end

--- A TOGGLE: it holds a state. An outlined pill with a tick box at its left: ticked is on, empty is off,
--- caution-filled is "needs a look"; the label is the state word. opts.readOnly: a state that only tells, with no
--- outline and no click, and a lamp for a mark (a small square: lit green is on, hollow is off): what you can
--- switch has a box to tick, what you can only read has none. Methods: SetState(word, on) with on = true, false
--- or "warn".
function K.Toggle(parent, tip, onClick, opts)
  local ground = groundFor(parent, opts)
  local b = control(parent, ground, opts and opts.width or 110)
  local G = b.G
  local readOnly = opts and opts.readOnly
  b.kitKind = "toggle"
  b.fill:SetColorTexture(0, 0, 0, 0)
  paintEdges(b.edges, G.rule[1], G.rule[2], G.rule[3], 1)
  showEdges(b.edges, not (readOnly or (opts and opts.bare)))    -- (bare: a tick box in a column of them)
  if readOnly then
    b.mark = solid(b, "ARTWORK")
    b.mark:SetPoint("LEFT", b, "LEFT", 7, 0)
    sized(b.mark, 8, 8)
    b.hole = solid(b, "ARTWORK")
    b.hole:SetDrawLayer("ARTWORK", 1)
    if PU then
      PU.SetPoint(b.hole, "TOPLEFT", b.mark, "TOPLEFT", 1, -1, 1, 1)
      PU.SetPoint(b.hole, "BOTTOMRIGHT", b.mark, "BOTTOMRIGHT", -1, 1, 1, 1)
    else
      b.hole:SetPoint("TOPLEFT", b.mark, "TOPLEFT", 1, -1)
      b.hole:SetPoint("BOTTOMRIGHT", b.mark, "BOTTOMRIGHT", -1, 1)
    end
    b.hole:SetColorTexture(rgba(G, opts and opts.inside or "ground"))
  else
    b.box = K.Tick(b, ground)
    b.box:SetPoint("LEFT", b, "LEFT", 6, 0)
    b.mark = b.box
  end
  b.label:SetPoint("LEFT", b.mark, "RIGHT", 6, 0)
  if not (opts and opts.fit) then b.label:SetPoint("RIGHT", b, "RIGHT", -6, 0) end
  b.label:SetJustifyH("LEFT")
  function b:SetState(word, on)
    self.kitLabel, self.kitOn = word, on
    self.label:SetText(word or "")
    local dead = self.kitDead
    if self.box then
      self.box:Set(on, dead)
    else
      self.mark:SetColorTexture(rgba(G, dead and "faint" or (on == "warn" and "caution" or (on and "good" or "faint"))))
      self.hole:SetShown(not on)
    end
    -- (opts.steady: a tick box, whose label says what it is and reads the same on or off)
    self.label:SetTextColor(rgba(G, (not dead and (on or (opts and opts.steady))) and "text" or "faint"))
    if opts and opts.fit then                                  -- (as wide as its word: a row of them in a bar)
      local sw = self.label.GetStringWidth and self.label:GetStringWidth() or 0
      self:SetWidth(max(60, floor((type(sw) == "number" and sw or 0) + 33.5)))
    end
  end
  --- A toggle that can't be switched now (a rule that only matters while another is ticked): faint, no click.
  function b:SetUsable(usable)
    self.kitDead = not usable or nil
    self:SetEnabled(usable and true or false)
    self:SetState(self.kitLabel, self.kitOn)
  end
  function b:GetText() return self.kitLabel end
  --- As a tick box (opts.steady): the label stays, the mark is the tick.
  function b:SetChecked(on) self:SetState(self.kitLabel, on and true or false) end
  function b:GetChecked() return self.kitOn and true or false end
  b:SetState("", false)
  if readOnly then
    b.wash:SetColorTexture(0, 0, 0, 0)
  elseif onClick then
    b:SetScript("OnClick", onClick)
  end
  needsTip(b, tip, "toggle")
  return b
end

-- a caret on a control: four hairlines, each shorter than the one before (the game's fonts have no arrow). The caller
-- places the first, the widest; each of the others sits against the one before, a pixel apart at any scale. `up`: it
-- points up
local function newCaret(b, up)
  local c, G = {}, b.G
  for i = 1, 4 do
    local t = solid(b, "ARTWORK")
    if i > 1 then
      if up then t:SetPoint("BOTTOM", c[i - 1], "TOP", 0, 0) else t:SetPoint("TOP", c[i - 1], "BOTTOM", 0, 0) end
    end
    t:SetWidth(9 - 2 * i)
    hairH(t)
    t:SetColorTexture(G.text[1], G.text[2], G.text[3], 1)
    c[i] = t
  end
  return c
end

--- A MENU BUTTON: it opens a list. An outlined field, its label at the left (the current choice where there is
--- one), a small caret at the right. onClick(button, mouseButton) shows your menu. Methods: SetText.
function K.MenuButton(parent, label, tip, onClick, opts)
  local ground = groundFor(parent, opts)
  local b = control(parent, ground, opts and opts.width or 110)
  local G = b.G
  b.kitKind, b.kitLabel = "menu", label
  b.fill:SetColorTexture(G.field[1], G.field[2], G.field[3], 1)
  paintEdges(b.edges, G.rule[1], G.rule[2], G.rule[3], 1)
  b.label:SetPoint("LEFT", b, "LEFT", 7, 0)
  b.label:SetPoint("RIGHT", b, "RIGHT", -18, 0)
  b.label:SetJustifyH("LEFT")
  b.caret = newCaret(b)
  b.caret[1]:SetPoint("TOP", b, "RIGHT", -10, 2)
  function b:SetText(text)
    self.kitLabel = text
    self.label:SetText(text or "")
    if opts and opts.fit then                                  -- (as wide as its label: a button whose label changes)
      self.label:ClearAllPoints()
      self.label:SetPoint("LEFT", self, "LEFT", 7, 0)
      fitWidth(self, 30, 60)
    end
  end
  function b:GetText() return self.kitLabel end
  --- A menu button with nothing to list now: faint, no click.
  function b:SetUsable(usable)
    self.kitUsable = usable and true or false
    self:SetEnabled(usable and true or false)
    local c = usable and G.text or G.faint
    self.label:SetTextColor(c[1], c[2], c[3])
    for i = 1, 4 do self.caret[i]:SetColorTexture(c[1], c[2], c[3], 1) end
  end
  b.kitUsable = true
  b:SetText(label)
  if onClick then b:SetScript("OnClick", onClick) end
  needsTip(b, tip, "menu button")
  return b
end

--- TABS: they switch a page. Outlined, joined in a row (or a column: opts.vertical), filled when selected.
--- labels = { "I  Abilities", ... }; onPick(index); opts = { width (of one), vertical, tips = { spec per tab },
--- ground }. Returns the row: row.buttons, row:Select(i) (draws it; does not call onPick), row.selected.
function K.Tabs(parent, labels, onPick, opts)
  local ground = groundFor(parent, opts)
  local G = GROUNDS[ground]
  local w = opts and opts.width or 120
  local vertical = opts and opts.vertical
  local row = CreateFrame("Frame", nil, parent)
  row.kitKind, row.kitGround, row.buttons = "tabs", ground, {}
  row:SetSize(vertical and w or (#labels * w), vertical and (#labels * M.control) or M.control)
  for i, label in ipairs(labels) do
    local b = control(row, ground, w)
    b.kitKind, b.kitLabel = "tab", label
    paintEdges(b.edges, G.rule[1], G.rule[2], G.rule[3], 1)
    -- neighbours share one line: each tab after the first leaves out the edge it has in common with the one
    -- before, and they sit side by side with no overlap (an overlap of "1" is a pixel only at a scale of 1: at
    -- the window's 1.2 it drew some of the lines twice and lost others)
    if vertical then
      b:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -(i - 1) * M.control)
      b.label:SetPoint("LEFT", b, "LEFT", 8, 0)
      if i > 1 then b.edges[1]:Hide() end
    else
      b:SetPoint("TOPLEFT", row, "TOPLEFT", (i - 1) * w, 0)
      b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
      if i > 1 then b.edges[3]:Hide() end
    end
    b.label:SetText(label)
    b:SetScript("OnClick", function()
      row:Select(i)
      if onPick then onPick(i) end
    end)
    local tip = opts and opts.tips and opts.tips[i]
    needsTip(b, tip, "tab")
    row.buttons[i] = b
  end
  function row:Select(n)
    self.selected = n
    for i, b in ipairs(self.buttons) do
      if i == n then
        b.fill:SetColorTexture(rgba(G, "picked"))
        b.label:SetTextColor(rgba(G, "pickedText"))
      else
        b.fill:SetColorTexture(G.field[1], G.field[2], G.field[3], 1)
        b.label:SetTextColor(G.text[1], G.text[2], G.text[3])
      end
    end
  end
  row:Select(opts and opts.selected or 1)
  return row
end

-- The rail (2026-12-24, the user of the plan for the window's tabs: "i agree with your plan"): the tabs of a whole
-- window as one list down its side. The look of K.Tabs in a column, with what a list of tabs needs and a page
-- switcher does not: an icon and a label a row, groups with a caption, a foot that stays put, a wheel when there are
-- more rows than room, and rows that come and go (a pack loads), so a row is known by its id and not by its number.
local RAIL_W, RAIL_NARROW = 150, 44                       -- with labels; with icons only
local RAIL_ROW, RAIL_ICON, RAIL_CARET = 24, 16, 12        -- a row, its icon, the strip a caret takes
-- the region that scrolls reaches one past its rows on every side: a clip that falls between two pixels would shave
-- their outer hairlines
local RAIL_OVER = 1

local Rail = {}

local function railScroll(r, rows)
  if r.range <= 0 then return end
  r.strayed = true                                       -- (the player looks around: a redraw leaves them there)
  r:ScrollTo(r.off + rows * RAIL_ROW)
end

-- the wheel over the rail, a row or a caret of it (two rows a notch)
local function railWheel(f, delta) railScroll(f.kitRail or f, -2 * (delta or 0)) end

local function railClick(b, button)
  local r = b.kitRail
  if button == "RightButton" then
    if r.onMenu then r.onMenu(b.kitId, b) end
    return
  end
  r:Select(b.kitId)
  if r.onPick then r.onPick(b.kitId) end
end

local function newRailRow(r, id)
  local b = control(r, r.kitGround, r.w)
  b.kitKind, b.kitId, b.kitRail = "tab", id, r
  paintEdges(b.edges, rgba(r.G, "rule"))
  b.icon = solid(b, "ARTWORK")
  b.icon:SetSize(RAIL_ICON, RAIL_ICON)
  b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  b.label:SetJustifyH("LEFT")
  function b:GetText() return self.kitLabel end
  b:SetScript("OnClick", railClick)
  b:SetScript("OnMouseWheel", railWheel)
  return b
end

local function paintRailRow(b, on)
  b.kitPicked = on
  b.fill:SetColorTexture(rgba(b.G, on and "picked" or "field"))
  b.label:SetTextColor(rgba(b.G, on and "pickedText" or "text"))
end

-- a row as its item says: the icon and the label; the icon by itself in the middle (icons only); an item without an
-- icon has its label in either, in line with the labels of the others
local function dressRailRow(r, b, item)
  local alone = r.compact and item.icon ~= nil
  b.kitLabel, b.kitIcon = item.label or tostring(item.id), item.icon
  b.icon:SetShown(item.icon ~= nil)
  b.icon:ClearAllPoints()
  if alone then b.icon:SetPoint("CENTER", b, "CENTER", 0, 0) else b.icon:SetPoint("LEFT", b, "LEFT", 6, 0) end
  if item.icon ~= nil then b.icon:SetTexture(item.icon) end
  b.label:SetText(b.kitLabel)
  b.label:SetShown(not alone)
  b.label:ClearAllPoints()
  b.label:SetPoint("LEFT", b, "LEFT", (r.icons and not r.compact) and RAIL_ICON + 12 or 8, 0)
  b.label:SetPoint("RIGHT", b, "RIGHT", -4, 0)
  paintRailRow(b, item.id == r.selected)
  if item.tip ~= nil then
    K.Tip(b, item.tip)
  elseif not (b.kitTip or b.kitBare) then
    b.kitBare = true                                      -- (counted once, however often it is drawn)
    needsTip(b, nil, "rail row")
  end
end

local function railRow(r, item)
  local b = r.made[item.id]
  if not b then
    b = newRailRow(r, item.id)
    r.made[item.id] = b
  end
  r.rows[item.id] = b
  dressRailRow(r, b, item)
  return b
end

-- a row's place: x, y from `host`'s `point`, on the frame that scrolls or on the rail itself (the foot)
local function placeRailRow(b, host, point, x, y, w)
  if b.kitHost ~= host then
    b:SetParent(host)
    b.kitHost = host
  end
  b:SetSize(w, RAIL_ROW)
  b:ClearAllPoints()
  b:SetPoint("TOPLEFT", host, point, x, y)
  b:Show()
end

local function railCaption(r, i, text, y)
  local c = r.caps[i]
  if not c then
    c = newText(r.child, "cap", r.kitGround)
    c:SetJustifyH("LEFT")
    c:SetTextColor(rgba(r.G, "faint"))
    r.caps[i] = c
  end
  c:ClearAllPoints()
  c:SetPoint("TOPLEFT", r.child, "TOPLEFT", RAIL_OVER + 2, -(RAIL_OVER + y + 2))
  c:SetWidth(r.w - 4)
  c:SetText(text)
  c:Show()
end

local function railCaret(r, up)
  local b = CreateFrame("Button", nil, r)
  b.kitKind, b.kitLabel, b.kitGround, b.G = "caret", up and "More above" or "More below", r.kitGround, r.G
  b.kitRail = r
  b:SetHeight(RAIL_CARET)
  b.wash = solid(b, "HIGHLIGHT")
  b.wash:SetAllPoints()
  b.wash:SetColorTexture(rgba(r.G, "hover"))
  b.caret = newCaret(b, up)
  b.caret[1]:SetPoint(up and "BOTTOM" or "TOP", b, "CENTER", 0, up and -2 or 2)
  b:SetScript("OnClick", function() railScroll(r, up and -2 or 2) end)
  b:SetScript("OnMouseWheel", railWheel)
  b:EnableMouseWheel(true)                                -- (it shows only while there is something to scroll)
  needsTip(b, { title = b.kitLabel, text = "The list is longer than its room.",
    click = "Click: scroll to them. The mouse wheel over the list does too.", anchor = "ANCHOR_RIGHT" }, "caret")
  b:Hide()
  return b
end

--- Place every row again: after SetGroups and SetCompact it is done for you; call it when you changed the rail's
--- height.
function Rail:Layout()
  local h = self:GetHeight()
  if type(h) ~= "number" then h = 0 end
  for id in pairs(self.rows) do self.rows[id] = nil end
  -- the foot's height first: what it takes, the groups above it don't have
  local foot = 0
  for _, g in ipairs(self.groups) do
    if g.foot and #g.items > 0 then foot = foot + (foot > 0 and M.gap or 0) + #g.items * RAIL_ROW end
  end
  local y, up, caps = 0, foot, 0                          -- (up: how far over the rail's bottom the next foot row starts)
  for _, g in ipairs(self.groups) do
    local top = y
    if #g.items > 0 and g.foot then
      if up < foot then up = up - M.gap end
    elseif #g.items > 0 then
      if y > 0 then y = y + M.gap end
      top = y
      if g.caption and not self.compact then
        caps = caps + 1
        railCaption(self, caps, g.caption, y)
        y = y + M.cap
      end
    end
    for i, item in ipairs(g.items) do
      local b = railRow(self, item)
      b.edges[1]:SetShown(i == 1)                         -- (neighbours share one line, as in K.Tabs)
      if g.foot then
        b.kitTop, b.kitEnd = nil, nil
        placeRailRow(b, self, "BOTTOMLEFT", 0, up, self.w)
        up = up - RAIL_ROW
      else
        placeRailRow(b, self.child, "TOPLEFT", RAIL_OVER, -(RAIL_OVER + y), self.w)
        b.kitTop, b.kitEnd = i == 1 and top or y, y + RAIL_ROW      -- (the first of a group comes with its caption)
        y = y + RAIL_ROW
      end
    end
  end
  for id, b in pairs(self.made) do if not self.rows[id] then b:Hide() end end
  for i = caps + 1, #self.caps do self.caps[i]:Hide() end
  if not self.rows[self.selected or false] then self.selected = nil end
  -- the room above the foot, and whether the rows fit in it; when they don't, a strip at each end is the carets'
  local under = foot > 0 and foot + 2 * M.gap or 0
  local view = h - under
  local over = h > 0 and y > view
  local strip = over and RAIL_CARET or 0
  self.view = max(view - 2 * strip, RAIL_ROW)
  self.range = over and max(0, ceil(y - self.view)) or 0
  self.scroll:ClearAllPoints()
  self.scroll:SetPoint("TOPLEFT", self, "TOPLEFT", -RAIL_OVER, RAIL_OVER - strip)
  self.scroll:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", RAIL_OVER, under + strip - RAIL_OVER)
  self.child:SetSize(self.w + 2 * RAIL_OVER, max(y, 1) + 2 * RAIL_OVER)
  if self.scroll.UpdateScrollChildRect then self.scroll:UpdateScrollChildRect() end
  local wheel = self.range > 0                            -- (nothing to scroll: the wheel stays the window's)
  self:EnableMouseWheel(wheel)
  for _, b in pairs(self.rows) do b:EnableMouseWheel(wheel) end
  self.down:ClearAllPoints()
  self.down:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", 0, under)
  self.down:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", 0, under)
  self.rule:ClearAllPoints()
  self.rule:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", 0, foot + M.gap)
  self.rule:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", 0, foot + M.gap)
  self.rule:SetShown(foot > 0 and y > 0)
  if self.selected ~= nil and not self.strayed then self:Reveal(self.selected) else self:ScrollTo(self.off) end
end

--- Scroll the groups above the foot to an offset in pixels (held to what there is); a caret says rows are hidden.
function Rail:ScrollTo(offset)
  offset = max(0, min(floor((offset or 0) + 0.5), self.range))
  self.off = offset
  self.scroll:SetVerticalScroll(offset)
  self.up:SetShown(offset > 0)
  self.down:SetShown(offset < self.range)
end

--- Scroll a row into view, no further than it takes (one at the foot is always in view).
function Rail:Reveal(id)
  local b = self.rows[id]
  local off = self.off
  if b and b.kitTop then
    if b.kitTop < off then off = b.kitTop
    elseif b.kitEnd > off + self.view then off = b.kitEnd - self.view end
  end
  self:ScrollTo(off)
end

--- What it lists from now on, top to bottom: groups = { { caption, foot, items = { { id, label, icon, tip }, ... } },
--- ... }. foot = true: pinned to the bottom, under a hairline, and never scrolled. A row keeps its frame by its id.
--- The table is yours no more: the rail reads it again when it is laid out.
function Rail:SetGroups(groups)
  self.groups, self.icons = groups or {}, false
  for _, g in ipairs(self.groups) do
    for _, item in ipairs(g.items) do if item.icon ~= nil then self.icons = true end end
  end
  self:Layout()
end

--- Fill a row (nil, or an id with no row: none is filled) and scroll it into view; it does not call onPick.
function Rail:Select(id)
  if id ~= nil and not self.rows[id] then id = nil end
  local moved = id ~= self.selected
  self.selected = id
  for rid, b in pairs(self.rows) do paintRailRow(b, rid == id) end
  if moved and id ~= nil then
    self.strayed = false
    self:Reveal(id)
  end
end

--- Icons only (true): narrow, no labels and no captions; the tooltips name the rows.
function Rail:SetCompact(on)
  on = on and true or false
  if on == self.compact then return end
  self.compact = on
  self.w = on and self.narrow or self.wide
  self:SetWidth(self.w)
  self:Layout()
end

--- A RAIL: the tabs of a window as a list down its side (Hard Counters' own window has one). opts = { ground, width
--- (150), narrow (44: icons only), compact (icons only from the start), onPick(id) (a left click, after the row is
--- filled), onMenu(id, row) (a right click) }. Place it and give it a height, then rail:SetGroups(groups): rows of an
--- icon and a label in groups, a caption over a group, a foot that stays at the bottom. More rows than room: the
--- wheel scrolls what is above the foot, a caret at an end says there is more. Methods: Select(id), SetCompact(bool),
--- Reveal(id), ScrollTo(offset), Layout() (after you changed its height); rail.rows[id], rail.selected. Every item
--- needs a tooltip, as every control does.
function K.Rail(parent, opts)
  opts = opts or {}
  local ground = groundFor(parent, opts)
  local r = CreateFrame("Frame", nil, parent)
  r.kitKind, r.kitGround, r.G = "rail", ground, GROUNDS[ground]
  r.groups, r.rows, r.made, r.caps = {}, {}, {}, {}
  r.off, r.range, r.view, r.icons, r.strayed = 0, 0, 0, false, false
  r.compact, r.wide, r.narrow = opts.compact and true or false, opts.width or RAIL_W, opts.narrow or RAIL_NARROW
  r.w = r.compact and r.narrow or r.wide
  r.onPick, r.onMenu = opts.onPick, opts.onMenu
  r:SetWidth(r.w)
  for name, fn in pairs(Rail) do r[name] = fn end
  r.scroll = CreateFrame("ScrollFrame", nil, r)
  r.child = CreateFrame("Frame", nil, r.scroll)
  r.child:SetSize(1, 1)
  r.scroll:SetScrollChild(r.child)
  r.rule = solid(r, "ARTWORK")
  hairH(r.rule)
  r.rule:SetColorTexture(rgba(r.G, "rule"))
  r.rule:Hide()
  r.up, r.down = railCaret(r, true), railCaret(r, false)
  r.up:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
  r.up:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, 0)
  r:SetScript("OnMouseWheel", railWheel)
  r:EnableMouseWheel(false)                               -- (Layout turns it on)
  return r
end

--- A LINK: it goes to another tab. No box: the label, a hairline under it, a trailing ">>".
function K.Link(parent, label, tip, onClick, opts)
  local ground = groundFor(parent, opts)
  local G = GROUNDS[ground]
  local b = CreateFrame("Button", nil, parent)
  b.kitKind, b.kitLabel, b.kitGround = "link", label, ground
  b.label = newText(b, "body", ground)
  b.label:SetPoint("LEFT", b, "LEFT", 0, 0)
  b.label:SetText((label or "") .. " \194\187")
  b.label:SetTextColor(rgba(G, "name"))
  local w = (b.label.GetStringWidth and b.label:GetStringWidth() or 0)
  b:SetSize(max(20, floor(w + 0.5)), M.row)
  b.rule = solid(b, "ARTWORK")
  b.rule:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 1)
  b.rule:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 1)
  hairH(b.rule)
  b.rule:SetColorTexture(rgba(G, "name"))
  function b:GetText() return self.kitLabel end
  --- A link whose target changes (a row of a list drawn again): its label, and its width with it.
  function b:SetText(text)
    self.kitLabel = text
    self.label:SetText((text or "") .. " \194\187")
    local sw = self.label.GetStringWidth and self.label:GetStringWidth() or 0
    self:SetWidth(max(20, floor((type(sw) == "number" and sw or 0) + 0.5)))
  end
  b.wash = solid(b, "HIGHLIGHT")
  b.wash:SetAllPoints()
  b.wash:SetColorTexture(rgba(G, "hover"))
  if onClick then b:SetScript("OnClick", onClick) end
  needsTip(b, tip, "link")
  return b
end

-- an edit box in the field's look: its hairlines turn to the caution colour while the cursor is in it; Escape and
-- Enter leave it. e:OnFocus(gained, lost) adds what a caller wants done at each (the kit's own scripts stay). `name`:
-- a global name for it (other addons leave a named box alone while it is typed in), or nil.
local function field(parent, ground, width, name)
  local G = GROUNDS[ground]
  local e = CreateFrame("EditBox", name, parent)
  e.kitGround = ground
  e:SetSize(width or 180, M.control)
  e:SetAutoFocus(false)
  e:SetTextInsets(6, 6, 0, 0)
  if rawget(_G, "GameFontHighlightSmall") then e:SetFontObject("GameFontHighlightSmall") end
  local file = e.GetFont and e:GetFont()
  if type(file) == "string" then pcall(e.SetFont, e, file, STYLES.body.size, "") end
  if e.SetShadowOffset then e:SetShadowOffset(0, 0) end
  e:SetTextColor(G.text[1], G.text[2], G.text[3])
  e.fill = solid(e, "BACKGROUND")
  e.fill:SetAllPoints()
  e.fill:SetColorTexture(G.field[1], G.field[2], G.field[3], 1)
  e.edges = edges(e, e, "BORDER")
  paintEdges(e.edges, G.rule[1], G.rule[2], G.rule[3], 1)
  e:SetScript("OnEscapePressed", e.ClearFocus)
  e:SetScript("OnEnterPressed", e.ClearFocus)
  e:SetScript("OnEditFocusGained", function(self)
    paintEdges(self.edges, rgba(G, "caution"))
    if self.kitGained then self.kitGained(self) end
  end)
  e:SetScript("OnEditFocusLost", function(self)
    paintEdges(self.edges, G.rule[1], G.rule[2], G.rule[3], 1)
    if self.kitLost then self.kitLost(self) end
  end)
  function e:OnFocus(gained, lost) self.kitGained, self.kitLost = gained, lost end
  return e
end

--- A TEXT FIELD: one line to type in or to copy from, in the field's look. opts = { width, ground, maxLetters, name }.
--- Returns the edit box (set its scripts as you would: OnTextChanged, OnEnterPressed; for focus, field:OnFocus(
--- gained, lost), which keeps the kit's own). It requires a tooltip like every control.
function K.Field(parent, tip, opts)
  local e = field(parent, groundFor(parent, opts), opts and opts.width, opts and opts.name)
  e.kitKind = "field"
  if opts and opts.maxLetters then e:SetMaxLetters(opts.maxLetters) end
  needsTip(e, tip, "field")
  return e
end

-- The slider (0.7.4, the user: "instead of fixed values, make it a slider with a text input also"): a track with a
-- thumb and, at its right, the number to type. What it holds is its own (`value`): the game's slider under it only
-- draws the thumb and reports the drag.
local SLIDER_FIELD = 44                                    -- the number field's width
local SLIDER_THUMB_W, SLIDER_THUMB_H, SLIDER_TROUGH = 8, 14, 4

local Slide = {}

-- three decimals at most: 0.1 + 0.2 is 0.3
local function tidy(v) return floor(v * 1000 + 0.5) / 1000 end

--- A number held to the slider's range, whole where its step is whole; nil for what is no number. A typed or saved
--- number need not sit on a step: 93 on a slider of fives stays 93.
function Slide:Clamp(v)
  if type(v) ~= "number" or v ~= v then return nil end
  v = max(self.min, min(self.max, v))
  if self.step >= 1 then v = floor(v + 0.5) end
  return tidy(max(self.min, min(self.max, v)))
end

--- The nearest step to a number (where a drag lands).
function Slide:Snap(v)
  if type(v) ~= "number" or v ~= v then return nil end
  return self:Clamp(self.min + floor((v - self.min) / self.step + 0.5) * self.step)
end

--- The number in a typed text ("60", " 60 % ", "0,5"), not yet clamped; nil for junk.
function Slide:Parse(text)
  if type(text) ~= "string" then return nil end
  local n = text:match("^%s*(%-?%d*[%.,]?%d*)%s*%%?%s*$")
  if not n or not n:find("%d") then return nil end
  return tonumber((n:gsub(",", ".")))
end

--- The value as the field shows it: "60%".
function Slide:Text() return tostring(self.value) .. self.suffix end

local function paintSlider(s)
  s.quiet = true
  s.track:SetValue(s.value)
  s.quiet = false
  if not s.typing then s.field:SetText(s:Text()) end
end

-- the player's doing: hold the number, draw it, tell the caller when it changed (or when the hand is lifted)
local function slideTo(s, v, final, always)
  v = s:Clamp(v)
  if v == nil or s.kitDead then return end
  local changed = v ~= s.value
  s.value = v
  paintSlider(s)
  s.field:SetText(s:Text())                                -- (dragged or stepped over a half-typed number: that is gone)
  if (changed or always) and s.kitChange then s.kitChange(v, final) end
end

--- Set it from code: never calls onChange. While the player drags it, their hand wins.
function Slide:SetValue(v)
  if self.dragging then return end
  self.value = self:Clamp(v) or self.value
  paintSlider(self)
end
function Slide:GetValue() return self.value end

--- Move it by n steps, as the mouse wheel does: to the next step up or down.
function Slide:Nudge(n)
  local now = (self.value - self.min) / self.step
  local to = n > 0 and floor(now + 0.001) + n or ceil(now - 0.001) + n
  slideTo(self, self.min + to * self.step, true)
end

--- Take what is typed in its field; junk puts the old number back.
function Slide:Commit()
  slideTo(self, self:Parse(self.field:GetText()), true)
  self.field:SetText(self:Text())
end

--- One that can't be used now: faint, no drag, no typing. Its parts let the pointer through to the whole, whose
--- tooltip still answers.
function Slide:SetUsable(on)
  on = on and true or false
  if not on and self.typing then self.field:ClearFocus() end
  self.kitDead = not on or nil
  local G = self.G
  self.track:EnableMouse(on)
  self.field:EnableMouse(on)
  self.thumb:SetColorTexture(rgba(G, on and "fill" or "faint"))
  self.done:SetShown(on)
  self.field:SetTextColor(rgba(G, on and "text" or "faint"))
end

--- Give it another job (a slider used again by a menu or a form): opts as K.Slider's min, max, step, suffix, value
--- and onChange. It does not call onChange.
function Slide:Setup(opts)
  self.dragging, self.typing = false, false
  self.min, self.max = opts.min or 0, opts.max or 100
  if self.max < self.min then self.max = self.min end
  self.step = type(opts.step) == "number" and opts.step > 0 and opts.step or 1
  self.suffix = opts.suffix or ""
  self.kitChange = opts.onChange
  self.value = self:Clamp(opts.value) or self:Clamp(self.min)
  self.quiet = true
  self.track:SetMinMaxValues(self.min, self.max)
  self.track:SetValueStep(self.step)
  self.quiet = false
  paintSlider(self)
end

--- A SLIDER: a number between two ends. A track with a thumb to drag, the mouse wheel steps it, and a small field at
--- its right to type it exactly (Enter, or leaving the field, applies it, held to the ends; junk puts the old number
--- back). opts = { width (200), ground, min (0), max (100), step (1), value, suffix ("%"), onChange = function(v,
--- final) }: final is false while the thumb is dragged and true when it is let go, typed or stepped. Methods:
--- SetValue(v) (does not call onChange), GetValue(), SetUsable(bool), Setup(opts) (the same slider for another number).
function K.Slider(parent, tip, opts)
  opts = opts or {}
  local ground = groundFor(parent, opts)
  local G = GROUNDS[ground]
  local s = CreateFrame("Frame", nil, parent)
  s.kitKind, s.kitGround, s.G = "slider", ground, G
  s:SetSize(opts.width or 200, M.control)
  s:EnableMouse(true)
  for name, fn in pairs(Slide) do s[name] = fn end
  s.field = field(s, ground, SLIDER_FIELD)
  s.field:SetPoint("RIGHT", s, "RIGHT", 0, 0)
  s.field:SetTextInsets(4, 4, 0, 0)
  s.field:SetJustifyH("RIGHT")
  s.field:SetMaxLetters(8)
  local track = CreateFrame("Slider", nil, s)
  s.track = track
  track:SetPoint("LEFT", s, "LEFT", 0, 0)
  track:SetPoint("RIGHT", s.field, "LEFT", -M.pad, 0)
  track:SetHeight(M.control)
  track:SetOrientation("HORIZONTAL")
  if track.SetObeyStepOnDrag then track:SetObeyStepOnDrag(true) end
  track:EnableMouse(true)
  local trough = solid(track, "BACKGROUND")
  trough:SetPoint("LEFT", track, "LEFT", 0, 0)
  trough:SetPoint("RIGHT", track, "RIGHT", 0, 0)
  trough:SetHeight(SLIDER_TROUGH)
  trough:SetColorTexture(rgba(G, "trough"))
  s.thumb = solid(track, "OVERLAY")
  s.thumb:SetSize(SLIDER_THUMB_W, SLIDER_THUMB_H)
  track:SetThumbTexture(s.thumb)
  s.done = solid(track, "ARTWORK")                         -- (the part of the trough behind the thumb)
  s.done:SetPoint("LEFT", track, "LEFT", 0, 0)
  s.done:SetPoint("RIGHT", s.thumb, "CENTER", 0, 0)
  s.done:SetHeight(SLIDER_TROUGH)
  s.done:SetColorTexture(rgba(G, "rule"))

  track:SetScript("OnValueChanged", function(_, v)
    if not s.quiet then slideTo(s, s:Snap(v), not s.dragging) end
  end)
  local function letGo()
    if not s.dragging then return end
    s.dragging = false
    slideTo(s, s.value, true, true)
  end
  track:SetScript("OnMouseDown", function(_, button)
    if s.kitDead or (button and button ~= "LeftButton") then return end
    s.dragging = true
  end)
  track:SetScript("OnMouseUp", letGo)
  track:SetScript("OnHide", letGo)                         -- (closed under the hand: what was dragged to stands)
  local function wheel(_, delta) if not s.dragging then s:Nudge((delta or 0) > 0 and 1 or -1) end end
  for _, f in ipairs({ s, track }) do
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", wheel)
  end
  s.field:SetScript("OnEnterPressed", function(self) s:Commit(); self:ClearFocus() end)
  s.field:SetScript("OnEscapePressed", function(self) self:SetText(s:Text()); self:ClearFocus() end)
  s.field:OnFocus(function(self)
    s.typing = true
    self:HighlightText()
  end, function(self)
    s.typing = false
    self:HighlightText(0, 0)
    s:Commit()
  end)

  s:Setup(opts)
  s:SetUsable(true)
  needsTip(s, tip, "slider")
  if tip ~= nil then
    -- its two parts answer the pointer with the whole's tooltip
    local function whole()
      local spec = s.kitTip
      if type(spec) == "function" then spec = spec(s) end
      return spec
    end
    K.Tip(track, whole)
    K.Tip(s.field, whole)
  end
  return s
end

--- A SWATCH: a small chip of a colour, clicked to change it. Its ground's two shades show behind a colour that is
--- seen through. opts = { size (16), ground }. Methods: SetColor(r, g, b, a) (no r: empty, no colour is set),
--- GetColor(), SetUsable(bool). onClick(swatch, mouseButton).
function K.Swatch(parent, tip, onClick, opts)
  local ground = groundFor(parent, opts)
  local G = GROUNDS[ground]
  local size = opts and opts.size or 16
  local b = CreateFrame("Button", nil, parent)
  b.kitKind, b.kitGround, b.G = "swatch", ground, G
  b:SetSize(size, size)
  b.back = solid(b, "BACKGROUND")
  b.back:SetAllPoints()
  b.back:SetColorTexture(rgba(G, "field"))
  b.half = solid(b, "BORDER")
  b.half:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
  b.half:SetPoint("BOTTOMRIGHT", b, "BOTTOM", 0, 0)
  b.half:SetColorTexture(rgba(G, "text"))
  b.chip = solid(b, "ARTWORK")
  b.chip:SetAllPoints()
  b.edges = edges(b, b, "OVERLAY")
  b.wash = solid(b, "HIGHLIGHT")
  b.wash:SetAllPoints()
  b.wash:SetColorTexture(rgba(G, "hover"))
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
  function b:SetColor(r, g, bl, a)
    if type(r) ~= "number" then
      self.kitColor = nil
      self.chip:Hide()
      self.half:Hide()
      return
    end
    a = a or 1
    self.kitColor = { r, g, bl, a }
    self.chip:SetColorTexture(r, g, bl, a)
    self.chip:Show()
    self.half:SetShown(a < 1)
  end
  function b:GetColor()
    local c = self.kitColor
    if c then return c[1], c[2], c[3], c[4] end
  end
  function b:SetUsable(on)
    self.kitUsable = on and true or false
    self:SetEnabled(on and true or false)
    paintEdges(self.edges, rgba(G, on and "rule" or "faint"))
  end
  b:SetColor(nil)
  b:SetUsable(true)
  if onClick then b:SetScript("OnClick", onClick) end
  needsTip(b, tip, "swatch")
  return b
end

local NO_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"      -- an item the game has no icon for (yet)

--- AN ITEM SLOT (0.7.4-beta2): a square that holds one item. An item from the bags let go of over it, or clicked onto it
--- while the cursor carries it, goes back to its bag; the slot holds it then and calls onDrop. opts = { size (40),
--- ground, onDrop = function(id), onClick = function(slot, mouseButton) (a click, left or right, on a slot that holds an
--- item, with none on the cursor: to empty it) }. Methods: SetItem(id) (nil: empty; it does not call onDrop), GetItem(),
--- SetUsable(bool).
function K.ItemSlot(parent, tip, opts)
  opts = opts or {}
  local ground = groundFor(parent, opts)
  local G = GROUNDS[ground]
  local size = opts.size or 40
  local b = CreateFrame("Button", nil, parent)
  b.kitKind, b.kitGround, b.G = "itemslot", ground, G
  b:SetSize(size, size)
  b.fill = solid(b, "BACKGROUND")
  b.fill:SetAllPoints()
  b.fill:SetColorTexture(rgba(G, "trough"))
  b.plus = newText(b, "mid", ground)                         -- (the empty look: something goes in here)
  b.plus:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.plus:SetText("+")
  b.plus:SetTextColor(rgba(G, "faint"))
  b.icon = solid(b, "ARTWORK")
  b.icon:SetAllPoints()
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.edges = edges(b, b, "OVERLAY")
  b.wash = solid(b, "HIGHLIGHT")
  b.wash:SetAllPoints()
  b.wash:SetColorTexture(rgba(G, "hover"))
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
  function b:SetItem(id)
    self.kitItem = id
    self.icon:SetShown(id ~= nil)
    self.plus:SetShown(id == nil)
    if id == nil then return end
    local _, icon = ns.wow.itemInfo(id)
    self.icon:SetTexture(icon or NO_ICON)
  end
  function b:GetItem() return self.kitItem end
  function b:SetUsable(on)
    self.kitUsable = on and true or false
    self:SetEnabled(on and true or false)
    paintEdges(self.edges, rgba(G, on and "rule" or "faint"))
  end
  -- what the cursor carries, if it is an item: true when the slot took it
  local function catch()
    local id = b.kitUsable and ns.wow.cursorItem()
    if not id then return false end
    ns.wow.clearCursor()
    b:SetItem(id)
    if opts.onDrop then opts.onDrop(id) end
    return true
  end
  b:SetScript("OnReceiveDrag", catch)                        -- (dragged here and let go of)
  b:SetScript("OnClick", function(self, button)              -- (or picked up with a click, and clicked here)
    if catch() or not (self.kitUsable and self.kitItem ~= nil) then return end
    if opts.onClick then opts.onClick(self, button) end
  end)
  b:SetItem(nil)
  b:SetUsable(true)
  needsTip(b, tip, "item slot")
  return b
end

--- A SCROLL BAR for a list or a page you scroll yourself: a trough and a thumb in plain colour. onScroll(offset)
--- runs when the player drags it; bar:SetRange(maxOffset) and bar:SetOffset(n) never call it. Hidden while there is
--- nothing to scroll. Read the offset from the callback, never from GetValue.
function K.Scroll(parent, onScroll, opts)
  local ground = groundFor(parent, opts)
  local G = GROUNDS[ground]
  local s = CreateFrame("Slider", nil, parent)
  s.kitKind, s.kitGround = "scroll", ground
  s:SetWidth(10)
  s:SetOrientation("VERTICAL")
  s:SetValueStep(1)
  if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
  local track = solid(s, "BACKGROUND")
  track:SetAllPoints()
  track:SetColorTexture(G.trough[1], G.trough[2], G.trough[3], 1)
  local thumb = solid(s, "OVERLAY")
  thumb:SetSize(10, 36)
  thumb:SetColorTexture(G.rule[1], G.rule[2], G.rule[3], 1)
  s:SetThumbTexture(thumb)
  s.max, s.quiet = 0, false
  s:SetScript("OnValueChanged", function(self, value)
    if self.quiet then return end
    if type(value) == "number" and onScroll then onScroll(floor(value + 0.5)) end
  end)
  function s.SetRange(self, maxOffset)
    self.max = max(0, maxOffset or 0)
    self.quiet = true
    self:SetMinMaxValues(0, self.max)
    self.quiet = false
    self:SetShown(self.max > 0)
  end
  function s.SetOffset(self, n)
    self.quiet = true
    self:SetValue(n or 0)
    self.quiet = false
  end
  s:SetRange(0)
  K.Tip(s, opts and opts.tip or { title = "Scroll", text = "Drag it, or turn the mouse wheel over what it scrolls." })
  return s
end

--- A SEARCH BOX: a field with hairlines that turn to the caution colour while typing, a hint in faint, an "x" that
--- empties it. onChange(text). opts = { width, tip, ground, name }. The edit box is returned; box.clear is the "x".
function K.Search(parent, hint, onChange, opts)
  local ground = groundFor(parent, opts)
  local G = GROUNDS[ground]
  local e = field(parent, ground, opts and opts.width or 180, opts and opts.name)
  e.kitKind, e.kitLabel = "search", hint
  e:SetMaxLetters(60)
  e:SetTextInsets(6, 20, 0, 0)
  e.hint = newText(e, "body", ground)
  e.hint:SetPoint("LEFT", e, "LEFT", 6, 0)
  e.hint:SetText(hint or "Search")
  e.hint:SetTextColor(G.faint[1], G.faint[2], G.faint[3])
  local clear = CreateFrame("Button", nil, e)
  clear:SetSize(16, 16)
  clear:SetPoint("RIGHT", e, "RIGHT", -2, 0)
  clear.label = newText(clear, "body", ground)
  clear.label:SetPoint("CENTER", clear, "CENTER", 0, 0)
  clear.label:SetText("x")
  clear.label:SetTextColor(G.faint[1], G.faint[2], G.faint[3])
  clear:SetScript("OnClick", function() e:SetText(""); e:ClearFocus() end)
  K.Tip(clear, { title = "Clear", text = "Empty the search box." })
  clear:Hide()
  e.clear = clear
  e:SetScript("OnTextChanged", function(self)
    local text = self:GetText() or ""
    self.hint:SetShown(text == "")
    self.clear:SetShown(text ~= "")
    if onChange then onChange(text) end
  end)
  K.Tip(e, opts and opts.tip or { title = hint or "Search", text = "Type to narrow the list.", hints = { "Ctrl+K: put the cursor here." } })
  return e
end

---------------------------------------------------------------------------
-- The reader: a column of prose you scroll (the Guide, What's new, a Help page). Its blocks are wrapped to its
-- width and stacked, each kind with its face and the air above it; the game measures the heights.
---------------------------------------------------------------------------

local BLOCKS = {
  title = { style = "mid", gap = 18, role = "heading" },      -- a page's title, a version
  head = { style = "head", gap = 14, role = "heading" },      -- a section
  p = { style = "prose", gap = 7 },
  item = { style = "prose", gap = 5, indent = 14, dot = true },   -- a bullet, with a hanging indent
  code = { style = "prose", gap = 2, indent = 14, role = "faint" },
  note = { style = "prose", gap = 7, role = "faint" },
}
K.BLOCKS = { "title", "head", "p", "item", "code", "note", "gap" }

local Reader = {}

local function readerText(r, style)
  local list = r.pool[style]
  if not list then list = {}; r.pool[style] = list end
  local n = (r.used[style] or 0) + 1
  r.used[style] = n
  local fs = list[n]
  if not fs then
    fs = newText(r.child, style, r.kitGround)
    fs:SetWordWrap(true)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    list[n] = fs
  end
  return fs
end

-- a wrapped string's height: the game's own measure; a client that can't measure gets an estimate
local function wrappedHeight(fs, text, w, style)
  local h = fs.GetStringHeight and fs:GetStringHeight()
  if type(h) == "number" and h > 0 then return h end
  local st = STYLES[style]
  local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  return ceil(max(#plain * st.size * 0.5, 1) / max(w, 60)) * (st.h + (st.spacing or 0))
end

--- Scroll to an offset in pixels (held to what there is to scroll).
function Reader:ScrollTo(offset)
  offset = max(0, min(floor((offset or 0) + 0.5), self.range))
  self.off = offset
  self.scroll:SetVerticalScroll(offset)
  self.bar:SetOffset(offset)
  if self.onChange then self.onChange(self) end
end

--- Wrap every block to the reader's width again and stack them: call it when the reader changed size. Returns the
--- height of what it holds (reader.height; reader.range is how far it scrolls).
function Reader:Layout()
  local w, h = self.scroll:GetWidth(), self.scroll:GetHeight()
  if type(w) ~= "number" or w < 50 then w = 520 end
  if type(h) ~= "number" or h < 50 then h = 400 end
  local y = 2
  for i, row in ipairs(self.rows) do
    if row.kind == "gap" then
      y = y + row.h
    else
      local B = row.B
      if i > 1 then y = y + B.gap end
      local x = 2 + (B.indent or 0)
      local tw = max(40, w - x - 8)
      at(row.fs, self.child, x, y)
      row.fs:SetWidth(tw)
      if row.dot then at(row.dot, self.child, x - 9, y + 6) end
      y = y + wrappedHeight(row.fs, row.text, tw, B.style)
    end
  end
  y = y + 8
  self.height = y
  self.child:SetSize(w, max(y, 1))
  self.range = max(0, floor(y - h + 0.5))
  self.bar:SetRange(self.range)
  self:ScrollTo(min(self.off, self.range))
  return y
end

--- What it shows from now on, from the top: blocks = { { kind, text[, c] }, ... }. kind: "title" (a page's title,
--- in the display face), "head" (a section), "p" (a paragraph; a bare string is one), "item" (a bullet, with a
--- hanging indent), "code" (indented, faint), "note" (faint), or "gap" ({ kind = "gap", h = 8 }: air). `c`: a role
--- or { r, g, b } in place of the kind's own colour. A control's name inside a text is yours to colour:
--- K.Code("name", ground) .. "New board..." .. "|r". Returns the height.
function Reader:SetBlocks(blocks)
  for style in pairs(self.used) do self.used[style] = 0 end
  local rows, dots = self.rows, 0
  for i = #rows, 1, -1 do rows[i] = nil end
  for _, b in ipairs(blocks or {}) do
    if type(b) == "string" then b = { kind = "p", text = b } end
    if b.kind == "gap" then
      rows[#rows + 1] = { kind = "gap", h = b.h or 8, text = "" }
    else
      local B = BLOCKS[b.kind] or BLOCKS.p
      local fs = readerText(self, B.style)
      local text = tostring(b.text or "")
      fs:SetText(text)
      fs:SetTextColor(rgba(self.G, b.c or B.role, "text"))
      fs:Show()
      local row = { kind = BLOCKS[b.kind] and b.kind or "p", B = B, fs = fs, text = text }
      if B.dot then
        dots = dots + 1
        local d = self.dots[dots]
        if not d then
          d = solid(self.child, "ARTWORK")
          sized(d, 3, 3)
          self.dots[dots] = d
        end
        d:SetColorTexture(self.G.rule[1], self.G.rule[2], self.G.rule[3], 1)
        d:Show()
        row.dot = d
      end
      rows[#rows + 1] = row
    end
  end
  for style, list in pairs(self.pool) do
    for i = (self.used[style] or 0) + 1, #list do list[i]:Hide() end
  end
  for i = dots + 1, #self.dots do self.dots[i]:Hide() end
  self.off = 0
  return self:Layout()
end

--- The text it shows, a block a line (colour codes and all).
function Reader:GetText()
  local out = {}
  for i, row in ipairs(self.rows) do out[i] = row.text end
  return table.concat(out, "\n")
end

--- A READER: a column of prose the player scrolls, with the wheel or its bar (hidden while everything fits).
--- Anchor it like any frame; reader:SetBlocks(blocks) fills it, reader:Layout() wraps it again after a resize,
--- reader:ScrollTo(offset), reader:GetText(). opts = { ground, onChange = function(reader) (after every scroll
--- and layout: reader.off, reader.range, reader.height) }. reader.scroll is its scroll frame, reader.bar its bar,
--- reader.rows what it shows.
function K.Reader(parent, opts)
  local ground = groundFor(parent, opts)
  local r = CreateFrame("Frame", nil, parent)
  r.kitKind, r.kitGround, r.G = "reader", ground, GROUNDS[ground]
  r.rows, r.pool, r.used, r.dots = {}, {}, {}, {}
  r.off, r.range, r.height = 0, 0, 0
  r.onChange = opts and opts.onChange
  r.scroll = CreateFrame("ScrollFrame", nil, r)
  r.scroll:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
  r.scroll:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -14, 0)
  r.child = CreateFrame("Frame", nil, r.scroll)
  r.child:SetSize(1, 1)
  r.scroll:SetScrollChild(r.child)
  for name, fn in pairs(Reader) do r[name] = fn end
  r.bar = K.Scroll(r, function(offset) r:ScrollTo(offset) end, { ground = ground })
  r.bar:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, 0)
  r.bar:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
  r.scroll:EnableMouseWheel(true)
  r.scroll:SetScript("OnMouseWheel", function(_, delta) r:ScrollTo(r.off - (delta or 0) * 48) end)
  return r
end

---------------------------------------------------------------------------
-- A dialog: a small window of its own (the New board dialog, a Help page, the tutorial). The frame around it is
-- the game's panel frame (title bar, close button: what players know from every Blizzard panel); what is inside
-- is ours. A client without that template gets a leather frame with a brass edge.
---------------------------------------------------------------------------

local PANEL_TOP, PANEL_L, PANEL_R, PANEL_B, PANEL_PAD = 24, 4, 6, 4, 4

--- A DIALOG: K.Dialog(name, opts) → frame, page. opts = { width, height, title, ground ("parchment"), strata
--- ("DIALOG") }. It starts hidden; Show it. The player drags it by any part (frame.moved is then true), its X and
--- Escape close it (give it a name for Escape). frame.inside is the frame to build in (the paper), frame.page its
--- page; frame:SetDialogTitle(text) changes the title.
function K.Dialog(name, opts)
  opts = opts or {}
  local ground = groundOf(opts.ground)
  local ok, f = pcall(CreateFrame, "Frame", name, UIParent, "ButtonFrameTemplate")
  if not ok or type(f) ~= "table" then f = CreateFrame("Frame", name, UIParent) end
  local panel = type(f.Inset) == "table"
  f:Hide()
  f.kitKind, f.kitGround = "dialog", ground
  f:SetSize(opts.width or 380, opts.height or 280)
  f:SetFrameStrata(opts.strata or "DIALOG")
  f:SetToplevel(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); self.moved = true end)
  f:SetClampedToScreen(true)
  f.inside = CreateFrame("Frame", nil, f)
  if panel then
    local hide = rawget(_G, "ButtonFrameTemplate_HidePortrait")
    if type(hide) == "function" then pcall(hide, f) end
    f.Inset:ClearAllPoints()
    f.Inset:SetPoint("TOPLEFT", f, "TOPLEFT", PANEL_L, -PANEL_TOP)
    f.Inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PANEL_R, PANEL_B)
    f.inside:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", PANEL_PAD, -PANEL_PAD)
    f.inside:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -PANEL_PAD, PANEL_PAD)
    if type(f.CloseButton) == "table" then f.CloseButton:SetScript("OnClick", function() f:Hide() end) end
  else
    local L = GROUNDS.leather
    local bg = solid(f, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(L.ground[1], L.ground[2], L.ground[3], 0.97)
    paintEdges(edges(f, f, "BORDER"), L.rule[1], L.rule[2], L.rule[3], 1)
    f.plainTitle = newText(f, "body", "leather")
    f.plainTitle:SetPoint("TOP", f, "TOP", 0, -7)
    f.plainTitle:SetTextColor(L.heading[1], L.heading[2], L.heading[3])
    f.close = K.Action(f, "x", { title = "Close", text = "Close this window (Escape does too)." },
      function() f:Hide() end, { ground = "leather", width = 20 })
    f.close:SetHeight(18)
    f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -3, -3)
    f.inside:SetPoint("TOPLEFT", f, "TOPLEFT", PANEL_L, -PANEL_TOP)
    f.inside:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PANEL_L, PANEL_B)
  end
  f.page = K.Ground(f.inside, ground)
  function f:SetDialogTitle(text)
    text = text or ""
    self.kitTitle = text
    if self.plainTitle then self.plainTitle:SetText(text)
    elseif type(self.SetTitle) == "function" then pcall(self.SetTitle, self, text)
    elseif type(self.TitleContainer) == "table" and type(self.TitleContainer.TitleText) == "table" then
      self.TitleContainer.TitleText:SetText(text)
    end
  end
  if opts.title then f:SetDialogTitle(opts.title) end
  local special = rawget(_G, "UISpecialFrames")
  if name and type(special) == "table" then special[#special + 1] = name end      -- Escape closes it
  return f, f.page
end

---------------------------------------------------------------------------
-- The pattern page (/hc kit): every part on both grounds, to judge a look before a tab is moved onto it
---------------------------------------------------------------------------

local pattern

local SAMPLE_TIP = { title = "A reading", kind = "Reading", state = "Now: counting", on = true,
  text = "What it is, in one sentence, as a talent's description reads.",
  rows = { { "Gear and buffs", "+47" }, { "Your own", "81" } },
  caution = "In combat the game hides this: the value is the last one read.",
  hints = { "Click: what a click does.", "Right-click: Add tile..., Its tracker." } }

local function patternControls(frame, x0, ground)
  local c = {}
  local opts = { ground = ground }
  local function put(b, x, y) b:SetPoint("TOPLEFT", frame, "TOPLEFT", x0 + x, -y); return b end
  c.action = put(K.Action(frame, "New board...", { title = "Action", kind = "Action", text = "A filled plate: it does one thing." }, nil, opts), 12, 312)
  c.danger = put(K.Action(frame, "Delete", { title = "Danger", kind = "Action", text = "A plate in the bad colour: Delete, Reset.",
    warn = "This can't be undone." }, nil, { ground = ground, danger = true }), 112, 312)
  c.dead = put(K.Action(frame, "Not now", { title = "Disabled", kind = "Action", text = "Faint, no fill: it can't be used now." }, nil, opts), 212, 312)
  c.dead:SetUsable(false)
  c.on = put(K.Toggle(frame, { title = "Toggle", kind = "Toggle", state = "Now: on your HUD", on = true,
    text = "A pill with a box: ticked is on.", hints = { "Click: keep it only here." } }, nil, opts), 12, 340)
  c.on:SetState("On HUD", true)
  c.off = put(K.Toggle(frame, { title = "Toggle", kind = "Toggle", state = "Now: only here", on = false,
    text = "An empty box is off.", hints = { "Click: put it on your HUD." } }, nil, opts), 128, 340)
  c.off:SetState("Only here", false)
  c.warn = put(K.Toggle(frame, { title = "Toggle", kind = "Toggle", state = "Now: needs a look", on = "warn",
    text = "The box in the caution colour: it needs a look." }, nil, opts), 244, 340)
  c.warn:SetState("Look", "warn")
  c.read = put(K.Toggle(frame, { title = "A state, read only", kind = "State", state = "Now: counting", on = true,
    text = "A lamp and a word with no outline: nothing to click. Lit green is on." }, nil, { ground = ground, readOnly = true }), 12, 368)
  c.read:SetState("Counting", true)
  c.menu = put(K.MenuButton(frame, "Filters", { title = "Menu button", kind = "Menu", text = "A field with a caret: it opens a list.",
    hints = { "Click: the list." } }, function(self)
    if ns.Menu then ns.Menu.Show(self, { { text = "A menu", title = true }, { text = "One" }, { text = "Two", checked = true } }) end
  end, opts), 128, 368)
  c.tabs = put(K.Tabs(frame, { "I  First", "II  Second", "III  Third" }, nil, { ground = ground, width = 104,
    tips = { { title = "Tab", kind = "Tab", text = "Joined, filled when selected: it switches a page." },
      { title = "Tab", kind = "Tab", text = "Joined, filled when selected." }, { title = "Tab", kind = "Tab", text = "Joined, filled when selected." } } }), 12, 398)
  c.link = put(K.Link(frame, "Packs", { title = "Link", kind = "Link", text = "No box, underlined: it goes to another tab.",
    hints = { "Click: the Packs tab." } }, nil, opts), 334, 402)
  c.search = put(K.Search(frame, "Search", nil, { ground = ground, width = 170 }), 12, 430)
  c.slider = put(K.Slider(frame, { title = "Slider", kind = "Slider", text = "A number between two ends.",
    hints = { "Drag it, or turn the mouse wheel over it.", "Type a number, then Enter." } },
    { ground = ground, width = 160, value = 60, suffix = "%" }), 194, 430)
  c.swatch = put(K.Swatch(frame, { title = "Swatch", kind = "Colour", text = "A chip of the colour you chose." }, nil,
    { ground = ground, size = 22 }), 366, 430)
  c.swatch:SetColor(0.25, 0.65, 1, 0.6)
  c.slot = put(K.ItemSlot(frame, { title = "Item slot", kind = "Slot", text = "Holds one item: drag one here from your bags.",
    hints = { "Click it: empty it." } }, { ground = ground, size = 30, onClick = function(self) self:SetItem(nil) end }), 250, 365)
  -- a window's tabs as a list: with labels, with icons only, and with more rows than room (the wheel, a caret)
  local function rail(x, packs, compact)
    local function item(id, label, icon)
      return { id = id, label = label, icon = "Interface\\Icons\\" .. icon,
        tip = { title = label, kind = "Tab", text = "A row of a rail: a tab of the whole window.", click = "Click: fill it.", anchor = "ANCHOR_RIGHT" } }
    end
    local list = {}
    for i = 1, packs do list[i] = item("p" .. i, "Pack " .. i, "INV_Misc_Bag_08") end
    local r = put(K.Rail(frame, { ground = ground, width = 146, narrow = 40, compact = compact }), x, 532)
    r:SetHeight(130)
    r:SetGroups({ { items = { item("one", "The open tab", "INV_Misc_Note_01"), item("two", "Another tab", "INV_Misc_Spyglass_03") } },
      { caption = "A CAPTION", items = list }, { foot = true, items = { item("foot", "At the foot", "INV_Misc_Wrench_01") } } })
    r:Select("one")
    return r
  end
  c.rail, c.railNarrow, c.railLong = rail(12, 1), rail(170, 1, true), rail(222, 4)
  return c
end

local function drawPattern(p, title)
  local name = K.Code("name", p.ground)
  p:Begin()
  p:Text("head", M.margin, 8, 200, title)
  p:Caption(220, 12, 170, "ONE PIXEL AT ANY SCALE", "RIGHT")
  -- a box of rows you read (17), with the states' words
  local x, y, w = M.margin, 30, 180
  p:Box(x, y, w, M.cap + 5 * M.row + 6, "A BOX OF ROWS (17)")
  local ry = y + M.cap
  p:Row(x + M.pad, ry, w - 2 * M.pad, "Dodge", "4.4%")
  p:Row(x + M.pad, ry + M.row, w - 2 * M.pad, "Fire", "12", { mark = { 0.80, 0.24, 0.08 } })
  p:Row(x + M.pad, ry + 2 * M.row, w - 2 * M.pad, "Its tracker off", "off", { valueColor = "faint" })
  p:Row(x + M.pad, ry + 3 * M.row, w - 2 * M.pad, "Hidden in combat", "94.8", { valueColor = "faint" })
  p:Row(x + M.pad, ry + 4 * M.row, w - 2 * M.pad, "No answer", "-", { valueColor = "faint" })
  p:Hover(x + M.pad, ry, w - 2 * M.pad, M.row, SAMPLE_TIP)
  -- boxed numbers in the display face
  x = M.margin + w + M.gap
  p:Box(x, y, 96, 62, "ARMOR")
  p:Text("num", x, y + M.cap + 6, 96, "1,439", "CENTER")
  p:Box(x + 96 + M.gap, y, 92, 62, "CRIT")
  p:Text("mid", x + 96 + M.gap, y + M.cap + 10, 92, "18.1%", "CENTER")
  -- a pill, marks
  p:Box(x, y + 62 + M.gap, 194, 39, "MARKS AND A PILL")
  p:Mark(x + 10, y + 62 + M.gap + 21, "text", true)
  p:Mark(x + 26, y + 62 + M.gap + 21, "text", false)
  p:Mark(x + 42, y + 62 + M.gap + 21, "good", true)
  p:Mark(x + 58, y + 62 + M.gap + 21, "bad", true)
  p:Mark(x + 74, y + 62 + M.gap + 21, "caution", true)
  p:Pill(x + 110, y + 62 + M.gap + 16, 60, 18)
  p:Text("body", x + 110, y + 62 + M.gap + 19, 60, "+47", "CENTER", "good")
  -- bars: empty, part, full
  x, y = M.margin, 30 + M.cap + 5 * M.row + 6 + M.gap
  p:Box(x, y, 180, 60, "BARS: THE FILL CHANGES WHEN FULL")
  p:Bar(x + M.pad, y + M.cap + 4, 164, 7, 0)
  p:Bar(x + M.pad, y + M.cap + 17, 164, 7, 0.62)
  p:Bar(x + M.pad, y + M.cap + 30, 164, 7, 1)
  -- rows you click (20): hover washes them, one is selected
  x = M.margin + 180 + M.gap
  p:Box(x, y, 194, M.cap + 3 * M.pick + 4, "ROWS YOU CLICK (20)")
  for i = 0, 2 do
    local py = y + M.cap + i * M.pick
    if i == 1 then p:Line(x + 1, py, 192, M.pick, "select") end
    p:Text("body", x + M.pad, py + 4, 120, i == 1 and "The selected row" or "A row to pick")
    p:Text("body", x + 130, py + 4, 56, i == 1 and "1,204" or "87", "RIGHT")
    p:Hover(x + 1, py, 192, M.pick, { title = "A row you click", kind = "Row", text = "Twenty high, washed on hover; the selected one keeps its wash." })
  end
  -- prose with a control's name in it; the five controls sit under it (retained, made once)
  p:Para(M.margin, 230, 380, 62,
    "Prose is set like this: 12, with air between the lines. A control's name, like " .. name .. "New board...|r, is in the name colour; "
    .. "a caption is tiny capitals; a number in a row is the text face, a boxed number the display face.")
  p:Caption(M.margin, 297, 380, "THE FIVE CONTROLS AND AN ITEM SLOT; A SEARCH BOX, A SLIDER, A SWATCH")
  p:Para(M.margin, 462, 380, 50,
    "Good " .. K.Code("good", p.ground) .. "+12|r, bad " .. K.Code("bad", p.ground) .. "-3|r, caution " .. K.Code("caution", p.ground)
    .. "about 14|r, faint " .. K.Code("faint", p.ground) .. "off|r. Hover anything: every tooltip here is the one grammar.")
  p:Caption(M.margin, 516, 380, "A RAIL: A WINDOW'S TABS; ICONS ONLY; MORE ROWS THAN ROOM")
  p:Finish()
end

--- Open (or close) the pattern page. Returns the frame.
function K.Pattern(show)
  if not pattern then
    local f = CreateFrame("Frame", "HardCountersKitPattern", UIParent)
    f:SetSize(832, 710)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    local back = solid(f, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0, 0, 0, 0.9)
    f.halves = {}
    for i, ground in ipairs(K.GROUNDS) do
      local half = CreateFrame("Frame", nil, f)
      half:SetSize(404, 670)
      half:SetPoint("TOPLEFT", f, "TOPLEFT", 8 + (i - 1) * 412, -8)
      half.page = K.Ground(half, ground)
      half.controls = patternControls(half.page, 0, ground)
      half.title = ground == "parchment" and "Parchment: pages you read" or "Leather: lists you work in"
      f.halves[i] = half
    end
    f.close = K.Action(f, "Close", { title = "Close", kind = "Action", text = "Close the pattern page (Escape does too)." },
      function() f:Hide() end, { ground = "leather", width = 80 })
    f.close:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 5)
    f:SetScript("OnShow", function(self)
      for _, half in ipairs(self.halves) do drawPattern(half.page, half.title) end
    end)
    local special = rawget(_G, "UISpecialFrames")
    if type(special) == "table" then special[#special + 1] = "HardCountersKitPattern" end
    f:Hide()
    pattern = f
  end
  if show == nil then show = not pattern:IsShown() end
  pattern:SetShown(show)
  if show then for _, half in ipairs(pattern.halves) do drawPattern(half.page, half.title) end end
  return pattern
end

-- (not listed: a builder's page, not a player's command)
if ns.AddSlash then ns.AddSlash("kit", function() K.Pattern() end) end

--- The Sword Coast kit (docs/API.md §10): the same table every time.
function HC:Kit() return K end
