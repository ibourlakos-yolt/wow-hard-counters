-- Synopsis (0.5.0, DESIGN §17.16 G2 and G3; the user: "a details mini action that pops up a synopsis mini window ...
-- of how each value came to be", and on the HUD "a tooltip ... dismissable on clicking anywhere else"): one frame,
-- two modes, drawing BoardModel.Explain's lines.
--
--   ns.Synopsis.Show(anchor, tile, board, "panel")  -- in the Hard Counters window: a close button, a click outside
--                                                    -- or Escape closes it
--   ns.Synopsis.Show(anchor, tile, board, "tip")    -- on the HUD: no button, takes no mouse; any click closes it
--
-- It redraws once a second while shown. Our own frame, not GameTooltip: on the HUD the next unit under the mouse
-- would write over GameTooltip.
-- (2026-12-18, Sword Coast step 6; the proposal's D11) A parchment note, on the HUD too: it is a page read for a
-- few seconds, not a HUD. The paper, a one-pixel edge, the title in the display face, labels in faint ink, what is
-- estimated or still settling in the caution colour; the panel's close is a small plate.
-- (2026-12-18, the first look; this takes D11 back) The note is on the ground of what it explains: dark glass over
-- a HUD board, leather over a card of the Boards tab or a row of the Explorer, paper over a page ("popup panels
-- should probably follow the theme of their parent panels"). One frame, painted again when the ground changes.
local ADDON, ns = ...

local L, K = ns.L, ns.Kit
local floor, max = math.floor, math.max

local S = {}
ns.Synopsis = S

local GROUND = "parchment"          -- the ground of the note now showing (S.Show sets it)
local W, PAD, LABEL_W, LINE_GAP = 340, 10, 92, 3
-- (Sword Coast step 13) where the number comes from, under the lines: a ruled table of amounts (HC:ReadingParts),
-- a row each, the value at the right; what is taken off reads "- ", what it is divided by "/ "; the last row is the
-- number itself, under a full rule, in the heading's colour. Every colour a role, so it reads on all three grounds.
local ROW_H, VALUE_W, CAP_H = 17, 120, 14
local PREFIX = { less = "- ", over = "/ " }
local HEAD_H = 16 + 3 + 20 + 8     -- the title, the value under it, the air before the lines
local TIP_LIFE = 30                -- a tooltip goes by itself after this many seconds
local f, catcher, ticker, events
local cur = { tile = nil, board = nil, mode = nil, anchor = nil, since = 0, hud = nil }

local faces = {}                    -- every string of the note: { fs, style, role }, to paint again on another ground

local function text(style, role)
  local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  K.Face(fs, style, GROUND)
  fs:SetTextColor(K.Color(role or "text", GROUND))
  fs:SetJustifyH("LEFT")
  fs:SetJustifyV("TOP")
  faces[#faces + 1] = { fs, style, role or "text" }
  return fs
end

-- the note's close button on a ground (a control is made for one ground: one each, when first needed)
local function closeFor(ground)
  local c = f.closes[ground]
  if not c then
    c = K.Action(f, "x", { title = L["Close"], text = L["Close this note. A click anywhere else, or Escape, closes it too."] },
      function() S.Hide() end, { ground = ground, width = 20 })
    c:SetHeight(18)
    c:SetPoint("TOPRIGHT", -4, -4)
    f.closes[ground] = c
  end
  for g, other in pairs(f.closes) do if g ~= ground then other:Hide() end end
  f.close = c
  return c
end

-- paint the note on GROUND (when it differs from the last one)
local function paint()
  if f.kitGround == GROUND then return end
  f.kitGround = GROUND
  local r, g, b = K.Color("field", GROUND)
  f.bg:SetColorTexture(r, g, b, GROUND == "glass" and 0.94 or 1)
  K.PaintEdges(f.edges, K.Color("rule", GROUND))
  for _, t in ipairs(faces) do
    K.Face(t[1], t[2], GROUND)
    t[1]:SetTextColor(K.Color(t[3], GROUND))
  end
  closeFor(GROUND)
end

local function line(i)
  local ln = f.lines[i]
  if ln then return ln end
  ln = {}
  ln.label = text("body", "faint")
  ln.label:SetWidth(LABEL_W)
  ln.text = text("body")
  ln.text:SetWidth(W - 2 * PAD - LABEL_W - 6)
  ln.text:SetWordWrap(true)
  f.lines[i] = ln
  return ln
end

local function tableRow(i)
  local row = f.rows[i]
  if row then return row end
  row = {}
  row.label = text("body")
  row.label:SetWidth(W - 2 * PAD - VALUE_W - 6)
  row.label:SetWordWrap(false)
  row.value = text("body")
  row.value:SetWidth(VALUE_W)
  row.value:SetJustifyH("RIGHT")
  row.value:SetWordWrap(false)
  row.rule = f:CreateTexture(nil, "ARTWORK")
  K.Hairline(row.rule)
  f.rows[i] = row
  return row
end

--- The table under the lines, from y down; returns the y under it. rows: HC:ReadingParts' form, or nil.
local function drawTable(rows, y)
  local n = type(rows) == "table" and #rows or 0
  f.caption:SetShown(n > 0)
  if n > 0 then
    y = y - 6
    f.caption:ClearAllPoints()
    f.caption:SetPoint("TOPLEFT", PAD, y)
    f.caption:SetPoint("TOPRIGHT", -PAD, y)
    f.caption:SetText(L["WHERE IT COMES FROM"])
    f.caption:SetTextColor(K.Color("faint", GROUND))
    y = y - CAP_H
    local rr, rg, rb = K.Color("rule", GROUND)
    for i, p in ipairs(rows) do
      local row = tableRow(i)
      local role = p.kind == "total" and "heading" or (p.kind == "base" and "faint" or "text")
      row.label:ClearAllPoints()
      row.label:SetPoint("TOPLEFT", PAD, y - 3)
      row.value:ClearAllPoints()
      row.value:SetPoint("TOPRIGHT", -PAD, y - 3)
      row.label:SetText(p.label or "")
      row.value:SetText((PREFIX[p.kind] or "") .. (p.text or ""))
      row.label:SetTextColor(K.Color(role, GROUND))
      row.value:SetTextColor(K.Color(role, GROUND))
      -- a faint rule under each row; under the one before the total a full one (the sum's line); none under it
      local nextTotal = rows[i + 1] and rows[i + 1].kind == "total"
      row.rule:ClearAllPoints()
      row.rule:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y - ROW_H + 1)
      row.rule:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, y - ROW_H + 1)
      row.rule:SetColorTexture(rr, rg, rb, nextTotal and 1 or 0.3)
      row.rule:SetShown(p.kind ~= "total")
      row.label:Show(); row.value:Show()
      y = y - ROW_H
    end
  end
  for i = n + 1, #f.rows do
    local row = f.rows[i]
    row.label:Hide(); row.value:Hide(); row.rule:Hide()
  end
  f.shownRows = n
  return y
end

local function build()
  if f then return f end
  f = CreateFrame("Frame", "HardCountersSynopsis", UIParent)
  f:SetSize(W, 120)
  f:SetClampedToScreen(true)
  f:Hide()
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  f.edges = K.Edges(f, f, "BORDER")
  f.closes = {}
  f.title = text("head", "heading")
  f.title:SetPoint("TOPLEFT", PAD, -PAD)
  f.title:SetPoint("TOPRIGHT", -30, -PAD)
  f.title:SetWordWrap(false)
  f.value = text("mid")
  f.value:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
  f.lines = {}
  f.rows, f.shownRows = {}, 0
  f.caption = text("cap", "faint")
  f.caption:SetJustifyH("CENTER")
  f.caption:SetWordWrap(false)
  f.caption:Hide()
  paint()
  -- Escape closes the panel (the tooltip takes no keys)
  if UISpecialFrames then tinsert(UISpecialFrames, "HardCountersSynopsis") end
  f:SetScript("OnHide", function()
    if catcher then catcher:Hide() end
    if ticker then ticker:Cancel(); ticker = nil end
    if events then pcall(events.UnregisterEvent, events, "GLOBAL_MOUSE_DOWN") end
    cur.tile, cur.board, cur.mode, cur.anchor, cur.hud = nil, nil, nil, nil, nil
  end)
  return f
end
--- Fill the frame from the tile's lines; its height follows them.
local function draw()
  if not (f and cur.tile) then return end
  local out = ns.BoardModel.Explain(cur.tile, cur.board)
  f.title:SetText(cur.mode == "panel" and (L["How this number is made"] .. ": " .. (out.title or "")) or (out.title or ""))
  f.value:SetText(out.value or "")
  local y = -PAD - HEAD_H
  for i, l in ipairs(out) do
    local ln = line(i)
    ln.label:ClearAllPoints()
    ln.label:SetPoint("TOPLEFT", PAD, y)
    ln.text:ClearAllPoints()
    ln.text:SetPoint("TOPLEFT", PAD + LABEL_W + 6, y)
    ln.label:SetText(l.label or "")
    ln.text:SetText(l.text or "")
    ln.text:SetTextColor(K.Color(l.warn and "caution" or "text", GROUND))
    ln.label:Show(); ln.text:Show()
    local h = ln.text.GetStringHeight and ln.text:GetStringHeight()
    y = y - max(12, type(h) == "number" and h or 12) - LINE_GAP
  end
  for i = #out + 1, #f.lines do f.lines[i].label:Hide(); f.lines[i].text:Hide() end
  y = drawTable(ns.BoardModel.TileParts and ns.BoardModel.TileParts(cur.tile, cur.board) or nil, y)
  f:SetHeight(floor(-y + PAD))
end

--- Beside the anchor, toward the screen's centre.
local function place(anchor)
  f:ClearAllPoints()
  local x = anchor and anchor.GetCenter and select(1, anchor:GetCenter())
  local half = (UIParent:GetWidth() or 1024) / 2
  if type(x) == "number" and x > half then f:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -6, 0)
  else f:SetPoint("TOPLEFT", anchor or UIParent, anchor and "TOPRIGHT" or "CENTER", 6, 0) end
end

--- Show how tile's number is made. mode "panel" (a panel with a close button) or "tip" (a tooltip any click
--- closes: the HUD, and the Boards tab's cards since 0.5.0-beta2). fromHud: anchored to a board on the HUD
--- (Boards.Hover then also closes it when that board goes).
function S.Show(anchor, tile, board, mode, fromHud)
  if not (tile and tile.kind == "reading") then return end
  if not K then return end                                     -- (Kit.lua not read yet: a full restart of the game)
  GROUND = fromHud and "glass" or K.GroundOf(anchor) or "leather"
  build()
  paint()
  mode = mode == "tip" and "tip" or "panel"
  cur.tile, cur.board, cur.mode, cur.anchor, cur.since = tile, board, mode, anchor, ns.wow.time()
  cur.hud = fromHud and true or nil
  f.close:SetShown(mode == "panel")
  f:EnableMouse(mode == "panel")
  if mode == "panel" then
    f:SetFrameStrata("DIALOG")
    if not catcher then
      -- a click anywhere outside closes the panel (the pattern of UI/Menu.lua)
      catcher = CreateFrame("Button", nil, UIParent)
      catcher:SetAllPoints(UIParent)
      catcher:SetFrameStrata("DIALOG")
      catcher:SetFrameLevel(1)
      catcher:RegisterForClicks("AnyUp")
      catcher:SetScript("OnClick", function() S.Hide() end)
    end
    catcher:Show()
    f:SetFrameLevel(catcher:GetFrameLevel() + 5)
  else
    f:SetFrameStrata("TOOLTIP")
    if catcher then catcher:Hide() end
    -- any click closes the tooltip: GLOBAL_MOUSE_DOWN where the client has it (a click catcher over the world
    -- would eat a camera turn or a target click); Boards.Hover's poll covers a client without it
    if not events then
      events = CreateFrame("Frame")
      events:SetScript("OnEvent", function() S.Hide() end)
    end
    pcall(events.RegisterEvent, events, "GLOBAL_MOUSE_DOWN")
  end
  place(anchor)
  draw()
  f:Show()
  if not ticker then
    ticker = C_Timer.NewTicker(1, function()
      if cur.mode == "tip" and ns.wow.time() - cur.since > TIP_LIFE then S.Hide(); return end
      -- its card or tile is gone (the window closed, the tab changed): so is it
      if cur.anchor and cur.anchor.IsVisible and not cur.anchor:IsVisible() then S.Hide(); return end
      draw()
    end)
  end
end

--- (Sword Coast step 13) The same note for a reading no tile shows: a cell of a pack's page, a reading in the
--- Explorer. A tile is made for it that lives only while the note is open (it is on no board).
--- opts = { scope (its first), arg, who, calc }; mode as S.Show's.
function S.ShowReading(anchor, id, opts, mode)
  local r = ns.readings[id]
  if not r then return end
  opts = opts or {}
  local tile = { kind = "reading", reading = id, scope = opts.scope or r.readScope, arg = opts.arg, who = opts.who,
    calc = opts.calc }
  S.Show(anchor, tile, nil, mode)
end

function S.Hide() if f and f:IsShown() then f:Hide() end end
function S.IsShown(mode) return f ~= nil and f:IsShown() and (mode == nil or cur.mode == mode) end
function S.Current() return cur.tile, cur.board, cur.mode, cur.hud end
function S.Frame() return f end
function S.Redraw() draw() end
