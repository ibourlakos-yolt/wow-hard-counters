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

-- (0.7.4) The game's colour picker, in both of its call shapes, and the frames of its HUD.
describe("the client's own interface", function()
  local GLOBALS = { "ColorPickerFrame", "OpacitySliderFrame", "ShowUIPanel", "UIParent", "PlayerFrame", "TargetFrame", "FocusFrame",
    "MinimapCluster", "ChatFrame1", "BuffFrame", "PetFrame" }
  local saved
  before_each(function()
    saved = {}
    for _, k in ipairs(GLOBALS) do saved[k] = rawget(_G, k); rawset(_G, k, nil) end
  end)
  after_each(function()
    for _, k in ipairs(GLOBALS) do rawset(_G, k, saved[k]) end
  end)

  -- a picker's common part: what the player does is `move`
  local function picker()
    local P = { shown = false, r = 0, g = 0, b = 0 }
    function P.Show(self) self.shown = true end
    function P.Hide(self) self.shown = false end
    function P.SetFrameStrata(self, s) self.strata = s end
    function P.GetColorRGB(self) return self.r, self.g, self.b end
    return P
  end

  it("says there is no colour picker where the client has none, or one it can't call", function()
    local W = load({}).wow
    assert.is_false(W.canPickColor())
    assert.is_false(W.pickColor({ r = 1, g = 1, b = 1 }))
    rawset(_G, "ColorPickerFrame", {})
    assert.is_false(W.canPickColor())
    assert.is_false(W.pickColor())
    -- one that fails as it opens: false, no error
    local P = picker()
    P.SetupColorPickerAndShow = function() error("not like this") end
    rawset(_G, "ColorPickerFrame", P)
    assert.is_true(W.canPickColor())
    assert.is_false(W.pickColor({ r = 1, g = 1, b = 1 }))
  end)

  it("opens the newer picker: opacity is the alpha, live changes, cancel", function()
    local W = load({}).wow
    local P = picker()
    function P.GetColorAlpha(self) return self.a end
    function P.SetupColorPickerAndShow(self, info)
      self.info, self.r, self.g, self.b, self.a = info, info.r, info.g, info.b, info.opacity
      info.swatchFunc()                                 -- (the game calls back while it sets itself up)
      self:Show()
    end
    rawset(_G, "ColorPickerFrame", P)
    local got, cancels = {}, 0
    assert.is_true(W.pickColor({ r = 0.2, g = 0.4, b = 0.6, a = 0.5, hasOpacity = true,
      onChange = function(...) got[#got + 1] = { ... } end, onCancel = function() cancels = cancels + 1 end }))
    assert.are.same({ true, "FULLSCREEN_DIALOG", 0.5, true }, { P.shown, P.strata, P.info.opacity, P.info.hasOpacity })
    P.info.swatchFunc()                                 -- (OK on an untouched colour)
    assert.are.same({}, got)
    P.r, P.a = 1, 0.25
    P.info.swatchFunc()
    P.r, P.a = 0.2, 0.5
    P.info.opacityFunc()                                -- (moved back to where it was: that is a change too)
    assert.are.same({ { 1, 0.4, 0.6, 0.25 }, { 0.2, 0.4, 0.6, 0.5 } }, got)
    -- a second opening takes the picker over: the first one's callbacks are silent
    local first, other = P.info, {}
    assert.is_true(W.pickColor({ r = 1, g = 1, b = 1, onChange = function(...) other[#other + 1] = { ... } end }))
    P.g = 0
    first.swatchFunc()
    first.cancelFunc()
    assert.are.same({ 2, 0, 0 }, { #got, cancels, #other })
    P.info.swatchFunc()
    assert.are.same({ { 1, 0, 1, 1 } }, other)          -- (no opacity asked: the alpha it was given, or 1)
    P.info.cancelFunc()                                 -- (no onCancel given: nothing to do)
    -- cancel tells the caller once, and nothing after it does anything
    assert.is_true(W.pickColor({ r = 0, g = 0, b = 0, onChange = function(...) got[#got + 1] = { ... } end,
      onCancel = function() cancels = cancels + 1 end }))
    P.info.cancelFunc()
    P.r = 1
    P.info.swatchFunc()
    P.info.cancelFunc()
    assert.are.same({ 2, 1 }, { #got, cancels })
  end)

  it("opens the older picker through its fields: opacity is 1 - alpha, on a slider of its own", function()
    local W = load({}).wow
    local P = picker()
    local bar = { v = 0 }
    function bar.GetValue(self) return self.v end
    function P.SetColorRGB(self, r, g, b)
      self.r, self.g, self.b = r, g, b
      if self.func then self.func() end
    end
    local stale = 0
    P.func = function() stale = stale + 1 end           -- (left by whoever used it last)
    rawset(_G, "ColorPickerFrame", P)
    rawset(_G, "OpacitySliderFrame", bar)
    local got, cancels = {}, 0
    assert.is_true(W.canPickColor())
    assert.is_true(W.pickColor({ r = 0.2, g = 0.4, b = 0.6, a = 0.75, hasOpacity = true,
      onChange = function(...) got[#got + 1] = { ... } end, onCancel = function() cancels = cancels + 1 end }))
    assert.are.same({ true, true, 0.25, 0, 0 }, { P.shown, P.hasOpacity, P.opacity, stale, #got })
    bar.v = 0.5
    P.opacityFunc()
    P:SetColorRGB(1, 0, 0)
    assert.are.same({ { 0.2, 0.4, 0.6, 0.5 }, { 1, 0, 0, 0.5 } }, got)
    P.cancelFunc()
    assert.are.equal(1, cancels)
  end)

  it("gives the game's HUD frames as rects from the screen's top left, in UIParent units", function()
    local W = load({}).wow
    assert.are.same({}, W.hudRects())                   -- (no UIParent yet)
    local function frame(scale, shown, ...)
      local rect = { ... }
      return { IsVisible = function() return shown end, GetEffectiveScale = function() return scale end,
        GetRect = function() return rect[1], rect[2], rect[3], rect[4] end }
    end
    rawset(_G, "UIParent", { GetWidth = function() return 1000 end, GetHeight = function() return 800 end,
      GetEffectiveScale = function() return 0.5 end })
    assert.are.same({}, W.hudRects())
    rawset(_G, "PlayerFrame", frame(0.25, true, 100, 1000, 200, 100))    -- (half UIParent's scale)
    rawset(_G, "TargetFrame", frame(0.5, false, 10, 10, 100, 100))       -- hidden
    rawset(_G, "FocusFrame", frame(0.5, true))                           -- no rect
    rawset(_G, "PetFrame", frame(0.5, true, 10, 10, 0, 0))               -- no size
    rawset(_G, "MinimapCluster", frame(0.5, true, 0, 0, 1000, 700))      -- most of the screen
    rawset(_G, "ChatFrame1", { IsVisible = function() return true end, GetRect = function() error("forbidden") end })
    rawset(_G, "BuffFrame", frame(0.5, true, 700, 760, 300, 40))
    assert.are.same({ { 50, 250, 100, 50, name = "PlayerFrame" }, { 700, 0, 300, 40, name = "BuffFrame" } }, W.hudRects())
  end)
end)
