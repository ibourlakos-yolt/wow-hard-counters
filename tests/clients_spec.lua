-- (0.8.0) One zip on five clients: every addon loads, logs in, opens every window and logs out under the fake
-- client's other profiles (tests/helpers/client.lua PROFILES): Retail (an Evoker, level cap 90, no ratings event)
-- and Classic Era (no secret values, the old faction calls, no side-tab template, events it refuses). The profiles
-- are what our code can tell apart, not models of those games: the real gaps come from /hc report's client line.
local UI = require("ui_boot")

local function smoke(profile, check)
  UI.with(function(ctx)
    local env, nsHC = ctx.env, ctx.hc
    assert.is_true(nsHC.ready)
    for _, id in ipairs(nsHC.Windows.List()) do nsHC.Windows.Show(id, true) end
    env:advance(10)
    if check then check(ctx) end
    env:fire("PLAYER_LOGOUT")
    assert.are.same({}, env.errors)
  end, { client = { profile = profile } })
end

describe("the other clients (0.8.0)", function()
  it("Retail: loads, names itself, and an Evoker gets no class board but no error", function()
    smoke("retail", function(ctx)
      local nsHC = ctx.hc
      assert.are.equal("retail", ctx.HC:Client())
      assert.are.equal("World of Warcraft", nsHC.ClientName())
      assert.is_true(ctx.HC:Supports("clients"))
      if ctx.charstats then
        assert.are.same({}, nsHC.Tutorial.ClassPresets())          -- no Evoker board (yet)
        assert.is_true(nsHC.Tutorial.AnyClassPresets())             -- but Character Stats is loaded
      end
      assert.is_nil(nsHC.XPToCap and nsHC.XPToCap() or nil)         -- a cap of 90 is above the 1-60 table: blank
      local str, body = nsHC.BuildReport({})
      assert.is_string(str)
      assert.are.equal("retail", body.client.game)
      assert.are.equal(1, body.client.project)
    end)
  end)

  it("Classic Era: loads without the events it lacks, lists them, and reads factions the old way", function()
    smoke("era", function(ctx)
      local nsHC = ctx.hc
      assert.are.equal("era", ctx.HC:Client())
      assert.are.equal("Classic Era", nsHC.ClientName())
      assert.is_false(ctx.HC:IsSecret("anything"))                  -- no issecretvalue: nothing is secret
      local missing = nsHC.MissingEventList() or {}
      if ctx.farmer then                                            -- Farmer's windows listen for these
        assert.is_true(nsHC.EventMissing("PLAYER_INTERACTION_MANAGER_FRAME_SHOW"), table.concat(missing, ","))
      end
      for _, ev in ipairs(missing) do assert.is_true(ctx.client.lacks[ev], ev .. " was refused but the profile has it") end
      -- (the fake's list: the header Alliance without reputation of its own, then Stormwind under it)
      assert.are.same({ { id = 72, name = "Stormwind", group = "Alliance" } }, nsHC.wow.factions())
      local _, body = nsHC.BuildReport({})
      assert.are.equal("era", body.client.game)
      assert.are.same(missing, body.client.missing or {})
      local lines = table.concat(nsHC.ReportSummary(body), "\n")
      assert.is_truthy(lines:find("Which game: era", 1, true))
    end)
  end)

  it("Forever stays Forever", function()
    smoke("forever", function(ctx)
      assert.are.equal("forever", ctx.HC:Client())
      assert.are.equal("WoW Forever", ctx.hc.ClientName())
      assert.is_nil(ctx.hc.MissingEventList())
    end)
  end)
end)
