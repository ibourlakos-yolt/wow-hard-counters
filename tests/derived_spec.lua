-- The timeline's second layer (0.6, DESIGN §24): its parameters, snapshot lines, derived spans (what runs were, read
-- off the lines), a pack's own lines and spans, a span's census and pace, spans kept by themselves, the clocks.
local Env = require("env")

local function setup(HC)
  HC:RegisterPack("Test", { namespace = "t" })
  HC:RegisterCounter({ id = "t:gold", version = 1, measures = { "sum", "count", "max" },
    dimensions = { { name = "source", cap = 8 } }, aggregations = { {}, { "source" } }, best = true })
  HC:RegisterCounter({ id = "t:owned", version = 1, kind = "stock", measures = { "last" } })
  HC:RegisterTracker("t:on", { title = "On", counters = { "t:gold", "t:owned", "hc:time.active" }, default = "on" })
end

local function start(env, login)
  env:load()
  setup(env.HC)
  env:fire("ADDON_LOADED", "HardCounters")
  env.sv.HardCountersDB = _G.HardCountersDB
  env:fire("PLAYER_ENTERING_WORLD", login, not login)
  return env
end

local function boot(opts) return start(Env.new(opts), true) end

local function again(env, login, offline)
  env:fire("PLAYER_LOGOUT")
  local sv = { HardCountersDB = Env.svCopy(env.sv.HardCountersDB) }
  local r = Env.new({ t = env.t + (offline or 0), guid = env.guid, sv = sv, settings = Env.svCopy(env.ns.settings) })
  r.zone, r.group, r.money, r.level, r.ticks = env.zone, env.group, env.money, env.level, env.ticks
  return start(r, login)
end

local function lines(env) return env.ns.Marks.List() end
local function count(env, kind)
  local n = 0
  for _, m in ipairs(lines(env)) do if m.k == kind then n = n + 1 end end
  return n
end
local function noErrors(env)
  assert.are.same({}, env.errors)
  assert.is_nil(env.sv.HardCountersDB.marks.errors.n)
end

describe("the timeline's parameters", function()
  it("read their defaults, the player's choice inside their limits, and go back", function()
    local env = boot()
    local M = env.ns.Marks
    assert.are.equal(300, M.Param("bookmarkMinActive"))
    assert.are.equal(300, M.Param("sessionJoin"))
    assert.are.equal(24, M.Param("seriesBuckets"))
    assert.is_nil(M.Param("nothing"))
    assert.are.equal(120, M.SetParam("bookmarkMinActive", 120))
    assert.are.equal(120, env.ns.RECORD_MIN_ACTIVE)
    assert.are.equal(120, env.ns.settings.bookmarkMinActive)
    assert.are.equal(3600, M.SetParam("bookmarkMinActive", 99999))      -- held inside the limits
    assert.are.equal(300, M.SetParam("bookmarkMinActive", nil))
    assert.is_nil(env.ns.settings.bookmarkMinActive)
    assert.are.equal(300, M.SetParam("bookmarkMinActive", "soon"))       -- not a number: unchanged
    -- which spans are kept by themselves: dungeons (the older setting), sessions and boss kills off
    assert.is_true(M.AutoKeep("run"))
    assert.is_false(M.AutoKeep("session"))
    M.SetAutoKeep("session", true)
    assert.is_true(M.AutoKeep("session"))
    M.SetAutoKeep("run", false)
    assert.is_false(env.ns.settings.autoBookmarks)
    noErrors(env)
  end)
end)

describe("snapshot lines", function()
  it("are drawn after that many active seconds with no line, never while away, and change no sum", function()
    local env = boot({})
    env.ticks = 600
    env.ns.Marks.PARAMS.tickEvery.default = 600
    local HC = env.HC
    HC:Emit("t:gold", 100, "loot")
    env:advance(650)
    assert.are.equal(1, count(env, "tick"))
    HC:Emit("t:gold", 50, "loot")
    env:advance(650)
    assert.are.equal(2, count(env, "tick"))
    -- away: the clock stands still, so no snapshot however long
    env.afk = true
    env:fire("PLAYER_FLAGS_CHANGED", "player")
    env:advance(3000)
    assert.are.equal(2, count(env, "tick"))
    env.afk = false
    env:fire("PLAYER_FLAGS_CHANGED", "player")
    -- the session's sum is what was emitted, whatever lines cut it
    local s = HC:Span("session")
    assert.are.equal(150, s.totals["t:gold"].sum)
    -- a fight's line resets the wait: no snapshot right after it
    env:advance(300)
    env:fire("PLAYER_REGEN_DISABLED")
    env:advance(200)
    env:fire("PLAYER_REGEN_ENABLED")
    assert.are.equal(2, count(env, "tick"))
    -- off: none
    env.ns.Marks.SetParam("tickEvery", 0)
    env:advance(2000)
    assert.are.equal(2, count(env, "tick"))
    assert.are.equal("fine", env.ns.Marks.KINDS.tick)
    assert.is_false(env.ns.Marks.GroupOn("snapshots"))
    noErrors(env)
  end)
end)

describe("derived spans", function()
  it("read sessions off the logins, joining a short relog; a /reload is no new session", function()
    local env = boot()
    local HC = env.HC
    assert.are.equal(1, #HC:Spans("session"))
    assert.is_true(HC:Spans("session")[1].open)
    HC:Emit("t:gold", 10, "loot")
    env:advance(400)
    env = again(env, false)                                  -- /reload
    assert.are.equal(1, #env.HC:Spans("session"))
    env:advance(200)
    env = again(env, true, 60)                               -- a relog a minute later: the same sitting
    local s = env.HC:Spans("session")
    assert.are.equal(1, #s)
    assert.are.equal(2, s[1].info.n)
    assert.is_true(s[1].open)
    env:advance(100)
    env = again(env, true, 7200)                             -- two hours later: another
    s = env.HC:Spans("session")
    assert.are.equal(2, #s)
    assert.is_true(s[1].open)
    assert.is_nil(s[2].open)
    assert.are.equal(700, s[2].active)
    -- its numbers are the sum between its lines
    local sum = env.HC:Span(s[2].from, s[2].to)
    assert.are.equal(10, sum.totals["t:gold"].sum)
    -- no joining when the player says so
    env.ns.Marks.SetParam("sessionJoin", 0)
    assert.are.equal(3, #env.HC:Spans("session"))
    assert.are.equal(2, #env.HC:Spans("session", { open = false }))
    assert.are.equal(1, #env.HC:Spans("session", { limit = 1 }))
    -- copies: changing one changes nothing
    env.HC:Spans("session")[1].from = -1
    assert.are_not.equal(-1, env.HC:Spans("session")[1].from)
    noErrors(env)
  end)

  it("read a login after a crash as a new session that began at that login", function()
    local env = boot()
    env:advance(500)
    -- no logout line: the game crashed; four hours later a real login on the same data
    local sv = { HardCountersDB = Env.svCopy(env.sv.HardCountersDB) }
    local r = start(Env.new({ t = env.t + 4 * 3600, guid = env.guid, sv = sv }), true)
    local s = r.HC:Spans("session")
    assert.are.equal(1, #s)                                   -- the crashed one has no end line of its own
    assert.is_true(s[1].open)
  end)

  it("read dungeon runs, boss fights, fights, levels, laps, quests and groups", function()
    local env = boot()
    local HC, S = env.HC, env.ns.Spans
    env.money, env.level = 1000, 20
    HC:DrawLine("pull 1")
    env:advance(120)
    env:enterDungeon(100036)
    HC:Emit("t:gold", 40, "loot")
    env:fire("ENCOUNTER_START", 598, "a name", 1, 5)
    env:fire("PLAYER_REGEN_DISABLED")
    env:advance(90)
    env.money = 1500
    env:fire("PLAYER_REGEN_ENABLED")
    env:fire("ENCOUNTER_END", 598, "a name", 1, 5, 1)
    env:fire("ENCOUNTER_START", 599, "another", 1, 5)
    env:advance(30)
    env:fire("ENCOUNTER_END", 599, "another", 1, 5, 0)
    env.level = 21
    env:fire("PLAYER_LEVEL_UP", 21)
    env:advance(400)
    env:leaveDungeon()
    HC:DrawLine("pull 2")
    env:advance(60)
    env.level = 22
    env:fire("PLAYER_LEVEL_UP", 22)
    env:fire("QUEST_ACCEPTED", 7001)
    env:advance(50)
    env:fire("QUEST_TURNED_IN", 7001, 100, 0)
    env.group = 3
    env:fire("GROUP_ROSTER_UPDATE")
    env:advance(40)
    env.group = 0
    env:fire("GROUP_ROSTER_UPDATE")

    local run = HC:Spans("run")
    assert.are.equal(1, #run)
    assert.are.equal(100036, run[1].info.z)
    assert.are.equal(520, run[1].active)
    assert.are.equal(500, run[1].gold)
    assert.is_nil(run[1].open)
    assert.are.equal(40, HC:Span(run[1].from, run[1].to).totals["t:gold"].sum)

    local boss = HC:Spans("boss")
    assert.are.equal(2, #boss)
    assert.are.same({ 599, "wipe" }, { boss[1].info.id, boss[1].info.r })
    assert.are.same({ 598, "kill" }, { boss[2].info.id, boss[2].info.r })
    assert.are.equal(90, boss[2].active)

    local fight = HC:Spans("fight")
    assert.are.equal(1, #fight)
    assert.are.equal(90, fight[1].active)

    -- a level is from one level line to the next; the newest is still going
    local level = HC:Spans("level")
    assert.are.equal(2, #level)
    assert.are.same({ 22, true }, { level[1].info.l, level[1].open })
    assert.are.same({ 21, 22 }, { level[2].info.l, level[2].info.to })
    assert.are.equal(460, level[2].active)

    -- laps between the lines drawn by hand
    local lap = HC:Spans("lap")
    assert.are.equal(2, #lap)
    assert.are.equal("pull 2", lap[1].info.n)
    assert.is_true(lap[1].open)
    assert.are.same({ "pull 1", "pull 2" }, { lap[2].info.n, lap[2].info.to })
    assert.are.equal(640, lap[2].active)

    local quest = HC:Spans("quest")
    assert.are.equal(1, #quest)
    assert.are.equal(7001, quest[1].info.q)
    assert.are.equal(50, quest[1].active)

    local group = HC:Spans("group")
    assert.are.equal(1, #group)
    assert.are.equal(40, group[1].active)

    -- the kinds, in the tab's order, and how many of each
    local ids = {}
    for _, k in ipairs(HC:SpanKinds()) do ids[#ids + 1] = k.id end
    assert.are.same({ "session", "run", "boss", "fight", "level", "day", "lap", "quest", "group" }, ids)
    local n = S.Counts()
    assert.are.same({ 1, 1, 2, 1, 2, 0, 2, 1, 1 },
      { n.session, n.run, n.boss, n.fight, n.level, n.day, n.lap, n.quest, n.group })
    assert.are.equal(0, #HC:Spans("nothing"))
    -- the live run scope and the newest derived run are the same span
    assert.are.equal(HC:Span("run").from, run[1].from)
    -- the clocks in one read
    local clock = HC:Clock()
    assert.are.equal(#lines(env), clock.lines)
    assert.is_true(clock.session.active >= 790)
    assert.is_false(clock.run.open)
    assert.are.equal(100036, clock.run.zone)
    noErrors(env)
  end)

  it("keep a session or a boss kill by themselves when asked, each once", function()
    local env = boot()
    local M = env.ns.Marks
    M.SetAutoKeep("session", true)
    M.SetAutoKeep("boss", true)
    M.SetParam("bookmarkMinActive", 60)
    env.HC:Emit("t:gold", 70, "loot")
    env:fire("ENCOUNTER_START", 598, "a name", 1, 5)
    env:advance(100)
    env:fire("ENCOUNTER_END", 598, "a name", 1, 5, 1)
    env:fire("ENCOUNTER_START", 599, "b name", 1, 5)
    env:advance(100)
    env:fire("ENCOUNTER_END", 599, "b name", 1, 5, 0)        -- lost: not kept
    local b = env.HC:Bookmarks()
    assert.are.equal(1, #b)
    assert.are.equal("boss", b[1].src)
    assert.are.equal(100, b[1].activeSeconds)
    env:advance(300)
    env = again(env, true, 7200)
    b = env.HC:Bookmarks()
    assert.are.equal(2, #b)
    assert.are.equal("session", b[1].src)
    assert.are.equal(70, b[1].deltas["t:gold"].sum)
    -- a /reload right after keeps nothing twice
    env = again(env, false)
    assert.are.equal(2, #env.HC:Bookmarks())
    noErrors(env)
  end)
end)

describe("a pack's own lines and spans", function()
  it("registers a kind of line, draws it, and reads spans between two kinds", function()
    local env = boot()
    local HC, M = env.HC, env.ns.Marks
    assert.is_false((HC:RegisterLineKind("wave", {})))                       -- not namespaced
    assert.is_false((HC:RegisterLineKind("t:wave", { tier = "forever" })))
    assert.is_false((HC:RegisterLineKind("t:wave", { group = "nowhere" })))
    assert.is_true(HC:RegisterLineKind("t:wave", { title = "Wave", words = function(x) return "Wave " .. tostring(x.n) end }))
    assert.is_true(HC:RegisterLineKind("t:waveend", { tier = "fine" }))
    assert.are.equal("coarse", M.KINDS["t:wave"])
    assert.are.equal("packs", M.GROUP_OF["t:wave"])
    assert.is_nil((HC:DrawMark("t:unknown")))
    local id = HC:DrawMark("t:wave", { n = 1, who = "x", deep = { 1 } })
    assert.is_number(id)
    local l = lines(env)
    assert.are.same({ n = 1, who = "x" }, l[#l].x)                           -- flat fields only
    env.HC:Emit("t:gold", 5, "loot")
    env:advance(30)
    HC:DrawMark("t:waveend", 1)
    assert.is_false((HC:RegisterSpanKind("wave", { title = "Wave", open = "t:wave", close = "t:waveend" })))
    assert.is_false((HC:RegisterSpanKind("t:wave", { title = "Wave", open = "t:nope", close = "t:waveend" })))
    assert.is_true(HC:RegisterSpanKind("t:wave", { title = "Wave", plural = "Waves", open = "t:wave", close = "t:waveend" }))
    local w = HC:Spans("t:wave")
    assert.are.equal(1, #w)
    assert.are.equal(30, w[1].active)
    assert.are.equal(5, HC:Span(w[1].from, w[1].to).totals["t:gold"].sum)
    assert.are.equal(1, w[1].info.a.n)
    -- a built-in kind can't be taken
    assert.is_false((HC:RegisterLineKind("t:wave2", { words = "no" })))
    noErrors(env)
  end)
end)

describe("a span's inside", function()
  it("counts what happened and cuts a flow into points that sum to the span", function()
    local env = boot()
    local HC, M = env.HC, env.ns.Marks
    local from = HC:DrawLine("start")
    for i = 1, 6 do
      env:fire("PLAYER_REGEN_DISABLED")
      HC:Emit("t:gold", 10 * i, "loot")
      env:advance(100)
      env:fire("PLAYER_REGEN_ENABLED")
      env:advance(100)
    end
    env:fire("PLAYER_DEAD")
    env:fire("QUEST_TURNED_IN", 9, 0, 0)
    local to = HC:DrawLine("end")
    local C = M.Timeline()
    local i, j = M.IndexOf(C.list, from), M.IndexOf(C.list, to)
    local cen = M.Census(C.list, i, j)
    assert.are.same({ 6, 1, 1, 0 }, { cen.fights, cen.deaths, cen.questsDone, cen.kills })
    assert.are.equal(15, cen.n)
    local s = M.Series(C, i, j, "t:gold", 12)
    assert.are.equal(12, #s.values)
    local sum, act = 0, 0
    for b = 1, 12 do sum = sum + s.values[b]; act = act + s.active[b] end
    assert.is_true(math.abs(sum - 210) < 1e-6)
    assert.is_true(math.abs(act - 1200) < 1)
    assert.is_true(s.values[11] > s.values[1])                -- it grew over the span
    assert.is_nil(M.Series(C, i, i, "t:gold", 12))            -- no length
    -- the record of the span carries both, for good
    local rec = env.ns.SpanRecord(HC:Span(from, to))
    assert.are.same({ n = 15, fights = 6, deaths = 1, questsDone = 1 }, rec.census)
    assert.are.equal(24, rec.pace.n)
    assert.is_table(rec.pace.by["t:gold"])
    assert.is_nil(rec.pace.by["t:owned"])                     -- a stock has no pace
    local kept = HC:GetBookmark(HC:KeepSpan(from, to, "six fights"))
    assert.are.equal(6, kept.census.fights)
    local total = 0
    for _, v in ipairs(kept.pace.by["t:gold"]) do total = total + v end
    assert.is_true(math.abs(total - 210) <= 12)               -- rounded points
    -- to now: the open segment is its last point
    HC:Emit("t:gold", 1000, "loot")
    env:advance(50)
    local open = M.Series(C, j, nil, "t:gold", 6)
    local osum = 0
    for b = 1, 6 do osum = osum + open.values[b] end
    assert.is_true(math.abs(osum - 1000) < 1e-6)
    -- a span of one segment has a census and no pace
    local a = HC:DrawLine("a")
    env:advance(30)
    local b = HC:DrawLine("b")
    local short = env.ns.SpanRecord(HC:Span(a, b))
    assert.are.equal(1, short.census.n)
    assert.is_nil(short.pace)
    noErrors(env)
  end)

  it("says in the report what moved off its default and how many spans each kind reads", function()
    local env = boot()
    env.ns.Marks.SetParam("sessionJoin", 0)
    local sum = env.ns.Marks.Summary()
    assert.are.same({ sessionJoin = 0 }, sum.params)
    assert.are.equal(1, sum.derived.session)
    assert.are.equal(0, sum.derived.run)
  end)
end)
