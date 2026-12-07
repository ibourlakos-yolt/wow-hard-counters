-- Playtest quests (the user, 2026-12-07: "a call for friends and other players to pick up playtests as quests";
-- then "make it look really cool an easter egg of our addon"). The quests are the feedback site's own list
-- (site/data/quests.json), copied into Core/QuestData.lua by tools\gen-quests.ps1. A player who finds the quest log
-- (/hc quests, UI/Quests.lua) accepts quests there; from then on /hc report says which quests it is for, so a
-- turned-in report names its quests itself:
--   body.quests = { { id, rev, t, seen }, ... }    in the order they were accepted
--     id    "Q-12"
--     rev   the quest's revision in this version's list (0: a quest this version doesn't know)
--     t     when it was accepted (epoch seconds)
--     seen  how often each of Hard Counters' sources fired since then, by source id ("hctravel:taxi" = 1): counts
--           only, never amounts, names or places. It shows the quest was played, and roughly what was done.
-- Everything is the account's (HardCountersSettings, global.quests): one log for every character, like the game's
-- own account-wide things. Nothing is sent anywhere: the player copies the report, as always.
local ADDON, ns = ...

local W, HC = ns.wow, ns.HC

local Q = {}
ns.Quests = Q

Q.MAX_ACCEPTED = 5
--- What a turned-in report can earn (the site's quests.js POINTS: change both).
Q.POINTS = { new = 3, confirm = 1, bug = 5 }
--- A quest's "needs": the pack's namespace, or true for Diagnostics (an addon, not a pack).
local NEEDS = {
  diagnostics = { label = "Diagnostics", diag = true },
  traveler = { label = "Traveler", namespace = "hctravel" },
  farmer = { label = "Farmer", namespace = "hcfarm" },
  stats = { label = "Character Stats", namespace = "hcstats" },
}
local ID = "^Q%-[1-9]%d*$"

local byId
local base = {}            -- quest id -> source id -> its count when the quest was accepted (or this session began)

local function index()
  if byId then return byId end
  byId = {}
  for _, q in ipairs(ns.QuestData and ns.QuestData.quests or {}) do byId[q.id] = q end
  return byId
end

local function number(id) return tonumber(tostring(id):sub(3)) or 0 end

--- The saved state, to write to: { found, accepted = { [id] = { t, rev, seen } }, done = { [id] = { t, rev, hc } } }.
--- Made on the first write only (finding the log, accepting a quest): a player who never touches the quests has
--- nothing of them in their saved settings.
local function state()
  local G = ns.globalSettings
  if type(G) ~= "table" then return { accepted = {}, done = {} } end
  if type(G.quests) ~= "table" then G.quests = {} end
  local s = G.quests
  if type(s.accepted) ~= "table" then s.accepted = {} end
  if type(s.done) ~= "table" then s.done = {} end
  return s
end

local NOTHING = {}

--- The saved state, to read: the same shape, and nothing is created.
local function peek()
  local G = ns.globalSettings
  local s = type(G) == "table" and G.quests
  if type(s) ~= "table" then return { accepted = NOTHING, done = NOTHING } end
  return { found = s.found, accepted = type(s.accepted) == "table" and s.accepted or NOTHING,
    done = type(s.done) == "table" and s.done or NOTHING }
end

function Q.Get(id) return index()[id] end

--- The quests a player can see, by category in the list's order: { { category, quests } }; open ones first, then
--- the ones still to come. Retired quests are left out (one still accepted shows under Q.Accepted).
function Q.ByCategory()
  local out = {}
  local data = ns.QuestData or {}
  for _, c in ipairs(data.categories or {}) do
    local list = {}
    for _, status in ipairs({ "open", "soon" }) do
      for _, q in ipairs(data.quests or {}) do
        if q.category == c.id and q.status == status then list[#list + 1] = q end
      end
    end
    if #list > 0 then out[#out + 1] = { category = c, quests = list } end
  end
  return out
end

--- Has the player found the quest log? (The tab stays hidden until then.)
function Q.Found() return peek().found == true end

function Q.SetFound(on)
  if not on and not Q.Found() then return end           -- (nothing to forget, nothing to write)
  state().found = on and true or nil
end

--- "accepted", "done" (turned in, not accepted again), "soon", "retired" or "available"; nil for an unknown id.
function Q.State(id)
  local s = peek()
  if s.accepted[id] then return "accepted" end
  local q = Q.Get(id)
  if not q then return nil end
  if q.status == "retired" then return "retired" end
  if q.status == "soon" then return "soon" end
  if s.done[id] then return "done" end
  return "available"
end

--- When it was turned in: { t, rev, hc } or nil.
function Q.Done(id) return peek().done[id] end

--- The trackers a quest needs that are switched off now, by their titles ("Fishing"): a pack's trackers start off,
--- and a quest played with its tracker off leaves nothing in the report. A tracker whose pack isn't loaded is left
--- to Q.Missing.
function Q.TrackersOff(id)
  local out = {}
  local q = Q.Get(id)
  for _, tid in ipairs(q and q.trackers or {}) do
    local ok, t = pcall(HC.GetTracker, HC, tid)
    if ok and type(t) == "table" then
      local okOn, on = pcall(HC.IsTrackerOn, HC, tid)
      if not (okOn and on) then out[#out + 1] = tostring(t.title or tid) end
    end
  end
  return out
end

--- The packs a quest needs that aren't loaded now: a list of their names ("Traveler"), empty when all are.
function Q.Missing(id)
  local out = {}
  local q = Q.Get(id)
  for _, need in ipairs(q and q.needs or {}) do
    local n = NEEDS[need]
    local on = true
    if n and n.diag then
      -- (its bridge is the surest sign: Diagnostics hands the report its section at load)
      on = ns.reportTools ~= nil or ns.reportSection ~= nil
        or (ns.FieldNotes and ns.FieldNotes.DiagnosticsLoaded and ns.FieldNotes.DiagnosticsLoaded()) or false
    elseif n then
      on = false
      for _, p in pairs(ns.packs or {}) do if p.namespace == n.namespace then on = true end end
    end
    if not on then out[#out + 1] = n and n.label or tostring(need) end
  end
  return out
end

--- Every pack a quest needs, by name ("Diagnostics", "Traveler").
function Q.Needs(id)
  local out = {}
  local q = Q.Get(id)
  for _, need in ipairs(q and q.needs or {}) do out[#out + 1] = NEEDS[need] and NEEDS[need].label or tostring(need) end
  return out
end

-- How often each source has fired this session. Sources that poll are left out: one that reads four times a second
-- counts time, not things done (Traveler's position). An event source also fires at a loading screen when it
-- listens for one (hc:money does): a count of 1 or 2 can be just that.
local function counts()
  local out = {}
  for _, s in ipairs(ns.SourceStats and ns.SourceStats() or {}) do
    if s.mode ~= "poll" and type(s.events) == "number" and s.events > 0 then out[s.id] = s.events end
  end
  return out
end

--- The accepted quests, oldest first: { { id, rev, t, quest } } (quest is nil for an id this version doesn't know).
function Q.Accepted()
  local out = {}
  for id, a in pairs(peek().accepted) do
    if type(a) == "table" then
      out[#out + 1] = { id = id, rev = tonumber(a.rev) or 0, t = tonumber(a.t) or 0, quest = Q.Get(id) }
    end
  end
  table.sort(out, function(x, y)
    if x.t ~= y.t then return x.t < y.t end
    return number(x.id) < number(y.id)
  end)
  return out
end

--- Accept a quest. Returns true, or false and why: "unknown" (not an id), "soon", "retired", "accepted", "full".
--- An id this version's list doesn't have (a quest newer than the addon, read on the site) is accepted too.
function Q.Accept(id)
  if type(id) ~= "string" or not id:match(ID) then return false, "unknown" end
  local s = state()
  if s.accepted[id] then return false, "accepted" end
  local q = Q.Get(id)
  if q and q.status == "soon" then return false, "soon" end
  if q and q.status == "retired" then return false, "retired" end
  local n = 0
  for _ in pairs(s.accepted) do n = n + 1 end
  if n >= Q.MAX_ACCEPTED then return false, "full" end
  s.accepted[id] = { t = W.now(), rev = q and q.rev or 0, seen = {} }
  base[id] = counts()
  if ns.Log then ns.Log("info", "Quests", "accepted %s", id) end
  return true
end

function Q.Abandon(id)
  local s = state()
  if not s.accepted[id] then return false end
  s.accepted[id] = nil
  base[id] = nil
  return true
end

--- The player says the report went out: the quest leaves the log's accepted list and shows as turned in.
function Q.TurnedIn(id)
  local s = state()
  local a = s.accepted[id]
  if not a then return false end
  s.accepted[id] = nil
  base[id] = nil
  s.done[id] = { t = W.now(), rev = a.rev or 0, hc = HC.VERSION }
  return true
end

-- what fired since the quest was accepted: the saved tally plus this session's part
local function seenSince(id, a, now)
  local out = {}
  for src, n in pairs(type(a.seen) == "table" and a.seen or {}) do
    if type(n) == "number" and n > 0 then out[src] = n end
  end
  local b = base[id] or {}
  for src, n in pairs(now) do
    local d = n - (b[src] or 0)
    if d > 0 then out[src] = (out[src] or 0) + d end
  end
  return out
end

--- For /hc report (Core/Report.lua): the accepted quests with what fired since, or nil when none is accepted.
function Q.Stamp()
  local list = Q.Accepted()
  if #list == 0 then return nil end
  local now, s = counts(), peek()
  local out = {}
  for i, e in ipairs(list) do
    local seen = seenSince(e.id, s.accepted[e.id], now)
    out[i] = { id = e.id, rev = e.rev, t = e.t, seen = next(seen) and seen or nil }
  end
  return out
end

--- "Q-9 Saddle up, Q-12 Frequent flyer" for the accepted quests (the report's summary); nil when none.
function Q.AcceptedNames()
  local parts = {}
  for _, e in ipairs(Q.Accepted()) do
    parts[#parts + 1] = e.quest and (e.id .. " " .. e.quest.title) or e.id
  end
  return #parts > 0 and table.concat(parts, ", ") or nil
end

-- The sources count from 0 again after a reload or a login: keep what fired this session with the quest.
ns.On("PLAYER_LOGOUT", function()
  if not ns.ready then return end
  local now, s = counts(), peek()
  for id, a in pairs(s.accepted) do
    if type(a) == "table" then
      local seen = seenSince(id, a, now)
      a.seen = next(seen) and seen or {}
      base[id] = now
    end
  end
end, "Quests")
