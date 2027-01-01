-- Character Stats, phase 1 (DESIGN §8, decided 2026-11-19): the character sheet as live `now` readings with no
-- counters. Each reading asks the game when a board or the window draws it; nothing is stored, nothing polls.
-- Stats are secret in combat on Forever (CS-1): a reading then shows the last value it read out of combat, greyed,
-- with "in combat" after its title (Hard Counters' `stale` state, HC-28), never a secret. Rows that don't apply to
-- this character (parry for a mage) say so (`applies`, HC-28). The only derived rows are the ones against a target
-- (CS-15), on the formulas Forever's own client codes; the rest wait for CS-7.
-- Built ONLY on Hard Counters' public API (docs/API.md at the repo root).
-- luacheck: no max line length (descriptions: one sentence, one string)
local ADDON, ns = ...

local HC = HardCounters
if not HC or (HC.API_VERSION or 0) < 1 or not (HC.Supports and HC:Supports("liveTrackers")
    and HC:Supports("readingStates")) then return end

local type, select, ipairs = type, select, ipairs

ns.VERSION = "0.7.4-beta2"
ns.pack = HC:RegisterPack("CharacterStats", { namespace = "hcstats", version = ns.VERSION, title = "Character Stats" })

---------------------------------------------------------------------------
-- Reading the game. A reader returns a number, nil (no value: the call is missing or returned nothing) or SECRET.
---------------------------------------------------------------------------

local SECRET = {}
ns.SECRET = SECRET

local function anySecret(...)
  for i = 1, select("#", ...) do
    if HC:IsSecret((select(i, ...))) then return true end
  end
  return false
end

local function num(v)
  if type(v) ~= "number" or v ~= v then return nil end
  return v
end

--- The first return of fn(...), or SECRET, or nil.
local function first(fn, ...)
  if type(fn) ~= "function" then return nil end
  local v = fn(...)
  if anySecret(v) then return SECRET end
  return num(v)
end

--- Hit as the game's own character panel adds it (Forever's PaperDollFrame_SetHitChance, read 2026-12-19): the
--- bonus from hit rating (GetCombatRatingBonus(CR_HIT_...)) plus the modifier (GetHitModifier and its ranged and
--- spell kin). Reading the modifier alone lost whatever a client puts on gear as rating (a tester's report,
--- 2026-12-19: "missing something, either from talents or gear").
local function hitTotal(modName, ratingName)
  return function()
    local mod = _G[modName]
    if type(mod) ~= "function" then return nil end
    local m = mod()
    if anySecret(m) then return SECRET end
    m = num(m)
    if not m then return nil end
    local idx, bonus = _G[ratingName], _G.GetCombatRatingBonus
    if type(idx) == "number" and type(bonus) == "function" then
      local b = bonus(idx)
      if anySecret(b) then return SECRET end
      m = m + (num(b) or 0)
    end
    return m
  end
end

--- base + positive + negative (UnitAttackPower, UnitRangedAttackPower).
local function apTotal(fn)
  if type(fn) ~= "function" then return nil end
  local base, pos, neg = fn("player")
  if anySecret(base, pos, neg) then return SECRET end
  if not num(base) then return nil end
  return base + (num(pos) or 0) + (num(neg) or 0)
end

--- The effective value of an attribute (UnitStat returns base, effective, plus, minus).
local function attribute(index)
  return function()
    if type(UnitStat) ~= "function" then return nil end
    local _, eff = UnitStat("player", index)
    if anySecret(eff) then return SECRET end
    return num(eff)
  end
end

local SCHOOLS = { 2, 3, 4, 5, 6, 7 }      -- holy, fire, nature, frost, shadow, arcane
--- The best school's value of fn(school): spell damage and spell crit as the character pane's best line.
local function bestSchool(fnName)
  return function()
    local fn = _G[fnName]
    if type(fn) ~= "function" then return nil end
    local best
    for i = 1, #SCHOOLS do
      local v = fn(SCHOOLS[i])
      if anySecret(v) then return SECRET end
      v = num(v)
      if v and (not best or v > best) then best = v end
    end
    return best
  end
end

-- Mana per 5 seconds from buffs (the user, 2026-11-25: "Blessing of Wisdom doesn't seem to affect the mana regen").
-- GetManaRegen leaves flat "mana per 5" buffs out, as it does on Classic, where the stat addons add them by hand.
-- So do we: the player's own helpful auras are looked up by spell id. { mana per 5 of that rank, scale }: the
-- aura's own amount (`points[1]`), where the client gives one, is used instead of the rank's figure, times `scale`
-- (a blessing's amount is per 5 seconds: 1; Mana Spring's is per 2 seconds: 2.5).
-- The ids are Classic's (Blessing of Wisdom and its Greater form, Mana Spring Totem): unverified on Forever; the
-- Diagnostics probe "CS-18 mana per 5 auras" says which of your buffs matched.
local MP5_AURAS = {
  [19742] = { 10, 1 }, [19850] = { 15, 1 }, [19852] = { 20, 1 }, [19853] = { 25, 1 }, [19854] = { 30, 1 },
  [25290] = { 33, 1 }, [25894] = { 30, 1 }, [25918] = { 33, 1 },
  [5677] = { 10, 2.5 }, [10491] = { 15, 2.5 }, [10493] = { 20, 2.5 }, [10494] = { 25, 2.5 },
}
ns.MP5_AURAS = MP5_AURAS

--- Mana per 5 seconds from the buffs on you that give a flat amount; 0 with none; SECRET when the game hides auras.
local function auraMp5()
  local A = C_UnitAuras
  if type(A) ~= "table" or type(A.GetAuraDataByIndex) ~= "function" then return 0 end
  local sum = 0
  for i = 1, 40 do
    local ok, d = pcall(A.GetAuraDataByIndex, "player", i, "HELPFUL")
    if not ok or d == nil then break end
    if HC:IsSecret(d) then return SECRET end
    if type(d) ~= "table" then break end
    local id = d.spellId
    if anySecret(id) then return SECRET end
    local known = MP5_AURAS[id]
    if known then
      local p = type(d.points) == "table" and d.points[1] or nil
      if p ~= nil and anySecret(p) then return SECRET end
      p = num(p)
      sum = sum + ((p and p > 0) and p * known[2] or known[1])
    end
  end
  return sum
end
ns.AuraMp5 = auraMp5

--- Mana regenerated per 5 seconds (per second with `perSecond`): GetManaRegen returns per second, (not casting,
--- casting); flat mana-per-5 buffs are added to both (they tick while you cast too).
local function manaRegen(casting, perSecond)
  return function()
    if type(GetManaRegen) ~= "function" then return nil end
    local base, whileCasting = GetManaRegen()
    if anySecret(base, whileCasting) then return SECRET end
    local v = num(casting and whileCasting or base)
    if not v then return nil end
    local buffs = auraMp5()
    if buffs == SECRET then return SECRET end
    v = v * 5 + buffs
    return perSecond and v / 5 or v
  end
end

--- A regeneration call that returns two rates per second (GetManaRegen: not casting, casting; GetHealthRegen: out
--- of combat, in combat; GetManaRegenFromSpirit likewise): the first or the second, times `mult` (5: per five
--- seconds, as players say it; 1: per second).
local function regen(fnName, second, mult)
  return function()
    local fn = _G[fnName]
    if type(fn) ~= "function" then return nil end
    local a, b = fn()
    if anySecret(a, b) then return SECRET end
    local v = num(second and b or a)
    return v and v * mult or nil
  end
end

---------------------------------------------------------------------------
-- The five-second rule (the user, 2026-11-25; the trigger fixed 2026-11-25 for 0.3.0-beta2). Spending mana on a
-- spell stops spirit regeneration for five seconds from the moment the cast completes (a channel: from its start,
-- when its mana is taken); each spend restarts the five seconds. It is the spend that counts, not the cast: a spell
-- that costs nothing (Fishing, a profession, a wand's Shoot, a mount, eating or drinking, a potion) and a free cast
-- (Clearcasting, Inner Focus) leave regeneration running, and so does a cast that is cancelled or interrupted. Mp5
-- from gear and buffs ignores the rule. (Sources: the 1.4.0 patch note on warcraft.wiki.gg "Mana regeneration", and
-- the FiveSecondRule addon, which starts its timer on UNIT_SPELLCAST_SUCCEEDED only when the player's mana fell.)
--
-- The reading counts those seconds, 0 to 5, toward a target of 5, so as a bar it fills while you wait and is full
-- once regeneration is back. How a spend is told:
--   1. Mana readable (UnitPower not secret): your own cast succeeded AND your mana fell, either one first, within
--      half a second of each other (the two events arrive in either order). This is the proof; the spell's listed
--      cost is not asked, so a clearcast (listed cost, nothing paid) doesn't start it.
--   2. Mana secret (in combat on Forever, possibly): the spell's own power cost (C_Spell.GetSpellPowerCost) must
--      list mana. A clearcast then starts it too: the one known miss, said in the reading's description.
--   3. Neither can tell: the clock does NOT start. Before 0.3.0-beta2 "can't tell" counted as a spend, so a spell
--      with no cost entry at all (Fishing: the client answers nil) started the clock.
-- Unverified on Forever: whether UnitPower("player", 0) turns secret in combat (then path 2 runs in fights).
---------------------------------------------------------------------------

local FSR = 5
local PAIR = 0.5                  -- seconds allowed between a cast and the mana drop that proves it cost mana
local POWER_MANA = 0              -- Enum.PowerType.Mana
local fsrAt                       -- GetTime() of the last mana-spending cast
local fsrTicker
local lastMana                    -- the player's mana when last seen plain (nil: unknown or secret)
local dropAt                      -- GetTime() of the last mana drop not yet matched to a cast
local castAt                      -- GetTime() of the last cast of ours not yet matched to a mana drop

local function clockNow()
  if type(GetTime) ~= "function" then return nil end
  local t = GetTime()
  if HC:IsSecret(t) then return nil end
  return num(t)
end

--- The player's mana now, or nil when the call is missing or the value is secret.
local function manaNow()
  if type(UnitPower) ~= "function" then return nil end
  local ok, m = pcall(UnitPower, "player", POWER_MANA)
  if not ok or HC:IsSecret(m) then return nil end
  return num(m)
end

--- Does this spell list a mana cost? true, false, or nil when the client can't say (nil is NOT a spend).
--- An entry that needs an aura the player hasn't got doesn't count; a cost per second (a channel) or in percent does.
local function costsMana(spellID)
  local f = (type(C_Spell) == "table" and C_Spell.GetSpellPowerCost) or GetSpellPowerCost
  if type(f) ~= "function" or spellID == nil or HC:IsSecret(spellID) then return nil end
  local ok, costs = pcall(f, spellID)
  if not ok or type(costs) ~= "table" then return nil end
  for i = 1, #costs do
    local c = costs[i]
    if type(c) == "table" then
      if anySecret(c.type, c.cost, c.costPerSec, c.costPercent, c.requiredAuraID, c.hasRequiredAura) then return nil end
      local needsAura = (num(c.requiredAuraID) or 0) ~= 0 and c.hasRequiredAura == false
      if c.type == POWER_MANA and not needsAura
        and ((num(c.cost) or 0) > 0 or (num(c.costPerSec) or 0) > 0 or (num(c.costPercent) or 0) > 0) then
        return true
      end
    end
  end
  return false
end
ns.CostsMana = costsMana

--- The five seconds start again at time t. Boards are told to redraw while they run.
local function startFsr(t)
  fsrAt = t
  dropAt, castAt = nil, nil
  if HC.ReadingsChanged then
    HC:ReadingsChanged()
    if fsrTicker then fsrTicker:Cancel() end
    if type(C_Timer) == "table" and C_Timer.NewTicker then
      -- four redraws a second for the five seconds, and one after: then nothing runs until the next spend
      fsrTicker = C_Timer.NewTicker(0.25, function() HC:ReadingsChanged() end, FSR * 4 + 1)
    end
  end
end

--- Your mana changed (UNIT_POWER_FREQUENT: unit, power token) or you entered the world (seeds the last value).
--- A drop right after a cast of ours proves that cast cost mana; a drop with no cast yet waits half a second for one.
local function onPower(event, unit, powerType)
  if event ~= "PLAYER_ENTERING_WORLD" then
    if HC:IsSecret(unit) or unit ~= "player" then return end
    if powerType ~= nil and (HC:IsSecret(powerType) or powerType ~= "MANA") then return end
  end
  local m = manaNow()
  if not m then lastMana = nil return end
  if lastMana and m < lastMana then
    local t = clockNow()
    if t then
      if castAt and t - castAt <= PAIR then startFsr(castAt) else dropAt = t end
    end
  end
  lastMana = m
end
ns.OnPower = onPower

--- A spell of yours went off (UNIT_SPELLCAST_SUCCEEDED: unit, cast id, spell id). It starts the five seconds only
--- if it spent mana: see the block comment above for how that is told.
local function onCast(_, unit, _, spellID)
  if HC:IsSecret(unit) or unit ~= "player" then return end
  local t = clockNow()
  if not t then return end
  local m = manaNow()
  if m then
    if lastMana and m < lastMana then              -- the drop is already in UnitPower, its event not seen yet
      lastMana = m
      startFsr(t)
    elseif dropAt and t - dropAt <= PAIR then      -- the drop's event came first
      lastMana = m
      startFsr(t)
    else                                           -- no drop yet: wait half a second for one
      lastMana = m
      castAt = t
    end
  elseif costsMana(spellID) == true then           -- mana is secret: trust the listed cost
    startFsr(t)
  end
end
ns.OnCast = onCast

--- Seconds since the last spell that cost mana, at most 5 (5: spirit regeneration is running).
local function fsrElapsed()
  local t = clockNow()
  if not (t and fsrAt) then return FSR end
  local d = t - fsrAt
  if d >= FSR then return FSR end
  return d > 0 and d or 0
end

--- Spell crit of the school this class heals with (Holy: priest, paladin; Nature: druid, shaman).
local HEAL_SCHOOL = { PRIEST = 2, PALADIN = 2, DRUID = 4, SHAMAN = 4 }
local function healCrit()
  if type(UnitClass) ~= "function" then return nil end
  local _, token = UnitClass("player")
  if HC:IsSecret(token) then return nil end
  local k = HEAL_SCHOOL[token]
  if not k then return nil end
  return first(GetSpellCritChance, k)
end

---------------------------------------------------------------------------
-- Who uses what (DESIGN §3.10): class rules. UnitClass's second return is the English token.
---------------------------------------------------------------------------

local function classIs(set)
  return function()
    if type(UnitClass) ~= "function" then return true end
    local _, token = UnitClass("player")
    if type(token) ~= "string" or HC:IsSecret(token) then return true end
    return set[token] == true
  end
end

local function set(...)
  local s = {}
  for i = 1, select("#", ...) do s[select(i, ...)] = true end
  return s
end

local MANA = set("MAGE", "PRIEST", "WARLOCK", "DRUID", "SHAMAN", "PALADIN", "HUNTER")
local CASTER = set("MAGE", "PRIEST", "WARLOCK", "DRUID", "SHAMAN", "PALADIN")
local HEALER = set("PRIEST", "DRUID", "SHAMAN", "PALADIN")
local PARRY = set("WARRIOR", "PALADIN", "ROGUE", "HUNTER")
local BLOCK = set("WARRIOR", "PALADIN", "SHAMAN")
local RANGED = set("HUNTER", "WARRIOR", "ROGUE")

-- (the user, 2026-11-25) The magic schools a class has abilities in, the ones worth a tile each, in the order its
-- schools board shows them (GetSpellBonusDamage's numbers: 2 holy, 3 fire, 4 nature, 5 frost, 6 shadow, 7 arcane).
-- Not only casters: a hunter's Arcane Shot, stings and traps, a rogue's poisons. A warrior has none.
-- What the game reports per school is its own sum (CS-16 probes say how far that goes); a hunter's and a rogue's
-- abilities mostly scale with attack power, so their spell damage often reads 0: the tiles show what there is.
local CLASS_SCHOOLS = {
  MAGE = { 3, 5, 7 }, WARLOCK = { 6, 3 }, PRIEST = { 2, 6 }, PALADIN = { 2 }, SHAMAN = { 4, 3, 5 }, DRUID = { 4, 7 },
  HUNTER = { 7, 4, 3, 5 }, ROGUE = { 4 },
}
ns.CLASS_SCHOOLS = CLASS_SCHOOLS

--- Does this class have abilities of a magic school? (The per-school readings apply to it.)
local function usesSchools()
  if type(UnitClass) ~= "function" then return true end
  local _, token = UnitClass("player")
  if type(token) ~= "string" or HC:IsSecret(token) then return true end
  return CLASS_SCHOOLS[token] ~= nil
end

local rangedSlot
--- Ranged rows: a class that uses a ranged weapon and has one equipped.
local function usesRanged()
  if not classIs(RANGED)() then return false end
  if type(GetInventoryItemID) ~= "function" then return true end
  if not rangedSlot and type(GetInventorySlotInfo) == "function" then
    local ok, slot = pcall(GetInventorySlotInfo, "RangedSlot")
    rangedSlot = ok and type(slot) == "number" and slot or 18
  end
  local id = GetInventoryItemID("player", rangedSlot or 18)
  if HC:IsSecret(id) then return true end
  return id ~= nil
end

local function hasCall(name) return function() return type(_G[name]) == "function" end end

---------------------------------------------------------------------------
-- Weapon skill and Defense (CS-8, answered in game 2026-11-19: C_SkillInfo lists every skill line as a table with
-- name, rank, maxRank, modifier, skillID). The equipped weapon's subclass names its skill line; the value is rank
-- plus the gear and talent modifier, and the line's maxRank is the reading's natural target (a bar shows skill-ups).
---------------------------------------------------------------------------

-- weapon subclass (Enum.ItemWeaponSubclass) -> skill line id (classic ids)
local SKILL_OF_SUBCLASS = { [0] = 44, [1] = 172, [2] = 45, [3] = 46, [4] = 54, [5] = 160, [6] = 229, [7] = 43,
  [8] = 55, [10] = 136, [13] = 473, [15] = 173, [16] = 176, [18] = 226, [19] = 228 }
local UNARMED, DEFENSE = 162, 95
local SLOT_MAIN, SLOT_OFF, SLOT_RANGED = 16, 17, 18
local WEAPON_CLASS = 2

local function itemClass(itemID)
  local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if type(f) ~= "function" then return nil end
  local _, _, _, _, _, classID, subclassID = f(itemID)
  return classID, subclassID
end

local skillLine                -- (below: the C_SkillInfo entry for a skill line id)
local FIST_SUBCLASS, FIST_SKILL = 13, 473

--- The skill line id of the weapon in a slot: nil when the slot holds no weapon (an off-hand shield, nothing in the
--- ranged slot); bare hands for an empty main hand.
local function weaponSkillID(slot)
  if type(GetInventoryItemID) ~= "function" then return nil end
  local id = GetInventoryItemID("player", slot)
  if id == nil then return slot == SLOT_MAIN and UNARMED or nil end
  if HC:IsSecret(id) then return nil end
  local classID, sub = itemClass(id)
  if classID ~= WEAPON_CLASS or HC:IsSecret(sub) then return nil end
  -- (CS-12, the user's sighting 2026-11-23) on Forever a fist weapon trains Unarmed: there is no Fist Weapons
  -- line. A client that has the line keeps it.
  if sub == FIST_SUBCLASS and not skillLine(FIST_SKILL) then return UNARMED end
  return SKILL_OF_SUBCLASS[sub]
end

--- The C_SkillInfo entry for a skill line id (by id where the client offers it, else by walking the visible lines;
--- a line under a header the player collapsed isn't listed). nil when the character doesn't have it.
function skillLine(skillID)
  local S = C_SkillInfo
  if type(S) ~= "table" or not skillID then return nil end
  if type(S.GetSkillLineInfoByID) == "function" then
    local ok, d = pcall(S.GetSkillLineInfoByID, skillID)
    if ok and type(d) == "table" and d.name ~= nil then return d end
  end
  if type(S.GetNumSkillLines) ~= "function" or type(S.GetSkillLineInfo) ~= "function" then return nil end
  local n = S.GetNumSkillLines()
  if HC:IsSecret(n) or type(n) ~= "number" then return nil end
  for i = 1, n do
    local d = S.GetSkillLineInfo(i)
    if type(d) == "table" and not HC:IsSecret(d.skillID) and d.skillID == skillID then return d end
  end
  return nil
end

--- Rank plus modifier of a skill line, SECRET, or nil.
local function skillValue(skillID)
  local d = skillLine(skillID)
  if not d then return nil end
  if anySecret(d.rank, d.modifier) then return SECRET end
  local rank = num(d.rank)
  if not rank then return nil end
  return rank + (num(d.modifier) or 0)
end

--- The cap of a skill line (its maxRank), the reading's natural target; nil when unknown.
local function skillCap(skillID)
  local d = skillLine(skillID)
  if not d or HC:IsSecret(d.maxRank) then return nil end
  local m = num(d.maxRank)
  return m and m > 0 and m or nil
end

-- (the character sheet, at the end of this file: the weapon in a slot names its skill line; a line's entry, value and cap by id)
ns.WeaponSkillID, ns.SkillLine, ns.SkillValue, ns.SkillCap = weaponSkillID, skillLine, skillValue, skillCap

local function slotSkill(slot) return function() return skillValue(weaponSkillID(slot)) end end
local function slotCap(slot) return function() return skillCap(weaponSkillID(slot)) end end
local function holdsWeapon(slot) return function() return weaponSkillID(slot) ~= nil end end

--- Your armor with gear and buffs, SECRET, or nil.
local function armorNow()
  if type(UnitArmor) ~= "function" then return nil end
  local _, eff = UnitArmor("player")
  if anySecret(eff) then return SECRET end
  return num(eff)
end

---------------------------------------------------------------------------
-- Against an opponent (CS-15; the user, 2026-11-23, 2026-11-29 and 2026-11-30: "Probe, then build"). What your
-- armor, Defense and spell hit mean against an opponent's level. The opponent is the tile's pick (3 levels below to
-- 2 above, a boss, a player of your level) or, with none picked, your current target. The formulas are the ones
-- Forever's own client codes (Blizzard_UIPanels_Game/Camelot/PaperDollFrameStats.lua: enemy miss, crit and
-- crushing by level; the hit tooltip's spell miss table), with a boss as +3 as its skull says; armor reduction is
-- the game's call (C_PaperDollInfo.GetArmorEffectiveness). They are the client's estimates, not checked against the
-- server (CS-7): the descriptions say so. Against a player: no crushing blows, and an NPC's 5 % base crit isn't a
-- player's, so those read n/a; spell miss uses Classic's player table (+7 % a level past +2, not +11 %).
-- In combat your own stats are the last plain ones ("in combat"); the target's level and flags are documented
-- plain (Diagnostics' "CS-15 target calls" checks that in the first fight of each login).
---------------------------------------------------------------------------

local OPP_MEMBERS = { "m3", "m2", "m1", "same", "p1", "p2", "boss", "player" }
local OPP_LEVEL = { m3 = -3, m2 = -2, m1 = -1, same = 0, p1 = 1, p2 = 2, boss = 3, player = 0 }
local OPP_LABEL = { m3 = "-3 levels", m2 = "-2 levels", m1 = "-1 level", same = "same level", p1 = "+1 level",
  p2 = "+2 levels", boss = "boss", player = "player, same level" }
ns.OPP_MEMBERS, ns.OPP_LEVEL, ns.OPP_LABEL = OPP_MEMBERS, OPP_LEVEL, OPP_LABEL

--- f(...) when it answers plainly; SECRET when the answer is secret; nil when the call is missing or fails.
local function plainCall(f, ...)
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f, ...)
  if not ok then return nil end
  if HC:IsSecret(v) then return SECRET end
  return v
end

--- Can you attack this unit now? (A duel opponent only once the countdown ends.)
local function hostile(unit)
  if plainCall(UnitExists, unit) ~= true then return false end
  return plainCall(UnitCanAttack, "player", unit) == true
end

-- The last target read plainly, per kind of reading (1: your attacks, 2: its attacks on you), for while its calls
-- answer secretly; plain numbers and words, never a unit or GUID.
local lastKind, lastDiff = {}, {}

--- The opponent of a reading: kind ("npc" or "player") and level difference from you, plus why it is a stand-in
--- ("no target": same level, greyed). nil kind: too high to tell (a skull that isn't a boss). `incoming`: readings of
--- its attacks on you, which fall back to your target's target (a healer on the tank reads what the tank fights).
local function opponent(arg, incoming, mine)
  if arg ~= nil then
    local d = OPP_LEVEL[arg]
    if d == nil then return "npc", 0, "no target" end
    return arg == "player" and "player" or "npc", d
  end
  local slot = incoming and 2 or 1
  local unit = hostile("target") and "target" or nil
  if not unit and incoming and hostile("targettarget") then unit = "targettarget" end
  if not unit then return "npc", 0, "no target" end
  local lvl, isPlayer = plainCall(UnitLevel, unit), plainCall(UnitIsPlayer, unit)
  if lvl == SECRET or isPlayer == SECRET or type(lvl) ~= "number" or mine == nil then
    if lastKind[slot] then return lastKind[slot], lastDiff[slot] end
    return "npc", 0, "no target"
  end
  local kind = isPlayer == true and "player" or "npc"
  local d
  if lvl <= 0 then                                   -- "??": a boss counts as +3; anything else is out of reach
    if kind ~= "npc" then return nil end
    if plainCall(UnitClassification, unit) ~= "worldboss" and plainCall(UnitIsBossMob, unit) ~= true then return nil end
    d = 3
  else
    d = lvl - mine
  end
  lastKind[slot], lastDiff[slot] = kind, d
  return kind, d
end
ns.Opponent = opponent

local function clampPct(x)
  if x < 0 then return 0 elseif x > 100 then return 100 end
  return x
end

-- The formulas: f(kind, your level L, level difference d, your stat) -> a number, or nil for "n/a" against it.
-- An NPC's weapon skill and defence are 5 x its level; a player's are assumed to be the same.
local F = {}
ns.OPP_F = F

--- Physical damage your armor stops from an attacker of level L + d, in %.
function F.armor(_, L, d, armor)
  local lvl = math.max(1, L + d)
  local P = C_PaperDollInfo
  if type(P) == "table" then
    local e = plainCall(P.GetArmorEffectiveness, armor, lvl)
    if type(e) == "number" then return clampPct(e * 100) end
  end
  -- the call missing: Classic's formula, armor / (armor + 400 + 85 x attacker level), at most 75 %
  if armor <= 0 then return 0 end
  return math.min(75, armor / (armor + 400 + 85 * lvl) * 100)
end

--- Its chance to miss you (Blizzard's GetEnemyChanceToMiss).
function F.enemyMiss(_, L, d, def) return clampPct(5 - 0.04 * (5 * (L + d) - def)) end

--- Its chance to crit you (GetEnemyCritChance); a player crits from its own stats: n/a.
function F.enemyCrit(kind, L, d, def)
  if kind == "player" then return nil end
  return clampPct(5 + 0.04 * (5 * (L + d) - def))
end

--- Its chance of a crushing blow on you (GetEnemyCrushingBlowChance: Defense past your cap doesn't help); players
--- don't crush.
function F.crushing(kind, L, d, def)
  if kind == "player" then return nil end
  local diff = 5 * (L + d) - math.min(def, 5 * L)
  if diff < 15 then return 0 end
  return clampPct(diff * 2 - 15)
end

--- Defense you still need before it can't crit you (0: immune); n/a against a player.
function F.critImmune(kind, L, d, def)
  if kind == "player" then return nil end
  local need = 5 * (L + d) + 125 - def
  if need <= 0 then return 0 end
  return math.ceil(need)
end

--- A spell's chance to miss before spell hit: 4 / 5 / 6 % up to +2, then +11 % a level against an NPC (17 % against
--- a boss) or +7 % against a player; never under 1 %.
function F.spellBase(kind, d)
  if d <= 2 then return math.max(1, 4 + d) end
  if kind == "player" then return 13 + 7 * (d - 3) end
  return 17 + 11 * (d - 3)
end

--- Your spells' chance to miss it, spell hit included (at least 1 %, at most 99 %).
function F.spellMiss(kind, _, d, hit) return math.min(99, math.max(1, F.spellBase(kind, d) - hit)) end

--- Spell hit you still need for the 1 % floor (0: capped).
function F.spellHitToCap(kind, _, d, hit) return math.max(0, F.spellBase(kind, d) - 1 - hit) end

-- Your stat each formula takes, read as the other readings read it
local MINE = {
  armor = armorNow,
  def = function() return skillValue(DEFENSE) end,
  spellhit = hitTotal("GetSpellHitModifier", "CR_HIT_SPELL"),
}
ns.OPP_MINE = MINE

-- natural targets, by stat (see TARGET in the registration below)
local TARGET = {
  mainskill = slotCap(SLOT_MAIN), offskill = slotCap(SLOT_OFF), rangedskill = slotCap(SLOT_RANGED),
  defense = function() return skillCap(DEFENSE) end,
}

---------------------------------------------------------------------------
-- Trackers: one per catalog section. Live readings only (counters = {}): one that is on costs nothing but the
-- calls its tiles make while drawn. On by default, like every tracker (the user, 2026-12-17: the sheet reads
-- without a switch to find first; a section a player switched off stays off and reads "off").
---------------------------------------------------------------------------

ns.TRACKERS = {
  { id = "hcstats:attributes", title = "Attributes",
    description = "Strength, agility, stamina, intellect, spirit, health and mana, health regeneration, as the game reports them now." },
  { id = "hcstats:melee", title = "Melee", description = "Attack power, crit, hit and haste, weapon damage, speed and skill." },
  { id = "hcstats:ranged", title = "Ranged",
    description = "Ranged attack power and crit, ranged damage, speed and weapon skill, with a ranged weapon equipped." },
  { id = "hcstats:spell", title = "Spell",
    description = "Spell damage and crit (by school too), healing and healing crit, spell hit, haste and penetration, mana regeneration and the five-second rule." },
  -- (the id keeps the old spelling; the player sees the game's)
  { id = "hcstats:defence", title = "Defense", description = "Armor, dodge, parry and block, Defense skill." },
  -- (CS-14, 2026-11-24) one reading, the school picked on the tile
  { id = "hcstats:resist", title = "Resistances", description = "Fire, frost, nature, shadow and arcane resistance, buffs included." },
  { id = "hcstats:gear", title = "Gear", description = "Your gear score, the sum and the average of your item levels, and your lowest durability." },
  -- (2026-12-17, the character sheet) one reading, the profession picked on the tile
  { id = "hcstats:professions", title = "Professions",
    description = "The skill of a profession you pick, toward its cap: a trade, cooking, first aid, fishing or riding." },
  -- (CS-15, 2026-11-30) your stats against an opponent's level: your target, or one picked on the tile
  { id = "hcstats:target", title = "Against a target",
    description = "Your armor, Defense and spell hit against an opponent's level: your target, or a level, a boss or a player picked on the tile. Estimates from the game's own formulas." },
}
for _, t in ipairs(ns.TRACKERS) do
  HC:RegisterTracker(t.id, { title = t.title, category = "Character", counters = {}, default = "on",
    description = t.description .. " Live only: in combat a value is the last one read before the fight." })
end

---------------------------------------------------------------------------
-- More readers (2026-11-24, the user: "add any missing stats"): weapon damage and speed, spell power by school,
-- spell penetration, resistances (CS-14), gear. Every call answered Diagnostics' CS-1 probes on Forever (numbers out
-- of combat, 2026-11-24); each still returns nil when a call is missing.
---------------------------------------------------------------------------

--- A weapon's damage per second: the average of its damage range (buffs and attack power included, as the game
--- reports it) over its speed. off: the off hand.
local function weaponDps(off)
  return function()
    if type(UnitDamage) ~= "function" or type(UnitAttackSpeed) ~= "function" then return nil end
    local lo, hi, olo, ohi = UnitDamage("player")
    local ms, os = UnitAttackSpeed("player")
    if anySecret(lo, hi, olo, ohi, ms, os) then return SECRET end
    local a, b, s
    if off then a, b, s = num(olo), num(ohi), num(os) else a, b, s = num(lo), num(hi), num(ms) end
    if not (a and b and s) or s <= 0 then return nil end
    return (a + b) / 2 / s
  end
end

--- Seconds between swings (haste included).
local function weaponSpeed(off)
  return function()
    if type(UnitAttackSpeed) ~= "function" then return nil end
    local ms, os = UnitAttackSpeed("player")
    local v = off and os or ms
    if anySecret(v) then return SECRET end
    v = num(v)
    return v and v > 0 and v or nil
  end
end

--- The ranged weapon's damage per second ("dps") or its speed ("speed").
local function ranged(what)
  return function()
    if type(UnitRangedDamage) ~= "function" then return nil end
    local s, lo, hi = UnitRangedDamage("player")
    if anySecret(s, lo, hi) then return SECRET end
    s, lo, hi = num(s), num(lo), num(hi)
    if not s or s <= 0 then return nil end
    if what == "speed" then return s end
    if not (lo and hi) then return nil end
    return (lo + hi) / 2 / s
  end
end

-- Spell schools as GetSpellBonusDamage and GetSpellCritChance number them; resistances as UnitResistance does.
local SPELL_SCHOOLS = { 2, 3, 4, 5, 6, 7 }
local SPELL_SCHOOL = { [2] = "Holy", [3] = "Fire", [4] = "Nature", [5] = "Frost", [6] = "Shadow", [7] = "Arcane" }
local RESISTS = { 2, 3, 4, 5, 6 }
local RESIST = { [2] = "Fire", [3] = "Nature", [4] = "Frost", [5] = "Shadow", [6] = "Arcane" }
ns.SPELL_SCHOOL, ns.RESIST = SPELL_SCHOOL, RESIST

--- One school's value of fn(school), or the best school's when none is picked (as the character pane's line).
local function bySchool(fnName)
  local best = bestSchool(fnName)
  return function(arg)
    if arg == nil then return best() end
    return first(_G[fnName], arg)
  end
end

local function resistance(arg)
  if type(UnitResistance) ~= "function" or type(arg) ~= "number" then return nil end
  local _, total = UnitResistance("player", arg)
  if anySecret(total) then return SECRET end
  return num(total)
end

--- The lowest durability of what you wear, in %: the item that breaks first. nil with nothing that has durability.
local function lowestDurability()
  if type(GetInventoryItemDurability) ~= "function" then return nil end
  local low
  for slot = 1, 18 do
    local cur, max = GetInventoryItemDurability(slot)
    if anySecret(cur, max) then return SECRET end
    cur, max = num(cur), num(max)
    if cur and max and max > 0 then
      local p = cur / max * 100
      if not low or p < low then low = p end
    end
  end
  return low
end

--- The average item level of what you wear (the game's second return), else of your best items.
local function itemLevel()
  if type(GetAverageItemLevel) ~= "function" then return nil end
  local all, equipped = GetAverageItemLevel()
  if anySecret(all, equipped) then return SECRET end
  local v = num(equipped) or num(all)
  return v and v > 0 and v or nil
end

---------------------------------------------------------------------------
-- (CS-28, 0.7.4-beta2) The item level sum and the gear score of what is worn. The user, 2027-01-01: "we already have
-- avg item level; i could use the sum also especially in the character sheet ... research how other addons calculate
-- gear score ... tabards don't make sense for the calculation; also i am not sure how to count/average item level and
-- gear score when an equipment slot is empty."
-- The rules, the same for both numbers:
-- - 17 slots count: everything worn but the shirt, the tabard and the ammunition.
-- - An empty slot adds nothing, and nothing is divided by the slots filled: a missing item always lowers the number.
-- - A two-handed weapon with nothing in the off hand fills both hands: its item level is added twice, and the gear
--   score weighs it 2.
-- The gear score is the one players quote: GearScoreLite's formula (Mirrikat45), with the constants TacoTip (kebabstorm)
-- gave it for Classic item levels. Written here from the published formula, not from their code:
--   an item = floor((item level - A) / B * the slot's weight * 1.8618 * the quality's factor), never under 0
-- A and B by quality and item level (gsConstants); a white or grey item scores 0; a legendary is an epic times 1.3. A
-- hunter's melee weapons count 0.3164 and the ranged one 5.3224. With both hands filled and a two-hander in one (no
-- such thing on this ruleset; other clients have it) each weapon counts half. Enchants and stats are not scored.
-- An item's level: the one its tooltip shows (GetDetailedItemLevelInfo), else the one GetItemInfo gives.
---------------------------------------------------------------------------

local GEAR_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
local GEAR_SLOT_LABEL = { [1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet",
  [9] = "Wrist", [10] = "Hands", [11] = "Finger 1", [12] = "Finger 2", [13] = "Trinket 1", [14] = "Trinket 2", [15] = "Back",
  [16] = "Main hand", [17] = "Off hand", [18] = "Ranged" }
local MAIN_HAND, OFF_HAND, RANGED_SLOT = 16, 17, 18
local TWO_HAND = "INVTYPE_2HWEAPON"
local GS_SCALE, GS_LEGENDARY, GS_HUNTER_MELEE, GS_HUNTER_RANGED, GS_SHARED = 1.8618, 1.3, 0.3164, 5.3224, 0.5
local GS_WEIGHT = {
  INVTYPE_2HWEAPON = 2,
  INVTYPE_HEAD = 1, INVTYPE_CHEST = 1, INVTYPE_ROBE = 1, INVTYPE_LEGS = 1, INVTYPE_WEAPON = 1, INVTYPE_WEAPONMAINHAND = 1,
  INVTYPE_WEAPONOFFHAND = 1, INVTYPE_SHIELD = 1, INVTYPE_HOLDABLE = 1,
  INVTYPE_SHOULDER = 0.75, INVTYPE_WAIST = 0.75, INVTYPE_FEET = 0.75, INVTYPE_HAND = 0.75,
  INVTYPE_NECK = 0.5625, INVTYPE_CLOAK = 0.5625, INVTYPE_WRIST = 0.5625, INVTYPE_FINGER = 0.5625, INVTYPE_TRINKET = 0.5625,
  INVTYPE_RANGED = 0.3164, INVTYPE_RANGEDRIGHT = 0.3164, INVTYPE_THROWN = 0.3164, INVTYPE_RELIC = 0.3164,
}

-- A and B of the formula. Classic item levels use the first line of each quality; the others are for the higher item
-- levels of later clients.
local function gsConstants(quality, level)
  if quality >= 4 then                               -- epic (a legendary is scored as one)
    if level < 100 then return 0.25, 1.6275 end
    if level < 168 then return 26, 1.2 end
    return 91.45, 0.65
  elseif quality == 3 then                           -- rare
    if level < 148 then return 0.75, 1.8 end
    return 81.375, 0.8125
  elseif quality == 2 then                           -- uncommon
    if level < 138 then return 8, 2 end
    return 73, 1
  end
  return nil                                         -- common and poor: nothing
end

local Gear = {}
ns.Gear = Gear

--- One item's gear score, before a hunter's weights or a shared pair of hands: from its item level, its quality (0
--- poor to 5 legendary, 7 heirloom) and its equip location ("INVTYPE_HEAD"). 0 for what the formula doesn't score.
function Gear.ItemScore(level, quality, loc)
  local weight = GS_WEIGHT[loc]
  if not weight or type(level) ~= "number" or type(quality) ~= "number" then return 0 end
  local factor = 1
  if quality == 5 then quality, factor = 4, GS_LEGENDARY
  elseif quality == 7 then quality, level = 3, 187.05 end            -- (an heirloom: as the formula's authors took it)
  local a, b = gsConstants(quality, level)
  if not a then return 0 end
  local score = math.floor((level - a) / b * weight * GS_SCALE * factor)
  return score > 0 and score or 0
end

local function twoHandAlone(gear)
  local main = gear[MAIN_HAND]
  return main ~= nil and main.loc == TWO_HAND and gear[OFF_HAND] == nil
end

--- The item level sum. gear: [slot] = { level =, quality =, loc = } for each of the 17 slots that holds an item.
function Gear.Sum(gear)
  local sum = 0
  for _, slot in ipairs(GEAR_SLOTS) do
    local it = gear[slot]
    if it then sum = sum + it.level end
  end
  if twoHandAlone(gear) then sum = sum + gear[MAIN_HAND].level end
  return sum
end

--- Each slot's share of the gear score ([slot] = points, a fraction where a hunter's weights or two weapons come in), and
--- the score itself, rounded down once at the end as the formula does. class: the game's token ("HUNTER").
function Gear.Shares(gear, class)
  local main, off = gear[MAIN_HAND], gear[OFF_HAND]
  local shared = main and off and (main.loc == TWO_HAND or off.loc == TWO_HAND)
  local hunter = class == "HUNTER"
  local shares, total = {}, 0
  for _, slot in ipairs(GEAR_SLOTS) do
    local it = gear[slot]
    if it then
      local points = Gear.ItemScore(it.level, it.quality, it.loc)
      if slot == MAIN_HAND or slot == OFF_HAND then
        if shared then points = points * GS_SHARED end
        if hunter then points = points * GS_HUNTER_MELEE end
      elseif slot == RANGED_SLOT and hunter then
        points = points * GS_HUNTER_RANGED
      end
      shares[slot] = points
      total = total + points
    end
  end
  return shares, math.floor(total)
end

function Gear.Score(gear, class)
  local _, total = Gear.Shares(gear, class)
  return total
end

local function itemInfoCall()
  local C = rawget(_G, "C_Item")
  local fn = type(C) == "table" and C.GetItemInfo or rawget(_G, "GetItemInfo")
  return type(fn) == "function" and fn or nil
end

local function canReadGear()
  return type(rawget(_G, "GetInventoryItemLink")) == "function" and itemInfoCall() ~= nil
end

-- the item level an item's tooltip shows, nil where the client can't say, SECRET while it hides it
local function shownLevel(link)
  local C = rawget(_G, "C_Item")
  local fn = type(C) == "table" and C.GetDetailedItemLevelInfo or rawget(_G, "GetDetailedItemLevelInfo")
  if type(fn) ~= "function" then return nil end
  local level = fn(link)
  if anySecret(level) then return SECRET end
  level = num(level)
  return level and level > 0 and level or nil
end

--- What is worn in the slots that count: [slot] = { level, quality, loc }. SECRET while the game hides it; nil when it
--- can't say, or an item's data has not loaded yet (no number is better than a low one).
local function wornGear()
  local linkOf, infoOf = rawget(_G, "GetInventoryItemLink"), itemInfoCall()
  if type(linkOf) ~= "function" or not infoOf then return nil end
  local gear = {}
  for _, slot in ipairs(GEAR_SLOTS) do
    local link = linkOf("player", slot)
    if anySecret(link) then return SECRET end
    if type(link) == "string" then
      local _, _, quality, base, _, _, _, _, loc = infoOf(link)
      if anySecret(quality, base, loc) then return SECRET end
      local level = shownLevel(link)
      if level == SECRET then return SECRET end
      level = level or num(base)
      if type(quality) ~= "number" or type(loc) ~= "string" or not level then return nil end
      gear[slot] = { level = level, quality = quality, loc = loc }
    end
  end
  return gear
end

local function gearClass()
  if type(UnitClass) ~= "function" then return nil end
  local _, token = UnitClass("player")
  if HC:IsSecret(token) then return nil end
  return token
end

local lastGear                     -- what was worn at the last read the game allowed: the amounts shown in combat

local function itemLevelSum()
  local gear = wornGear()
  if gear == SECRET or gear == nil then return gear end
  lastGear = gear
  return Gear.Sum(gear)
end

local function gearScore()
  local gear = wornGear()
  if gear == SECRET or gear == nil then return gear end
  lastGear = gear
  return Gear.Score(gear, gearClass())
end

-- (Alt+click) the amounts behind either number, slot by slot; an empty slot says so
local function gearParts(scored)
  return function()
    local gear = wornGear()
    if gear == SECRET or gear == nil then gear = lastGear end
    if not gear then return nil end
    local shares = scored and Gear.Shares(gear, gearClass()) or nil
    local both = twoHandAlone(gear)
    local rows = {}
    for _, slot in ipairs(GEAR_SLOTS) do
      local it, label = gear[slot], GEAR_SLOT_LABEL[slot]
      if it then
        rows[#rows + 1] = { label = label, value = shares and shares[slot] or it.level }
      elseif slot == OFF_HAND and both then
        -- (the gear score has it in the main hand's weight of 2)
        if not scored then rows[#rows + 1] = { label = "Off hand (the two-hander again)", value = gear[MAIN_HAND].level } end
      else
        rows[#rows + 1] = { label = label, text = "empty" }
      end
    end
    return rows
  end
end

-- (CS-13) the weapon skills and Defense: what "Weapon skill: pick a skill" offers
local WEAPON_SKILLS = { [UNARMED] = true, [DEFENSE] = true, [FIST_SKILL] = true }
for _, sk in pairs(SKILL_OF_SUBCLASS) do WEAPON_SKILLS[sk] = true end
ns.WEAPON_SKILLS = WEAPON_SKILLS

---------------------------------------------------------------------------
-- What kind of skill a line is (2026-12-17, the character sheet): "weapon", "class", "armor", "profession",
-- "secondary", "language" or "other". Three ways, the first that answers: the line's category as the game numbers
-- it (C_SkillInfo's skillLineCategoryID, Classic's table), the line's id against Classic's ids, the English name
-- of the header it sits under in the skill panel. Unverified on Forever beyond weapon skills and Defense: a line
-- none of the three knows is "other", and the sheet lists it under Other skills (nothing is dropped).
---------------------------------------------------------------------------

local KIND_OF_CATEGORY = { [6] = "weapon", [7] = "class", [8] = "armor", [9] = "secondary", [10] = "language",
  [11] = "profession" }
local KIND_OF_HEADER = { ["Weapon Skills"] = "weapon", ["Class Skills"] = "class", ["Armor Proficiencies"] = "armor",
  ["Secondary Skills"] = "secondary", ["Languages"] = "language", ["Professions"] = "profession" }
local KIND_OF_ID = {}
for sk in pairs(WEAPON_SKILLS) do KIND_OF_ID[sk] = "weapon" end
-- alchemy, blacksmithing, enchanting, engineering, herbalism, leatherworking, mining, skinning, tailoring (and the
-- two later trades, should a client have them)
for _, sk in ipairs({ 171, 164, 333, 202, 182, 165, 186, 393, 197, 755, 773 }) do KIND_OF_ID[sk] = "profession" end
for _, sk in ipairs({ 185, 129, 356, 762 }) do KIND_OF_ID[sk] = "secondary" end       -- cooking, first aid, fishing, riding
for _, sk in ipairs({ 415, 414, 413, 293, 433 }) do KIND_OF_ID[sk] = "armor" end      -- cloth, leather, mail, plate, shield
for _, sk in ipairs({ 98, 109, 111, 113, 115, 137, 138, 139, 140, 141, 313, 315, 673 }) do KIND_OF_ID[sk] = "language" end

--- The kind of a skill line: `d` its C_SkillInfo entry (or nil), `header` the name of the header it is listed under.
local function skillKind(id, d, header)
  local cat = type(d) == "table" and d.skillLineCategoryID or nil
  if cat ~= nil and not HC:IsSecret(cat) and KIND_OF_CATEGORY[cat] then return KIND_OF_CATEGORY[cat] end
  if id ~= nil and KIND_OF_ID[id] then return KIND_OF_ID[id] end
  if type(header) == "string" and KIND_OF_HEADER[header] then return KIND_OF_HEADER[header] end
  return "other"
end
ns.SkillKind = skillKind

--- A line of the tile's skill picker ({ id, name, group }): a profession or a secondary skill?
local function isProfession(line)
  if type(line) ~= "table" or line.id == nil then return false end
  local kind = skillKind(line.id, skillLine(line.id), line.group)
  return kind == "profession" or kind == "secondary"
end
ns.IsProfession = isProfession

---------------------------------------------------------------------------
-- Readings (DESIGN §3, phase 1). { id, title, tracker, read, formatter, applies, description, opts }
-- opts (2026-11-24): param, target, pickTitle, rows (the window's rows: { { arg, title } }; none: one row), noRow;
-- (CS-28) parts: the amounts behind the number, for Alt+click.
---------------------------------------------------------------------------

local A, M, R, S, D = "hcstats:attributes", "hcstats:melee", "hcstats:ranged", "hcstats:spell", "hcstats:defence"
local RS, G, T, PR = "hcstats:resist", "hcstats:gear", "hcstats:target", "hcstats:professions"

local function schoolParam(any)
  return { dim = "school", type = "enum", members = SPELL_SCHOOLS, label = function(k) return SPELL_SCHOOL[k] end,
    optional = true, anyLabel = "Best school", anyTitle = any }
end
local resistRows = {}
for _, k in ipairs(RESISTS) do resistRows[#resistRows + 1] = { arg = k, title = RESIST[k] .. " resistance" } end

-- (Hard Counters 0.5) Experimental: off until the player turns them on in the Explorer, each with its recorded doubt
-- (s[8].experimental, passed to RegisterReading)
-- (Spell damage and Spell crit stay on: the number itself is the character sheet's. The doubt is the school pick,
-- which read the same for every school in one test: their description says so. Marking them would have taken the
-- headline tile off every caster's class board.)
local X_MANA = "Mana regeneration from buffs and gear is not confirmed: Blessing of Wisdom and mana-per-5 gear may be missed."
local X_FSR = "The five-second rule is timed from your mana dropping, which the game hides in combat."

ns.STATS = {
  { "str", "Strength", A, attribute(1), "number", nil, "Strength with gear and buffs." },
  { "agi", "Agility", A, attribute(2), "number", nil, "Agility with gear and buffs." },
  { "sta", "Stamina", A, attribute(3), "number", nil, "Stamina with gear and buffs." },
  { "int", "Intellect", A, attribute(4), "number", classIs(MANA), "Intellect with gear and buffs." },
  { "spi", "Spirit", A, attribute(5), "number", nil, "Spirit with gear and buffs." },
  { "health", "Max health", A, function() return first(UnitHealthMax, "player") end, "number", nil, "Maximum health." },
  { "power", "Max mana", A, function() return first(UnitPowerMax, "player", 0) end, "number", classIs(MANA),
    "Maximum mana." },
  -- (2026-11-25) health regeneration: GetHealthRegen gives health per second, out of combat and in combat
  { "hp5", "Health regen (out of combat)", A, regen("GetHealthRegen", false, 5), "decimal", hasCall("GetHealthRegen"),
    "Health per 5 seconds while out of combat, from spirit, talents and gear." },
  { "hp5combat", "Health regen (in combat)", A, regen("GetHealthRegen", true, 5), "decimal", hasCall("GetHealthRegen"),
    "Health per 5 seconds while in combat." },
  { "hps", "Health per second (out of combat)", A, regen("GetHealthRegen", false, 1), "decimal", hasCall("GetHealthRegen"),
    "Health regenerated each second while out of combat: Health regen (out of combat) divided by 5.", { noRow = true } },
  { "ap", "Attack power", M, function() return apTotal(UnitAttackPower) end, "number", nil,
    "Melee attack power with buffs." },
  -- (2026-11-24) "Melee crit": there are ranged and spell crit too
  { "crit", "Melee crit", M, function() return first(GetCritChance) end, "percent", nil, "Melee crit chance." },
  { "hit", "Melee hit", M, hitTotal("GetHitModifier", "CR_HIT_MELEE"), "percent", hasCall("GetHitModifier"),
    "Melee hit bonus from gear, rating and talents, added as the game's character panel adds it (ranged and spell hit are their own)." },
  { "haste", "Melee haste", M, function() return first(GetMeleeHaste) end, "percent", hasCall("GetMeleeHaste"),
    "Attack speed bonus from gear and buffs, in %. Weapon speeds below already include it.", { noRow = true } },
  { "mhdps", "Main-hand DPS", M, weaponDps(false), "decimal", nil,
    "Your main-hand weapon's damage per second, attack power and buffs included." },
  { "mhspeed", "Main-hand speed", M, weaponSpeed(false), "seconds", nil, "Seconds between main-hand swings." },
  { "ohdps", "Off-hand DPS", M, weaponDps(true), "decimal", holdsWeapon(SLOT_OFF),
    "Your off-hand weapon's damage per second, attack power and buffs included." },
  { "ohspeed", "Off-hand speed", M, weaponSpeed(true), "seconds", holdsWeapon(SLOT_OFF), "Seconds between off-hand swings." },
  { "mainskill", "Main-hand skill", M, slotSkill(SLOT_MAIN), "number", nil,
    "Weapon skill of your main-hand weapon (bare hands and fist weapons: Unarmed), gear and talent bonus included. Its cap is the target." },
  { "offskill", "Off-hand skill", M, slotSkill(SLOT_OFF), "number", holdsWeapon(SLOT_OFF),
    "Weapon skill of your off-hand weapon, gear and talent bonus included. Its cap is the target." },
  { "skill", "Weapon skill", M, function(arg) return skillValue(arg) end, "number", nil,
    "Any weapon skill you have, or Defense, whatever you hold: watch one you are training. Its cap is the target.",
    { param = { dim = "skill", type = "skill", filter = function(line) return WEAPON_SKILLS[line.id] == true end },
      pickTitle = "Weapon skill: pick a skill", target = function(arg) return skillCap(arg) end, noRow = true } },
  { "rap", "Ranged attack power", R, function() return apTotal(UnitRangedAttackPower) end, "number", usesRanged,
    "Ranged attack power with buffs." },
  { "rcrit", "Ranged crit", R, function() return first(GetRangedCritChance) end, "percent", usesRanged,
    "Ranged crit chance." },
  { "rhit", "Ranged hit", R, hitTotal("GetRangedHitModifier", "CR_HIT_RANGED"), "percent",
    function() return usesRanged() and hasCall("GetRangedHitModifier")() end,
    "Ranged hit bonus from gear, rating, scopes and talents, added as the game's character panel adds it." },
  { "rdps", "Ranged DPS", R, ranged("dps"), "decimal", holdsWeapon(SLOT_RANGED),
    "Your ranged weapon's damage per second, ranged attack power and buffs included." },
  { "rspeed", "Ranged speed", R, ranged("speed"), "seconds", holdsWeapon(SLOT_RANGED), "Seconds between ranged shots." },
  { "rangedskill", "Ranged skill", R, slotSkill(SLOT_RANGED), "number", holdsWeapon(SLOT_RANGED),
    "Weapon skill of your ranged weapon (bow, gun, crossbow, thrown, wand). Its cap is the target." },
  { "spelldmg", "Spell damage", S, bySchool("GetSpellBonusDamage"), "number", usesSchools,
    "Bonus spell damage: of your best school, or one school picked on the tile (on this game client the schools may all read the same).",
    { param = schoolParam("Spell damage (best school)") } },
  { "healing", "Bonus healing", S, function() return first(GetSpellBonusHealing) end, "number", classIs(HEALER),
    "Bonus healing from gear." },
  { "healcrit", "Healing crit", S, healCrit, "percent", classIs(HEALER),
    "Crit chance of your healing spells: the spell crit of the school your class heals with (Holy or Nature).",
    { noRow = true } },
  { "spellcrit", "Spell crit", S, bySchool("GetSpellCritChance"), "percent", usesSchools,
    "Spell crit chance: of your best school, or one school picked on the tile (on this game client the schools may all read the same).",
    { param = schoolParam("Spell crit (best school)") } },
  { "spellhit", "Spell hit", S, hitTotal("GetSpellHitModifier", "CR_HIT_SPELL"), "percent", classIs(CASTER),
    "Spell hit bonus from gear, rating and talents, added as the game's character panel adds it." },
  { "spellpen", "Spell penetration", S, function() return first(GetSpellPenetration) end, "number",
    function() return classIs(CASTER)() and hasCall("GetSpellPenetration")() end,
    "Enemy resistance your spells ignore, from gear." },
  { "spellhaste", "Spell haste", S, function() return first(UnitSpellHaste, "player") end, "percent",
    function() return classIs(CASTER)() and hasCall("UnitSpellHaste")() end,
    "Casting speed bonus from gear and buffs, in %.", { noRow = true } },
  { "mp5", "Mana regen (not casting)", S, manaRegen(false), "number", classIs(MANA),
    "Mana per 5 seconds while not casting, Blessing of Wisdom and Mana Spring included.", { experimental = X_MANA } },
  { "mp5cast", "Mana regen (casting)", S, manaRegen(true), "number", classIs(MANA),
    "Mana per 5 seconds while casting (the five-second rule), Blessing of Wisdom and Mana Spring included.",
    { experimental = X_MANA } },
  -- (2026-11-25) the same two per second, mana from spirit alone, and the five-second rule itself
  { "mps", "Mana per second (not casting)", S, manaRegen(false, true), "decimal", classIs(MANA),
    "Mana regenerated each second while not casting: Mana regen (not casting) divided by 5.",
    { noRow = true, experimental = X_MANA } },
  { "mpscast", "Mana per second (casting)", S, manaRegen(true, true), "decimal", classIs(MANA),
    "Mana regenerated each second while casting: Mana regen (casting) divided by 5.", { noRow = true, experimental = X_MANA } },
  { "mp5spirit", "Mana regen from spirit", S, regen("GetManaRegenFromSpirit", false, 5), "decimal",
    function() return classIs(MANA)() and hasCall("GetManaRegenFromSpirit")() end,
    "The part of your mana per 5 seconds that comes from spirit: what the five-second rule switches off." },
  { "fsr", "Five-second rule", S, fsrElapsed, "seconds", classIs(MANA),
    "Seconds since you last spent mana on a spell, up to 5. As a bar it fills while spirit regeneration is off and is full when it is back. Spells that cost nothing (Fishing, professions, a wand, mounts, food, potions) and free casts leave it full. Where your mana is hidden in combat, a clearcast spell may start it.",
    { target = function() return FSR end, noRow = true, plain = true, experimental = X_FSR } },
  { "armor", "Armor", D, armorNow, "number", nil, "Armor with gear and buffs." },
  { "dodge", "Dodge", D, function() return first(GetDodgeChance) end, "percent", nil, "Dodge chance." },
  { "parry", "Parry", D, function() return first(GetParryChance) end, "percent", classIs(PARRY), "Parry chance." },
  { "block", "Block chance", D, function() return first(GetBlockChance) end, "percent", classIs(BLOCK),
    "Block chance (with a shield)." },
  { "blockvalue", "Block value", D, function() return first(GetShieldBlock) end, "number", classIs(BLOCK),
    "Damage a block stops (with a shield)." },
  { "defense", "Defense", D, function() return skillValue(DEFENSE) end, "number", nil,
    "Defense skill, gear and talent bonus included. Its cap is the target." },
  { "resist", "Resistance", RS, resistance, "number", nil,
    "One school's resistance, buffs included, picked on the tile: fire, frost, nature, shadow or arcane.",
    { param = { dim = "school", type = "enum", members = RESISTS, label = function(k) return RESIST[k] end },
      pickTitle = "Resistance: pick a school", rows = resistRows } },
  -- (CS-15) against an opponent: s[4] is the formula, opts.opp names your stat it takes and whether it is about
  -- its attacks on you (a friendly target then hands over to your target's target)
  { "vsarmor", "Armor reduction", T, F.armor, "percent", nil,
    "Physical damage your armor stops from an attacker of the opponent's level, as the game works it out. Opponent: your target (or its target when yours is friendly), or one picked on the tile.",
    { opp = { stat = "armor", incoming = true } } },
  { "vsmiss", "Enemy miss on you", T, F.enemyMiss, "percent", nil,
    "Chance an opponent's melee attack misses you, from your Defense against its level. An estimate with the game's own formula; a player's weapon skill is taken as 5 per level.",
    { opp = { stat = "def", incoming = true } } },
  { "vscrit", "Enemy crit on you", T, F.enemyCrit, "percent", nil,
    "Chance an NPC's melee attack crits you, from your Defense against its level. An estimate with the game's own formula; n/a against a player, who crits from their own gear.",
    { opp = { stat = "def", incoming = true } } },
  { "vscrush", "Crushing blows on you", T, F.crushing, "percent", nil,
    "Chance of a crushing blow (150 % damage) from an NPC 3 or more levels above you, such as a boss. Defense past your cap doesn't lower it; avoidance and block push it off. n/a against a player.",
    { opp = { stat = "def", incoming = true } } },
  { "vsimmune", "Defense to crit immunity", T, F.critImmune, "number", nil,
    "Defense you still need before an NPC of the opponent's level can't crit you: 0 means immune (440 at level 60 against a boss). n/a against a player.",
    { opp = { stat = "def", incoming = true } } },
  { "vsspellmiss", "Spell miss", T, F.spellMiss, "percent", classIs(CASTER),
    "Chance your spells miss the opponent, spell hit included: 4 % at the same level, 17 % against a boss (13 % against a player 3 levels up), never under 1 %. An estimate with the game's own table.",
    { opp = { stat = "spellhit" } } },
  { "vsspellcap", "Spell hit to cap", T, F.spellHitToCap, "percent", classIs(CASTER),
    "Spell hit you still need before your spells miss the opponent only 1 % of the time: 16 % against a boss. 0 means capped.",
    { opp = { stat = "spellhit" } } },
  { "durability", "Lowest durability", G, lowestDurability, "percent", nil,
    "The durability of the item you wear that breaks first, in %. Repair before it reaches 0." },
  { "ilvl", "Average item level", G, itemLevel, "decimal", hasCall("GetAverageItemLevel"),
    "The average item level of what you wear." },
  -- (2026-12-17, the character sheet) a profession's skill as a bar toward its cap, the profession picked on the tile
  { "profession", "Profession skill", PR, function(arg) return skillValue(arg) end, "number", nil,
    "The skill of one of your professions, picked on the tile: a trade, cooking, first aid, fishing or riding. Its cap is the target.",
    { param = { dim = "skill", type = "skill", filter = isProfession },
      pickTitle = "Profession skill: pick a profession", target = function(arg) return skillCap(arg) end, noRow = true } },
  -- (CS-28, 0.7.4-beta2) last in the list, so that no reading before them changes its place
  { "gearscore", "Gear score", G, gearScore, "number", canReadGear,
    "One number for what you wear, the one players quote: each item scores by its item level, its quality and its slot. Shirt and tabard don't count, an empty slot scores 0, a two-handed weapon counts for both hands. Enchants and stats are not in it.",
    { parts = gearParts(true) } },
  { "ilvlsum", "Item level sum", G, itemLevelSum, "number", canReadGear,
    "The item levels of what you wear, added up: 17 slots, without shirt and tabard. An empty slot adds 0, and a two-handed weapon counts twice, for both hands.",
    { parts = gearParts(false) } },
}

-- The game tells us when stats may have changed: boards that show a stat redraw then (Hard Counters listens only
-- while one of these readings is on a shown board). Combat start and end flip the "in combat" mark.
local REFRESH = { "UNIT_STATS", "UNIT_AURA", "PLAYER_EQUIPMENT_CHANGED", "UNIT_ATTACK_POWER", "UNIT_RANGED_ATTACK_POWER",
  "UNIT_DAMAGE", "UNIT_ATTACK_SPEED", "UNIT_RESISTANCES", "UNIT_MAXHEALTH", "UNIT_MAXPOWER", "PLAYER_LEVEL_UP",
  "COMBAT_RATING_UPDATE", "SPELL_POWER_CHANGED", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "SKILL_LINES_CHANGED",
  "UPDATE_INVENTORY_DURABILITY", "UNIT_RANGEDDAMAGE" }

local last, inCombat = {}, {}     -- key -> the last value read out of combat; key -> true while it is secret
ns.last = last

--- The cache key of a reading with its member (the school of a resistance): one value kept per member.
local function cacheKey(id, arg)
  if arg == nil then return id end
  return id .. "\0" .. tostring(arg)
end
ns.LastKey = cacheKey

--- The compute of a live reading: the game's value now, or the last one read while the game keeps it secret.
local function liveCompute(id, read)
  return function(_, _, arg)
    local k = cacheKey(id, arg)
    local v = read(arg)
    if v == SECRET then
      inCombat[k] = true
      return last[k]
    end
    inCombat[k] = nil
    if v ~= nil then last[k] = v end
    return v
  end
end

-- Live in combat (CS-9, answered in game 2026-11-19): in combat these come back as secrets (CS-1), and Hard Counters
-- hands them straight to a tile's font string. Only stats that are one value from one call: attack power (a sum),
-- the best of six schools, mana per 5 and damage per second need arithmetic, so they keep the last value read
-- before the fight. Never compare, add or concatenate what these return.
local function attrLive(index)
  return function() if UnitStat then local _, eff = UnitStat("player", index); return eff end end
end
local function schoolLive(fnName)
  return function(arg) local f = _G[fnName]; if arg ~= nil and f then return f(arg) end end
end
local LIVE = {
  str = attrLive(1), agi = attrLive(2), sta = attrLive(3), int = attrLive(4), spi = attrLive(5),
  crit = function() return GetCritChance and GetCritChance() end,
  -- (hit and spell hit are not here since 2026-12-19: a sum of two calls, as the game's panel adds them)
  rcrit = function() return GetRangedCritChance and GetRangedCritChance() end,
  healing = function() return GetSpellBonusHealing and GetSpellBonusHealing() end,
  armor = function() if UnitArmor then local _, eff = UnitArmor("player"); return eff end end,
  dodge = function() return GetDodgeChance and GetDodgeChance() end,
  parry = function() return GetParryChance and GetParryChance() end,
  block = function() return GetBlockChance and GetBlockChance() end,
  blockvalue = function() return GetShieldBlock and GetShieldBlock() end,
  mhspeed = function() if UnitAttackSpeed then return (UnitAttackSpeed("player")) end end,
  ohspeed = function() if UnitAttackSpeed then local _, os = UnitAttackSpeed("player"); return os end end,
  rspeed = function() if UnitRangedDamage then return (UnitRangedDamage("player")) end end,
  spelldmg = schoolLive("GetSpellBonusDamage"), spellcrit = schoolLive("GetSpellCritChance"),
  spellpen = function() return GetSpellPenetration and GetSpellPenetration() end,
  haste = function() return GetMeleeHaste and GetMeleeHaste() end,
  spellhaste = function() return UnitSpellHaste and UnitSpellHaste("player") end,
  resist = function(arg) if UnitResistance and arg ~= nil then local _, total = UnitResistance("player", arg); return total end end,
}
ns.LIVE = LIVE

-- The window's rows (UI/Window.lua): one per reading, or one per member listed in `rows`; none for `noRow`.
ns.IDS, ns.ROWS = {}, {}
-- (CS-15) Readings against an opponent: the stat events, and the target's. UNIT_TARGET: your target's target
-- changed (a healer's readings follow it); UNIT_FACTION and UNIT_FLAGS: a unit became attackable (a duel starts).
local TARGET_REFRESH = { "PLAYER_TARGET_CHANGED", "UNIT_TARGET", "UNIT_LEVEL", "UNIT_CLASSIFICATION_CHANGED",
  "UNIT_FACTION", "UNIT_FLAGS" }
for _, ev in ipairs(REFRESH) do TARGET_REFRESH[#TARGET_REFRESH + 1] = ev end

local plainLast = {}   -- your stats as last read plainly, by name (level, armor, def, spellhit)
local oppWord = {}     -- cache key -> why the value is a stand-in ("no target", "in combat"), or nil

--- A stat of yours as a plain number: now, or the last plain one while the game keeps it secret (true second).
local function plainStat(name, v)
  if v == SECRET then return plainLast[name], true end
  if v ~= nil then plainLast[name] = v end
  return v, false
end

--- The compute of a reading against an opponent: formula(kind, your level, level difference, your stat).
local function oppCompute(id, formula, spec)
  local read = MINE[spec.stat]
  return function(_, _, arg)
    local k = cacheKey(id, arg)
    oppWord[k] = nil
    local L, lvlOld = plainStat("level", first(UnitLevel, "player"))
    local kind, d, why = opponent(arg, spec.incoming, L)
    if kind == nil then return nil, nil, "inapplicable" end      -- a skull that isn't a boss: too high to tell
    local x, xOld = plainStat(spec.stat, read())
    if type(L) ~= "number" or type(x) ~= "number" then return nil end
    local v = formula(kind, L, d, x)
    if v == nil then return nil, nil, "inapplicable" end         -- means nothing against this one (a player)
    oppWord[k] = why or ((lvlOld or xOld) and "in combat" or nil)
    return v
  end
end

local OPP_PARAM = { dim = "opponent", type = "enum", members = OPP_MEMBERS, optional = true,
  label = function(k) return OPP_LABEL[k] or tostring(k) end, anyLabel = "Current target" }

-- (Sword Coast step 13) where an attribute comes from: its base and what gear and buffs add, the sheet's bonus pill
-- in amounts (Sheet.Attribute, below: in combat the last parts read, as the value is). Only on a Hard Counters that
-- asks (HC:Supports("readingParts")); an older one never calls it.
local ATTR_INDEX = { str = 1, agi = 2, sta = 3, int = 4, spi = 5 }
local function attrParts(index)
  return function()
    local a = ns.Sheet and ns.Sheet.Attribute(index)
    if not (a and a.base and a.bonus) then return nil end
    return { { label = "Base", value = a.base, kind = "base" }, { label = "Gear and buffs", value = a.bonus } }
  end
end

for i, s in ipairs(ns.STATS) do
  local id = "hcstats:" .. s[1]
  local o = s[8] or {}
  ns.IDS[i] = id
  local compute = o.plain and function() return s[4]() end or liveCompute(id, s[4])
  local stale = (not o.plain) and function(arg) return inCombat[cacheKey(id, arg)] == true, "in combat" end or nil
  local title, refresh, param = s[2], (not o.plain) and REFRESH or nil, o.param
  if o.opp then
    compute = oppCompute(id, s[4], o.opp)
    stale = function(arg) local w = oppWord[cacheKey(id, arg)]; return w ~= nil, w end
    title, refresh = s[2] .. " (%s)", TARGET_REFRESH
    param = { dim = OPP_PARAM.dim, type = OPP_PARAM.type, members = OPP_MEMBERS, optional = true,
      label = OPP_PARAM.label, anyLabel = OPP_PARAM.anyLabel, anyTitle = s[2] .. " (target)" }
    o.rows = { { title = s[2] .. " (target)" }, { arg = "boss", title = s[2] .. " (boss)" } }
  end
  HC:RegisterReading(id, { title = title, tracker = s[3], scopes = { "now" }, formatter = s[5], order = 300 + i,
    description = s[7], compute = compute,
    applies = s[6], refresh = refresh,
    param = param, pickTitle = o.pickTitle,
    -- (`plain`: a clock of our own, the five-second rule: never secret, redrawn by HC:ReadingsChanged)
    stale = stale,
    live = LIVE[s[1]],
    experimental = o.experimental,       -- (off until the player turns it on: X_MANA, X_FSR above)
    parts = ATTR_INDEX[s[1]] and attrParts(ATTR_INDEX[s[1]]) or o.parts,
    target = o.target or TARGET[s[1]] })
  if o.rows then
    for _, row in ipairs(o.rows) do
      ns.ROWS[#ns.ROWS + 1] = { id = id, arg = row.arg, title = row.title, tracker = s[3], tip = s[7] }
    end
  elseif not o.noRow then
    ns.ROWS[#ns.ROWS + 1] = { id = id, title = s[2], tracker = s[3], tip = s[7] }
  end
end

-- The five-second rule's clock: your own spells going off, and your mana falling. No counter is written (no
-- `feeds`), and nothing is done while the Spell tracker is off.
if HC.RegisterSource then
  HC:RegisterSource("hcstats:casts", { mode = "event", events = { "UNIT_SPELLCAST_SUCCEEDED" },
    handler = function(event, ...)
      if HC.IsTrackerOn and not HC:IsTrackerOn(S) then return end
      onCast(event, ...)
    end })
  HC:RegisterSource("hcstats:mana", { mode = "event", events = { "UNIT_POWER_FREQUENT", "PLAYER_ENTERING_WORLD" },
    handler = function(event, ...)
      -- off: forget the last mana seen, or a spend made meanwhile would read as a drop at the next cast
      if HC.IsTrackerOn and not HC:IsTrackerOn(S) then lastMana = nil return end
      onPower(event, ...)
    end })
end

---------------------------------------------------------------------------
-- Board presets (DESIGN §6), offered under New board: one per class and role it can play, "Warrior (Tank)",
-- "Druid (Caster)" (the user, 2026-11-28; Hard Counters 0.5.0 E1). They replace 0.4's seven role boards, nine class
-- boards and eight schools boards; boards made from those stay as they are (a board holds its own tiles). "Tank
-- (spell)" has no successor: resistance is a fight's gear set, not a role (the Resistance reading is one + Tile away).
-- No derived rows yet (CS-7): a tank board shows Defense toward its cap, not "crit immune".
---------------------------------------------------------------------------

if HC.RegisterBoardPreset then
  -- (Hard Counters DESIGN §16.9, CS-11) a tile's display and size; every stat is a stock, so the calc is total.
  -- Default: a medium, half-width number. A skill or the five-second rule is a line bar toward its target.
  local function tile(stat, size, display, arg)
    return { reading = "hcstats:" .. stat, scope = "now", display = display or "number", size = size or "half", arg = arg }
  end
  local BIG, LINE = "large", "line"
  -- Big, half width and Line, half width need Hard Counters 0.5; an older core gets a medium half instead
  local sizes5 = HC.Supports and HC:Supports("tileSizes5")
  local BH = sizes5 and "largeHalf" or "half"
  local LH = sizes5 and "lineHalf" or "half"
  local function bar(stat) return tile(stat, LINE, "bar") end
  local function school(stat, k, size) return tile(stat, size, nil, k) end
  local function fsr() return bar("fsr") end
  -- (GetSpellBonusDamage's and GetSpellCritChance's numbers)
  local HOLY, FIRE, NATURE, FROST, SHADOW, ARCANE = 2, 3, 4, 5, 6, 7
  local function join(a, b)
    local out = {}
    for _, t in ipairs(a) do out[#out + 1] = t end
    for _, t in ipairs(b) do out[#out + 1] = t end
    return out
  end

  local CLASS_WORD = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
    SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid" }
  local ROLE_WORD = { tank = "Tank", healer = "Healer", melee = "Melee damage", caster = "Caster", ranged = "Ranged" }
  local ROLE_TIP = { tank = "tank", healer = "healer", melee = "melee damage dealer", caster = "caster",
    ranged = "ranged damage dealer" }
  local CLASS_TIP = "The stats a %s watches as a %s. Yours to change once made."
  local function board(token, role, tiles)
    local word = CLASS_WORD[token]
    HC:RegisterBoardPreset("hcstats:" .. token:lower() .. "." .. role, { name = word .. " (" .. ROLE_WORD[role] .. ")",
      category = "class", class = token, role = role, tip = CLASS_TIP:format(word:lower(), ROLE_TIP[role]), tiles = tiles })
  end

  -- Shared by more than one class (the list is by class: a shaman should not have to guess that the paladin's
  -- healer board is theirs too)
  local TANK_SHIELD = { tile("armor", BIG), tile("health"), tile("sta"), tile("dodge"), tile("parry"), tile("block"),
    tile("blockvalue"), bar("defense") }
  local MELEE_HEAD = { tile("ap", BIG), tile("crit", BH), tile("hit", BH), tile("mhdps"), tile("mhspeed") }
  local HEAL_DIRECT = { tile("healing", BIG), tile("healcrit", BH), tile("mp5cast", BH), tile("int"), tile("power"), fsr() }

  -- In class order (the New board dialog lists the other classes in it): Warrior, Paladin, Hunter, Rogue, Priest,
  -- Shaman, Mage, Warlock, Druid. Left out on purpose: off-hand tiles on Warrior (Melee damage) (a two-hander would
  -- show two "n/a"), parry on shamans (PARRY has no shaman yet: a QUEUE row), per-school crit on Mage (the tile's
  -- menu picks a school).
  board("WARRIOR", "tank", join(TANK_SHIELD, { tile("hit", LH), tile("ap", LH) }))
  board("WARRIOR", "melee", join(MELEE_HEAD, { tile("str"), tile("agi"), bar("mainskill") }))

  board("PALADIN", "healer", HEAL_DIRECT)
  board("PALADIN", "tank", join(TANK_SHIELD, { school("spelldmg", HOLY, LH), tile("power", LH) }))
  board("PALADIN", "melee", join(MELEE_HEAD, { tile("str"), school("spelldmg", HOLY), tile("power", LH), tile("mp5cast", LH),
    bar("mainskill") }))

  board("HUNTER", "ranged", { tile("rap", BIG), tile("rcrit", BH), tile("rhit", BH), tile("rdps"), tile("rspeed"), tile("agi"),
    tile("power"), bar("rangedskill") })

  board("ROGUE", "melee", { tile("ap", BIG), tile("crit", BH), tile("hit", BH), tile("mhdps"), tile("ohdps"), tile("mhspeed"),
    tile("ohspeed"), tile("agi", LH), tile("str", LH), bar("mainskill"), bar("offskill") })

  -- (heals over time don't crit: the druid's healer board puts regeneration first, the priest's crit)
  board("PRIEST", "healer", { tile("healing", BIG), tile("healcrit", BH), tile("spi", BH), tile("int"), tile("power"),
    tile("mp5cast"), tile("mp5"), fsr() })
  board("PRIEST", "caster", { school("spelldmg", SHADOW, BIG), school("spellcrit", SHADOW, BH), tile("spellhit", BH),
    tile("int"), tile("spi"), tile("mp5cast"), tile("power"), tile("spellpen", LH), school("spelldmg", HOLY, LH), fsr() })

  board("SHAMAN", "healer", HEAL_DIRECT)
  board("SHAMAN", "caster", { school("spelldmg", NATURE, BIG), school("spellcrit", NATURE, BH), tile("spellhit", BH),
    school("spelldmg", FIRE), school("spelldmg", FROST), tile("int"), tile("mp5cast"), tile("power", LH), tile("spellpen", LH),
    fsr() })
  board("SHAMAN", "melee", join(MELEE_HEAD, { tile("str"), tile("agi"), tile("power", LH), tile("mp5cast", LH),
    bar("mainskill") }))

  board("MAGE", "caster", { tile("spelldmg", BIG), tile("spellcrit", BH), tile("spellhit", BH), school("spelldmg", FIRE),
    school("spelldmg", FROST), school("spelldmg", ARCANE), tile("int"), tile("power", LH), tile("mp5cast", LH), fsr() })

  board("WARLOCK", "caster", { school("spelldmg", SHADOW, BIG), school("spellcrit", SHADOW, BH), tile("spellhit", BH),
    school("spelldmg", FIRE), school("spellcrit", FIRE), tile("sta"), tile("int"), tile("health", LH), tile("spellpen", LH),
    fsr() })

  board("DRUID", "healer", { tile("healing", BIG), tile("mp5cast", BH), tile("spi", BH), tile("int"), tile("power"),
    tile("healcrit"), tile("mp5"), fsr() })
  board("DRUID", "tank", { tile("armor", BIG), tile("health", BH), tile("dodge", BH), tile("sta"), tile("agi"), tile("ap"),
    tile("crit"), bar("defense") })
  board("DRUID", "melee", { tile("ap", BIG), tile("crit", BH), tile("hit", BH), tile("agi"), tile("str"), tile("mhdps", LH),
    tile("health", LH) })
  board("DRUID", "caster", { tile("spelldmg", BIG), tile("spellcrit", BH), tile("spellhit", BH), school("spelldmg", NATURE),
    school("spelldmg", ARCANE), tile("int"), tile("mp5cast"), tile("power", LH), tile("spellpen", LH), fsr() })
end

---------------------------------------------------------------------------
-- The character sheet's facts that are not readings (2026-12-17; the user: "the most awesome character stats pane
-- ... weapon proficiencies, professions and other stuff tied to the character"): who the character is, experience,
-- the purse, every skill line by kind, what is worn and wielded, reputations, home and bags. `ns.Sheet`, read from
-- the game when the sheet (UI/Window.lua) draws, never stored, never listened for: nothing here runs while the
-- sheet is closed. In this file, not one of its own, so that a /reload loads it (a new file in the TOC needs the
-- game restarted, and a /reload before that would have left the window without its data).
--
-- Every call is looked up by name and wrapped (a client without it answers nil, and the sheet leaves that part out),
-- and every answer goes through plain(): a secret (the game hides some values in combat) reads as "no answer now",
-- and what was read last stays on the sheet, marked stale. No arithmetic or comparison ever touches a secret.
-- Unverified on Forever (in no probe yet): GetGuildInfo, GetBindLocation, GetXPExhaustion, the inventory texture
-- and quality calls, C_Container's bag counts, a faction's `reaction`. Each is optional here.
---------------------------------------------------------------------------

do
local pcall, floor = pcall, math.floor

local Sheet = {}
ns.Sheet = Sheet

---------------------------------------------------------------------------
-- Asking the game
---------------------------------------------------------------------------

--- v, or nil when it is nil or a secret.
local function plain(v)
  if v == nil or HC:IsSecret(v) then return nil end
  return v
end

local function plainNum(v)
  v = plain(v)
  if type(v) ~= "number" or v ~= v then return nil end
  return v
end

local function plainStr(v)
  v = plain(v)
  if type(v) ~= "string" or v == "" then return nil end
  return v
end

--- The first five returns of the global function `name`, or nothing when the client has no such call or it fails.
local function call(name, ...)
  local fn = _G[name]
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e = pcall(fn, ...)
  if not ok then return nil end
  return a, b, c, d, e
end
Sheet.Call, Sheet.Plain = call, plain

---------------------------------------------------------------------------
-- Who: name, class, race, level, faction, guild, realm. One reused table.
---------------------------------------------------------------------------

local who = {}

function Sheet.Identity()
  who.name = plainStr((call("UnitName", "player")))
  local class, token = call("UnitClass", "player")
  who.class, who.classToken = plainStr(class), plainStr(token)
  who.race = plainStr((call("UnitRace", "player")))
  who.level = plainNum((call("UnitLevel", "player")))
  local factionToken, factionName = call("UnitFactionGroup", "player")
  who.faction = plainStr(factionName) or plainStr(factionToken)
  local guild, rank = call("GetGuildInfo", "player")
  who.guild, who.guildRank = plainStr(guild), plainStr(rank)
  -- (Forever answers GetRealmName with an empty string: every character's saved realm is "", 2026-12-17) the
  -- other two ways to ask, then no realm at all (the sheet shows the character's home in that field instead)
  local realm = plainStr((call("GetRealmName"))) or plainStr((call("GetNormalizedRealmName")))
  if not realm then
    local _, full = call("UnitFullName", "player")
    realm = plainStr(full)
  end
  who.realm = realm
  return who
end

---------------------------------------------------------------------------
-- Experience: points into this level, the level's size, rested points. `capped`: no further level.
---------------------------------------------------------------------------

local xp = {}

function Sheet.Experience()
  local cur, size = plainNum((call("UnitXP", "player"))), plainNum((call("UnitXPMax", "player")))
  if cur and size then xp.cur, xp.max = cur, size end
  xp.rested = plainNum((call("GetXPExhaustion"))) or 0
  xp.capped = xp.max == nil or xp.max <= 0
  return xp
end

--- The purse in copper, or nil.
function Sheet.Money() return plainNum((call("GetMoney"))) end

---------------------------------------------------------------------------
-- An attribute's parts (UnitStat: stat, effective, positive and negative bonus): what the sheet's "bonus" pill shows.
-- In combat the game hides them: the last parts read stay, `stale`.
---------------------------------------------------------------------------

local attributes = {}

function Sheet.Attribute(index)
  local a = attributes[index]
  if not a then a = {}; attributes[index] = a end
  local _, eff, pos, neg = call("UnitStat", "player", index)
  eff, pos, neg = plainNum(eff), plainNum(pos), plainNum(neg)
  if eff then
    local bonus = (pos or 0) + (neg or 0)
    a.eff, a.bonus, a.base, a.stale = eff, bonus, eff - bonus, false
  else
    a.stale = a.eff ~= nil
  end
  return a
end

---------------------------------------------------------------------------
-- Speed: the fastest you run now, as a percentage of a character on foot (GetUnitSpeed's second return over the
-- game's base of 7 yards a second). Secret in combat (Traveler's probes): the last one read, stale.
---------------------------------------------------------------------------

local speedPct

function Sheet.Speed()
  local _, run = call("GetUnitSpeed", "player")
  run = plainNum(run)
  if run and run > 0 then
    local base = plainNum(_G.BASE_MOVEMENT_SPEED)
    if not base or base <= 0 then base = 7 end
    speedPct = run / base * 100
    return speedPct, false
  end
  return speedPct, speedPct ~= nil
end

---------------------------------------------------------------------------
-- Skill lines by kind (Stats.lua's SkillKind), in the skill panel's order. Lists are reused: read 1 .. list.n.
-- A header the player collapsed in the skill panel hides its lines from the game's list, and so from here:
-- `collapsed` counts them. `ok` is false when the client lists no skills at all.
--
-- A line listed twice is one entry (2026-12-17, the user: "my double alchemy profession entry"). Forever's list
-- has more lines under Professions and Secondary Skills than a character can learn (the probe "CS-8 C_SkillInfo":
-- Professions (4), Secondary Skills (6)) and every line carries a `parentSkillLineID`: a profession is listed as
-- retail lists it, a parent line and a child line of the same name. Two lines are one when one names the other as
-- its parent, or when they have the same name and kind (should the parent id not link them). The entry keeps the
-- numbers and the id of whichever has the higher cap (the one a tile should read), and `base`, the parent's id
-- (Classic's: the icon's key).
---------------------------------------------------------------------------

local KINDS = { "weapon", "class", "armor", "profession", "secondary", "language", "other" }
local skills = { collapsed = 0, ok = false }
for _, kind in ipairs(KINDS) do skills[kind] = { n = 0 } end
Sheet.SKILL_KINDS = KINDS
local seenLine, awaited = {}, {}             -- line id -> its entry; parent id -> the entry of a child listed first
local named = {}                             -- kind -> { name -> its entry }
for _, kind in ipairs(KINDS) do named[kind] = {} end

function Sheet.Skills()
  for _, kind in ipairs(KINDS) do
    skills[kind].n = 0
    local byName = named[kind]
    for k in pairs(byName) do byName[k] = nil end
  end
  for k in pairs(seenLine) do seenLine[k] = nil end
  for k in pairs(awaited) do awaited[k] = nil end
  skills.collapsed, skills.ok = 0, false
  local C = _G.C_SkillInfo
  if type(C) ~= "table" or type(C.GetNumSkillLines) ~= "function" or type(C.GetSkillLineInfo) ~= "function" then
    return skills
  end
  local ok, n = pcall(C.GetNumSkillLines)
  n = ok and plainNum(n) or nil
  if not n then return skills end
  skills.ok = true
  local header
  for i = 1, n do
    local okLine, d = pcall(C.GetSkillLineInfo, i)
    if okLine and type(d) == "table" and not HC:IsSecret(d) then
      if plain(d.isHeader) == true then
        header = plainStr(d.name)
        if plain(d.isCollapsed) == true then skills.collapsed = skills.collapsed + 1 end
      else
        local id, name = plainNum(d.skillID), plainStr(d.name)
        if id and id > 0 and name then
          local kind = ns.SkillKind(id, d, header)
          local rank, cap, mod = plainNum(d.rank) or 0, plainNum(d.maxRank) or 0, plainNum(d.modifier) or 0
          local parent = plainNum(d.parentSkillLineID) or 0
          if parent == id then parent = 0 end
          if kind == "language" then name = name:gsub("^Language:%s*", "") end   -- ("Language: Common", as Forever names it)
          local byName = named[kind] or named.other
          local host = (parent > 0 and seenLine[parent]) or awaited[id]
          -- (a parent folds its child among trades only: no weapon skill is another's tier)
          if host and (host.kind ~= kind or not (kind == "profession" or kind == "secondary")) then host = nil end
          host = host or byName[name]
          if host then
            if cap > host.max then host.id, host.rank, host.max, host.mod = id, rank, cap, mod end
            if awaited[id] == host then host.base = id end      -- (the parent of a child listed before it)
            seenLine[id] = host
          else
            local list = skills[kind] or skills.other
            local k = list.n + 1
            list.n = k
            local e = list[k]
            if not e then e = {}; list[k] = e end
            e.id, e.name, e.kind, e.header = id, name, kind, header
            e.rank, e.max, e.mod = rank, cap, mod
            e.base = parent > 0 and parent or id
            seenLine[id], byName[name] = e, e
            if parent > 0 then awaited[parent] = e end
          end
        end
      end
    end
  end
  return skills
end

--- The word for how far a profession has been trained, from its cap (75 a step in the classic game), or nil.
local STEP = { [75] = "Apprentice", [150] = "Journeyman", [225] = "Expert", [300] = "Artisan", [375] = "Master" }
function Sheet.ProfessionStep(cap) return STEP[cap] end

-- A profession's icon, by skill line id (the classic game's art); anything else gets the book.
local ICONS = "Interface\\Icons\\"
local PROFESSION_ICON = {
  [171] = "Trade_Alchemy", [164] = "Trade_BlackSmithing", [333] = "Trade_Engraving", [202] = "Trade_Engineering",
  [182] = "Trade_Herbalism", [165] = "INV_Misc_ArmorKit_17", [186] = "Trade_Mining", [393] = "INV_Misc_Pelt_Wolf_01",
  [197] = "Trade_Tailoring", [185] = "INV_Misc_Food_15", [129] = "Spell_Holy_SealOfSacrifice", [356] = "Trade_Fishing",
  [762] = "Spell_Nature_Swiftness", [633] = "Spell_Nature_MoonKey", [40] = "Trade_BrewPoison",
  [755] = "INV_Misc_Gem_01", [773] = "INV_Inscription_Tradeskill01",
}
function Sheet.ProfessionIcon(id) return ICONS .. (PROFESSION_ICON[id] or "INV_Misc_Book_09") end

---------------------------------------------------------------------------
-- What is worn: the nineteen slots in the sheet's order (five across). One reused list.
-- texture: the item's icon (a path or a file id), nil for an empty slot; empty: the slot's own empty art, or false.
---------------------------------------------------------------------------

local SLOTS = {
  { 1, "Head", "HeadSlot" }, { 2, "Neck", "NeckSlot" }, { 3, "Shoulder", "ShoulderSlot" }, { 15, "Back", "BackSlot" },
  { 5, "Chest", "ChestSlot" }, { 4, "Shirt", "ShirtSlot" }, { 19, "Tabard", "TabardSlot" }, { 9, "Wrist", "WristSlot" },
  { 10, "Hands", "HandsSlot" }, { 6, "Waist", "WaistSlot" }, { 7, "Legs", "LegsSlot" }, { 8, "Feet", "FeetSlot" },
  { 11, "Finger", "Finger0Slot" }, { 12, "Finger", "Finger1Slot" }, { 13, "Trinket", "Trinket0Slot" },
  { 14, "Trinket", "Trinket1Slot" }, { 16, "Main hand", "MainHandSlot" }, { 17, "Off hand", "SecondaryHandSlot" },
  { 18, "Ranged", "RangedSlot" },
}
local gear = {}

function Sheet.Equipment()
  for i, s in ipairs(SLOTS) do
    local e = gear[i]
    if not e then
      e = { slot = s[1], label = s[2] }
      gear[i] = e
      local _, art = call("GetInventorySlotInfo", s[3])
      e.empty = plain(art) or false
    end
    e.texture = plain((call("GetInventoryItemTexture", "player", s[1])))
    e.quality = plainNum((call("GetInventoryItemQuality", "player", s[1])))
    local cur, cap = call("GetInventoryItemDurability", s[1])
    cur, cap = plainNum(cur), plainNum(cap)
    e.durability = (cur and cap and cap > 0) and cur / cap or nil
  end
  return gear
end

--- The name of the item in a slot, from its link, or nil.
local function itemName(slot)
  local link = plainStr((call("GetInventoryItemLink", "player", slot)))
  return link and link:match("%[(.-)%]") or nil
end
Sheet.ItemName = itemName

---------------------------------------------------------------------------
-- What is wielded: main hand, off hand, ranged. The damage range is the game's (attack power and buffs included);
-- hidden in combat, the last range read stays, `stale`. `has`: the slot holds a weapon (bare hands count for the main
-- hand). The readings named are Stats.lua's.
---------------------------------------------------------------------------

local weapons = {
  { slot = 16, label = "Main hand", skill = "mainskill", speed = "mhspeed", dps = "mhdps" },
  { slot = 17, label = "Off hand", skill = "offskill", speed = "ohspeed", dps = "ohdps" },
  { slot = 18, label = "Ranged", skill = "rangedskill", speed = "rspeed", dps = "rdps" },
}

local function setRange(w, lo, hi)
  lo, hi = plainNum(lo), plainNum(hi)
  if lo and hi then w.lo, w.hi, w.stale = lo, hi, false else w.stale = w.lo ~= nil end
end

function Sheet.Weapons()
  local lo, hi, offLo, offHi = call("UnitDamage", "player")
  local _, rangedLo, rangedHi = call("UnitRangedDamage", "player")
  setRange(weapons[1], lo, hi)
  setRange(weapons[2], offLo, offHi)
  setRange(weapons[3], rangedLo, rangedHi)
  for _, w in ipairs(weapons) do
    w.skillID = ns.WeaponSkillID(w.slot)
    w.has = w.skillID ~= nil
    w.name = itemName(w.slot) or (w.slot == 16 and "Unarmed" or nil)
    w.texture = plain((call("GetInventoryItemTexture", "player", w.slot)))
  end
  return weapons
end

---------------------------------------------------------------------------
-- Reputations, as the reputation panel lists them (headers included; a collapsed header hides its factions).
-- One reused list: read 1 .. list.n. cur / span: points into the current standing and its size, when the game says.
---------------------------------------------------------------------------

local STANDING = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
local reps = { n = 0, collapsed = 0, ok = false }

function Sheet.Reputations()
  reps.n, reps.collapsed, reps.ok = 0, 0, false
  local Rep = _G.C_Reputation
  if type(Rep) ~= "table" or type(Rep.GetNumFactions) ~= "function" or type(Rep.GetFactionDataByIndex) ~= "function" then
    return reps
  end
  local ok, n = pcall(Rep.GetNumFactions)
  n = ok and plainNum(n) or nil
  if not n then return reps end
  reps.ok = true
  for i = 1, n do
    local okLine, d = pcall(Rep.GetFactionDataByIndex, i)
    if okLine and type(d) == "table" and not HC:IsSecret(d) then
      local name = plainStr(d.name)
      if name then
        local k = reps.n + 1
        reps.n = k
        local e = reps[k]
        if not e then e = {}; reps[k] = e end
        local header = plain(d.isHeader) == true
        e.name, e.id = name, plainNum(d.factionID)
        e.header = header and plain(d.isHeaderWithRep) ~= true
        if header and plain(d.isCollapsed) == true then reps.collapsed = reps.collapsed + 1 end
        e.atWar = plain(d.atWarWith) == true
        e.reaction = plainNum(d.reaction)
        e.standing = e.reaction and (plainStr(_G["FACTION_STANDING_LABEL" .. e.reaction]) or STANDING[e.reaction]) or nil
        local cur, lo, hi = plainNum(d.currentStanding), plainNum(d.currentReactionThreshold), plainNum(d.nextReactionThreshold)
        if not e.header and cur and lo and hi and hi > lo then e.cur, e.span = cur - lo, hi - lo
        else e.cur, e.span = nil, nil end
      end
    end
  end
  return reps
end

---------------------------------------------------------------------------
-- Home, where you are, room in the bags
---------------------------------------------------------------------------

function Sheet.Home() return plainStr((call("GetBindLocation"))) end

function Sheet.Zone() return plainStr((call("GetRealZoneText"))) or plainStr((call("GetZoneText"))) end

--- Free and total bag slots (the backpack and four bags), or nil when the client has neither count.
function Sheet.Bags()
  local C = _G.C_Container
  local slots = type(C) == "table" and C.GetContainerNumSlots or _G.GetContainerNumSlots
  local free = type(C) == "table" and C.GetContainerNumFreeSlots or _G.GetContainerNumFreeSlots
  if type(slots) ~= "function" or type(free) ~= "function" then return nil end
  local total, open = 0, 0
  for bag = 0, 4 do
    local okSlots, n = pcall(slots, bag)
    local okFree, f = pcall(free, bag)
    total = total + (okSlots and plainNum(n) or 0)
    open = open + (okFree and plainNum(f) or 0)
  end
  if total <= 0 then return nil end
  return floor(open), floor(total)
end

-- What Hard Counters and its other packs counted this session, shown on the sheet's third page when their readings
-- are registered and on: experience and gold (built in), loot and fish (Farmer), distance and flights (Traveler).
Sheet.DEEDS = { "hc:xpgained", "hc:gold", "hc:net", "hcfarm:items", "hcfarm:fished", "hctravel:distance", "hctravel:flights" }
end
