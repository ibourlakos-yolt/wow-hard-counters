-- The real WoW adapter (Core/WoW.lua) with stubbed game globals: zone keys (HC-13).
local function load(game)
  local saved = {}
  local globals = {
    C_Timer = { After = function() end, NewTicker = function() end },
    issecretvalue = function() return false end,
    Enum = { UIMapType = { Micro = 5, Orphan = 6 } },
    C_Map = {
      GetBestMapForUnit = function() return game.map end,
      GetMapInfo = function(id) return game.maps and game.maps[id] or { mapType = 3, name = "Map " .. id } end,
    },
    IsInInstance = function() return game.instance ~= nil, game.instance or "none" end,
    GetInstanceInfo = function()
      if not game.instance then return "Eastern Kingdoms", "none", 0, "", 0, 0, false, 0 end
      return game.name, game.instance, 1, "Normal", 5, 0, false, game.id
    end,
  }
  for k, v in pairs(globals) do saved[k] = rawget(_G, k); rawset(_G, k, v) end
  local ns = { SV = {} }
  assert(loadfile("HardCounters/Core/WoW.lua"))("HardCounters", ns)
  for k in pairs(globals) do rawset(_G, k, saved[k]) end
  -- the adapter reads globals at call time for these; keep the stubs reachable through upvalues by re-setting
  return ns, globals
end

describe("zone keys (HC-13, HC-25)", function()
  it("key instances by 100000 + their instance ID, remember their names, and keep map IDs outdoors", function()
    local game = { map = 1453 }
    local ns, globals = load(game)
    for k, v in pairs(globals) do rawset(_G, k, v) end
    local W = ns.wow
    assert.are.equal(1453, W.zone())
    game.map, game.instance, game.id, game.name = nil, "party", 36, "Deadmines"
    assert.are.equal(100036, W.zone())
    assert.are.equal("Deadmines", W.mapName(100036))
    assert.are.equal("Instance 33", W.mapName(100033))
    assert.are.equal(36 + W.INSTANCE_BASE, W.zone())
    game.map = 291                                     -- even when the map API answers inside, the instance key wins
    assert.are.equal(100036, W.zone())
    game.instance, game.map = nil, nil
    assert.are.equal(0, W.zone())                      -- neither known: 0, never the zone text (HC-25)
    assert.are.equal(W.ZONE_UNKNOWN, W.zone())
    assert.are.equal("Unknown zone", W.mapName(0))
    assert.are.equal("Map 1453", W.mapName(1453))
    for k in pairs(globals) do rawset(_G, k, nil) end
  end)
end)

-- (0.8.0) One zip on five clients: which game this is, the old calls the Classic clients still use, and events a
-- client doesn't have.
describe("the other clients (0.8.0)", function()
  local function with(globals, fn)
    local saved = {}
    for k, v in pairs(globals) do saved[k] = rawget(_G, k); rawset(_G, k, v) end
    local ok, err = pcall(fn)
    for k in pairs(globals) do rawset(_G, k, saved[k]) end
    if not ok then error(err, 0) end
  end
  local BASE = { C_Timer = { After = function() end, NewTicker = function() end }, issecretvalue = false }

  local function adapter(extra)
    local g = {}
    for k, v in pairs(BASE) do g[k] = v end
    for k, v in pairs(extra or {}) do g[k] = v end
    if g.issecretvalue == false then g.issecretvalue = nil end
    local ns
    with(g, function()
      ns = { SV = {} }
      assert(loadfile("HardCounters/Core/WoW.lua"))("HardCounters", ns)
    end)
    return ns.wow, g
  end

  it("names the game from WOW_PROJECT_ID, else from the interface number", function()
    local cases = {
      { 18, nil, "forever" }, { 1, nil, "retail" }, { 19, nil, "mists" }, { 5, nil, "tbc" }, { 2, nil, "era" },
      { 99, nil, "other" },
      { nil, 16001, "forever" }, { nil, 120107, "retail" }, { nil, 50504, "mists" }, { nil, 20506, "tbc" },
      { nil, 11509, "era" }, { nil, 0, "other" },
    }
    for _, c in ipairs(cases) do
      local W, g = adapter({ WOW_PROJECT_ID = c[1], GetBuildInfo = function() return "x", "1", "", c[2] or 0 end })
      with(g, function()
        assert.are.equal(c[3], W.client(), "project " .. tostring(c[1]) .. ", interface " .. tostring(c[2]))
        assert.are.equal(c[1], W.projectId())
      end)
    end
  end)

  it("reads the faction list from the old globals where C_Reputation has no GetFactionDataByIndex", function()
    local F = { { "Alliance", true, true, 469 }, { "Stormwind", false, false, 72 }, { "Darnassus", false, false, 69 } }
    local W, g = adapter({
      GetNumFactions = function() return #F end,
      GetFactionInfo = function(i)
        local f = F[i]
        return f[1], "", 5, 0, 3000, 100, false, true, f[2], false, f[3], false, false, f[4]
      end,
    })
    with(g, function()
      local list = W.factions()
      assert.are.same({ { id = 469, name = "Alliance", group = "Alliance" }, { id = 72, name = "Stormwind", group = "Alliance" },
        { id = 69, name = "Darnassus", group = "Alliance" } }, list)
    end)
    local W2, g2 = adapter({})
    with(g2, function() assert.are.same({}, W2.factions()) end)   -- neither API: an empty list, never an error
  end)

  it("knows when the client can't encode a report, and lists addons through the old globals", function()
    local W, g = adapter({ GetNumAddOns = function() return 2 end,
      GetAddOnInfo = function(i) return ({ "A", "B" })[i] end, IsAddOnLoaded = function(i) return i == 2 end })
    with(g, function()
      assert.is_false(W.canEncode())
      assert.is_nil(W.encodeReport({}))
      assert.are.same({ "B" }, W.addonList())
    end)
    local W2, g2 = adapter({})
    with(g2, function()
      assert.are.same({}, W2.addonList())
      assert.is_false(W2.isSecret("x"))                 -- no issecretvalue on the Classic clients: nothing is secret
    end)
  end)

  it("skips an event the client doesn't have, notes it once, and lists it for the report", function()
    local registered = {}
    local frame = {
      RegisterEvent = function(_, e)
        if e == "NOT_HERE" or e == "ALSO_GONE" then error("Attempt to register unknown event \"" .. e .. "\"") end
        registered[e] = true
      end,
      UnregisterEvent = function(_, e) registered[e] = nil end,
      SetScript = function() end,
    }
    local counts, logs = {}, {}
    local ns = { wow = {}, Count = function(k) counts[k] = (counts[k] or 0) + 1 end,
      Log = function(level, _, fmt, ...) logs[#logs + 1] = { level, fmt:format(...) } end }
    with({ CreateFrame = function() return frame end }, function()
      assert(loadfile("HardCounters/Core/Events.lua"))("HardCounters", ns)
    end)
    assert.is_true(ns.On("PLAYER_MONEY", function() end))
    assert.is_false(ns.On("NOT_HERE", function() end))
    assert.is_false(ns.On("NOT_HERE", function() end))  -- asked again: not tried again, not noted again
    assert.is_false(ns.On("ALSO_GONE", function() end))
    assert.is_true(registered.PLAYER_MONEY)
    assert.are.equal(2, counts.eventsMissing)
    assert.is_true(ns.EventMissing("NOT_HERE"))
    assert.is_false(ns.EventMissing("PLAYER_MONEY"))
    assert.are.same({ "ALSO_GONE", "NOT_HERE" }, ns.MissingEventList())
    assert.are.same({ "ALSO_GONE" }, ns.MissingEventList(1))
    ns.Off("NOT_HERE", function() end)                 -- never registered: nothing to undo, no error
  end)
end)
