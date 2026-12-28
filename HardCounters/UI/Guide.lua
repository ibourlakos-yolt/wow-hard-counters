-- The Guide tab (the user, 2026-11-24): the manual inside the game, a tab at the foot of the window's list. Pages down
-- the left (Start here, Concepts, Boards, Tiles, The window, Trackers and history, Timeline, Packs, Commands, Problems
-- & Feedback, For addon authors), the chosen page's text on the right in a scroll frame of its own. (0.4.0: its Run the tutorial
-- button went; the window's Help button, its Full tutorial, is on every tab.) The Commands page is built from the live /hc
-- registry (ns.SlashList), so a pack's commands are listed with the pack's name; the Packs page names the packs loaded now. /hc guide [page] opens it.
-- (2026-12-18, Sword Coast step 5) On parchment, drawn with the kit (UI/Kit.lua): the pages are vertical tabs, the
-- text a K.Reader. A page is a list of blocks (a title and headings in the display face, paragraphs, bullets,
-- lines of code); a control's name inside a sentence is in the paper's name colour.
-- luacheck: no max line length (pages of prose: one sentence, one string)
local ADDON, ns = ...

local HC, L, Wd, K = ns.HC, ns.L, ns.Widgets, ns.Kit
local format = string.format

local ID = "guide"
local GROUND = "parchment"                       -- (a page you read)
local LEFT_W = 170
local REPO = "github.com/ibourlakos-yolt/wow-hard-counters"

local content, current
local Guide = {}
ns.Guide = Guide

local NAME, FAINT = K and K.Code("name", GROUND) or "|cffffd200", K and K.Code("faint", GROUND) or "|cff909090"
local function named(s) return NAME .. s .. "|r" end       -- a control's name, a command, a word being defined
local function faint(s) return FAINT .. s .. "|r" end
local function title(s) return { kind = "title", text = s } end
local function head(s) return { kind = "head", text = s } end
local function item(s) return { kind = "item", text = s } end
local function code(s) return { kind = "code", text = s } end
local function term(word, text) return item(named(word) .. ": " .. text) end
-- A page's blocks for the reader: a string is a paragraph, "" a little air, and a `false` entry is left out (a
-- part of a page about a dormant feature, HC-103).
local function join(t)
  local out = {}
  for i = 1, table.maxn(t) do
    local b = t[i]
    if b == "" then out[#out + 1] = { kind = "gap", h = 4 }
    elseif b then out[#out + 1] = b end
  end
  return out
end

---------------------------------------------------------------------------
-- The pages. Each text() is called when the page is shown: lists (commands, packs) are live.
---------------------------------------------------------------------------

local function commandLines()
  local out = { item(named("/hc") .. " - " .. L["open the Hard Counters window"] .. " " .. faint(L["(/hardcounters is the same command)"])) }
  for _, c in ipairs(ns.SlashList and ns.SlashList() or {}) do
    -- (a help line's "|" between choices would start an escape code in a font string: doubled, it draws as one)
    local help = c.help:gsub("|", "||")
    out[#out + 1] = item(named("/hc " .. c.name) .. " - " .. help .. (c.owner and ("  " .. faint("(" .. c.owner .. ")")) or ""))
  end
  out[#out + 1] = item(named("/hc help") .. " - " .. L["this list, in the chat window"])
  return out
end

local PACK_WORDS = {
  hc = "Gold in and out (by source, if you like), net gold, gold owned, XP gained, XP this level, rested XP, time to level, Journey's End (the time to the level cap), your level. Always on. The Apprentice's pocket (levelling), the Journeyman's pocket (at the level cap), Leveling and Farming boards.",
  hcfarm = "What you farm: the money Ledger by source, items looted (all, or one item) and what they are worth at a vendor and at auction, your take (coin, quest gold and loot together), your best drop, reputation gained (all, or one faction), In bags: an item, Standing progress: a faction, what you fish (each catch, its share, the fish in your bags, your casts, the ones that got away, the catch rate and the wait for a bite), and every other profession: what each herb, vein or beast gave you, what you make, your gathers and crafts, skill-ups, the skill-up rate, the time to your skill cap and the recipes that still give skill. A board for each profession: the Fishing basket, Herb satchel, Ore cart, Hide bundle, Alembic, Anvil, Enchanter's pouch, Workbench, Tanning rack, Loom, Cookpot and Field kit.",
  hcstats = "Your character sheet, three pages of it: attributes, melee, ranged, spell and defense stats, weapon damage, speed and skills, resistances, what you wear, professions, proficiencies and reputations. Every stat is a reading for your boards, a profession's skill too. A board for each class and role.",
  hctravel = "How you travel: distance on foot, mounted, swimming, by flight and by boat, time moving, average and top speed, speed now, jumps, falls, corpse runs, flights. The Trip and Flight log boards.",
}

local function packLines()
  local out = {}
  for _, name in ipairs(ns.packOrder or {}) do
    if not ns.IsDormant(name) then                                 -- (HC-103)
      local pk = ns.packs[name]
      local words = PACK_WORDS[pk.namespace or ""]
      out[#out + 1] = term(tostring(pk.title or name), words and L[words] or L["a pack by another author"])
    end
  end
  if #out == 0 then out[1] = item(faint(L["(no pack has registered yet)"])) end
  return out
end

local function add(out, t) for _, s in ipairs(t) do out[#out + 1] = s end end

local PAGES = {
  { key = "start", title = L["Start here"], text = function()
    return join({
      title(L["Hard Counters"]),
      L["Put any number you care about on your screen: gold per hour, XP to level, how many of an item you have looted, your reputation toward the next standing, your crit chance. Pick it, put it on a board, done. History, records and rates are there when you want them and out of the way when you don't."],
      head(L["New here?"]),
      format(L["%s (top right of this window, on every tab) has the %s: the boards on your screen, a first board for your class, then this window tab by tab. It showed by itself the first time you logged in with it."], named(L["Help"]), named(L["Full tutorial"])),
      head(L["In a hurry"]),
      item(format(L["%s opens this window. So do the minimap button and the game's AddOns menu."], named("/hc"))),
      item(L["Boards tab: New board... makes a board and puts it on your screen, + Tile on it adds a number (and starts its tracker, with history), its On HUD switch takes it off or puts it back."]),
      item(L["Hover a board on screen: Edit above its right corner changes it, Move above its left corner drags it."]),
      item(L["Packs tab: tick the packs you want, then reload."]),
      item(L["Explorer tab: every board, tile, reading and tracker, by kind on the left (a + opens one); pick one and act on it below."]),
      item(L["Overview tab (at the top of the list down the left): where everything stands, and what needs a look."]),
      head(L["Good to know"]),
      item(L["Found a bug, or something felt off? Tell us: the Problems & Feedback page of this Guide says how, in a minute."]),
      item(L["Nothing leaves your computer: addons have no network access. The Problems & Feedback tab (at the foot of the list, or /hc report) only shows text for you to copy. It lists what it holds; your class and your addon list are in it unless you untick them, your character's name and realm only if you tick the box."]),
      item(L["In combat the game hides many character stats from addons. Single-value stats keep updating; the rest show their last value, marked in combat, until the fight ends."]),
      item(L["Auction prices come from the auction addons you run (Auctionator, TradeSkillMaster and others): Hard Counters scans nothing itself. With several, their prices are blended and the freshest counts most; Options, General, Auction prices from can name one to use alone. An item is valued at the price it had when you looted it, and \"~\" before a number marks an estimate."]),
      item(L["This is a pilot release, experimental: not everything in it has been played in game yet, and players help test it. Until 1.0.0 every version is a pilot. A pilot keeps your saved data; if a version ever has to reset it, its changelog (What's new, in the Help menu, or /hc news) says so."]),
    })
  end },

  { key = "concepts", title = L["Concepts"], text = function()
    return join({
      title(L["The words Hard Counters uses"]),
      term(L["Reading"], L["one number Hard Counters can show: Gold in, XP gained, Items looted, Crit chance, Distance travelled."]),
      term(L["Tile"], L["one reading shown your way. You choose its period, how it is worked out and how it looks."]),
      term(L["Board"], L["a panel of tiles on your screen (a HUD). You can have as many as you like; each character has its own."]),
      term(L["Tracker"], L["a group of readings that is counted together and can be switched off together: Gold, Experience, Loot, Reputation..."]),
      term(L["History"], L["what a tracker keeps between sessions, when you turn it on: totals by day, week, month and for ever."]),
      term(L["Line"], L["a moment on your timeline: Hard Counters draws one at every login, dungeon door, level up, boss and more; you can draw your own."]),
      term(L["Span"], L["the time between two lines. Everything counted in it adds up, after the fact: nothing to start first."]),
      term(L["Bookmark"], L["a span you kept, with its numbers: a dungeon visit, a board's timer, a span you picked. Lines expire; bookmarks don't."]),
      term(L["Pack"], L["an addon that gives Hard Counters more readings: Farmer, Character Stats, Traveler, or someone else's."]),
      head(L["A tile's period (Scope)"]),
      term(L["The board's timer"], L["since the board's clock was started or reset. The default: pause it for a break, reset it for a new start."]),
      term(L["The run"], L["the dungeon run: from a dungeon's door to the way out, then the last run until the next one. Nothing to start."]),
      term(L["Session"], L["since you logged in."]),
      term(L["Fight, pull"], L["the fight going on, then the last fight; the pull runs from a fight's start to the next one, so the loot after it counts too. Nothing to start: Hard Counters marks every fight."]),
      term(L["Today, this week, this month, this year, lifetime"], L["calendar periods. They need the tracker's history on. One item, one route or one kind in one zone is kept by week, not by day: its tile says so for today."]),
      term(L["Now"], L["a value that just is, such as your level, your gold or a stat. A reading that has only one period, as a stat does, shows no period on its tile and has no Scope in its menu."]),
      head(L["How it is worked out (Show as)"]),
      term(L["Total"], L["everything counted over the period."]),
      term(L["Change"], L["for a level such as your gold: how much it went up or down over the period (+12g this session)."]),
      term(L["Per hour"], L["the total divided by your active hours in the period. Time away from the keyboard doesn't count."]),
      term(L["Recent"], L["your pace now, per hour: the last few minutes count most."]),
      term(L["Trend"], L["your pace now against your average over the period: faster, slower or on pace."]),
      term(L["Time to target"], L["how long until you reach the target at your pace over the period; \"pace now\" uses your recent pace. Time to level is XP gained shown this way."]),
      head(L["How it looks (Display, Size)"]),
      term(L["Number"], L["the number itself: Big (with a small graph of the last minutes), Big half width, Medium half width, Line or Line half width."]),
      term(L["Bar, Gauge"], L["filling toward a target: the next level, a skill's cap, or a target you type."]),
      term(L["Pace dial"], L["a gauge shown as Trend needs no target: on pace at the top, green to the right when you are faster, red to the left when slower."]),
      term(L["Odometer, Mix"], L["rolling digits for a total; one bar split by kind (gold by source, say)."]),
    })
  end },

  { key = "boards", title = L["Boards"], text = function()
    return join({
      title(L["Boards: the panels on your screen"]),
      L["A new board goes on your HUD, in a free spot where there is one: not over another board, this window or the game's own frames (unit frames, minimap, action bars, chat, quest tracker), and inside the screen. Untick Put it on my HUD in the New board dialog to keep it Only here, in the Boards tab. Its On HUD switch there, or /hc board <name>, puts it up or takes it off at any time. On the HUD it is locked while you play: it is text, and clicks go through it to the world. Only its clock's buttons take clicks."],
      head(L["Moving a board"]),
      item(L["Hover it: a Move tab shows above its left corner. Drag that tab and the board follows."]),
      item(L["Or hold Ctrl and drag the board itself. Options, Boards: choose Shift or Alt instead, or switch the key off."]),
      head(L["Changing a board"]),
      item(L["Hover it and click the gold Edit tab above its right corner (not in combat). Done on its name bar, or Escape, ends it."]),
      item(L["A fight doesn't end it: keep moving and changing the board. In a fight Escape is the game's; Done ends it."]),
      item(L["Hide, beside Edit, takes the board off your HUD; it keeps counting, and the Boards tab puts it back."]),
      item(L["Alt+click a number, on the HUD, on a card in the Boards tab, on a tile or a reading in the Explorer, or on a stat of a pack's page (the character sheet): a tooltip says how it is made (what it counts, over when, how it is worked out, anything estimated), and under it where it comes from: the amounts it adds up from, what is taken off, the active time a rate is over. Any other click closes it. Options, Boards: another key, or off."]),
      item(L["/hc edit edits every board at once. So does ctrl-click on the minimap button, and opening the game's own Edit Mode."]),
      item(L["While editing: drag the name bar to move it, drag its side grip for the width, [+] to add a tile, right-click a tile to change it. A folded board shows in full while it is edited."]),
      item(L["Right-click the name bar, or a folded board, for the board's menu: its clock, View and Scope, Appearance and Behaviour, Edit in a form..., Edit on screen, + Tile, Rename..., On HUD, Show now, Reset position, Move in the list, Duplicate, Save as preset, Delete board."]),
      item(L["A board and a tile each have one menu, the same wherever you open it: on your HUD, in the Boards tab (a click on a board's name or on a tile's card) and in the Explorer (a right-click on its row)."]),
      head(L["Quick edit, or a form"]),
      item(L["A right-click menu changes one thing at a time. Edit in a form... in it opens a window with every setting on tabs: Board, Value, Appearance and Behaviour for a board, Value and Appearance for a tile. Each change is made at once; Close closes it."]),
      item(L["The Boards tab has it too (under a card's Edit, and in a board's menu), and so does the Explorer (under a tile's Edit..., and a board's More...)."]),
      head(L["The board is the clock"]),
      item(L["Every board has one timer, and its tiles count over it. Its buttons start and pause it; the board's menu also has Stop, Reset and Bookmark this. The Boards tab has Pause and Reset too."]),
      item(L["Reset starts from zero. If there was real play since the last start, it is kept as a bookmark first."]),
      item(L["The timer survives a logout: a board carries on where it stopped."]),
      item(L["Want one tile on a clock of its own? Its menu, Move..., Move to, New board. Copy to board puts a copy (same settings) on another board, or a new one, and leaves the original where it is."]),
      item(L["A board can count another period instead (its menu, Scope): the run, this session, the fight, today, this week... The header then says which, and the clock's buttons go. On the run it names the dungeon and shows the run's clock: a Dungeon board shows each dungeon as you go, then the last one."]),
      head(L["When a board shows"]),
      item(L["Its menu, Behaviour: In combat (show, fade or hide), In instances (show or hide), Only during a dungeon run, Faded until the mouse is over it."]),
      item(format(L["%s puts one on your HUD or takes it off, from the chat line."], named("/hc board <name>"))),
      head(L["Three views (its menu, View)"]),
      term(L["Full board"], L["every tile, under the board's header."]),
      term(L["Synopsis (one line)"], L["its main number and its clock on one line. Hover it to see the whole board; click it to pause or start its clock; right-click it for its menu."]),
      term(L["Minified (name only)"], L["only the board's name. Hover it to see the whole board; click it to open it up; right-click it for its menu."]),
      item(format(L["%s goes to the next of the three and says which."], named("/hc board mini <n>"))),
      head(L["How a board looks (its menu, Appearance)"]),
      item(L["Name colour, Number colour and Background each take a colour of their own: a named one, or Custom... for the game's colour picker with its opacity bar. Edit in a form... also has a field for a colour's code: #rrggbb, or eight digits with the opacity."]),
      item(L["A tile can have its own name colour and number colour (its menu); left alone, it takes the board's. Grey, green and red still mean off, up and down."]),
      item(L["Opacity (20 to 100 %), Background opacity (0 to 100 %) and Scale (50 to 200 %) are sliders: drag one, turn the mouse wheel over it, or type a number and press Enter."]),
      item(L["Reset look puts back the opacity, the colours and the scale a new board has."]),
      head(L["More boards"]),
      item(L["New board... (the Boards tab, a right-click on Boards in the Explorer or on the minimap button, /hc board new) starts from a ready-made board, an empty one, or a copy. Put it on my HUD is ticked there: untick it to keep the board off your screen."]),
      item(L["Ready-made boards come grouped: Activity (Apprentice's and Journeyman's pockets, Leveling, Farming, Trip...; with Farmer, the Auction block for what your loot is worth at auction), Your class, Other classes, Your professions (with Farmer: a board for each one you have, from the Herb satchel to the Fishing basket), Other professions."]),
      item(L["A board you like can be saved as a preset of your own (Explorer tab, a board, More...), to make others from, on any character."]),
      item(L["Each character has its own boards. Explorer tab, the other character's name at the bottom of its own list: copy one over."]),
      head(L["Lost a board?"]),
      item(L["Explorer tab, Boards: hover its row and it shows on screen (faintly if it is not on your HUD). Show now shows it whatever its rules; Reset position brings it back to the centre. The Overview tab lists a board that seems lost."]),
    })
  end },

  { key = "tiles", title = L["Tiles"], text = function()
    return join({
      title(L["Tiles: one number each"]),
      L["Add one with a board's [+] (while editing), or from the Explorer (Readings, Add tile...). The tile's tracker starts counting, with daily history. With the Farmer pack you can also drag an item from your bags onto a board to count it."],
      head(L["A tile's menu (right-click it while editing; on a card in the Boards tab it is under Edit)"]),
      item(L["Edit in a form..., at the top, opens the same settings in a window, on the tabs Value and Appearance. The menu has them in two groups with those names."]),
      head(L["Value"]),
      term(L["What it counts"], L["some readings take a choice: which sources of gold, which item, which faction, which school, which weapon skill."]),
      term(L["Counts"], L["this character, or the whole account."]),
      term(L["Units"], L["for readings that have two, such as a speed in yards a second or as a percentage of run speed."]),
      term(L["Scope"], L["its period: follow the board, or one of its own. A reading with only one period has none to choose: a stat's tile reads Strength, with no \"now\" after it."]),
      term(L["Show as"], L["Total, Per hour, Recent, Trend or Time to target; Change for a level such as your gold."]),
      term(L["Target"], L["a goal for the tile (Set a target...): a bar or a gauge fills toward it, Time to target counts down to it."]),
      head(L["Appearance"]),
      term(L["Rename"], L["its own name."]),
      term(L["Display"], L["Number, Bar, Gauge, Odometer or Mix. A bar or a gauge asks for a target if the reading has none; a gauge shown as Trend is a pace dial and needs none."]),
      term(L["Size"], L["Big, Big half width, Medium half width, Line or Line half width. Half-width tiles next to each other share a row."]),
      term(L["Name colour, Number colour"], L["the tile's own colours: a named one or Custom..., else the board's."]),
      term(L["Trend badge"], L["a small arrow and words on a big per-hour tile: faster, slower, on pace."]),
      head(L["A tile about one item"]),
      item(L["With the Farmer pack, Items looted, In bags and AH price can be about one item. + Tile and Add tile ask which in a small window before they add the tile, and so does Showing in the tile's menu later."]),
      item(L["Type its name or its item id. Up to 8 suggestions show under the field, from what you looted, carry or wear. The first match is lit as you type and Enter takes it. Down, Up or Tab go to another. A click on a suggestion picks it at once."]),
      item(L["Or drag an item from your bags onto the square or the window, or Shift-click one anywhere while the window is open: your bags, a chat link, the auction house. It shows at the top first. Track it or Enter picks it."]),
      item(L["Any item, for Items looted, counts all items together. Cancel or Escape closes the window and changes nothing."]),
      item(L["The game cannot search every item by part of its name, so the suggestions are only your own items. Any other item comes in by Shift-click, by dropping it, or by its id."]),
      item(L["With a chat box open, a Shift-click goes to chat and the window leaves it alone. With the auction house open, its search box is filled too."]),
      head(L["Its place"]),
      term(L["Move..., Copy to board"], L["its place (to the top, up, down, to the bottom) or another board; a copy on any board."]),
      item(L["A choice the tile can't take is greyed in its menu, with the reason (Recent needs the timer, the run, the session or a fight, for one)."]),
      head(L["Reading a tile"]),
      item(L["A per-hour number is grey until about five active minutes have passed: before that, one drop swings it. Under a minute it shows a dash."]),
      item(L["A greyed stat marked in combat is its value from before the fight: the game hides it until the fight ends."]),
      item(L["n/a means the reading doesn't apply to this character (a mana stat on a warrior)."]),
      item(L["A few readings are experimental: we don't trust their number yet. They are off until you turn one on (Explorer, Readings, Experimental, which says why). A tile of one that is off stays saved on its board and isn't drawn."]),
      item(L["(since 14:02) after an item or a faction means it was first counted then, later than the board's period began."]),
      item(L["~ before a number means part of it is estimated (a value at auction prices; Traveler's distance inside a dungeon, where the game gives no position). Alt+click says more."]),
      item(L["\"as of 2 h ago\" after a tile's name means a level read at an earlier login and not seen since."]),
      head(L["Other things a board can hold"]),
      item(L["Heading: a line of text to group tiles."]),
      head(L["Off the screen"]),
      item(L["Every tile is on a board, but not every tile has to be on your screen. A tile's menu has On HUD: unticked, the tile stays on its board in the window, still counting. A whole board can be kept off your HUD the same way: On HUD in its menu, or its switch in the Boards tab."]),
    })
  end },

  { key = "window", title = L["The window"], text = function()
    local packs = {}
    local Win = ns.Windows
    for _, id in ipairs(Win.PackWindows()) do packs[#packs + 1] = Win.Def(id).title or id end
    return join({
      title(L["The Hard Counters window"]),
      format(L["%s, the minimap button and the game's AddOns menu open it. It is one window, its tabs in a list down the left; Escape closes it, its title bar drags it."], named("/hc")),
      item(L["Tab labels (Options, Windows, or a right-click on a tab): icon and title, title only, or icon only. With icons only the list and the window get narrower; hover a tab for its name."]),
      head(L["At the top of the list"]),
      term(L["Overview"], L["where everything stands for this character, and what needs a look."]),
      term(L["Boards"], L["your boards as panels, their tiles as cards with their numbers now. Make boards and tiles here; put them on or off your HUD; pause or reset their clocks."]),
      term(L["Explorer"], L["everything in one place: boards, tiles, ready-made boards, readings, displays, trackers and their history, other characters' boards."]),
      term(L["Timeline"], L["your lines, any span between two of them, and the bookmarks you kept, newest first. Click one for its details."]),
      head(L["From your packs"]),
      #packs > 0 and item(format(L["Here now: %s."], table.concat(packs, ", "))) or item(faint(L["(none loaded)"])),
      head(L["At the foot of the list"]),
      term(L["Packs"], L["choose the packs you want."]),
      term(L["Options"], L["every setting (also /hc options)."]),
      term(L["Guide"], L["this."]),
      term(L["Problems & Feedback"], L["the report to copy when something breaks, with what is in it, and the address of our feedback site (also /hc report)."]),
      term(L["Diagnostics"], L["a console for finding problems, listed here when it is on."]),
      head(L["The top of the window"]),
      item(L["Under the title, one line says what the open tab is for."]),
      item(L["Help, at the top right, opens a list: Help for the open tab (one page: what it is, what you can do there, how it changes your play), Tutorial for the open tab (a few steps through it alone), the Full tutorial of all of Hard Counters, this Guide and What's new. /hc tutorial <tab> starts a tab's tutorial from chat."]),
      item(L["What's new says what changed in each version, newest first. It is in the Help menu; /hc news opens it too, and so does the link on the Overview's top line. After an update the login line says so, once."]),
      item(L["Ctrl+K puts the cursor in the open tab's search box (Options, Windows, turns it off; in combat the key stays the game's)."]),
      item(L["While your character moves, the window is seen through, as the game's map is, so you see where you are going, even with the pointer over it. Standing still brings it back (Options, Windows turns it off or sets how far it fades)."]),
      item(L["A window that opens from another takes its look: a menu, a Help page or a note is on paper over a paper tab, dark brown over a list, dark and seen through over a board on your screen."]),
      head(L["Buttons and switches"]),
      item(L["Controls tell you what they are by their shape. A filled plate does something (Select all, Turn on all). A box with a label is a switch or a tick: a tick in it is on, an empty box is off. A small square beside a word is a lamp, for a state you can only read: lit green is on, hollow is off. A field with a small arrow opens a list. Joined tabs switch a page, the open one filled. Underlined words ending in \194\187 take you to another tab."]),
      item(L["Every control says what it is when you point at it: its name in white, what it is in gold, what a click does in green."]),
      head(L["The minimap button"]),
      item(L["Click: this window. Shift-click: all your boards on or off the HUD. Ctrl-click: edit every board. Right-click: New board..., the Boards, Explorer and Overview tabs, Mark in timeline, the Timeline tab, Options. Its tooltip is live: your session, the dungeon run, your boards' numbers; hold Shift for all of them."]),
      item(format(L["%s shows or hides the button. The AddOns menu entry is always there."], named("/hc minimap"))),
      item(L["Titan Panel, ElvUI and other data broker bars get a Hard Counters feed with the same clicks."]),
      head(L["Options"]),
      item(format(L["%s opens the Options tab (also the game's options under AddOns): what This week means, the data broker feed, recording dungeons, boards, tab labels, the window's scale, what Hard Counters says in chat (the login line, the chat window, first-time hints), history and storage, when the day ends, profiles."], named("/hc options"))),
      item(L["With the BlizzMove addon, Ctrl + mouse wheel scales the window and any board."]),
    })
  end },

  { key = "history", title = L["Trackers and history"], text = function()
    return join({
      title(L["Trackers: what is counted"]),
      L["Every reading belongs to a tracker. The Explorer tab lists them under Trackers, by category, with a switch for each. Every tracker starts on."],
      item(L["On: its readings count for your boards, for this session and on your timeline."]),
      item(L["Off: nothing in it is counted, and it costs nothing. To switch off what you don't care about: Explorer, Trackers, select it, click Counting (it asks first). It stays off until you switch it back, or place one of its tiles."]),
      item(L["Click a tracker for its readings, each with the periods it can show and Add tile."]),
      head(L["History: on with your tiles"]),
      L["When you place a tile, its tracker starts keeping daily history (unless you chose otherwise). Without history Hard Counters keeps nothing beyond what your boards show, your timeline's recent lines and the bookmarks you kept. With it, a tracker's totals are kept between sessions, and its tiles can count today, this week, this month, this year and lifetime, for this character or the whole account."],
      item(L["Explorer tab, Trackers, select one, History...: Keep history is the one switch."]),
      item(L["Advanced chooses how much: Lifetime (one running total), Daily (day by day, for 14 to 365 days) or Detailed (hours too)."]),
      item(L["Daily keeps totals and short breakdowns (by source, by zone, by kind) day by day. Long lists (every item, every route, a breakdown crossed with zones) are kept by week, month, year and lifetime: a tile for one item reads \"kept by week\" on today and counts on this week. Detailed keeps those by day too, and takes more room."]),
      item(L["Select a tracker to see what it keeps by day and what by week."]),
      item(L["Options, History: the days kept for a tracker you didn't set, how long hours and weeks are kept, and when your day ends. Older days still count in their month, year and lifetime."]),
      item(L["The Size column says what each tracker's history takes on disk. Delete history frees it; your boards' numbers don't change."]),
      item(format(L["From the chat line: %s lists the trackers, %s turns one's history on."], named("/hc track"), named("/hc track 1 history on"))),
      head(L["Not loaded"]),
      item(L["Data on disk from a pack that isn't loaded now is listed under Not loaded, by name, with Delete."]),
      head(L["This week"]),
      item(L["Options: Monday to Sunday, or from weekly reset to weekly reset."]),
    })
  end },

  { key = "timeline", title = L["Timeline"], text = function()
    return join({
      title(L["Timeline: lines, spans and bookmarks"]),
      L["Hard Counters draws a line at every login and logout, a dungeon's doors, level ups, deaths, bosses, groups, quests, fights and midnight, and counts everything between two lines. So any span of your play has its numbers, after the fact: nothing has to be started first, and nothing can be left running by mistake."],
      item(L["Two words to keep apart. A line is a moment: Mark in timeline draws one, and it keeps nothing by itself. A bookmark is the stretch between two lines, kept: Keep... and Bookmark this make one, and its numbers stay."]),
      head(L["Spans"]),
      item(L["The Timeline tab: From and To at the top, under KEEP A SPAN, pick two lines (To can be now). The span's numbers show as the first row under Bookmarks: active time, gold, XP, what dropped, its best single values."]),
      item(L["Their menus list the newest lines first, older ones by day. Lines, on the left, lists them all: select one and use From here, then To here on a later one."]),
      item(L["Lines shown, under Filters, picks which kinds of line are offered (Options, History has the same boxes); fights, quests and notes are off at first, as there are many."]),
      item(format(L["Mark in timeline, at the top under MARK A MOMENT, or %s, draws a line now: a place to measure from later."], named("/hc line [name]"))),
      head(L["Read from your lines"]),
      item(L["The list on the left of the tab finds spans by itself: your sessions, dungeon runs, boss fights, fights, levels, days, the laps between your own lines, quests and groups. Read from your lines shows them all together, newest first; each kind has its own list under it. Nothing is started or stopped for them; they last as long as their lines."]),
      item(L["Click one for its recap: how long, your headline number against your last ones like it, what happened inside (fights, bosses, deaths, levels, quests), and Pace: small bars for how it went over time."]),
      item(format(L["%s says the newest one in chat: session, run, boss, fight, level, day or lap."], named("/hc recap [kind]"))),
      item(L["Options, History, Timeline: how often a snapshot is drawn in a quiet stretch (the Pace bars read them), how long a relog still counts as the same session, and whether sessions and boss kills are bookmarked by themselves."]),
      head(L["Bookmarks: spans you kept"]),
      item(L["Keep... makes the span you picked a bookmark. Its numbers are copied out, so it never expires, while lines do (Options, History: how long)."]),
      item(L["Dungeons keep their own: leaving one keeps the span between its doors, named after it, when it had five active minutes or more. Options turns this off."]),
      item(L["A board: its menu, Bookmark this, keeps the stretch its clock counted. Resetting a board keeps one too when there was real play."]),
      item(format(L["%s keeps from your last line to now."], named("/hc bookmark [name]"))),
      head(L["Looking at them"]),
      item(L["The tab lists bookmarks newest first: when, name, where, what made it, active time and a headline number. Filters, beside the search, narrows the list; a filter in use shows as a ticked box under the search, and unticking it drops it."]),
      item(L["Click one: below the list, its numbers, counts, top tallies such as items looted, its best and its notes (an update or a tracker turned off during it). Rename, Copy as text or Delete it there."]),
      item(L["A Big number tile can say how you are doing against your average in the same zone, from your bookmarks there."]),
      item(L["A tile or a board on the run counts the dungeon run: from the door to now, then the last run. A board can show only during a dungeon run (its menu, Behaviour)."]),
    })
  end },

  { key = "packs", title = L["Packs"], text = function()
    local out = {
      title(L["Packs: where the numbers come from"]),
      L["Hard Counters itself is the engine, the boards and this window. Packs give it readings. One download brings several. The Packs tab is where you choose: tick the ones you want. A pack's trackers count from the moment it is loaded, and keep history from the first tile of theirs you place; a tracker you don't want is switched off in the Explorer, under Trackers. A pack you untick is not loaded any more after a reload (the tab has a Reload now button)."],
      head(L["Loaded on this character"]),
    }
    add(out, packLines())
    add(out, {
      head(L["Diagnostics"]),
      item(L["A companion for finding problems: a log, live values, storage use and checks of the game's API. With it loaded, the report (the Problems & Feedback tab) carries those checks, which helps most in a bug report. Untick it in the Packs tab if you don't want it."]),
      head(L["What a pack adds"]),
      item(L["Trackers and readings (Explorer tab), ready-made boards (New board...), sometimes a tab of its own, listed under From your packs, and a /hc command."]),
      item(L["Tiles from a pack that isn't loaded are left out, not lost: they come back with the pack."]),
    })
    return join(out)
  end },

  { key = "commands", title = L["Commands"], text = function()
    local out = {
      title(L["Slash commands"]),
      L["Everything hangs off one command, /hc. This list is live: packs add their own, named in grey."],
      "",
    }
    add(out, commandLines())
    add(out, {
      head(L["Examples"]),
      item(named("/hc board") .. " - " .. L["list your boards with their numbers"]),
      item(named("/hc board leveling") .. " - " .. L["the board called Leveling on or off your HUD (or /hc board 2, by its number)"]),
      item(named("/hc board new") .. " - " .. L["the New board dialog"]),
      item(named("/hc board new apprentice") .. " - " .. L["a board from a ready-made one: farming, apprentice, journeyman or leveling"]),
      item(named("/hc board new Herbs") .. " - " .. L["an empty board called Herbs, open for editing"]),
      item(named("/hc board mini 2") .. " - " .. L["board 2's next view: full board, synopsis or minified"]),
      item(named("/hc board reset") .. " - " .. L["delete every board of this character and start again (it asks first)"]),
      item(named("/hc line pull 3") .. " - " .. L["draw a line called pull 3 on your timeline, now"]),
      item(named("/hc bookmark") .. " - " .. L["keep from your last line to now as a bookmark"]),
      item(named("/hc recap run") .. " - " .. L["what your newest dungeon run came to, in a few lines"]),
      item(named("/hc track") .. " - " .. L["list the trackers with their numbers"]),
      item(named("/hc track 2 off") .. " - " .. L["switch tracker 2 off"]),
      item(named("/hc track 2 history daily 30") .. " - " .. L["keep 30 days of daily history for tracker 2"]),
      item(named("/hc guide commands") .. " - " .. L["this page"]),
    })
    return join(out)
  end },

  -- (0.5.0, with the feedback site; the user, 2026-11-28: "refresh the guide given our new feedback toolkit")
  { key = "feedback", title = L["Problems & Feedback"], text = function()
    local quests = not ns.IsDormant("quests")                        -- (HC-103)
    return join({
      title(L["Problems & Feedback: tell us how it went"]),
      L["Hard Counters is young, and it grows with what players tell us. A bug, a confusing button, a number that looks wrong, a reading you wish existed: it all helps. It all goes to one place, our feedback site:"],
      "",
      code(named(ns.FEEDBACK_SITE or ("https://" .. REPO))),
      "",
      L["Addons can't open a browser: the Problems & Feedback tab (at the foot of the list, or /hc report) has the address in a box. Select link, Ctrl+C, and paste it in your browser."],
      head(L["Something broke"]),
      item(L["Open the Problems & Feedback tab. Write a line on what went wrong, then Select all and Ctrl+C under the report."]),
      item(L["On the site, Check a report: paste it, and it shows what the report holds before anyone else sees it. It never leaves your browser. Then it opens the bug form with your line filled in: paste the report there."]),
      item(L["When you can, tick Diagnostics in the Packs tab first: the report then carries its checks of the game's API, which helps most. Mark the log now, just before you make the problem happen again, shows us the moment."]),
      item(L["If BugSack or the game showed an error, add it to the form."]),
      head(L["Tell us how it feels"]),
      item(L["Played a few sessions? On the site, Tell us how it feels asks eight short questions: how you play, which tabs you open, whether the tours made sense, what confused you first, what you keep on screen, whether you'll keep it. No report needed. The honest version helps most."]),
      head(L["We asked you for a check?"]),
      item(L["Load Diagnostics, play the bit we asked about, copy the report as above, and use Send diagnostics on the site: say which check, paste, done."]),
      quests and head(L["Playtest quests"]),
      quests and item(L["The site's Quests page lists short things to play that we can't check by ourselves: a mount, a flight, a dungeon. Play one and send the report as above. Reports that teach us something earn points and a place in the Hall of supporters."]),
      quests and item(L["They are in the game too: Quests in the Problems & Feedback tab, or /hc quests. Accept a quest there, play it, and your report names the quest by itself."]),
      head(L["No GitHub account?"]),
      item(L["The site's forms post on GitHub, which needs a free account. If you'd rather not, leave a comment on the Hard Counters page on CurseForge, or send the report to whoever asked you for it."]),
      head(L["What a report holds"]),
      item(L["Versions, error and warning counts, which packs are loaded, storage sizes and, with Diagnostics, its checks: counts and game IDs, never your gold, your loot, chat or other players."]),
      item(L["Your class and your addon list unless you untick them; your character's name and realm only if you tick that box. The tab lists what each report holds, and so does the site's checker."]),
      quests and item(L["The playtest quests you accepted, if any, and how often each tracker fired since: counts only."]),
      item(L["Everything posted on GitHub is public. The site's Your data page says the rest."]),
    })
  end },

  { key = "authors", title = L["For addon authors"], text = function()
    local api = HC and HC.API_VERSION
    return join({
      title(L["Building on Hard Counters"]),
      format(L["The global %s is a public API for other addons: a pack registers what it counts and Hard Counters does the storage, the periods, the boards and the windows. It is experimental%s: it may still change, so probe a feature with HardCounters:Supports(name) before using it."],
        named("HardCounters"), api and format(" (API_VERSION %s)", tostring(api)) or ""),
      head(L["The calls, in the order a pack uses them"]),
      term("RegisterPack", L["your pack and its namespace (\"mypack\"): every id you register starts with it."]),
      term("RegisterCounter", L["something counted: its measures and what it is split by (zone, source, item...)."]),
      term("RegisterSource, Emit", L["the game events you listen to, and the call that adds to a counter."]),
      term("RegisterTracker", L["a group of your counters with one on switch and one history choice."]),
      term("RegisterReading", L["one number for boards, with its periods, formatter, optional target and choice."]),
      term("RegisterBoardPreset", L["a ready-made board of your readings, under Activity, Classes or Professions."]),
      term("RegisterWindow", L["a tab under From your packs; Hard Counters gives it the frame, Escape, the saved place."]),
      term("Query, Reading", L["read totals back: by period, by member, for a character or the account."]),
      term("Marks, Span, KeepSpan, Bookmarks", L["your timeline: its lines, the numbers of any span, bookmarks kept."]),
      term(L["Callbacks"], L["events such as HC_MARK, HC_BOOKMARK_ADDED or HC_TRACKERS_CHANGED."]),
      head(L["The slash command API"]),
      L["A pack never registers a slash command of its own for its Hard Counters features. It adds a subcommand under /hc:"],
      "",
      code(named("HardCounters:RegisterSlash(name, fn, help, owner)")),
      "",
      item(L["name: lowercase letters and digits. /hc <name> [text] then calls fn(text) with whatever follows the name."]),
      item(L["help: one line for /hc help and this Guide's Commands page; owner: your pack's name, shown beside it."]),
      item(L["It returns true, or false and a reason: a name already taken by Hard Counters or another pack is refused."]),
      item(L["Check HardCounters:Supports(\"slash\") first if you support old versions."]),
      "",
      code("HardCounters:RegisterSlash(\"fish\", function(rest)"),
      code("  MyPack.Toggle(rest)"),
      code("end, \"show or hide the fishing log\", \"My pack\")"),
      head(L["Rules of the house"]),
      item(L["Only the public API: never read Hard Counters' saved tables."]),
      item(L["Never do arithmetic on a value the game marks secret in combat: HardCounters:Readable(value) tells."]),
      item(L["Count, never keep content: no chat text, no other players' names."]),
      head(L["Where to read more"]),
      item(format(L["%s: the API reference, with a pack in 30 lines."], named(REPO .. " /docs/API.md"))),
      item(format(L["%s: the pack contract. The Farmer, Character Stats and Traveler packs in the same repository are worked examples, MIT licensed."], named("/docs/PACKS.md"))),
    })
  end },
}

-- A page is written above as a list of blocks: page.blocks() returns it for the reader, and page.text() the same
-- as one string, a block a line (what it was before the reader; tests and other callers read that).
for _, p in ipairs(PAGES) do
  local blocks = p.text
  p.blocks = blocks
  p.text = function()
    local out = {}
    for i, b in ipairs(blocks()) do out[i] = type(b) == "table" and (b.text or "") or b end
    return table.concat(out, "\n")
  end
end

local function pageIndex(key)
  key = (key or ""):lower()
  for i, p in ipairs(PAGES) do if p.key == key or p.title:lower() == key then return i end end
  return nil
end

---------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------

--- Wrap the open page to the pane's width again.
local function layout()
  if content and content.reader then content.reader:Layout() end
end

local function show(i)
  local f = content
  current = i
  if not (f and f.reader) then return end                 -- (the kit's file not read yet: Wd.NeedsRestart says so)
  f.tabs:Select(i)
  f.reader:SetBlocks(PAGES[i].blocks())
end

--- The Guide on parchment (Sword Coast step 5): its pages are tabs down the left, the open one filled; the text is
--- a reader, with the page's title and its headings in the display face.
local function build(f)
  content = f
  if not K then Wd.NeedsRestart(f); return end
  K.Ground(f, GROUND)
  local M = K.M
  local titles, tips = {}, {}
  for i, p in ipairs(PAGES) do
    titles[i] = p.title
    tips[i] = { title = p.title, kind = L["Page"], text = L["A page of the Guide."],
      hints = { L["Click: open it."], format(L["From chat: /hc guide %s"], p.key) } }
  end
  f.tabs = K.Tabs(f, titles, function(i) show(i) end, { vertical = true, width = LEFT_W, tips = tips, ground = GROUND })
  f.tabs:SetPoint("TOPLEFT", f, "TOPLEFT", M.margin, -M.margin)
  f.pages = f.tabs.buttons
  f.reader = K.Reader(f, { ground = GROUND })
  f.reader:SetPoint("TOPLEFT", f, "TOPLEFT", M.margin + LEFT_W + 18, -M.margin)
  f.reader:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -M.margin, M.margin)
  f.text = f.reader                                       -- (GetText: the open page's text, a block a line)
  f.scroll, f.bar = f.reader.scroll, f.reader.bar
  f:SetScript("OnSizeChanged", layout)
  show(current or 1)
end
ns.Windows.Register(ID, {
  title = L["Guide"], icon = "Interface\\Icons\\INV_Misc_QuestionMark", group = "foot", order = 3,
  about = "The long read: how Hard Counters works, its words, its commands.",
  width = 720, height = 440, minWidth = 600, minHeight = 384,          -- (0.5.0) 11 pages down the left
  build = build,
  onShow = function()
    show(current or 1)                                  -- (the live lists: commands, packs)
    C_Timer.After(0, layout)                            -- once the pane has its size
  end,
})

--- Open the Guide (show nil toggles), on a page when given: its key ("commands") or its title.
function Guide.Show(showIt, page)
  local i = pageIndex(page)
  if i then current = i end
  if i and showIt == nil then showIt = true end
  ns.Windows.Show(ID, showIt)
  if i and content then show(i) end
end
function Guide.Pages() return PAGES end
function Guide.Page() return current and PAGES[current].key or nil end
function Guide.Content() return content end
ns.ShowGuide = Guide.Show

ns.AddSlash("guide", function(rest)
  local page = (rest or ""):match("^%s*(.-)%s*$")
  Guide.Show(page ~= "" and true or nil, page)
end, L["the Guide tab: concepts, how-tos, every command (add a page: /hc guide commands)"])

-- This tab's help and tour (UI/Help.lua): change them with the tab.
local _ = ns.Help and ns.Help.Register(ID, {
  what = "The Guide is the manual: the words Hard Counters uses, boards and tiles in depth, trackers and history, the timeline, the packs, every /hc command, how to report a problem or tell us how it plays, and where addon authors start.",
  can = {
    "Pick a page in the Guide's own column; scroll the text with the mouse wheel.",
    "{Help} (top right of the window, on every tab) has the {Full tutorial}, from its first step, and each tab's own.",
    "Open a page straight from chat: /hc guide commands.",
  },
  effect = "Nothing here changes your game: it is for reading. The {Commands} page is built from what is loaded, so it also lists the commands of your packs.",
  tour = {
    { title = "Its pages, in its own column", text = "Each entry in the Guide's own column, beside the text, is a page. {Concepts} is the place to start; {Boards} and {Tiles} go into every choice a board and a tile have." },
    { title = "Three kinds of help", text = "The {Help} button (top right, on every tab) opens the {Full tutorial}, and two named after the open tab: its tutorial walks through that tab only, its help sums it up on one page. The Guide is the long form of all three." },
  },
})
