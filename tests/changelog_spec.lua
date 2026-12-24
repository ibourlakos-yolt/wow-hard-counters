-- The What's new tab (UI/Changelog.lua; the owner, 2026-12-16): the newest versions of CHANGELOG.md, as
-- tools\gen-changelog.ps1 writes them into Core/ChangelogData.lua, in a tab of the main window; /hc news; one piece
-- of the login line after an update. And the sync test: a CHANGELOG.md edited without running the tool fails here.
require("bootstrap")
local UI = require("ui_boot")
local F = require("files")

local function click(b) b:GetScript("OnClick")(b, "LeftButton") end

local function capture()
  local lines = {}
  _G.DEFAULT_CHAT_FRAME.AddMessage = function(_, text) lines[#lines + 1] = text end
  return lines
end

local function has(lines, text)
  for _, l in ipairs(lines) do if l:find(text, 1, true) then return true end end
  return false
end

--- Load the generated data alone, engine-free: ns.ChangelogData.
local function data()
  local ns = {}
  assert(loadfile("HardCounters/Core/ChangelogData.lua"))("HardCounters", ns)
  return ns.ChangelogData
end

local STALE = "Core/ChangelogData.lua is out of date: run tools\\gen-changelog.ps1"

describe("the changelog data", function()
  -- (the sync test) CHANGELOG.md's first six "## " entries, parsed here, against what the tool wrote
  it("has CHANGELOG.md's newest versions, dates, sections and bullets, in order", function()
    local md = assert(F.read("CHANGELOG.md")):gsub("\r\n", "\n")
    local want, cur, total = {}, nil, 0
    for line in (md .. "\n"):gmatch("([^\n]*)\n") do
      local v, date = line:match("^## (%S+)%s*%((%d%d%d%d%-%d%d%-%d%d)%)%s*$")
      if not v then v = line:match("^## (%S+)%s*$") end
      if v then
        total = total + 1
        cur = total <= 6 and { version = v, date = date, sections = 0, bullets = 0 } or nil
        want[#want + 1] = cur
      elseif cur and line:match("^### ") then
        cur.sections = cur.sections + 1
      elseif cur and line:match("^%- ") then
        cur.bullets = cur.bullets + 1
      end
    end
    local d = data()
    assert.are.equal(total, d.source, STALE)
    assert.are.equal(#want, #d, STALE)
    for i, w in ipairs(want) do
      local v = d[i]
      assert.are.equal(w.version, v.version, STALE)
      assert.are.equal(w.date, v.date, STALE)
      assert.are.equal(w.sections, #v.sections, STALE .. " (" .. w.version .. ": sections)")
      local bullets = 0
      for _, s in ipairs(v.sections) do
        for _, it in ipairs(s.items) do if type(it) == "string" then bullets = bullets + 1 end end
      end
      for _, it in ipairs(v.intro or {}) do if type(it) == "string" then bullets = bullets + 1 end end
      assert.are.equal(w.bullets, bullets, STALE .. " (" .. w.version .. ": bullets)")
    end
  end)

  it("keeps six versions at most, in text the game's fonts can draw", function()
    local d = data()
    assert.is_true(#d >= 1 and #d <= 6)
    local n = 0
    local function check(s, where)
      n = n + 1
      assert.is_string(s, where)
      assert.is_nil(s:find("**", 1, true), where .. ": bold markers")
      assert.is_nil(s:find("`", 1, true), where .. ": a backtick")
      assert.is_nil(s:find("%]%(", 1), where .. ": a link")
      -- every "|" is a colour code, its end, or doubled
      local rest = s:gsub("||", ""):gsub("|cff%x%x%x%x%x%x", ""):gsub("|r", "")
      assert.is_nil(rest:find("|", 1, true), where .. ": a lone |")
      -- UTF-8 within Latin-1 only: ASCII, or a two-byte sequence led by \194 or \195
      local bad = s:gsub("[\194\195][\128-\191]", ""):find("[\128-\255]")
      assert.is_nil(bad, where .. ": a character past Latin-1")
    end
    for _, v in ipairs(d) do
      check(v.version, "version")
      for _, it in ipairs(v.intro or {}) do check(type(it) == "table" and it.p or it, v.version .. " intro") end
      for _, s in ipairs(v.sections) do
        check(s.title, v.version .. " section")
        for _, it in ipairs(s.items) do check(type(it) == "table" and it.p or it, v.version .. ": " .. s.title) end
      end
    end
    assert.is_true(n > 20)
  end)
end)

describe("the What's new tab", function()
  local SEEN = function() return { settings = { global = { tutorialSeen = true, introSeen = true } } } end

  it("is a tab with no row in the window's list; /hc news and /hc changelog open it; newest first, this version marked", function()
    UI.with(function(ctx)
      local ns, HC = ctx.hc, ctx.HC
      local Win, C = ns.Windows, ns.Changelog
      local def = Win.Def("changelog")
      assert.are.equal("What's new", def.title)
      assert.is_false(def.rail)                                     -- (2026-12-24) no row in the list of tabs
      assert.truthy(def.about:find("newest first", 1, true))
      local listed
      for _, c in ipairs(ns.SlashList()) do
        if c.name == "news" then listed = c.help end
        assert.are_not.equal("changelog", c.name)                    -- (unlisted)
      end
      assert.truthy(listed:find("what changed in this version and the ones before", 1, true))
      _G.SlashCmdList.HARDCOUNTERS("news")
      assert.is_true(Win.IsShown("changelog"))
      Win.ShowMain(false)
      assert.is_false(Win.IsShown("changelog"))
      _G.SlashCmdList.HARDCOUNTERS("changelog")
      assert.is_true(Win.IsShown("changelog"))
      HC:ToggleChangelog()
      assert.is_false(Win.IsShown("changelog"))
      HC:ToggleChangelog()
      assert.is_true(Win.IsShown("changelog"))
      -- the lines: the newest version first, its sections and items under it
      local lines = C.Lines()
      local d = ns.ChangelogData
      assert.are.equal("version", lines[1].kind)
      assert.truthy(lines[1].text:find(d[1].version == "Next" and "Next" or d[1].version, 1, true))
      local kinds, versions = {}, 0
      for _, l in ipairs(lines) do
        kinds[l.kind] = true
        if l.kind == "version" then versions = versions + 1 end
      end
      assert.are.equal(#d, versions)
      assert.is_true(kinds.section and kinds.item and true)
      -- the running version is marked: the data says which ones, here with this build's version among them
      -- (the newest entry is this build's own once a release is cut: move the mark off it for the check)
      d[1].version = "9.9.9-next"
      d[2].version = HC.VERSION
      lines = C.Lines()
      local marked = {}
      for _, l in ipairs(lines) do if l.current then marked[#marked + 1] = l end end
      assert.are.equal(1, #marked)
      assert.are.equal(HC.VERSION, marked[1].version)
      assert.truthy(marked[1].text:find("(this version)", 1, true))
      assert.is_nil(lines[1].text:find("(this version)", 1, true))
      -- the page: one font string a line, laid out again at a resize, the wheel scrolls; Copy link shows the address
      local f = C.Content()
      assert.is_true(#f.rows == #lines)
      f.scroll:SetSize(600, 200)
      f:GetScript("OnSizeChanged")(f)
      assert.is_true(f.range > 0)
      f.scroll:GetScript("OnMouseWheel")(f.scroll, -1)
      assert.are.equal(48, f.off)
      f.scroll:GetScript("OnMouseWheel")(f.scroll, 5)
      assert.are.equal(0, f.off)
      assert.truthy(f.older:GetText():find("Older versions: CHANGELOG.md on the project page", 1, true))
      local shown
      local real = ns.ShowCopyBox
      ns.ShowCopyBox = function(title, text) shown = { title, text } end
      click(f.copy)
      ns.ShowCopyBox = real
      assert.are.equal("https://github.com/ibourlakos-yolt/wow-hard-counters/blob/main/CHANGELOG.md", shown[2])
      assert.are.equal(HC.VERSION, ns.globalSettings.newsSeen)        -- opening it is seeing the news
      assert.are.same({}, ctx.env.errors)
    end, SEEN())
  end)

  it("says once in the login line that the version changed, never twice, never on a new install", function()
    -- an account that knew an older version: the login line says where to read about it, once
    local sv = { global = { tutorialSeen = true, introSeen = true, newsSeen = "0.0.1-alpha1" } }
    UI.with(function(ctx)
      local lines = capture()
      ctx.env:advance(3)
      assert.are.equal(1, #lines)
      assert.truthy(has(lines, "updated to " .. ctx.HC.VERSION .. ": /hc news says what changed"))
      assert.are.equal(ctx.HC.VERSION, ctx.hc.globalSettings.newsSeen)
      ctx.env:fire("PLAYER_LOGOUT")
    end, { settings = sv })
    -- the next login: nothing more
    UI.with(function(ctx)
      local lines = capture()
      ctx.env:advance(3)
      assert.is_false(has(lines, "/hc news"))
    end, { settings = sv })
    -- after an update the login line already names ("updated to X (from Y)"): only where to read
    UI.with(function(ctx)
      local lines = capture()
      ctx.env:advance(3)
      assert.are.equal(1, #lines)
      assert.truthy(has(lines, "(from 0.4.0-beta1)"))
      assert.truthy(has(lines, "/hc news says what changed"))
      assert.is_false(has(lines, ctx.HC.VERSION .. ": /hc news"))
    end, { settings = { global = { tutorialSeen = true, introSeen = true, lastVersion = "0.4.0-beta1" } } })
    -- a returning character from before the news (nothing seen yet): told
    UI.with(function(ctx)
      local lines = capture()
      ctx.env:advance(3)
      assert.truthy(has(lines, "/hc news says what changed"))
    end, { settings = { global = { tutorialSeen = true, introSeen = true } } })
    -- a new install (nothing seen, a character Hard Counters never saw): nothing to catch up on, marked seen silently
    UI.with(function(ctx)
      local lines = capture()
      ctx.env:advance(3)
      assert.is_false(has(lines, "/hc news"))
      assert.are.equal(ctx.HC.VERSION, ctx.hc.globalSettings.newsSeen)
      assert.are.same({}, ctx.env.errors)
    end, { newCharacter = true, settings = { global = { tutorialSeen = true, introSeen = true } } })
    -- a reload says nothing of it
    UI.with(function(ctx)
      ctx.env:advance(3)
      ctx.hc.globalSettings.newsSeen = "0.0.1-alpha1"
      local lines = capture()
      ctx.env:fire("PLAYER_ENTERING_WORLD", false, true)
      ctx.env:advance(3)
      assert.is_false(has(lines, "/hc news"))
    end, SEEN())
  end)
end)
