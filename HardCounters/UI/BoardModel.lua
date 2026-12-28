-- Boards, the model (TRACKERS_AND_BOARDS §6, HC-18): data and decisions only, no frames (UI/Boards.lua draws).
-- A board is a vertical stack of tiles the player builds; it replaces the run panel and the live number.
--
--   charSettings.boards = { list = { <board>, ... }, nextId = n, seeded = true, runBoard = true, v = 9,
--                       tiles = { [tileId] = <reading tile> }, tileOrder = { tileId, ... }, nextTile = n }
-- Since v6 (HC-67, DESIGN §17.4) every reading tile lives in the collection (`tiles`) with an `id` (v7, HC-73: the
-- Overview tab groups tiles by their board, so they carry no section any more); a board's `tiles` list holds
-- placements, { ref = tileId, size = ... } (order and size
-- are the board's), plus its label rows as before. At run time a placement reads and writes through to its
-- tile (see "The tile collection" below), so everything here reads `tile.scope` as it always did.
--   board = { id, name, preset, shown, mini, pos, scale, width, wid = n (its window, HC-41),
--             fold = nil | "name" (0.7.4: with `mini`, the minified view: the board's name alone; M.BoardView),
--             scope = nil (the board's timer, `timer`) | "run" (the dungeon run, HC-101 P4) | "session" | "today" | ...
--             (HC-55), held = true (its timer paused because the board left it),
--             show = { combat = "show"|"fade"|"hide", instance = "show"|"hide", runOnly = bool, mouseoverFade = bool },
--             tiles = { { kind = "reading", reading = id, scope = "timer", follow = true, display = "number",
--                         size = "large", extras = { sparkline = true, vsUsual = true } }, ... } }
--
-- A scope for the board (DESIGN §16.8, HC-55): a tile with `follow` takes the board's scope and moves with it; one
-- without keeps its own. `tile.scope` is always the scope the tile reads (a following tile's is kept in step), so
-- everything that reads a tile's scope reads it as before.
--
-- (HC-91, v9) The board's own window is the scope `timer` ("run" until then); `run` is the dungeon run (HC-101 P4: a
-- span of the timeline from an instance's door; the character's open run until then), on a tile and on a board
-- alike: a board on the run shows each dungeon run as it goes, then the last one.
--
-- Tile kinds: reading, label (v10, HC-101 P4: the splits row went with runs). The control row (state, name, clock,
-- Pause, Reset) is no tile since HC-41: it is drawn by itself on a full board with a tile on the board's timer.
-- A reading tile (DESIGN §16.9, HC-51) is reading × scope × who × calc × display × size, plus target, name, extras:
--   calc     which number: "total", "perHour" (nil: the reading's default; Core/Readings.lua)
--   display  drawn as: "number", "bar" (toward a target: the reading's own or the tile's; HC-33), "gauge" (a half
--            dial of dots toward the same target; HC-33). Without a target a bar or gauge draws as a line number.
--   size     how much room: "large" (the big number), "half" (pairs up in two columns), "line" (full width, one line)
--   extras   on a large number: sparkline (the counter's last 10 minutes), vsUsual ("+18% vs your average here")
-- HC-51 draws today's footprints only: bars and gauges are lines.
local ADDON, ns = ...

local HC, U = ns.HC, ns.U
local type, ipairs, pairs, tostring = type, ipairs, pairs, tostring
local format, floor, abs = string.format, math.floor, math.abs

local M = {}
ns.BoardModel = M

--- The calcs' words (Show as), one table for the tile menu, the Explorer and the Guide's lists (HC-96 added Change).
M.CALC_NAME = { total = "Total", change = "Change", perHour = "Per hour", recent = "Recent", trend = "Trend",
  toTarget = "Time to target", toTargetRecent = "Time to target, pace now" }
--- Displays, in menu order, with the sizes each draws and the calcs it accepts (DESIGN §16.9's table).
M.DISPLAY_ORDER = { "number", "bar", "gauge", "odometer", "mix" }
-- (HC-63) odometer: rolling digit wheels for a total, for counts and distances; mix: one bar split into a part per
-- member of the reading's small enum dimension (the tile's set when it has one), with each part's share
local ODO_FORMATTERS = { number = true, distance = true }
local function smallEnum(r)
  if not (r and r.param and r.param.type == "enum") then return false end
  local c = r.counter and ns.counters[r.counter]
  for _, d in ipairs(c and c.bigDims or {}) do if d == r.param.dim then return false end end
  return true
end
-- (HC-95) each display's own declaration, read by the engine's rules (Core/Rules.lua R9 to R14): `calcs` it takes,
-- `sizes` it draws, `needsTarget`, `fits(reading)`, `values` (value kinds: a member value, HC-89, only on a number),
-- `secretSafe` (may be handed the game's secret value as is, CS-9). HC-94 makes these registered displays.
M.DISPLAYS = {
  number = { sizes = { "large", "largeHalf", "half", "line", "lineHalf" },
    calcs = { total = true, change = true, perHour = true, recent = true, trend = true, toTarget = true, toTargetRecent = true },
    values = { number = true, member = true }, secretSafe = true },
  -- (HC-95) the bar takes recent, as the gauge does (R9's debt)
  bar = { sizes = { "line" }, calcs = { total = true, perHour = true, recent = true }, needsTarget = true },
  -- (HC-96) the gauge takes trend as a pace dial: centred on "on pace", no target (`targetFree`: the calcs it draws
  -- without one)
  gauge = { sizes = { "line" }, calcs = { total = true, perHour = true, recent = true, trend = true }, needsTarget = true,
    targetFree = { trend = true } },
  odometer = { sizes = { "line" }, calcs = { total = true },
    fits = function(r) return r ~= nil and ODO_FORMATTERS[r.formatter or "number"] == true end },
  mix = { sizes = { "line" }, calcs = { total = true }, fits = smallEnum },
}
ns.displaySpecs = M.DISPLAYS

--- Can the tile's reading be drawn with this display? (HC-63: an odometer counts, a mix needs members; HC-89: a member
--- value is drawn as a number only.) The engine's rules R12 and R13 (Core/Rules.lua), from the display's declaration.
local fitQ = {}
function M.DisplayFits(tile, display)
  if not M.DISPLAYS[display] then return false end
  local r = ns.readings[tile.reading]
  if not r then return not M.DISPLAYS[display].fits end
  fitQ.reading, fitQ.display = r, display
  local ok = ns.Fits(fitQ, "display")
  fitQ.reading = nil
  return ok and true or false
end

--- (HC-95, R14) May the tile be handed the game's secret value as is (CS-9)? A display that says it is safe, showing
--- this character's value now.
local secretQ = { secret = true }
function M.SecretSafe(tile)
  local r = tile.kind == "reading" and ns.readings[tile.reading]
  if not r then return false end
  local q = secretQ
  q.reading, q.display, q.scope, q.who = r, M.TileDisplay(tile), tile.scope, tile.who
  local ok = ns.Fits(q, "secret")
  q.reading = nil
  return ok and true or false
end
-- (0.5.0, the user: "Big half-width" and "Line half-width") five sizes: large (Big), largeHalf (Big, half width),
-- half (Medium, half width), line (Line), lineHalf (Line, half width). The two new ones draw numbers only.
M.SIZE_ORDER = { "large", "largeHalf", "half", "line", "lineHalf" }
M.SIZES = { large = true, largeHalf = true, half = true, line = true, lineHalf = true }
--- sparkline: the last minutes; vsUsual: "+18% vs your average here" (past runs in this zone); trend (HC-53): a badge,
--- your pace now against this period's average (on a per hour or recent tile)
M.EXTRAS = { sparkline = true, vsUsual = true, trend = true }
--- Displays drawn toward a target: choosing one for a tile without a target asks for one first (HC-33, statement 17b).
M.NEEDS_TARGET = { bar = true, gauge = true }

--- Does the tile, drawn with this display (its own when nil), need a target? A bar or a gauge does, except for the
--- calcs the display draws without one (HC-96: a gauge of trend is a pace dial). calc: the tile's when nil.
function M.NeedsTarget(tile, display, calc)
  display = display or M.TileDisplay(tile)
  if not M.NEEDS_TARGET[display] then return false end
  local free = M.DISPLAYS[display] and M.DISPLAYS[display].targetFree
  return not (free and free[calc or M.TileCalc(tile)])
end
--- The tile look before HC-51 (`style`), as display, size and extras. Packs' presets may still say `style`.
M.STYLE_MAP = {
  hero = { display = "number", size = "large", extras = { sparkline = true, vsUsual = true } },
  grid = { display = "number", size = "half" },
  row = { display = "number", size = "line" },
  bar = { display = "bar", size = "line" },
  gauge = { display = "gauge", size = "line" },
}
M.KINDS = { reading = true, label = true }
local optsBuf = {}          -- HC:Reading's options, reused (M.TileValue runs at every redraw)
M.WIDTH = 260
M.MIN_WIDTH, M.MAX_WIDTH = 160, 600

--- (0.7.4) v as a number safe to compare and add, else nil: nothing, another type, not a number, without end, or one of
--- the game's secret values (asked first: comparing one is an error).
local function plainNumber(v)
  if ns.wow and ns.wow.isSecret and ns.wow.isSecret(v) then return nil end
  if type(v) ~= "number" or v ~= v or abs(v) == math.huge then return nil end
  return v
end

---------------------------------------------------------------------------
-- The tile collection (DESIGN §17.4, HC-67). Every reading tile lives in charSettings.boards.tiles; a board holds
-- placements, { ref = <tile id>, size = <size> }. The user's rule (2026-11-23): "all of the tiles will be present
-- there and some of them will also be in the HUD": a tile is shared, never copied (copies drift apart), so edited
-- anywhere it shows the same on its board. A tile is on one board at most ("On HUD: <board>"); on none it is
-- "Window only". A placement reads every field but `size` from its tile and writes them there (a metatable, attached
-- at load and never saved). Labels are layout, not numbers: they stay on their board as before.
---------------------------------------------------------------------------

local PLACEMENT = {}
local function liveTile(p)
  local B = ns.charSettings and ns.charSettings.boards
  local tiles = type(B) == "table" and B.tiles
  return type(tiles) == "table" and tiles[rawget(p, "ref")] or nil
end
PLACEMENT.__index = function(p, k)
  local t = liveTile(p)
  if t then return t[k] end
  return nil
end
-- what belongs to the placement, not the tile: its size, its number's colour (0.5.0), its name's (0.7.4) and whether it
-- is off the HUD
local PLACED = { size = true, ref = true, off = true, color = true, labelColor = true }
PLACEMENT.__newindex = function(p, k, v)
  if PLACED[k] then rawset(p, k, v); return end
  local t = liveTile(p)
  if t then t[k] = v else rawset(p, k, v) end
end

--- Is t a board's placement of a collection tile?
function M.IsPlacement(t) return getmetatable(t) == PLACEMENT end

--- The collection tile behind a placement, or t itself (a collection tile, a label).
function M.TileOf(t)
  if getmetatable(t) == PLACEMENT then return liveTile(t) end
  return t
end

local function placement(id, size, off)
  return setmetatable({ ref = id, size = size, off = off and true or nil }, PLACEMENT)
end

--- Put a reading tile into the collection (its size and whether it is kept off the HUD stay with the board:
--- returned as its placement).
local function adopt(B, raw)
  B.nextTile = (B.nextTile or 0) + 1
  local id = "t" .. B.nextTile
  local size, off, color, labelColor = raw.size, raw.off, raw.color, raw.labelColor
  raw.size, raw.off, raw.color, raw.labelColor, raw.id = nil, nil, nil, nil, id
  B.tiles[id] = raw
  B.tileOrder[#B.tileOrder + 1] = id
  local p = placement(id, size, off)
  if color ~= nil then rawset(p, "color", color) end     -- (0.5.0) the colour is the placement's, like the size
  if labelColor ~= nil then rawset(p, "labelColor", labelColor) end     -- (0.7.4) and so is its name's
  return p
end

--- (v8) Is this tile drawn on its board's HUD frame? A placement with `off` stays on its board in the Overview
--- tab only ("Only here"), whether or not the board itself is on the HUD. Labels are always drawn.
-- (HC-103) a tile of a dormant reading is kept in the saved boards but never drawn, listed or read out; so is one of
-- an experimental reading the player hasn't turned on (Registry.lua): it comes back when they do
local function dormantTile(t)
  return type(t) == "table" and t.kind == "reading" and ns.IsOffReading(t.reading) or false
end
M.TileDormant = dormantTile
--- Not on the HUD: the player kept it "Only here" (off), or its reading is dormant.
local function offHud(t) return rawget(t, "off") or dormantTile(t) end
function M.TileOnHud(t) return not (type(t) == "table" and offHud(t)) end

--- Put a board's tile on its HUD frame or keep it off (it stays on the board, counting, in the Overview tab).
function M.SetTileOnHud(t, on)
  if type(t) ~= "table" or getmetatable(t) ~= PLACEMENT then return false end
  rawset(t, "off", (not on) and true or nil)
  return true
end

--- What a board's HUD frame is laid out from: changes when a tile is added, removed or put on or off the HUD.
function M.LayoutKey(board)
  local n = 0
  for _, t in ipairs(board.tiles) do if offHud(t) then n = n + 1 end end
  return #board.tiles * 1000 + n
end

--- Every board's reading tiles in the collection, every saved placement live again (a /reload drops the
--- metatables), placements of deleted tiles gone. Runs at each Store(): a pass over the tiles, cheap.
local function normalize(B)
  if type(B.tiles) ~= "table" then B.tiles = {} end
  if type(B.tileOrder) ~= "table" then B.tileOrder = {} end
  for _, b in ipairs(B.list) do
    if type(b) == "table" and type(b.tiles) == "table" then
      local i = 1
      while i <= #b.tiles do
        local t = b.tiles[i]
        local ref = type(t) == "table" and rawget(t, "ref") or nil
        if type(t) ~= "table" or (ref ~= nil and B.tiles[ref] == nil) then
          table.remove(b.tiles, i)                    -- its tile was deleted
        else
          if ref ~= nil then
            if getmetatable(t) ~= PLACEMENT then setmetatable(t, PLACEMENT) end
          elseif t.kind == "reading" then
            b.tiles[i] = adopt(B, t)
          end
          i = i + 1
        end
      end
    end
  end
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------

-- Each character has its own boards (HC-74, the user 2026-11-24): `boards` lives in the character's settings
-- (AceDB's char namespace, ns.charSettings), no longer in the profile every character shared. 0.2's shared boards stay
-- in the profile, read only: a character that ran Hard Counters before (ns.knownCharacter) gets a copy of them at its
-- first load on this build, timers and all; a new character gets the Leveling board (M.Seed) and can copy any other
-- character's board, or those shared ones, from the New board dialog.

--- The shared boards of 0.2 (the profile's), or nil.
function M.SharedBoards()
  local legacy = ns.settings and ns.settings.boards
  if type(legacy) == "table" and type(legacy.list) == "table" then return legacy end
  return nil
end

local function firstStore()
  local legacy = M.SharedBoards()
  if legacy and ns.knownCharacter then
    local c = U.deepcopy(legacy)       -- (no metatables: placements are plain { ref, size } again)
    c.presets = nil                    -- your presets stay the account's (M.UserPresets)
    c.fromShared = true
    return c
  end
  return {}
end

function M.Store()
  if type(ns.charSettings) ~= "table" then ns.charSettings = {} end
  local s = ns.charSettings
  if type(s.boards) ~= "table" then s.boards = firstStore() end
  local B = s.boards
  if type(B.list) ~= "table" then B.list = {} end
  B.nextId = B.nextId or 1
  if (B.v or 1) < 2 then
    -- HC-41, per profile at its first use: tiles own no window any more (tile.wid goes; Migrations.lua drops the
    -- windows themselves) and the control row draws itself (tiles of kind "run" go). Every board starts its
    -- window from zero (user, 2026-11-18).
    for _, b in ipairs(B.list) do
      if type(b) == "table" and type(b.tiles) == "table" then
        for i = #b.tiles, 1, -1 do
          local t = b.tiles[i]
          if type(t) ~= "table" or t.kind == "run" then table.remove(b.tiles, i) else t.wid = nil end
        end
      end
    end
    B.v = 2
  end
  if B.v < 3 then
    -- HC-51 (DESIGN §16.9), per profile at its first use: `style` splits into display, size and extras, and tiles on
    -- the per-hour twins read their reading with the perHour calc. Values don't change.
    for _, b in ipairs(B.list) do
      if type(b) == "table" and type(b.tiles) == "table" then
        for _, t in ipairs(b.tiles) do
          if type(t) == "table" and t.kind == "reading" then M.ApplyStyle(t, t.style); M.FoldAlias(t) end
        end
      end
    end
    B.v = 3
  end
  if B.v < 4 then
    -- HC-49 (user, 2026-11-19): the "login" scope is "session" in the code too, with no alias
    for _, b in ipairs(B.list) do
      if type(b) == "table" and type(b.tiles) == "table" then
        for _, t in ipairs(b.tiles) do
          if type(t) == "table" and t.scope == "login" then t.scope = "session" end
        end
      end
    end
    B.v = 4
  end
  if B.v < 5 then
    -- HC-55 (user, 2026-11-20): boards have a scope, the board's timer for every board saved before; tiles on the
    -- board's timer follow the board, tiles on another scope keep theirs. Values don't change.
    for _, b in ipairs(B.list) do
      if type(b) == "table" and type(b.tiles) == "table" then
        for _, t in ipairs(b.tiles) do
          if type(t) == "table" and t.kind == "reading" and t.scope == "run" then t.follow = true end
        end
      end
    end
    B.v = 5
  end
  -- v6 (HC-67, user 2026-11-23): every board's reading tiles move into the collection, in board order; the board
  -- keeps placements (order and size). Settings only, no storage change; the values and the look don't change.
  -- normalize() does it, and keeps doing it for tiles added the old way.
  normalize(B)
  if B.v < 6 then B.v = 6 end
  if B.v < 7 then
    -- HC-73 (user, 2026-11-23): the Overview tab groups tiles by their board, Window only last; the free sections
    -- of v6 (a name on each tile, the list of names) go. Nothing on screen changes but the Overview tab.
    for _, t in pairs(B.tiles) do if type(t) == "table" then t.section = nil end end
    B.sections = nil
    B.v = 7
  end
  if B.v < 8 then
    -- v8 (the user, 2026-11-25): no tile without a board. Until now a tile taken off its board, or left behind by a
    -- deleted board, stayed in the Overview tab under "Window only"; nothing said how it got there. Those tiles move
    -- to a board of their own, "Unsorted", which is not on the HUD (as they were not); from there they can be moved,
    -- shown or deleted like any other. From v8 a board is on the HUD or "Only here", and so is each of its tiles
    -- (placement.off). The ready-made board "Run" is called "Farming".
    local placed = {}
    for _, b in ipairs(B.list) do
      for _, p in ipairs(b.tiles or {}) do
        local ref = type(p) == "table" and rawget(p, "ref")
        if ref then placed[ref] = true end
      end
      if b.preset == "run" and b.name == "Run" then
        local free = true
        for _, o in ipairs(B.list) do if o ~= b and (o.name or ""):lower() == "farming" then free = false end end
        if free then b.name = "Farming" end
      end
    end
    local loose = {}
    for _, id in ipairs(B.tileOrder) do if B.tiles[id] and not placed[id] then loose[#loose + 1] = id; placed[id] = true end end
    local strays = {}
    for id in pairs(B.tiles) do if not placed[id] then strays[#strays + 1] = id end end
    table.sort(strays)
    for _, id in ipairs(strays) do loose[#loose + 1] = id end
    if #loose > 0 then
      local name, n = "Unsorted", 1
      local function taken(x)
        for _, o in ipairs(B.list) do if (o.name or ""):lower() == x:lower() then return true end end
        return false
      end
      while taken(name) do n = n + 1; name = "Unsorted " .. n end
      local b = { id = "b" .. B.nextId, name = name, shown = false, mini = false, width = M.WIDTH, scale = 1,
        show = { combat = "show", instance = "show", runOnly = false, mouseoverFade = false }, scope = "session",
        tiles = {} }
      B.nextId = B.nextId + 1
      for _, id in ipairs(loose) do
        local t = B.tiles[id]
        b.tiles[#b.tiles + 1] = placement(id, t.lastSize)
        t.lastSize = nil
        if t.scope == "session" then t.follow = true end
      end
      B.list[#B.list + 1] = b
      B.unsorted = b.id                 -- (the Overview tab explains this board once)
    end
    B.v = 8
  end
  if B.v < 9 then
    -- v9 (HC-91, ontology S1): the board's own window is the scope "timer"; "run" now means the character's open run.
    -- Every tile that read the board's timer reads it under its new name; a board's scope was never saved as "run"
    -- (nil was the timer), but one that was goes back to the timer. Values don't change.
    M.TimerScopes(B)
    B.v = 9
  end
  if B.v < 10 then
    -- v10 (HC-101 P4): splits went with runs; a board's splits rows go
    M.DropSplits(B.list)
    B.v = 10
  end
  return B
end

--- (HC-101 P4) Boards' or presets' splits rows go (runs, and their splits, went in 0.6).
function M.DropSplits(list)
  for _, b in ipairs(type(list) == "table" and list or {}) do
    local tiles = type(b) == "table" and b.tiles
    if type(tiles) == "table" then
      for i = #tiles, 1, -1 do
        local t = tiles[i]
        if type(t) == "table" and rawget(t, "kind") == "splits" then table.remove(tiles, i) end
      end
    end
  end
end

--- (HC-91) A store saved before v9: tiles on "run" (then the board's timer) read "timer", and a board's scope "run"
--- is the timer again (nil). The collection, the boards' own rows (a store older than v6 keeps its tiles there), and
--- nothing else. Used on this character's store at its first use, and on copies from older stores (tileSpecs).
function M.TimerScopes(B)
  local function fix(t)
    if type(t) == "table" and t.kind == "reading" and rawget(t, "scope") == "run" then t.scope = "timer" end
  end
  for _, t in pairs(type(B.tiles) == "table" and B.tiles or {}) do fix(t) end
  for _, b in ipairs(type(B.list) == "table" and B.list or {}) do
    if type(b) == "table" then
      if b.scope == "run" then b.scope = nil end
      for _, t in ipairs(type(b.tiles) == "table" and b.tiles or {}) do fix(t) end
    end
  end
end

--- Set a tile's display, size and extras from a `style` of before HC-51 (unknown or nil: a line number); the
--- `style` field goes.
function M.ApplyStyle(t, style)
  local m = M.STYLE_MAP[style] or M.STYLE_MAP.row
  t.style = nil
  t.display = t.display or m.display
  t.size = t.size or m.size
  if m.extras and t.extras == nil then t.extras = U.copy(m.extras) end
  return t
end

-- Hard Counters' own per-hour twins (DESIGN §16.9): known before Basics registers, so the migration needn't wait.
local TWINS = { ["hc:goldph"] = "hc:gold", ["hc:netph"] = "hc:net", ["hc:xpph"] = "hc:xpgained" }

--- A tile on an alias ("hc:goldph") reads its target with the alias's calc instead ("hc:gold", perHour). The
--- tile's own calc, if it has one, stays. Returns true when it changed.
function M.FoldAlias(t)
  if type(t) ~= "table" or t.kind ~= "reading" then return false end
  local r = ns.readings[t.reading]
  if r and r.foldInto and ns.readings[r.foldInto] then
    -- (2026-11-24) a reading merged into another: "Gold from Loot" is "Gold in" with the set { loot }, "Linen Cloth
    -- looted" is "Items looted" with the item. The tile's calc, display, size and name stay.
    t.reading = r.foldInto
    if r.foldArg == "set" then
      if t.arg ~= nil and type(t.arg) ~= "table" then t.arg = { t.arg } end
    elseif r.foldArg ~= "same" then
      t.arg = nil
    end
    return true
  end
  local target, calc
  if r and r.aliasOf then target, calc = r.aliasOf, r.defaultCalc
  elseif TWINS[t.reading] then target, calc = TWINS[t.reading], "perHour" end
  if not target then return false end
  t.reading = target
  -- (HC-96) an alias that replaced a reading with calcs of its own maps them: hc:ttl's "recent" is the time to level
  -- at the current pace, not XP per hour
  if t.calc ~= nil and r and r.calcMap and r.calcMap[t.calc] then t.calc = r.calcMap[t.calc] end
  if t.calc == nil then t.calc = calc end
  return true
end

--- Fold every saved tile on an alias (packs register theirs after the boards are read: FM-17's
--- hcfarm:vendorph). Cheap: a pass over the tiles.
function M.FoldAliases()
  local n = 0
  for _, t in pairs(M.Store().tiles) do           -- (v6: every reading tile is in the collection)
    if M.FoldAlias(t) then n = n + 1 end
  end
  return n
end

function M.Get(id)
  for _, b in ipairs(M.Store().list) do if b.id == id then return b end end
  return nil
end

local function newId()
  local B = M.Store()
  local id = "b" .. B.nextId
  B.nextId = B.nextId + 1
  return id
end

local function defaultShow()
  return { combat = "show", instance = "show", runOnly = false, mouseoverFade = false }
end

--- Does any tile read the board's timer (scope "timer")? Then the board has a clock: the control row on a full
--- board, the dot and clock on the strip.
function M.UsesTimer(board)
  for _, t in ipairs(board.tiles) do if t.kind == "reading" and t.scope == "timer" then return true end end
  return false
end

--- The board a tile is on, and its index there (a scan: callers that know it pass it). tile: a placement, a label or
--- or a collection tile (then the board that places it, if any).
function M.BoardOf(tile)
  local id = type(tile) == "table" and getmetatable(tile) ~= PLACEMENT and tile.kind == "reading" and rawget(tile, "id")
  for _, b in ipairs(M.Store().list) do
    for i, t in ipairs(b.tiles) do
      if t == tile or (id and rawget(t, "ref") == id) then return b, i end
    end
  end
  return nil
end

--- The scopes a board can have (HC-55): the tiles' own list, without `now` ("these scopes exist horizontally"). HC-91:
--- the board's timer, then the dungeon run. (HC-101 P2) The fight and the pull after the session.
M.BOARD_SCOPES = { "timer", "run", "session", "fight", "pull", "today", "week", "month", "year", "lifetime" }
local BOARD_SCOPE_SET = {}
for _, s in ipairs(M.BOARD_SCOPES) do BOARD_SCOPE_SET[s] = true end

--- The board's scope: "timer" (the board's timer, the default: board.scope nil) or the one the player chose.
function M.BoardScope(board)
  local s = board and board.scope
  return BOARD_SCOPE_SET[s] and s or "timer"
end

--- Default scope of a new tile (DESIGN §16.8, HC-55): the board's scope when the reading has it; else, on the board's
--- timer, session, else the reading's first; off the timer never the timer (it would have no Pause), so session,
--- else the reading's first other scope. board may be nil (the board's timer).
function M.DefaultScope(board, readingId)
  local r = ns.readings[readingId]
  if not r then return "session" end
  local bs = M.BoardScope(board)
  if ns.IsStockReading(r) then
    -- (HC-96) a level reads the same over a window, but a paused timer holds it: start where it was before HC-96
    -- gave stocks the windows (their Change is a choice in the tile's Scope)
    if r.scopeSet[bs] and not ns.CLOCK_SCOPES[bs] then return bs end
    for _, s in ipairs(r.scopes) do if not ns.CLOCK_SCOPES[s] then return s end end
  end
  if r.scopeSet[bs] then return bs end
  if r.scopeSet.session then return "session" end
  if bs ~= "timer" then
    for _, s in ipairs(r.scopes) do if s ~= "timer" then return s end end
  end
  return r.scopes[1]
end

--- Put a following tile on its board's scope, or, when its reading hasn't that scope, on the nearest it has (it keeps
--- following, so it comes back when the board does; its label then names its own scope). Returns true when the
--- tile's scope changed.
local function follow(tile, board)
  if tile.kind ~= "reading" or not tile.follow or not ns.readings[tile.reading] then return false end
  local r = ns.readings[tile.reading]
  local bs = M.BoardScope(board)
  local s = tile.scope
  if r.scopeSet[bs] then s = bs
  elseif s == "timer" or not r.scopeSet[s] then s = M.DefaultScope(board, tile.reading) end
  if s == tile.scope then return false end
  tile.scope = s
  M.FitCalc(tile)
  return true
end

---------------------------------------------------------------------------
-- The board is the clock (DESIGN §16.8, HC-41): a board has one window per character, "b<wid>@<character>" in
-- HardCountersDB.windows (Core/Odometer.lua), made the first time a tile needs it. It watches every counter, with the
-- per-member totals of small dimensions, so a tile moved between boards shows its new board's whole period at once.
-- A board with a tile for the whole account (HC-32) also has "b<wid>@account"; both start, pause and reset
-- together, and the clock shows the character's. Tiles with the "timer" scope ("the board's timer") read it.
---------------------------------------------------------------------------

local Win = ns.Win
local keyOf = {}

local function winKey(wid)
  local k = keyOf[wid]
  if not k then k = "b" .. wid; keyOf[wid] = k end
  return k
end

--- The big-dimension members the board's tiles show, for one of its windows: { [counter] = { [dim] = { [m] = true } } }
--- (account = true: the account-wide tiles; else the character's). Nil when there are none.
local function watchOf(board, account)
  local out
  for _, t in ipairs(board.tiles) do
    local r = t.kind == "reading" and t.scope == "timer" and t.arg ~= nil and ns.readings[t.reading]
    if r and r.param and not r.param.multi and ((t.who == "account") == (account and true or false)) then
      for _, id in ipairs({ r.counter or false, r.minus or false }) do
        local c = id and ns.counters[id]
        for _, d in ipairs(c and c.bigDims or {}) do
          if d == r.param.dim then
            out = out or {}
            out[id] = out[id] or {}
            out[id][d] = out[id][d] or {}
            out[id][d][t.arg] = true
          end
        end
      end
    end
  end
  return out
end

local function existing(board, account)
  return board.wid and ns.SavedWindows.Get(winKey(board.wid), nil, account) or nil
end

--- The board's window on this character (account = true: the account's), made and started when missing.
function M.BoardWindow(board, account)
  if not (ns.SV and ns.guid) then return nil end
  if not board.wid then
    -- numbered in the saved data, not in the profile: profiles share HardCountersDB.windows
    local SV = ns.SV
    SV.windowSeq = (SV.windowSeq or 0) + 1
    board.wid = SV.windowSeq
  end
  local w, made = ns.SavedWindows.Get(winKey(board.wid), function()
    return { board = true, watch = watchOf(board, account) }
  end, account)
  if made and account then
    -- the account window keeps step with the character's: paused or stopped when that one is
    local cw = existing(board, false)
    if cw and cw.state == "paused" then Win.Pause(w) elseif cw and cw.state == "stopped" then Win.Stop(w) end
  end
  return w
end

--- The board's windows on this character: its own, then the account's when one of its tiles counts the account.
function M.BoardWindows(board, out)
  out = out or {}
  if not M.UsesTimer(board) then return out end
  local w = M.BoardWindow(board)
  if w then out[#out + 1] = w end
  local aw = existing(board, true)
  if not aw then
    for _, t in ipairs(board.tiles) do
      if t.kind == "reading" and t.scope == "timer" and t.who == "account" then aw = M.BoardWindow(board, true); break end
    end
  end
  if aw then out[#out + 1] = aw end
  return out
end

--- Keep what the board's tiles show (big-dimension members) on this character from now on, in both windows'
--- lists, so a later base (a login, an account window on another character) has them. A member kept for the first
--- time is "late" on windows whose period began earlier (CounterTotals.lua): the tile says since when.
local function watchTiles(board)
  if not (ns.ready and board.wid) then return end
  for _, account in ipairs({ false, true }) do
    local w = existing(board, account)
    if w then
      w.watch = watchOf(board, account)
      for id, dims in pairs(w.watch or {}) do
        for dim, keys in pairs(dims) do
          for key in pairs(keys) do ns.WatchMember(id, dim, key) end
        end
      end
    end
  end
end

--- The window a tile reads: its board's (the account's for an account tile), or nil (another scope, or its pack
--- isn't loaded). board: the tile's board when the caller knows it.
function M.TileWindow(tile, board)
  if tile.kind ~= "reading" or tile.scope ~= "timer" or not ns.readings[tile.reading] then return nil end
  board = board or M.BoardOf(tile)
  if not board then return nil end
  return M.BoardWindow(board, tile.who == "account")
end

local function worthARecord(w)
  return Win.Active(w) >= ns.RECORD_MIN_ACTIVE
end

--- "start" | "pause" | "stop" | "reset" on one window. A reset or a new start after a stop keeps the period it
--- ends as w.prev when it had real play in it, so "Bookmark this" can still be chosen afterwards (never a prompt).
function M.Control(w, action)
  if not w then return false end
  if action == "pause" then return Win.Pause(w) end
  if action == "stop" then return Win.Stop(w) end
  if action == "start" then
    if w.state == "running" then return false end
    if w.state == "paused" then Win.Resume(w); return true end
    if worthARecord(w) then w.prev = Win.Snapshot(w) end
    Win.Restart(w)
    return true
  end
  if action == "reset" then
    if worthARecord(w) then w.prev = Win.Snapshot(w) end
    Win.Reset(w)
    return true
  end
  return false
end

--- What "Bookmark this" would keep for a window: "now" (its current period has 5 active minutes), "prev" (the one a
--- start after a stop ended), or nil.
function M.Savable(w)
  if not w then return nil end
  if worthARecord(w) then return "now" end
  if w.prev then return "prev" end
  return nil
end

--- Is the board on its own timer with a tile reading it? Only then has it Pause, Reset and Bookmark this (HC-55: on
--- another scope they are hidden, not greyed).
function M.OnTimer(board)
  return M.BoardScope(board) == "timer" and M.UsesTimer(board)
end

--- The board's state and clock for its control row and strip: its window's "running", "paused" or "stopped" and
--- active seconds (the character's window); nil when the board isn't on its timer or no tile reads it.
function M.BoardState(board)
  if not M.OnTimer(board) then return nil, 0 end
  local w = M.BoardWindow(board)
  if not w then return nil, 0 end
  return w.state, Win.Active(w)
end

--- The clock a board shows (HC-55): "timer", state, active seconds on its own timer; "session", the session's state,
--- its active seconds on the session scope (time played since login); (HC-101) "fight", "pull" or "run" (the dungeon
--- run), from the timeline: running while it goes on, "stopped" for the last one, nil before the first; nil on a
--- calendar scope (no clock).
function M.BoardClock(board)
  local bs = M.BoardScope(board)
  if bs == "timer" then
    local st, active = M.BoardState(board)
    if st then return "timer", st, active end
    return nil
  end
  if bs == "session" then
    local s = ns.Session and ns.Session()
    if s then return "session", s.state, Win.Active(s) end
  end
  if bs == "fight" or bs == "pull" or bs == "run" then
    -- (HC-101) the fight (or the dungeon run) going on ("running"), or the last one ("stopped"); nil before the first
    local sw = ns.Marks and ns.Marks.SpanWindow(bs)
    if sw then return bs, sw.state, Win.Active(sw) end
  end
  return nil
end

--- Does the full board draw its header row? On its timer when a tile reads it (the control row, HC-41); on another
--- scope when any reading tile is on it (the scope shown once: "Leveling · session").
function M.HasHeader(board)
  local bs = M.BoardScope(board)
  if bs == "timer" then return M.UsesTimer(board) end
  for _, t in ipairs(board.tiles) do if t.kind == "reading" and t.scope == bs then return true end end
  return false
end

--- Set the board's scope ("timer" is its timer, "run" the dungeon run): every following tile moves with it. Leaving the
--- timer pauses it (it would count with nothing to show it); coming back resumes it if leaving paused it. Returns
--- true when it changed.
function M.SetBoardScope(board, scope)
  if not BOARD_SCOPE_SET[scope] then return false end
  local old = M.BoardScope(board)
  if old == scope then return false end
  if old == "timer" and M.UsesTimer(board) and M.BoardState(board) == "running" then
    for _, w in ipairs(M.BoardWindows(board)) do Win.Pause(w) end
    board.held = true
  end
  board.scope = scope ~= "timer" and scope or nil
  for _, t in ipairs(board.tiles) do follow(t, board) end
  if scope == "timer" and board.held then
    board.held = nil
    for _, w in ipairs(M.BoardWindows(board)) do if w.state == "paused" then Win.Resume(w) end end
  end
  if ns.ready and scope == "timer" then watchTiles(board) end
  return true
end

--- What "Bookmark this" on the board would keep ("now", "prev" or nil).
function M.BoardSavable(board)
  if not M.OnTimer(board) then return nil end
  return M.Savable(M.BoardWindow(board))
end

--- A bookmark of the board's timer: its window's period (every counter: not partial), named after the board. nowOnly:
--- not the previous period. Returns the bookmark id.
function M.SaveBoard(board, nowOnly, atReset)
  if not M.OnTimer(board) then return nil end
  local w = M.BoardWindow(board)
  local which = M.Savable(w)
  if not which or (nowOnly and which ~= "now") then return nil end
  local snap = which == "now" and Win.Snapshot(w) or w.prev
  local id = ns.BookmarkWindow(snap, board.name, { board = board.name, boardId = board.id, atReset = atReset })
  if id and which == "prev" then w.prev = nil end
  return id
end

--- "start" | "pause" | "stop" | "reset" on the board's timer (both windows when it has an account one). "reset"
--- keeps one bookmark first when there was real play, then starts from zero, running. Returns the bookmark id, if one
--- was kept.
function M.ControlAll(board, action)
  if not M.OnTimer(board) then return nil end
  local list = M.BoardWindows(board)
  if #list == 0 then return nil end
  local own = list[1]                -- (HC-101 P2) the character's window: its line says its state and period
  local was = own.state
  if action == "reset" then
    local saved = M.SaveBoard(board, true, true)
    for _, w in ipairs(list) do w.prev = nil; Win.Restart(w) end
    if ns.MarkBoard then ns.MarkBoard(board, action, own, was) end      -- (HC-101: a line on the timeline; guarded there)
    return saved
  end
  for _, w in ipairs(list) do M.Control(w, action) end
  if ns.MarkBoard then ns.MarkBoard(board, action, own, was) end
  return nil
end

--- The time a tile's member started being counted on its window, when that was after the period began (a big
--- dimension's member nothing watched before, DESIGN §16.8); nil when the tile's number covers the whole period.
function M.LateSince(tile, board)
  local r = tile.kind == "reading" and tile.arg ~= nil and ns.readings[tile.reading]
  if not r then return nil end
  return ns.WindowLate(M.TileWindow(tile, board), r, tile.arg)    -- (HC-88: the engine's `late` mark)
end

---------------------------------------------------------------------------
-- Three views (0.7.4, the user: "let's call that a synopsis view and create a minified view where only the board title
-- appears and on hover it reveals the rest of the board"). `board.mini` stays the folded flag, as every board saved
-- before has it; `board.fold` = "name" says the fold shows the name alone.
---------------------------------------------------------------------------

M.VIEWS = { "full", "synopsis", "minified" }
M.VIEW_NAME = { full = "Full board", synopsis = "Synopsis (one line)", minified = "Minified (name only)" }

-- what a board, a copy or a preset keeps as `fold`: "name" when it is folded to its name, else nil
local function foldOf(board) return board.mini and board.fold == "name" and "name" or nil end

--- The board's (or a preset's) view: "full", "synopsis" (one line) or "minified" (its name).
function M.BoardView(board)
  if not (board and board.mini) then return "full" end
  return foldOf(board) and "minified" or "synopsis"
end

--- Put the board in one of M.VIEWS (an unknown view is "full"). Returns the view it is in now.
function M.SetView(board, view)
  if not M.VIEW_NAME[view or ""] then view = "full" end
  board.mini = view ~= "full"
  board.fold = view == "minified" and "name" or nil
  return view
end

M.MINI_PAD, M.MINI_MIN = 8, 60

--- The width of a minified board's frame, from its name's width (measured, or M.BoardSize's estimate).
function M.MiniWidth(textWidth)
  local w = math.ceil((plainNumber(textWidth) or 0) + 2 * M.MINI_PAD)
  return math.max(M.MINI_MIN, math.min(M.MAX_WIDTH, w))
end

---------------------------------------------------------------------------
-- Presets (§6.4). Tiles whose reading isn't registered (a pack not installed) are left out when the preset is made.
-- Their tiles are on the board's timer, except `now` (HC-41, user 2026-11-18): the strip's dot pauses them.
---------------------------------------------------------------------------

--- A reading tile: display "number" unless given; size "line" unless given. A large number gets the sparkline and the
--- "vs your average here" line.
local function reading(id, scope, size, calc, display)
  local t = { kind = "reading", reading = id, scope = scope, calc = calc, display = display or "number", size = size or "line" }
  if t.size == "large" and t.display == "number" then t.extras = { sparkline = true, vsUsual = true } end
  return t
end

--- (0.7.3) A preset tile left out when the board is made and its reading does not apply (no auction addon for AH value).
local function optional(t)
  t.optional = true
  return t
end

local PH = "perHour"
M.PRESETS = {
  -- (2026-11-25) "Farming": it was called "Run", a word that meant a saved stretch of play (a dungeon run since
  -- HC-101 P4); its key stays "run" (saved boards name it, /hc panel)
  -- (0.7.3) its loot at the better of auction and vendor price: Take (the coin, quest gold and loot together) per hour
  -- and split by what it came from, Loot value per hour, the best drop at either price. Without an auction addon they
  -- read vendor prices, as Loot vendor value/h and Best drop (vendor price) did here before. The two plain numbers sit
  -- side by side too: AH value/h (optional: a board made without an auction addon has no such tile, rather than one
  -- that says n/a) and Loot vendor value/h.
  run = { name = "Farming", mini = false, category = "activity", pack = "hc", tiles = {
    reading("hc:gold", "timer", "large", PH),
    reading("hc:xpgained", "timer", "half", PH), reading("hc:net", "timer", "half", PH),
    reading("hcfarm:take", "timer", "half", PH), reading("hcfarm:items", "timer", "half"),
    optional(reading("hcfarm:auction", "timer", "half", PH)), reading("hcfarm:vendor", "timer", "half", PH),
    reading("hcfarm:value", "timer", "half", PH), reading("hc:ttl", "timer", "half"),
    reading("hcfarm:bestvalue", "timer", "line"),
    reading("hcfarm:take", "timer", "line", nil, "mix"),
  } },
  -- (2026-12-19) the old Pocket: no longer offered (not in PRESET_ORDER), still made by its key: a player from before
  -- boards gets it (M.Seed), and boards made from it keep their name and tiles. Its successors are the two below.
  pocket = { name = "Pocket", mini = true, category = "activity", pack = "hc", tiles = {
    reading("hc:gold", "timer", "large", PH),
    reading("hc:xpgained", "timer", "half", PH), reading("hc:net", "timer", "half", PH),
  } },
  -- (2026-12-19, the user: "Adjust existing pocket for characters in levelling and call it apprentice's pocket and
  -- create a journeyman's pocket with reading material for people at level cap") A new character gets the one for
  -- its level, on the HUD (M.Seed); both are offered under New board.
  apprentice = { name = "Apprentice's pocket", mini = true, category = "activity", pack = "hc", tiles = {
    reading("hc:xpgained", "timer", "large", PH),
    reading("hc:ttl", "timer", "half"), reading("hc:ttcap", "timer", "half"),
    reading("hc:gold", "timer", "half", PH), reading("hc:net", "timer", "half", PH),
  } },
  journeyman = { name = "Journeyman's pocket", mini = true, category = "activity", pack = "hc", tiles = {
    reading("hc:gold", "timer", "large", PH),
    reading("hc:net", "timer", "half", PH), reading("hc:owned", "now", "half"),
    reading("hcfarm:value", "timer", "half", PH), reading("hcfarm:rep", "timer", "half", PH),
    reading("hcfarm:bestvalue", "timer", "line"),
  } },
  leveling = { name = "Leveling", mini = false, category = "activity", pack = "hc", tiles = {
    reading("hc:xpgained", "timer", "large", PH), reading("hc:xplevel", "now", "line", nil, "bar"),
    reading("hc:ttl", "timer", "half"), reading("hc:rested", "now", "half"),
    reading("hc:xpgained", "timer", "half"), reading("hc:gold", "timer", "half", PH),
  } },
}
M.PRESET_ORDER = { "run", "apprentice", "journeyman", "leveling" }

--- A pack's board preset (Character Stats' "Mage (Caster)", ...): `key` is namespaced like any id ("hcstats:mage.caster");
--- optional category ("activity", "class", "role"), class ("MAGE", with "class"), role ("tank", "healer", "melee",
--- "caster", "ranged"; 0.5.0, stored, read by nothing yet) and tip;
--- def = { name, mini (bool), tiles = { { reading = id, scope = "now"|"timer"|..., display = "number"|"bar"|"gauge",
--- size = "large"|"half"|"line", calc = "total"|"perHour", arg }, ... } }. (HC-91) A tile's scope defaults to the
--- board's timer, "timer"; "run" is read as "timer" too, as presets said before HC-91 (a preset can't name the open
--- run: a board made from it can follow the run, by its menu's Scope). A tile's `style` (before HC-51: hero, grid,
--- row, bar, gauge) is still read, through M.STYLE_MAP. A large number gets the sparkline and "vs your average here".
--- It is offered under New board after Hard Counters' own; tiles whose reading isn't registered are left out when
--- a board is made, and (0.7.3) so is a tile with `optional = true` whose reading does not apply at that moment (its
--- `applies`). Registering the same key again replaces it.
--- (0.7.4) A colour (the board's `valueColor` and `labelColor`, a tile's `color` and `labelColor`) is a key of M.COLORS
--- or { r, g, b, a }; `fold = "name"` with `mini = true` makes a minified board.
function HC:RegisterBoardPreset(key, def)
  if not U.validId(key) then error("HardCounters: RegisterBoardPreset: key must be \"namespace:name\", got " .. tostring(key), 2) end
  if type(def) ~= "table" or type(def.tiles) ~= "table" or #def.tiles == 0 then
    error("HardCounters: RegisterBoardPreset('" .. key .. "'): def.tiles must list its tiles", 2)
  end
  local tiles = {}
  for i, t in ipairs(def.tiles) do
    if type(t) ~= "table" or type(t.reading) ~= "string" then
      error("HardCounters: RegisterBoardPreset('" .. key .. "'): tile " .. i .. " needs a reading id", 2)
    end
    local function bad(what) error("HardCounters: RegisterBoardPreset('" .. key .. "'): tile " .. i .. " has an unknown " .. what, 3) end
    if t.style ~= nil and not M.STYLE_MAP[t.style] then bad("style") end
    if t.display ~= nil and not M.DISPLAYS[t.display] then bad("display") end
    if t.size ~= nil and not M.SIZES[t.size] then bad("size") end
    if t.calc ~= nil and not ns.CALCS[t.calc] then bad("calc") end
    if t.scope ~= nil and not ns.SCOPES[t.scope] then bad("scope") end
    -- (HC-91) a preset's "run" is the board's timer, as it was before
    local scope = (t.scope == nil or t.scope == "run") and "timer" or t.scope
    local tile
    if t.style ~= nil and t.display == nil and t.size == nil then
      tile = M.ApplyStyle({ kind = "reading", reading = t.reading, scope = scope, calc = t.calc }, t.style)
    else
      tile = reading(t.reading, scope, t.size, t.calc, t.display)
    end
    if type(t.extras) == "table" then
      -- a list ({ "sparkline" }) or a set ({ sparkline = true }); unknown extras are dropped
      local ex = {}
      for k, v in pairs(t.extras) do
        local name = type(k) == "number" and v or (v and k)
        if M.EXTRAS[name] then ex[name] = true end
      end
      tile.extras = ex
    end
    tile.arg = type(t.arg) == "table" and ns.NormalizeSet(t.arg) or t.arg   -- (HC-60: a set, the pack's own copy)
    -- (0.7.4: a key or a table, kept as a copy; the pack's own table stays its own)
    if t.color ~= nil then tile.color = M.ColorValue(t.color) or bad("color") end
    if t.labelColor ~= nil then tile.labelColor = M.ColorValue(t.labelColor) or bad("labelColor") end
    if t.optional ~= nil and type(t.optional) ~= "boolean" then
      error("HardCounters: RegisterBoardPreset('" .. key .. "'): tile " .. i .. ": optional must be true or false", 2)
    end
    if t.optional then optional(tile) end
    tiles[i] = tile
  end
  if def.category ~= nil and not M.CATEGORY_TITLE[def.category] then
    error("HardCounters: RegisterBoardPreset('" .. key .. "'): category must be activity, class, profession or role", 2)
  end
  if def.class ~= nil and (type(def.class) ~= "string" or def.category ~= "class") then
    error("HardCounters: RegisterBoardPreset('" .. key .. "'): class (\"MAGE\", ...) goes with category = \"class\"", 2)
  end
  if def.category == "class" and def.class == nil then
    error("HardCounters: RegisterBoardPreset('" .. key .. "'): a class board names its class (\"MAGE\", ...)", 2)
  end
  -- (0.7.1) a profession's board names its skill line (Classic's id: Herbalism 182, Fishing 356)
  if def.skill ~= nil and (type(def.skill) ~= "number" or def.category ~= "profession") then
    error("HardCounters: RegisterBoardPreset('" .. key .. "'): skill (a skill line id) goes with category = \"profession\"", 2)
  end
  if def.category == "profession" and def.skill == nil then
    error("HardCounters: RegisterBoardPreset('" .. key .. "'): a profession board names its skill line (skill = 182, ...)", 2)
  end
  if def.tip ~= nil and type(def.tip) ~= "string" then error("HardCounters: RegisterBoardPreset('" .. key .. "'): tip must be a string", 2) end
  if def.role ~= nil and not M.ROLE_WORD[def.role] then
    error("HardCounters: RegisterBoardPreset('" .. key .. "'): role must be tank, healer, melee, caster or ranged", 2)
  end
  if not M.PRESETS[key] then M.PRESET_ORDER[#M.PRESET_ORDER + 1] = key end
  M.PRESETS[key] = { name = type(def.name) == "string" and def.name:sub(1, 32) or key, mini = def.mini and true or false,
    fold = foldOf(def), tiles = tiles, pack = U.namespace(key), category = def.category, class = def.class, tip = def.tip,
    role = def.role, skill = def.skill }
  M.CopyLook(def, M.PRESETS[key])           -- (0.5.0) valueColor, alpha, bg, bgAlpha, (0.7.4) labelColor, checked by CopyLook
  return key
end

--- (HC-57 a, 2026-11-24) The categories of presets Hard Counters owns, in menu order. A preset without one is
--- listed under its pack's title. (0.5.0) "role" is still accepted from another author's pack and listed after the
--- classes; Character Stats' boards are by class and role ("Warrior (Tank)").
M.CATEGORY_ORDER = { "activity", "class", "profession", "role" }
M.CATEGORY_TITLE = { activity = "Activity", role = "Roles", class = "Classes", profession = "Professions" }
--- (0.5.0) A class board's optional role (`def.role`), and its word ("Druid (Melee damage)"). Nothing sorts by it yet.
M.ROLE_WORD = { tank = "Tank", healer = "Healer", melee = "Melee damage", caster = "Caster", ranged = "Ranged" }

--- A class file name in words: "WARRIOR" -> "Warrior" (the New board dialog's class titles, the tutorial).
function M.ClassWord(token)
  if type(token) ~= "string" or token == "" then return "" end
  return token:sub(1, 1):upper() .. token:sub(2):lower()
end

--- The character's class file name ("MAGE"), or nil.
function M.PlayerClass()
  return ns.wow and ns.wow.playerClass and ns.wow.playerClass() or nil
end

--- (0.7.1) Does the character have this skill line (a profession board's `skill`)?
function M.PlayerHasSkill(id)
  return ns.wow and ns.wow.hasSkill and ns.wow.hasSkill(id) and true or false
end

---------------------------------------------------------------------------
-- Names (HC-68, DESIGN §17.4): a board's name is required, at most 24 letters, and unique ignoring case, so
-- `/hc board <name>` is never ambiguous. A taken name suggests "<name> 2".
---------------------------------------------------------------------------

M.NAME_MAX = 24

--- Is the name used by a board other than `except`? (ignoring case and surrounding spaces)
function M.NameTaken(name, except)
  local n = (name or ""):match("^%s*(.-)%s*$"):lower()
  for _, b in ipairs(M.Store().list) do
    if b ~= except and (b.name or ""):lower() == n then return true end
  end
  return false
end

--- The name itself when free, else "<name> 2", "<name> 3", ... (cut so it stays within M.NAME_MAX).
function M.FreeName(base, except)
  base = ((base or ""):match("^%s*(.-)%s*$") or ""):sub(1, M.NAME_MAX)
  if base == "" then base = "Board" end
  if not M.NameTaken(base, except) then return base end
  for i = 2, 999 do
    local suffix = " " .. i
    local n = base:sub(1, M.NAME_MAX - #suffix) .. suffix
    if not M.NameTaken(n, except) then return n end
  end
  return base
end

--- Can a board (`board`, or a new one) take this name? true, or false and why: "empty", "long", "taken".
function M.CheckName(name, board)
  local n = (name or ""):match("^%s*(.-)%s*$")
  if n == "" then return false, "empty" end
  if #n > M.NAME_MAX then return false, "long" end
  if M.NameTaken(n, board) then return false, "taken" end
  return true
end

--- Rename a board under the same rules. Returns true, or false and why.
function M.Rename(board, name)
  local ok, why = M.CheckName(name, board)
  if not ok then return false, why end
  board.name = name:match("^%s*(.-)%s*$")
  return true
end

---------------------------------------------------------------------------
-- Presets of the player's own (HC-22, HC-68): a board saved as a preset, the same data a board's tiles are, kept in
-- settings.boardPresets = { list = { { key = "user:3", name, mini, scope, show, tiles } }, next = n }: the profile's,
-- so every character has them (HC-74; 0.2 kept them in the shared boards, `boards.presets`, moved here once).
---------------------------------------------------------------------------

local function userPresets()
  local s = ns.settings
  if type(s.boardPresets) ~= "table" then
    local legacy = M.SharedBoards()
    s.boardPresets = legacy and type(legacy.presets) == "table" and legacy.presets or { list = {}, next = 1, v = 2 }
    if legacy then legacy.presets = nil end
  end
  local P = s.boardPresets
  if type(P.list) ~= "table" then P.list = {} end
  P.next = P.next or (#P.list + 1)
  if (P.v or 1) < 2 then
    -- (HC-91) v2: the presets' tiles on the board's timer say "timer" ("run" now means the dungeon run), as the boards' v9
    for _, p in ipairs(P.list) do
      if type(p) == "table" then
        if p.scope == "run" then p.scope = nil end
        for _, t in ipairs(type(p.tiles) == "table" and p.tiles or {}) do
          if type(t) == "table" and t.kind == "reading" and t.scope == "run" then t.scope = "timer" end
        end
      end
    end
    P.v = 2
  end
  if P.v < 3 then
    M.DropSplits(P.list)          -- (HC-101 P4) splits went with runs
    P.v = 3
  end
  return P
end

--- The player's presets, in order (their entries: change them through the calls below).
function M.UserPresets() return userPresets().list end

local function userPreset(key)
  for _, p in ipairs(userPresets().list) do if p.key == key then return p end end
  return nil
end
M.UserPreset = userPreset

--- A preset by key: Hard Counters' or a pack's (M.PRESETS), or one of the player's.
function M.Preset(key)
  if type(key) ~= "string" then return nil end
  return M.PRESETS[key] or userPreset(key)
end

--- A board's tiles as preset data: every field of its tiles (copies), the placements' sizes, no ids. from: the board's
--- own store when it is another character's (or 0.2's shared boards), whose placements are plain { ref, size }.
local function tileSpecs(board, from)
  local out = {}
  local tiles = (from or M.Store()).tiles
  -- (HC-91) a store this character hasn't brought to v9 yet (another character's, not logged in since): its "run" is
  -- the board's timer
  local oldTimer = from ~= nil and ((type(from.v) == "number" and from.v) or 1) < 9
  for _, t in ipairs(board.tiles) do
    local ref = type(t) == "table" and rawget(t, "ref") or nil
    local raw = ref and type(tiles) == "table" and tiles[ref] or (ref == nil and t) or nil
    if type(raw) == "table" and raw.kind ~= "splits" then     -- (HC-101 P4: an older store's splits row stays behind)
      local c = U.deepcopy(raw)
      c.id, c.lastSize, c.section, c.wid = nil, nil, nil, nil
      if ref then
        c.size, c.off = rawget(t, "size"), rawget(t, "off")
        -- (0.7.4) a colour may be a table: a copy, or two boards would share it
        c.color, c.labelColor = U.copy(rawget(t, "color")), U.copy(rawget(t, "labelColor"))
      end
      -- a store older than this build (0.2's shared boards, saved by beta1): the tile shapes migrations change
      if c.kind == "reading" then
        if c.style ~= nil then M.ApplyStyle(c, c.style) end
        if c.scope == "login" then c.scope = "session" end
        if oldTimer and c.scope == "run" then c.scope = "timer" end
      end
      out[#out + 1] = c
    end
  end
  return out
end

--- Save a board as a preset of the player's. Returns its key.
function M.SaveAsPreset(board, name)
  local P = userPresets()
  local key = "user:" .. P.next
  P.next = P.next + 1
  P.list[#P.list + 1] = { key = key, name = ((name ~= nil and name ~= "") and name or board.name):sub(1, 32),
    mini = board.mini and true or false, fold = foldOf(board), scope = board.scope,
    show = U.copy(board.show or defaultShow()), tiles = tileSpecs(board) }
  M.CopyLook(board, P.list[#P.list])
  return key
end

function M.RenamePreset(key, name)
  local p = userPreset(key)
  if not p or type(name) ~= "string" or name == "" then return false end
  p.name = name:sub(1, 32)
  return true
end

function M.DeletePreset(key)
  local list = userPresets().list
  for i, p in ipairs(list) do if p.key == key then table.remove(list, i); return true end end
  return false
end

--- The presets in groups for the Boards tab and the New board dialog (HC-57 a, 2026-11-24): by category, Activity,
--- "Your class" (this character's class boards), "Other classes" (`more = true`: a submenu, in registration order),
--- (0.7.1) "Your professions" (boards of a skill line this character has) and "Other professions" (a submenu), then
--- Roles (0.5.0: only another author's pack still has them); then presets with no category under their pack's
--- title; then "Your presets". { { title, keys = { key, ... }, more } }; empty groups left out.
function M.PresetGroups()
  local groups, byTitle = {}, {}
  local function group(title)
    if not byTitle[title] then byTitle[title] = { title = title, keys = {} }; groups[#groups + 1] = byTitle[title] end
    return byTitle[title]
  end
  local myClass = M.PlayerClass()
  -- the fixed groups first, in order (left out below when empty)
  for _, t in ipairs({ "Activity", "Your class", "Other classes", "Your professions", "Other professions", "Roles" }) do
    group(t)
  end
  byTitle["Other classes"].more = true
  byTitle["Other professions"].more = true
  local hasSkill = {}                       -- skill line id -> bool, asked once per call
  for _, key in ipairs(M.PRESET_ORDER) do
    local p = M.PRESETS[key]
    local title
    if p.category == "class" then title = (myClass and p.class == myClass) and "Your class" or "Other classes"
    elseif p.category == "profession" then
      if hasSkill[p.skill] == nil then hasSkill[p.skill] = M.PlayerHasSkill(p.skill) end
      title = hasSkill[p.skill] and "Your professions" or "Other professions"
    elseif p.category then title = p.category == "role" and "Roles" or "Activity"
    else
      title = "Hard Counters"
      if p.pack then
        title = p.pack
        for _, pk in pairs(ns.packs or {}) do if pk.namespace == p.pack then title = pk.title or pk.name end end
      end
    end
    local g = group(title)
    g.keys[#g.keys + 1] = key
  end
  for i = #groups, 1, -1 do if #groups[i].keys == 0 then byTitle[groups[i].title] = nil; table.remove(groups, i) end end
  local mine = userPresets().list
  if #mine > 0 then
    local g = group("Your presets")
    for _, p in ipairs(mine) do g.keys[#g.keys + 1] = p.key end
  end
  return groups
end

--- A new board from a preset (Hard Counters', a pack's or the player's) or empty, added to the list. Its name is
--- opts.name or the preset's, made free ("Pocket 2"). A new board is not on the HUD (v8, the user 2026-11-25: it
--- lives in the Hard Counters window until the player puts it on screen) unless opts.shown. Returns it.
function M.Create(presetKey, opts)
  local p = M.Preset(presetKey)
  opts = opts or {}
  local b = { id = newId(), name = M.FreeName(opts.name or (p and p.name) or "Board"), preset = presetKey,
    shown = opts.shown and true or false,
    unplaced = true,           -- (0.7.4) made now: its first showing on the HUD finds it a free spot (Boards.PlaceNew)
    mini = p and p.mini or false, fold = p and foldOf(p) or nil, width = M.WIDTH, scale = 1,
    show = p and p.show and U.copy(p.show) or defaultShow(),
    scope = p and p.scope or nil, tiles = {} }
  if p then M.CopyLook(p, b) end
  local B = M.Store()
  if p then
    for _, t in ipairs(p.tiles) do
      if t.kind ~= "reading" or ns.readings[t.reading] then
        local c = U.copy(t)
        c.optional = nil                              -- (0.7.3) the preset's word only: a board's tiles are saved data
        -- (the preset's own tables stay its own: two boards made from it must not share them)
        if type(c.extras) == "table" then c.extras = U.copy(c.extras) end
        if type(c.arg) == "table" then c.arg = U.copy(c.arg) end
        c.color, c.labelColor = U.copy(c.color), U.copy(c.labelColor)     -- (0.7.4: they may be tables)
        M.FoldAlias(c)                                -- a pack's preset may name an alias
        -- (0.7.3) an optional tile whose reading does not apply now is left out (asked of the alias's target)
        if not t.optional or ns.ReadingApplies(ns.readings[c.reading]) then
          if c.kind == "reading" and c.scope == "timer" then c.follow = true end   -- (HC-55) all but `now` follow the board
          -- (HC-67) a reading tile goes into the collection
          if c.kind == "reading" then c = adopt(B, c) end
          b.tiles[#b.tiles + 1] = c
        end
      end
    end
  end
  B.list[#B.list + 1] = b
  return b
end

--- Delete a board and its tiles (v8: a tile has no life without a board; move the ones worth keeping to another
--- board first, the confirmation says so).
function M.Delete(id)
  local B = M.Store()
  for i, b in ipairs(B.list) do
    if b.id == id then
      -- its windows, on every character; only this character's while another character's copy of the board (made
      -- from 0.2's shared boards, HC-74) still uses that timer number
      if b.wid then ns.SavedWindows.Drop(winKey(b.wid), M.WidElsewhere(b.wid)) end
      table.remove(B.list, i)
      for _, p in ipairs(b.tiles) do
        if getmetatable(p) == PLACEMENT then M.DeleteTile(rawget(p, "ref")) end
      end
      return true
    end
  end
  return false
end

--- A copy of a board (HC-68: Duplicate, and the New board dialog's "Copy of a board"): its look, rules and scope,
--- and tiles of its own (new collection tiles, never shared: copies that edit together were rejected), a fresh
--- timer, and (0.7.4) no place yet: it gets a free spot the first time it is on screen (M.FreeSpot). from: the store
--- the board is in when it is another character's or 0.2's shared boards (HC-74, M.OtherBoards). Not on the HUD
--- unless `shown` (v8). Returns it.
function M.Duplicate(board, name, from, shown)
  local B = M.Store()
  if from == B then from = nil end
  local b = { id = newId(), name = M.FreeName(name or board.name), shown = shown and true or false, mini = board.mini and true or false,
    fold = foldOf(board), width = board.width or M.WIDTH, scale = 1, show = U.copy(board.show or defaultShow()),
    unplaced = true, scope = board.scope, tiles = {} }
  M.CopyLook(board, b)
  for _, s in ipairs(tileSpecs(board, from)) do
    if s.kind == "reading" then
      if from then M.FoldAlias(s) end
      b.tiles[#b.tiles + 1] = adopt(B, s)
    else
      b.tiles[#b.tiles + 1] = s
    end
  end
  B.list[#B.list + 1] = b
  return b
end

---------------------------------------------------------------------------
-- Other characters' boards (HC-74): each character's own, and 0.2's shared ones, to copy from.
---------------------------------------------------------------------------

local function storeOk(B) return type(B) == "table" and type(B.list) == "table" and #B.list > 0 end

--- The boards this character can copy from: { { key, name (the character, or "Shared boards (0.2)"), store,
--- boards = { board, ... } } }, the other characters by name, then 0.2's shared boards when there are any.
function M.OtherBoards()
  local out = {}
  for key, cs in pairs(ns.allCharSettings or {}) do
    if key ~= ns.charKey and type(cs) == "table" and storeOk(cs.boards) then
      local name = type(key) == "string" and key:match("^(.-) %- ") or tostring(key)
      out[#out + 1] = { key = key, name = name ~= "" and name or tostring(key), store = cs.boards, boards = cs.boards.list }
    end
  end
  table.sort(out, function(a, b) return tostring(a.key) < tostring(b.key) end)
  local legacy = M.SharedBoards()
  if storeOk(legacy) then
    out[#out + 1] = { key = "shared", name = "Shared boards (0.2)", shared = true, store = legacy, boards = legacy.list }
  end
  return out
end

--- Does another character's store (or 0.2's shared boards) hold a board with this window number? Copies made from
--- the shared boards keep their timer's number, so the account's window may still be someone else's.
function M.WidElsewhere(wid)
  for _, o in ipairs(M.OtherBoards()) do
    for _, b in ipairs(o.boards) do if type(b) == "table" and b.wid == wid then return true end end
  end
  return false
end

---------------------------------------------------------------------------
-- First use and migration (§6.4): a new character starts with its pocket on the HUD and nothing else (2026-12-19,
-- the user: "just the pocket one"; 0.4.0 to 0.6 it started with no board at all, the user then: "the default should
-- be that they don't start with any boards"; from 0.2.2 to 0.3 it got the Leveling board, Only here), and the
-- account's one-time introduction to the Hard Counters window; a player of the old run panel or live number gets the
-- Run / Pocket boards seeded from those settings, once.
---------------------------------------------------------------------------

M.STARTER = "leveling"                            -- (the tour's fallback suggestion when there is no class board)
M.STARTER_POS = { "CENTER", 280, 40, "CENTER" }   -- right of the character, in sight: where a first board goes

--- The pocket for this character: the Journeyman's at the level cap, else the Apprentice's (also when the level is
--- not known yet).
function M.PocketKey()
  local ul = rawget(_G, "UnitLevel")
  local l = type(ul) == "function" and ul("player") or nil
  if not HC:Readable(l) or type(l) ~= "number" then return "apprentice" end
  local cap = ns.LevelCap and ns.LevelCap() or 60
  return l >= cap and "journeyman" or "apprentice"
end

function M.Seed()
  local B = M.Store()
  if B.seeded then return false end
  B.seeded = true
  local s = ns.settings
  local rp, wins = s.runPanel, s.windows
  local rpw = type(wins) == "table" and wins.runPanel or nil
  -- a run panel that was used: its window state exists (UI/Windows.lua wrote it), or the old position keys do
  local usedPanel = type(rpw) == "table" or s.runPanelPos ~= nil
  if not usedPanel and not ns.knownCharacter then
    B.welcome = true                    -- UI/Welcome.lua: the introduction once per account, else a chat line
    -- (2026-12-19, the user: "only the ... board is on HUD by default for any new players", "just the pocket one")
    -- the pocket for its level, on the HUD where a first board goes; nothing else is put on screen for it
    local pocket = M.Create(M.PocketKey(), { shown = true })
    pocket.pos = U.copy(M.STARTER_POS)
    B.pocketSeeded = pocket.id
    return true
  end
  if usedPanel then
    local b = M.Create("run")
    B.runBoard = true
    b.shown = not (type(rpw) == "table" and rpw.shown == false) and not (type(rp) == "table" and rp.shown == false)
    b.mini = type(rp) == "table" and rp.compact and true or false
    if type(rpw) == "table" then
      b.pos = U.copy(rpw.pos)
      if type(rpw.width) == "number" then b.width = math.max(M.MIN_WIDTH, math.min(M.MAX_WIDTH, rpw.width)) end
      b.scale = rpw.scale or 1
    elseif type(s.runPanelPos) == "table" then
      b.pos = { s.runPanelPos[1], s.runPanelPos[2] or 0, s.runPanelPos[3] or 0 }
    end
    -- the old headline choice becomes the hero, when it maps onto a reading that still exists
    local hl = type(rp) == "table" and rp.headline
    local map = { ["hcfarm:goldph"] = "hc:goldph", ["hcfarm:netph"] = "hc:netph", ["hcfarm:xpph"] = "hc:xpph",
      ["hcfarm:gold"] = "hc:gold" }
    hl = hl and (map[hl] or hl)
    if hl and ns.readings[hl] and ns.readings[hl].scopeSet.run then
      for _, t in ipairs(b.tiles) do
        if t.size == "large" then
          t.reading, t.calc = hl, nil
          M.FoldAlias(t)
        end
      end
    end
  end
  local ln = s.liveNumber
  -- (a player of the old run panel or live number: the Pocket, as it was. Anyone else, a reset by /hc board reset
  -- too, gets the pocket for its level, 2026-12-19. liveNumber is in the defaults: shown or placed says it was used.)
  local usedLive = type(ln) == "table" and (ln.shown or type(s.liveNumberPos) == "table") and true or false
  local pocket = M.Create((usedPanel or usedLive) and "pocket" or M.PocketKey(), { shown = true })
  if type(ln) == "table" and type(s.liveNumberPos) == "table" then
    pocket.pos = { s.liveNumberPos[1], s.liveNumberPos[2] or 0, s.liveNumberPos[3] or 0 }
  end
  if usedPanel then pocket.shown = type(ln) == "table" and ln.shown and true or false end
  return true
end


---------------------------------------------------------------------------
-- Tiles
---------------------------------------------------------------------------

--- Add a reading tile (the [+] button, the Trackers window): a line number unless `look` says otherwise
--- ({ display, size, calc }, or a `style` of before HC-51). Returns the tile.
function M.AddReading(board, readingId, look, scope, arg)
  if not ns.readings[readingId] then return nil end
  local t = { kind = "reading", reading = readingId, scope = scope or M.DefaultScope(board, readingId), arg = arg }
  if t.scope == M.BoardScope(board) then t.follow = true end    -- (HC-55) on the board's scope: it follows the board
  if type(look) == "table" then
    t.display, t.size, t.calc = look.display, look.size, look.calc
    M.ApplyStyle(t, nil)
  else
    M.ApplyStyle(t, look)
  end
  M.FoldAlias(t)
  local B = M.Store()
  local p = adopt(B, t)                             -- (HC-67) into the collection, placed on this board
  board.tiles[#board.tiles + 1] = p
  if ns.ready and M.TileWindow(p, board) then watchTiles(board) end   -- the board's first such tile starts its window
  return p
end

function M.AddTile(board, kind, extra)
  if not M.KINDS[kind] or kind == "reading" then return nil end
  local t = { kind = kind }
  if extra then for k, v in pairs(extra) do t[k] = v end end
  board.tiles[#board.tiles + 1] = t
  return t
end

--- Delete tile i of the board: off the board and, for a reading tile, out of the collection (v8: no tile without a
--- board; to keep one off the screen, M.SetTileOnHud). Returns the tile.
function M.RemoveTile(board, i)
  local p = board.tiles[i]
  if not p then return nil end
  table.remove(board.tiles, i)
  if getmetatable(p) ~= PLACEMENT then return p end
  local t = liveTile(p)
  M.DeleteTile(rawget(p, "ref"))
  return t
end

---------------------------------------------------------------------------
-- The collection's own calls (the Overview tab, HC-67)
---------------------------------------------------------------------------

--- Every collection tile, in order: { { id, tile (its placement when it is on a board, else the tile), board,
--- raw (the collection tile) } }.
function M.CollectionTiles()
  local B = M.Store()
  local placed = {}
  for _, b in ipairs(B.list) do
    for _, p in ipairs(b.tiles) do
      local ref = rawget(p, "ref")
      if ref then placed[ref] = { b = b, p = p } end
    end
  end
  local out, seen = {}, {}
  local function add(id)
    local t = B.tiles[id]
    if not t or seen[id] then return end
    seen[id] = true
    if dormantTile(t) then return end                   -- (HC-103) in no list
    local pl = placed[id]
    out[#out + 1] = { id = id, tile = pl and pl.p or t, board = pl and pl.b or nil, raw = t }
  end
  for _, id in ipairs(B.tileOrder) do add(id) end
  local strays = {}
  for id in pairs(B.tiles) do if not seen[id] then strays[#strays + 1] = id end end
  table.sort(strays)
  for _, id in ipairs(strays) do
    B.tileOrder[#B.tileOrder + 1] = id
    add(id)
  end
  return out
end

--- The collection tile by id.
function M.Tile(id) return M.Store().tiles[id] end

--- Move a collection tile to a board (at the end) from the board it is on: a tile is on exactly one board. It
--- takes the board's scope when it has the same one. Returns its placement.
function M.Place(tile, board)
  local t = M.TileOf(tile)
  local id = t and rawget(t, "id")
  if not (id and board) then return nil end
  local from, i = M.BoardOf(t)
  if from == board then return board.tiles[i] end
  if from then
    local p = M.MoveTo(from, i, board)
    return p
  end
  local p = placement(id, nil)             -- (a stray: v8 leaves none, but never lose one)
  board.tiles[#board.tiles + 1] = p
  if t.scope == M.BoardScope(board) then t.follow = true end
  if ns.ready and M.TileWindow(p, board) then watchTiles(board) end
  return p
end

--- Delete a tile for good: off its board and out of the collection. Returns true when it was there.
function M.DeleteTile(id)
  if type(id) == "table" then id = rawget(M.TileOf(id) or {}, "id") end
  local B = M.Store()
  if not (id and B.tiles[id]) then return false end
  for _, b in ipairs(B.list) do
    for i = #b.tiles, 1, -1 do if rawget(b.tiles[i], "ref") == id then table.remove(b.tiles, i) end end
  end
  B.tiles[id] = nil
  for i = #B.tileOrder, 1, -1 do if B.tileOrder[i] == id then table.remove(B.tileOrder, i) end end
  return true
end

--- The Overview tab's groups (HC-73): every board in list order (the Boards tab's), each with its tiles in the
--- board's order, an empty board too; then the tiles on no board, in collection order. Entries as CollectionTiles.
--- Returns groups = { { board, entries = { ... } }, ... }, loose = { ... }.
function M.TilesByBoard()
  local all = M.CollectionTiles()
  local byId = {}
  for _, e in ipairs(all) do byId[e.id] = e end
  local groups, loose = {}, {}
  for _, b in ipairs(M.Store().list) do
    local g = { board = b, entries = {} }
    for _, p in ipairs(b.tiles) do
      local e = byId[rawget(p, "ref") or false]
      if e and e.board == b then g.entries[#g.entries + 1] = e end
    end
    groups[#groups + 1] = g
  end
  for _, e in ipairs(all) do if not e.board then loose[#loose + 1] = e end end
  return groups, loose
end

-- (2026-12-18, the user: "off-HUD tiles in on-HUD boards should always come second when we view them in the HC
-- panel, so moving is always natural to the eye of the player".) A board's tiles are one list, and a tile kept off
-- the HUD sits in it between the others: "Move up" used to swap a tile with its neighbour in the list, which on
-- the screen moved nothing when that neighbour was a tile the HUD does not draw. So a tile moves among the tiles
-- of its own kind (drawn on the HUD, or kept off it): one step is to the next one of its kind, past any of the
-- other kind in between. The Boards tab shows the HUD's tiles first, then the ones kept off it, each in this
-- order, so what moves there moves the same way on the screen.
local function sameKind(a, b) return M.TileOnHud(a) == M.TileOnHud(b) end

--- Where tile i lands when moved by delta (-1: up, 1: down): the index of the next tile of its own kind that way,
--- or nil when it is already the first (or the last) of them.
function M.MoveTarget(board, i, delta)
  local t = board.tiles
  if not t[i] or (delta ~= 1 and delta ~= -1) then return nil end
  local j = i + delta
  while t[j] do
    if sameKind(t[i], t[j]) then return j end
    j = j + delta
  end
  return nil
end

--- Is tile i already the first ("top") or the last ("bottom") of its kind on the board?
function M.TileAtEnd(board, i, where) return M.MoveTarget(board, i, where == "top" and -1 or 1) == nil end

function M.MoveTile(board, i, delta)
  local j = M.MoveTarget(board, i, delta)
  if not j then return false end
  local t = board.tiles
  local tile = table.remove(t, i)
  table.insert(t, j, tile)
  return true
end

--- (0.5.0, the user: "move to top and move to bottom") tile i to the first or the last place ("top" | "bottom").
function M.MoveTileTo(board, i, where)
  local t = board.tiles
  local tile = t[i]
  if not tile then return false end
  local j = where == "top" and 1 or #t
  if j == i then return false end
  table.remove(t, i)
  table.insert(t, j, tile)
  return true
end

--- A board's tiles as the Boards tab shows them: the ones drawn on the HUD first, then the ones kept off it, each
--- in the board's order. `list`: anything with a tile per entry; onHud(entry) says which kind it is.
function M.HudFirst(list, onHud)
  local out, off = {}, {}
  for _, e in ipairs(list) do
    if onHud(e) then out[#out + 1] = e else off[#off + 1] = e end
  end
  for _, e in ipairs(off) do out[#out + 1] = e end
  return out
end

--- (2026-12-18, the user: "we could use moving of boards inside the said panel") A board's place among your boards:
--- the Boards tab's order, the Explorer's, every menu that lists boards. where: -1 (up), 1 (down), "top", "bottom".
--- Its place on the screen does not change. Returns true when it moved.
function M.MoveBoard(board, where)
  local list = M.Store().list
  local i
  for k, b in ipairs(list) do if b == board then i = k end end
  if not i then return false end
  local j = where == "top" and 1 or (where == "bottom" and #list or i + (tonumber(where) or 0))
  if j < 1 or j > #list or j == i then return false end
  table.remove(list, i)
  table.insert(list, j, board)
  return true
end

--- A board's place among your boards (1: the first) and how many there are.
function M.BoardPlace(board)
  local list = M.Store().list
  for k, b in ipairs(list) do if b == board then return k, #list end end
  return nil, #list
end

---------------------------------------------------------------------------
-- A board's look (0.5.0, the user: opacity, "background color and opacity", "colors ... for the tiles"). Every
-- field is optional and nil is 0.4's look: board.alpha (0.2 to 1), board.bg ({ r, g, b }), board.bgAlpha (0 to 1),
-- board.valueColor; a tile's color (its placement's, like its size). No font size: a tile's size and the board's
-- scale are its font size (DESIGN §17.16).
-- (0.7.4, the user: "make the reading name, the reading value and of course the background still is colourable and
-- separately colourable") board.labelColor and a tile's labelColor (its placement's) colour the names. A colour is a
-- key of M.COLORS or, picked freely, { r, g, b, a } (0 to 1; no a: solid).
---------------------------------------------------------------------------

M.ALPHA_MIN, M.FADE = 0.2, 0.5
M.BG_DEFAULT, M.BG_ALPHA_DEFAULT = { 0.04, 0.04, 0.06 }, 0.72
M.COLOR_ORDER = { "white", "gold", "orange", "green", "teal", "blue", "purple", "red", "grey" }
M.COLORS = { white = { 1, 1, 1 }, gold = { 1, 0.82, 0 }, orange = { 1, 0.6, 0.2 }, green = { 0.38, 1, 0.38 },
  teal = { 0.3, 0.9, 0.8 }, blue = { 0.45, 0.75, 1 }, purple = { 0.75, 0.5, 1 }, red = { 1, 0.38, 0.38 },
  grey = { 0.7, 0.7, 0.7 } }
M.COLOR_NAME = { white = "White", gold = "Gold", orange = "Orange", green = "Green", teal = "Teal", blue = "Blue",
  purple = "Purple", red = "Red", grey = "Grey" }
-- (2026-12-18, the proposal's D8) "leather" is the window's own dark brown, for a board that should match it. The
-- default stays slate (brown over a brown zone loses contrast). Parchment is not offered: a board's numbers are
-- white and its labels grey, and neither reads on paper; a paper board would be another set of colours, not a
-- background.
M.BG_ORDER = { "slate", "black", "leather", "brown", "blue", "green", "red", "purple" }
M.BGS = { slate = { 0.04, 0.04, 0.06 }, black = { 0, 0, 0 }, leather = { 0.13, 0.08, 0.05 }, brown = { 0.10, 0.08, 0.02 }, blue = { 0.03, 0.06, 0.14 },
  green = { 0.03, 0.10, 0.05 }, red = { 0.14, 0.03, 0.03 }, purple = { 0.09, 0.04, 0.13 } }
M.BG_NAME = { slate = "Slate", black = "Black", leather = "Leather", brown = "Brown", blue = "Blue", green = "Green", red = "Red",
  purple = "Purple" }
M.ROLES = { tank = true, healer = true, melee = true, caster = true, ranged = true }

local function clamp01(v, lo) return math.max(lo or 0, math.min(1, v)) end

--- The board's own opacity (before any fade).
function M.BoardAlpha(board)
  local a = type(board.alpha) == "number" and board.alpha or 1
  return clamp01(a, M.ALPHA_MIN)
end

--- r, g, b, a of the board's background (its own opacity, before the board's).
function M.BoardBg(board)
  local c = type(board.bg) == "table" and board.bg or M.BG_DEFAULT
  local a = type(board.bgAlpha) == "number" and clamp01(board.bgAlpha) or M.BG_ALPHA_DEFAULT
  return tonumber(c[1]) or 0, tonumber(c[2]) or 0, tonumber(c[3]) or 0, a
end

function M.SetAlpha(board, v)
  if type(v) ~= "number" then board.alpha = nil; return end
  v = clamp01(v, M.ALPHA_MIN)
  board.alpha = v < 1 and v or nil
end

--- rgb: a key of M.BGS or { r, g, b } (nil keeps it); a: 0 to 1 (nil keeps it). Defaults are stored as nil.
function M.SetBackground(board, rgb, a)
  if type(rgb) == "string" then rgb = M.BGS[rgb] end
  if type(rgb) == "table" then
    local d = M.BG_DEFAULT
    local same = rgb[1] == d[1] and rgb[2] == d[2] and rgb[3] == d[3]
    board.bg = (not same) and { clamp01(rgb[1]), clamp01(rgb[2]), clamp01(rgb[3]) } or nil
  end
  if type(a) == "number" then
    a = clamp01(a)
    board.bgAlpha = a ~= M.BG_ALPHA_DEFAULT and a or nil
  end
end

--- The background's key in M.BGS when it is one of them ("slate" for the default), else nil.
function M.BgKey(board)
  local r, g, b = M.BoardBg(board)
  for _, k in ipairs(M.BG_ORDER) do
    local c = M.BGS[k]
    if c[1] == r and c[2] == g and c[3] == b then return k end
  end
  return nil
end

-- one part of a colour, 0 to 1 at three decimals; nil when it is no number
local function colorPart(v)
  v = plainNumber(v)
  return v and floor(clamp01(v) * 1000 + 0.5) / 1000 or nil
end

--- (0.7.4) r, g, b, a of a colour value (a key of M.COLORS or { r, g, b, a }), or nil when it is neither.
function M.Color(v)
  if type(v) == "string" then v = M.COLORS[v] end
  if type(v) ~= "table" then return nil end
  local r, g, b = colorPart(v[1]), colorPart(v[2]), colorPart(v[3])
  if not (r and g and b) then return nil end
  return r, g, b, colorPart(v[4]) or 1
end

--- (0.7.4) The key of a colour value that is a named one (so is a table with the same colour, solid), else nil.
function M.ColorKey(v)
  if type(v) == "string" then return M.COLORS[v] and v or nil end
  local r, g, b, a = M.Color(v)
  if not r or a < 1 then return nil end
  for _, k in ipairs(M.COLOR_ORDER) do
    local c = M.COLORS[k]
    if c[1] == r and c[2] == g and c[3] == b then return k end
  end
  return nil
end

--- (0.7.4) A colour value checked and ready to keep: its key, or a new table (never the caller's own), clamped, rounded,
--- without `a` when it is solid. nil when v is no colour.
function M.ColorValue(v)
  local key = M.ColorKey(v)
  if key then return key end
  local r, g, b, a = M.Color(v)
  if not r then return nil end
  return { r, g, b, a < 1 and a or nil }
end

--- (0.7.4) A colour value in words: "Gold", "#3366cc", "#3366cc 60%" when it is see-through; "" for none.
function M.ColorText(v)
  local key = M.ColorKey(v)
  if key then return ns.L[M.COLOR_NAME[key]] end
  local r, _, _, a = M.Color(v)
  if not r then return "" end
  local pct = floor(a * 100 + 0.5)
  return "#" .. M.ColorToHex(v) .. (pct < 100 and format(" %d%%", pct) or "")
end

--- (0.7.4) What the player typed or pasted ("#rrggbb", "rrggbb" or "rrggbbaa", any case) as { r, g, b, a }; else nil.
function M.HexToColor(text)
  local hex = type(text) == "string" and text:match("^%s*#?(%x+)%s*$")
  if not hex or (#hex ~= 6 and #hex ~= 8) then return nil end
  local function at(i) return colorPart(tonumber(hex:sub(i, i + 1), 16) / 255) end
  local a = #hex == 8 and at(7) or 1
  return { at(1), at(3), at(5), a < 1 and a or nil }
end

--- (0.7.4) "rrggbb" of a colour value, nil when it is none. withAlpha: "rrggbbaa" when it is see-through (what
--- M.HexToColor reads back, for a field the player edits).
function M.ColorToHex(v, withAlpha)
  local r, g, b, a = M.Color(v)
  if not r then return nil end
  local function byte(x) return floor(x * 255 + 0.5) end
  local hex = format("%02x%02x%02x", byte(r), byte(g), byte(b))
  if withAlpha and a < 1 then hex = hex .. format("%02x", byte(a)) end
  return hex
end

--- The colour of the board's numbers: a colour value, or nil for white (stored as nil).
function M.SetValueColor(board, v)
  v = M.ColorValue(v)
  board.valueColor = v ~= "white" and v or nil
end

--- (0.7.4) The colour of its tiles' names: a colour value, or nil for the ground's faint grey.
function M.SetLabelColor(board, v) board.labelColor = M.ColorValue(v) end

--- A tile's own colour for its number, and (0.7.4) for its name: a colour value, or nil for the board's.
function M.SetTileColor(tile, v) tile.color = M.ColorValue(v) end
function M.SetTileLabelColor(tile, v) tile.labelColor = M.ColorValue(v) end

--- The tile's own colour for its number (a key, since 0.7.4 maybe a table), or nil (the board's).
function M.TileColorKey(tile)
  if M.IsPlacement(tile) then return rawget(tile, "color") end
  return tile.color
end

--- (0.7.4) The tile's own colour for its name (a key or a table), or nil (the board's).
function M.TileLabelColorKey(tile)
  if M.IsPlacement(tile) then return rawget(tile, "labelColor") end
  return tile.labelColor
end

--- r, g, b, a of a tile's value: its own colour, else its board's, else white. (0.7.4: a too)
function M.TileColor(tile, board)
  local own = M.TileColorKey(tile)
  if M.Color(own) then return M.Color(own) end
  if board and M.Color(board.valueColor) then return M.Color(board.valueColor) end
  return M.Color("white")
end

--- (0.7.4) r, g, b, a of a tile's name: its own colour, else its board's; nil when neither sets one (the caller draws
--- the ground's faint grey). tile may be nil: the board's.
function M.LabelColor(tile, board)
  local own = tile and M.TileLabelColorKey(tile)
  if M.Color(own) then return M.Color(own) end
  return M.Color(board and board.labelColor)
end

function M.ResetLook(board)
  board.alpha, board.bg, board.bgAlpha, board.scale = nil, nil, nil, 1
  board.valueColor, board.labelColor = nil, nil
end

--- Copy the look fields from one board (or preset definition) to another, checked.
function M.CopyLook(from, to)
  if type(from) ~= "table" or type(to) ~= "table" then return to end
  if type(from.alpha) == "number" then M.SetAlpha(to, from.alpha) end
  if type(from.bg) == "table" or type(from.bgAlpha) == "number" then M.SetBackground(to, from.bg, from.bgAlpha) end
  if M.Color(from.valueColor) then M.SetValueColor(to, from.valueColor) end      -- (0.7.4: a table too, copied)
  if M.Color(from.labelColor) then M.SetLabelColor(to, from.labelColor) end
  return to
end

--- The boards a tile of `board` can move to: every other board, in list order.
function M.MoveTargets(board)
  local out = {}
  for _, b in ipairs(M.Store().list) do if b ~= board then out[#out + 1] = b end end
  return out
end

--- Move tile i of `board` to the end of `target` (nil: a new board named after the tile, shown and running). It
--- goes with its settings and owns no window: on the board's timer it reads its new board's period (DESIGN §16.8).
--- Returns the tile and the board it is on now.
function M.MoveTo(board, i, target)
  local tile = board.tiles[i]
  if not tile or target == board then return nil end
  if not target then
    local name = tile.kind == "reading" and M.TileTitle(tile) or tile.text or "Board"
    target = M.Create(nil, { name = name:sub(1, 32), shown = board.shown })   -- on the HUD when its old board is
  end
  table.remove(board.tiles, i)
  target.tiles[#target.tiles + 1] = tile
  -- (HC-55) a following tile takes its new board's scope; one on the timer can't keep it on a board off its timer
  if tile.kind == "reading" and tile.scope == "timer" and M.BoardScope(target) ~= "timer" then tile.follow = true end
  follow(tile, target)
  if ns.ready and M.TileWindow(tile, target) then watchTiles(target) end
  return tile, target
end

--- (0.5.0-beta2, the user: "copy to board > select board | new board") a copy of tile i of `board` at the end of
--- `target` (its own board too; nil: a new board named after the tile, on the HUD when `shown`, else when its old
--- board is). The copy is a tile of its own in the collection: same reading, scope, calc, display, size, colours,
--- target and name, edited apart from the original from then on. Returns the copy and the board it is on.
function M.CopyTo(board, i, target, shown)
  local tile = board.tiles[i]
  if not tile then return nil end
  if not target then
    local name = tile.kind == "reading" and M.TileTitle(tile) or tile.text or "Board"
    if shown == nil then shown = board.shown end
    target = M.Create(nil, { name = name:sub(1, 32), shown = shown })
  end
  local c
  if tile.kind == "reading" then
    local raw = M.TileOf(tile)
    if type(raw) ~= "table" then return nil end
    c = U.deepcopy(raw)
    c.id, c.lastSize, c.section, c.wid = nil, nil, nil, nil
    if M.IsPlacement(tile) then
      c.size = rawget(tile, "size")
      c.color, c.labelColor = U.copy(rawget(tile, "color")), U.copy(rawget(tile, "labelColor"))     -- (0.7.4)
    end
    c = adopt(M.Store(), c)
  else
    c = U.deepcopy(tile)
  end
  target.tiles[#target.tiles + 1] = c
  if c.kind == "reading" then
    if c.scope == "timer" and M.BoardScope(target) ~= "timer" then c.follow = true end
    follow(c, target)
    if ns.ready and M.TileWindow(c, target) then watchTiles(target) end
  end
  return c, target
end

--- The boards a tile of `board` can be copied to: every board, its own first.
function M.CopyTargets(board)
  local out = { board }
  for _, b in ipairs(M.Store().list) do if b ~= board then out[#out + 1] = b end end
  return out
end

--- Change a tile's scope ("timer" is the board's timer, "run" the dungeon run). The board's own scope makes the tile
--- follow the board
--- (HC-55); any other is the tile's own.
function M.SetScope(tile, scope, board)
  if tile.kind ~= "reading" then return false end
  board = board or M.BoardOf(tile)
  tile.scope = scope
  tile.follow = (board and scope == M.BoardScope(board)) or nil
  M.FitCalc(tile)
  if ns.ready and board and M.TileWindow(tile, board) then watchTiles(board) end
  return true
end

--- (2026-11-24) Show one of the reading's unit twins instead (Traveler's speed in yd/s or % of run speed): the same
--- value, other units. Everything else about the tile stays. Returns true when it changed.
function M.SetReading(tile, readingId, board)
  if tile.kind ~= "reading" or tile.reading == readingId then return false end
  local ok = false
  for _, u in ipairs(ns.ReadingUnits(ns.readings[tile.reading]) or {}) do if u.id == readingId then ok = true end end
  if not ok then return false end
  tile.reading = readingId
  M.FitCalc(tile)
  board = board or M.BoardOf(tile)
  if ns.ready and board and M.TileWindow(tile, board) then watchTiles(board) end
  return true
end

---------------------------------------------------------------------------
-- Calc, display and size (DESIGN §16.9, HC-51). The tile menu's "Show as", Display and Size.
---------------------------------------------------------------------------

--- The tile's calc: its own, else its reading's default.
function M.TileCalc(tile)
  if tile.calc then return tile.calc end
  return ns.DefaultCalc(ns.readings[tile.reading])
end

function M.TileDisplay(tile)
  if not M.DISPLAYS[tile.display] then return "number" end
  -- a display the reading no longer fits (a pack changed it, or a preset said so) draws as a number
  if M.DISPLAYS[tile.display].fits and not M.DisplayFits(tile, tile.display) then return "number" end
  return tile.display
end
function M.TileSize(tile) return M.SIZES[tile.size] and tile.size or "line" end

--- (HC-95) Does calc c fit the tile, display included? The engine's rules about the calc (Core/Rules.lua: R1, R2, R4,
--- R9). Returns true, or false, why and the words for it.
local calcQ = {}
local function calcFits(tile, r, c)
  local q = calcQ
  q.reading, q.calc, q.scope, q.who, q.arg, q.display = r, c, tile.scope, tile.who, tile.arg, M.TileDisplay(tile)
  q.target = M.OwnTarget(tile) and true or nil        -- (HC-96, R16) a typed target lets Time to target count down
  local ok, why, rule, extra = ns.Fits(q, "calc")
  local text = not ok and ns.RuleText(rule, q, why, extra) or nil
  q.reading, q.arg, q.target = nil, nil, nil
  return ok, why, text
end

--- Calcs the tile can pick: { { calc, ok, why, text } }, in menu order. Greyed, with why and the words for it:
--- "display" (an odometer takes the total only), "scope" (recent needs the timer, the run or the session), "zone"
--- (no recent for a set of zones).
function M.CalcChoices(tile)
  local out = {}
  local r = ns.readings[tile.reading]
  if not r then return out end
  for _, c in ipairs(ns.ReadingCalcs(r)) do
    local ok, why, text = calcFits(tile, r, c)
    out[#out + 1] = { calc = c, ok = ok, why = why, text = text }
  end
  return out
end

--- A tile whose calc no longer fits (its scope, who or display changed) falls back to per hour, else to the
--- reading's default. Returns true when it changed.
function M.FitCalc(tile)
  if tile.calc == nil then return false end
  local r = ns.readings[tile.reading]
  if not r or calcFits(tile, r, tile.calc) then return false end
  tile.calc = calcFits(tile, r, "perHour") and "perHour" or nil
  return true
end

--- Sizes the tile's display draws, in menu order.
function M.SizeChoices(tile)
  return M.DISPLAYS[M.TileDisplay(tile)].sizes
end

function M.SetCalc(tile, calc)
  local r = ns.readings[tile.reading]
  if tile.kind ~= "reading" or not r or not calcFits(tile, r, calc) then return false end
  tile.calc = calc
  return true
end

--- A display that doesn't draw the tile's size takes its first size; one that doesn't take the tile's calc moves it
--- to per hour (a bar takes no recent: M.FitCalc).
function M.SetDisplay(tile, display)
  local d = M.DISPLAYS[display]
  if tile.kind ~= "reading" or not d or not M.DisplayFits(tile, display) then return false end
  tile.display = display
  local fits = false
  for _, s in ipairs(d.sizes) do if s == M.TileSize(tile) then fits = true end end
  if not fits then tile.size = d.sizes[1] end
  M.FitCalc(tile)
  return true
end

--- A large number gets the sparkline and "vs your average here" the first time (as the hero did).
function M.SetSize(tile, size)
  if tile.kind ~= "reading" or not M.SIZES[size] then return false end
  local fits = false
  for _, s in ipairs(M.SizeChoices(tile)) do if s == size then fits = true end end
  if not fits then return false end
  tile.size = size
  if size == "large" and tile.extras == nil then tile.extras = { sparkline = true, vsUsual = true } end
  return true
end

--- Switch an extra on or off. Returns true when it changed.
function M.SetExtra(tile, name, on)
  if tile.kind ~= "reading" or not M.EXTRAS[name] then return false end
  on = on and true or nil
  if (M.HasExtra(tile, name) or nil) == on then return false end
  tile.extras = type(tile.extras) == "table" and tile.extras or {}
  tile.extras[name] = on
  return true
end

--- Can the tile carry the trend badge? A number of any size (0.5.0; a Big one before) shown per hour or recent,
--- where trend fits (its scope, who). Big draws the arrow and words, the other sizes the arrow only.
local BADGE_FOOT = { hero = true, heroHalf = true, grid = true, row = true, rowHalf = true }
function M.TrendBadgeFits(tile)
  local c = M.TileCalc(tile)
  if M.TileDisplay(tile) ~= "number" or not BADGE_FOOT[M.Footprint(tile)] or (c ~= "perHour" and c ~= "recent") then return false end
  local r = ns.readings[tile.reading]
  return ns.CalcAllowed(r, "trend") and ns.CalcFits(r, "trend", tile.scope, tile.who, tile.arg) and true or false
end

--- The trend badge's value (a %) and state ("up", "down", "flat"), or nil (off, doesn't fit, not settled yet).
function M.TrendBadge(tile, board)
  if not (M.HasExtra(tile, "trend") and M.TrendBadgeFits(tile)) then return nil end
  local v, _, settled = M.TileValue(tile, board, "trend")
  if type(v) ~= "number" or settled == false then return nil end
  return v, ns.TrendState(v)
end

--- (HC-96) The pace dial: a gauge showing trend, centred on "on pace". Its needle's place from -1 (stopped: -100%)
--- through 0 (on pace) to 1 (twice the pace or more), and the state ("up", "down", "flat": inside the ±10% band the
--- needle stays at the centre, neutral). nil when the tile is no pace dial or its pace isn't settled yet.
M.PACE_SPAN = 100      -- % from the centre to either end
function M.PaceDial(tile, board)
  if M.TileDisplay(tile) ~= "gauge" or M.TileCalc(tile) ~= "trend" then return nil end
  local v, _, settled = M.TileValue(tile, board)
  if type(v) ~= "number" or settled == false then return nil end
  local st = ns.TrendState(v)
  if st == "flat" then return 0, st end
  local pos = v / M.PACE_SPAN
  if pos > 1 then pos = 1 elseif pos < -1 then pos = -1 end
  return pos, st
end

--- The dots a pace dial of n dots lights: from the centre to the needle (lo, hi, 1-based, lo <= hi), or nil.
function M.PaceDots(pos, n)
  if type(pos) ~= "number" then return nil end
  local c = (n + 1) / 2
  local k = floor(c + pos * (c - 1) + 0.5)
  if k < 1 then k = 1 elseif k > n then k = n end
  local centre = floor(c + 0.5)
  if k < centre then return k, centre end
  return centre, k
end

--- Is the extra on? (Drawn only on a large number, and only where it applies: a stock has no sparkline.)
function M.HasExtra(tile, name)
  return type(tile.extras) == "table" and tile.extras[name] and true or false
end

--- Does reading r need history it hasn't got for scope s? (A calendar scope reads storage, §3.4.)
local function needsHistory(r, s)
  local g = ns.ScopeGrain(s)
  if not (g and r and r.counter) then return false end
  local c = ns.counters[r.counter]
  return not (c and ns.ServesGrain(c, g))
end

--- Scopes a tile can pick: { { scope, ok, why, kept, history, board } } in order. Greyed ones need history (§3.4:
--- `history`, one click turns it on), or their member isn't kept that fine (`kept`: the grain it is kept by, HC-87),
--- or another rule of the engine's table says no (HC-95: `why` is its words). With its board (HC-55): `board = true`
--- marks the board's own scope (picking it makes the tile follow the board), and off the board's timer the timer
--- isn't offered (it would have no Pause). A collection tile that is on no board (Window only, HC-67) has no timer
--- to offer either.
local scopeQ = {}
function M.ScopeChoices(tile, board)
  local r = ns.readings[tile.reading]
  local out = {}
  if not r then return out end
  local windowOnly = false
  if not board and getmetatable(tile) ~= PLACEMENT and rawget(tile, "id") then
    board = M.BoardOf(tile)
    windowOnly = board == nil
  end
  local bs = board and M.BoardScope(board)
  local q = scopeQ
  for _, s in ipairs(r.scopes) do
    if not (s == "timer" and (windowOnly or (bs and bs ~= "timer"))) then
      -- (HC-95) the engine's rules about the scope (Core/Rules.lua). R8 (HC-87): "needs history" (one click turns
      -- it on), or `kept`: history is on but this tile's member is kept by week, not by day (nothing to turn on)
      q.reading, q.scope, q.who, q.arg = r, s, tile.who, tile.arg
      local ok, why, rule, extra = ns.Fits(q, "scope")
      local kept, history = nil, nil
      if not ok then
        if why == "coarser" then kept = extra elseif why == "needs history" then history = true end
        why = ns.RuleText(rule, q, why, extra)
      end
      q.reading, q.arg = nil, nil
      out[#out + 1] = { scope = s, ok = ok, why = why, kept = kept, history = history, board = (bs == s) or nil }
    end
  end
  return out
end

--- (0.7.4) Has the tile a scope to choose? (A live stat has one: its menu leaves Scope out.)
function M.HasScopeChoice(tile, board) return #M.ScopeChoices(tile, board) > 1 end

--- Scopes the board can take (HC-55): { { scope, ok, why, trackers } } in M.BOARD_SCOPES order. A calendar scope
--- is greyed ("needs history") while a following tile's reading has it but not its history; `trackers` lists those
--- trackers' ids (one click turns their history on).
function M.BoardScopeChoices(board)
  local out = {}
  for _, s in ipairs(M.BOARD_SCOPES) do
    local trackers, seen = {}, {}
    for _, t in ipairs(board.tiles) do
      local r = t.kind == "reading" and t.follow and ns.readings[t.reading]
      if r and r.scopeSet[s] and needsHistory(r, s) and r.tracker and not seen[r.tracker] then
        seen[r.tracker] = true
        trackers[#trackers + 1] = r.tracker
      end
    end
    local ok = #trackers == 0
    out[#out + 1] = { scope = s, ok = ok, why = not ok and "needs history" or nil, trackers = trackers }
  end
  return out
end

--- The boards the Trackers window's [+] can add to, the ones on screen first, then hidden ones, each in list order
--- (HC-36: with one board it adds there; with several the player picks; "the board last edited" is gone).
function M.AddTargets()
  local out, hidden = {}, {}
  for _, b in ipairs(M.Store().list) do
    if b.shown then out[#out + 1] = b else hidden[#hidden + 1] = b end
  end
  for _, b in ipairs(hidden) do out[#out + 1] = b end
  return out
end

---------------------------------------------------------------------------
-- Layout: rows of tiles (grid tiles pair up), heights from content (§6.1: no empty space)
---------------------------------------------------------------------------

-- (0.5.0) the header row 20 (was 24); Big 46 plus its extras when drawn (it was 74 or 88 whatever it drew): the
-- sparkline 15, the comparison line 14. Big, half width 46; Line, half width 18.
M.HEIGHT = { run = 20, hero = 46, heroHalf = 46, grid = 34, row = 18, rowHalf = 18, bar = 26, gauge = 38,
  label = 18, strip = 22, odometer = 44, mix = 40, spark = 15, compare = 14 }
--- (2026-11-25, Farmer's Fishing basket) a mix whose reading sets `mixList`: the bar, then one line per part (name,
--- amount, share) instead of the shares in one line. A fixed height (every part's line), so the board doesn't jump
--- as members appear.
M.MIX_LINE_H = 12
M.HEIGHT.mixList = 26 + M.MIX_LINE_H * 6 + 4

--- Does this mix tile list its parts one per line? (its reading's `mixList`)
function M.MixIsList(tile)
  local r = tile and ns.readings[tile.reading]
  return r ~= nil and r.mixList == true
end
M.PAD = 6
--- (0.5.0, the user: "the HUD board title areas have too much vertical padding") the top padding above a header row
M.PAD_HEAD = 2
--- Half-width footprints: consecutive ones pair up in two columns, whatever their size (0.5.0)
M.HALF_FOOT = { grid = true, heroHalf = true, rowHalf = true }

--- How a reading tile is drawn (the layout row's kind): "hero" (a large number), "grid" (a half number), "row" (a
--- line number), "bar", "gauge". HC-51 ships today's footprints only: a bar or gauge is a line whatever its size,
--- and without a target it is a line number (no empty bars or dials, HC-33, statement 17b).
function M.Footprint(tile)
  local d = M.TileDisplay(tile)
  if d == "odometer" or d == "mix" then return d end
  if M.NEEDS_TARGET[d] then
    if not M.NeedsTarget(tile, d) or M.TileTarget(tile) then return d end
    return "row"
  end
  local s = M.TileSize(tile)
  if s == "large" then return "hero" elseif s == "half" then return "grid" end
  if s == "largeHalf" then return "heroHalf" elseif s == "lineHalf" then return "rowHalf" end
  return "row"
end

--- Does a Big tile draw its sparkline? (Its extra is on and the reading has gains to plot: not a stock, not one part.)
function M.DrawsSpark(tile)
  if not M.HasExtra(tile, "sparkline") or M.ReadsPart(tile) then return false end
  local r = ns.readings[tile.reading]
  local c = r and r.counter and ns.counters[r.counter]
  return c ~= nil and c.kind ~= "stock"
end

--- { { kind = "run"|"hero"|"grid"|"row"|..., tiles = { i, j? }, h = px } } for a board's full view. The control row
--- ("run", no tile) comes first on a board with a tile on its timer (HC-41), or, off the timer, with a tile on the
--- board's scope (HC-55: the header shows the scope once), except in a mini board's flyout (opts.noControls: the
--- strip has the clock, and the flyout goes when the mouse leaves the strip).
function M.Layout(board, opts)
  local rows = {}
  if not (opts and opts.noControls) and M.HasHeader(board) then
    rows[1] = { kind = "run", tiles = {}, h = M.HEIGHT.run }
  end
  local i, t = 1, board.tiles
  -- (v8) a tile kept off the HUD ("Only here") takes no row; the next half tile on the HUD pairs up past it
  local function nextOn(j)
    while t[j] and offHud(t[j]) do j = j + 1 end
    return j
  end
  while i <= #t do
    local tile = t[i]
    local foot = tile.kind == "reading" and M.Footprint(tile)
    if offHud(tile) then
      i = i + 1
    elseif foot and M.HALF_FOOT[foot] then
      -- (0.5.0) a half-width tile pairs with the next one on the HUD when that one is half-width too, whatever their
      -- sizes; the row is as tall as its taller cell. The row's kind stays "grid"; `cells` names each footprint.
      local j = nextOn(i + 1)
      local nxt = t[j]
      local nfoot = nxt and nxt.kind == "reading" and M.Footprint(nxt)
      if nfoot and M.HALF_FOOT[nfoot] then
        rows[#rows + 1] = { kind = "grid", tiles = { i, j }, cells = { foot, nfoot },
          h = math.max(M.HEIGHT[foot], M.HEIGHT[nfoot]) }
        i = j + 1
      else
        rows[#rows + 1] = { kind = "grid", tiles = { i }, cells = { foot }, h = M.HEIGHT[foot] }
        i = i + 1
      end
    elseif foot then
      local h = M.HEIGHT[foot]
      local spark, compare
      if foot == "hero" then
        spark = M.DrawsSpark(tile)
        compare = opts and opts.compare and opts.compare[i] or false
        h = h + (spark and M.HEIGHT.spark or 0) + (compare and M.HEIGHT.compare or 0)
      end
      if foot == "mix" and M.MixIsList(tile) then h = M.HEIGHT.mixList end
      rows[#rows + 1] = { kind = foot, tiles = { i }, h = h, spark = spark, compare = compare }
      i = i + 1
    else
      rows[#rows + 1] = { kind = tile.kind, tiles = { i }, h = M.HEIGHT[tile.kind] or 18 }
      i = i + 1
    end
  end
  local top = rows[1] and rows[1].kind == "run" and M.PAD_HEAD or M.PAD
  local h = top
  for _, r in ipairs(rows) do h = h + r.h end
  return rows, h + M.PAD, top
end

---------------------------------------------------------------------------
-- A free spot for a new board (0.7.4, the user: "check if it overlaps with an existing panel or other elements on the
-- same x-y area and nudge it properly; be careful of the UI viewport limits"). Numbers only: UI/Boards.lua gathers the
-- obstacles and anchors the board.
---------------------------------------------------------------------------

M.SPOT_MARGIN, M.SPOT_GAP, M.SPOT_STEP = 8, 8, 16   -- off the screen's edges, around an obstacle, between candidates
M.EMPTY_H = 18                                      -- the line of text an empty board shows
local EPS = 0.001                                   -- sizes are fractions of a unit: closer than this is the same

--- A board's w, h in UIParent units, scale included, in the view it is in, before its frame is drawn (a minified
--- board's name is taken as 7 a letter).
function M.BoardSize(board)
  local scale = plainNumber(board.scale) or 1
  local view = M.BoardView(board)
  local w, h = board.width or M.WIDTH, M.HEIGHT.strip
  if view == "full" then
    local rows, full = M.Layout(board)
    h = #rows > 0 and full or full + M.EMPTY_H
  elseif view == "minified" then
    local _, letters = (board.name or ""):gsub("[^\128-\191]", "")     -- (letters, not bytes: names are UTF-8)
    w = M.MiniWidth(letters * 7)
  end
  return w * scale, h * scale
end

local function plainSize(v)
  v = plainNumber(v)
  return v and v > 0 and v or nil
end

-- the obstacles as { left, top, right, bottom }, grown by the gap; one that isn't four plain numbers is left out
local function grownRects(obstacles)
  local out, gap = {}, M.SPOT_GAP
  for _, o in ipairs(type(obstacles) == "table" and obstacles or {}) do
    if type(o) == "table" then
      local x, y, w, h = plainNumber(o[1]), plainNumber(o[2]), plainSize(o[3]), plainSize(o[4])
      if x and y and w and h then out[#out + 1] = { x - gap, y - gap, x + w + gap, y + h + gap } end
    end
  end
  return out
end

-- how much of a board of w by h with its corner at x, y lies over the obstacles (0: clean)
local function overlapArea(rects, x, y, w, h)
  local area = 0
  for _, r in ipairs(rects) do
    local ox = math.min(x + w, r[3]) - math.max(x, r[1])
    local oy = math.min(y + h, r[4]) - math.max(y, r[2])
    if ox > EPS and oy > EPS then area = area + ox * oy end
  end
  return area
end

-- the candidates along one axis: a step at a time from the wished place, both ways, and the two ends of the room
local function spotsAlong(from, lo, hi)
  local out, step = {}, M.SPOT_STEP
  for k = -floor((from - lo) / step), floor((hi - from) / step) do out[#out + 1] = from + k * step end
  if out[1] > lo + EPS then table.insert(out, 1, lo) end
  if out[#out] < hi - EPS then out[#out + 1] = hi end
  return out
end

-- is a spot at squared distance d, v of it up or down, better than the best so far (bd, bv)? On a tie the smaller v is
local function nearer(d, v, bd, bv)
  if not bd or d < bd - EPS then return true end
  return d <= bd + EPS and v < bv - EPS
end

--- x, y, clean: where a board of w by h goes. UIParent units, the origin at the TOP LEFT of the screen, y growing
--- downward. obstacles: { { x, y, w, h }, ... }; prefer: { x, y }, the wished top left corner (nil: centred, a third of
--- the way down). The nearest spot to it that touches nothing, inside the screen; of two as near, the one with the
--- smaller move up or down. clean is false when there is none (then the least covered spot, the nearest of those) and
--- for sizes that are none (nil, zero, secret: then the wished corner, inside the screen).
function M.FreeSpot(w, h, screenW, screenH, obstacles, prefer)
  w, h, screenW, screenH = plainSize(w), plainSize(h), plainSize(screenW), plainSize(screenH)
  local usable = w and h and screenW and screenH and true or false
  w, h, screenW, screenH = w or 0, h or 0, screenW or 0, screenH or 0
  local lo = M.SPOT_MARGIN
  local hiX, hiY = math.max(lo, screenW - w - lo), math.max(lo, screenH - h - lo)
  if type(prefer) ~= "table" then prefer = {} end
  local px = plainNumber(prefer[1]) or floor((screenW - w) / 2)
  local py = plainNumber(prefer[2]) or floor(screenH / 3)
  px, py = math.max(lo, math.min(hiX, px)), math.max(lo, math.min(hiY, py))
  if not usable then return px, py, false end

  local rects = grownRects(obstacles)
  if overlapArea(rects, px, py, w, h) == 0 then return px, py, true end
  local xs, ys = spotsAlong(px, lo, hiX), spotsAlong(py, lo, hiY)
  local cx, cy, cd, cv                 -- the nearest clean spot
  local lx, ly, la, ld, lv             -- the least covered one, wanted only while none is clean
  for _, y in ipairs(ys) do
    local v = abs(y - py)
    for _, x in ipairs(xs) do
      local d = (x - px) * (x - px) + v * v
      if nearer(d, v, cd, cv) then
        local area = overlapArea(rects, x, y, w, h)
        if area == 0 then
          cx, cy, cd, cv = x, y, d, v
        elseif not cd and (not la or area < la - EPS or (area <= la + EPS and nearer(d, v, ld, lv))) then
          lx, ly, la, ld, lv = x, y, area, d, v
        end
      end
    end
  end
  if cd then return cx, cy, true end
  return lx, ly, false
end

---------------------------------------------------------------------------
-- Visibility (§6.1): combat show / fade / hide, instances, only while a run is open, fade until moused over
---------------------------------------------------------------------------

--- shown (bool), alpha. state = { combat, instance, runOpen, mouseOver, editing }.
--- The third value says why a board is hidden: "off" (the player hid it), "runOnly", "instance" or "combat" (its
--- rules; the Boards tab names them, HC-68). state.peek (Show now, or its row hovered in the Boards tab) shows a board
--- whatever its rules, at full alpha, even one that is off.
function M.Visibility(board, state)
  if state.peek then return true, 1 end
  if state.editOwn then return true, 1 end       -- (v8) edited on its own: on screen meanwhile, even "Only here"
  if not board.shown then return false, 1, "off" end
  if state.editing then return true, 1 end
  local show = board.show or defaultShow()
  if show.runOnly and not state.runOpen then return false, 1, "runOnly" end
  if show.instance == "hide" and state.instance then return false, 1, "instance" end
  -- (0.5.0, the user: "the fade adjustment (say, in combat) should always apply half opacity based on the current
  -- opacity") the board's own opacity, halved once when it fades (in combat, or until the mouse is over it)
  local alpha = M.BoardAlpha(board)
  local fade = false
  if state.combat then
    if show.combat == "hide" then return false, 1, "combat" end
    if show.combat == "fade" then fade = true end
  end
  if show.mouseoverFade and not state.mouseOver then fade = true end
  if fade then alpha = alpha * M.FADE end
  return true, alpha
end

--- Does the board show a reading that ticks (HC-90: a countdown, whose value moves with the clock alone)?
function M.BoardTicks(board)
  for _, t in ipairs(board and board.tiles or {}) do
    local r = t.kind == "reading" and not offHud(t) and ns.readings[t.reading]
    if r and r.ticks then return true end
  end
  return false
end

--- Seconds between redraws: 0.5 s while the board's clock runs (its control row or strip shows it: its timer, or the
--- session's on a session board), else 5 s; at most 1 s while it shows a ticking reading (HC-90). Hidden boards have
--- no ticker at all.
function M.TickRate(board, running)
  if running and M.BoardClock(board) then return 0.5 end
  if M.BoardTicks(board) then return 1 end
  return 5
end

---------------------------------------------------------------------------
-- The hero's comparison line: "vs your average here" from the run list (HC's own saved runs, history-free)
---------------------------------------------------------------------------

M.COMPARE_MIN_RUNS = 3

--- Average of a run reading (with a calc: nil for its default) over past runs whose main zone is `zone` (nil when
--- fewer than COMPARE_MIN_RUNS).
function M.ZoneAverage(readingId, zone, runs, calc)
  local r = ns.readings[readingId]
  if not (r and r.scopeSet.run and zone) then return nil end
  runs = runs or HC:Bookmarks({ character = "current", limit = 200 })
  local sum, n = 0, 0
  for _, rec in ipairs(runs) do
    if rec.mainZone == zone and (rec.activeSeconds or 0) >= ns.RATE_SETTLE then
      local v = ns.Widgets and ns.Widgets.RecordReading(r, rec, calc)
      if type(v) == "number" then sum = sum + v; n = n + 1 end
    end
  end
  if n < M.COMPARE_MIN_RUNS then return nil end
  return sum / n, n
end

--- "+18% vs your average here" (green, or red when below), from a value and an average; nil when either is missing
--- or the average 0. Plain ASCII signs: the game's default fonts lack arrow glyphs (only Latin-1 is safe).
function M.PctText(pct)
  local up = pct >= 0
  return format("%s%s%d%%|r", up and "|cff60ff60" or "|cffff6060", up and "+" or "-", floor(abs(pct) + 0.5))
end

function M.CompareText(v, avg)
  if type(v) ~= "number" or type(avg) ~= "number" or avg == 0 then return nil end
  local pct = (v - avg) / abs(avg) * 100
  return M.PctText(pct) .. " vs your average here", pct
end

---------------------------------------------------------------------------
-- Mini strip (§6.3): "● 1g 9s/h  ▲18%  12:48"
---------------------------------------------------------------------------

--- The tile a board's strip and flyout headline show: its first Big tile (the hero; 0.5.0: Big or Big, half width),
--- else its first reading.
function M.HeroIndex(board)
  local first
  for i, t in ipairs(board.tiles) do
    if t.kind == "reading" and not offHud(t) then
      if t.size == "large" or t.size == "largeHalf" then return i end
      first = first or i
    end
  end
  return first
end

--- Sparkline values for a reading's counter: `n` buckets of `seconds` each, oldest first, from the in-memory
--- rate window (liveRate counters only, never storage). Fills `out` (reused) and returns it, or nil.
function M.Sparkline(readingId, n, seconds, out)
  local r = ns.readings[readingId]
  local c = r and r.counter and ns.counters[r.counter]
  if not (c and c.rate) then return nil end
  out = out or {}
  local prev = 0
  local vals = {}
  for k = 1, n do
    local _, sum = c.rate:Rate(k * seconds)
    vals[k] = (sum or 0) - prev
    prev = sum or 0
  end
  -- vals[1] is the newest bucket: reverse into out
  for k = 1, n do out[k] = vals[n - k + 1] end
  return out
end

--- The hero's sparkline from the recent rate (HC-52): the tile's counter's rate at each of the last active minutes,
--- over the tile's window (the board's timer, the session or the dungeon run). Fills `out` (reused); nil when that
--- window has fewer than two samples yet (then the old per-minute gains, M.Sparkline). `n` values, oldest first;
--- minutes not sampled yet are 0 on the left.
local samplesBuf = {}
function M.RecentSparkline(tile, board, n, out)
  local r = ns.readings[tile.reading]
  if not (r and r.counter) then return nil end            -- (HC-86: an account tile's window keeps samples too)
  local w = M.TileWindow(tile, board)
  if not w and tile.scope ~= "timer" then w = ns.ClockWindow(tile.scope) end   -- (HC-91) the dungeon run, the session
  if not w then return nil end
  local s = ns.Win.RecentSamples(w, r.counter, samplesBuf)
  if not s then return nil end
  local k = #s
  for i = 1, n do
    local j = k - n + i
    out[i] = j >= 1 and s[j] or 0
  end
  for i = n + 1, #out do out[i] = nil end
  return out
end

--- Bar heights for a sparkline (drawn as textures: the game's fonts lack block glyphs), scaled to the largest
--- bucket; an empty bucket keeps a 1 px stub so the line reads as a line. Fills `out` (reused) and returns it.
function M.SparkHeights(vals, maxH, out)
  out = out or {}
  if not vals then return out end
  local maxv = 0
  for _, v in ipairs(vals) do if v > maxv then maxv = v end end
  for i, v in ipairs(vals) do
    local h = maxv > 0 and floor(v / maxv * maxH + 0.5) or 0
    if h < 1 then h = 1 end
    out[i] = h
  end
  return out
end

--- A tile's title: its own name, else the reading's.
function M.TileTitle(tile)
  local r = ns.readings[tile.reading]
  return tile.name or (r and ns.ReadingTitle(r, tile.arg, M.TileCalc(tile))) or tostring(tile.reading)
end

--- A tile's label: its title, with the scope when it isn't the board's ("Gold/h · session" on a board on its timer;
--- the board shows its clock or scope once, HC-41, HC-55), ", account" / "· account" for the whole account, and
--- "(since 14:02)" when its member was counted only from then (M.LateSince). (0.7.4, the user: "for readings that don't
--- make sense to have a history (like char stats), we shouldn't display scope: now on the tile") No scope word for a
--- reading with one scope: there is nothing to tell apart.
local SCOPE_WORD = { timer = "timer", run = "run", session = "session", fight = "fight", pull = "pull", today = "today",
  week = "week", month = "month", year = "year", lifetime = "lifetime", now = "now" }
M.SCOPE_WORD = SCOPE_WORD
function M.TileLabel(tile, board)
  if tile.kind ~= "reading" then return tile.text or "" end
  local bs = M.BoardScope(board or M.BoardOf(tile))
  local r = ns.readings[tile.reading]
  local single = r and #r.scopes <= 1
  local word = not single and tile.scope ~= bs and (SCOPE_WORD[tile.scope] or tostring(tile.scope)) or nil
  if tile.who == "account" then word = word and (word .. ", account") or "account" end
  local s = M.TileTitle(tile)
  local since = M.LateSince(tile, board)
  if since then s = s .. " (since " .. ns.wow.date("%H:%M", since) .. ")" end
  if word then s = s .. " \194\183 " .. word end
  return s
end

--- value, text, settled, state, note, quality for a reading tile; "needs Farmer"-style text when its pack isn't
--- loaded. board: the tile's board when the caller knows it. calc: another calc than the tile's (the trend badge).
--- quality (HC-88): a table to fill with the value's quality (nil: none asked for).
function M.TileValue(tile, board, calc, quality)
  if quality then for k in pairs(quality) do quality[k] = nil end end
  if not ns.readings[tile.reading] then return nil, "needs " .. (tostring(tile.reading):match("^([^:]+):") or "a pack"), true, "missing" end
  local w = M.TileWindow(tile, board)
  calc = calc or tile.calc
  local own = M.OwnTarget(tile)          -- (HC-96) Time to target counts down to it
  if w then return ns.ReadingOver(tile.reading, w, tile.arg, tile.who, calc, quality, own) end
  local o = optsBuf
  o.arg, o.who, o.calc, o.quality, o.target = tile.arg, tile.who, calc, quality, own
  local v, t, settled, st, note, q = HC:Reading(tile.reading, tile.scope, o)
  o.quality = nil
  return v, t, settled, st, note, q
end

--- (HC-96) What a Time to target tile counts down: gap (target - value), its text, and the pace's text ("450/h";
--- a level's: its change over the period). nil when there is no target.
function M.TargetGap(tile, board)
  local r = ns.readings[tile.reading]
  if not r then return nil end
  local own = M.OwnTarget(tile)
  local gap, holder
  if own then
    local v = M.TileValue(tile, board, "total")
    if type(v) ~= "number" then return nil end
    gap, holder = own - v, r
  else
    local t, tgt = ns.NaturalTarget(r, tile.arg, tile.who)
    if not t then return nil end
    local v = HC:Reading(t.id, t.readScope, { arg = t.param and tile.arg or nil })
    if type(v) ~= "number" then return nil end
    gap, holder = tgt - v, t
  end
  local pace
  if ns.IsStockReading(r) then
    local _, ct = M.TileValue(tile, board, "change")
    pace = format(ns.L["%s over the period"], ct or "?")
  else
    local _, pt = M.TileValue(tile, board, M.TileCalc(tile) == "toTargetRecent" and "recent" or "perHour")
    pace = pt
  end
  return gap, ns.FormatValue(holder.formatter, math.max(0, gap)), pace
end

--- The target the player typed for the tile (a number in the reading's units), or nil.
function M.OwnTarget(tile)
  if type(tile.target) == "number" and tile.target > 0 then return tile.target end
  return nil
end

--- (HC-88) The HUD's presenter of a value's quality: what goes before the value ("~" for an estimate: the game's
--- fonts have no "approximately" sign) and after the label ("as of 2 h ago"). Settling and stale stay the value's
--- grey and the pack's word (Boards.lua), "since 14:02" stays in the label (M.TileLabel).
function M.QualityMarks(q)
  if not q then return "", "" end
  local prefix = q.estimate and "~" or ""
  local suffix = q.asOf and (ns.L["as of"] .. " " .. ns.AgoText(q.asOf)) or ""
  return prefix, suffix
end

---------------------------------------------------------------------------
-- How a tile's number is made (0.5.0, G2 and G3; DESIGN §17.16): what it counts, from which counters, whose, over
-- when, the sum, filters, target, the tracker, and every estimate in plain words. One reused list; a caller draws it
-- (the window's panel, the HUD's tooltip, the Explorer's tile details).
---------------------------------------------------------------------------

local explainBuf = {}
local qualityBuf = {}

local function clockAt(t)
  if type(t) ~= "number" then return "?" end
  local d = rawget(_G, "date")
  return d and d("%H:%M", t) or tostring(t)
end

--- Lines { label, text, warn } explaining tile's value on board (nil when it isn't a reading tile). `out` is reused.
function M.Explain(tile, board, out)
  out = out or explainBuf
  for i = #out, 1, -1 do out[i] = nil end
  local function add(label, text, warn) if text and text ~= "" then out[#out + 1] = { label = label, text = text, warn = warn } end end
  if not tile or tile.kind ~= "reading" then return out end
  local r = ns.readings[tile.reading]
  local quality = qualityBuf
  local _, t, settled, st, note = M.TileValue(tile, board, nil, quality)
  local L = ns.L
  out.title, out.value = M.TileLabel(tile, board), (quality.estimate and "~" or "") .. (t or "")
  if not r then
    add(L["What"], format(L["A number from %s, which is not loaded."], tostring(tile.reading):match("^([^:]+):") or "a pack"), true)
    return out
  end
  add(L["What"], r.description)
  -- where it comes from
  local function ctitle(id) local c = id and ns.counters[id]; return c and c.title or id end
  if r.compute then
    local ins = {}
    for _, id in ipairs(r.inputs or {}) do local x = ns.readings[id]; ins[#ins + 1] = x and x.title or id end
    add(L["Counted from"], #ins > 0 and format(L["Worked out from: %s"], table.concat(ins, ", ")) or L["Worked out by its pack"])
  elseif r.live or not r.counter then
    add(L["Counted from"], L["Read from the game, live"])
  elseif r.minus then
    add(L["Counted from"], format(L["%s less %s"], ctitle(r.counter), ctitle(r.minus)))
  else
    add(L["Counted from"], ctitle(r.counter))
  end
  add(L["Whose"], tile.who == "account" and L["the whole account"] or L["this character"])
  -- over when
  local w = M.TileWindow(tile, board)
  local active
  if w then
    active = Win.Active(w)
    add(L["Period"], format(L["the board's timer: since %s, active %s, paused %s"], clockAt(w.start), U.duration(active),
      U.duration(w.pausedSeconds or 0)))
  elseif tile.scope == "run" then
    -- (HC-101 P4) the dungeon run, from the timeline: the one going on, or the last one
    local sw = ns.Marks and ns.Marks.SpanWindow("run")
    active = sw and Win.Active(sw) or nil
    local name = ns.Marks and ns.Marks.RunName() or L["a dungeon"]
    add(L["Period"], sw and format(sw.state == "running" and L["this run (%s): since %s, active %s"]
      or L["the last run (%s): from %s, active %s"], name, clockAt(sw.start), U.duration(active or 0)) or L["no run yet"])
  elseif tile.scope == "session" then
    local s = ns.Session and ns.Session()
    active = s and Win.Active(s) or nil
    add(L["Period"], s and format(L["this session: since %s, active %s"], clockAt(s.start), U.duration(active or 0)) or L["this session"])
  elseif tile.scope == "fight" or tile.scope == "pull" then
    -- (HC-101 P2) from the timeline: the fight going on or the last one; the pull, from a fight's start to the next
    local sw = ns.Marks and ns.Marks.SpanWindow(tile.scope)
    active = sw and Win.Active(sw) or nil
    local what = tile.scope == "fight" and (sw and sw.state == "running" and L["this fight"] or L["the last fight"])
      or (sw and sw.state == "running" and L["this pull"] or L["the last pull"])
    add(L["Period"], sw and format(L["%s: since %s, active %s"], what, clockAt(sw.start), U.duration(active or 0))
      or L["no fight yet"])
  elseif tile.scope == "now" then
    add(L["Period"], L["now: the latest value"])
  else
    add(L["Period"], format(L["%s, from your history"], L[tile.scope] or tostring(tile.scope)))
  end
  -- the sum
  local calc = M.TileCalc(tile)
  if st and st ~= "stale" then
    add(L["The number"], format(L["Not shown now: %s"], t or st), true)
  elseif calc == "perHour" then
    local tv, tt = M.TileValue(tile, board, "total")
    if type(tv) == "number" and active and active > 0 then
      add(L["The number"], format(L["%s over %s active = %s an hour"], tt or "?", U.duration(active), t or "?"))
    else
      add(L["The number"], format(L["%s in all; %s an active hour"], tt or "?", t or "?"))
    end
  elseif calc == "recent" then
    add(L["The number"], format(L["%s an hour at your pace now"], t or "?"))
  elseif calc == "trend" then
    local _, rt = M.TileValue(tile, board, "recent")
    local _, pt = M.TileValue(tile, board, "perHour")
    add(L["The number"], format(L["now %s against %s on average: %s (within 10%% reads 'on pace')"], rt or "?", pt or "?", t or "?"))
  elseif calc == "change" then
    -- (HC-96) the level now against the level when the period began
    local _, nt = M.TileValue(tile, board, "total")
    add(L["The number"], format(L["%s now: %s since the period began"], nt or "?", t or "?"))
  elseif ns.TO_TARGET[calc] then
    -- (HC-96) what is left, at which pace
    local gap, gapText, pace = M.TargetGap(tile, board)
    if gap and gap <= 0 then
      add(L["The number"], L["The target is reached."])
    else
      add(L["The number"], format(L["%s to go at %s: %s"], gapText or "?", pace or "?", t or "?"))
    end
    if settled ~= false and not st and t == "-" and gap and gap > 0 then
      add(L["Note"], L["No time: at this pace it isn't getting any closer."], true)
    end
  else
    add(L["The number"], format(L["%s over the period"], t or "?"))
  end
  if tile.arg ~= nil and r.param then add(L["Only"], ns.MemberLabel(r, tile.arg)) end
  local frac, ptext = M.Progress(tile, board)
  if frac then add(L["Toward"], format("%s (%d%%)", ptext or "", floor(frac * 100 + 0.5))) end
  local tv, ts = M.TrendBadge(tile, board)
  if tv then add(L["Pace"], ns.TrendText(tv) .. (ts == "flat" and "" or "")) end
  local tr = r.tracker and HC:GetTracker(r.tracker)
  if tr then
    add(L["Tracker"], tr.on and format(L["%s: counting, %s history"], tr.title, (tr.history or "no"):lower())
      or format(L["%s: off, this number is frozen"], tr.title), not tr.on)
  end
  -- estimates, said plainly
  if settled == false and (calc == "perHour" or calc == "recent" or calc == "trend") then
    add(L["Note"], L["Under 5 active minutes (or too few gains): this rate still swings."], true)
  end
  if settled == false and ns.TO_TARGET[calc] then
    add(L["Note"], L["Under 5 active minutes (or too few gains): the pace still swings, so no time is given yet."], true)
  end
  if calc == "recent" or calc == "toTargetRecent" then
    add(L["Note"], L["Recent weighs the last 5 minutes as half of it: a big gain lifts it for about 20 minutes."], true)
  end
  local late = M.LateSince(tile, board)
  if late then add(L["Note"], format(L["Counted since %s, not since the period began."], clockAt(late)), true) end
  if st == "stale" then
    add(L["Note"], note and format(L["%s: the last value read before."], note) or L["The game hides this now: it is the last value read."], true)
  end
  if st == "coarser" then
    -- (HC-87) history is on; a long list or a crossed breakdown keeps no days
    add(L["Note"], format(L["History is on, but this list is %s: a long list (every item, every route, a breakdown by zone) "
      .. "keeps no days. Pick a longer scope, or Detailed history for its tracker."], L[ns.KeptText(note)]), true)
  end
  -- (HC-88) the value's quality, a line each
  if quality.estimate then
    local c = r.counter and ns.counters[r.counter]
    local why = c and c.feasibility and c.feasibility.note
    if quality.estimateWhy == "counter" then
      add(L["Estimate"], why and format(L["This number is an estimate: %s."], why) or L["This number is an estimate."], true)
    elseif quality.estimateShare then
      add(L["Estimate"], format(L["About %d%% of it is estimated%s."], math.max(1, floor(quality.estimateShare * 100 + 0.5)),
        why and (": " .. why) or ""), true)
    else
      add(L["Estimate"], why and format(L["Part of it is estimated: %s."], why) or L["Part of it is estimated."], true)
    end
  end
  if quality.asOf then
    add(L["Note"], format(L["As of %s (%s): read at an earlier login, not since."], ns.AgoText(quality.asOf), clockAt(quality.asOf)), true)
  end
  if tile.who == "account" then
    if tile.scope == "now" then
      add(L["Note"], L["The sum of what each character last had when it logged out."], true)
    elseif quality.partial or not ns.CLOCK_SCOPES[tile.scope] then
      add(L["Note"], L["Characters without history for this period are not in it."], true)
    end
  end
  -- (HC-88, intent 6) a counter whose verdict isn't plain: said where the number is explained
  local c = r.counter and ns.counters[r.counter]
  local feas = c and c.feasibility
  if feas and (feas.status == "degraded" or feas.status == "unverified") then
    add(L["Note"], format(feas.status == "degraded" and L["Counted with known gaps%s."] or L["Not yet confirmed in game%s."],
      feas.note and (": " .. feas.note) or ""), true)
  end
  return out
end

--- (Sword Coast step 13) Where a tile's number comes from: the rows of ns.ReadingParts over the tile's own window,
--- member and calc, or for a mix of members with none of those, its parts and what they add up to. nil when there
--- is nothing to show but the number. A new list each call (the note asks once a second while it is open).
function M.TileParts(tile, board)
  if not tile or tile.kind ~= "reading" then return nil end
  local r = ns.readings[tile.reading]
  if not r then return nil end
  local w = M.TileWindow(tile, board)
  local rows = ns.ReadingParts(tile.reading, w and "timer" or tile.scope, w, tile.arg, tile.who, M.TileCalc(tile))
  if rows or M.TileDisplay(tile) ~= "mix" then return rows end
  local parts, total = M.MixParts(tile, board)
  if not parts or #parts < 2 then return nil end
  rows = {}
  for _, p in ipairs(parts) do
    rows[#rows + 1] = { label = p.label, value = p.v, text = ns.FormatValue(r.formatter, p.v), kind = "part" }
  end
  rows[#rows + 1] = { label = ns.L["In all"], value = total, text = ns.FormatValue(r.formatter, total), kind = "total" }
  return rows
end

---------------------------------------------------------------------------
-- The odometer and the mix (HC-63)
---------------------------------------------------------------------------

M.ODO_MIN, M.ODO_MAX = 6, 9          -- wheels: at least 6 (zeros in front), at most 9 (past that: the text)

--- The odometer's wheels for a value: a string of digits, zero-padded to M.ODO_MIN; nil when it can't be shown on
--- wheels (no value, negative, or more than M.ODO_MAX digits).
function M.OdometerDigits(v)
  if type(v) ~= "number" or v < 0 or v ~= v then return nil end
  local s = format("%.0f", floor(v))
  if #s > M.ODO_MAX then return nil end
  if #s < M.ODO_MIN then s = string.rep("0", M.ODO_MIN - #s) .. s end
  return s
end

--- The unit the odometer writes after its wheels: "yd" for a distance, else none.
function M.OdometerUnit(tile)
  local r = ns.readings[tile.reading]
  return r and r.formatter == "distance" and "yd" or nil
end

M.MIX_PARTS = 5                      -- the largest parts, then "other"
local singles = {}                   -- member -> { member }: a one-member set, reused at every redraw
local mixBuf = {}

--- The mix's parts over the tile's scope, largest first: { { arg, label, v, frac }, ... } (at most M.MIX_PARTS, the
--- rest summed as one part with arg = false), and the total. Members: the tile's set (a set reading), else the
--- members counted so far. Parts at 0 are left out; nil when nothing counts yet. The returned table is reused.
function M.MixParts(tile, board)
  local r = ns.readings[tile.reading]
  if not smallEnum(r) then return nil end
  local members = {}
  if r.param.multi then
    members = M.TileSet(tile) or {}
  else
    for _, c in ipairs(M.MemberChoices(tile.reading, true)) do members[#members + 1] = c.arg end
  end
  local saved, savedCalc = tile.arg, tile.calc
  tile.calc = nil
  for i = #mixBuf, 1, -1 do mixBuf[i] = nil end
  local total = 0
  for _, m in ipairs(members) do
    local arg = m
    if r.param.multi then
      arg = singles[m]
      if not arg then arg = { m }; singles[m] = arg end
    end
    tile.arg = arg
    local v = M.TileValue(tile, board, "total")
    if type(v) == "number" and v > 0 then
      mixBuf[#mixBuf + 1] = { arg = m, label = ns.MemberLabel(r, m), v = v }
      total = total + v
    end
  end
  tile.arg, tile.calc = saved, savedCalc
  if total <= 0 then return nil end
  table.sort(mixBuf, function(a, b)
    if a.v ~= b.v then return a.v > b.v end
    return tostring(a.arg) < tostring(b.arg)
  end)
  if #mixBuf > M.MIX_PARTS + 1 then
    local rest = 0
    for i = #mixBuf, M.MIX_PARTS + 1, -1 do rest = rest + mixBuf[i].v; mixBuf[i] = nil end
    mixBuf[#mixBuf + 1] = { arg = false, label = "other", v = rest }
  end
  for _, p in ipairs(mixBuf) do p.frac = p.v / total end
  return mixBuf, total
end

---------------------------------------------------------------------------
-- Readings with a parameter (DESIGN 16.4, HC-31): the tile is the instance; tile.arg is the member it shows.
---------------------------------------------------------------------------

M.MEMBER_CHOICES = 40

--- Change a tile's argument. On the board's timer it shows the new member over the board's period (a big
--- dimension's member nothing kept before: from now, "since").
function M.SetArg(tile, arg, board)
  if tile.kind ~= "reading" then return false end
  local r = ns.readings[tile.reading]
  if r and r.param and r.param.multi and type(arg) == "table" then
    -- (HC-60) a set, kept sorted; the reading's default (or every listed member, when that is the default) is nil
    arg = ns.NormalizeSet(arg)
    if #arg == 0 then return false end
    local p = r.param
    if ns.SameSet(arg, p.defaultSet) or (not p.defaultSet and p.members and ns.SameSet(arg, ns.NormalizeSet(p.members))) then
      arg = nil
    end
  end
  tile.arg = arg
  M.FitCalc(tile)        -- (a set of some kinds has no recent rate: everything has)
  board = board or M.BoardOf(tile)
  if ns.ready and board and M.TileWindow(tile, board) then watchTiles(board) end
  return true
end

--- Members a picker can offer for a reading's parameter: { { arg, label }, ... } sorted by label, at most
--- MEMBER_CHOICES (more = true when there are more; `all`: no limit). From this character's counter total (works with
--- history off) and from storage when the counter keeps history.
function M.MemberChoices(readingId, all)
  local r = ns.readings[readingId]
  local out = {}
  if r and r.param and r.param.members and not r.param.multi then
    -- (2026-11-24) a fixed list of members (a spell school, a resistance): in the reading's order
    for _, k in ipairs(r.param.members) do out[#out + 1] = { arg = k, label = ns.MemberLabel(r, k) } end
    return out, false
  end
  if not (r and r.param and r.counter) then return out, false end
  local keys = ns.TotalMembers(r.counter, r.param.dim)
  local c = ns.counters[r.counter]
  local big = false
  for _, d in ipairs(c and c.bigDims or {}) do if d == r.param.dim then big = true end end
  -- (a big dimension's stored members can be thousands: its picker offers the recent ones instead, RecentChoices)
  if c and c.h and not big and ns.db and ns.db.Members then
    for _, k in ipairs(ns.db:Members(r.counter, r.param.dim) or {}) do
      local seen = false
      for i = 1, #keys do if keys[i] == k then seen = true; break end end
      if not seen then keys[#keys + 1] = k end
    end
  end
  for _, k in ipairs(keys) do out[#out + 1] = { arg = k, label = ns.MemberLabel(r, k) } end
  table.sort(out, function(a, b)
    if a.label ~= b.label then return a.label < b.label end
    return tostring(a.arg) < tostring(b.arg)
  end)
  if all then return out, false end
  local more = #out > M.MEMBER_CHOICES
  while #out > M.MEMBER_CHOICES do table.remove(out) end
  return out, more
end

---------------------------------------------------------------------------
-- A tile's filter (HC-60): a reading with param.multi sums a set of members; the tile keeps the set in tile.arg
-- (nil: the reading's default). Small dimensions only.
---------------------------------------------------------------------------

--- (2026-11-24) Does the tile read part of its counter: one member, or a set of some kinds (its own or the reading's
--- default)? Gold in reading every source is the whole counter: it keeps the sparkline and "vs your average here".
function M.ReadsPart(tile)
  if tile.arg ~= nil then return true end
  local r = tile.kind == "reading" and ns.readings[tile.reading]
  return r and r.param and r.param.multi and ns.ReadingSet(r, nil) ~= nil or false
end

--- Does the tile show a set reading?
function M.HasSet(tile)
  local r = tile and tile.kind == "reading" and ns.readings[tile.reading]
  return r and r.param and r.param.multi and true or false
end

--- The members the tile's checklist offers, in the reading's order (its param.members), else the ones counted so
--- far: { { arg, label }, ... }.
function M.SetChoices(readingId)
  local r = ns.readings[readingId]
  if not (r and r.param and r.param.multi) then return {} end
  if not r.param.members then return (M.MemberChoices(readingId, true)) end
  local out = {}
  for _, m in ipairs(r.param.members) do out[#out + 1] = { arg = m, label = ns.MemberLabel(r, m) } end
  return out
end

--- The members the tile reads now, as a set: its own, the reading's default, or every choice (everything).
function M.TileSet(tile)
  local r = ns.readings[tile.reading]
  if not (r and r.param and r.param.multi) then return nil end
  local set = ns.ReadingSet(r, tile.arg)
  if set then return set end
  local all = {}
  for _, c in ipairs(M.SetChoices(tile.reading)) do all[#all + 1] = c.arg end
  return ns.NormalizeSet(all)
end

--- Tick or untick one member of the tile's set. The last member stays (false): an empty filter counts nothing.
function M.ToggleMember(tile, member, board)
  local cur = M.TileSet(tile)
  if not cur then return false end
  local next, had = {}, false
  for _, m in ipairs(cur) do
    if m == member then had = true else next[#next + 1] = m end
  end
  if not had then next[#next + 1] = member end
  if #next == 0 then return false end
  return M.SetArg(tile, next, board)
end

---------------------------------------------------------------------------
-- Pickers (DESIGN 16.4, HC-34): what the player chooses from instead of typing an id.
---------------------------------------------------------------------------

M.FLAT_CHOICES = 20      -- a faction list up to this long is one menu; longer ones open by group

--- The members of a big dimension written last on this character, newest first: { { arg, label }, ... }
--- ("recently looted" for an item reading). Members a tile already watches come after them.
function M.RecentChoices(readingId)
  local r = ns.readings[readingId]
  local out = {}
  if not (r and r.param and r.counter) then return out end
  local keys = ns.RecentMembers(r.counter, r.param.dim)
  for _, k in ipairs(ns.TotalMembers(r.counter, r.param.dim)) do
    local seen = false
    for i = 1, #keys do if keys[i] == k then seen = true; break end end
    if not seen then keys[#keys + 1] = k end
  end
  for _, k in ipairs(keys) do out[#out + 1] = { arg = k, label = ns.MemberLabel(r, k) } end
  return out
end

--- (0.7.4-beta2, HC-119) How many of a counter's stored members the item picker offers: storage can hold thousands.
M.ITEM_CANDIDATES = 300

--- What the item picker suggests for an item reading: { { id, from = "recent" | "counted" | "bags" | "equipped",
--- count = how many are in the bags, or nil }, ... }, each item once, under the first source that has it: written last
--- on this character, stored with the counter's history (newest first, at most ITEM_CANDIDATES), in the bags, worn.
function M.ItemCandidates(readingId)
  local out, rows = {}, {}
  local function add(id, from, count)
    if type(id) ~= "number" then return false end
    local row = rows[id]
    if row then
      row.count = row.count or count
      return false
    end
    row = { id = id, from = from, count = count }
    rows[id] = row
    out[#out + 1] = row
    return true
  end
  for _, c in ipairs(M.RecentChoices(readingId)) do add(c.arg, "recent") end
  local r = ns.readings[readingId]
  local c = r and r.param and r.counter and ns.counters[r.counter]
  if c and c.h and ns.db and ns.db.Members then
    local stored = ns.db:Members(r.counter, r.param.dim) or {}
    local n = 0
    for i = #stored, 1, -1 do                           -- (kept in the order first seen: the newest are the last)
      if n >= M.ITEM_CANDIDATES then break end
      if add(stored[i], "counted") then n = n + 1 end
    end
  end
  for _, b in ipairs(ns.wow.bagItems()) do add(b.id, "bags", b.count) end
  for _, id in ipairs(ns.wow.equippedItems()) do add(id, "equipped") end
  return out
end

-- where `text` is in `name`: 1 at its start, 2 at the start of a word, 3 inside one, nil nowhere
local WORD_BREAK = { [" "] = true, ["-"] = true, ["("] = true, ["["] = true }
local function matchRank(name, text)
  local rank
  local at = name:find(text, 1, true)
  while at do
    if at == 1 then return 1 end
    if WORD_BREAK[name:sub(at - 1, at - 1)] then return 2 end
    rank = 3
    at = name:find(text, at + 1, true)
  end
  return rank
end

--- The candidates (M.ItemCandidates) a typed text means, best first, at most `limit` (8): { { id, name, from, count },
--- ... }. A name that starts with the text, then one with a word that does, then one that holds it; ties keep the
--- candidates' order. No text: the first ones. A number is an item id too: its row comes first, from = "id", whether
--- or not it is a candidate. nameOf(id) gives a name, or nil while the game has not loaded it: such an item is listed
--- as "Item 123" when nothing is typed, and never matched. Pure: no call to the game.
function M.MatchItems(candidates, text, nameOf, limit)
  limit = limit or 8
  text = type(text) == "string" and text:match("^%s*(.-)%s*$") or ""
  local out = {}
  if text == "" then
    for _, c in ipairs(candidates) do
      if #out >= limit then break end
      out[#out + 1] = { id = c.id, name = nameOf(c.id) or ("Item " .. tostring(c.id)), from = c.from, count = c.count }
    end
    return out
  end
  local typed = text:match("^%d+$") and tonumber(text)
  if typed and limit > 0 then out[1] = { id = typed, name = nameOf(typed), from = "id" } end
  -- (Lua 5.1 lowers the case of plain letters only: an accented capital matches as it is typed)
  local low = text:lower()
  local found = { {}, {}, {} }
  for _, c in ipairs(candidates) do
    local name = c.id ~= typed and nameOf(c.id)
    if name then
      local rank = math.min(matchRank(name, text) or 4, matchRank(name:lower(), low) or 4)
      local list = found[rank]
      if list then list[#list + 1] = { id = c.id, name = name, from = c.from, count = c.count } end
    end
  end
  for _, list in ipairs(found) do
    for _, row in ipairs(list) do
      if #out >= limit then return out end
      out[#out + 1] = row
    end
  end
  return out
end

--- The factions the game's reputation panel lists, for a faction reading: groups in the panel's order,
--- { { name = header or nil, list = { { arg = factionID, label = name }, ... } }, ... }, and their total. Members
--- counted so far that the panel doesn't list (a collapsed header, a faction keyed by name) come last, under
--- name = false. Empty without a faction API: the caller falls back to the members known so far.
function M.FactionChoices(readingId)
  local groups, byName, n, listed = {}, {}, 0, {}
  for _, f in ipairs(ns.wow.factions()) do
    if not listed[f.id] then
      listed[f.id] = true
      local key = f.group or ""
      local g = byName[key]
      if not g then g = { name = f.group, list = {} }; byName[key] = g; groups[#groups + 1] = g end
      g.list[#g.list + 1] = { arg = f.id, label = f.name }
      n = n + 1
    end
  end
  if n == 0 then return groups, 0 end
  local rest = {}
  for _, c in ipairs((M.MemberChoices(readingId))) do
    if not listed[c.arg] then rest[#rest + 1] = c end
  end
  if #rest > 0 then groups[#groups + 1] = { name = false, list = rest }; n = n + #rest end
  return groups, n
end

--- (HC-71) The character's skill lines for a skill reading, by the skill panel's headers, narrowed by the reading's
--- param.filter: { { name = header or nil, list = { { arg = skillLineID, label = name }, ... } }, ... }, and their
--- total. Lines under a header the player collapsed aren't listed by the game's fallback list.
function M.SkillChoices(readingId)
  local r = ns.readings[readingId]
  local groups, byName, n = {}, {}, 0
  local filter = r and r.param and r.param.filter
  for _, line in ipairs(ns.wow.skillLines()) do
    local keep = true
    if filter then
      local ok, yes = pcall(filter, line)
      keep = ok and yes and true or false
    end
    if keep then
      local key = line.group or ""
      local g = byName[key]
      if not g then g = { name = line.group, list = {} }; byName[key] = g; groups[#groups + 1] = g end
      g.list[#g.list + 1] = { arg = line.id, label = line.name }
      n = n + 1
    end
  end
  return groups, n
end

--- The readings that take an item (param.type "item"), in display order: what an item dropped on a board can
--- become.
function M.ItemReadings()
  local out = {}
  for _, rid in ipairs(ns.allReadingOrder) do
    local r = ns.readings[rid]
    if r.param and r.param.type == "item" then out[#out + 1] = rid end
  end
  return out
end

--- What dropping item `id` on a board offers: { { text, tile = the tile to change, or reading = id to add }, ... }.
--- Dropped on a tile that takes an item: "show it there" comes first.
function M.DropChoices(_board, tile, id)
  local out = {}
  local tr = tile and tile.kind == "reading" and ns.readings[tile.reading]
  if tr and tr.param and tr.param.type == "item" and tile.arg ~= id then
    out[#out + 1] = { tile = tile, text = ns.ReadingTitle(tr, id) }
  end
  for _, rid in ipairs(M.ItemReadings()) do
    out[#out + 1] = { reading = rid, text = ns.ReadingTitle(ns.readings[rid], id) }
  end
  return out
end

-- Parameter types whose members are always numbers: a typed name must become an id or nothing (HC-47: a name kept
-- as text matched no loot and read 0 for ever). Factions and enums may be keyed by text (Farmer keys a faction by
-- name when the game can't give its id), so text stays allowed there.
local NUMERIC_TYPES = { item = true, zone = true }

local function sameText(a, b) return a:lower() == b:lower() end

--- What the player typed for "Other..." on reading `readingId`, as a member: arg, or nil and why ("empty",
--- "unknown"). A number is taken as an id; a pasted item link gives its id; a name is matched
--- against the picker's own list (any case), then, for an item, asked of the game. For an item or a zone an
--- unmatched name is refused; for other types the text itself is the member.
function M.ResolveArg(readingId, text)
  text = type(text) == "string" and text:match("^%s*(.-)%s*$") or ""
  if text == "" then return nil, "empty" end
  local r = ns.readings[readingId]
  local kind = r and r.param and (r.param.type or "enum") or "enum"
  local linked = kind == "item" and ns.wow.itemIdFromLink(text)
  if linked then return linked end
  local n = tonumber(text)
  if n then return n end
  local lists = {}
  if kind == "item" then
    lists[1] = M.RecentChoices(readingId)
  elseif kind == "faction" then
    for _, g in ipairs((M.FactionChoices(readingId))) do lists[#lists + 1] = g.list end
  end
  lists[#lists + 1] = M.MemberChoices(readingId, true)
  for _, list in ipairs(lists) do
    for _, c in ipairs(list) do
      if type(c.label) == "string" and sameText(c.label, text) then return c.arg end
    end
  end
  if kind == "item" then
    local id = ns.wow.itemIdByName(text)
    if id then return id end
  end
  if NUMERIC_TYPES[kind] then return nil, "unknown" end
  return text
end

---------------------------------------------------------------------------
-- Character or account, per tile (DESIGN 16.5, HC-32): tile.who = "account" counts every character.
---------------------------------------------------------------------------

--- who: "account" or nil (this character). On the board's timer the tile reads the other window of its board: the
--- account's is made with the board's first account tile (DESIGN §16.8, a), from zero.
function M.SetWho(tile, who, board)
  if tile.kind ~= "reading" then return false end
  who = who == "account" and "account" or nil
  if tile.who == who then return false end
  tile.who = who
  M.FitCalc(tile)
  board = board or M.BoardOf(tile)
  if ns.ready and board and M.TileWindow(tile, board) then watchTiles(board) end
  return true
end

---------------------------------------------------------------------------
-- Targets and bars (DESIGN 16.6, HC-33): a reading may have a natural target (XP to level); a tile may set its
-- own (a goal: 100 gold this session, 200 of an item). The bar style draws the value toward it.
---------------------------------------------------------------------------

--- The tile's target: its own, else the reading's (a natural target is a total's: XP to level is no per-hour
--- goal); nil when there is none.
function M.TileTarget(tile)
  if tile.kind ~= "reading" then return nil end
  local r = ns.readings[tile.reading]
  if r and r.value == "member" then return nil end     -- (HC-89) nothing to fill toward
  if type(tile.target) == "number" and tile.target > 0 then return tile.target end
  if M.TileCalc(tile) ~= "total" then return nil end
  return ns.ReadingTarget(ns.readings[tile.reading], tile.arg)
end

--- Set the tile's own target from what the player typed ("" or 0 clears it). Money readings take gold.
function M.SetTarget(tile, text)
  if tile.kind ~= "reading" then return false end
  local n = tonumber(text)
  if not n or n <= 0 then tile.target = nil; return true end
  local r = ns.readings[tile.reading]
  if r and r.formatter == "money" then n = n * 10000 end
  if r and r.formatter == "speedpct" then n = n * ns.RUN_SPEED / 100 end   -- typed as a percentage, kept in yd/s
  tile.target = n
  return true
end

--- Progress of a tile toward its target: fraction 0..1 (nil without a target or a value), "143 / 200", done.
function M.Progress(tile, board)
  local target = M.TileTarget(tile)
  if not target then return nil end
  local calc = M.TileCalc(tile)
  if calc == "trend" then return nil end                  -- (HC-96) a % against the average: nothing fills toward it
  if ns.TO_TARGET[calc] then return nil end                -- (HC-96) a duration: the time left, not the way there
  local v, text = M.TileValue(tile, board)
  if type(v) ~= "number" then return nil, text end
  local r = ns.readings[tile.reading]
  local frac = v / target
  if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
  return frac, text .. " / " .. ns.FormatReading(r, target, M.TileCalc(tile)), v >= target
end

--- The readings on boards that are shown: a set of ids (for refresh events, ns.SetPlacedReadings).
function M.PlacedReadings()
  local set = {}
  for _, b in ipairs(M.Store().list) do
    if b.shown then
      for _, t in ipairs(b.tiles) do
        if t.kind == "reading" and t.reading then set[t.reading] = true end
      end
    end
  end
  return set
end
