# Hard Counters public API (experimental)

> **Status: experimental** (`HardCounters.API_VERSION = 1`, `HardCounters.EXPERIMENTAL = true`) until 2-3 packs have
> shipped against it (DESIGN §10). Anything may still change; probe features with `HardCounters:Supports(name)`.
> The global is `HardCounters`. Methods use `:`; callbacks use CallbackHandler's `.` form.
> **Never** reach into saved tables or `HardCounters._diag` (private, for HardCounters_Diagnostics only).

## 1. A pack in 30 lines

```lua
-- MyPack.toc:  ## Dependencies: HardCounters   ## Interface: 16001
local HC = HardCounters
local pack = HC:RegisterPack("MyPack", { namespace = "mypack", version = "0.1.0", title = "My pack" })

HC:RegisterCounter({
  id = "mypack:fish", version = 1, kind = "flow", unit = "fish",
  measures = { "sum", "count" },
  dimensions = { { name = "zone", cap = 64 } }, aggregations = { {}, { "zone" } },
  title = "Fish caught", category = "Fun", accuracy = "exact",
  capture = { mode = "push-delta" }, feasibility = { status = "unverified", ref = "api-surface.md#economy" },
})

local LOOT = HC:ChatPattern(LOOT_ITEM_SELF)          -- built from the client's own string, never English
HC:RegisterSource("mypack:loot", { mode = "event", events = { "CHAT_MSG_LOOT" }, handler = function(_, msg)
  if not HC:Readable(msg) then return end           -- never touch a secret value
  if msg:match(LOOT) then HC:Emit("mypack:fish", 1, HC:ZoneKey()) end
end })

local today = HC:Query({ counter = "mypack:fish", grain = "day" }).total
```

## 2. Registration

| Call | Notes |
|---|---|
| `HC:RegisterPack(name, { namespace, version, title })` → pack | Required before counters/sources. `hc` is reserved (Hard Counters Basic, §4.2). The pack object has `:Log(level, fmt, ...)` (tagged `[Pack:<name>]`) and `:Count(name[, n])` (health counters in `/hc report`). |
| `HC:RegisterCounter(def)` → id | LibGranaryDB fields (`id, version, kind, unit, measures, dimensions, aggregations, grains, retention, context, contextGrains, scope, maxGap, budget, onIncompatible`; see `../LibGranaryDB/docs/API.md` §3) plus Hard Counters fields below. Default grains: hour, day, week, resetweek, month, year, lifetime. An aggregation set may name its own grains (`{ "item", grains = { "day", "week", "month", "year", "lifetime" } }`, `HC:Supports("setGrains")`): see History by shape in §4.1. May be called before Hard Counters has loaded its saved data: it attaches at `ADDON_LOADED`. |
| `HC:RegisterSource(id, def)` → id | `mode = "event"` (`events`, `handler(event, ...)`), `"poll"` (`interval` ≥ 0.1 s, `read()`: the scheduler pauses it during loading screens), `"hook"` (`hook = "GlobalFunction"`, `handler(...)`, a secure post-hook). Handlers run isolated: an error is logged, counted and sent to BugSack; other handlers keep running. `feeds = { counterId, ... }`: the source runs only while one of those counters is active (§4.1; declare it). |
| `HC:SetSourceInterval(id, seconds)` | Adaptive polling. |
| `HC:RegisterView(id, def)` | A saved query; see §4. |
| `HC:RegisterPhase(id, label, startUTC)` | Content phases for the `phase` grain. Forever's launch and the Dec 9 unlock are built in. |
| `HC:RegisterDisplay(id, { title, accepts, create(parent, opts) })` | Display plugins; `HC:CreateDisplay(id, parent, opts)`, `HC:Displays()`. |
| `HC:RegisterWindow(id, def)`, `HC:RegisterWindowHelp(id, def)`, `HC:RegisterSlash(name, fn, help)` | A pack's windows, their Help page and tour, and `/hc` subcommands; see §9. |
| `HC:Kit()` → kit | (`HC:Supports("kit")`) What a pack's window is drawn with, so it looks like the rest of Hard Counters: grounds, roles, styles, a page, five controls, one tooltip; see §10. |
| `HC:CounterMembers(counterId, dim)` → list | (2026-11-25, `HC:Supports("counterMembers")`) The members of a counter's **small** dimension (cap up to 500) this character has counted, a new unsorted list ("other" and "none" left out). Kept in the saved counter total: with or without history, across `/reload` and logins. A big dimension gives only the members a tile watches. Farmer's "Fish in bags" sums the bag counts of every item ever fished. |

**Hard Counters counter fields:** `title`, `category`, `icon`, `formatter` (`"money"`, `"duration"`, `"number"`,
`"distance"`, `"speed"`, `"speedpct"`, `"seconds"`, `"decimal"`: as for readings, below),
`capture = { mode, source }`, `accuracy` (`"exact"|"estimate"|"baseline"`),
`feasibility = { status = "feasible"|"degraded"|"infeasible"|"unverified", note, ref }`,
`best = true` (0.6: keep the best single write with its context per window with a clock, for `best` readings; it was
`runLive = { max = true }`, still read the same; `runLive.member` and `runBreakdowns` are accepted and ignored: every
small dimension is kept per member anyway, and a bookmark lists every member of the first big one, such as items;
`runTracked` was deleted by HC-49),
`liveRate` (bool: a 10-minute in-memory rate window for `HC:Live`),
`fact` (`true`, stocks only, HC-85, `HC:Supports("facts")`, DESIGN §19.1: a per-character fact such as a ready time
or an expiry; its counter total keeps it with the time it was observed, `HC:ObservedAt`, and storage keeps no history
of it unless the counter names its own `grains`).
`accuracy = "estimate"` marks every value of the counter as an estimate (HC-88: tiles put "~" before it); when only
some writes are estimates, keep `"exact"` and write those with `HC:EmitEstimate` (or `HC:EmitEstimateCtx`).

## 3. Writing

| Call | Returns |
|---|---|
| `HC:Emit(id, value, dim1, ..., dim6)` | `true` counted; `false` refused (secret or invalid value, unknown counter, storage not ready). Dimensions in declared order. When storage is read-only the value still counts live (counter totals, windows, boards) and only history misses it (counted as `storageRefused`, one warning per session). Same for `EmitCtx` and `Observe`. |
| `HC:EmitCtx(id, value, ctx, dims...)` | Same, with a context table for records (read, never kept: reuse one table). |
| `HC:EmitEstimate(id, value, dims...)` | (HC-88, `HC:Supports("quality")`, DESIGN §19.6) `HC:Emit` whose amount is an estimate (Traveler's yards inside a dungeon, where the map gives no position). The counter total keeps the estimated part beside the sum, so a window knows how much of its number is estimated ("about 12%"); tiles put "~" before it. Storage keeps the sum only. |
| `HC:EmitEstimateCtx(id, value, ctx, dims...)` | (0.7.3, `HC:Supports("estimateCtx")`) `HC:EmitCtx` whose amount is an estimate: the estimated part is kept as `HC:EmitEstimate` keeps it, the context as `HC:EmitCtx` does (Farmer's Loot value: an item at its auction price, and which item for the best drop). |
| `HC:Observe(id, value, dims...)` | Stocks (levels such as gold owned). |
| `HC:ObserveCtx(id, value, ctx, dims...)` | Stocks, with a context table for records (HC-26): storage keeps it with a new lowest or highest value, if the counter declares `context = { max = { ... } }` (or `min`). Read, never kept: reuse one table. Query rows give it back as `row.ctx`, values as text. |

Rules (PACKS §3): check `HC:Readable(...)` / `HC:IsSecret(v)` before any arithmetic or comparison on game values; no
allocation per event; poll only through sources; numbers for game IDs (`HC:ZoneKey()` is always a number: the map ID, 100000 + the instance ID inside an instance, or 0 when unknown; label it with `HC:ZoneName(key)`; query rows give it back as `r.member`);
never persist creature GUIDs; counts, never chat content.

## 4. Reading

| Call | Notes |
|---|---|
| `HC:Query(view, overrides)` → rows, err | `view` = a view id or a query table: `counter, measure, grain, last, range, groupBy, filter, top, order, entity` (LibGranaryDB's), plus `grain = "thisweek"` (the player's choice: ISO week by default, or reset week) and `per = "activeHour"` (divide by `hc:time.active` over the same selection, per zone when grouped by zone). Rows: `{ label, member, value, ctx?, ... }`, `rows.total`. `member` is the label as a number where it is one (item and map IDs). |
| `HC:QueryAsync(view, cb, overrides)` → job | Sliced over frames (2 ms). **Use it for anything big:** a by-item query over 4,096 members costs ~62 ms synchronously in game. `job.Cancel()`. |
| `HC:Series(view, overrides)` / `HC:SeriesAsync(view, cb, overrides)` | `s.keys[i]`, `s.values[i]`. |
| `HC:Live(id, window)` → rate/s, total, seconds | Counters with `liveRate`. In memory. |
| `HC:PeriodKey(grain, t)`, `HC:PeriodInfo(grain, key)` | Period keys and their calendar fields. |
| `HC:GetCounter(id)`, `HC:Counters()`, `HC:GetView(id)`, `HC:Views(counterId)` | Copies. |
| `HC:SetFeasibility(id, status, note)` | Fires `HC_FEASIBILITY_CHANGED`. |
| `HC:ObservedAt(counterId[, dim, member])` → t | (HC-85, `HC:Supports("facts")`) When this character last observed a stock, or one member of it: UTC epoch seconds, nil if never (or only before 2026-12-11). With `fact = true`, the fact's own time. |
| `HC:StorageStats()` | A copy of LibGranaryDB's `db:Stats()`. |

## 5. The dungeon run and bookmarks (DESIGN §22.3; HC-101 P4, 0.6)

**Runs went in 0.6** (`HC:Supports("runs")`, `"splits"`, `"pause"`, `"records"`, `"stints"` answer false;
`HC:Supports("bookmarks")` true). There is nothing to start, pause or stop: the timeline (§5.2) draws lines and any span
between two of them has its totals after the fact. The `*Run` and `*Stint` calls, `HC:RunReading`, `HC:RunReadings`
and the `HC_RUN_*` callbacks are gone. A counter's `runLive = { max = true }` is read as `best = true` (below);
`runLive.member` and `runBreakdowns` are accepted and ignored (a bookmark lists every member of a counter's first big
dimension, and keeps the top 25 members of every breakdown).

**The `run` scope is the dungeon run:** from an instance's door line (`enter`) to its way out (`leave`), then the last
run, held still, until the next dungeon. `HC:Reading(id, "run")`, a tile or a board on `run`, and `HC:Span("run")`
read it; before the character's first dungeon it has no value (state `"norun"`, why `"no run yet"`). It survives a
`/reload` and a logout inside the same instance (time offline is not on its clock). `HC:IsInRun()` → true inside.

**Bookmarks** are spans kept with their numbers copied out, so they never expire (lines do). They come from a dungeon
(each visit with 5 active minutes or more, kept at its leave line, `src = "instance"`, named after the instance; the
player's Options ▸ General switches it off), a board's timer ("Bookmark this", and a Reset with real play: `src =
"board"`), and spans kept by the player (the Timeline tab, `/hc bookmark`) or an addon (`HC:KeepSpan`): `src = "span"`.
Runs saved before 0.6, and runs still open or parked, became bookmarks at the migration (`src = "hand"` or
`"instance"`, their ids kept).

| Call | Notes |
|---|---|
| `HC:Bookmarks(filter)` → list | Newest first (copies). `filter = { character = "current" \| key, since = epoch, src = "instance" \| "board" \| "span" \| "hand", limit }`. Each `{ id, label, char, charName, src, start, stop, elapsed, pausedSeconds, activeSeconds, mainZone, deltas, live, span?, notes?, board?, boardId?, atReset?, splits?, partial? }`: `deltas[counter] = { sum, count, start, stop, lo, hi, by }`, `live[counter] = { max = best single value with its context, m = { [member] = n }, n, dim }`, `span = { from, to, paused }` (its two lines, pinned while kept), `notes` the notices it crossed (`{ t, kind, info }`), `splits` (a run's, kept before 0.6). 500 kept by default (the player's Options ▸ History: 25 to 5000). |
| `HC:GetBookmark(id)`, `HC:DeleteBookmark(id)`, `HC:RenameBookmark(id, label)` | A copy; true or false. |
| `HC:DrawLine([label])` → line id | A line of the player's own (kind `line`, `info = { n = label }`), to pick later. |
| `HC:IsInRun()` → boolean | In a dungeon, its run going on. |

**Best single values:** a counter with `best = true` keeps its best single write, with the write's context, per window
that has a clock (a board's timer, the session, the timeline's segments: so fights, pulls, the dungeon run and every
bookmark have one). A record saved from a board's window has every counter and `live[counter].max`, but no item lists.
A record with `partial = true` was saved by a build between HC-30 and HC-41 (from tile windows): its `deltas` hold
only the counters those tiles watched.

A board's own window is the scope **`timer`** ("the board's timer", DESIGN §16.8): only a tile reads it, through its
board. `HC:Reading(id, "timer")` has no board's window, so it has no value, state `"notimer"`.

## 5.2 Lines and spans (HC-101, DESIGN §22; `HC:Supports("marks")`, `"fightScope"`)

Each character has one **timeline** of lines, drawn for the player: a login and logout, a dungeon's door, a boss,
a fight's start and end, a group change, a quest, a level, a death, the day's end, a build or tracker change. Between
two lines sits a segment: what the counter totals gained in it. A **span** is any stretch between two lines, or from
a line to now; its totals are the sum of its segments. Lines are kept by kind (fights a day, most lines 10 days, the
day lines and notices 30 days by default; Options ▸ History); a line a live span or a bookmark starts or ends at is kept as long.

| Call | Notes |
|---|---|
| `HC:Marks(opts)` → list | Newest first. `opts = { kind = "fight" \| { fight = true, ... }, since = epoch, character = "current" \| key, limit }`. Each `{ id, t, kind, active, zone, level, gold, group, info }`: `id` names the line for `HC:Span` (per character, never reused), `active` is the character's active seconds then, `info` what the kind says (a copy). |
| `HC:Span(from[, to[, opts]])` → span \| nil, why | `from`: a line id, or a scope: `"session"`, `"run"`, `"fight"`, `"pull"`, `"timer"` with `opts.board` (a board window's id). `to`: a line id, or nil / `"now"`. `opts.character`: another character's lines (between two of its lines, or from one to its last line; no scope). Returns `{ character, from, to, start, stop, activeSeconds, totals, best, notes, lines, paused }`: `totals` per counter `{ sum, count, by?, start?, stop? }` (with every member of a big dimension, past 200 a segment in `"other"`), `best` the best single value per counter, `notes` the notices it crosses (`{ t, kind, info }`: "Farmer was off from 14:10"), `lines` how many it holds. A board timer's span leaves out its paused stretches. Why: `"unknown line"`, `"ends before it starts"`, `"no run yet"`, `"started before its lines"` (a board timer older than its lines), `"no fight yet"`, `"no login line"`, `"not for another character"`, `"not ready"`. Not for every frame: it adds segments up. |
| `HC:KeepSpan(from[, to[, label]])` → bookmark id \| nil, why | Keeps a span as a bookmark (§5; `src = "span"`, `span = { from, to }`, with `deltas`, `live` and `notes`). `to` nil or `"now"` draws a line now to end it (`info = { keep = true }`). |

Lines are kept by tier, as the player's Options ▸ History says (0.6): fights a day, most lines 10 days, day lines and
notices 30 days by default; the tiers nest (fights ≤ the others ≤ day lines). An expired line folds its segment into
the next line kept, so every span still kept sums the same.

**The fight and the pull** are scopes like the session (`HC:Reading(id, "fight")`, a tile's or a board's Scope): the
**fight** runs from a combat start to its end and then reads the last fight; the **pull** runs from a combat start to
the next one, so it holds the loot taken after the fight. Before the first fight of a session the state is
`"nofight"`. A reading whose `scopes` names `run`, `session` or `timer` takes them too (DESIGN §21.2), and so does a
`best` reading. They read the timeline (closed segments plus the open one), so they cost nothing between fights.

The callback `HC_MARK` (kind, line id) fires for each line drawn.

## 5.3 Derived spans, your own lines, the clocks (0.6, DESIGN §24; `HC:Supports("derivedSpans")`)

Runs are not stored: they are read off the lines. A **span kind** names the two kinds of line a span sits between.
Built in: `session` (login to logout; a relog within the player's "A relog within" joins the two), `run` (a
dungeon's door to its way out), `boss` (to its end, `info.r` `"kill"` or `"wipe"`), `fight`, `level` (one level up to
the next), `day`, `lap` (one hand-drawn line to the next), `quest` (taken to handed in), `group`. Nothing is open and
nothing is saved for them: a derived span lasts as long as its two lines, and `HC:KeepSpan` makes one a bookmark.

| Call | Notes |
|---|---|
| `HC:SpanKinds()` → list | `{ id, title, plural, tip, auto, pack }`: `auto` when the player has that kind kept as bookmarks by itself (dungeon runs by default; sessions and boss kills in Options). |
| `HC:Spans(kind[, opts])` → list | Newest first, copies. `opts = { character, limit, since, open = false }` (`open = false` leaves out the one still going). Each `{ kind, from, to, start, stop, open, active, gold, zone, level, info }`: `from` and `to` are line ids (`to` nil while it runs), `active` its active seconds and `gold` the change in gold owned, both read from the lines' own stamps (no summing); `info` is what its lines say (`z` a dungeon's zone key, `id` and `r` a boss, `l` a level, `n` a lap's name, `q` a quest id). `HC:Span(from, to)` gives its numbers. |
| `HC:RegisterLineKind(kind, def)` → ok, why | A pack's own kind of line: `kind` namespaced (`"mypack:wave"`), `def = { tier = "coarse" \| "fine" \| "days", group, title, words = function(info) → string }`. `group` is one of the pickers' groups (default `"packs"`, off in From and To until the player ticks it). |
| `HC:DrawMark(kind[, info])` → line id \| nil, why | Draws a line of a registered kind now. `info`: a number, a string, or a flat table of up to 8 numbers, strings and booleans (saved with the line: counts and ids, never names or chat text). |
| `HC:RegisterSpanKind(id, def)` → ok, why | A pack's own kind of span: `def = { title, plural, open = line kind, close = line kind, tip }`, or `chain = true` in place of `close` (one `open` line to the next). It shows on the Timeline tab under the built-in kinds. |
| `HC:Clock()` → table | The character's one running clock: `{ active, lines, since, lastLine = { id, t, kind }, session = { start, active }, run = { start, active, open, zone } }`. `active` is the active seconds every line is stamped with. A board's own timer is not here: it is the board's (§5, scope `timer`). |

The timeline's parameters are the player's (Options ▸ History ▸ Timeline): a snapshot line (`tick`) after 10 active
minutes with no other line, 5 active minutes for a bookmark kept by itself, 5 minutes for a relog to join a session.
A pack reads none of them; it reads spans.

## 5.4 Recaps (0.6, DESIGN §24.3; `HC:Supports("recaps")`)

A recap is what a span says for itself: its headline number, every reading that moved, what happened inside, how it
went over time and how it compares with the earlier ones like it. `/hc recap [kind]` prints one; the Timeline tab's
detail pane is one.

| Call | Notes |
|---|---|
| `HC:Recap(kind)` / `HC:Recap(fromLineId[, toLineId])` / `HC:Recap({ bookmark = id })` → table \| nil, why | Plain data: `{ title, kind, when, start, stop, active, elapsed, zone, headline = { id, title, v, text }, numbers = { { id, title, v, text, perHour } }, moments = { { key, n, text } }, pace, compare, sections, lines }`. `moments` keys: `kills`, `wipes`, `deaths`, `levels`, `questsDone`, `fights`. `pace = { title, counter, values, max, n, step, perHour }`: one flow cut into `n` points of `step` seconds. `compare = { title, n, avg, avgText, pct, pctText, text, words }`: the headline against the average of up to five earlier spans of the same kind and place (the same dungeon, the same boss), nil with fewer than two. `lines`: the short form, a few strings. |
| `HC:RegisterRecapSection(id, def)` → ok, why | A pack's own section of every recap: `id` namespaced, `def = { title, rows = function(record) → { { label, value } } }`. `record` is a copy of the span's record (a bookmark's shape, §5, plus `census` and `pace`). Return nil or an empty list to say nothing. |

A bookmark kept on 0.6 carries `census = { n, fights, kills, wipes, deaths, levels, questsDone }` (only what
happened) and `pace = { n, step, active = { ... }, by = { [counterId] = { ... } } }` for up to eight flows, copied
out while its lines were still there. Older bookmarks have neither, and their recap leaves those parts out.


## 5.5 Experimental readings (0.6, DESIGN §24.5; `HC:Supports("experimental")`)

A reading registered with `experimental = "<one plain sentence>"` is off until the player turns it on in the
Explorer (Readings, Experimental), where the sentence says why it is not trusted yet. Off, it is in no catalog and
its tiles are saved but not drawn; `HC:Reading(id, ...)` still answers and its counters still count. Its aliases and
hidden twins (`unitOf`, `foldInto`) follow it. A reading already on a board when it became experimental stays on.

| Call | Notes |
|---|---|
| `HC:IsExperimental(id)` → reason \| nil | An alias or twin answers for its parent. |
| `HC:ExperimentalReadings()` → list | `{ id, title, reason, on, kept, tracker, pack }`, copies, by pack then title; `kept`: on because it was on a board already. |
| `HC:SetExperimentalOn(id, on)` → ok | The choice is the account's. Fires `HC_EXPERIMENTAL_CHANGED(id, on)`. |

`HC:GetReading(id)` copies carry `experimental`.

## 4.1 Trackers and history (HC-19)

A **tracker** is what the player switches off: a named feature that needs some counters. **Every tracker starts
on** (since 2026-12-17; a pack's started off before), so a pack's numbers count from the moment it is loaded; a
tracker the player switched off stays off. Nothing counts, listens or polls unless a tracker that is on needs it:

```lua
HC:RegisterTracker("mypack:fishing", { title = "Fishing", counters = { "mypack:fish" },
  category = "Fun", icon = 136245, description = "Fish caught, by zone." })
HC:RegisterSource("mypack:loot", { mode = "event", events = { "CHAT_MSG_LOOT" }, feeds = { "mypack:fish" },
  handler = onLoot })
```

| Rule | |
|---|---|
| Active counter | Some tracker that is on lists it (a counter may be in several). `hc:time.active` is active whenever any tracker is on. A counter in no tracker never counts (`counterWithoutTracker` warning). Emits to an inactive counter return `false` quietly |
| Active source | Some counter in its `feeds` is active (no `feeds`: always). Inactive: events unregistered, poll paused, hook calls ignored |
| History | Per tracker: `off` (default: **Live only**), `lifetime`, `daily` (day retention 14, 30, 90 or 365 days), `detailed` (hours 48 h, days 90 d, weeks 2 y). A counter keeps the most any active tracker asks for; `needsHistory` raises a tracker's own |
| History by shape | (HC-87, DESIGN §18; `HC:Supports("setGrains")`) At `daily`, a flow's aggregation set with a dimension whose `cap` is above 500, or with more than one dimension, keeps week, month, year and lifetime and **no days**; the grand total, sets of one small dimension and every set of a stock keep days. `lifetime` and `detailed` derive nothing. To decide for a set yourself, give it `grains`: they hold at every preset, limited to what the preset keeps, and `"week"` means the player's week. A reading of one member over a set that isn't kept as fine as the scope has no value and the state `"coarser"` (§5.1) |
| Live only | No storage at all: its counter total still counts (saved, survives `/reload` and logout), so the session scope, the timeline and bookmarks are exact; storage scopes read "needs history" |
| Freeze, never lose | History lowered or a tracker off: data is frozen (LibGranaryDB r3 `removed = "keep"`, or simply not registered), resumes with a gap. Storage registration can't be undone within a session: switching off stops writes at once and takes full effect at the next `/reload` |
| Delete | The only removal: `HC:DeleteTrackerHistory(id[, "hourly"|"daily"])`, `HC:DeleteCounterData(counterId)` (LibGranaryDB `DropCounter`); both return the estimated bytes freed |

| Call | Notes |
|---|---|
| `HC:RegisterTracker(id, def)` | `title`, `counters`, `default` (`"on"`/`"off"`; left out: on. Pass `"off"` only for a tracker that should wait for the player: one that is costly, or noisy), `needsHistory` (with the tracker on by default this starts history for everyone: declare it only when the tracker is nothing without it), `icon`, `category`, `description`. `counters = {}` (check `HC:Supports("liveTrackers")`) is a tracker of live readings only: it switches its readings on and off, has no history and no history button (Character Stats' phase 1) |
| `HC:Trackers()`, `HC:GetTracker(id)` | Copies: `{ id, title, counters, on, history, days, chosenHistory, lastHistory, needsHistory, pack, packTitle, new, ... }` (`lastHistory`: what the switch brings back, HC-48) |
| `HC:IsTrackerOn(id)`, `HC:SetTrackerOn(id, on)` | Saved per AceDB profile; switching marks it seen |
| `HC:IsDormant(id)` | (HC-103) Is this pack (its name), tracker or feature in the build but switched off? A dormant tracker counts as on (its counters write, its readings read) and shows nowhere: not in `HC:Trackers()`, its readings not in `HC:Readings()` or any catalog, a tile of one not drawn. A pack's own window leaves out a dormant section (Character Stats does) |
| `HC:SetTrackerHistory(id, preset[, days])`, `HC:MarkTrackerSeen(id)` | The presets ("Advanced" in the Trackers window) |
| `HC:SetTrackerKeepHistory(id, on)` | The "Keep history" switch (HC-48): on = the last preset chosen, else daily; off = the `off` preset (frozen, not deleted). A tracker with `needsHistory` keeps what it needs either way |
| `HC:CounterState(id)` | `{ active, history, days, stored }` |
| `HC:TrackerOffImpact(id)` | `{ readings = { titles }, keptBy = { trackers sharing a counter } }`: what to say before switching off |
| `HC:TrackerSize(id)` → bytes, frozen; `HC:UnloadedCounters()` → `{ { id, bytes, title, pack, why } }` | From LibGranaryDB `Stats()`. `why`: `"pack not loaded"` or `"no longer used"` (its pack is loaded but doesn't register it). Titles and packs are saved when a counter is first stored (`HardCountersDB.names`, HC-48); older data is named from its id |
| `HC:ToggleTrackers()` | The Trackers window (`/hc trackers`): per pack, on/off, history, sizes, readings with scopes and [+], "Not loaded" with Delete |

Callback `HC_TRACKERS_CHANGED` (a switch, history, or profile change), `HC_HISTORY_DELETED` (trackerId, part, or
nil, nil, counterId). Players: `/hc track` lists trackers, `/hc track <n> on|off|history <preset> [days]`.

## 4.2 Basics and attributors (HC-21)

Hard Counters ships **Hard Counters Basic** (`HardCounters/Basics/Basics.lua`), written against this public API
only: read it as the reference pack. It is a pack like the others for the player (pack lists, the New board dialog),
always on, and keeps the `hc` namespace through a private call, so every id stays as it was. Counters `hc:money.in`
(`source`, `zone`), `hc:money.out` (`sink`, `zone`), `hc:money.owned` (stock), `hc:xp` (`source`, `zone`); trackers
**Gold** (`hc:goldph`: money in, out, owned) and **Experience** (`hc:xpph`), category "Basic", both on for a fresh
install with history off and never marked *New*. Readings (2026-11-24):

| Id | Title | Notes |
|---|---|---|
| `hc:gold` | Gold in | total or per hour ("Gold/h"); a set of sources, `param.dim = "source"` (loot, quest, vendor, ah, mail, trade, alts, other, none), default everything |
| `hc:goldout` | Gold out | per hour "Gold out/h"; a set of sinks, `dim = "sink"` (repair, vendor, training, travel, ah, mail, trade, alts, other, none), default everything |
| `hc:net` | Net gold | money in minus money out |
| `hc:xpgained` | XP gained | per hour "XP/h"; a set of sources (kill, quest, other, none), default everything |
| `hc:owned` | Gold owned | stock; `change` ("+12g this session") and `toTarget` with a tile's target (HC-96) |
| `hc:ttl` | Time to level | an alias of `hc:xpgained` with `toTarget` (HC-96): calcs `total` (at the period's pace) and `recent` (at the pace now) |
| `hc:rested`, `hc:xplevel` | Rested XP, XP this level | computed |
| `hc:level` | Level | `now` (`UnitLevel`) |

Hidden, still readable: `hc:goldph`, `hc:netph`, `hc:xpph` (aliases of the first readings per hour, HC-51);
`hc:goldfrom` ("Gold from %s", one source) and `hc:spenton` ("Spent on %s", one sink), folded into `hc:gold` and
`hc:goldout` (`foldInto`, §5.1): `HC:Reading("hc:goldfrom", scope, "loot")` still answers.
Another pack's tracker may list Basic's counters (Farmer's Ledger lists the money counters and needs daily history).

Hard Counters Basic measures money and XP as state diffs (`GetMoney`, `UnitXP`); their **source** is `"none"` ("Unknown")
unless a pack names it:

| Call | Notes |
|---|---|
| `HC:SetAttributor(counterId, fn)` | `fn(amount, t, book)` is called at each change of `hc:money.in`, `hc:money.out` or `hc:xp` (`amount` > 0, `t` = `GetTime()`). Call `book(amount, source)` for all or part of it, now or later; whatever isn't booked within **5 s** is booked as `"none"`. `book` never counts more than it was handed, and (0.7.3; it returned nothing before) answers with what it counted, 0 when it counted none: a pack that mirrors a booked amount in a counter of its own (Farmer's Take) adds exactly that. One attributor per counter (the last set wins; `nil` clears). An attributor that errors books the whole change as `"none"` |
| `HC:GetAttributor(counterId)` | The function, or nil |

Switching Gold or Experience back on takes a fresh reading: what changed while it was off is a gap, never a gain.

## 4.3 Auction prices (0.7.3; `HC:Supports("prices")`)

What an item sells for at auction, asked of the auction addons the player already runs. Hard Counters scans nothing and
keeps no prices: `Core/Prices.lua` is one small service with an adapter per addon (a **source**), and packs ask it. With
several, it blends their prices, the freshest counting most (`HC:Supports("priceBlend")`).
Value an item when it is looted and store the value: a price that changes tomorrow does not rewrite yesterday. A price
is an estimate: write it with `HC:EmitEstimate` or `HC:EmitEstimateCtx`, or give the counter `accuracy = "estimate"`.

```lua
local copper, source, days = HC:AuctionPrice(2589, link)          -- nil: no source, or no price for this item
if copper then HC:EmitEstimate("mypack:worth", n * copper) end
```

| Call | Notes |
|---|---|
| `HC:AuctionPrice(itemID[, link])` → copper, key, ageDays, n \| nil | One item's price in whole copper: the blend of every source asked that has one (the rules are below). `key`: the source's when one answered, `"blend"` when several did. `ageDays`: the youngest age a source gave, in days (nil when none said). `n`: how many sources' prices are in it. Pass the link where you have it: an item with a random suffix is priced by it where the source can. Never errors; makes no table and no closure |
| `HC:AuctionPrices(itemID[, link])` → list \| nil | What is behind that price: `{ key, title, copper, ageDays, share }` for each source asked that has one, the largest `share` first (equal ones by order). `share`: its part of the blend, 0 to 1; they add up to 1. nil when no source has a price. A new list each call: for a note or a probe, not for a handler |
| `HC:PriceSource()` → key, title \| nil | Where prices come from now: the one source's key and title, or with several `"blend"` and their titles joined (`"Auctionator + TradeSkillMaster"`). A table read: a reading's `applies` may ask it every time |
| `HC:PriceSources()` → list | `{ key, title, order, available, active, chosen }` each, by order (copies). `active`: prices are asked of it now (with Automatic, true for every available one); `chosen`: the player picked it by name. Asks every source again, so one that became ready since is taken up |
| `HC:SetPriceSource(key)` → ok | The player's choice, account-wide: a source's key, `"auto"` (all of them, blended) or `"none"` (an error for anything else). The control is Options ▸ General ▸ **Auction prices from**; false before the saved settings are read |
| `HC:RegisterPriceSource(key, def)` → key | A source of your own: `def = { title, order, available = function() return bool end, price = function(itemID, link) return copper end, age = function(itemID, link) return days end, onUpdate = function(notify) end }`. `age` and `onUpdate` are optional. `link` is nil when the caller has none. `age` is asked right after `price`, for the same item and before any other source is asked: give it where you can, a fresh price counts more. `onUpdate` is called once a session; call `notify()` whenever the addon's prices change. Namespace the key (`"mypack:ahledger"`); a taken key, a reserved one (`"auto"`, `"none"`, `"blend"`) or a bad definition is an error |

Rules:
- **Automatic** (the default) asks every available source, in `order`, and blends what they answer. A source the player
  chose is asked alone, and gives no price when it isn't available: it does not fall through to another. `"none"` gives
  no price.
- **The blend** is a weighted average, rounded to a whole copper. A price's weight is `2 ^ (-ageDays / 3)`: seen today
  1, three days old a half, six days old a quarter (`HALF_LIFE = 3`). A source that doesn't say how old its price is
  counts as two days old (`UNKNOWN_AGE = 2`), an age below 0 as 0. A source without a price for the item is left out,
  and one price alone is given as it is. Nothing is thrown out: one addon's wild price pulls the average.
- The sources asked are worked out once and kept; again when any addon loads, at `PLAYER_ENTERING_WORLD`, at a
  registration, at a change of the choice, when one is benched, and when `HC:PriceSources()` is called.
- Every call into another addon runs under `pcall`. A throw costs only that source's answer and counts in the health
  counter `priceErrors`; three throws of `price` in a row bench the source for the session (`priceBenched`, one
  warning), and the others go on. A throw of `available` reads as "not there yet" (counted once), a throw of `age` as
  no age.
- A price is taken only when it is a plain number (never a secret one), 1 copper or more and under 1e11; it is floored.
- `HC_PRICES_CHANGED` (§6) fires when the set of sources asked changed (once per change) or the prices of one of them
  did, and shown boards redraw.

The built-in sources, in the order they are asked. Each reads the other addon's globals at the call with `rawget(_G, name)`:

| Order | Key | Addon | Its price | Age |
|---|---|---|---|---|
| 10 | `auctionator` | Auctionator | Its last known price, by link when there is one, else by item id. It says when its prices change | days |
| 20 | `tsm` | TradeSkillMaster | `dbmarket`, else `dbminbuyout` | none |
| 30 | `oribos` | OribosExchange | The realm's market price, else the region's; available once its data is loaded | days |
| 40 | `auctioneer` | Auctioneer | The Forever rewrite's `Stats:OverTime` (else its first statistic), else the older suite's market value | none |
| 50 | `aux` | auxForever | The usual price, else the latest; available once it says it is ready | days |

**Only Auctionator's calls were read from the addon itself.** The other four are written from documentation and
public sources and have not run on Forever yet: a wrong one reads "no price". Diagnostics' probe "HC-116 price
sources" says what each answers; the calls are listed in [`WOW_API.md`](WOW_API.md).

## 5.1 Readings (one number for boards, tooltips and windows; HC-17)

A reading is a counter (or a computation over other readings), a measure and the **scopes** it can be read over,
declared as data:

```lua
HC:RegisterReading("mypack:fish", { title = "Fish caught", rateTitle = "Fish/h", tracker = "mypack:fishing",
  counter = "mypack:fish", scopes = { "run", "session", "today", "week" },
  formatter = "number", order = 10, description = "Fish caught." })
local total = HC:Reading("mypack:fish", "session")
local value, text, settled, state = HC:Reading("mypack:fish", "session", { calc = "perHour" })   -- "12/h"
```

**The calc (HC-51, DESIGN §16.9).** What number a reading gives over its scope is the asker's choice, not a second
reading: `total` (the scope's value) or `perHour` (÷ `hc:time.active` over the same scope; for a `param` in the
`zone` dimension, ÷ the time in that zone). A board tile keeps it as its "Show as". Which calcs a reading allows:
a flow (a counter of kind flow, measure `sum` or `count`, with or without `minus`) both, and `recent`, `trend`,
`toTarget`, `toTargetRecent` below; a whole stock `total`, `change` and `toTarget` (HC-96); one member of a stock, a
`best` reading, a `min`/`max`/`avg` measure `total` only; a `compute` reading what it lists in `calcs` (default `{ "total" }`), and
its function receives the calc as a fourth parameter (`compute(get, scope, arg, calc)`; `get(id, scope, calc)` reads
another reading with a calc). `HC:GetReading(id).calcs` lists them, `.calc` is the default. Asking for a calc the
reading doesn't allow gives no value and the state `"calc"`.

**`recent` (HC-52):** your pace now, per hour: an exponentially weighted rate over the window, half-life 5 active
minutes (fixed), so a gain counts half after 5 minutes and an eighth after 15; AFK and pauses freeze it; early on it
is the plain average. Allowed wherever `perHour` is (flows, `per` readings), and a `compute` reading may list it.
Only over a window with its own clock (`timer`, `run`, `session`): elsewhere the state is `"calc"`. Since
2026-12-11 (HC-86, HC-95, DESIGN §19) also for the whole account (an account board window keeps its rate across
logins), for one zone (the rate counts the time in that zone) and for a set of members (the sum of each member's
rate); not for a set of zones. `ns.Fits` in `Core/Rules.lua` holds every such rule with its reason. `settled` needs 5 active minutes **and** 5 gains (writes to
the counter in the window; for one member, gains seen since it was first asked). Kept in the window, so a
`/reload` keeps it; Reset starts it over; run records have none (`nil`). Titles: `recentTitle`, else the rate title
and " recent" ("Gold/h recent"). `HC:Live(id, window)` is unchanged: a wall-clock rate
over the in-memory 10-minute window of `liveRate` counters, for packs' own displays; boards use `recent`.

**`trend` (HC-53):** `(recent / perHour - 1) × 100` over the same scope, a signed percent; its text in words
(HC-54): "on pace" within ±10%, "87% slower", "13% faster", from twice the pace a multiple ("2.7× faster");
no value until both are settled; allowed and fitting exactly where `recent` is. Within ±10% it is "flat": the built-in
displays show it neutral. Lumpy gains make `recent` peak after each one (DESIGN §16.9 "As built (HC-53)"), so with
a gain every few minutes the trend swings out of the band at a steady pace.

**`change` (HC-96, `HC:Supports("change")`, DESIGN §20):** a whole stock's level now minus its level when the scope
began ("Gold owned: +12g this session"), signed in its text ("+12g 0s 0c", "-3s 0c"). Over a window (`timer`, `run`,
`session`) from the window's start level; over a calendar period from storage's `first` measure,
which every stock now keeps (its change counts from the first write after this version). Not over `now`, not for
one member of a stock, and not for the whole account (whose level would it be?): the state is `"calc"`, or no
value for the account. A whole stock's total over a window is its level, not a gain, so it has none. Title: `changeTitle`, else the title and " change".

**`toTarget`, `toTargetRecent` (HC-96, `HC:Supports("toTarget")`, DESIGN §20):** how long until the value reaches
a target, in seconds (a duration in its text): what is left ÷ the rate. `toTarget` uses the scope's average pace
(`perHour`), `toTargetRecent` the pace now (`recent`, where `recent` is allowed). The target is the asker's
(`HC:Reading`'s `opts.target`, a tile's own target, in the reading's own units: copper for money), else the
reading's natural target: a reading with `toward = "<reading id>"` moves toward that reading's target, read over
its own first scope with the same member (XP gained moves toward XP this level's next level), else its own
`target`. With neither the combination is refused, "needs a target" (R16 in `Core/Rules.lua`); the account has no
natural target. A stock counts down by its `change` over the scope ÷ the active time. At or past the target the
value is `0` and the text "reached"; at no pace (none, or the wrong way) there is no value, `settled` true; while
the pace is young there is no value and `settled` is false (the quality's `settling` mark). Titles:
`toTargetTitle`, `toTargetRecentTitle`, else the title and " (time to target)", " (time to target, pace now)".

**Before HC-51** a per-hour number was its own reading (`per = "activeHour"`). That still works: such a reading's
default calc is `perHour`; with no `rateTitle` its title is the rate's ("Fish/h"), so it allows `perHour` only;
with a `rateTitle`, `title` is the total's and it allows both. Prefer one reading with `rateTitle`. **Aliases:**
`HC:RegisterReading(id, { aliasOf = otherId, calc = "perHour", title?, headline?, order?, description? })`
(registered after its target; no alias of an alias) keeps an old id readable: the same counters and rules as the
target, read with its own calc by default, out of the catalog (`HC:Readings()` and the + menu leave it out unless
`{ aliases = true }`), still in the run list. Saved tiles and presets on an alias are moved to the target with the
alias's calc when the alias is registered. Basics' `hc:goldph`, `hc:netph`, `hc:xpph` are aliases of `hc:gold`,
`hc:net`, `hc:xpgained` per hour. **An alias that replaced a reading with calcs of its own** (HC-96) adds
`calcMap = { total = "toTarget", recent = "toTargetRecent" }`: to a caller it is still that reading, its calcs the
map's keys (others give `"calc"`), each read and titled as the target's mapped calc; saved tiles move with the
mapped calc. Basics' `hc:ttl` is `hc:xpgained` with `toTarget` this way.

| Field | Notes |
|---|---|
| `counter` | The counter read. Or `compute = function(get, scope) ... end` instead: `get(readingId[, scope])` returns another reading's value (nil when it has none); return a number or nil. Derived numbers are never stored, so a corrected formula fixes the past. List what it reads in `inputs = { ids }`. |
| `measure` | `"sum"` (flows' default), `"count"`, `"last"` (stocks' default); HC-27: `"min"`, `"max"` (a stock's lowest and highest level over the scope: our windows keep them as the stock is observed, counting the levels the window started and stopped at; storage needs the counter to declare the measure; over an account-wide window they have no value; a flow's `"max"` is its best single value where a window keeps one, a board's or the open run's `runLive`), `"avg"` (sum / count; nil with no write). With a `param`, our windows serve sums only. Run records keep `lo` and `hi` per stock |
| `minus` | A second counter subtracted over the same scope (net values) |
| `rateTitle` | The title shown per hour ("Gold/h"); default `title .. "/h"` (HC-51) |
| `calcs` | A `compute` reading's calcs: `{ "total", "perHour", "recent" }` (default `{ "total" }`); the function gets the calc (HC-51) |
| `recentTitle` | The title shown with `recent` ("Time to level (current pace)"); default the rate title .. " recent" (HC-52) |
| `toward` | (HC-96) The reading whose natural target this one moves toward: `toTarget` counts down to that reading's target less its value (`hc:xpgained` moves toward `hc:xplevel`'s next level) |
| `changeTitle`, `toTargetTitle`, `toTargetRecentTitle` | (HC-96) The titles shown with `change`, `toTarget`, `toTargetRecent` ("Time to level", "Time to level (current pace)"); defaults above |
| `per = "activeHour"` | Before HC-51: the default calc is `perHour` (and the only one without `rateTitle`, see above). Per hour is `nil` ("-") under one active minute; `settled` is false under 5 active minutes (the built-in displays grey it) |
| `aliasOf`, `calc` | An alias of another reading, read with `calc` by default and hidden from the catalog (HC-51, see above); `calcMap` (HC-96) |
| `hidden` | `true`: registered and readable (`HC:Reading`), but out of the catalog (`HC:Readings()` without `{ aliases = true }`, the + menu, the Trackers tab) and the run lists (2026-11-24). Implied by `foldInto` and `unitOf` |
| `foldInto`, `foldArg` | `foldInto = "<reading id>"`: this reading was merged into that one (2026-11-24). It is hidden; saved tiles and preset tiles on it move to the target, keeping their calc, display, size and name. `foldArg`: `"same"` (the argument carries over: "%s looted" with an item → "Items looted" with that item), `"set"` (it becomes a one-member set of a `multi` target: "Gold from %s" with `loot` → "Gold in" with `{ "loot" }`), or nil (dropped). The old id keeps answering `HC:Reading` |
| `unitOf`, `unitLabel` | `unitOf = "<reading id>"`: a unit twin, the same value in other units (Traveler's speeds in yd/s and % of run speed). It is hidden; a tile on either has **Units** in its menu, listing the main reading and its twins by `unitLabel` (default their titles), and switching keeps everything else about the tile. Give the main reading a `unitLabel` too ("yd/s") |
| `mixList` | `true` (2026-11-25, `HC:Supports("mixList")`): a **mix** tile of this reading lists its parts one per line, each with its amount (in the reading's formatter) and share, under the bar, instead of the shares on one line. The row has a fixed height (six lines), so the board doesn't jump as members appear. Farmer's Fishing basket |
| `pickTitle` | The list name of a reading that needs a member picked, shown until one is ("In bags: pick an item"; default the title with "..." for `%s`) |
| `scopes` | Any of `run`, `session`, `today`, `week` (the player's week choice), `month`, `year`, `lifetime`, `now` (and `timer`). Default `{ "run", "session" }`. **Kinds, not windows** (HC-91, DESIGN §21): `run` or `session` (or `timer`) admits every window of ours with a clock, the board's timer, the dungeon run, the session, the fight and the pull, so a reading that lists one is read over all of them; `HC:GetReading(id).scopes` lists what `HC:Reading` reads (no `timer`), and `HC:Reading(id)` with no scope reads the first of those (the dungeon run). `login` was renamed `session` by HC-49 (2026-11-19), with no alias: a pack listing `login` gets an error |
| `best` | The best single value (from a counter with `best = true`) over a window with a clock: the board's timer, the session, the fight, the pull and the dungeon run (every such window keeps one per counter). Clock scopes only |
| `target` | A natural target for the value: a number, or `function(arg) return n end` (XP to level, the next standing). `HC:ReadingTarget(id[, arg])` reads it. The `bar` and `gauge` displays draw the value toward it, for the `total` calc only (XP to level is no per-hour goal); a tile may set its own, for any calc (DESIGN §16.6). `toTarget` counts down to it (HC-96) |
| `refresh` | `{ "EVENT", ... }` for a `compute` reading whose value changes without a counter write: the engine listens only while the reading is on a shown board, and redraws |
| `applies` | `function() return bool end` (HC-28): is the reading used by this character (class, talents, level)? Asked at every read. When false the reading has no value (state `"inapplicable"`, text "n/a"), and the + menu and the Trackers window list it last, under "Not used by this character". A rule that errors counts as `readingErrors` and leaves the reading listed. `HC:ReadingApplies(id)`; copies carry `applies` (evaluated now) |
| `stale` | `function(arg) return isStale, word end` (HC-28): the value is the last one read, not the current one (a stat that is secret in combat). The value is still returned, with state `"stale"` and `word` as a fifth return ("in combat"); tiles show it greyed with the word after the title and a faint SECRET watermark under the number (2026-12-19). Asked only when there is a value. The pack keeps the last value itself (a `compute` returns it); a stock's `now` is its last observation anyway |
| `live` | `function(arg) return <the game's value> end` (CS-9, check `HC:Supports("livePassThrough")`): for a reading that goes `stale` because the game keeps the value secret, the raw value. Boards hand it straight to a plain tile's font string (`SetFormattedText(format, value)`) while the reading is stale, so the tile stays live in combat with no mark; bars, gauges, account tiles and other scopes keep the stale value. `liveFormat` (default `"%.1f%%"` for `percent`, `"%.0f"` for `number`; none for money and durations: no thousands separators either way). `HC:ReadingLive(id[, arg])` → value, format for a pack's own display: pass both to a widget and do nothing else with the value. `HC:Reading` never returns it |
| `param` | `{ dim = "faction", type = "enum"\|"zone"\|"item"\|"faction"\|"skill", label = function(member) return text end }`: the reading shows **one member** of that dimension, chosen by whoever asks: `HC:Reading(id, scope, arg)`, or the tile's `arg` (DESIGN §16.4). Put `%s` in `title` for the member's label ("%s rep"). `minus` reads the same member; `per = "activeHour"` divides by all active time, or by the time in that zone when `dim = "zone"`. A `compute` gets the argument as its third parameter. v1: sums only. **One member or none (2026-11-24):** `optional = true` (not with `multi`): no member reads the counter's whole total (a `compute` gets `nil`), under the plain title, or `anyTitle` when the plain title isn't it ("Spell damage (best school)"); the picker offers "Any" first (`anyLabel`, e.g. "Any item"; the item picker has it as a button); the reading is added without a pick (an item is asked about first, 0.7.4-beta2: see Pickers) and never reads `noarg`. **A fixed list:** `members = { ... }` on a single `enum` (no `multi`): the picker offers those, in that order, instead of the members counted so far (a spell school). **A skill line (HC-71):** `type = "skill"`, the member is the skill line id; the picker lists the character's skill lines under the skill panel's headers (lines under a header the player collapsed aren't listed), and `filter = function(line) return bool end` (`line = { id, name, group }`, skill readings only) narrows it; labels come from the game by id. **A set instead of one member (HC-60):** `multi = true` (an `enum` parameter of a small dimension), with optional `members = { ... }` (the checklist the tile's menu offers, in this order; else the members counted so far), `presets = { { name = "On foot", members = { ... } }, ... }` and `default` (a preset's name or a list; absent: everything). The reading reads the sum of the set: pass it as `HC:Reading(id, scope, { arg = { "walk", "run" } })` (never as a bare third argument: a table there is the options); no set means the default, no default means the counter's whole total. No member is picked before adding it. A `compute` with the same `param` gets the set and passes it to the readings it `get`s (a filtered ratio). Recent and Trend for a set of some members are the sum of each member's rate (HC-95, 2026-12-11; before, they were not offered), except for a set of zones |
| `ticks` | `true` (HC-90, `HC:Supports("ticks")`, DESIGN §19.3): the value moves with the clock alone (a countdown: `deadline - now`). A shown board with a shown tile of it redraws every second; hidden boards never. For a value that moves only sometimes, `HC:ReadingsChanged()` (below) is still the call |
| `value`, `memberLabel` | `value = "member"` (HC-89, `HC:Supports("memberValues")`, DESIGN §19.4): the `compute` returns a member key ("swim"), not a number; the text is `memberLabel(key)` (else the key). Total only, drawn as a plain number only, no target; needs `compute`; not with `calcs`, `per`, `target`, `best`, `minus` or `param`. There are no text values: a word is a member of a dimension |
| `parts` | `function(arg, scope) return { { label = "Base", value = 100, kind = "base" }, { label = "Gear and buffs", value = 25 } } end` (Sword Coast step 13, `HC:Supports("readingParts")`): where the number comes from, as only your pack knows it. `HC:ReadingParts` and the Alt+click note show these rows instead of the engine's, then the value itself. Each row: `label`, and `value` (a number in the reading's units, formatted by its `formatter`) or `text`; `kind` `"part"` (default), `"less"`, `"over"` or `"base"`. A secret `value` is left out; a function that fails gives no rows and counts `readingErrors`. In combat return the last parts you read, as `stale` does for the value |
| `formatter` | `"money"`, `"duration"`, `"number"`, `"percent"`, `"distance"` (yards: "1,234 yd"), `"speed"` (yards a second: "7.0 yd/s"), `"speedpct"` (a value in yards a second shown as a percentage of the 100% run speed, 7 yd/s, the character sheet's convention: 8.05 reads "115%"; a tile's target is typed as a percentage), `"seconds"` (two decimals: "2.60 s", a weapon's speed), `"decimal"` (one decimal: "45.3", a weapon's DPS, an average item level). For a speed in both forms, register two readings on the same value, the second with `unitOf` (above). Per-hour readings get "/h". Live pass-through formats: `"%.0f yd"` for distance, `"%.1f yd/s"` for speed, `"%.2f s"` for seconds, `"%.1f"` for decimal, none for speedpct (TR-10) |
| `tracker`, `title`, `description`, `headline`, `order` | `description` is one line shown in tooltips and the Trackers window: say what the number counts |

| Scope | Where the number comes from | Needs history |
|---|---|---|
| `run` | the dungeon run (§5): the timeline from an instance's door to its way out, then the last run | no |
| `session` | the session window over the counter totals: a `/reload` carries on, a new login starts over (`login` before HC-49) | no |
| `fight`, `pull` | the timeline (§5.2): the fight from a combat start to its end, then the last fight; the pull from a combat start to the next one (HC-101) | no |
| `today`, `week`, `month`, `year`, `lifetime` | the open bucket of that grain in storage | that grain |
| `now` | a stock's last value, from its counter total: known from the first load after a login, before it is observed again | no |

`HC:Reading(id[, scope[, opts]])` → value, text, settled, state, note[, quality]. `opts = { arg, who, calc, quality, target }` (HC-51; reuse the
table if you call it every frame); the form before HC-51, `HC:Reading(id, scope, arg, who)`, still works (`arg` is
never a table). `arg`: the member of a reading with `param`; `who = "account"`: every character of the account, for
the storage periods and `now` (DESIGN §16.5); `calc`: `"total"`, `"change"`, `"perHour"`, `"recent"`, `"trend"`, `"toTarget"` or `"toTargetRecent"`, nil for the reading's default; `target` (HC-96): a number in the reading's units, the target `toTarget` counts down to
(the text ends in "/h" for `perHour` and `recent`, except on a `compute` reading). `state` is nil, or why there's no value: `"scope"` (not offered), `"calc"` (a calc
the reading doesn't allow), `"off"` (its tracker is off or nothing keeps its counter running; the text is "off"), `"norun"` (no dungeon run yet), `"notimer"` (HC-91: `timer` with no board's window), `"nofight"` (HC-101: `fight` or `pull` before the first fight of the session), `"needs history"`
(the counter keeps no such grain, or for a member: no aggregation set holds that dimension), `"unknown"`, `"error"`
(a compute failed; counted as `readingErrors`), `"noarg"` (a reading with `param` asked without `arg`), `"capped"`
(the member is past a cap and was counted under "other"; the text is "over the limit", never 0),
`"inapplicable"` (HC-28 `applies` said no; the text is "n/a"; since CS-15, `HC:Supports("computeInapplicable")`, also a
`compute` returning `nil, nil, "inapplicable"`: no value for this member right now, such as a crushing blow against a
player, while the reading stays listed), `"coarser"` (HC-87: history is on, but the member's
aggregation set isn't kept as fine as the scope asks, such as one item by day; the text is "kept by week" and
`note` is the finest grain the set keeps: `"week"`, `"month"`, `"year"` or `"lifetime"`). One state comes **with**
a value: `"stale"` (HC-28 `stale` said so); `note` is then the pack's word for why. Otherwise `note` is nil.

**Quality (HC-88, `HC:Supports("quality")`, DESIGN §19.6):** `opts.quality = true` (or a table to fill and reuse)
adds a sixth return, the marks that come **with** a value: `settling` (as `settled` false), `stale` (the word or
true), `estimate` with `estimateWhy` (`"counter"`: the counter's `accuracy`; `"writes"`: some writes were
`HC:EmitEstimate`) and `estimateShare` (0 to 1, for a window's whole counter), `late` (a member counted only since
this time), `partial` (an account value some known character is not in), `asOf` (this character's stock read at
an earlier login: when). Without the option the sixth return is nil and nothing costs more.

**Where a number comes from (Sword Coast step 13, `HC:Supports("readingParts")`):**
`HC:ReadingParts(id[, scope[, opts]])` → a list of rows `{ label, value, text, kind }`, or nil; `opts = { arg, who,
calc }` as `HC:Reading`'s. The last row is the value itself (`kind = "total"`, its `text` as `HC:Reading` writes it);
before it, the amounts behind it, from what is already kept and nothing more:

| The reading | Its rows |
|---|---|
| Its own `parts` (above) | The pack's rows, instead of all of the below |
| A `compute` | Each of its `inputs` with its value over the same scope (`"part"`); not its formula |
| `minus` | The counter (`"part"`) and the counter taken off (`"less"`), by their titles |
| A set of members (`param.multi`) | Each member's amount, largest first: five, then the rest as one row ("3 more"). (0.7.3) With no set picked, a reading that declares its `members` lists those the same way, as long as they add up to the whole (Farmer's Take: coin, quest gold, loot at AH price, loot at vendor price); when a write sits under a member the list doesn't name, there are no rows |
| Per hour | The amount (or the rows above), then the active time it is over (`"over"`; in that zone, for a zone member) |
| `change` | The level at the start (`"base"`) and now |
| `trend` | The pace now and the average pace (`"base"`) |
| The account's `now` | What each character last had, by name. The storage periods keep no such split, so they have none |

nil when the value has nothing behind it but itself (a plain counter's total, `recent`, a time to a target), when there
is no value (any `state` but `"stale"`), or for an unknown id. A new list each call: draw it when asked, not every
frame. Rows are words for a reader, in English like the rest of the engine's text.

**One member:** small dimensions (declared `cap` up to 500) are kept per member for every active counter, with or
without history. A big dimension (items) is kept only for members somebody asked for, from the first ask on; the
timeline's segments (and so every span and bookmark) know every member. Storage scopes ask by `filter` and keep the answer 10 s.

**Pickers (HC-34):** `param.type` chooses how the player picks the member, with no code from the pack. `"item"`:
(0.7.4-beta2, `HC:Supports("itemPicker")`) the item picker, a small window: a name or an item id typed (suggestions:
the last 20 members written to that dimension of the reading's `counter`, the members kept with its history, the bags,
what is worn), an item dragged or clicked onto it, or one Shift-clicked; the member is its numeric item id. An
`optional` item is asked about too, with an Any item button. An item dragged from the bags onto a board also makes a
tile. Until the client was started again after the update, the menu of before is used. `"faction"`: the game's
reputation list (the member is the faction id); `"enum"` and `"zone"`: the members counted so far, or the reading's own
`param.members` in their order; `"skill"` (HC-71, 2026-11-24): the character's skill lines from the game
(`C_SkillInfo`), narrowed by `param.filter`. An `optional` reading's menu starts with "Any" (no member; an item's is the
button above). A `compute` reading with `param` can name a `counter` only to supply that list (Farmer's "In bags: %s").
Key such dimensions by item id and faction id, and give `param.label` so tiles show names. `HC:GetReading(id)`,
`HC:Readings({ scope, tracker })` return copies; since 2026-11-24 they carry `hidden`, `foldInto`, `unitOf`,
`unitLabel` and `param.optional`. `HC:Readings({ aliases = true })` includes aliases and hidden readings.
Run, session and now are allocation-free apart from the text; storage scopes run one small query on open buckets.

**A live reading that moves by itself** (`HC:Supports("readingsChanged")`). A reading computed from a clock of your own (Character Stats' five-second rule: seconds since the last spell that cost mana) changes with no event to list in `refresh`. Call `HC:ReadingsChanged()` while it moves: boards redraw on the next frame, four times a second at most. Stop calling when it stops moving. (Since 0.3.0-beta2 the five-second rule starts only on a real mana spend: your cast succeeded and your mana fell, or, where mana is secret, the spell lists a mana cost; a cast whose cost the game can't tell, Fishing for one, no longer starts it.)

## 5.6 A board preset's look and view (0.5.0, 0.7.4; `HC:Supports("boardLook")`, `"boardColors"`, `"boardViews"`)

Optional fields of `HC:RegisterBoardPreset`'s `def` (§7) and of its tiles:

| Field | On | Meaning |
|---|---|---|
| `alpha` | the board | The whole board's opacity, 0.2 to 1 |
| `bg`, `bgAlpha` | the board | The background: `{ r, g, b }`, and its opacity, 0 to 1 |
| `valueColor` | the board | The colour of its numbers (left out: white) |
| `labelColor` | the board | (0.7.4, `"boardColors"`) The colour of its tiles' names (left out: a faint grey) |
| `color`, `labelColor` | a tile | Its own colour for its number and (0.7.4, `"boardColors"`) for its name; it wins over the board's |
| `mini`, `fold` | the board | `mini = true`: folded to one line (the synopsis view). (0.7.4, `"boardViews"`) `fold = "name"` with `mini = true`: folded to its name, the rest on hover (the minified view); without `mini` it does nothing |

`valueColor`, `labelColor` and `color` take a key (`"white"`, `"gold"`, `"orange"`, `"green"`, `"teal"`, `"blue"`, `"purple"`,
`"red"`, `"grey"`) or, since 0.7.4 (`"boardColors"`), any colour as `{ r, g, b, a }`: 0 to 1, `a` left out for a solid one,
kept to three decimals, your table copied. Check the flag before you use a table: an older Hard Counters refuses a preset
whose tile has one. A tile's colour that is neither is an error; a board's is ignored. Grey (off, not settled yet) and a
trend's green and red still win over the player's colours and yours.

## 6. Callbacks

`HardCounters.RegisterCallback(owner, event, fn)` / `UnregisterCallback(owner, event)`; `fn(event, ...)`.

| Event | Arguments |
|---|---|
| `HC_COUNTER_REGISTERED` | id |
| `HC_NEW_RECORD` | id, measure, value, ctx (copy), previous (lifetime records, throttled by LibGranaryDB) |
| `HC_PERIOD_CLOSED` | id, grain, key |
| `HC_BOOKMARK_ADDED`, `HC_BOOKMARK_CHANGED`, `HC_BOOKMARK_DELETED` | bookmark id (0.6: the `HC_RUN_*` callbacks went with runs) |
| `HC_ZONE_CHANGED` | zone key |
| `HC_MARK` | kind, line id (a line drawn on the timeline, §5.2; `enter` and `leave` start and end the dungeon run) |
| `HC_FEASIBILITY_CHANGED` | id, status, note |
| `HC_PRICES_CHANGED` | none (0.7.3, §4.3): the sources prices are asked of changed, or one of them has new data (at most once a second). Ask `HC:PriceSource()` |

## 7. Helpers

`HC:Supports(feature)` (`"bigDimensions"`: caps up to 4,096, LibGranaryDB API 2; `"setGrains"`: history by shape and a set's own grains, LibGranaryDB r6; 2026-12-11: `"facts"`, `"ticks"`,
`"memberValues"`, `"quality"`, DESIGN §19; `"change"`, `"paceDial"`, `"toTarget"`, DESIGN §20; `"scopeKinds"`, DESIGN §21; 0.7.3: `"prices"`, §4.3, `"estimateCtx"`, §3, and `"optionalTiles"`, below; 0.7.4: `"boardColors"` and `"boardViews"`, §5.6, and `"menuControls"`, below and §10; 0.7.4-beta2: `"itemPicker"`, §5.1 and §10), `HC:IsSecret(v)`, `HC:Readable(...)`, `HC:ChatPattern(globalString)`, `HC:ZoneKey()`,
`HC:ZoneName(key)`, `HC:Now()` (UTC epoch seconds: every stored timestamp), `HC:LoginStart()` ("this login",
survives `/reload`), `HC:IsActive()`, `HC:FormatMoney(c[, coins])` (`coins = true`: the game's coin icons in place of g, s, c, for text the game draws; `HC:Supports("coins")`), `HC:FormatDuration(s)`, `HC:FormatNumber(n, dec)`,
`HC:Phases()`, `HC:CurrentPhase()`, `HC:ToggleRunPanel()`, `HC:ToggleRunList()`.

**Board presets (packs, 2026-11-19).** `HC:RegisterBoardPreset(key, def)` (check `HC:Supports("boardPresets")`): `key`
namespaced (`"hcstats:mage.caster"`), `def = { name, mini, category, class, role, tip, tiles = { { reading, scope, calc, display,
size, extras, arg, optional }, ... } }` (HC-51, DESIGN §16.9): `scope` defaults to the board's timer, `"timer"`; a preset's `"run"` is read as `"timer"` too, as before HC-91 (so a preset can't name the dungeon run; a board made from it can follow the run through its menu's Scope); `calc` to the reading's default;
`display` (`"number"`, `"bar"`, `"gauge"`, `"odometer"` for a count or distance total, `"mix"` for a reading with a small `enum` parameter: HC-63) to `"number"`; `size` (`"large"`, `"half"`, `"line"`) to `"line"`; a large
number gets `extras = { sparkline = true, vsUsual = true }` unless the tile lists its own (`{ "sparkline" }`). Bars and
gauges are drawn as lines whatever the size; a gauge with `calc = "trend"` is a pace dial and needs no target (HC-96,
`HC:Supports("paceDial")`). `change` and the `toTarget` calcs draw as a number only. A tile's `style` of before HC-51 is still read: hero = large number with
both extras, grid = half number, row = line number, bar = line bar, gauge = line gauge. A tile naming an alias
(`hc:goldph`) is made on its target with the alias's calc (its `calcMap`'s for a tile that names a calc), and one naming a folded reading (`foldInto`) on the
reading it was merged into. **Categories (HC-57, 2026-11-24):** `category` is one of `"activity"`, `"role"`,
`"class"`, `"profession"` (a list Hard Counters owns; anything else is an error); a class board also names its class, `class =
"MAGE"` (the class file name; required with `"class"`, an error without it); (0.7.1, `HC:Supports("professionBoards")`)
a profession board names its skill line, `skill = 182` (Classic's id; required with `"profession"`, an error on any
other category), and is listed under **Your professions** when a skill line of the character's is that id or names it
as its parent (Forever lists a profession as a parent line and a child line), else under **Other professions** (a
submenu); `tip` is a line shown when the preset is
hovered. (0.5.0) A class board may name its `role`: `"tank"`, `"healer"`, `"melee"`, `"caster"` or `"ranged"` (anything
else is an error); it is stored and shown as a role word ("Melee damage") by the tutorial; nothing sorts by it yet.
The New board dialog, the Boards tab and the New board menu group the presets: **Activity**, **Your class** (the
boards whose `class` is this character's), **Other classes** (a submenu, in registration order, a title row per
class), **Roles** (0.5.0: last, and only when a pack still registers one), then presets with no category under their
pack's title, then **Your presets**. Also `/hc board new <key>`; tiles whose reading isn't registered are left out
when a board is made. (0.7.3, `HC:Supports("optionalTiles")`) A tile with `optional = true` is also left out when its
reading's `applies` says no at that moment (the Farming board's AH value/h, with no auction addon); without it the tile
is made and reads "n/a". The flag is the preset's only, never saved with the board; anything but a boolean is an error.
A preset's look (opacity, background, colours) and its view (`mini`, `fold`), and a tile's own colours, are in §5.6.

**For a pack's own window (0.5.0, check `HC:Supports("packMenus")`).** `HC:ShowMenu(anchor, items)`: Hard Counters'
popup menu under a frame; `items = { { text, func, disabled, checked, title, danger, tip, sub }, ... }`, the same as
its own menus (boards, tiles, the minimap button: there is one menu). `title = true` is the menu's caption, not an
item: gold, ruled, it does not light up and a click does nothing. `checked = true` draws a box with the game's
tick in it, `checked = false` an empty box (an unticked item of a list of ticks); leave `checked` out for an
ordinary item. `danger = true` is for what destroys something (Delete). The menu takes the ground of `anchor`
(§10: paper over a paper tab, leather over a list, glass over a HUD board), leather where it has none.
(0.7.4, `HC:Supports("menuControls")`; an earlier version draws them as plain rows) Three more, for a menu whose items
fall into groups:

- `{ separator = true }`: a hairline between two groups, with no hover and no click. One at an end of the menu, or next
  to another, is left out, so a group with nothing to offer now leaves no line behind.
- `{ text, slider = { min, max, step, get, set, suffix } }`: a slider in the row, with a field to type the number
  (`K.Slider`, §10). `get()` answers the number now; `set(v, final)` is called live while the thumb is dragged (`final`
  false) and when it is let go, typed or stepped (`final` true). The menu stays open. `tip` and `disabled` as on any item.
- `color = { r, g, b, a }`, or `color = { get = function() return r, g, b, a end }`, on any row: a small swatch of that
  colour at its right (nothing while `get` answers nil).

`HC:AddTile(readingId, anchor, arg)`: what the Explorer's `Add tile...` does: a tile of that reading on a
board (a menu of boards at `anchor` when there are several; the member menu when the reading takes one and `arg` is
nil). (0.7.4-beta2) For an item that is the item picker (§5.1), and it asks also where the item is `optional`: with an
`anchor` and no `arg`, the player picks an item or Any item, and Cancel adds nothing. Without an `anchor` an optional
reading is added for any item, as before. `HC:ShowTracker(trackerId)`: the Explorer on Trackers, that tracker selected.

**Your characters and account-wide values (FM-16).** `HC:IsOwnCharacter(name)`: true for a character of this account
that has loaded Hard Counters ("Name" on this realm, or "Name-Realm" with the realm's spaces dropped, as mail
and chat give it); Hard Counters keeps only name and realm per character (`HardCountersDB.chars`), written at each
load. `HC:ExcludeOnAccount(counterId, dim, member)`: every account-wide sum of that counter (`who = "account"`, any
scope, whole or per member, `minus` included) leaves that member out, and the member asked for on its own reads 0
over the account. Farmer uses it for money between your own characters (`alts`): it moved, nobody earned or spent it.

## 8. Slash commands (players)

One root, `/hc` (also `/hardcounters`). `/hc` alone opens the Hard Counters window (or lists the commands when it has
no tabs); `/hc help` lists them, with the pack each one comes from.

`/hc timeline` (the Timeline tab), `/hc line [name]` (draw a line now), `/hc bookmark [name]` (keep from your last line to now), `/hc board [n | new <preset> | mini <n> | reset]`,
`/hc edit` (edit boards), `/hc panel [compact|full]` (the Farming board), `/hc live` (the Pocket board), `/hc trackers`
(the Trackers window), `/hc track` (the same from the chat line),
`/hc boards`, `/hc overview`, `/hc windows`, `/hc options`, `/hc minimap`, `/hc tutorial` (the tour a first login
gets; `/hc welcome` is its old name), `/hc guide [page]` (the Guide tab, the manual in the game; pages `start`,
`concepts`, `boards`, `tiles`, `window`, `history`, `timeline`, `packs`, `commands`, `authors`), `/hc report [addons]`;
`/hc diag [mark|snap|probes]` (Diagnostics);
`/hc ledger` (Farmer), `/hc stats` (Character Stats). The older `/hcdiag` still works as an alias (`/hcf` and
`/farmer` were deleted by HC-49).

The Guide tab's **Commands** page is built from the same registry as `/hc help`: every subcommand with a help line,
a pack's with its `owner` beside it. Give `RegisterSlash` a help line and your command is documented in the game.

## 9. Windows and subcommands (packs)

Hard Counters owns the window chrome, so every pack window behaves the same: Blizzard's panel frame (border, title,
close, inset; `ButtonFrameTemplate`, with a plain fallback), drag, raise on click, Escape, BlizzMove
(Ctrl+mouse wheel scales it when BlizzMove is installed), and its position and scale saved per profile. Every
window is a **tab of the shared Hard Counters window**; there is no pop-out (removed 2026-11-15, DESIGN §7.1). The
tabs are **one list down the left side of the window** (0.7.2, DESIGN §25). A pack's window is a row of it under the
caption **From your packs**, in the order the packs registered, between Hard Counters' own at the top (Overview,
Boards, Explorer, Timeline) and at the foot (Packs, Options, Guide, Problems & Feedback, and Diagnostics last).
**Nothing in `HC:RegisterWindow` changed for it**: until 0.7.1 the same window was a tab along the bottom, in 0.2.1
and 0.2.2 an icon down the right edge. The tutorial names the packs' tabs by their `title`. Give it an `about` too
(0.4.0): one line, 100 characters at most, on what happens in your tab; the header shows it under the title, left of
Help, and your row's tooltip has it. Give it an `icon` and a `title`: a row has room for about 18 letters of title (a
longer one is cut, its tooltip has it whole), and the player's Tab labels option shows the icon, the title or both;
with icons only the title is in the tooltip. The frame's title names the open tab ("Hard Counters: Ledger").

The shared window is not resizable and is one size for every tab: the body your content gets is 802 × 588 (the frame
around it is 970 × 660, 864 wide while the player shows the list with icons only: the list never takes room from a
tab), wider only when a tab's `minWidth` needs more, capped at the screen. A tab whose `minHeight` (or
`minSize()` height) is taller than the body **scrolls vertically**: your content frame gets that height and the
window adds a scroll bar. Lay your content out to fill whatever room it gets, and keep your minimum honest: a large
width makes the panel wider for every tab, a large height makes yours scroll. Only a window with `dockable = false`
(a HUD, a popup) gets a frame of its own, with a resize grip and a saved size. Check `HC:Supports("windows")`.

| Call | Notes |
|---|---|
| `HC:RegisterWindow(id, def)` → ok, err | `id` is namespaced like a counter (`"hcfarm:ledger"`). `def.build(content)` builds into a plain frame that fills the window body; it runs once, at the first show. Optional: `title` (the tab's label in the list and in its tooltip, and the frame's title while it is open; the Help menu's items are named after it), `about` (0.4.0: one line on what happens in the tab, shown in the header and in the row's tooltip; older Hard Counters ignore it), `icon` (the tab's icon: a texture path such as `"Interface\\Icons\\INV_Misc_Coin_01"` or a file id; without one the row has its title alone, and Hard Counters' icon where the player shows icons only; a Hard Counters before 0.2.1 ignores it), `onShow(content)` / `onHide(content)` (called exactly when the window comes on or goes off screen: start and stop tickers there), `onClose()`, `width`, `height`, `minWidth`, `minHeight` or `minSize()` → w, h, `maxWidth`, `maxHeight`, `fixedHeight()` → h or nil, `remember` (reopen at login if it was open), `escape` (`false`: Escape doesn't close it), `dockable` (`false`: a frame of its own, never a tab), `mainButton` (a label: the shared window gets a "Show/Hide <label>" button for this window), `chrome` (`"hud"`: a plain dark frame with no title bar instead of the panel frame; the content keeps its top-right corner clear for the close button; `titleBar = false` means the same), `strata`, `frameName` (for `dockable = false`: global name of its own frame; BlizzMove remembers frames by name). Sizes are the content's; the host adds its chrome. |
| `HC:RegisterWindowHelp(id, def)` → ok, err | The Help page and the tour of a window you registered: the shared window's **<title> help** and **<title> tour** buttons (**Help** and **Tab tour** before 0.4.0) show them while your tab is open (greyed on a tab without help). `def = { what = "what this tab is", can = { "a thing you can do here", ... } (two or more), effect = "how it changes the player's game", tour = { { title, text, before = function() end }, ... } (two or more steps) }`. Plain English strings; a name in braces, `{Turn on}`, is the exact text of one of your buttons or menu items and is drawn in gold. Returns false and why for an incomplete definition or an unknown window. Guard the call (`if HC.RegisterWindowHelp then`): Hard Counters before 0.2.5 has none. |
| `HC:ShowWindow(id[, show])` | `show` nil toggles. A tab is shown by opening the shared frame on it. |
| `HC:ToggleWindow(id)`, `HC:IsWindowShown(id)` | Shown = on screen (a tab counts only while it is the selected one). |
| `HC:RelayoutWindow(id)` | Re-reads `minSize()` / `fixedHeight()` after the content changed shape. |
| `HC:RegisterSlash(name, fn[, help, owner])` → ok, err | `/hc <name> [args]`; `fn(rest)` gets the text after the name. Lowercase letters and digits; a name already taken (by Hard Counters or another pack) is refused. `owner` labels it in `/hc help` and on the Guide tab's Commands page; a command without `help` works but is listed in neither. Check `HC:Supports("slash")`. |

Content rules: anchor to the content frame's edges (it is resized), redo width-dependent layout in its
`OnSizeChanged`, never show or hide the content frame yourself, and never call `SetParent` on it.

## 10. The Sword Coast kit (a window's look; `HC:Supports("kit")`)

Hard Counters' window has one look, taken from the Character Stats sheet (2026-12-17) and called **Sword Coast**.
A pack's window is drawn with the kit so it looks like the rest: `local K = HC:Kit()` (the same table every
time; nothing in it is a saved table or an Ace type). Plain frames and colour, no Blizzard template, no art file.
Options and Diagnostics keep the older look ("Blizzard") and do not use it.

**Three grounds.** `"parchment"` for a page the player reads or fills in; `"leather"` for a list they search, sort
and act on; `"glass"` (2026-12-18) for what sits over the game world: the HUD boards and what opens from them, cold
and near black, white text, seen through where a ground is painted. The rule: a tab built on a browser, or one
that previews the HUD, is leather; every other tab is parchment; a pack does not draw on glass unless it draws on
the HUD. **A popup takes the ground of what opened it** (a menu, a dialog, a note): `K.GroundOf(frame)` answers a
frame's ground, its own or its nearest parent's, nil in the Blizzard theme. A component names a **role**, the
ground gives the colour (glass: the leather column in cold grey, with white text):

| Role | Parchment | Leather | For |
|---|---|---|---|
| `ground`, `field`, `trough` | paper, a lighter field, a shade | leather, lighter, darker | The body; boxes and input fields; bar troughs and pills |
| `text`, `faint` | ink, faint ink | bone, dim | Body text and numbers; captions, "off", stale values |
| `rule` | dark ink brown | brass | Every hairline |
| `heading`, `name` | ink, oxblood | gold, gold | Headings; a control's name inside prose |
| `good`, `bad`, `caution` | dark green, dark red, brass | light green, light red, amber | A gain or on; a loss or can't; needs a look, an estimate |
| `fill`, `full` | ink brown, brass | gold, green | A bar, and a bar that is full |
| `plate`, `plateText`, `danger`, `dangerText`, `picked`, `pickedText` | | | The action plate, the danger plate, the selected tab |
| `select`, `hover` | washes | washes | The selected row; a hovered row |

Data colours are not roles and are passed as `{ r, g, b }`: a spell school, an item's quality, a class. The parts
of a mix have one palette, the HUD's: `K.MIX` (five colours, in order) and `K.MIX_OTHER`.

**Two faces, eight styles.** The display face is the quest log's title face, the text face the game's own, both
taken from the game's font objects (so another language keeps its substitute). `name` 26, `num` 24, `mid` 17,
`head` 14 are the display face; `value` 16 (a number shown as the HUD shows it: a card of the Boards tab),
`prose` 12 (wrapped, air between lines), `body` 11, `cap` 10 (captions, in capitals: write them so) are the text
face. **A number in a row or a column is `body`; only a boxed number
standing alone is `num` or `mid`.** No shadow on parchment, the game's shadow on leather.

**Measures** (`K.M`): `margin` 12, `gap` 6, `pad` 8, `cap` 16 (the caption's strip at the top of a box), `row`
17 (a row you read), `pick` 20 (a row you click), `control` 22. Every edge and rule is one pixel at any scale: the
kit turns the game's pixel snapping off on every texture it makes (with it on, a line on a control that lands
between two pixels is drawn twice as thick or not at all), and `K.Resnap()` cuts every hairline to one pixel
again after a scale changed (Hard Counters calls it for its own window; call it if you scale a frame of yours
after building it).

| Call | Notes |
|---|---|
| `K.Color(role[, ground])` → r, g, b, a; `K.Code(role[, ground])` → `"\|cff5c1a00"` | A role's colour, and the same as a colour code for a font string (close with `\|r`). An unknown role is the text; no ground is parchment |
| `K.Face(fontString, style[, ground])`; `K.Style(style)` → size, line height | Give a font string of your own a style |
| `K.Ground(frame, ground)` → page | Paints the frame's ground and returns its **page**. Call it in your window's `build(content)` |
| `page:Begin()` ... `page:Finish()` | **Immediate mode.** Each redraw: `Begin`, draw what applies now, `Finish`. What a redraw did not draw is hidden, so a box that does not apply to this character is simply not drawn and the rest closes up. Widgets are pooled: a redraw allocates nothing once warm. Positions are from the page's top left, y downward |
| `page:Box(x, y, w, h, caption)` → box | A field with four hairlines, **its caption along the top edge**, centred: what it holds starts `K.M.cap` under its top. `box:IsShown()` says whether the last redraw drew it. **A frame of your own that sits in a box is made on the page** (`CreateFrame("Frame", nil, page)`, a control with the page as its parent): the page draws under its children, and a sibling of the page may not |
| `page:Row(x, y, w, label, value[, opts])` | A row you read: label, value at the right, a faint rule under both. `opts = { mark = colour, valueColor, valueWidth }` |
| `page:Text(style, x, y, w, text[, justify, colour])`, `page:Para(x, y, w, h, text[, colour])`, `page:Caption(x, y, w, text[, justify])` | One line, cut short when too long; a wrapped paragraph in `prose`; tiny capitals in `faint` |
| `page:Line(x, y, w[, h, colour, alpha, over])` | A rule (no colour: the faint line under a row) or any block of colour |
| `page:Mark(x, y, colour, on[, inside])`, `page:Pill(x, y, w, h)`, `page:Bar(x, y, w, h, frac[, colour])`, `page:Icon(x, y, size, texture[, whole])` | An 8 px square, filled or hollow (`on == false`); a lozenge for a bonus; a bar in a trough whose fill changes colour when full; an icon |
| `page:Hover(x, y, w, h, tip[, onClick])` → room | A room that answers the mouse: a tooltip (below) and a click, `onClick(room, button)` |
| `page:Take(kind, make)` → widget, `page:Place(region, x, y)` | **A widget of your own in the page's pools** (Character Stats' item slot): the next free one of `kind`, made by `make(page)` when the pool has none; place it and show it, and `Finish` hides the ones a redraw left over (it needs a `Hide`). `Place` puts any region at x, y on a whole pixel |
| `K.Edges(parent, region[, layer])` → edges, `K.PaintEdges(edges, r, g, b[, a])`, `K.Hairline(texture[, horizontal])` | For such a widget: four one-pixel hairlines around a region, their colour, and one texture made a pixel high (`horizontal == false`: a pixel wide) |
| `K.SecretMark(holder, on[, ground])` → font string | (2026-12-19) The word SECRET, faint and spaced, centred under what `holder` shows, below its text (ARTWORK layer): for a value of your own the game hides in combat and you show as the last one read. `on = false` hides it. The reading cell below and the HUD's tiles use it |
| `page:Reading(style, x, y, w, h, readingId[, opts])` → on | **A reading shown the one way**: its value; `off` in faint while its tracker is off, and a click turns it on; the last value, faint with a SECRET watermark, while the game hides it in combat (or the game's own value passed through); `-` for no answer. Hover says what it is and shows the first amounts behind it (`HC:ReadingParts`, §5.1: four, then the value); the explain key with a click (Alt unless the player chose another in Options) opens the note of how the number is made, with all of them; right-click offers **Add tile...** and **Its tracker**. `opts = { arg, scope ("now"), justify, title, tip, changed = function() }` |

**Five controls, told apart by shape.** Each takes a tooltip and **must** have one (a control made without is
counted in `K.untipped` and logged). `opts.ground` when the parent is not a page.

| Call | Shape | Use it for |
|---|---|---|
| `K.Action(parent, label, tip, onClick[, opts])` | A filled plate. `opts.danger`: filled in the bad colour. `:SetText`, `:SetUsable(bool)` | Something that happens once: New board..., Reload now. Delete and Reset are danger plates. "..." after a label means it asks first |
| `K.Toggle(parent, tip, onClick[, opts])` | An outlined pill with a box: the game's tick in it is on, empty is off, the caution colour needs a look. `:SetState(word, on)`. `opts.readOnly`: no outline, no click, and a lamp in place of the box (a small square: lit green is on, hollow is off), so what can be switched has a box to tick and what can only be read has none | A state the player switches. The label is the state word, not the action |
| `K.MenuButton(parent, label, tip, onClick[, opts])` | A field with a caret. `:SetText` | Anything that opens a list (`HC:ShowMenu` in `onClick`). Shows the current choice where there is one |
| `K.Tabs(parent, labels, onPick[, opts])` | Joined (side by side, sharing one line), filled when selected; `opts.vertical`, `opts.tips`. `:Select(i)` | Pages of one tab, periods, a list of pages |
| `K.Rail(parent[, opts])` → rail | (0.7.2) A list of tabs down the side of a window: rows of an icon and a label, 24 high, outlined and joined as `K.Tabs` are, the open one filled. `rail:SetGroups(groups)`, `rail:Select(id)`, `rail:SetCompact(bool)` (icons only), `rail.rows[id]`; its groups and the rest are below the table | The tabs of a whole window, more of them than a row of `K.Tabs` holds, or some that come and go. Hard Counters' own window has one: a pack's window is a row of it already and needs none |
| `K.Tick(parent[, ground])` → box | The tick box by itself, 11 px: `box:Set(on[, dead])`, `box:SetGround(ground)` | A row of a list of your own that is ticked or not (the menu's rows use it) |
| `K.Link(parent, label, tip, onClick[, opts])` | No box: underlined, a trailing "»". `:SetText` | Going to another tab |
| `K.Search(parent, hint, onChange[, opts])` | A field with an "x" to clear. `opts.name`: a global name for the edit box | Narrowing a list |
| `K.Field(parent, tip[, opts])` | One line to type in or copy from, in the field's look; its edge turns to the caution colour while the cursor is in it. Returns the edit box: set `OnTextChanged` and the like as usual; for focus use `field:OnFocus(gained, lost)`, which keeps the kit's own. `opts = { width, maxLetters, name }` (`name`: a global name for the edit box) | A name, a note, an address to copy |
| `K.Slider(parent, tip[, opts])` | (0.7.4, `HC:Supports("menuControls")`) A track with a thumb to drag, and a small field at its right to type the number: Enter, or leaving the field, applies it, held to the ends; junk puts the old number back. The mouse wheel steps it. `opts = { width (200), min (0), max (100), step (1), value, suffix ("%"), onChange = function(v, final) }`: `final` is false while the thumb is dragged, true when it is let go, typed or stepped. A drag lands on a step; a typed number need not (it is whole when `step` is). `:SetValue(v)` (never calls `onChange`), `:GetValue()`, `:SetUsable(bool)`, `:Setup(opts)` (the same slider for another number) | A number between two ends: an opacity, a scale |
| `K.Swatch(parent, tip, onClick[, opts])` | (0.7.4, `HC:Supports("menuControls")`) A small chip of a colour, `opts.size` square (16); two shades show behind one that is seen through. `:SetColor(r, g, b[, a])` (no `r`: empty), `:GetColor()`, `:SetUsable(bool)` | A colour the player chose, clicked to change it |
| `K.ItemSlot(parent, tip[, opts])` | (0.7.4-beta2, `HC:Supports("itemPicker")`) A square, `opts.size` (40), that holds one item and shows its icon. An item dragged onto it, or clicked onto it while the cursor carries it, goes back to its bag; the slot holds it and calls `opts.onDrop(id)`. A click, left or right, on a slot that holds an item calls `opts.onClick(slot, button)`: empty it there. `:SetItem(id)` (`nil`: empty; never calls `onDrop`), `:GetItem()`, `:SetUsable(bool)` | An item the player gives by dropping it |
| `K.Scroll(parent, onScroll[, opts])` | A trough and a thumb in plain colour. `onScroll(offset)` when the player drags; `bar:SetRange(max)`, `bar:SetOffset(n)` never call it; hidden with nothing to scroll | A list or a page you scroll yourself |
| `K.Reader(parent[, opts])` | A column of prose the player scrolls, with the wheel or its own bar. `reader:SetBlocks(blocks)` fills it from the top; `reader:Layout()` wraps it again after a resize (call it from your `OnSizeChanged`); `reader:ScrollTo(offset)`; `reader:GetText()`. `opts.onChange(reader)` after every scroll and layout (`reader.off`, `reader.range`, `reader.height`) | A manual, a changelog, a help page: text meant to be read |

A reader's **blocks** are `{ kind, text[, c] }`, drawn in order: `"title"` (a page's title, display face 17),
`"head"` (a section, display face 14), `"p"` (a paragraph in `prose`; a bare string is one), `"item"` (a bullet
with a hanging indent), `"code"` (indented, faint), `"note"` (faint), and `{ kind = "gap", h = 8 }` for air. `c` is
a role or `{ r, g, b }` in place of the kind's own colour. Inside a text, a control's name is yours to colour:
`K.Code("name", ground) .. "New board..." .. "|r"`.

A **rail** is placed by you and needs a height (`rail:SetHeight(h)`, then `rail:Layout()` whenever you change it); its
width is its own: `opts = { ground, width (150), narrow (44, with icons only), compact, onPick(id), onMenu(id, row) }`.
`rail:SetGroups(groups)` fills it from the top: `groups = { { caption, foot, items = { { id, label, icon, tip }, ... } },
... }`. `caption` is a line of capitals over a group (none with icons only); `foot = true` pins a group to the bottom,
under a hairline. Call it again when the list changed: a row keeps its frame by its `id`. Every item needs its `tip`.
A left click fills the row and calls `onPick(id)`, a right click calls `onMenu(id, row)`. `rail:Select(id)` fills a row
without calling back, and none for `nil` or an id with no row (`rail.selected` says which). When there are more rows
than room, the mouse wheel scrolls what is above the foot, a caret at an end says there is more, and `Select` brings
its row into view (`rail:Reveal(id)` and `rail:ScrollTo(offset)` do it by hand).

A toggle can be a **tick box**: `opts = { bare = true, steady = true }` drops the outline and keeps the label in
ink whether it is ticked or not; `:SetChecked(on)` and `:GetChecked()` then read better than `SetState`.
`toggle:SetUsable(false)` draws one that can't be switched now (a rule that only matters while another is ticked):
faint, no click, still saying its state. Actions, toggles, menu buttons and links answer `:GetText()` with their
label. An action is as wide as its label unless you give `opts.width`; a menu button is `opts.width` wide (110)
and a toggle 110 unless `opts.fit` makes it follow its label or its state word. `menuButton:SetUsable(false)` is
a menu with nothing to list now.

**A dialog**: `K.Dialog(name, opts)` → frame, page: a small window of its own (a New board dialog, a help page).
The frame around it is the game's panel frame (title bar, close button), the inside is painted with a ground.
`opts = { width, height, title, ground, strata }`; give it the ground of what opens it (`K.GroundOf(opener)`). It
starts hidden: place it and `Show` it. The player drags it
by any part (`frame.moved` is then true); its X and Escape close it. Build in `frame.inside`, or draw on
`frame.page`; `frame:SetDialogTitle(text)` changes the title.

**One tooltip grammar** (`K.Tip(frame, spec)`; `spec` a table, or a function of the frame returning one): the
game's own tooltip, its lines coloured as item and talent tooltips teach players to read them.

| Field | Line | Colour |
|---|---|---|
| `title` | What it is called | White |
| `kind`, `state`, `on` | "Toggle. Now: on your HUD" | Green when `on`, grey when off, amber for `"warn"` |
| `text` | What it is, in a sentence | Gold |
| `rows = { { label, value[, faint = true] }, ... }` | Where its number comes from (`{ " " }`: a gap) | White, value at the right; the value grey with `faint` (not settled yet) |
| `warn` | Can't, off, needs | Red |
| `caution` | Hidden in combat, an estimate | Amber |
| `hints = { "Click: ...", "Right-click: ..." }` (or `click`, `right`, `alt`) | What each gesture does, one line each | Green |
| (`K.FillTip(tooltip, spec)`) | The same lines into a tooltip someone else owns and shows: a broker's, the minimap button's (the launcher's is drawn so) | As above |
| `custom = function(tooltip, owner)` | A tooltip the game fills itself (an item: `tooltip:SetInventoryItem("player", slot)`); the other fields are not used | The game's |

**The words for states**, the same in every window: `off` (its tracker is off; a click turns it on), a faint value
(hidden in combat, or a rate still settling), `-` (no answer), `~` before an estimate, `needs history`,
`needs <pack>`, `?` (could not be read), and **nothing at all** for what does not apply to this character. An
empty list says in one sentence what is missing and which control makes one.

```lua
local K = HC:Supports("kit") and HC:Kit()
HC:RegisterWindow("mypack:sheet", { title = "My pack", width = 400, height = 200,
  build = function(content)
    local page = K.Ground(content, "parchment")
    local function draw()
      page:Begin()
      page:Box(12, 12, 180, K.M.cap + 3 * K.M.row + 6, "FISHING")
      for i, id in ipairs({ "mypack:caught", "mypack:casts", "mypack:rate" }) do
        local y = 12 + K.M.cap + (i - 1) * K.M.row
        page:Text("body", 20, y + 2, 110, HC:GetReading(id).title)
        page:Line(20, y + K.M.row - 1, 164)
        page:Reading("body", 20, y, 164, K.M.row, id, { scope = "session", changed = draw })
      end
      page:Finish()
    end
    content.draw = draw
  end,
  onShow = function(content) content.draw() end })
```

`/hc kit` (not listed) opens the **pattern page**: every part on both grounds at the window's scale.
