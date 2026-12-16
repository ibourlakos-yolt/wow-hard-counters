-- The What's new tab (the owner, 2026-12-16: "add a changelog tab-panel somewhere in the HC main panel"): what
-- changed in each version, newest first, from Core/ChangelogData.lua (written from CHANGELOG.md by
-- tools\gen-changelog.ps1: the newest six versions). One scrolling column: a gold heading per version, its sections
-- as sub-headings, bullets with a hanging indent. At the bottom, where the older versions are, and Copy link.
-- /hc news opens it (/hc changelog too, unlisted). After an update, the login line says so once per account
-- (ns.globalSettings.newsSeen: the version whose news the player was told of; opening the tab sets it too).
-- Plain frames only: font strings, a scroll frame, Widgets.VScroll and a button, as the Guide.
-- luacheck: no max line length
local ADDON, ns = ...

local HC, L, Wd = ns.HC, ns.L, ns.Widgets
local format, floor, max, min, ceil = string.format, math.floor, math.max, math.min, math.ceil

local ID = "changelog"
local LINK = "https://github.com/ibourlakos-yolt/wow-hard-counters/blob/main/CHANGELOG.md"
local DOT = "\194\183"                         -- the middle dot (Latin-1: the default fonts have it)
local INDENT, BOTTOM_H = 22, 30
-- the space above each kind of line, and its font
local KIND = {
  version = { gap = 18, font = "GameFontNormalLarge" },
  p       = { gap = 6, font = "GameFontHighlight" },
  section = { gap = 12, font = "GameFontNormal" },
  item    = { gap = 5, font = "GameFontHighlight" },
}

local content
local Changelog = {}
ns.Changelog = Changelog

local function gold(s) return "|cffffd100" .. s .. "|r" end
local function grey(s) return "|cff909090" .. s .. "|r" end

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

local function setScroll(off)
  local f = content
  off = max(0, min(floor((off or 0) + 0.5), f.range or 0))
  f.off = off
  f.scroll:SetVerticalScroll(off)
  f.bar:SetOffset(off)
end

--- A font string's height once wrapped to width w (the game measures it; a client that can't gets an estimate).
local function heightOf(fs, text, w)
  local h = fs.GetStringHeight and fs:GetStringHeight()
  if type(h) == "number" and h > 0 then return h end
  local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  return ceil(max(#plain * 6, 1) / max(w, 60)) * 14
end

--- Wrap every line to the pane's width, stack them, and work out how far it scrolls.
local function layout()
  local f = content
  if not f then return end
  local w, h = f.scroll:GetWidth(), f.scroll:GetHeight()
  if type(w) ~= "number" or w < 50 then w = 600 end
  if type(h) ~= "number" or h < 50 then h = 380 end
  local y = 4
  for i, row in ipairs(f.rows) do
    local k = KIND[row.kind]
    if i > 1 then y = y + k.gap end
    local x = row.kind == "item" and INDENT or 4
    local tw = w - x - 10
    row.fs:ClearAllPoints()
    row.fs:SetPoint("TOPLEFT", x, -y)
    row.fs:SetWidth(tw)
    if row.dot then
      row.dot:ClearAllPoints()
      row.dot:SetPoint("TOPLEFT", x - 10, -y)
    end
    y = y + heightOf(row.fs, row.text, tw)
  end
  y = y + 8
  f.child:SetSize(w, max(y, 1))
  f.range = max(0, floor(y - h + 0.5))
  f.bar:SetRange(f.range)
  setScroll(min(f.off or 0, f.range))
end

--- The player has seen this version's news.
local function markSeen()
  if type(ns.globalSettings) == "table" then ns.globalSettings.newsSeen = HC.VERSION end
end

local function build(f)
  content = f
  f.scroll = CreateFrame("ScrollFrame", nil, f)
  f.scroll:SetPoint("TOPLEFT", 12, -8)
  f.scroll:SetPoint("BOTTOMRIGHT", -18, BOTTOM_H + 4)
  f.child = CreateFrame("Frame", nil, f.scroll)
  f.child:SetSize(1, 1)
  f.scroll:SetScrollChild(f.child)
  f.scroll:EnableMouseWheel(true)
  f.scroll:SetScript("OnMouseWheel", function(_, delta) setScroll((f.off or 0) - (delta or 0) * 48) end)
  f.bar = Wd.VScroll(f, setScroll)
  f.bar:SetPoint("TOPRIGHT", -2, -8)
  f.bar:SetPoint("BOTTOMRIGHT", -2, BOTTOM_H + 4)
  -- one font string a line (the data is fixed for the session: made once, laid out again at each resize)
  f.rows = {}
  for _, line in ipairs(Changelog.Lines()) do
    local fs = f.child:CreateFontString(nil, "OVERLAY", KIND[line.kind].font)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    if fs.SetWordWrap then fs:SetWordWrap(true) end
    local text = line.text
    if line.kind == "version" then text = gold(line.text)
    elseif line.kind == "p" or line.kind == "item" then fs:SetSpacing(2) end
    fs:SetText(text)
    local row = { kind = line.kind, text = line.text, fs = fs }
    if line.kind == "item" then
      row.dot = f.child:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      row.dot:SetText(DOT)
    end
    f.rows[#f.rows + 1] = row
  end
  -- the bottom: where the older versions are
  f.older = Wd.Text(f, "GameFontHighlightSmall", "BOTTOMLEFT", 14, 11)
  f.older:SetText(grey(L["Older versions: CHANGELOG.md on the project page"]))
  f.copy = Wd.Button(f, L["Copy link"], 96, function()
    if ns.ShowCopyBox then ns.ShowCopyBox(L["Hard Counters: the whole changelog"], LINK) end
  end)
  f.copy:SetHeight(22)
  f.copy:SetPoint("LEFT", f.older, "RIGHT", 10, 0)
  Wd.RichTip(f.copy, function() return { title = L["The whole changelog"],
    text = L["Every version of Hard Counters, on the project page. Addons can't open a browser: this shows the address to copy (Ctrl+C) and paste in yours."] } end)
  f:SetScript("OnSizeChanged", layout)
  f.off = 0
  layout()
end

ns.Windows.Register(ID, {
  title = L["What's new"], icon = "Interface\\Icons\\INV_Scroll_03", tabOrder = 6,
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

ns.AddSlash("news", function() Changelog.Show(true) end, L["the What's new tab: what changed in this version and the ones before"])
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
    "Scroll with the mouse wheel: each version is a gold heading, its changes grouped under titles.",
    "{Copy link} shows the address of the whole changelog, every version, to copy and paste in your browser.",
    "Open it from chat: /hc news. After an update, the login line says so once.",
  },
  effect = "Nothing here changes your game: it is for reading. Read it after an update: a change may move a button you use, or ask for a game restart.",
  tour = {
    { title = "Newest first", text = "The top is the newest version. Each change starts with what it is in gold, then how it works now." },
    { title = "Older versions", text = "Only the last six versions are here. {Copy link}, at the bottom, gives the address of the whole changelog." },
  },
})
