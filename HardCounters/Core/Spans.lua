-- Derived spans (0.6, DESIGN §24): what runs were, read off the timeline instead of being started and stopped.
--
-- A run used to be a thing with a state: started, paused, parked, left open by mistake (run #65 stayed open six days
-- and kept every dungeon run out). The timeline (Marks.lua) already holds the lines a run was made of, so a run is
-- now a question asked of it: "the spans between a dungeon's door lines", "between a login and its logout", "between
-- two of my own lines". Nothing is open, nothing is stored: a derived span is two line ids found on read, and its
-- numbers are the sum of the segments between them (Marks.Span) when someone looks. Keeping one makes a bookmark.
--
-- A span kind says which lines open and close it:
--   session   login -> logout (a relog inside Marks.Param("sessionJoin") seconds joins the two: one sitting)
--   run       a dungeon's enter -> its leave (the live `run` scope is the newest of these)
--   boss      boss -> bossend of the same encounter (info.r: "kill" or "wipe")
--   fight     fight -> fightend (kept a day by default, like its lines)
--   level     one level line -> the next: what a level took
--   day       one day line -> the next (only days you played across midnight have both ends)
--   lap       one line of yours -> the next line of yours: /hc line as a lap button (what splits were)
--   quest     a quest taken -> the same quest done
--   group     the group forming -> it breaking up
-- A pack adds its own with HC:RegisterSpanKind (and its own lines with HC:RegisterLineKind, HC:DrawMark).
--
-- A derived span: { kind, from = line id, to = line id (nil while it is still going), start, stop (nil: now), open,
-- active = active seconds (from the lines' own clock reading: no summing), gold = copper owned at its end less at
-- its start, zone = where it began, level, info = what its lines say (a copy) }.
local ADDON, ns = ...

local HC, W, U = ns.HC, ns.wow, ns.U
local M = ns.Marks
local pairs, ipairs, type, tostring = pairs, ipairs, type, tostring

local S = {}
ns.Spans = S

S.ORDER = {}                 -- kind ids, in the order they were registered (the Timeline tab's tree)
S.KINDS = {}                 -- [id] = def

local function tx(m) return type(m.x) == "table" and m.x or {} end

---------------------------------------------------------------------------
-- Scans: each walks the lines once, oldest first, and calls emit(i, j, info) with two indices (j nil: still open).
---------------------------------------------------------------------------

--- open -> close, paired by key(line) (nil: one at a time). A second open of the same key ends the first there.
--- drop: kinds that end every open one without a span (a login: the fight it interrupted has no end line).
local function pairScan(def)
  local openKind, closeKind, key, drop = def.open, def.close, def.key, def.drop
  return function(list, emit, live)
    local open = {}
    for k = 1, #list do
      local m = list[k]
      local kind = m.k
      if kind == openKind and (not def.accept or def.accept(m)) then
        local id = key and key(m) or true
        if id == nil then id = true end
        local was = open[id]
        if was then
          -- (before: the old one ended at the last line before this open, not at it: a login after a crash)
          local j = def.before and (k - 1) or k
          if j > was then emit(was, j) end
        end
        open[id] = k
      elseif kind == closeKind then
        local id = key and key(m) or true
        if id == nil then id = true end
        local a = open[id]
        if a then
          emit(a, k)
          open[id] = nil
        end
      elseif drop and drop[kind] then
        for id in pairs(open) do open[id] = nil end
      end
    end
    if live then for _, a in pairs(open) do emit(a, nil) end end
  end
end

--- One line -> the next of the same kind: every line both ends a span and begins the next.
local function chainScan(def)
  local kind, accept = def.open, def.accept
  return function(list, emit, live)
    local prev
    for k = 1, #list do
      local m = list[k]
      if m.k == kind and (not accept or accept(m)) then
        if prev then emit(prev, k) end
        prev = k
      end
    end
    if live and prev then emit(prev, nil) end
  end
end

--- The group forming (size above 1) -> breaking up (back to 1 or none).
local function groupScan(list, emit, live)
  local open
  for k = 1, #list do
    local m = list[k]
    if m.k == "group" then
      local s = tx(m).s or 0
      if s > 1 and not open then open = k
      elseif s <= 1 and open then emit(open, k); open = nil end
    end
  end
  if live and open then emit(open, nil) end
end

---------------------------------------------------------------------------
-- The registry
---------------------------------------------------------------------------

--- def = { title, plural, open = line kind, close = line kind (nil with chain), chain = true (one line to the next
--- of the same kind), key = function(line) -> what pairs an open with its close, accept = function(line) -> bool,
--- drop = { [line kind] = true }, info = function(openLine, closeLine or nil) -> table, scan = function(list, emit,
--- live) (instead of open/close), tip }. Internal: packs come through HC:RegisterSpanKind.
function S.Register(id, def)
  if S.KINDS[id] then return false, "span kind already registered: " .. tostring(id) end
  def.id = id
  def.scan = def.scan or (def.chain and chainScan(def) or pairScan(def))
  S.KINDS[id] = def
  S.ORDER[#S.ORDER + 1] = id
  S.cache = nil
  return true
end

S.Register("session", { title = "Session", plural = "Sessions", open = "login", close = "logout", before = true,
  tip = "From a login to its logout. A relog within a few minutes counts as the same sitting (Options, Timeline)." })
S.Register("run", { title = "Dungeon run", plural = "Dungeon runs", open = "enter", close = "leave",
  info = function(a) return { z = tx(a).z } end,
  tip = "From a dungeon's door to the way out. The run scope on a tile is the newest of these." })
S.Register("boss", { title = "Boss fight", plural = "Boss fights", open = "boss", close = "bossend",
  key = function(m) return tx(m).id end, drop = { login = true },
  info = function(a, b) return { id = tx(a).id, r = b and tx(b).r or nil, d = tx(a).d, s = tx(a).s } end,
  tip = "From a boss fight's start to its end, killed or lost." })
S.Register("fight", { title = "Fight", plural = "Fights", open = "fight", close = "fightend", drop = { login = true },
  tip = "Every fight, from combat starting to combat ending. Fight lines are kept a day unless you change that." })
S.Register("level", { title = "Level", plural = "Levels", open = "level", chain = true,
  info = function(a, b) return { l = type(a.x) == "number" and a.x or (a.c and a.c.l), to = b and type(b.x) == "number" and b.x or nil } end,
  tip = "From one level up to the next: what each level took." })
S.Register("day", { title = "Day", plural = "Days", open = "day", chain = true,
  tip = "From one midnight to the next, for days you were playing across midnight." })
S.Register("lap", { title = "Lap", plural = "Your laps", open = "line", chain = true,
  accept = function(m) return not tx(m).keep end,
  info = function(a, b) return { n = tx(a).n, to = b and tx(b).n or nil } end,
  tip = "From one line you drew to the next: Mark in timeline (or /hc line) works as a lap button." })
S.Register("quest", { title = "Quest", plural = "Quests", open = "quest", close = "questdone",
  key = function(m) return type(m.x) == "number" and m.x or nil end,
  info = function(a) return { q = type(a.x) == "number" and a.x or nil } end, noTail = true,
  tip = "From taking a quest to handing it in." })
S.Register("group", { title = "Group", plural = "Groups", scan = groupScan,
  info = function(a) return { s = tx(a).s } end,
  tip = "From a group forming to it breaking up." })

---------------------------------------------------------------------------
-- Deriving
---------------------------------------------------------------------------

local function activeNow()
  local o = ns.totals and ns.totals[ns.TIME_ID]
  return ((o and o.s) or 0) + (ns.PendingActive and ns.PendingActive() or 0)
end

local function build(C, def, mine)
  local list = C.list
  local out = {}
  local function emit(i, j, info)
    local a, b = list[i], j and list[j] or nil
    if not a then return end
    local sp = { kind = def.id, from = a.i, to = b and b.i or nil, start = a.t, stop = b and b.t or nil,
      open = b == nil or nil, zone = a.c and a.c.z or nil, level = a.c and a.c.l or nil }
    if b then
      sp.active = math.max(0, (b.a or 0) - (a.a or 0))
      if a.c and b.c and a.c.g and b.c.g then sp.gold = b.c.g - a.c.g end
    end
    if info == nil and def.info then
      local ok, x = pcall(def.info, a, b)
      info = ok and x or nil
    end
    sp.info = info
    out[#out + 1] = sp
  end
  -- (live: an unclosed span runs to now for the logged-in character; another character's ends nowhere, so it is left out)
  local ok, err = pcall(def.scan, list, emit, mine and not def.noTail)
  if not ok then M.NoteError("derive " .. tostring(def.id), err) end
  table.sort(out, function(x, y)
    if x.start ~= y.start then return (x.start or 0) > (y.start or 0) end
    return (x.from or 0) > (y.from or 0)
  end)
  return out
end

--- Sessions a short relog apart are one sitting: the earlier one's login to the later one's logout.
local function joinSessions(out)
  local gap = M.Param("sessionJoin")
  if not gap or gap <= 0 then return out end
  local res = {}
  for i = #out, 1, -1 do                       -- oldest first
    local sp = out[i]
    local prev = res[#res]
    if prev and prev.stop and sp.start - prev.stop <= gap then
      prev.to, prev.stop, prev.open = sp.to, sp.stop, sp.open
      if sp.active and prev.active then prev.active = prev.active + sp.active else prev.active = nil end
      if sp.gold and prev.gold then prev.gold = prev.gold + sp.gold else prev.gold = nil end
      prev.info = prev.info or {}
      prev.info.n = (prev.info.n or 1) + 1
    else
      res[#res + 1] = sp
    end
  end
  local rev = {}
  for i = #res, 1, -1 do rev[#rev + 1] = res[i] end
  return rev
end

local function signature(C)
  local list = C.list
  local first, last = list[1], list[#list]
  return tostring(C.seq) .. ":" .. #list .. ":" .. tostring(first and first.i) .. ":" .. tostring(last and last.i)
    .. ":" .. tostring(M.Param("sessionJoin"))
end

--- Every span of a kind on a character's timeline, newest first (cached until a line is drawn or expires; the open
--- one's active seconds and gold are read fresh). Read only: HC:Spans hands out copies.
function S.All(kind, character)
  local def = S.KINDS[kind]
  local C = M.Timeline(character)
  if not (def and C) then return {} end
  local mine = C == M.Timeline()
  local cache = S.cache
  local sig = signature(C)
  if not cache or cache.C ~= C or cache.sig ~= sig then
    cache = { C = C, sig = sig, by = {} }
    S.cache = cache
  end
  local out = cache.by[kind]
  if not out then
    out = build(C, def, mine)
    if kind == "session" then out = joinSessions(out) end
    cache.by[kind] = out
  end
  if mine then
    for _, sp in ipairs(out) do
      if sp.open then
        local a = M.Timeline().list[M.IndexOf(C.list, sp.from) or 0]
        if a then
          sp.active = math.max(0, activeNow() - (a.a or 0))
          local g = W.money()
          if a.c and a.c.g and type(g) == "number" and g > 0 then sp.gold = g - a.c.g end
        end
      else
        break                                  -- (newest first: the open ones lead; a closed one ends the look)
      end
    end
  end
  return out
end

--- How many spans each kind reads now: { [kind] = n } (the tree's counts, /hc report).
function S.Counts(character)
  local out = {}
  for _, id in ipairs(S.ORDER) do out[id] = #S.All(id, character) end
  return out
end

--- The newest span of a kind (open or not), or nil.
function S.Latest(kind, character)
  return S.All(kind, character)[1]
end

--- The span of `kind` with these two lines, or nil (a row's key back to its span).
function S.Find(kind, from, to, character)
  for _, sp in ipairs(S.All(kind, character)) do
    if sp.from == from and sp.to == to then return sp end
  end
  return nil
end

--- A derived span's sum (Marks.Span's table), or nil and why.
function S.Sum(sp)
  if type(sp) ~= "table" then return nil, "no span" end
  return M.Span(sp.from, sp.to)
end

---------------------------------------------------------------------------
-- Public API (docs/API.md §5.3)
---------------------------------------------------------------------------

--- The kinds of span the timeline can be read as: { { id, title, plural, tip, auto = kept as bookmarks by itself } }.
function HC:SpanKinds()
  local out = {}
  for _, id in ipairs(S.ORDER) do
    local d = S.KINDS[id]
    out[#out + 1] = { id = id, title = d.title, plural = d.plural, tip = d.tip, auto = M.AutoKeep(id), pack = d.pack }
  end
  return out
end

--- The spans of one kind, newest first (copies). opts = { character = "current" (default) or a character key,
--- limit = n, since = epoch, open = false (leave out the one still going) }. Each { kind, from, to, start, stop, open,
--- active, gold, zone, level, info }; HC:Span(from, to) gives its numbers.
function HC:Spans(kind, opts)
  if type(kind) ~= "string" then error("HardCounters: Spans(kind[, opts]): kind must be a string", 2) end
  opts = opts or {}
  local out = {}
  local ok, all = pcall(S.All, kind, opts.character)
  if not ok then M.NoteError("Spans", all); return out end
  for _, sp in ipairs(all) do
    if opts.since and (sp.start or 0) < opts.since then break end
    if not (opts.open == false and sp.open) then
      out[#out + 1] = U.deepcopy(sp)
      if opts.limit and #out >= opts.limit then break end
    end
  end
  return out
end

--- A pack's own kind of span, read between its own lines: id is namespaced ("mypack:wave"); def = { title, plural,
--- open = a line kind, close = a line kind (or chain = true: one open line to the next), tip }. Returns true, or
--- false and why.
function HC:RegisterSpanKind(id, def)
  if type(id) ~= "string" or not id:match("^[%w_]+:[%w_.%-]+$") then
    return false, "a span kind must be namespaced, e.g. \"mypack:wave\""
  end
  if type(def) ~= "table" or type(def.title) ~= "string" or type(def.open) ~= "string" then
    return false, "def.title and def.open (a line kind) are required"
  end
  if not M.KINDS[def.open] then return false, "no such line kind: " .. def.open end
  if not def.chain and (type(def.close) ~= "string" or not M.KINDS[def.close]) then
    return false, "def.close must be a line kind (or chain = true)"
  end
  return S.Register(id, { title = def.title, plural = type(def.plural) == "string" and def.plural or def.title,
    open = def.open, close = def.close, chain = def.chain and true or nil, pack = true,
    tip = type(def.tip) == "string" and def.tip or nil,
    info = function(a, b) return { a = U.deepcopy(a.x), b = b and U.deepcopy(b.x) or nil } end })
end

--- A pack's own kind of line (see Marks.RegisterKind): kind is namespaced; def = { tier, group, title, words }.
function HC:RegisterLineKind(kind, def)
  return M.RegisterKind(kind, def)
end

--- Draw a line of a registered kind now. info: a number, a string or a flat table of those. Returns the line id, or
--- nil and why.
function HC:DrawMark(kind, info)
  if type(kind) ~= "string" then error("HardCounters: DrawMark(kind[, info]): kind must be a string", 2) end
  local ok, id, why = pcall(M.MarkOf, kind, info)
  if not ok then M.NoteError("DrawMark", id); return nil, "error" end
  return id, why
end

--- The timeline's clocks in one read (DESIGN §24.1): the character's one running clock and what hangs off it.
--- { active = active seconds on this character ever (the clock every line is stamped with), lines = lines kept,
--- since = the oldest line's time, session = { start, active } or nil, run = { start, active, open, zone } or nil,
--- lastLine = { id, t, kind } }. A board's own timer is its window's (HC:BoardClock, UI): not here.
function HC:Clock()
  local C = M.Timeline()
  if not C then return nil end
  local list = C.list
  local out = { active = activeNow(), lines = #list, since = list[1] and list[1].t or nil }
  local last = list[#list]
  if last then out.lastLine = { id = last.i, t = last.t, kind = last.k } end
  local se = S.Latest("session")
  if se and se.open then out.session = { start = se.start, active = se.active } end
  local run = S.Latest("run")
  if run then out.run = { start = run.start, active = run.active, open = run.open or false, zone = run.info and run.info.z } end
  return out
end
