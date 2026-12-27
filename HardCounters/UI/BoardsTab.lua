-- The Boards tab (DESIGN §17.4, HC-67, HC-73; v8; renamed from "Overview" in 0.4.0, the user): the player's boards and
-- tiles, the first tab of the Hard Counters window, and the place where they are made. One framed panel per board (in
-- the boards' order, an empty board too), headed by the board's name, its status and its clock, then at the right its
-- tile count, "+ Tile" (the reading picker, by tracker), Pause or Start and Reset when the board is on its own timer
-- (0.4.0: the same as on the HUD), and the On HUD / Only here switch (a status pill, not a button: 0.4.0). Its tiles
-- are cards in the board's order: the tile's label, its number now (a bar or a gauge also as a thin strip toward its
-- target), its period. A tile kept off the HUD (while its board may be on it) has a faint card.
-- Click a card: Edit (the same choices as on a board), On HUD (that tile), Move... (its place, another board),
-- Copy to board, Delete tile. Click a
-- board's name: every action of that board (UI/BoardCatalog.lua). New board... (top right) opens the New board dialog.
-- Under the last board a faint panel says more boards can be made (0.4.0); a player who has chosen no packs is
-- reminded at the top. Search: a tile's label or its board's name. Cards refresh once a second while the tab is on
-- screen; the tab is as tall as its cards (the window scrolls it, HC-69). The panels' 1-pixel borders are drawn with
-- Widgets.Hairline (0.4.0: they vanished while scrolling at small UI scales).
-- (2026-12-18, Sword Coast step 11, with what the user said at the first look.) On leather, drawn with the kit: a
-- panel is a lighter field with a one-pixel edge, its controls say what they are by their shape (+ Tile a menu
-- button, Pause a plate, Reset a danger plate, On HUD a tick box, the board's menu a caret at the right end), and a
-- card is drawn in the HUD's own colours and its mix palette, since it previews a tile of the HUD. A tile kept off
-- the HUD is a faint card that says "Only here" (the dashed border went). In a panel the tiles the HUD draws come
-- first, then the ones kept off it ("off-HUD tiles in on-HUD boards should always come second ... so moving is
-- always natural to the eye"), and a board's menu moves the board itself up and down this list.
-- luacheck: no max line length (tips and empty-state prose: one sentence, one string)
local ADDON, ns = ...

local HC, L, Wd, K = ns.HC, ns.L, ns.Widgets, ns.Kit
local GROUND, CARD = "leather", "glass"          -- the tab is a list you work in; a card previews a tile of the HUD
local format, floor, max = string.format, math.floor, math.max

local ID = "boards"
local TOP_H, HEAD_H, CARD_H, CARD_MIN_W, GAP, PAD = 34, 26, 58, 176, 6, 8
local INSET, GROUP_GAP, LINE_H = 8, 10, 20       -- a board panel's inner margin, the space between groups, a text line
local MIN_W, MIN_H = 600, 360
local BOARD_ICON, TAB_ICON = "Interface\\Icons\\INV_Misc_Map_01", "Interface\\Icons\\INV_Misc_Map_01"
local NOTICE_H, FOOT_H = 30, 76                   -- the packs reminder at the top; the "more boards" panel at the end
local DISPLAY_CHIP = { bar = "bar", gauge = "gauge", odometer = "odometer", mix = "mix" }
local FAINT = K and K.Code("faint", GROUND) or "|cffc0c0c0"
local content
local cards, panels = {}, {}
--- (tests) the cards built so far.
function ns.BoardsTabCards() return cards end
local search = ""
local contentH = MIN_H
local ticker

local M = function() return ns.BoardModel end
local Bo = function() return ns.Boards end

local refresh

---------------------------------------------------------------------------
-- Menus
---------------------------------------------------------------------------

local function confirm(text, fn) if Bo() and Bo().Confirm then Bo().Confirm(text, fn) else fn() end end

local function redrawBoard(b)
  if not (b and Bo()) then return end
  Bo().Refresh(b.id, true)
  Bo().RefreshForm()                                 -- (0.7.4: an edit form open on it, or on a tile that went)
end

local function cardMenu(anchor, e)
  local BM = M()
  local label = BM.TileLabel(e.tile, e.board)
  local items = { { text = label, title = true } }
  -- (0.5.0, G2) first: how its number is made
  items[#items + 1] = { text = L["How it's made"], tip = L["What it counts, over when, and how the number is worked out."],
    func = function() if ns.Synopsis then ns.Synopsis.Show(anchor, e.tile, e.board, "panel") end end }
  local edit = Bo() and Bo().TileEditItems(e.tile, e.board, anchor) or {}     -- (0.7.4: Edit in a form... first)
  if #edit > 0 then items[#items + 1] = { text = L["Edit"], sub = edit } end
  -- on the HUD or only here: this tile's own switch (its board has one too)
  local onHud = BM.TileOnHud(e.tile)
  items[#items + 1] = { text = L["On HUD"], checked = onHud,
    tip = e.board.shown and L["Off: this tile stays on its board here, still counting, but is not drawn on screen."]
      or L["Its board is not on your HUD yet: this decides whether the tile is drawn once it is."],
    func = function()
      BM.SetTileOnHud(e.tile, not onHud)
      redrawBoard(e.board)
      refresh()
    end }
  local move = {}
  for _, b in ipairs(BM.MoveTargets(e.board)) do
    move[#move + 1] = { text = b.shown and b.name or format(L["%s (Only here)"], b.name), func = function()
      local from = e.board
      local p = BM.Place(e.raw, b)
      redrawBoard(from)
      if p and Bo() then Bo().Reveal(b, p) end
      refresh()
    end }
  end
  move[#move + 1] = { text = L["New board"], tip = L["A board of its own, named after the tile; not on your HUD until you put it there."],
    func = function()
      local from, i = BM.BoardOf(e.tile)
      if from then
        local shown = from.shown
        from.shown = false                          -- (MoveTo gives a new board its old board's place on the HUD)
        BM.MoveTo(from, i, nil)
        from.shown = shown
        redrawBoard(from)
      end
      refresh()
    end }
  -- (0.7.4, the user: "we lack the choice of moving a tile up/down/top/bottom for the in-panel tiles") as on the HUD:
  -- Move... holds its place among the board's tiles, then the other boards
  local home, at = BM.BoardOf(e.tile)
  local place = home and Bo() and Bo().TilePlaceItems(home, at, refresh) or {}
  place[#place + 1] = { text = L["Move to board"], sub = move,
    tip = L["Another board, or a new one of its own. It keeps its settings."] }
  items[#items + 1] = { text = L["Move..."], sub = place,
    tip = L["Its place among this board's tiles, or another board."] }
  -- (0.5.0-beta2) a copy, the original staying: every board (this one first), then a new one (not on the HUD)
  local copy = {}
  local function copyTo(target)
    return function()
      local from, i = BM.BoardOf(e.tile)
      if not from then return end
      local c, now = BM.CopyTo(from, i, target, false)
      redrawBoard(from)
      if now and now ~= from then redrawBoard(now) end
      if now and target and c and Bo() then Bo().Reveal(now, c) end
      refresh()
    end
  end
  for _, b in ipairs(BM.CopyTargets(e.board)) do
    local text = b == e.board and format(L["%s (this board)"], b.name) or (b.shown and b.name or format(L["%s (Only here)"], b.name))
    copy[#copy + 1] = { text = text, func = copyTo(b) }
  end
  copy[#copy + 1] = { text = L["New board"], tip = L["A board of its own with the copy, named after the tile; not on your HUD until you put it there."],
    func = copyTo(nil) }
  items[#items + 1] = { text = L["Copy to board"], sub = copy,
    tip = L["A copy of this tile, with its settings, on another board or this one. The original stays."] }
  items[#items + 1] = { text = L["Delete tile"], danger = true, func = function()
    confirm(format(L["Delete the tile %s? Your counts don't change."], label), function()
      local b = e.board
      BM.DeleteTile(e.id)
      redrawBoard(b)
      refresh()
    end)
  end }
  ns.Menu.Show(anchor, items)
end

--- A board's header, clicked: the board's own actions, as on its row in the Boards tab.
local function boardMenu(anchor, board)
  if ns.BoardMenu then ns.BoardMenu(board, anchor, function() refresh() end) end
end

---------------------------------------------------------------------------
-- Drawing (2026-12-18, Sword Coast step 11): the tab on leather with the kit's controls; a card is drawn in the
-- HUD's own colours (the "glass" ground) and in the game's text face, because it previews a tile of the HUD.
---------------------------------------------------------------------------

local function words(parent, style, role, ground)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  K.Face(fs, style, ground or GROUND)
  if role then fs:SetTextColor(K.Color(role, ground or GROUND)) end
  fs:SetWordWrap(false)
  return fs
end

--- A frame filled in a role's colour with a one-pixel edge.
local function framed(parent, role, edgeRole, edgeAlpha)
  local p = CreateFrame("Frame", nil, parent)
  p.bg = p:CreateTexture(nil, "BACKGROUND")
  p.bg:SetAllPoints()
  p.bg:SetColorTexture(K.Color(role, GROUND))
  p.edges = K.Edges(p, p, "BORDER")
  local r, g, b = K.Color(edgeRole or "rule", GROUND)
  K.PaintEdges(p.edges, r, g, b, edgeAlpha or 0.7)
  return p
end

-- a card's tooltip, in the one grammar: what the tile is, where it is drawn, what a click does
local function cardTip(self)
  local e = self.entry
  if not e then return nil end
  local BM = M()
  local r = ns.readings[e.raw.reading]
  local onHud = e.board.shown and BM.TileOnHud(e.tile)
  local key = Bo() and Bo().InfoKeyWord()
  return { title = BM.TileLabel(e.tile, e.board), kind = L["Tile"], on = onHud and true or false,
    state = onHud and format(L["Now: on your HUD, on the board %s"], e.board.name)
      or (e.board.shown and L["Now: only here (its board is on your HUD, this tile is kept off it)"]
        or format(L["Now: only here (the board %s is not on your HUD)"], e.board.name)),
    text = r and r.description or nil,
    hints = { L["Click: its menu (edit, on or off the HUD, move, copy, delete)."],
      key and format(L["%s+click: how this number is made."], key) or nil },
    anchor = "ANCHOR_RIGHT" }
end

local function newCard(i)
  local c = CreateFrame("Button", nil, content)
  c:SetHeight(CARD_H)
  c:SetFrameLevel(content:GetFrameLevel() + 3)     -- above the board panels
  c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  c.bg = c:CreateTexture(nil, "BACKGROUND")
  c.bg:SetAllPoints()
  c.edges = K.Edges(c, c, "BORDER")
  local hl = c:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(K.Color("hover", CARD))
  c.label = words(c, "body", "heading", CARD)
  c.label:SetPoint("TOPLEFT", 8, -6)
  c.label:SetPoint("TOPRIGHT", -44, -6)
  c.label:SetJustifyH("LEFT")
  c.value = words(c, "value", "text", CARD)
  c.value:SetPoint("LEFT", 8, 3)
  c.value:SetPoint("RIGHT", -8, 3)
  c.value:SetJustifyH("LEFT")
  c.foot = words(c, "cap", "faint", CARD)
  c.foot:SetPoint("BOTTOMLEFT", 8, 6)
  c.foot:SetPoint("BOTTOMRIGHT", -8, 6)
  c.foot:SetJustifyH("LEFT")
  -- (0.4.0) the tile's display on the card too: a chip naming it, and for a bar or a gauge a strip toward its
  -- target, for a mix one strip split by its parts (the user: "multiple display modes per tile in the overview layout")
  c.chip = words(c, "cap", "faint", CARD)
  c.chip:SetPoint("TOPRIGHT", -8, -7)
  c.chip:SetJustifyH("RIGHT")
  c.track = c:CreateTexture(nil, "ARTWORK")
  c.track:SetPoint("BOTTOMLEFT", 8, 19)
  c.track:SetPoint("BOTTOMRIGHT", -8, 19)
  c.track:SetHeight(4)
  c.track:SetColorTexture(1, 1, 1, 0.1)
  c.fill = c:CreateTexture(nil, "OVERLAY")
  c.fill:SetPoint("TOPLEFT", c.track, "TOPLEFT", 0, 0)
  c.fill:SetPoint("BOTTOMLEFT", c.track, "BOTTOMLEFT", 0, 0)
  c.parts = {}
  -- (0.5.0-beta2, the user: "Alt+click on HUD tiles works fine. Change the off-HUD tile behaviour to match it":
  -- the card's "?" went) the explain key with a click shows how the number is made, as on the HUD; a plain click is
  -- the card's menu
  c:SetScript("OnClick", function(self, button)
    local e = self.entry
    if not e then return end
    if button ~= "RightButton" and Bo() and Bo().InfoKeyDown() and ns.Synopsis then
      K.HideTip()
      ns.Synopsis.Show(self, e.tile, e.board, "tip")
      return
    end
    cardMenu(self, e)
  end)
  K.Tip(c, cardTip)
  cards[i] = c
  return c
end

--- A heading: an icon, the board's name in the display face, a note after it (where it is, its clock). A Button:
--- a click is the board's menu (its "..." at the right end of the panel is the same menu, and says so).
local function newHeading(parent)
  local h = CreateFrame("Button", nil, parent)
  h:SetHeight(HEAD_H)
  h.icon = h:CreateTexture(nil, "ARTWORK")
  h.icon:SetSize(16, 16)
  h.icon:SetPoint("LEFT", 2, 0)
  h.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  h.text = words(h, "head", "heading")
  h.text:SetPoint("LEFT", h.icon, "RIGHT", 6, 0)
  h.text:SetJustifyH("LEFT")
  h.note = words(h, "body")
  h.note:SetPoint("LEFT", h.text, "RIGHT", 10, 0)
  h.note:SetJustifyH("LEFT")
  return h
end

local HUD_W, ADD_W, CLOCK_W, MORE_W = 96, 70, 60, 22

-- every timer action of a board (Stop, Bookmark this ...): a right-click on its Pause or Reset
local function timerMenu(self)
  local items = self.board and Bo() and Bo().AllItems(self.board) or nil
  if items and #items > 0 then ns.Menu.Show(self, items) end
end

--- A board's panel: a lighter field with a one-pixel edge; on top its heading (click: the board's actions) and, at
--- the right, the tile count, "+ Tile" (a menu button: it opens the list of numbers), Pause or Start and Reset (on
--- its own timer; Reset is a danger plate), the HUD switch (a tick box: ticked is on your HUD) and the board's menu.
local function newPanel(i)
  local p = framed(content, "field")
  p:SetFrameLevel(content:GetFrameLevel() + 1)
  local function above(c) c:SetFrameLevel(p:GetFrameLevel() + 2); return c end
  p.more = above(K.MenuButton(p, "", function(self) return { title = self.board and self.board.name or "", kind = L["Menu"],
    text = L["Everything you can do with this board: edit it in a form, rename it, its look, its place in this list, copy it, delete it."],
    click = L["Click: the board's menu (a click on its name opens it too)."] } end,
    function(self) if self.board then boardMenu(self, self.board) end end, { ground = GROUND, width = MORE_W }))
  p.more:SetPoint("TOPRIGHT", -INSET, -2)
  p.hud = above(K.Toggle(p, function(self)
    local b = self.board
    local on = b and b.shown
    return { title = L["On your HUD, or only here"], kind = L["Switch"], on = on and true or false,
      state = on and L["Now: on your HUD (your screen while you play)"] or L["Now: only here, in this window"],
      text = L["The board counts either way; this only decides whether it is drawn on your screen."],
      click = on and L["Click: keep it only here."] or L["Click: put it on your HUD."] }
  end, function(self)
    local b = self.board
    if not b then return end
    b.shown = not b.shown
    if Bo() then
      Bo().Refresh(b.id, true)
      if b.shown then Bo().Flash(b.id) end
      Bo().RefreshForm()
    end
    if ns.RefreshExplorer then ns.RefreshExplorer() end
    refresh()
  end, { ground = GROUND, width = HUD_W }))
  p.hud:SetPoint("RIGHT", p.more, "LEFT", -4, 0)
  -- the board's clock, as on the HUD (0.4.0): Pause or Start, and Reset; only while the board is on its own timer.
  -- A right-click on either: every timer action (Stop, Bookmark this).
  p.reset = above(K.Action(p, L["Reset"], function() return { title = L["Reset"], kind = L["Action"],
    text = L["The board's clock and its tiles start from zero. Real play since the last start is kept as a bookmark first."],
    hints = { L["Click: reset now."], L["Right-click: every action of its clock."] } } end,
    function(self, button)
      if button == "RightButton" then return timerMenu(self) end
      if self.board and Bo() then Bo().Control(self.board, "reset"); refresh() end
    end, { ground = GROUND, width = CLOCK_W, danger = true }))
  p.reset:SetPoint("RIGHT", p.hud, "LEFT", -4, 0)
  p.pause = above(K.Action(p, L["Pause"], function(self)
    local running = self.board and M().BoardState(self.board) == "running"
    return { title = L["The board's clock"], kind = L["Action"], on = running and true or false,
      state = running and L["Now: running"] or L["Now: paused"],
      text = L["Its tiles count over this clock: pause it for a break, start it again when you are back."],
      hints = { running and L["Click: pause."] or L["Click: start."], L["Right-click: every action of its clock."] } }
  end, function(self, button)
    if button == "RightButton" then return timerMenu(self) end
    if self.board and Bo() then Bo().ToggleTimer(self.board); refresh() end
  end, { ground = GROUND, width = CLOCK_W }))
  p.pause:SetPoint("RIGHT", p.reset, "LEFT", -4, 0)
  p.add = above(K.MenuButton(p, L["+ Tile"], function() return { title = L["+ Tile"], kind = L["Menu"],
    text = L["Add a number to this board, picked by tracker. It appears here at once, and on your HUD when the board is there; its tracker starts counting, with history."],
    click = L["Click: the list of numbers."] } end,
    function(self) if self.board and Bo() then Bo().AddReadingMenu(self, self.board) end end, { ground = GROUND, width = ADD_W }))
  p.count = words(p, "body", "faint")
  p.count:SetPoint("RIGHT", p.add, "LEFT", -8, 0)
  p.count:SetJustifyH("RIGHT")
  local h = newHeading(p)
  h:SetFrameLevel(p:GetFrameLevel() + 1)
  h:SetPoint("TOPLEFT", INSET, -2)
  h:SetPoint("TOPRIGHT", -(INSET + MORE_W + 4 + HUD_W + 4 + 2 * (CLOCK_W + 4) + ADD_W + 60), -2)   -- (room for the controls)
  h.icon:SetTexture(BOARD_ICON)
  h:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  h:SetScript("OnClick", function(self) if self.board then boardMenu(self, self.board) end end)
  K.Tip(h, function(self)
    local b = self.board
    if not b then return nil end
    return { title = b.name, kind = L["Board"], on = b.shown and true or false,
      state = b.shown and L["Now: on your HUD"] or L["Now: only here"],
      click = L["Click: every action of this board."], anchor = "ANCHOR_TOPLEFT" }
  end)
  p.head = h
  p.empty = words(p, "body", "faint")
  p.empty:SetPoint("TOPLEFT", INSET + 2, -(2 + HEAD_H + 2))
  p.empty:SetText(L["No tiles on this board yet: + Tile adds one."])
  -- the "Unsorted" board's own line (BoardModel v8): where its tiles came from
  p.info = words(p, "body", "faint")
  p.info:SetPoint("TOPLEFT", INSET + 2, -(2 + HEAD_H + 2))
  p.info:SetPoint("TOPRIGHT", -INSET, -(2 + HEAD_H + 2))
  p.info:SetJustifyH("LEFT")
  p.info:SetText(L["These tiles were on no board (\"Window only\"). Every tile has a board now: move them, put this board on your HUD, or delete them."])
  panels[i] = p
  return p
end

local function scopeWord(tile)
  -- (0.7.4, as M.TileLabel) a reading with one scope has nothing to tell apart: a stat's card said "now"
  local r = ns.readings[tile.reading]
  if r and #r.scopes <= 1 then return "" end
  local s = tile.scope
  if s == "timer" then return L["board timer"] end
  return s and L[s] or ""
end

--- The card's number: the tile's value as on its board (its board's timer), or toward its target for a bar or gauge.
local function fill(c, e, dashed, w)
  local BM = M()
  c.label:SetText(BM.TileLabel(e.tile, e.board))
  local ok, v, text, settled, state = pcall(BM.TileValue, e.tile, e.board)
  if not ok then text, settled = "?", false end
  -- (2026-12-18) the progress toward a target is asked once a card, not twice: the tab redraws every card each second
  local disp = BM.TileDisplay(e.tile)
  local toward = ok and BM.NeedsTarget(e.tile) and BM.TileTarget(e.tile)
  local strip = ok and BM.NEEDS_TARGET[disp]
  local pf, pt
  if toward or strip then
    local okP, f, ptext = pcall(BM.Progress, e.tile, e.board)
    if okP then pf, pt = f, ptext end
  end
  if toward and pt then text = pt end
  c.value:SetText(text or "-")
  -- (a number still settling, a missing one, and a tile the HUD does not draw: faint)
  local dim = dashed or settled == false or state == "missing" or type(v) ~= "number"
  c.value:SetTextColor(K.Color(dim and "faint" or "text", CARD))
  K.SecretMark(c, ok and state == "stale", CARD)          -- (2026-12-19: as on the HUD, SECRET under a hidden value)
  c.label:SetTextColor(K.Color(dashed and "faint" or "heading", CARD))
  local word = scopeWord(e.raw)
  if dashed then word = word == "" and L["Only here"] or (word .. "  \194\183 " .. L["Only here"]) end
  c.foot:SetText(word)
  -- its display: the chip names it; a bar or a gauge with a target draws a strip toward it; a mix one strip in parts
  c.chip:SetText(disp ~= "number" and L[DISPLAY_CHIP[disp] or disp] or "")
  local frac = strip and pf or nil
  local inner = math.max(w - 16, 1)
  for _, t in ipairs(c.parts) do t:Hide() end
  if type(frac) == "number" then
    c.track:Show()
    c.fill:SetWidth(math.max(inner * frac, 1))
    local fr, fg, fb = K.Color(frac >= 1 and "full" or "fill", CARD)      -- (the bar rule: the fill changes when full)
    c.fill:SetColorTexture(fr, fg, fb, 0.9)
    c.fill:SetShown(frac > 0)
  elseif disp == "mix" and ok then
    local okM, parts = pcall(BM.MixParts, e.tile, e.board)
    c.fill:Hide()
    if okM and type(parts) == "table" and #parts > 0 then
      c.track:Show()
      local x = 0
      for i, p in ipairs(parts) do
        local t = c.parts[i]
        if not t then t = c:CreateTexture(nil, "OVERLAY"); t:SetHeight(4); c.parts[i] = t end
        local col = p.arg == false and K.MIX_OTHER or K.MIX[i] or K.MIX_OTHER      -- (the HUD's palette)
        t:SetColorTexture(col[1], col[2], col[3], 0.95)
        t:ClearAllPoints()
        t:SetPoint("BOTTOMLEFT", c.track, "BOTTOMLEFT", x, 0)
        local pw = math.max(inner * (p.frac or 0), 1)
        t:SetWidth(pw)
        t:Show()
        x = x + pw
      end
    else
      c.track:Hide()
    end
  else
    c.track:Hide()
    c.fill:Hide()
  end
  -- on the HUD with its board: a card as dark as a board; kept off the HUD (the tile's own switch): a faint card,
  -- its words faint too, "Only here" after its period
  local gr, gg, gb = K.Color("ground", CARD)
  local er, eg, eb = K.Color(dashed and "faint" or "rule", CARD)
  c.bg:SetColorTexture(gr, gg, gb, dashed and 0.3 or 0.9)
  K.PaintEdges(c.edges, er, eg, eb, dashed and 0.3 or 0.6)
  c.dashed = dashed
  c.entry = e
end

local function has(s) return type(s) == "string" and s:lower():find(search, 1, true) ~= nil end

local function matches(e)
  if search == "" then return true end
  return has(M().TileLabel(e.tile, e.board)) or (e.board and has(e.board.name)) or false
end

function refresh()
  if not (K and content and content:IsShown() and M()) then return end
  local BM = M()
  local w = content:GetWidth()
  if type(w) ~= "number" or w < MIN_W then w = MIN_W end
  local inner = w - 2 * PAD - 2 * INSET                            -- the cards' width, in a panel
  local cols = max(1, floor((inner + GAP) / (CARD_MIN_W + GAP)))
  local cardW = floor((inner - (cols - 1) * GAP) / cols)
  local groups = BM.TilesByBoard()
  local unsorted = BM.Store().unsorted
  local y, nc, np, any = -TOP_H, 0, 0, false
  -- (0.4.0) no pack loaded beside the built-in one: a reminder above the boards. (0.4.0-beta2) Only what is loaded
  -- counts: packs installed through the game's AddOns list never ticked a box here, and the reminder was wrong.
  local P = ns.Packs
  local noPacks = P and P.LoadedCount() == 0
  content.notice:SetShown(noPacks and true or false)
  if noPacks then
    content.notice.text:SetText(L["Only gold and experience are counted: no pack is on. Packs add loot, reputation, fishing, your stats, travel."])
    content.notice:ClearAllPoints()
    content.notice:SetPoint("TOPLEFT", content, "TOPLEFT", PAD, y)
    content.notice:SetPoint("TOPRIGHT", content, "TOPRIGHT", -PAD, y)
    y = y - NOTICE_H - GROUP_GAP
  end

  --- lay out cards from (x0, y0) down; returns the height used
  local function grid(list, x0, y0)
    for k, e in ipairs(list) do
      nc = nc + 1
      local c = cards[nc] or newCard(nc)
      local col, row = (k - 1) % cols, floor((k - 1) / cols)
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", content, "TOPLEFT", x0 + col * (cardW + GAP), y0 - row * (CARD_H + GAP))
      c:SetWidth(cardW)
      fill(c, e, not BM.TileOnHud(e.tile), cardW)
      c:Show()
    end
    local rows = floor((#list + cols - 1) / cols)
    return rows * CARD_H + max(0, rows - 1) * GAP
  end

  for _, g in ipairs(groups) do
    local b = g.board
    -- the tiles the HUD draws first, then the ones kept off it, each in the board's order (what a move does here
    -- it does on the screen: BoardModel.MoveTile)
    local list = BM.HudFirst(g.entries, function(e) return BM.TileOnHud(e.tile) end)
    if search ~= "" and not has(b.name) then
      local keep = {}
      for _, e in ipairs(list) do if matches(e) then keep[#keep + 1] = e end end
      list = keep
    end
    if search == "" or #list > 0 or has(b.name) then
      any = true
      np = np + 1
      local p = panels[np] or newPanel(np)
      local h = p.head
      h.board, p.hud.board, p.add.board, p.pause.board, p.reset.board, p.more.board = b, b, b, b, b, b
      h.text:SetText(b.name)
      local status = (ns.BoardStatusText and ns.BoardStatusText(b)) or ""
      local clock = Bo() and Bo().ClockText(b) or ""
      h.note:SetText(clock ~= "" and (status .. "   " .. FAINT .. clock .. "|r") or status)
      p.hud:SetState(b.shown and L["On HUD"] or L["Only here"], b.shown and true or false)
      -- the clock's buttons, as on the HUD: only while the board is on its own timer (hidden, not greyed)
      local st = BM.BoardState(b)
      p.pause:SetShown(st ~= nil)
      p.reset:SetShown(st ~= nil)
      if st then p.pause:SetText(st == "running" and L["Pause"] or L["Start"]) end
      p.add:ClearAllPoints()
      p.add:SetPoint("RIGHT", st and p.pause or p.hud, "LEFT", -4, 0)
      p.count:SetText(format(#g.entries == 1 and L["%d tile"] or L["%d tiles"], #g.entries))
      local top = 2 + HEAD_H + 2
      local info = b.id == unsorted and #g.entries > 0
      p.info:SetShown(info)
      if info then top = top + LINE_H end
      local body = #list > 0 and grid(list, PAD + INSET, y - top) or LINE_H
      p.empty:SetShown(#list == 0)
      if #list == 0 and search ~= "" then p.empty:SetText(L["No tile here matches the search."])
      else p.empty:SetText(L["No tiles on this board yet: + Tile adds one."]) end
      local ph = top + body + INSET
      p:ClearAllPoints()
      p:SetPoint("TOPLEFT", content, "TOPLEFT", PAD, y)
      p:SetPoint("TOPRIGHT", content, "TOPRIGHT", -PAD, y)
      p:SetHeight(ph)
      p:Show()
      y = y - ph - GROUP_GAP
    end
  end
  for i = np + 1, #panels do
    local p = panels[i]
    p:Hide()
    p.head.board, p.hud.board, p.add.board, p.pause.board, p.reset.board, p.more.board = nil, nil, nil, nil, nil, nil
  end
  for i = nc + 1, #cards do cards[i]:Hide(); cards[i].entry = nil end
  content.empty:ClearAllPoints()
  content.empty:SetPoint("TOPLEFT", content, "TOPLEFT", 20, y - 4)
  content.empty:SetPoint("TOPRIGHT", content, "TOPRIGHT", -20, y - 4)
  if search ~= "" and not any then
    content.empty:SetText(L["No tile or board matches the search."])
    y = y - 2 * LINE_H
  else
    content.empty:SetText("")
  end
  -- (0.4.0, the user: "at the end of the boards listing ... a section that briefly explains that they can add new or
  -- more boards there"): a faint panel with the two ways; with no boards yet it is the whole page
  local foot = content.foot
  foot.title:SetText(#groups == 0 and L["No boards yet: make your first one"] or L["Add another board"])
  foot.text:SetText(#groups == 0
    and L["A board is a panel of tiles: the numbers you want while you play. Start from a ready-made one (Leveling, Farming, your class...) or an empty one, then add tiles with + Tile. It goes on your HUD too, unless you untick that."]
    or L["Boards group your tiles: one for farming, one for a dungeon, one per goal. Make as many as you like; each has its own clock and its own place on your HUD."])
  foot:ClearAllPoints()
  foot:SetPoint("TOPLEFT", content, "TOPLEFT", PAD, y)
  foot:SetPoint("TOPRIGHT", content, "TOPRIGHT", -PAD, y)
  foot:SetHeight(FOOT_H)
  foot:SetShown(search == "")
  if search == "" then y = y - FOOT_H - GROUP_GAP end
  -- the tab is as tall as its cards: the window scrolls it (HC-69)
  local h = max(MIN_H, floor(-y + PAD))
  if h ~= contentH then
    contentH = h
    ns.Windows.Relayout(ID)
  end
end
ns.RefreshBoards = refresh

--- The panel at the end of the list: more boards can be made, and where the ready-made ones are. A faint edge: it
--- is not a board.
local function newFooter(f)
  local p = framed(f, "trough", "faint", 0.45)
  p:SetFrameLevel(f:GetFrameLevel() + 1)
  p.title = words(p, "head", "heading")
  p.title:SetPoint("TOPLEFT", 12, -8)
  p.text = words(p, "body")
  p.text:SetWordWrap(true)
  p.text:SetPoint("TOPLEFT", 12, -28)
  p.text:SetPoint("TOPRIGHT", -270, -28)
  p.text:SetJustifyH("LEFT")
  p.text:SetJustifyV("TOP")
  p.text:SetHeight(42)
  -- (it goes to another tab: a link)
  p.ready = K.Link(p, L["Ready-made boards"], function() return { title = L["Ready-made boards"], kind = L["Link"],
    text = L["The Explorer tab lists every ready-made board by activity and class, with its tiles."],
    click = L["Click: the Explorer, on Ready-made boards."] } end,
    function() if ns.ShowExplorer then ns.ShowExplorer(true, "presets") end end, { ground = GROUND })
  p.ready:SetPoint("RIGHT", -12, 0)
  p.new = K.Action(p, L["New board..."], function() return { title = L["New board..."], kind = L["Action"],
    text = L["Make a board: ready-made, empty, or a copy. It appears here, and on your HUD unless you untick that."],
    click = L["Click: the New board dialog."] } end,
    function() if Bo() then Bo().OpenNewBoard() end end, { ground = GROUND, width = 104 })
  p.new:SetPoint("RIGHT", p.ready, "LEFT", -12, 0)
  return p
end

--- The reminder about packs: a strip in the caution colour's shade with a link to the Packs tab.
local function newNotice(f)
  local n = framed(f, "trough", "caution", 0.8)
  n:SetHeight(NOTICE_H)
  n:SetFrameLevel(f:GetFrameLevel() + 1)
  n.text = words(n, "body", "caution")
  n.text:SetPoint("LEFT", 10, 0)
  n.text:SetPoint("RIGHT", -130, 0)
  n.text:SetJustifyH("LEFT")
  n.go = K.Link(n, L["Choose packs"], function() return { title = L["Choose packs"], kind = L["Link"],
    text = L["The Packs tab: tick the packs you want. They are loaded at the next reload."], click = L["Click: the Packs tab."] } end,
    function() if ns.ShowPacks then ns.ShowPacks(true) end end, { ground = GROUND })
  n.go:SetPoint("RIGHT", -10, 0)
  n:Hide()
  return n
end

local function build(f)
  content = f
  if not K then Wd.NeedsRestart(f); return end
  K.Ground(f, GROUND)
  local s = K.Search(f, L["Search your tiles or boards"], function(typed)
    search = (typed or ""):lower()
    refresh()
  end, { width = 206, ground = GROUND, tip = { title = L["Search"], text = L["Type to narrow the list to the tiles and boards whose name matches."],
    hints = { L["Ctrl+K: put the cursor here."] } } })
  s:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -6)
  s:SetFrameLevel(f:GetFrameLevel() + 5)             -- (over the cards: the tab scrolls under it)
  f.searchBox = s                                   -- (A3) Ctrl+K finds it
  f.search = s
  f.new = K.Action(f, L["New board..."], function() return { title = L["New board..."], kind = L["Action"],
    text = L["Make a board: ready-made, empty, or a copy. It appears here, and on your HUD unless you untick that."],
    click = L["Click: the New board dialog."] } end,
    function() if Bo() then Bo().OpenNewBoard() end end, { ground = GROUND, width = 110 })
  f.new:SetPoint("TOPRIGHT", -8, -6)
  f.empty = words(f, "body", "faint")
  f.empty:SetJustifyH("LEFT")
  f.notice = newNotice(f)
  f.foot = newFooter(f)
  f:SetScript("OnSizeChanged", function() refresh() end)
end

ns.Windows.Register(ID, {
  title = L["Boards"], icon = TAB_ICON, group = "top", order = 2,
  about = "Your boards and their tiles: make them, fill them, and choose what shows on your HUD.",
  width = 720, height = 440, minWidth = MIN_W, minHeight = MIN_H,
  minSize = function() return MIN_W, contentH end,
  build = build,
  onShow = function()
    refresh()
    if ticker then ticker:Cancel() end
    ticker = C_Timer.NewTicker(1, refresh)
  end,
  onHide = function()
    if ticker then ticker:Cancel(); ticker = nil end
    if ns.Menu then ns.Menu.Hide() end
  end,
})

function ns.ShowBoards(show) ns.Windows.Show(ID, show) end
ns.BoardsCardMenu, ns.BoardsBoardMenu = cardMenu, boardMenu         -- (tests)
ns.BoardsPanels, ns.BoardsCards = panels, cards                     -- (tests)
ns.BoardsFooter = function() return content and content.foot end    -- (tests)
ns.AddSlash("boards", function() ns.ShowBoards() end, L["the Boards tab: your boards and their tiles, on or off your HUD"])

-- a tile added or changed elsewhere (a board's menu, a pack's preset) shows here at the next second anyway; a
-- tracker switched on or off changes values at once
local owner = {}
HC.RegisterCallback(owner, "HC_TRACKERS_CHANGED", function() refresh() end)

-- This tab's help and tour (UI/Help.lua): change them with the tab.
local _ = ns.Help and ns.Help.Register(ID, {
  what = "Boards shows everything you follow: each board as a panel, each of its tiles as a card with its number now. It is also where boards and tiles are made. A new board goes on your HUD (your screen while you play) too, unless you untick that; its switch here takes it off or puts it back.",
  can = {
    "{New board...} (top right, or the panel at the end): a ready-made board, an empty one, or a copy. It goes on your HUD too, in a free spot, unless you untick the HUD box.",
    "{+ Tile} on a board's panel: pick a number by tracker; it is added to that board at once, and its tracker starts counting.",
    "The switch at the right is a box with {On HUD} (ticked) or {Only here} (empty): click it to put the whole board on your screen or take it off.",
    "The small arrow at the right end of a panel is the board's menu (a click on its name opens it too): {Edit in a form...} for every setting (when it shows included), {Appearance} and {View}, rename it, {Move in the list} to put your boards in the order you want, copy it, delete it.",
    "{Pause} or {Start} and {Reset} work the board's clock, as on the board itself (when it counts on its own timer).",
    "Click a card: {Edit} the tile ({Edit in a form...} first, then the quick settings for its value and its appearance), switch that one tile {On HUD} or off, {Move...} (to the top, up, down, to the bottom of its board, or {Move to board}), {Copy to board} (a copy with its settings, the original staying), {Delete tile}. Click a board's name for every action of that board.",
    "Alt+click a card (as on the HUD): how its number is made, with a table of the amounts behind it, in a tooltip any other click closes. Its menu has {How it's made} too.",
  },
  effect = "What is {On HUD} is drawn on your screen while you play; what is {Only here} keeps counting but stays in this window. A tile can be kept off the HUD while its board is on it: its card is faint and says {Only here}. In a panel the tiles on your HUD come first, in the order the board draws them, then the ones kept off it; moving a tile up or down moves it among its own kind, so it moves the same way on your screen. A bar or a gauge shows its strip here too.",
  tour = {
    { title = "Boards are panels, tiles are cards", text = "Each framed panel is one of your boards; the cards in it are its tiles, with their numbers now. After the board's name you read where it is (on your HUD, or only here) and its clock." },
    { title = "Make a board, add tiles", text = "{New board...} at the top right makes a board; so does the panel at the end of the list. It goes on your HUD too, unless you untick that. On a board's panel, {+ Tile} lists every number you can add, by tracker." },
    { title = "On your HUD, or only here", text = "The switch at the right of a board's panel is a box: ticked it says {On HUD}, empty {Only here}. Click it and the board goes on your screen, or comes off it. It counts either way." },
    { title = "The clock, and one tile at a time", text = "{Pause} and {Reset} beside it work the board's clock. Click a card for that tile's menu: {On HUD} there keeps a single tile off the screen while the rest of its board is shown." },
  },
})
