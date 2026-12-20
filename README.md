# Hard Counters

**Put any number you care about on your screen.** Gold per hour, XP to level, how many Linen Cloth you've looted, your
reputation toward the next standing, your crit chance: pick it, drop it on a board, done. History, records and rates
are there when you want them and never in the way when you don't.

Made for **World of Warcraft: Forever**. Since 0.8.0-alpha1 it also loads on the other World of Warcraft games:

| Game | Interface | State |
|---|---|---|
| WoW Forever | 16001, 16002 | Made and played here. |
| World of Warcraft (Midnight) | 120107 | Loads; **not yet seen in game.** Same engine as Forever; Journey's End is blank (level cap 90), skill readings are blank. |
| Mists of Pandaria Classic | 50504 | Loads; **not yet seen in game.** The engine, Basics, Farmer and Traveler; parts of Character Stats are blank. |
| Burning Crusade Classic (Anniversary) | 20506 | As Mists of Pandaria Classic. |
| Classic Era | 11509 | As Mists of Pandaria Classic; closest to Forever in its numbers. |

On every game, what the game can't give stays blank (-) instead of an error, and the Overview tab's *This game*
line says what the game lacks. A report from another game (see [Problems and feedback](#problems-and-feedback)) is
the most useful thing you can send. No game gets combat-log features: Hard Counters is built without the combat log.

> **Pilot release: experimental.** 0.7 is the first proper release, and it is a pilot. Not everything in it has
> been played in game yet: part of the testing is yours. Until 1.0.0 every version is a pilot; the versions go up
> as more of it is played and as the tiles and boards fill out, and no new packs come before then. Things will
> change. A pilot keeps your saved data; if a version ever has to reset it, its changelog says so. Diagnostics and
> automatic field notes are on in every pilot, so a report says enough. Please report what breaks (see
> [Problems and feedback](#problems-and-feedback)).

## What you get

One download, five addon folders. Choose the packs you want in the window's **Packs** tab (or the game's AddOns list).

| Folder | What it does |
|---|---|
| **Hard Counters** | The engine and the boards. Comes with **Hard Counters Basic**, always on: gold in and gold out (by source, if you like), net gold, gold owned, gold per hour, XP gained, XP this level, rested XP, time to level, Journey's End (the time to the level cap), your level. Ready-made Apprentice's pocket, Journeyman's pocket, Leveling and Farming boards. |
| **Hard Counters: Farmer** | Counts what you farm: a money Ledger by source (loot, vendor, quests, mail, ...), items looted (all, or one item) and their vendor value, your best drop, reputation gained (all, or one faction), "In bags: *item*" and "Standing progress: *faction*", and your fishing: each catch's count and share, the fish in your bags, casts, the ones that got away, catch rate and the wait for a bite, on a ready-made Fishing basket board. And every other profession, each with its own board (Herb satchel, Ore cart, Hide bundle, Alembic, Anvil, Enchanter's pouch, Workbench, Tanning rack, Loom, Cookpot, Field kit): what each herb, vein, beast or recipe gave you, item by item, your gathers and crafts, skill-ups, the skill-up rate, the time to your skill cap, and the recipes that still give skill. |
| **Hard Counters: Character Stats** | A character sheet laid out like a tabletop one, three pages: abilities and combat, proficiencies and professions, allies and deeds. Every stat on it is a reading: attributes, melee, ranged, spell and defense stats, weapon damage, speed and skills, resistances, durability and item level, and what your armor, Defense and spell hit mean against your target or a boss. Ready-made boards for every class, one for each role it can play: Warrior (Tank), Druid (Healer), ... |
| **Hard Counters: Traveler** | Counts how you travel: distance on foot, mounted, swimming, by flight path and by boat, instant travel such as blinks and teleports (each tile picks which), time moving, average and top speed (in yd/s or % of run speed), speed now (in combat too), jumps, falls, time in the air, corpse runs and flights. Ready-made Trip and Flight log boards. |
| **Hard Counters: Diagnostics** | A console for finding problems: log, live values, storage use, game API checks. On in pilot, alpha and beta builds (every version before 1.0.0) so reports are useful; untick it in the Packs tab if you don't want it. |

## Getting started

1. Install through the CurseForge app (a pilot is a Release there; set the addon's release type to **Alpha** to
   get the test builds between pilots too), or unzip the download into
   `World of Warcraft\_forever_\Interface\AddOns` (another game: its own folder, such as `_retail_` or
   `_classic_era_`). After installing or updating, restart
   the game: a new addon folder doesn't load with a `/reload`.
2. Log in. A short **tutorial** opens: your pocket board on screen, a board for your class, then the Hard
   Counters window tab by tab. Close it whenever you like; `/hc tutorial` or the window's **Help** button (Full
   tutorial) runs it again.
   A new character starts with one board on screen, a pocket (a one-line board; hover it for the rest): the
   **Apprentice's pocket** while levelling (XP/h, time to level, Journey's End, gold/h, net gold/h), the
   **Journeyman's pocket** at the level cap (gold/h, net gold/h, gold owned and, with Farmer, loot value,
   reputation and best drop). The **Boards** tab's *New board...* makes more.
3. Open Hard Counters with **`/hc`**, the **minimap button**, or the game's **AddOns menu**. Its **Guide** tab is the
   manual: the concepts, boards and tiles, history, the timeline, the packs and every command. The **Overview** tab (along
   the bottom) says where everything stands, and what needs a look; **Options** sits beside it.

**Boards** are the panels that stay on screen while you play. Each one holds tiles, and each tile shows one reading.

- **Add a board:** right-click the minimap button, then *New board* (blank or from a ready-made one).
- **Edit a board:** hover it and click its *Edit* tab, or open Blizzard's Edit Mode to edit them all.
  - `+` adds a reading: pick from the list, an item from your bags, a recent loot or a faction.
  - Right-click a tile to change it: big number, row, **bar toward a target**, **gauge**, total or per hour,
    character or whole account, or a target of your own.
- **Where a number comes from:** Alt+click it (on a board, a card in the Boards tab, the Explorer or the character
  sheet): a note says how it is made, with a small table of the amounts behind it.
- **The board's clock:** start, pause and reset the board's timer; a tile can follow the board (this session, today,
  this dungeon run...).
- **The timeline:** Hard Counters draws a line at every login, dungeon door, level up, boss and more, and counts
  everything between them. The **Timeline** tab picks any span, *From* one line *To* another, after the fact, and
  keeps it as a **bookmark**. Dungeons bookmark themselves as you leave; a board can bookmark its clock's stretch.
- **Recaps, with nothing to start:** the Timeline tab also lists your sessions, dungeon runs, boss fights, levels
  and the laps between lines you drew, read straight off the timeline. Click one for its recap: your headline
  number against your last ones like it, what happened inside, and how it went over time. `/hc recap` says the
  newest in chat.
- **Experimental readings are off until you turn them on.** A few numbers we don't trust yet (estimates, or ones a
  tester's game got wrong) wait under **Explorer ▸ Readings ▸ Experimental**, each with the reason.
- **Everything counts from the start.** Every tracker is on as soon as its pack is loaded. Don't want something
  counted? **Explorer ▸ Trackers**, select it, click **Counting**: off, it counts nothing and costs nothing.
- **History comes with your tiles.** Placing a tile starts daily totals for its tracker (90 days by default),
  unless you chose that tracker's history yourself. The **Explorer** tab lists every tracker with what it keeps and
  what it takes on disk; **Options ▸ History** sets how long days, hours and weeks are kept, how many bookmarks
  are kept, how long your timeline's lines are kept, and when your day ends.

### Commands

| Command | |
|---|---|
| `/hc` | Open the Hard Counters window |
| `/hc tutorial` | The full tutorial, from its first step; `/hc tutorial <tab>` that tab's own |
| `/hc guide` | The Guide tab (`/hc guide commands`: straight to a page) |
| `/hc boards`, `/hc explorer`, `/hc timeline`, `/hc overview`, `/hc options` | Those tabs (`/hc trackers`: the Explorer on Trackers) |
| `/hc board` | List your boards; `/hc board <name>` puts one on your HUD or takes it off; `/hc board new` makes one |
| `/hc line [name]`, `/hc bookmark [name]` | Draw a line on your timeline now; keep from your last line to now as a bookmark |
| `/hc recap [session, run, boss, fight, level, day, lap]` | What the newest one came to, in a few chat lines |
| `/hc news` | The What's new tab: what changed in this version and the ones before |
| `/hc ledger` | Farmer's money Ledger |
| `/hc stats` | The Character Stats window: your character sheet |
| `/hc edit` | Edit every board |
| `/hc report` | The **Problems & Feedback** tab: a report to copy and paste for bug reports, with what is in it, and the feedback site's address |
| `/hc diag` | The Diagnostics console |
| `/hc help` | Every command (the Guide tab's Commands page lists them too, with examples) |

## Good to know

- **Combat.** WoW: Forever hides many character stats from addons during combat. Single-value stats keep updating;
  the rest show their last value, marked *in combat*, until the fight ends.
- **Nothing leaves your computer.** Addons have no network access. The **Problems & Feedback** tab (along the bottom of
  the Hard Counters window, or `/hc report`) only shows text for you to copy, with a list of what is in it.
- **What a report holds.** Versions, error and warning counts, which packs are loaded, storage sizes and, with
  Diagnostics on, its checks of the game's API (types, counts and game IDs: no amounts, no positions, no chat). It
  also holds **your character's class and the list of addons you have installed, unless you untick those two
  boxes** in the Problems & Feedback tab, your character's name and realm **only if you tick that box**, and the line
  on what went wrong if you write one. Whatever you paste into a public bug report is public.
  [Your data](https://ibourlakos-yolt.github.io/wow-hard-counters/privacy.html) on the feedback site says the rest.
- **Saved data** lives in `HardCountersDB` and `HardCountersSettings` (WTF folder). A pilot keeps it; if a version
  ever has to reset it, its changelog says so.
- **The packs' API is experimental.** Other authors can build packs on Hard Counters, but the API may still change.

## Problems and feedback

Everything goes through the **[feedback site](https://ibourlakos-yolt.github.io/wow-hard-counters/)**. In game, the
**Problems & Feedback** tab (along the bottom of the Hard Counters window, or `/hc report`) has its address in a box:
**Select link**, Ctrl+C, and paste it in your browser.

**Something broke:**

1. In the **Problems & Feedback** tab, say in a line what went wrong if you like, then **Select all** and Ctrl+C. With
   **Hard Counters: Diagnostics** enabled the report also carries its checks of the game's API, which helps most
   (**Run the checks first** makes them fresh).
2. On the site, **[Check a report](https://ibourlakos-yolt.github.io/wow-hard-counters/report.html)**: paste it and
   see what it holds before you post it (it never leaves your browser). It then opens the
   [bug form](https://github.com/ibourlakos-yolt/wow-hard-counters/issues/new?template=bug.yml) with your line filled
   in: paste the report there, with what you expected.
3. If BugSack or the game showed an error, include that too.

**Tell us how it feels:** eight short questions in
[Discussions](https://github.com/ibourlakos-yolt/wow-hard-counters/discussions/new?category=feedback), no report
needed. **Asked to run a check?** Use the
[diagnostics form](https://github.com/ibourlakos-yolt/wow-hard-counters/issues/new?template=diagnostics.yml).

<!-- dormant: playtest quests (they sleep everywhere until they are ready; docs/DESIGN.md §23). Put this back with them:
**Want to help us test?** Pick a **[playtest quest](https://ibourlakos-yolt.github.io/wow-hard-counters/quests.html)**
(ride a mount, take a flight, run a dungeon...), play it, and turn the report in on the diagnostics form. Reports
that teach us something earn points and a place in the Hall of supporters, if you want one.
-->

No GitHub account? Leave a comment on the [CurseForge page](https://www.curseforge.com/wow/addons/hard-counters) and
we'll take it from there.

## How it's made

Hard Counters is designed, directed and play-tested by Yolt Labs. Most of its code and documentation is written with
**Claude**, Anthropic's AI, through Claude Code, working from that design. Every change is reviewed and has to pass
the automated tests and lint. Until 1.0.0 every release is a **pilot**: it is played in game before it ships, but not
every part of it has been, and players help test the rest. Alpha and beta builds between pilots can go out before
they have been played. Commits written with Claude say so in a
`Co-Authored-By: Claude` line, so the history shows which ones.

## License

Open source under the [MIT License](LICENSE), © 2026 Yolt Labs. The libraries in `HardCounters/Libs` keep their own
licenses ([Libs/README.md](HardCounters/Libs/README.md)).

---

## For developers

The engine generalises the damage-meter idea to any statistic: capture sources → LibGranaryDB storage → views →
displays, with a public API for packs.

- Design: [docs/DESIGN.md](docs/DESIGN.md); trackers, history and boards: [docs/TRACKERS_AND_BOARDS.md](docs/TRACKERS_AND_BOARDS.md)
- Public API for packs (experimental): [docs/API.md](docs/API.md); the pack contract: [docs/PACKS.md](docs/PACKS.md)
- Layout: `HardCounters/` (engine, Basics (the Hard Counters Basic pack), boards, embedded libraries), `HardCounters_Diagnostics/`, and the packs in
  `packs/Farmer`, `packs/CharacterStats` and `packs/Traveler` (each with its own tests, lint and docs).
- Tools: `tools\test.ps1`, `lint.ps1`, `link.ps1`, `link-sv.ps1`, `package.ps1` (the bundle zip), `bump.ps1` (one
  version everywhere), `sync-libs.ps1`, `decode-report.ps1`, `draw-icon.py` (the icon and logo, drawn in code; WSL,
  Pillow). Development setup: [docs/DEV_SETUP.md](docs/DEV_SETUP.md)
- CI ([.github/workflows/ci.yml](.github/workflows/ci.yml)): busted and luacheck on PUC Lua 5.1 for the engine and
  each pack on every push; a `v*` tag builds the zip, attaches it to a GitHub release (a pre-release for alpha,
  beta and rc versions) and uploads the same zip to CurseForge (`tools/curseforge.ps1`).
- WoW API we call: [docs/WOW_API.md](docs/WOW_API.md); API verdicts: [docs/api-surface.md](docs/api-surface.md);
  research: [docs/research.md](docs/research.md)
- Open work and bugs: [GitHub Issues](https://github.com/ibourlakos-yolt/wow-hard-counters/issues). Design notes
  name work items as HC-n, FM-n and CS-n; the queue behind those IDs is kept in the developers' working notes.

Embeds `../LibGranaryDB` (LibStub `LibGranaryDB-1.0`; its guide is `../LibGranaryDB/docs/API.md`).
