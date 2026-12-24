-- Where a number comes from (Sword Coast step 13, the proposal's D9): HC:ReadingParts gives the amounts behind a
-- value as rows { label, value, text, kind }, the last the value itself; a reading's own `parts` for what only its
-- pack knows.
local Env = require("env")

local function setup(env)
  local HC = env.HC
  HC:RegisterPack("Test", { namespace = "t" })
  HC:RegisterCounter({ id = "t:in", version = 1, measures = { "sum", "count" }, title = "Money in",
    dimensions = { { name = "source", cap = 16 } }, aggregations = { {}, { "source" } } })
  HC:RegisterCounter({ id = "t:out", version = 1, measures = { "sum", "count" }, title = "Money out",
    dimensions = { { name = "source", cap = 16 } }, aggregations = { {}, { "source" } } })
  HC:RegisterCounter({ id = "t:owned", version = 1, kind = "stock", measures = { "last" } })
  Env.trackAll(env, "t:all", { "t:in", "t:out", "t:owned", "hc:time.active" }, "off")
  local ALL = { "run", "session" }
  HC:RegisterReading("t:in", { title = "In", rateTitle = "In/h", tracker = "t:all", counter = "t:in", scopes = ALL,
    param = { dim = "source", multi = true } })
  HC:RegisterReading("t:net", { title = "Net", rateTitle = "Net/h", tracker = "t:all", counter = "t:in", minus = "t:out",
    scopes = ALL })
  HC:RegisterReading("t:owned", { title = "Owned", tracker = "t:all", counter = "t:owned", scopes = { "now" } })
  HC:RegisterReading("t:half", { title = "Half of net", tracker = "t:all", inputs = { "t:net" }, scopes = ALL,
    compute = function(get) local n = get("t:net"); return n and n / 2 end })
end

local function boot()
  local env = Env.new()
  env:load()
  setup(env)
  env:fire("ADDON_LOADED", "HardCounters")
  env.sv.HardCountersDB = _G.HardCountersDB
  env:fire("PLAYER_ENTERING_WORLD", true, false)
  return env
end

local function kinds(rows)
  local out = {}
  for i, r in ipairs(rows) do out[i] = r.kind end
  return out
end

describe("where a number comes from", function()
  it("splits A less B, and a rate into its amount and its active time", function()
    local env = boot()
    local HC = env.HC
    assert.is_true(HC:Supports("readingParts"))
    env:advance(600)
    HC:Emit("t:in", 500, "loot")
    HC:Emit("t:out", 200, "repair")
    local rows = HC:ReadingParts("t:net", "session")
    assert.are.same({ "part", "less", "total" }, kinds(rows))
    assert.are.equal("Money in", rows[1].label)
    assert.are.equal(500, rows[1].value)
    assert.are.equal("Money out", rows[2].label)
    assert.are.equal(200, rows[2].value)
    assert.are.equal(300, rows[3].value)
    assert.are.equal(select(2, HC:Reading("t:net", "session")), rows[3].text)
    -- per hour: the same two, then what it is over, then the rate
    rows = HC:ReadingParts("t:net", "session", { calc = "perHour" })
    assert.are.same({ "part", "less", "over", "total" }, kinds(rows))
    assert.are.equal("Active time", rows[3].label)
    assert.is_true(rows[3].value >= 600)
    assert.truthy(rows[4].text:find("/h", 1, true))
    -- a plain total has nothing behind it but itself; a plain rate has its amount and its time
    assert.is_nil(HC:ReadingParts("t:in", "session"))
    rows = HC:ReadingParts("t:in", "session", { calc = "perHour" })
    assert.are.same({ "part", "over", "total" }, kinds(rows))
    assert.are.equal("In all", rows[1].label)
    assert.are.equal(500, rows[1].value)
    -- no value, no table
    assert.is_nil(HC:ReadingParts("t:net", "today"))
    assert.is_nil(HC:ReadingParts("t:nothing", "session"))
    assert.are.same({}, env.errors)
  end)

  it("lists a set's members, the five largest and the rest as one row", function()
    local env = boot()
    local HC = env.HC
    local set = { "a", "b", "c", "d", "e", "f", "g", "h" }
    for i = 1, 7 do HC:Emit("t:in", 100 * (9 - i), set[i]) end
    local rows = HC:ReadingParts("t:in", "session", { arg = set })
    -- h counted nothing: left out; five rows, then "2 more" (f and g), then the total
    assert.are.equal(7, #rows)
    assert.are.equal(800, rows[1].value)
    assert.are.equal(400, rows[5].value)
    assert.are.equal("2 more", rows[6].label)
    assert.are.equal(500, rows[6].value)
    assert.are.equal("total", rows[7].kind)
    assert.are.equal(3500, rows[7].value)
    -- a set with one member counted is just its number
    assert.is_nil(HC:ReadingParts("t:in", "session", { arg = { "a", "h" } }))
    -- one row more than five keeps its own row: no "1 more"
    rows = HC:ReadingParts("t:in", "session", { arg = { "a", "b", "c", "d", "e", "f" } })
    assert.are.equal(7, #rows)
    assert.are.equal(300, rows[6].value)
  end)

  it("lists a fixed list's members for the whole total, only while they add up to it (0.7.3)", function()
    local env = boot()
    local HC = env.HC
    HC:RegisterReading("t:fixed", { title = "Fixed", tracker = "t:all", counter = "t:in", scopes = { "run", "session" },
      param = { dim = "source", multi = true, members = { "loot", "quest" } } })
    HC:Emit("t:in", 500, "loot")
    HC:Emit("t:in", 200, "quest")
    local rows = HC:ReadingParts("t:fixed", "session")
    assert.are.same({ "part", "part", "total" }, kinds(rows))
    assert.are.equal(500, rows[1].value)
    assert.are.equal(200, rows[2].value)
    assert.are.equal(700, rows[3].value)
    -- per hour: the members, then the time they are over
    env:advance(600)
    assert.are.same({ "part", "part", "over", "total" }, kinds(HC:ReadingParts("t:fixed", "session", { calc = "perHour" })))
    -- a write under a member the list doesn't name: the rows would not add up, so there are none
    HC:Emit("t:in", 50, "mail")
    assert.is_nil(HC:ReadingParts("t:fixed", "session"))
    assert.are.same({}, env.errors)
  end)

  it("lists a computed reading's inputs with their values, not its formula", function()
    local env = boot()
    local HC = env.HC
    HC:Emit("t:in", 800, "loot")
    HC:Emit("t:out", 200, "repair")
    local rows = HC:ReadingParts("t:half", "session")
    assert.are.same({ "part", "total" }, kinds(rows))
    assert.are.equal("Net", rows[1].label)
    assert.are.equal(600, rows[1].value)
    assert.are.equal(300, rows[2].value)
  end)

  it("takes a pack's own parts, and leaves out what it can't read", function()
    local env = boot()
    local HC = env.HC
    local secret = env:secretValue()
    HC:RegisterReading("t:str", { title = "Strength", scopes = { "now" }, compute = function() return 125 end,
      parts = function(_, scope)
        assert.are.equal("now", scope)
        return { { label = "Base", value = 100, kind = "base" }, { label = "Gear and buffs", value = 25 },
          { label = "Hidden", value = secret }, { label = "Said", text = "in words" }, { value = 3 },
          { label = "No total", value = 1, kind = "total" } }
      end })
    local rows = HC:ReadingParts("t:str", "now")
    assert.are.same({ "base", "part", "part", "part", "total" }, kinds(rows))
    assert.are.equal("Gear and buffs", rows[2].label)
    assert.are.equal("in words", rows[3].text)
    assert.are.equal("No total", rows[4].label)           -- (a pack's "total" is a part: the last row is the value's)
    assert.are.equal(125, rows[5].value)
    -- a pack's function that fails gives no table and counts an error
    HC:RegisterReading("t:bad", { title = "Bad", scopes = { "now" }, compute = function() return 1 end,
      parts = function() error("boom") end })
    assert.is_nil(HC:ReadingParts("t:bad", "now"))
    assert.has_error(function()
      HC:RegisterReading("t:worse", { title = "Worse", scopes = { "now" }, compute = function() return 1 end, parts = "no" })
    end)
  end)

  it("names each character's amount in the account's 'now'", function()
    local env = boot()
    local HC, ns = env.HC, env.ns
    HC:Observe("t:owned", 300)
    ns.SV.counterTotals["Player-1-00000002"] = { ["t:owned"] = { l = 7000 } }
    ns.SV.chars["Player-1-00000002"] = { name = "Second" }
    local rows = HC:ReadingParts("t:owned", "now", { who = "account" })
    assert.are.same({ "part", "part", "total" }, kinds(rows))
    assert.are.equal("Second", rows[1].label)
    assert.are.equal(7000, rows[1].value)
    assert.are.equal(300, rows[2].value)
    assert.are.equal(7300, rows[3].value)
    -- this character alone: nothing behind it
    assert.is_nil(HC:ReadingParts("t:owned", "now"))
  end)
end)
