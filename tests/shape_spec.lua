-- History by shape (HC-87, DESIGN §18): at Daily a flow's aggregation set with a big dimension (past
-- ODO_MEMBER_CAP) or with more than one dimension keeps no days (week, month, year, lifetime); the grand total,
-- sets of one small dimension and stocks keep days. A pack's own grains on a set win. A member tile over such a
-- set says "kept by week" for today, never "needs history". Needs LibGranaryDB r6 (set grains).
local Env = require("env")

local function setup(env, history, opts)
  opts = opts or {}
  local HC = env.HC
  HC:RegisterPack("Test", { namespace = "t" })
  -- Farmer's loot: a big dimension, small ones, a crossed set
  HC:RegisterCounter({ id = "t:loot", version = 1, measures = { "sum", "count" },
    dimensions = { { name = "item", cap = 4096 }, { name = "category", cap = 32 }, { name = "zone", cap = 64 } },
    aggregations = { {}, { "item" }, { "category" }, { "zone" }, { "category", "zone" } } })
  -- a stock with a crossed set: stocks keep days
  HC:RegisterCounter({ id = "t:bags", version = 1, kind = "stock", measures = { "last", "min", "max" },
    dimensions = { { name = "kind", cap = 8 }, { name = "zone", cap = 64 } },
    aggregations = { {}, { "kind" }, { "kind", "zone" } } })
  -- a pack's own word: a big set that keeps its days, a small one that keeps months only
  HC:RegisterCounter({ id = "t:own", version = 1, measures = { "sum", "count" },
    dimensions = { { name = "item", cap = 4096 }, { name = "zone", cap = 64 } },
    aggregations = { {}, { "item", grains = { "day", "week", "month", "year", "lifetime" } },
      { "zone", grains = { "month", "lifetime" } } } })
  -- no sets at all: only the grand total storage adds
  HC:RegisterCounter({ id = "t:plain", version = 1, measures = { "sum", "count" } })
  Env.trackAll(env, "t:all", { "t:loot", "t:bags", "t:own", "t:plain", "hc:time.active" }, history or "daily")
  local ALL = { "run", "session", "today", "week", "month", "year", "lifetime" }
  HC:RegisterReading("t:looted", { title = "%s looted", tracker = "t:all", counter = "t:loot",
    param = { dim = "item", type = "item" }, scopes = ALL })
  HC:RegisterReading("t:any", { title = "Items looted", tracker = "t:all", counter = "t:loot",
    param = { dim = "item", type = "item", optional = true }, scopes = ALL })
  HC:RegisterReading("t:bycat", { title = "%s looted", tracker = "t:all", counter = "t:loot",
    param = { dim = "category" }, scopes = ALL })
  HC:RegisterReading("t:ownitem", { title = "Own %s", tracker = "t:all", counter = "t:own",
    param = { dim = "item", type = "item" }, scopes = ALL })
  HC:RegisterReading("t:ownzone", { title = "Own in %s", tracker = "t:all", counter = "t:own",
    param = { dim = "zone", type = "zone" }, scopes = ALL })
  if opts.after then opts.after(env) end
end

local function start(env, history, opts)
  opts = opts or {}
  env:load()
  if opts.before then opts.before(env) end
  setup(env, history, opts)
  env:fire("ADDON_LOADED", "HardCounters")
  env.sv.HardCountersDB = _G.HardCountersDB
  env:fire("PLAYER_ENTERING_WORLD", true, false)
  if opts.ui then
    local ns = env.ns
    ns.AddSlash = function() end
    ns.AddOptions = function() end
    for _, f in ipairs({ "UI/Widgets.lua", "UI/BoardModel.lua" }) do
      assert(loadfile(Env.ROOT .. "/" .. f))("HardCounters", ns)
    end
    env.M = ns.BoardModel
  end
  return env
end

local function boot(history, opts) return start(Env.new(opts and opts.new), history, opts) end

--- What a counter's set keeps, as a sorted list of grain names ("" for the grand total).
local function keeps(env, id, dims)
  for _, k in ipairs(env.ns.counters[id].setKeep) do
    if table.concat(k.dims, ",") == dims then
      local out = {}
      for g in pairs(k.keep) do out[#out + 1] = g end
      table.sort(out)
      return out, k.less
    end
  end
end

local function query(env, q)
  local rows, err = env.ns.db:Query(q)
  return rows and rows.total, err
end

describe("history by shape", function()
  it("at Daily: the total and small sets keep days; a big set and a crossed set keep week, month, year, lifetime", function()
    local env = boot("daily")
    local HC = env.HC
    assert.is_true(HC:Supports("setGrains"))
    local DAYS = { "day", "lifetime", "month", "week", "year" }
    local COARSE = { "lifetime", "month", "week", "year" }
    assert.are.same(DAYS, (keeps(env, "t:loot", "")))
    assert.are.same(DAYS, (keeps(env, "t:loot", "category")))
    assert.are.same(DAYS, (keeps(env, "t:loot", "zone")))
    assert.are.same(COARSE, (keeps(env, "t:loot", "item")))
    assert.are.same(COARSE, (keeps(env, "t:loot", "category,zone")))
    assert.is_true(select(2, keeps(env, "t:loot", "item")))
    assert.is_nil(select(2, keeps(env, "t:loot", "zone")))
    -- a counter with no sets of its own: the grand total, by day
    assert.are.same(DAYS, (keeps(env, "t:plain", "")))
    -- storage agrees: written once, the set answers by week and not by day
    HC:Emit("t:loot", 3, 2589, 7, 1429)
    HC:Emit("t:loot", 2, 4306, 7, 1429)
    assert.are.equal(5, query(env, { counter = "t:loot", grain = "day" }))
    assert.are.equal(5, query(env, { counter = "t:loot", grain = "day", filter = { category = 7 } }))
    assert.are.equal(3, query(env, { counter = "t:loot", grain = "week", filter = { item = 2589 } }))
    assert.are.equal(3, query(env, { counter = "t:loot", grain = "lifetime", filter = { item = 2589 } }))
    local v, err = query(env, { counter = "t:loot", grain = "day", filter = { item = 2589 } })
    assert.is_nil(v)
    assert.is_truthy(err:find("doesn't keep", 1, true))
    assert.is_nil(query(env, { counter = "t:loot", grain = "day", filter = { category = 7, zone = 1429 } }))
    assert.are.equal(5, query(env, { counter = "t:loot", grain = "month", filter = { category = 7, zone = 1429 } }))
  end)

  it("a member tile over a big set says 'kept by week' for today, and counts the week, the session and lifetime", function()
    local env = boot("daily")
    local HC = env.HC
    HC:Emit("t:loot", 3, 2589, 7, 1429)
    local v, text, settled, state, note = HC:Reading("t:looted", "today", 2589)
    assert.is_nil(v)
    assert.are.equal("kept by week", text)
    assert.is_true(settled)
    assert.are.equal("coarser", state)
    assert.are.equal("week", note)
    assert.are.equal(3, (HC:Reading("t:looted", "week", 2589)))
    assert.are.equal(3, (HC:Reading("t:looted", "month", 2589)))
    assert.are.equal(3, (HC:Reading("t:looted", "lifetime", 2589)))
    assert.are.equal(0, (HC:Reading("t:looted", "session", 2589)))   -- a big dimension counts from the first ask
    HC:Emit("t:loot", 1, 2589, 7, 1429)
    assert.are.equal(1, (HC:Reading("t:looted", "session", 2589)))
    -- the whole total and a small dimension's member still count today
    assert.are.equal(4, (HC:Reading("t:any", "today")))
    assert.are.equal(4, (HC:Reading("t:bycat", "today", 7)))
    -- with the item picked, the optional reading asks the item's set too
    assert.are.equal("coarser", select(4, HC:Reading("t:any", "today", 2589)))
    -- before anyone asks: the same answer for a scope menu
    local ns = env.ns
    assert.are.same({ "coarser", "week" }, { ns.ScopeGap(ns.readings["t:looted"], "today", 2589) })
    assert.are.same({ "coarser", "week" }, { ns.ScopeGap(ns.readings["t:looted"], "today") })   -- some member
    assert.is_nil(ns.ScopeGap(ns.readings["t:looted"], "week", 2589))
    assert.is_nil(ns.ScopeGap(ns.readings["t:looted"], "session", 2589))
    assert.is_nil(ns.ScopeGap(ns.readings["t:any"], "today"))                               -- the whole total
    assert.is_nil(ns.ScopeGap(ns.readings["t:bycat"], "today", 7))
  end)

  it("history off is still 'needs history'; Lifetime keeps one grain for every set", function()
    local off = boot("off")
    assert.are.equal("needs history", select(4, off.HC:Reading("t:looted", "today", 2589)))
    assert.are.equal("needs history", off.ns.ScopeGap(off.ns.readings["t:looted"], "today", 2589))
    assert.is_nil(off.ns.counters["t:loot"].setKeep)
    local life = boot("lifetime")
    assert.are.same({ "lifetime" }, (keeps(life, "t:loot", "item")))
    assert.is_nil(select(2, keeps(life, "t:loot", "item")))
    life.HC:Emit("t:loot", 3, 2589, 7, 1429)
    assert.are.equal("needs history", select(4, life.HC:Reading("t:looted", "today", 2589)))   -- the counter keeps no days
    assert.are.equal(3, (life.HC:Reading("t:looted", "lifetime", 2589)))
  end)

  it("Detailed keeps every set by day and hour; moving between presets re-shapes the sets in the session", function()
    local env = boot("detailed")
    local HC = env.HC
    assert.is_nil(select(2, keeps(env, "t:loot", "item")))
    HC:Emit("t:loot", 3, 2589, 7, 1429)
    assert.are.equal(3, (HC:Reading("t:looted", "today", 2589)))
    HC:SetTrackerHistory("t:all", "daily", 90)
    env:advance(11)                                                   -- (a member's answer is kept 10 s)
    assert.are.equal("coarser", select(4, HC:Reading("t:looted", "today", 2589)))
    assert.are.equal(3, (HC:Reading("t:looted", "lifetime", 2589)))
    assert.are.equal(3, (HC:Reading("t:any", "today")))               -- the grand total kept its day
    HC:SetTrackerHistory("t:all", "detailed")
    env:advance(11)
    HC:Emit("t:loot", 2, 2589, 7, 1429)
    local v = HC:Reading("t:looted", "today", 2589)
    assert.is_number(v)                                               -- by day again (rows kept: removed = "keep")
    assert.are.equal(5, (HC:Reading("t:looted", "lifetime", 2589)))
  end)

  it("stocks keep days for every set", function()
    local env = boot("daily")
    local DAYS = { "day", "lifetime", "month", "week", "year" }
    assert.are.same(DAYS, (keeps(env, "t:bags", "kind,zone")))
    assert.are.same(DAYS, (keeps(env, "t:bags", "kind")))
  end)

  it("a pack's own grains on a set win: a big set that keeps days, a small one kept by month", function()
    local env = boot("daily")
    local HC = env.HC
    assert.are.same({ "day", "lifetime", "month", "week", "year" }, (keeps(env, "t:own", "item")))
    assert.are.same({ "lifetime", "month" }, (keeps(env, "t:own", "zone")))
    HC:Emit("t:own", 4, 2589, 1429)
    assert.are.equal(4, (HC:Reading("t:ownitem", "today", 2589)))
    local _, text, _, state, note = HC:Reading("t:ownzone", "today", 1429)
    assert.are.equal("coarser", state)
    assert.are.equal("month", note)
    assert.are.equal("kept by month", text)
    assert.are.equal("coarser", select(4, HC:Reading("t:ownzone", "week", 1429)))
    assert.are.equal(4, (HC:Reading("t:ownzone", "month", 1429)))
    -- at Detailed the pack's word still holds for its set (as a counter's own grains do)
    local d = boot("detailed")
    assert.are.same({ "lifetime", "month" }, (keeps(d, "t:own", "zone")))
    assert.are.same({ "day", "lifetime", "month", "resetweek", "week", "year" }, (keeps(d, "t:own", "item")))
    -- at Lifetime none of a set's grains may be kept: it keeps the level's one grain
    local l = boot("lifetime")
    assert.are.same({ "lifetime" }, (keeps(l, "t:own", "zone")))
    -- a set's grains are checked at the call
    assert.has_error(function()
      HC:RegisterCounter({ id = "t:bad", version = 1, dimensions = { { name = "a", cap = 8 } },
        aggregations = { {}, { "a", grains = { "fortnight" } } } })
    end)
    assert.has_error(function()
      HC:RegisterCounter({ id = "t:bad", version = 1, dimensions = { { name = "a", cap = 8 } },
        aggregations = { {}, { "a", grains = {} } } })
    end)
  end)

  it("follows the player's week: the reset week is kept where the ISO week would be", function()
    local env = Env.new()
    start(env, "daily", { before = function(e)
      e.ns.settings = e.ns.DefaultProfile()
      e.settings = e.ns.settings
      e.ns.settings.weekGrain = "resetweek"
    end })
    local HC = env.HC
    assert.are.same({ "lifetime", "month", "resetweek", "year" }, (keeps(env, "t:loot", "item")))
    assert.are.same({ "day", "lifetime", "month", "resetweek", "year" }, (keeps(env, "t:own", "item")))   -- "week" = the player's
    HC:Emit("t:loot", 3, 2589, 7, 1429)
    local _, text, _, state, note = HC:Reading("t:looted", "today", 2589)
    assert.are.equal("coarser", state)
    assert.are.equal("week", note)
    assert.are.equal("kept by week", text)
    assert.are.equal(3, (HC:Reading("t:looted", "week", 2589)))
  end)

  it("declares no set grains when the storage library running is older than r6", function()
    local env = Env.new()
    start(env, "daily", { before = function(e)
      local GDB = e.ns.GDB
      local real = GDB.Supports
      GDB.Supports = function(self, feature)
        if feature == "setGrains" then return false end
        return real(self, feature)
      end
    end })
    local HC = env.HC
    assert.is_false(HC:Supports("setGrains"))
    assert.is_nil(select(2, keeps(env, "t:loot", "item")))
    assert.are.same({ "day", "lifetime", "month", "week", "year" }, (keeps(env, "t:own", "zone")))   -- the pack's word waits too
    HC:Emit("t:loot", 3, 2589, 7, 1429)
    assert.are.equal(3, (HC:Reading("t:looted", "today", 2589)))
    assert.are.equal(0, #env.errors)
  end)

  it("greys today in a member tile's Scope menu with what the set keeps, not 'needs history'", function()
    local env = boot("daily", { ui = true })
    local M = env.M
    local function choices(reading, arg)
      local by = {}
      for _, c in ipairs(M.ScopeChoices({ kind = "reading", reading = reading, arg = arg, scope = "session" })) do by[c.scope] = c end
      return by
    end
    local by = choices("t:looted", 2589)
    assert.is_false(by.today.ok)
    assert.are.equal("kept by week", by.today.why)
    assert.are.equal("week", by.today.kept)
    assert.is_true(by.week.ok)
    assert.is_true(by.session.ok)
    assert.is_true(choices("t:bycat", 7).today.ok)
    assert.is_true(choices("t:any", nil).today.ok)
    local off = boot("off", { ui = true })
    local c = nil
    for _, x in ipairs(off.M.ScopeChoices({ kind = "reading", reading = "t:looted", arg = 2589, scope = "session" })) do
      if x.scope == "today" then c = x end
    end
    assert.are.equal("needs history", c.why)
    assert.is_nil(c.kept)
  end)

  it("says what a tracker's history keeps, by depth", function()
    local env = boot("daily")
    local k = env.ns.TrackerKeeps("t:all")
    assert.is_true(k.mixed)
    assert.are.equal("day", k[1].grain)
    assert.are.equal("week", k[2].grain)
    assert.are.equal("month", k[3].grain)
    local function has(e, name)
      for _, s in ipairs(e.sets) do if s == name then return true end end
      return false
    end
    assert.is_true(has(k[1], "totals"))
    assert.is_true(has(k[1], "category"))
    assert.is_true(has(k[1], "kind + zone"))          -- the stock's crossed set
    assert.is_true(has(k[1], "item"))                 -- t:own keeps its items by day
    assert.is_true(has(k[2], "item"))                 -- t:loot's by week
    assert.is_true(has(k[2], "category + zone"))
    assert.are.same({ "zone" }, k[3].sets)            -- t:own's zones, by month
    -- Detailed without a pack's own word: nothing to say beyond the preset
    local d = boot("detailed")
    assert.is_true(d.ns.TrackerKeeps("t:all").mixed)  -- (t:own's zones still keep months only)
    assert.is_nil(boot("off").ns.TrackerKeeps("t:all"))
  end)

  it("in the real UI with Farmer: the tile, its Scope menu, Alt+click and the Trackers detail say 'kept by week'", function()
    local UI = require("ui_boot")
    UI.with(function(ctx)
      if not ctx.farmer then return pending("packs/Farmer not present") end
      local HC, ns = ctx.HC, ctx.hc
      local M, B = ns.BoardModel, ns.Boards
      local b = M.Create(nil, { name = "Cloth" })
      local t = M.AddReading(b, "hcfarm:looted", nil, nil, 2589)   -- (folds into Items looted, with the item)
      ns.ActivateTracker("hcfarm:loot", true)                -- as placing a tile does: on, with daily history
      assert.are.equal("daily", HC:GetTracker("hcfarm:loot").history)
      HC:Emit("hcfarm:loot.items", 3, 2589, 1, 7, 1429)
      M.SetScope(t, "today", b)
      local _, text, _, state = M.TileValue(t, b)
      assert.are.equal("coarser", state)
      assert.are.equal("kept by week", text)
      M.SetScope(t, "week", b)
      assert.are.equal(3, (M.TileValue(t, b)))
      -- the Scope menu: today greyed with what the list keeps, a tooltip, and no offer to turn history on
      M.SetScope(t, "today", b)
      B.Refresh(b.id, true)
      local f = B.Frame(b.id)
      local items
      local realShow = ns.Menu.Show
      ns.Menu.Show = function(_, it) items = it end
      B.TileMenu(f.rowFrames[1], b, 1)
      ns.Menu.Show = realShow
      local today
      for _, it in ipairs(items) do
        if it.text == "Scope" then
          for _, s in ipairs(it.sub) do if s.text:find("^today") then today = s end end
        end
      end
      assert.truthy(today)
      assert.are.equal("today  (kept by week)", today.text)
      assert.is_true(today.disabled)
      assert.is_nil(today.onDisabled)
      assert.truthy(today.tip:find("not by day", 1, true))
      -- Alt+click's lines
      local note
      for _, l in ipairs(M.Explain(t, b, {})) do if l.text:find("kept by week", 1, true) then note = l end end
      assert.truthy(note)
      -- the Trackers detail: what is kept by day and what by week, and the starred period on the reading
      local T = ns.TrackerCatalog
      local d = T.Detail({ t = HC:GetTracker("hcfarm:loot"), readings = HC:Readings({ tracker = "hcfarm:loot" }) })
      local keepsLine
      for _, l in ipairs(d.lines) do if l:find("By week:", 1, true) then keepsLine = l end end
      assert.truthy(keepsLine)
      -- (0.7.3) Loot value's `priced` and Take's `from` are small dimensions too: kept by day
      assert.are.equal("By day: totals, quality, category, zone, priced, from.", keepsLine:match("By day: [^.]*%."))
      assert.truthy(keepsLine:find("By week: item, category + zone.", 1, true))
      local chips, coarser = T.ScopeChips(ns.readings["hcfarm:looted"])
      assert.truthy(chips:find("today*", 1, true))
      assert.are.equal("week", coarser)
      assert.is_nil(select(2, T.ScopeChips(ns.readings["hcfarm:items"])))     -- the whole total keeps its days
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("keeps a counter's fingerprint and data across the change: days written before stay readable in their month", function()
    local env = boot("detailed")
    env.HC:Emit("t:loot", 3, 2589, 7, 1429)
    env:fire("PLAYER_LOGOUT")
    local sv = { HardCountersDB = Env.svCopy(env.sv.HardCountersDB) }
    local r = Env.new({ t = env.t + 3600, guid = env.guid, sv = sv })
    start(r, "daily")
    r.HC:Emit("t:loot", 2, 2589, 7, 1429)
    assert.are.equal(0, #r.errors)
    assert.are.equal(5, (r.HC:Reading("t:looted", "month", 2589)))
    assert.are.equal(5, (r.HC:Reading("t:looted", "lifetime", 2589)))
    assert.are.equal(5, (r.HC:Reading("t:any", "today")))
    assert.are.equal("coarser", select(4, r.HC:Reading("t:looted", "today", 2589)))
  end)
end)
