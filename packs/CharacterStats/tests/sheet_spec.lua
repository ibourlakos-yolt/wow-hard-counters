-- The character sheet's facts (ns.Sheet, in Stats.lua) and the Professions reading (2026-12-17), on the real Hard Counters engine.
-- What the sheet draws is the load smoke test's (../../tests/load_spec.lua): here, what it reads from the game, what
-- it does with a secret, and that a client without a call leaves that part out instead of failing.
local Env = require("env")
Env.ROOT = "../../HardCounters"

local GAME = {
  "UnitName", "UnitClass", "UnitRace", "UnitLevel", "UnitFactionGroup", "GetGuildInfo", "GetRealmName", "UnitXP",
  "UnitXPMax", "GetXPExhaustion", "GetMoney", "UnitStat", "GetUnitSpeed", "C_SkillInfo", "GetInventoryItemTexture",
  "GetInventoryItemQuality", "GetInventoryItemDurability", "GetInventorySlotInfo", "GetInventoryItemLink",
  "GetInventoryItemID", "GetItemInfoInstant", "UnitDamage", "UnitRangedDamage", "C_Reputation", "C_Container",
  "GetBindLocation", "GetRealZoneText", "GetZoneText", "FACTION_STANDING_LABEL5", "BASE_MOVEMENT_SPEED",
}

-- The skill panel of a made-up character: a header collapsed, a line known by its category, by its id, by the header
-- it sits under, and one nothing knows.
local LINES = {
  { name = "Class Skills", isHeader = true },
  { name = "Holy", skillID = 594, rank = 1, maxRank = 1, skillLineCategoryID = 7 },
  { name = "Professions", isHeader = true },
  { name = "Mining", skillID = 186, rank = 187, maxRank = 225, modifier = 0 },
  { name = "Runeforging", skillID = 9001, rank = 10, maxRank = 75, skillLineCategoryID = 11 },
  { name = "Secondary Skills", isHeader = true },
  { name = "Fishing", skillID = 356, rank = 40, maxRank = 150, modifier = 5 },
  { name = "Survival", skillID = 9002, rank = 1, maxRank = 75 },
  { name = "Weapon Skills", isHeader = true },
  { name = "Swords", skillID = 43, rank = 280, maxRank = 300, modifier = 5 },
  { name = "Defense", skillID = 95, rank = 295, maxRank = 300 },
  { name = "Armor Proficiencies", isHeader = true, isCollapsed = true },
  { name = "Languages", isHeader = true },
  { name = "Common", skillID = 98, rank = 300, maxRank = 300 },
  { name = "Mystery", isHeader = true },
  { name = "Odd", skillID = 9003, rank = 1, maxRank = 1 },
}

local function skillPanel(env)
  _G.C_SkillInfo = {
    GetNumSkillLines = function() return #LINES end,
    GetSkillLineInfo = function(i)
      if env.game.secretLine == i then return env:secretValue() end
      return LINES[i]
    end,
    GetSkillLineInfoByID = function(id)
      for _, d in ipairs(LINES) do if d.skillID == id then return d end end
    end,
  }
end

--- Load the engine and the pack's data file. `game`: which parts of the game exist (a function sets its globals).
local function boot(game)
  local env = Env.new()
  env.game = { combat = false }
  if game then game(env) end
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

local function world(env)
  local game = env.game
  local function v(x) if game.combat then return env:secretValue() end return x end
  _G.UnitName = function() return "Tester" end
  _G.UnitClass = function() return "Paladin", "PALADIN" end
  _G.UnitRace = function() return "Human", "Human" end
  _G.UnitLevel = function() return 34 end
  _G.UnitFactionGroup = function() return "Alliance", "The Alliance" end
  _G.GetGuildInfo = function() return "Knights", "Initiate", 3 end
  _G.GetRealmName = function() return "Realm" end
  _G.UnitXP = function() return 300 end
  _G.UnitXPMax = function() return game.capped and 0 or 1000 end
  _G.GetXPExhaustion = function() return 150 end
  _G.GetMoney = function() return 123456 end
  _G.UnitStat = function() return 45, v(50), v(7), v(-2) end
  _G.GetUnitSpeed = function() return 0, v(14), 7, 4.7 end
  _G.GetInventoryItemTexture = function(_, slot) if slot == 16 then return "tex16" end end
  _G.GetInventoryItemQuality = function(_, slot) if slot == 16 then return 3 end end
  _G.GetInventoryItemDurability = function(slot) if slot == 16 then return 30, 100 end end
  _G.GetInventorySlotInfo = function(name) return 1, "empty-" .. name end
  _G.GetInventoryItemLink = function(_, slot)
    if slot == 16 and game.main then return "|cff0070dd|Hitem:1::::|h[Sword of Tests]|h|r" end
  end
  _G.GetInventoryItemID = function(_, slot)
    if slot == 16 then return game.main elseif slot == 18 then return 2504 end
  end
  -- 1: a one-handed sword (weapon, subclass 7); 2504: a bow (subclass 2)
  _G.GetItemInfoInstant = function(id)
    if id == 1 then return id, nil, nil, nil, nil, 2, 7 elseif id == 2504 then return id, nil, nil, nil, nil, 2, 2 end
  end
  _G.UnitDamage = function() return v(40.4), v(59.6), v(20), v(30) end
  _G.UnitRangedDamage = function() return v(3), v(30), v(54) end
  _G.C_Reputation = {
    GetNumFactions = function() return 3 end,
    GetFactionDataByIndex = function(i)
      if i == 1 then return { name = "Alliance", isHeader = true } end
      if i == 2 then
        return { name = "Stormwind", factionID = 72, reaction = 5, currentStanding = 4200,
          currentReactionThreshold = 3000, nextReactionThreshold = 9000 }
      end
      return { name = "Bloodsail Buccaneers", factionID = 87, reaction = 2, atWarWith = true, currentStanding = -4000,
        currentReactionThreshold = -6000, nextReactionThreshold = -3000 }
    end,
  }
  _G.C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and 16 or (bag == 1 and 12 or 0) end,
    GetContainerNumFreeSlots = function(bag) return bag == 0 and 5 or 0 end,
  }
  _G.GetBindLocation = function() return "Goldshire" end
  _G.GetRealZoneText = function() return "Elwynn Forest" end
  game.main = 1
  skillPanel(env)
end

describe("Character Stats: the character sheet's facts (ns.Sheet)", function()
  after_each(function() for _, n in ipairs(GAME) do _G[n] = nil end end)

  it("sorts every skill line by kind: by the game's category, by id, by the header's name, else Other", function()
    local env = boot(world)
    local S = env.pack.Sheet
    local sk = S.Skills()
    assert.is_true(sk.ok)
    assert.are.equal(1, sk.collapsed)                             -- Armor Proficiencies is folded: its lines aren't listed
    local function names(list)
      local out = {}
      for i = 1, list.n do out[i] = list[i].name end
      return out
    end
    assert.are.same({ "Holy" }, names(sk.class))                  -- its category
    assert.are.same({ "Mining", "Runeforging" }, names(sk.profession))   -- its id; its category
    assert.are.same({ "Fishing", "Survival" }, names(sk.secondary))      -- its id; the header it sits under
    assert.are.same({ "Swords", "Defense" }, names(sk.weapon))
    assert.are.same({}, names(sk.armor))
    assert.are.same({ "Common" }, names(sk.language))
    assert.are.same({ "Odd" }, names(sk.other))                   -- nothing knows it: listed, not dropped
    local fishing = sk.secondary[1]
    assert.are.same({ 356, 40, 150, 5, "Secondary Skills" }, { fishing.id, fishing.rank, fishing.max, fishing.mod, fishing.header })
    -- a second read reuses the lists; a line the game answers secretly is left out, the rest stays
    env.game.secretLine = 4
    sk = S.Skills()
    assert.are.same({ "Runeforging" }, names(sk.profession))
    assert.are.same({ "Swords", "Defense" }, names(sk.weapon))
    assert.are.equal("Expert", S.ProfessionStep(225))
    assert.is_nil(S.ProfessionStep(200))
    assert.truthy(S.ProfessionIcon(186):find("Trade_Mining", 1, true))
    assert.truthy(S.ProfessionIcon(9001):find("INV_Misc_Book_09", 1, true))
  end)

  it("lists a skill once when the game lists it twice: a parent line and its child, or two lines of one name", function()
    local env = boot(world)
    local S = env.pack.Sheet
    -- (2026-12-17, the user: Alchemy stood twice on the sheet) Forever lists a profession as retail does
    local lines = {
      { name = "Professions", isHeader = true },
      { name = "Alchemy", skillID = 171, rank = 0, maxRank = 0, parentSkillLineID = 0 },
      { name = "Alchemy", skillID = 2485, rank = 210, maxRank = 225, parentSkillLineID = 171 },
      { name = "Herbalism", skillID = 2550, rank = 150, maxRank = 225, parentSkillLineID = 182 },   -- the child first
      { name = "Herbalism", skillID = 182, rank = 0, maxRank = 0 },
      { name = "Secondary Skills", isHeader = true },
      { name = "Cooking", skillID = 185, rank = 75, maxRank = 150 },
      { name = "Cooking", skillID = 9100, rank = 75, maxRank = 150 },                               -- no parent names it
      { name = "Weapon Skills", isHeader = true },
      { name = "Swords", skillID = 43, rank = 280, maxRank = 300 },
      { name = "Two-Handed Swords", skillID = 55, rank = 200, maxRank = 300, parentSkillLineID = 43 },
      { name = "Languages", isHeader = true },
      { name = "Language: Common", skillID = 98, rank = 300, maxRank = 300 },
    }
    _G.C_SkillInfo = { GetNumSkillLines = function() return #lines end, GetSkillLineInfo = function(i) return lines[i] end }
    local sk = S.Skills()
    assert.are.equal(2, sk.profession.n)
    local a, h = sk.profession[1], sk.profession[2]
    -- the numbers and the id of the line that has a cap (what a tile reads), the parent's id for the icon
    assert.are.same({ "Alchemy", 2485, 171, 210, 225 }, { a.name, a.id, a.base, a.rank, a.max })
    assert.are.same({ "Herbalism", 2550, 182, 150, 225 }, { h.name, h.id, h.base, h.rank, h.max })
    assert.are.equal(1, sk.secondary.n)
    assert.are.equal(2, sk.weapon.n)                              -- a weapon skill is never folded into another
    assert.are.equal("Common", sk.language[1].name)
    -- a second read gives the same (the maps are emptied each time)
    sk = S.Skills()
    assert.are.same({ 2, 1, 1 }, { sk.profession.n, sk.secondary.n, sk.language.n })
  end)

  it("reads the realm another way when the game's first answer is empty, and has none when all are", function()
    local env = boot(world)
    local S = env.pack.Sheet
    _G.GetRealmName = function() return "" end                    -- (Forever, 2026-12-17: every saved realm is "")
    assert.is_nil(S.Identity().realm)
    _G.UnitFullName = function() return "Tester", "Elsewhere" end
    assert.are.equal("Elsewhere", S.Identity().realm)
    _G.UnitFullName = nil
  end)

  it("offers a profession's skill as a reading with its cap as the target, picked among professions only", function()
    local env = boot(world)
    local HC, pack = env.HC, env.pack
    assert.are.equal(187, (HC:Reading("hcstats:profession", "now", 186)))
    assert.are.equal(225, HC:ReadingTarget("hcstats:profession", 186))
    assert.are.equal(45, (HC:Reading("hcstats:profession", "now", 356)))    -- rank and what gear adds
    assert.are.equal("noarg", (select(4, HC:Reading("hcstats:profession", "now"))))
    assert.is_true(pack.IsProfession({ id = 186, name = "Mining", group = "Professions" }))
    assert.is_true(pack.IsProfession({ id = 9002, name = "Survival", group = "Secondary Skills" }))
    assert.is_false(pack.IsProfession({ id = 43, name = "Swords", group = "Weapon Skills" }))
    assert.is_false(pack.IsProfession({ id = 594, name = "Holy", group = "Class Skills" }))
    assert.is_false(pack.IsProfession(nil))
    assert.are.equal("hcstats:professions", HC:GetReading("hcstats:profession").tracker)
    HC:SetTrackerOn("hcstats:professions", false)
    assert.are.equal("off", (select(2, HC:Reading("hcstats:profession", "now", 186))))
  end)

  it("reads who the character is, experience and the purse", function()
    local env = boot(world)
    local S = env.pack.Sheet
    local who = S.Identity()
    assert.are.same({ "Tester", "Paladin", "PALADIN", "Human", 34, "The Alliance", "Knights", "Initiate", "Realm" },
      { who.name, who.class, who.classToken, who.race, who.level, who.faction, who.guild, who.guildRank, who.realm })
    local xp = S.Experience()
    assert.are.same({ 300, 1000, 150, false }, { xp.cur, xp.max, xp.rested, xp.capped })
    env.game.capped = true
    assert.is_true(S.Experience().capped)
    assert.are.equal(123456, S.Money())
    assert.are.equal("Goldshire", S.Home())
    assert.are.equal("Elwynn Forest", S.Zone())
    assert.are.same({ 5, 28 }, { S.Bags() })
  end)

  it("keeps the last attribute bonus, speed and weapon damage read while the game hides them in combat", function()
    local env = boot(world)
    local S = env.pack.Sheet
    local a = S.Attribute(1)
    assert.are.same({ 50, 5, 45, false }, { a.eff, a.bonus, a.base, a.stale })
    assert.are.same({ 200, false }, { S.Speed() })
    local w = S.Weapons()
    assert.are.same({ true, "Sword of Tests", 43, 40.4, 59.6, false }, { w[1].has, w[1].name, w[1].skillID, w[1].lo, w[1].hi, w[1].stale })
    assert.is_false(w[2].has)                                      -- nothing in the off hand
    assert.are.same({ true, 45, 30, 54 }, { w[3].has, w[3].skillID, w[3].lo, w[3].hi })   -- a bow: Bows
    env.game.combat = true
    a = S.Attribute(1)
    assert.are.same({ 50, 5, true }, { a.eff, a.bonus, a.stale })
    assert.are.same({ 200, true }, { S.Speed() })
    w = S.Weapons()
    assert.are.same({ 40.4, 59.6, true }, { w[1].lo, w[1].hi, w[1].stale })
    -- bare hands: the main hand still attacks, with Unarmed
    env.game.combat, env.game.main = false, nil
    w = S.Weapons()
    assert.are.same({ true, "Unarmed", 162 }, { w[1].has, w[1].name, w[1].skillID })
  end)

  it("lists what is worn slot by slot, and every reputation with its standing", function()
    local env = boot(world)
    local S = env.pack.Sheet
    local gear = S.Equipment()
    assert.are.equal(19, #gear)
    local main, head
    for _, e in ipairs(gear) do
      if e.slot == 16 then main = e elseif e.slot == 1 then head = e end
    end
    assert.are.same({ "Main hand", "tex16", 3, 0.3 }, { main.label, main.texture, main.quality, main.durability })
    assert.are.same({ "Head", "empty-HeadSlot" }, { head.label, head.empty })
    assert.is_nil(head.texture)
    assert.is_nil(head.durability)
    local reps = S.Reputations()
    assert.is_true(reps.ok)
    assert.are.equal(3, reps.n)
    assert.is_true(reps[1].header)
    assert.are.same({ "Stormwind", 72, "Friendly", 1200, 6000, false },
      { reps[2].name, reps[2].id, reps[2].standing, reps[2].cur, reps[2].span, reps[2].atWar })
    assert.are.same({ "Hostile", 2000, 3000, true }, { reps[3].standing, reps[3].cur, reps[3].span, reps[3].atWar })
    _G.FACTION_STANDING_LABEL5 = "Amical"                          -- the game's own word wins
    assert.are.equal("Amical", S.Reputations()[2].standing)
  end)

  it("leaves out what a client has no call for, without an error", function()
    local env = boot()
    local S = env.pack.Sheet
    local who = S.Identity()
    assert.is_nil(who.name)
    assert.is_nil(who.guild)
    assert.is_true(S.Experience().capped)
    assert.is_nil(S.Money())
    assert.is_nil(S.Attribute(1).eff)
    assert.is_nil((S.Speed()))
    assert.is_false(S.Skills().ok)
    assert.is_false(S.Reputations().ok)
    assert.is_nil(S.Bags())
    assert.is_nil(S.Home())
    assert.are.equal(19, #S.Equipment())
    assert.is_false(S.Weapons()[1].has)
    assert.is_nil(S.Call("NoSuchCall"))
    assert.is_nil((env.HC:Reading("hcstats:profession", "now", 186)))
    assert.is_false(env.pack.IsProfession({ id = 9001, name = "x", group = "y" }))
  end)
end)
