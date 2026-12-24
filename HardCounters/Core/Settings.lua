-- Settings defaults (pure data). AceDB owns HardCountersSettings (UI/Options.lua); statistics never live there.
-- Modules read ns.settings at call time, because a profile switch replaces the table.
local ADDON, ns = ...

ns.SETTINGS_DEFAULTS = {
  profile = {
    weekGrain = "week",        -- "week" (ISO, Monday) or "resetweek"; the UI's default "this week" (decided 2026-11-14)
    maxBookmarks = 500,        -- bookmarks kept (HC-101 P4; maxRuns before); Options, History: 25 to 5000 (~3 KB each)
    -- (0.4.0, the user: "the aggregating policy of older counts: make it configurable") how long the fine grains are
    -- kept before only their roll-ups remain (months, years, lifetime are always kept); Options, History
    historyDays = 90,          -- days of daily totals for a tracker whose history goes on without a choice (14 before)
    hourKeep = 48,             -- hours of hourly totals (Detailed): 24, 48, 168 (a week) or 336
    weekKeep = "2y",           -- weekly totals (Detailed): "1y", "2y", "5y"
    -- the run panel's and the live number's settings: boards (v2 M5) read them once, to seed the Run and Pocket boards
    -- (UI/BoardModel.lua Seed); nothing writes them any more. The panels themselves were deleted (HC-24).
    runPanel = { shown = true, locked = false, scale = 1, headline = nil, compact = false, width = nil, height = nil },
    runPanelPos = nil,
    windows = nil,             -- per window: { pos, width, height, scale, locked, shown }; "_main" = shared frame (no size: it follows its tab)
    liveNumber = { shown = false, locked = false, scale = 1, view = nil },
    liveNumberPos = nil,
    ldb = true,                -- publish LibDataBroker objects (Titan Panel, ElvUI, ...)
    -- LibDBIcon's: hide, minimapPos (UI/Minimap.lua). Its own default angle is 225 for every addon, so an undragged
    -- button there hides under another (BugSack's, 2026-11-15); start somewhere quieter.
    minimap = { hide = false, minimapPos = 290 },
    autoBookmarks = true,      -- (HC-101 P4) a dungeon visit is kept as a bookmark as you leave (autoInstanceRuns before)
    -- (HC-101 P3) the timeline (Core/Marks.lua): keepFine, keepCoarse, keepDays (seconds the lines of each tier are
    -- kept; Options, History) have no default here: nil is Marks.KEEP's. lineGroups: { [group] = bool }, the groups of
    -- lines the Timeline tab's From and To offer (nil: Marks.GROUPS' own default)
    lineGroups = nil,
    boardMoveKey = "CTRL",     -- held over a locked board on the HUD: drag it. "SHIFT", "CTRL", "ALT" or "NONE"
    tabLabels = "both",       -- the Hard Counters window's list of tabs: "both" (icon and title), "title", "icon" (HC-69)
    fadeStrength = 70,        -- how see-through that window is while you move, percent, 10 to 90 (Win.FadeStrength)
    -- (2026-12-04) chat lines, Options, Chat (UI/Slash.lua): the login line "full" (version and news) or "news" (only
    -- when there is some); a dungeon's bookmark kept; first-time hints; the chat window (1 = the first; 2, the combat log, never)
    loginLine = "full",
    chatRuns = true,
    chatHints = true,
    chatFrame = 1,
  },
}

--- A plain copy of the defaults' profile (tests and the fallback when AceDB is missing).
function ns.DefaultProfile()
  return ns.U.deepcopy(ns.SETTINGS_DEFAULTS.profile)
end
