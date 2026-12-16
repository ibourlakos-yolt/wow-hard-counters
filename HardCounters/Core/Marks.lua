-- Marks (HC-101, phase P1 "store in shadow", 2026-12-13; pre-plan in the notes, DESIGN §22): one timeline per
-- character with lines on it (login, a dungeon's door, a boss, a fight, a quest, a level, the day's end, a build
-- change...). Between two lines in a row sits a segment: what the counter totals gained in it, nothing more. Any span
-- between two lines is the sum of its segments, so a span can be looked at after the fact.
--
-- P1 wrote them beside today's runs and windows so that, before anything depends on them, the played data shows (a)
-- that a run's totals equal the sum of its segments (marks.checks), (b) what they cost (marks.stats: lines per kind,
-- the time a line takes), and (c) what this client does that the plan doesn't know yet (marks.odd: events missing or
-- with other arguments, a combat end without a start...). Every handler is guarded: an error is logged in
-- marks.errors and the warnings (origin "Marks"), never thrown at the player.
--
-- P2 "ask" (2026-12-15, DESIGN §22.2): spans can be asked for (HC:Marks, HC:Span, HC:KeepSpan); the scopes `fight`
-- and `pull` read the timeline (a window of closed segments carrying on in the open one, Win.OPEN); segments are
-- item-complete (every member of a big dimension written in them, M6b); the lines a live span needs are pinned. Live
-- tiles on the timer and the session still read their own windows (decided 2026-12-13): the session and the boards'
-- timers are checked against their spans at each logout (marks.checks.session, .board).
--
-- P4 (2026-12-16, DESIGN §22.3): runs are gone. The `run` scope is the dungeon run, a span of the timeline like the
-- fight: from an instance's `enter` line to its `leave` line, then the last run, holding still. Each visit worth a
-- record is kept as a bookmark as you leave (Bookmarks.lua). A line can be drawn by hand (HC:DrawLine, /hc line).
--
-- Saved, per character (HardCountersDB.marks.chars[characterKey]):
--   list   the lines, oldest first: { i = id (per character, never reused), t = time, k = kind, a = active seconds
--          (the counter total of hc:time.active), c = { z = zone, l = level, g = gold (copper), n = group size },
--          x = what the kind says (an encounter, a quest, a board...), d = the segment ending here ({ [counterId] =
--          { sum, count, by, start, stop, lo, hi, est } }, only what changed), b = the best single value per counter
--          in that segment }
--   seq    the last line id given
--   w      the open segment: a window over the counter totals (Core/CounterTotals.lua) that no tile reads; w.it holds
--          every member of a big dimension written since the last line (w.itn: how many per dimension)
--   sp     the fight, the pull and the dungeon run: { fight = window, pull = window, run = window }, each { k, start,
--          stop, state, acc, max, line = the id of the line it starts at, to = the id it stopped at; the run's z =
--          its instance's zone key }
--   inst   the instance the character is in (its zone key), nil outdoors
--   seen   what the last load saw (versions, trackers on, counters), for the notices
local ADDON, ns = ...

local W, HC, Win = ns.wow, ns.HC, ns.Win
local pairs, ipairs, type, pcall, tostring, next = pairs, ipairs, type, pcall, tostring, next

local M = {}
ns.Marks = M

-- Each kind's tier (pre-plan §3). (P4 dropped `run`: lines of it saved before fold away with their tier.)
M.KINDS = {
  login = "coarse", logout = "coarse", enter = "coarse", leave = "coarse", level = "coarse", death = "coarse",
  line = "coarse",
  boss = "coarse", bossend = "coarse",
  fight = "fine", fightend = "fine",
  tick = "fine",           -- (0.6) a snapshot: nothing happened, but play went on (M.PARAMS.tickEvery)
  group = "coarse",
  quest = "coarse", questdone = "coarse", questdrop = "coarse",
  board = "coarse",
  day = "days", week = "days",
  build = "notice", pack = "notice", tracker = "notice", counters = "notice",
}

---------------------------------------------------------------------------
-- (0.6, DESIGN §24) Parameters: every number the timeline runs on that a player or a build may want to move, in one
-- table. M.Param(key) reads the player's choice (the profile's settings, same key) inside its limits, else the
-- default. The retention ages (keepFine, keepCoarse, keepDays) stay with M.Keep() below: they nest.
--   tickEvery          active seconds between two lines after which a snapshot line (`tick`) is drawn, so a long
--                      quiet stretch still has data points inside it (a recap's pace strip reads them). 0: never.
--   bookmarkMinActive  active seconds under which a dungeon visit, a session or a board's Reset is not worth a
--                      bookmark kept by itself.
--   sessionJoin        seconds offline under which two sessions count as one sitting in the derived spans (a
--                      disconnect, a relog to fix the UI). 0: every login is its own.
--   derivedRows        derived spans one kind lists at most (the Timeline tab; newest first).
--   seriesBuckets      points of a recap's pace strip.
--   comparePeers       earlier spans of the same kind and place a recap compares with, at most.
---------------------------------------------------------------------------
M.PARAMS = {
  tickEvery = { default = 600, min = 0, max = 3600 },
  bookmarkMinActive = { default = 300, min = 0, max = 3600 },
  sessionJoin = { default = 300, min = 0, max = 3600 },
  derivedRows = { default = 60, min = 10, max = 500 },
  seriesBuckets = { default = 24, min = 6, max = 60 },
  comparePeers = { default = 5, min = 1, max = 20 },
}

--- A timeline parameter's value now: the setting when it is a number, held inside the parameter's limits.
function M.Param(key)
  local p = M.PARAMS[key]
  if not p then return nil end
  local s = ns.settings
  local v = type(s) == "table" and s[key] or nil
  if type(v) ~= "number" then return p.default end
  if v < p.min then v = p.min elseif v > p.max then v = p.max end
  return v
end

--- Set a timeline parameter (nil: back to its default). Returns the value now.
function M.SetParam(key, v)
  local p = M.PARAMS[key]
  if not (p and ns.settings) then return nil end
  if v ~= nil and type(v) ~= "number" then return M.Param(key) end
  if v == p.default then v = nil end
  ns.settings[key] = v
  -- (a board's Reset reads the same threshold as a number: UI/BoardModel.lua)
  if key == "bookmarkMinActive" then ns.RECORD_MIN_ACTIVE = M.Param(key) end
  return M.Param(key)
end

--- (0.6) Which spans are kept as bookmarks by themselves, by derived kind (Spans.lua): the setting autoKeep, else
--- these. The dungeon run's is the older setting autoBookmarks.
M.AUTO_KEEP = { run = true, session = false, boss = false }
function M.AutoKeep(kind)
  local s = ns.settings
  if kind == "run" then return not (s and s.autoBookmarks == false) end
  local a = s and s.autoKeep
  if type(a) == "table" and a[kind] ~= nil then return a[kind] and true or false end
  return M.AUTO_KEEP[kind] == true
end
function M.SetAutoKeep(kind, on)
  local s = ns.settings
  if not s then return end
  if kind == "run" then s.autoBookmarks = on and true or false; return end
  if type(s.autoKeep) ~= "table" then s.autoKeep = {} end
  s.autoKeep[kind] = on and true or false
end
-- How long each tier is kept: the pre-plan's defaults; (P3) Options, History sets them (keepFine, keepCoarse,
-- keepDays; notices go with the day lines). M.Keep() reads them; M.KEEP is the fallback.
M.KEEP = { fine = 86400, coarse = 10 * 86400, days = 30 * 86400, notice = 30 * 86400 }

--- (P3) The tiers' ages now: the options, nested (fine <= coarse <= days, whatever was saved).
function M.Keep()
  local s = ns.settings or {}
  local f = type(s.keepFine) == "number" and s.keepFine or M.KEEP.fine
  local c = type(s.keepCoarse) == "number" and s.keepCoarse or M.KEEP.coarse
  local d = type(s.keepDays) == "number" and s.keepDays or M.KEEP.days
  if c < f then c = f end
  if d < c then d = c end
  return { fine = f, coarse = c, days = d, notice = d }
end

-- (P3) The groups of lines the Timeline tab's From and To offer (Options, History, and the pickers' Lines menu:
-- decision M4 C). on: offered by default (the user, 2026-12-13: combat and notices off; quests off, proposed).
M.GROUPS = {
  { key = "places", on = true, kinds = { "login", "logout", "enter", "leave", "level", "death", "line" } },
  { key = "bosses", on = true, kinds = { "boss", "bossend" } },
  { key = "groups", on = true, kinds = { "group" } },
  { key = "days", on = true, kinds = { "day", "week" } },
  { key = "pauses", on = true, kinds = { "board" } },
  { key = "combat", on = false, kinds = { "fight", "fightend" } },
  { key = "quests", on = false, kinds = { "quest", "questdone", "questdrop" } },
  { key = "notices", on = false, kinds = { "build", "pack", "tracker", "counters" } },
  { key = "snapshots", on = false, kinds = { "tick" } },   -- (0.6) data points, not moments: never a useful From
  { key = "packs", on = false, kinds = {} },               -- (0.6) kinds a pack registered (M.RegisterKind)
}
M.GROUP_OF = {}
for _, g in ipairs(M.GROUPS) do for _, k in ipairs(g.kinds) do M.GROUP_OF[k] = g.key end end

--- (0.6) Kinds registered after the built-in ones, by a pack or a probe: { [kind] = { tier, group, title, words } }.
M.KIND_DEFS = {}

--- (0.6) A new kind of line (HC:RegisterLineKind): kind is namespaced ("mypack:wave"), def = { tier = "coarse"
--- (default) | "fine" | "days", group = one of M.GROUPS' keys (default "packs"), title = "Wave", words =
--- function(info) -> string (what one line says, optional) }. Returns true, or false and why.
function M.RegisterKind(kind, def)
  def = def or {}
  if type(kind) ~= "string" or not kind:match("^[%w_]+:[%w_.%-]+$") then
    return false, "a line kind must be namespaced, e.g. \"mypack:wave\""
  end
  if M.KINDS[kind] and not M.KIND_DEFS[kind] then return false, "a built-in kind" end
  local tier = def.tier or "coarse"
  if tier ~= "coarse" and tier ~= "fine" and tier ~= "days" then return false, "tier must be coarse, fine or days" end
  local group = def.group or "packs"
  local G
  for _, g in ipairs(M.GROUPS) do if g.key == group then G = g end end
  if not G then return false, "no such group: " .. tostring(group) end
  if def.words ~= nil and type(def.words) ~= "function" then return false, "words must be a function" end
  if not M.KIND_DEFS[kind] then G.kinds[#G.kinds + 1] = kind end
  M.KINDS[kind] = tier
  M.GROUP_OF[kind] = group
  M.KIND_DEFS[kind] = { tier = tier, group = group, title = type(def.title) == "string" and def.title or kind,
    words = def.words }
  return true
end

--- (P3) Is a group of lines offered in From and To? (settings.lineGroups, else its default.)
function M.GroupOn(key)
  local s = ns.settings and ns.settings.lineGroups
  if type(s) == "table" and s[key] ~= nil then return s[key] and true or false end
  for _, g in ipairs(M.GROUPS) do if g.key == key then return g.on end end
  return false
end

function M.SetGroupOn(key, on)
  if not ns.settings then return end
  if type(ns.settings.lineGroups) ~= "table" then ns.settings.lineGroups = {} end
  ns.settings.lineGroups[key] = on and true or false
end
M.CAP = 50000            -- lines per character, whatever the tiers say (a safety: past it the oldest go)
M.SLOW_MS = 20           -- a line taking longer than this is an oddity worth seeing
local ERRORS_KEPT, ODD_KEYS, CHECKS_KEPT = 30, 100, 20
local QUEST_GAP = 2      -- seconds: QUEST_REMOVED this close to QUEST_TURNED_IN (or to Abandon) belongs to it
M.SEG_ITEMS = 200        -- (M6b) members of one big dimension one segment keeps; past it they are summed in "other"
-- the kinds a span reports when it crosses one (pre-plan §4: "Farmer's trackers were off from 14:10 to 15:02")
local NOTICE = { build = true, pack = true, tracker = true, counters = true }

local TIME = function() return ns.TIME_ID end

---------------------------------------------------------------------------
-- The saved data, errors and oddities
---------------------------------------------------------------------------

local function tab(t, k)
  local v = t[k]
  if type(v) ~= "table" then v = {}; t[k] = v end
  return v
end

local function store()
  local SV = ns.SV
  local S = SV.marks
  if type(S) ~= "table" then S = { v = 1 }; SV.marks = S end
  tab(S, "chars"); tab(S, "checks"); tab(S, "errors"); tab(S, "odd"); tab(S, "stats")
  return S
end

--- (P2) Lines get ids; P1's are numbered once, in order (any character's, the first time its lines are read).
local function numbered(C)
  if type(C.seq) ~= "number" and type(C.list) == "table" then
    for i, m in ipairs(C.list) do if type(m) == "table" then m.i = i end end
    C.seq = #C.list
  end
  return C
end

local function mine()
  local S = store()
  local C = S.chars[ns.guid]
  if type(C) ~= "table" then C = {}; S.chars[ns.guid] = C end
  tab(C, "list")
  if type(C.seq) ~= "number" then
    numbered(C)
    S.v = 2
  end
  if type(C.w) ~= "table" then
    C.w = Win.New({ char = ns.guid })
    C.w.state, C.w.pausedAt = "running", nil
  end
  return C
end

local function clip(v)
  if type(v) == "string" then return v:sub(1, 120) end
  if type(v) == "number" or type(v) == "boolean" then return v end
  return v ~= nil and type(v) or nil
end

--- An error inside marks: logged (marks.errors, the warnings), never thrown at the player.
local function noteError(where, err)
  ns.Count("marksErrors")
  local msg = tostring(err):sub(1, 300)
  local okS, S = pcall(store)
  if okS and S then
    local E = S.errors
    E.n = (E.n or 0) + 1
    local list = tab(E, "list")
    list[#list + 1] = { t = W.now(), w = where, e = msg }
    while #list > ERRORS_KEPT do table.remove(list, 1) end
  end
  ns.Log("warn", "Marks", "%s: %s", tostring(where), msg)
end
M.NoteError = noteError

--- Something this client did that the plan doesn't know yet (or a case it leaves open): counted, with an example.
local early = {}          -- oddities seen before storage is attached (an event missing at load): written at ready
local function odd(key, example)
  if not (ns.ready and ns.SV) then
    if #early < ODD_KEYS then early[#early + 1] = { key, example } end
    return
  end
  local S = store()
  local O = S.odd
  local o = O[key]
  if type(o) ~= "table" then
    local n = 0
    for _ in pairs(O) do n = n + 1 end
    if n >= ODD_KEYS then key = "(more oddities)"; o = O[key] end
    if type(o) ~= "table" then o = { n = 0 }; O[key] = o end
  end
  o.n = (o.n or 0) + 1
  o.t = W.now()
  if example ~= nil then o.x = clip(example) end
end
M.Odd = odd

--- fn wrapped so an error is noted, not thrown (event handlers and callbacks).
local function guard(where, fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then noteError(where, err) end
  end
end
M.Guard = guard

local function stat(path, n)
  local S = ns.SV and ns.SV.marks
  if type(S) ~= "table" then return end
  local t = tab(S, "stats")
  for i = 1, #path - 1 do t = tab(t, path[i]) end
  local k = path[#path]
  t[k] = (t[k] or 0) + (n or 1)
end

---------------------------------------------------------------------------
-- Segments
---------------------------------------------------------------------------

--- Keep only what changed: no zero sums, counts or members; a stock only when it moved.
local function prune(d)
  for id, x in pairs(d) do
    if x.by then
      for dim, m in pairs(x.by) do
        for k, v in pairs(m) do if v == 0 then m[k] = nil end end
        if next(m) == nil then x.by[dim] = nil end
      end
      if next(x.by) == nil then x.by = nil end
    end
    if x.sum == 0 then x.sum = nil end
    if x.count == 0 then x.count = nil end
    if x.est == 0 then x.est = nil end
    if x.start ~= nil and x.start == x.stop and x.lo == nil and x.hi == nil then x.start, x.stop = nil, nil end
    if next(x) == nil then d[id] = nil end
  end
  return next(d) ~= nil and d or nil
end

--- dst gets the better of each best (single values, w.max's shape).
local function mergeBest(dst, src)
  if type(src) ~= "table" then return dst end
  dst = dst or {}
  for id, r in pairs(src) do
    local cur = dst[id]
    if type(r) == "table" and (not cur or (r.v or 0) > (cur.v or 0)) then dst[id] = r end
  end
  return dst
end

--- earlier then later, summed: a new table (Win.AddInto keeps the first start and the last stop).
local function joined(earlier, later)
  local out = {}
  if earlier then Win.AddInto(out, earlier) end
  if later then Win.AddInto(out, later) end
  return next(out) ~= nil and out or nil
end

local function pending()
  return ns.PendingActive and ns.PendingActive() or 0
end

--- The open segment's base: the counter totals now, and beside them the active seconds not yet written (w.pend):
--- Win.Deltas counts those seconds in at the close, so they come off there and are not counted twice. Nothing is
--- flushed here, so a line changes nothing else.
local function rebase(w)
  w.acc, w.max, w.it, w.itn = {}, nil, nil, nil
  Win.Attach(w, false)
  local p = pending()
  w.pend = p > 0 and p or nil
end

--- (M6b) The open segment's deltas, item-complete: the counter totals keep a big dimension's member only where a tile
--- watches it, so a big dimension comes from w.it (every member written since the last line, Registry's emit path),
--- plus what w.acc holds of it (a /reload's restored segment, already complete).
local function openDeltas(w)
  local all = Win.Deltas(w, true)
  if w.it then
    for id, dims in pairs(w.it) do
      local x = all[id]
      if not x then x = {}; all[id] = x end
      local by = x.by
      if not by then by = {}; x.by = by end
      local a = w.acc[id]
      local accBy = a and a.by
      for dim, m in pairs(dims) do
        local out = {}
        local am = accBy and accBy[dim]
        if am then for k, v in pairs(am) do out[k] = v end end
        for k, v in pairs(m) do out[k] = (out[k] or 0) + v end
        by[dim] = out
      end
    end
  end
  return all
end

-- The logged-in character's marks (set at this load's first PLAYER_ENTERING_WORLD): the emit path's shortcut.
local liveC

--- (M6b) A write to a counter with a big dimension: the open segment keeps the member. Allocation only at a member's
--- first write in a segment; past M.SEG_ITEMS members of one dimension, the rest go to "other".
local function tally(c, v, ...)
  local w = liveC.w
  if not (w.base and w.baseChar == ns.guid) then return end
  local it = w.it
  if not it then it = {}; w.it = it end
  local ci = it[c.id]
  if not ci then ci = {}; it[c.id] = ci end
  local bigs = c.bigDims
  for i = 1, #bigs do
    local dim = bigs[i]
    local key = select(c.dimIndex[dim], ...)
    if key == nil then key = "none" end
    local m = ci[dim]
    if not m then m = {}; ci[dim] = m end
    local cur = m[key]
    if cur == nil then
      local itn = w.itn
      if not itn then itn = {}; w.itn = itn end
      local cn = itn[c.id]
      if not cn then cn = {}; itn[c.id] = cn end
      local n = cn[dim] or 0
      if n >= M.SEG_ITEMS then
        key, cur = "other", m.other
        odd("a segment past its item cap", c.id)
      else
        cn[dim] = n + 1
      end
    end
    m[key] = (cur or 0) + v
  end
end

ns.marksItemHook = function(c, v, ...)
  if not liveC then return end
  local ok, err = pcall(tally, c, v, ...)
  if not ok then noteError("items", err) end
end

--- Bests and stock levels: the open segment is watched like a board's window (ns.maxWatch).
local function watch(w)
  local list = ns.maxWatch
  for i = 1, #list do if list[i] == w then return end end
  list[#list + 1] = w
end

--- Close the open segment: its deltas and bests, and a new base from now.
local function closeSegment(C)
  local w = C.w
  local d, best
  if w.base and w.baseChar == ns.guid then
    d = prune(openDeltas(w))          -- (Win.Deltas takes w.pend off the active seconds: P2 moved it there)
    best = w.max
  end
  rebase(w)
  return d, best
end

---------------------------------------------------------------------------
-- The fight, the pull (P2, pre-plan §4; HC-92's window folds in) and the dungeon run (P4): a window of the segments
-- closed since its line, carrying on in the open segment while it runs (Win.OPEN). The fight runs from a combat start
-- to its end, then is the last fight; the pull from a combat start to the next one (loot lands after combat ends);
-- the run from an instance's door to its way out, then is the last run. A real login stops the fight and the pull
-- where the last session ended; the run carries on when you log in where you logged out, inside.
---------------------------------------------------------------------------

local function spans(C)
  local s = C.sp
  if type(s) ~= "table" then s = {}; C.sp = s end
  return s
end

local function newSpan(C, kind, line)
  local sw = { k = kind, start = line.t, state = "running", pausedSeconds = 0, acc = {}, line = line.i, marks = true }
  spans(C)[kind] = sw
  Win.OPEN[sw] = C.w
  return sw
end

local function stopSpan(sw, t, id)
  if type(sw) ~= "table" or sw.state ~= "running" then return end
  sw.state, sw.stop, sw.to = "stopped", t, id
  Win.OPEN[sw] = nil
end

--- A segment just closed: every running span gets it (its sums, and its bests).
local function feedSpans(C, d, best)
  for _, sw in pairs(spans(C)) do
    if type(sw) == "table" and sw.state == "running" then
      if d then Win.AddInto(sw.acc, d) end
      if best then sw.max = mergeBest(sw.max, best) end
    end
  end
end

--- dst -= src's sums, counts and members (a /reload hands a segment back to the open one).
local function subInto(dst, src)
  for id, s in pairs(src) do
    local x = dst[id]
    if x then
      if s.sum and x.sum then x.sum = x.sum - s.sum end
      if s.count and x.count then x.count = x.count - s.count end
      if s.est and x.est then x.est = x.est - s.est end
      if s.by and x.by then
        for dim, m in pairs(s.by) do
          local xm = x.by[dim]
          if xm then for k, v in pairs(m) do if xm[k] then xm[k] = xm[k] - v end end end
        end
      end
    end
  end
end

local function activeNow()
  local o = ns.totals and ns.totals[TIME()]
  return ((o and o.s) or 0) + pending()
end

local function context(kind)
  local c = {}
  local z = ns.currentZone
  if type(z) == "number" then c.z = z end
  c.l, c.g, c.n = W.level(), W.money(), W.groupSize()
  -- Played 2026-12-13: GetMoney() reads 0 at PLAYER_LOGOUT on Forever. Take the gold the counter total last saw.
  local owned = ns.totals and ns.totals["hc:money.owned"]
  local last = owned and owned.l
  if c.g == 0 and type(last) == "number" and last > 0 then
    odd("gold reads 0 at " .. tostring(kind), last)
    c.g = last
  end
  return c
end

---------------------------------------------------------------------------
-- Lines
---------------------------------------------------------------------------

--- Draw a line of `kind` now (x: what it says). Returns the line, or nil when there is no character yet.
function M.Mark(kind, x)
  if not (ns.ready and ns.guid and ns.SV) then return nil end
  local t0 = W.ms()
  local C = mine()
  local d, best = closeSegment(C)
  C.seq = (C.seq or 0) + 1
  local m = { i = C.seq, t = W.now(), k = kind, a = activeNow(), c = context(kind) }
  if x ~= nil then m.x = x end
  if d then m.d = d end
  if best then m.b = best end
  local list = C.list
  list[#list + 1] = m
  feedSpans(C, d, best)
  if kind == "fight" then
    local sp = spans(C)
    stopSpan(sp.fight, m.t, m.i)                -- (a fight start inside a fight: the old one ends here)
    stopSpan(sp.pull, m.t, m.i)
    newSpan(C, "fight", m)
    newSpan(C, "pull", m)
  elseif kind == "fightend" then
    stopSpan(spans(C).fight, m.t, m.i)
  end
  if not M.KINDS[kind] then odd("kind without a tier", kind) end
  stat({ "kinds", kind })
  if #list > M.CAP then
    table.remove(list, 1)
    odd("over the cap", M.CAP)
  end
  local ms = W.ms() - t0
  stat({ "close", "n" }); stat({ "close", "ms" }, ms)
  local S = ns.SV.marks
  local cl = S.stats.close
  if ms > (cl.max or 0) then cl.max = ms end
  if ms > M.SLOW_MS then odd("a slow line", kind) end
  ns.Fire("HC_MARK", kind, m.i)
  return m
end

--- The lines of the logged-in character (the saved table: read only).
function M.List()
  if not (ns.SV and ns.guid) then return {} end
  return mine().list
end

--- The sum of the segments after line i up to line j (indices into M.List()): deltas and bests.
function M.Sum(list, i, j)
  local out, best = {}, nil
  for k = i + 1, j do
    local m = list[k]
    if m and m.d then Win.AddInto(out, m.d) end
    if m and m.b then best = mergeBest(best, m.b) end
  end
  return out, best
end

---------------------------------------------------------------------------
-- Spans (P2, the ask layer): the sum of the segments between two lines, or from a line to now. Read by HC:Span, the
-- checks and kept spans; live tiles keep their windows (decided 2026-12-13), except the fight and the pull, which
-- are spans already.
---------------------------------------------------------------------------

--- The index of the line with id `id` (ids grow with the list), or nil.
local function indexOf(list, id)
  if type(id) ~= "number" then return nil end
  local lo, hi = 1, #list
  while lo <= hi do
    local mid = math.floor((lo + hi) / 2)
    local x = list[mid].i or 0
    if x == id then return mid elseif x < id then lo = mid + 1 else hi = mid - 1 end
  end
  return nil
end
M.IndexOf = indexOf

--- The segments after line i up to line j (j nil: to now, the open segment too), item-complete. counted(k), when
--- given, says whether the segment ending at line k (#list + 1: the open one) belongs (a run's or a board's pauses).
--- Returns the deltas and the bests (new tables, but the bests' entries are the lines' own: copy before handing out).
local function spanSum(C, i, j, counted)
  local list = C.list
  local out, best = {}, nil
  for k = i + 1, j or #list do
    local m = list[k]
    if m and (not counted or counted(k)) then
      if m.d then Win.AddInto(out, m.d) end
      if m.b then best = mergeBest(best, m.b) end
    end
  end
  if j == nil and (not counted or counted(#list + 1)) and C.w.base then
    Win.AddInto(out, openDeltas(C.w))
    if C.w.max then best = mergeBest(best, C.w.max) end
  end
  return out, best
end
M.SpanSum = spanSum

--- counted(k) for the lines after i: step(m) says what a line does (true: counting from here, false: not, nil: no
--- change); counting at first.
local function stateFilter(list, i, step)
  local on, running = {}, true
  for k = i + 1, #list + 1 do
    on[k] = running
    local m = list[k]
    if m then
      local s = step(m)
      if s ~= nil then running = s end
    end
  end
  return function(k) return on[k] == true end
end

local function boardStep(wid)
  return function(m)
    if m.k ~= "board" or type(m.x) ~= "table" or m.x.w ~= wid then return nil end
    return m.x.s == "running"
  end
end

--- The latest line of `kind` (pred(m) true when given), as an index.
local function latest(list, kind, pred, from)
  for k = from or #list, 1, -1 do
    local m = list[k]
    if m.k == kind and (not pred or pred(m)) then return k end
  end
  return nil
end

--- The board line where a board window's current period began (a reset, or a start after a stop), or nil when the
--- period began without one (a board made before P2, or a window started by its first use).
local function periodLine(list, wid, w)
  for k = #list, 1, -1 do
    local m = list[k]
    if m.k == "board" and type(m.x) == "table" and m.x.w == wid and m.x.p == w.start then
      if m.x.r then return k end
    end
  end
  return nil
end

--- This character's board windows: { [wid] = window } (HardCountersDB.windows "b<wid>@<character>").
local function boardWindows()
  local out = {}
  local suffix = "@" .. tostring(ns.guid)
  for key, w in pairs(ns.SV and ns.SV.windows or {}) do
    if type(key) == "string" and type(w) == "table" and key:sub(-#suffix) == suffix then
      local wid = tonumber(key:match("^b(%d+)@"))
      if wid then out[wid] = w end
    end
  end
  return out
end

--- (M6b) A fight or pull window's deltas, item-complete: its closed segments (complete) and the open segment's.
local function spanWinDeltas(C, sw)
  local out = {}
  Win.AddInto(out, sw.acc)
  if sw.state == "running" and C.w.base then Win.AddInto(out, openDeltas(C.w)) end
  return out
end

--- The fight or the pull of the logged-in character (a window read like any other: Readings.lua), or nil before the
--- first fight. The link to the open segment is made again at each load.
function M.SpanWindow(kind)
  if not (ns.SV and ns.guid) then return nil end
  local C = liveC or mine()
  local sw = type(C.sp) == "table" and C.sp[kind] or nil
  if type(sw) ~= "table" then return nil end
  if sw.state == "running" and Win.OPEN[sw] ~= C.w then Win.OPEN[sw] = C.w end
  return sw
end

local function isBig(c, dim)
  for _, d in ipairs(c and c.bigDims or {}) do if d == dim then return true end end
  return false
end

--- (M6b) One member's sum over a fight or pull window: a big dimension's member counts from the line, every one of
--- them (no "since"); a small one as any window counts it.
function M.MemberTotal(w, id, dim, key)
  if not isBig(ns.counters[id], dim) then return Win.MemberTotal(w, id, dim, key) end
  local function accOf(x)
    local a = x.acc and x.acc[id]
    local m = a and a.by and a.by[dim]
    return m and m[key] or 0
  end
  local v = accOf(w)
  local o = Win.OPEN[w]
  if o then
    v = v + accOf(o)
    local it = o.it and o.it[id]
    local m = it and it[dim]
    v = v + (m and m[key] or 0)
  end
  return v
end

local function copyBest(best)
  if not best then return nil end
  local out = {}
  for id, r in pairs(best) do out[id] = ns.U.copy(r) end
  return out
end

--- What a span says about itself: its notices crossed ({ t, kind, info }), the lines inside.
local function notesOf(list, i, j)
  local notes, n = {}, 0
  for k = i + 1, j or #list do
    local m = list[k]
    n = n + 1
    if NOTICE[m.k] then notes[#notes + 1] = { t = m.t, kind = m.k, info = ns.U.deepcopy(m.x) } end
  end
  return notes, n
end

--- Resolve a span: from = a line id, or a scope ("session", "run" (the dungeon run), "fight", "pull", "timer" with
--- opts.board); to = a
--- line id, or nil / "now". opts.character: another character's lines (past spans only). Returns { character, from,
--- to, start, stop, activeSeconds, totals, best, notes, lines, paused } (copies), or nil and why.
function M.Span(from, to, opts)
  opts = opts or {}
  if not (ns.SV and ns.guid) then return nil, "not ready" end
  local key = opts.character or ns.guid
  if key == "current" then key = ns.guid end
  local mineToo = key == ns.guid
  local C
  if mineToo then C = mine() else
    local S = ns.SV.marks
    C = S and type(S.chars) == "table" and S.chars[key] or nil
    if type(C) ~= "table" or type(C.list) ~= "table" then return nil, "no lines" end
    numbered(C)
  end
  local list = C.list
  local now = W.now()
  local i, j, counted, totals, best, startT, stopT, paused
  if to ~= nil and to ~= "now" then
    j = indexOf(list, to)
    if not j then return nil, "unknown line" end
  elseif not mineToo then
    j = #list                                         -- another character's timeline ends at its last line
  end
  if type(from) == "number" then
    i = indexOf(list, from)
    if not i then return nil, "unknown line" end
  elseif not mineToo then
    return nil, "not for another character"
  elseif from == "session" then
    i = latest(list, "login")
    if not i then return nil, "no login line" end
  elseif from == "timer" then
    local wid = opts.board
    local w = wid and boardWindows()[wid]
    if not w then return nil, "no such board window" end
    i = periodLine(list, wid, w)
    if not i then return nil, "started before its lines" end
    counted = stateFilter(list, i, boardStep(wid))
    paused = w.pausedSeconds
  elseif from == "fight" or from == "pull" or from == "run" then
    local sw = M.SpanWindow(from)
    if not sw then return nil, from == "run" and "no run yet" or "no fight yet" end
    totals = spanWinDeltas(C, sw)
    best = sw.max
    if sw.state == "running" and C.w.max then best = mergeBest(mergeBest(nil, best), C.w.max) end
    i = indexOf(list, sw.line) or 0
    j = sw.to and indexOf(list, sw.to) or nil
    startT, stopT = sw.start, sw.stop or now
  else
    return nil, "unknown span"
  end
  if j and j < i then return nil, "ends before it starts" end
  if not totals then totals, best = spanSum(C, i, j, counted) end
  local notes, n = notesOf(list, i, j)
  local T = totals[TIME()]
  return {
    character = key, from = list[i] and list[i].i or nil, to = j and list[j].i or nil,
    start = startT or (list[i] and list[i].t) or nil, stop = stopT or (j and list[j].t) or now,
    activeSeconds = T and T.sum or 0, totals = totals, best = copyBest(best), notes = notes, lines = n,
    paused = paused,
  }
end

---------------------------------------------------------------------------
-- Retention (P1: the pre-plan's defaults). Expired fine and coarse lines fold their segment into the next line kept,
-- so every span still kept sums the same; expired day lines and notices go with their segment (by then nothing older
-- is left: LibGranaryDB's month and year buckets answer). The latest fight is kept whatever its age.
---------------------------------------------------------------------------

--- (P2) The lines spans still need, by index: pinned whatever their tier. live: a span that reads to now (the
--- session's login line, the open dungeon's door, the fight's, the pull's and the run's, a board period's lines on this
--- character): segments after the earliest of them are never dropped, only folded. kept: a bookmark's two lines (its
--- sum is copied out, so only the lines stay). Returns pin (index -> true) and that earliest index.
function M.Pins(C)
  local list = C.list
  local pin, floor = {}, nil
  local function live(k)
    if not k then return end
    pin[k] = true
    if not floor or k < floor then floor = k end
  end
  live(latest(list, "login"))
  if C.inst then live(latest(list, "enter")) end
  for _, sw in pairs(type(C.sp) == "table" and C.sp or {}) do
    if type(sw) == "table" then
      if sw.state == "running" then live(indexOf(list, sw.line)) else
        local a, b = indexOf(list, sw.line), indexOf(list, sw.to)
        if a then pin[a] = true end
        if b then pin[b] = true end
      end
    end
  end
  if ns.guid and C == (ns.SV and ns.SV.marks and ns.SV.marks.chars[ns.guid]) then
    for wid, w in pairs(boardWindows()) do
      local s = periodLine(list, wid, w)
      if s then
        live(s)
        for k = s + 1, #list do
          local m = list[k]
          if m.k == "board" and type(m.x) == "table" and m.x.w == wid then pin[k] = true end
        end
      end
    end
  end
  local R = ns.SV and ns.SV.bookmarks
  for _, rec in ipairs(type(R) == "table" and type(R.list) == "table" and R.list or {}) do
    local sp = type(rec) == "table" and rec.span
    if type(sp) == "table" and rec.char == ns.guid then
      local a, b = indexOf(list, sp.from), indexOf(list, sp.to)
      if a then pin[a] = true end
      if b then pin[b] = true end
    end
  end
  return pin, floor
end

function M.Prune(C, now)
  local list = C.list
  local keep = M.Keep()
  local lastFight, lastEnd
  for i = #list, 1, -1 do
    local k = list[i].k
    if k == "fight" and not lastFight then lastFight = i end
    if k == "fightend" and not lastEnd then lastEnd = i end
    if lastFight and lastEnd then break end
  end
  local pin, floor = M.Pins(C)
  local out, carry, carryBest = {}, nil, nil
  local folded, dropped = 0, 0
  for i, m in ipairs(list) do
    local tier = M.KINDS[m.k] or "coarse"
    local expired = (now - (m.t or 0)) > (keep[tier] or keep.coarse) and i ~= lastFight and i ~= lastEnd
      and not pin[i]
    -- (P2) after a live span's first line, nothing is dropped: a day line or a notice folds like the others
    if expired and (tier == "days" or tier == "notice") and not (floor and i > floor) then
      carry, carryBest = nil, nil
      dropped = dropped + 1
    elseif expired then
      carry = joined(carry, m.d)
      carryBest = mergeBest(carryBest, m.b)
      folded = folded + 1
    else
      if carry then m.d = joined(carry, m.d) end
      if carryBest then m.b = mergeBest(carryBest, m.b) end
      carry, carryBest = nil, nil
      out[#out + 1] = m
    end
  end
  if carry or carryBest then
    -- the newest lines expired (a long time away): their segments belong to the open one
    if carry then Win.AddInto(C.w.acc, carry) end
    if carryBest then C.w.max = mergeBest(carryBest, C.w.max) end
  end
  C.list = out
  if folded > 0 then stat({ "folded" }, folded) end
  if dropped > 0 then stat({ "dropped" }, dropped) end
  return folded, dropped
end

local function close(a, b, id, extra)
  a, b = a or 0, b or 0
  local tol = 1e-6 * math.max(1, math.abs(a), math.abs(b))
  if id == TIME() then tol = tol + 0.01 + (extra or 0) end
  return math.abs(a - b) <= tol
end

---------------------------------------------------------------------------
-- (P2) The shadow check for the session and the boards' timers, which live tiles still read through their own
-- windows, against the sum of their segments: at every logout (a /reload's too), and when a board is paused or
-- stopped. (P1's check of a run at its end went with runs in P4.) marks.checks.session and
-- marks.checks.board, each { ok, bad, skip = { [why] = n }, last = { ... }, time = the largest gap in active seconds
-- seen, ms = the slowest check }. Active seconds may differ by the login's own segment: a window started at login can count the end of
-- the loading screen or not, as it was flushed before its base or after (HC-56); that much is allowed and the gap
-- is kept, to learn from.
---------------------------------------------------------------------------

local function mismatch(exp, got, timeTol)
  local ids = {}
  for cid in pairs(exp) do ids[cid] = true end
  for cid in pairs(got) do ids[cid] = true end
  for cid in pairs(ids) do
    local r, g = exp[cid] or {}, got[cid] or {}
    if not close(r.sum, g.sum, cid, cid == TIME() and timeTol or nil) then
      return { id = cid, run_v = r.sum, marks_v = g.sum, what = "sum" }
    elseif not close(r.count, g.count) then
      return { id = cid, run_v = r.count, marks_v = g.count, what = "count" }
    elseif r.stop ~= nil and g.stop ~= nil and r.stop ~= g.stop then
      return { id = cid, run_v = r.stop, marks_v = g.stop, what = "stop" }
    end
  end
  return nil
end

local checkT0              -- when the check under way began (W.ms): its time goes in checks.<name>.ms (the slowest)
local function slotResult(name, kind, detail)
  local K = tab(store().checks, name)
  if checkT0 then
    local ms = W.ms() - checkT0
    if ms > (K.ms or 0) then K.ms = ms end
    checkT0 = nil
  end
  if kind == "ok" then K.ok = (K.ok or 0) + 1; return end
  if kind == "skip" then
    local s = tab(K, "skip")
    s[detail] = (s[detail] or 0) + 1
    return
  end
  K.bad = (K.bad or 0) + 1
  local last = tab(K, "last")
  last[#last + 1] = detail
  while #last > CHECKS_KEPT do table.remove(last, 1) end
  ns.Log("warn", "Marks", "%s %s: %s is %s in the window, %s in its segments", name, tostring(detail.board or ""),
    tostring(detail.id), tostring(detail.run_v), tostring(detail.marks_v))
end

local function timeGap(name, exp, got)
  local a, b = exp[TIME()], got[TIME()]
  local gap = math.abs(((a and a.sum) or 0) - ((b and b.sum) or 0))
  local K = tab(store().checks, name)
  if gap > (K.time or 0) then K.time = gap end
end

--- The active seconds in the login lines' own segments from line `from` on (counted ones only, when given).
local function loginSeconds(list, from, counted)
  local s = 0
  for k = from, #list do
    local m = list[k]
    if m.k == "login" and (not counted or counted(k)) then
      local x = m.d and m.d[TIME()]
      s = s + (x and x.sum or 0)
    end
  end
  return s
end

--- The session's window against the sum of its segments, from its login line to now.
function M.CheckSession()
  checkT0 = W.ms()
  local s = ns.SV and ns.SV.windows and ns.SV.windows.session
  if type(s) ~= "table" or s.char ~= ns.guid then return slotResult("session", "skip", "no session window") end
  local C = mine()
  local list = C.list
  local i = latest(list, "login")
  if not i then return slotResult("session", "skip", "no login line") end
  if math.abs((s.start or 0) - (list[i].t or 0)) > 5 then
    return slotResult("session", "skip", "a session not from its login line")
  end
  local got = spanSum(C, i, nil)
  local exp = Win.Deltas(s, false)
  timeGap("session", exp, got)
  local bad = mismatch(exp, got, loginSeconds(list, i))
  if bad then
    bad.t = W.now()
    return slotResult("session", "bad", bad)
  end
  return slotResult("session", "ok")
end

--- A board window of this character (wid: its number) against the segments of its period, its pauses left out.
function M.CheckBoard(wid, w)
  if type(w) ~= "table" then return end
  checkT0 = W.ms()
  local C = mine()
  local list = C.list
  local i = periodLine(list, wid, w)
  if not i then return slotResult("board", "skip", "started before its lines") end
  local counted = stateFilter(list, i, boardStep(wid))
  local got = spanSum(C, i, nil, counted)
  local exp = Win.Deltas(w, false)
  timeGap("board", exp, got)
  local bad = mismatch(exp, got, loginSeconds(list, i + 1, counted))
  if bad then
    bad.t, bad.board = W.now(), wid
    return slotResult("board", "bad", bad)
  end
  return slotResult("board", "ok")
end

local function checkAtLogout()
  local ok, err = pcall(M.CheckSession)
  if not ok then noteError("check session", err) end
  for wid, w in pairs(boardWindows()) do
    local ok2, err2 = pcall(M.CheckBoard, wid, w)
    if not ok2 then noteError("check board", err2) end
  end
end

---------------------------------------------------------------------------
-- Notices: a build changed (HC, Diagnostics, a pack), a pack came or went, a tracker went on or off, the counters
-- changed. Per character: each character notes what changed since its own last load.
---------------------------------------------------------------------------

local NOTICE_BURST = 20   -- tracker notices in one go; past it, one line says how many

local function versionsNow()
  local v = { HardCounters = HC.VERSION }
  for _, p in ipairs(W.packAddons() or {}) do
    if type(p) == "table" and p.loaded and type(p.name) == "string" then v[p.name] = p.version or "?" end
  end
  return v
end

-- (HC-103) a dormant tracker reads as on whatever the player chose: not a choice, so no notice either way
local function dormantTracker(id)
  local t = ns.trackers and ns.trackers[id]
  return ns.IsDormant(id) or (type(t) == "table" and ns.IsDormant(t.pack))
end

local function trackersOn()
  local on = {}
  for _, id in ipairs(ns.trackerOrder or {}) do
    if not dormantTracker(id) and HC:IsTrackerOn(id) then on[id] = true end
  end
  return on
end

local function countersNow()
  local s = {}
  for id, c in pairs(ns.counters or {}) do
    if type(c) == "table" and c.active then s[id] = true end
  end
  return s
end

local function migrationsNow()
  local n = 0
  for _ in pairs(type(ns.SV.migrations) == "table" and ns.SV.migrations or {}) do n = n + 1 end
  return n
end

local function trackerNotices(C)
  local seen = tab(C, "seen")
  local now = trackersOn()
  if type(seen.tr) ~= "table" then seen.tr = now; return end
  for id in pairs(seen.tr) do if dormantTracker(id) then seen.tr[id] = nil end end  -- seen before it went dormant
  local changes = {}
  for id in pairs(now) do if not seen.tr[id] then changes[#changes + 1] = { id = id, on = true } end end
  for id in pairs(seen.tr) do if not now[id] then changes[#changes + 1] = { id = id, on = false } end end
  table.sort(changes, function(a, b) return a.id < b.id end)
  if #changes > NOTICE_BURST then
    M.Mark("tracker", { n = #changes })
  else
    for _, ch in ipairs(changes) do M.Mark("tracker", ch) end
  end
  seen.tr = now
end

local function notices(C)
  local seen = tab(C, "seen")
  local vers, cs, mig = versionsNow(), countersNow(), migrationsNow()
  if type(seen.v) == "table" then
    local migrated = seen.mig ~= nil and mig ~= seen.mig or nil
    local added, removed, examples = 0, 0, {}
    if type(seen.cs) == "table" then
      for id in pairs(cs) do if not seen.cs[id] then added = added + 1; if #examples < 5 then examples[#examples + 1] = id end end end
      for id in pairs(seen.cs) do if not cs[id] then removed = removed + 1 end end
    end
    local countersChanged = (added + removed) > 0 or nil
    local built = false
    local names = {}
    for name in pairs(vers) do names[#names + 1] = name end
    for name in pairs(seen.v) do if vers[name] == nil then names[#names + 1] = name end end
    table.sort(names)
    for _, name in ipairs(names) do
      local old, new = seen.v[name], vers[name]
      if old == nil then
        M.Mark("pack", { a = name, on = true, v = new })
      elseif new == nil then
        M.Mark("pack", { a = name, on = false, v = old })
      elseif old ~= new then
        M.Mark("build", { a = name, f = old, v = new, m = migrated, c = countersChanged })
        built = true
      end
    end
    if countersChanged and not built then
      M.Mark("counters", { add = added, del = removed, ex = examples, m = migrated })
    end
  end
  seen.v, seen.cs, seen.mig = vers, cs, mig
  trackerNotices(C)
end

---------------------------------------------------------------------------
-- What draws the lines
---------------------------------------------------------------------------

local state = { turned = {} }        -- this load only: quests just turned in (QUEST_REMOVED follows them)

local function num(v, what)
  if W.isSecret(v) then odd("secret: " .. what); return nil end
  return type(v) == "number" and v or nil
end

local function dayKey(t)
  local dsh = tonumber(ns.globalSettings and ns.globalSettings.dayStartHour) or 0
  return W.date("%Y-%m-%d", t - dsh * 3600)
end

local function timeCheck()
  if not (ns.ready and ns.guid) then return end
  local C = mine()
  local now = W.now()
  local key = dayKey(now)
  if C.day and C.day ~= key then M.Mark("day", { d = key }) end
  C.day = key
  if C.weekAt and now >= C.weekAt then
    M.Mark("week")
    C.weekAt = nil
  end
  if not C.weekAt then
    local s = W.weeklyResetIn()
    if s then C.weekAt = now + s elseif not state.noWeek then odd("no weekly reset time"); state.noWeek = true end
  end
end

local function groupCheck(atLogin)
  local C = mine()
  local n = W.groupSize()
  if n == nil then odd("group size unknown"); return end
  if not atLogin then stat({ "roster", "updates" }) end
  if C.group ~= nil and C.group ~= n then
    M.Mark("group", { f = C.group, s = n })
    if not atLogin then stat({ "roster", "changes" }) end
  end
  C.group = n
end

--- (P4) A dungeon visit just ended at its leave line: kept as a bookmark when it had real play (Options:
--- autoBookmarks), named after the instance. from: the id of its enter line.
local function keepVisit(from, leave, z)
  if not (from and leave) or not M.AutoKeep("run") then return end
  local s = M.Span(from, leave.i)
  if not s or (s.activeSeconds or 0) < M.Param("bookmarkMinActive") then return end
  if ns.BookmarkSpan then ns.BookmarkSpan(s, HC:ZoneName(z), "instance") end
end

--- (0.6) A span of a derived kind just closed (Spans.lua names it): kept as a bookmark when that kind's auto keep is
--- on and it had real play. from, to: line ids. src: the bookmark's From ("session", "boss").
local function keepDerived(kind, from, to, label)
  if not (from and to and M.AutoKeep(kind) and ns.BookmarkSpan) then return end
  local s = M.Span(from, to)
  if not s or (s.activeSeconds or 0) < M.Param("bookmarkMinActive") then return end
  -- (the same two lines kept before: a /reload inside a login's handling must not keep a session twice)
  for _, rec in ipairs(ns.BookmarkRows and ns.BookmarkRows() or {}) do
    local sp = rec.span
    if rec.char == ns.guid and type(sp) == "table" and sp.from == from and sp.to == to then return end
  end
  ns.BookmarkSpan(s, label, kind)
end
M.KeepDerived = keepDerived

local function instanceCheck(z)
  local C = mine()
  local inside = type(z) == "number" and z > (W.INSTANCE_BASE or 100000)
  if C.inst and C.inst ~= (inside and z or nil) then
    local was = C.inst
    local sw = spans(C).run
    local from = type(sw) == "table" and sw.state == "running" and sw.line or nil
    if not from then
      -- (a visit begun before P4 came: no run span, but its door line)
      local k = latest(C.list, "enter", function(m) return type(m.x) == "table" and m.x.z == was end)
      from = k and C.list[k].i or nil
    end
    local leave = M.Mark("leave", { z = was })
    C.inst = nil
    if leave then stopSpan(sw, leave.t, leave.i) end
    keepVisit(from, leave, was)
  end
  if inside and C.inst ~= z then
    local enter = M.Mark("enter", { z = z })
    C.inst = z
    if enter then
      stopSpan(spans(C).run, enter.t, enter.i)
      newSpan(C, "run", enter).z = z
    end
  end
end

--- PLAYER_ENTERING_WORLD: at a login, a /reload, and every loading screen (a dungeon's door). Runs after the
--- engine's and the runs' handlers (this file loads after theirs).
local function onEnteringWorld(_, isLogin, isReload)
  if not (ns.ready and ns.guid) then return end
  local C = mine()
  liveC = C
  watch(C.w)
  local first = not state.entered
  state.entered = true
  -- seconds not yet written when the last load ended were written at its logout, or lost in a crash: none are pending
  if first then C.w.pend = nil end
  -- (P2) the fight and the pull carry on in the open segment: the link isn't saved, so it is made again here
  for _, sw in pairs(spans(C)) do
    if type(sw) == "table" and sw.state == "running" then Win.OPEN[sw] = C.w end
  end
  if not first and not isLogin and not isReload then
    instanceCheck(ns.currentZone)              -- a loading screen only
    return
  end
  local list = C.list
  local last = list[#list]
  if ns.isInitialLogin then
    if last and last.k ~= "logout" then odd("login without a logout line", last.k) end
    if not C.w.base then rebase(C.w) end
    C.day = nil                                   -- a day that ended offline gets no line ("only while logged in")
    -- (P2) the last session's fight and pull end where it ended (its logout line, already counted in them); (P4) the
    -- dungeon run carries on while the character is still in that instance (instanceCheck below ends it if not)
    for kind, sw in pairs(spans(C)) do
      if not (kind == "run" and C.inst) then stopSpan(sw, last and last.t or W.now(), last and last.i) end
    end
    -- (0.6) the session that just ended (its login line to its logout line) is kept by itself when the player asked
    -- for that (autoKeep.session): here, not at the logout, where a /reload would take the logout line back
    if last and last.k == "logout" and M.AutoKeep("session") then
      local k = latest(list, "login")
      if k then keepDerived("session", list[k].i, last.i, nil) end
    end
    M.Mark("login")
  elseif last and last.k == "logout" then
    -- a /reload is not a line: the logout line it wrote goes, and its segment back into the open one
    table.remove(list)
    stat({ "kinds", "logout" }, -1)
    local w = C.w
    if last.d then
      local acc = joined(last.d, w.acc)
      w.acc = acc or {}
      -- (P2) a running fight or pull got that segment at the logout line: it is the open one's again
      for _, sw in pairs(spans(C)) do
        if type(sw) == "table" and sw.state == "running" then subInto(sw.acc, last.d) end
      end
    end
    if last.b then w.max = mergeBest(last.b, w.max) end
  elseif not C.w.base then
    rebase(C.w)
  end
  M.Prune(C, W.now())
  timeCheck()
  groupCheck(true)
  instanceCheck(ns.currentZone)
  -- (P4) inside an instance entered before P4 came: its run is the span from its door line, made once
  local rs = spans(C).run
  if C.inst and not (type(rs) == "table" and rs.state == "running") then
    local k = latest(C.list, "enter", function(m) return type(m.x) == "table" and m.x.z == C.inst end)
    if k then
      local sw = newSpan(C, "run", C.list[k])
      local acc, best = spanSum(C, k, #C.list)
      sw.acc, sw.max, sw.z = acc, copyBest(best), C.inst
    end
  end
  notices(C)
  if ns.isInitialLogin and W.inCombat() then C.fight = true end
end

--- Listen to a game event that this client may not have: a missing one is an oddity, not an error.
--- (Nothing is drawn before storage is attached and this load's first PLAYER_ENTERING_WORLD has been seen: a zone
--- change announced before it must not come before the login line.)
local function live() return ns.ready and ns.guid and ns.SV and state.entered end

local function listen(event, fn, always)
  local guarded = guard(event, fn)
  local ok, err = pcall(ns.On, event, function(...) if always or live() then guarded(...) end end, "Marks")
  if not ok then odd("no such event: " .. event, tostring(err)) end
end

local function callback(name, fn)
  local guarded = guard(name, fn)
  HC.RegisterCallback(M, name, function(...) if live() then guarded(...) end end)
end

listen("PLAYER_ENTERING_WORLD", onEnteringWorld, true)
listen("PLAYER_LOGOUT", function()
  checkAtLogout()                                  -- (P2) the session and the boards against their spans
  M.Mark("logout")
end)
listen("PLAYER_LEVEL_UP", function(_, level) M.Mark("level", num(level, "PLAYER_LEVEL_UP")) end)
listen("PLAYER_DEAD", function() M.Mark("death") end)
listen("PLAYER_REGEN_DISABLED", function()
  local C = mine()
  if C.fight then odd("a fight start inside a fight") end
  C.fight = true
  M.Mark("fight")
end)
listen("PLAYER_REGEN_ENABLED", function()
  local C = mine()
  if not C.fight then odd("a fight end without a start") end
  C.fight = nil
  M.Mark("fightend")
end)
-- The encounters open now, by id (true: one whose id didn't read). Several can be open at once: Zul'Farrak's
-- pyramid starts two 0.6 s apart and ends them apart (play 2026-12-14); that is counted, not an oddity.
local function openEncounters(C)
  if type(C.enc) ~= "table" then C.enc = C.enc and { [C.enc] = true } or {} end  -- (one number or true before)
  return C.enc
end
listen("ENCOUNTER_START", function(_, id, _, difficulty, size)
  local open = openEncounters(mine())
  local eid = num(id, "ENCOUNTER_START")
  if open[eid or true] then odd("an encounter start inside the same encounter", eid)
  elseif next(open) ~= nil then stat({ "encounters", "overlap" }) end
  open[eid or true] = true
  M.Mark("boss", { id = eid, d = num(difficulty, "ENCOUNTER_START difficulty"), s = num(size, "ENCOUNTER_START size") })
end)
listen("ENCOUNTER_END", function(_, id, _, _, _, success)
  local open = openEncounters(mine())
  local eid = num(id, "ENCOUNTER_END")
  if eid ~= nil and open[eid] then open[eid] = nil
  elseif open[true] then open[true] = nil                     -- started with an id that didn't read
  else odd("an encounter end without a start", eid) end
  local r
  if W.isSecret(success) then odd("secret: ENCOUNTER_END success")
  elseif success == 1 or success == true then r = "kill"
  elseif success == 0 or success == false then r = "wipe"
  else odd("ENCOUNTER_END success is neither", type(success)) end
  local m = M.Mark("bossend", { id = eid, r = r })
  -- (0.6) a kill kept by itself (autoKeep.boss): the span from its boss line
  if m and r == "kill" and M.AutoKeep("boss") then
    local C = mine()
    local k = latest(C.list, "boss", function(b) return type(b.x) == "table" and b.x.id == eid end)
    if k then keepDerived("boss", C.list[k].i, m.i, nil) end
  end
end)
listen("GROUP_ROSTER_UPDATE", function() groupCheck(false) end)
-- (do these exist on this client? counted only: a group size change is the line)
listen("GROUP_JOINED", function() stat({ "events", "GROUP_JOINED" }) end)
listen("GROUP_LEFT", function() stat({ "events", "GROUP_LEFT" }) end)
listen("QUEST_ACCEPTED", function(_, a1, a2)
  -- (Classic clients have given (questLogIndex, questID), newer ones (questID): note which this one gives)
  local sig = type(a1) .. "/" .. type(a2)
  local C = mine()
  if C.questSig ~= sig then odd("QUEST_ACCEPTED arguments " .. sig); C.questSig = sig end
  local id = num(type(a2) == "number" and a2 or a1, "QUEST_ACCEPTED")
  M.Mark("quest", id)
end)
listen("QUEST_TURNED_IN", function(_, id)
  local qid = num(id, "QUEST_TURNED_IN")
  if qid then state.turned[qid] = W.now() end
  M.Mark("questdone", qid)
end)
listen("QUEST_REMOVED", function(_, id)
  local qid = num(id, "QUEST_REMOVED")
  if not qid then return end
  stat({ "events", "QUEST_REMOVED" })
  local function near(t) return t and math.abs(W.now() - t) <= QUEST_GAP end
  if near(state.turned[qid]) then return end
  if near(state.abandoned) then state.abandoned = nil; return M.Mark("questdrop", qid) end
  -- the turn-in may come right after on some clients: look again in a moment
  W.after(1, guard("QUEST_REMOVED later", function()
    if near(state.turned[qid]) then return end
    if state.hooked then
      -- neither handed in nor abandoned: a failed or escort quest, or a way out the plan doesn't know
      return odd("a quest removed with no turn-in or abandon", qid)
    end
    M.Mark("questdrop", qid)  -- no Abandon to watch on this client: removed with no turn-in counts as dropped
  end))
end)

-- The player abandons a quest through the quest log's Abandon, or an addon calling it; its QUEST_REMOVED follows.
-- Newer clients have C_QuestLog.AbandonQuest() (the Forever client has no global AbandonQuest: play 2026-12-14),
-- older ones the global AbandonQuest(): hook whichever exist. Hooked once at the first load.
local function hookAbandon()
  if state.hookTried then return end
  state.hookTried = true
  local mark = function() state.abandoned = W.now() end
  local ql = rawget(_G, "C_QuestLog")
  local targets = {}
  if type(ql) == "table" and type(ql.AbandonQuest) == "function" then targets[#targets + 1] = { ql, "C_QuestLog.AbandonQuest" } end
  if type(rawget(_G, "AbandonQuest")) == "function" then targets[#targets + 1] = { nil, "AbandonQuest" } end
  if #targets == 0 then return odd("no such function: AbandonQuest") end
  for _, tg in ipairs(targets) do
    local ok, err = pcall(W.hook, tg[1] and "AbandonQuest" or tg[2], mark, tg[1])
    if ok then state.hooked = true else noteError("hook " .. tg[2], err) end
  end
end

callback("HC_ZONE_CHANGED", function(_, z) instanceCheck(z) end)
callback("HC_TRACKERS_CHANGED", function() trackerNotices(mine()) end)
--- A board's timer was paused, started, stopped or reset (UI/BoardModel.lua, ControlAll). w: the board's window on
--- this character after the action, was: its state before it. (P2) The line says the window (w = its number), its
--- state after (s), its period's start (p) and whether the action began that period (r: a reset, or a start after a
--- stop), so its timer can be read as a span; a pause or a stop checks the window against it.
function ns.MarkBoard(board, action, w, was)
  local ok, err = pcall(function()
    if type(board) ~= "table" then return end
    local x = { b = board.id, a = action }
    local mineW = type(w) == "table" and w.char == ns.guid and board.wid
    if mineW then
      x.w, x.s, x.p = board.wid, w.state, w.start
      if action == "reset" or (action == "start" and was == "stopped") then x.r = true end
    end
    M.Mark("board", x)
    if mineW and (action == "pause" or action == "stop") then M.CheckBoard(board.wid, w) end
  end)
  if not ok then noteError("board", err) end
end

---------------------------------------------------------------------------
-- The public API (P2; docs/API.md §5.2): lines, spans, kept spans. Copies only.
---------------------------------------------------------------------------

--- The lines of a character's timeline, newest first. opts = { kind = "fight" or { fight = true, ... }, since =
--- epoch, character = "current" (default) or a character key, limit = n }. Each { id, t, kind, active, zone, level,
--- gold, group, info } (info: what the kind says, a copy).
function HC:Marks(opts)
  opts = opts or {}
  local out = {}
  if not (ns.SV and ns.guid) then return out end
  local key = (opts.character == nil or opts.character == "current") and ns.guid or opts.character
  local C
  if key == ns.guid then C = mine() else
    local S = ns.SV.marks
    C = S and type(S.chars) == "table" and S.chars[key] or nil
    if type(C) ~= "table" or type(C.list) ~= "table" then return out end
    numbered(C)
  end
  local kinds = opts.kind
  if type(kinds) == "string" then kinds = { [kinds] = true } end
  local list = C.list
  for k = #list, 1, -1 do
    local m = list[k]
    if opts.since and (m.t or 0) < opts.since then break end
    if not kinds or kinds[m.k] then
      local c = type(m.c) == "table" and m.c or {}
      out[#out + 1] = { id = m.i, t = m.t, kind = m.k, active = m.a, zone = c.z, level = c.l, gold = c.g,
        group = c.n, info = type(m.x) == "table" and ns.U.deepcopy(m.x) or m.x }
      if opts.limit and #out >= opts.limit then break end
    end
  end
  return out
end

--- A span's sum (a live copy): HC:Span(fromLineId, toLineId or "now"), or a scope: HC:Span("session"), HC:Span("run")
--- (the dungeon run), HC:Span("fight"), HC:Span("pull"). opts.character: another character's
--- lines (between two of them, or from one to its last line). Returns the span, or nil and why.
function HC:Span(from, to, opts)
  if type(from) ~= "number" and type(from) ~= "string" then
    error("HardCounters: Span(from[, to, opts]): from must be a line id or a scope", 2)
  end
  local ok, s, why = pcall(M.Span, from, to, opts)
  if not ok then noteError("Span", s); return nil, "error" end
  return s, why
end

--- Keep a span as a bookmark (M7; the Timeline tab lists it). from: a line id; to: a line id, or nil / "now" (a line
--- is drawn now to end it). Returns the bookmark id, or nil and why. The two lines stay while the bookmark is kept.
function HC:KeepSpan(from, to, label)
  if type(from) ~= "number" then error("HardCounters: KeepSpan(from[, to, label]): from must be a line id", 2) end
  if label ~= nil and type(label) ~= "string" then error("HardCounters: KeepSpan(from, to, label): label must be a string", 2) end
  if not ns.ready then return nil, "storage not ready" end
  if to == nil or to == "now" then
    local m = M.Mark("line", { keep = true })
    if not m then return nil, "not ready" end
    to = m.i
  end
  local s, why = M.Span(from, to)
  if not s then return nil, why end
  return ns.BookmarkSpan(s, label)
end

--- (P4) Is the character in a dungeon run now (inside an instance, its run span going on)?
function HC:IsInRun()
  local sw = M.SpanWindow("run")
  return sw ~= nil and sw.state == "running"
end

--- (P4) The dungeon run's name: its instance's ("The Deadmines"), or nil before the first.
function M.RunName()
  local sw = M.SpanWindow("run")
  return sw and sw.z and HC:ZoneName(sw.z) or nil
end

--- (P4) Draw a line on the timeline now, by hand: label (optional) names it. Returns the line id, or nil when there is
--- no character yet.
function HC:DrawLine(label)
  if label ~= nil and type(label) ~= "string" then error("HardCounters: DrawLine([label]): label must be a string", 2) end
  local m = M.Mark("line", { n = (label and label ~= "") and label:sub(1, 64) or nil })
  return m and m.i or nil
end

--- The latest line drawn by hand (not the one a kept span drew to end itself), or nil: { id, t, name }.
function M.LastDrawn()
  local list = M.List()
  for k = #list, 1, -1 do
    local m = list[k]
    if m.k == "line" and not (type(m.x) == "table" and m.x.keep) then
      return { id = m.i, t = m.t, name = type(m.x) == "table" and m.x.n or nil }
    end
  end
  return nil
end

--- (0.6) A snapshot line: play went on for M.Param("tickEvery") active seconds with no line drawn. It says nothing
--- by itself; its segment is a data point, so a long farm reads as a curve and not as one sum (Recap's pace strip).
local function tickCheck()
  if not live() then return end
  local every = M.Param("tickEvery")
  if not every or every <= 0 then return end
  if HC.IsActive and not HC:IsActive() then return end
  local C = mine()
  local last = C.list[#C.list]
  if last and (activeNow() - (last.a or 0)) >= every then M.Mark("tick") end
end
M.TickCheck = tickCheck

--- (0.6) A line of a registered kind, drawn by a pack (HC:Mark). info: a number, a string (clipped) or a flat table
--- of those (at most 8 fields): saved with the line.
function M.MarkOf(kind, info)
  if not M.KIND_DEFS[kind] then return nil, "unknown kind (HC:RegisterLineKind first)" end
  local x
  if type(info) == "table" then
    x = {}
    local n = 0
    for k, v in pairs(info) do
      if n >= 8 then break end
      if (type(k) == "string" or type(k) == "number") and (type(v) == "number" or type(v) == "boolean" or type(v) == "string") then
        x[k] = clip(v)
        n = n + 1
      end
    end
  elseif info ~= nil then
    x = clip(info)
  end
  local m = M.Mark(kind, x)
  if not m then return nil, "not ready" end
  return m.i
end

--- (0.6) The lines and the open state of a character's timeline, for the modules that read it (Spans.lua, Recap.lua):
--- the saved table itself, read only. key nil or "current": the logged-in character. Returns C (C.list) or nil.
function M.Timeline(key)
  if not (ns.SV and ns.guid) then return nil end
  if key == nil or key == "current" or key == ns.guid then return mine() end
  local S = ns.SV.marks
  local C = S and type(S.chars) == "table" and S.chars[key] or nil
  if type(C) ~= "table" or type(C.list) ~= "table" then return nil end
  return numbered(C)
end

--- (0.6) What happened between line index i and j (j nil: the last line), by kind, and the moments worth a word:
--- { n = lines, kinds = { [kind] = count }, kills, wipes, deaths, levels, questsDone, fights, bossKills = { ids } }.
function M.Census(list, i, j)
  local out = { n = 0, kinds = {}, kills = 0, wipes = 0, deaths = 0, levels = 0, questsDone = 0, fights = 0 }
  for k = (i or 0) + 1, j or #list do
    local m = list[k]
    if m then
      out.n = out.n + 1
      out.kinds[m.k] = (out.kinds[m.k] or 0) + 1
      if m.k == "bossend" and type(m.x) == "table" then
        if m.x.r == "kill" then out.kills = out.kills + 1 elseif m.x.r == "wipe" then out.wipes = out.wipes + 1 end
      elseif m.k == "death" then out.deaths = out.deaths + 1
      elseif m.k == "level" then out.levels = out.levels + 1
      elseif m.k == "questdone" then out.questsDone = out.questsDone + 1
      elseif m.k == "fight" then out.fights = out.fights + 1 end
    end
  end
  return out
end

--- (0.6) One counter's sum over the segments after line index i up to j (j nil: to now), cut into n buckets of equal
--- wall time: { t0, t1, step, values = { n sums }, active = { n active seconds }, max }. A segment's sum is spread
--- over the wall time it covers, so a long folded segment reads flat rather than as one spike. measure: "sum"
--- (default) or "count". openD: the open segment's deltas when the caller already has them (M.OpenDeltas: one read
--- for several counters). Returns nil when the span has no length.
function M.OpenDeltas(C)
  return C.w and C.w.base and openDeltas(C.w) or nil
end

function M.Series(C, i, j, counterId, n, measure, openD)
  local list = C.list
  local first = list[i]
  if not first then return nil end
  local openToo = j == nil
  local t0 = first.t or 0
  local t1 = openToo and W.now() or ((list[j] and list[j].t) or t0)
  if t1 <= t0 then return nil end
  n = n or M.Param("seriesBuckets")
  measure = measure or "sum"
  local step = (t1 - t0) / n
  local values, active = {}, {}
  for b = 1, n do values[b], active[b] = 0, 0 end
  local function spread(a, b, v, act)
    if b <= a then b = a + 0.001 end
    local from = math.min(n, math.max(1, math.floor((a - t0) / step) + 1))
    local to = math.min(n, math.floor((b - t0 - 1e-9) / step) + 1)
    if to < from then to = from end
    local len = b - a
    for k = from, to do
      local lo, hi = t0 + (k - 1) * step, t0 + k * step
      local part = (math.min(b, hi) - math.max(a, lo)) / len
      if part > 0 then
        values[k] = values[k] + v * part
        active[k] = active[k] + act * part
      end
    end
  end
  local TID = TIME()
  local prevT = t0
  for k = i + 1, j or #list do
    local m = list[k]
    local d = m.d
    local x = d and d[counterId]
    local T = d and d[TID]
    spread(prevT, m.t or prevT, x and x[measure] or 0, T and T.sum or 0)
    prevT = m.t or prevT
  end
  local od = openToo and (openD or M.OpenDeltas(C)) or nil
  if od then
    local x, T = od[counterId], od[TID]
    spread(prevT, t1, x and x[measure] or 0, T and T.sum or 0)
  end
  local top = 0
  for b = 1, n do if values[b] > top then top = values[b] end end
  return { t0 = t0, t1 = t1, step = step, values = values, active = active, max = top }
end

ns.OnReady(function()
  for _, e in ipairs(early) do odd(e[1], e[2]) end
  hookAbandon()
  early = {}
  ns.RECORD_MIN_ACTIVE = M.Param("bookmarkMinActive")
  ns.Every(60, guard("tick", tickCheck))
  ns.Every(60, guard("day", timeCheck))
  ns.Every(3600, guard("prune", function() if ns.guid then M.Prune(mine(), W.now()) end end))
end)

--- For /hc report: counts only (lines per kind, checks, errors, oddities).
function M.Summary()
  local S = ns.SV and ns.SV.marks
  if type(S) ~= "table" then return nil end
  local lines = 0
  for _, C in pairs(S.chars or {}) do
    if type(C) == "table" and type(C.list) == "table" then lines = lines + #C.list end
  end
  local oddN = {}
  for k, o in pairs(S.odd or {}) do if type(o) == "table" then oddN[k] = o.n end end
  local K = S.checks or {}
  -- (0.6) the parameters the player moved off their defaults, and how many spans each derived kind reads now
  local params
  for key, p in pairs(M.PARAMS) do
    local v = M.Param(key)
    if v ~= p.default then params = params or {}; params[key] = v end
  end
  local derived
  if ns.Spans and ns.guid then
    local okD, d = pcall(ns.Spans.Counts)
    derived = okD and d or nil
  end
  return {
    params = params, derived = derived,
    lines = lines, kinds = S.stats and ns.U.copy(S.stats.kinds or {}), close = S.stats and ns.U.copy(S.stats.close or {}),
    checks = {
      session = K.session and { ok = K.session.ok, bad = K.session.bad, time = K.session.time } or nil,
      board = K.board and { ok = K.board.ok, bad = K.board.bad, time = K.board.time } or nil },
    errors = S.errors and S.errors.n or nil, odd = oddN,
  }
end
