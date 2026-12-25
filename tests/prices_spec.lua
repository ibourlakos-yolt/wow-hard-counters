-- Auction prices (0.7.3, HC-116; Core/Prices.lua): the sources and which ones answer, the blend of their prices, the
-- player's choice, what is taken as a price, a source that breaks, the callback, and the five built-in adapters against
-- fakes of their addons (shaped by the survey of 2026-12-25: only Auctionator's calls were read from the addon itself).
local Env = require("env")
local UI = require("ui_boot")

local GLOBALS = { "Auctionator", "TSM_API", "OEMarketInfo", "Auctioneer", "AucAdvanced", "AuxForeverAPI" }
local function clear() for _, n in ipairs(GLOBALS) do rawset(_G, n, nil) end end

--- A source of the test's own: on (available), answer (its price), err (it throws this), calls, and what it was asked.
local function fake(HC, key, order, extra)
  local s = { on = true, answer = 100, calls = 0 }
  HC:RegisterPriceSource(key, { title = key:upper(), order = order, available = function() return s.on end,
    price = function(id, link)
      s.calls = s.calls + 1
      s.id, s.link = id, link
      if s.err then error(s.err) end
      return s.answer
    end, age = extra and extra.age, onUpdate = extra and extra.onUpdate })
  return s
end

--- How often HC_PRICES_CHANGED was heard.
local function listen(HC)
  local heard = { n = 0 }
  HC.RegisterCallback(heard, "HC_PRICES_CHANGED", function() heard.n = heard.n + 1 end)
  return heard
end

--- Copper, key and age (how many prices are in it: `full`, below).
local function price(HC, id, link)
  local copper, key, days = HC:AuctionPrice(id, link)
  return { copper, key, days }
end

--- All HC:AuctionPrice answers, by name.
local function full(HC, id)
  local copper, key, days, n = HC:AuctionPrice(id)
  return { copper = copper, key = key, days = days, n = n }
end

--- A test source whose price has an age: s.days, changed at will.
local function aged(HC, key, order, copper, days)
  local s
  s = fake(HC, key, order, { age = function() return s.days end })
  s.answer, s.days = copper, days
  return s
end

--- The blend as the spec words it (12.1): the prices { copper, days }, averaged by 2 ^ (-days / 3), in whole copper.
local function blended(list)
  local sum, weights = 0, 0
  for _, p in ipairs(list) do
    local w = 2 ^ (-p[2] / 3)
    sum, weights = sum + w * p[1], weights + w
  end
  return math.floor(sum / weights + 0.5)
end

describe("auction prices: the service", function()
  before_each(clear)
  after_each(clear)

  it("lists five built-in sources in the automatic order, and has no price without an auction addon", function()
    local env = Env.new():boot()
    local HC = env.HC
    assert.is_true(HC:Supports("prices"))
    assert.is_true(HC:Supports("priceBlend"))
    local keys, titles = {}, {}
    local last = 0
    for i, s in ipairs(HC:PriceSources()) do
      keys[i], titles[i] = s.key, s.title
      assert.is_true(s.order > last)
      last = s.order
      assert.are.same({ false, false, false }, { s.available, s.active, s.chosen })
    end
    assert.are.same({ "auctionator", "tsm", "oribos", "auctioneer", "aux" }, keys)
    assert.are.same({ "Auctionator", "TradeSkillMaster", "OribosExchange", "Auctioneer", "auxForever" }, titles)
    assert.is_nil((HC:PriceSource()))
    assert.is_nil((HC:AuctionPrice(2589)))
    assert.is_nil(HC:AuctionPrices(2589))
    HC:PriceSources()[1].key = "mine"                         -- a copy
    assert.are.equal("auctionator", HC:PriceSources()[1].key)
    assert.is_nil(env.ns.health.session.priceErrors)
    assert.are.same({}, env.errors)
  end)

  it("refuses a bad registration, at the caller's line", function()
    local HC = Env.new():boot().HC
    local function def(over)
      local d = { title = "T", order = 1, available = function() return true end, price = function() end }
      for k, v in pairs(over or {}) do d[k] = v end
      return d
    end
    local function refused(key, d)
      local ok, err = pcall(function() HC:RegisterPriceSource(key, d) end)
      assert.is_false(ok)
      assert.truthy(err:find("HardCounters: RegisterPriceSource", 1, true), err)
      assert.truthy(err:find("prices_spec", 1, true), err)
    end
    refused(nil, def())
    refused("", def())
    refused("two words", def())
    refused("auto", def())
    refused("none", def())
    refused("blend", def())                                    -- what several together are called
    refused("auctionator", def())                              -- taken
    refused("t:x", nil)
    refused("t:x", def({ title = 5 }))
    refused("t:x", def({ title = "" }))
    refused("t:x", def({ order = "first" }))
    refused("t:x", def({ order = 0 / 0 }))
    refused("t:x", def({ available = true }))
    refused("t:x", def({ price = 12 }))
    refused("t:x", def({ age = 3 }))
    refused("t:x", def({ onUpdate = "x" }))
    assert.are.equal("t:x", HC:RegisterPriceSource("t:x", def()))
    refused("t:x", def())
    assert.has_error(function() HC:SetPriceSource("t:unknown") end)
    assert.has_error(function() HC:SetPriceSource(nil) end)
    assert.has_error(function() HC:SetPriceSource("blend") end)
  end)

  it("asks every available source by itself, in order, and one alone gives its copper, key and age", function()
    local env = Env.new():boot()
    local HC = env.HC
    local b = fake(HC, "t:b", 200, { age = function() return 2.5 end })
    assert.are.same({ "t:b", "T:B" }, { HC:PriceSource() })
    b.answer = 1234.9                                          -- whole copper
    assert.are.same({ copper = 1234, key = "t:b", days = 2.5, n = 1 }, full(HC, 2589))
    local a = fake(HC, "t:a", 150)
    local a2 = fake(HC, "t:a2", 150)                            -- the same order: after the one registered first
    assert.are.same({ "blend", "T:A + T:A2 + T:B" }, { HC:PriceSource() })
    for _, s in ipairs(HC:PriceSources()) do
      assert.are.equal(s.key:sub(1, 2) == "t:", s.active, s.key)  -- (the built-in ones aren't here)
      assert.are.equal(s.available, s.active, s.key)
      assert.is_false(s.chosen)
    end
    -- what each is asked: the link only when it is one
    HC:AuctionPrice(2589, "|Hitem:2589|h")
    for _, s in ipairs({ a, a2, b }) do assert.are.same({ 2589, "|Hitem:2589|h" }, { s.id, s.link }) end
    HC:AuctionPrice(2589, "")
    assert.is_nil(a.link)
    HC:AuctionPrice(2589, env:secretValue())
    assert.is_nil(a.link)
    HC:AuctionPrices(2589, "|Hitem:2589|h")
    assert.are.equal("|Hitem:2589|h", a.link)
    local n = a.calls
    for _, call in ipairs({ HC.AuctionPrice, HC.AuctionPrices }) do
      assert.is_nil((call(HC, "2589")))
      assert.is_nil((call(HC, nil)))
      assert.is_nil((call(HC, 0)))
      assert.is_nil((call(HC, env:secretValue())))
    end
    assert.are.equal(n, a.calls)
    -- one went away: the others, looked for when an addon loads or the world comes up
    a.on = false
    assert.are.same({ "blend", "T:A + T:A2 + T:B" }, { HC:PriceSource() })   -- (kept until then)
    env:fire("ADDON_LOADED", "SomeAddon")
    assert.are.same({ "blend", "T:A2 + T:B" }, { HC:PriceSource() })
    a2.on = false
    env:fire("ADDON_LOADED", "SomeAddon")
    assert.are.same({ "t:b", "T:B" }, { HC:PriceSource() })
    a.on = true
    env:fire("PLAYER_ENTERING_WORLD", false, false)
    assert.are.same({ "blend", "T:A + T:B" }, { HC:PriceSource() })
    assert.are.same({}, env.errors)
  end)

  it("blends several prices, the freshest counting most: a weight of 2 ^ (-days / 3), in whole copper", function()
    local HC = Env.new():boot().HC
    local a, b = aged(HC, "t:a", 5, 100, 0), aged(HC, "t:b", 6, 40, 3)
    assert.are.equal(80, blended({ { 100, 0 }, { 40, 3 } }))   -- weights 1 and a half
    assert.are.same({ copper = 80, key = "blend", days = 0, n = 2 }, full(HC, 2589))
    a.answer = 101                                             -- 80.67: to the nearest
    assert.are.same({ copper = 81, key = "blend", days = 0, n = 2 }, full(HC, 2589))
    a.answer, a.days, b.answer, b.days = 52345, 7.25, 40001, 1.5
    assert.are.same({ copper = blended({ { 52345, 7.25 }, { 40001, 1.5 } }), key = "blend", days = 1.5, n = 2 }, full(HC, 2589))
    -- a source that doesn't say how old its price is: two days
    a.answer, a.days, b.answer, b.days = 1000, 0, 400, nil
    local want = blended({ { 1000, 0 }, { 400, 2 } })
    assert.are.same({ copper = want, key = "blend", days = 0, n = 2 }, full(HC, 2589))
    b.days = 2
    assert.are.equal(want, (HC:AuctionPrice(2589)))
    a.days, b.days = nil, nil                                  -- neither says: equal parts, and no age
    assert.are.same({ copper = 700, key = "blend", n = 2 }, full(HC, 2589))
    -- below 0 (a clock set back) is today
    a.answer, a.days, b.answer, b.days = 100, -4, 40, 3
    assert.are.same({ copper = 80, key = "blend", days = 0, n = 2 }, full(HC, 2589))
    -- so old that the weights would be nothing: still a price
    a.days, b.days = 1e6, 2e6
    assert.are.same({ copper = 70, key = "blend", days = 1e6, n = 2 }, full(HC, 2589))
    -- one without a price is left out: the other's, as it is
    a.answer, b.days = nil, 3
    assert.are.same({ copper = 40, key = "t:b", days = 3, n = 1 }, full(HC, 2589))
    b.answer = 0
    assert.is_nil((HC:AuctionPrice(2589)))
    -- three
    aged(HC, "t:c", 7, 900, nil)
    a.answer, a.days, b.answer, b.days = 500, 5, 700, 1
    assert.are.same({ copper = blended({ { 500, 5 }, { 700, 1 }, { 900, 2 } }), key = "blend", days = 1, n = 3 }, full(HC, 2589))
  end)

  it("lists the prices behind a blend, the largest share first, the shares adding up to 1", function()
    local env = Env.new():boot()
    local HC = env.HC
    local a, b = aged(HC, "t:a", 5, 100, 3), aged(HC, "t:b", 6, 40, 0)
    local c, d = aged(HC, "t:c", 7, 70, 3), aged(HC, "t:d", 8, 60, nil)
    d.answer = nil                                             -- no price: no row
    assert.are.same({ { key = "t:b", title = "T:B", copper = 40, ageDays = 0, share = 0.5 },
      { key = "t:a", title = "T:A", copper = 100, ageDays = 3, share = 0.25 },      -- (the same share: by order)
      { key = "t:c", title = "T:C", copper = 70, ageDays = 3, share = 0.25 } }, HC:AuctionPrices(2589))
    a.days, b.days, c.days, d.answer = 1.3, 6.1, 0.4, 60
    local rows = HC:AuctionPrices(2589)
    local keys, sum, copper = {}, 0, 0
    for i, r in ipairs(rows) do
      keys[i], sum, copper = r.key, sum + r.share, copper + r.share * r.copper
    end
    assert.are.same({ "t:c", "t:a", "t:d", "t:b" }, keys)      -- (t:d doesn't say: as two days old)
    assert.is_nil(rows[3].ageDays)
    assert.is_true(math.abs(sum - 1) < 1e-9)
    assert.are.equal((HC:AuctionPrice(2589)), math.floor(copper + 0.5))
    rows[1].copper = 1                                         -- a new list each call
    assert.are.equal(70, HC:AuctionPrices(2589)[1].copper)
    -- the player's one source alone; none; no price anywhere
    HC:SetPriceSource("t:a")
    assert.are.same({ { key = "t:a", title = "T:A", copper = 100, ageDays = 1.3, share = 1 } }, HC:AuctionPrices(2589))
    HC:SetPriceSource("none")
    assert.is_nil(HC:AuctionPrices(2589))
    HC:SetPriceSource("auto")
    for _, s in ipairs({ a, b, c, d }) do s.answer = nil end
    assert.is_nil(HC:AuctionPrices(2589))
    -- a throw here is a throw like any other: three in a row and it is not asked again
    a.err, b.answer = "boom", 40
    for _ = 1, 3 do assert.are.equal("t:b", HC:AuctionPrices(2589)[1].key) end
    assert.are.equal(1, env.ns.health.session.priceBenched)
    assert.are.same({ "blend", "T:B + T:C + T:D" }, { HC:PriceSource() })
  end)

  it("follows the player's choice for the account: one alone, no falling through, none at all, and all again", function()
    local env = Env.new():boot()
    local HC, ns = env.HC, env.ns
    local a = fake(HC, "t:a", 5)
    local b = fake(HC, "t:b", 6)
    assert.are.equal("auto", ns.PriceChoice())
    assert.are.same({ "blend", "T:A + T:B" }, { HC:PriceSource() })
    assert.is_true(HC:SetPriceSource("t:b"))
    assert.are.equal("t:b", env.global.priceSource)
    assert.are.same({ "t:b", "T:B" }, { HC:PriceSource() })
    a.answer = 900
    assert.are.same({ copper = 100, key = "t:b", n = 1 }, full(HC, 2589))
    assert.are.equal(0, a.calls)
    local rows = {}
    for _, s in ipairs(HC:PriceSources()) do rows[s.key] = s end
    assert.are.same({ true, false, false }, { rows["t:a"].available, rows["t:a"].active, rows["t:a"].chosen })
    assert.are.same({ true, true, true }, { rows["t:b"].available, rows["t:b"].active, rows["t:b"].chosen })
    b.on = false
    env:fire("ADDON_LOADED", "SomeAddon")
    assert.is_nil((HC:PriceSource()))                          -- the player chose it: t:a is not asked instead
    assert.is_nil((HC:AuctionPrice(2589)))
    assert.is_true(HC:SetPriceSource("none"))
    assert.is_nil((HC:PriceSource()))
    assert.is_nil((HC:AuctionPrice(2589)))
    assert.is_true(HC:SetPriceSource("auto"))
    assert.is_nil(env.global.priceSource)                      -- nil is Automatic
    assert.are.equal("t:a", (HC:PriceSource()))
    -- kept across a /reload, also when the chosen source's pack is gone
    b.on = true
    HC:SetPriceSource("t:b")
    rawset(_G, "TSM_API", { GetCustomPriceValue = function() return 7 end })
    local again = env:reload()
    assert.are.equal("t:b", again.ns.PriceChoice())
    assert.is_nil((again.HC:PriceSource()))
    again.HC:SetPriceSource("auto")
    assert.are.equal("tsm", (again.HC:PriceSource()))
  end)

  it("takes only a plain number of copper in range as a price", function()
    local env = Env.new():boot()
    local HC = env.HC
    local a = fake(HC, "t:a", 5)
    for _, v in ipairs({ 0, -5, 0.5, 1e11, math.huge, -math.huge, 0 / 0, "500", true, {}, env:secretValue() }) do
      a.answer = v
      assert.is_nil((HC:AuctionPrice(2589)), tostring(v))
    end
    a.answer = nil
    assert.is_nil((HC:AuctionPrice(2589)))
    a.answer = 1
    assert.are.equal(1, (HC:AuctionPrice(2589)))
    a.answer = 1e11 - 1
    assert.are.equal(1e11 - 1, (HC:AuctionPrice(2589)))
    assert.is_nil(env.ns.health.session.priceErrors)            -- no price is no error
    assert.are.equal("t:a", (HC:PriceSource()))
  end)

  it("a source that throws loses its own answer only, and is benched after three in a row: the others go on", function()
    local env = Env.new():boot()
    local HC, ns = env.HC, env.ns
    local a, b, c = fake(HC, "t:a", 5), fake(HC, "t:b", 6), fake(HC, "t:c", 7)
    b.answer, c.answer = 40, 60
    local heard = listen(HC)
    a.err = "boom"
    for _ = 1, 2 do assert.are.same({ copper = 50, key = "blend", n = 2 }, full(HC, 2589)) end
    a.err = nil
    assert.are.equal(3, full(HC, 2589).n)                      -- an answer in between: the count starts over
    a.err = "boom"
    HC:AuctionPrice(2589)
    HC:AuctionPrice(2589)
    assert.are.same({ "blend", "T:A + T:B + T:C" }, { HC:PriceSource() })
    assert.is_nil(ns.health.session.priceBenched)
    assert.are.equal(0, heard.n)
    -- benched in the middle of the round: the two after it still answer
    assert.are.same({ copper = 50, key = "blend", n = 2 }, full(HC, 2589))
    assert.are.same({ "blend", "T:B + T:C" }, { HC:PriceSource() })
    assert.are.equal(1, heard.n)
    local calls = a.calls
    assert.are.same({ copper = 50, key = "blend", n = 2 }, full(HC, 2589))
    assert.are.equal(calls, a.calls)
    c.on = false
    env:fire("ADDON_LOADED", "SomeAddon")
    assert.are.same({ 40, "t:b" }, price(HC, 2589))
    assert.are.equal(2, heard.n)
    assert.are.same({ 5, 1 }, { ns.health.session.priceErrors, ns.health.session.priceBenched })
    local said = 0
    for _, w in ipairs(ns.RecentWarnings()) do if w.msg:find("T:A failed 3 times in a row", 1, true) then said = said + 1 end end
    assert.are.equal(1, said)
    -- for the session: a later look, or the player's choice, does not bring it back
    a.err = nil
    env:fire("ADDON_LOADED", "SomeAddon")
    assert.are.equal("t:b", (HC:PriceSource()))
    HC:SetPriceSource("t:a")
    assert.is_nil((HC:PriceSource()))
    assert.are.same({}, env.errors)                            -- nothing reaches the player's error handler
  end)

  it("gives the price without its age when the age is no age or the call for it throws", function()
    local env = Env.new():boot()
    local HC, ns = env.HC, env.ns
    local days
    fake(HC, "t:a", 5, { age = function() if days == "throw" then error("no") end return days end })
    for _, v in ipairs({ "3", math.huge, -math.huge, 0 / 0, env:secretValue() }) do
      days = v
      assert.are.same({ 100, "t:a" }, price(HC, 2589))
    end
    for _, v in ipairs({ 0, -1 }) do                           -- (below 0, a clock set back: today)
      days = v
      assert.are.same({ 100, "t:a", 0 }, price(HC, 2589))
    end
    days = "throw"
    for _ = 1, 5 do assert.are.same({ 100, "t:a" }, price(HC, 2589)) end
    assert.are.equal(5, ns.health.session.priceErrors)
    assert.is_nil(ns.health.session.priceBenched)               -- the prices are good: it stays
  end)

  it("reads a source that can't say whether it is there as not there yet, and asks again", function()
    local env = Env.new():boot()
    local HC, ns = env.HC, env.ns
    local up = false
    HC:RegisterPriceSource("t:a", { title = "A", order = 5, price = function() return 9 end,
      available = function() if not up then error("half loaded") end return true end })
    for _ = 1, 5 do env:fire("ADDON_LOADED", "SomeAddon") end
    assert.is_nil((HC:PriceSource()))
    assert.are.equal(1, ns.health.session.priceErrors)          -- counted once, and no step toward the bench
    up = true
    env:fire("ADDON_LOADED", "SomeAddon")
    assert.are.equal("t:a", (HC:PriceSource()))
  end)

  it("says when the source or its data changed (HC_PRICES_CHANGED), data at most once a second, and redraws boards", function()
    local env = Env.new():boot()
    local HC, ns = env.HC, env.ns
    local heard, notify, subs = listen(HC), nil, 0
    fake(HC, "t:a", 5, { onUpdate = function(fn) notify, subs = fn, subs + 1 end })
    assert.are.equal(1, heard.n)                               -- a source where there was none
    assert.are.equal("function", type(notify))
    ns.dirty = false
    notify()
    assert.are.equal(2, heard.n)
    assert.is_true(ns.dirty)
    notify(); notify()                                         -- a burst: once more, when the second is over
    assert.are.equal(2, heard.n)
    env:advance(0.5)
    assert.are.equal(2, heard.n)
    env:advance(0.75)
    assert.are.equal(3, heard.n)
    env:advance(10)
    assert.are.equal(3, heard.n)
    ns.dirty = false
    HC:SetPriceSource("none")
    assert.are.equal(4, heard.n)
    assert.is_true(ns.dirty)
    notify()                                                   -- not the source in use: nothing to say
    env:advance(2)
    assert.are.equal(4, heard.n)
    HC:SetPriceSource("auto")
    assert.are.equal(5, heard.n)
    HC:SetPriceSource("t:a")                                   -- the same source, now by name
    env:fire("ADDON_LOADED", "SomeAddon")
    assert.are.equal(5, heard.n)
    assert.are.equal(1, subs)                                  -- asked to tell once a session
  end)

  it("listens to every source it asks, and says once that the set changed, however many came or went", function()
    local env = Env.new():boot()
    local HC = env.HC
    local heard, notify, subs = listen(HC), {}, { a = 0, b = 0 }
    local a = fake(HC, "t:a", 5, { onUpdate = function(fn) notify.a = fn; subs.a = subs.a + 1 end })
    local b = fake(HC, "t:b", 6, { onUpdate = function(fn) notify.b = fn; subs.b = subs.b + 1 end })
    assert.are.equal(2, heard.n)                               -- the first, then the second beside it
    assert.are.same({ a = 1, b = 1 }, subs)
    notify.a()
    assert.are.equal(3, heard.n)
    env:advance(2)
    notify.b()
    assert.are.equal(4, heard.n)
    env:advance(2)
    env:fire("ADDON_LOADED", "SomeAddon")                       -- the same two
    HC:PriceSources()
    assert.are.equal(4, heard.n)
    a.on, b.on = false, false
    env:fire("ADDON_LOADED", "SomeAddon")
    assert.is_nil((HC:PriceSource()))
    assert.are.equal(5, heard.n)
    a.on, b.on = true, true
    env:fire("ADDON_LOADED", "SomeAddon")
    assert.are.equal("blend", (HC:PriceSource()))
    assert.are.equal(6, heard.n)
    HC:SetPriceSource("t:b")
    assert.are.equal(7, heard.n)
    notify.a()                                                 -- not asked now: nothing to say
    env:advance(2)
    assert.are.equal(7, heard.n)
    notify.b()
    assert.are.equal(8, heard.n)
    HC:SetPriceSource("auto")
    assert.are.equal(9, heard.n)
    assert.are.same({ a = 1, b = 1 }, subs)                    -- once a session each
  end)

  it("waits for the settings before it picks a source, and for the world before it asks for updates", function()
    local env = Env.new({ global = { priceSource = "none" } })
    env:load()
    local HC = env.HC
    local subs = 0
    fake(HC, "t:a", 5, { onUpdate = function() subs = subs + 1 end })
    assert.is_nil((HC:PriceSource()))                          -- the player may have chosen none: they had
    assert.is_false(HC:SetPriceSource("auto"))                 -- nowhere to keep it yet
    env:fire("ADDON_LOADED", "HardCounters")
    assert.is_nil((HC:PriceSource()))
    HC:SetPriceSource("auto")
    assert.are.equal("t:a", (HC:PriceSource()))
    assert.are.equal(0, subs)
    env:fire("PLAYER_ENTERING_WORLD", true, false)
    assert.are.equal(1, subs)
    env:fire("PLAYER_ENTERING_WORLD", false, false)
    assert.are.equal(1, subs)
  end)
end)

describe("auction prices: the built-in sources", function()
  before_each(clear)
  after_each(clear)

  it("asks Auctionator by link or by id with a caller id, once its calls are there, and hears its updates", function()
    local env = Env.new():boot()
    local HC = env.HC
    local heard = listen(HC)
    local calls, registered, notify = {}, 0, nil
    local function check(caller, item, kind)
      if type(caller) ~= "string" then error("caller id must be a string") end
      if type(item) ~= kind then error("bad item") end
      calls[#calls + 1] = caller .. " " .. kind
    end
    rawset(_G, "Auctionator", { API = {} })                    -- its table is there before its calls are
    env:fire("ADDON_LOADED", "Auctionator")
    assert.is_nil((HC:PriceSource()))
    _G.Auctionator.API.v1 = {
      GetAuctionPriceByItemID = function(c, id) check(c, id, "number"); return id == 2589 and 500 or nil end,
      GetAuctionPriceByItemLink = function(c, link) check(c, link, "string"); return link == "suffix" and 650 or nil end,
      GetAuctionAgeByItemID = function(c, id) check(c, id, "number"); return 4 end,
      GetAuctionAgeByItemLink = function(c, link) check(c, link, "string"); return 2 end,
      RegisterForDBUpdate = function(c, fn)
        if type(c) ~= "string" then error("caller id must be a string") end
        registered, notify = registered + 1, fn
      end,
    }
    env:fire("PLAYER_ENTERING_WORLD", false, false)
    assert.are.same({ "auctionator", "Auctionator" }, { HC:PriceSource() })
    assert.are.same({ 500, "auctionator", 4 }, price(HC, 2589))
    assert.are.same({ 650, "auctionator", 2 }, price(HC, 2589, "suffix"))
    assert.are.same({ "HardCounters number", "HardCounters number", "HardCounters string", "HardCounters string" }, calls)
    assert.is_nil((HC:AuctionPrice(6948)))
    assert.are.equal(1, registered)
    local n = heard.n
    notify()
    assert.are.equal(n + 1, heard.n)
    assert.is_nil(env.ns.health.session.priceErrors)
  end)

  it("asks TradeSkillMaster for the market value, else the cheapest buyout, by its own item string", function()
    local asked = {}
    local values = { dbmarket = { ["i:2589"] = 120, ["i:2589::i7"] = 340 }, dbminbuyout = { ["i:2770"] = 55 } }
    rawset(_G, "TSM_API", {
      ToItemString = function(link)
        if link == "bad" then error("not a link") end
        return link == "suffix" and "i:2589::i7" or nil
      end,
      GetCustomPriceValue = function(source, item)
        asked[#asked + 1] = source .. " " .. item
        local v = values[source] and values[source][item]
        if v then return v end
        return nil, "no value"
      end,
    })
    local env = Env.new():boot()                               -- (it loaded before Hard Counters)
    local HC = env.HC
    assert.are.same({ "tsm", "TradeSkillMaster" }, { HC:PriceSource() })
    assert.are.same({ 120, "tsm" }, price(HC, 2589))
    assert.are.same({ 340, "tsm" }, price(HC, 2589, "suffix"))
    assert.are.same({ 120, "tsm" }, price(HC, 2589, "unknown"))  -- it has no string for the link: the id
    assert.are.same({ 120, "tsm" }, price(HC, 2589, "bad"))      -- or throws at it
    asked = {}
    assert.are.same({ 55, "tsm" }, price(HC, 2770))
    assert.are.same({ "dbmarket i:2770", "dbminbuyout i:2770" }, asked)
    assert.is_nil((HC:AuctionPrice(6948)))
    assert.is_nil(env.ns.health.session.priceErrors)
  end)

  it("hands OribosExchange one table, emptied each time, once its data is loaded", function()
    local env = Env.new():boot()
    local HC = env.HC
    local loaded, dirty, tables, last = false, false, 0, nil
    rawset(_G, "OEMarketInfo", function(item, t)
      if item == 0 then return loaded end
      if t ~= last then tables, last = tables + 1, t end
      if next(t) ~= nil then dirty = true end
      if item == 2589 then t.market, t.region, t.days = 80, 90, 3
      elseif item == "suffix" then t.region, t.days = 95, 252 end
      return t
    end)
    env:fire("ADDON_LOADED", "OribosExchange")
    assert.is_nil((HC:PriceSource()))
    loaded = true
    env:fire("PLAYER_ENTERING_WORLD", false, false)
    assert.are.same({ "oribos", "OribosExchange" }, { HC:PriceSource() })
    assert.are.same({ 80, "oribos", 3 }, price(HC, 2589))
    assert.are.same({ 95, "oribos" }, price(HC, 2589, "suffix"))  -- the region's price; 252 days is no age
    assert.is_nil((HC:AuctionPrice(6948)))                      -- nothing left over from the item before
    assert.are.equal(1, tables)
    assert.is_false(dirty)
  end)

  it("asks Auctioneer's rewrite first, with a key that is a string, else the older suite", function()
    local env = Env.new():boot()
    local HC = env.HC
    local A, keys, old = {}, {}, {}
    function A.ItemKeyFromLink(me, link)
      if me ~= A then error("called without its table") end
      if link == "bad" then error("not a link") end
      return "2589:7"
    end
    function A.Statistics(me, key)
      if me ~= A then error("called without its table") end
      if type(key) ~= "string" then error("attempt to index a number") end
      keys[#keys + 1] = key
      if key == "6948" then return {} end
      local stat = { v = key == "2589:7" and 700 or 400, Best = function(st) return st.v end }
      if key == "2770" then return { stat } end                 -- no Stats:OverTime: the first there is
      return { { Best = function() return 1 end }, ["Stats:OverTime"] = stat }
    end
    rawset(_G, "Auctioneer", A)
    rawset(_G, "AucAdvanced", { API = { GetMarketValue = function(item) old[#old + 1] = item; return 9 end } })
    env:fire("ADDON_LOADED", "Auctioneer")
    assert.are.same({ "auctioneer", "Auctioneer" }, { HC:PriceSource() })
    assert.are.same({ 400, "auctioneer" }, price(HC, 2589))
    assert.are.same({ 700, "auctioneer" }, price(HC, 2589, "suffix"))
    assert.are.same({ 400, "auctioneer" }, price(HC, 2589, "bad"))
    assert.are.same({ 400, "auctioneer" }, price(HC, 2770))
    assert.is_nil((HC:AuctionPrice(6948)))
    assert.are.same({ "2589", "2589:7", "2589", "2770", "6948" }, keys)
    assert.are.same({}, old)
    -- the older suite alone
    rawset(_G, "Auctioneer", nil)
    env:fire("ADDON_LOADED", "SomeAddon")
    assert.are.equal("auctioneer", (HC:PriceSource()))
    assert.are.same({ 9, "auctioneer" }, price(HC, 2589))
    assert.are.same({ 9, "auctioneer" }, price(HC, 2589, "suffix"))
    assert.are.same({ 2589, "suffix" }, old)
    assert.is_nil(env.ns.health.session.priceErrors)
  end)

  it("asks auxForever for the usual price, else the latest, each with its age, once it is ready", function()
    local env = Env.new():boot()
    local HC = env.HC
    local ready = false
    rawset(_G, "AuxForeverAPI", {
      IsReady = function() return ready end,
      GetUsualPrice = function(item)
        if item == 2589 then return 210, 6 elseif item == "suffix" then return 230, 1 end
        return nil
      end,
      GetLatestPrice = function(item)
        if item == 2770 then return 33, 12 end
        return nil
      end,
    })
    env:fire("ADDON_LOADED", "auxForever")
    assert.is_nil((HC:PriceSource()))
    ready = true
    assert.is_true(HC:PriceSources()[5].active)                -- (Options asks: it is taken up then too)
    assert.are.same({ "aux", "auxForever" }, { HC:PriceSource() })
    assert.are.same({ 210, "aux", 6 }, price(HC, 2589))
    assert.are.same({ 230, "aux", 1 }, price(HC, 2589, "suffix"))
    assert.are.same({ 33, "aux", 12 }, price(HC, 2770))
    assert.is_nil((HC:AuctionPrice(6948)))
  end)

  it("goes on with one addon's price when another one's calls break", function()
    rawset(_G, "Auctionator", { API = { v1 = { GetAuctionPriceByItemID = function() error("changed") end } } })
    rawset(_G, "TSM_API", { GetCustomPriceValue = function() return 77 end })
    local env = Env.new():boot()
    local HC = env.HC
    assert.are.same({ "blend", "Auctionator + TradeSkillMaster" }, { HC:PriceSource() })
    for _ = 1, 3 do assert.are.same({ 77, "tsm" }, price(HC, 2589)) end
    assert.are.same({ "tsm", "TradeSkillMaster" }, { HC:PriceSource() })
    assert.are.same({ 77, "tsm" }, price(HC, 2589))
    assert.are.same({}, env.errors)
  end)

  -- OribosExchange's and auxForever's adapters keep the age of the price they gave last, until they are asked for it
  it("gives each addon's price its own age when several are asked in one round", function()
    rawset(_G, "Auctionator", { API = { v1 = { GetAuctionPriceByItemID = function() return 100 end,
      GetAuctionAgeByItemID = function() return 0 end } } })
    rawset(_G, "OEMarketInfo", function(item, t)
      if item == 0 then return true end
      t.market, t.days = item == 2589 and 80 or nil, 3
      return t
    end)
    rawset(_G, "AuxForeverAPI", { IsReady = function() return true end,
      GetUsualPrice = function(item) if item == 2589 then return 200, 6 end return 60, 9 end })
    local HC = Env.new():boot().HC
    assert.are.same({ "blend", "Auctionator + OribosExchange + auxForever" }, { HC:PriceSource() })
    assert.are.same({ copper = blended({ { 100, 0 }, { 80, 3 }, { 200, 6 } }), key = "blend", days = 0, n = 3 }, full(HC, 2589))
    local got = {}
    for i, r in ipairs(HC:AuctionPrices(2589)) do got[i] = { r.key, r.copper, r.ageDays } end
    assert.are.same({ { "auctionator", 100, 0 }, { "oribos", 80, 3 }, { "aux", 200, 6 } }, got)
    got = {}
    for i, r in ipairs(HC:AuctionPrices(2770)) do got[i] = { r.key, r.copper, r.ageDays } end
    assert.are.same({ { "auctionator", 100, 0 }, { "aux", 60, 9 } }, got)
  end)
end)

describe("auction prices: the option", function()
  before_each(clear)
  after_each(clear)

  it("Auction prices from: all you run says which it blends, a source that isn't loaded says so, None", function()
    UI.with(function(ctx)
      local ns, HC, env = ctx.hc, ctx.HC, ctx.env
      local o = ns.OptionsTable().args.main.args.general.args.priceSource
      assert.are.equal("Auction prices from", o.name)
      assert.are.equal("auto", o.get())
      assert.truthy(o.desc:find("With several, their prices are blended and the freshest counts most.", 1, true), o.desc)
      local v = o.values()
      assert.are.equal("All you run, blended (none found)", v.auto)
      assert.are.equal("Auctionator (not loaded)", v.auctionator)
      assert.are.equal("None: vendor prices only", v.none)
      assert.are.same({ "auto", "auctionator", "tsm", "oribos", "auctioneer", "aux", "none" }, o.sorting())
      rawset(_G, "TSM_API", { GetCustomPriceValue = function() return 77 end })
      env:fire("ADDON_LOADED", "TradeSkillMaster")
      v = o.values()
      assert.are.equal("All you run, blended (now: TradeSkillMaster)", v.auto)
      assert.are.equal("TradeSkillMaster", v.tsm)
      o.set(nil, "none")
      assert.are.equal("none", o.get())
      assert.are.equal("none", ns.globalSettings.priceSource)
      assert.is_nil((HC:PriceSource()))
      assert.are.equal("All you run, blended (now: TradeSkillMaster)", o.values().auto)   -- what it would take
      o.set(nil, "auto")
      assert.is_nil(ns.globalSettings.priceSource)
      assert.are.equal("tsm", (HC:PriceSource()))
      rawset(_G, "Auctionator", { API = { v1 = { GetAuctionPriceByItemID = function() return 50 end } } })
      assert.are.equal("All you run, blended (now: Auctionator + TradeSkillMaster)", o.values().auto)
      assert.are.equal("blend", (HC:PriceSource()))
      o.set(nil, "tsm")
      assert.are.equal("tsm", (HC:PriceSource()))
      assert.are.equal("All you run, blended (now: Auctionator + TradeSkillMaster)", o.values().auto)
      -- a source of a pack that isn't loaded now: listed by its key, and picking it again changes nothing
      ns.globalSettings.priceSource = "gone:prices"
      assert.are.equal("gone:prices (not loaded)", o.values()["gone:prices"])
      local keys = o.sorting()
      assert.are.same({ "gone:prices", "none" }, { keys[#keys - 1], keys[#keys] })
      o.set(nil, "gone:prices")
      assert.are.equal("gone:prices", o.get())
      assert.are.same({}, env.errors)
    end)
  end)

  -- Core/Prices.lua is a new file in 0.7.3: after the update a /reload runs without it until the game is restarted
  it("is hidden while the price service is missing, and harmless if asked all the same", function()
    UI.with(function(ctx)
      local ns, HC = ctx.hc, ctx.HC
      local o = ns.OptionsTable().args.main.args.general.args.priceSource
      assert.is_false(o.hidden())
      HC.PriceSources, HC.PriceSource, HC.SetPriceSource, HC.AuctionPrice, ns.PriceChoice = nil, nil, nil, nil, nil
      o = ns.OptionsTable().args.main.args.general.args.priceSource
      assert.is_true(o.hidden())
      assert.are.same({}, o.values())
      assert.are.same({}, o.sorting())
      assert.are.equal("auto", o.get())
      o.set(nil, "none")
      assert.is_nil(ns.globalSettings.priceSource)
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)

describe("auction prices: the ready-made boards", function()
  before_each(clear)
  after_each(clear)

  --- A preset's or a board's tiles as "reading:calc:display:size".
  local function rows(board)
    local out = {}
    for i, t in ipairs(board.tiles) do
      out[i] = t.reading .. ":" .. (t.calc or "-") .. ":" .. t.display .. ":" .. t.size
    end
    return out
  end

  it("Farmer offers the Auction block, under Activity, and a board made from it has every tile", function()
    UI.with(function(ctx)
      if not ctx.farmer then pending("Farmer not present"); return end
      local M = ctx.hc.BoardModel
      local p = M.Preset("hcfarm:auctionblock")
      assert.truthy(p)
      assert.are.equal("Auction block", p.name)
      assert.are.equal("activity", p.category)
      assert.truthy(p.tip:find("Needs an auction addon", 1, true))
      local want = { "hcfarm:auction:perHour:number:large",
        "hcfarm:auction:-:number:half", "hcfarm:vendor:-:number:half",
        "hcfarm:value:perHour:number:half", "hcfarm:take:perHour:number:half",
        "hcfarm:items:-:number:half", "hc:gold:perHour:number:half",
        "hcfarm:bestauction:-:number:line", "hcfarm:value:-:mix:line" }
      assert.are.same(want, rows(p))
      for _, t in ipairs(p.tiles) do
        assert.is_nil(t.optional, t.reading)
        assert.are.equal("timer", t.scope, t.reading)
      end
      -- without an auction addon too: the board is about auction prices, its tip says what it needs
      assert.is_nil((ctx.HC:PriceSource()))
      assert.are.same(want, rows(M.Create("hcfarm:auctionblock")))
      assert.are.same({}, ctx.env.errors)
    end)
  end)

  it("a Farming board has AH value/h only when it is made with an auction addon, Loot vendor value/h either way", function()
    UI.with(function(ctx)
      if not ctx.farmer then pending("Farmer not present"); return end
      local M, HC = ctx.hc.BoardModel, ctx.HC
      local want = { "hc:gold:perHour:number:large",
        "hc:xpgained:perHour:number:half", "hc:net:perHour:number:half",
        "hcfarm:take:perHour:number:half", "hcfarm:items:-:number:half",
        "hcfarm:vendor:perHour:number:half",
        "hcfarm:value:perHour:number:half", "hc:xpgained:toTarget:number:half",
        "hcfarm:bestvalue:-:number:line", "hcfarm:take:-:mix:line" }
      assert.is_nil((HC:PriceSource()))
      local without = M.Create("run")
      assert.are.same(want, rows(without))
      fake(HC, "test", 1)
      assert.are.equal("test", (HC:PriceSource()))
      local with = M.Create("run")
      table.insert(want, 6, "hcfarm:auction:perHour:number:half")
      assert.are.same(want, rows(with))
      assert.are.equal(#want - 1, #without.tiles)                -- the board made before stays as it was made
      -- the flag is the preset's, never a made tile's
      for _, b in ipairs({ without, with }) do
        for _, t in ipairs(b.tiles) do assert.is_nil(t.optional, t.reading) end
      end
      for _, t in pairs(M.Store().tiles) do assert.is_nil(t.optional) end
      assert.are.same({}, ctx.env.errors)
    end)
  end)
end)
