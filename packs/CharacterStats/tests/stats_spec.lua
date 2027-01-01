-- Character Stats phase 1 on the real Hard Counters engine (../../HardCounters), through its public API only.
local Env = require("env")
Env.ROOT = "../../HardCounters"

local GAME = {
  "UnitStat", "UnitHealthMax", "UnitPowerMax", "UnitAttackPower", "UnitRangedAttackPower", "GetCritChance",
  "GetHitModifier", "GetRangedCritChance", "GetSpellBonusDamage", "GetSpellBonusHealing", "GetSpellCritChance",
  "GetSpellHitModifier", "GetManaRegen", "UnitArmor", "GetDodgeChance", "GetParryChance", "GetBlockChance",
  "GetShieldBlock", "UnitClass", "GetInventoryItemID", "GetInventorySlotInfo", "C_SkillInfo", "GetItemInfoInstant",
  "UnitDamage", "UnitAttackSpeed", "UnitRangedDamage", "GetSpellPenetration", "UnitResistance", "GetInventoryItemDurability",
  "GetAverageItemLevel", "GetHealthRegen", "GetManaRegenFromSpirit", "GetMeleeHaste", "UnitSpellHaste", "C_Spell", "C_UnitAuras", "UnitPower",
  "UnitExists", "UnitCanAttack", "UnitIsPlayer", "UnitClassification", "UnitIsBossMob", "C_PaperDollInfo",
  "GetInventoryItemLink", "GetItemInfo", "GetDetailedItemLevelInfo",
}

local function boot(class)
  local env = Env.new()
  -- items: 2504 a bow (subclass 2), 1 a one-handed sword (7), 2 a shield (armour, class 4)
  local ITEMS = { [2504] = { 2, 2 }, [1] = { 2, 7 }, [2] = { 4, 6 } }
  local game = { class = class or "WARRIOR", combat = false, ranged = 2504, main = 1, off = 2,
    skills = { [43] = { 280, 300, 5 }, [45] = { 150, 300, 0 }, [95] = { 295, 300, 10 }, [162] = { 1, 300, 0 } },
    stats = { 50, 40, 60, 30, 35 }, school = { [2] = 10, [3] = 120, [4] = 5, [5] = 90, [6] = 40, [7] = 0 } }
  env.game = game
  local function v(x) if game.combat then return env:secretValue() end return x end
  _G.UnitStat = function(_, i) return game.stats[i] - 5, v(game.stats[i]), 5, 0 end
  _G.UnitHealthMax = function() return 1500 end
  _G.UnitPowerMax = function() return 900 end
  _G.UnitAttackPower = function() return v(300), v(40), v(-10) end
  _G.UnitRangedAttackPower = function() return v(200), v(0), v(0) end
  _G.GetCritChance = function() return v(5.5) end
  _G.GetHitModifier = function() return v(2) end
  _G.GetRangedCritChance = function() return v(4.25) end
  _G.GetSpellBonusDamage = function(s) return v(game.school[s]) end
  _G.GetSpellBonusHealing = function() return v(80) end
  _G.GetSpellCritChance = function(s) return v(s == 3 and 7 or 3) end
  _G.GetSpellHitModifier = function() return v(1) end
  _G.GetManaRegen = function() return v(2.5), v(0.5) end
  _G.UnitArmor = function() return 1000, v(1450), 1450, 0, 0 end
  _G.GetDodgeChance = function() return v(6) end
  _G.GetParryChance = function() return v(5) end
  _G.GetBlockChance = function() return v(4) end
  _G.GetShieldBlock = function() return v(30) end
  _G.UnitDamage = function() return v(40), v(60), v(20), v(30) end
  _G.UnitAttackSpeed = function() return v(2.5), game.off2 and v(1.25) or nil end
  _G.UnitRangedDamage = function() return v(3), v(30), v(54) end
  _G.GetSpellPenetration = function() return v(10) end
  _G.UnitResistance = function(_, school) return 0, v(school * 10), 0, 0 end
  _G.GetInventoryItemDurability = function(slot)
    if slot == 16 then return 30, 100 elseif slot == 5 then return 60, 80 end
  end
  _G.GetAverageItemLevel = function() return 40.5, 38.25 end
  -- (CS-28) what is worn: game.worn[slot] = { item level, quality, equip location }; nothing by default
  game.worn = {}
  _G.GetInventoryItemLink = function(_, slot) if game.worn[slot] then return v("|Hitem:" .. slot .. "|h[Item]|h") end end
  _G.GetItemInfo = function(link)
    local it = game.worn[tonumber(link:match("item:(%d+)"))]
    if not it or it.unloaded then return nil end
    return "Item", link, it[2], it[1], 0, "", "", 1, it[3]
  end
  _G.UnitClass = function() return "Class", game.class end
  _G.GetInventorySlotInfo = function() return 18 end
  _G.GetInventoryItemID = function(_, slot)
    if slot == 16 then return game.main elseif slot == 17 then return game.off end
    return game.ranged
  end
  _G.GetItemInfoInstant = function(id) local it = ITEMS[id]; if it then return id, nil, nil, nil, nil, it[1], it[2] end end
  _G.C_SkillInfo = { GetSkillLineInfoByID = function(id)
    local s = game.skills[id]
    if not s then return nil end
    return { name = "skill" .. id, skillID = id, rank = v(s[1]), maxRank = s[2], modifier = v(s[3]) }
  end }
  env:load()
  local ns = env.ns
  ns.AddSlash = function() end
  ns.AddOptions = function() end
  for _, f in ipairs({ "UI/Widgets.lua", "UI/BoardModel.lua" }) do
    assert(loadfile(Env.ROOT .. "/" .. f))("HardCounters", ns)
  end
  local pack = {}
  assert(loadfile("HardCounters_CharacterStats/Stats.lua"))("HardCounters_CharacterStats", pack)
  env.pack = pack
  env:fire("ADDON_LOADED", "HardCounters")
  env.sv.HardCountersDB = _G.HardCountersDB
  env:fire("PLAYER_ENTERING_WORLD", true, false)
  for _, t in ipairs(pack.TRACKERS) do env.HC:SetTrackerOn(t.id, true) end
  return env
end

local function read(env, stat) return env.HC:Reading("hcstats:" .. stat, "now") end

describe("Character Stats, phase 1 (live readings)", function()
  after_each(function() for _, n in ipairs(GAME) do _G[n] = nil end end)

  it("registers its pack, five trackers of live readings (off) and every stat as a now reading", function()
    local env = boot()
    local HC = env.HC
    local stats = 0
    for _, t in ipairs(HC:Trackers()) do
      if t.id:find("^hcstats:") then
        stats = stats + 1
        assert.are.same({}, t.counters)
      end
    end
    -- (2026-11-24: Resistances and Gear; CS-15: Against a target, dormant since HC-103: in no list, its readings offered
    -- nowhere, still read; 2026-12-17: Professions, the character sheet's)
    assert.are.equal(8, stats)
    assert.is_true(HC:IsDormant("hcstats:target"))
    local dormant = 0
    for _, s in ipairs(env.pack.STATS) do if s[3] == "hcstats:target" then dormant = dormant + 1 end end
    assert.is_true(dormant >= 5)
    -- (Hard Counters 0.5) the experimental ones (mana regen, the five-second rule)
    -- are offered nowhere until the player turns them on; still read
    local experimental = 0
    for _, s in ipairs(env.pack.STATS) do if s[8] and s[8].experimental then experimental = experimental + 1 end end
    assert.are.equal(5, experimental)
    assert.are.equal(5, #HC:ExperimentalReadings())
    local function offered()
      return #HC:Readings({ tracker = nil, scope = "now" }) - #HC:Readings({ scope = "now", tracker = "hc:xpph" })
        - #HC:Readings({ scope = "now", tracker = "hc:goldph" })
    end
    assert.are.equal(#env.pack.STATS - dormant - experimental, offered())
    for _, x in ipairs(HC:ExperimentalReadings()) do HC:SetExperimentalOn(x.id, true) end
    assert.are.equal(#env.pack.STATS - dormant, offered())
    HC:SetTrackerOn("hcstats:melee", false)
    local _, text = read(env, "ap")
    assert.are.equal("off", text)
  end)

  it("reads the game: totals, the best school, mana per 5, percents", function()
    local env = boot("PALADIN")
    assert.are.equal(50, (read(env, "str")))
    assert.are.equal(330, (read(env, "ap")))                -- 300 + 40 - 10
    assert.are.equal(120, (read(env, "spelldmg")))          -- fire, the best school
    assert.are.equal(7, (read(env, "spellcrit")))
    assert.are.equal(12.5, (read(env, "mp5")))              -- 2.5 a second
    assert.are.equal(2.5, (read(env, "mp5cast")))
    assert.are.equal(1450, (read(env, "armor")))
    local _, text = read(env, "crit")
    assert.are.equal("5.5%", text)
  end)

  it("in combat: the last value read, marked stale with 'in combat'; nothing read yet has no value", function()
    local env = boot()
    assert.are.equal(330, (read(env, "ap")))
    env.game.combat = true
    local v, text, _, state, note = read(env, "ap")
    assert.are.equal(330, v)
    assert.are.equal("330", text)
    assert.are.equal("stale", state)
    assert.are.equal("in combat", note)
    local dv, _, _, dstate = read(env, "dodge")                 -- never read before the fight
    assert.is_nil(dv)
    assert.is_nil(dstate)
    env.game.combat = false
    env.game.stats[1] = 55
    local sv, _, _, sstate = read(env, "str")
    assert.are.equal(55, sv)
    assert.is_nil(sstate)
  end)

  it("says where an attribute comes from: its base and what gear and buffs add (Sword Coast step 13)", function()
    local env = boot()
    local HC = env.HC
    if not HC:Supports("readingParts") then return end
    local rows = HC:ReadingParts("hcstats:str", "now")
    assert.are.equal(3, #rows)
    assert.are.same({ "Base", 45, "base" }, { rows[1].label, rows[1].value, rows[1].kind })
    assert.are.same({ "Gear and buffs", 5, "part" }, { rows[2].label, rows[2].value, rows[2].kind })
    assert.are.same({ 50, "total" }, { rows[3].value, rows[3].kind })
    -- in combat the game hides them: the last parts read, with the last value
    env.game.combat = true
    rows = HC:ReadingParts("hcstats:str", "now")
    assert.are.equal(45, rows[1].value)
    assert.are.equal(50, rows[3].value)
    -- a stat with no parts of its own has none
    assert.is_nil(HC:ReadingParts("hcstats:armor", "now"))
  end)

  it("in combat, single-value stats hand the game's secret to displays (CS-9); sums and bests don't", function()
    local env = boot("HUNTER")
    local HC = env.HC
    read(env, "dodge")
    env.game.combat = true
    local _, _, _, state = read(env, "dodge")
    assert.are.equal("stale", state)
    local lv, fmt = HC:ReadingLive("hcstats:dodge")
    assert.is_true(HC:IsSecret(lv))
    assert.are.equal("%.1f%%", fmt)
    lv, fmt = HC:ReadingLive("hcstats:str")
    assert.is_true(HC:IsSecret(lv))
    assert.are.equal("%.0f", fmt)
    assert.is_nil(HC:ReadingLive("hcstats:ap"))               -- a sum of three secrets: no pass-through
    assert.is_nil(HC:ReadingLive("hcstats:spelldmg"))         -- the best of six schools: none either
  end)

  it("adds hit as the game's panel does: rating bonus plus modifier, melee, ranged and spell apart (2026-12-19)", function()
    local env = boot("HUNTER")
    local HC = env.HC
    _G.CR_HIT_MELEE, _G.CR_HIT_RANGED, _G.CR_HIT_SPELL = 6, 7, 8
    local bonus = { [6] = 1.5, [7] = 3, [8] = 0.5 }
    _G.GetCombatRatingBonus = function(i) if env.game.combat then return env:secretValue() end return bonus[i] or 0 end
    _G.GetRangedHitModifier = function() if env.game.combat then return env:secretValue() end return 1 end
    assert.are.equal(3.5, (read(env, "hit")))                  -- 1.5 from rating + 2 from the modifier
    assert.are.equal(4, (read(env, "rhit")))                   -- a scope's or a talent's ranged-only hit counts
    assert.is_true(HC:ReadingApplies("hcstats:rhit"))
    assert.are.equal("hcstats:rhit", env.ns.BoardModel.PRESETS["hcstats:hunter.ranged"].tiles[3].reading)
    -- a client with no ratings: the modifier alone, as before
    _G.CR_HIT_MELEE = nil
    assert.are.equal(2, (read(env, "hit")))
    -- in combat: a sum, so the last plain value, never the modifier passed through alone
    env.game.combat = true
    assert.is_nil(HC:ReadingLive("hcstats:hit"))
    assert.is_nil(HC:ReadingLive("hcstats:spellhit"))
    local v, _, _, state = read(env, "rhit")
    assert.are.equal(4, v)
    assert.are.equal("stale", state)
    _G.CR_HIT_MELEE, _G.CR_HIT_RANGED, _G.CR_HIT_SPELL, _G.GetCombatRatingBonus, _G.GetRangedHitModifier = nil, nil, nil, nil, nil
  end)

  it("weapon skill by the weapon in each slot, and Defense, from C_SkillInfo; their caps are the targets", function()
    local env = boot("WARRIOR")
    local HC = env.HC
    assert.are.equal(285, (read(env, "mainskill")))            -- swords: 280 + 5
    assert.are.equal(300, HC:ReadingTarget("hcstats:mainskill"))
    assert.is_false(HC:ReadingApplies("hcstats:offskill"))      -- a shield in the off hand: no weapon skill
    assert.are.equal(150, (read(env, "rangedskill")))           -- bows
    assert.are.equal(305, (read(env, "defense")))
    assert.are.equal(300, HC:ReadingTarget("hcstats:defense"))
    env.game.main = nil                                        -- bare hands
    assert.are.equal(1, (read(env, "mainskill")))
    env.game.off = 1                                           -- a second sword
    assert.is_true(HC:ReadingApplies("hcstats:offskill"))
    assert.are.equal(285, (read(env, "offskill")))
    env.game.ranged = nil
    assert.is_false(HC:ReadingApplies("hcstats:rangedskill"))
    -- in combat: the last value read, marked (no pass-through: rank plus bonus is a sum)
    env.game.combat = true
    local v, _, _, state = read(env, "defense")
    assert.are.equal(305, v)
    assert.are.equal("stale", state)
    assert.is_nil(HC:ReadingLive("hcstats:defense"))
  end)

  it("class rules: parry, block, spell, mana and ranged rows only where they apply", function()
    local env = boot("MAGE")
    local HC = env.HC
    assert.is_false(HC:ReadingApplies("hcstats:parry"))
    assert.is_false(HC:ReadingApplies("hcstats:block"))
    assert.is_false(HC:ReadingApplies("hcstats:rap"))
    assert.is_true(HC:ReadingApplies("hcstats:spelldmg"))
    assert.is_true(HC:ReadingApplies("hcstats:mp5"))
    assert.are.equal("n/a", select(2, read(env, "parry")))
    env.game.class = "WARRIOR"
    assert.is_true(HC:ReadingApplies("hcstats:parry"))
    assert.is_true(HC:ReadingApplies("hcstats:block"))
    assert.is_false(HC:ReadingApplies("hcstats:spelldmg"))
    assert.is_false(HC:ReadingApplies("hcstats:int"))
    assert.is_true(HC:ReadingApplies("hcstats:rap"))
    env.game.ranged = nil                                     -- no ranged weapon equipped
    assert.is_false(HC:ReadingApplies("hcstats:rap"))
  end)

  it("offers a board per class and role, made of its readings (Hard Counters 0.5.0 E1)", function()
    local env = boot("MAGE")
    local M = env.ns.BoardModel
    local keys = {}
    for _, key in ipairs(M.PRESET_ORDER) do
      if key:find("^hcstats:") then
        keys[#keys + 1] = key
        local p = M.PRESETS[key]
        assert.are.equal("class", p.category, key)
        assert.truthy(M.ROLE_WORD[p.role], key)
        assert.are.equal(key, "hcstats:" .. p.class:lower() .. "." .. p.role)
        assert.are.equal(M.ClassWord(p.class) .. " (" .. M.ROLE_WORD[p.role] .. ")", p.name)
        assert.truthy(p.tip:find(M.ClassWord(p.class):lower(), 1, true), key)
        local b = M.Create(key)
        assert.are.equal(#p.tiles, #b.tiles, key)              -- every reading it names exists
        assert.are.equal("now", b.tiles[1].scope)
        assert.are.equal("large", b.tiles[1].size)              -- (CS-11, DESIGN §16.9) a big number first
        assert.are.equal("number", b.tiles[1].display)
        assert.is_false(M.UsesTimer(b) and true or false)       -- now tiles: no timer on these boards
      end
    end
    -- 18, by class first (the New board dialog's Other classes follow this order)
    assert.are.same({ "hcstats:warrior.tank", "hcstats:warrior.melee", "hcstats:paladin.healer", "hcstats:paladin.tank",
      "hcstats:paladin.melee", "hcstats:hunter.ranged", "hcstats:rogue.melee", "hcstats:priest.healer",
      "hcstats:priest.caster", "hcstats:shaman.healer", "hcstats:shaman.caster", "hcstats:shaman.melee",
      "hcstats:mage.caster", "hcstats:warlock.caster", "hcstats:druid.healer", "hcstats:druid.tank",
      "hcstats:druid.melee", "hcstats:druid.caster" }, keys)
    -- 0.4's role, class and schools boards are no longer offered (boards made from them keep their tiles)
    for _, old in ipairs({ "tank", "spelltank", "melee", "ranged", "caster", "healdirect", "healhot", "warrior", "mage",
      "hunter", "druid", "schools.mage", "schools.rogue" }) do
      assert.is_nil(M.PRESETS["hcstats:" .. old], old)
    end
    assert.are.equal("Paladin (Melee damage)", M.PRESETS["hcstats:paladin.melee"].name)
    assert.is_true(#"Paladin (Melee damage) 2" <= M.NAME_MAX)  -- the longest, numbered, still fits a board name
    -- your class first
    local by = {}
    for _, g in ipairs(M.PresetGroups()) do by[g.title] = g end
    assert.are.same({ "hcstats:mage.caster" }, by["Your class"].keys)
    assert.are.equal(17, #by["Other classes"].keys)
    assert.is_nil(by["Roles"])                                  -- (0.5.0) no role boards: no Roles group
    -- the design's tiles, in order, on the 0.5 core (which has Big, half width and Line, half width)
    local function list(key)
      local out = {}
      for _, t in ipairs(M.PRESETS[key].tiles) do
        out[#out + 1] = t.reading:gsub("hcstats:", "") .. (t.arg and (":" .. t.arg) or "") .. "/" .. t.size
          .. (t.display == "bar" and "/bar" or "")
      end
      return out
    end
    assert.are.same({ "armor/large", "health/half", "sta/half", "dodge/half", "parry/half", "block/half", "blockvalue/half",
      "defense/line/bar", "hit/lineHalf", "ap/lineHalf" }, list("hcstats:warrior.tank"))
    assert.are.same({ "spelldmg/large", "spellcrit/largeHalf", "spellhit/largeHalf", "spelldmg:3/half", "spelldmg:5/half",
      "spelldmg:7/half", "int/half", "power/lineHalf", "mp5cast/lineHalf", "fsr/line/bar" }, list("hcstats:mage.caster"))
    assert.are.same({ "spelldmg:6/large", "spellcrit:6/largeHalf", "spellhit/largeHalf", "spelldmg:3/half", "spellcrit:3/half",
      "sta/half", "int/half", "health/lineHalf", "spellpen/lineHalf", "fsr/line/bar" }, list("hcstats:warlock.caster"))
    assert.are.same({ "ap/large", "crit/largeHalf", "hit/largeHalf", "mhdps/half", "ohdps/half", "mhspeed/half", "ohspeed/half",
      "agi/lineHalf", "str/lineHalf", "mainskill/line/bar", "offskill/line/bar" }, list("hcstats:rogue.melee"))
    -- the same tiles, kept apart by class: a shaman should not have to guess the paladin's healer board is theirs
    assert.are.same(list("hcstats:paladin.healer"), list("hcstats:shaman.healer"))
    assert.are.equal("Spell damage: Shadow", M.TileTitle(M.Create("hcstats:priest.caster").tiles[1]))
    assert.are.same({ "total" }, env.HC:GetReading("hcstats:armor").calcs)   -- a stat is a stock: total only
    -- every board of a class that casts ends with the five-second rule as a bar; none of the others has it
    local function has(key, reading)
      for _, t in ipairs(M.PRESETS[key].tiles) do if t.reading == "hcstats:" .. reading then return true end end
      return false
    end
    for _, key in ipairs(keys) do
      local p = M.PRESETS[key]
      local casts = p.role == "healer" or p.role == "caster"
      assert.are.equal(casts, has(key, "fsr"), key)
    end
    assert.is_false(has("hcstats:shaman.melee", "parry"))      -- (PARRY has no shaman yet: a QUEUE row)
  end)

  it("uses Big, half width and Line, half width on a core that has them (tileSizes5)", function()
    local env = Env.new()
    env:load()
    local HC = env.HC
    local supports = HC.Supports
    HC.Supports = function(self, f) if f == "tileSizes5" then return true end return supports(self, f) end
    local got = {}
    HC.RegisterBoardPreset = function(_, key, def) got[key] = def end
    assert(loadfile("HardCounters_CharacterStats/Stats.lua"))("HardCounters_CharacterStats", {})
    local w = got["hcstats:warrior.melee"]
    assert.are.equal("largeHalf", w.tiles[2].size)
    assert.are.equal("lineHalf", got["hcstats:warrior.tank"].tiles[9].size)
    assert.are.equal("melee", w.role)
    assert.is_true(supports(HC, "tileSizes5"))                 -- (the 0.5 core has them)
  end)

  it("reads regeneration per 5 seconds and per second, from spirit, haste and healing crit (2026-11-25)", function()
    _G.GetHealthRegen = function() return 3.2, 0.4 end
    _G.GetManaRegenFromSpirit = function() return 2, 0 end
    _G.GetMeleeHaste = function() return 4 end
    _G.UnitSpellHaste = function() return 6 end
    local env = boot("PRIEST")
    assert.are.equal(16, (read(env, "hp5")))                  -- 3.2 a second out of combat
    assert.are.equal(2, (read(env, "hp5combat")))
    assert.are.equal(3.2, (read(env, "hps")))
    assert.are.equal(2.5, (read(env, "mps")))                 -- GetManaRegen: not casting, casting
    assert.are.equal(0.5, (read(env, "mpscast")))
    assert.are.equal(10, (read(env, "mp5spirit")))
    assert.are.equal(4, (read(env, "haste")))
    assert.are.equal(6, (read(env, "spellhaste")))
    assert.are.equal(3, (read(env, "healcrit")))              -- holy for a priest
    local _, text = read(env, "hp5")
    assert.are.equal("16.0", text)
    -- board-only readings take no row in the window
    local rows = {}
    for _, r in ipairs(env.pack.ROWS) do rows[r.id] = true end
    assert.is_true(rows["hcstats:hp5"] and rows["hcstats:hp5combat"] and rows["hcstats:mp5spirit"])
    for _, k in ipairs({ "hps", "mps", "mpscast", "fsr", "haste", "spellhaste", "healcrit" }) do
      assert.is_nil(rows["hcstats:" .. k], k)
    end
    -- a warrior heals nothing and has no mana
    env = boot("WARRIOR")
    assert.are.equal("inapplicable", (select(4, read(env, "healcrit"))))
    assert.are.equal("inapplicable", (select(4, read(env, "fsr"))))
    -- a client without the call: no value, no error
    _G.GetHealthRegen = nil
    env = boot("PRIEST")
    assert.are.equal("inapplicable", (select(4, read(env, "hp5"))))
  end)

  it("adds flat mana-per-5 buffs to mana regen: Blessing of Wisdom, Mana Spring (the user, 2026-11-25)", function()
    local auras = {}
    _G.C_UnitAuras = { GetAuraDataByIndex = function(_, i) return auras[i] end }
    local env = boot("PRIEST")
    assert.are.equal(12.5, (read(env, "mp5")))                  -- no buff: 2.5 a second
    auras = { { spellId = 1459 }, { spellId = 19854, points = { 30 } } }     -- an unrelated buff, Blessing of Wisdom
    assert.are.equal(42.5, (read(env, "mp5")))
    assert.are.equal(32.5, (read(env, "mp5cast")))              -- while casting too
    assert.are.equal(8.5, (read(env, "mps")))
    assert.are.equal(6.5, (read(env, "mpscast")))
    assert.are.equal(10, (read(env, "mp5spirit")) or 10)        -- spirit's part is not touched (no call here: n/a)
    -- the aura's own amount wins over the rank's figure; Mana Spring's is per 2 seconds
    auras = { { spellId = 19854, points = { 36 } }, { spellId = 10494, points = { 10 } } }
    assert.are.equal(12.5 + 36 + 25, (read(env, "mp5")))
    -- no amount given: the rank's figure
    auras = { { spellId = 19742 } }
    assert.are.equal(22.5, (read(env, "mp5")))
    -- auras hidden in combat: the last value, marked
    auras = { { spellId = env:secretValue() } }
    local v, _, _, state = read(env, "mp5")
    assert.are.equal(22.5, v)
    assert.are.equal("stale", state)
  end)

  it("offers the school readings to every class with magic-school abilities, hunters and rogues too (2026-11-25)", function()
    for _, class in ipairs({ "HUNTER", "ROGUE", "MAGE", "PALADIN" }) do
      local env = boot(class)
      assert.are.equal(120, (env.HC:Reading("hcstats:spelldmg", "now", { arg = 3 })), class)
      assert.is_nil((select(4, env.HC:Reading("hcstats:spellcrit", "now", { arg = 4 }))), class)
    end
    local env = boot("WARRIOR")
    assert.are.equal("inapplicable", (select(4, read(env, "spelldmg"))))
    assert.are.equal("inapplicable", (select(4, read(env, "spellcrit"))))
    assert.are.equal("inapplicable", (select(4, read(boot("ROGUE"), "spellhit"))))   -- spell hit stays the casters'
  end)

  it("counts the five-second rule from a spell that cost mana, up to 5 (2026-11-25)", function()
    local env = boot("MAGE")
    local HC = env.HC
    local realTime = _G.GetTime
    _G.GetTime = function() return env.t end
    local mana = 800
    _G.UnitPower = function(_, kind)
      if kind ~= 0 then return 0 end
      if env.game.combat then return env:secretValue() end
      return mana
    end
    _G.C_Spell = { GetSpellPowerCost = function(id)
      if id == 1 then return { { type = 0, cost = 100 } } end            -- mana
      if id == 2 then return { { type = 0, cost = 0 } } end              -- free (a wand's Shoot)
      if id == 3 then return { { type = 3, cost = 40 } } end             -- energy
      if id == 4 then return { { type = 0, cost = 0, costPerSec = 20 } } end -- a channel
      if id == 5 then return { { type = 0, cost = 50, requiredAuraID = 99, hasRequiredAura = false } } end
      return nil                                                          -- Fishing: no cost entry at all
    end }
    local function spend(id, n) mana = mana - n; env:fire("UNIT_POWER_FREQUENT", "player", "MANA")
      env:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", id) end
    env:fire("PLAYER_ENTERING_WORLD")                          -- seeds the last mana seen
    assert.are.equal(5, (read(env, "fsr")))                    -- nothing cast yet: regeneration is running
    assert.are.equal(5, HC:ReadingTarget("hcstats:fsr"))      -- its target: a bar fills toward 5
    -- the mana drop's event first, then the cast
    spend(1, 100)
    assert.are.equal(0, (read(env, "fsr")))
    assert.is_true(env.ns.dirty)                               -- boards are told to redraw
    env:advance(2)
    assert.are.equal(2, (read(env, "fsr")))
    local _, text, _, state = read(env, "fsr")
    assert.are.equal("2.00 s", text)
    assert.is_nil(state)                                       -- a clock of our own: never "in combat"
    -- casts that spend no mana don't restart it: Fishing (no cost entry), a free spell, an energy cost, a
    -- clearcast (listed cost, nothing paid), someone else's cast; nor a mana drop with no cast of ours
    env:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 99)
    env:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 2)
    env:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 3)
    env:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 1)
    env:fire("UNIT_SPELLCAST_SUCCEEDED", "target", "c", 1)
    env:advance(1)                                             -- the pending clearcast expires unmatched
    mana = mana - 30; env:fire("UNIT_POWER_FREQUENT", "player", "MANA")   -- drained by a mob
    env:fire("UNIT_POWER_FREQUENT", "target", "MANA")
    assert.are.equal(3, (read(env, "fsr")))
    env:advance(3)
    assert.are.equal(5, (read(env, "fsr")))                    -- full: spirit regeneration is back
    -- the cast first, the drop's event within half a second: the clock starts at the cast
    env:advance(10)
    env:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 1)
    env:advance(0.25)
    mana = mana - 100; env:fire("UNIT_POWER_FREQUENT", "player", "MANA")
    assert.are.equal(0.25, (read(env, "fsr")))
    -- the drop already in UnitPower when the cast arrives, its event later
    env:advance(10)
    mana = mana - 100
    env:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 1)
    assert.are.equal(0, (read(env, "fsr")))
    env:fire("UNIT_POWER_FREQUENT", "player", "MANA")
    -- a regeneration tick (mana up) next to a cast of nothing starts nothing
    env:advance(10)
    mana = mana + 40; env:fire("UNIT_POWER_FREQUENT", "player", "MANA")
    env:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 99)
    assert.are.equal(5, (read(env, "fsr")))
    -- in combat, mana secret: the listed cost decides; Fishing, free spells and aura-only costs still don't
    env:advance(10)
    env.game.combat = true
    env:fire("UNIT_POWER_FREQUENT", "player", "MANA")
    for _, id in ipairs({ 99, 2, 3, 5 }) do env:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", id) end
    assert.are.equal(5, (read(env, "fsr")))
    env:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 1)
    env:advance(1)
    assert.are.equal(1, (read(env, "fsr")))
    env:advance(10)
    env:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 4)     -- a channel's cost per second
    assert.are.equal(0, (read(env, "fsr")))
    env.game.combat = false
    -- with the Spell tracker off nothing is timed, and a spend meanwhile isn't read as a drop afterwards
    env:advance(10)
    env:fire("UNIT_POWER_FREQUENT", "player", "MANA")
    HC:SetTrackerOn("hcstats:spell", false)
    spend(1, 100)
    HC:SetTrackerOn("hcstats:spell", true)
    assert.are.equal(5, (read(env, "fsr")))
    env:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", 99)
    assert.are.equal(5, (read(env, "fsr")))
    _G.GetTime = realTime
    assert.are.same({}, env.errors)
  end)

  it("tells a listed mana cost from none (ns.CostsMana)", function()
    local env = boot("PRIEST")
    _G.C_Spell = { GetSpellPowerCost = function(id)
      if id == 1 then return {} end
      if id == 2 then return { { type = 0, cost = 0, costPercent = 5 } } end
      if id == 3 then return { { type = 0, cost = 50, requiredAuraID = 7, hasRequiredAura = true } } end
      if id == 4 then error("boom") end
      return nil
    end }
    assert.is_false(env.pack.CostsMana(1))
    assert.is_true(env.pack.CostsMana(2))
    assert.is_true(env.pack.CostsMana(3))
    assert.is_nil(env.pack.CostsMana(4))
    assert.is_nil(env.pack.CostsMana(7620))                       -- Fishing: nil, and nil is not a spend
  end)

  -- (CS-28) a level-60 character in blues with two epics: the worked example of the formula's own numbers
  local function blues()
    return { [1] = { 63, 3, "INVTYPE_HEAD" }, [2] = { 60, 3, "INVTYPE_NECK" }, [3] = { 60, 3, "INVTYPE_SHOULDER" },
      [15] = { 61, 3, "INVTYPE_CLOAK" }, [5] = { 63, 3, "INVTYPE_CHEST" }, [9] = { 58, 3, "INVTYPE_WRIST" },
      [10] = { 66, 4, "INVTYPE_HAND" }, [6] = { 61, 3, "INVTYPE_WAIST" }, [7] = { 66, 4, "INVTYPE_LEGS" },
      [8] = { 60, 3, "INVTYPE_FEET" }, [11] = { 62, 3, "INVTYPE_FINGER" }, [12] = { 59, 3, "INVTYPE_FINGER" },
      [13] = { 61, 3, "INVTYPE_TRINKET" }, [14] = { 60, 3, "INVTYPE_TRINKET" }, [16] = { 63, 3, "INVTYPE_WEAPON" },
      [17] = { 62, 3, "INVTYPE_SHIELD" }, [18] = { 60, 3, "INVTYPE_RANGED" },
      [4] = { 1, 1, "INVTYPE_BODY" }, [19] = { 60, 4, "INVTYPE_TABARD" } }     -- a shirt and an epic tabard: not counted
  end

  it("scores one item by its item level, quality and slot, as the gear score addons do (CS-28)", function()
    local Gear = boot("WARRIOR").pack.Gear
    -- the published points at level 60: a rare 60, an epic 60, an epic 70
    local function row(loc) return { Gear.ItemScore(60, 3, loc), Gear.ItemScore(60, 4, loc), Gear.ItemScore(70, 4, loc) } end
    assert.are.same({ 122, 136, 159 }, row("INVTYPE_2HWEAPON"))
    assert.are.same({ 61, 68, 79 }, row("INVTYPE_HEAD"))
    assert.are.same({ 61, 68, 79 }, row("INVTYPE_SHIELD"))
    assert.are.same({ 45, 51, 59 }, row("INVTYPE_SHOULDER"))
    assert.are.same({ 34, 38, 44 }, row("INVTYPE_NECK"))
    assert.are.same({ 19, 21, 25 }, row("INVTYPE_RANGED"))
    assert.are.same({ 19, 21, 25 }, row("INVTYPE_RELIC"))
    -- a green; one too low to score; white and grey score nothing; a legendary is an epic times 1.3
    assert.are.same({ 48, 0, 0 }, { Gear.ItemScore(60, 2, "INVTYPE_HEAD"), Gear.ItemScore(8, 2, "INVTYPE_HEAD"), Gear.ItemScore(5, 2, "INVTYPE_HEAD") })
    assert.are.same({ 0, 0 }, { Gear.ItemScore(60, 1, "INVTYPE_HEAD"), Gear.ItemScore(60, 0, "INVTYPE_HEAD") })
    assert.are.equal(237, Gear.ItemScore(80, 5, "INVTYPE_2HWEAPON"))
    -- the item levels of later clients take the formula's other constants
    assert.are.same({ 145, 271 }, { Gear.ItemScore(120, 4, "INVTYPE_HEAD"), Gear.ItemScore(200, 3, "INVTYPE_HEAD") })
    -- a shirt, a tabard, ammunition, a bag: no weight; nothing to score without a level or a quality
    for _, loc in ipairs({ "INVTYPE_BODY", "INVTYPE_TABARD", "INVTYPE_AMMO", "INVTYPE_BAG", "" }) do
      assert.are.equal(0, Gear.ItemScore(60, 4, loc), loc)
    end
    assert.are.same({ 0, 0 }, { Gear.ItemScore(nil, 4, "INVTYPE_HEAD"), Gear.ItemScore(60, nil, "INVTYPE_HEAD") })
  end)

  it("adds up what is worn: 17 slots, an empty one adds 0, a two-hander counts for both hands (CS-28)", function()
    local env = boot("WARRIOR")
    local game, HC = env.game, env.HC
    local function both() return { (read(env, "ilvlsum")), (read(env, "gearscore")) } end
    -- nothing worn: two zeros, not "no answer"
    assert.are.same({ 0, 0 }, both())
    game.worn = blues()
    assert.are.same({ 1045, 780 }, both())                          -- shirt and tabard left out
    assert.are.equal("780", select(2, read(env, "gearscore")))
    -- a slot emptied: both fall, nothing is divided by the slots filled
    game.worn[14] = nil
    assert.are.same({ 985, 746 }, both())
    -- a two-hander with nothing in the off hand: its item level twice, its weight 2
    game.worn = blues()
    game.worn[16], game.worn[17] = { 63, 3, "INVTYPE_2HWEAPON" }, nil
    assert.are.same({ 1046, 781 }, both())
    -- both hands filled with a two-hander in one (another ruleset): each weapon half, each item level once
    game.worn[17] = { 62, 3, "INVTYPE_SHIELD" }
    assert.are.same({ 1045, 748 }, both())
    -- the level an item's tooltip shows wins over the one GetItemInfo gives
    game.worn = { [1] = { 60, 3, "INVTYPE_HEAD" } }
    _G.GetDetailedItemLevelInfo = function() return 63 end
    assert.are.same({ 63, 64 }, both())
    _G.GetDetailedItemLevelInfo = nil
    assert.are.same({ 60, 61 }, both())
    -- an item whose data has not loaded: no number, rather than a low one
    game.worn[5] = { 63, 3, "INVTYPE_CHEST", unloaded = true }
    assert.are.same({}, both())
    game.worn[5] = nil
    -- in combat the game hides what is worn: the last numbers stay, marked
    game.worn = blues()
    assert.are.same({ 1045, 780 }, both())
    game.combat = true
    game.worn[14] = nil
    assert.are.same({ 1045, 780 }, both())
    assert.are.equal("stale", select(4, read(env, "gearscore")))
    game.combat = false
    assert.are.same({ 985, 746 }, both())
    -- the amounts behind each, slot by slot: an empty slot says so, the second trinket here
    local parts = HC:ReadingParts("hcstats:ilvlsum", "now")
    assert.are.same({ "Head", 63 }, { parts[1].label, parts[1].value })
    local empty, total
    for _, row in ipairs(parts) do
      if row.label == "Trinket 2" then empty = row.text end
      if row.kind == "total" then total = row.value end
    end
    assert.are.same({ "empty", 985 }, { empty, total })
    assert.are.equal(18, #parts)                                    -- 17 slots and the sum itself
    game.worn[16], game.worn[17] = { 63, 3, "INVTYPE_2HWEAPON" }, nil
    parts = HC:ReadingParts("hcstats:ilvlsum", "now")
    local again
    for _, row in ipairs(parts) do if row.label == "Off hand (the two-hander again)" then again = row.value end end
    assert.are.equal(63, again)
    parts = HC:ReadingParts("hcstats:gearscore", "now")
    assert.are.same({ "Main hand", 128 }, { parts[15].label, parts[15].value })   -- weight 2: no row for the off hand
    assert.are.equal(17, #parts)
    -- a client that can't say what is worn: the readings don't apply
    _G.GetInventoryItemLink = nil
    assert.are.equal("inapplicable", select(4, read(env, "gearscore")))
    assert.are.equal("inapplicable", select(4, read(env, "ilvlsum")))
    assert.are.same({}, env.errors)
    -- a hunter's ranged weapon counts for more, the melee ones for less (last: a boot hands the game to that character)
    local hunter = boot("HUNTER")
    hunter.game.worn = blues()
    assert.are.equal(775, (read(hunter, "gearscore")))
    assert.are.equal(1045, (read(hunter, "ilvlsum")))
    assert.are.same({}, hunter.errors)
  end)

  it("reads weapon damage and speed, schools, penetration, resistances and gear (2026-11-24)", function()
    local env = boot("WARRIOR")
    local HC, ns = env.HC, env.ns
    assert.are.equal(20, (read(env, "mhdps")))                 -- (40 + 60) / 2 / 2.5
    assert.are.equal(2.5, (read(env, "mhspeed")))
    assert.are.equal(14, (read(env, "rdps")))                  -- (30 + 54) / 2 / 3
    assert.are.equal("20.0", select(2, read(env, "mhdps")))
    assert.are.equal("2.50 s", select(2, read(env, "mhspeed")))
    assert.are.equal(30, (HC:Reading("hcstats:resist", "now", 3)))
    assert.are.equal("noarg", select(4, HC:Reading("hcstats:resist", "now")))
    assert.are.equal("Resistance: Nature", ns.ReadingTitle(ns.readings["hcstats:resist"], 3))
    assert.are.equal("Resistance: pick a school", ns.ReadingTitle(ns.readings["hcstats:resist"], nil))
    assert.are.equal(30, (read(env, "durability")))            -- the main hand at 30 of 100
    assert.are.equal(38.25, (read(env, "ilvl")))
    -- the off hand applies only with a weapon there (the shield is armour)
    assert.are.equal("inapplicable", select(4, read(env, "ohdps")))
    -- a school picked, or the best one
    local mage = boot("MAGE")
    assert.are.equal(120, (mage.HC:Reading("hcstats:spelldmg", "now")))
    assert.are.equal(90, (mage.HC:Reading("hcstats:spelldmg", "now", 5)))
    assert.are.equal("Spell damage (best school)", mage.ns.ReadingTitle(mage.ns.readings["hcstats:spelldmg"], nil))
    assert.are.equal("Spell damage: Frost", mage.ns.ReadingTitle(mage.ns.readings["hcstats:spelldmg"], 5))
    assert.are.equal(10, (mage.HC:Reading("hcstats:spellpen", "now")))
    -- in combat: the last value per school, and the game's own value handed through for one school
    mage.game.combat = true
    local v, _, _, state = mage.HC:Reading("hcstats:spelldmg", "now", 5)
    assert.are.equal(90, v)
    assert.are.equal("stale", state)
    assert.is_not_nil(mage.HC:ReadingLive("hcstats:spelldmg", 5))
    -- the window lists the five resistances and no row for "Weapon skill: pick a skill"
    local resist, skill = 0, 0
    for _, row in ipairs(env.pack.ROWS) do
      if row.id == "hcstats:resist" then resist = resist + 1 end
      if row.id == "hcstats:skill" then skill = skill + 1 end
    end
    assert.are.equal(5, resist)
    assert.are.equal(0, skill)
  end)

  it("reads any weapon skill picked on the tile, and a fist weapon as Unarmed when there is no Fist line (CS-12, CS-13)", function()
    local env = boot("WARRIOR")
    local HC = env.HC
    assert.are.equal(150, (HC:Reading("hcstats:skill", "now", 45)))   -- Bows, while a sword is held
    assert.are.equal(300, HC:ReadingTarget("hcstats:skill", 45))
    -- a fist weapon (subclass 13) in the main hand: no line 473 here, so Unarmed (162)
    env.game.main = 13
    _G.GetItemInfoInstant = function(id)
      if id == 13 then return id, nil, nil, nil, nil, 2, 13 end
      if id == 2504 then return id, nil, nil, nil, nil, 2, 2 end
    end
    assert.are.equal(1, (read(env, "mainskill")))                     -- Unarmed's rank
  end)
end)

-- CS-15 (the user, 2026-11-23 to 2026-11-30): your armor, Defense and spell hit against an opponent's level, the
-- current target or one picked on the tile. Formulas as Forever's client codes them (research of 2026-11-29).
describe("Character Stats: against a target (CS-15)", function()
  after_each(function() for _, n in ipairs(GAME) do _G[n] = nil end end)

  -- units: { target = { level, player, cls, boss, hostile }, targettarget = ... }; you are level 60
  local function world(env, units)
    env.units = units
    _G.UnitLevel = function(u)
      if u == "player" then return 60 end
      local t = env.units[u]
      if not t then return 0 end
      if env.game.secretTarget then return env:secretValue() end
      return t.level
    end
    _G.UnitExists = function(u) return env.units[u] ~= nil end
    _G.UnitCanAttack = function(_, u) local t = env.units[u]; return t ~= nil and t.hostile ~= false end
    _G.UnitIsPlayer = function(u) local t = env.units[u]; return t ~= nil and t.player == true end
    _G.UnitClassification = function(u) local t = env.units[u]; return t and t.cls or "normal" end
    _G.UnitIsBossMob = function(u) local t = env.units[u]; return t ~= nil and t.boss == true end
  end
  local function near(a, b) return math.abs(a - b) < 1e-9 end
  local function readAt(env, stat, arg) return env.HC:Reading("hcstats:" .. stat, "now", arg) end

  it("works the client's formulas: enemy miss, crit, crushing, crit immunity, spell miss and hit to cap", function()
    local env = boot()
    local F = env.pack.OPP_F
    assert.is_true(near(10, F.enemyMiss("npc", 60, 3, 440)))      -- 5 - 0.04 x (315 - 440)
    assert.are.equal(0, F.enemyCrit("npc", 60, 3, 440))            -- 440 Defense: immune to a boss
    assert.are.equal(0, F.critImmune("npc", 60, 3, 440))
    assert.are.equal(40, F.critImmune("npc", 60, 3, 400))
    assert.are.equal(15, F.crushing("npc", 60, 3, 440))            -- Defense past the cap doesn't help
    assert.are.equal(0, F.crushing("npc", 60, 2, 300))             -- 10 points short of a crushing blow
    assert.is_nil(F.crushing("player", 60, 3, 300))
    assert.is_nil(F.enemyCrit("player", 60, 0, 300))
    assert.is_nil(F.critImmune("player", 60, 0, 300))
    assert.are.same({ 1, 3, 4, 6, 17, 28 }, { F.spellBase("npc", -3), F.spellBase("npc", -1), F.spellBase("npc", 0),
      F.spellBase("npc", 2), F.spellBase("npc", 3), F.spellBase("npc", 4) })
    assert.are.same({ 13, 20 }, { F.spellBase("player", 3), F.spellBase("player", 4) })
    assert.are.equal(16, F.spellMiss("npc", 60, 3, 1))
    assert.are.equal(1, F.spellMiss("npc", 60, 0, 9))              -- never under 1 %
    assert.are.equal(15, F.spellHitToCap("npc", 60, 3, 1))
    assert.are.equal(0, F.spellHitToCap("npc", 60, 0, 5))
    -- armor: the game's call with the attacker's level, else Classic's formula
    local asked
    _G.C_PaperDollInfo = { GetArmorEffectiveness = function(a, lvl) asked = { a, lvl }; return 0.25 end }
    assert.are.equal(25, F.armor("npc", 60, 3, 1450))
    assert.are.same({ 1450, 63 }, asked)
    _G.C_PaperDollInfo = nil
    assert.is_true(near(1450 / (1450 + 400 + 85 * 63) * 100, F.armor("npc", 60, 3, 1450)))
    assert.are.equal(0, F.armor("npc", 60, 0, 0))
  end)

  it("reads against a picked opponent, or the target; no target is same level, greyed 'no target'", function()
    local env = boot("WARRIOR")                                    -- Defense 295 + 10 = 305, you are level 60
    world(env, {})
    local HC = env.HC
    local r = HC:GetReading("hcstats:vsmiss")
    assert.is_true(r.param.optional)
    assert.are.same({ "m3", "m2", "m1", "same", "p1", "p2", "boss", "player" }, r.param.members)
    local v, text, _, state = readAt(env, "vsmiss", "boss")
    assert.is_true(near(4.6, v))                                    -- 5 - 0.04 x (315 - 305)
    assert.are.equal("4.6%", text)
    assert.is_nil(state)
    assert.are.equal(15, (readAt(env, "vscrush", "boss")))
    assert.are.equal(135, (readAt(env, "vsimmune", "boss")))       -- 315 + 125 - 305
    local note
    v, _, _, state, note = readAt(env, "vsmiss")
    assert.is_true(near(5.2, v))                                    -- same level
    assert.are.equal("stale", state)
    assert.are.equal("no target", note)
    env.units.target = { level = 62 }
    v, _, _, state = readAt(env, "vsmiss")
    assert.is_true(near(4.8, v))
    assert.is_nil(state)
    env.units.target = { level = -1, cls = "worldboss" }           -- a skull that is a boss: +3
    assert.is_true(near(4.6, (readAt(env, "vsmiss"))))
    env.units.target = { level = -1, cls = "elite" }               -- a skull that isn't: too high to tell
    v, text, _, state = readAt(env, "vsmiss")
    assert.is_nil(v)
    assert.are.equal("n/a", text)
    assert.are.equal("inapplicable", state)
  end)

  it("against a player: n/a where an NPC's rules don't hold; spell miss by the player table", function()
    local env = boot("PRIEST")
    world(env, { target = { level = 63, player = true } })
    local _, text, _, state = readAt(env, "vscrit")
    assert.are.equal("n/a", text)
    assert.are.equal("inapplicable", state)
    assert.are.equal("n/a", select(2, readAt(env, "vscrush")))
    assert.are.equal("n/a", select(2, readAt(env, "vsimmune", "player")))
    assert.are.equal(12, (readAt(env, "vsspellmiss")))             -- 13 - 1 spell hit
    assert.are.equal(3, (readAt(env, "vsspellmiss", "player")))    -- a player of your level: 4 - 1
    assert.are.equal(16, (readAt(env, "vsspellmiss", "boss")))
    assert.are.equal(15, (readAt(env, "vsspellcap", "boss")))
    assert.is_true(near(5 - 0.04 * (315 - 305), (readAt(env, "vsmiss"))))   -- its miss on you: same rule
  end)

  it("a healer's target is friendly: its attacks on you follow your target's target; your attacks don't", function()
    local env = boot("PRIEST")
    world(env, { target = { level = 60, hostile = false }, targettarget = { level = 63 } })
    assert.is_true(near(4.6, (readAt(env, "vsmiss"))))             -- the boss the tank fights
    local _, _, _, state, note = readAt(env, "vsspellmiss")
    assert.are.equal("stale", state)
    assert.are.equal("no target", note)
  end)

  it("in combat: your last plain stats against the live target; a secret target keeps the last one read", function()
    local env = boot("WARRIOR")
    world(env, { target = { level = 62 } })
    assert.is_true(near(4.8, (readAt(env, "vsmiss"))))
    env.game.combat = true                                          -- Defense is secret now
    env.units.target = { level = 63 }
    local v, _, _, state, note = readAt(env, "vsmiss")
    assert.is_true(near(4.6, v))
    assert.are.equal("stale", state)
    assert.are.equal("in combat", note)
    env.game.secretTarget = true
    env.units.target = { level = 50 }
    assert.is_true(near(4.6, (readAt(env, "vsmiss"))))             -- the last target read plainly: +3
  end)

  it("shows each in the window against your target and a boss; the spell ones only for casters", function()
    local env = boot("WARRIOR")
    world(env, {})
    local rows = {}
    for _, row in ipairs(env.pack.ROWS) do
      if row.tracker == "hcstats:target" then rows[#rows + 1] = row.title .. "|" .. tostring(row.arg) end
    end
    assert.are.equal(14, #rows)
    assert.are.equal("Armor reduction (target)|nil", rows[1])
    assert.are.equal("Armor reduction (boss)|boss", rows[2])
    assert.is_false(env.HC:ReadingApplies("hcstats:vsspellmiss"))
    assert.is_true(env.HC:ReadingApplies("hcstats:vscrush"))
  end)
end)
