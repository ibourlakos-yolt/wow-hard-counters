-- The What's new tab (the owner, 2026-12-16: "add a changelog tab-panel somewhere in the HC main panel"): what
-- changed in each version, newest first, from Core/ChangelogData.lua (written from CHANGELOG.md by
-- tools\gen-changelog.ps1: the newest six versions). One scrolling column: a heading per version, its sections
-- as sub-headings, bullets with a hanging indent. At the bottom, where the older versions are, and Copy link.
-- /hc news opens it (/hc changelog too, unlisted). After an update, the login line says so once per account
-- (ns.globalSettings.newsSeen: the version whose news the player was told of; opening the tab sets it too).
-- (2026-12-18, Sword Coast step 5) On parchment, drawn with the kit (UI/Kit.lua): one K.Reader, a version as a
-- title and a section as a heading in the display face, bullets with a hanging indent. The data's bold is written
-- in gold (the generator's, for a dark ground): drawn here in the paper's name colour.
-- luacheck: no max line length
local ADDON, ns = ...

local HC, L, Wd, K = ns.HC, ns.L, ns.Widgets, ns.Kit
local format = string.format

local ID = "changelog"
local GROUND = "parchment"                     -- (a page you read)
local LINK = "https://github.com/ibourlakos-yolt/wow-hard-counters/blob/main/CHANGELOG.md"
local BOTTOM_H = 30
-- a line's kind as a block of the reader
local KIND = { version = "title", section = "head", p = "p", item = "item" }
local BOLD = "|cffffd100"                      -- what tools\gen-changelog.ps1 writes for **bold**
local content
local Changelog = {}
ns.Changelog = Changelog

--- The laid-out lines, newest version first: { { kind = "version"|"section"|"item"|"p", text, current } }. A version's
--- line has current = true when it is the running one (its text then says so).
function Changelog.Lines()
  local out = {}
  local data = ns.ChangelogData or {}
  local function items(list)
    for _, it in ipairs(list or {}) do
      if type(it) == "table" then out[#out + 1] = { kind = "p", text = tostring(it.p or "") }
      else out[#out + 1] = { kind = "item", text = tostring(it) } end
    end
  end
  for _, v in ipairs(data) do
    local current = v.version == HC.VERSION
    local text
    if v.version == "Next" then text = L["Next (not released yet)"]
    else text = v.date and (v.version .. "   " .. v.date) or v.version end
    if current then text = text .. "   " .. L["(this version)"] end
    out[#out + 1] = { kind = "version", text = text, current = current or nil, version = v.version }
    items(v.intro)
    for _, s in ipairs(v.sections or {}) do
      out[#out + 1] = { kind = "section", text = tostring(s.title or "") }
      items(s.items)
    end
  end
  return out
end

---------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------

--- Wrap every line to the pane's width again.
local function layout()
  if content and content.reader then content.reader:Layout() end
end

--- The player has seen this version's news.
local function markSeen()
  if type(ns.globalSettings) == "table" then ns.globalSettings.newsSeen = HC.VERSION end
end

--- What's new on parchment (Sword Coast step 5).
local function build(f)
  content = f
  if not K then Wd.NeedsRestart(f); return end
  K.Ground(f, GROUND)
  local M = K.M
  f.off, f.range = 0, 0
  f.reader = K.Reader(f, { ground = GROUND, onChange = function(r) f.off, f.range = r.off, r.range end })
  f.reader:SetPoint("TOPLEFT", f, "TOPLEFT", M.margin, -M.margin)
  f.reader:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -M.margin, BOTTOM_H + 6)
  f.scroll, f.bar = f.reader.scroll, f.reader.bar
  -- the data is fixed for the session: its blocks are made once, laid out again at each resize
  local blocks, bold = {}, K.Code("name", GROUND)
  for i, line in ipairs(Changelog.Lines()) do
    local text = line.text:gsub(BOLD, bold)
    blocks[i] = { kind = KIND[line.kind] or "p", text = text }
  end
  f.reader:SetBlocks(blocks)
  f.rows = f.reader.rows
  -- the bottom: where the older versions are
  f.older = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  K.Face(f.older, "body", GROUND)
  f.older:SetTextColor(K.Color("faint", GROUND))
  f.older:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", M.margin + 2, 13)
  f.older:SetText(L["Older versions: CHANGELOG.md on the project page"])
  f.copy = K.Action(f, L["Copy link"], function() return { title = L["The whole changelog"],
    text = L["Every version of Hard Counters, on the project page. Addons can't open a browser: this shows the address to copy (Ctrl+C) and paste in yours."],
    click = L["Click: show the address."] } end,
    function(self)
      if ns.ShowCopyBox then ns.ShowCopyBox(L["Hard Counters: the whole changelog"], LINK, self) end
    end, { width = 96, ground = GROUND })
  f.copy:SetPoint("LEFT", f.older, "RIGHT", 10, 0)
  f:SetScript("OnSizeChanged", layout)
  layout()
end

ns.Windows.Register(ID, {
  -- (2026-12-24) no row in the window's list of tabs: the Help menu, the Overview's top line and /hc news open it
  title = L["What's new"], icon = "Interface\\Icons\\INV_Scroll_03", rail = false,
  about = L["What changed in each version of Hard Counters, newest first."],
  width = 720, height = 440, minWidth = 560, minHeight = 320,
  build = build,
  onShow = function()
    markSeen()
    layout()
    C_Timer.After(0, layout)                            -- once the pane has its size
  end,
})

--- Open the tab (show nil toggles).
function Changelog.Show(show)
  ns.Windows.Show(ID, show)
  if show ~= false then markSeen() end
end
function Changelog.Content() return content end
function Changelog.Link() return LINK end
ns.ShowChangelog = Changelog.Show
function HC:ToggleChangelog() Changelog.Show(nil) end

ns.AddSlash("news", function() Changelog.Show(true) end, L["What's new: what changed in this version and the ones before"])
ns.AddSlash("changelog", function() Changelog.Show(true) end)                         -- (not listed)

-- After an update: one piece of the login line, once per version for the account. A new install (no news seen yet,
-- a character Hard Counters never saw) has nothing to catch up on: it is marked seen without a word.
ns.On("PLAYER_ENTERING_WORLD", function(_, isInitialLogin)
  if not isInitialLogin then return end
  local G = ns.globalSettings
  if type(G) ~= "table" or G.newsSeen == HC.VERSION then return end
  local fresh = G.newsSeen == nil and not ns.knownCharacter
  G.newsSeen = HC.VERSION
  if fresh or not ns.LoginNews then return end
  -- the login line already says "updated to X (from Y)" after an update it saw: then only where to read about it
  local said = type(G.lastVersion) == "string" and G.lastVersion ~= HC.VERSION
  ns.LoginNews(said and L["/hc news says what changed"] or format(L["updated to %s: /hc news says what changed"], HC.VERSION))
end, "Changelog")

-- This tab's help and tour (UI/Help.lua): change them with the tab.
local _ = ns.Help and ns.Help.Register(ID, {
  what = "What's new lists what changed in each version of Hard Counters, newest first: the last six versions, as the changelog on the project page has them. The version you are running is marked (this version).",
  can = {
    "Scroll with the mouse wheel: each version is a heading, its changes grouped under smaller ones.",
    "{Copy link} shows the address of the whole changelog, every version, to copy and paste in your browser.",
    "Open it from the {Help} menu, from the link on the Overview's top line, or with /hc news. After an update, the login line says so once.",
  },
  effect = "Nothing here changes your game: it is for reading. Read it after an update: a change may move a button you use, or ask for a game restart.",
  tour = {
    { title = "Newest first", text = "The top is the newest version. Each change starts with what it is, in dark red, then how it works now." },
    { title = "Older versions", text = "Only the last six versions are here. {Copy link}, at the bottom, gives the address of the whole changelog." },
  },
})
