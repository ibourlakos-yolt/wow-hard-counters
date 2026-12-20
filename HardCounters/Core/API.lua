-- API: small public helpers. The rest of the public API lives with its module (Registry, Marks, Bookmarks, Views, ...).
-- Everything on `HardCounters` without a leading underscore is public and documented in docs/API.md.
local ADDON, ns = ...

local HC, U, W = ns.HC, ns.U, ns.wow

local FEATURES = {
  counters = true, sources = true, emit = true, views = true,
  live = true, phases = true, displays = true, report = true,
  windows = true, slash = true,   -- HC:RegisterWindow, HC:RegisterSlash (UI/Windows.lua, UI/Slash.lua)
  liveTrackers = true,            -- RegisterTracker with counters = {} (readings only)
  boardPresets = true,            -- HC:RegisterBoardPreset (UI/BoardModel.lua)
  readingStates = true,           -- reading `applies` and `stale` (HC-28)
  livePassThrough = true,         -- reading `live`, HC:ReadingLive (CS-9: secrets handed straight to widgets)
  readingsChanged = true,         -- HC:ReadingsChanged (a live reading that moves by itself: a timer's progress)
  counterMembers = true,          -- HC:CounterMembers (2026-11-25: the members a small dimension has counted)
  mixList = true,                 -- reading `mixList` (2026-11-25: a mix tile lists its parts with amounts)
  tileSizes5 = true,              -- 0.5.0: tile sizes largeHalf and lineHalf (RegisterBoardPreset)
  boardLook = true,               -- 0.5.0: a preset's valueColor, alpha, bg, bgAlpha; a tile's color
  packMenus = true,               -- 0.5.0: HC:ShowMenu, HC:AddTile, HC:ShowTracker (a pack window's right-click menu)
  coins = true,                   -- 0.6.0: HC:FormatMoney(copper, true) answers with the game's coin icons
  computeInapplicable = true,     -- CS-15: a compute returning nil, nil, "inapplicable" reads "n/a" for that member
  facts = true,                  -- (HC-85) a stock's time of observation: counter `fact`, HC:ObservedAt
  ticks = true,                   -- (HC-90) reading `ticks`: shown boards redraw it every second
  memberValues = true,            -- (HC-89) reading `value = "member"`, `memberLabel`: a member key as the value
  quality = true,                 -- (HC-88) HC:Reading's quality (opts.quality), HC:EmitEstimate
  change = true,                  -- (HC-96) the calc "change": a stock's level now less when the scope began
  paceDial = true,                -- (HC-96) a gauge takes trend, with no target: a dial centred on "on pace"
  toTarget = true,                -- (HC-96) the calcs "toTarget" and "toTargetRecent", a reading's "toward", ReadingOver's target
  scopeKinds = true,              -- (HC-91) the scope "timer"; scopes name kinds
  marks = true,                   -- (HC-101 P2) HC:Marks, HC:Span, HC:KeepSpan, the callback HC_MARK
  fightScope = true,              -- (HC-101 P2) the scopes "fight" and "pull", read from the timeline
  bookmarks = true,               -- (HC-101 P4) HC:Bookmarks, GetBookmark, RenameBookmark, DeleteBookmark, DrawLine;
                                  -- HC_BOOKMARK_ADDED, _CHANGED, _DELETED; "run" is the dungeon run, from the timeline
  experimental = true,            -- reading `experimental` (off until the player turns it on in the Explorer):
                                  -- HC:IsExperimental, HC:ExperimentalReadings, HC:SetExperimentalOn
  derivedSpans = true,            -- (0.6) HC:SpanKinds, Spans, RegisterSpanKind, RegisterLineKind, DrawMark, Clock
  recaps = true,                  -- (0.6) HC:Recap, RegisterRecapSection; a bookmark's census and pace
  readingParts = true,            -- (Sword Coast step 13) HC:ReadingParts, a reading's own `parts`
  professionBoards = true,        -- (0.7.1) a preset's category "profession" with its `skill` line id
  clients = true,                 -- (0.8.0) HC:Client, HC:EventMissing: one zip loads on Forever, Retail and the
                                  -- Classic clients; an event the client lacks is skipped, never an error
  -- (HC-101 P4, 0.6) runs went: "runs", "splits", "pause", "records", "stints" answer false now
  runs = false, splits = false, pause = false, records = false, stints = false,
  hist = false, autoRuns = false, journal = false,
}

--- Capability probe: HardCounters:Supports("bookmarks"), Supports("marks").
function HC:Supports(feature)
  -- dimensions with caps up to 4096 (LibGranaryDB API_VERSION 2; only the newest embedded copy runs)
  if feature == "bigDimensions" then return (ns.GDB and ns.GDB.API_VERSION or 0) >= 2 end
  -- (HC-87) history by shape: an aggregation set's own `grains`, the reading state "coarser" (LibGranaryDB r6)
  if feature == "setGrains" then return (ns.GDB and ns.GDB.Supports and ns.GDB:Supports("setGrains")) == true end
  -- the Sword Coast kit, HC:Kit() (UI/Kit.lua; a file added to the TOC is read at the next full start of the game)
  if feature == "kit" then return ns.Kit ~= nil end
  return FEATURES[feature] == true
end

--- (0.8.0) Which game this is: "forever", "retail", "mists", "tbc", "era" or "other". Branch on what exists
--- (type(fn) == "function"), not on this; use it for game data (level tables, classes) and for words.
function HC:Client() return W.client() end

-- the game's name for a player (Overview's head line, the Guide)
local CLIENT_NAME = { forever = "WoW Forever", retail = "World of Warcraft", mists = "Mists of Pandaria Classic",
  tbc = "Burning Crusade Classic", era = "Classic Era" }
--- The client's name in words: "WoW Forever", "Classic Era", ...
function ns.ClientName()
  local w = W.client()
  return ns.L[CLIENT_NAME[w] or "this game client"]
end

--- (0.8.0) true when the client doesn't have this event (a source listening to it never runs).
function HC:EventMissing(event) return ns.EventMissing(event) end

--- true if v is a secret value (Midnight restrictions). Check BEFORE any arithmetic or comparison (PACKS §3 rule 1).
function HC:IsSecret(v)
  return W.isSecret(v)
end

--- true if none of the arguments is secret; counts a rejection otherwise. For guards in pack handlers:
---   if not HardCounters:Readable(amount) then return end
function HC:Readable(...)
  for i = 1, select("#", ...) do
    if W.isSecret((select(i, ...))) then
      ns.Count("secretsRejected")
      return false
    end
  end
  return true
end

--- A Lua pattern from one of the client's format strings (e.g. LOOT_ITEM_SELF): magic characters escaped,
--- %s -> (.-), %d -> (%d+), positional %1$s handled, anchored. Use it for every chat parser (no English literals).
function HC:ChatPattern(fmt)
  return U.patternFrom(fmt)
end

function HC:FormatDuration(seconds) return U.duration(seconds) end
--- Copper as "12g 34s 56c". `coins` = true: the game's coin icons in place of the letters, for text the game
--- draws (a window, a tooltip), not for chat or a report (HC:Supports("coins"); an older Hard Counters ignores it
--- and answers with the letters).
function HC:FormatMoney(copper, coins)
  if coins then return U.coins(copper) end
  return U.money(copper)
end
function HC:FormatNumber(n, decimals) return U.number(n, decimals) end

--- The player's zone key as stored in every "zone" dimension, always a number (HC-25): a map ID outdoors, 100000 +
--- the instance ID inside an instance, 0 when unknown. Label it for display with HardCounters:ZoneName(key).
function HC:ZoneKey()
  return ns.currentZone or W.zone()
end

function HC:ZoneName(key)
  return W.mapName(key)
end

--- (2026-11-25) The members of a counter's small dimension (cap up to 500) this character has counted, as a new list
--- (unsorted; "other" and "none" left out): kept in the saved counter total, so a /reload or a login keeps them, with or
--- without history. A big dimension gives only the members a tile watches. Farmer's "Fish in bags" sums them.
function HC:CounterMembers(counterId, dim)
  if type(counterId) ~= "string" or type(dim) ~= "string" or not ns.TotalMembers then return {} end
  return ns.TotalMembers(counterId, dim, {})
end

--- UTC epoch seconds (the timestamp format of everything Hard Counters stores).
function HC:Now()
  return W.now()
end
