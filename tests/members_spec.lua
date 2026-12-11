-- A member as a reading's value (HC-89, ontology V3, DESIGN §19.4): "Moving now" is a member of a small dimension
-- ("swim"), its text the member's label; total only, drawn as a number only, never a run value or a target.
local Env = require("env")

local MODES = { walk = "Walking", swim = "Swimming" }

local function start(env)
  env:load()
  local HC = env.HC
  HC:RegisterPack("Test", { namespace = "t" })
  HC:RegisterCounter({ id = "t:dist", version = 1, measures = { "sum", "count" },
    dimensions = { { name = "mode", cap = 16 } }, aggregations = { {}, { "mode" } }, runBreakdowns = { "mode" } })
  Env.trackAll(env, "t:all", { "t:dist", "hc:time.active" })
  HC:RegisterReading("t:now", { title = "Moving now", tracker = "t:all", scopes = { "now", "run" },
    value = "member", memberLabel = function(k) return MODES[k] end,
    compute = function() return env.mode end })
  HC:RegisterReading("t:dist", { title = "Distance", tracker = "t:all", counter = "t:dist", scopes = { "run", "session" } })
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

describe("a member as a reading's value (HC-89)", function()
  it("reads the member key, with its label as the text", function()
    local env = start(Env.new())
    local HC = env.HC
    assert.is_true(HC:Supports("memberValues"))
    assert.is_nil((HC:Reading("t:now", "now")))
    env.mode = "swim"
    local v, text, settled, state = HC:Reading("t:now", "now")
    assert.are.equal("swim", v)
    assert.are.equal("Swimming", text)
    assert.is_true(settled)
    assert.is_nil(state)
    env.mode = "hover"                                          -- no label: the key as is
    assert.are.equal("hover", select(2, HC:Reading("t:now", "now")))
    assert.are.equal("member", HC:GetReading("t:now").value)
    assert.are.equal("number", HC:GetReading("t:dist").value)
  end)

  it("allows total only, Number only, no target, and is no run value", function()
    local env = start(Env.new())
    local HC, M, ns = env.HC, env.M, env.ns
    assert.are.same({ "total" }, HC:GetReading("t:now").calcs)
    assert.are.equal("calc", select(4, HC:Reading("t:now", "now", { calc = "perHour" })))
    for _, id in ipairs(ns.readingOrder) do assert.are_not.equal("t:now", id) end
    env.mode = "walk"
    local b = M.Create(nil, { name = "Travel", scope = "now" })
    local t = M.AddReading(b, "t:now", nil, "now")
    assert.is_true(M.DisplayFits(t, "number"))
    for _, d in ipairs({ "bar", "gauge", "odometer", "mix" }) do assert.is_false(M.DisplayFits(t, d)) end
    assert.is_false(M.SetDisplay(t, "bar"))
    t.target = 5
    assert.is_nil(M.TileTarget(t))
    assert.is_nil(M.Progress(t, b))
    assert.are.equal("Walking", select(2, M.TileValue(t, b)))
  end)

  it("refuses what a member value can't be", function()
    local env = start(Env.new())
    local HC = env.HC
    assert.has_error(function() HC:RegisterReading("t:b1", { title = "B", counter = "t:dist", value = "member" }) end)
    assert.has_error(function() HC:RegisterReading("t:b2", { title = "B", compute = function() end, value = "text" }) end)
    assert.has_error(function()
      HC:RegisterReading("t:b3", { title = "B", compute = function() end, value = "member", calcs = { "total" } })
    end)
    assert.has_error(function()
      HC:RegisterReading("t:b4", { title = "B", compute = function() end, value = "member", target = 3 })
    end)
  end)
end)
