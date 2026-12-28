-- 0.7.4-beta2 (HC-119): the item picker (UI/ItemPicker.lua), the kit's item slot, and every place that asks for an item
-- through them. What it suggests and what the game answers are the model's and the adapter's: items_spec. Whether a drag
-- really lands, and what the stack split popup looks like, only the game can say.
require("bootstrap")
local UI = require("ui_boot")
local C = require("client")

local LINEN, WOOL, SILK, DAGGER, RUNE, HEARTH, NONE = 2589, 2592, 4306, 2092, 14047, 6948, 99999

local function click(b, button) b:GetScript("OnClick")(b, button or "LeftButton") end
local function script(f, name, ...) return f:GetScript(name)(f, ...) end

local function pick(items, text)
  for _, it in ipairs(items) do if it.text == text then return it end end
  return nil
end

-- an item of a menu by its text, however deep
local function find(items, text)
  for _, it in ipairs(items) do
    if it.text == text then return it end
    local deep = it.sub and find(it.sub, text)
    if deep then return deep end
  end
  return nil
end

local function texts(items)
  local out = {}
  for i, it in ipairs(items) do out[i] = it.title and "#" .. it.text or it.text end
  return out
end

-- the items a call hands to the menu, which does not open
local function menuOf(ns, fn)
  local real, items = ns.Menu.Show, nil
  ns.Menu.Show = function(_, it) items = type(it) == "function" and it() or it end
  fn()
  ns.Menu.Show = real
  return items
end

local function ids(rows)
  local out = {}
  for i, r in ipairs(rows) do out[i] = r.id end
  return out
end

-- a pack with a reading that can do without an item, one that can't and one that takes a faction. Wool and silk were
-- looted (silk's name is not loaded), 25 linen are in the bags, a dagger is worn; runecloth is none of the character's
local function setup(ctx)
  local HC, ns, c = ctx.HC, ctx.hc, ctx.client
  c.items[LINEN] = { name = "Linen Cloth", icon = 132889, quality = 1, loaded = true }
  c.items[WOOL] = { name = "Wool Cloth", icon = 132911, quality = 1, loaded = true }
  c.items[SILK] = { name = "Silk Cloth", icon = 132905, quality = 1 }
  c.items[DAGGER] = { name = "Worn Dagger", icon = 135641, quality = 1, loaded = true }
  c.items[RUNE] = { name = "Runecloth", icon = 132903, quality = 1, loaded = true }
  c.items[HEARTH] = { name = "Hearthstone", icon = 134414, quality = 1 }
  c.unknownItems[NONE] = true
  c.bags[0] = { { id = LINEN, count = 20 }, false, { id = LINEN, count = 5 } }
  c.equipped[16] = DAGGER
  HC:RegisterPack("TestItems", { namespace = "ti" })
  HC:RegisterCounter({ id = "ti:items", version = 1, measures = { "sum", "count" },
    dimensions = { { name = "item", cap = 4096 } }, aggregations = { {}, { "item" } } })
  HC:RegisterTracker("ti:loot", { title = "Loot", category = "Testing", counters = { "ti:items" }, description = "Items, for the test." })
  local function label(id)
    local item = c.items[id]
    return item and item.loaded and item.name or "Item " .. id
  end
  HC:RegisterReading("ti:looted", { title = "Things looted", tracker = "ti:loot", counter = "ti:items", scopes = { "session" },
    param = { dim = "item", type = "item", label = label, optional = true, anyLabel = "Any item" } })
  HC:RegisterReading("ti:carried", { title = "Carried: %s", pickTitle = "Carried: pick an item", tracker = "ti:loot", counter = "ti:items",
    scopes = { "now" }, param = { dim = "item", type = "item", label = label }, compute = function() return 7 end })
  HC:RegisterReading("ti:rep", { title = "%s rep", scopes = { "now" }, param = { dim = "faction", type = "faction" },
    compute = function() return 1 end })
  ns.totals["ti:items"] = { s = 2, n = 2, rc = { item = { WOOL, SILK } } }
end

-- run fn(ctx, P, open, got): open(o) opens the picker, got counts its answers and keeps the last
local function with(fn)
  UI.with(function(ctx)
    setup(ctx)
    local P = ctx.hc.ItemPicker
    local got = { n = 0 }
    local function open(o)
      o = o or {}
      return P.Open({ reading = o.reading or "ti:looted", current = o.current, anchor = o.anchor,
        onPick = function(arg) got.n, got.arg, got.open = got.n + 1, arg, P.Frame() end })
    end
    fn(ctx, P, open, got)
    assert.are.same({}, ctx.env.errors)
  end)
end

local ALL = { WOOL, SILK, LINEN, DAGGER }

describe("the item picker", function()
  it("opens with its title and the current item, what was looted, then the bags and what is worn; asks for the names it lacks", function()
    with(function(ctx, P, open, got)
      local K = ctx.hc.Kit
      local before = K.untipped
      assert.is_nil(P.Frame())
      assert.are.same({}, P.Rows())
      local f = open({ current = LINEN })
      assert.are.equal(f, P.Frame())
      assert.are.same({ true, "leather", "Things looted: pick an item", "HardCountersItemPicker" },
        { f:IsShown(), f.kitGround, f.kitTitle, f:GetName() })
      local s = P.Controls()
      assert.are.same({ LINEN, LINEN, true }, { P.Chosen(), s.slot:GetItem(), s.track.kitUsable })
      assert.are.same({ "HardCountersItemPickerBox", "", true }, { s.box:GetName(), s.box:GetText(), s.box:HasFocus() })
      assert.are.same({ true, "Any item" }, { s.any:IsShown(), s.any:GetText() })
      assert.are.same({
        { id = WOOL, name = "Wool Cloth", note = "looted before" },
        { id = SILK, name = "Item 4306", note = "looted before" },
        { id = LINEN, name = "Linen Cloth", note = "in your bags: 25" },
        { id = DAGGER, name = "Worn Dagger", note = "you wear it" } }, P.Rows())
      assert.is_nil(P.Lit())
      assert.is_nil(P.Note())
      assert.is_true(ctx.client.requested[SILK])
      assert.is_nil(ctx.client.requested[WOOL])
      -- a reading that needs an item: its own words for the title, no Any item, nothing to confirm yet
      assert.are.equal(f, open({ reading = "ti:carried" }))
      s = P.Controls()
      assert.are.same({ "Carried: pick an item", false, false }, { f.kitTitle, s.any:IsShown(), s.track.kitUsable })
      assert.is_nil(P.Chosen())
      assert.is_nil(s.slot:GetItem())
      click(s.track)
      assert.is_true(f:IsShown())
      -- it takes the ground of what it was asked from; one at a time
      local hud = _G.CreateFrame("Frame", nil, _G.UIParent)
      hud.kitGround = "glass"
      local g = open({ anchor = hud })
      assert.are.same({ "glass", true, false }, { g.kitGround, g:IsShown(), f:IsShown() })
      assert.are.equal(g, P.Frame())
      assert.are.equal(before, K.untipped)
      assert.are.equal(0, got.n)
      -- nothing to pick an item for
      P.Close()
      assert.is_nil(P.Open(nil))
      assert.is_nil(P.Open({ reading = "no:such" }))
      assert.is_nil(P.Open({ reading = "ti:rep" }))
      assert.is_nil(P.Frame())
      assert.is_true(ctx.HC:Supports("itemPicker"))
    end)
  end)

  it("narrows as you type; Down, Up and Tab go through the list and Enter takes the lit one", function()
    with(function(_, P, open, got)
      local f = open()
      local box = P.Controls().box
      P.Type("cloth")
      assert.are.same({ WOOL, LINEN }, ids(P.Rows()))               -- (silk's name is not known yet)
      P.Type("LIN")
      assert.are.same({ LINEN }, ids(P.Rows()))
      -- as the game does it: the text first, then its script
      box:SetText("cloth")
      script(box, "OnTextChanged", true)
      assert.are.same({ WOOL, LINEN }, ids(P.Rows()))
      assert.are.equal(1, P.Lit())                                  -- (the first match is lit as you type)
      local lit = {}
      for _, key in ipairs({ "DOWN", "DOWN", "DOWN", "UP", "UP", "TAB" }) do
        P.Key(key)
        lit[#lit + 1] = P.Lit()
      end
      assert.are.same({ 2, 1, 2, 1, 2, 1 }, lit)
      P.Key("DOWN")
      script(box, "OnTextChanged", false)                           -- (said twice: nothing changed, the lit one stays)
      assert.are.equal(2, P.Lit())
      P.Type("clot")
      assert.are.equal(1, P.Lit())
      script(box, "OnArrowPressed", "UP")
      assert.are.equal(2, P.Lit())
      script(box, "OnArrowPressed", "LEFT")
      script(box, "OnTabPressed")
      assert.are.equal(1, P.Lit())
      P.Key("DOWN")
      script(box, "OnEnterPressed")
      assert.are.same({ 1, LINEN, false }, { got.n, got.arg, f:IsShown() })
      assert.is_nil(P.Frame())
      P.Key("DOWN")                                                 -- closed: no key does anything
      P.Key("ENTER")
      P.Type("wool")
      assert.are.same({ 1, {} }, { got.n, P.Rows() })
    end)
  end)

  it("Enter takes what the text names: an id, a link, a whole name; else the item chosen", function()
    with(function(ctx, P, open, got)
      open()
      P.Type("14047")
      assert.are.same({ id = RUNE, name = "Runecloth", note = "item id" }, P.Rows()[1])
      P.Key("ENTER")
      assert.are.same({ 1, RUNE }, { got.n, got.arg })
      open()
      P.Type(" " .. C.link(ctx.client, RUNE))
      assert.are.same({ { id = RUNE, name = "Runecloth", note = "item id 14047" } }, P.Rows())
      P.Key("ENTER")
      assert.are.same({ 2, RUNE }, { got.n, got.arg })
      open()
      P.Type("linen cloth")
      P.Key("ENTER")
      assert.are.same({ 3, LINEN }, { got.n, got.arg })
      open()
      P.Type("Runecloth")                                           -- none of the character's: the game knows the name
      assert.are.same({ RUNE }, ids(P.Rows()))
      P.Key("ENTER")
      assert.are.same({ 4, RUNE }, { got.n, got.arg })
      open()
      P.Key("ENTER")                                                -- nothing typed, nothing chosen
      assert.are.equal(4, got.n)
      assert.truthy(P.Frame())
      P.Take(DAGGER)
      P.Key("ENTER")
      assert.are.same({ 5, DAGGER }, { got.n, got.arg })
    end)
  end)

  it("says so when the text names nothing, and takes neither it nor the item chosen before; a part of a name takes the first match", function()
    with(function(_, P, open, got)
      open({ current = LINEN })
      P.Type("Thunderfury")
      assert.are.same({}, P.Rows())
      for _, word in ipairs({ "Thunderfury", "id", "drag", "Shift-click" }) do assert.truthy(P.Note():find(word, 1, true), word) end
      P.Key("ENTER")
      P.Type("99999")                                               -- an id the game does not know
      assert.are.same({}, P.Rows())
      assert.truthy(P.Note():find("99999", 1, true))
      P.Key("ENTER")
      P.Type("12.5")
      P.Key("ENTER")
      assert.are.same({ 0, LINEN }, { got.n, P.Chosen() })
      assert.truthy(P.Frame())
      P.Type("cloth")                                               -- a part of two names: the first is lit, Enter takes it
      assert.is_nil(P.Note())
      assert.are.equal(1, P.Lit())
      P.Key("ENTER")
      assert.are.same({ 1, WOOL }, { got.n, got.arg })
      assert.is_nil(P.Frame())
    end)
  end)

  it("a click on a suggestion picks it and closes, though the press took the cursor out of the field", function()
    with(function(ctx, P, open, got)
      local f = open()
      local box, rows = P.Controls().box, f.page.pool.hover
      box:ClearFocus()
      script(box, "OnEditFocusLost")
      assert.is_true(f:IsShown())
      assert.are.same(ALL, ids(P.Rows()))
      click(rows[1], "RightButton")
      assert.are.equal(0, got.n)
      -- the game's own tooltip for the item, ours under it; ours alone on a client without it
      local spec, lines, asked = rows[1].kitTip(rows[1]), {}, nil
      assert.are.equal("Wool Cloth", spec.title)
      local tt = { AddLine = function(_, text) lines[#lines + 1] = text end, SetItemByID = function(_, id) asked = id end }
      spec.custom(tt)
      assert.are.same({ WOOL, { "looted before", "Click: pick it." } }, { asked, lines })
      lines, tt.SetItemByID = {}, nil
      spec.custom(tt)
      assert.are.same({ "Wool Cloth", "looted before", "Click: pick it." }, lines)
      click(rows[3])
      assert.are.same({ 1, LINEN, false }, { got.n, got.arg, f:IsShown() })
      assert.is_nil(got.open)                                       -- (it was gone before the answer was given)
      assert.is_false(ctx.hc.Menu.IsShown())
    end)
  end)

  it("takes an item dragged or carried onto the slot, the field, a suggestion or itself, puts it back and stays open", function()
    with(function(ctx, P, open, got)
      local c = ctx.client
      local f = open()
      local s, row = P.Controls(), f.page.pool.hover[1]
      local ways = { { s.slot, "OnReceiveDrag" }, { s.slot, "OnClick" }, { s.box, "OnReceiveDrag" }, { s.box, "OnMouseUp" },
        { f, "OnReceiveDrag" }, { f, "OnMouseUp" }, { row, "OnReceiveDrag" }, { row, "OnClick" } }
      for i, way in ipairs(ways) do
        P.Type("wool")
        c.cursor = { "item", RUNE, C.link(c, RUNE) }
        script(way[1], way[2], "LeftButton")
        assert.are.same({ RUNE, i, true, true }, { P.Chosen(), c.cursorCleared, f:IsShown(), s.track.kitUsable }, way[2] .. " " .. i)
        assert.is_nil(c.cursor)
        assert.are.equal(RUNE, s.slot:GetItem())
        assert.are.same({ "", ALL }, { s.box:GetText(), ids(P.Rows()) })     -- (what was typed goes: Enter means this item)
        click(s.slot, i % 2 == 0 and "RightButton" or "LeftButton")          -- a click on it takes it out
        assert.is_nil(P.Chosen())
        assert.is_false(s.track.kitUsable)
      end
      -- nothing carried, or no item: an ordinary click
      script(f, "OnMouseUp", "LeftButton")
      c.cursor = { "spell", 5 }
      script(f, "OnMouseUp", "LeftButton")
      assert.is_nil(P.Chosen())
      assert.are.equal(#ways, c.cursorCleared)
      c.cursor = nil
      assert.are.equal(0, got.n)
      -- it waits for Track it; an item with no name yet is asked for
      P.Take(HEARTH)
      assert.is_true(c.requested[HEARTH])
      click(s.track)
      assert.are.same({ 1, HEARTH, false }, { got.n, got.arg, f:IsShown() })
    end)
  end)

  it("takes a Shift-click while it is open and chat did not, and closes the stack split popup", function()
    with(function(ctx, P, open, got)
      local c, env = ctx.client, ctx.env
      C.shiftClick(env, C.link(c, LINEN), true)                     -- (never opened: nobody listens)
      open()
      P.Close()
      open()                                                        -- (opened twice, listening once)
      env:advance(1)
      C.shiftClick(env, C.link(c, RUNE), true)
      env:advance(0.1)
      assert.are.same({ RUNE, 1, 0 }, { P.Chosen(), c.splitHidden, got.n })
      assert.truthy(P.Frame())
      -- a chat box is open: the link is in there
      c.chatWindow = {}
      C.shiftClick(env, C.link(c, WOOL), true)
      env:advance(0.1)
      assert.are.same({ RUNE, 1 }, { P.Chosen(), c.splitHidden })
      -- closed: the popup is the player's own
      c.chatWindow = nil
      P.Close()
      C.shiftClick(env, C.link(c, DAGGER), true)
      env:advance(0.1)
      assert.is_nil(P.Chosen())
      assert.is_false(P.Take(DAGGER))
      assert.are.same({ 1, 0 }, { c.splitHidden, got.n })
      open()
      assert.is_nil(P.Chosen())
    end)
  end)

  it("Any item answers with none; Cancel, Escape and the X pick nothing; the answer comes once, and may open another", function()
    with(function(_, P, open, got)
      local f = open({ current = LINEN })
      click(P.Controls().any)
      assert.are.same({ 1, false }, { got.n, f:IsShown() })
      assert.is_nil(got.arg)
      open({ current = LINEN })
      click(P.Controls().cancel)
      assert.is_false(f:IsShown())
      open({ current = LINEN })
      script(P.Controls().box, "OnEscapePressed")
      assert.is_false(f:IsShown())
      open({ current = LINEN })
      f:Hide()                                                      -- (the X, Escape out of the field, a stun)
      assert.is_nil(P.Frame())
      assert.is_false(P.Confirm())
      assert.are.equal(1, got.n)
      local second
      P.Open({ reading = "ti:looted", current = WOOL, onPick = function() second = open({ reading = "ti:carried" }) end })
      assert.is_true(P.Confirm())
      assert.are.same({ f, f, true, "Carried: pick an item" }, { second, P.Frame(), f:IsShown(), f.kitTitle })
      assert.are.equal(1, got.n)
    end)
  end)

  it("fills in a name that loads later, once for a burst of them, and leaves the lit one lit", function()
    with(function(ctx, P, open)
      local c, env = ctx.client, ctx.env
      open()
      P.Type("silk")
      assert.are.same({}, P.Rows())
      local drawn, real = 0, P.Refresh
      P.Refresh = function() drawn = drawn + 1; real() end
      c:loadItem(SILK)
      for _ = 1, 10 do env:fire("ITEM_DATA_LOAD_RESULT", SILK, true) end
      env:fire("GET_ITEM_INFO_RECEIVED", SILK, true)
      env:advance(0.3)
      assert.are.same({ 1, { { id = SILK, name = "Silk Cloth", note = "looted before" } } }, { drawn, P.Rows() })
      assert.is_nil(P.Note())
      P.Type("")
      P.Key("DOWN")
      P.Key("DOWN")
      env:fire("GET_ITEM_INFO_RECEIVED", SILK, true)
      env:advance(0.3)
      assert.are.same({ 2, 2, "Silk Cloth" }, { drawn, P.Lit(), P.Rows()[2].name })
      P.Close()
      env:fire("ITEM_DATA_LOAD_RESULT", SILK, true)
      env:advance(0.3)
      assert.are.equal(2, drawn)
      P.Refresh = real
    end)
  end)

  it("shows no menu, closes one that is open, and forgets the last text when it opens again", function()
    with(function(ctx, P, open)
      local Menu = ctx.hc.Menu
      local anchor = _G.CreateFrame("Button", nil, _G.UIParent)
      Menu.Show(anchor, { { text = "One" } })
      assert.is_true(Menu.IsShown())
      open()
      assert.is_false(Menu.IsShown())
      local menus, real = 0, Menu.Show
      Menu.Show = function() menus = menus + 1 end
      P.Type("Thunder")
      P.Take(WOOL)
      P.Type("Thunder")
      P.Key("ENTER")
      assert.truthy(P.Note())
      P.Close()
      open()
      Menu.Show = real
      assert.are.same({ 0, "", ALL }, { menus, P.Controls().box:GetText(), ids(P.Rows()) })
      assert.is_nil(P.Chosen())
      assert.is_nil(P.Lit())
      assert.is_nil(P.Note())
    end)
  end)
end)

describe("the kit's item slot", function()
  it("holds an item, takes a drop, says when it is clicked, wants a tooltip and is on the pattern page", function()
    UI.with(function(ctx)
      local K, c = ctx.hc.Kit, ctx.client
      local before = K.untipped
      local p = K.Ground(_G.CreateFrame("Frame", nil, _G.UIParent), "glass")
      local dropped, clicked = {}, 0
      local s = K.ItemSlot(p, { title = "An item" }, { onDrop = function(id) dropped[#dropped + 1] = id end,
        onClick = function(self) clicked = clicked + 1; self:SetItem(nil) end })
      assert.are.same({ "itemslot", "glass", 40, false, true }, { s.kitKind, s.kitGround, s:GetWidth(), s.icon:IsShown(), s.plus:IsShown() })
      click(s)                                                      -- empty: nothing to say
      s:SetItem(LINEN)
      assert.are.same({ LINEN, true, false, 0 }, { s:GetItem(), s.icon:IsShown(), s.plus:IsShown(), #dropped })
      c.cursor = { "item", WOOL, "link" }
      script(s, "OnReceiveDrag")
      assert.are.same({ WOOL, { WOOL }, 1, 0 }, { s:GetItem(), dropped, c.cursorCleared, clicked })
      click(s, "RightButton")
      assert.are.equal(1, clicked)
      assert.is_nil(s:GetItem())
      -- one that can't be used leaves the item on the cursor
      s:SetUsable(false)
      c.cursor = { "item", WOOL, "link" }
      script(s, "OnReceiveDrag")
      assert.is_nil(s:GetItem())
      assert.are.same({ 1, { "item", WOOL, "link" } }, { c.cursorCleared, c.cursor })
      c.cursor = nil
      assert.are.equal(before, K.untipped)
      assert.are.equal(24, K.ItemSlot(p, nil, { size = 24 }):GetWidth())
      assert.are.equal(before + 1, K.untipped)
      local page = K.Pattern(true)
      for _, half in ipairs(page.halves) do assert.are.equal("itemslot", half.controls.slot.kitKind) end
      assert.are.equal(before + 1, K.untipped)
      K.Pattern(false)
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)

describe("a reading that takes an item", function()
  it("is asked about in the picker, any other member in the menu", function()
    with(function(ctx, P, _, got)
      local ns = ctx.hc
      local B = ns.Boards
      local anchor = _G.CreateFrame("Button", nil, _G.UIParent)
      local function answer(arg) got.n, got.arg = got.n + 1, arg end
      assert.is_nil(menuOf(ns, function() B.MemberMenu(anchor, "ti:carried", answer, LINEN) end))
      assert.are.equal(LINEN, P.Chosen())
      P.Take(WOOL)
      P.Confirm()
      assert.are.same({ 1, WOOL }, { got.n, got.arg })
      local items = menuOf(ns, function() B.MemberMenu(anchor, "ti:rep", answer) end)
      assert.are.same({ "#... rep", "Nothing counted yet: play a little, or type one", "Other..." }, texts(items))
      assert.is_nil(P.Frame())
    end)
  end)

  it("is asked about by + Tile and Add tile even when it can do without one; a caller with no place to ask adds it at once", function()
    with(function(ctx, P)
      local ns, HC = ctx.hc, ctx.HC
      local M, B = ns.BoardModel, ns.Boards
      local anchor = _G.CreateFrame("Button", nil, _G.UIParent)
      local b = M.AddTargets()[1]
      assert.are.equal(1, #M.AddTargets())
      local n = #b.tiles
      local function last() local t = b.tiles[#b.tiles]; return { #b.tiles - n, t.reading, t.arg } end
      local function add() find(menuOf(ns, function() B.AddReadingMenu(anchor, b) end), "Things looted").func() end
      add()
      assert.are.equal("Things looted: pick an item", P.Frame().kitTitle)
      assert.are.equal(n, #b.tiles)
      P.Take(LINEN)
      P.Confirm()
      assert.are.same({ 1, "ti:looted", LINEN }, last())
      add()
      click(P.Controls().any)
      assert.are.same({ 2, "ti:looted" }, last())
      add()
      P.Close()
      assert.are.equal(n + 2, #b.tiles)
      -- the Explorer's Add tile, a pack window's
      HC:AddTile("ti:looted", anchor)
      assert.are.equal(n + 2, #b.tiles)
      P.Type("wool cloth")
      P.Key("ENTER")
      assert.are.same({ 3, "ti:looted", WOOL }, last())
      HC:AddTile("ti:looted", anchor, RUNE)                         -- (the caller named it)
      assert.is_nil(P.Frame())
      assert.are.same({ 4, "ti:looted", RUNE }, last())
      HC:AddTile("ti:looted")                                       -- (no anchor)
      assert.is_nil(P.Frame())
      assert.are.same({ 5, "ti:looted" }, last())
      if ctx.farmer then
        find(menuOf(ns, function() B.AddReadingMenu(anchor, b) end), "Items looted").func()
        assert.are.same({ "Items looted: pick an item", "Any item", true },
          { P.Frame().kitTitle, P.Controls().any:GetText(), P.Controls().any:IsShown() })
        find(menuOf(ns, function() B.AddReadingMenu(anchor, b) end), "In bags: pick an item").func()
        assert.are.same({ "In bags: pick an item", false }, { P.Frame().kitTitle, P.Controls().any:IsShown() })
        P.Close()
        assert.are.equal(n + 5, #b.tiles)
      end
    end)
  end)

  it("a tile's Showing sets the item, from its menu and from its form; everything that shows the tile is drawn again", function()
    with(function(ctx, P)
      local ns = ctx.hc
      local M, B, F = ns.BoardModel, ns.Boards, ns.Form
      local b = M.Create(nil, { name = "Loot", shown = true })
      local t = M.AddReading(b, "ti:looted", nil, nil, LINEN)
      B.Refresh(b.id, true)
      local item = pick(menuOf(ns, function() B.TileMenu(B.Frame(b.id), b, 1) end), "Showing: Linen Cloth (change)")
      item.func()
      assert.are.same({ LINEN, "glass" }, { P.Chosen(), P.Frame().kitGround })     -- (over the HUD: on its ground)
      local explorer, boards = 0, 0
      ns.RefreshExplorer = function() explorer = explorer + 1 end
      ns.RefreshBoards = function() boards = boards + 1 end
      P.Take(WOOL)
      assert.are.equal(LINEN, t.arg)
      P.Confirm()
      assert.are.same({ WOOL, true, true }, { t.arg, explorer > 0, boards > 0 })
      -- the form: a button with the item's name that opens the picker, no list
      local form = B.EditTile(b, 1, "value")
      local function showing()
        for _, r in ipairs(F.Rows()) do if r.caption and r.caption:GetText() == "SHOWING" then return r end end
      end
      local r = showing()
      assert.are.same({ "choice", "menu", "Wool Cloth" }, { r.kind, r.control.kitKind, r.control:GetText() })
      assert.is_nil(r.item.sub)
      assert.are.equal("Click: choose another.", r.control.kitTip(r.control).click)
      assert.is_nil(menuOf(ns, function() click(r.control) end))
      assert.are.same({ WOOL, "leather" }, { P.Chosen(), P.Frame().kitGround })
      assert.is_true(form:IsShown())
      P.Take(LINEN)
      P.Confirm()
      assert.are.same({ LINEN, "Linen Cloth", true }, { t.arg, showing().control:GetText(), form:IsShown() })
      click(showing().control)
      click(P.Controls().any)
      assert.is_nil(t.arg)
      assert.are.equal("Any item", showing().control:GetText())
    end)
  end)

  it("falls back to the menu until the game was started again: the picker is a new file", function()
    with(function(ctx)
      local ns, HC = ctx.hc, ctx.HC
      local M, B, F = ns.BoardModel, ns.Boards, ns.Form
      local Picker = ns.ItemPicker
      ns.ItemPicker = nil
      local anchor = _G.CreateFrame("Button", nil, _G.UIParent)
      local got
      local items = menuOf(ns, function() B.MemberMenu(anchor, "ti:looted", function(arg) got = arg end) end)
      assert.are.same({ "#Things looted", "Any item", "Recent:", "Wool Cloth", "Item 4306",
        "Or close this menu, then drag an item from your bags onto a board", "Other..." }, texts(items))
      pick(items, "Wool Cloth").func()
      assert.are.equal(WOOL, got)
      -- one that can do without an item is added at once, as before
      local b = M.AddTargets()[1]
      local n = #b.tiles
      find(menuOf(ns, function() B.AddReadingMenu(anchor, b) end), "Things looted").func()
      HC:AddTile("ti:looted", anchor)
      assert.are.equal(n + 2, #b.tiles)
      assert.is_nil(b.tiles[#b.tiles].arg)
      -- the form has the list on its button
      local own = M.Create(nil, { name = "Loot", shown = true })
      local t = M.AddReading(own, "ti:looted", nil, nil, LINEN)
      B.EditTile(own, 1, "value")
      local r
      for _, x in ipairs(F.Rows()) do if x.caption and x.caption:GetText() == "SHOWING" then r = x end end
      assert.are.same({ "choice", "Linen Cloth" }, { r.kind, r.control:GetText() })
      pick(r.item.sub, "Wool Cloth").func()
      assert.are.equal(WOOL, t.arg)
      ns.ItemPicker = Picker
    end)
  end)
end)
