-- Bookmarks and the dungeon run (HC-101 P4, 2026-12-16; runs_spec before): a dungeon visit is a span between its door
-- lines, read as the "run" scope and kept as a bookmark as you leave; any span can be kept; saved runs, and the runs
-- still open or parked in a beta's data, become bookmarks at the migration; the settings named after runs move.
local Env = require("env")

local function setup(env)
  local HC = env.HC
  HC:RegisterPack("Test", { namespace = "t" })
  HC:RegisterCounter({ id = "t:gold", version = 1, measures = { "sum", "count", "max" },
    dimensions = { { name = "source", cap = 8 }, { name = "zone", cap = 64 } },
    aggregations = { {}, { "source" }, { "zone" } } })
  HC:RegisterCounter({ id = "t:items", version = 1, measures = { "sum", "count" },
    dimensions = { { name = "item", cap = 4096 }, { name = "quality", cap = 8 } },
    aggregations = { {}, { "item" }, { "quality" } }, best = true })
  HC:RegisterCounter({ id = "t:owned", version = 1, kind = "stock", measures = { "last", "min", "max" } })
  Env.trackAll(env, "t:all", { "t:gold", "t:items", "t:owned" })
end

local function boot(opts, before)
  local env = Env.new(opts)
  env:load()
  setup(env)
  if before then before(env) end
  env:fire("ADDON_LOADED", "HardCounters")
  env.sv.HardCountersDB = _G.HardCountersDB
  env:fire("PLAYER_ENTERING_WORLD", true, false)
  return env
end

--- A /reload (login = false) or a logout and a login (login = true, offline seconds later) on the same data.
local function again(env, login, offline)
  env:fire("PLAYER_LOGOUT")
  local sv = { HardCountersDB = Env.svCopy(env.sv.HardCountersDB) }
  local r = Env.new({ t = env.t + (offline or 0), guid = env.guid, sv = sv, settings = env.settings })
  r.zone, r.outside = env.zone, env.outside
  r:load()
  setup(r)
  r:fire("ADDON_LOADED", "HardCounters")
  r.sv.HardCountersDB = _G.HardCountersDB
  r:fire("PLAYER_ENTERING_WORLD", login and true or false, not login)
  return r
end

describe("the dungeon run", function()
  it("is the span between a dungeon's doors: read live inside, held as the last run after, kept as a bookmark", function()
    local env = boot()
    local HC, ns = env.HC, env.ns
    HC:Emit("t:gold", 999, "loot", 1429)                          -- before the door: not the run's
    HC:Observe("t:owned", 10000)
    local none, why = HC:Span("run")
    assert.is_nil(none)
    assert.are.equal("no run yet", why)
    assert.is_false(HC:IsInRun())
    env:enterDungeon(100036)
    assert.is_true(HC:IsInRun())
    assert.are.equal(HC:ZoneName(100036), ns.Marks.RunName())
    HC:Emit("t:gold", 120, "loot", 100036)
    HC:Emit("t:gold", 80, "vendor", 100036)
    HC:EmitCtx("t:items", 3, { source = "mob" }, 2589, 1)
    HC:EmitCtx("t:items", 1, { source = "chest" }, 4306, 2)
    HC:Emit("t:items", 2, 2589, 1)
    HC:Observe("t:owned", 10200)
    env:advance(600)
    local s = assert(HC:Span("run"))
    assert.are.equal(200, s.totals["t:gold"].sum)
    assert.are.equal(600, s.activeSeconds)
    env:leaveDungeon()
    assert.is_false(HC:IsInRun())
    local list = HC:Bookmarks()
    assert.are.equal(1, #list)
    local rec = list[1]
    assert.are.equal("instance", rec.src)
    assert.are.equal(HC:ZoneName(100036), rec.label)
    assert.are.equal(200, rec.deltas["t:gold"].sum)
    assert.are.equal(2, rec.deltas["t:gold"].count)
    assert.are.same({ loot = 120, vendor = 80 }, rec.deltas["t:gold"].by.source)
    assert.are.equal(6, rec.deltas["t:items"].sum)
    assert.are.same({ [1] = 5, [2] = 1 }, rec.deltas["t:items"].by.quality)
    assert.are.equal(600, rec.activeSeconds)
    assert.are.equal(600, rec.elapsed)
    assert.are.equal(100036, rec.mainZone)
    assert.are.same({ [2589] = 5, [4306] = 1 }, rec.live["t:items"].m)
    assert.are.equal("item", rec.live["t:items"].dim)
    assert.are.equal(3, rec.live["t:items"].max.v)
    assert.are.equal("mob", rec.live["t:items"].max.source)
    assert.truthy(rec.span.from and rec.span.to)
    -- after the door: the last run holds still
    HC:Emit("t:gold", 50, "loot", 1429)
    env:advance(60)
    local last = assert(HC:Span("run"))
    assert.are.equal(200, last.totals["t:gold"].sum)
    assert.are.equal("stopped", ns.Marks.SpanWindow("run").state)
    assert.are.same({}, env.errors)
  end)

  it("keeps nothing of a short visit or with the option off, but its lines stay", function()
    local env = boot()
    local HC, ns = env.HC, env.ns
    env:enterDungeon()
    HC:Emit("t:gold", 70, "loot", 100033)
    env:advance(120)                                              -- two minutes: not worth a bookmark
    env:leaveDungeon()
    assert.are.equal(0, #HC:Bookmarks())
    ns.settings.autoBookmarks = false
    env:enterDungeon()
    env:advance(900)
    env:leaveDungeon()
    assert.are.equal(0, #HC:Bookmarks())
    local doors = 0
    for _, m in ipairs(ns.Marks.List()) do if m.k == "enter" or m.k == "leave" then doors = doors + 1 end end
    assert.are.equal(4, doors)
  end)

  it("is the same run through a /reload and a logout inside, without the time offline", function()
    local env = boot()
    env:enterDungeon(100036)
    env.HC:Emit("t:gold", 500, "loot", 100036)
    env:advance(300)
    local r = again(env, false)                                   -- a /reload inside
    assert.is_true(r.HC:IsInRun())
    r:advance(300)
    local l = again(r, true, 8 * 3600)                            -- logged out inside, back in the next morning
    assert.is_true(l.HC:IsInRun())
    l.HC:Emit("t:gold", 25, "loot", 100036)
    l:advance(300)
    assert.are.equal(525, l.HC:Span("run").totals["t:gold"].sum)
    l:leaveDungeon()
    local list = l.HC:Bookmarks()
    assert.are.equal(1, #list)
    assert.are.equal(525, list[1].deltas["t:gold"].sum)
    assert.are.equal(900, list[1].activeSeconds)
    assert.are.same({}, l.errors)
  end)

  it("keeps one bookmark per dungeon, one straight into another", function()
    local env = boot()
    env:enterDungeon(100033)
    env:advance(400)
    env:enterDungeon(100036)
    assert.are.equal(1, #env.HC:Bookmarks())                      -- the first ended at the second's door
    env:advance(400)
    env:leaveDungeon()
    local list = env.HC:Bookmarks()
    assert.are.equal(2, #list)
    assert.are.equal(env.HC:ZoneName(100036), list[1].label)
    assert.are.equal(env.HC:ZoneName(100033), list[2].label)
  end)
end)

describe("bookmarks", function()
  it("keeps any span: from a line to now draws its end, with its items, best and the notices it crossed", function()
    local env = boot()
    local HC, ns = env.HC, env.ns
    local from = HC:DrawLine("pull 3")
    assert.are.equal("pull 3", ns.Marks.LastDrawn().name)
    HC:EmitCtx("t:items", 4, { source = "mob" }, 2589, 1)
    HC:Emit("t:gold", 30, "loot", 1429)
    ns.Marks.Mark("tracker", { id = "t:all", on = false })
    env:advance(200)
    local id = assert(HC:KeepSpan(from, "now", "Pull three"))
    local rec = HC:GetBookmark(id)
    assert.are.equal("span", rec.src)
    assert.are.equal("Pull three", rec.label)
    assert.are.equal(30, rec.deltas["t:gold"].sum)
    assert.are.equal(4, rec.live["t:items"].m[2589])
    assert.are.equal(4, rec.live["t:items"].max.v)
    assert.are.equal(200, rec.activeSeconds)
    assert.are.equal(1, #rec.notes)
    assert.are.equal("tracker", rec.notes[1].kind)
    local list = ns.Marks.List()
    assert.is_true(list[#list].x.keep)                           -- its end line
    assert.are.equal("pull 3", ns.Marks.LastDrawn().name)        -- not a line drawn by hand
    -- its two lines are pinned while it is kept
    local pin = ns.Marks.Pins(env.sv.HardCountersDB.marks.chars[env.guid])
    local pinned = 0
    for k, m in ipairs(list) do if pin[k] and (m.i == rec.span.from or m.i == rec.span.to) then pinned = pinned + 1 end end
    assert.are.equal(2, pinned)
    assert.are.same({}, env.errors)
  end)

  it("keeps the newest up to the cap; filters, renames, deletes; hands out copies; fires callbacks", function()
    local env = boot({ settings = { maxBookmarks = 3 } })
    local HC = env.HC
    local seen, owner = {}, {}
    for _, e in ipairs({ "HC_BOOKMARK_ADDED", "HC_BOOKMARK_CHANGED", "HC_BOOKMARK_DELETED" }) do
      HC.RegisterCallback(owner, e, function(ev, id) seen[#seen + 1] = ev:sub(13) .. id end)
    end
    for i = 1, 5 do
      local from = HC:DrawLine()
      HC:Emit("t:gold", i, "loot", 1429)
      env:advance(10)
      HC:KeepSpan(from, "now", "b" .. i)
    end
    local list = HC:Bookmarks()
    assert.are.equal(3, #list)
    assert.are.equal("b5", list[1].label)
    assert.are.equal(1, #HC:Bookmarks({ limit = 1 }))
    assert.are.equal(3, #HC:Bookmarks({ character = "current" }))
    assert.are.equal(0, #HC:Bookmarks({ character = "someone-else" }))
    assert.are.equal(3, #HC:Bookmarks({ src = "span" }))
    assert.is_true(HC:RenameBookmark(list[2].id, "renamed"))
    assert.are.equal("renamed", HC:GetBookmark(list[2].id).label)
    list[2].deltas["t:gold"].sum = 1e9                            -- a copy
    assert.are.equal(4, HC:GetBookmark(list[2].id).deltas["t:gold"].sum)
    assert.is_true(HC:DeleteBookmark(list[1].id))
    assert.are.equal(2, #HC:Bookmarks())
    assert.are.same({ "ADDED1", "ADDED2", "ADDED3", "ADDED4", "ADDED5", "CHANGED4", "DELETED5" }, seen)
    assert.are.equal(env.sv.HardCountersDB.bookmarks.list[1], env.ns.BookmarkRows()[1])  -- the tab reads in place
    assert.is_false(HC:Supports("runs"))
    assert.is_true(HC:Supports("bookmarks"))
  end)
end)

describe("the migration of runs (HC-101 P4)", function()
  it("moves a beta's saved runs, and closes the open and parked ones into bookmarks with their ids", function()
    local t0 = 1765000000
    local function acc(gold, secs)
      return { ["t:gold"] = { sum = gold, count = 1, by = { source = { loot = gold } } },
        ["hc:time.active"] = { sum = secs, count = 1, by = { zone = { [100036] = secs } } } }
    end
    local sv = { HardCountersDB = { runs = {
      list = {
        { id = 7, label = "Kept", char = "Player-1", start = t0 + 200, stop = t0 + 900, activeSeconds = 700,
          deltas = { ["t:gold"] = { sum = 5 } } },
        { id = 3, label = "Older", char = "Player-1", start = t0, stop = t0 + 100, activeSeconds = 100,
          deltas = { ["t:gold"] = { sum = 1 } } },
      },
      nextId = 9,
      opens = {
        ["Player-1"] = { id = 8, label = "Left open", char = "Player-1", start = t0 + 1000, lastSeen = t0 + 1600,
          state = "running", acc = acc(40, 600), live = { ["t:items"] = { m = { [2589] = 2 } } },
          splits = { { label = "A", start = t0 + 1000, stop = t0 + 1300, acc = acc(10, 300) },
            { label = "B", start = t0 + 1300, acc = acc(30, 300) } } },
      },
      parked = {
        ["Player-2"] = { id = 6, char = "Player-2", start = t0 + 500, lastSeen = t0 + 700, state = "paused",
          pausedAt = t0 + 650, pausedSeconds = 0, acc = acc(9, 150) },
      },
    } } }
    local env = boot({ sv = sv, settings = { maxRuns = 50, autoInstanceRuns = false } })
    local HC, SV = env.HC, env.sv.HardCountersDB
    assert.is_nil(SV.runs)
    assert.is_true(SV.migrations.hc101p4)
    local list = HC:Bookmarks()
    assert.are.equal(4, #list)
    local ids = {}
    for i, rec in ipairs(list) do ids[i] = rec.id end
    assert.are.same({ 8, 6, 7, 3 }, ids)                          -- newest first by start
    local open = HC:GetBookmark(8)
    assert.are.equal("hand", open.src)
    assert.are.equal("Left open", open.label)
    assert.are.equal(40, open.deltas["t:gold"].sum)
    assert.are.equal(600, open.activeSeconds)
    assert.are.equal(t0 + 1600, open.stop)
    assert.are.equal(100036, open.mainZone)
    assert.are.equal(2, open.live["t:items"].m[2589])
    assert.are.equal(2, #open.splits)
    assert.are.equal(30, open.splits[2].deltas["t:gold"].sum)
    local parked = HC:GetBookmark(6)
    assert.are.equal(50, parked.pausedSeconds)                    -- paused at 650, last seen 700
    assert.are.equal("Kept", HC:GetBookmark(7).label)
    -- the next id goes on from the runs'
    local from = HC:DrawLine()
    env:advance(10)
    assert.are.equal(9, HC:KeepSpan(from, "now"))
    -- the settings named after runs
    assert.are.equal(50, env.ns.settings.maxBookmarks)
    assert.is_false(env.ns.settings.autoBookmarks)
    assert.is_nil(rawget(env.ns.settings, "maxRuns"))
    assert.is_nil(rawget(env.ns.settings, "autoInstanceRuns"))
    assert.are.same({}, env.errors)
  end)
end)
