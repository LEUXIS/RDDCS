-- RD_JSON.lua — Zero-dependency Lua 5.1 JSON encoder/decoder for RealismoDinamico.
-- Supports objects, arrays, strings (with escapes), numbers, booleans, and null.

local RD_JSON = {}

local escape_map = {
  ['"']  = '\\"',
  ['\\'] = '\\\\',
  ['\b'] = '\\b',
  ['\f'] = '\\f',
  ['\n'] = '\\n',
  ['\r'] = '\\r',
  ['\t'] = '\\t',
}

local function escape_str(s)
  return '"' .. s:gsub('[%z\1-\31\\"]', function(c)
    if escape_map[c] then return escape_map[c] end
    return string.format("\\u%04x", string.byte(c))
  end) .. '"'
end

local function is_array(t)
  local count = 0
  local max_idx = 0
  for k, _ in pairs(t) do
    if type(k) ~= "number" or k <= 0 or math.floor(k) ~= k then
      return false
    end
    if k > max_idx then max_idx = k end
    count = count + 1
  end
  return count == max_idx
end

local function encode_value(val, indent, depth)
  local tv = type(val)
  if val == nil then
    return "null"
  elseif tv == "boolean" then
    return val and "true" or "false"
  elseif tv == "number" then
    if val ~= val or val == math.huge or val == -math.huge then
      return "null"
    end
    return tostring(val)
  elseif tv == "string" then
    return escape_str(val)
  elseif tv == "table" then
    local pad = indent and string.rep("  ", depth + 1) or ""
    local end_pad = indent and string.rep("  ", depth) or ""
    local sep = indent and ",\n" or ","
    local nl = indent and "\n" or ""
    local colon = indent and ": " or ":"
    if is_array(val) then
      if #val == 0 then return "[]" end
      local parts = {}
      for i = 1, #val do
        parts[i] = pad .. encode_value(val[i], indent, depth + 1)
      end
      return "[" .. nl .. table.concat(parts, sep) .. nl .. end_pad .. "]"
    else
      local keys = {}
      for k, _ in pairs(val) do
        table.insert(keys, tostring(k))
      end
      if #keys == 0 then return "{}" end
      table.sort(keys)
      local parts = {}
      for _, k in ipairs(keys) do
        local orig_v = val[k]
        if orig_v == nil then orig_v = val[tonumber(k)] end
        table.insert(parts, pad .. escape_str(k) .. colon .. encode_value(orig_v, indent, depth + 1))
      end
      return "{" .. nl .. table.concat(parts, sep) .. nl .. end_pad .. "}"
    end
  else
    error("RD_JSON: unsupported type " .. tv)
  end
end

function RD_JSON.encode(val, pretty)
  return encode_value(val, pretty == true, 0)
end

-- Decoder
local decode_value

local function skip_ws(s, i)
  local _, j = s:find("^[ \t\r\n]*", i)
  return (j or (i - 1)) + 1
end

local unescape_map = {
  ['"']  = '"',
  ['\\'] = '\\',
  ['/']  = '/',
  ['b']  = '\b',
  ['f']  = '\f',
  ['n']  = '\n',
  ['r']  = '\r',
  ['t']  = '\t',
}

local function decode_string(s, i)
  i = i + 1 -- skip opening "
  local out = {}
  local len = #s
  while i <= len do
    local c = s:sub(i, i)
    if c == '"' then
      return table.concat(out), i + 1
    elseif c == '\\' then
      local nxt = s:sub(i + 1, i + 1)
      if unescape_map[nxt] then
        table.insert(out, unescape_map[nxt])
        i = i + 2
      elseif nxt == 'u' then
        local hex = s:sub(i + 2, i + 5)
        local code = tonumber(hex, 16)
        if not code then error("RD_JSON: invalid unicode escape at " .. i) end
        if code < 128 then
          table.insert(out, string.char(code))
        elseif code < 2048 then
          table.insert(out, string.char(192 + math.floor(code / 64), 128 + (code % 64)))
        else
          table.insert(out, string.char(224 + math.floor(code / 4096), 128 + (math.floor(code / 64) % 64), 128 + (code % 64)))
        end
        i = i + 6
      else
        error("RD_JSON: invalid escape \\" .. nxt .. " at " .. i)
      end
    else
      table.insert(out, c)
      i = i + 1
    end
  end
  error("RD_JSON: unterminated string")
end

local function decode_number(s, i)
  local _, j, num_str = s:find("^(-?%d+%.?%d*[eE]?[+-]?%d*)", i)
  local n = tonumber(num_str)
  if not n then error("RD_JSON: invalid number at " .. i) end
  return n, j + 1
end

local function decode_array(s, i)
  i = skip_ws(s, i + 1)
  local arr = {}
  if s:sub(i, i) == ']' then return arr, i + 1 end
  local idx = 1
  while true do
    local v
    v, i = decode_value(s, i)
    arr[idx] = v
    idx = idx + 1
    i = skip_ws(s, i)
    local c = s:sub(i, i)
    if c == ']' then return arr, i + 1 end
    if c ~= ',' then error("RD_JSON: expected ',' or ']' at " .. i) end
    i = skip_ws(s, i + 1)
  end
end

local function decode_object(s, i)
  i = skip_ws(s, i + 1)
  local obj = {}
  if s:sub(i, i) == '}' then return obj, i + 1 end
  while true do
    if s:sub(i, i) ~= '"' then error("RD_JSON: expected string key at " .. i) end
    local k
    k, i = decode_string(s, i)
    i = skip_ws(s, i)
    if s:sub(i, i) ~= ':' then error("RD_JSON: expected ':' at " .. i) end
    i = skip_ws(s, i + 1)
    local v
    v, i = decode_value(s, i)
    obj[k] = v
    i = skip_ws(s, i)
    local c = s:sub(i, i)
    if c == '}' then return obj, i + 1 end
    if c ~= ',' then error("RD_JSON: expected ',' or '}' at " .. i) end
    i = skip_ws(s, i + 1)
  end
end

decode_value = function(s, i)
  i = skip_ws(s, i)
  local c = s:sub(i, i)
  if c == '"' then
    return decode_string(s, i)
  elseif c == '{' then
    return decode_object(s, i)
  elseif c == '[' then
    return decode_array(s, i)
  elseif c == 't' and s:sub(i, i + 3) == 'true' then
    return true, i + 4
  elseif c == 'f' and s:sub(i, i + 4) == 'false' then
    return false, i + 5
  elseif c == 'n' and s:sub(i, i + 3) == 'null' then
    return nil, i + 4
  elseif c == '-' or (c >= '0' and c <= '9') then
    return decode_number(s, i)
  else
    error("RD_JSON: unexpected character '" .. c .. "' at " .. i)
  end
end

function RD_JSON.decode(s)
  if type(s) ~= "string" or s == "" then
    error("RD_JSON: empty or non-string input")
  end
  local val, next_i = decode_value(s, 1)
  next_i = skip_ws(s, next_i)
  if next_i <= #s then
    error("RD_JSON: trailing characters at " .. next_i)
  end
  return val
end

_G.RD_JSON = RD_JSON
return RD_JSON
