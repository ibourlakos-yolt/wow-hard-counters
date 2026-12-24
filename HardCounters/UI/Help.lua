-- Help and tab tours (the user, 2026-11-25): every tab of the Hard Counters window has a Help page (what the tab
-- is, what you can do in it, how that changes what you see while you play) and a short tour of its own, apart from
-- the general tutorial (UI/Welcome.lua). Both open from the window's Help button, on every tab (0.5.0: one button,
-- its menu "Help for "<tab>"", "Tutorial for "<tab>"", "Full tutorial", "Open the Guide"; 0.7.2: "What's new"); also /hc tutorial <tab>.
-- Players read "tutorial" (0.5.0, the user: "avoid the word tour"); the code keeps tour (def.tour, Help.Tour).
--
-- A tab's help lives beside the tab's code, so the two change together: the file that registers the window calls
--   ns.Help.Register(id, def)          (Hard Counters' own tabs)
--   HardCounters:RegisterWindowHelp(id, def)   (a pack's window; docs/API.md §9)
-- def = { what = "one paragraph: what this tab is",
--         can = { "one thing you can do here", ... },         -- at least two
--         effect = "one paragraph: how it changes your play",
--         tour = { { title = "...", text = "...", before = function() ... end }, ... } }   -- at least two steps
-- Keeping them true (the user: "may need to keep on track with future changes"): a name in braces, {New board...},
-- is the exact text of a button, menu item or tab; it is drawn in the name colour (dark red on the paper), and tests/help_spec.lua fails when no Lua
-- file of the addons has that text as a string any more (a renamed button with its help unchanged) or when a
-- registered window has no help. Ground rule, as for the tutorial: a change to a tab is checked against its help.
-- (2026-12-18, Sword Coast step 6) The window is a K.Dialog on parchment: the heading in the display face, the
-- text a K.Reader, Back / Next / Close and the switch to the other use as plates.
-- luacheck: no max line length (prose)
local ADDON, ns = ...

local HC, L, K = ns.HC, ns.L, ns.Kit
local format, max, min = string.format, math.max, math.min

local Help = {}
ns.Help = Help

local defs = {}
local GROUND = "parchment"             -- (a page you read)
local W, H, MAX_H = 440, 430, 640
local TOP, BOTTOM = 40, 70             -- inside the paper: above the text (the heading) and below it (the buttons)
local CHROME = 36                      -- what the panel frame adds above and below the paper
local f, mode, cur, step = nil, "help", nil, 1
local frames = {}                      -- ground -> its window (one is built per ground it was ever asked on)

local function str(v) return type(v) == "string" and v ~= "" end

--- nil when def is a complete help definition, else what is wrong with it.
function Help.Check(def)
  if type(def) ~= "table" then return "def must be a table" end
  if not str(def.what) then return "def.what (what this tab is) is required" end
  if type(def.can) ~= "table" or #def.can < 2 then return "def.can must list at least two things you can do" end
  for _, c in ipairs(def.can) do if not str(c) then return "def.can holds strings" end end
  if not str(def.effect) then return "def.effect (how it changes your play) is required" end
  if type(def.tour) ~= "table" or #def.tour < 2 then return "def.tour needs at least two steps" end
  for _, s in ipairs(def.tour) do
    if type(s) ~= "table" or not str(s.title) or not str(s.text) then return "a tour step needs a title and a text" end
    if s.before ~= nil and type(s.before) ~= "function" then return "a tour step's before must be a function" end
  end
  return nil
end

--- Register a window's help and tour. Returns true, or false and why. Registering again replaces it.
function Help.Register(id, def)
  local why = Help.Check(def)
  if why then return false, why end
  defs[id] = def
  if ns.Windows and ns.Windows.RefreshHelpButtons then ns.Windows.RefreshHelpButtons() end
  return true
end

function Help.For(id) return defs[id] end

--- The registered windows that have no help (tests: must be empty).
function Help.Missing()
  local out = {}
  for _, id in ipairs(ns.Windows and ns.Windows.List() or {}) do
    if not defs[id] then out[#out + 1] = id end
  end
  return out
end

--- Every {name} in a text, in order.
function Help.Names(text)
  local out = {}
  for name in tostring(text or ""):gmatch("{(.-)}") do out[#out + 1] = name end
  return out
end

--- Every text of a definition (for the names check).
function Help.Texts(def)
  local out = { def.what, def.effect }
  for _, c in ipairs(def.can) do out[#out + 1] = c end
  for _, s in ipairs(def.tour) do out[#out + 1] = s.title; out[#out + 1] = s.text end
  return out
end

--- A text for the screen: translated, its {names} in a colour. No colour code given: the name colour of the paper
--- (the Help window's and every parchment tab's); a caller on another ground passes its own (K.Code("name", ground)).
function Help.Render(text, code)
  code = code or (K and K.Code("name", GROUND)) or "|cffffd200"
  return (L[text]:gsub("{(.-)}", function(name) return code .. L[name] .. "|r" end))
end
local function tabTitle(id)
  local def = ns.Windows and ns.Windows.Def(id)
  return def and def.title or tostring(id)
end

---------------------------------------------------------------------------
-- The window: one frame, two uses (the Help page, the tour's steps)
---------------------------------------------------------------------------

local function place()
  if f.moved then return end
  f:ClearAllPoints()
  local m = ns.Windows and ns.Windows.Host("_main")
  if m and m:IsShown() then f:SetPoint("TOPRIGHT", m, "TOPLEFT", -6, 0)
  else f:SetPoint("CENTER", UIParent, "CENTER", -140, 40) end
end

-- as tall as its text needs (a Help page with many bullets), never shorter than H; past MAX_H the text scrolls
local function fit()
  if not (f and f:IsShown()) then return end
  local th = f.body:Layout()
  f:SetHeight(max(H, min(MAX_H, th + TOP + BOTTOM + CHROME)))
  f.body:Layout()
end

local function render()
  local def = defs[cur]
  if not def then f:Hide(); return end
  local title = tabTitle(cur)
  if mode == "tour" then
    local s = def.tour[step]
    if s.before then
      local ok, err = pcall(s.before)
      if not ok and ns.Error then ns.Error(err) end
    end
    f:SetDialogTitle(format(L["Hard Counters: tutorial for %s"], title))
    f.head:SetText(L[s.title])
    f.body:SetBlocks({ Help.Render(s.text, f.nameCode) })
    f.count:SetText(format(L["Step %d of %d"], step, #def.tour))
    f.back:Show()
    f.back:SetUsable(step > 1)
    f.next:SetText(step == #def.tour and L["Finish"] or L["Next"])
    f.act:SetText(L["Help for this tab"])
  else
    f:SetDialogTitle(format(L["Hard Counters: %s help"], title))
    f.head:SetText(title)
    local out = { Help.Render(def.what, f.nameCode), { kind = "head", text = L["What you can do here"] } }
    for _, c in ipairs(def.can) do out[#out + 1] = { kind = "item", text = Help.Render(c, f.nameCode) } end
    out[#out + 1] = { kind = "head", text = L["How it changes your play"] }
    out[#out + 1] = Help.Render(def.effect, f.nameCode)
    f.body:SetBlocks(out)
    f.count:SetText("")
    f.back:Hide()
    f.next:SetText(L["Close"])
    f.act:SetText(L["Take this tab's tutorial"])
  end
  fit()
  C_Timer.After(0, fit)                                        -- (once the frame has its size)
  place()
  f:Raise()
end

-- (2026-12-18, the user: "popup panels should probably follow the theme of their parent panels") A Help page is
-- drawn on the ground of the tab it is about: paper for a page you read, leather for a list you work in and for the
-- two tabs in the Blizzard theme. A frame is painted once, so there is one per ground, built when first asked for.
local function build(GROUND)   -- luacheck: ignore 431 (the ground of this window, and its frame, by the names the file uses)
  local f = K.Dialog(GROUND == "parchment" and "HardCountersHelp" or "HardCountersHelpDark",   -- luacheck: ignore 431
    { width = W, height = H, ground = GROUND })
  f.nameCode = K.Code("name", GROUND)
  local p, M = f.inside, K.M
  f.head = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  K.Face(f.head, "mid", GROUND)
  f.head:SetTextColor(K.Color("heading", GROUND))
  f.head:SetPoint("TOPLEFT", p, "TOPLEFT", M.margin + 2, -M.margin)
  f.head:SetPoint("TOPRIGHT", p, "TOPRIGHT", -M.margin, -M.margin)
  f.head:SetJustifyH("LEFT")
  f.head:SetWordWrap(false)
  f.body = K.Reader(p, { ground = GROUND })                   -- (GetText: the page's text, a block a line)
  f.body:SetPoint("TOPLEFT", p, "TOPLEFT", M.margin, -TOP)
  f.body:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -M.margin + 4, BOTTOM)
  -- the other use of this window: from the Help page to the tour, from a tour step to the Help page
  f.act = K.Action(p, "", function() return { title = f.act:GetText(),
    text = mode == "tour" and L["This tab's help page: what it is, what you can do, how it changes your play."] or L["A few steps through this tab, opening it as it goes."] } end,
    function() if mode == "tour" then Help.Show(cur) else Help.Tour(cur, 1) end end, { ground = GROUND })
  f.act:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", M.margin, M.margin + 20)
  f.count = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  K.Face(f.count, "body", GROUND)
  f.count:SetTextColor(K.Color("faint", GROUND))
  f.count:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", M.margin + 2, M.margin)
  f.next = K.Action(p, L["Next"], function() return { title = f.next:GetText(),
    text = mode == "tour" and L["The next step of this tab's tutorial (Finish on the last one)."] or L["Close this page."] } end,
    function() if mode == "tour" then Help.Tour(cur, step + 1) else f:Hide() end end, { ground = GROUND, width = 90 })
  f.next:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -M.margin, M.margin)
  f.back = K.Action(p, L["Back"], function() return { title = L["Back"], text = L["The step before."] } end,
    function() Help.Tour(cur, step - 1) end, { ground = GROUND, width = 80 })
  f.back:SetPoint("RIGHT", f.next, "LEFT", -M.gap, 0)
  return f
end

-- the window for a tab: on that tab's ground (paper while the tab is not built yet)
local function windowFor(id)
  local ground = ns.Windows and ns.Windows.Ground and ns.Windows.Ground(id) or GROUND
  if ground ~= "parchment" then ground = "leather" end
  local w = frames[ground]
  if not w then w = build(ground); frames[ground] = w end
  if f and f ~= w then
    w.moved = f.moved                                          -- (it opens where the other one stood)
    if f.moved then
      local l, t = f:GetLeft(), f:GetTop()
      if type(l) == "number" and type(t) == "number" then
        w:ClearAllPoints()
        w:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
      else
        w.moved = nil
      end
    end
    f:Hide()
  end
  f = w
  return w
end
--- The Help page of a window (nil: the open tab's). Returns the frame, or nil when that window has no help.
function Help.Show(id)
  id = id or (ns.Windows and ns.Windows.Selected())
  if not defs[id] then return nil end
  if not K then return nil end                                 -- (Kit.lua not read yet: a full restart of the game)
  windowFor(id)
  mode, cur, step = "help", id, 1
  f:Show()
  render()
  return f
end

--- A window's tour at step n (nil: the open tab's, from its first step; past the last step it ends). The tour opens
--- the Hard Counters window on that tab.
function Help.Tour(id, n)
  id = id or (ns.Windows and ns.Windows.Selected())
  local def = defs[id]
  if not def then return nil end
  if not K then return nil end
  n = n or 1
  if n > #def.tour then if f then f:Hide() end; return nil end
  mode, cur, step = "tour", id, max(1, n)
  if ns.Windows and not ns.Windows.IsShown(id) then ns.Windows.Show(id, true) end
  windowFor(id)                                                -- (after the tab is open: its ground is known then)
  f:Show()
  render()
  return f
end

function Help.Hide() if f then f:Hide() end end
function Help.Frame() return f end
function Help.State() return mode, cur, step end

--- Public (docs/API.md §9): the help and the tour of a pack's window, shown by the Help and Tab tour buttons while
--- that tab is open. Returns true, or false and why.
function HC:RegisterWindowHelp(id, def)
  if type(id) ~= "string" or not (ns.Windows and ns.Windows.Def(id)) then return false, "register the window first" end
  return Help.Register(id, def)
end

--- A window by a typed word: its id ("boards", "hcfarm:ledger") or its title ("ledger", "character stats").
local function find(word)
  word = (word or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if word == "" then return ns.Windows and ns.Windows.Selected() end
  for id in pairs(defs) do
    if id:lower() == word or tabTitle(id):lower() == word or id:lower():match(":(.+)$") == word then return id end
  end
  return nil
end

--- /hc tutorial <tab> (and the old /hc tour, unlisted): that tab's tutorial. True when it found the tab; with no
--- name, the open tab's. An unknown name prints the tab names.
function Help.TutorialByName(rest)
  local id = find(rest)
  if id and defs[id] then Help.Tour(id, 1); return true end
  local names = {}
  for k in pairs(defs) do names[#names + 1] = tabTitle(k):lower() end
  table.sort(names)
  ns.Print(L["/hc tutorial <tab>: %s"], table.concat(names, ", "))
  return false
end
ns.AddSlash("tour", function(rest) Help.TutorialByName(rest) end)
