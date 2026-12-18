-- The Packs tab (the user, 2026-11-25): where a player chooses which packs they want, inside the Hard Counters
-- window instead of the game's AddOns list. A pack is an addon of the Hard Counters group (Farmer, Character Stats,
-- Traveler, Diagnostics; any other author's with `## Group: HardCounters`); Hard Counters Basic (gold and XP) is
-- built in and always on. One row per pack: a tick, its name, what it adds, its state. A tick tells the game at once
-- (C_AddOns.EnableAddOn / DisableAddOn for this character): a pack is loaded or unloaded only at a reload, so Reload
-- now shows as soon as a tick differs from what is loaded (a /reload by hand does the same).
-- (0.4.0) "Use these packs" is gone: its only job was to switch a pack's trackers on, and a tracker now goes on, with
-- daily history, when a tile of it is placed (Core/Trackers.lua ActivateTracker). A tick is the choice:
-- `globalSettings.packsChosen` is set by it; until then the Boards tab and the tutorial's packs step remind a new
-- player of this tab.
-- Unverified in game (2026-11-25): EnableAddOn / DisableAddOn by folder name for one character, and ReloadUI from
-- our own button's click. Both are wrapped (Core/WoW.lua): a refused call leaves the row saying "use the game's
-- AddOns list".
-- (0.5.0, E3 "read through") A row's whole notes and version in its tooltip; why a pack can't load ("needs ...");
-- a warning before unticking a pack whose readings are on your tiles; "trackers counting"; the ticks are for this
-- character; the version after the title, amber when one of our packs doesn't match Hard Counters; a row menu
-- (right-click, or its "..."): Turn on or off, Its trackers, Its ready-made boards; Diagnostics last, under Tools.
-- (2026-12-18, Sword Coast step 7) On parchment, drawn with the kit: a box of packs and a box of tools, a pack's name
-- in the display face, its tick a bare square (filled: wanted on this character), its menu a field with a caret,
-- its state in the paper's good, caution and bad colours; Reload now a plate, the way to the Explorer a link.
-- luacheck: no max line length (prose)
local ADDON, ns = ...

local HC, L, Wd, K = ns.HC, ns.L, ns.Widgets, ns.Kit
local format = string.format

local ID = "packs"
local GROUND = "parchment"                       -- (a page you read and tick)
local ROW_H = 46
local MIN_W, MIN_H = 600, 360

-- The packs that come in Hard Counters' own download: their version should be Hard Counters' own
local OURS = { HardCounters_Farmer = true, HardCounters_CharacterStats = true, HardCounters_Traveler = true,
  HardCounters_Diagnostics = true }
-- Listed last, under "Tools": it adds no numbers
local TOOLS = { HardCounters_Diagnostics = true }

local Packs = {}
ns.Packs = Packs

local content
local rows = {}
local ticks = {}                 -- addon folder -> the tick as the player set it in this tab (nil: its state)
local contentH = MIN_H
local refresh

local function G() return ns.globalSettings or {} end

--- Right-click: the shared helper (Widgets.RightMenu, D0). itemsFn() -> the menu's items.
local function rightMenu(frame, itemsFn) return ns.Widgets.RightMenu(frame, itemsFn) end

--- "0.4.0-beta2" against "0.5.0-beta1": -1, 0 or 1 (numbers first, then a release beats a test build, then
--- alpha < beta < rc by name). nil when either isn't a version.
local function compareVersions(a, b)
  local function parts(v)
    local x, y, z, rest = tostring(v or ""):match("^v?(%d+)%.(%d+)%.?(%d*)%-?(.*)$")
    if not x then return nil end
    return { tonumber(x), tonumber(y), tonumber(z) or 0 }, rest
  end
  local pa, ra = parts(a)
  local pb, rb = parts(b)
  if not (pa and pb) then return nil end
  for i = 1, 3 do if pa[i] ~= pb[i] then return pa[i] < pb[i] and -1 or 1 end end
  if ra == rb then return 0 end
  if ra == "" then return 1 elseif rb == "" then return -1 end
  return ra < rb and -1 or 1
end
Packs.CompareVersions = compareVersions                       -- (tests)

--- The trackers a pack's addon brought: by the pack's name ("HardCounters_Farmer" registers the pack "Farmer").
local function trackersOf(folder)
  local out = {}
  for _, t in ipairs(HC:Trackers()) do
    if t.pack and ("HardCounters_" .. t.pack) == folder then out[#out + 1] = t end
  end
  return out
end

--- The packs: Hard Counters Basic first (built in), then the group's addons by title, then (0.5.0) the tools
--- (Diagnostics). { { name (folder; nil for Basic), title, notes, version, enabled, loaded, builtin, missing, needs
---     (the dependencies that are not installed), tool, trackers = { tracker, ... }, on = how many of them are on } }
function Packs.List()
  local out, tools = {}, {}
  local basic = { title = "Hard Counters Basic", notes = "Gold and experience: in, out, per hour, time to level. Built in, always on.",
    version = HC.VERSION, enabled = true, loaded = true, builtin = true, trackers = {} }
  for _, t in ipairs(HC:Trackers()) do if t.pack == "Basic" or t.pack == nil then basic.trackers[#basic.trackers + 1] = t end end
  out[1] = basic
  for _, a in ipairs(ns.wow.packAddons and ns.wow.packAddons() or {}) do
    a.title = (a.title or a.name):gsub("^Hard Counters:%s*", "")
    a.trackers = a.loaded and trackersOf(a.name) or {}
    if TOOLS[a.name] then a.tool = true; tools[#tools + 1] = a else out[#out + 1] = a end
  end
  for _, a in ipairs(tools) do out[#out + 1] = a end
  for _, p in ipairs(out) do
    p.on = 0
    for _, t in ipairs(p.trackers) do if t.on then p.on = p.on + 1 end end
  end
  return out
end

--- (0.5.0) The pack a folder registered (loaded packs only): "HardCounters_Farmer" -> the pack "Farmer".
local function packOf(p)
  if not (p and p.name and ns.packs) then return nil end
  return ns.packs[(p.name:gsub("^HardCounters_", ""))]
end

--- (0.5.0) How many of this character's tiles read a pack's readings (they read "needs <namespace>" once it is
--- unloaded). Returns the count and the pack's namespace (nil when it isn't loaded).
function Packs.TilesUsing(p)
  local pk = packOf(p)
  local space = pk and pk.namespace
  local M = ns.BoardModel
  if not (space and M) then return 0, space end
  local n = 0
  for _, e in ipairs(M.CollectionTiles()) do
    local t = e.raw
    if type(t) == "table" and t.kind == "reading" and type(t.reading) == "string" and ns.U.namespace(t.reading) == space then
      n = n + 1
    end
  end
  return n, space
end

--- (0.5.0) The ready-made boards group that holds a pack's presets (the first, in the New board order), or nil.
function Packs.PresetGroup(p)
  local space = p and p.builtin and "hc" or (packOf(p) or {}).namespace
  local M = ns.BoardModel
  if not (space and M) then return nil end
  for _, g in ipairs(M.PresetGroups()) do
    for _, key in ipairs(g.keys) do
      local pr = M.Preset(key)
      if pr and pr.pack == space then return g.title end
    end
  end
  return nil
end

--- Apply a choice (0.4.0: called by Packs.Use and tests only; the tab applies each tick as it is clicked):
--- want = { [folder] = true|false } (a pack left out keeps its state). Returns
--- { on = 0 (0.4.0: trackers go on with their tiles, ns.ActivateTracker), reload = true when the game must reload for it, failed = { folder, ... } }.
function Packs.Apply(want)
  local g = G()
  local res = { on = 0, reload = false, failed = {} }
  g.packsPending = type(g.packsPending) == "table" and g.packsPending or {}
  for _, p in ipairs(Packs.List()) do
    local w = p.name and want[p.name]
    if w ~= nil then
      if w and p.loaded then
        if not p.enabled then ns.wow.setAddonEnabled(p.name, true) end     -- (it was switched off for the next load)
      elseif w and not p.loaded then
        if ns.wow.setAddonEnabled(p.name, true) then
          g.packsPending[p.name] = true
          res.reload = true
        else
          res.failed[#res.failed + 1] = p.name
        end
      elseif not w and (p.loaded or p.enabled) then
        if ns.wow.setAddonEnabled(p.name, false) then
          g.packsPending[p.name] = nil
          if p.loaded then res.reload = true end
        else
          res.failed[#res.failed + 1] = p.name
        end
      end
    end
  end
  g.packsChosen = true
  return res
end

--- A pack ticked or unticked: the game is told now (this character, from the next load). A pack to load is noted so
--- its trackers go on after the reload. Returns true when the game took it.
function Packs.SetWanted(p, want)
  if not p or not p.name then return false end
  local g = G()
  g.packsPending = type(g.packsPending) == "table" and g.packsPending or {}
  local ok = ns.wow.setAddonEnabled(p.name, want)
  ticks[p.name] = want and true or false
  g.packsChosen = true                          -- (0.4.0) a tick is the choice
  if ok then
    g.packsPending[p.name] = (want and not p.loaded) and true or nil
  end
  if content then
    content.message = (not ok) and format(L["The game refused for %s: use its AddOns list (Escape, AddOns) instead."], p.title)
      or ((want ~= p.loaded) and L["Reload to finish: the game loads or unloads packs only then."] or nil)
  end
  return ok
end

--- After a load: the packs the player turned on in this tab and that are loaded now (0.4.0: their trackers go on
--- when a tile of theirs is placed). Returns their titles, for one chat line.
function Packs.FinishPending()
  local g = G()
  local done = {}
  if type(g.packsPending) ~= "table" then return done end
  for _, p in ipairs(Packs.List()) do
    if p.name and g.packsPending[p.name] and p.loaded then
      g.packsPending[p.name] = nil
      done[#done + 1] = p.title
    end
  end
  return done
end

--- Has the player chosen packs: a tick in this tab, or (0.4.0-beta2) a pack already loaded, as it is for anyone who
--- installed packs through the game's AddOns list before this tab existed.
function Packs.Chosen() return G().packsChosen == true or Packs.LoadedCount() > 0 end

--- How many packs beside the built-in one are loaded now (Diagnostics not counted: it adds no numbers).
function Packs.LoadedCount()
  local n = 0
  for _, p in ipairs(Packs.List()) do
    if not p.builtin and p.loaded and not p.tool then n = n + 1 end
  end
  return n
end

local HISTORY = "A pack's numbers count from the moment it is loaded: every tracker starts on. Placing a tile (+ Tile on a board, or a ready-made board) also starts daily history for its tracker, so today, this week and this month work at once. Don't want something counted? Switch its tracker off in the {Explorer} tab, under Trackers: off, it counts nothing and costs nothing. How much history is kept, and for how long: {Options}, History."

---------------------------------------------------------------------------
-- The tab
---------------------------------------------------------------------------

local function wanted(p)
  if p.builtin then return true end
  local t = ticks[p.name]
  if t ~= nil then return t end
  return p.enabled and not p.missing
end

-- a role's colour on this tab's paper, as a code for a font string
local function code(role) return K and K.Code(role, GROUND) or "" end
local function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

local function stateText(p)
  -- (0.5.0) "counting", not "on": "3 of 7 on" read as a to-do. (2026-12-17) every tracker starts on: fewer than
  -- all counting means the player switched some off
  if p.builtin then return format(L["Always on \194\183 %d of %d trackers counting"], p.on, #p.trackers) end
  if p.missing then
    if type(p.needs) == "table" and #p.needs > 0 then
      return code("bad") .. format(L["Can't load: needs %s"], table.concat(p.needs, ", ")) .. "|r"
    end
    return code("bad") .. L["Can't load (something it needs is missing)"] .. "|r"
  end
  local w = wanted(p)
  if p.loaded and w then
    if #p.trackers == 0 then return code("good") .. L["On"] .. "|r" end
    return code("good") .. L["On"] .. "|r \194\183 " .. format(L["%d of %d trackers counting"], p.on, #p.trackers)
  end
  if p.loaded and not w then return code("caution") .. L["On now; off after a reload"] .. "|r" end
  if not p.loaded and w then
    return code("caution") .. (p.enabled and L["On after a reload"] or L["Off now; on after a reload"]) .. "|r"
  end
  return code("faint") .. L["Off"] .. "|r"
end

--- Does any tick differ from what is loaded? (Then Reload now shows.)
local function needsReload(list)
  for _, p in ipairs(list) do
    if not p.builtin and not p.missing and wanted(p) ~= p.loaded then return true end
  end
  return false
end

--- (0.5.0) Our own pack whose version isn't Hard Counters' (a partial update): the amber words, or nil.
local function versionWarning(p)
  if p.builtin or not (p.name and OURS[p.name] and p.version) or p.version == HC.VERSION then return nil end
  local c = compareVersions(p.version, HC.VERSION)
  if c == 1 then return format(L["newer than Hard Counters (%s)"], tostring(HC.VERSION)) end
  return format(L["older than Hard Counters (%s)"], tostring(HC.VERSION))
end

local function titleText(p)
  local s = L[p.title]
  if p.version then s = s .. "  " .. code("faint") .. p.version .. "|r" end
  local warn = versionWarning(p)
  if warn then s = s .. "  " .. code("caution") .. warn .. "|r" end
  return s
end

--- A tick or the menu's Turn on / Turn off. (0.5.0) Turning off a loaded pack whose readings are on tiles asks
--- first: after the reload those tiles read "needs <namespace>".
local function setWanted(p, want)
  if not p or p.builtin or p.missing then return end
  local function go()
    Packs.SetWanted(p, want)
    refresh()
  end
  if not want and p.loaded then
    local n, space = Packs.TilesUsing(p)
    if n > 0 and ns.Boards and ns.Boards.Confirm then
      ns.Boards.Confirm(format(L["%d tiles on your boards use %s. They will read 'needs %s' until it is back. Turn it off?"],
        n, L[p.title], space), go)
      refresh()                                                -- (the tick shows the state until the answer)
      return
    end
  end
  go()
end

--- The row's menu (right-click, or its "..."): Turn on or off, Its trackers, Its ready-made boards.
local function rowItems(p)
  if not p then return {} end
  local items = { { text = L[p.title], title = true } }
  if not p.builtin then
    local w = wanted(p)
    items[#items + 1] = { text = w and L["Turn off"] or L["Turn on"], disabled = p.missing,
      func = function() setWanted(p, not w) end }
  end
  local group = p.loaded and Packs.PresetGroup(p) or nil
  items[#items + 1] = { text = L["Its trackers"], disabled = not p.loaded or #p.trackers == 0,
    tip = L["The Explorer on Trackers, searched by this pack's name."],
    func = function()
      local title = (packOf(p) or {}).title or p.title
      if ns.ShowTracker then ns.ShowTracker(nil, title) end
    end }
  items[#items + 1] = { text = L["Its ready-made boards"], disabled = group == nil,
    tip = L["The Explorer on the ready-made boards this pack adds."],
    func = function() if ns.ShowExplorer and group then ns.ShowExplorer(true, "pg:" .. group) end end }
  return items
end
Packs.RowItems = rowItems                                     -- (tests)

-- the tick's tooltip: what it is, how it stands, what a click does
local function tickTip(self)
  local p = self.pack
  if not p then return nil end
  local w = wanted(p)
  local tip = { title = L[p.title], kind = L["Tick"], state = w and L["Now: wanted on this character"] or L["Now: not wanted on this character"],
    on = w and true or false,
    text = L["Ticked: the game loads this pack for this character. It loads or unloads a pack only at a reload."] }
  if p.builtin then tip.warn = L["Built in: always on."]
  elseif p.missing then tip.warn = plain(stateText(p))
  else tip.click = w and L["Click: untick it (off after a reload)."] or L["Click: tick it (on after a reload)."] end
  return tip
end

-- the row's tooltip: the notes are cropped to one line, here they are whole, with the state and the version
local function rowTip(self)
  local p = self.pack
  if not p then return nil end
  local text = {}
  if p.notes then text[#text + 1] = L[p.notes] end
  if p.version then
    local warn = versionWarning(p)
    text[#text + 1] = format(L["Version %s"], p.version) .. (warn and ("  (" .. warn .. ")") or "")
  end
  return { title = L[p.title], kind = p.tool and L["Tool"] or L["Pack"], state = plain(stateText(p)),
    on = (p.loaded and wanted(p)) and true or ((p.missing or wanted(p) ~= p.loaded) and "warn" or false),
    text = text, right = L["Right-click: its menu."], anchor = "ANCHOR_RIGHT" }
end

local function newRow(i)
  local r = CreateFrame("Frame", nil, content.page)           -- (on the page: over the boxes it draws)
  r:SetHeight(ROW_H)
  local function text(style, role)
    local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    K.Face(fs, style, GROUND)
    if role then fs:SetTextColor(K.Color(role, GROUND)) end
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
  end
  -- the tick: a bare square (filled: wanted on this character). The game is told at once, so a /reload by hand is
  -- enough (the user, 2026-11-25: unticked a pack, /reload, and it was still there: the tick alone must count)
  r.check = K.Toggle(r, tickTip, function(self)
    local p = self.pack
    if not p or p.builtin or p.missing then return end
    setWanted(p, not wanted(p))
  end, { width = 24, ground = GROUND, bare = true, steady = true, inside = "field" })
  r.check:SetState("", false)
  r.check:SetPoint("LEFT", r, "LEFT", -4, 0)
  -- its menu: a field with the caret alone (it opens a list)
  r.more = K.MenuButton(r, "", function() return { title = L["More..."], kind = L["Menu"],
    text = L["Turn it on or off, its trackers, its ready-made boards."],
    click = L["Click: the menu. A right-click on the row opens it too."] } end,
    function(self) if ns.Menu then ns.Menu.Show(self, rowItems(r.pack)) end end, { width = 26, ground = GROUND })
  r.more:SetPoint("RIGHT", r, "RIGHT", 0, 0)
  r.title = text("head", "heading")
  r.title:SetPoint("TOPLEFT", r, "TOPLEFT", 24, -6)
  r.state = text("body")
  r.state:SetPoint("TOPRIGHT", r, "TOPRIGHT", -34, -8)
  r.state:SetJustifyH("RIGHT")
  r.notes = text("body", "faint")
  r.notes:SetPoint("TOPLEFT", r, "TOPLEFT", 24, -26)
  r.notes:SetPoint("TOPRIGHT", r, "TOPRIGHT", -34, -26)
  r.rule = r:CreateTexture(nil, "ARTWORK")
  r.rule:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
  r.rule:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
  K.Hairline(r.rule)
  do
    local cr, cg, cb = K.Color("rule", GROUND)
    r.rule:SetColorTexture(cr, cg, cb, 0.3)
  end
  K.Tip(r, rowTip)
  rightMenu(r, function() return rowItems(r.pack) end)
  rows[i] = r
  return r
end

--- The tab, drawn again: a box of packs, a box of tools (Diagnostics adds no numbers), then what a reload would do
--- and the word on history.
function refresh()
  if not (content and content:IsShown() and content.page) then return end
  local M, page = K.M, content.page
  local list = Packs.List()
  local w = content:GetWidth()
  if type(w) ~= "number" or w < MIN_W then w = MIN_W end
  local boxW = w - 2 * M.margin
  local ih = content.intro.GetStringHeight and content.intro:GetStringHeight()
  local y = 10 + ((type(ih) == "number" and ih > 0) and ih or 34) + 10
  local nPacks, nTools = 0, 0
  for _, p in ipairs(list) do if p.tool then nTools = nTools + 1 else nPacks = nPacks + 1 end end
  local i = 0
  local function draw(p, last)
    i = i + 1
    local r = rows[i] or newRow(i)
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", page, "TOPLEFT", M.margin + M.pad, -y)
    r:SetWidth(boxW - 2 * M.pad)
    r.pack = p
    r.check.pack = p
    r.check:SetUsable(not (p.builtin or p.missing))
    r.check:SetChecked(wanted(p))
    r.title:SetText(titleText(p))
    r.notes:SetText(p.notes and L[p.notes] or "")
    r.state:SetText(stateText(p))
    r.rule:SetShown(not last)
    r:Show()
    y = y + ROW_H
  end
  local function box(caption, n, tool)
    local b = page:Box(M.margin, y, boxW, M.cap + n * ROW_H + 2, caption)
    y = y + M.cap
    local k = 0
    for _, p in ipairs(list) do
      if (p.tool or false) == tool then
        k = k + 1
        draw(p, k == n)
      end
    end
    y = y + 2 + M.gap
    return b
  end
  page:Begin()
  box(L["PACKS"], nPacks, false)
  content.tools = nTools > 0 and box(L["TOOLS"], nTools, true) or nil
  page:Finish()
  for j = i + 1, #rows do rows[j]:Hide() end
  content.none:ClearAllPoints()
  if #list == 1 then
    content.none:SetPoint("TOPLEFT", page, "TOPLEFT", M.margin + 2, -y)
    content.none:SetText(L["No packs found beside Hard Counters. They come in the same download: Farmer, Character Stats, Traveler."])
    y = y + 22
  else
    content.none:SetText("")
  end
  local pending = needsReload(list)
  content.reload:ClearAllPoints()
  content.reload:SetPoint("TOPLEFT", page, "TOPLEFT", M.margin, -(y + 2))
  content.reload:SetShown(pending)
  content.note:ClearAllPoints()
  if pending then content.note:SetPoint("LEFT", content.reload, "RIGHT", 10, 0)
  else content.note:SetPoint("TOPLEFT", page, "TOPLEFT", M.margin + 2, -(y + 7)) end
  content.note:SetPoint("RIGHT", page, "RIGHT", -M.margin, 0)
  content.note:SetText(content.message or (pending and L["Your ticks differ from what is loaded: reload to finish."]
    or (Packs.Chosen() and "" or L["Tick the packs you want: the game is told at once."])))
  y = y + 2 + M.control + 12
  content.history:ClearAllPoints()
  content.history:SetPoint("TOPLEFT", page, "TOPLEFT", M.margin + 2, -y)
  content.history:SetPoint("TOPRIGHT", page, "TOPRIGHT", -M.margin - 2, -y)
  content.history:SetText(ns.Help and ns.Help.Render(HISTORY) or L[HISTORY])
  local hh = content.history.GetStringHeight and content.history:GetStringHeight()
  y = y + ((type(hh) == "number" and hh > 0) and hh or 60) + 8
  content.toTrackers:ClearAllPoints()
  content.toTrackers:SetPoint("TOPLEFT", page, "TOPLEFT", M.margin + 2, -y)
  y = y + M.row
  local h = math.max(MIN_H, math.floor(y + M.margin))
  if h ~= contentH then
    contentH = h
    ns.Windows.Relayout(ID)
  end
end
Packs.Refresh = refresh

--- Apply every tick as it stands (tests only since 0.4.0: "Use these packs" went; the tab applies each tick as it
--- is clicked).
function Packs.Use()
  local want = {}
  for _, p in ipairs(Packs.List()) do
    if p.name and not p.missing then want[p.name] = wanted(p) end
  end
  local res = Packs.Apply(want)
  for k in pairs(ticks) do ticks[k] = nil end
  local parts = {}
  if res.reload then parts[#parts + 1] = L["Reload to finish: the game loads or unloads packs only then."] end
  if #res.failed > 0 then
    parts[#parts + 1] = format(L["The game refused for %s: use its AddOns list (Escape, AddOns) instead."], table.concat(res.failed, ", "))
  end
  if #parts == 0 then parts[1] = L["Done: nothing needed changing."] end
  if content then content.message = table.concat(parts, " ") end
  if ns.Print then ns.Print(table.concat(parts, " ")) end
  refresh()
  if ns.RefreshBoards then ns.RefreshBoards() end
  return res
end

--- The Packs tab on parchment (Sword Coast step 7).
local function build(f)
  content = f
  if not K then Wd.NeedsRestart(f); return end
  f.page = K.Ground(f, GROUND)
  local p, M = f.page, K.M
  local function text(style, role, wrap)
    local fs = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    K.Face(fs, style, GROUND)
    if role then fs:SetTextColor(K.Color(role, GROUND)) end
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    fs:SetWordWrap(wrap and true or false)
    return fs
  end
  f.intro = text("prose", nil, true)
  f.intro:SetPoint("TOPLEFT", p, "TOPLEFT", M.margin + 2, -10)
  f.intro:SetPoint("TOPRIGHT", p, "TOPRIGHT", -M.margin - 2, -10)
  f.intro:SetText(L["Packs add numbers to Hard Counters. Your ticks are for this character. Tick the ones you want; untick the ones you don't: they cost nothing once unloaded."])
  f.none = text("body", "faint")
  f.reload = K.Action(p, L["Reload now"], function() return { title = L["Reload now"],
    text = L["Reloads the interface (the same as /reload): a few seconds, nothing is lost. The game loads or unloads packs only then."],
    click = L["Click: reload."] } end, function() ns.wow.reload() end, { width = 110, ground = GROUND })
  f.reload:Hide()
  f.note = text("body")
  f.history = text("prose", nil, true)
  -- (it goes to another tab: a link, not a plate)
  f.toTrackers = K.Link(p, L["Open the Explorer on Trackers"], function() return { title = L["Open the Explorer on Trackers"],
    kind = L["Link"], text = L["Every tracker of every pack: on or off, its history, its size on disk."],
    click = L["Click: go to that tab."] } end,
    function() if ns.ShowTrackers then ns.ShowTrackers(true) end end, { ground = GROUND })
  f:SetScript("OnSizeChanged", function() refresh() end)
end

ns.Windows.Register(ID, {
  title = L["Packs"], icon = "Interface\\Icons\\INV_Misc_Bag_08", tabOrder = 3,
  about = "Choose which packs feed Hard Counters; a pack you untick is not loaded at all.",
  width = 720, height = 440, minWidth = MIN_W, minHeight = MIN_H,
  minSize = function() return MIN_W, contentH end,
  build = build,
  onShow = function()
    if content then content.message = nil end
    refresh()
  end,
})

function ns.ShowPacks(show) ns.Windows.Show(ID, show) end
Packs.Rows = rows                                             -- (tests)
ns.AddSlash("packs", function() ns.ShowPacks() end, L["the Packs tab: choose the packs you want"])

local _ = ns.Help and ns.Help.Register(ID, {
  what = "Packs are the add-ons that give Hard Counters its numbers: Farmer for loot, money and fishing, Character Stats for your character sheet, Traveler for distance and speed. This tab is where you choose which ones you want, for this character. Diagnostics, a tool for finding problems, is listed last.",
  can = {
    "Tick or untick a pack: the game is told at once, and {Reload now} appears, since it loads or unloads a pack only at a reload (typing /reload does the same). Turning off a pack whose numbers are on your tiles asks first.",
    "Read each pack's state on the right: on, off, or waiting for a reload, how many of its trackers are counting, or what it needs when it can't load. Hover a row for its whole description and version.",
    "Right-click a row, or click the small arrow at its right end, to turn it on or off, see its trackers, or see its ready-made boards.",
    "{Open the Explorer on Trackers}, underlined at the foot, takes you to every tracker: switch one off there, or change how much history it keeps.",
  },
  effect = "A pack you keep adds its readings to + Tile and its ready-made boards to {New board...}; its trackers count from the moment it is loaded, and keep daily history from the first of their tiles you place. A pack you untick is not loaded at all: no memory, no work in the background. Nothing here deletes saved history.",
  tour = {
    { title = "One row per pack", text = "Each row is a pack: its name and version, what it adds, and on the right whether it is on. Hard Counters Basic (gold and experience) is built in and always on. Hover a row for its whole description." },
    { title = "Tick, then reload", text = "The small square at the left of a row is its tick: filled, you want the pack on this character. Each tick counts at once. If a pack has to be loaded or unloaded, {Reload now} appears: click it, or type /reload later." },
    { title = "Then place its tiles", text = "A pack's numbers count as soon as it is loaded. Put one on a board with + Tile, or start from a ready-made board: its tracker then keeps daily history too; {Options} says how long history is kept." },
  },
})

-- after a load: finish what the player chose here before the reload
ns.On("PLAYER_ENTERING_WORLD", function()
  if not ns.ready then return end
  C_Timer.After(1, function()
    local done = Packs.FinishPending()
    -- (2026-12-04) one piece of the login line; what a pack adds is the Packs tab's to say
    if #done > 0 and ns.LoginNews then ns.LoginNews(format(L["%s loaded"], table.concat(done, ", "))) end
    refresh()
  end)
end, "Packs")

local owner = {}
HC.RegisterCallback(owner, "HC_TRACKERS_CHANGED", function() refresh() end)
