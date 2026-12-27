-- Where a new board goes (0.7.4): M.FreeSpot, the search for a free spot on the screen, and the sizes it is asked with
-- (M.BoardSize, M.MiniWidth). Numbers only: which frames are obstacles is UI/Boards.lua's.
local Env = require("env")

local function boot()
  Env.BASICS = true
  local env = Env.new({})
  _G.GetMoney = function() return 100000 end
  _G.UnitXP = function() return 100 end
  _G.UnitXPMax = function() return 1000 end
  _G.UnitLevel = function() return 20 end
  _G.GetXPExhaustion = function() return 0 end
  env:boot()
  Env.BASICS = nil
  local ns = env.ns
  ns.AddSlash = function() end
  ns.AddOptions = function() end
  for _, f in ipairs({ "UI/Widgets.lua", "UI/BoardModel.lua" }) do
    assert(loadfile(Env.ROOT .. "/" .. f))("HardCounters", ns)
  end
  env.M = ns.BoardModel
  return env
end

local W, H = 1000, 600          -- the screen of these tests

--- Is the board at x, y (w by h) at least the gap away from every obstacle?
local function clear(M, x, y, w, h, obstacles)
  local gap = M.SPOT_GAP
  for _, o in ipairs(obstacles) do
    if x + w > o[1] - gap and x < o[1] + o[3] + gap and y + h > o[2] - gap and y < o[2] + o[4] + gap then return false end
  end
  return true
end

describe("a free spot for a new board", function()
  it("is the wished one on an empty screen; without a wish, centred and a third of the way down", function()
    local M = boot().M
    assert.are.same({ 300, 250, true }, { M.FreeSpot(200, 100, W, H, {}, { 300, 250 }) })
    assert.are.same({ 300, 250, true }, { M.FreeSpot(200, 100, W, H, nil, { 300, 250 }) })
    assert.are.same({ 400, 200, true }, { M.FreeSpot(200, 100, W, H, {}) })
    -- something elsewhere on the screen doesn't matter
    assert.are.same({ 300, 250, true }, { M.FreeSpot(200, 100, W, H, { { 0, 0, 200, 100 } }, { 300, 250 }) })
    -- a wish outside the screen is brought inside it first
    assert.are.same({ 792, 8, true }, { M.FreeSpot(200, 100, W, H, {}, { 5000, -40 }) })
  end)

  it("slides sideways off a panel in the way, and leaves the gap", function()
    local M = boot().M
    local panel = { { 350, 50, 180, 500 } }
    assert.are.same({ 544, 200, true }, { M.FreeSpot(200, 100, W, H, panel, { 400, 200 }) })
    assert.is_true(clear(M, 544, 200, 200, 100, panel))
    -- a bar as wide as the screen: no way round it, so straight down (48; up would be 112)
    assert.are.same({ 400, 248, true }, { M.FreeSpot(200, 100, W, H, { { 0, 200, 1000, 40 } }, { 400, 200 }) })
  end)

  it("moves sideways rather than up or down when both are as near", function()
    local M = boot().M
    -- a square on a square: 112 to the left, to the right, up and down are all free
    assert.are.same({ 288, 200, true }, { M.FreeSpot(100, 100, W, H, { { 400, 200, 100, 100 } }, { 400, 200 }) })
  end)

  it("never leaves the screen, and says clean only when it touches nothing", function()
    local M = boot().M
    local sets = {
      { { 0, 0, 300, 600 } }, { { 700, 0, 300, 600 } }, { { 0, 0, 1000, 200 }, { 0, 400, 1000, 200 } },
      { { 100, 100, 250, 150 }, { 400, 250, 260, 120 }, { 650, 30, 200, 400 } }, { { 0, 0, 1000, 600 } },
      { { -50, -50, 400, 400 }, { 900, 500, 400, 400 } },
    }
    for _, obstacles in ipairs(sets) do
      for wishX = -200, 1200, 175 do
        for wishY = -100, 700, 160 do
          local x, y, clean = M.FreeSpot(260, 90, W, H, obstacles, { wishX, wishY })
          assert.is_true(x >= M.SPOT_MARGIN and x + 260 <= W - M.SPOT_MARGIN)
          assert.is_true(y >= M.SPOT_MARGIN and y + 90 <= H - M.SPOT_MARGIN)
          assert.are.equal(clean, clear(M, x, y, 260, 90, obstacles))
        end
      end
    end
  end)

  it("finds the last place that fits, at the very edge of the room", function()
    local M = boot().M
    assert.are.same({ 792, 200, true }, { M.FreeSpot(200, 100, W, H, { { 0, 0, 783, 600 } }, { 400, 200 }) })
  end)

  it("puts a board larger than the screen at the margin", function()
    local M = boot().M
    assert.are.same({ 8, 8, true }, { M.FreeSpot(1200, 700, W, H, {}, { 300, 200 }) })
    assert.are.same({ 8, 200, true }, { M.FreeSpot(1200, 100, W, H, {}, { 300, 200 }) })
    assert.are.same({ 8, 8, false }, { M.FreeSpot(1200, 700, W, H, { { 100, 100, 50, 50 } }, { 300, 200 }) })
  end)

  it("takes the least covered spot when none is free, the nearest of those", function()
    local M = boot().M
    -- everything covered alike: where it was wished
    assert.are.same({ 400, 200, false }, { M.FreeSpot(200, 100, W, H, { { 0, 0, 1000, 600 } }, { 400, 200 }) })
    -- the left third covered and a board too wide for the rest: as far right as it goes
    assert.are.same({ 192, 200, false }, { M.FreeSpot(800, 100, W, H, { { 0, 0, 300, 600 } }, { 50, 200 }) })
  end)

  it("answers bad input with the wished corner inside the screen, never an error", function()
    local env = boot()
    local M = env.M
    local secret = env:secretValue()
    assert.are.same({ 8, 8, false }, { M.FreeSpot() })
    for _, bad in ipairs({ 0, -20, "wide", 0 / 0, math.huge, secret }) do
      assert.are.same({ 300, 200, false }, { M.FreeSpot(bad, 100, W, H, nil, { 300, 200 }) })
      assert.are.same({ 300, 200, false }, { M.FreeSpot(200, bad, W, H, nil, { 300, 200 }) })
      assert.are.same({ 8, 200, false }, { M.FreeSpot(200, 100, bad, H, nil, { 300, 200 }) })
      assert.are.same({ 300, 8, false }, { M.FreeSpot(200, 100, W, bad, nil, { 300, 200 }) })
    end
    -- a wish that is none: the default; an obstacle that is no rect: left out
    assert.are.same({ 400, 200, true }, { M.FreeSpot(200, 100, W, H, nil, { "left", secret }) })
    assert.are.same({ 400, 200, true }, { M.FreeSpot(200, 100, W, H, nil, "left") })
    local junk = { { secret, 0, 1000, 600 }, { 0, 0, 1000 }, { 400, 200, -5, 10 }, { 400, 200, 0, 0 }, {}, "bar" }
    assert.are.same({ 400, 200, true }, { M.FreeSpot(200, 100, W, H, junk) })
    assert.are.same({ 400, 200, true }, { M.FreeSpot(200, 100, W, H, "bar") })
  end)
end)

describe("a board's size before it is drawn", function()
  it("follows its view, its width and its scale", function()
    local M = boot().M
    local b = M.Create("run")
    local full = select(2, M.Layout(b))
    assert.are.same({ 260, full }, { M.BoardSize(b) })
    b.width, b.scale = 320, 0.5
    assert.are.same({ 160, full / 2 }, { M.BoardSize(b) })
    b.scale = 1
    M.SetView(b, "synopsis")
    assert.are.same({ 320, M.HEIGHT.strip }, { M.BoardSize(b) })
    M.SetView(b, "minified")                                       -- "Farming": 7 letters of 7, 8 each side
    assert.are.same({ 65, M.HEIGHT.strip }, { M.BoardSize(b) })
    b.name = "\195\137t\195\169 \195\160 \195\137lan"             -- letters are counted, not bytes: 10
    assert.are.same({ 86, M.HEIGHT.strip }, { M.BoardSize(b) })
    b.scale = 2
    assert.are.same({ 172, M.HEIGHT.strip * 2 }, { M.BoardSize(b) })
    -- an empty board shows a line of text
    local empty = M.Create(nil, { name = "Empty" })
    assert.are.same({ 260, select(2, M.Layout(empty)) + M.EMPTY_H }, { M.BoardSize(empty) })
  end)

  it("keeps a minified board between 60 and the widest board", function()
    local M = boot().M
    assert.are.equal(60, M.MiniWidth(10))
    assert.are.equal(116, M.MiniWidth(100))
    assert.are.equal(117, M.MiniWidth(100.2))                      -- whole pixels, never cutting the name
    assert.are.equal(M.MAX_WIDTH, M.MiniWidth(5000))
    assert.are.equal(60, M.MiniWidth(nil))
  end)
end)
