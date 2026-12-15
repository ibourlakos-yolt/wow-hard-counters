-- HC-25: a zone key is a number from HC:ZoneKey() through storage, views, bookmarks and context; text zone keys
-- saved before HC-25 are purged once at load (counters dropped, run records rewritten).
local Env = require("env")

local TIME = "hc:time.active"

local function setup(env, opts)
  local HC = env.HC
  HC:RegisterPack("Test", { namespace = "t" })
  HC:RegisterCounter({ id = "t:gold", version = 1, measures = { "sum", "count", "max" },
    dimensions = { { name = "source", cap = 8 }, { name = "zone", cap = 64 } },
    aggregations = { {}, { "source" }, { "zone" } }, context = { max = { "zone" } },
    runTracked = true })
  HC:RegisterCounter({ id = "t:clean", version = 1, measures = { "sum" },
    dimensions = { { name = "zone", cap = 64 } }, aggregations = { {}, { "zone" } } })
  local ids = { TIME, "t:gold", "t:clean" }
  if opts and opts.old then
    -- a counter of an older pack version: saved with text keys, not registered after the update (frozen)
    HC:RegisterCounter({ id = "t:old", version = 1, measures = { "sum" },
      dimensions = { { name = "zone", cap = 64 } }, aggregations = { {}, { "zone" } } })
    ids[#ids + 1] = "t:old"
  end
  Env.trackAll(env, "t:all", ids)
end

local function boot(env, opts)
  env:load()
  setup(env, opts)
  env:fire("ADDON_LOADED", "HardCounters")
  env.sv.HardCountersDB = _G.HardCountersDB
  env:fire("PLAYER_ENTERING_WORLD", not (opts and opts.reload), opts and opts.reload or false)
  return env
end

local function reload(env, opts)
  env:fire("PLAYER_LOGOUT")
  local sv = { HardCountersDB = Env.svCopy(env.sv.HardCountersDB) }
  if opts and opts.preHC25 then sv.HardCountersDB.migrations = nil end -- data saved by a build before HC-25
  local r = Env.new({ t = env.t, guid = env.guid, sv = sv, settings = Env.svCopy(env.settings) })
  r.zone = env.zone
  return boot(r, { reload = true, old = opts and opts.old })
end

local function lifetime(env, id, groupBy)
  return env.HC:Query({ counter = id, grain = "lifetime", groupBy = groupBy })
end

describe("zone keys are numbers end to end (HC-25)", function()
  it("from HC:ZoneKey() through views, per active hour, the dungeon run's bookmark and context", function()
    local env = boot(Env.new())
    local HC = env.HC
    env:enterDungeon(100036)                        -- inside The Deadmines (100000 + instance ID 36)
    assert.are.equal(100036, HC:ZoneKey())
    local seen, owner = nil, {}
    HC.RegisterCallback(owner, "HC_NEW_RECORD", function(_, id, _, _, ctx) if id == "t:gold" then seen = ctx end end)
    HC:Emit("t:gold", 40, "loot", HC:ZoneKey())
    env:advance(1)
    HC:Emit("t:gold", 500, "loot", HC:ZoneKey())   -- a new record: HC_NEW_RECORD with the zone in its context
    env:advance(599)
    env:leaveDungeon(1436)                          -- the leave line keeps the visit as a bookmark
    HC:Emit("t:gold", 100, "loot", HC:ZoneKey())
    env:advance(60)

    local rows = assert(lifetime(env, "t:gold", "zone"))
    for _, r in ipairs(rows) do assert.are.equal("number", type(r.member), "view member " .. r.label) end
    local per = assert(HC:Query({ counter = "t:gold", grain = "lifetime", groupBy = "zone", per = "activeHour" }))
    local byZone = {}
    for _, r in ipairs(per) do byZone[r.member] = r.value end
    assert.are.equal(3240, byZone[100036])          -- 540 in 10 minutes
    assert.are.equal(6000, byZone[1436])            -- 100 in 1 minute

    local rec = assert(HC:Bookmarks()[1])
    assert.are.equal("instance", rec.src)
    assert.are.equal(100036, rec.mainZone)
    for k in pairs(rec.deltas[TIME].by.zone) do assert.are.equal("number", type(k)) end
    for k in pairs(rec.deltas["t:gold"].by.zone) do assert.are.equal("number", type(k)) end

    local max = assert(HC:Query({ counter = "t:gold", grain = "lifetime", measure = "max" }))
    assert.are.equal(100036, max.ctx and max.ctx.zone or (max[1] and max[1].ctx.zone))
    assert.are.equal(100036, seen and seen.zone)
  end)
end)

describe("purging text zone keys saved before HC-25", function()
  local function oldData()
    local env = boot(Env.new(), { old = true })
    local HC = env.HC
    env.zone = "The Deadmines"                      -- what W.zone() returned in instances before HC-13
    env:fire("ZONE_CHANGED_NEW_AREA")
    local start = env.t
    HC:Emit("t:gold", 70, "loot", HC:ZoneKey())
    HC:Emit("t:old", 5, HC:ZoneKey())
    HC:Emit("t:clean", 9, 1429)                     -- only numbers: kept
    env:advance(300)
    env.zone = 1436
    env:fire("ZONE_CHANGED_NEW_AREA")
    env:advance(120)
    env.zone = "Shadowfang Keep"
    env:fire("ZONE_CHANGED_NEW_AREA")
    env:advance(60)
    env.zone = 1421
    env:fire("ZONE_CHANGED_NEW_AREA")
    env:advance(30)
    -- the runs such a build saved (runs are bookmarks since HC-101 P4): a record and a run still open, with text keys
    env.sv.HardCountersDB.runs = { nextId = 3, list = { {
      id = 1, label = "old", char = env.guid, src = "hand", start = start, stop = start + 420, elapsed = 420,
      pausedSeconds = 0, activeSeconds = 420, mainZone = "The Deadmines", live = {},
      deltas = {
        [TIME] = { sum = 420, count = 2, by = { zone = { ["The Deadmines"] = 300, [1436] = 120 } } },
        ["t:gold"] = { sum = 70, count = 1, by = { source = { loot = 70 }, zone = { ["The Deadmines"] = 70 } } } },
    } }, open = {                                   -- (the single open run of builds before HC-30)
      id = 2, label = "still open", char = env.guid, state = "running", start = start + 420, lastSeen = env.t,
      pausedSeconds = 0, live = {},
      acc = { [TIME] = { sum = 90, count = 2, by = { zone = { ["Shadowfang Keep"] = 60, [1421] = 30 } } } },
    } }
    return env
  end

  it("drops counters with text zone members, keeps the rest, rewrites run records into bookmarks, once", function()
    local env = oldData()
    local r = reload(env, { preHC25 = true })        -- the update: t:old is no longer registered
    local HC, db = r.HC, r.ns.db

    assert.is_nil(db:Members("t:old", "zone"))       -- frozen and dropped
    assert.are.equal(0, assert(lifetime(r, "t:gold")).total or 0)
    for _, cid in ipairs({ TIME, "t:gold" }) do
      for _, m in ipairs(db:Members(cid, "zone") or {}) do assert.are.equal("number", type(m), cid) end
    end
    assert.are.equal(9, assert(lifetime(r, "t:clean")).total)

    local rec = assert(HC:GetBookmark(1))
    assert.are.equal(1436, rec.mainZone)            -- recomputed from what is left
    assert.are.same({ [1436] = 120 }, rec.deltas[TIME].by.zone)
    assert.are.same({}, rec.deltas["t:gold"].by.zone)
    assert.are.equal(70, rec.deltas["t:gold"].sum)  -- totals are kept: only zone keys go
    -- the run still open was closed into a bookmark with its numeric zone only, its active seconds kept
    local open = assert(HC:GetBookmark(2))
    assert.are.equal("still open", open.label)
    assert.are.equal(90, open.activeSeconds)
    assert.are.same({ [1421] = 30 }, open.deltas[TIME].by.zone)  -- the 60 in "Shadowfang Keep" lost its key
    assert.are.equal(1421, open.mainZone)
    assert.is_nil(r.sv.HardCountersDB.runs)
    assert.is_true(r.sv.HardCountersDB.migrations.hc25)

    -- numbers written after the purge survive later loads: it runs once
    HC:Emit("t:gold", 40, "loot", HC:ZoneKey())
    local r2 = reload(r)
    assert.are.equal(40, assert(lifetime(r2, "t:gold")).total)
  end)

  it("does nothing on data without text keys", function()
    local env = boot(Env.new())
    env.HC:Emit("t:gold", 30, "loot", 1429)
    local r = reload(env, { preHC25 = true })
    assert.are.equal(30, assert(lifetime(r, "t:gold")).total)
    assert.is_true(r.sv.HardCountersDB.migrations.hc25)
  end)
end)
