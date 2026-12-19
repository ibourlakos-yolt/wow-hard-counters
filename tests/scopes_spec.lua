-- `timer` and `run`, and scopes by kind (HC-91, ontology S1 and S2; DESIGN §21). The board's own window is the scope
-- `timer`; `run` is the dungeon run (HC-101 P4) everywhere, so a board or tile can follow it; a reading's `scopes` name
-- kinds, and every window with a clock keeps the same things (members, the best, the recent rate).
local Env = require("env")

local function setup(HC)
  HC:RegisterPack("Test", { namespace = "t" })
  HC:RegisterCounter({ id = "t:drop", version = 1, measures = { "sum", "count" }, best = true })
  HC:RegisterCounter({ id = "t:items", version = 1, measures = { "sum", "count" },
    dimensions = { { name = "item", cap = 4096 } }, aggregations = { {}, { "item" } } })
end

local function readings(env)
  local HC = env.HC
  Env.trackAll(env, "t:all", { "t:drop", "t:items" }, "off")
  -- a best single value, declared as before HC-91 ("run" only): now every window with a clock
  HC:RegisterReading("t:best", { title = "Best drop", tracker = "t:all", counter = "t:drop", best = true, scopes = { "run" } })
  HC:RegisterReading("t:looted", { title = "%s looted", tracker = "t:all", counter = "t:items",
    param = { dim = "item", type = "item" }, scopes = { "run", "session", "today" } })
  -- one clock kind named: the others come with it
  HC:RegisterReading("t:sess", { title = "Drops this session", tracker = "t:all", counter = "t:drop", scopes = { "session" } })
end

--- A booted engine with Basics, the test pack and the board model. settings: the profile (boards in it are this
--- character's); chars: other characters' settings.
local function boot(settings, chars)
  Env.BASICS = true
  local env = Env.new({ settings = settings, chars = chars })
  local game = { money = 100000, xp = 100, xpMax = 1000, level = 20 }
  _G.GetMoney = function() return game.money end
  _G.UnitXP = function() return game.xp end
  _G.UnitXPMax = function() return game.xpMax end
  _G.UnitLevel = function() return game.level end
  _G.GetXPExhaustion = function() return 0 end
  env:load()
  setup(env.HC)
  Env.trackAll(env, "env:time", { "hc:time.active" })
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
  readings(env)
  env.M = ns.BoardModel
  return env
end

--- A board store as 0.5.0-beta6 to HC-96 saved it (v8): tiles in the collection, "run" for the board's timer.
local function v8Store()
  return { v = 8, nextId = 3, nextTile = 5, seeded = true,
    tiles = {
      t1 = { id = "t1", kind = "reading", reading = "hc:gold", scope = "run", follow = true, calc = "perHour", display = "number" },
      t2 = { id = "t2", kind = "reading", reading = "hc:xplevel", scope = "now", display = "bar" },
      t3 = { id = "t3", kind = "reading", reading = "hc:net", scope = "session", display = "number" },
      t4 = { id = "t4", kind = "reading", reading = "hc:gold", scope = "session", follow = true, display = "number" },
    },
    tileOrder = { "t1", "t2", "t3", "t4" },
    list = {
      { id = "b1", name = "Farming", preset = "run", shown = true, mini = false, width = 260, show = {},
        tiles = { { ref = "t1", size = "large" }, { ref = "t2", size = "line" }, { kind = "splits" }, { ref = "t3", size = "half" } } },
      { id = "b2", name = "Day", shown = false, mini = false, width = 260, show = {}, scope = "session",
        tiles = { { ref = "t4", size = "line" } } },
    } }
end

describe("timer and run (HC-91)", function()
  it("migrates a saved v8 store once: tiles on the board's timer read `timer`, every other scope stays", function()
    local presets = { next = 2, list = { { key = "user:1", name = "Mine", mini = false, show = {},
      tiles = { { kind = "reading", reading = "hc:gold", scope = "run", follow = true, display = "number", size = "line" },
        { kind = "reading", reading = "hc:rested", scope = "now", display = "number", size = "half" } } } } }
    local env = boot({ boards = v8Store(), boardPresets = presets })
    local M, ns = env.M, env.ns
    local B = M.Store()
    assert.are.equal(10, B.v)                                       -- (v10, HC-101 P4: the splits row goes)
    assert.are.equal("timer", B.tiles.t1.scope)
    assert.is_true(B.tiles.t1.follow)
    assert.are.equal("now", B.tiles.t2.scope)
    assert.are.equal("session", B.tiles.t3.scope)
    assert.are.equal("session", B.tiles.t4.scope)
    local farm, day = B.list[1], B.list[2]
    assert.are.equal(3, #farm.tiles)
    assert.are.equal("timer", M.BoardScope(farm))
    assert.is_nil(farm.scope)
    assert.are.equal("session", M.BoardScope(day))
    assert.is_true(M.UsesTimer(farm))
    assert.is_true(M.OnTimer(farm))
    assert.is_false(M.UsesTimer(day))
    -- the tile reads its board's window, as before; its label names no scope (it is the board's)
    assert.truthy(M.TileWindow(farm.tiles[1], farm))
    ns.HC:Emit("hc:money.in", 700, "none", 1429)
    env:advance(3600)
    assert.are.equal(700, (M.TileValue(farm.tiles[1], farm)))
    assert.are.equal("Gold/h", M.TileLabel(farm.tiles[1], farm))
    assert.are.equal("Net gold \194\183 session", M.TileLabel(farm.tiles[3], farm))
    -- once: a tile set to the open run afterwards keeps it
    M.SetScope(farm.tiles[3], "run", farm)
    M.Store()
    assert.are.equal("run", B.tiles.t3.scope)
    assert.is_nil(M.TileWindow(farm.tiles[3], farm))
    -- the player's own presets: their timer tiles too, once (settings.boardPresets.v = 2; v3 drops splits rows)
    local p = M.UserPresets()[1]
    assert.are.equal(3, env.ns.settings.boardPresets.v)
    assert.are.equal("timer", p.tiles[1].scope)
    assert.are.equal("now", p.tiles[2].scope)
    local made = M.Create("user:1")
    assert.are.equal("timer", made.tiles[1].scope)
    assert.is_true(made.tiles[1].follow)
    assert.is_true(M.UsesTimer(made))
  end)

  it("copies a board from a character whose store is still v8: its timer stays the timer, its store untouched", function()
    local env = boot(nil, { ["Alt - Realm"] = { boards = v8Store() } })
    local M = env.M
    local from
    for _, o in ipairs(M.OtherBoards()) do if o.key == "Alt - Realm" then from = o end end
    assert.truthy(from)
    local copy = M.Duplicate(from.boards[1], nil, from.store)
    assert.are.equal("timer", copy.tiles[1].scope)
    assert.is_true(M.UsesTimer(copy))
    assert.are.equal("session", copy.tiles[3].scope)
    assert.are.equal(8, from.store.v)                             -- the alt migrates its own at its next login
    assert.are.equal("run", from.store.tiles.t1.scope)
  end)

  it("reads a pack preset's \"run\" as the board's timer, as before; no scope is the timer too", function()
    local env = boot()
    local M, HC = env.M, env.HC
    HC:RegisterBoardPreset("t:farm", { name = "Pack farm", tiles = { { reading = "hc:gold", scope = "run" },
      { reading = "hc:net" }, { reading = "hc:gold", scope = "session" }, { reading = "hc:gold", scope = "timer" } } })
    local b = M.Create("t:farm")
    local scopes = {}
    for i, t in ipairs(b.tiles) do scopes[i] = t.scope .. (t.follow and "*" or "") end
    assert.same({ "timer*", "timer*", "session", "timer*" }, scopes)
    for _, key in ipairs({ "run", "pocket", "apprentice", "journeyman", "leveling" }) do
      for _, t in ipairs(M.Create(key).tiles) do
        if t.kind == "reading" then assert.is_true(t.scope == "timer" or t.scope == "now") end
      end
    end
  end)

  it("lets a board follow the dungeon run: each run as it goes, no Pause or Reset, the last one held after it", function()
    local env = boot()
    local M, HC, ns = env.M, env.HC, env.ns
    local b = M.Create(nil, { name = "Dungeon" })
    assert.is_true(M.SetBoardScope(b, "run"))
    assert.are.equal("run", b.scope)
    local gold = M.AddReading(b, "hc:gold")
    assert.are.equal("run", gold.scope)
    assert.is_true(gold.follow)
    local items = M.AddReading(b, "t:looted", nil, nil, 7)
    assert.are.equal("run", items.scope)
    -- before any dungeon: no value, no clock, no window of the board's own
    assert.are.equal("norun", select(4, M.TileValue(gold, b)))
    assert.is_nil((M.BoardClock(b)))
    assert.is_false(M.OnTimer(b))
    assert.is_true(M.HasHeader(b))                                  -- "Dungeon · no run yet"
    assert.is_nil(b.wid)
    -- a dungeon's door starts the run: the board shows it
    env:enterDungeon()
    assert.are.equal(0, (M.TileValue(items, b)))                   -- (an item is kept from the tile's first read)
    HC:Emit("hc:money.in", 400, "none", 1429)
    HC:Emit("t:items", 3, 7)
    env:advance(120)
    assert.are.equal(400, (M.TileValue(gold, b)))
    assert.are.equal(3, (M.TileValue(items, b)))
    local kind, st, active = M.BoardClock(b)
    assert.are.same({ "run", "running", 120 }, { kind, st, active })
    assert.are.equal(0.5, M.TickRate(b, true))
    assert.is_nil(M.ControlAll(b, "reset"))                          -- the run is the timeline's: no Pause or Reset here
    assert.is_nil(M.BoardSavable(b))
    -- out of the door: the last run holds still
    env:leaveDungeon()
    HC:Emit("hc:money.in", 5, "none", 1429)
    env:advance(60)
    assert.are.equal(400, (M.TileValue(gold, b)))
    kind, st, active = M.BoardClock(b)
    assert.are.same({ "run", "stopped", 120 }, { kind, st, active })
    -- the next run starts from nothing
    env:enterDungeon(100034)
    HC:Emit("hc:money.in", 50, "none", 1429)
    assert.are.equal(50, (M.TileValue(gold, b)))
    assert.is_nil(b.wid)
    -- a tile can take the run on a board on its timer too; the timer still counts its own
    local t = M.Create(nil, { name = "Mixed" })
    local own = M.AddReading(t, "hc:gold")
    local run = M.AddReading(t, "hc:gold", nil, "run")
    assert.are.equal("timer", own.scope)
    assert.is_nil(run.follow)
    HC:Emit("hc:money.in", 25, "none", 1429)
    assert.are.equal(25, (M.TileValue(own, t)))
    assert.are.equal(75, (M.TileValue(run, t)))
    assert.are.equal("Gold in \194\183 run", M.TileLabel(run, t))
    local open = 0
    for _, c in ipairs(M.ScopeChoices(own, t)) do if c.scope == "run" and c.ok then open = open + 1 end end
    assert.are.equal(1, open)
    assert.is_truthy(ns.CLOCK_SCOPES.run and ns.CLOCK_SCOPES.timer and ns.CLOCK_SCOPES.session)
  end)

  it("keeps HC:Reading's run the dungeon run; the timer is a tile's, with no value without a board's window", function()
    local env = boot()
    local HC, ns = env.HC, env.ns
    assert.is_true(HC:Supports("scopeKinds"))
    assert.are.equal("norun", select(4, HC:Reading("hc:gold", "run")))
    assert.are.equal("notimer", select(4, HC:Reading("hc:gold", "timer")))
    env:enterDungeon()
    HC:Emit("hc:money.in", 900, "none", 1429)
    assert.are.equal(900, (HC:Reading("hc:gold", "run")))
    assert.are.equal(900, (HC:Reading("hc:gold")))                  -- a reading's default scope: the run, as before
    local w = env.M.BoardWindow(env.M.Create(nil, { name = "W" }))
    HC:Emit("hc:money.in", 10, "none", 1429)
    assert.are.equal(10, (ns.ReadingOver("hc:gold", w)))
  end)

  it("reads a reading's scopes as kinds: one clock scope admits the timer, the run and the session", function()
    local env = boot()
    local HC, ns, M = env.HC, env.ns, env.M
    local r = ns.readings["t:sess"]
    assert.is_true(r.scopeSet.timer and r.scopeSet.run and r.scopeSet.session)
    assert.same({ "run", "session", "fight", "pull" }, HC:GetReading("t:sess").scopes)   -- what HC:Reading reads: no timer
    assert.same({ "run", "session", "fight", "pull" }, HC:GetReading("t:best").scopes)
    assert.is_true((ns.Fits({ reading = r, scope = "run" }, "scope")))
    assert.is_false((ns.Fits({ reading = r, scope = "today" }, "scope")))
    -- recent over every clock kind; refused over a calendar day with the new words
    for _, s in ipairs({ "timer", "run", "session", "fight", "pull" }) do
      assert.is_true((ns.Fits({ reading = ns.readings["hc:gold"], calc = "recent", scope = s }, "calc")))
    end
    local ok, why, rule = ns.Fits({ reading = ns.readings["hc:gold"], calc = "recent", scope = "today" }, "calc")
    assert.is_false(ok)
    assert.are.equal("needs the timer, the run, the session or a fight", ns.RuleText(rule, {}, why))
    assert.has_error(function() HC:RegisterReading("t:x", { counter = "t:drop", best = true, scopes = { "run", "today" } }) end)
    -- a new tile on a board on its timer still starts there
    local b = M.Create(nil, { name = "B" })
    assert.are.equal("timer", M.AddReading(b, "t:sess").scope)
  end)

  it("keeps the best per counter on the session too: Best drop follows a board on the session (HC-55's limit goes)", function()
    local env = boot()
    local M, HC = env.M, env.HC
    local b = M.Create(nil, { name = "Day" })
    M.SetBoardScope(b, "session")
    local best = M.AddReading(b, "t:best")
    assert.are.equal("session", best.scope)
    assert.is_true(best.follow)
    for _, v in ipairs({ 50, 200, 80 }) do HC:Emit("t:drop", v) end
    assert.are.equal(200, (M.TileValue(best, b)))
    assert.are.equal(200, (HC:Reading("t:best", "session")))
    -- the dungeon run keeps its own, the board's timer its own (its window)
    local timer = M.Create(nil, { name = "Timer" })
    local tb = M.AddReading(timer, "t:best")
    assert.are.equal("timer", tb.scope)
    env:enterDungeon()
    HC:Emit("t:drop", 120)
    assert.are.equal(120, (HC:Reading("t:best", "run")))
    assert.are.equal(120, (M.TileValue(tb, timer)))
    assert.are.equal(200, (HC:Reading("t:best", "session")))
    -- and the board follows the run with its best
    M.SetBoardScope(b, "run")
    assert.are.equal("run", best.scope)
    assert.are.equal(120, (M.TileValue(best, b)))
  end)

  it("marks a member first kept after the session began as late on the session, as on a board's timer", function()
    local env = boot()
    local HC = env.HC
    HC:Emit("t:items", 2, 9)
    env:advance(60)
    local v, _, _, _, _, q = HC:Reading("t:looted", "session", { arg = 9, quality = true })
    assert.are.equal(0, v)                                            -- nothing watched item 9 before: from now on
    assert.is_number(q.late)
    HC:Emit("t:items", 4, 9)
    assert.are.equal(4, (HC:Reading("t:looted", "session", { arg = 9 })))
  end)
end)
