-- The Timeline tab (HC-101 P3/P4, 2026-12-16; stints_spec before): From and To over the lines, the pick as the first
-- row, Keep..., Draw a line, the bookmarks with their fields, the commands, and the options (lines offered, how long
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
      assert.are.equal(4, def.tabOrder)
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
      assert.is_false(br.tree:IsShown())
      assert.are.equal(6, #br.filterFields)
      local hb = br.headerBtns
      assert.are.same({ "Draw a line", "Keep...", "To", "From: pick a line" },
        { hb[1]:GetText(), hb[2]:GetText(), hb[3]:GetText(), hb[4]:GetText() })
      -- Draw a line, then play a little, a fight among it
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
      br.clearBtn:GetScript("OnClick")(br.clearBtn)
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
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)
