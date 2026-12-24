-- Basics (TRACKERS_AND_BOARDS §4, HC-21): gold and XP per hour, shipped with Hard Counters itself (the user's
-- decision, 2026-11-15). Written ONLY against the public API (the global HardCounters), so it is also the reference
-- pack for authors: counters, trackers, sources with feeds, readings (computed ones too) and attributors.
--
-- Money and XP are state diffs (GetMoney, UnitXP): the truth. Where they came from (loot, quest, vendor...) is
-- "none" ("Unknown") unless a pack supplies an attributor: HardCounters:SetAttributor(counterId, fn). Basics hands
-- each change to it as fn(amount, t, book); the attributor calls book(amount, source) for all or part of it, now or
-- later (Farmer matches chat lines that arrive just before or after PLAYER_MONEY). Whatever isn't booked within
-- ATTR_TIMEOUT seconds is booked as "none", so nothing is ever lost or counted twice.
-- Mail between your own characters counts on both sides, gold/h included (Farmer DESIGN §4.1, user, 2026-11-15).
--
-- Hard Counters Basic (the user, 2026-11-24): to the player this is a pack like the others, always on, shipped
-- inside Hard Counters. Its one call outside the public API registers it as that pack, keeping the `hc` namespace
-- so every id it ever saved stays the same.
local ADDON, ns = ...
local HC = HardCounters
if not HC then return end
if ns and ns.RegisterBuiltinPack then ns.RegisterBuiltinPack("Basic", { title = "Hard Counters Basic" }) end

local GetTime, GetMoney, UnitXP, UnitXPMax, UnitLevel = GetTime, GetMoney, UnitXP, UnitXPMax, UnitLevel
local GetXPExhaustion = GetXPExhaustion
local After = C_Timer and C_Timer.After
local type, pcall = type, pcall

local IN, OUT, OWNED, XP = "hc:money.in", "hc:money.out", "hc:money.owned", "hc:xp"
--- Seconds Basics waits for an attributor's answer before booking the rest as "none" (TRACKERS_AND_BOARDS §11.1,
--- settled with Farmer's attribution tests: its window is 2 s and its expiry check runs at 2.25 s).
local ATTR_TIMEOUT = 5

local function zone() return { name = "zone", cap = 64 } end
local DIFF = { status = "unverified", ref = "api-surface.md#economy-and-progression",
  note = "the total is exact (a state diff); sources need an attributor (Farmer), else they read Unknown" }

---------------------------------------------------------------------------
-- Counters (moved from Farmer, same shapes)
---------------------------------------------------------------------------

HC:RegisterCounter({ id = IN, version = 1, kind = "flow", unit = "copper", measures = { "sum", "count", "max" },
  dimensions = { { name = "source", cap = 16 }, zone() }, aggregations = { {}, { "source" }, { "zone" } },
  context = { max = { "zone" } }, title = "Money in", category = "Economy", formatter = "money", accuracy = "exact",
  capture = { mode = "snapshot-diff", source = "PLAYER_MONEY + GetMoney()" }, feasibility = DIFF,
  liveRate = true })

HC:RegisterCounter({ id = OUT, version = 1, kind = "flow", unit = "copper", measures = { "sum", "count", "max" },
  dimensions = { { name = "sink", cap = 16 }, zone() }, aggregations = { {}, { "sink" }, { "zone" } },
  context = { max = { "zone" } }, title = "Money out", category = "Economy", formatter = "money", accuracy = "exact",
  capture = { mode = "snapshot-diff", source = "PLAYER_MONEY + GetMoney()" }, feasibility = DIFF })

HC:RegisterCounter({ id = OWNED, version = 1, kind = "stock", unit = "copper", measures = { "last", "min", "max", "twa" },
  title = "Gold owned", category = "Economy", formatter = "money", accuracy = "exact",
  capture = { mode = "pull-snapshot", source = "GetMoney()" }, feasibility = { status = "unverified" } })

HC:RegisterCounter({ id = XP, version = 1, kind = "flow", unit = "xp", measures = { "sum", "count" },
  dimensions = { { name = "source", cap = 8 }, zone() }, aggregations = { {}, { "source" }, { "zone" } },
  title = "Experience", category = "Progression", formatter = "number", accuracy = "exact",
  capture = { mode = "snapshot-diff", source = "PLAYER_XP_UPDATE + UnitXP()" }, feasibility = DIFF,
  liveRate = true })

---------------------------------------------------------------------------
-- Trackers: the two starters, on for a fresh install (TRACKERS_AND_BOARDS §0.3), history off
---------------------------------------------------------------------------

-- (HC-39 a) named for their subject, not one member: the ids stay
HC:RegisterTracker("hc:goldph", { title = "Gold", category = "Basic", icon = 133784,
  counters = { IN, OUT, OWNED }, default = "on",
  description = "Gold in and out, net, by source, and the gold you own: totals or per active hour, this run, this session, or by day with history." })
HC:RegisterTracker("hc:xpph", { title = "Experience", category = "Basic", icon = 894556,
  counters = { XP }, default = "on",
  description = "Experience gained (per active hour too), your level, time to level and rested XP." })

---------------------------------------------------------------------------
-- Attribution plumbing: hand a change to the attributor, book what it answers, time out the rest
---------------------------------------------------------------------------

local pending = { [IN] = { amount = 0, t = 0 }, [OUT] = { amount = 0, t = 0 }, [XP] = { amount = 0, t = 0 } }
local ctx = {}            -- reused: zone comes from the dimension
local overbooked = 0

local function emit(id, amount, source)
  if id == XP then return HC:Emit(id, amount, source, HC:ZoneKey()) end
  return HC:EmitCtx(id, amount, ctx, source, HC:ZoneKey())
end

--- The attributor's book(amount, source). (0.7.3) It answers with what it counted, 0 when it counted none (nothing
--- left to book, or the tracker went off in between), so a pack can mirror a booked amount exactly (Farmer's Take).
local function makeBook(id)
  local p = pending[id]
  return function(amount, source)
    if type(amount) ~= "number" or amount <= 0 then return 0 end
    if amount > p.amount then
      overbooked = overbooked + (amount - p.amount)   -- an attributor booking more than it was given: never count it
      amount = p.amount
    end
    if amount <= 0 then return 0 end
    p.amount = p.amount - amount
    return emit(id, amount, type(source) == "string" and source ~= "" and source or "none") and amount or 0
  end
end
local book = { [IN] = makeBook(IN), [OUT] = makeBook(OUT), [XP] = makeBook(XP) }

local timing = false
local function expire()
  timing = false
  local now = GetTime()
  local waiting = false
  for id, p in pairs(pending) do
    if p.amount > 0 then
      if now - p.t >= ATTR_TIMEOUT then book[id](p.amount, "none") else waiting = true end
    end
  end
  if waiting then
    timing = true
    After(1, expire)
  end
end

local function hand(id, amount)
  local fn = HC:GetAttributor(id)
  if not fn then emit(id, amount, "none"); return end
  local p = pending[id]
  local t = GetTime()
  p.amount = p.amount + amount
  p.t = t
  local ok = pcall(fn, amount, t, book[id])
  if not ok then book[id](p.amount, "none"); return end
  if p.amount > 0 and not timing and After then
    timing = true
    After(ATTR_TIMEOUT, expire)
  end
end

--- For tests and diagnostics: what is waiting for an attributor's answer, and how much was over-booked.
function HC:_BasicsPending() -- luacheck: ignore 122 (a test and diagnostics hook, private by its underscore)
  return pending[IN].amount, pending[OUT].amount, pending[XP].amount, overbooked
end

---------------------------------------------------------------------------
-- Sources
---------------------------------------------------------------------------

local lastMoney
local function readMoney()
  local m = GetMoney()
  if not HC:Readable(m) or type(m) ~= "number" then return nil end
  return m
end

HC:RegisterSource("hc:money", { mode = "event", events = { "PLAYER_MONEY", "PLAYER_ENTERING_WORLD" },
  feeds = { IN, OUT, OWNED }, handler = function(event)
    local m = readMoney()
    if not m then return end
    if event == "PLAYER_MONEY" and lastMoney then
      local d = m - lastMoney
      if d > 0 then hand(IN, d) elseif d < 0 then hand(OUT, -d) end
    end
    lastMoney = m                 -- the first reading (login, or the tracker just switched on) is a baseline
    HC:Observe(OWNED, m)
  end })

--- XP gained between two readings, across at most one level-up (the previous level's max is known).
local function xpDelta(lastXP, lastMax, lastLevel, xp, level)
  if not (lastXP and lastMax and lastLevel and xp and level) then return 0 end
  if level == lastLevel then
    -- XP never goes down within a level; a drop means a ding that UnitLevel hasn't caught up with yet
    if xp < lastXP then return (lastMax - lastXP) + xp end
    return xp - lastXP
  elseif level == lastLevel + 1 then
    local d = (lastMax - lastXP) + xp
    return d > 0 and d or 0
  end
  return 0 -- several levels at once (or a level reset): unknown, don't guess
end

local lastXP, lastMax, lastLevel
local function readXP()
  local a, m, l = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
  if not HC:Readable(a, m, l) then return nil end
  return a, m, l
end

HC:RegisterSource("hc:xp", { mode = "event", events = { "PLAYER_XP_UPDATE", "PLAYER_ENTERING_WORLD" },
  feeds = { XP }, handler = function(event, unit)
    if event == "PLAYER_XP_UPDATE" and unit and unit ~= "player" then return end
    local a, m, l = readXP()
    if not a then return end
    if event == "PLAYER_XP_UPDATE" then
      local d = xpDelta(lastXP, lastMax, lastLevel, a, l)
      if d > 0 then hand(XP, d) end
    end
    lastXP, lastMax, lastLevel = a, m, l
  end })

-- Switching a tracker back on starts a fresh baseline: what changed while it was off is a gap, never a gain.
local owner = {}
HC.RegisterCallback(owner, "HC_TRACKERS_CHANGED", function()
  local st = HC:CounterState(IN)
  local stOut, stOwned = HC:CounterState(OUT), HC:CounterState(OWNED)
  if (st and st.active) or (stOut and stOut.active) or (stOwned and stOwned.active) then
    if lastMoney == nil then lastMoney = readMoney() end
  else
    lastMoney = nil
  end
  local sx = HC:CounterState(XP)
  if sx and sx.active then
    if lastXP == nil then lastXP, lastMax, lastLevel = readXP() end
  else
    lastXP, lastMax, lastLevel = nil, nil, nil
  end
end)

---------------------------------------------------------------------------
-- Readings (what a board can show)
---------------------------------------------------------------------------

local ALL = { "run", "session", "today", "week", "month", "year", "lifetime" }

-- One reading per thing counted; per hour is the tile's calc (DESIGN 16.9, HC-51). The old per-hour twins
-- (hc:goldph, hc:netph, hc:xpph) stay as hidden aliases: HC:Reading("hc:goldph", scope) keeps its value, and the run
-- list and the launcher keep showing them.
-- Sources and sinks (2026-11-24): the keys a pack's attributor books (Farmer's), and "none" for what none named.
-- A tile picks some or all of them; all is the whole counter, with its recent rate and trend.
local MONEY_LABEL = {
  loot = "Loot", quest = "Quests", vendor = "Vendor", ah = "Auction house", mail = "Mail", trade = "Trade",
  alts = "Your characters", repair = "Repairs", training = "Training", travel = "Travel", other = "Other",
  none = "Unknown", kill = "Kills",
}
local function moneyLabel(k) return MONEY_LABEL[k] end
local SOURCES = { "loot", "quest", "vendor", "ah", "mail", "trade", "alts", "other", "none" }
local SINKS = { "repair", "vendor", "training", "travel", "ah", "mail", "trade", "alts", "other", "none" }
local XP_SOURCES = { "kill", "quest", "other", "none" }

-- (the user, 2026-11-24) "Gold in", not "Gold earned": mail from your own characters, auction sales and trades
-- count too. One reading with the source as the tile's filter ("Gold from %s" was folded into it).
HC:RegisterReading("hc:gold", { title = "Gold in", rateTitle = "Gold/h", tracker = "hc:goldph", counter = IN,
  param = { dim = "source", multi = true, members = SOURCES, label = moneyLabel, presets = {
    { name = "Loot and quests", members = { "loot", "quest" } },
    { name = "Not from your characters", members = { "loot", "quest", "vendor", "ah", "mail", "trade", "other", "none" } } } },
  scopes = ALL, formatter = "money", order = 20,
  description = "Every copper this character received: loot, quests, sales, mail (from your other characters too)."
    .. " Pick the sources on the tile (default: all)." })
HC:RegisterReading("hc:net", { title = "Net gold", rateTitle = "Net gold/h", tracker = "hc:goldph", counter = IN,
  minus = OUT, scopes = ALL, formatter = "money", order = 21, description = "Money in minus money out." })
HC:RegisterReading("hc:goldph", { aliasOf = "hc:gold", calc = "perHour", headline = true, order = 10,
  description = "Gold in per active hour (AFK and loading screens don't count)." })
HC:RegisterReading("hc:netph", { aliasOf = "hc:net", calc = "perHour", order = 11,
  description = "Money in minus money out, per active hour." })
-- "Gold out" (2026-11-24): everything that left, by sink; it had no total before ("Spent on %s" was one sink).
-- Not "spent": gold mailed to your own characters counts too.
HC:RegisterReading("hc:goldout", { title = "Gold out", rateTitle = "Gold out/h", tracker = "hc:goldph", counter = OUT,
  param = { dim = "sink", multi = true, members = SINKS, label = moneyLabel, presets = {
    { name = "Not to your characters", members = { "repair", "vendor", "training", "travel", "ah", "mail", "trade", "other", "none" } } } },
  scopes = ALL, formatter = "money", order = 21.5,
  description = "Every copper that left this character: repairs, purchases, training, flights, mail (to your other"
    .. " characters too). Pick the sinks on the tile (default: all)." })
-- The one-source readings before 2026-11-24: folded into the filters above (their tiles move there), still readable.
HC:RegisterReading("hc:goldfrom", { title = "Gold from %s", tracker = "hc:goldph", counter = IN,
  param = { dim = "source", type = "enum", label = moneyLabel }, scopes = ALL, formatter = "money", order = 26,
  foldInto = "hc:gold", foldArg = "set", description = "Gold in from one source." })
HC:RegisterReading("hc:spenton", { title = "Spent on %s", tracker = "hc:goldph", counter = OUT,
  param = { dim = "sink", type = "enum", label = moneyLabel }, scopes = ALL, formatter = "money", order = 27,
  foldInto = "hc:goldout", foldArg = "set", description = "Gold out to one sink." })
-- (HC-96) XP gained moves toward XP this level's target, the next level: its Time to target is the time to level
HC:RegisterReading("hc:xpgained", { title = "XP gained", rateTitle = "XP/h", tracker = "hc:xpph", counter = XP,
  param = { dim = "source", multi = true, members = XP_SOURCES, label = moneyLabel },
  scopes = ALL, formatter = "number", order = 22, toward = "hc:xplevel",
  toTargetTitle = "Time to level", toTargetRecentTitle = "Time to level (current pace)",
  description = "Experience gained. Pick the sources on the tile (default: all; kills and quests need the Farmer pack)."
    .. " Show as Time to level: the XP left in this level at your pace." })
HC:RegisterReading("hc:xpph", { aliasOf = "hc:xpgained", calc = "perHour", headline = true, order = 12,
  description = "Experience per active hour." })

-- (HC-96) Time to level was a reading of its own (a compute over XP/h); it is XP gained shown as Time to target now.
-- The old id stays as an alias: saved tiles fold into XP gained, its "recent" is the current pace.
HC:RegisterReading("hc:ttl", { aliasOf = "hc:xpgained", calc = "toTarget", order = 23,
  calcMap = { total = "toTarget", recent = "toTargetRecent" },
  description = "XP left in this level divided by your XP per hour over the same scope (or your recent XP per hour)." })

-- (2026-12-19, the user: a "time to level cap" reading for the levelling collection, "find a more awesome name for
-- it") Journey's End: the XP left to the level cap at your XP per hour over the scope. The XP left is what is left
-- of this level, then every level after it. The game gives the size of the level you are in only (UnitXPMax), so
-- the levels ahead come from Classic's table (1 to 60; it sums to 4,084,700), scaled by how the level you are in
-- compares with the table's: if Forever sized its levels differently, the estimate follows. Above the table: none.
local XP_TO_NEXT = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400,
  16000, 17700, 19400, 21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, 50800,
  54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700, 95800, 101000, 106300, 111800, 117500, 123200,
  129100, 135100, 141200, 147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800 }
ns.XP_TO_NEXT = XP_TO_NEXT

--- The level cap: the game's (GetMaxPlayerLevel, MAX_PLAYER_LEVEL), else 60.
local function levelCap()
  local f = rawget(_G, "GetMaxPlayerLevel")
  if type(f) == "function" then
    local ok, v = pcall(f)
    if ok and HC:Readable(v) and type(v) == "number" and v > 0 then return v end
  end
  local m = rawget(_G, "MAX_PLAYER_LEVEL")
  if type(m) == "number" and m > 0 then return m end
  return 60
end

ns.LevelCap = levelCap                  -- (UI/BoardModel.lua: a new character's pocket follows it)

--- XP left to the level cap (0 at the cap), or nil (no answer from the game, or a cap above the table).
function ns.XPToCap()
  local ux, um, ul = rawget(_G, "UnitXP"), rawget(_G, "UnitXPMax"), rawget(_G, "UnitLevel")
  if type(ux) ~= "function" or type(um) ~= "function" or type(ul) ~= "function" then return nil end
  local a, m, l = ux("player"), um("player"), ul("player")
  if not HC:Readable(a, m, l) or type(a) ~= "number" or type(m) ~= "number" or type(l) ~= "number" then return nil end
  local cap = levelCap()
  if l >= cap then return 0 end
  if cap - 1 > #XP_TO_NEXT then return nil end
  local own = XP_TO_NEXT[l]
  local scale = (own and m > 0) and m / own or 1
  local left = math.max(0, m - a)
  for lv = l + 1, cap - 1 do left = left + XP_TO_NEXT[lv] * scale end
  return math.floor(left + 0.5)
end

HC:RegisterReading("hc:ttcap", { title = "Journey's End", tracker = "hc:xpph", inputs = { "hc:xpgained" },
  scopes = ALL, formatter = "duration", order = 23.5, refresh = { "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP" },
  description = "Time to the level cap at your XP per hour over the scope: what is left of this level, then every"
    .. " level after it. An estimate: the game sizes only the level you are in, so the levels ahead follow the"
    .. " classic experience table, scaled to the size of yours.",
  compute = function(get, scope)
    local left = ns.XPToCap()
    if left == nil then return nil end
    if left <= 0 then return 0 end
    local rate = get("hc:xpgained", scope, "perHour")
    if type(rate) ~= "number" then return nil, false end          -- no pace yet: settling
    if rate <= 0 then return nil end
    return left / rate * 3600
  end })

HC:RegisterReading("hc:rested", { title = "Rested XP", tracker = "hc:xpph", scopes = { "now" },
  formatter = "number", order = 24, description = "Rested bonus experience left (double XP from kills).",
  compute = function()
    if not GetXPExhaustion then return nil end
    local r = GetXPExhaustion()
    if r == nil then return 0 end
    if not HC:Readable(r) or type(r) ~= "number" then return nil end
    return r
  end })

-- A value with a natural target (DESIGN 16.6, HC-33): made for the bar style. No counter: read when asked, and
-- redrawn on the XP events while it is on a board.
HC:RegisterReading("hc:xplevel", { title = "XP this level", tracker = "hc:xpph", scopes = { "now" },
  formatter = "number", order = 25, refresh = { "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP" },
  description = "Experience in this level; as a bar it fills toward the next level.",
  compute = function()
    local a = UnitXP("player")
    if not HC:Readable(a) or type(a) ~= "number" then return nil end
    return a
  end,
  target = function()
    local m = UnitXPMax("player")
    if not HC:Readable(m) or type(m) ~= "number" or m <= 0 then return nil end
    return m
  end })

-- (2026-11-24) the character's level: a Leveling board's companion to XP this level
HC:RegisterReading("hc:level", { title = "Level", tracker = "hc:xpph", scopes = { "now" }, formatter = "number",
  order = 24.5, refresh = { "PLAYER_LEVEL_UP" }, description = "Your character's level.",
  compute = function()
    local l = UnitLevel("player")
    if not HC:Readable(l) or type(l) ~= "number" then return nil end
    return l
  end })

-- (HC-96) over the board's timer and the session too: its Change is "+12g this session" (the level over a window is
-- the level now, as over today)
HC:RegisterReading("hc:owned", { title = "Gold owned", tracker = "hc:goldph", counter = OWNED,
  scopes = { "run", "session", "now", "today", "week", "month", "year", "lifetime" }, formatter = "money", order = 25,
  description = "The gold this character has (with history: its last value in that period). Show as Change: how much"
    .. " it went up or down over the period." })
