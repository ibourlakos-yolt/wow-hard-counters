-- 0.5.0 (DESIGN §17.16): how a number is made (G2, G3), the HUD board's Hide tab (C2), its icons (C1), its look and
-- the tile menu's colour and moves (B3 to B6), and the HUD's words (C3).
require("bootstrap")
local UI = require("ui_boot")

local function click(b, button) b:GetScript("OnClick")(b, button or "LeftButton") end

describe("how a number is made", function()
  it("explains a tile line by line: what, from which counters, whose, over when, the number, the tracker", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local M = ns.BoardModel
      local b = M.Create(nil, { name = "Why", shown = true })
      local t = M.AddReading(b, "hc:gold", { calc = "perHour", size = "large" })
      ctx.env:advance(120)
      ctx.HC:Emit("hc:money.in", 500, "none", 1429)
      local out = M.Explain(t, b)
      local by = {}
      for _, l in ipairs(out) do by[l.label] = by[l.label] or l.text end
      assert.truthy(out.title)
      assert.truthy(by["Counted from"])
      assert.are.equal("this character", by["Whose"])
      assert.truthy(by["Period"]:find("the board's timer", 1, true))
      assert.truthy(by["The number"]:find("an hour", 1, true))
      assert.truthy(by["Tracker"])
      -- an unsettled rate says so, in amber
      local warned = false
      for _, l in ipairs(out) do if l.warn and l.text:find("still swings", 1, true) then warned = true end end
      assert.is_true(warned)
      -- a total and an account tile say what they are
      M.SetCalc(t, "total")
      out = M.Explain(t, b)
      for _, l in ipairs(out) do by[l.label] = l.text end
      assert.truthy(by["The number"]:find("over the period", 1, true))
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("draws where the number comes from as a ruled table under its lines (Sword Coast step 13)", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local M, S = ns.BoardModel, ns.Synopsis
      local b = M.Create(nil, { name = "Parts", shown = true })
      local t = M.AddReading(b, "hc:net", { calc = "perHour", size = "large" })
      ctx.env:advance(600)
      ctx.HC:Emit("hc:money.in", 5000, "loot", 1429)
      ctx.HC:Emit("hc:money.out", 2000, "repair", 1429)
      local rows = M.TileParts(t, b)
      local kinds = {}
      for i, r in ipairs(rows) do kinds[i] = r.kind end
      assert.are.same({ "part", "less", "over", "total" }, kinds)
      assert.are.equal(3000, M.TileParts((M.AddReading(b, "hc:net", { size = "large" })), b)[3].value)
      -- on the ground of what opened it: the same rows on all three (their colours are roles: unseen here)
      for _, ground in ipairs({ "glass", "leather", "parchment" }) do
        local opener = _G.CreateFrame("Button")
        opener.kitGround = ground
        S.Show(opener, t, b, "panel")
        local f = S.Frame()
        assert.are.equal(ground, f.kitGround)
        assert.are.equal(4, f.shownRows)
        assert.is_true(f.caption:IsShown())
        assert.are.equal("- " .. rows[2].text, f.rows[2].value:GetText())
        assert.are.equal("/ " .. rows[3].text, f.rows[3].value:GetText())
        assert.are.equal(rows[4].text, f.rows[4].value:GetText())
        assert.is_true(f.rows[3].rule:IsShown())                -- (the sum's line, over the total)
        assert.is_false(f.rows[4].rule:IsShown())
        S.Hide()
      end
      -- a plain total: no table, and the rows a longer note drew are gone
      local plain = M.AddReading(b, "hc:gold", { size = "large" })
      S.Show(_G.CreateFrame("Button"), plain, b, "panel")
      assert.are.equal(0, S.Frame().shownRows)
      assert.is_false(S.Frame().caption:IsShown())
      assert.is_false(S.Frame().rows[1].label:IsShown())
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("opens with Alt from a reading cell and an Explorer row; a cell's tooltip shows the first amounts (step 13b)", function()
    UI.with(function(ctx)
      local ns, HC = ctx.hc, ctx.HC
      local K, S, M = ns.Kit, ns.Synopsis, ns.BoardModel
      ns.wow.modifierDown = function(key) return ctx.env.modifier == key end
      ctx.env:advance(600)
      HC:Emit("hc:money.in", 5000, "loot", 1429)
      HC:Emit("hc:money.out", 2000, "repair", 1429)
      local f = _G.CreateFrame("Frame", nil, _G.UIParent)
      local p = K.Ground(f, "parchment")
      p:Begin()
      p:Reading("body", 0, 0, 80, 17, "hc:net", { scope = "session" })
      p:Finish()
      local cell = p.pool["v:body"][1]
      local tip = cell.kitTip(cell)
      assert.are.equal(3, #tip.rows)                               -- money in, less money out, the value
      assert.truthy(tip.rows[2][2]:find("^%- "))
      assert.are.equal(select(2, HC:Reading("hc:net", "session")), tip.rows[3][2])
      assert.truthy(tip.alt:find("Alt+click", 1, true))
      -- a plain click does what it did; with Alt held, the note, over the cell's scope
      cell:GetScript("OnClick")(cell, "LeftButton")
      assert.is_false(S.IsShown())
      ctx.env.modifier = "ALT"
      cell:GetScript("OnClick")(cell, "LeftButton")
      assert.is_true(S.IsShown("tip"))
      local tile, board = S.Current()
      assert.are.equal("hc:net", tile.reading)
      assert.are.equal("session", tile.scope)
      assert.is_nil(board)
      assert.are.equal(3, S.Frame().shownRows)
      assert.are.equal("parchment", S.Frame().kitGround)
      S.Hide()
      -- more amounts than a tooltip holds: the first four, a line for the rest, the value
      p:Begin()
      p:Reading("body", 0, 0, 80, 17, "hc:gold", { scope = "session", arg = { "loot", "quest", "vendor", "ah", "mail", "trade" } })
      p:Finish()
      for i, k in ipairs({ "quest", "vendor", "ah", "mail", "trade" }) do HC:Emit("hc:money.in", 100 * i, k, 1429) end
      tip = cell.kitTip(cell)
      assert.are.equal(6, #tip.rows)
      assert.are.equal("and 2 more", tip.rows[5][1])
      -- the Explorer: a reading's row and a tile's row
      ns.ShowExplorer(true, "readings")
      local spec = ns.ExplorerBrowser.spec
      local btn = _G.CreateFrame("Button")
      btn.kitGround = "leather"
      assert.is_true(spec.rowAlt({ reading = ns.readings["hc:net"] }, btn, "LeftButton"))
      assert.are.equal("hc:net", (S.Current()).reading)
      assert.are.equal("leather", S.Frame().kitGround)
      local b = M.Create(nil, { name = "Row" })
      local t = M.AddReading(b, "hc:net", { size = "large" })
      assert.is_true(spec.rowAlt({ entry = { tile = t, board = b } }, btn, "LeftButton"))
      assert.are.equal(t, (S.Current()))
      assert.is_false(spec.rowAlt({ entry = { tile = t, board = b } }, btn, "RightButton"))
      ctx.env.modifier = nil
      S.Hide()
      assert.is_false(spec.rowAlt({ reading = ns.readings["hc:net"] }, btn, "LeftButton"))
      assert.truthy(spec.rowTip({ reading = ns.readings["hc:net"], cells = { name = "Net gold" } }).hints[3]:find("Alt+click", 1, true))
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("opens as a panel from the Boards tab and the Explorer, and as a tooltip on Alt+click on the HUD", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local B, M, S = ns.Boards, ns.BoardModel, ns.Synopsis
      local b = M.Create(nil, { name = "Click", shown = true })
      local t = M.AddReading(b, "hc:gold", { size = "half" })
      B.Refresh(b.id, true)
      S.Show(B.Frame(b.id), t, b, "panel")
      assert.is_true(S.IsShown("panel"))
      assert.truthy(S.Frame().title:GetText():find("How this number is made", 1, true))
      S.Hide()
      assert.is_false(S.IsShown())
      -- the HUD: Alt (the default) held over a board arms it for clicks; a click on a tile shows the tooltip
      assert.are.equal("ALT", B.InfoKey())
      ns.wow.modifierDown = function(key) return ctx.env.modifier == key end
      local f = B.Frame(b.id)
      f.IsMouseOver = function() return true end
      for _, w in ipairs(f.rowFrames) do w.IsMouseOver = function() return w.row.kind ~= "run" end end
      ctx.env.modifier = "ALT"
      B.Hover(1)
      assert.is_true(f.infoArmed)
      assert.is_true(f:IsMouseEnabled())
      f:GetScript("OnMouseUp")(f, "LeftButton")
      assert.is_true(S.IsShown("tip"))
      assert.are.equal(t, (S.Current()))
      assert.is_true(select(4, S.Current()))                     -- the HUD's: its board's poll may close it
      -- a mouse button down off its board closes it (clients without GLOBAL_MOUSE_DOWN)
      local realDown = _G.IsMouseButtonDown
      _G.IsMouseButtonDown = function() return true end
      f.IsMouseOver = function() return false end
      B.Hover(1)
      assert.is_false(S.IsShown())
      _G.IsMouseButtonDown = realDown
      f.IsMouseOver = function() return true end
      B.Hover(1)                                                 -- back over the board, Alt still held: armed again
      f:GetScript("OnMouseUp")(f, "LeftButton")
      assert.is_true(S.IsShown("tip"))
      -- the end of a move is not a click
      S.Hide()
      f.wasDragged = true
      f:GetScript("OnMouseUp")(f, "LeftButton")
      assert.is_false(S.IsShown())
      -- released: click-through again
      ctx.env.modifier = nil
      B.Hover(1)
      assert.is_nil(f.infoArmed)
      assert.is_false(f:IsMouseEnabled())
      -- off in Options: nothing arms
      ns.settings.boardInfoKey = "NONE"
      ctx.env.modifier = "ALT"
      B.Hover(1)
      assert.is_nil(f.infoArmed)
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)

describe("a HUD board in 0.5.0", function()
  it("has a Hide tab beside Edit that takes it off the HUD and says how to bring it back", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local B, M = ns.Boards, ns.BoardModel
      local b = M.Create(nil, { name = "Hideme", shown = true })
      M.AddReading(b, "hc:gold")
      B.Refresh(b.id, true)
      local f = B.Frame(b.id)
      f.IsMouseOver = function() return true end
      B.Hover(1)
      assert.is_true(f.hideHandle:IsShown())
      assert.are.equal("Hide", f.hideHandle.text:GetText())
      local said
      local realPrint = ns.Print
      ns.Print = function(fmt, ...) said = string.format(fmt, ...) end
      click(f.hideHandle)
      ns.Print = realPrint
      assert.is_false(b.shown)
      assert.truthy(said:find("/hc board hideme", 1, true))
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("draws Pause and Reset as icons that still name their action, words when the option is off", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local B, M = ns.Boards, ns.BoardModel
      local b = M.Create(nil, { name = "Icons", shown = true })
      M.AddReading(b, "hc:gold")
      B.Refresh(b.id, true)
      local head = B.Frame(b.id).rowFrames[1]
      assert.are.equal("run", head.row.kind)
      assert.is_true(head.pause.isIcon)
      assert.are.equal("Pause", head.pause:GetText())
      click(head.pause)
      assert.are.equal("Resume", head.pause:GetText())
      ns.settings.boardButtonIcons = false
      B.RefreshAll(true)
      head = B.Frame(b.id).rowFrames[1]
      assert.is_nil(head.pause.isIcon)
      assert.are.equal("Resume", head.pause:GetText())
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("has an Appearance menu, a tile colour, Move to top and bottom, and no 'here' in its menus", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local B, M = ns.Boards, ns.BoardModel
      local b = M.Create(nil, { name = "Looks", shown = true })
      local spare = M.Create(nil, { name = "Spare" })
      M.AddReading(b, "hc:gold")
      M.AddReading(b, "hc:xpgained")
      B.Refresh(b.id, true)
      local realShow, items = ns.Menu.Show, nil
      ns.Menu.Show = function(_, it) items = it end
      local function pick(list, text) for _, it in ipairs(list) do if it.text == text then return it end end end
      B.BoardMenu(B.Frame(b.id), b)
      local look = pick(items, "Appearance")                        -- (0.7.4: it was Look, its opacities fixed steps)
      assert.truthy(look)
      pick(look.sub, "Opacity").slider.set(60, true)
      assert.are.equal(0.6, b.alpha)
      pick(look.sub, "Background opacity").slider.set(0, true)
      assert.are.equal(0, b.bgAlpha)
      B.TileMenu(B.Frame(b.id), b, 2)
      local colour = pick(items, "Number colour")
      assert.truthy(colour)
      assert.truthy(colour.sub[1].text:find("The board's", 1, true))
      colour.sub[3].func()                                          -- Gold
      assert.are.equal("gold", M.TileColorKey(b.tiles[2]))
      B.TileMenu(B.Frame(b.id), b, 2)
      local move = pick(items, "Move...")                         -- (0.5.0-beta2) the moves in one submenu
      assert.is_nil(pick(items, "Move to top"))
      pick(move.sub, "Move to top").func()
      assert.are.equal("hc:xpgained", b.tiles[1].reading)
      B.TileMenu(B.Frame(b.id), b, 1)
      assert.is_true(pick(items, "On HUD").checked)                 -- (HC-118: a tick, it was Take this tile off the HUD)
      assert.is_nil(pick(items, "Take this tile off the HUD"))
      assert.is_nil(pick(items, "Hide from HUD"))
      local moveTo = pick(pick(items, "Move...").sub, "Move to board")
      local spareItem
      for _, it in ipairs(moveTo.sub) do if it.text:find("Spare", 1, true) then spareItem = it end end
      assert.truthy(spareItem.text:find("not on your HUD", 1, true))
      assert.is_nil(spareItem.text:find("here", 1, true))
      ns.Menu.Show = realShow
      local _ = spare
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)

describe("Ctrl+K in the Hard Counters window (0.5.0, A3)", function()
  it("puts the cursor in the open tab's search box, out of combat, when the option is on", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      ns.ShowExplorer(true, "readings")
      local main = ns.Windows.Host("_main")
      local box = ns.ExplorerBrowser.searchBox
      local focused, passing = 0, nil
      box.SetFocus = function() focused = focused + 1 end
      main.SetPropagateKeyboardInput = function(_, v) passing = v end
      _G.IsControlKeyDown = function() return true end
      assert.truthy(main:GetScript("OnKeyDown"))
      main:GetScript("OnKeyDown")(main, "K")
      assert.are.equal(1, focused)
      assert.is_false(passing)                                     -- this key kept from the game
      main:GetScript("OnKeyDown")(main, "J")                       -- any other key: untouched
      assert.are.equal(1, focused)
      ns.settings.searchKey = false
      main:GetScript("OnKeyDown")(main, "K")
      assert.are.equal(1, focused)
      ns.settings.searchKey = nil
      ns.wow.inCombat = function() return true end                 -- in combat it is the game's
      main:GetScript("OnKeyDown")(main, "K")
      assert.are.equal(1, focused)
      _G.IsControlKeyDown = nil
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)

-- 0.5.0-beta2, the user: opening Options froze the window ("insecure scripts exceeded execution limit")
describe("the Options tab's container", function()
  it("keeps the tab's size, never sizes itself from its children, and lays out once per real change", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      assert.is_true(ns.ShowOptionsTab(true))
      local c = ns.OptionsContainer()
      assert.truthy(c)
      assert.is_true(c.noAutoHeight)                             -- its children never resize it
      assert.are.equal(1, #ctx.aceOpens)
      local content = ns.Windows.Content("options")
      local layouts = 0
      local realLayout = c.DoLayout
      c.DoLayout = function(self)
        layouts = layouts + 1
        -- a layout that resizes the tab while it runs (what AceGUI's LayoutFinished did): no second layout
        content:GetScript("OnSizeChanged")(content)
        return realLayout and pcall(realLayout, self)
      end
      content:SetSize(701.4, 480.2)
      content:GetScript("OnSizeChanged")(content)
      assert.are.equal(1, layouts)
      assert.are.equal(701, c.hcW)
      content:SetSize(700.6, 480.4)                              -- the same whole size: nothing to do
      content:GetScript("OnSizeChanged")(content)
      assert.are.equal(1, layouts)
      content:SetSize(760, 480)
      content:GetScript("OnSizeChanged")(content)
      assert.are.equal(2, layouts)
      ns.ShowOptionsTab(false)
      assert.is_nil(ns.OptionsContainer())
      assert.is_nil(c.noAutoHeight)                              -- handed back to AceGUI's pool as it was lent
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)

-- 0.5.0-beta2, the user: "Alt+click on HUD tiles works fine. Change the off-HUD tile behaviour to match it"
describe("a card in the Boards tab", function()
  it("shows how its number is made on Alt+click, as on the HUD; a plain click is its menu; no ? button", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local S = ns.Synopsis
      ns.ShowBoards(true)
      local content = ns.Windows.Content("boards")
      content:SetSize(760, 560)
      ns.RefreshBoards()
      local card
      for _, c in ipairs(ns.BoardsTabCards()) do if c.entry and c:IsShown() then card = c; break end end
      assert.truthy(card, "a card")
      assert.is_nil(card.why)                                     -- the ? went
      ns.wow.modifierDown = function(key) return ctx.env.modifier == key end
      local realShow, menu = ns.Menu.Show, nil
      ns.Menu.Show = function(_, it) menu = it end
      ctx.env.modifier = "ALT"
      card:GetScript("OnClick")(card, "LeftButton")
      assert.is_true(S.IsShown("tip"))
      assert.is_nil(select(4, S.Current()))                       -- not the HUD's: the HUD's poll leaves it alone
      ns.Boards.Hover(1)
      assert.is_true(S.IsShown("tip"))
      assert.is_nil(menu)
      S.Hide()
      ctx.env.modifier = nil
      card:GetScript("OnClick")(card, "LeftButton")              -- a plain click: the card's menu
      ns.Menu.Show = realShow
      assert.truthy(menu)
      assert.is_false(S.IsShown())
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)

-- 0.5.0-beta2, a tester's report (a mage, 2,094 caught errors): in combat a stat's value reaches its font string as a
-- secret, and 0.5's fitting and arrow measured that text: "attempt to get length of local 't' (a secret string
-- value)", "attempt to perform arithmetic on local 'vw' (a secret number value)"
describe("a tile showing a value the game hides in combat", function()
  it("is never measured: Big, Big half width and Medium tiles draw without an error", function()
    UI.with(function(ctx)
      local HC, ns = ctx.HC, ctx.hc
      HC:RegisterPack("TestSecretFit", { namespace = "tsf" })
      local secret = ctx.env:secretValue()
      HC:RegisterReading("tsf:crit", { title = "Crit", scopes = { "now" }, formatter = "percent",
        compute = function() return 5 end, stale = function() return true, "in combat" end,
        live = function() return secret end })
      local M, B = ns.BoardModel, ns.Boards
      local b = M.Create(nil, { name = "Secret", shown = true })
      for _, size in ipairs({ "large", "largeHalf", "half", "half", "line" }) do
        local t = M.AddReading(b, "tsf:crit")
        t.scope = "now"
        M.SetSize(t, size)
      end
      B.Refresh(b.id, true)
      -- what the game does with a secret handed to a font string: its text and width are secret too. In the game a
      -- secret is still a string or a number (type() says so) that refuses # and arithmetic; here a real string and
      -- number marked secret, and the font string counts every refit it is asked for
      ctx.env.secret["12.5%"] = true
      ctx.env.secret[4321.25] = true
      local refits = 0
      local function hide(fs)
        if not fs then return end
        fs.GetText = function() return "12.5%" end
        fs.GetStringWidth = function() return 4321.25 end
        fs.SetFontObject = function() refits = refits + 1 end
      end
      local f = B.Frame(b.id)
      local kinds = {}
      for _, w in ipairs(f.rowFrames) do
        kinds[#kinds + 1] = w.row.kind
        hide(w.value)
        hide(w.trend)
        for _, c in ipairs(w.cells or {}) do hide(c.value) end
      end
      assert.truthy(table.concat(kinds, ","):find("hero", 1, true))
      assert.truthy(table.concat(kinds, ","):find("grid", 1, true))
      for _, w in ipairs(f.rowFrames) do for _, c in ipairs(w.cells or {}) do c.value.fitLen = nil end end
      for _, w in ipairs(f.rowFrames) do if w.value then w.value.fitLen = nil end end
      B.Refresh(b.id)
      B.Refresh(b.id)
      assert.are.equal(0, refits)                                  -- never measured, never refitted
      for _, w in ipairs(f.rowFrames) do
        for _, c in ipairs(w.cells or {}) do assert.is_false(c.arrow:IsShown()) end
      end
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)
