-- One table of what combines with what (HC-95, ontology §10 O1, O2; DESIGN §19.5): every rule between a tile's axes
-- in Core/Rules.lua, each refusal with its reason; asked by HC:Reading, the tile menu and the displays alike. The
-- debts lifted: R3 (HC-86), R4 (one zone on its own time; a set, a rate per member), R9's bar (recent).
local Env = require("env")

local function start(env)
  env:load()
  local HC = env.HC
  HC:RegisterPack("Test", { namespace = "t" })
  HC:RegisterCounter({ id = "t:gold", version = 1, measures = { "sum", "count" },
    dimensions = { { name = "zone", cap = 64 } }, aggregations = { {}, { "zone" } }, runBreakdowns = { "zone" } })
  HC:RegisterCounter({ id = "t:bags", version = 1, kind = "stock", measures = { "last" },
    dimensions = { { name = "bag", cap = 8 } }, aggregations = { {}, { "bag" } } })
  HC:RegisterCounter({ id = "t:lvl", version = 1, kind = "stock", measures = { "last", "min", "max" } })
  Env.trackAll(env, "t:all", { "t:gold", "t:bags", "t:lvl", "hc:time.active" }, "off")
  HC:RegisterReading("t:gold", { title = "Gold", tracker = "t:all", counter = "t:gold", scopes = { "run", "session", "today" } })
  HC:RegisterReading("t:goldin", { title = "Gold in %s", tracker = "t:all", counter = "t:gold",
    param = { dim = "zone", type = "zone" }, scopes = { "run", "session", "today" } })
  HC:RegisterReading("t:inbag", { title = "In %s", tracker = "t:all", counter = "t:bags", param = { dim = "bag" },
    scopes = { "now", "session" } })
  HC:RegisterReading("t:low", { title = "Lowest level", tracker = "t:all", counter = "t:lvl", measure = "min",
    scopes = { "session", "now" } })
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

describe("one table of what combines with what (HC-95)", function()
  it("lists the review's rules once, with a reason each; R3 lifted, R16 added (HC-96)", function()
    local env = start(Env.new())
    local ns = env.ns
    local ids = {}
    for _, rule in ipairs(ns.RULES) do
      assert.is_nil(ids[rule.id])
      ids[rule.id] = true
      assert.is_string(rule.why)
      assert.truthy(rule.text)
      assert.truthy(rule.kind == "real" or rule.kind == "debt")
      assert.is_string(rule.note)
    end
    for _, id in ipairs({ "R0", "R1", "R2", "R4", "R5", "R6", "R7", "R8", "R9", "R10", "R11", "R12", "R13", "R14", "R15", "R16" }) do
      assert.is_true(ids[id], id)
    end
    assert.is_nil(ids.R3)
    assert.is_true(ids.R16)
  end)

  it("answers HC:Reading, the menus and the displays from the same rules", function()
    local env = start(Env.new())
    local HC, ns, M = env.HC, env.ns, env.M
    local r = ns.readings["t:gold"]
    -- R2: recent over a calendar day; the same "no" in HC:Reading and in the menu, with its words
    local ok, why, rule = ns.Fits({ reading = r, calc = "recent", scope = "today" })
    assert.are.same({ false, "scope", "R2" }, { ok, why, rule.id })
    assert.are.equal("calc", select(4, HC:Reading("t:gold", "today", { calc = "recent" })))
    local b = M.Create(nil, { name = "B" })
    local t = M.AddReading(b, "t:gold", nil, "today")
    for _, c in ipairs(M.CalcChoices(t)) do
      if c.calc == "recent" then assert.are.same({ false, "needs the timer, the run, the session or a fight" }, { c.ok, c.text }) end
    end
    -- R0: a scope the reading doesn't list
    assert.are.equal("scope", select(4, HC:Reading("t:gold", "now")))
    -- R6: another character's windows don't move (HC-84 will ask it)
    local ok6, why6, rule6 = ns.Fits({ reading = r, scope = "session", who = "Player-1-00000009" }, "scope")
    assert.are.same({ false, "scope", "R6" }, { ok6, why6, rule6.id })
    assert.is_true((ns.Rule("R6").check({ scope = "today", who = "Player-1-00000009" })))
    -- R5: a stock's member over our windows: sums only
    env.HC:Observe("t:bags", 3, "bank")
    assert.are.equal(3, (HC:Reading("t:inbag", "now", "bank")))
    assert.are.equal("unknown", select(4, HC:Reading("t:inbag", "session", "bank")))
    local bt = M.AddReading(b, "t:inbag", nil, "now", "bank")
    for _, c in ipairs(M.ScopeChoices(bt, b)) do
      if c.scope == "session" then assert.are.same({ false, "sums only for one kind here" }, { c.ok, c.why }) end
    end
    -- R7: the account's lowest level over a window means nothing: no value, no state
    env.HC:Observe("t:lvl", 12)
    assert.are.equal(12, (HC:Reading("t:low", "session")))
    local v, _, _, st = HC:Reading("t:low", "session", nil, "account")
    assert.is_nil(v)
    assert.is_nil(st)
    -- R8 in the scope menu: needs history, and one click can turn it on
    for _, c in ipairs(M.ScopeChoices(t, b)) do
      if c.scope == "today" then assert.are.same({ false, "needs history", true }, { c.ok, c.why, c.history }) end
    end
    -- R9 to R14 come from the displays' own declarations
    local okb, whyb, ruleb = ns.Fits({ reading = r, display = "bar", calc = "recent" })
    assert.are.same({ true }, { okb, whyb, ruleb and ruleb.id })
    assert.is_false((ns.Fits({ reading = r, display = "odometer", calc = "recent" })))
    assert.is_false((ns.Fits({ display = "bar", target = false })))
    assert.is_false((ns.Fits({ display = "gauge", size = "large" })))
    assert.is_true((ns.Fits({ reading = r, display = "number", secret = true, scope = "now" }, "secret")))
    assert.is_false((ns.Fits({ reading = r, display = "bar", secret = true, scope = "now" }, "secret")))
    assert.is_false((ns.Fits({ reading = r, display = "number", secret = true, scope = "now", who = "account" }, "secret")))
  end)

  it("lifts R4: one zone's recent rate decays only on the time spent in that zone", function()
    local env = start(Env.new())
    local HC, ns = env.HC, env.ns
    env.zone = 1429
    env:fire("ZONE_CHANGED_NEW_AREA")
    -- a shown tile asks at every redraw: a member's rate folds when it is read (whole counters every 15 s)
    local R = { arg = 1429, calc = "recent" }
    HC:Reading("t:goldin", "session", R)
    for _ = 1, 10 do env:advance(60); HC:Emit("t:gold", 100, 1429); HC:Reading("t:goldin", "session", R) end
    local here, _, settled = HC:Reading("t:goldin", "session", { arg = 1429, calc = "recent" })
    assert.is_near(6000, here, 60)                                     -- ten minutes at 6,000/h, all of them here
    assert.is_true(settled)
    -- an hour elsewhere: the whole counter's rate fades, this zone's holds (no time spent there)
    env.zone = 1430
    env:fire("ZONE_CHANGED_NEW_AREA")
    env:advance(3600)
    ns.FoldRecent()
    assert.is_near(here, (HC:Reading("t:goldin", "session", { arg = 1429, calc = "recent" })), 1)
    assert.is_true((HC:Reading("t:gold", "session", { calc = "recent" })) < here / 4)
    -- its trend is recent against per hour, both on that zone's time: on pace
    local tv = HC:Reading("t:goldin", "session", { arg = 1429, calc = "trend" })
    assert.is_near(0, tv, 1)
  end)
end)
