-- Prices: what an item sells for at auction, asked of an auction addon the player already runs (0.7.3, HC-116; the
-- user, 2026-12-25: "attempt interoperability with the top 3 or 5 auction house addons that provide price records").
-- Hard Counters scans nothing and keeps no prices: it owns this one small service, and packs ask it (Farmer values
-- each looted item with it, at loot time).
--
-- A source is another addon behind an adapter: HC:RegisterPriceSource(key, def). Five are built in (the end of this
-- file). Automatic, the default, takes the available one with the lowest `order`; the player may choose one, or none
-- (Options, General; account-wide, globalSettings.priceSource). A chosen source that isn't loaded gives no price: it
-- does not fall through to another, because the player chose.
--
-- The other addon's code is not ours: every call into it runs under pcall, and what it answers is taken only as a
-- plain number in a sane range. Three throws in a row bench a source for the session. The source in use is worked out
-- once and kept (`active`), so asking which one it is costs a table read: a reading's `applies` may ask every time.
local ADDON, ns = ...

local HC, W = ns.HC, ns.wow
local type, pairs, pcall, rawget, tostring, error = type, pairs, pcall, rawget, tostring, error
local floor, format = math.floor, string.format

local CALLER = "HardCounters"      -- who asks, for the addons that want to know
local AUTO, NONE = "auto", "none"
local MAX_COPPER = 1e11            -- ten million gold: anything above is no price
local BENCH_AFTER = 3              -- throws in a row
local DATA_GAP = 1                 -- seconds between two HC_PRICES_CHANGED for new data (a scan reports in bursts)

local sources, order = {}, {}      -- key -> source; the sources by `order`, then as registered
local active                       -- the source prices come from now, or nil
local inWorld = false              -- the first PLAYER_ENTERING_WORLD of this load has passed

local function misuse(level, fmt, ...)
  error("HardCounters: " .. format(fmt, ...), level + 1)
end

--- A price as we take it: a plain number, whole copper, above 0 and below MAX_COPPER; else nil (NaN fails both).
local function usable(v)
  if W.isSecret(v) or type(v) ~= "number" then return nil end
  v = floor(v)
  if v > 0 and v < MAX_COPPER then return v end
  return nil
end

---------------------------------------------------------------------------
-- Which source
---------------------------------------------------------------------------

--- The player's choice: "auto", "none" or a source's key (which may belong to a pack that isn't loaded now).
function ns.PriceChoice()
  local G = ns.globalSettings
  local c = type(G) == "table" and G.priceSource
  return type(c) == "string" and c ~= "" and c or AUTO
end

local function failed(s, err)
  ns.Count("priceErrors")
  ns.Log("info", "HC", "auction prices: %s failed: %s", s.title, tostring(err))
end

--- Can this source answer now? It is asked at every addon's load, when its addon may be half loaded itself: a throw
--- here means "not yet". It is counted once and is no step toward the bench.
local function isAvailable(s)
  if s.benched then return false end
  local ok, v = pcall(s.available)
  if not ok then
    if not s.unready then s.unready = true; failed(s, v) end
    return false
  end
  return not W.isSecret(v) and v and true or false
end

local function announce()
  ns.MarkDirty()
  ns.Fire("HC_PRICES_CHANGED")
end

local lastData                     -- W.time() when new data was last announced
local waiting = false              -- an announcement is due at the end of the gap
local function announceData()
  waiting = false
  lastData = W.time()
  announce()
end

--- The active source's prices changed: said at once, and what follows within the gap is said once, at its end.
local function dataChanged()
  if waiting then return end
  local since = lastData and W.time() - lastData
  if since and since >= 0 and since < DATA_GAP then
    waiting = true
    W.after(DATA_GAP - since, announceData)
  else
    announceData()
  end
end

--- Ask a source, once a session, to say when its prices change. Not before the player is in the world: nothing can be
--- scanned until then, and an addon still setting itself up may refuse.
local function listen(s)
  if s.listening or not s.onUpdate then return end
  s.listening = true
  local ok, err = pcall(s.onUpdate, s.notify)
  if not ok then failed(s, err) end
end

--- Work out the source prices come from. Before the saved settings are read (ns.ready) nothing is: the player may have
--- chosen none.
local function resolve()
  if not ns.ready then return end
  local choice, now = ns.PriceChoice(), nil
  if choice == AUTO then
    for i = 1, #order do
      if isAvailable(order[i]) then now = order[i]; break end
    end
  elseif choice ~= NONE then
    local s = sources[choice]
    if s and isAvailable(s) then now = s end
  end
  if now and inWorld then listen(now) end
  if now == active then return end
  active = now
  announce()
end

--- A price call threw. Three in a row: the source is not asked again this session, and Automatic moves to the next.
local function threw(s, err)
  failed(s, err)
  s.throws = s.throws + 1
  if s.throws < BENCH_AFTER then return end
  s.benched = true
  ns.Count("priceBenched")
  ns.Log("warn", "HC", "auction prices: %s failed %d times in a row, not asked again this session: %s", s.title, s.throws,
    tostring(err):sub(1, 200))
  resolve()
end

-- Any addon's load may bring a source (Engine.lua reads the settings at our own ADDON_LOADED, before this runs), and
-- some addons finish their own setup only at the login.
ns.On("ADDON_LOADED", function() resolve() end)
ns.On("PLAYER_ENTERING_WORLD", function()
  inWorld = true
  resolve()
end)

---------------------------------------------------------------------------
-- The public calls (docs/API.md section 4.3)
---------------------------------------------------------------------------

--- Register a source of auction prices, an adapter over another addon. def = {
---   title      the addon's name, as Options lists it
---   order      a number: Automatic takes the available source with the lowest (the built-in ones are 10 to 50)
---   available  fn() -> bool: the addon is here and can answer. Asked again and again: cheap
---   price      fn(itemID, link) -> copper | nil; link is nil when the caller has none
---   age        fn(itemID, link) -> days since that price was seen | nil (optional; asked right after `price`)
---   onUpdate   fn(notify) (optional, called once): call notify() whenever the addon's prices change }
--- Each runs under pcall. Read the other addon's globals inside them, with rawget(_G, name): nothing is promised about
--- which addon loads first. Name the key like any id of yours ("mypack:ahledger"). Returns the key.
function HC:RegisterPriceSource(key, def)
  if type(key) ~= "string" or not key:match("^[%w_%-:]+$") then
    misuse(2, "RegisterPriceSource(key, def): key must be letters, digits, _, - or :, got %s", tostring(key))
  end
  if key == AUTO or key == NONE then misuse(2, "RegisterPriceSource: '%s' is one of the player's choices, not a source", key) end
  if sources[key] then misuse(2, "RegisterPriceSource: '%s' is already registered", key) end
  if type(def) ~= "table" then misuse(2, "RegisterPriceSource('%s', def): def must be a table", key) end
  if type(def.title) ~= "string" or def.title == "" then misuse(2, "RegisterPriceSource('%s'): title is required", key) end
  if type(def.order) ~= "number" or def.order ~= def.order then misuse(2, "RegisterPriceSource('%s'): order must be a number", key) end
  if type(def.available) ~= "function" or type(def.price) ~= "function" then
    misuse(2, "RegisterPriceSource('%s'): available and price must be functions", key)
  end
  if def.age ~= nil and type(def.age) ~= "function" then misuse(2, "RegisterPriceSource('%s'): age must be a function", key) end
  if def.onUpdate ~= nil and type(def.onUpdate) ~= "function" then
    misuse(2, "RegisterPriceSource('%s'): onUpdate must be a function", key)
  end
  local s = { key = key, title = def.title, order = def.order, available = def.available, price = def.price, age = def.age,
    onUpdate = def.onUpdate, throws = 0 }
  s.notify = function() if s == active then dataChanged() end end
  sources[key] = s
  local at = #order + 1
  while at > 1 and order[at - 1].order > s.order do
    order[at] = order[at - 1]
    at = at - 1
  end
  order[at] = s
  resolve()
  return key
end

--- Every registered source, by order (copies): { { key, title, order, available, active, chosen }, ... }. `active`:
--- prices come from it now; `chosen`: the player picked it by name. Asks each source again, so one that became ready
--- since the last look is taken up.
function HC:PriceSources()
  resolve()
  local choice, out = ns.PriceChoice(), {}
  for i = 1, #order do
    local s = order[i]
    out[i] = { key = s.key, title = s.title, order = s.order, available = isAvailable(s), active = s == active,
      chosen = s.key == choice }
  end
  return out
end

--- The source prices come from now: its key and title, or nil when there is none. A table read.
function HC:PriceSource()
  if not active then return nil end
  return active.key, active.title
end

--- The player's choice, for the whole account: "auto", "none" (vendor prices only) or a registered source's key.
--- Returns true when kept, false before the saved settings are read.
function HC:SetPriceSource(key)
  if type(key) ~= "string" or (key ~= AUTO and key ~= NONE and not sources[key]) then
    misuse(2, "SetPriceSource(key): key must be \"auto\", \"none\" or a registered source, got %s", tostring(key))
  end
  local G = ns.globalSettings
  if type(G) ~= "table" then return false end
  G.priceSource = key ~= AUTO and key or nil
  resolve()
  return true
end

--- How old the price just given is, in days, or nil. A failing `age` never costs the price: it is counted, no more.
local function ageOf(s, itemID, link)
  if not s.age then return nil end
  local ok, days = pcall(s.age, itemID, link)
  if not ok then failed(s, days); return nil end
  if W.isSecret(days) or type(days) ~= "number" then return nil end
  if days >= 0 and days < math.huge then return days end
  return nil
end

--- What one of this item sells for at auction, as the player's auction addon last saw it: copper, the source's key,
--- the price's age in days (nil when the source doesn't say). nil when there is no source or no price. Give the link
--- where you have it: an item with a random suffix is priced by it where the source can. Called once per looted item:
--- no table and no closure is made here (what the other addon makes is its own business).
function HC:AuctionPrice(itemID, link)
  local s = active
  if not s or W.isSecret(itemID) or type(itemID) ~= "number" or itemID <= 0 then return nil end
  if W.isSecret(link) or type(link) ~= "string" or link == "" then link = nil end
  local ok, v = pcall(s.price, itemID, link)
  if not ok then threw(s, v); return nil end
  s.throws = 0
  local copper = usable(v)
  if not copper then return nil end
  return copper, s.key, ageOf(s, itemID, link)
end

---------------------------------------------------------------------------
-- The built-in sources (the survey of 2026-12-25). Only Auctionator's calls were read from the addon itself; the other
-- four are from their documentation and public sources and had not run on Forever when this was written: an adapter that
-- turns out wrong reads "no price", and Diagnostics' probe "HC-116 price sources" says what each one answers. A global
-- of another addon is read with rawget, at each call.
---------------------------------------------------------------------------

--- t[name] when t is a plain table and that is a function, else nil.
local function fnOf(t, name)
  if W.isSecret(t) or type(t) ~= "table" then return nil end
  local f = t[name]
  return type(f) == "function" and f or nil
end

-- Auctionator. A caller id that is not a string throws, and so does an item id that is not a number.
local function auctionator()
  local A = rawget(_G, "Auctionator")
  local api = type(A) == "table" and A.API
  return type(api) == "table" and api.v1 or nil
end

HC:RegisterPriceSource("auctionator", { title = "Auctionator", order = 10,
  -- (the function itself: the addon's tables may be there before its calls are)
  available = function() return fnOf(auctionator(), "GetAuctionPriceByItemID") ~= nil end,
  price = function(itemID, link)
    local api = auctionator()
    local byLink = link and fnOf(api, "GetAuctionPriceByItemLink")
    if byLink then return byLink(CALLER, link) end
    local byID = fnOf(api, "GetAuctionPriceByItemID")
    return byID and byID(CALLER, itemID)
  end,
  age = function(itemID, link)
    local api = auctionator()
    local byLink = link and fnOf(api, "GetAuctionAgeByItemLink")
    if byLink then return byLink(CALLER, link) end
    local byID = fnOf(api, "GetAuctionAgeByItemID")
    return byID and byID(CALLER, itemID)
  end,
  onUpdate = function(notify)
    local register = fnOf(auctionator(), "RegisterForDBUpdate")
    if register then register(CALLER, notify) end
  end })

-- TradeSkillMaster: its market value, else the cheapest buyout of its last scan. It names an item by a string of its
-- own ("i:2589"), throws on a bad one, and answers nil and a reason when it has no value.
HC:RegisterPriceSource("tsm", { title = "TradeSkillMaster", order = 20,
  available = function() return fnOf(rawget(_G, "TSM_API"), "GetCustomPriceValue") ~= nil end,
  price = function(itemID, link)
    local T = rawget(_G, "TSM_API")
    local value = fnOf(T, "GetCustomPriceValue")
    if not value then return nil end
    local item
    local toString = link and fnOf(T, "ToItemString")
    if toString then
      local ok, str = pcall(toString, link)
      if ok and not W.isSecret(str) and type(str) == "string" and str ~= "" then item = str end
    end
    item = item or ("i:" .. itemID)
    return usable(value("dbmarket", item)) or usable(value("dbminbuyout", item))
  end })

-- OribosExchange: its data ships with the addon (no scanning). It fills a table we hand it: one, kept here and emptied
-- before each call. `days` 251 and up are its marks for "not seen" and "a vendor sells it", not ages.
local oribosInfo = {}
HC:RegisterPriceSource("oribos", { title = "OribosExchange", order = 30,
  available = function()
    local info = rawget(_G, "OEMarketInfo")
    if type(info) ~= "function" then return false end
    local loaded = info(0)                                   -- item 0 asks whether its data is loaded
    return not W.isSecret(loaded) and loaded == true
  end,
  price = function(itemID, link)
    for k in pairs(oribosInfo) do oribosInfo[k] = nil end
    local info = rawget(_G, "OEMarketInfo")
    if type(info) ~= "function" then return nil end
    info(link or itemID, oribosInfo)
    return usable(oribosInfo.market) or usable(oribosInfo.region)
  end,
  age = function()                                           -- (of the item `price` asked about a moment ago)
    local days = oribosInfo.days
    if W.isSecret(days) or type(days) ~= "number" or days >= 251 then return nil end
    return days
  end })

-- Auctioneer: the Forever rewrite (its global Auctioneer), else the older suite (AucAdvanced). The rewrite wants its
-- own key for an item, or the item id as a string: a number runs into an error in it.
local function auctioneer()
  local A = rawget(_G, "Auctioneer")
  return fnOf(A, "Statistics") and A or nil
end
local function auctioneerSuite()
  local A = rawget(_G, "AucAdvanced")
  return fnOf(type(A) == "table" and A.API or nil, "GetMarketValue")
end

HC:RegisterPriceSource("auctioneer", { title = "Auctioneer", order = 40,
  available = function() return (auctioneer() or auctioneerSuite()) ~= nil end,
  price = function(itemID, link)
    local A = auctioneer()
    if A then
      local key
      local toKey = link and fnOf(A, "ItemKeyFromLink")
      if toKey then
        local ok, k = pcall(toKey, A, link)
        if ok and not W.isSecret(k) and (type(k) == "string" or type(k) == "table") then key = k end
      end
      local stats = A:Statistics(key or tostring(itemID))
      if W.isSecret(stats) or type(stats) ~= "table" then return nil end
      local stat = stats["Stats:OverTime"] or stats[1]
      local best = fnOf(stat, "Best")
      return best and best(stat)
    end
    local value = auctioneerSuite()
    return value and value(link or itemID)
  end })

-- auxForever: the usual price (weighted over up to 14 days), else the latest. Both answer the price and its age.
local auxAge                                                 -- of the price given last
HC:RegisterPriceSource("aux", { title = "auxForever", order = 50,
  available = function()
    local ready = fnOf(rawget(_G, "AuxForeverAPI"), "IsReady")
    return ready ~= nil and ready()
  end,
  price = function(itemID, link)
    local A = rawget(_G, "AuxForeverAPI")
    local item = link or itemID
    auxAge = nil
    local usual, latest = fnOf(A, "GetUsualPrice"), fnOf(A, "GetLatestPrice")
    local copper, days
    if usual then
      copper, days = usual(item)
      copper = usable(copper)
    end
    if not copper and latest then
      copper, days = latest(item)
      copper = usable(copper)
    end
    if copper then auxAge = days end
    return copper
  end,
  age = function() return auxAge end })
