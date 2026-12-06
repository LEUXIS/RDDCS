-- Standalone unit tests for RD_JSON.lua (run with: lua tests/test_json.lua)
package.path = "./?.lua;" .. package.path
local JSON = require("RD_JSON")

local function assertEq(a, b, msg)
  if a ~= b then
    error(string.format("ASSERT FAILED (%s): expected %s, got %s", msg or "", tostring(b), tostring(a)))
  end
end

local sample = {
  version = 1,
  economyTime = 540,
  zones = {
    ["Kutaisi"] = {
      owner = 2,
      supply = 125.5,
      state = "IDLE",
      epoch = 3,
      repairProgress = 0,
      cooldownRemaining = 0,
      stock = { ["B // CAP"] = 6, ["B // CONVOY"] = 3 }
    },
    ["CITY-Gori"] = {
      owner = 1,
      supply = 40,
      state = "REPAIRING",
      epoch = 1,
      repairProgress = 0.5,
      cooldownRemaining = 0,
      stock = {}
    }
  },
  tags = { "alpha", "beta", "line\nbreak", "quote\"here" },
  flag = true,
  emptyArr = {},
}

local encoded = JSON.encode(sample, true)
local decoded = JSON.decode(encoded)

assertEq(decoded.version, 1, "version")
assertEq(decoded.economyTime, 540, "economyTime")
assertEq(decoded.flag, true, "flag")
assertEq(decoded.zones["Kutaisi"].owner, 2, "Kutaisi owner")
assertEq(decoded.zones["Kutaisi"].supply, 125.5, "Kutaisi supply")
assertEq(decoded.zones["Kutaisi"].stock["B // CAP"], 6, "Kutaisi CAP stock")
assertEq(decoded.zones["CITY-Gori"].state, "REPAIRING", "Gori state")
assertEq(decoded.tags[3], "line\nbreak", "escaped newline")
assertEq(decoded.tags[4], "quote\"here", "escaped quote")

-- Corrupt JSON must error cleanly
local ok = pcall(JSON.decode, '{"version": 1, "broken": ')
assertEq(ok, false, "corrupt json rejected")

local ok2 = pcall(JSON.decode, '{"a":1} trailing')
assertEq(ok2, false, "trailing chars rejected")

print("ALL RD_JSON TESTS PASSED")
