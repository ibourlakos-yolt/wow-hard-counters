-- The edit form (UI/Form.lua, 0.7.4): the groups a quick menu flattens, a tab each; every kind of item as a field; each
-- change applied at once and the form drawn again from what it edits. It knows nothing of boards: a small made-up thing
-- is edited here.
require("bootstrap")
local UI = require("ui_boot")

local function click(b, button) b:GetScript("OnClick")(b, button) end
local function script(e, name) e:GetScript(name)(e) end

-- a thing to edit, and its groups as Boards builds a tile's
local function thing()
  local t = { name = "Gold", shape = "Bar", on = true, pct = 60, steps = {}, runs = 0, closed = 0 }
  local function shape(name)
    return { text = "|cffffd100" .. name .. "|r", checked = t.shape == name, func = function() t.shape = name end }
  end
  local function named(text, color)
    local on = t.color == nil
    if color then on = t.color ~= nil and t.color.key == text end
    return { text = text, checked = on,
      func = function() t.color = color and { color[1], color[2], color[3], 1, key = text } or nil end }
  end
  function t.groups()
    if t.gone then return nil end
    return {
      { key = "value", title = "Value", items = {
        { text = "Show as", sub = { shape("Bar"), { text = "Dials", sub = { shape("Gauge") } } }, tip = "How it is drawn." },
        { text = "Showing: Copper Ore (change)", label = "Showing", value = "Copper Ore", sub = { { text = "Pick" } } },
        { text = "Rename...", label = "Name", field = { maxLetters = 24, hint = "At most 24 letters.",
          get = function() return t.name end,
          set = function(text)
            if text == "Taken" then return false, "Another board has this name." end
            t.name = text
          end } },
        { text = "On my HUD", checked = t.on, func = function() t.on = not t.on end },
      } },
      { key = "look", title = "Appearance", items = {
        { text = "OPACITY", title = true },
        { text = "Opacity", slider = { min = 20, max = 100, step = 1, suffix = "%", get = function() return t.pct end,
          set = function(v, final) t.pct = v; t.steps[#t.steps + 1] = { v, final } end } },
        { separator = true },
        { text = "Number colour", sub = { named("Board's colour"), named("Gold", { 1, 0.82, 0 }) },
          color = { hasOpacity = true, default = { 1, 1, 1 },
            get = function() local c = t.color; if c then return c[1], c[2], c[3], c[4] end end,
            set = function(r, g, b, a) t.color = r and { r, g, b, a } or nil end,
            hold = t.holds and function() local c = t.color; return function() t.color = c end end or nil } },
        { text = "Reset look", func = function() t.runs = t.runs + 1 end, disabled = t.locked },
        { text = "Delete", danger = true, func = function() t.gone = true end },
      } },
    }
  end
  function t.spec(tab)
    return { title = function() return "Tile: " .. t.name end, groups = t.groups, tab = tab,
      onClose = function() t.closed = t.closed + 1 end }
  end
  return t
end

local function kinds(rows)
  local out = {}
  for i, r in ipairs(rows) do out[i] = r.kind end
  return out
end

-- the row of tabs on show, or nil
local function strip(f)
  for _, row in pairs(f.tabs) do if row:IsShown() then return row end end
  return nil
end

describe("the edit form", function()
  it("shows a tab per group and every kind of item as a field; a change applies at once and is drawn", function()
    UI.with(function(ctx)
      local ns, F, K = ctx.hc, ctx.hc.Form, ctx.hc.Kit
      local before = K.untipped
      assert.is_nil(F.Frame())
      assert.is_nil(F.Tab())
      assert.are.same({}, F.Rows())
      local t = thing()
      local f = F.Open(t.spec())
      assert.truthy(f)
      assert.are.equal(f, F.Frame())
      assert.are.same({ true, "leather", "Tile: Gold", 420, "DIALOG" },
        { f:IsShown(), f.kitGround, f.kitTitle, f:GetWidth(), f:GetFrameStrata() })
      local tab, keys = F.Tab()
      assert.are.equal("value", tab)
      assert.are.same({ "value", "look" }, keys)
      assert.are.same({ "Value", "Appearance" }, { strip(f).buttons[1].kitLabel, strip(f).buttons[2].kitLabel })
      local rows = F.Rows()
      assert.are.same({ "choice", "choice", "text", "toggle" }, kinds(rows))
      -- a choice: under its caption, the ticked one of its list or the value it is given; a pick is drawn
      local shape = rows[1].control
      assert.are.same({ "SHOW AS", "Bar", "SHOWING", "Copper Ore" },
        { rows[1].caption:GetText(), shape:GetText(), rows[2].caption:GetText(), rows[2].control:GetText() })
      assert.are.equal("How it is drawn.", shape.kitTip(shape).text)
      click(shape)
      assert.is_true(ns.Menu.IsShown())
      assert.are.equal("leather", ns.Menu.Ground())
      local menu = _G.HardCountersMenu1
      menu.rows[2]:GetScript("OnEnter")(menu.rows[2])
      click(_G.HardCountersMenu2.rows[1])                       -- (one a level down is drawn too)
      assert.are.same({ "Gauge", "Gauge", false }, { t.shape, F.Rows()[1].control:GetText(), ns.Menu.IsShown() })
      assert.are.equal(shape, F.Rows()[1].control)              -- the same frame, drawn again
      -- a tick box
      local on = F.Rows()[4].control
      assert.are.same({ "On my HUD", true }, { on:GetText(), on:GetChecked() })
      click(on)
      assert.are.same({ false, false }, { t.on, on:GetChecked() })
      -- a text: Enter applies it (the title follows), Escape puts the old one back, a refusal says why
      local name = F.Rows()[3].control
      assert.are.same({ "NAME", "Gold" }, { F.Rows()[3].caption:GetText(), name:GetText() })
      name:SetText("Silver")
      script(name, "OnEnterPressed")
      assert.are.same({ "Silver", "Tile: Silver" }, { t.name, f.kitTitle })
      name:SetText("Nonsense")
      script(name, "OnEscapePressed")
      assert.are.same({ "Silver", "Silver" }, { t.name, name:GetText() })
      name:SetText("Taken")
      script(name, "OnEditFocusLost")
      assert.are.same({ "Silver", "Silver", "Another board has this name." }, { t.name, name:GetText(), f.note:GetText() })
      name:SetText("Copper")
      script(name, "OnEditFocusLost")
      assert.are.same({ "Copper", "" }, { t.name, f.note:GetText() })
      assert.are.equal(before, K.untipped)
      assert.are.same({}, ctx.env.errors)
      F.Close()
      assert.are.same({ 1, false }, { t.closed, f:IsShown() })
      assert.is_nil(F.Frame())
    end)
  end)

  it("has sliders, colours and buttons: live while dragged, the game's picker or a code typed", function()
    UI.with(function(ctx)
      local ns, F, K = ctx.hc, ctx.hc.Form, ctx.hc.Kit
      local before = K.untipped
      local t = thing()
      local f = F.Open(t.spec("look"))
      assert.are.equal("look", (F.Tab()))
      assert.are.same({ "title", "slider", "separator", "color", "action", "action" }, kinds(F.Rows()))
      -- both tabs are one height: the tallest group's
      local tall = f:GetHeight()
      click(strip(f).buttons[1])
      assert.are.same({ "value", tall }, { (F.Tab()), f:GetHeight() })
      click(strip(f).buttons[2])
      -- the slider: set live, and the form waits for the hand to leave before it draws
      local s = F.Rows()[2].control
      assert.are.same({ 60, "60%" }, { s:GetValue(), s.field:GetText() })
      s.track:GetScript("OnMouseDown")(s.track, "LeftButton")
      s.track:GetScript("OnValueChanged")(s.track, 41)
      t.name = "Moved"
      F.Refresh()
      assert.are.same({ 41, "Tile: Gold" }, { t.pct, f.kitTitle })
      s.track:GetScript("OnMouseUp")(s.track, "LeftButton")
      assert.are.same({ { 41, false }, { 41, true } }, t.steps)
      assert.are.equal("Tile: Moved", f.kitTitle)
      script(s.field, "OnEditFocusGained")
      s.field:SetText("5")
      script(s.field, "OnEnterPressed")
      assert.are.same({ 20, "20%" }, { t.pct, s.field:GetText() })
      -- a colour with none of its own: the default's chip and code, the ticked name
      local row = F.Rows()[4]
      assert.are.same({ 1, 1, 1, 1 }, { row.swatch:GetColor() })
      assert.are.same({ "#ffffff", "Board's colour" }, { row.hex:GetText(), row.menu:GetText() })
      -- a code typed: six digits, or eight for one that is seen through; anything else puts the old one back
      row.hex:SetText("336699")
      script(row.hex, "OnEnterPressed")
      assert.are.same({ 0.2, 0.4, 0.6, 1 }, t.color)
      assert.are.same({ "#336699", "Custom" }, { row.hex:GetText(), row.menu:GetText() })
      row.hex:SetText(" #33669933 ")
      script(row.hex, "OnEditFocusLost")
      assert.are.same({ 0.2, 0.4, 0.6, 0.2 }, t.color)
      assert.are.equal("#33669933", row.hex:GetText())
      for _, bad in ipairs({ "", "zz", "12345", "#1234567" }) do
        row.hex:SetText(bad)
        script(row.hex, "OnEditFocusLost")
        assert.are.equal("#33669933", row.hex:GetText())
      end
      -- one by name, from the menu beside it
      click(row.menu)
      click(_G.HardCountersMenu1.rows[2])
      assert.are.same({ "Gold", "Gold", "#ffd100" }, { t.color.key, row.menu:GetText(), row.hex:GetText() })
      -- no picker in this client: the swatch says so
      local tip = row.swatch.kitTip(row.swatch)
      assert.truthy(tip.caution)
      assert.is_nil(tip.click)
      click(row.swatch)
      assert.are.equal("Gold", t.color.key)
      -- the game's picker: from the colour it has, live; Cancel puts it back
      local asked
      ns.wow.canPickColor = function() return true end
      ns.wow.pickColor = function(o) asked = o; return true end
      tip = row.swatch.kitTip(row.swatch)
      assert.is_nil(tip.caution)
      assert.truthy(tip.click)
      click(row.swatch)
      assert.are.same({ 1, 0.82, 0, 1, true }, { asked.r, asked.g, asked.b, asked.a, asked.hasOpacity })
      asked.onCancel()                                          -- (nothing moved: the named colour stays named)
      assert.are.equal("Gold", t.color.key)
      asked.onChange(0, 0, 1, 0.5)
      assert.are.same({ 0, 0, 1, 0.5 }, t.color)
      assert.are.same({ 0, 0, 1, 0.5 }, { row.swatch:GetColor() })
      asked.onCancel()
      assert.are.same({ 1, 0.82, 0, 1 }, t.color)
      -- a caller that can put back more than r, g, b (the name) does it itself; nothing of its own goes back to nothing
      t.holds, t.color = true, { 1, 0.82, 0, 1, key = "Gold" }
      F.Refresh()
      click(row.swatch)
      asked.onChange(0, 0, 1, 1)
      asked.onCancel()
      assert.are.equal("Gold", t.color.key)
      t.holds, t.color = nil, nil
      F.Refresh()
      click(row.swatch)
      asked.onChange(0, 0, 1, 1)
      asked.onCancel()
      assert.is_nil(t.color)
      -- a button; one that can't be used now
      local reset = F.Rows()[5].control
      click(reset)
      assert.are.same({ "Reset look", 1 }, { reset:GetText(), t.runs })
      click(reset, "RightButton")
      t.locked = true
      F.Refresh()
      click(F.Rows()[5].control)
      assert.are.same({ 1, false }, { t.runs, F.Rows()[5].control.kitUsable })
      assert.truthy(reset.kitTip(reset).warn)
      -- every control has its tooltip, whatever it holds
      for _, r in ipairs(F.Rows()) do
        for _, w in ipairs({ r.control or false, r.menu or false, r.hex or false }) do
          if w then assert.are.equal("string", type(w.kitTip(w).title)) end
        end
      end
      assert.are.equal(before, K.untipped)
      -- what it edits is gone: it closes, and says so once
      click(F.Rows()[6].control)
      assert.are.same({ true, false, 1 }, { t.gone, f:IsShown(), t.closed })
      assert.is_nil(F.Frame())
      F.Refresh()
      F.Close()
      assert.are.equal(1, t.closed)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("does not draw over a field that is typed in; another control applies what was typed first", function()
    UI.with(function(ctx)
      local F = ctx.hc.Form
      local t = thing()
      local f = F.Open(t.spec())
      local name, on = F.Rows()[3].control, F.Rows()[4].control
      script(name, "OnEditFocusGained")
      name:SetText("Half a na")
      t.on = false                                              -- (changed from outside: the quick menu, a slash command)
      F.Refresh()
      assert.are.same({ "Half a na", true }, { name:GetText(), on:GetChecked() })
      name:SetText("Gold")                                      -- (left as it was: nothing to apply, what waited is drawn)
      script(name, "OnEditFocusLost")
      assert.are.same({ "Gold", false }, { t.name, on:GetChecked() })
      script(name, "OnEditFocusGained")
      name:SetText("Copper")
      click(on)
      assert.are.same({ "Copper", true, "Tile: Copper", true }, { t.name, t.on, f.kitTitle, on:GetChecked() })
      -- a tab, and Close, do the same
      script(name, "OnEditFocusGained")
      name:SetText("Tin")
      click(strip(f).buttons[2])
      assert.are.same({ "Tin", "look" }, { t.name, (F.Tab()) })
      click(strip(f).buttons[1])
      name = F.Rows()[3].control
      script(name, "OnEditFocusGained")
      name:SetText("Iron")
      click(f.closeBtn)
      assert.are.same({ "Iron", false, 1 }, { t.name, f:IsShown(), t.closed })
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("makes nothing once it is warm, has no tabs for one group, and is one form at a time", function()
    UI.with(function(ctx)
      local F = ctx.hc.Form
      local t = thing()
      local f = F.Open(t.spec())
      click(strip(f).buttons[2])
      click(strip(f).buttons[1])
      local made, real = 0, _G.CreateFrame
      _G.CreateFrame = function(...) made = made + 1; return real(...) end
      F.Refresh()
      click(strip(f).buttons[2])
      F.Refresh()
      click(strip(f).buttons[1])
      assert.are.equal(0, made)
      _G.CreateFrame = real
      -- another thing in the same frame: the first one's edit is over
      local groups = function() return { { title = "Only", items = { { text = "One", checked = false, func = function() end } } } } end
      assert.are.equal(f, F.Open({ title = "Other", groups = groups, tab = "no such tab" }))
      assert.are.same({ 1, "Other", 1 }, { t.closed, f.kitTitle, (F.Tab()) })
      assert.is_nil(strip(f))
      assert.are.same({ "toggle" }, kinds(F.Rows()))
      -- another ground is another frame, still one at a time
      local g = F.Open({ title = "On paper", ground = "parchment", groups = groups })
      assert.are.same({ "parchment", true, false }, { g.kitGround, g:IsShown(), f:IsShown() })
      assert.are.equal(g, F.Frame())
      -- nothing to edit: no form; a groups function that fails is reported, not thrown
      assert.is_nil(F.Open({ title = "Gone", groups = function() return {} end }))
      assert.is_nil(F.Frame())
      assert.is_nil(F.Open(nil))
      assert.is_nil(F.Open({ title = "No groups" }))
      assert.are.same({}, ctx.env.errors)
      assert.is_nil(F.Open({ title = "Broken", groups = function() error("broken") end }))
      assert.are.equal(1, #ctx.env.errors)
    end)
  end)
end)
