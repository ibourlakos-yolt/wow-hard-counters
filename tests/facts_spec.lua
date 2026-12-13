-- A stock's time of observation (HC-85, ontology D4, DESIGN §19.1): the stock's counter total keeps when it was last
-- observed, overall and per member; a fact (a ready time, an expiry) keeps no storage history unless its pack asks.
local Env = require("env")

local MAIN, ALT = "Player-1-00000001", "Player-1-00000002"

local function setup(env)
  local HC = env.HC
  HC:RegisterPack("Test", { namespace = "t" })
  HC:RegisterCounter({ id = "t:owned", version = 1, kind = "stock", measures = { "last" },
    dimensions = { { name = "bag", cap = 8 } }, aggregations = { {}, { "bag" } } })
  HC:RegisterCounter({ id = "t:ready", version = 1, kind = "stock", measures = { "last" }, fact = true })
  HC:RegisterCounter({ id = "t:expiry", version = 1, kind = "stock", measures = { "last" }, fact = true,
    grains = { "day", "lifetime" } })
  Env.trackAll(env, "t:all", { "t:owned", "t:ready", "t:expiry", "hc:time.active" }, "daily")
  HC:RegisterReading("t:owned", { title = "Owned", tracker = "t:all", counter = "t:owned", scopes = { "now", "today" } })
  HC:RegisterReading("t:ready", { title = "Ready at", tracker = "t:all", counter = "t:ready", scopes = { "now", "today" } })
end

local function start(env)
  env:load()
  setup(env)
  env:fire("ADDON_LOADED", "HardCounters")
  env.sv.HardCountersDB = _G.HardCountersDB
  env:fire("PLAYER_ENTERING_WORLD", true, false)
  return env
end

local function login(env, guid, offline)
  env:fire("PLAYER_LOGOUT")
  local sv = { HardCountersDB = Env.svCopy(env.sv.HardCountersDB) }
  local r = Env.new({ t = env.t + (offline or 60), guid = guid, sv = sv, settings = Env.svCopy(env.ns.settings),
    chars = Env.svCopy(env.chars) })
  return start(r)
end

describe("a stock's time of observation (HC-85)", function()
  it("keeps when the stock and each member were last observed, across a login", function()
    local env = start(Env.new({ guid = MAIN }))
    local HC = env.HC
    assert.is_true(HC:Supports("facts"))
    assert.is_nil(HC:ObservedAt("t:owned"))
    local t0 = env.t
    HC:Observe("t:owned", 30, "bags")
    env:advance(90)
    HC:Observe("t:owned", 12, "bank")
    assert.are.equal(t0 + 90, HC:ObservedAt("t:owned"))
    assert.are.equal(t0, HC:ObservedAt("t:owned", "bag", "bags"))
    assert.are.equal(t0 + 90, HC:ObservedAt("t:owned", "bag", "bank"))
    assert.is_nil(HC:ObservedAt("t:owned", "bag", "mail"))
    local again = login(env, MAIN, 3600)
    assert.are.equal(12, (again.HC:Reading("t:owned", "now")))
    assert.are.equal(t0 + 90, again.HC:ObservedAt("t:owned"))       -- an earlier login's value, and when it was read
    local alt = login(again, ALT)
    assert.is_nil(alt.HC:ObservedAt("t:owned"))                       -- each character's own
  end)

  it("keeps a fact out of storage unless its pack names grains", function()
    local env = start(Env.new({ guid = MAIN }))
    local HC, ns = env.HC, env.ns
    HC:Observe("t:ready", env.t + 3600)
    assert.is_true(ns.counters["t:ready"].active)
    assert.is_nil(ns.counters["t:ready"].h)                           -- no history, whatever the tracker keeps
    assert.are.equal("needs history", select(4, HC:Reading("t:ready", "today")))
    assert.are.equal(env.t + 3600, (HC:Reading("t:ready", "now")))     -- the counter total has it
    assert.truthy(ns.counters["t:expiry"].h)                          -- its pack asked: days and lifetime
    assert.truthy(ns.counters["t:owned"].h)                           -- an ordinary stock keeps days as before
    assert.is_true(HC:GetCounter("t:ready").fact)
    assert.is_false(HC:GetCounter("t:owned").fact)
  end)

  it("refuses fact on a flow", function()
    local env = start(Env.new({ guid = MAIN }))
    assert.has_error(function()
      env.HC:RegisterCounter({ id = "t:bad", version = 1, kind = "flow", fact = true })
    end)
  end)
end)
