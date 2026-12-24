-- DiagBridge: what HardCounters_Diagnostics (our companion addon) may see of the engine.
-- PRIVATE: HardCounters._diag is not part of the public API and changes without notice. Packs use the API.
local ADDON, ns = ...

local W = ns.wow
local D = {}
ns.HC._diag = D

D.SetLogSink = function(fn) ns.SetLogSink(fn) end
D.Log = function(level, origin, fmt, ...) ns.Log(level, origin, fmt, ...) end
D.RecentWarnings = function(max) return ns.RecentWarnings(max) end
D.Health = function() return ns.U.copy(ns.health.session), ns.U.copy(ns.health.saved) end
D.ShowCopyBox = function(title, text) ns.ShowCopyBox(title, text) end
D.BuildReport = function(opts) return ns.BuildReport(opts) end
-- (HC-61) Diagnostics adds its section to /hc report; fn() returns a table of types, counts, statuses and game IDs
D.SetReportSection = function(fn) ns.reportSection = fn end
D.ShowReport = function(opts) if ns.ShowReportBox then ns.ShowReportBox(opts) end end
-- (0.5.0) the Problems & Feedback tab's Diagnostics buttons: tools = { runChecks = fn(), mark = fn(), open = fn() }
D.SetReportTools = function(tools) ns.reportTools = type(tools) == "table" and tools or nil end
D.SchedulerStats = function() return ns.SchedulerStats() end
D.Context = function()
  return { zone = W.zone(), instance = W.instanceType(), combat = W.inCombat(), loading = ns.loadingScreen }
end
D.Wow = W
-- (2026-12-18) how long each tab of the window takes to open: fn(id, buildMs, showMs, frameMs) (UI/Windows.lua;
-- looked up at the call: UI files load after this one). Nothing is timed until this is called.
D.OnTabOpened = function(fn) if ns.Windows and ns.Windows.SetTabTimer then ns.Windows.SetTabTimer(fn) end end
-- (0.4.0) the automatic field notes: Diagnostics runs its probes at some of these moments (fn(moment, note))
D.OnFieldNote = function(fn) if ns.FieldNotes then ns.FieldNotes.Listen(fn) end end
D.PreRelease = function() return ns.FieldNotes and ns.FieldNotes.PreRelease() or false end
-- (0.7.3) the player's choice of auction prices, "auto", "none" or a source's key (the probe HC-116)
D.PriceChoice = function() return ns.PriceChoice() end

--- Storage diagnostics (LibGranaryDB db:Stats()), or nil before ADDON_LOADED.
D.StorageStats = function()
  if not ns.db then return nil end
  return ns.db:Stats()
end

D.SelfTest = function()
  return ns.GDB:SelfTest()
end

--- Engine state for the Live tab: counters with their lifetime and today totals for this character.
D.LiveRows = function()
  local out = {}
  if not (ns.db and ns.counterOrder) then return out end
  for _, id in ipairs(ns.counterOrder) do
    local c = ns.counters[id]
    local measure = c.kind == "stock" and "last" or "sum"
    local okT, today = pcall(ns.db.Query, ns.db, { counter = id, grain = "day", measure = measure })
    local okL, life = pcall(ns.db.Query, ns.db, { counter = id, grain = "lifetime", measure = measure })
    out[#out + 1] = {
      id = id, kind = c.kind, unit = c.unit,
      today = okT and today and today.total or nil, lifetime = okL and life and life.total or nil,
      pending = c.pending and c.pending() or nil,
    }
  end
  return out
end

-- (HC-101 P4) the dungeon run (a span of the timeline) and the bookmarks kept
D.Run = function()
  local s = ns.Marks and ns.Marks.SpanWindow("run")
  if not s then return nil end
  return { label = s.z and ns.HC:ZoneName(s.z) or nil, state = s.state, activeSeconds = ns.Win.Active(s),
    elapsed = ns.Win.Elapsed(s, ns.wow.now()) }
end
D.RunSummary = function() return ns.BookmarkSummary() end
D.Sources = function() return ns.SourceStats and ns.SourceStats() or {} end

-- (HC-70) the shared browser widget and a confirm popup, for the Diagnostics tab's probes browser (UI files load after
-- this one: looked up at the call)
D.NewBrowser = function(parent, spec) return ns.Browser and ns.Browser.New(parent, spec) or nil end
D.Confirm = function(text, fn)
  if ns.Boards and ns.Boards.Confirm then ns.Boards.Confirm(text, fn) else fn() end
end
