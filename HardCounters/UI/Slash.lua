-- /hc and /hardcounters: the one command root. Subcommands register themselves with ns.AddSlash(name, fn, help);
-- packs and the Diagnostics companion add theirs through HardCounters:RegisterSlash (e.g. /hc ledger, /hc diag).
-- /hc alone opens the Hard Counters window when it has tabs, else lists the commands. Also every chat line Hard
-- Counters writes (ns.Print, ns.LoginNews, ns.Notify, ns.Hint: below).
local ADDON, ns = ...

local HC, L = ns.HC, ns.L
local format = string.format
local commands, order = {}, {}

---------------------------------------------------------------------------
-- Chat lines (2026-12-04, the user: "informed and not spammed"; the player's focus is the HUD and the window).
-- Four kinds of line, and only ns.Print writes:
--   a reply or a receipt: ns.Print, at once (the player's own command or click: what happened, why it was refused,
--     how to get back what was hidden). Never switched off.
--   news: ns.LoginNews(text). For about 2.5 s after a login or a reload, every piece of news is gathered into ONE line
--     (the login line: the version on a login, "updated from" after an update, then the news). Later, a line of its own.
--   ns.Notify(kind, fmt, ...): a line the player didn't ask for. "important" (storage can't save, an error with no bug
--     catcher) is never switched off; "run" (a dungeon run kept) follows Options, Chat. Held while gathering (it comes
--     after the login line) and in combat (it comes when the fight ends).
--   ns.Hint(key, fmt, ...): a first-time hint, after the player's own act; once per account, then never (Options,
--     Chat: switched off, or shown again).
-- Every line goes to the chat window Options, Chat names (the first one by default).
---------------------------------------------------------------------------

--- The chat frame Hard Counters writes to: Options, Chat; the first window when that one is gone or closed.
function ns.ChatFrame()
  local n = tonumber(ns.settings and ns.settings.chatFrame)
  if n and n > 1 and n ~= 2 then                      -- (2 is the combat log)
    local fr = _G["ChatFrame" .. n]
    local ok, name, _, _, _, _, _, shown, _, docked = pcall(GetChatWindowInfo, n)
    if fr and fr.AddMessage and ok and name and name ~= "" and (shown or docked) then return fr end
  end
  return DEFAULT_CHAT_FRAME
end

--- The chat windows a player can pick (Options, Chat): { [index] = name }, the combat log left out.
function ns.ChatFrameChoices()
  local out = {}
  for i = 1, (NUM_CHAT_WINDOWS or 10) do
    local ok, name, _, _, _, _, _, shown, _, docked = pcall(GetChatWindowInfo, i)
    if i ~= 2 and ok and name and name ~= "" and (i == 1 or shown or docked) then out[i] = name end
  end
  if not out[1] then out[1] = L["General"] end
  return out
end

function ns.Print(msg, ...)
  if select("#", ...) > 0 then msg = msg:format(...) end
  local fr = ns.ChatFrame()
  fr:AddMessage("|cffffd200Hard Counters|r: " .. tostring(msg))
end

local SEP = " |cff808080·|r "
local gathering = true          -- from load until the login line is out; again at each reload's start
local news, held = {}, {}       -- the login line's pieces; lines waiting for it, or for the end of a fight
local loginKind                 -- "login" or "reload": what the line being gathered follows

local function inCombat() return ns.wow and ns.wow.inCombat and ns.wow.inCombat() or false end

local function flushHeld()
  if gathering or inCombat() then return end
  local lines = held
  held = {}
  for _, line in ipairs(lines) do ns.Print(line) end
end

--- The login line: the version (a login, Options, Chat: "Version and news"; always after an update), then the news.
local function loginLine()
  if inCombat() then return end                       -- (PLAYER_REGEN_ENABLED calls again)
  if not gathering then return end
  local G = ns.globalSettings or {}
  local parts = {}
  if loginKind == "login" then
    local was = G.lastVersion
    if type(was) == "string" and was ~= HC.VERSION then
      parts[1] = format(L["updated to %s (from %s)"], HC.VERSION, was)
    elseif not (ns.settings and ns.settings.loginLine == "news") then
      parts[1] = HC.VERSION
    end
    G.lastVersion = HC.VERSION
  end
  for _, n in ipairs(news) do parts[#parts + 1] = n end
  news = {}
  gathering = false
  if #parts > 0 then
    if loginKind == "login" then parts[#parts + 1] = "|cff808080/hc|r" end
    ns.Print(table.concat(parts, SEP))
  end
  flushHeld()
end
ns.ChatLoginLine = loginLine                          -- (tests)

--- A piece of news for the login line; after it, a line of its own.
function ns.LoginNews(text)
  if gathering then news[#news + 1] = tostring(text); return end
  held[#held + 1] = (tostring(text):gsub("^%l", string.upper))
  flushHeld()
end

--- A line the player didn't ask for: kind "important" (always) or "run" (Options, Chat).
function ns.Notify(kind, msg, ...)
  if kind == "run" and ns.settings and ns.settings.chatRuns == false then return end
  if select("#", ...) > 0 then msg = msg:format(...) end
  held[#held + 1] = tostring(msg)
  flushHeld()
end

--- A first-time hint: once per account (ns.globalSettings.hints[key]), unless Options, Chat switched hints off.
function ns.Hint(key, msg, ...)
  if ns.settings and ns.settings.chatHints == false then return end
  local G = ns.globalSettings
  if not G then return end
  G.hints = type(G.hints) == "table" and G.hints or {}
  if G.hints[key] then return end
  G.hints[key] = true
  ns.Print(msg, ...)
end

--- Options, Chat: "Show hints again".
function ns.ResetHints()
  if ns.globalSettings then ns.globalSettings.hints = nil end
end

ns.On("PLAYER_ENTERING_WORLD", function(_, isInitialLogin, isReload)
  if not (isInitialLogin or isReload) then return end
  gathering = true
  loginKind = isInitialLogin and "login" or "reload"
  C_Timer.After(2.5, loginLine)                       -- (after the packs' 1 s and the tutorial's 2 s checks)
end, "Chat")

ns.On("PLAYER_REGEN_ENABLED", function()
  if gathering then loginLine() else flushHeld() end
end, "Chat")

-- A caught error, when nothing else would show it (no BugSack, the game's Lua errors off): one line a session.
local errorSaid = false
local previousError = ns.Error
function ns.Error(err, origin)
  previousError(err, origin)
  if errorSaid or not ns.ready then return end
  local ok, shown = pcall(function()
    return rawget(_G, "BugGrabber") ~= nil or (GetCVar and GetCVar("scriptErrors") == "1")
  end)
  if ok and shown then return end
  errorSaid = true
  pcall(ns.Notify, "important", L["Hard Counters hit an error and carried on. /hc report helps us fix it."])
end

function ns.AddSlash(name, fn, help, owner)
  if not commands[name] then order[#order + 1] = name end
  commands[name] = { fn = fn, help = help, owner = owner }
end

--- Every subcommand that has a help line, in registration order: { { name, help, owner } } (the Guide tab's
--- Commands page; owner is the pack's label, nil for Hard Counters' own).
function ns.SlashList()
  local out = {}
  for _, name in ipairs(order) do
    local c = commands[name]
    if c.help then out[#out + 1] = { name = name, help = c.help, owner = c.owner } end
  end
  return out
end

local function help()
  ns.Print(L["commands:"])
  local fr = ns.ChatFrame()
  fr:AddMessage("  /hc - " .. L["open the Hard Counters window"])
  for _, name in ipairs(order) do
    local c = commands[name]
    if c.help then
      fr:AddMessage("  /hc " .. name .. " - " .. c.help .. (c.owner and (" |cff808080(" .. c.owner .. ")|r") or ""))
    end
  end
end

--- Run "/hc <msg>" (also used by the old per-addon commands, which forward here).
function ns.RunSlash(msg)
  msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if msg == "" then
    if ns.Windows and ns.Windows.HasDocked() then ns.Windows.ShowMain() else help() end
    return
  end
  local cmd, rest = msg:match("^(%S+)%s*(.*)$")
  local c = cmd and commands[cmd:lower()]
  if not c then help(); return end
  local ok, err = pcall(c.fn, rest or "")
  if not ok then ns.Error(err) end
end

--- Public: a pack's subcommand, /hc <name> [args]. fn(rest) gets the text after the name. A name already taken
--- (by Hard Counters or another pack) is refused: returns false, reason.
function HC:RegisterSlash(name, fn, helpText, owner)
  if type(name) ~= "string" or not name:match("^%l[%l%d]*$") then return false, "name must be lowercase letters and digits" end
  if type(fn) ~= "function" then return false, "fn(rest) is required" end
  if commands[name] then return false, "/hc " .. name .. " is taken" end
  ns.AddSlash(name, fn, helpText, owner or "pack")
  return true
end

ns.AddSlash("report", function(rest)
  -- (0.5.0) the Problems & Feedback tab (UI/ReportTab.lua): a note, the boxes (name; class and addon list, ticked), the string
  ns.ShowReportBox({ addons = rest == "addons" })
end, L["the Problems & Feedback tab: a report to copy and paste for bug fixes, and where to send it and your "
  .. "feedback (your class and addon list are in it unless you untick them; your name only if you tick it)"])

ns.AddSlash("help", help)

SLASH_HARDCOUNTERS1 = "/hc"
SLASH_HARDCOUNTERS2 = "/hardcounters"
SlashCmdList.HARDCOUNTERS = ns.RunSlash
