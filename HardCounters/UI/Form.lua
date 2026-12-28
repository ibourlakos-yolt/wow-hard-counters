-- Form (0.7.4): what a quick menu changes, laid out as a form. The user, 2026-12-27: "along side the existing
-- right-click context menu, we have to offer the option to modify a tile or a board in their own forms ... semantically
-- grouped ... tabs or field groups for the edit form". One description, two faces: the same groups of items a menu
-- flattens are drawn here a tab per group, so the two can't disagree. The form knows nothing of boards: a caller hands
-- it a function that builds the groups, and it asks again after every change.
--
--   ns.Form.Open({ title = "Tile: Gold/h", groups = function() return { { key = "value", title = "Value", items = {
--     ... } }, ... } end, tab = "look", ground = "leather", onClose = fn })
--
-- An item is a menu's item (UI/Menu.lua) plus what a field needs. Its kind is read from what it carries, in this order:
--   separator = true            a rule
--   title = true                a small caption over what follows
--   slider = { min, max, step, get, set(v, final), suffix }                    a slider; set is live while it is dragged
--   color = { get, set(r, g, b, a), hasOpacity, default, toHex, fromHex, hold }   a swatch (the game's picker), the named
--                               colours of `sub`, a hex field
--   field = { get, set(text), maxLetters, hint }                               a text field; set answers false, why: no
--   opens = function(button)    a menu button showing `value`; a click opens something of the caller's own to choose in
--                               (the item picker), which calls Form.Refresh once a choice is made
--   sub = { ... }               a menu button showing `value`, else the ticked one of `sub`
--   checked = true or false     a tick box, `func` on a click
--   func                        a button (`danger`: in the bad colour)
-- and on any of them `text`, `label` (the field's name, where `text` carries the value too), `tip`, `disabled`.
--
-- Each change applies at once; there is only Close (the quick menu works that way, and the board is in sight). While a
-- field is typed in or a thumb is dragged nothing is redrawn: the redraw waits for the hand to leave. Clicking another
-- control applies what was typed first.
-- luacheck: no max line length (tooltips: one sentence, one string)
local ADDON, ns = ...

local L, K = ns.L, ns.Kit
local format, floor, max, min = string.format, math.floor, math.max, math.min

local Form = {}
ns.Form = Form

local WIDTH = 420
local CHROME_W, CHROME_H = 18, 36                    -- what the dialog's own frame takes of its size
local TOP, CAP_H, HEX_W, TAB_MAX = 10, 14, 90, 120

local forms = {}                                     -- ground -> its dialog (a frame is never destroyed: one a ground)
local open                                           -- the one on screen

---------------------------------------------------------------------------
-- Reading an item
---------------------------------------------------------------------------

-- a caller's function, asked safely: its answers, or nothing (the error is reported)
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d = pcall(fn, ...)
  if ok then return a, b, c, d end
  if ns.Error then ns.Error(a) end
  return nil
end

-- a text without the colour codes and the spaces around it
local function strip(s)
  s = tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  return s:match("^%s*(.-)%s*$")
end

-- the field's name: "Rename..." asks in a menu; in a form it is a field
local function nameOf(item) return (strip(item.label or item.text):gsub("%.%.%.$", "")) end

local function kindOf(item)
  if item.separator then return "separator" end
  if item.title then return "title" end
  if type(item.slider) == "table" then return "slider" end
  if type(item.color) == "table" and type(item.color.set) == "function" then return "color" end
  if type(item.field) == "table" then return "text" end
  if type(item.opens) == "function" or type(item.sub) == "table" then return "choice" end
  if item.checked ~= nil then return "toggle" end
  return "action"
end

-- the text of the ticked item of a list, however deep
local function ticked(items)
  for _, it in ipairs(items or {}) do
    if it.checked == true and not it.title then return strip(it.text) end
    local deep = type(it.sub) == "table" and ticked(it.sub)
    if deep then return deep end
  end
  return nil
end

local function valueOf(item, other)
  if item.value ~= nil then return strip(item.value) end
  return ticked(item.sub) or other
end

-- a colour given as r, g, b, a or as one table of them; nil when it is none
local function rgba(r, g, b, a)
  if type(r) == "table" then r, g, b, a = r[1], r[2], r[3], r[4] end
  if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return nil end
  return r, g, b, a or 1
end

-- an item's colour now: r, g, b, a, own. Nothing set of its own: the default it falls back on, own = false; or nil
local function colorNow(item)
  local c = item.color
  local r, g, b, a = rgba(call(c.get))
  if r then return r, g, b, a, true end
  if type(c.default) == "function" then r, g, b, a = rgba(call(c.default)) else r, g, b, a = rgba(c.default) end
  if r then return r, g, b, a, false end
  return nil
end

local function byte(v) return floor(max(0, min(1, v)) * 255 + 0.5) end

-- "#rrggbb", two digits more for a colour that is seen through
local function hexOf(item, r, g, b, a)
  if not r then return "" end
  local s = call(item.color.toHex, r, g, b, a)
  if type(s) ~= "string" then
    s = format("%02x%02x%02x", byte(r), byte(g), byte(b))
    if item.color.hasOpacity and a < 1 then s = s .. format("%02x", byte(a)) end
  end
  return s:sub(1, 1) == "#" and s or ("#" .. s)
end

local function hexTo(item, text)
  if type(item.color.fromHex) == "function" then return rgba(call(item.color.fromHex, text)) end
  local s = (text or ""):match("^%s*#?(%x+)%s*$")
  if not s or (#s ~= 6 and #s ~= 8) then return nil end
  local function part(i) return (tonumber(s:sub(i, i + 1), 16) or 0) / 255 end
  return part(1), part(3), part(5), #s == 8 and part(7) or 1
end

---------------------------------------------------------------------------
-- The hand: a field typed in, a thumb dragged
---------------------------------------------------------------------------

local function note(d, text)
  d.note:SetText(text or "")
end

local function settle(d)
  if d.pending then Form.Refresh() end
end

-- the player goes on to something else (never `but`): what they typed is applied first
local function leave(d, but)
  local e = d.typing
  if not e or e == but then return end
  d.typing = nil
  if e.kitCommit then e.kitCommit(e) end
  e:ClearFocus()
  settle(d)
end

-- a field is done with: out of it, and what waited for it is drawn
local function quit(d, e)
  if d.typing == e then d.typing = nil end
  e:ClearFocus()
  settle(d)
end

-- know which field the cursor is in, on top of what the field does itself at each
local function follow(d, e)
  local gained, lost = e.kitGained, e.kitLost
  e:OnFocus(function(self)
    if self.item and self.item.disabled then self:ClearFocus(); return end
    leave(d, self)
    d.typing = self
    if gained then gained(self) end
  end, function(self)
    if d.typing == self then d.typing = nil end
    if lost then lost(self) end
    settle(d)
  end)
end

local function busy(d)
  if d.typing then return true end
  for _, s in ipairs(d.page.pool.slider or {}) do
    if s.dragging then return true end
  end
  return false
end

-- a click on a control: what was typed first, then this. Its item is read after: the redraw may have changed it
local function clicked(w, button)
  if button == "RightButton" then return nil end
  note(w.form)                                       -- (first: what was typed may be refused now, and say why)
  leave(w.form)
  if not w.form.spec or not w.item or w.item.disabled then return nil end
  return w.item
end

local function click(w, button)
  local item = clicked(w, button)
  if not item then return end
  call(item.func)
  Form.Refresh()
end

-- a list to pick from, each pick followed by a redraw of the form
local function wrap(items)
  local out = {}
  for i, it in ipairs(items) do
    local c = {}
    for k, v in pairs(it) do c[k] = v end
    if type(it.func) == "function" then
      c.func = function() call(it.func); Form.Refresh() end
    end
    if type(it.onDisabled) == "function" then
      c.onDisabled = function() call(it.onDisabled); Form.Refresh() end
    end
    if type(it.slider) == "table" then
      c.slider = {}
      for k, v in pairs(it.slider) do c.slider[k] = v end
      c.slider.set = function(v, final)
        call(it.slider.set, v, final)
        if final then Form.Refresh() end
      end
    end
    if type(it.sub) == "table" then c.sub = wrap(it.sub) end
    out[i] = c
  end
  return out
end

local function openList(w, button)
  local item = clicked(w, button)
  if item and type(item.opens) == "function" then call(item.opens, w); return end
  if not (item and item.sub and ns.Menu) then return end
  local stays = false
  for _, it in ipairs(item.sub) do if it.keepOpen then stays = true end end
  if stays then                                      -- (a list of ticks that stays up asks for itself again)
    ns.Menu.Show(w, function() return wrap(w.item and w.item.sub or {}) end)
  else
    ns.Menu.Show(w, wrap(item.sub))
  end
end

---------------------------------------------------------------------------
-- The controls: made once each, drawn again for whatever item comes (their tooltips read the item)
---------------------------------------------------------------------------

local function cant(item) return item.disabled and L["It can't be changed now."] or nil end

local function choiceTip(self)
  local item = self.item
  if not item then return nil end
  local opens = type(item.opens) == "function"
  return { title = nameOf(item), kind = L["Menu"], state = format(L["Now: %s"], self:GetText() or ""), text = item.tip,
    warn = cant(item), click = not item.disabled and (opens and L["Click: choose another."] or L["Click: the list."]) or nil }
end

local function toggleTip(self)
  local item = self.item
  if not item then return nil end
  return { title = nameOf(item), kind = L["Tick"], state = self.kitOn and L["Now: ticked"] or L["Now: not ticked"],
    on = self.kitOn and true or false, text = item.tip, warn = cant(item),
    click = not item.disabled and L["Click: tick or untick it."] or nil }
end

local function actionTip(self)
  local item = self.item
  if not item then return nil end
  return { title = nameOf(item), kind = L["Action"], text = item.tip, warn = item.disabled and L["It can't be used now."] or nil }
end

local function sliderTip(self)
  local item = self.item
  if not item then return nil end
  return { title = nameOf(item), kind = L["Slider"], state = format(L["Now: %s"], self:Text()), text = item.tip, warn = cant(item),
    hints = not item.disabled and { L["Drag it, or turn the mouse wheel over it."], L["Type a number, then Enter."] } or nil }
end

local function textTip(self)
  local item = self.item
  if not item then return nil end
  return { title = nameOf(item), kind = L["Text"], text = { item.tip or "", item.field and item.field.hint or "" }, warn = cant(item),
    hints = not item.disabled and { L["Enter: apply it."], L["Escape: put the old text back."] } or nil }
end

local function hexTip(self)
  local item = self.item
  if not item then return nil end
  local opacity = item.color and item.color.hasOpacity
  return { title = format(L["%s, as a code"], nameOf(item)), kind = L["Text"],
    text = opacity and L["The colour as six digits of red, green and blue (ffd100 is gold); two more set how solid it is (80 is half)."]
      or L["The colour as six digits of red, green and blue (ffd100 is gold)."],
    warn = cant(item), hints = not item.disabled and { L["Enter: apply it."], L["Escape: put the old text back."] } or nil }
end

local function canPick()
  local W = ns.wow
  return W and W.canPickColor and W.canPickColor() and true or false
end

local function swatchTip(self)
  local item = self.item
  if not item then return nil end
  local can = canPick()
  local state = self.hex and self.hex.old or ""
  return { title = nameOf(item), kind = L["Colour"], state = state ~= "" and format(L["Now: %s"], state) or nil, text = item.tip,
    warn = cant(item),
    caution = not can and L["The game's colour picker is not available here: type the colour's code in the field beside it."] or nil,
    click = can and not item.disabled and L["Click: the game's colour picker."] or nil }
end

local function commitText(e)
  local d, item, old = e.form, e.item, e.old
  local text = e:GetText() or ""
  if text == old then return end
  if not (d.spec and item) or item.disabled then e:SetText(old or ""); return end
  e.old = text                                       -- (before the caller's function: it may redraw the form itself)
  local ok, why = call(item.field.set, text)
  if ok == false then
    e.old = old
    e:SetText(old or "")
    note(d, type(why) == "string" and why or nil)
    return
  end
  note(d)
  Form.Refresh()
end

local function commitHex(e)
  local d, item, old = e.form, e.item, e.old
  local text = e:GetText() or ""
  if text == old then return end
  local r, g, b, a
  if d.spec and item and not item.disabled then r, g, b, a = hexTo(item, text) end
  if not r then e:SetText(old or ""); return end
  if not item.color.hasOpacity then a = 1 end
  e.old = text
  note(d)
  call(item.color.set, r, g, b, a)
  Form.Refresh()
end

local function newField(p, tip, commit)
  local d = p.kitForm
  local e = K.Field(p, tip, { width = d.w })
  e.form, e.kitCommit = d, commit
  e:SetScript("OnEnterPressed", function(self) commit(self); quit(d, self) end)
  e:SetScript("OnEscapePressed", function(self) self:SetText(self.old or ""); quit(d, self) end)
  e:OnFocus(nil, commit)
  follow(d, e)
  return e
end

--- The game's picker on a swatch's colour, live; its Cancel puts back what was there.
local function pick(w, button)
  local item = clicked(w, button)
  if not item then return end
  if not canPick() then
    if w.hex then w.hex:SetFocus() end               -- (the way round it)
    return
  end
  local c = item.color
  local r, g, b, a, own = colorNow(item)
  local back = call(c.hold)                          -- (a caller that knows more than r, g, b: a colour by name)
  local changed = false
  ns.wow.pickColor({ r = r or 1, g = g or 1, b = b or 1, a = a or 1, hasOpacity = c.hasOpacity and true or false,
    onChange = function(nr, ng, nb, na)
      changed = true
      call(c.set, nr, ng, nb, na)
      Form.Refresh()
    end,
    onCancel = function()
      if not changed then return end
      if type(back) == "function" then call(back)
      elseif own then call(c.set, r, g, b, a)
      else call(c.set, nil) end
      Form.Refresh()
    end })
end

local MAKE = {
  choice = function(p) return K.MenuButton(p, "", choiceTip, openList, { width = p.kitForm.w }) end,
  toggle = function(p) return K.Toggle(p, toggleTip, click, { width = p.kitForm.w, bare = true, steady = true }) end,
  action = function(p) return K.Action(p, "", actionTip, click) end,
  danger = function(p) return K.Action(p, "", actionTip, click, { danger = true }) end,
  text = function(p) return newField(p, textTip, commitText) end,
  hex = function(p) return newField(p, hexTip, commitHex) end,
  swatch = function(p) return K.Swatch(p, swatchTip, pick, { size = K.M.control }) end,
  slider = function(p)
    local d = p.kitForm
    local s = K.Slider(p, sliderTip, { width = d.w })
    s.moved = function(v, final)
      leave(d, s.field)
      if d.spec and s.item then call(s.item.slider.set, v, final) end
      if not final then return end
      if d.typing == s.field then                    -- (dragged, or Enter: the cursor has no business in it now)
        d.typing = nil
        s.field:ClearFocus()
      end
      Form.Refresh()
    end
    s.field.kitCommit = function() s:Commit() end
    follow(d, s.field)
    return s
  end,
}

-- the next free control of a kind, at x, y, for this item
local function put(d, kind, item, x, y)
  local w = d.page:Take(kind, MAKE[kind])
  w.form, w.item = d, item
  d.page:Place(w, x, y)
  w:Show()
  return w
end

local function putField(d, kind, item, x, y, width, text, letters)
  local e = put(d, kind, item, x, y)
  e:SetWidth(width)
  e:SetMaxLetters(letters or 0)                      -- (before the text: the item it held last may have allowed fewer)
  e.old = text
  e:SetText(text)
  if e.SetCursorPosition then e:SetCursorPosition(0) end
  e:SetTextColor(K.Color(item.disabled and "faint" or "text", d.kitGround))
  return e
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------

-- what each kind takes of the page, the air under it included
local HEIGHT = { separator = 12, title = 24, toggle = 26, action = 30, choice = 44, text = 44, slider = 44, color = 44 }

local function heightOf(group)
  local h = 0
  for _, item in ipairs(group.items or {}) do h = h + HEIGHT[kindOf(item)] end
  return h
end

local DRAW = {
  separator = function(d, _, x, y) d.page:Line(x, y + 4, d.w) end,
  title = function(d, item, x, y)
    d.page:Text("cap", x, y + 3, d.w, nameOf(item):upper(), "LEFT", "heading")
    d.page:Line(x, y + 16, d.w)
  end,
  toggle = function(d, item, x, y, row)
    local w = put(d, "toggle", item, x, y)
    w:SetState(strip(item.text), item.checked and true or false)
    w:SetUsable(not item.disabled)
    row.control = w
  end,
  action = function(d, item, x, y, row)
    local w = put(d, item.danger and "danger" or "action", item, x, y)
    w:SetText(strip(item.text))
    w:SetUsable(not item.disabled)
    row.control = w
  end,
  choice = function(d, item, x, y, row)
    local w = put(d, "choice", item, x, y + CAP_H)
    w:SetWidth(d.w)
    w:SetText(valueOf(item, L["Choose..."]))
    w:SetUsable(not item.disabled)
    row.control = w
  end,
  text = function(d, item, x, y, row)
    local w = putField(d, "text", item, x, y + CAP_H, d.w, tostring(call(item.field.get) or ""), item.field.maxLetters)
    row.control = w
  end,
  slider = function(d, item, x, y, row)
    local w = put(d, "slider", item, x, y + CAP_H)
    local s = item.slider
    w:Setup({ min = s.min, max = s.max, step = s.step, suffix = s.suffix, value = call(s.get), onChange = w.moved })
    w:SetUsable(not item.disabled)
    row.control = w
  end,
  color = function(d, item, x, y, row)
    local r, g, b, a, own = colorNow(item)
    local size, gap = K.M.control, K.M.gap
    local w = put(d, "swatch", item, x, y + CAP_H)
    w:SetColor(r, g, b, a)
    w:SetUsable(not item.disabled)
    local at = x + size + gap
    if type(item.sub) == "table" then
      local m = put(d, "choice", item, at, y + CAP_H)
      m:SetWidth(d.w - size - HEX_W - 2 * gap)
      m:SetText(valueOf(item, own and L["Custom"] or L["Default"]))
      m:SetUsable(not item.disabled)
      row.menu = m
      at = x + d.w - HEX_W
    end
    w.hex = putField(d, "hex", item, at, y + CAP_H, HEX_W, hexOf(item, r, g, b, a))
    row.control, row.swatch, row.hex = w, w, w.hex
  end,
}
local CAPTIONED = { choice = true, text = true, slider = true, color = true }

local function keyOf(group, i) return group.key or i end

-- the row of tabs for these groups: one a set of titles, kept (a tile's two, a board's four); none for one group
local function tabsFor(d, groups)
  local titles, tips = {}, {}
  for i, g in ipairs(groups) do
    titles[i] = strip(g.title or g.key or i)
    tips[i] = { title = titles[i], kind = L["Tab"], text = g.tip, click = L["Click: show its fields."] }
  end
  local set = #groups > 1 and table.concat(titles, "\n") or nil
  for key, row in pairs(d.tabs) do row:SetShown(key == set) end
  if not set then return nil end
  local row = d.tabs[set]
  if not row then
    row = K.Tabs(d.page, titles, function(i)
      note(d)
      leave(d)
      local g = d.groups and d.groups[i]
      if not (d.spec and g) then return end
      d.tab = keyOf(g, i)
      Form.Refresh()
    end, { width = min(TAB_MAX, floor(d.w / #titles)), tips = tips })
    d.page:Place(row, K.M.margin, TOP)
    d.tabs[set] = row
  end
  return row
end

local function draw(d)
  if d.drawing then return end                       -- (a caller's function that asks for a redraw while being asked)
  d.drawing, d.pending = true, false
  local groups = call(d.spec.groups)
  if type(groups) ~= "table" or #groups == 0 then    -- (the tile or the board is gone)
    d.drawing = false
    Form.Close()
    return
  end
  if not d.spec then d.drawing = false; return end   -- (asking closed it)
  local title = d.spec.title
  if type(title) == "function" then title = call(title) end
  d:SetDialogTitle(strip(title))

  local at
  for i, g in ipairs(groups) do if keyOf(g, i) == d.tab then at = i end end
  at = at or min(d.at or 1, #groups)
  d.groups, d.at, d.tab = groups, at, keyOf(groups[at], at)

  local M = K.M
  local tabs = tabsFor(d, groups)
  if tabs then tabs:Select(at) end
  local top = TOP + (tabs and M.control + 12 or 0)
  local tallest = 0
  for _, g in ipairs(groups) do tallest = max(tallest, heightOf(g)) end

  local p, y, rows = d.page, top, {}
  p:Begin()
  for _, item in ipairs(groups[at].items or {}) do
    local kind = kindOf(item)
    local row = { kind = kind, item = item, y = y }
    if CAPTIONED[kind] then row.caption = p:Caption(M.margin, y, d.w, nameOf(item):upper()) end
    DRAW[kind](d, item, M.margin, y, row)
    rows[#rows + 1] = row
    y = y + HEIGHT[kind]
  end
  p:Finish()
  d.rows = rows
  d:SetHeight(CHROME_H + top + tallest + M.gap + M.control + M.margin)
  d.drawing = false
end

-- the edit in this dialog is over
local function finish(d)
  local spec = d.spec
  d.spec, d.groups, d.typing, d.pending = nil, nil, nil, false
  if open == d then open = nil end
  if spec then call(spec.onClose) end
end

local function build(ground)
  local M = K.M
  local name = "HardCountersForm" .. (ground == "leather" and "" or "_" .. ground)
  local d = K.Dialog(name, { width = WIDTH, height = 300, ground = ground, title = "" })
  d:SetPoint("CENTER", rawget(_G, "UIParent"), "CENTER", 0, 0)
  d.w = WIDTH - CHROME_W - 2 * M.margin
  d.tabs, d.rows = {}, {}
  d.page.kitForm = d
  d.closeBtn = K.Action(d.page, L["Close"], function() return { title = L["Close"], kind = L["Action"],
    text = L["Close the form. Every change is already made."], hints = { L["Escape does the same."] } } end,
    function() d:Hide() end, { width = 90 })
  d.closeBtn:SetPoint("BOTTOMRIGHT", d.page, "BOTTOMRIGHT", -M.margin, M.margin)
  d.note = d.page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  K.Face(d.note, "body", ground)
  d.note:SetTextColor(K.Color("bad", ground))
  d.note:SetPoint("BOTTOMLEFT", d.page, "BOTTOMLEFT", M.margin, M.margin + 5)
  d.note:SetPoint("RIGHT", d.closeBtn, "LEFT", -M.pad, 0)
  d.note:SetJustifyH("LEFT")
  d:SetScript("OnHide", function(self)
    if self:IsShown() then return end                -- (the whole interface was hidden, Alt+Z: the form comes back)
    leave(self)
    if ns.Menu then ns.Menu.Hide() end
    finish(self)
  end)
  forms[ground] = d
  return d
end

---------------------------------------------------------------------------
-- What callers use
---------------------------------------------------------------------------

--- Open a form, one at a time (another one open is closed first). spec = { title (a text, or a function returning
--- it), ground ("leather"), groups = function() return groups end, tab = the key of the group to open on, onClose }.
--- Groups that come back nil or empty close it: what it edited is gone. Returns the frame, or nil.
function Form.Open(spec)
  if not K then                                      -- (Kit.lua not read yet: a full restart of the game)
    if ns.Print then ns.Print(L["Hard Counters was updated while the game was running: quit the game fully and start it again, then the edit form works."]) end
    return nil
  end
  if type(spec) ~= "table" or type(spec.groups) ~= "function" then return nil end
  local ground = "leather"
  for _, g in ipairs(K.GROUNDS) do if g == spec.ground then ground = g end end
  local d = forms[ground] or build(ground)
  if open then
    leave(open)
    if open == d then finish(d) elseif open then Form.Close() end
  end
  d.spec, d.tab, d.at = spec, spec.tab, 1
  d.typing, d.pending, d.drawing = nil, false, false
  open = d
  note(d)
  d:Show()
  draw(d)
  if open ~= d or d.spec ~= spec then return nil end  -- (nothing to edit: closed again)
  d:Raise()
  return d
end

--- Draw the open form again (nothing when none is open): for a change made from outside it. While a field is typed in
--- or a thumb dragged it waits until the hand leaves.
function Form.Refresh()
  local d = open
  if not (d and d.spec and d:IsShown()) then return end
  if busy(d) then
    d.pending = true
    return
  end
  draw(d)
end

function Form.Close()
  local d = open
  if not d then return end
  d:Hide()
  if d.spec then finish(d) end                       -- (hidden with the whole interface: no script ran)
end

--- The open form's frame, or nil.
function Form.Frame() return open end

--- (for tests) What the open tab shows, top to bottom: { { kind, item, y, caption, control, and for a colour swatch,
--- menu, hex }, ... }; and the open tab's key, with the keys of them all.
function Form.Rows() return open and open.rows or {} end
function Form.Tab()
  if not open then return nil end
  local keys = {}
  for i, g in ipairs(open.groups or {}) do keys[i] = keyOf(g, i) end
  return open.tab, keys
end
