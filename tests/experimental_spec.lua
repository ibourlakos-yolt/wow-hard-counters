-- Experimental readings (2026-12-16, the user: "If there are questionable counters, readings, tiles, visualizations
-- deactivate them by default; the player should be able to enable them in the explorer panel, after they are
-- warned" and "Don't sacrifice any of the counters/readings/tiles that are working fine"). A reading registered with
-- `experimental = "<why>"` is off until the player turns it on: readable by id, counting, in no catalog, its tiles
-- saved but not drawn. The choice is the account's; readings already on a board when they became experimental stay on.
require("bootstrap")
local Env = require("env")
local UI = require("ui_boot")

local WHY = "Not seen in a test yet: the count may be wrong."

local function setup(env)
  local HC = env.HC
  HC:RegisterPack("Test", { namespace = "t" })
  HC:RegisterCounter({ id = "t:gold", version = 1, measures = { "sum", "count" } })
  HC:RegisterCounter({ id = "t:odd", version = 1, measures = { "sum", "count" } })
  Env.trackAll(env, "t:all", { "t:gold", "t:odd" })
  HC:RegisterReading("t:gold", { title = "Gold", counter = "t:gold", tracker = "t:all", scopes = { "session" } })
  HC:RegisterReading("t:odd", { title = "Odd things", counter = "t:odd", tracker = "t:all", scopes = { "session", "today" },
    experimental = WHY })
  -- its twins: an alias (per hour), a unit twin and one folded into it
  HC:RegisterReading("t:oddph", { aliasOf = "t:odd", calc = "perHour" })
  HC:RegisterReading("t:oddpct", { title = "Odd things (%)", counter = "t:odd", tracker = "t:all", unitOf = "t:odd",
    scopes = { "session" } })
  HC:RegisterReading("t:oddold", { title = "Odd (old)", counter = "t:odd", tracker = "t:all", foldInto = "t:odd",
    scopes = { "session" } })
end

local function boot(opts)
  opts = opts or {}
  local env = Env.new(opts)
  env:load()
  env.notices = {}
  env.ns.Notify = function(_, msg) env.notices[#env.notices + 1] = msg end
  if not opts.late then setup(env) end
  env:fire("ADDON_LOADED", "HardCounters")
  env.sv.HardCountersDB = _G.HardCountersDB
  -- a pack that loads after Hard Counters (the game loads it after HC's ADDON_LOADED): registers before the login
  if opts.late then setup(env) end
  env:fire("PLAYER_ENTERING_WORLD", not opts.reload, opts.reload and true or false)
  return env
end

--- A /reload: the same saved variables (the account's settings included), a fresh engine with the same readings.
local function reload(env)
  env:fire("PLAYER_LOGOUT")
  return boot({ t = env.t, guid = env.guid, sv = { HardCountersDB = Env.svCopy(env.sv.HardCountersDB) },
    settings = Env.svCopy(env.settings), chars = Env.svCopy(env.chars), global = Env.svCopy(env.global), reload = true })
end

local function has(list, id)
  for _, x in ipairs(list) do if x == id or (type(x) == "table" and x.id == id) then return true end end
  return false
end

--- A saved board holding one tile of a reading (as UI/BoardModel.lua keeps it: the collection and a placement).
local function boardsWith(readingId)
  return { list = { { id = 1, name = "Mine", shown = true, tiles = { { ref = 1, size = "line" } } } },
    tiles = { [1] = { kind = "reading", reading = readingId, scope = "session", id = 1 } }, tileOrder = { 1 }, nextId = 2 }
end

describe("experimental readings", function()
  it("validates the reason", function()
    local env = boot()
    assert.has_error(function() env.HC:RegisterReading("t:x", { counter = "t:gold", experimental = true }) end)
    assert.has_error(function() env.HC:RegisterReading("t:x", { counter = "t:gold", experimental = "" }) end)
    assert.is_true(env.HC:Supports("experimental"))
  end)

  it("is off by default: in no catalog, still readable by id, its counter counting", function()
    local env = boot()
    local HC, ns = env.HC, env.ns
    assert.are.equal(WHY, HC:IsExperimental("t:odd"))
    assert.is_nil(HC:IsExperimental("t:gold"))
    assert.is_false(has(HC:Readings(), "t:odd"))
    assert.is_false(has(ns.allReadingOrder, "t:odd"))
    assert.is_false(has(ns.readingOrder, "t:odd"))
    assert.is_true(has(ns.allReadingOrder, "t:gold"))
    assert.is_true(HC:Emit("t:odd", 3))
    assert.are.equal(3, (HC:Reading("t:odd", "session")))
    assert.are.equal(WHY, HC:GetReading("t:odd").experimental)
    local list = HC:ExperimentalReadings()
    assert.are.equal(1, #list)
    assert.are.same({ id = "t:odd", title = "Odd things", reason = WHY, on = false, kept = false, tracker = "t:all",
      pack = "Test" }, list[1])
  end)

  it("turns on and off for the whole account, and the choice survives a reload", function()
    local env = boot()
    local HC, ns = env.HC, env.ns
    assert.is_true(HC:SetExperimentalOn("t:odd", true))
    assert.is_true(has(ns.allReadingOrder, "t:odd"))
    assert.is_true(has(ns.readingOrder, "t:odd"))
    assert.is_true(has(HC:Readings(), "t:odd"))
    assert.is_true(env.global.experimental["t:odd"])
    assert.is_true(HC:ExperimentalReadings()[1].on)
    local env2 = reload(env)
    assert.is_true(has(env2.ns.allReadingOrder, "t:odd"))
    assert.is_true(env2.HC:SetExperimentalOn("t:odd", false))
    assert.is_false(has(env2.ns.allReadingOrder, "t:odd"))
    assert.is_false(env2.global.experimental["t:odd"])
    local env3 = reload(env2)
    assert.is_false(has(env3.ns.allReadingOrder, "t:odd"))
    assert.is_false(env3.HC:SetExperimentalOn("t:gold", true))     -- not experimental: nothing to turn on
  end)

  it("an alias and the hidden twins follow their parent", function()
    local env = boot()
    local HC, ns = env.HC, env.ns
    for _, id in ipairs({ "t:oddph", "t:oddpct", "t:oddold" }) do
      assert.are.equal(WHY, HC:IsExperimental(id), id)
      assert.is_true(ns.IsOffReading(id), id)
    end
    assert.is_false(ns.IsOffReading("t:gold"))
    -- turned on through a twin: the parent's choice
    HC:SetExperimentalOn("t:oddph", true)
    assert.is_true(env.global.experimental["t:odd"])
    for _, id in ipairs({ "t:odd", "t:oddph", "t:oddpct", "t:oddold" }) do assert.is_false(ns.IsOffReading(id), id) end
    assert.are.equal(1, #HC:ExperimentalReadings())                -- the twins are not listed on their own
  end)

  it("keeps on, once per account, the experimental readings a saved board already shows", function()
    local guid = "Player-1-00000001"
    local env = boot({ guid = guid, chars = { [guid] = { boards = boardsWith("t:oddph") } }, global = {} })
    local HC = env.HC
    assert.is_true(env.global.experimental["t:odd"])               -- (its alias was on the board)
    assert.is_true(env.global.experimentalKept["t:odd"])
    assert.are.equal(1, env.global.experimentalSeen)
    assert.is_true(has(env.ns.allReadingOrder, "t:odd"))
    assert.are.equal(1, #env.notices)
    assert.truthy(env.notices[1]:find("1 reading on your boards is experimental", 1, true))
    assert.is_true(HC:ExperimentalReadings()[1].kept)
    -- the next load does not run it again: no line, and a reading the player turned off stays off
    HC:SetExperimentalOn("t:odd", false)
    assert.is_nil(env.global.experimentalKept["t:odd"])
    local env2 = reload(env)
    assert.is_false(has(env2.ns.allReadingOrder, "t:odd"))
    assert.are.equal(0, #env2.notices)
  end)

  it("covers a pack that registers after Hard Counters loaded, and another character's boards", function()
    local env = boot({ late = true, guid = "Player-1-00000001",
      chars = { ["Player-1-00000002"] = { boards = boardsWith("t:odd") } }, global = {} })
    assert.is_true(env.global.experimental["t:odd"])
    assert.are.equal(1, #env.notices)
  end)

  it("leaves a fresh install's experimental readings off, and says nothing", function()
    local env = boot({ global = {} })
    assert.is_nil(env.global.experimental)
    assert.are.equal(1, env.global.experimentalSeen)
    assert.are.equal(0, #env.notices)
    assert.is_false(has(env.ns.allReadingOrder, "t:odd"))
  end)
end)

describe("experimental readings on boards and in the Explorer", function()
  it("a tile of one that is off stays saved and takes no HUD row; turned on, it is drawn again", function()
    UI.with(function(ctx)
      local ns, HC = ctx.hc, ctx.HC
      local BM = ns.BoardModel
      assert.truthy(HC:IsExperimental("hcfarm:fishcasts"))
      HC:SetExperimentalOn("hcfarm:fishcasts", true)
      local b = BM.Create(nil, { name = "Casts" })
      local t = BM.AddReading(b, "hcfarm:fishcasts")
      assert.truthy(t)
      assert.are.equal(1, #BM.Layout(b, { noControls = true }))
      HC:SetExperimentalOn("hcfarm:fishcasts", false)
      assert.is_false(BM.TileOnHud(b.tiles[1]))
      assert.are.equal(0, #BM.Layout(b, { noControls = true }))
      assert.is_nil(BM.HeroIndex(b))
      assert.are.equal(1, #b.tiles)                                -- saved in the board all the same
      local listed = false
      for _, e in ipairs(BM.CollectionTiles()) do if e.raw.reading == "hcfarm:fishcasts" then listed = true end end
      assert.is_false(listed)
      HC:SetExperimentalOn("hcfarm:fishcasts", true)
      assert.is_true(BM.TileOnHud(b.tiles[1]))
      assert.are.equal(1, #BM.Layout(b, { noControls = true }))
      -- a ready-made board with off tiles: made without errors, its hero the first tile still drawn
      HC:SetExperimentalOn("hcfarm:fishcasts", false)
      local fb = BM.Create("hcfarm:fishing")
      assert.truthy(fb)
      local hero = BM.HeroIndex(fb)
      assert.truthy(hero)
      assert.is_false(ns.IsOffReading(fb.tiles[hero].reading))
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("lists them under Readings, Experimental; Turn on... warns with the reason, then the badge shows", function()
    UI.with(function(ctx)
      local ns, HC = ctx.hc, ctx.HC
      ns.ShowExplorer(true, "rx")
      ns.Windows.Content("explorer"):SetSize(762, 568)
      local br = ns.ExplorerBrowser
      br:Refresh()
      local node
      for _, n in ipairs(br.spec.nodes()) do if n.key == "rx" then node = n end end
      assert.truthy(node)
      assert.are.equal("Experimental", node.text)
      assert.are.equal(#HC:ExperimentalReadings(), node.count)
      assert.are.equal("STATUS", br.list.heads[3].text:GetText())            -- (a caption: in capitals)
      local row
      for _, r in ipairs(br.rowsData) do if r.key == "x:hcfarm:fishcasts" then row = r end end
      assert.truthy(row)
      assert.are.equal("Off", row.cells.status)
      assert.is_true(row.grey)
      br:Select(row.key)
      local info = br.spec.detail(br:SelectedRow())
      local why = HC:IsExperimental("hcfarm:fishcasts")
      assert.truthy(table.concat(info.lines, "\n"):find(why, 1, true))
      local acts = br.spec.actions(br:SelectedRow())
      assert.are.equal("Turn on...", acts[1].text)
      -- the warning: the title and the reason; nothing changes until the player says yes
      local asked, yes
      ns.Boards.Confirm = function(text, fn) asked, yes = text, fn end
      acts[1].func()
      assert.truthy(asked:find("Fishing casts is experimental: " .. why, 1, true))
      assert.truthy(asked:find("Turn it on anyway?", 1, true))
      assert.is_false(ns.ExperimentalOn("hcfarm:fishcasts"))
      yes()
      assert.is_true(ns.ExperimentalOn("hcfarm:fishcasts"))
      assert.are.equal("x:hcfarm:fishcasts", br.selected)
      acts = br.spec.actions(br:SelectedRow())
      assert.are.equal("Turn off", acts[1].text)
      assert.are.equal("Add tile...", acts[2].text)
      assert.are.equal("On", br:SelectedRow().cells.status)
      -- in its category now, with the badge, and its Quality line says why
      ns.ShowExplorer(true, "readings")
      local found
      for _, r in ipairs(br.rowsData) do if r.key == "r:hcfarm:fishcasts" then found = r end end
      assert.truthy(found)
      assert.truthy(found.cells.name:find("(experimental)", 1, true))
      br:Select(found.key)
      local quality
      for _, it in ipairs(br.spec.detail(found).items) do if it.text == "Quality" then quality = it.value end end
      assert.truthy(quality and quality:find("experimental: " .. why, 1, true))
      -- Turn off: no question; the row stays, grey
      ns.ShowExplorer(true, "rx")
      br:Select("x:hcfarm:fishcasts")
      br.spec.actions(br:SelectedRow())[1].func()
      assert.is_false(ns.ExperimentalOn("hcfarm:fishcasts"))
      assert.are.equal("Off", br:SelectedRow().cells.status)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("the packs mark exactly the readings with a recorded doubt", function()
    UI.with(function(ctx)
      local want = {}
      if ctx.farmer then
        for _, id in ipairs({ "hcfarm:fishcasts", "hcfarm:fishmissed", "hcfarm:fishrate", "hcfarm:fishwait",
          "hcfarm:fishwaitmax", "hcfarm:fishtime", "hcfarm:standing", "hcfarm:rep" }) do want[id] = true end
      end
      if ctx.charstats then
        for _, id in ipairs({ "hcstats:mp5", "hcstats:mp5cast", "hcstats:mps", "hcstats:mpscast", "hcstats:fsr" }) do
          want[id] = true
        end
      end
      local got = {}
      for _, x in ipairs(ctx.HC:ExperimentalReadings()) do got[x.id] = true end
      assert.are.same(want, got)
      if ctx.farmer then
        assert.truthy(ctx.HC:IsExperimental("hcfarm:repwith"))     -- folded into Reputation gained: follows it
        assert.is_true(ctx.hc.IsOffReading("hcfarm:repwith"))
      end
    end)
  end)

  it("keeps on a reading already on a saved board at the first load with this build, and says so once", function()
    local saved
    UI.with(function(ctx)
      local BM = ctx.hc.BoardModel
      ctx.HC:SetExperimentalOn("hcfarm:fishrate", true)
      local b = BM.Create(nil, { name = "Fish" })
      BM.AddReading(b, "hcfarm:fishrate")
      ctx.env:fire("PLAYER_LOGOUT")
      saved = Env.svCopy(_G.HardCountersSettings)
    end)
    -- as a build before experimental readings left it: no choice, never scanned
    saved.global.experimental, saved.global.experimentalKept, saved.global.experimentalSeen = nil, nil, nil
    UI.with(function(ctx)
      local ns = ctx.hc
      assert.is_true(ns.ExperimentalOn("hcfarm:fishrate"))
      assert.is_true(ns.globalSettings.experimentalKept["hcfarm:fishrate"])
      assert.is_false(ns.ExperimentalOn("hcfarm:fishcasts"))       -- not on a board: off
      -- a pack window's Add tile (HC:AddTile) on a reading still off adds nothing and says where to turn it on
      local said, print = nil, ns.Print
      ns.Print = function(fmt, ...) said = select("#", ...) > 0 and fmt:format(...) or fmt end
      local before = 0
      for _, b in ipairs(ns.BoardModel.Store().list) do before = before + #b.tiles end
      ctx.HC:AddTile("hcfarm:fishcasts")
      local after = 0
      for _, b in ipairs(ns.BoardModel.Store().list) do after = after + #b.tiles end
      ns.Print = print
      assert.are.equal(before, after)
      assert.truthy(said and said:find("experimental and off", 1, true))
      local row
      for _, r in ipairs((function() ns.ShowExplorer(true, "rx"); return ns.ExplorerBrowser.rowsData end)()) do
        if r.key == "x:hcfarm:fishrate" then row = r end
      end
      assert.are.equal("On (kept: on your boards)", row.cells.status)
      local tile
      for _, b in ipairs(ns.BoardModel.Store().list) do
        for _, t in ipairs(b.tiles) do if t.reading == "hcfarm:fishrate" then tile = t end end
      end
      assert.is_true(ns.BoardModel.TileOnHud(tile))
    end, { settings = saved })
  end)
end)
