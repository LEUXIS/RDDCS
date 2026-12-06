-- ============================================================================
-- RD_Campaign.lua — Event-Driven Frontline Campaign Layer (MOOSE + TIC)
-- Mission: RealismoDinamico1.0 (Caucasus)
-- Load order: Moose.lua -> TIC_v1_1_campaign.lua -> RD_JSON.lua -> RD_Campaign.lua
-- ============================================================================

RD = RD or {}

-- ============================================================================
-- 0. CONFIGURATION (Single Source of Truth)
-- ============================================================================
RD.CONFIG = {
  -- Debug & Visuals
  DEBUG                  = true,  -- enables CHIEF tactical overviews, border/conflict/zone drawings, F10 markers, TIC route/state drawings
  -- Mission & Paths
  MISSION_NAME           = "RealismoDinamico1_0",
  DCS_INSTALL_FOLDER     = "C:\\Program Files\\Eagle Dynamics\\DCS World",
  SAVE_SUBDIR            = "Missions\\Saves\\",
  SAVE_FILE_PREFIX       = "RealismoDinamico_",
  SAVE_VERSION           = 2, -- WS4: bumped v1 -> v2 for build queue, lowSupply, modeOverride, supplyMissions

  -- Zone Prefixes & Airbases (case-insensitive prefix matching)
  PLAY_AREA_PREFIX       = "zona",
  BLUE_BORDER_PREFIX     = "blueborder",
  RED_BORDER_PREFIX      = "redborder",
  CONFLICT_PREFIX        = "conflict",
  FOB_PREFIX             = "fob",
  FARP_PREFIX            = "farp",
  WAREHOUSE_TEMPLATE     = "warehouse-1", -- fallback searches ^warehouse

  AIRBASES = {
    "Anapa-Vityazevo",
    "Novorossiysk",
    "Krasnodar-Center",
    "Krymsk",
    "Mozdok",
    "Gudauta",
    "Sochi-Adler",
    "Senaki-Kolkhi",
    "Kutaisi",
    "Vaziani",
  },

  -- Radii & Geometry
  AIRBASE_RADIUS_M       = 4000,
  FOB_RADIUS_M           = 2000,
  FARP_RADIUS_M          = 1500,
  CITY_RADIUS_M          = 1500,
  WAREHOUSE_OFFSET_M     = 650,   -- offset away from airbase runway center
  ADJACENCY_MAX_M        = 95000, -- max 2D distance for frontline neighbor links
  STAGING_DIST_M         = 2500,  -- 2-3 km from target
  ATTACK_OFFSET_M        = 650,   -- 500-800 m from target

  -- Town Discovery (ACE routine + 30 km deterministic filter)
  TOWN_MIN_ROAD_DIST_M   = 500,
  TOWN_SCAN_RADIUS_M     = 1000,
  MIN_TOWN_SEPARATION_M  = 30000,
  MIN_TOWNS              = 8,

  -- Economy & Timing (1 global heartbeat + one-shot retreat cleanup only)
  HEARTBEAT_SEC          = 300,   -- 5-minute economy heartbeat (12 ticks = 1 hour)
  SAVE_EVERY_N_TICKS     = 2,     -- every 10 min piggybacked on heartbeat
  REAR_HOP_THRESHOLD     = 2,     -- hop >= 2 -> rear/export throttling
  OPSZONE_FRONT_SEC      = 120,
  OPSZONE_REAR_SEC       = 300,
  LEGION_FRONT_SEC       = 20,
  LEGION_REAR_SEC        = 90,

  -- Supply, Export Pool & Frontline Combat
  -- Balanced for 1 hour (12 ticks):
  --   FOB: 50 + 9*6 = 104 (>=100) at 45 min + 3 convoys (1/tick = 15 min) = 60 min total
  --   CITY: 50 + 10*15 = 200 at 50 min -> ~35 cities overflow >=500 into pool at 55-60 min
  INITIAL_SUPPLY         = 50,
  MAX_SUPPLY             = 200,
  BASE_INCOME_PER_TICK   = 6,
  CITY_INCOME_MULTIPLIER = 2.5,   -- CITY = 15/tick
  EXPORT_POOL_MAX        = 500,
  EXPORT_WAIT_TICKS      = 1,     -- 1 tick (5 min) wait when drawing from Export Pool
  ATTACK_SUPPLY_COST     = 100,
  IFT_SUPPLY_COST        = 30,
  CONVOYS_PER_ATTACK     = 3,
  CONVOY_BUILD_TICKS     = 1,     -- 1 convoy per 5-min tick (15 min for 3 convoys)
  TIC_STRENGTH_THRESHOLD = 0.35,
  REPAIR_TICKS           = 2,     -- 10 min
  COOLDOWN_TICKS         = 1,     -- 5 min
  RETREAT_CLEANUP_SEC    = 90,
  WIPE_ON_DEFENDER_WIN   = true,
  MAX_ATTACKS_PER_SIDE   = 3,     -- per heartbeat tick
  ENABLE_LIGHT_ASSAULTS  = false, -- disabled for now; only frontline FOB convoys active
  CONVOY_ATTACK_KINDS    = { FOB = true, FARP = false, AIRBASE = false },
  CONVOY_TARGET_KINDS    = { FOB = true, FARP = true, AIRBASE = true },
  LIGHT_ASSAULT_TIMEOUT_TICKS = 12,

  -- SAMs & FOB Upgrades (wiped on capture)
  SAM_COSTS              = { [1] = 25, [2] = 50, [3] = 100 }, -- 1=SSAM, 2=MSAM, 3=LSAM
  SAM_MAX_LEVEL          = { CITY = 1, FARP = 2, FOB = 2, AIRBASE = 3 },
  SAM_SEARCH_RINGS_M     = {
    AIRBASE = { 1500, 2000, 2500, 3000 },
    DEFAULT = { 450, 750, 1100, 1500 },
  },
  SAM_FOOTPRINT_M        = 200,
  SAM_MAX_SLOPE_M        = 15,
  SAM_MAX_SCENERY        = 3,
  FOB_UPGRADE_COST       = 50,    -- each level (1=tank, 2=tower, 3=helipad)
  FOB_MAX_UPGRADE        = 3,
  FOB_UPGRADE_OFFSETS    = {
    [1] = { dist = 50, hdg = 0 },
    [2] = { dist = 50, hdg = 90 },
    [3] = { dist = 70, hdg = 180 },
  },
  -- City Upgrades (max 2 per city, cost=400 via local+ExportPool, 15 min cooldown per side)
  CITY_UPGRADE_COST           = 400,
  CITY_MAX_UPGRADES           = 2,
  CITY_UPGRADE_COOLDOWN_TICKS = 3,     -- 3 * 5 min = 15 minutes between city upgrades per side
  CITY_UPGRADE_RINGS_M        = { 200, 350, 500 },

  -- Loss Compensation (anti-snowball) & Sabotage Penalties
  LOSS_COMP_ENABLED           = true,
  LOSS_COMP_SCALE             = 0.60,
  LOSS_COMP_MAX_BONUS         = 0.25,
  LOSS_COMP_DESPERATE_RATIO   = 0.30,  -- <30% owned zones grants +1 extra attack
  SABOTAGE_SAM_PENALTY        = 15,
  SABOTAGE_FOB_UPG_PENALTY    = 20,
  SABOTAGE_CITY_UPG_PENALTY   = 25,

  -- Airbase Congestion & Launch Control (WS3)
  WAREHOUSE_MAX_DIST_M            = 1200,  -- max road-snap distance from airbase center (prevents cross-base binding)
  AIRBASE_TAKEOFF_TYPE            = "Hot", -- "Hot" (engines on, reduces apron dwell) or "Air"
  AIRBASE_HELO_TAKEOFF_TYPE       = "Hot", -- "Hot" or "Air" for helicopter squadrons
  AIRBASE_DESPAWN_AFTER_LANDING   = true,  -- despawn aircraft after landing to avoid taxi-back gridlock
  AIRBASE_DESPAWN_AFTER_HOLDING   = true,  -- despawn aircraft if holding/stuck on return
  AIRBASE_SAFE_PARKING            = true,  -- respect client & reserved parking spots
  AIRBASE_STATUS_UPDATE_SEC       = 30,    -- default airwing status update cadence
  AIRBASE_MAX_CONCURRENT_MISSIONS = 3,     -- max concurrent active/queued sorties per airbase
  AIRBASE_LAUNCH_STAGGER_SEC      = 45,    -- min seconds between consecutive launches from same airbase
  AIRBASE_MAX_GROUND_BEFORE_HOLD  = 2,     -- hold new ground launches when >= N aircraft are already on apron/taxiway
  AIRBASE_CONGESTION_RADIUS_M     = 2500,  -- scan radius around airbase center for ground aircraft
  AIRBASE_TAXI_MAX_SPEED_MPS      = 15,    -- m/s (~29 kt): parked or taxiing speed ceiling
  AIRBASE_BLOCKED_SEC             = 180,   -- seconds on ground before an aircraft counts as taxi/parked-blocked
  AIRBASE_BLOCKED_THRESHOLD       = 2,     -- emit AIRBASE_ALERT when blockedCount > N (i.e. 3+ blocked)
  AIRBASE_CONGESTION_CHECK_SEC    = 60,    -- min interval between congestion scans
  AIRBASE_ALERT_COOLDOWN_SEC      = 180,   -- min interval between repeated alerts for the same airbase

  -- WS4: Economy Pacing, Mode Rules, Build Queue, Sinks & Physical Supply
  SAM_MODE_MAX_LEVEL          = { Normal = 3, Supply = 2, Export = 0, Override = 3 }, -- Export sells/skips SAMs
  SAM_SIDE_CAP                = { [1] = 8, [2] = 5, [3] = 2 }, -- per-side cap for SSAM / MSAM / LSAM
  FOB_MODE_MAX_UPGRADE        = { Normal = 3, Supply = 2, Export = 0, Override = 3 },
  WS4_CITY_UPGRADE_COST       = 160,   -- local-supply cost (no instant global pool)
  BUILD_TICKS_PER_COST        = 0.04,  -- proportional build time: 25->1, 50->2, 100->4, 160->7 ticks
  BUILD_MIN_TICKS             = 1,
  BUILD_MAX_TICKS             = 16,
  SELL_DEFENSE_REFUND_RATIO   = 0.50,  -- refund when Export zone sells excess SAMs
  UPKEEP_SAM_PER_LEVEL        = { [1] = 1.0, [2] = 2.0, [3] = 3.5 },
  UPKEEP_FOB_UPG_PER_LVL      = 0.8,
  UPKEEP_CITY_UPG_PER_SLOT    = 1.2,
  UPKEEP_AIRBASE_BASE         = 2.0,
  REPAIR_SUPPLY_PER_TICK      = 5.0,   -- supply cost per tick while REPAIRING
  AIRFRAME_REPLACE_COST       = 15,    -- supply cost to replace 1 lost airframe
  DEFAULT_SORTIE_COST         = 8,     -- default supply cost for RD.ChargeSortieCost
  LOW_SUPPLY_ENTER_THRESHOLD  = 25,    -- enter lowSupply state below this supply
  LOW_SUPPLY_EXIT_THRESHOLD   = 45,    -- hysteresis exit threshold
  INCOME_JITTER_PCT           = 0.12,  -- +/-12% mild per-tick random income variation
  LOSS_COMP_LOW_SUPPLY_BONUS  = 0.15,  -- extra income recovery boost for losing side in lowSupply
  SUPPLY_MISSION_BATCH        = 35,    -- supply units per physical supply dispatch
  SUPPLY_EXPORT_RESERVE       = 20,    -- Export zones keep at least this reserve
  SUPPLY_MISSION_MIN_RESERVE  = 40,    -- Supply zones keep at least this reserve
  SUPPLY_MAX_ACTIVE_PER_SIDE  = 6,     -- cap concurrent physical supply missions per side
  SUPPLY_CONVOY_SPEED_KM_TICK = 25,    -- ~25 km per 5-min tick for timed transit latency
  SUPPLY_MISSION_MAX_TICKS    = 6,     -- watchdog timeout (30 min) for physical convoy missions

  -- Per-side & per-kind Legion / Formation definitions
  DEF = {
    [coalition.side.BLUE] = {
      country      = country.id.USA,
      capTemplate  = "B // CAP",
      heloTemplate = "B // HELOTRANSPORT",
      iftTemplate  = "B // IFT",
      convoy       = "B // CONVOY",
      ticForm      = "FORMATION",
      AIRBASE      = {
        squadrons = {
          { template = "B // CAP", count = 6, grouping = 1, role = "CAP" },
          { template = "B // HELOTRANSPORT", count = 4, grouping = 1, role = "HELO" },
          { template = "B // SEAD", count = 4, grouping = 1, role = "SEAD" },
          { template = "B // STRIKE", count = 4, grouping = 1, role = "STRIKE" },
          { template = "B // CAS", count = 4, grouping = 1, role = "CAS" },
        },
        platoons  = { { template = "B // CONVOY", count = 4, grouping = 1 } },
      },
      FARP        = { platoons  = { { template = "B // CONVOY", count = 3, grouping = 1 } } },
      FOB         = { platoons  = { { template = "B // CONVOY", count = 4, grouping = 1 } } },
    },
    [coalition.side.RED] = {
      country      = country.id.RUSSIA,
      capTemplate  = "R // CAP",
      heloTemplate = "R // HELOTRANSPORT",
      iftTemplate  = "R // IFT",
      convoy       = "R // CONVOY-1",
      ticForm      = "FORMATION",
      AIRBASE      = {
        squadrons = {
          { template = "R // CAP", count = 6, grouping = 1, role = "CAP" },
          { template = "R // HELOTRANSPORT", count = 4, grouping = 1, role = "HELO" },
          { template = "R // SEAD", count = 4, grouping = 1, role = "SEAD" },
          { template = "R // STRIKE", count = 4, grouping = 1, role = "STRIKE" },
          { template = "R // CAS", count = 4, grouping = 1, role = "CAS" },
        },
        platoons  = { { template = "R // CONVOY-1", count = 4, grouping = 1 } },
      },
      FARP        = { platoons  = { { template = "R // CONVOY-1", count = 3, grouping = 1 } } },
      FOB         = { platoons  = { { template = "R // CONVOY-1", count = 4, grouping = 1 } } },
    },
  },
}

-- ============================================================================
-- 1. LOGGING & UTILITIES
-- ============================================================================
local function logInfo(fmt, ...)
  env.info("[CAMPAIGN] " .. string.format(fmt, ...))
end

local function logWarn(fmt, ...)
  env.warning("[CAMPAIGN] " .. string.format(fmt, ...))
end

local function sideName(side)
  if side == coalition.side.BLUE then return "BLUE"
  elseif side == coalition.side.RED then return "RED"
  else return "NEUTRAL" end
end

local function enemyOf(side)
  if side == coalition.side.BLUE then return coalition.side.RED
  elseif side == coalition.side.RED then return coalition.side.BLUE
  else return coalition.side.NEUTRAL end
end

local function startsWithCI(str, prefix)
  if not str or not prefix then return false end
  return string.lower(str):sub(1, #prefix) == string.lower(prefix)
end

-- ============================================================================
-- 2. MINIMAL FALLBACK JSON (used only if RD_JSON.lua was not loaded)
-- ============================================================================
local JSON = _G.RD_JSON
if not JSON then
  logWarn("RD_JSON not found globally; using UTILS/minimal fallback.")
  JSON = {
    encode = function(v) return UTILS.OneLineSerialize(v) end,
    decode = function() error("RD_JSON.lua must be loaded for JSON.decode") end,
  }
end

-- ============================================================================
-- 3. TEMPLATE REGISTRY (Parses B/R // ... templates once)
-- ============================================================================
RD.Templates = {
  convoy   = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  cap      = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  helo     = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  sead     = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  strike   = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  cas      = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  ift      = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  sam      = { [coalition.side.BLUE] = {},  [coalition.side.RED] = {} }, -- [1]=SSAM, [2]=MSAM, [3]=LSAM
  tic      = { [coalition.side.BLUE] = {},  [coalition.side.RED] = {} },
  warehouseStatic = nil,
  fobBase         = nil,
  fobUpgrades     = {}, -- [1]=FOBUPGRADE1, [2]=FOBUPGRADE2, [3]=FOBUPGRADE3
  cityUpgrades    = {}, -- [1..4]=CITYUPGRADE1..4
}

local function parseTemplate(name)
  local side, rest = name:match("^%s*([BR])%s*//%s*(.-)%s*$")
  if not side then return nil end
  local kind, fname, role = rest:match("^TIC([:!])(.-)#(.+)$")
  if kind then
    return { side = side, type = "TIC", formation = fname, role = role, leader = (kind == "!") }
  end
  local t = rest:upper():match("^(%a+)")
  if t == "CONVOY" or t == "CAP" or t == "HELOTRANSPORT" or t == "IFT"
     or t == "SEAD" or t == "STRIKE" or t == "CAS"
     or t == "SSAM" or t == "MSAM" or t == "LSAM" then
    return { side = side, type = t, name = rest }
  end
  return nil
end

function RD.ScanTemplates()
  local groups = _DATABASE and _DATABASE.Templates and _DATABASE.Templates.Groups or {}
  for gname, gdata in pairs(groups) do
    local parsed = parseTemplate(gname)
    if parsed then
      local sideId = (parsed.side == "B") and coalition.side.BLUE or coalition.side.RED
      if parsed.type == "CONVOY" then
        RD.Templates.convoy[sideId] = RD.Templates.convoy[sideId] or gname
      elseif parsed.type == "CAP" then
        RD.Templates.cap[sideId] = RD.Templates.cap[sideId] or gname
      elseif parsed.type == "HELOTRANSPORT" then
        RD.Templates.helo[sideId] = RD.Templates.helo[sideId] or gname
      elseif parsed.type == "SEAD" then
        RD.Templates.sead[sideId] = RD.Templates.sead[sideId] or gname
      elseif parsed.type == "STRIKE" then
        RD.Templates.strike[sideId] = RD.Templates.strike[sideId] or gname
      elseif parsed.type == "CAS" then
        RD.Templates.cas[sideId] = RD.Templates.cas[sideId] or gname
      elseif parsed.type == "IFT" then
        RD.Templates.ift[sideId] = RD.Templates.ift[sideId] or gname
      elseif parsed.type == "SSAM" then
        RD.Templates.sam[sideId][1] = RD.Templates.sam[sideId][1] or gname
      elseif parsed.type == "MSAM" then
        RD.Templates.sam[sideId][2] = RD.Templates.sam[sideId][2] or gname
      elseif parsed.type == "LSAM" then
        RD.Templates.sam[sideId][3] = RD.Templates.sam[sideId][3] or gname
      elseif parsed.type == "TIC" then
        local forms = RD.Templates.tic[sideId]
        forms[parsed.formation] = forms[parsed.formation] or { groups = {}, centroid = nil }
        local tpl = gdata.Template
        local x = tpl and tpl.x or 0
        local y = tpl and tpl.y or 0
        table.insert(forms[parsed.formation].groups, {
          name   = gname,
          leader = parsed.leader,
          role   = parsed.role,
          x      = x,
          y      = y,
        })
      end
    end
  end

  -- Sort TIC member groups deterministically (leader first, then name) and compute centroid
  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    for fname, fdata in pairs(RD.Templates.tic[sideId]) do
      table.sort(fdata.groups, function(a, b)
        if a.leader ~= b.leader then return a.leader end
        return a.name < b.name
      end)
      local sx, sy, n = 0, 0, #fdata.groups
      for _, g in ipairs(fdata.groups) do
        sx = sx + g.x
        sy = sy + g.y
      end
      fdata.centroid = { x = sx / math.max(1, n), y = sy / math.max(1, n) }
      logInfo("Registered TIC template [%s] %s (%d groups)", sideName(sideId), fname, n)
    end
  end

  -- Resolve warehouse & FOB/FOBUPGRADE static templates
  local statics = _DATABASE and _DATABASE.Templates and _DATABASE.Templates.Statics or {}
  if statics[RD.CONFIG.WAREHOUSE_TEMPLATE] then
    RD.Templates.warehouseStatic = RD.CONFIG.WAREHOUSE_TEMPLATE
  end
  for sname, _ in pairs(statics) do
    if not RD.Templates.warehouseStatic and startsWithCI(sname, "warehouse") then
      RD.Templates.warehouseStatic = sname
    elseif startsWithCI(sname, "fobupgrade1") then
      RD.Templates.fobUpgrades[1] = RD.Templates.fobUpgrades[1] or sname
    elseif startsWithCI(sname, "fobupgrade2") then
      RD.Templates.fobUpgrades[2] = RD.Templates.fobUpgrades[2] or sname
    elseif startsWithCI(sname, "fobupgrade3") then
      RD.Templates.fobUpgrades[3] = RD.Templates.fobUpgrades[3] or sname
    elseif startsWithCI(sname, "cityupgrade1") then
      RD.Templates.cityUpgrades[1] = RD.Templates.cityUpgrades[1] or sname
    elseif startsWithCI(sname, "cityupgrade2") then
      RD.Templates.cityUpgrades[2] = RD.Templates.cityUpgrades[2] or sname
    elseif startsWithCI(sname, "cityupgrade3") then
      RD.Templates.cityUpgrades[3] = RD.Templates.cityUpgrades[3] or sname
    elseif startsWithCI(sname, "cityupgrade4") then
      RD.Templates.cityUpgrades[4] = RD.Templates.cityUpgrades[4] or sname
    elseif startsWithCI(sname, "fob") then
      RD.Templates.fobBase = RD.Templates.fobBase or sname
    end
  end
  logInfo("Resolved templates: B_CONVOY=%s R_CONVOY=%s B_CAP=%s R_CAP=%s WH=%s FOB=%s UPG=[%s,%s,%s]",
    tostring(RD.Templates.convoy[coalition.side.BLUE]),
    tostring(RD.Templates.convoy[coalition.side.RED]),
    tostring(RD.Templates.cap[coalition.side.BLUE]),
    tostring(RD.Templates.cap[coalition.side.RED]),
    tostring(RD.Templates.warehouseStatic),
    tostring(RD.Templates.fobBase),
    tostring(RD.Templates.fobUpgrades[1]),
    tostring(RD.Templates.fobUpgrades[2]),
    tostring(RD.Templates.fobUpgrades[3]))
  logInfo("Resolved SAMs: BLUE=[%s, %s, %s] RED=[%s, %s, %s]",
    tostring(RD.Templates.sam[coalition.side.BLUE][1]),
    tostring(RD.Templates.sam[coalition.side.BLUE][2]),
    tostring(RD.Templates.sam[coalition.side.BLUE][3]),
    tostring(RD.Templates.sam[coalition.side.RED][1]),
    tostring(RD.Templates.sam[coalition.side.RED][2]),
    tostring(RD.Templates.sam[coalition.side.RED][3]))
end

-- ============================================================================
-- 4. TOWN DISCOVERY (ACE routine + 30 km deterministic greedy filter)
-- ============================================================================
local function sceneryList(coord, radius)
  local _, _, _, _, _, scenerytable = coord:ScanObjects(radius, false, false, true)
  local temptable = {}
  local count = 0
  if scenerytable then
    for _, SceneryID in pairs(scenerytable) do
      count = count + 1
      local SceneryObject = SCENERY:Register(SceneryID:getTypeName(), SceneryID)
      local name = SceneryObject and SceneryObject:GetName() or tostring(SceneryID)
      temptable[name] = 1
    end
  end
  local counttypes = 0
  for _ in pairs(temptable) do counttypes = counttypes + 1 end
  return count, counttypes
end

function RD.DiscoverTowns(playZone, existingZones)
  if not lfs or not io then
    logWarn("lfs/io unavailable — skipping terrain towns.lua discovery.")
    return {}
  end

  local mapname = UTILS.GetDCSMap()
  local mappath = RD.CONFIG.DCS_INSTALL_FOLDER .. "\\Mods\\terrains\\" .. mapname .. "\\Map\\towns.lua"
  local cachepath = lfs.writedir() .. "RD_Towns_" .. mapname .. ".lua"

  if not lfs.attributes(mappath) then
    logWarn("Terrain towns file not found at %s — skipping town discovery.", mappath)
    return {}
  end

  -- Scope require() override strictly around dofile(mappath)
  local origRequire = _G.require
  _G.require = function()
    return { translate = function(input) return input end }
  end
  local okMap, errMap = pcall(dofile, mappath)
  _G.require = origRequire

  if not okMap or type(_G.towns) ~= "table" then
    logWarn("Failed to load towns.lua (%s)", tostring(errMap))
    return {}
  end
  local map = _G.towns

  local TownTable = {}
  if lfs.attributes(cachepath) then
    local okCache = pcall(dofile, cachepath)
    if okCache and type(_G.RD_TownTable) == "table" then
      TownTable = _G.RD_TownTable
      logInfo("Loaded cached TownTable from %s", cachepath)
    end
  end

  if next(TownTable) == nil then
    for townKey, details in pairs(map) do
      local coord = COORDINATE:NewFromLLDD(details.latitude, details.longitude)
      if not playZone or playZone:IsCoordinateInZone(coord) then
        local road = coord:GetClosestPointToRoad()
        if road and coord:Get2DDistance(road) < RD.CONFIG.TOWN_MIN_ROAD_DIST_M then
          local c = road
          local count, counttypes = sceneryList(c, RD.CONFIG.TOWN_SCAN_RADIUS_M)
          local _, dist = c:GetClosestAirbase()
          dist = math.max(dist or 1000, 1)
          local rail = c:GetClosestPointToRoad(true)
          local railMult = (rail and c:Get2DDistance(rail) < RD.CONFIG.TOWN_MIN_ROAD_DIST_M) and 2 or 1
          local importance = math.floor((((count / 2) * counttypes) / (dist / 2) * railMult) * 100 + 0.5) / 100
          TownTable[townKey] = importance
        end
      end
    end
    pcall(function()
      local lines = { "RD_TownTable = {" }
      for k, v in pairs(TownTable) do
        table.insert(lines, string.format("  [%q] = %s,", k, tostring(v)))
      end
      table.insert(lines, "}")
      local f = assert(io.open(cachepath, "w"))
      f:write(table.concat(lines, "\n"))
      f:close()
      logInfo("Saved full TownTable cache to %s", cachepath)
    end)
  end

  -- Build deterministic candidate list sorted by (importance desc, name asc)
  local candidates = {}
  for townKey, importance in pairs(TownTable) do
    local details = map[townKey]
    if details then
      local coord = COORDINATE:NewFromLLDD(details.latitude, details.longitude):GetClosestPointToRoad()
      table.insert(candidates, {
        name       = townKey,
        importance = tonumber(importance) or 0,
        coord      = coord,
      })
    end
  end

  table.sort(candidates, function(a, b)
    if a.importance ~= b.importance then
      return a.importance > b.importance
    end
    return a.name < b.name
  end)

  -- Deterministic greedy 30 km separation filter
  local accepted = {}
  for _, cand in ipairs(candidates) do
    local rejectReason = nil
    for _, acc in ipairs(accepted) do
      local d = cand.coord:Get2DDistance(acc.coord)
      if d < RD.CONFIG.MIN_TOWN_SEPARATION_M then
        rejectReason = string.format("too_close_to_%s (%.1f km < %.1f km)",
          acc.name, d / 1000, RD.CONFIG.MIN_TOWN_SEPARATION_M / 1000)
        break
      end
    end

    if rejectReason then
      logInfo("Town REJECTED: %-24s imp=%-6.2f reason=%s", cand.name, cand.importance, rejectReason)
    else
      table.insert(accepted, cand)
      logInfo("Town ACCEPTED: %-24s imp=%-6.2f", cand.name, cand.importance)
      -- Warn (do not exclude) if closer than 30 km to an airbase/FARP/FOB
      for _, ez in ipairs(existingZones or {}) do
        if ez.kind == "AIRBASE" or ez.kind == "FARP" or ez.kind == "FOB" then
          local d = cand.coord:Get2DDistance(ez.coord)
          if d < RD.CONFIG.MIN_TOWN_SEPARATION_M then
            logWarn("Town %s is %.1f km from %s %s (< %.1f km)",
              cand.name, d / 1000, ez.kind, ez.name, RD.CONFIG.MIN_TOWN_SEPARATION_M / 1000)
          end
        end
      end
    end
  end

  if #accepted < RD.CONFIG.MIN_TOWNS then
    logWarn("Only %d towns survived %.1f km filter (MIN_TOWNS=%d); keeping all %d without shrinking distance.",
      #accepted, RD.CONFIG.MIN_TOWN_SEPARATION_M / 1000, RD.CONFIG.MIN_TOWNS, #accepted)
  end

  return accepted
end

-- ============================================================================
-- 5. CAMPAIGN STATE, ZONES & CHIEFS
-- ============================================================================
RD.Zones      = {} -- name -> zoneEntry
RD.ZoneList   = {} -- ordered list of zoneEntry
RD.Chiefs     = {} -- side -> CHIEF
RD.BorderZones = { blue = {}, red = {}, conflict = {} }
RD.PlayZone   = nil
RD.EconomyTime = 0
RD.HeartbeatTicks = 0
RD.PersistenceEnabled = (io ~= nil and lfs ~= nil)

local function findGroupPolygonZones(prefix)
  local found = {}
  local groups = _DATABASE and _DATABASE.Templates and _DATABASE.Templates.Groups or {}
  for gname, _ in pairs(groups) do
    if startsWithCI(gname, prefix) then
      local zp = ZONE_POLYGON:NewFromGroupName(gname)
      if zp then
        table.insert(found, zp)
        logInfo("Loaded group polygon zone: %s", gname)
      end
    end
  end
  return found
end

local function findTriggerZones(prefix)
  local found = {}
  if env and env.mission and env.mission.triggers and env.mission.triggers.zones then
    for _, zd in pairs(env.mission.triggers.zones) do
      if startsWithCI(zd.name, prefix) then
        local z = ZONE:FindByName(zd.name) or ZONE:New(zd.name)
        if z then table.insert(found, z) end
      end
    end
  end
  return found
end

local function initialOwnerForCoord(coord)
  if RD.BlueBaseCoord and RD.RedBaseCoord then
    local dBlue = coord:Get2DDistance(RD.BlueBaseCoord)
    local dRed  = coord:Get2DDistance(RD.RedBaseCoord)
    return (dBlue <= dRed) and coalition.side.BLUE or coalition.side.RED
  end
  for _, bz in ipairs(RD.BorderZones.blue) do
    if bz:IsCoordinateInZone(coord) then return coalition.side.BLUE end
  end
  for _, rz in ipairs(RD.BorderZones.red) do
    if rz:IsCoordinateInZone(coord) then return coalition.side.RED end
  end
  return coalition.side.NEUTRAL
end

local function createOpsZoneWithVeto(zoneObj, owner)
  local ops = OPSZONE:New(zoneObj, owner)
  ops:SetObjectCategories({ Object.Category.UNIT })
  ops:SetDrawZone(true)
  ops:SetMarkZone(RD.CONFIG.DEBUG == true)
  ops.UpdateSeconds = RD.CONFIG.OPSZONE_FRONT_SEC
  ops._allowCampaignCapture = false
  function ops:OnBeforeCaptured(From, Event, To, NewOwner)
    return self._allowCampaignCapture == true
  end
  ops:Start()
  return ops
end

function RD.RegisterZone(name, kind, zoneObj, initialOwner, airbaseObj)
  local coord = zoneObj:GetCoordinate()
  local whCoord = coord
  if kind == "AIRBASE" and airbaseObj then
    local ac = airbaseObj:GetCoordinate()
    local targetAbName = airbaseObj:GetName()
    local maxDist = RD.CONFIG.WAREHOUSE_MAX_DIST_M or 1200
    local function bindsTargetAirbase(testCoord)
      if not testCoord then return false end
      local nearest = testCoord:GetClosestAirbase()
      return nearest ~= nil and nearest:GetName() == targetAbName
    end

    local c = ac:Translate(RD.CONFIG.WAREHOUSE_OFFSET_M, 45)
    local road = c:GetClosestPointToRoad()
    local roadDist = road and road:Get2DDistance(ac) or math.huge
    local whSource = "offset"
    if road and roadDist <= maxDist and bindsTargetAirbase(road) then
      whCoord = road
      whSource = "road"
    elseif bindsTargetAirbase(c) then
      whCoord = c
      whSource = "offset"
    else
      local near = ac:Translate(250, 45)
      whCoord = bindsTargetAirbase(near) and near or ac
      whSource = "clamped"
    end
    local finalDist = math.floor(whCoord:Get2DDistance(ac) + 0.5)
    local nearestAb = whCoord:GetClosestAirbase()
    local nearestName = nearestAb and nearestAb:GetName() or "NONE"
    env.info(string.format(
      '[RD] AIRBASE_WAREHOUSE base="%s" source=%s distM=%d nearestBase="%s" match=%s',
      tostring(targetAbName), whSource, finalDist, tostring(nearestName), tostring(nearestName == targetAbName)
    ))
  end

  local ops = createOpsZoneWithVeto(zoneObj, initialOwner)
  local entry = {
    name              = name,
    kind              = kind, -- "AIRBASE", "FARP", "FOB", "CITY"
    zone              = zoneObj,
    ops               = ops,
    coord             = coord,
    warehouseCoord    = whCoord,
    airbase           = airbaseObj,
    owner             = initialOwner,
    supply            = RD.CONFIG.INITIAL_SUPPLY,
    state             = "IDLE", -- IDLE, BUILD, STAGING, ASSAULT, RETREATING, COOLDOWN, THREATENED, REPAIRING
    epoch             = 0,
    hop               = 99,
    mode              = "Normal", -- Normal, Supply, Export
    neighbors         = {},
    legion            = nil,
    brigade           = nil,
    warehouseStatic   = nil,
    activeMissions    = {},
    -- Attack / Defense runtime fields
    targetName        = nil,
    attackerName      = nil,
    buildProgress     = 0,
    convoysProduced   = 0,
    convoysArrived    = 0,
    convoysLost       = 0,
    convoyMissions    = {},
    stagingCoord      = nil,
    ticFormation      = nil,
    defFormation      = nil,
    battleResolved    = false,
    repairProgress    = 0,
    cooldownRemaining = 0,
    -- SAMs, FOB Upgrades & Export Pool Resupply
    samLevel          = 0,
    samGroup          = nil,
    upgradeLevel      = 0,
    upgradeStatics    = {},
    cityUpgrades      = {}, -- [1..4] = STATIC when built
    resupplyAmount    = 0,
    resupplyTicks     = 0,
  }

  RD.Zones[name] = entry
  table.insert(RD.ZoneList, entry)
  return entry
end

function RD.BuildAdjacency()
  for _, z in ipairs(RD.ZoneList) do z.neighbors = {} end
  for i = 1, #RD.ZoneList do
    local a = RD.ZoneList[i]
    for j = i + 1, #RD.ZoneList do
      local b = RD.ZoneList[j]
      if a.coord:Get2DDistance(b.coord) <= RD.CONFIG.ADJACENCY_MAX_M then
        table.insert(a.neighbors, b.name)
        table.insert(b.neighbors, a.name)
      end
    end
  end
  -- Guarantee at least 1 nearest neighbor per zone
  for _, a in ipairs(RD.ZoneList) do
    if #a.neighbors == 0 and #RD.ZoneList > 1 then
      local best, bestD = nil, math.huge
      for _, b in ipairs(RD.ZoneList) do
        if a ~= b then
          local d = a.coord:Get2DDistance(b.coord)
          if d < bestD then bestD, best = d, b end
        end
      end
      if best then
        table.insert(a.neighbors, best.name)
        table.insert(best.neighbors, a.name)
      end
    end
  end
  -- Sort every zone's neighbors by 2D distance (nearest first)
  for _, a in ipairs(RD.ZoneList) do
    table.sort(a.neighbors, function(n1, n2)
      local z1, z2 = RD.Zones[n1], RD.Zones[n2]
      local d1 = z1 and a.coord:Get2DDistance(z1.coord) or math.huge
      local d2 = z2 and a.coord:Get2DDistance(z2.coord) or math.huge
      if d1 == d2 then return n1 < n2 end
      return d1 < d2
    end)
  end
end

function RD.UpdateFrontlineHops()
  local queue = {}
  for _, z in ipairs(RD.ZoneList) do
    z.hop = 99
    for _, nName in ipairs(z.neighbors) do
      local nb = RD.Zones[nName]
      if nb and nb.owner ~= z.owner and (nb.owner == coalition.side.BLUE or nb.owner == coalition.side.RED or z.owner == coalition.side.NEUTRAL) then
        z.hop = 0
        table.insert(queue, z)
        break
      end
    end
  end

  local head = 1
  while head <= #queue do
    local cur = queue[head]; head = head + 1
    for _, nName in ipairs(cur.neighbors) do
      local nb = RD.Zones[nName]
      if nb and nb.hop > cur.hop + 1 then
        nb.hop = cur.hop + 1
        table.insert(queue, nb)
      end
    end
  end

  for _, z in ipairs(RD.ZoneList) do
    local isRear = (z.hop >= RD.CONFIG.REAR_HOP_THRESHOLD)
    z.mode = isRear and "Export" or (z.hop == 1 and "Supply" or "Normal")
    local desiredOpsSec = isRear and RD.CONFIG.OPSZONE_REAR_SEC or RD.CONFIG.OPSZONE_FRONT_SEC
    if z.ops.UpdateSeconds ~= desiredOpsSec then
      z.ops.UpdateSeconds = desiredOpsSec
      if z.ops.timerStatus then
        z.ops.timerStatus:Stop()
        z.ops.timerStatus:Start(1, desiredOpsSec)
      end
    end
    if z.legion and z.legion.SetStatusUpdate then
      z.legion:SetStatusUpdate(isRear and RD.CONFIG.LEGION_REAR_SEC or RD.CONFIG.LEGION_FRONT_SEC)
    end
  end
end

RD.MapLabelIds = RD.MapLabelIds or {}
local SAM_LABELS = { [0] = "None", [1] = "SSAM", [2] = "MSAM", [3] = "LSAM" }

function RD.UpdateMapLabels()
  for _, id in ipairs(RD.MapLabelIds) do
    pcall(function() trigger.action.removeMark(id) end)
  end
  RD.MapLabelIds = {}
  if not RD.CONFIG.DEBUG then return end

  for _, z in ipairs(RD.ZoneList) do
    if z.kind ~= "CITY" or z.hop <= 1 or z.state ~= "IDLE" then
      local samStr = (z.samLevel and z.samLevel > 0) and (SAM_LABELS[z.samLevel] or ("L" .. z.samLevel)) or "None"
      local upgStr = ""
      if z.kind == "FOB" then
        upgStr = string.format(" | Upg: L%d", z.upgradeLevel or 0)
      elseif z.kind == "CITY" and z.cityUpgrades then
        local built = {}
        for slot = 1, 4 do
          if z.cityUpgrades[slot] then table.insert(built, tostring(slot)) end
        end
        if #built > 0 then upgStr = " | CityUpg: " .. table.concat(built, ",") end
      end
      local poolCap = RD.CONFIG.EXPORT_POOL_MAX + ((RD.SideBonuses[z.owner] and RD.SideBonuses[z.owner].poolCapBonus) or 0)
      local poolStr = (z.kind == "AIRBASE" and (z.owner == coalition.side.BLUE or z.owner == coalition.side.RED))
                      and string.format(" | Pool: %d/%d", math.floor(RD.ExportPool[z.owner] or 0), poolCap)
                      or ""
      local lines = {
        string.format("[%s] %s (%s)", sideName(z.owner), z.name, z.kind),
        string.format("State: %s | Sup: %d/%d | SAM: %s%s%s", z.state, math.floor(z.supply), RD.CONFIG.MAX_SUPPLY, samStr, upgStr, poolStr),
      }
      if z.state == "RESUPPLY" then
        table.insert(lines, string.format("Pool Resupply: +%d (%d tick wait)", math.floor(z.resupplyAmount or 0), z.resupplyTicks or 0))
      end
      if z.targetName then
        table.insert(lines, string.format("Target: %s (Convoys %d/%d, Arr %d)", z.targetName, z.convoysProduced, RD.CONFIG.CONVOYS_PER_ATTACK, z.convoysArrived))
      elseif z.attackerName then
        table.insert(lines, string.format("Attacker: %s", z.attackerName))
      end
      if z.state == "REPAIRING" then
        table.insert(lines, string.format("Repair: %d/%d", z.repairProgress, RD.CONFIG.REPAIR_TICKS))
      elseif z.state == "COOLDOWN" then
        table.insert(lines, string.format("Cooldown: %d ticks", z.cooldownRemaining))
      end

      local fillColor = { 0.25, 0.25, 0.25, 0.78 }
      if z.owner == coalition.side.BLUE then
        fillColor = { 0.08, 0.20, 0.45, 0.80 }
      elseif z.owner == coalition.side.RED then
        fillColor = { 0.45, 0.10, 0.10, 0.80 }
      end

      RD._NextMarkId = (RD._NextMarkId or 90000) + 1
      local id = RD._NextMarkId
      local pos = z.coord:Translate(math.min(900, z.zone:GetRadius() * 0.45), 180):GetVec3()
      pcall(function()
        trigger.action.textToAll(-1, id, pos, { 1, 1, 1, 1 }, fillColor, 11, true, table.concat(lines, "\n"))
        table.insert(RD.MapLabelIds, id)
      end)
    end
  end
end

-- ============================================================================
-- 6. LEGION HANDOVER, SAMS, FOB UPGRADES & CAPTURE
-- ============================================================================
RD.ExportPool = RD.ExportPool or {
  [coalition.side.BLUE] = 0,
  [coalition.side.RED]  = 0,
}

function RD.WipeZoneDefenses(z)
  if z.samGroup then
    pcall(function() if z.samGroup:IsAlive() then z.samGroup:Destroy() end end)
    z.samGroup = nil
  end
  z.samLevel = 0

  for _, st in pairs(z.upgradeStatics or {}) do
    pcall(function() st:Destroy() end)
  end
  z.upgradeStatics = {}
  z.upgradeLevel = 0

  for _, st in pairs(z.cityUpgrades or {}) do
    pcall(function() st:Destroy() end)
  end
  z.cityUpgrades = {}
end

local function isSafeSAMSite(coord, checkSlopeAndScenery, footprintOverride)
  local pts = { coord }
  local fp = footprintOverride or RD.CONFIG.SAM_FOOTPRINT_M or 200
  for deg = 0, 315, 45 do
    table.insert(pts, coord:Translate(fp, deg))
  end

  local minH, maxH = math.huge, -math.huge
  for _, p in ipairs(pts) do
    local surf = land.getSurfaceType({ x = p.x, y = p.z })
    if surf ~= land.SurfaceType.LAND then
      return false
    end
    if checkSlopeAndScenery then
      local h = land.getHeight({ x = p.x, y = p.z })
      if h < minH then minH = h end
      if h > maxH then maxH = h end
    end
  end

  if checkSlopeAndScenery and (maxH - minH) > (RD.CONFIG.SAM_MAX_SLOPE_M or 15) then
    return false
  end

  if checkSlopeAndScenery then
    local sceneryCount = 0
    local maxScenery = RD.CONFIG.SAM_MAX_SCENERY or 3
    local vol = {
      id = world.VolumeType.SPHERE,
      params = { point = coord:GetVec3(), radius = fp },
    }
    world.searchObjects(Object.Category.SCENERY, vol, function()
      sceneryCount = sceneryCount + 1
      return sceneryCount <= maxScenery
    end)
    if sceneryCount > maxScenery then
      return false
    end
  end

  return true
end

function RD.FindSafeSAMCoord(z)
  if z.samCoord then return z.samCoord end

  -- 1. Optional manual ME trigger zone override: "SAM-<BaseName>"
  local override = ZONE:FindByName("SAM-" .. z.name)
  if override then
    z.samCoord = override:GetCoordinate()
    return z.samCoord
  end

  -- 2. Deterministic spiral search (strict LAND + flat + clear, then relaxed LAND-only)
  local rings = RD.CONFIG.SAM_SEARCH_RINGS_M[z.kind] or RD.CONFIG.SAM_SEARCH_RINGS_M.DEFAULT
  for _, strict in ipairs({ true, false }) do
    for _, dist in ipairs(rings) do
      for deg = 0, 330, 30 do
        local cand = z.coord:Translate(dist, deg)
        if isSafeSAMSite(cand, strict) then
          z.samCoord = cand
          return cand
        end
      end
    end
  end

  logWarn("No ideal LAND SAM site found near %s; using fallback offset.", z.name)
  z.samCoord = z.coord:Translate(450, 135)
  return z.samCoord
end

function RD.DeployZoneSAM(z, level)
  if z.owner ~= coalition.side.BLUE and z.owner ~= coalition.side.RED then return false end
  local maxLvl = RD.CONFIG.SAM_MAX_LEVEL[z.kind] or 0
  if level < 1 or level > maxLvl then return false end
  local tpl = RD.Templates.sam[z.owner] and RD.Templates.sam[z.owner][level]
  if not tpl then
    logWarn("No SAM template for %s level %d (%s)", sideName(z.owner), level, z.name)
    return false
  end

  if z.samGroup then
    pcall(function() if z.samGroup:IsAlive() then z.samGroup:Destroy() end end)
    z.samGroup = nil
  end

  local spawnCoord = RD.FindSafeSAMCoord(z)
  local alias = string.format("SAM_%s_%s_L%d_E%d", sideName(z.owner), z.name, level, z.epoch or 0)
  local grp = SPAWN:NewWithAlias(tpl, alias):SpawnFromCoordinate(spawnCoord)
  if grp then
    z.samGroup = grp
    z.samLevel = level
    logInfo("Deployed %s at %s (%s)", SAM_LABELS[level] or ("L" .. level), z.name, sideName(z.owner))
    return true
  end
  return false
end

function RD.DeployFOBUpgrade(z, level)
  if z.kind ~= "FOB" then return false end
  if z.owner ~= coalition.side.BLUE and z.owner ~= coalition.side.RED then return false end
  if level < 1 or level > (RD.CONFIG.FOB_MAX_UPGRADE or 3) then return false end
  local tpl = RD.Templates.fobUpgrades[level]
  if not tpl then
    logWarn("No FOBUPGRADE%d static template resolved for %s", level, z.name)
    return false
  end

  local sideCfg = RD.CONFIG.DEF[z.owner]
  local off = RD.CONFIG.FOB_UPGRADE_OFFSETS[level] or { dist = 50 * level, hdg = 90 * level }
  local pos = z.coord:Translate(off.dist, off.hdg)
  local alias = string.format("%s_E%d_UPG%d", z.name, z.epoch or 0, level)
  local sp = SPAWNSTATIC:NewFromStatic(tpl, sideCfg.country)
  sp.CoalitionID = z.owner
  local st = sp:SpawnFromCoordinate(pos, 0, alias)
  if st then
    z.upgradeStatics = z.upgradeStatics or {}
    z.upgradeStatics[level] = st
    z.upgradeLevel = math.max(z.upgradeLevel or 0, level)
    logInfo("Built FOBUPGRADE%d at %s (%s)", level, z.name, sideName(z.owner))
    return true
  end
  return false
end

local CITY_SLOT_PAIRS = {
  { 1, 2 }, { 1, 3 }, { 1, 4 }, { 2, 3 }, { 2, 4 }, { 3, 4 },
}

local CITY_UPGRADE_NAMES = {
  [1] = "Supply Depot",
  [2] = "Arms Factory",
  [3] = "Comms Relay",
  [4] = "Fuel Bunker",
}

function RD.GetCityAllowedSlots(cityName)
  local sum = 0
  for i = 1, #cityName do
    sum = sum + string.byte(cityName, i)
  end
  return CITY_SLOT_PAIRS[(sum % #CITY_SLOT_PAIRS) + 1]
end

local function findSafeCityUpgradeCoord(z, slot)
  local startDeg = ((slot - 1) * 90) % 360
  local rings = RD.CONFIG.CITY_UPGRADE_RINGS_M or { 200, 350, 500 }
  for _, strict in ipairs({ true, false }) do
    for _, dist in ipairs(rings) do
      for step = 0, 11 do
        local deg = (startDeg + step * 30) % 360
        local cand = z.coord:Translate(dist, deg)
        if isSafeSAMSite(cand, strict, 45) then
          return cand
        end
      end
    end
  end
  return z.coord:Translate(200, startDeg)
end

function RD.DeployCityUpgrade(z, slot)
  if z.kind ~= "CITY" then return false end
  if z.owner ~= coalition.side.BLUE and z.owner ~= coalition.side.RED then return false end
  local tpl = RD.Templates.cityUpgrades[slot]
  if not tpl then
    logWarn("No CITYUPGRADE%d static template resolved for %s", slot, z.name)
    return false
  end

  local sideCfg = RD.CONFIG.DEF[z.owner]
  local pos = findSafeCityUpgradeCoord(z, slot)
  local alias = string.format("%s_E%d_CUPG%d", z.name, z.epoch or 0, slot)
  local sp = SPAWNSTATIC:NewFromStatic(tpl, sideCfg.country)
  sp.CoalitionID = z.owner
  local st = sp:SpawnFromCoordinate(pos, 0, alias)
  if st then
    z.cityUpgrades = z.cityUpgrades or {}
    z.cityUpgrades[slot] = st
    logInfo("Built CITYUPGRADE%d (%s) at %s (%s)", slot, CITY_UPGRADE_NAMES[slot] or "?", z.name, sideName(z.owner))
    return true
  end
  return false
end

RD.SideBonuses = {
  [coalition.side.BLUE] = { c1 = 0, c2 = 0, c3 = 0, c4 = 0, attackDiscount = 0, ticBonus = 0, samCostMult = 1, poolCapBonus = 0, extraAttacks = 0, incomeMult = 1.0, ownedCount = 0 },
  [coalition.side.RED]  = { c1 = 0, c2 = 0, c3 = 0, c4 = 0, attackDiscount = 0, ticBonus = 0, samCostMult = 1, poolCapBonus = 0, extraAttacks = 0, incomeMult = 1.0, ownedCount = 0 },
}

function RD.OnCampaignEvent(evName, zone, extra)
  if RD.Missions and RD.Missions.OnCampaignEvent then
    local ok, err = pcall(RD.Missions.OnCampaignEvent, evName, zone, extra)
    if not ok then
      logWarn("RD.Missions.OnCampaignEvent(%s) error: %s", tostring(evName), tostring(err))
    end
  end
end

function RD.RecomputeSideBonuses()
  local counts = {
    [coalition.side.BLUE] = { 0, 0, 0, 0 },
    [coalition.side.RED]  = { 0, 0, 0, 0 },
  }
  local owned = { [coalition.side.BLUE] = 0, [coalition.side.RED] = 0 }

  for _, z in ipairs(RD.ZoneList) do
    if z.owner == coalition.side.BLUE or z.owner == coalition.side.RED then
      owned[z.owner] = owned[z.owner] + 1

      if z.kind == "FOB" and z.upgradeStatics then
        local maxAlive = 0
        for lvl = 1, (RD.CONFIG.FOB_MAX_UPGRADE or 3) do
          local st = z.upgradeStatics[lvl]
          if st then
            if st.IsAlive and st:IsAlive() then
              if lvl > maxAlive then maxAlive = lvl end
            else
              logInfo("FOBUPGRADE%d destroyed at %s!", lvl, z.name)
              z.upgradeStatics[lvl] = nil
            end
          end
        end
        z.upgradeLevel = maxAlive
      end

      if z.kind == "CITY" then
        for slot, st in pairs(z.cityUpgrades or {}) do
          if st and st.IsAlive and st:IsAlive() then
            counts[z.owner][slot] = (counts[z.owner][slot] or 0) + 1
          else
            logInfo("CITYUPGRADE%d (%s) destroyed at %s!", slot, CITY_UPGRADE_NAMES[slot] or "?", z.name)
            z.cityUpgrades[slot] = nil
          end
        end
      end
    end
  end

  local totalOwned = math.max(1, owned[coalition.side.BLUE] + owned[coalition.side.RED])
  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    local c = counts[sideId]
    local share = owned[sideId] / totalOwned
    local incomeMult = 1.0
    local desperateBonus = 0
    if RD.CONFIG.LOSS_COMP_ENABLED then
      local rawShift = (0.5 - share) * (RD.CONFIG.LOSS_COMP_SCALE or 0.60)
      incomeMult = 1.0 + math.max(-0.10, math.min(RD.CONFIG.LOSS_COMP_MAX_BONUS or 0.25, rawShift))
      if share < (RD.CONFIG.LOSS_COMP_DESPERATE_RATIO or 0.30) then
        desperateBonus = 1
      end
    end

    RD.SideBonuses[sideId] = {
      c1             = c[1],
      c2             = c[2],
      c3             = c[3],
      c4             = c[4],
      attackDiscount = math.min(25, c[2] * 5),
      ticBonus       = math.min(0.10, c[2] * 0.02),
      samCostMult    = math.max(0.60, 1 - c[3] * 0.10),
      poolCapBonus   = math.min(250, c[4] * 50),
      extraAttacks   = ((c[4] >= 3) and 1 or 0) + desperateBonus,
      incomeMult     = incomeMult,
      ownedCount     = owned[sideId],
    }
  end
end

function RD.HandOverZone(z, newSide, restoredStock)
  -- Wipe all SAMs and FOB upgrades whenever ownership changes/initializes
  RD.WipeZoneDefenses(z)

  if z.kind == "CITY" then
    z.owner = newSide
    z.epoch = (z.epoch or 0) + 1
    return
  end

  -- Cancel active missions from old legion
  for _, m in ipairs(z.activeMissions or {}) do
    pcall(function() if m.Cancel then m:Cancel() end end)
  end
  z.activeMissions = {}

  if z.legion then
    local oldChief = RD.Chiefs[z.owner]
    if oldChief then oldChief:RemoveLegion(z.legion) end
    pcall(function() z.legion:Stop() end)
    z.legion = nil
  end
  if z.brigade then
    local oldChief = RD.Chiefs[z.owner]
    if oldChief then oldChief:RemoveLegion(z.brigade) end
    pcall(function() z.brigade:Stop() end)
    z.brigade = nil
  end
  if z.warehouseStatic then
    pcall(function() z.warehouseStatic:Destroy() end)
    z.warehouseStatic = nil
  end

  z.epoch = (z.epoch or 0) + 1
  z.owner = newSide

  if newSide ~= coalition.side.BLUE and newSide ~= coalition.side.RED then
    return
  end

  if z.kind == "AIRBASE" and z.airbase then
    z.airbase:SetCoalition(newSide)
  end

  local whTpl = (z.kind == "FARP" and z.farpStaticTemplate)
                or (z.kind == "FOB" and RD.Templates.fobBase)
                or RD.Templates.warehouseStatic
  if not whTpl then
    logWarn("No warehouse/FARP/FOB static template resolved; cannot create legion for %s", z.name)
    return
  end

  -- Destroy initial ME-placed FARP static on first handover so it doesn't duplicate
  if z.kind == "FARP" and z.farpStaticTemplate then
    local orig = STATIC:FindByName(z.name, false)
    if orig then
      pcall(function() orig:Destroy() end)
    end
  end

  local sideCfg = RD.CONFIG.DEF[newSide]
  local alias = z.name .. "_" .. z.epoch
  local sp = SPAWNSTATIC:NewFromStatic(whTpl, sideCfg.country)
  sp.CoalitionID = newSide
  local spawnCoord = ((z.kind == "FARP" and z.farpStaticTemplate) or (z.kind == "FOB" and RD.Templates.fobBase)) and z.coord or z.warehouseCoord
  local staticSuffix = (z.kind == "FARP" and z.farpStaticTemplate) and "_FARP"
                       or ((z.kind == "FOB" and RD.Templates.fobBase) and "_FOB" or "_WH")
  z.warehouseStatic = sp:SpawnFromCoordinate(spawnCoord, 0, alias .. staticSuffix)

  if not z.warehouseStatic then
    logWarn("Failed to spawn warehouse/FARP static for %s", z.name)
    return
  end

  local L = (z.kind == "AIRBASE")
    and AIRWING:New(z.warehouseStatic:GetName(), alias)
    or  BRIGADE:New(z.warehouseStatic:GetName(), alias)

  if not L then
    logWarn("Failed to create LEGION for %s", z.name)
    return
  end

  function L:onafterCaptured() end

  -- WS3: Explicit airbase binding verification, takeoff/despawn defaults, and per-airbase launch throttle
  if z.kind == "AIRBASE" and z.airbase then
    local expectedName = z.airbase:GetName()
    local detectedName = (L.GetAirbaseName and L:GetAirbaseName()) or "NONE"
    local corrected = false
    if detectedName ~= expectedName then
      L:SetAirbase(z.airbase)
      corrected = true
    end
    local boundName = (L.GetAirbaseName and L:GetAirbaseName()) or "NONE"
    env.info(string.format(
      '[RD] AIRBASE_BIND base="%s" alias="%s" detected="%s" bound="%s" corrected=%s',
      tostring(expectedName), tostring(alias), tostring(detectedName), tostring(boundName), tostring(corrected)
    ))

    local awTakeoff = RD.CONFIG.AIRBASE_TAKEOFF_TYPE or "Hot"
    L:SetTakeoffType(awTakeoff)
    if RD.CONFIG.AIRBASE_DESPAWN_AFTER_LANDING ~= false then
      L:SetDespawnAfterLanding(true)
    end
    if RD.CONFIG.AIRBASE_DESPAWN_AFTER_HOLDING ~= false then
      L:SetDespawnAfterHolding(true)
    end
    if RD.CONFIG.AIRBASE_SAFE_PARKING ~= false and L.SetSafeParkingOn then
      L:SetSafeParkingOn()
    end
    if RD.CONFIG.AIRBASE_STATUS_UPDATE_SEC and L.SetStatusUpdate then
      L:SetStatusUpdate(RD.CONFIG.AIRBASE_STATUS_UPDATE_SEC)
    end

    local origCheckQueue = L.CheckMissionQueue
    local abName = expectedName
    local isAirStart = type(awTakeoff) == "string" and awTakeoff:lower() == "air"
    L._rdLastLaunchTime = 0
    L._rdLastThrottleLog = 0
    function L:CheckMissionQueue()
      local now = timer.getTime()
      if RD.CheckAirbaseCongestion and (now - (RD._LastCongestionCheck or 0)) >= (RD.CONFIG.AIRBASE_CONGESTION_CHECK_SEC or 60) then
        pcall(RD.CheckAirbaseCongestion)
      end

      local staggerSec = RD.CONFIG.AIRBASE_LAUNCH_STAGGER_SEC or 45
      if self._rdLastLaunchTime > 0 and (now - self._rdLastLaunchTime) < staggerSec then
        return nil
      end

      local maxConcurrent = RD.CONFIG.AIRBASE_MAX_CONCURRENT_MISSIONS or 3
      local onMission = (self.CountAssetsOnMission and self:CountAssetsOnMission()) or 0
      if onMission >= maxConcurrent then
        if (now - (self._rdLastThrottleLog or 0)) >= 60 then
          self._rdLastThrottleLog = now
          env.info(string.format(
            '[RD] AIRBASE_CAP base="%s" alias="%s" activeSorties=%d maxSorties=%d reason=CONCURRENT_CAP',
            tostring(abName), tostring(self.alias), onMission, maxConcurrent
          ))
        end
        return nil
      end

      if not isAirStart then
        local maxGround = RD.CONFIG.AIRBASE_MAX_GROUND_BEFORE_HOLD or 2
        local groundCount = (RD._AirbaseGroundCounts and RD._AirbaseGroundCounts[abName]) or 0
        if groundCount >= maxGround then
          if (now - (self._rdLastThrottleLog or 0)) >= 60 then
            self._rdLastThrottleLog = now
            env.info(string.format(
              '[RD] AIRBASE_CAP base="%s" alias="%s" groundCount=%d maxGround=%d reason=GROUND_CONGESTION_HOLD',
              tostring(abName), tostring(self.alias), groundCount, maxGround
            ))
          end
          return nil
        end
      end

      local launched = origCheckQueue(self)
      if launched then
        self._rdLastLaunchTime = now
        env.info(string.format(
          '[RD] AIRBASE_LAUNCH base="%s" alias="%s" activeSorties=%d maxSorties=%d staggerSec=%d takeoff=%s',
          tostring(abName), tostring(self.alias), onMission + 1, maxConcurrent, staggerSec, tostring(awTakeoff)
        ))
      end
      return launched
    end
  end

  local kindDef = sideCfg[z.kind]
  if z.kind == "AIRBASE" and kindDef and kindDef.squadrons then
    for _, sqDef in ipairs(kindDef.squadrons) do
      if _DATABASE and _DATABASE.Templates and _DATABASE.Templates.Groups and _DATABASE.Templates.Groups[sqDef.template] then
        local cnt = (restoredStock and restoredStock[sqDef.template]) or sqDef.count
        local sq = SQUADRON:New(sqDef.template, cnt, alias .. "_" .. sqDef.template)
        sq:SetGrouping(sqDef.grouping or 1)
        -- WS3: Set takeoff & despawn on SQUADRON before AddSquadron (Moose resets asset.takeoffType = cohort.takeoffType on return)
        local sqTakeoff = (sqDef.role == "HELO" and (RD.CONFIG.AIRBASE_HELO_TAKEOFF_TYPE or "Hot"))
                          or (RD.CONFIG.AIRBASE_TAKEOFF_TYPE or "Hot")
        sq:SetTakeoffType(sqTakeoff)
        if RD.CONFIG.AIRBASE_DESPAWN_AFTER_LANDING ~= false then
          sq:SetDespawnAfterLanding(true)
        end
        if RD.CONFIG.AIRBASE_DESPAWN_AFTER_HOLDING ~= false then
          sq:SetDespawnAfterHolding(true)
        end
        if sqDef.role == "HELO" then
          sq:SetAttribute(GROUP.Attribute.AIR_TRANSPORTHELO)
          sq:AddMissionCapability({ AUFTRAG.Type.TROOPTRANSPORT }, 100)
          L:AddSquadron(sq)
          L:NewPayload(sqDef.template, -1, { AUFTRAG.Type.TROOPTRANSPORT }, 100)
        elseif sqDef.role == "SEAD" then
          sq:SetAttribute(GROUP.Attribute.AIR_ATTACK)
          sq:AddMissionCapability({ AUFTRAG.Type.SEAD }, 100)
          L:AddSquadron(sq)
          L:NewPayload(sqDef.template, -1, { AUFTRAG.Type.SEAD }, 100)
        elseif sqDef.role == "STRIKE" then
          sq:SetAttribute(GROUP.Attribute.AIR_ATTACK)
          sq:AddMissionCapability({ AUFTRAG.Type.STRIKE, AUFTRAG.Type.BOMBING }, 100)
          L:AddSquadron(sq)
          L:NewPayload(sqDef.template, -1, { AUFTRAG.Type.STRIKE, AUFTRAG.Type.BOMBING }, 100)
        elseif sqDef.role == "CAS" then
          sq:SetAttribute(GROUP.Attribute.AIR_ATTACK)
          sq:AddMissionCapability({ AUFTRAG.Type.CAS, AUFTRAG.Type.BAI }, 100)
          L:AddSquadron(sq)
          L:NewPayload(sqDef.template, -1, { AUFTRAG.Type.CAS, AUFTRAG.Type.BAI }, 100)
        else
          sq:SetAttribute(GROUP.Attribute.AIR_FIGHTER)
          sq:AddMissionCapability({ AUFTRAG.Type.CAP, AUFTRAG.Type.INTERCEPT }, 100)
          L:AddSquadron(sq)
          L:NewPayload(sqDef.template, -1, { AUFTRAG.Type.CAP, AUFTRAG.Type.INTERCEPT }, 100)
        end
      end
    end
  elseif kindDef and kindDef.platoons then
    for _, plDef in ipairs(kindDef.platoons) do
      local cnt = (restoredStock and restoredStock[plDef.template]) or plDef.count
      local pl = PLATOON:New(plDef.template, cnt, alias .. "_" .. plDef.template)
      pl:SetGrouping(plDef.grouping or 1)
      pl:SetAttribute(GROUP.Attribute.GROUND_TRUCK)
      pl:AddMissionCapability({ AUFTRAG.Type.ONGUARD, AUFTRAG.Type.ARMOREDGUARD, AUFTRAG.Type.PATROLZONE, AUFTRAG.Type.CAPTUREZONE }, 100)
      L:AddPlatoon(pl)
    end
  end

  local chief = RD.Chiefs[newSide]
  if chief then chief:AddLegion(L) end
  L:Start()
  z.legion = L

  -- Companion ground brigade for AIRBASE convoy dispatch (if platoons configured)
  if z.kind == "AIRBASE" and kindDef and kindDef.platoons then
    local bAlias = alias .. "_BRG"
    local B = BRIGADE:New(z.warehouseStatic:GetName(), bAlias)
    if B then
      function B:onafterCaptured() end
      for _, plDef in ipairs(kindDef.platoons) do
        local cnt = (restoredStock and restoredStock[plDef.template]) or plDef.count
        local pl = PLATOON:New(plDef.template, cnt, bAlias .. "_" .. plDef.template)
        pl:SetGrouping(plDef.grouping or 1)
        pl:SetAttribute(GROUP.Attribute.GROUND_TRUCK)
        pl:AddMissionCapability({ AUFTRAG.Type.ONGUARD, AUFTRAG.Type.ARMOREDGUARD, AUFTRAG.Type.PATROLZONE, AUFTRAG.Type.CAPTUREZONE }, 100)
        B:AddPlatoon(pl)
      end
      if chief then chief:AddLegion(B) end
      B:Start()
      z.brigade = B
    end
  elseif L.IsBrigade and L:IsBrigade() then
    z.brigade = L
  end

  logInfo("HandOverZone %s -> %s (epoch=%d, alias=%s)", z.name, sideName(newSide), z.epoch, alias)
end

-- WS3: Periodic airbase taxi / parked-blocked congestion monitor (zero extra timers; also callable from EconomyTick)
RD._AirbaseGroundTracker = RD._AirbaseGroundTracker or {}
RD._AirbaseGroundCounts  = RD._AirbaseGroundCounts  or {}
RD._AirbaseBlockedCounts = RD._AirbaseBlockedCounts or {}
RD._AirbaseAlertTimes    = RD._AirbaseAlertTimes    or {}
RD._LastCongestionCheck  = RD._LastCongestionCheck  or 0

function RD.CheckAirbaseCongestion()
  local now = timer.getTime()
  RD._LastCongestionCheck = now

  local radiusM     = RD.CONFIG.AIRBASE_CONGESTION_RADIUS_M or 2500
  local radiusSq    = radiusM * radiusM
  local maxTaxiSpd  = RD.CONFIG.AIRBASE_TAXI_MAX_SPEED_MPS or 15
  local blockedSec  = RD.CONFIG.AIRBASE_BLOCKED_SEC or 180
  local threshold   = RD.CONFIG.AIRBASE_BLOCKED_THRESHOLD or 2
  local alertCd     = RD.CONFIG.AIRBASE_ALERT_COOLDOWN_SEC or 180

  -- Collect active airbase coordinates once
  local airbases = {}
  local groundCounts = {}
  local blockedCounts = {}
  for _, z in ipairs(RD.ZoneList or {}) do
    if z.kind == "AIRBASE" and z.airbase then
      local ok, pt = pcall(function() return z.airbase:GetCoordinate():GetVec3() end)
      if ok and pt then
        local abName = z.airbase:GetName()
        table.insert(airbases, { name = abName, x = pt.x, z = pt.z })
        groundCounts[abName] = 0
        blockedCounts[abName] = 0
      end
    end
  end

  if #airbases == 0 then
    RD._AirbaseGroundCounts = groundCounts
    RD._AirbaseBlockedCounts = blockedCounts
    return {}
  end

  local seenGround = {}
  local sides = { coalition.side.BLUE, coalition.side.RED }
  local cats  = { Group.Category.AIRPLANE, Group.Category.HELICOPTER }

  for _, side in ipairs(sides) do
    for _, cat in ipairs(cats) do
      local groups = coalition.getGroups(side, cat) or {}
      for _, grp in ipairs(groups) do
        if grp and grp:isExist() then
          local units = grp:getUnits() or {}
          for _, u in ipairs(units) do
            if u and u:isExist() and u:getLife() >= 1 and (not u:getPlayerName()) and (not u:inAir()) then
              local pt = u:getPoint()
              if pt then
                local bestName, bestDistSq = nil, radiusSq
                for _, ab in ipairs(airbases) do
                  local dx = pt.x - ab.x
                  local dz = pt.z - ab.z
                  local dSq = dx * dx + dz * dz
                  if dSq <= bestDistSq then
                    bestDistSq = dSq
                    bestName = ab.name
                  end
                end
                if bestName then
                  groundCounts[bestName] = (groundCounts[bestName] or 0) + 1
                  local uName = u:getName()
                  seenGround[uName] = true
                  local tr = RD._AirbaseGroundTracker[uName]
                  if not tr or tr.base ~= bestName then
                    tr = { base = bestName, since = now }
                    RD._AirbaseGroundTracker[uName] = tr
                  end
                  local v = u:getVelocity()
                  local spd = v and math.sqrt((v.x or 0) * (v.x or 0) + (v.z or 0) * (v.z or 0)) or 0
                  if spd <= maxTaxiSpd and (now - tr.since) >= blockedSec then
                    blockedCounts[bestName] = (blockedCounts[bestName] or 0) + 1
                  end
                end
              end
            end
          end
        end
      end
    end
  end

  -- Prune units no longer on ground at any airbase (keeps tracker bounded)
  for uName in pairs(RD._AirbaseGroundTracker) do
    if not seenGround[uName] then
      RD._AirbaseGroundTracker[uName] = nil
    end
  end

  RD._AirbaseGroundCounts = groundCounts
  RD._AirbaseBlockedCounts = blockedCounts

  local summary = {}
  for _, ab in ipairs(airbases) do
    local abName = ab.name
    local gCnt = groundCounts[abName] or 0
    local bCnt = blockedCounts[abName] or 0
    local alerted = false
    if bCnt > threshold then
      local lastAlert = RD._AirbaseAlertTimes[abName] or -alertCd
      if (now - lastAlert) >= alertCd then
        RD._AirbaseAlertTimes[abName] = now
        alerted = true
        env.info(string.format(
          '[RD] AIRBASE_ALERT base="%s" blockedCount=%d groundCount=%d threshold=%d blockedSec=%d reason=TAXI_OR_PARKED_BLOCKED',
          tostring(abName), bCnt, gCnt, threshold, blockedSec
        ))
      end
    end
    summary[abName] = { ground = gCnt, blocked = bCnt, alert = alerted }
  end

  return summary
end

-- ============================================================================
-- 7. PERSISTENCE (Atomic JSON write, .bak recovery, MissionEnd hook)
-- ============================================================================
function RD.GetSavePath()
  if not lfs then return nil end
  return lfs.writedir() .. RD.CONFIG.SAVE_SUBDIR .. RD.CONFIG.SAVE_FILE_PREFIX .. RD.CONFIG.MISSION_NAME .. ".json"
end

function RD.SaveState(reason)
  if not RD.PersistenceEnabled then return false end
  local path = RD.GetSavePath()
  if not path then return false end

  if RD.ApplyPendingV2Restore then
    pcall(RD.ApplyPendingV2Restore)
  end

  local ok, err = pcall(function()
    local dir = lfs.writedir() .. RD.CONFIG.SAVE_SUBDIR
    lfs.mkdir(lfs.writedir() .. "Missions")
    lfs.mkdir(dir)

    local serializedSupplyMissions = {}
    for _, sm in ipairs(RD.SupplyMissions or {}) do
      if sm.status == "IN_TRANSIT" then
        table.insert(serializedSupplyMissions, {
          from     = sm.from,
          to       = sm.to,
          side     = sm.side,
          amount   = sm.amount,
          etaTicks = math.max(1, sm.etaTicks or 1),
        })
      end
    end

    local data = {
      version        = RD.CONFIG.SAVE_VERSION,
      economyTime    = RD.EconomyTime,
      exportPool     = {
        blue = RD.ExportPool[coalition.side.BLUE] or 0,
        red  = RD.ExportPool[coalition.side.RED] or 0,
      },
      supplyMissions = serializedSupplyMissions,
      zones          = {},
      missions       = (RD.Missions and RD.Missions.Serialize) and RD.Missions.Serialize() or nil,
    }

    for _, z in ipairs(RD.ZoneList) do
      local stableState = z.state
      if stableState == "THREATENED" or stableState == "RESUPPLY" or (stableState == "ASSAULT" and z.attackerName ~= nil) then
        stableState = "IDLE"
      elseif stableState == "BUILD" or stableState == "STAGING" or stableState == "ASSAULT" or stableState == "RETREATING" then
        stableState = "COOLDOWN"
      end

      local stock = {}
      for _, leg in ipairs({ z.legion, z.brigade }) do
        if leg and leg.cohorts then
          for _, cohort in ipairs(leg.cohorts) do
            if type(cohort.templatename) == "string" then
              stock[cohort.templatename] = cohort.Ngroups or 0
            end
          end
        end
      end

      local builtCityUpgrades = {}
      if z.kind == "CITY" and z.cityUpgrades then
        for slot = 1, 4 do
          local st = z.cityUpgrades[slot]
          if st and st.IsAlive and st:IsAlive() then
            table.insert(builtCityUpgrades, slot)
          end
        end
      end

      local savedActiveBuild = nil
      if z.activeBuild then
        savedActiveBuild = {
          kind           = z.activeBuild.kind,
          level          = z.activeBuild.level,
          cost           = z.activeBuild.cost,
          owner          = z.activeBuild.owner or z.owner,
          ticksTotal     = z.activeBuild.ticksTotal,
          ticksRemaining = z.activeBuild.ticksRemaining,
        }
      end

      local savedBuildQueue = {}
      for _, item in ipairs(z.buildQueue or {}) do
        table.insert(savedBuildQueue, {
          kind  = item.kind,
          level = item.level,
          cost  = item.cost,
        })
      end

      data.zones[z.name] = {
        owner             = z.owner,
        supply            = z.supply,
        state             = stableState,
        epoch             = z.epoch,
        repairProgress    = z.repairProgress,
        cooldownRemaining = (stableState == "COOLDOWN" and z.cooldownRemaining == 0) and RD.CONFIG.COOLDOWN_TICKS or z.cooldownRemaining,
        samLevel          = (z.samLevel and z.samLevel > 0 and z.samGroup and z.samGroup:IsAlive()) and z.samLevel or 0,
        upgradeLevel      = z.upgradeLevel or 0,
        cityUpgrades      = builtCityUpgrades,
        stock             = stock,
        -- WS4 v2 fields
        modeOverride      = z.modeOverride,
        lowSupply         = z.lowSupply == true,
        activeBuild       = savedActiveBuild,
        buildQueue        = savedBuildQueue,
      }
    end

    local encoded = JSON.encode(data, true)
    local tmp = path .. ".tmp"
    local f = assert(io.open(tmp, "w"))
    f:write(encoded)
    f:close()
    os.remove(path)
    assert(os.rename(tmp, path))
  end)

  if not ok then
    logWarn("SaveState(%s) failed: %s", tostring(reason), tostring(err))
    return false
  end
  logInfo("State saved (%s) to %s", tostring(reason), path)
  return true
end

local function migrateSaveV1ToV2(decoded)
  decoded.zones = decoded.zones or {}
  decoded.supplyMissions = decoded.supplyMissions or {}
  local lowThresh = RD.CONFIG.LOW_SUPPLY_ENTER_THRESHOLD or 25
  local maxSup = RD.CONFIG.MAX_SUPPLY or 200

  -- Distribute legacy v1 exportPool gently into owned zones (capped at +40 each)
  local legacyPool = {
    [coalition.side.BLUE] = (decoded.exportPool and tonumber(decoded.exportPool.blue)) or 0,
    [coalition.side.RED]  = (decoded.exportPool and tonumber(decoded.exportPool.red)) or 0,
  }

  local migratedCount = 0
  for _, sz in pairs(decoded.zones) do
    if type(sz) == "table" then
      migratedCount = migratedCount + 1
      local sideId = sz.owner
      if sideId and legacyPool[sideId] and legacyPool[sideId] > 0 then
        local room = math.max(0, maxSup - (tonumber(sz.supply) or 0))
        local grant = math.min(40, room, legacyPool[sideId])
        if grant > 0 then
          sz.supply = (tonumber(sz.supply) or 0) + grant
          legacyPool[sideId] = legacyPool[sideId] - grant
        end
      end
      sz.modeOverride = sz.modeOverride or nil
      sz.lowSupply    = (tonumber(sz.supply) or 0) < lowThresh
      sz.activeBuild  = sz.activeBuild or nil
      sz.buildQueue   = sz.buildQueue or {}
    end
  end

  decoded.exportPool = { blue = 0, red = 0 }
  decoded.version = 2
  env.info(string.format("[RD] ECONOMY event=SAVE_MIGRATE fromVersion=1 toVersion=2 zones=%d", migratedCount))
  return decoded
end

function RD.LoadState()
  if not RD.PersistenceEnabled then return nil end
  local path = RD.GetSavePath()
  if not path or not lfs.attributes(path) then return nil end

  local ok, result = pcall(function()
    local f = assert(io.open(path, "r"))
    local raw = f:read("*a")
    f:close()
    local decoded = JSON.decode(raw)
    assert(type(decoded) == "table" and type(decoded.version) == "number", "Invalid save header")
    if decoded.version == 1 then
      decoded = migrateSaveV1ToV2(decoded)
    end
    assert(decoded.version == RD.CONFIG.SAVE_VERSION, "Version mismatch: got " .. tostring(decoded.version))
    return decoded
  end)

  if not ok then
    logWarn("LoadState failed (%s) — keeping corrupt file as .bak and starting fresh.", tostring(result))
    pcall(function()
      os.remove(path .. ".bak")
      os.rename(path, path .. ".bak")
    end)
    return nil
  end
  RD._PendingV2Restore = result
  logInfo("Loaded campaign save v%d from %s (economyTime=%s)", result.version, path, tostring(result.economyTime))
  return result
end

-- ============================================================================
-- 8. FRONTLINE STATE MACHINE & TIC INTEGRATION
-- ============================================================================
local function spawnTICFormationAt(sideId, formationName, targetCoord, hdgDeg, uniqueTag)
  local tpl = RD.Templates.tic[sideId] and RD.Templates.tic[sideId][formationName]
  if not tpl or #tpl.groups == 0 then
    logWarn("Missing TIC formation template [%s] %s", sideName(sideId), tostring(formationName))
    return nil
  end

  local spawnedGroups = {}
  local leaderIndex = 1
  local rad = math.rad(hdgDeg or 0)
  local cosA, sinA = math.cos(rad), math.sin(rad)

  for idx, gInfo in ipairs(tpl.groups) do
    if gInfo.leader then leaderIndex = idx end
    local dx = gInfo.x - tpl.centroid.x
    local dy = gInfo.y - tpl.centroid.y
    -- Rotate relative offset around centroid
    local rx = dx * cosA - dy * sinA
    local ry = dx * sinA + dy * cosA
    local spawnCoord = COORDINATE:New(targetCoord.x + rx, 0, targetCoord.z + ry)
    local sp = SPAWN:NewWithAlias(gInfo.name, string.format("%s_%s_%d", uniqueTag, gInfo.role, idx))
    local grp = sp:SpawnFromCoordinate(spawnCoord)
    if grp then
      table.insert(spawnedGroups, grp)
    end
  end

  if #spawnedGroups == 0 then return nil end
  local form = GLSCO.battle:RegisterRuntimeFormation(uniqueTag, spawnedGroups, hdgDeg or 0, leaderIndex)
  if form and RD.CONFIG.DEBUG then
    pcall(function() form:Draw() end)
  end
  return form
end

function RD.LaunchTIC(attacker, target)
  attacker.state = "ASSAULT"
  target.state   = "ASSAULT"
  attacker.battleResolved = false

  local hdgToTarget = attacker.stagingCoord:HeadingTo(target.coord)
  local hdgToAttacker = target.coord:HeadingTo(attacker.stagingCoord)
  local attackCoord = target.coord:Translate(RD.CONFIG.ATTACK_OFFSET_M, hdgToAttacker)

  local atkTag = string.format("ATK_%s_%s_%d", attacker.name, target.name, attacker.epoch)
  local defTag = string.format("DEF_%s_%d", target.name, target.epoch)

  local atkSideCfg = RD.CONFIG.DEF[attacker.owner]
  local atkForm = spawnTICFormationAt(attacker.owner, atkSideCfg.ticForm, attacker.stagingCoord, hdgToTarget, atkTag)
  attacker.ticFormation = atkForm

  local defForm = nil
  if target.owner == coalition.side.BLUE or target.owner == coalition.side.RED then
    local defSideCfg = RD.CONFIG.DEF[target.owner]
    defForm = spawnTICFormationAt(target.owner, defSideCfg.ticForm, target.coord, hdgToAttacker, defTag)
    target.defFormation = defForm
  end

  local function resolveBattle(winnerSide)
    if attacker.battleResolved then return end
    attacker.battleResolved = true

    if winnerSide == attacker.owner then
      logInfo("TIC Battle WON by attacker %s (%s) over %s", attacker.name, sideName(attacker.owner), target.name)
      if defForm then GLSCO.battle:RemoveFormation(defForm); target.defFormation = nil end
      if atkForm then
        local opts = GLSCO_WP_OPTIONS:New(nil, nil, nil, false, true, nil, 35, GLSCO_COMBATANT.ROE.KILL)
        atkForm:MoveToCustomWP(target.coord, hdgToTarget, nil, opts)
      end
      target.ops._allowCampaignCapture = true
      target.ops:Captured(attacker.owner)
      target.ops._allowCampaignCapture = false
      RD.HandOverZone(target, attacker.owner)

      -- Survivors stay as garrison; clear campaign battle refs
      attacker.ticFormation = nil
      attacker.targetName = nil
      target.attackerName = nil
      attacker.state = "COOLDOWN"
      attacker.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
      target.state = "IDLE"
      RD.UpdateFrontlineHops()
      RD.SaveState("capture_" .. target.name)
    else
      logInfo("TIC Battle LOST by attacker %s; defender %s holds", attacker.name, target.name)
      if RD.CONFIG.WIPE_ON_DEFENDER_WIN and defForm then
        GLSCO.battle:RemoveFormation(defForm)
        target.defFormation = nil
      end
      target.supply = math.max(0, target.supply - 30)
      target.state = "REPAIRING"
      target.repairProgress = 0
      target.attackerName = nil

      attacker.state = "RETREATING"
      if atkForm then
        local hdgBack = target.coord:HeadingTo(attacker.coord)
        local opts = GLSCO_WP_OPTIONS:New(nil, nil, nil, true, false, nil, 50, GLSCO_COMBATANT.ROE.HOLD)
        atkForm:MoveToCustomWP(attacker.coord, hdgBack, nil, opts)
      end

      -- One-shot retreat cleanup timer (documented in TIMER_BUDGET.md)
      TIMER:New(function()
        if attacker.ticFormation then
          GLSCO.battle:RemoveFormation(attacker.ticFormation)
          attacker.ticFormation = nil
        end
        attacker.targetName = nil
        attacker.state = "COOLDOWN"
        attacker.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
        RD.SaveState("retreat_cleanup_" .. attacker.name)
      end):Start(RD.CONFIG.RETREAT_CLEANUP_SEC)
    end
    RD.OnCampaignEvent("TIC_RESOLVED", target, { attacker = attacker, winnerSide = winnerSide })
  end

  -- Unoccupied neutral/unformed target falls immediately to attacker
  if not defForm then
    resolveBattle(attacker.owner)
    return
  end

  local atkThresh = math.max(0.15, RD.CONFIG.TIC_STRENGTH_THRESHOLD - ((RD.SideBonuses[attacker.owner] and RD.SideBonuses[attacker.owner].ticBonus) or 0))
  local defThresh = math.max(0.15, RD.CONFIG.TIC_STRENGTH_THRESHOLD - ((RD.SideBonuses[target.owner] and RD.SideBonuses[target.owner].ticBonus) or 0))

  if atkForm then
    local opts = GLSCO_WP_OPTIONS:New(nil, nil, nil, false, true, nil, 40, GLSCO_COMBATANT.ROE.KILL)
    atkForm:MoveToCustomWP(attackCoord, hdgToTarget, nil, opts)
    atkForm:WatchStrength(atkThresh, function()
      resolveBattle(target.owner)
    end)
  else
    resolveBattle(target.owner)
    return
  end

  defForm:WatchStrength(defThresh, function()
    resolveBattle(attacker.owner)
  end)

  RD.OnCampaignEvent("TIC_STARTED", target, { attacker = attacker })
  RD.SaveState("assault_started_" .. target.name)
end

function RD.DispatchNextConvoy(attacker, target)
  local brigade = attacker.brigade or (attacker.legion and attacker.legion.IsBrigade and attacker.legion:IsBrigade() and attacker.legion)
  if not brigade then
    logWarn("Attacker %s has no BRIGADE for convoy; skipping straight to LaunchTIC.", attacker.name)
    RD.LaunchTIC(attacker, target)
    return
  end

  local pl = brigade.cohorts and brigade.cohorts[1]
  if pl then
    brigade:AddAssetToPlatoon(pl, 1)
  end

  local mission = AUFTRAG:NewONGUARD(attacker.stagingCoord)
  table.insert(attacker.convoyMissions, mission)
  table.insert(attacker.activeMissions, mission)

  local function checkStagingComplete()
    if attacker.state ~= "BUILD" and attacker.state ~= "STAGING" then return end
    if attacker.convoysProduced >= RD.CONFIG.CONVOYS_PER_ATTACK
       and (attacker.convoysArrived + attacker.convoysLost) >= RD.CONFIG.CONVOYS_PER_ATTACK then
      for _, cm in ipairs(attacker.convoyMissions) do
        pcall(function()
          for _, og in ipairs(cm:GetOpsGroups() or {}) do
            if og.GetGroup and og:GetGroup() then og:GetGroup():Destroy() end
          end
          cm:Cancel()
        end)
      end
      attacker.convoyMissions = {}
      if attacker.convoysArrived >= 1 then
        RD.LaunchTIC(attacker, target)
      else
        logWarn("All convoys lost for %s -> %s; aborting attack.", attacker.name, target.name)
        attacker.targetName = nil
        target.attackerName = nil
        attacker.state = "COOLDOWN"
        attacker.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
        target.state = "IDLE"
        RD.SaveState("convoy_all_lost_" .. attacker.name)
      end
    end
  end

  function mission:OnAfterExecuting()
    attacker.convoysArrived = attacker.convoysArrived + 1
    logInfo("Convoy %d/%d arrived at staging for %s -> %s",
      attacker.convoysArrived, RD.CONFIG.CONVOYS_PER_ATTACK, attacker.name, target.name)
    checkStagingComplete()
  end

  function mission:OnAfterFailed()
    attacker.convoysLost = attacker.convoysLost + 1
    checkStagingComplete()
  end

  local chief = RD.Chiefs[attacker.owner]
  if chief and chief.commander then
    chief.commander:AddMission(mission)
  end
end

function RD.LaunchLightAssault(attacker, target)
  local iftTpl = RD.Templates.ift[attacker.owner]
  local chief  = RD.Chiefs[attacker.owner]
  if not iftTpl or not chief or not chief.commander then
    logWarn("LaunchLightAssault missing IFT template or Chief for %s; falling back to TIC.", attacker.name)
    RD.LaunchTIC(attacker, target)
    return
  end

  local pickupCoord = attacker.coord or attacker.warehouseCoord
  local spawnAlias  = string.format("IFT_%s_%s_%d", attacker.name, target.name, attacker.epoch or 0)
  local iftGroup    = SPAWN:NewWithAlias(iftTpl, spawnAlias):SpawnFromCoordinate(pickupCoord)
  if not iftGroup then
    logWarn("Failed to spawn IFT group %s for %s -> %s", iftTpl, attacker.name, target.name)
    attacker.targetName = nil
    attacker.lightMission = nil
    attacker.lightIftGroup = nil
    if attacker.lightArmyGroup then
      pcall(function() attacker.lightArmyGroup:Stop() end)
      attacker.lightArmyGroup = nil
    end
    target.attackerName = nil
    attacker.state = "COOLDOWN"
    attacker.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
    target.state = "IDLE"
    RD.UpdateMapLabels()
    return
  end

  local useAirwingHelo = (attacker.kind == "AIRBASE")
                         and (attacker.legion ~= nil)
                         and (RD.Templates.helo[attacker.owner] ~= nil)

  local mission
  local armyGroup = nil
  if useAirwingHelo then
    mission = AUFTRAG:NewTROOPTRANSPORT(iftGroup, target.coord, iftGroup:GetCoordinate(), 500)
  else
    armyGroup = ARMYGROUP:New(iftGroup)
    mission = AUFTRAG:NewONGUARD(target.coord)
  end

  table.insert(attacker.activeMissions, mission)

  local resolved = false
  local function finishLightAssault(success)
    if resolved or attacker.targetName ~= target.name or attacker.lightAborted then return end
    resolved = true
    local inZone = false
    if success and iftGroup and iftGroup:IsAlive() then
      local ic = iftGroup:GetCoordinate()
      if ic and ic:Get2DDistance(target.coord) <= (target.zone:GetRadius() + 500) then
        inZone = true
      end
    end
    if inZone then
      logInfo("Light Assault (%s) WON: %s -> %s", iftTpl, attacker.name, target.name)
      target.ops._allowCampaignCapture = true
      target.ops:Captured(attacker.owner)
      target.ops._allowCampaignCapture = false
      RD.HandOverZone(target, attacker.owner)
      target.state = "IDLE"
      RD.UpdateFrontlineHops()
    else
      logWarn("Light Assault FAILED/LOST: %s -> %s", attacker.name, target.name)
      target.state = "IDLE"
    end
    attacker.targetName = nil
    attacker.lightMission = nil
    attacker.lightIftGroup = nil
    if attacker.lightArmyGroup then
      pcall(function() attacker.lightArmyGroup:Stop() end)
      attacker.lightArmyGroup = nil
    end
    target.attackerName = nil
    attacker.state = "COOLDOWN"
    attacker.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
    RD.UpdateMapLabels()
    RD.SaveState((success and "ift_capture_" or "ift_failed_") .. target.name)
  end

  function mission:OnAfterExecuting()
    if not useAirwingHelo then
      finishLightAssault(true)
    end
  end
  function mission:OnAfterDone()
    finishLightAssault(true)
  end
  function mission:OnAfterFailed()
    finishLightAssault(false)
  end
  function mission:OnAfterCancel()
    finishLightAssault(false)
  end

  attacker.lightMission   = mission
  attacker.lightIftGroup  = iftGroup
  attacker.lightArmyGroup = armyGroup
  attacker.lightTicks     = 0
  attacker.lightAborted   = false

  if useAirwingHelo then
    attacker.legion:AddMission(mission)
  else
    armyGroup:AddMission(mission)
  end
  logInfo("Light Assault (%s) DISPATCHED: %s (%s) -> %s (%s)",
    useAirwingHelo and "IFT/Helo" or "IFT/Ground",
    attacker.name, sideName(attacker.owner), target.name, sideName(target.owner))
  RD.UpdateMapLabels()
  RD.SaveState("ift_assault_" .. attacker.name)
end

function RD.LaunchNeutralCapture(attacker, target)
  local brigade = attacker.brigade or (attacker.legion and attacker.legion.IsBrigade and attacker.legion:IsBrigade() and attacker.legion)
  local chief   = RD.Chiefs[attacker.owner]
  if not brigade or not chief or not chief.commander then
    logWarn("LaunchNeutralCapture missing BRIGADE/Chief for %s; capturing immediately.", attacker.name)
    target.ops._allowCampaignCapture = true
    target.ops:Captured(attacker.owner)
    target.ops._allowCampaignCapture = false
    RD.HandOverZone(target, attacker.owner)
    target.state = "IDLE"
    attacker.targetName = nil
    target.attackerName = nil
    attacker.state = "COOLDOWN"
    attacker.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
    RD.UpdateFrontlineHops()
    RD.UpdateMapLabels()
    RD.SaveState("neutral_cap_" .. target.name)
    return
  end

  local pl = brigade.cohorts and brigade.cohorts[1]
  if pl then
    brigade:AddAssetToPlatoon(pl, 1)
  end

  local mission = AUFTRAG:NewCAPTUREZONE(target.ops, attacker.owner, 35)
  table.insert(attacker.activeMissions, mission)

  local resolved = false
  local function finishNeutralCapture(success)
    if resolved or attacker.targetName ~= target.name then return end
    resolved = true
    pcall(function()
      for _, og in ipairs(mission:GetOpsGroups() or {}) do
        if og.GetGroup and og:GetGroup() then og:GetGroup():Destroy() end
      end
      if mission.Cancel then mission:Cancel() end
    end)
    if success then
      logInfo("Neutral Capture WON: %s (%s) -> %s", attacker.name, sideName(attacker.owner), target.name)
      target.ops._allowCampaignCapture = true
      target.ops:Captured(attacker.owner)
      target.ops._allowCampaignCapture = false
      RD.HandOverZone(target, attacker.owner)
      target.state = "IDLE"
      RD.UpdateFrontlineHops()
    else
      logWarn("Neutral Capture FAILED: %s -> %s", attacker.name, target.name)
      target.state = "IDLE"
    end
    attacker.targetName = nil
    target.attackerName = nil
    attacker.state = "COOLDOWN"
    attacker.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
    RD.UpdateMapLabels()
    RD.SaveState((success and "neutral_cap_" or "neutral_fail_") .. target.name)
  end

  function mission:OnAfterExecuting()
    finishNeutralCapture(true)
  end
  function mission:OnAfterDone()
    finishNeutralCapture(true)
  end
  function mission:OnAfterFailed()
    finishNeutralCapture(false)
  end
  function mission:OnAfterCancel()
    finishNeutralCapture(false)
  end

  chief.commander:AddMission(mission)
  logInfo("Neutral Capture (CAPTUREZONE) DISPATCHED: %s (%s) -> %s",
    attacker.name, sideName(attacker.owner), target.name)
  RD.UpdateMapLabels()
  RD.SaveState("neutral_cap_start_" .. attacker.name)
end

function RD.StartAttack(attacker, target)
  local useLight = RD.CONFIG.ENABLE_LIGHT_ASSAULTS
                   and (target.kind == "CITY")
                   and (RD.Templates.ift[attacker.owner] ~= nil)
  if useLight then
    attacker.state      = "ASSAULT"
    target.state        = "THREATENED"
    attacker.targetName = target.name
    target.attackerName = attacker.name
    attacker.supply     = math.max(0, attacker.supply - RD.CONFIG.IFT_SUPPLY_COST)
    RD.LaunchLightAssault(attacker, target)
    return
  end

  if target.owner == coalition.side.NEUTRAL then
    attacker.state      = "ASSAULT"
    target.state        = "THREATENED"
    attacker.targetName = target.name
    target.attackerName = attacker.name
    attacker.supply     = math.max(0, attacker.supply - RD.CONFIG.IFT_SUPPLY_COST)
    RD.LaunchNeutralCapture(attacker, target)
    return
  end

  local disc = (RD.SideBonuses[attacker.owner] and RD.SideBonuses[attacker.owner].attackDiscount) or 0
  local attackCost = math.max(50, RD.CONFIG.ATTACK_SUPPLY_COST - disc)
  attacker.state           = "BUILD"
  target.state             = "THREATENED"
  attacker.targetName      = target.name
  target.attackerName      = attacker.name
  attacker.supply          = math.max(0, attacker.supply - attackCost)
  attacker.buildProgress   = 0
  attacker.convoysProduced = 0
  attacker.convoysArrived  = 0
  attacker.convoysLost     = 0
  attacker.convoyMissions  = {}
  local hdgFromTarget = target.coord:HeadingTo(attacker.coord)
  attacker.stagingCoord = target.coord:Translate(RD.CONFIG.STAGING_DIST_M, hdgFromTarget)
  logInfo("Attack LOCKED: %s (%s) -> %s (%s)", attacker.name, sideName(attacker.owner), target.name, sideName(target.owner))
  RD.OnCampaignEvent("ATTACK_LOCKED", target, { attacker = attacker })
  RD.UpdateMapLabels()
  RD.SaveState("attack_locked_" .. attacker.name)
end

-- ============================================================================
-- 9. GLOBAL ECONOMY HEARTBEAT & WS4 LOGISTICS / BUILD QUEUE (Single Timer)
-- ============================================================================
RD.SupplyMissions = RD.SupplyMissions or {}
RD._NextSupplyMissionId = RD._NextSupplyMissionId or 0

local function logEconomy(fmt, ...)
  env.info("[RD] ECONOMY " .. string.format(fmt, ...))
end

local function getEffectiveZoneMode(z)
  if z.modeOverride and z.modeOverride ~= "" then
    z.mode = z.modeOverride
    return z.modeOverride
  end
  return z.mode or "Normal"
end

local function updateZoneLowSupply(z)
  local mode = getEffectiveZoneMode(z)
  local enterThresh = RD.CONFIG.LOW_SUPPLY_ENTER_THRESHOLD or 25
  local exitThresh  = RD.CONFIG.LOW_SUPPLY_EXIT_THRESHOLD or 45
  if not z.lowSupply and (z.supply or 0) < enterThresh then
    z.lowSupply = true
    logEconomy("zone=%s mode=%s event=LOW_SUPPLY state=ENTER supply=%.1f threshold=%d",
      z.name, mode, z.supply or 0, enterThresh)
  elseif z.lowSupply and (z.supply or 0) >= exitThresh then
    z.lowSupply = false
    logEconomy("zone=%s mode=%s event=LOW_SUPPLY state=EXIT supply=%.1f threshold=%d",
      z.name, mode, z.supply or 0, exitThresh)
  end
  return z.lowSupply == true
end

local function computeBuildTicks(cost)
  local raw = math.ceil((cost or 25) * (RD.CONFIG.BUILD_TICKS_PER_COST or 0.04))
  local minT = RD.CONFIG.BUILD_MIN_TICKS or 1
  local maxT = RD.CONFIG.BUILD_MAX_TICKS or 16
  return math.max(minT, math.min(maxT, raw))
end

local function buildItemLabel(item)
  if not item then return "UNKNOWN" end
  if item.kind == "SAM" then
    return SAM_LABELS[item.level] or ("SAM_L" .. tostring(item.level))
  elseif item.kind == "FOB_UPG" then
    return "FOB_UPG_L" .. tostring(item.level)
  elseif item.kind == "CITY_UPG" then
    return "CITY_UPG_S" .. tostring(item.level)
  end
  return tostring(item.kind) .. "_" .. tostring(item.level)
end

function RD.ApplyPendingV2Restore()
  local saved = RD._PendingV2Restore
  if not saved then return end
  RD._PendingV2Restore = nil

  if type(saved.zones) == "table" then
    for _, z in ipairs(RD.ZoneList) do
      local sz = saved.zones[z.name]
      if type(sz) == "table" then
        z.modeOverride = sz.modeOverride or nil
        if z.modeOverride then z.mode = z.modeOverride end
        z.lowSupply    = (sz.lowSupply == true)
        z.activeBuild  = (type(sz.activeBuild) == "table") and {
          kind           = sz.activeBuild.kind,
          level          = sz.activeBuild.level,
          cost           = sz.activeBuild.cost,
          owner          = sz.activeBuild.owner or z.owner,
          ticksTotal     = sz.activeBuild.ticksTotal or 1,
          ticksRemaining = sz.activeBuild.ticksRemaining or 1,
        } or nil
        z.buildQueue   = {}
        if type(sz.buildQueue) == "table" then
          for _, qi in ipairs(sz.buildQueue) do
            if type(qi) == "table" and qi.kind then
              table.insert(z.buildQueue, { kind = qi.kind, level = qi.level, cost = qi.cost })
            end
          end
        end
      end
    end
  end

  if type(saved.supplyMissions) == "table" then
    for _, sm in ipairs(saved.supplyMissions) do
      if type(sm) == "table" and sm.from and sm.to and (sm.amount or 0) > 0 then
        RD._NextSupplyMissionId = (RD._NextSupplyMissionId or 0) + 1
        table.insert(RD.SupplyMissions, {
          id           = RD._NextSupplyMissionId,
          from         = sm.from,
          to           = sm.to,
          side         = sm.side,
          amount       = sm.amount,
          transport    = "TIMED",
          etaTicks     = math.max(1, sm.etaTicks or 1),
          elapsedTicks = 0,
          status       = "IN_TRANSIT",
          auftrag      = nil,
        })
      end
    end
  end
end

-- Public helper so AI sorties (RD_Missions or campaign) deduct supply cleanly
function RD.ChargeSortieCost(sideId, zoneName, cost, reason)
  local charge = tonumber(cost) or RD.CONFIG.DEFAULT_SORTIE_COST or 8
  if charge <= 0 then return 0, 0, false end

  local z = zoneName and RD.Zones[zoneName] or nil
  if not z or z.owner ~= sideId then
    -- Fallback: pick highest-supply friendly AIRBASE (or any friendly zone)
    local bestAb, bestAny = nil, nil
    for _, cand in ipairs(RD.ZoneList) do
      if cand.owner == sideId then
        if cand.kind == "AIRBASE" and (not bestAb or (cand.supply or 0) > (bestAb.supply or 0)) then
          bestAb = cand
        end
        if not bestAny or (cand.supply or 0) > (bestAny.supply or 0) then
          bestAny = cand
        end
      end
    end
    z = bestAb or bestAny
  end
  if not z then return 0, 0, true end

  local actual = math.min(z.supply or 0, charge)
  z.supply = math.max(0, (z.supply or 0) - actual)
  local isLow = updateZoneLowSupply(z)
  logEconomy("zone=%s mode=%s event=SINK kind=SORTIE cost=%.1f supply=%.1f reason=%s",
    z.name, getEffectiveZoneMode(z), actual, z.supply, tostring(reason or "ai_sortie"))
  return actual, z.supply, isLow
end

local function computeZoneUpkeep(z)
  local upkeep = 0
  local samLvl = z.samLevel or 0
  if samLvl > 0 then
    upkeep = upkeep + ((RD.CONFIG.UPKEEP_SAM_PER_LEVEL and RD.CONFIG.UPKEEP_SAM_PER_LEVEL[samLvl]) or samLvl)
  end
  if z.kind == "FOB" and (z.upgradeLevel or 0) > 0 then
    upkeep = upkeep + (z.upgradeLevel * (RD.CONFIG.UPKEEP_FOB_UPG_PER_LVL or 0.8))
  end
  if z.kind == "CITY" and z.cityUpgrades then
    local built = 0
    for _ in pairs(z.cityUpgrades) do built = built + 1 end
    upkeep = upkeep + (built * (RD.CONFIG.UPKEEP_CITY_UPG_PER_SLOT or 1.2))
  end
  if z.kind == "AIRBASE" then
    upkeep = upkeep + (RD.CONFIG.UPKEEP_AIRBASE_BASE or 2.0)
  end
  return upkeep
end

local function processAirframeReplacement(z)
  if z.kind ~= "AIRBASE" or not z.legion or not z.legion.cohorts then return 0 end
  if z.lowSupply then return 0 end
  local cost = RD.CONFIG.AIRFRAME_REPLACE_COST or 15
  if (z.supply or 0) < cost then return 0 end

  local sideCfg = RD.CONFIG.DEF and RD.CONFIG.DEF[z.owner]
  local abDef = sideCfg and sideCfg.AIRBASE
  if not abDef or not abDef.squadrons then return 0 end

  local targetByTpl = {}
  for _, sqDef in ipairs(abDef.squadrons) do
    targetByTpl[sqDef.template] = sqDef.count or 4
  end

  for _, cohort in ipairs(z.legion.cohorts) do
    local tpl = cohort.templatename
    local desired = tpl and targetByTpl[tpl] or nil
    if desired and (cohort.Ngroups or 0) < desired then
      if z.legion.AddAssetToSquadron then
        local ok = pcall(function() z.legion:AddAssetToSquadron(cohort, 1) end)
        if ok then
          z.supply = math.max(0, z.supply - cost)
          logEconomy("zone=%s mode=%s event=SINK kind=AIRFRAME_REPLACE cost=%d supply=%.1f reason=%s",
            z.name, getEffectiveZoneMode(z), cost, z.supply, tostring(tpl))
          return cost -- max 1 airframe replaced per airbase per tick
        end
      end
    end
  end
  return 0
end

local function countSideSAMs(sideId)
  local counts = { [1] = 0, [2] = 0, [3] = 0 }
  for _, z in ipairs(RD.ZoneList) do
    if z.owner == sideId then
      if (z.samLevel or 0) > 0 then
        counts[z.samLevel] = (counts[z.samLevel] or 0) + 1
      end
      if z.activeBuild and z.activeBuild.kind == "SAM" and z.activeBuild.level then
        counts[z.activeBuild.level] = (counts[z.activeBuild.level] or 0) + 1
      end
    end
  end
  return counts
end

local function cleanupSupplyAuftrag(auftrag)
  if not auftrag then return end
  pcall(function()
    if auftrag.GetOpsGroups then
      for _, og in ipairs(auftrag:GetOpsGroups() or {}) do
        if og.GetGroup and og:GetGroup() then
          local grp = og:GetGroup()
          if grp and grp:IsAlive() then grp:Destroy() end
        end
      end
    end
    if auftrag.Cancel then auftrag:Cancel() end
  end)
end

local function completeSupplyMission(sm, delivered, reason)
  if sm.status ~= "IN_TRANSIT" then return end
  local dest = RD.Zones[sm.to]
  cleanupSupplyAuftrag(sm.auftrag)
  sm.auftrag = nil

  if delivered and dest and dest.owner == sm.side then
    sm.status = "DELIVERED"
    dest.supply = math.min(RD.CONFIG.MAX_SUPPLY, (dest.supply or 0) + sm.amount)
    updateZoneLowSupply(dest)
    logEconomy("zone=%s mode=%s event=SUPPLY_MISSION action=DELIVERED from=%s amount=%.0f supply=%.0f",
      dest.name, getEffectiveZoneMode(dest), tostring(sm.from), sm.amount, dest.supply)
  else
    sm.status = "LOST"
    logEconomy("zone=%s mode=%s event=SUPPLY_MISSION action=LOST from=%s amount=%.0f reason=%s",
      tostring(sm.to), dest and getEffectiveZoneMode(dest) or "UNKNOWN",
      tostring(sm.from), sm.amount, tostring(reason or "interdicted"))
  end
end

local function advanceSupplyMissions()
  local stillActive = {}
  local activePerSide = { [coalition.side.BLUE] = 0, [coalition.side.RED] = 0 }

  for _, sm in ipairs(RD.SupplyMissions) do
    if sm.status == "IN_TRANSIT" then
      local dest = RD.Zones[sm.to]
      if not dest or dest.owner ~= sm.side then
        completeSupplyMission(sm, false, "dest_captured")
      elseif sm.transport == "TIMED" then
        sm.etaTicks = (sm.etaTicks or 1) - 1
        if sm.etaTicks <= 0 then
          completeSupplyMission(sm, true, "timed_arrival")
        end
      elseif sm.transport == "CONVOY" then
        sm.elapsedTicks = (sm.elapsedTicks or 0) + 1
        local maxT = RD.CONFIG.SUPPLY_MISSION_MAX_TICKS or 6
        if sm.elapsedTicks >= maxT then
          -- Watchdog: if convoy is still alive close to destination, deliver; else lost
          local nearDest = false
          if sm.auftrag and sm.auftrag.GetOpsGroups then
            pcall(function()
              for _, og in ipairs(sm.auftrag:GetOpsGroups() or {}) do
                local grp = og.GetGroup and og:GetGroup()
                if grp and grp:IsAlive() then
                  local c = grp:GetCoordinate()
                  if c and dest.coord and c:Get2DDistance(dest.coord) <= 5000 then
                    nearDest = true
                  end
                end
              end
            end)
          end
          completeSupplyMission(sm, nearDest, nearDest and "watchdog_near_dest" or "convoy_timeout")
        end
      end
    end

    if sm.status == "IN_TRANSIT" then
      table.insert(stillActive, sm)
      activePerSide[sm.side] = (activePerSide[sm.side] or 0) + 1
    end
  end

  RD.SupplyMissions = stillActive
  return activePerSide
end

local function dispatchPhysicalSupply(srcZone, destZone, amount)
  local distKm = (srcZone.coord and destZone.coord) and (srcZone.coord:Get2DDistance(destZone.coord) / 1000) or 25
  local speedKm = RD.CONFIG.SUPPLY_CONVOY_SPEED_KM_TICK or 25
  local etaTicks = math.max(1, math.min(4, math.ceil(distKm / speedKm)))

  srcZone.supply = math.max(0, (srcZone.supply or 0) - amount)
  RD._NextSupplyMissionId = (RD._NextSupplyMissionId or 0) + 1

  local sm = {
    id           = RD._NextSupplyMissionId,
    from         = srcZone.name,
    to           = destZone.name,
    side         = srcZone.owner,
    amount       = amount,
    transport    = "TIMED",
    etaTicks     = etaTicks,
    elapsedTicks = 0,
    status       = "IN_TRANSIT",
    auftrag      = nil,
  }

  -- Use physical BRIGADE convoy if source zone has a brigade with an active platoon
  local brigade = srcZone.brigade
  if brigade and brigade.cohorts and brigade.cohorts[1] and brigade.AddMission then
    local okDispatch = pcall(function()
      if brigade.AddAssetToPlatoon then
        brigade:AddAssetToPlatoon(brigade.cohorts[1], 1)
      end
      local mission = AUFTRAG:NewONGUARD(destZone.warehouseCoord or destZone.coord)
      function mission:OnAfterExecuting()
        completeSupplyMission(sm, true, "convoy_arrived")
      end
      function mission:OnAfterFailed()
        completeSupplyMission(sm, false, "convoy_destroyed")
      end
      function mission:OnAfterCancel()
        completeSupplyMission(sm, false, "convoy_cancelled")
      end
      brigade:AddMission(mission)
      sm.auftrag = mission
      sm.transport = "CONVOY"
    end)
    if not okDispatch then
      sm.transport = "TIMED"
      sm.auftrag = nil
    end
  end

  table.insert(RD.SupplyMissions, sm)
  logEconomy("zone=%s mode=%s event=SUPPLY_MISSION action=DISPATCH target=%s amount=%.0f transport=%s etaTicks=%d",
    srcZone.name, getEffectiveZoneMode(srcZone), destZone.name, amount, sm.transport, etaTicks)
  return sm
end

local function selectNextBuildItem(z, mode, reserve, sideSamCounts)
  -- Tech-tree priority: 1) SAM up to mode & role & side cap, 2) FOB upgrade, 3) City upgrade
  local roleSamMax = RD.CONFIG.SAM_MAX_LEVEL[z.kind] or 0
  local modeSamMax = (RD.CONFIG.SAM_MODE_MAX_LEVEL and RD.CONFIG.SAM_MODE_MAX_LEVEL[mode]) or 0
  local maxSam = math.min(roleSamMax, modeSamMax)
  local nextSam = (z.samLevel or 0) + 1

  if nextSam <= maxSam and RD.Templates.sam[z.owner] and RD.Templates.sam[z.owner][nextSam] then
    local sideCap = (RD.CONFIG.SAM_SIDE_CAP and RD.CONFIG.SAM_SIDE_CAP[nextSam]) or 99
    if (sideSamCounts[nextSam] or 0) < sideCap then
      local samMult = (RD.SideBonuses[z.owner] and RD.SideBonuses[z.owner].samCostMult) or 1
      local samCost = math.floor((RD.CONFIG.SAM_COSTS[nextSam] or 999) * samMult)
      if ((z.supply or 0) - samCost) >= reserve then
        return { kind = "SAM", level = nextSam, cost = samCost }
      end
    end
  end

  if z.kind == "FOB" then
    local modeFobMax = (RD.CONFIG.FOB_MODE_MAX_UPGRADE and RD.CONFIG.FOB_MODE_MAX_UPGRADE[mode]) or 0
    local maxFob = math.min(RD.CONFIG.FOB_MAX_UPGRADE or 3, modeFobMax)
    local nextUpg = (z.upgradeLevel or 0) + 1
    local upgCost = RD.CONFIG.FOB_UPGRADE_COST or 50
    if nextUpg <= maxFob and RD.Templates.fobUpgrades[nextUpg] and ((z.supply or 0) - upgCost) >= reserve then
      return { kind = "FOB_UPG", level = nextUpg, cost = upgCost }
    end
  end

  if z.kind == "CITY" and (RD.CityUpgradeCooldown[z.owner] or 0) == 0 then
    local cupgCost = RD.CONFIG.WS4_CITY_UPGRADE_COST or 160
    if ((z.supply or 0) - cupgCost) >= reserve then
      local builtCount = 0
      for _ in pairs(z.cityUpgrades or {}) do builtCount = builtCount + 1 end
      if builtCount < (RD.CONFIG.CITY_MAX_UPGRADES or 2) then
        for _, slot in ipairs(RD.GetCityAllowedSlots(z.name)) do
          if not (z.cityUpgrades and z.cityUpgrades[slot]) and RD.Templates.cityUpgrades[slot] then
            return { kind = "CITY_UPG", level = slot, cost = cupgCost }
          end
        end
      end
    end
  end

  return nil
end

local function executeBuildCompletion(z, b)
  local mode = getEffectiveZoneMode(z)
  local ok = false
  if b.kind == "SAM" then
    ok = RD.DeployZoneSAM(z, b.level)
  elseif b.kind == "FOB_UPG" then
    ok = RD.DeployFOBUpgrade(z, b.level)
    if ok then RD.RecomputeSideBonuses() end
  elseif b.kind == "CITY_UPG" then
    ok = RD.DeployCityUpgrade(z, b.level)
    if ok then RD.RecomputeSideBonuses() end
  end

  if ok then
    logEconomy("zone=%s mode=%s event=BUILD_QUEUE action=COMPLETE item=%s",
      z.name, mode, buildItemLabel(b))
  else
    local refund = math.floor((b.cost or 0) * 0.5)
    z.supply = math.min(RD.CONFIG.MAX_SUPPLY, (z.supply or 0) + refund)
    logEconomy("zone=%s mode=%s event=BUILD_QUEUE action=CANCEL item=%s refund=%d reason=deploy_failed",
      z.name, mode, buildItemLabel(b), refund)
  end
end

function RD.EconomyTick()
  RD.ApplyPendingV2Restore()
  RD.EconomyTime = RD.EconomyTime + RD.CONFIG.HEARTBEAT_SEC
  RD.HeartbeatTicks = RD.HeartbeatTicks + 1
  RD.RecomputeSideBonuses()

  -- 0. Advance active physical supply missions first so arrivals count this tick
  local activeSupplyPerSide = advanceSupplyMissions()

  -- 1. Income (with mild jitter + loss compensation), upkeep/repair/airframe sinks, SAM liveness & state progression
  local attacksStarted = { [coalition.side.BLUE] = 0, [coalition.side.RED] = 0 }
  local sideTotals = {
    [coalition.side.BLUE] = { supply = 0, income = 0, upkeep = 0, lowCount = 0 },
    [coalition.side.RED]  = { supply = 0, income = 0, upkeep = 0, lowCount = 0 },
  }

  for _, z in ipairs(RD.ZoneList) do
    local mode = getEffectiveZoneMode(z)

    -- Check if deployed SAM was destroyed (SEAD)
    if (z.samLevel or 0) > 0 and z.samGroup and not z.samGroup:IsAlive() then
      logInfo("SAM (%s) destroyed at %s; level reset to 0.", SAM_LABELS[z.samLevel] or "?", z.name)
      z.samLevel = 0
      z.samGroup = nil
    end

    if z.owner == coalition.side.BLUE or z.owner == coalition.side.RED then
      -- 1a. Income with mild random variation and loss compensation
      local inc = RD.CONFIG.BASE_INCOME_PER_TICK
      if z.kind == "CITY" then
        inc = inc * RD.CONFIG.CITY_INCOME_MULTIPLIER
        if z.cityUpgrades and z.cityUpgrades[1] then
          inc = inc + 3
        end
      elseif z.kind == "FOB" and z.upgradeStatics and z.upgradeStatics[1] then
        inc = inc + 2
      end
      local incMult = (RD.SideBonuses[z.owner] and RD.SideBonuses[z.owner].incomeMult) or 1.0
      if RD.CONFIG.LOSS_COMP_ENABLED and incMult > 1.0 and z.lowSupply then
        incMult = incMult + (RD.CONFIG.LOSS_COMP_LOW_SUPPLY_BONUS or 0.15)
      end
      local jitterPct = RD.CONFIG.INCOME_JITTER_PCT or 0.12
      local jitter = 1.0 + ((math.random() * 2.0 - 1.0) * jitterPct)
      inc = inc * incMult * jitter

      -- Local supply caps at MAX_SUPPLY (no instant global ExportPool teleport)
      z.supply = math.min(RD.CONFIG.MAX_SUPPLY, (z.supply or 0) + inc)

      -- 1b. Recurring upkeep sink
      local upkeep = computeZoneUpkeep(z)
      if upkeep > 0 then
        local paid = math.min(z.supply, upkeep)
        z.supply = math.max(0, z.supply - paid)
        sideTotals[z.owner].upkeep = sideTotals[z.owner].upkeep + paid
      end

      -- 1c. Airframe replacement sink for AIRBASE squadrons
      local airCost = processAirframeReplacement(z)
      if airCost > 0 then
        sideTotals[z.owner].upkeep = sideTotals[z.owner].upkeep + airCost
      end

      -- 1d. Update low-supply state (with hysteresis)
      if updateZoneLowSupply(z) then
        sideTotals[z.owner].lowCount = sideTotals[z.owner].lowCount + 1
      end

      sideTotals[z.owner].income = sideTotals[z.owner].income + inc
      sideTotals[z.owner].supply = sideTotals[z.owner].supply + z.supply
    end

    -- 1e. Zone state machine progression
    if z.state == "COOLDOWN" then
      z.cooldownRemaining = math.max(0, z.cooldownRemaining - 1)
      if z.cooldownRemaining == 0 then
        z.state = "IDLE"
        RD.SaveState("cooldown_done_" .. z.name)
      end
    elseif z.state == "RESUPPLY" then
      -- Legacy v1 RESUPPLY state drain if any remained
      z.resupplyTicks = math.max(0, (z.resupplyTicks or 0) - 1)
      if z.resupplyTicks == 0 then
        z.supply = math.min(RD.CONFIG.MAX_SUPPLY, z.supply + (z.resupplyAmount or 0))
        z.resupplyAmount = 0
        z.state = "IDLE"
      end
    elseif z.state == "REPAIRING" then
      local repCost = RD.CONFIG.REPAIR_SUPPLY_PER_TICK or 5.0
      local canFullRepair = (z.supply or 0) >= repCost
      local paid = math.min(z.supply or 0, repCost)
      z.supply = math.max(0, (z.supply or 0) - paid)
      if paid > 0 then
        logEconomy("zone=%s mode=%s event=SINK kind=REPAIR cost=%.1f supply=%.1f reason=zone_repair",
          z.name, mode, paid, z.supply)
      end
      if canFullRepair or (RD.HeartbeatTicks % 2 == 0) then
        z.repairProgress = z.repairProgress + 1
        local repairNeeded = math.max(1, RD.CONFIG.REPAIR_TICKS - ((z.upgradeStatics and z.upgradeStatics[2]) and 1 or 0))
        if z.repairProgress >= repairNeeded then
          z.repairProgress = 0
          z.state = "IDLE"
          RD.SaveState("repair_done_" .. z.name)
        end
      end
    elseif z.state == "ASSAULT" and z.lightMission then
      z.lightTicks = (z.lightTicks or 0) + 1
      local tgt = RD.Zones[z.targetName]
      local alive = z.lightIftGroup and z.lightIftGroup:IsAlive()
      local doneOrCancelled = (z.lightMission.IsDone and z.lightMission:IsDone()) or (z.lightMission.IsCancelled and z.lightMission:IsCancelled())
      local timedOut = z.lightTicks >= (RD.CONFIG.LIGHT_ASSAULT_TIMEOUT_TICKS or 12)
      if not tgt or not alive or doneOrCancelled or timedOut then
        logWarn("Light Assault watchdog reset for %s -> %s (alive=%s, timeout=%s)", z.name, tostring(z.targetName), tostring(alive), tostring(timedOut))
        z.lightAborted = true
        z.targetName = nil
        pcall(function() if z.lightMission.Cancel then z.lightMission:Cancel() end end)
        pcall(function() if z.lightIftGroup and z.lightIftGroup:IsAlive() then z.lightIftGroup:Destroy() end end)
        if tgt then
          tgt.attackerName = nil
          tgt.state = "IDLE"
        end
        z.lightMission = nil
        z.lightIftGroup = nil
        if z.lightArmyGroup then
          pcall(function() z.lightArmyGroup:Stop() end)
          z.lightArmyGroup = nil
        end
        z.lightTicks = 0
        z.state = "COOLDOWN"
        z.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
      end
    elseif z.state == "BUILD" then
      local target = RD.Zones[z.targetName]
      if not target then
        z.state = "IDLE"
      elseif z.convoysProduced < RD.CONFIG.CONVOYS_PER_ATTACK then
        z.buildProgress = z.buildProgress + 1
        if z.buildProgress >= RD.CONFIG.CONVOY_BUILD_TICKS then
          z.buildProgress = 0
          z.convoysProduced = z.convoysProduced + 1
          RD.DispatchNextConvoy(z, target)
          if z.convoysProduced >= RD.CONFIG.CONVOYS_PER_ATTACK then
            z.state = "STAGING"
          end
        end
      end
    end
  end

  -- 2. Attack Priority (frontline FOBs attack using local supply only; lowSupply throttles attacks)
  local frontlineAttackers = {}
  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    local candidates = {}
    for _, z in ipairs(RD.ZoneList) do
      if z.owner == sideId and RD.CONFIG.CONVOY_ATTACK_KINDS[z.kind] and z.state == "IDLE" then
        for _, nName in ipairs(z.neighbors) do
          local nb = RD.Zones[nName]
          if nb and nb.owner ~= sideId and nb.state == "IDLE" then
            local canLight = RD.CONFIG.ENABLE_LIGHT_ASSAULTS and (nb.kind == "CITY") and (RD.Templates.ift[sideId] ~= nil)
            local canConvoy = RD.CONFIG.CONVOY_TARGET_KINDS[nb.kind] == true
            if canLight or canConvoy then
              frontlineAttackers[z.name] = true
              local isLight = canLight or (nb.owner == coalition.side.NEUTRAL)
              local disc = (RD.SideBonuses[sideId] and RD.SideBonuses[sideId].attackDiscount) or 0
              local baseAttackCost = math.max(50, RD.CONFIG.ATTACK_SUPPLY_COST - disc)
              local cost = isLight and RD.CONFIG.IFT_SUPPLY_COST or baseAttackCost
              table.insert(candidates, {
                attacker = z,
                target   = nb,
                cost     = cost,
                dist     = z.coord:Get2DDistance(nb.coord),
              })
            end
          end
        end
      end
    end

    table.sort(candidates, function(a, b) return a.dist < b.dist end)

    local maxAtt = RD.CONFIG.MAX_ATTACKS_PER_SIDE + ((RD.SideBonuses[sideId] and RD.SideBonuses[sideId].extraAttacks) or 0)
    for _, c in ipairs(candidates) do
      if (attacksStarted[sideId] or 0) >= maxAtt then break end
      if c.attacker.state == "IDLE" and c.target.state == "IDLE" and not c.attacker.lowSupply then
        if (c.attacker.supply or 0) >= c.cost then
          RD.StartAttack(c.attacker, c.target)
          attacksStarted[sideId] = (attacksStarted[sideId] or 0) + 1
        end
      end
    end
  end

  -- 3. Mode-aware Defense Selling, Single-Item Build Queue & Tech Progression
  RD.CityUpgradeCooldown = RD.CityUpgradeCooldown or { [coalition.side.BLUE] = 0, [coalition.side.RED] = 0 }
  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    if (RD.CityUpgradeCooldown[sideId] or 0) > 0 then
      RD.CityUpgradeCooldown[sideId] = RD.CityUpgradeCooldown[sideId] - 1
    end
  end

  local sideSamCounts = {
    [coalition.side.BLUE] = countSideSAMs(coalition.side.BLUE),
    [coalition.side.RED]  = countSideSAMs(coalition.side.RED),
  }

  for _, z in ipairs(RD.ZoneList) do
    if z.owner == coalition.side.BLUE or z.owner == coalition.side.RED then
      local mode = getEffectiveZoneMode(z)

      -- 3a. Export mode sells excess SAM defenses (rear zones push supply forward instead of hoarding SAMs)
      if mode == "Export" and (z.samLevel or 0) > ((RD.CONFIG.SAM_MODE_MAX_LEVEL and RD.CONFIG.SAM_MODE_MAX_LEVEL.Export) or 0) then
        local oldLvl = z.samLevel
        if z.samGroup then
          pcall(function() if z.samGroup:IsAlive() then z.samGroup:Destroy() end end)
          z.samGroup = nil
        end
        z.samLevel = 0
        sideSamCounts[z.owner][oldLvl] = math.max(0, (sideSamCounts[z.owner][oldLvl] or 1) - 1)
        local refund = math.floor((RD.CONFIG.SAM_COSTS[oldLvl] or 25) * (RD.CONFIG.SELL_DEFENSE_REFUND_RATIO or 0.50))
        z.supply = math.min(RD.CONFIG.MAX_SUPPLY, (z.supply or 0) + refund)
        logEconomy("zone=%s mode=%s event=BUILD_QUEUE action=SELL item=%s refund=%d",
          z.name, mode, SAM_LABELS[oldLvl] or ("SAM_L" .. oldLvl), refund)
      end

      -- 3b. Advance active build queue item (one build at a time per zone)
      if z.activeBuild then
        if z.activeBuild.owner and z.activeBuild.owner ~= z.owner then
          logEconomy("zone=%s mode=%s event=BUILD_QUEUE action=CANCEL item=%s refund=0 reason=owner_changed",
            z.name, mode, buildItemLabel(z.activeBuild))
          z.activeBuild = nil
        elseif not z.lowSupply then
          z.activeBuild.ticksRemaining = (z.activeBuild.ticksRemaining or 1) - 1
          if z.activeBuild.ticksRemaining <= 0 then
            local finished = z.activeBuild
            z.activeBuild = nil
            executeBuildCompletion(z, finished)
          end
        end
      elseif z.state == "IDLE" and not z.lowSupply then
        -- 3c. Pop queued item or select next tech-tree build respecting z.mode and side SAM caps
        local disc = (RD.SideBonuses[z.owner] and RD.SideBonuses[z.owner].attackDiscount) or 0
        local reserve = frontlineAttackers[z.name] and math.max(50, RD.CONFIG.ATTACK_SUPPLY_COST - disc) or 0
        local nextItem = nil

        if z.buildQueue and #z.buildQueue > 0 then
          local q = z.buildQueue[1]
          if ((z.supply or 0) - (q.cost or 0)) >= reserve then
            nextItem = table.remove(z.buildQueue, 1)
          end
        else
          nextItem = selectNextBuildItem(z, mode, reserve, sideSamCounts[z.owner])
        end

        if nextItem then
          local ticksTotal = computeBuildTicks(nextItem.cost)
          z.supply = math.max(0, (z.supply or 0) - nextItem.cost)
          z.activeBuild = {
            kind           = nextItem.kind,
            level          = nextItem.level,
            cost           = nextItem.cost,
            owner          = z.owner,
            ticksTotal     = ticksTotal,
            ticksRemaining = ticksTotal,
          }
          if nextItem.kind == "SAM" then
            sideSamCounts[z.owner][nextItem.level] = (sideSamCounts[z.owner][nextItem.level] or 0) + 1
          elseif nextItem.kind == "CITY_UPG" then
            RD.CityUpgradeCooldown[z.owner] = RD.CONFIG.CITY_UPGRADE_COOLDOWN_TICKS or 3
          end
          logEconomy("zone=%s mode=%s event=BUILD_QUEUE action=START item=%s cost=%d ticks=%d",
            z.name, mode, buildItemLabel(nextItem), nextItem.cost, ticksTotal)
        end
      end
    end
  end

  -- 4. Physical Supply Missions (Export & Supply zones push surplus forward hop-by-hop)
  local maxActiveSupply = RD.CONFIG.SUPPLY_MAX_ACTIVE_PER_SIDE or 6
  local batch = RD.CONFIG.SUPPLY_MISSION_BATCH or 35
  for _, z in ipairs(RD.ZoneList) do
    if (z.owner == coalition.side.BLUE or z.owner == coalition.side.RED) and z.state == "IDLE" then
      local mode = getEffectiveZoneMode(z)
      if (mode == "Export" or mode == "Supply") and (activeSupplyPerSide[z.owner] or 0) < maxActiveSupply then
        local reserve = (mode == "Export")
          and (RD.CONFIG.SUPPLY_EXPORT_RESERVE or 20)
          or  (RD.CONFIG.SUPPLY_MISSION_MIN_RESERVE or 40)
        if (z.supply or 0) >= (reserve + batch) then
          local bestTarget = nil
          local bestScore = -math.huge
          for _, nName in ipairs(z.neighbors) do
            local nb = RD.Zones[nName]
            if nb and nb.owner == z.owner and (nb.supply or 0) <= (RD.CONFIG.MAX_SUPPLY - 15) then
              -- Push strictly closer to the front (lower hop), or into a starving neighbor
              if (nb.hop or 99) < (z.hop or 99) or nb.lowSupply then
                local score = (nb.lowSupply and 1000 or 0)
                            + ((z.hop - (nb.hop or 0)) * 100)
                            + (RD.CONFIG.MAX_SUPPLY - (nb.supply or 0))
                if score > bestScore then
                  bestScore = score
                  bestTarget = nb
                end
              end
            end
          end

          if bestTarget then
            dispatchPhysicalSupply(z, bestTarget, batch)
            activeSupplyPerSide[z.owner] = (activeSupplyPerSide[z.owner] or 0) + 1
          end
        end
      end
    end
  end

  -- 5. Structured heartbeat telemetry, Missions notify, map labels & piggybacked periodic save
  logEconomy("event=TICK tick=%d blueSupply=%.0f redSupply=%.0f blueUpkeep=%.1f redUpkeep=%.1f blueLow=%d redLow=%d supplyMissions=%d",
    RD.HeartbeatTicks,
    sideTotals[coalition.side.BLUE].supply,
    sideTotals[coalition.side.RED].supply,
    sideTotals[coalition.side.BLUE].upkeep,
    sideTotals[coalition.side.RED].upkeep,
    sideTotals[coalition.side.BLUE].lowCount,
    sideTotals[coalition.side.RED].lowCount,
    #RD.SupplyMissions)

  RD.OnCampaignEvent("ECONOMY_TICK")
  RD.UpdateMapLabels()
  if (RD.HeartbeatTicks % RD.CONFIG.SAVE_EVERY_N_TICKS) == 0 then
    RD.SaveState("heartbeat_" .. RD.HeartbeatTicks)
  end
end

-- ============================================================================
-- 10. F10 DEBUG MENU
-- ============================================================================
function RD.BuildDebugMenu()
  local root = MENU_MISSION:New("Campaign Debug")

  MENU_MISSION_COMMAND:New("Dump Zone State to Log", root, function()
    logInfo("=== CAMPAIGN STATE DUMP (t=%ds, ticks=%d) ===", RD.EconomyTime, RD.HeartbeatTicks)
    for _, z in ipairs(RD.ZoneList) do
      logInfo("  %-22s kind=%-7s owner=%-7s state=%-10s hop=%d mode=%-6s sup=%.1f epoch=%d",
        z.name, z.kind, sideName(z.owner), z.state, z.hop, z.mode, z.supply, z.epoch)
    end
    local fCount = GLSCO.battle and #GLSCO.battle:GetFormations() or 0
    local sCount = GLSCO.battle and GLSCO.battle.scheduler and #GLSCO.battle.scheduler.formations or 0
    logInfo("  TIC formations=%d scheduler.formations=%d", fCount, sCount)
    trigger.action.outText("[CAMPAIGN] Zone dump written to dcs.log (" .. #RD.ZoneList .. " zones)", 8)
  end)

  MENU_MISSION_COMMAND:New("Show Campaign Bonuses & Pool", root, function()
    RD.RecomputeSideBonuses()
    local msg = {}
    for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
      local b = RD.SideBonuses[sideId]
      local cap = RD.CONFIG.EXPORT_POOL_MAX + (b.poolCapBonus or 0)
      table.insert(msg, string.format(
        "[%s] Zones=%d IncMult=%.2f | Pool: %d/%d | CityUpg: Depot=%d Factory=%d Comms=%d Fuel=%d | AtkCost=%d | TICThresh=%.2f | SAMMult=%.0f%% | MaxAtk=%d",
        sideName(sideId),
        b.ownedCount or 0, b.incomeMult or 1.0,
        math.floor(RD.ExportPool[sideId] or 0), cap,
        b.c1, b.c2, b.c3, b.c4,
        math.max(50, RD.CONFIG.ATTACK_SUPPLY_COST - b.attackDiscount),
        math.max(0.15, RD.CONFIG.TIC_STRENGTH_THRESHOLD - b.ticBonus),
        b.samCostMult * 100,
        RD.CONFIG.MAX_ATTACKS_PER_SIDE + b.extraAttacks
      ))
    end
    trigger.action.outText(table.concat(msg, "\n"), 12)
  end)

  MENU_MISSION_COMMAND:New("Force Economy Tick", root, function()
    RD.EconomyTick()
    trigger.action.outText("[CAMPAIGN] Economy tick executed.", 5)
  end)

  MENU_MISSION_COMMAND:New("Save State Now", root, function()
    local ok = RD.SaveState("manual_debug")
    trigger.action.outText("[CAMPAIGN] Manual save: " .. tostring(ok), 5)
  end)

  MENU_MISSION_COMMAND:New("Reset Save File (Fresh Start on Next Load)", root, function()
    local path = RD.GetSavePath()
    if path and os and os.remove then
      pcall(os.remove, path)
      pcall(os.remove, path .. ".tmp")
      logInfo("Save file deleted by user via F10 menu: %s", path)
      trigger.action.outText("[CAMPAIGN] Save file deleted. Restart mission for fresh start.", 10)
    else
      trigger.action.outText("[CAMPAIGN] Persistence disabled or os.remove unavailable.", 8)
    end
  end)

  MENU_MISSION_COMMAND:New("Force Capture First Enemy Zone (Blue)", root, function()
    for _, z in ipairs(RD.ZoneList) do
      if z.owner ~= coalition.side.BLUE then
        z.ops._allowCampaignCapture = true
        z.ops:Captured(coalition.side.BLUE)
        z.ops._allowCampaignCapture = false
        RD.HandOverZone(z, coalition.side.BLUE)
        RD.UpdateFrontlineHops()
        RD.SaveState("debug_force_capture")
        trigger.action.outText("[CAMPAIGN] Forced BLUE capture of " .. z.name, 8)
        return
      end
    end
  end)
end

-- ============================================================================
-- 11. BOOTSTRAP
-- ============================================================================
function RD.Start()
  logInfo("Initializing RealismoDinamico Campaign Layer...")
  if not RD.PersistenceEnabled then
    logWarn("io or lfs is nil! Persistence is DISABLED. Desanitize MissionScripting.lua to enable JSON saves.")
  end

  -- 1. Scan templates
  RD.ScanTemplates()

  -- 2. Discover polygon border/conflict zones & play area
  local playZones = findTriggerZones(RD.CONFIG.PLAY_AREA_PREFIX)
  RD.PlayZone = playZones[1]
  RD.BorderZones.blue     = findGroupPolygonZones(RD.CONFIG.BLUE_BORDER_PREFIX)
  RD.BorderZones.red      = findGroupPolygonZones(RD.CONFIG.RED_BORDER_PREFIX)
  RD.BorderZones.conflict = findGroupPolygonZones(RD.CONFIG.CONFLICT_PREFIX)

  if RD.CONFIG.DEBUG then
    if RD.PlayZone then pcall(function() RD.PlayZone:DrawZone(nil, {0.6, 0.6, 0.6}, 0.6, {0.6, 0.6, 0.6}, 0.05) end) end
    for _, z in ipairs(RD.BorderZones.blue)     do pcall(function() z:DrawZone(nil, {0, 0.4, 1}, 0.8, {0, 0.4, 1}, 0.08) end) end
    for _, z in ipairs(RD.BorderZones.red)      do pcall(function() z:DrawZone(nil, {1, 0.2, 0.2}, 0.8, {1, 0.2, 0.2}, 0.08) end) end
    for _, z in ipairs(RD.BorderZones.conflict) do pcall(function() z:DrawZone(nil, {1, 0.8, 0}, 0.8, {1, 0.8, 0}, 0.08) end) end
  end

  -- 3. Initialize Chiefs (NO AddStrategicZone!)
  local blueAgents = SET_GROUP:New():FilterCoalitions("blue"):FilterStart()
  local redAgents  = SET_GROUP:New():FilterCoalitions("red"):FilterStart()
  local BlueChief  = CHIEF:New(coalition.side.BLUE, blueAgents, "BlueChief")
  local RedChief   = CHIEF:New(coalition.side.RED,  redAgents,  "RedChief")

  if RD.CONFIG.DEBUG then
    BlueChief:SetTacticalOverviewOn()
    RedChief:SetTacticalOverviewOn()
  end

  for _, z in ipairs(RD.BorderZones.blue)     do BlueChief:AddBorderZone(z) end
  for _, z in ipairs(RD.BorderZones.red)      do RedChief:AddBorderZone(z) end
  for _, z in ipairs(RD.BorderZones.conflict) do
    BlueChief:AddConflictZone(z)
    RedChief:AddConflictZone(z)
  end

  RD.Chiefs[coalition.side.BLUE] = BlueChief
  RD.Chiefs[coalition.side.RED]  = RedChief
  BlueChief:__Start(2)
  RedChief:__Start(2)

  local blueBaseZ = findTriggerZones("bluebase")[1]
  local redBaseZ  = findTriggerZones("redbase")[1]
  RD.BlueBaseCoord = blueBaseZ and blueBaseZ:GetCoordinate() or nil
  RD.RedBaseCoord  = redBaseZ and redBaseZ:GetCoordinate() or nil
  if RD.BlueBaseCoord and RD.RedBaseCoord then
    logInfo("Midpoint territory split active: Bluebase <-> Redbase = %.1f km",
      RD.BlueBaseCoord:Get2DDistance(RD.RedBaseCoord) / 1000)
  end

  -- 4. Register Airbases, FOBs, FARPs
  for _, abName in ipairs(RD.CONFIG.AIRBASES) do
    local ab = AIRBASE:FindByName(abName)
    if ab then
      ab:SetAutoCaptureOFF()
      local zAb = ZONE_AIRBASE:New(abName, RD.CONFIG.AIRBASE_RADIUS_M)
      RD.RegisterZone(abName, "AIRBASE", zAb, initialOwnerForCoord(zAb:GetCoordinate()), ab)
    else
      logWarn("Configured airbase not found: %s", abName)
    end
  end

  for _, fz in ipairs(findTriggerZones(RD.CONFIG.FOB_PREFIX)) do
    RD.RegisterZone(fz:GetName(), "FOB", fz, initialOwnerForCoord(fz:GetCoordinate()))
  end
  for _, fz in ipairs(findTriggerZones(RD.CONFIG.FARP_PREFIX)) do
    RD.RegisterZone(fz:GetName(), "FARP", fz, initialOwnerForCoord(fz:GetCoordinate()))
  end

  -- Also discover ME-placed FARP statics (e.g. "Static FARP-1") without trigger zones
  local statics = _DATABASE and _DATABASE.Templates and _DATABASE.Templates.Statics or {}
  for sname, sdata in pairs(statics) do
    if string.lower(sname):find("farp", 1, true) and not RD.Zones[sname] then
      local tpl = sdata.UnitTemplate or sdata.GroupTemplate or sdata.Template
      local x = tpl and (tpl.x or (tpl.units and tpl.units[1] and tpl.units[1].x))
      local y = tpl and (tpl.y or (tpl.units and tpl.units[1] and tpl.units[1].y))
      if x and y then
        local coord = COORDINATE:New(x, 0, y)
        local zFarp = ZONE_RADIUS:New(sname, coord:GetVec2(), RD.CONFIG.FARP_RADIUS_M)
        local entry = RD.RegisterZone(sname, "FARP", zFarp, initialOwnerForCoord(coord))
        entry.farpStaticTemplate = sname
        logInfo("Discovered ME FARP static: %s (initial=%s)", sname, sideName(entry.owner))
      else
        logWarn("FARP static %s found in _DATABASE but missing x/y coordinates", sname)
      end
    end
  end

  -- 5. Town discovery + 30 km filter
  local towns = RD.DiscoverTowns(RD.PlayZone, RD.ZoneList)
  for _, t in ipairs(towns) do
    local cityName = "CITY-" .. t.name
    local zCity = ZONE_RADIUS:New(cityName, t.coord:GetVec2(), RD.CONFIG.CITY_RADIUS_M)
    RD.RegisterZone(cityName, "CITY", zCity, initialOwnerForCoord(t.coord))
  end

  -- 6. Load saved state if available, then build legions & adjacency
  local saved = RD.LoadState()
  if saved then
    RD.EconomyTime = saved.economyTime or 0
    if saved.exportPool then
      RD.ExportPool[coalition.side.BLUE] = saved.exportPool.blue or 0
      RD.ExportPool[coalition.side.RED]  = saved.exportPool.red  or 0
    end
  end

  for _, z in ipairs(RD.ZoneList) do
    local sz = saved and saved.zones and saved.zones[z.name]
    if sz then
      z.owner             = sz.owner or z.owner
      z.supply            = sz.supply or z.supply
      z.state             = sz.state or "IDLE"
      z.epoch             = sz.epoch or 0
      z.repairProgress    = sz.repairProgress or 0
      z.cooldownRemaining = sz.cooldownRemaining or 0
      if z.ops and z.owner ~= z.ops:GetOwner() then
        z.ops._allowCampaignCapture = true
        z.ops:Captured(z.owner)
        z.ops._allowCampaignCapture = false
      end
    end
    if z.owner == coalition.side.BLUE or z.owner == coalition.side.RED then
      RD.HandOverZone(z, z.owner, sz and sz.stock or nil)
      if sz and sz.samLevel and sz.samLevel > 0 then
        RD.DeployZoneSAM(z, sz.samLevel)
      end
      if sz and sz.upgradeLevel and sz.upgradeLevel > 0 and z.kind == "FOB" then
        for lvl = 1, sz.upgradeLevel do
          RD.DeployFOBUpgrade(z, lvl)
        end
      end
      if sz and sz.cityUpgrades and z.kind == "CITY" then
        for _, slot in ipairs(sz.cityUpgrades) do
          RD.DeployCityUpgrade(z, slot)
        end
      end
    end
  end

  RD.RecomputeSideBonuses()

  RD.BuildAdjacency()
  RD.UpdateFrontlineHops()
  RD.UpdateMapLabels()

  if saved and saved.missions and RD.Missions and RD.Missions.Restore then
    RD.Missions.Restore(saved.missions)
  end

  -- 7. Start single global economy heartbeat
  RD.EconomyTimer = TIMER:New(RD.EconomyTick)
  RD.EconomyTimer:Start(RD.CONFIG.HEARTBEAT_SEC, RD.CONFIG.HEARTBEAT_SEC)

  -- 8. Save on MissionEnd & handle sabotage/strike EVENTS.Dead
  RD.EventHandler = EVENTHANDLER:New()
  RD.EventHandler:HandleEvent(EVENTS.MissionEnd)
  RD.EventHandler:HandleEvent(EVENTS.Dead)
  function RD.EventHandler:OnEventMissionEnd()
    RD.SaveState("mission_end")
  end

  function RD.EventHandler:OnEventDead(EventData)
    local iniName = EventData and EventData.IniDCSUnitName
    if not iniName then return end

    for _, z in ipairs(RD.ZoneList) do
      if z.samGroup and not z.samGroup:IsAlive() and (z.samLevel or 0) > 0 then
        logInfo("Sabotage/SEAD: SAM (%s) destroyed at %s (-%d supply)", SAM_LABELS[z.samLevel] or "?", z.name, RD.CONFIG.SABOTAGE_SAM_PENALTY or 15)
        z.samLevel = 0
        z.samGroup = nil
        z.supply = math.max(0, z.supply - (RD.CONFIG.SABOTAGE_SAM_PENALTY or 15))
        RD.OnCampaignEvent("SAM_DESTROYED", z, { deadName = iniName })
      end

      if z.kind == "FOB" and z.upgradeStatics then
        for lvl, st in pairs(z.upgradeStatics) do
          if st and (st:GetName() == iniName or not (st.IsAlive and st:IsAlive())) then
            z.upgradeStatics[lvl] = nil
            local pen = RD.CONFIG.SABOTAGE_FOB_UPG_PENALTY or 20
            z.supply = math.max(0, z.supply - pen)
            logInfo("Sabotage/Strike: FOBUPGRADE%d destroyed at %s (-%d supply)", lvl, z.name, pen)
            RD.RecomputeSideBonuses()
            RD.OnCampaignEvent("UPGRADE_DESTROYED", z, { kind = "FOB", slot = lvl, deadName = iniName })
          end
        end
      end

      if z.kind == "CITY" and z.cityUpgrades then
        for slot, st in pairs(z.cityUpgrades) do
          if st and (st:GetName() == iniName or not (st.IsAlive and st:IsAlive())) then
            z.cityUpgrades[slot] = nil
            local pen = RD.CONFIG.SABOTAGE_CITY_UPG_PENALTY or 25
            z.supply = math.max(0, z.supply - pen)
            if z.owner == coalition.side.BLUE or z.owner == coalition.side.RED then
              RD.ExportPool[z.owner] = math.max(0, (RD.ExportPool[z.owner] or 0) - pen)
            end
            logInfo("Sabotage/Strike: CITYUPGRADE%d (%s) destroyed at %s (-%d supply & pool)",
              slot, CITY_UPGRADE_NAMES[slot] or "?", z.name, pen)
            RD.RecomputeSideBonuses()
            RD.OnCampaignEvent("UPGRADE_DESTROYED", z, { kind = "CITY", slot = slot, deadName = iniName })
          end
        end
      end
    end

    RD.OnCampaignEvent("OBJECT_DEAD", nil, { deadName = iniName, eventData = EventData })
  end

  -- 9. F10 Debug Menu & Missions Layer
  RD.BuildDebugMenu()
  RD.OnCampaignEvent("CAMPAIGN_STARTED")
  logInfo("RealismoDinamico Campaign started (%d zones).", #RD.ZoneList)
end

-- Auto-start cleanly after MOOSE & TIC initialize
TIMER:New(RD.Start):Start(3)
