-- The Ledger window (DESIGN §4.1, the "Look" layer): income by source, spending by sink, net, gold owned, gold per
-- active hour; for today, this week, month, year or lifetime; this character or the account.
-- A Hard Counters window ("hcfarm:ledger"): a tab of the shared Hard Counters window; Hard Counters gives it the
-- frame, Escape and BlizzMove. /hc ledger toggles it.
-- Only Hard Counters' public API. Small dimensions (≤ 16 members, open buckets), so plain Query is fine here.
-- (2026-12-18, Sword Coast step 8) Drawn with the public kit, HardCounters:Kit() (docs/API.md §10), on parchment:
-- the periods are joined tabs, Character / Account a toggle, Income and Spending two boxes of rows, the three
-- totals boxed numbers, and everything says what it is when pointed at (the Ledger had no tooltip at all). Each
-- refresh draws the page again (immediate mode): a box is as tall as its rows, and what a period lacks says so.
-- luacheck: no max line length (tooltips and help: one sentence, one string)
local ADDON, ns = ...

local HC = HardCounters
if not (HC and ns.ID and HC.Supports and HC:Supports("windows")) then return end

local ID = ns.ID
local WINDOW = "hcfarm:ledger"
local TRACKER = "hcfarm:ledger"
local GROUND = "parchment"                      -- (a page you read)
local K = HC:Supports("kit") and HC.Kit and HC:Kit() or nil
local format, floor, max, min = string.format, math.floor, math.max, math.min
local PERIODS = {
  { key = "day", label = "Today" }, { key = "thisweek", label = "This week" }, { key = "month", label = "This month" },
  { key = "year", label = "This year" }, { key = "lifetime", label = "Lifetime" },
}
local LABELS = {
  loot = "Loot", quest = "Quests", vendor = "Vendor", mail = "Mail", ah = "Auction house", trade = "Trade",
  other = "Other", repair = "Repairs", training = "Training", travel = "Travel", none = "Unknown",
  alts = "Your characters",
}
-- what each source or sink is, for its row's tooltip
local WHAT = {
  loot = "Coins picked up from what you killed or opened.",
  quest = "Money a quest paid you.",
  vendor = "Money from selling to a vendor, or spent buying from one.",
  mail = "Money that came or went by mail.",
  ah = "Sales at the auction house, or bids, buyouts and deposits there.",
  trade = "Money given or received in a trade with another player.",
  other = "Money that moved with no window open to explain it.",
  repair = "What repairs cost.",
  training = "What a trainer charged.",
  travel = "Flight paths and other fares.",
  none = "Money that moved before the Ledger could tell why.",
  alts = "Money mailed between your own characters. It moved; nobody earned or spent it. The account view leaves it out.",
}
local INFERRED = { vendor = true, mail = true, ah = true, trade = true, repair = true, training = true, travel = true }
local ROWS = 10                                 -- the most rows a column shows
local TAB_W, SCOPE_W = 84, 110
local MIN_W, MIN_H = 12 + #PERIODS * TAB_W + 12 + SCOPE_W + 12, 430
local ROW_OPTS = { valueWidth = 124 }

-- an amount with the game's coin icons (the user, 2026-12-18: "could we use copper/silver/gold icons in currency
-- values?"); a Hard Counters older than the icons answers with the letters
local function money(copper) return HC:FormatMoney(copper, true) end

local win
local state = { period = 1, account = false }

local function q(view, overrides)
  local rows = HC:Query(view, overrides)
  return rows
end

--- The account view leaves money between your own characters out (FM-16): it moved, nobody earned or spent it.
--- Drops the "alts" row from `rows` and takes it off the total, in place.
local function withoutAlts(rows)
  if not rows then return rows end
  for i = #rows, 1, -1 do
    if rows[i].label == "alts" then
      rows.total = (rows.total or 0) - (rows[i].value or 0)
      table.remove(rows, i)
    end
  end
  return rows
end
ns.LedgerWithoutAlts = withoutAlts

local function periodWord() return PERIODS[state.period].label:lower() end

-- a row's tooltip: what the source is, its amount, and that it is inferred when it is
local function rowTip(room)
  local key = room.ledgerKey
  if not key then return nil end
  return { title = LABELS[key] or tostring(key), kind = room.ledgerIn and "Income" or "Spending",
    text = WHAT[key] or "Money the Ledger filed under this name.",
    rows = { { PERIODS[state.period].label, money(room.ledgerValue) } },
    caution = INFERRED[key] and "Inferred from the window that was open when the money moved (the *)." or nil,
    anchor = "ANCHOR_RIGHT" }
end

local TOTAL_TIP = {
  ["in"] = { title = "In", text = "Everything that came in over the period, all sources together." },
  out = { title = "Out", text = "Everything you spent over the period, all sinks together." },
  net = { title = "Net", text = "In, less out: what the period left you with." },
  owned = { title = "Gold owned", text = "What you had at the end of the period (now, for a period still running)." },
  twa = { title = "Time-weighted", text = "Your gold averaged over the period, each amount weighted by how long you held it." },
  rate = { title = "Gold per active hour", text = "Gold in for each hour you were at the keyboard in the period: time away does not count." },
  active = { title = "Active time", text = "How long you were at the keyboard in the period." },
}

local function refresh()
  if not (win and win:IsShown() and win.page) then return end
  local p, M = win.page, K.M
  local w = win:GetWidth()
  if type(w) ~= "number" or w < MIN_W then w = MIN_W end
  -- off (the player switched the Ledger off: it starts on since 2026-12-17): what that means, and the way back,
  -- in place of the numbers (TRACKERS_AND_BOARDS §2.2)
  local on = not HC.IsTrackerOn or HC:IsTrackerOn(TRACKER)
  win.tabs:SetShown(on)
  win.scopeBtn:SetShown(on)
  win.onBtn:SetShown(not on)
  p:Begin()
  if not on then
    p:Text("head", M.margin, M.margin, w - 2 * M.margin, "The Ledger is off")
    p:Para(M.margin, M.margin + 24, min(w - 2 * M.margin, 560), 76,
      "You switched its tracker off. Turning it on keeps daily history for money in and out (Hard Counters' gold counters), "
      .. "so the Ledger can show today, this week, month, year and lifetime by source. History starts when you turn it on: "
      .. "nothing before that can be filled in. About 20 KB a month.")
    p:Finish()
    return
  end
  local per = PERIODS[state.period]
  local o = { grain = per.key, entity = state.account and "account" or nil }
  local inc = q("hcfarm:ledger.in", o)
  local out = q("hcfarm:ledger.out", o)
  if state.account then inc, out = withoutAlts(inc), withoutAlts(out) end
  local nIn, nOut = min(ROWS, inc and #inc or 0), min(ROWS, out and #out or 0)
  win.used = max(nIn, nOut)
  -- Income on the left half, Spending on the right; both as tall as the longer one, never empty-handed
  local n = max(1, win.used)
  local half = floor((w - 2 * M.margin - M.gap) / 2)
  local y = M.margin + M.control + 10
  local boxH = M.cap + n * M.row + 6
  local function column(x, caption, rows, count, isIn)
    p:Box(x, y, half, boxH, caption:upper())
    if count == 0 then
      p:Text("body", x + M.pad, y + M.cap + 2, half - 2 * M.pad,
        format(isIn and "Nothing came in %s." or "Nothing spent %s.", per.key == "lifetime" and "yet" or periodWord()), "LEFT", "faint")
      return
    end
    for i = 1, count do
      local r = rows[i]
      local ry = y + M.cap + (i - 1) * M.row
      local name = LABELS[r.label] or tostring(r.label)
      p:Row(x + M.pad, ry, half - 2 * M.pad, INFERRED[r.label] and (name .. "*") or name, money(r.value), ROW_OPTS)
      local room = p:Hover(x + 1, ry, half - 2, M.row, rowTip)
      room.ledgerKey, room.ledgerValue, room.ledgerIn = r.label, r.value, isIn
    end
  end
  column(M.margin, "Income", inc, nIn, true)
  column(M.margin + half + M.gap, "Spending", out, nOut, false)
  y = y + boxH + M.gap
  -- the three totals: boxed numbers
  local tin, tout = inc and inc.total or 0, out and out.total or 0
  local net = tin - tout
  local third = floor((w - 2 * M.margin - 2 * M.gap) / 3)
  local function total(i, caption, text, colour, tip)
    local x = M.margin + (i - 1) * (third + M.gap)
    p:Box(x, y, third, 56, caption)
    p:Text("mid", x + 4, y + M.cap + 10, third - 8, text, "CENTER", colour)
    p:Hover(x + 1, y + 1, third - 2, 54, tip)
  end
  total(1, "IN", money(tin), nil, TOTAL_TIP["in"])
  total(2, "OUT", money(tout), nil, TOTAL_TIP.out)
  total(3, "NET", (net >= 0 and "+" or "") .. money(net), net >= 0 and "good" or "bad", TOTAL_TIP.net)
  win.inTotal, win.outTotal, win.net = tin, tout, net
  y = y + 56 + M.gap
  -- what you own, and what an hour of play brought
  local owned = q({ counter = ID.owned, measure = "last", grain = per.key, entity = o.entity })
  local twa = q({ counter = ID.owned, measure = "twa", grain = per.key, entity = o.entity })
  local ph = q("hcfarm:goldph.today", o)
  local full = w - 2 * M.margin
  local colW = floor((full - 2 * M.pad - 16) / 2)
  p:Box(M.margin, y, full, M.cap + 2 * M.row + 6, "GOLD")
  local function cell(col, line, label, value, tip)
    local x = M.margin + M.pad + col * (colW + 16)
    local ry = y + M.cap + line * M.row
    p:Row(x, ry, colW, label, value, ROW_OPTS)
    p:Hover(x - M.pad + 1, ry, colW + M.pad, M.row, tip)
  end
  cell(0, 0, "Gold owned", money(owned and owned.total), TOTAL_TIP.owned)
  cell(0, 1, "Time-weighted", money(twa and twa.total), TOTAL_TIP.twa)
  cell(1, 0, "Gold per active hour", ph and ph.total and money(ph.total) or "-", TOTAL_TIP.rate)
  cell(1, 1, "Active time", HC:FormatDuration(ph and ph.activeSeconds or 0), TOTAL_TIP.active)
  y = y + M.cap + 2 * M.row + 6 + 6
  p:Caption(M.margin, y, full, "* INFERRED FROM THE WINDOW THAT WAS OPEN", "RIGHT")
  p:Finish()
  win.tabs:Select(state.period)
  win.scopeBtn:SetState(state.account and "Account" or "Character", state.account)
end
ns.RefreshLedger = refresh

local function build(f)
  win = f
  if not K then
    -- a Hard Counters without the kit (older than this pack, or updated while the game was running): say so
    local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("TOPLEFT", 16, -16)
    fs:SetPoint("TOPRIGHT", -16, -16)
    fs:SetJustifyH("LEFT")
    fs:SetText("The Ledger needs a newer Hard Counters than the one running. If you just updated: quit the game fully "
      .. "and start it again (a /reload loads the changed files, not the new ones).")
    return
  end
  local p, M = K.Ground(f, GROUND), K.M
  f.page = p
  local labels, tips = {}, {}
  for i, per in ipairs(PERIODS) do
    labels[i] = per.label
    tips[i] = { title = per.label, kind = "Period", text = "Show the Ledger for this period.",
      caution = per.key == "thisweek" and "Options, in Hard Counters, says whether a week is Monday to Sunday or from reset to reset." or nil,
      click = "Click: show it." }
  end
  f.tabs = K.Tabs(p, labels, function(i) state.period = i; refresh() end, { width = TAB_W, tips = tips, ground = GROUND })
  f.tabs:SetPoint("TOPLEFT", p, "TOPLEFT", M.margin, -M.margin)
  f.periodBtns = f.tabs.buttons
  f.scopeBtn = K.Toggle(p, function() return { title = "Whose money", kind = "Toggle",
    state = state.account and "Now: the whole account" or "Now: this character", on = state.account,
    text = "This character, or every character of yours together. The account view leaves out money mailed between your own characters.",
    click = state.account and "Click: this character only." or "Click: the whole account." } end,
    function() state.account = not state.account; refresh() end, { width = SCOPE_W, ground = GROUND })
  f.scopeBtn:SetPoint("TOPRIGHT", p, "TOPRIGHT", -M.margin, -M.margin)
  f.onBtn = K.Action(p, "Turn it on", { title = "Turn it on", text = "Switch the Ledger's tracker back on. It keeps daily history from now.",
    click = "Click: turn it on." }, function() HC:SetTrackerOn(TRACKER, true); refresh() end, { width = 120, ground = GROUND })
  f.onBtn:SetPoint("TOPLEFT", p, "TOPLEFT", M.margin, -(M.margin + 24 + 80))
  f.onBtn:Hide()
  f.offPanel = f.onBtn                           -- (its name before the kit: shown while the Ledger is off)
  f:SetScript("OnSizeChanged", refresh)
end

if HC.RegisterCallback then
  HC.RegisterCallback(ns, "HC_TRACKERS_CHANGED", function() refresh() end)
end

HC:RegisterWindow(WINDOW, {
  title = "Ledger", icon = "Interface\\Icons\\INV_Misc_Coin_01",   -- (an icon tab on Hard Counters 0.2.1 and later)
  about = "Your money by where it came from and where it went, for the period you pick.",   -- (the header's line, 0.4.0)
  width = MIN_W + 20, height = MIN_H, minWidth = MIN_W, minHeight = MIN_H,
  build = build, onShow = refresh,
})

function ns.ToggleLedger() HC:ToggleWindow(WINDOW) end

local function command(msg)
  msg = (msg or ""):lower():gsub("%s+", "")
  if msg == "runs" and HC.ToggleRunList then HC:ToggleRunList() else ns.ToggleLedger() end
end

HC:RegisterSlash("ledger", command, "show or hide Farmer's Ledger", "Farmer")

-- This tab's help and tour (Hard Counters' Help button): change them with the tab.
if HC.RegisterWindowHelp then
  HC:RegisterWindowHelp(WINDOW, {
    what = "The Ledger is your money by where it came from and where it went: loot, quests, vendors, mail, the auction house, repairs, training, travel. It reads the history Farmer's Ledger tracker keeps.",
    can = {
      "Pick the period with the tabs on top: {Today}, {This week}, {This month}, {This year}, {Lifetime}. The open one is filled.",
      "The switch at the top right says {Character} or {Account}: click it to see one character or all of them together.",
      "Read {Income} and {Spending} side by side, with what came in, what went out and the net boxed under them, then the gold you own and your gold per active hour.",
      "Point at any line or number: it says what it is. A * marks a source the Ledger inferred from the window that was open.",
    },
    effect = "The Ledger needs its tracker on with history (it keeps daily history by itself): it shows days and weeks, which a board without history can't. Money you mail between your own characters is left out of the account view.",
    tour = {
      { title = "Two columns", text = "{Income} on the left, {Spending} on the right, each split by source. Under them: totals in and out, the net, what you own now and your gold per active hour for the period." },
      { title = "Period and scope", text = "The tabs on top choose the period, from {Today} to {Lifetime}. The switch at the top right says this {Character} or the whole {Account}." },
    },
  })
end
