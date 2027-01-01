-- Items (HC-119, 0.7.4-beta2): what the item picker is built on. The adapter's calls (Core/WoW.lua, the real file
-- against the fake client), the picker's candidates and the matching of a typed text (UI/BoardModel.lua), and what
-- Diagnostics asks the client about them.
local Env = require("env")
local Client = require("client")
local UI = require("ui_boot")

local SPELL = "|cff71d5ff|Hspell:133|h[Fireball]|h|r"

--- The engine with one item counter and the board model, no frames.
local function model(history)
  local env = Env.new()
  env:load()
  local HC, ns = env.HC, env.ns
  HC:RegisterPack("Test", { namespace = "t" })
  HC:RegisterCounter({ id = "t:items", version = 1, measures = { "sum", "count" },
    dimensions = { { name = "item", cap = 4096 } }, aggregations = { {}, { "item" } } })
  Env.trackAll(env, "t:all", { "t:items" }, history or "off")
  HC:RegisterReading("t:looted", { title = "%s looted", tracker = "t:all", counter = "t:items",
    param = { dim = "item", type = "item" }, scopes = { "session", "lifetime" } })
  env:fire("ADDON_LOADED", "HardCounters")
  env.sv.HardCountersDB = _G.HardCountersDB
  env:fire("PLAYER_ENTERING_WORLD", true, false)
  ns.AddSlash = function() end
  ns.AddOptions = function() end
  for _, f in ipairs({ "UI/Widgets.lua", "UI/BoardModel.lua" }) do
    assert(loadfile(Env.ROOT .. "/" .. f))("HardCounters", ns)
  end
  return ns.BoardModel, env
end

--- fn(W, client, env): the real adapter over the fake client; the real globals are put back whatever happens.
local function adapter(fn)
  local env = Env.new()
  env:installGlobals()
  local client = Client.install(env)
  local ok, err = pcall(function()
    local ns = {}
    assert(loadfile(Env.ROOT .. "/Core/WoW.lua"))("HardCounters", ns)
    fn(ns.wow, client, env)
  end)
  client.restore()
  if not ok then error(err, 0) end
end

--- Run fn on a client that lacks these globals.
local function without(names, fn)
  local saved = {}
  for _, n in ipairs(names) do saved[n] = rawget(_G, n); rawset(_G, n, nil) end
  local ok, err = pcall(fn)
  for _, n in ipairs(names) do rawset(_G, n, saved[n]) end
  if not ok then error(err, 0) end
end

local function ids(rows)
  local out = {}
  for i, r in ipairs(rows) do out[i] = r.id end
  return out
end

describe("item candidates", function()
  it("come from the recent items, the bags and what is worn, each once, with the bags' count", function()
    local M, env = model()
    local W = env.ns.wow
    W.bagItems = function() return { { id = 102, count = 5 }, { id = 200, count = 7 } } end
    W.equippedItems = function() return { 200, 300, 103 } end
    for id = 101, 103 do env.HC:Emit("t:items", 1, id) end
    assert.are.same({
      { id = 103, from = "recent" }, { id = 102, from = "recent", count = 5 }, { id = 101, from = "recent" },
      { id = 200, from = "bags", count = 7 }, { id = 300, from = "equipped" },
    }, M.ItemCandidates("t:looted"))
    -- a reading nobody registered: the bags and what is worn are still there
    assert.are.same({ 102, 200, 300, 103 }, ids(M.ItemCandidates("t:nothing")))
  end)

  it("include the items stored with the counter's history, newest first, up to the cap", function()
    local M, env = model("detailed")
    local recent = env.ns.RECENT_MEMBERS
    local W = env.ns.wow
    W.bagItems = function() return { { id = 1002, count = 3 } } end
    W.equippedItems = function() return {} end
    for i = 1, recent + 10 do env.HC:Emit("t:items", 1, 1000 + i) end
    assert.are.equal(300, M.ITEM_CANDIDATES)
    local list = M.ItemCandidates("t:looted")
    assert.are.equal(recent + 10, #list)
    assert.are.same({ id = 1010 + recent, from = "recent" }, list[1])
    assert.are.same({ id = 1010, from = "counted" }, list[recent + 1])
    assert.are.same({ id = 1002, from = "counted", count = 3 }, list[recent + 9])
    M.ITEM_CANDIDATES = 4
    list = M.ItemCandidates("t:looted")
    assert.are.equal(recent + 5, #list)
    assert.are.same({ id = 1007, from = "counted" }, list[recent + 4])
    assert.are.same({ id = 1002, from = "bags", count = 3 }, list[recent + 5])
  end)

  it("are not needed for a pasted link: it is its item", function()
    local M = model()
    assert.are.equal(2589, M.ResolveArg("t:looted", " |cffffffff|Hitem:2589::::::::60:::::|h[Linen Cloth]|h|r "))
    assert.are.equal(4306, M.ResolveArg("t:looted", "item:4306"))
    assert.are.same({ nil, "unknown" }, { M.ResolveArg("t:looted", SPELL) })
  end)
end)

describe("matching a typed item", function()
  local M
  setup(function() M = model() end)

  local NAMES = { [1] = "Linen Cloth", [2] = "Bolt of Linen Cloth", [3] = "Half-Linen Sash", [4] = "Silk Cloth",
    [5] = "Crocolinen Boots", [6] = "Pattern (Linen Belt)", [7] = "Potion 2", [8] = "\195\137p\195\169e" }
  local function nameOf(id) return NAMES[id] end
  local function from(list)
    local out = {}
    for i, id in ipairs(list) do out[i] = { id = id, from = "bags", count = id * 10 } end
    return out
  end
  local ALL = from({ 5, 2, 9, 1, 3, 4, 6, 7, 8 })

  it("puts a name that starts with the text first, then a word that does, then one that holds it", function()
    local rows = M.MatchItems(ALL, "linen", nameOf)
    assert.are.same({ 1, 2, 3, 6, 5 }, ids(rows))
    assert.are.same({ id = 1, name = "Linen Cloth", from = "bags", count = 10 }, rows[1])
    assert.are.same({ 2, 1, 4 }, ids(M.MatchItems(ALL, "cloth", nameOf)))      -- (all by a word: the candidates' order)
  end)

  it("takes any case, spaces around the text, and the text as it is, never as a pattern", function()
    assert.are.same({ 1, 2, 3, 6, 5 }, ids(M.MatchItems(ALL, "  LINEN ", nameOf)))
    assert.are.same({ 8 }, ids(M.MatchItems(ALL, "\195\137p", nameOf)))
    assert.are.same({}, M.MatchItems(ALL, "l.nen", nameOf))
    assert.are.same({}, M.MatchItems(ALL, "%", nameOf))
    assert.are.same({ 6 }, ids(M.MatchItems(ALL, "(linen", nameOf)))
  end)

  it("lists the first ones for no text, an item whose name is not loaded too; a text never matches that one", function()
    local rows = M.MatchItems(ALL, "", nameOf)
    assert.are.same({ 5, 2, 9, 1, 3, 4, 6, 7 }, ids(rows))
    assert.are.same({ id = 9, name = "Item 9", from = "bags", count = 90 }, rows[3])
    assert.are.same({ 5, 2 }, ids(M.MatchItems(ALL, "   ", nameOf, 2)))
    assert.are.same({ 5, 2 }, ids(M.MatchItems(ALL, nil, nameOf, 2)))
    assert.are.same({}, M.MatchItems(ALL, "item", nameOf))
  end)

  it("stops at the limit, 8 unless told", function()
    assert.are.same({ 1, 2 }, ids(M.MatchItems(ALL, "linen", nameOf, 2)))
    local many = {}
    for i = 1, 12 do many[i] = { id = 100 + i, from = "counted" } end
    assert.are.equal(8, #M.MatchItems(many, "same", function() return "Same Name" end))
  end)

  it("takes a number as an item id, first, whether or not it is a candidate", function()
    local rows = M.MatchItems(ALL, "2", nameOf)
    assert.are.same({ id = 2, name = "Bolt of Linen Cloth", from = "id" }, rows[1])
    assert.are.same({ 2, 7 }, ids(rows))                                         -- (then "Potion 2"; no item twice)
    assert.are.same({ { id = 99999, from = "id" } }, M.MatchItems(ALL, "99999", nameOf))
    assert.are.same({}, M.MatchItems(ALL, "2x", nameOf))
  end)
end)

describe("the client's items", function()
  it("sums the bags by item, in the order met, and skips empty slots", function()
    adapter(function(W, client)
      assert.are.same({}, W.bagItems())
      client.bags[0] = { { id = 2589, count = 12 }, false, { id = 4306, count = 3 } }
      client.bags[2] = { false, { id = 2589, count = 8 } }
      client.bags[5] = { { id = 9999, count = 1 } }
      assert.are.same({ { id = 2589, count = 20 }, { id = 4306, count = 3 } }, W.bagItems())   -- (bags 0 to 4)
      rawset(_G, "NUM_BAG_SLOTS", 5)
      local rows = W.bagItems()
      rawset(_G, "NUM_BAG_SLOTS", nil)
      assert.are.same({ 2589, 4306, 9999 }, ids(rows))
    end)
  end)

  it("reads the bags on a client that says less: no id in the row, a secret count, an error, no call at all", function()
    adapter(function(W, client, env)
      client.bags[0] = { { id = 2589, count = 12 } }
      local C = _G.C_Container
      C.GetContainerItemInfo = function() return { stackCount = 2 } end
      assert.are.same({ { id = 2589, count = 2 } }, W.bagItems())
      C.GetContainerItemInfo = function() return { itemID = 2589, stackCount = env:secretValue() } end
      assert.are.same({ { id = 2589, count = 1 } }, W.bagItems())
      C.GetContainerItemInfo = function() return env:secretValue() end
      C.GetContainerItemID = function() return env:secretValue() end
      assert.are.same({}, W.bagItems())
      C.GetContainerNumSlots = function() error("not now") end
      assert.are.same({}, W.bagItems())
      without({ "C_Container" }, function() assert.are.same({}, W.bagItems()) end)
    end)
  end)

  it("reads the bags through the older globals, whose answer has no id", function()
    adapter(function(W)
      local names = { "C_Container", "GetContainerNumSlots", "GetContainerItemInfo", "GetContainerItemID" }
      without(names, function()
        rawset(_G, "GetContainerNumSlots", function(bag) return bag == 1 and 2 or 0 end)
        rawset(_G, "GetContainerItemInfo", function(_, slot) if slot == 2 then return 132889, 6 end end)
        rawset(_G, "GetContainerItemID", function(_, slot) if slot == 2 then return 2589 end end)
        assert.are.same({ { id = 2589, count = 6 } }, W.bagItems())
      end)
    end)
  end)

  it("lists what the character wears, by slot", function()
    adapter(function(W, client)
      assert.are.same({}, W.equippedItems())
      client.equipped = { [16] = 19019, [1] = 12640, [20] = 5 }
      assert.are.same({ 12640, 19019 }, W.equippedItems())
      without({ "GetInventoryItemID" }, function() assert.are.same({}, W.equippedItems()) end)
    end)
  end)

  it("gives an item's name, icon and quality: the icon at once, the rest when its data is loaded", function()
    adapter(function(W, client, env)
      client.items[2589] = { name = "Linen Cloth", icon = 132889, quality = 1 }
      assert.are.same({ nil, 132889, nil }, { W.itemInfo(2589) })
      assert.is_true(W.requestItem(2589))
      assert.is_true(client.requested[2589])
      client:loadItem(2589)
      assert.are.same({ "Linen Cloth", 132889, 1 }, { W.itemInfo(2589) })
      assert.are.same({}, { W.itemInfo(777) })                       -- never heard of
      assert.are.same({}, { W.itemInfo("Linen Cloth") })
      without({ "C_Item" }, function()                               -- the older globals
        assert.are.same({ "Linen Cloth", 132889, 1 }, { W.itemInfo(2589) })
        assert.is_false(W.requestItem(2589))
      end)
      without({ "C_Item", "GetItemInfo", "GetItemInfoInstant" }, function() assert.are.same({}, { W.itemInfo(2589) }) end)
      _G.C_Item.GetItemInfo = function() return env:secretValue(), "link", env:secretValue() end
      assert.are.same({ nil, 132889, nil }, { W.itemInfo(2589) })
      _G.C_Item.GetItemInfo = function() error("not now") end
      _G.C_Item.RequestLoadItemDataByID = function() error("not now") end
      assert.are.same({ nil, 132889, nil }, { W.itemInfo(2589) })
      assert.is_false(W.requestItem(2589))
      assert.is_false(W.requestItem(nil))
    end)
  end)

  it("says whether an id is an item's", function()
    adapter(function(W, client)
      client.unknownItems[123456] = true
      assert.is_true(W.itemKnown(2589))
      assert.is_false(W.itemKnown(123456))
      assert.is_false(W.itemKnown(0))
      assert.is_false(W.itemKnown("2589"))
      without({ "C_Item", "GetItemInfoInstant" }, function() assert.is_false(W.itemKnown(2589)) end)
    end)
  end)

  it("finds the id in a link, in item:123, and in nothing else", function()
    adapter(function(W, client, env)
      client.items[2589] = { name = "Linen Cloth", loaded = true }
      assert.are.equal(2589, W.itemIdFromLink(Client.link(client, 2589)))
      assert.are.equal(123, W.itemIdFromLink("item:123"))
      assert.is_nil(W.itemIdFromLink("Linen Cloth"))
      assert.is_nil(W.itemIdFromLink(SPELL))
      assert.is_nil(W.itemIdFromLink(""))
      assert.is_nil(W.itemIdFromLink(nil))
      assert.is_nil(W.itemIdFromLink(2589))
      assert.is_nil(W.itemIdFromLink(env:secretValue()))
    end)
  end)

  it("turns a name into an id where the client can, by either call", function()
    adapter(function(W, client)
      client.items[2589] = { name = "Linen Cloth", icon = 132889, quality = 1 }
      assert.is_nil(W.itemIdByName("Linen Cloth"))                   -- not loaded: the client can't say
      client:loadItem(2589)
      assert.are.equal(2589, W.itemIdByName("Linen Cloth"))
      assert.is_nil(W.itemIdByName("Linen"))
      assert.is_nil(W.itemIdByName(""))
      assert.is_nil(W.itemIdByName(nil))
      _G.C_Item.GetItemInfoInstant = function() return nil end       -- only the full call knows names: its link's id
      assert.are.equal(2589, W.itemIdByName("Linen Cloth"))
      _G.C_Item.GetItemInfo = function() error("not now") end
      assert.is_nil(W.itemIdByName("Linen Cloth"))
      without({ "C_Item", "GetItemInfo", "GetItemInfoInstant" }, function() assert.is_nil(W.itemIdByName("Linen Cloth")) end)
    end)
  end)

  it("gives a quality's colour, or nothing", function()
    adapter(function(W, _, env)
      assert.is_nil(W.itemQualityColor(3))                           -- (the fake client has no such call)
      _G.C_Item.GetItemQualityColor = function(q) return 0.1, 0.2, q / 10, "ff" end
      assert.are.same({ 0.1, 0.2, 0.3 }, { W.itemQualityColor(3) })
      assert.is_nil(W.itemQualityColor(nil))
      _G.C_Item.GetItemQualityColor = function() return env:secretValue(), 0, 0 end
      assert.is_nil(W.itemQualityColor(3))
      _G.C_Item.GetItemQualityColor = function() error("no such quality") end
      assert.is_nil(W.itemQualityColor(99))
    end)
  end)

  it("knows the item the cursor holds, and puts it back", function()
    adapter(function(W, client)
      assert.is_nil(W.cursorItem())
      client.cursor = { "item", 2589, Client.link(client, 2589) }
      assert.are.equal(2589, W.cursorItem())
      W.clearCursor()
      assert.is_nil(W.cursorItem())
      assert.are.equal(1, client.cursorCleared)
      client.cursor = { "spell", 133 }
      assert.is_nil(W.cursorItem())
    end)
  end)
end)

describe("a Shift-click on an item", function()
  it("reaches every listener once, whichever of the two hooks sees it, and says when chat took it", function()
    adapter(function(W, client, env)
      local got = {}
      assert.is_true(W.onItemLink(function() error("a broken listener") end))
      assert.is_true(W.onItemLink(function(...) got[#got + 1] = { ... } end))
      assert.are.equal(1, #env.hooks["ChatFrameUtil.InsertLink"])    -- (a second listener adds no hook)
      assert.are.equal(1, #env.hooks["ChatEdit_InsertLink"])
      local cloth, silk = Client.link(client, 2589), Client.link(client, 4306)
      Client.shiftClick(env, cloth)
      assert.are.same({ { 2589, cloth, false } }, got)
      env:advance(1)
      Client.shiftClick(env, cloth, true)                            -- both hooks, one click
      assert.are.equal(2, #got)
      Client.shiftClick(env, silk, true)                             -- another item is another click
      assert.are.same({ 4306, silk, false }, got[3])
      env:advance(1)
      env:callHook("ChatEdit_InsertLink", silk)                      -- through the older name only
      assert.are.equal(4, #got)
      env:advance(1)
      client.chatWindow = {}
      Client.shiftClick(env, silk)
      assert.are.same({ 4306, silk, true }, got[5])
    end)
  end)

  it("is not a spell's link, a secret, or nothing", function()
    adapter(function(W, _, env)
      local n = 0
      W.onItemLink(function() n = n + 1 end)
      Client.shiftClick(env, SPELL, true)
      Client.shiftClick(env, env:secretValue(), true)
      Client.shiftClick(env, nil, true)
      Client.shiftClick(env, 2589, true)
      assert.are.equal(0, n)
    end)
  end)

  it("needs one of the two functions, and a way to hook it", function()
    local function heard(names)
      local n, installed = 0, nil
      adapter(function(W, client, env)
        without(names, function()
          installed = W.onItemLink(function() n = n + 1 end)
          Client.shiftClick(env, Client.link(client, 2589), true)
        end)
      end)
      return installed, n
    end
    assert.are.same({ true, 1 }, { heard({ "ChatFrameUtil" }) })
    assert.are.same({ true, 1 }, { heard({ "ChatEdit_InsertLink" }) })
    assert.are.same({ false, 0 }, { heard({ "ChatFrameUtil", "ChatEdit_InsertLink" }) })
    assert.are.same({ false, 0 }, { heard({ "hooksecurefunc" }) })
  end)

  it("has its stack split popup closed on the next frame", function()
    adapter(function(W, client, env)
      W.hideStackSplit()
      assert.is_nil(client.splitHidden)                              -- (the game opens it after the hooks)
      env:advance(0)
      assert.are.equal(1, client.splitHidden)
      without({ "StackSplitFrame" }, function()
        W.hideStackSplit()
        env:advance(0)
      end)
      assert.are.equal(1, client.splitHidden)
    end)
  end)
end)

describe("items in the whole addon", function()
  it("Farmer's Items looted offers the last loot, the bags and what is worn; a name in the bags is its id", function()
    UI.with(function(ctx)
      if not ctx.farmer then return end
      local M, client = ctx.hc.BoardModel, ctx.client
      client.items[2589] = { name = "Linen Cloth", icon = 132889, quality = 1, loaded = true }
      client.bags[0] = { { id = 2589, count = 12 } }
      client.equipped[16] = 19019
      ctx.hc.ActivateTracker("hcfarm:loot", true)
      ctx.HC:Emit("hcfarm:loot.items", 3, 4306, 1, 7, 1429)
      assert.are.same({ { id = 4306, from = "recent" }, { id = 2589, from = "bags", count = 12 },
        { id = 19019, from = "equipped" } }, M.ItemCandidates("hcfarm:items"))
      assert.are.equal(2589, M.ResolveArg("hcfarm:items", "Linen Cloth"))
      -- AceGUI hooks the same functions: a click reaches it and us without an error
      local got
      ctx.hc.wow.onItemLink(function(id) got = id end)
      Client.shiftClick(ctx.env, Client.link(client, 2589), true)
      assert.are.equal(2589, got)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("Diagnostics asks the client about them: types and counts, never a name or a link", function()
    UI.with(function(ctx)
      local D, client, env = ctx.diag, ctx.client, ctx.env
      local function run(label)
        D.RunProbe(label)
        local h = _G.HardCountersDiagDB.probes.funcs[label]
        return h[#h].status, h[#h].detail
      end
      assert.are.same({ "ok", "no item in the bags" }, { run("HC-119 item by name") })
      client.items[2589] = { name = "Linen Cloth", icon = 132889, quality = 1, loaded = true }
      client.bags[0] = { { id = 2589, count = 12 }, false }
      assert.are.same({ "ok", "ChatFrameUtil.InsertLink=function ChatEdit_InsertLink=function same=no"
        .. " GetActiveWindow=function/function StackSplitFrame=table Hide=function loadDeprecationFallbacks=missing" },
        { run("HC-119 link insert") })
      assert.are.same({ "ok", "bag:slots/items 0:2/1 1:0/0 2:0/0 3:0/0 4:0/0 NUM_BAG_SLOTS=nil"
        .. " GetContainerItemInfo=itemID:number stackCount:number GetInventoryItemID=function" }, { run("HC-119 bags") })
      assert.are.same({ "ok", "GetItemInfoInstant(name)=same item GetItemInfo(name)=same item" },
        { run("HC-119 item by name") })
      -- the load: asked for once, answered by one of the two events; the row then runs again by itself
      local LOAD = "HC-119 item load"
      assert.are.same({ "ok", "request=ok ITEM_DATA_LOAD_RESULT=waiting GET_ITEM_INFO_RECEIVED=waiting cached now=no" },
        { run(LOAD) })
      assert.is_true(client.requested[19019])
      env:advance(1)
      env:fire("ITEM_DATA_LOAD_RESULT", 2589, true)                  -- another item's answer
      env:fire("ITEM_DATA_LOAD_RESULT", 19019, true)
      env:advance(5)
      local h = _G.HardCountersDiagDB.probes.funcs[LOAD]
      assert.are.equal("request=ok ITEM_DATA_LOAD_RESULT=boolean:true after 1.0 s GET_ITEM_INFO_RECEIVED=never cached now=no",
        h[#h].detail)
      for _, r in ipairs(D.ProbeList()) do
        if r.name:find("^HC%-119 ") then assert.are.equal("HC-119", r.feature) end
      end
      without({ "ChatFrameUtil", "ChatEdit_InsertLink", "C_Container" }, function()
        assert.are.equal("missing", (run("HC-119 link insert")))
        assert.are.equal("missing", (run("HC-119 bags")))
        assert.are.equal("missing", (run("HC-119 item by name")))
      end)
      -- (CS-28) how the game averages item level: slots filled and the divisor its own average implies, never a level
      local realInfo = _G.C_Item.GetItemInfo
      rawset(_G, "GetInventoryItemLink", nil)
      assert.are.equal("missing", (run("CS-28 item levels")))
      rawset(_G, "GetInventoryItemLink", function(_, slot)
        if slot == 1 or slot == 16 or slot == 4 then return "|Hitem:" .. slot .. "|h[x]|h" end
      end)
      _G.C_Item.GetItemInfo = function(link)
        return "x", link, 3, 60, 0, "", "", 1, link:find("item:16", 1, true) and "INVTYPE_2HWEAPON" or "INVTYPE_HEAD"
      end
      rawset(_G, "GetAverageItemLevel", function() return 8, 7.5 end)
      local status, detail = run("CS-28 item levels")
      assert.are.equal("ok", status)
      for _, part in ipairs({ "filled=2 of 17", "twoHand=yes", "offHand=no", "shownDiffers=0", "unloaded=0", "divisor=16.00",
        "GetAverageItemLevel=function" }) do
        assert.truthy(detail:find(part, 1, true), part .. " in " .. detail)
      end
      assert.is_nil(detail:find("60", 1, true))                      -- (no item level in it)
      _G.C_Item.GetItemInfo = realInfo
      rawset(_G, "GetInventoryItemLink", nil)
      rawset(_G, "GetAverageItemLevel", nil)
      assert.are.same({}, env.errors)
    end)
  end)
end)
