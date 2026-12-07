-- Playtest quests (Core/Quests.lua, Core/QuestData.lua, UI/Quests.lua): the list's data, the hidden quest log tab
-- and how it is found, accepting and turning in, and what a report says about the quests (body.quests).
package.path = "tests/helpers/?.lua;" .. package.path
local UI = require("ui_boot")

-- a fresh saved-settings table for each test (AceDB keeps the one it is given)
local function seen() return { settings = { global = { tutorialSeen = true, introSeen = true } } } end

local function capture()
  local lines = {}
  _G.DEFAULT_CHAT_FRAME.AddMessage = function(_, text) lines[#lines + 1] = text end
  return lines
end

local function has(lines, text)
  for _, l in ipairs(lines) do if l:find(text, 1, true) then return true end end
  return false
end

local function contains(list, v)
  for _, x in ipairs(list) do if x == v then return true end end
  return false
end

local function click(b) b:GetScript("OnClick")(b) end

describe("playtest quests", function()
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

  it("hides the quest log until /hc quests finds it, and hides it again on /hc quests hide", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local Win, Q = ns.Windows, ns.Quests
      local lines = capture()
      ctx.env:advance(3)
      Win.ShowMain(true)
      local main = _G.HardCountersMain
      assert.is_false(Q.Found())
      assert.is_false(contains(main.sideList, "quests"))
      assert.is_false(Win.Show("quests", true))                -- nothing to select while it is hidden
      for _, c in ipairs(ns.SlashList()) do assert.are_not.equal("quests", c.name) end

      _G.SlashCmdList.HARDCOUNTERS("quests")
      assert.is_true(Q.Found())
      assert.is_true(contains(main.sideList, "quests"))
      assert.are.equal("quests", main.sideList[#main.sideList])   -- last down the side, after the Guide
      assert.is_true(Win.IsShown("quests"))
      assert.truthy(has(lines, "You found the quest log"))
      local listed = false
      for _, c in ipairs(ns.SlashList()) do if c.name == "quests" then listed = true end end
      assert.is_true(listed)
      local n = #lines
      _G.SlashCmdList.HARDCOUNTERS("quests")                    -- found already: no second fanfare
      assert.are.equal(n, #lines)

      _G.SlashCmdList.HARDCOUNTERS("quests hide")
      assert.is_false(Q.Found())
      assert.is_false(contains(main.sideList, "quests"))
      assert.is_false(Win.IsShown("quests"))
      assert.are_not.equal("quests", Win.Selected())
    end, seen())
  end)

  it("stays found across a reload: the tab is there at the next login", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      assert.is_true(ns.Quests.Found())
      ns.Windows.ShowMain(true)
      assert.is_true(contains(_G.HardCountersMain.sideList, "quests"))
      local listed = false
      for _, c in ipairs(ns.SlashList()) do if c.name == "quests" then listed = true end end
      assert.is_true(listed)
    end, { settings = { global = { tutorialSeen = true, introSeen = true, quests = { found = true } } } })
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

  it("hints at the quest log once, in a beta, when Problems & Feedback opens", function()
    UI.with(function(ctx)
      local lines = capture()
      ctx.env:advance(3)
      _G.SlashCmdList.HARDCOUNTERS("report")
      assert.truthy(has(lines, "/hc quests"))
      local n = #lines
      ctx.hc.Windows.ShowMain(false)
      _G.SlashCmdList.HARDCOUNTERS("report")
      assert.are.equal(n, #lines)
    end, seen())
  end)
end)
