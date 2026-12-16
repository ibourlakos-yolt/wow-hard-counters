-- Bookmarks (HC-101 P4, 2026-12-16; DESIGN §22.3): a span of the timeline you kept, with its numbers copied out, so
-- it never expires. Runs went with P4: nothing is "open" any more, so nothing can be left open (the parked-run bug of
-- 2026-12-05 was that class). A bookmark comes from:
--   - a dungeon: every visit worth a record (RECORD_MIN_ACTIVE) is kept as you leave, the span between its door
--     lines (Marks.lua, src "instance", named after the instance; Options: autoBookmarks);
--   - a board's timer: its menu keeps the period its clock counted (ns.BookmarkWindow, src "board"), and Reset keeps
--     it by itself when it had real play;
--   - you: a span picked on the Timeline tab, or /hc bookmark from the last line you drew (src "span");
--   - an addon: HC:KeepSpan (src "span").
-- Saved runs became bookmarks at the migration of P4 (Migrations.lua, "hc101p4"); their records keep the shape.
--
-- Storage: HardCountersDB.bookmarks = { list = { newest first }, nextId }. Not in LibGranaryDB. A record:
--   { id, label, char, charName, src, start, stop, elapsed, pausedSeconds, activeSeconds, mainZone,
--     deltas = { [counterId] = { sum, count, start, stop, lo, hi, by = { [dim] = top members } } },
--     live = { [counterId] = { max = best single value, m = every member of a big dimension (items), n } },
--     span = { from, to, paused } (the two lines, pinned while kept), notes = { { t, kind, info } } (notices it
--     crossed, P3), notesMore, board, boardId, atReset (a board's), splits (a run's, before P4: kept, never made
--     again) }
local ADDON, ns = ...

local HC, U, W = ns.HC, ns.U, ns.wow
local pairs, ipairs, type, tostring, error, next = pairs, ipairs, type, tostring, error, next

local TOP_KEEP = 25            -- members of a breakdown a bookmark keeps (the rest in "other")
local ITEMS_KEEP = 500         -- members of a big dimension (items) a bookmark lists
local TIME = ns.TIME_ID

local function store()
  local SV = ns.SV
  SV.bookmarks = type(SV.bookmarks) == "table" and SV.bookmarks or {}
  local B = SV.bookmarks
  B.list = type(B.list) == "table" and B.list or {}
  B.nextId = B.nextId or 1
  return B
end
ns.BookmarkStore = store

--- Active seconds under which a window or a dungeon visit is not worth a bookmark (DESIGN §16.3).
ns.RECORD_MIN_ACTIVE = 300

---------------------------------------------------------------------------
-- Records
---------------------------------------------------------------------------

--- Keep the `n` largest members (by absolute value); the rest are summed into "other".
local function trimTop(m, n)
  local keys = {}
  for k in pairs(m) do keys[#keys + 1] = k end
  if #keys <= n then return U.copy(m) end
  table.sort(keys, function(x, y)
    local ax, ay = math.abs(m[x]), math.abs(m[y])
    if ax ~= ay then return ax > ay end
    return tostring(x) < tostring(y)
  end)
  local out = {}
  for i = 1, n do out[keys[i]] = m[keys[i]] end
  local rest = 0
  for i = n + 1, #keys do rest = rest + m[keys[i]] end
  if rest ~= 0 then out.other = (out.other or 0) + rest end
  return out
end

local function trimmedDeltas(d, n)
  local out = {}
  for id, x in pairs(d) do
    local y = { sum = x.sum, count = x.count, start = x.start, stop = x.stop }
    if x.start ~= nil or x.stop ~= nil or x.lo ~= nil then
      -- a stock's lowest and highest level over the record (HC-27): seen while it counted, or where it began or ended
      local lo, hi = x.lo, x.hi
      for i = 1, 2 do
        local l = i == 1 and x.start or x.stop
        if l ~= nil then
          if lo == nil or l < lo then lo = l end
          if hi == nil or l > hi then hi = l end
        end
      end
      y.lo, y.hi = lo, hi
    end
    if x.by then
      y.by = {}
      for dim, mb in pairs(x.by) do y.by[dim] = trimTop(mb, n) end
    end
    out[id] = y
  end
  return out
end
ns.TrimmedDeltas = trimmedDeltas

--- The zone with the most active seconds (zone keys are numbers, HC-25; the "other" bucket never wins).
local function mainZone(d)
  local t = d[TIME] and d[TIME].by and d[TIME].by.zone
  if not t then return nil end
  local best, bv
  for k, v in pairs(t) do if type(k) == "number" and (not bv or v > bv) then best, bv = k, v end end
  return best
end
ns.MainZone = mainZone

--- The big dimension a counter lists in a bookmark (its first: Farmer's items), or nil.
local function itemDim(c)
  return c and c.bigDims and c.bigDims[1] or nil
end
ns.BookmarkItemDim = itemDim

local function cleanLabel(label)
  return (type(label) == "string" and label ~= "") and label:sub(1, 64) or nil
end

--- Put a record at the head of the list (capped) and tell everyone. Returns its id.
local function keep(rec)
  local B = store()
  rec.id = B.nextId
  B.nextId = rec.id + 1
  table.insert(B.list, 1, rec)
  local max = (ns.settings and ns.settings.maxBookmarks) or 500
  while #B.list > max do table.remove(B.list) end
  ns.Fire("HC_BOOKMARK_ADDED", rec.id)
  return rec.id
end
ns.KeepRecord = keep

local function newRecord(label, src)
  local info = W.entityInfo()
  return { label = cleanLabel(label), char = ns.guid, charName = info.name, src = src, live = {} }
end

--- A board's timer as a bookmark, from its window's snapshot (Win.Snapshot): every counter (rec.partial only for a
--- window that watched some: snap.partial), with the best single values it kept, but no item lists (HC-2(c)).
--- from = { board, boardId, atReset }. Returns the bookmark id.
function ns.BookmarkWindow(snap, label, from)
  if not (ns.ready and type(snap) == "table") then return nil end
  local rec = newRecord(label, "board")
  rec.partial = snap.partial or nil
  rec.start, rec.stop, rec.elapsed, rec.activeSeconds = snap.start, snap.stop, snap.elapsed or 0, snap.active or 0
  rec.deltas = trimmedDeltas(snap.deltas or {}, TOP_KEEP)
  for cid, m in pairs(type(snap.max) == "table" and snap.max or {}) do rec.live[cid] = { max = U.copy(m) } end
  rec.pausedSeconds = math.max(0, (rec.stop or rec.start) - rec.start - rec.elapsed)
  rec.mainZone = mainZone(rec.deltas) or (type(ns.currentZone) == "number" and ns.currentZone or nil)
  if type(from) == "table" then rec.board, rec.boardId, rec.atReset = from.board, from.boardId, from.atReset or nil end
  return keep(rec)
end

local NOTES_KEEP = 20          -- notices a bookmark says it crossed (P3: a build changed, trackers off ...)
local PACE_COUNTERS = 8        -- flows a record keeps a pace series of (the registry's order)
local CENSUS_KEYS = { "fights", "kills", "wipes", "deaths", "levels", "questsDone" }

--- (0.6, DESIGN §24.3) What happened inside a span and how it went over time, read while its lines are still kept
--- and copied into the record, so a bookmark's recap says it for good:
---   rec.census = { n = lines inside, fights, kills, wipes, deaths, levels, questsDone } (only what happened)
---   rec.pace = { n = points, step = seconds each, active = { active seconds per point }, by = { [counterId] = {
---     the flow's sum per point } } } for up to PACE_COUNTERS flows that moved (Marks.Series: a segment's sum is
---     spread over the time it covers). Left out for a span with fewer than three lines inside (one flat point) and
---     for a board's period with pauses.
function ns.SpanInside(rec, span, totals)
  local Mk = ns.Marks
  if not (Mk and Mk.Timeline and span.from) or span.paused then return end
  local C = Mk.Timeline(span.character)
  if not C then return end
  local i = Mk.IndexOf(C.list, span.from)
  local j = span.to and Mk.IndexOf(C.list, span.to) or nil
  if not i or (span.to and not j) then return end
  local cen = Mk.Census(C.list, i, j)
  local census = { n = cen.n }
  for _, k in ipairs(CENSUS_KEYS) do if (cen[k] or 0) > 0 then census[k] = cen[k] end end
  rec.census = census
  if cen.n < 3 then return end
  local n = Mk.Param("seriesBuckets")
  local openD = j == nil and Mk.OpenDeltas(C) or nil        -- (read once for every flow below)
  local pace, count
  for _, cid in ipairs(ns.counterOrder) do
    local c, x = ns.counters[cid], totals[cid]
    if x and c and c.kind ~= "stock" and cid ~= TIME and (x.sum or 0) ~= 0 then
      local s = Mk.Series(C, i, j, cid, n, nil, openD)
      if s and s.max > 0 then
        pace = pace or { n = n, step = math.floor(s.step + 0.5), by = {}, active = {} }
        if not pace.active[1] then for b = 1, n do pace.active[b] = math.floor(s.active[b] + 0.5) end end
        local v = {}
        for b = 1, n do v[b] = math.floor(s.values[b] + 0.5) end
        pace.by[cid] = v
        count = (count or 0) + 1
        if count >= PACE_COUNTERS then break end
      end
    end
  end
  rec.pace = pace
end

--- A span of the timeline (Marks.lua M.Span's table) as a record, not kept: its sum, its bests, every member of a big
--- dimension (segments keep them all, M6b) up to ITEMS_KEEP, the notices it crossed. rec.span names its two lines.
--- src: "span" (default) or "instance" (a dungeon's visit). The Timeline tab shows a picked span with it.
function ns.SpanRecord(span, label, src)
  if type(span) ~= "table" then return nil end
  local totals = type(span.totals) == "table" and span.totals or {}
  local stop = span.stop or W.now()
  local rec = newRecord(label, src or "span")
  rec.start, rec.stop, rec.pausedSeconds = span.start or stop, stop, span.paused or 0
  rec.activeSeconds = span.activeSeconds or 0
  rec.deltas = trimmedDeltas(totals, TOP_KEEP)
  rec.span = { from = span.from, to = span.to, paused = span.paused and span.paused > 0 or nil }
  rec.elapsed = math.max(0, rec.stop - rec.start - rec.pausedSeconds)
  for cid, b in pairs(type(span.best) == "table" and span.best or {}) do rec.live[cid] = { max = U.copy(b) } end
  for cid, x in pairs(totals) do
    local dim = itemDim(ns.counters[cid])
    local m = dim and x.by and x.by[dim]
    if m and next(m) ~= nil then
      local L = rec.live[cid] or {}
      L.m = trimTop(m, ITEMS_KEEP)
      local n = 0
      for _ in pairs(L.m) do n = n + 1 end
      L.n, L.dim = n, dim
      rec.live[cid] = L
    end
  end
  rec.mainZone = mainZone(rec.deltas) or (type(ns.currentZone) == "number" and ns.currentZone or nil)
  local okI, errI = pcall(ns.SpanInside, rec, span, totals)
  if not okI and ns.Marks then ns.Marks.NoteError("inside", errI) end
  if type(span.notes) == "table" and #span.notes > 0 then
    rec.notes = {}
    for i = 1, math.min(#span.notes, NOTES_KEEP) do rec.notes[i] = U.deepcopy(span.notes[i]) end
    if #span.notes > NOTES_KEEP then rec.notesMore = #span.notes - NOTES_KEEP end
  end
  return rec
end

--- A span kept as a bookmark (ns.SpanRecord). Returns the bookmark id.
function ns.BookmarkSpan(span, label, src)
  if not ns.ready then return nil end
  local rec = ns.SpanRecord(span, label, src)
  return rec and keep(rec) or nil
end

---------------------------------------------------------------------------
-- Bests (fed by the emit path): every window with a clock keeps its best single value per counter declaring
-- `best = true` (a board's, the session's, the timeline's open segment: ns.maxWatch), with the write's context.
---------------------------------------------------------------------------

local function keepBest(w, id, v, ctx)
  if not (w.base and w.baseChar == ns.guid) then return end
  local m = w.max
  if not m then m = {}; w.max = m end
  local cur = m[id]
  if not cur or v > cur.v then
    local rec = { v = v, t = W.now(), zone = ns.currentZone }
    if ctx then for k, x in pairs(ctx) do if rec[k] == nil and type(x) ~= "table" then rec[k] = x end end end
    m[id] = rec
  end
end

--- Called by Registry after a successful Emit/EmitCtx on a counter declaring `best`.
ns.bestEmitHook = function(c, v, ctx)
  local watch = ns.maxWatch
  for i = 1, #watch do keepBest(watch[i], c.id, v, ctx) end
  local s = ns.SV and ns.SV.windows and ns.SV.windows.session
  if type(s) == "table" then keepBest(s, c.id, v, ctx) end
end

---------------------------------------------------------------------------
-- Reading and changing bookmarks
---------------------------------------------------------------------------

local function matches(rec, filter)
  if not filter then return true end
  if filter.character then
    local want = filter.character == "current" and ns.guid or filter.character
    if rec.char ~= want then return false end
  end
  if filter.since and (rec.start or 0) < filter.since then return false end
  if filter.src and rec.src ~= filter.src then return false end
  return true
end

--- Bookmarks, newest first (copies). filter = { character = "current"|<key>, since = epoch, src = "instance"|"board"|
--- "span"|"hand", limit = n }.
function HC:Bookmarks(filter)
  local out = {}
  if not ns.SV then return out end
  local limit = filter and filter.limit
  for _, rec in ipairs(store().list) do
    if matches(rec, filter) then
      out[#out + 1] = U.deepcopy(rec)
      if limit and #out >= limit then break end
    end
  end
  return out
end

local NONE = {}

--- The bookmarks themselves, newest first: no copies, so a refresh of the Timeline tab costs no deep copy of up to
--- maxBookmarks records. Internal and read-only: write through RenameBookmark and DeleteBookmark.
function ns.BookmarkRows()
  if not ns.SV then return NONE end
  return store().list
end

function HC:GetBookmark(id)
  if not ns.SV then return nil end
  for _, rec in ipairs(store().list) do if rec.id == id then return U.deepcopy(rec) end end
  return nil
end

function HC:DeleteBookmark(id)
  if not ns.SV then return false end
  local list = store().list
  for i, rec in ipairs(list) do
    if rec.id == id then
      table.remove(list, i)
      ns.Fire("HC_BOOKMARK_DELETED", id)
      return true
    end
  end
  return false
end

function HC:RenameBookmark(id, label)
  if type(label) ~= "string" then error("HardCounters: RenameBookmark(id, label): label must be a string", 2) end
  for _, rec in ipairs(ns.SV and store().list or {}) do
    if rec.id == id then
      rec.label = cleanLabel(label)
      ns.Fire("HC_BOOKMARK_CHANGED", id)
      return true
    end
  end
  return false
end

function ns.BookmarkSummary()
  if not ns.SV then return nil end
  return { kept = #store().list }
end

-- (P4) settings named after runs: renamed once, per profile
ns.OnReady(function()
  local s = ns.settings
  if type(s) ~= "table" then return end
  -- (rawget: AceDB's defaults read through a metatable, and only what the player chose is saved)
  local old = rawget(s, "maxRuns")
  if old ~= nil then
    if rawget(s, "maxBookmarks") == nil then s.maxBookmarks = old end
    s.maxRuns = nil
  end
  old = rawget(s, "autoInstanceRuns")
  if old ~= nil then
    if rawget(s, "autoBookmarks") == nil then s.autoBookmarks = old end
    s.autoInstanceRuns = nil
  end
end)
