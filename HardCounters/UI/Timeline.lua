-- The Timeline tab (HC-101 P3/P4, 2026-12-16; the Runs tab before, the Stints tab in 0.4): your lines and the
-- bookmarks you kept, on the shared browser (UI/Browser.lua). The engine is Core/Marks.lua (lines, spans) and
-- Core/Bookmarks.lua (bookmarks).
--   - At the top: From and To, two pickers over the lines still kept (newest first, then by day). The groups they
--     offer are the setting lineGroups (Options, History, and the pickers' own Lines shown menu: decision M4 C), with
--     "Every line, this pick only" for a one-off look. Picking From shows the span (to To, or to now) as the list's
--     first row, with its numbers and the notes it crosses; Keep... makes it a bookmark. Mark in timeline puts a line of
--     yours at now (also /hc line [name]; /hc bookmark keeps from your last one to now).
--   - (0.6, DESIGN §24) On the left: Bookmarks, then the kinds of span read from the lines (Core/Spans.lua: sessions,
--     dungeon runs, boss fights, fights, levels, days, laps, quests, groups), each row summed on demand and cached
--     (UI/Recap.lua). A row's detail is its recap: the headline against your usual, what happened inside, the pace
--     strip, then the numbers. Keep... makes one a bookmark; Pick it moves its lines into From and To.
--   - The list: every bookmark, newest first, with the fields of 0.5 over it (Who, Where, When, Length, From,
--     Counted). Detail at the bottom: its numbers, counts and their top breakdowns, what dropped, the best single
--     values, the notes it crossed (a build changed, trackers turned off), and the splits of a run kept before 0.6.
-- /hc timeline opens it (/hc runs and /hc stints still do, unlisted).
-- (2026-12-18, Sword Coast step 10, on the user's word after the first look: "feel free to re-imagine the timeline
-- panel look and feel and navigation and filtering approach UX-wise", and "we use the word bookmark and the phrase
-- 'draw a line'; if they are doing the same thing align them; otherwise we have to be clear about their
-- difference".) On leather, with the kit, and four things changed in how it is used:
--   - The six fields in two rows are one Filters menu beside the search; a field that narrows the list shows as a
--     ticked chip under it, and unticking the chip drops it. Lines shown (which kinds of line the tab offers) is in
--     the same menu.
--   - The top right is two captioned groups: KEEP A SPAN (From, To, Keep...; To and Keep... are faint until there
--     is a From) and MARK A MOMENT (Mark in timeline; Draw a line until 0.7.4). Their tooltips say the difference in one sentence each: a line is
--     a moment and keeps nothing; a bookmark is the stretch between two lines, kept.
--   - Lines, a kind on the left, lists the lines themselves (they were only ever seen inside the two pickers'
--     menus): select one, then From here or To here.
--   - Read from your lines lists every span of every kind, newest first (it said "pick a kind on the left").
local ADDON, ns = ...

local HC, L, U, Wd, Win, K = ns.HC, ns.L, ns.U, ns.Widgets, ns.Windows, ns.Kit
local format, date = string.format, ns.wow.date
local ID = "timeline"
local DOT = " \194\183 "                    -- a middle dot (Latin-1: the game's default fonts have it)
local GROUND = "leather"
local GREY = K and K.Code("faint", GROUND) or "|cff808080"
local PICK = K and K.Code("caution", GROUND) or "|cff66ccff"   -- the picked span's row, a span still going: not kept
local LINES_MAX = 400                        -- lines the Lines list shows at most (newest first)
local TOP_LOOT = 15                          -- members of a live tally in the detail (the copied text has them all)
local TOP_BY = 3                             -- members of a breakdown in the detail
local RECENT = 15                            -- lines a picker lists by themselves; older ones go under their day
local DAY_MAX = 40                           -- lines one day's submenu lists

local content, browser
-- names looked up once: a refresh names every row's place. Zones are forgotten at each refresh (an instance's name
-- is learned when you first enter it); an item is kept once the client knows it.
local zoneNames, itemNames = {}, {}

---------------------------------------------------------------------------
-- Names and numbers
---------------------------------------------------------------------------

local function itemName(id)
  if type(id) ~= "number" then return tostring(id) end
  if itemNames[id] then return itemNames[id] end
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name = getInfo and getInfo(id)
  if not name then
    -- not cached by the client yet: asked for, and named on a later look (never kept as "item 1234")
    if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
    return "item " .. id
  end
  itemNames[id] = name
  return name
end

local function zoneName(key)
  if key == nil then return "" end
  local n = zoneNames[key]
  if not n then n = HC:ZoneName(key) or tostring(key); zoneNames[key] = n end
  return n
end

--- A member of a counter's dimension in words: items and zones by name, the overflow buckets in brackets.
local function memberName(dim, key)
  if key == "other" then return L["(other)"] end
  if key == "none" then return L["(none)"] end
  if dim == "item" then return itemName(key) end
  if dim == "zone" and type(key) == "number" then return zoneName(key) end
  return tostring(key)
end

local function fmtValue(counterId, v)
  local c = ns.counters[counterId]
  return ns.FormatValue(c and c.formatter, v)
end

local function counterTitle(cid)
  local c = ns.counters[cid]
  return c and c.title or tostring(cid)
end

--- A map's keys sorted by value, biggest first (ties by key, so the order never jumps between refreshes).
local function topKeys(m)
  local keys = {}
  for k in pairs(m) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    if m[a] ~= m[b] then return m[a] > m[b] end
    return tostring(a) < tostring(b)
  end)
  return keys
end

--- The live tallies' counters in the registry's order (pairs() would shuffle them between refreshes), then those of
--- packs not loaded now, by id.
local function liveIds(rec)
  local out, seen, rest = {}, {}, {}
  if type(rec.live) ~= "table" then return out end
  for _, cid in ipairs(ns.counterOrder) do
    if rec.live[cid] then out[#out + 1] = cid; seen[cid] = true end
  end
  for cid in pairs(rec.live) do if not seen[cid] then rest[#rest + 1] = tostring(cid) end end
  table.sort(rest)
  for _, cid in ipairs(rest) do out[#out + 1] = cid end
  return out
end

local function recName(rec)
  if rec.pick then return L["Your pick (not kept yet)"] end
  if rec.derived then return rec.label or "" end
  return rec.label or format(L["Bookmark #%d"], rec.id or 0)
end

local function whenText(rec) return date("%Y-%m-%d %H:%M", rec.start or 0) end

--- "2026-11-26 14:02 - 15:20" (the end's date only when it is another day).
local function rangeText(rec)
  local stop = rec.stop or rec.start or 0
  local sameDay = date("%Y-%m-%d", rec.start or 0) == date("%Y-%m-%d", stop)
  return whenText(rec) .. " - " .. date(sameDay and "%H:%M" or "%Y-%m-%d %H:%M", stop)
end

local function headline()
  local hid = Wd.HeadlineId()
  return hid and ns.readings[hid]
end

--- The member dimension a bookmark's item list is of (saved with it since 0.6; a run's before: the counter's).
local function liveMember(cid, Lv)
  if Lv and Lv.dim then return Lv.dim end
  local c = ns.counters[cid]
  return ns.BookmarkItemDim and ns.BookmarkItemDim(c) or nil
end

--- A best single value's thing in words ("Linen Cloth"), or nil: its item, else its member when that is an item.
local function bestWhat(cid, best, Lv)
  local what = best.item or (liveMember(cid, Lv) == "item" and type(best.member) == "number" and best.member) or nil
  return what and itemName(what) or nil
end

---------------------------------------------------------------------------
-- Lines in words
---------------------------------------------------------------------------

local function questName(id)
  if type(id) ~= "number" then return nil end
  local Q = C_QuestLog
  local ok, name = pcall(function()
    if Q and Q.GetTitleForQuestID then return Q.GetTitleForQuestID(id) end
    if Q and Q.GetQuestInfo then return Q.GetQuestInfo(id) end
  end)
  return ok and type(name) == "string" and name ~= "" and name or nil
end

local function trackerTitle(id)
  local tr = id and HC:GetTracker(id)
  return tr and tr.title or tostring(id)
end

local function boardName(id)
  local BM = ns.BoardModel
  local b = BM and BM.Get and BM.Get(id)
  return b and b.name or L["a board"]
end

local BOARD_ACTION = { start = "started", pause = "paused", stop = "stopped", reset = "reset", resume = "resumed" }

--- What a line says, in words ("Entered The Deadmines", "Level 34", "Your line: pull 3"). m: a saved line
--- ({ i, t, k, x, c }) or an HC:Marks entry ({ id, t, kind, info, zone }).
local function lineWords(m)
  local k = m.k or m.kind
  local x = m.x
  if x == nil then x = m.info end
  local tx = type(x) == "table" and x or {}
  if k == "login" then return L["Logged in"] end
  if k == "logout" then return L["Logged out"] end
  if k == "enter" then return format(L["Entered %s"], zoneName(tx.z)) end
  if k == "leave" then return format(L["Left %s"], zoneName(tx.z)) end
  if k == "level" then return type(x) == "number" and format(L["Level %d"], x) or L["Level up"] end
  if k == "death" then return L["Died"] end
  if k == "line" then
    if tx.keep then return L["End of a bookmark"] end
    return tx.n and format(L["Your line: %s"], tx.n) or L["Your line"]
  end
  if k == "boss" then return L["Boss fight"] end
  if k == "bossend" then
    return tx.r == "kill" and L["Boss killed"] or (tx.r == "wipe" and L["Boss fight lost"] or L["Boss fight over"])
  end
  if k == "fight" then return L["Fight"] end
  if k == "fightend" then return L["Fight over"] end
  if k == "group" then
    if (tx.s or 1) <= 1 then return L["Left the group"] end
    return format(L["Group of %d"], tx.s or 0)
  end
  if k == "quest" or k == "questdone" or k == "questdrop" then
    local name = questName(x) or (type(x) == "number" and ("#" .. x)) or ""
    local word = k == "quest" and L["Quest taken: %s"] or (k == "questdone" and L["Quest done: %s"] or L["Quest dropped: %s"])
    return format(word, name)
  end
  if k == "board" then
    return format(L["%s %s"], boardName(tx.b), L[BOARD_ACTION[tx.a] or tostring(tx.a)])
  end
  if k == "day" then return L["A new day"] end
  if k == "week" then return L["The weekly reset"] end
  if k == "build" then return format(L["%s updated: %s to %s"], tostring(tx.a), tostring(tx.f or "?"), tostring(tx.v or "?")) end
  if k == "pack" then return format(tx.on and L["%s turned on"] or L["%s turned off"], tostring(tx.a)) end
  if k == "tracker" then
    if tx.n then return format(L["%d trackers turned on or off"], tx.n) end
    return format(tx.on and L["Tracker on: %s"] or L["Tracker off: %s"], trackerTitle(tx.id))
  end
  if k == "counters" then return L["Counting changed (counters added or removed)"] end
  if k == "tick" then return L["Snapshot"] end
  -- (0.6) a pack's own kind (HC:RegisterLineKind): its words, else its title
  local def = ns.Marks and ns.Marks.KIND_DEFS[k]
  if def then
    if def.words then
      local ok, w = pcall(def.words, x)
      if ok and type(w) == "string" and w ~= "" then return w end
    end
    return L[def.title]
  end
  return tostring(k)
end
ns.LineWords = lineWords

--- "14:02" today, "Mon 14:02" this week, "12-03 14:02" before.
local function lineWhen(t)
  local now = ns.wow.now()
  if date("%Y-%m-%d", t) == date("%Y-%m-%d", now) then return date("%H:%M", t) end
  if now - t < 6 * 86400 then return date("%a %H:%M", t) end
  return date("%m-%d %H:%M", t)
end
ns.LineWhen = lineWhen

local function lineText(m) return lineWhen(m.t or 0) .. "  " .. lineWords(m) end

---------------------------------------------------------------------------
-- The pick: From and To over the lines still kept
---------------------------------------------------------------------------

local P = { from = nil, to = nil, all = false }    -- line ids (to nil: now); all: every group, for this pick only
ns.TimelinePick = P                                 -- (tests)
local refresh

local function Mk() return ns.Marks end

local function offered(kind)
  if P.all then return true end
  local M = Mk()
  return M.GroupOn(M.GROUP_OF[kind] or "places")
end

local function lineById(id)
  if not id then return nil end
  local list = Mk().List()
  for k = #list, 1, -1 do
    local m = list[k]
    if m.i == id then return m end
    if m.i < id then return nil end
  end
  return nil
end

local function dayWord(t)
  local now = ns.wow.now()
  local d = date("%Y-%m-%d", t)
  if d == date("%Y-%m-%d", now) then return L["Today"] end
  if d == date("%Y-%m-%d", now - 86400) then return L["Yesterday"] end
  return date("%a %Y-%m-%d", t)
end

--- The lines a picker offers, as menu items: the newest RECENT by themselves, the rest under their day. after: only
--- lines after this id (To). Returns the items and how many lines were offered.
local function lineItems(pickFn, checkedId, after)
  local list = Mk().List()
  local items, days, order, n = {}, {}, {}, 0
  for k = #list, 1, -1 do
    local m = list[k]
    if after and m.i <= after then break end
    if offered(m.k) then
      n = n + 1
      local id = m.i
      local it = { text = lineText(m), checked = id == checkedId, func = function() pickFn(id) end }
      if n <= RECENT then items[#items + 1] = it else
        local d = date("%Y-%m-%d", m.t or 0)
        local day = days[d]
        if not day then day = { n = 0, t = m.t or 0, sub = {} }; days[d] = day; order[#order + 1] = d end
        day.n = day.n + 1
        if #day.sub < DAY_MAX then day.sub[#day.sub + 1] = it end
      end
    end
  end
  for _, d in ipairs(order) do
    local day = days[d]
    if day.n > #day.sub then
      day.sub[#day.sub + 1] = { text = format(L["and %d earlier that day (Lines shown: fewer groups)"], day.n - #day.sub),
        disabled = true }
    end
    items[#items + 1] = { text = format("%s  (%d)", dayWord(day.t), day.n), sub = day.sub }
  end
  return items, n
end

local GROUP_TITLE = { places = "Sessions and places", bosses = "Bosses", groups = "Groups", days = "Days",
  pauses = "Boards' pauses", combat = "Combat", quests = "Quests", notices = "Notes (builds, trackers)",
  snapshots = "Snapshots", packs = "Packs' lines" }
local GROUP_TIP = {
  places = "Logins, logouts, a dungeon's doors, level ups, deaths and the lines you draw.",
  bosses = "A boss fight's start and its end (killed or lost).",
  groups = "Joining or leaving a group, and its size changing.",
  days = "Midnight and the weekly reset (only while you play).",
  pauses = "A board's timer started, paused, stopped or reset.",
  combat = "Every fight's start and end: many lines (they are kept a day by default).",
  quests = "Quests taken, done and dropped: a questing hour buries the other lines.",
  notices = "Hard Counters or a pack updated, a tracker turned on or off: they show as notes on a span anyway.",
  snapshots = "A line drawn by itself after a while with no other line, so a long quiet stretch still has points inside it. It marks no moment.",
  packs = "Lines a pack draws for itself.",
}
ns.TimelineGroupTitle = function(key) return L[GROUP_TITLE[key] or key] end
ns.TimelineGroupTip = function(key) return L[GROUP_TIP[key] or ""] end

--- The Lines shown submenu: the setting itself (decision M4 C: Options, History has the same boxes).
local function groupItems()
  local M = Mk()
  local items = {}
  for _, g in ipairs(M.GROUPS) do
    local key = g.key
    items[#items + 1] = { text = L[GROUP_TITLE[key]], checked = M.GroupOn(key), tip = L[GROUP_TIP[key]],
      func = function() M.SetGroupOn(key, not M.GroupOn(key)); refresh() end }
  end
  return items
end

local function tail(items, n)
  if n == 0 then items[#items + 1] = { text = L["No line of the groups shown: Lines shown has more"], disabled = true } end
  items[#items + 1] = { text = L["Lines shown"], sub = groupItems() }
  items[#items + 1] = { text = L["Every line, this pick only"], checked = P.all, keepOpen = true,
    tip = L["Offers the lines of every group until the pick is cleared; the setting doesn't change."],
    func = function() P.all = not P.all end }
  return items
end

local function setFrom(id)
  P.from = id
  if P.to and P.to <= id then P.to = nil end
  refresh()
  if browser then browser:Select("pick", "all") end
end

local function setTo(id)
  P.to = id
  refresh()
  if browser then browser:Select("pick", "all") end
end

local function clearPick()
  P.from, P.to, P.all = nil, nil, false
  refresh()
end
ns.TimelineClearPick = clearPick

local function fromMenu()
  local items = { { text = L["From: the line the span starts at"], title = true } }
  local lines, n = lineItems(setFrom, P.from, nil)
  for _, it in ipairs(lines) do items[#items + 1] = it end
  tail(items, n)
  if P.from then items[#items + 1] = { text = L["Clear the pick"], func = clearPick } end
  return items
end

local function toMenu()
  if not P.from then return { { text = L["Pick From first: the span starts there"], disabled = true } } end
  local items = { { text = L["To: where the span ends"], title = true },
    { text = L["Now"], checked = P.to == nil, func = function() setTo(nil) end } }
  local lines, n = lineItems(setTo, P.to, P.from)
  for _, it in ipairs(lines) do items[#items + 1] = it end
  return tail(items, n)
end

local function fromText()
  local m = lineById(P.from)
  if not m then return L["From: pick a line"] end
  return format(L["From %s"], lineWhen(m.t or 0))
end

local function toText()
  if not P.from then return L["To"] end
  local m = lineById(P.to)
  if not m then return L["To now"] end
  return format(L["To %s"], lineWhen(m.t or 0))
end

--- The picked span as a record (not kept), or nil. A From line that expired since clears the pick.
local function pickRecord()
  if not P.from then return nil end
  local s = HC:Span(P.from, P.to)
  if not s then P.from, P.to = nil, nil; return nil end
  local rec = ns.SpanRecord(s, nil, "span")
  if not rec then return nil end
  rec.id, rec.pick, rec.lines = "pick", true, s.lines
  return rec
end

--- A bookmark's suggested name: the lines' own ("pull 3"), else the place ("The Deadmines"), else none.
local function suggestName()
  local a, b = lineById(P.from), lineById(P.to)
  local ax, bx = a and type(a.x) == "table" and a.x or {}, b and type(b.x) == "table" and b.x or {}
  if a and a.k == "line" and ax.n then return ax.n end
  if a and a.k == "enter" then return zoneName(ax.z) end
  if b and b.k == "leave" then return zoneName(bx.z) end
  return ""
end

local function askText(prompt, current, fn)
  if ns.Boards and ns.Boards.AskText then ns.Boards.AskText(prompt, current, fn) else fn(current or "") end
end

--- Keep the pick as a bookmark (asks its name first). The list selects it.
local function keepPick()
  if not P.from then
    ns.Print(L["Pick From first (and To, or it ends now); then Keep."])
    return
  end
  askText(L["Bookmark name (empty: none)"], suggestName(), function(s)
    local id, why = HC:KeepSpan(P.from, P.to or "now", s)
    if not id then ns.Print("|cffff6060%s|r", tostring(why)); return end
    P.from, P.to, P.all = nil, nil, false
    refresh()
    if browser then browser:Select(id, "all") end
  end)
end
ns.TimelineKeep = keepPick

---------------------------------------------------------------------------
-- The summary as text (Copy as text)
---------------------------------------------------------------------------

--- A counter's breakdowns (rec.deltas[cid].by) by dimension name (pairs() would shuffle them).
local function dimsOf(d)
  local dims = {}
  for dim in pairs(d.by or {}) do dims[#dims + 1] = dim end
  table.sort(dims)
  return dims
end

local function noteText(n) return lineWhen(n.t or 0) .. "  " .. lineWords({ k = n.kind, x = n.info }) end

--- Every number of a bookmark (or the pick) as plain text.
function ns.BookmarkText(rec)
  local out = {}
  out[#out + 1] = format(L["Bookmark: %s"], recName(rec)) .. (rec.charName and ("  (" .. rec.charName .. ")") or "")
  out[#out + 1] = format(L["%s   active %s, elapsed %s%s"], rangeText(rec), U.duration(rec.activeSeconds),
    U.duration(rec.elapsed), rec.mainZone and ("   " .. format(L["in %s"], zoneName(rec.mainZone))) or "")
  -- (0.6) the recap's lines: what happened inside, and how it compares with the ones like it
  local Rc = ns.Recap
  local mt = Rc and Rc.MomentsText(rec)
  if mt then out[#out + 1] = format(L["Inside: %s"], mt) end
  local cmp = Rc and rec.derived and Rc.Compare(rec)
  if cmp then out[#out + 1] = (cmp.title .. " " .. cmp.text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
  out[#out + 1] = ""
  for _, id in ipairs(ns.readingOrder) do
    local v, text = Wd.RecordReading(ns.readings[id], rec)
    if type(v) == "number" and v ~= 0 then out[#out + 1] = format("  %-24s %s", ns.readings[id].title, text) end
  end
  out[#out + 1] = ""
  for _, cid in ipairs(ns.counterOrder) do
    local d = rec.deltas and rec.deltas[cid]
    local c = ns.counters[cid]
    if d and c and cid ~= ns.TIME_ID and ((d.sum and d.sum ~= 0) or d.stop ~= nil) then
      if c.kind == "stock" then
        out[#out + 1] = format("%s: %s -> %s", c.title, fmtValue(cid, d.start or 0), fmtValue(cid, d.stop or 0))
      else
        out[#out + 1] = format("%s: %s", c.title, fmtValue(cid, d.sum or 0))
        for _, dim in ipairs(dimsOf(d)) do
          local m = d.by[dim]
          local keys = topKeys(m)
          local parts = {}
          for i = 1, math.min(#keys, 6) do
            parts[#parts + 1] = format("%s %s", memberName(dim, keys[i]), fmtValue(cid, m[keys[i]]))
          end
          if #parts > 0 then out[#out + 1] = "    " .. format(L["by %s: %s"], dim, table.concat(parts, ", ")) end
        end
      end
    end
  end
  for _, cid in ipairs(liveIds(rec)) do
    local Lv = rec.live[cid]
    local member = liveMember(cid, Lv)
    if Lv.m then
      local keys = topKeys(Lv.m)
      out[#out + 1] = ""
      out[#out + 1] = format(L["%s (%d kinds):"], counterTitle(cid), #keys)
      for i = 1, #keys do
        out[#out + 1] = format("    %s x%s", memberName(member, keys[i]), U.number(Lv.m[keys[i]]))
      end
    end
    if Lv.max then
      local what = bestWhat(cid, Lv.max, Lv)
      out[#out + 1] = format(L["Best %s: %s%s"], counterTitle(cid), fmtValue(cid, Lv.max.v), what and (" (" .. what .. ")") or "")
    end
  end
  if rec.notes then
    out[#out + 1] = ""
    out[#out + 1] = L["Notes"] .. ":"
    for _, n in ipairs(rec.notes) do out[#out + 1] = "  " .. noteText(n) end
  end
  if rec.splits then
    out[#out + 1] = ""
    out[#out + 1] = L["Splits"] .. ":"
    local r = headline()
    for i, sp in ipairs(rec.splits) do
      local text = r and select(2, Wd.RecordReading(r, sp)) or "-"
      out[#out + 1] = format("  %d. %-16s %s  %s", i, sp.label or "", format(L["active %s"], U.duration(sp.activeSeconds)),
        text)
    end
  end
  return table.concat(out, "\n")
end

---------------------------------------------------------------------------
-- The provider (UI/Browser.lua's spec)
---------------------------------------------------------------------------

--- The bookmarks, read in place (Core/Bookmarks.lua: no copies; never written here).
local function records() return ns.BookmarkRows and ns.BookmarkRows() or {} end

--- (0.6) The tree: the bookmarks you kept, then every kind of span the timeline reads by itself (Core/Spans.lua:
--- sessions, dungeon runs, boss fights, levels, your laps ...), each with how many it reads now.
local function Sp() return ns.Spans end

local function kindOf(node)
  return type(node) == "string" and node:match("^k:(.+)$") or nil
end

-- the kinds the "Read from your lines" list leaves to their own lists: fights are many and bury the rest
local NOT_MERGED = { fight = true }

local offeredLines            -- (below, with the lines' list)

local function nodes()
  local out = { { key = "all", text = L["Bookmarks"], count = #records(),
    tip = L["The spans you kept, and the ones kept for you (a dungeon as you leave it). A bookmark is a stretch of "
      .. "your timeline with its numbers copied out: it never expires."] } }
  local S = Sp()
  if not S then return out end
  local ok, counts = pcall(S.Counts)
  counts = ok and counts or {}
  local merged = 0
  for _, id in ipairs(S.ORDER) do if not NOT_MERGED[id] then merged = merged + (counts[id] or 0) end end
  out[#out + 1] = { key = "derived", text = L["Read from your lines"], level = 0, count = merged,
    tip = L["Spans Hard Counters finds on your timeline by itself, every kind together, newest first (fights have "
      .. "their own list: there are many). Nothing is stored for them: they last as long as their lines (Options, "
      .. "History), and Keep... makes any one a bookmark."] }
  for _, id in ipairs(S.ORDER) do
    local def = S.KINDS[id]
    out[#out + 1] = { key = "k:" .. id, text = L[def.plural or def.title], count = counts[id] or 0, level = 1,
      grey = (counts[id] or 0) == 0,                    -- (nothing of this kind on the timeline yet)
      tip = def.tip and L[def.tip] or nil }
  end
  out[#out + 1] = { key = "lines", text = L["Lines"], level = 0, count = offeredLines(),
    tip = L["The lines themselves: every moment the timeline marked (a login, a dungeon's door, a level, a death, a "
      .. "line you drew). A line keeps nothing by itself. Two of them make a span: select one and use From here, "
      .. "then To here on a later one."] }
  return out
end

local function matches(search, ...)
  if search == "" then return true end
  for i = 1, select("#", ...) do
    local s = select(i, ...)
    if type(s) == "string" and s:lower():find(search, 1, true) then return true end
  end
  return false
end

---------------------------------------------------------------------------
-- (0.5.0, H2) six fields over the list, kept for the session: Who, Where, When, Length, From, Counted.
---------------------------------------------------------------------------

local F = { who = "all", where = nil, when = "any", len = "any", from = "any", counted = nil }
local countedCache = setmetatable({}, { __mode = "k" })   -- rec -> { [readingId] = true | false }
local DAY = 86400

local function fromWord(rec)
  if rec.pick then return L["Your pick"] end
  if rec.derived then
    local def = ns.Spans and ns.Spans.KINDS[rec.kind]
    return def and L[def.title] or ""
  end
  if rec.src == "session" then return L["Session"] end
  if rec.src == "boss" then return L["Boss fight"] end
  if rec.src == "board" then return rec.board or L["A board"] end
  if rec.src == "instance" then return L["Dungeon"] end
  if rec.src == "span" then return L["Your span"] end
  if rec.src == "hand" then return L["A run (0.5)"] end
  return ""
end

local function readingCounted(rec, rid)
  local c = countedCache[rec]
  if not c then c = {}; countedCache[rec] = c end
  if c[rid] == nil then
    local r = ns.readings[rid]
    local v = r and Wd.RecordReading(r, rec)
    c[rid] = type(v) == "number" and v ~= 0
  end
  return c[rid]
end

local function passes(rec)
  if F.who == "char" and rec.char ~= ns.guid then return false end
  if F.who ~= "all" and F.who ~= "char" and rec.charName ~= F.who then return false end
  if F.where ~= nil and rec.mainZone ~= F.where then return false end
  local age = ns.wow.now() - (rec.start or 0)
  if F.when == "today" and age > DAY then return false end
  if F.when == "week" and age > 7 * DAY then return false end
  if F.when == "month" and age > 30 * DAY then return false end
  if F.when == "older" and age <= 30 * DAY then return false end
  local a = rec.activeSeconds or 0
  if F.len == "short" and a >= 900 then return false end
  if F.len == "mid" and (a < 900 or a > 3600) then return false end
  if F.len == "long" and a <= 3600 then return false end
  if F.from == "boards" and rec.src ~= "board" then return false end
  if F.from == "reset" and not (rec.src == "board" and rec.atReset) then return false end
  if F.from == "instance" and rec.src ~= "instance" then return false end
  if F.from == "span" and rec.src ~= "span" then return false end
  if F.from == "hand" and rec.src ~= "hand" then return false end
  if F.from == "unknown" and rec.src ~= nil then return false end
  if type(F.from) == "table" and rec.board ~= F.from.board then return false end
  local c = F.counted
  if c == "items" then
    local any = false
    for _, Lv in pairs(rec.live or {}) do if type(Lv) == "table" and Lv.m and next(Lv.m) then any = true end end
    if not any then return false end
  end
  if type(c) == "table" then
    local ok = false
    for _, rid in ipairs(c.readings) do if readingCounted(rec, rid) then ok = true; break end end
    if not ok then return false end
  end
  return true
end

local function makeRow(rec, r)
  local v, text
  if r then v, text = Wd.RecordReading(r, rec) end
  local name = recName(rec)
  return { key = rec.id, rec = rec, headV = type(v) == "number" and v or nil, cells = {
    when = whenText(rec), name = rec.pick and (PICK .. name .. "|r") or name, where = zoneName(rec.mainZone),
    from = fromWord(rec), active = U.duration(rec.activeSeconds), head = text or "" } }
end

--- (0.6) The spans of one derived kind as rows, newest first: each summed once (Recap caches a closed span's record),
--- the one still going read fresh. The When and Length fields narrow them like bookmarks; the other fields are about
--- bookmarks only.
local function derivedRows(kind, search, out, r)
  local S, Rc = Sp(), ns.Recap
  local max = ns.Marks.Param("derivedRows")
  local now = ns.wow.now()
  for _, sp in ipairs(S.All(kind)) do
    if #out >= max then break end
    local age, a = now - (sp.start or 0), sp.active or 0
    local ok = not ((F.when == "today" and age > DAY) or (F.when == "week" and age > 7 * DAY)
      or (F.when == "month" and age > 30 * DAY) or (F.when == "older" and age <= 30 * DAY)
      or (F.len == "short" and a >= 900) or (F.len == "mid" and (a < 900 or a > 3600)) or (F.len == "long" and a <= 3600))
    if ok then
      local name = Rc.SpanName(sp)
      local where = zoneName(sp.zone)
      if matches(search, name, where, whenText(sp)) then
        local rec = Rc.ForSpan(sp)
        if rec then
          local row = makeRow(rec, r)
          row.cells.name = sp.open and (PICK .. name .. "  " .. L["(still going)"] .. "|r") or name
          row.cells.where = where
          out[#out + 1] = row
        end
      end
    end
  end
  return out
end

---------------------------------------------------------------------------
-- (2026-12-18) The lines themselves, as a list: a line a row, newest first. Which kinds of line it shows is the
-- pickers' own setting (Lines shown; "Every line, this pick only" widens it too). The When field narrows it.
---------------------------------------------------------------------------

local function lineGroup(kind) return Mk().GROUP_OF[kind] or "places" end

local function lineZone(m) return type(m.c) == "table" and m.c.z or nil end

local function whenPasses(t)
  local age = ns.wow.now() - (t or 0)
  return not ((F.when == "today" and age > DAY) or (F.when == "week" and age > 7 * DAY)
    or (F.when == "month" and age > 30 * DAY) or (F.when == "older" and age <= 30 * DAY))
end

function offeredLines()
  local n = 0
  for _, m in ipairs(Mk().List()) do if offered(m.k) then n = n + 1 end end
  return n
end

local function lineRows(search, out)
  local list = Mk().List()
  for k = #list, 1, -1 do
    if #out >= LINES_MAX then break end
    local m = list[k]
    if offered(m.k) and whenPasses(m.t) then
      local what, where, when = lineWords(m), zoneName(lineZone(m)), date("%Y-%m-%d %H:%M", m.t or 0)
      if matches(search, what, where, when) then
        -- where it stands in the span being picked: its start, its end, or inside it
        local mark = ""
        if P.from == m.i then mark = L["From"]
        elseif P.to ~= nil and P.to == m.i then mark = L["To"]
        elseif P.from and m.i > P.from and (P.to == nil or m.i < P.to) then mark = L["inside"] end
        local ends = P.from == m.i or (P.to ~= nil and P.to == m.i)
        out[#out + 1] = { key = "l:" .. m.i, line = m, grey = false, cells = { when = when,
          what = ends and (PICK .. what .. "|r") or what, where = where, kind = L[GROUP_TITLE[lineGroup(m.k)] or ""], span = mark } }
      end
    end
  end
  return out
end

local function rows(node, search)
  local out, r = {}, headline()
  local kind = kindOf(node)
  if kind then return derivedRows(kind, search, out, r) end
  if node == "lines" then return lineRows(search, out) end
  if node == "derived" then
    -- every kind together, newest first (each kind's own list is cut at the setting's length; so is this one)
    local S = Sp()
    for _, id in ipairs(S and S.ORDER or {}) do
      if not NOT_MERGED[id] then
        for _, row in ipairs(derivedRows(id, search, {}, r)) do out[#out + 1] = row end
      end
    end
    table.sort(out, function(a, b)
      local sa, sb = a.rec.start or 0, b.rec.start or 0
      if sa ~= sb then return sa > sb end
      return tostring(a.key) < tostring(b.key)
    end)
    for i = #out, ns.Marks.Param("derivedRows") + 1, -1 do out[i] = nil end
    return out
  end
  local pick = pickRecord()
  if pick then out[1] = makeRow(pick, r) end                -- the pick first, whatever the fields say
  for _, rec in ipairs(records()) do
    if passes(rec) then
      local name, where, when = recName(rec), zoneName(rec.mainZone), whenText(rec)
      if matches(search, name, where, when, rec.charName, rec.board) then out[#out + 1] = makeRow(rec, r) end
    end
  end
  return out
end

local function set(k, v) return function() F[k] = v; if refresh then refresh() end end end

local WHO_TEXT = { all = "All characters", char = "This character" }
local WHEN = { { "any", "Any time" }, { "today", "Today" }, { "week", "Last 7 days" }, { "month", "Last 30 days" }, { "older", "Older" } }
local LEN = { { "any", "Any length" }, { "short", "Under 15 minutes" }, { "mid", "15 to 60 minutes" }, { "long", "Over an hour" } }
local FROM_TEXT = { any = "Anywhere", boards = "A board", reset = "A board, at its Reset", instance = "Dungeons",
  span = "Your spans", hand = "Runs (0.5)", unknown = "Unknown (before 0.5)" }

local function pick(list, k) for _, e in ipairs(list) do if e[1] == k then return L[e[2]] end end return "" end

local filterBar = {
  { key = "who", label = L["Who"], width = 130, clear = function() F.who = "all" end,
    tip = L["Whose bookmarks: every character's, this one's, or one by name."],
    text = function() return WHO_TEXT[F.who] and L[WHO_TEXT[F.who]] or F.who end,
    active = function() return F.who ~= "all" end,
    choices = function()
      local items = { { text = L["All characters"], checked = F.who == "all", func = set("who", "all") },
        { text = L["This character"], checked = F.who == "char", func = set("who", "char") } }
      local seen = {}
      for _, rec in ipairs(records()) do
        if rec.charName and not seen[rec.charName] then
          seen[rec.charName] = true
          items[#items + 1] = { text = rec.charName, checked = F.who == rec.charName, func = set("who", rec.charName) }
        end
      end
      return items
    end },
  { key = "where", label = L["Where"], width = 150, clear = function() F.where = nil end,
    tip = L["The place a bookmark was mostly in."],
    text = function() return F.where and zoneName(F.where) or L["Anywhere"] end,
    active = function() return F.where ~= nil end,
    choices = function()
      local by, zones = {}, {}
      for _, rec in ipairs(records()) do
        local z = rec.mainZone
        if z ~= nil then if not by[z] then by[z] = 0; zones[#zones + 1] = z end; by[z] = by[z] + 1 end
      end
      table.sort(zones, function(a, b) if by[a] ~= by[b] then return by[a] > by[b] end return zoneName(a) < zoneName(b) end)
      local items = { { text = L["Anywhere"], checked = F.where == nil, func = set("where", nil) } }
      for _, z in ipairs(zones) do
        items[#items + 1] = { text = format("%s  (%d)", zoneName(z), by[z]), checked = F.where == z,
          func = function() F.where = z; refresh() end }
      end
      return items
    end },
  { key = "when", label = L["When"], width = 120, text = function() return pick(WHEN, F.when) end,
    clear = function() F.when = "any" end, tip = L["How long ago it started. This one narrows every list of the tab, Lines too."],
    active = function() return F.when ~= "any" end,
    choices = function()
      local items = {}
      for _, e in ipairs(WHEN) do items[#items + 1] = { text = L[e[2]], checked = F.when == e[1], func = set("when", e[1]) } end
      return items
    end },
  { key = "len", label = L["Length"], width = 130, text = function() return pick(LEN, F.len) end,
    clear = function() F.len = "any" end, tip = L["How much active time it holds (time away does not count)."],
    active = function() return F.len ~= "any" end,
    choices = function()
      local items = {}
      for _, e in ipairs(LEN) do items[#items + 1] = { text = L[e[2]], checked = F.len == e[1], func = set("len", e[1]) } end
      return items
    end },
  { key = "from", label = L["Made by"], width = 150, clear = function() F.from = "any" end,
    tip = L["What made the bookmark: a board, a dungeon's door, a span you picked."],
    text = function() return type(F.from) == "table" and F.from.board or L[FROM_TEXT[F.from] or ""] end,
    active = function() return F.from ~= "any" end,
    choices = function()
      local boards, seen = {}, {}
      for _, rec in ipairs(records()) do
        if rec.src == "board" and rec.board and not seen[rec.board] then
          seen[rec.board] = true
          boards[#boards + 1] = { text = rec.board, checked = type(F.from) == "table" and F.from.board == rec.board,
            func = function() F.from = { board = rec.board }; refresh() end }
        end
      end
      local items = { { text = L["Anywhere"], checked = F.from == "any", func = set("from", "any") },
        { text = L["A board (any)"], checked = F.from == "boards", func = set("from", "boards") } }
      if #boards > 0 then items[#items + 1] = { text = L["One board"], sub = boards } end
      items[#items + 1] = { text = L["A board, at its Reset"], checked = F.from == "reset", func = set("from", "reset") }
      items[#items + 1] = { text = L["Dungeons"], checked = F.from == "instance", func = set("from", "instance") }
      items[#items + 1] = { text = L["Your spans"], checked = F.from == "span", func = set("from", "span") }
      items[#items + 1] = { text = L["Runs (0.5)"], checked = F.from == "hand", func = set("from", "hand") }
      items[#items + 1] = { text = L["Unknown (before 0.5)"], checked = F.from == "unknown", func = set("from", "unknown") }
      return items
    end },
  { key = "counted", label = L["Counted"], width = 150, clear = function() F.counted = nil end,
    tip = L["Only bookmarks in which this was counted (a number other than zero)."],
    text = function()
      local c = F.counted
      if c == nil then return L["Anything"] elseif c == "items" then return L["Has an item list"] end
      return c.title
    end,
    active = function() return F.counted ~= nil end,
    choices = function()
      local items = { { text = L["Anything"], checked = F.counted == nil, func = set("counted", nil) } }
      local byTracker, order = {}, {}
      for _, rid in ipairs(ns.readingOrder or {}) do
        local r = ns.readings[rid]
        if r and r.scopeSet and r.scopeSet.run and r.tracker then
          if not byTracker[r.tracker] then byTracker[r.tracker] = {}; order[#order + 1] = r.tracker end
          table.insert(byTracker[r.tracker], rid)
        end
      end
      for _, tid in ipairs(order) do
        local t = HC:GetTracker(tid)
        local list = byTracker[tid]
        local sub = { { text = L["Any of it"], func = function() F.counted = { title = t and t.title or tid, readings = list }; refresh() end } }
        for _, rid in ipairs(list) do
          local r = ns.readings[rid]
          sub[#sub + 1] = { text = r.title, func = function() F.counted = { title = r.title, readings = { rid } }; refresh() end }
        end
        items[#items + 1] = { text = t and t.title or tid, sub = sub }
      end
      items[#items + 1] = { text = L["Has an item list"], checked = F.counted == "items", func = set("counted", "items") }
      return items
    end },
  -- (not a filter of bookmarks: the setting that says which kinds of line the pickers and the Lines list offer)
  { key = "lines", label = L["Lines shown"], width = 150,
    tip = L["Which kinds of line From, To and the Lines list offer. It is a setting (Options, History has the same boxes), not a filter of bookmarks."],
    text = function()
      local M, on = Mk(), 0
      for _, g in ipairs(M.GROUPS) do if M.GroupOn(g.key) then on = on + 1 end end
      return format(L["%d of %d kinds"], on, #M.GROUPS)
    end,
    active = function() return false end,
    choices = function() return groupItems() end },
}

local function clearFilters() F.who, F.where, F.when, F.len, F.from, F.counted = "all", nil, "any", "any", "any", nil end
ns.TimelineFilters = F                -- (tests)

--- One item of the detail: a label and its value (the browser draws the value right-aligned; `text` alone still
--- reads as the label).
local function item(text, value, grey) return { text = text, value = value, grey = grey } end

local function numberItems(rec, items)
  local n = #items
  items[#items + 1] = { text = L["Numbers"], head = true }
  for _, id in ipairs(ns.readingOrder) do
    local r = ns.readings[id]
    local v, text = Wd.RecordReading(r, rec)
    -- (every run reading of every tracker is in the order: only the ones this bookmark gave a number say anything)
    if type(v) == "number" and v ~= 0 then
      -- (0.5.0, G1) the total and, for a flow, its per hour beside it
      local ph
      if r.per == nil and ns.CalcAllowed and ns.CalcAllowed(r, "perHour") and (rec.activeSeconds or 0) >= 60 then
        local pv, pt = Wd.RecordReading(r, rec, "perHour")
        if type(pv) == "number" and pt then ph = pt end
      end
      items[#items + 1] = item("  " .. r.title, ph and (text .. DOT .. ph) or text)
    end
  end
  if #items == n + 1 then items[#items] = nil end
end

local function countItems(rec, items)
  local n = #items
  items[#items + 1] = { text = L["Counts"], head = true }
  for _, cid in ipairs(ns.counterOrder) do
    local d = rec.deltas and rec.deltas[cid]
    local c = ns.counters[cid]
    if d and c and cid ~= ns.TIME_ID and ((d.sum and d.sum ~= 0) or d.stop ~= nil) then
      if c.kind == "stock" then
        local span = format("%s -> %s", fmtValue(cid, d.start or 0), fmtValue(cid, d.stop or 0))
        items[#items + 1] = item("  " .. c.title, span)
      else
        items[#items + 1] = item("  " .. c.title, fmtValue(cid, d.sum or 0))
        -- its top breakdowns under it, grey: where the total came from
        for _, dim in ipairs(dimsOf(d)) do
          local m = d.by[dim]
          local keys = topKeys(m)
          for i = 1, math.min(#keys, TOP_BY) do
            local label = "      " .. format(L["by %s: %s"], dim, memberName(dim, keys[i]))
            items[#items + 1] = item(label, fmtValue(cid, m[keys[i]]), true)
          end
        end
      end
    end
  end
  if #items == n + 1 then items[#items] = nil end
end

local function liveItems(rec, items)
  local best = {}
  for _, cid in ipairs(liveIds(rec)) do
    local Lv = rec.live[cid]
    local member = liveMember(cid, Lv)
    if Lv.m then
      local keys = topKeys(Lv.m)
      items[#items + 1] = { text = format(L["%s (%d kinds)"], counterTitle(cid), #keys), head = true }
      for i = 1, math.min(#keys, TOP_LOOT) do
        items[#items + 1] = item("  " .. memberName(member, keys[i]), "x" .. U.number(Lv.m[keys[i]]))
      end
      if #keys > TOP_LOOT then
        items[#items + 1] = item("  " .. format(L["and %d more (Copy as text has them all)"], #keys - TOP_LOOT), nil, true)
      end
    end
    if Lv.max then
      local what = bestWhat(cid, Lv.max, Lv)
      best[#best + 1] = item("  " .. counterTitle(cid), fmtValue(cid, Lv.max.v) .. (what and ("  (" .. what .. ")") or ""))
    end
  end
  if #best > 0 then
    items[#items + 1] = { text = L["Best"], head = true }
    for _, b in ipairs(best) do items[#items + 1] = b end
  end
end

--- (P3) The notices a span crossed: "14:10 Tracker off: Fishing", "Hard Counters updated: 0.5.0 to 0.6.0".
local function noteItems(rec, items)
  if not rec.notes then return end
  items[#items + 1] = { text = L["Notes"], head = true }
  for _, n in ipairs(rec.notes) do
    items[#items + 1] = item("  " .. lineWords({ k = n.kind, x = n.info }), lineWhen(n.t or 0))
  end
  if rec.notesMore then items[#items + 1] = item("  " .. format(L["and %d more"], rec.notesMore), nil, true) end
end

local function splitItems(rec, items)
  if not rec.splits then return end
  items[#items + 1] = { text = L["Splits (a run's, kept before 0.6)"], head = true }
  local r = headline()
  for i, sp in ipairs(rec.splits) do
    local text = r and select(2, Wd.RecordReading(r, sp)) or ""
    local value = format("%s  %s", format(L["active %s"], U.duration(sp.activeSeconds)), text)
    items[#items + 1] = item(format("  %d. %s", i, sp.label or ""), value)
  end
end

--- (0.6) The recap's own lines (UI/Recap.lua): how it compares with the earlier spans of its kind, what happened
--- inside, and the pace strip (how the headline number went over the span, as small bars).
local function recapItems(rec, items)
  local Rc = ns.Recap
  if not Rc then return end
  if rec.derived then
    local cmp = Rc.Compare(rec)
    if cmp then items[#items + 1] = { text = format(L["%s against your usual"], cmp.title), value = cmp.text } end
  end
  local mt = Rc.MomentsText(rec)
  if mt then items[#items + 1] = { text = L["Inside"], value = mt } end
  local pace = Rc.Pace(rec)
  if pace then
    local c = ns.counters[pace.counter]
    local peak = pace.perHour and (ns.FormatValue(c and c.formatter, pace.max) .. L["/h"]) or ns.FormatValue(c and c.formatter, pace.max)
    items[#items + 1] = { text = format(L["Pace: %s"], pace.title), value = format(L["peak %s"], peak),
      bars = { values = pace.values, max = pace.max },
      tip = format(L["How it went over the span, in %d steps of %s%s. A tall bar is a good stretch; a grey mark is one with none."],
        pace.n, U.duration(pace.step or 0), pace.perHour and L[", per hour of active play"] or "") }
  end
end

--- (0.6) Sections a pack adds to every recap (HC:RegisterRecapSection).
local function packItems(rec, items)
  local Rc = ns.Recap
  if not Rc then return end
  for _, s in ipairs(Rc.PackSections(rec)) do
    items[#items + 1] = { text = L[s.title], head = true }
    for _, row in ipairs(s.rows) do items[#items + 1] = item("  " .. row.label, row.value) end
  end
end

--- A line's detail: what it is, when and where, and what was true then (a line saves the zone, your level, your
--- gold and the group's size).
local function lineDetail(row)
  local m = row.line
  local c = type(m.c) == "table" and m.c or {}
  local group = lineGroup(m.k)
  local lines = { L["A line is a moment on your timeline; it keeps nothing by itself. Two lines make a span, and a span you keep is a bookmark."] }
  if P.from == m.i then lines[#lines + 1] = PICK .. L["Your span starts here. Pick To here on a later line, or leave it: it then runs to now."] .. "|r"
  elseif P.to ~= nil and P.to == m.i then lines[#lines + 1] = PICK .. L["Your span ends here."] .. "|r" end
  local items = { { text = L["When"], value = date("%Y-%m-%d %H:%M:%S", m.t or 0) },
    { text = L["Kind"], value = L[GROUP_TITLE[group] or ""], tip = L[GROUP_TIP[group] or ""] } }
  if c.z ~= nil then items[#items + 1] = { text = L["Where"], value = zoneName(c.z) } end
  if type(c.l) == "number" then items[#items + 1] = { text = L["Your level then"], value = tostring(c.l) } end
  if type(c.g) == "number" then items[#items + 1] = { text = L["Your gold then"], value = U.money(c.g) } end
  if type(c.n) == "number" and c.n > 1 then items[#items + 1] = { text = L["Group then"], value = format(L["%d players"], c.n) } end
  if type(m.a) == "number" then
    items[#items + 1] = { text = L["Active time on the clock"], value = U.duration(m.a),
      tip = L["Your active time on this character when the line was drawn: a span's active time is the difference between its two lines."] }
  end
  return { title = lineWords(m) .. "   " .. GREY .. lineWhen(m.t or 0) .. "|r", lines = lines, items = items }
end

local function detail(row)
  if row.line then return lineDetail(row) end
  local rec = row.rec
  local parts = { format(L["Active %s"], U.duration(rec.activeSeconds)), format(L["elapsed %s"], U.duration(rec.elapsed)) }
  if (rec.pausedSeconds or 0) >= 60 then parts[#parts + 1] = format(L["paused %s"], U.duration(rec.pausedSeconds)) end
  if rec.mainZone ~= nil then parts[#parts + 1] = format(L["in %s"], zoneName(rec.mainZone)) end
  if rec.charName then parts[#parts + 1] = rec.charName end
  local lines = { table.concat(parts, DOT) }
  if rec.partial then
    lines[#lines + 1] = GREY .. L["Kept from tiles that watched some counters only: the others have no number here."]
      .. "|r"
  end
  if rec.pick then
    lines[#lines + 1] = GREY .. L["Not kept yet: Keep... makes it a bookmark. Lines expire; a bookmark doesn't."] .. "|r"
  end
  if rec.derived then
    lines[#lines + 1] = GREY .. (rec.derived.open and L["Still going: its numbers move as you play."]
      or L["Read from your lines, not kept: it lasts as long as they do. Keep... makes it a bookmark."]) .. "|r"
  end
  local items = { { text = L["When"], value = rangeText(rec) } }
  if rec.derived then
    items[#items + 1] = { text = L["From"], value = fromWord(rec) }
  elseif rec.pick then
    local a, b = lineById(P.from), lineById(P.to)
    items[#items + 1] = { text = L["From"], value = a and lineWords(a) or "" }
    items[#items + 1] = { text = L["To"], value = b and lineWords(b) or L["now"] }
    items[#items + 1] = { text = L["Lines inside"], value = tostring(math.max(0, (rec.lines or 1) - 1)) }
  else
    items[#items + 1] = { text = L["From"], value = fromWord(rec) ~= "" and (fromWord(rec) .. (rec.atReset and ("  " .. L["(at its Reset)"]) or ""))
      or L["Unknown (before 0.5)"], grey = rec.src == nil }
  end
  local r = headline()
  local BM = ns.BoardModel
  if r and rec.mainZone ~= nil and BM and BM.ZoneAverage then
    local avg, cnt = BM.ZoneAverage(r.id, rec.mainZone, nil, nil)
    local v = Wd.RecordReading(r, rec)
    local cmp = avg and BM.CompareText(v, avg)
    if cmp then
      items[#items + 1] = { text = format(L["%s against your average there"], r.title),
        value = cmp:gsub(" vs your average here", "") .. "  " .. GREY .. format(L["(%d bookmarks)"], cnt) .. "|r" }
    end
  end
  recapItems(rec, items)
  numberItems(rec, items)
  countItems(rec, items)
  liveItems(rec, items)
  packItems(rec, items)
  noteItems(rec, items)
  splitItems(rec, items)
  return { title = recName(rec) .. "   " .. GREY .. rangeText(rec) .. "|r", lines = lines, items = items }
end

local function confirm(text, fn)
  if ns.Boards and ns.Boards.Confirm then ns.Boards.Confirm(text, fn) else fn() end
end

--- What you can do with a line: start a span at it, or end the span there (which shows it under Bookmarks).
local function lineActions(row)
  local id = row.line.i
  local after = P.from ~= nil and id > P.from
  return {
    { text = L["From here"], tip = { title = L["From here"],
        text = L["Starts a span at this line. It runs to now until you pick To here on a later line; its numbers "
          .. "show as the first row under Bookmarks."],
        click = L["Click: this line is From."] },
      func = function()
        P.from = id
        if P.to and P.to <= id then P.to = nil end
        refresh()
      end },
    { text = L["To here"], disabled = not after,
      tip = { title = L["To here"], text = L["Ends the span at this line and shows it under Bookmarks, where Keep... makes it a bookmark."],
        warn = (P.from == nil and L["Pick From first: From here, on an earlier line."])
          or (not after and L["This line is not after From: a span runs forward in time."]) or nil,
        click = L["Click: this line is To."] },
      func = function() setTo(id) end },
    { text = L["Show the span"], disabled = P.from == nil, more = true,
      tip = L["The span you are picking, under Bookmarks: its numbers, and Keep..."],
      func = function() if browser then browser:Select("pick", "all") end end },
    { text = L["Clear the pick"], disabled = P.from == nil, more = true, tip = L["Forget From and To."], func = clearPick },
  }
end

local function actions(row)
  if not row then return {} end
  if row.line then return lineActions(row) end
  local rec = row.rec
  if rec.derived then
    local sp = rec.derived
    return {
      { text = L["Keep..."], tip = L["Keep this span as a bookmark: its numbers are copied out and never expire."],
        func = function()
          askText(L["Bookmark name (empty: none)"], rec.label or "", function(s)
            local id, why = HC:KeepSpan(sp.from, sp.to or "now", s)
            if not id then ns.Print("|cffff6060%s|r", tostring(why)); return end
            refresh()
            if browser then browser:Select(id, "all") end
          end)
        end },
      { text = L["Copy as text"], tip = L["Every number of this span as plain text, to paste anywhere."],
        func = function() browser:ShowText(recName(rec), ns.BookmarkText(rec)) end },
      { text = L["Pick it"], tip = L["Puts this span's two lines in From and To at the top, to move either end before keeping it."],
        func = function()
          P.from, P.to, P.all = sp.from, sp.to, true
          refresh()
          if browser then browser:Select("pick", "all") end
        end },
    }
  end
  if rec.pick then
    return {
      { text = L["Keep..."], tip = L["Keep this span as a bookmark: its numbers are copied out and never expire."], func = keepPick },
      { text = L["Copy as text"], tip = L["Every number of this span as plain text, to paste anywhere."],
        func = function() browser:ShowText(L["Your pick"], ns.BookmarkText(rec)) end },
      { text = L["Clear the pick"], func = clearPick },
    }
  end
  return {
    { text = L["Rename..."], tip = L["Give this bookmark a name of your own (a dungeon names its own after itself)."],
      func = function()
        askText(L["Bookmark name"], rec.label or "", function(s) HC:RenameBookmark(rec.id, s); refresh() end)
      end },
    { text = L["Copy as text"], tip = L["Every number of this bookmark as plain text, to paste anywhere."],
      func = function() browser:ShowText(format(L["Bookmark: %s"], recName(rec)), ns.BookmarkText(rec)) end },
    { text = L["Delete"], danger = true, tip = L["Removes this bookmark only: your counters, history and boards don't change."],
      func = function()
        confirm(format(L["Delete the bookmark %s? Your counts don't change."], recName(rec)), function()
          HC:DeleteBookmark(rec.id)                   -- HC_BOOKMARK_DELETED refreshes the tab
        end)
      end },
  }
end

local function footer()
  local maxKept = (ns.settings and ns.settings.maxBookmarks) or 500
  local shown = browser and browser.rowsData or {}
  -- (0.6) on a derived kind, and on the lines: the timeline's own clock (HC:Clock): how much there is to read from
  if browser and (kindOf(browser.node) or browser.node == "derived" or browser.node == "lines") then
    local c = HC:Clock()
    if not c then return "" end
    local keep = ns.Marks.Keep()
    return format(L["%d lines since %s \194\183 %s active on this character \194\183 lines kept %s, fights %s (Options, History)"],
      c.lines, c.since and lineWhen(c.since) or "-", U.duration(c.active), U.duration(keep.coarse), U.duration(keep.fine))
  end
  local active, n = 0, 0
  for _, r in ipairs(shown) do
    if not r.rec.pick then active = active + (r.rec.activeSeconds or 0); n = n + 1 end
  end
  if n < #records() then
    return format(L["%d of %d bookmarks \194\183 active %s in all (Options: up to %d kept)"], n, #records(), U.duration(active), maxKept)
  end
  return format(L["%d bookmarks kept \194\183 active %s in all (Options: up to %d)"], #records(), U.duration(active), maxKept)
end

-- the header buttons, right to left (Browser: the first is at the top right)
local BTN_TO, BTN_FROM = 3, 4                 -- (1: Mark in timeline, 2: Keep...)

function refresh()
  if not (content and content:IsShown() and browser) then return end
  for k in pairs(zoneNames) do zoneNames[k] = nil end
  local hb = browser.headerBtns
  if hb[BTN_FROM] then hb[BTN_FROM]:SetText(fromText()) end
  if hb[BTN_TO] then hb[BTN_TO]:SetText(toText()) end
  browser:Refresh()
end
ns.RefreshTimeline = refresh

-- the columns: a line has its own; a span's last one is the headline reading (Wd.HeadlineId: the player's choice)
local function columns(node)
  if node == "lines" then
    return {
      { key = "when", title = L["When"], width = 104, sort = function(row) return row.line.t or 0 end },
      { key = "what", title = L["Line"] },
      { key = "where", title = L["Where"], width = 130 },
      { key = "kind", title = L["Kind"], width = 130 },
      { key = "span", title = L["Your span"], width = 64 },
    }
  end
  local r = headline()
  return {
    { key = "when", title = L["When"], width = 104, sort = function(row) return row.rec.start or 0 end },
    { key = "name", title = L["Name"] },
    { key = "where", title = L["Where"], width = 120 },
    { key = "from", title = L["Made by"], width = 90 },
    { key = "active", title = L["Active"], width = 60, align = "RIGHT",
      sort = function(row) return row.rec.activeSeconds or 0 end },
    { key = "head", title = r and r.title or "", width = 104, align = "RIGHT", sort = function(row) return row.headV or -math.huge end },
  }
end

-- a row's tooltip: what it is (a bookmark, a span read from the lines, a line), and what a click does
local function rowTip(row)
  if row.line then
    local m = row.line
    return { title = lineWords(m), kind = L["Line"], state = L["a moment, nothing kept"],
      rows = { { L["When"], date("%Y-%m-%d %H:%M", m.t or 0) }, { L["Where"], zoneName(lineZone(m)) } },
      hints = { L["Click: what it is, and From here / To here below."], L["Right-click: the same, as a menu."] } }
  end
  local rec = row.rec
  local kind, state, on = L["Bookmark"], L["kept: it never expires"], true
  if rec.pick then kind, state, on = L["Your pick"], L["not kept yet"], "warn"
  elseif rec.derived then
    kind = fromWord(rec)
    state, on = rec.derived.open and L["still going"] or L["read from your lines, not kept"], rec.derived.open and "warn" or false
  end
  local tipRows = { { L["When"], rangeText(rec) }, { L["Active"], U.duration(rec.activeSeconds) } }
  if rec.mainZone ~= nil then tipRows[#tipRows + 1] = { L["Where"], zoneName(rec.mainZone) } end
  return { title = (recName(rec):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")), kind = kind, state = state, on = on, rows = tipRows,
    hints = { L["Click: its recap below, and what you can do with it."], L["Right-click: the same, as a menu."] } }
end

local function build(f)
  content = f
  if not K then Wd.NeedsRestart(f); return end
  browser = ns.Browser.New(f, {
    columns = columns, theme = "swordcoast", rowTip = rowTip,
    nodes = nodes, rows = rows, detail = detail, actions = actions, footer = footer,
    -- (0.6) the tree: Bookmarks, then the kinds read from the lines (it folds like the Explorer's)
    foldKey = ID, splitKey = ID, filterBar = filterBar, filterClear = clearFilters,
    -- right to left. Two groups, each under its caption: marking a moment, and keeping a span between two of them
    header = {
      { text = L["Mark in timeline"], group = L["MARK A MOMENT"], func = function() if ns.DrawLine then ns.DrawLine() end end,
        tip = { title = L["Mark in timeline"], kind = L["Action"],
          text = { L["Marks this moment on your timeline. A line keeps nothing by itself: it is a place to measure from."],
            L["Later, pick it as From (or To) and Keep the span between: that makes a bookmark."] },
          hints = { L["Click: a line, now."], L["/hc line [name] does it from chat; /hc bookmark keeps from your last line to now."] } } },
      { text = L["Keep..."], group = L["KEEP A SPAN"], space = 14, func = function() keepPick() end,
        usable = function() return P.from ~= nil end,
        tip = function() return { title = L["Keep..."], kind = L["Action"],
          text = L["Makes a bookmark of the span you picked: the stretch from From to To, with its numbers copied "
            .. "out. A bookmark never expires; lines do (Options, History)."],
          warn = P.from == nil and L["Nothing is picked yet: pick From first."] or nil,
          click = L["Click: asks its name, then keeps it."] } end },
      { text = L["To"], group = L["KEEP A SPAN"], width = 118, menu = true, func = function(self) ns.Menu.Show(self, toMenu) end,
        usable = function() return P.from ~= nil end,
        tip = function() return { title = L["To"], kind = L["Menu"], text = L["Where the span ends: a line after From, or now."],
          warn = P.from == nil and L["Pick From first: the span starts there."] or nil, click = L["Click: the lines after From."] } end },
      { text = L["From: pick a line"], group = L["KEEP A SPAN"], width = 150, menu = true, func = function(self) ns.Menu.Show(self, fromMenu) end,
        tip = { title = L["From"], kind = L["Menu"],
          text = L["Where the span starts: any line still kept. Its numbers then show as the first row under Bookmarks."],
          hints = { L["Click: your lines, newest first."], L["The Lines list on the left has them all: From here, To here."] } } },
    },
    empty = function(node, search)
      if search ~= "" then return L["Nothing matches the search."] end
      if node == "derived" then return L["Nothing read from your lines yet: a session, a dungeon run, a level. They appear as you play."] end
      if node == "lines" then return L["No line of the kinds shown: Filters, Lines shown has more. Mark in timeline draws one, now."] end
      local kind = kindOf(node)
      if kind then
        local def = Sp() and Sp().KINDS[kind]
        return format(L["None on your timeline yet. %s"], def and def.tip and L[def.tip] or "")
      end
      return L["No bookmarks yet: leave a dungeon after 5 active minutes, use a board's Bookmark this, or pick From above and Keep."]
    end,
    noSelection = L["Click a row for its recap: its numbers, what happened inside and how it went. A line is a moment; "
      .. "a bookmark is the stretch between two of them, kept. Pick From (and To) above, or in Lines, to see any "
      .. "span of your timeline, then Keep it."],
  })
  ns.TimelineBrowser = browser
end

Win.Register(ID, {
  title = L["Timeline"], icon = "Interface\\Icons\\INV_Misc_PocketWatch_01", group = "top", order = 4,
  about = L["Your lines in time, the sessions, runs, fights and levels read from them, and the spans you kept as bookmarks."],
  width = 860, height = 460, minWidth = 760, minHeight = 380,
  build = build, onShow = function() refresh() end,
  onHide = function() if ns.Menu then ns.Menu.Hide() end end,
})

function ns.ShowTimeline(show) Win.Show(ID, show) end
function HC:ToggleTimeline() Win.Show(ID, nil) end

--- The Timeline tab with that bookmark selected.
function ns.ShowBookmark(rec)
  if type(rec) ~= "table" or rec.id == nil then return end
  Win.Show(ID, true)
  if not browser then return end
  browser:Select(rec.id, "all")
  if browser.selected ~= rec.id and browser.search ~= "" then  -- hidden by the search: clear it, select again
    browser:SetSearch("")
    browser:Select(rec.id, "all")
  end
  for i, r in ipairs(browser.rowsData) do
    if r.key == rec.id then
      local n = browser:VisibleRows()
      if i <= browser.listOff or i > browser.listOff + n then browser:ScrollList(i - 1, true) end
      break
    end
  end
end

-- The tab was "runs" before 0.4.0 and "stints" until 0.6: a window last left on it opens on it again.
ns.OnReady(function()
  local w = ns.settings and ns.settings.windows
  if type(w) ~= "table" then return end
  local m = w._main
  if type(m) == "table" and (m.selected == "runs" or m.selected == "stints") then m.selected = ID end
  w.runs, w.stints = nil, nil
end)

local owner = {}
-- (2026-12-04) a dungeon's bookmark, kept by itself as the player left: one line (Options, Chat). A board's gets
-- its own reply; a visit too short to keep is dropped quietly.
HC.RegisterCallback(owner, "HC_BOOKMARK_ADDED", function(_, id)
  refresh()
  if not ns.Notify then return end
  for _, rec in ipairs(records()) do
    if rec.id == id then
      if rec.src == "instance" then
        ns.Notify("run", L["%s: kept as bookmark #%d (%s active). /hc timeline"], rec.label or L["Dungeon"], rec.id,
          U.duration(rec.activeSeconds or 0))
        -- (0.6) and what the run came to, in one line (the recap; Options, Chat: the same switch)
        local okR, line = pcall(function() return ns.Recap and ns.Recap.OneLine(rec) end)
        if okR and line then ns.Notify("run", "  %s", (line:gsub("%%", "%%%%"))) end
      end
      return
    end
  end
end)
HC.RegisterCallback(owner, "HC_BOOKMARK_CHANGED", function() refresh() end)
HC.RegisterCallback(owner, "HC_BOOKMARK_DELETED", function() refresh() end)
-- a line drawn while the tab is open: the pickers and a pick to now move with it
HC.RegisterCallback(owner, "HC_MARK", function() refresh() end)

ns.AddSlash("timeline", function() Win.Show(ID, nil) end, L["the Timeline tab: your lines and the bookmarks you kept"])
-- (the tab's names before 0.6; not listed)
ns.AddSlash("runs", function() Win.Show(ID, nil) end)
ns.AddSlash("stints", function() Win.Show(ID, nil) end)
-- luacheck: push no max line length

-- This tab's help and tour (UI/Help.lua): change them with the tab.
local _ = ns.Help and ns.Help.Register(ID, {
  what = "Your timeline: Hard Counters draws a line at every login, dungeon door, level up, boss and more, and counts everything between them. A line is a moment: it keeps nothing by itself. A bookmark is the stretch between two lines, kept, with its numbers: how long you were active, the gold, the XP, what dropped. This tab opens on your bookmarks, newest first.",
  can = {
    "Under {KEEP A SPAN} at the top, {From} and {To} pick any span of your timeline: its numbers show as the first row under {Bookmarks}. {Keep...} makes it a bookmark; it is faint until there is a From.",
    "{Mark in timeline}, under {MARK A MOMENT}, draws a line now: a place to measure from later, nothing more. /hc line [name] does the same; /hc bookmark keeps from your last line to now.",
    "{Lines}, on the left, lists the lines themselves, newest first. Select one: {From here} starts a span at it, {To here} on a later one ends it and shows it.",
    "{Read from your lines} lists what Hard Counters found by itself, every kind together; under it each kind has its own list: sessions, dungeon runs, boss fights, fights, levels, days, laps between your own lines, quests and groups. Click one for its recap; {Keep...} makes it a bookmark, {Pick it} puts its two lines in From and To.",
    "A recap says how long, your headline number, what happened {Inside} (fights, bosses, deaths, levels, quests), how it went over time (the small bars after Pace) and how it compares with your last ones like it. /hc recap [session, run, boss, fight, level, day, lap] prints the newest in chat.",
    "Click a bookmark: its {Numbers}, {Counts}, what dropped, its {Best} single values and its {Notes} fill the bottom of the tab. {Rename...} it, {Copy as text} to paste it anywhere, or {Delete} it.",
    "{Filters}, beside the search, narrows the list: who, where, when, how long, what made it (a board, a dungeon, your spans) and what was counted. Each filter in use shows as a ticked box under the search: untick it to drop it. {Lines shown}, in the same menu, picks which kinds of line the tab offers.",
  },
  effect = "Bookmarks are your yardstick: a big per-hour tile on a board compares what you do now with your bookmarks in the same place. Lines expire after a while (Options, History); a bookmark never does. Deleting one only removes that bookmark; your counters and history are untouched.",
  tour = {
    { title = "Your lines", text = "Hard Counters draws lines by itself: logins, a dungeon's doors, level ups, bosses, groups, midnight. {Lines} on the left lists them; {Lines shown}, under {Filters}, picks which kinds. {Mark in timeline} adds one of yours: a moment to measure from." },
    { title = "Any span, after the fact", text = "Pick {From} (and {To}, or it ends now), at the top or with {From here} in the Lines list: the span's numbers show as the first row under Bookmarks, without starting anything first. {Keep...} turns it into a bookmark." },
    { title = "Read from your lines", text = "Nothing to start or stop: the list on the left reads your sessions, dungeon runs, boss fights, levels and the laps between your own lines straight off the timeline. They last as long as their lines; {Keep...} makes one a bookmark for good." },
    { title = "Bookmarks", text = "A dungeon keeps its own bookmark as you leave it (5 active minutes or more), and a board's menu keeps what its clock counted. Click one and its numbers fill the bottom of the tab; {Copy as text} shows all of it there to paste anywhere." },
  },
})
-- luacheck: pop
