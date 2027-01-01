# Hard Counters: Character Stats — design document

> **Status:** phase 1 built (2026-11-19, live readings; more stats, resistances, gear and role and class boards
> 2026-11-24, §8; the window became a character sheet 2026-12-17, §8 "As built (2026-12-17)"). The concept below dates from 2026-11-15. Asked for by the user on 2026-11-15 as a new pack "for a detailed
> collection of character stats tracking", to be **really detailed**, in the spirit of the "Forever Extended Character
> Stats" addon (§2.1).
>
> **Depends on** Hard Counters' trackers, readings and boards
> ([`../../../docs/TRACKERS_AND_BOARDS.md`](../../../docs/TRACKERS_AND_BOARDS.md), HC-17, HC-18,
> HC-19), built 2026-11-15, and on three small Hard Counters additions found by reading the code on 2026-11-18:
> HC-26 (`ObserveCtx`), HC-27 (login min and max for stocks), HC-28 (reading states for "in combat" and "doesn't
> apply"). **Don't write pack code before those exist.**
>
> **Decided 2026-11-18 (user):** one stock counter per API stat (§4.1), not one counter per tracker with a `stat`
> dimension.
>
> **2026-11-18, later:** Hard Counters' direction changed (its DESIGN §16: windows per tile, readings with a
> parameter); that work comes before this pack. A review the same day proposed a smaller phase 1 (§10, undecided).
>
> **Related:** Hard Counters [`PACKS.md`](../../../docs/PACKS.md) (the
> pack contract), [`api-surface.md`](../../../docs/api-surface.md) (API verdicts).

---

## 1. Purpose and the honest pitch

Track the whole character sheet, in more detail than the default pane shows: attributes, melee, ranged, spell per
school, defence, avoidance, regeneration, resistances, health and power, gear. Show any stat on a board, and, with
history on, show how it changed.

**Live stat display alone is table stakes.** Extended character-sheet addons already list these stats next to the
paper doll (§2.1). Matching their breadth is the entry ticket (§3 is a superset of both); it wins nobody by
itself. What none of them does, and Hard Counters can:

1. **Any stat on any board,** next to Gold/h or XP/h, in the same edit mode, in combat-friendly mini mode. The
   reference addons live inside the character window: you see your hit chance only with the pane open.
2. **Progression:** each stat at every level and by day ("spell power by level", "crit since launch"). Needs history
   (off by default, §7).
3. **Records with context:** "most attack power ever: 1,204, in Blackrock Depths, 6 buffs active". World-buff stacking
   is a big part of classic culture; a record board for it is fun and unique.
4. **Gear versus buffs:** stats split into *unbuffed* (base and gear) and *buffed* (right now). History stores
   unbuffed values, so a charted line shows real gear progress, not who buffed you.
5. **Upgrade deltas:** after an equipment change, what changed: "+12 spell power, +0.8 % crit, −0.4 % miss vs boss".
6. **Thresholds that matter:** hit cap against bosses, crit immunity (defence), each shown as met or not, not left
   to the player's arithmetic.

## 2. Identity

| | |
|---|---|
| Title | **Hard Counters: Character Stats** |
| Repo | `packs/CharacterStats` in the Hard Counters repo (merged 2026-11-20) |
| Addon folder | `HardCounters_CharacterStats/` |
| Pack name / namespace | `CharacterStats` / `hcstats` |
| Queue IDs | `CS-n` |
| Built on | Hard Counters' public API only (PACKS rule) |

### 2.1 Reference addons (read 2026-11-15)

| Addon | What it shows | Notes |
|---|---|---|
| **Forever Extended Character Stats** (Naw993, CurseForge, v1.3.0, Forever 1.60.1) | A flat list of about 20: four attributes; melee damage, speed, attack power, crit, hit "where available"; ranged damage, speed, attack power, crit; spell damage, crit, hit "where available"; mana regeneration; armour, dodge, parry, block; max health and resource | An "Expanded Stats" panel on the Character window, live while it's open; restricted values show "Protected" or "—". No per-stat toggles. **All Rights Reserved:** read its description only, never its code |
| **Extended Character Stats** (BreakBB, Classic, TBC and WotLK clients; MIT) | About 90 values: movement speed; melee attack power, crit, hit bonus, miss vs same level and vs boss, glancing chance and damage vs same level and vs boss, attack speed per hand; ranged equivalents; defence: armour, crit reduction (melee, ranged, spell), avoidance and vs boss, enemy miss chance and vs boss, defence, block chance and value, parry, dodge; regen: MP5 from items, spirit, buffs, while casting, not casting; spell: base damage, bonus healing, and per school (arcane, fire, frost, holy, nature, physical, shadow) damage, crit, hit bonus, miss vs same level and vs boss | Rows appear only when they apply (block and parry for classes that can, regen for mana users, off-hand for dual-wielders); every stat can be hidden, per character; client checks hide stats a client lacks. Its structure was read from the module layout, not copied |

Sources: [Forever Extended Character Stats](https://www.curseforge.com/wow/addons/forever-extended-character-stats),
[Extended Character Stats (CurseForge)](https://www.curseforge.com/wow/addons/extended-character-stats),
[Extended Character Stats (GitHub)](https://github.com/BreakBB/ExtendedCharacterStats).

## 3. The stat catalog

Every row is a reading the player can put on a board. **Source:** *API* = read directly; *derived* = computed from
API values with a formula (an estimate until the formula is verified on Forever, CS-7; labelled "≈" per the
feasibility policy). Derived values are **never stored**: history keeps the API values they come from, so a
corrected formula fixes the past too. **Built** in a row means it is a reading now (§8, with the reading's name).

### 3.1 General

| Stat | Source |
|---|---|
| Level, movement speed (% of run speed) | API (`UnitLevel`, `GetUnitSpeed`). Not in this pack: Level is Hard Counters Basic's (`hc:level`, 2026-11-24), movement speed Traveler's Speed now |
| Max health, max mana / rage / energy | API (`UnitHealthMax`, `UnitPowerMax`) |
| Health regeneration out of combat | derived (spirit) |

### 3.2 Attributes

| Stat | Source |
|---|---|
| Strength, agility, stamina, intellect, spirit: **base, from gear, from buffs (+/−), total** | API (`UnitStat` returns the split) |

### 3.3 Melee

| Stat | Source |
|---|---|
| Attack power (base, bonus) | API (`UnitAttackPower`) |
| Damage range and DPS, main hand and off hand | API (`UnitDamage`). **Built** 2026-11-24: Main-hand DPS, Off-hand DPS (the range's average ÷ speed; the range itself isn't shown) |
| Attack speed, main hand and off hand (off hand only when dual-wielding) | API (`UnitAttackSpeed`). **Built** 2026-11-24: Main-hand speed, Off-hand speed |
| Weapon skill, main hand and off hand | ~~no source~~ API (`C_SkillInfo`, CS-8 answered 2026-11-19; §9.6). **Built:** Main-hand skill, Off-hand skill (2026-11-19); Weapon skill: pick a skill, any weapon skill or Defense (CS-13, 2026-11-24). A fist weapon reads Unarmed when there is no Fist Weapons line (CS-12) |
| Crit chance | API (`GetCritChance`). **Built:** Melee crit |
| Hit bonus | API: `GetCombatRatingBonus(CR_HIT_MELEE) + GetHitModifier()`, as Blizzard's Forever character panel (`PaperDollFrameStats.lua`) adds it. **Built:** Melee hit (2026-12-19: was the modifier alone, so +hit rating from gear was missing; a tester's report). A sum of two calls: no live pass-through in combat, its last plain value, stale |
| Miss chance vs same level, vs boss (level + 3); dual-wield penalty applied | derived (hit bonus, weapon skill) |
| Glancing blow chance and damage, vs same level and vs boss | derived (weapon skill) |
| Dodge and parry chance of the target, vs boss | derived (weapon skill) |
| **Hit cap vs boss: met / short by x %** | derived |
| Haste, expertise, armour penetration (each only if the API returns them) | API (`GetHaste`, `GetExpertise`, ...) |

### 3.4 Ranged (hunters, warriors and rogues with a ranged weapon)

| Stat | Source |
|---|---|
| Ranged attack power | API (`UnitRangedAttackPower`) |
| Damage range, DPS, speed | API (`UnitRangedDamage`). **Built** 2026-11-24: Ranged DPS, Ranged speed |
| Ranged weapon skill | ~~no source~~ API (`C_SkillInfo`, CS-8); §9.6. **Built:** Ranged skill (2026-11-19) |
| Crit chance | API (`GetRangedCritChance`) |
| Hit bonus | API: `GetCombatRatingBonus(CR_HIT_RANGED) + GetRangedHitModifier()` (Forever splits it, as the panel does). **Built** 2026-12-19: Ranged hit (`rhit`), on the Hunter ranged preset in place of melee hit |
| Miss chance vs same level, vs boss; hit cap vs boss | derived |

### 3.5 Spell (casters and hybrids)

| Stat | Source |
|---|---|
| Base spell damage, bonus healing | API (`GetSpellBonusDamage`, `GetSpellBonusHealing`) |
| **Per school** (arcane, fire, frost, holy, nature, shadow, and physical where it applies): damage bonus, crit chance | API (`GetSpellBonusDamage(school)`, `GetSpellCritChance(school)`). **Built** 2026-11-24: Spell damage and Spell crit take an optional school (the six, not physical); none is the best school |
| Spell hit bonus (global, and per school if talents differ) | API: `GetCombatRatingBonus(CR_HIT_SPELL) + GetSpellHitModifier()` (2026-12-19, as the panel). Per-school talents (e.g. a school's own +hit) are not in either call: open |
| Miss chance per school vs same level, vs boss; spell hit cap vs boss | derived. **Built** 2026-11-30 (CS-15): Spell miss, Spell hit to cap, against the target or a picked opponent (one number: the game has one spell hit) |
| Spell penetration, haste (only if the API returns them) | API (`GetSpellPenetration`, `UnitSpellHaste`). **Built** 2026-11-24: Spell penetration (casters, when the call exists); haste not |

### 3.6 Regeneration (mana users)

| Stat | Source |
|---|---|
| Mana regen while casting and not casting | API (`GetManaRegen`). **Built:** Mana regen (casting), Mana regen (not casting) |
| MP5 from gear, from spirit, from buffs | derived (gear from item stats or the API split; spirit from the formula) |
| Five-second-rule state (live) | derived from `UNIT_SPELLCAST_SUCCEEDED`, live only |

### 3.7 Defence and avoidance

| Stat | Source |
|---|---|
| Armour; physical damage reduction vs same level and vs boss | API (`UnitArmor`); reduction derived. **Built:** Armor; Armor reduction against the target or a picked opponent (CS-15, the game's own figure) |
| Defence skill | ~~no source~~ API (`C_SkillInfo`, CS-8); §9.6. **Built:** Defense (2026-11-19) |
| Dodge, parry, block chance (parry and block only for classes that can) | API (`GetDodgeChance`, `GetParryChance`, `GetBlockChance`). **Built:** Dodge, Parry, Block chance |
| Block value | API (`GetShieldBlock`) |
| Crit reduction (melee, ranged, spell); **crit immune vs boss: yes / short by x defence** | derived (defence). **Built** 2026-11-30 (CS-15): Enemy miss and crit on you, Crushing blows on you, Defense to crit immunity |
| Avoidance total, vs same level and vs boss; enemy miss chance, vs same level and vs boss | derived |
| Resilience (only if the API returns it) | API |

### 3.8 Resistances

| Stat | Source |
|---|---|
| Fire, frost, nature, shadow, arcane: base and buffed | API (`UnitResistance`). **Built** 2026-11-24 (CS-14): one reading, Resistance, the school picked on the tile; the buffed total only |
| Average resist % vs same level and vs boss, per school | derived |

### 3.9 Gear

| Stat | Source |
|---|---|
| Average item level (equipped), if Forever returns it | API (`GetAverageItemLevel`). **Built** 2026-11-24: Average item level (equipped, else overall) |
| Gear score, Item level sum | **Built** 2027-01-01 (CS-28, 0.7.4-beta2), see "Gear score and item level sum" under §8 |
| Lowest durability % and the slot | API (`GetInventoryItemDurability`). **Built** 2026-11-24: Lowest durability, in %; the slot isn't named yet |
| Set pieces worn per set (tooltip-free where the API allows) | API, later |

### 3.10 What applies to whom

Like the Classic reference addon, rows appear only when they mean something: block and parry for classes that can,
off-hand rows when dual-wielding, regeneration for mana users, ranged for classes with a ranged slot in use, "if
present" rows only when the API returns a non-zero value for this character. In the Trackers window, hidden rows
are listed under "Not used by this character", so nothing looks missing by accident. Per-stat visibility comes
free: a stat is shown where the player puts it (boards) and in the pack's own window (§6). Readings have no
"applies to this character" rule yet; it is part of HC-28.

## 4. Trackers and counters

| Tracker | Catalog sections | Default | Built (live readings, §8) |
|---|---|---|---|
| **Attributes** | 3.1 (health, power, level), 3.2 | off (*New*) | 2026-11-19 (no level: Hard Counters Basic has it) |
| **Melee** | 3.3 | off | 2026-11-19; weapon DPS, speed and Weapon skill: pick a skill 2026-11-24 |
| **Ranged** | 3.4 | off | 2026-11-19; DPS and speed 2026-11-24 |
| **Spell** | 3.5, 3.6 | off | 2026-11-19; by school and spell penetration 2026-11-24 |
| **Defense** (id `hcstats:defence`; shown "Defence" until 2026-11-24) | 3.7 | off | 2026-11-19 |
| **Resistances** (`hcstats:resist`) | 3.8 | off | 2026-11-24: Resistance, one school picked |
| **Gear** (`hcstats:gear`) | 3.9 | off | 2026-11-24: Lowest durability, Average item level |

### 4.1 One stock counter per API stat (decided 2026-11-18)

Every value the API returns (§3 rows marked *API*) is **its own stock counter**, `hcstats:<stat>`, written with
`HC:Observe`. That's about 70 counters for the whole catalog (the exact list is part of CS-4), for example
`hcstats:str`, `hcstats:str.buffed`, `hcstats:ap`, `hcstats:spelldmg.fire`, `hcstats:spellcrit.fire`,
`hcstats:dodge`, `hcstats:res.fire`.

**Why not one counter per tracker with a `stat` dimension** (the earlier plan). Read in the code on 2026-11-18
(it closed CS-2):

1. **The library's half was fine.** LibGranaryDB keeps `last`, `min`, `max`, `twa` and the `twa` carry per tuple
   (`LibGranaryDB-1.0/Core/Store.lua`, the stock branch of the write path).
2. **The grand total breaks it.** LibGranaryDB always stores the grand-total set `{}` (`Core/Registry.lua`,
   "the grand total"); a definition can't leave it out. With a `stat` dimension every observation of every stat
   also lands in that one tuple: its `max` is whichever stat has the biggest number (max health), its `last` is the
   stat read last, and `OnNewExtreme` fires "records" for it. A stock's dimension must split **one** quantity
   (a stat by level), never hold different quantities.
3. **Hard Counters reads one value per counter.** Readings name a counter and a measure, with no member filter;
   `HC:Observe` keeps one last value per counter for the `login` and `now` scopes (`ns.lmem`, `Core/Registry.lua`
   and `Core/Readings.lua`). With a `stat` dimension a "Strength now" tile would show whatever stat was written
   last. Fixing that would mean per-member memory and filters in the engine, for no gain.

**Cost:** a counter on a tracker that is off, or on with history off (Live only, the default), isn't registered in
LibGranaryDB at all: about 70 counters cost nothing on disk until the player turns history on. With history on, each
stat is one small stock (one tuple per level per bucket), far below the root budget.

### 4.2 Counter shape

| Field | Value |
|---|---|
| `kind` | `"stock"` |
| `measures` | `last`, `min`, `max`, `twa` |
| `dimensions` | `{ { name = "level", cap = 64 } }`, aggregations `{ { "level" } }`: "this stat at each level". The grand total is then the stat itself, which is what it should be. `form` (druid forms, warrior stances) is a later option, as a second dimension on the same counter: forms change stats a lot |
| `context` | buffed counters only: `{ max = { "zone", "buffs" } }` (`buffs`: a short capped list of active buff names, one string) |
| `formatter`, `accuracy`, `feasibility` | per stat: `"percent"` for chances, `"exact"` for API values |

- **Only API values are counters.** Derived rows (§3) are **computed readings** (`compute` over other readings,
  `inputs` listing them; built in HC-17), never stored, so storage stays small and a corrected formula (CS-7) fixes
  the past too.
- **Unbuffed vs buffed: two counters,** `x` (unbuffed) and `x.buffed`, never a `buffed` dimension (same grand-total
  problem as §4.1). History is meant for the unbuffed counter (gear progress); records for the buffed one. Where
  the API gives only a buffed value (everything but attributes and resistances, §5), the stat has one counter
  until CS-3 finds an unbuffed source; its title says "buffed".
- **Trackers list counters,** one tracker per catalog section (table above). A computed reading may read counters
  of another tracker (spell miss vs boss needs level, from Attributes); list such a counter in both trackers, so it
  counts while either is on.
- **Records:** lifetime `max` of the buffed counters with context, through `OnNewExtreme` → `HC_NEW_RECORD` (at
  most once per counter per 10 s, deferred). Writing context needs **`HC:ObserveCtx` (HC-26)**: LibGranaryDB has
  `Handle:ObserveCtx`, Hard Counters doesn't expose it yet. Lifetime records live in storage, so they need at
  least the `lifetime` history preset; Live only gives the login maximum (HC-27). The record toast is opt-in.

## 5. Capture

- **Event-driven, sampled out of combat.** Events: `UNIT_STATS`, `UNIT_AURA` (player), `PLAYER_EQUIPMENT_CHANGED`,
  `UNIT_ATTACK_POWER`, `UNIT_RANGED_ATTACK_POWER`, `UNIT_ATTACK_SPEED`, `UNIT_DAMAGE`, `UNIT_RESISTANCES`,
  `UNIT_MAXHEALTH`, `UNIT_MAXPOWER`, `PLAYER_LEVEL_UP`, `COMBAT_RATING_UPDATE`, `SPELL_POWER_CHANGED`,
  `SKILL_LINES_CHANGED` (weapon and defence skill), `UPDATE_INVENTORY_DURABILITY`, `PLAYER_REGEN_ENABLED`. **All of
  them fire on Forever, none with a secret argument** (CS-1, in-game run 3, 2026-11-15).
- **All through `RegisterSource` with `feeds`,** so a tracker that's off costs nothing (Hard Counters decision 8).
- **Debounced:** an event marks its trackers dirty; one read per tracker at most every second, and only for trackers
  that are on. An unchanged stat isn't observed again. Built from Hard Counters' own pieces: the event sources only
  set dirty flags, and one **poll source per tracker** (interval 1 s, `feeds` = that tracker's counters) reads the
  dirty ones out of combat. A tracker that is off pauses its poll and unregisters its events.
- **Combat: stats are secret in combat** (CS-1, run 3: one in-combat probe run, four outside). Every return of
  `UnitStat`, `UnitArmor`, attack power, damage, speeds, crit, hit, haste, expertise, penetration, ratings, spell
  bonus damage and healing, mana regen, dodge, parry, block is secret in combat and a plain number out of it. Never
  secret: `GetAverageItemLevel`, `UnitHealthMax`, `UnitPowerMax`, `UnitResistance`. No arithmetic or comparison
  on a secret (Hard Counters DESIGN §3.3), so the pack **reads only out of combat** (`PLAYER_REGEN_ENABLED`
  re-reads what changed during the fight); during combat tiles show the last value read with a small "in combat"
  mark (a reading state Hard Counters doesn't have yet: HC-28). Records and upgrade deltas come from out-of-combat
  reads only. A secret value that reaches a tile anyway
  shows "Protected", like the Forever reference addon.
- **Absent on Forever:** `UnitDefense` and `UnitAttackBothHands` (CS-1), and the skill-line API `GetNumSkillLines` /
  `GetSkillLineInfo` (CS-8, Hard Counters run 3's third session, 2026-11-15: nil outdoors, in combat and in a
  dungeon; `SKILL_LINES_CHANGED` still fires). No row can read weapon skill or Defence; how the rows that need them
  are filled is §9.6.
- **Unbuffed values:** `UnitStat` gives the buff split for attributes. Other stats come buffed only. Options: read them
  when no stat-changing buffs are up, or compute from gear (tooltip scanning: expensive and fragile). Decided in
  CS-3; phase 1 may store unbuffed attributes (and resistances: `UnitResistance` returns the bonus split too) and
  buffed everything else, labelled honestly (§4.2).
- **Upgrade deltas:** on `PLAYER_EQUIPMENT_CHANGED`, keep the previous reading, read again after the debounce, show
  the difference (a tile and an optional chat line), derived rows included. Not stored in phase 1 (packs have no
  saved variables, PACKS §1.1); the upgrade log is CS-6.

## 6. Where stats show

- **Boards** (Hard Counters): any stat as a tile. One reading per counter, `scopes = { "now" }`, plus `login` min
  and max, and `today` and more when history allows. The `now` scope (a stock's current value) was built in HC-17.
  Login min and max don't exist yet: Hard Counters' login memory keeps sum, count and last per counter (HC-27).
- **Board presets,** offered when a tracker is first turned on, never forced: *Caster* (spell power for the main
  school, spell crit, spell hit and miss vs boss, mana regen while casting), *Melee* (attack power, crit, hit and
  miss vs boss, glancing, speed), *Hunter* (ranged equivalents), *Tank* (armour reduction vs boss, defence and crit
  immunity, dodge, parry, block, avoidance vs boss).
- **Built 2026-11-24: role and class boards** (the user; Hard Counters HC-57). Offered under New board, grouped by
  category; no derived rows (CS-7), so a tank board shows Defense as a bar toward its cap, not "crit immune". The
  first tile of each is large.
  - **Roles** (`category = "role"`): Tank (physical) `hcstats:tank`: Armor, Defense, Dodge, Parry, Block chance,
    Block value, Max health. Tank (spell) `hcstats:spelltank`: Max health, a Resistance tile per school, Stamina,
    Armor. Melee DPS `hcstats:melee`: Attack power, Melee crit, Hit, Main-hand DPS and speed, Strength, Agility,
    Main-hand skill. Ranged DPS `hcstats:ranged`: Ranged attack power, Ranged crit, Hit, Ranged DPS, Agility, Ranged
    speed, Ranged skill. Caster DPS `hcstats:caster`: Spell damage, Spell crit, Spell hit, Intellect, Spell
    penetration, Mana regen (casting), Max mana. Healer (direct) `hcstats:healdirect`: Bonus healing, Spell crit,
    Intellect, Max mana, Mana regen (casting). Healer (over time) `hcstats:healhot`: Bonus healing, Spirit, both
    Mana regens, Max mana, Intellect (heals over time don't crit; long fights reward mana).
  - **Classes** (`category = "class"`, with the class): one board per class, `hcstats:warrior` to `hcstats:druid`,
    covering the stats of the class's usual roles; Priest and Warlock read Spell damage for Shadow, Shaman and Druid
    for Nature. Their tip says a role board fits better while playing one role. The New board dialog lists your
    class's board under "Your class" and the other eight under "Other classes".
  - **Old keys stay** (boards remember the preset they came from): Tank, Melee and Caster are now Tank (physical),
    Melee DPS and Caster DPS; `hcstats:hunter` is the Hunter class board.
- **Replaced 2026-11-28 (Hard Counters 0.5.0 E1, E2; the user: "no more warrior or melee dps but instead ... Warrior
  (Melee Damage) and Warrior (Tank)"): one board per class and role.** The 7 role boards, the 9 class boards and the
  8 schools boards above are no longer registered; boards made from them keep their tiles (a board holds its own;
  `board.preset` is a note the tutorial reads). 18 presets take their place, `hcstats:<class>.<role>`, named
  `<Class> (<Role>)`, `category = "class"`, `class`, and `role` (`tank`, `healer`, `melee`, `caster`, `ranged`:
  stored by Hard Counters, read by nothing yet). Registered class by class (Warrior, Paladin, Hunter, Rogue, Priest,
  Shaman, Mage, Warlock, Druid), the order New board... lists Other classes in, a title row per class.
  - Warrior: Tank, Melee damage. Paladin: Healer, Tank, Melee damage. Hunter: Ranged. Rogue: Melee damage. Priest:
    Healer, Caster. Shaman: Healer, Caster, Melee damage. Mage: Caster. Warlock: Caster. Druid: Healer, Tank, Melee
    damage, Caster. Tiles as Hard Counters' design-0.5.0 E1 table; each starts with a Big number; a class that casts
    ends with the five-second rule bar; skills and Defense are line bars.
  - Shared tables: `HEAL_DIRECT` (Paladin (Healer) = Shaman (Healer): kept apart, the list is by class),
    `TANK_SHIELD` (the first eight tiles of Warrior (Tank) and Paladin (Tank)), `MELEE_HEAD` (the first five of
    Warrior, Paladin and Shaman (Melee damage)).
  - Sizes `largeHalf` (Big, half width) and `lineHalf` (Line, half width) are asked for only when
    `HC:Supports("tileSizes5")` (Hard Counters 0.5); an older core gets a medium half instead.
  - **Tank (spell) has no successor:** resistance is a fight's gear set, not a role. The Resistance reading is one
    + Tile away.
  - Left out on purpose: off-hand tiles on Warrior (Melee damage) (a two-hander shows two "n/a"), parry on shamans
    (`PARRY` has no shaman, though Enhancement has a Parry talent: a QUEUE row), per-school crit on Mage (the
    tile's menu picks a school).
  - The tip: "The stats a <class> watches as a <role>. Yours to change once made." (role as a noun: "melee damage
    dealer", "ranged damage dealer").
- **A Character Stats window** (an icon tab down the right edge of the Hard Counters window, since HC-69; a tab
  along the bottom since 2026-11-24; in the list of tabs, under From your packs, since 0.7.2): the full catalog
  grouped as §3, values
  coloured against thresholds (hit cap, crit immunity), with each row's description as its tooltip. (0.5.0) A
  right-click on a stat's row: `Add tile...` (`HC:AddTile`, as the Explorer's) and `Its tracker` (`HC:ShowTracker`),
  with Hard Counters 0.5 (`HC:Supports("packMenus")`). Phase 2 can
  anchor it to the Character window like the reference addons; it isn't the selling point.
- **Display rules:** units shown (%, rating, skill), "≈" on derived values, an arrow for change since login, grey in
  combat.

## 7. History

Off by default, like every tracker (Hard Counters decision, 2026-11-15). The tip on these trackers sells what history
gives: "Turn on history to see how each stat grew, level by level, and keep your records." Suggested preset when
turned on: **Daily**, with the `level` dimension. Costs are small: stocks change rarely (gear, level-ups, buffs), and
history keeps API values only.

## 8. Phases (decided 2026-11-19, the user taking §10.2 and §10.3)

**Phase 1: live readings, no counters** (needs HC-28 only; CS-9's probe decides whether they stay live in combat).

1. CS-1 probes: done (run 3, 2026-11-15; §5 Combat and Absent).
2. About 15 API stats as computed `now` readings with no counters (the pattern of `hc:rested` in Basics), in
   trackers Attributes, Melee, Spell (with regen), Defence; class rules as HC-28's `applies`; in combat HC-28's
   `stale` (the last value read, marked) unless CS-9 shows a secret value can be passed straight through.
3. **No derived "≈" rows before CS-7** (hit cap, glancing, armour reduction, crit immunity, resist): a wrong cap is
   worse than none.
4. The board presets; the Character Stats window.

**As built (phase 1, 2026-11-19; not seen in game, Hard Counters checklist part Q).**

- `HardCounters_CharacterStats/Stats.lua`: five trackers of live readings only (`counters = {}`, Hard Counters
  `liveTrackers`): Attributes, Melee, **Ranged** (split out so the Hunter preset has its own switch), Spell,
  Defence; all off. 23 `now` readings: strength, agility, stamina, intellect, spirit, max health, max mana; attack
  power, crit, hit; ranged attack power, ranged crit; spell damage and spell crit (the best school of the six),
  bonus healing, spell hit, mana regen per 5 s (not casting, casting); armour, dodge, parry, block, block value.
- **In combat** each `compute` gets a secret, returns the last value it read and marks itself stale ("in combat");
  nothing read before the fight has no value. Never arithmetic on a secret. CS-9 may make them live later.
- **Live in combat (CS-9 answered in game 2026-11-19: passing a secret to `SetText`, `SetFormattedText` and
  `StatusBar:SetValue` raises no error):** the single-value stats (attributes, crit, hit, ranged crit, healing, spell
  hit, armour, dodge, parry, block, block value) declare `live`, so a plain `now` tile and the window hand the game's
  secret straight to the font string in combat, unmarked. Attack power (a sum), spell damage and spell crit (the best
  of six schools) and mana regen (×5) need arithmetic and keep the stale value. **Seen working in game
  2026-11-19** (the user: Dodge moved with Deterrence).
- **Class rules** (`applies`): intellect, mana and regen for mana classes; spell rows for casters, healing for
  healers; parry for warriors, paladins, rogues, hunters; block for warriors, paladins, shamans; ranged for hunters,
  warriors, rogues with a ranged weapon equipped; melee hit only where `GetHitModifier` exists.
- **Refresh:** each reading lists the stat events (`refresh`): Hard Counters listens only while one is on a shown
  board. The window redraws twice a second while open.
- **Presets** (`HC:RegisterBoardPreset`): Caster, Melee, Hunter, Tank, under New board. Not offered when a tracker is
  first turned on (§6): later, if wanted. Since CS-11 (2026-11-19) their tiles name a `display` and a `size` (Hard
  Counters DESIGN §16.9): the headline stat a large number, the rest half-width numbers, the skills line bars toward
  their caps, Caster's healing a line. Every stat is a stock, so `total` is the only calc and the tile menu offers no
  "Show as".
- **The window** (`UI/Window.lua`, `/hc stats`): a tab listing each section with "Turn on", then the stats this
  character uses, greyed "(in combat)" when stale, descriptions as tooltips.
- **Weapon skill and Defense (2026-11-19, from CS-8's answer):** "Main-hand skill", "Off-hand skill" (only with a
  weapon in the off hand), "Ranged skill" (only with a ranged weapon) and "Defense", each rank + `modifier` from
  `C_SkillInfo` (by id where `GetSkillLineInfoByID` answers, else walking the visible lines), the line's `maxRank` as
  the natural target, so a bar shows skill-ups toward the cap. The weapon's subclass (`GetItemInfoInstant`) names the
  skill line by its classic id (swords 43, bows 45, ..., unarmed 162, Defense 95): main-hand and off-hand bars
  matched the skill sheet in game (the user, 2026-11-19: "Numbers, correct"); other weapon types, Ranged skill and
  Defense not yet seen. In the
  presets as bars: Melee (main hand), Hunter (ranged), Tank (Defense). Skill ranks are **not secret in combat**
  (Hard Counters probe, two fights, 2026-11-19), so these read fresh mid-fight; they would fall back to the last
  value (stale) only on a secret. Unprobed: whether the equipped item id or its subclass turn secret in combat (the
  weapon rows would then read "n/a" mid-fight). A line under a collapsed header isn't found when the client has no
  by-id call.
- Not built: derived rows (CS-7), resistances and gear trackers (built 2026-11-24, below), upgrade deltas,
  thresholds.

**As built (2026-11-24; not seen in game).** The user asked for the stats still missing, role and class boards, and
names that say what each number is. Now 38 `now` readings in seven trackers.

- **New readings**, live only like the rest, each guarded (a missing call gives no value):
  - Melee: **Main-hand DPS**, **Main-hand speed**, **Off-hand DPS**, **Off-hand speed** (the off hand only with a
    weapon there). DPS is the average of `UnitDamage`'s range ÷ `UnitAttackSpeed`, attack power and buffs included
    as the game reports them. Hard Counters' formatters `decimal` ("45.3") and `seconds` ("2.60 s").
  - Melee: **Weapon skill: pick a skill** (CS-13), on Hard Counters' skill picker (HC-71), narrowed to the weapon
    skills and Defense: rank + modifier, the line's cap as the target. It needs a pick, so it has no row in the
    window.
  - Ranged: **Ranged DPS**, **Ranged speed** (`UnitRangedDamage`), with a ranged weapon equipped.
  - Spell: **Spell penetration** (`GetSpellPenetration`), for casters when the call exists.
  - Resistances (new tracker): **Resistance**, one reading with the school picked on the tile (fire, frost, nature,
    shadow, arcane; CS-14): `UnitResistance`'s buffed total. Until a school is picked its list name is "Resistance:
    pick a school"; the window shows one row per school.
  - Gear (new tracker): **Lowest durability** (the worn item that breaks first, in %) and **Average item level**
    (equipped, else overall; only when the call exists).
- **Spell damage and Spell crit** take an optional school (the six as a fixed list): none is the best school, as
  before, shown as "Spell damage (best school)"; with one, "Spell damage: Fire".
- **Names** (titles only; ids unchanged): Melee crit (was Crit), Hit (melee and ranged), Mana regen (not casting),
  Mana regen (casting), Armor, Block chance. The tracker shows as **Defense**; its id stays `hcstats:defence`.
- **CS-12:** a fist weapon reads the Unarmed skill when the character has no Fist Weapons line (seen on the
  character sheet); a client that has the line keeps it.
- **In combat:** the new single-value stats declare `live` (weapon and ranged speed, spell penetration, a
  resistance, spell damage and crit for one school), so a plain tile stays live. DPS, the best school, durability and
  item level need arithmetic or a loop and keep the last value read out of combat.
- **Probes:** every new call answered in Diagnostics' CS-1 probes on Forever (2026-11-24): it exists and returns
  numbers out of combat.
- **Presets:** seven role boards and nine class boards (§6).
- **The window** asks for the height of the rows this character uses (and again when a section is turned on), so it
  no longer scrolls for rows it doesn't show.
- Specs: `tests/stats_spec.lua`.

**Phase 2: counters, history and records,** when a player wants history for a stat: one stock counter per API stat
(§4.1), the `level` dimension, `login` (now "session", HC-49) min and max (HC-27), records of buffed maxima with
context (HC-26), upgrade deltas as a tile.

Later: the `form` dimension; the upgrade log; progression charts (Hard
Counters' chart display, HC-12, parked); anchoring the window to the Character pane.

### As built (2026-11-25): regeneration, the five-second rule, schools on the class boards

From a look at the stat addons players use (Extended Character Stats, CharacterStatsClassic, DejaClassicStats, and
on Forever: Forever Extended Character Stats, CharacterStats, SinStats) and at this client's own API documentation.
What they show that this pack lacked was regeneration beyond mana per 5, healing crit and haste; none of the big
ones shows health regen or the five-second rule.

- **Health regen**: `GetHealthRegen()` (per second: out of combat, in combat): "Health regen (out of combat)" and
  "(in combat)" per 5 seconds, and "Health per second" for boards. In the Attributes section.
- **Mana**: "Mana per second" twins of the two per-5 readings; "Mana regen from spirit"
  (`GetManaRegenFromSpirit()`). In the Spell section, where mana per 5 already was (a tile keeps working with the
  trackers a player has on).
- **Healing crit** (the spell crit of the class's healing school), **spell haste** (`UnitSpellHaste`), **melee
  haste** (`GetMeleeHaste`).
- **The five-second rule** (`hcstats:fsr`): seconds since the last spell that cost mana, 0 to 5, target 5. A clock,
  not a stat. While it runs the pack asks boards to redraw four times a second (`HC:ReadingsChanged`), then stops.
  **The trigger, fixed for 0.3.0-beta2** (the user: Fishing started it). The rule is about spending mana, not
  casting: it starts when a cast that cost mana completes (a channel: at its start, when the mana is taken), each
  spend restarts it, and free spells, free casts (Clearcasting, Inner Focus), wands, mounts, food, potions and
  cancelled casts leave regeneration running (the 1.4.0 patch note on warcraft.wiki.gg "Mana regeneration"; the
  FiveSecondRule addon starts on `UNIT_SPELLCAST_SUCCEEDED` only when the player's mana fell). As built: with mana
  readable (`UnitPower("player", 0)` not secret), a spend is your own `UNIT_SPELLCAST_SUCCEEDED` **and** a mana drop
  (`UNIT_POWER_FREQUENT`), within 0.5 s of each other in either order (the clock starts at the cast); the listed cost
  is not asked, so a clearcast doesn't count. With mana secret: the spell's power cost must list mana (`cost`,
  `costPerSec` or `costPercent` above 0, an entry needing an aura the player lacks left out); a clearcast then counts.
  Neither can tell: **no start** (before, an unknown cost counted, and Fishing's cost is nil). The last mana seen is
  forgotten while the Spell tracker is off. Unverified on Forever: whether `UnitPower` turns secret in combat.
- **Rows:** per-second readings, haste, healing crit and the five-second rule are for boards only (`noRow`): the
  window keeps every row without a scroll bar.
- **Boards:** every role and class board of a caster ends with the five-second rule as a bar; class boards show
  the class's schools side by side (damage and crit); healers get healing crit.
- **The per-school set (the user, 2026-11-25, later the same day):** `CLASS_SCHOOLS` names the magic schools each class
  has abilities in (casters, and a hunter's arcane, nature, fire and frost, a rogue's nature; a warrior has none). Spell
  damage and Spell crit apply to those classes; a board "<Class>: schools" (`hcstats:schools.<class>`, category
  class) pairs damage and crit per school, with spell hit and penetration for casters. Still the game's own sums:
  CS-16's probes say whether talents are in them. (2026-11-28: the schools boards are no longer offered, §6; the
  class-and-role boards carry a caster's schools.)
- **Not offered:** spell hit by school (the game gives one number; the per-school part is talents, which this pack
  does not read), miss and glancing tables (CS-15), MP5 split into gear and buffs.
- **To see in game:** every call above answers on this client's documentation, not yet in a saved file; Diagnostics
  probes them ("CS-1 GetHealthRegen", ...). Whether `GetSpellCritChance(school)` honours its argument on Forever is
  open: the documentation lists it without one.

### As built (2026-11-30): against a target (CS-15, first cut)

The user's point of 2026-11-23 ("readings ... configurable on opponent level difference, -3 to +3, plus bosses"),
taken up again on 2026-11-29 (penetration, avoidance and defence depend on the target's level and boss status) and
built on "Probe, then build" (2026-11-30). Research: what Forever's own client codes (its character pane, the
`Camelot` flavour of `wow-ui-source@forever`): the Classic level model, enemy miss / crit / crushing by level, the
spell miss table 4 / 5 / 6 / 17 %, a boss as +3 (the skull). It writes that table but never shows it.

- **A tracker, "Against a target"** (`hcstats:target`, off by default), seven `now` readings: Armor reduction
  (`vsarmor`), Enemy miss on you (`vsmiss`), Enemy crit on you (`vscrit`), Crushing blows on you (`vscrush`), Defense
  to crit immunity (`vsimmune`, 0 = immune), and for casters Spell miss (`vsspellmiss`) and Spell hit to cap
  (`vsspellcap`). Melee and ranged miss, target dodge and parry, glancing, crit suppression and resist % are left
  out: Classic research and the client disagree on some (melee miss at +1, +2: 5.2 / 5.4 in the client, 5.5 / 6.0
  in Classic research), and they wait for CS-7.
- **The opponent** is one optional `enum` parameter, `opponent`: `m3`, `m2`, `m1`, `same`, `p1`, `p2`, `boss`,
  `player` (a player of your level, agreed 2026-11-29). No member: the current target, read at every draw. The
  readings about its attacks on you take your target's target when yours is friendly (a healer on the tank).
  Nothing hostile targeted: the opponent is same level and the value greys with "no target". A "??" target is a
  boss (+3) when `UnitClassification` says `worldboss` or `UnitIsBossMob` is true; any other "??" reads n/a.
- **The formulas** (`ns.OPP_F`): enemy miss 5 - 0.04 × (5 × its level - your Defense), enemy crit 5 + 0.04 × the
  same, crushing 2 × diff - 15 from a 15-point difference with Defense capped at 5 × your level, crit immunity at
  5 × its level + 125 Defense, spell miss 4 + d up to +2 then 17 % + 11 % a level (a player: 13 % + 7 %), at least 1 %.
  Armor: `C_PaperDollInfo.GetArmorEffectiveness(armor, its level)`, the game's figure; Classic's armor ÷ (armor + 400
  + 85 × level) only when the call is missing. A player's weapon skill and defence are taken as 5 per level.
- **Against a player** the NPC-only rows (enemy crit, crushing, crit immunity) read n/a: Hard Counters' new
  `compute` return `nil, nil, "inapplicable"` (`computeInapplicable`).
- **In combat** your armor, Defense and spell hit are the last plain values (greyed, "in combat"); the target's
  level and flags are read live (documented plain; if they come back secret, the last target read plainly stands).
  Redrawn on `PLAYER_TARGET_CHANGED`, `UNIT_TARGET`, `UNIT_LEVEL`, `UNIT_CLASSIFICATION_CHANGED`, `UNIT_FACTION`,
  `UNIT_FLAGS` and the stat events, only while a tile shows one.
- **Window:** each reading twice, against your target and against a boss.
- **Not built:** resistance against an opponent (Resistance's one parameter is the school), presets with these tiles.
- **To see in game:** Diagnostics' "CS-15 target calls" (secretness of the target calls in the first fight);
  the numbers beside Blizzard's own (Armor tooltip's "against your target" line, Defense's tooltip).

### As built (2026-12-17): the character sheet

The user, 2026-12-16: "go bananas and create the most awesome character stats pane ... weapon proficiencies,
professions and other stuff tied to the character. Draw structural and thematic inspiration by DnD, or other
mmorpgs. Make look like a character sheet." The window's list of 2026-11-19 (a heading per section, a row per stat)
is replaced by a sheet laid out as the tabletop ones are. `UI/Window.lua` draws it; `ns.Sheet` (the end of `Stats.lua`) reads what is not a
reading. **Not seen in the game when written:** the fake client measures no text and draws nothing.

- **After the user's first look (2026-12-17, the same day):** the sheet stands; its defects were fixed. Every edge
  and rule is one pixel at any window scale (`PixelUtil`: at the shared window's 1.08 a height of "1" came out two
  pixels, one or none). **Captions run along the top of their boxes and above the banner's fields**, not the bottom
  (the user: titles on the top side of their panes, everywhere). A skill the game lists twice is one entry: Forever
  lists a profession as a parent line and a child line of the same name (`parentSkillLineID`), which put Alchemy on
  the sheet twice; the entry keeps the id and numbers of the line with the higher cap, and Hard Counters' skill
  picker folds the same way. "Language: Common" reads "Common". Forever answers `GetRealmName` with an empty
  string: the realm is asked two more ways, and with no answer the banner's fifth field is the character's home.
  The attacks table's columns were re-cut (a weapon's speed ran over its damage) and a value is now as wide as its
  cell, cut short rather than run over its neighbour. Regeneration sits under Melee where there is room (Melee
  ended in an almost empty box that ran to the page's foot), which also gives its labels the width they lacked.
  The page tabs have tooltips.
- **Drawn with Hard Counters' kit since 2026-12-17** (`HC:Kit()`, Hard Counters API §10; needs
  `HC:Supports("kit")`, else the tab does not register). The sheet's own drawing code was where the Sword Coast
  look began; it moved to the core so every tab can use it, and `UI/Window.lua` lost about 370 lines. What is left
  here: the pages' layout, the banner and the item slot (a widget of the pack's own in the page's pools,
  `page:Take`), in the kit's colours and faces. A stat is the kit's reading cell (`page:Reading`): its states,
  tooltip and right-click menu are the same as everywhere. The page tabs are the kit's tabs (joined, the open one
  filled), Turn on all an action plate; tooltips follow the one grammar (an item slot still shows the game's own
  item tooltip). Captions are 10 px (9 before). The portrait is drawn when the sheet opens, not every two seconds.
- **The shape.** Parchment 780 × 584 (the shared window's body is 802 × 588: no scroll bar, no wider panel), ink
  text, boxed fields with their caption along the top edge, the quest log's display face for headings and big
  numbers. A leather banner: portrait with the level on a plate, the name over a rule ("CHARACTER NAME"), six fields
  three across (class and level in the class colour, race, faction, guild, realm, experience), and the experience
  bar along its foot with rested experience as a lighter stretch. Under it three page tabs.
- **I Abilities & Combat** (redrawn twice a second). Four columns. (1) The five attributes, each a box with the
  number and a pill holding what gear and buffs add (`UnitStat`'s positive and negative bonus). (2) Avoidance
  (dodge, parry, block, block value), Resistances (the sheet's saving throws, a school-coloured mark each),
  Regeneration per 5 seconds, and "Proficiencies & languages" as a paragraph (armor, languages, trades). (3) Armor,
  Defense and Speed boxed across the top (speed: `GetUnitSpeed`'s run speed over 7, in %); Hit points and Mana;
  the Attacks table (main hand, off hand, ranged: icon and name, skill, damage range, speed, damage per second);
  Melee and Ranged. (4) Equipment: nineteen slots five across, each icon in a border of its quality's colour, the
  slot's own art when empty, a bar along its foot once it is worn down; item level, lowest durability, the purse.
  Under it Spellcasting: power, crit and hit boxed across, then each school of `CLASS_SCHOOLS` with its damage and
  crit, then healing, healing crit, penetration, haste. A class with no spell rows (a warrior) gets Regeneration
  there instead.
- **II Proficiencies** (every two seconds). Weapon proficiencies: every weapon skill a row with a mark (filled: the
  line of a weapon held now), a bar toward its cap (brass at the cap), `rank/max` and the gear bonus in green.
  Professions as cards (icon, name, Apprentice to Artisan from the cap, bar), Secondary skills smaller, Class
  skills, Armor proficiencies, Languages, Other skills (a line no rule could place), and Notes.
- **III Allies & Deeds** (every two seconds). Allies & organizations: the guild and rank, then every faction as the
  reputation panel lists them (headers, standing word in red, ink or green, a bar into the standing). Experience
  (level, points, rested, to go), Hearth & home (bind location, zone, bag room, purse), This session (seven readings
  of Hard Counters, Farmer and Traveler over `session`, those registered and on). A reputation list taller than
  the page makes the tab scroll (`minSize()`, `HC:RelayoutWindow`).
- **Every stat cell is a reading**, read with `HC:Reading(id, "now", arg)` as before: stale in combat fades (or
  passes the game's value through, CS-9), a stat the class has no use for is not drawn and the boxes close up (drawn
  immediate-mode from pools: a refresh places what applies and hides the rest), an experimental reading still off is
  left out. Hover: the reading's description. Right-click: `Add tile...`, `Its tracker` (`ns.RowMenu`, unchanged).
- **Sections stay switches** (§6's decision stands): a stat whose tracker is off reads "off". New: the tab row says
  how many sections are off beside **Turn on all**, and a click on one "off" turns on its own section. Whether the
  sheet should read regardless of the switches is the user's call (QUEUE CS-26).
- **A new tracker and reading:** Professions (`hcstats:professions`), one reading `hcstats:profession` "Profession
  skill" (`now`, a `skill` parameter filtered to professions and secondary skills, the line's cap as its target).
  Right-click a profession on page II: `Add tile...` (`ns.MemberMenu`, which turns the tracker on with the tile);
  a weapon skill offers `hcstats:skill` the same way, a reputation Farmer's `hcfarm:standing` when Farmer is loaded.
- **What kind a skill line is** (`ns.SkillKind`): the game's category (`skillLineCategoryID`, Classic's numbers: 6
  weapon, 7 class, 8 armor, 9 secondary, 10 language, 11 profession), else Classic's line ids, else the English
  name of the header it is listed under, else "other". Lines under a header folded in the game's Skills panel
  are not in the game's list: Notes says so when one is folded.
- **Game calls, all optional** (`ns.Sheet` looks each up by name and wraps it; a secret reads as no answer and the
  last value stays, faded): `UnitName`, `UnitClass`, `UnitRace`, `UnitLevel`, `UnitFactionGroup`, `GetGuildInfo`,
  `GetRealmName`, `UnitXP`, `UnitXPMax`, `GetXPExhaustion`, `GetMoney`, `UnitStat`, `GetUnitSpeed`,
  `C_SkillInfo.GetNumSkillLines` / `GetSkillLineInfo`, `GetInventoryItemTexture` / `Quality` / `Link` /
  `Durability`, `GetInventorySlotInfo`, `UnitDamage`, `UnitRangedDamage`, `C_Reputation.GetNumFactions` /
  `GetFactionDataByIndex`, `C_Container` (or the globals) `GetContainerNumSlots` / `NumFreeSlots`,
  `GetBindLocation`, `GetRealZoneText`, `SetPortraitTexture`. **In no probe on Forever yet:** the guild, bind
  location, rested experience, inventory texture and quality, bag counts, a faction's `reaction`, a skill line's
  category on every header, and every icon path (professions from Classic's art, the coins).
- **Not built:** talents (Forever's talent calls are unprobed: CS-16), honor and PvP rank (Soldier's), a pet's
  stats, the character as a 3D model (a model does not clip to the window's scroll frame on older clients), the
  Against a target rows (dormant, HC-103: nowhere on the sheet; when woken they need a box on page I), unbuffed
  values (CS-3), a page of its own for other characters of the account.
- **Tests:** `tests/sheet_spec.lua` (6: skills by kind, the Professions reading, identity, values kept through
  combat, equipment and reputations, a client with none of the calls); the engine's `tests/load_spec.lua` draws the
  three pages under the fake client, makes page III scroll and offers the two tiles.

### Gear score and item level sum (CS-28, built 2027-01-01 in 0.7.4-beta2; not seen in game)

The user: "we already have avg item level; i could use the sum also especially in the character sheet. on top of that i
would like you to research how other addons calculate gear score. if gear score overlaps with item level avg, let's
make it gear score and sum of item levels. i can understand that tabards don't make sense for the calculation; also i am
not sure how to count/average item level and gear score when an equipment slot is empty. clarify this and implement it."

**What the research found** (2027-01-01; the addons' own code and warcraft.wiki.gg):
- Gear score is one formula family: GearScoreLite (Mirrikat45), item by item
  `floor((item level - A) / B * slot weight * 1.8618 * quality factor)`, summed. TacoTip (kebabstorm) gave it constants
  for Classic item levels (an epic under item level 100: A 0.25, B 1.6275). That variant reproduces, value for value,
  the points table published for the most used gear score addon on Forever; its own code was not read.
- **It overlaps with the average**: it is a function of item level, quality and slot, nothing else. In all-rare gear it
  is about 12.67 x (average - 0.75), the slot weights adding up to 12.25. What it adds: big slots weigh more, an epic
  about a tenth more than a rare of the same level, a hunter's ranged weapon its due, and it is the number players
  quote. What it lacks: stats, enchants, set bonuses, whether the item suits the class.
- The game's own average (`GetAverageItemLevel`, equipped) leaves out shirt and tabard and counts an empty slot as 0
  over a fixed number of slots (17, or 16 with a two-hander, by the wiki; unproven on Forever: the Diagnostics probe
  "CS-28 item levels" asks). **Corrected 2027-01-02 (the user: "i can't seem to find the avg item level on char
  window"):** Forever's own character window does NOT show it. The research read `PaperDollFrame_SetItemLevel` in the
  client's interface code and took it for shown; it is dead code there. `CharacterFrameMixin:GetStatsPane()` always
  returns the scrolling stats pane, whose list (`PAPERDOLL_STATCATEGORIES`, Camelot) has no item level, and the item
  level frame sits in `CharacterStatsPane`, which is hidden. The call `GetAverageItemLevel` itself works (our reading
  uses it). So on Forever, as on Classic Era, the only item level a player sees is an addon's.
- No gear score addon divides by the slots filled; one that did so for its average shows a higher number when a weak
  item is taken off.

**The rules, as built** (`Stats.lua`, `ns.Gear`):
1. 17 slots count: all but the shirt (4), the tabard (19) and the ammunition (0).
2. An empty slot adds 0. Nothing is divided by the slots filled, so a missing item always lowers the number.
3. A two-handed weapon with an empty off hand fills both hands: its item level is added twice in the sum, and the
   formula weighs it 2.
4. Gear score: the formula above; white and grey items 0; a legendary an epic times 1.3; a hunter's melee weapons
   times 0.3164 and the ranged one times 5.3224; both hands filled with a two-hander in one (not on this ruleset) half
   each; rounded down once, at the end. Enchants are not scored (TacoTip does not; the original took about 2 % off).
5. An item's level is the one its tooltip shows (`GetDetailedItemLevelInfo`), else `GetItemInfo`'s.
6. An item whose data has not loaded gives no number, not a low one. In combat the last numbers stay, marked.

**Readings** (tracker Gear): `hcstats:gearscore` "Gear score", `hcstats:ilvlsum` "Item level sum", both with `parts`
(Alt+click: each slot's share, an empty slot named). `hcstats:ilvl` "Average item level" stays as it was, the game's
own number, for boards. **The sheet** shows Gear score and Item level sum where Item level was (the user's rule: it
overlaps, so these two).

**2027-01-02, the average is back on the sheet** (the user, once told the game's window does not show it: "Put it
back"). First built sharing a row with the sum ("Item level  SUM 1045  AVG 61.5"), to keep three rows: the user's
screenshot the same day showed both numbers and both captions cut off ("S... 1,0... A... 59.9": the sheet's letters
are wider than the arithmetic took them for). So **a row each**: Gear score, Item level sum, Average item level,
Lowest durability. The fourth row would push a shaman's spellcasting box (three schools and four rows) about 12 px
past the page, so that box measures itself and, only when it is short of room, stands its rows closer (`MIN_PITCH`
14; 15 for the shaman). The average is still the game's own number (`GetAverageItemLevel`), so sum over average need
not be a whole number of slots.

**Claude's calls, awaiting the user's word:**
- **G1.** The average stays a reading (existing tiles keep working) but leaves the sheet. (Settled 2027-01-02: the user had it put back, see above.)
- **G2.** A lone two-hander counts twice in the sum, as it weighs 2 in the score: else its user reads about 60 lower.
- **G3.** The hunter's weights are kept, to match the number other hunters quote.
- **G4.** No colour bands on the number (a tile's colours are the player's); the changelog says what 600 and 800 mean.
- **G5.** The sum is the average times the slots, near enough: the more redundant pair is sum and average, not score
  and average. The sum earns its place while levelling, when the score reads near zero.

**Only the game can settle:** that the numbers match what a gear score addon shows for the same character; the
probe's divisor; whether three rows under the worn items leave the spellcasting box enough room for a mage.

## 9. Open questions

1. ~~Stocks with a `stat` dimension (CS-2)~~: closed 2026-11-18, one counter per stat (§4.1). Unbuffed vs buffed is
   two counters (§4.2).
2. Unbuffed values for stats the API gives only buffed (CS-3).
3. Forever has the retail-style calls too (`GetCombatRating`, `GetHaste`, `GetExpertise`, `GetArmorPenetration`
   return numbers; CS-1). Whether they are non-zero for a character is unknown (the probe records types, not
   values): show only what returns non-zero.
4. Are Forever's combat formulas classic ones (CS-7)? Forever re-tunes content; the hit table may differ.
5. Where the upgrade log lives (CS-6).
6. **Weapon skill and Defence (CS-8):** no API reads them on Forever. Either assume the maximum skill for the level
   (5 × level) in every derived row, labelled "≈ assumes max skill", and drop the skill rows; or probe the ratings
   (`GetCombatRating` / `GetCombatRatingBonus` for the TBC-era weapon skill and defence ratings: does Forever fill
   them?) and scan `C_` namespaces for skill functions first. Forever having retail-style expertise and ratings
   (CS-1) suggests weapon skill may not exist as a mechanic at all, which only controlled tests (CS-7) can show.
   **Decided 2026-11-19 (user): probe first** (option b, in Hard Counters' Diagnostics, automatic at load).
   **Answered 2026-11-19 05:42 (Hard Counters api-surface):** `C_SkillInfo.GetSkillLineInfo(i)` (and `ByID`) gives
   every skill line as a table with `name`, `rank`, `maxRank`, `skillID`: Weapon Skills (11 lines) and Defense are
   there. Run 3 checked only the globals. So skill rows and the skill-based derived rows have a source; whether ranks
   are secret in combat is unprobed. The rows themselves wait for the user (and the derived ones for CS-7).
7. ~~The review's proposals of 2026-11-18 (§10)~~: decided 2026-11-19, §10.2 and §10.3 taken (§8).

## 10. Review of 2026-11-18 (2 and 3 decided 2026-11-19)

From the review of the suite against the dream (Hard Counters DESIGN §1.0, §16). Hard Counters' next work is
windows per tile and readings with a parameter (HC-29 to HC-34), which come **before** this pack. **The user took
2 and 3 on 2026-11-19** (§8); 1 is CS-9's probe; §4.1 (one stock counter per API stat) stands.

1. **Show live values in combat by passing them straight through.** A display may show a secret value by handing it
   to `SetText` or a status bar unchanged (Hard Counters DESIGN §3.3), yet §5 plans "the last value read" with an
   "in combat" mark. Combat is when a player looks at procs and buffs. Probe first (CS-9): can a tile show a secret
   stat in combat through `SetFormattedText` or `StatusBar:SetValue`? If yes, `now` tiles are live in combat and
   HC-28's stale state is only the fallback. Unverified on Forever.
2. **Phase 1 as live `now` readings with no counters:** about 15 API stats as computed readings (the pattern of
   `hc:rested` in Basics), which needs HC-28 but neither HC-26 nor HC-27. The ~70 counters, history by level and
   records become phase 2, when a player wants history for a stat.
3. **No "≈" derived rows before CS-7.** Players gear on a hit cap; a wrong one is worse than none. This goes against
   CS-4's "ship derived rows as ≈, don't hold phase 1 for them".
4. Readings with a parameter (HC-31) remove one of §4.1's three reasons (readings had no member filter), but 70
   stats need 70 titles, formatters and class rules either way, so the decision isn't reopened.
5. Stats are stocks read `now`: tile windows (Hard Counters DESIGN §16.3) don't apply to them; character or
   account per tile (§16.5) does only in the sense of "this character".
