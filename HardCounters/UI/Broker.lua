-- The bar feed (LibDataBroker-1.1): Titan Panel, ElvUI, ChocolateBar, Bazooka (DESIGN §7).
-- One "Hard Counters" object: text = the open stint's headline (else Gold/h this session); tooltip (0.4.0) = a live
-- dashboard: this session, the stint, the boards on the HUD with their first tiles, today's net, what needs a look
-- (Shift: everything), and the click hints (TRACKERS_AND_BOARDS §6.6); click
-- opens the Hard Counters window, shift-click shows or hides the boards, ctrl-click edits them, right-click the
-- options (the minimap button, UI/Minimap.lua, does the same). Plus one data object per view registered with
-- feed = true. Updated every 5 s and on run events.
local ADDON, ns = ...

local HC, L, U, Wd = ns.HC, ns.L, ns.U, ns.Widgets
local format = string.format
local LDB = LibStub("LibDataBroker-1.1", true)
if not LDB then return end

local main
local feeds = {}

--- A view's total as display text (its formatter, "/h" for per-hour views). The live number's, before boards.
local function formatValue(view, v)
  if v == nil then return "-" end
  local def = HC:GetView(view) or {}
  local c = def.counter and ns.counters[def.counter]
  local f = def.formatter or (c and c.formatter)
  local text = ns.FormatValue(f, v)
  if def.per == "activeHour" then text = text .. "/h" end
  return text
end
ns.FormatViewValue = formatValue

local function mainText()
  local hid = Wd.HeadlineId()
  if HC:IsInRun() and hid then
    -- (HC-101 P4) inside a dungeon: the headline over its run
    local _, text, settled = HC:Reading(hid, "run")
    if text and settled == false then return "|cff808080" .. text .. "|r" end
    return text or "-"
  end
  if ns.readings["hc:goldph"] then
    local v, text, _, st = HC:Reading("hc:goldph", "session")
    if st == nil and v ~= nil then return text end
  end
  return L["Hard Counters"]
end

local function update()
  if not main then return end
  local ok, text = pcall(mainText)
  main.text = ok and text or "?"
  for id, obj in pairs(feeds) do
    local rows = HC:Query(id)
    obj.text = ns.FormatViewValue(id, rows and rows.total)
  end
end
ns.UpdateBroker = update

-- (0.4.0, the user: "a more dynamic and interesting tooltip for the minimap button") A live dashboard, short by
-- default (HC-16: the old full run panel here covered Questie's tracker): the version, this session, the open stint
-- with its headline, up to three boards on your HUD with their first two tiles and their clocks, today's net gold,
-- and what needs a look. Hold Shift for the long form: every board with every tile, the trackers and their history.
-- It redraws once a second while it is up, and at once when Shift is pressed or let go.
-- (Sword Coast step 14) It is drawn in the one grammar of every tooltip (Kit.lua, K.TipLines): the name in white,
-- the version in grey, the amounts as white rows (a value not settled yet faint), what needs a look in amber, what a
-- click does in green.
local SHORT_BOARDS, SHORT_TILES, LONG_LINES = 3, 2, 40

local function gap(rows) if #rows > 0 and rows[#rows][1] ~= " " then rows[#rows + 1] = { " " } end end

local function boardRows(rows, long)
  local M, Bo = ns.BoardModel, ns.Boards
  if not (M and Bo and ns.charSettings) then return end
  local list = M.Store().list
  local onHud, lines = {}, 0
  for _, b in ipairs(list) do if b.shown or long then onHud[#onHud + 1] = b end end
  if #list == 0 then
    rows[#rows + 1] = { L["No boards yet: right-click, New board..."], "", faint = true }
    return
  end
  if #onHud == 0 then
    rows[#rows + 1] = { format(L["%d boards, none on your HUD"], #list), "" }
    return
  end
  for i, b in ipairs(onHud) do
    if not long and i > SHORT_BOARDS then
      rows[#rows + 1] = { format(L["+%d more (hold Shift)"], #onHud - SHORT_BOARDS), "" }
      break
    end
    rows[#rows + 1] = { b.shown and b.name or format(L["%s (only here)"], b.name), Bo.ClockText(b) or "" }
    local n = 0
    for _, t in ipairs(b.tiles) do
      if t.kind == "reading" and M.TileOnHud(t) then
        n = n + 1
        if not long and n > SHORT_TILES then break end
        local ok, v, text, settled = pcall(M.TileValue, t, b)
        rows[#rows + 1] = { "   " .. M.TileLabel(t, b), ok and text or "?",
          faint = not ok or type(v) ~= "number" or settled == false }
        lines = lines + 1
        if lines >= LONG_LINES then return end
      end
    end
  end
end

local function tipSpec(onMinimap)
  local long = IsShiftKeyDown and IsShiftKeyDown()
  local spec = { title = L["Hard Counters"], kind = format(L["Version %s"], tostring(HC.VERSION or "")), rows = {} }
  local rows = spec.rows
  local s = ns.Session and ns.Session()
  local active = s and ns.Win and ns.Win.Active and ns.Win.Active(s)
  if active then rows[#rows + 1] = { L["This session"], format(L["%s active"], U.duration(active)) } end
  -- (HC-101 P4) the dungeon run, from the timeline: the one going on, or the last one
  local sw = ns.Marks and ns.Marks.SpanWindow("run")
  if sw then
    local on = sw.state == "running"
    local name = ns.Marks.RunName() or L["run"]
    rows[#rows + 1] = { format(on and L["Run: %s"] or L["Last run: %s"], name), U.duration(ns.Win.Active(sw)) }
    local hid = Wd.HeadlineId()
    if hid then
      local _, text, settled = HC:Reading(hid, "run")
      rows[#rows + 1] = { "   " .. ns.readings[hid].title, text or "-", faint = settled == false }
    end
  else
    rows[#rows + 1] = { L["No dungeon run yet"], "", faint = true }
  end
  gap(rows)
  boardRows(rows, long)
  -- today's net, only when gold keeps daily history (no history: no "today")
  if ns.readings["hc:net"] then
    local v, text, _, st = HC:Reading("hc:net", "today")
    if st == nil and v ~= nil then gap(rows); rows[#rows + 1] = { L["Net gold today"], text } end
  end
  if long then
    local on, hist = 0, 0
    for _, t in ipairs(HC:Trackers()) do
      if t.on then on = on + 1 end
      if t.on and t.history ~= "off" then hist = hist + 1 end
    end
    gap(rows)
    rows[#rows + 1] = { L["Trackers counting"], format(L["%d, history kept by %d"], on, hist) }
  end
  -- what needs a look (the Overview tab's list)
  local warn = {}
  if ns.OverviewEntries then
    local ok, list = pcall(ns.OverviewEntries)
    if ok then for _, e in ipairs(list) do if e.on == "warn" then warn[#warn + 1] = e end end end
  end
  if #warn > 0 then
    if long then
      spec.caution = {}
      for _, e in ipairs(warn) do
        spec.caution[#spec.caution + 1] = e.value and e.value ~= "" and format("%s: %s", e.label or "", e.value) or (e.label or "")
      end
    else
      local one, many = L["1 thing needs a look (Overview tab; hold Shift)"], L["%d things need a look (Overview tab; hold Shift)"]
      spec.caution = format(#warn == 1 and one or many, #warn)
    end
  end
  spec.click = { L["Click: the Hard Counters window."], L["Shift-click: boards on or off."], L["Ctrl-click: edit every board."] }
  -- on the minimap button the hint says where it can be hidden (HC-45); the AddOns menu shares this tooltip
  spec.right = onMinimap and L["Right-click: a menu (you can hide this button in Options)."] or L["Right-click: a menu."]
  if not long then spec.alt = L["Hold Shift: every board and tile."] end
  return spec
end

local function tooltip(tt, onMinimap)
  local spec = tipSpec(onMinimap)
  if ns.Kit then ns.Kit.FillTip(tt, spec) end
end

-- The tooltip stays live: while it is up for us (same tooltip, same owner), it is rebuilt once a second and when a
-- modifier key changes. Nothing runs while it is down.
local live = { tt = nil, owner = nil, onMinimap = false, acc = 0 }
local liveFrame
local function rebuild()
  local tt = live.tt
  if not (tt and tt.IsShown and tt:IsShown() and tt.GetOwner and tt:GetOwner() == live.owner) then
    live.tt = nil
    if liveFrame then liveFrame:Hide() end
    return
  end
  tt:ClearLines()
  local ok, err = pcall(tooltip, tt, live.onMinimap)
  if not ok then ns.Error(err) end
  tt:Show()
end
local function watch(tt, onMinimap)
  if not (CreateFrame and tt and tt.GetOwner) then return end
  live.tt, live.owner, live.onMinimap, live.acc = tt, tt:GetOwner(), onMinimap, 0
  if not liveFrame then
    liveFrame = CreateFrame("Frame")
    liveFrame:SetScript("OnUpdate", function(_, elapsed)
      live.acc = live.acc + (elapsed or 0)
      if live.acc >= 1 then live.acc = 0; rebuild() end
    end)
    liveFrame:SetScript("OnEvent", function() rebuild() end)
    pcall(liveFrame.RegisterEvent, liveFrame, "MODIFIER_STATE_CHANGED")
  end
  liveFrame:Show()
end

-- The right-click menu opens at the cursor: the AddOns menu's entry closes its menu on click, so it can't anchor one
local cursorAnchor
local function atCursor()
  if not cursorAnchor then
    cursorAnchor = CreateFrame("Frame", nil, UIParent)
    cursorAnchor:SetSize(1, 1)
  end
  local x, y
  if GetCursorPosition then x, y = GetCursorPosition() end
  local s = UIParent:GetEffectiveScale()
  cursorAnchor:ClearAllPoints()
  cursorAnchor:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (x or 0) / s, (y or 0) / s)
  return cursorAnchor
end

--- Shared by the bar feed, the minimap button and its AddOns-menu entry. onMinimap: the minimap button itself.
function ns.LauncherTooltip(tt, onMinimap)
  local ok, err = pcall(tooltip, tt, onMinimap)
  if not ok then ns.Error(err) end
  watch(tt, onMinimap)
end

function ns.LauncherClick(button)
  if button == "RightButton" then
    -- HC-42 b: new board, edit, options (it opened Options alone before)
    if ns.Boards and ns.Menu then ns.Menu.Show(atCursor(), ns.Boards.LauncherItems()) else ns.OpenOptions() end
  elseif IsShiftKeyDown() then ns.ToggleBoards()
  elseif IsControlKeyDown() and ns.Boards then ns.Boards.SetEditing(not ns.Boards.IsEditing())
  else ns.Windows.ShowMain() end
end

local function create()
  main = LDB:NewDataObject("Hard Counters", {
    type = "data source", text = L["Hard Counters"], label = L["Hard Counters"],
    icon = ns.ICON,
    OnClick = function(_, button) ns.LauncherClick(button) end,
    OnTooltipShow = ns.LauncherTooltip,
  })
  for _, id in ipairs(HC:Views()) do
    local def = HC:GetView(id)
    if def.feed then
      feeds[id] = LDB:NewDataObject("HC: " .. (def.title or id), { type = "data source", text = "-", label = def.title or id,
        icon = ns.ICON })
    end
  end
  update()
  ns.Every(5, update)
end

-- Packs register their views while loading; create the objects once the player is in the world.
local created = false
ns.On("PLAYER_ENTERING_WORLD", function()
  if created or not ns.ready or not ns.settings.ldb then return end
  created = true
  create()
end)

local owner = {}
-- (HC-101 P4) a dungeon's door lines start and end its run
HC.RegisterCallback(owner, "HC_MARK", function(_, kind) if kind == "enter" or kind == "leave" then update() end end)
