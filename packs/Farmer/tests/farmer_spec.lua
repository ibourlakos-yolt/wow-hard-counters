-- Farmer on the real Hard Counters engine (../../HardCounters), through its public API only.
local Env = require("env")
local S = require("strings")
Env.ROOT = "../../HardCounters"

local ITEMS = {
  [2589] = { name = "Linen Cloth", quality = 1, class = 7, sub = 5, price = 13 },
  [4306] = { name = "Silk Cloth", quality = 1, class = 7, sub = 5, price = 150 },
  [7909] = { name = "Aquamarine", quality = 2, class = 7, sub = 4, price = 1000 },
  [1234] = { name = "Grey Junk", quality = 0, class = 15, sub = 0, price = 5 },
  [6291] = { name = "Raw Brilliant Smallfish", quality = 1, class = 7, sub = 8, price = 1 },
  [6289] = { name = "Raw Longjaw Mud Snapper", quality = 1, class = 7, sub = 8, price = 1 },
  [6303] = { name = "Raw Slitherskin Mackerel", quality = 1, class = 7, sub = 8, price = 1 },
  [2447] = { name = "Peacebloom", quality = 1, class = 7, sub = 9, price = 1 },
  [765] = { name = "Silverleaf", quality = 1, class = 7, sub = 9, price = 2 },
  [118] = { name = "Minor Healing Potion", quality = 1, class = 0, sub = 1, price = 5 },
  [10940] = { name = "Strange Dust", quality = 1, class = 7, sub = 12, price = 10 },
  [2840] = { name = "Copper Bar", quality = 1, class = 7, sub = 7, price = 10 },
  -- (0.7.3) what an auction house refuses (binds when picked up, a quest item by bind type or by class), and an item
  -- no vendor buys. bind: GetItemInfo's 14th return (1 when picked up, 2 when equipped, 4 quest)
  [1121] = { name = "Feet of the Lynx", quality = 3, class = 4, sub = 2, price = 500, bind = 1 },
  [5359] = { name = "Sealed Letter", quality = 1, class = 15, sub = 4, price = 20, bind = 4 },
  [725] = { name = "Gnoll Paw", quality = 1, class = 12, sub = 0, price = 30, bind = 0 },
  [3300] = { name = "Rabbit's Foot", quality = 1, class = 15, sub = 4, price = 0 },
}

local function boot(opts)
  local env = Env.new()
  local game = { money = 100000, xp = 100, xpMax = 1000, level = 20, cached = {} }
  env.game = game
  -- the game first: Hard Counters' Basics (gold and XP per hour) reads these when it loads
  for k, v in pairs(S.enUS) do _G[k] = v end
  _G.GetMoney = function() return game.money end
  _G.UnitXP = function() return game.xp end
  _G.UnitXPMax = function() return game.xpMax end
  _G.UnitLevel = function() return game.level end
  _G.GetXPExhaustion = function() return nil end
  Env.BASICS = true
  env:load()
  Env.BASICS = nil
  -- Farmer's trackers start off (TRACKERS_AND_BOARDS §0.3): these specs test counting, so all on, full history
  env.settings = env.ns.DefaultProfile()
  env.settings.trackers = {}
  for _, id in ipairs(opts and opts.defaults and {} or { "hc:goldph", "hc:xpph", "hcfarm:ledger", "hcfarm:loot", "hcfarm:rep", "hcfarm:fishing",
    "hcfarm:gathering", "hcfarm:crafting", "hcfarm:profskill" }) do
    env.settings.trackers[id] = { on = true, history = "detailed", seen = true }
  end
  _G.C_Item = nil
  _G.GetItemInfoInstant = function(id) local it = ITEMS[id]; return id, nil, nil, nil, nil, it and it.class, it and it.sub end
  _G.GetItemInfo = function(id)
    local it = ITEMS[id]
    if not it or game.cached[id] == false then return nil end
    return it.name, nil, it.quality, nil, nil, nil, nil, nil, nil, nil, it.price, it.class, it.sub, it.bind
  end
  _G.GetInboxInvoiceInfo = function() return "seller" end
  _G.Enum = { PlayerInteractionType = { TradePartner = 1, Merchant = 5, TaxiNode = 6, Trainer = 7, MailInfo = 17,
    Auctioneer = 21 } }
  _G.C_Reputation = {
    GetNumFactions = function() return 1 end,
    GetFactionDataByIndex = function() return { name = "Timbermaw Hold", factionID = 576 } end,
    GetFactionDataByID = function(id)
      if id ~= 576 then return nil end
      return { name = "Timbermaw Hold", factionID = 576, currentStanding = 4500, currentReactionThreshold = 3000,
        nextReactionThreshold = 9000 }
    end,
  }
  local fns = {}
  for _, f in ipairs({ "Parse.lua", "Attribution.lua", "Farmer.lua", "Professions.lua" }) do
    assert(loadfile("HardCounters_Farmer/" .. f))("HardCounters_Farmer", fns)
  end
  env.farm = fns
  env:fire("ADDON_LOADED", "HardCounters")
  env.sv.HardCountersDB = _G.HardCountersDB
  env:fire("PLAYER_ENTERING_WORLD", true, false)
  return env
end

local function total(env, id, extra)
  local q = { counter = id, grain = "lifetime" }
  for k, v in pairs(extra or {}) do q[k] = v end
  return assert(env.HC:Query(q)).total
end

local function bySource(env, id, dim)
  local out = {}
  for _, r in ipairs(assert(env.HC:Query({ counter = id, grain = "lifetime", groupBy = dim }))) do out[r.member] = r.value end
  return out
end

local function gainMoney(env, copper)
  env.game.money = env.game.money + copper
  env:fire("PLAYER_MONEY")
end

describe("Farmer on Hard Counters", function()
  it("registers its pack, three counters, trackers, readings and views through the public API", function()
    local env = boot()
    local ids = env.HC:Counters()
    assert.are.equal(31, #ids)                        -- hc:time.active, Basics' 4, Farmer's 10, the professions' 16
    assert.truthy(env.HC:GetCounter("hcfarm:loot.items"))
    -- with the run scope, aliases included: Basics' 9 (Gold out: 2026-11-24; Journey's End: 2026-12-19), Farmer's 17 (vendorph: an alias;
    -- 0.7.3: Take, Loot value, AH value and two best drops), of
    -- which 7 are experimental (Hard Counters 0.5: Reputation gained and the six of casts, off until turned on)
    assert.are.equal(30, #env.ns.readingOrder)    -- + the eleven profession yields (0.7.1)
    local x = env.HC:ExperimentalReadings()
    assert.are.equal(8, #x)                           -- and Standing progress (no run scope)
    for _, r in ipairs(x) do env.HC:SetExperimentalOn(r.id, true) end
    assert.are.equal(37, #env.ns.readingOrder)
    assert.truthy(env.HC:GetView("hcfarm:ledger.in"))
    assert.is_true(env.HC:Supports("bigDimensions"))
    assert.are.equal(100000, total(env, "hc:money.owned", { measure = "last" }))
  end)

  it("keeps a ledger: loot money either order, vendor, repair, quest, AH mail", function()
    local env = boot()
    local HC = env.HC
    env:fire("CHAT_MSG_MONEY", "You loot 1 Gold, 5 Silver")
    gainMoney(env, 10500)
    gainMoney(env, 300)
    env:fire("CHAT_MSG_MONEY", "You loot 3 Silver")
    env:fire("MERCHANT_SHOW")
    gainMoney(env, 2000)                               -- sold something
    env:callHook("RepairAllItems")
    gainMoney(env, -1500)
    env:fire("MERCHANT_CLOSED")
    env:fire("QUEST_TURNED_IN", 123, 0, 5000)
    gainMoney(env, 5000)
    env:callHook("TakeInboxMoney", 1)
    gainMoney(env, 90000)
    gainMoney(env, 77)                                 -- nothing explains it
    env:advance(3)
    assert.are.same({ loot = 10800, vendor = 2000, quest = 5000, ah = 90000, other = 77 }, bySource(env, "hc:money.in", "source"))
    assert.are.same({ repair = 1500 }, bySource(env, "hc:money.out", "sink"))
    assert.are.equal(env.game.money, total(env, "hc:money.owned", { measure = "last" }))
    -- the ledger matches the GetMoney diff exactly
    assert.are.equal(env.game.money - 100000, total(env, "hc:money.in") - total(env, "hc:money.out"))
    local _ = HC
  end)

  it("FM-16: mail from and to your own characters is booked apart, and account-wide totals leave it out", function()
    local env = boot()
    local HC = env.HC
    env.sv.HardCountersDB.chars["Player-1-00000099"] = { name = "Alty", realm = "Test" }
    local senders = { [1] = "Alty", [2] = "Stranger", [3] = "Alty-Test" }
    _G.GetInboxInvoiceInfo = function() return nil end
    _G.GetInboxHeaderInfo = function(i) return nil, nil, senders[i] end
    local sendMoney = 0
    _G.GetSendMailMoney = function() return sendMoney end
    env:fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 17)
    env:callHook("TakeInboxMoney", 1)
    gainMoney(env, 4000)
    env:callHook("TakeInboxMoney", 2)
    gainMoney(env, 300)
    env:callHook("TakeInboxMoney", 3)
    gainMoney(env, 1000)
    sendMoney = 2000
    env:callHook("SendMail", "Alty", "gold", "")
    gainMoney(env, -2030)
    sendMoney = 500
    env:callHook("SendMail", "Stranger", "gold", "")
    gainMoney(env, -530)
    env:advance(3)
    assert.are.same({ alts = 5000, mail = 300 }, bySource(env, "hc:money.in", "source"))
    assert.are.same({ alts = 2000, mail = 560 }, bySource(env, "hc:money.out", "sink"))
    -- this character: all of it, as decided 2026-11-15; the account: none of what moved between its characters
    assert.are.equal(5300, (HC:Reading("hc:gold", "today")))
    assert.are.equal(300, (HC:Reading("hc:gold", "today", nil, "account")))
    assert.are.equal(2740, (HC:Reading("hc:net", "today")))
    assert.are.equal(-260, (HC:Reading("hc:net", "today", nil, "account")))
    _G.GetInboxHeaderInfo, _G.GetSendMailMoney = nil, nil
  end)

  it("closes windows whose _CLOSED event never fires (in game 2026-11-14: MAIL_CLOSED, TRAINER_CLOSED)", function()
    local env = boot()
    env:fire("MAIL_SHOW")
    env:fire("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", 17)
    env:callHook("TakeInboxMoney", 1)
    gainMoney(env, 400)                                -- a mail take
    env:fire("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 17)  -- no MAIL_CLOSED
    gainMoney(env, 25)                                 -- loot money, PLAYER_MONEY first
    env:fire("CHAT_MSG_MONEY", "You loot 25 Copper")
    env:fire("TRAINER_SHOW")                           -- old event only, then a loading screen
    env:fire("PLAYER_ENTERING_WORLD", false, false)
    gainMoney(env, -60)
    env:advance(3)
    assert.are.same({ ah = 400, loot = 25 }, bySource(env, "hc:money.in", "source"))
    assert.are.same({ other = 60 }, bySource(env, "hc:money.out", "sink"))
  end)

  it("keys looted items by numeric item ID with quality, category, vendor value and zone", function()
    local env = boot()
    env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_SELF_MULTIPLE:format(S.link(2589, "Linen Cloth"), 4))
    env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_SELF:format(S.link(7909, "Aquamarine")))
    env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_SELF:format(S.link(1234, "Grey Junk")))
    env:fire("CHAT_MSG_LOOT", "Bob receives loot: " .. S.link(4306) .. ".")
    assert.are.same({ [2589] = 4, [7909] = 1, [1234] = 1 }, bySource(env, "hcfarm:loot.items", "item"))
    assert.are.same({ cloth = 4, gem = 1, junk = 1 }, bySource(env, "hcfarm:loot.items", "category"))
    assert.are.same({ [1] = 4, [2] = 1, [0] = 1 }, bySource(env, "hcfarm:loot.items", "quality"))
    assert.are.equal(4 * 13 + 1000 + 5, total(env, "hcfarm:loot.vendorvalue"))
    local best = assert(env.HC:Query({ counter = "hcfarm:loot.vendorvalue", grain = "lifetime", measure = "max" }))
    assert.are.equal(1000, best.total)
    -- zone keys are numbers end to end (HC-25): the stored member and the record's context
    local zone = env.HC:ZoneKey()
    assert.are.equal("number", type(zone))
    local byZone = assert(env.HC:Query({ counter = "hcfarm:loot.items", grain = "lifetime", groupBy = "zone" }))
    assert.are.equal(zone, byZone[1].member)
    assert.are.equal(zone, best[1].ctx.zone)
  end)

  it("waits for item info that isn't cached yet", function()
    local env = boot()
    env.game.cached[4306] = false
    env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_SELF:format(S.link(4306, "Silk Cloth")))
    assert.is_nil(total(env, "hcfarm:loot.items"))
    env.game.cached[4306] = nil
    env:fire("GET_ITEM_INFO_RECEIVED", 4306, true)
    assert.are.equal(1, total(env, "hcfarm:loot.items"))
    assert.are.equal(150, total(env, "hcfarm:loot.vendorvalue"))
  end)

  it("counts XP by source across a level-up, and reputation by faction ID", function()
    local env = boot()
    env:fire("CHAT_MSG_COMBAT_XP_GAIN", S.enUS.COMBATLOG_XPGAIN_FIRSTPERSON:format("Kobold", 150))
    env.game.xp = 250
    env:fire("PLAYER_XP_UPDATE", "player")
    env:fire("QUEST_TURNED_IN", 1, 900, 0)
    env.game.xp, env.game.level, env.game.xpMax = 150, 21, 1200
    env:fire("PLAYER_XP_UPDATE", "player")
    env:advance(3)
    assert.are.same({ kill = 150, quest = 900 }, bySource(env, "hc:xp", "source"))
    env:fire("CHAT_MSG_COMBAT_FACTION_CHANGE", S.enUS.FACTION_STANDING_INCREASED:format("Timbermaw Hold", 25))
    assert.are.same({ [576] = 25 }, bySource(env, "hcfarm:rep", "faction"))
    -- FM-15: a reading with a parameter reads one faction, named by the pack
    assert.are.equal(25, (env.HC:Reading("hcfarm:repwith", "session", 576)))
    assert.are.equal(0, (env.HC:Reading("hcfarm:repwith", "session", 59)))
    assert.are.equal("Timbermaw Hold rep", env.ns.ReadingTitle(env.ns.readings["hcfarm:repwith"], 576))
    assert.are.same({ "run", "session", "fight", "pull", "today", "week", "month", "year", "lifetime" },
      env.HC:GetReading("hcfarm:repwith").scopes)
    -- (2026-11-24) folded into Reputation gained: the faction is the tile's choice, none for every faction
    assert.are.equal(25, (env.HC:Reading("hcfarm:rep", "session")))
    assert.are.equal(25, (env.HC:Reading("hcfarm:rep", "session", 576)))
    assert.are.equal("Reputation gained: Timbermaw Hold", env.ns.ReadingTitle(env.ns.readings["hcfarm:rep"], 576))
    assert.are.equal("hcfarm:rep", env.HC:GetReading("hcfarm:repwith").foldInto)
    assert.are.equal("hcfarm:items", env.HC:GetReading("hcfarm:looted").foldInto)
    -- XP by source as the tile's filter
    assert.are.equal(900, (env.HC:Reading("hc:xpgained", "session", { arg = { "quest" } })))
    -- HC-33: a bar toward the next standing (the faction API is unverified on Forever: nil when it can't say)
    assert.are.equal(1500, (env.HC:Reading("hcfarm:standing", "now", 576)))
    assert.are.equal(6000, env.HC:ReadingTarget("hcfarm:standing", 576))
    assert.is_nil((env.HC:Reading("hcfarm:standing", "now", 59)))
    assert.is_nil(env.HC:ReadingTarget("hcfarm:standing", 59))
    assert.is_nil(env.HC:ReadingTarget("hcfarm:standing", "Booty Bay"))
  end)

  it("gives the dungeon run and its bookmark their numbers: totals, gold/h, items, best drop", function()
    local env = boot()
    local HC = env.HC
    env:enterDungeon()
    assert.is_true(HC:IsInRun())
    env:fire("CHAT_MSG_MONEY", "You loot 50 Silver")
    gainMoney(env, 5000)
    env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_SELF_MULTIPLE:format(S.link(2589, "Linen Cloth"), 3))
    env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_SELF:format(S.link(7909, "Aquamarine")))
    env:advance(1800)
    local v, text = HC:Reading("hc:goldph", "run")
    assert.are.equal(10000, v)
    assert.are.equal("1g 0s 0c/h", text)
    assert.are.equal(4, (HC:Reading("hcfarm:items", "run")))
    -- FM-17: one reading per thing counted; the old per-hour id is an alias with the same value
    local vendor = 3 * 13 + 1000
    assert.are.equal(vendor, (HC:Reading("hcfarm:vendor", "run")))
    assert.are.equal(vendor * 2, (HC:Reading("hcfarm:vendorph", "run")))
    assert.are.equal(vendor * 2, (HC:Reading("hcfarm:vendor", "run", { calc = "perHour" })))
    assert.are.equal("hcfarm:vendor", HC:GetReading("hcfarm:vendorph").aliasOf)
    assert.are.equal(8, (HC:Reading("hcfarm:items", "run", { calc = "perHour" })))
    assert.are.equal(6, (HC:Reading("hcfarm:looted", "run", { arg = 2589, calc = "perHour" })))
    -- (HC-96) every flow reading also counts down to a target
    assert.are.same({ "total", "perHour", "recent", "trend", "toTarget", "toTargetRecent" }, HC:GetReading("hcfarm:rep").calcs)
    assert.are.same({ "total", "perHour", "recent", "trend", "toTarget", "toTargetRecent" }, HC:GetReading("hcfarm:looted").calcs)
    for _, id in ipairs({ "hcfarm:best", "hcfarm:standing", "hcfarm:inbags" }) do
      assert.are.same({ "total" }, HC:GetReading(id).calcs)
    end
    assert.are.equal("Items/h", env.ns.ReadingTitle(env.ns.readings["hcfarm:items"], nil, "perHour"))
    assert.are.equal("Loot vendor value/h recent", env.ns.ReadingTitle(env.ns.readings["hcfarm:vendor"], nil, "recent"))
    assert.are.equal(1000, (HC:Reading("hcfarm:best", "run")))
    -- FM-15: one item out of the run's item list, one source of the money
    assert.are.equal(3, (HC:Reading("hcfarm:looted", "run", 2589)))
    assert.are.equal(1, (HC:Reading("hcfarm:looted", "run", 7909)))
    assert.are.equal(5000, (HC:Reading("hc:goldfrom", "run", "loot")))
    assert.are.equal(0, (HC:Reading("hc:goldfrom", "run", "vendor")))
    -- HC-34: the items looted last are kept for the picker, newest first; "in bags" asks the game, not a counter
    assert.are.same({ 7909, 2589 }, env.ns.RecentMembers("hcfarm:loot.items", "item"))
    assert.is_nil((HC:Reading("hcfarm:inbags", "now", 2589)))        -- no item count API: no value, not 0
    _G.GetItemCount = function(id) return id == 2589 and 143 or 0 end
    assert.are.equal(143, (HC:Reading("hcfarm:inbags", "now", 2589)))
    assert.are.equal(0, (HC:Reading("hcfarm:inbags", "now", 7909)))
    assert.is_nil((HC:Reading("hcfarm:inbags", "now", "Linen Cloth")))
    assert.are.equal("In bags: Linen Cloth", env.ns.ReadingTitle(env.ns.readings["hcfarm:inbags"], 2589))
    _G.GetItemCount = nil
    env:leaveDungeon()
    local rec = HC:Bookmarks()[1]
    assert.are.equal("instance", rec.src)
    assert.are.equal(5000, rec.deltas["hc:money.in"].sum)
    assert.are.same({ loot = 5000 }, rec.deltas["hc:money.in"].by.source)
    assert.are.same({ [2589] = 3, [7909] = 1 }, rec.live["hcfarm:loot.items"].m)
    assert.are.equal(7909, rec.live["hcfarm:loot.vendorvalue"].max.item)
    assert.are.equal(1800, rec.activeSeconds)
  end)

  it("ignores secret values without touching them", function()
    local env = boot()
    env:fire("CHAT_MSG_LOOT", env:secretValue())
    env:fire("CHAT_MSG_MONEY", env:secretValue())
    env.game.money = env:secretValue()
    env:fire("PLAYER_MONEY")
    assert.is_nil(total(env, "hcfarm:loot.items"))
    assert.is_true(env.ns.health.session.secretsRejected >= 3)
  end)
end)

describe("auction prices (0.7.3)", function()
  -- a price source of the test's own: copper by item id, and what it was asked
  local function priceSource(env, prices)
    local asked = {}
    env.HC:RegisterPriceSource("test", { title = "Test", order = 1, available = function() return true end,
      price = function(id, link) asked[#asked + 1] = { id = id, link = link }; return prices[id] end })
    return asked
  end
  local function loot(env, id, n)
    local link = S.link(id, ITEMS[id].name)
    if n and n > 1 then env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_SELF_MULTIPLE:format(link, n))
    else env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_SELF:format(link)) end
  end
  local function read(env, id, opts, scope) return (env.HC:Reading(id, scope or "session", opts)) end
  local function state(env, id, scope, arg) return (select(4, env.HC:Reading(id, scope, arg))) end
  local function quality(env, id) return (select(6, env.HC:Reading(id, "session", { quality = true }))) end
  local function near(a, b) assert.is_true(type(a) == "number" and math.abs(a - b) < 1e-9) end

  -- linen sells for more at auction, an aquamarine at a vendor; the next three can't be auctioned, whatever the addon
  -- says of their ids; junk has no auction price; a rabbit's foot has no price at all
  local PRICES = { [2589] = 300, [7909] = 900, [1121] = 99999, [5359] = 7000, [725] = 7000 }
  local AUCTION, VENDOR = 4 * 300, 1000 + 500 + 20 + 30 + 5
  local function lootAll(env)
    loot(env, 2589, 4)
    for _, id in ipairs({ 7909, 1121, 5359, 725, 1234, 3300 }) do loot(env, id) end
  end

  it("writes AH value, Loot value at the higher price and Take, each item once", function()
    local env = boot()
    local asked = priceSource(env, PRICES)
    lootAll(env)
    -- vendor value as before
    assert.are.equal(4 * 13 + VENDOR, total(env, "hcfarm:loot.vendorvalue"))
    -- AH value: only what can be auctioned and has a price; the quantity multiplies
    assert.are.equal(4 * 300 + 900, total(env, "hcfarm:loot.auctionvalue"))
    assert.are.same({ cloth = 1200, gem = 900 }, bySource(env, "hcfarm:loot.auctionvalue", "category"))
    -- Loot value: the higher of the two, under the member whose price it was
    assert.are.same({ auction = AUCTION, vendor = VENDOR }, bySource(env, "hcfarm:loot.value", "priced"))
    assert.are.equal(AUCTION + VENDOR, total(env, "hcfarm:loot.value"))
    assert.are.same({ [env.HC:ZoneKey()] = AUCTION + VENDOR }, bySource(env, "hcfarm:loot.value", "zone"))
    assert.are.same({ auction = AUCTION, vendor = VENDOR }, bySource(env, "hcfarm:take", "from"))
    -- the item with neither price wrote nothing: six writes for seven lines
    assert.are.equal(6, total(env, "hcfarm:take", { measure = "count" }))
    assert.are.equal(10, total(env, "hcfarm:loot.items"))
    -- asked once a loot line, with the link, and never for what can't be auctioned
    local ids = {}
    for i, a in ipairs(asked) do ids[i] = a.id end
    assert.are.same({ 2589, 7909, 1234, 3300 }, ids)
    assert.are.equal(S.link(2589, "Linen Cloth"), asked[1].link)
    assert.are.same({}, env.errors)
  end)

  it("an equal price counts as the vendor's, which is certain", function()
    local env = boot()
    priceSource(env, { [2589] = 13 })
    loot(env, 2589, 2)
    assert.are.same({ vendor = 26 }, bySource(env, "hcfarm:loot.value", "priced"))
    assert.are.equal(26, total(env, "hcfarm:loot.auctionvalue"))
  end)

  it("keeps the best single drop of each counter with its item, quantity and zone", function()
    local env = boot()
    priceSource(env, PRICES)
    lootAll(env)
    local zone = env.HC:ZoneKey()
    for id, want in pairs({ ["hcfarm:loot.vendorvalue"] = { 1000, 7909, 1 }, ["hcfarm:loot.auctionvalue"] = { 1200, 2589, 4 },
      ["hcfarm:loot.value"] = { 1200, 2589, 4 } }) do
      local best = assert(env.HC:Query({ counter = id, grain = "lifetime", measure = "max" }))
      assert.are.equal(want[1], best.total, id)
      -- (storage gives a context back as text, the zone aside)
      assert.are.equal(want[2], tonumber(best[1].ctx.item), id)
      assert.are.equal(want[3], tonumber(best[1].ctx.qty), id)
      assert.are.equal(zone, best[1].ctx.zone, id)
      local m = env.ns.Session().max[id]
      assert.are.same({ want[1], want[2], want[3] }, { m.v, m.item, m.qty }, id)
    end
    assert.are.equal(1000, read(env, "hcfarm:best"))
    assert.are.equal(1200, read(env, "hcfarm:bestauction"))
    assert.are.equal(1200, read(env, "hcfarm:bestvalue"))
  end)

  it("Take adds looted coin and quest gold, to the copper Gold in counted; not sales, mail or auction income", function()
    local env = boot()
    priceSource(env, PRICES)
    env:fire("CHAT_MSG_MONEY", "You loot 1 Gold, 5 Silver")      -- the line first, then the money
    gainMoney(env, 10500)
    gainMoney(env, 300)                                          -- the money first, then the line
    env:fire("CHAT_MSG_MONEY", "You loot 3 Silver")
    env:fire("QUEST_TURNED_IN", 123, 0, 5000)
    gainMoney(env, 5000)
    env:fire("MERCHANT_SHOW")
    gainMoney(env, 2000)
    gainMoney(env, -700)
    env:fire("MERCHANT_CLOSED")
    env:callHook("TakeInboxMoney", 1)                            -- a seller's invoice
    gainMoney(env, 90000)
    _G.GetInboxInvoiceInfo = function() return nil end
    env:callHook("TakeInboxMoney", 2)
    gainMoney(env, 400)
    gainMoney(env, 77)                                           -- nothing explains it
    env:advance(3)
    assert.are.same({ loot = 10800, quest = 5000, vendor = 2000, ah = 90000, mail = 400, other = 77 },
      bySource(env, "hc:money.in", "source"))
    assert.are.same({ coin = 10800, quest = 5000 }, bySource(env, "hcfarm:take", "from"))
    -- and the loot beside it, in one reading, its parts the tile's choice
    loot(env, 2589, 4)
    loot(env, 7909)
    assert.are.equal(10800 + 5000 + 1200 + 1000, read(env, "hcfarm:take"))
    assert.are.equal(10800, read(env, "hcfarm:take", { arg = { "coin" } }))
    assert.are.equal(2200, read(env, "hcfarm:take", { arg = { "auction", "vendor" } }))
    assert.are.same({}, env.errors)
  end)

  it("with nothing keeping the money counters, Take holds the loot alone", function()
    local env = boot()
    env.HC:SetTrackerOn("hc:goldph", false)
    env.HC:SetTrackerOn("hcfarm:ledger", false)
    env:fire("CHAT_MSG_MONEY", "You loot 5 Silver")
    gainMoney(env, 500)
    loot(env, 7909)
    env:advance(3)
    assert.are.same({ vendor = 1000 }, bySource(env, "hcfarm:take", "from"))
  end)

  it("reads Take and Loot value whole, by part, per hour and part by part", function()
    local env = boot()
    local HC = env.HC
    priceSource(env, PRICES)
    env:enterDungeon()
    env:fire("CHAT_MSG_MONEY", "You loot 50 Silver")
    gainMoney(env, 5000)
    lootAll(env)
    env:advance(1800)
    local items = AUCTION + VENDOR
    assert.are.equal(5000 + items, read(env, "hcfarm:take", nil, "run"))
    assert.are.equal((5000 + items) * 2, read(env, "hcfarm:take", { calc = "perHour" }, "run"))
    assert.are.equal(items, read(env, "hcfarm:value", nil, "run"))
    assert.are.equal(items * 2, read(env, "hcfarm:value", { calc = "perHour" }, "run"))
    assert.are.equal(AUCTION, read(env, "hcfarm:value", { arg = { "auction" } }, "run"))
    assert.are.equal(VENDOR, read(env, "hcfarm:value", { arg = { "vendor" } }, "run"))
    assert.are.equal(2100, read(env, "hcfarm:auction", nil, "run"))
    assert.are.equal(1200, read(env, "hcfarm:bestvalue", nil, "run"))
    -- the parts behind a set, largest first, then the whole; nothing from quests: left out
    local rows = assert(HC:ReadingParts("hcfarm:take", "session", { arg = { "coin", "quest", "auction", "vendor" } }))
    local got = {}
    for i, r in ipairs(rows) do got[i] = r.kind == "total" and { "total", r.value } or { r.label, r.value } end
    assert.are.same({ { "Coin looted", 5000 }, { "Loot at vendor price", VENDOR }, { "Loot at AH price", AUCTION },
      { "total", 5000 + items } }, got)
    -- with nothing picked on the tile the same rows: the list of parts is fixed and adds up to the whole
    rows = assert(HC:ReadingParts("hcfarm:take", "session"))
    assert.are.equal(4, #rows)
    assert.are.equal("Coin looted", rows[1].label)
    assert.are.equal(5000 + items, rows[4].value)
    -- the words
    local R = env.ns.readings
    assert.are.equal("Take", env.ns.ReadingTitle(R["hcfarm:take"], nil))
    assert.are.equal("Take/h", env.ns.ReadingTitle(R["hcfarm:take"], nil, "perHour"))
    assert.are.equal("Take: Items only", env.ns.ReadingTitle(R["hcfarm:take"], { "auction", "vendor" }))
    assert.are.equal("Loot value/h", env.ns.ReadingTitle(R["hcfarm:value"], nil, "perHour"))
    assert.are.equal("Loot value: At vendor price", env.ns.ReadingTitle(R["hcfarm:value"], { "vendor" }))
    assert.are.equal("Loot value: At AH price", env.ns.ReadingTitle(R["hcfarm:value"], { "auction" }))
    assert.are.equal("AH value", env.ns.ReadingTitle(R["hcfarm:auction"], nil))
    assert.are.equal("AH value/h", env.ns.ReadingTitle(R["hcfarm:auction"], nil, "perHour"))
    assert.are.equal("Best drop (AH price)", env.ns.ReadingTitle(R["hcfarm:bestauction"], nil))
    assert.are.equal("Looted items, AH value", HC:GetCounter("hcfarm:loot.auctionvalue").title)
    -- the visit's bookmark keeps the best drop with its item
    env:leaveDungeon()
    assert.are.equal(2589, HC:Bookmarks()[1].live["hcfarm:loot.value"].max.item)
    assert.are.same({}, env.errors)
  end)

  it("marks what is estimated: all of the AH value, the auction part of Loot value and Take", function()
    local env = boot()
    priceSource(env, PRICES)
    loot(env, 7909)                                              -- a vendor pays more: nothing estimated yet
    assert.is_nil(quality(env, "hcfarm:value").estimate)
    assert.is_nil(quality(env, "hcfarm:take").estimate)
    loot(env, 2589, 4)
    local q = quality(env, "hcfarm:auction")
    assert.is_true(q.estimate)
    assert.are.equal("counter", q.estimateWhy)
    for _, id in ipairs({ "hcfarm:value", "hcfarm:take" }) do
      q = quality(env, id)
      assert.is_true(q.estimate, id)
      assert.are.equal("writes", q.estimateWhy, id)
      near(q.estimateShare, 1200 / 2200)
    end
    assert.is_nil(quality(env, "hcfarm:vendor").estimate)
  end)

  it("without an auction addon Loot value is the vendor value, and the auction readings say n/a", function()
    local env = boot()
    local HC = env.HC
    assert.is_nil(HC:PriceSource())
    lootAll(env)
    assert.are.equal(4 * 13 + VENDOR, read(env, "hcfarm:vendor"))
    assert.are.equal(read(env, "hcfarm:vendor"), read(env, "hcfarm:value"))
    assert.are.equal(read(env, "hcfarm:vendor"), read(env, "hcfarm:take"))
    assert.are.equal(1000, read(env, "hcfarm:bestvalue"))
    assert.is_nil(quality(env, "hcfarm:value").estimate)
    assert.is_nil(total(env, "hcfarm:loot.auctionvalue"))
    assert.are.equal("inapplicable", state(env, "hcfarm:auction", "session"))
    assert.are.equal("inapplicable", state(env, "hcfarm:bestauction", "session"))
    assert.are.equal("inapplicable", state(env, "hcfarm:price", "now", 2589))
    assert.are.equal("n/a", (select(2, HC:Reading("hcfarm:auction", "session"))))
    assert.is_nil(state(env, "hcfarm:value", "session"))
    -- one comes along, then the player chooses none
    priceSource(env, PRICES)
    assert.is_nil(state(env, "hcfarm:auction", "session"))
    HC:SetPriceSource("none")
    assert.are.equal("inapplicable", state(env, "hcfarm:auction", "session"))
    loot(env, 2589)
    assert.are.same({ vendor = 5 * 13 + VENDOR }, bySource(env, "hcfarm:loot.value", "priced"))
    assert.are.same({}, env.errors)
  end)

  it("reads one item's auction price now, and redraws when prices change", function()
    local env = boot()
    local HC = env.HC
    local prices = { [2589] = 300 }
    priceSource(env, prices)
    assert.are.equal(300, read(env, "hcfarm:price", 2589, "now"))
    prices[2589] = 450
    assert.are.equal(450, read(env, "hcfarm:price", 2589, "now"))
    local v, _, settled, why = HC:Reading("hcfarm:price", "now", 7909)     -- no price for it: no value, not 0
    assert.is_nil(v)
    assert.is_true(settled)
    assert.is_nil(why)
    local r = env.ns.readings["hcfarm:price"]
    assert.are.equal("AH price: Linen Cloth", env.ns.ReadingTitle(r, 2589))
    assert.are.equal("AH price: pick an item", env.ns.ReadingTitle(r, nil))
    env.ns.dirty = false
    env.ns.Fire("HC_PRICES_CHANGED")
    assert.is_true(env.ns.dirty)
  end)

  it("with two auction addons, values loot at their blend and lists each one's price behind AH price", function()
    local env = boot()
    local HC = env.HC
    local days = { a = 0, b = 3 }
    local function source(key, title, order, copper)
      HC:RegisterPriceSource(key, { title = title, order = order, available = function() return true end,
        price = function(id) return id == 2589 and copper or nil end, age = function() return days[key] end })
    end
    source("a", "Alpha", 1, 300)
    source("b", "Beta", 2, 150)
    loot(env, 2589, 4)                                           -- (300 + 150 / 2) / 1.5 = 250 each
    assert.are.equal(1000, total(env, "hcfarm:loot.auctionvalue"))
    assert.are.same({ auction = 1000 }, bySource(env, "hcfarm:loot.value", "priced"))
    assert.are.equal(250, read(env, "hcfarm:price", 2589, "now"))
    local function parts(id)
      local rows = HC:ReadingParts("hcfarm:price", "now", { arg = id })
      if not rows then return nil end
      local got = {}
      for i, r in ipairs(rows) do got[i] = { r.label, r.value, r.kind } end
      return got
    end
    assert.are.same({ { "Alpha (today)", 300, "part" }, { "Beta (3 days ago)", 150, "part" },
      { "AH price: Linen Cloth", 250, "total" } }, parts(2589))
    -- whole days, "1 day" alone, and nothing when the addon doesn't say
    days.a, days.b = 1.9, 0.9
    local got = parts(2589)
    assert.are.same({ "Beta (today)", "Alpha (1 day ago)" }, { got[1][1], got[2][1] })
    days.a, days.b = nil, 4.5
    got = parts(2589)
    assert.are.same({ "Alpha", "Beta (4 days ago)" }, { got[1][1], got[2][1] })
    assert.is_nil(parts(7909))                                   -- no price: nothing behind it
    -- the words
    local R = env.ns.readings
    assert.truthy(R["hcfarm:price"].description:find("with several, a blend where the freshest counts most.", 1, true))
    assert.truthy(R["hcfarm:auction"].description:find("your auction addons had", 1, true))
    -- a Hard Counters from before the blend: the price, with nothing behind it
    HC.AuctionPrices = nil
    assert.is_nil(parts(2589))
    assert.is_number(read(env, "hcfarm:price", 2589, "now"))
    assert.is_nil(env.ns.health.session.readingErrors)
    assert.are.same({}, env.errors)
  end)

  it("prices an item whose data came late by the link its loot line had", function()
    local env = boot()
    local asked = priceSource(env, { [4306] = 700, [1121] = 99999 })
    env.game.cached[4306], env.game.cached[1121] = false, false
    loot(env, 4306, 2)
    loot(env, 4306)
    loot(env, 1121)
    assert.are.equal(0, #asked)
    assert.is_nil(total(env, "hcfarm:loot.value"))
    env.game.cached[4306], env.game.cached[1121] = nil, nil
    env:fire("GET_ITEM_INFO_RECEIVED", 4306, true)
    env:fire("GET_ITEM_INFO_RECEIVED", 1121, true)
    assert.are.same({ { id = 4306, link = S.link(4306, "Silk Cloth") } }, asked)
    assert.are.equal(2100, total(env, "hcfarm:loot.auctionvalue"))
    assert.are.same({ auction = 2100, vendor = 500 }, bySource(env, "hcfarm:loot.value", "priced"))
  end)

  it("counts at vendor price on a Hard Counters without price sources", function()
    local env = boot()
    local HC = env.HC
    HC.AuctionPrice, HC.PriceSource, HC.EmitEstimateCtx = nil, nil, nil
    loot(env, 2589, 4)
    assert.are.same({ vendor = 52 }, bySource(env, "hcfarm:loot.value", "priced"))
    assert.are.same({ vendor = 52 }, bySource(env, "hcfarm:take", "from"))
    assert.are.equal("inapplicable", state(env, "hcfarm:auction", "session"))
    assert.are.same({}, env.errors)
  end)
end)

describe("the Fishing basket (2026-11-25)", function()
  local function loot(env, id, name, n)
    if n and n > 1 then env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_SELF_MULTIPLE:format(S.link(id, name), n))
    else env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_SELF:format(S.link(id, name))) end
  end

  it("counts loot from a fishing bobber only, by item, and the fish in your bags", function()
    local env = boot()
    local HC = env.HC
    local bobber = false
    _G.IsFishingLoot = function() return bobber end
    local bags = { [6291] = 7, [6289] = 2, [2589] = 40 }
    _G.GetItemCount = function(id) return bags[id] or 0 end
    -- a mob's loot is no catch
    env:fire("LOOT_OPENED", false)
    loot(env, 2589, "Linen Cloth", 2)
    env:fire("LOOT_CLOSED")
    assert.are.equal(0, (HC:Reading("hcfarm:fished", "session")))
    -- a bobber's: while the window is open, and just after it closes (auto loot)
    bobber = true
    env:fire("LOOT_READY", true)
    env:fire("LOOT_OPENED", true)
    loot(env, 6291, "Raw Brilliant Smallfish")
    env:fire("LOOT_CLOSED")
    bobber = false
    loot(env, 6291, "Raw Brilliant Smallfish", 2)
    env:advance(3)
    loot(env, 2589, "Linen Cloth")                     -- too late: no catch
    bobber = true
    env:fire("LOOT_OPENED", true)
    loot(env, 6289, "Raw Longjaw Mud Snapper")
    env:fire("LOOT_CLOSED")
    bobber = false
    assert.are.equal(4, (HC:Reading("hcfarm:fished", "session")))
    assert.are.equal(3, (HC:Reading("hcfarm:fished", "session", { arg = 6291 })))
    assert.are.equal(1, (HC:Reading("hcfarm:fished", "session", { arg = 6289 })))
    local _, text = HC:Reading("hcfarm:fished", "session", { arg = 6291 })
    assert.are.equal("3", text)
    -- in bags: one catch, or every item ever fished (the linen in the bags is no catch)
    assert.are.equal(7, (HC:Reading("hcfarm:fishbags", "now", { arg = 6291 })))
    assert.are.equal(9, (HC:Reading("hcfarm:fishbags", "now")))
    assert.are.equal(9, env.farm.FishInBags())
    assert.are.equal("Raw Brilliant Smallfish", env.ns.MemberLabel(env.ns.readings["hcfarm:fished"], 6291))
    assert.are.equal("Every catch", env.ns.MemberLabel(env.ns.readings["hcfarm:fished"], nil))
    _G.IsFishingLoot = nil
    _G.GetItemCount = nil
    assert.are.same({}, env.errors)
  end)

  it("without IsFishingLoot, loot right after your Fishing channel is a catch", function()
    local env = boot()
    local HC = env.HC
    _G.IsFishingLoot = nil
    _G.C_Spell = { GetSpellName = function(id) return (id == 7620 or id == 99999) and "Fishing" or "Frostbolt" end }
    -- someone else's channel and another spell don't count
    env:fire("UNIT_SPELLCAST_CHANNEL_START", "target", "c", 7620)
    env:fire("UNIT_SPELLCAST_CHANNEL_START", "player", "c", 116)
    env:fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", "c", 116)
    env:fire("LOOT_OPENED", false)
    loot(env, 2589, "Linen Cloth")
    env:fire("LOOT_CLOSED")
    assert.are.equal(0, (HC:Reading("hcfarm:fished", "session")))
    -- your Fishing (a rank told by name): the bobber clicked ends the channel, the loot opens
    env:advance(5)
    env:fire("UNIT_SPELLCAST_CHANNEL_START", "player", "c", 99999)
    env:advance(10)
    env:fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", "c", 99999)
    env:fire("LOOT_OPENED", false)
    loot(env, 6303, "Raw Slitherskin Mackerel")
    env:fire("LOOT_CLOSED")
    assert.are.equal(1, (HC:Reading("hcfarm:fished", "session", { arg = 6303 })))
    -- long after the channel: a mob's loot again
    env:advance(30)
    env:fire("LOOT_OPENED", false)
    loot(env, 2589, "Linen Cloth")
    env:fire("LOOT_CLOSED")
    assert.are.equal(1, (HC:Reading("hcfarm:fished", "session")))
    assert.is_true(env.farm.IsFishingSpell(7620))
    assert.is_false(env.farm.IsFishingSpell(116))
    _G.C_Spell = nil
    assert.are.same({}, env.errors)
  end)

  it("counts casts, the ones that got away, the catch rate and each catch's wait (0.3.0-beta3)", function()
    local env = boot()
    local HC = env.HC
    local bobber = false
    _G.IsFishingLoot = function() return bobber end
    local function castFor(seconds, outcome, lootFirst)
      env:fire("UNIT_SPELLCAST_CHANNEL_START", "player", "c", 7620)
      env:advance(seconds)
      if outcome == "caught" then
        bobber = true
        if lootFirst then env:fire("LOOT_OPENED", true) end
        env:fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", "c", 7620)
        env:advance(0.3)
        if not lootFirst then env:fire("LOOT_READY", true); env:fire("LOOT_OPENED", true) end
        loot(env, 6291, "Raw Brilliant Smallfish")
        env:fire("LOOT_CLOSED")
        bobber = false
      else
        env:fire("UNIT_SPELLCAST_CHANNEL_STOP", "player", "c", 7620)
      end
      env:advance(3)                                        -- past the grace: a miss is settled by its timer
    end
    castFor(8, "caught")
    castFor(20, "missed")                                   -- nothing bit, or clicked too late
    castFor(4, "caught", true)                              -- the loot before the channel's end
    -- a cast broken by a new one: settled as got away at once
    env:fire("UNIT_SPELLCAST_CHANNEL_START", "player", "c", 7620)
    env:advance(1)
    castFor(12, "caught")
    -- someone else's Fishing, and a mob's loot after the grace, count nothing
    env:fire("UNIT_SPELLCAST_CHANNEL_START", "party1", "c", 7620)
    env:fire("UNIT_SPELLCAST_CHANNEL_STOP", "party1", "c", 7620)
    env:advance(3)
    env:fire("LOOT_OPENED", false)
    env:fire("LOOT_CLOSED")
    local function r(id, scope) return (HC:Reading(id, scope or "session")) end
    assert.are.equal(5, r("hcfarm:fishcasts"))
    assert.are.equal(2, r("hcfarm:fishmissed"))
    assert.are.equal(60, r("hcfarm:fishrate"))
    assert.are.equal(3, r("hcfarm:fished"))
    -- waits: 8.0, 4.0 (the loot came first), 12.0 → average 8, longest 12, total 24
    assert.is_true(math.abs(r("hcfarm:fishwait") - 8) < 0.01)
    assert.is_true(math.abs(r("hcfarm:fishtime") - 24) < 0.01)
    local _, text = HC:Reading("hcfarm:fishwait", "session")
    assert.are.equal("8.00 s", text)
    -- no casts: no rate
    assert.is_nil(env.farm.CatchRate(function() return 0 end, "session"))
    _G.IsFishingLoot = nil
    assert.are.same({}, env.errors)
  end)

  it("offers the Fishing basket board: a run total, per hour, in bags and two list mixes", function()
    local env = boot()
    local HC = env.HC
    assert.is_true(HC:Supports("boardPresets"))
    local t = HC:GetTracker("hcfarm:fishing")
    assert.are.equal("Fishing", t.title)
    local r = env.ns.readings["hcfarm:fished"]
    assert.is_true(r.mixList)
    assert.is_true(env.ns.readings["hcfarm:fishbags"].mixList)
    assert.are.same({ "BAG_UPDATE" }, env.ns.readings["hcfarm:fishbags"].refresh)
  end)
end)

describe("Farmer's trackers", function()
  it("start on and New: everything of Farmer's counts from the first login; switched off, one counts nothing", function()
    -- (2026-12-17, the user: "activate all counters and trackers by default for everyone"; they started off before)
    local env = boot({ defaults = true })
    local HC = env.HC
    for _, id in ipairs({ "hcfarm:ledger", "hcfarm:loot", "hcfarm:fishing", "hcfarm:rep" }) do
      assert.is_true(HC:IsTrackerOn(id))
      assert.is_true(HC:GetTracker(id).new)
      assert.is_false(HC:GetTracker(id).chosen)      -- on by its default, not by the player's choice
    end
    local active = {}
    for _, s in ipairs(env.ns.SourceStats()) do active[s.id] = s.active end
    assert.is_true(active["hcfarm:loot"])
    assert.is_true(active["hcfarm:rep"])
    assert.is_true(active["hcfarm:money"])           -- names the sources of Basics' money and XP
    env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_SELF:format(S.link(7909, "Aquamarine")))
    assert.is_true(HC:CounterState("hcfarm:loot.items").active)
    assert.is_nil(select(4, HC:Reading("hcfarm:items", "session")))
    -- Loot has no tile yet: it counts live only, nothing on disk
    assert.are.equal("off", HC:CounterState("hcfarm:loot.items").history)
    -- the Ledger needs daily history: on from the start, it keeps that for the money counters
    env:fire("CHAT_MSG_MONEY", "You loot 5 Silver")
    env.game.money = env.game.money + 500
    env:fire("PLAYER_MONEY")
    env:advance(3)
    assert.are.equal(500, env.ns.Win.Total(env.ns.Session(), "hc:money.in"))
    assert.are.equal("daily", HC:CounterState("hc:money.in").history)
    assert.is_true(HC:CounterState("hc:money.in").stored)
    -- what the player switches off stops counting and is theirs from then on
    HC:SetTrackerOn("hcfarm:loot", false)
    assert.is_false(HC:IsTrackerOn("hcfarm:loot"))
    assert.is_true(HC:GetTracker("hcfarm:loot").chosen)
    assert.is_false(HC:CounterState("hcfarm:loot.items").active)
    assert.are.equal("off", select(4, HC:Reading("hcfarm:items", "session")))
    assert.is_true(HC:IsTrackerOn("hcfarm:rep"))
  end)
end)

describe("professions (0.7.1)", function()
  local SPELLS = { [2366] = "Herb Gathering", [99001] = "Herb Gathering", [2575] = "Mining", [8613] = "Skinning",
    [13262] = "Disenchant", [7620] = "Fishing", [116] = "Frostbolt", [2330] = "Minor Healing Potion",
    [2660] = "Rough Sharpening Stone", [2657] = "Smelt Copper",
    [2259] = "Alchemy", [11611] = "Alchemy", [2656] = "Smelting" }
  -- Forever lists a profession twice: a parent line (Classic's id) and a child line (another id) of the same name
  local LINES
  local function skillLines(herbRank)
    LINES = {
      { name = "Professions", isHeader = true },
      { name = "Herbalism", skillID = 182, parentSkillLineID = 0, rank = 0, maxRank = 0 },
      { name = "Herbalism", skillID = 2556, parentSkillLineID = 182, rank = herbRank or 150, maxRank = 225 },
      { name = "Alchemy", skillID = 2485, parentSkillLineID = 171, rank = 60, maxRank = 75 },
      { name = "Mining", skillID = 2565, parentSkillLineID = 186, rank = 70, maxRank = 150 },
      { name = "Blacksmithing", skillID = 2477, parentSkillLineID = 164, rank = 10, maxRank = 75 },
      { name = "Enchanting", skillID = 2494, parentSkillLineID = 333, rank = 20, maxRank = 75 },
      { name = "Weapon Skills", isHeader = true },
      { name = "Swords", skillID = 43, parentSkillLineID = 0, rank = 40, maxRank = 50 },
    }
    _G.C_SkillInfo = {
      GetNumSkillLines = function() return #LINES end,
      GetSkillLineInfo = function(i) return LINES[i] end,
    }
  end
  local function setup()
    local env = boot()
    _G.C_Spell = { GetSpellName = function(id) return SPELLS[id] end }
    skillLines()
    return env, env.HC
  end
  local function teardown(env)
    _G.C_Spell, _G.C_SkillInfo, _G.C_TradeSkillUI, _G.GetItemCount = nil, nil, nil, nil
    assert.are.same({}, env.errors)
  end
  local function loot(env, id, name, n)
    if n and n > 1 then env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_SELF_MULTIPLE:format(S.link(id, name), n))
    else env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_SELF:format(S.link(id, name))) end
  end
  local function create(env, id, name, n)
    if n and n > 1 then env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_CREATED_SELF_MULTIPLE:format(S.link(id, name), n))
    else env:fire("CHAT_MSG_LOOT", S.enUS.LOOT_ITEM_CREATED_SELF:format(S.link(id, name))) end
  end
  local function cast(env, spell) env:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", spell, "") end
  local function r(HC, id, arg, scope, calc) return (HC:Reading(id, scope or "session", { arg = arg, calc = calc })) end

  it("counts a gather and its haul: the loot window after your gathering cast, by item; a mob's loot is no haul", function()
    local env, HC = setup()
    local bags = { [2447] = 12, [765] = 3, [2589] = 40 }
    _G.GetItemCount = function(id) return bags[id] or 0 end
    -- a mob's loot first: no gather before it
    env:fire("LOOT_OPENED", false)
    loot(env, 2589, "Linen Cloth", 2)
    env:fire("LOOT_CLOSED")
    -- a herb: the cast, then its loot window; one line inside it, one just after it closes (auto loot)
    cast(env, 2366)
    env:fire("LOOT_READY", true)
    env:fire("LOOT_OPENED", true)
    loot(env, 2447, "Peacebloom", 2)
    env:fire("LOOT_CLOSED")
    loot(env, 765, "Silverleaf")
    env:advance(5)
    loot(env, 2589, "Linen Cloth")                       -- too late: no haul
    -- another rank, told by its name, in another zone
    env.zone = 1429
    cast(env, 99001)
    env:fire("LOOT_OPENED", true)
    loot(env, 2447, "Peacebloom")
    env:fire("LOOT_CLOSED")
    -- someone else's cast and other spells count nothing
    env:fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "Cast-2", 2366, "")
    cast(env, 116)
    assert.are.equal(4, r(HC, "hcfarm:herbalism"))
    assert.are.equal(3, r(HC, "hcfarm:herbalism", 2447))
    assert.are.equal(2, r(HC, "hcfarm:gathers", 182))
    assert.are.equal(0, r(HC, "hcfarm:gathers", 186) or 0)
    assert.are.equal("Herbs picked", env.ns.ReadingTitle(env.ns.readings["hcfarm:gathers"], 182))
    -- in bags: one herb, or every one this character has gathered (the linen is none)
    assert.are.equal(15, r(HC, "hcfarm:herbalism.bags", nil, "now"))
    assert.are.equal(12, r(HC, "hcfarm:herbalism.bags", 2447, "now"))
    -- the loot still counts as loot too
    assert.is_true(r(HC, "hcfarm:items") >= 7)
    teardown(env)
  end)

  it("counts a craft and what it makes: the game names a recipe's profession; a create line needs a recipe before it", function()
    local env, HC = setup()
    _G.C_TradeSkillUI = {
      GetTradeSkillLineForRecipe = function(id)
        if id == 2330 then return 2485, "Alchemy", 171 end
        if id == 2657 then return 2565, "Mining", 186 end
        -- the spells that open the windows: the game names their profession too
        if id == 11611 then return 2485, "Alchemy", 171 end
        if id == 2656 then return 2565, "Mining", 186 end
        return nil
      end,
    }
    cast(env, 11611)                                   -- opening the window (any rank) is no craft
    cast(env, 2656)
    assert.are.equal(0, r(HC, "hcfarm:crafts", 171) or 0)
    assert.are.equal(0, r(HC, "hcfarm:crafts", 186) or 0)
    cast(env, 2330)
    create(env, 118, "Minor Healing Potion", 3)
    cast(env, 2330)
    create(env, 118, "Minor Healing Potion")
    env:advance(10)
    create(env, 118, "Minor Healing Potion")            -- no recipe just before: not counted
    cast(env, 116)                                     -- not a recipe: no craft
    -- smelting is Mining's craft: a craft, and its bar is Mining's haul
    cast(env, 2657)
    create(env, 2840, "Copper Bar")
    assert.are.equal(2, r(HC, "hcfarm:crafts", 171))
    assert.are.equal(4, r(HC, "hcfarm:alchemy"))
    assert.are.equal(1, r(HC, "hcfarm:crafts", 186))
    assert.are.equal(1, r(HC, "hcfarm:mining", 2840))
    assert.are.equal("Alchemy crafts", env.ns.ReadingTitle(env.ns.readings["hcfarm:crafts"], 171))
    -- a spell asked once: the answer is kept, and the game isn't asked again
    assert.are.equal(false, env.farm.RECIPES[116])
    assert.are.equal(171, env.farm.RECIPES[2330])
    teardown(env)
  end)

  it("knows a recipe from the open window where the game won't say, and counts recipes known and still giving skill", function()
    local env, HC = setup()
    local INFO = { [2660] = { learned = true, relativeDifficulty = 0 }, [2661] = { learned = true, relativeDifficulty = 1 },
      [2662] = { learned = true, relativeDifficulty = 3 }, [2663] = { learned = false, relativeDifficulty = 0 } }
    _G.C_TradeSkillUI = {
      GetChildProfessionInfo = function() return { professionID = 2477, parentProfessionID = 164 } end,
      GetAllRecipeIDs = function() return { 2660, 2661, 2662, 2663 } end,
      GetRecipeInfo = function(id) return INFO[id] end,
    }
    cast(env, 2660)                                    -- before the window opened: unknown
    assert.are.equal(0, r(HC, "hcfarm:crafts", 164) or 0)
    env:fire("TRADE_SKILL_SHOW")
    cast(env, 2660)
    create(env, 2589, "Linen Cloth")                  -- (any item will do)
    assert.are.equal(1, r(HC, "hcfarm:crafts", 164))
    assert.are.equal(1, r(HC, "hcfarm:blacksmithing"))
    assert.are.equal(3, r(HC, "hcfarm:recipes", 164, "now"))
    assert.are.equal(2, r(HC, "hcfarm:skilling", 164, "now"))
    teardown(env)
  end)

  it("counts a disenchant as Enchanting's craft and its dust as Enchanting's yield", function()
    local env, HC = setup()
    cast(env, 13262)
    env:fire("LOOT_OPENED", false)
    loot(env, 10940, "Strange Dust", 2)
    env:fire("LOOT_CLOSED")
    assert.are.equal(1, r(HC, "hcfarm:crafts", 333))
    assert.are.equal(2, r(HC, "hcfarm:enchanting", 10940))
    assert.are.equal(0, r(HC, "hcfarm:gathers", 333) or 0)
    teardown(env)
  end)

  it("counts skill-ups by profession (Forever's parent and child lines), the skill toward its cap and the skill-up rate", function()
    local env, HC = setup()
    env:fire("CHAT_MSG_SKILL", S.enUS.ERR_SKILL_UP_SI:format("Herbalism", 151))
    env:fire("CHAT_MSG_SKILL", S.enUS.ERR_SKILL_UP_SI:format("Herbalism", 152))
    env:fire("CHAT_MSG_SKILL", S.enUS.ERR_SKILL_UP_SI:format("Swords", 41))      -- a weapon skill: none of ours
    env:fire("CHAT_MSG_SKILL", S.enUS.ERR_SKILL_UP_SI:format("Alchemy", 61))
    assert.are.equal(2, r(HC, "hcfarm:skillups", 182))
    assert.are.equal(1, r(HC, "hcfarm:skillups", 171))
    assert.are.equal("Herbalism skill-ups", env.ns.ReadingTitle(env.ns.readings["hcfarm:skillups"], 182))
    -- the rank and cap of the line with the higher cap (the child here)
    skillLines(152)
    env:advance(2)
    assert.are.equal(152, r(HC, "hcfarm:profskill", 182, "now"))
    assert.are.equal(225, HC:ReadingTarget("hcfarm:profskill", 182))
    assert.is_true(env.farm.HasProfession(182))
    assert.is_false(env.farm.HasProfession(197))
    -- two skill-ups over four herbs: 50%
    for _ = 1, 4 do cast(env, 2366) end
    assert.are.equal(50, r(HC, "hcfarm:skillrate", 182))
    assert.are.equal("Time to Herbalism cap", env.ns.ReadingTitle(env.ns.readings["hcfarm:ttskill"], 182))
    teardown(env)
  end)

  it("counts nothing of gathering while Gathering is off", function()
    local env, HC = setup()
    HC:SetTrackerOn("hcfarm:gathering", false)
    cast(env, 2366)
    env:fire("LOOT_OPENED", true)
    loot(env, 2447, "Peacebloom")
    env:fire("LOOT_CLOSED")
    assert.are.equal(0, env.ns.Win.Total(env.ns.Session(), "hcfarm:gather.work") or 0)
    assert.are.equal(0, env.ns.Win.Total(env.ns.Session(), "hcfarm:yield.herbalism") or 0)
    teardown(env)
  end)

  it("names every profession's board, none of them a basket (that is Fishing's)", function()
    local env = setup()
    local seen = {}
    for _, p in ipairs(env.farm.PROFS) do
      assert.is_nil(p.board:lower():find("basket"))         -- (the user: "don't call all of them baskets")
      assert.is_nil(seen[p.board]); seen[p.board] = true
      assert.truthy(env.ns.readings[p.reading] and env.ns.readings[p.bagsReading])
    end
    assert.are.equal(11, #env.farm.PROFS)
    teardown(env)
  end)
end)
