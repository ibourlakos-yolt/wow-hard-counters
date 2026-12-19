-- Boards, the frames (TRACKERS_AND_BOARDS §6, HC-18): on-screen HUDs the player builds from tiles. They replace
-- the run panel and the live number (deleted in HC-24, 2026-11-15, after the user saw boards working; git history
-- has them). The model and every decision live in UI/BoardModel.lua.
--
-- Locked by default: a board is text, clicks pass through to the world, except the control row's buttons and the
-- mini strip. Edit mode shows outlines, name bars (with Done), width grips and [+], lets boards move, and opens a
-- tile's options on right-click. It is per board (HC-42): hovering a full board shows a small Edit handle above it
-- that edits that board only; /hc edit, ctrl-click on the launcher and Options edit every board. Escape leaves.
--
-- The board is the clock (DESIGN §16.8, HC-41): one timer per board. The control row (drawn by itself on a full
-- board with a tile on the board's timer), the strip's dot and the board's menu start, pause, stop, reset and save
-- it; tiles have no timer of their own. To pause one tile, move it to a board of its own (its menu: Move to).
-- A board has a scope (HC-55, its menu: Scope): the timer by default; on session or a calendar scope the header
-- names the scope once and Pause, Reset and Bookmark this are hidden.
-- Cost: one ticker per visible board (0.5 s while its clock runs, else 5 s); hidden boards cost nothing; ticks read
-- windows over the counter totals and open buckets only.
local ADDON, ns = ...

local HC, L, U, Wd, M, K = ns.HC, ns.L, ns.U, ns.Widgets, ns.BoardModel, ns.Kit
local format, floor, max = string.format, math.floor, math.max

-- (2026-12-18, Sword Coast step 12; the user: "we essentially host a third theme which is the more lightweight theme
-- of the on-hud elements, so we need to model it. call it dark glass.") The boards are drawn on the kit's third
-- ground, "glass": cold and near black, seen through, white numbers, grey labels, gold where something is named or
-- lit. Its values are the ones the boards have had since 0.3, so nothing moves on screen; what changes is where
-- they come from (a role, not a number written here), that a board says its ground (kitGround: its menu and its
-- Alt+click note open on glass too), and that the edit chrome is made of the kit's controls, each with a tooltip.
-- The boards do not take the paper, the display face, boxes with captions or 17 px rows: over the game world the
-- game's own face on dark reads first.
local GLASS = "glass"
local function role(name, fallback)
  if K then return { K.Color(name, GLASS) } end
  return fallback
end
local FILL, FULL = role("fill", { 1, 0.82, 0 }), role("full", { 0.38, 1, 0.38 })
local PLATE = role("plate", { 0.25, 0.19, 0.03 })

local frames = {}           -- board id -> frame
local editAll = false       -- every board is edited (/hc edit, ctrl-click on the launcher, Options)
local editIds = {}          -- board id -> true: a board edited on its own (its hover handle, HC-42)
local holding = false      -- the cursor carries an item: boards take the drop (HC-34)
local escaper               -- an invisible frame in UISpecialFrames, shown while editing: Escape leaves edit mode
local state = { combat = false, instance = false, runOpen = false, mouseOver = false, editing = false }
local compareCache = {}     -- reading .. zone -> average or false
local sparkBuf, sparkH = {}, {}
local SPARK_N, SPARK_W, SPARK_H = 10, 6, 12
local GAUGE_N, GAUGE_R, GAUGE_DOT = 13, 22, 4   -- the gauge: dots on a half circle, left of its text (HC-33)
local WHEEL_W, WHEEL_H, WHEEL_GAP, ROLL_S = 14, 20, 2, 0.3   -- the odometer's wheels and how long a digit rolls (HC-63)
-- the mix's colours, part by part (largest first); "other" is grey
-- (the kit's one palette: the Boards tab's cards draw a mix with the same)
local MIX_RGB = K and K.MIX or { { 1, 0.82, 0 }, { 0.25, 0.65, 1 }, { 0.38, 1, 0.38 }, { 1, 0.45, 0.3 }, { 0.75, 0.5, 1 } }
local MIX_OTHER = K and K.MIX_OTHER or { 0.55, 0.55, 0.55 }

-- a board's clock as a dot: running, paused, not running (good, heading, rule)
local DOT_RUN, DOT_PAUSE, DOT_NONE = role("good", { 0.38, 1, 0.38 }), role("heading", { 1, 0.82, 0 }), role("rule", { 0.5, 0.5, 0.5 })
local NAMEBAR_H, ADD_H = 18, 20

local Boards = {}
ns.Boards = Boards

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------

local function text(parent, font, justify)
  local s = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  s:SetJustifyH(justify or "LEFT")
  s:SetWordWrap(false)
  return s
end

-- (0.5.0, DESIGN §17.16 B2) one colour family for every size: gold is structure (the board's name, headings, the Big
-- edge), grey says what a tile is (every label), white (or the tile's colour, B5) says how much. States win.
local C_LABEL = role("faint", { 0.70, 0.70, 0.74 })
local function labelColor(fs) fs:SetTextColor(C_LABEL[1], C_LABEL[2], C_LABEL[3]) end

local function valueColor(fs, settled, stateWord, tile, board)
  if stateWord == "off" or stateWord == "missing" or stateWord == "needs history" or stateWord == "stale"
      or stateWord == "inapplicable" or stateWord == "coarser" then fs:SetTextColor(0.5, 0.5, 0.5)
  elseif settled == false then fs:SetTextColor(0.5, 0.5, 0.5)
  elseif tile then fs:SetTextColor(M.TileColor(tile, board))
  else fs:SetTextColor(1, 1, 1) end
end

-- (0.5.0) a Big value too wide for its room steps down a font size (Big stops at 16 pt, Big half width goes to 12):
-- checked only when the text's length changed, so a steady tile costs nothing
local BIG_FONTS = { "GameFontNormalHuge", "GameFontNormalLarge", "GameFontHighlight" }

-- (0.5.0-beta2, a tester's report: 2,094 caught errors in one session) a stat the game hides in combat is handed to
-- the font string as a secret (CS-9's pass-through); the string's text and width are secret then too, and neither
-- may be measured or added. These read them as nothing, so the fitting and the arrow skip that redraw.
local function isSecret(v) return ns.wow.isSecret and ns.wow.isSecret(v) or false end
local function plainWidth(fs)
  local w = fs:GetStringWidth()
  if type(w) ~= "number" or isSecret(w) then return nil end
  return w
end

local function fitValue(fs, room, last)
  local t = fs:GetText()
  if t == nil or isSecret(t) then return end            -- a hidden value keeps the font it has
  local len = #t
  if fs.fitLen == len and fs.fitRoom == room then return end
  fs.fitLen, fs.fitRoom = len, room
  for k = 1, last do
    fs:SetFontObject(BIG_FONTS[k])
    local w = plainWidth(fs)
    if not w or w <= room or k == last then return end
  end
end

-- trend (HC-53): green up, red down, white inside the dead band (neutral)
local TREND_RGB = { up = role("good", { 0.38, 1, 0.38 }), down = role("bad", { 1, 0.38, 0.38 }), flat = role("text", { 1, 1, 1 }) }
-- arrows are textures: the game's default fonts have no arrow glyphs (unverified on Forever: checklist part R)
local ARROW = { up = "Interface\\Buttons\\Arrow-Up-Up", down = "Interface\\Buttons\\Arrow-Down-Up" }

local function valueText(textValue, st)
  if st == "needs history" then return "needs history" end
  if st == "norun" or st == "nofight" then return "-" end
  return textValue or "-"
end

local STATE_DOT = { running = DOT_RUN, paused = DOT_PAUSE, stopped = DOT_NONE }

-- The scope menus' tips (the board's Scope; HC-91: the tile's Scope says what the run is too)
local SCOPE_MENU_TIP = {
  timer = "Its own clock, with Pause, Reset and Bookmark this.",
  -- (HC-101 P4) the dungeon run, from the timeline
  run = "The dungeon run: from a dungeon's door to the way out, then the last run. Nothing to start.",
  session = "Since you logged in on this character.",
  -- (HC-101 P2) from the timeline: nothing to start
  fight = "The fight going on; after it, the last fight.",
  pull = "From a fight's start to the next fight: the loot after it too.",
}

--- Is this board in edit mode? (Every board, or this one on its own.)
local function isEditing(board) return editAll or (board ~= nil and editIds[board.id] == true) end
local function anyEditing() return editAll or next(editIds) ~= nil end

--- Do a board's tiles take clicks? In edit mode, or while the cursor carries an item to drop on one.
local function clickable(f) return isEditing(f.board) or holding end

--- Mouse on or off for a board's frame and rows, as the mode asks (boards are click-through otherwise).
local function setMouse(f)
  f:EnableMouse(clickable(f) or f.infoArmed or false)
  for _, w in ipairs(f.rowFrames or {}) do w:EnableMouse(clickable(f)) end
end

--- Start, pause, stop or reset a board's timer; says so when a reset kept a bookmark.
local function controlAll(board, action)
  local saved = M.ControlAll(board, action)
  if saved and ns.Print then ns.Print(L["%s: bookmark #%d kept (the Timeline tab)"], board.name, saved) end
  Boards.RefreshAll()
end

--- The control row's and the strip's main click: pause if anything runs, else start.
local function toggleAll(board)
  local st = M.BoardState(board)
  if st == nil then return end
  controlAll(board, st == "running" and "pause" or "start")
end

local function saveBoard(board)
  local id = M.SaveBoard(board)
  if ns.Print then
    if id then ns.Print(L["%s: bookmark #%d kept (the Timeline tab)"], board.name, id)
    else ns.Print(L["Nothing to keep yet: a bookmark needs 5 active minutes."]) end
  end
  Boards.RefreshAll()
end

-- (0.4.0) the same controls from the Hard Counters window: the Boards tab's panels and the Explorer
Boards.Control, Boards.ToggleTimer, Boards.SaveBoard = controlAll, toggleAll, saveBoard

--- (HC-101 P2) "fight" while one goes on, "last fight" after it; the same for the pull; "no fight yet" before the
--- first.
function Boards.FightWord(kind, st)
  if not st then return L["no fight yet"] end
  if kind == "pull" then return st == "running" and L["pull"] or L["last pull"] end
  return st == "running" and L["fight"] or L["last fight"]
end

--- (HC-101 P4) The dungeon run's name for a board on the run: its dungeon's while it goes on ("The Deadmines"),
--- "last run: The Deadmines" after it, "no run yet" before the first.
function Boards.RunWord()
  local sw = ns.Marks and ns.Marks.SpanWindow("run")
  if not sw then return L["no run yet"] end
  local name = ns.Marks.RunName() or L["run"]
  if sw.state == "running" then return name end
  return format(L["last run: %s"], name)
end

--- A board's clock in words for the window: "running 12:34", "paused 12:34", "stopped", the session's, the open
--- run's ("Deadmines running 12:34", HC-91), or the scope word for a calendar scope. Second value: "running" |
--- "paused" | "stopped" | nil.
function Boards.ClockText(board)
  local kind, st, active = M.BoardClock(board)
  if kind == "timer" or kind == "session" or kind == "run" then
    local word = st == "running" and L["running"] or (st == "paused" and L["paused"] or L["stopped"])
    if kind == "session" then word = L["session"] .. " " .. word end
    if kind == "run" then word = Boards.RunWord() .. " " .. word end
    return word .. " " .. U.duration(active or 0), st
  end
  if kind == "fight" or kind == "pull" then return Boards.FightWord(kind, st) .. " " .. U.duration(active or 0), st end
  local bs = M.BoardScope(board)
  if bs == "run" then return Boards.RunWord(), nil end
  if bs == "fight" or bs == "pull" then return Boards.FightWord(bs, nil), nil end
  return bs and bs ~= "timer" and L[bs] or "", nil
end

local function compareFor(board, i)
  local tile = board.tiles[i]
  if not (tile and tile.kind == "reading" and M.Footprint(tile) == "hero" and M.HasExtra(tile, "vsUsual")
    and (tile.scope == "timer" or tile.scope == "run")) or M.ReadsPart(tile) or tile.who == "account" then return nil end
  local zone = HC:ZoneKey()
  local calc = M.TileCalc(tile)
  if calc == "recent" then calc = "perHour" end   -- past runs have no recent rate: their per hour
  if calc == "trend" then return nil end          -- a % against the average already: nothing to compare it with
  if calc == "change" then return nil end         -- (HC-96) past runs keep no level's change
  if ns.TO_TARGET[calc] then return nil end       -- (HC-96) nor a time to a target
  local key = tostring(tile.reading) .. "@" .. tostring(zone) .. "@" .. tostring(calc)
  local avg = compareCache[key]
  if avg == nil then
    avg = M.ZoneAverage(tile.reading, zone, nil, calc) or false
    compareCache[key] = avg
  end
  return avg or nil
end

local function compareMap(board)
  local out = {}
  for i in ipairs(board.tiles) do if compareFor(board, i) then out[i] = true end end
  return out
end

---------------------------------------------------------------------------
-- Tile widgets (built per layout; a layout change rebuilds the board's rows)
---------------------------------------------------------------------------

-- (0.5.0, the user: "Pause, resume, reset buttons should be icons instead of text; make it an option") the
-- Stopwatch's own three textures. The two TimeManager ones are unseen on Forever: if they don't draw, set
-- ICON_FALLBACK and the pause is two bars and the reset the dressing room's turn arrow.
local ICON_PLAY = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"
local ICON_PAUSE = "Interface\\TimeManager\\PauseButton"
local ICON_RESET = "Interface\\TimeManager\\ResetButton"
local ICON_FALLBACK = false
local ICON_RESET_FALLBACK = "Interface\\Buttons\\UI-RotationLeft-Button-Up"
local CTRL_H = 16

--- Do the board's Pause, Resume and Reset show as icons? (Options, on by default.)
function Boards.ButtonIcons()
  return not (ns.settings and ns.settings.boardButtonIcons == false)
end

local function setIcon(b, tex)
  if b.tex == tex then return end
  b.tex = tex
  if tex == "bars" then
    b:SetNormalTexture("")
    b.bar1:Show(); b.bar2:Show()
  else
    if b.bar1 then b.bar1:Hide(); b.bar2:Hide() end
    b:SetNormalTexture(tex)
    b:SetPushedTexture(tex)
    local p = b.GetPushedTexture and b:GetPushedTexture()
    if p and p.SetVertexColor then p:SetVertexColor(0.7, 0.7, 0.7) end
  end
end

local function runControls(w, board)
  local icons = Boards.ButtonIcons()
  local function btn(word, fn)
    local b
    if icons then
      b = CreateFrame("Button", nil, w)
      b:SetSize(CTRL_H, CTRL_H)
      b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
      b:SetScript("OnClick", fn)
      b.isIcon = true
      -- the action's word for the tooltip and the tests (an icon has no text)
      function b.SetText(self, label) self.word = label end
      function b.GetText(self) return self.word end
      b.bar1 = b:CreateTexture(nil, "ARTWORK")
      b.bar1:SetSize(3, 10)
      b.bar1:SetPoint("CENTER", -3, 0)
      b.bar1:SetColorTexture(1, 1, 1, 0.9)
      b.bar2 = b:CreateTexture(nil, "ARTWORK")
      b.bar2:SetSize(3, 10)
      b.bar2:SetPoint("CENTER", 3, 0)
      b.bar2:SetColorTexture(1, 1, 1, 0.9)
      b.bar1:Hide(); b.bar2:Hide()
      b:SetText(word)
    else
      b = Wd.Button(w, word, 40, fn)
      b:SetHeight(CTRL_H)
      local fs = b:GetFontString()
      if fs and fs.SetFontObject then fs:SetFontObject("GameFontHighlightSmall") end
    end
    return b
  end

  w.reset = btn(L["Reset"], function() controlAll(board, "reset") end)
  w.reset:SetPoint("RIGHT", w, "RIGHT", -4, 0)
  w.pause = btn(L["Pause"], function() toggleAll(board) end)
  if icons then
    setIcon(w.reset, ICON_FALLBACK and ICON_RESET_FALLBACK or ICON_RESET)
    w.pause:SetPoint("RIGHT", w.reset, "LEFT", -2, 0)
  else
    w.pause:SetWidth(52)
    w.pause:SetPoint("RIGHT", w.reset, "LEFT", -2, 0)
  end
  Wd.RichTip(w.pause, function(self)
    local _, st = M.BoardClock(board)
    return { title = self:GetText(), state = st == "running" and L["Now: running"] or (st == "paused" and L["Now: paused"] or L["Now: stopped"]),
      on = st == "running",
      text = L["Pause or start this board's timer: every tile on it. Nothing counts while paused."] }
  end)
  Wd.RichTip(w.reset, function()
    return { title = L["Reset"],
      text = L["Start this board's timer again from zero. With 5 active minutes or more the period that ends is kept as a bookmark."] }
  end)
end

local function buildRow(f, row, y)
  local board = f.board
  local w = CreateFrame("Frame", nil, f)
  w:SetPoint("TOPLEFT", 0, y)
  w:SetPoint("TOPRIGHT", 0, y)
  w:SetHeight(row.h)
  w.row = row
  if row.kind == "run" then
    -- (0.5.0) a faint title strip from the board's top edge: the header reads as a title bar on any background
    w.strip = w:CreateTexture(nil, "BACKGROUND", nil, 1)
    w.strip:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    w.strip:SetPoint("BOTTOMRIGHT", w, "BOTTOMRIGHT", 0, 0)
    w.strip:SetColorTexture(0, 0, 0, 0.25)
    w.dot = w:CreateTexture(nil, "OVERLAY")
    w.dot:SetSize(8, 8)
    w.dot:SetPoint("LEFT", 8, 0)
    w.dot:SetColorTexture(0.5, 0.5, 0.5, 1)
    w.name = text(w, "GameFontNormal")
    w.name:SetPoint("LEFT", w.dot, "RIGHT", 6, 0)
    w.clock = text(w, "GameFontHighlight", "RIGHT")
    runControls(w, board)
    w.clock:SetPoint("RIGHT", w.pause, "LEFT", -6, 0)
    w.name:SetPoint("RIGHT", w.clock, "LEFT", -4, 0)
  elseif row.kind == "hero" then
    w.label = text(w, "GameFontNormalSmall")
    labelColor(w.label)
    w.label:SetPoint("TOPLEFT", 10, -4)
    w.label:SetPoint("TOPRIGHT", -10, -4)
    w.value = text(w, "GameFontNormalHuge")
    w.value:SetPoint("TOPLEFT", w.label, "BOTTOMLEFT", 0, -2)
    -- the sparkline: bar textures (the game's fonts have no block glyphs), the last 10 minutes, oldest left. (0.5.0)
    -- Its row has room for it only when it is drawn (row.spark); the comparison line goes under it, or the value.
    w.spark = CreateFrame("Frame", nil, w)
    w.spark:SetSize(SPARK_N * SPARK_W, SPARK_H)
    w.spark:SetPoint("TOPLEFT", w.label, "BOTTOMLEFT", 0, -26)
    w.bars = {}
    for k = 1, SPARK_N do
      local bar = w.spark:CreateTexture(nil, "ARTWORK")
      bar:SetWidth(SPARK_W - 1)
      bar:SetPoint("BOTTOMLEFT", (k - 1) * SPARK_W, 0)
      bar:SetColorTexture(FILL[1], FILL[2], FILL[3], 0.7)
      bar:SetHeight(1)
      w.bars[k] = bar
    end
    -- the trend badge (HC-53): an arrow and the trend in words (HC-54) beside the big number
    w.trendArrow = w:CreateTexture(nil, "OVERLAY")
    w.trendArrow:SetSize(14, 14)
    w.trendArrow:SetPoint("LEFT", w.value, "RIGHT", 6, 0)
    w.trendArrow:Hide()
    w.trend = text(w, "GameFontHighlight")
    w.trend:SetPoint("LEFT", w.trendArrow, "RIGHT", 1, 0)
    w.compare = text(w, "GameFontHighlightSmall")
    w.compare:SetPoint("TOPLEFT", w.label, "BOTTOMLEFT", 0, row.spark and -41 or -26)
    w.compare:SetPoint("RIGHT", -10, 0)
    local edge = w:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPLEFT", 4, -2)
    edge:SetPoint("BOTTOMLEFT", 4, 2)
    edge:SetWidth(2)
    edge:SetColorTexture(FILL[1], FILL[2], FILL[3], 0.8)
  elseif row.kind == "bar" then
    -- a row over a track: the value toward the target (the reading's own, or the tile's)
    w.label = text(w, "GameFontHighlightSmall")
    labelColor(w.label)
    w.label:SetPoint("TOPLEFT", 10, -3)
    w.value = text(w, "GameFontHighlight", "RIGHT")
    w.value:SetPoint("TOPRIGHT", -10, -2)
    w.label:SetPoint("RIGHT", w.value, "LEFT", -6, 0)
    w.track = w:CreateTexture(nil, "BACKGROUND")
    w.track:SetPoint("BOTTOMLEFT", 10, 3)
    w.track:SetPoint("BOTTOMRIGHT", -10, 3)
    w.track:SetHeight(6)
    w.track:SetColorTexture(1, 1, 1, 0.12)
    w.fill = w:CreateTexture(nil, "ARTWORK")
    w.fill:SetPoint("BOTTOMLEFT", 10, 3)
    w.fill:SetHeight(6)
    w.fill:SetWidth(1)
    w.fill:SetColorTexture(FILL[1], FILL[2], FILL[3], 0.85)
  elseif row.kind == "gauge" then
    -- a half dial of dots toward the target, the title and value beside it (HC-33). Plain squares, no rotation, no art
    -- (the needle of HC-12's speedometer needs art: parked)
    local textX = 10 + 2 * GAUGE_R + 10
    w.label = text(w, "GameFontHighlightSmall")
    labelColor(w.label)
    w.label:SetPoint("TOPLEFT", textX, -5)
    w.label:SetPoint("TOPRIGHT", -10, -5)
    w.value = text(w, "GameFontHighlight")
    w.value:SetPoint("TOPLEFT", w.label, "BOTTOMLEFT", 0, -3)
    w.value:SetPoint("RIGHT", -10, 0)
    w.dots = {}
    for k = 1, GAUGE_N do
      local a = math.pi * (1 - (k - 1) / (GAUGE_N - 1))           -- from the left (180 degrees) to the right (0)
      local dot = w:CreateTexture(nil, "ARTWORK")
      dot:SetSize(GAUGE_DOT, GAUGE_DOT)
      local dx, dy = 10 + GAUGE_R + GAUGE_R * math.cos(a), 7 + GAUGE_R * math.sin(a)
      dot:SetPoint("CENTER", w, "BOTTOMLEFT", floor(dx + 0.5), floor(dy + 0.5))
      dot:SetColorTexture(1, 1, 1, 0.12)
      w.dots[k] = dot
    end
  elseif row.kind == "odometer" then
    -- (HC-63) digit wheels under the title; a digit that changes rolls up into place. Plain squares and the game's
    -- own font, no art; each wheel clips its two digits (the one leaving and the one coming)
    w.label = text(w, "GameFontHighlightSmall")
    labelColor(w.label)
    w.label:SetPoint("TOPLEFT", 10, -3)
    w.label:SetPoint("TOPRIGHT", -10, -3)
    w.value = text(w, "GameFontHighlight")              -- states and values too long for the wheels
    w.value:SetPoint("BOTTOMLEFT", 10, 5)
    w.wheels = {}
    for k = 1, ns.BoardModel.ODO_MAX do
      local wheel = CreateFrame("Frame", nil, w)
      wheel:SetSize(WHEEL_W, WHEEL_H)
      wheel:SetPoint("BOTTOMLEFT", 10 + (k - 1) * (WHEEL_W + WHEEL_GAP), 4)
      if wheel.SetClipsChildren then wheel:SetClipsChildren(true) end
      local bg = wheel:CreateTexture(nil, "BACKGROUND")
      bg:SetAllPoints()
      bg:SetColorTexture(0, 0, 0, 0.55)
      wheel.cur = text(wheel, "GameFontHighlightLarge", "CENTER")
      wheel.cur:SetPoint("CENTER", 0, 0)
      wheel.nxt = text(wheel, "GameFontHighlightLarge", "CENTER")
      wheel.nxt:SetPoint("CENTER", 0, -WHEEL_H)
      wheel.nxt:Hide()
      wheel:Hide()
      w.wheels[k] = wheel
    end
    w.unit = text(w, "GameFontHighlightSmall")
  elseif row.kind == "mix" then
    -- (HC-63) one bar split into a part per member, largest first, the shares written under it
    w.label = text(w, "GameFontHighlightSmall")
    labelColor(w.label)
    w.label:SetPoint("TOPLEFT", 10, -3)
    w.value = text(w, "GameFontHighlight", "RIGHT")
    w.value:SetPoint("TOPRIGHT", -10, -2)
    w.label:SetPoint("RIGHT", w.value, "LEFT", -6, 0)
    w.track = w:CreateTexture(nil, "BACKGROUND")
    w.track:SetPoint("TOPLEFT", 10, -18)
    w.track:SetPoint("TOPRIGHT", -10, -18)
    w.track:SetHeight(7)
    w.track:SetColorTexture(1, 1, 1, 0.12)
    w.parts = {}
    for k = 1, ns.BoardModel.MIX_PARTS + 1 do
      local p = w:CreateTexture(nil, "ARTWORK")
      p:SetHeight(7)
      p:Hide()
      w.parts[k] = p
    end
    w.legend = text(w, "GameFontDisableSmall")
    w.legend:SetPoint("TOPLEFT", 10, -28)
    w.legend:SetPoint("TOPRIGHT", -10, -28)
    -- (2026-11-25) a list mix (the reading's `mixList`): one line per part, the name left, amount and share right
    w.lines = {}
    for k = 1, ns.BoardModel.MIX_PARTS + 1 do
      local ly = -28 - (k - 1) * ns.BoardModel.MIX_LINE_H
      local amt = text(w, "GameFontHighlightSmall", "RIGHT")
      amt:SetPoint("TOPRIGHT", -10, ly)
      local name = text(w, "GameFontHighlightSmall")
      name:SetPoint("TOPLEFT", 10, ly)
      name:SetPoint("RIGHT", amt, "LEFT", -6, 0)
      w.lines[k] = { name = name, amount = amt }
    end
  elseif row.kind == "grid" then
    -- (0.5.0) two columns, each cell drawn by its own footprint: Big half width (heroHalf), Medium (grid) or Line half
    -- width (rowHalf). Padding 10 at both sides, a gutter of 8 (it was 4, and the right column ran 4 past the padding).
    w.cells = {}
    local feet = row.cells or { "grid", "grid" }
    for c = 1, #row.tiles do
      local foot = feet[c] or "grid"
      local cell = { foot = foot }
      if foot == "heroHalf" then
        cell.label = text(w, "GameFontNormalSmall")
        cell.value = text(w, "GameFontNormalHuge")
        cell.edge = w:CreateTexture(nil, "BORDER")
        cell.edge:SetWidth(2)
        cell.edge:SetColorTexture(FILL[1], FILL[2], FILL[3], 0.8)
      elseif foot == "rowHalf" then
        cell.label = text(w, "GameFontHighlightSmall")
        cell.value = text(w, "GameFontHighlight", "RIGHT")
      else
        cell.label = text(w, "GameFontHighlightSmall")
        cell.value = text(w, "GameFontHighlight")
      end
      labelColor(cell.label)
      cell.arrow = w:CreateTexture(nil, "OVERLAY")
      local a = foot == "heroHalf" and 14 or (foot == "grid" and 12 or 10)
      cell.arrow:SetSize(a, a)
      cell.arrow:Hide()
      w.cells[c] = cell
    end
    w:SetScript("OnSizeChanged", function(self)
      local colW = floor((self:GetWidth() - 28) / 2)
      self.colW = colW
      for c, cell in ipairs(self.cells) do
        local x = 10 + (c - 1) * (colW + 8)
        cell.label:ClearAllPoints()
        cell.value:ClearAllPoints()
        if cell.foot == "rowHalf" then
          cell.value:SetPoint("RIGHT", self, "TOPLEFT", x + colW, -9)
          cell.label:SetPoint("LEFT", self, "TOPLEFT", x, -9)
          cell.label:SetPoint("RIGHT", cell.value, "LEFT", -4, 0)
        else
          cell.label:SetPoint("TOPLEFT", x, -4)
          cell.label:SetWidth(colW)
          cell.value:SetPoint("TOPLEFT", x, cell.foot == "heroHalf" and -17 or -17)
          if cell.foot == "grid" then cell.value:SetWidth(colW) end
        end
        if cell.edge then
          cell.edge:ClearAllPoints()
          cell.edge:SetPoint("TOPLEFT", x - 6, -2)
          cell.edge:SetPoint("BOTTOMLEFT", x - 6, 2)
        end
        cell.x = x
      end
    end)
    w:GetScript("OnSizeChanged")(w)
  else
    w.label = text(w, row.kind == "label" and "GameFontNormalSmall" or "GameFontHighlightSmall")
    if row.kind ~= "label" then labelColor(w.label) end
    w.label:SetPoint("LEFT", 10, 0)
    -- (0.5.0) a Line's value is 12 pt, like every number but the Big ones (it was 10)
    w.value = text(w, row.kind == "row" and "GameFontHighlight" or "GameFontHighlightSmall", "RIGHT")
    w.value:SetPoint("RIGHT", -10, 0)
    w.label:SetPoint("RIGHT", w.value, "LEFT", -6, 0)
    if row.kind == "row" then
      w.arrow = w:CreateTexture(nil, "OVERLAY")
      w.arrow:SetSize(10, 10)
      w.arrow:SetPoint("RIGHT", w.value, "LEFT", -3, 0)
      w.arrow:Hide()
    end
  end
  local function tileAt(self)
    local i = self.row.tiles[1]
    if self.row.tiles[2] and GetCursorPosition and self.GetLeft and self:GetLeft() then
      -- a grid row holds two tiles: the one under the cursor
      local x = GetCursorPosition() / (self.GetEffectiveScale and self:GetEffectiveScale() or 1)
      if x > self:GetLeft() + self:GetWidth() / 2 then i = self.row.tiles[2] end
    end
    return i
  end
  w.tileAt = tileAt
  -- an item from the bags dropped on the tile (dragged here, or carried and clicked): HC-34
  w:SetScript("OnReceiveDrag", function(self) Boards.DropItem(self, board, tileAt(self)) end)
  -- edit mode: right-click a tile for its options (the control row: the board's)
  w:SetScript("OnMouseUp", function(self, button)
    local i = tileAt(self)
    if Boards.DropItem(self, board, i) then return end
    if button ~= "RightButton" or not isEditing(f.board) then return end
    if i then Boards.TileMenu(self, board, i) else Boards.BoardMenu(self, board) end
  end)
  w:EnableMouse(clickable(f))
  return w
end

local function clearRows(f)
  for _, w in ipairs(f.rowFrames or {}) do w:Hide(); w:SetParent(nil) end
  f.rowFrames = {}
end

--- Rebuild the rows of a full-view frame (a board, or a mini board's flyout) for the board's tiles.
local function layoutFull(f)
  local board = f.board
  clearRows(f)
  local rows, h, top = M.Layout(board, { compare = compareMap(board), noControls = f.isFlyout })
  local y = -(top or M.PAD)
  for _, row in ipairs(rows) do
    f.rowFrames[#f.rowFrames + 1] = buildRow(f, row, y)
    y = y - row.h
  end
  if #rows == 0 then
    f.empty = f.empty or text(f, "GameFontDisableSmall")
    f.empty:SetPoint("TOPLEFT", 10, -M.PAD - 2)
    f.empty:SetText(#board.tiles > 0 and L["Every tile of this board is off the HUD. /hc, the Boards tab, puts them back."]
      or L["Empty board: Edit (/hc edit), then +"])
    f.empty:Show()
    h = h + 18
  elseif f.empty then
    f.empty:Hide()
  end
  f.fullH = h
  f.layoutKey = M.LayoutKey(board)
end

---------------------------------------------------------------------------
-- Drawing values
---------------------------------------------------------------------------

local qualityBuf = {}
local function drawReading(board, i, fsLabel, fsValue)
  local tile = board.tiles[i]
  local v, t, settled, st, note, quality = M.TileValue(tile, board, nil, qualityBuf)
  local label = M.TileLabel(tile, board)             -- after the value: reading a member may mark it "since"
  -- (CS-9) a stale value the game still gives, as a secret: handed straight to the font string, never touched.
  -- Only a plain number tile of the character's current value: bars, gauges and account sums need arithmetic.
  local live, fmt
  if st == "stale" and M.SecretSafe(tile) then                -- (HC-95: R14, from the engine's table)
    local r = ns.readings[tile.reading]
    fmt = ns.LiveFormat(r)
    live = fmt and ns.ReadingLive(r, tile.arg)
  end
  -- (2026-12-19) a value the game hides in combat says so under the number: SECRET, faint (the kit's mark)
  if K then K.SecretMark(fsValue:GetParent(), live == nil and st == "stale", "glass") end
  if live ~= nil then
    fsLabel:SetText(label)
    fsValue:SetFormattedText(fmt, live)
    valueColor(fsValue, true, nil, tile, board)
    return "live", v
  end
  if st == "stale" and note then label = label .. " \194\183 " .. note end   -- the pack's word: "in combat"
  -- (HC-88) the value's quality, as the HUD shows it: "~" before an estimate, "as of 2 h ago" after the label
  local prefix, suffix = M.QualityMarks(quality)
  if suffix ~= "" then label = label .. " \194\183 " .. suffix end
  fsLabel:SetText(label)
  fsValue:SetText(st == nil and (prefix .. (t or "-")) or valueText(t, st))
  valueColor(fsValue, settled, st, tile, board)
  if st == nil and settled ~= false and M.TileCalc(tile) == "trend" then
    local c = TREND_RGB[ns.TrendState(v)]
    if c then fsValue:SetTextColor(c[1], c[2], c[3]) end
  end
  return st, v
end

-- (HC-63) the odometer's roll: every wheel whose digit changed moves its old digit up and the new one in from below
local function rollStep(self)
  local now = ns.wow.time()
  local busy = false
  for _, wheel in ipairs(self.wheels) do
    if wheel.t0 then
      local p = (now - wheel.t0) / ROLL_S
      if p >= 1 or not wheel:IsShown() then
        wheel.t0 = nil
        wheel.cur:SetText(wheel.digit)
        wheel.cur:SetPoint("CENTER", 0, 0)
        wheel.nxt:Hide()
        wheel.nxt:SetPoint("CENTER", 0, -WHEEL_H)
      else
        busy = true
        local off = floor(p * WHEEL_H + 0.5)
        wheel.cur:SetPoint("CENTER", 0, off)
        wheel.nxt:SetPoint("CENTER", 0, off - WHEEL_H)
      end
    end
  end
  if not busy then self:SetScript("OnUpdate", nil) end
end

local function rollTo(w, wheel, d)
  if wheel.digit == d then return end
  local first = wheel.digit == nil
  wheel.digit = d
  if first then wheel.cur:SetText(d); return end   -- the first draw sets the wheels without rolling
  if wheel.t0 then wheel.cur:SetText(wheel.nxt:GetText() or d) end   -- a roll still going: start from its digit
  wheel.nxt:SetText(d)
  wheel.nxt:Show()
  wheel.t0 = ns.wow.time()
  w:SetScript("OnUpdate", rollStep)
end

local function drawOdometer(w, board, i)
  local tile = board.tiles[i]
  local st, v = drawReading(board, i, w.label, w.value)
  local digits = (st == nil or st == "stale") and M.OdometerDigits(v)
  local n = digits and #digits or 0
  for k, wheel in ipairs(w.wheels) do
    if k <= n then
      rollTo(w, wheel, digits:sub(k, k))
      wheel:Show()
    else
      wheel:Hide()
      wheel.digit, wheel.t0 = nil, nil
    end
  end
  if digits then
    w.value:SetText("")                                -- the wheels say it; the text stays for states and long values
    w.unit:ClearAllPoints()
    w.unit:SetPoint("BOTTOMLEFT", 10 + n * (WHEEL_W + WHEEL_GAP) + 2, 7)
    w.unit:SetText(M.OdometerUnit(tile) or "")
  else
    w.unit:SetText("")
  end
end

local function hexColor(c) return format("|cff%02x%02x%02x", floor(c[1] * 255), floor(c[2] * 255), floor(c[3] * 255)) end

local function drawMix(w, board, i)
  local tile = board.tiles[i]
  local st = drawReading(board, i, w.label, w.value)
  local parts = st == nil and M.MixParts(tile, board) or nil
  local full = (w.GetWidth and w:GetWidth() or 0) - 20
  local x, legend = 0, {}
  local list = M.MixIsList(tile)
  local r = ns.readings[tile.reading]
  for k, line in ipairs(w.lines or {}) do
    local p = list and parts and parts[k]
    if p then
      local c = p.arg == false and MIX_OTHER or MIX_RGB[k] or MIX_OTHER
      line.name:SetText(format("%s%s|r", hexColor(c), p.arg == false and L["other"] or p.label))
      line.amount:SetText(format("%s  %d%%", ns.FormatValue(r and r.formatter or "number", p.v), floor(p.frac * 100 + 0.5)))
    else
      line.name:SetText("")
      line.amount:SetText("")
    end
  end
  for k, tex in ipairs(w.parts) do
    local p = parts and parts[k]
    if p then
      local c = p.arg == false and MIX_OTHER or MIX_RGB[k] or MIX_OTHER
      legend[#legend + 1] = format("%s%s|r %d%%", hexColor(c), p.arg == false and L["other"] or p.label, floor(p.frac * 100 + 0.5))
      if full > 0 then
        local wpx = k == #parts and (full - x) or floor(full * p.frac + 0.5)   -- the last part takes the rounding
        wpx = max(1, wpx)
        tex:ClearAllPoints()
        tex:SetPoint("TOPLEFT", w.track, "TOPLEFT", x, 0)
        tex:SetWidth(wpx)
        tex:SetColorTexture(c[1], c[2], c[3], 0.9)
        tex:Show()
        x = x + wpx
      else
        tex:Hide()
      end
    else
      tex:Hide()
    end
  end
  w.track:SetShown(parts ~= nil)
  if parts and list then w.legend:SetText("")
  elseif parts then w.legend:SetText(table.concat(legend, "  "))
  elseif st == nil then w.legend:SetText(L["Nothing counted yet"])
  else w.legend:SetText("") end
end
Boards.DrawMix, Boards.DrawOdometer = drawMix, drawOdometer   -- (tests)

--- The trend badge's arrow on a number tile that isn't Big (0.5.0): shown, tinted, or hidden. True when shown.
local function drawArrow(arrow, tile, board)
  local tv, ts = M.TrendBadge(tile, board)
  local tex = tv and ARROW[ts]
  if not tex then arrow:Hide(); return false end
  local c = TREND_RGB[ts]
  arrow:SetTexture(tex)
  if arrow.SetDesaturated then arrow:SetDesaturated(true) end
  arrow:SetVertexColor(c[1], c[2], c[3])
  arrow:Show()
  return true
end

local function drawCell(w, cell, board, idx)
  local tile = board.tiles[idx]
  drawReading(board, idx, cell.label, cell.value)
  local colW = w.colW or 100
  if cell.foot == "heroHalf" then
    local on = M.TrendBadge(tile, board) ~= nil
    fitValue(cell.value, colW - (on and 18 or 0), 3)
    local vw = plainWidth(cell.value)
    if on and (not vw or vw + 18 > colW) then on = false end   -- 12 pt and still no room (or hidden): no arrow
    if on then
      cell.arrow:ClearAllPoints()
      cell.arrow:SetPoint("LEFT", cell.value, "LEFT", math.min(vw, colW) + 4, 0)
      drawArrow(cell.arrow, tile, board)
    else
      cell.arrow:Hide()
    end
  elseif cell.foot == "rowHalf" then
    if drawArrow(cell.arrow, tile, board) then
      cell.arrow:ClearAllPoints()
      cell.arrow:SetPoint("RIGHT", cell.value, "LEFT", -3, 0)
    end
  else
    local vw = plainWidth(cell.value)
    if vw and vw + 16 <= colW and drawArrow(cell.arrow, tile, board) then
      cell.arrow:ClearAllPoints()
      cell.arrow:SetPoint("LEFT", cell.value, "LEFT", vw + 4, 0)
    else
      cell.arrow:Hide()
    end
  end
end

local function drawRow(w, board)
  local row = w.row
  local i = row.tiles[1]
  local tile = board.tiles[i]
  if row.kind == "run" then
    -- the board's timer: state, clock, Pause, Reset. Off the timer (HC-55): the board's scope once ("Leveling ·
    -- session"), the session's clock on session, no clock on a calendar scope, no Pause or Reset (hidden, not greyed).
    -- (HC-101 P4) On the run: the dungeon's name and clock ("Dungeon · The Deadmines  12:34"), then the last run's.
    local kind, st, active = M.BoardClock(board)
    local timer = kind == "timer"
    w.pause:SetShown(timer)
    w.reset:SetShown(timer)
    w.clock:ClearAllPoints()
    if timer then w.clock:SetPoint("RIGHT", w.pause, "LEFT", -6, 0) else w.clock:SetPoint("RIGHT", w, "RIGHT", -8, 0) end
    local c = STATE_DOT[st] or DOT_NONE
    w.dot:SetColorTexture(c[1], c[2], c[3], 1)
    w.dot:SetShown(kind ~= nil)
    local bs = M.BoardScope(board)
    if timer then
      -- (HC-101 P3) what the board counts from: "Farming  since 14:02" (its period's start; not once stopped)
      local bw = st ~= "stopped" and M.BoardWindow(board)
      local since = bw and bw.start
      local sinceText = since and ("  |cff808080" .. format(L["since %s"], ns.LineWhen and ns.LineWhen(since)
        or ns.wow.date("%H:%M", since)) .. "|r") or ""
      w.name:SetText((st == "running" and board.name or (board.name .. "  (" .. L[st] .. ")")) .. sinceText)
      w.clock:SetText(U.duration(active))
      w.pause:SetText(st == "running" and L["Pause"] or (st == "paused" and L["Resume"] or L["Start"]))
      if w.pause.isIcon then
        setIcon(w.pause, st == "running" and (ICON_FALLBACK and "bars" or ICON_PAUSE) or ICON_PLAY)
      end
    elseif bs == "run" then
      w.name:SetText(board.name .. " \194\183 " .. Boards.RunWord())
      w.clock:SetText(kind and U.duration(active) or "")
    elseif bs == "fight" or bs == "pull" then
      -- (HC-101 P2) "Board · fight 0:32" while it goes on, "· last fight" after it
      w.name:SetText(board.name .. " \194\183 " .. Boards.FightWord(bs, kind and st or nil))
      w.clock:SetText(kind and U.duration(active) or "")
    elseif bs ~= "timer" then
      w.name:SetText(board.name .. " \194\183 " .. L[M.SCOPE_WORD[bs] or bs])
      w.clock:SetText(kind and U.duration(active) or "")
    else
      w.name:SetText(L["no timers on this board"])
      w.clock:SetText("")
    end
  elseif row.kind == "hero" then
    local st, v = drawReading(board, i, w.label, w.value)
    local room = (board.width or M.WIDTH) - 20
    fitValue(w.value, room, 2)
    -- (HC-52) the recent rate at each of the last active minutes; until two are sampled, gains per minute
    local vals = row.spark and not st and not M.ReadsPart(tile) and M.HasExtra(tile, "sparkline")
      and (M.RecentSparkline(tile, board, SPARK_N, sparkBuf) or M.Sparkline(tile.reading, SPARK_N, 60, sparkBuf))
    w.spark:SetShown(vals and true or false)
    if vals then
      M.SparkHeights(vals, SPARK_H, sparkH)
      for k = 1, SPARK_N do w.bars[k]:SetHeight(sparkH[k] or 1) end
    end
    local avg = compareFor(board, i)
    w.compare:SetText(avg and M.CompareText(v, avg) or "")    -- the board's period against past runs here
    local tv, ts = M.TrendBadge(tile, board)
    if tv then
      local c = TREND_RGB[ts]
      w.trend:SetText(ns.TrendText(tv))
      w.trend:SetTextColor(c[1], c[2], c[3])
      -- (0.5.0) words that don't fit beside the number: the arrow alone
      local vw, tw = plainWidth(w.value), plainWidth(w.trend)
      if not (vw and tw) or vw + 6 + 14 + 1 + tw > room then w.trend:SetText("") end
      if ARROW[ts] then
        w.trendArrow:SetTexture(ARROW[ts])
        -- the arrow art is gold: grey it first so the tint matches the words (red on gold drew orange, 2026-11-20)
        if w.trendArrow.SetDesaturated then w.trendArrow:SetDesaturated(true) end
        w.trendArrow:SetVertexColor(c[1], c[2], c[3])
        w.trendArrow:Show()
      else
        w.trendArrow:Hide()
      end
    else
      w.trend:SetText("")
      w.trendArrow:Hide()
    end
  elseif row.kind == "grid" then
    for c, cell in ipairs(w.cells) do
      local idx = row.tiles[c]
      if idx then drawCell(w, cell, board, idx)
      else cell.label:SetText(""); cell.value:SetText(""); cell.arrow:Hide() end
    end
  elseif row.kind == "bar" then
    drawReading(board, i, w.label, w.value)
    local frac, ptext, done = M.Progress(tile, board)
    if frac then
      w.value:SetText(ptext)
      local full = (w.GetWidth and w:GetWidth() or 0) - 20
      w.fill:SetWidth(max(1, floor(max(0, full) * frac + 0.5)))
      if done then w.fill:SetColorTexture(FULL[1], FULL[2], FULL[3], 0.9) else w.fill:SetColorTexture(FILL[1], FILL[2], FILL[3], 0.85) end
      w.fill:Show()
    else
      w.fill:Hide()                                   -- no target now (a reading's own went away): no empty bar
    end
    w.track:SetShown(frac ~= nil)
  elseif row.kind == "gauge" and M.TileCalc(tile) == "trend" then
    -- (HC-96) the pace dial: the centre dot is "on pace"; the dots from it to the needle light in the trend's colour
    -- (green faster, red slower); inside the ±10% band only the centre lights, white. The words are the value's.
    drawReading(board, i, w.label, w.value)
    local pos, st = M.PaceDial(tile, board)
    local lo, hi = M.PaceDots(pos, GAUGE_N)
    local centre = floor((GAUGE_N + 1) / 2 + 0.5)
    local c = TREND_RGB[st or "flat"]
    for k = 1, GAUGE_N do
      local dot = w.dots[k]
      if lo and k >= lo and k <= hi then dot:SetColorTexture(c[1], c[2], c[3], 0.9)
      elseif k == centre then dot:SetColorTexture(1, 1, 1, 0.35)          -- the mark: where "on pace" sits
      else dot:SetColorTexture(1, 1, 1, 0.12) end
    end
  elseif row.kind == "gauge" then
    drawReading(board, i, w.label, w.value)
    local frac, ptext, done = M.Progress(tile, board)
    if ptext and frac then w.value:SetText(ptext) end
    local lit = frac and floor(frac * GAUGE_N + 0.5) or 0
    for k = 1, GAUGE_N do
      local dot = w.dots[k]
      if k > lit then dot:SetColorTexture(1, 1, 1, 0.12)
      elseif done then dot:SetColorTexture(FULL[1], FULL[2], FULL[3], 0.9)
      else dot:SetColorTexture(FILL[1], FILL[2], FILL[3], 0.85) end
    end
  elseif row.kind == "odometer" then
    drawOdometer(w, board, i)
  elseif row.kind == "mix" then
    drawMix(w, board, i)
  elseif row.kind == "row" then
    drawReading(board, i, w.label, w.value)
    if w.arrow then drawArrow(w.arrow, tile, board) end
  elseif row.kind == "label" then
    w.label:SetText(tile.text or L["Heading"])
    w.value:SetText("")
  end
end

local STRIP_LABEL = K and K.Code("faint", GLASS) or "|cffa8a8a8"

--- The strip's text and the state its dot shows (only on the board's timer: the dot pauses nothing else, HC-55).
local function stripText(board)
  local parts = {}
  local kind, st, active = M.BoardClock(board)
  local bs = M.BoardScope(board)
  local hi = M.HeroIndex(board)
  if hi then
    local tile = board.tiles[hi]
    local v, t, _, vst = M.TileValue(tile, board)
    -- the hero's name first, dimmed: a fresh Pocket board read "- 0:09" and nothing said what it counts (2026-11-22)
    parts[#parts + 1] = STRIP_LABEL .. M.TileLabel(tile, board) .. "|r " .. valueText(t, vst)
    local avg = compareFor(board, hi)
    local _, pct = M.CompareText(v, avg)
    if pct then parts[#parts + 1] = M.PctText(pct) end
  else
    parts[#parts + 1] = board.name
  end
  if kind == "timer" then
    parts[#parts + 1] = st == "running" and U.duration(active) or L[st]
  elseif kind == "session" or kind == "run" or kind == "fight" or kind == "pull" then
    parts[#parts + 1] = U.duration(active)
  elseif bs == "run" then
    parts[#parts + 1] = L["no run yet"]
  elseif bs == "fight" or bs == "pull" then
    parts[#parts + 1] = L["no fight yet"]
  elseif bs ~= "timer" then
    parts[#parts + 1] = L[M.SCOPE_WORD[bs] or bs]
  end
  return table.concat(parts, "  "), kind == "timer" and st or nil
end

local function refreshFull(f)
  local board = f.board
  if f.layoutKey ~= M.LayoutKey(board) then
    layoutFull(f)
    f:SetHeight(f.fullH)
  end
  for _, w in ipairs(f.rowFrames) do
    local ok, err = pcall(drawRow, w, board)
    if not ok then ns.Error(err) end
  end
end

local function refreshStrip(f)
  local s, st = stripText(f.board)
  f.strip.text:SetText(s)
  if st then
    local c = STATE_DOT[st] or DOT_NONE
    f.strip.dot:SetColorTexture(c[1], c[2], c[3], 1)
    f.strip.dot:Show()
  else
    f.strip.dot:Hide()
  end
end

---------------------------------------------------------------------------
-- Board frames
---------------------------------------------------------------------------

local function savePos(f)
  Wd.PinTopLeft(f)
  f.board.pos = Wd.SavedPoint(f)
end

-- Boards draw below our windows (HC-43): a board is on-screen numbers, like unit frames, so it sits in LOW, and the
-- Hard Counters window (MEDIUM) is always above it, clicked or not. Blizzard's panels and bags (MEDIUM) are too.
-- The flyout stays in LOW, above its own board.
Boards.STRATA = "LOW"
local FLYOUT_LEVELS = 20

local function newFullFrame(name, board)
  local f = CreateFrame("Frame", name, UIParent)
  f.board = board
  f:SetFrameStrata(Boards.STRATA)
  f:SetClampedToScreen(true)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  local g = role("ground", M.BG_DEFAULT)
  f.bg:SetColorTexture(g[1], g[2], g[3], M.BG_ALPHA_DEFAULT)
  f.kitGround = K and GLASS or nil          -- (what opens from a board takes its ground: K.GroundOf)
  f.rowFrames = {}
  return f
end

local function ensureFlyout(f)
  if f.fly then return f.fly end
  local fly = newFullFrame(nil, f.board)
  fly.isFlyout = true                                    -- no control row: the strip has the clock
  fly:SetFrameLevel(f:GetFrameLevel() + FLYOUT_LEVELS)   -- above its board and the board's tiles, below our windows
  fly:Hide()
  f.fly = fly
  return fly
end

local function showFlyout(f)
  local fly = ensureFlyout(f)
  fly.board = f.board
  fly:SetWidth(f.board.width or M.WIDTH)
  fly.bg:SetColorTexture(M.BoardBg(f.board))
  fly.layoutKey = nil
  refreshFull(fly)
  fly:ClearAllPoints()
  local top = f:GetTop() or 0
  local half = (UIParent:GetHeight() or 768) / 2
  if top > half then fly:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, -2) else fly:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 0, 2) end
  fly:Show()
end

local function buildStrip(f)
  local s = CreateFrame("Button", nil, f)
  s:SetAllPoints(f)
  s:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  s.dot = s:CreateTexture(nil, "OVERLAY")
  s.dot:SetSize(8, 8)
  s.dot:SetPoint("LEFT", 6, 0)
  s.text = text(s, "GameFontHighlight")
  s.text:SetPoint("LEFT", 20, 0)
  s.text:SetPoint("RIGHT", -6, 0)
  s:SetScript("OnReceiveDrag", function(self) Boards.DropItem(self, f.board, nil) end)
  s:SetScript("OnClick", function(self, button)
    if Boards.DropItem(self, f.board, nil) then return end     -- an item carried here: not a pause
    if isEditing(f.board) then return end
    if button == "RightButton" then Boards.StripMenu(self, f.board); return end
    -- the strip pauses or starts the board's timer (§6.3, DESIGN §16.8)
    toggleAll(f.board)
  end)
  s:SetScript("OnEnter", function(self)
    if isEditing(f.board) then return end
    showFlyout(f)
    -- what the strip is and what a click does, on the side the tiles did not open on
    if K then
      local top = f:GetTop() or 0
      local below = top > (UIParent:GetHeight() or 768) / 2
      local st = M.BoardState(f.board)
      K.ShowTip(self, { title = f.board.name, kind = L["Board, one line"],
        state = st and (st == "running" and L["Now: its clock is running"] or L["Now: its clock is paused"]) or nil,
        on = st == "running",
        hints = { st and L["Click: pause or start its clock."] or nil, L["Right-click: its menu (Mini mode there opens it up again)."] },
        anchor = below and "ANCHOR_TOP" or "ANCHOR_BOTTOM" })
    end
  end)
  s:SetScript("OnLeave", function()
    if f.fly then f.fly:Hide() end
    if K then K.HideTip() end
  end)
  f.strip = s
end

local function buildEditChrome(f)
  local board = f.board
  local bar = CreateFrame("Button", nil, f)
  bar:SetHeight(NAMEBAR_H)
  bar:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 0, 0)
  bar:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", 0, 0)
  bar:RegisterForClicks("RightButtonUp")
  local bg = bar:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(PLATE[1], PLATE[2], PLATE[3], 0.9)
  -- Done leaves edit mode: this board's own, or every board's when all are edited (HC-42: the toolbar is gone)
  local function doneWords()
    if state.combat then   -- (2026-12-04) edit mode stays through a fight; Escape is the game's until it ends
      return editAll and L["Stop editing boards (Escape does it after the fight)"]
        or L["Stop editing this board (Escape does it after the fight)"]
    end
    return editAll and L["Stop editing boards (Escape does it too)"] or L["Stop editing this board (Escape does it too)"]
  end
  if K then                                  -- (an action: a plate, on the HUD's ground)
    bar.done = K.Action(bar, L["Done"], function() return { title = L["Done"], kind = L["Action"], text = doneWords(),
      click = L["Click: stop editing."] } end, function() Boards.Done(f.board) end, { ground = GLASS, width = 46 })
  else
    bar.done = Wd.Button(bar, L["Done"], 46, function() Boards.Done(f.board) end)
    Wd.Tip(bar.done, doneWords)
  end
  bar.done:SetHeight(NAMEBAR_H - 2)
  bar.done:SetPoint("RIGHT", bar, "RIGHT", -1, 0)
  bar.text = text(bar, "GameFontNormalSmall")
  bar.text:SetPoint("LEFT", 6, 0)
  bar.text:SetPoint("RIGHT", bar.done, "LEFT", -4, 0)
  bar:SetScript("OnClick", function(self) Boards.BoardMenu(self, f.board) end)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() f:StartMoving() end)
  bar:SetScript("OnDragStop", function() f:StopMovingOrSizing(); savePos(f) end)
  f.nameBar = bar
  local add
  if K then
    -- the name bar says what it is (it had no tooltip): the board being edited, and its two gestures
    K.Tip(bar, function() return { title = f.board.name, kind = L["Board, being edited"],
      hints = { L["Drag: move the board."], L["Right-click: its options."] } } end)
    -- (it opens a list: a field with a caret)
    add = K.MenuButton(f, "+", function() return { title = L["Add"], kind = L["Menu"], text = L["Add a reading or a heading"],
      click = L["Click: the list of numbers, by tracker."] } end,
      function(self) Boards.AddMenu(self, f.board) end, { ground = GLASS, width = 46 })
  else
    add = Wd.Button(f, "+", 40, function(self) Boards.AddMenu(self, f.board) end)
    Wd.Tip(add, function() return L["Add a reading or a heading"] end)
  end
  add:SetHeight(ADD_H)
  add:SetPoint("TOP", f, "BOTTOM", 0, -2)
  f.addBtn = add
  -- the grip changes the width only: the height always follows the tiles (§6.1)
  Wd.Grip(f, function() return isEditing(f.board) end, function(self)
    board.width = floor(max(M.MIN_WIDTH, math.min(M.MAX_WIDTH, self:GetWidth())) + 0.5)
    savePos(self)
    Boards.Refresh(board.id, true)
  end, 1)
  -- the grip says what it does (it had no tooltip)
  if K and f.grip and f.grip.GetScript and not f.grip:GetScript("OnEnter") then
    K.Tip(f.grip, { title = L["Width"], kind = L["Handle"], text = L["The board's width. Its height always follows its tiles."],
      hints = { L["Drag: wider or narrower."] } })
  end
end

local function setEditChrome(f, on)
  if not f.nameBar then buildEditChrome(f) end
  f.nameBar:SetShown(on)
  f.addBtn:SetShown(on and not f.board.mini)
  f.grip:SetShown(on and not f.board.mini)
  f.nameBar.text:SetText(f.board.name .. (f.board.mini and ("  " .. L["(mini)"]) or "") .. "  \194\183 " .. L["right-click: options"])
  f:SetMovable(true)
  if on then
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePos(self) end)
    f.bg:SetColorTexture(0.10, 0.08, 0.02, 0.85)
  else
    -- (the user, 2026-11-25: a Ctrl-dragged board stuck to the cursor) This runs at every redraw of a board that
    -- was edited once. While the move key has the board armed, or it is being dragged, its drag scripts and its
    -- mouse are the move's: clearing them here took away the script that ends the drag.
    if not (f.moveArmed or f.dragging) then
      f:SetScript("OnDragStart", nil)
      f:SetScript("OnDragStop", nil)
    end
    f.bg:SetColorTexture(M.BoardBg(f.board))
  end
  if on and f.handle then f.handle:Hide(); f.moveHandle:Hide(); f.hideHandle:Hide() end
  if on then f.moveArmed = nil end
  if on or not (f.moveArmed or f.dragging) then setMouse(f) end
end

-- The hover chrome of a locked board (HC-42 a; the move handle and the move key: the user, 2026-11-25). Boards are
-- click-through, so they get no OnEnter: Boards.Hover polls IsMouseOver ten times a second instead (chrome that
-- always took the mouse would eat clicks and camera drags on its spot). While the cursor is over a full board two
-- small tabs show above it, at opposite corners so neither is clicked for the other: "Move" above the top-left
-- corner (drag it: the board follows) and "Edit" above the top-right one (click: that board's edit mode). They take
-- clicks only while shown. Not on mini boards (their strip's menu has "Edit this board"), not in combat, not while
-- the board is edited.
-- The move key (Options: Ctrl by default, Shift, Alt or none): while it is held with the cursor over a board, the
-- board itself takes the mouse and drags, full or mini, in combat too; released, it is click-through again.
local HANDLE_W, HANDLE_H = 40, 16
local MOVE_W = 46

Boards.MOVE_KEYS = { "SHIFT", "CTRL", "ALT", "NONE" }
local MOVE_KEY_SET = { SHIFT = true, CTRL = true, ALT = true, NONE = true }
local MOVE_KEY_WORD = { SHIFT = "Shift", CTRL = "Ctrl", ALT = "Alt" }

--- The key that moves a locked board while held: "CTRL" (default), "SHIFT", "ALT" or "NONE".
function Boards.MoveKey()
  local k = ns.settings and ns.settings.boardMoveKey
  return MOVE_KEY_SET[k] and k or "CTRL"
end

--- The move key as a word ("Shift"), or nil when moving by key is off.
function Boards.MoveKeyWord() return MOVE_KEY_WORD[Boards.MoveKey()] end

local function moveKeyDown()
  local k = Boards.MoveKey()
  if k == "NONE" then return false end
  return ns.wow.modifierDown and ns.wow.modifierDown(k) or false
end

local function startMove(f)
  f:SetMovable(true)
  f.dragging = true
  f.wasDragged = true
  f:StartMoving()
end

local function stopMove(f)
  f:StopMovingOrSizing()
  f.dragging = nil
  savePos(f)
end

--- Is the left mouse button held? (nil when the client can't say.)
local function leftDown()
  local fn = rawget(_G, "IsMouseButtonDown")
  if type(fn) ~= "function" then return nil end
  local ok, down = pcall(fn, "LeftButton")
  if not ok then return nil end
  return down and true or false
end

local function handleTab(f, label, width, point, rel)
  local h = CreateFrame("Button", nil, f)
  h:SetSize(width, HANDLE_H)
  h:SetPoint(point, f, rel, 0, 0)
  local bg = h:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(PLATE[1], PLATE[2], PLATE[3], 0.9)
  h.text = text(h, "GameFontNormalSmall", "CENTER")
  h.text:SetAllPoints()
  h.text:SetText(label)
  h:Hide()
  return h
end

local function ensureHandle(f)
  if f.handle then return f.handle end
  local h = handleTab(f, L["Edit"], HANDLE_W, "BOTTOMRIGHT", "TOPRIGHT")
  h:SetScript("OnClick", function() Boards.EditBoard(f.board.id, true) end)
  if K then
    K.Tip(h, { title = L["Edit"], kind = L["Action"], text = L["Edit this board: add, remove, restyle and move its numbers"],
      hints = { L["Click: edit it (Done, or Escape, ends it)."], L["Right-click: the board's menu."] } })
  else
    Wd.Tip(h, function() return L["Edit this board: add, remove, restyle and move its numbers"] end)
  end
  Wd.RightMenu(h, function() return Boards.BoardMenuItems(f.board) end)
  f.handle = h
  -- (0.5.0, C2) Hide, beside Edit: takes the board off the HUD (the window's On HUD switch), and says how it comes back
  local x = handleTab(f, L["Hide"], HANDLE_W, "BOTTOMRIGHT", "TOPRIGHT")
  x:ClearAllPoints()
  x:SetPoint("RIGHT", h, "LEFT", -2, 0)
  x:SetScript("OnClick", function() Boards.TakeOff(f.board) end)
  if K then
    K.Tip(x, { title = L["Hide"], kind = L["Action"],
      text = L["Take this board off your HUD. It keeps counting; the Hard Counters window (/hc) puts it back."],
      hints = { L["Click: take it off."], L["Right-click: the board's menu."] } })
  else
    Wd.RichTip(x, function() return { title = L["Hide"],
      text = L["Take this board off your HUD. It keeps counting; the Hard Counters window (/hc) puts it back."],
      click = L["Click: take it off."] } end)
  end
  Wd.RightMenu(x, function() return Boards.BoardMenuItems(f.board) end)
  f.hideHandle = x
  -- the move handle, at the other corner: drag it and the board follows
  local m = handleTab(f, L["Move"], MOVE_W, "BOTTOMLEFT", "TOPLEFT")
  m:RegisterForDrag("LeftButton")
  m:SetScript("OnDragStart", function() startMove(f) end)
  m:SetScript("OnDragStop", function() stopMove(f) end)
  local function moveWords()
    local key = Boards.MoveKeyWord()
    if key then return format(L["Drag this to move the board. Or hold %s and drag the board itself (Options: the key)."], key) end
    return L["Drag this to move the board."]
  end
  if K then
    K.Tip(m, function() return { title = L["Move"], kind = L["Handle"], text = moveWords(),
      hints = { L["Drag: the board follows."], L["Right-click: the board's menu."] } } end)
  else
    Wd.Tip(m, moveWords)
  end
  Wd.RightMenu(m, function() return Boards.BoardMenuItems(f.board) end)
  f.moveHandle = m
  return h
end

--- Can this board show its handles now?
local function handleFits(f)
  return f:IsShown() and not f.board.mini and not isEditing(f.board) and not state.combat
end

--- The board takes the mouse and drags while the move key is held over it (armed), and lets go after.
local function armMove(f, on)
  if (f.moveArmed or false) == on then return end
  f.moveArmed = on or nil
  local grab = (f.strip and f.strip:IsShown()) and f.strip or nil    -- a mini board: its strip has the mouse
  if on then
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) startMove(self) end)
    f:SetScript("OnDragStop", function(self) stopMove(self) end)
    if grab then
      grab:RegisterForDrag("LeftButton")
      grab:SetScript("OnDragStart", function() startMove(f) end)
      grab:SetScript("OnDragStop", function() stopMove(f) end)
    end
  else
    f:SetScript("OnDragStart", nil)
    f:SetScript("OnDragStop", nil)
    if f.strip then
      f.strip:SetScript("OnDragStart", nil)
      f.strip:SetScript("OnDragStop", nil)
    end
    setMouse(f)
  end
end

-- (0.5.0, G3; the user chose Alt+click) the key that, clicked with on a board's tile, shows how its number is made.
-- While it is held over a board the board takes clicks (not drags); released, it is click-through again.
Boards.INFO_KEYS = { "ALT", "SHIFT", "CTRL", "NONE" }
local INFO_KEY_SET = { ALT = true, SHIFT = true, CTRL = true, NONE = true }
local INFO_KEY_WORD = { SHIFT = "Shift", CTRL = "Ctrl", ALT = "Alt" }

function Boards.InfoKey()
  local k = ns.settings and ns.settings.boardInfoKey
  return INFO_KEY_SET[k] and k or "ALT"
end
function Boards.InfoKeyWord() return INFO_KEY_WORD[Boards.InfoKey()] end

local function infoKeyDown()
  local k = Boards.InfoKey()
  if k == "NONE" then return false end
  return ns.wow.modifierDown and ns.wow.modifierDown(k) or false
end
Boards.InfoKeyDown = infoKeyDown          -- (the Boards tab's cards use the same key, 0.5.0-beta2)

local function armInfo(f, on)
  if (f.infoArmed or false) == on then return end
  f.infoArmed = on or nil
  if on then f:EnableMouse(true) elseif not f.moveArmed then setMouse(f) end
end

--- The tile under the cursor on a full board: its row frame and index, or nil (the header, the padding).
local function tileUnderCursor(f)
  for _, w in ipairs(f.rowFrames or {}) do
    if w:IsShown() and w.IsMouseOver and w:IsMouseOver() and w.tileAt then
      local i = w.tileAt(w)
      local t = i and f.board.tiles[i]
      if t and t.kind == "reading" then return w, i end
      return w, nil
    end
  end
  return nil
end

--- The info key's click on a board (G3): the tooltip for the tile under the cursor; a right-click there opens the
--- tile's menu, on the header the board's (D0), without edit mode. True when it did something.
function Boards.InfoClick(f, button)
  if not f.infoArmed or f.board.mini then return false end
  local w, i = tileUnderCursor(f)
  if button == "RightButton" then
    if i then Boards.TileMenu(w, f.board, i) else Boards.BoardMenu(w or f, f.board) end
    return true
  end
  if i and ns.Synopsis then ns.Synopsis.Show(w, f.board.tiles[i], f.board, "tip", true); return true end
  return false
end

local HOVER_GAP = 0.1
local sinceHover = HOVER_GAP

--- Show or hide each board's Edit and Move tabs by where the cursor is, and arm the boards under the cursor for
--- moving while the move key is held. Returns how many boards show their tabs (tests).
function Boards.Hover(elapsed)
  sinceHover = sinceHover + (elapsed or 0)
  if sinceHover < HOVER_GAP then return nil end
  sinceHover = 0
  local shown = 0
  local keyDown = moveKeyDown()
  local infoDown = infoKeyDown()
  -- (G3) the HUD's tooltip goes on a click off its board where GLOBAL_MOUSE_DOWN doesn't fire, and when its board goes
  local syn = ns.Synopsis
  local fromHud = syn and select(4, syn.Current()) or nil      -- (select: an "and" would keep the first value only)
  if syn and syn.IsShown("tip") and fromHud then
    local _, tb = syn.Current()
    local tf = tb and frames[tb.id]
    local isDown = rawget(_G, "IsMouseButtonDown")
    local anyDown = isDown and (isDown("LeftButton") or isDown("RightButton"))
    if not (tf and tf:IsShown()) or (anyDown and not (tf.IsMouseOver and tf:IsMouseOver())) then syn.Hide() end
  end
  for _, f in pairs(frames) do
    -- a drag whose end we never heard (the button is up and the board still follows the cursor): end it here
    if f.dragging and leftDown() == false then stopMove(f) end
    local onBoard = f:IsShown() and f.IsMouseOver and f:IsMouseOver() or false
    local over = false
    if handleFits(f) then
      over = onBoard or (f.handle and f.handle:IsShown() and (f.handle:IsMouseOver() or f.moveHandle:IsMouseOver()
        or f.hideHandle:IsMouseOver())) or f.dragging or false
    end
    if over then
      local h = ensureHandle(f)
      if not h:IsShown() then h:Show(); f.moveHandle:Show(); f.hideHandle:Show() end
      shown = shown + 1
    elseif f.handle and f.handle:IsShown() then
      f.handle:Hide()
      f.moveHandle:Hide()
      f.hideHandle:Hide()
    end
    if not isEditing(f.board) then
      armMove(f, (f.dragging or (onBoard and keyDown)) and true or false)
      armInfo(f, (onBoard and infoDown and not f.board.mini) and true or false)
    elseif f.moveArmed then
      f.moveArmed = nil                 -- edit mode took over the drag scripts (setEditChrome)
    end
  end
  return shown
end

local function ensureFrame(board)
  local f = frames[board.id]
  if f then f.board = board; return f end
  f = newFullFrame("HardCountersBoard_" .. board.id, board)
  buildStrip(f)
  -- an item dropped beside the tiles (the board's padding, an empty board)
  f:SetScript("OnReceiveDrag", function(self) Boards.DropItem(self, self.board, nil) end)
  f:SetScript("OnMouseUp", function(self, button)
    if Boards.DropItem(self, self.board, nil) then return end
    if self.wasDragged then self.wasDragged = nil; return end   -- the end of a move, not a click
    Boards.InfoClick(self, button)
  end)
  f:Hide()
  -- BlizzMove only scales a board (Ctrl+wheel in edit mode): moving is ours (name bar, frame drag), and a draggable
  -- registration made boards take the mouse and snap back to BlizzMove's last drag spot (2026-11-20)
  Wd.BlizzMove(f, f:GetName(), { NonDraggable = true })
  f:EnableMouse(isEditing(board) or holding)          -- after registering: click-through unless edited
  frames[board.id] = f
  return f
end

local function applyGeometry(f)
  local b = f.board
  Wd.PlaceAt(f, b.pos or { "TOP", 0, -120, "TOP" })
  f:SetScale(b.scale or 1)
  f:SetWidth(b.width or M.WIDTH)
end

---------------------------------------------------------------------------
-- Finding a board (HC-68, the Boards tab): Show now, a row's hover, Reset position, the status in words. Boards
-- are clamped to the screen, so a board goes missing by its rules, mouse-over fade, a tiny scale, Blizzard frames
-- on top or a UI scale change; these cover those.
---------------------------------------------------------------------------

local peekUntil = {}        -- board id -> time: Show now shows it, whatever its rules, until then
local hovered = {}          -- board id -> true: its row is hovered in the Boards tab
Boards.SHOW_NOW = 20        -- seconds

local function peeking(id)
  if hovered[id] then return true end
  local t = peekUntil[id]
  if t and t > ns.wow.time() then return true end
  peekUntil[id] = nil
  return false
end

--- Show a board for a while whatever its rules (Show now): SHOW_NOW seconds, then its rules again.
function Boards.ShowNow(id, seconds)
  seconds = seconds or Boards.SHOW_NOW
  peekUntil[id] = ns.wow.time() + seconds
  Boards.Refresh(id, true)
  Boards.Flash(id)
  C_Timer.After(seconds + 0.1, function() Boards.Refresh(id) end)
end

Boards.GHOST_ALPHA = 0.3

--- A board's row or panel is hovered in the Hard Counters window: a board on the HUD shows (whatever its rules),
--- raised above the window (HIGH) and flashing, until the pointer leaves (on = false): then back to LOW and its
--- rules. A board that is not on the HUD only shows faintly where it would be, with no flash and not raised (0.4.0,
--- the user: hovering it "shouldn't full reveal and highlight the HUD counterpart"). full: reveal it anyway (the
--- tutorial points at a board that way).
function Boards.Highlight(id, on, full)
  local b = M.Get(id)
  local ghost = on and not full and b and not b.shown
  hovered[id] = on and (ghost and "ghost" or true) or nil
  Boards.Refresh(id)
  local f = frames[id]
  if not f then return end
  local lit = on and not ghost
  f:SetFrameStrata(lit and "HIGH" or Boards.STRATA)
  if not f.hoverFlash then
    f.hoverFlash = f:CreateTexture(nil, "OVERLAY")
    f.hoverFlash:SetAllPoints()
    f.hoverFlash:SetColorTexture(FILL[1], FILL[2], FILL[3], 0.25)
  end
  f.hoverFlash:SetShown(lit and true or false)
end

--- One flash over the whole board (a new board, Show now, Reset position).
function Boards.Flash(id)
  local f = frames[id]
  if not (f and f:IsShown()) then return end
  if not f.wholeFlash then
    f.wholeFlash = f:CreateTexture(nil, "OVERLAY")
    f.wholeFlash:SetAllPoints()
    f.wholeFlash:SetColorTexture(FILL[1], FILL[2], FILL[3], 0.35)
  end
  f.wholeFlash:Show()
  C_Timer.After(0.8, function() f.wholeFlash:Hide() end)
end

--- Back to the centre of the screen at scale 1 (Reset position).
function Boards.ResetPosition(board)
  board.pos, board.scale = { "CENTER", 0, 0, "CENTER" }, 1
  local f = frames[board.id]
  if f then f.placed = nil end
  Boards.Refresh(board.id, true)
  Boards.Flash(board.id)
end

-- (2026-11-25, the user) "On HUD" / "Only here" say where a board is; "Shown" / "Off" said neither
local REASON = { off = "Only here", runOnly = "On HUD, hidden: only during dungeon runs", instance = "On HUD, hidden: in instances",
  combat = "On HUD, hidden: in combat" }

--- The board's status in words for the Boards, Explorer and Overview tabs: "On HUD"; "Only here" (in the Hard Counters window,
--- not on screen); "On HUD, hidden: in combat" (naming the rule); "Off screen?" (on the HUD but outside the screen);
--- "On HUD (faded)" (mouse-over fade); "Tiny?" (a scale under 0.5).
function Boards.Status(board)
  local f = frames[board.id]
  local st = { combat = state.combat, instance = state.instance, runOpen = HC:IsInRun(), mouseOver = true,
    editing = isEditing(board), editOwn = editIds[board.id] == true }
  local shown, _, why = M.Visibility(board, st)
  if not shown then return L[REASON[why] or "Hidden"], why end
  if not board.shown then return L["Only here (on screen while edited)"], "off" end
  if (board.scale or 1) < 0.5 then return L["Tiny?"], "tiny" end
  if f and f:IsShown() then
    local l, r, t, b = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
    local W, H = UIParent:GetWidth(), UIParent:GetHeight()
    local s = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if type(l) == "number" and type(r) == "number" and type(t) == "number" and type(b) == "number"
        and type(W) == "number" and type(H) == "number" and type(s) == "number"
        and (r * s < 1 or l * s > W - 1 or t * s < 1 or b * s > H - 1) then
      return L["Off screen?"], "offscreen"
    end
  end
  if (board.show or {}).mouseoverFade or M.BoardAlpha(board) < 0.5 then return L["On HUD (faded)"], "faded" end
  return L["On HUD"], "shown"
end

--- Redraw one board: visibility, mode, values. rebuild = true re-lays its rows (tiles or width changed).
function Boards.Refresh(id, rebuild)
  local board = M.Get(id)
  local f = frames[id]
  if not board then
    if f then f:Hide(); if f.fly then f.fly:Hide() end end
    if editIds[id] then editIds[id] = nil; Boards.SyncEscape() end   -- a board deleted while edited
    return
  end
  f = ensureFrame(board)
  local editingThis = isEditing(board)
  state.editing = editingThis
  state.editOwn = editIds[id] == true           -- (v8) a board edited on its own shows meanwhile, "Only here" or not
  state.peek = peeking(id)                      -- (HC-68) Show now, or its row hovered in the Boards tab
  state.runOpen = HC:IsInRun()                  -- "only during a dungeon run" (HC-101 P4: from the timeline)
  state.mouseOver = f:IsShown() and f.IsMouseOver and f:IsMouseOver() or false
  local shown, alpha = M.Visibility(board, state)
  -- (0.4.0) hovered in the window while not on the HUD: only a faint outline of where it would be
  if hovered[id] == "ghost" and shown and not (editingThis or state.editOwn) and not (peekUntil[id] and peekUntil[id] > ns.wow.time()) then
    alpha = math.min(alpha or 1, Boards.GHOST_ALPHA)
  end
  if not shown then
    if f:IsShown() then f:Hide() end
    if f.fly then f.fly:Hide() end
    Boards.Tick(f, nil)
    return
  end
  if (rebuild or not f.placed) and not f.dragging then      -- (never re-anchor a board under the cursor)
    applyGeometry(f)
    f.placed = true
    f.layoutKey = nil
  end
  f:SetAlpha(alpha)
  if not editingThis then f.bg:SetColorTexture(M.BoardBg(board)) end
  if board.mini and not editingThis then
    -- switching to the strip: the full view's rows go. (Not keyed on layoutKey: a rebuild has just cleared it, which
    -- left the rows on screen under the strip after leaving edit mode.)
    if #f.rowFrames > 0 then clearRows(f) end
    f.layoutKey = nil
    f:SetHeight(M.HEIGHT.strip)
    f.strip:Show()
    refreshStrip(f)
  else
    f.strip:Hide()
    if f.fly then f.fly:Hide() end
    refreshFull(f)
    f:SetHeight(f.fullH)
    -- the grip changes the width only
    Wd.SetResizeBounds(f, M.MIN_WIDTH, f.fullH, M.MAX_WIDTH, f.fullH)
  end
  if editingThis or f.nameBar then setEditChrome(f, editingThis) end
  if not f:IsShown() then f:Show() end
  Boards.Tick(f, M.TickRate(board, select(2, M.BoardClock(board)) == "running"))
end

--- One ticker per visible board, at its rate; nil stops it.
function Boards.Tick(f, rate)
  if f.tickRate == rate and (rate == nil or f.ticker) then return end
  if f.ticker then f.ticker:Cancel(); f.ticker = nil end
  f.tickRate = rate
  if rate then
    local id = f.board.id
    f.ticker = C_Timer.NewTicker(rate, function() Boards.Refresh(id) end)
  end
end

function Boards.RefreshAll(rebuild)
  if ns.settings and ns.SetPlacedReadings then ns.SetPlacedReadings(M.PlacedReadings()) end   -- refresh events
  if not ns.settings then return end
  local seen = {}
  for _, b in ipairs(M.Store().list) do
    seen[b.id] = true
    local ok, err = pcall(Boards.Refresh, b.id, rebuild)
    if not ok then ns.Error(err) end
  end
  for id, f in pairs(frames) do
    if not seen[id] then
      f:Hide()
      if f.fly then f.fly:Hide() end
      Boards.Tick(f, nil)
      if editIds[id] then editIds[id] = nil; Boards.SyncEscape() end   -- deleted while edited
    end
  end
end

--- For tests and the smoke test.
function Boards.Frame(id) return frames[id] end
--- Any board in edit mode (no id), or that board (an id).
function Boards.IsEditing(id)
  if id == nil then return anyEditing() end
  return editAll or editIds[id] == true
end

---------------------------------------------------------------------------
-- Edit mode (per board since HC-42; the "Editing boards" toolbar is gone)
---------------------------------------------------------------------------

-- Escape leaves edit mode: an invisible frame in UISpecialFrames, shown while any board is edited. The game hides
-- the shown special frames on Escape; hiding it ends edit mode everywhere.
-- (the user, 2026-12-04: a board in edit mode stays in it through a fight, so the player can finish what they were
-- doing) The game also hides every special frame when the player loses control (a stun, a fear: Forever's
-- PLAYER_CONTROL_LOST calls CloseAllWindows_WithExceptions) or dies, and Escape in a fight is for the target. So
-- in combat the frame is out of UISpecialFrames' way (hidden by us, which ends nothing) and back after the fight;
-- Done on the name bar still ends edit mode in combat. A hide that isn't ours is judged on the next frame: a stun
-- that starts the fight can come before PLAYER_REGEN_DISABLED.
local quietHide = false        -- SyncEscape is hiding it: not an Escape

local function inCombatNow() return state.combat or ns.wow.inCombat() end

local function ensureEscaper()
  if escaper then return escaper end
  local e = CreateFrame("Frame", "HardCountersBoardEdit", UIParent)
  e:SetSize(1, 1)
  e:SetPoint("TOP", 0, 0)
  e:Hide()                                             -- created shown: hide before the handler is set
  e:SetScript("OnHide", function()
    if quietHide or not anyEditing() then return end
    C_Timer.After(0, function()
      if not anyEditing() then return end
      if inCombatNow() then Boards.SyncEscape() else Boards.SetEditing(false) end
    end)
  end)
  tinsert(UISpecialFrames, "HardCountersBoardEdit")
  escaper = e
  return e
end

function Boards.SyncEscape()
  local e = ensureEscaper()
  if anyEditing() and not state.combat then
    if not e:IsShown() then e:Show() end
  elseif e:IsShown() then
    quietHide = true
    e:Hide()
    quietHide = false
  end
end

--- Every board in edit mode, or none (off also ends boards edited on their own). /hc edit, the launcher, Options.
--- noTrackers: don't open the Trackers window (Blizzard's Edit Mode: its own panels are already on screen).
function Boards.SetEditing(on, noTrackers)
  on = on and true or false
  if editAll == on and (on or next(editIds) == nil) then return end
  editAll = on
  if not on then for k in pairs(editIds) do editIds[k] = nil end end
  if ns.Menu then ns.Menu.Hide() end
  Boards.SyncEscape()
  Boards.RefreshAll(true)
  if on and not noTrackers and ns.ShowTrackers and not (ns.charSettings and ns.charSettings.boards and ns.charSettings.boards.noTrackersWithEdit) then
    ns.ShowTrackers(true)                             -- the Trackers window opens beside them (§6.2)
  end
end

-- HC-42 (c): Blizzard's Edit Mode, mirroring only. Entering it puts every board in edit mode, leaving it ends edit
-- mode on every board (also one edited before). Its EventRegistry callbacks reach addons on Forever (probe, 2026-11-20:
-- once per visit; the manager frame shows and hides twice, so not that). Our work runs on the next frame, outside
-- Blizzard's call, so nothing of ours runs inside its secure code path.
-- (2026-12-04) Leaving it in combat ends nothing: a stun closes Blizzard's Edit Mode too, and the boards stay edited
-- through the fight (Done ends it, or Escape after the fight).
function Boards.OnBlizzardEditMode(entering)
  if entering then Boards.SetEditing(true, true) elseif not inCombatNow() then Boards.SetEditing(false) end
end

local function mirrorLater(entering)
  return function()
    C_Timer.After(0, function()
      local ok, err = pcall(Boards.OnBlizzardEditMode, entering)
      if not ok then ns.Error(err) end
    end)
  end
end

local function listenEditMode()
  local reg = rawget(_G, "EventRegistry")
  if type(reg) ~= "table" or type(reg.RegisterCallback) ~= "function" then return false end
  local owner = {}
  return (pcall(function()
    reg:RegisterCallback("EditMode.Enter", mirrorLater(true), owner)
    reg:RegisterCallback("EditMode.Exit", mirrorLater(false), owner)
  end))
end
Boards.mirrorsEditMode = listenEditMode()   -- false on a client without EventRegistry: nothing mirrors

--- One board in edit mode or out of it (HC-42 a: its hover handle, the strip's menu, Done on its name bar). The
--- Trackers window doesn't open for one board: its [+] adds readings.
function Boards.EditBoard(id, on)
  on = on and true or nil
  if editIds[id] == on then return end
  editIds[id] = on
  if ns.Menu then ns.Menu.Hide() end
  Boards.SyncEscape()
  Boards.Refresh(id, true)
end

--- Done on a board's name bar: leaves its own edit mode, or everyone's when every board is edited.
function Boards.Done(board)
  if editAll then Boards.SetEditing(false) else Boards.EditBoard(board.id, false) end
end

---------------------------------------------------------------------------
-- Menus (right-click a tile, a board's name bar, the strip; the + button)
---------------------------------------------------------------------------

-- The game formats a popup's text (SetFormattedText(text, text_arg1, text_arg2)), so our message goes in as the
-- argument of a fixed "%s", never as the format: a "%" in it ("Gold from %s", a board named "50%") raised a Lua
-- error (playtest 2026-11-18).
local function confirm(textMsg, fn)
  StaticPopupDialogs.HARDCOUNTERS_CONFIRM = StaticPopupDialogs.HARDCOUNTERS_CONFIRM or {
    button1 = YES or "Yes", button2 = NO or "No", timeout = 0, whileDead = true, hideOnEscape = true,
  }
  local d = StaticPopupDialogs.HARDCOUNTERS_CONFIRM
  d.text = "%s"
  d.OnAccept = function() fn() end
  StaticPopup_Show("HARDCOUNTERS_CONFIRM", tostring(textMsg or ""))
end
Boards.Confirm = confirm

local function askText(prompt, current, fn)
  StaticPopupDialogs.HARDCOUNTERS_TEXT = StaticPopupDialogs.HARDCOUNTERS_TEXT or {
    button1 = OKAY or "OK", button2 = CANCEL or "Cancel", hasEditBox = true, timeout = 0, whileDead = true,
    hideOnEscape = true,
  }
  local d = StaticPopupDialogs.HARDCOUNTERS_TEXT
  d.text = "%s"                                        -- the prompt is the argument, as in confirm()
  d.OnShow = function(self)
    local eb = self.editBox or self.EditBox
    if eb then eb:SetText(current or ""); eb:HighlightText() end
  end
  d.OnAccept = function(self)
    local eb = self.editBox or self.EditBox
    fn(eb and eb:GetText() or "")
  end
  d.EditBoxOnEnterPressed = function(eb) local p = eb:GetParent(); d.OnAccept(p); p:Hide() end
  StaticPopup_Show("HARDCOUNTERS_TEXT", tostring(prompt or ""))
end
Boards.AskText = askText

--- A board just added to from elsewhere (the Explorer, the Boards tab): the new tile flashes once (on a mini
--- board, its strip). Nothing flashes when the board is not on the HUD (v8: adding to a board no longer puts it
--- there) or its own rules hide it (combat, ...).
function Boards.Reveal(board, tile)
  Boards.Refresh(board.id, true)
  local f = frames[board.id]
  if not (f and f:IsShown()) then return end
  local target = f.strip and f.strip:IsShown() and f.strip
  if not target then
    for _, w in ipairs(f.rowFrames or {}) do
      for _, i in ipairs(w.row and w.row.tiles or {}) do
        if board.tiles[i] == tile then target = w end
      end
    end
  end
  if not target then return end
  local fl = target.flash
  if not fl then
    fl = target:CreateTexture(nil, "OVERLAY")
    fl:SetAllPoints()
    fl:SetColorTexture(FILL[1], FILL[2], FILL[3], 0.35)
    target.flash = fl
  end
  fl:Show()
  C_Timer.After(0.6, function() fl:Hide() end)
end

--- The trackers a board's tiles read, switched on with their history (ns.ActivateTracker; 0.4.0, the user: a pack's
--- trackers go on as soon as one of their tiles is placed, with history). force: the player's own act (a tile added,
--- a board made). The first time ever, a hint says what that means (2026-12-04: once per account, not at every tile;
--- the Explorer lists what counts). Returns the titles.
function Boards.ActivateTrackers(board, force, only)
  local seen, titles = {}, {}
  if not ns.ActivateTracker then return titles end
  for _, t in ipairs(board and board.tiles or {}) do
    local r = type(t) == "table" and t.kind == "reading" and ns.readings[t.reading]     -- (a placement reads through)
    local tid = r and r.tracker
    if tid and not seen[tid] and (not only or only == t.reading) then
      seen[tid] = true
      if ns.ActivateTracker(tid, force) then
        local tr = HC:GetTracker(tid)
        titles[#titles + 1] = tr and tr.title or tid
      end
    end
  end
  if #titles > 0 and ns.Hint then
    ns.Hint("counting", L["Counting now, with daily history: %s. A tile you place switches its tracker on; the Explorer "
      .. "tab lists every tracker, what it keeps and what it takes on disk."], table.concat(titles, ", "))
  end
  return titles
end

--- Adding a reading: its tracker goes on, with history (0.4.0; it asked first before). onAdded(tile), when given,
--- runs once the tile is there.
local function addReading(board, rid, look, arg, onAdded)
  local r = ns.readings[rid]
  if not r then return end
  local tile = M.AddReading(board, rid, look, nil, arg)
  if tile then Boards.ActivateTrackers(board, true, rid) end
  Boards.Refresh(board.id, true)
  if ns.RefreshBoards then ns.RefreshBoards() end   -- (HC-67) a new tile is in the collection too
  if onAdded and tile then onAdded(tile) end
end
Boards.AddReading = addReading

--- Pick the member for a reading with a parameter (DESIGN §16.4, HC-34). By its type: a faction from the game's
--- reputation list (by group when it is long); an item from the ones looted last (or drag one from the bags onto
--- a board: Boards.DropItem); anything else from the members counted so far. "Other..." takes a typed name or id.
--- fn(arg) gets the choice.
function Boards.MemberMenu(anchor, rid, fn, current)
  local r = ns.readings[rid]
  if not (r and r.param) then return end
  local items = { { text = ns.ReadingTitle(r, nil), title = true } }
  local function pick(c)
    return { text = c.label, checked = current ~= nil and c.arg == current, func = function() fn(c.arg) end }
  end
  local kind, done = r.param.type, false
  if r.param.optional then
    -- (2026-11-24) no member: the whole total
    items[#items + 1] = { text = ns.MemberLabel(r, nil), checked = current == nil, func = function() fn(nil) end }
  end
  if kind == "skill" then
    -- (HC-71) the character's skill lines, by the skill panel's headers
    local groups, n = M.SkillChoices(rid)
    done = true
    for _, g in ipairs(groups) do
      if n <= M.FLAT_CHOICES or not g.name then
        for _, c in ipairs(g.list) do items[#items + 1] = pick(c) end
      else
        local sub = {}
        for _, c in ipairs(g.list) do sub[#sub + 1] = pick(c) end
        items[#items + 1] = { text = g.name, sub = sub }
      end
    end
    if n == 0 then items[#items + 1] = { text = L["No skill lines listed (open a collapsed header in the skill panel)"], disabled = true }
    else items[#items + 1] = { text = L["Lines under a collapsed header in the skill panel aren't listed"], disabled = true } end
  elseif kind == "faction" then
    local groups, n = M.FactionChoices(rid)
    done = n > 0                                       -- no faction API: the members counted so far, below
    for _, g in ipairs(groups) do
      if n <= M.FLAT_CHOICES or not g.name then
        for _, c in ipairs(g.list) do items[#items + 1] = pick(c) end
      else
        local sub = {}
        for _, c in ipairs(g.list) do sub[#sub + 1] = pick(c) end
        items[#items + 1] = { text = g.name, sub = sub }
      end
    end
  elseif kind == "item" then
    done = true
    local recent = M.RecentChoices(rid)
    if #recent > 0 then items[#items + 1] = { text = L["Recent:"], disabled = true } end
    for _, c in ipairs(recent) do items[#items + 1] = pick(c) end
    items[#items + 1] = { text = L["Or drag an item from your bags onto a board"], disabled = true }
  end
  if not done then
    local choices, more = M.MemberChoices(rid)
    for _, c in ipairs(choices) do items[#items + 1] = pick(c) end
    if #choices == 0 then
      items[#items + 1] = { text = L["Nothing counted yet: play a little, or type one"], disabled = true }
    elseif more then
      items[#items + 1] = { text = L["(more: type one)"], disabled = true }
    end
  end
  items[#items + 1] = { text = L["Other..."], func = function()
    local ask = kind == "item" and L["%s: which item? (its id, or its exact name)"]
      or L["%s: which one? (a name, or an id number)"]
    askText(format(ask, ns.ReadingTitle(r, nil)), "", function(s)
      local arg, why = M.ResolveArg(rid, s)
      if arg ~= nil then
        fn(arg)
      elseif why == "unknown" and kind == "item" then
        ns.Print(L["No item called \"%s\" that the game knows yet: type its id, or drag the item from your bags onto a board."], s)
      elseif why == "unknown" then
        ns.Print(L["No zone called \"%s\" among the ones counted so far: pick one from the list."], s)
      end
    end)
  end }
  ns.Menu.Show(anchor, items)
end

--- The cursor carries an item from the bags and let go of it over a board (HC-34): the item goes back to its bag
--- and becomes a tile. On a tile still waiting for its item it is set at once; otherwise a menu offers every
--- reading that takes an item ("Add: Linen Cloth looted"), and, on a tile that shows another item, to show this
--- one there. i: the tile's index, or nil (the strip, the board's edge). Returns true when there was an item.
function Boards.DropItem(anchor, board, i)
  local id = ns.wow.cursorItem()
  if not id then return false end
  ns.wow.clearCursor()
  local tile = i and board.tiles[i] or nil
  local choices = M.DropChoices(board, tile, id)
  if #choices == 0 then
    if ns.Print then ns.Print(L["No reading takes an item yet (the Farmer pack's Loot readings do)."]) end
    return true
  end
  local function act(c)
    return function()
      if c.tile then
        M.SetArg(c.tile, id, board)
        Boards.Refresh(board.id, true)
      else
        addReading(board, c.reading, nil, id)
      end
    end
  end
  if choices[1].tile and tile.arg == nil then
    act(choices[1])()
    return true
  end
  local items = { { text = ns.MemberLabel(ns.readings[M.ItemReadings()[1]], id), title = true } }
  for _, c in ipairs(choices) do
    items[#items + 1] = { text = format(c.tile and L["This tile: %s"] or L["Add: %s"], c.text), func = act(c) }
  end
  ns.Menu.Show(anchor, items)
  return true
end

local function readingItems(board, look, anchor)
  local byTracker, order, unused = {}, {}, {}
  local disp = type(look) == "table" and look.display or nil
  for _, rid in ipairs(ns.allReadingOrder) do
    local r = ns.readings[rid]
    local tid = r.tracker or "other"
    -- (0.4.0) a picker for one display lists only the readings it can draw: an odometer or a mix by its own test, a
    -- bar or a gauge only with a target of the reading's own (a typed target is set on the tile afterwards)
    local fits = not disp or (M.DisplayFits({ reading = rid }, disp)
      and (not M.NEEDS_TARGET[disp] or ns.ReadingTarget(r, nil) ~= nil or r.param ~= nil))
    if fits then
      if not byTracker[tid] then byTracker[tid] = {}; order[#order + 1] = tid end
      local list = byTracker[tid]
      if not ns.ReadingApplies(r) then
        -- (HC-28) not used by this character: last, in a submenu of their own, still addable (another character)
        unused[tid] = unused[tid] or {}
        list = unused[tid]
      end
      if ns.NeedsArg(r) then
        -- a reading with a parameter: choose the member next (a set reading starts with its default: HC-60)
        list[#list + 1] = { text = ns.ReadingTitle(r, nil), tip = r.description, func = function()
          Boards.MemberMenu(anchor, rid, function(arg) addReading(board, rid, look, arg) end)
        end }
      else
        list[#list + 1] = { text = r.title, tip = r.description, func = function() addReading(board, rid, look) end }
      end
    end
  end
  local items = {}
  for _, tid in ipairs(order) do
    local t = HC:GetTracker(tid)
    local label = t and (t.title .. (t.on and "" or ("  |cff808080" .. L["(off)"] .. "|r"))) or L["Other"]
    local sub = byTracker[tid]
    if unused[tid] then sub[#sub + 1] = { text = L["Not used by this character"], sub = unused[tid] } end
    items[#items + 1] = { text = label, sub = sub }
  end
  return items
end

function Boards.AddMenu(anchor, board)
  local items = readingItems(board, nil, anchor)
  items[#items + 1] = { text = L["Heading"], func = function()
    askText(L["Heading text"], "", function(s)
      M.AddTile(board, "label", { text = s ~= "" and s:sub(1, 40) or L["Heading"] })
      Boards.Refresh(board.id, true)
    end)
  end }
  -- HC-42 b, HC-68: "New board..." opens the New board dialog, as every way to make a board does
  items[#items + 1] = { text = L["New board..."], func = function() Boards.OpenNewBoard() end,
    tip = L["Another board: from a preset, a copy of one, or empty to fill yourself"] }
  ns.Menu.Show(anchor, items)
end

--- The reading picker alone, by tracker (the Boards tab's "+ Tile" on a board's panel).
--- The reading picker for a board. look ({ display, size, calc }): the new tile's look (the Explorer's Displays:
--- "a tile as a bar"); then only readings that display fits are listed.
function Boards.AddReadingMenu(anchor, board, look)
  local items = readingItems(board, look, anchor)
  table.insert(items, 1, { text = format(L["Add a tile to %s"], board.name), title = true })
  ns.Menu.Show(anchor, items)
end

--- "Move to": the other boards, then a new one (DESIGN §16.8). The tile keeps its settings; on the board's timer it
--- reads its new board's period.
local function moveItems(board, i)
  local sub = {}
  local function go(target)
    return function()
      local _, now = M.MoveTo(board, i, target)
      Boards.Refresh(board.id, true)
      if now then Boards.Reveal(now, now.tiles[#now.tiles]) end
    end
  end
  -- (0.5.0, the user: "Only here" is a poor phrase on the HUD) a menu opened on the HUD never says "here"
  for _, b in ipairs(M.MoveTargets(board)) do
    sub[#sub + 1] = { text = b.name .. (b.shown and "" or ("  |cff808080" .. L["(not on your HUD)"] .. "|r")), func = go(b) }
  end
  sub[#sub + 1] = { text = L["New board"], tip = L["A board of its own, with its own timer: to pause this tile alone."],
    func = go(nil) }
  return sub
end

--- (0.5.0-beta2) "Copy to board": every board (this one first), then a new one. The original stays where it is.
local function copyItems(board, i)
  local sub = {}
  local function go(target)
    return function()
      local c, now = M.CopyTo(board, i, target)
      Boards.Refresh(board.id, true)
      if now and now ~= board then Boards.Refresh(now.id, true) end
      if now and c then Boards.Reveal(now, c) end
      if ns.RefreshBoards then ns.RefreshBoards() end
    end
  end
  for _, b in ipairs(M.CopyTargets(board)) do
    local note = b == board and ("  |cff808080" .. L["(this board)"] .. "|r")
      or (b.shown and "" or ("  |cff808080" .. L["(not on your HUD)"] .. "|r"))
    sub[#sub + 1] = { text = b.name .. note, func = go(b) }
  end
  sub[#sub + 1] = { text = L["New board"], tip = L["A board of its own with the copy, named after the tile."], func = go(nil) }
  return sub
end
Boards.CopyItems = copyItems

-- The words of the tile menu's Show as, Display and Size (HC-51; the names are the user's call in HC-39(e))
local CALC_NAME = M.CALC_NAME
local CALC_TIP = { total = "Everything counted over the period.", perHour = "The total divided by your active hours in the period (AFK doesn't count).",
  change = "How much the level went up or down over the period: now against when the period began.",
  toTarget = "How long until the target at your pace over the period: what is left, divided by the rate. "
    .. "Uses the target you set, or the reading's own (the next level).",
  toTargetRecent = "The same at your pace now (the last few minutes count most).",
  recent = "Your pace now: per hour, with the last few minutes counting most (half of it is the last 5 minutes).",
  trend = "Your pace now against your average over this period: faster, slower, or on pace (within 10%)." }
local DISPLAY_NAME = { number = "Number", bar = "Bar", gauge = "Gauge", odometer = "Odometer", mix = "Mix" }
local DISPLAY_TIP = { number = "The number itself.", bar = "A bar filling toward a target.",
  gauge = "A half dial of dots filling toward a target. Shown as Trend, a pace dial: on pace at the top, faster to the right, slower to the left.",
  odometer = "Rolling digits, like a car's odometer. The total only.",
  mix = "One bar split by kind: each part's share of the total, largest first." }
local SIZE_NAME = { large = "Big", largeHalf = "Big, half width", half = "Medium, half width", line = "Line",
  lineHalf = "Line, half width" }
local SIZE_TIP = { large = "A big number, full width, with the last 10 minutes and how you usually do here.",
  largeHalf = "A big number in one of two columns.", half = "Label over number, two side by side.",
  line = "One line, full width.", lineHalf = "One line in one of two columns." }
Boards.SIZE_NAME = SIZE_NAME

--- A reading tile's settings (what it counts, its scope, calc, display, size, target, name) as menu items: the
--- board's tile menu and the Boards tab's Edit (HC-67) share them. board: the tile's board, or nil for a tile that
--- is Window only (then no Size: a size is the board's). A choice redraws the board and the Boards tab.
function Boards.TileSettingsItems(tile, board, anchor)
  local items = {}
  local function done()
    if board then Boards.Refresh(board.id, true) end
    if ns.RefreshBoards then ns.RefreshBoards() end
  end
  if tile.kind == "reading" then
    items[#items + 1] = { text = L["Counts"], sub = {
      { text = L["this character"], checked = tile.who ~= "account",
        func = function() M.SetWho(tile, nil, board); done() end },
      { text = L["the whole account"], checked = tile.who == "account",
        tip = L["Every character of this account. The board's timer counts whoever is logged in; periods need history "
          .. "on each character; amounts you own are the sum of what each last had."],
        func = function() M.SetWho(tile, "account", board); done() end },
    } }
    local rdef = ns.readings[tile.reading]
    local units = ns.ReadingUnits(rdef)
    if units then
      -- (2026-11-24) the same value in other units (Traveler's speeds): the tile switches readings, keeps the rest
      local sub = {}
      for _, u in ipairs(units) do
        sub[#sub + 1] = { text = L[u.label], checked = tile.reading == u.id, func = function()
          M.SetReading(tile, u.id, board); done()
        end }
      end
      items[#items + 1] = { text = L["Units"], sub = sub }
    end
    if rdef and rdef.param and rdef.param.multi then
      -- (HC-60) the tile's filter: the reading's presets, then a checklist of its members
      local sub, cur = {}, M.TileSet(tile)
      local inSet = {}
      for _, m in ipairs(cur or {}) do inSet[m] = true end
      for _, ps in ipairs(rdef.param.presets or {}) do
        sub[#sub + 1] = { text = ps.name, checked = ns.SameSet(ps.members, cur), func = function()
          M.SetArg(tile, ps.members, board); done()
        end }
      end
      local choices = M.SetChoices(tile.reading)
      if #choices > 0 and #sub > 0 then sub[#sub + 1] = { text = L["Or tick each:"], disabled = true } end
      for _, c in ipairs(choices) do
        sub[#sub + 1] = { text = c.label, checked = inSet[c.arg] or false, func = function()
          if not M.ToggleMember(tile, c.arg, board) then ns.Print(L["A filter keeps at least one kind."]) end
          done()
        end }
      end
      if #sub == 0 then sub[1] = { text = L["Nothing counted yet"], disabled = true } end
      items[#items + 1] = { text = format(L["Includes: %s"], ns.MemberLabel(rdef, tile.arg)), sub = sub }
    elseif rdef and rdef.param then
      items[#items + 1] = { text = format(L["Showing: %s (change)"], ns.MemberLabel(rdef, tile.arg)), func = function()
        Boards.MemberMenu(anchor, tile.reading, function(arg) M.SetArg(tile, arg, board); done() end, tile.arg)
      end }
    end
    local scopes = {}
    for _, c in ipairs(M.ScopeChoices(tile, board)) do
      local word = c.scope == "timer" and L["the board's timer"] or c.scope
      -- (HC-55) the board's own scope: picking it makes the tile follow the board
      if c.board and c.scope ~= "timer" then word = word .. "  (" .. L["the board's"] .. ")" end
      local item = { text = word .. (c.ok and "" or ("  (" .. L[c.why or "needs history"] .. ")")), checked = tile.scope == c.scope,
        func = function() M.SetScope(tile, c.scope, board); done() end, disabled = not c.ok,
        tip = (c.scope == "run" or c.scope == "fight" or c.scope == "pull") and L[SCOPE_MENU_TIP[c.scope]] or nil }
      if c.kept then
        -- (HC-87) history is on; this member's list is kept by week, not by day: nothing to turn on
        item.tip = L["A long list (every item, every route, a breakdown by zone) is kept by week, month, year and "
          .. "lifetime, not by day. Detailed history keeps it by day."]
      elseif c.history then
        local r = ns.readings[tile.reading]
        local tr = r and r.tracker and HC:GetTracker(r.tracker)
        item.onDisabled = tr and function()
          confirm(format(L["Turn on daily history for %s? History starts now; nothing before today can be filled in."],
            tr.title), function()
            HC:SetTrackerHistory(tr.id, "daily")
            M.SetScope(tile, c.scope, board)
            done()
          end)
        end or nil
      end
      scopes[#scopes + 1] = item
    end
    items[#items + 1] = { text = L["Scope"], sub = scopes }
    -- (HC-51, DESIGN §16.9) which number, drawn how, how big. Names are placeholders until HC-39(e).
    local calcs = {}
    local curCalc = M.TileCalc(tile)
    for _, c in ipairs(M.CalcChoices(tile)) do
      calcs[#calcs + 1] = { text = L[CALC_NAME[c.calc] or c.calc] .. (c.ok and "" or ("  (" .. L[c.text or "not here"] .. ")")),
        tip = L[CALC_TIP[c.calc] or ""], checked = curCalc == c.calc, disabled = not c.ok,
        func = function() M.SetCalc(tile, c.calc); done() end }
    end
    if #calcs > 1 then items[#items + 1] = { text = L["Show as"], sub = calcs } end
    local displays = {}
    local curDisplay = M.TileDisplay(tile)
    for _, d in ipairs(M.DISPLAY_ORDER) do
      displays[#displays + 1] = { text = L[DISPLAY_NAME[d]], tip = L[DISPLAY_TIP[d]], checked = curDisplay == d, func = function()
        if M.NeedsTarget(tile, d) and not M.TileTarget(tile) then
          -- no empty bars or dials (statement 17b): ask what toward; cancelling keeps the old display
          local money = ns.readings[tile.reading] and ns.readings[tile.reading].formatter == "money"
          local ask = money and L["%s toward (gold):"] or L["%s toward:"]
          askText(format(ask, L[DISPLAY_NAME[d]]), "", function(typed)
            M.SetTarget(tile, typed)
            if M.TileTarget(tile) then M.SetDisplay(tile, d) end
            done()
          end)
          return
        end
        M.SetDisplay(tile, d)
        done()
      end }
      -- (HC-63) only the displays that fit the reading (an odometer counts, a mix needs members)
      if not M.DisplayFits(tile, d) then displays[#displays] = nil end
    end
    items[#items + 1] = { text = L["Display"], sub = displays }
    local sizeList = M.SizeChoices(tile)
    if board and #sizeList > 1 then
      local sizes = {}
      local curSize = M.TileSize(tile)
      for _, s in ipairs(sizeList) do
        sizes[#sizes + 1] = { text = L[SIZE_NAME[s]], tip = L[SIZE_TIP[s]], checked = curSize == s,
          func = function() M.SetSize(tile, s); done() end }
      end
      items[#items + 1] = { text = L["Size"], sub = sizes }
    end
    if M.TrendBadgeFits(tile) then
      items[#items + 1] = { text = L["Trend badge"], checked = M.HasExtra(tile, "trend"),
        tip = L["Your pace now against this period's average: an arrow, green up or red down (with words on a Big tile)."],
        func = function() M.SetExtra(tile, "trend", not M.HasExtra(tile, "trend")); done() end }
    end
    if board then
      -- (0.5.0, B5) the value's colour: the board's, or one of nine
      local key = M.TileColorKey(tile)
      local bname = L[M.COLOR_NAME[board.valueColor or "white"] or "White"]
      local sub = { { text = format(L["The board's (%s)"], bname), checked = key == nil,
        func = function() M.SetTileColor(tile, nil); done() end } }
      for _, k in ipairs(M.COLOR_ORDER) do
        local c = M.COLORS[k]
        sub[#sub + 1] = { text = format("|cff%02x%02x%02x%s|r", floor(c[1] * 255), floor(c[2] * 255), floor(c[3] * 255),
          L[M.COLOR_NAME[k]]), checked = key == k, func = function() M.SetTileColor(tile, k); done() end }
      end
      items[#items + 1] = { text = L["Colour"], sub = sub,
        tip = L["The number's colour. Grey, green and red still mean off, up and down whatever you pick."] }
    end
    local tgt = M.TileTarget(tile)
    local tdef = ns.readings[tile.reading]
    -- (HC-96) a time to target counts down to an amount of the reading: say it as one
    local tcalc = M.TileCalc(tile)
    if ns.TO_TARGET[tcalc] then tcalc = "total" end
    items[#items + 1] = { text = tgt and format(L["Target: %s (change)"], ns.FormatReading(tdef or {}, tgt, tcalc)) or L["Set a target..."],
      tip = L["A goal for this tile. The bar and gauge displays draw the number toward it; Time to target counts down to it."], func = function()
        local money = tdef and tdef.formatter == "money"
        askText(money and L["Target in gold (empty: none)"] or L["Target (empty: none)"], "", function(s)
          M.SetTarget(tile, s)
          done()
        end)
      end }
    items[#items + 1] = { text = L["Rename"], func = function()
      askText(L["Tile name (empty: the reading's)"], tile.name or "", function(s)
        tile.name = s ~= "" and s:sub(1, 40) or nil
        done()
      end)
    end }
  end
  return items
end

function Boards.TileMenu(anchor, board, i)
  local tile = board.tiles[i]
  if not tile then return end
  local items = Boards.TileSettingsItems(tile, board, anchor)
  if tile.kind == "label" then
    items[#items + 1] = { text = L["Rename"], func = function()
      askText(L["Heading text"], tile.text or "", function(s) tile.text = s:sub(1, 40); Boards.Refresh(board.id, true) end)
    end }
  end
  -- (0.5.0-beta2, the user: "for on HUD tiles group move actions in the context menu in a Move... submenu")
  items[#items + 1] = { text = L["Move..."], sub = {
    -- (a tile moves among the tiles of its own kind: past any tile kept off the HUD, which the screen does not draw)
    { text = L["Move to top"], disabled = M.TileAtEnd(board, i, "top"),
      func = function() M.MoveTileTo(board, i, "top"); Boards.Refresh(board.id, true) end },
    { text = L["Move up"], disabled = M.TileAtEnd(board, i, "top"),
      func = function() M.MoveTile(board, i, -1); Boards.Refresh(board.id, true) end },
    { text = L["Move down"], disabled = M.TileAtEnd(board, i, "bottom"),
      func = function() M.MoveTile(board, i, 1); Boards.Refresh(board.id, true) end },
    { text = L["Move to bottom"], disabled = M.TileAtEnd(board, i, "bottom"),
      func = function() M.MoveTileTo(board, i, "bottom"); Boards.Refresh(board.id, true) end },
    { text = L["Move to"], sub = moveItems(board, i), tip = L["Another board, or a new one of its own. It keeps its settings."] },
  } }
  items[#items + 1] = { text = L["Copy to board"], sub = copyItems(board, i),
    tip = L["A copy of this tile, with its settings, on another board or this one. The original stays."] }
  -- (v8) a reading tile is taken off the HUD (it stays on this board in the Boards tab, counting) or deleted
  local reading = tile.kind == "reading"
  if reading then
    items[#items + 1] = { text = L["Take this tile off the HUD"],
      tip = L["It keeps counting. In the Hard Counters window (/hc), its switch on the Boards tab puts it back."],
      func = function()
        M.SetTileOnHud(tile, false)
        Boards.Refresh(board.id, true)
        if ns.RefreshBoards then ns.RefreshBoards() end
      end }
  end
  items[#items + 1] = { text = reading and L["Delete tile"] or L["Remove"],
    func = function()
      local function go()
        M.RemoveTile(board, i)
        Boards.Refresh(board.id, true)
        if ns.RefreshBoards then ns.RefreshBoards() end
      end
      if reading then
        confirm(format(L["Delete the tile %s? Your counts don't change."], M.TileLabel(tile, board)), go)
      else
        go()
      end
    end }
  ns.Menu.Show(anchor, items)
end

local function showItems(board)
  local s = board.show
  local function set(k, v) return function() s[k] = v; Boards.Refresh(board.id) end end
  return {
    { text = L["In combat"], sub = {
      { text = L["show"], checked = s.combat == "show", func = set("combat", "show") },
      { text = L["fade"], checked = s.combat == "fade", func = set("combat", "fade") },
      { text = L["hide"], checked = s.combat == "hide", func = set("combat", "hide") },
    } },
    { text = L["In instances"], sub = {
      { text = L["show"], checked = s.instance ~= "hide", func = set("instance", "show") },
      { text = L["hide"], checked = s.instance == "hide", func = set("instance", "hide") },
    } },
    { text = L["Only during a dungeon run"], checked = s.runOnly, func = set("runOnly", not s.runOnly) },
    { text = L["Faded until the mouse is over it"], checked = s.mouseoverFade, func = set("mouseoverFade", not s.mouseoverFade) },
  }
end

--- The board's timer: Pause / Resume / Start again, Stop, Reset, Bookmark this (empty when no tile is on it).
function Boards.AllItems(board)
  local items = {}
  local st = M.BoardState(board)
  if not st then return items end
  if st == "running" then
    items[#items + 1] = { text = L["Pause"], func = function() controlAll(board, "pause") end }
  else
    items[#items + 1] = { text = st == "paused" and L["Resume"] or L["Start again from zero"],
      func = function() controlAll(board, "start") end }
  end
  items[#items + 1] = { text = L["Stop (freeze the numbers)"], disabled = st == "stopped",
    func = function() controlAll(board, "stop") end }
  items[#items + 1] = { text = L["Reset (from zero)"], func = function() controlAll(board, "reset") end }
  local which = M.BoardSavable(board)
  items[#items + 1] = { text = which == "prev" and L["Bookmark the last period"] or L["Bookmark this"],
    disabled = not which, tip = L["Keeps the stretch this board's clock counted as a bookmark on the Timeline tab: every counter, for good. "
      .. "Needs 5 active minutes."],
    func = function() saveBoard(board) end }
  return items
end


--- The board's scope (HC-55): following tiles move with it; tiles set to another scope keep theirs. A calendar
--- scope whose tiles keep no history is greyed; clicking it offers to turn their history on.
function Boards.ScopeItems(board)
  local items = {}
  local cur = M.BoardScope(board)
  for _, c in ipairs(M.BoardScopeChoices(board)) do
    local word = c.scope == "timer" and L["the board's timer"] or L[c.scope]
    local item = { text = word .. (c.ok and "" or ("  (" .. L["needs history"] .. ")")), checked = cur == c.scope,
      tip = SCOPE_MENU_TIP[c.scope] and L[SCOPE_MENU_TIP[c.scope]] or nil, disabled = not c.ok,
      func = function() M.SetBoardScope(board, c.scope); Boards.RefreshAll(true) end }
    if not c.ok then
      local titles = {}
      for _, id in ipairs(c.trackers) do
        local tr = HC:GetTracker(id)
        titles[#titles + 1] = tr and tr.title or id
      end
      item.onDisabled = function()
        confirm(format(L["Turn on daily history for %s? History starts now; nothing before today can be filled in."],
          table.concat(titles, ", ")), function()
          for _, id in ipairs(c.trackers) do HC:SetTrackerHistory(id, "daily") end
          M.SetBoardScope(board, c.scope)
          Boards.RefreshAll(true)
        end)
      end
    end
    items[#items + 1] = item
  end
  return items
end

--- Rename a board under the naming rules (HC-68: required, at most 24 letters, unique): says why when it can't.
function Boards.Rename(board, name)
  local ok, why = M.Rename(board, name or "")
  if not ok then
    if why == "taken" then ns.Print(L["Another board is called %s: pick another name."], name)
    elseif why == "long" then ns.Print(L["A board name has at most 24 letters."]) end
    return false
  end
  Boards.Refresh(board.id, true)
  if ns.RefreshExplorer then ns.RefreshExplorer() end
  return true
end

--- Take a board off the HUD (the board's menu, the Hide tab, the strip's menu): the window's On HUD switch, kept
--- across reloads; one chat line says how it comes back (0.5.0, C2).
function Boards.TakeOff(board, quiet)
  board.shown = false
  if editIds[board.id] then editIds[board.id] = nil; Boards.SyncEscape() end
  Boards.Refresh(board.id)
  if ns.RefreshBoards then ns.RefreshBoards() end
  if not quiet and ns.Print then
    ns.Print(L["%s is off your HUD. /hc board %s or the Boards tab puts it back."], board.name, board.name:lower())
  end
end

local PCT = { 1, 0.9, 0.8, 0.7, 0.6, 0.5, 0.4, 0.3, 0.2 }
local BG_PCT = { { 0, "None" }, { 0.25, "25%" }, { 0.5, "50%" }, { 0.72, "Normal (72%)" }, { 0.85, "85%" }, { 1, "Solid" } }
local SCALES = { 0.8, 0.9, 1, 1.1, 1.25, 1.5 }

--- (0.5.0, B3 to B5) the board's look: opacity, background and its opacity, the numbers' colour, scale, reset.
function Boards.LookItems(board)
  local function redraw() Boards.Refresh(board.id, true); if ns.RefreshBoards then ns.RefreshBoards() end end
  local function near(a, b) return math.abs((a or 0) - (b or 0)) < 0.001 end
  local op = {}
  for _, p in ipairs(PCT) do
    op[#op + 1] = { text = format("%d%%", floor(p * 100 + 0.5)), checked = near(M.BoardAlpha(board), p),
      func = function() M.SetAlpha(board, p); redraw() end }
  end
  local bg, bgKey = {}, M.BgKey(board)
  for _, k in ipairs(M.BG_ORDER) do
    bg[#bg + 1] = { text = L[M.BG_NAME[k]] .. (k == "slate" and ("  " .. L["(the default)"]) or ""), checked = bgKey == k,
      func = function() M.SetBackground(board, k, nil); redraw() end }
  end
  local bga = {}
  local cur = select(4, M.BoardBg(board))
  for _, p in ipairs(BG_PCT) do
    bga[#bga + 1] = { text = L[p[2]], checked = near(cur, p[1]), func = function() M.SetBackground(board, nil, p[1]); redraw() end }
  end
  local col = {}
  for _, k in ipairs(M.COLOR_ORDER) do
    local c = M.COLORS[k]
    col[#col + 1] = { text = format("|cff%02x%02x%02x%s|r", floor(c[1] * 255), floor(c[2] * 255), floor(c[3] * 255), L[M.COLOR_NAME[k]]),
      checked = (board.valueColor or "white") == k, func = function() M.SetValueColor(board, k); redraw() end }
  end
  local sc = {}
  for _, s in ipairs(SCALES) do
    sc[#sc + 1] = { text = format("%d%%", floor(s * 100 + 0.5)), checked = near(board.scale or 1, s),
      func = function() board.scale = s; local f = frames[board.id]; if f then f.placed = nil end; redraw() end }
  end
  return {
    { text = L["Opacity"], sub = op, tip = L["The whole board. When it fades (in combat, or until the mouse is over it) it shows at half of this."] },
    { text = L["Background"], sub = bg },
    { text = L["Background opacity"], sub = bga, tip = L["None: the numbers float on their own."] },
    { text = L["Number colour"], sub = col, tip = L["Every number on the board, unless a tile has its own colour (its menu: Colour)."] },
    { text = L["Scale"], sub = sc },
    { text = L["Reset look"], func = function()
      M.ResetLook(board)
      local f = frames[board.id]
      if f then f.placed = nil end
      redraw()
    end },
  }
end

--- The board's menu items (its header, the Hide, Move and Edit tabs, the Boards tab's panels through ns.BoardMenu).
function Boards.BoardMenuItems(board)
  local items = { { text = board.name, title = true } }
  for _, item in ipairs(Boards.AllItems(board)) do items[#items + 1] = item end
  -- (HC-101 P3) a line on the timeline, now: to pick as From or To later (the board's clock doesn't change)
  items[#items + 1] = { text = L["Draw a line"],
    tip = L["Marks this moment on your timeline. A line keeps nothing by itself: pick it later on the Timeline tab "
      .. "as the start or the end of a span. The board's clock doesn't change."],
    func = function() if ns.DrawLine then ns.DrawLine() end end }
  items[#items + 1] = { text = L["Scope"], sub = Boards.ScopeItems(board) }
  for _, item in ipairs({
    { text = L["Mini mode (one line)"], checked = board.mini, func = function()
      board.mini = not board.mini
      Boards.Refresh(board.id, true)
    end },
    { text = L["Visibility"], sub = showItems(board) },
    { text = L["Look"], sub = Boards.LookItems(board) },
    { text = L["Rename"], func = function()
      askText(L["Board name"], board.name, function(s) Boards.Rename(board, s) end)
    end },
    { text = L["Take off the HUD"], tip = L["It keeps counting. The Hard Counters window (/hc) puts it back."],
      func = function() Boards.TakeOff(board, true) end },
    { text = L["Delete this board"], danger = true, func = function()
      confirm(format(L["Delete the board %s and its tiles? Your counts don't change."], board.name), function()
        M.Delete(board.id)
        Boards.RefreshAll()
      end)
    end },
  }) do items[#items + 1] = item end
  return items
end

function Boards.BoardMenu(anchor, board)
  ns.Menu.Show(anchor, Boards.BoardMenuItems(board))
end

function Boards.StripMenu(anchor, board)
  local items = Boards.AllItems(board)
  items[#items + 1] = { text = L["Full board"], func = function() board.mini = false; Boards.Refresh(board.id, true) end }
  items[#items + 1] = { text = L["Edit this board"], func = function() Boards.EditBoard(board.id, true) end }
  items[#items + 1] = { text = L["Look"], sub = Boards.LookItems(board) }
  items[#items + 1] = { text = L["Take off the HUD"], func = function() Boards.TakeOff(board) end }
  ns.Menu.Show(anchor, items)
end

--- A new board from a preset, or an empty one (presetKey nil), which opens in edit mode: it has nothing to show
--- until the player adds to it.
function Boards.NewBoard(presetKey)
  local b = presetKey and M.Create(presetKey, { shown = true }) or M.Create(nil, { name = L["Board"], shown = true })
  if not presetKey and b then editIds[b.id] = true; Boards.SyncEscape() end
  Boards.RefreshAll(true)
  return b
end

--- The presets, then "Empty board" (the + menu's and the launcher's "New board" submenu).
function Boards.NewBoardItems()
  local items = {}
  -- (HC-57, 2026-11-24) grouped as in the New board dialog: a submenu per group, Hard Counters' presets only
  for _, g in ipairs(M.PresetGroups()) do
    local sub = {}
    for _, key in ipairs(g.keys) do
      local p = M.PRESETS[key]
      if p then sub[#sub + 1] = { text = p.name, tip = p.tip and L[p.tip] or nil, func = function() Boards.NewBoard(key) end } end
    end
    if #sub > 0 then items[#items + 1] = { text = L[g.title], sub = sub } end
  end
  items[#items + 1] = { text = L["Empty board"], tip = L["Opens for editing: add numbers with its [+]"],
    func = function() Boards.NewBoard(nil) end }
  return items
end

function Boards.NewBoardMenu(anchor) ns.Menu.Show(anchor, Boards.NewBoardItems()) end

--- The New board dialog (HC-68): every way to make a board opens it. opts as BoardDialog.Open.
function Boards.OpenNewBoard(opts)
  if ns.BoardDialog then return ns.BoardDialog.Open(opts) end
  return Boards.NewBoard(opts and opts.preset)
end

--- A board the dialog just made. On the HUD (the dialog's choice): on screen at once with one flash, an empty one
--- in edit mode. Else (v8, the default) it is in the Hard Counters window only, and the chat line says so.
function Boards.Created(b, empty)
  if empty and b.shown then editIds[b.id] = true; Boards.SyncEscape() end
  Boards.ActivateTrackers(b, true)                       -- (0.4.0) its tiles' trackers count, with history
  Boards.RefreshAll(true)
  if b.shown then Boards.Flash(b.id) end
  if ns.Print then
    -- (2026-12-04) on the HUD it is in sight, with a flash: a first-time hint only
    if b.shown then
      if ns.Hint then ns.Hint("boardMade", L["Board %s made, on your HUD: /hc board %s takes it off or puts it back."], b.name, b.name:lower()) end
    else ns.Print(L["Board %s made, in the Boards tab only. Its On HUD switch there, or /hc board %s, puts it on screen."], b.name, b.name:lower()) end
  end
  if ns.RefreshBoards then ns.RefreshBoards() end
  if ns.RefreshExplorer then ns.RefreshExplorer() end
end

--- The launcher's right-click (minimap button, AddOns menu, a bar's feed; HC-42 b, HC-68 lined up with the Boards
--- tab, DESIGN §17.6; 0.4.0: the Overview and Explorer tabs too): New board..., the tabs, edit, options.
function Boards.LauncherItems()
  local items = { { text = L["New board..."], func = function() Boards.OpenNewBoard() end },
    { text = L["Boards tab"], func = function() if ns.ShowBoards then ns.ShowBoards(true) end end },
    { text = L["Explorer tab"], func = function() if ns.ShowExplorer then ns.ShowExplorer(true) end end },
    { text = L["Overview tab"], func = function() if ns.ShowOverview then ns.ShowOverview(true) end end } }
  if anyEditing() then
    items[#items + 1] = { text = L["Stop editing boards"], func = function() Boards.SetEditing(false) end }
  else
    items[#items + 1] = { text = L["Edit every board"], func = function() Boards.SetEditing(true) end }
  end
  -- (HC-101 P3) the timeline from the bar feed and the minimap button
  items[#items + 1] = { text = L["Draw a line"],
    tip = L["Marks this moment on your timeline. A line keeps nothing by itself: pick it later on the Timeline tab "
      .. "as the start or the end of a span."],
    func = function() if ns.DrawLine then ns.DrawLine() end end }
  items[#items + 1] = { text = L["Timeline tab"], func = function() if ns.ShowTimeline then ns.ShowTimeline(true) end end }
  items[#items + 1] = { text = L["Options"], func = function() if ns.OpenOptions then ns.OpenOptions() end end }
  return items
end

---------------------------------------------------------------------------
-- Showing boards (commands, launcher)
---------------------------------------------------------------------------

local function findBoard(key)
  local list = M.Store().list
  local n = tonumber(key)
  if n then return list[n] end
  key = (key or ""):lower()
  for _, b in ipairs(list) do if b.name:lower() == key or (b.preset or "") == key then return b end end
  return nil
end

--- Show or hide a board by preset key, creating it from the preset if the player has none.
function Boards.TogglePreset(key, show)
  local b = findBoard(key)
  if not b then
    b = M.Create(key, { shown = true })
    if key == "run" then M.Store().runBoard = true end
    show = true
  end
  if show == nil then show = not b.shown end
  b.shown = show and true or false
  Boards.Refresh(b.id, true)
  return b
end

--- All boards on or off (the launcher's shift-click).
function Boards.ToggleAll()
  local list = M.Store().list
  local any = false
  for _, b in ipairs(list) do if b.shown then any = true end end
  for _, b in ipairs(list) do b.shown = not any end
  if #list == 0 then Boards.TogglePreset("pocket", true) end
  Boards.RefreshAll(true)
end
ns.ToggleBoards = Boards.ToggleAll

ns.AddSlash("board", function(rest)
  local cmd, arg = (rest or ""):match("^(%S*)%s*(.*)$")
  local list = M.Store().list
  if cmd == "" then
    for i, b in ipairs(list) do
      ns.Print("%d. %s%s%s", i, b.name, " (" .. (b.shown and L["On HUD"] or L["Only here"]) .. ")", b.mini and (" (" .. L["mini"] .. ")") or "")
    end
    ns.Print(L["/hc board <name or n> (on or off the HUD) | new [name or farming|apprentice|journeyman|leveling] | mini <n> | reset"])
  elseif cmd == "new" then
    -- (HC-68) no name: the dialog; a preset's key: that preset; a name: an empty board of that name (unique)
    if arg == "" then Boards.OpenNewBoard(); return end
    local key = M.PRESETS[arg] and arg or nil
    -- (2026-12-19) a preset's name too: the Guide says "farming", the key is "run"
    if not key then
      for _, k in ipairs(M.PRESET_ORDER) do
        if M.PRESETS[k].name:lower() == arg:lower() then key = k; break end
      end
    end
    if not key then
      local ok, why = M.CheckName(arg)
      if not ok then
        ns.Print(why == "taken" and L["Another board is called %s: pick another name."] or L["A board name has at most 24 letters."], arg)
        return
      end
    end
    local b = M.Create(key, { name = (not key) and arg or nil })
    Boards.Created(b, not key)
  elseif cmd == "mini" then
    local b = findBoard(arg ~= "" and arg or "1")
    if b then b.mini = not b.mini; Boards.Refresh(b.id, true) end
  elseif cmd == "reset" then
    confirm(L["Delete every board of this character and start again?"], function()
      local B = M.Store()
      while B.list[1] do M.Delete(B.list[1].id, true) end   -- their windows and their tiles go with them
      B.list, B.seeded, B.runBoard, B.lastEdited = {}, nil, nil, nil   -- lastEdited: an old field (HC-36)
      M.Seed()
      Boards.RefreshAll(true)
    end)
  else
    local b = findBoard(cmd)
    if b then
      b.shown = not b.shown
      Boards.Refresh(b.id, true)
      if ns.RefreshBoards then ns.RefreshBoards() end
      ns.Print(b.shown and L["%s: on your HUD."] or L["%s: off the HUD (it stays in the Boards tab)."], b.name)
    else ns.Print(L["no such board: %s"], cmd) end
  end
end, L["list boards, put one on or off the HUD, add one from a preset"])

ns.AddSlash("edit", function() Boards.SetEditing(not anyEditing()) end, L["edit every board (Escape or Done to leave)"])
-- the commands of the panels boards replace (§6.4)
ns.AddSlash("panel", function(rest)
  local arg = (rest or ""):lower():match("^%s*(%S*)")
  local b = Boards.TogglePreset("run", (arg == "compact" or arg == "full") and true or nil)
  if arg == "compact" or arg == "full" then b.mini = arg == "compact"; Boards.Refresh(b.id, true) end
end, L["show or hide the Farming board (compact | full: its mini mode)"])
-- (2026-12-19) the pocket you have (Apprentice's, Journeyman's, or the Pocket of before), else the one for your level
ns.AddSlash("live", function()
  for _, k in ipairs({ "apprentice", "journeyman", "pocket" }) do
    if findBoard(k) then Boards.TogglePreset(k); return end
  end
  Boards.TogglePreset(M.PocketKey())
end, L["show or hide your pocket board"])
function ns.ShowRunPanel(show) Boards.TogglePreset("run", show) end
function HC:ToggleRunPanel() Boards.TogglePreset("run") end

---------------------------------------------------------------------------
-- Events: login, runs, combat, zones, readings, profiles
---------------------------------------------------------------------------

local function updateState()
  state.combat = ns.wow.inCombat()
  local kind = ns.wow.instanceType()
  state.instance = kind ~= nil and kind ~= "none"
end

ns.On("PLAYER_ENTERING_WORLD", function()
  if not ns.ready then return end
  M.Seed()
  updateState()
  -- (0.4.0) a tile on a board means its tracker counts: one the player never switched gets switched on (packs are
  -- loaded by now); a tracker the player switched off stays off
  for _, b in ipairs(M.Store().list) do Boards.ActivateTrackers(b, false) end
  Boards.RefreshAll(true)
end, "Boards")
ns.On("PLAYER_REGEN_DISABLED", function()
  state.combat = true
  if ns.Synopsis and ns.Synopsis.IsShown("tip") then ns.Synopsis.Hide() end   -- (G3) a fight starts: the tooltip goes
  Boards.SyncEscape()          -- edit mode stays through the fight; Escape, a stun or a death can't end it
  Boards.RefreshAll()
end, "Boards")
ns.On("PLAYER_REGEN_ENABLED", function()
  state.combat = false
  Boards.SyncEscape()          -- the fight is over: Escape leaves edit mode again
  Boards.RefreshAll()
end, "Boards")

local owner = {}
-- (HC-101 P4) a new bookmark may move "vs your average here"; a door line starts or ends the dungeon run
HC.RegisterCallback(owner, "HC_BOOKMARK_ADDED", function() compareCache = {}; Boards.RefreshAll() end)
HC.RegisterCallback(owner, "HC_BOOKMARK_DELETED", function() compareCache = {}; Boards.RefreshAll() end)
HC.RegisterCallback(owner, "HC_MARK", function(_, kind)
  if kind == "enter" or kind == "leave" then Boards.RefreshAll() end
end)
HC.RegisterCallback(owner, "HC_ZONE_CHANGED", function() compareCache = {}; updateState(); Boards.RefreshAll() end)
HC.RegisterCallback(owner, "HC_TRACKERS_CHANGED", function() Boards.RefreshAll() end)

-- packs register readings after Hard Counters drew its boards (the run panel's "install a pack" lesson)
local previousReadings = ns.OnReadingsChanged
function ns.OnReadingsChanged()
  if previousReadings then previousReadings() end
  if ns.ready and ns.charSettings and ns.charSettings.boards then
    M.FoldAliases()          -- a pack's alias (HC-51): its saved tiles read the target with the alias's calc
    Boards.RefreshAll(true)
  end
end

-- a profile switch replaces ns.settings (boards are the character's, HC-74: only your presets and options change)
local previous = ns.OnSettingsChanged
function ns.OnSettingsChanged()
  if previous then previous() end
  if not ns.ready then return end
  for _, f in pairs(frames) do f:Hide(); if f.fly then f.fly:Hide() end; Boards.Tick(f, nil); f.placed = nil end
  M.Seed()
  Boards.RefreshAll(true)
end

-- BlizzMove (Ctrl+wheel) scales are kept
ns.On("PLAYER_LOGOUT", function()
  if not ns.charSettings or type(ns.charSettings.boards) ~= "table" then return end
  for id, f in pairs(frames) do
    local b = M.Get(id)
    if b and f.GetScale then b.scale = f:GetScale() end
  end
end, "Boards")

---------------------------------------------------------------------------
-- Options
---------------------------------------------------------------------------

ns.AddOptions("boards", function()
  local args = {
    intro = { type = "description", order = 0, fontSize = "medium",
      name = L["Boards are your on-screen numbers. Hover a board: Edit and Hide above its right corner, Move above "
        .. "its left corner; /hc edit edits every board. Alt+click a number: how it is made."] },
    moveKey = { type = "select", order = 0.5, name = L["Move a locked board with"],
      desc = L["Hold this key with the cursor over a board on your HUD, then drag the board. Boards stay click-through the rest of the time."],
      values = { SHIFT = L["Shift + drag"], CTRL = L["Ctrl + drag"], ALT = L["Alt + drag"], NONE = L["Off (the Move tab and edit mode only)"] },
      get = function() return Boards.MoveKey() end,
      set = function(_, v) ns.settings.boardMoveKey = v end },
    infoKey = { type = "select", order = 0.6, name = L["Explain a number with"],
      desc = L["Hold this key and click a number on a board on your HUD: a tooltip says how it is made. Any other "
        .. "click closes it. With the key held, a right-click opens the tile's menu."],
      values = { ALT = L["Alt + click"], SHIFT = L["Shift + click"], CTRL = L["Ctrl + click"], NONE = L["Off"] },
      get = function() return Boards.InfoKey() end,
      set = function(_, v) ns.settings.boardInfoKey = v end },
    icons = { type = "toggle", order = 0.7, width = "full", name = L["Board buttons as icons"],
      desc = L["Pause, Resume and Reset on a board show as icons; off, as words. The tooltip names the action either way."],
      get = function() return Boards.ButtonIcons() end,
      set = function(_, v)
        if v then ns.settings.boardButtonIcons = nil else ns.settings.boardButtonIcons = false end
        Boards.RefreshAll(true)
      end },
    edit = { type = "execute", order = 1, name = L["Edit every board"], func = function() Boards.SetEditing(true) end },
    -- HC-68 (DESIGN §17.6): New board opens the dialog; each board's show and mini switches moved to the Boards tab
    new = { type = "execute", order = 2, name = L["New board..."],
      desc = L["Another board: from a preset, a copy of one, or empty to fill yourself"],
      func = function() Boards.OpenNewBoard() end },
    tab = { type = "execute", order = 3, name = L["Open Boards tab"],
      desc = L["Your boards and their tiles: put them on or off your HUD, add tiles, pause or reset their clocks."],
      func = function() if ns.ShowBoards then ns.ShowBoards(true) end end },
  }
  return { type = "group", name = L["Boards"], inline = true, args = args }
end)

-- An item on the cursor: boards take the drop without edit mode (HC-34), and go click-through again when the
-- cursor is empty. (CURSOR_CHANGED fires on Forever: probed 2026-11-18. If it ever doesn't, edit mode still makes
-- tiles take the drop.)
ns.On("CURSOR_CHANGED", function()
  local now = ns.wow.cursorItem() ~= nil
  if now == holding then return end
  holding = now
  for _, f in pairs(frames) do setMouse(f) end
end, "Boards")

-- Values redraw when they change (DESIGN 16.6, HC-33): a write marks ns.dirty (Registry.lua, and the refresh
-- events of computed readings); the next frame redraws the boards, at most four times a second. Tickers stay for
-- rates and clocks, which move without a write.
local DIRTY_GAP = 0.25
local sinceDraw = DIRTY_GAP

--- One frame passed. Returns true when it redrew.
function Boards.OnFrame(elapsed)
  sinceDraw = sinceDraw + (elapsed or 0)
  if not ns.dirty or sinceDraw < DIRTY_GAP then return false end
  ns.dirty = false
  sinceDraw = 0
  for id in pairs(frames) do
    local ok, err = pcall(Boards.Refresh, id)
    if not ok then ns.Error(err) end
  end
  return true
end

local hoverBroken = false
local watcher = CreateFrame("Frame")
watcher:SetScript("OnUpdate", function(_, elapsed)
  Boards.OnFrame(elapsed)
  if hoverBroken then return end
  local ok, err = pcall(Boards.Hover, elapsed)   -- the edit handles (HC-42): ten times a second
  if not ok then hoverBroken = true; ns.Error(err) end   -- once, not every frame; edit mode stays on /hc edit
end)
