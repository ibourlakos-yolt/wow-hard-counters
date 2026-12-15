-- One-time migrations of saved data. Each runs once storage is attached and the counters are registered (this
-- file's OnReady comes after Registry's, Time's and Bookmarks'), then marks HardCountersDB.migrations[name] = true.
local _, ns = ...

local type, pairs, ipairs = type, pairs, ipairs

---------------------------------------------------------------------------
-- HC-25 (user, 2026-11-15: "since we are committing to numeric ids, stick with that"): zone keys are numbers.
-- Builds before HC-13 saved the zone text where no map ID was known ("The Deadmines", "Shadowfang Keep"). Purge:
-- LibGranaryDB can't delete one member, so every counter whose "zone" dimension holds text is dropped whole
-- (DropCounter); run records and the open run lose their text zone keys (totals are kept) and get their main zone
-- again from what is left.
---------------------------------------------------------------------------

local BUCKETS = { other = true, none = true } -- LibGranaryDB's own buckets, not zone keys

--- Counters (registered or frozen) whose "zone" dimension holds a text member, sorted.
local function textZoneCounters(db)
  local out = {}
  local stats = db:Stats()
  for id in pairs(stats and stats.counters or {}) do
    if id:sub(1, 1) ~= "@" then
      local members = db:Members(id, "zone")
      if members then
        for _, m in ipairs(members) do
          if type(m) == "string" then out[#out + 1] = id; break end
        end
      end
    end
  end
  table.sort(out)
  return out
end

--- Remove text zone keys from a run structure: a `zone` field that is text goes, a `zone` table (a breakdown)
--- loses its text keys. Returns how many were removed.
local function scrubZones(t, depth)
  local n = 0
  if depth > 10 then return n end
  for k, v in pairs(t) do
    if k == "zone" then
      if type(v) == "string" then
        t[k] = nil
        n = n + 1
      elseif type(v) == "table" then
        for zk in pairs(v) do
          if type(zk) == "string" and not BUCKETS[zk] then v[zk] = nil; n = n + 1 end
        end
      end
    elseif type(v) == "table" then
      n = n + scrubZones(v, depth + 1)
    end
  end
  return n
end

local function scrubRuns(R)
  local n = 0
  for _, rec in ipairs(type(R.list) == "table" and R.list or {}) do
    if type(rec) == "table" then
      n = n + scrubZones(rec, 0)
      if rec.mainZone ~= nil and type(rec.mainZone) ~= "number" then
        rec.mainZone = type(rec.deltas) == "table" and ns.MainZone(rec.deltas) or nil
        n = n + 1
      end
    end
  end
  if type(R.open) == "table" then n = n + scrubZones(R.open, 0) end
  if type(R.opens) == "table" then n = n + scrubZones(R.opens, 0) end
  return n
end

local function hc25(SV, db)
  local ids = textZoneCounters(db)
  if #ids > 0 then
    for _, id in ipairs(ids) do db:DropCounter(id) end
    ns.Log("info", "HC", "HC-25: dropped %d counters with text zone keys: %s", #ids, table.concat(ids, ", "))
  end
  local n = type(SV.runs) == "table" and scrubRuns(SV.runs) or 0
  -- counter totals and windows (HC-29) hold per-zone totals too; a key gone from both sides drops out of every window
  if type(SV.counterTotals) == "table" then n = n + scrubZones(SV.counterTotals, 0) end
  if type(SV.windows) == "table" then n = n + scrubZones(SV.windows, 0) end
  if n > 0 then ns.Log("info", "HC", "HC-25: removed %d text zone keys from runs", n) end
end

---------------------------------------------------------------------------
-- HC-41 (user, 2026-11-18: "the board is the clock"; start fresh): tiles no longer own windows. Their saved windows
-- ("t<n>@<character>" and "t<n>@account", HC-30) are dropped, on every character; boards make their own
-- ("b<n>@..."), from zero. The tiles' own fields (tile.wid, tiles of kind "run") go per profile, at the profile's
-- first use (UI/BoardModel.lua, M.Store). Nothing is saved as a run on the way.
---------------------------------------------------------------------------

local function hc41(SV)
  local all = type(SV.windows) == "table" and SV.windows or nil
  if not all then return end
  local n = 0
  for k in pairs(all) do
    if type(k) == "string" and k:match("^t%d+@") then all[k] = nil; n = n + 1 end
  end
  if n > 0 then ns.Log("info", "HC", "HC-41: dropped %d tile windows (boards keep one window each now)", n) end
end

---------------------------------------------------------------------------
-- HC-101 P4 (2026-12-16; the user: "it's a re-implementation, just go with it"): runs are gone, their records are
-- bookmarks. HardCountersDB.runs moves to HardCountersDB.bookmarks (records and ids as they were); a run still open
-- or parked, on any character, is closed into a bookmark with what it had counted (banked from its character's
-- saved counter totals, as a login did) and its time up to when it was last seen counting. Betas keep saved data
-- (RELEASE_PLAN §1, 2026-12-15): nothing is dropped.
---------------------------------------------------------------------------

local function closeRun(run)
  local Win, W, TIME = ns.Win, ns.wow, ns.TIME_ID
  if run.base then Win.Bank(run, nil, false) end
  local stop = run.lastSeen or run.start or W.now()
  local paused = run.pausedSeconds or 0
  if run.state ~= "running" and run.pausedAt then paused = paused + math.max(0, stop - run.pausedAt) end
  if run.state ~= "running" and run.pausedAt and run.pausedAt > stop then stop = run.pausedAt end
  local acc = type(run.acc) == "table" and run.acc or {}
  local rec = {
    label = run.label, char = run.char, charName = run.charName, start = run.start, stop = stop,
    pausedSeconds = paused, deltas = ns.TrimmedDeltas(acc, 25), live = ns.U.deepcopy(run.live or {}),
    src = run.auto and "instance" or (run.src or "hand"),
  }
  rec.elapsed = math.max(0, stop - (run.start or stop) - paused)
  rec.activeSeconds = acc[TIME] and acc[TIME].sum or 0
  rec.mainZone = ns.MainZone(acc)
  if type(run.splits) == "table" and #run.splits > 1 then
    rec.splits = {}
    for i, sp in ipairs(run.splits) do
      local a = type(sp.acc) == "table" and sp.acc or {}
      rec.splits[i] = { label = sp.label, start = sp.start, stop = sp.stop or stop,
        activeSeconds = a[TIME] and a[TIME].sum or 0, deltas = ns.TrimmedDeltas(a, 10) }
    end
  end
  return rec
end

local function hc101p4(SV)
  local R = type(SV.runs) == "table" and SV.runs or nil
  SV.runs = nil
  if not R then return end
  local B = ns.BookmarkStore()
  -- the saved records first (newest first, as they were), then the next id goes on from the runs'
  local list = type(R.list) == "table" and R.list or {}
  for i = #list, 1, -1 do
    if type(list[i]) == "table" then table.insert(B.list, 1, list[i]) end
  end
  B.nextId = math.max(B.nextId or 1, R.nextId or 1)
  local closed, seen = 0, {}
  -- three groups, any of them missing (a save from before HC-30 has only R.open): never ipairs over a nil hole
  local groups = { R.opens, R.parked, type(R.open) == "table" and { R.open } or nil }
  for g = 1, 3 do
    for _, run in pairs(type(groups[g]) == "table" and groups[g] or {}) do
      if type(run) == "table" and run.start and not seen[run] and not (run.id and seen[run.id]) then
        seen[run] = true
        if run.id then seen[run.id] = true end
        local ok, rec = pcall(closeRun, run)
        if ok and rec then
          rec.id = type(run.id) == "number" and run.id or B.nextId
          if rec.id >= B.nextId then B.nextId = rec.id + 1 end
          table.insert(B.list, 1, rec)
          closed = closed + 1
        elseif not ok then
          ns.Log("warn", "HC", "HC-101 P4: an open run could not be kept: %s", tostring(rec))
        end
      end
    end
  end
  -- newest first by start, as the list always was
  table.sort(B.list, function(a, b) return (a.start or 0) > (b.start or 0) end)
  ns.Log("info", "HC", "HC-101 P4: %d runs are bookmarks now (%d open ones closed)", #list + closed, closed)
end

---------------------------------------------------------------------------

local MIGRATIONS = {
  { name = "hc25", run = hc25, ready = function(db) return type(db.Members) == "function" end },
  { name = "hc41", run = hc41, ready = function() return true end },
  { name = "hc101p4", run = hc101p4, ready = function() return ns.BookmarkStore ~= nil end },
}

ns.OnReady(function()
  local SV, db = ns.SV, ns.db
  if not (SV and db) or db:IsReadOnly() then return end  -- read-only: try again at a later load
  SV.migrations = type(SV.migrations) == "table" and SV.migrations or {}
  for _, m in ipairs(MIGRATIONS) do
    if not SV.migrations[m.name] and m.ready(db) then
      m.run(SV, db)
      SV.migrations[m.name] = true
    end
  end
end)
