-- Ticking readings (HC-90, ontology V4, DESIGN §19.3): a reading whose value moves with the clock alone (a
-- countdown over a fact observed with its time, HC-85) declares `ticks`; a shown board with it redraws every second.
local Env = require("env")

local function start(env)
  env:load()
  local HC = env.HC
  HC:RegisterPack("Test", { namespace = "t" })
  HC:RegisterCounter({ id = "t:ready", version = 1, kind = "stock", measures = { "last" }, fact = true })
  Env.trackAll(env, "t:all", { "t:ready", "hc:time.active" })
  HC:RegisterReading("t:readyat", { title = "Ready at", tracker = "t:all", counter = "t:ready", scopes = { "now" },
    hidden = true })
  HC:RegisterReading("t:readyin", { title = "Ready in", tracker = "t:all", scopes = { "now" }, formatter = "duration",
    inputs = { "t:readyat" }, ticks = true,
    compute = function(get)
      local at = get("t:readyat")
      if not at then return nil end
      return math.max(0, at - HC:Now())
    end })
  HC:RegisterReading("t:plain", { title = "Plain", tracker = "t:all", scopes = { "now" }, compute = function() return 1 end })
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

describe("ticking readings (HC-90)", function()
  it("a countdown over a fact counts down with the clock", function()
    local env = start(Env.new())
    local HC = env.HC
    assert.is_true(HC:Supports("ticks"))
    assert.is_true(HC:GetReading("t:readyin").ticks)
    assert.is_false(HC:GetReading("t:plain").ticks)
    assert.is_nil((HC:Reading("t:readyin", "now")))
    HC:Observe("t:ready", env.t + 600)
    assert.are.equal(600, (HC:Reading("t:readyin", "now")))
    env:advance(90)
    local v, text = HC:Reading("t:readyin", "now")
    assert.are.equal(510, v)
    assert.are.equal("8:30", text)
    env:advance(3600)
    assert.are.equal(0, (HC:Reading("t:readyin", "now")))
  end)

  it("makes a shown board redraw every second, and only while it shows one", function()
    local env = start(Env.new())
    local M = env.M
    local b = M.Create(nil, { name = "Timers", scope = "now" })
    M.AddReading(b, "t:plain", nil, "now")
    assert.is_false(M.BoardTicks(b))
    assert.are.equal(5, M.TickRate(b, false))
    local t = M.AddReading(b, "t:readyin", nil, "now")
    assert.is_true(M.BoardTicks(b))
    assert.are.equal(1, M.TickRate(b, false))
    t.off = true                                      -- off the HUD: nothing on screen ticks
    assert.are.equal(5, M.TickRate(b, false))
  end)

  it("refuses ticks that aren't true", function()
    local env = start(Env.new())
    assert.has_error(function()
      env.HC:RegisterReading("t:bad", { title = "Bad", compute = function() return 1 end, ticks = "yes" })
    end)
  end)
end)
