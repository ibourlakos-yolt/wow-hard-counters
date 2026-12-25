-- Options: AceDB profiles for settings and an AceConfig panel in the game's options (DESIGN §15 Q4).
-- v1 is toggles and a few choices (UI rule: simple on the surface, deep on demand). Ace types never leave this file.
local ADDON, ns = ...

local L = ns.L
local format = string.format
local optionGroups = {}   -- extra groups added by other UI files: ns.AddOptions(key, group or function() -> group)

function ns.AddOptions(key, group)
  optionGroups[key] = group
end

local function refresh()
  ns.settings = ns.settingsDB.profile
  if ns.OnSettingsChanged then ns.OnSettingsChanged() end
end

-- (HC-101 P3) the timeline's choices (pre-plan section 3) and their sizes: estimates per character until measured,
-- KB per bookmark and per day of each tier's lines (heavy play; a quiet day is far less)
local DAY = 86400
local BOOKMARK_CHOICES = { 25, 50, 100, 200, 300, 500, 750, 1000, 1500, 2000, 3000, 5000 }
local FINE_CHOICES = { 0, 3600, 3 * 3600, 6 * 3600, 12 * 3600, DAY, 2 * DAY, 3 * DAY, 7 * DAY, 14 * DAY }
local COARSE_CHOICES = { DAY, 2 * DAY, 3 * DAY, 5 * DAY, 7 * DAY, 10 * DAY, 14 * DAY, 21 * DAY, 30 * DAY, 60 * DAY, 90 * DAY }
local DAY_CHOICES = { 7 * DAY, 14 * DAY, 30 * DAY, 60 * DAY, 90 * DAY, 180 * DAY, 365 * DAY, 730 * DAY }
local KB = { bookmark = 4.5, fineDay = 160, coarseDay = 80, dayDay = 3 }   -- (0.6: a bookmark keeps its pace and census; snapshots ride with the fine tier)
local WARN_KB = 5 * 1024

local function sizeText(kb)
  if kb >= 1024 then return format(L["%.1f MB"], kb / 1024) end
  return format(L["%d KB"], math.floor(kb + 0.5))
end

local function sized(choices, textFn, kbFn)
  local v = {}
  for _, c in ipairs(choices) do v[c] = format("%s  (%s)", textFn(c), sizeText(kbFn(c))) end
  return v
end

local function daysText(sec)
  local d = math.floor(sec / DAY + 0.5)
  return d == 1 and L["1 day"] or format(L["%d days"], d)
end

local function fineText(sec)
  if sec == 0 then return L["the latest fight only"] end
  if sec < DAY then return format(L["%d h"], math.floor(sec / 3600 + 0.5)) end
  return daysText(sec)
end

--- Set one tier's age; the tiers nest (fine <= coarse <= days): one raised past the next raises that one to its
--- nearest choice, one lowered under the one before lowers that one.
local function setKeep(key, v)
  local s = ns.settings
  s[key] = v
  local function atLeast(choices, x)
    for _, c in ipairs(choices) do if c >= x then return c end end
    return choices[#choices]
  end
  local function atMost(choices, x)
    local best = choices[1]
    for _, c in ipairs(choices) do if c <= x then best = c end end
    return best
  end
  local f = s.keepFine or ns.Marks.KEEP.fine
  local c = s.keepCoarse or ns.Marks.KEEP.coarse
  local d = s.keepDays or ns.Marks.KEEP.days
  if key == "keepFine" and f > c then c = atLeast(COARSE_CHOICES, f); s.keepCoarse = c end
  if (key == "keepFine" or key == "keepCoarse") and c > d then s.keepDays = atLeast(DAY_CHOICES, c) end
  if key == "keepDays" and d < c then c = atMost(COARSE_CHOICES, d); s.keepCoarse = c end
  if (key == "keepDays" or key == "keepCoarse") and c < f then s.keepFine = atMost(FINE_CHOICES, c) end
end

--- (0.7.3) The choices of "Auction prices from": all of them blended (with the ones it finds now), each source by its
--- order, None. Returns { [key] = text } and the keys in order; asked each time the panel is drawn, so an addon loaded
--- since shows. A chosen source whose pack isn't loaded is listed by its key: the choice is still the player's.
--- Nothing at all while the price service is missing (the select is hidden then, below).
local function priceChoices()
  if not (ns.PriceChoice and ns.HC.PriceSources) then return {}, {} end
  local text, keys, found = {}, { "auto" }, {}
  for _, src in ipairs(ns.HC:PriceSources()) do
    keys[#keys + 1] = src.key
    text[src.key] = src.available and src.title or format(L["%s (not loaded)"], src.title)
    if src.available then found[#found + 1] = src.title end
  end
  text.auto = #found > 0 and format(L["All you run, blended (now: %s)"], table.concat(found, " + "))
    or L["All you run, blended (none found)"]
  text.none = L["None: vendor prices only"]
  local chosen = ns.PriceChoice()
  if not text[chosen] then
    keys[#keys + 1] = chosen
    text[chosen] = format(L["%s (not loaded)"], chosen)
  end
  keys[#keys + 1] = "none"
  return text, keys
end

local function options()
  local s = function() return ns.settings end
  local args = {
    general = {
      type = "group", name = L["General"], order = 1, inline = true,
      args = {
        weekGrain = {
          type = "select", order = 1, name = L["\"This week\" means"],
          values = { week = L["Monday to Sunday (ISO week)"], resetweek = L["Weekly reset to reset"] },
          get = function() return s().weekGrain end,
          set = function(_, v) s().weekGrain = v; refresh() end,
        },
        ldb = {
          type = "toggle", order = 2, name = L["Data broker feed"], width = "full",
          desc = L["Show Hard Counters in Titan Panel, ElvUI and other data broker displays (needs /reload to remove)."],
          get = function() return s().ldb end,
          set = function(_, v) s().ldb = v; refresh() end,
        },
        autoBookmarks = {
          type = "toggle", order = 3, name = L["Bookmark dungeons by themselves"], width = "full",
          desc = L["Leaving a dungeon keeps the span between its doors as a bookmark, named after it, on the Timeline "
            .. "tab (5 active minutes or more). Off: its lines are still there, to pick and Keep by hand."],
          get = function() return s().autoBookmarks ~= false end,
          set = function(_, v) s().autoBookmarks = v and true or false end,
        },
        priceSource = {
          type = "select", order = 4, name = L["Auction prices from"], width = "double",
          desc = L["Where AH value, Loot value and Take get an item's auction price: the auction addons you already run. "
            .. "With several, their prices are blended and the freshest counts most. "
            .. "Hard Counters scans nothing itself. An item keeps the price it had when you looted it."],
          -- Core/Prices.lua came with 0.7.3, and a new file is read only at a full start of the game: after the update
          -- and a /reload the price service is missing until then, so there is nothing to choose
          hidden = function() return ns.HC.PriceSources == nil end,
          values = function() return (priceChoices()) end,
          sorting = function() return (select(2, priceChoices())) end,
          get = function() return ns.PriceChoice and ns.PriceChoice() or "auto" end,
          set = function(_, v)
            if ns.PriceChoice and ns.HC.SetPriceSource and v ~= ns.PriceChoice() then ns.HC:SetPriceSource(v) end
          end,
        },
      },
    },
    -- luacheck: push no max line length
    -- (0.4.0, the user: how generous the run history can be, and "the aggregating policy of older counts: make them
    -- configurable") how much is kept, and for how long before only the roll-ups remain
    history = {
      type = "group", name = L["History"], order = 2, inline = true,
      args = {
        maxBookmarks = {
          type = "select", order = 1, name = L["Bookmarks kept"],
          desc = L["The newest bookmarks kept on the Timeline tab; older ones are dropped. About 4.5 KB each. Lowering it drops the oldest when the next one is kept."],
          values = function() return sized(BOOKMARK_CHOICES, function(n) return tostring(n) end, function(n) return n * KB.bookmark end) end,
          sorting = BOOKMARK_CHOICES,
          get = function() return s().maxBookmarks or 500 end,
          set = function(_, v) s().maxBookmarks = v end,
        },
        -- (HC-101 P3, pre-plan section 3) the timeline's tiers: how long its lines are kept. They nest: fine <= coarse <= days
        keepFine = {
          type = "select", order = 10, name = L["Combat lines kept"],
          desc = L["Every fight's start and end. Older ones fold into the next line kept, so a bookmark or a span over them still sums the same; only picking them as From or To goes. The latest fight is always kept. Sizes are estimates for a day of heavy play."],
          values = function() return sized(FINE_CHOICES, fineText, function(sec) return sec / 86400 * KB.fineDay end) end,
          sorting = FINE_CHOICES,
          get = function() return ns.Marks.Keep().fine end,
          set = function(_, v) setKeep("keepFine", v) end,
        },
        keepCoarse = {
          type = "select", order = 11, name = L["Other lines kept"],
          desc = L["Logins, a dungeon's doors, level ups, bosses, groups, quests, boards' pauses and your own lines. Raising it past Day lines raises those too; a line a board or a bookmark needs is kept whatever this says."],
          values = function() return sized(COARSE_CHOICES, daysText, function(sec) return sec / 86400 * KB.coarseDay end) end,
          sorting = COARSE_CHOICES,
          get = function() return ns.Marks.Keep().coarse end,
          set = function(_, v) setKeep("keepCoarse", v) end,
        },
        keepDays = {
          type = "select", order = 12, name = L["Day lines and notes kept"],
          desc = L["Midnight, the weekly reset, and the notes (an update, a tracker turned on or off). After that, the months and years of your trackers' history answer."],
          values = function() return sized(DAY_CHOICES, daysText, function(sec) return sec / 86400 * KB.dayDay end) end,
          sorting = DAY_CHOICES,
          get = function() return ns.Marks.Keep().days end,
          set = function(_, v) setKeep("keepDays", v) end,
        },
        keepTotal = {
          type = "description", order = 13, width = "full", fontSize = "small",
          name = function()
            local k, n = ns.Marks.Keep(), s().maxBookmarks or 500
            local total = k.fine / 86400 * KB.fineDay + k.coarse / 86400 * KB.coarseDay + k.days / 86400 * KB.dayDay + n * KB.bookmark
            local text = format(L["All of it: about %s per character you play (estimates)."], sizeText(total))
            if total > WARN_KB then
              text = text .. " |cffff6060" .. L["Over about 5 MB, logging in and /reload get slower: the game reads and writes the whole file."] .. "|r"
            end
            return text
          end,
        },
        lineGroups = {
          type = "multiselect", order = 14, name = L["Lines offered in From and To"], width = "full",
          desc = L["Which kinds of lines the Timeline tab's From and To list. A hidden kind is still drawn and counted; only the pickers leave it out. Their menu's Lines shown changes the same setting."],
          values = function()
            local v = {}
            for _, g in ipairs(ns.Marks.GROUPS) do v[g.key] = ns.TimelineGroupTitle and ns.TimelineGroupTitle(g.key) or g.key end
            return v
          end,
          get = function(_, key) return ns.Marks.GroupOn(key) end,
          set = function(_, key, v) ns.Marks.SetGroupOn(key, v) end,
        },
        -- (0.6, DESIGN §24.1) the timeline's parameters (Marks.PARAMS) and what is kept by itself
        tickEvery = {
          type = "select", order = 15, name = L["Snapshot every"],
          desc = L["After this much active play with no line drawn, the timeline draws a snapshot by itself, so a long quiet stretch still has points inside it: a recap's Pace bars read them. Snapshots are kept as long as combat lines. Never: a stretch with no fight, door or line of yours is one flat sum."],
          values = { [0] = L["Never"], [300] = L["5 minutes"], [600] = L["10 minutes"], [900] = L["15 minutes"], [1800] = L["30 minutes"], [3600] = L["1 hour"] },
          sorting = { 0, 300, 600, 900, 1800, 3600 },
          get = function() return ns.Marks.Param("tickEvery") end,
          set = function(_, v) ns.Marks.SetParam("tickEvery", v) end,
        },
        sessionJoin = {
          type = "select", order = 16, name = L["A relog within"],
          desc = L["Logging out and back in within this time counts as the same session on the Timeline tab (a disconnect, a relog to fix the interface). Never: every login is its own session."],
          values = { [0] = L["Never"], [120] = L["2 minutes"], [300] = L["5 minutes"], [900] = L["15 minutes"], [1800] = L["30 minutes"], [3600] = L["1 hour"] },
          sorting = { 0, 120, 300, 900, 1800, 3600 },
          get = function() return ns.Marks.Param("sessionJoin") end,
          set = function(_, v) ns.Marks.SetParam("sessionJoin", v); if ns.RefreshTimeline then ns.RefreshTimeline() end end,
        },
        bookmarkMinActive = {
          type = "select", order = 17, name = L["Worth a bookmark after"],
          desc = L["A dungeon visit, a session or a board's Reset is kept by itself only with at least this much active play. Shorter ones stay on the timeline as lines, to pick and Keep by hand."],
          values = { [60] = L["1 minute"], [120] = L["2 minutes"], [300] = L["5 minutes"], [600] = L["10 minutes"], [900] = L["15 minutes"], [1800] = L["30 minutes"] },
          sorting = { 60, 120, 300, 600, 900, 1800 },
          get = function() return ns.Marks.Param("bookmarkMinActive") end,
          set = function(_, v) ns.Marks.SetParam("bookmarkMinActive", v) end,
        },
        autoKeepSession = {
          type = "toggle", order = 18, name = L["Bookmark every session by itself"], width = "full",
          desc = L["At your next login, the session before it is kept as a bookmark. Off: your sessions are still listed on the Timeline tab for as long as their lines are kept."],
          get = function() return ns.Marks.AutoKeep("session") end,
          set = function(_, v) ns.Marks.SetAutoKeep("session", v) end,
        },
        autoKeepBoss = {
          type = "toggle", order = 19, name = L["Bookmark every boss kill by itself"], width = "full",
          desc = L["A boss fight you win is kept as a bookmark as it ends. Fights you lose stay on the timeline as lines."],
          get = function() return ns.Marks.AutoKeep("boss") end,
          set = function(_, v) ns.Marks.SetAutoKeep("boss", v) end,
        },
        historyDays = {
          type = "select", order = 2, name = L["Days kept, day by day"],
          desc = L["When a tracker's history goes on without your choice of days (a tile placed, Keep history), it keeps this many days of daily totals. Older days still count in their month, year and lifetime totals. A tracker's own choice (History..., Advanced) wins."],
          values = { [14] = L["14 days"], [30] = L["30 days"], [90] = L["90 days"], [365] = L["365 days"] },
          sorting = { 14, 30, 90, 365 },
          get = function() return ns.DefaultHistoryDays() end,
          set = function(_, v) s().historyDays = v; if ns.Reconcile then ns.Reconcile() end end,
        },
        hourKeep = {
          type = "select", order = 3, name = L["Hours kept, hour by hour (Detailed)"],
          desc = L["A tracker with Detailed history keeps its hourly totals this long; older hours count in their day."],
          values = { [24] = L["24 hours"], [48] = L["48 hours"], [168] = L["a week"], [336] = L["two weeks"] },
          sorting = { 24, 48, 168, 336 },
          get = function() return ns.HOUR_KEEP[s().hourKeep] and s().hourKeep or 48 end,
          set = function(_, v) s().hourKeep = v; if ns.Reconcile then ns.Reconcile() end end,
        },
        weekKeep = {
          type = "select", order = 4, name = L["Weeks kept, week by week (Detailed)"],
          desc = L["A tracker with Detailed history keeps its weekly totals this long; older weeks count in their month and year."],
          values = { ["1y"] = L["one year"], ["2y"] = L["two years"], ["5y"] = L["five years"] },
          sorting = { "1y", "2y", "5y" },
          get = function() return ns.WEEK_KEEP[s().weekKeep] and s().weekKeep or "2y" end,
          set = function(_, v) s().weekKeep = v; if ns.Reconcile then ns.Reconcile() end end,
        },
        dayStart = {
          type = "select", order = 5, name = L["The day ends at"], width = "double",
          desc = L["When \"today\" turns into yesterday, in your computer's local time. Midnight by default; a night player may prefer 4:00 or 6:00. For the whole account; it takes effect at the next /reload or login, and days already kept stay as they were counted."],
          values = function()
            local v = {}
            for h = 0, 23 do v[h] = h == 0 and L["Midnight (local time)"] or format("%02d:00", h) end
            return v
          end,
          sorting = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23 },
          get = function() return (ns.globalSettings and tonumber(ns.globalSettings.dayStartHour)) or 0 end,
          set = function(_, v)
            if not ns.globalSettings then return end
            ns.globalSettings.dayStartHour = v ~= 0 and v or nil
            if ns.Print then ns.Print(L["The day now ends at %s, from the next /reload or login."], v == 0 and L["midnight"] or format("%02d:00", v)) end
          end,
        },
      },
    },
    -- (2026-12-04, the user: "informed and not spammed") what Hard Counters says in chat by itself. Replies to your
    -- commands and clicks, and the warning that history can't be saved, are never switched off (UI/Slash.lua).
    chat = {
      type = "group", name = L["Chat"], order = 80, inline = true,
      args = {
        loginLine = {
          type = "select", order = 1, name = L["Login line"],
          desc = L["One line at login: the version, then any news (a pack loaded, new trackers). \"Only news\" stays quiet when there is none. An update is always news."],
          values = { full = L["Version and news"], news = L["Only news"] },
          sorting = { "full", "news" },
          get = function() return s().loginLine == "news" and "news" or "full" end,
          set = function(_, v) s().loginLine = v end,
        },
        chatFrame = {
          type = "select", order = 2, name = L["Chat window"],
          desc = L["Where Hard Counters writes: replies to /hc too. A window you close later sends it back to the first one."],
          values = function() return ns.ChatFrameChoices and ns.ChatFrameChoices() or { [1] = L["General"] } end,
          get = function()
            local n = tonumber(s().chatFrame) or 1
            local c = ns.ChatFrameChoices and ns.ChatFrameChoices() or {}
            return c[n] and n or 1
          end,
          set = function(_, v) s().chatFrame = v end,
        },
        chatRuns = {
          type = "toggle", order = 3, name = L["Say when a dungeon is bookmarked"], width = "full",
          desc = L["Leaving a dungeon keeps it as a bookmark on the Timeline tab; one line says so, with its active time."],
          disabled = function() return s().autoBookmarks == false end,
          get = function() return s().chatRuns ~= false end,
          set = function(_, v) s().chatRuns = v and true or false end,
        },
        chatHints = {
          type = "toggle", order = 4, name = L["First-time hints"], width = "full",
          desc = L["The first time you do something new (a board made, a tile placed, history switched on), one line says what it means. Each hint comes once, for the whole account."],
          get = function() return s().chatHints ~= false end,
          set = function(_, v) s().chatHints = v and true or false end,
        },
        resetHints = {
          type = "execute", order = 5, name = L["Show hints again"],
          desc = L["Every first-time hint comes once more."],
          disabled = function() return s().chatHints == false end,
          func = function()
            if ns.ResetHints then ns.ResetHints() end
            if ns.Print then ns.Print(L["Hints come again, each once."]) end
          end,
        },
      },
    },
    diagnostics = {
      type = "group", name = L["Diagnostics"], order = 3, inline = true,
      args = {
        fieldNotes = {
          type = "toggle", order = 1, name = L["Automatic field notes"], width = "full",
          desc = L["At a login, a reload, entering or leaving an instance, a level gained, an error and a logout, Hard Counters notes the moment with a few counts (errors, trackers on, boards on the HUD; never a value or a name). The last 40 go into /hc report. On by default for test versions (alpha, beta) and with Diagnostics loaded."],
          get = function() return ns.FieldNotes and ns.FieldNotes.Enabled() or false end,
          set = function(_, v) if ns.FieldNotes then ns.FieldNotes.SetEnabled(v) end end,
        },
      },
    },
    -- luacheck: pop
  }
  -- (0.4.0) three tabs, the same in the Options tab of the Hard Counters window and in the game's AddOns options:
  -- General (the groups every UI file adds: boards, the window, the minimap button), History, Profiles
  local general = { general = args.general, chat = args.chat, diagnostics = args.diagnostics }
  local order = 10
  local keys = {}
  for key in pairs(optionGroups) do keys[#keys + 1] = key end
  table.sort(keys)                                            -- (a stable order: pairs() has none)
  for _, key in ipairs(keys) do
    local group = optionGroups[key]
    if type(group) == "function" then group = group() end   -- built at each open (e.g. the list of windows)
    group.order = group.order or order
    order = order + 1
    general[key] = group
  end
  args.diagnostics.order = 90
  -- (HC-101 P3) the timeline's own group under History: the bookmarks kept, how long its lines are kept, the lines
  -- From and To offer
  local timeline = { type = "group", name = L["Timeline"], order = 3, inline = true, args = {} }
  for _, k in ipairs({ "maxBookmarks", "keepFine", "keepCoarse", "keepDays", "keepTotal", "lineGroups", "tickEvery",
      "sessionJoin", "bookmarkMinActive", "autoKeepSession", "autoKeepBoss" }) do
    timeline.args[k] = args.history.args[k]
    args.history.args[k] = nil
  end
  local tabs = {
    main = { type = "group", name = L["General"], order = 1, args = general },
    history = { type = "group", name = L["History"], order = 2, args = { history = args.history, timeline = timeline } },
  }
  local AceDBOptions = LibStub and LibStub("AceDBOptions-3.0", true)
  if AceDBOptions and ns.settingsDB then
    tabs.profiles = AceDBOptions:GetOptionsTable(ns.settingsDB)
    tabs.profiles.order, tabs.profiles.name = 3, L["Profiles"]
  end
  return { type = "group", name = L["Hard Counters"], childGroups = "tab", args = tabs }
end
ns.OptionsTable = options                                        -- (tests)

function ns.InitSettings()
  local AceDB = LibStub("AceDB-3.0", true)
  if not AceDB then
    ns.settings = ns.DefaultProfile()
    ns.charSettings, ns.globalSettings, ns.allCharSettings, ns.charKey = {}, {}, {}, "?"
    return
  end
  ns.settingsDB = AceDB:New("HardCountersSettings", ns.SETTINGS_DEFAULTS, true)
  ns.settings = ns.settingsDB.profile
  -- (HC-74) boards are the character's own: AceDB's per-character table ("Name - Realm"), every character's
  -- (for copying a board from another one) and the account's (one-time notes)
  ns.charSettings = ns.settingsDB.char
  ns.globalSettings = ns.settingsDB.global
  ns.allCharSettings = ns.settingsDB.sv.char or {}
  ns.charKey = ns.settingsDB.keys and ns.settingsDB.keys.char or "?"
  ns.settingsDB.RegisterCallback(ns, "OnProfileChanged", refresh)
  ns.settingsDB.RegisterCallback(ns, "OnProfileCopied", refresh)
  ns.settingsDB.RegisterCallback(ns, "OnProfileReset", refresh)

  local AceConfig = LibStub("AceConfig-3.0", true)
  local AceConfigDialog = LibStub("AceConfigDialog-3.0", true)
  if AceConfig and AceConfigDialog then
    AceConfig:RegisterOptionsTable(ADDON, options)
    AceConfigDialog:AddToBlizOptions(ADDON, L["Hard Counters"])   -- (Profiles is one of its tabs since 0.4.0)
  end
end

--- The options: the Options tab of the Hard Counters window (0.4.0, the user: "it should no longer be displayed in a
--- separate window"; UI/OptionsTab.lua). Before the window exists (a load error), AceConfig's own window. The same
--- panel is also listed in the game's options under AddOns.
function ns.OpenOptions()
  if ns.ShowOptionsTab and ns.ShowOptionsTab(true) then return end
  local AceConfigDialog = LibStub("AceConfigDialog-3.0", true)
  if AceConfigDialog then AceConfigDialog:Open(ADDON) end
end

ns.AddSlash("options", function() ns.OpenOptions() end, L["the Options tab: every setting"])
