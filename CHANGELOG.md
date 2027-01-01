# Changelog

What changed for players, newest first. From 0.7.0 until 1.0.0 every release is a **pilot**: experimental, not all
of it played in game yet, and you help test it. A pilot keeps your saved data; if a version ever has to reset it,
its entry says so at the top. Developer notes (pack API changes) are at the end of an entry.

## 0.7.4-beta3 (2027-01-02)

**Average item level is back on the character sheet.** A pilot, like all of 0.7, and a small one: **not seen in game
yet.** Tell us what is off (`/hc report`). It keeps your saved data. Coming from 0.7.4-beta2, **a `/reload` is
enough**: there is no new file.

### Character sheet (Character Stats)
- **Average item level has its own row again**, under Gear score and Item level sum.
- To make room, the spellcasting box under it stands its rows a little closer on a character with many spell rows (a
  shaman). Nothing else moved.
- **A correction.** The notes of 0.7.4-beta2 said the game's own character window shows the average item level too.
  It does not on this client, so with the average off our sheet it was on a board or nowhere. That is why it is back.
- The average is the game's own number; Gear score and the sum are ours, by the rules in 0.7.4-beta2.

## 0.7.4-beta2 (2027-01-01)

**Pick the item a tile counts: type it, drag it or Shift-click it. And your gear as one number: Gear score.** A pilot,
like all of 0.7. It ran through one play session without an error of ours, but not everything in it was tried there:
dragging and Shift-clicking an item, and **the gear score and the item level sum, have not been seen in game yet.** So
tell us what is off (`/hc report`). It keeps your saved data. **Quit the game fully and start it again**: Hard Counters
has a new file, and a `/reload` is not enough (until then, the old item menu shows).

### Picking an item
- **A small window takes the place of the item menu** for Farmer's Items looted, In bags and AH price: from + Tile,
  from Add tile in the Explorer, and from a tile's Showing, in its menu or in its form. The old menu covered your bags,
  so an item could not be dragged while it was open.
- **Type a name or an item id.** Up to 8 suggestions show under the field, from what you looted, carry or wear. The
  first match is lit as you type and Enter takes it. Down, Up or Tab go to another. A click on a suggestion picks it
  at once.
- **Drag an item** from your bags onto the square, or onto the window. Carrying an item and clicking there works too.
- **Shift-click an item** while the window is open: in your bags, on a chat link, in the auction house.
- An item you drop or Shift-click shows at the top first. **Track it** or Enter picks it.
- **Any item** (for Items looted) counts all items together. **Cancel** or Escape closes the window and changes
  nothing.
- **Adding Items looted asks which item first.** Until now it was added at once, for any item.

### Good to know
- **Suggestions are only your own items.** The game cannot search every item by part of its name. Any other item comes
  in by Shift-click, by dropping it, or by its id.
- **With a chat box open, a Shift-click goes to chat**, as always, and the window leaves it alone.
- **With the auction house open**, a Shift-click fills its search box too.
- **An item dropped on a board still makes a tile**, as before.
- Fishing and profession tiles keep their menu: their lists are short.

### Gear score and item level sum (Character Stats)
- **Gear score** is a new number in the Gear section: one number for what you wear, worked out the way the gear score
  addons that players quote do it. Each item scores by its item level, its quality and its slot: a chest counts more
  than a ring, an epic more than a rare of the same item level. At level 60, about 600 to 800 is mostly rare gear and
  above 800 mostly epic.
- **Item level sum** is new too: the item levels of what you wear, added up.
- **The rules are the same for both.** 17 slots count; the shirt and the tabard never do. An empty slot adds 0, and
  nothing is divided by the slots you have filled, so a missing item always lowers the number. A two-handed weapon
  with nothing in the off hand counts for both hands.
- **The character sheet shows Gear score and Item level sum** under what you wear, where Item level was. Average item
  level stays a number for your boards. (This entry first said the game's own character window shows the average too.
  It does not on this client: see 0.7.4-beta3.)
- **Alt+click either number** for what each slot adds; an empty slot is named.
- **What gear score does not know:** stats, enchants, or whether an item suits your class. White and grey items score
  0, so it reads near zero at low levels, where the sum still says something. A hunter's ranged weapon counts for
  more and the melee weapons for less, as in those addons.

### Developer notes
- Gear score follows the GearScoreLite formula (Mirrikat45) with the constants TacoTip (kebabstorm) gave it for
  Classic item levels, written from the published formula. `hcstats:gearscore`, `hcstats:ilvlsum`.
- `HC:Supports("itemPicker")`: a reading's `param.type = "item"` is chosen in the item picker (docs/API.md section
  5.1).
- `HC:AddTile` with an anchor and no `arg` asks which item, also for a reading whose item is optional (docs/API.md
  section 7).
- The kit has a new `ItemSlot`, and its `Field` and `Search` take a `name` (docs/API.md section 10).

## 0.7.4-beta1 (2026-12-27)

**Boards that are easier to place, colour and change.** A pilot, like all of 0.7: **none of this has been played in
game yet.** The game's colour picker in particular has not been seen on this client. So tell us what is off
(`/hc report`). It keeps your saved data. **Quit the game fully and start it again**: Hard Counters has a new file,
and a `/reload` is not enough (until then, Edit in a form... is simply missing).

### New boards
- **A new board goes on your HUD.** In the New board dialog, from the window or the minimap button, Put it on my HUD
  starts ticked. `/hc board new <name>` and a board the Explorer makes for a tile are on your HUD too. Untick it to
  keep the board in the Boards tab only.
- **It lands in a free spot**: not over another board, the Hard Counters window or the game's own frames (unit frames,
  minimap, action bars, chat, quest tracker), and inside the screen. With no free spot, it takes the least covered one.
  Boards that already have a place stay where they are.

### Colours
- **A reading's name, its number and the board's background each take their own colour**, for each board: a board's
  menu, Appearance.
- **A tile can have its own name colour and number colour.** Its menu item Colour is now Number colour, and Name colour
  is new.
- **Any colour you like**: beside the named ones, Custom... opens the game's colour picker, with its opacity bar. Edit
  in a form... also has a field for a colour's code (`#rrggbb`, or eight digits with the opacity). If the picker
  misbehaves, that field is the way round it.
- Grey, green and red still mean off, up and down, whatever you pick.

### Sliders
- **Opacity, Background opacity and Scale are sliders with a number field**, in the menu and in the form: drag, use
  the mouse wheel, or type a number. Opacity goes from 20 to 100 %, Background opacity from 0 to 100 %, Scale from 50
  to 200 %. The fixed steps are gone.

### Menus and forms
- **A board and a tile each have one menu, the same wherever you open it**: on your HUD (a right-click), in the Boards
  tab (a click on a board's name or a tile's card) and in the Explorer (a right-click on its row; a board's More... is
  the same list less its buttons). Until now each place had its own, with different items under different names.
- **The menus are grouped**, with lines between. A tile's: Value details and Edit in a form...; its settings under
  VALUE and APPEARANCE; On HUD, Move... and Copy to board; Delete tile. A board's: its clock; View and Scope;
  Appearance (was Look) and Behaviour (was Visibility); Edit in a form..., Edit on screen, + Tile and Rename...; On
  HUD, Show now, Reset position and Move in the list; Duplicate and Save as preset; Delete board.
- **So each place gained what it lacked.** On the HUD a board's menu now has Duplicate, Save as preset, Reset position,
  Show now, Move in the list and + Tile; in the window it now has Scope, Behaviour, Stop and Mark in timeline. A tile's
  card has Move... (to the top, up, down, to the bottom of its board), and a tile on the HUD has Value details.
- **Some names are now one name.** On HUD is a tick in both menus (it was Take off the HUD, and Take this tile off the
  HUD); Edit this board is Edit on screen; Delete this board is Delete board; a tile's Move to is Move to board. A
  list of boards says "(not on your HUD)" after a name, never "Only here".
- **A new board made by Move to board or Copy to board** is on your HUD when the tile's own board is. From a card in
  the Boards tab it used to stay off the HUD.
- **Edit in a form...** opens a window with every setting: a tile's has the tabs Value and Appearance, a board's Board,
  Value, Appearance and Behaviour. Each change is made at once, and Close closes it.
- **The form is in the window too**, since the menus are the same there; the Explorer also has it first under
  Edit... .
- **Two names changed.** Draw a line is now **Mark in timeline** (a board's menu, the minimap button's, the Overview,
  the Timeline tab); it still draws a line, and `/hc line` is the same. How it's made is now **Value details** (a
  tile's menu, the Explorer).

### Three views
- **A board on your HUD has three views** (its menu, View): Full board; Synopsis (one line), which is what Mini mode
  was; and Minified (name only), which is new.
- **A minified board is its name and nothing else.** Point at it and the whole board shows; click it to open it up;
  right-click it for its menu.
- `/hc board mini <n>` now goes round the three and says which. `/hc panel compact` means the synopsis.

### Tiles
- **A reading with only one period no longer says it.** A stat's tile reads Strength, without "now" after it, and its
  menu has no Scope.

### Developer notes
- `HC:Supports("boardColors")`: a preset's `labelColor`, and a colour of a board or a tile as `{ r, g, b, a }`
  (docs/API.md section 5.6).
- `HC:Supports("boardViews")`: a preset's `fold = "name"` beside `mini = true` makes a minified board.
- `HC:Supports("menuControls")`: a menu's `separator`, `slider` row and `color` swatch, and the kit's `Slider` and
  `Swatch` (docs/API.md sections 7 and 10).

## 0.7.3 (2026-12-25)

**What your loot is worth at auction, from the auction addons you already run.** A pilot, like all of 0.7: **none of
this has been played in game yet.** Of the five auction addons it can ask, only Auctionator's calls were read from the
addon itself; the other four are written from their public documentation and sources. So tell us what is off
(`/hc report`). It keeps your saved data. **Quit the game fully and start it again**: Hard Counters has a new file,
and a `/reload` is not enough.

### Auction prices
- **Hard Counters asks the auction addons you run** for the price: Auctionator, TradeSkillMaster, OribosExchange,
  Auctioneer and auxForever. It scans nothing itself.
- **With several, their prices are blended into one, and the freshest counts most:** a price seen today counts fully,
  one three days old half as much, one six days old a quarter. An addon that doesn't say how old its price is
  (TradeSkillMaster, Auctioneer) counts as two days old. With one auction addon, the price is that addon's.
- **Options, General, Auction prices from** starts at All you run, blended, and names the addons it found. You can name
  one addon to use alone, or choose None: vendor prices only. A named addon that isn't loaded gives no price: Hard
  Counters does not fall back to another. The choice is for the whole account.

### New numbers (Farmer)
- **AH value** and AH value/h: what your loot would sell for at the auction house (AH), per hour too, like Loot vendor
  value. It counts only the items that had an auction price.
- **Take** and Take/h: the coin you looted and your quest gold, plus your loot at its better price, auction or vendor.
  Pick the parts on the tile: Loot only leaves out quest gold, Items only counts the items alone. Gold from selling is
  left out, because the items are already counted. Coin and quest gold need the Gold tracker on.
- **Loot value** and Loot value/h: each item you looted at its auction price or its vendor price, whichever is higher.
  Without an auction addon it is the vendor value. On the tile you can count only the items that went at auction price,
  or only those at vendor price.
- **Best drop (best price)** and **Best drop (AH price)**: the run's most valuable single drop.
- **AH price: an item**: what one item sells for at auction now, as your auction addons last saw it. Alt+click the
  tile to see what each addon says, with the price's age where the addon gives one, such as Auctionator (today) or
  OribosExchange (3 days ago), behind the blended number.
- Without an auction addon, AH value, Best drop (AH price) and AH price read n/a.
- Loot vendor value and Best drop (vendor price) are still there, unchanged.

### Boards
- **A new ready-made board, Auction block** (New board..., under Activity, with Farmer). Its big number is AH value/h.
  Under it: AH value beside Loot vendor value, Loot value/h, Take/h, Items looted, Gold/h, Best drop (AH price), and
  Loot value as a mix, which shows how much of your loot's worth is at AH price and how much at vendor price. It needs
  an auction addon and the Loot tracker on.
- **A new Farming board** shows Take/h, AH value/h beside Loot vendor value/h, Loot value/h, Best drop (best price)
  and Take split into its parts. Take/h is where the Gold in total was, and Best drop (best price) is where the vendor
  one was. Without an auction addon the AH value/h tile is left out.
- **A new Journeyman's pocket** shows Loot value/h and Best drop (best price) in place of the vendor ones.
- **A new Herb satchel, Ore cart, Hide bundle or Fishing basket** has Loot value and Loot value/h. They count
  everything you loot while the board's timer runs, not only that profession's items.
- **Boards you already have don't change.** Add the new tiles with a board's [+], or make a new board.

### Elsewhere
- **Alt+click on a Take or Gold in tile now lists its parts even with nothing picked.** So do Gold out, XP gained and
  Loot value, when more than one part has something in it.
- Gold in, Gold out, Net gold, Gold owned and the Ledger count coin, as before. Nothing there is priced.

### Good to know
- **An item keeps the price it had when you looted it.** A price that changes later does not rewrite what was counted,
  and changing Auction prices from changes only what comes after.
- **Loot from before 0.7.3 has a vendor value only.** Loot value, Take and the auction numbers start with this version.
- Prices are raw: the auction house's cut and the deposit are not taken off.
- **A blend is an average**, so one addon's wild price pulls it. The addons don't measure the same thing either (one
  gives the lowest price it last saw, another a market value over several days), and the blend sits between them.
- Soulbound items (bound when picked up) and quest items count at vendor price only, and AH value leaves them out.
- **"~" before a number means an estimate**, and an auction price is one. It is not on every such number: over today,
  this week and the longer periods, Take and Loot value show no "~", and AH price: an item shows none either.
- Not here yet: the profit of what you craft (reagents are not counted), and what your bags are worth.

### Developer notes
- **Price sources** (`HC:Supports("prices")`, docs/API.md section 4.3): `HC:AuctionPrice`, `HC:PriceSource`,
  `HC:PriceSources`, `HC:SetPriceSource` and `HC:RegisterPriceSource` (bring your own source), and the callback
  `HC_PRICES_CHANGED`.
- **The blend** (`HC:Supports("priceBlend")`): `HC:AuctionPrice` returns copper, key, ageDays and n, and the key is
  "blend" when several sources are in the price. With several asked, `HC:PriceSource` answers "blend" and their titles
  joined. New: `HC:AuctionPrices(itemID[, link])` gives each source's price, age and share.
- `HC:EmitEstimateCtx` (`HC:Supports("estimateCtx")`): `HC:EmitCtx` for an amount that is an estimate.
- An attributor's `book(amount, source)` now returns what it counted, 0 when it counted none.
- `HC:ReadingParts`: a reading with a fixed list of members lists them with none picked, when they add up to the whole.
- A board preset's tile may be `optional = true` (`HC:Supports("optionalTiles")`): left out of a new board when its
  reading does not apply.

## 0.7.2 (2026-12-24)

**One list of tabs, down the left of the window.** A pilot, like all of 0.7: it has had one look in game and no long
play yet, so tell us what is off (`/hc report`). It keeps your saved data. **A `/reload` is enough**: there is no new
file.

### The window
- **All the tabs are in one list down the left side of the window**, each with its icon and its name, and the open
  one filled. Nothing hangs off the right edge or under the window any more.
- **Grouped by what you do:** Overview, Boards, Explorer and Timeline at the top; your packs' tabs (Character Stats,
  Farmer's Ledger) under FROM YOUR PACKS; and Packs, Options, Guide, Problems & Feedback, and Diagnostics when it is
  on, at the foot.
- **What's new has no tab any more.** It is in the Help menu (top right of the window), `/hc news` opens it, and the
  Overview's top line has a link to it.
- **Tab labels now covers the whole list** (Options, Windows, or a right-click on any tab): icon and title, title
  only, or icons only. With icons only the list and the window are narrower; hover a tab for its name.
- **The window is wider than before**, because the list is inside it now. What's inside each tab is as wide as it was.
- **The tutorial and the Guide** show you around the new way.

### While you move
- **The window fades further** while your character moves: it keeps about a third of itself now, it kept half. If you
  turned the fade off, it stays off.
- **How see-through is up to you:** Options, Windows has a new slider under the switch, **How see-through**, from 10%
  to 90%.

### Developer notes
- `HC:RegisterWindow` is unchanged; a pack's window is now listed under From your packs. The kit gains a new part for
  the list: see docs/API.md section 10.

## 0.7.1 (2026-12-23)

**Every profession gets its own board.** A pilot, like all of 0.7: the counting was played with Herbalism, Alchemy
and First Aid; the other professions, and how the new boards look, have not been seen in game yet, so tell us what is
off (`/hc report`). It keeps your saved data. **Quit the game fully and start it again**: Farmer has a new file, and a
`/reload` is not enough.

### Professions (Farmer)
- **A ready-made board for each profession**, under New board... > Your professions (the ones this character has)
  and Other professions: the **Herb satchel**, the **Ore cart** and the **Hide bundle** for gathering; the
  **Alembic**, the **Anvil**, the **Enchanter's pouch**, the **Workbench**, the **Tanning rack**, the **Loom**, the
  **Cookpot** and the **Field kit** for what you make. The **Fishing basket** moved there too.
- **What each profession gave you, item by item**: herbs, ore and gems, hides, potions, bars, dust and shards,
  meals, bandages... with each one's share of the haul, per hour, and how many of them you carry.
- **Gathers and crafts**: herbs picked, veins mined, beasts skinned, and each recipe you finish (a disenchant counts
  as Enchanting's).
- **Your skill**: skill-ups per profession (Fishing's too), the skill-up rate (skill-ups per hundred gathers, crafts
  or casts: when it drops, your nodes or recipes are going green), your skill as a bar toward its cap, and the time
  to that cap at your pace.
- **Recipes known** and **recipes that still give skill** (orange and yellow), counted when you open the
  profession's window.
- Three new trackers, all on: **Gathering**, **Crafting** and **Profession skill**.

### Developer notes
- `HC:RegisterBoardPreset` takes `category = "profession"` with `skill` (Classic's skill line id), listed under Your
  professions or Other professions (`HC:Supports("professionBoards")`).

## 0.7.0 (2026-12-19)

**The first proper release, and a pilot.** Not everything in it has been played in game yet: part of the testing is
yours, and the Problems & Feedback tab (`/hc report`) is how to tell us. Until 1.0.0 the versions go up as more of
it is played and the tiles and boards fill out; no new packs come before then. **Diagnostics and automatic field
notes stay on** in every pilot, as in the alphas: untick Diagnostics in the Packs tab if you don't want it.
**It keeps your saved data.** Coming from 0.6 or older, **quit the game fully and start it again**: files were
added, and a `/reload` is not enough. Everything in 0.7.0-alpha1 below is in it too.

### Boards
- **A new character starts with a pocket on screen, and only that.** The **Apprentice's pocket** while you level
  (XP/h, time to level, Journey's End, gold/h, net gold/h); the **Journeyman's pocket** at the level cap (gold/h,
  net gold/h, gold owned and, with Farmer, loot value, reputation and your best drop). Both are under New board...
  for any character. A Pocket board you already have stays as it is.
- **The tutorial's class board stays off your screen** until you put it there: it is made in the Boards tab, Only
  here, and its On HUD switch puts it on screen.
- `/hc board new farming` makes the Farming board, as the Guide says; it used to make an empty board called
  "farming".

### Readings
- **Journey's End**: how long to the level cap at the XP per hour you are making. An estimate, and it gets better
  the longer you play.
- **In combat, a number the game hides says so**: a faint **SECRET** across it, with the number and the tile's name
  still readable.

### Character Stats
- **Hit now counts what the game's character panel counts**: the hit rating from your gear as well as talents and
  other bonuses. Melee hit and spell hit both. In combat they show their last value until the fight ends.
- **Ranged hit**, its own reading, on the ranged page and on the Hunter's ranged board.

### The window
- **The tutorial ends on the Boards tab**, where you will spend your time, not on the Guide.
- **The tutorial boxes the two kinds of tab** on the window: gold round Hard Counters' own bookmarks down the right
  edge, blue round the ones along the bottom.
- **The window fades while you move, even with the pointer over it**, so you can see where you are going.

## 0.7.0-alpha1 (2026-12-18)

An alpha: work in progress, for the Alpha channel. **It keeps your saved data**, and nothing in it is one-way: an
older version still reads it. **Quit the game fully and start it again** before playing: a file was added, and a
`/reload` is not enough. The window's new look is built and tested but has not been played in the game yet: if
something looks off, the Problems & Feedback tab is the way to tell us.

### Everything counts from the start
- **Every tracker starts on.** A pack's numbers count from the moment the pack is loaded: loot, reputation, your
  fishing catch, distance and flights, your character's stats. Before, a pack's trackers stayed off until you placed
  one of their tiles, so a tile added later began from nothing and the character sheet read "off" until you found
  the switch.
- **What you switched off stays off.** A tracker you turned off yourself is left alone.
- **Don't want something counted?** **Explorer**, **Trackers**, select it, click **Counting**: it asks first, and
  after that it counts nothing and costs nothing. It stays off until you switch it back or place one of its tiles.
- **History is as before:** a tracker starts keeping daily totals when you place its first tile. The exception is
  Farmer's Ledger, which is day-by-day totals and nothing else, so it keeps them from the start (about 20 KB a
  month).
- **Experimental readings stay off** until you turn them on (Explorer, Readings, Experimental).
- For pack authors: `RegisterTracker`'s `default` is `"on"` when left out. Pass `default = "off"` for a tracker
  that should wait for the player.

### One look for the window
- The character sheet's look (parchment and ink, boxed fields, one-pixel lines) is now the look of the whole
  window: the tabs you read are on paper, the ones you work in on dark leather, and the boards on your screen
  keep their dark glass. Options and Diagnostics keep the game's own look. Tab by tab:
- **Menus have the new look, everywhere:** on a board, a tile, the minimap button, a tab, a row of a list. A thin
  edge, a box with a tick in it for what is ticked and an empty box for what is not, a small arrow for a submenu,
  Delete in red.
- **A window that opens from another takes its look.** A menu, a Help page, the Alt+click note or a box to copy
  from is on paper over a paper tab, dark leather over a list, and dark and seen through over a board on your
  screen.
- **The window is seen through while your character moves**, as the game's map is, so you see where you are
  going. The pointer over it, or standing still, brings it back. Options, Windows turns it off.
- **A menu's first line is its caption, not an item:** it no longer lights up under the mouse. Nor does an item
  that a click can do nothing to.
- **Problems & Feedback is on parchment:** the address and your note are plain fields, the three ticks are boxes
  (ticked: it is in the report), the report sits in a field of its own with a plain scroll bar, and every
  control says what it is when you point at it (the ticks had no tooltip before). Packs and Quests there are
  underlined links: they take you somewhere.
- **The Guide and What's new are on parchment:** the Guide's pages are a column of joined tabs down the left, the
  open one filled. Titles and headings are in the quest log's lettering, and the name of a button, a tab or a
  command inside a sentence is in dark red.
- **Help pages and the tutorial are on parchment too**, inside the game's own window frame. A long help page
  scrolls instead of growing past the screen.
- **The New board dialog asks what the board starts from first, then its name.** The name follows your pick
  until you type one of your own. Each field sits under its caption, Start from is a field with a small arrow,
  and the four ticks say what they do when you point at them. The rules for when a board shows are faint until
  **Put it on my HUD** is ticked.
- **Overview and Packs are on parchment.** The Overview is a box per subject. A state is a small lamp and a
  word: lit green is on, hollow is off, brass needs a look. A board's is a box to tick because you can switch
  it there; the others only tell. At the end of a line, an underlined name takes you to another tab and a
  filled button does the thing where you are. In Packs, a pack's tick is a box, its menu a small arrow
  at the right end of its row, Diagnostics sits in a box of its own, and the way to the Explorer is a link.
- **Farmer's Ledger is on parchment.** The periods are joined tabs, the open one filled. **Character** /
  **Account** is a switch at the top right. Income and Spending are two boxes of lines, as tall as they need to
  be; what came in, what went out and the net are boxed numbers under them. A period with nothing in it says so.
  Every line and number says what it is when you point at it (the Ledger had no tooltips). Amounts show the
  game's gold, silver and copper coins.
- **The Explorer is on dark leather**, the first of the tabs you work in rather than read. The same list, details
  and buttons, in the new parts: the kinds on the left on a brown field with a drawn + and -, column heads in
  small capitals, rows a little taller, the selected one washed in gold. Below the details, a filled button
  does something (Pause, Reset), a field with a small arrow opens a list (+ Tile, History..., More...), and a
  box with a word is a switch (On HUD, Counting): ticked is on. Every kind, row and column head now says what it is
  when you point at it. Diagnostics keeps its old look.
- **The Timeline is on dark leather, and simpler to use.** One **Filters** menu beside the search replaces the two
  rows of fields; a filter in use shows as a ticked box under the search, and unticking it drops it. **From**,
  **To** and **Keep...** sit together under KEEP A SPAN (To and Keep... are faint until there is a From), and
  **Draw a line** under MARK A MOMENT. Their tooltips say the difference: a line is a moment and keeps nothing; a
  bookmark is the stretch between two lines, kept.
- **Lines, new on the left of the Timeline, lists the lines themselves.** Select one, then **From here**, and
  **To here** on a later one: the span shows under Bookmarks with its numbers, ready to keep. **Read from your
  lines** now lists every span of every kind together, newest first (fights keep their own list).
- **The Boards tab is on dark leather.** A board is a lighter panel; its tiles are cards drawn as the HUD draws
  them, dark with a gold title. On a panel: **+ Tile** is a field with a small arrow (it opens the list of
  numbers), **Pause** a button, **Reset** a red one, **On HUD** a box you tick, and the small arrow at the right
  end is the board's menu (a click on its name still opens it). A tile kept off the HUD is a faint card that says
  **Only here**.
- **Tiles move the way you see them.** In a board's panel the tiles on your HUD come first, then the ones kept
  off it. **Move up** and **Move down** now move a tile among its own kind: before, a tile could "move" past one
  the HUD does not draw, and nothing changed on screen.
- **Boards can be put in order:** a board's menu has **Move in the list** (to the top, up, down, to the bottom).
  It is the order of the Boards tab, the Explorer and every list of boards; a board's place on your screen does
  not change.
- **The boards on your screen keep their look, and say more.** In edit mode **Done** is a button and **+** a
  field with a small arrow, and each says what it does when you point at it; so do the name bar, the width grip
  and the **Move**, **Edit** and **Hide** tabs. A one-line board's strip says what a click does. A board's menus
  and its Alt+click note are dark and seen through, like the board. **Look** has a **Leather** background: the
  window's dark brown.
- **Alt+click on a number opens a note in the new look** (on a board and on a card of the Boards tab): the same
  lines as before, with anything estimated or still settling in amber.
- **The note now says where the number comes from, in amounts.** Under its lines, a small ruled table: Net gold
  as the gold in, less the gold out; Gold/h as the gold, over the active time it took; a tile of several sources
  as each source (the five largest, then the rest in one line); a level's change as where it started and where it
  is; an account's gold as what each of your characters had. The last line is the number itself.
- **Alt+click works on more numbers:** a stat of the character sheet, and a tile or a reading in the Explorer
  open the same note. Pointing at a number on the sheet shows its first amounts in the tooltip already.
- **Character Stats: an attribute says where it comes from.** Alt+click Strength (or any of the five): your own
  base, then what gear and buffs add. In a fight it shows the last amounts read, as the number does.
- **The top of the window too:** **Help** is a field with a small arrow, since it opens a list, on the frame's own
  dark band; the open tab's one line beside it is in the window's lettering.
- **The minimap button's tooltip reads like every other:** the version in grey under the name, your numbers in
  white (one still settling is faint), what needs a look in amber, and what each click does in green, one line
  each.
- **The character sheet is drawn with the same parts now:** its page tabs are joined and the open one is filled,
  Turn on all is a plate, and its tooltips read like the rest: what a thing is in gold, what a click does in
  green.
- For pack authors: `HC:Kit()` (`HC:Supports("kit")`) is what a pack's window is drawn with from now on: three
  grounds (paper, leather, and glass for the HUD), colour roles, text styles, a page drawn in immediate mode, five
  kinds of control told apart by shape, one tooltip grammar, and a reader for pages of prose (`K.Reader`). A
  popup takes its opener's ground (`K.GroundOf`); `K.FillTip` writes the grammar into a tooltip a broker or the
  minimap button owns. `HC:FormatMoney(copper, true)` answers with coin icons
  (`HC:Supports("coins")`). docs/API.md §10, docs/PACKS.md rule 12.
- For pack authors: `HC:ReadingParts(id, scope, opts)` gives the amounts behind a reading's value as rows, the
  last the value itself; a reading's optional `parts = function(arg, scope)` gives what only your pack knows
  (`HC:Supports("readingParts")`, docs/API.md §5.1).

### Problems & Feedback opens at once
- **The tab no longer freezes the game for a second when it opens.** With Diagnostics loaded the report is longer
  than fits, and it was being shortened one line at a time, built again whole after each. It could also fail
  outright with "script ran too long" and show no report. It is shortened in a few steps now; what the report
  keeps is the same.

### Character Stats is a character sheet now
- **A sheet, not a list.** The Character Stats tab (`/hc stats`) is laid out like a tabletop character sheet on
  parchment: a banner with your name, class and level, race, faction, guild and realm over your experience bar, then
  three pages of boxed fields.
- **I Abilities & Combat.** Your five attributes down the left, each with what gear and buffs add. Avoidance,
  resistances and regeneration. Armor, Defense, speed and hit points. Your weapons with their skill, damage, speed
  and damage per second. Melee and ranged. Spellcasting by school, for the classes that cast. Everything you wear,
  each item in its quality's colour with a bar once it is worn down, and your purse.
- **II Proficiencies.** Every weapon skill as a bar toward its cap, with a mark on the weapon you hold. Your
  professions and secondary skills. Class skills, the armor you can wear, the languages you speak.
- **III Allies & Deeds.** Your guild and every reputation with its standing. Experience, where your hearthstone
  takes you, the room in your bags, and what Hard Counters counted since you logged in.
- **Turn on all.** Every section reads from the start. When you have switched sections of the sheet off, it says
  how many and one button turns them all on; a click on a single number that reads "off" turns on its own section.
- Each box has its title along its top edge, and every line of the sheet is one pixel at any window scale.
- **A profession on a board.** A new reading, **Profession skill** (tracker Professions): a trade, cooking, first
  aid, fishing or riding as a bar toward its cap. Right-click a profession or a weapon skill on page II and pick
  **Add tile...**.
- Not seen in the game yet when this was written: the looks are from the design, and some of what the sheet reads
  (guild, home, bags, item icons) has not been checked on this game client. A part the game does not answer for is
  left out or shows a dash.

### Fixes
- **The search box at the top of the Boards tab was cut off** when the window first appeared: only its left end
  showed. The search boxes of the Boards tab, the Explorer and the Timeline are now drawn by Hard Counters itself
  (a dark field with a thin border that turns gold while you type in it), so they no longer depend on the game's
  own input art.

## 0.6.0-alpha1 (2026-12-16)

An alpha: work in progress, for the Alpha channel. **It keeps your saved data.** Your runs become bookmarks at the
first start, one way: an older version can't read them back, so copy `SavedVariables\HardCounters.lua` aside first
if a way back matters to you. **Quit the game fully and start it again** before playing: files were added and
renamed, and a `/reload` is not enough.

### Sessions, runs, fights and levels, read by themselves
- **Read from your lines.** The Timeline tab has a list on its left now: **Bookmarks**, then what Hard Counters
  finds on your timeline by itself: your sessions, dungeon runs, boss fights, fights, levels, days, the laps
  between lines you drew, quests and groups. Nothing is started or stopped for them, so nothing can be left open.
  They last as long as their lines (Options, History); **Keep...** makes any one a bookmark, and **Pick it** puts
  its two lines in From and To so you can move either end first.
- **A recap for each.** Click one: how long it took, your headline number, **against your usual** (your last few
  runs of the same dungeon, tries at the same boss, sessions, levels), what happened **inside** (fights, bosses
  killed and lost, deaths, level ups, quests done), then every number as before. Bookmarks you keep from now on
  say the same for good.
- **Pace.** A recap shows how its headline number went over time as a strip of small bars: a tall bar is a good
  stretch, a grey mark one with nothing.
- **`/hc recap`** says the newest one in chat: `/hc recap` for your session, or `run`, `boss`, `fight`, `level`,
  `day`, `lap`. Leaving a dungeon says its recap in one line under the bookmark's.
- **Draw a line is a lap button.** Each line you draw (`/hc line`, the tab, a board's menu) ends a lap and starts
  the next; Your laps lists them.
- **Snapshots.** After ten minutes of play with no fight, door or line of yours, the timeline draws a quiet line
  by itself, so a long farm reads as a curve and not as one sum. They are kept as long as combat lines and are
  never offered in From and To unless you tick them.
- **Sessions survive a relog.** Logging out and back in within five minutes counts as the same session.
- **More to choose** (Options, History, Timeline): how often a snapshot is drawn, how long a relog still joins a
  session, how much play is worth a bookmark kept by itself (five minutes, as before), and two new switches:
  bookmark every session, bookmark every boss kill. Both start off.
- **A bookmark takes a little more room** (about 4.5 KB, 3.2 before): it keeps its recap's pace and what happened
  inside.

### Experimental readings start switched off
- Some numbers have an open doubt against them: they are estimates, or a tester's client showed they can come out
  wrong. They are off now until you turn them on: **Explorer, Readings, Experimental** lists each one with why,
  and **Turn on...** asks first. Turning one off again takes its tiles off your HUD and keeps them saved.
- **If you already use one, it stays on.** A reading that is on one of your boards when you update is kept on,
  and chat says so once.
- The list: Traveler's Instant travel, Time in the air, Longest time in the air, Corpse runs, Spirit healer and
  Distance to corpse; Farmer's Fishing casts, Got away, Catch rate, Average wait, Longest wait and Time waiting,
  Standing progress and Reputation gained; Character Stats' four mana regeneration readings and the five-second
  rule.
- **A ready-made board made from now on leaves those tiles out** until you turn their reading on (a healer's class
  board: its mana regeneration and five-second rule tiles; the Fishing basket: its casts and waits).
- Everything else counts and shows as before. Spell damage and Spell crit stay on; their description now says
  that a school picked on the tile may read the same as your best school.

### What's new, in the window
- **A What's new tab** in the Hard Counters window: what changed in this version and the five before it. `/hc
  news` opens it, and chat says once when you have updated.

### Polish
- The window's texts no longer speak of runs where they mean bookmarks or the timeline.
- The report you can copy for us (Problems & Feedback) says it holds your timeline's line counts.

### Behind the scenes
- **Probes for packs to come.** With Diagnostics on, `/hc report` now also says what this game client does for
  four packs we have not built yet: questing (Adventurer), PvP (Soldier), casts, mana and cooldowns (Abilities),
  and buffs, cooldowns, resets and mail (Countdowns). Counts, types and game IDs only: never names, chat or
  positions.
- **Playtest quests are asleep everywhere**: in the game, on the feedback site and in the report form. They come
  back when they are ready.

### Timeline: any stretch of play, after the fact (runs are gone)
- **The Runs tab is the Timeline tab.** Hard Counters draws a line at every login, a dungeon's doors, level ups,
  deaths, bosses, groups and midnight, and counts everything between two lines. Pick **From** and **To** at the top
  of the tab and that span's numbers show at once: active time, gold, XP, what dropped, the best drop. Nothing has
  to be started first, and nothing can be left running by mistake.
- **Bookmarks.** **Keep...** turns the span you picked into a bookmark, kept with its numbers for good (lines expire
  after a while). A dungeon keeps its own as you leave it (5 active minutes or more), as dungeon runs did. A board's
  menu has **Bookmark this** where it had Save as run; a board's Reset keeps one when there was real play.
- **Your runs are bookmarks now**, with their names, numbers and splits. A run you had left open or paused is kept
  as a bookmark with what it had counted up to when it last counted.
- **Draw a line** marks now, to pick later: on the Timeline tab, a board's menu, the minimap button's right-click
  menu, the Overview, or `/hc line [name]`. `/hc bookmark [name]` keeps from your last line to now. `/hc run` and
  splits are gone; `/hc timeline` opens the tab (`/hc runs` still does).
- **The run is the dungeon run.** A tile or board on the run counts from a dungeon's door, then shows the last run
  until the next dungeon. "Only during a dungeon run" replaces "only while a run is open".
- **Which lines From and To offer** (fights, quests and notes are off at first: there are many) is in their menus,
  Lines shown, and in Options, History, Timeline, with **how long lines are kept** and how many bookmarks, each
  with the room it takes.
- **A board on its timer says since when** ("Farming  since 14:02").
- **Update note:** this version renames and adds files. Quit the game fully and start it again; a `/reload` is not
  enough.

### History
- **History takes less room.** With Daily history, long lists are now kept by week, month, year and lifetime
  instead of day by day: every item you loot, every flight route, and breakdowns crossed with zones (a fish in
  one zone, a way of moving in one zone). Totals and short breakdowns (by source, by quality, by zone) are kept
  by day as before. On our test character those long lists by day were most of what history took.
- **What changes on a board:** a tile for **one** item, one route or one kind in one zone no longer counts
  **today**. It reads "kept by week", and its Scope menu says the same. This week, this month, lifetime, the
  board's timer and the session count as before, and so does every total ("Items looted today").
- **Days you already have stay** until they are older than the days you keep, then go as days always did. The
  file shrinks over that time, not at once.
- **Want those by day?** Explorer, Trackers, History..., Advanced, **Detailed** keeps every list by day (and
  takes more room).
- **The Explorer says what is kept.** A tracker's details list what it keeps by day and what by week; a
  reading's periods mark the one its list doesn't keep.
- **You can't go back to an older version over this data and keep writing history.** After this version has
  run, an older Hard Counters stops adding to your history, and may not show it, until you update again. Nothing
  is lost.

### Boards
- **A board can follow the run.** A board's menu, Scope, now has **run**: the dungeon run, from a dungeon's door.
  Its header names the dungeon and shows the run's clock, and its tiles show each dungeon as it goes, then the last
  one. Before your first dungeon it says "no run yet". One tile can take the run too, on any board (its menu, Scope).
- **The board's timer is still the board's timer.** Your boards and tiles count exactly what they counted before;
  the timer is only called by its own name inside now, so "run" can mean the run.
- **Best drop follows a board on the session.** Farmer's Best drop (and any best single value) now has the
  session, the fight and the dungeon run as well as the board's timer: a board on the session keeps it.
- **A board or a tile can follow the fight.** Scope now has **fight**: the fight going on, and after it the last
  fight ("Gold looted, this fight"; Best drop of the last fight). And **pull**: from a fight's start to the next
  fight, so the loot you pick up after the fight is in it. Before your first fight it says "no fight yet".
- **Updating:** a `/reload` is enough for this part. Your boards, tiles and your own presets are moved to the new
  name once, at the first use of each character.

### Tiles
- **Show as Change, for a level.** A Gold owned tile can show how much your gold went up or down over the
  period: "+12g" this session, today, this week. Today's change counts from when your gold is first seen after updating.
- **Show as Time to target.** Any tile with a target counts down to it at your pace: set a target of 200g on a
  Gold in tile and see how long until you've made it. "Pace now" uses your recent pace. With no pace yet the tile
  stays grey; past the target it says "reached".
- **Time to level is now XP gained shown as Time to target.** Your Time to level tiles keep working and become
  that; to add a new one, add XP gained and pick Time to target (or Time to target, pace now) in Show as.
- **A pace dial.** A gauge shown as Trend needs no target: on pace at the top, it swings green to the right when
  you are faster than your average and red to the left when slower.
- **Recent and Trend for the whole account.** An account tile on a board can show your pace now and whether
  you're faster or slower than usual. The pace carries across logins and characters on that board.
- **Recent and Trend for one zone and for a filter.** "Gold looted in Elwynn, recent" counts only your time in
  Elwynn; a set such as "On foot" adds up each kind's pace. Not yet for a set of zones.
- **A bar can show Recent**, like the gauge.
- **A tile's menus say why.** A choice a tile can't take is greyed with the reason ("needs the timer, the run,
  the session or a fight", "not for another character", "kept by week") instead of missing.
- **"~" means estimated.** A number that is partly an estimate gets "~" before it, and Alt+click says how much.
  First case: Traveler's distance and time inside dungeons, where the game gives no position.
- **"as of 2 h ago".** A level read at an earlier login, not yet seen in this one, says when it was read.
- **Alt+click says more**: how much of a number is estimated, a counter counted with known gaps or not yet
  confirmed in game. The Explorer shows the same under a reading's **Quality**, and marks "~" or "(degraded)" on
  its row.
- **Update note:** this version adds a file. Quit the game fully and start it again; a `/reload` is not enough.

### Behind the scenes
- **The timeline in your saved file.** Between two lines it keeps only what changed, every item included. It takes
  some room (fights are kept a day, the rest 10 to 30 days by default: Options, History). Your session and boards'
  timers are checked against it; `/hc report` says how it went.
- **Update note:** this version adds a file too. Quit the game fully and start it again.

### For pack authors
- 0.6 (docs/API.md §5.3, §5.4, DESIGN §24): derived spans: `HC:SpanKinds()`, `HC:Spans(kind, opts)`,
  `HC:RegisterSpanKind`; your own lines: `HC:RegisterLineKind(kind, def)`, `HC:DrawMark(kind, info)`; the clocks in
  one read, `HC:Clock()`; recaps: `HC:Recap(kind | fromLine[, toLine] | { bookmark = id })` and
  `HC:RegisterRecapSection(id, def)`. A bookmark kept on 0.6 carries `census` and `pace`. A reading may say
  `experimental = "why"`: it is off until the player turns it on (`HC:IsExperimental`, `HC:ExperimentalReadings`,
  `HC:SetExperimentalOn`). `HC:Supports("derivedSpans")`, `"recaps"`, `"experimental"`.
- HC-101 P2 (docs/API.md §5.2, DESIGN §22.2): `HC:Marks(opts)` lists a character's lines; `HC:Span(from, to, opts)`
  sums any span between two lines, or a scope (`"session"`, `"run"`, `"fight"`, `"pull"`, `"timer"` with a board);
  `HC:KeepSpan(from, to, label)` keeps one as a bookmark (`src = "span"`). New
  scopes `fight` and `pull` (a reading naming `run`, `session` or `timer` takes them), state `"nofight"`, callback
  `HC_MARK`. `HC:Supports("marks")`, `"fightScope"`.
- HC-101 P4 (docs/API.md §5, DESIGN §22.3): **runs are gone.** The `*Run` and `*Stint` calls, `HC:RunReading(s)`
  and the `HC_RUN_*` callbacks went (no known pack used them; this is the notice). `run` is the dungeon run.
  Bookmarks: `HC:Bookmarks(filter)`, `HC:GetBookmark`, `HC:DeleteBookmark`, `HC:RenameBookmark`, callbacks
  `HC_BOOKMARK_ADDED/CHANGED/DELETED`; `HC:KeepSpan` returns a bookmark id; `HC:DrawLine(label)`, `HC:IsInRun()`.
  A counter's `best = true` replaces `runLive = { max = true }` (still read); `runLive.member` and `runBreakdowns`
  are ignored. `HC:Supports("bookmarks")`; `"runs"`, `"splits"`, `"pause"`, `"records"`, `"stints"` answer false.
- HC-103: `HC:IsDormant(id)` says whether a pack, tracker or feature is in this build but switched off (it
  collects, shows nowhere). A dormant tracker is left out of `HC:Trackers()`, its readings out of `HC:Readings()`.
- CS-15: a reading's `compute` may return `nil, nil, "inapplicable"` to read "n/a" for one member
  (`HC:Supports("computeInapplicable")`).
- DESIGN §21 (docs/API.md §4, §5.1): the scope `timer` is a board's own window; `run` is the character's open run on
  tiles and boards too (`HC:Reading(id, "run")` is unchanged). A reading's `scopes` name kinds: `run` or `session`
  admits the timer, the run and the session alike; `HC:GetReading(id).scopes` lists `run` and `session` both. A
  `best` reading takes clock scopes only (the session keeps a best per counter now). A preset's tile `scope = "run"`
  is read as `"timer"`, so presets keep working. New reading state `"notimer"` (`HC:Reading(id, "timer")`: no
  board's window). `HC:Supports("scopeKinds")`.
- DESIGN §20 (docs/API.md §5.1): the calcs `change` (a whole stock), `toTarget` and `toTargetRecent` (every flow;
  a whole stock), a reading's `toward` and titles for them, `HC:Reading`'s `target` option, an alias's `calcMap`,
  the rule R16 "needs a target"; every stock keeps storage's `first`. A gauge takes `trend` with no target.
  `HC:Supports("change")`, `"paceDial"`, `"toTarget"`.
- DESIGN §19 (docs/API.md §2 to §7): `fact = true` stocks and `HC:ObservedAt`; `ticks = true` readings;
  `value = "member"` readings with `memberLabel`; `HC:EmitEstimate` and `HC:Reading`'s `quality` option (a sixth
  return); every rule between a tile's axes in `Core/Rules.lua` (`ns.Fits`). `HC:Supports("facts")`, `"ticks"`,
  `"memberValues"`, `"quality"`.
- Storage is LibGranaryDB r6. `HC:Supports("setGrains")`; an aggregation set may name its own `grains`; the
  new reading state `"coarser"` with the grain as `note` (docs/API.md §4.1, §5.1; docs/DESIGN.md §18).

## 0.5.0-beta6 (2026-12-07)

### Boards
- **Edit mode lasts through a fight.** A board you're editing stays in edit mode when combat starts, so you can
  finish: drag it by its name bar, change its width, add or change tiles. Before, a stun, a fear, a death or Escape
  in a fight could end it. In a fight Escape is the game's again (your target); use **Done**, or Escape after the
  fight.

### Runs
- **A paused run no longer stops dungeons from recording themselves.** A run you started and paused waits
  outside while the dungeon records its own run, and comes back, still paused, when you leave. Before, it kept
  every dungeon out of the Runs tab until you stopped it. A run you left running still carries on through the
  dungeon, as before.

### The window
- **No more "blocked action" error when you first open the window in a fight.** Opening Hard Counters for the
  first time in a session during combat (the minimap button, say) made the game report that the addon tried to
  call a protected function. The window now waits for the fight to end before it listens for Ctrl+K; until then
  the key is the game's, as it always is in combat.

## 0.5.0-beta5 (2026-12-04)

A beta, **still experimental**. Hard Counters says less in chat, and what it says matters: one line at login,
first-time hints once, and a word when history can't be saved. New in Options: a **Chat** group.

### Chat: informed, not spammed
- **One line at login:** the version, then any news in the same line (a pack loaded, new trackers, a run you left
  open, a new character with no boards yet). After an update it says what you updated from. A `/reload` with no news
  says nothing. Options, Chat: **Version and news** or **Only news**.
- **The Explorer no longer opens by itself** at login when a pack adds trackers: the login line says so, and the
  Explorer marks them New.
- **First-time hints:** what a tile placed, a board made or history switched on means is said the first time only,
  once for the whole account, instead of at every tile. Options, Chat: switch hints off, or **Show hints again**.
- **Leaving a dungeon** says the run was kept, with its active time (Options, Chat, can switch it off).
- **If history can't be saved** this session (the storage is read-only or refused a write), one line says so. It
  used to be silent.
- **A caught error** gets one line a session pointing to `/hc report`, only when nothing else would show it (no
  BugSack, the game's Lua errors off).
- Lines that come by themselves wait for the end of a fight. **Options, Chat, Chat window:** pick the chat tab
  Hard Counters writes to.

## 0.5.0-beta4 (2026-12-03)

A beta, **still experimental**. New checks in Diagnostics for what your stats mean against an enemy's level; no
change to what you see without Diagnostics.

**Saved data:** kept. **Updating:** `/reload` is enough after 0.5.0-beta3 (no new addon files); from an older version,
restart the game client.

### Diagnostics
- **Checks against your target** (for readings planned in Character Stats): whether the level, kind and flags of
  your target, its target, your focus and its target can be read in a fight; whether the game's armor reduction
  follows Classic's formula at your level up to three levels above; whether the two sources of your Defense agree.
  Types, words and match counts only, never a level, a name or a value.
- **Hit tallies:** while you play, misses, dodges, parries, blocks, crits, crushing blows and glancing blows on you
  and on your target are counted by the enemy's level difference (counts only, kept across loads), plus which event
  makes a duel opponent attackable. They let us check the hit tables against Forever without the combat log.

## 0.5.0-beta3 (2026-11-29)

A beta, **still experimental**. Report a problem becomes **Problems & Feedback**, with the address of our new
**feedback site**, and the Guide gets a page on how to tell us what broke or how it plays.

**Saved data:** kept. **Updating:** `/reload` is enough after 0.5.0-beta2 (no new addon files); from an older version,
restart the game client.

### Changed
- **Report a problem is now Problems & Feedback.** Same tab along the bottom, same `/hc report`; it now asks for
  both ("Something broke, or something felt off?") and has the address of our **feedback site** in a box to copy
  (**Select link**, Ctrl+C, paste it in your browser). On the site: **Check a report** shows what your report holds
  before you post it and opens the bug form with your line filled in, **Tell us how it feels** asks eight short
  questions (no report needed), and **Send diagnostics** is for a check we asked you to run.
- **The Guide has a Problems & Feedback page** (`/hc guide feedback`): how to report a problem, how to tell us how it
  plays, what a report holds, and what to do without a GitHub account. Start here, The window, Packs and the
  tutorial's last step point to it.

## 0.5.0-beta2 (2026-11-28)

A beta, **still experimental**. Fixes errors in combat on boards with Character Stats numbers, and adds Copy to board,
Alt+click on the Boards tab's cards, and a Move... submenu on the HUD.

**Saved data:** kept. **Updating:** `/reload` is enough after 0.5.0-beta1 (no new addon files); from an older version,
restart the game client.

### Changed
- **Alt+click a card in the Boards tab** shows how its number is made, the same tooltip as Alt+click on the HUD (any
  other click closes it). The small **?** on the cards is gone; the card's menu still has How it's made. The key is
  the one in Options, Boards ("Explain a number with").
- **Copy to board** on a tile (its menu on the HUD, its card's menu in the Boards tab, More... in the Explorer): a copy
  with the same settings on any board, its own included, or on a new board named after it. The original stays.
- On the HUD, a tile's menu groups its moves under **Move...**: to the top, up, down, to the bottom, to another board.
- The tutorial's HUD step names the Hide tab and Alt+click; the Guide too.

### Fixed
- **In combat, a board with Character Stats numbers logged an error at every redraw** (a tester's report: over two
  thousand in one session; BugSack stayed quiet, the numbers still showed). The game hides those stats in combat and
  0.5's Big and Medium tiles tried to measure them to fit the number and the trend arrow. A hidden value is no longer
  measured: it keeps its size, with no arrow, until the fight ends.
- The HUD tooltip's backup close (a click off its board, for a game client without the click event) never ran.

## 0.5.0-beta1 (2026-11-28)

A beta, **still experimental**. A bigger window with one Help button, boards with a look of their own and two new tile
sizes, "how is this number made" on Alt+click, an Explorer that folds by kind, class boards by role, a Report a
problem tab, and stints are runs again.

**Saved data:** kept (boards, tiles, runs and settings carry over; boards made from the old role, class and schools
boards stay as they are). **Updating:** **restart the game client** (new addon files; `/reload` is not enough).

### The window
- The Hard Counters window is bigger: a little more room inside, and everything in it (text included) drawn about 8%
  larger. If you had changed its scale in Options, your scale stays.
- One **Help** button at the top right replaces the three (help, tour, Grand tour). Its menu: Help for the open
  tab, Tutorial for the open tab, the Full tutorial, and the Guide. Tours are called tutorials now;
  `/hc tutorial <tab>` starts one tab's (`/hc tour` still works).
- **Ctrl+K** puts the cursor in the open tab's search box (the Explorer, Runs, Diagnostics). Out of combat only;
  Options, Windows turns it off.
- Right-click opens a menu in more places (the Help button, and more below).

### Boards on your HUD
- Two new tile sizes: **Big, half width** (a big number in one of two columns) and **Line, half width**. "Half
  width" is now called **Medium, half width**. Any two half-width tiles next to each other share a row, whatever
  their size.
- The board's title row is slimmer (8 px less), on a faint dark strip. A Big tile is only as tall as what it draws:
  without its small graph or comparison line it no longer leaves a gap.
- One colour family on every size: labels grey, numbers white (12 pt on Medium and Line tiles, 10 before), gold for
  the board's name and headings. A Big number too wide for its room steps down a size instead of being cut.
- The trend badge fits every number tile: an arrow on the smaller sizes, arrow and words on Big.
- **Look**, in the board's menu: its opacity, background colour and background opacity, the numbers' colour, and its
  scale. A board that fades (in combat, or until the mouse is over it) now shows at **half of its own opacity**
  (it was a fixed 35% or 30%).
- A tile's menu: **Colour** (its own, or the board's) and **Move to top** / **Move to bottom**.
- Pause, Resume and Reset on a board are **icons** (Options, Boards: "Board buttons as icons" puts the words back).
- Hovering a board shows **Hide** beside Edit: it takes the board off your HUD (it keeps counting) and says in chat how
  to bring it back. Right-click Move, Hide or Edit for the board's menu.
- Menus opened on the HUD no longer say "Only here": "(not on your HUD)", "Take this tile off the HUD".

### How a number is made
- **Alt+click a number on a board** on your HUD: a tooltip says what it counts, over when, how the number is worked out
  and anything that is an estimate. Any other click closes it. With Alt held, a right-click opens the tile's menu.
  The key is in Options, Boards ("Explain a number with").
- In the window: the **?** on a tile's card in the Boards tab, or "How it's made" in its menu and in the Explorer, opens
  the same as a small panel; a click outside or Escape closes it. The Explorer's tile details show it too.

### Runs (the word)
- **Stints are called runs again** (the tab, the board's Save as run, the Visibility rule Only during a run, the Options,
  `/hc runs` and `/hc run`; `/hc stints` and `/hc stint` still work). Nothing is renamed in your saved data.

### Runs: finding them
- The Runs tab finds runs with fields over the list instead of the tree: **Who**, **Where**, **When**, **Length**,
  **From** (a board, a board's Reset, a dungeon, started by hand) and **Counted** (a tracker or one of its numbers,
  runs with splits or with an item list); **Clear** puts them back. A new **From** column says where each came from.
  Runs saved before 0.5 read "Unknown" there.

### Right-click
- Right-click opens a menu on: tabs (help, tutorial, tab labels), column headings (sort), status switches, the
  Explorer's kinds, Overview rows, a board's clock buttons, the packs reminder and the "more boards" panel in the
  Boards tab, and on the HUD the Move, Hide and Edit tabs.

### Explorer
- The list on the left folds like the Auction House's: **Boards** (with Ready-made boards under it), **Tiles** (per
  board, and Displays), **Readings**, **Trackers**, then one entry per other character. A + opens one; what you open
  is remembered. Right-click a kind for Open all / Close all.
- The New board... button left the Explorer (the Boards tab has it; a right-click on Boards in the Explorer too).
- Details say more: a board's rules are switches you can click (in combat, in instances, faded until hovered), with
  its look and what it was made from; a ready-made board shows each tile's size and its value now; a reading says
  what it is counted from, how it can show and which displays fit.

### Fixed
- Opening the **Options** tab froze the Hard Counters window for a while and BugSack logged "insecure scripts exceeded
  execution limit": the settings panel and its frame kept resizing each other. The panel now takes the tab's size and
  opens at once.

### Report a problem
- A new tab along the bottom of the Hard Counters window, **Report a problem**, always there, with or without
  Diagnostics. It replaces the separate report window: `/hc report`, the Overview's **Report...** buttons and
  Diagnostics' **Report** button open it.
- Write a line on what went wrong (optional): it goes in the report as you wrote it.
- The same three boxes as before (your class and addon list ticked, your name not), what the report holds, and the
  text itself, already selected: **Select all** (or a right-click on the text), then Ctrl+C. It says how long the
  report is and when it had to be shortened.
- With Diagnostics loaded: **Run the checks first**, **Mark the log now** and **Open Diagnostics** are right there.
  Without it, the tab says the report is shorter and takes you to the Packs tab.
- **Copy as text** on a run, and **Copy** and **Copy all** on Diagnostics' probes, now show the text in the details
  pane below the list, selected, with **Back to details**; no more separate copy window.

### Class boards
- **Character Stats' ready-made boards are by class and role now:** Warrior (Tank), Warrior (Melee damage), Paladin
  (Healer), Paladin (Tank), Paladin (Melee damage), Hunter (Ranged), Rogue (Melee damage), Priest (Healer), Priest
  (Caster), Shaman (Healer), Shaman (Caster), Shaman (Melee damage), Mage (Caster), Warlock (Caster), Druid (Healer),
  Druid (Tank), Druid (Melee damage), Druid (Caster). Each holds the stats that class watches in that role.
- **They replace the role boards** (Tank (physical), Tank (spell), Melee DPS, Ranged DPS, Caster DPS, Healer (direct),
  Healer (over time)), **the one-per-class boards** and **the schools boards** ("Mage: schools"). Boards you already
  made from them are kept, tiles and all; they are just no longer offered.
- **Tank (spell) has no successor:** resistance is a matter of the fight's gear, not of a role. A Resistance tile is
  still one + Tile away (Character Stats, Resistances).
- New board... lists them under **Your class** and **Other classes**; in Other classes each class has a title row.
  The Explorer's Group column shows the class.
- The tutorial's first-board step names your class's boards. A class with several roles gets a button that asks
  which one ("Make my Druid board..."). A class board you made in 0.4 counts: the step shows it instead of offering
  another.
- Character Stats window: right-click a stat for **Add tile...** (put it on a board) and **Its tracker** (its section
  in the Explorer).

### Packs tab
- Hover a pack for its whole description, its state and its version; the version also shows after its name. One of
  the packs that come with Hard Counters whose version doesn't match says so, in amber.
- A pack that can't load says what it needs ("Can't load: needs ...").
- Turning off a pack whose numbers are on your tiles asks first: those tiles read "needs ..." until it is back.
- "trackers counting" instead of "trackers on": a tracker goes on by itself when you place one of its tiles.
- The tab says your ticks are for this character.
- Right-click a pack, or click its **...**: Turn on or off, **Its trackers** (the Explorer, searched by the pack),
  **Its ready-made boards**.
- Diagnostics is listed last, under **Tools**: it adds no numbers.

Developer notes: `HC:RegisterBoardPreset` takes an optional `role` ("tank", "healer", "melee", "caster", "ranged");
`category = "role"` is still accepted and listed under Roles, after the classes. New for a pack's own window
(`HC:Supports("packMenus")`): `HC:ShowMenu(anchor, items)`, `HC:AddTile(readingId, anchor, arg)`,
`HC:ShowTracker(trackerId)`.

## 0.4.0-beta2 (2026-11-27)

A beta, **still experimental**. One fix to 0.4.0-beta1.

**Saved data:** kept. **Updating:** `/reload` is enough after 0.4.0-beta1 (no new addon files); from an older
version, restart the game client.

### Fixed
- The Boards tab said "Only gold and experience are counted: no pack is on", and Overview listed "No packs chosen",
  while packs were loaded: only a tick in the Packs tab counted. Packs installed through the game's AddOns list now
  count too; the reminder shows only when no pack is loaded.

## 0.4.0-beta1 (2026-11-26)

A beta, **still experimental**. The Hard Counters window is reorganised: new tab names, two new tabs, everything you
can count in one Explorer, and history that comes on with your tiles.

**Saved data:** kept (boards, tiles, trackers, runs and settings all carry over; nothing is renamed on disk).
**Updating:** **restart the game client** (new addon files; `/reload` is not enough). **History:** at the first login
on this version, every tracker that one of your tiles reads is switched on, and gets daily history unless you chose
its history yourself; the chat line names them.

### New tab names
- **Boards** is the old **Overview** tab: your boards as panels, their tiles as cards.
- **Explorer** replaces the old **Boards** and **Trackers** tabs: your boards and tiles, the ready-made boards, every
  reading, the five displays (number, bar, gauge, odometer, mix) and the trackers, in one browser. Pick a kind on the
  left, a row in the middle; its details and actions are below. **Drag the bar between the list and the details** to
  give either more room (double-click: back to the usual split). `/hc trackers` opens it on Trackers.
- **Stints** is the old **Runs** tab ("run" was easy to confuse with a board's timer and the session). It is a browser
  now: click a stint and its numbers, counts, loot, best and splits are below the list (no separate card window), with
  **Rename...**, **Copy as text** and **Delete**. `/hc stint start | stop | pause | resume | split`; `/hc run` still
  works.
- The **Tutorial** button is now **Grand tour**; **Help** and **Tab tour** carry the open tab's name ("Boards help",
  "Boards tour"). The Guide tab's own "Run the tutorial" button is gone.

### New
- **Overview** (a tab along the bottom): where everything stands for this character (packs, trackers, boards on your
  HUD, the open stint, this session, how much history is kept, Diagnostics) and, first, anything that **needs a
  look**, each with the click that fixes it.
- **Options** (a tab along the bottom): the `/hc options` panel inside the window (General, History, Profiles). No
  separate window any more.
- **A line on top of every tab** says what the tab is for.
- **History options** (Options ▸ History): how many **stints are kept** (100 to 2000; 500 by default, was 200), the
  **days of daily totals** a tracker keeps when you didn't choose (14 to 365; 90 by default, was 14), how long
  **hours** and **weeks** are kept for Detailed history, and **when your day ends** (midnight local time by default;
  pick 04:00 if you play late; takes effect at the next reload). Older days and weeks still count in their month,
  year and lifetime totals.
- **Buttons and switches look different.** A red-and-gold button does something; a dark pill with a lamp is a switch
  that shows a state (green on, grey off, amber needs a look), such as **On HUD / Only here** and **Counting / Not
  counting**. Every button and switch has a tooltip.
- **The minimap button's tooltip is live:** this session, the open stint, your boards on the HUD with their first
  tiles, today's net gold, what needs a look; hold **Shift** for every board and tile. It updates while you hover.
- **Boards tab:** a board on its own timer has **Pause / Start** and **Reset** on its panel, and its clock in the
  heading; a bar, gauge or mix tile shows its strip on its card, with the display named; a panel at the end of the
  list says how to add more boards; a player with no pack chosen is reminded.
- **Automatic field notes** on test versions (alpha, beta) and with Diagnostics loaded: at a login, a reload,
  entering or leaving an instance, a level gained, an error and a logout, the moment is noted with a few counts
  (never a value or a name); `/hc report` carries the last 40. With Diagnostics loaded, its probes also run after a
  level, on leaving an instance and after an error, and the first error of a session saves the log. Options ▸
  General ▸ Diagnostics turns it off.

### Changed
- **A new character starts with no boards.** New board... (Boards tab) makes the first one.
- **A pack's trackers go on with their tiles.** Adding a tile, or making a board from a ready-made one, switches its
  tracker on (no question asked) with daily history, unless you chose that tracker's history yourself. The Packs
  tab's **Use these packs** button is gone: a tick is the choice.
- **Hovering a board that is not on your HUD** (Explorer) shows it only faintly where it would be, without the
  flash.
- **All on HUD, All off HUD and Edit all** are gone from the boards list (`/hc edit` and ctrl-click on the minimap
  button still edit every board).
- Profiles are a tab of the options instead of a page of their own in the game's AddOns options.

### Fixed
- The board panels' borders in the Boards tab could vanish while scrolling and the gaps between panels looked uneven
  at small UI scales: the borders are now one screen pixel at any scale.

### For pack authors
- `HardCounters:RegisterWindow` takes `about` (one line on what happens in the tab, shown in the header).
- New aliases: `StartStint`, `PauseStint`, `ResumeStint`, `SplitStint`, `StopStint`, `DiscardStint`, `GetStint`,
  `Stints`, `GetStintRecord`, `DeleteStint`, `RenameStint` (the `*Run` names keep working; `Supports("stints")`).

## 0.3.0-beta3 (2026-11-25)

A beta, **still experimental**. The Fishing basket counts your casts too.

**Saved data:** kept. **Updating:** `/reload` is enough (no new addon files). A Fishing basket board you already made
keeps its tiles: make a new one from New board... ▸ Activity ▸ Fishing basket for the new tiles, or add them with
**+ Tile** (Farming ▸ Fishing).

### New
- **Casts on the Fishing basket.** Every Fishing cast is counted, caught or not: **Fishing casts** (and per hour),
  **Got away** (clicked too early or too late, nothing bit, or the cast was broken), and the **Catch rate**.
- **How long a bite takes.** For every catch, the seconds from your cast to your click: **Average wait for a bite**,
  **Longest wait for a bite**, and **Time waiting for bites** (all of them added up).

## 0.3.0-beta2 (2026-11-25)

A beta, **still experimental**. A fishing board for Farmer, and the five-second rule fixed.

**Saved data:** kept. **Updating:** `/reload` is enough (no new addon files).

### New
- **The Fishing basket** (Farmer; New board... ▸ Activity ▸ **Fishing basket**). Counts what you fish up on the
  board's timer (**Reset** empties the basket): every catch (fish, junk, clams, chests), per hour, a bar of each
  catch with its **count and share**, and the **fish in your bags** with theirs. Turn on the new **Fishing** tracker
  (Trackers tab, Farming) for it to count. A catch is loot from a fishing bobber, as the game reports it; opening a
  clam or chest you fished is not another catch.
- Two readings for any board: **Fish caught** (all, or one catch; per hour too) and **Fish in bags** (every item you
  have fished on this character, or one).

### Fixed
- **The five-second rule** (Character Stats) started on any spell the game didn't give a cost for, so **Fishing**,
  professions and other free casts emptied the bar. It now starts only when you really spend mana: your spell went
  off and your mana fell (either may come first). Free spells, a wand, mounts, food, potions and clearcast spells
  leave the bar full. Where your mana is hidden in combat, the spell's listed mana cost decides, so a clearcast spell
  may still start it there. The rule starts when the cast completes (a channel: when it starts), as in the game.

### For pack authors
- `HC:CounterMembers(counterId, dim)`: the members of a small dimension this character has counted.
- A reading's `mixList = true`: its mix tile lists each part on its own line with amount and share.

## 0.3.0-beta1 (2026-11-25)

A beta, **still experimental**. Nothing lands on your screen unasked any more: boards are made in the window and you
choose what goes on your HUD. The window gains a Packs tab, and Help and a short tour on every tab. Character Stats
reads regeneration, the five-second rule and spell schools side by side.

**Saved data:** kept. One change you will see: tiles that sat under "Window only" in the Overview tab are now on a
board called **Unsorted** (not on your HUD, as before); a board called "Run" made from the ready-made board is now
called "Farming".

**Updating:** restart the game (two new addon files: `/reload` is not enough).

### New
- **Nothing lands on your screen unasked.** A new board is made in the Hard Counters window and stays there, "Only
  here", until you put it on your HUD: tick **Put it on my HUD** in the New board dialog, use the board's **On HUD**
  switch in the Overview tab, or `/hc board <name>`. A new character starts with its Leveling board in the window, not
  on screen. Boards you already have on screen stay there.
- **Make boards and tiles in the Overview tab.** **New board...** at the top; on each board's panel **+ Tile** (pick a
  number by tracker) and a switch that reads **On HUD** or **Only here**.
- **A tile can stay off the HUD while its board is on it.** In Overview, a card's menu has **On HUD**; on a board,
  a tile's menu has **Hide from HUD**. The tile keeps counting and stays on its board in the window (dashed card).
- **Move a board without editing it.** Hover a board on your HUD: a **Move** tab shows above its left corner (drag
  it), **Edit** stays above its right corner. Or hold **Ctrl** and drag the board itself; Options, Boards chooses
  Shift or Alt instead, or switches the key off. Boards stay click-through the rest of the time.
- **The Packs tab.** Choose the packs you want inside the window. A tick counts at once: the game is told, and
  **Reload now** appears when a pack has to be loaded or unloaded (`/reload` does the same). **Use these packs**
  switches on the trackers of the packs you kept, with history off. The tab says what history is and where to turn
  it on. The tutorial has a step for it.
- **Help and Tab tour on every tab.** At the top of the window, beside Tutorial: **Help** is one page about the open
  tab (what it is, what you can do there, how it changes your play), **Tab tour** a few steps through that tab
  alone. Farmer's Ledger, Character Stats and Diagnostics have theirs too. `/hc tour <tab>` does the same.
- **Character Stats: regeneration.** Health regen out of combat and in combat (per 5 seconds, and per second for
  boards), mana per second casting and not casting beside the per-5 readings, mana regen from spirit. Mana regen
  now counts Blessing of Wisdom and Mana Spring, which the game leaves out of its own figure.
- **Character Stats: the five-second rule.** A reading that counts the five seconds after a spell that cost mana,
  until spirit regeneration is back; as a bar it fills while you wait. On every ready-made board of a class that
  casts.
- **Character Stats: more for casters and healers.** Healing crit, spell haste and melee haste as readings. The
  class boards show schools side by side: a warlock's shadow and fire, a mage's fire, frost and arcane, each with
  damage and crit; a priest's holy and shadow; a shaman's nature and fire; a druid's nature and arcane.
- **Character Stats: a schools board per class.** New board..., Your class: "<Class>: schools" has a damage and a crit
  tile for every magic school your class uses. Hunters (arcane, nature, fire, frost) and rogues (nature) get one
  too, and Spell damage and Spell crit now read for them instead of "n/a". The numbers are what the game reports
  per school; a hunter or rogue will often see 0 damage there, since their abilities run on attack power.

### Changed
- "Window only" is gone: every tile is on a board. Deleting a board deletes its tiles (the question says so);
  "Remove from board" became **Hide from HUD** and **Delete tile**.
- A board's status reads **On HUD** or **Only here** (it was "Shown" / "Off"), in the Boards and Overview tabs and in
  `/hc board`. The Boards tab's buttons are Put on HUD / Take off HUD, All on HUD / All off HUD.
- The ready-made board "Run" is called **Farming** ("run" already means a saved stretch of play).
- **Start from** in the New board dialog is a dropdown that looks like one.
- Adding a tile to a board from the Trackers tab no longer puts that board on your screen.
- **`/hc report` now includes your class and your addon list unless you untick them** (both boxes start ticked;
  they were off). Your character's name and realm stay out unless you tick that box. The report window, this
  README and the CurseForge page say so. Why: a tester's report is hard to read without knowing the class, and a
  conflict needs the addon list.
- The Guide and the tutorial say all of the above; the tutorial has 11 steps.

### Not checked in game yet
- Turning packs on and off from the Packs tab uses the game's AddOn calls for one character, and Reload now calls
  the game's reload from our button: if the game refuses, the tab says so and the AddOns list still works.
- The five-second rule reads a spell's mana cost from the game; where it can't, any spell you cast starts it.
- Health regen, mana from spirit and haste use calls this client documents; a call that is missing shows "n/a".
- Per-school spell hit is not offered: the game reports one spell hit number, and the per-school part comes from
  talents.

### For testers
- Play as usual (one fight is enough), then `/hc report`, copy the text and send it to whoever asked. With
  Diagnostics on, the report carries this build's checks of the game's API: spell schools, talents, regeneration,
  mana-per-5 buffs, item stat names.

### For pack authors
- `HC:RegisterWindowHelp(id, def)`: the Help page and tour of your window (docs/API.md §9).
- `HC:ReadingsChanged()` and `HC:Supports("readingsChanged")`: ask boards to redraw for a live reading that moves
  with no event (a timer's progress).

## 0.2.4-beta1 (2026-11-25)

A beta, **still experimental**: Hard Counters now shows you around. A tutorial opens at your first login, with a
first board for your class, and the window gains a Guide tab, the manual inside the game.

**Saved data:** kept.

**Updating:** restart the game (a new addon file: `/reload` is not enough).

### New
- **A tutorial.** The first time you log in with this version a short tour opens, once per account: what a
  reading, a tile and a board are; the boards on your screen (yours flashes); a **first board for your class**, made
  with one click (it needs the Character Stats pack); then the Hard Counters window, opened for you on each tab in
  turn: Overview, Boards, Trackers, Runs, the packs' tabs and the new Guide. Back and Next, close it whenever you
  like. It waits for the end of a fight. Players who already use Hard Counters get it once too.
- **Run it again** with the **Tutorial** button at the top of the Hard Counters window (on every tab), the Guide
  tab's **Run the tutorial** button, or `/hc tutorial`.
- **The Guide tab**, the fifth icon tab of the window: the manual, in the game. Pages: Start here, Concepts, Boards,
  Tiles, The window, Trackers and history, Runs, Packs, Commands, For addon authors. The Commands page lists every
  `/hc` command that is loaded right now, the packs' too, with examples. `/hc guide` opens it; `/hc guide commands`
  goes straight to a page.

### Changed
- The tutorial replaces the one-page welcome a new character got. `/hc welcome` still works and opens the tour. A
  new character on an account that has seen the tour gets its Leveling board and one chat line, as before.

### Developer notes
- A pack's `/hc` subcommand registered with a help line (`HC:RegisterSlash(name, fn, help, owner)`) is listed on the
  Guide tab's Commands page with its owner. API §8, §9.

## 0.2.3-beta1 (2026-11-24)

A beta, **still experimental**: gold and XP become the Hard Counters Basic pack, related numbers merge into one
with a choice on the tile, Character Stats gains the stats it lacked and a board for every role and class, the main
window's tabs swap places, and names say what they count.

**Saved data:** kept. Tiles on "Gold from ...", "Spent on ...", "... looted" and "... rep" move to the readings
those were merged into, with the same choice, calc, look and name.

**Updating:** `/reload` is enough (no new addon files).

### New
- **Hard Counters Basic.** The gold and XP numbers that come with Hard Counters are now a pack of their own name,
  always on, listed with the other packs. Its trackers are called **Gold** and **Experience**. New reading:
  **Level**.
- **Gold out:** all the gold that left this character (repairs, purchases, training, flights, mail, ...), as a
  total or per hour.
- **Pick sources on the tile.** Gold in, Gold out and XP gained count everything by default; a tile's menu picks
  which sources (loot and quests only, say). The sources come from the Farmer pack; without it they are all
  "Unknown". Counting everything, Gold/h keeps its recent rate and trend.
- **Items looted** and **Reputation gained** count everything by default, or one item or faction picked on the
  tile. "... looted" and "... rep" are gone from the lists: these replace them.
- **Character Stats:** main-hand, off-hand and ranged DPS and speed, spell penetration, resistances (one tile per
  school), lowest durability, average item level, and a weapon skill of your choice (any weapon skill or Defense).
  Spell damage and spell crit can show one school; without one they show your best school, as before. New trackers
  **Resistances** and **Gear**.
- **Boards for every role and class** (Character Stats): Tank (physical), Tank (spell), Melee DPS, Ranged DPS,
  Caster DPS, Healer (direct), Healer (over time), and one board per class.
- **Traveler's speeds** switch between yd/s and % of run speed in the tile's menu (**Units**), so the % readings no
  longer fill the lists.

### Changed
- **The Hard Counters window's tabs swap places.** Overview, Boards, Trackers and Runs are icon tabs down the right
  edge; the packs' windows and Diagnostics are the tabs along the bottom (the Tab labels option now applies to
  them). The window's title names the open tab ("Hard Counters: Boards").
- **The New board dialog groups the ready-made boards:** Activity, Roles, Your class, Other classes, then the rest,
  then your own presets.
- **Clearer names** (your tiles keep working): Gold in (was Gold earned), Loot vendor value (was Vendor value), Best
  drop (vendor price), Standing progress: *faction*, In bags: *item*, Average speed (moving), Instant travel (was
  Teleports and blinks), Spirit healer resurrections, Distance to corpse, Melee crit, Hit (melee and ranged), Mana
  regen (casting) and (not casting), Armor, Block chance, and the Defense tracker.
- **Character Stats:** a fist weapon now reads your Unarmed skill when you have no Fist Weapons skill. Its window
  only scrolls when the rows you use don't fit.

### Developer notes
- Readings: `param.optional` (one member or none: none reads the whole total), `param.anyLabel`, `param.anyTitle`,
  `param.members` for a single enum, `param.type = "skill"` with `param.filter`, `hidden`, `foldInto` / `foldArg`,
  `unitOf` / `unitLabel`, `pickTitle`, formatters `seconds` and `decimal`. API §5.1.
- `RegisterBoardPreset` takes `category` (`"activity"`, `"role"`, `"class"`), `class` and `tip`. API §7.
- A pack's window is now a tab along the bottom of the Hard Counters window (API §9).

## 0.2.2-beta2 (2026-11-24)

A small beta, **still experimental**: a clearer `/hc report`, so testers can send everything in one paste.

**Saved data:** kept; nothing in it changes.

**Updating:** `/reload` is enough (no new files).

### New
- **A clearer `/hc report`.** The report window now says what the report is for and lists what is in it before you
  copy it. Three boxes, off each time it opens: include your character's name (with the realm), your class, your
  addon list. With **Hard Counters: Diagnostics** enabled, the report carries its checks of the game's API and its
  travel counts (types, counts and game IDs; no positions, names or chat), so one paste is all a tester sends. The
  Diagnostics console's Report button opens the same window.

## 0.2.2-beta1 (2026-11-24)

The third beta, **still experimental**: every character gets boards of its own (copy one from another character
in two clicks), a new character starts with the Leveling board and a short welcome, and Overview groups your
tiles by board.

**Saved data:** kept. Boards become each character's own: every character that ran Hard Counters before gets a copy
of the boards they all shared, the first time it logs in, timers included. The Overview tab's sections are gone
(see below); your tiles don't change. Your presets stay shared by all your characters.

**Updating:** quit and restart the game after installing (new files; `/reload` is not enough).

### New
- **Each character has its own boards.** What you change on one character's boards no longer changes another's.
- **Copy another character's board:** New board... > Start from > Copy of a board lists your other characters'
  boards (and the boards your characters shared before this version); the Boards tab has an **Other characters**
  list with **Copy to this character...**. The copy is this character's own, with its own timer: change it as you
  like.
- **A new character starts with the Leveling board** in front of it (XP/h, the XP bar, time to level, rested XP,
  gold), instead of the Pocket board. The first new character on your account also gets a short **welcome**: what
  the Hard Counters window holds (Overview, Boards, Trackers, Runs) and how to copy boards; later new characters
  get one chat line. `/hc welcome` shows it again.

### Changed
- **Overview groups your tiles by board.** Each board is a framed panel with its name, its status as in the Boards
  tab (Shown, Off, Hidden...) and its tiles in the board's order; an empty board shows too. Click a board's header
  for that board's actions, as in the Boards tab. Tiles on no board come last under **Window only**, with dashed
  borders. Each card now says its scope (board timer, session, today...) instead of where it is. The sections of
  0.2.1-beta1 are gone: they were named after a board once and then fell out of step with it. Search finds a tile
  by its name or its board's.

## 0.2.1-beta1 (2026-11-23)

The second beta, **still experimental**: the Hard Counters window rebuilt in the spirit of the Auction House, with
Overview (all your tiles) and Boards (every board, easy to find) as its first tabs.

**Saved data:** kept. The first time you log in, your boards' tiles move into your tile collection (the new
Overview tab); the boards look and count exactly as before.

**Updating:** quit and restart the game after installing (new files; `/reload` is not enough).

### New
- **Overview**, the first tab of the Hard Counters window: all your tiles in one place, as cards with their number
  now, grouped in sections (one per board to start with; rename them, make your own) and searchable. Each says
  where it is: "On HUD: Leveling" or "Window only". Click one to edit it (the same choices as on a board), put it on
  a board or move it to another, take it off the HUD, change its section or delete it. **Add tile** picks a number
  from the Trackers tab and adds it here.
- **Boards**, the second tab: every board with its status in words (Shown; Off; Hidden, naming the rule: in
  combat, in instances, only during runs; Off screen? or Tiny? when it may be hard to find), its tiles and mini
  mode. **Hover a board's row and that board shows and flashes** on screen, above the window, until you move away.
  Buttons: Show or Hide, **Show now** (for 20 seconds, whatever its rules), Edit on screen, **Reset position**
  (back to the centre at its normal size), Duplicate, **Save as preset**, Delete; at the top New board..., Show all,
  Hide all, Edit all. The Presets list groups Hard Counters', each pack's and **your own presets**: make a board
  from one, rename or delete yours.
- **The New board dialog**: every way to make a board opens it (the Boards tab, a board's +, the minimap button's
  menu, Options, `/hc board new`). Name it (required, 24 letters at most, and **no two boards share a name**, so
  `/hc board <name>` always finds the right one), start it from a preset, one of yours, an empty board or a copy
  of another board (with tiles of its own), and choose when it shows. It appears at the centre of the screen with a
  flash. `/hc board new <name>` still makes one straight away.
- **Diagnostics: a probes browser** (for testers who help with the game's APIs). The Probes view lists every
  probe by kind (functions, events, client strings, samplers) with the feature it serves and its status (ok,
  missing, error, changed since the last run, secret, never fired, not run yet), filters by both, and shows what
  each kept. Run one or all, Copy one or all (to paste for us), Clear history.

### Fixed
- **The run summary card opened behind the Hard Counters window.** Clicking a run in the Runs tab opened its card
  under the window, so it looked as if nothing happened. The card now opens on top, and comes back on top when you
  click it.
- **Recent rates went negative after Reset.** Resetting a board's timer while it ran could leave its recent rates
  (e.g. "XP/h recent") hugely negative, with a trend like "1087% slower", for hours. Reset now starts them from
  zero, and boards already showing a negative rate correct themselves on their own.

### Changed
- **A board in mini mode names what it shows** ("Gold/h 12g 40s/h 0:42"): a fresh Pocket board used to read only
  "- 0:09".
- **The Hard Counters window is one fixed size.** It no longer resizes, and it stays the same size on every tab
  (a little wider than before, for the new Trackers tab). A tab with more than fits scrolls. A size you dragged
  before is forgotten, and the "Reset its size" option is gone. Windows of their own and popups still resize.
- **New tabs in the Hard Counters window.** Hard Counters' own tabs (Trackers, Runs) stay along the bottom, now with
  icons; Options ▸ Windows ▸ **Tab labels** shows icon and title, the title only, or the icon only. The packs'
  windows (Ledger, Character Stats) and Diagnostics move to **icon tabs down the right edge**, like the profession
  window's; hover one for its name. The window can no longer be dragged so far that its tabs leave the screen.
- **The Trackers tab is rebuilt**, in the spirit of the Auction House: categories on the left (Basics, Farming,
  Travel, Character, and "Not loaded" for data nothing uses), a search box and a **Filters** menu (on, off, with
  history, used by this character, per pack), a list you can sort by name, on, history or size, and below it the
  selected tracker's numbers, each with **Add tile**. The buttons at the bottom follow the selection: **Turn on** or
  **off**, **History...** (keep history, how much and how long, delete it) and **Delete data**. Right-click a
  tracker for the same. Trackers your character has no use for show grey.
- **A tile you take off a board is no longer lost.** A board's tile menu says **Remove from board**: the tile stays
  in the Overview tab (Window only), from where you can put it on a board again, its size kept. Deleting a board
  keeps its tiles there too. Off a board a tile can't use the board's timer, so it counts the session instead.
  `/hc board reset` still starts from nothing.
- **Two boards made from the same preset in one session** no longer share their tiles' extras (until a `/reload`,
  a trend badge switched on one board also showed on the other).
- **The minimap button's right-click menu** reads New board..., Open Boards tab, Edit every board, Options.
  Options ▸ Boards no longer lists a Show and a mini switch per board (they are in the Boards tab), and the Trackers
  tab's "Edit boards" button moved to the Boards tab ("Edit all"). Renaming a board can't take another board's name.

### Developer notes
- `HC:RegisterWindow` takes an `icon` (a texture path or file id): a pack's window is now an icon tab down the
  right edge of the Hard Counters window, with its `title` as the tooltip. The window is a design size (780 × 640);
  a `minHeight` taller than its body makes your tab scroll instead of growing the window. API §9.

## 0.2.0-beta1 (2026-11-22)

The first beta, **still experimental**: things will change, and so may the pack API. Everything from the alpha, plus
a fifth folder, **Traveler**.

**Saved data:** kept. Your boards, runs and history from 0.1.0-alpha1 carry over. A later beta may still reset saved
data; if one does, its entry will say so at the top.

**Updating:** quit and restart the game after installing. The new Traveler folder doesn't load with a `/reload`.

### New
- **Hard Counters: Traveler**, a new pack (first edition): how far you travel and how. Distance on foot, mounted,
  swimming, in a travel form, by flight path and by boat, plus blinks, hearthstones and teleports, measured from
  your position 4 times a second, in fights too; a tile picks which ways of travel it adds up (On foot, Under my own
  power, Everything but teleports, Everything, or tick your own). Time moving, average and top speed (in yards a
  second or as % of run speed), Speed now, farthest without stopping, spacebar jumps, falls, time in the air,
  corpse runs, spirit healer visits, the distance to your corpse while a ghost, and flights taken, flown and the
  longest. Inside dungeons distance is an estimate, out of combat only. Ready-made **Trip** and **Flight log**
  boards. Its trackers start off: switch on *Distance* and *Flights* in the Trackers tab. A new addon folder:
  restart the game after updating (a `/reload` doesn't load it).
- Two more ways to draw a tile (Display, in a tile's menu while editing): **Odometer**, rolling digits for a
  total, and **Mix**, one bar split by kind with each part's share, for readings that count by kind.

### Fixes
- Per-hour numbers, board clocks and gold counts no longer stop when the saved history can't be written: they froze
  for the rest of the session while XP kept counting (gold per hour and time to level read "-"). History missed in
  such a session is still lost.
- The cause of that: storage upkeep failed once any saved total passed about 2.1 billion (gold in copper gets there),
  which switched history off for the session at every login. Fixed (LibGranaryDB r5).
- Percent tiles keep one decimal in combat ("5.2%"), as out of combat; they showed two ("5.20%") and the text
  jumped at every fight's start and end.
- The Hard Counters window's tabs show their whole name ("Character Stats", "Diagnostics"); longer names were cut
  short with "...".

### Developer notes
- Readings and counters take three more formatters: `distance` (yards), `speed` (yards a second) and `speedpct`
  (yards a second shown as a percentage of the 100% run speed, 7 yd/s).
- A reading's parameter can take a set of members instead of one (`param.multi`, with presets and a default): a
  tile then counts the members ticked in its menu ("Includes: ...").

## 0.1.0-alpha1 (2026-11-21)

The first experimental build: Hard Counters, Farmer, Character Stats and Diagnostics in one download.

**Saved data:** start fresh. Data from earlier private test builds is not guaranteed to carry over.

### Hard Counters
- Boards: on-screen panels of readings, each with its own clock (start, pause, reset). Ready-made boards to start
  from, or an empty one.
- Tiles: big number, row, bar toward a target, or gauge; total or per hour; this character or the whole account;
  a target of your own; a trend badge against your usual pace.
- Readings to start with: gold earned, gold owned, net gold, gold per hour, gold from or spent on a source, XP gained,
  XP this level, rested XP, time to level.
- Pick readings from lists, an item in your bags, something you just looted, or a faction.
- Runs: dungeons record themselves; any other stretch of play can be saved as a run.
- History off by default, one switch per tracker to keep day-by-day totals and records.
- Edit a board from its hover tab, or every board with Blizzard's Edit Mode.
- Opens from `/hc`, the minimap button and the game's AddOns menu.
- Its own icon, a gold number sign, on the minimap button and in the AddOn list.
- `/hc report`: a copyable report for bug reports, with no character names.

### Farmer
- The Ledger (`/hc ledger`): money in by source and out by sink, per day.
- Readings: items looted and their vendor value, best drop, reputation gained, "*item* looted", "*item* in bags",
  "*faction* rep" and "*faction* standing" (a bar toward the next standing).

### Character Stats
- Attributes, melee, ranged, spell and defence stats, weapon skills and Defense as readings, with a window of their
  own (`/hc stats`) and Caster, Melee, Hunter and Tank boards.
- In combat, stats the game hides from addons show their last value, marked *in combat*.

### Diagnostics
- On in alpha builds: log, live values, storage, game API checks (`/hc diag`).

### Developer notes
- Pack API version 1, experimental: `HardCounters:RegisterPack`, `RegisterTracker`, `RegisterReading`,
  `RegisterBoardPreset`, `RegisterWindow`, `RegisterSlash` and the rest in `docs/API.md`. It may change before the
  first beta.
