-- The Problems & Feedback tab, first called Report a problem (0.5.0, DESIGN §17.16 F1; the user, 2026-11-28: "Detach report material (content and
-- actions) from diagnostics. Create a secondary tab that handles report stuff; this should be enabled by default for
-- all releases regardless of diagnostics pack status ... Eliminate the separate panel with the garbled report text,
-- it should just appear in the new view"). A tab at the foot of the list, after the Guide and before Diagnostics, always there.
-- (The user, 2026-11-28, with the feedback site: "rephrase/reframe the report a problem view to Problems & Feedback".)
--   top     the intro, then the feedback site's address in a box to copy and Select link (addons can't open a browser)
--   left    what went wrong (an optional line, carried as body.note), the three ticks, what is in it, and with
--           Diagnostics loaded its helpers (run the checks, mark the log) and its console; without it, the Packs tab
--   right   the report to copy: read-only (typing puts it back), all selected on show and after every rebuild
--   bottom  Select all, the Ctrl+C hint, the size, "Shortened to fit" when the report was cut
-- (2026-12-08, the user: the playtest quests are "part of the problems and feedback tab": "call the player to
-- participate to something more playful and give them the option to tap a button for the quests") The tab has two
-- faces. The report (above) carries one line that calls to the quests, and a Quests button; the quests' face is
-- UI/Quests.lua's panel over the whole tab, with Back to the report. The tab comes back on the face it was left on;
-- /hc report asks for the report, /hc quests for the quests. While a quest is accepted the line names it and the
-- tab's icon is the game's yellow "?".
-- The ticks start as they always did at each show (class and addon list on, name and realm off; the user,
-- 2026-11-25) and are never saved. The note lasts until the next reload, never saved either. The text is
-- ns.BuildReport's (Core/Report.lua); Diagnostics' helpers come through the bridge (ns.reportTools,
-- Core/DiagBridge.lua). ns.ShowReportBox(opts) opens the tab: /hc report, the Overview, Diagnostics' Report button.
local ADDON, ns = ...

local L, Wd, K = ns.L, ns.Widgets, ns.Kit
local format, max = string.format, math.max

local ID = "report"
local GROUND = "parchment"                       -- (Sword Coast: a page you read and fill in)
local PAD, LEFT_W, GAP, MIN_W, MIN_H = 12, 250, 14, 600, 450
local OPTS = { "class", "addons", "name" }
local LETTER, QUEST_MARK = "Interface\\Icons\\INV_Letter_15", "Interface\\GossipFrame\\ActiveQuestIcon"
local content
local note = ""             -- the player's note: kept until the next reload, never saved
local pending, shows = nil, 0
local face, wanted = "report", nil      -- the face on screen; the one the next show was asked for
local showFace

--- The ticks at a show: class and the addon list on, the name off. opts can only tick more (a caller can't untick
--- what the player is shown ticked).
local function defaults(opts)
  local o = { class = true, addons = true }
  if type(opts) == "table" then
    for _, k in ipairs(OPTS) do if opts[k] then o[k] = true end end
  end
  return o
end

local function selectAll()
  if not content then return end
  content.edit:SetFocus()
  content.edit:HighlightText()
end

--- The line that calls to the quests, and the tab's icon: a "!" and an invitation, or the quests being turned in
--- and a "?" on the tab (so a player with a quest open sees it from any tab).
local function questCall()
  local Q = ns.Quests
  local dormant = ns.IsDormant("quests")                             -- (HC-103) no call, no button, no "?"
  local accepted = (Q and not dormant) and Q.Accepted() or {}
  local def = ns.Windows.Def(ID)
  local icon = #accepted > 0 and QUEST_MARK or LETTER
  if def and def.icon ~= icon then
    def.icon = icon
    ns.Windows.RefreshTabs()
  end
  local f = content
  if not (f and f.questCall) then return end
  f.questCall:SetShown(not dormant)
  f.questBtn:SetShown(not dormant)
  if dormant then return end
  local mark = K.Code("name", GROUND)             -- (the quest giver's "!" and "?", in the paper's name colour)
  if #accepted == 0 then
    f.questCall:SetText(mark .. "!|r  " .. L["Nothing broke? Take a playtest quest: play a bit, send the report, earn a place in the Hall."])
  else
    local ids = {}
    for i, e in ipairs(accepted) do ids[i] = e.id end
    local names = #accepted == 1 and Q.AcceptedNames() or table.concat(ids, ", ")
    f.questCall:SetText(mark .. "?|r  " .. format(L["Turning in %s: the report below names it."], names))
  end
end
ns.RefreshQuestCall = questCall                                    -- (the quests' face, after Accept and I sent it)

--- Build the report again from the ticks and the note, and select it.
local function rebuild()
  local f = content
  if not (f and f.opts) then return end
  questCall()
  f.opts.note = note ~= "" and note or nil
  local ok, str, body = pcall(ns.BuildReport, f.opts)
  if not ok then
    ns.Error(str)
    str, body = "", nil
    f.summary:SetText(L["could not build the report (see BugSack)"])
  else
    f.summary:SetText(L["What is in it:"] .. "\n- " .. table.concat(ns.ReportSummary(body), "\n- "))
  end
  for _, k in ipairs(OPTS) do f.checks[k]:SetChecked(f.opts[k] and true or false) end
  f.body, f.text = body, str
  f.edit:SetText(str)
  f.size:SetText(format(L["%s characters"], ns.U.number(#str, 0)))
  f.short:SetShown(body and body.truncated and true or false)
  local tools = ns.reportTools
  f.diagOn:SetShown(tools ~= nil)
  f.diagOff:SetShown(tools == nil)
  selectAll()
end
ns.RebuildReport = rebuild                                         -- (tests)

-- the note leaves its box (Enter, a click elsewhere, the tab closing): keep it, rebuild if it changed
local function commitNote()
  if not content then return end
  local t = content.noteBox:GetText() or ""
  if t == note then return end
  note = t
  if content:IsShown() then rebuild() end
end

-- a right-click menu opens where the pointer is, not under the whole text box
local function cursorAnchor(f)
  local a = f.cursor
  if not a then
    a = CreateFrame("Frame", nil, f)
    a:SetSize(1, 1)
    f.cursor = a
  end
  local x, y = 0, 0
  if GetCursorPosition then x, y = GetCursorPosition() end
  local s = UIParent:GetEffectiveScale()
  if type(s) ~= "number" or s <= 0 then s = 1 end
  a:ClearAllPoints()
  a:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (x or 0) / s, (y or 0) / s)
  return a
end

local function textWidth(f)
  local w = f:GetWidth()
  if type(w) ~= "number" then w = MIN_W end
  return max(w - (PAD + LEFT_W + GAP) - 40, 200)
end

-- what each tick is for (a tick had no tooltip before the kit: every control has one now)
local TICK_TIP = {
  class = "Your class is in the report: a check's result means one thing on a mage and another on a warrior. It names no one.",
  addons = "Your list of addons is in the report: a clash with another addon can only be found with it. It names no one.",
  name = "Your character's name and realm are in the report. Off unless you tick it: on GitHub a report is public.",
}

--- The report's face, drawn with the Sword Coast kit on parchment (2026-12-18): a page you read and fill in.
local function build(f)
  content = f
  if not K then Wd.NeedsRestart(f); return end
  f.opts, f.checks = defaults(), {}
  -- the two faces: the report's widgets live on p, the quests' panel on its own frame (built when first asked for)
  local p = CreateFrame("Frame", nil, f)
  p:SetAllPoints(f)
  f.reportFace = p
  f.questsFace = CreateFrame("Frame", nil, f)
  f.questsFace:SetAllPoints(f)
  f.questsFace:Hide()
  K.Ground(p, GROUND)
  local function text(style, role)
    local fs = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    K.Face(fs, style, GROUND)
    fs:SetJustifyH("LEFT")
    if role then fs:SetTextColor(K.Color(role, GROUND)) end
    return fs
  end

  f.intro = text("body")
  f.intro:SetPoint("TOPLEFT", PAD, -10)
  f.intro:SetPoint("TOPRIGHT", -PAD, -10)
  f.intro:SetText(L["Something broke, or something felt off? Tell us: both help. Hard Counters sends nothing: you copy "
    .. "the report below and paste it yourself, and on GitHub it is public. Your class and your list of addons are in "
    .. "it unless you untick them; your character's name and realm only if you tick that box."])

  -- the feedback site: its address in a field to copy (typing puts it back), and a button that selects it
  f.siteLabel = text("body")
  f.siteLabel:SetPoint("TOPLEFT", f.intro, "BOTTOMLEFT", 0, -14)
  f.siteLabel:SetText(L["Send it, and your feedback, to:"])
  local siteTip = function() return { title = L["The feedback site"],
    text = L["Ctrl+C copies the address; paste it in your browser. There: Check a report shows what yours holds "
      .. "before you post it and opens the bug form, Tell us how it feels asks eight short questions (no report "
      .. "needed), and Send diagnostics is for a check we asked you to run."] } end
  local sb = K.Field(p, siteTip, { width = 300, ground = GROUND })
  sb:SetPoint("LEFT", f.siteLabel, "RIGHT", 12, 0)
  sb:SetText(ns.FEEDBACK_SITE)
  local function selectSite()
    sb:SetFocus()
    sb:HighlightText()
  end
  sb:OnFocus(function(self) self:HighlightText() end)
  sb:SetScript("OnMouseUp", function(self) self:HighlightText() end)
  sb:SetScript("OnTextChanged", function(self, userInput)
    if userInput then self:SetText(ns.FEEDBACK_SITE); self:HighlightText() end
  end)
  f.siteBox = sb
  f.siteBtn = K.Action(p, L["Select link"], siteTip, selectSite, { width = 100, ground = GROUND })
  f.siteBtn:SetPoint("LEFT", sb, "RIGHT", 8, 0)

  -- the call to the playtest quests: one line and a link, never more (this tab's first job is a player with
  -- a problem: nothing here may come between them and the report)
  f.questCall = text("body")
  f.questCall:SetPoint("TOPLEFT", f.siteLabel, "BOTTOMLEFT", 0, -16)
  f.questBtn = K.Link(p, L["Quests"], function() return { title = L["Playtest quests"],
    text = L["Short things to play that we can't check by ourselves: a mount we don't have, a class we don't play. "
      .. "Accept one, play it, and your report says which quest it is for. Reports that teach us something earn "
      .. "points in the Hall of supporters on the feedback site."],
    click = L["Click: the quest log, the other face of this tab."] } end,
    function() showFace("quests") end, { ground = GROUND })
  f.questBtn:SetPoint("LEFT", f.questCall, "RIGHT", 10, 0)

  -- left: the note, the ticks, what is in it
  f.noteLabel = text("cap", "faint")
  if ns.IsDormant("quests") then f.noteLabel:SetPoint("TOPLEFT", f.siteLabel, "BOTTOMLEFT", 0, -16)
  else f.noteLabel:SetPoint("TOPLEFT", f.questCall, "BOTTOMLEFT", 0, -18) end
  f.noteLabel:SetText(L["WHAT WENT WRONG? (OPTIONAL)"])
  local nb = K.Field(p, function() return { title = L["What went wrong?"],
    text = L["A line in your own words: what you did, what you expected. It goes in the report as you write it."],
    click = L["Enter or a click elsewhere puts it in the report."] } end,
    { width = LEFT_W, ground = GROUND, maxLetters = ns.REPORT_NOTE_MAX })
  nb:SetPoint("TOPLEFT", f.noteLabel, "BOTTOMLEFT", 0, -4)
  nb:OnFocus(nil, commitNote)
  f.noteBox = nb

  local labels = { name = L["Include my character's name"], class = L["Include my character's class"],
    addons = L["Include my addon list"] }
  local prev = nb
  for i, k in ipairs(OPTS) do
    local c = K.Toggle(p, function(self) return { title = labels[k], kind = L["Tick"],
      state = self.kitOn and L["Now: in the report"] or L["Now: left out"], on = self.kitOn and true or false,
      text = L[TICK_TIP[k]], click = self.kitOn and L["Click: leave it out."] or L["Click: put it in."] } end,
      function()
        f.opts[k] = not f.opts[k] or nil
        rebuild()
      end, { width = LEFT_W, ground = GROUND, bare = true, steady = true })
    c:SetState(labels[k], false)
    c:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, i == 1 and -8 or 0)
    f.checks[k] = c
    prev = c
  end

  f.summary = text("body", "faint")
  f.summary:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -8)
  f.summary:SetWidth(LEFT_W)

  -- left, at the bottom: Diagnostics' helpers when it is loaded, else where to turn it on
  local on = CreateFrame("Frame", nil, p)
  on:SetSize(LEFT_W, 74)
  on:SetPoint("BOTTOMLEFT", PAD, 10)
  local function tool(label, y, name, tipText, after)
    local b = K.Action(on, label, function() return { title = label, text = tipText } end, function()
      local tools = ns.reportTools
      if not (tools and tools[name]) then return end
      local ok, err = pcall(tools[name])
      if not ok then ns.Error(err) end
      if after then after() end
    end, { width = 170, ground = GROUND })
    b:SetPoint("TOPLEFT", 0, y)
    return b
  end
  f.runBtn = tool(L["Run the checks first"], 0, "runChecks",
    L["Diagnostics checks the game's API now, so the report carries fresh results."], rebuild)
  f.markBtn = tool(L["Mark the log now"], -26, "mark",
    L["Click just before you make the problem happen again, then come back and copy."])
  f.openBtn = tool(L["Open Diagnostics"], -52, "open", L["The Diagnostics tab: the log, live values, storage and the checks."])
  f.diagOn = on

  local off = CreateFrame("Frame", nil, p)
  off:SetSize(LEFT_W, 60)
  off:SetPoint("BOTTOMLEFT", PAD, 10)
  local offText = off:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  K.Face(offText, "body", GROUND)
  offText:SetTextColor(K.Color("faint", GROUND))
  offText:SetPoint("TOPLEFT", 0, 0)
  offText:SetWidth(LEFT_W)
  offText:SetJustifyH("LEFT")
  offText:SetText(L["Diagnostics is off: the report is shorter. The Packs tab turns it on."])
  local packs = K.Link(off, L["Packs"], function() return { title = L["Packs"],
    text = L["Tick Diagnostics in the Packs tab: a report then carries the game's API checks."],
    click = L["Click: the Packs tab."] } end,
    function() if ns.ShowPacks then ns.ShowPacks(true) end end, { ground = GROUND })
  packs:SetPoint("BOTTOMLEFT", 0, 0)
  f.diagOff, f.packsBtn = off, packs

  -- right: the report, read-only, in a field of its own
  local bg = p:CreateTexture(nil, "BORDER")
  bg:SetPoint("TOPLEFT", f.noteLabel, "TOPLEFT", LEFT_W + GAP - 4, 4)
  bg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD, 36)
  bg:SetColorTexture(K.Color("field", GROUND))
  local rim = K.Edges(p, bg, "ARTWORK")
  K.PaintEdges(rim, K.Color("rule", GROUND))
  local scroll = CreateFrame("ScrollFrame", nil, p)
  scroll:SetPoint("TOPLEFT", f.noteLabel, "TOPLEFT", LEFT_W + GAP, 0)
  scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -PAD - 16, 40)
  local bar = K.Scroll(p, function(offset) scroll:SetVerticalScroll(offset) end, { ground = GROUND })
  bar:SetPoint("TOPRIGHT", bg, "TOPRIGHT", -3, -3)
  bar:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", -3, 3)
  local function scrollTo(offset)
    local range = scroll.GetVerticalScrollRange and scroll:GetVerticalScrollRange() or 0
    if type(range) ~= "number" then range = 0 end
    offset = max(0, math.min(offset, range))
    scroll:SetVerticalScroll(offset)
    bar:SetRange(range)
    bar:SetOffset(offset)
  end
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(self, delta)
    local at = self.GetVerticalScroll and self:GetVerticalScroll() or 0
    scrollTo((type(at) == "number" and at or 0) - (delta or 0) * 48)
  end)
  scroll:SetScript("OnScrollRangeChanged", function() scrollTo(0) end)
  local edit = CreateFrame("EditBox", nil, scroll)
  edit:SetMultiLine(true)
  edit:SetMaxLetters(0)
  edit:SetAutoFocus(false)
  edit:SetFontObject(ChatFontNormal)
  edit:SetTextColor(K.Color("text", GROUND))
  if edit.SetShadowOffset then edit:SetShadowOffset(0, 0) end
  edit:SetWidth(textWidth(f))
  edit:SetScript("OnEscapePressed", function(self) self:ClearFocus(); ns.Windows.ShowMain(false) end)
  edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
  edit:SetScript("OnMouseUp", function(self, button)
    if button == "RightButton" then
      ns.Menu.Show(cursorAnchor(f), { { text = L["Select all"], func = selectAll } })
    else
      self:HighlightText()
    end
  end)
  -- keep the text as built: typing into the box doesn't change what gets copied
  edit:SetScript("OnTextChanged", function(self, userInput)
    if userInput and f.text then self:SetText(f.text); self:HighlightText() end
  end)
  K.Tip(edit, function() return { title = L["The report"], anchor = "ANCHOR_TOPLEFT",
    text = L["What you copy and paste where you report the problem. It is text only: read it before you send it."],
    hints = { L["Click: select all of it. Then Ctrl+C copies."], L["Right-click: Select all."] } } end)
  scroll:SetScrollChild(edit)
  f.scroll, f.edit, f.scrollBar = scroll, edit, bar

  -- bottom: Select all, the hint, the size
  f.selectBtn = K.Action(p, L["Select all"], function() return { title = L["Select all"],
    text = L["Selects the whole report. Then Ctrl+C copies it, and you paste it where you report the problem."] } end,
    selectAll, { width = 90, ground = GROUND })
  f.selectBtn:SetPoint("BOTTOMLEFT", PAD + LEFT_W + GAP, 10)
  f.hint = text("body", "faint")
  f.hint:SetPoint("LEFT", f.selectBtn, "RIGHT", 8, 0)
  f.hint:SetText(L["Ctrl+C copies."])
  f.size = text("body", "faint")
  f.size:SetPoint("BOTTOMRIGHT", -PAD, 14)
  f.short = text("body", "caution")
  f.short:SetPoint("RIGHT", f.size, "LEFT", -12, 0)
  f.short:SetText(L["Shortened to fit"])
  f.short:Hide()

  f:SetScript("OnSizeChanged", function(self) edit:SetWidth(textWidth(self)) end)
end

--- Show one face of the tab: "quests" (the playtest quests) or the report.
function showFace(which)
  local f = content
  if not (f and f.opts) then return end
  face = which == "quests" and ns.QuestLog and not ns.IsDormant("quests") and "quests" or "report"
  if face == "quests" then
    f.noteBox:ClearFocus()                               -- (keeps the note: the box's focus-lost handler)
    f.edit:ClearFocus()
    ns.QuestLog.Attach(f.questsFace)
  end
  f.reportFace:SetShown(face == "report")
  f.questsFace:SetShown(face == "quests")
  if face == "quests" then ns.QuestLog.Shown() else rebuild() end
end
ns.ReportFace = function() return face end                         -- (tests)

ns.Windows.Register(ID, {
  title = L["Problems & Feedback"], icon = LETTER, group = "foot", order = 4,
  about = "Tell us what broke or how it plays: a report to copy, and where to send it. Nothing is sent: you copy it.",
  width = 720, height = 510, minWidth = MIN_W, minHeight = MIN_H,
  build = build,
  onShow = function(f)
    shows = shows + 1
    if not f.opts then return end                        -- (the kit's file not read yet: Wd.NeedsRestart says so)
    f.opts = defaults(pending)
    pending = nil
    f.noteBox:SetText(note)
    f.edit:SetWidth(textWidth(f))
    showFace(wanted or face)                             -- (the report's face builds the report again)
    wanted = nil
  end,
  onHide = function(f)
    if not f.opts then return end
    f.noteBox:ClearFocus()           -- (keeps the note: the box's focus-lost handler)
    f.edit:ClearFocus()
  end,
})

--- Open the Problems & Feedback tab (/hc report, the Overview, Diagnostics' Report button) and return its content
--- frame: opts (the ticks and the note), checks, edit, summary, size, text, body, siteBox. (The user, 2026-11-25) Class and
--- the addon list start ticked at every opening: they are what makes a tester's report readable (a probe result
--- means one thing on a mage, another on a warrior; a conflict needs the addon list) and neither names anyone. The
--- character's name and realm start unticked. All three are boxes the player sees and can change before copying;
--- nothing is saved between openings. The tab's first lines, README and the CurseForge page say so: change them
--- together.
function ns.ShowReportBox(opts)
  pending, wanted = opts, "report"
  local before = shows
  ns.Windows.Show(ID, true)
  if content and shows == before then         -- already on screen (no OnShow): start over the same way
    content.opts = defaults(opts)
    showFace("report")
  end
  pending, wanted = nil, nil
  return content
end

--- Open the tab on the playtest quests (/hc quests). Returns the tab's content frame.
function ns.ShowQuests()
  wanted = "quests"
  local before = shows
  ns.Windows.Show(ID, true)
  if content and shows == before then showFace("quests") end
  wanted = nil
  return content
end

-- a quest accepted in an earlier session: the tab wears its "?" from the login on
if ns.OnReady then ns.OnReady(questCall) end

-- This tab's help and tutorial (UI/Help.lua): change them with the tab.
-- (HC-103) while the quests are dormant, the lines and the step about them are left out
local QUESTS = not ns.IsDormant("quests")
local function present(t)
  local out = {}
  for i = 1, table.maxn(t) do if t[i] then out[#out + 1] = t[i] end end
  return out
end
-- luacheck: push no max line length
local _ = ns.Help and ns.Help.Register(ID, {
  what = "Problems & Feedback is where you tell us how Hard Counters is going. It makes the report to paste when something breaks, and gives the feedback site's address: there you check that report and post it, tell us how it plays, or send a check we asked for."
    .. (QUESTS and " It is also where the playtest quests are: short things to play that we can't check by ourselves." or "")
    .. " It is there with or without Diagnostics; with Diagnostics loaded the report also carries its checks of the game's API.",
  can = present({
    "{Select link} selects the feedback site's address; Ctrl+C copies it, then paste it in your browser. Check a report there shows what yours holds before you post it, Tell us how it feels needs no report at all.",
    "Say in a line what went wrong (optional): it goes in the report as you write it.",
    "Choose what goes in: {Include my character's class} and {Include my addon list} start ticked, {Include my character's name} does not. They start that way every time and are never saved.",
    "Read what the report holds under What is in it, then {Select all} and press Ctrl+C. A right-click on the text offers {Select all} too.",
    "With Diagnostics loaded: {Run the checks first} for fresh results, and {Mark the log now} just before you make the problem happen again.",
    QUESTS and "{Quests} opens the playtest quests: a yellow ! is open, a ? is one you accepted, a tick is one you turned in. {Accept} takes one (five at most), {Abandon} drops it, and {Back to the report} returns here.",
    QUESTS and "With a quest accepted, the report names it and counts how often each tracker fired since, counts only. {Turn in} brings you back to the report to copy; {I sent it} marks the quest turned in, on your word.",
  }),
  effect = "Nothing here changes your play or leaves your computer. The report and the address are text you copy and paste yourself; whatever you post on GitHub is public.",
  tour = present({
    { title = "Problem or feedback, one place", text = "The feedback site's address is at the top: {Select link}, Ctrl+C, and paste it in your browser. Something broke? Bring the report below. Just want to tell us how it plays? The site's questionnaire needs no report." },
    { title = "Say what happened, tick what may go in", text = "Write a line on what went wrong if you like, then tick or untick your class, your addon list and your name. The report on the right is made again at each change." },
    { title = "Select all, Ctrl+C, paste", text = "{Select all} selects the whole report; Ctrl+C copies it. On the site, Check a report shows what it holds and opens the bug form with your line filled in: paste it there. Or send it to whoever asked you for it." },
    QUESTS and { title = "Nothing broke? Take a quest", text = "{Quests} lists playtests as quests: what to do, how we'll know, what it needs ticked in the Packs tab. {Accept} one, play it, then {Turn in}: the report now says which quest it is for. Paste it into the site's Diagnostics form and click {I sent it}." },
  }),
})
-- luacheck: pop
