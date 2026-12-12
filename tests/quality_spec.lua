-- A value's quality (HC-88, ontology §7 V1, V2; DESIGN §19.6): value + availability + quality. The marks that come
-- with a value, each with its reason, from HC:Reading's opt-in sixth return; the HUD and Alt+click present them.
local Env = require("env")

local MAIN, ALT = "Player-1-00000001", "Player-1-00000002"

local function setup(env)
  local HC = env.HC
  HC:RegisterPack("Test", { namespace = "t" })
  HC:RegisterCounter({ id = "t:dist", version = 1, measures = { "sum", "count" }, accuracy = "exact",
    feasibility = { status = "feasible", note = "estimated inside dungeons" },
    dimensions = { { name = "mode", cap = 16 } }, aggregations = { {}, { "mode" } }, runBreakdowns = { "mode" } })
  HC:RegisterCounter({ id = "t:air", version = 1, measures = { "sum", "count" }, accuracy = "estimate",
    feasibility = { status = "degraded", note = "from the fall's length" } })
  HC:RegisterCounter({ id = "t:items", version = 1, measures = { "sum", "count" },
    dimensions = { { name = "item", cap = 4096 } }, aggregations = { {}, { "item" } } })
  HC:RegisterCounter({ id = "t:owned", version = 1, kind = "stock", measures = { "last" } })
  Env.trackAll(env, "t:all", { "t:dist", "t:air", "t:items", "t:owned", "hc:time.active" }, "daily")
  local ALL = { "run", "session", "today" }
  HC:RegisterReading("t:dist", { title = "Distance", tracker = "t:all", counter = "t:dist", scopes = ALL })
  HC:RegisterReading("t:by", { title = "Distance %s", tracker = "t:all", counter = "t:dist", param = { dim = "mode" }, scopes = ALL })
  HC:RegisterReading("t:air", { title = "Air time", tracker = "t:all", counter = "t:air", scopes = ALL })
  HC:RegisterReading("t:looted", { title = "%s looted", tracker = "t:all", counter = "t:items",
    param = { dim = "item", type = "item" }, scopes = ALL })
  HC:RegisterReading("t:owned", { title = "Owned", tracker = "t:all", counter = "t:owned", scopes = { "now" },
    stale = function() return env.stale, "in combat" end })
end

local function start(env)
  env:load()
  setup(env)
  env:fire("ADDON_LOADED", "HardCounters")
  env.sv.HardCountersDB = _G.HardCountersDB
  env:fire("PLAYER_ENTERING_WORLD", true, false)
  local ns = env.ns
  ns.AddSlash = function() end
  ns.AddOptions = function() end
  for _, f in ipairs({ "UI/Widgets.lua", "UI/BoardModel.lua" }) do
    assert(loadfile(Env.ROOT .. "/" .. f))("HardCounters", ns)
  end
  env.M = ns.BoardModel
  return env
end

local function login(env, guid, offline)
  env:fire("PLAYER_LOGOUT")
  local sv = { HardCountersDB = Env.svCopy(env.sv.HardCountersDB) }
  local chars = Env.svCopy(env.chars)
  chars[guid] = chars[guid] or { boards = Env.svCopy(env.chars[env.guid].boards) }
  return start(Env.new({ t = env.t + (offline or 60), guid = guid, sv = sv, settings = Env.svCopy(env.ns.settings),
    chars = chars }))
end

local function quality(HC, id, scope, opts)
  opts = opts or {}
  opts.quality = true
  return select(6, HC:Reading(id, scope, opts))
end

local function lines(M, tile, board)
  local out = {}
  for _, l in ipairs(M.Explain(tile, board)) do out[#out + 1] = l.text end
  return table.concat(out, "\n")
end

describe("a value's quality (HC-88)", function()
  it("is asked for, returned last, and the caller's table is reused (cleared first)", function()
    local env = start(Env.new({ guid = MAIN }))
    local HC = env.HC
    assert.is_true(HC:Supports("quality"))
    assert.is_nil(select(6, HC:Reading("t:dist", "session")))             -- not asked: none
    HC:Emit("t:dist", 10, "walk")
    local mine = { estimate = true, asOf = 1 }
    local q = select(6, HC:Reading("t:dist", "session", { quality = mine }))
    assert.are.equal(mine, q)
    assert.is_nil(q.estimate)
    assert.is_nil(q.asOf)
  end)

  it("marks estimates from both ends: the counter's accuracy, and writes marked estimated (with the share)", function()
    local env = start(Env.new({ guid = MAIN }))
    local HC = env.HC
    HC:Emit("t:air", 4)
    local q = quality(HC, "t:air", "session")
    assert.are.same({ true, "counter" }, { q.estimate, q.estimateWhy })
    q = quality(HC, "t:air", "today")                                       -- storage: the counter's accuracy
    assert.is_true(q.estimate)
    HC:Emit("t:dist", 300, "walk")
    assert.is_true(HC:EmitEstimate("t:dist", 100, "walk"))
    assert.is_false(HC:EmitEstimate("t:nope", 1))
    assert.are.equal(400, (HC:Reading("t:dist", "session")))                -- counted like any write
    q = quality(HC, "t:dist", "session")
    assert.are.same({ true, "writes", 0.25 }, { q.estimate, q.estimateWhy, q.estimateShare })
    q = quality(HC, "t:by", "session", { arg = "walk" })
    assert.are.same({ true, "writes" }, { q.estimate, q.estimateWhy })
    assert.is_nil(q.estimateShare)                                          -- one member: only "partly"
    q = quality(HC, "t:dist", "today")
    assert.is_nil(q.estimate)                                               -- storage carries only accuracy
    -- a board's window opened after the estimate: none of it in there
    local M = env.M
    local b = M.Create(nil, { name = "B" })
    local t = M.AddReading(b, "t:dist")
    HC:Emit("t:dist", 50, "walk")
    local qb = {}
    M.TileValue(t, b, nil, qb)
    assert.is_nil(qb.estimate)
    HC:EmitEstimate("t:dist", 50, "walk")
    M.TileValue(t, b, nil, qb)
    assert.are.equal(0.5, qb.estimateShare)
    assert.are.same({ "~", "" }, { M.QualityMarks(qb) })
    assert.truthy(lines(M, t, b):find("About 50% of it is estimated: estimated inside dungeons.", 1, true))
    -- the run's records keep the estimated part with the rest
    HC:StartRun("r")
    HC:EmitEstimate("t:dist", 20, "walk")
    assert.are.equal(20, env.ns.Win.Deltas(env.ns.OpenRun())["t:dist"].est)
  end)

  it("marks settling, stale (with its word), late, partial and asOf", function()
    local env = start(Env.new({ guid = MAIN }))
    local HC, M = env.HC, env.M
    HC:Emit("t:dist", 10, "walk")
    env:advance(90)
    local q = quality(HC, "t:dist", "session", { calc = "perHour" })
    assert.is_true(q.settling)
    HC:Observe("t:owned", 70)
    local observed = env.t
    env.stale = true
    q = quality(HC, "t:owned", "now")
    assert.are.equal("in combat", q.stale)
    assert.is_nil(q.asOf)                                                  -- observed this login
    env.stale = false
    -- late: an item nothing watched before, on a board whose period had begun
    local b = M.Create(nil, { name = "Loot" })
    M.AddReading(b, "t:dist")
    env:advance(60)
    local t = M.AddReading(b, "t:looted", nil, nil, 2589)
    local qb = {}
    M.TileValue(t, b, nil, qb)
    assert.is_number(qb.late)
    assert.are.equal(qb.late, M.LateSince(t, b))
    -- another login: the stock is as of the last one, and an alt that never counted leaves the account partial
    local again = login(env, MAIN, 7200)
    q = quality(again.HC, "t:owned", "now")
    assert.are.equal(observed, q.asOf)
    local bb = again.M.Create(nil, { name = "Now", scope = "now" })
    local tn = again.M.AddReading(bb, "t:owned", nil, "now")
    local qn = {}
    again.M.TileValue(tn, bb, nil, qn)
    assert.are.same({ "", "as of 2 h ago" }, { again.M.QualityMarks(qn) })
    assert.truthy(lines(again.M, tn, bb):find("As of 2 h ago", 1, true))
    again.HC:Observe("t:owned", 71)
    assert.is_nil(quality(again.HC, "t:owned", "now").asOf)                -- observed again: current
    local alt = login(again, ALT)
    q = quality(alt.HC, "t:dist", "today", { who = "account" })
    assert.is_true(q.partial)
    alt.HC:Emit("t:dist", 1, "walk")
    q = quality(alt.HC, "t:dist", "today", { who = "account" })
    assert.is_nil(q.partial)
  end)

  it("says a counter's verdict in Alt+click when it isn't plain", function()
    local env = start(Env.new({ guid = MAIN }))
    local M = env.M
    local b = M.Create(nil, { name = "B" })
    local t = M.AddReading(b, "t:air")
    env.HC:Emit("t:air", 2)
    local text = lines(M, t, b)
    assert.truthy(text:find("This number is an estimate: from the fall's length.", 1, true))
    assert.truthy(text:find("Counted with known gaps: from the fall's length.", 1, true))
    assert.are.equal("~", (M.QualityMarks(select(6, M.TileValue(t, b, nil, {})))))
  end)
end)
