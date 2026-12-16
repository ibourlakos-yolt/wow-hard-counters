-- Make the report fixtures for the site's decoder tests (tests/site/hcreport.test.mjs).
-- Each fixture is a real !HCReport:1! string built by the addon's own ns.BuildReport in the test client, packed
-- with LibGranaryDB's CBOR encoder and raw Deflate (WSL's python3 zlib, as tools/decode_report.lua inflates),
-- next to the body it encodes as JSON. The JavaScript decoder must give back exactly that body.
-- Usage, from the repo root in WSL: lua5.1 tests/site/make_fixtures.lua   (Windows: tools\site-fixtures.ps1)
-- Rerun when the report's body changes (Core/Report.lua); commit the .txt and .json files it writes.
package.path = "./?.lua;./tests/?.lua;./tests/helpers/?.lua;" .. package.path

local Env = require("env")

local OUT = "tests/site/fixtures/"

-- JSON in the shape the decoder returns: a table is an array exactly when LibGranaryDB's CBOR encoder makes it one
-- (keys 1..n, nothing else; an empty table is an empty array), map keys become strings
local function isArray(t)
  local n, count = #t, 0
  for k in pairs(t) do
    count = count + 1
    if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then return false end
  end
  return count == n
end

local function jstr(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" end
    return string.format("\\u%04x", c:byte())
  end) .. '"'
end

local function json(v, ind)
  local t = type(v)
  if t == "nil" then return "null" end
  if t == "boolean" then return tostring(v) end
  if t == "number" then
    if v == math.floor(v) and math.abs(v) < 2 ^ 53 then return string.format("%d", v) end
    return string.format("%.17g", v)
  end
  if t == "string" then return jstr(v) end
  assert(t == "table", "can't write a " .. t)
  local inner = ind .. "  "
  local parts = {}
  if isArray(v) then
    if #v == 0 then return "[]" end
    for i = 1, #v do parts[i] = inner .. json(v[i], inner) end
    return "[\n" .. table.concat(parts, ",\n") .. "\n" .. ind .. "]"
  end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  for i, k in ipairs(keys) do parts[i] = inner .. jstr(tostring(k)) .. ": " .. json(v[k], inner) end
  if #parts == 0 then return "[]" end
  return "{\n" .. table.concat(parts, ",\n") .. "\n" .. ind .. "}"
end

local function writeFile(path, text)
  local fh = assert(io.open(path, "wb"))
  fh:write(text)
  fh:close()
end

local function readFile(path)
  local fh = assert(io.open(path, "rb"))
  local s = fh:read("*a")
  fh:close()
  return s
end

local function deflateRaw(raw)
  local zin, zout = os.tmpname(), os.tmpname()
  writeFile(zin, raw)
  local cmd = string.format("python3 -c \"import sys,zlib;c=zlib.compressobj(9,zlib.DEFLATED,-15);"
    .. "open(sys.argv[2],'wb').write(c.compress(open(sys.argv[1],'rb').read())+c.flush())\" '%s' '%s'", zin, zout)
  assert(os.execute(cmd) == 0, "deflate failed (needs python3 in WSL)")
  local z = readFile(zout)
  os.remove(zin); os.remove(zout)
  return z
end

local made = {}

-- awake: dormant features (ns.DORMANT, HC-103) this fixture needs woken, e.g. { "quests" }: while a feature sleeps,
-- the report leaves it out (a dormant quest log puts no body.quests in the report)
local function fixture(name, setup, opts, awake)
  local env = Env.new()
  env.awake = awake
  env:boot()
  local ns = env.ns
  local M = ns.GDB._M
  if setup then setup(env, ns) end
  ns.wow.encodeReport = function(t)
    local raw = M.Codec.cborEncode(t)
    return M.Codec.base64Encode(deflateRaw(raw)), raw
  end
  local str, body = ns.BuildReport(opts)
  -- the storage report inside, decoded here so the test can compare it too
  local granary
  if type(body.granary) == "string" then
    local c, _, b64 = body.granary:match("^!GranaryDBReport:1!([dn]):(%x+):([%w%+/=]*)!End:GranaryDBReport:1!$")
    assert(c == "n", "expected an uncompressed storage report in the test client, got " .. tostring(c))
    granary = assert(M.Codec.cborDecode(M.Codec.base64Decode(b64)))
  end
  -- a paste: text around the string, as it arrives from chat or a forum
  writeFile(OUT .. name .. ".txt", "Here's my report:\n" .. str .. "\nthanks!\n")
  writeFile(OUT .. name .. ".json", json({ body = body, granary = granary or false }, "") .. "\n")
  made[#made + 1] = string.format("%s (%d characters)", name, #str)
end

-- 1. the plain report: no boxes ticked, no Diagnostics
fixture("plain", nil, {})

-- 2. everything ticked, a note with accents and a quote, Diagnostics loaded (fractions, negatives, nested maps,
--    numeric map keys), a warning or two
fixture("full", function(_, ns)
  ns.reportSection = function()
    return {
      v = 1,
      funcs = { GetMoney = { s = "ok", t = "number" }, ["C_Spell.GetSpellInfo"] = { s = "ok", t = "table", n = 12 } },
      events = { PLAYER_MONEY = 3, BAG_UPDATE = 41 },
      strings = { [1] = "LOOT_ITEM_SELF", [5] = "YOU_LOOT_MONEY" },
      samplers = { travel = { zones = { [1429] = 2, [12] = 1 }, ratio = 0.25, drift = -1.5 } },
    }
  end
  ns.Log("warn", "fixture", "a warning from the fixture: %d", 42)
end, { note = "Boards vanished after a reload — \"Gold/h\" stayed at 0, café", name = true, class = true, addons = true })

-- 3. a quest turn-in: two quests accepted in the quest log (Core/Quests.lua), money changing hands since. The quests
--    are dormant in this build (HC-103): woken for this fixture, else the report would carry no body.quests
fixture("quest", function(env, ns)
  assert(not ns.IsDormant("quests"), "the quest fixture needs the quests awake")
  ns.globalSettings = ns.globalSettings or {}
  assert(ns.Quests.Accept("Q-9"))
  env:advance(60)
  assert(ns.Quests.Accept("Q-12"))
  -- what fired since, as an earlier session would have left it (the plain test client loads no pack)
  ns.globalSettings.quests.accepted["Q-12"].seen = { ["hctravel:taxi"] = 1, ["hc:money"] = 3 }
end, { class = true }, { "quests" })

io.write("wrote ", table.concat(made, ", "), " to ", OUT, "\n")
