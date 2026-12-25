-- Diagnostics probes for the planned packs (2026-12-16): Adventurer (AD-1), Soldier (SO-1), Abilities (AB-1),
-- Countdowns (CD-1), Farmer's leftovers (FM-5), and the auction prices (HC-116, 0.7.3). They run under the fake client
-- without an error (a missing API is "missing"), the AB-1 sampler pairs casts with their outcomes, and nothing they
-- keep names anyone.
local UI = require("ui_boot")

local LABELS = {
  "AD-1 quest log API", "AD-1 tracking and gossip", "AD-1 statistics", "AD-1 Questie",
  "SO-1 honor API", "SO-1 target identity",
  "AB-1 spell info", "AB-1 cooldown API", "AB-1 spellbook walk", "AB-1 damage meter",
  "CD-1 item cooldown", "CD-1 aura timing", "CD-1 duration objects", "CD-1 resets and lockouts", "CD-1 rested and mail",
  "CD-1 ammo", "FM-5 loot source", "HC-116 price sources", "FM-20 profession calls",
}
local EVENTS = {
  AD1 = { "QUEST_LOG_UPDATE", "QUEST_LOG_CRITERIA_UPDATE", "QUEST_WATCH_LIST_CHANGED", "QUEST_DETAIL", "UI_INFO_MESSAGE",
    "SUPER_TRACKING_CHANGED" },
  SO1 = { "PLAYER_PVP_KILLS_CHANGED", "HONOR_XP_UPDATE", "CHAT_MSG_COMBAT_HONOR_GAIN", "PVP_MATCH_COMPLETE",
    "PVP_MATCH_ACTIVE", "UPDATE_BATTLEFIELD_STATUS", "UPDATE_BATTLEFIELD_SCORE", "INSPECT_READY", "PLAYER_PVP_RANK_CHANGED",
    "PARTY_KILL", "UNIT_DIED" },
  AB1 = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_FAILED_QUIET",
    "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_STOP",
    "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_POWER_UPDATE", "SPELL_UPDATE_COOLDOWN", "SPELLS_CHANGED", "UNIT_PET" },
  CD1 = { "BAG_UPDATE_COOLDOWN", "UPDATE_INSTANCE_INFO", "MAIL_INBOX_UPDATE", "PLAYER_UPDATE_RESTING", "UPDATE_EXHAUSTION",
    "UPDATE_PENDING_MAIL" },
  Core = { "CHAT_MSG_SKILL" },
  FM20 = { "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_ITEM_CRAFTED_RESULT",
    "TRADE_SKILL_CRAFT_BEGIN", "NEW_RECIPE_LEARNED" },
}
local FEATURE = { AD1 = "AD-1", SO1 = "SO-1", AB1 = "AB-1", CD1 = "CD-1", Core = "Core", FM20 = "FM-20" }
local STRINGS = { DUEL_WINNER_KNOCKOUT = "SO-1", DUEL_WINNER_RETREAT = "SO-1", COMBATLOG_HONORGAIN = "SO-1",
  COMBATLOG_HONORAWARD = "SO-1", ERR_SKILL_UP_SI = "Core", INSTANCE_RESET_SUCCESS = "Core", INSTANCE_RESET_FAILED = "Core",
  INSTANCE_RESET_FAILED_OFFLINE = "Core", INSTANCE_RESET_FAILED_ZONING = "Core",
  SKILL_RANK_UP = "FM-20", ERR_LEARN_RECIPE_S = "FM-20", SPELL_FAILED_TRY_AGAIN = "FM-20", TRADESKILL_LOG_FIRSTPERSON = "FM-20" }

--- Run fn(ctx) with these globals put back afterwards, whatever happens.
local function withGlobals(names, fn)
  local saved = {}
  for _, n in ipairs(names) do saved[n] = rawget(_G, n) end
  local ok, err = pcall(UI.with, fn)
  for _, n in ipairs(names) do rawset(_G, n, saved[n]) end
  if not ok then error(err, 0) end
end

local function last(label)
  local h = _G.HardCountersDiagDB.probes.funcs[label]
  return h and h[#h]
end

--- Every string anywhere in v (keys too), for the privacy scans.
local function strings(v, out)
  out = out or {}
  if type(v) == "string" then out[#out + 1] = v
  elseif type(v) == "table" then for k, x in pairs(v) do strings(k, out); strings(x, out) end end
  return out
end

describe("planned-pack probes", function()
  it("lists every new probe, event, string and sampler, and runs them all under the fake client", function()
    UI.with(function(ctx)
      local D = ctx.diag
      local ab = _G.HardCountersDiagDB.probes.ab1
      for k in pairs(ab) do if k ~= "v" and k ~= "reg" then ab[k] = nil end end    -- (the DB outlives a boot)
      D.RunProbes()
      local byKey = {}
      for _, r in ipairs(D.ProbeList()) do byKey[r.key] = r end
      for _, label in ipairs(LABELS) do
        local rec = byKey["function:" .. label]
        assert.truthy(rec, label)
        assert.are.equal(label:match("^(%u%u%-%d+) "), rec.feature)
        local r = last(label)
        assert.truthy(r, label)
        assert.are.equal("string", type(r.status), label)
        assert.are_not.equal("error", r.status, label .. ": " .. tostring(r.detail))
        assert.are.equal("string", type(r.detail), label)
      end
      -- the fake client has no quest log, PvP or spell API: "missing", not an error
      assert.are.equal("missing", last("AD-1 quest log API").status)
      assert.are.equal("missing", last("AB-1 spell info").status)
      assert.are.equal("missing", last("FM-5 loot source").status)
      assert.are.equal("ok", last("SO-1 target identity").status)
      assert.are.equal("no target", last("SO-1 target identity").detail)
      assert.truthy(last("SO-1 honor API").detail:find("NotifyInspect(not called)=nil", 1, true))
      assert.truthy(last("AB-1 spell info").detail:find("spell=6603(fallback)", 1, true))
      for group, list in pairs(EVENTS) do
        for _, ev in ipairs(list) do
          local rec = byKey["event:" .. ev]
          assert.truthy(rec, ev)
          assert.are.equal(FEATURE[group], rec.feature, ev)
          assert.truthy(rec.status == "never fired" or rec.status == "missing" or rec.status == "ok", ev .. " " .. rec.status)
        end
      end
      for name, feature in pairs(STRINGS) do
        local rec = byKey["string:" .. name]
        assert.truthy(rec, name)
        assert.are.equal(feature, rec.feature)
        assert.are.equal("missing", rec.status)                       -- (the fake client defines none of them)
      end
      assert.are.equal("AB-1", byKey["sampler:ab1"].feature)
      assert.are.equal("CS-15", byKey["sampler:cs15"].feature)
      assert.are.equal("never fired", byKey["sampler:ab1"].status)
      local rs = D.ReportSection()
      assert.truthy(rs.samplers.cs15)
      assert.truthy(rs.samplers.ab1)
      assert.truthy(rs.funcs["AB-1 damage meter"])
      -- clearing every probe leaves the samplers counting: CS-15 and AB-1 take the next event without an error
      D.ClearProbes()
      D.Cs15Event("UNIT_COMBAT", "player", "MISS", "", ctx.env:secretValue(), 1)
      D.Ab1Event("UNIT_SPELLCAST_SUCCEEDED", "pet", "cast", 3110)
      assert.are.equal(1, _G.HardCountersDiagDB.probes.ab1.petSucceeded)
      assert.truthy(_G.HardCountersDiagDB.probes.cs15.outcomes.player)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("says which auction addons answer and how many common items have a price, never a price (HC-116, 0.7.3)", function()
    withGlobals({ "Auctionator", "TSM_API" }, function(ctx)
      local env, D, HC = ctx.env, ctx.diag, ctx.HC
      local LABEL = "HC-116 price sources"
      -- no auction addon: nothing to ask, still an answer
      assert.are.equal("ok", D.RunProbe(LABEL))
      local d = last(LABEL).detail
      assert.truthy(d:find("Auctionator=nil", 1, true), d)
      assert.truthy(d:find("auctionator=false tsm=false oribos=false auctioneer=false aux=false", 1, true), d)
      assert.truthy(d:find("active=nil setting=auto", 1, true), d)
      assert.is_nil(d:find("priced=", 1, true))
      assert.is_nil(d:find("blend=", 1, true))
      -- Auctionator with a price for four of the six
      local prices = { [2589] = 71234, [2592] = 71234, [2447] = 71234, [2770] = 71234 }
      rawset(_G, "Auctionator", { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) return prices[id] end,
        GetAuctionAgeByItemID = function() return 3 end,
      } } })
      env:fire("ADDON_LOADED", "Auctionator")
      assert.are.equal("ok", D.RunProbe(LABEL))
      d = last(LABEL).detail
      assert.truthy(d:find("Auctionator=table", 1, true), d)
      assert.truthy(d:find("auctionator=true tsm=false", 1, true), d)
      assert.truthy(d:find("active=auctionator setting=auto", 1, true), d)
      assert.truthy(d:find("priced=4/6 age=number", 1, true), d)
      assert.truthy(d:find("priceErrors=0 priceBenched=0", 1, true), d)
      assert.truthy(d:find("; auctionator:4/6 blend=1; ", 1, true), d)   -- each source that is here, and only those
      assert.is_nil(d:find("71234", 1, true), d)
      -- TradeSkillMaster beside it, with a price for two: one of them Auctionator has too
      local market = { ["i:2589"] = 81234, ["i:2318"] = 81234 }
      rawset(_G, "TSM_API", { GetCustomPriceValue = function(_, item) return market[item] end })
      assert.are.equal("ok", D.RunProbe(LABEL))
      d = last(LABEL).detail
      assert.truthy(d:find("active=blend setting=auto", 1, true), d)
      assert.truthy(d:find("priced=5/6 age=number", 1, true), d)
      assert.truthy(d:find("; auctionator:4/6 tsm:2/6 blend=2; ", 1, true), d)
      assert.is_nil(d:find("1234", 1, true), d)
      assert.is_true(#d <= 900)
      -- the player named one: the other is here and not asked, which is not "no price"
      HC:SetPriceSource("tsm")
      assert.are.equal("ok", D.RunProbe(LABEL))
      d = last(LABEL).detail
      assert.truthy(d:find("active=tsm setting=tsm", 1, true), d)
      assert.truthy(d:find("; auctionator:unasked tsm:2/6 blend=1; ", 1, true), d)
      HC:SetPriceSource("auto")
      -- an engine from before the blend: as it said then
      HC.AuctionPrices = nil
      assert.are.equal("ok", D.RunProbe(LABEL))
      d = last(LABEL).detail
      assert.truthy(d:find("priced=5/6 age=number; priceErrors=0", 1, true), d)
      assert.is_nil(d:find("blend=", 1, true), d)
      -- an engine from before 0.7.3
      HC.PriceSources = nil
      assert.are.equal("missing", D.RunProbe(LABEL))
      assert.truthy(last(LABEL).detail:find("HC:PriceSources=nil", 1, true))
      assert.are.same({}, env.errors)
    end)
  end)

  it("pairs casts with their outcomes, counts secret spell IDs without comparing them, matches mana to the cost", function()
    withGlobals({ "UnitPower", "C_Spell" }, function(ctx)
      local env, D = ctx.env, ctx.diag
      local power, combat = 100, false
      local costCalls = {}
      rawset(_G, "UnitPower", function() return power end)
      rawset(_G, "C_Spell", { GetSpellPowerCost = function(id)
        costCalls[#costCalls + 1] = id
        return { { type = 0, name = "MANA", cost = 30 } }
      end })
      D.B.Wow.inCombat = function() return combat end
      local ab = _G.HardCountersDiagDB.probes.ab1
      for k in pairs(ab) do if k ~= "v" and k ~= "reg" then ab[k] = nil end end    -- (the DB outlives a boot)
      local E = D.Ab1Event
      -- a cast: START, STOP, then SUCCEEDED, 30 mana gone
      E("UNIT_SPELLCAST_START", "player", "cast-1", 133)
      power = 70
      E("UNIT_SPELLCAST_STOP", "player", "cast-1", 133)
      E("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", 133)
      -- a cast that is interrupted (STOP after it)
      E("UNIT_SPELLCAST_START", "player", "cast-2", 133)
      E("UNIT_SPELLCAST_INTERRUPTED", "player", "cast-2", 133)
      E("UNIT_SPELLCAST_STOP", "player", "cast-2", 133)
      -- an instant in combat whose spell ID is secret: counted, never compared nor looked up
      combat = true
      local secret = setmetatable({}, {
        __index = function() error("a secret was indexed") end,
        __sub = function() error("a secret was used in arithmetic") end, __add = function() error("arithmetic") end,
        __lt = function() error("a secret was compared") end, __le = function() error("a secret was compared") end,
        __eq = function() error("a secret was compared") end, __concat = function() error("a secret was concatenated") end,
      })
      env.secret[secret] = true
      E("UNIT_POWER_UPDATE", "player", "MANA")
      power = 50
      E("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-3", secret)
      combat = false
      -- a failure with no START, a channel, someone else's cast, the pet's
      E("UNIT_SPELLCAST_FAILED", "player", "cast-4", 133)
      E("UNIT_SPELLCAST_CHANNEL_START", "player", "cast-5", 5143)
      E("UNIT_SPELLCAST_CHANNEL_UPDATE", "player", "cast-5", 5143)
      E("UNIT_SPELLCAST_CHANNEL_STOP", "player", "cast-5", 5143)
      E("UNIT_SPELLCAST_START", "party1", "cast-6", 133)
      E("UNIT_SPELLCAST_SUCCEEDED", "pet", "cast-7", 3110)
      E("UNIT_SPELLCAST_SUCCEEDED", env:secretValue(), "cast-8", 133)
      assert.are.equal(2, ab.started)
      assert.are.equal(1, ab.succeeded)
      assert.are.equal(1, ab.interrupted)
      assert.are.equal(1, ab.instant)
      assert.are.equal(1, ab.failedLoose)
      assert.are.equal(1, ab.stopOpen)
      assert.are.equal(1, ab.stopAfter)
      assert.are.equal(1, ab.channels)
      assert.are.equal(1, ab.channelUpdates)
      assert.are.equal(1, ab.channelStops)
      assert.are.equal(1, ab.petSucceeded)
      assert.are.equal(1, ab.unitSecret)
      assert.are.equal(1, ab.idSecretIn)
      assert.are.equal(10, ab.idPlainOut)                              -- (6 for the two casts, 4 for the failure and channel)
      assert.is_nil(ab.idPlainIn)
      assert.are.equal(1, ab.costCastYes)
      assert.are.equal(1, ab.costInstantUnknown)                       -- (secret ID: the cost is never asked)
      assert.are.equal(1, ab.powerEventFirst)
      assert.are.equal(3, ab.powerPlainOut)                            -- (both STARTs and the first SUCCEEDED)
      assert.are.equal(1, ab.powerPlainIn)
      assert.are.same({ 133 }, costCalls)
      -- flat small integers only: no spell IDs, no cast GUIDs
      for k, v in pairs(ab) do
        assert.are.equal("string", type(k))
        if k ~= "reg" then assert.are.equal("number", type(v), k) end
      end
      assert.are.same({}, env.errors)
    end)
  end)

  it("runs the damage meter probe again 3 s after the first fight ends", function()
    UI.with(function(ctx)
      local env, D = ctx.env, ctx.diag
      env:advance(11)                                                 -- (the automatic run after login)
      D.ClearProbe({ kind = "function", name = "AB-1 damage meter" })
      env:fire("PLAYER_REGEN_DISABLED")
      env:advance(3)                                                  -- the first fight's run, 2 s in
      assert.are.equal(1, #_G.HardCountersDiagDB.probes.funcs["AB-1 damage meter"])
      env:fire("PLAYER_REGEN_ENABLED")
      env:advance(2)
      assert.are.equal(1, #_G.HardCountersDiagDB.probes.funcs["AB-1 damage meter"])
      env:advance(2)
      assert.are.equal(2, #_G.HardCountersDiagDB.probes.funcs["AB-1 damage meter"])
      env:fire("PLAYER_REGEN_DISABLED"); env:advance(3); env:fire("PLAYER_REGEN_ENABLED"); env:advance(5)
      assert.are.equal(2, #_G.HardCountersDiagDB.probes.funcs["AB-1 damage meter"])   -- once per load
      assert.are.same({}, env.errors)
    end)
  end)

  it("reads quest, target, spell, cooldown, mail and loot shapes as types and counts, never names or GUIDs", function()
    local names = { "C_QuestLog", "C_SuperTrack", "C_GossipInfo", "GetStatistic", "Questie", "UnitExists", "UnitIsPlayer",
      "UnitIsEnemy", "UnitCanAttack", "UnitGUID", "UnitName", "UnitLevel", "UnitClass", "UnitRace", "C_Secrets",
      "C_SpellBook", "C_Spell", "GetItemCooldown", "C_UnitAuras", "GetNumSavedInstances", "GetSavedInstanceInfo",
      "MailFrame", "GetInboxNumItems", "GetInboxHeaderInfo", "GetNumLootItems", "GetLootSourceInfo", "C_DamageMeter",
      "Enum" }
    withGlobals(names, function(ctx)
      local env, D = ctx.env, ctx.diag
      local GUID = "Player-1234-0ABCDEF0"
      rawset(_G, "C_QuestLog", {
        GetNumQuestLogEntries = function() return 2, 1 end,
        GetInfo = function(i)
          if i == 1 then return { title = "Elwynn Forest", isHeader = true } end
          return { title = "Kobold Camp Cleanup", questID = 7, isHeader = false, level = 5 }
        end,
        GetQuestObjectives = function(id)
          assert.are.equal(7, id)
          return { { text = "Kobold Vermin slain: 3/10", numFulfilled = 3, numRequired = 10, type = "monster", finished = false } }
        end,
        IsQuestFlaggedCompleted = function() return true end,
        GetAllCompletedQuestIDs = function() return { 1, 2, 3 } end,
        GetQuestsOnMap = function() return { { questID = 7, x = 0.4321, y = 0.5 } } end,
        IsFailed = function() return false end,
      })
      rawset(_G, "C_SuperTrack", { GetSuperTrackedQuestID = function() return 7 end })
      rawset(_G, "C_GossipInfo", { GetOptions = function() end, SelectOption = function() end })
      rawset(_G, "GetStatistic", function() return "42" end)
      rawset(_G, "Questie", { db = { secret = "Bob" } })
      -- a hostile player target named Bob: his name secret, the rest plain
      rawset(_G, "UnitExists", function(u) return u == "target" end)
      rawset(_G, "UnitIsPlayer", function(u) return u == "target" end)
      rawset(_G, "UnitIsEnemy", function() return true end)
      rawset(_G, "UnitCanAttack", function() return true end)
      rawset(_G, "UnitGUID", function(u) return u == "target" and GUID or env.guid end)
      rawset(_G, "UnitName", function(u) if u == "target" then return env:secretValue(), nil end return "Tester" end)
      rawset(_G, "UnitLevel", function() return 23 end)
      rawset(_G, "UnitClass", function() return "Rogue", "ROGUE", 4 end)
      rawset(_G, "UnitRace", function() return nil end)
      rawset(_G, "C_Secrets", { ShouldUnitIdentityBeSecret = function() return true end })
      -- a spell from the spell book, its cost and cooldown (secret in this fight)
      rawset(_G, "Enum", setmetatable({ SpellBookSpellBank = { Player = 0 } }, { __index = rawget(_G, "Enum") }))
      rawset(_G, "C_SpellBook", {
        GetSpellBookItemInfo = function(i)                         -- (a passive first: skipped)
          if i == 1 then return { spellID = 6603, isPassive = true, name = "Fireball" } end
          if i == 2 then return { spellID = 133, isPassive = false, name = "Fireball" } end
        end,
        GetNumSpellBookSkillLines = function() return 2 end,
        GetSpellBookSkillLineInfo = function(i) return { name = "Fire", numSpellBookItems = i == 1 and 4 or 6 } end,
      })
      rawset(_G, "C_Spell", {
        GetSpellInfo = function() return { name = "Fireball", castTime = 3500, spellID = 133 } end,
        GetSpellPowerCost = function() return { { type = 0, cost = 30 } } end,
        GetSpellCooldown = function() return { startTime = env:secretValue(), duration = 0, isEnabled = true, isActive = false } end,
      })
      rawset(_G, "GetItemCooldown", function() return 0, 0, 1 end)
      rawset(_G, "C_UnitAuras", { GetAuraDataByIndex = function() return { name = "Arcane Intellect", spellId = 1459,
        duration = 1800, expirationTime = env:secretValue() } end })
      rawset(_G, "GetNumSavedInstances", function() return 1 end)
      rawset(_G, "GetSavedInstanceInfo", function() return "Deadmines", 12345, 3600, 1, true, false, 0, false, 5 end)
      rawset(_G, "MailFrame", { IsShown = function() return true end })
      rawset(_G, "GetInboxNumItems", function() return 1, 1 end)
      rawset(_G, "GetInboxHeaderInfo", function() return 1, 2, "Bob", "Your auction sold", 500, 0, 29.5, false end)
      rawset(_G, "GetNumLootItems", function() return 2 end)
      rawset(_G, "GetLootSourceInfo", function() return GUID, 1 end)
      rawset(_G, "C_DamageMeter", { IsDamageMeterAvailable = function() return true end,
        GetAvailableCombatSessions = function() return { { sessionID = 1, name = "Bob" } } end })
      D.B.Wow.inCombat = function() return true end
      D.RunProbes()
      local r = last("AD-1 quest log API")
      assert.are.equal("ok", r.status)
      assert.truthy(r.detail:find("GetInfo {isHeader:boolean level:number questID:number title:string}", 1, true), r.detail)
      assert.truthy(r.detail:find("GetQuestObjectives n=1 first: numFulfilled=number numRequired=number type=string"
        .. " finished=boolean", 1, true), r.detail)
      assert.truthy(r.detail:find("GetAllCompletedQuestIDs=count 3", 1, true))
      assert.truthy(r.detail:find("GetQuestsOnMap=count 1", 1, true))
      r = last("AD-1 tracking and gossip")
      assert.truthy(r.detail:find("GetSuperTrackedQuestID=function:number C_GossipInfo=table fns=2", 1, true), r.detail)
      assert.truthy(last("AD-1 statistics").detail:find("GetStatistic(60)=string", 1, true))
      assert.truthy(last("AD-1 Questie").detail:find("Questie=table QuestieLoader=nil", 1, true))
      r = last("SO-1 target identity")
      assert.are.equal("combat=in hostile=yes attack=yes guid=plain class=plain name=secret level=plain race=nil"
        .. " ShouldUnitIdentityBeSecret=function:boolean", r.detail)
      r = last("AB-1 spell info")
      assert.truthy(r.detail:find("spell=133(C_SpellBook)", 1, true), r.detail)
      assert.truthy(r.detail:find("castTime=number", 1, true))
      assert.truthy(r.detail:find("cost n=1 first={cost:number type:number}", 1, true))
      r = last("AB-1 cooldown API")
      assert.truthy(r.detail:find("isActive=boolean isEnabled=boolean", 1, true), r.detail)
      assert.truthy(r.detail:find("startTime:secret", 1, true))
      assert.truthy(last("AB-1 spellbook walk").detail:find("skill lines=2 items=10 unreadable=0", 1, true))
      assert.truthy(last("AB-1 damage meter").detail:find("sessions=n=1 first={name:string sessionID:number}", 1, true))
      assert.are.equal("combat=in GetItemCooldown(6948)=number,number,number C_Container.GetItemCooldown(6948)=missing",
        last("CD-1 item cooldown").detail)
      assert.truthy(last("CD-1 aura timing").detail:find("combat=in expirationTime=secret duration=number", 1, true))
      assert.truthy(last("CD-1 resets and lockouts").detail:find("GetNumSavedInstances=1 GetSavedInstanceInfo(1)=string,number", 1, true))
      assert.truthy(last("CD-1 rested and mail").detail:find("mailbox open: GetInboxHeaderInfo(1)=number,number,string,string,"
        .. "number,number,number,boolean daysLeft(7th)=number", 1, true))
      assert.are.equal("slots=2 GetLootSourceInfo(1)=string,number", last("FM-5 loot source").detail)
      -- events with name-like arguments: kept as types and message-type counts only
      local p = _G.HardCountersDiagDB.probes
      p.events.UI_ERROR_MESSAGE, p.events.UI_INFO_MESSAGE, p.events.INSPECT_READY = nil, nil, nil   -- (the DB outlives a boot)
      env:fire("CHAT_MSG_COMBAT_HONOR_GAIN", "Bob dies, honorable kill Rank: Private (Estimated Honor Points: 12)")
      env:fire("INSPECT_READY", GUID)
      env:fire("UI_INFO_MESSAGE", 287, "Bob slain: 1/8")
      env:fire("CHAT_MSG_SKILL", "Bob's skill in Mining has increased to 75.")
      env:fire("QUEST_DETAIL", "Bob")
      env:fire("PLAYER_PVP_KILLS_CHANGED", "player")
      for i = 1, 70 do env:fire("UI_ERROR_MESSAGE", i, "Bob is too far away") end
      assert.are.equal(1, p.events.UI_INFO_MESSAGE.arg1[287])
      assert.are.equal(60, p.events.UI_ERROR_MESSAGE.arg1n)
      assert.are.equal(10, p.events.UI_ERROR_MESSAGE.arg1over)
      assert.is_nil(p.events.UI_ERROR_MESSAGE.arg1[61])
      assert.are.equal("string", p.events.INSPECT_READY.sig)
      -- privacy: nothing the new probes keep has a name, a GUID, a quest title, objective text or a position
      local kept = { events = {}, funcs = {}, ab1 = p.ab1, cs15 = p.cs15 }
      for _, list in pairs(EVENTS) do for _, ev in ipairs(list) do kept.events[ev] = p.events[ev] end end
      kept.events.UI_ERROR_MESSAGE = p.events.UI_ERROR_MESSAGE
      for _, label in ipairs(LABELS) do kept.funcs[label] = p.funcs[label] end
      for _, s in ipairs(strings(kept)) do
        for _, bad in ipairs({ "Bob", "0ABCDEF0", "Player-1234", "Kobold", "Elwynn", "Fireball", "Arcane Intellect",
          "Deadmines", "Your auction", "0.4321", "Mining", "Rogue" }) do
          assert.is_nil(s:find(bad, 1, true), "kept: " .. s)
        end
      end
      assert.are.same({}, env.errors)
    end)
  end)
end)
