-- Chat lines (2026-12-04): the login line, lines held until it is out or a fight ends, first-time hints, the error
-- line, a dungeon's run kept, and the Options that govern them (UI/Slash.lua, DESIGN §17.17).
package.path = "tests/helpers/?.lua;" .. package.path
local UI = require("ui_boot")

--- Capture every line written to the first chat window from now on.
local function capture()
  local lines = {}
  _G.DEFAULT_CHAT_FRAME.AddMessage = function(_, text) lines[#lines + 1] = text end
  return lines
end

local function has(lines, text)
  for _, l in ipairs(lines) do if l:find(text, 1, true) then return true end end
  return false
end

local function seen(global)
  global = global or {}
  global.tutorialSeen, global.introSeen = true, true
  return { global = global }
end

describe("chat lines", function()
  it("logs in with one brief line: the version and /hc", function()
    UI.with(function(ctx)
      local lines = capture()
      ctx.env:advance(3)
      assert.are.equal(1, #lines)
      assert.truthy(has(lines, ctx.HC.VERSION))
      assert.truthy(has(lines, "/hc"))
      assert.are.equal(ctx.HC.VERSION, ctx.hc.globalSettings.lastVersion)
      assert.are.same({}, ctx.env.errors)
    end, { settings = seen() })
  end)

  it("says what it was updated from, once", function()
    UI.with(function(ctx)
      local lines = capture()
      ctx.env:advance(3)
      assert.are.equal(1, #lines)
      assert.truthy(has(lines, "updated to " .. ctx.HC.VERSION .. " (from 0.4.0-beta1)"))
      assert.are.same({}, ctx.env.errors)
    end, { settings = seen({ lastVersion = "0.4.0-beta1" }) })
  end)

  it("with Only news, leaves the version out (and says nothing when there is no news)", function()
    -- (0.6) this version's What's new already seen: "updated to X: /hc news..." is news, and would name the version
    local fh = assert(io.open("HardCounters/Core/Init.lua", "rb"))
    local version = fh:read("*a"):match('HC%.VERSION = "([^"]+)"')
    fh:close()
    local s = seen({ newsSeen = version })
    s.profiles = { Default = { loginLine = "news" } }
    UI.with(function(ctx)
      local lines = capture()
      ctx.env:advance(3)
      assert.is_false(has(lines, ctx.HC.VERSION))      -- (the packs' new trackers may be news here)
      ctx.env:fire("PLAYER_LOGOUT")
    end, { settings = s })
    UI.with(function(ctx)
      local lines = capture()
      ctx.env:advance(3)
      assert.are.same({}, lines)
      assert.are.same({}, ctx.env.errors)
    end, { settings = s })
  end)

  it("gathers the news into the one line (a new character: its pocket on screen)", function()
    UI.with(function(ctx)
      local lines = capture()
      ctx.env:advance(3)
      assert.are.equal(1, #lines)
      assert.truthy(has(lines, ctx.HC.VERSION))
      assert.truthy(has(lines, "your pocket board is on your screen"))
      assert.are.same({}, ctx.env.errors)
    end, { newCharacter = true, settings = seen() })
  end)

  it("says nothing at a reload with no news", function()
    UI.with(function(ctx)
      ctx.env:advance(3)
      local lines = capture()
      ctx.env:fire("PLAYER_ENTERING_WORLD", false, true)
      ctx.env:advance(3)
      assert.are.same({}, lines)
      assert.are.same({}, ctx.env.errors)
    end, { settings = seen() })
  end)

  it("holds a line it wasn't asked for until the login line is out, and until a fight ends", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      local lines = capture()
      ns.Notify("important", "first warning")
      assert.are.same({}, lines)
      ctx.env:advance(3)
      assert.are.equal(2, #lines)
      assert.truthy(lines[1]:find(ctx.HC.VERSION, 1, true))
      assert.truthy(lines[2]:find("first warning", 1, true))
      _G.InCombatLockdown = function() return true end
      ns.Notify("important", "in a fight")
      ns.LoginNews("later news")
      assert.are.equal(2, #lines)
      _G.InCombatLockdown = function() return false end
      ctx.env:fire("PLAYER_REGEN_ENABLED")
      assert.are.equal(4, #lines)
      assert.truthy(lines[3]:find("in a fight", 1, true))
      assert.truthy(lines[4]:find("Later news", 1, true))      -- (a line of its own: capitalized)
      assert.are.same({}, ctx.env.errors)
    end, { settings = seen() })
  end)

  it("gives a hint once per account; Options can switch hints off or show them again", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      ctx.env:advance(3)
      local lines = capture()
      ns.Hint("x", "a hint %s", "here")
      ns.Hint("x", "a hint %s", "here")
      assert.are.equal(1, #lines)
      assert.truthy(has(lines, "a hint here"))
      ns.ResetHints()
      ns.settings.chatHints = false
      ns.Hint("x", "a hint")
      assert.are.equal(1, #lines)
      ns.settings.chatHints = true
      ns.Hint("x", "a hint")
      assert.are.equal(2, #lines)
      ns.settings.chatRuns = false
      ns.Notify("run", "a run")
      assert.are.equal(2, #lines)
      assert.are.same({}, ctx.env.errors)
    end, { settings = seen() })
  end)

  it("says a caught error once a session when nothing else shows it", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      ctx.env:advance(3)
      local lines = capture()
      ns.Error("boom")
      ns.Error("boom again")
      assert.are.equal(1, #lines)
      assert.truthy(has(lines, "/hc report"))
      ctx.env.errors = {}
    end, { settings = seen() })
    UI.with(function(ctx)
      local ns = ctx.hc
      ctx.env:advance(3)
      local lines = capture()
      rawset(_G, "BugGrabber", {})
      ns.Error("boom")
      rawset(_G, "BugGrabber", nil)
      assert.are.same({}, lines)
      ctx.env.errors = {}
    end, { settings = seen() })
  end)

  it("says when a dungeon's visit is kept as a bookmark, not a span kept by hand", function()
    local saved = { IsInInstance = rawget(_G, "IsInInstance"), GetInstanceInfo = rawget(_G, "GetInstanceInfo") }
    local ok, err = pcall(UI.with, function(ctx)
      local HC = ctx.HC
      ctx.env:advance(3)
      local lines = capture()
      local line = HC:DrawLine("Strat")
      ctx.env:advance(400)
      assert.truthy(HC:KeepSpan(line, "now", "Strat"))
      assert.is_false(has(lines, "kept as bookmark"))
      local inside = false
      rawset(_G, "IsInInstance", function() if inside then return true, "party" end return false, "none" end)
      rawset(_G, "GetInstanceInfo", function() return "Deadmines", "party", 1, "", 5, 0, false, inside and 36 or 0 end)
      inside = true
      ctx.env:fire("ZONE_CHANGED_NEW_AREA")
      ctx.env:advance(400)
      inside = false
      ctx.env:fire("ZONE_CHANGED_NEW_AREA")
      assert.truthy(has(lines, "Deadmines: kept as bookmark #"))
      assert.are.same({}, ctx.env.errors)
    end, { settings = seen() })
    for k, v in pairs(saved) do rawset(_G, k, v) end
    if not ok then error(err, 0) end
  end)

  it("lists the chat windows without the combat log, and falls back to the first", function()
    UI.with(function(ctx)
      local ns = ctx.hc
      rawset(_G, "GetChatWindowInfo", function(i)
        local names = { "General", "Combat Log", "Loot" }
        return names[i], 14, 1, 1, 1, 1, i <= 3, false, i <= 3
      end)
      local loot = { AddMessage = function() end }
      rawset(_G, "ChatFrame3", loot)
      assert.are.same({ [1] = "General", [3] = "Loot" }, ns.ChatFrameChoices())
      ns.settings.chatFrame = 3
      assert.are.equal(loot, ns.ChatFrame())
      ns.settings.chatFrame = 2
      assert.are.equal(_G.DEFAULT_CHAT_FRAME, ns.ChatFrame())
      ns.settings.chatFrame = 5
      assert.are.equal(_G.DEFAULT_CHAT_FRAME, ns.ChatFrame())
      rawset(_G, "GetChatWindowInfo", nil)
      rawset(_G, "ChatFrame3", nil)
      assert.are.same({}, ctx.env.errors)
    end, { settings = seen() })
  end)
end)
