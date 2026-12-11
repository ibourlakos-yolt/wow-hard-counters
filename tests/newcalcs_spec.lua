-- Three new combinations (HC-96, ontology §10 O3; DESIGN §20): the calc `change` for a stock, `trend` on a gauge as a
-- pace dial, and the calc `toTarget` (Basics' "Time to level" is XP gained with it, behind the old id).
local Env = require("env")

local function boot()
  Env.BASICS = true
  local env = Env.new()
  local game = { money = 100000, xp = 100, xpMax = 1000, level = 20 }
  env.game = game
  _G.GetMoney = function() return game.money end
  _G.UnitXP = function() return game.xp end
  _G.UnitXPMax = function() return game.xpMax end
  _G.UnitLevel = function() return game.level end
  _G.GetXPExhaustion = function() return 0 end
  env:boot()
  Env.BASICS = nil
  local ns = env.ns
  ns.AddSlash = function() end
  ns.AddOptions = function() end
  for _, f in ipairs({ "UI/Widgets.lua", "UI/BoardModel.lua" }) do
    assert(loadfile(Env.ROOT .. "/" .. f))("HardCounters", ns)
  end
  env.M = ns.BoardModel
  return env
end

local function money(env, d)
  env.game.money = env.game.money + d
  env:fire("PLAYER_MONEY")
end

describe("the calc change (HC-96, R1)", function()
  it("is a stock's level now less its level when the scope began, signed", function()
    local env = boot()
    local HC = env.HC
    assert.are.same({ "total", "change", "toTarget" }, HC:GetReading("hc:owned").calcs)
    money(env, 2500)
    money(env, -500)
    env:advance(60)
    local v, text, settled, state = HC:Reading("hc:owned", "session", { calc = "change" })
    assert.are.equal(2000, v)
    assert.are.equal("+20s 0c", text)
    assert.is_true(settled)
    assert.is_nil(state)
    assert.are.equal(102000, (HC:Reading("hc:owned", "session")))      -- its total over a window is the level
    money(env, -5000)
    assert.are.equal("-30s 0c", select(2, HC:Reading("hc:owned", "session", { calc = "change" })))
    assert.are.equal("Gold owned change", env.ns.ReadingTitle(env.ns.readings["hc:owned"], nil, "change"))
  end)

  it("reads a calendar period from its first level (storage keeps it for every stock)", function()
    local env = boot()
    local HC = env.HC
    assert.is_true(env.ns.counters["hc:money.owned"].measures.first)
    assert.are.equal("needs history", select(4, HC:Reading("hc:owned", "today", { calc = "change" })))
    HC:SetTrackerHistory("hc:goldph", "daily")
    money(env, 1000)
    money(env, 3000)
    env:advance(60)
    assert.are.equal(3000, (HC:Reading("hc:owned", "today", { calc = "change" })))
  end)

  it("is refused where it means nothing: now, a flow, the account", function()
    local env = boot()
    local HC, ns = env.HC, env.ns
    assert.are.equal("calc", select(4, HC:Reading("hc:owned", "now", { calc = "change" })))
    assert.are.equal("calc", select(4, HC:Reading("hc:gold", "session", { calc = "change" })))   -- a total is a change
    local v, _, _, st = HC:Reading("hc:owned", "session", { calc = "change", who = "account" })
    assert.is_nil(v)
    assert.is_nil(st)
    local ok, why, rule = ns.Fits({ reading = ns.readings["hc:owned"], scope = "now", calc = "change" }, "calc")
    assert.is_false(ok)
    assert.are.equal("needs a period", ns.RuleText(rule, {}, why))
    local q = { reading = ns.readings["hc:owned"], scope = "today", calc = "change", who = "account" }
    ok, why, rule = ns.Fits(q, "calc")
    assert.is_false(ok)
    assert.are.equal("no change for the account", ns.RuleText(rule, q, why))
    -- an account's level over a window is whoever plays: refused for the total too now that Gold owned has windows
    q = { reading = ns.readings["hc:owned"], scope = "session", who = "account" }
    ok, why, rule = ns.Fits(q, "scope")
    assert.is_false(ok)
    assert.are.equal("not for the account here", ns.RuleText(rule, q, why))
  end)

  it("is a choice in the tile's Show as, a new tile starts off the board's timer, and no stock joins the run list", function()
    local env = boot()
    local M, ns = env.M, env.ns
    local b = M.Create(nil, { name = "B" })
    local owned = M.AddReading(b, "hc:owned")
    assert.are.equal("today", owned.scope)                 -- as before HC-96: a paused timer would hold the level
    local function calcs(t) local o = {} for _, c in ipairs(M.CalcChoices(t)) do o[#o + 1] = c.calc .. (c.ok and "" or "-") end return o end
    assert.are.same({ "total", "change", "toTarget-" }, calcs(owned))
    owned.scope = "now"
    assert.are.same({ "total", "change-", "toTarget-" }, calcs(owned))
    owned.scope = "session"
    assert.is_true(M.SetCalc(owned, "change"))
    money(env, 700)
    assert.are.equal("+7s 0c", select(2, M.TileValue(owned, b)))
    assert.is_false(M.SetDisplay(owned, "odometer"))      -- a level doesn't roll
    for _, id in ipairs(ns.readingOrder) do assert.are_not.equal("hc:owned", id) end
    local lines = M.Explain(owned, b, {})
    local found
    for _, l in ipairs(lines) do if l.label == "The number" then found = l.text end end
    assert.are.equal("10g 7s 0c now: +7s 0c since the period began", found)
  end)
end)

--- an hour at `a` copper a minute, then `m` minutes at `b` (as trend_spec's pace)
local function pace(env, a, m, b)
  for _ = 1, 60 do env:advance(60); env.HC:Emit("hc:money.in", a, "none", 1429) end
  for _ = 1, m do env:advance(60); env.HC:Emit("hc:money.in", b, "none", 1429) end
end

describe("trend on a gauge: the pace dial (HC-96, R9, R10)", function()
  it("takes no target, centres on on pace and points the needle by the trend", function()
    local env = boot()
    local M, ns = env.M, env.ns
    local b = M.Create(nil, { name = "B" })
    local t = M.AddReading(b, "hc:gold", { calc = "trend" })
    t.scope = "session"
    assert.is_false(M.NeedsTarget(t, "gauge"))
    assert.is_true(M.NeedsTarget(t, "bar"))
    assert.is_true(M.SetDisplay(t, "gauge"))
    assert.are.equal("trend", M.TileCalc(t))              -- the gauge keeps it (the bar would move it to per hour)
    assert.are.equal("gauge", M.Footprint(t))             -- a dial with no target: not a line number
    assert.is_nil(M.PaceDial(t, b))                       -- nothing settled yet
    -- the engine's rules say the same: a gauge of trend needs no target, of per hour it does
    local q = { reading = ns.readings["hc:gold"], display = "gauge", target = false, calc = "trend" }
    assert.is_true(ns.Fits(q))
    q.calc = "perHour"
    local ok, why = ns.Fits(q)
    assert.is_false(ok)
    assert.are.equal("target", why)
    pace(env, 100, 15, 300)                               -- three times the pace lately
    local pos, st = M.PaceDial(t, b)
    assert.are.equal("up", st)
    assert.is_true(pos > 0.9)
    assert.are.same({ 7, 13 }, { M.PaceDots(pos, 13) })
    assert.are.same({ 7, 7 }, { M.PaceDots(0, 13) })
    assert.are.same({ 1, 7 }, { M.PaceDots(-1, 13) })
    assert.are.same({ 4, 7 }, { M.PaceDots(-0.5, 13) })
    assert.is_nil(M.Progress(t, b))                       -- nothing fills toward a target
    -- per hour on the same gauge needs a target again: without one it is a line number
    assert.is_true(M.SetCalc(t, "perHour"))
    assert.are.equal("row", M.Footprint(t))
    assert.is_nil(M.PaceDial(t, b))
  end)

  it("is centred and neutral inside the ±10% band, and to the left when slower", function()
    local env = boot()
    local M = env.M
    local b = M.Create(nil, { name = "B" })
    local t = M.AddReading(b, "hc:gold", { calc = "trend", display = "gauge" })
    t.scope = "session"
    for _ = 1, 240 do env:advance(15); env.HC:Emit("hc:money.in", 25, "none", 1429) end
    assert.are.same({ 0, "flat" }, { M.PaceDial(t, b) })
    pace(env, 300, 15, 0)                                 -- then nothing for a quarter of an hour
    local pos, st = M.PaceDial(t, b)
    assert.are.equal("down", st)
    assert.is_true(pos < 0)
  end)

  it("lights the dots from the centre in the trend's colour on a shown board", function()
    local UI = require("ui_boot")
    UI.with(function(ctx)
      local HC, ns, env = ctx.HC, ctx.hc, ctx.env
      local M, B = ns.BoardModel, ns.Boards
      local b = M.Create(nil, { name = "Pace", shown = true })
      local t = M.AddReading(b, "hc:gold", { calc = "trend", display = "gauge" })
      t.scope = "session"
      B.Refresh(b.id, true)
      local f = B.Frame(b.id)
      local w
      for _, rf in ipairs(f.rowFrames) do if rf.row and rf.row.kind == "gauge" then w = rf end end
      assert.truthy(w)
      local colour = {}
      for k, dot in ipairs(w.dots) do dot.SetColorTexture = function(_, r, g, bl, a) colour[k] = { r, g, bl, a } end end
      for _ = 1, 30 do env:advance(60); HC:Emit("hc:money.in", 100, "none", 1429) end
      for _ = 1, 10 do env:advance(60); HC:Emit("hc:money.in", 300, "none", 1429) end
      B.Refresh(b.id, true)
      local n = #w.dots
      local centre = (n + 1) / 2
      assert.are.same({ 0.38, 1, 0.38, 0.9 }, colour[centre])     -- faster: green from the centre
      assert.are.same({ 1, 1, 1, 0.12 }, colour[1])                -- the slow side stays dark
      assert.truthy(w.value:GetText():match(" faster$"))
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)

--- XP at `perMin` a minute for `m` minutes (one event a minute)
local function xp(env, perMin, m)
  for _ = 1, m do
    env:advance(60)
    env.game.xp = env.game.xp + perMin
    env:fire("PLAYER_XP_UPDATE", "player")
  end
end

describe("the calc toTarget (HC-96, R16): Time to level is XP gained shown as it", function()
  it("counts down to the natural target through `toward`, at the period's pace or the pace now", function()
    local env = boot()
    local HC, ns = env.HC, env.ns
    assert.is_true(HC:Supports("toTarget"))
    local calcs = HC:GetReading("hc:xpgained").calcs
    assert.are.same({ "total", "perHour", "recent", "trend", "toTarget", "toTargetRecent" }, calcs)
    xp(env, 5, 60)                                         -- 300 XP in an hour: 600 to go at 300/h
    local v, text, settled = HC:Reading("hc:xpgained", "session", { calc = "toTarget" })
    assert.are.equal(7200, v)
    assert.are.equal("2:00:00", text)
    assert.is_true(settled)
    assert.are.equal("Time to level", ns.ReadingTitle(ns.readings["hc:xpgained"], nil, "toTarget"))
    assert.are.equal("Time to level (current pace)", ns.ReadingTitle(ns.readings["hc:xpgained"], nil, "toTargetRecent"))
    -- the old id is the same reading: its calcs are still total and recent, and nothing else
    assert.are.equal(7200, (HC:Reading("hc:ttl", "session")))
    assert.are.same({ "total", "recent" }, HC:GetReading("hc:ttl").calcs)
    assert.are.equal("total", HC:GetReading("hc:ttl").calc)
    assert.are.equal("Time to level", HC:GetReading("hc:ttl").title)
    assert.is_near((HC:Reading("hc:xpgained", "session", { calc = "toTargetRecent" })),
      (HC:Reading("hc:ttl", "session", { calc = "recent" })), 1e-6)
    assert.are.equal("calc", select(4, HC:Reading("hc:ttl", "session", { calc = "trend" })))
    for _, r in ipairs(HC:Readings()) do assert.are_not.equal("hc:ttl", r.id) end   -- hidden from the catalog
  end)

  it("is no value while the pace settles, marked settling; none at no pace; reached at or past the target", function()
    local env = boot()
    local HC = env.HC
    env:advance(5)
    env.game.xp = env.game.xp + 50
    env:fire("PLAYER_XP_UPDATE", "player")
    local v, _, settled, state, _, q = HC:Reading("hc:xpgained", "session", { calc = "toTarget", quality = true })
    assert.is_nil(v)
    assert.is_false(settled)
    assert.is_nil(state)
    assert.is_true(q.settling)
    -- a target the tile sets itself, in the reading's own units: 100 XP, already passed
    xp(env, 5, 60)
    local r, text = HC:Reading("hc:xpgained", "session", { calc = "toTarget", target = 100 })
    assert.are.equal(0, r)
    assert.are.equal("reached", text)
    -- 300 to go at 350 XP over 3,605 active seconds
    assert.is_near(300 / 350 * 3605, (HC:Reading("hc:xpgained", "session", { calc = "toTarget", target = 650 })), 1)
  end)

  it("needs a target where the reading has none, and the account has no natural one", function()
    local env = boot()
    local HC, ns = env.HC, env.ns
    for _ = 1, 60 do env:advance(60); HC:Emit("hc:money.in", 100, "none", 1429) end   -- 6,000 copper an hour
    local v, _, _, state = HC:Reading("hc:gold", "session", { calc = "toTarget" })
    assert.is_nil(v)
    assert.is_nil(state)
    local q = { reading = ns.readings["hc:gold"], scope = "session", calc = "toTarget" }
    local ok, why, rule = ns.Fits(q, "calc")
    assert.is_false(ok)
    assert.are.equal("target", why)
    assert.are.equal("needs a target", ns.RuleText(rule, q, why))
    assert.are.equal(3600, (HC:Reading("hc:gold", "session", { calc = "toTarget", target = 12000 })))
    q = { reading = ns.readings["hc:xpgained"], scope = "session", calc = "toTarget", who = "account" }
    assert.is_false((ns.Fits(q, "calc")))
    q.target = true
    assert.is_true((ns.Fits(q, "calc")))
  end)

  it("counts a level such as your gold down by its change over the period", function()
    local env = boot()
    local HC = env.HC
    for _ = 1, 60 do env:advance(60); money(env, 1000) end                -- 100,000 to 160,000 in an hour
    local v = HC:Reading("hc:owned", "session", { calc = "toTarget", target = 200000 })
    assert.is_near(2400, v, 1)                                            -- 40,000 to go at 60,000/h
    assert.are.equal(0, (HC:Reading("hc:owned", "session", { calc = "toTarget", target = 150000 })))
    money(env, -100000)                                                    -- down over the period: no time
    assert.is_nil((HC:Reading("hc:owned", "session", { calc = "toTarget", target = 200000 })))
    assert.are.equal("calc", select(4, HC:Reading("hc:owned", "now", { calc = "toTarget", target = 200000 })))
  end)

  it("is a tile's Show as with its own target, explained; saved Time to level tiles become XP gained", function()
    local env = boot()
    local M = env.M
    local b = M.Create(nil, { name = "B" })
    local t = M.AddReading(b, "hc:gold")
    t.scope = "session"
    local function ok(c) for _, x in ipairs(M.CalcChoices(t)) do if x.calc == c then return x.ok end end end
    assert.is_false(ok("toTarget"))
    assert.is_true(M.SetTarget(t, "1.2"))                                 -- 1g 20s
    assert.is_true(ok("toTarget"))
    assert.is_true(M.SetCalc(t, "toTarget"))
    assert.is_nil(M.DISPLAYS.bar.calcs.toTarget)                         -- a time to target is a number only
    for _ = 1, 60 do env:advance(60); env.HC:Emit("hc:money.in", 100, "none", 1429) end
    assert.are.equal("1:00:00", select(2, M.TileValue(t, b)))
    local found
    for _, l in ipairs(M.Explain(t, b, {})) do if l.label == "The number" then found = l.text end end
    assert.truthy(found and found:find("to go at", 1, true))
    assert.is_nil(M.Progress(t, b))
    -- a tile saved on the old id folds into XP gained: its total is the time to level, its recent the pace now's
    local old = { kind = "reading", reading = "hc:ttl", scope = "session" }
    assert.is_true(M.FoldAlias(old))
    assert.are.same({ "hc:xpgained", "toTarget" }, { old.reading, old.calc })
    old = { kind = "reading", reading = "hc:ttl", scope = "session", calc = "recent" }
    assert.is_true(M.FoldAlias(old))
    assert.are.same({ "hc:xpgained", "toTargetRecent" }, { old.reading, old.calc })
  end)
end)
