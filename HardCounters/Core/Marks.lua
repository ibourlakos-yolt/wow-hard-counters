-- Marks (HC-101, phase P1 "store in shadow", 2026-12-13; pre-plan in the notes, DESIGN §22): one timeline per
-- character with lines on it (login, a dungeon's door, a boss, a fight, a quest, a level, the day's end, a build
-- change...). Between two lines in a row sits a segment: what the counter totals gained in it, nothing more. Any span
-- between two lines is the sum of its segments, so a span can be looked at after the fact.
--
-- In P1 nothing reads them. They are written beside today's runs and windows so that, before anything depends on
-- them, the played data shows (a) that a run's totals equal the sum of its segments (marks.checks), (b) what they
-- cost (marks.stats: lines per kind, the time a line takes), and (c) what this client does that the plan doesn't
-- know yet (marks.odd: events missing or with other arguments, a combat end without a start...). Every handler is
-- guarded: an error is logged in marks.errors and the warnings (origin "Marks"), never thrown at the player.
--
-- Saved, per character (HardCountersDB.marks.chars[characterKey]):
--   list   the lines, oldest first: { t = time, k = kind, a = active seconds (the counter total of hc:time.active),
--          c = { z = zone, l = level, g = gold (copper), n = group size }, x = what the kind says (an encounter, a
--          quest, a board...), d = the segment ending here ({ [counterId] = { sum, count, by, start, stop, lo, hi,
--          est } }, only what changed), b = the best single value per counter in that segment }
--   w      the open segment: a window over the counter totals (Core/CounterTotals.lua) that no tile reads
--   seen   what the last load saw (versions, trackers on, counters), for the notices
local ADDON, ns = ...

local W, HC, Win = ns.wow, ns.HC, ns.Win
local pairs, ipairs, type, pcall, tostring, next = pairs, ipairs, type, pcall, tostring, next

local M = {}
ns.Marks = M

-- Each kind's tier (pre-plan §3). P4 drops the run kind (it exists for the shadow check only).
M.KINDS = {
  login = "coarse", logout = "coarse", enter = "coarse", leave = "coarse", level = "coarse", death = "coarse",
  line = "coarse",
  boss = "coarse", bossend = "coarse",
  fight = "fine", fightend = "fine",
  group = "coarse",
  quest = "coarse", questdone = "coarse", questdrop = "coarse",
  board = "coarse",
  run = "coarse",
  day = "days", week = "days",
  build = "notice", pack = "notice", tracker = "notice", counters = "notice",
}
-- How long each tier is kept (P1: the pre-plan's defaults; the options come with P3)
M.KEEP = { fine = 86400, coarse = 10 * 86400, days = 30 * 86400, notice = 30 * 86400 }
M.CAP = 50000            -- lines per character, whatever the tiers say (a safety: past it the oldest go)
M.SLOW_MS = 20           -- a line taking longer than this is an oddity worth seeing
local ERRORS_KEPT, ODD_KEYS, CHECKS_KEPT = 30, 100, 20
local QUEST_GAP = 2      -- seconds: QUEST_REMOVED this close to QUEST_TURNED_IN (or to Abandon) belongs to it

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

local function mine()
  local S = store()
  local C = S.chars[ns.guid]
  if type(C) ~= "table" then C = {}; S.chars[ns.guid] = C end
  tab(C, "list")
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
  w.acc, w.max = {}, nil
  Win.Attach(w, false)
  local p = pending()
  w.pend = p > 0 and p or nil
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
    local all = Win.Deltas(w, true)
    if w.pend then
      local x = all[TIME()]
      if not x then x = {}; all[TIME()] = x end
      x.sum = (x.sum or 0) - w.pend
    end
    d = prune(all)
    best = w.max
  end
  rebase(w)
  return d, best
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
  local m = { t = W.now(), k = kind, a = activeNow(), c = context(kind) }
  if x ~= nil then m.x = x end
  if d then m.d = d end
  if best then m.b = best end
  local list = C.list
  list[#list + 1] = m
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
-- Retention (P1: the pre-plan's defaults). Expired fine and coarse lines fold their segment into the next line kept,
-- so every span still kept sums the same; expired day lines and notices go with their segment (by then nothing older
-- is left: LibGranaryDB's month and year buckets answer). The latest fight is kept whatever its age.
---------------------------------------------------------------------------

function M.Prune(C, now)
  local list = C.list
  local keep = M.KEEP
  local lastFight, lastEnd
  for i = #list, 1, -1 do
    local k = list[i].k
    if k == "fight" and not lastFight then lastFight = i end
    if k == "fightend" and not lastEnd then lastEnd = i end
    if lastFight and lastEnd then break end
  end
  local out, carry, carryBest = {}, nil, nil
  local folded, dropped = 0, 0
  for i, m in ipairs(list) do
    local tier = M.KINDS[m.k] or "coarse"
    local expired = (now - (m.t or 0)) > (keep[tier] or keep.coarse) and i ~= lastFight and i ~= lastEnd
    if expired and (tier == "days" or tier == "notice") then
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

---------------------------------------------------------------------------
-- The shadow check: at a run's end, its totals against the sum of its segments (pauses left out). A mismatch is a
-- warning and an entry in marks.checks.last; nothing else changes.
---------------------------------------------------------------------------

local function close(a, b, id)
  a, b = a or 0, b or 0
  local tol = 1e-6 * math.max(1, math.abs(a), math.abs(b))
  if id == TIME() then tol = tol + 0.01 end
  return math.abs(a - b) <= tol
end

local function findRecord(id)
  local R = ns.SV and ns.SV.runs
  for _, rec in ipairs(type(R) == "table" and type(R.list) == "table" and R.list or {}) do
    if rec.id == id then return rec end
  end
  return nil
end

local function checkResult(kind, detail)
  local K = store().checks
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
  ns.Log("warn", "Marks", "run %s: %s is %s in the run, %s in its segments", tostring(detail.run),
    tostring(detail.id), tostring(detail.run_v), tostring(detail.marks_v))
end

function M.CheckRun(id)
  local rec = findRecord(id)
  if not rec then return checkResult("skip", "no record") end
  if rec.char ~= ns.guid then return checkResult("skip", "another character") end
  local list = mine().list
  local s, e
  for i = #list, 1, -1 do
    local m = list[i]
    if m.k == "run" and type(m.x) == "table" and m.x.id == id then
      if m.x.e == "stop" and not e then e = i end
      if m.x.e == "start" then s = i; break end
    end
  end
  if not (s and e) then return checkResult("skip", s and "no stop line" or "no start line") end
  local sum = {}
  local running = true
  for k = s + 1, e do
    local m = list[k]
    if running and m.d then Win.AddInto(sum, m.d) end
    if m.k == "run" and type(m.x) == "table" and m.x.id == id then
      if m.x.e == "pause" then running = false elseif m.x.e == "resume" then running = true end
    end
  end
  local deltas = type(rec.deltas) == "table" and rec.deltas or {}
  local ids = {}
  for cid in pairs(deltas) do ids[cid] = true end
  for cid in pairs(sum) do ids[cid] = true end
  local bad
  for cid in pairs(ids) do
    local r, g = deltas[cid] or {}, sum[cid] or {}
    if not close(r.sum, g.sum, cid) then bad = { id = cid, run_v = r.sum, marks_v = g.sum, what = "sum" }
    elseif not close(r.count, g.count) then bad = { id = cid, run_v = r.count, marks_v = g.count, what = "count" }
    elseif r.stop ~= nil and g.stop ~= nil and r.stop ~= g.stop then
      bad = { id = cid, run_v = r.stop, marks_v = g.stop, what = "stop" }
    end
    if bad then break end
  end
  if bad then
    bad.run, bad.t, bad.src = id, W.now(), rec.src
    return checkResult("bad", bad)
  end
  return checkResult("ok")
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

local function instanceCheck(z)
  local C = mine()
  local inside = type(z) == "number" and z > (W.INSTANCE_BASE or 100000)
  if C.inst and C.inst ~= (inside and z or nil) then
    M.Mark("leave", { z = C.inst })
    C.inst = nil
  end
  if inside and C.inst ~= z then
    M.Mark("enter", { z = z })
    C.inst = z
  end
end

--- PLAYER_ENTERING_WORLD: at a login, a /reload, and every loading screen (a dungeon's door). Runs after the
--- engine's and the runs' handlers (this file loads after theirs).
local function onEnteringWorld(_, isLogin, isReload)
  if not (ns.ready and ns.guid) then return end
  local C = mine()
  watch(C.w)
  local first = not state.entered
  state.entered = true
  -- seconds not yet written when the last load ended were written at its logout, or lost in a crash: none are pending
  if first then C.w.pend = nil end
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
    M.Mark("login")
  elseif last and last.k == "logout" then
    -- a /reload is not a line: the logout line it wrote goes, and its segment back into the open one
    table.remove(list)
    stat({ "kinds", "logout" }, -1)
    local w = C.w
    if last.d then
      local acc = joined(last.d, w.acc)
      w.acc = acc or {}
    end
    if last.b then w.max = mergeBest(last.b, w.max) end
  elseif not C.w.base then
    rebase(C.w)
  end
  M.Prune(C, W.now())
  timeCheck()
  groupCheck(true)
  instanceCheck(ns.currentZone)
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
listen("PLAYER_LOGOUT", function() M.Mark("logout") end)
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
  M.Mark("bossend", { id = eid, r = r })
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
callback("HC_RUN_STARTED", function(_, id)
  mine().run = id
  M.Mark("run", { id = id, e = "start" })
end)
callback("HC_RUN_PAUSED", function(_, id) M.Mark("run", { id = id, e = "pause" }) end)
callback("HC_RUN_RESUMED", function(_, id) M.Mark("run", { id = id, e = "resume" }) end)
callback("HC_RUN_STOPPED", function(_, id)
  local C = mine()
  if C.run ~= id then
    -- a board's "Save as run" (no lines of its own in P1), or a run already open when this build came
    local rec = findRecord(id)
    return checkResult("skip", rec and rec.src == "board" and "a board's saved run" or "started before its lines")
  end
  C.run = nil
  M.Mark("run", { id = id, e = "stop" })
  M.CheckRun(id)
end)
callback("HC_RUN_DELETED", function(_, id)
  local C = mine()
  if C.run == id then C.run = nil; M.Mark("run", { id = id, e = "drop" }) end
end)

--- A board's timer was paused, started, stopped or reset (UI/BoardModel.lua, ControlAll).
function ns.MarkBoard(board, action)
  local ok, err = pcall(function()
    if type(board) ~= "table" then return end
    M.Mark("board", { b = board.id, a = action })
  end)
  if not ok then noteError("board", err) end
end

ns.OnReady(function()
  for _, e in ipairs(early) do odd(e[1], e[2]) end
  hookAbandon()
  early = {}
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
  return {
    lines = lines, kinds = S.stats and ns.U.copy(S.stats.kinds or {}), close = S.stats and ns.U.copy(S.stats.close or {}),
    checks = { ok = K.ok, bad = K.bad, skip = K.skip }, errors = S.errors and S.errors.n or nil, odd = oddN,
  }
end
