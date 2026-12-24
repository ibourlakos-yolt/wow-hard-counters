-- Windows: every Hard Counters window, and any pack's, through one host (DESIGN §7.1). A window is a tab of the
-- shared "Hard Counters" frame, always: there is no pop-out (user, 2026-11-15, after popping every tab out left an
-- empty frame with no way back). Only a window that says dockable = false (a HUD, a popup) gets a frame of its own.
-- Hard Counters owns the chrome, so every window gets the same: Blizzard's panel frame (border, title, close,
-- inset), drag to move, Escape, BlizzMove (Ctrl+mouse wheel scales), raise on click, and its position and scale
-- saved under settings.windows[id]. The shared frame is not resizable and keeps one size for every tab (user,
-- 2026-11-23): its design size (DESIGN §17.2), wider only for a tab whose minimum width needs it, capped at the
-- screen; a tab taller than it scrolls. The tabs are one labelled list inside the frame's left edge, the "rail"
-- (2026-12-24, the user: "i agree with your plan"; DESIGN §25): what you do at the top, the packs' windows under a
-- caption, the rest at the foot. Until 0.7.1 they were two strips, icons down the right edge and a row along the
-- bottom. A frame of its own keeps a resize grip and its saved size. A HUD window (chrome = "hud") gets a plain dark
-- frame instead.
--
-- Content never shows or hides itself: the host shows the content frame exactly while the window is on screen and
-- calls def.onShow / def.onHide on those changes, so a refresh ticker can follow them.
local ADDON, ns = ...

local HC, L, Wd = ns.HC, ns.L, ns.Widgets
local floor, max, min = math.floor, math.max, math.min
local format = string.format

local MAIN, MAIN_NAME = "_main", "HardCountersMain"
local MAX_W, MAX_H = 1600, 1200
-- The shared frame's design size (DESIGN §17.2, settled with the browser layout, HC-69): 780 wide for the browser,
-- 640 high so Character Stats (a 566-high body: every stat row) fits without scrolling. A tab taller than that scrolls; a wider one widens the panel.
-- (0.5.0, the user: the window and its text "should grow about 5-15%") 820 x 660, drawn at MAIN_SCALE by default:
-- about 13% wider and 11% taller on screen, every font 8% bigger, and 40 x 20 more room inside for details.
-- (0.7.2) The width is without the list of tabs, which adds its own: every tab keeps the 802 x 588 it had.
local MAIN_W, MAIN_H = 820, 660
local MAIN_SCALE = 1.08
-- The band the list of tabs sits on, left of the inset: with labels, with icons only, and the air around the list
local RAIL_W, RAIL_ICON_W, RAIL_PAD = 150, 44, 2
-- (without the kit, the plain column's: a button's height at most and at least, the air between two groups)
local PLAIN_H, PLAIN_MIN, PLAIN_GAP = 22, 8, 8
local SB_W = 12
-- Tab labels (DESIGN §17.2, §25): the player's choice for the list of tabs; "icon" is the narrow one
local LABEL_MODES = { both = true, title = true, icon = true }
-- The addon's own icon (tools/draw-icon.py; same path as ## IconTexture): minimap button, compartment, Broker, portrait.
local ICON = "Interface\\AddOns\\HardCounters\\Media\\Icon"
ns.ICON = ICON

-- Blizzard panel chrome (ButtonFrameTemplate): title bar 24, the "attic" under it down to 60 when there's a
-- portrait; the inset sits 4 / 6 / 4 inside the border; content gets 4 more inside the inset.
local PANEL_TOP, PANEL_TOP_PORTRAIT = 24, 60
local INSET_L, INSET_R, INSET_B, PAD = 4, 6, 4, 4
-- the plain chrome (HUD windows, and the fallback if the template is missing)
local FLAT_TITLE, HEADER_H = 26, 26

local defs, order = {}, {}
local packIds = {}     -- id -> true: a pack's window (registered through the public API): under From your packs
local entries = {}     -- id -> { content, host, body (current parent), visible }
local main
local Win = {}
ns.Windows = Win

local function safe(fn, ...)
  if not fn then return end
  local ok, err = pcall(fn, ...)
  if not ok and ns.Error then ns.Error(err) end
end

local function G(name) return rawget(_G, name) end
local function widget(v) return type(v) == "table" end
--- obj:method(...) if the client has it; true when it ran.
local function try(obj, method, ...)
  local fn = widget(obj) and obj[method]
  if type(fn) ~= "function" then return false end
  return (pcall(fn, obj, ...))
end

local function conf(id) return Wd.Conf(id, defs[id] and defs[id].migrate) end
local function canDock(id) return defs[id] and defs[id].dockable ~= false end

--- A tab of the shared frame: every window but those with dockable = false. def.docked and a saved
--- settings.windows[id].docked (from before 2026-11-15) are ignored.
local function isDocked(id) return canDock(id) and true or false end

local function bodyMin(id)
  local def = defs[id]
  if def.minSize then
    local w, h = def.minSize()
    return w or 200, h or 100
  end
  return def.minWidth or 200, def.minHeight or 100
end

local function fixedHeight(id)
  local def = defs[id]
  return def.fixedHeight and def.fixedHeight() or nil
end

local function clamp(v, lo, hi) return min(max(v, lo), hi) end

local function setEscape(name, on)
  for i = #UISpecialFrames, 1, -1 do
    if UISpecialFrames[i] == name then table.remove(UISpecialFrames, i) end
  end
  if on then tinsert(UISpecialFrames, name) end
end

local function dockedIds()
  local out = {}
  for _, id in ipairs(order) do if isDocked(id) then out[#out + 1] = id end end
  return out
end

-- (2026-12-24, the user: "i agree with your plan") The tabs are one list, grouped by what the player does and not by
-- who wrote the window: Hard Counters' own at the top (def.group = "top", what a def without one means) and at the
-- foot ("foot"), each by def.order; the packs' windows between them, in load order; Diagnostics at the foot, after
-- everything. def.rail = false on one of Hard Counters' own: a tab with no row (What's new: the Help menu, the
-- Overview's top line and /hc news open it).
local GROUP_ORDER = { "top", "packs", "foot" }

local function isDiag(id) return id:match("^hcdiag:") ~= nil end

--- The group a tab's row is in and its place there; nil for a tab with no row.
local function rowPlace(id)
  if isDiag(id) then return "foot", math.huge end
  if packIds[id] then return "packs", 0 end
  local def = defs[id]
  if def.rail == false then return nil end
  return def.group == "foot" and "foot" or "top", type(def.order) == "number" and def.order or 100
end

local function byPlace(a, b)
  if a.place ~= b.place then return a.place < b.place end
  return a.i < b.i
end

--- The list of tabs: the one place that decides its groups and their order. { { ids, caption, foot }, ... }, the empty
--- ones left out. The kit's rail and the plain column both draw from it.
local function tabGroups()
  local by = { top = {}, packs = {}, foot = {} }
  for i, id in ipairs(order) do
    local group, place
    if isDocked(id) then group, place = rowPlace(id) end
    if group then
      local list = by[group]
      list[#list + 1] = { id = id, place = place, i = i }
    end
  end
  local out = {}
  for _, key in ipairs(GROUP_ORDER) do
    local list = by[key]
    if #list > 0 then
      table.sort(list, byPlace)
      local ids = {}
      for i, e in ipairs(list) do ids[i] = e.id end
      out[#out + 1] = { ids = ids, foot = key == "foot", caption = key == "packs" and L["FROM YOUR PACKS"] or nil }
    end
  end
  return out
end

--- The packs' windows only (Diagnostics last): what the tutorial and the Guide call the packs' tabs.
local function packWindowIds()
  local out, last = {}, {}
  for _, id in ipairs(order) do
    if packIds[id] and isDocked(id) then
      local list = isDiag(id) and last or out
      list[#list + 1] = id
    end
  end
  for _, id in ipairs(last) do out[#out + 1] = id end
  return out
end

--- The tab a first opening shows: Boards, where the tutorial ends, though Overview is the first row; else that row.
local function firstTab(groups)
  if isDocked("boards") then return "boards" end
  return groups[1] and groups[1].ids[1] or dockedIds()[1]
end

---------------------------------------------------------------------------
-- Visibility: content is shown exactly while its window is on screen
---------------------------------------------------------------------------

local function wantVisible(id)
  local e = entries[id]
  if not (e and e.content) then return false end
  if isDocked(id) then
    return (main and main:IsShown() and conf(MAIN).selected == id) and true or false
  end
  return (e.host and e.host:IsShown()) and true or false
end

-- (2026-12-18) How long a tab takes to open, for Diagnostics (the user: "when i am switching to parchment based
-- panels there's a noticeable delay"; the test client showed 1 to 5 ms of our code, so the game has to say).
-- build: the tab's first drawing, once per load. show: its onShow. frame: the longer of the two frames after it,
-- where the game lays text out and draws it: time that is in none of our functions. Nothing is timed, and no frame
-- is made, unless a listener is set (Diagnostics: HardCounters._diag.OnTabOpened).
local tabTimer                -- fn(id, buildMs, showMs, frameMs)
local stopwatch               -- a frame whose OnUpdate runs for the two frames after a tab opens
local function clock()
  local f = ns.wow.ms
  return type(f) == "function" and f() or 0
end

local function timeOpening(id, e, showMs)
  local buildMs = e.buildMs or 0
  e.buildMs = nil
  stopwatch = stopwatch or CreateFrame("Frame")
  local frames, worst = 0, 0
  stopwatch:SetScript("OnUpdate", function(self, dt)
    frames = frames + 1
    worst = max(worst, (tonumber(dt) or 0) * 1000)
    if frames < 2 then return end
    self:SetScript("OnUpdate", nil)
    if tabTimer then pcall(tabTimer, id, buildMs, showMs, worst) end
  end)
end

--- Diagnostics' listener for tab openings: fn(id, buildMs, showMs, frameMs), or nil to stop timing.
function Win.SetTabTimer(fn) tabTimer = type(fn) == "function" and fn or nil end
function Win.Stopwatch() return stopwatch end                       -- (tests)

local function sync(id)
  local e = entries[id]
  if not (e and e.content) then return end
  local v = wantVisible(id)
  if v == (e.visible or false) then return end
  e.visible = v
  if v then
    e.content:Show()
    local t0 = tabTimer and clock()
    safe(defs[id].onShow, e.content)
    if t0 then timeOpening(id, e, clock() - t0) end
  else
    e.content:Hide()
    safe(defs[id].onHide, e.content)
  end
end

local attach   -- below; the shared frame's selected tab may not be built yet (it lands on a tab never opened)
local refreshHeader, refreshHelpButtons

local function syncAll()
  local sel = main and main:IsShown() and conf(MAIN).selected
  if sel and defs[sel] and isDocked(sel) then attach(sel) end
  for _, id in ipairs(order) do sync(id) end
  if refreshHeader then refreshHeader() end
end

---------------------------------------------------------------------------
-- Hosts: a frame with chrome and a body that content is parented to.
-- host.padW / host.padH: what the chrome adds around the body; saved sizes are the body's.
---------------------------------------------------------------------------

--- Blizzard's panel frame, or nil if this client lacks the template.
local function panelFrame(name)
  local ok, f = pcall(CreateFrame, "Frame", name, UIParent, "ButtonFrameTemplate")
  if ok and widget(f) and widget(f.Inset) and widget(f.CloseButton) then return f end
  if ok and widget(f) then f:Hide() end
  return nil
end

local function setTitle(f, text)
  f.hcTitleText = text                           -- (what it says, for tests)
  if try(f, "SetTitle", text) then return end
  local tc = f.TitleContainer
  local t = (widget(tc) and tc.TitleText) or f.TitleText
  if widget(t) then t:SetText(text) end
end

local function setPortrait(f, show)
  if show then
    if try(f, "SetPortraitToAsset", ICON) then return true end
    local pc = f.PortraitContainer
    local p = (widget(pc) and pc.portrait) or f.portrait
    if widget(p) and try(p, "SetTexture", ICON) then return true end
  end
  local hide = G("ButtonFrameTemplate_HidePortrait")
  if type(hide) == "function" then pcall(hide, f) end
  return false
end

--- Where the body starts: `left` further in than the chrome alone puts it (the band of the shared frame's list of
--- tabs). f.padW follows, so sizes stay the body's.
local function placeBody(f, left)
  if f.panel then
    f.Inset:ClearAllPoints()
    f.Inset:SetPoint("TOPLEFT", INSET_L + left, -f.chromeT)
    f.Inset:SetPoint("BOTTOMRIGHT", -INSET_R, INSET_B)
  else
    f.body:ClearAllPoints()
    f.body:SetPoint("TOPLEFT", left, -f.chromeT)
    f.body:SetPoint("BOTTOMRIGHT", 0, 0)
  end
  f.padW = f.chromeW + left
end

--- opts = { title, portrait, hud, header, strata, fixedSize (no grip: layout alone sizes it), onSized(host) }.
--- host.chromeT, host.chromeW: what the chrome takes over the body, and at its two sides together.
local function newHost(name, key, opts)
  local f = not opts.hud and panelFrame(name)
  local top
  if f then
    f.panel = true
    f.close = f.CloseButton
    local portrait = setPortrait(f, opts.portrait)
    setTitle(f, opts.title or "")
    top = portrait and PANEL_TOP_PORTRAIT or PANEL_TOP
    if opts.header and not portrait then top = top + HEADER_H end
    f.chromeT, f.chromeW, f.padH = top, INSET_L + INSET_R + 2 * PAD, top + INSET_B + 2 * PAD
    f.body = CreateFrame("Frame", nil, f)
    f.body:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", PAD, -PAD)
    f.body:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -PAD, PAD)
    placeBody(f, 0)
    f.headerY = -(PANEL_TOP + 6)
  else
    f = CreateFrame("Frame", name, UIParent)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.05, 0.05, 0.07, 0.92)
    f.bg = bg
    top = opts.hud and 0 or FLAT_TITLE
    if opts.title and not opts.hud then
      f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
      f.title:SetPoint("TOPLEFT", 10, -8)
      f.title:SetText(opts.title)
    end
    if opts.header then top = top + HEADER_H end
    f.chromeT, f.chromeW, f.padH = top, 0, top
    f.body = CreateFrame("Frame", nil, f)
    placeBody(f, 0)
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetPoint("TOPRIGHT", 2, 2)
    f.headerY = -(FLAT_TITLE + 3)
  end
  f:Hide()
  f:SetFrameStrata(opts.strata or "MEDIUM")
  f:SetToplevel(true)                 -- a click raises it above our other windows (no row highlight on top)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetClampedToScreen(true)
  f:SetScript("OnDragStart", function(self) if not conf(key).locked then self:StartMoving() end end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    Wd.PinTopLeft(self)
    conf(key).pos = Wd.SavedPoint(self)
  end)
  -- above any content parented to the body, and never below the template's own levels: Blizzard's panel draws its
  -- border (NineSlice) high above the frame, and a close button lowered to the body's level vanished under the
  -- border art (run 3 screenshot, 2026-11-15: no close button on any window)
  local lvl = f.body:GetFrameLevel() + 20
  if f.panel then
    local border = widget(f.NineSlice) and f.NineSlice:GetFrameLevel() or 0
    lvl = max(lvl, f.close:GetFrameLevel(), border + 1)
  end
  f.close:SetFrameLevel(lvl)
  if opts.fixedSize then
    try(f, "SetResizable", false)
  else
    Wd.Grip(f, function() return not conf(key).locked end, opts.onSized, f.panel and 6 or 2)
    f.grip:SetFrameLevel(lvl)
  end
  Wd.PlaceAt(f, conf(key).pos)
  f:SetScale(conf(key).scale or (key == MAIN and MAIN_SCALE) or 1)
  f:SetScript("OnShow", function(self)
    self:Raise()
    syncAll()
  end)
  f:SetScript("OnHide", function(self)
    conf(key).scale = self:GetScale()      -- BlizzMove may have scaled it
    syncAll()
  end)
  Wd.BlizzMove(f, name)
  return f
end

--- After the grip: the body's size and the top-left point.
local function savedSize(key, fixed)
  return function(self)
    local c = conf(key)
    c.width = floor(self:GetWidth() - self.padW + 0.5)
    if not fixed or not fixed() then c.height = floor(self:GetHeight() - self.padH + 0.5) end
    c.pos = Wd.SavedPoint(self)
  end
end

--- The largest content that fits on screen in host h (its scale shrinks or grows the room), never below the minimum.
--- A size saved before the grip fix could be bigger than the screen (1333×1151, 2026-11-15).
local function screenMax(h, maxW, maxH, mw, mh)
  local s = h:GetScale()
  if type(s) ~= "number" or s <= 0 then s = 1 end
  local roomW = floor(UIParent:GetWidth() / s) - h.padW
  local roomH = floor(UIParent:GetHeight() / s) - h.padH
  return max(min(maxW, roomW), mw), max(min(maxH, roomH), mh)
end

local function layoutStandalone(id)
  local e = entries[id]
  local h = e and e.host
  if not h then return end
  local def, c = defs[id], conf(id)
  local mw, mh = bodyMin(id)
  local maxW, maxH = screenMax(h, def.maxWidth or MAX_W, def.maxHeight or MAX_H, mw, mh)
  local fh = fixedHeight(id)
  local pw, ph = h.padW, h.padH
  if fh then
    Wd.SetResizeBounds(h, mw + pw, fh + ph, maxW + pw, fh + ph)
  else
    Wd.SetResizeBounds(h, mw + pw, mh + ph, maxW + pw, maxH + ph)
  end
  if h.sizing then return end          -- the grip is held: the mouse decides the size
  local w = clamp(c.width or def.width or mw, mw, maxW)
  local bh = fh or clamp(c.height or def.height or mh, mh, maxH)
  h:SetSize(w + pw, bh + ph)
end

local function ensureHost(id)
  local e = entries[id]
  if e.host then return e.host end
  local def = defs[id]
  local name = def.frameName or ("HardCountersWindow_" .. id:gsub("[^%w]", "_"))
  local hud = def.chrome == "hud" or def.titleBar == false
  local h = newHost(name, id, {
    title = def.title, hud = hud, strata = def.strata,
    onSized = savedSize(id, function() return fixedHeight(id) end),
  })
  h.close:SetScript("OnClick", function() Win.Show(id, false); safe(def.onClose) end)
  setEscape(name, def.escape ~= false)
  e.host = h
  layoutStandalone(id)
  return h
end

---------------------------------------------------------------------------
-- The shared frame (DESIGN §17.2, §25): the list of tabs inside its left edge (tabGroups, labelled as the player
-- chose), a header row (the open tab's one line, Help; a button per window that asks for one, def.mainButton), and a
-- body that scrolls a tab taller than the panel. The list stands on the frame's own dark band, left of the inset: the
-- frame is wider by it and no tab loses room, and nothing hangs outside the frame, so its own rect is what the screen
-- clamps.
---------------------------------------------------------------------------

local function labelMode()
  local m = ns.settings and ns.settings.tabLabels
  return LABEL_MODES[m] and m or "both"
end

--- The band's width: narrow with icons only (the plain column has no icons: always wide).
local function railWidth()
  return main.rail and labelMode() == "icon" and RAIL_ICON_W or RAIL_W
end

--- The band left of the body and the list on it: the kit's rail (main.rail), or the plain column's buttons
--- (main.plain, filled by drawPlain) on a client that never read Kit.lua.
local function buildRail()
  local K = ns.Kit
  main.band = CreateFrame("Frame", nil, main)
  main.band:SetPoint("TOPLEFT", main, "TOPLEFT", main.panel and INSET_L or 0, -main.chromeT)
  if not K then main.plain = {}; return end
  main.rail = K.Rail(main.band, { ground = "leather", width = RAIL_W - 2 * RAIL_PAD, narrow = RAIL_ICON_W - 2 * RAIL_PAD,
    onPick = function(id) Win.Show(id, true) end, onMenu = function(id, row) Win.TabMenu(row, id) end })
  main.rail:SetPoint("TOPLEFT", main.band, "TOPLEFT", RAIL_PAD, -RAIL_PAD)
end

local rowTips = {}             -- id -> the tooltip of its row (made once: the list is drawn at every opening)

local function rowTip(id)
  local tip = rowTips[id]
  if not tip then
    tip = function()
      local def = defs[id]
      return { title = def.title or id, kind = L["Tab"], text = type(def.about) == "string" and L[def.about] or nil,
        click = L["Click: open it. Right-click: its menu."], anchor = "ANCHOR_RIGHT" }
    end
    rowTips[id] = tip
  end
  return tip
end

--- A row's icon as the player's Tab labels ask: none with titles only; a tab without one has its title alone, and
--- wears the addon's icon where there are icons only.
local function rowIcon(def, mode)
  if mode == "title" then return nil end
  return def.icon or (mode == "icon" and ICON) or nil
end

local function drawRail(groups, selected)
  local mode, out = labelMode(), {}
  for g, group in ipairs(groups) do
    local items = {}
    for i, id in ipairs(group.ids) do
      local def = defs[id]
      items[i] = { id = id, label = def.title or id, icon = rowIcon(def, mode), tip = rowTip(id) }
    end
    out[g] = { caption = group.caption, foot = group.foot, items = items }
  end
  main.rail:SetGroups(out)
  main.rail:Select(selected)
  -- (the window opens again on the tab it had: its row is in view, wherever the list was scrolled to before)
  if selected and not main:IsShown() then main.rail:Reveal(selected) end
end

--- The same list without the kit (a /reload into this version from before 0.7: the game reads the list of an addon's
--- files only when it starts): text buttons one under the other, closer together when there are many, so that every
--- tab can be reached and says "quit the game fully" in its own place.
local function drawPlain(groups, selected)
  local count = 0
  for _, group in ipairs(groups) do count = count + #group.ids end
  local room = (main.railH or 0) - PLAIN_GAP * max(#groups - 1, 0)
  local step = clamp(floor(room / max(count, 1)), PLAIN_MIN, PLAIN_H)
  local n, y = 0, 0
  for g, group in ipairs(groups) do
    if g > 1 then y = y + PLAIN_GAP end
    for _, id in ipairs(group.ids) do
      n = n + 1
      local b = main.plain[n]
      if not b then
        b = Wd.Button(main.band, "", RAIL_W - 2 * RAIL_PAD, function(self) Win.Show(self.hcId, true) end)
        Wd.RightMenu(b, function(self) return Win.TabMenuItems(self.hcId) end)
        main.plain[n] = b
      end
      b.hcId, b.hcSelected = id, id == selected
      b:SetText(defs[id].title or id)
      b:SetEnabled(id ~= selected)
      b:SetHeight(step)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", main.band, "TOPLEFT", RAIL_PAD, -(RAIL_PAD + y))
      b:Show()
      y = y + step
    end
  end
  for i = n + 1, #main.plain do main.plain[i]:Hide() end
end

--- Draw the list of tabs as things are now, the open one filled (none for a tab with no row).
local function drawTabs(groups)
  groups = groups or tabGroups()
  local sel = conf(MAIN).selected
  if main.rail then drawRail(groups, sel) else drawPlain(groups, sel) end
end

--- Give the band the width its labels ask for, and start the body after it. The frame's top left stays where it is
--- when that changes: the frame grows or shrinks on its right (layoutMain sizes it next).
local function fitRail()
  local w = railWidth()
  if main.railW == w then return end
  if main.railW then                                      -- (not at its first drawing: the frame is placed already)
    Wd.PinTopLeft(main)
    conf(MAIN).pos = Wd.SavedPoint(main)
  end
  main.railW = w
  placeBody(main, w)
  main.band:SetWidth(w)
  if main.rail then main.rail:SetCompact(w == RAIL_ICON_W) end
end

local function setScroll(off)
  off = clamp(floor((off or 0) + 0.5), 0, main.scrollMax or 0)
  main.scrollOff = off
  try(main.scroll, "SetVerticalScroll", off)
  main.scrollBar:SetOffset(off)
end

--- The selected tab's canvas: the body's size, or taller with a scroll bar when its minimum height needs more.
local function layoutCanvas()
  local sel = conf(MAIN).selected
  local bw, bh = main.bodyW or 0, main.bodyH or 0
  local mh = 0
  if sel and defs[sel] and isDocked(sel) then mh = select(2, bodyMin(sel)) end
  local over = max(0, floor(mh - bh + 0.5))
  main.scrollMax = over
  main.scroll:ClearAllPoints()
  main.scroll:SetPoint("TOPLEFT", main.body, "TOPLEFT", 0, 0)
  main.scroll:SetPoint("BOTTOMRIGHT", main.body, "BOTTOMRIGHT", over > 0 and -(SB_W + 4) or 0, 0)
  main.canvas:SetSize(max(bw - (over > 0 and SB_W + 4 or 0), 1), max(bh, mh))
  -- (0.6.0-alpha2) the canvas just changed size under the scroll frame: have it measure its child again, where the
  -- client still has the call (a stale child rect is the classic reason for content cut short on a first show)
  try(main.scroll, "UpdateScrollChildRect")
  main.scrollBar:SetRange(over)
  try(main.scroll, "EnableMouseWheel", over > 0)
  setScroll(min(main.scrollOff or 0, over))
end

--- Not resizable, and one size whatever the tab (user, 2026-11-23: one panel, visually consistent): the design
--- size, wider only when a tab's minimum width needs it (width never scrolls), capped at the screen. A tab taller
--- than the body scrolls inside it. The list of tabs is on top of that width (main.padW has it in).
local function layoutMain()
  if not main then return end
  fitRail()
  local sel = conf(MAIN).selected
  local w, h = MAIN_W - main.chromeW, MAIN_H - main.padH
  for _, id in ipairs(dockedIds()) do w = max(w, (bodyMin(id))) end
  local pw, ph = main.padW, main.padH
  w, h = screenMax(main, w, h, 0, 0)
  -- Escape closes the frame unless its tab is a window that stays up
  setEscape(MAIN_NAME, not (sel and defs[sel] and defs[sel].escape == false))
  Wd.SetResizeBounds(main, w + pw, h + ph, w + pw, h + ph)
  main:SetSize(w + pw, h + ph)
  main.bodyW, main.bodyH = w, h
  -- the list is as tall as the band: from under the header row to the bottom
  local bandH = h + ph - main.chromeT - (main.panel and INSET_B or 0)
  if main.railH ~= bandH - 2 * RAIL_PAD then
    main.railH = bandH - 2 * RAIL_PAD
    main.band:SetHeight(bandH)
    if main.rail then
      main.rail:SetHeight(main.railH)
      main.rail:Layout()
    else
      drawTabs()
    end
  end
  layoutCanvas()
end

--- The list of tabs, the header's line and the frame's title follow the open tab, the registered windows and the
--- player's Tab labels. Called at every opening; calling it again changes nothing.
local function refreshTabs()
  if not main then return end
  local c = conf(MAIN)
  local groups = tabGroups()
  if not (c.selected and isDocked(c.selected)) then c.selected = firstTab(groups) end
  if main.railW ~= railWidth() then layoutMain() end      -- (icons only, or no longer: the frame's width changes)
  drawTabs(groups)
  refreshHelpButtons()
  main.empty:SetShown(#dockedIds() == 0)
  -- the title says which tab is open: it is all that does on one with no row (What's new)
  local sel = defs[c.selected]
  setTitle(main, sel and sel.title and format("%s: %s", L["Hard Counters"], sel.title) or L["Hard Counters"])
end

--- The open tab's name for the header (its title; "This tab" before any is open).
local function selTitle()
  local def = defs[conf(MAIN).selected]
  return def and def.title or L["This tab"]
end

--- The header follows the open tab (0.4.0): the tab's def.about on the left. (0.5.0, the user: "Collapse the
--- tutorial trio of action buttons into a Help that expands to current view help, current view tutorial, the grand
--- tutorial and the Guide") one Help button; its menu names the open tab.
function refreshHelpButtons()
  if not (main and main.help) then return end
  if main.about then
    local def = defs[conf(MAIN).selected]
    main.about:SetText(def and type(def.about) == "string" and L[def.about] or "")
  end
end
Win.RefreshHelpButtons = refreshHelpButtons

--- (D0) right-click on a tab: open it, its help and tutorial, and how the list of tabs is labelled.
function Win.TabMenuItems(id)
  local def = defs[id]
  if not def then return nil end
  local has = ns.Help and ns.Help.For(id) ~= nil
  local cur, sub = labelMode(), {}
  for _, m in ipairs({ { "both", "Icon and title" }, { "title", "Title only" }, { "icon", "Icon only" } }) do
    sub[#sub + 1] = { text = L[m[2]], checked = cur == m[1], func = function() ns.settings.tabLabels = m[1]; refreshTabs() end }
  end
  return {
    { text = def.title or id, title = true },
    { text = L["Open"], func = function() Win.Show(id, true) end },
    { text = format(L['Help for "%s"'], def.title or id), disabled = not has,
      func = function() Win.Show(id, true); ns.Help.Show(id) end },
    { text = format(L['Tutorial for "%s"'], def.title or id), disabled = not has,
      func = function() Win.Show(id, true); ns.Help.Tour(id, 1) end },
    { text = L["Tab labels"], sub = sub },
  }
end

function Win.TabMenu(anchor, id)
  local items = Win.TabMenuItems(id)
  if items then ns.Menu.Show(anchor, items) end
end

--- The Help button's menu: this tab's page and tutorial (greyed on a tab with no help: a pack that brought none),
--- the full tutorial, the Guide, What's new (2026-12-24: it has no row in the list of tabs).
function Win.HelpItems()
  local sel = conf(MAIN).selected
  local has = ns.Help and ns.Help.For(sel) ~= nil
  local title = selTitle()
  local items = {
    { text = format(L['Help for "%s"'], title), disabled = not has, func = function() ns.Help.Show(nil) end,
      tip = L["One page on this tab: what it is, what you can do in it, and how that changes what you see while you play."] },
    { text = format(L['Tutorial for "%s"'], title), disabled = not has, func = function() ns.Help.Tour(nil, 1) end,
      tip = L["A few steps through this tab only: what is where, and what to click. The window stays open beside it."] },
  }
  if ns.Tutorial then
    items[#items + 1] = { text = L["Full tutorial"], func = function() ns.Tutorial.Show(1) end,
      tip = L["All of Hard Counters from its first step: the boards on your screen, a first board for your class, then this window tab by tab."] }
  end
  if defs.guide then
    items[#items + 1] = { text = L["Open the Guide"], disabled = sel == "guide", func = function() Win.Show("guide", true) end,
      tip = L["Everything the tutorials say, to read at your own pace."] }
  end
  if defs.changelog then
    items[#items + 1] = { text = L["What's new"], disabled = sel == "changelog", func = function() Win.Show("changelog", true) end,
      tip = L["What changed in this version and the ones before it, newest first."] }
  end
  return items
end

--- Header buttons: one per window with def.mainButton, right to left; their text says shown or not.
function refreshHeader()
  refreshHelpButtons()
  if not (main and main.header) then return end
  for id, b in pairs(main.header) do
    b:SetText((Win.IsShown(id) and L["Hide %s"] or L["Show %s"]):format(defs[id].mainButton))   -- (it fits its label)
  end
end

-- (Sword Coast step 14) The header row sits on the frame's own dark band, above the open tab: leather-ground controls
-- (the kit's "leather" is the dark ground). Help is a menu button: it opens a list, and says so with its caret. A
-- client that never read Kit.lua gets no header: its tabs ask for a full restart.
local function buildHeader()
  main.header = {}
  local K = ns.Kit
  if not K then return end
  if not main.help and (ns.Help or ns.Tutorial) then
    local function open(self) ns.Menu.Show(self, Win.HelpItems()) end
    main.help = K.MenuButton(main, L["Help"], function() return { title = L["Help"], kind = L["Menu"],
      text = format(L["The open tab's help page and tutorial (%s), the full tutorial, the Guide, and what's new."], selTitle()),
      click = L["Click: choose one."] } end, open, { ground = "leather", width = 70 })
    main.help:SetPoint("TOPRIGHT", main.panel and -10 or -8, main.headerY)
    -- the open tab's one line, left of the button (0.4.0): two lines at most
    main.about = K.Face(main:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"), "body", "leather")
    main.about:SetPoint("TOPLEFT", main, "TOPLEFT", main.panel and 66 or 10, main.headerY + 1)
    main.about:SetPoint("RIGHT", main.help, "LEFT", -10, 0)
    main.about:SetHeight(26)
    main.about:SetJustifyH("LEFT")
    main.about:SetJustifyV("MIDDLE")
    main.about:SetWordWrap(true)
  end
  local prev = main.help
  for _, id in ipairs(order) do
    local def = defs[id]
    if def.mainButton then
      local b = K.Action(main, def.mainButton, function() return { title = def.title or def.mainButton,
        kind = L["Action"], state = Win.IsShown(id) and L["Now: shown"] or L["Now: hidden"],
        click = Win.IsShown(id) and L["Click: hide it."] or L["Click: show it."] } end,
        function() Win.Show(id, nil) end, { ground = "leather" })
      b:ClearAllPoints()
      if prev then b:SetPoint("RIGHT", prev, "LEFT", -4, 0)
      else b:SetPoint("TOPRIGHT", main.panel and -10 or -8, main.headerY) end
      main.header[id] = b
      prev = b
    end
  end
  refreshHeader()
end

-- (0.5.0, A3; the user: "when ctrl+k is entered the control should jump to search box") the window listens to keys
-- and passes every one on to the game, except Ctrl+K when the open tab has a search box. Out of combat only: the game
-- blocks both keyboard calls in a fight (BugGrabber, 2026-12-06: the window built for the first time in a dungeon
-- fight; `pcall` doesn't stop the game's report). Built in combat, the window waits for PLAYER_REGEN_ENABLED.
local keysWaiting = false
local function hookKeys()
  if not (main and main.EnableKeyboard and main.SetPropagateKeyboardInput) then return end
  if ns.wow.inCombat() then keysWaiting = true; return end
  keysWaiting = false
  pcall(main.EnableKeyboard, main, true)
  pcall(main.SetPropagateKeyboardInput, main, true)
  main:SetScript("OnKeyDown", function(self, key) Win.OnKey(self, key) end)
end

--- Pass keys on again after Ctrl+K kept one (out of combat only; see hookKeys).
local function passKeys()
  if not (main and main.keyHeld) or ns.wow.inCombat() then return end
  if pcall(main.SetPropagateKeyboardInput, main, true) then main.keyHeld = nil end
end

---------------------------------------------------------------------------
-- (2026-12-18, the user: "when a player moves their character the hc panel should become transparent similar to
-- what questlog + map does") While your character moves, the window is seen through, as the game's map is; standing
-- still brings it back. (2026-12-19, the user: it "doesn't do so when mouse is over it": the pointer no longer
-- keeps it solid; a pointer resting on the window while you steer with the keys is the usual case, not a wish to
-- read it.) (2026-12-24, the user: "increase the default transparency and make it an option for further player
-- adjustment") How see-through it gets is a percent, 70 unless chosen (the window keeps 30%; it kept 50%).
-- Options, Windows turns it off or sets how far it fades. The game says when you start
-- and stop moving with two events; a client without them never fades (the registration is tried, not assumed).
-- The same watcher notices a change of the window's scale (the Options slider, BlizzMove's Ctrl+wheel, the game's
-- UI scale) and has the kit cut its hairlines to one pixel again.
---------------------------------------------------------------------------

local FADE_DEFAULT, FADE_S = 70, 0.2    -- percent see-through unless chosen; seconds for the whole swing
local moving, mover, watcher = false, nil, nil

function Win.FadeOn() return not (ns.settings and ns.settings.fadeMoving == false) end

--- How see-through the window gets while the character moves, percent: the chosen one kept to 10..90, else 70.
function Win.FadeStrength()
  local v = ns.settings and ns.settings.fadeStrength
  if type(v) ~= "number" then return FADE_DEFAULT end
  return clamp(v, 10, 90)
end

--- How solid the window should be now: 1, or less while the character moves (wherever the pointer is).
function Win.FadeTarget()
  if not (main and moving and Win.FadeOn()) then return 1 end
  return 1 - Win.FadeStrength() / 100
end

--- (tests, and the two events) The character started or stopped moving.
function Win.SetMoving(on) moving = on and true or false end

local function watchMain()
  if watcher then return end
  mover = CreateFrame("Frame")
  local a = pcall(mover.RegisterEvent, mover, "PLAYER_STARTED_MOVING")
  local b = pcall(mover.RegisterEvent, mover, "PLAYER_STOPPED_MOVING")
  Win.fadeEvents = a and b
  mover:SetScript("OnEvent", function(_, event) moving = event == "PLAYER_STARTED_MOVING" end)
  watcher = CreateFrame("Frame", nil, main)                 -- (a child: it runs only while the window shows)
  local acc, lastScale = 0, nil
  watcher:SetScript("OnUpdate", function(_, dt)
    dt = type(dt) == "number" and dt or 0
    local target = Win.FadeTarget()
    local alpha = main:GetAlpha()
    if type(alpha) == "number" and alpha ~= target then
      local step = dt / FADE_S * (Win.FadeStrength() / 100)    -- (read each frame: a change shows at once)
      if alpha < target then alpha = min(target, alpha + step) else alpha = max(target, alpha - step) end
      main:SetAlpha(alpha)
    end
    acc = acc + dt
    if acc >= 0.5 then
      acc = 0
      local s = main:GetEffectiveScale()
      if s ~= lastScale then
        lastScale = s
        if ns.Kit then ns.Kit.Resnap() end
      end
    end
  end)
  main:HookScript("OnShow", function(self)
    self:SetAlpha(Win.FadeTarget())
    if ns.Kit then ns.Kit.Resnap() end
  end)
end

---------------------------------------------------------------------------
-- (2026-12-19, the user: the tutorial "should visually indicate the bookmark vertical tabs separately from the
-- horizontal tabs") A box around the tabs while the tutorial's step about them is open. Two boxes in two colours until
-- 0.7.1; since the tabs are one list (2026-12-24) one gold box round it, with no caption: the step says what it is.
-- Drawn above the rows, never takes a click (a frame with the mouse off).
---------------------------------------------------------------------------

local mark

--- Box the list of tabs, or take the box off. Returns the box (tests; nil before it was ever made), or nil when the
--- window is not built.
function Win.MarkTabs(on)
  if not main then return nil end
  if not on then
    if mark then mark:Hide() end
    return mark
  end
  if not mark then
    local r, g, b = 1, 0.82, 0
    if ns.Kit then r, g, b = ns.Kit.Color("heading", "leather") end
    mark = CreateFrame("Frame", nil, main)
    mark:EnableMouse(false)
    mark:SetAllPoints(main.band)
    mark.wash = mark:CreateTexture(nil, "BACKGROUND")
    mark.wash:SetAllPoints()
    mark.wash:SetColorTexture(r, g, b, 0.16)
    mark.edges = {}
    for i = 1, 4 do
      local t = mark:CreateTexture(nil, "OVERLAY")
      t:SetColorTexture(r, g, b, 0.95)
      mark.edges[i] = t
    end
    local e = mark.edges
    e[1]:SetPoint("TOPLEFT"); e[1]:SetPoint("TOPRIGHT"); e[1]:SetHeight(2)
    e[2]:SetPoint("BOTTOMLEFT"); e[2]:SetPoint("BOTTOMRIGHT"); e[2]:SetHeight(2)
    e[3]:SetPoint("TOPLEFT"); e[3]:SetPoint("BOTTOMLEFT"); e[3]:SetWidth(2)
    e[4]:SetPoint("TOPRIGHT"); e[4]:SetPoint("BOTTOMRIGHT"); e[4]:SetWidth(2)
  end
  mark:SetFrameLevel((main:GetFrameLevel() or 0) + 30)
  mark:Show()
  return mark
end

--- The ground of a tab (nil: the open one): "parchment" or "leather"; a tab in the Blizzard theme (Options,
--- Diagnostics) answers "leather", the dark one; nil for a tab not built yet. What a window opened from the header
--- (a Help page) takes, since its opener is the frame's own band and not the tab.
function Win.Ground(id)
  id = id or conf(MAIN).selected
  local e = id and entries[id]
  local content = e and e.content
  if not (ns.Kit and content) then return nil end
  if rawget(content, "kitGround") then return content.kitGround end
  if type(content.GetChildren) == "function" then          -- (a pack paints a frame of its own inside its tab)
    for _, child in ipairs({ content:GetChildren() }) do
      if type(child) == "table" and rawget(child, "kitGround") then return child.kitGround end
    end
  end
  return "leather"
end

local function ensureMain()
  if main then return main end
  main = newHost(MAIN_NAME, MAIN, {
    title = L["Hard Counters"], portrait = true, header = true, fixedSize = true,
  })
  -- content sits on a canvas in a scroll frame: a tab taller than the body scrolls (DESIGN §17.2)
  main.scroll = CreateFrame("ScrollFrame", nil, main.body)
  main.canvas = CreateFrame("Frame", nil, main.scroll)
  main.canvas:SetSize(1, 1)
  main.scroll:SetScrollChild(main.canvas)
  main.scroll:SetScript("OnMouseWheel", function(_, delta) setScroll((main.scrollOff or 0) - (delta or 0) * 40) end)
  main.scrollBar = Wd.VScroll(main.body, function(off) setScroll(off) end)
  main.scrollBar:SetPoint("TOPRIGHT", main.body, "TOPRIGHT", 0, 0)
  main.scrollBar:SetPoint("BOTTOMRIGHT", main.body, "BOTTOMRIGHT", 0, 0)
  main.empty = Wd.Text(main.body, "GameFontDisable", "TOPLEFT", 12, -12, 280)
  main.empty:SetText(L["No windows yet."])
  main.close:SetScript("OnClick", function()
    local sel = conf(MAIN).selected
    if sel and defs[sel] and defs[sel].remember then conf(sel).shown = false end
    main:Hide()
  end)
  buildHeader()
  buildRail()
  layoutMain()
  refreshTabs()
  hookKeys()
  watchMain()
  return main
end

--- The open tab's search box, or nil.
local function searchBox()
  local sel = conf(MAIN).selected
  local content = sel and Win.Content(sel)
  local b = content and ns.Browser and ns.Browser.For(content)
  return (b and b.searchBox) or (content and content.searchBox) or nil   -- (a tab with a box of its own: Boards)
end

--- A key pressed while the window is shown (A3): Ctrl+K puts the cursor in the open tab's search box.
function Win.OnKey(self, key)
  local ctrl = rawget(_G, "IsControlKeyDown")
  if key ~= "K" or not (ctrl and ctrl()) or not (ns.Browser and ns.Browser.SearchKeyOn()) or ns.wow.inCombat() then return end
  local box = searchBox()
  if not (box and box:IsShown()) then return end
  -- keep this one key from the game, then pass keys on again at once (a fight starting in between: at its start,
  -- before the game locks frames, or else at its end)
  if pcall(self.SetPropagateKeyboardInput, self, false) then
    self.keyHeld = true
    C_Timer.After(0, passKeys)
  end
  box:SetFocus()
  if box.HighlightText then box:HighlightText() end
  return true
end

---------------------------------------------------------------------------
-- Content
---------------------------------------------------------------------------

local function ensureContent(id)
  local e = entries[id]
  if e.content then return e.content end
  local body = isDocked(id) and ensureMain().canvas or ensureHost(id).body
  local f = CreateFrame("Frame", nil, body)
  f:SetAllPoints(body)
  f:Hide()
  e.content, e.body, e.visible = f, body, false
  local t0 = tabTimer and clock()
  safe(defs[id].build, f)
  if t0 then e.buildMs = clock() - t0 end
  return f
end

function attach(id)
  local e = entries[id]
  local content = ensureContent(id)
  local body = isDocked(id) and ensureMain().canvas or ensureHost(id).body
  if e.body ~= body then
    content:SetParent(body)
    content:ClearAllPoints()
    content:SetAllPoints(body)
    e.body = body
  end
end

---------------------------------------------------------------------------
-- Public (through HardCounters:RegisterWindow / ShowWindow / ...)
---------------------------------------------------------------------------

--- def = { title, build(content), onShow(content), onHide(content), onClose(), width, height, minWidth, minHeight,
---   minSize() -> w, h, fixedHeight() -> h|nil, maxWidth, maxHeight, dockable (false: a frame of its own, never a tab), mainButton, remember, escape,
---   chrome ("panel" | "hud"), strata, frameName, migrate(conf, settings), icon (texture path or file id: the tab's
---   icon), about (one line on what happens in this tab, shown in the header; 0.4.0) }. Sizes are the content's (the
---   host adds its chrome). On Hard Counters' own windows only (0.7.2): group ("top" or "foot" of the list of tabs)
---   and order (its place there), or rail = false (a tab with no row in the list).
--- pack: a pack's window (HC:RegisterWindow): its row is under From your packs, whatever its def says.
function Win.Register(id, def, pack)
  if defs[id] then return false, "window already registered: " .. tostring(id) end
  if type(def) ~= "table" or type(def.build) ~= "function" then return false, "def.build(content) is required" end
  if def.icon ~= nil and type(def.icon) ~= "string" and type(def.icon) ~= "number" then
    return false, "def.icon must be a texture path or a file id"
  end
  if def.about ~= nil and type(def.about) ~= "string" then return false, "def.about must be a string (one line)" end
  defs[id] = def
  order[#order + 1] = id
  entries[id] = {}
  packIds[id] = pack and true or nil
  if main then
    if def.mainButton then
      for _, b in pairs(main.header) do b:Hide() end
      buildHeader()
    end
    refreshTabs()
    layoutMain()                         -- a new tab may need a bigger panel
  end
  -- registered after login (a load-on-demand pack): restore it now
  if ns.ready and def.remember and conf(id).shown then Win.Show(id, true) end
  return true
end

function Win.IsShown(id) return entries[id] and entries[id].visible or false end

function Win.Show(id, show)
  local def = defs[id]
  if not def then return false end
  if show == nil then show = not Win.IsShown(id) end
  if def.remember then conf(id).shown = show and true or false end
  if show then
    attach(id)
    if isDocked(id) then
      if conf(MAIN).selected ~= id then main.scrollOff = 0 end     -- another tab starts at its top
      conf(MAIN).selected = id
      refreshTabs()
      layoutMain()
      main:Show()
    else
      layoutStandalone(id)
      entries[id].host:Show()
      entries[id].host:Raise()
    end
  elseif isDocked(id) then
    if main and main:IsShown() and conf(MAIN).selected == id then main:Hide() end
  elseif entries[id].host then
    entries[id].host:Hide()
  end
  syncAll()
  return true
end

function Win.Toggle(id) return Win.Show(id, nil) end

--- Pop-out is gone (2026-11-15): a window's place is fixed by def.dockable. True only when asked for the place it
--- already has; nothing moves.
function Win.SetDocked(id, docked)
  if not defs[id] then return false end
  return isDocked(id) == (docked and true or false)
end

function Win.IsDocked(id) return defs[id] and isDocked(id) or false end
function Win.CanDock(id) return canDock(id) and true or false end

--- Re-apply size bounds after a content change (e.g. the run panel's compact view).
function Win.Relayout(id)
  if not defs[id] then return end
  if isDocked(id) then
    if conf(MAIN).selected == id then layoutMain() end
  else
    layoutStandalone(id)
  end
end

function Win.ResetSize(id)
  local c = conf(id)
  c.width, c.height = nil, nil
  Win.Relayout(id)
end

function Win.SetScale(id, scale)
  conf(id).scale = scale
  local e = entries[id]
  if e and e.host then e.host:SetScale(scale) end
end

function Win.Scale(id)
  local e = entries[id]
  return (e and e.host and e.host:GetScale()) or conf(id).scale or 1
end

--- The shared frame: show, hide or toggle (nil). Shows the selected tab.
function Win.ShowMain(show)
  ensureMain()
  if show == nil then show = not main:IsShown() end
  if show then
    refreshTabs()
    local sel = conf(MAIN).selected
    if sel then Win.Show(sel, true) else layoutMain(); main:Show() end
  else
    main:Hide()
  end
  syncAll()
end

function Win.HasDocked() return #dockedIds() > 0 end

--- Draw the tabs again: a tab's def.icon or def.title changed (Problems & Feedback wears a "?" while a playtest
--- quest is accepted).
function Win.RefreshTabs()
  if main then refreshTabs() end
end
--- The packs' windows in the order of the list (and Diagnostics, last). The tutorial and the Guide name them.
function Win.PackWindows() return packWindowIds() end
--- The open tab of the shared window (its id), or nil before the window was ever built.
function Win.Selected() return main and conf(MAIN).selected or nil end
function Win.List() local out = {} for i, id in ipairs(order) do out[i] = id end return out end
function Win.Def(id) return defs[id] end
function Win.Content(id) return entries[id] and entries[id].content end
function Win.Host(id)
  if id == MAIN then return main end
  return entries[id] and entries[id].host
end

ns.OnReady(function()
  -- the pop-out choice saved before 2026-11-15 means nothing now: drop it
  local w = ns.settings and ns.settings.windows
  if type(w) == "table" then
    for _, c in pairs(w) do if type(c) == "table" then c.docked = nil end end
    -- nor does a size dragged before the shared frame stopped resizing (2026-11-23)
    if type(w[MAIN]) == "table" then w[MAIN].width, w[MAIN].height = nil, nil end
    -- (0.4.0) the tabs were renamed: the open tab saved under an old id opens its new home. "overview" and "boards"
    -- are ids in both schemes, so this runs once (tabsV)
    local m = w[MAIN]
    if type(m) == "table" and m.tabsV ~= 2 then
      local moved = { overview = "boards", boards = "explorer", trackers = "explorer", runs = "stints" }
      if m.selected and moved[m.selected] then m.selected = moved[m.selected] end
      m.tabsV = 2
    end
    -- (0.5.0) the window grew: a scale saved at 0.4's default (1, written at every logout) takes the new default;
    -- a scale the player chose stays. Once (sizeV).
    if type(m) == "table" and m.sizeV ~= 1 then
      if m.scale == nil or m.scale == 1 then m.scale = MAIN_SCALE; if main then main:SetScale(MAIN_SCALE); layoutMain() end end
      m.sizeV = 1
    end
  end
  for _, id in ipairs(order) do
    if defs[id].remember and conf(id).shown then Win.Show(id, true) end
  end
end)

-- the window's keys (hookKeys): a fight's start can still pass a held key on; its end makes the calls a fight put off
ns.On("PLAYER_REGEN_DISABLED", function() passKeys() end, "Windows")
ns.On("PLAYER_REGEN_ENABLED", function()
  if keysWaiting then hookKeys() end
  passKeys()
end, "Windows")

-- keep BlizzMove (Ctrl+wheel) scales across sessions
ns.On("PLAYER_LOGOUT", function()
  if main then conf(MAIN).scale = main:GetScale() end
  for id, e in pairs(entries) do if e.host then conf(id).scale = e.host:GetScale() end end
end, "Windows")

---------------------------------------------------------------------------
-- Public API (docs/API.md §9). Pack window ids are namespaced, like counters: "hcfarm:ledger".
---------------------------------------------------------------------------

function HC:RegisterWindow(id, def)
  if type(id) ~= "string" or not id:match("^[%w_]+:[%w_.%-]+$") then
    return false, "window id must be namespaced, e.g. \"mypack:main\""
  end
  return Win.Register(id, def, true)          -- (true: a pack's window, under From your packs in the list of tabs)
end
function HC:ShowWindow(id, show) return Win.Show(id, show) end
function HC:ToggleWindow(id) return Win.Show(id, nil) end
function HC:IsWindowShown(id) return Win.IsShown(id) end
function HC:RelayoutWindow(id) return Win.Relayout(id) end

---------------------------------------------------------------------------
-- Options: the shared frame's scale (its size is fixed), how its list of tabs is labelled, its fade while you move
---------------------------------------------------------------------------

ns.AddOptions("windows", function()
  local args = {}
  args.tabLabels = { type = "select", order = 80, name = L["Tab labels"],
    desc = L["The list of tabs down the left of the Hard Counters window. With icons only, the list and the window are "
      .. "narrower: hover a tab for its name."],
    values = { both = L["Icon and title"], title = L["Title only"], icon = L["Icon only"] },
    get = function() return labelMode() end,
    set = function(_, v) ns.settings.tabLabels = v; refreshTabs() end }
  args.searchKey = { type = "toggle", order = 85, width = "full", name = L["Ctrl+K jumps to the search box"],
    desc = L["While the Hard Counters window is open, Ctrl+K puts the cursor in the open tab's search box (Boards, "
      .. "the Explorer, the Timeline, Diagnostics). Not in combat: there it is the game's key."],
    get = function() return ns.Browser and ns.Browser.SearchKeyOn() end,
    set = function(_, v) if v then ns.settings.searchKey = nil else ns.settings.searchKey = false end end }
  args.fadeMoving = { type = "toggle", order = 87, width = "full", name = L["See through the window while you move"],
    desc = L["While your character moves, the Hard Counters window fades, as the game's map does, so you see "
      .. "where you are going, even with the pointer over it. Standing still brings it back. "
      .. "How far it fades is the next option."],
    get = function() return Win.FadeOn() end,
    set = function(_, v) if v then ns.settings.fadeMoving = nil else ns.settings.fadeMoving = false end end }
  -- (the slider shows 10% to 90%: it works in fractions, the setting is kept as the percent)
  args.fadeStrength = { type = "range", order = 88, name = L["How see-through"], min = 0.1, max = 0.9, step = 0.05,
    isPercent = true,
    desc = L["How far the window fades while you move: the higher the number, the more of the world shows "
      .. "through it."],
    disabled = function() return not Win.FadeOn() end,
    get = function() return Win.FadeStrength() / 100 end,
    set = function(_, v) ns.settings.fadeStrength = floor((tonumber(v) or 0.7) * 100 + 0.5) end }
  args.scale = { type = "range", order = 90, name = L["Scale of the Hard Counters window"], min = 0.5, max = 2, step = 0.05,
    get = function() return (main and main:GetScale()) or conf(MAIN).scale or 1 end,
    set = function(_, v) conf(MAIN).scale = v; if main then main:SetScale(v); layoutMain() end end }
  return { type = "group", name = L["Windows"], inline = true, args = args }
end)

ns.AddSlash("windows", function() Win.ShowMain() end, L["open the Hard Counters window (also just /hc)"])
