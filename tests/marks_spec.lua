-- Marks (HC-101, P1 "store in shadow"): lines on one timeline per character, segments between them that hold only
-- what changed, the shadow check against runs, retention, notices, and errors and oddities logged in the saved data.
local Env = require("env")

local function setup(HC)
  HC:RegisterPack("Test", { namespace = "t" })
  HC:RegisterCounter({ id = "t:gold", version = 1, measures = { "sum", "count", "max" },
    dimensions = { { name = "source", cap = 8 } }, aggregations = { {}, { "source" } }, runBreakdowns = { "source" },
    runLive = { max = true } })
  HC:RegisterCounter({ id = "t:owned", version = 1, kind = "stock", measures = { "last" } })
  HC:RegisterTracker("t:on", { title = "On", counters = { "t:gold", "t:owned", "hc:time.active" }, default = "on" })
  HC:RegisterTracker("t:extra", { title = "Extra", counters = {}, default = "off" })
end

local function start(env, login, before)
  env:load()
  setup(env.HC)
  if before then before(env) end
  env:fire("ADDON_LOADED", "HardCounters")
  env.sv.HardCountersDB = _G.HardCountersDB
  env:fire("PLAYER_ENTERING_WORLD", login, not login)
  return env
end

local function boot(opts) return start(Env.new(opts), true) end

--- Save, then load again on the same data: a /reload, or (login = true) a logout and a login.
local function again(env, login, offline, before)
  env:fire("PLAYER_LOGOUT")
  local sv = { HardCountersDB = Env.svCopy(env.sv.HardCountersDB) }
  local r = Env.new({ t = env.t + (offline or 0), guid = env.guid, sv = sv, settings = Env.svCopy(env.ns.settings) })
  r.zone, r.group, r.packAddons = env.zone, env.group, env.packAddons
  return start(r, login, before)
end

local function S(env) return env.sv.HardCountersDB.marks end
local function lines(env) return env.ns.Marks.List() end
local function kinds(env)
  local out = {}
  for _, m in ipairs(lines(env)) do out[#out + 1] = m.k end
  return out
end
local function last(env) local l = lines(env); return l[#l] end
local function noErrors(env)
  assert.are.same({}, env.errors)
  assert.is_nil(S(env).errors.n)
end

describe("marks", function()
  it("draw a login line with its context, then fight lines; a segment holds only what changed", function()
    local env = boot()
    env.level, env.money, env.group = 12, 5000, 0
    env.HC:Emit("t:gold", 5, "loot")
    env:fire("PLAYER_REGEN_DISABLED")
    env.HC:Emit("t:gold", 3, "loot")
    env.HC:Emit("t:gold", 4, "vendor")
    env:fire("PLAYER_REGEN_ENABLED")
    assert.are.same({ "login", "fight", "fightend" }, kinds(env))
    local l = lines(env)
    assert.are.same({ sum = 5, count = 1, by = { source = { loot = 5 } } }, l[2].d["t:gold"])
    assert.are.same({ sum = 7, count = 2, by = { source = { loot = 3, vendor = 4 } } }, l[3].d["t:gold"])
    assert.are.equal(4, l[3].b["t:gold"].v)                         -- the best single value in that segment
    assert.are.same({ z = 1429, l = 12, g = 5000, n = 0 }, l[3].c)
    assert.is_nil(l[1].d)                                          -- nothing changed before the login line
    noErrors(env)
  end)

  it("keep active seconds exact across lines without flushing anything early", function()
    local env = boot()
    env:advance(30)
    env:fire("PLAYER_REGEN_DISABLED")
    env:advance(45)
    env:fire("PLAYER_REGEN_ENABLED")
    env:advance(100)                                               -- a flush happens in here
    env:fire("PLAYER_REGEN_DISABLED")
    local l = lines(env)
    local function secs(m) return m.d and m.d["hc:time.active"] and m.d["hc:time.active"].sum or 0 end
    assert.are.equal(30, secs(l[2]))
    assert.are.equal(45, secs(l[3]))
    assert.are.equal(100, secs(l[4]))
    assert.are.equal(175, l[4].a)
    noErrors(env)
  end)

  it("treat a /reload as no line at all, and a logout and login as two", function()
    local env = boot()
    env.HC:Emit("t:gold", 2, "loot")
    local r = again(env, false)
    assert.are.same({ "login" }, kinds(r))
    r.HC:Emit("t:gold", 3, "loot")
    r:fire("PLAYER_REGEN_DISABLED")
    assert.are.equal(5, last(r).d["t:gold"].sum)                     -- before and after the /reload, one segment
    local l2 = again(r, true, 3600)
    assert.are.same({ "login", "fight", "logout", "login" }, kinds(l2))
    assert.is_nil(S(l2).odd["login without a logout line"])
    noErrors(l2)
  end)

  it("sum to a run's totals with its pauses left out (the shadow check)", function()
    local env = boot()
    local HC = env.HC
    env.HC:Emit("t:gold", 100, "loot")                             -- before the run
    local id = HC:StartRun("test")
    env:advance(20)
    HC:Emit("t:gold", 5, "loot")
    env:fire("PLAYER_REGEN_DISABLED")
    HC:Emit("t:gold", 6, "vendor")
    env:advance(15)
    env:fire("PLAYER_REGEN_ENABLED")
    HC:PauseRun()
    HC:Emit("t:gold", 50, "loot")                                  -- paused: not the run's
    env:advance(30)
    HC:ResumeRun()
    HC:Emit("t:gold", 7, "loot")
    env:advance(10)
    HC:Observe("t:owned", 900)
    HC:StopRun()
    local K = S(env).checks
    assert.are.equal(1, K.ok)
    assert.is_nil(K.bad)
    local rec = HC:GetRunRecord(id)
    assert.are.equal(18, rec.deltas["t:gold"].sum)
    noErrors(env)
  end)

  it("log a run whose totals and segments disagree, and skip a board's saved run", function()
    local env = boot()
    local HC = env.HC
    local id = HC:StartRun()
    HC:Emit("t:gold", 5, "loot")
    HC:StopRun()
    local rec = env.sv.HardCountersDB.runs.list[1]
    rec.deltas["t:gold"].sum = 999
    env.ns.Marks.CheckRun(id)
    local K = S(env).checks
    assert.are.equal(1, K.ok)
    assert.are.equal(1, K.bad)
    assert.are.same({ "t:gold", 999, 5, "sum" }, { K.last[1].id, K.last[1].run_v, K.last[1].marks_v, K.last[1].what })
    local warned = false
    for _, w in ipairs(env.ns.RecentWarnings()) do if w.origin == "Marks" then warned = true end end
    assert.is_true(warned)
    env.ns.SaveWindowRecord({ start = env.t - 60, stop = env.t, elapsed = 60, active = 60, deltas = {} }, "Board",
      { src = "board", board = "Board", boardId = 1 })
    assert.are.equal(1, K.skip["a board's saved run"])
    HC:StartRun()
    env.sv.HardCountersDB.marks.chars[env.guid].run = nil          -- as if it was open before this build came
    HC:StopRun()
    assert.are.equal(1, K.skip["started before its lines"])
  end)

  it("fold expired fight lines into the next line kept, keeping every sum and the latest fight", function()
    local env = boot()
    local HC = env.HC
    for i = 1, 3 do
      env:fire("PLAYER_REGEN_DISABLED")
      HC:Emit("t:gold", i, "loot")
      env:fire("PLAYER_REGEN_ENABLED")
      HC:Emit("t:gold", 10, "vendor")
      env:advance(60)
    end
    env.ns.Marks.Mark("line", "after the fights")
    local before = env.ns.Marks.Sum(lines(env), 1, #lines(env))["t:gold"].sum
    assert.are.equal(36, before)
    env:advance(2 * 86400)
    local M = env.ns.Marks
    local C = env.sv.HardCountersDB.marks.chars[env.guid]
    M.Prune(C, env.t)
    local ks = kinds(env)
    local fights = 0
    for _, k in ipairs(ks) do if k == "fight" or k == "fightend" then fights = fights + 1 end end
    assert.are.equal(2, fights)                                    -- the latest fight and its end
    assert.are.equal(1, ks[1] == "login" and 1 or 0)
    local all = 0
    for _, m in ipairs(lines(env)) do all = all + (m.d and m.d["t:gold"] and m.d["t:gold"].sum or 0) end
    assert.are.equal(36, all)
    assert.is_true(S(env).stats.folded >= 4)
    noErrors(env)
  end)

  it("drop day lines and notices after their month, and draw a day line at the day's end", function()
    local env = boot({ t = 1794657600 })                          -- 2026-11-14 12:00 UTC
    env:advance(86400)
    local n = 0
    for _, k in ipairs(kinds(env)) do if k == "day" then n = n + 1 end end
    assert.are.equal(1, n)
    env:advance(40 * 86400)
    local C = env.sv.HardCountersDB.marks.chars[env.guid]
    env.ns.Marks.Prune(C, env.t)
    -- (P2) the session's login line is pinned while the session lasts; every other line is within its month
    for _, m in ipairs(lines(env)) do
      if m.k ~= "login" then assert.is_true(env.t - m.t <= 31 * 86400) end
    end
    noErrors(env)
    -- a month-old day line before any live span's first line goes with its segment
    local old = boot({ t = 1794657600 })
    old:advance(86400)
    local OC = old.sv.HardCountersDB.marks.chars[old.guid]
    table.insert(OC.list, 1, { i = 0, t = old.t - 60 * 86400, k = "day", d = { ["t:gold"] = { sum = 5 } } })
    old.ns.Marks.Prune(OC, old.t)
    assert.are_not.equal(0, (lines(old)[1].i))
    assert.is_true(S(old).stats.dropped >= 1)
  end)

  it("note a new build, a pack that comes, and a tracker switched on", function()
    local env = Env.new()
    env.packAddons = { { name = "HardCounters_Farmer", loaded = true, version = "0.5.0-beta6" } }
    start(env, true)                                               -- first look: nothing to compare with
    local r = again(env, false)
    assert.are.same({ "login" }, kinds(r))                          -- nothing changed
    r.packAddons[1].version = "0.5.0-beta7"
    r.packAddons[2] = { name = "HardCounters_Traveler", loaded = true, version = "0.1.0" }
    local r2 = again(r, false)
    local seen, build = {}, nil
    for _, m in ipairs(lines(r2)) do
      if m.k == "build" or m.k == "pack" then seen[#seen + 1] = m.k .. ":" .. m.x.a end
      if m.k == "build" then build = m.x end
    end
    assert.are.same({ "build:HardCounters_Farmer", "pack:HardCounters_Traveler" }, seen)
    assert.are.same({ a = "HardCounters_Farmer", f = "0.5.0-beta6", v = "0.5.0-beta7" }, build)
    r2.HC:SetTrackerOn("t:extra", true)
    assert.are.equal("tracker", last(r2).k)
    assert.are.same({ id = "t:extra", on = true }, last(r2).x)
    noErrors(r2)
  end)

  -- play 2026-12-14: Against a target, off by choice, went dormant (so reads on) and left a "tracker on" line
  it("leave no tracker notice for a dormant tracker, whether the player had it off or on", function()
    local sleep = function(e) e.ns.DORMANT["t:extra"] = true end
    local env = boot()                                             -- t:extra off by default
    local r = again(env, true, 0, sleep)
    assert.is_true(r.HC:IsTrackerOn("t:extra"))                    -- dormant reads on
    for _, m in ipairs(lines(r)) do assert.are_not.equal("tracker", m.k) end
    local on = boot()
    on.HC:SetTrackerOn("t:extra", true)                            -- the player had it on
    local r2 = again(on, true, 0, sleep)
    local ks = kinds(r2)
    assert.are.same({ "tracker", "logout", "login" }, { ks[#ks - 2], ks[#ks - 1], ks[#ks] })  -- only the switch itself
    noErrors(r2)
  end)

  it("draw boss, group, quest and dungeon lines, and note what the plan doesn't know", function()
    local env = boot()
    local M = env.ns.Marks
    env:fire("ENCOUNTER_START", 1094, "a name", 1, 5)
    env:fire("ENCOUNTER_END", 1094, "a name", 1, 5, 1)
    assert.are.same({ id = 1094, r = "kill" }, last(env).x)
    -- Zul'Farrak's pyramid (play 2026-12-14): two encounters open at once and end apart; counted, not odd
    env:fire("ENCOUNTER_START", 598, "one", 1, 5)
    env:fire("ENCOUNTER_START", 599, "two", 1, 5)
    env:fire("ENCOUNTER_END", 598, "one", 1, 5, 1)
    env:fire("ENCOUNTER_END", 599, "two", 1, 5, 1)
    assert.are.same({ id = 599, r = "kill" }, last(env).x)
    assert.are.equal(1, S(env).stats.encounters.overlap)
    for _, C in pairs(S(env).chars) do C.enc = 597 end              -- one saved the old way, before 2026-12-14
    env:fire("ENCOUNTER_END", 597, "three", 1, 5, 1)
    for k in pairs(S(env).odd) do assert.is_nil(k:find("encounter", 1, true)) end
    env:fire("ENCOUNTER_END", 1095, "a name", 1, 5, 0)              -- no start
    assert.are.equal(1, S(env).odd["an encounter end without a start"].n)
    env:fire("ENCOUNTER_END", 1095, "a name", 1, 5, env:secretValue())
    assert.is_nil(last(env).x.r)
    assert.are.equal(1, S(env).odd["secret: ENCOUNTER_END success"].n)

    env.group = 3
    env:fire("GROUP_ROSTER_UPDATE")
    env:fire("GROUP_ROSTER_UPDATE")                                -- same size: no line
    assert.are.same({ f = 0, s = 3 }, last(env).x)
    assert.are.same({ updates = 2, changes = 1 }, S(env).stats.roster)

    env:fire("QUEST_ACCEPTED", 5, 783)
    assert.are.equal("quest", last(env).k)
    assert.are.equal(783, last(env).x)
    assert.are.equal(1, S(env).odd["QUEST_ACCEPTED arguments number/number"].n)
    env:fire("QUEST_TURNED_IN", 783, 100, 50)
    env:fire("QUEST_REMOVED", 783)
    env:callHook("AbandonQuest")                                    -- the quest log's Abandon
    env:fire("QUEST_REMOVED", 900)
    env:advance(2)
    local ks = kinds(env)
    assert.are.same({ "questdone", "questdrop" }, { ks[#ks - 1], ks[#ks] })
    assert.are.equal(900, last(env).x)

    env.zone = 100033
    env:fire("ZONE_CHANGED_NEW_AREA")
    env.zone = 1429
    env:fire("ZONE_CHANGED_NEW_AREA")
    local seen = {}
    for _, m in ipairs(lines(env)) do
      if m.k == "enter" or m.k == "leave" then seen[#seen + 1] = m.k .. ":" .. m.x.z end
    end
    assert.are.same({ "enter:100033", "leave:100033" }, seen)
    env.ns.MarkBoard({ id = 4 }, "pause")
    assert.are.same({ b = 4, a = "pause" }, last(env).x)
    assert.truthy(env.ns.ReportBody().marks.lines > 10)
    assert.are.same({}, env.errors)
    assert.is_nil(S(env).errors.n)
    assert.truthy(M.KINDS.questdrop)
  end)

  it("catch an error in a line and log it in the saved data, never throwing at the player", function()
    local env = boot()
    env.ns.wow.groupSize = function() error("boom") end
    env:fire("GROUP_ROSTER_UPDATE")
    assert.are.same({}, env.errors)
    local E = S(env).errors
    assert.are.equal(1, E.n)
    assert.are.equal("GROUP_ROSTER_UPDATE", E.list[1].w)
    assert.truthy(E.list[1].e:find("boom", 1, true))
    local warned = false
    for _, w in ipairs(env.ns.RecentWarnings()) do if w.origin == "Marks" then warned = true end end
    assert.is_true(warned)
  end)

  it("note an event this client doesn't have, instead of failing to load", function()
    local env = Env.new()
    env:load()
    local ns = env.ns
    local real = ns.On
    ns.On = function(event, ...) if event == "QUEST_REMOVED" then error("unknown event") end return real(event, ...) end
    -- the module registers at load: load it again with the failing ns.On
    local F = require("files")
    for _, path in ipairs(Env.engineFiles()) do
      if path:match("Core/Marks%.lua$") then assert(loadfile(path))("HardCounters", ns) end
    end
    ns.On = real
    setup(env.HC)
    env:fire("ADDON_LOADED", "HardCounters")
    env.sv.HardCountersDB = _G.HardCountersDB
    env:fire("PLAYER_ENTERING_WORLD", true, false)
    assert.truthy(S(env).odd["no such event: QUEST_REMOVED"])
    assert.truthy(F)
  end)

  it("take the gold the counter total last saw when the game reads 0 (at a logout on Forever), and note it", function()
    local env = boot()
    env.money = 217494
    env.ns.totals["hc:money.owned"] = { l = 217494 }
    env.ns.Marks.Mark("line")
    assert.are.equal(217494, last(env).c.g)
    assert.is_nil(S(env).odd["gold reads 0 at logout"])
    env.money = 0                                          -- what GetMoney() returned at PLAYER_LOGOUT in play
    env:fire("PLAYER_LOGOUT")
    assert.are.equal("logout", last(env).k)
    assert.are.equal(217494, last(env).c.g)
    assert.are.equal(1, S(env).odd["gold reads 0 at logout"].n)
    env.ns.totals["hc:money.owned"] = nil                  -- no gold ever seen: 0 stays 0, nothing noted
    env.ns.Marks.Mark("line")
    assert.are.equal(0, last(env).c.g)
    assert.is_nil(S(env).odd["gold reads 0 at line"])
    noErrors(env)
  end)

  it("tell an abandon from a quest removed some other way, and fall back to the turn-in gap where Abandon is missing", function()
    local env = boot()
    env:fire("QUEST_ACCEPTED", 5, 77)
    env:fire("QUEST_REMOVED", 77)                                  -- no turn-in, no Abandon (a failed escort)
    env:advance(2)
    assert.are.equal("quest", last(env).k)
    assert.are.equal(1, S(env).odd["a quest removed with no turn-in or abandon"].n)
    env:advance(5)
    env:callHook("AbandonQuest")
    env:fire("QUEST_REMOVED", 78)
    assert.are.equal("questdrop", last(env).k)
    assert.are.equal(78, last(env).x)
    noErrors(env)

    local old = boot({ noAbandon = true })
    assert.are.equal(1, S(old).odd["no such function: AbandonQuest"].n)
    old:fire("QUEST_REMOVED", 79)
    old:advance(2)
    assert.are.equal("questdrop", last(old).k)
    noErrors(old)

    -- play 2026-12-14: the Forever client has C_QuestLog.AbandonQuest and no global AbandonQuest
    local fv = boot({ questLogAbandon = true })
    assert.is_nil(S(fv).odd["no such function: AbandonQuest"])
    fv:callHook("C_QuestLog.AbandonQuest")
    fv:fire("QUEST_REMOVED", 80)
    assert.are.equal("questdrop", last(fv).k)
    assert.are.equal(80, last(fv).x)
    fv:advance(5)
    fv:fire("QUEST_REMOVED", 81)                                   -- no turn-in, no Abandon
    fv:advance(2)
    assert.are.equal(80, last(fv).x)
    assert.are.equal(1, S(fv).odd["a quest removed with no turn-in or abandon"].n)
    noErrors(fv)
  end)
end)
