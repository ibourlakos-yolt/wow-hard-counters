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

--- (0.8.0) Which game this is. One zip loads on five clients (TOC `## Interface` lists them all):
---   "forever" WOW_PROJECT_CAMELOT (18)   "retail" WOW_PROJECT_MAINLINE (1)   "mists" WOW_PROJECT_MISTS_CLASSIC (19)
---   "tbc" WOW_PROJECT_BURNING_CRUSADE_CLASSIC (5)   "era" WOW_PROJECT_CLASSIC (2), else "other".
--- From WOW_PROJECT_ID against the named constants, else from the interface number. The rest of the code branches
--- on what exists, not on this: it picks game data (level tables, class lists) and words.
local PROJECTS = {
  { "WOW_PROJECT_CAMELOT", 18, "forever" }, { "WOW_PROJECT_MAINLINE", 1, "retail" },
  { "WOW_PROJECT_MISTS_CLASSIC", 19, "mists" }, { "WOW_PROJECT_BURNING_CRUSADE_CLASSIC", 5, "tbc" },
  { "WOW_PROJECT_CLASSIC", 2, "era" },
}
local clientWord
function W.client()
  if clientWord then return clientWord end
  local id = rawget(_G, "WOW_PROJECT_ID")
  if type(id) == "number" then
    for _, p in ipairs(PROJECTS) do
      local c = rawget(_G, p[1])
      if id == (type(c) == "number" and c or p[2]) then clientWord = p[3]; return clientWord end
    end
  end
  local ok, _, _, _, interface = pcall(GetBuildInfo)
  interface = ok and tonumber(interface) or 0
  if interface >= 100000 then clientWord = "retail"
  elseif interface >= 50000 and interface < 60000 then clientWord = "mists"
  elseif interface >= 20000 and interface < 30000 then clientWord = "tbc"
  elseif interface >= 16000 and interface < 20000 then clientWord = "forever"
  elseif interface >= 10000 and interface < 16000 then clientWord = "era"
  else clientWord = "other" end
  return clientWord
end
--- WOW_PROJECT_ID as the client gives it (a number), or nil.
function W.projectId()
  local id = rawget(_G, "WOW_PROJECT_ID")
  return type(id) == "number" and id or nil
end
--- (tests) forget the cached answer
function W.resetClient() clientWord = nil end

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

--- The item id for a typed item name, or nil. The game answers only for items it has seen (cached); unverified on
--- Forever (HC-47).
function W.itemIdByName(name)
  local I = rawget(_G, "C_Item")
  local get = (type(I) == "table" and I.GetItemInfoInstant) or rawget(_G, "GetItemInfoInstant")
  if not (get and type(name) == "string" and name ~= "") then return nil end
  local ok, id = pcall(get, name)
  if not ok or W.isSecret(id) or type(id) ~= "number" or id <= 0 then return nil end
  return id
end

--- Put what the cursor carries back where it came from.
function W.clearCursor()
  if ClearCursor then ClearCursor() end
end

--- The factions the reputation panel lists, in its order: { { id = factionID, name = text, group = header name or
--- nil }, ... }. Factions under a collapsed header aren't listed by the game (expanding it would change the
--- player's panel: we don't). Empty when the client has no such API.
--- (0.8.0) the faction list from the old globals (GetNumFactions, GetFactionInfo: name, ..., isHeader 9th,
--- hasRep 11th, factionID 14th), for the clients without C_Reputation.GetFactionDataByIndex.
local function legacyFactions(out)
  local num, info = rawget(_G, "GetNumFactions"), rawget(_G, "GetFactionInfo")
  if type(num) ~= "function" or type(info) ~= "function" then return out end
  local ok, n = pcall(num)
  if not ok or W.isSecret(n) or type(n) ~= "number" then return out end
  local group
  for i = 1, n do
    local okI, name, _, _, _, _, _, _, _, isHeader, _, hasRep, _, _, id = pcall(info, i)
    if okI and type(name) == "string" and name ~= "" then
      if isHeader then group = name end
      if (not isHeader or hasRep) and type(id) == "number" and id > 0 then
        out[#out + 1] = { id = id, name = name, group = group }
      end
    end
  end
  return out
end

function W.factions()
  local out = {}
  local R = rawget(_G, "C_Reputation")
  if not (type(R) == "table" and R.GetNumFactions and R.GetFactionDataByIndex) then return legacyFactions(out) end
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
--- Empty when the client has no such API (0.8.0: the Classic clients' old GetSkillLineInfo gives no skill line id,
--- and Retail has no skill panel: there the skill readings stay blank). A line and its child are one line (2026-12-17): Forever lists a profession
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
  local S = rawget(_G, "C_SkillInfo")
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
  local A = rawget(_G, "C_AddOns")
  local num = (type(A) == "table" and A.GetNumAddOns) or rawget(_G, "GetNumAddOns")
  local info = (type(A) == "table" and A.GetAddOnInfo) or rawget(_G, "GetAddOnInfo")
  local isLoaded = (type(A) == "table" and A.IsAddOnLoaded) or rawget(_G, "IsAddOnLoaded")
  if type(num) ~= "function" or type(info) ~= "function" or type(isLoaded) ~= "function" then return out end
  local okN, n = pcall(num)
  if not okN or type(n) ~= "number" then return out end
  for i = 1, n do
    local ok, name = pcall(info, i)
    local okL, loaded = pcall(isLoaded, i)
    if ok and type(name) == "string" and okL and loaded then out[#out + 1] = name end
  end
  return out
end

--- (0.8.0) Can this client encode a report? (C_EncodingUtil: every live client since 2026, per warcraft.wiki.gg)
function W.canEncode()
  local E = rawget(_G, "C_EncodingUtil")
  return type(E) == "table" and type(E.SerializeCBOR) == "function" and type(E.CompressString) == "function"
    and type(E.EncodeBase64) == "function" and type(Enum) == "table" and type(Enum.CompressionMethod) == "table"
end

--- Encode a table for /hc report: CBOR, then raw Deflate, then Base64 (as LibGranaryDB exports, verified in game).
--- nil where the client can't (W.canEncode).
function W.encodeReport(t)
  if not W.canEncode() then return nil end
  local cbor = C_EncodingUtil.SerializeCBOR(t)
  local z = C_EncodingUtil.CompressString(cbor, Enum.CompressionMethod.Deflate)
  return C_EncodingUtil.EncodeBase64(z), cbor
end
