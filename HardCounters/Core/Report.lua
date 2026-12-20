-- /hc report: the field-feedback string (DESIGN §8.3; HC-61 for the Diagnostics section and the opt-ins).
--   !HCReport:1!d:<adler32 of the CBOR>:<Base64 of raw Deflate of CBOR>!End:HCReport:1!
-- Visible and the player's to send: they copy it from a text box; nothing is sent anywhere. Scrubbed: no GUIDs, no
-- other players' data, and no character name or realm unless the player ticks "name" in the Problems & Feedback tab.
-- Class and the list of installed addons are in it unless the player unticks them there (since 2026-11-25 those two
-- boxes start ticked; opts.name, opts.class, opts.addons are read when the report is built, never saved).
-- (0.5.0) opts.note: the player's own words on what went wrong (one line, REPORT_NOTE_MAX letters), body.note.
-- With HardCounters_Diagnostics loaded, its probe results ride along (body.diag: types, counts, statuses
-- and game IDs, never coordinates, names or chat text). Decode offline with tools\decode-report.ps1.
-- (Playtest quests, Core/Quests.lua) body.quests: the quests accepted in the quest log, each with how often Hard
-- Counters' sources fired since (counts only). Such a report is a turn-in: when it is over its cap it keeps what a
-- quest is judged by (Diagnostics' samplers) longer than the API checks, which read the same on every client.
local ADDON, ns = ...

local W, HC, U = ns.wow, ns.HC, ns.U

ns.REPORT_PREFIX, ns.REPORT_SUFFIX = "!HCReport:1!", "!End:HCReport:1!"
ns.REPORT_MAX = 24000   -- characters; keeps the paste from freezing the text box
ns.REPORT_NOTE_MAX = 200
-- (0.5.0) the feedback site (site/ in the repo, GitHub Pages): check a report, the bug and diagnostics forms, the
-- questionnaire. Addons can't open a browser: the Problems & Feedback tab shows it in a box to copy, the Guide names it.
ns.FEEDBACK_SITE = "https://ibourlakos-yolt.github.io/wow-hard-counters/"

--- The note as it goes in the report: one line, trimmed, at most REPORT_NOTE_MAX letters; nil when empty.
function ns.ReportNote(text)
  if type(text) ~= "string" then return nil end
  text = text:gsub("[\r\n\t]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
  if text == "" then return nil end
  -- letters, not bytes (the box counts letters; an accented one is two bytes): cut between letters
  local n, cut = 0, nil
  for pos in text:gmatch("()[^\128-\191]") do
    n = n + 1
    if n > ns.REPORT_NOTE_MAX then cut = pos; break end
  end
  if cut then text = text:sub(1, cut - 1) end
  return text
end

-- (HC-61) the Diagnostics section: a function set by HardCounters_Diagnostics through the private bridge, returning a
-- table; parts of it are dropped in this order when the report is over its cap, then the whole section
ns.reportSection = nil
local DIAG_DROP = { "samplers", "events", "strings" }
-- a quest turn-in (body.quests): the samplers are the evidence, so they go last; the API checks (funcs, about 40%
-- of a report with Diagnostics, measured 2026-12-07) go before them
local DIAG_DROP_QUEST = { "strings", "events", "funcs", "samplers" }

--- The report body as a plain table (pure apart from the adapters it reads).
function ns.ReportBody(opts)
  opts = opts or {}
  local GDB = ns.GDB
  local version, build, interface = W.build()
  -- (a fault in the quests must not stop the report that would tell us of it: logged, so it rides in the warnings)
  local okQ, quests = pcall(function() return ns.Quests and not ns.IsDormant("quests") and ns.Quests.Stamp() or nil end)
  if not okQ then
    ns.Log("warn", "Quests", "the report's quests failed: %s", tostring(quests))
    quests = nil
  end
  local body = {
    fmt = 1,
    hc = HC.VERSION, api = HC.API_VERSION, at = W.now(),
    lib = GDB and { minor = GDB.MINOR, api = GDB.API_VERSION, schema = GDB.SCHEMA } or nil,
    -- (0.8.0) which game: its word (W.client), WOW_PROJECT_ID, and the events it lacks (names only)
    client = { version = version, build = build, interface = interface, locale = W.locale(), game = W.client(),
      project = W.projectId(), missing = ns.MissingEventList and ns.MissingEventList(40) or nil },
    health = { session = U.copy(ns.health.session), lifetime = U.copy(ns.health.saved) },
    warn = {},
    packs = ns.PackSummaries and ns.PackSummaries() or {},
    counters = ns.CounterCount and ns.CounterCount() or 0,
    bookmarks = ns.BookmarkSummary and ns.BookmarkSummary() or nil,
    marks = ns.Marks and ns.Marks.Summary() or nil,      -- (HC-101 P1: counts only)
    readOnly = ns.db and (ns.db:IsReadOnly()) or nil,
    note = ns.ReportNote(opts.note),
    quests = quests,
  }
  for _, w in ipairs(ns.RecentWarnings(50)) do
    body.warn[#body.warn + 1] = { w.t, w.level, w.origin, w.msg }
  end
  if GDB and ns.db then
    local ok, s = pcall(GDB.BuildReport, GDB)
    body.granary = ok and s or ("BuildReport failed: " .. tostring(s))
  end
  if opts.addons then body.addons = W.addonList() end
  if opts.name or opts.class then
    local okI, info = pcall(W.entityInfo)
    info = okI and type(info) == "table" and info or {}
    body.who = {
      name = opts.name and info.name or nil, realm = opts.name and info.realm or nil,
      class = opts.class and info.class or nil,
    }
  end
  -- (0.4.0) the automatic field notes (Core/FieldNotes.lua): moments of play, counts and types only
  if ns.FieldNotes then
    local notes = ns.FieldNotes.List()
    if #notes > 0 then body.field = notes end
  end
  if ns.reportSection then
    local ok, d = pcall(ns.reportSection)
    body.diag = ok and d or ("Diagnostics section failed: " .. tostring(d))
  end
  return body
end

-- the report's length for a given Base64 body: the prefix, "d:", eight hex digits of checksum, ":", the suffix
local function lengthWith(b64)
  return #ns.REPORT_PREFIX + 11 + #b64 + #ns.REPORT_SUFFIX
end

--- Drop the oldest of a list (body.warn, body.field) until the report fits: the fewest that do it, found by
--- halving, or all of them when even that is not enough. `fits()` encodes the body as it stands. True when it fits.
local function trimOldest(body, key, fits)
  local all = body[key]
  if type(all) ~= "table" or #all == 0 then return false end
  body.truncated = true
  local function keepFrom(first)
    local kept = {}
    for i = first, #all do kept[#kept + 1] = all[i] end
    body[key] = kept
  end
  keepFrom(#all + 1)
  if not fits() then return false end
  local lo, hi = 0, #all                    -- dropping `lo` is too few, dropping `hi` is enough
  while hi - lo > 1 do
    local mid = math.floor((lo + hi) / 2)
    keepFrom(mid + 1)
    if fits() then hi = mid else lo = mid end
  end
  keepFrom(hi + 1)
  return fits()
end

-- the next thing to leave an over-size report: oldest warnings, the addon list, the storage report, then the
-- Diagnostics section's parts (samplers, events, strings; in a quest turn-in strings, events, the API checks, then
-- the samplers), the section itself, the player's note, and last what fired since each quest was accepted. The
-- quests' ids always stay.
local function shed(body)
  if #body.warn > 0 then table.remove(body.warn, 1); return true end
  if type(body.field) == "table" and #body.field > 0 then table.remove(body.field, 1); return true end
  if body.addons then body.addons = nil; return true end
  if body.granary then body.granary = nil; return true end
  if type(body.diag) == "table" then
    for _, k in ipairs(body.quests and DIAG_DROP_QUEST or DIAG_DROP) do
      if body.diag[k] ~= nil then body.diag[k] = nil; return true end
    end
  end
  if body.diag then body.diag = nil; return true end
  if body.note then body.note = nil; return true end
  for _, q in ipairs(type(body.quests) == "table" and body.quests or {}) do
    if q.seen then q.seen = nil; return true end
  end
  return false
end

--- The full report string, trimmed to REPORT_MAX. Returns the string and the body it encodes (for the summary).
--- (2026-12-18) An over-size report used to lose one warning or one field note at a time, and was encoded and
--- checksummed whole after each: with Diagnostics loaded that was dozens of encodings at every opening of the
--- Problems & Feedback tab, 1,051 ms measured in game (UI-1), and once the game stopped it ("script ran too long"
--- in the checksum's loop). Now: the two lists are cut by halving, the parts after them go one encoding each as
--- before, and the checksum is taken once, of what is sent. What is kept is the same.
function ns.BuildReport(opts)
  local body = ns.ReportBody(opts)
  local b64, raw = W.encodeReport(body)
  if not b64 then error("this game client has no C_EncodingUtil: no report", 0) end   -- (0.8.0, W.canEncode)
  ns.reportEncodes = 1                                   -- (tests, and Diagnostics' log line)
  if lengthWith(b64) > ns.REPORT_MAX then
    local function fits()
      b64, raw = W.encodeReport(body)
      ns.reportEncodes = ns.reportEncodes + 1
      return lengthWith(b64) <= ns.REPORT_MAX
    end
    if not (trimOldest(body, "warn", fits) or trimOldest(body, "field", fits)) then
      while shed(body) do
        body.truncated = true
        if fits() then break end
      end
    end
  end
  return ns.REPORT_PREFIX .. "d:" .. U.adler32(raw) .. ":" .. b64 .. ns.REPORT_SUFFIX, body
end

local function count(t)
  local n = 0
  if type(t) == "table" then for _ in pairs(t) do n = n + 1 end end
  return n
end

--- What a report holds, in plain lines for the Problems & Feedback tab (HC-61: the player sees what they are pasting).
function ns.ReportSummary(body)
  local L = ns.L
  local out = {}
  if body.note then out[#out + 1] = L["Your note on what went wrong"] end
  if type(body.quests) == "table" and #body.quests > 0 then
    local ids = {}
    for i, q in ipairs(body.quests) do ids[i] = tostring(q.id) end
    out[#out + 1] = string.format(L["Playtest quests you accepted: %s (and how often each tracker fired since: counts only)"],
      table.concat(ids, ", "))
  end
  local c = body.client or {}
  out[#out + 1] = string.format(L["Versions: Hard Counters %s, game client %s (%s), %s"], tostring(body.hc),
    tostring(c.version), tostring(c.build), tostring(c.locale))
  if c.game then                                         -- (0.8.0)
    out[#out + 1] = string.format(L["Which game: %s, and the %d game events it lacks (their names only)"], tostring(c.game),
      type(c.missing) == "table" and #c.missing or 0)
  end
  out[#out + 1] = string.format(L["Error and warning counts, and the last %d warnings"], #(body.warn or {}))
  out[#out + 1] = string.format(L["%d packs, %d counters, %d bookmarks (no amounts)"], count(body.packs),
    body.counters or 0, body.bookmarks and body.bookmarks.kept or 0)
  if type(body.marks) == "table" then
    out[#out + 1] = string.format(L["Your timeline: %d lines by kind, how long drawing one takes, and what it could not explain (counts, no amounts)"],
      body.marks.lines or 0)
  end
  if body.granary then out[#out + 1] = L["Storage health (sizes and counts, no values)"] end
  if type(body.field) == "table" and #body.field > 0 then
    out[#out + 1] = string.format(L["%d field notes: moments of play (login, instances, levels, errors) with counts, no values"], #body.field)
  end
  if type(body.diag) == "table" then
    local d = body.diag
    local parts = { string.format(L["%d API checks"], count(d.funcs)) }
    if d.events then parts[#parts + 1] = string.format(L["%d game events"], count(d.events)) end
    if d.strings then parts[#parts + 1] = L["client strings"] end
    if d.samplers then parts[#parts + 1] = L["play counts (travel, casts, combat outcomes: zone, map and spell IDs; no positions, no names)"] end
    out[#out + 1] = L["Diagnostics: "] .. table.concat(parts, ", ")
  elseif body.diag then
    out[#out + 1] = tostring(body.diag)
  else
    out[#out + 1] = L["Diagnostics: not loaded (enable Hard Counters: Diagnostics for a fuller report)"]
  end
  if body.addons then out[#out + 1] = string.format(L["Your addon list (%d addons)"], #body.addons) end
  local who = body.who
  if who and who.name then
    out[#out + 1] = string.format(L["Your character: %s-%s"], tostring(who.name), tostring(who.realm))
  end
  if who and who.class then out[#out + 1] = string.format(L["Your class: %s"], tostring(who.class)) end
  if not (who and (who.name or who.class)) then out[#out + 1] = L["No character name, realm or class"]
  elseif not who.name then out[#out + 1] = L["No character name or realm"] end
  if not body.addons and not body.truncated then out[#out + 1] = L["No addon list"] end
  if body.truncated then out[#out + 1] = L["Shortened to fit: the oldest parts were left out"] end
  return out
end
