-- The Sword Coast kit (UI/Kit.lua; 2026-12-17, the proposal's step 1): tokens by ground, a page drawn in immediate
-- mode, the five kinds of control each wanting a tooltip, the one tooltip grammar, the reading cell, the pattern page.
-- What it looks like is the pattern page's job in game (/hc kit): the fake client draws nothing.
require("bootstrap")
local UI = require("ui_boot")

describe("the Sword Coast kit", function()
  it("is public (HC:Kit, Supports) and has every role on every ground, the styles and the measures", function()
    UI.with(function(ctx)
      local K = ctx.hc.Kit
      assert.truthy(K)
      assert.are.equal(K, ctx.HC:Kit())
      assert.is_true(ctx.HC:Supports("kit"))
      assert.are.same({ "parchment", "leather", "glass" }, K.GROUNDS)   -- (glass: what sits over the game world)
      for _, ground in ipairs(K.GROUNDS) do
        for _, role in ipairs(K.ROLES) do
          local r, g, b, a = K.Color(role, ground)
          assert.is_true(type(r) == "number" and type(g) == "number" and type(b) == "number" and a > 0, ground .. "." .. role)
        end
      end
      assert.are.same({ 0.18, 0.11, 0.04, 1 }, { K.Color("text", "parchment") })     -- ink
      assert.are.same({ 0.93, 0.87, 0.73, 1 }, { K.Color("text", "leather") })       -- bone: the paper's field
      assert.are.same({ K.Color("rule", "leather") }, { K.Color("caution", "parchment") })   -- one brass on both
      -- an unknown role is the text; an unknown ground is parchment
      assert.are.same({ K.Color("text", "parchment") }, { K.Color("no such role", "no such ground") })
      assert.are.equal("|cff5c1a00", K.Code("name", "parchment"))
      assert.are.same({ 12, 6, 8, 16, 17, 20, 22 },
        { K.M.margin, K.M.gap, K.M.pad, K.M.cap, K.M.row, K.M.pick, K.M.control })
      for _, style in ipairs(K.STYLES) do assert.truthy(K.Style(style), style) end
      assert.are.same({ 10, 11 }, { K.Style("cap") })
      assert.is_nil(K.Style("nope"))
    end)
  end)

  it("draws a page in immediate mode: what a redraw does not take is hidden, the rest reused", function()
    UI.with(function(ctx)
      local K = ctx.hc.Kit
      local f = _G.CreateFrame("Frame", nil, _G.UIParent)
      f:SetSize(400, 300)
      local p = K.Ground(f, "leather")
      assert.are.equal("leather", p.ground)
      assert.are.equal(p, K.Ground(f, "parchment"))          -- the same page, repainted
      assert.are.same({ "parchment", "parchment" }, { p.ground, f.kitGround })
      p:Begin()
      local b1 = p:Box(0, 0, 100, 60, "ONE")
      local b2 = p:Box(110, 0, 100, 60, "TWO")
      local t1 = p:Text("head", 8, 20, 80, "a heading")
      p:Row(8, 20, 84, "Fire", "12", { mark = { 0.8, 0.24, 0.08 } })
      p:Bar(8, 40, 80, 7, 0.5)
      local full = p:Bar(8, 50, 80, 7, 3)                     -- past full: full
      p:Mark(8, 60, "text", false)
      p:Pill(120, 20, 40, 18)
      p:Para(8, 70, 200, 40, "prose")
      p:Caption(8, 110, 100, "CAPTION")
      p:Icon(8, 130, 16, "Interface\\Icons\\INV_Misc_QuestionMark")
      local spec = { title = "x" }
      local h = p:Hover(0, 0, 100, 17, spec)
      p:Finish()
      assert.are.equal("ONE", b1.caption:GetText())
      assert.is_true(b2.fill:IsShown())
      assert.is_true(full.fill:IsShown())
      assert.are.equal("ANCHOR_RIGHT", spec.anchor)            -- a row's tooltip opens beside it
      assert.are.equal(spec, h.kitTip)
      p:Begin()
      assert.are.equal(b1, p:Box(0, 0, 100, 60, "ONLY"))
      p:Finish()
      assert.are.equal("ONLY", b1.caption:GetText())
      assert.is_false(b2.fill:IsShown())
      assert.is_false(t1:IsShown())
      assert.is_false(h:IsShown())
      -- a widget of a pack's own joins the page's pools (Character Stats' item slot): reused, hidden when left over
      local made = 0
      local function make(page)
        made = made + 1
        local w = _G.CreateFrame("Button", nil, page)
        w.edges = K.Edges(w, w, "OVERLAY")
        K.PaintEdges(w.edges, 1, 0.5, 0, 1)
        return w
      end
      p:Begin()
      local s1, s2 = p:Take("slot", make), p:Take("slot", make)
      p:Place(s1, 10, 20)
      p:Finish()
      p:Begin()
      assert.are.equal(s1, p:Take("slot", make))
      p:Finish()
      assert.are.same({ 2, 4, false }, { made, #s1.edges, s2:IsShown() })
      K.Hairline(s1.edges[1])
      K.Hairline(s1.edges[3], false)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("has five kinds of control and a search box; one made without a tooltip is counted", function()
    UI.with(function(ctx)
      local K = ctx.hc.Kit
      local f = _G.CreateFrame("Frame", nil, _G.UIParent)
      local p = K.Ground(f, "leather")
      local before = K.untipped
      local clicked, picked = 0, nil
      local a = K.Action(p, "New board...", { title = "New board..." }, function() clicked = clicked + 1 end)
      local t = K.Toggle(p, { title = "On HUD" }, function() end)
      local m = K.MenuButton(p, "Filters", { title = "Filters" }, function() end)
      local tabs = K.Tabs(p, { "I", "II", "III" }, function(i) picked = i end,
        { tips = { { title = "I" }, { title = "II" }, { title = "III" } } })
      local l = K.Link(p, "Packs", { title = "Packs" }, function() end)
      local typed
      local s = K.Search(p, "Search", function(text) typed = text end)
      assert.are.equal(before, K.untipped)
      assert.are.same({ "action", "toggle", "menu", "tabs", "link", "search" },
        { a.kitKind, t.kitKind, m.kitKind, tabs.kitKind, l.kitKind, s.kitKind })
      assert.are.equal("leather", a.kitGround)                 -- the page's ground
      assert.are.equal("parchment", K.Action(p, "On paper", { title = "x" }, nil, { ground = "parchment" }).kitGround)
      a:GetScript("OnClick")(a, "LeftButton")
      assert.are.equal(1, clicked)
      assert.truthy(a:GetScript("OnEnter"))
      assert.are.equal("New board...", a.label:GetText())
      -- a toggle's mark is a box: the game's tick in it is on, empty is off, no tick and the caution colour for
      -- "needs a look" (2026-12-18: a filled square against a hollow one could not be told apart alone)
      t:SetState("On HUD", true)
      assert.are.same({ "On HUD", true, true }, { t.label:GetText(), t.kitOn, t.box.tick:IsShown() })
      t:SetState("Only here", false)
      assert.is_false(t.box.tick:IsShown())
      t:SetState("Look", "warn")
      assert.are.same({ false, "warn" }, { t.box.tick:IsShown(), t.box.kitOn })
      assert.is_nil(t.hole)
      m:SetText("Filters *")
      assert.are.equal("Filters *", m.label:GetText())
      assert.are.equal(1, tabs.selected)
      tabs.buttons[3]:GetScript("OnClick")(tabs.buttons[3], "LeftButton")
      assert.are.same({ 3, 3 }, { tabs.selected, picked })
      tabs:Select(2)                                            -- drawn, not announced
      assert.are.same({ 2, 3 }, { tabs.selected, picked })
      assert.truthy(l.label:GetText():find("Packs", 1, true))
      s:SetText("abc")
      s:GetScript("OnTextChanged")(s)
      assert.are.equal("abc", typed)
      assert.is_true(s.clear:IsShown())
      assert.truthy(s.clear:GetScript("OnEnter"))
      -- a text field, a scroll bar, a toggle as a tick box; each control answers GetText with its label
      local gained, lost = 0, 0
      local fld = K.Field(p, { title = "A note" }, { width = 200, maxLetters = 80 })
      fld:OnFocus(function() gained = gained + 1 end, function() lost = lost + 1 end)
      fld:GetScript("OnEditFocusGained")(fld)
      fld:GetScript("OnEditFocusLost")(fld)
      assert.are.same({ "field", 1, 1 }, { fld.kitKind, gained, lost })
      local at
      local bar = K.Scroll(p, function(offset) at = offset end)
      assert.is_false(bar:IsShown())                           -- nothing to scroll
      bar:SetRange(120)
      assert.is_true(bar:IsShown())
      bar:SetOffset(40)
      assert.is_nil(at)                                        -- set from code: the callback stays quiet
      bar:GetScript("OnValueChanged")(bar, 60.4)
      assert.are.equal(60, at)
      assert.truthy(bar:GetScript("OnEnter"))
      local tick = K.Toggle(p, { title = "Include it" }, function() end, { bare = true, steady = true })
      tick:SetState("Include it", false)
      tick:SetChecked(true)
      assert.are.same({ true, "Include it", true }, { tick:GetChecked(), tick:GetText(), tick.box.tick:IsShown() })
      tick:SetChecked(false)
      assert.are.same({ false, false }, { tick:GetChecked(), tick.box.tick:IsShown() })
      assert.are.same({ "New board...", "Filters *", "Packs" }, { a:GetText(), m:GetText(), l:GetText() })
      assert.are.equal(before, K.untipped)
      K.Action(p, "Bare", nil, function() end)
      assert.are.equal(before + 1, K.untipped)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  -- (0.7.4, the user: "instead of fixed values, make it a slider with a text input also")
  it("has a slider: a number dragged, stepped by the wheel or typed, held to its ends", function()
    UI.with(function(ctx)
      local K = ctx.hc.Kit
      local before = K.untipped
      local p = K.Ground(_G.CreateFrame("Frame", nil, _G.UIParent), "leather")
      local told = {}
      local s = K.Slider(p, { title = "Opacity" }, { min = 20, max = 100, step = 5, value = 57.6, suffix = "%",
        onChange = function(v, final) told[#told + 1] = { v, final } end })
      assert.are.same({ "slider", "leather", 58, "58%" }, { s.kitKind, s.kitGround, s:GetValue(), s.field:GetText() })
      -- the numbers by themselves: held to the ends, whole where the step is, a drag on a step
      assert.are.same({ 20, 100, 93, 55, 60 }, { s:Clamp(5), s:Clamp(400), s:Clamp(93.2), s:Snap(57), s:Snap(58) })
      assert.is_nil(s:Clamp("60"))
      assert.is_nil(s:Clamp(0 / 0))
      assert.are.same({ 60, 60, 0.5, -3 }, { s:Parse("60"), s:Parse(" 60 % "), s:Parse("0,5"), s:Parse("-3") })
      for _, junk in ipairs({ "", "%", "-", "lots", "12x", "1 2" }) do assert.is_nil(s:Parse(junk), junk) end
      assert.is_nil(s:Parse(nil))
      -- set from code: drawn, not told; a number that is on no step stays as it is
      s:SetValue(93)
      assert.are.same({ 93, "93%", 0 }, { s:GetValue(), s.field:GetText(), #told })
      -- the wheel goes to the next step up or down, and stops at the end
      local wheel = s:GetScript("OnMouseWheel")
      wheel(s, 1)
      s:SetValue(93)
      wheel(s, -1)
      s:SetValue(100)
      wheel(s, 1)
      assert.are.same({ { 95, true }, { 90, true } }, told)
      -- dragged: told live, then once more when it is let go; code does not pull it from under the hand
      told = {}
      local track = s.track
      track:GetScript("OnMouseDown")(track, "LeftButton")
      track:GetScript("OnValueChanged")(track, 61.2)
      s:SetValue(30)
      assert.are.equal(60, s:GetValue())
      track:GetScript("OnMouseUp")(track, "LeftButton")
      track:GetScript("OnMouseUp")(track, "LeftButton")
      assert.are.same({ { 60, false }, { 60, true } }, told)
      -- typed: Enter or leaving applies it; junk and Escape put the old number back
      told = {}
      local fld = s.field
      local function script(name) fld:GetScript(name)(fld) end
      script("OnEditFocusGained")
      fld:SetText("73")
      script("OnEnterPressed")
      script("OnEditFocusLost")
      assert.are.same({ { 73, true } }, told)
      assert.are.equal("73%", fld:GetText())
      fld:SetText("lots")
      script("OnEditFocusLost")
      assert.are.same({ "73%", 73 }, { fld:GetText(), s:GetValue() })
      fld:SetText("7")
      script("OnEscapePressed")
      assert.are.equal("73%", fld:GetText())
      fld:SetText("250%")
      script("OnEditFocusLost")
      assert.are.same({ { 73, true }, { 100, true } }, told)
      -- one that can't be used now answers nothing
      s:SetUsable(false)
      wheel(s, -1)
      fld:SetText("40")
      script("OnEditFocusLost")
      assert.are.same({ 100, "100%", 2 }, { s:GetValue(), fld:GetText(), #told })
      s:SetUsable(true)
      -- the same slider for another number: small steps
      local last
      s:Setup({ min = 0, max = 1, step = 0.05, value = 0.3, onChange = function(v) last = v end })
      s:Nudge(1)
      assert.are.same({ 0.35, 0.35, "0.35" }, { last, s:GetValue(), fld:GetText() })
      assert.are.equal(2, #told)
      -- one tooltip for the whole of it, whichever part is pointed at
      local titles, realShow = {}, K.ShowTip
      K.ShowTip = function(_, spec) titles[#titles + 1] = spec.title end
      for _, part in ipairs({ s, track, fld }) do part:GetScript("OnEnter")(part) end
      K.ShowTip = realShow
      assert.are.same({ "Opacity", "Opacity", "Opacity" }, titles)
      assert.are.equal(before, K.untipped)
      K.Slider(p, nil, {})
      assert.are.equal(before + 1, K.untipped)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("has a swatch: a chip of a colour, empty when none is set, both shades behind one that is seen through", function()
    UI.with(function(ctx)
      local K = ctx.hc.Kit
      local before = K.untipped
      local p = K.Ground(_G.CreateFrame("Frame", nil, _G.UIParent), "glass")
      local clicks = 0
      local w = K.Swatch(p, { title = "Name colour" }, function() clicks = clicks + 1 end)
      assert.are.same({ "swatch", "glass", 16, false }, { w.kitKind, w.kitGround, w:GetWidth(), w.chip:IsShown() })
      assert.is_nil((w:GetColor()))
      w:SetColor(1, 0.5, 0, 0.6)
      assert.are.same({ 1, 0.5, 0, 0.6 }, { w:GetColor() })
      assert.are.same({ true, true }, { w.chip:IsShown(), w.half:IsShown() })
      w:SetColor(1, 0.5, 0)
      assert.are.same({ 1, 0.5, 0, 1 }, { w:GetColor() })
      assert.is_false(w.half:IsShown())
      w:SetColor(nil)
      assert.is_false(w.chip:IsShown())
      w:SetUsable(false)
      assert.is_false(w.kitUsable)
      w:GetScript("OnClick")(w, "LeftButton")
      assert.are.equal(1, clicks)
      assert.are.equal(before, K.untipped)
      assert.are.equal(24, K.Swatch(p, nil, nil, { size = 24 }):GetWidth())
      assert.are.equal(before + 1, K.untipped)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  -- (2026-12-24, 0.7.2) the tabs of a whole window as a list down its side; the window's own is in windows_spec
  it("has a rail: rows in groups with a caption and a foot, one filled, icons only, scrolled when longer than its room", function()
    UI.with(function(ctx)
      local K = ctx.hc.Kit
      local before = K.untipped
      for _, ground in ipairs(K.GROUNDS) do
        local f = _G.CreateFrame("Frame", nil, _G.UIParent)
        K.Ground(f, ground)
        local r = K.Rail(f)
        r:SetGroups(nil)                                        -- (nothing to list yet)
        assert.are.same({ "rail", ground, 150, 0 }, { r.kitKind, r.kitGround, r:GetWidth(), r.range })
      end
      local f = _G.CreateFrame("Frame", nil, _G.UIParent)
      K.Ground(f, "leather")
      local picked, menu
      local r = K.Rail(f, { onPick = function(id) picked = id end, onMenu = function(id, row) menu = { id, row } end })
      local function item(id, icon) return { id = id, label = "Row " .. id, icon = icon, tip = { title = id } } end
      local function groups(n)
        local list = {}
        for i = 1, n do list[i] = item("p" .. i, i < 3 and 134400 or nil) end      -- (p3 and on: no icon)
        return { { items = { item("a", 134400), item("b", 134400) } }, { caption = "PACKS", items = list }, { items = {} },
          { foot = true, items = { item("y", 134400), item("z", 134400) } } }
      end
      r:SetHeight(210)
      r:SetGroups(groups(3))
      local rows = r.rows
      local function at(id)
        local _, host, corner, _, y = rows[id]:GetPoint(1)
        return host == r and "foot" or "list", corner, y
      end
      -- above the foot from the top down, 24 a row, a gap and the caption's strip between groups; the foot from the bottom
      assert.are.same({ "list", "TOPLEFT", -1 }, { at("a") })
      assert.are.same({ "list", "TOPLEFT", -25 }, { at("b") })
      assert.are.same({ "list", "TOPLEFT", -(1 + 48 + 6 + 16) }, { at("p1") })
      assert.are.same({ "foot", "BOTTOMLEFT", 48 }, { at("y") })
      assert.are.same({ "foot", "BOTTOMLEFT", 24 }, { at("z") })
      assert.are.same({ "PACKS", true, true }, { r.caps[1]:GetText(), r.caps[1]:IsShown(), r.rule:IsShown() })
      assert.are.same({ 0, false, false, false }, { r.range, r.up:IsShown(), r.down:IsShown(), r._wheel })
      -- neighbours in a group share one line, as K.Tabs' do; groups don't
      local tops = {}
      for i, id in ipairs({ "a", "b", "p1", "p2", "y", "z" }) do tops[i] = rows[id].edges[1]:IsShown() end
      assert.are.same({ true, false, true, false, true, false }, tops)
      assert.are.same({ "tab", "Row a", "leather" }, { rows.a.kitKind, rows.a:GetText(), rows.a.kitGround })
      -- one row filled: Select draws and does not announce; a click does both; a right-click only asks for the menu
      local function lit()
        local out = {}
        for id, b in pairs(rows) do if b.kitPicked then out[#out + 1] = id end end
        return table.concat(out, " ")
      end
      assert.are.equal("", lit())
      r:Select("b")
      assert.are.same({ "b", "b" }, { lit(), r.selected })
      assert.is_nil(picked)
      rows.z:GetScript("OnClick")(rows.z, "LeftButton")
      assert.are.same({ "z", "z" }, { lit(), picked })
      rows.p2:GetScript("OnClick")(rows.p2, "RightButton")
      assert.are.same({ "p2", "z", "z" }, { menu[1], lit(), picked })
      assert.are.equal(rows.p2, menu[2])
      r:Select("no such row")
      assert.are.equal("", lit())
      assert.is_nil(r.selected)
      r:Select("a")
      r:Select(nil)
      assert.are.equal("", lit())
      assert.are.equal("p1", rows.p1.kitTip.title)
      -- icons only: narrow, no caption, the groups closer; a row without an icon keeps its label
      r:SetCompact(true)
      assert.are.same({ 44, 44, false }, { r:GetWidth(), rows.a:GetWidth(), r.caps[1]:IsShown() })
      assert.are.same({ true, false }, { rows.a.icon:IsShown(), rows.a.label:IsShown() })
      assert.are.same({ false, true }, { rows.p3.icon:IsShown(), rows.p3.label:IsShown() })
      assert.are.equal(-(1 + 48 + 6), (select(3, at("p1"))))
      r:SetCompact(false)
      assert.are.same({ 150, true, true }, { r:GetWidth(), rows.a.label:IsShown(), r.caps[1]:IsShown() })
      -- another list: a row keeps its frame by its id, one no longer listed is hidden and not in rail.rows
      local a, p3 = rows.a, rows.p3
      r:Select("p3")
      r:SetGroups(groups(2))
      assert.are.equal(a, r.rows.a)
      assert.are.same({ false, "" }, { p3:IsShown(), lit() })
      assert.is_nil(r.rows.p3)
      assert.is_nil(r.selected)
      -- longer than its room: the rows above the foot scroll, a caret at an end says there is more
      r:SetGroups(groups(10))
      assert.are.same({ true, true, false, true }, { r.range > 0, r._wheel, r.up:IsShown(), r.down:IsShown() })
      assert.are.equal(p3, r.rows.p3)
      r:Select("p10")
      assert.are.same({ r.range, true, false }, { r.off, r.up:IsShown(), r.down:IsShown() })
      r:GetScript("OnMouseWheel")(r, 1)
      assert.are.same({ r.range - 48, true, true }, { r.off, r.up:IsShown(), r.down:IsShown() })
      r:Reveal("p1")                                            -- the first of a group comes with its caption
      assert.are.equal(48 + 6, r.off)
      r:ScrollTo(-5)
      assert.are.equal(0, r.off)
      r.down:GetScript("OnClick")(r.down, "LeftButton")
      assert.are.equal(48, r.off)
      r:SetHeight(600)                                          -- room for all of them again
      r:Layout()
      assert.are.same({ 0, 0, false, false }, { r.range, r.off, r.up:IsShown(), r.down:IsShown() })
      -- every row and both carets have their tooltip; one made without is counted, once however often it is drawn
      assert.is_function(r.up:GetScript("OnEnter"))
      assert.are.equal(before, K.untipped)
      r:SetGroups({ { items = { { id = "bare", label = "Bare" } } } })
      r:Layout()
      assert.are.equal(before + 1, K.untipped)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("has a reader: blocks of prose stacked and wrapped, scrolled by the wheel, their text read back", function()
    UI.with(function(ctx)
      local K = ctx.hc.Kit
      local f = _G.CreateFrame("Frame", nil, _G.UIParent)
      K.Ground(f, "parchment")
      local told = 0
      local r = K.Reader(f, { onChange = function() told = told + 1 end })
      assert.are.same({ "reader", "parchment" }, { r.kitKind, r.kitGround })
      assert.is_false(r.bar:IsShown())                         -- nothing to scroll yet
      local long = ("A sentence of a paragraph. "):rep(40)
      local blocks = { { kind = "title", text = "A page" }, "A bare string is a paragraph.", { kind = "head", text = "A section" },
        { kind = "item", text = "a bullet" }, { kind = "item", text = "another" }, { kind = "gap", h = 6 },
        { kind = "code", text = "HC:Kit()" }, { kind = "note", text = "a note" }, { kind = "no such kind", text = long } }
      for _ = 1, 12 do blocks[#blocks + 1] = long end
      r.scroll:SetSize(300, 120)
      local h = r:SetBlocks(blocks)
      assert.are.equal(#blocks, #r.rows)
      assert.are.same({ "title", "p", "head", "item", "item", "gap", "code", "note", "p" },
        { r.rows[1].kind, r.rows[2].kind, r.rows[3].kind, r.rows[4].kind, r.rows[5].kind, r.rows[6].kind, r.rows[7].kind,
          r.rows[8].kind, r.rows[9].kind })
      assert.truthy(r.rows[4].dot and r.rows[5].dot and not r.rows[2].dot)      -- a bullet has its dot
      assert.are.same({ h, true, true }, { r.height, r.range > 0, r.bar:IsShown() })
      assert.is_true(told > 0)
      -- the wheel scrolls it, held to what there is; the bar says the same offset without calling back
      r.scroll:GetScript("OnMouseWheel")(r.scroll, -1)
      assert.are.equal(48, r.off)
      r.scroll:GetScript("OnMouseWheel")(r.scroll, 9)
      assert.are.equal(0, r.off)
      r:ScrollTo(1e6)
      assert.are.equal(r.range, r.off)
      -- its text, a block a line
      local text = r:GetText()
      assert.truthy(text:find("A page\nA bare string is a paragraph.\nA section\na bullet\nanother\n\nHC:Kit()\na note\n", 1, true))
      -- a shorter page: the blocks left over are hidden, the scroll starts again from the top
      local first, ninth, dot2 = r.rows[2].fs, r.rows[9].fs, r.rows[5].dot
      r:SetBlocks({ "Only this.", { kind = "item", text = "and this" } })
      assert.are.same({ 2, 0, 0 }, { #r.rows, r.off, r.range })
      assert.are.same({ first, true, false, false }, { r.rows[1].fs, first:IsShown(), ninth:IsShown(), dot2:IsShown() })
      assert.is_false(r.bar:IsShown())
      assert.are.equal("Only this.\nand this", r:GetText())
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("has a dialog: the game's panel frame around a painted page; a toggle that can't be switched; a menu button that fits", function()
    UI.with(function(ctx)
      local K = ctx.hc.Kit
      local before = K.untipped
      local d, page = K.Dialog("HardCountersKitSpecDialog", { width = 300, height = 200, title = "A dialog" })
      assert.are.same({ "dialog", "parchment", false }, { d.kitKind, d.kitGround, d:IsShown() })
      assert.are.same({ 300, 200, "DIALOG" }, { d:GetWidth(), d:GetHeight(), d:GetFrameStrata() })
      assert.are.equal(page, d.page)
      assert.are.equal("parchment", d.inside.kitGround)         -- the paper is painted on the inside frame
      assert.are.equal(d.Inset, (select(2, d.inside:GetPoint(1))))  -- inside the panel's inset
      assert.are.equal("A dialog", d.kitTitle)
      d:SetDialogTitle("Another")
      assert.are.equal("Another", d.kitTitle)
      local escapes = false
      for _, n in ipairs(_G.UISpecialFrames) do if n == "HardCountersKitSpecDialog" then escapes = true end end
      assert.is_true(escapes)
      d:Show()
      d.CloseButton:GetScript("OnClick")(d.CloseButton)        -- the X closes it
      assert.is_false(d:IsShown())
      d:GetScript("OnDragStop")(d)
      assert.is_true(d.moved)
      -- a toggle that can't be switched now: faint, still saying its state
      local t = K.Toggle(page, { title = "in combat" }, function() end, { bare = true, steady = true })
      t:SetState("in combat", true)
      t:SetUsable(false)
      assert.are.same({ true, true, true }, { t.kitDead, t:GetChecked(), t.box.tick:IsShown() })
      t:SetUsable(true)
      assert.is_nil(t.kitDead)
      -- a menu button as wide as its label (one whose label changes)
      local m = K.MenuButton(page, "Make my Druid board...", { title = "x" }, function() end, { fit = true })
      assert.are.equal(80, m:GetWidth())                       -- (the fake client: every string is 50 wide)
      local a = K.Action(page, "A long label that got shorter", { title = "x" }, function() end)
      a:SetWidth(300)
      a:SetText("Show it")
      assert.are.equal(70, a:GetWidth())                       -- the room is given back
      assert.are.equal(before, K.untipped)
      assert.are.same({}, ctx.env.errors)
    end)
    -- a client without the panel template: a frame of our own, with a title and a close of ours
    UI.with(function(ctx)
      local K = ctx.hc.Kit
      local d = K.Dialog("HardCountersKitSpecPlain", { title = "Plain" })
      assert.are_not.equal("table", type(d.Inset))
      assert.are.equal("Plain", d.plainTitle:GetText())
      d:Show()
      d.close:GetScript("OnClick")(d.close)
      assert.is_false(d:IsShown())
      assert.are.same({}, ctx.env.errors)
    end, { client = { templates = false } })
  end)

  -- (2026-12-18, step 9) The browser has two themes: the Explorer asks for Sword Coast (leather, the kit's controls,
  -- a tooltip on every row and node); Diagnostics asks for nothing and keeps the look it had.
  it("themes the browser: the Explorer on leather with the kit's controls, Diagnostics as it was", function()
    UI.with(function(ctx)
      local ns, K = ctx.hc, ctx.hc.Kit
      local before = K.untipped
      ns.ShowTrackers(true)
      local f = ns.Windows.Content("explorer")
      f:SetSize(762, 568)
      ns.RefreshTrackers()
      local br = ns.ExplorerBrowser
      assert.are.same({ true, "leather", 20 }, { br.sword, f.kitGround, br.rowH })
      -- the search box, Filters and the scroll bar are the kit's
      assert.are.same({ "search", "menu", "scroll" }, { br.searchBox.kitKind, br.filterBtn.kitKind, br.list.bar.kitKind })
      br:SetSearch("gold")
      assert.are.equal("gold", br.search)
      br:SetSearch("")
      -- a kind on the left says what it holds (a node had no tooltip), and its fold mark is drawn
      local node
      for _, r in ipairs(br.tree.rows) do if r:IsShown() and r.text:GetText() == "Trackers" then node = r end end
      assert.truthy(node)
      local tip = node.kitTip(node)
      assert.are.equal("Trackers", tip.title)
      assert.truthy(tip.text:find("What is counted", 1, true))
      assert.truthy(node.toggle.h and node.toggle.v and node.toggle.kitTip)
      assert.is_nil(node.art)                                  -- (the Auction House's art is the other theme's)
      -- a column's head is a caption; a row is 20 high and says what it is when pointed at
      assert.are.equal("NAME", br.list.heads[1].text:GetText())
      local row
      for _, r in ipairs(br.list.rows) do if r:IsShown() and (r.cells[1]:GetText() or ""):find("^Gold") then row = r end end
      assert.are.equal(20, row:GetHeight())
      local shown
      local realShow = K.ShowTip
      K.ShowTip = function(_, spec) shown = spec end
      row:GetScript("OnEnter")(row)
      K.ShowTip = realShow
      assert.are.same({ "Tracker", "ANCHOR_RIGHT" }, { shown.kind, shown.anchor })
      assert.truthy(shown.title:find("^Gold"))
      row:GetScript("OnLeave")(row)
      -- select it: a toggle for the state you switch, a menu button for what opens a list, More... a menu button
      row:GetScript("OnClick")(row, "LeftButton")
      local pill = br.actionPills[1]
      assert.are.same({ "toggle", "Counting", true }, { pill.kitKind, pill:GetText(), pill.kitOn })
      assert.are.same({ 1, "menu", "History..." }, { #br.actionBtns, br.actionBtns[1].kitKind, br.actionBtns[1]:GetText() })
      assert.are.same({ "menu", true }, { br.moreBtn.kitKind, br.moreBtn:IsShown() })
      assert.truthy(pill.kitTip(pill).title)                   -- the provider's tooltip, in the kit's grammar
      -- a detail item's button is a plate, 18 high in a row of 20
      local item
      for _, it in ipairs(br.detail.items) do if it:IsShown() and it.btn then item = item or it end end
      assert.are.same({ "action", "Add tile", 18 }, { item.btn.kitKind, item.btn:GetText(), item.btn:GetHeight() })
      -- a board: Pause is a plate, + Tile a menu button, On HUD a toggle; Delete (under More...) is a danger item
      ns.ShowExplorer(true, "boards")
      ns.BoardModel.Create("pocket", { name = "Spare" })
      ns.RefreshExplorer()
      br:Select(br.rowsData[1].key)
      local kinds = {}
      for _, b in ipairs(br.actionBtns) do kinds[b:GetText()] = b.kitKind end
      assert.are.same({ "menu", "action" }, { kinds["+ Tile"], kinds["Reset"] })
      assert.are.equal("toggle", br.actionPills[1].kitKind)
      assert.are.equal(before, K.untipped)                     -- every control it made has a tooltip
      -- Diagnostics' browser asks for no theme: the old widgets, the old heights, no leather
      _G.SlashCmdList.HCDIAG("")
      local con = ns.Windows.Content("hcdiag:console")
      con:SetSize(762, 568)
      con.tabs.Probes:GetScript("OnClick")(con.tabs.Probes)
      con.probes:SetSize(762, 502)
      local pb = ctx.diag.ProbesBrowser
      pb:Refresh()
      assert.are.same({ false, 18 }, { pb.sword, pb.rowH })
      assert.is_nil(con.probes.kitGround)
      assert.is_nil(pb.filterBtn and pb.filterBtn.kitKind)
      assert.is_nil(pb.list.bar.kitKind)
      assert.is_table(pb.searchBox.bg)                         -- Widgets.SearchBox
      assert.truthy(pb.tree.rows[1].art)                       -- the Auction House's category art
      assert.are.same({}, ctx.env.errors)
    end, { settings = { global = { tutorialSeen = true } } })
  end)

  it("writes every tooltip in one grammar: title, what it is and its state, description, pairs, can't, caution, clicks", function()
    UI.with(function(ctx)
      local K = ctx.hc.Kit
      local lines = K.TipLines({ title = "Gold", kind = "Reading", state = "Now: counting", on = true, text = "What it is.",
        rows = { { "From loot", "12g" } }, warn = "Its tracker is off.", caution = "An estimate.",
        hints = { "Click: one." }, right = "Right-click: two." })
      local texts = {}
      for i, l in ipairs(lines) do texts[i] = l.text end
      assert.are.same({ "Gold", "Reading. Now: counting", "What it is.", "From loot", "Its tracker is off.", "An estimate.",
        "Click: one.", "Right-click: two." }, texts)
      assert.are.same({ 1, 1, 1 }, lines[1].c)                 -- an item's name
      assert.are.same({ 0.1, 1, 0.1 }, lines[2].c)             -- on: an active set bonus
      assert.are.same({ 1, 0.82, 0 }, lines[3].c)              -- a talent's description
      assert.are.equal("12g", lines[4].right)
      assert.are.same({ 1, 0.13, 0.13 }, lines[5].c)           -- an unmet requirement
      assert.are.same({ 1, 0.75, 0.1 }, lines[6].c)
      assert.are.same({ 0, 1, 0 }, lines[7].c)                 -- "Use:", "Click to learn"
      assert.are.same({ 0.5, 0.5, 0.5 }, K.TipLines({ title = "x", state = "Now: off", on = false })[2].c)
      assert.are.same({ 1, 0.75, 0.1 }, K.TipLines({ title = "x", state = "Now: needs a look", on = "warn" })[2].c)
      assert.are.same({}, K.TipLines(nil))
      -- a frame gets its tooltip from a spec or from a function of the frame
      local f = _G.CreateFrame("Button", nil, _G.UIParent)
      local asked = 0
      K.Tip(f, function(self) asked = asked + 1; return { title = self == f and "mine" or "?" } end)
      f:GetScript("OnEnter")(f)
      f:GetScript("OnLeave")(f)
      assert.are.equal(1, asked)
      -- a tooltip the game fills itself (an item): the spec's custom function gets the tooltip
      local got
      K.Tip(f, { custom = function(tt, owner) got = owner == f and tt == _G.GameTooltip end })
      f:GetScript("OnEnter")(f)
      assert.is_true(got)
      -- (step 14) a tooltip someone else owns (the launcher's) is filled the same way, from its first line; a row's
      -- value not settled yet is faint
      local added = {}
      local tt = { AddLine = function(_, text, r, g, b) added[#added + 1] = { text, r, g, b } end,
        AddDoubleLine = function(_, l, rt, _, _, _, rr, rg, rb) added[#added + 1] = { l, rt, rr, rg, rb } end }
      K.FillTip(tt, { title = "Hard Counters", kind = "Version 1", rows = { { "Gold/h", "12g" }, { "Net", "3g", faint = true } },
        click = "Click: the window." })
      assert.are.same({ "Hard Counters", 1, 1, 1 }, added[1])
      assert.are.same({ "Version 1", 0.5, 0.5, 0.5 }, added[2])
      assert.are.same({ "Gold/h", "12g", 1, 1, 1 }, added[3])
      assert.are.same({ "Net", "3g", 0.5, 0.5, 0.5 }, added[4])
      assert.are.same({ "Click: the window.", 0, 1, 0 }, added[5])
      -- the launcher's own: the one grammar, with its click lines in green
      added = {}
      ctx.hc.LauncherTooltip(tt, true)
      assert.are.equal("Hard Counters", added[1][1])
      local last = added[#added]
      assert.truthy(last[1]:find("Shift", 1, true))
      local clicks = 0
      for _, a in ipairs(added) do if a[1]:find("^Click: ") or a[1]:find("^Right%-click: ") then clicks = clicks + 1 end end
      assert.are.equal(2, clicks)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("shows a reading the one way: its value, \"off\" with a click that turns its tracker on", function()
    UI.with(function(ctx)
      local K, HC = ctx.hc.Kit, ctx.HC
      local f = _G.CreateFrame("Frame", nil, _G.UIParent)
      local p = K.Ground(f, "parchment")
      local r = HC:GetReading("hc:gold")
      assert.truthy(r and r.tracker)
      p:Begin()
      assert.is_true(p:Reading("body", 0, 0, 80, 17, "hc:gold", { scope = "session" }))
      p:Finish()
      local cell = p.pool["v:body"][1]
      assert.are_not.equal("off", cell.value:GetText())
      assert.is_nil(cell.kitTip(cell).warn)
      HC:SetTrackerOn(r.tracker, false)
      local changed = 0
      p:Begin()
      assert.is_false(p:Reading("body", 0, 0, 80, 17, "hc:gold", { scope = "session", changed = function() changed = changed + 1 end }))
      p:Finish()
      assert.are.equal("off", cell.value:GetText())
      local tip = cell.kitTip(cell)
      assert.truthy(tip.warn:find("is off", 1, true))
      assert.are.equal("Click: switch it on.", tip.click)
      cell:GetScript("OnClick")(cell, "LeftButton")
      assert.is_true(HC:IsTrackerOn(r.tracker))
      assert.are.equal(1, changed)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("marks a value the game hides in combat with a faint SECRET under it, the number still shown (2026-12-19)", function()
    UI.with(function(ctx)
      local K, HC = ctx.hc.Kit, ctx.HC
      local hidden = false
      HC:RegisterReading("t:secretish", { title = "Attack power", scopes = { "now" },
        compute = function() return 1234 end, stale = function() return hidden, "in combat" end })
      local f = _G.CreateFrame("Frame", nil, _G.UIParent)
      local p = K.Ground(f, "parchment")
      p:Begin(); p:Reading("body", 0, 0, 80, 17, "t:secretish"); p:Finish()
      local cell = p.pool["v:body"][1]
      assert.is_true(cell.kitSecret == nil or not cell.kitSecret:IsShown())
      hidden = true
      p:Begin(); p:Reading("body", 0, 0, 80, 17, "t:secretish"); p:Finish()
      assert.are.equal("1,234", cell.value:GetText())              -- the number stays
      assert.is_true(cell.kitSecret:IsShown())
      assert.truthy(cell.kitSecret:GetText():find("S E C R E T", 1, true))
      hidden = false
      p:Begin(); p:Reading("body", 0, 0, 80, 17, "t:secretish"); p:Finish()
      assert.is_false(cell.kitSecret:IsShown())
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("opens the pattern page from /hc kit: both grounds, and no control of its own without a tooltip", function()
    UI.with(function(ctx)
      local K = ctx.hc.Kit
      local before = K.untipped
      _G.SlashCmdList.HARDCOUNTERS("kit")
      local f = _G.HardCountersKitPattern
      assert.truthy(f)
      assert.is_true(f:IsShown())
      assert.are.same({ "parchment", "leather" }, { f.halves[1].page.ground, f.halves[2].page.ground })
      assert.truthy(f.halves[1].controls.tabs)
      -- (0.7.2) the rail: with labels, with icons only, and longer than its room
      local c = f.halves[2].controls
      assert.are.same({ "one", false, true }, { c.rail.selected, c.rail.compact, c.railNarrow.compact })
      assert.are.same({ 0, true }, { c.rail.range, c.railLong.range > 0 })
      assert.are.equal(before, K.untipped)
      -- not a player's command: it is in no list
      for _, cmd in ipairs(ctx.hc.SlashList()) do assert.are_not.equal("kit", cmd.name) end
      _G.SlashCmdList.HARDCOUNTERS("kit")
      assert.is_false(f:IsShown())
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("draws every menu the one way: a caption that is no item, a box ticked or empty, a caret, a danger item", function()
    UI.with(function(ctx)
      local Menu = ctx.hc.Menu
      local anchor = _G.CreateFrame("Button", nil, _G.UIParent)
      local ran = 0
      Menu.Show(anchor, {
        { text = "A tile", title = true },
        { text = "Do it", func = function() ran = ran + 1 end },
        { text = "On HUD", checked = true, func = function() end },
        { text = "Only here", checked = false, func = function() end },
        { text = "Show as", sub = { { text = "Number" } } },
        { text = "Not now", disabled = true },
        { text = "Delete tile", danger = true, func = function() end },
      })
      local rows = _G.HardCountersMenu1.rows
      -- the caption (the user, 2026-12-17: "it shouldn't be highlightable"): ruled, still, and a click does nothing
      assert.are.same({ false, true }, { rows[1].hl:IsShown(), rows[1].rule:IsShown() })
      assert.is_false(Menu.Acts({ text = "A tile", title = true }))
      rows[1]:GetScript("OnClick")(rows[1])
      assert.is_true(Menu.IsShown())
      -- an item lights up; a ticked one has the filled mark, an unticked one of a list of ticks the hollow one
      assert.are.same({ true, false }, { rows[2].hl:IsShown(), rows[2].rule:IsShown() })
      assert.is_false(rows[2].tick:IsShown())                                        -- (not an item that ticks)
      assert.are.same({ true, true }, { rows[3].tick:IsShown(), rows[3].tick.tick:IsShown() })
      assert.are.same({ true, false }, { rows[4].tick:IsShown(), rows[4].tick.tick:IsShown() })
      -- a submenu has the caret and lights up; an item a click does nothing to stays still
      assert.are.same({ true, true }, { rows[5].arrow:IsShown(), rows[5].hl:IsShown() })
      assert.are.same({ false, false }, { rows[6].hl:IsShown(), rows[2].arrow:IsShown() })
      assert.is_true(Menu.Acts({ text = "x", disabled = true, onDisabled = function() end }))
      assert.is_true(rows[7].hl:IsShown())
      rows[2]:GetScript("OnClick")(rows[2])
      assert.are.equal(1, ran)
      assert.is_false(Menu.IsShown())
      -- a pack's menu is the same one
      ctx.HC:ShowMenu(anchor, { { text = "From a pack", title = true }, { text = "Add tile..." } })
      assert.is_true(Menu.IsShown())
      assert.are.equal("From a pack", _G.HardCountersMenu1.rows[1].text:GetText())
      Menu.Hide()
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("groups a menu: separators, a slider that keeps it open, a swatch; a row is clean for the next menu (0.7.4)", function()
    UI.with(function(ctx)
      local K, Menu = ctx.hc.Kit, ctx.hc.Menu
      local before = K.untipped
      _G.HardCountersMenu2 = nil                                   -- (another client's, from a spec before)
      local anchor = _G.CreateFrame("Button", nil, _G.UIParent)
      local pct, set, own = 60, {}, nil
      local slider = { min = 0, max = 100, step = 1, suffix = "%", get = function() return pct end,
        set = function(v, final) pct = v; set[#set + 1] = { v, final } end }
      local function items()
        return {
          { separator = true },                                    -- (nothing over it: left out)
          { text = "A tile", title = true },
          { text = "Do it", func = function() end },
          { separator = true },
          { separator = true },                                    -- (an empty group between the two)
          { text = "Opacity", slider = slider },
          { text = "Colour", color = { 0.2, 0.4, 0.6 }, sub = { { text = "Gold", color = { 1, 0.82, 0 } } } },
          { text = "Own", color = { get = function() return own end } },
          { separator = true },
        }
      end
      Menu.Show(anchor, items())
      local f = _G.HardCountersMenu1
      local rows = f.rows
      assert.are.equal(6, #rows)
      local function y(i) return (select(5, rows[i]:GetPoint(1))) end
      -- placed by the height of what is above: 20 a row, 9 a separator, 26 a slider, 6 around
      assert.are.same({ -6, -26, -46, -55, -81, -101 }, { y(1), y(2), y(3), y(4), y(5), y(6) })
      assert.are.same({ 260, 127, 9, 26 }, { f:GetWidth(), f:GetHeight(), rows[3]:GetHeight(), rows[4]:GetHeight() })
      -- a separator is a rule and nothing else; it and a slider's row don't light up, and a click leaves the menu open
      assert.are.same({ true, false, "", false }, { rows[3].rule:IsShown(), rows[3].hl:IsShown(), rows[3].text:GetText(), rows[4].hl:IsShown() })
      assert.are.same({ false, false }, { Menu.Acts({ separator = true }), Menu.Acts({ text = "x", slider = slider }) })
      rows[3]:GetScript("OnClick")(rows[3])
      rows[4]:GetScript("OnClick")(rows[4])
      assert.is_true(Menu.IsShown())
      -- the slider: live, the menu open, and no other row answers the pointer while it is dragged
      local s = rows[4].sliders.leather
      local track = s.track
      assert.are.same({ true, 60, "60%" }, { s:IsShown(), s:GetValue(), s.field:GetText() })
      track:GetScript("OnMouseDown")(track, "LeftButton")
      track:GetScript("OnValueChanged")(track, 41)
      rows[5]:GetScript("OnEnter")(rows[5])
      assert.is_nil(_G.HardCountersMenu2)
      track:GetScript("OnMouseUp")(track, "LeftButton")
      assert.are.same({ { 41, false }, { 41, true } }, set)
      assert.is_true(Menu.IsShown())
      -- a submenu opens, and the pointer on the slider closes it as any row does
      rows[5]:GetScript("OnEnter")(rows[5])
      local sub = _G.HardCountersMenu2
      assert.are.same({ true, true }, { sub:IsShown(), sub.rows[1].swatch:IsShown() })
      track:GetScript("OnEnter")(track)
      assert.is_false(sub:IsShown())
      -- a swatch where there is a colour, none while there is none
      assert.is_true(rows[5].swatch:IsShown())
      assert.is_nil(rows[6].swatch)
      own = 1
      Menu.Show(anchor, { { text = "Own", color = { get = function() return own, 0, 0 end } } })
      assert.is_true(rows[1].swatch:IsShown())
      assert.is_false(rows[2]:IsShown())
      -- the next menu, plain items over every kind: nothing of the last one is left in a row
      Menu.Show(anchor, { { text = "a" }, { text = "b" }, { text = "c" }, { text = "d" }, { text = "e" } })
      for i = 1, 5 do
        local b = rows[i]
        assert.are.same({ -6 - (i - 1) * 20, 20, false, true }, { y(i), b:GetHeight(), b.rule:IsShown(), b.hl:IsShown() })
        assert.is_false(b.swatch ~= nil and b.swatch:IsShown())
        assert.is_false(b.sliders ~= nil and b.sliders.leather:IsShown())
      end
      assert.are.equal("c", rows[3].text:GetText())
      -- a slider in a submenu, and one that can't be used
      Menu.Show(anchor, { { text = "Appearance", sub = { { text = "Opacity", slider = slider },
        { text = "Scale", slider = slider, disabled = true } } } })
      rows[1]:GetScript("OnEnter")(rows[1])
      local one, two = sub.rows[1].sliders.leather, sub.rows[2].sliders.leather
      one:GetScript("OnMouseWheel")(one, 1)
      two:GetScript("OnMouseWheel")(two, 1)
      assert.are.same({ 42, 3 }, { pct, #set })
      assert.are.same({ true, true }, { Menu.IsShown(), sub:IsShown() })
      assert.are.equal("Now: 42%", one.kitTip(one).state)
      assert.truthy(two.kitTip(two).warn)
      Menu.Hide()
      assert.are.equal(before, K.untipped)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  -- (2026-12-18, the first look at steps 5 to 9; the user: "popup panels should probably follow the theme of their
  -- parent panels", "some hair pixel lines are questionable", "we need a better symbol")
  it("gives a popup the ground of what opened it; tabs share one edge; a tick box says on by itself", function()
    UI.with(function(ctx)
      local K, Menu = ctx.hc.Kit, ctx.hc.Menu
      -- the ground of a thing is its own, else the nearest parent's; none in the Blizzard theme
      local paper = _G.CreateFrame("Frame", nil, _G.UIParent)
      local page = K.Ground(paper, "parchment")
      local onPaper = K.Action(page, "Copy link", { title = "Copy link" })
      local inner = _G.CreateFrame("Frame", nil, _G.CreateFrame("Frame", nil, page))
      local plain = _G.CreateFrame("Button", nil, _G.UIParent)
      local board = _G.CreateFrame("Frame", nil, _G.UIParent)
      board.kitGround = "glass"                                   -- (a HUD board says so itself)
      assert.are.same({ "parchment", "parchment", "glass" }, { K.GroundOf(onPaper), K.GroundOf(inner), K.GroundOf(board) })
      assert.is_nil(K.GroundOf(plain))
      assert.is_nil(K.GroundOf(nil))
      -- a menu: paper over paper, glass over a board, leather where the opener has no ground
      local items = { { text = "On", checked = true }, { text = "Off", checked = false } }
      Menu.Show(onPaper, items)
      assert.are.same({ "parchment", "parchment" }, { Menu.Ground(), _G.HardCountersMenu1.rows[1].tick.kitGround })
      Menu.Show(board, items)
      assert.are.same({ "glass", "glass" }, { Menu.Ground(), _G.HardCountersMenu1.rows[1].tick.kitGround })
      Menu.Show(plain, items)
      assert.are.equal("leather", Menu.Ground())
      Menu.Hide()
      -- the copy box: a kit dialog on its opener's ground; with no opener, the plain box of before
      local box = ctx.hc.ShowCopyBox("A link", "https://example.invalid", onPaper)
      assert.are.same({ "dialog", "parchment", "https://example.invalid" }, { box.kitKind, box.kitGround, box.text })
      assert.is_true(box:IsShown())
      box:Hide()
      -- tabs sit side by side and share one line: each after the first leaves out the edge it has in common
      local row = K.Tabs(page, { "I", "II", "III" }, nil, { tips = { { title = "I" }, { title = "II" }, { title = "III" } } })
      assert.are.same({ true, false, false }, { row.buttons[1].edges[3]:IsShown(), row.buttons[2].edges[3]:IsShown(), row.buttons[3].edges[3]:IsShown() })
      local col = K.Tabs(page, { "a", "b" }, nil, { vertical = true, tips = { { title = "a" }, { title = "b" } } })
      assert.are.same({ true, false, true }, { col.buttons[1].edges[1]:IsShown(), col.buttons[2].edges[1]:IsShown(), col.buttons[2].edges[3]:IsShown() })
      -- a tick box by itself; a state that only tells keeps its lamp
      local tick = K.Tick(page)
      assert.are.same({ "tick", "parchment", false }, { tick.kitKind, tick.kitGround, tick.tick:IsShown() })
      tick:Set(true)
      assert.is_true(tick.tick:IsShown())
      local lamp = K.Toggle(page, { title = "Counting" }, nil, { readOnly = true })
      lamp:SetState("Counting", true)
      assert.are.same({ false }, { lamp.hole:IsShown() })
      assert.is_nil(lamp.box)
      -- the third ground has every role, and K.Resnap runs
      for _, role in ipairs(K.ROLES) do assert.are.equal("number", type((K.Color(role, "glass")))) end
      K.Resnap()
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)
