-- A permissive fake client for load smoke tests: frames accept any method, unknown globals resolve to a stub and
-- are recorded. It proves files load and windows build without nil errors; it proves nothing about how they look.
local C = {}

local frameMethods = {
  -- anchors are remembered (the grip re-anchors by the top-left corner); none set reads as CENTER
  SetPoint = function(self, point, rel, relPoint, x, y)
    if type(rel) == "number" or rel == nil and relPoint == nil then rel, relPoint, x, y = nil, point, rel, relPoint end
    if type(relPoint) == "number" then relPoint, x, y = point, relPoint, x end
    self._points = self._points or {}
    self._points[#self._points + 1] = { point, rel, relPoint or point, x or 0, y or 0 }
  end,
  ClearAllPoints = function(self) self._points = {} end,
  GetPoint = function(self, i)
    local pt = self._points and self._points[i or 1]
    if not pt then return "CENTER", nil, "CENTER", 0, 0 end
    return pt[1], pt[2], pt[3], pt[4], pt[5]
  end,
  GetNumPoints = function(self) return self._points and #self._points or 1 end,
  GetLeft = function(self) return self._left or 100 end,
  GetTop = function(self) return self._top or 500 end,
  IsShown = function(self) return self._shown end,
  -- as in game: OnShow fires only when a hidden frame is shown (frames are created shown)
  Show = function(self) local was = self._shown; self._shown = true; local f = self._scripts.OnShow; if not was and f then f(self) end end,
  Hide = function(self) local was = self._shown; self._shown = false; local f = self._scripts.OnHide; if was and f then f(self) end end,
  SetScript = function(self, k, fn) self._scripts[k] = fn end,
  GetScript = function(self, k) return self._scripts[k] end,
  HookScript = function(self, k, fn) self._scripts[k] = fn end,
  CreateFontString = function(self) local r = C.frame(self._client); r._parent = self; return r end,
  CreateTexture = function(self) local r = C.frame(self._client); r._parent = self; return r end,
  -- (0.8.0) as the real client does, an event it doesn't have is an error (the profile's `lacks`)
  RegisterEvent = function(self, e)
    if self._client.lacks and self._client.lacks[e] then error("Attempt to register unknown event \"" .. tostring(e) .. "\"", 2) end
    self._events[e] = true; self._client.frames[self] = true
  end,
  UnregisterEvent = function(self, e) self._events[e] = nil end,
  IsEventRegistered = function(self, e) return self._events[e] end,
  GetVerticalScrollRange = function() return 0 end,
  -- sizes, scale and parent are remembered (window tests read them back); unset sizes read as before
  SetSize = function(self, w, h) self._w, self._h = w, h end,
  SetWidth = function(self, w) self._w = w end, SetHeight = function(self, h) self._h = h end,
  GetWidth = function(self) return self._w or 100 end, GetHeight = function(self) return self._h or 20 end,
  SetResizeBounds = function(self, ...) self._bounds = { ... } end,
  SetScale = function(self, s) self._scale = s end,
  GetScale = function(self) return self._scale or 1 end,
  SetParent = function(self, p) self._parent = p end,
  GetParent = function(self) return self._parent end,
  SetShown = function(self, v) if v then self:Show() else self:Hide() end end,
  GetText = function(self) return self._text end,
  SetText = function(self, t) self._text = t end,
  GetName = function(self) return self._name end,
  -- frame levels are remembered (the panel template puts its border and close button high, as in game)
  SetFrameLevel = function(self, l) self._level = l end,
  GetFrameLevel = function(self) return self._level or 1 end,
  SetFrameStrata = function(self, s) self._strata = s end,
  GetFrameStrata = function(self) return self._strata or "MEDIUM" end,
  -- mouse: boards are click-through unless edited (v2 M5)
  EnableMouse = function(self, v) self._mouse = v and true or false end,
  -- raise order: popups and windows come on top when clicked (DESIGN §17.5)
  SetToplevel = function(self, v) self._toplevel = v and true or false end,
  IsToplevel = function(self) return self._toplevel or false end,
  Raise = function(self) self._raised = (self._raised or 0) + 1 end,
  -- the shared window's canvas scrolls (HC-69); the clamp reaches over its tabs
  SetVerticalScroll = function(self, v) self._vscroll = v end,
  SetClampRectInsets = function(self, ...) self._clamp = { ... } end,
  IsMouseEnabled = function(self) return self._mouse or false end,
  -- keyboard: the game blocks both calls in combat (BugGrabber, 2026-12-06), so the window tests count them
  EnableKeyboard = function(self, v) self._keyboard = v and true or false; self._keyCalls = (self._keyCalls or 0) + 1 end,
  SetPropagateKeyboardInput = function(self, v)
    self._propagate = v and true or false
    self._keyCalls = (self._keyCalls or 0) + 1
  end,
  GetStringWidth = function() return 50 end,
  GetEffectiveScale = function() return 1 end,
  -- (0.5.0) the frame's type as created ("Button", "Frame"...): Widgets.RightMenu keeps a button's left click
  GetObjectType = function(self) return self._objType or "Frame" end,
}

function C.frame(client, name)
  local f = { _scripts = {}, _events = {}, _shown = true, _client = client, _name = name }
  return setmetatable(f, { __index = function(_, k)
    if frameMethods[k] then return frameMethods[k] end
    -- widget methods are PascalCase; anything else is an addon's own field, nil until set (as on real frames)
    if type(k) ~= "string" or not k:match("^%u") then return nil end
    -- unknown getters hand back a child object (GetNormalTexture, GetFontString, ...); everything else does nothing
    if type(k) == "string" and (k:match("^Get") or k:match("^Create")) then return function() return C.frame(client) end end
    return function() end
  end })
end

-- (0.8.0) The other clients, as far as Hard Counters' code can tell them apart. Not a model of those games: what
-- each lacks or answers differently among the calls the addons make. `lacks`: events whose RegisterEvent raises
-- (picked to exercise the path: the real lists come from /hc report's client line).
C.PROFILES = {
  forever = {},
  retail = { build = { "12.1.7", "71423", "", 120107 }, project = 1, class = { "Evoker", "EVOKER", 13 }, maxLevel = 90,
    lacks = { COMBAT_RATING_UPDATE = true } },
  era = { build = { "1.15.9", "71313", "", 11509 }, project = 2, maxLevel = 60, legacyFactions = true, noSideTabs = true,
    noSecrets = true,
    lacks = { PLAYER_INTERACTION_MANAGER_FRAME_SHOW = true, PLAYER_INTERACTION_MANAGER_FRAME_HIDE = true,
      COMBAT_RATING_UPDATE = true, UNIT_CLASSIFICATION_CHANGED = true } },
}

--- Install fake globals; returns the client (with .missing: names of unknown globals that were read).
--- opts.profile: "forever" (the default), "retail" or "era" (C.PROFILES).
function C.install(env, opts)
  local profile = C.PROFILES[opts and opts.profile or "forever"] or error("no client profile " .. tostring(opts.profile))
  local client = { frames = {}, missing = {}, lacks = profile.lacks, profile = opts and opts.profile or "forever" }
  local G = _G
  -- Blizzard templates the window host uses: their child frames exist, as in game (opts.templates = false: a
  -- client without them, for the fallback)
  local templates = not (opts and opts.templates == false)
  G.CreateFrame = function(kind, name, parent, template)
    local f = C.frame(client, name)
    f._objType = kind
    f._parent = parent
    f._template = template
    if templates and template == "ButtonFrameTemplate" then
      f.Inset, f.CloseButton, f.NineSlice = C.frame(client), C.frame(client), C.frame(client)
      f.NineSlice._level, f.CloseButton._level = 500, 510   -- the border art sits high above the frame
      f.PortraitContainer = { portrait = C.frame(client) }
      f.TitleContainer = { TitleText = C.frame(client) }
    end
    if templates and template == "PanelTabButtonTemplate" then
      f.Text, f.Left, f.Right = C.frame(client), C.frame(client), C.frame(client)
      f.Left._w, f.Right._w = 20, 20                    -- the side art, the tab's minimum width
    end
    -- Forever's side tab (HC-65): a Frame with an icon, SetChecked and a mouse-up handler, 55 square
    if template == "LargeSideTabButtonTemplate" and profile.noSideTabs then
      error("Couldn't find inherited node \"LargeSideTabButtonTemplate\"", 2)   -- (the Classic clients: no such template)
    end
    if templates and template == "LargeSideTabButtonTemplate" then
      f.Icon, f.SelectedTexture = C.frame(client), C.frame(client)
      f._w, f._h, f._mouse = 55, 55, true
      f.SetChecked = function(self, v) self._checked = v and true or false end
      f.SetCustomOnMouseUpHandler = function(self, fn) self._onUp = fn end
      f.SetFillToInterior = function(self, v) self._fill = v end
    end
    if name then G[name] = f end
    return f
  end
  if templates then
    G.PanelTemplates_SelectTab = function(tab) tab._selected = true end
    G.PanelTemplates_DeselectTab = function(tab) tab._selected = false end
    G.PanelTemplates_TabResize = function() end
    G.ButtonFrameTemplate_HidePortrait = function(f) f._portraitHidden = true end
  end
  G.Minimap = C.frame(client, "Minimap")
  G.GameTooltip = C.frame(client, "GameTooltip")  -- (AceGUI's tab group reads it while the Options tab draws, 0.4.0)
  G.UIParent = C.frame(client, "UIParent")
  G.UIParent._w, G.UIParent._h = 1920, 1080          -- the screen windows must fit on
  G.UISpecialFrames, G.StaticPopupDialogs, G.SlashCmdList = {}, {}, {}
  G.StaticPopup_Show = function() end
  G.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  G.UIErrorsFrame = { AddMessage = function() end }
  G.tinsert, G.tremove, G.wipe = table.insert, table.remove, function(t) for k in pairs(t) do t[k] = nil end return t end
  table.wipe = table.wipe or G.wipe   -- luacheck: ignore 142 143
  -- (WoW's table.wipe: AceConfigDialog draws the Options tab with it, 0.4.0)
  G.strsplit = function(sep, s) local out = {} for p in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = p end return unpack(out) end
  string.split = string.split or G.strsplit   -- luacheck: ignore 142 143
  -- (WoW's: sep:split(s) is strsplit(sep, s); AceConfigDialog's tabs)
  G.format, G.strfind, G.strsub, G.strlen = string.format, string.find, string.sub, string.len
  G.gsub, G.strlower, G.strupper = string.gsub, string.lower, string.upper
  G.IsShiftKeyDown = function() return false end
  G.GetLocale = function() return "enUS" end
  G.GetBuildInfo = function() return "1.60.1", "70938", "", 16001 end
  G.GameFontHighlightSmall, G.GameFontNormalSmall, G.ChatFontNormal = {}, {}, {}
  G.GetItemInfo = function() return nil end
  G.GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, 7, 5 end
  G.GetRealmName = function() return "Realm" end
  G.UnitName = function() return "Tester" end
  G.UnitClass = function() return "Mage", "MAGE", 8 end
  G.UnitRace = function() return "Human", "Human", 1 end
  G.UnitFactionGroup = function() return "Alliance" end
  G.UnitGUID = function() return env.guid end
  G.GetCurrentRegion = function() return 3 end
  G.IsInInstance = function() return false, "none" end
  G.InCombatLockdown = function() return false end
  G.UnitIsAFK = function() return false end
  G.GetInboxInvoiceInfo = function() return nil end
  G.Enum = { UIMapType = { Micro = 5, Orphan = 6 }, CompressionMethod = { Deflate = 0 } }
  G.C_Map = { GetBestMapForUnit = function() return 1429 end, GetMapInfo = function(id) return { mapID = id, name = "Map", mapType = 3, parentMapID = 0 } end }
  G.C_AddOns = { GetNumAddOns = function() return 0 end }
  G.C_EncodingUtil = { SerializeCBOR = function() return "cbor" end, CompressString = function(s) return s end, EncodeBase64 = function(s) return s end }
  G.C_DateAndTime = { GetSecondsUntilWeeklyReset = function() return 3600 end }
  G.C_Reputation = { GetNumFactions = function() return 0 end }
  G.C_Item = { GetItemInfo = function() return nil end, GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, 7, 5 end,
    RequestLoadItemDataByID = function() end }
  -- WoW's xpcall passes extra arguments to the function (PUC Lua 5.1's doesn't); Ace relies on it
  local xp = xpcall
  G.xpcall = function(f, h, ...)
    local n, args = select("#", ...), { ... }
    return xp(function() return f(unpack(args, 1, n)) end, h)
  end
  client.restoreXpcall = function() G.xpcall = xp end
  G.Settings = {
    RegisterCanvasLayoutCategory = function(_, name) return { ID = name } end,
    RegisterCanvasLayoutSubcategory = function(_, _, name) return { ID = name } end,
    RegisterAddOnCategory = function() end,
    GetCategory = function(id) return { ID = id } end,
  }
  G.GetMoney = function() return 1000 end
  G.UnitXP = function() return 0 end
  G.UnitXPMax = function() return 1000 end
  G.UnitLevel = function() return 20 end
  -- (0.8.0) the profile's client; every key set on every boot, so one boot's profile never leaks into the next
  local b = profile.build or { "1.60.1", "70938", "", 16001 }
  G.GetBuildInfo = function() return b[1], b[2], b[3], b[4] end
  G.WOW_PROJECT_ID = profile.project or 18
  G.WOW_PROJECT_MAINLINE, G.WOW_PROJECT_CLASSIC, G.WOW_PROJECT_CAMELOT = 1, 2, 18
  local c = profile.class or { "Mage", "MAGE", 8 }
  G.UnitClass = function() return c[1], c[2], c[3] end
  G.GetMaxPlayerLevel = function() return profile.maxLevel or 60 end
  G.GetNumFactions, G.GetFactionInfo, G.GetFactionInfoByID = nil, nil, nil
  if profile.legacyFactions then
    G.C_Reputation = nil
    local FACTIONS = { { "Alliance", true, false, 0, 469 }, { "Stormwind", false, false, 1500, 72 } }
    G.GetNumFactions = function() return #FACTIONS end
    G.GetFactionInfo = function(i)
      local f = FACTIONS[i]
      if not f then return nil end
      return f[1], "", 5, 0, 3000, f[4], false, true, f[2], false, f[3], false, false, f[5]
    end
    G.GetFactionInfoByID = function(id)
      for _, f in ipairs(FACTIONS) do if f[5] == id then return f[1], "", 5, 0, 3000, f[4] end end
      return nil
    end
  end
  if profile.noSecrets then G.issecretvalue, G.canaccessvalue = nil, nil end
  for _, k in ipairs({ "LOOT_ITEM_SELF", "LOOT_ITEM_SELF_MULTIPLE", "YOU_LOOT_MONEY", "LOOT_MONEY_SPLIT", "GOLD_AMOUNT",
    "SILVER_AMOUNT", "COPPER_AMOUNT", "COMBATLOG_XPGAIN_FIRSTPERSON", "COMBATLOG_XPGAIN_FIRSTPERSON_UNNAMED",
    "FACTION_STANDING_INCREASED" }) do G[k] = "%s %d" end
  client.restore = function() setmetatable(G, nil); client.restoreXpcall() end
  -- unknown globals read as nil (like an API this client lacks) and are recorded for review
  setmetatable(G, { __index = function(_, k)
    client.missing[k] = true
    return nil
  end })
  local _ = env
  return client
end

return C
