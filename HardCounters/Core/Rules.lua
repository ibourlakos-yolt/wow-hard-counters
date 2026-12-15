-- What combines with what (ontology §10, HC-95; DESIGN §19.5): every rule between a tile's axes, in one table.
--
-- The axes: what (reading + arg), over when (scope), whose (who), which number (calc), drawn as (display), room
-- (size); and two facts a display needs (target: the tile has one; secret: the value is the game's secret, CS-9).
-- A rule binds some axes and refuses a combination with a reason: a key (`why`) and the words a menu shows (`text`).
-- `state` is what HC:Reading answers when the rule refuses there ("calc", "scope", "unknown"; false: no value, no
-- state). Rules between axes live here (R0 to R8, R15); what a display can draw (R9 to R14) is the display's own
-- declaration, read from ns.displaySpecs (the board model hands its DISPLAYS over until HC-94 makes them registered
-- displays). The ids follow the review's list (ontology §10.1); R3 was lifted by HC-86. HC-96 (DESIGN §20) added
-- `change` (R1, R2, R7), the pace dial (R9, R10) and `toTarget` (R16). HC-91 (DESIGN §21) made the clock a kind: the
-- board's timer, the dungeon run and the session alike (R2, R5 to R7), and a reading's scopes kinds (R0).
--
-- Asked by HC:Reading (Readings.lua readInner), the tile menu (greyed, with the words) and the displays alike:
--   local ok, why, rule = ns.Fits({ reading = r, calc = "recent", scope = "today" }, "calc")
local ADDON, ns = ...

local ipairs = ipairs

local CLOCK = ns.CLOCK_SCOPES          -- windows with their own clock (HC-91): the board's timer, the dungeon run, the session

-- (HC-96) the time to a target at the recent pace is a recent rate too
local function rate(q) return q.calc == "recent" or q.calc == "trend" or q.calc == "toTargetRecent" end
local function spec(q) return ns.displaySpecs and ns.displaySpecs[q.display] end
--- The tile reads one member of a big or small dimension, or a set of them (not the whole counter).
local function part(q)
  local p = q.reading and q.reading.param
  if not p then return nil end
  if p.multi then return ns.ReadingSet(q.reading, q.arg) ~= nil and "set" or nil end
  return q.arg ~= nil and "member" or nil
end

--- need: the axes that must be given for the rule to apply (nil means "the default": this character, no member).
--- binds: every axis the rule is about (for ns.Fits(q, axis): only the rules about that axis).
ns.RULES = {
  { id = "R0", binds = { "reading", "scope" }, need = { "reading", "scope" }, why = "scope", state = "scope",
    text = "not for this reading", kind = "real",
    note = "A reading lists the scopes it can be read over (a stock's now, a best's clock). The list names kinds "
      .. "(HC-91): run or session admits every window with a clock, the board's timer, the run, the session, the "
      .. "fight and the pull (HC-101).",
    check = function(q) return q.reading.scopeSet[q.scope] == true end },
  { id = "R1", binds = { "reading", "calc" }, need = { "reading", "calc" }, why = "reading", state = "calc",
    text = "not for this reading", kind = "real",
    note = "A best, a min, max or average, a member value: total only. A stock's level: total and change (HC-96), "
      .. "no rate of a level. Change is a level's: a flow's total is already what changed.",
    check = function(q) return ns.CalcAllowed(q.reading, q.calc) end },
  { id = "R2", binds = { "calc", "scope" }, need = { "calc", "scope" }, why = "scope", state = "calc",
    text = function(_, why) return why == "period" and "needs a period" or "needs the timer, the run, the session or a fight" end,
    kind = "real",
    note = "Recent, trend and the time to a target at the recent pace decay on active seconds: only a window with "
      .. "its own clock keeps them (HC-91: the board's timer, the dungeon run, the session alike; HC-101: the fight and the "
      .. "pull too). A change and a "
      .. "time to target (HC-96) need a period with a beginning: not now.",
    check = function(q)
      if q.calc == "change" or q.calc == "toTarget" then
        if q.scope == "now" then return false, "period" end
        return true
      end
      return not rate(q) or CLOCK[q.scope] == true
    end },
  { id = "R4", binds = { "calc", "reading" }, need = { "calc", "reading" }, why = "zone", state = "calc",
    text = "not for a set of zones", kind = "real",
    note = "Lifted by HC-95 for one zone (its own active time) and for a set of members (a rate per member). A set "
      .. "of zones would need every zone's time weighed apart.",
    check = function(q)
      if not rate(q) then return true end
      local p = q.reading.param
      return not (p and p.dim == "zone" and part(q) == "set")
    end },
  { id = "R5", binds = { "reading", "scope" }, need = { "reading", "scope" }, why = "member", state = "unknown",
    text = "sums only for one kind here", kind = "debt",
    note = "Over our windows the counter total keeps a sum per member, no count, best or level (lifted when a tile asks).",
    check = function(q)
      if not (CLOCK[q.scope] and part(q)) then return true end
      local r = q.reading
      if r.compute or r.best then return true end
      local c = r.counter and ns.counters and ns.counters[r.counter]
      local m = r.measure or (c and c.kind == "stock" and "last" or "sum")
      return m == "sum"
    end },
  { id = "R6", binds = { "who", "scope" }, need = { "scope" }, why = "scope", state = "scope",
    text = "not for another character", kind = "real",
    note = "Another character's windows move only while it plays: a named character reads now, lifetime and the "
      .. "calendar (HC-84).",
    check = function(q) return q.who == nil or q.who == "account" or not CLOCK[q.scope] end },
  { id = "R7", binds = { "who", "reading", "scope", "calc" }, need = { "reading", "scope", "who" }, why = "level",
    state = false, kind = "real",
    text = function(q)
      local m = q.reading and q.reading.measure
      if m == "min" or m == "max" then return "no lowest or highest for the account" end
      if q.calc == "change" then return "no change for the account" end
      if q.calc == "toTarget" then return "no pace of a level for the account" end
      return "not for the account here"
    end,
    note = "Over the account's window a stock's level is whoever plays: its level, lowest, highest and change mean "
      .. "nothing there (HC-96 gave Gold owned the windows). Over a period storage adds the characters' levels but "
      .. "not their first ones: no change either, so no time to a target for a level.",
    check = function(q)
      if q.who ~= "account" then return true end
      local r = q.reading
      if (q.calc == "change" or q.calc == "toTarget") and ns.IsStockReading(r) then return false end
      if not CLOCK[q.scope] then return true end
      local c = r.counter and ns.counters and ns.counters[r.counter]
      return not (c and c.kind == "stock")
    end },
  { id = "R8", binds = { "reading", "scope" }, need = { "reading", "scope" }, why = "needs history", state = false,
    kind = "real", read = false,
    note = "A calendar scope reads storage: it needs the tracker's history, and a big or crossed list keeps no days "
      .. "(HC-87). HC:Reading learns it from storage itself, with the grain kept.",
    text = function(_, gap, finest) return gap == "coarser" and ns.KeptText(finest) or "needs history" end,
    check = function(q)
      local gap, finest = ns.ScopeGap(q.reading, q.scope, q.arg)
      if gap == nil then return true end
      return false, gap == "coarser" and "coarser" or "needs history", finest
    end },
  -- What a display draws: its own declaration (BoardModel.DISPLAYS until HC-94)
  { id = "R9", binds = { "display", "calc" }, need = { "display", "calc" }, why = "display", text = "not on this display",
    kind = "real", note = "Bar: total, per hour, recent; gauge: total, per hour, recent and trend (HC-96: a pace dial); "
      .. "odometer and mix: total; number: all of them.",
    check = function(q) local d = spec(q); return not d or d.calcs[q.calc] == true end },
  { id = "R10", binds = { "display", "target", "calc" }, need = { "display", "target" }, why = "target",
    text = "needs a target", kind = "real",
    note = "A bar or a gauge fills toward a target: the tile's own or the reading's. Not a gauge of trend (HC-96): a "
      .. "pace dial is centred on on pace.",
    check = function(q)
      local d = spec(q)
      if not (d and d.needsTarget) or q.target == true then return true end
      return d.targetFree ~= nil and q.calc ~= nil and d.targetFree[q.calc] == true
    end },
  { id = "R11", binds = { "display", "size" }, need = { "display", "size" }, why = "size", text = "not in this size",
    kind = "debt", note = "Every size draws a number; the other displays draw on a full line only (HC-94's sizes).",
    check = function(q)
      local d = spec(q)
      if not d then return true end
      for _, s in ipairs(d.sizes) do if s == q.size then return true end end
      return false
    end },
  { id = "R12", binds = { "display", "reading" }, need = { "display", "reading" }, why = "display",
    text = "not for this reading", kind = "real", note = "An odometer counts (counts, distances); a mix needs a small "
      .. "list of kinds.",
    check = function(q) local d = spec(q); return not (d and d.fits) or d.fits(q.reading) and true or false end },
  { id = "R13", binds = { "display", "reading" }, need = { "display", "reading" }, why = "display",
    text = "a word, drawn as a number only", kind = "real", note = "A member value (HC-89) is a word: nothing fills.",
    check = function(q)
      local d = spec(q)
      local kind = q.reading.value == "member" and "member" or "number"
      return not d or (d.values or { number = true })[kind] == true
    end },
  { id = "R14", binds = { "display", "secret" }, need = { "display", "secret" }, why = "secret", text = "hidden in combat",
    kind = "real", note = "The game's secret value only passes straight to a widget: a plain number of this "
      .. "character's value now (HC-94's secretSafe may let a bar take it).",
    check = function(q)
      if not q.secret then return true end
      local d = spec(q)
      return d ~= nil and d.secretSafe == true and q.scope == "now" and q.who ~= "account"
    end },
  { id = "R15", binds = { "board" }, why = "board", text = "on one board at most", kind = "real",
    note = "A tile follows its board's timer: on two boards it would have two. Kept by BoardModel.Place." },
  -- (HC-96) the time to a target needs a target: the tile's own, or the reading's natural one
  { id = "R16", binds = { "calc", "target", "reading", "who" }, need = { "calc", "reading" }, why = "target",
    state = false, text = "needs a target", kind = "real",
    note = "Time to target counts down to the tile's own target, else the reading's natural one (XP gained: the next "
      .. "level, through `toward`). The account has no natural target: whose level would it be?",
    check = function(q)
      if not ns.TO_TARGET[q.calc] or q.target == true then return true end
      return ns.NaturalTarget(q.reading, q.arg, q.who) ~= nil
    end },
}

local byAxis = {}
for _, rule in ipairs(ns.RULES) do
  for _, a in ipairs(rule.binds) do
    byAxis[a] = byAxis[a] or {}
    byAxis[a][#byAxis[a] + 1] = rule
  end
end

local function applies(rule, q)
  if not rule.check then return false end
  for _, a in ipairs(rule.need) do if q[a] == nil then return false end end
  return true
end

--- Does the combination in q hold? q = { reading (the reading table), arg, scope, who, calc, display, size,
--- target (bool), secret (bool) }; give only the axes in question. axis: only the rules about that axis (a menu of
--- calcs asks "calc"); nil: every rule. forRead: skip the rules HC:Reading learns from storage (R8).
--- Returns true, or false, why (a key), the rule, and the rule's extra (R8: the grain kept).
function ns.Fits(q, axis, forRead)
  local list = axis and byAxis[axis] or ns.RULES
  if not list then return true end
  for i = 1, #list do
    local rule = list[i]
    if applies(rule, q) and not (forRead and rule.read == false) then
      local ok, why, extra = rule.check(q)
      if not ok then return false, why or rule.why, rule, extra end
    end
  end
  return true
end

--- The words for a refusal ns.Fits gave: the rule's text (R8's says what is kept).
function ns.RuleText(rule, q, why, extra)
  if not rule then return nil end
  if type(rule.text) == "function" then return rule.text(q, why, extra) end
  return rule.text
end

--- A rule by id (tests, the Explorer later).
function ns.Rule(id)
  for _, rule in ipairs(ns.RULES) do if rule.id == id then return rule end end
  return nil
end
