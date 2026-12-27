-- The Timeline tab (HC-101 P3/P4, 2026-12-16; stints_spec before): From and To over the lines, the pick as the first
-- row, Keep..., Mark in timeline, the bookmarks with their fields, the commands, and the options (lines offered, how long
-- lines are kept, nested).
local UI = require("ui_boot")

local function click(b) b:GetScript("OnClick")(b, "LeftButton") end

--- The items of the menu a click would open (ns.Menu.Show stubbed for the call).
local function menuOf(ns, fn)
  local items
  local real = ns.Menu.Show
  ns.Menu.Show = function(_, it) items = type(it) == "function" and it() or it end
  fn()
  ns.Menu.Show = real
  return items
end

local function find(items, pattern)
  for _, it in ipairs(items or {}) do
    if it.text and it.text:find(pattern) then return it end
  end
  return nil
end

describe("the Timeline tab", function()
  it("picks a span with From and To, shows it first, keeps it; lists bookmarks with their fields; has its commands", function()
    local sv = { profiles = { Default = { windows = { _main = { selected = "stints" }, stints = { scale = 1 } } } } }
    UI.with(function(ctx)
      local HC, ns, env = ctx.HC, ctx.hc, ctx.env
      local Win = ns.Windows
      -- the tab was "stints" until 0.6: its saved settings go
      assert.is_nil(ns.settings.windows.stints)
      local def = Win.Def("timeline")
      assert.are.equal("Timeline", def.title)
      assert.are.same({ "top", 4 }, { def.group, def.order })         -- (2026-12-24: the last of the list's top group)
      assert.is_nil(Win.Def("stints"))
      local zone = 1429
      ns.wow.zone = function() return zone end
      env:fire("ZONE_CHANGED_NEW_AREA")
      local said = {}
      local print = ns.Print
      ns.Print = function(fmt, ...) said[#said + 1] = select("#", ...) > 0 and fmt:format(...) or fmt; print(fmt, ...) end
      _G.SlashCmdList.HARDCOUNTERS("timeline")
      assert.is_true(Win.IsShown("timeline"))
      Win.Content("timeline"):SetSize(762, 568)
      local br = ns.TimelineBrowser
      ns.RefreshTimeline()
      assert.are.equal(0, #br.rowsData)
      -- (0.6) the tree: Bookmarks, then the kinds read from the lines
      assert.is_true(br.tree:IsShown())
      assert.are.equal("all", br.node)
      local keys = {}
      for _, n in ipairs(br.nodesData) do keys[#keys + 1] = n.key end
      assert.are.same({ "all", "derived", "k:session", "k:run", "k:boss", "k:fight", "k:level", "k:day", "k:lap",
        "k:quest", "k:group", "lines" }, keys)
      -- (Sword Coast step 10) on leather; the six fields are one Filters menu beside the search, with Lines shown
      assert.are.equal("leather", Win.Content("timeline").kitGround)
      assert.is_nil(br.filterFields)
      assert.are.same({ "menu", "Filters" }, { br.filterBtn.kitKind, br.filterBtn:GetText() })
      local fm = br:FilterMenu()
      local fields = {}
      for i, it in ipairs(fm) do fields[i] = it.text:match("^[^:]+") end
      assert.are.same({ "Filters", "Who", "Where", "When", "Length", "Made by", "Counted", "Lines shown", "Clear every filter" }, fields)
      assert.are.same({ true, true }, { fm[1].title, fm[#fm].disabled })
      assert.truthy(fm[8].text:find("%d+ of %d+ kinds"))
      -- two captioned groups at the top right; To and Keep... can't be used before there is a From
      local hb = br.headerBtns
      assert.are.same({ "Mark in timeline", "Keep...", "To", "From: pick a line" },
        { hb[1]:GetText(), hb[2]:GetText(), hb[3]:GetText(), hb[4]:GetText() })
      assert.are.same({ "action", "action", "menu", "menu" }, { hb[1].kitKind, hb[2].kitKind, hb[3].kitKind, hb[4].kitKind })
      assert.are.same({ "MARK A MOMENT", "KEEP A SPAN" }, { br.headerCaps[1]:GetText(), br.headerCaps[2]:GetText() })
      assert.are.same({ true, false, false, true }, { hb[1].kitUsable, hb[2].kitUsable, hb[3].kitUsable, hb[4].kitUsable })
      -- Mark in timeline, then play a little, a fight among it
      click(hb[1])
      assert.truthy(said[#said]:find("line drawn", 1, true))
      HC:Emit("hc:money.in", 250, "none", 1429)
      env:fire("PLAYER_REGEN_DISABLED")
      env:advance(200)
      env:fire("PLAYER_REGEN_ENABLED")
      env:advance(200)
      -- From offers the line, not the fight (combat is off in Lines shown) until "Every line, this pick only"
      local items = menuOf(ns, function() click(hb[4]) end)
      local mine = find(items, "Your line")
      assert.truthy(mine)
      assert.is_nil(find(items, "Fight"))
      assert.truthy(find(items, "^Lines shown"))
      local every = find(items, "Every line")
      every.func()
      items = menuOf(ns, function() click(hb[4]) end)
      assert.truthy(find(items, "Fight over"))
      ns.TimelinePick.all = false
      -- picking it: the span to now is the first row, selected, with its numbers
      mine.func()
      assert.are.equal("pick", br.rowsData[1].key)
      assert.are.equal("pick", br.selected)
      assert.truthy(hb[4]:GetText():find("^From "))
      assert.are.equal("To now", hb[3]:GetText())
      assert.are.same({ true, true }, { hb[2].kitUsable, hb[3].kitUsable })   -- (there is a From now)
      local info = br.spec.detail(br:SelectedRow())
      local froms
      for _, it in ipairs(info.items) do if it.text == "From" then froms = it.value end end
      assert.are.equal("Your line", froms)
      local acts = br.spec.actions(br:SelectedRow())
      assert.are.same({ "Keep...", "Copy as text", "Clear the pick" }, { acts[1].text, acts[2].text, acts[3].text })
      -- To: a line after From, or now
      local to = menuOf(ns, function() click(hb[3]) end)
      assert.truthy(find(to, "^Now"))
      -- Keep...: named, kept, the pick cleared, the bookmark selected
      ns.Boards.AskText = function(_, current, fn) assert.are.equal("", current); fn("Farm loop") end
      click(hb[2])
      local kept = HC:Bookmarks()[1]
      assert.are.equal("Farm loop", kept.label)
      assert.are.equal("span", kept.src)
      assert.are.equal(400, kept.activeSeconds)
      assert.is_nil(ns.TimelinePick.from)
      assert.are.equal(kept.id, br.selected)
      assert.are.equal("Your span", br.rowsData[1].cells.from)
      -- a dungeon keeps its own, and says so in chat
      zone = 100036
      env:fire("ZONE_CHANGED_NEW_AREA")
      assert.is_true(HC:IsInRun())
      env:advance(400)
      zone = 1429
      env:fire("ZONE_CHANGED_NEW_AREA")
      assert.are.equal(2, #br.rowsData)
      assert.are.equal("Dungeon", br.rowsData[1].cells.from)
      assert.are.equal(HC:ZoneName(100036), br.rowsData[1].cells.name)
      -- the fields: From
      local F = ns.TimelineFilters
      F.from = "span"
      br:Refresh()
      assert.are.equal(1, #br.rowsData)
      F.from = "instance"
      br:Refresh()
      assert.are.equal(1, #br.rowsData)
      assert.truthy(br.footer:GetText():find("1 of 2", 1, true))
      -- a field in use is a ticked chip under the search, and the button counts them; unticking the chip drops it
      assert.are.equal("Filters (1)", br.filterBtn:GetText())
      local chip = br.chips[1]
      assert.are.same({ true, "Made by: Dungeons", true }, { chip:IsShown(), chip:GetText(), chip:GetChecked() })
      local topWith = br.topH
      click(chip)
      assert.are.same({ "any", "Filters", false }, { F.from, br.filterBtn:GetText(), chip:IsShown() })
      assert.is_true(br.topH < topWith)                        -- (the row of chips is gone: the list starts higher)
      assert.are.equal(2, #br.rowsData)
      -- the menu's last item clears them all
      F.when, F.len = "today", "short"
      br:Refresh()
      assert.are.equal("Filters (2)", br.filterBtn:GetText())
      fm = br:FilterMenu()
      assert.is_false(fm[#fm].disabled)
      fm[#fm].func()
      assert.are.same({ "any", "any", "Filters" }, { F.when, F.len, br.filterBtn:GetText() })
      assert.are.equal(2, #br.rowsData)
      -- Lines: the lines themselves, newest first, each with what it is; From here, then To here on a later one
      br.node = "lines"
      br:Refresh()
      assert.is_true(#br.rowsData >= 3)
      local heads = {}
      for i, c in ipairs(br:ColumnSpec()) do heads[i] = c.title end
      assert.are.same({ "When", "Line", "Where", "Kind", "Your span" }, heads)
      local newest, oldest = br.rowsData[1], br.rowsData[#br.rowsData]
      assert.is_true(newest.line.t >= oldest.line.t)
      assert.is_nil(br.spec.actions(newest)[1].disabled)
      assert.are.same({ "From here", "To here", "Show the span", "Clear the pick" },
        { br.spec.actions(newest)[1].text, br.spec.actions(newest)[2].text, br.spec.actions(newest)[3].text, br.spec.actions(newest)[4].text })
      assert.is_true(br.spec.actions(newest)[2].disabled)      -- (no From yet)
      br.spec.actions(oldest)[1].func()
      assert.are.equal(oldest.line.i, ns.TimelinePick.from)
      assert.are.equal("lines", br.node)                       -- (it stays on the lines: To is picked next)
      local marked
      for _, row in ipairs(br.rowsData) do if row.line.i == oldest.line.i then marked = row.cells.span end end
      assert.are.equal("From", marked)
      assert.is_true(br.spec.actions(oldest)[2].disabled)      -- (a span runs forward: To can't be From itself)
      local later = br.rowsData[1]
      assert.is_false(br.spec.actions(later)[2].disabled)
      br.spec.actions(later)[2].func()
      assert.are.same({ later.line.i, "all", "pick" }, { ns.TimelinePick.to, br.node, br.selected })
      assert.truthy(br.spec.detail(br.rowsData[#br.rowsData > 0 and 1 or 1]).title)
      local lineInfo = br.spec.detail({ line = oldest.line })
      assert.truthy(lineInfo.lines[1]:find("A line is a moment", 1, true))
      assert.are.equal("When", lineInfo.items[1].text)
      ns.TimelineClearPick()
      assert.is_nil(ns.TimelinePick.from)
      -- Read from your lines: every kind together (fights apart), newest first
      br.node = "derived"
      br:Refresh()
      local last = math.huge
      for _, row in ipairs(br.rowsData) do
        assert.is_true((row.rec.start or 0) <= last)
        assert.are_not.equal("Fight", row.cells.from)
        last = row.rec.start or 0
      end
      br.node = "all"
      br:Refresh()
      assert.are.equal(2, #br.rowsData)
      -- a bookmark's actions: Rename..., Copy as text, Delete
      ns.ShowBookmark(kept)
      assert.are.equal(kept.id, br.selected)
      acts = br.spec.actions(br:SelectedRow())
      assert.are.same({ "Rename...", "Copy as text", "Delete" }, { acts[1].text, acts[2].text, acts[3].text })
      ns.Boards.AskText = function(_, current, fn) assert.are.equal("Farm loop", current); fn("Westfall loop") end
      acts[1].func()
      assert.are.equal("Westfall loop", HC:GetBookmark(kept.id).label)
      br.spec.actions(br:SelectedRow())[2].func()
      assert.truthy(br.textPane.edit:GetText():find("Bookmark: Westfall loop", 1, true))
      ns.Boards.Confirm = function(_, fn) fn() end
      br.spec.actions(br:SelectedRow())[3].func()
      assert.is_nil(HC:GetBookmark(kept.id))
      assert.are.equal(1, #br.rowsData)
      -- the chat line: /hc line [name], /hc bookmark [name]; /hc run only says runs are gone
      _G.SlashCmdList.HARDCOUNTERS("line Pull 3")
      assert.are.equal("Pull 3", ns.Marks.LastDrawn().name)
      env:advance(60)
      _G.SlashCmdList.HARDCOUNTERS("bookmark")
      assert.are.equal("Pull 3", HC:Bookmarks()[1].label)
      _G.SlashCmdList.HARDCOUNTERS("run start")
      assert.truthy(said[#said]:find("runs are gone", 1, true))
      local listed = {}
      for _, c in ipairs(ns.SlashList()) do listed[c.name] = true end
      assert.is_true(listed.timeline and listed.line and listed.bookmark)
      assert.is_nil(listed.runs or listed.run or listed.stints or listed.stint)
      _G.SlashCmdList.HARDCOUNTERS("runs")                         -- (unlisted: still the tab)
      assert.is_false(Win.IsShown("timeline"))
      ns.Print = print
      assert.are.same({}, env.errors)
    end, { settings = sv })
  end)

  it("has its options: the lines From and To offer, how long lines are kept (nested), bookmarks kept", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local h = ns.OptionsTable().args.history.args.timeline.args
      local M = ns.Marks
      -- lines offered: the setting the pickers' Lines shown changes too
      assert.is_false(h.lineGroups.get(nil, "combat"))
      assert.is_true(h.lineGroups.get(nil, "places"))
      h.lineGroups.set(nil, "combat", true)
      assert.is_true(M.GroupOn("combat"))
      -- the tiers nest: combat lines kept past the other lines raise those, and day lines with them
      assert.are.equal(86400, h.keepFine.get())
      assert.truthy(h.keepFine.values()[86400]:find("1 day", 1, true))
      h.keepFine.set(nil, 14 * 86400)
      assert.are.equal(14 * 86400, M.Keep().coarse)
      assert.are.equal(30 * 86400, M.Keep().days)
      h.keepDays.set(nil, 7 * 86400)
      assert.are.equal(7 * 86400, M.Keep().coarse)
      assert.are.equal(7 * 86400, M.Keep().fine)
      assert.truthy(h.keepTotal.name():find("about", 1, true))
      assert.truthy(h.maxBookmarks.values()[500]:find("MB", 1, true))
      assert.is_true(ns.OptionsTable().args.main.args.general.args.autoBookmarks.get())
      -- (0.6) the timeline's parameters and what is kept by itself
      assert.are.equal(0, h.tickEvery.get())                    -- (specs boot with snapshots off: ui_boot)
      h.tickEvery.set(nil, 900)
      assert.are.equal(900, M.Param("tickEvery"))
      assert.are.equal(300, h.sessionJoin.get())
      h.sessionJoin.set(nil, 0)
      assert.are.equal(0, M.Param("sessionJoin"))
      assert.are.equal(300, h.bookmarkMinActive.get())
      h.bookmarkMinActive.set(nil, 600)
      assert.are.equal(600, ns.RECORD_MIN_ACTIVE)
      assert.is_false(h.autoKeepSession.get())
      h.autoKeepSession.set(nil, true)
      assert.is_true(M.AutoKeep("session"))
      assert.is_false(h.autoKeepBoss.get())
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("reads sessions, dungeon runs and laps off the lines, with a recap for each; /hc recap says it in chat", function()
    UI.with(function(ctx)
      local HC, ns, env = ctx.HC, ctx.hc, ctx.env
      local Win = ns.Windows
      local zone = 1429
      ns.wow.zone = function() return zone end
      env:fire("ZONE_CHANGED_NEW_AREA")
      local said = {}
      local print = ns.Print
      ns.Print = function(fmt, ...) said[#said + 1] = select("#", ...) > 0 and fmt:format(...) or fmt; print(fmt, ...) end
      -- three runs of the same dungeon, each with fights and gold: the third is the best
      local function run(gold)
        zone = 100036
        env:fire("ZONE_CHANGED_NEW_AREA")
        for _ = 1, 3 do
          env:fire("PLAYER_REGEN_DISABLED")
          HC:Emit("hc:money.in", gold, "none", 100036)
          env:advance(120)
          env:fire("PLAYER_REGEN_ENABLED")
          env:advance(30)
        end
        zone = 1429
        env:fire("ZONE_CHANGED_NEW_AREA")
        env:advance(60)
      end
      run(100); run(100); run(400)
      _G.SlashCmdList.HARDCOUNTERS("timeline")
      Win.Content("timeline"):SetSize(862, 568)
      local br = ns.TimelineBrowser
      ns.RefreshTimeline()
      local count = {}
      for _, n in ipairs(br.nodesData) do count[n.key] = n.count end
      assert.are.equal(3, count["k:run"])
      assert.are.equal(9, count["k:fight"])
      assert.are.equal(1, count["k:session"])
      assert.are.equal(3, count.all)                              -- each run kept its own bookmark
      -- Dungeon runs: three rows, newest first, the dungeon's name, summed
      br.node = "k:run"
      br:Refresh()
      assert.are.equal(3, #br.rowsData)
      local row = br.rowsData[1]
      assert.are.equal(HC:ZoneName(100036), row.cells.name)
      assert.are.equal("Dungeon run", row.cells.from)
      assert.are.equal(450, row.rec.activeSeconds)
      assert.are.equal(1200, row.rec.deltas["hc:money.in"].sum)
      assert.are.equal(3, row.rec.census.fights)
      -- its recap in the detail: against the two before it, what happened inside, the pace strip
      br.selected = row.key
      local info = br.spec.detail(br:SelectedRow())
      local by = {}
      for _, it in ipairs(info.items) do by[it.text] = it end
      assert.are.equal("3 fights", by.Inside.value)
      local usual, pace
      for _, it in ipairs(info.items) do
        if it.text:find("against your usual", 1, true) then usual = it end
        if it.text:find("^Pace: ") then pace = it end
      end
      assert.truthy(usual.value:find("your last 2 runs here", 1, true))
      assert.truthy(usual.value:find("+300%", 1, true))
      assert.are.equal(24, #pace.bars.values)
      assert.is_true(pace.bars.max > 0)
      br:Draw()                                                   -- the bars draw without an error
      local acts = br.spec.actions(br:SelectedRow())
      assert.are.same({ "Keep...", "Copy as text", "Pick it" }, { acts[1].text, acts[2].text, acts[3].text })
      acts[2].func()
      local text = br.textPane.edit:GetText()
      assert.truthy(text:find("Inside: 3 fights", 1, true))
      assert.truthy(text:find("your last 2 runs here", 1, true))
      assert.is_nil(text:find("|c", 1, true))                     -- plain text: no colour codes
      -- Pick it: its two lines become From and To
      acts[3].func()
      assert.are.equal("all", br.node)
      assert.are.equal("pick", br.selected)
      assert.are.equal(row.rec.span.from, ns.TimelinePick.from)
      assert.are.equal(row.rec.span.to, ns.TimelinePick.to)
      ns.TimelineClearPick()
      -- Keep... on a derived row makes a bookmark of it
      br.node = "k:fight"
      br:Refresh()
      assert.are.equal(9, #br.rowsData)
      br.selected = br.rowsData[1].key
      ns.Boards.AskText = function(_, current, fn) assert.are.equal("Fight", current); fn("Last pull") end
      br.spec.actions(br:SelectedRow())[1].func()
      assert.are.equal("Last pull", HC:Bookmarks()[1].label)
      assert.are.equal("all", br.node)
      -- the session, still going; the footer says what there is to read from
      br.node = "k:session"
      br:Refresh()
      assert.are.equal(1, #br.rowsData)
      assert.truthy(br.rowsData[1].cells.name:find("still going", 1, true))
      assert.truthy(br.footer:GetText():find("lines since", 1, true))
      -- a kind with nothing yet says what it would hold
      br.node = "k:level"
      br:Refresh()
      assert.are.equal(0, #br.rowsData)
      -- laps between two lines drawn by hand
      _G.SlashCmdList.HARDCOUNTERS("line first")
      env:advance(90)
      _G.SlashCmdList.HARDCOUNTERS("line second")
      br.node = "k:lap"
      br:Refresh()
      assert.are.equal(2, #br.rowsData)
      assert.are.equal("first", br.rowsData[2].cells.name)
      assert.are.equal(90, br.rowsData[2].rec.activeSeconds)
      -- /hc recap: the newest run, a few lines; a kind unknown lists the kinds
      said = {}
      _G.SlashCmdList.HARDCOUNTERS("recap run")
      assert.truthy(said[1]:find(HC:ZoneName(100036), 1, true))
      assert.truthy(table.concat(said, "\n"):find("3 fights", 1, true))
      assert.truthy(table.concat(said, "\n"):find("your last 2 runs here", 1, true))
      said = {}
      _G.SlashCmdList.HARDCOUNTERS("recap nothing")
      assert.truthy(said[1]:find("session, run, boss", 1, true))
      said = {}
      _G.SlashCmdList.HARDCOUNTERS("recap level")
      assert.truthy(said[1]:find("no level on your timeline yet", 1, true))
      -- the public call: plain data, and a pack's own section in it
      assert.is_true(HC:RegisterRecapSection("t:extra", { title = "Extra", rows = function(rec)
        return { { label = "Fights", value = rec.census and rec.census.fights or 0 } }
      end }))
      assert.is_false((HC:RegisterRecapSection("extra", { title = "x", rows = function() end })))
      local recap = HC:Recap("run")
      assert.are.equal(HC:ZoneName(100036), recap.title)
      assert.are.equal(450, recap.active)
      assert.are.equal("fights", recap.moments[1].key)
      assert.are.equal(2, recap.compare.n)
      assert.are.same({ label = "Fights", value = "3" }, recap.sections[1].rows[1])
      assert.is_nil((HC:Recap("nothing")))
      local b = HC:Bookmarks({ src = "instance" })[1]
      assert.are.equal(450, HC:Recap({ bookmark = b.id }).active)
      local lap = HC:Spans("lap")[2]
      assert.are.equal(90, HC:Recap(lap.from, lap.to).active)
      -- the dungeon's chat notice carries the recap's line
      ns.Print = print
      assert.are.same({}, env.errors)
    end)
  end)
end)
