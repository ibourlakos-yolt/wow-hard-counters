-- The playtest quests, as a quest log (the user, 2026-12-07: playtests as quests, and "make it look really cool an
-- easter egg of our addon"; 2026-12-08: no tab of its own, "part of the problems and feedback tab"). It is the
-- second face of the Problems & Feedback tab (UI/ReportTab.lua: the Quests button there, or /hc quests), drawn over
-- the whole tab. It reads like the game's quest log: the quests down the left by category ("!" to take, "?" taken,
-- a tick turned in, grey for the ones still to come), the chosen quest on parchment on the right: what to do, how
-- we'll know, what it earns.
--   Accept              takes the quest (five at most): from then on /hc report names it (Core/Quests.lua)
--   Turn in             back to the report's face: the report to copy, and the site's address
--   I sent it           marks it turned in (the player's word: nothing is sent or checked from here)
--   Back to the report  the tab's other face
-- The quests are the site's (site/data/quests.json) as of this version, in Core/QuestData.lua. Plain frames only:
-- buttons, font strings, two scroll frames and Widgets.VScroll, as the Guide tab.
-- luacheck: no max line length (prose: one sentence, one string)
local ADDON, ns = ...

local L, Wd, Q, W, K = ns.L, ns.Widgets, ns.Quests, ns.wow, ns.Kit
local format, floor, max, min = string.format, math.floor, math.max, math.min

local LEFT_W, TOP_H, ROW_H, HEAD_H, FOOT_H = 236, 34, 20, 26, 62
-- (2026-12-18) the whole face is parchment, in the Sword Coast kit's roles (UI/Kit.lua): ink, the name colour for
-- headings, the bad colour for a warning, faint ink. The codes after "or" are what this page used before the kit.
local GROUND = "parchment"
local function code(role, was) return K and K.Code(role, GROUND) or was end
local function rgb(role, r, g, b)
  if K then r, g, b = K.Color(role, GROUND) end
  return { r, g, b }
end
local INK, HEAD, WARN, FAINT = code("text", "|cff2e1c0a"), code("name", "|cff5c1a00"), code("bad", "|cff8c0000"),
  code("faint", "|cff6b5a3e")
local ICON = {
  available = "Interface\\GossipFrame\\AvailableQuestIcon",
  accepted = "Interface\\GossipFrame\\ActiveQuestIcon",
  done = "Interface\\RaidFrame\\ReadyCheck-Ready",
  soon = "Interface\\GossipFrame\\AvailableQuestIcon",
}
local TINT = {                                      -- a row's title, by the quest's state (on paper)
  available = rgb("name", 0.36, 0.10, 0), accepted = rgb("text", 0.18, 0.11, 0.04), done = rgb("good", 0.10, 0.36, 0.10),
  soon = rgb("faint", 0.46, 0.38, 0.26),
}
local PROOF = {
  report = "Your report shows it: nothing to write.",
  you = "Tell us what you saw, in the form's \"What did you see?\" box.",
  both = "Your report shows part of it. Tell us the rest in the form's \"What did you see?\" box.",
}

local content, current, said
local rows = {}

local function day(t) return W.date and W.date("%Y-%m-%d", t) or tostring(t) end
local function head(s) return "\n" .. HEAD .. s .. "|r" end

---------------------------------------------------------------------------
-- The chosen quest, as text for the parchment
---------------------------------------------------------------------------

-- an accepted quest this version's list doesn't have (taken from chat by its number: newer than the addon)
local function unknownDetail()
  return INK .. L["This quest isn't in this version's list: it is newer than your Hard Counters. Its objectives are on the site's Quests page. Your report names it all the same."] .. "|r"
end

local function detail(q)
  local state = Q.State(q.id)
  local retired = q.status == "retired"
  local out = {}
  -- (a retired quest keeps only its number and title in the list: every other field may be missing)
  if q.why then out[#out + 1] = INK .. L[q.why] .. "|r" end
  if retired then
    -- (2026-12-18, the user: "Nothing new added" to the Hall of legends once a quest retires; Your data says so)
    out[#out + 1] = INK .. L["This quest has retired: we know enough, and a report on it earns nothing new. Everyone who earned points on it is in the Hall of legends."] .. "|r"
  end
  if #(q.steps or {}) > 0 then
    out[#out + 1] = head(L["Objectives"])
    for i, s in ipairs(q.steps) do out[#out + 1] = format("%s%d. %s|r", INK, i, L[s]) end
  end
  if q.stop then out[#out + 1] = "\n" .. WARN .. L["Stop:"] .. " " .. L[q.stop] .. "|r" end
  if state ~= "soon" and not retired then
    out[#out + 1] = head(L["How we'll know"])
    out[#out + 1] = INK .. L[PROOF[q.proof] or PROOF.both] .. "|r"
    local needs, off = Q.Needs(q.id), Q.TrackersOff(q.id)
    if #needs > 0 or #off > 0 then out[#out + 1] = head(L["You'll need"]) end
    if #needs > 0 then
      out[#out + 1] = INK .. format(L["%s, ticked in the Packs tab."], table.concat(needs, ", ")) .. "|r"
      local missing = Q.Missing(q.id)
      if #missing > 0 then
        out[#out + 1] = WARN .. format(L["Not loaded now: %s. Tick it in the Packs tab first, or the report can't show this quest."],
          table.concat(missing, ", ")) .. "|r"
      end
    end
    if #off > 0 then
      out[#out + 1] = WARN .. format(L["Switched off now: %s. Switch it on in the Explorer, under Trackers, or the report can't show this quest."],
        table.concat(off, ", ")) .. "|r"
    end
  end
  if retired then return table.concat(out, "\n") end
  out[#out + 1] = head(L["Rewards"])
  out[#out + 1] = INK .. format(L["%d points if it teaches us something new, %d if it confirms it on another class or setup, %d for a bug we can see. And your name in the Hall of supporters, if you want it there."],
    Q.POINTS.new, Q.POINTS.confirm, Q.POINTS.bug) .. "|r"
  local a
  for _, e in ipairs(Q.Accepted()) do if e.id == q.id then a = e end end
  local d = Q.Done(q.id)
  if a then
    out[#out + 1] = "\n" .. FAINT .. format(L["Accepted %s. Played it? Turn in opens the report to copy."], day(a.t)) .. "|r"
  elseif state == "soon" then
    out[#out + 1] = "\n" .. FAINT .. L["Not open yet: it opens in the beta its checks ship in."] .. "|r"
  end
  if d then out[#out + 1] = FAINT .. format(L["Turned in %s with Hard Counters %s."], day(d.t), tostring(d.hc)) .. "|r" end
  return table.concat(out, "\n")
end

local function meta(q)
  local parts = { q.id }
  if q.minutes then parts[#parts + 1] = format(L["about %d minutes"], q.minutes) end
  if q.who then parts[#parts + 1] = L[q.who] end
  return table.concat(parts, "  ·  ")
end

---------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------

local function setScroll(off)
  local f = content
  off = max(0, min(floor((off or 0) + 0.5), f.range or 0))
  f.off = off
  f.scroll:SetVerticalScroll(off)
  f.bar:SetOffset(off)
end

local function setListScroll(off)
  local f = content
  off = max(0, min(floor((off or 0) + 0.5), f.listRange or 0))
  f.listOff = off
  f.list:SetVerticalScroll(off)
  f.listBar:SetOffset(off)
end

local function number(v, fallback) return type(v) == "number" and v or fallback end

--- Wrap the parchment's text to its width and work out how far both panes scroll.
local function layout()
  local f = content
  if not f then return end
  local w, h = number(f.scroll:GetWidth(), 0), number(f.scroll:GetHeight(), 0)
  if w < 50 then w = 420 end
  if h < 50 then h = 300 end
  f.text:SetWidth(w - 8)
  f.qTitle:SetWidth(w - 8)
  f.qMeta:SetWidth(w - 8)
  local th = number(f.text.GetStringHeight and f.text:GetStringHeight(), 0)
  f.child:SetSize(w, max(th + 12, 1))
  f.range = max(0, floor(th + 12 - h + 0.5))
  f.bar:SetRange(f.range)
  setScroll(min(f.off or 0, f.range))
  local lh = number(f.list:GetHeight(), 0)
  if lh < 50 then lh = 380 end
  f.listRange = max(0, floor((f.listHeight or 0) - lh + 0.5))
  f.listBar:SetRange(f.listRange)
  setListScroll(min(f.listOff or 0, f.listRange))
end

local function enable(b, on)
  if b.SetUsable then b:SetUsable(on and true or false)        -- (a kit plate: faint, no fill, while it can't act)
  elseif b.SetEnabled then b:SetEnabled(on and true or false)
  elseif on then b:Enable() else b:Disable() end
  b.hcEnabled = on and true or false                    -- (tests)
end

local function say(text)
  said = text
  if content then content.status:SetText(text and (FAINT .. text .. "|r") or "") end
end

local refresh

local function show(id)
  current = id
  said = nil
  if content then content.off = 0 end
  refresh()
end

local REASONS = {
  full = "Your log is full: five quests at most. Turn one in, or abandon one.",
  soon = "That quest isn't open yet.",
  retired = "That quest has retired: we know enough. Thank you all the same.",
  accepted = "You have that quest already.",
  unknown = "That isn't a quest. They look like Q-12.",
}

local function onAccept()
  local id = current
  if not id then return end
  if Q.State(id) == "accepted" then
    Q.Abandon(id)
    say(L["Abandoned. It is back in the list whenever you want it."])
  else
    local ok, why = Q.Accept(id)
    say(ok and L["Accepted. Play it as the objectives say; your next report will carry this quest's name."]
      or L[REASONS[why] or REASONS.unknown])
  end
  refresh()
  if ns.RefreshQuestCall then ns.RefreshQuestCall() end   -- (the report's line, and the tab's "?")
end

local function onSent()
  local id = current
  if not (id and Q.TurnedIn(id)) then return end
  say(L["Thank you. We read every report ourselves, so points can take a few days."])
  refresh()
  if ns.RefreshQuestCall then ns.RefreshQuestCall() end
end

--- One row of the list: a category's name, or a quest (icon, title, minutes).
local function row(f, i)
  local r = rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, f.listChild)
  r:SetSize(LEFT_W - 4, ROW_H)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(14, 14)
  r.icon:SetPoint("LEFT", 6, 0)
  r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  K.Face(r.label, "body", GROUND)
  r.label:SetPoint("LEFT", 24, 0)
  r.label:SetPoint("RIGHT", -4, 0)
  r.label:SetJustifyH("LEFT")
  if r.label.SetWordWrap then r.label:SetWordWrap(false) end
  -- a row you click: a wash under the mouse, and the open quest keeps its own
  r.wash = r:CreateTexture(nil, "HIGHLIGHT")
  r.wash:SetAllPoints()
  r.wash:SetColorTexture(K.Color("hover", GROUND))
  r.sel = r:CreateTexture(nil, "BACKGROUND")
  r.sel:SetAllPoints()
  r.sel:SetColorTexture(K.Color("select", GROUND))
  r.sel:Hide()
  r:SetScript("OnClick", function(self) if self.questId then show(self.questId) end end)
  K.Tip(r, function(self)
    if not self.questId then return nil end
    local q = Q.Get(self.questId)
    return { title = q and (q.id .. " " .. L[q.title]) or self.questId, text = q and q.who and L[q.who] or nil,
      click = L["Click to read it."], anchor = "ANCHOR_RIGHT" }
  end)
  rows[i] = r
  return r
end

--- The accepted quests the list's categories don't show: one that retired since, or one taken from chat by a
--- number this version doesn't know. They get a group of their own, first, so each can be read, abandoned or
--- turned in.
local function elsewhere()
  local out = {}
  for _, e in ipairs(Q.Accepted()) do
    local status = e.quest and e.quest.status
    if status ~= "open" and status ~= "soon" then out[#out + 1] = e end
  end
  return out
end

local function fillList(f)
  local n, y = 0, 4
  local function header(text)
    n = n + 1
    local r = row(f, n)
    r.questId = nil
    r.icon:Hide()
    r.label:SetPoint("LEFT", 6, 0)
    r.label:SetText(HEAD .. text .. "|r")
    r:EnableMouse(false)
    r.sel:Hide()
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 0, -(y + HEAD_H - ROW_H))
    r:Show()
    y = y + HEAD_H
  end
  local function quest(id, title, state)
    n = n + 1
    local r = row(f, n)
    r.questId = id
    r.state = state
    r.icon:SetTexture(ICON[state] or ICON.available)
    if r.icon.SetDesaturated then r.icon:SetDesaturated(state == "soon") end
    r.icon:SetAlpha(state == "soon" and 0.5 or 1)
    r.icon:Show()
    r.label:SetPoint("LEFT", 24, 0)
    local tint = TINT[state] or TINT.available
    r.label:SetTextColor(tint[1], tint[2], tint[3])
    r.label:SetText(title)
    r:EnableMouse(true)
    r.sel:SetShown(id == current)
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", 0, -y)
    r:Show()
    y = y + ROW_H
  end
  local extra = elsewhere()
  if #extra > 0 then
    header(L["Accepted, not in the list"])
    for _, e in ipairs(extra) do quest(e.id, e.quest and L[e.quest.title] or e.id, "accepted") end
  end
  for _, g in ipairs(Q.ByCategory()) do
    header(L[g.category.title])
    for _, q in ipairs(g.quests) do quest(q.id, L[q.title], Q.State(q.id) or "available") end
  end
  for i = n + 1, #rows do rows[i]:Hide() end
  f.rowCount, f.listHeight = n, y + 4
  f.listChild:SetSize(LEFT_W, max(f.listHeight, 1))
end

--- A quest the log can show: one in this version's list, or one that is accepted (whatever its number).
local function known(id) return id ~= nil and (Q.Get(id) ~= nil or Q.State(id) == "accepted") end

local function firstQuest()
  local accepted = Q.Accepted()
  if accepted[1] then return accepted[1].id end
  for _, g in ipairs(Q.ByCategory()) do
    for _, q in ipairs(g.quests) do if q.status == "open" then return q.id end end
  end
  return nil
end

function refresh()
  local f = content
  if not f then return end
  if not known(current) then current = firstQuest() end
  fillList(f)
  local accepted = Q.Accepted()
  local open = 0
  for _, q in ipairs(ns.QuestData and ns.QuestData.quests or {}) do if q.status == "open" then open = open + 1 end end
  f.count:SetText(format(L["%d of %d accepted  ·  %d open"], #accepted, Q.MAX_ACCEPTED, open))
  local q = current and Q.Get(current)
  if q then
    f.qTitle:SetText(L[q.title])
    f.qMeta:SetText(FAINT .. meta(q) .. "|r")
    f.text:SetText(detail(q))
  elseif current then                                   -- accepted, and not in this version's list
    f.qTitle:SetText(current)
    f.qMeta:SetText("")
    f.text:SetText(unknownDetail())
  else
    f.qTitle:SetText(L["No quests in this version"])
    f.qMeta:SetText("")
    f.text:SetText("")
  end
  local state = current and Q.State(current)
  f.accept:SetText(state == "accepted" and L["Abandon"] or L["Accept"])
  enable(f.accept, state == "accepted" or state == "available" or state == "done")
  enable(f.turnin, #accepted > 0)
  enable(f.sent, state == "accepted")
  f.status:SetText(said and (FAINT .. said .. "|r") or "")
  layout()
end

local function build(f)
  if not K then Wd.NeedsRestart(f); return end
  content = f
  K.Ground(f, GROUND)
  local function text(parent, style, role)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    K.Face(fs, style, GROUND)
    fs:SetJustifyH("LEFT")
    if role then fs:SetTextColor(K.Color(role, GROUND)) end
    return fs
  end
  f.title = text(f, "head")
  f.title:SetPoint("TOPLEFT", 8, -9)
  f.title:SetText(L["Quest log"])
  f.back = K.Link(f, L["Back to the report"], function() return { title = L["Back to the report"],
    text = L["The other face of this tab: the report to copy, and where to send it."],
    click = L["Click: the report."] } end,
    function() if ns.ShowReportBox then ns.ShowReportBox() end end, { ground = GROUND })
  f.back:SetPoint("TOPRIGHT", -10, -8)
  f.count = text(f, "body", "faint")
  f.count:SetPoint("RIGHT", f.back, "LEFT", -12, 0)
  f.count:SetJustifyH("RIGHT")

  -- left: the quests, by category
  f.list = CreateFrame("ScrollFrame", nil, f)
  f.list:SetPoint("TOPLEFT", 4, -TOP_H)
  f.list:SetPoint("BOTTOMLEFT", 4, 6)
  f.list:SetWidth(LEFT_W)
  f.listChild = CreateFrame("Frame", nil, f.list)
  f.listChild:SetSize(LEFT_W, 1)
  f.list:SetScrollChild(f.listChild)
  f.list:EnableMouseWheel(true)
  f.list:SetScript("OnMouseWheel", function(_, delta) setListScroll((f.listOff or 0) - (delta or 0) * ROW_H * 3) end)
  f.listBar = K.Scroll(f, setListScroll, { ground = GROUND })
  f.listBar:SetPoint("TOPLEFT", f.list, "TOPRIGHT", 2, 0)
  f.listBar:SetPoint("BOTTOMLEFT", f.list, "BOTTOMRIGHT", 2, 0)

  -- right: the open quest, a field with a hairline round it (the whole face is parchment now: this is its box)
  f.paper = f:CreateTexture(nil, "BORDER")
  f.paper:SetPoint("TOPLEFT", LEFT_W + 22, -TOP_H)
  f.paper:SetPoint("BOTTOMRIGHT", -8, 8)
  f.paper:SetColorTexture(K.Color("field", GROUND))
  K.PaintEdges(K.Edges(f, f.paper, "ARTWORK"), K.Color("rule", GROUND))
  f.qTitle = text(f, "mid")
  f.qTitle:SetPoint("TOPLEFT", f.paper, "TOPLEFT", 16, -14)
  f.qMeta = text(f, "body", "faint")
  f.qMeta:SetPoint("TOPLEFT", f.qTitle, "BOTTOMLEFT", 0, -4)
  f.scroll = CreateFrame("ScrollFrame", nil, f)
  f.scroll:SetPoint("TOPLEFT", f.paper, "TOPLEFT", 12, -62)
  f.scroll:SetPoint("BOTTOMRIGHT", f.paper, "BOTTOMRIGHT", -18, FOOT_H)
  f.child = CreateFrame("Frame", nil, f.scroll)
  f.child:SetSize(1, 1)
  f.scroll:SetScrollChild(f.child)
  f.scroll:EnableMouseWheel(true)
  f.scroll:SetScript("OnMouseWheel", function(_, delta) setScroll((f.off or 0) - (delta or 0) * 48) end)
  f.text = text(f.child, "prose")
  f.text:SetPoint("TOPLEFT", 4, -4)
  f.text:SetJustifyV("TOP")
  if f.text.SetWordWrap then f.text:SetWordWrap(true) end
  f.bar = K.Scroll(f, setScroll, { ground = GROUND })
  f.bar:SetPoint("TOPRIGHT", f.paper, "TOPRIGHT", -3, -62)
  f.bar:SetPoint("BOTTOMRIGHT", f.paper, "BOTTOMRIGHT", -3, FOOT_H)

  -- the field's foot: what just happened, and the three plates
  f.status = text(f, "body", "faint")
  f.status:SetPoint("BOTTOMLEFT", f.paper, "BOTTOMLEFT", 16, 36)
  f.status:SetPoint("BOTTOMRIGHT", f.paper, "BOTTOMRIGHT", -16, 36)
  -- (its label is Accept or Abandon by the quest's state: its tooltip follows; it said Accept for both before)
  f.accept = K.Action(f, L["Accept"], function()
    if current and Q.State(current) == "accepted" then
      return { title = L["Abandon"], kind = L["Action"],
        text = L["Drop this quest: your report stops naming it. Nothing you counted is lost, and you can accept it again."] }
    end
    return { title = L["Accept"], kind = L["Action"],
      text = L["Take this quest. From then on your report says which quests it is for, and counts how often each tracker fired since: counts only. Five quests at most; Abandon drops one."] }
  end, onAccept, { width = 110, ground = GROUND })
  f.accept:SetPoint("BOTTOMLEFT", f.paper, "BOTTOMLEFT", 14, 8)
  f.turnin = K.Action(f, L["Turn in"], function() return { title = L["Turn in"], kind = L["Action"],
    text = L["Back to the report: copy it there and paste it into the site's Diagnostics form. One report carries every quest you have accepted."] } end,
    function() if ns.ShowReportBox then ns.ShowReportBox() end end, { width = 110, ground = GROUND })
  f.turnin:SetPoint("LEFT", f.accept, "RIGHT", 8, 0)
  f.sent = K.Action(f, L["I sent it"], function() return { title = L["I sent it"], kind = L["Action"],
    text = L["Marks this quest as turned in, on your word: nothing is sent or checked from here. Accept it again any time, a new beta is a good reason."] } end,
    onSent, { width = 110, ground = GROUND })
  f.sent:SetPoint("LEFT", f.turnin, "RIGHT", 8, 0)

  f:SetScript("OnSizeChanged", layout)
  refresh()
end

---------------------------------------------------------------------------
-- The panel for UI/ReportTab.lua, and /hc quests
---------------------------------------------------------------------------

local Log = {}
ns.QuestLog = Log

--- Build the panel into a frame of the Problems & Feedback tab (once), and return that frame.
function Log.Attach(frame)
  if not content then build(frame) end
  return content
end

--- The panel has just come on screen: draw it, and measure once its panes have their size.
function Log.Shown()
  refresh()
  C_Timer.After(0, layout)
end

function Log.Content() return content end
function Log.Rows() return rows end
function Log.Current() return current end
function Log.Select(id) if known(id) then show(id) end end
function Log.Refresh() refresh() end

-- (HC-103) while the quests are dormant there is no /hc quests: the command, and /hc help's line, are left out
if not ns.IsDormant("quests") then
ns.AddSlash("quests", function(rest)
  local cmd, arg = (rest or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "accept" or cmd == "abandon" or cmd == "sent" then
    local id = (arg or ""):upper()
    if cmd == "accept" then
      local ok, why = Q.Accept(id)
      ns.Print(ok and format(L["%s accepted: your next report will carry its name."], id) or L[REASONS[why] or REASONS.unknown])
    elseif cmd == "sent" then
      ns.Print(Q.TurnedIn(id) and format(L["%s marked as turned in. Thank you."], id) or L["You haven't accepted that quest."])
    else
      ns.Print(Q.Abandon(id) and format(L["%s abandoned."], id) or L["You haven't accepted that quest."])
    end
    refresh()
    if ns.RefreshQuestCall then ns.RefreshQuestCall() end
  elseif ns.ShowQuests then
    ns.ShowQuests()
  end
end, L["the playtest quests, in the Problems & Feedback tab (also: accept Q-12, abandon Q-12, sent Q-12)"])
end
