-- WoW: the engine's adapter over game globals. Engine files call ns.wow.* instead of game functions, so
-- busted can swap this table for fakes. UI files (UI/*) use frame APIs directly.
local ADDON, ns = ...

local W = {}
ns.wow = W

W.now = GetServerTime                 -- UTC epoch seconds: every stored timestamp uses this
W.time = GetTime                      -- monotonic seconds (float), for durations
W.ms = debugprofilestop
W.date = date
W.after = C_Timer.After
W.newTicker = C_Timer.NewTicker
W.locale = GetLocale
W.granaryAdapters = nil               -- nil in game: LibGranaryDB uses its own WoW adapters

local issecret = issecretvalue
function W.isSecret(v)
  if issecret then return issecret(v) and true or false end
  return false
end

function W.errorHandler()
  return geterrorhandler()
end

function W.playerGUID() return UnitGUID("player") end

--- Post-hook a global function, or a function in a table (secure hooks only: they never taint the original).
function W.hook(name, fn, tbl)
  if tbl then hooksecurefunc(tbl, name, fn) else hooksecurefunc(name, fn) end
end

function W.entityInfo()
  local _, class = UnitClass("player")
  return { name = UnitName("player"), realm = GetRealmName(), class = class, faction = UnitFactionGroup("player") }
end

--- The character's class file name ("MAGE"), or nil (HC-57: the New board dialog lists your class board first).
function W.playerClass()
  local ok, _, class = pcall(UnitClass, "player")
  if not ok or W.isSecret(class) or type(class) ~= "string" then return nil end
  return class
end

--- version, build number, interface number
function W.build()
  local version, build, _, interface = GetBuildInfo()
  return version, build, interface
end

--- "US" or "EU": LibGranaryDB's fallback weekly-reset anchor (in game it reads C_DateAndTime first).
function W.region()
  local r = GetCurrentRegion and GetCurrentRegion()
  return r == 1 and "US" or "EU"
end

--- true/false, or nil when the game returns a secret boolean (Accountant Classic crashed on exactly this).
function W.isAFK()
  local v = UnitIsAFK("player")
  if W.isSecret(v) then return nil end
  return v and true or false
end

--- Instance zone keys (HC-13, decided by the user 2026-11-15): inside an instance the map API gives nothing
--- (run 3: nil in The Deadmines and Shadowfang Keep), so the key is INSTANCE_BASE + GetInstanceInfo()'s instance
--- ID (Deadmines 36 -> 100036). Instance IDs overlap map IDs, hence the offset; numbers keep keys language-free.
--- Names for display are remembered while inside (HardCountersDB.instanceNames[instanceID]).
local INSTANCE_BASE = 100000
W.INSTANCE_BASE = INSTANCE_BASE
--- The zone key where neither the instance nor the map API answers (no map has ID 0).
local ZONE_UNKNOWN = 0
W.ZONE_UNKNOWN = ZONE_UNKNOWN

local function instanceKey()
  local inInstance, kind = IsInInstance()
  if W.isSecret(inInstance) or W.isSecret(kind) or not inInstance or kind == "none" then return nil end
  local name, _, _, _, _, _, _, instanceID = GetInstanceInfo()
  if W.isSecret(instanceID) or type(instanceID) ~= "number" or instanceID <= 0 then return nil end
  if type(name) == "string" and name ~= "" and not W.isSecret(name) and ns.SV then
    ns.SV.instanceNames = type(ns.SV.instanceNames) == "table" and ns.SV.instanceNames or {}
    ns.SV.instanceNames[instanceID] = name
  end
  return INSTANCE_BASE + instanceID
end

--- The player's zone key, always a number (HC-25): inside an instance its instance key (above); otherwise the best
--- map, climbed out of micro-dungeons and orphan maps so caves count toward their zone; ZONE_UNKNOWN (0) where
--- neither is known (never the zone text: keys stay language-free and one type).
local MICRO, ORPHAN = 5, 6
if Enum and Enum.UIMapType then MICRO, ORPHAN = Enum.UIMapType.Micro or 5, Enum.UIMapType.Orphan or 6 end
function W.zone()
  local ik = instanceKey()
  if ik then return ik end
  local id = C_Map.GetBestMapForUnit("player")
  if W.isSecret(id) then id = nil end
  local guard = 0
  while id and guard < 8 do
    local info = C_Map.GetMapInfo(id)
    if not info or (info.mapType ~= MICRO and info.mapType ~= ORPHAN) or not info.parentMapID or info.parentMapID == 0 then
      break
    end
    id, guard = info.parentMapID, guard + 1
  end
  if type(id) == "number" then return id end
  return ZONE_UNKNOWN
end

function W.mapName(id)
  if type(id) ~= "number" then return id end
  if id == ZONE_UNKNOWN then return ns.L and ns.L["Unknown zone"] or "Unknown zone" end
  if id > INSTANCE_BASE then
    local names = ns.SV and ns.SV.instanceNames
    local iid = id - INSTANCE_BASE
    return names and names[iid] or ("Instance " .. iid)
  end
  local info = C_Map.GetMapInfo(id)
  return info and info.name or tostring(id)
end

function W.instanceType()
  local inInstance, kind = IsInInstance()
  return inInstance and kind or "none"
end

function W.inCombat() return InCombatLockdown() and true or false end

-- (HC-101, marks) a line's context and its group lines: plain numbers or nil (secret, missing, an error)
local function plainNumber(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, ...)
  if not ok or W.isSecret(v) or type(v) ~= "number" then return nil end
  return v
end
function W.level() return plainNumber(rawget(_G, "UnitLevel"), "player") end
function W.money() return plainNumber(rawget(_G, "GetMoney")) end
--- Players in your group, you included; 0 alone.
function W.groupSize() return plainNumber(rawget(_G, "GetNumGroupMembers")) end
--- Seconds until the weekly reset, or nil where the client doesn't say.
function W.weeklyResetIn()
  local D = rawget(_G, "C_DateAndTime")
  return plainNumber(type(D) == "table" and D.GetSecondsUntilWeeklyReset or nil)
end

---------------------------------------------------------------------------
-- Pickers for readings with a parameter (DESIGN §16.4, HC-34). Probed on Forever 2026-11-18 (api-surface):
-- GetCursorInfo() gives "item", id, link for a held item; C_Reputation lists factions by index.
---------------------------------------------------------------------------

local MODIFIER = { SHIFT = "IsShiftKeyDown", CTRL = "IsControlKeyDown", ALT = "IsAltKeyDown" }

--- Is a modifier key held? key: "SHIFT", "CTRL" or "ALT" (boards move while their move key is held).
function W.modifierDown(key)
  local fn = MODIFIER[key] and rawget(_G, MODIFIER[key])
  if type(fn) ~= "function" then return false end
  local ok, down = pcall(fn)
  return ok and down and not W.isSecret(down) and true or false
end

--- Reload the interface (a click on our own button: the Packs tab, after choosing packs).
function W.reload()
  local ui = rawget(_G, "C_UI")
  local fn = rawget(_G, "ReloadUI") or (type(ui) == "table" and ui.Reload)
  if type(fn) == "function" then fn() end
end

--- Is this addon (by folder name) loaded now? false when the client can't say.
function W.addonLoaded(name)
  local A = rawget(_G, "C_AddOns")
  local fn = (type(A) == "table" and A.IsAddOnLoaded) or rawget(_G, "IsAddOnLoaded")
  if type(fn) ~= "function" then return false end
  local ok, loaded = pcall(fn, name)
  return ok and loaded and true or false
end

--- The addons that belong to Hard Counters (TOC `## Group: HardCounters`, every pack's and Diagnostics'; not Hard
--- Counters itself): { { name (folder), title, notes, version (its TOC's), enabled (for this character at the next
--- load), loaded, missing (can't load: a dependency is absent), reason (the game's word for why it can't load, or
--- nil), deps (its TOC's dependencies), needs (those of them that are not installed) } }, by title. Reads the AddOn
--- list; nothing is changed.
function W.packAddons()
  local A = rawget(_G, "C_AddOns")
  local num = (type(A) == "table" and A.GetNumAddOns) or rawget(_G, "GetNumAddOns")
  local info = (type(A) == "table" and A.GetAddOnInfo) or rawget(_G, "GetAddOnInfo")
  local meta = (type(A) == "table" and A.GetAddOnMetadata) or rawget(_G, "GetAddOnMetadata")
  local isLoaded = (type(A) == "table" and A.IsAddOnLoaded) or rawget(_G, "IsAddOnLoaded")
  local state = (type(A) == "table" and A.GetAddOnEnableState) or rawget(_G, "GetAddOnEnableState")
  local depsOf = (type(A) == "table" and A.GetAddOnDependencies) or rawget(_G, "GetAddOnDependencies")
  -- (0.5.0) the dependencies a pack lists, and which of them are not installed ("Can't load: needs ...")
  local function dependencies(i)
    local deps, needs = {}, {}
    if type(depsOf) ~= "function" then return deps, needs end
    local got = { pcall(depsOf, i) }
    if not got[1] then return deps, needs end
    for k = 2, #got do
      local d = got[k]
      if type(d) == "string" and d ~= "" then
        deps[#deps + 1] = d
        local okI, dName, _, _, _, dReason = pcall(info, d)
        -- (an addon that isn't installed: no name back, "MISSING", or an error from the newer API)
        if not okI or dName == nil or dReason == "MISSING" then needs[#needs + 1] = d end
      end
    end
    return deps, needs
  end
  local out = {}
  if type(num) ~= "function" or type(info) ~= "function" or type(meta) ~= "function" then return out end
  local okN, n = pcall(num)
  if not okN or type(n) ~= "number" then return out end
  local me = rawget(_G, "UnitName") and UnitName("player") or nil
  for i = 1, n do
    local ok, name, title, notes, _, reason = pcall(info, i)
    if ok and type(name) == "string" and name ~= "HardCounters" then
      local okG, group = pcall(meta, i, "Group")
      if okG and group == "HardCounters" then
        local enabled = true
        if type(state) == "function" then
          -- C_AddOns.GetAddOnEnableState(addon, character); the old global took (character, addon)
          local okS, st
          if type(A) == "table" and state == A.GetAddOnEnableState then okS, st = pcall(state, name, me)
          else okS, st = pcall(state, me, name) end
          if okS and type(st) == "number" then enabled = st > 0 end
        end
        local okL, loaded = pcall(isLoaded or function() return false end, name)
        local okV, version = pcall(meta, i, "Version")
        local deps, needs = dependencies(i)
        out[#out + 1] = { name = name, title = type(title) == "string" and title or name,
          notes = type(notes) == "string" and notes or nil, enabled = enabled,
          loaded = okL and loaded and true or false, missing = reason == "MISSING" or reason == "DEP_MISSING",
          reason = type(reason) == "string" and reason or nil, version = okV and type(version) == "string" and version or nil,
          deps = deps, needs = needs }
      end
    end
  end
  table.sort(out, function(a, b) return a.title < b.title end)
  return out
end

--- Turn one of those addons on or off for this character, from the next load (/reload). Returns true when the game
--- took the call.
function W.setAddonEnabled(name, on)
  local A = rawget(_G, "C_AddOns")
  local me = rawget(_G, "UnitName") and UnitName("player") or nil
  local fn
  if on then fn = (type(A) == "table" and A.EnableAddOn) or rawget(_G, "EnableAddOn")
  else fn = (type(A) == "table" and A.DisableAddOn) or rawget(_G, "DisableAddOn") end
  if type(fn) ~= "function" then return false end
  return (pcall(fn, name, me))
end

--- The item id the cursor carries (picked up from a bag), or nil.
function W.cursorItem()
  if not GetCursorInfo then return nil end
  local kind, id = GetCursorInfo()
  if W.isSecret(kind) or W.isSecret(id) then return nil end
  if kind == "item" and type(id) == "number" then return id end
  return nil
end

-- (0.7.4-beta2, HC-119) What the item picker asks of the client. A call lives in a C_ namespace on this client and
-- may be a plain global on another: the namespace first, then the global (of the same name unless `global` says).
local function gameFn(space, name, global)
  local t = rawget(_G, space)
  local fn = type(t) == "table" and t[name]
  if type(fn) ~= "function" then fn = rawget(_G, global or name) end
  if type(fn) == "function" then return fn end
  return nil
end

local function plainText(v)
  if W.isSecret(v) or type(v) ~= "string" or v == "" then return nil end
  return v
end

local function plainId(v)
  if W.isSecret(v) or type(v) ~= "number" or v <= 0 then return nil end
  return v
end

-- an icon is a file id; older clients give a path
local function iconOf(v) return plainId(v) or plainText(v) end

--- The item id in an item link, or in "item:123" as text; nil when there is none.
function W.itemIdFromLink(text)
  text = plainText(text)
  if not text then return nil end
  return plainId(tonumber(text:match("|Hitem:(%d+)") or text:match("item:(%d+)")))
end

--- The item id for a typed item name, or nil. The game answers only for items it has seen (cached); unverified on
--- Forever (HC-47). (0.7.4-beta2) Two ways: the instant call, then the id in the link the full one gives.
function W.itemIdByName(name)
  name = plainText(name)
  if not name then return nil end
  local instant = gameFn("C_Item", "GetItemInfoInstant")
  if instant then
    local ok, id = pcall(instant, name)
    if ok and plainId(id) then return id end
  end
  local info = gameFn("C_Item", "GetItemInfo")
  if info then
    local ok, _, link = pcall(info, name)
    if ok then return W.itemIdFromLink(link) end
  end
  return nil
end

--- An item's name, icon and quality, each nil when not known. The name and the quality come once the client has the
--- item's data (W.requestItem asks for it); the icon comes at once.
function W.itemInfo(id)
  if not plainId(id) then return nil end
  local name, icon, quality
  local info = gameFn("C_Item", "GetItemInfo")
  if info then
    local ok, n, _, q, _, _, _, _, _, _, tex = pcall(info, id)
    if ok then
      name, icon = plainText(n), iconOf(tex)
      if not W.isSecret(q) and type(q) == "number" then quality = q end
    end
  end
  if not icon then
    local instant = gameFn("C_Item", "GetItemInfoInstant")
    if instant then
      local ok, _, _, _, _, tex = pcall(instant, id)
      if ok then icon = iconOf(tex) end
    end
  end
  return name, icon, quality
end

--- Ask the game to load an item's data (ITEM_DATA_LOAD_RESULT says when it has). True when it was asked.
function W.requestItem(id)
  local fn = plainId(id) and gameFn("C_Item", "RequestLoadItemDataByID")
  if not fn then return false end
  return (pcall(fn, id))
end

--- Does the game know an item with this id (a typed one)?
function W.itemKnown(id)
  local fn = plainId(id) and gameFn("C_Item", "GetItemInfoInstant")
  if not fn then return false end
  local ok, known = pcall(fn, id)
  return ok and plainId(known) ~= nil
end

--- What is in the bags: { { id = item id, count = how many }, ... }, one row per item, in the order met (the backpack
--- first). Empty when the client can't say.
function W.bagItems()
  local out, rows = {}, {}
  local slotsOf = gameFn("C_Container", "GetContainerNumSlots")
  local infoOf = gameFn("C_Container", "GetContainerItemInfo")
  local idOf = gameFn("C_Container", "GetContainerItemID")
  if not slotsOf or not (infoOf or idOf) then return out end
  local last = rawget(_G, "NUM_BAG_SLOTS")
  if type(last) ~= "number" then last = 4 end
  for bag = 0, last do
    for slot = 1, plainNumber(slotsOf, bag) or 0 do
      local id, count
      if infoOf then
        local ok, info, n = pcall(infoOf, bag, slot)
        if ok and not W.isSecret(info) and type(info) == "table" then id, n = plainId(info.itemID), info.stackCount end
        if ok then count = plainId(n) end                  -- (the old global answers icon, count: no id)
      end
      if not id and idOf then id = plainId(plainNumber(idOf, bag, slot)) end
      if id then
        local row = rows[id]
        if not row then
          row = { id = id, count = 0 }
          rows[id] = row
          out[#out + 1] = row
        end
        row.count = row.count + (count or 1)
      end
    end
  end
  return out
end

--- The item ids the character wears, by slot; empty when the client can't say.
function W.equippedItems()
  local out = {}
  local fn = rawget(_G, "GetInventoryItemID")
  for slot = 1, 19 do
    local id = plainId(plainNumber(fn, "player", slot))
    if id then out[#out + 1] = id end
  end
  return out
end

--- The colour of an item quality (0 poor to 5 legendary): r, g, b, or nil.
function W.itemQualityColor(quality)
  if W.isSecret(quality) or type(quality) ~= "number" then return nil end
  local fn = gameFn("C_Item", "GetItemQualityColor")
  if not fn then return nil end
  local ok, r, g, b = pcall(fn, quality)
  if not ok or W.isSecret(r) or W.isSecret(g) or W.isSecret(b) then return nil end
  if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return nil end
  return r, g, b
end

-- A Shift-click anywhere ends in the game's "insert this link": ChatFrameUtil.InsertLink, or its older name, a global
-- that is there only with the client's old-call fallbacks on. A hook on one does not see calls through the other.
local SAME_CLICK = 0.05
local linkListeners, linkHooks = {}, {}
local lastLink, lastLinkAt

local function chatOpen()
  local fn = gameFn("ChatFrameUtil", "GetActiveWindow", "ChatEdit_GetActiveWindow")
  if not fn then return false end
  local ok, box = pcall(fn)
  return ok and not W.isSecret(box) and box and true or false
end

local function linkInserted(link)
  local id = W.itemIdFromLink(link)
  if not id then return end
  local now = W.time()
  if link == lastLink and now - lastLinkAt <= SAME_CLICK and now >= lastLinkAt then return end   -- one click, both hooks
  lastLink, lastLinkAt = link, now
  local chatTook = chatOpen()
  for i = 1, #linkListeners do pcall(linkListeners[i], id, link, chatTook) end
end

local function hookLink(key, name, tbl)
  if linkHooks[key] then return end
  local fn
  if tbl then fn = tbl[name] else fn = rawget(_G, name) end
  if type(fn) == "function" and pcall(W.hook, name, linkInserted, tbl) then linkHooks[key] = true end
end

--- Call fn(id, link, chatTook) for every item link a Shift-click inserts, anywhere in the game's own windows; chatTook:
--- a chat box was open, so the link went there. Post-hooks only (replacing the function would taint it), each set
--- once. True when there is one to listen to.
function W.onItemLink(fn)
  if type(fn) == "function" then linkListeners[#linkListeners + 1] = fn end
  local T = rawget(_G, "ChatFrameUtil")
  if type(T) == "table" then hookLink("table", "InsertLink", T) end
  hookLink("global", "ChatEdit_InsertLink")
  return next(linkHooks) ~= nil
end

--- Close the stack split popup: the bags open it on a Shift-click whose link nobody took. On the next frame, since it
--- opens after the hooks above have run.
function W.hideStackSplit()
  W.after(0, function()
    local popup = rawget(_G, "StackSplitFrame")
    if type(popup) == "table" and type(popup.Hide) == "function" then pcall(popup.Hide, popup) end
  end)
end

--- Put what the cursor carries back where it came from.
function W.clearCursor()
  if ClearCursor then ClearCursor() end
end

--- The factions the reputation panel lists, in its order: { { id = factionID, name = text, group = header name or
--- nil }, ... }. Factions under a collapsed header aren't listed by the game (expanding it would change the
--- player's panel: we don't). Empty when the client has no such API.
function W.factions()
  local out = {}
  local R = C_Reputation
  if not (R and R.GetNumFactions and R.GetFactionDataByIndex) then return out end
  local n = R.GetNumFactions()
  if W.isSecret(n) or type(n) ~= "number" then return out end
  local group
  for i = 1, n do
    local ok, d = pcall(R.GetFactionDataByIndex, i)
    if ok and type(d) == "table" and not W.isSecret(d.name) and type(d.name) == "string" and d.name ~= "" then
      local header = d.isHeader and not W.isSecret(d.isHeader)
      if header then group = d.name end
      local id = d.factionID
      if (not header or d.isHeaderWithRep) and not W.isSecret(id) and type(id) == "number" and id > 0 then
        out[#out + 1] = { id = id, name = d.name, group = group }
      end
    end
  end
  return out
end

--- (HC-71) The character's skill lines, in the skill panel's order: { { id = skillLineID, name, group = header name
--- or nil }, ... }. From C_SkillInfo's visible list (GetNumSkillLines / GetSkillLineInfo, as Character Stats reads
--- them): lines under a header the player collapsed aren't listed (expanding it would change the player's panel).
--- Empty when the client has no such API. A line and its child are one line (2026-12-17): Forever lists a profession
--- as a parent line and a child line of the same name (`parentSkillLineID`); the one with the higher cap is offered.
function W.skillLines()
  local out = {}
  local seen, awaited, caps = {}, {}, {}      -- line id -> its line; parent id -> a child's line; line -> its cap
  local S = C_SkillInfo
  if not (type(S) == "table" and type(S.GetNumSkillLines) == "function" and type(S.GetSkillLineInfo) == "function") then
    return out
  end
  local ok, n = pcall(S.GetNumSkillLines)
  if not ok or W.isSecret(n) or type(n) ~= "number" then return out end
  local group
  for i = 1, n do
    local okLine, d = pcall(S.GetSkillLineInfo, i)
    if okLine and type(d) == "table" and not W.isSecret(d.name) and type(d.name) == "string" and d.name ~= "" then
      local header = d.isHeader and not W.isSecret(d.isHeader)
      if header then
        group = d.name
      elseif not W.isSecret(d.skillID) and type(d.skillID) == "number" and d.skillID > 0 then
        local id = d.skillID
        local parent = d.parentSkillLineID
        if W.isSecret(parent) or type(parent) ~= "number" or parent == id then parent = 0 end
        local cap = d.maxRank
        if W.isSecret(cap) or type(cap) ~= "number" then cap = 0 end
        local host = (parent > 0 and seen[parent]) or awaited[id]
        if host and host.group ~= group then host = nil end
        if not host then                        -- (or the same name under the same header, should no parent link them)
          for j = #out, 1, -1 do
            if out[j].group ~= group then break end
            if out[j].name == d.name then host = out[j]; break end
          end
        end
        if host then
          if cap > caps[host] then host.id, caps[host] = id, cap end
          seen[id] = host
        else
          local e = { id = id, name = d.name, group = group }
          out[#out + 1] = e
          seen[id], caps[e] = e, cap
          if parent > 0 then awaited[parent] = e end
        end
      end
    end
  end
  return out
end

--- (0.7.1, profession boards) Does the character have this skill line? True when a listed line is it, or names it as
--- its parent: Forever lists a profession as a parent line and a child line, and which id is which is unprobed, so a
--- Classic id (Herbalism 182) is found either way. Lines under a header the player collapsed aren't seen.
function W.hasSkill(id)
  local S = C_SkillInfo
  if type(id) ~= "number" or type(S) ~= "table" or type(S.GetNumSkillLines) ~= "function"
    or type(S.GetSkillLineInfo) ~= "function" then return false end
  local ok, n = pcall(S.GetNumSkillLines)
  if not ok or W.isSecret(n) or type(n) ~= "number" then return false end
  for i = 1, math.min(n, 120) do
    local okLine, d = pcall(S.GetSkillLineInfo, i)
    if okLine and type(d) == "table" and not d.isHeader then
      if (not W.isSecret(d.skillID) and d.skillID == id) or (not W.isSecret(d.parentSkillLineID) and d.parentSkillLineID == id) then
        return true
      end
    end
  end
  return false
end

--- A skill line's name by id (by id where the client offers it, else from the visible list), or nil.
function W.skillName(id)
  local S = C_SkillInfo
  if type(id) ~= "number" or type(S) ~= "table" then return nil end
  if type(S.GetSkillLineInfoByID) == "function" then
    local ok, d = pcall(S.GetSkillLineInfoByID, id)
    if ok and type(d) == "table" and not W.isSecret(d.name) and type(d.name) == "string" and d.name ~= "" then return d.name end
  end
  for _, line in ipairs(W.skillLines()) do if line.id == id then return line.name end end
  return nil
end

--- Installed addons (names and loaded state), only for the opt-in part of /hc report.
function W.addonList()
  local out = {}
  local n = C_AddOns.GetNumAddOns()
  for i = 1, n do
    local name = C_AddOns.GetAddOnInfo(i)
    if name and C_AddOns.IsAddOnLoaded(i) then out[#out + 1] = name end
  end
  return out
end

---------------------------------------------------------------------------
-- (0.7.4) The game's colour picker and the frames of its HUD: what the boards ask of the client's own interface.
-- Unseen on Forever: a frame may be missing, a method may be missing, a value may be nil or secret.
---------------------------------------------------------------------------

-- a method of a game's frame, asked safely: its first four answers, or nothing
local function ask(obj, method, ...)
  local fn = obj[method]
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d = pcall(fn, obj, ...)
  if not ok then return nil end
  return a, b, c, d
end

local function plain(v)
  if W.isSecret(v) or type(v) ~= "number" or v ~= v then return nil end
  return v
end

local function unit(v, fallback)
  v = plain(v) or fallback
  if v < 0 then return 0 elseif v > 1 then return 1 end
  return v
end

local function pickerFrame()
  local P = rawget(_G, "ColorPickerFrame")
  if type(P) ~= "table" or type(P.GetColorRGB) ~= "function" then return nil end
  if type(P.SetupColorPickerAndShow) == "function" then return P, true end
  if type(P.SetColorRGB) == "function" and type(P.Show) == "function" then return P, false end
  return nil
end

--- Does this client have a colour picker we know how to call?
function W.canPickColor() return pickerFrame() ~= nil end

-- the opening that owns the picker now: the callbacks of one before it do nothing
local picking

--- Open the game's colour picker. opts = { r, g, b, a (0 to 1), hasOpacity, onChange = function(r, g, b, a) end (live,
--- at every move), onCancel = function() end (the player cancelled: put the old colour back) }. Returns true when it
--- opened. Both call shapes: SetupColorPickerAndShow(info), whose opacity is the alpha; else the old fields, whose
--- opacity is 1 - alpha, on a slider of its own. The game also calls back while it opens and at OK: a colour that
--- has not moved from the one it opened with is not reported (a named colour stays a named one).
function W.pickColor(opts)
  opts = opts or {}
  local P, modern = pickerFrame()
  if not P then return false end
  local r0, g0, b0, a0 = unit(opts.r, 1), unit(opts.g, 1), unit(opts.b, 1), unit(opts.a, 1)
  local hasOpacity = opts.hasOpacity and true or false
  local me = {}
  local open, moved = false, false

  local function alphaNow()
    if not hasOpacity then return a0 end
    if modern then return unit((ask(P, "GetColorAlpha")), a0) end
    local bar = rawget(_G, "OpacitySliderFrame")
    local v = type(bar) == "table" and plain((ask(bar, "GetValue"))) or nil
    return v and unit(1 - v, a0) or a0
  end
  local function changed()
    if picking ~= me or not open then return end
    local r, g, b = ask(P, "GetColorRGB")
    r, g, b = plain(r), plain(g), plain(b)
    if not (r and g and b) then return end
    r, g, b = unit(r, 1), unit(g, 1), unit(b, 1)
    local a = alphaNow()
    if not moved then
      local far = math.max(math.abs(r - r0), math.abs(g - g0), math.abs(b - b0), math.abs(a - a0))
      if far < 0.003 then return end                       -- (under one step of 255: the picker's own rounding)
      moved = true
    end
    if opts.onChange then opts.onChange(r, g, b, a) end
  end
  local function cancelled()
    if picking ~= me then return end
    picking = nil
    if opts.onCancel then opts.onCancel() end
  end

  picking = me
  ask(P, "Hide")                                           -- (open for something else: it reads its fields as it shows)
  -- over our own dialogs and menus, and never off the screen
  ask(P, "SetFrameStrata", "FULLSCREEN_DIALOG")
  ask(P, "SetClampedToScreen", true)
  local ok
  if modern then
    ok = pcall(P.SetupColorPickerAndShow, P, { r = r0, g = g0, b = b0, opacity = a0, hasOpacity = hasOpacity,
      swatchFunc = changed, opacityFunc = changed, cancelFunc = cancelled })
  else
    ok = pcall(function()
      P.func, P.opacityFunc, P.cancelFunc = changed, changed, cancelled
      P.hasOpacity, P.opacity = hasOpacity, 1 - a0
      P.previousValues = { r0, g0, b0, 1 - a0 }
      P:SetColorRGB(r0, g0, b0)
      local show = rawget(_G, "ShowUIPanel")
      if type(show) == "function" then show(P) else P:Show() end
    end)
  end
  if not ok then
    picking = nil
    return false
  end
  ask(P, "Raise")
  open = true
  return true
end

-- the game's own HUD, by global name: what a new board should not land on
local HUD_FRAMES = { "PlayerFrame", "TargetFrame", "FocusFrame", "PetFrame", "PartyFrame", "CompactRaidFrameContainer",
  "MinimapCluster", "MainMenuBar", "MainActionBar", "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarRight",
  "MultiBarLeft", "StanceBar", "PetActionBar", "MicroMenu", "MicroButtonAndBagsBar", "BagsBar", "ChatFrame1",
  "ObjectiveTrackerFrame", "QuestWatchFrame", "WatchFrame", "BuffFrame", "DebuffFrame", "CastingBarFrame",
  "PlayerCastingBarFrame", "DurabilityFrame", "UIWidgetTopCenterContainerFrame" }
local HUD_MAX_SHARE = 0.6                -- a frame over more of the screen than this is a container, not an obstacle

--- Where the game's own HUD frames are: { { x, y, w, h, name = "PlayerFrame" }, ... } in UIParent units, the origin at
--- the top left of the screen, y growing downward. Left out: a frame this client lacks, a hidden one, one whose place
--- is not plain numbers, one with no size, one over more than 60 % of the screen.
function W.hudRects()
  local out = {}
  local ui = rawget(_G, "UIParent")
  if type(ui) ~= "table" then return out end
  local sw, sh, base = plain((ask(ui, "GetWidth"))), plain((ask(ui, "GetHeight"))), plain((ask(ui, "GetEffectiveScale")))
  if not (sw and sh and base) or sw <= 0 or sh <= 0 or base <= 0 then return out end
  for _, name in ipairs(HUD_FRAMES) do
    local f = rawget(_G, name)
    if type(f) == "table" then
      local shown = ask(f, "IsVisible")
      if not W.isSecret(shown) and shown then
        local left, bottom, w, h = ask(f, "GetRect")
        left, bottom, w, h = plain(left), plain(bottom), plain(w), plain(h)
        local scale = plain((ask(f, "GetEffectiveScale")))
        if left and bottom and w and h and scale and w > 0 and h > 0 and scale > 0 then
          local k = scale / base
          left, bottom, w, h = left * k, bottom * k, w * k, h * k
          if w * h <= HUD_MAX_SHARE * sw * sh then
            out[#out + 1] = { left, sh - bottom - h, w, h, name = name }
          end
        end
      end
    end
  end
  return out
end

--- Encode a table for /hc report: CBOR, then raw Deflate, then Base64 (as LibGranaryDB exports, verified in game).
function W.encodeReport(t)
  local cbor = C_EncodingUtil.SerializeCBOR(t)
  local z = C_EncodingUtil.CompressString(cbor, Enum.CompressionMethod.Deflate)
  return C_EncodingUtil.EncodeBase64(z), cbor
end
