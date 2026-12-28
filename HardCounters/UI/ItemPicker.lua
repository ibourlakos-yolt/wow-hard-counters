-- ItemPicker (0.7.4-beta2, HC-119): which item a tile is about. The user, 2026-12-28: "we either have to type their names,
-- so we need something like autocomplete, or drag-drop an item into the given dialog box, which once we try to drag
-- something it disappears; shift-clicking an item should also work, it's something that players are used to when they
-- link items in chat, or quick complete the search bar in auction house."
--
--   ns.ItemPicker.Open({ reading = "hcfarm:items", current = 2589, anchor = frame, onPick = function(arg) end })
--
-- A dialog on the ground of its opener: a slot with the item chosen so far, a field with suggestions under it (looted,
-- in the bags, worn), Track it, Any item for a reading that can do without one, Cancel. A click on a suggestion is the
-- answer; an item dropped here or Shift-clicked anywhere is shown first and waits for Track it or Enter. onPick gets the
-- item's id (nil: any item) once the dialog is hidden, once; a dialog closed any other way answers nothing.
--
-- What it must not do, each learned from the game:
-- - show a menu (UI/Menu.lua). A menu lays a button over the whole screen to catch a click outside, and under it the
--   bags can't be reached: that is how the old list "disappeared" at the first try to drag. Opening closes any menu.
-- - close, or drop its list, when the field loses the cursor: on this client any plain left click takes it away, the
--   press on the bag item and the press on a suggestion too. What counts is that the dialog is shown.
-- - take the cursor back after such a click: while the field has it, the key for the bags types a letter.
-- An item arrives two ways: let go of over a frame while it is dragged (OnReceiveDrag), or clicked onto it after it was
-- picked up with a click (OnMouseUp, OnClick). The slot, the field, the suggestions and the dialog itself take both.
local ADDON, ns = ...

local L, K, W = ns.L, ns.Kit, ns.wow
local format, floor = string.format, math.floor

local Picker = {}
ns.ItemPicker = Picker

local WIDTH = 380
local CHROME_W, CHROME_H = 18, 36                    -- what the dialog's own frame takes of its size
local SLOT, SLOT_Y, BOX_Y, LIST_Y = 40, 10, 58, 86   -- from the top of the page
local ROWS = 8                                       -- suggestions at most
local ICON, NOTE_W, HOW_H = 16, 110, 50
local REDRAW = 0.2                                   -- item data comes in bursts: one redraw for all that come within this

local dialogs = {}                                   -- ground -> its dialog (a frame is never destroyed: one a ground)
local open                                           -- the one on screen
local asked = {}                                     -- item id -> true: its data asked for since the dialog opened
local listening, waiting = false, false              -- to Shift-clicks; for the redraw after item data came

local function BM() return ns.BoardModel end

local function shown()
  if open and open:IsShown() then return open end
  return nil
end

local function trim(s) return ((s or ""):match("^%s*(.-)%s*$")) end

---------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------

-- an item's name, or nil while the game has not loaded it
local function nameOf(id) return (W.itemInfo(id)) end

local function nameText(id) return nameOf(id) or format(L["Item %s"], tostring(id)) end

-- have the game load an item it has no name for yet, once for each time the dialog opens
local function want(id)
  if asked[id] or nameOf(id) then return end
  asked[id] = true
  W.requestItem(id)
end

-- where an item is known from, in a few words
local function noteOf(row)
  if row.count then return format(L["in your bags: %s"], tostring(row.count)) end
  if row.from == "recent" or row.from == "counted" then return L["looted before"] end
  if row.from == "equipped" then return L["you wear it"] end
  return L["item id"]
end

-- the item a typed text names outright, whether or not it is suggested: an id the game knows, a link, a whole name (the
-- suggestions' own first: what is in the bags or worn may never have been looted)
local function named(d, text)
  local low = text:lower()
  for _, c in ipairs(d.candidates) do
    local name = nameOf(c.id)
    if name and name:lower() == low then return c.id end
  end
  local id = BM().ResolveArg(d.rid, text)
  if type(id) ~= "number" then return nil end
  if tonumber(text) and not (text:match("^%d+$") and W.itemKnown(id)) then return nil end
  return id
end

-- the suggestions for what is typed, and whether it is an id the game does not know
local function suggest(d)
  local text = trim(d.text)
  local rows, unknown = {}, false
  for _, c in ipairs(BM().MatchItems(d.candidates, text, nameOf, ROWS)) do
    if c.from == "id" and not W.itemKnown(c.id) then unknown = true
    else rows[#rows + 1] = { id = c.id, name = nameText(c.id), note = noteOf(c) } end
  end
  if #rows == 0 and text ~= "" and not unknown then
    -- none of your items, but the game may know it by the whole name, or a link was put here
    local id = W.itemIdFromLink(text) or W.itemIdByName(text)
    if id then rows[1] = { id = id, name = nameText(id), note = L["item id"] .. " " .. id } end
  end
  for _, row in ipairs(rows) do want(row.id) end
  return rows, unknown
end

-- what stands in the way of the typed text, or nil
local function problem(d)
  local text = trim(d.text)
  if text == "" then return nil end
  if d.unknown and (d.refused or #d.rows == 0) then     -- (a number can be in a name too: "Mark 7")
    return format(L["The game knows no item with the id %s. Check the number, drag the item here, or Shift-click it."], text)
  end
  if #d.rows == 0 then
    return format(L["Nothing you looted, carry or wear has \"%s\" in its name. Type its item id, drag it here, or Shift-click it."], text)
  end
  return nil
end

---------------------------------------------------------------------------
-- The answer
---------------------------------------------------------------------------

-- the dialog is off the screen: what it was asked is over
local function forget(d)
  d.onPick = nil
  d.box:ClearFocus()
  if open == d then open = nil end
end

local function hide(d)
  d:Hide()
  if open == d then forget(d) end                    -- (hidden with the whole interface: no script ran)
end

-- the player's answer (nil: any item). The dialog goes first, so what is called may open another
local function finish(arg)
  local d = shown()
  if not d then return end
  local fn = d.onPick
  hide(d)
  if type(fn) ~= "function" then return end
  local ok, err = pcall(fn, arg)
  if not ok and ns.Error then ns.Error(err) end
end

-- what the cursor carries, if it is an item: it goes back to its bag and is the one chosen. True when there was one
local function drop()
  local id = shown() and W.cursorItem()
  if not id then return false end
  W.clearCursor()
  return Picker.Take(id)
end

---------------------------------------------------------------------------
-- The drawing
---------------------------------------------------------------------------

-- the game's own tooltip for an item, ours under it; ours alone where the game's can't be had
local function itemTip(id, note, hints)
  return { title = nameText(id), anchor = "ANCHOR_RIGHT", custom = function(tt)
    local full = type(tt.SetItemByID) == "function" and pcall(tt.SetItemByID, tt, id)
    K.FillTip(tt, { title = full and note or nameText(id), kind = not full and note or nil, hints = hints })
  end }
end

local function rowTip(self)
  local row = self.item
  if not row then return nil end
  return itemTip(row.id, row.note, { L["Click: pick it."] })
end

local function rowClick(self, button)
  if drop() or button == "RightButton" then return end
  if self.item then finish(self.item.id) end
end

-- the item chosen so far, beside its slot
local function drawChosen(d, x, w)
  local p, id = d.page, d.chosen
  if not id then
    p:Text("prose", x, SLOT_Y + 4, w, L["No item chosen yet"], "LEFT", "faint")
    p:Text("body", x, SLOT_Y + 23, w, L["Drop one on the square, or pick one below."], "LEFT", "faint")
    return
  end
  local _, _, quality = W.itemInfo(id)
  local r, g, b = W.itemQualityColor(quality)
  -- (the game's quality colours are made for a dark ground: white and grey can't be read on paper)
  local c = r and d.kitGround ~= "parchment" and { r, g, b } or "text"
  p:Text("prose", x, SLOT_Y + 4, w, nameText(id), "LEFT", c)
  p:Text("body", x, SLOT_Y + 23, w, d.known[id] or (L["item id"] .. " " .. id), "LEFT", "faint")
end

local function drawRow(d, row, i, y)
  local p, M = d.page, K.M
  local x = M.margin + M.pad
  if i == d.lit then p:Line(M.margin + 1, y, d.w - 2, M.pick, "select") end
  local _, icon = W.itemInfo(row.id)
  p:Icon(x, y + 2, ICON, icon or "Interface\\Icons\\INV_Misc_QuestionMark")
  local tx, right = x + ICON + M.gap, M.margin + d.w - M.pad
  p:Text("body", tx, y + 4, right - NOTE_W - M.gap - tx, row.name)
  p:Text("body", right - NOTE_W, y + 4, NOTE_W, row.note, "RIGHT", "faint")
  local h = p:Hover(M.margin + 1, y, d.w - 2, M.pick, rowTip, rowClick)
  h.item = row
  h:SetScript("OnReceiveDrag", drop)
end

local function draw(d)
  local p, M = d.page, K.M
  local text = trim(d.text)
  d.note = problem(d)
  p:Begin()
  drawChosen(d, M.margin + SLOT + M.pad, d.w - SLOT - M.pad)
  p:Box(M.margin, LIST_Y, d.w, M.cap + ROWS * M.pick + 4, text == "" and L["YOUR ITEMS, THE LAST LOOTED FIRST"] or L["MATCHES"])
  for i, row in ipairs(d.rows) do drawRow(d, row, i, LIST_Y + M.cap + (i - 1) * M.pick) end
  if #d.rows == 0 and text == "" then
    p:Para(M.margin + M.pad, LIST_Y + M.cap + 4, d.w - 2 * M.pad, HOW_H,
      L["Nothing to suggest yet: you have looted nothing since Hard Counters started counting, and your bags are empty."], "faint")
  end
  p:Para(M.margin, d.howY, d.w, HOW_H,
    d.note or L["Or drag an item here, or Shift-click one anywhere: your bags, a chat link, the auction house."],
    d.note and (d.refused and "bad" or "text") or "faint")
  p:Finish()
  d.slot:SetItem(d.chosen)
  d.track:SetUsable(d.chosen ~= nil)
end

-- ask for the suggestions again; the lit one stays lit while it is still there. While something is typed the first
-- match is lit by itself (`auto`), so that Enter takes it, as a search field does; the arrows make the lit one the
-- player's own choice
local function rebuild(d)
  local was = d.lit and d.rows[d.lit]
  d.rows, d.unknown = suggest(d)
  d.lit = nil
  for i, row in ipairs(d.rows) do if was and row.id == was.id then d.lit = i end end
  if not d.lit then
    d.auto = false
    if #d.rows > 0 and trim(d.text) ~= "" then d.lit, d.auto = 1, true end
  end
  draw(d)
end

-- the field holds this now (the game says so a moment after the change, and may say it twice)
local function typed(d, text)
  if d ~= open or text == d.text then return end
  d.text, d.lit, d.auto, d.refused = text, nil, false, false
  rebuild(d)
end

-- put a text in the field and draw what follows from it, without waiting for the game to say it changed
local function write(d, text)
  d.box:SetText(text)
  d.box:GetScript("OnTextChanged")(d.box)
end

---------------------------------------------------------------------------
-- The dialog
---------------------------------------------------------------------------

local function slotTip(self)
  local id = self:GetItem()
  if id then return itemTip(id, L["The item chosen so far."], { L["Click: take it out."] }) end
  return { title = L["The item"], kind = L["Slot"], state = L["Now: empty"], anchor = "ANCHOR_RIGHT",
    text = L["Drag an item from your bags and let it go here, or click here while you carry one. It goes back to its bag."] }
end

local function build(ground)
  local M = K.M
  local name = "HardCountersItemPicker" .. (ground == "leather" and "" or "_" .. ground)
  local howY = LIST_Y + M.cap + ROWS * M.pick + 4 + M.pad
  local d = K.Dialog(name, { width = WIDTH, height = CHROME_H + howY + HOW_H + M.gap + M.control + M.margin, ground = ground, title = "" })
  d:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
  d.w, d.howY = WIDTH - CHROME_W - 2 * M.margin, howY
  d.rows, d.candidates, d.known = {}, {}, {}
  local p = d.page
  d.slot = K.ItemSlot(p, slotTip, { size = SLOT, onDrop = function(id) Picker.Take(id) end, onClick = function()
    d.chosen = nil
    draw(d)
  end })
  p:Place(d.slot, M.margin, SLOT_Y)
  d.box = K.Search(p, L["Type a name or an item id"], function(text) typed(d, text) end, { width = d.w, name = name .. "Box",
    tip = { title = L["Type a name or an item id"],
      text = L["The list shows what you looted, carry or wear that fits. Any other item: its id, or its whole name if the game knows it."],
      hints = { L["Down, Up or Tab: go through the list."], L["Enter: take the lit one. With nothing typed, the item chosen above."],
        L["Escape: close, nothing is picked."] } } })
  d.box:SetMaxLetters(255)                           -- (an item link is longer than a name)
  p:Place(d.box, M.margin, BOX_Y)
  d.box:SetScript("OnEnterPressed", function() Picker.Key("ENTER") end)
  d.box:SetScript("OnEscapePressed", function() Picker.Key("ESCAPE") end)
  d.box:SetScript("OnTabPressed", function() Picker.Key("TAB") end)
  d.box:SetScript("OnArrowPressed", function(_, key) Picker.Key(key) end)
  if d.box.SetAltArrowKeyMode then d.box:SetAltArrowKeyMode(false) end   -- (the arrows are the field's without Alt held)
  for _, f in ipairs({ d.box, d }) do
    f:SetScript("OnReceiveDrag", drop)
    f:SetScript("OnMouseUp", drop)
  end
  d.track = K.Action(p, L["Track it"], function() return { title = L["Track it"], kind = L["Action"],
    text = L["The tile is about the item shown at the top."], warn = not d.chosen and L["Choose an item first."] or nil,
    hints = { L["Enter does the same while the cursor is in the field."] } } end,
    function() Picker.Confirm() end, { width = 90 })
  d.track:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -M.margin, M.margin)
  d.cancel = K.Action(p, L["Cancel"], function() return { title = L["Cancel"], kind = L["Action"],
    text = L["Close this window. Nothing is picked."], hints = { L["Escape does the same."] } } end,
    function() Picker.Close() end, { width = 90 })
  d.cancel:SetPoint("RIGHT", d.track, "LEFT", -M.gap, 0)
  d.any = K.Action(p, "", function(self) return { title = self:GetText(), kind = L["Action"],
    text = L["No single item: the tile is about all of them together."] } end, function() finish(nil) end)
  d.any:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", M.margin, M.margin)
  d:SetScript("OnHide", function(self)
    if self:IsShown() then return end                -- (the whole interface was hidden, Alt+Z: the dialog comes back)
    forget(self)
  end)
  dialogs[ground] = d
  return d
end

---------------------------------------------------------------------------
-- What the game tells us while it is open
---------------------------------------------------------------------------

-- a Shift-click on an item anywhere; when a chat box was open the link is in there, and stays the chat's
local function onLink(id, _, chatTook)
  if chatTook or not shown() then return end
  Picker.Take(id)
  W.hideStackSplit()                                 -- (the bags ask how many to take when no one took the link)
end

local function onData()
  if waiting or not shown() then return end
  waiting = true
  W.after(REDRAW, function()
    waiting = false
    Picker.Refresh()
  end)
end
for _, event in ipairs({ "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED" }) do
  pcall(ns.On, event, onData, "ItemPicker")          -- (a client without the event refuses it: names show at the next opening)
end

---------------------------------------------------------------------------
-- What callers use
---------------------------------------------------------------------------

--- Ask for an item. opts = { reading = the id of a reading that takes one, current = the item it has now, anchor = the
--- frame it was asked from (its ground), onPick = function(arg) }: arg is an item id, or nil for Any item. One at a
--- time: another one open is closed, and answers nothing. Returns the frame, or nil.
function Picker.Open(opts)
  if not K then                                      -- (Kit.lua not read yet: a full restart of the game)
    if ns.Print then
      ns.Print(L["Hard Counters was updated while the game was running: quit the game fully and start it again, then picking an item works."])
    end
    return nil
  end
  local r = type(opts) == "table" and ns.readings[opts.reading]
  if not (r and r.param and r.param.type == "item") then return nil end
  if ns.Menu then ns.Menu.Hide() end
  if not listening then
    listening = true
    W.onItemLink(onLink)
  end
  Picker.Close()
  local ground = K.GroundOf(opts.anchor) or "leather"
  local d = dialogs[ground] or build(ground)
  open, asked = d, {}
  d.rid, d.onPick = opts.reading, opts.onPick
  d.chosen = type(opts.current) == "number" and opts.current or nil
  d.candidates, d.known = BM().ItemCandidates(d.rid), {}
  for _, c in ipairs(d.candidates) do
    d.known[c.id] = noteOf(c)
    want(c.id)
  end
  if d.chosen then want(d.chosen) end
  d:SetDialogTitle(r.pickTitle or format(L["%s: pick an item"], ns.ReadingTitle(r, nil)))
  d.any:SetText(ns.MemberLabel(r, nil))
  d.any:SetShown(r.param.optional and true or false)
  d.text, d.rows, d.lit, d.auto, d.refused = nil, {}, nil, false, false
  d:Show()
  d:Raise()
  write(d, "")
  d.box:SetFocus()                                   -- (once: see the head of this file)
  return d
end

--- Close it; nothing is picked.
function Picker.Close()
  if open then hide(open) end
end

--- The dialog while it is on screen, else nil.
function Picker.Frame() return shown() end

--- Draw it again (nothing when it is closed): names that have loaded since are filled in and matched.
function Picker.Refresh()
  local d = shown()
  if d then rebuild(d) end
end

--- An item dropped here or Shift-clicked anywhere: it is the one chosen, and waits for Track it or Enter. What was typed
--- goes, so that Enter means this item. False while the dialog is closed.
function Picker.Take(id)
  local d = shown()
  if not d or type(id) ~= "number" or id <= 0 or id ~= floor(id) then return false end
  d.chosen, d.lit, d.auto, d.refused = id, nil, false, false
  want(id)
  write(d, "")
  draw(d)
  return true
end

--- Track it: the item chosen is the answer. False when there is none.
function Picker.Confirm()
  local d = shown()
  if not (d and d.chosen) then return false end
  finish(d.chosen)
  return true
end

--- The field's keys: "DOWN", "UP" and "TAB" go through the suggestions; "ENTER" takes the row the player went to, else
--- the item the text names outright, else the first match, else (nothing typed) the one chosen; "ESCAPE" closes.
function Picker.Key(key)
  local d = shown()
  if not d then return end
  typed(d, d.box:GetText() or "")                    -- (the last letter's change may not have been told yet)
  if key == "ESCAPE" then
    Picker.Close()
  elseif key == "DOWN" or key == "TAB" or key == "UP" then
    local n = #d.rows
    if n == 0 then return end
    if key == "UP" then d.lit = (d.lit or 1) - 1 else d.lit = (d.lit or 0) + 1 end
    if d.lit < 1 then d.lit = n elseif d.lit > n then d.lit = 1 end
    d.auto = false
    draw(d)
  elseif key == "ENTER" then
    local row, text = d.lit and d.rows[d.lit], trim(d.text)
    if row and not d.auto then finish(row.id); return end      -- (the row the player went to)
    if text == "" then Picker.Confirm(); return end
    local id = named(d, text) or (row and row.id)                -- what the text names outright, else the first match
    if id then finish(id); return end
    d.refused = true                                 -- (the item chosen is not what was typed: say so, take neither)
    draw(d)
  end
end

--- (for tests) Type into the field, as the player does.
function Picker.Type(text)
  local d = shown()
  if d then write(d, text or "") end
end

--- (for tests) The suggestions on show: { { id, name, note }, ... }; which of them is lit; the item chosen; the line that
--- says what is wrong with the typed text; the parts of the dialog.
function Picker.Rows()
  local d, out = shown(), {}
  for i, row in ipairs(d and d.rows or {}) do out[i] = { id = row.id, name = row.name, note = row.note } end
  return out
end
function Picker.Lit()
  local d = shown()
  return d and d.lit or nil
end
function Picker.Chosen()
  local d = shown()
  return d and d.chosen or nil
end
function Picker.Note()
  local d = shown()
  return d and d.note or nil
end
function Picker.Controls()
  local d = shown()
  if not d then return {} end
  return { slot = d.slot, box = d.box, track = d.track, any = d.any, cancel = d.cancel }
end
