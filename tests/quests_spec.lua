-- Playtest quests (Core/Quests.lua, Core/QuestData.lua, UI/Quests.lua): the list's data, the quests' face of the
-- Problems & Feedback tab and the line that calls to it, accepting and turning in, and what a report says about the
-- quests (body.quests).
package.path = "tests/helpers/?.lua;" .. package.path
local UI = require("ui_boot")

-- a fresh saved-settings table for each test (AceDB keeps the one it is given)
local function seen() return { settings = { global = { tutorialSeen = true, introSeen = true } } } end

local function contains(list, v)
  for _, x in ipairs(list) do if x == v then return true end end
  return false
end

local function click(b) b:GetScript("OnClick")(b) end

local Env = require("env")

describe("playtest quests", function()
  -- (HC-103) the quests are dormant in this build: these tests wake them; the last block checks the sleep
  setup(function() Env.awake = { "quests" } end)
  teardown(function() Env.awake = nil end)

  it("ships a sound list: categories, ids once, and every open quest complete", function()
    UI.with(function(ctx)
      local data = ctx.hc.QuestData
      assert.is_true(data.version >= 3)
      local cats, ids, open = {}, {}, 0
      for _, c in ipairs(data.categories) do
        assert.is_string(c.title); assert.is_string(c.blurb)
        cats[c.id] = true
      end
      for _, q in ipairs(data.quests) do
        assert.truthy(q.id:match("^Q%-[1-9]%d*$"), q.id)
        assert.is_nil(ids[q.id], q.id .. " twice")
        ids[q.id] = true
        assert.is_true(cats[q.category], q.id .. ": category")
        assert.truthy(({ open = 1, soon = 1, retired = 1 })[q.status], q.id .. ": status")
        if q.status ~= "retired" then
          assert.is_string(q.who); assert.is_string(q.why)
          assert.truthy(({ report = 1, you = 1, both = 1 })[q.proof], q.id .. ": proof")
          assert.is_true(#q.steps > 0, q.id .. ": steps")
          for _, need in ipairs(q.needs) do
            assert.truthy(({ diagnostics = 1, traveler = 1, farmer = 1, stats = 1 })[need], q.id .. ": needs " .. need)
          end
        end
        if q.status == "open" then
          open = open + 1
          assert.is_number(q.minutes, q.id .. ": minutes")
        end
      end
      assert.is_true(open >= 10)
      -- the game's fonts have no arrow glyph: the generator turns the site's into ">"
      for _, q in ipairs(data.quests) do
        for _, s in ipairs(q.steps or {}) do assert.is_nil(s:find("\226\150\184", 1, true), q.id) end
      end
    end, seen())
  end)

  -- Core/QuestData.lua is written from site/data/quests.json by tools\gen-quests.ps1. This is what stops a release
  -- from shipping a stale copy: it runs with every other spec, here and in CI.
  it("ships the site's list: QuestData.lua says what quests.json says (else run tools\\gen-quests.ps1)", function()
    local site = require("json").decode(require("files").read("site/data/quests.json"))
    local function game(text) return (text:gsub("\226\150\184", ">")) end   -- the menu arrow, as the generator writes it
    local function list(t)
      local out = {}
      for i, v in ipairs(t or {}) do out[i] = game(v) end
      return out
    end
    UI.with(function(ctx)
      local data = ctx.hc.QuestData
      assert.are.equal(site.version, data.version)
      assert.are.same(site.categories, data.categories)
      table.sort(site.quests, function(a, b) return tonumber(a.id:sub(3)) < tonumber(b.id:sub(3)) end)
      assert.are.equal(#site.quests, #data.quests)
      for i, want in ipairs(site.quests) do
        local got = data.quests[i]
        local expected = { id = want.id, category = want.category, title = game(want.title), status = want.status,
          rev = want.rev or 1 }
        if want.status ~= "retired" then
          expected.proof, expected.minutes = want.proof, want.minutes
          expected.who, expected.why, expected.stop = game(want.who), game(want.why), want.stop and game(want.stop)
          expected.needs, expected.steps = list(want.needs), list(want.steps)
          expected.trackers = want.trackers and #want.trackers > 0 and list(want.trackers) or nil
        end
        assert.are.same(expected, got, want.id)
      end
    end, seen())
  end)

  -- (the user, 2026-12-08) no tab of its own: "part of the problems and feedback tab", a playful call and a button
  it("calls to the quests from Problems & Feedback: one line, a button, and the tab's other face", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local Win, Log = ns.Windows, ns.QuestLog
      ctx.env:advance(3)
      -- no tab of its own, and the command is in the list like any other
      assert.is_nil(Win.Def("quests"))
      local listed = false
      for _, c in ipairs(ns.SlashList()) do if c.name == "quests" then listed = true end end
      assert.is_true(listed)

      _G.SlashCmdList.HARDCOUNTERS("report")
      local f = Win.Content("report")
      assert.are.equal("report", Win.Selected())
      assert.are.equal("report", ns.ReportFace())
      assert.is_true(f.reportFace:IsShown())
      assert.is_false(f.questsFace:IsShown())
      assert.truthy(f.questCall:GetText():find("Take a playtest quest", 1, true))
      assert.are.equal("Quests", f.questBtn:GetText())
      assert.is_nil(Log.Content())                              -- the panel isn't built until it is asked for

      click(f.questBtn)
      assert.are.equal("quests", ns.ReportFace())
      assert.is_false(f.reportFace:IsShown())
      assert.is_true(f.questsFace:IsShown())
      assert.are.equal(f.questsFace, Log.Content())
      assert.are.equal("report", Win.Selected())                -- still the same tab

      click(Log.Content().back)
      assert.are.equal("report", ns.ReportFace())
      assert.is_true(f.reportFace:IsShown())
      assert.is_false(f.questsFace:IsShown())
      assert.truthy(f.text and f.text:match("^!HCReport:1!"))   -- and the report is built again

      -- reading and drawing wrote nothing: a player who never takes a quest has none of it saved
      ctx.env:fire("PLAYER_LOGOUT")
      assert.is_nil(ns.globalSettings.quests)
      assert.are.same({}, ctx.env.errors)
    end, seen())
  end)

  it("opens on the face that was asked for, and comes back on the one it was left on", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local Win = ns.Windows
      _G.SlashCmdList.HARDCOUNTERS("quests")                    -- straight to the quests
      assert.is_true(Win.IsShown("report"))
      assert.are.equal("quests", ns.ReportFace())
      Win.Show("boards", true)                                  -- another tab, and back by its tab button
      Win.Show("report", true)
      assert.are.equal("quests", ns.ReportFace())
      _G.SlashCmdList.HARDCOUNTERS("report")                    -- asking for the report gets the report
      assert.are.equal("report", ns.ReportFace())
      _G.SlashCmdList.HARDCOUNTERS("quests")                    -- and with the tab already open
      assert.are.equal("quests", ns.ReportFace())
      click(ns.QuestLog.Content().turnin)                       -- (disabled with nothing accepted, but it is the way back too)
      assert.are.equal("report", ns.ReportFace())
    end, seen())
  end)

  it("names the quests being turned in on the report's face, and puts a ? on the tab while one is accepted", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local Win, Q = ns.Windows, ns.Quests
      local LETTER, MARK = "Interface\\Icons\\INV_Letter_15", "Interface\\GossipFrame\\ActiveQuestIcon"
      ns.ShowQuests()
      local f = Win.Content("report")
      local log = ns.QuestLog.Content()
      assert.are.equal(LETTER, Win.Def("report").icon)
      click(log.accept)
      local first = ns.QuestLog.Current()
      assert.are.equal("accepted", Q.State(first))
      assert.are.equal(MARK, Win.Def("report").icon)
      click(log.turnin)
      assert.are.equal("report", ns.ReportFace())
      assert.truthy(f.questCall:GetText():find("Turning in " .. first .. " " .. Q.Get(first).title, 1, true))
      assert.truthy(f.summary:GetText():find("Playtest quests you accepted: " .. first, 1, true))
      -- two quests: their numbers, so the line stays one line
      _G.SlashCmdList.HARDCOUNTERS("quests accept Q-999")
      assert.truthy(f.questCall:GetText():find("Turning in " .. first .. ", Q-999", 1, true))
      _G.SlashCmdList.HARDCOUNTERS("quests sent Q-999")
      ns.ShowQuests()
      ns.QuestLog.Select(first)
      click(log.sent)
      assert.are.equal(LETTER, Win.Def("report").icon)
      click(log.back)
      assert.truthy(f.questCall:GetText():find("Take a playtest quest", 1, true))
    end, seen())
  end)

  it("wears the ? from the login on when a quest was accepted in an earlier session", function()
    UI.with(function(ctx)
      assert.are.equal("Interface\\GossipFrame\\ActiveQuestIcon", ctx.hc.Windows.Def("report").icon)
    end, { settings = { global = { tutorialSeen = true, introSeen = true,
      quests = { accepted = { ["Q-1"] = { t = 1794650000, rev = 1, seen = {} } }, done = {} } } } })
  end)

  it("lists every open and coming quest by category, and shows the chosen one on the parchment", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local Q, Log = ns.Quests, ns.QuestLog
      ns.ShowQuests()
      local f = Log.Content()
      local quests, heads = 0, 0
      for i = 1, f.rowCount do
        local r = Log.Rows()[i]
        if r.questId then quests = quests + 1 else heads = heads + 1 end
      end
      local want = 0
      for _, q in ipairs(ns.QuestData.quests) do if q.status ~= "retired" then want = want + 1 end end
      assert.are.equal(want, quests)
      assert.are.equal(#Q.ByCategory(), heads)
      local id = Log.Current()
      assert.are.equal("open", Q.Get(id).status)
      assert.truthy(f.text:GetText():find("Objectives", 1, true))
      assert.truthy(f.text:GetText():find("Rewards", 1, true))
      assert.truthy(f.count:GetText():find("0 of 5 accepted", 1, true))
      -- a quest still to come can be read, not taken
      local soon
      for _, q in ipairs(ns.QuestData.quests) do if q.status == "soon" then soon = q.id; break end end
      Log.Select(soon)
      assert.is_false(f.accept.hcEnabled)
      assert.truthy(f.text:GetText():find("Not open yet", 1, true))
    end, seen())
  end)

  it("accepts five at most, abandons, and marks a quest turned in on the player's word", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local Q, Log = ns.Quests, ns.QuestLog
      ns.ShowQuests()
      local f = Log.Content()
      local open = {}
      for _, q in ipairs(ns.QuestData.quests) do if q.status == "open" then open[#open + 1] = q.id end end
      Log.Select(open[1])
      assert.is_false(f.turnin.hcEnabled)
      click(f.accept)
      assert.are.equal("accepted", Q.State(open[1]))
      assert.are.equal("Abandon", f.accept:GetText())
      assert.is_true(f.turnin.hcEnabled)
      assert.is_true(f.sent.hcEnabled)
      for i = 2, 5 do assert.is_true(Q.Accept(open[i])) end
      local ok, why = Q.Accept(open[6])
      assert.is_false(ok); assert.are.equal("full", why)
      assert.are.same({ false, "accepted" }, { Q.Accept(open[1]) })
      assert.are.same({ false, "unknown" }, { Q.Accept("Q-0") })
      assert.are.same({ false, "unknown" }, { Q.Accept("nonsense") })
      click(f.accept)                                           -- Abandon
      assert.are.equal("available", Q.State(open[1]))
      assert.are.equal(4, #Q.Accepted())
      Log.Select(open[2])
      click(f.sent)
      assert.are.equal("done", Q.State(open[2]))
      assert.are.equal(ctx.HC.VERSION, Q.Done(open[2]).hc)
      assert.truthy(f.text:GetText():find("Turned in", 1, true))
      assert.is_true(Q.Accept(open[2]))                         -- again, for a new beta
      -- a quest newer than this version's list (read on the site) can be taken from chat
      Q.Abandon(open[3])
      _G.SlashCmdList.HARDCOUNTERS("quests accept q-999")
      assert.are.equal("accepted", Q.State("Q-999"))
      _G.SlashCmdList.HARDCOUNTERS("quests abandon Q-999")
      assert.is_nil(Q.State("Q-999"))
    end, seen())
  end)

  it("says which packs a quest needs and which of them aren't loaded", function()
    UI.with(function(ctx)
      local Q = ctx.hc.Quests
      local travel
      for _, q in ipairs(ctx.hc.QuestData.quests) do
        if q.status == "open" and contains(q.needs, "traveler") then travel = q.id; break end
      end
      assert.truthy(travel)
      assert.is_true(contains(Q.Needs(travel), "Traveler"))
      assert.is_true(contains(Q.Missing(travel), "Traveler"))     -- (this test client loads no Traveler)
      assert.is_false(contains(Q.Missing(travel), "Diagnostics")) -- (it does load Diagnostics)
      ctx.hc.ShowQuests()
      ctx.hc.QuestLog.Select(travel)
      assert.truthy(ctx.hc.QuestLog.Content().text:GetText():find("Not loaded now: Traveler", 1, true))
    end, seen())
  end)

  it("warns when a tracker the quest needs is switched off (the player's doing: every tracker starts on)", function()
    UI.with(function(ctx)
      if not ctx.farmer then return end
      local ns = ctx.hc
      local Q = ns.Quests
      local fishing
      for _, q in ipairs(ns.QuestData.quests) do
        if q.status == "open" and contains(q.trackers or {}, "hcfarm:fishing") then fishing = q.id; break end
      end
      assert.truthy(fishing)
      ctx.HC:SetTrackerOn("hcfarm:fishing", false)
      assert.are.same({ "Fishing" }, Q.TrackersOff(fishing))
      ns.ShowQuests()
      ns.QuestLog.Select(fishing)
      local text = ns.QuestLog.Content().text
      assert.truthy(text:GetText():find("Switched off now: Fishing", 1, true))
      ctx.HC:SetTrackerOn("hcfarm:fishing", true)
      assert.are.same({}, Q.TrackersOff(fishing))
      ns.QuestLog.Refresh()
      assert.is_nil(text:GetText():find("Switched off now", 1, true))
      -- a tracker whose pack isn't loaded is the pack's line, not this one
      local travel
      for _, q in ipairs(ns.QuestData.quests) do
        if contains(q.trackers or {}, "hctravel:distance") then travel = q.id; break end
      end
      assert.are.same({}, Q.TrackersOff(travel))
    end, seen())
  end)

  it("shows an accepted quest the list doesn't have: one that retired, one newer than this version", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local Q, Log = ns.Quests, ns.QuestLog
      local old
      for _, q in ipairs(ns.QuestData.quests) do if q.status == "open" then old = q; break end end
      assert.is_true(Q.Accept(old.id))
      -- the quest retires in a later version: only its number, category and title are left in the list
      local title = old.title
      for k in pairs(old) do if k ~= "id" and k ~= "category" and k ~= "title" then old[k] = nil end end
      old.status, old.rev = "retired", 1
      _G.SlashCmdList.HARDCOUNTERS("quests accept Q-999")
      ns.ShowQuests()                                           -- (it used to throw here, on the retired quest's text)
      assert.are.same({}, ctx.env.errors)
      local f = Log.Content()
      assert.are.equal(old.id, Log.Current())                   -- the oldest accepted quest opens first
      assert.truthy(f.text:GetText():find("has retired", 1, true))
      assert.are.equal(title, f.qTitle:GetText())
      local rows, found = Log.Rows(), {}
      for i = 1, f.rowCount do if rows[i].questId then found[#found + 1] = rows[i].questId end end
      assert.are.equal(old.id, found[1])                        -- both lead the list, in a group of their own
      assert.are.equal("Q-999", found[2])
      assert.truthy(f.count:GetText():find("2 of 5 accepted", 1, true))
      Log.Select("Q-999")
      assert.are.equal("Q-999", f.qTitle:GetText())
      assert.truthy(f.text:GetText():find("isn't in this version's list", 1, true))
      assert.is_true(f.sent.hcEnabled)
      click(f.sent)
      assert.is_nil(Q.State("Q-999"))
      assert.truthy(Q.Done("Q-999"))
      -- and from chat
      _G.SlashCmdList.HARDCOUNTERS("quests sent " .. old.id:lower())
      assert.are.equal(0, #Q.Accepted())
      assert.are.equal("retired", Q.State(old.id))
      assert.are.same({}, ctx.env.errors)
    end, seen())
  end)

  it("leaves polling sources out of what fired since: they count time, not things done", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local n = { poll = 10, event = 1 }
      ns.SourceStats = function()
        return { { id = "x:position", mode = "poll", events = n.poll }, { id = "x:taxi", mode = "hook", events = n.event } }
      end
      assert.is_true(ns.Quests.Accept("Q-1"))
      n.poll, n.event = 2410, 2
      local _, body = ns.BuildReport({})
      assert.are.same({ ["x:taxi"] = 1 }, body.quests[1].seen)
    end, seen())
  end)

  it("builds the report even when the quests fail, and says so in its warnings", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      assert.is_true(ns.Quests.Accept("Q-1"))
      ns.Quests.Stamp = function() error("boom") end
      local str, body = ns.BuildReport({})
      assert.truthy(str:match("^!HCReport:1!"))
      assert.is_nil(body.quests)
      local said = false
      for _, w in ipairs(body.warn) do if tostring(w[4]):find("the report's quests failed", 1, true) then said = true end end
      assert.is_true(said)
    end, seen())
  end)

  it("puts the accepted quests in the report, with what fired since, and says so in its summary", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local Q = ns.Quests
      local _, plain = ns.BuildReport({})
      assert.is_nil(plain.quests)
      ctx.env:fire("PLAYER_MONEY")                               -- before the quest: not counted
      ctx.env:advance(10)
      assert.is_true(Q.Accept("Q-1"))
      ctx.env:advance(5)
      assert.is_true(Q.Accept("Q-2"))
      ctx.env:fire("PLAYER_MONEY")
      ctx.env:fire("PLAYER_MONEY")
      local _, body = ns.BuildReport({})
      assert.are.equal(2, #body.quests)
      assert.are.equal("Q-1", body.quests[1].id)                 -- in the order they were accepted
      assert.are.equal("Q-2", body.quests[2].id)
      assert.are.equal(ns.Quests.Get("Q-1").rev, body.quests[1].rev)
      assert.is_true(body.quests[1].t < body.quests[2].t)
      assert.are.equal(2, body.quests[1].seen["hc:money"])
      assert.are.equal(2, body.quests[2].seen["hc:money"])
      local summary = table.concat(ns.ReportSummary(body), "\n")
      assert.truthy(summary:find("Playtest quests you accepted: Q-1, Q-2", 1, true))
      assert.are.equal("Q-1 " .. Q.Get("Q-1").title .. ", Q-2 " .. Q.Get("Q-2").title, Q.AcceptedNames())
      -- a logout keeps the tally (the sources count from 0 again after it)
      ctx.env:fire("PLAYER_LOGOUT")
      assert.are.equal(2, ctx.hc.globalSettings.quests.accepted["Q-1"].seen["hc:money"])
      local _, again = ns.BuildReport({})
      assert.are.equal(2, again.quests[1].seen["hc:money"])
      Q.TurnedIn("Q-1"); Q.Abandon("Q-2")
      local _, after = ns.BuildReport({})
      assert.is_nil(after.quests)
    end, seen())
  end)

  it("keeps a quest's evidence longest when a turn-in is over the cap: the API checks go before the samplers", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      ns.reportSection = function()
        return { v = 1, funcs = { GetMoney = { s = "ok" } }, events = { E = 1 }, strings = { S = "x" }, samplers = { travel = {} } }
      end
      -- a size model: every part has a weight; the cap is 24000
      local function weigh(t)
        local n = 100
        if t.granary then n = n + 30000 end
        if type(t.diag) == "table" then
          if t.diag.samplers then n = n + 20000 end
          if t.diag.events then n = n + 3000 end
          if t.diag.strings then n = n + 5000 end
          if t.diag.funcs then n = n + 9000 end
        end
        return n
      end
      ns.wow.encodeReport = function(t) return string.rep("x", weigh(t)), "raw" end
      local _, plain = ns.BuildReport({})
      assert.is_nil(plain.diag.samplers)                         -- no quest: the samplers go first, as before
      assert.truthy(plain.diag.funcs)
      assert.is_true(ns.Quests.Accept("Q-1"))
      local _, body = ns.BuildReport({})
      assert.is_true(body.truncated)
      assert.truthy(body.diag.samplers)                          -- a turn-in: they stay
      assert.is_nil(body.diag.strings)
      assert.is_nil(body.diag.events)
      assert.is_nil(body.diag.funcs)                             -- the API checks went, and 100 + 20000 fits
      assert.are.equal("Q-1", body.quests[1].id)
      -- and when nothing fits, the quests' ids still do
      ns.wow.encodeReport = function(t)
        local bare = not (t.diag or t.note or t.granary or t.addons) and not (t.quests and t.quests[1].seen)
        return string.rep("x", bare and 100 or 30000), "raw"
      end
      ctx.env:fire("PLAYER_MONEY")
      local _, least = ns.BuildReport({ note = "n" })
      assert.is_nil(least.diag)
      assert.is_nil(least.note)
      assert.are.equal("Q-1", least.quests[1].id)
      assert.is_nil(least.quests[1].seen)
    end, seen())
  end)
end)

-- (HC-103, the user 2026-12-13: "implement them but don't let them surface") the quests, dormant: the tab has no call,
-- no button, no "?"; there is no /hc quests; the report names no quest even when one was accepted; the tab's help and
-- tour and the Guide say nothing of them
describe("playtest quests, dormant", function()
  it("leave no trace in the game while dormant", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local Win = ns.Windows
      assert.is_true(ns.IsDormant("quests"))
      ctx.env:advance(3)
      for _, c in ipairs(ns.SlashList()) do assert.are_not.equal("quests", c.name) end
      ns.Quests.Accept("Q-1")                                       -- (an account that accepted one before)
      _G.SlashCmdList.HARDCOUNTERS("report")
      local f = Win.Content("report")
      assert.is_false(f.questCall:IsShown())
      assert.is_false(f.questBtn:IsShown())
      assert.are.equal("Interface\\Icons\\INV_Letter_15", Win.Def("report").icon)
      assert.is_nil(ns.ReportBody().quests)
      _G.SlashCmdList.HARDCOUNTERS("quests")                        -- unknown now: nothing opens the log
      assert.are.equal("report", ns.ReportFace())
      local help = ns.Help.For("report")
      assert.is_nil(help.what:lower():find("quest", 1, true))        -- (the page's first paragraph too)
      assert.truthy(help.what:find("with or without Diagnostics", 1, true))
      assert.is_true(#help.can >= 5)
      for _, s in ipairs(help.can) do assert.is_nil(s:find("{Quests}", 1, true)) end
      for _, s in ipairs(help.tour) do assert.are_not.equal("Nothing broke? Take a quest", s.title) end
      local page
      for _, p in ipairs(ns.Guide.Pages()) do if p.key == "feedback" then page = p.text() end end
      assert.truthy(page:find("Tell us how it feels", 1, true))
      assert.is_nil(page:find("Playtest quests", 1, true))
    end, seen())
  end)

  it("names them in the tab's help only when awake", function()
    UI.with(function(ctx)
      local what = ctx.hc.Help.For("report").what
      assert.truthy(what:find("It is also where the playtest quests are", 1, true))
      assert.truthy(what:find("we asked for. It is also", 1, true))
      assert.truthy(what:find("ourselves. It is there with or without Diagnostics", 1, true))
    end, { awake = { "quests" }, settings = seen().settings })
  end)

  it("leaves a quest accepted before as it was saved, at logout too", function()
    local sv = seen()
    sv.settings.global.quests = { accepted = { ["Q-9"] = { t = 1794650000, rev = 1, seen = { ["hc:money"] = 2 } } },
      done = {} }
    UI.with(function(ctx)
      local ns = ctx.hc
      assert.is_true(ns.IsDormant("quests"))
      ctx.env:advance(3)
      ctx.env:fire("PLAYER_MONEY")
      ctx.env:fire("PLAYER_LOGOUT")
      assert.are.same({ accepted = { ["Q-9"] = { t = 1794650000, rev = 1, seen = { ["hc:money"] = 2 } } }, done = {} },
        ns.globalSettings.quests)
    end, sv)
    -- awake, the same logout keeps what fired this session with the quest (the logic is kept, only asleep)
    sv = seen()
    sv.settings.global.quests = { accepted = { ["Q-9"] = { t = 1794650000, rev = 1 } }, done = {} }
    sv.awake = { "quests" }
    UI.with(function(ctx)
      ctx.env:advance(3)
      ctx.env:fire("PLAYER_LOGOUT")
      assert.is_table(ctx.hc.globalSettings.quests.accepted["Q-9"].seen)
    end, sv)
  end)
end)
