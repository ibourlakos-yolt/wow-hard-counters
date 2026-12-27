-- Boards, the model (HC-18, TRACKERS_AND_BOARDS §6): presets, first use and migration, tiles, layout, visibility,
-- the comparison line and sparklines. The frames are UI/Boards.lua (load smoke test; seen in game by the user).
local Env = require("env")

--- opts (HC-74): legacyBoards = the settings' boards stay in the shared profile, as 0.2 saved them; known = this
--- character loaded Hard Counters before (it is in HardCountersDB.chars); chars = other characters' settings.
local function boot(settings, opts)
  opts = opts or {}
  Env.BASICS = true
  local sv = {}
  if opts.known then sv.HardCountersDB = { chars = { ["Player-1-00000001"] = { name = "Main", realm = "R" } } } end
  local env = Env.new({ settings = settings, legacyBoards = opts.legacyBoards, chars = opts.chars, sv = sv })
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

local function ids(board)
  local out = {}
  for _, t in ipairs(board.tiles) do
    out[#out + 1] = t.kind == "reading" and (t.reading .. "@" .. t.scope .. ":" .. (t.calc or "-") .. ":" .. t.display .. ":" .. t.size)
      or t.kind
  end
  return out
end

describe("boards", function()
  it("start a new character with its pocket on the HUD and nothing else (2026-12-19), the introduction pending (HC-74)", function()
    local env = boot()
    local M = env.M
    assert.is_false(env.ns.knownCharacter)
    assert.is_true(M.Seed())
    assert.is_false(M.Seed())                         -- once
    local B = M.Store()
    -- (the user: "No other boards; just the pocket one"; 0.4.0 to 0.6 a new character started with none)
    assert.are.equal(1, #B.list)
    local p = B.list[1]
    assert.are.equal("apprentice", p.preset)          -- level 20: levelling
    assert.are.equal("Apprentice's pocket", p.name)
    assert.is_true(p.shown)
    assert.is_true(p.mini)
    assert.same(M.STARTER_POS, p.pos)
    assert.same({ "hc:xpgained@timer:perHour:number:large", "hc:xpgained@timer:toTarget:number:half", "hc:ttcap@timer:-:number:half",
      "hc:gold@timer:perHour:number:half", "hc:net@timer:perHour:number:half" }, ids(p))
    assert.is_true(B.welcome)
    -- at the level cap: the Journeyman's (without Farmer its loot tiles are left out)
    env.game.level = 60
    assert.are.equal("journeyman", M.PocketKey())
    local j = M.Create("journeyman")
    assert.are.equal("Journeyman's pocket", j.name)
    assert.same({ "hc:gold@timer:perHour:number:large", "hc:net@timer:perHour:number:half", "hc:owned@now:-:number:half" }, ids(j))
    -- offered under New board; the old Pocket is not, but is still made by its key (a player from before boards)
    local offered = table.concat(M.PRESET_ORDER, ",")
    assert.truthy(offered:find("apprentice", 1, true))
    assert.truthy(offered:find("journeyman", 1, true))
    assert.is_nil(offered:find("pocket", 1, true))
    assert.are.equal("Pocket", M.Create("pocket").name)
  end)

  it("start a returning character with no boards with its pocket only, in mini mode; a live-number player with the Pocket; Run is a preset", function()
    local env = boot()
    local M = env.M
    env.ns.knownCharacter = true                      -- (it loaded Hard Counters before, with no boards anywhere)
    assert.is_true(M.Seed())
    assert.is_nil(M.Store().welcome)
    assert.is_false(M.Seed())                         -- once
    local list = M.Store().list
    assert.are.equal(1, #list)
    assert.are.equal("Apprentice's pocket", list[1].name)   -- (2026-12-19: the Pocket until then)
    assert.is_true(list[1].mini)
    assert.is_true(list[1].shown)
    assert.is_true(M.UsesTimer(list[1]))
    -- a player of the old live number keeps the Pocket, where the number was
    local old = boot({ liveNumber = { shown = true }, liveNumberPos = { "TOPLEFT", 5, -6 } })
    old.ns.knownCharacter = true
    old.M.Seed()
    local p = old.M.Store().list[1]
    assert.are.equal("Pocket", p.name)
    assert.same({ "TOPLEFT", 5, -6 }, p.pos)
    -- on the board's timer (HC-41): the strip's dot pauses them
    assert.same({ "hc:gold@timer:perHour:number:large", "hc:xpgained@timer:perHour:number:half",
      "hc:net@timer:perHour:number:half" }, ids(p))
    env:enterDungeon()                                -- a run no longer brings a board with it (HC-30)
    assert.are.equal(1, #list)
    local run = M.Create("run")
    assert.are.equal("Farming", run.name)             -- (2026-11-25: it was "Run", the word for a saved stretch)
    assert.is_false(run.shown)                        -- (v8) a new board is not on the HUD unless asked
    assert.is_true(M.Create("pocket", { shown = true }).shown)
    M.Delete(M.Store().list[#M.Store().list].id)
    assert.is_true(M.UsesTimer(run))
    local lev = M.Create("leveling")
    assert.same({ "hc:xpgained@timer:perHour:number:large", "hc:xplevel@now:-:bar:line", "hc:xpgained@timer:toTarget:number:half",
      "hc:rested@now:-:number:half", "hc:xpgained@timer:-:number:half", "hc:gold@timer:perHour:number:half" }, ids(lev))
    -- without Farmer its tiles are left out of the preset
    for _, t in ipairs(run.tiles) do assert.is_nil(t.reading and t.reading:match("^hcfarm")) end
  end)

  it("offer Farming and the Journeyman's pocket with loot at its better price, auction or vendor (0.7.3)", function()
    local M = boot().M
    assert.same({ "hc:gold@timer:perHour:number:large",
      "hc:xpgained@timer:perHour:number:half", "hc:net@timer:perHour:number:half",
      "hcfarm:take@timer:perHour:number:half", "hcfarm:items@timer:-:number:half",
      "hcfarm:auction@timer:perHour:number:half", "hcfarm:vendor@timer:perHour:number:half",
      "hcfarm:value@timer:perHour:number:half", "hc:ttl@timer:-:number:half",
      "hcfarm:bestvalue@timer:-:number:line", "hcfarm:take@timer:-:mix:line" }, ids(M.PRESETS.run))
    assert.same({ "hc:gold@timer:perHour:number:large",
      "hc:net@timer:perHour:number:half", "hc:owned@now:-:number:half",
      "hcfarm:value@timer:perHour:number:half", "hcfarm:rep@timer:perHour:number:half",
      "hcfarm:bestvalue@timer:-:number:line" }, ids(M.PRESETS.journeyman))
    -- AH value/h is the one tile that may be left out (tests/prices_spec.lua makes the board with Farmer, both ways)
    local may = {}
    for _, t in ipairs(M.PRESETS.run.tiles) do if t.optional then may[#may + 1] = t.reading end end
    assert.same({ "hcfarm:auction" }, may)
    assert.same({ "hc:gold@timer:perHour:number:large", "hc:xpgained@timer:perHour:number:half",
      "hc:net@timer:perHour:number:half", "hc:xpgained@timer:toTarget:number:half" }, ids(M.Create("run")))   -- no Farmer here
  end)

  it("leave an optional preset tile out when its reading does not apply as the board is made (0.7.3)", function()
    local env = boot()
    local M, HC = env.M, env.HC
    assert.is_true(HC:Supports("optionalTiles"))
    HC:RegisterPack("TestOptional", { namespace = "to" })
    local yes = false
    local function one() return 1 end
    HC:RegisterReading("to:maybe", { title = "Maybe", scopes = { "now" }, compute = one, applies = function() return yes end })
    HC:RegisterReading("to:always", { title = "Always", scopes = { "now" }, compute = one })
    HC:RegisterBoardPreset("to:b", { name = "Optional", tiles = {
      { reading = "to:maybe", scope = "now", size = "half", optional = true },
      { reading = "to:always", scope = "now", size = "half", optional = true },
      { reading = "to:maybe", scope = "now" },                             -- no flag: made whatever `applies` says
      { reading = "to:always", scope = "now", optional = false },
      { reading = "to:missing", scope = "now", optional = true },          -- not registered: left out as ever
    } })
    local kept = { "to:always@now:-:number:half", "to:maybe@now:-:number:line", "to:always@now:-:number:line" }
    assert.same(kept, ids(M.Create("to:b")))
    -- asked each time a board is made, not when the preset is registered
    yes = true
    table.insert(kept, 1, "to:maybe@now:-:number:half")
    local b = M.Create("to:b")
    assert.same(kept, ids(b))
    yes = false
    assert.are.equal(4, #b.tiles)                                          -- a made board keeps its tiles
    -- the flag stays with the preset: nothing of it is saved
    assert.is_true(M.PRESETS["to:b"].tiles[1].optional)
    for _, t in pairs(M.Store().tiles) do assert.is_nil(t.optional) end
    for _, bad in ipairs({ "yes", 1, {} }) do
      local ok, err = pcall(HC.RegisterBoardPreset, HC, "to:bad", { tiles = { { reading = "to:always", optional = bad } } })
      assert.is_false(ok)
      assert.truthy(tostring(err):find("optional must be true or false", 1, true))
    end
    assert.is_nil(M.PRESETS["to:bad"])
  end)

  it("seed the Run board from the old run panel, once: shown, compact as mini, width, place, headline", function()
    local settings = { runPanel = { compact = true, headline = "hcfarm:netph" },
      windows = { runPanel = { shown = true, width = 320, pos = { "TOPLEFT", 10, -20, "BOTTOMLEFT" }, scale = 1.2 } },
      liveNumber = { shown = false } }
    local env = boot(settings)
    local M = env.M
    M.Seed()
    local run, pocket = M.Store().list[1], M.Store().list[2]
    assert.are.equal("Farming", run.name)
    assert.is_true(run.mini)
    assert.are.equal(320, run.width)
    assert.are.equal(1.2, run.scale)
    assert.same({ "TOPLEFT", 10, -20, "BOTTOMLEFT" }, run.pos)
    local hero = run.tiles[M.HeroIndex(run)]                         -- Farmer's old headline, now Basics'
    assert.are.equal("hc:net", hero.reading)                          -- (HC-51: hc:netph is hc:net per hour)
    assert.are.equal("perHour", hero.calc)
    assert.is_false(pocket.shown)
  end)

  it("put a new tile on the board's timer when the reading can be, else what the reading has", function()
    local env = boot()
    local M = env.M
    local run, pocket = M.Create("run"), M.Create("pocket")
    assert.are.equal("timer", M.DefaultScope(run, "hc:goldph"))
    assert.are.equal("timer", M.DefaultScope(pocket, "hc:goldph"))
    assert.are.equal("now", M.DefaultScope(pocket, "hc:rested"))
    local t = M.AddReading(pocket, "hc:gold")
    assert.are.equal("timer", t.scope)
    assert.are.equal("number", t.display)
    assert.are.equal("line", t.size)
    run.shown, pocket.shown = false, true             -- HC-36: the [+] offers boards on screen first
    assert.are.same({ pocket, run }, M.AddTargets())
    assert.is_nil(M.AddReading(pocket, "nope:x"))
    assert.is_true(M.MoveTile(pocket, #pocket.tiles, -1))
    assert.is_false(M.MoveTile(pocket, 1, -1))
    assert.are.equal("hc:gold", M.RemoveTile(pocket, #pocket.tiles - 1).reading)
  end)

  it("lay tiles out in rows whose heights follow the content, pairing grid tiles", function()
    local env = boot()
    local M = env.M
    local b = M.Create("run")
    local rows, h = M.Layout(b)
    local kinds = {}
    for _, r in ipairs(rows) do kinds[#kinds + 1] = r.kind .. #r.tiles end
    -- the control row first (no tile: drawn by itself), then XP/h+Net, and time to level alone (HC-101 P4: no splits
    -- row; 0.7.3: Gold in's total gave way to Farmer's Take/h, left out here with the rest of Farmer's tiles)
    assert.same({ "run0", "hero1", "grid2", "grid1" }, kinds)
    -- (0.5.0) a header row starts 2 under the top (6 before), and Big is as tall as what it draws
    local sum = M.PAD_HEAD + M.PAD
    for _, r in ipairs(rows) do sum = sum + r.h end
    assert.are.equal(sum, h)
    assert.are.equal(20, rows[1].h)
    local _, h2 = M.Layout(b, { compare = { [1] = true } })
    assert.are.equal(h + M.HEIGHT.compare, h2)
  end)

  -- 0.5.0, the user: "Big half-width" and "Line half-width"; DESIGN §17.16 B2
  it("lay out five sizes: half-width tiles pair whatever their size, Big grows with its extras", function()
    local env = boot()
    local M = env.M
    local b = M.Create(nil, { name = "Five" })
    local function add(size)
      local t = M.AddReading(b, "hc:gold")
      M.SetSize(t, size)
      return t
    end
    add("largeHalf"); add("lineHalf"); add("half"); add("largeHalf"); add("line"); add("lineHalf")
    local rows, h, top = M.Layout(b)
    local got = {}
    for _, r in ipairs(rows) do got[#got + 1] = r.kind .. ":" .. table.concat(r.cells or { r.kind }, "+") .. ":" .. r.h end
    assert.same({ "run:run:20", "grid:heroHalf+rowHalf:46", "grid:grid+heroHalf:46", "row:row:18", "grid:rowHalf:18" }, got)
    assert.are.equal(M.PAD_HEAD, top)                                -- a header: 2 above it
    local sum = M.PAD_HEAD + M.PAD
    for _, r in ipairs(rows) do sum = sum + r.h end
    assert.are.equal(sum, h)
    -- the hero is the first Big of either width
    assert.are.equal(1, M.HeroIndex(b))
    -- Big: 46, +15 with a sparkline drawn (a flow), +14 with the comparison
    local big = M.Create(nil, { name = "Big" })
    local t = M.AddReading(big, "hc:gold")
    M.SetSize(t, "large")
    assert.is_true(M.HasExtra(t, "sparkline"))
    local r1 = M.Layout(big)
    local hero
    for _, r in ipairs(r1) do if r.kind == "hero" then hero = r end end
    assert.are.equal(M.HEIGHT.hero + (M.DrawsSpark(t) and M.HEIGHT.spark or 0), hero.h)
    -- Big, half width takes no extras; the trend badge fits any number tile on per hour
    local th = add("largeHalf")
    assert.is_nil(rawget(th, "extras"))
    M.SetCalc(th, "perHour")
    assert.is_true(M.TrendBadgeFits(th))
  end)

  it("keep a board's look: opacity, background, colours; a fade is half of the board's opacity, once", function()
    local env = boot()
    local M = env.M
    local b = M.Create("pocket", { shown = true })
    assert.are.equal(1, M.BoardAlpha(b))
    M.SetAlpha(b, 0.6)
    assert.are.equal(0.6, b.alpha)
    b.show.combat = "fade"
    b.show.mouseoverFade = true
    assert.same({ true, 0.3 }, { M.Visibility(b, { combat = true }) })    -- both rules: still half, not a quarter
    M.SetAlpha(b, 0.05)
    assert.are.equal(M.ALPHA_MIN, b.alpha)
    M.SetAlpha(b, 1)
    assert.is_nil(b.alpha)                                               -- the default is stored as nil
    M.SetBackground(b, "blue", 0.5)
    assert.are.same({ 0.03, 0.06, 0.14 }, b.bg)
    assert.are.equal("blue", M.BgKey(b))
    assert.are.same({ 0.03, 0.06, 0.14, 0.5 }, { M.BoardBg(b) })
    M.SetBackground(b, "slate", 0.72)
    assert.is_nil(b.bg)
    assert.is_nil(b.bgAlpha)
    -- a value colour: the tile's own, else the board's, else white (0.7.4: and its alpha)
    local t = b.tiles[1]
    assert.are.same({ 1, 1, 1, 1 }, { M.TileColor(t, b) })
    M.SetValueColor(b, "gold")
    assert.are.same({ 1, 0.82, 0, 1 }, { M.TileColor(t, b) })
    M.SetTileColor(t, "teal")
    assert.are.equal("teal", M.TileColorKey(t))
    assert.are.same({ 0.3, 0.9, 0.8, 1 }, { M.TileColor(t, b) })
    -- a copy keeps the look; Reset look drops it
    M.SetAlpha(b, 0.5)
    local c = M.Duplicate(b, "Copy")
    assert.are.equal(0.5, c.alpha)
    assert.are.equal("gold", c.valueColor)
    assert.are.equal("teal", M.TileColorKey(c.tiles[1]))
    M.ResetLook(b)
    assert.is_nil(b.alpha)
    assert.is_nil(b.valueColor)
  end)

  -- 0.7.4, the user: "make sure the player can choose very specific colouring using color picker ...; keep the option
  -- for transparency open also"
  it("take a colour as a name or as { r, g, b, a }, and as hex both ways", function()
    local env = boot()
    local M = env.M
    assert.are.same({ 1, 0.82, 0, 1 }, { M.Color("gold") })
    assert.are.same({ 0.2, 0.4, 0.8, 1 }, { M.Color({ 0.2, 0.4, 0.8 }) })
    assert.are.same({ 0.2, 0.4, 0.8, 0.5 }, { M.Color({ 0.2, 0.4, 0.8, 0.5 }) })
    for _, bad in ipairs({ "mauve", 7, true, {}, { 1, 1 }, { "1", 1, 1 } }) do
      assert.is_nil((M.Color(bad)))
      assert.is_nil(M.ColorKey(bad))
      assert.is_nil(M.ColorValue(bad))
      assert.is_nil(M.ColorToHex(bad))
      assert.are.equal("", M.ColorText(bad))
    end
    assert.is_nil((M.Color(nil)))
    -- what is kept: clamped, three decimals, no alpha when solid, a new table; a named colour goes by its name
    local mine = { 0.12345, 2, -1, 1 }
    local kept = M.ColorValue(mine)
    assert.are.same({ 0.123, 1, 0 }, kept)
    assert.are_not.equal(mine, kept)
    assert.are.same({ 0.123, 1, 0, 0 }, M.ColorValue({ 0.12345, 1, 0, 0 }))      -- (alpha 0 is an alpha)
    assert.are.equal("gold", M.ColorValue({ 1, 0.82, 0 }))
    assert.are.equal("gold", M.ColorKey({ 1, 0.82, 0, 1 }))
    assert.is_nil(M.ColorKey({ 1, 0.82, 0, 0.5 }))                               -- see-through gold is a colour of its own
    -- in words
    assert.are.equal("Gold", M.ColorText("gold"))
    assert.are.equal("#3366cc", M.ColorText({ 0.2, 0.4, 0.8 }))
    assert.are.equal("#3366cc 60%", M.ColorText({ 0.2, 0.4, 0.8, 0.6 }))
    -- hex
    assert.are.same({ 0.2, 0.4, 0.8 }, M.HexToColor("#3366CC"))
    assert.are.same({ 0.2, 0.4, 0.8 }, M.HexToColor(" 3366cc "))
    assert.are.same({ 0.2, 0.4, 0.8 }, M.HexToColor("3366ccff"))
    assert.are.same({ 0.2, 0.4, 0.8, 0.6 }, M.HexToColor("3366cc99"))
    assert.are.same({ 0.2, 0.4, 0.8, 0 }, M.HexToColor("3366cc00"))
    for _, bad in ipairs({ "", "#", "36c", "3366c", "3366ccf", "3366cg", "##3366cc", "gold", 336699 }) do
      assert.is_nil(M.HexToColor(bad))
    end
    assert.is_nil(M.HexToColor(nil))
    assert.are.equal("ffd100", M.ColorToHex("gold"))
    assert.are.equal("3366cc", M.ColorToHex({ 0.2, 0.4, 0.8, 0.6 }))
    assert.are.equal("3366cc99", M.ColorToHex({ 0.2, 0.4, 0.8, 0.6 }, true))
    assert.are.equal("3366cc", M.ColorToHex({ 0.2, 0.4, 0.8 }, true))
    for n = 0, 255 do                                                            -- three decimals lose no byte
      local hex = string.format("%02x%02x%02x", n, 255 - n, 7)
      assert.are.equal(hex, M.ColorToHex(M.HexToColor(hex)))
    end
  end)

  it("colour a tile's name and its number apart, on the board and on the tile; copies carry both and share no table", function()
    local env = boot()
    local M = env.M
    assert.is_true(env.HC:Supports("boardColors"))
    local b = M.Create("pocket", { shown = true })
    local t, other = b.tiles[1], b.tiles[2]
    assert.is_nil((M.LabelColor(t, b)))                              -- neither sets one: the ground's faint grey
    assert.is_nil((M.LabelColor(nil, b)))
    M.SetLabelColor(b, { 0.2, 0.4, 0.8, 0.5 })
    M.SetValueColor(b, { 0.1, 0.2, 0.3 })
    assert.are.same({ 0.2, 0.4, 0.8, 0.5 }, { M.LabelColor(t, b) })
    assert.are.same({ 0.2, 0.4, 0.8, 0.5 }, { M.LabelColor(nil, b) })   -- (the strip of a board with no tile)
    assert.are.same({ 0.1, 0.2, 0.3, 1 }, { M.TileColor(t, b) })
    -- the tile's own, on its placement: the collection's tile keeps none
    M.SetTileLabelColor(t, "red")
    M.SetTileColor(t, { 0.5, 0.6, 0.7, 0.8 })
    assert.are.same({ 1, 0.38, 0.38, 1 }, { M.LabelColor(t, b) })
    assert.are.same({ 0.5, 0.6, 0.7, 0.8 }, { M.TileColor(t, b) })
    assert.are.equal("red", rawget(t, "labelColor"))
    assert.is_nil(M.TileOf(t).labelColor)
    assert.is_nil(M.TileOf(t).color)
    assert.are.same({ 0.2, 0.4, 0.8, 0.5 }, { M.LabelColor(other, b) })
    M.SetTileLabelColor(t, { 0.9, 0.8, 0.7 })
    -- the caller's table is not kept
    local picked = { 0.3, 0.3, 0.3 }
    M.SetTileLabelColor(other, picked)
    picked[1] = 1
    assert.are.same({ 0.3, 0.3, 0.3 }, M.TileLabelColorKey(other))
    -- Duplicate, a preset of the player's and a board made from it, Copy to board: the same colours, their own tables
    local dup = M.Duplicate(b, "Copy")
    assert.is_nil(dup.pos)                                           -- (0.7.4) no place yet: it finds a free spot
    local key = M.SaveAsPreset(b, "Mine")
    local p = M.UserPreset(key)
    local made, again = M.Create(key), M.Create(key)
    local copy = M.CopyTo(b, 1, dup)
    for _, x in ipairs({ dup, p, made, again }) do
      assert.are.same({ 0.2, 0.4, 0.8, 0.5 }, x.labelColor)
      assert.are.same({ 0.1, 0.2, 0.3 }, x.valueColor)
      assert.are_not.equal(b.labelColor, x.labelColor)
      assert.are_not.equal(b.valueColor, x.valueColor)
      assert.are.same({ 0.9, 0.8, 0.7 }, M.TileLabelColorKey(x.tiles[1]))
      assert.are.same({ 0.5, 0.6, 0.7, 0.8 }, M.TileColorKey(x.tiles[1]))
      assert.are_not.equal(M.TileLabelColorKey(t), M.TileLabelColorKey(x.tiles[1]))
      assert.are_not.equal(M.TileColorKey(t), M.TileColorKey(x.tiles[1]))
    end
    assert.are_not.equal(M.TileColorKey(made.tiles[1]), M.TileColorKey(again.tiles[1]))
    assert.are_not.equal(M.TileLabelColorKey(p.tiles[1]), M.TileLabelColorKey(made.tiles[1]))
    assert.are_not.equal(p.labelColor, made.labelColor)
    assert.are.same({ 0.9, 0.8, 0.7 }, M.TileLabelColorKey(copy))
    assert.are_not.equal(M.TileLabelColorKey(t), M.TileLabelColorKey(copy))
    assert.are_not.equal(M.TileColorKey(t), M.TileColorKey(copy))
    -- moved: the same tile, its colours with it
    local moved = M.MoveTo(b, 1, again)
    assert.are.same({ 0.9, 0.8, 0.7 }, M.TileLabelColorKey(moved))
    assert.are.same({ 0.5, 0.6, 0.7, 0.8 }, M.TileColorKey(moved))
    -- back to the board's, then the board back to none
    M.SetTileLabelColor(moved, nil)
    assert.is_nil(M.TileLabelColorKey(moved))
    M.SetValueColor(b, { 1, 1, 1 })
    assert.is_nil(b.valueColor)                                      -- white is the default, stored as nil
    M.SetValueColor(b, { 1, 1, 1, 0.5 })
    assert.are.same({ 1, 1, 1, 0.5 }, b.valueColor)
    M.ResetLook(b)
    assert.is_nil(b.valueColor)
    assert.is_nil(b.labelColor)
    assert.are.equal(1, b.scale)
  end)

  it("read a pack's preset with a name colour, colours as tables and the minified view", function()
    local env = boot()
    local M, HC = env.M, env.HC
    HC:RegisterPack("TestColours", { namespace = "tc" })
    local def = { name = "Colours", mini = true, fold = "name", labelColor = { 0.2, 0.4, 0.8 }, valueColor = { 0.1, 0.2, 0.3, 0.4 },
      tiles = { { reading = "hc:gold", color = { 0.5, 0.5, 0.6 }, labelColor = "teal" }, { reading = "hc:net" } } }
    HC:RegisterBoardPreset("tc:b", def)
    def.tiles[1].color[1] = 1                                        -- the preset keeps a copy
    local b = M.Create("tc:b")
    assert.are.same({ 0.2, 0.4, 0.8 }, b.labelColor)
    assert.are.same({ 0.1, 0.2, 0.3, 0.4 }, b.valueColor)
    assert.are.equal("minified", M.BoardView(b))
    assert.are.same({ 0.5, 0.5, 0.6 }, M.TileColorKey(b.tiles[1]))
    assert.are.equal("teal", M.TileLabelColorKey(b.tiles[1]))
    assert.is_nil(M.TileLabelColorKey(b.tiles[2]))
    for _, field in ipairs({ "color", "labelColor" }) do
      local ok, err = pcall(HC.RegisterBoardPreset, HC, "tc:bad", { tiles = { { reading = "hc:gold", [field] = "mauve" } } })
      assert.is_false(ok)
      assert.truthy(tostring(err):find("unknown " .. field, 1, true))
    end
    assert.is_nil(M.PRESETS["tc:bad"])
  end)

  -- 0.7.4, the user: "let's call that a synopsis view and create a minified view where only the board title appears"
  it("have three views; a board saved in mini mode is in the synopsis, copies keep the view", function()
    local env = boot()
    local M = env.M
    assert.is_true(env.HC:Supports("boardViews"))
    assert.are.equal("full", M.BoardView({}))
    assert.are.equal("synopsis", M.BoardView({ mini = true }))       -- as every board saved before 0.7.4
    assert.are.equal("full", M.BoardView({ mini = false, fold = "name" }))
    local b = M.Create("run")
    assert.are.equal("full", M.BoardView(b))
    for _, view in ipairs(M.VIEWS) do
      assert.are.equal("string", type(M.VIEW_NAME[view]))
      assert.are.equal(view, M.SetView(b, view))
      assert.are.equal(view, M.BoardView(b))
      assert.are.equal(view ~= "full", b.mini)                       -- the folded flag, as its other readers know it
      assert.are.equal(view, M.BoardView(M.Duplicate(b)))
      local key = M.SaveAsPreset(b)
      assert.are.equal(view, M.BoardView(M.UserPreset(key)))
      assert.are.equal(view, M.BoardView(M.Create(key)))
    end
    assert.are.equal("full", M.SetView(b, "sideways"))               -- an unknown view is the full board
    assert.is_false(b.mini)
    assert.is_nil(b.fold)
    M.SetView(b, nil)
    assert.are.equal("full", M.BoardView(b))
  end)

  it("say no scope for a reading with one scope, and offer none to choose (0.7.4)", function()
    local env = boot()
    local M = env.M
    local b = M.Create(nil, { name = "Stats" })
    local one = M.AddReading(b, "hc:rested")                         -- `now` only
    local two = M.AddReading(b, "hc:owned", nil, "now")              -- `now` beside others: the word tells them apart
    assert.are.equal("Rested XP", M.TileLabel(one, b))
    assert.are.equal("Gold owned \194\183 now", M.TileLabel(two, b))
    one.who = "account"                                              -- whose it is still shows
    assert.are.equal("Rested XP \194\183 account", M.TileLabel(one, b))
    assert.is_false(M.HasScopeChoice(one, b))
    assert.is_true(M.HasScopeChoice(two, b))
    -- a reading whose pack isn't loaded: as before
    local gone = { kind = "reading", reading = "nope:x", scope = "now" }
    assert.truthy(M.TileLabel(gone, b):find("\194\183 now", 1, true))
    assert.is_false(M.HasScopeChoice(gone, b))
  end)

  it("move a tile to the top or the bottom", function()
    local env = boot()
    local M = env.M
    local b = M.Create("pocket")
    local first, last = b.tiles[1], b.tiles[#b.tiles]
    assert.is_true(M.MoveTileTo(b, #b.tiles, "top"))
    assert.are.equal(last, b.tiles[1])
    assert.are.equal(first, b.tiles[2])
    assert.is_true(M.MoveTileTo(b, 1, "bottom"))
    assert.are.equal(last, b.tiles[#b.tiles])
    assert.is_false(M.MoveTileTo(b, #b.tiles, "bottom"))
  end)

  it("decide visibility: combat, instances, run only, mouse-over fade; edit mode shows everything", function()
    local env = boot()
    local M = env.M
    local b = M.Create("pocket", { shown = true })
    assert.same({ true, 1 }, { M.Visibility(b, {}) })
    b.show.combat = "fade"
    assert.same({ true, 0.5 }, { M.Visibility(b, { combat = true }) })   -- (0.5.0) half of its opacity
    b.show.combat = "hide"
    assert.same({ false, 1, "combat" }, { M.Visibility(b, { combat = true }) })   -- (HC-68: and why)
    assert.same({ true, 1 }, { M.Visibility(b, { combat = true, editing = true }) })
    b.show.instance = "hide"
    assert.is_false((M.Visibility(b, { instance = true })))
    b.show.runOnly = true
    assert.is_false((M.Visibility(b, {})))
    assert.is_true((M.Visibility(b, { runOpen = true })))
    b.show.mouseoverFade = true
    assert.same({ true, 0.5 }, { M.Visibility(b, { runOpen = true }) })
    assert.same({ true, 1 }, { M.Visibility(b, { runOpen = true, mouseOver = true }) })
    b.shown = false
    assert.is_false((M.Visibility(b, { editing = true })))
    assert.are.equal(0.5, M.TickRate(b, true))         -- its clock runs: twice a second
    assert.are.equal(5, M.TickRate(b, false))
    local plain = M.Create(nil)
    M.AddReading(plain, "hc:rested")                    -- `now` only: no clock
    assert.are.equal(5, M.TickRate(plain, true))
  end)

  it("grey scopes that need history, and offer them once history is on", function()
    local env = boot()
    local M = env.M
    local t = { kind = "reading", reading = "hc:goldph", scope = "session", style = "row" }
    local by = {}
    for _, c in ipairs(M.ScopeChoices(t)) do by[c.scope] = c.ok end
    assert.is_true(by.run)
    assert.is_true(by.session)
    assert.is_false(by.today)
    env.HC:SetTrackerHistory("hc:goldph", "daily")
    for _, c in ipairs(M.ScopeChoices(t)) do by[c.scope] = c.ok end
    assert.is_true(by.today)
    assert.is_true(by.week)
  end)

  it("compare the hero with this zone's past runs, from three runs on", function()
    local env = boot()
    local M, HC = env.M, env.HC
    for i = 1, 3 do                                   -- (HC-101 P4) three dungeon runs, each kept as a bookmark
      env:enterDungeon(100036)
      HC:Emit("hc:money.in", i * 1000, "none", 100036)
      env:advance(3600)
      env:leaveDungeon()
      if i == 2 then assert.is_nil(M.ZoneAverage("hc:goldph", 100036)) end
    end
    assert.are.equal(3, #HC:Bookmarks({ src = "instance" }))
    local avg, n = M.ZoneAverage("hc:goldph", 100036)
    assert.are.equal(3, n)
    assert.are.equal(2000, avg)
    assert.is_nil(M.ZoneAverage("hc:goldph", 1429))
    local text, pct = M.CompareText(2360, avg)
    assert.are.equal(18, math.floor(pct + 0.5))
    assert.truthy(text:find("%+18%%"))
    assert.truthy(text:find("vs your average here"))
    assert.is_nil(M.CompareText(nil, avg))
  end)

  it("draw sparklines from the in-memory rate window, and labels with the scope", function()
    local env = boot()
    local M, HC = env.M, env.HC
    for k = 1, 4 do
      HC:Emit("hc:money.in", k * 100, "none", 1429)
      env:advance(60)
    end
    local vals = M.Sparkline("hc:goldph", 5, 60)
    assert.same({ 100, 200, 300, 400, 0 }, vals)      -- oldest first; the minute now running is empty
    assert.same({ 3, 5, 8, 10, 1 }, M.SparkHeights(vals, 10))
    assert.is_nil(M.Sparkline("hc:rested", 5, 60))    -- computed: no counter, no sparkline
    assert.are.equal("Gold/h \194\183 session", M.TileLabel({ kind = "reading", reading = "hc:goldph", scope = "session" }))
    local _, text, _, state = M.TileValue({ kind = "reading", reading = "hcfarm:best", scope = "run" })
    assert.are.equal("needs hcfarm", text)
    assert.are.equal("missing", state)
  end)
end)


-- DESIGN §16.8, HC-41: the board is the clock. One window per board and character; tiles on the board's timer read it.
describe("the board's timer", function()
  local function relog(env, opts)
    opts = opts or {}
    env:fire("PLAYER_LOGOUT")
    local sv = { HardCountersDB = Env.svCopy(env.sv.HardCountersDB) }
    Env.BASICS = true
    local r = Env.new({ t = env.t + (opts.offline or 0), guid = opts.guid or env.guid, sv = sv, settings = Env.svCopy(env.ns.settings),
      chars = Env.svCopy(env.chars), global = Env.svCopy(env.global) })
    r.game = env.game
    r:boot({ reload = opts.reload })
    Env.BASICS = nil
    local ns = r.ns
    ns.AddSlash = function() end
    ns.AddOptions = function() end
    for _, f in ipairs({ "UI/Widgets.lua", "UI/BoardModel.lua" }) do
      assert(loadfile(Env.ROOT .. "/" .. f))("HardCounters", ns)
    end
    r.M = ns.BoardModel
    return r
  end

  it("starts with the board's first tile on it; every tile reads the board's whole period; labels lose the clock", function()
    local env = boot()
    local M, HC = env.M, env.HC
    local b = M.Create(nil, { name = "Mine" })
    assert.is_nil((M.BoardState(b)))                   -- no tile on its timer: no clock
    HC:Emit("hc:money.in", 5000, "none", 1429)        -- before the board's window: not in it
    local gold = M.AddReading(b, "hc:gold")
    assert.are.equal(0, (M.TileValue(gold, b)))       -- a number at once, never "-"
    HC:Emit("hc:money.in", 100, "none", 1429)
    env:advance(120)
    local rate = M.AddReading(b, "hc:goldph")         -- placed two minutes later: the board's period all the same
    HC:Emit("hc:money.in", 60, "none", 1429)
    env:advance(60)
    assert.are.equal(160, (M.TileValue(gold, b)))
    assert.are.equal(3200, (M.TileValue(rate)))       -- 160 in the board's 180 s (the board found by a scan)
    assert.are.equal("Gold in", M.TileLabel(gold, b))
    assert.are.equal("Gold/h", M.TileLabel(rate, b))
    local st, active = M.BoardState(b)
    assert.are.equal("running", st)
    assert.are.equal(180, active)
    assert.is_false(HC:IsInRun())                     -- no dungeon run, and nothing kept
    assert.are.equal(0, #HC:Bookmarks())
    -- one window for the board, watching every counter with its members
    local w = M.TileWindow(gold, b)
    assert.are.equal(w, M.TileWindow(rate, b))
    assert.is_true(w.board)
    assert.is_nil(w.ids)
    assert.is_nil(w.noBy)
    assert.truthy(env.sv.HardCountersDB.windows["b" .. b.wid .. "@" .. env.guid])
    assert.is_nil(M.TileWindow({ kind = "reading", reading = "hc:gold", scope = "session" }, b))
    assert.are.equal("Gold in \194\183 session", M.TileLabel({ kind = "reading", reading = "hc:gold", scope = "session" }, b))
  end)

  it("pause, stop, start and reset act on every tile of the board together", function()
    local env = boot()
    local M, HC = env.M, env.HC
    local b = M.Create(nil, { name = "Mine" })
    local a, c = M.AddReading(b, "hc:gold"), M.AddReading(b, "hc:xpgained")
    local other = M.AddReading(M.Create(nil, { name = "Other" }), "hc:gold")
    HC:Emit("hc:money.in", 10, "none", 1429)
    M.ControlAll(b, "pause")
    assert.are.equal("paused", (M.BoardState(b)))
    HC:Emit("hc:money.in", 5, "none", 1429)
    HC:Emit("hc:xp", 9, "none", 1429)
    assert.are.equal(10, (M.TileValue(a, b)))
    assert.are.equal(0, (M.TileValue(c, b)))
    assert.are.equal(15, (M.TileValue(other)))        -- another board: its own timer
    M.ControlAll(b, "start")                          -- resume: carries on
    HC:Emit("hc:money.in", 1, "none", 1429)
    assert.are.equal(11, (M.TileValue(a, b)))
    M.ControlAll(b, "stop")                           -- frozen
    HC:Emit("hc:money.in", 100, "none", 1429)
    assert.are.equal(11, (M.TileValue(a, b)))
    assert.are.equal("stopped", (M.BoardState(b)))
    M.ControlAll(b, "start")                          -- after a stop: a new period from zero
    assert.are.equal(0, (M.TileValue(a, b)))
    HC:Emit("hc:money.in", 2, "none", 1429)
    assert.is_nil(M.ControlAll(b, "reset"))           -- under 5 active minutes: no record
    assert.are.equal(0, (M.TileValue(a, b)))
    assert.are.equal("running", (M.BoardState(b)))
    assert.are.equal(118, (M.TileValue(other)))
    assert.are.equal(0, #HC:Bookmarks())
  end)

  it("bookmark this: one record of every counter for the board, also for the period a stop ended; never by itself", function()
    local env = boot()
    local M, HC = env.M, env.HC
    local b = M.Create(nil, { name = "Farm" })
    M.AddReading(b, "hc:goldph")
    HC:Emit("hc:money.in", 500, "none", 1429)
    env:advance(200)
    assert.is_nil(M.BoardSavable(b))
    assert.is_nil(M.SaveBoard(b))
    M.ControlAll(b, "reset")                          -- too short: nothing kept
    HC:Emit("hc:money.in", 1000, "none", 1429)
    HC:Emit("hc:xp", 70, "none", 1429)                -- no tile shows XP: the record has it anyway
    env:advance(600)
    assert.are.equal("now", M.BoardSavable(b))
    M.ControlAll(b, "stop")
    M.ControlAll(b, "start")                          -- a new period: the one that ended can still be saved
    assert.are.equal(0, #HC:Bookmarks())
    assert.are.equal("prev", M.BoardSavable(b))
    local id = M.SaveBoard(b)
    local rec = HC:GetBookmark(id)
    assert.are.equal("Farm", rec.label)
    assert.are.equal("board", rec.src)
    assert.is_nil(rec.partial)
    assert.are.equal(1000, rec.deltas["hc:money.in"].sum)
    assert.are.equal(70, rec.deltas["hc:xp"].sum)
    assert.are.equal(600, rec.activeSeconds)
    assert.are.equal(1429, rec.mainZone)
    assert.is_nil(M.BoardSavable(b))                  -- saved once
    local Wd = env.ns.Widgets
    assert.are.equal(6000, (Wd.RecordReading(env.ns.readings["hc:goldph"], rec)))
    assert.are.equal(70, (Wd.RecordReading(env.ns.readings["hc:xpgained"], rec)))
    -- reset with 5 active minutes saves the period it ends, once, and starts from zero
    HC:Emit("hc:money.in", 300, "none", 1429)
    env:advance(400)
    local id2 = M.ControlAll(b, "reset")
    assert.are.equal(2, #HC:Bookmarks())
    assert.are.equal(300, HC:GetBookmark(id2).deltas["hc:money.in"].sum)
    assert.are.equal(400, HC:GetBookmark(id2).activeSeconds)
    assert.are.equal(0, env.ns.Win.Total(M.BoardWindow(b), "hc:money.in"))   -- from zero again
  end)

  it("moves a tile to another board, where it shows that board's whole period; or to a new board of its own", function()
    local env = boot()
    local M, HC = env.M, env.HC
    local old = M.Create(nil, { name = "Old" })
    M.AddReading(old, "hc:xpgained")
    HC:Emit("hc:money.in", 100, "none", 1429)
    HC:Emit("hc:money.in", 7, "quest", 1429)
    env:advance(300)
    local new = M.Create(nil, { name = "New" })
    local gold = M.AddReading(new, "hc:gold")
    local from = M.AddReading(new, "hc:goldfrom", nil, nil, "quest")   -- a member of a small dimension
    HC:Emit("hc:money.in", 20, "none", 1429)
    HC:Emit("hc:money.in", 3, "quest", 1429)
    assert.are.equal(23, (M.TileValue(gold, new)))
    assert.are.equal(3, (M.TileValue(from, new)))
    assert.are.same({ old }, M.MoveTargets(new))
    local t, on = M.MoveTo(new, 1, old)
    assert.are.equal(gold, t)
    assert.are.equal(old, on)
    assert.are.equal(130, (M.TileValue(gold, old)))   -- the old board's whole period, at once
    M.MoveTo(new, 1, old)
    assert.are.equal(10, (M.TileValue(from, old)))    -- its member too: small dimensions are in the base
    assert.are.equal(0, #new.tiles)
    assert.are.equal(3, #old.tiles)
    -- to a new board: named after the tile, on the HUD when its old board is, running from zero
    local _, own = M.MoveTo(old, 2, nil)
    assert.are.equal("Gold in", own.name)
    assert.are.equal(old.shown, own.shown)
    assert.are.equal(0, (M.TileValue(gold, own)))
    assert.are.equal("running", (M.BoardState(own)))
    M.ControlAll(own, "pause")                         -- pausing it pauses that one tile only
    HC:Emit("hc:money.in", 1, "quest", 1429)
    assert.are.equal(0, (M.TileValue(gold, own)))
    assert.are.equal(11, (M.TileValue(from, old)))
    assert.is_nil(M.MoveTo(old, 1, old))
  end)

  it("draws the control row by itself on a board with a tile on its timer; the old kind of tile goes", function()
    local env = boot({ boards = { list = { { id = "b1", name = "Old run", shown = true, mini = false, width = 260,
      show = {}, tiles = { { kind = "run" }, { kind = "reading", reading = "hc:gold", scope = "run", style = "row", wid = 4 } } } },
      nextId = 2, seeded = true } })
    local M = env.M
    local b = M.Store().list[1]
    assert.are.equal(1, #b.tiles)                      -- the control-row tile went, at the profile's first use
    assert.is_nil(b.tiles[1].wid)                      -- and the tile's own window
    assert.are.equal(10, M.Store().v)                  -- (and on to v10, HC-67, HC-73, HC-91, HC-101 P4)
    local rows = M.Layout(b)
    assert.are.equal("run", rows[1].kind)
    assert.are.equal(0, #rows[1].tiles)
    assert.are.equal("row", M.Layout(b, { noControls = true })[1].kind)   -- a mini board's flyout
    b.tiles[1].scope = "session"
    assert.are.equal("row", M.Layout(b)[1].kind)       -- nothing on the timer: no control row
    assert.are.equal("reading", M.Create("run").tiles[1].kind)          -- the preset has no such tile
  end)

  it("survives /reload and logout: the board carries on at the next login, without the time offline", function()
    local env = boot()
    local M, HC = env.M, env.HC
    local b = M.Create(nil, { name = "Mine" })
    M.AddReading(b, "hc:gold")
    HC:Emit("hc:money.in", 40, "none", 1429)
    env:advance(100)
    local r = relog(env, { reload = true })
    local b2 = r.M.Store().list[#r.M.Store().list]
    assert.are.equal(b.wid, b2.wid)
    assert.are.equal(40, (r.M.TileValue(b2.tiles[1], b2)))
    r.HC:Emit("hc:money.in", 2, "none", 1429)
    r:advance(50)
    local l = relog(r, { offline = 9000 })
    local b3 = l.M.Store().list[#l.M.Store().list]
    local w = l.M.BoardWindow(b3)
    assert.are.equal("running", w.state)
    assert.is_true(l.ns.Win.Counting(w))
    assert.are.equal(42, (l.M.TileValue(b3.tiles[1], b3)))
    assert.are.equal(150, l.ns.Win.Elapsed(w))
    l.HC:Emit("hc:money.in", 8, "none", 1429)
    l:advance(30)
    assert.are.equal(50, (l.M.TileValue(b3.tiles[1], b3)))
    assert.are.equal(180, l.ns.Win.Active(w))
  end)

  it("is per character (HC-74): an alt has its own boards and copies the main's; the copy has its own timer", function()
    local env = boot()
    local M, HC = env.M, env.HC
    local b = M.Create(nil, { name = "Mine" })
    M.AddReading(b, "hc:gold")
    HC:Emit("hc:money.in", 40, "none", 1429)
    env:advance(100)
    local alt = relog(env, { guid = "Player-1-00000002", offline = 60 })
    assert.is_false(alt.ns.knownCharacter)            -- a new character: none of the main's boards
    assert.are.equal(0, #alt.M.Store().list)
    -- the main's board, to copy: its own tiles and a fresh timer on the alt
    local from
    for _, o in ipairs(alt.M.OtherBoards()) do if o.key == "Player-1-00000001" then from = o end end
    assert.truthy(from)
    assert.are.equal("Mine", from.boards[1].name)
    local ba = alt.M.Duplicate(from.boards[1], nil, from.store)
    assert.are.equal("Mine", ba.name)
    assert.are.equal(1, #ba.tiles)
    assert.are.equal("hc:gold", ba.tiles[1].reading)
    assert.is_true(alt.M.IsPlacement(ba.tiles[1]))
    assert.are_not.equal(b.wid, ba.wid)
    ba.tiles[1].name = "Alt gold"                       -- adjusting the copy leaves the main's alone
    assert.is_nil(from.store.tiles[rawget(from.boards[1].tiles[1], "ref")].name)
    alt.M.BoardWindows(ba)                              -- (drawn at once in game: its timer starts)
    alt.HC:Emit("hc:money.in", 7, "none", 1429)
    alt:advance(500)
    assert.are.equal(7, (alt.M.TileValue(ba.tiles[1], ba)))
    local main = relog(alt, { guid = "Player-1-00000001", offline = 60 })
    assert.is_true(main.ns.knownCharacter)
    assert.are.equal(1, #main.M.Store().list)         -- the main's own boards, as they were
    local bm = main.M.Store().list[1]
    assert.are.equal("Mine", bm.name)
    assert.are.equal(40, (main.M.TileValue(bm.tiles[1], bm)))
    assert.are.equal(100, main.ns.Win.Elapsed(main.M.BoardWindow(bm)))   -- the alt's session is not on its clock
    main.M.RemoveTile(bm, 1)                          -- a tile owns no window: the board's stays
    assert.truthy(main.sv.HardCountersDB.windows["b" .. b.wid .. "@Player-1-00000001"])
    main.M.Delete(bm.id)
    for k in pairs(main.sv.HardCountersDB.windows) do assert.is_nil(tostring(k):match("^b" .. b.wid .. "@")) end
    assert.are.equal(1, #main.M.OtherBoards()[1].boards)    -- the alt's copy stays the alt's
  end)

  it("copies 0.2's shared boards to a returning character once, timers and all; a new character only sees them (HC-74)", function()
    local shared = { boards = { v = 7, nextId = 3, seeded = true, nextTile = 1, tileOrder = { "t1" },
      tiles = { t1 = { kind = "reading", reading = "hc:gold", scope = "run", follow = true, display = "number", id = "t1" } },
      presets = { list = { { key = "user:1", name = "Mine", tiles = {} } }, next = 2 },
      list = { { id = "b1", name = "Farm", wid = 5, shown = true, show = {}, tiles = { { ref = "t1", size = "large" } } } } } }
    -- a returning character: a copy of its own, the same timer number; the shared boards stay for the others
    local env = boot(Env.svCopy(shared), { legacyBoards = true, known = true })
    local M, ns = env.M, env.ns
    assert.is_true(ns.knownCharacter)
    local B = M.Store()
    assert.is_true(B.fromShared)
    assert.are.equal("Farm", B.list[1].name)
    assert.are.equal(5, B.list[1].wid)
    assert.are.equal("hc:gold", B.list[1].tiles[1].reading)
    assert.are_not.equal(ns.settings.boards, B)
    assert.are.equal("Farm", ns.settings.boards.list[1].name)
    assert.is_false(M.Seed())                         -- seeded already: no Leveling board on top
    -- your presets are the account's: moved out of the shared boards, kept for every character
    assert.are.equal("Mine", M.UserPresets()[1].name)
    assert.is_nil(ns.settings.boards.presets)
    assert.is_nil(B.presets)
    -- deleting the copy: only this character's window, the shared boards still use number 5
    ns.SV.windows = ns.SV.windows or {}
    ns.SV.windows["b5@Player-1-00000009"] = { char = "Player-1-00000009" }
    assert.is_true(M.WidElsewhere(5))
    M.Delete(B.list[1].id)
    assert.truthy(ns.SV.windows["b5@Player-1-00000009"])
    -- a new character: its own (empty) store; the shared boards are a source to copy, last in the list
    local fresh = boot(Env.svCopy(shared), { legacyBoards = true })
    local FM = fresh.M
    assert.is_false(fresh.ns.knownCharacter)
    assert.are.equal(0, #FM.Store().list)
    local others = FM.OtherBoards()
    assert.is_true(others[#others].shared)
    local copy = FM.Duplicate(others[#others].boards[1], nil, others[#others].store)
    assert.are.equal("Farm", copy.name)
    assert.are.equal("large", rawget(copy.tiles[1], "size"))
    assert.is_nil(copy.wid)
    assert.is_true(FM.Seed())                         -- (a new character: its pocket, since 2026-12-19)
    assert.are.equal(2, #FM.Store().list)             -- (the copy and the pocket)
    assert.are.equal("apprentice", FM.Store().list[2].preset)
  end)

  it("drops the tile windows of builds before HC-41, on every character, once", function()
    local env = boot()
    local db = env.sv.HardCountersDB
    db.windows["t3@Player-1-00000001"] = { acc = {} }
    db.windows["t3@account"] = { acc = {} }
    db.windows["t12@Player-1-00000002"] = { acc = {} }
    db.migrations.hc41 = nil
    local r = relog(env, { reload = true })
    local w = r.sv.HardCountersDB.windows
    assert.is_nil(w["t3@Player-1-00000001"])
    assert.is_nil(w["t3@account"])
    assert.is_nil(w["t12@Player-1-00000002"])
    assert.truthy(w.session)
    assert.is_true(r.sv.HardCountersDB.migrations.hc41)
  end)

  it("moves saved tiles from the login scope to session once (HC-49), with no alias left", function()
    local env = boot({ boards = { list = { { id = "b1", name = "Old", shown = true, mini = false, width = 260, show = {},
      tiles = { { kind = "reading", reading = "hc:gold", scope = "login", display = "number", size = "line" },
        { kind = "reading", reading = "hc:gold", scope = "today", display = "number", size = "line" } } } },
      nextId = 2, seeded = true, v = 3 } })
    local M, HC = env.M, env.HC
    local b = M.Store().list[1]
    assert.are.equal(10, M.Store().v)                  -- (and on to v10, HC-67, HC-73, HC-91, HC-101 P4)
    assert.are.equal("session", b.tiles[1].scope)
    assert.are.equal("today", b.tiles[2].scope)
    assert.are.equal("Gold in \194\183 session", M.TileLabel(b.tiles[1], b))
    HC:Emit("hc:money.in", 700, "none", 1429)
    assert.are.equal(700, (M.TileValue(b.tiles[1], b)))
    assert.are.equal("scope", select(4, HC:Reading("hc:gold", "login")))   -- the old word is gone
    assert.are.equal("session", M.DefaultScope(nil, "nope:missing"))
    assert.are.same({ "run", "session", "fight", "pull", "today", "week", "month", "year", "lifetime" },
      HC:GetReading("hc:gold").scopes)
    assert.is_nil(HC:GetCounter("hc:money.in").runTracked)
  end)

  -- HC-55 (DESIGN §16.8, user 2026-11-20): a scope for the board
  it("makes saved tiles on the board's timer follow the board, once (boards.v = 5); other scopes keep theirs", function()
    local env = boot({ boards = { list = { { id = "b1", name = "Leveling", shown = true, mini = false, width = 260, show = {},
      tiles = { { kind = "reading", reading = "hc:xpgained", scope = "run", calc = "perHour", display = "number", size = "large" },
        { kind = "reading", reading = "hc:xplevel", scope = "now", display = "bar", size = "line" },
        { kind = "reading", reading = "hc:gold", scope = "session", display = "number", size = "half" } } } },
      nextId = 2, seeded = true, v = 4 } })
    local M = env.M
    local b = M.Store().list[1]
    assert.are.equal(10, M.Store().v)                  -- (and on to v10, HC-67, HC-73, HC-91, HC-101 P4)
    assert.are.equal("timer", M.BoardScope(b))
    assert.is_nil(b.scope)
    assert.is_true(b.tiles[1].follow)
    assert.is_nil(b.tiles[2].follow)
    assert.is_nil(b.tiles[3].follow)
    assert.are.equal("timer", b.tiles[1].scope)      -- values don't change (HC-91: the timer's new name)
    for _, t in ipairs(M.Create("leveling").tiles) do assert.are.equal(t.scope == "timer" or nil, t.follow) end
  end)

  it("moves every following tile when the board's scope changes; tiles with their own scope stay", function()
    local env = boot()
    local M = env.M
    local b = M.Create("leveling")
    local today = M.AddReading(b, "hc:net", nil, "today")
    assert.is_nil(today.follow)                        -- not the board's scope: its own
    assert.is_true(M.SetBoardScope(b, "session"))
    assert.is_false(M.SetBoardScope(b, "session"))
    assert.are.equal("session", b.scope)
    local by = {}
    for _, t in ipairs(b.tiles) do by[#by + 1] = t.reading .. "@" .. t.scope end
    assert.same({ "hc:xpgained@session", "hc:xplevel@now", "hc:xpgained@session", "hc:rested@now", "hc:xpgained@session",
      "hc:gold@session", "hc:net@today" }, by)
    -- the scope is said once, by the board: following tiles carry no word, others theirs
    assert.are.equal("XP gained", M.TileLabel(b.tiles[5], b))
    assert.are.equal("Net gold \194\183 today", M.TileLabel(today, b))
    assert.are.equal("XP this level", M.TileLabel(b.tiles[2], b))      -- (0.7.4) it has the one scope: no word
    -- back on the timer, the following tiles come back; on the timer a session tile says so again
    M.SetBoardScope(b, "timer")
    assert.is_nil(b.scope)
    assert.are.equal("timer", b.tiles[1].scope)
    assert.are.equal("today", today.scope)
    assert.is_false(M.SetBoardScope(b, "now"))         -- not a board's scope
  end)

  it("hides Pause, Reset and Save as run off the board's timer: the session shows its clock, a calendar none", function()
    local env = boot()
    local M = env.M
    local b = M.Create("pocket")
    env.HC:Emit("hc:money.in", 40, "none", 1429)
    env:advance(400)
    assert.are.equal("timer", (M.BoardClock(b)))
    assert.is_true(M.OnTimer(b))
    M.SetBoardScope(b, "session")
    assert.is_false(M.OnTimer(b))
    assert.is_nil((M.BoardState(b)))
    assert.is_nil(M.BoardSavable(b))
    assert.is_nil(M.SaveBoard(b))
    assert.is_nil(M.ControlAll(b, "reset"))
    local kind, st, active = M.BoardClock(b)
    assert.are.equal("session", kind)
    assert.are.equal("running", st)
    assert.are.equal(env.ns.Win.Active(env.ns.Session()), active)
    assert.are.equal(0.5, M.TickRate(b, true))
    assert.is_true(M.HasHeader(b))
    assert.are.equal("run", M.Layout(b)[1].kind)       -- the header row: "Pocket · session"
    env.HC:SetTrackerHistory("hc:goldph", "daily")
    env.HC:SetTrackerHistory("hc:xpph", "daily")
    M.SetBoardScope(b, "today")
    assert.is_nil((M.BoardClock(b)))                  -- no clock on a calendar scope
    assert.are.equal(5, M.TickRate(b, true))
    assert.is_true(M.HasHeader(b))
  end)

  it("pauses the board's timer while the board is on another scope, and resumes it on coming back", function()
    local env = boot()
    local M = env.M
    local b = M.Create("pocket")
    local w = M.BoardWindow(b)
    env:advance(100)
    M.SetBoardScope(b, "session")
    assert.are.equal("paused", w.state)
    env:advance(500)
    M.SetBoardScope(b, "timer")
    assert.are.equal("running", w.state)
    assert.are.equal(100, env.ns.Win.Elapsed(w))      -- the time on session isn't on its clock
    M.ControlAll(b, "pause")                           -- paused by the player: stays paused after a trip away
    M.SetBoardScope(b, "session")
    M.SetBoardScope(b, "timer")
    assert.are.equal("paused", w.state)
  end)

  it("puts a new tile on the board's scope to follow it; picking another scope gives the tile its own", function()
    local env = boot()
    local M = env.M
    local b = M.Create(nil, { name = "Day" })
    M.SetBoardScope(b, "session")
    local gold = M.AddReading(b, "hc:gold")
    assert.are.equal("session", gold.scope)
    assert.is_true(gold.follow)
    local rested = M.AddReading(b, "hc:rested")        -- `now` only: can't follow
    assert.are.equal("now", rested.scope)
    assert.is_nil(rested.follow)
    local choices = {}
    for _, c in ipairs(M.ScopeChoices(gold, b)) do choices[#choices + 1] = c.scope .. (c.board and "*" or "") end
    -- no timer off the timer; the open run (HC-91); the fight, the pull (HC-101)
    assert.same({ "run", "session*", "fight", "pull", "today", "week", "month", "year", "lifetime" }, choices)
    assert.are.equal("timer", M.ScopeChoices(gold)[1].scope)                              -- (no board: as before)
    M.SetScope(gold, "week", b)
    assert.is_nil(gold.follow)
    M.SetBoardScope(b, "month")
    assert.are.equal("week", gold.scope)
    M.SetScope(gold, "month", b)
    assert.is_true(gold.follow)
  end)

  it("greys a calendar scope for the board while a following tile keeps no history, naming its tracker", function()
    local env = boot()
    local M = env.M
    local b = M.Create("pocket")
    local by = {}
    for _, c in ipairs(M.BoardScopeChoices(b)) do by[c.scope] = c end
    assert.is_true(by.run.ok)
    assert.is_true(by.session.ok)
    assert.is_false(by.today.ok)
    assert.are.equal("needs history", by.today.why)
    assert.same({ "hc:goldph", "hc:xpph" }, by.today.trackers)
    env.HC:SetTrackerHistory("hc:goldph", "daily")
    env.HC:SetTrackerHistory("hc:xpph", "daily")
    for _, c in ipairs(M.BoardScopeChoices(b)) do by[c.scope] = c end
    assert.is_true(by.today.ok)
  end)

  it("moves a following tile onto its new board's scope; a tile with its own scope keeps it", function()
    local env = boot()
    local M = env.M
    local day = M.Create(nil, { name = "Day" })
    M.SetBoardScope(day, "session")
    local gold = M.AddReading(day, "hc:gold")
    local net = M.AddReading(day, "hc:net", nil, "week")
    local farm = M.Create("pocket")
    M.MoveTo(day, 1, farm)
    assert.are.equal("timer", gold.scope)
    assert.is_true(gold.follow)
    M.MoveTo(day, 1, farm)
    assert.are.equal("week", net.scope)
    M.MoveTo(farm, #farm.tiles - 1, day)              -- back to the session board: off the timer
    assert.are.equal("session", gold.scope)
  end)
end)

-- HC-67 (DESIGN §17.4, user 2026-11-23): every tile lives in the collection; boards hold placements
describe("the tile collection", function()
  -- boards as 0.2.0-beta1 saved them (boards.v = 5): presets edited by hand, a heading, splits, an account tile with
  -- a name and a target, a board on another scope
  local function beta1()
    return { boards = { v = 5, nextId = 4, seeded = true, list = {
      { id = "b1", name = "Leveling", shown = true, mini = false, width = 260, scale = 1, show = {}, tiles = {
        { kind = "reading", reading = "hc:xpgained", scope = "run", follow = true, calc = "perHour", display = "number",
          size = "large", extras = { sparkline = true, vsUsual = true } },
        { kind = "reading", reading = "hc:xplevel", scope = "now", display = "bar", size = "line" },
        { kind = "label", text = "Gold" },
        { kind = "reading", reading = "hc:gold", scope = "session", display = "number", size = "half" },
        { kind = "reading", reading = "hc:gold", scope = "run", follow = true, calc = "perHour", display = "number", size = "half" },
        { kind = "splits" },
      } },
      { id = "b2", name = "Pocket", shown = true, mini = true, width = 220, scale = 1, show = {}, tiles = {
        { kind = "reading", reading = "hc:gold", scope = "run", follow = true, calc = "perHour", display = "number",
          size = "large", extras = { sparkline = true, vsUsual = true, trend = true } },
        { kind = "reading", reading = "hc:net", scope = "run", follow = true, who = "account", name = "My net",
          target = 50000, display = "gauge", size = "line" },
      } },
      { id = "b3", name = "Today", shown = false, mini = false, width = 260, scale = 1, show = {}, scope = "today", tiles = {
        { kind = "reading", reading = "hc:gold", scope = "today", follow = true, display = "number", size = "line" },
      } },
    } } }
  end

  --- beta1's boards as they should come out: (HC-101 P4, store v10) the splits row is dropped, splits went with runs.
  local function withoutSplits(set)
    for _, b in ipairs(set.boards.list) do
      for j = #b.tiles, 1, -1 do if b.tiles[j].kind == "splits" then table.remove(b.tiles, j) end end
    end
    return set
  end

  it("moves every tile of boards saved by 0.2.0-beta1 into the collection: they look and read the same", function()
    local env = boot(beta1())
    local M, U, HC = env.M, env.ns.U, env.HC
    local before = withoutSplits(beta1())
    -- what each board looked like under 0.2.0-beta1: its layout and its tile labels, from the old tiles
    -- (HC-91) read with today's names: beta1's tile scope "run" was the board's timer
    local looks = {}
    for i, b in ipairs(withoutSplits(beta1()).boards.list) do
      for _, t in ipairs(b.tiles) do
        if t.scope == "run" then t.scope = "timer" end
      end
      local rows, h = M.Layout(b)
      local labels = {}
      for j, t in ipairs(b.tiles) do labels[j] = M.TileLabel(t, b) end
      looks[i] = { rows = rows, h = h, labels = labels }
    end
    local B = M.Store()
    assert.are.equal(10, B.v)
    assert.is_nil(B.sections)                                     -- (HC-73) no sections: the Overview groups by board
    assert.are.equal(7, #M.CollectionTiles())                     -- the seven reading tiles; the heading stays
    for i, b in ipairs(B.list) do
      local old = before.boards.list[i]
      assert.are.equal(#old.tiles, #b.tiles)
      for j, p in ipairs(b.tiles) do
        local o = old.tiles[j]
        if o.kind == "reading" then
          assert.is_true(M.IsPlacement(p))
          for k, v in pairs(o) do
            if k == "scope" and v == "run" then v = "timer" end      -- (HC-91, v9) the board's timer's own name
            assert.are.same(v, p[k], b.name .. " tile " .. j .. " " .. k)
          end
          -- what is saved on the board: the reference and the size, nothing else
          local keys = {}
          for k in pairs(p) do keys[#keys + 1] = k end
          table.sort(keys)
          assert.are.same(o.size and { "ref", "size" } or { "ref" }, keys)
          assert.is_nil(B.tiles[p.ref].size)
          assert.is_nil(B.tiles[p.ref].section)
        else
          assert.are.same(o, p)                                   -- a heading, as it was
        end
      end
      local rows, h = M.Layout(b)
      assert.are.same(looks[i].rows, rows, b.name)
      assert.are.equal(looks[i].h, h)
      for j, t in ipairs(b.tiles) do assert.are.equal(looks[i].labels[j], M.TileLabel(t, b)) end
    end
    -- the same numbers: a placement reads as the old tile did on the same board
    HC:Emit("hc:money.in", 700, "none", 1429)
    local leveling, pocket = B.list[1], B.list[2]
    for _, pair in ipairs({ { 1, 4 }, { 1, 5 }, { 2, 1 } }) do
      local b, j = B.list[pair[1]], pair[2]
      local old = U.deepcopy(before.boards.list[pair[1]].tiles[j])
      if old.scope == "run" then old.scope = "timer" end         -- (HC-91) beta1's "run" was the board's timer
      assert.are.same({ M.TileValue(old, b) }, { M.TileValue(b.tiles[j], b) })
    end
    -- after a /reload the saved placements have no metatable: they are live again at the next use
    for _, b in ipairs(B.list) do for _, p in ipairs(b.tiles) do setmetatable(p, nil) end end
    M.Store()
    assert.is_true(M.IsPlacement(leveling.tiles[1]))
    assert.are.equal("hc:xpgained", leveling.tiles[1].reading)
    assert.are.equal(7, #M.CollectionTiles())                     -- nothing adopted twice
    -- writes go to the tile, except the size, which is the board's
    local p = pocket.tiles[1]
    p.calc = "total"
    assert.are.equal("total", B.tiles[p.ref].calc)
    assert.is_nil(rawget(p, "calc"))
    p.size = "half"
    assert.are.equal("half", rawget(p, "size"))
    assert.is_nil(B.tiles[p.ref].size)
  end)

  it("drops the free sections of v6 (HC-73): tiles and boards as they were, no section anywhere", function()
    local env = boot(beta1())
    local M = env.M
    local B = M.Store()
    -- what 0.2.1-beta1 saved: v6 with a section on every tile and the list of names
    for _, t in pairs(B.tiles) do t.section = "Farming" end
    B.sections, B.v = { "Farming", "My tiles" }, 6
    local before = {}
    for _, e in ipairs(M.CollectionTiles()) do before[#before + 1] = { e.id, e.board and e.board.id } end
    M.Store()
    assert.are.equal(10, B.v)
    assert.is_nil(B.sections)
    local after = {}
    for _, e in ipairs(M.CollectionTiles()) do
      after[#after + 1] = { e.id, e.board and e.board.id }
      assert.is_nil(e.raw.section)
    end
    assert.are.same(before, after)
  end)

  -- (2026-12-18, the user: "off-HUD tiles in on-HUD boards should always come second ... so moving is always
  -- natural to the eye of the player", and "we could use moving of boards inside the said panel")
  it("moves a tile among the tiles of its own kind, past the ones the HUD does not draw; and a board among the boards", function()
    local env = boot(beta1())
    local M = env.M
    local B = M.Store()
    local pocket
    for _, board in ipairs(B.list) do if not pocket and #board.tiles >= 3 then pocket = board end end
    assert.truthy(pocket)                                          -- (a board with three tiles or more)
    local t = pocket.tiles
    for i = #t, 4, -1 do t[i] = nil end                            -- (three of them, for a plain picture)
    local a, b, c = t[1], t[2], t[3]
    M.SetTileOnHud(b, false)                                       -- the middle one is kept off the HUD
    assert.are.equal(3, M.MoveTarget(pocket, 1, 1))                -- down from the first: past it, to the third
    assert.is_true(M.MoveTile(pocket, 1, 1))
    assert.are.same({ b, c, a }, { t[1], t[2], t[3] })             -- on the HUD: c then a; b kept its place among its kind
    assert.is_true(M.TileAtEnd(pocket, 1, "top"))                  -- b is the only one of its kind: nowhere to go
    assert.is_true(M.TileAtEnd(pocket, 1, "bottom"))
    assert.is_false(M.MoveTile(pocket, 1, 1))
    assert.is_true(M.TileAtEnd(pocket, 2, "top"))                  -- c is the first the HUD draws
    assert.is_false(M.TileAtEnd(pocket, 2, "bottom"))
    -- the Boards tab's order: the HUD's tiles first, then the ones kept off it
    local shown = M.HudFirst({ b, c, a }, function(x) return M.TileOnHud(x) end)
    assert.are.same({ c, a, b }, shown)
    -- a board's place among the boards
    local first, second, third = B.list[1], B.list[2], B.list[3]
    assert.are.same({ 2, 3 }, { M.BoardPlace(second) })
    assert.is_true(M.MoveBoard(second, -1))
    assert.are.same({ second, first, third }, { B.list[1], B.list[2], B.list[3] })
    assert.is_false(M.MoveBoard(second, -1))                       -- already the first
    assert.is_true(M.MoveBoard(second, "bottom"))
    assert.are.same({ first, third, second }, { B.list[1], B.list[2], B.list[3] })
    assert.is_true(M.MoveBoard(second, "top"))
    assert.is_true(M.MoveBoard(second, 1))
    assert.are.same({ first, second, third }, { B.list[1], B.list[2], B.list[3] })
  end)

  it("groups the collection by board for the Overview tab, in the boards' order; no tile is without a board (v8)", function()
    local env = boot(beta1())
    local M = env.M
    local B = M.Store()
    local leveling, pocket, today = B.list[1], B.list[2], B.list[3]
    local onLeveling = 0
    for _, t in ipairs(leveling.tiles) do if M.IsPlacement(t) then onLeveling = onLeveling + 1 end end
    M.MoveTile(pocket, 1, 1)                                       -- the board's order, not the collection's
    local empty = M.Create(nil, { name = "Empty" })
    local groups, loose = M.TilesByBoard()
    local names = {}
    for _, g in ipairs(groups) do names[#names + 1] = g.board.name end
    assert.are.same({ "Leveling", "Pocket", "Today", "Empty" }, names)  -- every board, an empty one too
    assert.are.equal(empty, groups[4].board)
    assert.are.equal(0, #groups[4].entries)
    assert.are.equal(onLeveling, #groups[1].entries)               -- reading tiles only: no heading, no splits
    for i, e in ipairs(groups[2].entries) do
      assert.are.equal(M.TileOf(pocket.tiles[i]), e.raw)
      assert.are.equal(pocket, e.board)
    end
    assert.are.equal(1, #groups[3].entries)
    assert.are.equal(today, groups[3].entries[1].board)
    assert.are.equal(0, #loose)
  end)

  it("keeps a tile off the HUD on its board; deletes a tile on its own or with its board (v8)", function()
    local env = boot(beta1())
    local M = env.M
    local B = M.Store()
    local leveling, pocket, today = B.list[1], B.list[2], B.list[3]
    local n = #M.CollectionTiles()
    -- off the HUD: still on its board and in the collection, its scope unchanged, no row in the board's layout
    local p = leveling.tiles[5]
    local scope = p.scope
    assert.is_true(M.TileOnHud(p))
    local key = M.LayoutKey(leveling)
    assert.is_true(M.SetTileOnHud(p, false))
    assert.is_false(M.TileOnHud(p))
    assert.are_not.equal(key, M.LayoutKey(leveling))
    for _, r in ipairs((M.Layout(leveling))) do for _, i in ipairs(r.tiles) do assert.are_not.equal(5, i) end end
    assert.are.equal(leveling, (M.BoardOf(p)))
    assert.are.equal(scope, p.scope)
    assert.are.equal(n, #M.CollectionTiles())
    assert.is_true(M.SetTileOnHud(p, true))
    assert.are.equal(key, M.LayoutKey(leveling))
    assert.is_false(M.SetTileOnHud({ kind = "label" }, false))    -- headings are layout: always drawn
    -- moved: on one board exactly
    local gold = M.TileOf(p)
    M.Place(gold, pocket)
    assert.are.equal(pocket, (M.BoardOf(gold)))
    -- removed from its board: gone for good (no tile without a board)
    local _, i = M.BoardOf(gold)
    M.RemoveTile(pocket, i)
    assert.is_nil(M.Tile(gold.id))
    assert.are.equal(n - 1, #M.CollectionTiles())
    -- a deleted board takes its tiles with it
    local k = 0
    for _, t in ipairs(today.tiles) do if M.IsPlacement(t) then k = k + 1 end end
    M.Delete(today.id)
    assert.are.equal(n - 1 - k, #M.CollectionTiles())
    local _, loose = M.TilesByBoard()
    assert.are.equal(0, #loose)
    assert.is_false(M.DeleteTile(gold.id))
  end)

  it("moves tiles on no board to an Unsorted board, off the HUD, and renames the Run board (v8)", function()
    local env = boot({ boards = { v = 7, nextId = 2, nextTile = 3, seeded = true,
      tiles = { t1 = { id = "t1", kind = "reading", reading = "hc:gold", scope = "run", follow = true, display = "number" },
        t2 = { id = "t2", kind = "reading", reading = "hc:gold", scope = "session", display = "number", lastSize = "half" },
        t3 = { id = "t3", kind = "reading", reading = "hc:xpgained", scope = "today", display = "number" } },
      tileOrder = { "t1", "t2", "t3" },
      list = { { id = "b1", name = "Run", preset = "run", shown = true, mini = false, width = 260, show = {},
        tiles = { { ref = "t1", size = "large" } } } } } })
    local M = env.M
    local B = M.Store()
    assert.are.equal(10, B.v)
    assert.are.equal(2, #B.list)
    assert.are.equal("Farming", B.list[1].name)
    assert.is_true(B.list[1].shown)                    -- a board on the HUD stays there
    local u = B.list[2]
    assert.are.equal("Unsorted", u.name)
    assert.is_false(u.shown)                           -- as its tiles were: in the window only
    assert.are.equal(u.id, B.unsorted)
    assert.are.equal("session", u.scope)
    assert.are.equal(2, #u.tiles)
    assert.is_true(M.IsPlacement(u.tiles[1]))
    assert.are.equal("half", rawget(u.tiles[1], "size"))
    assert.is_nil(M.Tile("t2").lastSize)
    assert.is_true(M.Tile("t2").follow)                -- on the board's scope: it follows the board
    assert.are.equal("today", u.tiles[2].scope)        -- another scope keeps its own
    local _, loose = M.TilesByBoard()
    assert.are.equal(0, #loose)
    assert.are.equal(3, B.nextId)
    assert.are.equal("b3", M.Create(nil, { name = "X" }).id)
  end)

  it("says why a board is hidden, and shows any board while peeked at (Show now, a hovered row)", function()
    local env = boot()
    local M = env.M
    local b = M.Create("pocket", { shown = true })
    b.show.runOnly = true
    assert.are.same({ false, 1, "runOnly" }, { M.Visibility(b, {}) })
    b.show.runOnly, b.show.instance = false, "hide"
    assert.are.same({ false, 1, "instance" }, { M.Visibility(b, { instance = true }) })
    b.shown = false
    assert.are.same({ false, 1, "off" }, { M.Visibility(b, {}) })
    assert.are.same({ true, 1 }, { M.Visibility(b, { peek = true }) })
    assert.are.same({ true, 1 }, { M.Visibility(b, { editOwn = true }) })     -- (v8) edited on its own: on screen meanwhile
    assert.are.same({ false, 1, "off" }, { M.Visibility(b, { editing = true }) })   -- /hc edit leaves "Only here" boards alone
  end)
end)

-- 0.5.0-beta2, the user: "new action for tile reading: copy to board > select board | new board"
describe("copying a tile", function()
  it("puts a tile of its own with the same settings on any board or a new one; the original stays", function()
    local env = boot()
    local M = env.M
    local a = M.Create(nil, { name = "Alpha", shown = true })
    local b = M.Create(nil, { name = "Beta" })
    local t = M.AddReading(a, "hc:gold", { calc = "perHour" })
    M.SetSize(t, "largeHalf")
    M.SetTileColor(t, "teal")
    t.name = "Mine"
    local n = #M.CollectionTiles()
    local c, on = M.CopyTo(a, 1, b)
    assert.are.equal(b, on)
    assert.are.equal(1, #a.tiles)                                 -- the original stays
    assert.are.equal(1, #b.tiles)
    assert.are.equal(n + 1, #M.CollectionTiles())                 -- a tile of its own
    assert.are_not.equal(rawget(t, "ref"), rawget(c, "ref"))
    assert.are.same({ "hc:gold", "perHour", "largeHalf", "teal", "Mine" },
      { c.reading, c.calc, M.TileSize(c), M.TileColorKey(c), c.name })
    c.name = "Changed"
    assert.are.equal("Mine", t.name)                              -- edited apart from the original
    -- its own board, and a new one named after it (on the HUD when asked, else as its old board)
    M.CopyTo(a, 1, a)
    assert.are.equal(2, #a.tiles)
    local _, nb = M.CopyTo(a, 1, nil, false)
    assert.are.equal("Mine", nb.name)
    assert.is_false(nb.shown)
    assert.are.same({ a, b, nb }, M.CopyTargets(a))
  end)
end)
