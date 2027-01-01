-- The Character Stats window: a character sheet (2026-12-17; the user: "the most awesome character stats pane ...
-- make it look like a character sheet"), a tab of the shared Hard Counters window; `/hc stats` toggles it.
-- Laid out as the tabletop sheets are: a banner with who the character is over an experience bar, then three pages
-- of boxed fields on parchment, each box captioned along its top edge (the user, 2026-12-17: titles run along the
-- top of their panes), every edge and rule one pixel whatever the window's scale.
--   I   Abilities & Combat   the five attributes down the left, each with what gear and buffs add in a pill; avoidance,
--                            resistances (the sheet's saving throws) and regeneration; armor, Defense, speed and hit
--                            points; the attacks table; melee, ranged and spellcasting; what is worn, and the purse
--   II  Proficiencies        every weapon skill as a bar toward its cap, professions and secondary skills, class
--                            skills, armor proficiencies, languages
--   III Allies & Deeds       the guild and every reputation, experience, home and bags, what this session counted
-- Stats are the pack's readings (HC:Reading(id, "now")): a section whose tracker is off reads "off" until it is
-- turned on (a click on the number, or Turn on all), a stat the game hides in combat fades to the last value read
-- (or passes the game's own value straight to the text, CS-9). The rest is ns.Sheet's (Stats.lua): asked of the game while the
-- sheet is open, twice a second for page I, every two seconds for the lists.
-- Drawn immediate-mode with Hard Counters' Sword Coast kit (HC:Kit(); the kit began as this file's own drawing code
-- and moved to the core on 2026-12-17, so every tab can look like this one): each refresh takes widgets from the
-- open page's pools and places them, so a box that does not apply to this character (parry for a mage, spellcasting
-- for a warrior) is simply not drawn and the rest closes up. The banner and the item slots are the sheet's own, in
-- the kit's colours and faces. Plain frames, solid colours, item and coin icons; no template. Only Hard Counters'
-- public API.
-- luacheck: no max line length (help prose: one sentence, one string)
local ADDON, ns = ...   -- luacheck: ignore 211

local HC = HardCounters
-- (the sheet is drawn with Hard Counters' Sword Coast kit: a Hard Counters without it has no sheet)
if not (HC and ns.ROWS and ns.Sheet and HC.Supports and HC:Supports("windows") and HC:Supports("kit")) then return end

local K = HC:Kit()
local S = ns.Sheet
local ipairs, pairs, type, rawget = ipairs, pairs, type, rawget
local floor, max, min, format = math.floor, math.max, math.min, string.format

local WINDOW = "hcstats:window"
ns.WINDOW = WINDOW

-- (Hard Counters HC-103) the sections this build shows: a dormant one (Against a target, for now) collects unseen
local SECTIONS = {}
for _, t in ipairs(ns.TRACKERS) do
  if not (HC.IsDormant and HC:IsDormant(t.id)) then SECTIONS[#SECTIONS + 1] = t end
end
ns.SECTIONS = SECTIONS

---------------------------------------------------------------------------
-- The sheet's measures and colours
---------------------------------------------------------------------------

local W, H, M = 780, 584, 12                 -- the sheet, and its margin (the shared window's body is 802 x 588)
local BAND, XP_H = 78, 6                     -- the banner and the experience bar under it
local TABS_Y, TAB_H, TAB_W = 90, 22, 152
local PAGE_Y = 118
local PAGE_H = H - PAGE_Y - M                -- 454: what a page has without scrolling
local ROW_H, PAD_T, CAP_H, GAP = 17, 6, 16, 6
local VALUE_W = 46                           -- the room a row keeps for its value ("123.1", "15.0%"); the label has the rest
-- page I's four columns: attributes, defences, combat, gear and spells
local XA, WA, XB, WB, XC, WC, XD, WD = 12, 88, 108, 172, 288, 276, 572, 196

-- the kit's roles as colours: parchment for the pages, leather for the banner
local function role(name, ground)
  local r, g, b = K.Color(name, ground)
  return { r, g, b }
end
local SHADE = role("trough")
local INK, FAINT, RULE = role("text"), role("faint"), role("rule")
local GOOD, BAD, BRASS = role("good"), role("bad"), role("caution")
local LEATHER, GOLD, DIM, BONE = role("ground", "leather"), role("heading", "leather"), role("faint", "leather"), role("text", "leather")
local GOOD_CODE = K.Code("good")
local SCHOOL_COLOR = {                       -- the dots beside resistances and spell schools
  Holy = { 0.80, 0.62, 0.12 }, Fire = { 0.80, 0.24, 0.08 }, Nature = { 0.20, 0.52, 0.14 }, Frost = { 0.22, 0.48, 0.80 },
  Shadow = { 0.40, 0.22, 0.60 }, Arcane = { 0.66, 0.36, 0.72 },
}
local QUALITY = { [0] = { 0.62, 0.62, 0.62 }, { 1, 1, 1 }, { 0.12, 1, 0 }, { 0, 0.44, 0.87 }, { 0.64, 0.21, 0.93 },
  { 1, 0.5, 0 } }
local COIN = { "Interface\\MoneyFrame\\UI-GoldIcon", "Interface\\MoneyFrame\\UI-SilverIcon",
  "Interface\\MoneyFrame\\UI-CopperIcon" }
local TABS = { "Abilities & Combat", "Proficiencies", "Allies & Deeds" }
local TAB_TIP = {
  "Your attributes, defences, attacks, spellcasting and what you wear.",
  "Weapon skills, professions, class skills, armor and languages.",
  "Your guild and reputations, experience, home and bags, and what this session counted.",
}
local NUMERAL = { "I", "II", "III" }

---------------------------------------------------------------------------
-- The stats: Stats.lua's readings by short key, and a menu row per reading and member (made once, kept)
---------------------------------------------------------------------------

local STAT = {}
for _, s in ipairs(ns.STATS) do
  STAT[s[1]] = { key = s[1], id = "hcstats:" .. s[1], title = s[2], tracker = s[3], tip = s[7], rows = {} }
end

local function rowFor(stat, arg)
  local k = arg == nil and 0 or arg
  local row = stat.rows[k]
  if row then return row end
  local title = stat.title
  if arg ~= nil then
    if stat.key == "resist" then title = (ns.RESIST[arg] or tostring(arg)) .. " resistance"
    else title = title .. " (" .. (ns.SPELL_SCHOOL[arg] or tostring(arg)) .. ")" end
  end
  row = { id = stat.id, arg = arg, title = title, tracker = stat.tracker, tip = stat.tip }
  stat.rows[k] = row
  return row
end

local expOff = {}                            -- reading id -> true: experimental and not turned on (left off the sheet)
local function readExperimental()
  for k in pairs(expOff) do expOff[k] = nil end
  if not HC.ExperimentalReadings then return end
  for _, x in ipairs(HC:ExperimentalReadings()) do
    if not x.on then expOff[x.id] = true end
  end
end

--- Is this stat on the sheet for this character: used by its class and gear, and not an experiment still off?
local function shows(key)
  local stat = STAT[key]
  if not stat or expOff[stat.id] then return false end
  return HC:ReadingApplies(stat.id)
end

---------------------------------------------------------------------------
-- The menus and tooltips
---------------------------------------------------------------------------

--- The menu of a stat: a tile of it on a board (as the Explorer's Add tile... does), or its tracker in the Explorer.
--- Needs Hard Counters 0.5 (HC:Supports("packMenus")); returns the items it showed (tests).
function ns.RowMenu(anchor, row)
  if not (HC.Supports and HC:Supports("packMenus")) then return nil end
  local items = {
    { text = row.title, title = true },
    { text = "Add tile...", tip = "Put this stat on a board (you pick the board when you have several).",
      func = function() HC:AddTile(row.id, anchor, row.arg) end },
    { text = "Its tracker", tip = "The Explorer on Trackers, with this stat's section selected.",
      func = function() HC:ShowTracker(row.tracker) end },
  }
  HC:ShowMenu(anchor, items)
  return items
end

--- The menu of a skill, a reputation or a session number: a tile of `reading` for that member. Returns its items.
function ns.MemberMenu(anchor, title, reading, arg, tracker)
  if not (HC.Supports and HC:Supports("packMenus")) then return nil end
  if not (HC.GetReading and HC:GetReading(reading)) then return nil end
  local items = {
    { text = title, title = true },
    { text = "Add tile...", tip = "Put it on a board: a bar toward its cap where it has one.",
      func = function()
        if tracker and not HC:IsTrackerOn(tracker) then HC:SetTrackerOn(tracker, true) end
        HC:AddTile(reading, anchor, arg)
      end },
  }
  HC:ShowMenu(anchor, items)
  return items
end

local MENU_HINT = "Right-click: Add tile..."

local refresh                                -- (below)

local wield = {}                             -- skill line id -> true: the line of a weapon held now
local standingReading                        -- Farmer's "Standing progress" reading, when Farmer is loaded
local deedInfo = {}                          -- reading id -> { id, title, tip } or false (not registered)

--- What a room of the sheet says under the mouse, in the kit's one tooltip grammar (K.Tip), by its `kind`:
--- "skill", "slot" (the game's own item tooltip), "rep", "deed", "plain".
local function hoverTip(self)
  local kind, d = self.kind, self.d
  local menus = HC.Supports and HC:Supports("packMenus")
  if kind == "skill" and d then
    local text = {}
    if d.max and d.max > 1 then text[#text + 1] = format("Skill %d of %d.", d.rank or 0, d.max) end
    if d.mod and d.mod ~= 0 then text[#text + 1] = format("%+d from gear, talents or buffs.", d.mod) end
    if d.max and d.max > 1 and d.rank and d.rank >= d.max then text[#text + 1] = "At its cap for your level." end
    return { title = d.name, text = text, state = wield[d.id] and "The weapon you hold uses this skill." or nil, on = true,
      right = self.a and menus and MENU_HINT or nil, anchor = "ANCHOR_RIGHT" }
  elseif kind == "slot" and d then
    if d.texture then
      return { custom = function(tt) if tt.SetInventoryItem then tt:SetInventoryItem("player", d.slot) end end }
    end
    return { title = d.label or "", text = "Nothing worn.", anchor = "ANCHOR_RIGHT" }
  elseif kind == "rep" and d then
    return { title = d.name, text = d.standing,
      rows = d.cur and d.span and { { "To the next standing", format("%s of %s", HC:FormatNumber(d.cur), HC:FormatNumber(d.span)) } } or nil,
      warn = d.atWar and "At war." or nil, right = standingReading and menus and MENU_HINT or nil, anchor = "ANCHOR_RIGHT" }
  elseif kind == "deed" and d then
    return { title = d.title, text = d.tip, state = "Since you logged in.", right = menus and MENU_HINT or nil,
      anchor = "ANCHOR_RIGHT" }
  elseif kind == "plain" then
    return { title = self.a or "", text = self.b, anchor = "ANCHOR_RIGHT" }
  end
  return nil
end

local function hoverClick(self, button)
  if button ~= "RightButton" then return end
  local kind, d = self.kind, self.d
  if kind == "skill" and d and self.a then
    ns.MemberMenu(self, d.name, self.a, d.id, STAT[self.a == "hcstats:profession" and "profession" or "skill"].tracker)
  elseif kind == "rep" and d and standingReading and d.id then
    ns.MemberMenu(self, d.name, standingReading, d.id)
  elseif kind == "deed" and d then
    ns.MemberMenu(self, d.title, d.id)
  end
end

---------------------------------------------------------------------------
-- Drawing: Hard Counters' Sword Coast kit (HC:Kit(), docs/API.md 10). The sheet was where that look began: its own
-- drawing kit lived here until 2026-12-17 and is the core's now, so every tab can look like this one. What is left
-- here are short names for the page's calls, as the pages below were written with them, and the cell of a stat.
---------------------------------------------------------------------------

local function T(p, style, x, y, w, text, justify, c) return p:Text(style, x, y, w, text, justify, c) end
local function Para(p, x, y, w, h, text, c) return p:Para(x, y, w, h, text, c) end
local function Box(p, x, y, w, h, caption) return p:Box(x, y, w, h, caption) end
local function Line(p, x, y, w, h, c, alpha, over) return p:Line(x, y, w, h, c, alpha, over) end
local function Dot(p, x, y, c, filled) return p:Mark(x, y, c, filled and true or false) end
local function Pill(p, x, y, w, h) return p:Pill(x, y, w, h) end
local function Bar(p, x, y, w, h, frac, c) return p:Bar(x, y, w, h, frac, c) end
local function Icon(p, x, y, size, texture, whole) return p:Icon(x, y, size, texture, whole) end

--- A room that answers the mouse: a tooltip by `kind` (hoverTip) and a right-click menu (hoverClick).
local function Hover(p, x, y, w, h, kind, d, a, b)
  local f = p:Hover(x, y, w, h, hoverTip, hoverClick)
  f.kind, f.d, f.a, f.b = kind, d, a, b
  return f
end

local drawn = 0                              -- stat values shown by the refresh under way (sections that are on)
local function turnedOn() refresh(true) end

--- A cell holding a reading (the kit's reading cell): its value now, "off" while its section is off (a click
--- turns it on), faded while the game hides it. Returns true when its section is on.
local function V(p, style, x, y, w, h, key, arg, justify)
  local row = rowFor(STAT[key], arg)
  local o = row.opts
  if not o then
    o = { arg = row.arg, title = row.title, tip = row.tip, changed = turnedOn }
    row.opts = o
  end
  o.justify = justify or "RIGHT"
  local on = p:Reading(style, x, y, w, h, row.id, o)
  if on then drawn = drawn + 1 end
  return on
end

--- A row of a list box: a label, its reading at the right, a rule under both. `r` = { key, arg, label, dot }.
local function Row(p, x, y, w, r)
  local lx = x
  if r.dot then
    Dot(p, x, y + 4, r.dot, true)
    lx = x + 13
  end
  T(p, "body", lx, y + 2, w - VALUE_W - (lx - x), r.label)
  Line(p, x, y + ROW_H - 1, w)
  V(p, "body", x, y, w, ROW_H, r.key, r.arg, "RIGHT")
end

--- A row that is not a reading: a label, a value, a rule; hover for `tip`.
local function PlainRow(p, x, y, w, label, value, tip, c)
  T(p, "body", x, y + 2, w - 146, label)
  T(p, "body", x + w - 140, y + 2, 140, value, "RIGHT", c)
  Line(p, x, y + ROW_H - 1, w)
  if tip then Hover(p, x, y, w, ROW_H, "plain", nil, label, tip) end
end

local function countRows(rows)
  local n = 0
  for _, r in ipairs(rows) do if shows(r.key) then n = n + 1 end end
  return n
end

--- The height of a box of n rows: its caption, the rows, a little air under them.
local function rowsHeight(n) return CAP_H + n * ROW_H + PAD_T end

--- A box of rows, the ones this character uses; none: no box. `stretch`: true, down to the page's foot; a number,
--- at least that high (two boxes side by side, one height). Returns the y under it.
local function listBox(p, x, y, w, caption, rows, stretch)
  local n = countRows(rows)
  if n == 0 then return y end
  local h = rowsHeight(n)
  if stretch == true then h = max(h, PAGE_H - y) elseif stretch then h = max(h, stretch) end
  Box(p, x, y, w, h, caption)
  local ry = y + CAP_H
  for _, r in ipairs(rows) do
    if shows(r.key) then
      Row(p, x + 8, ry, w - 16, r)
      ry = ry + ROW_H
    end
  end
  return y + h + GAP
end

--- A boxed number under its caption: armor, hit points.
local function Emblem(p, x, y, w, h, caption, key, style)
  Box(p, x, y, w, h, caption)
  V(p, style or "num", x + 2, y + CAP_H, w - 4, h - CAP_H - 4, key, nil, "CENTER")
end

---------------------------------------------------------------------------
-- Page I: abilities and combat
---------------------------------------------------------------------------

local ABILITIES = {
  { key = "str", caption = "STRENGTH" }, { key = "agi", caption = "AGILITY" }, { key = "sta", caption = "STAMINA" },
  { key = "int", caption = "INTELLECT" }, { key = "spi", caption = "SPIRIT" },
}
local AVOIDANCE = {
  { key = "dodge", label = "Dodge" }, { key = "parry", label = "Parry" }, { key = "block", label = "Block" },
  { key = "blockvalue", label = "Block value" },
}
local RESISTANCES = {
  { key = "resist", arg = 2, label = "Fire", dot = SCHOOL_COLOR.Fire },
  { key = "resist", arg = 3, label = "Nature", dot = SCHOOL_COLOR.Nature },
  { key = "resist", arg = 4, label = "Frost", dot = SCHOOL_COLOR.Frost },
  { key = "resist", arg = 5, label = "Shadow", dot = SCHOOL_COLOR.Shadow },
  { key = "resist", arg = 6, label = "Arcane", dot = SCHOOL_COLOR.Arcane },
}
local REGENERATION = {
  { key = "hp5", label = "Health, at rest" }, { key = "hp5combat", label = "Health, in combat" },
  { key = "mp5", label = "Mana, at rest" }, { key = "mp5cast", label = "Mana, casting" },
  { key = "mp5spirit", label = "Mana from spirit" },
}
local MELEE = {
  { key = "ap", label = "Attack power" }, { key = "crit", label = "Crit" }, { key = "hit", label = "Hit" },
  { key = "haste", label = "Haste" },
}
local RANGED = { { key = "rap", label = "Attack power" }, { key = "rcrit", label = "Crit" }, { key = "rhit", label = "Hit" } }
local SPELL = {
  { key = "healing", label = "Bonus healing" }, { key = "healcrit", label = "Healing crit" },
  { key = "spellpen", label = "Penetration" }, { key = "spellhaste", label = "Haste" },
}
local SPELL_HEAD = {                         -- boxed across the top of spellcasting: of your best school
  { key = "spelldmg", caption = "POWER" }, { key = "spellcrit", caption = "CRIT" }, { key = "spellhit", caption = "HIT" },
}
-- (CS-28, 0.7.4-beta2: the user, "if gear score overlaps with item level avg, let's make it gear score and sum of item
-- levels": it does. 2027-01-02, "Put it back": the average returned, since Forever's own character window does not
-- show it, see the pack's DESIGN.) `with`: a second reading on the same row, each under a small caption. Sum and
-- average share one row: a fourth would push a shaman's spellcasting box about 12 px off the page.
local GEAR = { { key = "gearscore", label = "Gear score" },
  { key = "ilvlsum", label = "Item level", caption = "SUM", with = { key = "ilvl", caption = "AVG" } },
  { key = "durability", label = "Lowest durability" } }

local who, skillList                         -- ns.Sheet's identity and skills, as last read
local proficiencyText = ""                   -- page I's summary of armor proficiencies and languages
local proficiencyTight = ""                  -- the same without the blank lines, for a box with little room

local function names(list)
  local out = {}
  for i = 1, list.n do out[#out + 1] = list[i].name end
  return table.concat(out, ", ")
end

--- The paragraph of page I's last box: what armor the character may wear, what it speaks (page II has the rest).
local function summarise()
  if not (skillList and skillList.ok) then
    proficiencyText = "The game lists no skills for this character."
    proficiencyTight = proficiencyText
    return
  end
  local parts = {}
  if skillList.armor.n > 0 then parts[#parts + 1] = "Armor: " .. names(skillList.armor) .. "." end
  if skillList.language.n > 0 then parts[#parts + 1] = "Languages: " .. names(skillList.language) .. "." end
  local trades = {}
  for i = 1, skillList.profession.n do trades[#trades + 1] = skillList.profession[i].name end
  for i = 1, skillList.secondary.n do trades[#trades + 1] = skillList.secondary[i].name end
  if #trades > 0 then parts[#parts + 1] = "Trades: " .. table.concat(trades, ", ") .. "." end
  if #parts == 0 then parts[1] = "Nothing listed: unfold the headers of the game's Skills panel." end
  proficiencyText = table.concat(parts, "\n\n")
  proficiencyTight = table.concat(parts, "\n")
end

--- An attribute's box: its name, the number, and in the pill what gear and buffs add to the bare character.
local function ability(p, i, y, h)
  local a = ABILITIES[i]
  Box(p, XA, y, WA, h)
  T(p, "cap", XA, y + 6, WA, a.caption, "CENTER", FAINT)
  local part = S.Attribute(i)
  if HC:ReadingApplies(STAT[a.key].id) then
    V(p, "num", XA + 2, y + 18, WA - 4, 36, a.key, nil, "CENTER")
  else
    -- (intellect on a class without mana: not a reading it uses, still a number on its sheet)
    T(p, "num", XA, y + 22, WA, part.eff and format("%d", part.eff) or "-", "CENTER", FAINT)
  end
  Pill(p, XA + 20, y + h - 26, WA - 40, 18)
  local bonus = part.bonus
  local text, c = "-", FAINT
  if bonus then
    if bonus ~= part.shownBonus then
      part.shownBonus, part.bonusText = bonus, format("%+d", bonus)
    end
    text = part.bonusText
    c = part.stale and FAINT or (bonus > 0 and GOOD or (bonus < 0 and BAD or FAINT))
  end
  T(p, "body", XA + 20, y + h - 23, WA - 40, text, "CENTER", c)
  local base = part.base
  if base ~= part.shownBase then
    part.shownBase = base
    part.tip = base and format("%d of your own, %+d from gear and buffs.", base, bonus or 0) or nil
  end
  Hover(p, XA + 20, y + h - 26, WA - 40, 18, "plain", nil, "Gear and buffs", part.tip
    or "What gear and buffs add to this attribute.")
end

local function speedEmblem(p, x, y, w, h)
  Box(p, x, y, w, h, "SPEED")
  local pct, stale = S.Speed()
  local fs = T(p, "num", x, y + CAP_H + floor((h - CAP_H - 4 - 28) / 2), w, nil, "CENTER", stale and FAINT or INK)
  if pct then fs:SetFormattedText("%d%%", floor(pct + 0.5)) else fs:SetText("-") end
  Hover(p, x, y, w, h, "plain", nil, "Speed",
    "How fast you can run now, against a character on foot (100%): a mount or a run-speed bonus raises it. In combat the game hides it: the last value read.")
end

local function attacks(p, x, y, w)
  local weapons = S.Weapons()
  local n = 0
  for _, wp in ipairs(weapons) do if wp.has then n = n + 1 end end
  local h = CAP_H + 12 + n * 26 + PAD_T
  Box(p, x, y, w, h, "ATTACKS")
  -- five columns in the 264 inside the box: the weapon (its icon, then its name, cut short when long: the hover
  -- has it whole), skill, damage, speed ("2.35 s" needs 42: in 34 it ran over the damage), damage per second
  local ix = x + 6
  local hy = y + CAP_H
  T(p, "cap", ix, hy, 96, "WEAPON", nil, FAINT)
  T(p, "cap", ix + 82, hy, 44, "SKILL", "RIGHT", FAINT)
  T(p, "cap", ix + 126, hy, 60, "DAMAGE", "RIGHT", FAINT)
  T(p, "cap", ix + 186, hy, 42, "SPEED", "RIGHT", FAINT)
  T(p, "cap", ix + 228, hy, 36, "DPS", "RIGHT", FAINT)
  local ry = hy + 12
  for _, wp in ipairs(weapons) do
    if wp.has then
      if wp.texture then Icon(p, ix, ry + 3, 20, wp.texture) end
      T(p, "body", ix + 24, ry + 7, 70, wp.name or wp.label)
      Hover(p, ix, ry, 96, 26, "slot", wp)
      V(p, "body", ix + 96, ry, 30, 26, wp.skill, nil, "RIGHT")
      if wp.lo ~= wp.shownLo or wp.hi ~= wp.shownHi then
        wp.shownLo, wp.shownHi = wp.lo, wp.hi
        wp.range = wp.lo and format("%d - %d", floor(wp.lo + 0.5), floor(wp.hi + 0.5)) or "-"
      end
      T(p, "body", ix + 126, ry + 7, 58, wp.range, "RIGHT", wp.stale and FAINT or INK)
      V(p, "body", ix + 186, ry, 42, 26, wp.speed, nil, "RIGHT")
      V(p, "body", ix + 228, ry, 36, 26, wp.dps, nil, "RIGHT")
      Line(p, ix, ry + 25, w - 12)
      ry = ry + 26
    end
  end
  return y + h + GAP
end

local function newSlot(p)
  local b = CreateFrame("Button", nil, p)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.bg:SetColorTexture(SHADE[1], SHADE[2], SHADE[3], 1)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 1, -1)
  b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
  b.edges = K.Edges(b, b, "OVERLAY")
  b.wear = b:CreateTexture(nil, "OVERLAY")
  b.wear:SetPoint("BOTTOMLEFT", 2, 2)
  b.wear:SetHeight(3)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.2)
  K.Tip(b, hoverTip)
  b.kind = "slot"
  return b
end

--- One slot of the paper doll: the item's icon in a border of its quality's colour, the slot's own art when empty,
--- and a bar along its foot once the item is worn down.
local function Slot(p, x, y, size, e)
  local b = p:Take("slot", newSlot)                  -- (a widget of the pack's own in the page's pools)
  p:Place(b, x, y)
  b:SetSize(size, size)
  b.d = e
  if e.texture then
    b.icon:SetTexture(e.texture)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b.icon:SetAlpha(1)
    b.icon:Show()
    local items = rawget(_G, "ITEM_QUALITY_COLORS")
    local q = e.quality and type(items) == "table" and items[e.quality] or nil
    local c = e.quality and QUALITY[e.quality] or RULE
    if type(q) == "table" and q.r then K.PaintEdges(b.edges, q.r, q.g, q.b, 1)
    else K.PaintEdges(b.edges, c[1], c[2], c[3], 1) end
  else
    if e.empty then
      b.icon:SetTexture(e.empty)
      b.icon:SetTexCoord(0, 1, 0, 1)
      b.icon:SetAlpha(0.45)
      b.icon:Show()
    else
      b.icon:Hide()
    end
    K.PaintEdges(b.edges, RULE[1], RULE[2], RULE[3], 0.6)
  end
  local wear = e.durability
  if e.texture and wear and wear < 1 then
    b.wear:SetWidth(max(1, floor((size - 4) * wear + 0.5)))
    if wear < 0.25 then b.wear:SetColorTexture(0.9, 0.1, 0.1, 1)
    elseif wear < 0.5 then b.wear:SetColorTexture(1, 0.8, 0, 1)
    else b.wear:SetColorTexture(0.1, 0.8, 0.1, 1) end
    b.wear:Show()
  else
    b.wear:Hide()
  end
  b:Show()
end

local SLOT, SLOT_GAP = 32, 5

-- a gear row is there when its reading applies, or the one it shares the row with
local function gearRowShows(r) return shows(r.key) or (r.with ~= nil and shows(r.with.key)) end

--- A row with two readings, each behind a small caption: the label, then (from the right) the second and the first.
local PAIR_W, PAIR_CAP = 34, 22
local function PairRow(p, x, y, w, r)
  T(p, "body", x, y + 2, w - 2 * (PAIR_W + PAIR_CAP), r.label)
  Line(p, x, y + ROW_H - 1, w)
  local vx = x + w
  for _, part in ipairs({ r.with, r }) do
    if shows(part.key) then
      vx = vx - PAIR_W
      V(p, "body", vx, y, PAIR_W, ROW_H, part.key, nil, "RIGHT")
      vx = vx - PAIR_CAP
      T(p, "cap", vx, y + 4, PAIR_CAP - 2, part.caption, "RIGHT", FAINT)
    end
  end
end

--- What is worn, five slots across; under them the gear score, item level (its sum and its average on one row), the
--- item that breaks first, and the purse.
local function equipment(p, x, y, w, stretch)
  local gear = S.Equipment()
  local grid = 4 * SLOT + 3 * SLOT_GAP
  local rows = 0
  for _, r in ipairs(GEAR) do if gearRowShows(r) then rows = rows + 1 end end
  local top = CAP_H + 2
  local h = top + grid + 6 + rows * ROW_H + 4 + 18 + PAD_T
  if stretch then h = max(h, PAGE_H - y) end
  Box(p, x, y, w, h, "EQUIPMENT")
  local gx = x + floor((w - (5 * SLOT + 4 * SLOT_GAP)) / 2)
  for i, e in ipairs(gear) do
    local col, row = (i - 1) % 5, floor((i - 1) / 5)
    Slot(p, gx + col * (SLOT + SLOT_GAP), y + top + row * (SLOT + SLOT_GAP), SLOT, e)
  end
  local ry = y + top + grid + 6
  for _, r in ipairs(GEAR) do
    if r.with and gearRowShows(r) then
      PairRow(p, x + 8, ry, w - 16, r)
      ry = ry + ROW_H
    elseif not r.with and shows(r.key) then
      Row(p, x + 8, ry, w - 16, r)
      ry = ry + ROW_H
    end
  end
  -- the purse: gold, silver, copper, from the right
  local money = S.Money()
  ry = ry + 5
  T(p, "cap", x + 8, ry + 2, 50, "PURSE", nil, FAINT)
  if money then
    local cx = x + w - 8
    for i = 1, 3 do                          -- copper, silver, gold
      local part = i == 1 and money % 100 or (i == 2 and floor(money / 100) % 100 or floor(money / 10000))
      local pw = i == 3 and 54 or 18
      Icon(p, cx - 12, ry, 12, COIN[4 - i], true)
      local fs = T(p, "body", cx - 14 - pw, ry, pw, nil, "RIGHT")
      fs:SetFormattedText("%d", part)
      cx = cx - 14 - pw - 4
    end
  else
    T(p, "body", x + w - 68, ry, 60, "-", "RIGHT", FAINT)
  end
  return y + h + GAP
end

local function schools()
  local token = who and who.classToken
  return token and ns.CLASS_SCHOOLS[token] or nil
end

--- How many rows the spellcasting box would hold for this character (0: it has no spells to speak of).
local function spellRows()
  local n = countRows(SPELL)
  local list = shows("spelldmg") and schools() or nil
  if list then n = n + #list end
  if shows("spellhit") then n = n + 1 end
  return n
end

--- Spellcasting: power, crit and hit boxed across the top as the tabletop sheet does its three, then each school the
--- class casts with its damage and crit, then healing, penetration and haste.
local function spellcasting(p, x, y, w)
  local list = shows("spelldmg") and schools() or nil
  local minis = 0
  for _, m in ipairs(SPELL_HEAD) do if shows(m.key) then minis = minis + 1 end end
  Box(p, x, y, w, PAGE_H - y, "SPELLCASTING")
  local ry = y + CAP_H
  if minis > 0 then
    local mw = floor((w - 12 - (minis - 1) * 4) / minis)
    local i = 0
    for _, m in ipairs(SPELL_HEAD) do
      if shows(m.key) then
        Emblem(p, x + 6 + i * (mw + 4), ry, mw, 44, m.caption, m.key, "mid")
        i = i + 1
      end
    end
    ry = ry + 44 + 6
  end
  if list and #list > 0 then
    T(p, "cap", x + 8, ry, 60, "SCHOOL", nil, FAINT)
    T(p, "cap", x + w - 110, ry, 50, "DAMAGE", "RIGHT", FAINT)
    T(p, "cap", x + w - 58, ry, 50, "CRIT", "RIGHT", FAINT)
    ry = ry + 12
    for _, k in ipairs(list) do
      local name = ns.SPELL_SCHOOL[k]
      Dot(p, x + 8, ry + 4, SCHOOL_COLOR[name] or INK, true)
      T(p, "body", x + 21, ry + 2, w - 21 - 112, name)
      V(p, "body", x + w - 112, ry, 52, ROW_H, "spelldmg", k, "RIGHT")
      V(p, "body", x + w - 60, ry, 52, ROW_H, "spellcrit", k, "RIGHT")
      Line(p, x + 8, ry + ROW_H - 1, w - 16)
      ry = ry + ROW_H
    end
  end
  for _, r in ipairs(SPELL) do
    if shows(r.key) then
      Row(p, x + 8, ry, w - 16, r)
      ry = ry + ROW_H
    end
  end
end

local function drawCombat(p)
  -- the attributes, down the left
  local ah = floor((PAGE_H - 4 * GAP) / 5)
  for i = 1, 5 do ability(p, i, (i - 1) * (ah + GAP), ah) end

  local caster = spellRows() > 0

  -- armor, Defense, speed; hit points and mana; the attacks; melee and ranged
  local y = 0
  local ew = floor((WC - 2 * GAP) / 3)
  Emblem(p, XC, y, ew, 80, "ARMOR", "armor")
  Emblem(p, XC + ew + GAP, y, ew, 80, "DEFENSE", "defense")
  speedEmblem(p, XC + 2 * (ew + GAP), y, WC - 2 * (ew + GAP), 80)
  y = y + 80 + GAP
  if shows("power") then
    local half = floor((WC - GAP) / 2)
    Emblem(p, XC, y, half, 72, "HIT POINTS", "health")
    Emblem(p, XC + half + GAP, y, WC - half - GAP, 72, "MANA", "power")
  else
    Emblem(p, XC, y, WC, 72, "HIT POINTS", "health")
  end
  y = y + 72 + GAP
  y = attacks(p, XC, y, WC)
  -- Regeneration goes under melee where there is room for it (2026-12-17, the user's first look: four melee rows
  -- sat in a box that ran empty to the page's foot): melee then ends at its rows, regeneration has the width its
  -- labels need, and the paragraph on the left has the room it was short of. No room (three weapons): as before,
  -- melee runs to the foot and regeneration stays on the left.
  local regenRows = caster and countRows(REGENERATION) or 0
  local meleeH = rowsHeight(max(countRows(MELEE), countRows(RANGED)))
  local regenUnder = regenRows > 0 and PAGE_H - (y + meleeH + GAP) >= rowsHeight(regenRows)
  local stretch = true
  if regenUnder then stretch = meleeH end
  if countRows(RANGED) > 0 then
    local half = floor((WC - GAP) / 2)
    listBox(p, XC, y, half, "MELEE", MELEE, stretch)
    listBox(p, XC + half + GAP, y, WC - half - GAP, "RANGED", RANGED, stretch)
  else
    listBox(p, XC, y, WC, "MELEE", MELEE, stretch)
  end
  if regenUnder then listBox(p, XC, y + meleeH + GAP, WC, "REGENERATION PER 5 SEC", REGENERATION, true) end

  -- avoidance, resistances, regeneration when it is not under melee, and what the character is proficient in
  y = 0
  y = listBox(p, XB, y, WB, "AVOIDANCE", AVOIDANCE)
  y = listBox(p, XB, y, WB, "RESISTANCES", RESISTANCES)
  if caster and not regenUnder then y = listBox(p, XB, y, WB, "REGENERATION PER 5 SEC", REGENERATION) end
  if PAGE_H - y >= 60 then
    local bh = PAGE_H - y
    Box(p, XB, y, WB, bh, "PROFICIENCIES & LANGUAGES")
    Para(p, XB + 8, y + CAP_H + 2, WB - 16, bh - CAP_H - 8, bh >= 150 and proficiencyText or proficiencyTight)
  end

  -- what is worn, then spellcasting (a class with no spells: its regeneration instead)
  y = equipment(p, XD, 0, WD, not caster and countRows(REGENERATION) == 0)
  if caster then spellcasting(p, XD, y, WD)
  else listBox(p, XD, y, WD, "REGENERATION PER 5 SEC", REGENERATION, true) end
end

---------------------------------------------------------------------------
-- Page II: proficiencies
---------------------------------------------------------------------------

--- "280/300", with what gear adds after it in green: made again only when one of the three moves.
local function skillText(e)
  if e.rank ~= e.shownRank or e.max ~= e.shownMax or e.mod ~= e.shownMod then
    e.shownRank, e.shownMax, e.shownMod = e.rank, e.max, e.mod
    if e.max <= 1 then e.text = ""
    elseif e.mod ~= 0 then e.text = format("%d/%d %s%+d|r", e.rank, e.max, GOOD_CODE, e.mod)
    else e.text = format("%d/%d", e.rank, e.max) end
  end
  return e.text
end

local function skillFrac(e) return e.max > 0 and e.rank / e.max or 0 end
local function skillColor(e) return (e.max > 1 and e.rank >= e.max) and BRASS or RULE end

--- A weapon skill: a mark (filled: the weapon you hold), its name, a bar toward its cap, the numbers.
local function skillRow(p, x, y, w, e, reading)
  Dot(p, x, y + 5, INK, wield[e.id] == true)
  T(p, "body", x + 13, y + 3, w - 13 - 150, e.name)
  if e.max > 1 then Bar(p, x + w - 142, y + 6, 70, 7, skillFrac(e), skillColor(e)) end
  T(p, "body", x + w - 68, y + 3, 68, skillText(e), "RIGHT")
  Line(p, x, y + 18, w)
  Hover(p, x, y, w, 19, "skill", e, reading)
end

--- A profession: its icon, its name in the display face, how far it is trained, a bar and the numbers.
local function professionCard(p, x, y, w, e, small)
  local size = small and 22 or 32
  local tx = x + size + 8
  Icon(p, x, y + 6, size, S.ProfessionIcon(e.base or e.id))
  if small then
    T(p, "body", tx, y + 4, w - size - 8 - 70, e.name)
    Bar(p, tx, y + 20, w - size - 8 - 72, 6, skillFrac(e), skillColor(e))
    T(p, "body", x + w - 68, y + 14, 68, skillText(e), "RIGHT")
  else
    T(p, "head", tx, y + 5, w - size - 8 - 80, e.name)
    T(p, "body", x + w - 80, y + 7, 80, S.ProfessionStep(e.max), "RIGHT", FAINT)
    Bar(p, tx, y + 28, w - size - 8 - 72, 8, skillFrac(e), skillColor(e))
    T(p, "body", x + w - 68, y + 24, 68, skillText(e), "RIGHT")
  end
  Hover(p, x - 2, y + 2, w + 4, small and 30 or 42, "skill", e, "hcstats:profession")
end

--- A box of plain names with a filled mark each (armor proficiencies, languages), numbers where the line has them.
local function nameBox(p, x, y, w, caption, list, cap, stretch)
  local n = min(list.n, cap or list.n)
  if n == 0 then return y end
  local h = rowsHeight(n)
  if stretch then h = max(h, PAGE_H - y) end
  Box(p, x, y, w, h, caption)
  local ry = y + CAP_H
  for i = 1, n do
    local e = list[i]
    Dot(p, x + 8, ry + 4, INK, true)
    T(p, "body", x + 21, ry + 2, w - 21 - 78, e.name)
    T(p, "body", x + w - 76, ry + 2, 68, skillText(e), "RIGHT", FAINT)
    Line(p, x + 8, ry + ROW_H - 1, w - 16)
    Hover(p, x + 8, ry, w - 16, ROW_H, "skill", e)
    ry = ry + ROW_H
  end
  return y + h + GAP
end

local NOTES = "A filled mark beside a weapon skill: you hold that weapon now. A brass bar is at its cap for your level.\n\nRight-click a weapon skill or a profession to put it on a board as a bar toward its cap."
local FOLDED = "\n\nA header folded in the game's Skills panel hides its lines here too: unfold it there."

local function drawProficiencies(p)
  local sk = skillList
  local x1, w1, x2, w2, x3, w3 = M, 262, M + 262 + 8, 250, M + 262 + 8 + 250 + 8, 228

  -- weapon proficiencies, the whole first column
  Box(p, x1, 0, w1, PAGE_H, "WEAPON PROFICIENCIES")
  if not sk.ok then
    Para(p, x1 + 8, CAP_H + 4, w1 - 16, 40, "The game lists no skills for this character.", FAINT)
  elseif sk.weapon.n == 0 then
    Para(p, x1 + 8, CAP_H + 4, w1 - 16, 40, "No weapon skill listed.", FAINT)
  end
  local ry = CAP_H
  for i = 1, min(sk.weapon.n, 22) do
    skillRow(p, x1 + 8, ry, w1 - 16, sk.weapon[i], "hcstats:skill")
    ry = ry + 19
  end

  -- professions, secondary skills, class skills
  local y = 0
  local np = min(sk.profession.n, 3)
  local h = PAD_T + max(np, 1) * 46 + CAP_H
  Box(p, x2, y, w2, h, "PROFESSIONS")
  if np == 0 then Para(p, x2 + 8, y + CAP_H + 4, w2 - 16, 30, "No profession learned yet.", FAINT) end
  for i = 1, np do professionCard(p, x2 + 8, y + CAP_H + (i - 1) * 46, w2 - 16, sk.profession[i]) end
  y = y + h + GAP
  local nsec = min(sk.secondary.n, 6)
  local classes = min(sk.class.n, 8)
  if nsec > 0 then
    h = PAD_T + nsec * 34 + CAP_H
    if classes == 0 then h = max(h, PAGE_H - y) end
    Box(p, x2, y, w2, h, "SECONDARY SKILLS")
    for i = 1, nsec do professionCard(p, x2 + 8, y + CAP_H + (i - 1) * 34, w2 - 16, sk.secondary[i], true) end
    y = y + h + GAP
  end
  nameBox(p, x2, y, w2, "CLASS SKILLS", sk.class, 8, true)

  -- armor proficiencies, languages, anything the sheet can't place, and how to read the page
  y = 0
  y = nameBox(p, x3, y, w3, "ARMOR PROFICIENCIES", sk.armor, 6)
  y = nameBox(p, x3, y, w3, "LANGUAGES", sk.language, 5)
  y = nameBox(p, x3, y, w3, "OTHER SKILLS", sk.other, 8)
  if PAGE_H - y >= 70 then
    Box(p, x3, y, w3, PAGE_H - y, "NOTES")
    Para(p, x3 + 8, y + CAP_H + 2, w3 - 16, PAGE_H - y - CAP_H - 8, sk.collapsed > 0 and (NOTES .. FOLDED) or NOTES, FAINT)
  end
end

---------------------------------------------------------------------------
-- Page III: allies and deeds
---------------------------------------------------------------------------

local function standingColor(reaction)
  if not reaction then return INK end
  if reaction <= 3 then return BAD elseif reaction >= 5 then return GOOD end
  return INK
end

local function deed(id)
  local info = deedInfo[id]
  if info == nil then
    local r = HC.GetReading and HC:GetReading(id)
    info = r and { id = id, title = r.title or id, tip = r.description } or false
    deedInfo[id] = info
  end
  return info
end

local numberText = {}                        -- (the experience rows: text made again only when a number moves)
local function numbered(slot, pattern, a, b)
  local c = numberText[slot]
  if not c then c = {}; numberText[slot] = c end
  if c.a ~= a or c.b ~= b then
    c.a, c.b = a, b
    c.text = b and format(pattern, HC:FormatNumber(a), HC:FormatNumber(b)) or format(pattern, HC:FormatNumber(a))
  end
  return c.text
end

--- Returns the height the page needs (the reputation list can outgrow the window: the page then scrolls).
local function drawAllies(p)
  local reps = S.Reputations()
  local x, w = M, 440
  local top = CAP_H + 2                      -- under the box's caption: the guild's own caption, name and rule
  local need = top + 36 + max(reps.n, 2) * 18 + 6 + PAD_T
  local h = max(PAGE_H, need)

  -- the guild, then every faction as the reputation panel lists them
  Box(p, x, 0, w, h, "ALLIES & ORGANIZATIONS")
  T(p, "cap", x + 8, top, 80, "GUILD", nil, FAINT)
  T(p, "head", x + 8, top + 11, w - 16 - 150, who.guild or "No guild", nil, who.guild and INK or FAINT)
  T(p, "body", x + w - 158, top + 14, 150, who.guildRank, "RIGHT", FAINT)
  Line(p, x + 8, top + 32, w - 16, 1, RULE, 0.6)
  local ry = top + 36
  if not reps.ok then
    Para(p, x + 8, ry, w - 16, 30, "The game lists no reputations for this character.", FAINT)
  elseif reps.n == 0 then
    Para(p, x + 8, ry, w - 16, 30, "No faction met yet.", FAINT)
  end
  for i = 1, reps.n do
    local e = reps[i]
    if e.header then
      T(p, "cap", x + 8, ry + 6, w - 16, e.name, nil, FAINT)
    else
      T(p, "body", x + 16, ry + 2, 190, e.name)
      T(p, "body", x + 212, ry + 2, 84, e.standing, nil, standingColor(e.reaction))
      if e.span then Bar(p, x + 300, ry + 6, 130, 7, e.cur / e.span, standingColor(e.reaction)) end
      Hover(p, x + 8, ry, w - 16, 18, "rep", e)
    end
    ry = ry + 18
  end

  -- experience
  local rx, rw = M + w + 8, W - 2 * M - w - 8
  local xp = S.Experience()
  local y = 0
  local rows = xp.capped and 1 or 4
  local bh = rowsHeight(rows)
  Box(p, rx, y, rw, bh, "EXPERIENCE")
  local ty = y + CAP_H
  PlainRow(p, rx + 8, ty, rw - 16, "Level", who.level and format("%d", who.level) or "-")
  if not xp.capped then
    PlainRow(p, rx + 8, ty + ROW_H, rw - 16, "Experience", numbered("xp", "%s / %s", xp.cur, xp.max))
    PlainRow(p, rx + 8, ty + 2 * ROW_H, rw - 16, "Rested", numbered("rested", "+%s", xp.rested), "Experience that counts double from kills until it runs out; an inn or a city builds it.")
    PlainRow(p, rx + 8, ty + 3 * ROW_H, rw - 16, "To the next level", numbered("left", "%s", xp.max - xp.cur))
  end
  y = y + bh + GAP

  -- hearth and home
  local home, zone = S.Home(), S.Zone()
  local free, total = S.Bags()
  local money = S.Money()
  bh = rowsHeight(4)
  Box(p, rx, y, rw, bh, "HEARTH & HOME")
  ty = y + CAP_H
  PlainRow(p, rx + 8, ty, rw - 16, "Home", home or "-", "Where your hearthstone takes you.")
  PlainRow(p, rx + 8, ty + ROW_H, rw - 16, "Now in", zone or "-")
  PlainRow(p, rx + 8, ty + 2 * ROW_H, rw - 16, "Room in your bags", free and numbered("bags", "%s of %s free", free, total) or "-")
  PlainRow(p, rx + 8, ty + 3 * ROW_H, rw - 16, "Purse", money and HC:FormatMoney(money) or "-")
  y = y + bh + GAP

  -- what this session counted: Hard Counters' own readings and its other packs', where they are on
  Box(p, rx, y, rw, max(PAGE_H - y, rowsHeight(#S.DEEDS + 1)), "THIS SESSION")
  ty = y + CAP_H
  local any = false
  for _, id in ipairs(S.DEEDS) do
    local info = deed(id)
    if info and not (HC.IsExperimental and HC:IsExperimental(id)) then
      local _, text, _, state = HC:Reading(id, "session")
      if state == nil and text then
        T(p, "body", rx + 8, ty + 2, rw - 16 - 110, info.title)
        T(p, "body", rx + rw - 8 - 130, ty + 2, 130, text, "RIGHT")
        Line(p, rx + 8, ty + ROW_H - 1, rw - 16)
        Hover(p, rx + 8, ty, rw - 16, ROW_H, "deed", info)
        ty = ty + ROW_H
        any = true
      end
    end
  end
  if not any then
    Para(p, rx + 8, ty + 4, rw - 16, 44, "Nothing counted yet: these are Hard Counters' own numbers since you logged in, from the trackers that are on.", FAINT)
  end
  return PAGE_Y + h + M
end

---------------------------------------------------------------------------
-- The sheet: the banner, the page tabs, the open page
---------------------------------------------------------------------------

local win, sheet, banner
local pages, pageFrames, tabs = {}, {}, nil  -- the kit's pages, the frames they are painted on, the row of page tabs
local page, sheetH = 1, H
local elapsed, slowIn = 0, 0

--- Text on the leather band: one of the kit's styles on its leather ground (light text, the game's shadow).
local function bandText(parent, style, c)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  K.Face(fs, style, "leather")
  fs:SetJustifyH("LEFT")
  fs:SetWordWrap(false)
  fs:SetTextColor(c[1], c[2], c[3])
  return fs
end

local FIELDS = { "CLASS & LEVEL", "RACE", "FACTION", "GUILD", "REALM", "EXPERIENCE POINTS" }

local function buildBanner()
  local b = {}
  b.band = sheet:CreateTexture(nil, "BORDER")
  b.band:SetPoint("TOPLEFT", sheet, "TOPLEFT", 0, 0)
  b.band:SetPoint("TOPRIGHT", sheet, "TOPRIGHT", 0, 0)
  b.band:SetHeight(BAND + XP_H)
  b.band:SetColorTexture(LEATHER[1], LEATHER[2], LEATHER[3], 1)

  -- the portrait in a gold frame, the level on a plate at its corner
  b.portrait = sheet:CreateTexture(nil, "ARTWORK")
  b.portrait:SetPoint("TOPLEFT", sheet, "TOPLEFT", M, -11)
  b.portrait:SetSize(56, 56)
  b.portraitEdge = K.Edges(sheet, b.portrait, "OVERLAY")
  K.PaintEdges(b.portraitEdge, GOLD[1], GOLD[2], GOLD[3], 0.7)
  b.plate = sheet:CreateTexture(nil, "OVERLAY")
  b.plate:SetPoint("BOTTOMRIGHT", b.portrait, "BOTTOMRIGHT", 6, -5)
  b.plate:SetSize(24, 15)
  b.plate:SetColorTexture(0, 0, 0, 0.85)
  b.level = bandText(sheet, "body", GOLD)
  b.level:SetPoint("CENTER", b.plate, "CENTER", 0, 0)
  b.level:SetJustifyH("CENTER")

  -- the name: its caption, the name, a rule under it (captions run above what they name: the user, 2026-12-17)
  b.nameCap = bandText(sheet, "cap", DIM)
  b.nameCap:SetPoint("TOPLEFT", sheet, "TOPLEFT", 84, -9)
  b.nameCap:SetText("CHARACTER NAME")
  b.name = bandText(sheet, "name", GOLD)
  b.name:SetPoint("TOPLEFT", sheet, "TOPLEFT", 84, -21)
  b.name:SetWidth(250)
  b.nameRule = sheet:CreateTexture(nil, "ARTWORK")
  b.nameRule:SetPoint("TOPLEFT", sheet, "TOPLEFT", 84, -54)
  b.nameRule:SetWidth(250)
  K.Hairline(b.nameRule)
  b.nameRule:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.45)

  -- six fields, three across: a caption, its value under it, on a rule
  b.fields = {}
  for i, caption in ipairs(FIELDS) do
    local col, row = (i - 1) % 3, floor((i - 1) / 3)
    local x, y = 350 + col * 142, 9 + row * 33
    local f = {}
    f.cap = bandText(sheet, "cap", DIM)
    f.cap:SetPoint("TOPLEFT", sheet, "TOPLEFT", x, -y)
    f.cap:SetText(caption)
    f.value = bandText(sheet, "prose", BONE)
    f.value:SetPoint("TOPLEFT", sheet, "TOPLEFT", x, -(y + 11))
    f.value:SetWidth(134)
    f.rule = sheet:CreateTexture(nil, "ARTWORK")
    f.rule:SetPoint("TOPLEFT", sheet, "TOPLEFT", x, -(y + 26))
    f.rule:SetWidth(134)
    K.Hairline(f.rule)
    f.rule:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.45)
    b.fields[i] = f
  end

  -- the experience bar along the band's foot: this level so far, and how far rested experience reaches
  b.xp = CreateFrame("Button", nil, sheet)
  b.xp:SetPoint("TOPLEFT", sheet, "TOPLEFT", 0, -BAND)
  b.xp:SetSize(W, XP_H)
  b.xpTrough = b.xp:CreateTexture(nil, "BACKGROUND")
  b.xpTrough:SetAllPoints()
  b.xpTrough:SetColorTexture(0, 0, 0, 0.7)
  b.xpRested = b.xp:CreateTexture(nil, "BORDER")
  b.xpRested:SetPoint("TOPLEFT", b.xp, "TOPLEFT", 0, 0)
  b.xpRested:SetHeight(XP_H)
  b.xpRested:SetColorTexture(0.25, 0.45, 0.85, 0.8)
  b.xpFill = b.xp:CreateTexture(nil, "ARTWORK")
  b.xpFill:SetPoint("TOPLEFT", b.xp, "TOPLEFT", 0, 0)
  b.xpFill:SetHeight(XP_H)
  b.xpFill:SetColorTexture(0.58, 0.20, 0.62, 1)
  b.xp.kind = "plain"
  b.xp.a = "Experience"
  K.Tip(b.xp, hoverTip)
  return b
end

local shown = {}                             -- (the banner's composed texts: made again only when a part moves)

local function drawBanner()
  local b = banner
  -- the portrait is drawn once each time the sheet is opened (it was asked for again every two seconds)
  if not shown.portrait then
    S.Call("SetPortraitTexture", b.portrait, "player")
    shown.portrait = true
  end
  b.name:SetText(who.name or "")
  if who.level then b.level:SetFormattedText("%d", who.level) else b.level:SetText("") end
  local f = b.fields
  if who.class ~= shown.class or who.level ~= shown.level then
    shown.class, shown.level = who.class, who.level
    shown.classLevel = who.class and (who.level and format("%s %d", who.class, who.level) or who.class) or "-"
  end
  f[1].value:SetText(shown.classLevel)
  local colors = rawget(_G, "RAID_CLASS_COLORS")
  local c = who.classToken and type(colors) == "table" and colors[who.classToken] or nil
  if type(c) == "table" and c.r then f[1].value:SetTextColor(c.r, c.g, c.b) else f[1].value:SetTextColor(1, 1, 1) end
  f[2].value:SetText(who.race or "-")
  f[3].value:SetText(who.faction or "-")
  f[4].value:SetText(who.guild or "None")
  -- (Forever gives no realm name: the field then holds where the hearthstone leads)
  if who.realm then
    f[5].cap:SetText("REALM")
    f[5].value:SetText(who.realm)
  else
    f[5].cap:SetText("HOME")
    f[5].value:SetText(S.Home() or "-")
  end
  local xp = S.Experience()
  if xp.capped then
    f[6].value:SetText("At the level cap")
    b.xpFill:Hide()
    b.xpRested:Hide()
    b.xp.b = "No further level to gain."
  else
    if xp.cur ~= shown.xp or xp.max ~= shown.xpMax or xp.rested ~= shown.rested then
      shown.xp, shown.xpMax, shown.rested = xp.cur, xp.max, xp.rested
      shown.xpText = format("%s / %s", HC:FormatNumber(xp.cur), HC:FormatNumber(xp.max))
      shown.xpTip = format("%s of %s this level (%d%%), %s to go.%s", HC:FormatNumber(xp.cur), HC:FormatNumber(xp.max),
        floor(xp.cur / xp.max * 100), HC:FormatNumber(xp.max - xp.cur),
        xp.rested > 0 and format(" Rested: %s more counts double (the lighter stretch).", HC:FormatNumber(xp.rested)) or "")
    end
    f[6].value:SetText(shown.xpText)
    b.xp.b = shown.xpTip
    local fw = floor(W * min(1, xp.cur / xp.max) + 0.5)
    if fw > 0 then b.xpFill:SetWidth(fw); b.xpFill:Show() else b.xpFill:Hide() end
    local rw = floor(W * min(1, (xp.cur + xp.rested) / xp.max) + 0.5)
    if xp.rested > 0 and rw > 0 then b.xpRested:SetWidth(rw); b.xpRested:Show() else b.xpRested:Hide() end
  end
end

local function sectionsOff()
  local n = 0
  for _, t in ipairs(SECTIONS) do if not HC:IsTrackerOn(t.id) then n = n + 1 end end
  return n
end

--- Redraw the sheet. `full`: the slow parts too (the banner, the skill and reputation lists, the page's height).
--- Returns the number of stat values page I shows (sections that are on), for tests.
function refresh(full)
  if not (win and win:IsShown() and sheet) then return 0 end
  if full then
    readExperimental()
    who = S.Identity()
    skillList = S.Skills()
    for k in pairs(wield) do wield[k] = nil end
    for _, wp in ipairs(S.Weapons()) do if wp.skillID then wield[wp.skillID] = true end end
    summarise()
    if standingReading == nil then
      standingReading = HC.GetReading and HC:GetReading("hcfarm:standing") and "hcfarm:standing" or false
    end
    drawBanner()
    local off = sectionsOff()
    sheet.turnOn:SetShown(off > 0)
    sheet.notice:SetShown(off > 0)
    if off > 0 then sheet.notice:SetText(off == 1 and "1 section is off" or format("%d sections are off", off)) end
    tabs:Select(page)
  end
  local p = pages[page]
  local need = H
  if page == 1 then
    drawn = 0
    p:Begin()
    drawCombat(p)
    p:Finish()
  elseif full then
    p:Begin()
    if page == 2 then drawProficiencies(p) else need = drawAllies(p) end
    p:Finish()
  else
    need = sheetH
  end
  if need ~= sheetH then
    sheetH = need
    sheet:SetHeight(need)
    if HC.RelayoutWindow then HC:RelayoutWindow(WINDOW) end
  end
  return drawn
end
ns.RefreshWindow = function() return refresh(true) end

--- Turn to a page (1 to 3). Returns the page shown.
function ns.ShowPage(n)
  if not pages[n] then return page end
  page = n
  for i, frame in ipairs(pageFrames) do frame:SetShown(i == n) end
  refresh(true)
  return page
end

local function build(f)
  win = f
  sheet = CreateFrame("Frame", nil, f)
  sheet:SetPoint("TOP", f, "TOP", 0, 0)
  sheet:SetSize(W, H)
  K.Ground(sheet, "parchment")                       -- the paper, under the banner and the pages
  local rim = K.Edges(sheet, sheet, "OVERLAY")
  K.PaintEdges(rim, LEATHER[1], LEATHER[2], LEATHER[3], 1)
  banner = buildBanner()

  -- the page tabs (the kit's: joined, the open page filled), and to their right what is off and the switch for it
  local labels, tips = {}, {}
  for i, label in ipairs(TABS) do
    labels[i] = NUMERAL[i] .. "   " .. label
    tips[i] = { title = label, kind = "Page", text = TAB_TIP[i], click = "Click: turn to this page." }
  end
  tabs = K.Tabs(sheet, labels, function(i) ns.ShowPage(i) end, { ground = "parchment", width = TAB_W, tips = tips })
  tabs:SetPoint("TOPLEFT", sheet, "TOPLEFT", M, -TABS_Y)
  sheet.turnOn = K.Action(sheet, "Turn on all", { title = "Turn on all", kind = "Action",
    text = "Every section of the sheet starts reading, here and on your boards. They are live readings: they cost nothing while no board or sheet shows them.",
    click = "Click: switch on every section you switched off." }, function()
    for _, t in ipairs(SECTIONS) do
      if not HC:IsTrackerOn(t.id) then HC:SetTrackerOn(t.id, true) end
    end
    refresh(true)
  end, { ground = "parchment", width = 96 })
  sheet.turnOn:SetPoint("TOPRIGHT", sheet, "TOPRIGHT", -M, -TABS_Y)
  sheet.notice = sheet:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  K.Face(sheet.notice, "body", "parchment")
  sheet.notice:SetPoint("RIGHT", sheet.turnOn, "LEFT", -8, 0)
  sheet.notice:SetJustifyH("RIGHT")
  sheet.notice:SetTextColor(BAD[1], BAD[2], BAD[3])
  local tabRule = sheet:CreateTexture(nil, "ARTWORK")
  tabRule:SetPoint("TOPLEFT", sheet, "TOPLEFT", M, -(TABS_Y + TAB_H))
  tabRule:SetWidth(W - 2 * M)
  K.Hairline(tabRule)
  tabRule:SetColorTexture(RULE[1], RULE[2], RULE[3], 1)

  for i = 1, 3 do
    local frame = CreateFrame("Frame", nil, sheet)
    frame:SetPoint("TOPLEFT", sheet, "TOPLEFT", 0, -PAGE_Y)
    frame:SetPoint("BOTTOMRIGHT", sheet, "BOTTOMRIGHT", 0, 0)
    frame:SetShown(i == page)
    pageFrames[i] = frame
    pages[i] = K.Ground(frame, "parchment")
  end

  -- while the window is open: page I twice a second (its values are asked of the game, nothing is cached but the
  -- last read), the rest every two seconds
  f.tick = function(_, dt)
    elapsed = elapsed + (dt or 0)
    if elapsed < 0.5 then return end
    elapsed = 0
    slowIn = slowIn - 1
    local full = slowIn <= 0
    if full then slowIn = 4 end
    -- a drawing error would come back twice a second: raise it once (the error catcher keeps it) and stop
    -- redrawing until the window is next shown
    local ok, err = pcall(refresh, full)
    if not ok then
      f:SetScript("OnUpdate", nil)
      error(err, 0)
    end
  end
end

HC:RegisterWindow(WINDOW, {
  title = "Character Stats", icon = "Interface\\Icons\\INV_Misc_Book_09",   -- (on its tab, Hard Counters 0.2.1+)
  about = "Your character sheet: abilities and combat, proficiencies and professions, allies and deeds.",   -- (the header's line, 0.4.0)
  width = W, height = H, minWidth = W, minHeight = H,
  minSize = function() return W, sheetH end,
  build = build,
  onShow = function(f) f:SetScript("OnUpdate", f.tick); slowIn = 4; shown.portrait = nil; refresh(true) end,
  onHide = function(f) f:SetScript("OnUpdate", nil) end,
})

function ns.ToggleWindow() HC:ToggleWindow(WINDOW) end

if HC:Supports("slash") then
  HC:RegisterSlash("stats", function() ns.ToggleWindow() end, "the Character Stats window", "Character Stats")
end

-- This tab's help and tour (Hard Counters' Help and Tab tour buttons): change them with the tab.
if HC.RegisterWindowHelp then
  HC:RegisterWindowHelp(WINDOW, {
    what = "Character Stats is your character sheet, laid out like a tabletop one: a banner with who you are, then three pages. Page I has your five attributes, avoidance, resistances, armor, hit points, your weapons, spellcasting and what you wear. Page II has every weapon skill, your professions, armor proficiencies and languages. Page III has your guild, your reputations, experience and what this session counted. Every stat on page I is a reading you can put on a board; a few readings are for boards only (per-second regeneration, the five-second rule): find them under + Tile.",
    can = {
      "Turn the pages with the tabs under the banner: {Abilities & Combat}, {Proficiencies}, {Allies & Deeds}.",
      "{Turn on all} when the sheet says sections are off: their numbers start reading, here and on your boards. A click on one number that reads off turns on its own section.",
      "Hover anything for what it means and where the number comes from; hover an item for the game's own tooltip.",
      "Alt+click a stat (as on a board): how its number is made, in a note any other click closes. An attribute's shows its base and what gear and buffs add.",
      "{Gear score} and {Item level}, under what you wear, are your gear in numbers: a score, and the item levels added up (SUM) and averaged (AVG). For the score and the sum, shirt and tabard don't count, an empty slot adds nothing, and a two-handed weapon counts for both hands. The average is the game's own. Alt+click the score or the sum for what each slot adds.",
      "Right-click a stat, a weapon skill, a profession or a reputation: {Add tile...} puts it on a board; {Its tracker} shows a stat's section in the Explorer.",
    },
    effect = "A section that is on can go on any board (Overview, + Tile, or the ready-made class boards, one for each role a class can play). In combat the game hides some stats from addons: those fade on the sheet and come back after the fight; most single values keep updating. Stats your class has no use for are left off the sheet.",
    tour = {
      { title = "The banner", text = "Your name, class and level, race, faction, guild and realm (your home, where the game names no realm), as the head of a tabletop sheet has them. The bar under the banner is this level's experience; the lighter stretch is how far your rested experience reaches." },
      { title = "Page I: Abilities & Combat", text = "Attributes down the left, each with what gear and buffs add in the pill under it. Then avoidance, resistances and regeneration; armor, Defense, speed and hit points; your weapons with skill, damage, speed and damage per second; spellcasting by school; and everything you wear, with a bar on an item once it is worn down." },
      { title = "Sections", text = "The stats belong to sections: Attributes, Melee, Ranged, Spell, Defense, Resistances, Gear. Each is a tracker; while one is off its numbers read off. {Turn on all} switches on every one at once." },
      { title = "Page II: Proficiencies", text = "{Proficiencies} lists every weapon skill as a bar toward its cap (a filled mark: the weapon you hold), your professions and secondary skills, class skills, the armor you can wear and the languages you speak. Right-click a weapon skill or a profession to put its bar on a board." },
      { title = "Page III: Allies & Deeds", text = "{Allies & Deeds} has your guild and every reputation with its standing, your experience, where your hearthstone takes you, the room in your bags, and what Hard Counters counted since you logged in." },
      { title = "From the sheet to your screen", text = "Every stat on page I is a reading. To keep one in sight while you play, right-click it and pick {Add tile...}; or go to Overview, {+ Tile} on a board, and pick it under its section; or make your class board with New board..." },
    },
  })
end
