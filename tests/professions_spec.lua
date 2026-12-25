-- (0.7.1-alpha1) Profession boards: the preset category "profession" and its two groups, with Farmer loaded from
-- its TOC (Professions.lua among its files).
local UI = require("ui_boot")

describe("profession boards (0.7.1)", function()
  it("lists this character's professions first and the others in a submenu, the Fishing basket among them", function()
    UI.with(function(ctx)
      if not ctx.farmer then pending("Farmer not present"); return end
      local ns, HC = ctx.hc, ctx.HC
      local M = ns.BoardModel
      -- Forever lists a profession twice: a parent line with Classic's id and a child line with another
      local LINES = {
        { name = "Professions", isHeader = true },
        { name = "Herbalism", skillID = 182, parentSkillLineID = 0, rank = 0, maxRank = 0 },
        { name = "Herbalism", skillID = 2556, parentSkillLineID = 182, rank = 150, maxRank = 225 },
        { name = "Tailoring", skillID = 2540, parentSkillLineID = 197, rank = 20, maxRank = 75 },
      }
      rawset(_G, "C_SkillInfo", { GetNumSkillLines = function() return #LINES end, GetSkillLineInfo = function(i) return LINES[i] end })
      assert.is_true(HC:Supports("professionBoards"))
      assert.is_true(ns.wow.hasSkill(182))
      assert.is_true(ns.wow.hasSkill(197))                    -- by its parent's id alone
      assert.is_false(ns.wow.hasSkill(186))
      local by = {}
      for _, g in ipairs(M.PresetGroups()) do by[g.title] = g end
      local mine = {}
      for _, k in ipairs(by["Your professions"].keys) do mine[k] = true end
      assert.is_true(mine["hcfarm:herbalism"])
      assert.is_true(mine["hcfarm:tailoring"])
      assert.is_nil(mine["hcfarm:fishing"])
      local other = {}
      for _, k in ipairs(by["Other professions"].keys) do other[k] = true end
      assert.is_true(other["hcfarm:fishing"])                -- the Fishing basket left Activity for the professions
      assert.is_true(other["hcfarm:mining"])
      assert.is_true(by["Other professions"].more)
      -- (0.7.3) of Farmer's, Activity has the Auction block alone
      local activity = {}
      for _, k in ipairs(by.Activity.keys) do if k:find("^hcfarm:") then activity[#activity + 1] = k end end
      assert.are.same({ "hcfarm:auctionblock" }, activity)
      -- a board made from one keeps every tile: none of its readings is missing; the time to the cap is the
      -- skill-ups' toTarget (an alias folded into its reading)
      for _, key in ipairs({ "hcfarm:herbalism", "hcfarm:alchemy", "hcfarm:enchanting", "hcfarm:fishing" }) do
        local p = M.Preset(key)
        local b = M.Create(key)
        assert.are.equal(#p.tiles, #b.tiles, key)
        local folded = false
        for _, t in ipairs(b.tiles) do
          assert.is_nil(ns.readings[t.reading].experimental and key ~= "hcfarm:fishing" or nil, key .. " " .. t.reading)
          if t.reading == "hcfarm:skillups" and t.calc == "toTarget" then folded = true end
        end
        assert.is_true(folded, key)
      end
      -- (0.7.3) Loot value and Loot value/h on the gathering boards and the Fishing basket, side by side (halves go two to
      -- a row, so an even number of them comes before), right after the gathers or the casts; none on a crafting board
      local AFTER = { ["hcfarm:herbalism"] = "hcfarm:gathers", ["hcfarm:mining"] = "hcfarm:gathers",
        ["hcfarm:skinning"] = "hcfarm:gathers", ["hcfarm:fishing"] = "hcfarm:fishmissed", ["hcfarm:alchemy"] = false }
      for key, after in pairs(AFTER) do
        local tiles = M.Preset(key).tiles
        local at, halves = nil, 0
        for i, t in ipairs(tiles) do
          if t.reading == "hcfarm:value" then at = i; break end
          if t.size == "half" then halves = halves + 1 end
        end
        if after then
          assert.truthy(at, key)
          assert.are.equal(0, halves % 2, key)
          assert.are.equal(after, tiles[at - 1].reading, key)
          assert.are.equal("half", tiles[at].size, key)
          assert.is_nil(tiles[at].calc, key)
          assert.are.equal("hcfarm:value", tiles[at + 1].reading, key)
          assert.are.equal("perHour", tiles[at + 1].calc, key)
          assert.are.equal("half", tiles[at + 1].size, key)
        else
          assert.is_nil(at, key)
        end
      end
      -- the menus that list the groups draw them
      local items = ns.Boards.NewBoardItems()
      local seen = {}
      for _, it in ipairs(items) do seen[it.text] = it end
      assert.truthy(seen["Your professions"] and seen["Other professions"])
      rawset(_G, "C_SkillInfo", nil)
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("refuses a profession board without its skill line, and a skill line on another category", function()
    UI.with(function(ctx)
      local HC = ctx.HC
      local tile = { { reading = "hc:gold" } }
      assert.has_error(function() HC:RegisterBoardPreset("t:p", { name = "P", category = "profession", tiles = tile }) end)
      assert.has_error(function() HC:RegisterBoardPreset("t:q", { name = "Q", category = "activity", skill = 182, tiles = tile }) end)
      assert.has_error(function() HC:RegisterBoardPreset("t:r", { name = "R", category = "profession", skill = "182", tiles = tile }) end)
      HC:RegisterBoardPreset("t:s", { name = "S", category = "profession", skill = 182, tiles = tile })
      assert.are.equal(182, ctx.hc.BoardModel.Preset("t:s").skill)
    end)
  end)
end)
