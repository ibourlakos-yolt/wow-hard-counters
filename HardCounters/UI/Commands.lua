-- Chat commands for the timeline (HC-101 P4, 2026-12-16): /hc line [name] draws a line now; /hc bookmark [name]
-- keeps the span from the last line you drew to now as a bookmark. They replace /hc run start and stop (runs went
-- with P4); /hc run and /hc stint answer with that, unlisted. Also /hc track (below).
local ADDON, ns = ...

local HC, L, U = ns.HC, ns.L, ns.U

--- Draw a line now and say so (the Timeline tab's and the Overview's Mark in timeline, /hc line). Returns the line id.
function ns.DrawLine(name)
  local id = HC:DrawLine(name)
  if not id then ns.Print("|cffff6060%s|r", L["not ready yet: try again in a moment"]); return nil end
  ns.Print(L["line drawn at %s%s. /hc bookmark keeps from here to any later moment."], ns.wow.date("%H:%M"),
    (name and name ~= "") and (": " .. name) or "")
  if ns.RefreshTimeline then ns.RefreshTimeline() end
  return id
end

--- Keep the span from the last line drawn by hand to now as a bookmark, named `name` (else the line's name). Returns
--- the bookmark id.
function ns.BookmarkSinceLine(name)
  local from = ns.Marks and ns.Marks.LastDrawn()
  if not from then
    ns.Print("|cffff6060%s|r", L["no line drawn yet: /hc line first, /hc bookmark when you are done"])
    return nil
  end
  local label = (name and name ~= "") and name or from.name
  local id, why = HC:KeepSpan(from.id, "now", label)
  if not id then ns.Print("|cffff6060%s|r", tostring(why)); return nil end
  local rec = HC:GetBookmark(id)
  ns.Print(L["bookmark #%d kept: since %s, %s active (the Timeline tab)"], id, ns.wow.date("%H:%M", from.t),
    U.duration(rec and rec.activeSeconds or 0))
  if ns.RefreshTimeline then ns.RefreshTimeline() end
  return id
end

ns.AddSlash("line", function(rest) ns.DrawLine(rest) end,
  L["draw a line on your timeline now: line [name]; later keep from it as a bookmark"])
ns.AddSlash("bookmark", function(rest) ns.BookmarkSinceLine(rest) end,
  L["keep from your last line to now as a bookmark: bookmark [name]"])
-- (runs went with HC-101 P4: the old words point at the new ones; not listed)
local function gone() ns.Print(L["runs are gone: /hc line draws a line, /hc bookmark keeps from it to now; dungeons keep their own bookmarks"]) end
ns.AddSlash("run", gone)
ns.AddSlash("stint", gone)

---------------------------------------------------------------------------
-- /hc track: trackers from the chat line (HC-19). The Trackers window (/hc trackers) is the main way; this is the
-- quick one, and the one that works without any window.
---------------------------------------------------------------------------

local function findTracker(key)
  local list = HC:Trackers()
  local n = tonumber(key)
  if n then return list[n] end
  for _, t in ipairs(list) do if t.id == key or t.title:lower() == key:lower() then return t end end
  return nil
end

ns.AddSlash("track", function(rest)
  local key, cmd, arg, days = (rest or ""):match("^(%S*)%s*(%S*)%s*(%S*)%s*(%S*)")
  if not key or key == "" then
    for i, t in ipairs(HC:Trackers()) do
      ns.Print("%d. %s [%s] %s: %s%s", i, t.title, t.on and L["on"] or L["off"], L["history"], t.history,
        t.history == "daily" and (" " .. t.days .. "d") or "")
    end
    ns.Print(L["/hc track <number> on | off | history on|off|lifetime|daily [14|30|90|365]|detailed"])
    return
  end
  local t = findTracker(key)
  if not t then ns.Print(L["no such tracker: %s"], key); return end
  cmd = cmd:lower()
  if cmd == "on" or cmd == "off" then
    HC:SetTrackerOn(t.id, cmd == "on")
    ns.Print("%s: %s", t.title, cmd == "on" and L["on"] or L["off"])
  elseif cmd == "history" and arg == "on" then
    HC:SetTrackerKeepHistory(t.id, true)                -- (HC-48) the switch: the last preset, else daily
    ns.Print("%s: %s %s", t.title, L["history"], HC:GetTracker(t.id).history)
  elseif cmd == "history" and ns.HISTORY_PRESETS[arg] then
    local d = tonumber(days)
    local ok, err = pcall(HC.SetTrackerHistory, HC, t.id, arg, d)
    if ok then ns.Print("%s: %s %s", t.title, L["history"], arg) else ns.Print("|cffff6060%s|r", tostring(err)) end
  else
    ns.Print(L["/hc track <number> on | off | history on|off|lifetime|daily [14|30|90|365]|detailed"])
  end
end, L["list trackers, switch one on or off, choose its history"])
