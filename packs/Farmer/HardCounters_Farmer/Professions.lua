-- Professions (0.7.1-alpha1, the user: "per-profession new counters/reading/tiles/boards ... and don't call all of
-- them baskets"): a board for every profession, as the Fishing basket is for Fishing. Farmer's DESIGN §4.11.
--
-- What is counted, and how the game tells us:
--   * A gather: your Herb Gathering, Mining or Skinning cast succeeds (UNIT_SPELLCAST_SUCCEEDED, the spell by id or
--     by the name of a known id); the loot window that opens next is that profession's haul, its own loot lines
--     (CHAT_MSG_LOOT, Loot's parser) its yield, while it is open or up to GRACE seconds after it closes.
--   * Disenchanting is Enchanting's: the cast is a craft, the dust and shards from its loot window are the yield.
--   * A craft: a recipe of yours succeeds. A spell is a recipe when the open profession window lists it (read when
--     the window opens or its list changes; kept by name for the session). What it makes is the next "You create"
--     line (LOOT_ITEM_CREATED_SELF, a CHAT_MSG_LOOT on Forever), up to GRACE seconds after the cast.
--   * A skill-up: "Your skill in Herbalism has increased to 152." (ERR_SKILL_UP_SI, CHAT_MSG_SKILL), matched to a
--     profession by the names of your skill lines.
-- Professions are keyed by Classic's skill line ids. Forever lists a profession twice (a parent line and a child
-- line, ids unprobed): a line is a profession's when its own id or its parent's is that profession's id.
local ADDON, ns = ...

local HC = HardCounters
if not HC or not ns.pack or not HC.RegisterReading then return end

local GetTime = GetTime
local type, pairs, ipairs, tonumber, pcall = type, pairs, ipairs, tonumber, pcall
local Parse = ns.Parse

---------------------------------------------------------------------------
-- The professions. `spells`: the casts that gather (Classic's ranks; a rank not listed still counts by its name).
-- `yield`, `rate`, `any`, `bags`: the yield reading's words. `board`: the ready-made board's name (none a basket:
-- that word is Fishing's). `opens`: the spell that opens its window (the first rank; later ranks share its name).
---------------------------------------------------------------------------

local GATHER, CRAFT = "gather", "craft"
local PROFS = {
  { key = "herbalism", skill = 182, kind = GATHER, name = "Herbalism", icon = 136065, board = "Herb satchel",
    spells = { 2366, 2368, 3570, 11993, 28695, 32605 },
    work = "Herbs picked", yield = "Herbs gathered", rate = "Herbs/h", any = "Every herb", bags = "Herbs in bags",
    what = "herbs (and whatever else the plant held)" },
  { key = "mining", skill = 186, kind = GATHER, opens = 2656, name = "Mining", icon = 136248, board = "Ore cart",
    spells = { 2575, 2576, 3564, 10248, 29354, 32606 },
    work = "Veins mined", yield = "Mining haul", rate = "Mining haul/h", any = "Everything mined", bags = "Mining haul in bags",
    what = "ore, stone and gems from veins, and the bars you smelt" },
  { key = "skinning", skill = 393, kind = GATHER, name = "Skinning", icon = 134366, board = "Hide bundle",
    spells = { 8613, 8617, 8618, 10768, 32678 },
    work = "Beasts skinned", yield = "Leather and hides", rate = "Hides/h", any = "Every hide", bags = "Hides in bags",
    what = "leather, hides and scales" },
  { key = "alchemy", skill = 171, kind = CRAFT, opens = 2259, name = "Alchemy", icon = 136240, board = "Alembic",
    yield = "Potions brewed", rate = "Potions/h", any = "Every brew", bags = "Potions in bags",
    what = "potions, elixirs, flasks, oils and transmutes" },
  { key = "blacksmithing", skill = 164, kind = CRAFT, opens = 2018, name = "Blacksmithing", icon = 136241, board = "Anvil",
    yield = "Metalwork forged", rate = "Metalwork/h", any = "Everything forged", bags = "Metalwork in bags",
    what = "weapons, armor, stones and rods" },
  { key = "enchanting", skill = 333, kind = CRAFT, opens = 7411, name = "Enchanting", icon = 136244, board = "Enchanter's pouch",
    disenchant = { 13262 },
    yield = "Dust and shards", rate = "Dust and shards/h", any = "Every material", bags = "Dust and shards in bags",
    what = "dust, essences and shards from disenchanting, and the rods, oils and wands you make" },
  { key = "engineering", skill = 202, kind = CRAFT, opens = 4036, name = "Engineering", icon = 136243, board = "Workbench",
    yield = "Gadgets built", rate = "Gadgets/h", any = "Every gadget", bags = "Gadgets in bags",
    what = "parts, explosives, gadgets and gear" },
  { key = "leatherworking", skill = 165, kind = CRAFT, opens = 2108, name = "Leatherworking", icon = 133611, board = "Tanning rack",
    yield = "Leather goods made", rate = "Leather goods/h", any = "Every piece", bags = "Leather goods in bags",
    what = "cured leather, armor, kits and bags" },
  { key = "tailoring", skill = 197, kind = CRAFT, opens = 3908, name = "Tailoring", icon = 136249, board = "Loom",
    yield = "Cloth goods sewn", rate = "Cloth goods/h", any = "Every piece", bags = "Cloth goods in bags",
    what = "bolts of cloth, robes, armor and bags" },
  { key = "cooking", skill = 185, kind = CRAFT, opens = 2550, name = "Cooking", icon = 133971, board = "Cookpot",
    yield = "Meals cooked", rate = "Meals/h", any = "Every dish", bags = "Meals in bags",
    what = "food and drink" },
  { key = "firstaid", skill = 129, kind = CRAFT, opens = 3273, name = "First Aid", icon = 135966, board = "Field kit",
    yield = "Bandages made", rate = "Bandages/h", any = "Every bandage", bags = "Bandages in bags",
    what = "bandages and anti-venom" },
}
local FISHING = 356                          -- Fishing's skill line: its skill-ups count here; the rest is Farmer.lua's
ns.PROFS = PROFS

local BY_SKILL, BY_KEY = {}, {}
local GATHER_SKILLS, CRAFT_SKILLS, ALL_SKILLS = {}, {}, {}
for _, p in ipairs(PROFS) do
  BY_SKILL[p.skill], BY_KEY[p.key] = p, p
  p.counter = "hcfarm:yield." .. p.key
  p.reading = "hcfarm:" .. p.key
  p.bagsReading = "hcfarm:" .. p.key .. ".bags"
  if p.kind == GATHER then GATHER_SKILLS[#GATHER_SKILLS + 1] = p.skill else CRAFT_SKILLS[#CRAFT_SKILLS + 1] = p.skill end
  ALL_SKILLS[#ALL_SKILLS + 1] = p.skill
end
ALL_SKILLS[#ALL_SKILLS + 1] = FISHING
ns.PROF_BY_SKILL = BY_SKILL

local PID = { gathers = "hcfarm:gather.work", crafts = "hcfarm:craft.work", skillups = "hcfarm:prof.skillups" }
ns.PID = PID

---------------------------------------------------------------------------
-- Skill lines: which profession a line is, its rank and cap, and the profession of a name (skill-up lines name it).
-- Read from C_SkillInfo's visible list; Forever lists a profession as a parent line and a child line, so a line is a
-- profession's when its own id or its parent's is that profession's id, and its rank is the one with the higher cap.
---------------------------------------------------------------------------

local SKILLS = {}                             -- every skill line id we key by, Fishing's included
for _, id in ipairs(ALL_SKILLS) do SKILLS[id] = true end

local function plain(v) return v ~= nil and not HC:IsSecret(v) end

--- The skill line id of ours a C_SkillInfo entry belongs to, or nil.
local function lineSkill(d)
  if type(d) ~= "table" or d.isHeader then return nil end
  local id, parent = d.skillID, d.parentSkillLineID
  if plain(id) and SKILLS[id] then return id end
  if plain(parent) and SKILLS[parent] then return parent end
  return nil
end

local lines = { at = -1, rank = {}, cap = {}, byName = {} }   -- rebuilt at most once a second
local function readLines()
  local t = GetTime()
  if t - lines.at < 1 then return lines end
  lines.at = t
  local rank, cap, byName = lines.rank, lines.cap, lines.byName
  for k in pairs(rank) do rank[k] = nil end
  for k in pairs(cap) do cap[k] = nil end
  local S = C_SkillInfo
  if type(S) ~= "table" or type(S.GetNumSkillLines) ~= "function" or type(S.GetSkillLineInfo) ~= "function" then return lines end
  local ok, n = pcall(S.GetNumSkillLines)
  if not ok or not plain(n) or type(n) ~= "number" then return lines end
  for i = 1, math.min(n, 120) do
    local okLine, d = pcall(S.GetSkillLineInfo, i)
    local id = okLine and lineSkill(d)
    if id then
      local r, m = d.rank, d.maxRank
      if plain(r) and plain(m) and type(r) == "number" and type(m) == "number" and m >= (cap[id] or -1) then
        rank[id], cap[id] = r, m
      end
      if plain(d.name) and type(d.name) == "string" then byName[d.name] = id end
    end
  end
  return lines
end
ns.ProfLines = readLines

--- Does the character have this profession? (cached with the lines: a second at most)
local function has(skill) return readLines().cap[skill] ~= nil end
ns.HasProfession = has

--- Your rank in a profession, and its cap (Apprentice 75 ... Artisan 300); nil when you don't have it.
local function rankOf(skill)
  local L = readLines()
  return L.rank[skill], L.cap[skill]
end
ns.ProfRank = rankOf

--- The profession a skill-up line names ("Herbalism"), or nil (a weapon skill, Defense).
local function skillByName(name)
  local L = readLines()
  local id = L.byName[name]
  if id == nil then
    lines.at = -1                              -- a line learned since: read again, once
    id = readLines().byName[name]
  end
  return id
end
ns.SkillByName = skillByName

--- A profession's name: the game's for a line you have, else ours (English).
local NAMES = { [FISHING] = "Fishing" }
for _, p in ipairs(PROFS) do NAMES[p.skill] = p.name end
local function profName(skill)
  if type(skill) ~= "number" then return tostring(skill) end
  local S = C_SkillInfo
  if type(S) == "table" and type(S.GetSkillLineInfoByID) == "function" then
    local ok, d = pcall(S.GetSkillLineInfoByID, skill)
    if ok and type(d) == "table" and plain(d.name) and type(d.name) == "string" and d.name ~= "" then return d.name end
  end
  return NAMES[skill] or ("Skill " .. skill)
end
ns.ProfName = profName

--- What one profession's work is called ("Herbs picked", "Alchemy crafts")
local function workLabel(skill)
  local p = BY_SKILL[skill]
  if p and p.work then return p.work end
  return profName(skill) .. " crafts"
end

local function itemLabel(key)
  if type(key) ~= "number" then return tostring(key) end
  local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name = GetItemInfo and GetItemInfo(key)
  if type(name) == "string" and name ~= "" then return name end
  return "Item " .. key
end

---------------------------------------------------------------------------
-- Counters and trackers. Every yield is its own counter (a board's mix lists one profession's items); the work and
-- the skill-ups are keyed by profession. Trackers: Gathering and Crafting (both on by default, as every tracker);
-- Fishing (Farmer.lua) lists the skill-ups too.
---------------------------------------------------------------------------

local CHAT = { status = "unverified", note = "profession activity is read from casts and chat lines, unverified on Forever (0.7.1)",
  ref = "api-surface.md#professions" }
local zone = { name = "zone", cap = 64 }
local prof = { name = "prof", cap = 32 }

local gatherCounters, craftCounters = {}, {}
for _, p in ipairs(PROFS) do
  local gathers = p.kind == GATHER
  HC:RegisterCounter({ id = p.counter, version = 1, kind = "flow", unit = "items", measures = { "sum", "count" },
    dimensions = gathers and { { name = "item", cap = 200 }, zone } or { { name = "item", cap = 200 } },
    aggregations = gathers and { {}, { "item" }, { "zone" } } or { {}, { "item" } },
    title = p.yield, category = "Professions", formatter = "number", accuracy = "exact", feasibility = CHAT,
    capture = { mode = "push-delta", source = gathers and "your loot after a gathering cast" or "\"You create\" after a recipe of yours" } })
  local list = gathers and gatherCounters or craftCounters
  list[#list + 1] = p.counter
end
HC:RegisterCounter({ id = PID.gathers, version = 1, kind = "flow", unit = "gathers", measures = { "sum", "count" },
  dimensions = { prof, zone }, aggregations = { {}, { "prof" }, { "zone" } }, title = "Gathers", category = "Professions",
  formatter = "number", accuracy = "exact", feasibility = CHAT,
  capture = { mode = "push-delta", source = "UNIT_SPELLCAST_SUCCEEDED of a gathering spell" } })
HC:RegisterCounter({ id = PID.crafts, version = 1, kind = "flow", unit = "crafts", measures = { "sum", "count" },
  dimensions = { prof }, aggregations = { {}, { "prof" } }, title = "Crafts", category = "Professions",
  formatter = "number", accuracy = "exact", feasibility = CHAT,
  capture = { mode = "push-delta", source = "UNIT_SPELLCAST_SUCCEEDED of a recipe or a disenchant of yours" } })
HC:RegisterCounter({ id = PID.skillups, version = 1, kind = "flow", unit = "points", measures = { "sum", "count" },
  dimensions = { prof }, aggregations = { {}, { "prof" } }, title = "Profession skill-ups", category = "Professions",
  formatter = "number", accuracy = "exact", feasibility = CHAT,
  capture = { mode = "push-delta", source = "CHAT_MSG_SKILL (ERR_SKILL_UP_SI)" } })
-- Two stocks only the open profession window knows (TRADE_SKILL_SHOW, TRADE_SKILL_LIST_UPDATE): recipes known, and
-- those that still raise your skill (orange and yellow). Facts: a tile says when they were last seen.
PID.recipes, PID.skilling = "hcfarm:prof.recipes", "hcfarm:prof.skilling"
HC:RegisterCounter({ id = PID.recipes, version = 1, kind = "stock", unit = "recipes", measures = { "last" },
  dimensions = { prof }, aggregations = { {}, { "prof" } }, title = "Recipes known", category = "Professions",
  formatter = "number", accuracy = "exact", feasibility = CHAT, fact = true,
  capture = { mode = "push-delta", source = "the profession window's recipe list (C_TradeSkillUI)" } })
HC:RegisterCounter({ id = PID.skilling, version = 1, kind = "stock", unit = "recipes", measures = { "last" },
  dimensions = { prof }, aggregations = { {}, { "prof" } }, title = "Recipes that still give skill", category = "Professions",
  formatter = "number", accuracy = "exact", feasibility = CHAT, fact = true,
  capture = { mode = "push-delta", source = "the profession window's recipe difficulty (orange and yellow)" } })

gatherCounters[#gatherCounters + 1] = PID.gathers
craftCounters[#craftCounters + 1] = PID.crafts
craftCounters[#craftCounters + 1] = PID.recipes
craftCounters[#craftCounters + 1] = PID.skilling
HC:RegisterTracker("hcfarm:gathering", { title = "Gathering", category = "Farming", icon = 136065, counters = gatherCounters,
  default = "on", description = "Herbalism, Mining and Skinning: what each herb, vein or beast gave you, item by item,"
    .. " and how many you gathered." })
HC:RegisterTracker("hcfarm:crafting", { title = "Crafting", category = "Farming", icon = 136241, counters = craftCounters,
  default = "on", description = "Alchemy, Blacksmithing, Enchanting, Engineering, Leatherworking, Tailoring, Cooking,"
    .. " First Aid and smelting: what you make, item by item, your crafts and disenchants, and your recipes." })
HC:RegisterTracker("hcfarm:profskill", { title = "Profession skill", category = "Farming", icon = 136246,
  counters = { PID.skillups }, default = "on",
  description = "Skill-ups in every profession, Fishing's too: how fast your skill climbs and the time to your skill cap." })

---------------------------------------------------------------------------
-- The game's signals
---------------------------------------------------------------------------

local GRACE = 2
local createPat = {
  multi = HC:ChatPattern(_G.LOOT_ITEM_CREATED_SELF_MULTIPLE),
  one = HC:ChatPattern(_G.LOOT_ITEM_CREATED_SELF),
}
local skillUpPat = _G.ERR_SKILL_UP_SI and HC:ChatPattern(_G.ERR_SKILL_UP_SI)
if skillUpPat then skillUpPat = skillUpPat:gsub("%$$", "") end

--- "You create: [Minor Healing Potion]x3." -> itemID, quantity; nil for anything else.
local function created(msg)
  if type(msg) ~= "string" then return nil end
  local link, n
  if createPat.multi then link, n = msg:match(createPat.multi) end
  if not link and createPat.one then link = msg:match(createPat.one); n = 1 end
  if not link then return nil end
  local id = tonumber(link:match("item:(%d+)"))
  if not id then return nil end
  return id, tonumber(n) or 1
end
ns.ParseCreated = created

--- "Your skill in Herbalism has increased to 152." -> name, rank; nil for anything else.
local function skillUp(msg)
  if type(msg) ~= "string" or not skillUpPat then return nil end
  local name, rank = msg:match(skillUpPat)
  if not name then return nil end
  return name, tonumber(rank)
end
ns.ParseSkillUp = skillUp

-- Spells: our ids first, then the name of one of them (a rank or a later id still counts). Gathering and
-- disenchanting are known spells; recipes are learned from the profession window.
local SPELL_PROF, SPELL_ACT = {}, {}          -- spell id -> skill line, and what it does ("gather", "disenchant")
for _, p in ipairs(PROFS) do
  for _, id in ipairs(p.spells or {}) do SPELL_PROF[id], SPELL_ACT[id] = p.skill, "gather" end
  for _, id in ipairs(p.disenchant or {}) do SPELL_PROF[id], SPELL_ACT[id] = p.skill, "disenchant" end
end
local NAME_PROF, NAME_ACT                     -- spell name -> skill line, and what it does: built on first use
local RECIPES = {}                            -- recipe spell id -> skill line, or false (no recipe): this session
local recipeCount = 0
local RECIPE_CAP = 3000

local function spellName(id)
  local ok, name
  if C_Spell and C_Spell.GetSpellName then ok, name = pcall(C_Spell.GetSpellName, id)
  elseif GetSpellInfo then ok, name = pcall(GetSpellInfo, id) end
  if ok and type(name) == "string" and plain(name) then return name end
  return nil
end

--- The profession a successful cast of yours belongs to, and what it was: skill, "gather" | "disenchant" | "recipe";
--- nil for any other spell.
local function castProf(spellID)
  if not plain(spellID) or type(spellID) ~= "number" then return nil end
  local skill = SPELL_PROF[spellID]
  if skill then return skill, SPELL_ACT[spellID] end
  if not NAME_PROF then
    NAME_PROF, NAME_ACT = {}, {}
    for id, sk in pairs(SPELL_PROF) do
      local n = spellName(id)
      if n then NAME_PROF[n], NAME_ACT[n] = sk, SPELL_ACT[id] end
    end
  end
  local name = spellName(spellID)
  if not name then return nil end
  skill = NAME_PROF[name]
  if skill then return skill, NAME_ACT[name] end
  return nil
end

--- A skill line of ours from a profession id the game gives (a child line's id or its parent's), or nil.
local function ours(id, parent)
  if plain(id) and SKILLS[id] then return id end
  if plain(parent) and SKILLS[parent] then return parent end
  return nil
end

-- Recipes. On Forever a recipe's id is its spell's id, and the profession window's own code asks the game which
-- profession a recipe is (C_TradeSkillUI.GetTradeSkillLineForRecipe; GetProfessionInfoByRecipeID is the other way).
-- Where neither answers, the recipes the open window lists (learnRecipes, below) say it. Kept by spell id for the
-- session; a spell that is no recipe is kept too (false), so the game is asked once a spell. Bounded.
local function askRecipe(spellID)
  local T = C_TradeSkillUI
  if type(T) ~= "table" then return nil, false end
  local asked = false
  if type(T.GetTradeSkillLineForRecipe) == "function" then
    asked = true
    local ok, id, _, parent = pcall(T.GetTradeSkillLineForRecipe, spellID)
    local skill = ok and ours(id, parent)
    if skill then return skill, true end
  end
  if type(T.GetProfessionInfoByRecipeID) == "function" then
    asked = true
    local ok, info = pcall(T.GetProfessionInfoByRecipeID, spellID)
    if ok and type(info) == "table" then
      local skill = ours(info.professionID, info.parentProfessionID)
      if skill then return skill, true end
    end
  end
  return nil, asked
end

--- The spell that opens a profession's window ("Alchemy", "Smelting") is that profession's too, and the game says so
--- like a recipe's (seen in game 2026-12-22: 73 crafts counted, 50 made). Told by its name, which every rank shares,
--- or by the profession's own name.
local function opensWindow(spellID, skill)
  local p = BY_SKILL[skill]
  if p and p.opens == spellID then return true end
  local name = spellName(spellID)
  if not name then return false end
  return name == profName(skill) or (p ~= nil and p.opens ~= nil and name == spellName(p.opens))
end

local function recipeSkill(spellID)
  local known = RECIPES[spellID]
  if known ~= nil then return known or nil end
  local skill, asked = askRecipe(spellID)
  if skill and opensWindow(spellID, skill) then skill = nil end
  if recipeCount < RECIPE_CAP and (skill or asked) then
    RECIPES[spellID] = skill or false
    recipeCount = recipeCount + 1
  end
  return skill
end

--- The profession a successful cast of yours belongs to, and what it was: skill, "gather" | "disenchant" | "recipe";
--- nil for any other spell. Gathering and disenchanting first (by id, then by name), then recipes.
local function castWork(spellID)
  local skill, act = castProf(spellID)
  if skill then return skill, act end
  if not plain(spellID) or type(spellID) ~= "number" then return nil end
  skill = recipeSkill(spellID)
  if skill then return skill, "recipe" end
  return nil
end
ns.CastProf = castWork

--- Learn the recipes of the profession window that is open, so a cast of one is known even where the game won't say
--- (called at TRADE_SKILL_SHOW and TRADE_SKILL_LIST_UPDATE). Returns the window's profession, or nil.
local function windowSkill()
  local T = C_TradeSkillUI
  if type(T) ~= "table" then return nil end
  for _, fn in ipairs({ "GetChildProfessionInfo", "GetBaseProfessionInfo" }) do
    if type(T[fn]) == "function" then
      local ok, info = pcall(T[fn])
      if ok and type(info) == "table" then
        local skill = ours(info.professionID, info.parentProfessionID)
        if skill then return skill end
      end
    end
  end
  return nil
end

local function recipeIds()
  local T = C_TradeSkillUI
  for _, fn in ipairs({ "GetAllRecipeIDs", "GetFilteredRecipeIDs" }) do
    if type(T[fn]) == "function" then
      local ok, ids = pcall(T[fn])
      if ok and type(ids) == "table" then return ids end
    end
  end
  return nil
end

-- Two numbers only the window knows, kept when it opens: recipes known, and those that still give skill (orange and
-- yellow: Enum.TradeskillRelativeDifficulty Optimal 0 and Medium 1, or canSkillUp)
local function learnRecipes()
  local skill = windowSkill()
  if not skill then return nil end
  local ids = recipeIds()
  if not ids then return skill end
  local T = C_TradeSkillUI
  local known, skilling = 0, 0
  for _, id in ipairs(ids) do
    if plain(id) and type(id) == "number" then
      if RECIPES[id] == nil and recipeCount < RECIPE_CAP then RECIPES[id] = skill; recipeCount = recipeCount + 1 end
      if type(T.GetRecipeInfo) == "function" then
        local ok, info = pcall(T.GetRecipeInfo, id)
        if ok and type(info) == "table" and info.learned ~= false and not info.isGatheringRecipe then
          known = known + 1
          local d = info.relativeDifficulty
          if (plain(d) and (d == 0 or d == 1)) or (d == nil and info.canSkillUp == true) then skilling = skilling + 1 end
        end
      end
    end
  end
  if known > 0 then
    HC:Observe(PID.recipes, known, skill)
    HC:Observe(PID.skilling, skilling, skill)
  end
  return skill
end
ns.LearnRecipes = learnRecipes
ns.RECIPES = RECIPES

---------------------------------------------------------------------------
-- The work itself. One source listens while Gathering or Crafting is on. No allocation per event: state lives in
-- the upvalues below.
---------------------------------------------------------------------------

local open = { skill = nil, closedAt = nil }  -- a gathering or disenchanting loot window: whose, or when it closed
local pending = { skill = nil, at = nil }      -- a gather or disenchant that succeeded, its loot not open yet
local craft = { skill = nil, at = nil }        -- the last recipe that succeeded (what it makes comes as a chat line)
local lastRank = {}                            -- skill -> the rank the last skill-up line named

local function trackerOn(kind)
  return HC:IsTrackerOn(kind == GATHER and "hcfarm:gathering" or "hcfarm:crafting")
end

--- Is a loot line now part of a gather's (or disenchant's) haul? Its profession, or nil.
local function hauling(t)
  if open.skill then return open.skill end
  if open.closedAt and t - open.closedAt <= GRACE then return open.lastSkill end
  return nil
end

local function emitYield(skill, id, n)
  local p = BY_SKILL[skill]
  if not p or not trackerOn(p.kind) then return end
  if p.kind == GATHER then HC:Emit(p.counter, n, id, HC:ZoneKey()) else HC:Emit(p.counter, n, id) end
end

local function onCast(spellID, t)
  local skill, act = castWork(spellID)
  local p = skill and BY_SKILL[skill]
  if not p then return end
  if act == "gather" then
    if trackerOn(GATHER) then HC:Emit(PID.gathers, 1, skill, HC:ZoneKey()) end
    pending.skill, pending.at = skill, t                   -- its loot window comes next
  elseif act == "disenchant" then
    if trackerOn(CRAFT) then HC:Emit(PID.crafts, 1, skill) end
    pending.skill, pending.at = skill, t
  else
    if trackerOn(CRAFT) then HC:Emit(PID.crafts, 1, skill) end
    craft.skill, craft.at = skill, t                       -- what it makes comes as a "You create" line
  end
end

local function onSkillUp(msg)
  local name, rank = skillUp(msg)
  if not name then return end
  local skill = skillByName(name)
  if not skill then return end
  local n = 1
  local last = lastRank[skill]
  if rank and last and rank > last and rank - last <= 5 then n = rank - last end
  if rank then lastRank[skill] = rank end
  HC:Emit(PID.skillups, n, skill)                          -- (refused quietly while Profession skill is off)
  lines.at = -1                                            -- the rank moved: read it again
end

ns.ProfState = { open = open, pending = pending, craft = craft }

HC:RegisterSource("hcfarm:professions", { mode = "event",
  feeds = { PID.gathers, PID.crafts, PID.skillups, PID.recipes },
  events = { "UNIT_SPELLCAST_SUCCEEDED", "LOOT_READY", "LOOT_OPENED", "LOOT_CLOSED", "CHAT_MSG_LOOT", "CHAT_MSG_SKILL",
    "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE" },
  handler = function(event, a1, _, a3)
    local t = GetTime()
    if event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
      learnRecipes()
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
      if HC:IsSecret(a1) or a1 ~= "player" then return end
      onCast(a3, t)
    elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
      if open.skill == nil and pending.skill and pending.at and t - pending.at <= GRACE then
        open.skill, open.closedAt = pending.skill, nil
        pending.skill, pending.at = nil, nil
      end
    elseif event == "LOOT_CLOSED" then
      if open.skill then open.lastSkill, open.closedAt, open.skill = open.skill, t, nil end
    elseif event == "CHAT_MSG_LOOT" then
      if not HC:Readable(a1) then return end
      local id, n = created(a1)
      if id then
        if craft.skill and craft.at and t - craft.at <= GRACE then emitYield(craft.skill, id, n) end
        return
      end
      local skill = hauling(t)
      if not skill then return end
      id, n = Parse.loot(ns.pat, a1)
      if id then emitYield(skill, id, n) end
    elseif event == "CHAT_MSG_SKILL" then
      if not HC:Readable(a1) then return end
      onSkillUp(a1)
    end
  end })

---------------------------------------------------------------------------
-- Readings. Each profession: what it gave you (a list mix, one item or all) and how much of it you carry. Shared, with
-- the profession picked on the tile: gathers, crafts, skill-ups (and their time to your skill cap), the skill-up rate,
-- your skill itself, recipes known and those that still give skill.
---------------------------------------------------------------------------

local ALL = { "run", "session", "today", "week", "month", "year", "lifetime" }
local inBags = function(id)
  local count = (C_Item and C_Item.GetItemCount) or GetItemCount
  if type(id) ~= "number" or not count then return nil end
  local ok, n = pcall(count, id)
  if not ok or not plain(n) or type(n) ~= "number" then return nil end
  return n
end

--- One profession's yield in your bags: one item, or everything it ever gave this character.
local function bagsOf(p, arg)
  if arg ~= nil then return inBags(arg) end
  local sum = 0
  for _, id in ipairs(HC.CounterMembers and HC:CounterMembers(p.counter, "item") or {}) do sum = sum + (inBags(id) or 0) end
  return sum
end
ns.ProfBags = bagsOf

for i, p in ipairs(PROFS) do
  local tracker = p.kind == GATHER and "hcfarm:gathering" or "hcfarm:crafting"
  local param = { dim = "item", type = "enum", label = itemLabel, optional = true, anyLabel = p.any }
  local mine = function() return has(p.skill) end
  HC:RegisterReading(p.reading, { title = p.yield, rateTitle = p.rate, tracker = tracker, counter = p.counter,
    param = param, scopes = ALL, formatter = "number", order = 40 + i, mixList = true, applies = mine,
    description = p.name .. ": what it gave you, each item counted (" .. p.what .. "): pick one on the tile, or count"
      .. " them all. As a mix: each item with its count and share." })
  HC:RegisterReading(p.bagsReading, { title = p.bags, tracker = tracker, counter = p.counter, param = param,
    scopes = { "now" }, formatter = "number", order = 40.5 + i, mixList = true, refresh = { "BAG_UPDATE" }, applies = mine,
    description = "How many of the things " .. p.name .. " has given you you carry right now (bags only): one, or all"
      .. " of them. As a mix: each one with its count and share.",
    compute = function(_, _, arg) return bagsOf(p, arg) end })
end

local GATHER_PARAM = { dim = "prof", type = "enum", members = GATHER_SKILLS, label = workLabel }
local CRAFT_MEMBERS = {}
for _, s in ipairs(CRAFT_SKILLS) do CRAFT_MEMBERS[#CRAFT_MEMBERS + 1] = s end
CRAFT_MEMBERS[#CRAFT_MEMBERS + 1] = BY_KEY.mining.skill               -- smelting
local CRAFT_PARAM = { dim = "prof", type = "enum", members = CRAFT_MEMBERS, label = profName }
local SKILL_PARAM = { dim = "prof", type = "enum", members = ALL_SKILLS, label = profName }

HC:RegisterReading("hcfarm:gathers", { title = "%s", rateTitle = "%s/h", pickTitle = "Gathers: pick a profession",
  tracker = "hcfarm:gathering", counter = PID.gathers, param = GATHER_PARAM, scopes = ALL, formatter = "number", order = 52,
  description = "Herbs picked, veins mined or beasts skinned: one for every gathering cast that succeeded." })
HC:RegisterReading("hcfarm:crafts", { title = "%s crafts", rateTitle = "%s crafts/h", pickTitle = "Crafts: pick a profession",
  tracker = "hcfarm:crafting", counter = PID.crafts, param = CRAFT_PARAM, scopes = ALL, formatter = "number", order = 53,
  description = "Recipes of one profession you cast to the end: each potion, bar or bandage, each enchant (and each"
    .. " disenchant, for Enchanting). Something made three at a time is one craft." })

--- Your skill in one profession now; its cap is the natural target, so a bar fills toward it.
HC:RegisterReading("hcfarm:profskill", { title = "%s skill", pickTitle = "Skill: pick a profession", tracker = "hcfarm:profskill",
  param = SKILL_PARAM, scopes = { "now" }, formatter = "number", order = 54, hidden = true,
  refresh = { "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL" },
  description = "Your skill in one profession; as a bar it fills toward the cap of your rank (Apprentice 75 ... Artisan 300).",
  compute = function(_, _, arg) return (rankOf(arg)) end,
  target = function(arg)
    local _, cap = rankOf(arg)
    return cap
  end })
HC:RegisterReading("hcfarm:skillups", { title = "%s skill-ups", rateTitle = "%s skill-ups/h", pickTitle = "Skill-ups: pick a profession",
  tracker = "hcfarm:profskill", counter = PID.skillups, param = SKILL_PARAM, scopes = ALL, formatter = "number", order = 55,
  toward = "hcfarm:profskill",
  description = "Points your skill in one profession went up." })
HC:RegisterReading("hcfarm:ttskill", { aliasOf = "hcfarm:skillups", calc = "toTarget", order = 56,
  title = "Time to %s cap", calcMap = { total = "toTarget", recent = "toTargetRecent" },
  description = "The points left to your rank's cap divided by your skill-ups per hour over the same scope (or your pace now)." })

--- Skill-ups per hundred gathers, crafts or Fishing casts: how much your work still teaches you.
local function skillRate(get, scope, arg)
  local ups = get("hcfarm:skillups", scope)
  if type(ups) ~= "number" then return nil end
  local work
  if arg == FISHING then work = get("hcfarm:fishcasts", scope)
  else
    local p = BY_SKILL[arg]
    work = p and get(p.kind == GATHER and "hcfarm:gathers" or "hcfarm:crafts", scope)
    if p and p.key == "mining" then work = (type(work) == "number" and work or 0) + (get("hcfarm:crafts", scope) or 0) end
  end
  if type(work) ~= "number" or work <= 0 then return nil end
  return ups / work * 100
end
ns.SkillRate = skillRate
HC:RegisterReading("hcfarm:skillrate", { title = "%s skill-up rate", pickTitle = "Skill-up rate: pick a profession",
  tracker = "hcfarm:profskill", param = SKILL_PARAM, inputs = { "hcfarm:skillups", "hcfarm:gathers", "hcfarm:crafts", "hcfarm:fishcasts" },
  compute = skillRate, scopes = ALL, formatter = "percent", order = 57,
  description = "Skill-ups per hundred gathers, crafts or Fishing casts: when it falls, your nodes or recipes are going green." })

HC:RegisterReading("hcfarm:recipes", { title = "%s recipes known", pickTitle = "Recipes known: pick a profession",
  tracker = "hcfarm:crafting", counter = PID.recipes, param = SKILL_PARAM, scopes = { "now" }, formatter = "number", order = 58,
  description = "Recipes you know in one profession, counted when you last opened its window." })
HC:RegisterReading("hcfarm:skilling", { title = "%s recipes still giving skill", pickTitle = "Recipes still giving skill: pick a profession",
  tracker = "hcfarm:crafting", counter = PID.skilling, param = SKILL_PARAM, scopes = { "now" }, formatter = "number", order = 59,
  description = "Recipes that can still raise your skill (orange and yellow in the profession window), counted when you"
    .. " last opened it. At 0, learn new ones from a trainer." })

---------------------------------------------------------------------------
-- The boards: one a profession, listed under Your professions (the ones this character has) and Other professions.
---------------------------------------------------------------------------

if HC.RegisterBoardPreset and HC:Supports("professionBoards") then
  for _, p in ipairs(PROFS) do
    local s = p.skill
    local tiles = {
      { reading = p.reading, size = "large", extras = { "sparkline" } },
      { reading = p.reading, calc = "perHour", size = "half" },
      { reading = p.bagsReading, scope = "now", size = "half" },
    }
    local function add(t) tiles[#tiles + 1] = t end
    if p.kind == GATHER then
      add({ reading = "hcfarm:gathers", arg = s, size = "half" })
      add({ reading = "hcfarm:gathers", arg = s, calc = "perHour", size = "half" })
      -- (0.7.3) what the loot is worth (Farmer.lua's Loot value): everything looted while the board's timer runs, not
      -- the profession's items alone. Not on the crafting boards: what you make is no income until reagents come off
      add({ reading = "hcfarm:value", size = "half" })
      add({ reading = "hcfarm:value", calc = "perHour", size = "half" })
    else
      add({ reading = "hcfarm:crafts", arg = s, size = "half" })
      add({ reading = "hcfarm:skilling", arg = s, scope = "now", size = "half" })
    end
    add({ reading = "hcfarm:skillups", arg = s, size = "half" })
    add({ reading = "hcfarm:skillrate", arg = s, size = "half" })
    add({ reading = "hcfarm:profskill", arg = s, scope = "now", display = "bar", size = "line" })
    add({ reading = "hcfarm:ttskill", arg = s, size = "line" })
    add({ reading = p.reading, display = "mix" })
    if p.kind == GATHER or p.key == "enchanting" then add({ reading = p.bagsReading, scope = "now", display = "mix" }) end
    HC:RegisterBoardPreset("hcfarm:" .. p.key, { name = p.board, category = "profession", skill = s, tiles = tiles,
      tip = p.name .. ": what you " .. (p.kind == GATHER and "gather" or "make") .. " in a run (Reset starts it over), item by"
        .. " item with each one's share, what you carry, " .. (p.kind == GATHER and "what all your loot is worth, " or "")
        .. "your skill-ups, skill-up rate and the time to your skill cap." })
  end
end
