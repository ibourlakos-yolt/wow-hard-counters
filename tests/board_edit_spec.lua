-- 0.7.4: a tile's and a board's quick menu and their edit forms (one description, two faces), the colours of a name and
-- a number, the three views, and where a new board lands on the HUD (UI/Boards.lua; the numbers behind them are
-- BoardModel's: boards_spec, placement_spec; the form by itself: form_spec).
require("bootstrap")
local UI = require("ui_boot")

local function click(b, button) b:GetScript("OnClick")(b, button or "LeftButton") end

-- a menu's items in short: "#CAPTION", "-" for a separator, else the text
local function texts(items)
  local out = {}
  for i, it in ipairs(items) do out[i] = it.separator and "-" or (it.title and "#" .. it.text) or it.text end
  return out
end

local function pick(items, text)
  for _, it in ipairs(items) do if it.text == text then return it end end
  return nil
end

local function group(groups, key)
  for _, g in ipairs(groups) do if g.key == key then return g end end
  return nil
end

local function keys(groups)
  local out = {}
  for i, g in ipairs(groups) do out[i] = g.key end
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

-- a board on the HUD with a tile that has periods and one that has none to choose
local function board(ctx)
  local ns = ctx.hc
  local M, B = ns.BoardModel, ns.Boards
  local b = M.Create(nil, { name = "Edits", shown = true })
  local gold = M.AddReading(b, "hc:gold")
  local rested = M.AddReading(b, "hc:rested")
  B.Refresh(b.id, true)
  return b, gold, rested
end

-- a font string that remembers the colour it was last given
local function watch(fs)
  fs.SetTextColor = function(_, r, g, b, a) fs.last = { r, g, b, a } end
  return fs
end

describe("a tile's quick menu", function()
  it("has its details and the form first, its settings under two captions, then its place and its end; the same in the window", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local M, B = ns.BoardModel, ns.Boards
      assert.is_true(ctx.HC:Supports("menuControls"))
      local b, gold = board(ctx)
      local items = menuOf(ns, function() B.TileMenu(B.Frame(b.id), b, 1) end)
      local groups = B.TileGroups(gold, b)
      assert.are.same({ "value", "look" }, keys(groups))
      local want = { "#" .. M.TileLabel(gold, b), "Value details", "Edit in a form...", "-", "#VALUE" }
      for _, t in ipairs(texts(group(groups, "value").items)) do want[#want + 1] = t end
      want[#want + 1] = "#APPEARANCE"
      for _, t in ipairs(texts(group(groups, "look").items)) do want[#want + 1] = t end
      for _, t in ipairs({ "-", "On HUD", "Move...", "Copy to board", "-", "Delete tile" }) do want[#want + 1] = t end
      assert.are.same(want, texts(items))
      assert.is_true(pick(items, "On HUD").checked)
      assert.are.same({ "Move to top", "Move up", "Move down", "Move to bottom", "Move to board" }, texts(pick(items, "Move...").sub))
      local value, look = texts(group(groups, "value").items), texts(group(groups, "look").items)
      assert.are.same({ "Counts", "Scope", "Show as", "Set a target..." }, { value[1], value[3], value[4], value[5] })
      assert.truthy(value[2]:find("^Includes: "))
      assert.are.same({ "Rename", "Display", "Size", "Name colour", "Number colour" }, { look[1], look[2], look[3], look[4], look[5] })
      assert.is_true(items[#items].danger)
      -- a reading with one period has none to choose
      items = menuOf(ns, function() B.TileMenu(B.Frame(b.id), b, 2) end)
      assert.is_nil(pick(items, "Scope"))
      assert.truthy(pick(items, "Counts"))
      -- a heading: its text is all it has
      M.AddTile(b, "label", { text = "Money" })
      items = menuOf(ns, function() B.TileMenu(B.Frame(b.id), b, 3) end)
      assert.are.same({ "#Money", "Edit in a form...", "-", "#APPEARANCE", "Rename", "-", "Move...", "Copy to board", "-", "Remove" },
        texts(items))
      -- (HC-118) one menu wherever it opens: a card of the Boards tab has the HUD's own, item for item
      local card
      for _, e in ipairs(M.CollectionTiles()) do if e.tile == gold then card = e end end
      assert.are.same(want, texts(menuOf(ns, function() ns.BoardsCardMenu(_G.UIParent, card) end)))
      -- the Explorer's Edit... lists the settings, the form first
      local edit = B.TileEditItems(gold, b)
      assert.are.same({ "Edit in a form...", "-", "#VALUE" }, { texts(edit)[1], texts(edit)[2], texts(edit)[3] })
      -- before the game is started again there is no form (a new file): nothing offers it
      local Form = ns.Form
      ns.Form = nil
      items = menuOf(ns, function() B.TileMenu(B.Frame(b.id), b, 1) end)
      assert.is_nil(pick(items, "Edit in a form..."))
      assert.are.equal("Counts", B.TileEditItems(gold, b)[2].text)
      assert.is_nil(B.EditTile(b, 1))
      assert.is_nil(B.EditBoardForm(b))
      B.RefreshAll(true)
      ns.Form = Form
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)

describe("a board's quick menu", function()
  it("goes by group: its clock, what it shows, how and when, editing it, where it is, copies, its end; the same wherever it opens", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local B = ns.Boards
      local b = board(ctx)
      local f = B.Frame(b.id)
      local want = { "#Edits", "Pause", "Stop (freeze the numbers)", "Reset (from zero)", "Bookmark this", "Mark in timeline", "-",
        "View", "Scope", "-", "Appearance", "Behaviour", "-", "Edit in a form...", "Edit on screen", "+ Tile", "Rename...", "-",
        "On HUD", "Show now", "Reset position" }
      local _, count = ns.BoardModel.BoardPlace(b)
      if count > 1 then want[#want + 1] = "Move in the list" end
      for _, t in ipairs({ "-", "Duplicate", "Save as preset", "-", "Delete board" }) do want[#want + 1] = t end
      local items = menuOf(ns, function() B.BoardMenu(f, b) end)
      assert.are.same(want, texts(items))
      assert.are.same(want, texts(menuOf(ns, function() B.StripMenu(f.strip, b) end)))
      assert.are.same({ "Full board", "Synopsis (one line)", "Minified (name only)" }, texts(pick(items, "View").sub))
      assert.are.same({ "Opacity", "Background", "Background opacity", "Name colour", "Number colour", "Scale", "-", "Reset look" },
        texts(pick(items, "Appearance").sub))
      assert.are.same({ "In combat", "In instances", "Only during a dungeon run", "Faded until the mouse is over it" },
        texts(pick(items, "Behaviour").sub))
      -- what an item offers follows the board's state: on the HUD or not, being edited or not
      assert.is_true(pick(items, "On HUD").checked)
      assert.is_falsy(pick(items, "Show now").disabled)
      assert.is_falsy(pick(items, "Edit on screen").checked)
      pick(items, "Edit on screen").func()
      assert.is_true(B.IsEditing(b.id))
      assert.is_true(pick(B.BoardMenuItems(b), "Edit on screen").checked)
      pick(B.BoardMenuItems(b), "Edit on screen").func()
      assert.is_falsy(B.IsEditing(b.id))
      pick(B.BoardMenuItems(b), "On HUD").func()
      assert.is_false(b.shown)
      local off = B.BoardMenuItems(b)
      assert.are.same(want, texts(off))
      assert.are.same({ false, true, true }, { pick(off, "On HUD").checked, pick(off, "Show now").disabled, pick(off, "Reset position").disabled })
      pick(off, "On HUD").func()
      assert.are.same({ true, true }, { b.shown, B.Frame(b.id):IsShown() })
      -- (HC-118) the Boards tab's and the Explorer's menu of a board is the HUD's own, item for item
      assert.are.same(want, texts(menuOf(ns, function() ns.BoardsBoardMenu(_G.UIParent, b) end)))
      assert.are.same(want, texts(menuOf(ns, function() ns.BoardMenu(b, _G.UIParent) end)))
      -- the Explorer's More...: the same items, less the ones it has as buttons
      local more
      for _, a in ipairs(ns.BoardCatalog.BoardActions(b)) do if a.items then more = a.items(_G.UIParent) end end
      for _, t in ipairs({ "Pause", "Reset (from zero)", "+ Tile", "Edit on screen", "On HUD" }) do assert.is_nil(pick(more, t), t) end
      for _, t in ipairs({ "Stop (freeze the numbers)", "Scope", "Behaviour", "Show now", "Duplicate", "Delete board" }) do
        assert.truthy(pick(more, t), t)
      end
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("sets opacities and the scale by slider; the scale leaves the board's corner where it is", function()
    UI.with(function(ctx)
      local B, M = ctx.hc.Boards, ctx.hc.BoardModel
      local b = board(ctx)
      local f = B.Frame(b.id)
      local look = B.LookItems(b)
      local opacity, back, scale = pick(look, "Opacity").slider, pick(look, "Background opacity").slider, pick(look, "Scale").slider
      assert.are.same({ 20, 100, 1, 100 }, { opacity.min, opacity.max, opacity.step, opacity.get() })
      assert.are.same({ 0, 100, 1, 72 }, { back.min, back.max, back.step, back.get() })
      assert.are.same({ 50, 200, 5, 100 }, { scale.min, scale.max, scale.step, scale.get() })
      local row = f.rowFrames[1]
      opacity.set(41, false)
      assert.are.same({ 0.41, 41 }, { b.alpha, opacity.get() })
      back.set(93, true)
      assert.are.equal(0.93, b.bgAlpha)
      b.pos = { "TOPLEFT", 200, -100, "TOPLEFT" }
      scale.set(200, false)
      assert.are.equal(2, f:GetScale())
      assert.are.same({ "TOPLEFT", 100, -50, "TOPLEFT" }, b.pos)
      assert.are.equal(row, f.rowFrames[1])                       -- (dragging it makes no row again)
      pick(look, "Reset look").func()
      assert.are.same({ 1, 1, 1 }, { b.scale, M.BoardAlpha(b), f:GetScale() })
      assert.are.same({ "TOPLEFT", 200, -100, "TOPLEFT" }, b.pos)
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)

describe("the edit forms", function()
  it("a board's has four tabs, says why a name is refused, and closes when the board is deleted", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local M, B, F = ns.BoardModel, ns.Boards, ns.Form
      local b = board(ctx)
      M.Create(nil, { name = "Taken" })
      local f = B.EditBoardForm(b)
      assert.truthy(f)
      local tab, all = F.Tab()
      assert.are.same({ "board", { "board", "value", "look", "behaviour" }, "Board: Edits" }, { tab, all, f.kitTitle })
      local rows = F.Rows()
      assert.are.same({ "text", "choice", "toggle" }, { rows[1].kind, rows[2].kind, rows[3].kind })
      assert.are.equal("Full board", rows[2].control:GetText())
      local name = rows[1].control
      name:SetText("taken")
      name:GetScript("OnEnterPressed")(name)
      assert.are.same({ "Edits", "Edits", "Another board has this name." }, { b.name, name:GetText(), f.note:GetText() })
      name:SetText("Renamed")
      name:GetScript("OnEnterPressed")(name)
      assert.are.same({ "Renamed", "Board: Renamed" }, { b.name, f.kitTitle })
      -- off the HUD and back
      click(F.Rows()[3].control)
      assert.are.same({ false, false }, { b.shown, B.Frame(b.id):IsShown() })
      click(F.Rows()[3].control)
      assert.are.same({ true, true }, { b.shown, B.Frame(b.id):IsShown() })
      -- a change made elsewhere shows in the form
      B.SetView(b, "minified")
      assert.are.equal("Minified (name only)", F.Rows()[2].control:GetText())
      -- on a tab of the caller's choice; every tab draws
      for _, key in ipairs(all) do
        assert.truthy(B.EditBoardForm(b, key))
        assert.are.equal(key, (F.Tab()))
        assert.is_true(#F.Rows() > 0)
      end
      pick(B.BoardMenuItems(b), "Delete board").func()
      _G.StaticPopupDialogs.HARDCOUNTERS_CONFIRM.OnAccept()
      assert.is_nil(M.Get(b.id))
      assert.is_nil(F.Frame())
      assert.is_false(f:IsShown())
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("a tile's has two, takes its name and target typed, follows it to another board and closes when it is deleted", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local M, B, F = ns.BoardModel, ns.Boards, ns.Form
      local b, gold = board(ctx)
      local other = M.Create(nil, { name = "Other", shown = true })
      local f = B.EditTile(b, 1, "value")
      local tab, all = F.Tab()
      assert.are.same({ "value", { "value", "look" } }, { tab, all })
      local function row(caption)
        for _, r in ipairs(F.Rows()) do if r.caption and r.caption:GetText() == caption then return r end end
      end
      assert.are.equal("this character", row("COUNTS").control:GetText())
      assert.truthy(row("INCLUDES"))
      local target = row("TARGET").control
      target:SetText("2.5")                                        -- gold, as the ask box takes it
      target:GetScript("OnEnterPressed")(target)
      assert.are.same({ 25000, "2.5" }, { gold.target, row("TARGET").control:GetText() })
      target:SetText("lots")
      target:GetScript("OnEnterPressed")(target)
      assert.are.same({ 25000, "2.5", "A target is a number." }, { gold.target, target:GetText(), f.note:GetText() })
      target:SetText("")
      target:GetScript("OnEnterPressed")(target)
      assert.is_nil(gold.target)
      B.EditTile(b, 1, "look")
      local name = row("NAME").control
      name:SetText("My gold")
      name:GetScript("OnEnterPressed")(name)
      assert.are.same({ "My gold", "Tile: My gold" }, { gold.name, f.kitTitle })
      -- moved to another board: still the same tile
      M.MoveTo(b, 1, other)
      B.RefreshAll(true)
      assert.is_true(f:IsShown())
      M.RemoveTile(other, 1)
      B.RefreshAll(true)
      assert.is_nil(F.Frame())
      assert.is_false(f:IsShown())
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("offers the members of a reading that takes one as a list on the field's own button", function()
    UI.with(function(ctx)
      local ns, HC = ctx.hc, ctx.HC
      local M, B, F = ns.BoardModel, ns.Boards, ns.Form
      HC:RegisterPack("TestOne", { namespace = "to" })
      HC:RegisterReading("to:one", { title = "%s seen", scopes = { "now" }, compute = function() return 1 end,
        param = { dim = "what", type = "enum", members = { "cats", "dogs" }, label = function(k) return k end } })
      local b = M.Create(nil, { name = "Pets", shown = true })
      local t = M.AddReading(b, "to:one", nil, nil, "cats")
      B.Refresh(b.id, true)
      assert.is_nil(pick(B.TileSettingsItems(t, b), "Showing: cats (change)").sub)       -- (the menu opens its own list)
      B.EditTile(b, 1)
      local r
      for _, x in ipairs(F.Rows()) do if x.caption and x.caption:GetText() == "SHOWING" then r = x end end
      assert.are.same({ "choice", "cats" }, { r.kind, r.control:GetText() })
      pick(r.item.sub, "dogs").func()
      assert.are.equal("dogs", t.arg)
      for _, x in ipairs(F.Rows()) do if x.caption and x.caption:GetText() == "SHOWING" then r = x end end
      assert.are.equal("dogs", r.control:GetText())
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)

describe("the colours of a name, a number and the background", function()
  local function colourOf(B, tile, b, text) return pick(group(B.TileGroups(tile, b), "look").items, text) end

  it("draw as set, on the tile or its board, without making a row again; nothing set is the default", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local M, B, K = ns.BoardModel, ns.Boards, ns.Kit
      local b, gold = board(ctx)
      local f = B.Frame(b.id)
      local w
      for _, r in ipairs(f.rowFrames) do if r.row.tiles[1] == 1 then w = r end end
      watch(w.label)
      watch(w.value)
      B.Refresh(b.id)
      local grey = { K.Color("faint", "glass") }
      assert.are.same(grey, w.label.last)
      colourOf(B, gold, b, "Number colour").color.set(0.2, 0.4, 0.8, 0.5)
      assert.are.same({ 0.2, 0.4, 0.8, 0.5 }, { M.TileColor(gold, b) })
      assert.are.same({ M.TileColor(gold, b) }, w.value.last)
      assert.are.same(grey, w.label.last)                          -- (the name is coloured apart)
      assert.are.equal("#3366cc 50%", colourOf(B, gold, b, "Number colour").value)
      colourOf(B, gold, b, "Name colour").color.set(0.5, 0.6, 0.7, 1)
      assert.are.same({ 0.5, 0.6, 0.7, 1 }, w.label.last)
      colourOf(B, gold, b, "Number colour").color.set(nil)
      colourOf(B, gold, b, "Name colour").color.set(nil)
      assert.is_nil(M.TileColorKey(gold))
      assert.is_nil(M.TileLabelColorKey(gold))
      assert.are.same({ 1, 1, 1, 1 }, w.value.last)
      assert.are.same(grey, w.label.last)
      -- the board's: every tile without one of its own
      local look = B.LookItems(b)
      assert.are.equal("The default (grey)", pick(look, "Name colour").sub[1].text)
      assert.is_true(pick(look, "Name colour").sub[1].checked)
      assert.are.equal("White", (pick(look, "Number colour").sub[1].text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
      assert.is_true(pick(look, "Number colour").sub[1].checked)
      pick(look, "Name colour").color.set(0.2, 0.4, 0.8, 1)
      pick(look, "Number colour").sub[2].func()                    -- Gold
      assert.are.same({ 0.2, 0.4, 0.8, 1 }, w.label.last)
      assert.are.same({ 1, 0.82, 0, 1 }, w.value.last)
      assert.are.equal("The board's (#3366cc)", colourOf(B, gold, b, "Name colour").sub[1].text)
      assert.are.equal("The board's (Gold)", colourOf(B, gold, b, "Number colour").sub[1].text)
      assert.are.equal(w, f.rowFrames[2])                          -- (the same row all along, under the header)
      -- the one line takes both
      B.SetView(b, "synopsis")
      local line = f.strip.text:GetText()
      assert.truthy(line:find("|cff3366cc", 1, true))
      assert.truthy(line:find("|cffffd100", 1, true))
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("come from the game's picker too, live; Cancel puts back what was kept, a name as a name", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local M, B = ns.BoardModel, ns.Boards
      local b, gold = board(ctx)
      -- no picker in this client: Custom... says so
      local custom = pick(colourOf(B, gold, b, "Number colour").sub, "Custom...")
      assert.is_true(custom.disabled)
      assert.truthy(custom.tip:find("not available", 1, true))
      local asked
      ns.wow.canPickColor = function() return true end
      ns.wow.pickColor = function(o) asked = o; return true end
      M.SetTileColor(gold, "gold")
      custom = pick(colourOf(B, gold, b, "Number colour").sub, "Custom...")
      assert.are.same({ false, false }, { custom.disabled, custom.checked })
      custom.func()
      assert.are.same({ 1, 0.82, 0, 1, true }, { asked.r, asked.g, asked.b, asked.a, asked.hasOpacity })
      asked.onChange(0.2, 0.4, 0.8, 0.5)
      assert.are.same({ 0.2, 0.4, 0.8, 0.5 }, M.TileColorKey(gold))
      assert.is_true(pick(colourOf(B, gold, b, "Number colour").sub, "Custom...").checked)
      asked.onCancel()
      assert.are.equal("gold", M.TileColorKey(gold))
      -- the form's swatch asks for the same
      local item = colourOf(B, gold, b, "Number colour")
      local back = item.color.hold()
      item.color.set(0, 0, 1, 1)
      back()
      assert.are.equal("gold", M.TileColorKey(gold))
      -- the background: its colour and its opacity
      local bg = pick(B.LookItems(b), "Background")
      assert.are.equal("Slate", bg.value)
      pick(bg.sub, "Custom...").func()
      asked.onChange(0.2, 0.4, 0.8, 0.5)
      assert.are.same({ 0.2, 0.4, 0.8, 0.5 }, { M.BoardBg(b) })
      assert.are.equal("#3366cc", pick(B.LookItems(b), "Background").value)
      asked.onCancel()
      assert.is_nil(b.bg)
      assert.is_nil(b.bgAlpha)
      -- its code: six digits keep the opacity, eight set it
      assert.are.same({ 0.2, 0.4, 0.8, 0.72 }, bg.color.fromHex("#3366cc"))
      assert.are.same({ 0.2, 0.4, 0.8, 0.6 }, bg.color.fromHex("3366cc99"))
      assert.is_nil(bg.color.fromHex("blue"))
      assert.are.equal("3366cc", bg.color.toHex(0.2, 0.4, 0.8, 0.5))
      bg.color.set(0.2, 0.4, 0.8, 0.5)
      bg.color.set(nil)
      assert.are.equal("slate", M.BgKey(b))
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)

describe("a board's three views", function()
  it("fold it to one line or to its name, from the menu; hovered it shows whole; a click on the name opens it", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local M, B, K = ns.BoardModel, ns.Boards, ns.Kit
      local b = board(ctx)
      local f = B.Frame(b.id)
      local tip
      K.ShowTip = function(_, spec) tip = spec end
      local function view(i) pick(B.BoardMenuItems(b), "View").sub[i].func() end
      local function enter() f.strip:GetScript("OnEnter")(f.strip) end
      local function leave() f.strip:GetScript("OnLeave")(f.strip) end
      -- the synopsis: the clock's dot, a flyout without the header
      view(2)
      assert.are.same({ "synopsis", true, true, 260 }, { M.BoardView(b), f.strip:IsShown(), f.strip.dot:IsShown(), f:GetWidth() })
      enter()
      assert.is_true(f.fly:IsShown())
      assert.are_not.equal("run", f.fly.rowFrames[1].row.kind)
      assert.are.same({ "Board, synopsis", 2 }, { tip.kind, #tip.hints })
      leave()
      -- minified: the name, nothing else, in a frame made to it
      view(3)
      assert.are.same({ "minified", true, false }, { M.BoardView(b), f.strip:IsShown(), f.strip.dot:IsShown() })
      assert.truthy(f.strip.text:GetText():find("Edits", 1, true))
      assert.is_nil(f.strip.text:GetText():find("Gold", 1, true))
      assert.are.equal(M.MiniWidth(50), f:GetWidth())               -- (every text is 50 wide in this client)
      assert.are.equal("TOPLEFT", (f:GetPoint(1)))
      assert.are.equal(M.HEIGHT.strip, f:GetHeight())
      enter()
      assert.are.same({ true, 260, "run" }, { f.fly:IsShown(), f.fly:GetWidth(), f.fly.rowFrames[1].row.kind })
      assert.is_false(f.fly.rowFrames[1].pause:IsShown())           -- (it takes no mouse: no buttons)
      assert.are.equal("Board, minified", tip.kind)
      -- edited, it is whole, and its name bar says what it is folded to
      leave()
      B.EditBoard(b.id, true)
      assert.are.same({ false, 260 }, { f.strip:IsShown(), f:GetWidth() })
      assert.truthy(f.nameBar.text:GetText():find("(minified)", 1, true))
      B.EditBoard(b.id, false)
      assert.are.equal(M.MiniWidth(50), f:GetWidth())
      -- a right-click is the menu, a click the full board; the clock runs on
      enter()
      click(f.strip, "RightButton")
      assert.is_true(ns.Menu.IsShown())
      ns.Menu.Hide()
      click(f.strip, "LeftButton")
      assert.are.same({ "full", false, false, 260 }, { M.BoardView(b), f.strip:IsShown(), f.fly:IsShown(), f:GetWidth() })
      assert.are.equal("running", (M.BoardState(b)))
      assert.are.equal(f.fullH, f:GetHeight())
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("hold a board by its top left corner whatever it was anchored by", function()
    UI.with(function(ctx)
      local B, M = ctx.hc.Boards, ctx.hc.BoardModel
      local b = board(ctx)
      b.pos = { "CENTER", 10, 20, "CENTER" }
      B.Refresh(b.id, true)
      B.SetView(b, "minified")
      assert.are.same({ "TOPLEFT", 100, 500, "BOTTOMLEFT" }, b.pos)      -- (where this client says every frame is)
      -- folded from the start and never moved: held there on screen, its saved place untouched
      local c = M.Create(nil, { name = "Folded", shown = true })
      c.pos = { "CENTER", 10, 20, "CENTER" }
      M.SetView(c, "minified")
      B.Refresh(c.id, true)
      assert.are.equal("TOPLEFT", (B.Frame(c.id):GetPoint(1)))
      assert.are.same({ "CENTER", 10, 20, "CENTER" }, c.pos)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("are gone through by /hc board mini, which says the view; /hc panel sets one", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local M = ns.BoardModel
      local b = board(ctx)
      local said = {}
      ns.Print = function(fmt, ...) said[#said + 1] = select("#", ...) > 0 and string.format(fmt, ...) or fmt end
      for _, want in ipairs({ "synopsis", "minified", "full", "synopsis" }) do
        _G.SlashCmdList.HARDCOUNTERS("board mini Edits")
        assert.are.equal(want, M.BoardView(b))
      end
      assert.are.same({ "Edits: Synopsis (one line)", "Edits: Minified (name only)", "Edits: Full board", "Edits: Synopsis (one line)" }, said)
      _G.SlashCmdList.HARDCOUNTERS("board")
      assert.truthy(table.concat(said, "|"):find("Edits (On HUD) (synopsis)", 1, true))
      _G.SlashCmdList.HARDCOUNTERS("panel compact")
      local run = M.Store().list[#M.Store().list]
      assert.are.same({ "run", "synopsis" }, { run.preset, M.BoardView(run) })
      _G.SlashCmdList.HARDCOUNTERS("panel full")
      assert.are.equal("full", M.BoardView(run))
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)

-- the user: "it should initially appear on HUD; check if it overlaps with an existing panel or other elements on the same
-- x-y area and nudge it properly; be careful of the UI viewport limits"
describe("a new board on the HUD", function()
  local function apart(x, y, w, h, o) return x + w <= o[1] or x >= o[1] + o[3] or y + h <= o[2] or y >= o[2] + o[4] end

  it("is shown, and goes beside what is where it would have gone, inside the screen", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local M, B, D = ns.BoardModel, ns.Boards, ns.BoardDialog
      -- another board right where a new one goes by itself (centred, a third of the way down 1920 by 1080)
      local old = board(ctx)
      local of = B.Frame(old.id)
      of._left, of._top = 800, 1080 - 340
      local rect = { 800, 340, of:GetWidth(), of:GetHeight() }
      D.Open({ preset = "leveling" })
      assert.is_true(D.Rules().hud)
      local b = D.Create()
      assert.is_true(b.shown)
      assert.is_true(B.Frame(b.id):IsShown())
      local w, h = M.BoardSize(b)
      local x, y = b.pos[2], -b.pos[3]
      assert.are.same({ "TOPLEFT", "TOPLEFT" }, { b.pos[1], b.pos[4] })
      assert.is_true(apart(x, y, w, h, rect))
      assert.is_true(x >= 0 and y >= 0 and x + w <= 1920 and y + h <= 1080)
      -- once: the next redraw leaves it, whatever comes there
      local kept = { b.pos[1], b.pos[2], b.pos[3], b.pos[4] }
      of._left, of._top = x, 1080 - y
      B.Refresh(b.id, true)
      assert.are.same(kept, b.pos)
      -- the Hard Counters window counts while it is open, and so does the game's own HUD
      local n = #B.Obstacles(b.id)
      ns.Windows.ShowMain(true)
      assert.are.equal(n + 1, #B.Obstacles(b.id))
      ns.wow.hudRects = function() return { { 0, 0, 200, 100, name = "PlayerFrame" } } end
      assert.are.equal(n + 2, #B.Obstacles(b.id))
      -- by name in chat: on the HUD too
      _G.SlashCmdList.HARDCOUNTERS("board new Herbs")
      local herbs = M.Store().list[#M.Store().list]
      assert.are.same({ "Herbs", true, "TOPLEFT" }, { herbs.name, herbs.shown, herbs.pos[1] })
      B.SetEditing(false)
      -- unticked it is made in the window only, with no place yet
      D.Open({ preset = "leveling", hud = false })
      local quiet = D.Create()
      assert.is_false(quiet.shown)
      assert.is_nil(quiet.pos)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("keeps a scaled board's place in its own units, and gives none while the screen has no size", function()
    UI.with(function(ctx)
      local M, B = ctx.hc.BoardModel, ctx.hc.Boards
      local b = M.Create("leveling", { shown = true })
      b.scale = 2
      B.Refresh(b.id, true)
      local w = M.BoardSize(b)                                     -- (twice as wide on the screen)
      assert.are.equal(520, w)
      assert.are.same({ "TOPLEFT", 350, -180, "TOPLEFT" }, b.pos)   -- 700 and 360 on the screen
      _G.UIParent._w = 0
      local c = M.Create("leveling", { shown = true })
      B.Refresh(c.id, true)
      assert.is_nil(c.pos)
      assert.is_true(B.Frame(c.id):IsShown())                      -- at the default anchor
      assert.are.same({ "TOP", 0, -120 }, { (B.Frame(c.id):GetPoint(1)), select(4, B.Frame(c.id):GetPoint(1)) })
      _G.UIParent._w = 1920
      B.Refresh(c.id, true)
      assert.are.equal("TOPLEFT", c.pos[1])
      assert.is_nil(c.unplaced)                                    -- placed: asked once
      -- a board from before 0.7.4 that was never dragged has no saved place and no mark: it stays where it was
      local e = M.Create("leveling", { shown = true })
      e.unplaced = nil
      B.Refresh(e.id, true)
      assert.is_nil(e.pos)
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)
