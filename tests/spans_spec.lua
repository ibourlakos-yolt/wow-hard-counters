-- Marks P2, "ask" (HC-101, DESIGN §22.2): spans of the timeline. The fight and the pull are scopes read from it;
-- segments keep every member of a big dimension (M6b); HC:Marks, HC:Span and HC:KeepSpan; bookmarks name their
-- lines; the lines a live span needs are pinned; the session and the boards' timers are checked against their spans.
local Env = require("env")

local function setup(HC)
  HC:RegisterPack("Test", { namespace = "t" })
  HC:RegisterCounter({ id = "t:gold", version = 1, measures = { "sum", "count", "max" },
    dimensions = { { name = "source", cap = 8 } }, aggregations = { {}, { "source" } },
    best = true })
  -- a big dimension (items), tallied like Farmer's loot
  HC:RegisterCounter({ id = "t:items", version = 1, measures = { "sum", "count" },
    dimensions = { { name = "item", cap = 4096 } }, aggregations = { {}, { "item" } } })
  HC:RegisterCounter({ id = "t:owned", version = 1, kind = "stock", measures = { "last" } })
  HC:RegisterTracker("t:on", { title = "On", counters = { "t:gold", "t:items", "t:owned", "hc:time.active" },
    default = "on" })
  HC:RegisterTracker("t:extra", { title = "Extra", counters = {}, default = "off" })
end

local function readings(HC)
  HC:RegisterReading("t:goldr", { title = "Gold", tracker = "t:on", counter = "t:gold", scopes = { "session" } })
  HC:RegisterReading("t:best", { title = "Best gold", tracker = "t:on", counter = "t:gold", best = true,
    scopes = { "run" } })
  HC:RegisterReading("t:looted", { title = "%s looted", tracker = "t:on", counter = "t:items",
    param = { dim = "item", type = "item" }, scopes = { "session", "today" } })
end

local function start(env, login, before)
  env:load()
  setup(env.HC)
  if before then before(env) end
  env:fire("ADDON_LOADED", "HardCounters")
  env.sv.HardCountersDB = _G.HardCountersDB
  env:fire("PLAYER_ENTERING_WORLD", login, not login)
  readings(env.HC)
  return env
end

local function boot(opts) return start(Env.new(opts), true) end

--- Save, then load again on the same data: a /reload, or (login = true) a logout and a login.
local function again(env, login, offline, guid)
  env:fire("PLAYER_LOGOUT")
  local sv = { HardCountersDB = Env.svCopy(env.sv.HardCountersDB) }
  local r = Env.new({ t = env.t + (offline or 0), guid = guid or env.guid, sv = sv, settings = Env.svCopy(env.ns.settings) })
  r.zone, r.group, r.packAddons = env.zone, env.group, env.packAddons
  return start(r, login)
end

local function S(env) return env.sv.HardCountersDB.marks end
local function C(env) return S(env).chars[env.guid] end
local function lines(env) return env.ns.Marks.List() end
local function last(env) local l = lines(env); return l[#l] end
local function read(env, id, scope, arg) return (env.HC:Reading(id, scope, arg)) end
local function noErrors(env)
  assert.are.same({}, env.errors)
  assert.is_nil(S(env).errors.n)
end

describe("spans", function()
  it("give every line an id; P1's lines are numbered once, in order", function()
    local env = boot()
    local M = env.ns.Marks
    M.Mark("line")
    local l = lines(env)
    assert.are.same({ 1, 2 }, { l[1].i, l[2].i })
    -- a timeline saved by P1: no ids, no seq
    local saved = Env.svCopy(env.sv.HardCountersDB)
    for _, m in ipairs(saved.marks.chars[env.guid].list) do m.i = nil end
    saved.marks.chars[env.guid].seq = nil
    local r = start(Env.new({ t = env.t, guid = env.guid, sv = { HardCountersDB = saved } }), false)
    local l2 = lines(r)
    assert.are.same({ 1, 2 }, { l2[1].i, l2[2].i })
    r.ns.Marks.Mark("line")
    assert.are.equal(3, last(r).i)
    assert.are.equal(2, S(r).v)
    noErrors(r)
  end)

  it("read the fight while it goes on, then the last fight; the pull runs on to the next fight's start", function()
    local env = boot()
    local HC = env.HC
    assert.is_true(HC:Supports("fightScope") and HC:Supports("marks"))
    assert.are.equal("nofight", select(4, HC:Reading("t:goldr", "fight")))
    HC:Emit("t:gold", 5, "loot")                                   -- before any fight
    env:fire("PLAYER_REGEN_DISABLED")
    HC:Emit("t:gold", 3, "loot")
    env:advance(10)
    HC:Emit("t:gold", 4, "vendor")
    assert.are.equal(7, read(env, "t:goldr", "fight"))
    assert.are.equal(7, read(env, "t:goldr", "pull"))
    env:fire("ENCOUNTER_START", 1094, "a boss", 1, 5)              -- a line inside the fight: still one fight
    HC:Emit("t:gold", 1, "loot")
    assert.are.equal(8, read(env, "t:goldr", "fight"))
    assert.are.equal(4, read(env, "t:best", "fight"))
    env:fire("PLAYER_REGEN_ENABLED")
    HC:Emit("t:gold", 2, "loot")                                   -- the loot after the fight
    env:advance(5)
    assert.are.equal(8, read(env, "t:goldr", "fight"))              -- the last fight
    assert.are.equal(10, read(env, "t:goldr", "pull"))
    local fw = env.ns.Marks.SpanWindow("fight")
    assert.are.equal("stopped", fw.state)
    assert.are.equal(10, env.ns.Win.Active(fw))
    assert.are.equal(15, env.ns.Win.Active(env.ns.Marks.SpanWindow("pull")))
    local s = HC:Span("pull")
    assert.are.equal(10, s.totals["t:gold"].sum)
    assert.are.same({ loot = 6, vendor = 4 }, s.totals["t:gold"].by.source)
    env:fire("PLAYER_REGEN_DISABLED")                              -- the next fight: both start again
    assert.are.equal(0, read(env, "t:goldr", "fight"))
    assert.are.equal(0, read(env, "t:goldr", "pull"))
    HC:Emit("t:gold", 9, "loot")
    assert.are.equal(9, read(env, "t:goldr", "pull"))
    assert.are.equal(9, read(env, "t:best", "pull"))
    assert.are.equal(24, read(env, "t:goldr", "session"))             -- the session saw it all
    noErrors(env)
  end)

  it("keep the fight across a /reload in it, and end the fight and the pull where a session ended", function()
    local env = boot()
    local HC = env.HC
    env:fire("PLAYER_REGEN_DISABLED")
    HC:Emit("t:gold", 3, "loot")
    env:fire("ENCOUNTER_START", 1094, "a boss", 1, 5)
    HC:Emit("t:gold", 1, "loot")
    local r = again(env, false)                                    -- a /reload in the fight
    assert.are.equal(4, read(r, "t:goldr", "fight"))
    r.HC:Emit("t:gold", 2, "loot")
    assert.are.equal(6, read(r, "t:goldr", "fight"))
    r:fire("PLAYER_REGEN_ENABLED")
    assert.are.equal(6, read(r, "t:goldr", "fight"))
    assert.are.equal(3, last(r).d["t:gold"].sum)                     -- the boss to the end: one segment over the /reload
    r.HC:Emit("t:gold", 4, "loot")
    local r2 = again(r, false)                                     -- a /reload in the pull
    assert.are.equal(10, read(r2, "t:goldr", "pull"))
    local l = again(r2, true, 600)                                 -- a logout, and a login later
    assert.are.equal(6, read(l, "t:goldr", "fight"))
    assert.are.equal(10, read(l, "t:goldr", "pull"))
    local pw = l.ns.Marks.SpanWindow("pull")
    assert.are.equal("stopped", pw.state)
    l.HC:Emit("t:gold", 50, "loot")                                -- the new session doesn't add to the last pull
    assert.are.equal(10, read(l, "t:goldr", "pull"))
    noErrors(l)
  end)

  it("keep every member of a big dimension in a segment, with no tile watching (M6b)", function()
    local env = boot()
    local HC = env.HC
    HC:Emit("t:items", 3, 7)
    HC:Emit("t:items", 1, 9)
    local r = again(env, false)                                    -- a /reload keeps them in the open segment
    r.HC:Emit("t:items", 2, 7)
    r.ns.Marks.Mark("line")
    assert.are.same({ [7] = 5, [9] = 1 }, last(r).d["t:items"].by.item)
    local o = r.ns.totals["t:items"]
    assert.is_true(o.by == nil or o.by.item == nil)                -- the counter total keeps none of them
    -- a fight tile on one item counts it from the fight's start: no "since", nothing to watch first
    r:fire("PLAYER_REGEN_DISABLED")
    r.HC:Emit("t:items", 4, 11)
    r.ns.Marks.Mark("line")
    r.HC:Emit("t:items", 1, 11)
    local v, _, _, st, _, q = r.HC:Reading("t:looted", "fight", { arg = 11, quality = true })
    assert.are.equal(5, v)
    assert.is_nil(st)
    assert.is_nil(q.late)
    assert.are.equal(5, r.HC:Span("fight").totals["t:items"].by.item[11])
    -- past the segment's cap, the rest go to "other", and that is noted
    r.ns.Marks.SEG_ITEMS = 2
    r.ns.Marks.Mark("line")
    r.HC:Emit("t:items", 1, 21)
    r.HC:Emit("t:items", 1, 22)
    r.HC:Emit("t:items", 1, 23)
    r.ns.Marks.Mark("line")
    assert.are.same({ [21] = 1, [22] = 1, other = 1 }, last(r).d["t:items"].by.item)
    assert.are.equal(1, S(r).odd["a segment past its item cap"].n)
    noErrors(r)
  end)

  it("answer HC:Marks and HC:Span: between two lines, to now, the session, with the notices crossed", function()
    local env = boot()
    local HC, M = env.HC, env.ns.Marks
    HC:Emit("t:gold", 5, "loot")
    local a = M.Mark("line", "a")
    HC:Emit("t:gold", 7, "loot")
    HC:SetTrackerOn("t:extra", true)                               -- a notice line
    HC:Emit("t:gold", 1, "vendor")
    local b = M.Mark("line", "b")
    HC:Emit("t:gold", 100, "loot")
    local ab = HC:Span(a.i, b.i)
    assert.are.equal(8, ab.totals["t:gold"].sum)
    assert.are.equal(1, #ab.notes)
    assert.are.same({ "tracker", "t:extra" }, { ab.notes[1].kind, ab.notes[1].info.id })
    assert.are.equal(108, HC:Span(a.i).totals["t:gold"].sum)        -- to now
    assert.are.equal(108, HC:Span(a.i, "now").totals["t:gold"].sum)
    assert.are.equal(113, HC:Span("session").totals["t:gold"].sum)
    assert.are.equal(113, read(env, "t:goldr", "session"))
    assert.are.same({ nil, "unknown line" }, { HC:Span(999) })
    assert.are.same({ nil, "ends before it starts" }, { HC:Span(b.i, a.i) })
    assert.are.same({ nil, "no run yet" }, { HC:Span("run") })
    assert.has_error(function() HC:Span({}) end)
    local ls = HC:Marks({ kind = "line" })
    assert.are.same({ b.i, a.i }, { ls[1].id, ls[2].id })            -- newest first
    assert.are.equal("b", ls[1].info)
    assert.are.equal(1, #HC:Marks({ limit = 1 }))
    -- another character's timeline: read, between its lines or to its last one
    local other = again(env, true, 60, "Player-1-00000002")
    local theirs = other.HC:Marks({ character = env.guid, kind = "line" })
    assert.are.equal(a.i, theirs[2].id)
    assert.are.equal(108, other.HC:Span(a.i, nil, { character = env.guid }).totals["t:gold"].sum)
    assert.are.same({ nil, "not for another character" }, { other.HC:Span("session", nil, { character = env.guid }) })
    noErrors(other)
  end)

  it("read the dungeon run as a span, then the last run, and have its bookmark name its two lines", function()
    local env = boot()
    local HC, M = env.HC, env.ns.Marks
    assert.are.equal("norun", select(4, HC:Reading("t:best", "run")))   -- before any dungeon
    HC:Emit("t:gold", 50, "loot")                                  -- not the run's
    env:enterDungeon()
    assert.is_true(HC:IsInRun())
    HC:Emit("t:gold", 5, "loot")
    env:advance(300)
    HC:Emit("t:gold", 7, "loot")
    assert.are.equal(12, HC:Span("run").totals["t:gold"].sum)
    assert.are.equal(7, read(env, "t:best", "run"))
    env:leaveDungeon()
    assert.is_false(HC:IsInRun())
    HC:Emit("t:gold", 40, "loot")                                  -- after it: the last run holds still
    assert.are.equal(12, HC:Span("run").totals["t:gold"].sum)
    local rec = HC:Bookmarks()[1]
    assert.are.same({}, S(env).errors.list or {})
    assert.are.equal("instance", rec.src)
    assert.truthy(rec.span and rec.span.from and rec.span.to)
    assert.are.equal(12, M.Span(rec.span.from, rec.span.to).totals["t:gold"].sum)
    assert.are.equal(12, rec.deltas["t:gold"].sum)
    -- its two lines stay past their tier; the lines between fold
    env:advance(11 * 86400)
    M.Prune(C(env), env.t)
    local kept = {}
    for _, m in ipairs(lines(env)) do kept[m.i] = true end
    assert.is_true(kept[rec.span.from] and kept[rec.span.to])
    noErrors(env)
  end)

  it("keep a span as a bookmark, with its bests and its items", function()
    local env = boot()
    local HC, M = env.HC, env.ns.Marks
    HC:Emit("t:gold", 1, "loot")
    local from = M.Mark("line")
    env:advance(400)
    HC:Emit("t:gold", 6, "loot")
    HC:Emit("t:items", 2, 7)
    HC:Emit("t:items", 3, 8)
    local id = HC:KeepSpan(from.i, "now", "Farm")
    local rec = HC:GetBookmark(id)
    assert.are.same({ "span", "Farm", 6, 400 }, { rec.src, rec.label, rec.deltas["t:gold"].sum, rec.activeSeconds })
    assert.are.same({ [7] = 2, [8] = 3 }, rec.live["t:items"].m)
    assert.are.equal(6, rec.live["t:gold"].max.v)
    assert.are.equal(from.i, rec.span.from)
    assert.are.equal("line", last(env).k)                           -- "now" drew the line that ends it
    assert.are.equal(id, HC:Bookmarks()[1].id)
    assert.has_error(function() HC:KeepSpan("session") end)
    noErrors(env)
  end)

  it("check the session against its span at every logout, and log a mismatch", function()
    local env = boot()
    local HC = env.HC
    HC:Emit("t:gold", 5, "loot")
    env:advance(30)
    env:fire("PLAYER_REGEN_DISABLED")
    HC:Emit("t:items", 2, 7)
    HC:Observe("t:owned", 900)
    env:advance(30)
    env:fire("PLAYER_REGEN_ENABLED")
    local r = again(env, false)                                    -- the /reload's logout checks
    assert.are.same({ 1 }, { S(r).checks.session.ok })
    r.HC:Emit("t:gold", 2, "loot")
    r:advance(20)
    local l = again(r, true, 60)
    assert.are.equal(2, S(l).checks.session.ok)
    assert.is_nil(S(l).checks.session.bad)
    l.sv.HardCountersDB.windows.session.acc["t:gold"] = { sum = 999 }
    l:fire("PLAYER_LOGOUT")
    local K = S(l).checks.session
    assert.are.equal(1, K.bad)
    assert.are.same({ "t:gold", "sum" }, { K.last[1].id, K.last[1].what })
    noErrors(l)
  end)
end)

describe("spans and boards", function()
  local function bootBoards()
    Env.BASICS = true
    local env = Env.new()
    local game = { money = 100000, xp = 100, xpMax = 1000, level = 20 }
    _G.GetMoney = function() return game.money end
    _G.UnitXP = function() return game.xp end
    _G.UnitXPMax = function() return game.xpMax end
    _G.UnitLevel = function() return game.level end
    _G.GetXPExhaustion = function() return 0 end
    env:load()
    setup(env.HC)
    env:fire("ADDON_LOADED", "HardCounters")
    env.sv.HardCountersDB = _G.HardCountersDB
    env:fire("PLAYER_ENTERING_WORLD", true, false)
    Env.BASICS = nil
    local ns = env.ns
    ns.AddSlash = function() end
    ns.AddOptions = function() end
    for _, f in ipairs({ "UI/Widgets.lua", "UI/BoardModel.lua" }) do
      assert(loadfile(Env.ROOT .. "/" .. f))("HardCounters", ns)
    end
    readings(env.HC)
    env.M = ns.BoardModel
    return env
  end

  it("check a board's timer against its span when paused and at logout, its period's lines pinned", function()
    local env = bootBoards()
    local M, HC = env.M, env.HC
    local b = M.Create(nil, { name = "Farm" })
    local t = M.AddReading(b, "t:goldr")
    assert.are.equal("timer", t.scope)
    HC:Emit("t:gold", 4, "loot")
    M.ControlAll(b, "pause")                                       -- its period began with no line
    assert.are.equal(1, S(env).checks.board.skip["started before its lines"])
    M.ControlAll(b, "reset")                                       -- a reset of a paused board: a period, paused
    M.ControlAll(b, "start")
    HC:Emit("t:gold", 5, "loot")
    env:advance(30)
    M.ControlAll(b, "pause")
    HC:Emit("t:gold", 100, "loot")                                 -- paused: not the board's
    M.ControlAll(b, "start")
    HC:Emit("t:gold", 6, "loot")
    env:fire("PLAYER_REGEN_DISABLED")
    env:fire("PLAYER_REGEN_ENABLED")
    M.ControlAll(b, "stop")
    assert.are.equal(11, (M.TileValue(t, b)))
    local K = S(env).checks.board
    assert.are.same({ 2, nil }, { K.ok, K.bad })
    M.ControlAll(b, "start")                                       -- a start after a stop: a new period
    HC:Emit("t:gold", 3, "loot")
    env:fire("PLAYER_LOGOUT")
    assert.are.same({ 3, nil }, { K.ok, K.bad })
    assert.are.equal(1, S(env).checks.session.ok)
    -- the period's lines stay past their tier
    local reset
    for _, m in ipairs(lines(env)) do if m.k == "board" and m.x.r then reset = m.i end end
    env:advance(11 * 86400)
    env.ns.Marks.Prune(C(env), env.t)
    local kept = false
    for _, m in ipairs(lines(env)) do if m.i == reset then kept = true end end
    assert.is_true(kept)
    noErrors(env)
  end)

  it("let a board follow the fight: its tiles and clock read the fight, then the last fight", function()
    local env = bootBoards()
    local M, HC, ns = env.M, env.HC, env.ns
    local found = {}
    for _, s in ipairs(M.BOARD_SCOPES) do found[s] = true end
    assert.is_true(found.fight and found.pull)
    local b = M.Create(nil, { name = "Fights" })
    assert.is_true(M.SetBoardScope(b, "fight"))
    local t = M.AddReading(b, "t:goldr")
    assert.are.equal("fight", t.scope)
    assert.are.equal("nofight", select(4, M.TileValue(t, b)))
    assert.is_nil((M.BoardClock(b)))
    assert.is_true(M.HasHeader(b))
    env:fire("PLAYER_REGEN_DISABLED")
    HC:Emit("t:gold", 8, "loot")
    env:advance(12)
    assert.are.equal(8, (M.TileValue(t, b)))
    assert.are.same({ "fight", "running", 12 }, { M.BoardClock(b) })
    env:fire("PLAYER_REGEN_ENABLED")
    HC:Emit("t:gold", 1, "loot")
    assert.are.equal(8, (M.TileValue(t, b)))
    assert.are.same({ "fight", "stopped", 12 }, { M.BoardClock(b) })
    assert.is_nil(M.ControlAll(b, "reset"))                         -- no timer of its own
    local ok = false
    for _, c in ipairs(M.ScopeChoices(t, b)) do if c.scope == "pull" and c.ok then ok = true end end
    assert.is_true(ok)
    assert.is_true((ns.Fits({ reading = ns.readings["t:goldr"], calc = "recent", scope = "fight" }, "calc")))
    noErrors(env)
  end)
end)
