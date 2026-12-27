-- The New board dialog (DESIGN §17.4, HC-68). Every way to make a board opens it: the Boards tab, the launcher, a
-- board's [+] menu, Options, `/hc board new` without a name. Fields: Name (required, at most 24 letters, unique
-- ignoring case: a taken name suggests "<name> 2"; it shows the `/hc board` command that will toggle it), Start from
-- (presets by pack, your presets, Empty board, Copy of a board: its own tiles, not shared; this character's boards,
-- then each other character's and 0.2's shared ones, HC-74; a dropdown), Put it on my HUD (ticked unless the player
-- unticks it since 0.7.4, the user: "it should initially appear on HUD"; v8 had it the other way round) and, under it,
-- when it shows there (in combat, in instances, only during runs: the board's own rules). Create with the HUD ticked
-- puts the board on screen with one flash, in a spot that covers nothing (Boards.PlaceNew), an empty one in edit mode;
-- unticked, the board is in the Overview and Boards tabs only. Enter creates, Escape cancels. DIALOG strata, above
-- everything of ours but menus.
-- (2026-12-18, Sword Coast step 6) A K.Dialog on parchment: each field under its caption, the name a K.Field, Start
-- from a menu button, the four ticks bare toggles (each with a tooltip: they had none), Create and Cancel plates.
-- (2026-12-18, the first look) On leather, not paper: it opens over the Boards tab, a list you work in, and a
-- popup takes the ground of what it opens over ("popup panels should probably follow the theme of their parent
-- panels"). And Start from comes first, Name second ("start from should come before name"): you say what the board
-- is, and the name follows from it until you type one of your own.
-- luacheck: no max line length (tooltips: one sentence, one string)
local ADDON, ns = ...

local L, K = ns.L, ns.Kit
local format = string.format
local GROUND = "leather"                -- (it opens over the Boards tab)

local Dialog = {}
ns.BoardDialog = Dialog

local f
-- { kind = "preset", key } | { kind = "empty" } | { kind = "copy", board, from = its store, who = its character }
-- (from and who only for another character's board or 0.2's shared ones)
local choice = { kind = "empty" }
local nameTouched = false               -- the player typed a name: picking a start no longer replaces it
local rules = { combat = true, instance = true, runOnly = false, hud = true }

local function BM() return ns.BoardModel end

local WHY = {
  empty = "A board needs a name.",
  long = "At most 24 letters.",
  taken = "Another board has this name. Try %s.",
}

local function trim(s) return ((s or ""):match("^%s*(.-)%s*$")) end

local function startText()
  if choice.kind == "empty" then return L["Empty board"] end
  if choice.kind == "copy" then
    local s = format(L["Copy of %s"], choice.board.name)
    return choice.who and (s .. " (" .. choice.who .. ")") or s
  end
  local p = BM().Preset(choice.key)
  return p and p.name or "?"
end

local function suggested()
  if choice.kind == "copy" then return choice.board.name end
  if choice.kind == "preset" then
    local p = BM().Preset(choice.key)
    if p then return p.name end
  end
  return L["Board"]
end

--- The name's state under the field: the command that will toggle the board, or why it can't be created.
local function validate()
  local name = f.name:GetText() or ""
  local ok, why = BM().CheckName(name)
  if ok then
    f.note:SetText(format(L["/hc board %s will put it on or off your HUD."], trim(name):lower()))
    f.note:SetTextColor(K.Color("faint", GROUND))
  else
    local msg = L[WHY[why] or "?"]
    if why == "taken" then msg = format(msg, BM().FreeName(name)) end
    f.note:SetText(msg)
    f.note:SetTextColor(K.Color("bad", GROUND))
  end
  f.create:SetUsable(ok)
  return ok
end

local function setName(text)
  f.quiet = true
  f.name:SetText(text)
  f.quiet = false
  validate()
end

local function setChoice(c)
  choice = c
  f.start:SetText(startText())
  if not nameTouched then setName(BM().FreeName(suggested())) else validate() end
end

local function startItems()
  local items = {}
  for _, g in ipairs(BM().PresetGroups()) do
    local function entry(key, indent)
      local p = BM().Preset(key)
      return { text = indent .. p.name, checked = choice.kind == "preset" and choice.key == key, tip = p.tip and L[p.tip] or nil,
        func = function() setChoice({ kind = "preset", key = key }) end }
    end
    if g.more then
      -- (HC-57, 2026-11-24) a long group, such as the other classes' boards: one submenu. (0.5.0) A class's boards
      -- under a title row with its name ("Warrior", then Warrior (Tank), Warrior (Melee damage)).
      local sub, last = {}, nil
      for _, key in ipairs(g.keys) do
        local cls = BM().Preset(key).class
        if cls and cls ~= last then sub[#sub + 1] = { text = L[BM().ClassWord(cls)], title = true } end
        last = cls
        sub[#sub + 1] = entry(key, cls and "  " or "")
      end
      items[#items + 1] = { text = "  " .. L[g.title], sub = sub }
    else
      items[#items + 1] = { text = L[g.title], title = true }
      for _, key in ipairs(g.keys) do items[#items + 1] = entry(key, "  ") end
    end
  end
  items[#items + 1] = { text = L["Other"], title = true }
  items[#items + 1] = { text = "  " .. L["Empty board"], checked = choice.kind == "empty",
    tip = L["Opens for editing: add numbers with its [+]"], func = function() setChoice({ kind = "empty" }) end }
  local copies = {}
  local function isChosen(b) return choice.kind == "copy" and choice.board == b end
  for _, b in ipairs(BM().Store().list) do
    copies[#copies + 1] = { text = b.name, checked = isChosen(b), func = function() setChoice({ kind = "copy", board = b }) end }
  end
  -- (HC-74) another character's boards, or 0.2's shared ones: a copy of your own, to change as you like
  for _, o in ipairs(BM().OtherBoards()) do
    local who = o.shared and L[o.name] or o.name
    local sub = {}
    for _, b in ipairs(o.boards) do
      if type(b) == "table" and type(b.name) == "string" then
        sub[#sub + 1] = { text = b.name, checked = isChosen(b),
          func = function() setChoice({ kind = "copy", board = b, from = o.store, who = who }) end }
      end
    end
    if #sub > 0 then copies[#copies + 1] = { text = who, sub = sub } end
  end
  if #copies > 0 then
    items[#items + 1] = { text = "  " .. L["Copy of a board"], sub = copies,
      tip = L["Its tiles, as copies of their own: changing one board doesn't change the other."] }
  end
  return items
end

--- The rules under "Put it on my HUD" only matter there: faint, and no click, while it is off.
local function syncRules()
  for _, c in ipairs(f.checks) do c:SetUsable(rules.hud) end
end

-- what each tick is for (a tick had no tooltip before the kit)
local TICK_TIP = {
  hud = "Ticked: the board is on your screen while you play. Not ticked: it is made in this window only (the Boards tab), and its On HUD switch there puts it on screen later.",
  combat = "Ticked: the board stays on screen in a fight. Not ticked: it hides while you fight.",
  instance = "Ticked: the board shows in dungeons and raids too. Not ticked: it hides there.",
  runOnly = "Ticked: the board shows only while a dungeon run is going, from the door to the way out.",
}

local function check(parent, label, y, key, x)
  local c = K.Toggle(parent, function(self) return { title = label, kind = L["Tick"],
    state = self.kitOn and L["Now: ticked"] or L["Now: not ticked"], on = self.kitOn and true or false, text = L[TICK_TIP[key]],
    warn = (key ~= "hud" and not rules.hud) and L["Only matters on the HUD: tick Put it on my HUD first."] or nil,
    click = L["Click: tick or untick it."] } end,
    function(self)
      rules[self.key] = not rules[self.key]
      self:SetChecked(rules[self.key])
      if self.key == "hud" then syncRules() end
    end, { width = 338 - (x or 0), ground = GROUND, bare = true, steady = true })
  c:SetState(label, false)
  c:SetPoint("TOPLEFT", parent, "TOPLEFT", K.M.margin + (x or 0), -y)
  c.key = key
  return c
end
local function create()
  if not validate() then return nil end
  local name = trim(f.name:GetText())
  local M = BM()
  local b
  if choice.kind == "copy" and choice.board then b = M.Duplicate(choice.board, name, choice.from, rules.hud)
  else b = M.Create(choice.kind == "preset" and choice.key or nil, { name = name, shown = rules.hud }) end
  b.show = b.show or {}
  local fade = b.show.combat == "fade"
  b.show.combat = rules.combat and (fade and "fade" or "show") or "hide"
  b.show.instance = rules.instance and "show" or "hide"
  b.show.runOnly = rules.runOnly and true or false
  b.shown = rules.hud and true or false            -- (no place yet: it gets a free spot as it is first drawn)
  f:Hide()
  if ns.Boards then ns.Boards.Created(b, choice.kind == "empty") end
  return b
end
Dialog.Create = create

local function build()
  f = K.Dialog("HardCountersNewBoard", { width = 380, height = 316, ground = GROUND, title = L["New board"] })
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
  local p, M = f.inside, K.M
  local W = 338
  local function caption(text, y)
    local s = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    K.Face(s, "cap", GROUND)
    s:SetTextColor(K.Color("faint", GROUND))
    s:SetPoint("TOPLEFT", p, "TOPLEFT", M.margin, -y)
    s:SetText(text)
    return s
  end
  caption(L["NAME"], 58)
  f.name = K.Field(p, function() return { title = L["Name"],
    text = L["What the board is called: at most 24 letters, and no two boards share a name."],
    hints = { L["Enter: create the board."], L["Escape: close, nothing is made."] } } end,
    { width = W, ground = GROUND, maxLetters = BM().NAME_MAX })
  f.name:SetPoint("TOPLEFT", p, "TOPLEFT", M.margin, -72)
  f.name:SetScript("OnTextChanged", function()
    if not f.quiet then nameTouched = true end
    validate()
  end)
  f.name:SetScript("OnEnterPressed", function() create() end)
  f.name:SetScript("OnEscapePressed", function() f:Hide() end)
  f.note = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  K.Face(f.note, "body", GROUND)
  f.note:SetPoint("TOPLEFT", p, "TOPLEFT", M.margin + 2, -98)
  f.note:SetWidth(W - 4)
  f.note:SetJustifyH("LEFT")
  caption(L["START FROM"], 10)
  -- a menu button (it was a plain button that didn't look like one: the user, 2026-11-25)
  f.start = K.MenuButton(p, "", function() return { title = L["Start from"], kind = L["Menu"],
    text = L["What the board starts with: a ready-made board, nothing, or a copy of another board. The name below follows your pick until you type one."],
    click = L["Click: the list."] } end,
    function(self) ns.Menu.Show(self, startItems()) end, { width = W, ground = GROUND })
  f.start:SetPoint("TOPLEFT", p, "TOPLEFT", M.margin, -24)
  caption(L["WHERE"], 122)
  f.hud = check(p, L["Put it on my HUD (on screen while I play)"], 136, "hud")
  f.checks = {
    check(p, L["in combat"], 158, "combat", 20),
    check(p, L["in instances"], 180, "instance", 20),
    check(p, L["only during a dungeon run"], 202, "runOnly", 20),
  }
  f.create = K.Action(p, L["Create"], function() return { title = L["Create"],
    text = L["Make the board as set above. It appears in the Boards tab, and on your HUD if the box is ticked."] } end,
    function() create() end, { width = 90, ground = GROUND })
  f.create:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -M.margin, M.margin)
  f.cancel = K.Action(p, L["Cancel"], function() return { title = L["Cancel"], text = L["Close the dialog; nothing is made."] } end,
    function() f:Hide() end, { width = 90, ground = GROUND })
  f.cancel:SetPoint("RIGHT", f.create, "LEFT", -M.gap, 0)
  f:SetScript("OnHide", function() if ns.Menu then ns.Menu.Hide() end end)
end
--- Open the dialog. opts: { preset = key } or { copy = board, from = its store, who = its character's name } to start
--- from; nil: the first of Hard Counters' presets. opts.hud = false: "Put it on my HUD" starts unticked (0.7.4: ticked
--- from every opener otherwise). The name starts as the start's name, made free.
function Dialog.Open(opts)
  opts = opts or {}
  if not K then                                               -- (Kit.lua not read yet: a full restart of the game)
    if ns.Print then ns.Print(L["Hard Counters was updated while the game was running: quit the game fully and start it again, then New board... works."]) end
    return nil
  end
  if not f then build() end
  nameTouched = false
  rules.combat, rules.instance, rules.runOnly, rules.hud = true, true, false, opts.hud ~= false
  for _, c in ipairs(f.checks) do c:SetChecked(rules[c.key]) end
  f.hud:SetChecked(rules.hud)
  syncRules()
  if opts.copy then
    setChoice({ kind = "copy", board = opts.copy, from = opts.from, who = opts.who })
  elseif opts.empty then
    setChoice({ kind = "empty" })
  else
    local key = opts.preset
    if not (key and BM().Preset(key)) then key = BM().PRESET_ORDER[1] end
    setChoice(key and { kind = "preset", key = key } or { kind = "empty" })
  end
  f:Show()
  f:Raise()
  f.name:SetFocus()
  f.name:HighlightText()
  return f
end

function Dialog.Frame() return f end
function Dialog.Choice() return choice end
function Dialog.Rules() return rules end
