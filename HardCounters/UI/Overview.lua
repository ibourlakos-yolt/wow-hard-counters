-- The Overview tab (0.4.0, the user: "a summary page for all of the entities of concern and their status given the
-- current user and account's choices ... one of the secondary tabs at the bottom"). Not the Overview of 0.2 to 0.3
-- (that one is the Boards tab now, UI/BoardsTab.lua). One page, read top to bottom, refreshed once a second while it
-- is on screen:
--   the head line   version and its channel (beta, release...), the character, the profile; What's new at its end
--   Needs a look    only what is true now, each with the one click that fixes it: no pack chosen, a pack waiting for a
--                   reload, tiles whose tracker is off, a board on the HUD but off screen or tiny, storage read-only,
--                   a pre-release build without Diagnostics
--   Packs, Trackers, Boards, Timeline, This session, History and storage, Diagnostics: a box each, a line per thing
--                   (a board each): its state, a value, and one control at the end of the line
-- (2026-12-18, Sword Coast step 7; the marks since the first look) On parchment, drawn with the kit. A state is a lamp and a word: lit is
-- on, hollow is off, the caution colour needs a look. One you can switch (a board's On HUD) is a tick box in an outline;
-- one you can only read has none. The control at the end of a line says what it is by its shape: a plate does
-- something here (Reload now, Reset position, Mark in timeline), an underlined name takes you to another tab.
-- Everything here is also somewhere else: this page only gathers it.
-- luacheck: no max line length (prose: one sentence, one string)
local ADDON, ns = ...

local HC, L, Wd, K = ns.HC, ns.L, ns.Widgets, ns.Kit
local format, floor, max = string.format, math.floor, math.max

local ID = "overview"
local GROUND = "parchment"                       -- (a page you read)
local ROW_H, MIN_W, MIN_H = 24, 600, 360
local LABEL_W, STATE_W = 190, 130
local content, ticker
local rows = {}
local contentH = MIN_H
local sizes, sizesAt = nil, 0

local function BM() return ns.BoardModel end
local function Bo() return ns.Boards end

---------------------------------------------------------------------------
-- Rows: a label, a state (a square and a word), a value, one control
---------------------------------------------------------------------------

local function stateTip(self)
  local e = self.entry
  if not e then return nil end
  if e.tip then return e.tip end
  return { title = e.label, kind = L["State"], state = format(L["Now: %s"], tostring(e.state)), on = e.on,
    text = L["It only says how things stand: nothing to click."] }
end

local function controlTip(self)
  local a = self.entry and self.entry.action
  if not a then return nil end
  return { title = a.text, kind = a.link and L["Link"] or nil, text = a.tip,
    click = a.link and L["Click: go to that tab."] or nil }
end

local refresh

local function newRow(i)
  local r = CreateFrame("Frame", nil, content.page)           -- (on the page: over the boxes it draws)
  r:SetHeight(ROW_H)
  local function text(role)
    local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    K.Face(fs, "body", GROUND)
    if role then fs:SetTextColor(K.Color(role, GROUND)) end
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
  end
  r.label = text()
  r.label:SetPoint("LEFT", r, "LEFT", 0, 0)
  r.label:SetWidth(LABEL_W)
  -- a state you can only read: the mark and the word, no outline; one you can switch has the outline
  r.state = K.Toggle(r, stateTip, nil, { width = STATE_W, ground = GROUND, readOnly = true, inside = "field" })
  r.state:SetPoint("LEFT", r, "LEFT", LABEL_W + 6, 0)
  r.switch = K.Toggle(r, stateTip, function(self)
    local e = self.entry
    if e and e.switch then e.switch(); refresh() end
  end, { width = STATE_W, ground = GROUND, inside = "field" })
  r.switch:SetPoint("LEFT", r, "LEFT", LABEL_W + 6, 0)
  r.value = text()
  local function act(self)
    local a = self.entry and self.entry.action
    if a then a.func(); refresh() end
  end
  r.btn = K.Action(r, "", controlTip, act, { ground = GROUND })
  r.btn:SetPoint("RIGHT", r, "RIGHT", 0, 0)
  r.link = K.Link(r, "", controlTip, act, { ground = GROUND })
  r.link:SetPoint("RIGHT", r, "RIGHT", -2, 0)
  r.rule = r:CreateTexture(nil, "ARTWORK")
  r.rule:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
  r.rule:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
  K.Hairline(r.rule)
  do
    local cr, cg, cb = K.Color("rule", GROUND)
    r.rule:SetColorTexture(cr, cg, cb, 0.3)
  end
  -- (D0) right-click anywhere on the row: its one control
  Wd.RightMenu(r, function(self)
    local a = self.entry and self.entry.action
    if not a then return nil end
    return { { text = self.label:GetText() or "", title = true }, { text = a.text or "", func = function() a.func(); refresh() end } }
  end)
  rows[i] = r
  return r
end
--- The page as a list of entries: { head = text } or { label, state, on, value, action = { text, func, tip, link (it goes to another tab) }, tip,
--- switch = func (the pill clicks) }.
local function entries()
  local out = {}
  local function head(text) out[#out + 1] = { head = text } end
  local function row(e) out[#out + 1] = e end
  local M = BM()

  -- warnings first: what needs a look, with the click that fixes it
  local warn = {}
  local P = ns.Packs
  local packs = P and P.List() or {}
  if P and not P.Chosen() then
    warn[#warn + 1] = { label = L["No packs chosen"], value = L["only gold and experience are counted"],
      action = { text = L["Packs"], link = true, func = function() ns.ShowPacks(true) end, tip = L["The Packs tab: tick the packs you want."] } }
  end
  for _, p in ipairs(packs) do
    if not p.builtin and not p.missing and p.enabled ~= p.loaded then
      warn[#warn + 1] = { label = format(L["%s waits for a reload"], L[p.title]), value = p.loaded and L["off after a reload"] or L["on after a reload"],
        action = { text = L["Reload now"], func = function() ns.wow.reload() end, tip = L["Reloads the interface (the same as /reload): a few seconds, nothing is lost."] } }
    end
  end
  local offTiles, offTrackers = 0, {}
  if M and ns.charSettings then
    for _, b in ipairs(M.Store().list) do
      for _, t in ipairs(b.tiles) do
        local r = t.kind == "reading" and ns.readings[t.reading]
        if r and r.tracker and not HC:IsTrackerOn(r.tracker) then
          offTiles = offTiles + 1
          offTrackers[r.tracker] = true
        end
      end
      local _, why = Bo().Status(b)
      if b.shown and (why == "offscreen" or why == "tiny") then
        warn[#warn + 1] = { label = format(L["%s may be lost"], b.name), value = why == "tiny" and L["very small"] or L["off the screen"],
          action = { text = L["Reset position"], func = function() Bo().ResetPosition(b) end, tip = L["Back to the centre of the screen at its normal size."] } }
      end
    end
  end
  if offTiles > 0 then
    warn[#warn + 1] = { label = format(L["%d tiles show nothing"], offTiles), value = L["their tracker is switched off"],
      action = { text = L["Turn them on"], func = function()
        for tid in pairs(offTrackers) do ns.ActivateTracker(tid, true) end
      end, tip = L["Switch those trackers back on, with daily history unless you chose otherwise."] } }
  end
  if ns.db and ns.db:IsReadOnly() then
    warn[#warn + 1] = { label = L["Storage is read-only"], value = L["nothing new is saved this session"],
      action = { text = L["Problems & Feedback"], link = true, func = function() if ns.ShowReportBox then ns.ShowReportBox() end end, tip = L["The Problems & Feedback tab: a report to paste in a bug report, and where to send it."] } }
  end
  local F = ns.FieldNotes
  if F and F.PreRelease() and not F.DiagnosticsLoaded() then
    warn[#warn + 1] = { label = L["A test version without Diagnostics"], value = L["reports say less than they could"],
      action = { text = L["Packs"], link = true, func = function() ns.ShowPacks(true) end, tip = L["Tick Diagnostics in the Packs tab: a bug report then carries the game's API checks."] } }
  end
  if #warn > 0 then
    head(L["Needs a look"] .. format(" (%d)", #warn))
    for _, w in ipairs(warn) do w.state, w.on = L["look"], "warn"; row(w) end
  end

  -- packs
  head(L["Packs"])
  for _, p in ipairs(packs) do
    local on = p.loaded and true or false
    row({ label = L[p.title], state = p.builtin and L["built in"] or (p.missing and L["can't load"] or (on and L["loaded"] or L["off"])),
      on = p.missing and "warn" or on,
      value = (#p.trackers > 0) and format(L["%d of %d trackers counting"], p.on, #p.trackers) or "" })
  end
  row({ label = L["Choose packs"], value = "", action = { text = L["Packs"], link = true, func = function() ns.ShowPacks(true) end, tip = L["The Packs tab: tick the packs you want."] } })

  -- trackers
  local ts = HC:Trackers()
  local on, hist = 0, 0
  for _, t in ipairs(ts) do
    if t.on then on = on + 1 end
    if t.on and t.history ~= "off" then hist = hist + 1 end
  end
  head(L["Trackers"])
  local bytes = sizes and sizes.total or nil
  row({ label = L["Counting"], state = format("%d / %d", on, #ts), on = on > 0,
    value = format(L["history kept by %d%s"], hist, bytes and format(L[", %s on disk"], ns.FormatKB and ns.FormatKB(bytes) or tostring(bytes)) or ""),
    action = { text = L["Explorer"], link = true, func = function() ns.ShowTrackers(true) end, tip = L["Every tracker in the Explorer: switch one, change its history, see its size."] } })

  -- boards
  head(L["Boards"])
  local list = (M and ns.charSettings) and M.Store().list or {}
  local shown, tiles = 0, 0
  for _, b in ipairs(list) do
    if b.shown then shown = shown + 1 end
    tiles = tiles + #b.tiles
  end
  row({ label = format(L["%d boards, %d tiles"], #list, tiles), state = format(L["%d on HUD"], shown), on = shown > 0,
    value = #list == 0 and L["none yet: New board... makes one"] or "",
    action = { text = #list == 0 and L["New board..."] or L["Boards"], link = #list > 0, func = function()
      if #list == 0 then Bo().OpenNewBoard() else ns.ShowBoards(true) end
    end, tip = #list == 0 and L["The New board dialog: ready-made, empty, or a copy."] or L["The Boards tab: every board with its tiles."] } })
  for _, b in ipairs(list) do
    local status = ns.BoardStatusText and (ns.BoardStatusText(b)) or ""
    status = status:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")     -- (its colours are the leather tabs': plain ink here)
    row({ label = "  " .. b.name, state = b.shown and L["On HUD"] or L["Only here"], on = b.shown and true or false,
      value = status .. "   " .. (Bo().ClockText(b) or ""),
      switch = function() b.shown = not b.shown; Bo().Refresh(b.id, true); if b.shown then Bo().Flash(b.id) end end,
      tip = { title = b.name, kind = L["Toggle"], state = b.shown and L["Now: on your HUD (your screen while you play)"] or L["Now: only here, in this window"], on = b.shown and true or false,
        text = L["A board counts either way: this only says whether it is on your screen."],
        click = b.shown and L["Click: keep it only here."] or L["Click: put it on your HUD."] } })
  end

  -- (HC-101 P4) the timeline: the dungeon run, the last line you drew, the bookmarks kept
  head(L["Timeline"])
  local sw = ns.Marks and ns.Marks.SpanWindow("run")
  local sum = ns.BookmarkSummary and ns.BookmarkSummary() or {}
  local limit = (ns.settings and ns.settings.maxBookmarks) or 500
  if sw then
    local going = sw.state == "running"
    row({ label = format(going and L["Run: %s"] or L["Last run: %s"], ns.Marks.RunName() or L["run"]),
      state = going and L["running"] or L["over"], on = going, value = ns.U.duration(ns.Win.Active(sw)) })
  else
    row({ label = L["No dungeon run yet"], state = L["none yet"], on = false, value = L["a dungeon's door starts one"] })
  end
  local drawn = ns.Marks and ns.Marks.LastDrawn()
  row({ label = L["Your last line"], value = drawn and ((drawn.name and (drawn.name .. "  ") or "") .. ns.wow.date("%Y-%m-%d %H:%M", drawn.t))
      or L["none yet"],
    action = { text = L["Mark in timeline"], func = function() if ns.DrawLine then ns.DrawLine() end end,
      tip = L["A line on your timeline, now: later, Keep from it to any other line as a bookmark."] } })
  -- (0.6) what the timeline reads by itself: its lines, and the spans found between them
  local clock = HC.Clock and HC:Clock()
  if clock and ns.Spans then
    local okC, n = pcall(ns.Spans.Counts)
    n = okC and n or {}
    row({ label = L["Read from your lines"],
      value = format(L["%d lines \194\183 %d sessions, %d dungeon runs, %d boss fights, %d levels"], clock.lines or 0,
        n.session or 0, n.run or 0, n.boss or 0, n.level or 0),
      action = { text = L["Recap"], func = function() if ns.ChatRecap then ns.ChatRecap("session") end end,
        tip = L["What this session has come to so far, in a few chat lines (/hc recap). The Timeline tab has every one."] } })
  end
  row({ label = L["Bookmarks kept"], value = format(L["%d (the newest %d are kept: Options, History)"], sum.kept or 0, limit),
    action = { text = L["Timeline"], link = true, func = function() if ns.ShowTimeline then ns.ShowTimeline(true) end end,
      tip = L["The Timeline tab: your lines and every bookmark, with its numbers."] } })

  -- this session
  head(L["This session"])
  local s = ns.Session and ns.Session()
  local active = s and ns.Win and ns.Win.Active and ns.Win.Active(s) or 0
  row({ label = L["Active since you logged in"], state = HC:IsActive() and L["active"] or L["away"], on = HC:IsActive(),
    value = ns.U.duration(active) })

  -- history and storage
  head(L["History and storage"])
  local st = ns.settings or {}
  local dsh = (ns.globalSettings and tonumber(ns.globalSettings.dayStartHour)) or 0
  row({ label = L["Days kept, day by day"], value = format(L["%d days for a tracker you didn't set"], ns.DefaultHistoryDays()) })
  row({ label = L["Hours and weeks (Detailed)"], value = format(L["%d hours, %s of weeks"], ns.HOUR_KEEP[st.hourKeep] and st.hourKeep or 48,
    ({ ["1y"] = L["one year"], ["2y"] = L["two years"], ["5y"] = L["five years"] })[st.weekKeep or "2y"] or "2y") })
  row({ label = L["The day ends at"], value = dsh == 0 and L["midnight (local time)"] or format("%02d:00", dsh) })
  row({ label = L["\"This week\" means"], value = st.weekGrain == "resetweek" and L["weekly reset to reset"] or L["Monday to Sunday"],
    action = { text = L["Options"], link = true, func = function() ns.OpenOptions() end, tip = L["The Options tab: what is kept and for how long."] } })

  -- diagnostics
  head(L["Diagnostics"])
  local diag = F and F.DiagnosticsLoaded()
  row({ label = L["Diagnostics pack"], state = diag and L["loaded"] or L["off"], on = diag and true or false,
    value = F and format(L["version channel: %s"], F.Channel()) or "" })
  local notes = F and F.List() or {}
  row({ label = L["Automatic field notes"], state = (F and F.Enabled()) and L["on"] or L["off"], on = F and F.Enabled() or false,
    value = format(L["%d noted"], #notes),
    action = { text = L["Problems & Feedback"], link = true, func = function() if ns.ShowReportBox then ns.ShowReportBox() end end,
      tip = L["The Problems & Feedback tab (/hc report): a text to paste in a bug report, and where to send it. It lists what it holds; nothing leaves your computer by itself."] } })
  return out
end

---------------------------------------------------------------------------
-- Drawing: a box per section (the page, immediate mode), its lines inside (retained rows)
---------------------------------------------------------------------------

function refresh()
  if not (content and content:IsShown() and content.page) then return end
  local now = ns.wow.time()
  if not sizes or now - sizesAt > 10 then                    -- db:Stats() is not free: every ten seconds
    local okS, _, total = pcall(ns.CounterSizes)
    sizes, sizesAt = { total = okS and type(total) == "table" and total.bytes or nil }, now
  end
  content.head:SetText(format(L["Hard Counters %s (%s)  \194\183  %s  \194\183  profile %s"], tostring(HC.VERSION),
    ns.FieldNotes and ns.FieldNotes.Channel() or "?", tostring(ns.charKey or "?"),
    ns.settingsDB and ns.settingsDB.GetCurrentProfile and ns.settingsDB:GetCurrentProfile() or "Default"))
  local M, page = K.M, content.page
  local w = content:GetWidth()
  if type(w) ~= "number" or w < MIN_W then w = MIN_W end
  local boxW = w - 2 * M.margin
  local list = entries()
  page:Begin()
  local y, nr, i = 30, 0, 1
  while i <= #list do
    local e = list[i]
    if e.head then
      -- the section's lines: up to the next head
      local n = 0
      while list[i + 1 + n] and not list[i + 1 + n].head do n = n + 1 end
      page:Box(M.margin, y, boxW, M.cap + n * ROW_H + 4, e.head:upper())
      y = y + M.cap
      for k = 1, n do
        local x = list[i + k]
        nr = nr + 1
        local r = rows[nr] or newRow(nr)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", content.page, "TOPLEFT", M.margin + M.pad, -y)
        r:SetWidth(boxW - 2 * M.pad)
        r.entry = x
        r.label:SetText(x.label or "")
        r.rule:SetShown(k < n)
        r.state:Hide()
        r.switch:Hide()
        r.value:ClearAllPoints()
        if x.state then
          local s = x.switch and r.switch or r.state
          s.entry = x
          s:SetState(x.state, x.on)
          s:Show()
          r.value:SetPoint("LEFT", s, "RIGHT", 8, 0)
        else
          r.value:SetPoint("LEFT", r.label, "RIGHT", 6, 0)
        end
        r.btn:Hide()
        r.link:Hide()
        local a = x.action
        local c = a and (a.link and r.link or r.btn) or nil
        if c then
          c.entry = x
          c:SetText(a.text)
          c:Show()
          r.value:SetPoint("RIGHT", c, "LEFT", -8, 0)
        else
          r.value:SetPoint("RIGHT", r, "RIGHT", 0, 0)
        end
        r.value:SetText(x.value or "")
        r:Show()
        y = y + ROW_H
      end
      y = y + 4 + M.gap
      i = i + 1 + n
    else
      i = i + 1                                              -- (a line before any head: not drawn)
    end
  end
  page:Finish()
  for k = nr + 1, #rows do rows[k]:Hide() end
  local h = max(MIN_H, floor(y + M.margin - M.gap))
  if h ~= contentH then
    contentH = h
    ns.Windows.Relayout(ID)
  end
end
ns.RefreshSummary = refresh

local function build(f)
  content = f
  if not K then Wd.NeedsRestart(f); return end
  f.page = K.Ground(f, GROUND)
  f.head = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  K.Face(f.head, "body", GROUND)
  f.head:SetTextColor(K.Color("faint", GROUND))
  f.head:SetJustifyH("LEFT")
  f.head:SetWordWrap(false)
  -- (2026-12-24) What's new has no row in the window's list of tabs: from the version it is one click away. At the end
  -- of the line, over the links of the lines below; the head line is cut before it
  f.news = K.Link(f.page, L["What's new"], { title = L["What's new"], kind = L["Link"],
    text = L["What changed in this version and the ones before it, newest first."], click = L["Click: go to that tab."] },
    function() if ns.ShowChangelog then ns.ShowChangelog(true) end end, { ground = GROUND })
  f.news:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(K.M.margin + K.M.pad + 2), -8)
  f.head:SetPoint("TOPLEFT", f, "TOPLEFT", K.M.margin + 2, -10)
  f.head:SetPoint("TOPRIGHT", f.news, "TOPLEFT", -8, -2)
  f:SetScript("OnSizeChanged", function() refresh() end)
end
ns.Windows.Register(ID, {
  title = L["Overview"], icon = "Interface\\Icons\\INV_Misc_Note_01", group = "top", order = 1,
  about = "Where everything stands for this character: packs, trackers, boards, bookmarks, history, warnings.",
  width = 720, height = 440, minWidth = MIN_W, minHeight = MIN_H,
  minSize = function() return MIN_W, contentH end,
  build = build,
  onShow = function()
    sizes = nil
    refresh()
    if ticker then ticker:Cancel() end
    ticker = C_Timer.NewTicker(1, refresh)
  end,
  onHide = function()
    if ticker then ticker:Cancel(); ticker = nil end
  end,
})

function ns.ShowOverview(show) ns.Windows.Show(ID, show) end
ns.OverviewEntries = entries                                     -- (tests)
ns.OverviewRows = rows
ns.AddSlash("overview", function() ns.ShowOverview() end, L["the Overview tab: where everything stands, and what needs a look"])

-- This tab's help and tour (UI/Help.lua): change them with the tab.
local _ = ns.Help and ns.Help.Register(ID, {
  what = "The Overview is one page on where everything stands for this character: your packs, the trackers counting, your boards and whether they are on your HUD, the timeline (the dungeon run, your last line, your bookmarks), this session, how much history is kept, and Diagnostics.",
  can = {
    "The top line says which version you run, which character this is and which profile. {What's new}, at its end, lists what changed in each version.",
    "Read {Needs a look} first: it appears only when something is off, each line with the click that fixes it.",
    "A small lamp tells each state: lit green is on, hollow is off, brass needs a look. A board's is a box to tick instead, because it is also its switch: click it to put that board on your HUD or take it off.",
    "An underlined name at the end of a line takes you to the tab where that is changed: {Packs}, {Explorer}, {Boards}, {Timeline}, {Options}. A filled button does the thing here: {Reload now}, {Reset position}, {Mark in timeline}.",
  },
  effect = "Nothing here works differently from the other tabs: this page only gathers what they say, so a quick look tells you whether Hard Counters is counting what you expect.",
  tour = {
    { title = "Needs a look", text = "When something is off (no packs chosen, a board lost off screen, tiles whose tracker is off) it is listed at the top, with the one click that fixes it." },
    { title = "Everything else, one line each", text = "Packs, trackers, boards, the timeline, this session, history and Diagnostics. The underlined name at the end of a line opens the tab where it is changed." },
  },
})
