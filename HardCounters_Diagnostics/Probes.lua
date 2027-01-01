-- Probes: check the WoW APIs, events and strings Hard Counters and Farmer depend on, with context (instance type,
-- combat). Results go to HardCountersDiagDB.probes; after /reload they are read from the SavedVariables file and
-- turned into verdicts in HardCounters/docs/api-surface.md (DESIGN §8.5).
-- Privacy: counts, types and secretness only. No chat text, no amounts of money, no coordinates, no names.
local ADDON, ns = ...

local B = ns.B
if not B then return end

local format, type, tostring, pcall, select = string.format, type, tostring, pcall, select
local W = B.Wow

local function P() return HardCountersDiagDB.probes end

local function describe(v)
  if W.isSecret(v) then return "secret" end
  if v == nil then return "nil" end
  return type(v)
end

local function exists(v) return v ~= nil and "ok" or "missing", describe(v) end

local function call(fn, ...)
  if type(fn) ~= "function" then return "missing", "not a function" end
  local r = { pcall(fn, ...) }
  if not r[1] then return "error", tostring(r[2]):sub(1, 120) end
  local parts = {}
  for i = 2, math.min(#r, 12) do parts[#parts + 1] = describe(r[i]) end
  return "ok", table.concat(parts, ",")
end

local function G(path)
  local v = _G
  for part in path:gmatch("[^%.]+") do
    if type(v) ~= "table" then return nil end
    v = v[part]
  end
  return v
end

-- Global strings the chat parsers are built from (client strings, not personal data): their values are stored.
local STRINGS = {
  "LOOT_ITEM_SELF", "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF", "LOOT_ITEM_PUSHED_SELF_MULTIPLE",
  "LOOT_ITEM_CREATED_SELF", "LOOT_ITEM_CREATED_SELF_MULTIPLE", "LOOT_ITEM", "LOOT_ITEM_MULTIPLE",
  "YOU_LOOT_MONEY", "LOOT_MONEY_SPLIT", "LOOT_MONEY_SPLIT_GUILD", "YOU_LOOT_MONEY_GUILD",
  "COMBATLOG_XPGAIN_FIRSTPERSON", "COMBATLOG_XPGAIN_FIRSTPERSON_UNNAMED", "COMBATLOG_XPGAIN_EXHAUSTION1",
  "COMBATLOG_XPGAIN_QUEST", "FACTION_STANDING_INCREASED", "FACTION_STANDING_DECREASED",
  "FACTION_STANDING_INCREASED_BONUS", "GOLD_AMOUNT", "SILVER_AMOUNT", "COPPER_AMOUNT", "ERR_INV_FULL",
  "ERR_QUEST_REWARD_MONEY_S", "ERR_QUEST_REWARD_EXP_I",
}
-- The feature a string or an event serves, for the probe list (the rest are "Core")
local STRING_FEATURE, EVENT_FEATURE = {}, {}
local function addStrings(feature, list)
  for _, name in ipairs(list) do STRINGS[#STRINGS + 1] = name; STRING_FEATURE[name] = feature end
end
-- SO-1 (Soldier, planned 2026-12-16): duel results and honor lines; Farmer's leftovers: skill-ups, instance resets
addStrings("SO-1", { "DUEL_WINNER_KNOCKOUT", "DUEL_WINNER_RETREAT", "COMBATLOG_HONORGAIN", "COMBATLOG_HONORAWARD" })
addStrings("Core", { "ERR_SKILL_UP_SI", "INSTANCE_RESET_SUCCESS", "INSTANCE_RESET_FAILED", "INSTANCE_RESET_FAILED_OFFLINE",
  "INSTANCE_RESET_FAILED_ZONING" })
-- FM-20 (0.7.1, Farmer's professions): lines it may read later (recipes learned, failed gathers)
addStrings("FM-20", { "SKILL_RANK_UP", "ERR_LEARN_RECIPE_S", "SPELL_FAILED_TRY_AGAIN", "TRADESKILL_LOG_FIRSTPERSON" })

local FUNCS = {
  { "issecretvalue", function() return exists(G("issecretvalue")) end },
  { "canaccessvalue", function() return exists(G("canaccessvalue")) end },
  { "C_Secrets", function() return exists(G("C_Secrets")) end },
  -- it takes a restriction type (run 2: "Usage: ...IsAddOnRestrictionActive(type)"); ask about each one the client lists
  { "C_RestrictedActions.IsAddOnRestrictionActive", function()
    local fn = G("C_RestrictedActions.IsAddOnRestrictionActive")
    if type(fn) ~= "function" then return "missing", "not a function" end
    local types = G("Enum.AddOnRestrictionType")
    if type(types) ~= "table" then
      local status, detail = call(fn, 0)
      return status, "no Enum.AddOnRestrictionType; type 0: " .. detail
    end
    local names = {}
    for name in pairs(types) do names[#names + 1] = name end
    table.sort(names)
    local parts = {}
    for _, name in ipairs(names) do
      local ok, v = pcall(fn, types[name])
      parts[#parts + 1] = format("%s=%s", tostring(name), ok and describe(v) .. (v == true and ":true" or "") or "error")
    end
    return "ok", table.concat(parts, " "):sub(1, 200)
  end },
  { "C_DamageMeter", function() return exists(G("C_DamageMeter")) end },
  { "GetLootSourceInfo", function() return exists(G("GetLootSourceInfo")) end },
  { "GetItemInfo(2589)", function() return call(G("GetItemInfo") or G("C_Item.GetItemInfo"), 2589) end },
  { "GetItemInfoInstant(2589)", function()
    local fn = G("GetItemInfoInstant") or G("C_Item.GetItemInfoInstant")
    if type(fn) ~= "function" then return "missing", "" end
    local ok, id, _, _, equip, _, classID, subclassID = pcall(fn, 2589)
    if not ok then return "error", tostring(id) end
    return "ok", format("id=%s class=%s subclass=%s equip=%s", tostring(id), tostring(classID), tostring(subclassID), tostring(equip))
  end },
  { "C_Item.GetItemQualityByID", function() return exists(G("C_Item.GetItemQualityByID")) end },
  { "C_Map.GetBestMapForUnit", function()
    local ok, v = pcall(C_Map.GetBestMapForUnit, "player")
    if not ok then return "error", tostring(v) end
    if W.isSecret(v) then return "secret", "" end
    return "ok", tostring(v) -- a map ID, not personal
  end },
  -- run 2: no usable map ID inside The Deadmines (HC-13): what does the instance API give instead?
  { "GetInstanceInfo", function()
    local fn = G("GetInstanceInfo")
    if type(fn) ~= "function" then return "missing", "" end
    local ok, name, kind, difficultyID, _, maxPlayers, _, _, instanceID = pcall(fn)
    if not ok then return "error", tostring(name) end
    if W.isSecret(instanceID) or W.isSecret(kind) then return "secret", "" end
    return "ok", format("type=%s id=%s difficulty=%s max=%s name=%s", tostring(kind), tostring(instanceID),
      tostring(difficultyID), tostring(maxPlayers), tostring(name))
  end },
  { "UnitPosition(player)", function() return call(G("UnitPosition"), "player") end },
  { "GetUnitSpeed(player)", function() return call(G("GetUnitSpeed"), "player") end },
  { "UnitIsAFK(player)", function() return call(G("UnitIsAFK"), "player") end },
  { "GetMoney", function() return call(G("GetMoney")) end },
  { "UnitXP/UnitXPMax", function()
    local a, da = call(G("UnitXP"), "player")
    local _, db = call(G("UnitXPMax"), "player")
    return a, da .. " / " .. db
  end },
  { "C_Reputation.GetNumFactions", function() return call(G("C_Reputation.GetNumFactions")) end },
  { "C_Reputation.GetFactionDataByIndex", function() return exists(G("C_Reputation.GetFactionDataByIndex")) end },
  { "GetFactionInfo (legacy)", function() return exists(G("GetFactionInfo")) end },
  { "Screenshot (not called)", function() return exists(G("Screenshot")) end },
  { "C_AddOnProfiler", function() return exists(G("C_AddOnProfiler")) end },
  { "C_DateAndTime.GetSecondsUntilWeeklyReset", function() return call(G("C_DateAndTime.GetSecondsUntilWeeklyReset")) end },
  { "GetCurrentRegion", function()
    local ok, v = pcall(G("GetCurrentRegion"))
    return ok and "ok" or "error", tostring(v)
  end },
  { "C_Container.GetContainerNumFreeSlots(0)", function() return call(G("C_Container.GetContainerNumFreeSlots"), 0) end },
  { "Item.CreateFromItemID", function() return exists(G("Item.CreateFromItemID")) end },
  { "WOW_PROJECT_ID", function() return "ok", tostring(G("WOW_PROJECT_ID")) end },
  { "C_PlayerInteractionManager", function() return exists(G("C_PlayerInteractionManager")) end },
  { "Enum.PlayerInteractionType (Merchant,MailInfo,Auctioneer,Trainer,TaxiNode,TradePartner)", function()
    local t = G("Enum.PlayerInteractionType")
    if type(t) ~= "table" then return "missing", describe(t) end
    return "ok", format("%s,%s,%s,%s,%s,%s", tostring(t.Merchant), tostring(t.MailInfo), tostring(t.Auctioneer),
      tostring(t.Trainer), tostring(t.TaxiNode), tostring(t.TradePartner))
  end },
  -- Basics (HC-21): rested XP
  { "GetXPExhaustion", function() return call(G("GetXPExhaustion")) end },
}

-- CS-1 (Character Stats): which stat APIs exist on Forever and what they return (types and secretness only), in and
-- out of combat. { label, global name, args... }. Spell schools: 2 holy, 3 fire, 4 nature, 5 frost, 6 shadow, 7 arcane.
local STAT_FUNCS = {
  { "UnitStat(player,1)", "UnitStat", "player", 1 }, { "UnitStat(player,5)", "UnitStat", "player", 5 },
  { "UnitAttackPower", "UnitAttackPower", "player" }, { "UnitRangedAttackPower", "UnitRangedAttackPower", "player" },
  { "UnitDamage", "UnitDamage", "player" }, { "UnitRangedDamage", "UnitRangedDamage", "player" },
  { "UnitAttackSpeed", "UnitAttackSpeed", "player" }, { "UnitAttackBothHands", "UnitAttackBothHands", "player" },
  { "GetCritChance", "GetCritChance" }, { "GetRangedCritChance", "GetRangedCritChance" },
  { "GetSpellCritChance(3)", "GetSpellCritChance", 3 }, { "GetHitModifier", "GetHitModifier" },
  { "GetSpellHitModifier", "GetSpellHitModifier" }, { "GetSpellBonusDamage(3)", "GetSpellBonusDamage", 3 },
  { "GetSpellBonusDamage(6)", "GetSpellBonusDamage", 6 }, { "GetSpellBonusHealing", "GetSpellBonusHealing" },
  { "GetSpellPenetration", "GetSpellPenetration" }, { "UnitSpellHaste", "UnitSpellHaste", "player" },
  { "GetHaste", "GetHaste" }, { "GetExpertise", "GetExpertise" }, { "GetArmorPenetration", "GetArmorPenetration" },
  { "GetManaRegen", "GetManaRegen" }, { "GetHealthRegen", "GetHealthRegen" },
  { "GetManaRegenFromSpirit", "GetManaRegenFromSpirit" }, { "GetHealthRegenFromSpirit", "GetHealthRegenFromSpirit" },
  { "GetMeleeHaste", "GetMeleeHaste" }, { "GetSpellCritChance(2)", "GetSpellCritChance", 2 },
  { "UnitArmor", "UnitArmor", "player" }, { "UnitDefense", "UnitDefense", "player" },
  { "GetDodgeChance", "GetDodgeChance" }, { "GetParryChance", "GetParryChance" }, { "GetBlockChance", "GetBlockChance" },
  { "GetShieldBlock", "GetShieldBlock" }, { "UnitResistance(player,2)", "UnitResistance", "player", 2 },
  { "GetCombatRating(1)", "GetCombatRating", 1 }, { "GetCombatRatingBonus(1)", "GetCombatRatingBonus", 1 },
  { "GetAverageItemLevel", "GetAverageItemLevel" }, { "GetInventoryItemDurability(1)", "GetInventoryItemDurability", 1 },
  { "UnitHealthMax", "UnitHealthMax", "player" }, { "UnitPowerMax", "UnitPowerMax", "player" },
  { "GetUnitSpeed", "GetUnitSpeed", "player" },
}
for _, s in ipairs(STAT_FUNCS) do
  local name, args = s[2], { select(3, unpack(s)) }
  FUNCS[#FUNCS + 1] = { "CS-1 " .. s[1], function() return call(G(name), unpack(args)) end }
end

-- CS-8 (Character Stats): UnitDefense and UnitAttackBothHands are absent (run 3). Do the skill lines list weapon skills
-- and Defence? Records the headers with their visible line counts (client strings, not personal) and Defence's
-- rank types; a collapsed header hides its lines, and the probe never expands one (that changes the UI).
FUNCS[#FUNCS + 1] = { "CS-8 skill lines", function()
  local num, info = G("GetNumSkillLines"), G("GetSkillLineInfo")
  if type(num) ~= "function" or type(info) ~= "function" then
    return "missing", format("GetNumSkillLines=%s GetSkillLineInfo=%s", describe(num), describe(info))
  end
  local ok, n = pcall(num)
  if not ok then return "error", tostring(n):sub(1, 120) end
  if W.isSecret(n) then return "secret", "count" end
  local parts, defence, header, count = {}, "not listed", nil, 0
  local function close() if header then parts[#parts + 1] = format("%s(%d)", header, count) end end
  for i = 1, math.min(tonumber(n) or 0, 80) do
    local okI, name, isHeader, _, rank, _, _, maxRank = pcall(info, i)
    if okI and type(name) == "string" and not W.isSecret(name) then
      if isHeader then
        close(); header, count = name, 0
      else
        count = count + 1
        if name == (G("DEFENSE") or "Defense") then defence = describe(rank) .. "/" .. describe(maxRank) end
      end
    end
  end
  close()
  return "ok", format("n=%s defence=%s %s", tostring(n), defence, table.concat(parts, ",")):sub(1, 240)
end }

-- HC-34 (pickers for player-made readings): can an item in the bags be counted, is there a faction list with
-- standings, and what does the cursor carry when the player holds an item? Shapes and types only, never names or
-- amounts. To probe the cursor: pick an item up from a bag, then /hc diag probes while holding it.
FUNCS[#FUNCS + 1] = { "HC-34 GetItemCount", function()
  local fn = G("C_Item.GetItemCount") or G("GetItemCount")
  if type(fn) ~= "function" then return "missing", "C_Item.GetItemCount and GetItemCount" end
  local which = G("C_Item.GetItemCount") and "C_Item" or "global"
  local s1, d1 = call(fn, 6948)                      -- Hearthstone: every character has one
  local s2, d2 = call(fn, 6948, true)                -- with the bank
  return s1, format("%s plain=%s bank=%s/%s", which, tostring(d1), tostring(s2), tostring(d2))
end }
FUNCS[#FUNCS + 1] = { "HC-34 faction list", function()
  local num, byIndex, byId = G("C_Reputation.GetNumFactions"), G("C_Reputation.GetFactionDataByIndex"), G("C_Reputation.GetFactionDataByID")
  local legacy = format("legacy GetNumFactions=%s GetFactionInfo=%s", describe(G("GetNumFactions")), describe(G("GetFactionInfo")))
  if type(num) ~= "function" or type(byIndex) ~= "function" then
    return "missing", format("C_Reputation: num=%s byIndex=%s byID=%s; %s", describe(num), describe(byIndex), describe(byId), legacy)
  end
  local ok, n = pcall(num)
  if not ok then return "error", tostring(n):sub(1, 120) end
  if W.isSecret(n) then return "secret", "count" end
  -- the field names and types of the first faction that is not a header (API field names, nothing personal)
  local fields = "no entry"
  for i = 1, math.min(tonumber(n) or 0, 40) do
    local okI, d = pcall(byIndex, i)
    if okI and type(d) == "table" and not d.isHeader then
      local keys = {}
      for k, v in pairs(d) do if type(k) == "string" then keys[#keys + 1] = k .. ":" .. describe(v) end end
      table.sort(keys)
      fields = table.concat(keys, " ")
      break
    end
  end
  return "ok", format("n=%s byID=%s; %s; %s", tostring(n), describe(byId), legacy, fields):sub(1, 400)
end }
FUNCS[#FUNCS + 1] = { "HC-34 cursor", function()
  local fn = G("GetCursorInfo")
  if type(fn) ~= "function" then return "missing", "GetCursorInfo" end
  local r = { pcall(fn) }
  if not r[1] then return "error", tostring(r[2]):sub(1, 120) end
  -- the kind is a client word ("item", "spell", "money"...): kept; the rest by type only
  local kind = r[2]
  local parts = {}
  for i = 3, math.min(#r, 6) do parts[#parts + 1] = describe(r[i]) end
  local kindText = (type(kind) == "string" and not W.isSecret(kind)) and kind or describe(kind)
  return "ok", format("kind=%s rest=%s ClearCursor=%s", kindText, table.concat(parts, ","), describe(G("ClearCursor")))
end }

-- CS-8 (b), the user's choice 2026-11-19: Forever has no skill-line API. Do its combat ratings carry weapon skill
-- or Defence (the TBC-era CR_* indices), and does any global or C_ namespace have a skill function? Ratings: the
-- indices that read non-zero, by number, and the CR_* constants the client defines; never the values themselves.
local RATING_NAMES = { "CR_WEAPON_SKILL", "CR_DEFENSE_SKILL", "CR_DODGE", "CR_PARRY", "CR_BLOCK", "CR_HIT_MELEE",
  "CR_CRIT_MELEE", "CR_WEAPON_SKILL_RANGED", "CR_WEAPON_SKILL_MAINHAND", "CR_WEAPON_SKILL_OFFHAND", "CR_EXPERTISE" }
FUNCS[#FUNCS + 1] = { "CS-8 ratings", function()
  local rating, bonus = G("GetCombatRating"), G("GetCombatRatingBonus")
  if type(rating) ~= "function" then return "missing", "GetCombatRating" end
  local consts = {}
  for _, name in ipairs(RATING_NAMES) do
    local v = G(name)
    consts[#consts + 1] = name:sub(4) .. "=" .. (type(v) == "number" and tostring(v) or describe(v))
  end
  local nonzero = {}
  for i = 1, 32 do
    local ok, v = pcall(rating, i)
    local okB, b = false, nil
    if type(bonus) == "function" then okB, b = pcall(bonus, i) end
    local hit = (ok and type(v) == "number" and not W.isSecret(v) and v ~= 0)
      or (okB and type(b) == "number" and not W.isSecret(b) and b ~= 0)
    if hit then nonzero[#nonzero + 1] = tostring(i) end
  end
  return "ok", format("nonzero=[%s] %s", table.concat(nonzero, ","), table.concat(consts, " ")):sub(1, 400)
end }
local skillFuncs                                  -- the scan of _G runs once per session (tens of thousands of keys)
FUNCS[#FUNCS + 1] = { "CS-8 skill functions", function()
  if not skillFuncs then
    local found = {}
    local function wanted(name) return name:find("[Ss]kill") or name:find("Defen[cs]e") end
    for k, v in pairs(_G) do
      if type(k) == "string" then
        if type(v) == "function" and wanted(k) then
          found[#found + 1] = k
        elseif type(v) == "table" and k:sub(1, 2) == "C_" then
          for fk, fv in pairs(v) do
            if type(fk) == "string" and type(fv) == "function" and wanted(fk) then found[#found + 1] = k .. "." .. fk end
          end
        end
      end
    end
    table.sort(found)
    skillFuncs = format("%d: %s", #found, table.concat(found, " ")):sub(1, 600)
  end
  return "ok", skillFuncs
end }

-- CS-16 (the user, 2026-11-25): does the game already count school-specific gear, buffs and talents, or must
-- Character Stats read them? Per school (2 holy .. 7 arcane): how many of the six values differ (never the values).
-- A character with "+shadow damage" gear or a school crit talent answers it: 1 distinct means the game ignores the
-- school. Then: which talent calls exist (the fallback for what the game leaves out), and which other stat addons
-- are loaded with something an addon could read (the user's idea: offer their values on tiles).
local function schoolSpread(fnName)
  local fn = G(fnName)
  if type(fn) ~= "function" then return "missing", "not a function" end
  local seen, distinct, n = {}, 0, 0
  for s = 2, 7 do
    local ok, v = pcall(fn, s)
    if not ok then return "error", tostring(v):sub(1, 120) end
    if W.isSecret(v) then return "ok", "secret" end
    if type(v) == "number" then
      n = n + 1
      if not seen[v] then seen[v] = true; distinct = distinct + 1 end
    end
  end
  local bare = "n/a"
  local okB, b = pcall(fn)
  if okB and not W.isSecret(b) and type(b) == "number" then bare = seen[b] and "one of them" or "none of them" end
  return "ok", format("%d numbers, %d distinct; no argument: %s", n, distinct, bare)
end
FUNCS[#FUNCS + 1] = { "CS-16 schools: spell damage", function() return schoolSpread("GetSpellBonusDamage") end }
FUNCS[#FUNCS + 1] = { "CS-16 schools: spell crit", function() return schoolSpread("GetSpellCritChance") end }
FUNCS[#FUNCS + 1] = { "CS-16 talent calls", function()
  local out = {}
  for _, name in ipairs({ "GetNumTalentTabs", "GetNumTalents", "GetTalentInfo", "C_SpecializationInfo.GetTalentInfo",
    "C_ClassTalents", "C_Traits", "C_Spell.GetSpellPowerCost", "GetSpellPowerCost" }) do
    out[#out + 1] = name .. "=" .. describe(G(name))
  end
  return "ok", table.concat(out, ",")
end }
-- CS-18 (the user, 2026-11-25: Blessing of Wisdom didn't move Mana regen): Character Stats adds flat mana-per-5
-- buffs by spell id. How many helpful auras you have, which of them carry a `points` amount (types only), and the
-- spell ids of those whose name has "Wisdom" or "Mana Spring" in it (public spell ids, no amounts).
FUNCS[#FUNCS + 1] = { "CS-18 mana per 5 auras", function()
  local get = G("C_UnitAuras.GetAuraDataByIndex")
  if type(get) ~= "function" then return "missing", "C_UnitAuras.GetAuraDataByIndex" end
  local n, withPoints, ids = 0, 0, {}
  for i = 1, 40 do
    local ok, d = pcall(get, "player", i, "HELPFUL")
    if not ok then return "error", tostring(d):sub(1, 120) end
    if d == nil then break end
    if W.isSecret(d) or type(d) ~= "table" then return "ok", "secret" end
    n = n + 1
    if type(d.points) == "table" and d.points[1] ~= nil then withPoints = withPoints + 1 end
    local name, id = d.name, d.spellId
    if type(name) == "string" and not W.isSecret(name) and not W.isSecret(id)
        and (name:find("Wisdom", 1, true) or name:find("Mana Spring", 1, true)) then
      ids[#ids + 1] = tostring(id) .. ":points=" .. describe(type(d.points) == "table" and d.points[1] or nil)
    end
  end
  return "ok", format("%d auras, %d with points; %s", n, withPoints, #ids > 0 and table.concat(ids, ",") or "no Wisdom or Mana Spring")
end }
-- CS-16 / CS-18, for reports from testers (the user, 2026-11-25): what makes the school and mana-per-5 answers
-- readable without asking. The names of the stats on what the character wears (the game's own constants, such as
-- ITEM_MOD_POWER_REGEN0_SHORT or a school's spell power: names only, never amounts or items): a school-specific or
-- "mana per 5" name there says this character can answer those questions.
FUNCS[#FUNCS + 1] = { "CS-16 item stat names", function()
  local stats = G("C_Item.GetItemStats") or G("GetItemStats")
  local link = G("GetInventoryItemLink")
  if type(stats) ~= "function" or type(link) ~= "function" then
    return "missing", "GetItemStats=" .. describe(stats) .. ",GetInventoryItemLink=" .. describe(link)
  end
  local seen, names, worn = {}, {}, 0
  for slot = 1, 18 do
    local okL, l = pcall(link, "player", slot)
    if okL and type(l) == "string" and not W.isSecret(l) then
      worn = worn + 1
      local okS, t = pcall(stats, l)
      if okS and type(t) == "table" then
        for k in pairs(t) do
          if type(k) == "string" and not seen[k] then seen[k] = true; names[#names + 1] = k end
        end
      end
    end
  end
  table.sort(names)
  return "ok", format("%d items; %s", worn, #names > 0 and table.concat(names, ","):sub(1, 600) or "no stat names")
end }
-- The talent calls that exist here (CS-16 talent calls: the classic ones are gone): the function names of the two
-- namespaces, and the shape of one talent entry (field names and types, no values), for a talent table if one is
-- ever built.
FUNCS[#FUNCS + 1] = { "CS-16 talent API shape", function()
  local out = {}
  for _, nsName in ipairs({ "C_SpecializationInfo", "C_ClassTalents" }) do
    local t = G(nsName)
    local fns = {}
    if type(t) == "table" then
      for k, v in pairs(t) do if type(k) == "string" and type(v) == "function" then fns[#fns + 1] = k end end
    end
    table.sort(fns)
    out[#out + 1] = nsName .. "{" .. table.concat(fns, ",") .. "}"
  end
  local get = G("C_SpecializationInfo.GetTalentInfo")
  if type(get) == "function" then
    local ok, d = pcall(get, { tier = 1, column = 1 })
    if not ok then
      out[#out + 1] = "GetTalentInfo{tier,column}: error " .. tostring(d):sub(1, 80)
    elseif type(d) == "table" then
      local fields = {}
      for k, v in pairs(d) do fields[#fields + 1] = tostring(k) .. ":" .. describe(v) end
      table.sort(fields)
      out[#out + 1] = "entry{" .. table.concat(fields, ",") .. "}"
    else
      out[#out + 1] = "GetTalentInfo{tier,column}: " .. describe(d)
    end
  end
  return "ok", table.concat(out, " "):sub(1, 900)
end }
FUNCS[#FUNCS + 1] = { "CS-16 other stat addons", function()
  local out = {}
  -- (public addon names and whether a global of theirs is there; nothing about the player)
  for _, g in ipairs({ "ECSLoader", "CharacterStatsAddon", "DejaClassicStats", "SinStats", "ForeverExpandedStats" }) do
    if G(g) ~= nil then out[#out + 1] = g .. "=" .. describe(G(g)) end
  end
  return "ok", #out > 0 and table.concat(out, ",") or "none"
end }

-- CS-8 (b), second step (2026-11-19 files): the scan found a C_SkillInfo namespace (GetNumSkillLines, Expand and
-- CollapseSkillHeader, ...), which run 3's global-only check missed. Its function names in full, then the skill
-- lines it lists: the shape of one entry (field names and types), headers with their line counts, Defense's rank
-- types. Client strings and types only; it never expands a header (that changes the UI).
FUNCS[#FUNCS + 1] = { "CS-8 C_SkillInfo", function()
  local ns2 = G("C_SkillInfo")
  if type(ns2) ~= "table" then return "missing", "C_SkillInfo" end
  local names = {}
  for k, v in pairs(ns2) do if type(k) == "string" and type(v) == "function" then names[#names + 1] = k end end
  table.sort(names)
  local out = { "fns=" .. table.concat(names, ",") }
  local num = ns2.GetNumSkillLines
  local info = ns2.GetSkillLineInfo or ns2.GetSkillLineInfoByIndex or ns2.GetSkillLineDataByIndex
  if type(num) ~= "function" or type(info) ~= "function" then
    out[#out + 1] = "no count or no per-line call"
    return "ok", table.concat(out, " "):sub(1, 900)
  end
  local ok, n = pcall(num)
  if not ok then return "error", tostring(n):sub(1, 120) end
  if W.isSecret(n) then return "secret", "count" end
  out[#out + 1] = "n=" .. tostring(n)
  local shape, header, count, defence = nil, nil, 0, "not listed"
  local parts = {}
  -- (2026-12-17, the character sheet listed a profession twice) how many lines name a listed line as their parent,
  -- and how many share their name with an earlier line: counts only
  local ids, parents, lineNames, twice = {}, {}, {}, 0
  local function close() if header then parts[#parts + 1] = format("%s(%d)", header, count) end end
  for i = 1, math.min(tonumber(n) or 0, 80) do
    local r = { pcall(info, i) }
    if r[1] then
      local name, isHeader, rank, maxRank
      if type(r[2]) == "table" then
        local d = r[2]
        if not shape then
          local keys = {}
          for k, v in pairs(d) do if type(k) == "string" then keys[#keys + 1] = k .. ":" .. describe(v) end end
          table.sort(keys)
          shape = "table{" .. table.concat(keys, " ") .. "}"
        end
        name, isHeader = d.skillName or d.name, d.isHeader or d.header
        rank, maxRank = d.skillRank or d.rank, d.skillMaxRank or d.maxRank
      else
        if not shape then
          local t = {}
          for k = 2, math.min(#r, 12) do t[#t + 1] = describe(r[k]) end
          shape = "returns{" .. table.concat(t, ",") .. "}"
        end
        name, isHeader, rank, maxRank = r[2], r[3], r[5], r[8]
      end
      if type(name) == "string" and not W.isSecret(name) then
        if isHeader then
          close(); header, count = name, 0
        else
          count = count + 1
          if name == (G("DEFENSE") or "Defense") then defence = describe(rank) .. "/" .. describe(maxRank) end
          if lineNames[name] then twice = twice + 1 end
          lineNames[name] = true
          local d = type(r[2]) == "table" and r[2] or nil
          local id, parent = d and d.skillID, d and d.parentSkillLineID
          if type(id) == "number" and not W.isSecret(id) then ids[id] = true end
          if type(parent) == "number" and not W.isSecret(parent) and parent > 0 then parents[#parents + 1] = parent end
        end
      end
    end
  end
  close()
  local linked = 0
  for _, parent in ipairs(parents) do if ids[parent] then linked = linked + 1 end end
  out[#out + 1] = format("linked=%d twice=%d", linked, twice)
  out[#out + 1] = "shape=" .. tostring(shape)
  out[#out + 1] = "defence=" .. defence
  out[#out + 1] = table.concat(parts, ",")
  return "ok", table.concat(out, " "):sub(1, 900)
end }

-- CS-9: can a stat that is secret in combat be shown by handing it unchanged to a font string or a status bar
-- (DESIGN §3.3)? Tried on a hidden frame, never shown. Out of combat the values aren't secret and it says so; the
-- automatic run in the first fight of each login answers it. Whether it *draws* (or taints) is for BugGrabber and
-- the eye: this records only whether each call raised an error and what GetText gives back.
local passFrame
FUNCS[#FUNCS + 1] = { "CS-9 pass-through", function()
  local ap, crit = G("UnitAttackPower"), G("GetCritChance")
  if type(ap) ~= "function" and type(crit) ~= "function" then return "missing", "UnitAttackPower and GetCritChance" end
  local v
  if type(ap) == "function" then
    local ok, base = pcall(ap, "player")
    if ok and W.isSecret(base) then v = base end
  end
  if v == nil and type(crit) == "function" then
    local ok, c = pcall(crit)
    if ok and W.isSecret(c) then v = c end
  end
  if v == nil then return "ok", "not secret now (out of combat?)" end
  if not passFrame then
    passFrame = CreateFrame("Frame", nil, UIParent)
    passFrame:Hide()
    passFrame.fs = passFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    passFrame.bar = CreateFrame("StatusBar", nil, passFrame)
  end
  local fs, bar = passFrame.fs, passFrame.bar
  local parts = {}
  local function try(label, fn, ...)
    local ok, err = pcall(fn, ...)
    parts[#parts + 1] = label .. "=" .. (ok and "ok" or ("error:" .. tostring(err):sub(1, 60)))
  end
  try("SetText", fs.SetText, fs, v)
  local okT, text = pcall(fs.GetText, fs)
  parts[#parts + 1] = "GetText=" .. (okT and describe(text) or "error")
  try("SetFormattedText", fs.SetFormattedText, fs, "%d", v)
  try("SetMinMaxValues", bar.SetMinMaxValues, bar, 0, 100000)
  try("SetValue", bar.SetValue, bar, v)
  return "ok", table.concat(parts, " ")
end }

-- CS-15 (the user, 2026-11-30 and 2026-12-03): readings against your target (Character Stats, branch
-- target-readings) read the target's level, classification, boss flag and player flag, in combat too. The docs mark
-- none of them secret; this says whether they are. It also asks the focus (does /focus work on Forever?) and the
-- target's and focus's targets. Runs with the others: at load and 2 s into the first fight of each login (the
-- answer that counts). Types and the classification word only: never a name or a level.
FUNCS[#FUNCS + 1] = { "CS-15 target calls", function()
  local exists_ = G("UnitExists")
  local parts = {}
  local okC, c = pcall(W.inCombat)
  parts[#parts + 1] = "combat=" .. ((okC and c) and "in" or "out")
  for _, unit in ipairs({ "target", "targettarget", "focus", "focustarget" }) do
    local okE, e = pcall(exists_ or function() return nil end, unit)
    if not okE or W.isSecret(e) or not e then
      parts[#parts + 1] = unit .. "=" .. ((okE and W.isSecret(e)) and "secret" or "none")
    else
      local function d(name, ...)
        local fn = G(name)
        if type(fn) ~= "function" then return "missing" end
        local ok, v = pcall(fn, ...)
        if not ok then return "error" end
        return describe(v)
      end
      local cls = "?"
      local okL, word = pcall(G("UnitClassification") or function() return nil end, unit)
      if okL and type(word) == "string" and not W.isSecret(word) then cls = word end
      parts[#parts + 1] = format("%s:level=%s,class=%s(%s),boss=%s,player=%s,attack=%s", unit, d("UnitLevel", unit),
        d("UnitClassification", unit), cls, d("UnitIsBossMob", unit), d("UnitIsPlayer", unit),
        d("UnitCanAttack", "player", unit))
    end
  end
  parts[#parts + 1] = "armorFn=" .. describe(G("C_PaperDollInfo.GetArmorEffectiveness"))
  return "ok", table.concat(parts, " ")
end }

--- A plain number from fn(...), or nil and why ("missing", "error", "secret", "nil").
local function plainNum(fn, ...)
  if type(fn) ~= "function" then return nil, "missing" end
  local ok, v = pcall(fn, ...)
  if not ok then return nil, "error" end
  if W.isSecret(v) then return nil, "secret" end
  if type(v) ~= "number" then return nil, "nil" end
  return v
end

-- CS-15: does the game's armor formula (C_PaperDollInfo.GetArmorEffectiveness) match Classic's, armor / (armor +
-- 400 + 85 x attacker level), or TBC's above 59 (467.5 x level - 22167.5), for attackers of your level to +3? And
-- does its "against your target" figure equal the one for your target's level (a skull as +3)? Match counts and the
-- largest gap in percentage points only. Out of combat (armor is secret in a fight).
FUNCS[#FUNCS + 1] = { "CS-15 armor formula", function()
  local P_ = G("C_PaperDollInfo")
  local eff = type(P_) == "table" and P_.GetArmorEffectiveness or nil
  if type(eff) ~= "function" then return "missing", "C_PaperDollInfo.GetArmorEffectiveness" end
  local unitArmor = G("UnitArmor")
  if type(unitArmor) ~= "function" then return "missing", "UnitArmor" end
  local okA, _, armor = pcall(unitArmor, "player")
  if not okA then return "error", "UnitArmor" end
  if W.isSecret(armor) then return "ok", "armor secret now (in combat?)" end
  local L, why = plainNum(G("UnitLevel"), "player")
  if type(armor) ~= "number" or armor <= 0 or not L then return "ok", "no armor or level (" .. tostring(why) .. ")" end
  local classic, tbc, gap, got = 0, 0, 0, 0
  for dl = 0, 3 do
    local lvl = L + dl
    local e = plainNum(eff, armor, lvl)
    if e then
      got = got + 1
      local c = armor / (armor + 400 + 85 * lvl)
      if math.abs(e - c) < 0.0005 then classic = classic + 1 end
      if lvl > 59 then
        local t = armor / (armor + 467.5 * lvl - 22167.5)
        if math.abs(e - t) < 0.0005 then tbc = tbc + 1 end
      end
      if math.abs(e - c) > gap then gap = math.abs(e - c) end
    end
  end
  local tgt = "none"
  local vs = P_.GetArmorEffectivenessAgainstTarget
  local okT, et = pcall(vs or function() return nil end, armor)
  if not okT then tgt = "error"
  elseif W.isSecret(et) then tgt = "secret"
  elseif type(et) == "number" then
    local tl = plainNum(G("UnitLevel"), "target")
    if not tl then tgt = "target level unknown"
    else
      if tl <= 0 then tl = L + 3 end
      local e2 = plainNum(eff, armor, tl)
      tgt = (e2 and math.abs(e2 - et) < 0.0005) and "same as by level" or "differs from by level"
    end
  end
  return "ok", format("levels=%d/4 classic=%d tbc=%d maxGap=%.2fpp vsTarget=%s", got, classic, tbc, gap * 100, tgt)
end }

-- CS-15: Blizzard's pane reads Defense with UnitDefenseSkill; Character Stats with the skill line (C_SkillInfo, id 95).
-- Do they agree? Out of combat.
FUNCS[#FUNCS + 1] = { "CS-15 defense two ways", function()
  local uds = G("UnitDefenseSkill")
  if type(uds) ~= "function" then return "missing", "UnitDefenseSkill" end
  local ok, base, mod = pcall(uds, "player")
  if not ok then return "error", "UnitDefenseSkill" end
  if W.isSecret(base) or W.isSecret(mod) then return "ok", "secret now (in combat?)" end
  local S = G("C_SkillInfo")
  local byID = type(S) == "table" and S.GetSkillLineInfoByID or nil
  if type(byID) ~= "function" then return "missing", "C_SkillInfo.GetSkillLineInfoByID" end
  local okS, line = pcall(byID, 95)
  if not okS or type(line) ~= "table" then return "ok", "no Defense line" end
  if W.isSecret(line.rank) or W.isSecret(line.modifier) then return "ok", "skill line secret now" end
  local a = (tonumber(base) or 0) + (tonumber(mod) or 0)
  local b = (tonumber(line.rank) or 0) + (tonumber(line.modifier) or 0)
  return "ok", a == b and "same" or format("differs by %d", a - b)
end }

-- FM-16: own-character mail. Farmer reads the sender of the mail whose money is taken and the amount on the send
-- form when SendMail is called. Existence only (the mailbox needn't be open).
FUNCS[#FUNCS + 1] = { "FM-16 mail API", function()
  local names = { "GetInboxHeaderInfo", "SendMail", "GetSendMailMoney", "GetSendMailPrice", "TakeInboxMoney" }
  local parts, missing = {}, 0
  for _, n in ipairs(names) do
    local d = describe(G(n))
    if d ~= "function" then missing = missing + 1 end
    parts[#parts + 1] = n .. "=" .. d
  end
  return missing == 0 and "ok" or "missing", table.concat(parts, " ")
end }

-- HC-42 (c): Blizzard's Edit Mode exists on Forever (a Questie taint stack, 2026-11-17). Do its callbacks reach an
-- addon? We listen to EventRegistry's "EditMode.Enter" / "EditMode.Exit" and, as a fallback, hook the manager
-- frame's OnShow / OnHide; each fire is counted in HardCountersDiagDB.probes.editMode (saved at once, so opening
-- and closing Edit Mode, then /reload, answers it) and this row is run again. Nothing of ours reacts to it yet.
local editMode   -- P().editMode once the DB is ready
local function editModeFired(kind)
  if not editMode then return end
  editMode[kind] = (editMode[kind] or 0) + 1
  editMode[kind .. "T"] = W.now()
  local okC, c = pcall(W.inCombat)
  if okC and c then editMode.inCombat = (editMode.inCombat or 0) + 1 end
  if ns.RunProbe then pcall(ns.RunProbe, "HC-42 Edit Mode") end
end

local function hookEditMode()
  if not editMode or editMode.hook == "ok" then return end
  local mgr = G("EditModeManagerFrame")
  if type(mgr) ~= "table" or type(mgr.HookScript) ~= "function" then editMode.hook = "no frame"; return end
  local ok, err = pcall(function()
    mgr:HookScript("OnShow", function() editModeFired("show") end)
    mgr:HookScript("OnHide", function() editModeFired("hide") end)
  end)
  editMode.hook = ok and "ok" or ("error:" .. tostring(err):sub(1, 60))
end

local function listenEditMode()
  if not editMode then return end
  local reg = G("EventRegistry")
  if type(reg) ~= "table" or type(reg.RegisterCallback) ~= "function" then
    editMode.reg = "no EventRegistry"
  else
    local owner = {}
    local ok, err = pcall(function()
      reg:RegisterCallback("EditMode.Enter", function() editModeFired("enter") end, owner)
      reg:RegisterCallback("EditMode.Exit", function() editModeFired("exit") end, owner)
    end)
    editMode.reg = ok and "ok" or ("error:" .. tostring(err):sub(1, 60))
  end
  hookEditMode()
end

FUNCS[#FUNCS + 1] = { "HC-42 Edit Mode", function()
  local e = editMode or {}
  local detail = format("EventRegistry=%s EditModeManagerFrame=%s registered=%s hooked=%s enter=%d exit=%d show=%d hide=%d inCombat=%d",
    describe(G("EventRegistry")), describe(G("EditModeManagerFrame")), tostring(e.reg), tostring(e.hook),
    e.enter or 0, e.exit or 0, e.show or 0, e.hide or 0, e.inCombat or 0)
  if e.reg ~= "ok" and e.hook ~= "ok" then return "missing", detail end
  return "ok", detail
end }

-- TR-1 (Traveler, a proposed pack; notes packs/Traveler/docs/DESIGN.md): what the client gives for travel. A sampler
-- reads the position 4 times a second and keeps counts only, in HardCountersDiagDB.probes.travel, summed across
-- loads: never a coordinate, never a name. It answers: does the position move on a taxi; are boats a ride or a
-- loading screen (moving while your own speed is 0); is positionZ a height; which state flags are secret in
-- combat; which spell IDs come right before a jump (blink, hearth); what a 0.25 s poll costs.
local TR_TICK = 0.25
local trv                                          -- P().travel once started
local trLast = { ok = false, gap = false, x = 0, y = 0, z = 0, m = 0, t = 0, carriedT = -1000 }
local trCast = { id = nil, t = -1000 }             -- the latest plain spell ID the player cast
local TR_FLAGS = { "IsMounted", "IsSwimming", "IsSubmerged", "IsFlying", "IsFalling", "UnitOnTaxi", "UnitInVehicle",
  "UnitIsGhost", "GetPlayerFacing" }
local TR_UNIT_ARG = { UnitOnTaxi = true, UnitInVehicle = true, UnitIsGhost = true }
local sqrt = math.sqrt

local function trCount(key, n) trv[key] = (trv[key] or 0) + (n or 1) end

-- One flag: count plain / secret / missing, split by combat. Returns the value when plain.
local function trFlag(name, inCombat)
  local fn = _G[name]
  local f = trv.flags[name]
  if not f then f = {}; trv.flags[name] = f end
  if type(fn) ~= "function" then f.missing = (f.missing or 0) + 1; return nil end
  local ok, v
  if TR_UNIT_ARG[name] then ok, v = pcall(fn, "player") else ok, v = pcall(fn) end
  local key
  if not ok then key = "error"
  elseif W.isSecret(v) then key = inCombat and "secretIn" or "secretOut"
  else key = inCombat and "plainIn" or "plainOut" end
  f[key] = (f[key] or 0) + 1
  if ok and not W.isSecret(v) then return v end
  return nil
end

-- TR-6 (Traveler; agreed 2026-11-22, notes packs/Traveler/docs/DESIGN.md §0.2 a, c, d, §0.3): deaths, spacebar
-- jumps, forms, speed boosts and dungeons. Kept in HardCountersDiagDB.probes.tr6, apart from TR-5's counts (not run
-- yet when this was built). Game IDs (spell, aura, map, instance, form), game speeds, counts and yard buckets only:
-- never a coordinate, never a name (dungeon subzone texts are compared in memory and never saved).
local t6                                           -- P().tr6 once started
local T6_V = 1
local t6Fall = { on = false, t = 0, press = -1000, withPress = false, mounted = false }
local t6Rooms = {}                                 -- [instance ID] = { n = distinct subzone texts, [text] = true }: memory only
local t6LastSub = {}                               -- [instance ID] = the subzone text of the last sample: memory only
local t6InstT = 0                                  -- the time of the last instance sample (speed x time estimate)
local t6Death                                      -- the open death's notes, or nil
local t6Corpse = { d = nil, dSwap = nil, first = nil }
local t6Run = { v = nil }                          -- the latest plain run speed, out of combat
local T6_CAP = 200                                 -- distinct keys per table (casts, auras, speeds)

local function t6Inc(tbl, key, n)
  if tbl[key] == nil then
    tbl._n = (tbl._n or 0) + 1
    if tbl._n > T6_CAP then tbl._over = (tbl._over or 0) + 1; return end
  end
  tbl[key] = (tbl[key] or 0) + (n or 1)
end

local function t6Bucket(yd)
  if yd < 8 then return "<8" elseif yd < 40 then return "8-40" elseif yd < 100 then return "40-100"
  elseif yd < 200 then return "100-200" elseif yd < 400 then return "200-400" elseif yd < 800 then return "400-800"
  elseif yd < 1600 then return "800-1600" end
  return "1600+"
end

local function t6AirBucket(s)
  if s < 0.5 then return "<0.5" elseif s < 1 then return "0.5-1" elseif s < 2 then return "1-2"
  elseif s < 4 then return "2-4" end
  return "4+"
end

local function t6Plain(fn, ...)
  if type(fn) ~= "function" then return nil, "missing" end
  local ok, v = pcall(fn, ...)
  if not ok then return nil, "error" end
  if W.isSecret(v) then return nil, "secret" end
  return v, v == nil and "nil" or type(v)
end

-- The player's helpful aura spell IDs right now, sorted, as text ("" when none). Out of combat only (documented
-- secret when restricted); IDs only.
local function t6Auras()
  local ids = {}
  local get = G("C_UnitAuras.GetAuraDataByIndex")
  if type(get) == "function" then
    for i = 1, 40 do
      local ok, a = pcall(get, "player", i, "HELPFUL")
      if not ok or type(a) ~= "table" then break end
      local id = a.spellId
      if type(id) == "number" and not W.isSecret(id) then ids[#ids + 1] = id end
    end
  else
    local buff = G("UnitBuff")
    if type(buff) ~= "function" then return "noapi" end
    for i = 1, 40 do
      local r = { pcall(buff, "player", i) }
      if not r[1] or r[2] == nil then break end
      local id = r[11]
      if type(id) == "number" and not W.isSecret(id) then ids[#ids + 1] = id end
    end
  end
  table.sort(ids)
  return table.concat(ids, ",", 1, math.min(#ids, 16))
end

-- What the player is doing, in the words of the jump rules: taxi, swim, air (already falling), mounted, ground
local function t6Ctx()
  if t6Plain(_G.UnitOnTaxi, "player") == true then return "taxi" end
  if t6Plain(_G.IsSwimming) == true then return "swim" end
  if t6Plain(_G.IsFalling) == true then return "air" end
  if t6Plain(_G.IsMounted) == true then return "mounted" end
  return "ground"
end

local function t6Note(word)
  if not t6Death or #t6Death >= 24 then return end
  t6Death[#t6Death + 1] = word
end

-- (c) the secure post-hook on the jump key: presses by context; a press from the ground or a mount arms a take-off
local function t6Press()
  if not t6 then return end
  local ctx = t6Ctx()
  t6Inc(t6.presses, ctx)
  if ctx == "ground" or ctx == "mounted" then t6Fall.press = W.time() end
end

-- (c) take-offs and landings from IsFalling, every tick: a take-off within 0.75 s of a press is a jump, else a fall
local function t6Falling(now, falling, taxi, inCombat)
  if taxi then if falling then t6Inc(t6.air, "onTaxi") end return end
  if falling and not t6Fall.on then
    t6Fall.on, t6Fall.t = true, now
    t6Fall.withPress = now - t6Fall.press <= 0.75
    t6Fall.mounted = t6Plain(_G.IsMounted) == true
    t6Inc(t6.takeoffs, (t6Fall.withPress and "press" or "nopress") .. ":" .. (t6Fall.mounted and "mounted" or "foot"))
  elseif not falling and t6Fall.on then
    t6Fall.on = false
    local dur = now - t6Fall.t
    local kind = t6Fall.withPress and "jump" or "fall"
    t6Inc(t6.air, kind .. ":" .. t6AirBucket(dur))
    t6.airMax[kind] = math.max(t6.airMax[kind] or 0, dur)
    -- a long fall: which auras were up (Slow Fall, Levitate make it a float)
    if dur >= 2 and not inCombat then
      local auras = t6Auras()
      t6Inc(t6.longFallAuras, auras ~= "" and auras or "none")
    end
  end
end

-- (d) the shapeshift form, once a second: index, form ID and the form's spell, plain or secret, by combat
local function t6Form(inCombat)
  local fnF, fnId, fnInfo = _G.GetShapeshiftForm, _G.GetShapeshiftFormID, _G.GetShapeshiftFormInfo
  if type(fnF) ~= "function" and type(fnId) ~= "function" then t6Inc(t6.forms, "missing"); return nil end
  local idx, hi = t6Plain(fnF)
  local id, hid = t6Plain(fnId)
  local spell = "-"
  if type(idx) == "number" and idx > 0 and type(fnInfo) == "function" then
    local ok, _, _, _, sp = pcall(fnInfo, idx)
    spell = ok and (W.isSecret(sp) and "secret" or tostring(sp)) or "error"
  end
  local key = format("idx=%s id=%s spell=%s:%s", idx ~= nil and tostring(idx) or hi, id ~= nil and tostring(id) or hid,
    spell, inCombat and "in" or "out")
  t6Inc(t6.forms, key)
  return id or idx
end

-- (d) the speeds the game gives (out of combat: secret in it), snapshotted every 4 s by state, with the auras up
local function t6Speeds(inCombat, form, snapshot)
  local fn = _G.GetUnitSpeed
  if type(fn) ~= "function" then t6Inc(t6.speedAnswers, "missing"); return end
  local ok, cur, run, flight, swim = pcall(fn, "player")
  if not ok then t6Inc(t6.speedAnswers, "error"); return end
  if W.isSecret(run) or W.isSecret(cur) then t6Inc(t6.speedAnswers, inCombat and "secretIn" or "secretOut"); return end
  t6Inc(t6.speedAnswers, inCombat and "plainIn" or "plainOut")
  if type(run) == "number" then t6Run.v = run end
  if not snapshot or inCombat or type(run) ~= "number" then return end
  local state = t6Ctx()
  if form and form ~= 0 then state = state .. ":form" .. tostring(form) end
  local function num(v) return (type(v) == "number" and not W.isSecret(v)) and v or -1 end
  local key = format("%s run=%.2f flight=%.2f swim=%.2f", state, run, num(flight), num(swim))
  t6Inc(t6.speeds, key)
  if t6.speeds[key] then t6.speedAuras[key] = t6Auras() end
end

-- (d) is an aura readable in combat? the first helpful aura by index, and by spell ID (the last ID seen out of combat)
local t6AuraId
local function t6AuraProbe(inCombat)
  local side = inCombat and "in:" or "out:"
  local get = G("C_UnitAuras.GetAuraDataByIndex")
  if type(get) == "function" then
    local ok, a = pcall(get, "player", 1, "HELPFUL")
    local kind = not ok and "error" or W.isSecret(a) and "secret" or type(a)
    if ok and type(a) == "table" then
      if W.isSecret(a.spellId) then kind = "table:secretId"
      elseif type(a.spellId) == "number" and not inCombat then t6AuraId = a.spellId end
    end
    t6Inc(t6.auraIdx, side .. kind)
  else
    t6Inc(t6.auraIdx, side .. "missing")
  end
  local byId = G("C_UnitAuras.GetPlayerAuraBySpellID")
  if type(byId) ~= "function" then t6Inc(t6.auraById, side .. "missing"); return end
  if not t6AuraId then return end
  local ok, a = pcall(byId, t6AuraId)
  local kind = not ok and "error" or W.isSecret(a) and "secret" or type(a)
  if ok and type(a) == "table" and W.isSecret(a.spellId) then kind = "table:secretId" end
  t6Inc(t6.auraById, side .. kind)
end

-- §0.3: inside an instance, once a second: what answers, per instance ID (subzone text present or not, rooms by
-- distinct texts this session, map, map position, area IDs, UnitPosition), and GetUnitSpeed x time as the estimate
local function t6Instance(now, inCombat)
  local okI, kind = pcall(W.instanceType)
  if not okI or kind == nil or kind == "none" then t6InstT = 0; return end
  local fnI = _G.GetInstanceInfo
  local id = "?"
  if type(fnI) == "function" then
    local ok, _, _, _, _, _, _, _, iid = pcall(fnI)
    if ok and type(iid) == "number" and not W.isSecret(iid) then id = iid end
  end
  local e = t6.inst[id]
  if not e then
    if (t6.inst._n or 0) >= 40 then return end
    t6.inst._n = (t6.inst._n or 0) + 1
    e = { kind = tostring(kind) }
    t6.inst[id] = e
  end
  local function inc(k) e[k] = (e[k] or 0) + 1 end
  inc("ticks")
  if inCombat then inc("fight") end
  local sub = t6Plain(_G.GetSubZoneText)
  if type(sub) == "string" and sub ~= "" then
    inc("named")
    local set = t6Rooms[id]
    if not set then set = { n = 0 }; t6Rooms[id] = set end
    if not set[sub] then set[sub] = true; set.n = set.n + 1 end
    e.rooms = math.max(e.rooms or 0, set.n)
  else
    inc("empty")
  end
  if t6LastSub[id] ~= nil and t6LastSub[id] ~= sub then inc("subChanges") end
  t6LastSub[id] = sub or ""
  local map = t6Plain(G("C_Map.GetBestMapForUnit"), "player")
  if type(map) == "number" then
    inc("map"); e.mapId = map
    local p = t6Plain(G("C_Map.GetPlayerMapPosition"), map, "player")
    if p ~= nil then
      inc("mapPos")
      local ids = t6Plain(G("C_MapExplorationInfo.GetExploredAreaIDsAtPosition"), map, p)
      if type(ids) == "table" and #ids > 0 then inc("areaIds") end
    end
  end
  local fnPos = _G.UnitPosition
  if type(fnPos) == "function" then
    local ok, x = pcall(fnPos, "player")
    if ok and x ~= nil then inc(W.isSecret(x) and "posSecret" or "posPlain") end
  end
  local fn = _G.GetUnitSpeed
  if type(fn) == "function" then
    local ok, cur = pcall(fn, "player")
    if ok and W.isSecret(cur) then inc(inCombat and "speedSecretIn" or "speedSecretOut")
    elseif ok and type(cur) == "number" then
      inc(inCombat and "speedPlainIn" or "speedPlainOut")
      if cur > 0 then
        inc("moving")
        local dt = t6InstT > 0 and math.min(now - t6InstT, 2) or 0
        e.estYd = (e.estYd or 0) + cur * dt
      end
    end
  end
  t6InstT = now
end

-- (a) while a ghost, every second: the corpse position plain, nil or secret; its distance from the player both ways
-- round (UnitPosition's order against the world position's is unproven), kept in memory for the death's notes
local function t6Ghost()
  if t6Plain(_G.UnitIsGhost, "player") ~= true then return end
  local fn = G("C_DeathInfo.GetCorpseMapPosition")
  if type(fn) ~= "function" then t6Inc(t6.corpse, "missing"); return end
  local map = t6Plain(G("C_Map.GetBestMapForUnit"), "player")
  if type(map) ~= "number" then t6Inc(t6.corpse, "nomap"); return end
  local ok, p = pcall(fn, map)
  if not ok then t6Inc(t6.corpse, "error"); return end
  if W.isSecret(p) then t6Inc(t6.corpse, "secret"); return end
  if p == nil then t6Inc(t6.corpse, "nil"); return end
  t6Inc(t6.corpse, "plain")
  local toWorld = G("C_Map.GetWorldPosFromMapPos")
  if type(toWorld) ~= "function" then return end
  local okW, _, wp = pcall(toWorld, map, p)
  if not okW or type(wp) ~= "table" then t6Inc(t6.corpse, "noworld"); return end
  local wx, wy = wp.x, wp.y
  if type(wx) ~= "number" and type(wp.GetXY) == "function" then wx, wy = wp:GetXY() end
  local okP, px, py = pcall(_G.UnitPosition, "player")
  if not okP or type(px) ~= "number" or type(wx) ~= "number" or W.isSecret(px) or W.isSecret(wx) then return end
  local dx, dy, sx, sy = px - wx, py - wy, px - wy, py - wx
  t6Corpse.d, t6Corpse.dSwap = sqrt(dx * dx + dy * dy), sqrt(sx * sx + sy * sy)
  if not t6Corpse.first then t6Corpse.first = math.min(t6Corpse.d, t6Corpse.dSwap) end
end

-- (a) deaths: each event with the ghost flag, in order, for the last five deaths; jumps and loading screens while
-- dead or a ghost are noted in between (yards bucketed)
local DEATH_WORDS = { PLAYER_DEAD = "DEAD", PLAYER_ALIVE = "ALIVE", PLAYER_UNGHOST = "UNGHOST", CONFIRM_XP_LOSS = "XPLOSS",
  AREA_SPIRIT_HEALER_IN_RANGE = "SH_IN", AREA_SPIRIT_HEALER_OUT_OF_RANGE = "SH_OUT", CORPSE_IN_RANGE = "C_IN",
  CORPSE_OUT_OF_RANGE = "C_OUT", RESURRECT_REQUEST = "RES", LOADING_SCREEN_ENABLED = "LOAD" }
local function t6DeathEvent(event)
  if not t6 then return end
  local word = DEATH_WORDS[event]
  if not word then return end
  if word == "LOAD" then t6Note(word); return end
  local g = t6Plain(_G.UnitIsGhost, "player")
  local tag = word .. ":g" .. (g == true and "1" or g == false and "0" or "?")
  if word == "DEAD" then
    t6Death = { tag }
    t6Corpse.d, t6Corpse.dSwap, t6Corpse.first = nil, nil, nil
    return
  end
  if not t6Death then t6Inc(t6.deathStray, tag); return end
  t6Note(tag)
  if word == "UNGHOST" or (word == "ALIVE" and g == false) then
    if t6Corpse.d then
      t6Note("corpse=" .. t6Bucket(t6Corpse.d) .. "/" .. t6Bucket(t6Corpse.dSwap) .. " first=" .. t6Bucket(t6Corpse.first))
    end
    local list = t6.deaths
    list[#list + 1] = table.concat(t6Death, " ")
    while #list > 5 do table.remove(list, 1) end
    t6Death = nil
  end
end

-- (d) a plain cast: counted by spell ID; half a second later (out of combat) whether it changed the run speed and
-- left an aura of its ID (the boost and form lists come from these)
local function t6Cast(spellID, inCombat)
  if not t6 then return end
  t6Inc(inCombat and t6.castsIn or t6.casts, spellID)
  local before = t6Run.v
  if not W.after then return end
  W.after(0.5, function()
    local byId = G("C_UnitAuras.GetPlayerAuraBySpellID")
    local okC, c = pcall(W.inCombat)
    local nowIn = okC and c or false
    if type(byId) == "function" then
      local ok, a = pcall(byId, spellID)
      local kind = not ok and "error" or W.isSecret(a) and "secret" or type(a)
      t6Inc(t6.castAura, (nowIn and "in:" or "out:") .. kind)
      if kind == "table" then t6Inc(t6.castWithAura, spellID) end
    end
    if nowIn then return end
    local fn = _G.GetUnitSpeed
    local ok, _, run = pcall(fn, "player")
    if ok and type(run) == "number" and not W.isSecret(run) and type(before) == "number" and math.abs(run - before) > 0.05 then
      t6.speedCasts[spellID] = format("%.2f>%.2f", before, run)
    end
  end)
end

local function t6ZoneEvent()
  if not t6 then return end
  local okI, kind = pcall(W.instanceType)
  if okI and kind ~= nil and kind ~= "none" then t6Inc(t6.zoneEventsInside, tostring(kind)) end
end

local t6Ticks = 0
local function t6Tick(now, inCombat, falling, taxi)
  if not t6 then return end
  t6Ticks = t6Ticks + 1
  t6Falling(now, falling, taxi, inCombat)
  if t6Ticks % 4 ~= 0 then return end
  local form = t6Form(inCombat)
  t6Speeds(inCombat, form, t6Ticks % 16 == 0)
  if t6Ticks % 16 == 0 then t6AuraProbe(inCombat) end
  t6Instance(now, inCombat)
  t6Ghost()
end

local function startTr6(p)
  if type(p.tr6) ~= "table" or p.tr6.v ~= T6_V then p.tr6 = { v = T6_V } end
  t6 = p.tr6
  for _, k in ipairs({ "presses", "takeoffs", "air", "airMax", "longFallAuras", "forms", "speedAnswers", "speeds",
    "speedAuras", "auraIdx", "auraById", "inst", "corpse", "deaths", "deathStray", "casts", "castsIn", "castAura",
    "castWithAura", "speedCasts", "zoneEventsInside" }) do
    t6[k] = type(t6[k]) == "table" and t6[k] or {}
  end
  t6Fall.on, t6Death, t6InstT = false, nil, 0
  -- (c) the jump key: does the function exist, and does a secure post-hook take (this load's answer)
  if type(_G.JumpOrAscendStart) ~= "function" then t6.hook = "missing"
  elseif type(_G.hooksecurefunc) ~= "function" then t6.hook = "no hooksecurefunc"
  else
    local ok, err = pcall(_G.hooksecurefunc, "JumpOrAscendStart", function() pcall(t6Press) end)
    t6.hook = ok and "ok" or ("error:" .. tostring(err):sub(1, 60))
  end
end

-- TR-5: what the player was doing at a jump (flags read only then: jumps are rare)
local function trJumpCtx(inCombat)
  if inCombat then return "combat" end
  local fnM, fnS = _G.IsMounted, _G.IsSwimming
  local okM, mounted = false, nil
  if type(fnM) == "function" then okM, mounted = pcall(fnM) end
  if okM and mounted == true then return "mounted" end
  local okS, swim = false, nil
  if type(fnS) == "function" then okS, swim = pcall(fnS) end
  if okS and swim == true then return "swimming" end
  return "foot"
end

-- A jump: counted by kind and by context; the plain spell cast in the 5 s before it, if any (a hearth's cast ends
-- just before its loading screen; TR-1's 2 s window linked none)
local function trJump(kind, inCombat, yd)
  trCount("jump_" .. kind)
  if t6Death then t6Note("J:" .. kind .. ":" .. (yd and t6Bucket(yd) or "-")) end   -- TR-6: the release jump
  local ctx = kind .. ":" .. trJumpCtx(inCombat)
  trv.jumpCtx[ctx] = (trv.jumpCtx[ctx] or 0) + 1
  if trCast.id and W.time() - trCast.t <= 5 then
    local key = kind .. ":" .. tostring(trCast.id)
    trv.jumpSpells[key] = (trv.jumpSpells[key] or 0) + 1
  end
end

-- TR-5 (a): which numbers name a continent: UnitPosition's 4th value against GetInstanceInfo's instance ID
local function trMapIds(m)
  local fn = _G.GetInstanceInfo
  local inst = "?"
  if type(fn) == "function" then
    local ok, _, _, _, _, _, _, _, id = pcall(fn)
    if ok and type(id) == "number" and not W.isSecret(id) then inst = tostring(id) end
  end
  local key = "pos4=" .. tostring(m) .. " instance=" .. inst
  trv.mapIds[key] = (trv.mapIds[key] or 0) + 1
end

local trTicks = 0
local function travelTick()
  if not trv then return end
  local t0 = W.ms()
  trTicks = trTicks + 1
  local now = W.time()
  local okC, inCombat = pcall(W.inCombat)
  inCombat = okC and inCombat or false
  -- the flags once a second (every 4th tick); taxi and falling every tick (they decide this tick's numbers)
  if trTicks % 4 == 0 then
    for i = 1, #TR_FLAGS do trFlag(TR_FLAGS[i], inCombat) end
  end
  local fnTaxi, fnFall = _G.UnitOnTaxi, _G.IsFalling
  local okT, taxi = false, nil
  if type(fnTaxi) == "function" then okT, taxi = pcall(fnTaxi, "player") end
  taxi = okT and not W.isSecret(taxi) and taxi or false
  local okF, falling = false, nil
  if type(fnFall) == "function" then okF, falling = pcall(fnFall) end
  falling = okF and not W.isSecret(falling) and falling or false
  local okT6 = pcall(t6Tick, now, inCombat, falling, taxi)
  if not okT6 then trCount("t6errors") end
  local fnPos = _G.UnitPosition
  if type(fnPos) ~= "function" then trCount("posMissing"); trLast.ok = false; return end
  local okP, x, y, z, m = pcall(fnPos, "player")
  if not okP then trCount("posError"); trLast.ok = false; return end
  if W.isSecret(x) or W.isSecret(y) or W.isSecret(m) then
    trCount(inCombat and "posSecretIn" or "posSecretOut"); trLast.ok = false; return
  end
  -- (TR-5 a) a nil read (a loading screen) keeps the last good position: the next read is compared across the gap
  if type(x) ~= "number" or type(y) ~= "number" then trCount("posNil"); trLast.gap = true; return end
  trCount(inCombat and "posPlainIn" or "posPlainOut")
  if type(z) == "number" and not W.isSecret(z) then
    if z == 0 then trCount("zZero") else trCount("zNonZero") end
    if falling and trLast.ok and z ~= trLast.z then trCount("zMovesFalling") end
  end
  if trLast.ok then
    local dt = now - trLast.t
    if m ~= trLast.m then
      trCount("mapChange")
      if now - trLast.carriedT <= 10 then trCount("mapChangeAfterCarried") end
      if trLast.gap then trCount("mapChangeAcrossGap") end
      trMapIds(m)
      trJump("map", inCombat)
    elseif dt > 0 then
      local dx, dy = x - trLast.x, y - trLast.y
      local d = sqrt(dx * dx + dy * dy)
      local v = d / dt
      -- carried: the position moves while your own speed is 0 (out of combat: speed is secret in combat)
      local carried = false
      if not taxi and v > 1 and not trLast.gap then
        local fnSpeed = _G.GetUnitSpeed
        if type(fnSpeed) == "function" then
          local okS, cur = pcall(fnSpeed, "player")
          carried = okS and type(cur) == "number" and not W.isSecret(cur) and cur == 0
        end
        if carried then trCount("carriedTicks"); trLast.carriedT = now end
      end
      if taxi then
        trCount("taxiTicks")
        if d > 0.5 then trCount("taxiMoved") end
        if d <= 200 and v > (trv.vmaxTaxi or 0) then trv.vmaxTaxi = v end
      elseif trLast.gap then
        -- (TR-5 a) same continent across a loading screen: a teleport (hearth, portal) if it moved, with its yards
        if d > 40 then
          trJump("gap", inCombat, d)
          trv.gapYdMax = math.max(trv.gapYdMax or 0, d)
          trv.gapYdSum = (trv.gapYdSum or 0) + d
        else
          trCount("gapStill")
        end
      elseif d > 40 then
        trJump("long", inCombat, d)                  -- (TR-5 b) any gap length: no more "speeds" of 744 yd/s
      elseif dt <= 0.6 and d >= 8 and v > 20 then
        if carried then trCount("jump_shortCarried") else trJump("short", inCombat, d) end   -- (TR-5 b) boats aren't blinks
      elseif d > 0 and v > (trv.vmaxOther or 0) then
        trv.vmaxOther = v
      end
    end
  end
  trLast.ok, trLast.gap, trLast.x, trLast.y, trLast.z, trLast.m, trLast.t = true, false, x, y, z, m, now
  trCount("ticks")
  trv.ms = (trv.ms or 0) + (W.ms() - t0)
end

-- UNIT_SPELLCAST_SUCCEEDED (player): spell ID plain or secret, in and out of combat; a plain one is remembered for 2 s
local function travelCast(unit, _, spellID)
  if not trv or unit ~= "player" then return end
  local okC, inCombat = pcall(W.inCombat)
  inCombat = okC and inCombat or false
  if W.isSecret(spellID) then trCount(inCombat and "castSecretIn" or "castSecretOut"); return end
  trCount(inCombat and "castPlainIn" or "castPlainOut")
  if type(spellID) == "number" then
    trCast.id, trCast.t = spellID, W.time()
    pcall(t6Cast, spellID, inCombat)
  end
end
-- The player's area ID right now and whether its name is the subzone shown: id (or nil), "match" / "nomatch", and
-- whether the game shows a subzone at all. Names compared here, never kept.
local function trAreaNow()
  local best, pos = G("C_Map.GetBestMapForUnit"), G("C_Map.GetPlayerMapPosition")
  local at, info, sub = G("C_MapExplorationInfo.GetExploredAreaIDsAtPosition"), G("C_Map.GetAreaInfo"), G("GetSubZoneText")
  if type(at) ~= "function" or type(best) ~= "function" or type(pos) ~= "function" then return nil, "missing", false end
  local okS, subText = false, nil
  if type(sub) == "function" then okS, subText = pcall(sub) end
  local named = okS and type(subText) == "string" and not W.isSecret(subText) and subText ~= ""
  local okM, map = pcall(best, "player")
  if not okM or type(map) ~= "number" then return nil, "nomap", named end
  local okP, p = pcall(pos, map, "player")
  if not okP or p == nil then return nil, "nopos", named end
  local okA, ids = pcall(at, map, p)
  if not okA or type(ids) ~= "table" or #ids == 0 then return nil, "nil", named end
  local found
  for _, id in ipairs(ids) do
    if type(id) == "number" and type(info) == "function" then
      local okN, name = pcall(info, id)
      if okN and named and name == subText then found = id end
    end
  end
  if found then return found, "match", named end
  return ids[#ids], "nomatch", named
end

-- TR-5 (c): on every zone change, how often the area ID answers, split by whether a subzone is shown
local function travelArea()
  if not trv then return end
  local _, how, named = trAreaNow()
  local key = how .. (named and ":named" or ":unnamed")
  trv.areaAnswers[key] = (trv.areaAnswers[key] or 0) + 1
end

-- TR-5 (d): at a flight master, the taxi map's nodes by state (current, reachable, unreachable), and the legacy count
local function travelTaxiMap()
  if not trv then return end
  local all = G("C_TaxiMap.GetAllTaxiNodes")
  local mapFn = G("GetTaxiMapID")
  local map
  if type(mapFn) == "function" then
    local ok, m = pcall(mapFn)
    if ok and type(m) == "number" then map = m end
  end
  if not map then
    local best = G("C_Map.GetBestMapForUnit")
    if type(best) == "function" then
      local ok, m = pcall(best, "player")
      if ok and type(m) == "number" then map = m end
    end
  end
  local t = { opens = ((trv.taxiMap and trv.taxiMap.opens) or 0) + 1, map = map, taxiMapID = type(mapFn) == "function" }
  if type(all) == "function" and map then
    local ok, list = pcall(all, map)
    if ok and type(list) == "table" then
      t.n = #list
      for _, node in ipairs(list) do
        local st = type(node) == "table" and node.state
        local k = st == 0 and "current" or st == 1 and "reachable" or st == 2 and "unreachable" or "other"
        t[k] = (t[k] or 0) + 1
      end
    else
      t.n = ok and describe(list) or "error"
    end
  else
    t.n = "missing"
  end
  local num = G("NumTaxiNodes")
  if type(num) == "function" then
    local ok, n = pcall(num)
    t.legacy = ok and n or "error"
  end
  trv.taxiMap = t
end
ns.TravelTick, ns.TravelCast, ns.TravelArea, ns.TravelTaxiMap = travelTick, travelCast, travelArea, travelTaxiMap
ns.Tr6Press, ns.Tr6DeathEvent = t6Press, t6DeathEvent

-- TR-5 starts the counts afresh: TR-1's jump counts mixed boat ticks in (notes api-surface §2026-11-21 evening)
local TRAVEL_V = 5
local function startTravel(p)
  if type(p.travel) ~= "table" or p.travel.v ~= TRAVEL_V then p.travel = { v = TRAVEL_V } end
  trv = p.travel
  trv.flags = type(trv.flags) == "table" and trv.flags or {}
  trv.jumpSpells = type(trv.jumpSpells) == "table" and trv.jumpSpells or {}
  trv.jumpCtx = type(trv.jumpCtx) == "table" and trv.jumpCtx or {}
  trv.mapIds = type(trv.mapIds) == "table" and trv.mapIds or {}
  trv.areaAnswers = type(trv.areaAnswers) == "table" and trv.areaAnswers or {}
  trLast.ok, trLast.gap = false, false
  if W.newTicker then W.newTicker(TR_TICK, function() local ok = pcall(travelTick); if not ok then trCount("errors") end end) end
end

FUNCS[#FUNCS + 1] = { "TR-1 movement", function()
  if not trv then return "missing", "sampler not started" end
  local function n(k) return trv[k] or 0 end
  local flags = {}
  for _, name in ipairs(TR_FLAGS) do
    local f = trv.flags[name] or {}
    flags[#flags + 1] = format("%s=%d/%d/%d/%d%s", name, f.plainOut or 0, f.secretOut or 0, f.plainIn or 0,
      f.secretIn or 0, (f.missing or f.error) and "/x" or "")
  end
  local function list(t)
    local out = {}
    for k, v in pairs(t or {}) do out[#out + 1] = tostring(k) .. "=" .. tostring(v) end
    table.sort(out)
    return table.concat(out, " ")
  end
  local spells = {}
  for k, v in pairs(trv.jumpSpells) do spells[#spells + 1] = k .. "=" .. v end
  table.sort(spells)
  -- TR-5: gaps, contexts, continent numbers, area answers, the last flight master
  local tm = trv.taxiMap
  spells[#spells + 1] = format("] TR-5: gap jumps=%d still=%d yd max/sum=%.0f/%.0f acrossGapMapChange=%d shortCarried=%d"
    .. " ctx[%s] mapIds[%s] areas[%s] taxiMap[%s",
    n("jump_gap"), n("gapStill"), n("gapYdMax"), n("gapYdSum"), n("mapChangeAcrossGap"), n("jump_shortCarried"),
    list(trv.jumpCtx), list(trv.mapIds), list(trv.areaAnswers), tm and list(tm) or "not opened")
  return "ok", format("ticks=%d avgms=%.3f pos plain out/in=%d/%d secret out/in=%d/%d nil=%d z zero/other/falling=%d/%d/%d"
    .. " taxi ticks/moved=%d/%d vmax taxi/other=%.1f/%.1f carried=%d mapChange=%d afterCarried=%d"
    .. " jumps short/long/map=%d/%d/%d cast plain out/in=%d/%d secret out/in=%d/%d spells[%s]"
    .. " flags(plainOut/secretOut/plainIn/secretIn) %s",
    n("ticks"), n("ticks") > 0 and n("ms") / n("ticks") or 0, n("posPlainOut"), n("posPlainIn"), n("posSecretOut"),
    n("posSecretIn"), n("posNil"), n("zZero"), n("zNonZero"), n("zMovesFalling"), n("taxiTicks"), n("taxiMoved"),
    n("vmaxTaxi"), n("vmaxOther"), n("carriedTicks"), n("mapChange"), n("mapChangeAfterCarried"), n("jump_short"),
    n("jump_long"), n("jump_map"), n("castPlainOut"), n("castPlainIn"), n("castSecretOut"), n("castSecretIn"),
    table.concat(spells, " "), table.concat(flags, " ")):sub(1, 2400)
end }

-- TR-6 rows: summaries of probes.tr6 (the tables themselves are in the saved file, whole)
local function t6List(t)
  local out = {}
  for k, v in pairs(t or {}) do
    if type(k) ~= "string" or k:sub(1, 1) ~= "_" then
      out[#out + 1] = tostring(k) .. "=" .. (type(v) == "number" and v % 1 ~= 0 and format("%.1f", v) or tostring(v))
    end
  end
  table.sort(out)
  if t and t._over then out[#out + 1] = "(+" .. t._over .. " over the cap)" end
  return table.concat(out, " ")
end

FUNCS[#FUNCS + 1] = { "TR-6 dungeons", function()
  if not t6 then return "missing", "not started" end
  local parts = {}
  for id, e in pairs(t6.inst) do
    if id ~= "_n" and type(e) == "table" then
      local function n(k) return e[k] or 0 end
      parts[#parts + 1] = format("inst=%s %s ticks=%d fight=%d sub named/empty=%d/%d rooms=%d changes=%d map=%d(%s)"
        .. " mapPos=%d areaIds=%d pos=%d/%d speed plainOut/secretOut/plainIn/secretIn=%d/%d/%d/%d moving=%d estYd=%.0f",
        tostring(id), tostring(e.kind), n("ticks"), n("fight"), n("named"), n("empty"), n("rooms"), n("subChanges"),
        n("map"), tostring(e.mapId or "-"), n("mapPos"), n("areaIds"), n("posPlain"), n("posSecret"), n("speedPlainOut"),
        n("speedSecretOut"), n("speedPlainIn"), n("speedSecretIn"), n("moving"), n("estYd"))
    end
  end
  table.sort(parts)
  if #parts == 0 then return "ok", "no instance sampled yet" end
  return "ok", (table.concat(parts, " | ") .. " | zone events inside: " .. t6List(t6.zoneEventsInside)):sub(1, 1200)
end }

FUNCS[#FUNCS + 1] = { "TR-6 forms and speeds", function()
  if not t6 then return "missing", "not started" end
  local fns = format("GetShapeshiftForm=%s GetShapeshiftFormID=%s GetShapeshiftFormInfo=%s GetPlayerAuraBySpellID=%s",
    describe(_G.GetShapeshiftForm), describe(_G.GetShapeshiftFormID), describe(_G.GetShapeshiftFormInfo),
    describe(G("C_UnitAuras.GetPlayerAuraBySpellID")))
  local speeds = {}
  for k, v in pairs(t6.speeds) do
    if k ~= "_n" and k ~= "_over" then speeds[#speeds + 1] = format("%s x%d [%s]", k, v, tostring(t6.speedAuras[k] or "")) end
  end
  table.sort(speeds)
  return "ok", format("%s | forms[%s] speedAnswers[%s] auraIdx[%s] auraById[%s] castAura[%s] speedCasts[%s]"
    .. " castWithAura[%s] casts=%d castsIn=%d | speeds: %s", fns, t6List(t6.forms), t6List(t6.speedAnswers),
    t6List(t6.auraIdx), t6List(t6.auraById), t6List(t6.castAura), t6List(t6.speedCasts), t6List(t6.castWithAura),
    t6.casts._n or 0, t6.castsIn._n or 0, table.concat(speeds, "; ")):sub(1, 2400)
end }

FUNCS[#FUNCS + 1] = { "TR-6 jumps", function()
  if not t6 then return "missing", "not started" end
  return "ok", format("JumpOrAscendStart=%s hook=%s presses[%s] takeoffs[%s] air[%s] airMax[%s] longFallAuras[%s]",
    describe(_G.JumpOrAscendStart), tostring(t6.hook), t6List(t6.presses), t6List(t6.takeoffs), t6List(t6.air),
    t6List(t6.airMax), t6List(t6.longFallAuras)):sub(1, 1200)
end }

FUNCS[#FUNCS + 1] = { "TR-6 deaths", function()
  if not t6 then return "missing", "not started" end
  return "ok", format("GetCorpseMapPosition=%s corpse[%s] stray[%s] open=%s deaths: %s",
    describe(G("C_DeathInfo.GetCorpseMapPosition")), t6List(t6.corpse), t6List(t6.deathStray),
    t6Death and table.concat(t6Death, " ") or "no", table.concat(t6.deaths, " || ")):sub(1, 1500)
end }

-- TR-1 (e): subzones as numbers. The area IDs at the player's map position, and whether one of them is named like
-- the subzone and the zone the game shows (compared here, never stored).
FUNCS[#FUNCS + 1] = { "TR-1 area IDs", function()
  local best, pos = G("C_Map.GetBestMapForUnit"), G("C_Map.GetPlayerMapPosition")
  local at, info = G("C_MapExplorationInfo.GetExploredAreaIDsAtPosition"), G("C_Map.GetAreaInfo")
  if type(at) ~= "function" then return "missing", "C_MapExplorationInfo.GetExploredAreaIDsAtPosition" end
  if type(best) ~= "function" or type(pos) ~= "function" then return "missing", "C_Map position calls" end
  local okM, map = pcall(best, "player")
  if not okM or type(map) ~= "number" then return "ok", "no map here (instance?)" end
  local okP, p = pcall(pos, map, "player")
  if not okP or p == nil then return "ok", "no map position" end
  local okA, ids = pcall(at, map, p)
  if not okA then return "error", tostring(ids):sub(1, 120) end
  if type(ids) ~= "table" then return "ok", "ids=" .. describe(ids) end
  local sub, zone = G("GetSubZoneText"), G("GetZoneText")
  local okS, subText = false, nil
  if type(sub) == "function" then okS, subText = pcall(sub) end
  local okZ, zoneText = false, nil
  if type(zone) == "function" then okZ, zoneText = pcall(zone) end
  local list, subMatch, zoneMatch = {}, "no", "no"
  for i, id in ipairs(ids) do
    if i <= 8 then list[#list + 1] = describe(id) == "number" and tostring(id) or describe(id) end
    if type(info) == "function" and type(id) == "number" then
      local okN, name = pcall(info, id)
      if okN and type(name) == "string" and not W.isSecret(name) then
        if okS and name == subText then subMatch = "yes" end
        if okZ and name == zoneText then zoneMatch = "yes" end
      end
    end
  end
  return "ok", format("map=%d n=%d ids=%s subzoneMatch=%s zoneMatch=%s subzoneEmpty=%s", map, #ids,
    table.concat(list, ","), subMatch, zoneMatch, tostring(okS and subText == ""))
end }

-- TR-1 (f): "x of y subzones explored" needs a total. Exploration achievements list a zone's subzones as criteria:
-- are they readable here? Counts and types only (criteria are subzone names). 776 Explore Elwynn Forest, 42 Explore
-- Eastern Kingdoms, 43 Explore Kalimdor (Retail and Classic IDs; Forever's may differ).
FUNCS[#FUNCS + 1] = { "TR-1 exploration achievements", function()
  local infoA, numC, crit = G("GetAchievementInfo"), G("GetAchievementNumCriteria"), G("GetAchievementCriteriaInfo")
  if type(numC) ~= "function" or type(crit) ~= "function" then
    return "missing", format("GetAchievementInfo=%s GetAchievementNumCriteria=%s GetAchievementCriteriaInfo=%s",
      describe(infoA), describe(numC), describe(crit))
  end
  local parts = {}
  for _, id in ipairs({ 776, 42, 43 }) do
    local okN, n = pcall(numC, id)
    if not okN or type(n) ~= "number" or W.isSecret(n) then
      parts[#parts + 1] = format("%d=%s", id, okN and describe(n) or "error")
    else
      local done, shape, ctype = 0, nil, nil
      for i = 1, math.min(n, 60) do
        local r = { pcall(crit, id, i) }
        if r[1] then
          if r[4] == true then done = done + 1 end
          if not shape then
            local t = {}
            for k = 2, math.min(#r, 12) do t[#t + 1] = describe(r[k]) end
            shape = table.concat(t, ",")
            ctype = type(r[3]) == "number" and not W.isSecret(r[3]) and tostring(r[3]) or describe(r[3])
          end
        end
      end
      parts[#parts + 1] = format("%d=n:%d done:%d type:%s shape:%s", id, n, done, tostring(ctype), tostring(shape))
    end
  end
  return "ok", table.concat(parts, " | "):sub(1, 600)
end }

-- TR-5 (c): the Exploration achievement category (its sub-categories: one per continent, one achievement per zone),
-- and whether the current subzone's area ID is a criterion's asset ID in one of them, so "x of y explored" and
-- visits share numbers; else whether a criterion has its name (compared, never kept). Category titles are client
-- strings and are kept; criterion names are not.
FUNCS[#FUNCS + 1] = { "TR-5 exploration", function()
  local list, cinfo, cnum, ainfo, crit = G("GetCategoryList"), G("GetCategoryInfo"), G("GetCategoryNumAchievements"),
    G("GetAchievementInfo"), G("GetAchievementCriteriaInfo")
  if type(list) ~= "function" or type(cinfo) ~= "function" or type(cnum) ~= "function" or type(ainfo) ~= "function" then
    return "missing", format("GetCategoryList=%s GetCategoryInfo=%s GetCategoryNumAchievements=%s GetAchievementInfo=%s",
      describe(list), describe(cinfo), describe(cnum), describe(ainfo))
  end
  local okL, cats = pcall(list)
  if not okL or type(cats) ~= "table" then return "error", "GetCategoryList: " .. describe(cats) end
  -- the category titled like the game's own string, else "Exploration"; and its children
  local wanted = G("ACHIEVEMENT_CATEGORY_EXPLORATION") or "Exploration"
  local root
  for _, id in ipairs(cats) do
    local okI, title, parent = pcall(cinfo, id)
    if okI and title == wanted and (parent == -1 or parent == nil or parent == 0) then root = id end
  end
  if not root then return "ok", format("%d categories, none titled %s", #cats, tostring(wanted)) end
  local area, how = trAreaNow()
  local sub = G("GetSubZoneText")
  local okS, subText = false, nil
  if type(sub) == "function" then okS, subText = pcall(sub) end
  local parts, total, assetHit, nameHit = {}, 0, nil, nil
  for _, id in ipairs(cats) do
    local okI, title, parent = pcall(cinfo, id)
    if okI and (id == root or parent == root) then
      local okN, n = pcall(cnum, id)
      n = okN and type(n) == "number" and n or 0
      total = total + n
      parts[#parts + 1] = format("%s=%d", tostring(title), n)
      for i = 1, math.min(n, 120) do
        local okA, achID = pcall(ainfo, id, i)
        if okA and type(achID) == "number" and type(crit) == "function" then
          local okC, numC = pcall(G("GetAchievementNumCriteria") or function() return 0 end, achID)
          for j = 1, (okC and type(numC) == "number" and math.min(numC, 60) or 0) do
            local r = { pcall(crit, achID, j) }
            if r[1] then
              if area and r[9] == area then assetHit = achID end
              if okS and subText ~= "" and r[2] == subText then nameHit = achID end
            end
          end
        end
      end
    end
  end
  return "ok", format("root=%d achievements=%d %s | area=%s (%s) assetMatch=%s nameMatch=%s", root, total,
    table.concat(parts, " "), tostring(area), tostring(how), tostring(assetHit or "no"), tostring(nameHit or "no")):sub(1, 700)
end }

-- TR-1 (g): flight points known, for the zone and its continent (C_TaxiMap.GetTaxiNodesForMap: all nodes of a map,
-- each with isUndiscovered). Counts and the node ID's type only.
local function continentOf(map)
  local getInfo = G("C_Map.GetMapInfo")
  local CONTINENT = G("Enum.UIMapType.Continent") or 2
  for _ = 1, 8 do
    if type(getInfo) ~= "function" or type(map) ~= "number" then return nil end
    local ok, mi = pcall(getInfo, map)
    if not ok or type(mi) ~= "table" then return nil end
    if mi.mapType == CONTINENT then return map end
    map = mi.parentMapID
  end
  return nil
end
FUNCS[#FUNCS + 1] = { "TR-1 taxi nodes", function()
  local nodes, best = G("C_TaxiMap.GetTaxiNodesForMap"), G("C_Map.GetBestMapForUnit")
  if type(nodes) ~= "function" then return "missing", "C_TaxiMap.GetTaxiNodesForMap" end
  if type(best) ~= "function" then return "missing", "C_Map.GetBestMapForUnit" end
  local okM, map = pcall(best, "player")
  if not okM or type(map) ~= "number" then return "ok", "no map here (instance?)" end
  local function count(m)
    if not m then return "none" end
    local ok, list = pcall(nodes, m)
    if not ok then return "error" end
    if type(list) ~= "table" then return describe(list) end
    local undiscovered, idType = 0, "none"
    for i, node in ipairs(list) do
      if type(node) == "table" then
        if node.isUndiscovered == true then undiscovered = undiscovered + 1 end
        if i == 1 then idType = describe(node.nodeID) end
      end
    end
    return format("%d:n=%d undiscovered=%d nodeID=%s", m, #list, undiscovered, idType)
  end
  return "ok", format("zone %s; continent %s", count(map), count(continentOf(map)))
end }

---------------------------------------------------------------------------
-- Planned packs (2026-12-16): Adventurer (AD-1, questing), Soldier (SO-1, PvP), Abilities (AB-1: casts, mana,
-- cooldowns, damage), Countdowns (CD-1: buffs, cooldowns, resets, mail and auction expiry, rested), and Farmer's
-- leftovers (FM-5; FM-7 is HC-116 now). What the Forever client gives, before any of them is built. Types, counts, booleans,
-- statuses and game IDs (spell, quest, item) only: never a name, a GUID, a coordinate or a client text. Calls with
-- side effects (NotifyInspect, RequestRaidInfo, ...) are checked for existence only: "(not called)".
---------------------------------------------------------------------------

--- "{k:type ...}" for a table's string keys, sorted: API field names and their types, never the values.
local function fieldTypes(t, max)
  if type(t) ~= "table" or W.isSecret(t) then return describe(t) end
  local keys = {}
  for k, v in pairs(t) do if type(k) == "string" then keys[#keys + 1] = k .. ":" .. describe(v) end end
  table.sort(keys)
  return "{" .. table.concat(keys, " ", 1, math.min(#keys, max or 40)) .. "}"
end

--- "name=type ..." for globals (dotted paths), and how many are neither a function nor a table.
local function kinds(names)
  local parts, missing = {}, 0
  for _, n in ipairs(names) do
    local d = describe(G(n))
    if d ~= "function" and d ~= "table" then missing = missing + 1 end
    parts[#parts + 1] = n .. "=" .. d
  end
  return table.concat(parts, " "), missing
end

--- How many functions a namespace table has (0 when it isn't a table).
local function fnCount(t)
  local n = 0
  if type(t) == "table" and not W.isSecret(t) then
    for k, v in pairs(t) do if type(k) == "string" and type(v) == "function" then n = n + 1 end end
  end
  return n
end

--- The return types of fn(...), or why not ("missing", "error").
local function rtypes(fn, ...)
  local s, d = call(fn, ...)
  if s == "ok" then return d == "" and "none" or d end
  return s
end

local function combatWord()
  local ok, c = pcall(W.inCombat)
  return (ok and c) and "in" or "out"
end

--- plain / secret / mixed / nil for all of a call's returns; never the values (identity calls on a hostile player).
local function plainness(ok, ...)
  if not ok then return "error" end
  local plain, secret = 0, 0
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if W.isSecret(v) then secret = secret + 1 elseif v ~= nil then plain = plain + 1 end
  end
  if secret > 0 and plain > 0 then return "mixed" end
  if secret > 0 then return "secret" end
  if plain > 0 then return "plain" end
  return "nil"
end

--- A plain yes/no from fn(...): "yes", "no", "secret", "missing", "error".
local function yesNo(fn, ...)
  if type(fn) ~= "function" then return "missing" end
  local ok, v = pcall(fn, ...)
  if not ok then return "error" end
  if W.isSecret(v) then return "secret" end
  return v and "yes" or "no"
end

-- AD-1 (Adventurer): the quest log, objectives as numbers, completed quests, the tracked quest, statistics, Questie.
FUNCS[#FUNCS + 1] = { "AD-1 quest log API", function()
  local legacy = kinds({ "GetNumQuestLogEntries", "GetQuestLogTitle", "GetNumQuestLeaderBoards", "GetQuestLogLeaderBoard" })
  local out = { "legacy " .. legacy .. " GetNumQuestLogEntries()=" .. rtypes(G("GetNumQuestLogEntries")) }
  local Q = G("C_QuestLog")
  if type(Q) ~= "table" then return "missing", ("C_QuestLog=" .. describe(Q) .. "; " .. out[1]):sub(1, 900) end
  out[#out + 1] = "GetNumQuestLogEntries=" .. rtypes(Q.GetNumQuestLogEntries)
  local okN, n = false, nil
  if type(Q.GetNumQuestLogEntries) == "function" then okN, n = pcall(Q.GetNumQuestLogEntries) end
  local questID
  if type(Q.GetInfo) ~= "function" then
    out[#out + 1] = "GetInfo=missing"
  elseif okN and type(n) == "number" and not W.isSecret(n) then
    local entry = "no quest"
    for i = 1, math.min(n, 60) do                 -- (the entries count headers too)
      local ok, d = pcall(Q.GetInfo, i)
      if ok and type(d) == "table" and not W.isSecret(d) then
        local h = d.isHeader
        if not W.isSecret(h) and not h then
          local id = d.questID
          if type(id) == "number" and not W.isSecret(id) then questID = id end
          entry = fieldTypes(d)
          break
        end
      end
    end
    out[#out + 1] = "GetInfo " .. entry
  else
    out[#out + 1] = "GetInfo not tried (count " .. (okN and describe(n) or "error") .. ")"
  end
  local getObj = Q.GetQuestObjectives
  if type(getObj) ~= "function" then
    out[#out + 1] = "GetQuestObjectives=missing"
  elseif not questID then
    out[#out + 1] = "GetQuestObjectives: no quest to ask"
  else
    local ok, objs = pcall(getObj, questID)
    if not ok then out[#out + 1] = "GetQuestObjectives=error"
    elseif type(objs) ~= "table" or W.isSecret(objs) then out[#out + 1] = "GetQuestObjectives=" .. describe(objs)
    else
      local first = objs[1]
      local f = "none"
      if type(first) == "table" and not W.isSecret(first) then
        f = format("numFulfilled=%s numRequired=%s type=%s finished=%s", describe(first.numFulfilled),
          describe(first.numRequired), describe(first.type), describe(first.finished))
      end
      out[#out + 1] = format("GetQuestObjectives n=%d first: %s", #objs, f)
    end
  end
  out[#out + 1] = "IsQuestFlaggedCompleted(783)=" .. rtypes(Q.IsQuestFlaggedCompleted or G("IsQuestFlaggedCompleted"), 783)
  local all = Q.GetAllCompletedQuestIDs
  if type(all) == "function" then
    local ok, ids = pcall(all)
    out[#out + 1] = "GetAllCompletedQuestIDs=" .. ((ok and type(ids) == "table" and not W.isSecret(ids))
      and ("count " .. #ids) or (ok and describe(ids) or "error"))
  else
    out[#out + 1] = "GetAllCompletedQuestIDs=missing"
  end
  -- quests on the map carry positions: counted only
  local onMap = Q.GetQuestsOnMap
  if type(onMap) == "function" then
    local map = plainNum(G("C_Map.GetBestMapForUnit"), "player")
    local ok, list = false, nil
    if map then ok, list = pcall(onMap, map) end
    out[#out + 1] = "GetQuestsOnMap=" .. (not map and "no map" or not ok and "error"
      or (type(list) == "table" and not W.isSecret(list)) and ("count " .. #list) or describe(list))
  else
    out[#out + 1] = "GetQuestsOnMap=missing"
  end
  out[#out + 1] = "IsFailed=" .. describe(Q.IsFailed) .. " IsComplete=" .. describe(Q.IsComplete)
  return "ok", table.concat(out, "; "):sub(1, 1200)
end }

FUNCS[#FUNCS + 1] = { "AD-1 tracking and gossip", function()
  local st = G("C_SuperTrack.GetSuperTrackedQuestID")
  local gi = G("C_GossipInfo")
  local detail = format("C_SuperTrack=%s GetSuperTrackedQuestID=%s:%s C_GossipInfo=%s fns=%d", describe(G("C_SuperTrack")),
    describe(st), rtypes(st), describe(gi), fnCount(gi))
  if type(st) ~= "function" and type(gi) ~= "table" then return "missing", detail end
  return "ok", detail
end }

FUNCS[#FUNCS + 1] = { "AD-1 statistics", function()
  local stat = G("GetStatistic")
  local cats = G("GetStatisticsCategoryList")
  local list = "missing"
  if type(cats) == "function" then
    local ok, t = pcall(cats)
    list = not ok and "error" or (type(t) == "table" and not W.isSecret(t)) and ("count " .. #t) or describe(t)
  end
  -- 60: "Total deaths" on Retail and Classic (Forever's IDs may differ): the type of the answer only
  local detail = format("GetStatistic=%s GetStatistic(60)=%s GetStatisticsCategoryList=%s GetCategoryNumAchievements=%s"
    .. " GetComparisonStatistic=%s", describe(stat), rtypes(stat, 60), list, describe(G("GetCategoryNumAchievements")),
    describe(G("GetComparisonStatistic")))
  return type(stat) == "function" and "ok" or "missing", detail
end }

FUNCS[#FUNCS + 1] = { "AD-1 Questie", function()
  -- (presence only: never read beyond type())
  return "ok", format("Questie=%s QuestieLoader=%s LibQuestieDB=%s", describe(G("Questie")), describe(G("QuestieLoader")),
    describe(G("LibQuestieDB")))
end }

-- SO-1 (Soldier): honor and kills, the scoreboard, death recap, inspecting; and whether a hostile player's identity
-- reads plain, secret or nil (never the value).
FUNCS[#FUNCS + 1] = { "SO-1 honor API", function()
  local parts = {}
  for _, c in ipairs({ { "GetPVPSessionStats" }, { "GetPVPYesterdayStats" }, { "GetPVPLifetimeStats" },
    { "UnitHonor", "player" }, { "UnitHonorMax", "player" }, { "UnitPVPRank", "player" }, { "UnitIsPVP", "player" } }) do
    parts[#parts + 1] = c[1] .. "=" .. rtypes(G(c[1]), c[2])
  end
  local found = 0
  for _, name in ipairs({ "GetPVPSessionStats", "GetPVPLifetimeStats", "UnitHonor", "UnitPVPRank" }) do
    if type(G(name)) == "function" then found = found + 1 end
  end
  local more = kinds({ "C_PvP", "C_PvP.GetScoreInfo", "C_DeathRecap.GetRecapEvents", "CanInspect" })
  parts[#parts + 1] = more
  parts[#parts + 1] = "NotifyInspect(not called)=" .. describe(G("NotifyInspect"))
  return found > 0 and "ok" or "missing", table.concat(parts, " "):sub(1, 900)
end }

FUNCS[#FUNCS + 1] = { "SO-1 target identity", function()
  local okE, e = pcall(G("UnitExists") or function() return nil end, "target")
  if not okE then return "error", "UnitExists" end
  if W.isSecret(e) then return "secret", "UnitExists(target)" end
  if not e then return "ok", "no target" end
  local okP, isP = pcall(G("UnitIsPlayer") or function() return nil end, "target")
  if okP and W.isSecret(isP) then return "secret", "UnitIsPlayer(target)" end
  if not (okP and isP) then return "ok", "no target (not a player)" end
  local function read(name)
    local fn = G(name)
    if type(fn) ~= "function" then return "missing" end
    return plainness(pcall(fn, "target"))
  end
  local should = G("C_Secrets.ShouldUnitIdentityBeSecret")
  return "ok", format("combat=%s hostile=%s attack=%s guid=%s class=%s name=%s level=%s race=%s"
    .. " ShouldUnitIdentityBeSecret=%s:%s", combatWord(), yesNo(G("UnitIsEnemy"), "player", "target"),
    yesNo(G("UnitCanAttack"), "player", "target"), read("UnitGUID"), read("UnitClass"), read("UnitName"),
    read("UnitLevel"), read("UnitRace"), describe(should), rtypes(should, "target"))
end }

-- AB-1 (Abilities): a spell the player knows, from the spell book (the first that isn't passive), else Auto Attack.
local function knownSpell()
  local bank = G("Enum.SpellBookSpellBank.Player") or 0
  local info = G("C_SpellBook.GetSpellBookItemInfo")
  if type(info) == "function" then
    for i = 1, 40 do
      local ok, d = pcall(info, i, bank)
      if not ok or type(d) ~= "table" or W.isSecret(d) then break end
      local id, passive = d.spellID, d.isPassive
      if type(id) == "number" and not W.isSecret(id) and (W.isSecret(passive) or passive ~= true) then
        return id, "C_SpellBook"
      end
    end
  end
  local legacy = G("GetSpellBookItemInfo")
  if type(legacy) == "function" then
    for i = 1, 40 do
      local ok, kind, id = pcall(legacy, i, "spell")
      if not ok or kind == nil then break end
      if not W.isSecret(kind) and kind == "SPELL" and type(id) == "number" and not W.isSecret(id) then return id, "legacy" end
    end
  end
  return 6603, "fallback"
end

FUNCS[#FUNCS + 1] = { "AB-1 spell info", function()
  local id, src = knownSpell()
  local parts = { format("spell=%d(%s)", id, src) }
  local csi = G("C_Spell.GetSpellInfo")
  if type(csi) == "function" then
    local ok, d = pcall(csi, id)
    parts[#parts + 1] = "C_Spell.GetSpellInfo=" .. (ok and fieldTypes(d) or "error")
    parts[#parts + 1] = "castTime=" .. ((ok and type(d) == "table" and not W.isSecret(d)) and describe(d.castTime) or "-")
  else
    parts[#parts + 1] = "C_Spell.GetSpellInfo=missing"
  end
  parts[#parts + 1] = "GetSpellInfo=" .. rtypes(G("GetSpellInfo"), id)
  local cost = G("C_Spell.GetSpellPowerCost") or G("GetSpellPowerCost")
  if type(cost) == "function" then
    local ok, list = pcall(cost, id)
    if not ok then parts[#parts + 1] = "cost=error"
    elseif type(list) ~= "table" or W.isSecret(list) then parts[#parts + 1] = "cost=" .. describe(list)
    else parts[#parts + 1] = format("cost n=%d first=%s", #list, fieldTypes(list[1])) end
  else
    parts[#parts + 1] = "cost=missing"
  end
  parts[#parts + 1] = (kinds({ "GetSpellSubtext", "C_Spell.GetSpellSubtext", "IsSpellBookItemLowRank", "HasPetSpells",
    "C_SpellBook.HasPetSpells" }))
  if type(csi) ~= "function" and type(G("GetSpellInfo")) ~= "function" then return "missing", table.concat(parts, " ") end
  return "ok", table.concat(parts, " "):sub(1, 900)
end }

FUNCS[#FUNCS + 1] = { "AB-1 cooldown API", function()
  local id = knownSpell()
  local parts = { "spell=" .. id, "combat=" .. combatWord(), "GetSpellCooldown=" .. rtypes(G("GetSpellCooldown"), id) }
  local cs = G("C_Spell.GetSpellCooldown")
  if type(cs) == "function" then
    local ok, d = pcall(cs, id)
    if ok and type(d) == "table" and not W.isSecret(d) then
      parts[#parts + 1] = format("C_Spell.GetSpellCooldown=%s isActive=%s isEnabled=%s", fieldTypes(d),
        describe(d.isActive), describe(d.isEnabled))
    else
      parts[#parts + 1] = "C_Spell.GetSpellCooldown=" .. (ok and describe(d) or "error")
    end
  else
    parts[#parts + 1] = "C_Spell.GetSpellCooldown=missing"
  end
  parts[#parts + 1] = kinds({ "GetSpellCharges", "C_Spell.GetSpellCharges" })
  if type(cs) ~= "function" and type(G("GetSpellCooldown")) ~= "function" then return "missing", table.concat(parts, " ") end
  return "ok", table.concat(parts, " "):sub(1, 900)
end }

FUNCS[#FUNCS + 1] = { "AB-1 spellbook walk", function()
  local SB = G("C_SpellBook")
  local parts = { "C_SpellBook=" .. describe(SB) .. " fns=" .. fnCount(SB) }
  local num, line = G("C_SpellBook.GetNumSpellBookSkillLines"), G("C_SpellBook.GetSpellBookSkillLineInfo")
  local lines, items, odd = nil, 0, 0
  if type(num) == "function" and type(line) == "function" then
    local n = plainNum(num)
    if n then
      lines = n
      for i = 1, math.min(n, 20) do
        local ok, l = pcall(line, i)
        local c = ok and type(l) == "table" and not W.isSecret(l) and l.numSpellBookItems or nil
        if type(c) == "number" and not W.isSecret(c) then items = items + c else odd = odd + 1 end
      end
      parts[#parts + 1] = format("skill lines=%d items=%d unreadable=%d", lines, items, odd)
    else
      parts[#parts + 1] = "skill lines=" .. select(2, plainNum(num))
    end
  else
    -- the old tabs: GetNumSpellTabs, GetSpellTabInfo(i) -> name, texture, offset, numSlots
    local tabs, info = G("GetNumSpellTabs"), G("GetSpellTabInfo")
    local n = plainNum(tabs)
    if n and type(info) == "function" then
      lines = n
      for i = 1, math.min(n, 20) do
        local ok, _, _, _, slots = pcall(info, i)
        if ok and type(slots) == "number" and not W.isSecret(slots) then items = items + slots else odd = odd + 1 end
      end
      parts[#parts + 1] = format("legacy tabs=%d items=%d unreadable=%d", lines, items, odd)
    else
      parts[#parts + 1] = "legacy " .. kinds({ "GetNumSpellTabs", "GetSpellTabInfo" })
    end
  end
  local itemInfo = G("C_SpellBook.GetSpellBookItemInfo")
  if type(itemInfo) == "function" then
    local ok, d = pcall(itemInfo, 1, G("Enum.SpellBookSpellBank.Player") or 0)
    if ok and type(d) == "table" and not W.isSecret(d) then
      local plain, secret = 0, 0
      for _, v in pairs(d) do if W.isSecret(v) then secret = secret + 1 else plain = plain + 1 end end
      parts[#parts + 1] = format("item 1 fields plain=%d secret=%d %s", plain, secret, fieldTypes(d))
    else
      parts[#parts + 1] = "item 1=" .. (ok and describe(d) or "error")
    end
  end
  if not lines and type(SB) ~= "table" then return "missing", table.concat(parts, " ") end
  return "ok", table.concat(parts, " "):sub(1, 900)
end }

-- (run again 3 s after the first fight of each load ends: ns.StartProbes)
FUNCS[#FUNCS + 1] = { "AB-1 damage meter", function()
  local DM = G("C_DamageMeter")
  if type(DM) ~= "table" or W.isSecret(DM) then return "missing", "C_DamageMeter=" .. describe(DM) end
  local names = {}
  for k, v in pairs(DM) do if type(k) == "string" and type(v) == "function" then names[#names + 1] = k end end
  table.sort(names)
  local sessions = "missing"
  local get = DM.GetAvailableCombatSessions
  if type(get) == "function" then
    local ok, list = pcall(get)
    if not ok then sessions = "error"
    elseif type(list) == "table" and not W.isSecret(list) then sessions = format("n=%d first=%s", #list, fieldTypes(list[1]))
    else sessions = describe(list) end
  end
  return "ok", format("combat=%s fns=%d [%s] IsDamageMeterAvailable=%s sessions=%s", combatWord(), #names,
    table.concat(names, ","), rtypes(DM.IsDamageMeterAvailable), sessions):sub(1, 900)
end }

-- CD-1 (Countdowns): item cooldowns (also Traveler's TR-24: the hearthstone), aura timing, duration objects, resets
-- and lockouts, rested, mail expiry, owned auctions, ammo.
FUNCS[#FUNCS + 1] = { "CD-1 item cooldown", function()
  local legacy, cont = G("GetItemCooldown"), G("C_Container.GetItemCooldown")
  local detail = format("combat=%s GetItemCooldown(6948)=%s C_Container.GetItemCooldown(6948)=%s", combatWord(),
    rtypes(legacy, 6948), rtypes(cont, 6948))
  if type(legacy) ~= "function" and type(cont) ~= "function" then return "missing", detail end
  return "ok", detail
end }

FUNCS[#FUNCS + 1] = { "CD-1 aura timing", function()
  local side = "combat=" .. combatWord()
  local durFn = "GetAuraDuration=" .. describe(G("C_UnitAuras.GetAuraDuration"))
  local get = G("C_UnitAuras.GetAuraDataByIndex")
  if type(get) == "function" then
    local ok, a = pcall(get, "player", 1, "HELPFUL")
    if not ok then return "error", side .. " GetAuraDataByIndex" end
    if W.isSecret(a) then return "ok", side .. " aura=secret " .. durFn end
    if type(a) ~= "table" then return "ok", side .. " no helpful aura " .. durFn end
    return "ok", format("%s expirationTime=%s duration=%s spellId=%s %s", side, describe(a.expirationTime),
      describe(a.duration), describe(a.spellId), durFn)
  end
  local buff = G("UnitBuff")
  if type(buff) ~= "function" then return "missing", "C_UnitAuras.GetAuraDataByIndex and UnitBuff" end
  -- UnitBuff: name, icon, count, dispelType, duration, expirationTime, ...
  local ok, name, _, _, _, duration, expiration = pcall(buff, "player", 1)
  if not ok then return "error", side .. " UnitBuff" end
  if name == nil then return "ok", side .. " no helpful aura (UnitBuff) " .. durFn end
  return "ok", format("%s UnitBuff expirationTime=%s duration=%s %s", side, describe(expiration), describe(duration), durFn)
end }

local durFrames                                    -- a hidden status bar and cooldown, made once, never shown
FUNCS[#FUNCS + 1] = { "CD-1 duration objects", function()
  if not durFrames then
    local ok, err = pcall(function()
      local parent = CreateFrame("Frame", nil, UIParent)
      parent:Hide()
      durFrames = { bar = CreateFrame("StatusBar", nil, parent), cd = CreateFrame("Cooldown", nil, parent) }
    end)
    if not ok then return "error", "frames: " .. tostring(err):sub(1, 100) end
  end
  local bar, cd = durFrames.bar, durFrames.cd
  local fns = kinds({ "C_Spell.GetSpellCooldownDuration", "C_UnitAuras.GetAuraDuration" })
  return "ok", format("%s StatusBar:SetTimerDuration=%s Cooldown:SetCooldownFromDurationObject=%s", fns,
    describe(bar and bar.SetTimerDuration), describe(cd and cd.SetCooldownFromDurationObject))
end }

FUNCS[#FUNCS + 1] = { "CD-1 resets and lockouts", function()
  local parts = {}
  local n, why = plainNum(G("GetNumSavedInstances"))
  parts[#parts + 1] = "GetNumSavedInstances=" .. (n and tostring(n) or why)
  if n and n > 0 then parts[#parts + 1] = "GetSavedInstanceInfo(1)=" .. rtypes(G("GetSavedInstanceInfo"), 1) end
  parts[#parts + 1] = "GetSecondsUntilDailyReset=" .. rtypes(G("C_DateAndTime.GetSecondsUntilDailyReset"))
  parts[#parts + 1] = "GetQuestResetTime=" .. rtypes(G("GetQuestResetTime"))
  parts[#parts + 1] = "RequestRaidInfo(not called)=" .. describe(G("RequestRaidInfo"))
  parts[#parts + 1] = "C_Calendar=" .. describe(G("C_Calendar"))
  return why == "missing" and "missing" or "ok", table.concat(parts, " ")
end }

FUNCS[#FUNCS + 1] = { "CD-1 rested and mail", function()
  local parts = { "IsResting=" .. rtypes(G("IsResting")), "GetXPExhaustion=" .. rtypes(G("GetXPExhaustion")),
    "GetInboxNumItems=" .. rtypes(G("GetInboxNumItems")) }
  local mf, open = G("MailFrame"), false
  if type(mf) == "table" and type(mf.IsShown) == "function" then
    local ok, shown = pcall(mf.IsShown, mf)
    open = ok and not W.isSecret(shown) and shown == true
  end
  local n = plainNum(G("GetInboxNumItems"))
  if open and n and n > 0 then
    -- GetInboxHeaderInfo: packageIcon, stationeryIcon, sender, subject, money, CODAmount, daysLeft (7th), ...
    local header = G("GetInboxHeaderInfo")
    local daysLeft = "missing"
    if type(header) == "function" then
      local ok, _, _, _, _, _, _, d = pcall(header, 1)
      daysLeft = ok and describe(d) or "error"
    end
    parts[#parts + 1] = format("mailbox open: GetInboxHeaderInfo(1)=%s daysLeft(7th)=%s", rtypes(header, 1), daysLeft)
  else
    parts[#parts + 1] = "mailbox " .. (open and "open, empty" or "closed")
  end
  parts[#parts + 1] = kinds({ "C_AuctionHouse.GetNumOwnedAuctions", "GetNumAuctionItems" })
  return "ok", table.concat(parts, " ")
end }

FUNCS[#FUNCS + 1] = { "CD-1 ammo", function()
  local fn = G("GetInventoryItemCount")
  local detail = format("GetInventoryItemCount(player,0)=%s GetInventorySlotInfo(AmmoSlot)=%s", rtypes(fn, "player", 0),
    rtypes(G("GetInventorySlotInfo"), "AmmoSlot"))
  return type(fn) == "function" and "ok" or "missing", detail
end }

-- FM-5 (Farmer): with the loot window open, what GetLootSourceInfo gives for the first slot (types: never the GUID)
FUNCS[#FUNCS + 1] = { "FM-5 loot source", function()
  local src = G("GetLootSourceInfo")
  if type(src) ~= "function" then return "missing", "GetLootSourceInfo" end
  local n, why = plainNum(G("GetNumLootItems"))
  if why == "missing" then return "missing", "GetNumLootItems" end
  if why == "secret" then return "secret", "GetNumLootItems" end
  if not n or n <= 0 then return "ok", "no loot open" end
  return "ok", format("slots=%d GetLootSourceInfo(1)=%s", n, rtypes(src, 1))
end }

-- HC-116 (0.7.3, auction prices; it replaced "FM-7 auction addons"): which auction addons are here, and what the price
-- service (Core/Prices.lua) makes of them: the sources and which can answer, what is in use, the player's choice, how
-- many of six common items have a price, the kind of value an age call gives, how many of the six each source has a
-- price for ("unasked": it is there, but the player named another), the most sources one price was blended from, and
-- the service's health counters. Four of the five adapters were written from documentation: this is what says whether
-- they work. Kinds, counts and booleans only: never a price, never an item's name.
local PRICE_GLOBALS = { "Auctionator", "TSM_API", "OEMarketInfo", "Auctioneer", "AucAdvanced", "AuxForeverAPI" }
local PRICE_ITEMS = { 2589, 2592, 2447, 2770, 2318, 6948 }     -- cloths, an herb, an ore, a leather; the last is no auction item
FUNCS[#FUNCS + 1] = { "HC-116 price sources", function()
  local addons = kinds(PRICE_GLOBALS)
  local HC = HardCounters
  if type(HC.PriceSources) ~= "function" or type(HC.AuctionPrice) ~= "function" then
    return "missing", addons .. "; HC:PriceSources=" .. describe(HC.PriceSources)
  end
  local okList, list = pcall(HC.PriceSources, HC)
  if not okList or type(list) ~= "table" then return "error", addons .. "; HC:PriceSources failed" end
  local parts = {}
  for i, s in ipairs(list) do parts[i] = tostring(s.key) .. "=" .. tostring(s.available) end
  local okKey, key = pcall(HC.PriceSource, HC)
  if not okKey then key = "error" end
  local setting = "?"
  if type(B.PriceChoice) == "function" then
    local okSet, choice = pcall(B.PriceChoice)
    setting = okSet and tostring(choice) or "error"
  end
  local out = { addons, "sources " .. table.concat(parts, " "), format("active=%s setting=%s", tostring(key), setting) }
  if okKey and key ~= nil then
    local priced, failed, age, blend = 0, 0, "nil", 0
    for _, id in ipairs(PRICE_ITEMS) do
      local ok, copper, _, days, n = pcall(HC.AuctionPrice, HC, id)
      if not ok then failed = failed + 1
      elseif copper ~= nil then
        priced = priced + 1
        if days ~= nil then age = describe(days) end
        if type(n) == "number" and n > blend then blend = n end
      end
    end
    out[#out + 1] = format("priced=%d/%d age=%s%s", priced, #PRICE_ITEMS, age, failed > 0 and " failed=" .. failed or "")
    if type(HC.AuctionPrices) == "function" then                 -- (an engine from before the blend has none)
      local count = {}
      for _, id in ipairs(PRICE_ITEMS) do
        local ok, rows = pcall(HC.AuctionPrices, HC, id)
        for _, r in ipairs(ok and type(rows) == "table" and rows or {}) do count[r.key] = (count[r.key] or 0) + 1 end
      end
      local each = {}
      for _, s in ipairs(list) do
        if s.available then
          each[#each + 1] = tostring(s.key) .. ":" .. (s.active and format("%d/%d", count[s.key] or 0, #PRICE_ITEMS) or "unasked")
        end
      end
      out[#out + 1] = format("%s blend=%d", table.concat(each, " "), blend)
    end
  end
  local okH, health = pcall(B.Health)
  health = okH and type(health) == "table" and health or {}
  out[#out + 1] = format("priceErrors=%d priceBenched=%d", health.priceErrors or 0, health.priceBenched or 0)
  return "ok", table.concat(out, "; "):sub(1, 900)
end }

-- FM-20 (Farmer's professions, 0.7.1): what Professions.lua leans on and has never seen. The skill lines of a
-- profession as numbers (each line's id, its parent's and its cap: Forever lists a profession twice, which id is
-- which is the question), the C_TradeSkillUI calls it asks, and what the gathering and disenchanting spell ids are
-- called on this client. Ids, caps and the client's spell names only: nothing about the player.
local PROFESSION_IDS = { [182] = true, [186] = true, [393] = true, [171] = true, [164] = true, [333] = true, [202] = true,
  [165] = true, [197] = true, [185] = true, [129] = true, [356] = true }
FUNCS[#FUNCS + 1] = { "FM-20 profession calls", function()
  local out = {}
  local S = G("C_SkillInfo")
  if type(S) == "table" and type(S.GetNumSkillLines) == "function" and type(S.GetSkillLineInfo) == "function" then
    local ok, n = pcall(S.GetNumSkillLines)
    local lines = {}
    if ok and not W.isSecret(n) and type(n) == "number" then
      for i = 1, math.min(n, 80) do
        local okLine, d = pcall(S.GetSkillLineInfo, i)
        if okLine and type(d) == "table" and not d.isHeader then
          local id, parent = d.skillID, d.parentSkillLineID
          if (not W.isSecret(id) and PROFESSION_IDS[id]) or (not W.isSecret(parent) and PROFESSION_IDS[parent]) then
            lines[#lines + 1] = format("%s<%s:%s", W.isSecret(id) and "secret" or tostring(id),
              W.isSecret(parent) and "secret" or tostring(parent), W.isSecret(d.maxRank) and "secret" or tostring(d.maxRank))
          end
        end
      end
    end
    out[#out + 1] = "lines=" .. (#lines > 0 and table.concat(lines, ",") or "none")
  else
    out[#out + 1] = "lines=no C_SkillInfo"
  end
  local T = G("C_TradeSkillUI")
  local fns = {}
  for _, fn in ipairs({ "GetTradeSkillLineForRecipe", "GetProfessionInfoByRecipeID", "GetAllRecipeIDs", "GetFilteredRecipeIDs",
    "GetRecipeInfo", "GetChildProfessionInfo", "GetBaseProfessionInfo", "GetRecipeCooldown" }) do
    fns[#fns + 1] = fn .. "=" .. (type(T) == "table" and describe(T[fn]) or "nil")
  end
  out[#out + 1] = table.concat(fns, ",")
  local names = {}
  for _, id in ipairs({ 2366, 2575, 8613, 13262, 2656 }) do
    local name
    local CS = G("C_Spell")
    if type(CS) == "table" and type(CS.GetSpellName) == "function" then
      local ok, v = pcall(CS.GetSpellName, id)
      if ok then name = v end
    end
    names[#names + 1] = id .. "=" .. ((type(name) == "string" and not W.isSecret(name)) and name or describe(name))
  end
  out[#out + 1] = "spells " .. table.concat(names, ",")
  return "ok", table.concat(out, " "):sub(1, 900)
end }

-- HC-119 (0.7.4-beta2, the item picker): what it leans on and has never seen here. Types, counts and yes or no only:
-- never an item's name, a link's text or an amount.
-- Which function a Shift-click's link goes through (the old name is there only with the client's fallbacks on), and the
-- stack split popup the picker closes after one.
FUNCS[#FUNCS + 1] = { "HC-119 link insert", function()
  local new, old, split = G("ChatFrameUtil.InsertLink"), G("ChatEdit_InsertLink"), G("StackSplitFrame")
  local detail = format("ChatFrameUtil.InsertLink=%s ChatEdit_InsertLink=%s same=%s GetActiveWindow=%s/%s StackSplitFrame=%s Hide=%s"
    .. " loadDeprecationFallbacks=%s", describe(new), describe(old), (new ~= nil and new == old) and "yes" or "no",
    describe(G("ChatFrameUtil.GetActiveWindow")), describe(G("ChatEdit_GetActiveWindow")), describe(split),
    type(split) == "table" and describe(split.Hide) or "nil",
    yesNo(G("C_CVar.GetCVarBool") or G("GetCVarBool"), "loadDeprecationFallbacks"))
  return (type(new) == "function" or type(old) == "function") and "ok" or "missing", detail
end }

--- The first item id in the bags, and "bag:slots/items" for each bag; nil and why when the client can't say.
local function bagCounts()
  local slots, id = G("C_Container.GetContainerNumSlots"), G("C_Container.GetContainerItemID")
  if type(slots) ~= "function" or type(id) ~= "function" then
    return nil, format("GetContainerNumSlots=%s GetContainerItemID=%s", describe(slots), describe(id))
  end
  local first, firstBag, firstSlot
  local parts = {}
  local last = G("NUM_BAG_SLOTS")
  for bag = 0, type(last) == "number" and math.min(last, 12) or 4 do
    local n, why = plainNum(slots, bag)
    local held = 0
    for slot = 1, n or 0 do
      local v = plainNum(id, bag, slot)
      if v then
        held = held + 1
        if not first then first, firstBag, firstSlot = v, bag, slot end
      end
    end
    parts[#parts + 1] = format("%d:%s/%d", bag, n and tostring(n) or why, held)
  end
  return parts, nil, first, firstBag, firstSlot
end

FUNCS[#FUNCS + 1] = { "HC-119 bags", function()
  local parts, why, first, bag, slot = bagCounts()
  if not parts then return "missing", why end
  local shape = "no item"
  if first then
    local fn = G("C_Container.GetContainerItemInfo")
    if type(fn) ~= "function" then shape = "missing"
    else
      local ok, d = pcall(fn, bag, slot)
      shape = not ok and "error" or (type(d) == "table" and not W.isSecret(d))
        and format("itemID:%s stackCount:%s", describe(d.itemID), describe(d.stackCount)) or describe(d)
    end
  end
  return "ok", format("bag:slots/items %s NUM_BAG_SLOTS=%s GetContainerItemInfo=%s GetInventoryItemID=%s", table.concat(parts, " "),
    describe(G("NUM_BAG_SLOTS")), shape, describe(G("GetInventoryItemID")))
end }

-- Does a typed name find an item that is in the bags? Asked with the name the client itself gives for the first one;
-- the answers are compared with its id here, never kept.
FUNCS[#FUNCS + 1] = { "HC-119 item by name", function()
  local parts, why, id = bagCounts()
  if not parts then return "missing", why end
  if not id then return "ok", "no item in the bags" end
  local info = G("C_Item.GetItemInfo") or G("GetItemInfo")
  local instant = G("C_Item.GetItemInfoInstant") or G("GetItemInfoInstant")
  if type(info) ~= "function" or type(instant) ~= "function" then
    return "missing", format("GetItemInfo=%s GetItemInfoInstant=%s", describe(info), describe(instant))
  end
  local ok, name = pcall(info, id)
  if not ok then return "error", "GetItemInfo by id" end
  if W.isSecret(name) then return "secret", "name" end
  if type(name) ~= "string" or name == "" then return "ok", "the item's data is not loaded" end
  local okI, byInstant = pcall(instant, name)
  local a = not okI and "error" or W.isSecret(byInstant) and "secret" or byInstant == id and "same item" or describe(byInstant)
  local okL, _, link = pcall(info, name)
  local b = not okL and "error" or describe(link)
  if b == "string" then b = tonumber(link:match("item:(%d+)")) == id and "same item" or "another item" end
  return "ok", format("GetItemInfoInstant(name)=%s GetItemInfo(name)=%s", a, b)
end }

-- (CS-28, 0.7.4-beta2) How the game averages item level, against what Character Stats adds up: the slots filled among
-- the 17 that count, whether the level an item's tooltip shows differs from GetItemInfo's, and the divisor the game's
-- own average implies (the sum, a lone two-hander once, over GetAverageItemLevel's second return). Counts and a ratio:
-- never an item, a level or a sum.
FUNCS[#FUNCS + 1] = { "CS-28 item levels", function()
  local linkOf, avgOf = G("GetInventoryItemLink"), G("GetAverageItemLevel")
  local info = G("C_Item.GetItemInfo") or G("GetItemInfo")
  local detailed = G("C_Item.GetDetailedItemLevelInfo") or G("GetDetailedItemLevelInfo")
  if type(linkOf) ~= "function" or type(info) ~= "function" then
    return "missing", format("GetInventoryItemLink=%s GetItemInfo=%s", describe(linkOf), describe(info))
  end
  local filled, differ, unloaded, sum, twoHand, offHand = 0, 0, 0, 0, "no", "no"
  for slot = 1, 18 do
    if slot ~= 4 then                                  -- (not the shirt; the tabard is 19)
      local ok, link = pcall(linkOf, "player", slot)
      if not ok then return "error", "GetInventoryItemLink" end
      if W.isSecret(link) then return "secret", "link" end
      if type(link) == "string" then
        filled = filled + 1
        local okI, _, _, _, base, _, _, _, _, loc = pcall(info, link)
        if okI and W.isSecret(base) then return "secret", "item level" end
        local level = okI and type(base) == "number" and base or nil
        if type(detailed) == "function" then
          local okD, shown = pcall(detailed, link)
          if okD and type(shown) == "number" and not W.isSecret(shown) then
            if level and shown ~= level then differ = differ + 1 end
            level = shown
          end
        end
        if level then sum = sum + level else unloaded = unloaded + 1 end
        if slot == 16 and okI and loc == "INVTYPE_2HWEAPON" then twoHand = "yes" end
        if slot == 17 then offHand = "yes" end
      end
    end
  end
  local divisor = "n/a"
  if type(avgOf) == "function" then
    local okA, _, equipped = pcall(avgOf)
    if okA and W.isSecret(equipped) then divisor = "secret"
    elseif okA and type(equipped) == "number" and equipped > 0 and unloaded == 0 then divisor = format("%.2f", sum / equipped) end
  end
  return "ok", format("filled=%d of 17 twoHand=%s offHand=%s shownDiffers=%d unloaded=%d divisor=%s GetDetailedItemLevelInfo=%s"
    .. " GetAverageItemLevel=%s", filled, twoHand, offHand, differ, unloaded, divisor, describe(detailed), describe(avgOf))
end }

-- Asking the game for an item it has not loaded: once per load, the first of these (public item ids, rarely seen) that
-- is not cached; which event answers, with what, and how soon. The row runs again by itself when that is known.
local LOAD_LABEL = "HC-119 item load"
local LOAD_ITEMS = { 19019, 17182, 12590, 2243, 1168, 18803 }
local LOAD_EVENTS = { "ITEM_DATA_LOAD_RESULT", "GET_ITEM_INFO_RECEIVED" }
local asked                                      -- { id, t, got = { event = "success type after n s" } } once asked
local function itemCached(id)
  local cached = G("C_Item.IsItemDataCachedByID")
  if type(cached) == "function" then return yesNo(cached, id) == "yes" end
  local ok, name = pcall(G("C_Item.GetItemInfo") or G("GetItemInfo") or function() return nil end, id)
  return ok and name ~= nil
end
local function askForItem(request)
  local id
  for _, x in ipairs(LOAD_ITEMS) do if not itemCached(x) then id = x; break end end
  if not id then return false end
  asked = { id = id, t = W.time(), got = {} }
  local mine = asked
  local f = CreateFrame("Frame")
  for _, ev in ipairs(LOAD_EVENTS) do if not pcall(f.RegisterEvent, f, ev) then mine.got[ev] = "no such event" end end
  f:SetScript("OnEvent", function(_, event, itemID, success)
    if W.isSecret(itemID) then mine.got[event] = "secret id"
    elseif itemID == mine.id and not mine.got[event] then
      mine.got[event] = format("%s%s after %.1f s", describe(success), success == true and ":true" or "", W.time() - mine.t)
    end
  end)
  mine.request = pcall(request, id) and "ok" or "error"
  W.after(5, function()
    for _, ev in ipairs(LOAD_EVENTS) do pcall(f.UnregisterEvent, f, ev) end
    mine.done = true
    if ns.RunProbe then pcall(ns.RunProbe, LOAD_LABEL) end
  end)
  return true
end
FUNCS[#FUNCS + 1] = { LOAD_LABEL, function()
  local request = G("C_Item.RequestLoadItemDataByID")
  if type(request) ~= "function" then return "missing", "C_Item.RequestLoadItemDataByID" end
  if not asked and not askForItem(request) then return "ok", format("all %d items cached: nothing to ask", #LOAD_ITEMS) end
  local parts = { "request=" .. asked.request }
  for _, ev in ipairs(LOAD_EVENTS) do
    parts[#parts + 1] = ev .. "=" .. (asked.got[ev] or (asked.done and "never" or "waiting"))
  end
  parts[#parts + 1] = "cached now=" .. (itemCached(asked.id) and "yes" or "no")
  return "ok", table.concat(parts, " ")
end }

-- Events: count fires per instance type; first fires record argument types and secretness.
local EVENTS = {
  "CHAT_MSG_MONEY", "CHAT_MSG_LOOT", "CHAT_MSG_COMBAT_XP_GAIN", "CHAT_MSG_COMBAT_FACTION_CHANGE", "CHAT_MSG_SYSTEM",
  "PLAYER_MONEY", "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "UPDATE_FACTION", "QUEST_TURNED_IN",
  "LOOT_READY", "LOOT_OPENED", "LOOT_CLOSED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
  "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "TRAINER_SHOW", "TRAINER_CLOSED", "TAXIMAP_OPENED", "TAXIMAP_CLOSED",
  "TRADE_SHOW", "TRADE_CLOSED", "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
  "UI_ERROR_MESSAGE", "ADDON_RESTRICTION_STATE_CHANGED", "PLAYER_FLAGS_CHANGED", "ZONE_CHANGED_NEW_AREA",
  "GET_ITEM_INFO_RECEIVED", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "LOADING_SCREEN_ENABLED", "LOADING_SCREEN_DISABLED", "PLAYER_ENTERING_WORLD",
  -- CS-1: stat events (not unit events)
  "PLAYER_EQUIPMENT_CHANGED", "COMBAT_RATING_UPDATE", "SPELL_POWER_CHANGED", "SKILL_LINES_CHANGED",
  -- HC-30 / HC-34: Alt + right-click on a tile, and dropping an item on one
  "MODIFIER_STATE_CHANGED", "CURSOR_CHANGED",
  "UPDATE_INVENTORY_DURABILITY",
  -- TR-1 (Traveler): discoveries, summons, subzone changes, taxi start and end (control lost and gained)
  "MAP_EXPLORATION_UPDATED", "TAXI_NODE_STATUS_CHANGED", "CONFIRM_SUMMON", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
  "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED",
  -- TR-6: deaths (order and counts; the ghost flag at each is in probes.tr6.deaths) and shapeshift forms
  "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "CONFIRM_XP_LOSS", "AREA_SPIRIT_HEALER_IN_RANGE",
  "AREA_SPIRIT_HEALER_OUT_OF_RANGE", "CORPSE_IN_RANGE", "CORPSE_OUT_OF_RANGE", "RESURRECT_REQUEST",
  "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_FORMS",
  -- HC-101 (marks, 2026-12-13): a boss fight's edges, whatever you target (the bosses sampler below)
  "ENCOUNTER_START", "ENCOUNTER_END", "INSTANCE_ENCOUNTER_ENGAGE_UNIT", "BOSS_KILL",
  -- HC-101 (marks P0, 2026-12-13): group and quest lines. Does this client have them, and with which arguments?
  -- (How often a roster update changes the group's size is counted by the engine's marks: marks.stats.)
  "QUEST_ACCEPTED", "QUEST_REMOVED", "GROUP_JOINED", "GROUP_LEFT", "GROUP_ROSTER_UPDATE",
}
-- The planned packs (2026-12-16; their function probes above). PARTY_KILL and UNIT_DIED may be combat-log subevents
-- only: then RegisterEvent fails and missingEvents says so.
local PACK_EVENTS = {
  { "AD-1", "QUEST_LOG_UPDATE", "QUEST_LOG_CRITERIA_UPDATE", "QUEST_WATCH_LIST_CHANGED", "QUEST_DETAIL", "UI_INFO_MESSAGE",
    "SUPER_TRACKING_CHANGED" },
  { "SO-1", "PLAYER_PVP_KILLS_CHANGED", "HONOR_XP_UPDATE", "CHAT_MSG_COMBAT_HONOR_GAIN", "PVP_MATCH_COMPLETE",
    "PVP_MATCH_ACTIVE", "UPDATE_BATTLEFIELD_STATUS", "UPDATE_BATTLEFIELD_SCORE", "INSPECT_READY", "PLAYER_PVP_RANK_CHANGED",
    "PARTY_KILL", "UNIT_DIED" },
  { "AB-1", "SPELL_UPDATE_COOLDOWN", "SPELLS_CHANGED" },
  { "CD-1", "BAG_UPDATE_COOLDOWN", "UPDATE_INSTANCE_INFO", "MAIL_INBOX_UPDATE", "PLAYER_UPDATE_RESTING", "UPDATE_EXHAUSTION",
    "UPDATE_PENDING_MAIL" },
  { "Core", "CHAT_MSG_SKILL" },                    -- (Farmer's leftovers: skill-ups)
  -- (0.7.1) Farmer's professions: the profession window, and the craft result its output log listens to
  { "FM-20", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_ITEM_CRAFTED_RESULT",
    "TRADE_SKILL_CRAFT_BEGIN", "NEW_RECIPE_LEARNED" },
}
for _, group in ipairs(PACK_EVENTS) do
  for i = 2, #group do EVENTS[#EVENTS + 1] = group[i]; EVENT_FEATURE[group[i]] = group[1] end
end
-- CS-1: unit stat events, for the player only (RegisterUnitEvent where the client has it; UNIT_AURA fires for every
-- unit around you otherwise). AB-1: the player's casts, power and pet (the pet's own casts: startAb1's frame).
local UNIT_EVENTS = {
  "UNIT_STATS", "UNIT_AURA", "UNIT_ATTACK_POWER", "UNIT_RANGED_ATTACK_POWER", "UNIT_ATTACK_SPEED", "UNIT_DAMAGE",
  "UNIT_RESISTANCES", "UNIT_MAXHEALTH", "UNIT_MAXPOWER", "UNIT_SPELLCAST_SUCCEEDED",
  "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET",
  "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP",
  "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_POWER_UPDATE", "UNIT_PET",
}
for _, ev in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET",
  "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP",
  "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_POWER_UPDATE", "UNIT_PET" }) do EVENT_FEATURE[ev] = "AB-1" end
for _, ev in ipairs(UNIT_EVENTS) do EVENTS[#EVENTS + 1] = ev end
local IS_UNIT_EVENT = {}
for _, ev in ipairs(UNIT_EVENTS) do IS_UNIT_EVENT[ev] = true end

-- Chat events whose text we test against patterns built from the client's own strings (match yes/no only).
local CHAT_PATTERNS = {
  -- self lines first; then crafted items and other players' loot (2026-11-14: 177 of 307 loot lines matched nothing)
  CHAT_MSG_LOOT = { "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF",
    "LOOT_ITEM_CREATED_SELF_MULTIPLE", "LOOT_ITEM_CREATED_SELF", "LOOT_ITEM_MULTIPLE", "LOOT_ITEM" },
  CHAT_MSG_MONEY = { "YOU_LOOT_MONEY", "LOOT_MONEY_SPLIT" },
  CHAT_MSG_COMBAT_XP_GAIN = { "COMBATLOG_XPGAIN_FIRSTPERSON", "COMBATLOG_XPGAIN_FIRSTPERSON_UNNAMED" },
  CHAT_MSG_COMBAT_FACTION_CHANGE = { "FACTION_STANDING_INCREASED", "FACTION_STANDING_DECREASED" },
}
-- Lines that carry a suffix after the formatted part ("(+75 exp Rested bonus)"): match without the end anchor, as
-- Farmer's parser does.
local OPEN_END = { CHAT_MSG_COMBAT_XP_GAIN = true, CHAT_MSG_COMBAT_FACTION_CHANGE = true }
-- Events whose first argument is a small enum worth counting (interaction type: which window; the encounter's ID,
-- a game ID like a zone's; the message type of an error or info line: Farmer's leftovers, AD-1's objective lines).
-- At most ARG1_CAP distinct values per event.
local COUNT_ARG1 = { PLAYER_INTERACTION_MANAGER_FRAME_SHOW = true, PLAYER_INTERACTION_MANAGER_FRAME_HIDE = true,
  ENCOUNTER_START = true, ENCOUNTER_END = true, BOSS_KILL = true, UI_ERROR_MESSAGE = true, UI_INFO_MESSAGE = true }
local ARG1_CAP = 60

local compiled = {}
local function patternsFor(event)
  local names = CHAT_PATTERNS[event]
  if not names then return nil end
  if not compiled[event] then
    local list = {}
    for _, name in ipairs(names) do
      local p = HardCounters:ChatPattern(G(name))
      if p and OPEN_END[event] then p = p:gsub("%$$", "") end
      if p then list[#list + 1] = { name, p } end
    end
    compiled[event] = list
  end
  return compiled[event]
end

local SIG_SAMPLES = 3

local function recordEvent(event, ...)
  local e = P().events[event]
  if not e then e = { fires = {}, samples = 0, secretArgs = 0, matched = {}, unmatched = 0 }; P().events[event] = e end
  local inst = W.instanceType()
  e.fires[inst] = (e.fires[inst] or 0) + 1
  local n = select("#", ...)
  local anySecret = false
  for i = 1, n do if W.isSecret((select(i, ...))) then anySecret = true; break end end
  if anySecret then e.secretArgs = e.secretArgs + 1 end
  if e.samples < SIG_SAMPLES then
    e.samples = e.samples + 1
    local parts = {}
    for i = 1, math.min(n, 8) do parts[#parts + 1] = describe((select(i, ...))) end
    e.sig = table.concat(parts, ",")
  end
  if COUNT_ARG1[event] then
    local a1 = ...
    if type(a1) == "number" and not W.isSecret(a1) then
      e.arg1 = e.arg1 or {}
      if e.arg1[a1] == nil then
        if (e.arg1n or 0) >= ARG1_CAP then e.arg1over = (e.arg1over or 0) + 1; a1 = nil
        else e.arg1n = (e.arg1n or 0) + 1 end
      end
      if a1 ~= nil then e.arg1[a1] = (e.arg1[a1] or 0) + 1 end
    end
  end
  local pats = patternsFor(event)
  local msg = ...
  if pats and type(msg) == "string" and not W.isSecret(msg) then
    local hit
    for _, p in ipairs(pats) do
      if msg:match(p[2]) then hit = p[1]; break end
    end
    if hit then e.matched[hit] = (e.matched[hit] or 0) + 1 else e.unmatched = e.unmatched + 1 end
    -- FM-9: which fields of our own looted item links are filled (field numbers only, never the link)
    if event == "CHAT_MSG_LOOT" and hit then
      local link = msg:match("|H(item:[^|]+)|h")
      if link then
        local filled, i = {}, 0
        for field in (link .. ":"):gmatch("([^:]*):") do
          i = i + 1
          if i > 1 and field ~= "" then filled[#filled + 1] = tostring(i - 1) end
        end
        local shape = table.concat(filled, ",")
        P().links[shape] = (P().links[shape] or 0) + 1
      end
    end
  end
end

-- Loading-screen heartbeat: does addon code run (OnUpdate frames) during loading screens?
local heart = CreateFrame("Frame")
local framesDuring = 0
heart:Hide()
heart:SetScript("OnUpdate", function() framesDuring = framesDuring + 1 end)

local function onLoading(event)
  local L = P().loading
  if event == "LOADING_SCREEN_ENABLED" then
    framesDuring = 0
    heart:Show()
  else
    heart:Hide()
    L.screens = (L.screens or 0) + 1
    L.lastFrames = framesDuring
    if framesDuring > (L.maxFrames or 0) then L.maxFrames = framesDuring end
    if framesDuring > 0 then L.withFrames = (L.withFrames or 0) + 1 end
  end
end

--- Run one function probe and keep its result (the newest 5 per probe). Returns its status.
local function runOne(pr, t, ctx)
  local success, status, detail = pcall(pr[2])
  if not success then status, detail = "error", tostring(status) end
  local funcs = P().funcs
  local h = funcs[pr[1]] or {}
  funcs[pr[1]] = h
  h[#h + 1] = { t = t, status = status, detail = detail, ctx = ctx }
  while #h > 5 do table.remove(h, 1) end
  return status
end

--- Run one function probe by name now (a probe whose answer comes from an event: HC-42's Edit Mode).
function ns.RunProbe(name)
  for _, pr in ipairs(FUNCS) do
    if pr[1] == name then return runOne(pr, W.now(), ns.contextLine()) end
  end
  return nil
end

--- Run the function probes now, with context; keeps the newest 5 results per probe.
function ns.RunProbes()
  local ctx = ns.contextLine()
  local t = W.now()
  local ok, fail = 0, 0
  for _, pr in ipairs(FUNCS) do
    if runOne(pr, t, ctx) == "ok" then ok = ok + 1 else fail = fail + 1 end
  end
  local strings = P().strings
  P().stringsWas = type(P().stringsWas) == "table" and P().stringsWas or {}
  for _, name in ipairs(STRINGS) do
    local v = G(name)
    local now = type(v) == "string" and v or ("<" .. describe(v) .. ">")
    -- (HC-70) a client string that changed since the last run (a patch): its status says "changed", with the old one
    if strings[name] ~= nil and strings[name] ~= now then P().stringsWas[name] = { was = strings[name], t = t } end
    strings[name] = now
  end
  P().lastRun = { t = t, ctx = ctx, ok = ok, other = fail }
  B.Log("info", "Diag", "probes: %d ok, %d not ok (%s); /reload to save", ok, fail, ctx)
  return ok, fail
end

---------------------------------------------------------------------------
-- CS-15 (2026-12-03, for 0.5.0-beta4): the events readings against a target would listen to, and two passive
-- tallies kept across loads in HardCountersDiagDB.probes.cs15:
--   flips    a target turning attackable (a duel's countdown ending, a neutral mob turning): which event said so
--   outcomes UNIT_COMBAT (the floating combat text's event: not the combat log, which is forbidden) for you and your
--            target, counted by what happened (MISS, DODGE, PARRY, BLOCK, WOUND, ...), its flag (CRITICAL, CRUSHING,
--            GLANCING) and the level difference: [unit][solo|group][diff][event][flag]. The amount is secret by the
--            docs and never read. Hits on you count against your target's level only when it targets you; hits on
--            your target are everyone's (solo counts are yours). Over weeks this measures miss, dodge, crit and
--            crushing rates against levels (CS-7) where nothing else can.
-- Counts and words only. If Forever forbids UNIT_COMBAT as it does the combat log, registering it is refused (once,
-- possibly with Blizzard's "blocked" notice) and missingEvents says so.
---------------------------------------------------------------------------

local CS15_EVENTS = { "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "DUEL_REQUESTED", "DUEL_FINISHED" }
local CS15_UNIT_EVENTS = {
  { "UNIT_TARGET", "target", "focus" }, { "UNIT_LEVEL", "target", "focus" },
  { "UNIT_CLASSIFICATION_CHANGED", "target", "focus" }, { "UNIT_FACTION", "target", "focus" },
  { "UNIT_FLAGS", "target", "focus" }, { "UNIT_COMBAT", "player", "target" },
}
ns.CS15_EVENTS, ns.CS15_UNIT_EVENTS = CS15_EVENTS, CS15_UNIT_EVENTS

local cs15                                     -- HardCountersDiagDB.probes.cs15
local wasAttackable                            -- the target's UnitCanAttack at the last look (nil: unknown)

--- f(...) when plain, else nil (missing, an error or a secret).
local function plainOr(f, ...)
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f, ...)
  if not ok or W.isSecret(v) then return nil end
  return v
end

local function attackable(unit)
  if plainOr(G("UnitExists"), unit) ~= true then return false end
  return plainOr(G("UnitCanAttack"), "player", unit) == true
end

--- The level-difference key of a unit: -3 … 3, "low", "high", "boss" (a skull that is a boss), "?" (unknown).
local function diffKey(unit)
  local lvl, mine = plainOr(G("UnitLevel"), unit), plainOr(G("UnitLevel"), "player")
  if type(lvl) ~= "number" or type(mine) ~= "number" then return "?" end
  if lvl <= 0 then
    if plainOr(G("UnitClassification"), unit) == "worldboss" or plainOr(G("UnitIsBossMob"), unit) == true then
      return "boss"
    end
    return "high"
  end
  local d = lvl - mine
  if d < -3 then return "low" elseif d > 3 then return "high" end
  return d
end

local function bump(t, ...)
  local n = select("#", ...)
  for i = 1, n - 1 do
    local k = select(i, ...)
    local sub = t[k]
    if type(sub) ~= "table" then sub = {}; t[k] = sub end
    t = sub
  end
  local last = select(n, ...)
  t[last] = (t[last] or 0) + 1
end

local function onUnitCombat(unit, what, flag)
  -- (through cs15 itself: a cleared sampler has lost its subtables, bump makes them again)
  if W.isSecret(unit) then bump(cs15, "outcomes", "secret"); return end
  if unit ~= "player" and unit ~= "target" then return end
  local key
  if unit == "target" then
    key = diffKey("target")
  elseif attackable("target") and plainOr(G("UnitIsUnit"), "targettarget", "player") == true then
    key = diffKey("target")                    -- (your target is hitting you)
  else
    key = "?"
  end
  local side = plainOr(G("IsInGroup")) == true and "group" or "solo"
  if W.isSecret(what) or type(what) ~= "string" then what = "secret" end
  if W.isSecret(flag) then flag = "secret" elseif type(flag) ~= "string" or flag == "" then flag = "-" end
  bump(cs15, "outcomes", unit, side, key, what, flag)
end

local function onCs15(event, unit, ...)
  if event == "PLAYER_TARGET_CHANGED" then
    wasAttackable = attackable("target")
  elseif (event == "UNIT_FACTION" or event == "UNIT_FLAGS") and unit == "target" then
    local now = attackable("target")
    if wasAttackable == false and now then
      bump(cs15, "flips", event, plainOr(G("UnitIsPlayer"), "target") == true and "player" or "npc")
    end
    wasAttackable = now
  elseif event == "UNIT_COMBAT" then
    onUnitCombat(unit, ...)
  end
end

ns.Cs15Event = onCs15                          -- (tests: the fake client has no RegisterUnitEvent)

local function startCs15(p)
  if type(p.cs15) ~= "table" then p.cs15 = {} end
  cs15 = p.cs15                                -- (flips and outcomes appear with their first count, as bosses' do)
  local f = CreateFrame("Frame")
  for _, ev in ipairs(CS15_EVENTS) do
    if not pcall(f.RegisterEvent, f, ev) then p.missingEvents[ev] = true end
  end
  for _, e in ipairs(CS15_UNIT_EVENTS) do
    -- only for these units: UNIT_FLAGS and UNIT_COMBAT fire for every unit around you otherwise
    if not (f.RegisterUnitEvent and pcall(f.RegisterUnitEvent, f, e[1], e[2], e[3])) then p.missingEvents[e[1]] = true end
  end
  f:SetScript("OnEvent", function(_, event, ...)
    local ok, err = pcall(recordEvent, event, ...)
    if not ok then B.Log("warn", "Diag", "probe %s failed: %s", event, tostring(err)) end
    local ok2, err2 = pcall(onCs15, event, ...)
    if not ok2 then B.Log("warn", "Diag", "CS-15 probe %s failed: %s", event, tostring(err2)) end
  end)
end

---------------------------------------------------------------------------
-- HC-101 (marks, 2026-12-13): can an addon tell a boss fight on Forever? Two ways, counted across loads in
-- HardCountersDiagDB.probes.bosses, by instance type:
--   encounters  ENCOUNTER_START and ENCOUNTER_END, a scripted boss's edges whatever you target: [inst][start], and
--               each end by its result: kill, wipe, "secret", or "?" when the flag is something else
--   units       how target and boss1 read 2 s into an encounter ("encounter") and 2 s into every fight inside an
--               instance ("fight"): [inst][when][unit]["<UnitClassification>/<UnitIsBossMob>"], or none, secret,
--               missing, error. Says whether a dungeon boss reads as a boss, and whether boss1 is there without
--               the encounter events
-- The four events are in EVENTS too (fires, argument types, secretness; encounter IDs counted as arg1). Counts, words
-- and game IDs only: never a name.
---------------------------------------------------------------------------
local BOSS_UNITS = { "target", "boss1" }
local bosses                                   -- HardCountersDiagDB.probes.bosses

--- "<classification>/<boss flag>" for a unit, or why not.
local function bossKey(unit)
  local okE, e = pcall(G("UnitExists") or function() return nil end, unit)
  if not okE then return "error" end
  if W.isSecret(e) then return "secret" end
  if not e then return "none" end
  local function word(name)
    local fn = G(name)
    if type(fn) ~= "function" then return "missing" end
    local ok, v = pcall(fn, unit)
    if not ok then return "error" end
    if W.isSecret(v) then return "secret" end
    return tostring(v)
  end
  return word("UnitClassification") .. "/" .. word("UnitIsBossMob")
end

local function sampleBossUnits(when)
  local inst = W.instanceType()
  for _, unit in ipairs(BOSS_UNITS) do bump(bosses, "units", inst, when, unit, bossKey(unit)) end
end

local function onBossEvent(event, ...)
  if not bosses then return end
  local inst = W.instanceType()
  if event == "ENCOUNTER_START" then
    bump(bosses, "encounters", inst, "start")
    B.Wow.after(2, function() pcall(sampleBossUnits, "encounter") end)
  elseif event == "ENCOUNTER_END" then
    local success = select(5, ...)              -- encounterID, name, difficultyID, groupSize, success
    local r
    if W.isSecret(success) then r = "secret"
    elseif success == 1 or success == true then r = "kill"
    elseif success == 0 or success == false then r = "wipe"
    else r = "?" end
    bump(bosses, "encounters", inst, r)
  elseif event == "PLAYER_REGEN_DISABLED" and inst ~= "none" then
    B.Wow.after(2, function() pcall(sampleBossUnits, "fight") end)
  end
end

ns.BossEvent = onBossEvent                     -- (tests)

local function startBosses(p)
  if type(p.bosses) ~= "table" then p.bosses = {} end
  bosses = p.bosses                            -- (its tables appear with the first count: "never fired" till then)
end

---------------------------------------------------------------------------
-- AB-1 (Abilities, planned 2026-12-16): the player's casts as flat counts in HardCountersDiagDB.probes.ab1, across
-- loads. A START pairs with the outcome that follows it (succeeded, failed, failed quietly, interrupted); a
-- SUCCEEDED with no START is an instant; STOP is counted by whether it came while the cast was still open (before
-- its outcome) or after. Per event: the spell-ID argument plain or secret, in and out of combat (a secret one is
-- never compared). At each SUCCEEDED, UnitPower("player") plain or secret by combat, whether a UNIT_POWER_UPDATE came
-- first, and, when the read before (at the START for a cast, the previous read for an instant) and the one after are
-- both plain, whether the drop equals the spell's listed cost: costCast/costInstant Yes, No, Unknown. The pet's
-- UNIT_SPELLCAST_SUCCEEDED is counted on a frame of its own (petSucceeded). Counts only: no spell IDs are kept here
-- (TR-6 keeps those), and nothing is allocated per event.
---------------------------------------------------------------------------
local AB1_V = 1
local ab1                                      -- HardCountersDiagDB.probes.ab1
local abState = { open = false, before = nil, last = nil, powerFirst = false }
local AB1_EVENTS = { UNIT_SPELLCAST_START = true, UNIT_SPELLCAST_STOP = true, UNIT_SPELLCAST_FAILED = true,
  UNIT_SPELLCAST_FAILED_QUIET = true, UNIT_SPELLCAST_INTERRUPTED = true, UNIT_SPELLCAST_DELAYED = true,
  UNIT_SPELLCAST_CHANNEL_START = true, UNIT_SPELLCAST_CHANNEL_STOP = true, UNIT_SPELLCAST_CHANNEL_UPDATE = true,
  UNIT_SPELLCAST_SUCCEEDED = true, UNIT_POWER_UPDATE = true }
-- the outcome of an open cast, and of one with no START
local AB1_CLOSE = { UNIT_SPELLCAST_FAILED = "failed", UNIT_SPELLCAST_FAILED_QUIET = "failedQuiet",
  UNIT_SPELLCAST_INTERRUPTED = "interrupted" }
local AB1_LOOSE = { UNIT_SPELLCAST_FAILED = "failedLoose", UNIT_SPELLCAST_FAILED_QUIET = "failedQuietLoose",
  UNIT_SPELLCAST_INTERRUPTED = "interruptedLoose" }
local AB1_COUNT = { UNIT_SPELLCAST_DELAYED = "delayed", UNIT_SPELLCAST_CHANNEL_START = "channels",
  UNIT_SPELLCAST_CHANNEL_STOP = "channelStops", UNIT_SPELLCAST_CHANNEL_UPDATE = "channelUpdates" }

local function abInc(k) ab1[k] = (ab1[k] or 0) + 1 end

--- UnitPower("player") when plain (counted plain or secret by combat), else nil.
local function abPower(inCombat)
  local fn = _G.UnitPower
  if type(fn) ~= "function" then abInc("powerMissing"); return nil end
  local ok, v = pcall(fn, "player")
  if not ok then abInc("powerError"); return nil end
  if W.isSecret(v) then abInc(inCombat and "powerSecretIn" or "powerSecretOut"); return nil end
  abInc(inCombat and "powerPlainIn" or "powerPlainOut")
  if type(v) == "number" then return v end
  return nil
end

--- A spell's listed cost (its first cost entry; 0 when none is listed), or nil when unknown.
local function abCost(spellID)
  local CS = _G.C_Spell
  local fn = type(CS) == "table" and CS.GetSpellPowerCost or _G.GetSpellPowerCost
  if type(fn) ~= "function" then return nil end
  local ok, list = pcall(fn, spellID)
  if not ok or type(list) ~= "table" or W.isSecret(list) then return nil end
  local e = list[1]
  if e == nil then return 0 end
  if type(e) ~= "table" or W.isSecret(e) then return nil end
  local c = e.cost
  if type(c) ~= "number" or W.isSecret(c) then return nil end
  return c
end

local function ab1Event(event, unit, _, spellID)
  if not ab1 then return end
  if W.isSecret(unit) then abInc("unitSecret"); return end
  if unit == "pet" then
    if event == "UNIT_SPELLCAST_SUCCEEDED" then abInc("petSucceeded") end
    return
  end
  if unit ~= "player" then return end
  if event == "UNIT_POWER_UPDATE" then abState.powerFirst = true; return end
  local okC, c = pcall(W.inCombat)
  local inCombat = okC and c or false
  local plainId = false
  if W.isSecret(spellID) then abInc(inCombat and "idSecretIn" or "idSecretOut")
  elseif type(spellID) == "number" then plainId = true; abInc(inCombat and "idPlainIn" or "idPlainOut")
  else abInc("idOther") end
  if event == "UNIT_SPELLCAST_START" then
    if abState.open then abInc("startNoOutcome") end
    abInc("started")
    abState.open, abState.powerFirst = true, false
    abState.before = abPower(inCombat)
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    local paired = abState.open
    abState.open = false
    abInc(paired and "succeeded" or "instant")
    if abState.powerFirst then abInc("powerEventFirst") end
    abState.powerFirst = false
    local before = paired and abState.before or abState.last
    local after = abPower(inCombat)
    if before and after then
      local cost = plainId and abCost(spellID) or nil
      local key
      if cost == nil then key = paired and "costCastUnknown" or "costInstantUnknown"
      elseif before - after == cost then key = paired and "costCastYes" or "costInstantYes"
      else key = paired and "costCastNo" or "costInstantNo" end
      abInc(key)
    end
    abState.before, abState.last = nil, after
  elseif AB1_CLOSE[event] then
    if abState.open then abInc(AB1_CLOSE[event]) else abInc(AB1_LOOSE[event]) end
    abState.open, abState.before = false, nil
  elseif event == "UNIT_SPELLCAST_STOP" then
    abInc(abState.open and "stopOpen" or "stopAfter")
  elseif AB1_COUNT[event] then
    abInc(AB1_COUNT[event])
  end
end

ns.Ab1Event = ab1Event                         -- (tests: the fake client's RegisterUnitEvent registers nothing)

local function startAb1(p)
  if type(p.ab1) ~= "table" or p.ab1.v ~= AB1_V then p.ab1 = { v = AB1_V } end
  ab1 = p.ab1
  abState.open, abState.before, abState.last, abState.powerFirst = false, nil, nil, false
  -- the pet's casts on a frame of their own: the main frame's UNIT_SPELLCAST_SUCCEEDED is the player's only, and
  -- without RegisterUnitEvent a plain registration would bring every unit's casts
  local f = CreateFrame("Frame")
  if f.RegisterUnitEvent and pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_SUCCEEDED", "pet") then
    ab1.reg = "ok"
    f:SetScript("OnEvent", function(_, event, ...) pcall(ab1Event, event, ...) end)
  else
    ab1.reg = "no RegisterUnitEvent"
  end
end

---------------------------------------------------------------------------
-- UI-1 (2026-12-18, the user: "when i am switching to parchment based panels there's a noticeable delay"): how long
-- each tab of the Hard Counters window takes to open, in HardCountersDiagDB.probes.tabs.loads: the last five loads,
-- newest last, each { t = when it began, by = { [tab id] = { n (openings), build (its first drawing, once),
-- show / showMax / showSum (its onShow: last, worst, total), frame / frameMax / frameSum (the longer of the two
-- frames after it: where the game lays text out and draws it) } } }, in whole milliseconds. Kept by load so a
-- change of ours can be told from the load before it. Window ids and numbers only.
---------------------------------------------------------------------------

local TAB_LOADS = 5
local tabs                                     -- HardCountersDiagDB.probes.tabs
local tabLoad                                  -- this load's record, made at the first opening

local function wholeMs(v)
  v = tonumber(v) or 0
  if v < 0 then v = 0 end
  return math.floor(v + 0.5)
end

local function tabOpened(id, buildMs, showMs, frameMs)
  if not tabs or type(id) ~= "string" then return end
  if not tabLoad or tabs.loads == nil then     -- (nil: the sampler was cleared; start this load's record again)
    tabs.loads = type(tabs.loads) == "table" and tabs.loads or {}
    tabLoad = { t = W.now(), by = {} }
    tabs.loads[#tabs.loads + 1] = tabLoad
    while #tabs.loads > TAB_LOADS do table.remove(tabs.loads, 1) end
  end
  local t = tabLoad.by[id]
  if not t then t = { n = 0, showMax = 0, showSum = 0, frameMax = 0, frameSum = 0 }; tabLoad.by[id] = t end
  local build, show, frame = wholeMs(buildMs), wholeMs(showMs), wholeMs(frameMs)
  t.n = t.n + 1
  if build > 0 then t.build = build end
  t.show, t.frame = show, frame
  t.showSum, t.frameSum = t.showSum + show, t.frameSum + frame
  if show > t.showMax then t.showMax = show end
  if frame > t.frameMax then t.frameMax = frame end
  B.Log("info", "Diag", "tab %s opened: build %d ms, onShow %d ms, the slowest frame after %d ms", id, build, show, frame)
end
ns.TabOpened = tabOpened                       -- (tests)

local function startTabs(p)
  p.tabs = type(p.tabs) == "table" and p.tabs or {}
  tabs = p.tabs
  tabLoad = nil
  tabs.v = 1
  if type(B.OnTabOpened) == "function" then
    B.OnTabOpened(tabOpened)
    tabs.reg = "ok"
  else
    tabs.reg = "no hook"                       -- (a Hard Counters older than this Diagnostics)
  end
end

FUNCS[#FUNCS + 1] = { "UI-1 tab opening times", function()
  local t = tabs or {}
  local load = tabLoad
  if not load then return t.reg == "ok" and "ok" or "missing", format("listening=%s; no tab opened in this load yet", tostring(t.reg)) end
  local ids, parts = {}, {}
  for id in pairs(load.by) do ids[#ids + 1] = id end
  table.sort(ids, function(a, b) return load.by[a].frameMax > load.by[b].frameMax end)
  for _, id in ipairs(ids) do
    local r = load.by[id]
    parts[#parts + 1] = format("%s n=%d build=%s show=%d/%d frame=%d/%d", id, r.n, tostring(r.build or "-"),
      math.floor(r.showSum / r.n + 0.5), r.showMax, math.floor(r.frameSum / r.n + 0.5), r.frameMax)
  end
  return "ok", "ms, mean/worst, slowest first: " .. table.concat(parts, "; ")
end }

function ns.StartProbes()
  local db = HardCountersDiagDB
  db.probes = type(db.probes) == "table" and db.probes or {}
  local p = db.probes
  p.funcs, p.events, p.strings = p.funcs or {}, p.events or {}, p.strings or {}
  p.loading, p.links, p.missingEvents = p.loading or {}, p.links or {}, p.missingEvents or {}
  -- HC-42 (c): counts carry across loads; how it registered is this load's
  p.editMode = type(p.editMode) == "table" and p.editMode or {}
  editMode = p.editMode
  editMode.reg, editMode.hook = nil, nil
  local okE, errE = pcall(listenEditMode)
  if not okE then B.Log("warn", "Diag", "Edit Mode probe failed: %s", tostring(errE)) end
  local okT6, errT6 = pcall(startTr6, p)
  if not okT6 then B.Log("warn", "Diag", "TR-6 probes failed to start: %s", tostring(errT6)) end
  local okT, errT = pcall(startTravel, p)
  if not okT then B.Log("warn", "Diag", "travel sampler failed to start: %s", tostring(errT)) end
  local okC, errC = pcall(startCs15, p)
  if not okC then B.Log("warn", "Diag", "CS-15 probes failed to start: %s", tostring(errC)) end
  local okB, errB = pcall(startBosses, p)
  if not okB then B.Log("warn", "Diag", "boss probes failed to start: %s", tostring(errB)) end
  local okA, errA = pcall(startAb1, p)
  if not okA then B.Log("warn", "Diag", "AB-1 sampler failed to start: %s", tostring(errA)) end
  local okU, errU = pcall(startTabs, p)
  if not okU then B.Log("warn", "Diag", "UI-1 tab timer failed to start: %s", tostring(errU)) end
  local f = CreateFrame("Frame")
  for _, ev in ipairs(EVENTS) do
    local ok
    if IS_UNIT_EVENT[ev] and f.RegisterUnitEvent then ok = pcall(f.RegisterUnitEvent, f, ev, "player")
    else ok = pcall(f.RegisterEvent, f, ev) end
    if not ok then p.missingEvents[ev] = true end
  end
  local autoRan, combatRan, meterRan = false, false, false
  -- (0.4.0) Hard Counters' field notes (Core/FieldNotes.lua): at a level gained, on leaving an instance and after a
  -- caught error, the probes run again (at most once every five minutes), and the first error of a session also
  -- saves the log as a snapshot, so a report made later still says what led to it
  local lastAuto, errorSnap = 0, false
  if B.OnFieldNote then
    B.OnFieldNote(function(moment)
      if moment ~= "level" and moment ~= "leave" and moment ~= "error" then return end
      if moment == "error" and not errorSnap and ns.Snapshot and ns.LogText then
        errorSnap = true
        pcall(ns.Snapshot, "Log (automatic: first error)", ns.LogText())
      end
      local now = B.Wow.now()
      if now - lastAuto < 300 then return end
      lastAuto = now
      B.Wow.after(3, function()
        local okRun, errRun = pcall(ns.RunProbes)
        if not okRun then B.Log("warn", "Diag", "field-note probe run failed: %s", tostring(errRun)) end
      end)
    end)
  end
  f:SetScript("OnEvent", function(_, event, ...)
    local ok, err = pcall(recordEvent, event, ...)
    if not ok then B.Log("warn", "Diag", "probe %s failed: %s", event, tostring(err)) end
    if event == "LOADING_SCREEN_ENABLED" or event == "LOADING_SCREEN_DISABLED" then onLoading(event) end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then pcall(travelCast, ...) end
    if AB1_EVENTS[event] then pcall(ab1Event, event, ...) end
    if event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED_NEW_AREA" then pcall(travelArea) end
    if event == "TAXIMAP_OPENED" then pcall(travelTaxiMap) end
    if DEATH_WORDS[event] then pcall(t6DeathEvent, event) end
    if event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED_NEW_AREA" then pcall(t6ZoneEvent) end
    if event == "PLAYER_ENTERING_WORLD" then pcall(hookEditMode) end   -- the manager frame may load late
    if event == "ENCOUNTER_START" or event == "ENCOUNTER_END" or event == "PLAYER_REGEN_DISABLED" then
      local okBoss, errBoss = pcall(onBossEvent, event, ...)
      if not okBoss then B.Log("warn", "Diag", "boss probe %s failed: %s", event, tostring(errBoss)) end
    end
    -- CS-1: are stat values secret in combat? Run the probes once per login/reload a moment into the first fight.
    if event == "PLAYER_REGEN_DISABLED" and not combatRan then
      combatRan = true
      B.Wow.after(2, function()
        local okRun, errRun = pcall(ns.RunProbes)
        if not okRun then B.Log("warn", "Diag", "combat probe run failed: %s", tostring(errRun)) end
      end)
    end
    -- AB-1: the damage meter's sessions once that first fight is over (3 s after it ends, once per load)
    if event == "PLAYER_REGEN_ENABLED" and combatRan and not meterRan then
      meterRan = true
      B.Wow.after(3, function()
        local okRun, errRun = pcall(ns.RunProbe, "AB-1 damage meter")
        if not okRun then B.Log("warn", "Diag", "damage meter probe run failed: %s", tostring(errRun)) end
      end)
    end
    -- the first in-game run never pressed "Run probes": run the function probes once per login/reload by themselves
    -- ... and again on each entry into an instance (run 2: nobody pressed it inside the dungeon either)
    local inside = false
    if event == "PLAYER_ENTERING_WORLD" then
      local okI, kind = pcall(B.Wow.instanceType)
      inside = okI and kind ~= nil and kind ~= "none"
    end
    if event == "PLAYER_ENTERING_WORLD" and (not autoRan or inside) then
      autoRan = true
      B.Wow.after(10, function()
        local okRun, errRun = pcall(ns.RunProbes)
        if not okRun then B.Log("warn", "Diag", "automatic probe run failed: %s", tostring(errRun)) end
      end)
    end
  end)
end

function ns.ProbesText()
  local p = HardCountersDiagDB.probes
  if not p then return "probes not started" end
  local out = {}
  local lr = p.lastRun
  out[#out + 1] = lr and format("last run %s: %d ok, %d not ok (%s)", ns.clock(lr.t), lr.ok, lr.other, lr.ctx)
    or "function probes not run yet: press Run probes"
  out[#out + 1] = ""
  out[#out + 1] = "FUNCTIONS"
  for _, pr in ipairs(FUNCS) do
    local h = p.funcs[pr[1]]
    local r = h and h[#h]
    out[#out + 1] = format("  %-44s %s", pr[1], r and (r.status .. "  " .. tostring(r.detail)) or "-")
  end
  out[#out + 1] = ""
  out[#out + 1] = "EVENTS (fires by instance type; arg types of the latest sample)"
  for _, ev in ipairs(EVENTS) do
    local e = p.events[ev]
    if p.missingEvents[ev] then
      out[#out + 1] = format("  %-34s MISSING (RegisterEvent failed)", ev)
    elseif e then
      local fires = {}
      for k, v in pairs(e.fires) do fires[#fires + 1] = k .. "=" .. v end
      table.sort(fires)
      local m = {}
      for k, v in pairs(e.matched) do m[#m + 1] = k .. "=" .. v end
      out[#out + 1] = format("  %-34s %s  sig=%s%s%s", ev, table.concat(fires, " "), tostring(e.sig),
        e.secretArgs > 0 and ("  SECRET x" .. e.secretArgs) or "",
        (#m > 0 or e.unmatched > 0) and ("  matched{" .. table.concat(m, " ") .. "} unmatched=" .. e.unmatched) or "")
      if e.arg1 then
        local a = {}
        for k, v in pairs(e.arg1) do a[#a + 1] = tostring(k) .. "=" .. v end
        table.sort(a)
        out[#out] = out[#out] .. "  arg1{" .. table.concat(a, " ") .. "}"
      end
    else
      out[#out + 1] = format("  %-34s (not seen)", ev)
    end
  end
  local L = p.loading
  out[#out + 1] = ""
  out[#out + 1] = format("LOADING SCREENS: %d seen, %d with OnUpdate frames during them, max %d frames",
    L.screens or 0, L.withFrames or 0, L.maxFrames or 0)
  out[#out + 1] = "ITEM LINK FIELDS FILLED (field numbers after the item ID: count)"
  for shape, n in pairs(p.links) do out[#out + 1] = format("  [%s]: %d", shape, n) end
  out[#out + 1] = ""
  out[#out + 1] = "GLOBAL STRINGS"
  for _, name in ipairs(STRINGS) do out[#out + 1] = format("  %-38s %s", name, tostring(p.strings[name] or "-")) end
  return table.concat(out, "\n")
end

---------------------------------------------------------------------------
-- The probe list (HC-70, DESIGN §17.4; the playtest's note #7, decided by the user 2026-11-23): every probe as one
-- record, for the Diagnostics tab's browser and its Copy. Kinds: "function" (an API check run on demand, the last 5
-- runs kept), "event" (fires counted by instance type), "string" (a client string's value), "sampler" (a sampler's
-- running tables: travel, TR-6, loading screens, item links, Edit Mode). Feature: the queue id a probe serves
-- ("TR-6", "CS-8"), from its name, else "Core". Statuses: ok; missing (no such API or event); error (it failed);
-- changed (different from the previous run); secret (a protected value came back); never fired (an event or a
-- sampler with nothing yet); not run yet.
---------------------------------------------------------------------------

ns.PROBE_KINDS = { "function", "event", "string", "sampler" }
ns.PROBE_STATUSES = { "ok", "missing", "error", "changed", "secret", "never fired", "not run yet" }

-- { title, key in HardCountersDiagDB.probes, feature }; their own fields to keep when cleared (versions, this
-- load's registration state)
local SAMPLERS = {
  { "Travel sampler", "travel", "TR-1" },
  { "TR-6 sampler", "tr6", "TR-6" },
  { "Loading screens", "loading", "Core" },
  { "Item link fields", "links", "Core" },
  { "Edit Mode", "editMode", "HC-42" },
  { "Boss fights", "bosses", "HC-101" },
  { "CS-15 target tallies", "cs15", "CS-15" },
  { "AB-1 casts", "ab1", "AB-1" },
  { "Tab opening times", "tabs", "UI-1" },
}
local KEEP_ON_CLEAR = { v = true, reg = true, hook = true }

local function featureOf(name) return name:match("^(%u%u%-%d+) ") or "Core" end

local function funcStatus(h)
  local r = type(h) == "table" and h[#h]
  if not r then return "not run yet" end
  local prev = h[#h - 1]
  if prev and (prev.status ~= r.status or tostring(prev.detail) ~= tostring(r.detail)) then return "changed" end
  if r.status == "secret" or (r.status == "ok" and tostring(r.detail):find("secret", 1, true)) then return "secret" end
  return tostring(r.status)
end

local function eventStatus(p, ev)
  if p.missingEvents[ev] then return "missing" end
  local e = p.events[ev]
  if not e then return "never fired" end
  if (e.secretArgs or 0) > 0 then return "secret" end
  return "ok"
end

local function stringStatus(p, name)
  local v = p.strings[name]
  if v == nil then return "not run yet" end
  if type(p.stringsWas) == "table" and p.stringsWas[name] then return "changed" end
  if v:sub(1, 1) == "<" then return "missing" end
  return "ok"
end

local function samplerStatus(p, key)
  local s = p[key]
  if type(s) ~= "table" then return "not run yet" end
  for k in pairs(s) do if not KEEP_ON_CLEAR[k] then return "ok" end end
  return "never fired"
end

--- Every probe, in order: functions, events, strings, samplers. { key, kind, name, feature, status, last (time of
--- the last run, functions only), runnable }.
function ns.ProbeList()
  local p = HardCountersDiagDB and HardCountersDiagDB.probes
  local out = {}
  if type(p) ~= "table" then return out end
  for _, pr in ipairs(FUNCS) do
    local h = p.funcs[pr[1]]
    local last = type(h) == "table" and h[#h]
    out[#out + 1] = { key = "function:" .. pr[1], kind = "function", name = pr[1], feature = featureOf(pr[1]),
      status = funcStatus(h), last = last and last.t, runnable = true }
  end
  for _, ev in ipairs(EVENTS) do
    out[#out + 1] = { key = "event:" .. ev, kind = "event", name = ev, feature = EVENT_FEATURE[ev] or "Core",
      status = eventStatus(p, ev) }
  end
  for _, name in ipairs(STRINGS) do
    out[#out + 1] = { key = "string:" .. name, kind = "string", name = name, feature = STRING_FEATURE[name] or "Core",
      status = stringStatus(p, name), runnable = true }
  end
  for _, s in ipairs(SAMPLERS) do
    out[#out + 1] = { key = "sampler:" .. s[2], kind = "sampler", name = s[1], field = s[2], feature = s[3],
      status = samplerStatus(p, s[2]) }
  end
  return out
end

local function dumpInto(v, ind, out, depth, cap)
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  for _, k in ipairs(keys) do
    if #out >= cap then out[#out + 1] = ind .. "..."; return end
    local x = v[k]
    if type(x) == "table" and depth < 3 then
      out[#out + 1] = ind .. tostring(k) .. ":"
      dumpInto(x, ind .. "  ", out, depth + 1, cap)
    else
      out[#out + 1] = ind .. tostring(k) .. " = " .. tostring(x)
    end
  end
end

--- What a probe holds, as lines (newest run first for a function).
function ns.ProbeLines(rec)
  local p = HardCountersDiagDB.probes
  local out = {}
  if rec.kind == "function" then
    local h = p.funcs[rec.name] or {}
    for i = #h, 1, -1 do
      local r = h[i]
      out[#out + 1] = format("%s  %s  %s  (%s)", ns.clock(r.t), tostring(r.status), tostring(r.detail), tostring(r.ctx))
    end
  elseif rec.kind == "event" then
    local e = p.events[rec.name]
    if p.missingEvents[rec.name] then out[#out + 1] = "RegisterEvent failed: this client has no such event"
    elseif e then
      local fires = {}
      for k, v in pairs(e.fires) do fires[#fires + 1] = k .. "=" .. v end
      table.sort(fires)
      out[#out + 1] = "fires by instance type: " .. table.concat(fires, " ")
      out[#out + 1] = "argument types (latest): " .. tostring(e.sig)
      if (e.secretArgs or 0) > 0 then out[#out + 1] = "secret arguments: " .. e.secretArgs end
      local m = {}
      for k, v in pairs(e.matched or {}) do m[#m + 1] = k .. "=" .. v end
      table.sort(m)
      if #m > 0 or (e.unmatched or 0) > 0 then
        out[#out + 1] = "chat patterns matched: " .. table.concat(m, " ") .. "  unmatched: " .. tostring(e.unmatched)
      end
    end
  elseif rec.kind == "string" then
    out[#out + 1] = tostring(p.strings[rec.name])
    local was = type(p.stringsWas) == "table" and p.stringsWas[rec.name]
    if was then out[#out + 1] = format("was until %s: %s", ns.clock(was.t), tostring(was.was)) end
  else
    local s = p[rec.field]
    if type(s) == "table" then dumpInto(s, "", out, 0, 60) end
  end
  return out
end

--- One probe as text (Copy).
function ns.ProbeText(rec)
  local out = { format("%s  [%s, %s]  %s", rec.name, rec.kind, rec.feature, rec.status) }
  for _, l in ipairs(ns.ProbeLines(rec)) do out[#out + 1] = "  " .. l end
  return table.concat(out, "\n")
end

--- Run one probe now: a function probe (with context), or a string read again. Returns its status.
function ns.RunProbeRecord(rec)
  if rec.kind == "function" then return ns.RunProbe(rec.name) end
  if rec.kind == "string" then
    local p = P()
    local v = G(rec.name)
    local now = type(v) == "string" and v or ("<" .. describe(v) .. ">")
    p.stringsWas = type(p.stringsWas) == "table" and p.stringsWas or {}
    if p.strings[rec.name] ~= nil and p.strings[rec.name] ~= now then p.stringsWas[rec.name] = { was = p.strings[rec.name], t = W.now() } end
    p.strings[rec.name] = now
    return stringStatus(p, rec.name)
  end
  return nil
end

--- Forget what a probe kept (a sampler's tables are emptied in place: it keeps counting into them).
function ns.ClearProbe(rec)
  local p = P()
  if rec.kind == "function" then p.funcs[rec.name] = nil
  elseif rec.kind == "event" then p.events[rec.name] = nil
  elseif rec.kind == "string" then
    p.strings[rec.name] = nil
    if type(p.stringsWas) == "table" then p.stringsWas[rec.name] = nil end
  elseif type(p[rec.field]) == "table" then
    local s = p[rec.field]
    for k in pairs(s) do if not KEEP_ON_CLEAR[k] then s[k] = nil end end
  end
end

function ns.ClearProbes()
  for _, rec in ipairs(ns.ProbeList()) do ns.ClearProbe(rec) end
  P().lastRun = nil
end

--- (HC-61) The probes' section of /hc report: the latest result of each function probe, the events, the client
--- strings and the samplers' tables, as kept (types, counts, statuses, game IDs; never coordinates, names or chat
--- text). The report drops samplers, events and strings in that order when it is over its size cap.
function ns.ReportSection()
  local p = HardCountersDiagDB and HardCountersDiagDB.probes
  if type(p) ~= "table" then return nil end
  local funcs = {}
  for _, pr in ipairs(FUNCS) do
    local h = p.funcs and p.funcs[pr[1]]
    local r = type(h) == "table" and h[#h]
    if r then funcs[pr[1]] = { s = r.status, d = r.detail, c = r.ctx, t = r.t, st = funcStatus(h) } end
  end
  local samplers = {}
  for _, s in ipairs(SAMPLERS) do
    if type(p[s[2]]) == "table" then samplers[s[2]] = p[s[2]] end
  end
  return {
    v = 1,
    lastRun = p.lastRun,
    funcs = funcs,
    events = p.events, missingEvents = next(p.missingEvents or {}) and p.missingEvents or nil,
    strings = p.strings, stringsWas = next(p.stringsWas or {}) and p.stringsWas or nil,
    samplers = samplers,
  }
end
