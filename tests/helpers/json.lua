-- A small JSON reader for the tests (the site's data files: site/data/quests.json). Objects become tables with
-- string keys, arrays become lists, null becomes nil. Strings come back as UTF-8. It reads well-formed JSON and
-- raises on anything else; it is not a validator.
local J = {}

local function utf8(cp)
  if cp < 0x80 then return string.char(cp) end
  if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 0x40), 0x80 + cp % 0x40) end
  return string.char(0xE0 + math.floor(cp / 0x1000), 0x80 + math.floor(cp / 0x40) % 0x40, 0x80 + cp % 0x40)
end

local ESC = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }

function J.decode(s)
  local pos = 1
  local value

  local function fail(what) error(("json: %s at byte %d"):format(what, pos), 0) end
  local function skip() pos = s:find("%S", pos) or (#s + 1) end

  local function str()
    pos = pos + 1                                           -- the opening quote
    local out = {}
    while true do
      local c = s:sub(pos, pos)
      if c == "" then fail("unterminated string") end
      if c == '"' then pos = pos + 1; break end
      if c == "\\" then
        local e = s:sub(pos + 1, pos + 1)
        if e == "u" then
          local cp = tonumber(s:sub(pos + 2, pos + 5), 16)
          if not cp then fail("bad \\u escape") end
          out[#out + 1] = utf8(cp)
          pos = pos + 6
        else
          out[#out + 1] = ESC[e] or e
          pos = pos + 2
        end
      else
        local a, b = s:find('^[^"\\]+', pos)
        out[#out + 1] = s:sub(a, b)
        pos = b + 1
      end
    end
    return table.concat(out)
  end

  function value()
    skip()
    local c = s:sub(pos, pos)
    if c == "{" then
      local t = {}
      pos = pos + 1
      skip()
      if s:sub(pos, pos) == "}" then pos = pos + 1; return t end
      while true do
        skip()
        if s:sub(pos, pos) ~= '"' then fail("expected a key") end
        local k = str()
        skip()
        if s:sub(pos, pos) ~= ":" then fail("expected ':'") end
        pos = pos + 1
        t[k] = value()
        skip()
        local d = s:sub(pos, pos)
        pos = pos + 1
        if d == "}" then return t end
        if d ~= "," then fail("expected ',' or '}'") end
      end
    elseif c == "[" then
      local t = {}
      pos = pos + 1
      skip()
      if s:sub(pos, pos) == "]" then pos = pos + 1; return t end
      while true do
        t[#t + 1] = value()
        skip()
        local d = s:sub(pos, pos)
        pos = pos + 1
        if d == "]" then return t end
        if d ~= "," then fail("expected ',' or ']'") end
      end
    elseif c == '"' then
      return str()
    elseif s:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
    elseif s:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
    elseif s:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
    else
      local a, b = s:find("^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
      if not a then fail("unexpected character") end
      pos = b + 1
      return tonumber(s:sub(a, b))
    end
  end

  local v = value()
  skip()
  if pos <= #s then fail("text after the value") end
  return v
end

return J
