-- The Character Stats window (DESIGN §6): a tab of the shared Hard Counters window listing every stat this
-- character uses, by section, with each section's on switch. `/hc stats` toggles it. Values come from the same
-- readings as the boards (HC:Reading(id, "now")); greyed with "(in combat)" when the game keeps them secret.
-- Only Hard Counters' public API.
local ADDON, ns = ...

local HC = HardCounters
if not (HC and ns.ROWS and HC.Supports and HC:Supports("windows")) then return end

local ipairs, floor = ipairs, math.floor

local WINDOW = "hcstats:window"
ns.WINDOW = WINDOW
local HEAD_H, ROW_H, TOP, PAD = 22, 16, -8, 12
local WIDTH = 300
-- (Hard Counters HC-103) the sections this build shows: a dormant one (Against a target, for now) collects unseen
local SECTIONS, DORMANT = {}, {}
for _, t in ipairs(ns.TRACKERS) do
  if HC.IsDormant and HC:IsDormant(t.id) then DORMANT[t.id] = true else SECTIONS[#SECTIONS + 1] = t end
end
ns.SECTIONS = SECTIONS
-- room for every section open and every row used (no character uses them all); the window asks for the rows this
-- character shows (minSize below), and the shared window scrolls a taller list
local HEIGHT = -TOP + #SECTIONS * HEAD_H + #ns.ROWS * ROW_H + 16

--- The height this character's list needs now: every section's header, the rows of the sections that are on and
--- apply to this character.
local function neededHeight()
  local rows = 0
  for _, row in ipairs(ns.ROWS) do
    if not DORMANT[row.tracker] and HC:IsTrackerOn(row.tracker) and HC:ReadingApplies(row.id) then rows = rows + 1 end
  end
  return -TOP + #SECTIONS * HEAD_H + rows * ROW_H + 16
end

local win
local lines = {}

local function line(i)
  local l = lines[i]
  if l then return l end
  l = CreateFrame("Button", nil, win)
  l:SetHeight(ROW_H)
  l.name = l:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  l.name:SetPoint("LEFT", 0, 0)
  l.name:SetJustifyH("LEFT")
  l.value = l:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  l.value:SetPoint("RIGHT", 0, 0)
  l.value:SetJustifyH("RIGHT")
  l.button = CreateFrame("Button", nil, l, "UIPanelButtonTemplate")
  l.button:SetSize(70, 18)
  l.button:SetPoint("RIGHT", 0, 0)
  l.button:SetText("Turn on")
  l:SetScript("OnEnter", function(self)
    if not self.tip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.tipTitle or "", 1, 1, 1)
    GameTooltip:AddLine(self.tip, 0.8, 0.8, 0.8, true)
    if self.row and HC:Supports("packMenus") then
      GameTooltip:AddLine("Right-click: Add tile..., Its tracker.", 0.5, 0.5, 0.5, true)
    end
    GameTooltip:Show()
  end)
  l:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- (Hard Counters 0.5.0, D0 row 14) a stat's row: right-click for Add tile... and Its tracker
  l:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  l:SetScript("OnClick", function(self, button)
    if button == "RightButton" and self.row then ns.RowMenu(self, self.row) end
  end)
  lines[i] = l
  return l
end

--- The menu of a stat's row: a tile of it on a board (as the Explorer's Add tile... does), or its tracker in the
--- Explorer. Needs Hard Counters 0.5 (HC:Supports("packMenus")); returns the items it showed (tests).
function ns.RowMenu(anchor, row)
  if not (HC.Supports and HC:Supports("packMenus")) then return nil end
  local items = {
    { text = row.title, title = true },
    { text = "Add tile...", tip = "Put this stat on a board (you pick the board when you have several).",
      func = function() HC:AddTile(row.id, anchor, row.arg) end },
    { text = "Its tracker", tip = "The Explorer on Trackers, with this stat's section selected.",
      func = function() HC:ShowTracker(row.tracker) end },
  }
  HC:ShowMenu(anchor, items)
  return items
end

local function place(l, y, indent)
  l:ClearAllPoints()
  l:SetPoint("TOPLEFT", PAD + indent, y)
  l:SetPoint("TOPRIGHT", -PAD, y)
end

--- Redraw every line. Returns the number of lines used (for tests).
local function refresh()
  if not (win and win:IsShown()) then return 0 end
  local y, n = TOP, 0
  for _, t in ipairs(SECTIONS) do
    local on = HC:IsTrackerOn(t.id)
    n = n + 1
    local h = line(n)
    place(h, y, 0)
    h:SetHeight(HEAD_H)
    h.name:SetFontObject("GameFontNormal")
    h.name:SetText(t.title)
    h.value:SetText("")
    h.button:SetShown(not on)
    h.button:SetScript("OnClick", function()
      HC:SetTrackerOn(t.id, true)
      refresh()
      if HC.RelayoutWindow then HC:RelayoutWindow(WINDOW) end      -- (its rows need room now)
    end)
    h.tip, h.tipTitle = t.description, t.title
    h.row = nil                                                -- (a section heading has no menu)
    h:Show()
    y = y - HEAD_H
    if on then
      for _, row in ipairs(ns.ROWS) do
        local id = row.id
        if row.tracker == t.id and HC:ReadingApplies(id) then
          local _, text, _, state = HC:Reading(id, "now", row.arg)
          n = n + 1
          local l = line(n)
          place(l, y, 10)
          l:SetHeight(ROW_H)
          l.name:SetFontObject("GameFontHighlightSmall")
          l.button:Hide()
          local stale = state == "stale"
          -- in combat: the game's value handed straight to the font string where it is one value (CS-9)
          local lv, fmt
          if stale and HC.ReadingLive then lv, fmt = HC:ReadingLive(id, row.arg) end
          if lv ~= nil then
            l.name:SetText(row.title)
            l.value:SetFormattedText(fmt, lv)
            l.value:SetTextColor(1, 1, 1)
          else
            l.name:SetText(stale and (row.title .. "  (in combat)") or row.title)
            l.value:SetText(text or "-")
            if stale then l.value:SetTextColor(0.5, 0.5, 0.5) else l.value:SetTextColor(1, 1, 1) end
          end
          l.tip, l.tipTitle = row.tip, row.title
          l.row = row
          l:Show()
          y = y - ROW_H
        end
      end
    end
  end
  for i = n + 1, #lines do lines[i]:Hide() end
  return n
end
ns.RefreshWindow = refresh

local function build(f)
  win = f
  local elapsed = 0
  -- while the window is open: twice a second (values are asked of the game, nothing is cached but the last read)
  f.tick = function(_, dt)
    elapsed = elapsed + (dt or 0)
    if elapsed < 0.5 then return end
    elapsed = 0
    refresh()
  end
end

HC:RegisterWindow(WINDOW, {
  title = "Character Stats", icon = "Interface\\Icons\\INV_Misc_Book_09",   -- (an icon tab on Hard Counters 0.2.1+)
  about = "Your character sheet as live numbers; switch a section on to count it.",   -- (the header's line, 0.4.0)
  width = WIDTH, height = HEIGHT, minWidth = WIDTH, minHeight = floor(HEIGHT),
  minSize = function() return WIDTH, floor(neededHeight()) end,
  build = build,
  onShow = function(f) f:SetScript("OnUpdate", f.tick); refresh() end,
  onHide = function(f) f:SetScript("OnUpdate", nil) end,
})

function ns.ToggleWindow() HC:ToggleWindow(WINDOW) end

if HC:Supports("slash") then
  HC:RegisterSlash("stats", function() ns.ToggleWindow() end, "the Character Stats window", "Character Stats")
end
-- luacheck: push no max line length

-- This tab's help and tour (Hard Counters' Help and Tab tour buttons): change them with the tab.
-- (a `false` step is one about a dormant section: left out)
local function present(t)
  local out = {}
  for i = 1, table.maxn(t) do if t[i] then out[#out + 1] = t[i] end end
  return out
end
if HC.RegisterWindowHelp then
  HC:RegisterWindowHelp(WINDOW, {
    what = "Character Stats is your character sheet as readings: attributes, melee, ranged, spell and healing, mana and health regeneration, defense and resistances, and what your armor, Defense and spell hit mean against your target, each one a number you can put on a board. Some readings are for boards only (a spell school of your choice, per-second regeneration, haste, the five-second rule): find them under + Tile.",
    can = {
      "Read every stat this character uses, section by section; stats your class has no use for are left out.",
      "{Turn on} a section that is off: its stats start reading, here and on your boards.",
      "Hover a stat for what it means and where the number comes from.",
      "Right-click a stat: Add tile... puts it on a board; Its tracker shows its section in the Explorer.",
    },
    effect = "A section that is on can go on any board (Overview, + Tile, or the ready-made class boards, one for each role a class can play). In combat the game hides some stats from addons: those grey out here with \"in combat\" and come back after the fight; most single values keep updating on boards.",
    tour = present({
      { title = "Sections", text = "The sheet is cut into sections: Attributes, Melee, Ranged, Spell, Defense, Resistances, Gear" .. (DORMANT["hcstats:target"] and "" or ", Against a target") .. ". Each is a tracker; one that is off shows {Turn on} instead of numbers." },
      not DORMANT["hcstats:target"] and { title = "Against a target", text = "Against a target shows each stat twice: against your target (with no enemy targeted, against one of your level, greyed \"no target\"; a healer's target's target counts) and against a boss. On a board, a tile can follow your target or keep one opponent: a level, a boss or a player." },
      { title = "From the sheet to your screen", text = "Every row here is a reading. To keep one in sight while you play, go to Overview, {+ Tile} on a board, and pick it under its section; or make your class board with New board..." },
    }),
  })
end
-- luacheck: pop
