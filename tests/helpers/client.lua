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
  RegisterEvent = function(self, e) self._events[e] = true; self._client.frames[self] = true end,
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
  -- (0.7.4-beta2) an edit box's focus is a flag; no script runs by itself (a spec calls OnTextChanged and the rest)
  SetFocus = function(self) self._focus = true end,
  ClearFocus = function(self) self._focus = false end,
  HasFocus = function(self) return self._focus or false end,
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
  -- the shared window's canvas scrolls (HC-69), and its list of tabs when it is longer than its room (0.7.2); the
  -- clamp insets are remembered (none since nothing hangs outside the frame)
  SetVerticalScroll = function(self, v) self._vscroll = v end,
  EnableMouseWheel = function(self, v) self._wheel = v and true or false end,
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

-- (0.7.4-beta2, HC-119) Items. A spec fills the client's tables; empty, every call answers as it always did:
--   client.items[2589] = { name = "Linen Cloth", icon = 132889, quality = 1, loaded = true }
--   client.unknownItems[id] = true      an id the game does not know
--   client.requested[id]                set by C_Item.RequestLoadItemDataByID; client:loadItem(id) loads it
--   client.bags[0] = { { id = 2589, count = 12 }, false }      false: an empty slot
--   client.equipped[16] = id            worn, by slot
--   client.cursor = { "item", id, link }      held; ClearCursor() empties it and counts in client.cursorCleared
--   client.chatWindow = {}              a chat box is open
--   client.splitHidden                  how often the stack split popup was told to hide

--- An item's link, as the game writes one.
function C.link(client, id)
  local item = client.items[id]
  return ("|cffffffff|Hitem:%d::::::::60:::::|h[%s]|h|r"):format(id, item and item.name or "Item " .. id)
end

--- A Shift-click on an item anywhere, as the hooks see it (env:callHook): the game's link function, and with `both`
--- its older name too, in the same instant.
function C.shiftClick(env, link, both)
  env:callHook("ChatFrameUtil.InsertLink", link)
  if both then env:callHook("ChatEdit_InsertLink", link) end
end

-- the id a call means: a number, or the one in a link (nil for a name)
local function askedId(x)
  if type(x) == "number" then return x end
  if type(x) == "string" then return tonumber(x:match("item:(%d+)")) end
  return nil
end

local function installItems(client)
  local G = _G
  client.items, client.unknownItems, client.requested, client.bags, client.equipped = {}, {}, {}, {}, {}
  client.cursor, client.cursorCleared, client.chatWindow, client.splitHidden = nil, 0, nil, nil
  function client:loadItem(id) self.items[id].loaded = true end

  -- the loaded item with exactly this name
  local function named(x)
    if type(x) ~= "string" then return nil end
    for id, item in pairs(client.items) do if item.loaded and item.name == x then return id end end
    return nil
  end
  local function info(x)
    local id = askedId(x) or named(x)
    local item = id and client.items[id]
    if not (item and item.loaded) then return nil end
    return item.name, C.link(client, id), item.quality, nil, nil, nil, nil, nil, nil, item.icon
  end
  local function instant(x)
    local id = askedId(x)
    if id == nil and type(x) == "string" then return named(x) end
    if id and client.unknownItems[id] then return nil end
    local item = id and client.items[id]
    if not item then return x, nil, nil, nil, nil, 7, 5 end
    return id, nil, nil, nil, item.icon, 7, 5
  end
  G.GetItemInfo, G.GetItemInfoInstant = info, instant
  G.C_Item = { GetItemInfo = info, GetItemInfoInstant = instant,
    RequestLoadItemDataByID = function(id) if id ~= nil then client.requested[id] = true end end }

  local function slotOf(bag, slot) return client.bags[bag] and client.bags[bag][slot] or nil end
  G.C_Container = {
    GetContainerNumSlots = function(bag) return client.bags[bag] and #client.bags[bag] or 0 end,
    GetContainerItemInfo = function(bag, slot)
      local s = slotOf(bag, slot)
      if not s then return nil end
      local item = client.items[s.id]
      return { itemID = s.id, stackCount = s.count, iconFileID = item and item.icon }
    end,
    GetContainerItemID = function(bag, slot) local s = slotOf(bag, slot); return s and s.id or nil end,
    GetContainerItemLink = function(bag, slot) local s = slotOf(bag, slot); return s and C.link(client, s.id) or nil end,
  }
  G.GetInventoryItemID = function(unit, slot) return unit == "player" and client.equipped[slot] or nil end
  G.GetCursorInfo = function() if client.cursor then return unpack(client.cursor) end end
  G.ClearCursor = function() client.cursor = nil; client.cursorCleared = client.cursorCleared + 1 end

  -- there before any addon file loads: AceGUI hooks them as it does in game
  local function chatWindow() return client.chatWindow end
  G.ChatFrameUtil = { InsertLink = function() return false end, GetActiveWindow = chatWindow }
  G.ChatEdit_InsertLink = function() return false end
  G.ChatEdit_GetActiveWindow = chatWindow
  G.StackSplitFrame = {
    Hide = function() client.splitHidden = (client.splitHidden or 0) + 1 end,
    IsShown = function() return false end,
  }
end

--- Install fake globals; returns the client (with .missing: names of unknown globals that were read).
function C.install(env, opts)
  local client = { frames = {}, missing = {} }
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
    if name then G[name] = f end
    return f
  end
  if templates then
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
  installItems(client)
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
