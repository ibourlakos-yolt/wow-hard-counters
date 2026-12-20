-- The tutorial (the user, 2026-11-24; it replaces HC-74's one-page welcome window). A small window of steps, Back
-- and Next, that walks through Hard Counters where it is: the boards on screen (the first one flashes), a first
-- board for the character's class (one click makes it, from Character Stats' class presets: a menu of roles when the class has several), then the Hard Counters
-- window, opened by the tour on each of its tabs in turn (0.4.0: Boards, Explorer, Packs, Timeline (Stints then), Overview and Options,
-- the packs' tabs, Guide). Since 2026-11-25 nothing is on the HUD at a first setup: the boards step says so, the class-board step
-- puts that one board on screen (the player's click), and the Packs step is where a new player chooses packs.
-- It shows by itself once per account, at the first login that hasn't run it (`ns.globalSettings.tutorialSeen`,
-- set when it opens: closing it early counts), and again from the window's Grand tour button (0.4.0; "Tutorial"
-- before) and /hc tutorial. A new character on an account that has seen it gets HC-74's chat line.
-- DIALOG strata, like the New board dialog; Escape closes it. Everything it says at length is in the Guide tab.
-- (2026-12-18, Sword Coast step 6) The window is a K.Dialog on parchment: the step's title in the display face, its
-- text a K.Reader (a step is a list of blocks: paragraphs and bullets), Back and Next as plates. The step's own
-- button is a plate when it does the thing, a menu button when it opens a list (a class with several roles).
-- luacheck: no max line length (steps of prose: one sentence, one string)
local ADDON, ns = ...

local L, K = ns.L, ns.Kit
local format, max, min = string.format, math.max, math.min

local Tutorial = {}
ns.Tutorial = Tutorial
ns.Welcome = Tutorial                   -- (its name before the tour)

local GROUND = "parchment"             -- (a page you read)
local W, H, MAX_H = 440, 430, 640
local TOP, BOTTOM, CHROME = 40, 70, 36 -- inside the paper: above the text and below it; the panel frame's own
local HOME = { "CENTER", -140, 40 }                    -- left of the starter board (BoardModel.STARTER_POS)
local CLASS_POS = { "CENTER", -500, 40, "CENTER" }     -- the class board: left of the tour, in sight
local MAIN = "_main"

local f, step = nil, 1
local lit                               -- the board the tour is flashing
local made                              -- the board the tour made (its id)
local STEPS

local function BM() return ns.BoardModel end
local function Bo() return ns.Boards end
local NAME = K and K.Code("name", GROUND) or "|cffffd200"
local function gold(s) return NAME .. s .. "|r" end          -- (a control's name: the paper's name colour now)
-- A step's text as blocks for the reader: a string is a paragraph, "" a little air.
local function lines(...)
  local out = {}
  for i = 1, select("#", ...) do
    local b = select(i, ...)
    if b == "" then out[#out + 1] = { kind = "gap", h = 4 }
    elseif b then out[#out + 1] = b end
  end
  return out
end
local function bullet(s) return { kind = "item", text = s } end

--- Flash one board (whatever its rules hide), and stop flashing the one before.
local function light(id)
  local B = Bo()
  if not B then lit = nil; return end
  if lit and lit ~= id then B.Highlight(lit, false) end
  lit = id
  if id then B.Highlight(id, true, true) end              -- (full: the tour reveals a board not on the HUD too)
end

local function mainHost() return ns.Windows and ns.Windows.Host(MAIN) or nil end
local function mainShown() local m = mainHost(); return m and m:IsShown() and true or false end
local function hideMain() if mainShown() then ns.Windows.ShowMain(false) end end
local function showTab(id) return ns.Windows and ns.Windows.Show(id, true) or false end

--- The board the tour points at: the first one on screen, else the first.
local function firstBoard()
  local M = BM()
  if not (M and ns.charSettings) then return nil end
  local list = M.Store().list
  for _, b in ipairs(list) do if b.shown then return b end end
  return list[1]
end

--- This character's class boards among the presets (0.5.0: Character Stats registers one per class and role, 1 to
--- 4 for a class), in their order: { key, ... }.
function Tutorial.ClassPresets()
  local M = BM()
  local class = M and M.PlayerClass()
  local out = {}
  if not class then return out end
  for _, key in ipairs(M.PRESET_ORDER) do
    local p = M.PRESETS[key]
    if p.category == "class" and p.class == class then out[#out + 1] = key end
  end
  return out
end

--- (0.8.0) Does any class have a board (Character Stats is loaded), whether or not this character's class does?
function Tutorial.AnyClassPresets()
  local M = BM()
  if not M then return false end
  for _, key in ipairs(M.PRESET_ORDER) do
    local p = M.PRESETS[key]
    if p and p.category == "class" then return true end
  end
  return false
end

--- The first of them: key, preset; or nil.
function Tutorial.ClassPreset()
  local key = Tutorial.ClassPresets()[1]
  if not key then return nil end
  return key, BM().PRESETS[key]
end

--- The class board this character already has (the tour's own first): one made from any of its class presets, or
--- (0.5.0) from 0.4's class or schools board of its class, so a player from 0.4 is not told to make a second one.
local function classBoard()
  local M = BM()
  local b = made and M.Get(made) or nil
  if b then return b end
  local want = {}
  for _, key in ipairs(Tutorial.ClassPresets()) do want[key] = true end
  local class = M.PlayerClass()
  if class then
    want["hcstats:" .. class:lower()] = true
    want["hcstats:schools." .. class:lower()] = true
  end
  for _, x in ipairs(M.Store().list) do if x.preset and want[x.preset] then return x end end
  return nil
end

--- Make a class board (key; the first of this class's when nil), left of the tour, flashing. Returns it (nil
--- without a class preset).
function Tutorial.MakeClassBoard(key)
  key = key or Tutorial.ClassPreset()
  if not key then return nil end
  -- (2026-12-19, the user: a new player has "no other boards [on the HUD]; just the pocket one") made Only here: the
  -- tour flashes it where it would be, and its On HUD switch in the Boards tab puts it on screen
  local b = BM().Create(key, { shown = false })
  b.pos = ns.U.copy(CLASS_POS)
  made = b.id
  if Bo() then Bo().Created(b) end
  return b
end

---------------------------------------------------------------------------
-- The steps: { title, text() -> blocks, hud (the window out of the way), tab (the window, on this tab),
--   board() -> a board to flash, action() -> { text, func, menu (func opens a list on the button) } or nil }
---------------------------------------------------------------------------

local PACK_WORDS = {
  hcfarm = "where your gold came from and where it went, by day, week or month",
  hcstats = "your character sheet: stats, skills, professions and reputations, each stat ready to put on a board",
  hcdiag = "for finding problems: the log, live values and checks of the game's API",
}

local function packLines()
  local out = {}
  local Win = ns.Windows
  for _, id in ipairs(Win and Win.PackWindows() or {}) do
    local def = Win.Def(id)
    local words = PACK_WORDS[id:match("^([%w_]+):") or ""]
    out[#out + 1] = bullet(gold(def.title or id) .. (words and (": " .. L[words]) or ""))
  end
  return out
end

STEPS = {
  { title = L["Welcome to Hard Counters"],
    text = function()
      return lines(
        L["Hard Counters puts the numbers you care about on your screen: gold per hour, XP to level, what you loot, your stats."],
        "",
        L["Four words are all you need:"],
        bullet(format(L["A %s is one number, such as Gold in or Crit chance."], gold(L["reading"]))),
        bullet(format(L["A %s shows one reading your way: a number, a bar, a gauge."], gold(L["tile"]))),
        bullet(format(L["A %s is a small panel of tiles that stays on screen while you play."], gold(L["board"]))),
        bullet(format(L["The %s is where you find, make and change all of it."], gold(L["Hard Counters window"]))),
        "",
        format(L["This tutorial has %d short steps. Close it whenever you like: the Guide tab of the window keeps everything it says, and /hc tutorial starts it again."], #STEPS))
    end },

  { title = L["Boards: the numbers on your screen"], hud = true, board = firstBoard,
    text = function()
      local b = firstBoard()
      local first
      if not b then
        first = L["A board is a panel of tiles on your screen. This character has none yet: the next step makes one."]
      elseif b.shown then
        first = format(L["The flashing panel is a board, called %s. It is this character's own: every character has its own boards."], gold(b.name))
      else
        first = format(L["The flashing panel is a board, called %s. It is flashing for this tutorial only: a new board is not on your screen until you put it there (the Boards tab, its %s switch)."], gold(b.name), gold(L["On HUD"]))
      end
      local key = ns.Boards and ns.Boards.MoveKeyWord()
      return lines(
        first,
        "",
        L["On your screen a board is locked: clicks go through it to the world."],
        bullet(format(L["Hover a board: small tabs show above it. %s, above its left corner, drags it."], gold(L["Move"]))
          .. (key and (" " .. format(L["So does holding %s and dragging the board itself."], gold(key))) or "")),
        bullet(format(L["%s, above its right corner, opens it for changes; Done or Escape ends it. %s, beside it, takes the board off your HUD."], gold(L["Edit"]), gold(L["Hide"]))),
        bullet(format(L["%s on a number: how it is made, and the amounts behind it. The same works on the cards of the Boards tab, in the Explorer and on a pack's pages."], gold(((ns.Boards and ns.Boards.InfoKeyWord()) or "Alt") .. "+click"))),
        bullet(format(L["While editing, %s adds a tile, and a right-click on a tile changes it: total or per hour, number, bar or gauge, its size, this character or the whole account."], gold("[+]"))),
        bullet(L["The buttons on a board are its clock. Its tiles count since the clock started: pause it, reset it, or keep the stretch as a bookmark."]),
        bullet(L["A right-click on the name bar opens the board's menu: mini mode (one line), when it shows (combat, instances), what period it counts."]))
    end },

  { title = L["Your first board"], hud = true,
    board = function()
      return Tutorial.ClassPreset() and classBoard() or nil
    end,
    text = function()
      local keys = Tutorial.ClassPresets()
      if #keys == 0 then
        -- (0.8.0) Character Stats loaded, but no board for this class (Death Knight, Monk, Demon Hunter, Evoker)
        if Tutorial.AnyClassPresets() then
          return lines(
            L["Hard Counters has ready-made boards: two pockets (Apprentice's while levelling, Journeyman's at the level cap), Leveling and Farming for gold and XP, and with the Character Stats pack boards for the nine classes of the original game, one for each role it can play."],
            "",
            L["Character Stats has no board for your class yet. New board... lists the ready-made boards you do have, or starts an empty one; the Explorer has every stat to add to it."])
        end
        return lines(
          L["Hard Counters has ready-made boards: two pockets (Apprentice's while levelling, Journeyman's at the level cap), Leveling and Farming for gold and XP, and with the Character Stats pack boards for every class, one for each role it can play."],
          "",
          L["Character Stats isn't loaded on this character (the Packs tab turns it on), so there is no class board to offer. New board... lists the ready-made boards you do have, or starts an empty one."])
      end
      local b = classBoard()
      if b then
        return lines(
          format(L["This character has its class board: %s, flashing now. Its stats are live, and most keep updating in combat."], gold(b.name)),
          "",
          L["Try what the last step said: hover it, drag it by its Move tab, click Edit, right-click a tile."])
      end
      local names = {}
      for i, key in ipairs(keys) do names[i] = gold(BM().PRESETS[key].name) end
      return lines(
        format(L["Hard Counters has ready-made boards for every class, by role. For this character: %s."], table.concat(names, ", ")),
        "",
        #keys == 1 and format(L["The button below makes it in the Boards tab, Only here: your pocket stays the one board on your screen. It flashes where it would go; its %s switch in the Boards tab puts it there. It is yours to change: move it, drop tiles you don't want, add others."], gold(L["On HUD"]))
          or format(L["The button below asks which role, then makes that board in the Boards tab, Only here: your pocket stays the one board on your screen. It flashes where it would go; its %s switch in the Boards tab puts it there. It is yours to change: move it, drop tiles you don't want, add others."], gold(L["On HUD"])))
    end,
    action = function()
      local keys = Tutorial.ClassPresets()
      local B = Bo()
      if #keys == 0 then
        return { text = L["New board..."], func = function() if B then B.OpenNewBoard() end end }
      end
      local b = classBoard()
      if b then
        return { text = L["Show it"], func = function() if B then B.ShowNow(b.id, 8) end end }
      end
      local M = BM()
      if #keys == 1 then
        return { text = format(L["Make my %s board"], M.PRESETS[keys[1]].name), func = function() Tutorial.MakeClassBoard(keys[1]) end }
      end
      -- (0.5.0) several roles: a menu on the button, one entry per role ("Healer", "Tank", ...)
      return { text = format(L["Make my %s board..."], L[M.ClassWord(M.PlayerClass())]), menu = true,
        func = function(button)
          local items = {}
          for _, key in ipairs(keys) do
            local p = M.PRESETS[key]
            items[#items + 1] = { text = L[M.ROLE_WORD[p.role] or p.name], tip = p.tip and L[p.tip] or nil,
              func = function()
                Tutorial.MakeClassBoard(key)
                if f and f:IsShown() then Tutorial.Go(step) end
              end }
          end
          if ns.Menu then ns.Menu.Show(button, items) end
        end }
    end },

  -- (2026-12-19, the user) the two kinds of tab are boxed on the window, each in its colour: marks = true
  { title = L["The Hard Counters window"], tab = "boards", marks = true,
    text = function()
      return lines(
        format(L["This is the Hard Counters window. %s opens it; so do the minimap button and the game's AddOns menu. It has two kinds of tab, boxed on it now:"], gold("/hc")),
        "",
        bullet(format(L["%s the bookmark tabs down its right edge, Hard Counters' own: Boards, Explorer, Packs, Timeline, Guide and What's new. Hover one for its name."], gold(L["Gold box:"]))),
        bullet(format(L["%s the tabs along the bottom: Overview (where everything stands), the packs' own tabs, Options, Problems & Feedback, and Diagnostics when it is on."], gold(L["Blue box:"]))),
        bullet(L["Under the title, one line says what the open tab is for."]),
        bullet(format(L["At the top right, on every tab: %s. It has a page and a short tutorial for the open tab, this tutorial again, and the Guide."],
          gold(L["Help"]))),
        "",
        L["The next steps open each tab in turn. It opened on the first one: Boards."])
    end },

  { title = L["Boards: make them, choose what is on screen"], tab = "boards",
    text = function()
      return lines(
        L["The Boards tab shows each of your boards as a panel and each tile as a card with its number now. This is where boards and tiles are made; nothing goes on your screen until you say so."],
        "",
        bullet(format(L["%s (top right, or the panel at the end of the list) makes a board: ready-made, empty, or a copy."], gold(L["New board..."]))),
        bullet(format(L["%s on a board's panel adds a number to it: its tracker starts counting, with history."], gold(L["+ Tile"]))),
        bullet(format(L["The switch at its right is a box: ticked it says %s, empty %s. Click it to put that board on your screen, or take it off. It counts either way."], gold(L["On HUD"]), gold(L["Only here"]))),
        bullet(format(L["%s and %s work the board's clock, as on the board itself."], gold(L["Pause"]), gold(L["Reset"]))),
        bullet(L["Click a card for that tile's menu; click a board's name for every action of that board."]))
    end },

  { title = L["Explorer: everything, in one place"], tab = "explorer",
    text = function()
      return lines(
        L["The Explorer lists everything Hard Counters can count and show: your boards and tiles, the ready-made boards, every reading, the five displays, and the trackers that count them."],
        "",
        bullet(L["The list on the left is by kind: Boards, Tiles, Readings, Trackers, then your other characters. A + opens a kind; a row in the middle shows its details below, and what you can do with it along the bottom."]),
        bullet(format(L["%s (under Boards): start from one with New board from it..."], gold(L["Ready-made boards"]))),
        bullet(format(L["%s: every number by category, with Add tile...; %s: number, bar, gauge, odometer, mix."], gold(L["Readings"]), gold(L["Displays"]))),
        bullet(format(L["%s (under Readings): numbers we don't trust yet, off until you turn one on, each with why."], gold(L["Experimental"]))),
        bullet(format(L["%s: what is counted. Every tracker starts on; switch off the ones you don't want. Each says how much history it keeps and its size on disk."], gold(L["Trackers"]))),
        bullet(L["Hover a board's row: it shows where it is on screen (faintly, if it is not on your HUD)."]))
    end },

  { title = L["Packs: choose what you want"], tab = "packs",
    text = function()
      local chosen = ns.Packs and ns.Packs.Chosen()
      return lines(
        L["Packs are where the numbers come from: Farmer counts loot, vendor value, reputation and your fishing catch; Character Stats your stats; Traveler distance and speed. Gold and experience are built in."],
        "",
        bullet(L["Tick the packs you want: the game is told at once."]),
        bullet(format(L["When a pack has to be loaded or unloaded the tab shows %s: a few seconds, nothing is lost (/reload does the same)."], gold(L["Reload now"]))),
        bullet(L["A pack's numbers count as soon as it is loaded; placing one of its tiles starts daily history for that tracker. What you don't want counted you switch off in the Explorer, under Trackers."]),
        "",
        chosen and L["You have chosen your packs already; change your mind here any time."]
          or L["Do it now if you like: this window stays open, and the tutorial waits."])
    end },

  { title = L["Timeline: any span, after the fact"], tab = "timeline",
    text = function()
      return lines(
        L["Hard Counters draws a line at every login, dungeon door, level up, boss and more, and counts everything between them. Nothing to start, nothing to forget running."],
        "",
        bullet(format(L["%s and %s at the top pick any span: its numbers show at once. %s keeps it as a bookmark."], gold(L["From"]), gold(L["To"]), gold(L["Keep..."]))),
        bullet(L["On the left: your sessions, dungeon runs, boss fights, levels and laps, found by themselves (click one for its recap), and the lines themselves."]),
        bullet(L["Dungeons bookmark themselves as you leave; a board's menu keeps its clock's stretch (Bookmark this)."]),
        bullet(format(L["%s marks now (a line: a moment, nothing kept); %s keeps from your last line to now (a bookmark: a stretch, kept)."], gold("/hc line"), gold("/hc bookmark"))),
        bullet(L["Click a bookmark for its details below the list. A big number on a board compares itself with your bookmarks in the same zone."]))
    end },

  { title = L["Overview and Options, along the bottom"], tab = "overview",
    text = function()
      return lines(
        L["The Overview tab is where everything stands for this character: packs, trackers, boards and whether they are on your HUD, the dungeon run and your bookmarks, how much history is kept. Anything that needs a look is listed first, with the click that fixes it."],
        "",
        bullet(L["Options (along the bottom too) holds every setting: the window, boards, chat lines, history and storage, profiles. /hc options opens it."]),
        bullet(L["Options, History: how many bookmarks are kept, how long your lines are, how many days, hours and weeks of history, and when your day ends (midnight by default)."]))
    end },

  { title = L["The packs' tabs"],
    text = function()
      local packs = packLines()
      local out = { L["Packs add readings, and some add a tab of their own along the bottom of this window. On this character:"], "" }
      if #packs == 0 then out[#out + 1] = bullet(L["(none loaded: the Packs tab turns the packs on)"]) end
      for _, s in ipairs(packs) do out[#out + 1] = s end
      out[#out + 1] = ""
      out[#out + 1] = L["Farmer counts loot, vendor value, reputation and your fishing catch; Character Stats your stats; Traveler distance and speed. A pack with no tab still adds its numbers to the Explorer and its ready-made boards to New board..."]
      out[#out + 1] = ""
      out[#out + 1] = L["Don't want one? Untick it in the Packs tab. Options: the Tab labels choice (icon, title or both)."]
      return lines(unpack(out))
    end },

  -- (2026-12-19, the user: "the end of full tutorial should land on the boards panel, rather than the guide")
  { title = L["Back to your boards"], tab = "boards",
    text = function()
      return lines(
        L["That's the tutorial. It ends where you will spend your time: the Boards tab. The Guide tab, down the right edge, has what the tutorial said and more: the concepts, boards and tiles in depth, history, the timeline, the packs, every /hc command, how to tell us what broke or how it plays, and where pack authors start."],
        "",
        bullet(format(L["%s, at the top of this window on every tab: %s starts this tutorial again (so does %s); the two above it are about the open tab only, its help page and its own short tutorial."], gold(L["Help"]), gold(L["Full tutorial"]), gold("/hc tutorial"))),
        bullet(format(L["%s, the last tab down the right edge, says what changed in each version (also %s)."], gold(L["What's new"]), gold("/hc news"))),
        bullet(format(L["%s lists every command. When something breaks, or you have something to tell us, the %s tab along the bottom (or %s) has a report to paste and the address of our feedback site."], gold("/hc help"), gold(L["Problems & Feedback"]), gold("/hc report"))),
        "",
        L["Now play: your boards count while you do."])
    end },
}

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

--- Beside the Hard Counters window while it is open, else left of the starter board; left alone once dragged.
local function place()
  if f.moved then return end
  f:ClearAllPoints()
  local m = mainShown() and mainHost()
  if m then f:SetPoint("TOPRIGHT", m, "TOPLEFT", -6, 0)
  else f:SetPoint(HOME[1], UIParent, HOME[1], HOME[2], HOME[3]) end
end

-- as tall as the step's text needs, never shorter than H; past MAX_H the text scrolls
local function fit()
  if not (f and f:IsShown()) then return end
  local th = f.body:Layout()
  f:SetHeight(max(H, min(MAX_H, th + TOP + BOTTOM + CHROME)))
  f.body:Layout()
end

local function render()
  local s = STEPS[step]
  if s.tab then showTab(s.tab) elseif s.hud then hideMain() end
  f.marked = s.marks and true or false
  if ns.Windows and ns.Windows.MarkTabs then ns.Windows.MarkTabs(nil, f.marked) end
  light(s.board and (s.board() or {}).id or nil)
  f.head:SetText(s.title)
  f.body:SetBlocks(s.text())
  f.count:SetText(format(L["Step %d of %d"], step, #STEPS))
  f.back:SetUsable(step > 1)
  f.next:SetText(step == #STEPS and L["Finish"] or L["Next"])
  local a = s.action and s.action() or nil
  f.plate:Hide()
  f.pick:Hide()
  f.act = (a and a.menu) and f.pick or f.plate              -- (a list on the button: a menu button, not a plate)
  if a then
    f.act:SetText(a.text)
    f.act:Show()
    f.actFunc = a.func
  end
  fit()
  C_Timer.After(0, fit)                                        -- (once the frame has its size)
  place()
  f:Raise()
end

local function build()
  f = K.Dialog("HardCountersTutorial", { width = W, height = H, ground = GROUND, title = L["Hard Counters: tutorial"] })
  local p, M = f.inside, K.M
  f.head = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  K.Face(f.head, "mid", GROUND)
  f.head:SetTextColor(K.Color("heading", GROUND))
  f.head:SetPoint("TOPLEFT", p, "TOPLEFT", M.margin + 2, -M.margin)
  f.head:SetPoint("TOPRIGHT", p, "TOPRIGHT", -M.margin, -M.margin)
  f.head:SetJustifyH("LEFT")
  f.head:SetWordWrap(false)
  f.body = K.Reader(p, { ground = GROUND })                   -- (GetText: the step's text, a block a line)
  f.body:SetPoint("TOPLEFT", p, "TOPLEFT", M.margin, -TOP)
  f.body:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -M.margin + 4, BOTTOM)
  -- the step's own button: a step may do something (a plate) or open a list on it (a menu button)
  local function act(self)
    if f.actFunc then f.actFunc(self) end
    render()                                                   -- (the step's text and button follow what it did)
  end
  f.plate = K.Action(p, "", function() return { title = f.plate:GetText(),
    text = L["Does what this step describes; the tutorial stays open."] } end, act, { ground = GROUND })
  f.plate:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", M.margin, M.margin + 20)
  f.pick = K.MenuButton(p, "", function() return { title = f.pick:GetText(), kind = L["Menu"],
    text = L["Asks which one first, then does what this step describes; the tutorial stays open."],
    click = L["Click: the list."] } end, act, { ground = GROUND, fit = true })
  f.pick:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", M.margin, M.margin + 20)
  f.act = f.plate
  f.count = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  K.Face(f.count, "body", GROUND)
  f.count:SetTextColor(K.Color("faint", GROUND))
  f.count:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", M.margin + 2, M.margin)
  f.next = K.Action(p, L["Next"], function() return { title = f.next:GetText(),
    text = L["The next step of the tutorial (Finish closes it; /hc tutorial starts it again)."] } end,
    function() Tutorial.Go(step + 1) end, { ground = GROUND, width = 90 })
  f.next:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -M.margin, M.margin)
  f.back = K.Action(p, L["Back"], function() return { title = L["Back"], text = L["The step before."] } end,
    function() Tutorial.Go(step - 1) end, { ground = GROUND, width = 80 })
  f.back:SetPoint("RIGHT", f.next, "LEFT", -M.gap, 0)
  -- (hidden above before this is set: closing stops the flashing, and never runs at build)
  f:SetScript("OnHide", function()
    light(nil)
    f.marked = false
    if ns.Windows and ns.Windows.MarkTabs then ns.Windows.MarkTabs(nil, false) end
  end)
end
--- Show step n (past the last one: the tour ends).
function Tutorial.Go(n)
  if not K then return end                                     -- (Kit.lua not read yet: a full restart of the game)
  if not f then build() end
  if n > #STEPS then f:Hide(); return end
  step = max(1, n)
  f:Show()
  render()
end

--- Start the tour (step 1, or n). The window's Grand tour button, /hc tutorial.
function Tutorial.Show(n)
  if not K then return nil end                                 -- (not seen, then: it shows after the restart)
  if ns.globalSettings then ns.globalSettings.tutorialSeen = true end
  Tutorial.Go(n or 1)
  return f
end

function Tutorial.Hide() if f then f:Hide() end end
function Tutorial.Step() return step, #STEPS end
function Tutorial.Steps() return STEPS end

--- After a login: the account's first login that hasn't run the tour gets it (a character Hard Counters already
--- knew too: the tour is newer than they are). After that a new character (M.Seed set boards.welcome; it starts
--- with no board, 0.4.0) gets a chat line saying where boards are made. Returns "window", "line", "later" (in combat: asked again shortly) or nil.
function Tutorial.Check()
  local M = BM()
  if not (M and ns.charSettings) then return nil end
  M.Seed()
  local G = ns.globalSettings or {}
  if not G.tutorialSeen then
    if ns.wow and ns.wow.inCombat and ns.wow.inCombat() then
      C_Timer.After(10, function() Tutorial.Check() end)
      return "later"
    end
    M.Store().welcome = nil
    G.introSeen = true                  -- (HC-74's flag, for a build before the tour)
    Tutorial.Show(1)
    return "window"
  end
  local B = M.Store()
  if not B.welcome then return nil end
  B.welcome = nil
  -- (2026-12-04) one piece of the login line
  if ns.LoginNews then ns.LoginNews(L["your pocket board is on your screen; more boards: /hc, Boards, New board..."]) end
  return "line"
end

ns.On("PLAYER_ENTERING_WORLD", function()
  if not ns.ready then return end
  -- after the loading screen, so it isn't lost behind it
  C_Timer.After(2, function() Tutorial.Check() end)
end, "Welcome")

-- (0.5.0) /hc tutorial <tab>: that tab's own tutorial; no name: the full one
ns.AddSlash("tutorial", function(rest)
  if rest and rest:match("%S") and ns.Help and ns.Help.TutorialByName then ns.Help.TutorialByName(rest); return end
  Tutorial.Show(1)
end, L["the full tutorial of Hard Counters: boards, the window and its tabs, your first board (/hc tutorial <tab>: one tab's)"])
ns.AddSlash("welcome", function() Tutorial.Show(1) end)        -- (its name in 0.2.2; not listed)
ns.TutorialFrame = function() return f end                     -- (tests)
