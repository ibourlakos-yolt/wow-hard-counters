-- Recaps (0.6, DESIGN §24.3): the report side of the timeline. A recap is what one span has to say for itself: how
-- long, the headline number, what else moved, what happened inside (fights, bosses, deaths, levels, quests), how it
-- went over time (the pace strip), and how it compares with the earlier spans of its kind in the same place.
--
-- It is built from a record (Core/Bookmarks.lua: ns.SpanRecord of any span, or a bookmark) and nothing else, so the
-- same recap comes out for a session, a dungeon run, a boss fight, a lap between two of your lines, a span you picked
-- by hand, or a bookmark kept a year ago. Runs had one report, written when the run was stopped; a recap is asked
-- for, of anything, after the fact.
--
-- Where it shows: the Timeline tab's detail pane (UI/Timeline.lua), Copy as text, /hc recap [kind] in chat, the line
-- a dungeon's bookmark is announced with, and HC:Recap for packs. A pack adds a section of its own with
-- HC:RegisterRecapSection (Farmer's loot summary is the kind of thing meant).
-- luacheck: no max line length (tips: one sentence, one string)
local ADDON, ns = ...

local HC, L, U, Wd = ns.HC, ns.L, ns.U, ns.Widgets
local format, date, floor = string.format, ns.wow.date, math.floor
local DOT = " \194\183 "

local R = {}
ns.Recap = R

local function Mk() return ns.Marks end
local function Sp() return ns.Spans end

---------------------------------------------------------------------------
-- Names
---------------------------------------------------------------------------

local function zoneName(key)
  if key == nil then return nil end
  return HC:ZoneName(key) or tostring(key)
end

local function questName(id)
  if type(id) ~= "number" then return nil end
  local Q = rawget(_G, "C_QuestLog")
  local ok, name = pcall(function()
    if Q and Q.GetTitleForQuestID then return Q.GetTitleForQuestID(id) end
    if Q and Q.GetQuestInfo then return Q.GetQuestInfo(id) end
  end)
  return ok and type(name) == "string" and name ~= "" and name or ("#" .. id)
end

--- A derived span in words: "The Deadmines", "Level 34", "Boss killed", "pull 3", "Session".
function R.SpanName(sp)
  local def = Sp().KINDS[sp.kind]
  local x = type(sp.info) == "table" and sp.info or {}
  local k = sp.kind
  if k == "run" then return zoneName(x.z) or L["Dungeon run"] end
  if k == "boss" then
    if x.r == "kill" then return L["Boss killed"] elseif x.r == "wipe" then return L["Boss fight lost"] end
    return L["Boss fight"]
  end
  if k == "level" then return x.l and format(L["Level %d"], x.l) or L["Level"] end
  if k == "day" then return date("%a %Y-%m-%d", sp.start or 0) end
  if k == "lap" then return (x.n and x.n ~= "") and x.n or L["Lap"] end
  if k == "quest" then return questName(x.q) or L["Quest"] end
  if k == "group" then return x.s and format(L["Group of %d"], x.s) or L["Group"] end
  if k == "session" then
    return (x.n or 1) > 1 and format(L["Session (%d logins)"], x.n) or L["Session"]
  end
  return def and L[def.title] or tostring(k)
end

--- "14:02 - 15:20" today, with the date before.
function R.When(start, stop)
  local now = ns.wow.now()
  start = start or 0
  local a = date("%Y-%m-%d", start) == date("%Y-%m-%d", now) and date("%H:%M", start) or date("%Y-%m-%d %H:%M", start)
  if not stop then return a .. " - " .. L["now"] end
  local sameDay = date("%Y-%m-%d", start) == date("%Y-%m-%d", stop)
  return a .. " - " .. date(sameDay and "%H:%M" or "%Y-%m-%d %H:%M", stop)
end

---------------------------------------------------------------------------
-- Records of derived spans (cached: a closed span's sum never changes; folding keeps it, only the oldest lines
-- leaving can take it away)
---------------------------------------------------------------------------

local recCache = { n = 0, by = {} }
local CACHE_MAX = 400

local function cacheFor(C)
  local first = C.list[1] and C.list[1].i or 0
  if recCache.C ~= C or recCache.first ~= first or recCache.n > CACHE_MAX then
    recCache = { C = C, first = first, n = 0, by = {} }
  end
  return recCache
end

--- The record of a derived span (ns.SpanRecord, not kept): summed once while it is closed, fresh while it is open.
function R.ForSpan(sp)
  if type(sp) ~= "table" or not sp.from then return nil end
  local M = Mk()
  local C = M.Timeline()
  if not C then return nil end
  local key = tostring(sp.kind) .. ":" .. sp.from .. ":" .. tostring(sp.to)
  local cache = cacheFor(C)
  local rec = sp.to and cache.by[key] or nil
  if not rec then
    local s = M.Span(sp.from, sp.to)
    if not s then return nil end
    rec = ns.SpanRecord(s, nil, sp.kind)
    if not rec then return nil end
    rec.id = key
    rec.derived, rec.kind, rec.label = sp, sp.kind, R.SpanName(sp)
    rec.lines = s.lines
    if sp.to then cache.by[key] = rec; cache.n = cache.n + 1 end
  end
  return rec
end

---------------------------------------------------------------------------
-- The parts
---------------------------------------------------------------------------

--- The headline reading (the player's choice, Options) and its value for a record: r, v, text.
function R.Headline(rec)
  local hid = Wd.HeadlineId()
  local r = hid and ns.readings[hid]
  if not r then return nil end
  local v, text = Wd.RecordReading(r, rec)
  return r, v, text
end

--- Every reading the record gave a number: { { id, title, v, text, perHour = text or nil } }, registry order.
function R.Numbers(rec, max)
  local out = {}
  for _, id in ipairs(ns.readingOrder or {}) do
    local r = ns.readings[id]
    local v, text = Wd.RecordReading(r, rec)
    if type(v) == "number" and v ~= 0 then
      local ph
      if r.per == nil and ns.CalcAllowed and ns.CalcAllowed(r, "perHour") and (rec.activeSeconds or 0) >= 60 then
        local pv, pt = Wd.RecordReading(r, rec, "perHour")
        if type(pv) == "number" and pt then ph = pt end
      end
      out[#out + 1] = { id = id, title = r.title, v = v, text = text, perHour = ph }
      if max and #out >= max then break end
    end
  end
  return out
end

local MOMENTS = {
  { "kills", "%d boss killed", "%d bosses killed" },
  { "wipes", "%d boss fight lost", "%d boss fights lost" },
  { "deaths", "%d death", "%d deaths" },
  { "levels", "%d level up", "%d level ups" },
  { "questsDone", "%d quest done", "%d quests done" },
  { "fights", "%d fight", "%d fights" },
}

--- What happened inside, from the record's census: rows { { key, n, text } } (only what happened), in the order above.
function R.Moments(rec)
  local out = {}
  local c = rec and rec.census
  if type(c) ~= "table" then return out end
  for _, m in ipairs(MOMENTS) do
    local n = c[m[1]]
    if type(n) == "number" and n > 0 then
      out[#out + 1] = { key = m[1], n = n, text = format(L[n == 1 and m[2] or m[3]], n) }
    end
  end
  return out
end

function R.MomentsText(rec)
  local parts = {}
  for _, m in ipairs(R.Moments(rec)) do parts[#parts + 1] = m.text end
  return #parts > 0 and table.concat(parts, DOT) or nil
end

--- The pace strip of a record: how one flow went over the span, point by point. The headline reading's counter when
--- the record kept its series (less its `minus`: net gold), else the flow that moved most. Returns { title, values,
--- max, n, step, perHour } (values per hour of active play when perHour), or nil.
function R.Pace(rec)
  local p = rec and rec.pace
  if type(p) ~= "table" or type(p.by) ~= "table" then return nil end
  local r = R.Headline(rec)
  local cid, minus, title
  if r and r.counter and p.by[r.counter] then
    cid, minus, title = r.counter, r.minus and p.by[r.minus] and r.minus or nil, r.title
  else
    local best = -1
    for _, id in ipairs(ns.counterOrder) do
      local v = p.by[id]
      if v then
        local sum = 0
        for i = 1, #v do sum = sum + math.abs(v[i]) end
        if sum > best then best, cid = sum, id end
      end
    end
    local c = cid and ns.counters[cid]
    title = c and c.title or cid
  end
  if not cid then return nil end
  local src, sub, act = p.by[cid], minus and p.by[minus] or nil, p.active or {}
  -- per hour of active play when the points carry enough of it; else the sums as they are
  local perHour = true
  local values, top = {}, 0
  for i = 1, p.n or #src do
    local v = (src[i] or 0) - (sub and sub[i] or 0)
    local a = act[i] or 0
    if a < 1 then v = 0 else v = v / a * 3600 end
    values[i] = v
    if v > top then top = v end
  end
  if top <= 0 then
    perHour, top = false, 0
    for i = 1, p.n or #src do
      values[i] = math.max(0, (src[i] or 0) - (sub and sub[i] or 0))
      if values[i] > top then top = values[i] end
    end
  end
  if top <= 0 then return nil end
  return { title = title, counter = cid, values = values, max = top, n = p.n or #src, step = p.step, perHour = perHour }
end

--- What pairs a span with its peers: the same dungeon, the same boss; any other kind compares with its own kind.
local function peerKey(kind, sp)
  local x = type(sp.info) == "table" and sp.info or {}
  if kind == "run" then return x.z end
  if kind == "boss" then return x.id end
  if kind == "quest" or kind == "group" then return nil end
  return kind
end

local PEER_WORD = { session = "sessions", run = "runs here", boss = "tries at this boss", fight = "fights",
  level = "levels", day = "days", lap = "laps" }

--- How a record compares with the earlier ones of its kind and place: the headline reading against their average.
--- Peers are the closed spans of the same kind still on the timeline, then older bookmarks of the same From and
--- place. Returns { title, n, avg, avgText, pct, pctText, text, words } or nil (fewer than two peers, no headline).
function R.Compare(rec)
  local r, v = R.Headline(rec)
  if not (r and type(v) == "number") then return nil end
  local M, S = Mk(), Sp()
  local max = M.Param("comparePeers")
  local kind = rec.kind or (rec.src == "instance" and "run") or rec.src
  local sum, n, seen = 0, 0, {}
  local function take(p)
    if n >= max or not p or p == rec then return end
    if (p.activeSeconds or 0) < (ns.RATE_SETTLE or 60) then return end
    local key = p.span and (tostring(p.span.from) .. ":" .. tostring(p.span.to))
    if key and seen[key] then return end
    if key then seen[key] = true end
    local pv = Wd.RecordReading(r, p)
    if type(pv) == "number" then sum = sum + pv; n = n + 1 end
  end
  if rec.span then seen[tostring(rec.span.from) .. ":" .. tostring(rec.span.to)] = true end
  local sp = rec.derived
  if sp and S.KINDS[kind] then
    local want = peerKey(kind, sp)
    if want ~= nil then
      for _, o in ipairs(S.All(kind)) do
        if n >= max then break end
        if not o.open and (o.start or 0) < (sp.start or 0) and peerKey(kind, o) == want then take(R.ForSpan(o)) end
      end
    end
  end
  -- bookmarks: the same From in the same place, older than this one
  if rec.mainZone ~= nil and (rec.src == "instance" or kind == "run" or rec.src == "board") then
    local src = (kind == "run") and "instance" or rec.src
    for _, b in ipairs(ns.BookmarkRows and ns.BookmarkRows() or {}) do
      if n >= max then break end
      if b.src == src and b.mainZone == rec.mainZone and b.char == rec.char and (b.start or 0) < (rec.start or 0)
          and (src ~= "board" or b.board == rec.board) then
        take(b)
      end
    end
  end
  if n < 2 then return nil end
  local avg = sum / n
  if avg == 0 then return nil end
  local pct = (v - avg) / math.abs(avg) * 100
  local BM = ns.BoardModel
  local pctText = BM and BM.PctText and BM.PctText(pct) or format("%+d%%", floor(pct + 0.5))
  local words = format(L["your last %d " .. (PEER_WORD[kind] or "like it")], n)
  local avgText = ns.FormatReading(r, avg, ns.DefaultCalc(r))
  return { title = r.title, n = n, avg = avg, avgText = avgText, pct = pct, pctText = pctText, words = words,
    text = format(L["%s against %s (average %s)"], pctText, words, avgText) }
end

---------------------------------------------------------------------------
-- Pack sections
---------------------------------------------------------------------------

R.SECTIONS, R.SECTION_ORDER = {}, {}

--- A pack's own section of every recap: id is namespaced ("hcfarm:loot"); def = { title, rows = function(record) ->
--- { { label, value } } or nil }. record is a copy of the span's record (Core/Bookmarks.lua's shape).
function HC:RegisterRecapSection(id, def)
  if type(id) ~= "string" or not id:match("^[%w_]+:[%w_.%-]+$") then
    return false, "a recap section id must be namespaced, e.g. \"mypack:loot\""
  end
  if type(def) ~= "table" or type(def.title) ~= "string" or type(def.rows) ~= "function" then
    return false, "def.title and def.rows(record) are required"
  end
  if not R.SECTIONS[id] then R.SECTION_ORDER[#R.SECTION_ORDER + 1] = id end
  R.SECTIONS[id] = { title = def.title, rows = def.rows }
  return true
end

--- The packs' sections for a record: { { id, title, rows = { { label, value } } } } (a section that errors or says
--- nothing is left out; the error is logged once per section).
local failed = {}
function R.PackSections(rec)
  local out = {}
  if #R.SECTION_ORDER == 0 then return out end
  local copy = U.deepcopy(rec)
  copy.derived = nil
  for _, id in ipairs(R.SECTION_ORDER) do
    local s = R.SECTIONS[id]
    local ok, rows = pcall(s.rows, copy)
    if not ok then
      if not failed[id] then failed[id] = true; ns.Log("warn", "Recap", "section %s: %s", id, tostring(rows)) end
    elseif type(rows) == "table" and #rows > 0 then
      local clean = {}
      for _, row in ipairs(rows) do
        if type(row) == "table" and row.label ~= nil then
          clean[#clean + 1] = { label = tostring(row.label), value = row.value ~= nil and tostring(row.value) or "" }
        end
      end
      if #clean > 0 then out[#out + 1] = { id = id, title = s.title, rows = clean } end
    end
  end
  return out
end

---------------------------------------------------------------------------
-- The whole recap
---------------------------------------------------------------------------

--- A record's recap as a table: { title, when, start, stop, active, elapsed, zone, headline = { id, title, v, text },
--- numbers, moments, pace, compare, sections, lines = the short form, a few lines of text }.
function R.Build(rec)
  if type(rec) ~= "table" then return nil end
  local stop = rec.stop
  if rec.derived and rec.derived.open then stop = nil end       -- still going: "14:02 - now"
  local out = {
    title = rec.label or (rec.id and type(rec.id) == "number" and format(L["Bookmark #%d"], rec.id)) or L["Span"],
    kind = rec.kind or rec.src, start = rec.start, stop = rec.stop,
    when = R.When(rec.start, stop),
    active = rec.activeSeconds or 0, elapsed = rec.elapsed or 0, zone = rec.mainZone,
  }
  local r, v, text = R.Headline(rec)
  if r and type(v) == "number" then out.headline = { id = r.id, title = r.title, v = v, text = text } end
  out.numbers = R.Numbers(rec)
  out.moments = R.Moments(rec)
  out.pace = R.Pace(rec)
  out.compare = R.Compare(rec)
  out.sections = R.PackSections(rec)
  -- the short form
  local lines = {}
  local head = format("%s  %s", out.title, out.when)
  local place = out.zone ~= nil and zoneName(out.zone) or nil
  if place and place ~= out.title then head = head .. DOT .. place end
  lines[1] = head .. DOT .. format(L["active %s"], U.duration(out.active))
  local parts = {}
  for i = 1, math.min(#out.numbers, 4) do
    local nb = out.numbers[i]
    parts[#parts + 1] = nb.title .. " " .. nb.text .. (nb.perHour and (" (" .. nb.perHour .. ")") or "")
  end
  if #parts > 0 then lines[#lines + 1] = table.concat(parts, DOT) end
  local mt = R.MomentsText(rec)
  if mt then lines[#lines + 1] = mt end
  if out.compare then lines[#lines + 1] = out.compare.title .. " " .. out.compare.text end
  for _, s in ipairs(out.sections) do
    local sp = {}
    for i = 1, math.min(#s.rows, 3) do sp[#sp + 1] = s.rows[i].label .. " " .. s.rows[i].value end
    lines[#lines + 1] = s.title .. ": " .. table.concat(sp, DOT)
  end
  out.lines = lines
  return out
end

--- One line: "42m active · Gold per hour 12g 40s · 31 fights · 1 boss killed".
function R.OneLine(rec)
  local parts = { format(L["%s active"], U.duration(rec.activeSeconds or 0)) }
  local r, v, text = R.Headline(rec)
  if r and type(v) == "number" and v ~= 0 then parts[#parts + 1] = r.title .. " " .. text end
  local mt = R.MomentsText(rec)
  if mt then parts[#parts + 1] = mt end
  local cmp = R.Compare(rec)
  if cmp then parts[#parts + 1] = cmp.text end
  return table.concat(parts, DOT)
end

---------------------------------------------------------------------------
-- Public API (docs/API.md §5.4) and /hc recap
---------------------------------------------------------------------------

--- A recap: HC:Recap("session") (the newest span of a derived kind: HC:SpanKinds), HC:Recap(fromLineId, toLineId or
--- "now"), or HC:Recap({ bookmark = id }). Returns the table of ns.Recap.Build (plain data, yours to keep), or nil
--- and why.
function HC:Recap(from, to)
  local rec
  if type(from) == "table" and from.bookmark then
    rec = HC:GetBookmark(from.bookmark)
    if not rec then return nil, "no such bookmark" end
  elseif type(from) == "string" then
    if not Sp().KINDS[from] then return nil, "no such kind of span" end
    local sp = Sp().Latest(from)
    if not sp then return nil, "none yet" end
    rec = R.ForSpan(sp)
  elseif type(from) == "number" then
    local s, why = HC:Span(from, to)
    if not s then return nil, why end
    rec = ns.SpanRecord(s, nil, "span")
  else
    error("HardCounters: Recap(kind | fromLineId[, toLineId] | { bookmark = id })", 2)
  end
  if not rec then return nil, "not ready" end
  local ok, out = pcall(R.Build, rec)
  if not ok then Mk().NoteError("Recap", out); return nil, "error" end
  out.kind = out.kind or (type(from) == "string" and from or nil)
  return out
end

--- /hc recap [kind]: the newest span of that kind in a few chat lines (the session when none is named).
function ns.ChatRecap(word)
  word = (word or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local alias = { [""] = "session", dungeon = "run", runs = "run", today = "day", lvl = "level", laps = "lap",
    sessions = "session", fights = "fight", bosses = "boss" }
  local kind = alias[word] or word
  local S = Sp()
  if not S.KINDS[kind] then
    local names = {}
    for _, id in ipairs(S.ORDER) do if not S.KINDS[id].pack then names[#names + 1] = id end end
    ns.Print(L["recap: one of %s"], table.concat(names, ", "))
    return nil
  end
  local out, why = HC:Recap(kind)
  if not out then
    ns.Print(L["no %s on your timeline yet%s"], L[S.KINDS[kind].title]:lower(), why and why ~= "none yet" and (" (" .. tostring(why) .. ")") or "")
    return nil
  end
  for i, line in ipairs(out.lines) do
    ns.Print(i == 1 and ("|cffffd100" .. line .. "|r") or ("  " .. line))
  end
  return out
end

ns.AddSlash("recap", function(rest) ns.ChatRecap(rest) end,
  L["what your newest session, dungeon run, fight, level or lap came to: recap [session | run | boss | fight | level | day | lap]"])
