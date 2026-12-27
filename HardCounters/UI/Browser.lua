-- Browser (DESIGN §17.3): one widget for every catalog tab, in the spirit of the Auction House. A category tree on
-- the left; a search box and a Filters menu on top (a casual player needs only the search and the tree); a list
-- with sortable columns and a scroll bar; a detail pane for the selected row; an action bar whose buttons follow
-- the selection. The Explorer, the Stints tab and Diagnostics' probes use it. Plain frames and pooled rows: no list or
-- dropdown templates, which differ between clients.
-- (0.4.0) Columns may change with the tree's node (the Explorer lists boards, tiles, readings and trackers in one
-- tree); a node can be a grey caption that only groups the ones under it; the list and the detail pane share their
-- height through a splitter the player drags (its place is saved per window); a detail item can hold a value on
-- the right and a status pill; an action can be a status pill too, and actions past the bar's room go under More....
--
--   local b = ns.Browser.New(contentFrame, spec)   -- then b:Refresh() whenever the data changed
--   b:ShowText(title, text)                         -- (0.5.0) text to copy, in the detail pane, until Back to details
--
-- spec (every function is called at each refresh; the provider owns its data and its filters):
--   columns    { { key, title, width (nil: the one that takes the rest), align, sort = fn(row) -> value } }, or
--              function(nodeKey) -> such a list (the sort resets when the set changes)
--   nodes()    -> { { key, text, count, indent (or level: 0, 1, 2), grey, head } }: the tree (head: a caption, not
--              clickable); the first clickable one is selected at first. A node's children are the nodes after it
--              with a deeper level. (0.5.0) Drawn like the Auction House's category list: level 0 on the AH's
--              category art with a +/- when it has children.
--   foldKey    -> where folded nodes are saved (settings.windows[foldKey].folded = { [key] = true | false }); nil:
--              nothing folds. foldDefault(key) -> true: folded until the player opens it
--   nodeMenu(node, anchor) -> right-click on a tree node: Menu items (nil: none). Open all / Close all are added
--              when the tree folds
--   rows(nodeKey, search) -> { { key, cells = { [colKey] = text }, grey } }: already filtered by the provider
--   filters()  -> Menu items (keepOpen ones redraw in place), or nil: no Filters button at all
--   filtersActive() -> true when a filter hides something (the button says so)
--   detail(row) -> { title, lines = { text }, items = { { text, value, tip, grey, head,
--                    button = { text, func(btn), tip, disabled }, status = { text, on, func(btn), tip } } } }
--   actions(row) -> { { text, func(btn), disabled, tip, status (a pill: on = true/false/"warn"), more (under More...) } }
--     (0.7.4) a `more` action may give `items(btn)` in place of text and func: menu items of its own, as they are
--   header     { { text, func(btn), width, tip } }: buttons at the top right (e.g. New board...)
--   footer()   -> text at the bottom left
--   empty(nodeKey, search) -> the list's text when no row matches; noSelection: the detail pane's text then
--   hover(row, on)  -> the pointer entered (on) or left a row (the Explorer shows that board, HC-68)
--   rowMenu(row, anchor) -> right-click on a row; without it the row's actions as a menu
--   splitKey   -> where the splitter's place is saved (settings.windows[splitKey].detailH); nil: not saved
--   noTree     -> true: no tree; the list takes the whole width (0.5.0: the Timeline tab finds with filters instead)
--   filterBar  -> { { key, label, width, choices = fn() -> Menu items, text = fn() -> the value shown,
--                 active = fn() -> true when it filters } }: dropdowns in rows under the search (0.5.0, H2)
--   filterClear -> fn(): the Clear button beside them (resets every field and the search)
--   theme      -> "swordcoast": the Sword Coast look, on leather (2026-12-18, the proposal's step 9), drawn with
--                 the kit (UI/Kit.lua). Left out, or "blizzard": the look of 0.4 to 0.6, which Diagnostics keeps
--                 and which this file does not change by a pixel. In the Sword Coast theme a control says what it
--                 is by its shape, so an action, a header button and a detail item's button may also carry
--                 `menu` (it opens a list: a field with a caret), `link` (it goes to another tab: underlined) or
--                 `danger` (Delete: a plate in the bad colour); a `status` is a toggle, and one with no func
--                 only tells (no outline). Rows of the list are 20 high there, heads are in capitals.
--   rowTip(row) -> (Sword Coast) a tooltip spec for a row of the list (the kit's grammar); a node's `tip` is the
--                 text of the tree node's tooltip
--   (Sword Coast, 2026-12-18, the Timeline) The filter bar is not a bar there: its fields are one Filters menu
--                 beside the search (a field a line, its choices as a submenu, Clear every filter last), and each
--                 field that narrows the list shows under the top row as a ticked chip; unticking it calls the
--                 field's `clear()` (it sets the field back; the browser draws again). A field may carry `tip`.
--                 A header button may carry `group` (a caption drawn over the buttons that share it, in capitals:
--                 "KEEP A SPAN"), `space` (more room to the button at its right) and `usable()` (false: faint, no
--                 click: Keep... before anything is picked).
local ADDON, ns = ...

local L, Wd, K = ns.L, ns.Widgets, ns.Kit
local floor, max, min = math.floor, math.max, math.min

local Browser = {}
ns.Browser = Browser
local byParent = setmetatable({}, { __mode = "k" })     -- content frame -> its browser (Ctrl+K finds the search box)

--- The browser drawn in this content frame, or nil.
function Browser.For(frame) return frame and byParent[frame] or nil end

--- (0.5.0, A3) Is Ctrl+K on? (Options, Windows; on by default.)
function Browser.SearchKeyOn() return not (ns.settings and ns.settings.searchKey == false) end

local TOP_H, TREE_W, ROW_H, HEAD_H, BAR_H, SB_W, GAP = 30, 170, 18, 18, 26, 12, 6
local NODE_H = 20                     -- (0.5.0) a tree row, like the AH's category buttons
local FILTER_BG = "Interface\\AuctionFrame\\UI-AuctionFrame-FilterBg"
local PLUS, MINUS = "Interface\\Buttons\\UI-PlusButton-Up", "Interface\\Buttons\\UI-MinusButton-Up"
local TITLE_HL = "Interface\\QuestFrame\\UI-QuestTitleHighlight"
local DETAIL_H, DETAIL_MIN, LIST_MIN_ROWS, SPLIT_H = 200, 90, 4, 6
local ITEM_H, LINE_H = 20, 13
local GREY, WHITE, GOLD, CAPTION = { 0.5, 0.5, 0.5 }, { 1, 1, 1 }, { 1, 0.82, 0 }, { 0.62, 0.62, 0.66 }
local MORE_W = 74
-- the Sword Coast theme: its ground. A row of the list is the kit's row to click (20, where the Blizzard theme has
-- 18); a detail item stays 20 high, so the pane holds as many as before, and a control in one is 18 high.
local GROUND = "leather"
local SWORD_ITEM_H, SWORD_ITEM_CTL_H = 20, 18
local CAP_ROOM, CHIP_H = 12, 20       -- a caption over a header button; a filter's chip
local SWORD_TREE_W = 196              -- (the first look: 170 cut "Ready-made boards" short at the window's scale)

local function num(v, default) return type(v) == "number" and v or default end

local function color(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end

--- A tooltip: a string, or a function returning one, or a RichTip spec table.
local function tip(frame, text)
  if not text then
    frame:SetScript("OnEnter", nil)
    frame:SetScript("OnLeave", nil)
    return
  end
  frame:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    local t = type(text) == "function" and text() or text
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if type(t) == "table" then
      GameTooltip:SetText(t.title or "", 1, 1, 1, 1, true)
      if t.state then GameTooltip:AddLine(t.state, t.on and 0.4 or 0.6, t.on and 1 or 0.6, t.on and 0.4 or 0.6, true) end
      if t.text then GameTooltip:AddLine(t.text, 0.85, 0.85, 0.85, true) end
      if t.click then GameTooltip:AddLine(t.click, 0.5, 0.5, 0.5, true) end
    else
      GameTooltip:SetText(t or "", 1, 1, 1, 1, true)
    end
    GameTooltip:Show()
  end)
  frame:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end
Browser.Tip = tip

local function panel(parent, alpha)
  local f = CreateFrame("Frame", nil, parent)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, alpha or 0.25)
  return f
end

---------------------------------------------------------------------------
-- The Sword Coast theme's parts (spec.theme = "swordcoast"): what the Blizzard theme takes from UI/Widgets.lua,
-- taken from the kit instead. Every tooltip goes through one function, in the kit's grammar.
---------------------------------------------------------------------------

-- A frame's tooltip, asked at each hover: frame.hcTip is what a provider gave (a string, a function returning a
-- string or a table, or a table { title, state, on, text, click }: the kit reads the same fields). A control with
-- none still says its name.
local function ctlTip(self)
  local t = self.hcTip
  if type(t) == "function" then t = t(self) end
  local label = self.kitLabel
  if type(label) ~= "string" or label == "" then label = nil end
  if type(t) == "string" then
    if t == "" then t = nil
    elseif label and label ~= t then t = { title = label, text = t }
    else t = { title = t } end
  end
  if type(t) ~= "table" then
    if not label then return nil end
    t = { title = label }
  end
  if t.anchor == nil and self.hcTipAnchor then t.anchor = self.hcTipAnchor end
  return t
end

--- A panel: a fill in a role's colour with a one-pixel edge.
local function swordPanel(parent, role)
  local f = CreateFrame("Frame", nil, parent)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(K.Color(role, GROUND))
  local r, g, b = K.Color("rule", GROUND)
  f.edges = K.Edges(f, f, "BORDER")
  K.PaintEdges(f.edges, r, g, b, 0.7)
  return f
end

local function swordText(parent, style, role)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  K.Face(fs, style, GROUND)
  if role then fs:SetTextColor(K.Color(role, GROUND)) end
  fs:SetWordWrap(false)
  return fs
end

--- What kind of control something a provider described is, by what it does.
local function kindOf(a)
  if a.danger then return "danger" end
  if a.link then return "link" end
  if a.menu or a.sub then return "menu" end
  return "action"
end

--- A control of a kind: "action" (a plate), "danger" (a plate in the bad colour), "menu" (a field with a caret),
--- "link" (underlined), "toggle" (a state the player switches) or "state" (one that only tells). Its tooltip is
--- its hcTip (ctlTip); its label, click and usability are set at each draw.
local function newCtl(parent, kind, width)
  if kind == "toggle" then return K.Toggle(parent, ctlTip, nil, { ground = GROUND, fit = true, inside = "field" }) end
  if kind == "state" then return K.Toggle(parent, ctlTip, nil, { ground = GROUND, fit = true, readOnly = true, inside = "field" }) end
  if kind == "menu" then return K.MenuButton(parent, "", ctlTip, nil, { ground = GROUND, fit = not width, width = width }) end
  if kind == "link" then return K.Link(parent, "", ctlTip, nil, { ground = GROUND }) end
  return K.Action(parent, "", ctlTip, nil, { ground = GROUND, danger = kind == "danger", width = width })
end

local B = {}
B.__index = B

--- A tooltip on any frame of this browser: the theme's own way. `anchor`: where the kit opens it (rows: beside).
function B:Tip(frame, text, anchor)
  if not self.sword then return tip(frame, text) end
  frame.hcTip, frame.hcTipAnchor = text, anchor
  if frame.kitTip ~= ctlTip then K.Tip(frame, ctlTip) end
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------

function Browser.New(parent, spec)
  local sword = spec.theme == "swordcoast" and K ~= nil
  local b = setmetatable({ parent = parent, spec = spec, sword = sword, node = nil, search = "", sortKey = nil,
    sortDesc = false, selected = nil, listOff = 0, treeOff = 0, detailOff = 0, rowsData = {}, nodesData = {}, cols = {} }, B)
  local saved = spec.splitKey and Wd.Conf(spec.splitKey).detailH
  b.detailH = num(saved, DETAIL_H)
  b.rowH = sword and K.M.pick or ROW_H
  b.itemH = sword and SWORD_ITEM_H or ITEM_H
  b.treeW = sword and SWORD_TREE_W or TREE_W
  if sword then
    K.Ground(parent, GROUND)
    b.C = { grey = { K.Color("faint", GROUND) }, white = { K.Color("text", GROUND) }, gold = { K.Color("heading", GROUND) },
      caption = { K.Color("faint", GROUND) }, warn = { K.Color("caution", GROUND) } }
    b.ctlPool, b.ctlUsed = {}, {}
  else
    b.C = { grey = GREY, white = WHITE, gold = GOLD, caption = CAPTION, warn = WHITE }
  end

  -- (Sword Coast) a header button with a caption over it lowers the whole top row by the caption's height
  local capRoom = 0
  if sword then
    for _, h in ipairs(spec.header or {}) do if h.group then capRoom = CAP_ROOM end end
  end
  b.topBase = TOP_H + capRoom
  b.barMenu = sword and spec.filterBar ~= nil            -- (the bar's fields as one Filters menu, and chips)

  -- top: search, Filters, the provider's header buttons
  local hint = Browser.SearchKeyOn() and L["Search (Ctrl+K)"] or L["Search"]
  local s
  if sword then
    s = K.Search(parent, hint, function(text)
      b.search = (text or ""):lower()
      b.listOff = 0
      b:Refresh()
    end, { width = SWORD_TREE_W - 4, ground = GROUND, tip = { title = L["Search"], text = L["Type to narrow the list to what matches."],
      hints = Browser.SearchKeyOn() and { L["Ctrl+K: put the cursor here."] } or nil } })
    s:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, -4 - capRoom)
  else
    -- (0.6.0-alpha2) our own box (Widgets.SearchBox), as on the Boards tab: no input template to mis-stretch
    s = Wd.SearchBox(parent, 6, -5, TREE_W - 4, hint)
    s:SetScript("OnTextChanged", function(self)
      local text = (self:GetText() or "")
      self.hint:SetShown(text == "")
      b.search = text:lower()
      b.listOff = 0
      b:Refresh()
    end)
  end
  b.searchBox = s
  byParent[parent] = b

  if spec.filters or b.barMenu then
    local function open(self)
      if b.barMenu then ns.Menu.Show(self, b:FilterMenu()) else ns.Menu.Show(self, function() return spec.filters() end) end
    end
    if sword then
      b.filterBtn = K.MenuButton(parent, L["Filters"], { title = L["Filters"], kind = L["Menu"],
        text = L["Narrow the list: what to show, what to leave out."],
        click = L["Click: the filter menu (a * on the button: something is hidden)."] }, open, { width = 84, ground = GROUND })
    else
      b.filterBtn = Wd.Button(parent, L["Filters"], 80, open)
      tip(b.filterBtn, function() return { title = L["Filters"], text = L["Narrow the list: what to show, what to leave out."],
        click = L["Click: the filter menu (a * on the button: something is hidden)."] } end)
    end
    b.filterBtn:SetPoint("LEFT", s, "RIGHT", 8, 0)
  end
  local prev
  b.headerBtns = {}
  for _, h in ipairs(spec.header or {}) do
    local hb
    if sword then
      hb = newCtl(parent, kindOf(h), h.width)
      hb:SetText(h.text)
      hb:SetScript("OnClick", function(self) h.func(self) end)
      hb.hcTip = h.tip
      if prev then hb:SetPoint("RIGHT", prev, "LEFT", -4 - (h.space or 0), 0)
      else hb:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -8, -4 - capRoom) end
    else
      hb = Wd.Button(parent, h.text, h.width or 100, function(self) h.func(self) end)
      if prev then hb:SetPoint("RIGHT", prev, "LEFT", -4, 0) else hb:SetPoint("TOPRIGHT", -8, -5) end
      tip(hb, h.tip)
    end
    b.headerBtns[#b.headerBtns + 1] = hb
    prev = hb
  end

  -- (Sword Coast) a caption over each group of header buttons: the leftmost of a group is its last (they are
  -- placed right to left)
  if sword then
    b.headerCaps = {}
    local header = spec.header or {}
    local i = 1
    while i <= #header do
      local g = header[i].group
      local j = i
      if g then
        while header[j + 1] and header[j + 1].group == g do j = j + 1 end
        local cap = swordText(parent, "cap", "faint")
        cap:SetPoint("BOTTOMLEFT", b.headerBtns[j], "TOPLEFT", 1, 2)
        cap:SetText(g)
        b.headerCaps[#b.headerCaps + 1] = cap
      end
      i = j + 1
    end
  end

  -- (0.5.0, H2) the filter bar: labelled dropdowns in rows of up to four under the search row
  b.topH = b.topBase
  if b.barMenu then
    b.chips = {}                                   -- (drawn by SyncFilters at each refresh)
  elseif spec.filterBar then
    b.filterFields = {}
    local x, row = 12, 0
    local roomW = 760
    for _, fdef in ipairs(spec.filterBar) do
      local w = fdef.width or 130
      local lw = 48
      if x + lw + w > roomW then x, row = 12, row + 1 end
      local y = -(TOP_H + row * 24)
      local lbl = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
      lbl:SetPoint("TOPLEFT", x, y - 5)
      lbl:SetWidth(lw - 4)
      lbl:SetJustifyH("RIGHT")
      lbl:SetText(fdef.label or "")
      local dd = Wd.Dropdown(parent, w, function(self) ns.Menu.Show(self, fdef.choices()) end)
      dd:SetPoint("TOPLEFT", x + lw, y)
      dd.def, dd.label = fdef, lbl
      b.filterFields[#b.filterFields + 1] = dd
      x = x + lw + w + 8
    end
    if spec.filterClear then
      local y = -(TOP_H + row * 24)
      if x + 70 > roomW then row = row + 1; x = 12; y = -(TOP_H + row * 24) end
      b.clearBtn = Wd.Button(parent, L["Clear"], 64, function() spec.filterClear(); b:SetSearch("") end)
      b.clearBtn:SetHeight(22)
      b.clearBtn:SetPoint("TOPLEFT", x, y)
      tip(b.clearBtn, function() return { title = L["Clear"], text = L["Every field back to all, and the search emptied."] } end)
    end
    b.topH = TOP_H + (row + 1) * 24 + 2
  end

  -- the tree
  local tree = sword and swordPanel(parent, "field") or panel(parent, 0.3)
  tree:SetPoint("TOPLEFT", 4, -b.topH)
  if spec.noTree then tree:Hide() end
  tree:SetPoint("BOTTOMLEFT", 4, BAR_H + GAP)
  tree:SetWidth(b.treeW)
  tree.rows = {}
  tree:EnableMouseWheel(true)
  tree:SetScript("OnMouseWheel", function(_, delta) b.treeOff = b.treeOff - delta; b:DrawTree() end)
  b.tree = tree

  -- the list: column headers, pooled rows, a scroll bar
  local list = sword and swordPanel(parent, "trough") or panel(parent, 0.15)
  list.rows, list.heads = {}, {}
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(_, delta) b:ScrollList(b.listOff - delta * 3) end)
  if sword then
    list.bar = K.Scroll(list, function(off) b:ScrollList(off, true) end, { ground = GROUND })
    list.bar:SetPoint("TOPRIGHT", list, "TOPRIGHT", -1, -HEAD_H)
    list.bar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -1, 1)
    list.empty = swordText(list, "body", "faint")
  else
    list.bar = Wd.VScroll(list, function(off) b:ScrollList(off, true) end)
    list.bar:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, -HEAD_H)
    list.bar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 0, 0)
    list.empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  end
  list.empty:SetPoint("TOP", 0, -HEAD_H - 20)
  b.list = list

  -- the detail pane
  local d = sword and swordPanel(parent, "field") or panel(parent, 0.3)
  if sword then
    d.title = swordText(d, "head", "heading")
    d.text = swordText(d, "body")
    d.text:SetWordWrap(true)
  else
    d.title = d:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    d.text = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  end
  d.title:SetPoint("TOPLEFT", 8, -6)
  d.title:SetPoint("TOPRIGHT", -8, -6)
  d.title:SetJustifyH("LEFT")
  d.text:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -4)
  d.text:SetPoint("TOPRIGHT", d.title, "BOTTOMRIGHT", 0, -4)
  d.text:SetJustifyH("LEFT")
  d.text:SetJustifyV("TOP")
  d.text:SetSpacing(sword and 2 or 1)
  d.items = {}
  d:EnableMouseWheel(true)
  d:SetScript("OnMouseWheel", function(_, delta) b.detailOff = b.detailOff - delta; b:DrawDetail() end)
  b.detail = d

  -- the splitter between them (0.4.0, the user: the detail pane "takes a bit too small vertical space while the
  -- catalog pane above it takes a bit too much"): drag it; double-click puts it back
  local sp = CreateFrame("Button", nil, parent)
  sp:SetHeight(SPLIT_H)
  local grip = sp:CreateTexture(nil, "ARTWORK")
  grip:SetPoint("CENTER")
  grip:SetSize(40, 2)
  local hl = sp:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  if sword then
    grip:SetColorTexture(K.Color("rule", GROUND))
    hl:SetColorTexture(K.Color("select", GROUND))
  else
    grip:SetColorTexture(0.6, 0.6, 0.6, 0.6)
    hl:SetColorTexture(1, 0.82, 0, 0.18)
  end
  sp:RegisterForClicks("LeftButtonUp")
  sp:SetScript("OnMouseDown", function(self)
    local _, y = GetCursorPosition()
    self.dragY, self.dragH = (y or 0) / max(self:GetEffectiveScale(), 0.01), b.detailH
    self:SetScript("OnUpdate", function()
      local _, cy = GetCursorPosition()
      cy = (cy or 0) / max(self:GetEffectiveScale(), 0.01)
      b:SetDetailHeight(self.dragH + (cy - self.dragY), true)
    end)
  end)
  sp:SetScript("OnMouseUp", function(self)
    self:SetScript("OnUpdate", nil)
    b:SetDetailHeight(b.detailH)                -- saved
  end)
  sp:SetScript("OnDoubleClick", function() b:SetDetailHeight(DETAIL_H) end)
  if sword then
    b:Tip(sp, { title = L["Splitter"], text = L["Drag up or down: more room for the list or for the details below."],
      hints = { L["Drag: move it."], L["Double-click: back to the usual split."] } })
  else
    tip(sp, function() return { title = L["Splitter"], text = L["Drag up or down: more room for the list or for the details below."],
      click = L["Double-click: back to the usual split."] } end)
  end
  b.splitter = sp

  -- the action bar
  if sword then
    b.footer = swordText(parent, "body", "faint")
  else
    b.footer = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.footer:SetWordWrap(false)
  end
  b.footer:SetPoint("BOTTOMLEFT", 10, 10)
  b.footer:SetJustifyH("LEFT")
  b.actionBtns, b.actionPills = {}, {}

  b:Layout()
  parent:HookScript("OnSizeChanged", function() b:Layout(); b:Refresh() end)
  return b
end

---------------------------------------------------------------------------
-- Geometry (the content frame is sized by the window host; the fake client gives anchored frames no size)
---------------------------------------------------------------------------

--- The detail pane's height within its bounds: at least DETAIL_MIN, and the list keeps LIST_MIN_ROWS rows.
function B:ClampDetail(h)
  local total = num(self.parent:GetHeight(), 400) - self.topH - (BAR_H + GAP) - GAP - SPLIT_H
  local most = max(DETAIL_MIN, total - HEAD_H - LIST_MIN_ROWS * self.rowH)
  return floor(min(max(h, DETAIL_MIN), most) + 0.5)
end

function B:SetDetailHeight(h, dragging)
  self.detailH = self:ClampDetail(h)
  if not dragging and self.spec.splitKey then
    Wd.Conf(self.spec.splitKey).detailH = self.detailH ~= DETAIL_H and self.detailH or nil
  end
  self:Layout()
  self:Draw()
end

--- (Sword Coast) The bar's fields as the Filters menu: a field a line with its value, its choices as a submenu.
function B:FilterMenu()
  local spec = self.spec
  local items = { { text = L["Filters"], title = true } }
  local any = self.search ~= ""
  for _, fdef in ipairs(spec.filterBar) do
    if fdef.active and fdef.active() then any = true end
    items[#items + 1] = { text = (fdef.label or "") .. ": " .. (fdef.text and fdef.text() or ""), sub = fdef.choices(), tip = fdef.tip }
  end
  if spec.filterClear then
    items[#items + 1] = { text = L["Clear every filter"], disabled = not any,
      tip = L["Every field back to all, and the search emptied."],
      func = function() spec.filterClear(); self:SetSearch(""); self:Refresh() end }
  end
  return items
end

--- (Sword Coast) The fields that narrow the list now, as ticked chips under the top row (unticking one drops it);
--- the Filters button counts them; the tree and the list start under the chips when there are any. And the header
--- buttons that can't be used now go faint.
function B:SyncFilters()
  if self.sword then
    for i, h in ipairs(self.spec.header or {}) do
      local hb = self.headerBtns[i]
      if h.usable and hb and hb.SetUsable then hb:SetUsable(h.usable() and true or false) end
    end
  end
  if not self.barMenu then return end
  local n, prev = 0, nil
  for _, fdef in ipairs(self.spec.filterBar) do
    if fdef.active and fdef.active() then
      n = n + 1
      local c = self.chips[n]
      if not c then
        c = K.Toggle(self.parent, ctlTip, nil, { ground = GROUND, fit = true })
        c:SetHeight(CHIP_H)
        self.chips[n] = c
      end
      c:SetState((fdef.label or "") .. ": " .. (fdef.text and fdef.text() or ""), true)
      c.hcTip = { title = fdef.label, kind = L["Filter"], state = L["Now: narrowing the list"], on = true, text = fdef.tip,
        click = L["Click: drop this filter."] }
      c:SetScript("OnClick", function()
        if fdef.clear then fdef.clear() end
        self:Refresh()
      end)
      c:ClearAllPoints()
      if prev then c:SetPoint("LEFT", prev, "RIGHT", 4, 0) else c:SetPoint("TOPLEFT", self.parent, "TOPLEFT", 6, -self.topBase) end
      c:Show()
      prev = c
    end
  end
  for i = n + 1, #self.chips do self.chips[i]:Hide() end
  self.filterCount = n
  self.filterBtn:SetText(n > 0 and (L["Filters"] .. " (" .. n .. ")") or L["Filters"])
  self.topH = self.topBase + (n > 0 and (CHIP_H + 4) or 0)
end

function B:Layout()
  local list, d, sp = self.list, self.detail, self.splitter
  if self.barMenu then                           -- (the top grows by a row of chips while a filter is on)
    local tree = self.tree
    tree:ClearAllPoints()
    tree:SetPoint("TOPLEFT", self.parent, "TOPLEFT", 4, -self.topH)
    tree:SetPoint("BOTTOMLEFT", self.parent, "BOTTOMLEFT", 4, BAR_H + GAP)
  end
  local dh = self:ClampDetail(self.detailH)
  list:ClearAllPoints()
  if self.spec.noTree then list:SetPoint("TOPLEFT", self.parent, "TOPLEFT", 4, -self.topH)
  else list:SetPoint("TOPLEFT", self.tree, "TOPRIGHT", GAP, 0) end
  list:SetPoint("BOTTOMRIGHT", self.parent, "BOTTOMRIGHT", -4, BAR_H + GAP + dh + SPLIT_H)
  sp:ClearAllPoints()
  sp:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 0, 0)
  sp:SetPoint("TOPRIGHT", list, "BOTTOMRIGHT", 0, 0)
  d:ClearAllPoints()
  d:SetPoint("TOPLEFT", sp, "BOTTOMLEFT", 0, 0)
  d:SetPoint("BOTTOMRIGHT", self.parent, "BOTTOMRIGHT", -4, BAR_H + GAP)
  self.layoutDH = dh
end

function B:ListWidth()
  local w = num(self.parent:GetWidth(), 600)
  if self.spec.noTree then return max(w - 8, 100) end
  return max(w - 4 - self.treeW - GAP - 4, 100)
end

function B:VisibleRows()
  local h = num(self.parent:GetHeight(), 400)
  local listH = h - self.topH - (BAR_H + GAP + (self.layoutDH or self.detailH) + SPLIT_H)
  return max(1, floor((listH - HEAD_H) / self.rowH))
end

function B:TreeRows()
  local h = num(self.parent:GetHeight(), 400)
  return max(1, floor((h - self.topH - BAR_H - GAP - 8) / NODE_H))
end

local function level(node) return node.level or node.indent or 0 end

--- Is this node folded? (Only in a tree that folds; a node the player never touched takes foldDefault.)
function B:IsFolded(key)
  if not self.spec.foldKey then return false end
  local f = Wd.Conf(self.spec.foldKey).folded
  local v
  if type(f) == "table" then v = f[key] end           -- (false: opened by the player; nil: never touched)
  if v == nil then return self.spec.foldDefault and self.spec.foldDefault(key) and true or false end
  return v
end

--- Fold or unfold a node (saved).
function B:Fold(key, on)
  if not self.spec.foldKey then return end
  local c = Wd.Conf(self.spec.foldKey)
  c.folded = type(c.folded) == "table" and c.folded or {}
  c.folded[key] = on and true or false
  self:Refresh()
end

--- Every node with children, folded or opened at once (right-click: Open all, Close all).
function B:FoldAll(on)
  if not self.spec.foldKey then return end
  local c = Wd.Conf(self.spec.foldKey)
  c.folded = type(c.folded) == "table" and c.folded or {}
  for key in pairs(self.hasKids or {}) do c.folded[key] = on and true or false end
  self:Refresh()
end

--- The tree as drawn: nodes whose ancestors are all open. Notes which nodes have children and each one's parent.
function B:BuildTree()
  local nodes = self.nodesData
  local kids, parent, out, stack = {}, {}, {}, {}
  for i, node in ipairs(nodes) do
    local lv = level(node)
    while #stack > 0 and level(stack[#stack]) >= lv do stack[#stack] = nil end
    local p = stack[#stack]
    if p then parent[node.key] = p.key; kids[p.key] = true end
    stack[#stack + 1] = node
    local _ = i
  end
  self.hasKids, self.parentOf = kids, parent
  for _, node in ipairs(nodes) do
    local hidden, p = false, parent[node.key]
    while p do
      if self:IsFolded(p) then hidden = true; break end
      p = parent[p]
    end
    if not hidden then out[#out + 1] = node end
  end
  self.treeData = out
end

--- Open a node selected from code (the Explorer opened on Trackers) and every ancestor of it.
function B:OpenTo(key)
  if not self.spec.foldKey or not self.parentOf then return end
  local c = Wd.Conf(self.spec.foldKey)
  local p = key
  while p do
    if self:IsFolded(p) then
      c.folded = type(c.folded) == "table" and c.folded or {}
      c.folded[p] = false
    end
    p = self.parentOf[p]
  end
end

function B:DetailRows(textH)
  return max(1, floor(((self.layoutDH or self.detailH) - 28 - textH) / self.itemH))
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

--- Right-click on a tree node: the provider's items, then Open all / Close all in a tree that folds.
function B:NodeMenu(node, anchor)
  local items = {}
  if self.spec.nodeMenu then
    for _, it in ipairs(self.spec.nodeMenu(node, anchor) or {}) do items[#items + 1] = it end
  end
  if self.spec.foldKey and next(self.hasKids or {}) then
    items[#items + 1] = { text = L["Open all"], func = function() self:FoldAll(false) end }
    items[#items + 1] = { text = L["Close all"], func = function() self:FoldAll(true) end }
  end
  if #items > 0 then ns.Menu.Show(anchor, items) end
end

-- A tree row in the Blizzard theme: the Auction House's category art, the quest log's highlight.
local function blizzardTreeRow(self, tree, i)
  local r = CreateFrame("Button", nil, tree)
  r:SetHeight(NODE_H)
  r:SetPoint("TOPLEFT", 2, -4 - (i - 1) * NODE_H)
  r:SetPoint("TOPRIGHT", -2, -4 - (i - 1) * NODE_H)
  r.flat = r:CreateTexture(nil, "BACKGROUND", nil, 0)
  r.flat:SetAllPoints()
  r.flat:SetColorTexture(0.20, 0.16, 0.05, 0.6)
  r.art = r:CreateTexture(nil, "BACKGROUND", nil, 1)
  r.art:SetAllPoints()
  r.art:SetTexture(FILTER_BG)
  r.art:SetTexCoord(0, 0.53125, 0, 0.625)
  r.sel = r:CreateTexture(nil, "ARTWORK")
  r.sel:SetAllPoints()
  r.sel:SetTexture(TITLE_HL)
  if r.sel.SetBlendMode then r.sel:SetBlendMode("ADD") end
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints()
  r.hl:SetTexture(TITLE_HL)
  if r.hl.SetBlendMode then r.hl:SetBlendMode("ADD") end
  r.hl:SetAlpha(0.5)
  r.toggle = CreateFrame("Button", nil, r)
  r.toggle:SetSize(14, 14)
  r.toggle:SetPoint("LEFT", 3, 0)
  r.toggle:SetScript("OnClick", function(btn)
    local key = btn:GetParent().key
    if key then self:Fold(key, not self:IsFolded(key)) end
  end)
  r.count = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  r.count:SetPoint("RIGHT", -6, 0)
  r.count:SetJustifyH("RIGHT")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 6, 0)
  r.text:SetPoint("RIGHT", r.count, "LEFT", -4, 0)
  r.text:SetJustifyH("LEFT")
  r.text:SetWordWrap(false)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r:EnableMouseWheel(true)
  r:SetScript("OnMouseWheel", function(_, delta) self.treeOff = self.treeOff - delta; self:DrawTree() end)
  tree.rows[i] = r
  return r
end

-- A tree row in the Sword Coast theme: a kind (level 0) sits on a darker strip, the selected one keeps the
-- selection's wash, and the fold mark is drawn: a + while closed, a - while open (two hairlines).
local function swordTreeRow(self, tree, i)
  local r = CreateFrame("Button", nil, tree)
  r:SetHeight(NODE_H)
  r:SetPoint("TOPLEFT", 2, -4 - (i - 1) * NODE_H)
  r:SetPoint("TOPRIGHT", -2, -4 - (i - 1) * NODE_H)
  r.strip = r:CreateTexture(nil, "BACKGROUND")
  r.strip:SetAllPoints()
  r.strip:SetColorTexture(K.Color("trough", GROUND))
  r.sel = r:CreateTexture(nil, "ARTWORK")
  r.sel:SetAllPoints()
  r.sel:SetColorTexture(K.Color("select", GROUND))
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints()
  r.hl:SetColorTexture(K.Color("hover", GROUND))
  local t = CreateFrame("Button", nil, r)
  t:SetSize(14, 14)
  t:SetPoint("LEFT", 3, 0)
  t.h = t:CreateTexture(nil, "ARTWORK")
  t.h:SetPoint("CENTER")
  t.h:SetWidth(7)
  K.Hairline(t.h)
  t.v = t:CreateTexture(nil, "ARTWORK")
  t.v:SetPoint("CENTER")
  t.v:SetHeight(7)
  K.Hairline(t.v, false)
  t.h:SetColorTexture(K.Color("text", GROUND))
  t.v:SetColorTexture(K.Color("text", GROUND))
  t:SetScript("OnClick", function(btn)
    local key = btn:GetParent().key
    if key then self:Fold(key, not self:IsFolded(key)) end
  end)
  K.Tip(t, function(btn)
    local key = btn:GetParent().key
    local folded = key and self:IsFolded(key)
    return { title = folded and L["Open"] or L["Fold"], text = folded and L["Show what is under this kind."] or L["Hide what is under this kind."],
      click = L["Click: only that. A click on the name also selects it."], anchor = "ANCHOR_RIGHT" }
  end)
  r.toggle = t
  r.count = swordText(r, "body", "faint")
  r.count:SetPoint("RIGHT", -6, 0)
  r.count:SetJustifyH("RIGHT")
  r.text = swordText(r, "body")
  r.text:SetPoint("LEFT", 6, 0)
  r.text:SetPoint("RIGHT", r.count, "LEFT", -4, 0)
  r.text:SetJustifyH("LEFT")
  r.style = "body"
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r:EnableMouseWheel(true)
  r:SetScript("OnMouseWheel", function(_, delta) self.treeOff = self.treeOff - delta; self:DrawTree() end)
  -- (a node said nothing of itself before the kit: its tip, and what a click does)
  K.Tip(r, function(btn)
    local node = btn.node
    if not node or node.head then return nil end
    local hints = { L["Click: list these."] }
    if btn.kids then hints[#hints + 1] = L["The + beside it opens it, the - folds it."] end
    if self.spec.foldKey or self.spec.nodeMenu then hints[#hints + 1] = L["Right-click: its menu."] end
    return { title = node.text, text = node.tip, hints = hints, anchor = "ANCHOR_RIGHT" }
  end)
  tree.rows[i] = r
  return r
end

--- (0.5.0, the user: "the categories should be collapsible; reminiscent of the AH look and feel") the Classic
--- Auction House's category list: level 0 on its category art (a flat amber strip if the art is missing) in gold
--- with a +/- when it has children, level 1 indented on the same art fainter, level 2 indented plain. The selected
--- node takes the quest log's title highlight, as the AH does. A click selects (and opens) a node; a click on the
--- +/- only folds or unfolds it. (The Sword Coast theme: the same tree in the kit's colours, swordTreeRow.)
function B:DrawTree()
  local tree, nodes = self.tree, self.treeData or self.nodesData
  local sword, C = self.sword, self.C
  local n = self:TreeRows()
  self.treeOff = max(0, min(self.treeOff, #nodes - n))
  for i = 1, n do
    local node = nodes[self.treeOff + i]
    local r = tree.rows[i] or (sword and swordTreeRow(self, tree, i) or blizzardTreeRow(self, tree, i))
    if node then
      local on = node.key == self.node
      local lv = level(node)
      local kids = self.spec.foldKey and self.hasKids and self.hasKids[node.key]
      local x = 6 + 12 * lv + ((kids or (lv == 0 and self.spec.foldKey)) and 16 or 0)
      r.text:SetPoint("LEFT", x, 0)
      r.toggle:SetShown(kids and true or false)
      if kids then
        if sword then r.toggle.v:SetShown(self:IsFolded(node.key))
        else r.toggle:SetNormalTexture(self:IsFolded(node.key) and PLUS or MINUS) end
        r.toggle:ClearAllPoints()
        r.toggle:SetPoint("LEFT", 3 + 12 * lv, 0)
      end
      if sword then
        r.strip:SetShown(not node.head and lv == 0)
        local style = node.head and "cap" or "body"
        if r.style ~= style then K.Face(r.text, style, GROUND); r.style = style end
      else
        local art = not node.head and lv <= 1
        r.flat:SetShown(art)
        r.art:SetShown(art)
        r.flat:SetAlpha(lv == 0 and 1 or 0.45)
        r.art:SetAlpha(lv == 0 and 1 or 0.45)
        r.text:SetFontObject(lv == 0 and "GameFontNormalSmall" or "GameFontHighlightSmall")
      end
      if node.head then
        -- a caption: small capitals in grey, no count, not clickable
        r.text:SetText(node.text:upper())
        color(r.text, C.caption)
        r.count:SetText("")
        r.sel:Hide()
        r.hl:SetShown(false)
        r:SetScript("OnClick", nil)
      else
        r.text:SetText(node.text)
        r.count:SetText(node.count and ("(" .. node.count .. ")") or "")
        color(r.text, (lv == 0 or on) and C.gold or (node.grey and C.grey or C.white))
        r.sel:SetShown(on)
        r.hl:SetShown(true)
        r:SetScript("OnClick", function(btn, button)
          if button == "RightButton" then self:NodeMenu(node, btn); return end
          self.node, self.listOff, self.selected = node.key, 0, nil
          if kids and self:IsFolded(node.key) then
            local c = Wd.Conf(self.spec.foldKey)
            c.folded = type(c.folded) == "table" and c.folded or {}
            c.folded[node.key] = false
          end
          self:Refresh()
        end)
      end
      r.key, r.node, r.kids = node.key, node, kids
      r:Show()
    else
      r:Hide()
    end
  end
  for i = n + 1, #tree.rows do tree.rows[i]:Hide() end
end

--- The column set of the current node.
function B:ColumnSpec()
  local c = self.spec.columns
  if type(c) == "function" then c = c(self.node) end
  return c or {}
end

--- Column x offsets and widths: fixed ones as given, the flexible one takes the rest.
function B:Columns()
  local cols, total = self:ColumnSpec(), self:ListWidth() - SB_W - 8
  local used = 0
  for _, c in ipairs(cols) do if c.width then used = used + c.width + 6 end end
  local out, x = {}, 6
  for i, c in ipairs(cols) do
    local w = c.width or max(total - used - 6, 60)
    out[i] = { x = x, w = w, col = c }
    x = x + w + 6
  end
  return out
end

function B:Head(i)
  local list = self.list
  local h = list.heads[i]
  if h then return h end
  h = CreateFrame("Button", nil, list)
  h:SetHeight(HEAD_H)
  local hl = h:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  if self.sword then
    h.text = swordText(h, "cap", "faint")
    hl:SetColorTexture(K.Color("hover", GROUND))
  else
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hl:SetColorTexture(1, 1, 1, 0.08)
  end
  h.text:SetAllPoints()
  h:SetScript("OnClick", function(btn)
    local key = btn.colKey
    if self.sortKey == key then self.sortDesc = not self.sortDesc else self.sortKey, self.sortDesc = key, false end
    self:Refresh()
  end)
  if self.sword then
    self:Tip(h, function() return { title = h.colTitle or "", kind = L["Column"],
      hints = { L["Click: sort by this column; again: the other way."], L["Right-click: sort by any column."] } } end)
  else
    tip(h, function() return { title = h.text:GetText() or "", click = L["Click: sort by this column; again: the other way."] } end)
  end
  -- (D0) right-click: sort by any column, or the other way
  Wd.RightMenu(h, function()
    local items = { { text = L["Sort by"], title = true } }
    for _, c in ipairs(self:ColumnSpec()) do
      if (c.title or "") ~= "" then
        items[#items + 1] = { text = c.title, checked = self.sortKey == c.key,
          func = function() self.sortKey, self.sortDesc = c.key, false; self:Refresh() end }
      end
    end
    items[#items + 1] = { text = L["Reverse"], disabled = self.sortKey == nil,
      func = function() self.sortDesc = not self.sortDesc; self:Refresh() end }
    return items
  end)
  list.heads[i] = h
  return h
end

-- (Sword Coast) a row of the list under the pointer: the provider's hover, and the row's tooltip
local function rowEnter(self, btn)
  local row = btn.row
  if not row then return end
  if self.spec.hover then self.spec.hover(row, true) end
  local t = self.spec.rowTip and self.spec.rowTip(row)
  if type(t) ~= "table" then
    t = { title = tostring(row.cells and row.cells[(self:ColumnSpec()[1] or {}).key] or ""),
      hints = { L["Click: its details below, and what you can do with it."], L["Right-click: the same, as a menu."] } }
  end
  if t.anchor == nil then t.anchor = "ANCHOR_RIGHT" end
  K.ShowTip(btn, t)
end

function B:DrawList()
  local list, rows = self.list, self.rowsData
  local sword, C, rowH = self.sword, self.C, self.rowH
  local cols = self:Columns()
  for i, c in ipairs(cols) do
    local h = self:Head(i)
    h.colKey = c.col.key
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", list, "TOPLEFT", c.x, 0)
    h:SetWidth(c.w)
    h.text:SetJustifyH(c.col.align or "LEFT")
    local mark = ""
    if self.sortKey == c.col.key then mark = self.sortDesc and " v" or " ^" end
    h.colTitle = c.col.title or ""
    -- (Sword Coast: a column's head is a caption, in capitals)
    h.text:SetText((sword and h.colTitle:upper() or h.colTitle) .. mark)
    h:Show()
  end
  for i = #cols + 1, #list.heads do list.heads[i]:Hide() end
  local n = self:VisibleRows()
  local maxOff = max(0, #rows - n)
  self.listOff = max(0, min(self.listOff, maxOff))
  list.bar:SetRange(maxOff)
  list.bar:SetOffset(self.listOff)
  for i = 1, n do
    local row = rows[self.listOff + i]
    local r = list.rows[i]
    if not r then
      r = CreateFrame("Button", nil, list)
      r:SetHeight(rowH)
      r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      r.sel = r:CreateTexture(nil, "BACKGROUND")
      r.sel:SetAllPoints()
      local hl = r:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints()
      if sword then
        r.sel:SetColorTexture(K.Color("select", GROUND))
        hl:SetColorTexture(K.Color("hover", GROUND))
        r:SetScript("OnEnter", function(btn) rowEnter(self, btn) end)
        r:SetScript("OnLeave", function(btn)
          if btn.row and self.spec.hover then self.spec.hover(btn.row, false) end
          K.HideTip()
        end)
      else
        r.sel:SetColorTexture(1, 0.82, 0, 0.18)
        hl:SetColorTexture(1, 1, 1, 0.08)
      end
      r.cells = {}
      r:EnableMouseWheel(true)
      r:SetScript("OnMouseWheel", function(_, delta) self:ScrollList(self.listOff - delta * 3) end)
      list.rows[i] = r
    end
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -HEAD_H - (i - 1) * rowH)
    r:SetPoint("TOPRIGHT", list, "TOPRIGHT", -SB_W - 2, -HEAD_H - (i - 1) * rowH)
    if row then
      for j, c in ipairs(cols) do
        local fs = r.cells[j]
        if not fs then
          if sword then fs = swordText(r, "body")
          else
            fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetWordWrap(false)
          end
          r.cells[j] = fs
        end
        fs:ClearAllPoints()
        fs:SetPoint("LEFT", r, "LEFT", c.x, 0)
        fs:SetWidth(c.w)
        fs:SetJustifyH(c.col.align or "LEFT")
        fs:SetText(row.cells[c.col.key] or "")
        color(fs, row.grey and C.grey or C.white)
        fs:Show()
      end
      for j = #cols + 1, #r.cells do r.cells[j]:Hide() end
      r.sel:SetShown(row.key == self.selected)
      r.row = row
      if self.spec.hover and not sword then
        r:SetScript("OnEnter", function(btn) if btn.row then self.spec.hover(btn.row, true) end end)
        r:SetScript("OnLeave", function(btn) if btn.row then self.spec.hover(btn.row, false) end end)
      end
      r:SetScript("OnClick", function(btn, button)
        -- (Sword Coast step 13) a click with a key held may mean something else on this row: spec.rowAlt(row,
        -- btn, button) answers true when it took the click (the Explorer: Alt, how the number is made)
        if self.spec.rowAlt and self.spec.rowAlt(row, btn, button) then return end
        self.selected = row.key
        self.detailOff = 0
        self:Draw()
        if button == "RightButton" then self:RowMenu(row, btn) end
      end)
      r:Show()
    else
      r.row = nil
      r:Hide()
    end
  end
  for i = n + 1, #list.rows do list.rows[i]:Hide() end
  if sword then                                  -- (a sentence, wrapped inside the list: it ran past its edge)
    list.empty:SetWordWrap(true)
    list.empty:SetWidth(max(self:ListWidth() - 40, 100))
  end
  list.empty:SetText(#rows == 0 and (self.spec.empty and self.spec.empty(self.node, self.search) or L["Nothing here."]) or "")
end

--- Right-click on a row: its actions as a menu (the same as the action bar).
function B:RowMenu(row, anchor)
  if self.spec.rowMenu then return self.spec.rowMenu(row, anchor) end
  local acts = self.spec.actions and self.spec.actions(row) or {}
  if #acts == 0 or not ns.Menu then return end
  local items = {}
  for _, a in ipairs(acts) do
    if a.items then
      for _, it in ipairs(a.items(anchor)) do items[#items + 1] = it end
    else
      items[#items + 1] = { text = a.text, disabled = a.disabled, checked = a.status and (a.on == true) or nil,
        danger = a.danger,
        tip = type(a.tip) == "string" and a.tip or nil, sub = a.sub, func = function() a.func(anchor) end }
    end
  end
  ns.Menu.Show(anchor, items)
end

function B:SelectedRow()
  for _, row in ipairs(self.rowsData) do if row.key == self.selected then return row end end
  return nil
end

--- A detail row: its text, a value on the right, and a button or a status pill at the far right.
local function detailItem(self, d, i)
  local r = CreateFrame("Frame", nil, d)
  r:SetHeight(self.itemH)
  if self.sword then
    r.text = swordText(r, "body")
    r.value = swordText(r, "body")
    r.ctl = {}                                   -- kind -> its control, made when first needed
  else
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetWordWrap(false)
    r.value = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.value:SetWordWrap(false)
    r.btn = Wd.Button(r, "", 80, nil)
    r.btn:SetHeight(18)
    r.btn:SetPoint("RIGHT", 0, 0)
    r.pill = Wd.Status(r, 90, nil)
    r.pill:SetHeight(18)
    r.pill:SetPoint("RIGHT", 0, 0)
  end
  r.text:SetPoint("LEFT", 0, 0)
  r.text:SetJustifyH("LEFT")
  r.value:SetJustifyH("RIGHT")
  r:EnableMouse(true)
  r:EnableMouseWheel(true)
  r:SetScript("OnMouseWheel", function(_, delta) self.detailOff = self.detailOff - delta; self:DrawDetail() end)
  d.items[i] = r
  return r
end

--- (0.6) A strip of small bars in a detail item (item.bars = { values = { ... }, max = top value }): how a number
--- went over time, drawn right-aligned in the row (a recap's pace strip). Textures only: the game's fonts have no
--- block characters. Returns the strip's width, 0 when there is nothing to draw.
local BAR_W, BAR_GAP = 5, 1
local function drawBars(self, r, bars)
  local values = type(bars) == "table" and bars.values or nil
  local n = values and #values or 0
  r.bars = r.bars or {}
  local top = n > 0 and num(bars.max, 0) or 0
  if top <= 0 then n = 0 end
  for i = 1, n do
    local t = r.bars[i]
    if not t then
      t = r:CreateTexture(nil, "ARTWORK")
      r.bars[i] = t
    end
    local v = num(values[i], 0)
    local h = v > 0 and max(2, floor(v / top * (self.itemH - 4) + 0.5)) or 1
    t:ClearAllPoints()
    t:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -2 - (n - i) * (BAR_W + BAR_GAP), 2)
    t:SetSize(BAR_W, h)
    if self.sword then
      local cr, cg, cb = K.Color(v > 0 and "fill" or "faint", GROUND)
      t:SetColorTexture(cr, cg, cb, v > 0 and 0.9 or 0.5)
    elseif v > 0 then t:SetColorTexture(1, 0.82, 0, 0.85) else t:SetColorTexture(0.5, 0.5, 0.5, 0.5) end
    t:Show()
  end
  for i = n + 1, #r.bars do r.bars[i]:Hide() end
  r.barsShown = n
  return n > 0 and (n * (BAR_W + BAR_GAP) + 6) or 0
end

-- (Sword Coast) the control at the right of a detail item: a toggle for a status the player switches, the same
-- mark and word with no outline for one that only tells, else a control of the button's kind. Returns it (also
-- r.pill or r.btn, as in the Blizzard theme).
local function swordItemControl(r, item)
  r.pill, r.btn = nil, nil
  local st, bt = item.status, item.button
  local kind = st and ((st.func ~= nil and not st.disabled) and "toggle" or "state") or (bt and kindOf(bt)) or nil
  -- (only the others are hidden: hiding and showing the one under the pointer would blink its tooltip at each redraw)
  for k, c in pairs(r.ctl) do if k ~= kind then c:Hide() end end
  if not kind then return nil end
  local c = r.ctl[kind]
  if not c then
    c = newCtl(r, kind)
    c:SetHeight(SWORD_ITEM_CTL_H)
    c:SetPoint("RIGHT", r, "RIGHT", 0, 0)
    r.ctl[kind] = c
  end
  if st then
    c:SetState(st.text, st.on)
    c:SetScript("OnClick", kind == "toggle" and function(p) st.func(p) end or nil)
    c.hcTip = st.tip
    r.pill = c
  else
    c:SetText(bt.text)
    if c.SetUsable then c:SetUsable(not bt.disabled) end
    c:SetScript("OnClick", function(btn) bt.func(btn) end)
    c.hcTip = bt.tip
    r.btn = c
  end
  c:Show()
  return c
end

function B:DrawDetail()
  local d, row = self.detail, self:SelectedRow()
  local sword, C, itemH = self.sword, self.C, self.itemH
  local info = row and self.spec.detail and self.spec.detail(row) or nil
  if not info then
    d.title:SetText("")
    d.text:SetText(self.spec.noSelection or "")
    if sword then color(d.text, C.grey) end
    for _, it in ipairs(d.items) do it:Hide() end
    return
  end
  d.title:SetText(info.title or "")
  local lines = info.lines or {}
  d.text:SetText(table.concat(lines, "\n"))
  if sword then color(d.text, C.white) end
  -- the text's real height where the client gives it (it wraps), else a guess by length
  local textH = d.text.GetStringHeight and d.text:GetStringHeight()
  if type(textH) ~= "number" or textH <= 0 or #lines == 0 then
    textH = 0
    for _, l in ipairs(lines) do textH = textH + LINE_H * (1 + floor(#l / 110)) end
  end
  local items = info.items or {}
  local n = self:DetailRows(textH)
  self.detailOff = max(0, min(self.detailOff, #items - n))
  local top = -10 - 14 - textH - 4
  for i = 1, n do
    local item = items[self.detailOff + i]
    local r = d.items[i] or detailItem(self, d, i)
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", d, "TOPLEFT", item and item.head and 8 or 16, top - (i - 1) * itemH)
    r:SetPoint("TOPRIGHT", d, "TOPRIGHT", -8, top - (i - 1) * itemH)
    if item then
      r.text:SetText(item.text or "")
      color(r.text, item.grey and C.grey or (item.head and C.gold or C.white))
      self:Tip(r, item.tip, "ANCHOR_RIGHT")
      local right                                  -- what the value sits left of
      local bt, st = item.button, item.status
      if sword then
        right = swordItemControl(r, item)
      elseif st then
        r.btn:Hide()
        r.pill:SetState(st.text, st.on)
        Wd.FitWidth(r.pill, 70, 30)
        r.pill:SetScript("OnClick", function(p) if st.func then st.func(p) end end)
        r.pill:SetEnabled(st.func ~= nil and not st.disabled)
        tip(r.pill, st.tip)
        r.pill:Show()
        right = r.pill
      elseif bt then
        r.pill:Hide()
        r.btn:SetText(bt.text)
        Wd.FitWidth(r.btn, 70, 20)
        r.btn:SetScript("OnClick", function(btn) bt.func(btn) end)
        tip(r.btn, bt.tip)
        r.btn:SetEnabled(not bt.disabled)
        r.btn:Show()
        right = r.btn
      else
        r.btn:Hide()
        r.pill:Hide()
      end
      local barsW = (item.bars or r.barsShown) and drawBars(self, r, item.bars) or 0
      r.value:ClearAllPoints()
      if right then r.value:SetPoint("RIGHT", right, "LEFT", -10, 0) else r.value:SetPoint("RIGHT", r, "RIGHT", -2 - barsW, 0) end
      r.value:SetText(item.value or "")
      -- (Sword Coast: what is estimated or still settling, in the caution colour, as in the Alt+click note)
      color(r.value, item.grey and C.grey or (item.warn and C.warn or C.white))
      r.text:ClearAllPoints()
      r.text:SetPoint("LEFT", 0, 0)
      if sword and item.value and item.value ~= "" then
        -- (the first look, 2026-12-18: a long note ran out of the pane to the left, over the tree) a value has a
        -- left end too: where its label stops, so a long one is cut short inside its row, and its tooltip has it
        -- whole. A value with no label takes the row.
        local label = item.text or ""
        local lw = 0
        if label ~= "" then
          lw = r.text.GetStringWidth and r.text:GetStringWidth() or 0
          lw = min(max(num(lw, 0) + 12, 90), 260)
        end
        r.value:SetPoint("LEFT", r, "LEFT", lw, 0)
        if type(item.tip) ~= "table" and #item.value > 48 then
          local whole = type(item.tip) == "string" and item.tip ~= "" and { item.tip, item.value } or item.value
          self:Tip(r, { title = label ~= "" and label or L["Note"], text = whole }, "ANCHOR_RIGHT")
        end
      end
      if item.value and item.value ~= "" then
        r.text:SetPoint("RIGHT", r.value, "LEFT", -8, 0)
      elseif right then
        r.text:SetPoint("RIGHT", right, "LEFT", -8, 0)
      else
        r.text:SetPoint("RIGHT", r, "RIGHT", 0, 0)
      end
      r:Show()
    else
      r:Hide()
    end
  end
  for i = n + 1, #d.items do d.items[i]:Hide() end
  if #items > n then
    if sword then
      d.title:SetText((info.title or "") .. "   " .. K.Code("faint", GROUND) .. L["(mouse wheel: more)"] .. "|r")
    else
      d.title:SetText((info.title or "") .. "   |cff808080" .. L["(mouse wheel: more)"] .. "|r")
    end
  end
end

local function placeRight(btn, prev, parent)
  btn:ClearAllPoints()
  if prev then btn:SetPoint("RIGHT", prev, "LEFT", -4, 0) else btn:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -6, 4) end
end

-- (Sword Coast) the next free control of a kind in the action bar's pools
local function takeCtl(self, kind)
  local pool = self.ctlPool[kind]
  if not pool then pool = {}; self.ctlPool[kind] = pool end
  local n = (self.ctlUsed[kind] or 0) + 1
  self.ctlUsed[kind] = n
  local c = pool[n]
  if not c then
    c = newCtl(self.parent, kind)
    pool[n] = c
  end
  return c
end

-- More...'s menu: an item per action; an action with `items(btn)` gives menu items of its own, made when the menu
-- opens (0.7.4: a board's own menu, Boards.BoardMenuItems, with its lines, ticks and sliders).
local function moreItems(more, btn)
  local items = {}
  for _, a in ipairs(more) do
    if a.items then
      for _, it in ipairs(a.items(btn)) do items[#items + 1] = it end
    else
      items[#items + 1] = { text = a.text, disabled = a.disabled, tip = type(a.tip) == "string" and a.tip or nil,
        danger = a.danger, sub = a.sub, func = function() a.func(btn) end }
    end
  end
  return items
end

-- (Sword Coast) the action bar: a control per action, of the kind its job asks for. actionBtns and actionPills
-- hold this draw's controls, right to left, as the Blizzard theme's lists do.
local function swordActions(self, shown, more)
  for kind in pairs(self.ctlUsed) do self.ctlUsed[kind] = 0 end
  local prev, nb, np = nil, 0, 0
  if #more > 0 then
    if not self.moreBtn then
      self.moreBtn = K.MenuButton(self.parent, L["More..."], { title = L["More..."], kind = L["Menu"],
        text = L["The other things you can do with the selected row."],
        click = L["Click: a menu of them (a right-click on the row shows every action)."] }, nil, { width = MORE_W, ground = GROUND })
    end
    local m = self.moreBtn
    placeRight(m, nil, self.parent)
    m:SetScript("OnClick", function(btn)
      local items = {}
      ns.Menu.Show(btn, moreItems(more, btn))
    end)
    m:Show()
    prev = m
  elseif self.moreBtn then
    self.moreBtn:Hide()
  end
  for i = #shown, 1, -1 do                       -- right to left, so they read left to right
    local a = shown[i]
    local kind = a.status and "toggle" or kindOf(a)
    local c = takeCtl(self, kind)
    if a.status then
      np = np + 1
      self.actionPills[np] = c
      c:SetState(a.text, a.on)
    else
      nb = nb + 1
      self.actionBtns[nb] = c
      c:SetText(a.text)
    end
    placeRight(c, prev, self.parent)
    if c.SetUsable then c:SetUsable(not a.disabled) end
    c:SetScript("OnClick", function(b2) a.func(b2) end)
    c.hcTip = a.tip
    c:Show()
    prev = c
  end
  for k = #self.actionBtns, nb + 1, -1 do self.actionBtns[k] = nil end
  for k = #self.actionPills, np + 1, -1 do self.actionPills[k] = nil end
  for kind, pool in pairs(self.ctlPool) do
    for k = (self.ctlUsed[kind] or 0) + 1, #pool do pool[k]:Hide() end
  end
  return prev
end

function B:DrawActions()
  local row = self:SelectedRow()
  local all = self.spec.actions and self.spec.actions(row) or {}
  local shown, more = {}, {}
  for _, a in ipairs(all) do if a.more then more[#more + 1] = a else shown[#shown + 1] = a end end
  if self.sword then
    local last = swordActions(self, shown, more)
    self.footer:SetText(self.spec.footer and self.spec.footer() or "")
    if last then self.footer:SetPoint("RIGHT", last, "LEFT", -8, 0) end
    return
  end
  local prev, nb, np = nil, 0, 0
  -- More... (rightmost): the actions that don't need a button of their own, as a menu
  if #more > 0 then
    if not self.moreBtn then
      self.moreBtn = Wd.Button(self.parent, L["More..."], MORE_W, nil)
      self.moreBtn:SetHeight(22)
      tip(self.moreBtn, function() return { title = L["More..."], text = L["The other things you can do with the selected row."],
        click = L["Click: a menu of them (a right-click on the row shows every action)."] } end)
    end
    local m = self.moreBtn
    placeRight(m, nil, self.parent)
    m:SetScript("OnClick", function(btn)
      local items = {}
      ns.Menu.Show(btn, moreItems(more, btn))
    end)
    m:Show()
    prev = m
  elseif self.moreBtn then
    self.moreBtn:Hide()
  end
  for i = #shown, 1, -1 do                       -- right to left, so they read left to right
    local a = shown[i]
    local btn
    if a.status then
      np = np + 1
      btn = self.actionPills[np]
      if not btn then
        btn = Wd.Status(self.parent, 90, nil)
        btn:SetHeight(22)
        self.actionPills[np] = btn
      end
      btn:SetState(a.text, a.on)
      Wd.FitWidth(btn, 80, 34)
    else
      nb = nb + 1
      btn = self.actionBtns[nb]
      if not btn then
        btn = Wd.Button(self.parent, "", 90, nil)
        btn:SetHeight(22)
        self.actionBtns[nb] = btn
      end
      btn:SetText(a.text)
      Wd.FitWidth(btn, 80, 24)
    end
    placeRight(btn, prev, self.parent)
    btn:SetEnabled(not a.disabled)
    btn:SetScript("OnClick", function(b2) a.func(b2) end)
    tip(btn, a.tip)
    btn:Show()
    prev = btn
  end
  for k = nb + 1, #self.actionBtns do self.actionBtns[k]:Hide() end
  for k = np + 1, #self.actionPills do self.actionPills[k]:Hide() end
  self.footer:SetText(self.spec.footer and self.spec.footer() or "")
  if prev then self.footer:SetPoint("RIGHT", prev, "LEFT", -8, 0) end
end

---------------------------------------------------------------------------
-- (0.5.0, DESIGN §17.16 F2) Text to copy, in the detail pane: the copy-text window folded into the browser. The
-- text takes the pane's place, all selected (WoW has no clipboard API: Ctrl+C copies the selection), until Back to
-- details or another row or node is chosen.   b:ShowText(title, text)
---------------------------------------------------------------------------

local function editBox(t, scroll)
  local edit = CreateFrame("EditBox", nil, scroll)
  edit:SetMultiLine(true)
  edit:SetMaxLetters(0)
  edit:SetAutoFocus(false)
  edit:SetFontObject(ChatFontNormal)
  edit:SetScript("OnEscapePressed", function(e) e:ClearFocus() end)
  edit:SetScript("OnEditFocusGained", function(e) e:HighlightText() end)
  edit:SetScript("OnMouseUp", function(e) e:HighlightText() end)
  -- keep the text as given: typing into the box doesn't change what gets copied
  edit:SetScript("OnTextChanged", function(e, userInput)
    if userInput and t.text then e:SetText(t.text); e:HighlightText() end
  end)
  scroll:SetScrollChild(edit)
  return edit
end

-- (Sword Coast) the same pane in the kit's parts: a field with an edge, a plate, a plain scroll bar
local function swordTextPane(self)
  local d = self.detail
  local t = swordPanel(d, "field")
  t:SetAllPoints(d)
  t:SetFrameLevel((d:GetFrameLevel() or 1) + 20)        -- over the pane's items
  t:EnableMouse(true)
  t.title = swordText(t, "head", "heading")
  t.title:SetPoint("TOPLEFT", 8, -7)
  t.title:SetJustifyH("LEFT")
  t.back = K.Action(t, L["Back to details"], { title = L["Back to details"], text = L["The selected row's details again."] },
    function() self:HideText() end, { ground = GROUND })
  t.back:SetPoint("TOPRIGHT", -6, -3)
  t.hint = swordText(t, "body", "faint")
  t.hint:SetPoint("RIGHT", t.back, "LEFT", -8, 0)
  t.hint:SetText(L["Ctrl+C copies."])
  t.title:SetPoint("RIGHT", t.hint, "LEFT", -8, 0)
  local scroll = CreateFrame("ScrollFrame", nil, t)
  scroll:SetPoint("TOPLEFT", 8, -30)
  scroll:SetPoint("BOTTOMRIGHT", -20, 6)
  local bar = K.Scroll(t, function(off) scroll:SetVerticalScroll(off) end, { ground = GROUND })
  bar:SetPoint("TOPRIGHT", t, "TOPRIGHT", -4, -30)
  bar:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT", -4, 6)
  local function scrollTo(off)
    local range = scroll.GetVerticalScrollRange and scroll:GetVerticalScrollRange() or 0
    range = num(range, 0)
    off = max(0, min(off, range))
    scroll:SetVerticalScroll(off)
    bar:SetRange(range)
    bar:SetOffset(off)
  end
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(sf, delta)
    scrollTo(num(sf.GetVerticalScroll and sf:GetVerticalScroll(), 0) - (delta or 0) * 48)
  end)
  scroll:SetScript("OnScrollRangeChanged", function() scrollTo(0) end)
  local edit = editBox(t, scroll)
  edit:SetTextColor(K.Color("text", GROUND))
  edit:SetWidth(max(num(d:GetWidth(), 400) - 44, 100))
  t.scroll, t.edit, t.bar = scroll, edit, bar
  t:SetScript("OnSizeChanged", function(_, w) edit:SetWidth(max(num(w, 400) - 44, 100)) end)
  t:Hide()                                        -- (hidden before its OnHide is set: frames are created shown)
  t:SetScript("OnHide", function() edit:ClearFocus() end)
  self.textPane = t
  return t
end

local function textPane(self)
  if self.sword then return swordTextPane(self) end
  local d = self.detail
  local t = CreateFrame("Frame", nil, d)
  t:SetAllPoints(d)
  t:SetFrameLevel((d:GetFrameLevel() or 1) + 20)        -- over the pane's items
  t:EnableMouse(true)
  local bg = t:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.05, 0.05, 0.07, 0.97)
  t.title = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  t.title:SetPoint("TOPLEFT", 8, -6)
  t.title:SetJustifyH("LEFT")
  t.title:SetWordWrap(false)
  t.back = Wd.Button(t, L["Back to details"], 110, function() self:HideText() end)
  t.back:SetHeight(18)
  t.back:SetPoint("TOPRIGHT", -6, -4)
  Wd.FitWidth(t.back, 100, 24)
  tip(t.back, function() return { title = L["Back to details"], text = L["The selected row's details again."] } end)
  t.hint = t:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  t.hint:SetPoint("RIGHT", t.back, "LEFT", -8, 0)
  t.hint:SetText(L["Ctrl+C copies."])
  t.title:SetPoint("RIGHT", t.hint, "LEFT", -8, 0)
  local scroll = CreateFrame("ScrollFrame", nil, t, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 8, -26)
  scroll:SetPoint("BOTTOMRIGHT", -28, 6)
  local edit = editBox(t, scroll)
  edit:SetWidth(max(num(d:GetWidth(), 400) - 44, 100))
  t.scroll, t.edit = scroll, edit
  t:SetScript("OnSizeChanged", function(_, w) edit:SetWidth(max(num(w, 400) - 44, 100)) end)
  t:Hide()                                        -- (hidden before its OnHide is set: frames are created shown)
  t:SetScript("OnHide", function() edit:ClearFocus() end)
  self.textPane = t
  return t
end

--- Show text to copy in the detail pane, all selected. Returns the pane (title, edit, text, back).
function B:ShowText(title, text)
  local t = self.textPane or textPane(self)
  t.title:SetText(title or "")
  t.text = text or ""
  t.edit:SetWidth(max(num(self.detail:GetWidth(), 400) - 44, 100))
  t.edit:SetText(t.text)
  self.textKey, self.textNode = self.selected, self.node
  t:Show()
  t.edit:SetFocus()
  t.edit:HighlightText()
  return t
end

--- Back to the details: the text pane goes.
function B:HideText()
  if self.textPane then self.textPane:Hide() end
  self.textKey, self.textNode = nil, nil
end

function B:Draw()
  -- the text shown for one row goes when another row or node is chosen
  if self.textPane and self.textPane:IsShown() and (self.selected ~= self.textKey or self.node ~= self.textNode) then
    self:HideText()
  end
  self:DrawTree()
  self:DrawList()
  self:DrawDetail()
  self:DrawActions()
end

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------

local function sortValue(col, row)
  local v
  if col.sort then v = col.sort(row) else v = row.cells[col.key] end
  if type(v) == "string" then v = v:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):lower() end
  return v
end

--- Rebuild the tree and the rows from the provider, keep the node and the selection when they still exist.
function B:Refresh()
  if not self.parent:IsShown() then return end
  self:SyncFilters()
  self:Layout()                                -- (the window may have sized the tab since the last draw)
  local spec = self.spec
  self.nodesData = spec.nodes and spec.nodes() or {}
  local found, first = false, nil
  for _, node in ipairs(self.nodesData) do
    if not node.head then
      first = first or node.key
      if node.key == self.node then found = true end
    end
  end
  if not found then self.node = first end
  self:BuildTree()
  -- a node chosen from code (the Explorer opened on Trackers) opens its ancestors and scrolls into view
  if self.node ~= self.shownNode then
    self.shownNode = self.node
    self:OpenTo(self.node)
    self:BuildTree()
    for i, node in ipairs(self.treeData) do
      if node.key == self.node then
        local n = self:TreeRows()
        if i <= self.treeOff or i > self.treeOff + n then self.treeOff = max(0, i - 2) end
        break
      end
    end
  end
  local cols = self:ColumnSpec()
  local has = false
  for _, c in ipairs(cols) do if c.key == self.sortKey then has = true end end
  if not has then self.sortKey, self.sortDesc = nil, false end      -- (another node, another set of columns)
  local rows = spec.rows(self.node, self.search) or {}
  if self.sortKey then
    local col
    for _, c in ipairs(cols) do if c.key == self.sortKey then col = c end end
    if col then
      for i, r in ipairs(rows) do r._i = i end
      local desc = self.sortDesc
      table.sort(rows, function(a, b)
        local va, vb = sortValue(col, a), sortValue(col, b)
        if va ~= vb and va ~= nil and vb ~= nil and type(va) == type(vb) then
          if desc then return va > vb end
          return va < vb
        end
        return a._i < b._i
      end)
    end
  end
  self.rowsData = rows
  local keep = false
  for _, r in ipairs(rows) do if r.key == self.selected then keep = true end end
  if not keep then self.selected = nil end
  if self.filterBtn and not self.barMenu then
    local active = spec.filtersActive and spec.filtersActive()
    self.filterBtn:SetText(active and (L["Filters"] .. " *") or L["Filters"])
  end
  for _, dd in ipairs(self.filterFields or {}) do
    dd:SetText(dd.def.text and dd.def.text() or "")
    local on = dd.def.active and dd.def.active()
    if dd.value then dd.value:SetTextColor(on and 1 or 0.9, on and 0.82 or 0.9, on and 0 or 0.9) end
  end
  self:Draw()
end

function B:ScrollList(off, fromBar)
  self.listOff = off
  if fromBar then
    local n = self:VisibleRows()
    self.listOff = max(0, min(off, #self.rowsData - n))
  end
  self:DrawList()
end

--- Select a row by key (and its tree node when given); the detail pane and the actions follow. The list scrolls to it.
function B:Select(key, nodeKey)
  if nodeKey then self.node = nodeKey end
  self.selected = key
  self.detailOff = 0
  self:Refresh()
  for i, r in ipairs(self.rowsData) do
    if r.key == key then
      local n = self:VisibleRows()
      if i <= self.listOff or i > self.listOff + n then self:ScrollList(max(0, i - 1), true) end
      break
    end
  end
end

function B:SetSearch(text)
  self.searchBox:SetText(text or "")
  local h = self.searchBox:GetScript("OnTextChanged")
  if h then h(self.searchBox) end
end
