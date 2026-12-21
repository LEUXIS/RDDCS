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
  DEBUG                  = true,  -- enables F10 debug menu & diagnostics
  DRAW_BASE_CIRCLES      = false, -- keep OPSZONE base circles visible on F10 map (toggleable via F10 debug menu)
  DRAW_CITY_CIRCLES      = false, -- draw circles around boundCities on F10 map
  DRAW_NODE_CONNECTIONS  = false, -- draw Retribution-style neighbor connection lines
  DRAW_NAVMESH           = false, -- draw dynamic SAM-coverage navmesh & threat rings on F10 map
  NAVMESH_STEP_M         = 30000, -- 30 km navmesh grid spacing
  NAVMESH_SAM_RADII_M    = {
    [coalition.side.BLUE] = { [1] = 15000, [2] = 45000, [3] = 75000 }, -- NASAMS / MIM-23 Hawk / MIM-104 Patriot
    [coalition.side.RED]  = { [1] = 21000, [2] = 49000, [3] = 72000 }, -- SA-6 Kub / SA-11 Buk / S-300PS
  },
  DRAW_MAP_LABELS        = false, -- enable F10 textToAll boxes
  DRAW_BORDER_ZONES      = false, -- enable polygon border/conflict/playarea drawings
  DRAW_TACTICAL_OVERVIEW = false, -- enable CHIEF tactical overview drawings
  DRAW_TIC_FORMATIONS    = false, -- enable GLSCO TIC formation drawings
  DRAW_RAAS_GRID         = false, -- enable RAAS 6x5 tactical grid & chain drawings on F10 map
  MARK_OPSZONES          = false, -- enable OPSZONE F10 marker pins
  PLAYER_F10_OVERLAY_ENABLED = true, -- coalition-scoped Fog-of-War player overlay (status rings, logistics flow, FoW RAAS)
  DRAW_FRONTLINE_LINES   = true, -- dynamic RED/BLUE dashed frontline on F10 map for all players
  PLAYER_F10_OVERLAY_REFRESH_SEC = 5, -- min seconds between full player F10 overlay rebuilds
  FRONTLINE_MAX_GAP_M    = 85000,  -- max segment gap (85 km) when chaining frontline zones via MSF
  FRONTLINE_ENEMY_DIST_M = 65000,  -- include zones within 65 km of closest enemy even if hop > 0
  FRONTLINE_OFFSET_FRAC  = 0.36,   -- shift each side 36% toward closest enemy (keeps ~28% corridor)
  FRONTLINE_MAX_OFFSET_M = 18000,  -- cap inward shift in meters
  DYNAMIC_FARP_HELO_STOCK = {
    ["UH-60L"]     = 4,
    ["UH-60L_DAP"] = 4,
  },
  -- Mission & Paths
  MISSION_NAME           = "RealismoDinamico1_0",
  DCS_INSTALL_FOLDER     = (lfs and lfs.currentdir and lfs.currentdir():gsub("[\\/]+$", ""))
                           or "C:\\Program Files\\Eagle Dynamics\\DCS World",
  SAVE_SUBDIR            = "Missions\\Saves\\",
  SAVE_FILE_PREFIX       = "RealismoDinamico_",
  SAVE_VERSION           = 4, -- v4: split persisted supplyMissionsState (etaTicks) from TacMap supplyMissions telemetry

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
    "Maykop-Khanskaya",
    "Mozdok",
    "Gudauta",
    "Sochi-Adler",
    "Senaki-Kolkhi",
    "Kutaisi",
    "Vaziani",
  },

  -- Per-airbase squadron allocations (role + count + grouping).
  -- Templates are resolved automatically per owning coalition (BLUE/RED) so captured bases swap cleanly.
  AIRBASE_SQUADRONS = {
    -- RED North / Rear & Frontline Hubs
    ["Anapa-Vityazevo"]  = {
      { role = "CAP",    count = 6, grouping = 2 },
      { role = "STRIKE", count = 6, grouping = 2 },
      { role = "SEAD",   count = 4, grouping = 2 },
      { role = "HELO",   count = 4, grouping = 1 },
    },
    ["Novorossiysk"]     = {
      { role = "CAP",    count = 4, grouping = 2 },
      { role = "CAS",    count = 4, grouping = 2 },
      { role = "HELO",   count = 4, grouping = 1 },
    },
    ["Krymsk"]           = {
      { role = "CAP",    count = 6, grouping = 2 },
      { role = "SEAD",   count = 6, grouping = 2 },
      { role = "STRIKE", count = 4, grouping = 2 },
      { role = "CAS",    count = 4, grouping = 2 },
    },
    ["Krasnodar-Center"] = {
      { role = "CAP",           count = 6, grouping = 2 },
      { role = "STRIKE",        count = 6, grouping = 2 },
      { role = "SEAD",          count = 4, grouping = 2 },
      { role = "HELO",          count = 4, grouping = 1 },
      { role = "AWACS",         count = 2, grouping = 1 },
      { role = "TANKER_BASKET", count = 2, grouping = 1 },
      { role = "TANKER_BOOM",   count = 2, grouping = 1 },
    },
    ["Maykop-Khanskaya"] = {
      { role = "CAP",    count = 6, grouping = 2 },
      { role = "CAS",    count = 6, grouping = 2 },
      { role = "SEAD",   count = 4, grouping = 2 },
      { role = "STRIKE", count = 4, grouping = 2 },
      { role = "HELO",   count = 6, grouping = 1 },
    },
    ["Mozdok"]           = {
      { role = "CAP",           count = 8, grouping = 2 },
      { role = "SEAD",          count = 6, grouping = 2 },
      { role = "STRIKE",        count = 6, grouping = 2 },
      { role = "CAS",           count = 4, grouping = 2 },
      { role = "HELO",          count = 4, grouping = 1 },
      { role = "AWACS",         count = 2, grouping = 1 },
      { role = "TANKER_BASKET", count = 2, grouping = 1 },
      { role = "TANKER_BOOM",   count = 2, grouping = 1 },
    },
    -- Frontline & BLUE South Hubs
    ["Sochi-Adler"]      = {
      { role = "CAP",    count = 6, grouping = 2 },
      { role = "CAS",    count = 6, grouping = 2 },
      { role = "SEAD",   count = 4, grouping = 2 },
      { role = "HELO",   count = 6, grouping = 1 },
    },
    ["Gudauta"]          = {
      { role = "CAP",    count = 6, grouping = 2 },
      { role = "CAS",    count = 6, grouping = 2 },
      { role = "SEAD",   count = 4, grouping = 2 },
      { role = "HELO",   count = 6, grouping = 1 },
    },
    ["Senaki-Kolkhi"]    = {
      { role = "CAP",    count = 8, grouping = 2 },
      { role = "SEAD",   count = 6, grouping = 2 },
      { role = "STRIKE", count = 6, grouping = 2 },
      { role = "CAS",    count = 4, grouping = 2 },
      { role = "HELO",   count = 6, grouping = 1 },
    },
    ["Kutaisi"]          = {
      { role = "CAP",           count = 6, grouping = 2 },
      { role = "STRIKE",        count = 6, grouping = 2 },
      { role = "SEAD",          count = 4, grouping = 2 },
      { role = "CAS",           count = 4, grouping = 2 },
      { role = "HELO",          count = 4, grouping = 1 },
      { role = "AWACS",         count = 2, grouping = 1 },
      { role = "TANKER_BASKET", count = 2, grouping = 1 },
      { role = "TANKER_BOOM",   count = 2, grouping = 1 },
    },
    ["Vaziani"]          = {
      { role = "CAP",           count = 8, grouping = 2 },
      { role = "STRIKE",        count = 6, grouping = 2 },
      { role = "SEAD",          count = 6, grouping = 2 },
      { role = "HELO",          count = 4, grouping = 1 },
      { role = "AWACS",         count = 2, grouping = 1 },
      { role = "TANKER_BASKET", count = 2, grouping = 1 },
      { role = "TANKER_BOOM",   count = 2, grouping = 1 },
    },
  },

  -- Radii & Geometry
  AIRBASE_RADIUS_M       = 4000,
  FOB_RADIUS_M           = 2000,
  FARP_RADIUS_M          = 1500,
  CITY_RADIUS_M          = 1500,
  WAREHOUSE_OFFSET_M     = 650,   -- offset away from airbase runway center
  ADJACENCY_MAX_M        = 160000, -- max 2D distance (160 km) for frontline neighbor links
  HELO_LINKS             = { { "FOB-113", "FOB-74" } }, -- non-road air-bridge links (3 helos drop 1 IFT each instead of 3 convoys)
  STAGING_DIST_M         = 6000,  -- staging distance from target before midpoint push (6 km outside perimeter)
  TIC_STANDOFF_DIST_M    = 1300,  -- standoff separation between stopped attacker & defender lines around midpoint
  TIC_FLANK_OFFSET_M     = 1200,  -- lateral offset (m) for 3 parallel TIC lanes (1.2 km spacing)
  TIC_USE_RAAS_MECH      = true,  -- use Squad RAAS 6-node IFV+IFT mechanized loop inside TIC
  RAAS_CAP_TIME_SEC      = 15,    -- uncontested node capture duration (s)
  RAAS_EMBARK_MAX_SEC    = 20,    -- max seconds for infantry to re-embark into IFV
  RAAS_CONFLICT_RADIUS_M = 900,   -- distance (m) triggering conflict at a RAAS node
  RAAS_ARRIVE_RADIUS_M   = 280,   -- distance (m) for IFV arrival/dismount at a node
  RAAS_IFV_SPEED_KPH     = 70,    -- unlimited/natural IFV advance speed (km/h) between RAAS nodes
  RAAS_IFV_COMBAT_KPH    = 50,    -- unlimited/natural IFV combat closing speed (km/h) in CONFLICT
  RAAS_IFT_SPEED_KPH     = 25,    -- unlimited/natural IFT infantry pace (km/h; DCS clamps to unit max)
  RAAS_TICKETS_ENABLED   = true,  -- zero-sum finite ticket pool per RAAS battle (BLUE + RED = 2 * initial)
  RAAS_INITIAL_TICKETS   = 200,   -- each side starts with 200 tickets (400 finite pool total)
  RAAS_TICKET_IFV_LOSS   = 10,    -- tickets transferred from loser to killer on IFV destruction
  RAAS_TICKET_IFT_LOSS   = 5,     -- tickets transferred from loser to killer on IFT squad destruction
  RAAS_TICKET_CAP_NEUT   = 5,     -- tickets transferred to capturer on neutral node capture
  RAAS_TICKET_CAP_ENEMY  = 15,    -- tickets transferred from previous owner to capturer on enemy node capture
  RAAS_TICKET_BLEED_RATE = 2,     -- base tickets/min for +1 intermediate node advantage; doubles per extra node (2, 4, 8, 16)
  TIC_ADVANCE_MIN_SEC    = 300,   -- 5 min min interval before advancing TIC formations
  TIC_ADVANCE_MAX_SEC    = 600,   -- 10 min max interval before advancing TIC formations
  TIC_ADVANCE_MIN_M      = 100,   -- min forward step (m) to clear cover/structures
  TIC_ADVANCE_MAX_M      = 200,   -- max forward step (m) to clear cover/structures
  TIC_KILL_CHANCE        = 0.22,  -- Stormtrooper probability of temporary lethal decloak per OpenFire window
  TIC_DECLOAK_SEC        = 10,    -- seconds a spotted TIC unit stays uncloaked before re-cloaking
  HELO_BAI_MAX_DIST_M    = 60000, -- max range for helo BAI / ambush launch from Airbase/FARP/FOB pad
  AMBUSH_TTL_SEC         = 1800,  -- 30 min cleanup TTL for dropped IFT ambush squads
  AMBUSH_ROAD_OFFSET_M   = 35,    -- infantry ambush drop distance from road (within RPG/rifle range)
  SUPPLY_UNLOAD_HOLD_SEC = 120,   -- keep arrived frontline supply trucks parked 2 min before despawning

  -- Town Discovery (ACE routine + 30 km deterministic filter)
  TOWN_MIN_ROAD_DIST_M   = 500,
  TOWN_SCAN_RADIUS_M     = 1000,
  MIN_TOWN_SEPARATION_M  = 30000,
  MIN_TOWNS              = 8,

  -- Economy & Timing (1 global heartbeat + one-shot retreat cleanup only)
  HEARTBEAT_SEC          = 300,   -- 5-minute economy heartbeat (12 ticks = 1 hour)
  SAVE_EVERY_N_TICKS     = 3,     -- every 15 min piggybacked on heartbeat (captures/MissionEnd still save immediately)
  SAVE_LIVE_UNITS_SNAPSHOT = true, -- include live coalition units in JSON for TacMap (set false on headless server without TacMap)
  DELIVERED_CONVOY_TTL_SEC  = 3600, -- prune stale _DeliveredConvoyGroups timestamps older than this
  VERBOSE_LOGS           = false, -- keep dcs.log lean in production (set true for verbose town/RAAS debug traces)
  STARTUP_HYDRATE_BATCH_SIZE = 6, -- zones restored per batch during staggered startup hydration
  STARTUP_HYDRATE_STEP_SEC   = 0.25, -- seconds between startup hydration batches (prevents server load freeze)
  RAAS_REDRAW_MIN_SEC        = 16,   -- minimum seconds between non-capture RAAS F10 redraws
  -- Graceful 3-Hour Session Drain & Restart (triggers ME Flag 9999 -> LOAD MISSION after last active RAAS finishes)
  SESSION_RESTART_ENABLED       = true,
  SESSION_RESTART_SEC           = 10800, -- 3 hours (10800 s) before entering drain mode
  SESSION_RESTART_FLAG          = "9999", -- ME trigger: FLAG IS TRUE (9999) -> LOAD MISSION
  SESSION_RESTART_MAX_DRAIN_SEC = 1800,  -- 30 min safety cap if a battle stalls indefinitely (0 = wait forever)
  SESSION_RESTART_REMINDER_SEC  = 300,   -- reminder broadcast interval (5 min) while waiting for battles to finish
  REAR_HOP_THRESHOLD     = 2,     -- hop >= 2 -> rear/export throttling
  OPSZONE_FRONT_SEC      = 120,
  LEGION_FRONT_SEC       = 20,
  LEGION_REAR_SEC        = 90,

  -- Supply, Export Pool & Frontline Combat (20,000/base, 60,000/pool, ~2h full upgrade target)
  INITIAL_SUPPLY         = 5000,
  MAX_SUPPLY             = 20000,
  BASE_INCOME_PER_TICK   = 800,
  CITY_INCOME_MULTIPLIER = 2.5,   -- CITY = 2000/tick
  EXPORT_POOL_MAX        = 60000,
  ATTACK_SUPPLY_COST     = 10000,
  IFT_SUPPLY_COST        = 3000,
  CONVOYS_PER_ATTACK     = 2,     -- 2 helo waves per attack staging
  CONVOY_BUILD_TICKS     = 1,     -- 1 wave per 5-min tick (15 min for 3 waves)
  TIC_STRENGTH_THRESHOLD = 0.35,
  REPAIR_TICKS           = 2,     -- 10 min
  COOLDOWN_TICKS         = 1,     -- 5 min
  WIPE_ON_DEFENDER_WIN   = true,
  MAX_ATTACKS_PER_SIDE   = 3,     -- per heartbeat tick
  ENABLE_LIGHT_ASSAULTS  = false, -- disabled for now; all assaults via HELOTRANSPORT + TIC
  HELO_ONLY_LOGISTICS    = true,  -- use HELOTRANSPORT for all supply transfers and assault staging
  CONVOY_ATTACK_KINDS    = { FOB = true, FARP = true, AIRBASE = true, CITY = true },
  CONVOY_TARGET_KINDS    = { FOB = true, FARP = true, AIRBASE = true, CITY = true },
  LIGHT_ASSAULT_TIMEOUT_TICKS = 12,
  CITY_INDEPENDENT_DIST_M = 15000, -- towns > 15 km from nearest AIRBASE/FARP/FOB become independent CITY OPSZONEs

  -- SAMs & Unified Zone Upgrades / Base Statics (wiped on capture)
  SAM_COSTS              = { [1] = 2500, [2] = 5000, [3] = 10000 }, -- 1=SSAM, 2=MSAM, 3=LSAM
  SAM_MAX_LEVEL          = { CITY = 1, FARP = 2, FOB = 2, AIRBASE = 3 },
  SAM_SEARCH_RINGS_M     = {
    AIRBASE = { 1500, 2000, 2500, 3000 },
    DEFAULT = { 450, 750, 1100, 1500 },
  },
  SAM_FOOTPRINT_M        = 200,
  SAM_MAX_SLOPE_M        = 15,
  SAM_MAX_SCENERY        = 3,
  FOB_UPGRADE_COST       = 4500,
  FOB_MAX_UPGRADE        = 3,
  UPGRADE_MAX            = 3,
  UPGRADE_COSTS          = { [1] = 3000, [2] = 4500, [3] = 6000 }, -- 13,500 total (~2h per zone)
  BASE_STATIC_OFFSETS    = {
    BASEPAD       = { dist = 65,  hdg = 180 },
    BASEWAREHOUSE = { dist = 85,  hdg = 270 },
    BASECOMMS     = { dist = 75,  hdg = 90  },
    BASEBARRACKS  = { dist = 95,  hdg = 0   },
  },
  FOB_UPGRADE_OFFSETS    = {
    [1] = { dist = 120, hdg = 45  },
    [2] = { dist = 120, hdg = 135 },
    [3] = { dist = 120, hdg = 225 },
  },
  -- Legacy City Upgrades (mapped to unified UPGRADE 1..3)
  CITY_MAX_UPGRADES           = 3,
  CITY_UPGRADE_COOLDOWN_TICKS = 0,     -- per-zone buildQueue handles pacing (~2h for all 3 upgrades)
  CITY_UPGRADE_RINGS_M        = { 200, 350, 500 },

  -- Loss Compensation (anti-snowball) & Sabotage Penalties
  LOSS_COMP_ENABLED           = true,
  LOSS_COMP_SCALE             = 0.60,
  LOSS_COMP_MAX_BONUS         = 0.25,
  LOSS_COMP_DESPERATE_RATIO   = 0.30,  -- <30% owned zones grants +1 extra attack
  SABOTAGE_SAM_PENALTY        = 1500,
  SABOTAGE_FOB_UPG_PENALTY    = 2000,
  SABOTAGE_CITY_UPG_PENALTY   = 2500,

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
  AIRBASE_STUCK_DESPAWN_SEC       = 240,   -- seconds stuck on ground before despawning AI aircraft
  AIRBASE_SUSPEND_SEC             = 900,   -- seconds to shift air ops to other airbases when blocked/damaged
  AIRBASE_CAPTURE_SUSPEND_SEC     = 600,   -- seconds to hold air ops at a newly captured airbase
  AIRBASE_BLOCKED_THRESHOLD       = 2,     -- emit AIRBASE_ALERT when blockedCount > N (i.e. 3+ blocked)
  AIRBASE_CONGESTION_CHECK_SEC    = 60,    -- min interval between congestion scans
  AIRBASE_ALERT_COOLDOWN_SEC      = 180,   -- min interval between repeated alerts for the same airbase
  AIRBASE_PARKED_STATICS_ENABLED  = false, -- populate airbase aprons with synced visual aircraft statics
  AIRBASE_PARKED_MAX_PER_BASE     = 8,     -- visual cap per airbase to protect FPS and apron space
  AIRBASE_PARKED_RESERVE_SPOTS    = 4,     -- always keep N closest-to-runway spots free for AI hot launches
  AIRBASE_PARKED_CLIENT_BUFFER_M  = 45,    -- strict exclusion radius (m) around every Client/Player slot

  -- Support Air (Per-side AWACS + Shared Basket & Boom Tankers)
  SUPPORT_ORBITS_ENABLED  = true,
  AWACS_ALT_FT            = 25000,
  AWACS_SPEED_KT          = 350,
  AWACS_LEG_NM            = 35,
  TANKER_BASKET_ALT_FT    = 16000,
  TANKER_BASKET_SPEED_KT  = 280,
  TANKER_BOOM_ALT_FT      = 20000,
  TANKER_BOOM_SPEED_KT    = 320,
  TANKER_LEG_NM           = 30,
  SUPPORT_RADIO_TACAN = {
    [coalition.side.BLUE] = {
      AWACS         = { freq = 255, mod = 0 },
      TANKER_BASKET = { freq = 251, mod = 0, tacan = 41, mode = "Y", call = "TKB" },
      TANKER_BOOM   = { freq = 252, mod = 0, tacan = 42, mode = "Y", call = "TKM" },
    },
    [coalition.side.RED] = {
      AWACS         = { freq = 256, mod = 0 },
      TANKER_BASKET = { freq = 253, mod = 0, tacan = 43, mode = "Y", call = "TKB" },
      TANKER_BOOM   = { freq = 254, mod = 0, tacan = 44, mode = "Y", call = "TKM" },
    },
  },

  -- Dynamic Carrier Groups (shared "CARRIER GROUP" template spawned for BLUE & RED)
  CARRIERS_ENABLED           = true,
  CARRIER_TEMPLATE           = "CARRIER GROUP",
  CARRIER_OFFSHORE_M         = 45000, -- 45 km offshore into Black Sea
  CARRIER_SIDE_BIAS_M        = 30000, -- BLUE south / RED north-northwest offset
  CARRIER_MIN_SEPARATION_M   = 65000, -- minimum separation between BLUE and RED carriers
  CARRIER_SAM_BUFFER_M       = 15000, -- extra safety margin beyond enemy SAM WEZ
  CARRIER_PATROL_LEG_M       = 28000, -- ~15 NM back-and-forth naval patrol
  CARRIER_SPEED_KTS          = 18,
  CARRIER_RELOCATE_THRESHOLD_M = 20000, -- only re-route when optimal station shifts > 20 km
  CARRIER_RESPAWN_SEC           = 1800, -- cooldown before a sunk carrier template is respawned

  -- WS4: Economy Pacing, Mode Rules, Build Queue, Sinks & Physical Supply
  SAM_MODE_MAX_LEVEL          = { Normal = 3, Supply = 2, Export = 2, Override = 3 }, -- AFDP 3-27: rear Export bases retain IAMD (up to MSAM)
  SAM_SIDE_CAP                = { [1] = 24, [2] = 16, [3] = 8 }, -- per-side cap for SSAM / MSAM / LSAM
  WS4_CITY_UPGRADE_COST       = 4500,
  BUILD_TICKS_PER_COST        = 0.0004,-- proportional build time: 2500->1, 3000->2, 4500->2, 6000->3, 10000->4 ticks
  BUILD_MIN_TICKS             = 1,
  BUILD_MAX_TICKS             = 16,
  SELL_DEFENSE_REFUND_RATIO   = 0.50,  -- refund when Export zone sells excess SAMs
  UPKEEP_SAM_PER_LEVEL        = { [1] = 100, [2] = 200, [3] = 350 },
  UPKEEP_FOB_UPG_PER_LVL      = 80,
  UPKEEP_CITY_UPG_PER_SLOT    = 120,
  UPKEEP_AIRBASE_BASE         = 200,
  REPAIR_SUPPLY_PER_TICK      = 500,   -- supply cost per tick while REPAIRING
  AIRFRAME_REPLACE_COST       = 1500,  -- supply cost to replace 1 lost airframe
  DEFAULT_SORTIE_COST         = 800,   -- default supply cost for RD.ChargeSortieCost
  LOW_SUPPLY_ENTER_THRESHOLD  = 2500,  -- enter lowSupply state below this supply
  LOW_SUPPLY_EXIT_THRESHOLD   = 4500,  -- hysteresis exit threshold
  INCOME_JITTER_PCT           = 0.12,  -- +/-12% mild per-tick random income variation
  LOSS_COMP_LOW_SUPPLY_BONUS  = 0.15,  -- extra income recovery boost for losing side in lowSupply
  SUPPLY_MISSION_BATCH        = 3500,  -- supply units per helo supply dispatch
  SUPPLY_EXPORT_RESERVE       = 2000,  -- Export zones keep at least this reserve
  SUPPLY_MISSION_MIN_RESERVE  = 4000,  -- Supply zones keep at least this reserve
  SUPPLY_MAX_ACTIVE_PER_SIDE  = 6,     -- cap concurrent physical supply missions per side
  SUPPLY_CONVOY_SPEED_KM_TICK = 25,    -- ~25 km per 5-min tick for timed transit latency
  SUPPLY_MISSION_MAX_TICKS    = 6,     -- watchdog timeout (30 min) for physical convoy missions

  -- Per-side & per-kind Legion / Formation definitions
  DEF = {
    [coalition.side.BLUE] = {
      country      = country.id.USA,
      capTemplate  = "B // CAP",
      heloTemplate = "B // HELOTRANSPORT",
      ifvTemplate  = "B // IFV",
      iftTemplate  = "B // IFT",
      artyTemplate = "B // ARTY",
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
      ifvTemplate  = "R // IFV",
      iftTemplate  = "R // IFT",
      artyTemplate = "R // ARTY",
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

local function logDebug(fmt, ...)
  if RD.CONFIG and RD.CONFIG.VERBOSE_LOGS then
    env.info("[CAMPAIGN] " .. string.format(fmt, ...))
  end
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
  cap        = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  helo       = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  heloAttack = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  sead       = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  strike     = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  cas        = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  awacs      = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  tankerBasket = nil, -- shared between BLUE and RED ("BASKET TANEKER" / "BASKET TANKER")
  tankerBoom   = nil, -- shared between BLUE and RED ("BOOM TANKER")
  carrierGroup = nil, -- fallback shared ("CARRIER GROUP")
  carrierGroups = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil }, -- per-side ("CARRIER GROUP" / "RED CARRIER GROUP")
  carrierAir    = { CAP = nil, CAS = nil, SEAD = nil, STRIKE = nil }, -- shared F/A-18C carrier squadrons
  ifv      = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  ifvPool  = { [coalition.side.BLUE] = {},  [coalition.side.RED] = {} },
  ift      = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  arty     = { [coalition.side.BLUE] = nil, [coalition.side.RED] = nil },
  sam      = { [coalition.side.BLUE] = {},  [coalition.side.RED] = {} }, -- [1]=SSAM, [2]=MSAM, [3]=LSAM
  tic      = { [coalition.side.BLUE] = {},  [coalition.side.RED] = {} },
  warehouseStatic = nil,
  fobBase         = nil,
  baseStatics     = {}, -- BASEPAD, BASEWAREHOUSE, BASECOMMS, BASEBARRACKS
  fobUpgrades     = {}, -- [1]=UPGRADE 1, [2]=UPGRADE 2, [3]=UPGRADE 3 (or legacy FOBUPGRADE1..3)
  cityUpgrades    = {}, -- [1..4]=legacy CITYUPGRADE1..4 fallback
}

local function parseTemplate(name)
  local side, rest = name:match("^%s*([BR])%s*//%s*(.-)%s*$")
  if not side then return nil end
  local kind, fname, role = rest:match("^TIC([:!])(.-)#(.+)$")
  if kind then
    return { side = side, type = "TIC", formation = fname, role = role, leader = (kind == "!") }
  end
  local t = rest:upper():match("^(%a+)")
  if t == "CONVOY" or t == "CAP" or t == "HELOTRANSPORT" or t == "HELOATTACK" or t == "IFV" or t == "IFT" or t == "ARTY"
     or t == "SEAD" or t == "STRIKE" or t == "CAS" or t == "AWACS"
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
      elseif parsed.type == "HELOATTACK" then
        RD.Templates.heloAttack[sideId] = RD.Templates.heloAttack[sideId] or gname
      elseif parsed.type == "SEAD" then
        RD.Templates.sead[sideId] = RD.Templates.sead[sideId] or gname
      elseif parsed.type == "STRIKE" then
        RD.Templates.strike[sideId] = RD.Templates.strike[sideId] or gname
      elseif parsed.type == "CAS" then
        RD.Templates.cas[sideId] = RD.Templates.cas[sideId] or gname
      elseif parsed.type == "AWACS" then
        RD.Templates.awacs[sideId] = RD.Templates.awacs[sideId] or gname
      elseif parsed.type == "IFV" then
        RD.Templates.ifv[sideId] = RD.Templates.ifv[sideId] or gname
        table.insert(RD.Templates.ifvPool[sideId], gname)
      elseif parsed.type == "IFT" then
        RD.Templates.ift[sideId] = RD.Templates.ift[sideId] or gname
      elseif parsed.type == "ARTY" then
        RD.Templates.arty[sideId] = RD.Templates.arty[sideId] or gname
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
    else
      local gl = gname:lower():match("^%s*(.-)%s*$")
      if gl:find("basket", 1, true) and gl:find("tan", 1, true) then
        RD.Templates.tankerBasket = RD.Templates.tankerBasket or gname
      elseif gl:find("boom", 1, true) and gl:find("tan", 1, true) then
        RD.Templates.tankerBoom = RD.Templates.tankerBoom or gname
      elseif gl == "red carrier group" then
        RD.Templates.carrierGroups[coalition.side.RED] = RD.Templates.carrierGroups[coalition.side.RED] or gname
      elseif gl == (RD.CONFIG.CARRIER_TEMPLATE or "CARRIER GROUP"):lower() or gl == "carrier group" then
        RD.Templates.carrierGroup = RD.Templates.carrierGroup or gname
        RD.Templates.carrierGroups[coalition.side.BLUE] = RD.Templates.carrierGroups[coalition.side.BLUE] or gname
      elseif gl:find("carrier", 1, true) and (gl:find("aa", 1, true) or gl:find("cap", 1, true)) then
        RD.Templates.carrierAir.CAP = RD.Templates.carrierAir.CAP or gname
      elseif gl:find("carrier", 1, true) and gl:find("cas", 1, true) then
        RD.Templates.carrierAir.CAS = RD.Templates.carrierAir.CAS or gname
      elseif gl:find("carrier", 1, true) and gl:find("sead", 1, true) then
        RD.Templates.carrierAir.SEAD = RD.Templates.carrierAir.SEAD or gname
      elseif gl:find("carrier", 1, true) and gl:find("strike", 1, true) then
        RD.Templates.carrierAir.STRIKE = RD.Templates.carrierAir.STRIKE or gname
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

  -- Resolve warehouse, BASE* statics, FOB & UPGRADE 1..3 static templates
  local statics = _DATABASE and _DATABASE.Templates and _DATABASE.Templates.Statics or {}
  if statics[RD.CONFIG.WAREHOUSE_TEMPLATE] then
    RD.Templates.warehouseStatic = RD.CONFIG.WAREHOUSE_TEMPLATE
  end
  for sname, _ in pairs(statics) do
    if not RD.Templates.warehouseStatic and startsWithCI(sname, "warehouse") then
      RD.Templates.warehouseStatic = sname
    elseif startsWithCI(sname, "basepad") then
      RD.Templates.baseStatics.BASEPAD = RD.Templates.baseStatics.BASEPAD or sname
    elseif startsWithCI(sname, "basewarehouse") then
      RD.Templates.baseStatics.BASEWAREHOUSE = RD.Templates.baseStatics.BASEWAREHOUSE or sname
    elseif startsWithCI(sname, "basecomms") then
      RD.Templates.baseStatics.BASECOMMS = RD.Templates.baseStatics.BASECOMMS or sname
    elseif startsWithCI(sname, "basebarracks") then
      RD.Templates.baseStatics.BASEBARRACKS = RD.Templates.baseStatics.BASEBARRACKS or sname
    elseif startsWithCI(sname, "upgrade 1") or startsWithCI(sname, "upgrade1") then
      RD.Templates.fobUpgrades[1] = sname
      RD.Templates.cityUpgrades[1] = RD.Templates.cityUpgrades[1] or sname
    elseif startsWithCI(sname, "upgrade 2") or startsWithCI(sname, "upgrade2") then
      RD.Templates.fobUpgrades[2] = sname
      RD.Templates.cityUpgrades[2] = RD.Templates.cityUpgrades[2] or sname
    elseif startsWithCI(sname, "upgrade 3") or startsWithCI(sname, "upgrade3") then
      RD.Templates.fobUpgrades[3] = sname
      RD.Templates.cityUpgrades[3] = RD.Templates.cityUpgrades[3] or sname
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
  logInfo("Resolved templates: B_CONVOY=%s R_CONVOY=%s B_CAP=%s R_CAP=%s WH=%s FOB=%s UPG=[%s,%s,%s] BASE=[%s,%s,%s,%s]",
    tostring(RD.Templates.convoy[coalition.side.BLUE]),
    tostring(RD.Templates.convoy[coalition.side.RED]),
    tostring(RD.Templates.cap[coalition.side.BLUE]),
    tostring(RD.Templates.cap[coalition.side.RED]),
    tostring(RD.Templates.warehouseStatic),
    tostring(RD.Templates.fobBase),
    tostring(RD.Templates.fobUpgrades[1]),
    tostring(RD.Templates.fobUpgrades[2]),
    tostring(RD.Templates.fobUpgrades[3]),
    tostring(RD.Templates.baseStatics.BASEPAD),
    tostring(RD.Templates.baseStatics.BASEWAREHOUSE),
    tostring(RD.Templates.baseStatics.BASECOMMS),
    tostring(RD.Templates.baseStatics.BASEBARRACKS))
  logInfo("Resolved SAMs: BLUE=[%s, %s, %s] RED=[%s, %s, %s]",
    tostring(RD.Templates.sam[coalition.side.BLUE][1]),
    tostring(RD.Templates.sam[coalition.side.BLUE][2]),
    tostring(RD.Templates.sam[coalition.side.BLUE][3]),
    tostring(RD.Templates.sam[coalition.side.RED][1]),
    tostring(RD.Templates.sam[coalition.side.RED][2]),
    tostring(RD.Templates.sam[coalition.side.RED][3]))
  logInfo("Resolved Support Air: B_AWACS=%s R_AWACS=%s TKR_BASKET=%s TKR_BOOM=%s B_CARRIER=%s R_CARRIER=%s CARRIER_AIR=[CAP=%s, CAS=%s, SEAD=%s, STRIKE=%s]",
    tostring(RD.Templates.awacs[coalition.side.BLUE]),
    tostring(RD.Templates.awacs[coalition.side.RED]),
    tostring(RD.Templates.tankerBasket),
    tostring(RD.Templates.tankerBoom),
    tostring(RD.Templates.carrierGroups[coalition.side.BLUE] or RD.Templates.carrierGroup),
    tostring(RD.Templates.carrierGroups[coalition.side.RED] or RD.Templates.carrierGroup),
    tostring(RD.Templates.carrierAir.CAP),
    tostring(RD.Templates.carrierAir.CAS),
    tostring(RD.Templates.carrierAir.SEAD),
    tostring(RD.Templates.carrierAir.STRIKE))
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

  -- Inject missing North Caucasus strategic towns
  local customNorthTowns = {
    { name = "Nevinnomyssk", x = -12404, z = 605329, importance = 12 },
    { name = "Kursavka",     x = -30568, z = 656730, importance = 8  },
    { name = "Otradnaya",    x = -46001, z = 579196, importance = 8  },
    { name = "Mostovskoi",   x = -50990, z = 520820, importance = 8  },
    { name = "Armavir",      lat = 44.9892, lon = 41.1233, importance = 12 },
    { name = "Labinsk",      lat = 44.6333, lon = 40.7333, importance = 10 },
  }
  for _, ct in ipairs(customNorthTowns) do
    if not TownTable[ct.name] then
      local rawC = ct.x and COORDINATE:New(ct.x, 0, ct.z) or COORDINATE:NewFromLLDD(ct.lat, ct.lon)
      local roadC = rawC and rawC:GetClosestPointToRoad() or rawC
      if roadC and (not playZone or playZone:IsCoordinateInZone(roadC)) then
        table.insert(candidates, {
          name       = ct.name,
          importance = ct.importance,
          coord      = roadC,
        })
      end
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

local function syncOpsZoneTimer(ops, owner)
  if not ops then return end
  if owner == coalition.side.NEUTRAL then
    if ops.timerStatus then
      ops.timerStatus:Stop()
      ops.timerStatus:Start(1, RD.CONFIG.OPSZONE_FRONT_SEC or 120)
    end
  else
    if ops.timerStatus then
      ops.timerStatus:Stop()
    end
    if RD.CONFIG.DRAW_BASE_CIRCLES == true and ops.zone and ops._GetZoneColor then
      pcall(function()
        ops.zone:UndrawZone()
        local col = ops:_GetZoneColor()
        ops.zone:DrawZone(nil, col, 1.0, col, 0.2)
      end)
    end
  end
end

local function createOpsZoneWithVeto(zoneObj, owner)
  local ops = OPSZONE:New(zoneObj, owner)
  ops:SetObjectCategories({ Object.Category.UNIT })
  ops:SetDrawZone(RD.CONFIG.DRAW_BASE_CIRCLES == true)
  ops:SetMarkZone(RD.CONFIG.MARK_OPSZONES == true)
  ops.UpdateSeconds = RD.CONFIG.OPSZONE_FRONT_SEC
  ops._allowCampaignCapture = false
  function ops:OnBeforeCaptured(From, Event, To, NewOwner)
    return self._allowCampaignCapture == true
  end
  ops:Start()
  syncOpsZoneTimer(ops, owner)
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
    heloNeighbors     = {},
    heloStagedGroups  = {},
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
    baseStatics       = {}, -- BASEPAD, BASEWAREHOUSE, BASECOMMS, BASEBARRACKS by z.hop
    boundCities       = {}, -- array of { name, rawName, coord, importance, cityUpgrades = {} }
    cityUpgrades      = {}, -- [1..4] = STATIC when built
    resupplyAmount    = 0,
    resupplyTicks     = 0,
  }

  RD.Zones[name] = entry
  table.insert(RD.ZoneList, entry)
  return entry
end

function RD.BuildAdjacency()
  local n = #RD.ZoneList
  for _, z in ipairs(RD.ZoneList) do
    z.neighbors = {}
    z.heloNeighbors = {}
  end
  if n <= 1 then return end

  local maxDist = RD.CONFIG.ADJACENCY_MAX_M or 95000

  -- Build deterministic layout signature for disk caching (eliminates 47s startup freeze)
  local sigParts = { string.format("v2|helo=%s|max=%d|n=%d", tostring(RD.CONFIG.HELO_ONLY_LOGISTICS == true), maxDist, n) }
  for i = 1, n do
    local z = RD.ZoneList[i]
    local rx = z.coord and math.floor(z.coord.x + 0.5) or 0
    local rz = z.coord and math.floor(z.coord.z + 0.5) or 0
    local rad = (z.zone and z.zone.GetRadius and math.floor(z.zone:GetRadius() + 0.5)) or 2000
    table.insert(sigParts, string.format("%s:%d:%d:%d", z.name, rx, rz, rad))
  end
  local layoutSig = table.concat(sigParts, ";")
  local mapname = (UTILS and UTILS.GetDCSMap and UTILS.GetDCSMap()) or "Caucasus"
  local cachePath = (RD.PersistenceEnabled and lfs and lfs.writedir)
    and (lfs.writedir() .. "RD_Adjacency_" .. tostring(mapname) .. ".lua")
    or nil

  local adj = {}
  for i = 1, n do adj[i] = {} end

  local function addEdge(i, j)
    if not i or not j or i == j or adj[i][j] then return end
    adj[i][j] = true
    adj[j][i] = true
    table.insert(RD.ZoneList[i].neighbors, RD.ZoneList[j].name)
    table.insert(RD.ZoneList[j].neighbors, RD.ZoneList[i].name)
  end

  local function sortAllNeighbors()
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

  local idxByName = {}
  for i = 1, n do idxByName[RD.ZoneList[i].name] = i end

  local function applyHeloLinks()
    for _, pair in ipairs(RD.CONFIG.HELO_LINKS or {}) do
      local ia = idxByName[pair[1]]
      local ib = idxByName[pair[2]]
      if ia and ib and ia ~= ib then
        addEdge(ia, ib)
        local za, zb = RD.ZoneList[ia], RD.ZoneList[ib]
        za.heloNeighbors[zb.name] = true
        zb.heloNeighbors[za.name] = true
      end
    end
  end

  -- Fast path: load validated adjacency edges from cache if zone layout has not changed
  if cachePath and lfs.attributes(cachePath) then
    local okLoad = pcall(dofile, cachePath)
    local cached = _G.RD_AdjacencyCache
    if okLoad and type(cached) == "table" and cached.sig == layoutSig and type(cached.edges) == "table" then
      local loadedEdges = 0
      for _, pair in ipairs(cached.edges) do
        local ia = idxByName[pair[1]]
        local ib = idxByName[pair[2]]
        if ia and ib then
          addEdge(ia, ib)
          loadedEdges = loadedEdges + 1
        end
      end
      applyHeloLinks()
      sortAllNeighbors()
      logInfo("Loaded cached road adjacency graph (%d edges + %d helo links) from %s",
        loadedEdges, #(RD.CONFIG.HELO_LINKS or {}), cachePath)
      return
    end
  end

  local roadPt = {}
  local zoneRadius = {}
  for i = 1, n do
    local z = RD.ZoneList[i]
    roadPt[i] = (z.coord and z.coord.GetClosestPointToRoad and z.coord:GetClosestPointToRoad()) or z.coord
    zoneRadius[i] = (z.zone and z.zone.GetRadius and z.zone:GetRadius()) or 2000
  end

  local function pointToSegDistSq(px, pz, ax, az, bx, bz)
    local vx, vz = bx - ax, bz - az
    local wx, wz = px - ax, pz - az
    local lenSq = vx * vx + vz * vz
    if lenSq <= 1e-6 then
      return wx * wx + wz * wz
    end
    local t = (wx * vx + wz * vz) / lenSq
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    local cx, cz = ax + t * vx, az + t * vz
    local dx, dz = px - cx, pz - cz
    return dx * dx + dz * dz
  end

  local maxRoadLen = maxDist * 1.5
  local overlapMargin = 200

  -- Cheap 2D Gabriel empty-circle check before expensive C++ road A* query
  local function is2DGabriel(i, j, dist)
    local a, b = RD.ZoneList[i], RD.ZoneList[j]
    local mx = (a.coord.x + b.coord.x) * 0.5
    local mz = (a.coord.z + b.coord.z) * 0.5
    local r2 = (dist * 0.5) ^ 2
    for k = 1, n do
      if k ~= i and k ~= j then
        local c = RD.ZoneList[k]
        local dx = c.coord.x - mx
        local dz = c.coord.z - mz
        if (dx * dx + dz * dz) < r2 then
          return false
        end
      end
    end
    return true
  end

  -- Strictly require a DCS road path between A and B that does not pass through any other zone C
  local function hasClearRoadConnection(i, j)
    if RD.CONFIG.HELO_ONLY_LOGISTICS then
      return true, RD.ZoneList[i].coord:Get2DDistance(RD.ZoneList[j].coord)
    end
    local ra, rb = roadPt[i], roadPt[j]
    if not ra or not rb then return false, math.huge end
    if not (land and land.findPathOnRoads) then
      return true, RD.ZoneList[i].coord:Get2DDistance(RD.ZoneList[j].coord)
    end
    local path = land.findPathOnRoads("roads", ra.x, ra.z, rb.x, rb.z)
    if not path or #path < 2 then
      return false, math.huge
    end

    local roadLen = 0
    for idx = 1, #path - 1 do
      local p1, p2 = path[idx], path[idx + 1]
      local segDx, segDz = p2.x - p1.x, p2.y - p1.y
      roadLen = roadLen + math.sqrt(segDx * segDx + segDz * segDz)
      if roadLen > maxRoadLen then
        return false, math.huge
      end
      for k = 1, n do
        if k ~= i and k ~= j then
          local cz = RD.ZoneList[k].coord
          local rLim = zoneRadius[k] + overlapMargin
          if pointToSegDistSq(cz.x, cz.z, p1.x, p1.y, p2.x, p2.y) <= (rLim * rLim) then
            return false, math.huge
          end
        end
      end
    end
    return true, roadLen
  end

  -- 1. Collect candidate pairs partitioned into Gabriel (primary) and non-Gabriel (MST bridge fallback only)
  local gabrielPairs = {}
  local fallbackPairs = {}
  for i = 1, n do
    local a = RD.ZoneList[i]
    for j = i + 1, n do
      local b = RD.ZoneList[j]
      local d = a.coord:Get2DDistance(b.coord)
      if d <= maxDist then
        local item = { i = i, j = j, d = d }
        if is2DGabriel(i, j, d) then
          table.insert(gabrielPairs, item)
        else
          table.insert(fallbackPairs, item)
        end
      end
    end
  end
  table.sort(gabrielPairs, function(p1, p2) return p1.d < p2.d end)
  table.sort(fallbackPairs, function(p1, p2) return p1.d < p2.d end)

  local validGabriel = {}
  for _, e in ipairs(gabrielPairs) do
    local ok, rLen = hasClearRoadConnection(e.i, e.j)
    if ok then
      e.roadLen = rLen
      table.insert(validGabriel, e)
    end
  end
  table.sort(validGabriel, function(e1, e2) return e1.roadLen < e2.roadLen end)

  -- 2. Kruskal Union-Find + Gabriel edges
  local parent = {}
  for i = 1, n do parent[i] = i end
  local components = n
  local function find(x)
    while parent[x] ~= x do
      parent[x] = parent[parent[x]]
      x = parent[x]
    end
    return x
  end

  local finalEdges = {}
  local function commitEdge(i, j)
    if not adj[i][j] then
      addEdge(i, j)
      table.insert(finalEdges, { RD.ZoneList[i].name, RD.ZoneList[j].name })
    end
    local ri, rj = find(i), find(j)
    if ri ~= rj then
      parent[ri] = rj
      components = components - 1
    end
  end

  for _, e in ipairs(validGabriel) do
    commitEdge(e.i, e.j)
  end

  -- 3. Only query road paths on non-Gabriel pairs if needed to bridge disconnected components
  if components > 1 then
    for _, e in ipairs(fallbackPairs) do
      if components <= 1 then break end
      if find(e.i) ~= find(e.j) then
        local ok = hasClearRoadConnection(e.i, e.j)
        if ok then
          commitEdge(e.i, e.j)
        end
      end
    end
  end

  applyHeloLinks()
  sortAllNeighbors()

  -- 4. Persist validated graph to disk cache so future startups take <50 ms
  if cachePath and io then
    pcall(function()
      local out = { "RD_AdjacencyCache = {", string.format("  sig = %q,", layoutSig), "  edges = {" }
      for _, pair in ipairs(finalEdges) do
        table.insert(out, string.format("    { %q, %q },", pair[1], pair[2]))
      end
      table.insert(out, "  },")
      table.insert(out, "}")
      local f = assert(io.open(cachePath, "w"))
      f:write(table.concat(out, "\n"))
      f:close()
      logInfo("Saved road adjacency cache (%d edges) to %s", #finalEdges, cachePath)
    end)
  end
end

function RD.UpdateSupplyConnectivity()
  local connected = {}
  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    local queue = {}
    for _, z in ipairs(RD.ZoneList or {}) do
      if z.owner == sideId and z.kind == "AIRBASE" then
        connected[z.name] = true
        table.insert(queue, z)
      end
    end
    local head = 1
    while head <= #queue do
      local cur = queue[head]; head = head + 1
      for _, nName in ipairs(cur.neighbors or {}) do
        local nb = RD.Zones[nName]
        if nb and nb.owner == sideId and not connected[nb.name] then
          connected[nb.name] = true
          table.insert(queue, nb)
        end
      end
    end
  end

  for _, z in ipairs(RD.ZoneList or {}) do
    local isOwned = (z.owner == coalition.side.BLUE or z.owner == coalition.side.RED)
    local nowIso = isOwned and not (connected[z.name] == true) or false
    if z.isolated ~= nowIso then
      z.isolated = nowIso
      logInfo("Supply connectivity: %s is now %s.", z.name, nowIso and "ISOLATED (cut off from AIRBASE)" or "CONNECTED")
    end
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

  RD.UpdateSupplyConnectivity()

  for _, z in ipairs(RD.ZoneList) do
    local isRear = (z.hop >= RD.CONFIG.REAR_HOP_THRESHOLD)
    z.mode = isRear and "Export" or (z.hop == 1 and "Supply" or "Normal")
    syncOpsZoneTimer(z.ops, z.owner)
    if z.kind == "AIRBASE" and z.legion and z.legion.SetStatusUpdate then
      z.legion:SetStatusUpdate(isRear and RD.CONFIG.LEGION_REAR_SEC or RD.CONFIG.LEGION_FRONT_SEC)
    end
    if z._initializedHandover then
      if RD.SyncZoneBaseStatics then RD.SyncZoneBaseStatics(z) end
      if not isRear and not RD.CONFIG.HELO_ONLY_LOGISTICS then
        if RD.EnsureZoneBrigade then RD.EnsureZoneBrigade(z) end
      elseif z.state == "IDLE" and #(z.convoyMissions or {}) == 0 then
        if RD.RetireRearBrigade then RD.RetireRearBrigade(z) end
      end
    end
  end
  if RD.DrawNodeConnections then
    RD.DrawNodeConnections()
  end
  if RD.DrawCityCircles then
    RD.DrawCityCircles()
  end
  if RD.DrawFrontlineLines then
    RD.DrawFrontlineLines()
  end
end

RD.MapLabelIds = RD.MapLabelIds or {}
RD.ConnectionDrawIds = RD.ConnectionDrawIds or {}
RD.CityDrawIds = RD.CityDrawIds or {}
RD.FrontlineDrawIds = RD.FrontlineDrawIds or {}
local SAM_LABELS = { [0] = "None", [1] = "SSAM", [2] = "MSAM", [3] = "LSAM" }

function RD.DrawNodeConnections()
  for _, id in ipairs(RD.ConnectionDrawIds) do
    pcall(function() trigger.action.removeMark(id) end)
  end
  RD.ConnectionDrawIds = {}
  if not RD.CONFIG.DRAW_NODE_CONNECTIONS then return end

  local drawn = {}
  for _, a in ipairs(RD.ZoneList) do
    for _, nName in ipairs(a.neighbors or {}) do
      local b = RD.Zones[nName]
      if b and a.coord and b.coord then
        local key = (a.name < b.name) and (a.name .. "||" .. b.name) or (b.name .. "||" .. a.name)
        if not drawn[key] then
          drawn[key] = true
          local color = { 0.65, 0.65, 0.65, 0.55 } -- neutral / mixed
          if a.owner == coalition.side.BLUE and b.owner == coalition.side.BLUE then
            color = { 0.25, 0.55, 1.0, 0.60 }
          elseif a.owner == coalition.side.RED and b.owner == coalition.side.RED then
            color = { 1.0, 0.30, 0.30, 0.60 }
          elseif a.owner ~= b.owner and (a.owner == coalition.side.BLUE or a.owner == coalition.side.RED)
                 and (b.owner == coalition.side.BLUE or b.owner == coalition.side.RED) then
            color = { 1.0, 0.80, 0.20, 0.75 } -- contested frontline edge
          end
          RD._NextMarkId = (RD._NextMarkId or 90000) + 1
          local id = RD._NextMarkId
          local isHeloLink = a.heloNeighbors and a.heloNeighbors[b.name]
          local lineType = isHeloLink and 2 or 1
          pcall(function()
            trigger.action.lineToAll(-1, id, a.coord:GetVec3(), b.coord:GetVec3(), color, lineType, true)
            table.insert(RD.ConnectionDrawIds, id)
          end)
        end
      end
    end
  end
end

function RD.DrawCityCircles()
  for _, id in ipairs(RD.CityDrawIds) do
    pcall(function() trigger.action.removeMark(id) end)
  end
  RD.CityDrawIds = {}
  if not RD.CONFIG.DRAW_CITY_CIRCLES then return end

  local radius = 500
  for _, z in ipairs(RD.ZoneList or {}) do
    for _, c in ipairs(z.boundCities or {}) do
      if c.coord then
        local ringColor = { 0.70, 0.70, 0.70, 0.75 }
        local fillColor = { 0.50, 0.50, 0.50, 0.12 }
        if z.owner == coalition.side.BLUE then
          ringColor = { 0.20, 0.65, 1.0, 0.85 }
          fillColor = { 0.15, 0.45, 0.90, 0.15 }
        elseif z.owner == coalition.side.RED then
          ringColor = { 1.0, 0.25, 0.25, 0.85 }
          fillColor = { 0.90, 0.15, 0.15, 0.15 }
        end
        RD._NextMarkId = (RD._NextMarkId or 90000) + 1
        local id = RD._NextMarkId
        pcall(function()
          trigger.action.circleToAll(-1, id, c.coord:GetVec3(), radius, ringColor, fillColor, 2, true)
          table.insert(RD.CityDrawIds, id)
        end)
        if RD.CONFIG.DRAW_MAP_LABELS then
          RD._NextMarkId = (RD._NextMarkId or 90000) + 1
          local tid = RD._NextMarkId
          local label = string.format("%s (%s)", c.rawName or c.name, z.name)
          pcall(function()
            trigger.action.textToAll(-1, tid, c.coord:GetVec3(), { 1, 1, 1, 0.95 }, { 0.1, 0.1, 0.1, 0.65 }, 9, true, label)
            table.insert(RD.CityDrawIds, tid)
          end)
        end
      end
    end
  end
end

-- ============================================================================
-- 5b. DYNAMIC SAM-COVERAGE NAVMESH & A* PATHFINDING
-- ============================================================================
RD.Navmesh = RD.Navmesh or { nodes = {}, edges = {}, sams = { [1] = {}, [2] = {} } }
RD.NavmeshDrawIds = RD.NavmeshDrawIds or {}

function RD.BuildNavmesh()
  local minX, maxX = math.huge, -math.huge
  local minZ, maxZ = math.huge, -math.huge
  for _, z in ipairs(RD.ZoneList or {}) do
    if z.coord then
      if z.coord.x < minX then minX = z.coord.x end
      if z.coord.x > maxX then maxX = z.coord.x end
      if z.coord.z < minZ then minZ = z.coord.z end
      if z.coord.z > maxZ then maxZ = z.coord.z end
    end
  end
  if minX == math.huge then return end

  local step = RD.CONFIG.NAVMESH_STEP_M or 30000
  local pad = step
  minX, maxX = minX - pad, maxX + pad
  minZ, maxZ = minZ - pad, maxZ + pad

  local nodes = {}
  local grid = {}
  local cols = math.floor((maxX - minX) / step) + 1
  local rows = math.floor((maxZ - minZ) / step) + 1

  for r = 0, rows - 1 do
    grid[r] = {}
    for c = 0, cols - 1 do
      local x = minX + c * step
      local z = minZ + r * step
      local coord = COORDINATE:New(x, 0, z)
      local inside = false
      if RD.PlayZone and RD.PlayZone.IsCoordinateInZone then
        local ok, res = pcall(function() return RD.PlayZone:IsCoordinateInZone(coord) end)
        inside = ok and res == true
      end
      if not inside then
        for _, zn in ipairs(RD.ZoneList or {}) do
          if zn.coord and coord:Get2DDistance(zn.coord) <= (step * 1.8) then
            inside = true
            break
          end
        end
      end
      if inside then
        local idx = #nodes + 1
        local node = {
          id = idx, r = r, c = c,
          x = x, z = z, coord = coord,
          neighbors = {},
          threatBySide = { [coalition.side.BLUE] = false, [coalition.side.RED] = false },
        }
        nodes[idx] = node
        grid[r][c] = node
      end
    end
  end

  local edges = {}
  local dirs = { {0, 1}, {1, 0}, {1, 1}, {1, -1} }
  for _, a in ipairs(nodes) do
    for _, d in ipairs(dirs) do
      local nr, nc = a.r + d[1], a.c + d[2]
      local b = grid[nr] and grid[nr][nc]
      if b then
        local dist = a.coord:Get2DDistance(b.coord)
        local mid = COORDINATE:New((a.x + b.x) * 0.5, 0, (a.z + b.z) * 0.5)
        local edge = {
          a = a, b = b, dist = dist, mid = mid,
          threatBySide = { [coalition.side.BLUE] = false, [coalition.side.RED] = false },
        }
        table.insert(edges, edge)
        table.insert(a.neighbors, { node = b, edge = edge, dist = dist })
        table.insert(b.neighbors, { node = a, edge = edge, dist = dist })
      end
    end
  end

  RD.Navmesh.nodes = nodes
  RD.Navmesh.edges = edges
  logInfo("Built dynamic navmesh: %d nodes, %d edges (step=%d m)", #nodes, #edges, step)
end

local function isCoordInSamList(coord, samList)
  if not coord or not samList then return false, nil end
  for _, s in ipairs(samList) do
    if coord:Get2DDistance(s.coord) <= s.radiusM then
      return true, s.zone
    end
  end
  return false, nil
end

function RD.DrawNavmesh()
  for _, id in ipairs(RD.NavmeshDrawIds) do
    pcall(function() trigger.action.removeMark(id) end)
  end
  RD.NavmeshDrawIds = {}
  if not RD.CONFIG.DRAW_NAVMESH then return end

  -- 1. Draw navmesh edges colored by SAM threat coverage
  for _, e in ipairs(RD.Navmesh.edges or {}) do
    local bThreat = e.threatBySide[coalition.side.BLUE] -- threatened by BLUE SAMs
    local rThreat = e.threatBySide[coalition.side.RED]  -- threatened by RED SAMs
    local color = { 0.35, 0.78, 0.45, 0.24 } -- safe airspace (faint green)
    if bThreat and rThreat then
      color = { 1.0, 0.75, 0.15, 0.45 } -- contested by both SAMs (amber)
    elseif bThreat then
      color = { 0.25, 0.55, 1.0, 0.38 } -- BLUE SAM coverage
    elseif rThreat then
      color = { 1.0, 0.28, 0.28, 0.38 } -- RED SAM coverage
    end
    RD._NextMarkId = (RD._NextMarkId or 90000) + 1
    local id = RD._NextMarkId
    pcall(function()
      trigger.action.lineToAll(-1, id, e.a.coord:GetVec3(), e.b.coord:GetVec3(), color, 1, true)
      table.insert(RD.NavmeshDrawIds, id)
    end)
  end

  -- 2. Draw active SAM coverage rings
  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    local ringColor = (sideId == coalition.side.BLUE) and { 0.20, 0.55, 1.0, 0.55 } or { 1.0, 0.25, 0.25, 0.55 }
    local fillColor = (sideId == coalition.side.BLUE) and { 0.20, 0.55, 1.0, 0.06 } or { 1.0, 0.25, 0.25, 0.06 }
    for _, s in ipairs((RD.Navmesh.sams and RD.Navmesh.sams[sideId]) or {}) do
      RD._NextMarkId = (RD._NextMarkId or 90000) + 1
      local id = RD._NextMarkId
      pcall(function()
        trigger.action.circleToAll(-1, id, s.coord:GetVec3(), s.radiusM, ringColor, fillColor, 2, true)
        table.insert(RD.NavmeshDrawIds, id)
      end)
    end
  end
end

function RD.UpdateNavmesh()
  if not RD.Navmesh.nodes or #RD.Navmesh.nodes == 0 then
    RD.BuildNavmesh()
  end
  local radii = RD.CONFIG.NAVMESH_SAM_RADII_M or {
    [coalition.side.BLUE] = { [1] = 15000, [2] = 45000, [3] = 75000 },
    [coalition.side.RED]  = { [1] = 21000, [2] = 49000, [3] = 72000 },
  }
  local sams = { [coalition.side.BLUE] = {}, [coalition.side.RED] = {} }

  for _, z in ipairs(RD.ZoneList or {}) do
    if (z.owner == coalition.side.BLUE or z.owner == coalition.side.RED)
       and (z.samLevel or 0) > 0 and z.samGroup and RD.HasAliveSamEmitters(z.samGroup) then
      local sc = (z.samGroup.GetCoordinate and z.samGroup:GetCoordinate()) or z.coord
      if sc then
        local sideRadii = radii[z.owner] or radii
        table.insert(sams[z.owner], {
          zone = z,
          coord = sc,
          level = z.samLevel,
          radiusM = sideRadii[z.samLevel] or 22000,
        })
      end
    end
  end
  RD.Navmesh.sams = sams

  for _, n in ipairs(RD.Navmesh.nodes or {}) do
    n.threatBySide[coalition.side.BLUE] = isCoordInSamList(n.coord, sams[coalition.side.BLUE])
    n.threatBySide[coalition.side.RED]  = isCoordInSamList(n.coord, sams[coalition.side.RED])
  end
  for _, e in ipairs(RD.Navmesh.edges or {}) do
    e.threatBySide[coalition.side.BLUE] = e.a.threatBySide[coalition.side.BLUE] or e.b.threatBySide[coalition.side.BLUE] or isCoordInSamList(e.mid, sams[coalition.side.BLUE])
    e.threatBySide[coalition.side.RED]  = e.a.threatBySide[coalition.side.RED]  or e.b.threatBySide[coalition.side.RED]  or isCoordInSamList(e.mid, sams[coalition.side.RED])
  end

  RD.DrawNavmesh()
end

function RD.IsCoordUnderEnemySAM(sideId, coord)
  if not coord or not RD.Navmesh or not RD.Navmesh.sams then return false, nil end
  local enemy = (sideId == coalition.side.BLUE) and coalition.side.RED or coalition.side.BLUE
  return isCoordInSamList(coord, RD.Navmesh.sams[enemy])
end

function RD.FindSafePath(sideId, fromCoord, toCoord)
  local nodes = RD.Navmesh and RD.Navmesh.nodes
  if not nodes or #nodes == 0 or not fromCoord or not toCoord then
    return { blockedBySam = false, firstDetourCoord = nil }
  end
  local enemy = (sideId == coalition.side.BLUE) and coalition.side.RED or coalition.side.BLUE

  local function nearestNode(c)
    local best, bestD = nil, math.huge
    for _, n in ipairs(nodes) do
      local d = c:Get2DDistance(n.coord)
      if d < bestD then bestD, best = d, n end
    end
    return best
  end

  local startNode = nearestNode(fromCoord)
  local goalNode  = nearestNode(toCoord)
  if not startNode or not goalNode or startNode == goalNode then
    return { blockedBySam = false, firstDetourCoord = nil }
  end

  -- A* over coarse navmesh
  local open = { [startNode.id] = startNode }
  local cameFrom = {}
  local gScore = { [startNode.id] = 0 }
  local fScore = { [startNode.id] = startNode.coord:Get2DDistance(goalNode.coord) }
  local closed = {}
  local found = false

  while next(open) do
    local cur, curF = nil, math.huge
    for id, n in pairs(open) do
      local f = fScore[id] or math.huge
      if f < curF then curF, cur = f, n end
    end
    if not cur then break end
    if cur == goalNode then found = true; break end

    open[cur.id] = nil
    closed[cur.id] = true

    for _, nb in ipairs(cur.neighbors) do
      if not closed[nb.node.id] then
        local threatened = nb.edge.threatBySide[enemy] == true
        local stepCost = nb.dist * (threatened and 50 or 1)
        local tentG = (gScore[cur.id] or math.huge) + stepCost
        if tentG < (gScore[nb.node.id] or math.huge) then
          cameFrom[nb.node.id] = cur
          gScore[nb.node.id] = tentG
          fScore[nb.node.id] = tentG + nb.node.coord:Get2DDistance(goalNode.coord)
          open[nb.node.id] = nb.node
        end
      end
    end
  end

  if not found then
    return { blockedBySam = true, firstDetourCoord = nil }
  end

  local path = {}
  local cur = goalNode
  while cur do
    table.insert(path, 1, cur)
    cur = cameFrom[cur.id]
  end

  local anyThreat = false
  for _, n in ipairs(path) do
    if n.threatBySide[enemy] then anyThreat = true; break end
  end

  -- Pick a mid-route detour waypoint if the path bends around SAMs
  local detourCoord = nil
  if #path >= 3 then
    local midIdx = math.max(2, math.floor(#path * 0.5))
    detourCoord = path[midIdx].coord
  end

  return {
    waypoints = path,
    blockedBySam = anyThreat,
    firstDetourCoord = detourCoord,
  }
end

RD._PlayerBaseMarks = RD._PlayerBaseMarks or {}
RD._PlayerRaasMarks = RD._PlayerRaasMarks or {}

function RD.DrawPlayerRaasOverlay(force)
  if not (trigger and trigger.action) then return end
  local now = (timer and timer.getTime and timer.getTime()) or 0
  local minSec = RD.CONFIG.PLAYER_F10_OVERLAY_REFRESH_SEC or 5
  if not force and RD._lastRaasOverlayAt and (now - RD._lastRaasOverlayAt) < minSec then return end
  RD._lastRaasOverlayAt = now
  for _, id in ipairs(RD._PlayerRaasMarks or {}) do
    pcall(function() trigger.action.removeMark(id) end)
  end
  RD._PlayerRaasMarks = {}
  if RD.CONFIG.PLAYER_F10_OVERLAY_ENABLED == false or RD.CONFIG.DRAW_RAAS_GRID ~= false then return end

  local function nextRaasMarkId()
    RD._NextMarkId = (RD._NextMarkId or 90000) + 1
    table.insert(RD._PlayerRaasMarks, RD._NextMarkId)
    return RD._NextMarkId
  end

  -- Fog-of-War RAAS battles per coalition (only when global debug RAAS grid is OFF)
  for _, z in ipairs(RD.ZoneList or {}) do
    local raas = z._raasGrid
    if raas and raas.chain and #raas.chain > 0 then
      local atkZ = z.attackerName and RD.Zones[z.attackerName]
      local defSide = z.owner
      local atkSide = atkZ and atkZ.owner
      for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
        if sideId == defSide or sideId == atkSide then
          local sideRing = (sideId == coalition.side.BLUE)
            and { 0.22, 0.62, 1.0, 0.95 }
            or  { 1.0, 0.25, 0.25, 0.95 }
          local sideFill = (sideId == coalition.side.BLUE)
            and { 0.22, 0.62, 1.0, 0.20 }
            or  { 1.0, 0.25, 0.25, 0.20 }

          local prevVisible = nil
          for _, cell in ipairs(raas.chain) do
            local isOwnMain = (cell.role == "DEF_MAIN" and sideId == defSide)
                           or (cell.role == "ATK_MAIN" and sideId == atkSide)
            local isEnemyMain = (cell.role == "DEF_MAIN" and sideId ~= defSide)
                             or (cell.role == "ATK_MAIN" and sideId ~= atkSide)
            local visible = isOwnMain or ((not isEnemyMain) and (cell.owner == sideId or cell.contested))
            if visible and cell.coord then
              if prevVisible and prevVisible.coord then
                pcall(function()
                  trigger.action.lineToAll(sideId, nextRaasMarkId(), prevVisible.coord:GetVec3(), cell.coord:GetVec3(), sideRing, 1, true)
                end)
              end
              local ring = cell.contested and { 1.0, 0.72, 0.12, 0.98 } or sideRing
              local fill = cell.contested and { 1.0, 0.72, 0.12, 0.22 } or sideFill
              local rad  = isOwnMain and 360 or 320
              pcall(function()
                trigger.action.circleToAll(sideId, nextRaasMarkId(), cell.coord:GetVec3(), rad, ring, fill, 1, true)
              end)
              if isOwnMain and raas.tickets then
                local myTix = raas.tickets[sideId] or 0
                local enSide = (sideId == coalition.side.BLUE) and coalition.side.RED or coalition.side.BLUE
                local enTix = raas.tickets[enSide] or 0
                local lbl = string.format("RAAS [%d vs %d]", myTix, enTix)
                pcall(function()
                  trigger.action.textToAll(sideId, nextRaasMarkId(), cell.coord:GetVec3(), { 1, 1, 1, 0.95 }, { 0.08, 0.08, 0.08, 0.65 }, 10, true, lbl)
                end)
              elseif cell.contested then
                pcall(function()
                  trigger.action.textToAll(sideId, nextRaasMarkId(), cell.coord:GetVec3(), { 1, 0.85, 0.2, 0.98 }, { 0.08, 0.08, 0.08, 0.65 }, 10, true, "CONFLICT")
                end)
              end
              prevVisible = cell
            end
          end
        end
      end
    end
  end
end

function RD.DrawFrontlineLines()
  if not (trigger and trigger.action) then return end
  for _, id in ipairs(RD.FrontlineDrawIds or {}) do
    pcall(function() trigger.action.removeMark(id) end)
  end
  RD.FrontlineDrawIds = {}
  if RD.CONFIG.DRAW_FRONTLINE_LINES == false then return end

  local maxGap = RD.CONFIG.FRONTLINE_MAX_GAP_M or 85000
  local maxGapSq = maxGap * maxGap
  local enemyDistMax = RD.CONFIG.FRONTLINE_ENEMY_DIST_M or 65000
  local offsetFrac = RD.CONFIG.FRONTLINE_OFFSET_FRAC or 0.36
  local maxOffset = RD.CONFIG.FRONTLINE_MAX_OFFSET_M or 18000

  local function nextFrontMarkId()
    RD._NextMarkId = (RD._NextMarkId or 90000) + 1
    table.insert(RD.FrontlineDrawIds, RD._NextMarkId)
    return RD._NextMarkId
  end

  -- Connect frontline points into a Minimum Spanning Forest bounded by maxGapSq
  -- so diagonal fronts and isolated pockets follow geography without zig-zags.
  local function drawPointForest(pts, color, lineType)
    local n = #pts
    if n < 2 then return end
    local visited = {}
    for startIdx = 1, n do
      if not visited[startIdx] then
        visited[startIdx] = true
        local comp = { startIdx }
        while true do
          local bestU, bestV, bestDistSq = nil, nil, maxGapSq
          for _, u in ipairs(comp) do
            local pu = pts[u].vec3
            for v = 1, n do
              if not visited[v] then
                local pv = pts[v].vec3
                local dx = pv.x - pu.x
                local dz = pv.z - pu.z
                local dSq = dx * dx + dz * dz
                if dSq <= bestDistSq then
                  bestDistSq = dSq
                  bestU = u
                  bestV = v
                end
              end
            end
          end
          if not bestV then break end
          visited[bestV] = true
          table.insert(comp, bestV)
          local pA, pB = pts[bestU].vec3, pts[bestV].vec3
          pcall(function()
            trigger.action.lineToAll(-1, nextFrontMarkId(), pA, pB, color, lineType, true)
          end)
        end
      end
    end
  end

  local sides = {
    { sideId = coalition.side.BLUE, enemyId = coalition.side.RED,  color = { 0.18, 0.65, 1.0, 0.92 } },
    { sideId = coalition.side.RED,  enemyId = coalition.side.BLUE, color = { 0.96, 0.20, 0.20, 0.92 } },
  }

  local midPts = {}
  local function addMidpoint(mx, my, mz)
    for _, m in ipairs(midPts) do
      local dx = m.vec3.x - mx
      local dz = m.vec3.z - mz
      if (dx * dx + dz * dz) < (5000 * 5000) then return end
    end
    table.insert(midPts, { vec3 = { x = mx, y = my, z = mz } })
  end

  -- [RD] cache zone vectors once (was calling GetVec3() inside the O(N^2) enemy scan)
  local sideVecs = {
    [coalition.side.BLUE] = {},
    [coalition.side.RED]  = {},
  }
  for _, z in ipairs(RD.ZoneList or {}) do
    local bucket = sideVecs[z.owner]
    if bucket and z.coord then
      local v = z.coord:GetVec3()
      if v then table.insert(bucket, { z = z, v = v }) end
    end
  end

  for _, cfg in ipairs(sides) do
    local pts = {}
    local enemyVecs = sideVecs[cfg.enemyId] or {}
    for _, item in ipairs(sideVecs[cfg.sideId] or {}) do
      local z, v = item.z, item.v
      local bestEnemyVec, bestDistSq = nil, math.huge
      for _, eItem in ipairs(enemyVecs) do
        local ev = eItem.v
        local dx = ev.x - v.x
        local dz = ev.z - v.z
        local dSq = dx * dx + dz * dz
        if dSq < bestDistSq then
          bestDistSq = dSq
          bestEnemyVec = ev
        end
      end

      local bestDist = math.sqrt(bestDistSq)
      if (z.hop == 0 or bestDist <= enemyDistMax) and bestEnemyVec and bestDist > 1 then
        local shift = math.min(maxOffset, bestDist * offsetFrac)
        local ux = (bestEnemyVec.x - v.x) / bestDist
        local uz = (bestEnemyVec.z - v.z) / bestDist
        table.insert(pts, {
          vec3 = { x = v.x + ux * shift, y = v.y, z = v.z + uz * shift },
        })
        addMidpoint((v.x + bestEnemyVec.x) * 0.5, v.y, (v.z + bestEnemyVec.z) * 0.5)
      end
    end

    drawPointForest(pts, cfg.color, 2)
  end

  -- White dotted center line (no-man's-land) between BLUE and RED frontlines
  drawPointForest(midPts, { 1.0, 1.0, 1.0, 0.85 }, 3)
end

function RD.DrawPlayerTacticalOverlay(force)
  if not (trigger and trigger.action) then return end
  -- [RD] throttle the full mark teardown/rebuild; UpdateMapLabels can be called
  -- several times per tick (captures, convoys, web commands).
  local now = (timer and timer.getTime and timer.getTime()) or 0
  local minSec = RD.CONFIG.PLAYER_F10_OVERLAY_REFRESH_SEC or 5
  if not force and RD._lastTacticalOverlayAt and (now - RD._lastTacticalOverlayAt) < minSec then return end
  RD._lastTacticalOverlayAt = now
  for _, id in ipairs(RD._PlayerBaseMarks or {}) do
    pcall(function() trigger.action.removeMark(id) end)
  end
  RD._PlayerBaseMarks = {}
  if RD.CONFIG.PLAYER_F10_OVERLAY_ENABLED == false then
    RD.DrawPlayerRaasOverlay(force)
    return
  end

  local function nextPlayerMarkId()
    RD._NextMarkId = (RD._NextMarkId or 90000) + 1
    table.insert(RD._PlayerBaseMarks, RD._NextMarkId)
    return RD._NextMarkId
  end

  -- 1) Coalition-scoped friendly base status rings (Red / Amber / Green, zero text labels)
  for _, z in ipairs(RD.ZoneList or {}) do
    if (z.owner == coalition.side.BLUE or z.owner == coalition.side.RED) and z.coord then
      local ring, fill, lineType
      if z.state == "ASSAULT" or z.state == "THREATENED" then
        ring     = { 1.0, 0.14, 0.14, 0.95 }
        fill     = { 1.0, 0.14, 0.14, 0.14 }
        lineType = 1
      elseif z.lowSupply or z.samDamaged or z.state == "REPAIRING" or z.state == "RESUPPLY" then
        ring     = { 1.0, 0.72, 0.10, 0.95 }
        fill     = { 1.0, 0.72, 0.10, 0.12 }
        lineType = 2
      elseif z.state == "BUILD" or z.activeBuild ~= nil then
        ring     = { 0.18, 0.88, 0.42, 0.88 }
        fill     = { 0.18, 0.88, 0.42, 0.09 }
        lineType = 1
      end

      if ring then
        local baseRad = (z.kind == "AIRBASE" and (RD.CONFIG.AIRBASE_RADIUS_M or 4000))
          or (z.kind == "FOB" and (RD.CONFIG.FOB_RADIUS_M or 2000))
          or (RD.CONFIG.FARP_RADIUS_M or 1500)
        pcall(function()
          trigger.action.circleToAll(z.owner, nextPlayerMarkId(), z.coord:GetVec3(), baseRad, ring, fill, lineType, true)
        end)
      end
    end
  end

  -- 2) Coalition-scoped live logistics flow lines (dashed Origin -> Destination, friendly only)
  for _, sm in ipairs(RD.SupplyMissions or {}) do
    if (sm.status == "IN_TRANSIT" or sm.status == "UNLOADING")
       and (sm.side == coalition.side.BLUE or sm.side == coalition.side.RED) then
      local fromZ = sm.from and RD.Zones[sm.from]
      local toZ   = sm.to and RD.Zones[sm.to]
      if fromZ and toZ and fromZ.coord and toZ.coord then
        local col = (sm.side == coalition.side.BLUE)
          and { 0.25, 0.85, 1.0, 0.90 }
          or  { 1.0, 0.52, 0.22, 0.90 }
        pcall(function()
          trigger.action.lineToAll(sm.side, nextPlayerMarkId(), fromZ.coord:GetVec3(), toZ.coord:GetVec3(), col, 2, true)
        end)
      end
    end
  end

  -- 3) Refresh Fog-of-War RAAS layer
  RD.DrawPlayerRaasOverlay(force)
end

function RD.UpdateMapLabels()
  -- Refresh player overlay on demand (throttled) even when text labels are disabled
  if RD.DrawPlayerTacticalOverlay then pcall(RD.DrawPlayerTacticalOverlay) end
  -- [RD] skip label teardown/rebuild entirely when labels are disabled
  if not RD.CONFIG.DRAW_MAP_LABELS then return end
  for _, id in ipairs(RD.MapLabelIds) do
    pcall(function() trigger.action.removeMark(id) end)
  end
  RD.MapLabelIds = {}

  for _, z in ipairs(RD.ZoneList) do
    if z.kind ~= "CITY" or z.hop <= 1 or z.state ~= "IDLE" then
      local samStr = (z.samLevel and z.samLevel > 0) and (SAM_LABELS[z.samLevel] or ("L" .. z.samLevel)) or "None"
      local upgStr = ""
      if z.kind == "FOB" then
        upgStr = string.format(" | Upg: L%d", z.upgradeLevel or 0)
      end
      if z.boundCities and #z.boundCities > 0 then
        local cNames = {}
        for _, c in ipairs(z.boundCities) do
          table.insert(cNames, c.rawName or c.name)
        end
        upgStr = upgStr .. " | Cities: " .. table.concat(cNames, ",")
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

function RD.CountAliveSamUnits(grp)
  if not grp then return 0 end
  local okUnits, units = pcall(function() return grp.GetUnits and grp:GetUnits() end)
  if not okUnits or type(units) ~= "table" then return 0 end
  local alive = 0
  for _, u in ipairs(units) do
    if u then
      local okU, uAlive = pcall(function() return u.IsAlive and u:IsAlive() end)
      if okU and uAlive == true then
        alive = alive + 1
      end
    end
  end
  return alive
end

function RD.HasAliveSamEmitters(grp)
  if not grp then return false end
  local okA, alive = pcall(function() return grp.IsAlive and grp:IsAlive() end)
  if not okA or alive ~= true then return false end

  local okUnits, units = pcall(function() return grp.GetUnits and grp:GetUnits() end)
  if not okUnits or type(units) ~= "table" or #units == 0 then
    return true
  end

  local sawEmitter = false
  local aliveEmitter = false
  local anyAlive = false

  for _, u in ipairs(units) do
    if u then
      local okU, uAlive = pcall(function() return u.IsAlive and u:IsAlive() end)
      local isAlive = okU and (uAlive == true)
      if isAlive then anyAlive = true end

      local isEmitter = false
      local okSead, hasSead = pcall(function() return u.HasSEAD and u:HasSEAD() end)
      if okSead and hasSead == true then isEmitter = true end
      if not isEmitter and Unit and Unit.SensorType and Unit.SensorType.RADAR then
        local okSens, hasRadarSens = pcall(function() return u.HasSensors and u:HasSensors(Unit.SensorType.RADAR) end)
        if okSens and hasRadarSens == true then isEmitter = true end
      end
      if not isEmitter then
        local okRad, radarOn = pcall(function() return u.GetRadar and select(1, u:GetRadar()) end)
        if okRad and radarOn == true then isEmitter = true end
      end

      if isEmitter then
        sawEmitter = true
        if isAlive then aliveEmitter = true end
      end
    end
  end

  if sawEmitter then return aliveEmitter end
  return anyAlive
end

RD._TrackedSamUnitToZone = RD._TrackedSamUnitToZone or {} -- unitName -> zone
RD._TrackedFobUpgToZone  = RD._TrackedFobUpgToZone  or {} -- staticName -> { zone = z, level = lvl }
RD._TrackedCityUpgToZone = RD._TrackedCityUpgToZone or {} -- staticName -> { zone = z, city = c, slot = slot }

local function unindexSamGroup(grp, zoneRef)
  for uName, zOwner in pairs(RD._TrackedSamUnitToZone) do
    if zOwner == zoneRef then
      RD._TrackedSamUnitToZone[uName] = nil
    end
  end
  if grp and grp.GetUnits then
    local ok, units = pcall(function() return grp:GetUnits() end)
    if ok and type(units) == "table" then
      for _, u in ipairs(units) do
        local okN, n = pcall(function() return u and u.GetName and u:GetName() end)
        if okN and n then RD._TrackedSamUnitToZone[n] = nil end
      end
    end
  end
end

local function indexSamGroup(grp, zoneRef)
  if not grp or not zoneRef then return end
  local ok, units = pcall(function() return grp.GetUnits and grp:GetUnits() end)
  if ok and type(units) == "table" then
    for _, u in ipairs(units) do
      local okN, n = pcall(function() return u and u.GetName and u:GetName() end)
      if okN and n then
        RD._TrackedSamUnitToZone[n] = zoneRef
      end
    end
  end
end

function RD.WipeZoneDefenses(z)
  unindexSamGroup(z.samGroup, z)
  if z.samGroup then
    local oldGrp = z.samGroup
    z.samGroup = nil
    SCHEDULER:New(nil, function()
      pcall(function() if oldGrp.IsAlive and oldGrp:IsAlive() then oldGrp:Destroy() end end)
    end, {}, 0.1)
  end
  z.samLevel = 0
  z.samInitialUnits = nil
  z.samDamaged = false

  for _, st in pairs(z.baseStatics or {}) do
    pcall(function() st:Destroy() end)
  end
  z.baseStatics = {}

  for _, st in pairs(z.upgradeStatics or {}) do
    local okN, n = pcall(function() return st and st.GetName and st:GetName() end)
    if okN and n then RD._TrackedFobUpgToZone[n] = nil end
    pcall(function() st:Destroy() end)
  end
  z.upgradeStatics = {}
  z.upgradeLevel = 0

  for _, st in pairs(z.cityUpgrades or {}) do
    local okN, n = pcall(function() return st and st.GetName and st:GetName() end)
    if okN and n then RD._TrackedCityUpgToZone[n] = nil end
    pcall(function() st:Destroy() end)
  end
  z.cityUpgrades = {}

  for _, c in ipairs(z.boundCities or {}) do
    for _, st in pairs(c.cityUpgrades or {}) do
      local okN, n = pcall(function() return st and st.GetName and st:GetName() end)
      if okN and n then RD._TrackedCityUpgToZone[n] = nil end
      pcall(function() st:Destroy() end)
    end
    c.cityUpgrades = {}
  end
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
    unindexSamGroup(z.samGroup, z)
    pcall(function() if z.samGroup:IsAlive() then z.samGroup:Destroy() end end)
    z.samGroup = nil
  end

  local spawnCoord = RD.FindSafeSAMCoord(z)
  local alias = string.format("SAM_%s_%s_L%d_E%d", sideName(z.owner), z.name, level, z.epoch or 0)
  local grp = SPAWN:NewWithAlias(tpl, alias):SpawnFromCoordinate(spawnCoord)
  if grp then
    z.samGroup = grp
    z.samLevel = level
    local nUnits = RD.CountAliveSamUnits(grp)
    z.samInitialUnits = (nUnits > 0) and nUnits or 1
    z.samDamaged = false
    indexSamGroup(grp, z)
    logInfo("Deployed %s at %s (%s, units=%d)", SAM_LABELS[level] or ("L" .. level), z.name, sideName(z.owner), z.samInitialUnits)
    return true
  end
  return false
end

local BASE_STATICS_BY_HOP = {
  [0] = { BASEPAD_1 = true, BASEPAD_2 = true, BASEPAD_3 = true, BASEWAREHOUSE = true, BASECOMMS = true, BASEBARRACKS = true },
  [1] = { BASEPAD_1 = true, BASEPAD_2 = true, BASEPAD_3 = true, BASEWAREHOUSE = true, BASECOMMS = true },
  [2] = { BASEWAREHOUSE = true },
}

local BASEPAD_INDEX = { BASEPAD_1 = 1, BASEPAD_2 = 2, BASEPAD_3 = 3 }
local BASEPAD_OFFSETS = {
  BASEPAD_1 = { dist = 95, hdg = 60  },
  BASEPAD_2 = { dist = 95, hdg = 180 },
  BASEPAD_3 = { dist = 95, hdg = 300 },
}

local function isClearOfExistingStatics(z, cand, minSepM)
  for _, st in pairs(z.baseStatics or {}) do
    if st and st.IsAlive and st:IsAlive() then
      local c = st.GetCoordinate and st:GetCoordinate()
      if c and cand:Get2DDistance(c) < minSepM then
        return false
      end
    end
  end
  return true
end

local function findSafeBaseStaticCoord(z, key)
  local off = BASEPAD_OFFSETS[key]
    or (RD.CONFIG.BASE_STATIC_OFFSETS and RD.CONFIG.BASE_STATIC_OFFSETS[key])
    or { dist = 80, hdg = 0 }
  local cand0 = z.coord:Translate(off.dist, off.hdg)
  local minSep = BASEPAD_INDEX[key] and 65 or 40
  if isSafeSAMSite(cand0, true, 30) and isClearOfExistingStatics(z, cand0, minSep) then
    return cand0
  end
  local radii = BASEPAD_INDEX[key] and { 95, 145, 210, 300, 420, 550 } or { 65, 95, 130, 175, 250 }
  for _, dist in ipairs(radii) do
    for deg = 0, 315, 45 do
      local c = z.coord:Translate(dist, (off.hdg + deg) % 360)
      if isSafeSAMSite(c, true, 30) and isClearOfExistingStatics(z, c, minSep) then
        return c
      end
    end
  end
  return cand0
end

local function populateDynamicFARPStock(alias)
  if not (Airbase and Airbase.getByName and alias) then return false end
  local ab = Airbase.getByName(alias)
  local wh = ab and ab.getWarehouse and ab:getWarehouse()
  if not wh then return false end
  local stockCfg = RD.CONFIG.DYNAMIC_FARP_HELO_STOCK or { ["UH-60L"] = 4, ["UH-60L_DAP"] = 4 }
  for itemType, count in pairs(stockCfg) do
    if type(count) == "number" and count > 0 then
      pcall(function() wh:setItem(itemType, count) end)
    end
  end
  return true
end

local function spawnDynamicFARP(tplName, countryId, coord, headingDeg, alias, callsignId)
  local tplEntry = _DATABASE and _DATABASE.Templates and _DATABASE.Templates.Statics and _DATABASE.Templates.Statics[tplName]
  local srcUnit = tplEntry and tplEntry.UnitTemplate
  if not (srcUnit and coord) then return nil end
  local u = {}
  for k, v in pairs(srcUnit) do
    u[k] = v
  end
  u.x = coord.x
  u.y = coord.z
  u.alt = coord.y
  u.heading = math.rad(headingDeg or 0)
  u.unitId = nil
  u.name = alias
  u.heliport_callsign_id = callsignId or 1
  u.heliport_frequency = 127.5
  u.heliport_modulation = 0
  u.dynamicSpawn = true
  u.allowHotStart = true
  local grp = {
    name = alias,
    x = u.x,
    y = u.y,
    visible = true,
    hidden = false,
    units = { [1] = u },
  }
  local spawned = coalition.addGroup(countryId, -1, grp)
  if not spawned then return nil end
  if not populateDynamicFARPStock(alias) and SCHEDULER then
    SCHEDULER:New(nil, function() populateDynamicFARPStock(alias) end, {}, 0.5)
  end
  local st = _DATABASE and _DATABASE.AddStatic and _DATABASE:AddStatic(alias) or nil
  return st or STATIC:FindByName(alias, false)
end

function RD.SyncZoneBaseStatics(z)
  if not z or not z.coord then return end
  z.baseStatics = z.baseStatics or {}
  if z.owner ~= coalition.side.BLUE and z.owner ~= coalition.side.RED then
    for k, st in pairs(z.baseStatics) do
      pcall(function() st:Destroy() end)
      z.baseStatics[k] = nil
    end
    z.basePadCoord = nil
    z.basePadCoords = nil
    return
  end

  local hopBucket = math.min(2, math.max(0, z.hop or 2))
  local desired = BASE_STATICS_BY_HOP[hopBucket]
  local sideCfg = RD.CONFIG.DEF[z.owner]
  if not sideCfg then return end

  for k, st in pairs(z.baseStatics) do
    local alive = st and st.IsAlive and st:IsAlive()
    if not desired[k] or not alive then
      if alive then pcall(function() st:Destroy() end) end
      z.baseStatics[k] = nil
    end
  end

  z.basePadCoords = {}
  for k, _ in pairs(desired) do
    local padIdx = BASEPAD_INDEX[k]
    -- Skip spawning extra BASEPADs on AIRBASE/FARP zones (they already have native runways/FARP pads)
    if padIdx and (z.kind == "AIRBASE" or z.kind == "FARP") then
      -- no-op
    else
      local tplKey = padIdx and "BASEPAD" or k
      if not z.baseStatics[k] then
        local tpl = RD.Templates.baseStatics and RD.Templates.baseStatics[tplKey]
        if tpl then
          local pos = findSafeBaseStaticCoord(z, k)
          local alias = string.format("%s_E%d_%s", z.name, z.epoch or 0, k)
          local okSpawn, st
          if padIdx then
            okSpawn, st = pcall(spawnDynamicFARP, tpl, sideCfg.country, pos, 0, alias, padIdx)
          else
            local sp = SPAWNSTATIC:NewFromStatic(tpl, sideCfg.country)
            sp.CoalitionID = z.owner
            okSpawn, st = pcall(function() return sp:SpawnFromCoordinate(pos, 0, alias) end)
          end
          if okSpawn and st then
            z.baseStatics[k] = st
            if padIdx then
              table.insert(z.basePadCoords, pos)
              z.basePadCoord = z.basePadCoord or pos
              logInfo("Spawned %s at %s (%.0f, %.0f)", tostring(k), tostring(z.name), pos.x, pos.z)
            end
          else
            logWarn("SyncZoneBaseStatics failed for %s (%s): %s", tostring(z.name), tostring(k), tostring(st))
          end
        end
      elseif padIdx and z.baseStatics[k] and z.baseStatics[k].GetCoordinate then
        local c = z.baseStatics[k]:GetCoordinate()
        if c then
          table.insert(z.basePadCoords, c)
          z.basePadCoord = z.basePadCoord or c
        end
      end
    end
  end
  if #z.basePadCoords == 0 then
    z.basePadCoord = nil
  end
end

function RD.DeployFOBUpgrade(z, level)
  if not z then return false end
  if z.owner ~= coalition.side.BLUE and z.owner ~= coalition.side.RED then return false end
  if level < 1 or level > (RD.CONFIG.UPGRADE_MAX or 3) then return false end
  local tpl = RD.Templates.fobUpgrades[level]
  if not tpl then
    logWarn("No UPGRADE %d static template resolved for %s", level, z.name)
    return false
  end

  local sideCfg = RD.CONFIG.DEF[z.owner]
  local off = RD.CONFIG.FOB_UPGRADE_OFFSETS[level] or { dist = 110, hdg = (level * 90) % 360 }
  local pos = z.coord:Translate(off.dist, off.hdg)
  if not isSafeSAMSite(pos, true, 30) then
    pos = findSafeBaseStaticCoord(z, "UPG_" .. level)
  end
  local alias = string.format("%s_E%d_UPG%d", z.name, z.epoch or 0, level)
  local sp = SPAWNSTATIC:NewFromStatic(tpl, sideCfg.country)
  sp.CoalitionID = z.owner
  local okSpawn, st = pcall(function() return sp:SpawnFromCoordinate(pos, 0, alias) end)
  if not okSpawn then
    logWarn("DeployFOBUpgrade(%s, L%d) spawn error: %s", z.name, level, tostring(st))
    st = nil
  end
  if st then
    z.upgradeStatics = z.upgradeStatics or {}
    z.upgradeStatics[level] = st
    z.upgradeLevel = math.max(z.upgradeLevel or 0, level)
    RD._TrackedFobUpgToZone[alias] = { zone = z, level = level }
    logInfo("Built UPGRADE %d at %s (%s)", level, z.name, sideName(z.owner))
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

local function findSafeCityUpgradeCoord(baseCoord, slot)
  local startDeg = ((slot - 1) * 90) % 360
  local rings = RD.CONFIG.CITY_UPGRADE_RINGS_M or { 200, 350, 500 }
  for _, strict in ipairs({ true, false }) do
    for _, dist in ipairs(rings) do
      for step = 0, 11 do
        local deg = (startDeg + step * 30) % 360
        local cand = baseCoord:Translate(dist, deg)
        if isSafeSAMSite(cand, strict, 45) then
          return cand
        end
      end
    end
  end
  return baseCoord:Translate(200, startDeg)
end

function RD.DeployCityUpgrade(z, slot, cityName)
  if z.owner ~= coalition.side.BLUE and z.owner ~= coalition.side.RED then return false end
  local tpl = RD.Templates.cityUpgrades[slot]
  if not tpl then
    logWarn("No CITYUPGRADE%d static template resolved for %s", slot, z.name)
    return false
  end

  local targetCity = nil
  for _, c in ipairs(z.boundCities or {}) do
    if (not cityName or c.name == cityName) and not (c.cityUpgrades and c.cityUpgrades[slot]) then
      targetCity = c
      break
    end
  end
  if not targetCity and z.kind ~= "CITY" then
    return false
  end

  local spawnBase = targetCity and targetCity.coord or z.coord
  local labelName = targetCity and targetCity.name or z.name
  local sideCfg = RD.CONFIG.DEF[z.owner]
  local pos = findSafeCityUpgradeCoord(spawnBase, slot)
  local alias = string.format("%s_E%d_CUPG%d", labelName, z.epoch or 0, slot)
  local sp = SPAWNSTATIC:NewFromStatic(tpl, sideCfg.country)
  sp.CoalitionID = z.owner
  local st = sp:SpawnFromCoordinate(pos, 0, alias)
  if st then
    if targetCity then
      targetCity.cityUpgrades = targetCity.cityUpgrades or {}
      targetCity.cityUpgrades[slot] = st
    else
      z.cityUpgrades = z.cityUpgrades or {}
      z.cityUpgrades[slot] = st
    end
    RD._TrackedCityUpgToZone[alias] = { zone = z, city = targetCity, slot = slot }
    logInfo("Built CITYUPGRADE%d (%s) at %s (parent=%s, %s)", slot, CITY_UPGRADE_NAMES[slot] or "?", labelName, z.name, sideName(z.owner))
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
  if RD.Radio and RD.Radio.OnCampaignEvent then
    local ok, err = pcall(RD.Radio.OnCampaignEvent, evName, zone, extra)
    if not ok then
      logWarn("RD.Radio.OnCampaignEvent(%s) error: %s", tostring(evName), tostring(err))
    end
  end
  if evName == "TIC_RESOLVED" and RD.RestartDraining and RD.CheckSessionRestart then
    TIMER:New(function() pcall(RD.CheckSessionRestart) end):Start(2)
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

      if z.upgradeStatics then
        local maxAlive = 0
        for lvl = 1, (RD.CONFIG.UPGRADE_MAX or 3) do
          local st = z.upgradeStatics[lvl]
          if st then
            if st.IsAlive and st:IsAlive() then
              if lvl > maxAlive then maxAlive = lvl end
              counts[z.owner][lvl] = (counts[z.owner][lvl] or 0) + 1
            else
              logInfo("UPGRADE %d destroyed at %s!", lvl, z.name)
              local deadName = st.GetName and st:GetName()
              if deadName and RD._TrackedFobUpgToZone then RD._TrackedFobUpgToZone[deadName] = nil end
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
            local deadName = st and st.GetName and st:GetName()
            if deadName and RD._TrackedCityUpgToZone then RD._TrackedCityUpgToZone[deadName] = nil end
            z.cityUpgrades[slot] = nil
          end
        end
      end

      for _, c in ipairs(z.boundCities or {}) do
        for slot, st in pairs(c.cityUpgrades or {}) do
          if st and st.IsAlive and st:IsAlive() then
            counts[z.owner][slot] = (counts[z.owner][slot] or 0) + 1
          else
            logInfo("CITYUPGRADE%d (%s) destroyed at %s (parent=%s)!", slot, CITY_UPGRADE_NAMES[slot] or "?", c.name, z.name)
            local deadName = st and st.GetName and st:GetName()
            if deadName and RD._TrackedCityUpgToZone then RD._TrackedCityUpgToZone[deadName] = nil end
            c.cityUpgrades[slot] = nil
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
      attackDiscount = math.min(2500, c[2] * 500),
      ticBonus       = math.min(0.10, c[2] * 0.02),
      samCostMult    = math.max(0.60, 1 - c[3] * 0.10),
      poolCapBonus   = math.min(25000, c[1] * 5000),
      extraAttacks   = ((c[2] >= 3) and 1 or 0) + desperateBonus,
      incomeMult     = incomeMult,
      ownedCount     = owned[sideId],
    }
  end
end

function RD.EnsureZoneBrigade(z)
  if not z or z.brigade then return z and z.brigade end
  if z.owner ~= coalition.side.BLUE and z.owner ~= coalition.side.RED then return nil end
  if not z.warehouseStatic then return nil end

  local sideCfg = RD.CONFIG.DEF[z.owner]
  local kindDef = sideCfg and sideCfg[z.kind]
  if not kindDef or not kindDef.platoons then return nil end

  local alias = z.name .. "_" .. (z.epoch or 1)
  local bAlias = (z.kind == "AIRBASE") and (alias .. "_BRG") or alias
  local B = BRIGADE:New(z.warehouseStatic:GetName(), bAlias)
  if not B then return nil end

  function B:onafterCaptured() end
  local restoredStock = z.savedStock
  for _, plDef in ipairs(kindDef.platoons) do
    local cnt = (restoredStock and restoredStock[plDef.template]) or plDef.count
    local pl = PLATOON:New(plDef.template, cnt, bAlias .. "_" .. plDef.template)
    pl:SetGrouping(plDef.grouping or 1)
    pl:SetAttribute(GROUP.Attribute.GROUND_TRUCK)
    pl:AddMissionCapability({ AUFTRAG.Type.ONGUARD, AUFTRAG.Type.ARMOREDGUARD, AUFTRAG.Type.PATROLZONE, AUFTRAG.Type.CAPTUREZONE }, 100)
    B:AddPlatoon(pl)
  end
  if B.SetStatusUpdate then
    local isRear = ((z.hop or 99) >= RD.CONFIG.REAR_HOP_THRESHOLD)
    B:SetStatusUpdate(isRear and RD.CONFIG.LEGION_REAR_SEC or RD.CONFIG.LEGION_FRONT_SEC)
  end
  local chief = RD.Chiefs[z.owner]
  if chief then chief:AddLegion(B) end
  B:Start()
  z.brigade = B
  if z.kind ~= "AIRBASE" then
    z.legion = B
  end
  return B
end

function RD.RetireRearBrigade(z)
  if not z or not z.brigade then return end
  if (z.hop or 0) < (RD.CONFIG.REAR_HOP_THRESHOLD or 2) then return end
  if z.state ~= "IDLE" or #(z.convoyMissions or {}) > 0 then return end
  for _, sm in ipairs(RD.SupplyMissions or {}) do
    if sm.from == z.name and sm.transport == "CONVOY" and (sm.status == "IN_TRANSIT" or sm.status == "UNLOADING") then
      return
    end
  end

  z.savedStock = z.savedStock or {}
  if z.brigade.cohorts then
    for _, cohort in ipairs(z.brigade.cohorts) do
      if type(cohort.templatename) == "string" then
        z.savedStock[cohort.templatename] = cohort.Ngroups or 0
      end
    end
  end

  local oldB = z.brigade
  local chief = RD.Chiefs[z.owner]
  if chief then pcall(function() chief:RemoveLegion(oldB) end) end
  pcall(function() oldB:Stop() end)
  z.brigade = nil
  if z.kind ~= "AIRBASE" and z.legion == oldB then
    z.legion = nil
  end
end

-- ----------------------------------------------------------------------------
-- Visible Parked Squadron Statics on Airbases (Client-Safe & AIRWING-Synced)
-- ----------------------------------------------------------------------------
RD._TrackedParkedStaticToEntry = RD._TrackedParkedStaticToEntry or {}
RD._ParkedStaticSeq = RD._ParkedStaticSeq or 0

function RD.GetClientReservedSpots()
  if RD._ClientReservedSpots then return RD._ClientReservedSpots end
  local coords = {}
  local parkingByAirdrome = {}
  if env and env.mission and env.mission.coalition then
    for _, sideKey in ipairs({ "blue", "red", "neutrals" }) do
      local coa = env.mission.coalition[sideKey]
      if coa and coa.country then
        for _, ctry in ipairs(coa.country) do
          for _, catKey in ipairs({ "plane", "helicopter" }) do
            local cat = ctry[catKey]
            if cat and cat.group then
              for _, grp in ipairs(cat.group) do
                local wp1 = grp.route and grp.route.points and grp.route.points[1]
                local adId = wp1 and wp1.airdromeId
                for _, u in ipairs(grp.units or {}) do
                  local sk = type(u.skill) == "string" and u.skill:lower() or ""
                  if sk == "client" or sk == "player" then
                    if u.x and u.y then
                      table.insert(coords, { x = u.x, z = u.y })
                    end
                    if adId and (u.parking or u.parking_id) then
                      parkingByAirdrome[adId] = parkingByAirdrome[adId] or {}
                      if u.parking then parkingByAirdrome[adId][tostring(u.parking)] = true end
                      if u.parking_id then parkingByAirdrome[adId][tostring(u.parking_id)] = true end
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
  end
  RD._ClientReservedSpots = { coords = coords, parkingByAirdrome = parkingByAirdrome }
  return RD._ClientReservedSpots
end

local function getTemplateAircraftMeta(tplName)
  local dbEntry = _DATABASE and _DATABASE.Templates and _DATABASE.Templates.Groups and _DATABASE.Templates.Groups[tplName]
  if not dbEntry then return nil end
  local tpl = dbEntry.Template or dbEntry
  local u1 = tpl.units and tpl.units[1]
  if not (u1 and u1.type) then return nil end
  local isHelo = (dbEntry.Category == Group.Category.HELICOPTER)
    or (tpl.category == Group.Category.HELICOPTER)
    or (tostring(tplName):upper():find("HELO") ~= nil)
  return {
    unitType = u1.type,
    liveryId = u1.livery_id,
    category = isHelo and "Helicopters" or "Planes",
    isHelo   = isHelo,
  }
end

local function countZoneParkedStatics(z)
  local total = 0
  for _, list in pairs(z.parkedStatics or {}) do
    total = total + #list
  end
  return total
end

local function isSpotUsedByParked(z, termId)
  if not termId then return false end
  for _, list in pairs(z.parkedStatics or {}) do
    for _, entry in ipairs(list) do
      if entry.termId == termId then return true end
    end
  end
  return false
end

local function getSafeParkingPool(z, isHelo)
  if not (z and z.airbase and z.airbase.GetFreeParkingSpotsTable) then return {} end
  local reserved = RD.GetClientReservedSpots()
  local bufSq = (RD.CONFIG.AIRBASE_PARKED_CLIENT_BUFFER_M or 45) ^ 2
  local adId = nil
  pcall(function() adId = z.airbase:GetID() end)
  local adReserved = adId and reserved.parkingByAirdrome[adId] or nil

  local termTypes = isHelo
    and { AIRBASE.TerminalType.HelicopterOnly, AIRBASE.TerminalType.OpenMedOrBig }
    or  { AIRBASE.TerminalType.OpenMedOrBig, AIRBASE.TerminalType.Shelter }

  local seen = {}
  local safe = {}
  for _, tt in ipairs(termTypes) do
    local ok, rawSpots = pcall(function() return z.airbase:GetFreeParkingSpotsTable(tt, false) end)
    if ok and type(rawSpots) == "table" then
      for _, spot in ipairs(rawSpots) do
        local tid = spot.TerminalID
        if tid and not seen[tid] and spot.Coordinate and not spot.TOAC and not isSpotUsedByParked(z, tid) then
          seen[tid] = true
          local blocked = false
          if adReserved and adReserved[tostring(tid)] then
            blocked = true
          else
            local c = spot.Coordinate
            for _, cc in ipairs(reserved.coords) do
              local dx = c.x - cc.x
              local dz = c.z - cc.z
              if (dx * dx + dz * dz) <= bufSq then
                blocked = true
                break
              end
            end
          end
          if not blocked then
            table.insert(safe, spot)
          end
        end
      end
    end
  end

  -- Sort furthest from runway first so parked statics stay on outer ramps while AI hot launches take runway-adjacent spots
  table.sort(safe, function(a, b)
    return (a.DistToRwy or 0) > (b.DistToRwy or 0)
  end)

  local reserveCount = RD.CONFIG.AIRBASE_PARKED_RESERVE_SPOTS or 4
  if #safe <= reserveCount then return {} end
  local usable = {}
  for i = 1, (#safe - reserveCount) do
    usable[i] = safe[i]
  end
  return usable
end

function RD.ClearAirbaseStatics(z)
  if not (z and z.parkedStatics) then return end
  for _, list in pairs(z.parkedStatics) do
    for _, entry in ipairs(list) do
      RD._TrackedParkedStaticToEntry[entry.name] = nil
      pcall(function()
        local stObj = StaticObject.getByName(entry.name)
        if stObj and stObj:isExist() then stObj:destroy() end
      end)
    end
  end
  z.parkedStatics = {}
end

function RD.SpawnOneParkedStatic(z, tplName)
  if not (RD.CONFIG.AIRBASE_PARKED_STATICS_ENABLED and z and z.kind == "AIRBASE" and z.airbase and tplName) then
    return false
  end
  local maxPerBase = RD.CONFIG.AIRBASE_PARKED_MAX_PER_BASE or 8
  if countZoneParkedStatics(z) >= maxPerBase then return false end

  -- Never display more parked statics than actual remaining squadron stock
  if z.legion and z.legion.cohorts then
    for _, cohort in ipairs(z.legion.cohorts) do
      if cohort.templatename == tplName then
        local curVis = (z.parkedStatics and z.parkedStatics[tplName]) and #z.parkedStatics[tplName] or 0
        if curVis >= (cohort.Ngroups or 0) then return false end
        break
      end
    end
  end

  local meta = getTemplateAircraftMeta(tplName)
  if not meta then return false end

  local spots = getSafeParkingPool(z, meta.isHelo)
  local spot = spots[1]
  if not (spot and spot.Coordinate) then return false end

  local sideCfg = RD.CONFIG.DEF[z.owner]
  local countryId = (sideCfg and sideCfg.country) or (z.owner == coalition.side.BLUE and country.id.USA or country.id.RUSSIA)
  RD._ParkedStaticSeq = RD._ParkedStaticSeq + 1
  local stName = string.format("RD_PARK_%s_%d", z.name:gsub("[^%w]", "_"), RD._ParkedStaticSeq)
  local c = spot.Coordinate
  local staticData = {
    name      = stName,
    type      = meta.unitType,
    category  = meta.category,
    x         = c.x,
    y         = c.z,
    heading   = 0,
    livery_id = meta.liveryId,
    dead      = false,
  }
  local ok, stObj = pcall(function() return coalition.addStaticObject(countryId, staticData) end)
  if ok and stObj then
    z.parkedStatics = z.parkedStatics or {}
    z.parkedStatics[tplName] = z.parkedStatics[tplName] or {}
    table.insert(z.parkedStatics[tplName], { name = stName, termId = spot.TerminalID })
    RD._TrackedParkedStaticToEntry[stName] = { zone = z, tplName = tplName, termId = spot.TerminalID }
    return true
  end
  return false
end

function RD.DespawnOneParkedStatic(z, tplName)
  if not (z and z.parkedStatics and tplName) then return false end
  local list = z.parkedStatics[tplName]
  if not (list and #list > 0) then return false end
  local entry = table.remove(list)
  if entry and entry.name then
    RD._TrackedParkedStaticToEntry[entry.name] = nil
    pcall(function()
      local stObj = StaticObject.getByName(entry.name)
      if stObj and stObj:isExist() then stObj:destroy() end
    end)
    return true
  end
  return false
end

function RD.PopulateAirbaseStatics(z, L, sideId)
  if not (RD.CONFIG.AIRBASE_PARKED_STATICS_ENABLED and z and z.kind == "AIRBASE" and L and L.cohorts) then
    return 0
  end
  RD.ClearAirbaseStatics(z)
  local maxPerBase = RD.CONFIG.AIRBASE_PARKED_MAX_PER_BASE or 8
  local spawned = 0
  local progress = true
  -- Round-robin across all squadrons at the airbase so every role is visible on the tarmac
  while spawned < maxPerBase and progress do
    progress = false
    for _, cohort in ipairs(L.cohorts) do
      if spawned >= maxPerBase then break end
      local tplName = cohort.templatename
      local isSupportAir = (cohort.attribute == GROUP.Attribute.AIR_AWACS or cohort.attribute == GROUP.Attribute.AIR_TANKER)
      if tplName and (cohort.Ngroups or 0) > 0 and not isSupportAir then
        if RD.SpawnOneParkedStatic(z, tplName) then
          spawned = spawned + 1
          progress = true
        end
      end
    end
  end
  logInfo("Airbase parked statics populated at %s (%s): %d/%d visible (Client slots excluded, %d AI launch spots reserved)",
    z.name, sideName(sideId or z.owner), spawned, maxPerBase, RD.CONFIG.AIRBASE_PARKED_RESERVE_SPOTS or 4)
  return spawned
end

function RD.HandOverZone(z, newSide, restoredStock)
  -- Wipe all SAMs and FOB upgrades whenever ownership changes/initializes
  RD.WipeZoneDefenses(z)

  -- [RD] stop any active RAAS battle loop / marks tied to this zone; otherwise the 8s
  -- stepRAAS timer keeps running if the zone left the battle through another path.
  if RD.StopTICRAASBattle then pcall(RD.StopTICRAASBattle, z) end
  if RD.ClearTICRAASMarks then pcall(RD.ClearTICRAASMarks, z) end

  if z.kind == "CITY" then
    z.owner = newSide
    z.epoch = (z.epoch or 0) + 1
    z._initializedHandover = true
    syncOpsZoneTimer(z.ops, newSide)
    if RD.SyncZoneBaseStatics then
      RD.SyncZoneBaseStatics(z)
    end
    if RD.CTLD and RD.CTLD.SyncZoneOwner then
      RD.CTLD.SyncZoneOwner(z, newSide)
    end
    return
  end

  -- Clear any lingering TIC formations tied to this zone
  if z._ticSupportTimer then
    pcall(function() z._ticSupportTimer:Stop() end)
    z._ticSupportTimer = nil
  end
  if GLSCO and GLSCO.battle then
    for _, f in ipairs(z.ticFormations or {}) do
      pcall(function() GLSCO.battle:RemoveFormation(f) end)
    end
    z.ticFormations = nil
    if z.ticFormation then
      pcall(function() GLSCO.battle:RemoveFormation(z.ticFormation) end)
      z.ticFormation = nil
    end
    for _, f in ipairs(z.defFormations or {}) do
      pcall(function() GLSCO.battle:RemoveFormation(f) end)
    end
    z.defFormations = nil
    if z.defFormation then
      pcall(function() GLSCO.battle:RemoveFormation(z.defFormation) end)
      z.defFormation = nil
    end
  end

  -- Cancel active missions from old legion
  for _, m in ipairs(z.activeMissions or {}) do
    pcall(function() if m.Cancel then m:Cancel() end end)
  end
  z.activeMissions = {}

  -- Release any outgoing attack/convoy/build-queue state if this zone was mid-offensive
  if z.convoyMissions then
    for _, cm in ipairs(z.convoyMissions) do
      -- [RD] helo mission handles only expose Cancel(); never call GetOpsGroups unguarded
      -- in the same pcall or Cancel is skipped when the method is missing.
      pcall(function()
        if cm.GetOpsGroups then
          for _, og in ipairs(cm:GetOpsGroups() or {}) do
            if og.GetGroup and og:GetGroup() then og:GetGroup():Destroy() end
          end
        end
      end)
      pcall(function() if cm.Cancel then cm:Cancel() end end)
    end
  end

  -- [RD] destroy staged assault groups (ARMYGROUP + spawned IFT) if the base falls before the assault
  if z.heloStagedGroups then
    for _, sg in ipairs(z.heloStagedGroups) do
      pcall(function() if sg.ag and sg.ag.Stop then sg.ag:Stop() end end)
      pcall(function() if sg.grp and sg.grp.IsAlive and sg.grp:IsAlive() then sg.grp:Destroy() end end)
    end
    z.heloStagedGroups = {}
  end
  if z.targetName and RD.Zones and RD.Zones[z.targetName] then
    local oldTgt = RD.Zones[z.targetName]
    if oldTgt.attackerName == z.name then
      oldTgt.attackerName = nil
      if oldTgt.state == "THREATENED" then
        oldTgt.state = "IDLE"
      end
    end
  end
  z.targetName      = nil
  z.convoyMissions  = {}
  z.convoysProduced = 0
  z.convoysArrived  = 0
  z.convoysLost     = 0
  z.buildProgress   = 0
  z.buildQueue      = nil
  z.savedStock      = restoredStock or nil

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

  -- Clear dead wrecks/carcasses and previous owner's stuck ground aircraft on airbase capture
  local prevOwner = z.owner
  if z.kind == "AIRBASE" and z.coord and prevOwner ~= newSide and (prevOwner == coalition.side.BLUE or prevOwner == coalition.side.RED) then
    local cleanCoord = z.coord
    local cleanRad = RD.CONFIG.AIRBASE_RADIUS_M or 4000
    local function sweepCapturedAirbase()
      pcall(function()
        local vol = {
          id = world.VolumeType.SPHERE,
          params = { point = cleanCoord:GetVec3(), radius = cleanRad },
        }
        if world.removeJunk then
          world.removeJunk(vol)
        end
        local groupsToDestroy = {}
        world.searchObjects(Object.Category.UNIT, vol, function(obj)
          if obj and obj:isExist() and obj:getCoalition() == prevOwner and not obj:inAir() then
            local desc = obj:getDesc()
            local cat = desc and desc.category
            if cat == Unit.Category.AIRPLANE or cat == Unit.Category.HELICOPTER then
              if not (obj.getPlayerName and obj:getPlayerName()) then
                local grp = obj:getGroup()
                if grp and grp:isExist() then
                  groupsToDestroy[grp:getName()] = grp
                end
              end
            end
          end
          return true
        end)
        for _, grp in pairs(groupsToDestroy) do
          pcall(function() grp:destroy() end)
        end
      end)
    end
    SCHEDULER:New(nil, sweepCapturedAirbase, {}, 0.1)
    SCHEDULER:New(nil, sweepCapturedAirbase, {}, 15)
    -- [RD] drop the previous owner's ops suspension before scheduling the post-capture one
    z.airOpsSuspendedUntil = nil
    z._suspendAfterHandoverSec = RD.CONFIG.AIRBASE_CAPTURE_SUSPEND_SEC or 600
  end

  z.epoch = (z.epoch or 0) + 1
  z.owner = newSide
  z._initializedHandover = true
  syncOpsZoneTimer(z.ops, newSide)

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
  local spawnCoord = ((z.kind == "FARP" and z.farpStaticTemplate) or (z.kind == "FOB" and RD.Templates.fobBase)) and z.coord or z.warehouseCoord
  local staticSuffix = (z.kind == "FARP" and z.farpStaticTemplate) and "_FARP"
                       or ((z.kind == "FOB" and RD.Templates.fobBase) and "_FOB" or "_WH")
  if z.kind == "FARP" and z.farpStaticTemplate then
    z.warehouseStatic = spawnDynamicFARP(whTpl, sideCfg.country, spawnCoord, 0, alias .. staticSuffix, 1)
  else
    local sp = SPAWNSTATIC:NewFromStatic(whTpl, sideCfg.country)
    sp.CoalitionID = newSide
    z.warehouseStatic = sp:SpawnFromCoordinate(spawnCoord, 0, alias .. staticSuffix)
  end

  if not z.warehouseStatic then
    logWarn("Failed to spawn warehouse/FARP static for %s", z.name)
    return
  end

  if z.kind == "AIRBASE" then
    -- Clear previous coalition's parked squadron statics before rebuilding AIRWING
    if RD.ClearAirbaseStatics then
      RD.ClearAirbaseStatics(z)
    end

    local L = AIRWING:New(z.warehouseStatic:GetName(), alias)
    if not L then
      logWarn("Failed to create AIRWING for %s", z.name)
      return
    end
    function L:onafterCaptured() end

    -- WS3: Explicit airbase binding verification, takeoff/despawn defaults, and per-airbase launch throttle
    if z.airbase then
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
        local onMission = 0
        if self.cohorts and self.CountAssetsOnMission then
          for _, coh in ipairs(self.cohorts) do
            if coh.attribute ~= GROUP.Attribute.AIR_AWACS and coh.attribute ~= GROUP.Attribute.AIR_TANKER then
              onMission = onMission + (self:CountAssetsOnMission(nil, coh) or 0)
            end
          end
        elseif self.CountAssetsOnMission then
          onMission = self:CountAssetsOnMission() or 0
        end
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
    local baseSquadrons = (RD.CONFIG.AIRBASE_SQUADRONS and RD.CONFIG.AIRBASE_SQUADRONS[z.name])
                          or (kindDef and kindDef.squadrons)
    local roleTemplateMap = {
      CAP           = (RD.Templates.cap and RD.Templates.cap[newSide]) or sideCfg.capTemplate,
      HELO          = (RD.Templates.helo and RD.Templates.helo[newSide]) or sideCfg.heloTemplate,
      SEAD          = (RD.Templates.sead and RD.Templates.sead[newSide]) or (newSide == coalition.side.BLUE and "B // SEAD" or "R // SEAD"),
      STRIKE        = (RD.Templates.strike and RD.Templates.strike[newSide]) or (newSide == coalition.side.BLUE and "B // STRIKE" or "R // STRIKE"),
      CAS           = (RD.Templates.cas and RD.Templates.cas[newSide]) or (newSide == coalition.side.BLUE and "B // CAS" or "R // CAS"),
      AWACS         = RD.Templates.awacs and RD.Templates.awacs[newSide],
      TANKER_BASKET = RD.Templates.tankerBasket,
      TANKER_BOOM   = RD.Templates.tankerBoom,
    }
    if baseSquadrons then
      for _, sqDef in ipairs(baseSquadrons) do
        local tplName = sqDef.template or roleTemplateMap[sqDef.role or "CAP"]
        if tplName and _DATABASE and _DATABASE.Templates and _DATABASE.Templates.Groups and _DATABASE.Templates.Groups[tplName] then
          local cnt = (restoredStock and restoredStock[tplName]) or sqDef.count
          local sq = SQUADRON:New(tplName, cnt, alias .. "_" .. tplName)
          sq:SetGrouping(sqDef.grouping or 1)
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
            L:NewPayload(tplName, -1, { AUFTRAG.Type.TROOPTRANSPORT }, 100)
          elseif sqDef.role == "SEAD" then
            sq:SetAttribute(GROUP.Attribute.AIR_ATTACK)
            sq:AddMissionCapability({ AUFTRAG.Type.SEAD }, 100)
            L:AddSquadron(sq)
            L:NewPayload(tplName, -1, { AUFTRAG.Type.SEAD }, 100)
          elseif sqDef.role == "STRIKE" then
            sq:SetAttribute(GROUP.Attribute.AIR_ATTACK)
            sq:AddMissionCapability({ AUFTRAG.Type.STRIKE, AUFTRAG.Type.BOMBING }, 100)
            L:AddSquadron(sq)
            L:NewPayload(tplName, -1, { AUFTRAG.Type.STRIKE, AUFTRAG.Type.BOMBING }, 100)
          elseif sqDef.role == "CAS" then
            sq:SetAttribute(GROUP.Attribute.AIR_ATTACK)
            sq:AddMissionCapability({ AUFTRAG.Type.CAS, AUFTRAG.Type.CASENHANCED, AUFTRAG.Type.BAI }, 100)
            L:AddSquadron(sq)
            L:NewPayload(tplName, -1, { AUFTRAG.Type.CAS, AUFTRAG.Type.CASENHANCED, AUFTRAG.Type.BAI }, 100)
          elseif sqDef.role == "AWACS" then
            sq:SetAttribute(GROUP.Attribute.AIR_AWACS)
            sq:AddMissionCapability({ AUFTRAG.Type.AWACS }, 100)
            sq._rdSupportRole = "AWACS"
            L:AddSquadron(sq)
          elseif sqDef.role == "TANKER_BASKET" or sqDef.role == "TANKER_BOOM" then
            sq:SetAttribute(GROUP.Attribute.AIR_TANKER)
            sq:AddMissionCapability({ AUFTRAG.Type.TANKER }, 100)
            sq._rdSupportRole = sqDef.role
            L:AddSquadron(sq)
          else
            sq:SetAttribute(GROUP.Attribute.AIR_FIGHTER)
            sq:AddMissionCapability({ AUFTRAG.Type.CAP, AUFTRAG.Type.INTERCEPT }, 100)
            L:AddSquadron(sq)
            L:NewPayload(tplName, -1, { AUFTRAG.Type.CAP, AUFTRAG.Type.INTERCEPT }, 100)
          end
        end
      end
    end

    local chief = RD.Chiefs[newSide]
    if chief then
      chief:AddLegion(L)
      if z._suspendAfterHandoverSec and z._suspendAfterHandoverSec > 0 then
        local dur = z._suspendAfterHandoverSec
        z._suspendAfterHandoverSec = nil
        RD.SuspendAirbaseOps(z, dur, "post_capture_repair")
      end
    end
    L:Start()
    z.legion = L

    -- [RD] Support air (AWACS/Tanker) radio & TACAN on asset spawn: independent of parked statics.
    -- Previously nested inside the AIRBASE_PARKED_STATICS_ENABLED if (flag=false), so it never ran.
    local zoneRef = z
    local sideRef = newSide
    function L:OnAfterAssetSpawned(From, Event, To, group, asset, request)
      local cohort = asset and asset.cohort
      if RD.CONFIG.AIRBASE_PARKED_STATICS_ENABLED then
        local tpl = (asset and asset.templatename) or (cohort and cohort.templatename)
        if tpl and RD.DespawnOneParkedStatic then
          pcall(RD.DespawnOneParkedStatic, zoneRef, tpl)
        end
      end
      local sRole = cohort and cohort._rdSupportRole
      local radioCfg = sRole and RD.CONFIG.SUPPORT_RADIO_TACAN and RD.CONFIG.SUPPORT_RADIO_TACAN[sideRef] and RD.CONFIG.SUPPORT_RADIO_TACAN[sideRef][sRole]
      if group and radioCfg then
        pcall(function()
          if radioCfg.freq then group:CommandSetFrequency(radioCfg.freq, radioCfg.mod or 0) end
          if radioCfg.tacan and group.GetBeacon then
            local beacon = group:GetBeacon()
            if beacon and beacon.ActivateTACAN then
              beacon:ActivateTACAN(radioCfg.tacan, radioCfg.mode or "Y", radioCfg.call or "TKR", true)
            end
          end
        end)
      end
    end
    function L:OnAfterLegionAssetReturned(From, Event, To, Cohort, Asset)
      if not RD.CONFIG.AIRBASE_PARKED_STATICS_ENABLED then return end
      local tpl = (Cohort and Cohort.templatename) or (Asset and Asset.templatename)
      if tpl and RD.SpawnOneParkedStatic then
        pcall(RD.SpawnOneParkedStatic, zoneRef, tpl)
      end
    end
    if RD.CONFIG.AIRBASE_PARKED_STATICS_ENABLED and RD.PopulateAirbaseStatics then
      -- Populate visible parked squadron statics (strictly excluding Client/Player slots & reserving AI launch pads)
      pcall(RD.PopulateAirbaseStatics, z, L, newSide)
    end
  end

  -- Sync hop-based base statics (BASEPAD FARP on CITY/FOB + BASEWAREHOUSE/COMMS/BARRACKS)
  if RD.SyncZoneBaseStatics then
    RD.SyncZoneBaseStatics(z)
  end

  -- Lazy ground BRIGADE: only instantiate active MOOSE BRIGADE/WAREHOUSE near the front (hop <= 1)
  if (z.hop or 99) < (RD.CONFIG.REAR_HOP_THRESHOLD or 2) then
    RD.EnsureZoneBrigade(z)
  end

  if RD.CTLD and RD.CTLD.SyncZoneOwner then
    RD.CTLD.SyncZoneOwner(z, newSide)
  end

  logInfo("HandOverZone %s -> %s (epoch=%d, alias=%s, brigadeActive=%s)",
    z.name, sideName(newSide), z.epoch, alias, tostring(z.brigade ~= nil))
end

-- WS3: Periodic airbase taxi / parked-blocked congestion monitor (zero extra timers; also callable from EconomyTick)
RD._AirbaseGroundTracker = RD._AirbaseGroundTracker or {}
RD._AirbaseGroundCounts  = RD._AirbaseGroundCounts  or {}
RD._AirbaseBlockedCounts = RD._AirbaseBlockedCounts or {}
RD._AirbaseAlertTimes    = RD._AirbaseAlertTimes    or {}
RD._LastCongestionCheck  = RD._LastCongestionCheck  or 0

function RD.SuspendAirbaseOps(z, durationSec, reason)
  if not z or z.kind ~= "AIRBASE" or not z.legion then return end
  local now = timer.getTime()
  local dur = durationSec or RD.CONFIG.AIRBASE_SUSPEND_SEC or 900
  local wasSuspended = z.airOpsSuspendedUntil and z.airOpsSuspendedUntil > now
  z.airOpsSuspendedUntil = math.max(z.airOpsSuspendedUntil or 0, now + dur)
  if not wasSuspended then
    local chief = RD.Chiefs and RD.Chiefs[z.owner]
    if chief then
      pcall(function() chief:RemoveLegion(z.legion) end)
    end
    env.info(string.format('[RD] AIRBASE_OPS base="%s" action=SUSPENDED durationSec=%d reason=%s',
      tostring(z.name), dur, tostring(reason or "blocked")))
    logInfo("Airbase ops SUSPENDED at %s for %ds (%s) — shifting sorties to other airbases.",
      z.name, dur, tostring(reason or "blocked"))
  end
end

function RD.ResumeAirbaseOpsIfReady(z)
  if not z or z.kind ~= "AIRBASE" or not z.airOpsSuspendedUntil then return end
  local now = timer.getTime()
  if now < z.airOpsSuspendedUntil then return end
  z.airOpsSuspendedUntil = nil
  if z.legion and (z.owner == coalition.side.BLUE or z.owner == coalition.side.RED) then
    local chief = RD.Chiefs and RD.Chiefs[z.owner]
    if chief then
      pcall(function() chief:AddLegion(z.legion) end)
    end
    env.info(string.format('[RD] AIRBASE_OPS base="%s" action=RESUMED', tostring(z.name)))
    logInfo("Airbase ops RESUMED at %s.", z.name)
  end
end

function RD.CheckAirbaseCongestion()
  local now = timer.getTime()
  RD._LastCongestionCheck = now

  local radiusM     = RD.CONFIG.AIRBASE_CONGESTION_RADIUS_M or 2500
  local radiusSq    = radiusM * radiusM
  local maxTaxiSpd  = RD.CONFIG.AIRBASE_TAXI_MAX_SPEED_MPS or 15
  local blockedSec  = RD.CONFIG.AIRBASE_BLOCKED_SEC or 180
  local threshold   = RD.CONFIG.AIRBASE_BLOCKED_THRESHOLD or 2
  local alertCd     = RD.CONFIG.AIRBASE_ALERT_COOLDOWN_SEC or 180

  -- Collect active airbase coordinates once (sweep junk only on front/active/suspended bases)
  RD._JunkSweepCounter = (RD._JunkSweepCounter or 0) + 1
  local doRearSweep = (RD._JunkSweepCounter % 5) == 1
  local airbases = {}
  local groundCounts = {}
  local blockedCounts = {}
  for _, z in ipairs(RD.ZoneList or {}) do
    if z.kind == "AIRBASE" and z.airbase then
      local ok, pt = pcall(function() return z.airbase:GetCoordinate():GetVec3() end)
      if ok and pt then
        if world and world.removeJunk and (doRearSweep or (z.hop or 99) <= 1 or z.airOpsSuspendedUntil) then
          pcall(world.removeJunk, { id = world.VolumeType.SPHERE, params = { point = pt, radius = radiusM } })
        end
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
  local stuckGroupsToDespawn = {}
  local stuckByBase = {}
  local stuckDespawnSec = RD.CONFIG.AIRBASE_STUCK_DESPAWN_SEC or 240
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
                    if (now - tr.since) >= stuckDespawnSec then
                      stuckGroupsToDespawn[grp:getName()] = { grp = grp, base = bestName }
                      stuckByBase[bestName] = (stuckByBase[bestName] or 0) + 1
                    end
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

  -- Despawn AI aircraft stuck on ground >= AIRBASE_STUCK_DESPAWN_SEC
  for gName, info in pairs(stuckGroupsToDespawn) do
    pcall(function()
      if info.grp and info.grp:isExist() then
        info.grp:destroy()
      end
    end)
    logInfo("Despawned stuck ground aircraft %s at %s", tostring(gName), tostring(info.base))
  end

  RD._AirbaseGroundCounts = groundCounts
  RD._AirbaseBlockedCounts = blockedCounts

  local summary = {}
  for _, ab in ipairs(airbases) do
    local abName = ab.name
    local zObj = RD.Zones and RD.Zones[abName]
    if zObj then RD.ResumeAirbaseOpsIfReady(zObj) end
    local gCnt = groundCounts[abName] or 0
    local bCnt = blockedCounts[abName] or 0
    local alerted = false
    if bCnt > threshold or (stuckByBase[abName] or 0) > 0 then
      local lastAlert = RD._AirbaseAlertTimes[abName] or -alertCd
      if (now - lastAlert) >= alertCd then
        RD._AirbaseAlertTimes[abName] = now
        alerted = true
        env.info(string.format(
          '[RD] AIRBASE_ALERT base="%s" blockedCount=%d groundCount=%d threshold=%d blockedSec=%d reason=TAXI_OR_PARKED_BLOCKED',
          tostring(abName), bCnt, gCnt, threshold, blockedSec
        ))
      end
      if zObj then
        RD.SuspendAirbaseOps(zObj, RD.CONFIG.AIRBASE_SUSPEND_SEC or 900, "runway_or_taxi_blocked")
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
      maxSupply      = RD.CONFIG.MAX_SUPPLY or 20000,
      exportPoolMax  = RD.CONFIG.EXPORT_POOL_MAX or 60000,
      lastWebCmdId   = RD._LastWebCmdId or 0,
      exportPool     = {
        blue = RD.ExportPool[coalition.side.BLUE] or 0,
        red  = RD.ExportPool[coalition.side.RED] or 0,
      },
      supplyMissionsState = serializedSupplyMissions, -- persisted convoy state (etaTicks); TacMap telemetry uses data.supplyMissions
      zones          = {},
      raasBattles    = {},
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
      if type(z.savedStock) == "table" then
        for k, v in pairs(z.savedStock) do stock[k] = v end
      end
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

      local savedBoundCities = {}
      for _, c in ipairs(z.boundCities or {}) do
        local slots = {}
        for slot = 1, 4 do
          local st = c.cityUpgrades and c.cityUpgrades[slot]
          if st and st.IsAlive and st:IsAlive() then
            table.insert(slots, slot)
          end
        end
        savedBoundCities[c.name] = slots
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
          cityName       = z.activeBuild.cityName,
        }
      end

      local savedBuildQueue = {}
      for _, item in ipairs(z.buildQueue or {}) do
        table.insert(savedBuildQueue, {
          kind     = item.kind,
          level    = item.level,
          cost     = item.cost,
          cityName = item.cityName,
        })
      end

      data.zones[z.name] = {
        owner             = z.owner,
        kind              = z.kind,
        hop               = z.hop or 99,
        isolated          = z.isolated == true,
        mode              = z.mode,
        x                 = z.coord and math.floor(z.coord.x) or nil,
        z                 = z.coord and math.floor(z.coord.z) or nil,
        supply            = z.supply,
        state             = stableState,
        liveState         = z.state,
        targetName        = z.targetName,
        attackerName      = z.attackerName,
        epoch             = z.epoch,
        repairProgress    = z.repairProgress,
        cooldownRemaining = (stableState == "COOLDOWN" and z.cooldownRemaining == 0) and RD.CONFIG.COOLDOWN_TICKS or z.cooldownRemaining,
        samLevel          = (z.samLevel and z.samLevel > 0 and z.samGroup and z.samGroup:IsAlive()) and z.samLevel or 0,
        samDamaged        = z.samDamaged == true,
        samAliveUnits     = (z.samGroup and z.samGroup:IsAlive()) and RD.CountAliveSamUnits(z.samGroup) or 0,
        samInitialUnits   = z.samInitialUnits or 0,
        upgradeLevel      = z.upgradeLevel or 0,
        cityUpgrades      = builtCityUpgrades,
        boundCities       = savedBoundCities,
        neighbors         = z.neighbors or {},
        stock             = stock,
        -- WS4 v2 fields
        modeOverride      = z.modeOverride,
        lowSupply         = z.lowSupply == true,
        activeBuild       = savedActiveBuild,
        buildQueue        = savedBuildQueue,
      }
    end

    -- TacMap active RAAS 6-node battle chains (read-only telemetry)
    local activeRaas = {}
    for _, z in ipairs(RD.ZoneList) do
      if z._raasGrid and z._raasGrid.chain and #z._raasGrid.chain > 0 then
        local chainOut = {}
        for i, cell in ipairs(z._raasGrid.chain) do
          table.insert(chainOut, {
            idx       = i,
            lane      = cell.lane,
            owner     = cell.owner or coalition.side.NEUTRAL,
            contested = cell.contested == true,
            x         = cell.coord and math.floor(cell.coord.x) or nil,
            z         = cell.coord and math.floor(cell.coord.z) or nil,
          })
        end
        local tixOut = nil
        if z._raasGrid.tickets then
          tixOut = {
            blue  = z._raasGrid.tickets[coalition.side.BLUE] or 0,
            red   = z._raasGrid.tickets[coalition.side.RED] or 0,
            total = z._raasGrid.ticketsTotal or ((RD.CONFIG.RAAS_INITIAL_TICKETS or 200) * 2),
          }
        end
        table.insert(activeRaas, {
          target   = z.name,
          attacker = z.attackerName or "",
          defOwner = z.owner,
          tickets  = tixOut,
          chain    = chainOut,
        })
      end
    end
    data.raasBattles = activeRaas

    if RD.Carriers then
      local cOut = {}
      for sideId, cEntry in pairs(RD.Carriers) do
        local coord = cEntry.stationCoord
        if cEntry.group and cEntry.group:IsAlive() then
          coord = cEntry.group:GetCoordinate() or coord
        end
        if coord then
          cOut[sideName(sideId)] = { x = math.floor(coord.x), z = math.floor(coord.z) }
        end
      end
      data.carriers = cOut
    end

    if RD.CTLD and RD.CTLD.ExportState then
      data.ctld = RD.CTLD.ExportState()
    end

    -- TacMap live supply convoys & coalition units snapshot (read-only telemetry)
    local activeConvoys = {}
    for _, sm in ipairs(RD.SupplyMissions or {}) do
      if sm.status == "IN_TRANSIT" or sm.status == "UNLOADING" then
        table.insert(activeConvoys, {
          id        = sm.id,
          from      = sm.from,
          to        = sm.to,
          side      = sm.side,
          amount    = sm.amount,
          transport = sm.transport,
        })
      end
    end
    data.supplyMissions = activeConvoys

    local liveUnits = {}
    if RD.CONFIG.SAVE_LIVE_UNITS_SNAPSHOT ~= false and coalition and coalition.getGroups then
      local catMap = {
        [0] = "AIR",
        [1] = "HELI",
        [2] = "GROUND",
        [3] = "SHIP",
        [4] = "TRAIN",
      }
      for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
        local okGrps, grps = pcall(coalition.getGroups, sideId)
        if okGrps and type(grps) == "table" then
          for _, dcsGrp in ipairs(grps) do
            if dcsGrp and dcsGrp.isExist and dcsGrp:isExist() then
              local units = dcsGrp:getUnits()
              if units and #units > 0 then
                local lead = nil
                local aliveCount = 0
                for _, u in ipairs(units) do
                  if u and u.isExist and u:isExist() and u.getLife and u:getLife() >= 1 then
                    aliveCount = aliveCount + 1
                    if not lead then lead = u end
                  end
                end
                if lead and aliveCount > 0 then
                  local p = lead:getPoint()
                  if p then
                    local gName = dcsGrp:getName() or ""
                    local catId = dcsGrp.getCategory and dcsGrp:getCategory() or 2
                    local cat = catMap[catId] or "GROUND"
                    if gName:find("^SAM_") then cat = "SAM" end
                    table.insert(liveUnits, {
                      name      = gName,
                      side      = sideId,
                      category  = cat,
                      x         = math.floor(p.x),
                      z         = math.floor(p.z),
                      alt       = math.floor(p.y or 0),
                      unitCount = aliveCount,
                    })
                  end
                end
              end
            end
          end
        end
      end
    end
    data.units = liveUnits

    local encoded = JSON.encode(data, false)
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
  RD._PendingSaveReason = nil
  logInfo("State saved (%s) to %s", tostring(reason), path)
  return true
end

function RD.FlushPendingSave()
  if RD._PendingSaveReason then
    local reason = RD._PendingSaveReason
    RD._PendingSaveReason = nil
    return RD.SaveState(reason)
  end
  return false
end

function RD.RequestSave(reason)
  if not RD.PersistenceEnabled then return false end
  RD._PendingSaveReason = reason or RD._PendingSaveReason or "dirty"
  if RD._InEconomyTick then
    return true
  end
  if not RD._SaveDebounceScheduled then
    RD._SaveDebounceScheduled = true
    TIMER:New(function()
      RD._SaveDebounceScheduled = false
      if not RD._InEconomyTick then
        RD.FlushPendingSave()
      end
    end):Start(1.5)
  end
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

local function migrateSaveV2ToV3(decoded)
  decoded.zones = decoded.zones or {}
  decoded.supplyMissions = decoded.supplyMissions or {}
  local scale = 100
  local maxSup = RD.CONFIG.MAX_SUPPLY or 20000
  local lowThresh = RD.CONFIG.LOW_SUPPLY_ENTER_THRESHOLD or 2500

  if type(decoded.exportPool) == "table" then
    decoded.exportPool.blue = math.min(RD.CONFIG.EXPORT_POOL_MAX or 60000, (tonumber(decoded.exportPool.blue) or 0) * scale)
    decoded.exportPool.red  = math.min(RD.CONFIG.EXPORT_POOL_MAX or 60000, (tonumber(decoded.exportPool.red) or 0) * scale)
  end

  local migratedCount = 0
  for _, sz in pairs(decoded.zones) do
    if type(sz) == "table" then
      migratedCount = migratedCount + 1
      sz.supply = math.min(maxSup, (tonumber(sz.supply) or 0) * scale)
      sz.lowSupply = sz.supply < lowThresh
      if type(sz.activeBuild) == "table" and sz.activeBuild.cost then
        sz.activeBuild.cost = sz.activeBuild.cost * scale
      end
      for _, q in ipairs(sz.buildQueue or {}) do
        if type(q) == "table" and q.cost then
          q.cost = q.cost * scale
        end
      end
    end
  end

  for _, sm in ipairs(decoded.supplyMissions) do
    if type(sm) == "table" and sm.amount then
      sm.amount = sm.amount * scale
    end
  end

  decoded.version = 3
  env.info(string.format("[RD] ECONOMY event=SAVE_MIGRATE fromVersion=2 toVersion=3 zones=%d", migratedCount))
  return decoded
end

local function migrateSaveV3ToV4(decoded)
  decoded.zones = decoded.zones or {}
  -- v3 and earlier overwrote supplyMissions with the TacMap telemetry snapshot (no etaTicks,
  -- may contain UNLOADING entries). Move it to supplyMissionsState with safe defaults.
  if type(decoded.supplyMissionsState) ~= "table" then
    local state = {}
    for _, sm in ipairs(decoded.supplyMissions or {}) do
      if type(sm) == "table" and sm.from and sm.to and (tonumber(sm.amount) or 0) > 0 and sm.status ~= "UNLOADING" then
        table.insert(state, {
          from     = sm.from,
          to       = sm.to,
          side     = sm.side,
          amount   = sm.amount,
          etaTicks = math.max(1, tonumber(sm.etaTicks) or 1),
        })
      end
    end
    decoded.supplyMissionsState = state
  end
  decoded.supplyMissions = {}
  decoded.version = 4
  env.info(string.format("[RD] ECONOMY event=SAVE_MIGRATE fromVersion=3 toVersion=4 supplyMissions=%d", #decoded.supplyMissionsState))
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
    if decoded.version == 2 then
      decoded = migrateSaveV2ToV3(decoded)
    end
    if decoded.version == 3 then
      decoded = migrateSaveV3ToV4(decoded)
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
local function spawnTICFormationAt(sideId, formationName, targetCoord, hdgDeg, uniqueTag, spawnScale)
  local tpl = RD.Templates.tic[sideId] and RD.Templates.tic[sideId][formationName]
  if not tpl or #tpl.groups == 0 then
    logWarn("Missing TIC formation template [%s] %s", sideName(sideId), tostring(formationName))
    return nil
  end

  local spawnedGroups = {}
  local leaderIndex = 1
  local rad = math.rad(hdgDeg or 0)
  local cosA, sinA = math.cos(rad), math.sin(rad)
  local maxGroups = math.max(1, math.min(#tpl.groups, math.ceil(#tpl.groups * (spawnScale or 1.0))))

  for idx = 1, maxGroups do
    local gInfo = tpl.groups[idx]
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
  if form and RD.CONFIG.DRAW_TIC_FORMATIONS then
    pcall(function() form:Draw() end)
  end
  return form
end

function RD.ClearTICRAASMarks(target)
  if not target or not target._raasMarks then return end
  for _, id in ipairs(target._raasMarks) do
    pcall(function() trigger.action.removeMark(id) end)
  end
  target._raasMarks = nil
end

function RD.BuildTICRAASGrid(attacker, target, orderedLanes, offsetLateral)
  local cols = 6
  local rows = #orderedLanes
  local grid = {}

  local function isValidLand(c)
    if not (land and land.getSurfaceType) then return true end
    local surf = land.getSurfaceType({ x = c.x, y = c.z })
    if surf ~= land.SurfaceType.LAND and surf ~= land.SurfaceType.ROAD then
      return false
    end
    -- Require 250 m dry-land clearance around the node so it never sits on a beach/coastline
    for _, r in ipairs({ 120, 250 }) do
      for hdg = 0, 315, 45 do
        local rad = math.rad(hdg)
        local sx = c.x + math.cos(rad) * r
        local sz = c.z + math.sin(rad) * r
        local st = land.getSurfaceType({ x = sx, y = sz })
        if st == land.SurfaceType.WATER or st == land.SurfaceType.SHALLOW_WATER then
          return false
        end
      end
    end
    return true
  end

  local function scoreCell(c)
    local score = 0
    -- 1) Slope check (40m cross): reward flat ground, heavily penalize steep mountains/cliffs
    if land and land.getHeight then
      local h0 = land.getHeight({ x = c.x, y = c.z }) or 0
      local maxDiff = 0
      local offs = { { 40, 0 }, { -40, 0 }, { 0, 40 }, { 0, -40 } }
      for _, o in ipairs(offs) do
        local h = land.getHeight({ x = c.x + o[1], y = c.z + o[2] }) or h0
        local d = math.abs(h - h0)
        if d > maxDiff then maxDiff = d end
      end
      if maxDiff <= 4 then
        score = score + 25
      elseif maxDiff <= 10 then
        score = score + 10
      elseif maxDiff <= 18 then
        score = score - 20
      else
        score = score - 60
      end
    end

    -- 2) Road proximity: reward cells near road corridors (valleys / passable routes)
    if land and land.getClosestPointOnRoads then
      local okR, rx, rz = pcall(land.getClosestPointOnRoads, "roads", c.x, c.z)
      if okR and rx and rz then
        local rd = math.sqrt((rx - c.x) ^ 2 + (rz - c.z) ^ 2)
        if rd <= 250 then
          score = score + 30
        elseif rd <= 650 then
          score = score + 15
        elseif rd > 1500 then
          score = score - 15
        end
      end
    end

    -- 3) Light scenery/urban clutter check (skip already-penalized steep/off-road cells to save C-API calls)
    if score > -30 and world and world.searchObjects and Object and Object.Category and Object.Category.SCENERY then
      local sceneryCount = 0
      pcall(function()
        world.searchObjects(Object.Category.SCENERY, {
          id = world.VolumeType.SPHERE,
          params = { point = { x = c.x, y = land.getHeight({ x = c.x, y = c.z }) or 0, z = c.z }, radius = 65 },
        }, function()
          sceneryCount = sceneryCount + 1
          if sceneryCount >= 12 then return false end
          return true
        end)
      end)
      if sceneryCount >= 10 then
        score = score - 25
      elseif sceneryCount >= 5 then
        score = score - 10
      end
    end

    return score
  end

  local function segmentHasWater(c1, c2)
    if not (land and land.getSurfaceType) then return false end
    for _, frac in ipairs({ 0.25, 0.5, 0.75 }) do
      local sx = c1.x + (c2.x - c1.x) * frac
      local sz = c1.z + (c2.z - c1.z) * frac
      local st = land.getSurfaceType({ x = sx, y = sz })
      if st == land.SurfaceType.WATER or st == land.SurfaceType.SHALLOW_WATER then
        return true
      end
    end
    return false
  end

  -- 1) Build 6x5 grid from defender line (col 1) to attacker line (col 6)
  for col = 1, cols do
    grid[col] = {}
    local t = (col - 1) / (cols - 1)
    local baseCoord = COORDINATE:New(
      target.coord.x + (attacker.stagingCoord.x - target.coord.x) * t,
      0,
      target.coord.z + (attacker.stagingCoord.z - target.coord.z) * t
    )
    for row = 1, rows do
      local lane = orderedLanes[row]
      local pt = offsetLateral(baseCoord, lane.lat)
      local valid = isValidLand(pt)
      grid[col][row] = {
        col = col,
        row = row,
        lane = lane.name,
        coord = pt,
        valid = valid,
        score = valid and scoreCell(pt) or -999,
        role = "GRID",
      }
    end
  end

  -- Pick a smooth, terrain-aware cell in `col` constrained to <= maxRowDelta from `prevCell`
  local function pickSmoothFromColumn(col, prevCell, maxRowDelta)
    local candidates = {}
    local deltaLimit = maxRowDelta or 1
    for pass = 1, 2 do
      local lim = (pass == 1) and deltaLimit or rows
      for row = 1, rows do
        local cell = grid[col][row]
        if cell.valid and (not prevCell or math.abs(row - prevCell.row) <= lim) then
          local s = cell.score
          -- Slight preference for center rows on col 1 so chain starts in a natural corridor
          if not prevCell then
            s = s - math.abs(row - math.ceil(rows / 2)) * 4
          else
            -- Penalize crossing water/rivers between consecutive nodes
            if segmentHasWater(prevCell.coord, cell.coord) then
              s = s - 40
            end
            -- Mild penalty for lateral shift to keep corridors natural while still allowing organic bends
            s = s - math.abs(row - prevCell.row) * 5
          end
          -- Controlled random jitter (0..18) preserves Squad RAAS variety without causing extreme zig-zags
          s = s + math.random() * 18
          table.insert(candidates, { cell = cell, total = s })
        end
      end
      if #candidates > 0 then break end
    end
    if #candidates == 0 then
      return grid[col][math.ceil(rows / 2)] or grid[col][1]
    end
    table.sort(candidates, function(a, b) return a.total > b.total end)
    return candidates[1].cell
  end

  -- 2) Build continuous smooth chain from Defender Main (col 1) -> RAAS 1..4 (cols 2..5) -> Attacker Main (col 6)
  local defMain = pickSmoothFromColumn(1, nil, 1)
  defMain.role = "DEF_MAIN"

  local chain = { defMain }
  local prev = defMain
  for col = 2, cols - 1 do
    local node = pickSmoothFromColumn(col, prev, 1)
    node.role = "NODE"
    node.nodeIndex = col - 1
    table.insert(chain, node)
    prev = node
  end

  local atkMain = pickSmoothFromColumn(cols, prev, 1)
  atkMain.role = "ATK_MAIN"
  table.insert(chain, atkMain)

  return {
    cols = cols,
    rows = rows,
    grid = grid,
    defMain = defMain,
    atkMain = atkMain,
    chain = chain,
  }
end

-- Fast one-shot LOS & elevation terrain scanner for each RAAS node (~96 land.isVisible calls total, <2 ms)
function RD.ScanRAASNodePositions(raas, defSide, atkSide)
  if not (raas and raas.chain and #raas.chain >= 2 and land and land.isVisible and land.getHeight) then return end
  if raas._losScanned then return end

  local function eyeVec3(coord, heightOffset)
    local h = land.getHeight({ x = coord.x, y = coord.z }) or 0
    return { x = coord.x, y = h + (heightOffset or 2.5), z = coord.z }, h
  end

  local function isPassableLand(coord)
    if not (land and land.getSurfaceType) then return true end
    local ok, st = pcall(land.getSurfaceType, { x = coord.x, y = coord.z })
    return ok and (st == land.SurfaceType.LAND or st == land.SurfaceType.ROAD)
  end

  local function findBestOverwatch(nodeCoord, arcCenterHdg, approachCoord, radii, angleOffsets)
    local nodeEye, nodeH = eyeVec3(nodeCoord, 2.5)
    local appEye = approachCoord and select(1, eyeVec3(approachCoord, 2.5)) or nil
    local bestCoord, bestScore = nil, -1e9

    for _, distM in ipairs(radii) do
      for _, dAng in ipairs(angleOffsets) do
        local hdg = (arcCenterHdg + dAng) % 360
        local cand = nodeCoord:Translate(distM, hdg)
        if isPassableLand(cand) then
          local candEye, candH = eyeVec3(cand, 2.5)
          local okVis, visNode = pcall(land.isVisible, candEye, nodeEye)
          if okVis and visNode then
            local score = (candH - nodeH) * 2.0 -- reward higher ground (hull-down / ridge advantage)
            if appEye then
              local okApp, visApp = pcall(land.isVisible, candEye, appEye)
              if okApp and visApp then
                score = score + 25.0 -- big bonus if it also sees the enemy approach lane
              end
            end
            if score > bestScore then
              bestScore = score
              bestCoord = cand
            end
          end
        end
      end
    end
    return bestCoord or nodeCoord
  end

  local defAngles = { -60, -30, 0, 30, 60 }
  local defRadii  = { 170, 280 }
  local atkAngles = { -55, -25, 0, 25, 55 }
  local atkRadii  = { 240, 360 }

  local n = #raas.chain
  for i, cell in ipairs(raas.chain) do
    local prevCell = raas.chain[math.max(1, i - 1)]
    local nextCell = raas.chain[math.min(n, i + 1)]
    local hdgToDef = (i > 1) and cell.coord:HeadingTo(prevCell.coord) or ((cell.coord:HeadingTo(nextCell.coord) + 180) % 360)
    local hdgToAtk = (i < n) and cell.coord:HeadingTo(nextCell.coord) or ((cell.coord:HeadingTo(prevCell.coord) + 180) % 360)

    local appFromAtk = cell.coord:Translate(260, hdgToAtk)
    local appFromDef = cell.coord:Translate(260, hdgToDef)

    cell.defPos = {
      [defSide] = findBestOverwatch(cell.coord, hdgToDef, appFromAtk, defRadii, defAngles),
      [atkSide] = findBestOverwatch(cell.coord, hdgToAtk, appFromDef, defRadii, defAngles),
    }
    cell.atkPos = {
      [defSide] = findBestOverwatch(cell.coord, hdgToDef, cell.coord, atkRadii, atkAngles),
      [atkSide] = findBestOverwatch(cell.coord, hdgToAtk, cell.coord, atkRadii, atkAngles),
    }
  end
  raas._losScanned = true
  logDebug("RAAS LOS terrain scan complete for %d chain nodes (defense + attack overwatch cached)", n)
end

function RD.DrawTICRAASGrid(attacker, target, raas, forceRedraw)
  local now = (timer and timer.getTime) and timer.getTime() or 0
  local minSec = RD.CONFIG.RAAS_REDRAW_MIN_SEC or 16
  if (not forceRedraw) and target and target._lastRaasDrawTime and (now - target._lastRaasDrawTime) < minSec then
    return
  end
  if target then target._lastRaasDrawTime = now end
  RD.ClearTICRAASMarks(target)
  if RD.DrawPlayerRaasOverlay then pcall(RD.DrawPlayerRaasOverlay) end
  if RD.CONFIG.DRAW_RAAS_GRID == false then return end
  if not (raas and trigger and trigger.action) then return end

  local marks = {}
  local function nextId()
    RD._NextMarkId = (RD._NextMarkId or 90000) + 1
    table.insert(marks, RD._NextMarkId)
    return RD._NextMarkId
  end

  local function sideColors(side)
    if side == coalition.side.BLUE then
      return { 0.2, 0.6, 1.0, 0.95 }, { 0.2, 0.6, 1.0, 0.22 }
    elseif side == coalition.side.RED then
      return { 1.0, 0.25, 0.25, 0.95 }, { 1.0, 0.25, 0.25, 0.22 }
    end
    return { 0.85, 0.85, 0.85, 0.85 }, { 0.85, 0.85, 0.85, 0.12 }
  end

  -- Draw all 6x5 grid points
  for col = 1, raas.cols do
    for row = 1, raas.rows do
      local cell = raas.grid[col][row]
      if cell.role == "GRID" then
        local ring = (col == 1 or col == raas.cols)
          and { 0.95, 0.95, 0.95, 0.55 }
          or  { 0.35, 0.35, 0.35, 0.55 }
        local fill = { 0.2, 0.2, 0.2, 0.08 }
        local lineType = cell.valid and 1 or 2
        pcall(function()
          trigger.action.circleToAll(-1, nextId(), cell.coord:GetVec3(), 260, ring, fill, lineType, true)
        end)
      end
    end
  end

  -- Draw RAAS chain connecting lines
  local chainColor = { 0.78, 0.25, 0.95, 0.95 }
  for i = 1, #raas.chain - 1 do
    local a = raas.chain[i]
    local b = raas.chain[i + 1]
    pcall(function()
      trigger.action.lineToAll(-1, nextId(), a.coord:GetVec3(), b.coord:GetVec3(), chainColor, 1, true)
    end)
  end

  -- Draw highlighted Main bases + 4 intermediate RAAS nodes
  for _, cell in ipairs(raas.chain) do
    local ring, fill, radius, label
    if cell.role == "DEF_MAIN" then
      ring, fill = sideColors(target.owner)
      radius = 360
      local defTix = raas.tickets and raas.tickets[target.owner]
      label = defTix and string.format("DEF MAIN [%d]", defTix) or "DEF MAIN"
    elseif cell.role == "ATK_MAIN" then
      ring, fill = sideColors(attacker.owner)
      radius = 360
      local atkTix = raas.tickets and raas.tickets[attacker.owner]
      label = atkTix and string.format("ATK MAIN [%d]", atkTix) or "ATK MAIN"
    else
      if cell.owner == coalition.side.BLUE or cell.owner == coalition.side.RED then
        ring, fill = sideColors(cell.owner)
      else
        ring = { 0.82, 0.35, 1.0, 0.95 }
        fill = { 0.82, 0.35, 1.0, 0.20 }
      end
      radius = 320
      label = "RAAS " .. tostring(cell.nodeIndex or (cell.col - 1))
      if cell.contested then
        ring = { 1.0, 0.72, 0.12, 0.98 }
        label = label .. " [CONFLICT]"
      end
    end
    pcall(function()
      trigger.action.circleToAll(-1, nextId(), cell.coord:GetVec3(), radius, ring, fill, 1, true)
      if RD.CONFIG.DRAW_MAP_LABELS then
        trigger.action.textToAll(-1, nextId(), cell.coord:GetVec3(), { 1, 1, 1, 0.95 }, { 0.08, 0.08, 0.08, 0.65 }, 10, true, label)
      end
    end)
  end

  target._raasMarks = marks
end

function RD.StopTICRAASBattle(target)
  if not target then return end
  if target._raasLoopTimer then
    pcall(function() target._raasLoopTimer:Stop() end)
    target._raasLoopTimer = nil
  end
  if target._raasForces then
    for _, force in ipairs(target._raasForces) do
      pcall(function() if force.ifvGrp and force.ifvGrp:IsAlive() then force.ifvGrp:Destroy() end end)
      pcall(function() if force.iftGrp and force.iftGrp:IsAlive() then force.iftGrp:Destroy() end end)
      force.ifvGrp = nil
      force.iftGrp = nil
    end
    target._raasForces = nil
  end
  if target._raasArty then
    for _, agrp in ipairs(target._raasArty) do
      pcall(function() if agrp and agrp:IsAlive() then agrp:Destroy() end end)
    end
    target._raasArty = nil
  end
  target._raasGrid = nil
  target._lastRaasDrawTime = nil
  if RD.DrawPlayerRaasOverlay then pcall(RD.DrawPlayerRaasOverlay) end
end

function RD.StartTICRAASBattle(attacker, target, raas, resolveBattle)
  RD.StopTICRAASBattle(target)
  if not (raas and raas.chain and #raas.chain >= 2) then return false end
  target._raasGrid = raas

  -- Initialize chain ownership: col 1 = Defender Main, cols 2..5 = Neutral, col 6 = Attacker Main
  for i, cell in ipairs(raas.chain) do
    cell.contested = false
    if i == 1 then
      cell.owner = target.owner
    elseif i == #raas.chain then
      cell.owner = attacker.owner
    else
      cell.owner = coalition.side.NEUTRAL
    end
  end
  -- Initialize zero-sum finite ticket pool (BLUE + RED = 2 * RAAS_INITIAL_TICKETS)
  local initTix = RD.CONFIG.RAAS_INITIAL_TICKETS or 200
  raas.ticketsTotal = initTix * 2
  raas.tickets = {
    [coalition.side.BLUE] = initTix,
    [coalition.side.RED]  = initTix,
  }
  raas._bleedAccum = 0
  raas._lastBleedTime = timer.getTime()

  RD.ScanRAASNodePositions(raas, target.owner, attacker.owner)
  RD.DrawTICRAASGrid(attacker, target, raas)

  local function transferTickets(loserSide, winnerSide, amount, reason)
    if not (RD.CONFIG.RAAS_TICKETS_ENABLED and raas.tickets) then return false end
    if not (loserSide and winnerSide and loserSide ~= winnerSide) then return false end
    local delta = math.floor(tonumber(amount) or 0)
    if delta <= 0 then return false end
    local curLoser = raas.tickets[loserSide] or 0
    local actual = math.min(curLoser, delta)
    if actual <= 0 then return false end
    local total = raas.ticketsTotal or ((RD.CONFIG.RAAS_INITIAL_TICKETS or 200) * 2)
    raas.tickets[loserSide]  = curLoser - actual
    raas.tickets[winnerSide] = math.min(total, (raas.tickets[winnerSide] or 0) + actual)
    logDebug("RAAS TICKETS [%s -> %s] %s -%d -> %s (BLUE=%d RED=%d / %d) reason=%s",
      attacker.name, target.name, sideName(loserSide), actual, sideName(winnerSide),
      raas.tickets[coalition.side.BLUE] or 0, raas.tickets[coalition.side.RED] or 0, total, tostring(reason or ""))
    if (raas.tickets[loserSide] or 0) <= 0 then
      logInfo("RAAS TICKET VICTORY [%s -> %s]: %s reached %d/%d tickets!",
        attacker.name, target.name, sideName(winnerSide), total, total)
      resolveBattle(winnerSide)
      return true
    end
    return false
  end

  local capTimeSec     = RD.CONFIG.RAAS_CAP_TIME_SEC or 15
  local embarkMaxSec   = RD.CONFIG.RAAS_EMBARK_MAX_SEC or 20
  local conflictRadM   = RD.CONFIG.RAAS_CONFLICT_RADIUS_M or 900
  local arriveRadM     = RD.CONFIG.RAAS_ARRIVE_RADIUS_M or 280
  local ifvSpeedKph    = RD.CONFIG.RAAS_IFV_SPEED_KPH or 70
  local ifvCombatKph   = RD.CONFIG.RAAS_IFV_COMBAT_KPH or 50
  local iftSpeedKph    = RD.CONFIG.RAAS_IFT_SPEED_KPH or 25

  local function isGrpAlive(grp)
    if not grp then return false end
    local ok, alive = pcall(function() return grp:IsAlive() and (grp:GetSize() or 0) > 0 end)
    return ok and alive
  end

  local function getGrpCoord(grp)
    if not isGrpAlive(grp) then return nil end
    local ok, c = pcall(function() return grp:GetCoordinate() end)
    return ok and c or nil
  end

  local function setCombatROE(grp, isInfantry)
    if not isGrpAlive(grp) then return end
    if isInfantry then
      -- Infantry uses AUTO alarm state (so DCS lets them march) + OPEN_FIRE (engage on sight)
      pcall(function() grp:OptionROEOpenFire() end)
      pcall(function() grp:OptionAlarmStateAuto() end)
      pcall(function() grp:OptionDisperseOnAttack(0) end)
    else
      pcall(function() grp:OptionROEOpenFire() end)
      pcall(function() grp:OptionAlarmStateRed() end)
      pcall(function() grp:OptionDisperseOnAttack(0) end)
    end
  end

  local function routeGroupTo(grp, coord, speedKph, isInfantry)
    if not (isGrpAlive(grp) and coord) then return end
    setCombatROE(grp, isInfantry)
    if isInfantry then
      -- Use native DCS Controller:setTask with AUTO + OPEN_FIRE and <= 3.5 m/s (below speedMax=4 m/s, matching AIEN)
      local dcsGrp = grp:GetDCSObject()
      if dcsGrp and dcsGrp:isExist() then
        local startC = getGrpCoord(grp)
        if startC then
          local spdMs = math.min(3.5, math.max(2.0, (speedKph or 10) / 3.6))
          local missionTask = {
            id = "Mission",
            params = {
              route = {
                points = {
                  { x = startC.x, y = startC.z, action = "Vee", type = "Turning Point", speed = spdMs, ETA = 0, ETA_locked = false, speed_locked = false },
                  { x = coord.x,  y = coord.z,  action = "Vee", type = "Turning Point", speed = spdMs, ETA = 0, ETA_locked = false, speed_locked = false },
                },
              },
            },
          }
          local gName = grp:GetName()
          timer.scheduleFunction(function()
            local g = Group.getByName(gName)
            if g and g:isExist() then
              local ctrl = g:getController()
              if ctrl then
                Controller.setOption(ctrl, AI.Option.Ground.id.ALARM_STATE, AI.Option.Ground.val.ALARM_STATE.AUTO)
                Controller.setOption(ctrl, AI.Option.Ground.id.ROE, AI.Option.Ground.val.ROE.OPEN_FIRE)
                Controller.setOption(ctrl, AI.Option.Ground.id.DISPERSE_ON_ATTACK, 0)
                ctrl:setTask(missionTask)
              end
            end
          end, {}, timer.getTime() + 2)
          return
        end
      end
    end
    local form = "Vee"
    pcall(function() grp:RouteResume() end)
    -- DelaySeconds=1 is required by DCS/MOOSE so freshly spawned groups do not silently drop their Mission task
    pcall(function() grp:RouteGroundTo(coord, speedKph or ifvSpeedKph, form, 1) end)
  end

  local function holdGroup(grp, isInfantry)
    if not isGrpAlive(grp) then return end
    setCombatROE(grp, isInfantry)
    pcall(function() grp:RouteStop() end)
  end

  local function destroyForce(force)
    pcall(function() if force.ifvGrp and force.ifvGrp:IsAlive() then force.ifvGrp:Destroy() end end)
    pcall(function() if force.iftGrp and force.iftGrp:IsAlive() then force.iftGrp:Destroy() end end)
    force.ifvGrp = nil
    force.iftGrp = nil
    force.embarked = false
  end

  local function forceAlive(force)
    return isGrpAlive(force.ifvGrp) or isGrpAlive(force.iftGrp)
  end

  local function getForceCoord(force)
    return getGrpCoord(force.ifvGrp) or getGrpCoord(force.iftGrp)
  end

  local function getSpawnCell(force, enemyForces)
    -- Last captured (furthest contiguous owned) node is the forward spawn base;
    -- step back toward Main if any enemy is near that node (prevents spawn-camping even after contested flag reset).
    local function isUnsafeNode(idx)
      local c = raas.chain[idx]
      if not c then return false end
      if c.contested then return true end
      if enemyForces then
        for _, ef in ipairs(enemyForces) do
          if forceAlive(ef) then
            local ec = getForceCoord(ef)
            if ec and ec:Get2DDistance(c.coord) <= (conflictRadM * 1.25) then
              return true
            end
          end
        end
      end
      return false
    end

    local bestIdx = (force.dir > 0) and 1 or #raas.chain
    if force.dir > 0 then
      for i = 2, #raas.chain do
        if raas.chain[i].owner == force.side then bestIdx = i else break end
      end
      while bestIdx > 1 and isUnsafeNode(bestIdx) do
        bestIdx = bestIdx - 1
      end
    else
      for i = #raas.chain - 1, 1, -1 do
        if raas.chain[i].owner == force.side then bestIdx = i else break end
      end
      while bestIdx < #raas.chain and isUnsafeNode(bestIdx) do
        bestIdx = bestIdx + 1
      end
    end
    return raas.chain[bestIdx] or force.mainCell, bestIdx
  end

  local function spawnSideForce(force, enemyForces)
    destroyForce(force)
    local sideCfg = RD.CONFIG.DEF[force.side]
    local pool = RD.Templates.ifvPool and RD.Templates.ifvPool[force.side]
    local ifvTpl = (pool and #pool > 0) and pool[math.random(1, #pool)]
      or (RD.Templates.ifv and RD.Templates.ifv[force.side])
      or (sideCfg and sideCfg.ifvTemplate)
    if not ifvTpl then
      logInfo("RAAS WARN: missing IFV template for %s", sideName(force.side))
      return false
    end
    RD._RaasUnitSeq = (RD._RaasUnitSeq or 0) + 1
    local alias = string.format("RAAS_IFV_%s_%s_%d", sideName(force.side), force.roleTag, RD._RaasUnitSeq)
    local spawnCell, spawnIdx = getSpawnCell(force, enemyForces)
    local spawnCoord = spawnCell.coord
    local function isSafeSpawnCoord(c)
      if not (c and land and land.getSurfaceType) then return true end
      local st = land.getSurfaceType({ x = c.x, y = c.z })
      return st == land.SurfaceType.LAND or st == land.SurfaceType.ROAD
    end
    if force.spawnOffsetM and force.spawnOffsetM > 0 then
      local cand = spawnCoord:Translate(force.spawnOffsetM, force.spawnOffsetHdg or 0)
      if isSafeSpawnCoord(cand) then
        spawnCoord = cand
      else
        local baseHdg = force.spawnOffsetHdg or 0
        for _, dHdg in ipairs({ 90, 270, 180 }) do
          local alt = spawnCoord:Translate(force.spawnOffsetM, (baseHdg + dHdg) % 360)
          if isSafeSpawnCoord(alt) then
            spawnCoord = alt
            break
          end
        end
      end
    end
    local grp = SPAWN:NewWithAlias(ifvTpl, alias):SpawnFromCoordinate(spawnCoord)
    if grp and isGrpAlive(grp) then
      setCombatROE(grp)
      force.ifvGrp = grp
      force.iftGrp = nil
      force.ifvWasAlive = true
      force.iftWasAlive = false
      force.embarked = true
      force.state = "IDLE"
      force.targetIdx = nil
      force.capStartTime = nil
      force.embarkStartTime = nil
      force.iftHoldingFire = false
      force.ifvHoldingFire = false
      force.lastIftEngageCoord = nil
      force.lastIfvEngageCoord = nil
      force.lastEngageTick = 0
      force.wave = (force.wave or 0) + 1
      logInfo("RAAS %s (%s) wave #%d spawned %s+embarked IFT at node #%d (%s)",
        force.roleTag, sideName(force.side), force.wave, tostring(ifvTpl), spawnIdx, spawnCell.lane)
      return true
    end
    return false
  end

  local function dismountInfantry(force, targetCoord)
    if not force.embarked or isGrpAlive(force.iftGrp) then return end
    local ifvCoord = getGrpCoord(force.ifvGrp)
    if not ifvCoord then return end
    local sideCfg = RD.CONFIG.DEF[force.side]
    local iftTpl = (RD.Templates.ift and RD.Templates.ift[force.side]) or (sideCfg and sideCfg.iftTemplate)
    if not iftTpl then
      force.embarked = false
      return
    end
    -- Sanitize immobile units (e.g. tripod HMG like CH_DSHK_HMG_RUS with speedMax == 0) that lock the whole group to 0 km/h
    local dbEntry = _DATABASE and _DATABASE.Templates and _DATABASE.Templates.Groups and _DATABASE.Templates.Groups[iftTpl]
    local tplUnits = dbEntry and ((dbEntry.Template and dbEntry.Template.units) or dbEntry.units)
    if tplUnits and not dbEntry._rdMobileSanitized then
      local fallbackType = (force.side == coalition.side.BLUE) and "Soldier M4" or "Infantry AK"
      for _, u in ipairs(tplUnits) do
        local utype = u.type or ""
        local immobile = false
        if Unit and Unit.getDescByName then
          local okD, desc = pcall(Unit.getDescByName, utype)
          local spdMax = (okD and desc and desc.speedMax) or nil
          logDebug("RAAS IFT unit check: tpl=%s type=%s speedMax=%s", tostring(iftTpl), tostring(utype), tostring(spdMax))
          if okD and desc and (desc.speedMax == nil or desc.speedMax <= 0.1) then
            immobile = true
          end
        end
        if immobile or utype:upper():find("HMG") or utype:upper():find("DSHK") or utype:upper():find("MORTAR") then
          logInfo("RAAS sanitized immobile unit '%s' -> '%s' in %s (preventing 0 km/h group lock)", utype, fallbackType, iftTpl)
          u.type = fallbackType
        end
      end
      dbEntry._rdMobileSanitized = true
    end
    local hdg = targetCoord and ifvCoord:HeadingTo(targetCoord) or 0
    local dropCoord = ifvCoord:Translate(25, hdg)
    RD._RaasUnitSeq = (RD._RaasUnitSeq or 0) + 1
    local alias = string.format("RAAS_IFT_%s_%s_%d", sideName(force.side), force.roleTag, RD._RaasUnitSeq)
    local grp = SPAWN:NewWithAlias(iftTpl, alias):SpawnFromCoordinate(dropCoord)
    if grp and isGrpAlive(grp) then
      force.iftGrp = grp
      force.iftWasAlive = true
      force.embarked = false
      force.lastIftEngageCoord = targetCoord or ifvCoord
      force.lastEngageTick = timer.getTime()
      routeGroupTo(grp, targetCoord or ifvCoord, iftSpeedKph, true)
      logInfo("RAAS %s (%s) dismounted IFT (%s) -> target dist=%.0fm",
        force.roleTag, sideName(force.side), alias,
        (targetCoord and dropCoord) and dropCoord:Get2DDistance(targetCoord) or 0)
    end
  end

  local function getNextTargetIndex(force)
    if force.squadRole == "DEFEND" then
      -- Furthest contiguous node owned by force.side from its Main
      if force.dir > 0 then
        local best = 1
        for i = 2, #raas.chain do
          if raas.chain[i].owner == force.side then best = i else break end
        end
        return best
      else
        local best = #raas.chain
        for i = #raas.chain - 1, 1, -1 do
          if raas.chain[i].owner == force.side then best = i else break end
        end
        return best
      end
    end
    -- ATTACK squad: first node along dir not owned by force.side
    if force.dir > 0 then
      for i = 2, #raas.chain do
        if raas.chain[i].owner ~= force.side then return i end
      end
    else
      for i = #raas.chain - 1, 1, -1 do
        if raas.chain[i].owner ~= force.side then return i end
      end
    end
    return nil
  end

  local defMainHdg = raas.chain[1].coord:HeadingTo(raas.chain[2].coord)
  local atkMainHdg = raas.chain[#raas.chain].coord:HeadingTo(raas.chain[#raas.chain - 1].coord)

  local defAtkForce = {
    roleTag        = "DEF_ATK",
    squadRole      = "ATTACK",
    side           = target.owner,
    dir            = 1,
    mainCell       = raas.chain[1],
    spawnOffsetM   = 25,
    spawnOffsetHdg = defMainHdg,
    state          = "IDLE",
  }
  local defDefForce = {
    roleTag        = "DEF_DEF",
    squadRole      = "DEFEND",
    side           = target.owner,
    dir            = 1,
    mainCell       = raas.chain[1],
    spawnOffsetM   = 35,
    spawnOffsetHdg = (defMainHdg + 90) % 360,
    state          = "IDLE",
  }
  local atkAtkForce = {
    roleTag        = "ATK_ATK",
    squadRole      = "ATTACK",
    side           = attacker.owner,
    dir            = -1,
    mainCell       = raas.chain[#raas.chain],
    spawnOffsetM   = 25,
    spawnOffsetHdg = atkMainHdg,
    state          = "IDLE",
  }
  local atkDefForce = {
    roleTag        = "ATK_DEF",
    squadRole      = "DEFEND",
    side           = attacker.owner,
    dir            = -1,
    mainCell       = raas.chain[#raas.chain],
    spawnOffsetM   = 35,
    spawnOffsetHdg = (atkMainHdg + 90) % 360,
    state          = "IDLE",
  }

  local defForces = { defAtkForce, defDefForce }
  local atkForces = { atkAtkForce, atkDefForce }
  target._raasForces = { defAtkForce, defDefForce, atkAtkForce, atkDefForce }

  for _, f in ipairs(target._raasForces) do
    spawnSideForce(f)
  end

  -- Spawn Main artillery batteries (controlled automatically by AIEN firemissions + counter-battery)
  target._raasArty = {}
  local function spawnMainArty(sideId, roleTag, mainCell, fwdHdg)
    local sideCfg = RD.CONFIG.DEF[sideId]
    local artyTpl = (RD.Templates.arty and RD.Templates.arty[sideId]) or (sideCfg and sideCfg.artyTemplate)
    local dbGrps = _DATABASE and _DATABASE.Templates and _DATABASE.Templates.Groups
    if not (artyTpl and dbGrps and dbGrps[artyTpl]) then
      logInfo("RAAS %s (%s) Main artillery template '%s' not found in .miz (skipping)",
        roleTag, sideName(sideId), tostring(artyTpl))
      return
    end
    local rearHdg = (fwdHdg + 180) % 360
    local artyCoord = mainCell.coord:Translate(120, rearHdg)
    RD._RaasUnitSeq = (RD._RaasUnitSeq or 0) + 1
    local alias = string.format("RAAS_ARTY_%s_%s_%d", sideName(sideId), roleTag, RD._RaasUnitSeq)
    local agrp = SPAWN:NewWithAlias(artyTpl, alias):SpawnFromCoordinate(artyCoord)
    if agrp and isGrpAlive(agrp) then
      setCombatROE(agrp)
      table.insert(target._raasArty, agrp)
      logInfo("RAAS %s (%s) spawned Main artillery (%s) behind %s (AIEN firemissions ready)",
        roleTag, sideName(sideId), alias, mainCell.lane)
    end
  end
  spawnMainArty(target.owner, "DEF", raas.chain[1], defMainHdg)
  spawnMainArty(attacker.owner, "ATK", raas.chain[#raas.chain], atkMainHdg)

  local function getForceUnitCount(force)
    local n = 0
    if isGrpAlive(force.ifvGrp) then n = n + (force.ifvGrp:GetSize() or 0) end
    if isGrpAlive(force.iftGrp) then n = n + (force.iftGrp:GetSize() or 0) end
    return n
  end

  local function getForceCombatPower(force)
    local p = 0
    if isGrpAlive(force.ifvGrp) then p = p + (force.ifvGrp:GetSize() or 0) * 3 end
    if isGrpAlive(force.iftGrp) then p = p + (force.iftGrp:GetSize() or 0) * 1 end
    return p
  end

  local function inflictAttritionUnit(force)
    -- Prefer killing a single IFT soldier first, then IFV if no IFT left
    local targetGrp = isGrpAlive(force.iftGrp) and force.iftGrp or force.ifvGrp
    if not isGrpAlive(targetGrp) then return false end
    local ok = pcall(function()
      local units = targetGrp:GetUnits()
      if units and #units > 0 then
        local u = units[#units]
        if u and u:IsAlive() then
          local pt = u:GetVec3()
          if pt then trigger.action.explosion(pt, 45) end
        end
      end
    end)
    return ok
  end

  local function getClosestEnemyForce(myForce, enemyForces)
    local mc = getForceCoord(myForce)
    local bestForce, bestCoord, bestDist = nil, nil, 1e12
    for _, ef in ipairs(enemyForces) do
      if forceAlive(ef) then
        local ec = getForceCoord(ef)
        if ec then
          local d = mc and mc:Get2DDistance(ec) or 0
          if d < bestDist then
            bestDist = d
            bestCoord = ec
            bestForce = ef
          end
        end
      end
    end
    return bestForce, bestCoord, bestDist
  end

  local function getClosestEnemyCoord(myForce, enemyForces)
    local _, bestCoord, bestDist = getClosestEnemyForce(myForce, enemyForces)
    return bestCoord, bestDist
  end

  local function isNodeContested(nodeIdx, myForce, enemyForces)
    local node = raas.chain[nodeIdx]
    if not node then return false end
    local mc = getForceCoord(myForce)
    for _, ef in ipairs(enemyForces) do
      if forceAlive(ef) then
        local oc = getForceCoord(ef)
        if oc and oc:Get2DDistance(node.coord) <= conflictRadM then return true end
        if mc and oc and mc:Get2DDistance(oc) <= conflictRadM then return true end
      end
    end
    return false
  end

  local function beginEmbarkOrAdvance(force, now)
    if isGrpAlive(force.ifvGrp) and isGrpAlive(force.iftGrp) then
      local ifvCoord = getGrpCoord(force.ifvGrp)
      routeGroupTo(force.iftGrp, ifvCoord, iftSpeedKph, true)
      force.state = "EMBARKING"
      force.embarkStartTime = now
    else
      if isGrpAlive(force.ifvGrp) then force.embarked = true end
      force.state = "IDLE"
    end
  end

  local function captureNode(force, nodeIdx, now)
    local node = raas.chain[nodeIdx]
    if not node then return false end
    if node.owner ~= force.side then
      local prevOwner = node.owner
      node.owner = force.side
      node.contested = false
      logInfo("RAAS %s (%s) CAPTURED node #%d (%s)", force.roleTag, sideName(force.side), nodeIdx, node.lane)
      local capEnemy = (force.side == coalition.side.BLUE) and coalition.side.RED or coalition.side.BLUE
      local capAmt = (prevOwner == coalition.side.NEUTRAL)
        and (RD.CONFIG.RAAS_TICKET_CAP_NEUT or 5)
        or  (RD.CONFIG.RAAS_TICKET_CAP_ENEMY or 15)
      if transferTickets(capEnemy, force.side, capAmt, "capture_node_" .. tostring(nodeIdx)) then
        return true
      end
      RD.ScanRAASNodePositions(raas, target.owner, attacker.owner)
      RD.DrawTICRAASGrid(attacker, target, raas, true)
    end
    -- Check Main capture victory
    if (force.side == attacker.owner and nodeIdx == 1)
       or (force.side == target.owner and nodeIdx == #raas.chain) then
      resolveBattle(force.side)
      return true
    end
    beginEmbarkOrAdvance(force, now)
    return false
  end

  local function stepRAAS()
    if attacker.battleResolved then
      RD.StopTICRAASBattle(target)
      return
    end
    local now = timer.getTime()
    local redrawNeeded = false

    -- Reset contested flags before re-evaluating
    local prevContested = {}
    for i, cell in ipairs(raas.chain) do
      prevContested[i] = cell.contested
      cell.contested = false
    end

    local sideGroups = {
      { forces = defForces, enemies = atkForces },
      { forces = atkForces, enemies = defForces },
    }

    -- 1) Detect unit losses (zero-sum ticket transfers) & respawn wiped squads
    for _, sg in ipairs(sideGroups) do
      for _, f in ipairs(sg.forces) do
        local oppSide = (f.side == coalition.side.BLUE) and coalition.side.RED or coalition.side.BLUE
        if f.ifvWasAlive and not isGrpAlive(f.ifvGrp) then
          f.ifvWasAlive = false
          local lossAmt = RD.CONFIG.RAAS_TICKET_IFV_LOSS or 10
          if f.embarked then
            lossAmt = lossAmt + (RD.CONFIG.RAAS_TICKET_IFT_LOSS or 5)
            f.embarked = false
          end
          redrawNeeded = true
          if transferTickets(f.side, oppSide, lossAmt, f.roleTag .. "_ifv_lost") then return end
        end
        if f.iftWasAlive and not isGrpAlive(f.iftGrp) then
          f.iftWasAlive = false
          redrawNeeded = true
          if transferTickets(f.side, oppSide, RD.CONFIG.RAAS_TICKET_IFT_LOSS or 5, f.roleTag .. "_ift_lost") then return end
        end
        if not forceAlive(f) then
          logInfo("RAAS %s (%s) WIPED -> respawning fresh IFV+IFT", f.roleTag, sideName(f.side))
          destroyForce(f)
          for _, ef in ipairs(sg.enemies) do
            ef.lastCasualtyTime = now
          end
          spawnSideForce(f, sg.enemies)
        end
      end
    end

    -- 1b) Passive zero-sum territory bleed for intermediate node majority (cols 2..#chain-1)
    local bleedRate = RD.CONFIG.RAAS_TICKET_BLEED_RATE or 0
    if RD.CONFIG.RAAS_TICKETS_ENABLED and bleedRate > 0 and raas.tickets then
      local dtMin = math.max(0, (now - (raas._lastBleedTime or now)) / 60.0)
      raas._lastBleedTime = now
      local blueNodes, redNodes = 0, 0
      for i = 2, #raas.chain - 1 do
        local ow = raas.chain[i].owner
        if ow == coalition.side.BLUE then blueNodes = blueNodes + 1
        elseif ow == coalition.side.RED then redNodes = redNodes + 1 end
      end
      local diff = blueNodes - redNodes
      if diff ~= 0 and dtMin > 0 then
        local absDiff = math.abs(diff)
        local sign = (diff > 0) and 1 or -1
        local ratePerMin = bleedRate * (2 ^ (absDiff - 1))
        raas._bleedAccum = (raas._bleedAccum or 0) + (sign * ratePerMin * dtMin)
        if raas._bleedAccum >= 1 then
          local whole = math.floor(raas._bleedAccum)
          raas._bleedAccum = raas._bleedAccum - whole
          redrawNeeded = true
          if transferTickets(coalition.side.RED, coalition.side.BLUE, whole, "territory_bleed") then return end
        elseif raas._bleedAccum <= -1 then
          local whole = math.floor(-raas._bleedAccum)
          raas._bleedAccum = raas._bleedAccum + whole
          redrawNeeded = true
          if transferTickets(coalition.side.BLUE, coalition.side.RED, whole, "territory_bleed") then return end
        end
      end
    end

    -- 2) Advance / Defend / Capture / Embark / Conflict per squad
    for _, sg in ipairs(sideGroups) do
      local enemies = sg.enemies
      for _, f in ipairs(sg.forces) do
        if forceAlive(f) then
          local nextIdx = getNextTargetIndex(f)
          if not nextIdx then
            resolveBattle(f.side)
            return
          end

          local node = raas.chain[nextIdx]
          local leadGrp = isGrpAlive(f.ifvGrp) and f.ifvGrp or f.iftGrp
          local leadCoord = getGrpCoord(leadGrp)
          local contested = isNodeContested(nextIdx, f, enemies)
          local closestEnemyForce, closestEnemyCoord, closestEnemyDist = getClosestEnemyForce(f, enemies)

          local function enterConflict(midCoord)
            f.state = "CONFLICT"
            f.lastIftEngageCoord = nil
            f.lastIfvEngageCoord = nil
            f.lastEngageTick = 0
            f.iftHoldingFire = false
            f.ifvHoldingFire = false
            f.conflictStartTime = now
            f.lastCasualtyTime = now
            f.lastAttritionTime = now
            f.lastConflictUnits = getForceUnitCount(f) + (closestEnemyForce and getForceUnitCount(closestEnemyForce) or 0)
            node.contested = true
            target.battleMidCoord = midCoord or node.coord
          end

          if f.state == "IDLE" then
            -- If IFV is dead and next node is far (> 400 m), rotate squad back to Main with a fresh IFV+IFT
            local distToNext = (leadCoord and node.coord) and leadCoord:Get2DDistance(node.coord) or 0
            if (not isGrpAlive(f.ifvGrp)) and distToNext > 400 then
              logInfo("RAAS %s (%s) lost IFV (orphan IFT %.0fm from next node) -> rotating fresh IFV+IFT at Main",
                f.roleTag, sideName(f.side), distToNext)
              spawnSideForce(f, enemies)
            else
              f.targetIdx = nextIdx
              local isInf = not isGrpAlive(f.ifvGrp)
              local spd = isInf and iftSpeedKph or ifvSpeedKph
              routeGroupTo(leadGrp, node.coord, spd, isInf)
              f.moveCheckCoord = leadCoord
              f.moveCheckTime = now
              f.stuckRetries = 0
              f.state = "MOVING"
            end
          elseif f.state == "MOVING" then
            if f.targetIdx ~= nextIdx then
              f.targetIdx = nextIdx
              local isInf = not isGrpAlive(f.ifvGrp)
              local spd = isGrpAlive(f.ifvGrp) and ifvSpeedKph or iftSpeedKph
              routeGroupTo(leadGrp, node.coord, spd, isInf)
              f.moveCheckCoord = leadCoord
              f.moveCheckTime = now
              f.stuckRetries = 0
            end
            local dist = leadCoord and leadCoord:Get2DDistance(node.coord) or 99999
            -- Orphan IFT walking long distance without IFV -> rotate fresh mechanized squad at Main
            if (not isGrpAlive(f.ifvGrp)) and dist > 450 and (not contested) then
              logInfo("RAAS %s (%s) orphan IFT moving %.0fm without IFV -> rotating fresh IFV+IFT",
                f.roleTag, sideName(f.side), dist)
              spawnSideForce(f, enemies)
            elseif contested and (dist <= conflictRadM or (closestEnemyCoord and closestEnemyDist <= conflictRadM)) then
              dismountInfantry(f, closestEnemyCoord or node.coord)
              enterConflict(closestEnemyCoord or node.coord)
            elseif dist <= arriveRadM then
              dismountInfantry(f, node.coord)
              holdGroup(f.ifvGrp)
              if contested then
                enterConflict(closestEnemyCoord or node.coord)
              elseif f.squadRole == "DEFEND" then
                f.state = "DEFENDING"
                local defOverwatch = node.defPos and node.defPos[f.side]
                if defOverwatch and isGrpAlive(f.ifvGrp) then
                  local ic = getGrpCoord(f.ifvGrp)
                  if ic and ic:Get2DDistance(defOverwatch) > 45 then
                    routeGroupTo(f.ifvGrp, defOverwatch, ifvCombatKph)
                  end
                end
              else
                f.state = "CAPTURING"
                f.capStartTime = now
              end
            else
              -- Stuck-movement watchdog: detect units stalled on trees/buildings/terrain
              if leadCoord and f.moveCheckCoord then
                if leadCoord:Get2DDistance(f.moveCheckCoord) >= 25 then
                  f.moveCheckCoord = leadCoord
                  f.moveCheckTime = now
                  f.stuckRetries = 0
                elseif (now - (f.moveCheckTime or now)) >= 45 then
                  f.stuckRetries = (f.stuckRetries or 0) + 1
                  f.moveCheckTime = now
                  if f.stuckRetries >= 2 then
                    logInfo("RAAS %s (%s) STUCK in MOVING (90s) -> respawning fresh IFV+IFT",
                      f.roleTag, sideName(f.side))
                    spawnSideForce(f, enemies)
                  else
                    local hdg = leadCoord:HeadingTo(node.coord)
                    local nudge = node.coord:Translate(80, (hdg + 90) % 360)
                    local isInf = not isGrpAlive(f.ifvGrp)
                    local spd = isGrpAlive(f.ifvGrp) and ifvSpeedKph or iftSpeedKph
                    routeGroupTo(leadGrp, nudge, spd, isInf)
                  end
                end
              else
                f.moveCheckCoord = leadCoord
                f.moveCheckTime = now
              end
            end
          elseif f.state == "DEFENDING" then
            if contested then
              enterConflict(closestEnemyCoord or node.coord)
            elseif f.targetIdx ~= nextIdx then
              -- Frontline shifted: re-embark and move to new defense node
              f.targetIdx = nextIdx
              beginEmbarkOrAdvance(f, now)
            end
          elseif f.state == "CAPTURING" then
            if contested then
              enterConflict(closestEnemyCoord or node.coord)
            elseif (now - (f.capStartTime or now)) >= capTimeSec then
              if captureNode(f, f.targetIdx or nextIdx, now) then return end
            end
          elseif f.state == "EMBARKING" then
            if not isGrpAlive(f.ifvGrp) then
              f.state = "IDLE"
            else
              local ifvCoord = getGrpCoord(f.ifvGrp)
              local iftCoord = getGrpCoord(f.iftGrp)
              local dist = (ifvCoord and iftCoord) and iftCoord:Get2DDistance(ifvCoord) or 0
              if (not isGrpAlive(f.iftGrp)) or dist <= 70 or (now - (f.embarkStartTime or now)) >= embarkMaxSec then
                pcall(function() if f.iftGrp and f.iftGrp:IsAlive() then f.iftGrp:Destroy() end end)
                f.iftGrp = nil
                f.iftWasAlive = false
                f.embarked = true
                f.state = "IDLE"
                -- Immediately launch toward next node
                local ni = getNextTargetIndex(f)
                if ni then
                  f.targetIdx = ni
                  routeGroupTo(f.ifvGrp, raas.chain[ni].coord, ifvSpeedKph)
                  f.moveCheckCoord = getGrpCoord(f.ifvGrp)
                  f.moveCheckTime = now
                  f.stuckRetries = 0
                  f.state = "MOVING"
                end
              end
            end
          elseif f.state == "CONFLICT" then
            local cIdx = f.targetIdx or nextIdx
            local cNode = raas.chain[cIdx]
            if cNode then
              local engageCoord = closestEnemyCoord or cNode.coord
              dismountInfantry(f, engageCoord)
              target.battleMidCoord = engageCoord
              if isNodeContested(cIdx, f, enemies) then
                cNode.contested = true
                -- Track casualties to detect LOS-blocked / out-of-ammo stalemates
                local curUnits = getForceUnitCount(f) + (closestEnemyForce and getForceUnitCount(closestEnemyForce) or 0)
                if curUnits ~= (f.lastConflictUnits or curUnits) then
                  f.lastConflictUnits = curUnits
                  f.lastCasualtyTime = now
                end
                local stallSec = now - (f.lastCasualtyTime or now)
                local canReroute = (now - (f.lastEngageTick or 0)) >= 24

                -- Close-in infantry to close-quarters range (<= 65 m) so trees/ridges don't block LOS
                if isGrpAlive(f.iftGrp) and engageCoord then
                  local iftC = getGrpCoord(f.iftGrp)
                  local iftDist = iftC and iftC:Get2DDistance(engageCoord) or 9999
                  if iftDist > 65 or stallSec >= 45 then
                    local moved = (not f.lastIftEngageCoord) or (f.lastIftEngageCoord:Get2DDistance(engageCoord) > 60)
                    if moved or canReroute then
                      f.iftHoldingFire = false
                      routeGroupTo(f.iftGrp, engageCoord, iftSpeedKph, true)
                      f.lastIftEngageCoord = engageCoord
                      f.lastEngageTick = now
                    end
                  elseif not f.iftHoldingFire then
                    holdGroup(f.iftGrp)
                    f.iftHoldingFire = true
                  end
                  if iftDist > 110 then f.iftHoldingFire = false end
                end
                -- Advance IFV to LOS-verified attack/defense overwatch or close firing support range (<= 280 m)
                if isGrpAlive(f.ifvGrp) and engageCoord then
                  local ifvC = getGrpCoord(f.ifvGrp)
                  local overwatch = (f.squadRole == "DEFEND")
                    and (cNode.defPos and cNode.defPos[f.side])
                    or  (cNode.atkPos and cNode.atkPos[f.side])
                  local ifvTarget = engageCoord
                  local ifvStopDist = (stallSec >= 45) and 140 or 280
                  -- Use pre-scanned high-ground overwatch if it has direct LOS to the enemy and is within 450 m
                  if overwatch and stallSec < 45 and overwatch:Get2DDistance(engageCoord) <= 450 and land and land.isVisible then
                    local owH = (land.getHeight({ x = overwatch.x, y = overwatch.z }) or 0) + 2.5
                    local enH = (land.getHeight({ x = engageCoord.x, y = engageCoord.z }) or 0) + 2.5
                    local okVis, hasLOS = pcall(land.isVisible, { x = overwatch.x, y = owH, z = overwatch.z }, { x = engageCoord.x, y = enH, z = engageCoord.z })
                    if okVis and hasLOS then
                      ifvTarget = overwatch
                      ifvStopDist = 55
                    end
                  end
                  local ifvDist = ifvC and ifvC:Get2DDistance(ifvTarget) or 9999
                  if ifvDist > ifvStopDist then
                    local moved = (not f.lastIfvEngageCoord) or (f.lastIfvEngageCoord:Get2DDistance(ifvTarget) > 80)
                    if moved or canReroute then
                      f.ifvHoldingFire = false
                      routeGroupTo(f.ifvGrp, ifvTarget, ifvCombatKph)
                      f.lastIfvEngageCoord = ifvTarget
                      f.lastEngageTick = now
                    end
                  elseif not f.ifvHoldingFire then
                    holdGroup(f.ifvGrp)
                    f.ifvHoldingFire = true
                  end
                  if ifvDist > (ifvStopDist + 80) then f.ifvHoldingFire = false end
                end

                -- Anti-stalemate attrition resolver: if >= 75s with zero casualties, resolve close-quarters exchange every 20s
                if closestEnemyForce and stallSec >= 75 and (now - (f.lastAttritionTime or 0)) >= 20 then
                  f.lastAttritionTime = now
                  closestEnemyForce.lastAttritionTime = now
                  local myPow = getForceCombatPower(f)
                  local enPow = getForceCombatPower(closestEnemyForce)
                  local roll = math.random() * (myPow + enPow)
                  if roll <= myPow then
                    inflictAttritionUnit(closestEnemyForce)
                    logInfo("RAAS %s (%s) stalemate attrition hit on %s (%s) [pow %d vs %d]",
                      f.roleTag, sideName(f.side), closestEnemyForce.roleTag, sideName(closestEnemyForce.side), myPow, enPow)
                  else
                    inflictAttritionUnit(f)
                    logInfo("RAAS %s (%s) stalemate attrition hit on %s (%s) [pow %d vs %d]",
                      closestEnemyForce.roleTag, sideName(closestEnemyForce.side), f.roleTag, sideName(f.side), enPow, myPow)
                  end
                end
              else
                f.iftHoldingFire = false
                f.ifvHoldingFire = false
                if f.squadRole == "DEFEND" then
                  if cNode.owner ~= f.side then
                    if captureNode(f, cIdx, now) then return end
                  elseif f.targetIdx ~= nextIdx then
                    f.targetIdx = nextIdx
                    beginEmbarkOrAdvance(f, now)
                  else
                    f.state = "DEFENDING"
                  end
                else
                  if captureNode(f, cIdx, now) then return end
                end
              end
            end
          end
        end
      end
    end

    for i, cell in ipairs(raas.chain) do
      if prevContested[i] ~= cell.contested then redrawNeeded = true end
    end
    if redrawNeeded then RD.DrawTICRAASGrid(attacker, target, raas) end
  end

  stepRAAS()
  target._raasLoopTimer = TIMER:New(stepRAAS)
  target._raasLoopTimer:Start(8, 8)
  return true
end

function RD.LaunchTIC(attacker, target)
  attacker.state = "ASSAULT"
  target.state   = "ASSAULT"
  attacker.battleResolved = false

  if GLSCO then
    GLSCO.NoMoveKill = true
    GLSCO.StormTrooperKillChance = RD.CONFIG.TIC_KILL_CHANCE or 0.22
    GLSCO.StormTrooperDecloakSecs = RD.CONFIG.TIC_DECLOAK_SEC or 10
    -- Disable lateral unit shifting so formations hold their firing lines
    if GLSCO.GENERIC_PROFILE and GLSCO.GENERIC_PROFILE.default then GLSCO.GENERIC_PROFILE.default.ShiftChance = 0 end
    if GLSCO.INFANTRY_PROFILE and GLSCO.INFANTRY_PROFILE.default then GLSCO.INFANTRY_PROFILE.default.ShiftChance = 0 end
    if GLSCO.TANK_PROFILE and GLSCO.TANK_PROFILE.default then GLSCO.TANK_PROFILE.default.ShiftChance = 0 end
    if GLSCO.AD_PROFILE and GLSCO.AD_PROFILE.default then GLSCO.AD_PROFILE.default.ShiftChance = 0 end
  end

  local hdgToTarget = attacker.stagingCoord:HeadingTo(target.coord)
  local hdgToAttacker = target.coord:HeadingTo(attacker.stagingCoord)
  local leftHdg = (hdgToTarget - 90 + 360) % 360
  local rightHdg = (hdgToTarget + 90) % 360
  local flankOffset = RD.CONFIG.TIC_FLANK_OFFSET_M or 1200
  local function offsetLateral(coord, latM)
    if not latM or latM == 0 then return coord end
    local dirHdg = latM < 0 and leftHdg or rightHdg
    local absLat = math.abs(latM)
    for frac = 1.0, 0.25, -0.25 do
      local c = coord:Translate(absLat * frac, dirHdg)
      if not (land and land.getSurfaceType) then return c end
      local surf = land.getSurfaceType({ x = c.x, y = c.z })
      if surf == land.SurfaceType.LAND or surf == land.SurfaceType.ROAD then
        return c
      end
    end
    -- Fallback if flank is blocked by sea: stagger longitudinally so lanes never stack on the same point
    local stagHdg = (latM < 0) and hdgToAttacker or hdgToTarget
    local stagDist = (absLat > 1500) and 500 or 250
    return coord:Translate(stagDist, stagHdg)
  end

  local midCoord = COORDINATE:New(
    (attacker.stagingCoord.x + target.coord.x) * 0.5,
    0,
    (attacker.stagingCoord.z + target.coord.z) * 0.5
  )
  local totalSpan = math.max(400, attacker.stagingCoord:Get2DDistance(target.coord))
  local halfStandoff = math.min((RD.CONFIG.TIC_STANDOFF_DIST_M or 1300) * 0.5, totalSpan * 0.35)
  local atkLineCoord = midCoord:Translate(halfStandoff, hdgToAttacker)
  local defLineCoord = midCoord:Translate(halfStandoff, hdgToTarget)
  target.battleMidCoord = midCoord

  local atkTag = string.format("ATK_%s_%s_%d", attacker.name, target.name, attacker.epoch)
  local defTag = string.format("DEF_%s_%d", target.name, target.epoch)

  local lanes = {
    { name = "MAIN",      lat = 0 },
    { name = "LEFT",      lat = -flankOffset },
    { name = "RIGHT",     lat = flankOffset },
    { name = "FAR_LEFT",  lat = -flankOffset * 2 },
    { name = "FAR_RIGHT", lat = flankOffset * 2 },
  }

  local orderedLanes = {
    { name = "FAR_LEFT",  lat = -flankOffset * 2 },
    { name = "LEFT",      lat = -flankOffset },
    { name = "MAIN",      lat = 0 },
    { name = "RIGHT",     lat = flankOffset },
    { name = "FAR_RIGHT", lat = flankOffset * 2 },
  }
  local raas = RD.BuildTICRAASGrid(attacker, target, orderedLanes, offsetLateral)
  target.ticRAAS = raas
  attacker.ticRAAS = raas
  RD.ScanRAASNodePositions(raas, target.owner, attacker.owner)
  RD.DrawTICRAASGrid(attacker, target, raas)
  do
    local chainNames = {}
    for _, c in ipairs(raas.chain) do
      table.insert(chainNames, string.format("C%d:%s", c.col, c.lane))
    end
    logInfo("TIC RAAS 6x5 grid built (%s -> %s): %s", attacker.name, target.name, table.concat(chainNames, " -> "))
  end

  local atkScale = 1.0
  if (attacker.convoysArrived or 0) > 0 and (attacker.convoysArrived or 0) < (RD.CONFIG.CONVOYS_PER_ATTACK or 2) then
    atkScale = math.max(0.5, attacker.convoysArrived / math.max(1, RD.CONFIG.CONVOYS_PER_ATTACK or 2))
    logInfo("TIC partial arrival (%d/%d helos) -> spawning attacker at %.0f%% strength",
      attacker.convoysArrived, RD.CONFIG.CONVOYS_PER_ATTACK or 2, atkScale * 100)
  end

  local atkForms = {}
  local defForms = {}
  attacker.ticFormations = {}
  target.defFormations = {}
  if not RD.CONFIG.TIC_USE_RAAS_MECH then
    local atkSideCfg = RD.CONFIG.DEF[attacker.owner]
    for _, lane in ipairs(lanes) do
      local f = spawnTICFormationAt(attacker.owner, atkSideCfg.ticForm, offsetLateral(attacker.stagingCoord, lane.lat), hdgToTarget, atkTag .. "_" .. lane.name, atkScale)
      if f then table.insert(atkForms, { form = f, lat = lane.lat }) end
    end
    for _, item in ipairs(atkForms) do table.insert(attacker.ticFormations, item.form) end
    attacker.ticFormation = attacker.ticFormations[1]

    if target.owner == coalition.side.BLUE or target.owner == coalition.side.RED then
      local defSideCfg = RD.CONFIG.DEF[target.owner]
      for _, lane in ipairs(lanes) do
        local f = spawnTICFormationAt(target.owner, defSideCfg.ticForm, offsetLateral(target.coord, lane.lat), hdgToAttacker, defTag .. "_" .. lane.name)
        if f then table.insert(defForms, { form = f, lat = lane.lat }) end
      end
    end
    for _, item in ipairs(defForms) do table.insert(target.defFormations, item.form) end
    target.defFormation = target.defFormations[1]
  end

  local function removeFormations(list)
    for _, f in ipairs(list or {}) do
      pcall(function() GLSCO.battle:RemoveFormation(f) end)
    end
  end

  local function removeDismounted(list)
    for _, item in ipairs(list or {}) do
      pcall(function() if item.ag and item.ag.Stop then item.ag:Stop() end end)
      pcall(function() if item.grp and item.grp:IsAlive() then item.grp:Destroy() end end)
    end
  end

  local function resolveBattle(winnerSide)
    if attacker.battleResolved then return end
    attacker.battleResolved = true
    target.battleMidCoord = nil
    RD.StopTICRAASBattle(target)
    RD.ClearTICRAASMarks(target)
    target.ticRAAS = nil
    attacker.ticRAAS = nil
    if attacker._ticSupportTimer then
      pcall(function() attacker._ticSupportTimer:Stop() end)
      attacker._ticSupportTimer = nil
    end

    if winnerSide == attacker.owner then
      logInfo("TIC Battle WON by attacker %s (%s) over %s", attacker.name, sideName(attacker.owner), target.name)
      removeFormations(target.defFormations)
      target.defFormations = nil
      target.defFormation = nil
      removeDismounted(target.defDismounted)
      target.defDismounted = nil
      removeFormations(attacker.ticFormations)
      attacker.ticFormations = nil
      attacker.ticFormation = nil
      removeDismounted(attacker.ticDismounted)
      attacker.ticDismounted = nil
      target.ops._allowCampaignCapture = true
      target.ops:Captured(attacker.owner)
      target.ops._allowCampaignCapture = false
      RD.HandOverZone(target, attacker.owner)

      -- Clear campaign battle refs and place captured zone in post-capture cooldown
      attacker.ticFormation = nil
      attacker.targetName = nil
      target.attackerName = nil
      attacker.state = "COOLDOWN"
      attacker.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
      target.supply = math.min(target.supply or 0, RD.CONFIG.INITIAL_SUPPLY or 50)
      target.state = "COOLDOWN"
      target.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
      RD.UpdateFrontlineHops()
      RD.RequestSave("capture_" .. target.name)
    else
      logInfo("TIC Battle LOST by attacker %s; defender %s holds", attacker.name, target.name)
      if RD.CONFIG.WIPE_ON_DEFENDER_WIN then
        removeFormations(target.defFormations)
        target.defFormations = nil
        target.defFormation = nil
        removeDismounted(target.defDismounted)
        target.defDismounted = nil
      end
      removeFormations(attacker.ticFormations)
      attacker.ticFormations = nil
      attacker.ticFormation = nil
      removeDismounted(attacker.ticDismounted)
      attacker.ticDismounted = nil
      attacker.targetName = nil
      attacker.state = "COOLDOWN"
      attacker.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS

      target.supply = math.max(0, target.supply - 30)
      target.state = "REPAIRING"
      target.repairProgress = 0
      target.attackerName = nil
      RD.RequestSave("defended_" .. target.name)
    end
    RD.OnCampaignEvent("TIC_RESOLVED", target, { attacker = attacker, winnerSide = winnerSide })
  end

  -- Squad RAAS mechanized IFV + IFT mode along the 6-node chain
  if RD.CONFIG.TIC_USE_RAAS_MECH then
    if target.owner ~= coalition.side.BLUE and target.owner ~= coalition.side.RED then
      resolveBattle(attacker.owner)
      return
    end
    RD.StartTICRAASBattle(attacker, target, raas, resolveBattle)
    -- Seed battleMidCoord at the midpoint of the RAAS chain and fire TIC_STARTED so CAS (airbases + FARPs) launches
    if not target.battleMidCoord and raas and raas.chain and #raas.chain >= 2 then
      local midCell = raas.chain[math.ceil(#raas.chain / 2)]
      if midCell and midCell.coord then target.battleMidCoord = midCell.coord end
    end
    RD.OnCampaignEvent("TIC_STARTED", target, { attacker = attacker })
    RD.RequestSave("assault_started_" .. target.name)
    return
  end

  -- Unoccupied neutral/unformed target falls immediately to attacker
  if #defForms == 0 then
    resolveBattle(attacker.owner)
    return
  end

  local atkThresh = math.max(0.15, RD.CONFIG.TIC_STRENGTH_THRESHOLD - ((RD.SideBonuses[attacker.owner] and RD.SideBonuses[attacker.owner].ticBonus) or 0))
  local defThresh = math.max(0.15, RD.CONFIG.TIC_STRENGTH_THRESHOLD - ((RD.SideBonuses[target.owner] and RD.SideBonuses[target.owner].ticBonus) or 0))

  local function avgStrength(formList)
    if not formList or #formList == 0 then return 0 end
    local sum = 0
    for _, f in ipairs(formList) do
      local ok, s = pcall(function() return f.GetPercentAlive and f:GetPercentAlive() or 0 end)
      sum = sum + (ok and tonumber(s) or 0)
    end
    return sum / #formList
  end

  if #atkForms > 0 then
    local function onAtkLoss()
      if avgStrength(attacker.ticFormations) <= atkThresh then
        resolveBattle(target.owner)
      end
    end
    for _, item in ipairs(atkForms) do
      local atkOpts = GLSCO_WP_OPTIONS:New(nil, nil, nil, false, false, nil, 40, GLSCO_COMBATANT.ROE.KILL)
      item.form:MoveToCustomWP(offsetLateral(atkLineCoord, item.lat), hdgToTarget, nil, atkOpts)
      item.form:WatchStrength(atkThresh, onAtkLoss)
      if atkThresh > 0.10 then item.form:WatchStrength(0.10, onAtkLoss) end
    end
  else
    resolveBattle(target.owner)
    return
  end

  local function onDefLoss()
    if avgStrength(target.defFormations) <= defThresh then
      resolveBattle(attacker.owner)
    end
  end
  for _, item in ipairs(defForms) do
    local defOpts = GLSCO_WP_OPTIONS:New(nil, nil, nil, false, false, nil, 40, GLSCO_COMBATANT.ROE.KILL)
    item.form:MoveToCustomWP(offsetLateral(defLineCoord, item.lat), hdgToAttacker, nil, defOpts)
    item.form:WatchStrength(defThresh, onDefLoss)
    if defThresh > 0.10 then item.form:WatchStrength(0.10, onDefLoss) end
  end

  if GLSCO and GLSCO.battle and GLSCO.battle.tracker and GLSCO.battle.tracker.BroadcastNow then
    pcall(function() GLSCO.battle.tracker:BroadcastNow() end)
  end

  -- Periodic (5-10 min) forward advance (100-200 m) to clear structures + out-of-ammo resupply
  local curAtkDist = halfStandoff
  local curDefDist = halfStandoff
  local function isFormationOutOfAmmo(form)
    if not form or not form.combatants then return false, nil end
    local leadCoord = nil
    local checked = 0
    local empty = 0
    for _, comb in ipairs(form.combatants) do
      local grp = comb and comb.group
      if grp and grp.IsAlive and grp:IsAlive() then
        if not leadCoord and grp.GetCoordinate then leadCoord = grp:GetCoordinate() end
        local dcsGrp = grp.GetDCSObject and grp:GetDCSObject()
        if dcsGrp and dcsGrp.getUnits then
          for _, u in ipairs(dcsGrp:getUnits() or {}) do
            if u and u.isExist and u:isExist() and u.getLife and u:getLife() >= 1 then
              checked = checked + 1
              local ammo = u.getAmmo and u:getAmmo()
              local count = 0
              if type(ammo) == "table" then
                for _, a in ipairs(ammo) do count = count + (a.count or 0) end
              end
              if count == 0 then empty = empty + 1 end
            end
          end
        end
      end
    end
    return (checked > 0 and empty >= math.ceil(checked * 0.5)), leadCoord
  end

  local function refillFormationAmmo(sideId, form)
    local outOfAmmo, leadCoord = isFormationOutOfAmmo(form)
    if not outOfAmmo or not leadCoord then return end
    local truckTpl = RD.Templates.convoy and RD.Templates.convoy[sideId]
    if not truckTpl then return end
    RD._TicResupplySeq = (RD._TicResupplySeq or 0) + 1
    local alias = string.format("TIC_AMMO_%s_%d", sideName(sideId), RD._TicResupplySeq)
    local truckGrp = SPAWN:NewWithAlias(truckTpl, alias):SpawnFromCoordinate(leadCoord)
    if truckGrp then
      logInfo("TIC Ammo Refill spawned (%s) for out-of-ammo formation", alias)
      TIMER:New(function()
        pcall(function() if truckGrp and truckGrp:IsAlive() then truckGrp:Destroy() end end)
      end):Start(45)
    end
  end

  -- 3-Lane Tug-of-War Director (Stage 0 Clash -> Stage 1 Hold -> Stage 2 Fallback Assault -> Stage 3 Breakthrough)
  local atkFallbackBase = COORDINATE:New(
    (attacker.stagingCoord.x + midCoord.x) * 0.5,
    0,
    (attacker.stagingCoord.z + midCoord.z) * 0.5
  )
  local defFallbackBase = COORDINATE:New(
    (target.coord.x + midCoord.x) * 0.5,
    0,
    (target.coord.z + midCoord.z) * 0.5
  )

  local laneStates = {}
  for idx, lane in ipairs(lanes) do
    local af = atkForms[idx] and atkForms[idx].form or nil
    local df = defForms[idx] and defForms[idx].form or nil
    laneStates[idx] = {
      name          = lane.name,
      lat           = lane.lat,
      atkForm       = af,
      defForm       = df,
      stage         = 0, -- 0=Clash, 1=Hold/Reinforce, 2=FallbackAssault, 3=Breakthrough
      winner        = nil, -- "ATK" or "DEF"
      holdUntil     = 0,
      atkDismounted = false,
      defDismounted = false,
      midPoint      = offsetLateral(midCoord, lane.lat),
      atkFallback   = offsetLateral(atkFallbackBase, lane.lat),
      defFallback   = offsetLateral(defFallbackBase, lane.lat),
      atkClash      = offsetLateral(atkLineCoord, lane.lat),
      defClash      = offsetLateral(defLineCoord, lane.lat),
    }
  end

  attacker.ticDismounted = {}
  target.defDismounted   = {}

  local function getFormLeadCoord(form)
    if not form or not form.combatants then return nil end
    for _, comb in ipairs(form.combatants) do
      local grp = comb and comb.group
      if grp and grp.IsAlive and grp:IsAlive() and grp.GetCoordinate then
        return grp:GetCoordinate()
      end
    end
    return nil
  end

  local function dismountLaneInfantry(sideId, form, midPt, laneName, storeList)
    local iftTpl = RD.Templates.ift and RD.Templates.ift[sideId]
    local leadCoord = getFormLeadCoord(form)
    if not iftTpl or not leadCoord or not midPt then return false end
    local dist = leadCoord:Get2DDistance(midPt)
    if dist > 900 then return false end
    local hdg = leadCoord:HeadingTo(midPt)
    local dropCoord = leadCoord:Translate(25, hdg)
    RD._TicDismountSeq = (RD._TicDismountSeq or 0) + 1
    local alias = string.format("TIC_IFT_%s_%s_%d", sideName(sideId), laneName, RD._TicDismountSeq)
    local iftGrp = SPAWN:NewWithAlias(iftTpl, alias):SpawnFromCoordinate(dropCoord)
    if iftGrp and iftGrp:IsAlive() then
      local ag = ARMYGROUP:New(iftGrp)
      if ENUMS and ENUMS.ROE and ag.SetDefaultROE then ag:SetDefaultROE(ENUMS.ROE.OpenFire) end
      if ENUMS and ENUMS.AlarmState and ag.SetDefaultAlarmstate then ag:SetDefaultAlarmstate(ENUMS.AlarmState.Red) end
      local push = AUFTRAG:NewONGUARD(midPt)
      if ENUMS and ENUMS.ROE and push.SetROE then push:SetROE(ENUMS.ROE.OpenFire) end
      if ENUMS and ENUMS.AlarmState and push.SetAlarmState then push:SetAlarmState(ENUMS.AlarmState.Red) end
      ag:AddMission(push)
      table.insert(storeList, { grp = iftGrp, ag = ag })
      logInfo("TIC Lane %s: %s dismounted infantry (%s, dist=%.0f m) pushing to midpoint", laneName, sideName(sideId), alias, dist)
      return true
    end
    return false
  end

  local function formStrength(f)
    if not f then return 0 end
    local ok, s = pcall(function() return f.GetPercentAlive and f:GetPercentAlive() or 0 end)
    return ok and tonumber(s) or 0
  end

  local function moveForm(form, coord, hdg)
    if not form or not coord then return end
    local opts = GLSCO_WP_OPTIONS:New(nil, nil, nil, false, false, nil, 40, GLSCO_COMBATANT.ROE.KILL)
    pcall(function() form:MoveToCustomWP(coord, hdg, nil, opts) end)
  end

  local curAtkDist = halfStandoff
  local curDefDist = halfStandoff
  local nextAdvanceAt = timer.getTime() + math.random(RD.CONFIG.TIC_ADVANCE_MIN_SEC or 300, RD.CONFIG.TIC_ADVANCE_MAX_SEC or 600)

  local function stepTugOfWarLanes()
    if attacker.battleResolved then return end
    local now = timer.getTime()
    local doAdvance = (now >= nextAdvanceAt)
    if doAdvance then
      local stepM = math.random(RD.CONFIG.TIC_ADVANCE_MIN_M or 100, RD.CONFIG.TIC_ADVANCE_MAX_M or 200)
      curAtkDist = math.max(150, curAtkDist - stepM)
      curDefDist = math.max(150, curDefDist - stepM)
      nextAdvanceAt = now + math.random(RD.CONFIG.TIC_ADVANCE_MIN_SEC or 300, RD.CONFIG.TIC_ADVANCE_MAX_SEC or 600)
    end

    local atkBreak, defBreak = 0, 0
    for _, ls in ipairs(laneStates) do
      local atkStr = formStrength(ls.atkForm)
      local defStr = formStrength(ls.defForm)

      if not ls.atkDismounted and ls.atkForm and atkStr > 0 then
        if dismountLaneInfantry(attacker.owner, ls.atkForm, ls.midPoint, ls.name, attacker.ticDismounted) then
          ls.atkDismounted = true
        end
      end
      if not ls.defDismounted and ls.defForm and defStr > 0 then
        if dismountLaneInfantry(target.owner, ls.defForm, ls.midPoint, ls.name, target.defDismounted) then
          ls.defDismounted = true
        end
      end

      if doAdvance then
        if ls.atkForm then refillFormationAmmo(attacker.owner, ls.atkForm) end
        if ls.defForm then refillFormationAmmo(target.owner, ls.defForm) end
      end

      if ls.stage == 0 then
        -- Stage 0: Frontline Clash (50% fallback trigger)
        if atkStr <= 0.50 and defStr > 0.50 then
          ls.stage = 1
          ls.winner = "DEF"
          ls.holdUntil = now + 90
          moveForm(ls.atkForm, ls.atkFallback, hdgToAttacker)
          moveForm(ls.defForm, ls.defClash, hdgToAttacker)
          logInfo("TIC Lane %s (%s->%s): DEF won clash (atk=%.0f%%), ATK falling back", ls.name, attacker.name, target.name, atkStr * 100)
        elseif defStr <= 0.50 and atkStr > 0.50 then
          ls.stage = 1
          ls.winner = "ATK"
          ls.holdUntil = now + 90
          moveForm(ls.defForm, ls.defFallback, hdgToTarget)
          moveForm(ls.atkForm, ls.atkClash, hdgToTarget)
          logInfo("TIC Lane %s (%s->%s): ATK won clash (def=%.0f%%), DEF falling back", ls.name, attacker.name, target.name, defStr * 100)
        elseif doAdvance then
          ls.atkClash = offsetLateral(midCoord:Translate(curAtkDist, hdgToAttacker), ls.lat)
          ls.defClash = offsetLateral(midCoord:Translate(curDefDist, hdgToTarget), ls.lat)
          moveForm(ls.atkForm, ls.atkClash, hdgToTarget)
          moveForm(ls.defForm, ls.defClash, hdgToAttacker)
        end
      elseif ls.stage == 1 then
        -- Stage 1: Hold & Reinforce -> push into Stage 2 (Fallback Assault)
        if now >= ls.holdUntil then
          ls.stage = 2
          if ls.winner == "ATK" then
            moveForm(ls.atkForm, ls.defFallback, hdgToTarget)
          else
            moveForm(ls.defForm, ls.atkFallback, hdgToAttacker)
          end
          logInfo("TIC Lane %s (%s->%s): %s pushing Fallback Assault (Stage 2)", ls.name, attacker.name, target.name, tostring(ls.winner))
        end
      elseif ls.stage == 2 then
        -- Stage 2: Fallback Assault (40% repel counter-attack or 35% breakthrough)
        if ls.winner == "ATK" then
          if defStr <= 0.35 then
            ls.stage = 3
            moveForm(ls.atkForm, offsetLateral(target.coord, ls.lat), hdgToTarget)
            logInfo("TIC Lane %s (%s->%s): ATK BREAKTHROUGH!", ls.name, attacker.name, target.name)
          elseif atkStr <= 0.40 and defStr > 0.40 then
            ls.stage = 0
            ls.winner = nil
            moveForm(ls.atkForm, ls.atkClash, hdgToTarget)
            moveForm(ls.defForm, ls.defClash, hdgToAttacker)
            logInfo("TIC Lane %s (%s->%s): DEF repelled Fallback Assault -> counter-attack to Stage 0!", ls.name, attacker.name, target.name)
          end
        else
          if atkStr <= 0.35 then
            ls.stage = 3
            moveForm(ls.defForm, offsetLateral(attacker.stagingCoord, ls.lat), hdgToAttacker)
            logInfo("TIC Lane %s (%s->%s): DEF BREAKTHROUGH!", ls.name, attacker.name, target.name)
          elseif defStr <= 0.40 and atkStr > 0.40 then
            ls.stage = 0
            ls.winner = nil
            moveForm(ls.atkForm, ls.atkClash, hdgToTarget)
            moveForm(ls.defForm, ls.defClash, hdgToAttacker)
            logInfo("TIC Lane %s (%s->%s): ATK repelled Fallback Assault -> counter-attack to Stage 0!", ls.name, attacker.name, target.name)
          end
        end
      end

      if ls.stage == 3 then
        if ls.winner == "ATK" then atkBreak = atkBreak + 1 else defBreak = defBreak + 1 end
      end
    end

    if atkBreak >= 3 then
      resolveBattle(attacker.owner)
      return
    elseif defBreak >= 3 then
      resolveBattle(target.owner)
      return
    end
  end

  local function scheduleNextTicSupport()
    if attacker.battleResolved then return end
    attacker._ticSupportTimer = TIMER:New(function()
      if attacker.battleResolved then return end
      stepTugOfWarLanes()
      if not attacker.battleResolved then
        scheduleNextTicSupport()
      end
    end)
    attacker._ticSupportTimer:Start(30)
  end
  scheduleNextTicSupport()

  RD.OnCampaignEvent("TIC_STARTED", target, { attacker = attacker })
  RD.RequestSave("assault_started_" .. target.name)
end

RD._DeliveredConvoyGroups = RD._DeliveredConvoyGroups or {} -- groupName -> timestamp when delivered/staged safely
RD._DeliveredConvoyGroupsPrunedAt = RD._DeliveredConvoyGroupsPrunedAt or 0

-- [RD] drop stale delivered-convoy timestamps so the table stays bounded in long sessions
function RD.PruneDeliveredConvoyGroups()
  local now = timer.getTime()
  local ttl = RD.CONFIG.DELIVERED_CONVOY_TTL_SEC or 3600
  if (now - (RD._DeliveredConvoyGroupsPrunedAt or 0)) < 60 then return end
  RD._DeliveredConvoyGroupsPrunedAt = now
  for name, ts in pairs(RD._DeliveredConvoyGroups) do
    if type(ts) ~= "number" or (now - ts) > ttl then
      RD._DeliveredConvoyGroups[name] = nil
    end
  end
end

-- [RD] mission lifecycle helpers: activeMissions retained closures forever before
-- these removers existed (helo CAS/assault, convoys, neutral captures).
function RD.RemoveActiveMission(attacker, handle)
  if not (attacker and handle and attacker.activeMissions) then return end
  for i = #attacker.activeMissions, 1, -1 do
    if attacker.activeMissions[i] == handle then
      table.remove(attacker.activeMissions, i)
    end
  end
end

function RD.RemoveConvoyMission(attacker, handle)
  if not (attacker and handle and attacker.convoyMissions) then return end
  for i = #attacker.convoyMissions, 1, -1 do
    if attacker.convoyMissions[i] == handle then
      table.remove(attacker.convoyMissions, i)
    end
  end
end

function RD.DispatchNextHeloAssault(attacker, target)
  local sideId = attacker.owner
  local heloTpl = RD.Templates.helo and RD.Templates.helo[sideId]
  local iftTpl  = RD.Templates.ift  and RD.Templates.ift[sideId]
  if not heloTpl or not iftTpl then
    logWarn("Attacker %s missing HELOTRANSPORT or IFT template for helo link -> %s; skipping straight to LaunchTIC.", attacker.name, target.name)
    RD.LaunchTIC(attacker, target)
    return
  end

  local waveIdx = attacker.convoysProduced or 1
  RD._AssaultHeloSeq = (RD._AssaultHeloSeq or 0) + 1
  local seq = string.format("%s_%s_%d_%d_%d", attacker.name, target.name, attacker.epoch or 0, waveIdx, RD._AssaultHeloSeq)
  local heloAlias = "ASSAULT_HELO_" .. seq
  local iftAlias  = "ASSAULT_IFT_" .. seq

  local heloGrp
  local spawnAb = nil
  if attacker.kind == "AIRBASE" and attacker.airbase then
    spawnAb = attacker.airbase
    heloGrp = SPAWN:NewWithAlias(heloTpl, heloAlias):SpawnAtAirbase(attacker.airbase, SPAWN.Takeoff.Hot)
  elseif attacker.kind == "FARP" then
    local ab = AIRBASE:FindByName(attacker.name)
    if ab then
      spawnAb = ab
      heloGrp = SPAWN:NewWithAlias(heloTpl, heloAlias):SpawnAtAirbase(ab, SPAWN.Takeoff.Hot)
    end
  end
  if not heloGrp then
    local landH = (attacker.coord and attacker.coord.GetLandHeight and attacker.coord:GetLandHeight()) or 0
    local hoverVec3 = { x = attacker.coord.x, y = landH + 60, z = attacker.coord.z }
    heloGrp = SPAWN:NewWithAlias(heloTpl, heloAlias):SpawnFromVec3(hoverVec3)
  end

  local function checkHeloStagingComplete()
    if attacker.state ~= "BUILD" and attacker.state ~= "STAGING" then return end
    if attacker.convoysProduced >= RD.CONFIG.CONVOYS_PER_ATTACK
       and (attacker.convoysArrived + attacker.convoysLost) >= RD.CONFIG.CONVOYS_PER_ATTACK then
      for _, sg in ipairs(attacker.heloStagedGroups or {}) do
        pcall(function() if sg.ag and sg.ag.Stop then sg.ag:Stop() end end)
        pcall(function() if sg.grp and sg.grp:IsAlive() then sg.grp:Destroy() end end)
      end
      attacker.heloStagedGroups = {}
      for _, cm in ipairs(attacker.convoyMissions or {}) do
        pcall(function() if cm.Cancel then cm:Cancel() end end)
        if RD.RemoveActiveMission then RD.RemoveActiveMission(attacker, cm) end
      end
      attacker.convoyMissions = {}
      if attacker.convoysArrived >= 1 then
        RD.LaunchTIC(attacker, target)
      else
        logWarn("All assault helos lost for %s -> %s; aborting attack & granting counter-attack window.", attacker.name, target.name)
        attacker.targetName = nil
        target.attackerName = nil
        attacker.state = "COOLDOWN"
        attacker.cooldownRemaining = math.max(3, (RD.CONFIG.COOLDOWN_TICKS or 1) * 3)
        attacker.convoysProduced = 0
        attacker.convoysArrived  = 0
        attacker.convoysLost     = 0
        target.state = "IDLE"
        target.counterAttackTarget = attacker.name
        target.counterAttackUntilTick = (RD.HeartbeatTicks or 0) + 3
        RD.RequestSave("helo_all_lost_" .. attacker.name)
      end
    end
  end

  if not heloGrp then
    logWarn("Failed to spawn assault helo %s for %s -> %s", heloTpl, attacker.name, target.name)
    attacker.convoysLost = attacker.convoysLost + 1
    checkHeloStagingComplete()
    return
  end

  -- Make assault helo invisible to AI (SAMs/AAA/fighters) so it reliably reaches dropCoord
  pcall(function()
    if heloGrp.CommandSetInvisible then
      heloGrp:CommandSetInvisible(true)
    else
      heloGrp:SetCommand({ id = "SetInvisible", params = { value = true } })
    end
  end)

  local hdgToTarget = attacker.coord:HeadingTo(target.coord)
  local latOffset = (waveIdx - 2) * 120 -- -120m, 0m, +120m
  local dropCoord = attacker.stagingCoord
  if latOffset ~= 0 then
    local latHdg = (hdgToTarget + (latOffset < 0 and -90 or 90) + 360) % 360
    dropCoord = dropCoord:Translate(math.abs(latOffset), latHdg)
  end

  local cruiseSpeedKmh = 150
  local curCoord = heloGrp:GetCoordinate()
  local curLandH = (curCoord and curCoord.GetLandHeight and curCoord:GetLandHeight()) or 0
  local dropLandH = (dropCoord and dropCoord.GetLandHeight and dropCoord:GetLandHeight()) or 0
  local isAirborne = heloGrp.InAir and heloGrp:InAir() or false

  local wpStart
  if not isAirborne and spawnAb then
    local abCoord = spawnAb:GetCoordinate()
    wpStart = abCoord:WaypointAir(
      COORDINATE.WaypointAltType.BARO,
      COORDINATE.WaypointType.TakeOffParkingHot,
      COORDINATE.WaypointAction.FromParkingAreaHot,
      0,
      true,
      spawnAb
    )
  else
    local startCoord = COORDINATE:NewFromVec3({ x = curCoord.x, y = curLandH + 80, z = curCoord.z })
    wpStart = startCoord:WaypointAirTurningPoint(COORDINATE.WaypointAltType.BARO, cruiseSpeedKmh)
  end

  local wpHoverCoord = COORDINATE:NewFromVec3({ x = dropCoord.x, y = dropLandH + 60, z = dropCoord.z })
  local wpDrop = wpHoverCoord:WaypointAirTurningPoint(COORDINATE.WaypointAltType.BARO, cruiseSpeedKmh)
  heloGrp:Route({ wpStart, wpDrop })

  attacker.convoyMissions = attacker.convoyMissions or {}
  attacker.heloStagedGroups = attacker.heloStagedGroups or {}

  local finalized = false
  local pollTimer = nil
  local activeNotified = false
  local distToDrop = (curCoord and dropCoord) and curCoord:Get2DDistance(dropCoord) or 30000
  local timeoutSec = math.max(1800, math.ceil((distToDrop / 25) * 2 + 300)) -- min 30 min, scales with distance
  local deadline = timer.getTime() + timeoutSec

  local function stopPollTimer()
    if pollTimer then
      pcall(function() pollTimer:Stop() end)
      pollTimer = nil
    end
  end

  local missionHandle
  missionHandle = {
    -- [RD] contract required by RD.HandOverZone (it checks GetOpsGroups before Cancel)
    GetOpsGroups = function() return {} end,
    Cancel = function()
      if finalized then return end
      finalized = true
      stopPollTimer()
      pcall(function() if heloGrp and heloGrp.IsAlive and heloGrp:IsAlive() then heloGrp:Destroy() end end)
      if RD.RemoveActiveMission then RD.RemoveActiveMission(attacker, missionHandle) end
    end
  }
  table.insert(attacker.convoyMissions, missionHandle)
  if attacker.activeMissions then
    table.insert(attacker.activeMissions, missionHandle)
  end

  local function finalizeHeloMission()
    if RD.RemoveActiveMission then RD.RemoveActiveMission(attacker, missionHandle) end
  end

  local function onHeloLost()
    if finalized then return end
    finalized = true
    stopPollTimer()
    finalizeHeloMission()
    attacker.convoysLost = attacker.convoysLost + 1
    if not RD._DeliveredConvoyGroups[heloAlias] then
      RD.OnCampaignEvent("CONVOY_DESTROYED", target, { groupName = heloAlias, from = attacker.name, to = target.name })
    end
    checkHeloStagingComplete()
  end

  local function onHeloArrived()
    if finalized then return end
    if not heloGrp or not heloGrp.IsAlive or not heloGrp:IsAlive() then
      onHeloLost()
      return
    end
    finalized = true
    stopPollTimer()
    finalizeHeloMission()
    local iftGrp = SPAWN:NewWithAlias(iftTpl, iftAlias):SpawnFromCoordinate(dropCoord)
    if iftGrp and iftGrp:IsAlive() then
      local ag = ARMYGROUP:New(iftGrp)
      if ENUMS and ENUMS.ROE and ag.SetDefaultROE then ag:SetDefaultROE(ENUMS.ROE.OpenFire) end
      if ENUMS and ENUMS.AlarmState and ag.SetDefaultAlarmstate then ag:SetDefaultAlarmstate(ENUMS.AlarmState.Red) end
      local guard = AUFTRAG:NewONGUARD(dropCoord)
      if ENUMS and ENUMS.ROE and guard.SetROE then guard:SetROE(ENUMS.ROE.OpenFire) end
      if ENUMS and ENUMS.AlarmState and guard.SetAlarmState then guard:SetAlarmState(ENUMS.AlarmState.Red) end
      ag:AddMission(guard)
      table.insert(attacker.heloStagedGroups, { grp = iftGrp, ag = ag })
    end
    RD._DeliveredConvoyGroups[heloAlias] = timer.getTime()
    RD.OnCampaignEvent("CONVOY_DELIVERED", target, { groupName = heloAlias, from = attacker.name, to = target.name })
    attacker.convoysArrived = attacker.convoysArrived + 1
    logInfo("Helo %d/%d dropped IFT (%s) at staging for %s -> %s",
      attacker.convoysArrived, RD.CONFIG.CONVOYS_PER_ATTACK, iftAlias, attacker.name, target.name)
    -- Clean despawn shortly after arrival/drop so helos never redirect to distant airbases
    TIMER:New(function()
      pcall(function() if heloGrp and heloGrp:IsAlive() then heloGrp:Destroy() end end)
    end):Start(3)
    checkHeloStagingComplete()
  end

  pollTimer = TIMER:New(function()
    if finalized then stopPollTimer(); return end
    if not heloGrp or not heloGrp.IsAlive or not heloGrp:IsAlive() then
      onHeloLost()
      return
    end
    if timer.getTime() > deadline then
      logWarn("Assault helo %s timed out en route to staging for %s -> %s", heloAlias, attacker.name, target.name)
      pcall(function() heloGrp:Destroy() end)
      onHeloLost()
      return
    end
    local c = heloGrp:GetCoordinate()
    if c then
      -- [RD] fire only once the helo is actually airborne or has left its spawn point
      -- (the old `c:Get2DDistance(dropCoord) > 0` was always true on the first tick).
      local inAir = (heloGrp.InAir and heloGrp:InAir()) or false
      local movedFromSpawn = curCoord and (c:Get2DDistance(curCoord) > 250) or false
      if not activeNotified and (inAir or movedFromSpawn) then
        activeNotified = true
        pcall(function()
          RD.OnCampaignEvent("STAGING_CONVOY_ACTIVE", target, {
            attacker  = attacker,
            groupName = heloAlias,
            coord     = c,
          })
        end)
      end
      if c:Get2DDistance(dropCoord) <= 250 then
        onHeloArrived()
      end
    end
  end)
  pollTimer:Start(2, 2)

  logInfo("Helo assault %d/%d dispatched (%s, invisible=true): %s -> %s",
    waveIdx, RD.CONFIG.CONVOYS_PER_ATTACK, heloAlias, attacker.name, target.name)
end

function RD.DispatchNextConvoy(attacker, target)
  if RD.RestartDraining then
    logInfo("Session restart draining: skipping new convoy/assault helo for %s -> %s",
      attacker and attacker.name or "?", target and target.name or "?")
    return
  end
  if RD.CONFIG.HELO_ONLY_LOGISTICS or (attacker and target and attacker.heloNeighbors and attacker.heloNeighbors[target.name]) then
    RD.DispatchNextHeloAssault(attacker, target)
    return
  end
  if RD.EnsureZoneBrigade then RD.EnsureZoneBrigade(attacker) end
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
            local grp = og.GetGroup and og:GetGroup()
            if grp then
              local gName = grp.GetName and grp:GetName()
              if gName then
                RD._DeliveredConvoyGroups[gName] = timer.getTime()
                RD.OnCampaignEvent("CONVOY_DELIVERED", target, { groupName = gName, from = attacker.name, to = target.name })
              end
              grp:Destroy()
            end
          end
          cm:Cancel()
        end)
        if RD.RemoveActiveMission then RD.RemoveActiveMission(attacker, cm) end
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
        RD.RequestSave("convoy_all_lost_" .. attacker.name)
      end
    end
  end

  local spawnedConvoyGroupName = nil
  function mission:OnAfterStarted()
    pcall(function()
      for _, og in ipairs(self:GetOpsGroups() or {}) do
        local grp = og.GetGroup and og:GetGroup()
        if grp and grp:IsAlive() then
          spawnedConvoyGroupName = grp:GetName()
          RD.OnCampaignEvent("STAGING_CONVOY_ACTIVE", target, {
            attacker  = attacker,
            groupName = spawnedConvoyGroupName,
            coord     = grp:GetCoordinate(),
          })
          break
        end
      end
    end)
  end

  function mission:OnAfterExecuting()
    attacker.convoysArrived = attacker.convoysArrived + 1
    logInfo("Convoy %d/%d arrived at staging for %s -> %s",
      attacker.convoysArrived, RD.CONFIG.CONVOYS_PER_ATTACK, attacker.name, target.name)
    checkStagingComplete()
  end

  function mission:OnAfterFailed()
    attacker.convoysLost = attacker.convoysLost + 1
    if spawnedConvoyGroupName and not RD._DeliveredConvoyGroups[spawnedConvoyGroupName] then
      RD.OnCampaignEvent("CONVOY_DESTROYED", target, { groupName = spawnedConvoyGroupName, from = attacker.name, to = target.name })
    end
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
      target.supply = math.min(target.supply or 0, RD.CONFIG.INITIAL_SUPPLY or 50)
      target.state = "COOLDOWN"
      target.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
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
    -- [RD] destroy the light-assault IFT group and release the active mission handle
    pcall(function() if iftGroup and iftGroup:IsAlive() then iftGroup:Destroy() end end)
    if RD.RemoveActiveMission then RD.RemoveActiveMission(attacker, mission) end
    target.attackerName = nil
    attacker.state = "COOLDOWN"
    attacker.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
    RD.UpdateMapLabels()
    RD.RequestSave((success and "ift_capture_" or "ift_failed_") .. target.name)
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
  RD.RequestSave("ift_assault_" .. attacker.name)
end

RD._HeloInterdictionToggle = RD._HeloInterdictionToggle or {}
RD._HeloInterdictionSeq    = RD._HeloInterdictionSeq or 0

function RD.FindClosestHeloLaunchZone(sideId, targetCoord)
  if not targetCoord then return nil, nil end
  local maxDist = RD.CONFIG.HELO_BAI_MAX_DIST_M or 60000
  local bestZone, bestCoord, bestDist = nil, nil, math.huge
  for _, z in ipairs(RD.ZoneList) do
    if z.owner == sideId and not z.lowSupply then
      local padCoord = nil
      if z.kind == "AIRBASE" and z.airbase then
        padCoord = z.coord
      elseif z.kind == "FARP" then
        padCoord = z.coord
      elseif z.kind == "FOB" and z.upgradeStatics and z.upgradeStatics[3] then
        local st = z.upgradeStatics[3]
        if st.IsAlive and st:IsAlive() then
          padCoord = (st.GetCoordinate and st:GetCoordinate()) or z.coord
        end
      end
      if padCoord then
        local d = padCoord:Get2DDistance(targetCoord)
        if d <= maxDist and d < bestDist then
          bestDist = d
          bestZone = z
          bestCoord = padCoord
        end
      end
    end
  end
  return bestZone, bestCoord
end

function RD.DispatchHeloInterdiction(sideId, targetZone, targetGroup, targetCoord)
  local launchZone, launchCoord = RD.FindClosestHeloLaunchZone(sideId, targetCoord)
  if not launchZone or not launchCoord then
    return false, nil, nil, "no_helo_pad_in_range"
  end

  local atkTpl  = RD.Templates.heloAttack and RD.Templates.heloAttack[sideId]
  local trnTpl  = RD.Templates.helo and RD.Templates.helo[sideId]
  local iftTpl  = RD.Templates.ift and RD.Templates.ift[sideId]
  local canAmbush = (trnTpl ~= nil) and (iftTpl ~= nil)

  local prevMode = RD._HeloInterdictionToggle[sideId]
  local mode = (prevMode == "BAI" and canAmbush) and "AMBUSH" or (atkTpl and "BAI" or (canAmbush and "AMBUSH" or nil))
  if not mode then
    return false, nil, nil, "no_helo_templates"
  end
  RD._HeloInterdictionToggle[sideId] = mode
  RD._HeloInterdictionSeq = (RD._HeloInterdictionSeq or 0) + 1
  local seq = RD._HeloInterdictionSeq

  local function findFriendlyHomeAirbase()
    if launchZone.kind == "AIRBASE" and launchZone.airbase then
      return launchZone.airbase
    elseif launchZone.kind == "FARP" then
      local ab = AIRBASE:FindByName(launchZone.name)
      if ab then return ab end
    end
    local bestAb, bestD = nil, math.huge
    for _, z in ipairs(RD.ZoneList) do
      if z.owner == sideId and z.kind == "AIRBASE" and z.airbase then
        local d = launchCoord:Get2DDistance(z.coord)
        if d < bestD then bestD, bestAb = d, z.airbase end
      end
    end
    return bestAb
  end

  local function spawnHeloAtLaunch(tpl, alias)
    if launchZone.kind == "AIRBASE" and launchZone.airbase then
      return SPAWN:NewWithAlias(tpl, alias):SpawnAtAirbase(launchZone.airbase, SPAWN.Takeoff.Hot)
    elseif launchZone.kind == "FARP" then
      local ab = AIRBASE:FindByName(launchZone.name)
      if ab then
        return SPAWN:NewWithAlias(tpl, alias):SpawnAtAirbase(ab, SPAWN.Takeoff.Hot)
      end
    end
    -- Static FOB helipad has no DCS AIRBASE parking; spawn airborne at +40m AGL over the pad
    local landH = (launchCoord.GetLandHeight and launchCoord:GetLandHeight()) or 0
    local hoverVec3 = { x = launchCoord.x, y = landH + 40, z = launchCoord.z }
    return SPAWN:NewWithAlias(tpl, alias):SpawnFromVec3(hoverVec3)
  end

  local homeAb = findFriendlyHomeAirbase()

  if mode == "BAI" then
    local alias = string.format("HELO_BAI_%s_%d", sideName(sideId), seq)
    local heloGrp = spawnHeloAtLaunch(atkTpl, alias)
    if not heloGrp then return false, nil, nil, "spawn_failed" end

    local fg = FLIGHTGROUP:New(heloGrp)
    if homeAb and fg.SetHomebase then fg:SetHomebase(homeAb) end
    local targetLandM = (targetCoord.GetLandHeight and targetCoord:GetLandHeight()) or 0
    local altFt = math.max(1500, math.floor(targetLandM * 3.28084) + 800)
    local auftrag
    if targetGroup and targetGroup:IsAlive() then
      auftrag = AUFTRAG:NewBAI(targetGroup, altFt)
    else
      local zSearch = ZONE_RADIUS:New(string.format("HELO_BAI_Z_%d", seq), targetCoord:GetVec2(), 3500)
      auftrag = AUFTRAG:NewCASENHANCED(zSearch, altFt, 110, 8)
      if auftrag.SetDuration then auftrag:SetDuration(900) end
    end
    if ENUMS and ENUMS.ROE and auftrag.SetROE then auftrag:SetROE(ENUMS.ROE.OpenFire) end
    if ENUMS and ENUMS.ROT and auftrag.SetROT then auftrag:SetROT(ENUMS.ROT.EvadeFire) end
    function auftrag:OnAfterExecuting()
      if fg.SetDespawnAfterLanding then fg:SetDespawnAfterLanding() end
    end
    fg:AddMission(auftrag)
    logInfo("Helo BAI dispatched from %s (%s) -> %s (alt=%d ft)", launchZone.name, sideName(sideId), targetZone and targetZone.name or "convoy", altFt)
    return true, auftrag, "BAI", launchZone.name
  else
    -- AMBUSH: HELOTRANSPORT flies to ambushCoord ahead of convoy, hovers to deploy IFT squad, then RTBs
    local destCoord = (targetZone and targetZone.coord) or targetCoord
    local mid = COORDINATE:New(targetCoord.x * 0.65 + destCoord.x * 0.35, 0, targetCoord.z * 0.65 + destCoord.z * 0.35)
    local road = mid:GetClosestPointToRoad() or mid
    local hdg = road:HeadingTo(destCoord)
    local ambushCoord = road:Translate(math.min(20, RD.CONFIG.AMBUSH_ROAD_OFFSET_M or 20), (hdg + 90) % 360)

    local iftAlias  = string.format("AMBUSH_IFT_%s_%d", sideName(sideId), seq)
    local heloAlias = string.format("AMBUSH_HELO_%s_%d", sideName(sideId), seq)
    local heloGrp = spawnHeloAtLaunch(trnTpl, heloAlias)
    if not heloGrp then
      return false, nil, nil, "ambush_spawn_failed"
    end

    local fg = FLIGHTGROUP:New(heloGrp)
    if homeAb and fg.SetHomebase then fg:SetHomebase(homeAb) end
    local auftrag = AUFTRAG:NewHOVER(ambushCoord, 50, 15, 110, 500)
    auftrag._rdAmbushIftAlias = iftAlias
    function auftrag:OnAfterExecuting()
      if fg.SetDespawnAfterLanding then fg:SetDespawnAfterLanding() end
    end
    local armed = false
    local function armAmbush()
      if armed then return end
      if not heloGrp or not heloGrp.IsAlive or not heloGrp:IsAlive() then return end
      armed = true
      auftrag._rdAmbushDeployed = true
      local iftGrp = SPAWN:NewWithAlias(iftTpl, iftAlias):SpawnFromCoordinate(ambushCoord)
      if iftGrp and iftGrp:IsAlive() then
        local ag = ARMYGROUP:New(iftGrp)
        if ENUMS and ENUMS.ROE and ag.SetDefaultROE then ag:SetDefaultROE(ENUMS.ROE.OpenFire) end
        if ENUMS and ENUMS.AlarmState and ag.SetDefaultAlarmstate then ag:SetDefaultAlarmstate(ENUMS.AlarmState.Red) end
        local guard = AUFTRAG:NewONGUARD(ambushCoord)
        if ENUMS and ENUMS.ROE and guard.SetROE then guard:SetROE(ENUMS.ROE.OpenFire) end
        if ENUMS and ENUMS.AlarmState and guard.SetAlarmState then guard:SetAlarmState(ENUMS.AlarmState.Red) end
        ag:AddMission(guard)
        logInfo("Helo AMBUSH dropped IFT (%s) at %s", iftAlias, targetZone and targetZone.name or "road")
        TIMER:New(function()
          pcall(function() if ag then ag:Stop() end end)
          pcall(function() if iftGrp and iftGrp:IsAlive() then iftGrp:Destroy() end end)
        end):Start(RD.CONFIG.AMBUSH_TTL_SEC or 1800)
      end
    end
    function auftrag:OnAfterSuccess() armAmbush() end
    fg:AddMission(auftrag)
    logInfo("Helo AMBUSH (HELOTRANSPORT->IFT) dispatched from %s (%s) -> %s", launchZone.name, sideName(sideId), targetZone and targetZone.name or "convoy")
    return true, auftrag, "AMBUSH", launchZone.name
  end
end

function RD.AttachCASSpotter(airGroup)
  if not airGroup or not GLSCO or not GLSCO.battle or not GLSCO_SPOTTER then return end
  if airGroup._rdSpotterAttached then return end
  airGroup._rdSpotterAttached = true
  pcall(function()
    GLSCO_SPOTTER:New(airGroup, GLSCO.battle):StartSpotting(6, 8, 45, 0.80)
  end)
end

function RD.DispatchHeloCAS(sideId, targetZone, battleCoord)
  local centerCoord = battleCoord or (targetZone and (targetZone.battleMidCoord or targetZone.coord))
  if not centerCoord then return false, nil, nil, "no_target_coord" end

  local atkTpl = RD.Templates.heloAttack and RD.Templates.heloAttack[sideId]
  if not atkTpl then return false, nil, nil, "no_attack_helo_template" end

  local launchZone, launchCoord = RD.FindClosestHeloLaunchZone(sideId, centerCoord)
  if not launchZone or not launchCoord then
    return false, nil, nil, "no_helo_pad_in_range"
  end

  RD._HeloInterdictionSeq = (RD._HeloInterdictionSeq or 0) + 1
  local seq = RD._HeloInterdictionSeq
  local alias = string.format("HELO_CAS_%s_%d", sideName(sideId), seq)

  local heloGrp = nil
  local spawnAb = nil
  if launchZone.kind == "AIRBASE" and launchZone.airbase then
    spawnAb = launchZone.airbase
    heloGrp = SPAWN:NewWithAlias(atkTpl, alias):SpawnAtAirbase(launchZone.airbase, SPAWN.Takeoff.Hot)
  elseif launchZone.kind == "FARP" then
    local ab = AIRBASE:FindByName(launchZone.name)
    if ab then
      spawnAb = ab
      heloGrp = SPAWN:NewWithAlias(atkTpl, alias):SpawnAtAirbase(ab, SPAWN.Takeoff.Hot)
    end
  end
  if not heloGrp then
    local landH = (launchCoord.GetLandHeight and launchCoord:GetLandHeight()) or 0
    heloGrp = SPAWN:NewWithAlias(atkTpl, alias):SpawnFromVec3({ x = launchCoord.x, y = landH + 60, z = launchCoord.z })
  end
  if not heloGrp then
    return false, nil, nil, "spawn_failed"
  end

  local homeAb = spawnAb
  if not homeAb then
    local bestD = math.huge
    for _, z in ipairs(RD.ZoneList) do
      if z.owner == sideId and (z.kind == "AIRBASE" or z.kind == "FARP") and z.coord then
        local abObj = z.airbase or AIRBASE:FindByName(z.name)
        if abObj then
          local d = launchCoord:Get2DDistance(z.coord)
          if d < bestD then bestD, homeAb = d, abObj end
        end
      end
    end
  end

  pcall(function()
    if heloGrp.OptionROEOpenFire then heloGrp:OptionROEOpenFire() end
    if heloGrp.OptionROTEvadeFire then heloGrp:OptionROTEvadeFire() end
  end)

  local standoffDist = math.min(3500, math.max(1500, centerCoord:Get2DDistance(launchCoord) * 0.4))
  local hdgBack = centerCoord:HeadingTo(launchCoord)
  local hoverCoord = centerCoord:Translate(standoffDist, hdgBack)
  local hoverLandH = (hoverCoord.GetLandHeight and hoverCoord:GetLandHeight()) or 0
  local casAltAglM = 200 -- ~650 ft AGL for clear LOS over trees/terrain
  local cruiseSpeedKmh = 160

  local curCoord = heloGrp:GetCoordinate()
  local curLandH = (curCoord and curCoord.GetLandHeight and curCoord:GetLandHeight()) or 0
  local isAirborne = heloGrp.InAir and heloGrp:InAir() or false

  local wpStart
  if not isAirborne and spawnAb then
    local abCoord = spawnAb:GetCoordinate()
    wpStart = abCoord:WaypointAir(
      COORDINATE.WaypointAltType.BARO,
      COORDINATE.WaypointType.TakeOffParkingHot,
      COORDINATE.WaypointAction.FromParkingAreaHot,
      0,
      true,
      spawnAb
    )
  else
    local startCoord = COORDINATE:NewFromVec3({ x = curCoord.x, y = curLandH + 80, z = curCoord.z })
    wpStart = startCoord:WaypointAirTurningPoint(COORDINATE.WaypointAltType.BARO, cruiseSpeedKmh)
  end

  local orbitTask = heloGrp:TaskOrbitCircle(casAltAglM, 25, hoverCoord)
  local wpHoverCoord = COORDINATE:NewFromVec3({ x = hoverCoord.x, y = hoverLandH + casAltAglM, z = hoverCoord.z })
  local wpHover = wpHoverCoord:WaypointAirTurningPoint(
    COORDINATE.WaypointAltType.BARO,
    cruiseSpeedKmh,
    orbitTask and { orbitTask } or {}
  )
  heloGrp:Route({ wpStart, wpHover })

  local function collectEnemyTicGroups()
    local list = {}
    local enemySide = (sideId == coalition.side.BLUE) and coalition.side.RED or coalition.side.BLUE
    local forms = {}
    if targetZone then
      if targetZone.owner == enemySide and targetZone.defFormations then
        for _, f in ipairs(targetZone.defFormations) do table.insert(forms, f) end
      end
      if targetZone.attackerName and RD.Zones[targetZone.attackerName] then
        local atkZ = RD.Zones[targetZone.attackerName]
        if atkZ.owner == enemySide and atkZ.ticFormations then
          for _, f in ipairs(atkZ.ticFormations) do table.insert(forms, f) end
        end
      end
      if targetZone.owner == enemySide and targetZone.ticFormations then
        for _, f in ipairs(targetZone.ticFormations) do table.insert(forms, f) end
      end
    end
    for _, f in ipairs(forms) do
      for _, comb in ipairs(f.combatants or {}) do
        local g = comb and comb.group
        if g and g.IsAlive and g:IsAlive() then
          table.insert(list, g)
        end
      end
    end
    return list
  end

  local stopped = false
  local arrived = false
  local onStationUntil = nil
  local distToHover = (curCoord and hoverCoord) and curCoord:Get2DDistance(hoverCoord) or 30000
  local transitDeadline = timer.getTime() + math.max(1200, math.ceil((distToHover / 25) * 2 + 300))
  local feedInterval = RD.CONFIG.HELO_CAS_FEED_SEC or 15
  local reattackInterval = RD.CONFIG.HELO_CAS_REATTACK_SEC or 60
  local lastFeedTime = 0
  local lastAttackTime = 0
  local casTimer = nil
  local casHandle
  local callbackFired = false

  -- [RD] Notify RD_Missions (which stores this handle as m.auftrag) when the sortie
  -- really ends, so the CAS mission leaves AI_ACTIVE and frees its slot.
  local function fireCasCallback(eventName)
    if callbackFired then return end
    callbackFired = true
    local fn = casHandle and casHandle[eventName]
    if fn then
      pcall(fn, casHandle, "Done", eventName, "Done")
    end
  end

  local function stopCas(sendRtb, outcome)
    if stopped then return end
    stopped = true
    if casTimer then
      pcall(function() casTimer:Stop() end)
      casTimer = nil
    end
    if sendRtb and heloGrp and heloGrp.IsAlive and heloGrp:IsAlive() then
      if homeAb then
        local c = heloGrp:GetCoordinate()
        local lh = (c and c.GetLandHeight and c:GetLandHeight()) or 0
        local wpNow = COORDINATE:NewFromVec3({ x = c.x, y = lh + 100, z = c.z }):WaypointAirTurningPoint(COORDINATE.WaypointAltType.BARO, cruiseSpeedKmh)
        local wpLand = homeAb:GetCoordinate():WaypointAirLanding(cruiseSpeedKmh, homeAb)
        heloGrp:Route({ wpNow, wpLand })
        TIMER:New(function()
          pcall(function() if heloGrp and heloGrp:IsAlive() then heloGrp:Destroy() end end)
        end):Start(600)
      else
        pcall(function() heloGrp:Destroy() end)
      end
    end
    if outcome == "success" then
      fireCasCallback("OnAfterSuccess")
    elseif outcome == "failed" then
      fireCasCallback("OnAfterFailed")
    end
    -- "cancel" comes from RD_Missions.cancelAuftrag/failMission itself: no callback needed.
  end

  casHandle = {
    -- [RD] AUFTRAG-compatible surface expected by RD_Missions.ProcessBoardTick / cancelAuftrag
    IsOver        = function(self) return stopped end,
    IsPlanned     = function(self) return false end,
    IsQueued      = function(self) return false end,
    IsRequested   = function(self) return false end,
    GetOpsGroups  = function(self) return {} end,
    Cancel        = function(self) stopCas(true, "cancel") end,
  }

  casTimer = TIMER:New(function()
    if stopped then return end
    if not heloGrp or not heloGrp.IsAlive or not heloGrp:IsAlive() then
      stopCas(false, "failed")
      return
    end
    local now = timer.getTime()
    local c = heloGrp:GetCoordinate()
    if not arrived then
      if now > transitDeadline then
        logWarn("Helo CAS %s timed out in transit to %s", alias, targetZone and targetZone.name or "battle")
        stopCas(true, "failed")
        return
      end
      if c and (c:Get2DDistance(hoverCoord) <= 1000 or c:Get2DDistance(centerCoord) <= standoffDist + 800) then
        arrived = true
        onStationUntil = now + (RD.CONFIG.HELO_CAS_STATION_SEC or 900)
        logInfo("Helo CAS %s arrived on station (%s)", alias, targetZone and targetZone.name or "battle")
      end
    end
    if arrived then
      if onStationUntil and now > onStationUntil then
        logInfo("Helo CAS %s completed station -> RTB", alias)
        stopCas(true, "success")
        return
      end
      if (now - lastFeedTime) >= feedInterval then
        lastFeedTime = now
        local enemies = collectEnemyTicGroups()
        if #enemies > 0 then
          local pick = enemies[math.random(1, #enemies)]
          pcall(function()
            if pick.CommandSetInvisible then
              pick:CommandSetInvisible(false)
            else
              pick:SetCommand({ id = "SetInvisible", params = { value = false } })
            end
          end)
          -- [RD] Do not re-push TaskAttackGroup every feed tick: it interrupts the
          -- attack already in progress. Order a new attack at most every reattackInterval.
          if (now - lastAttackTime) >= reattackInterval then
            lastAttackTime = now
            pcall(function()
              local atkTask = heloGrp:TaskAttackGroup(pick)
              if atkTask then heloGrp:PushTask(atkTask, 1) end
            end)
          end
        end
      end
    end
  end)
  casTimer:Start(3, 3)

  RD.AttachCASSpotter(heloGrp)
  logInfo("Helo CAS (direct route + 200m AGL orbit + laser-feed) dispatched from %s (%s) -> %s", launchZone.name, sideName(sideId), targetZone and targetZone.name or "battle")
  return true, casHandle, "CAS", launchZone.name
end

function RD.LaunchNeutralCapture(attacker, target)
  if RD.EnsureZoneBrigade then RD.EnsureZoneBrigade(attacker) end
  local brigade = attacker.brigade or (attacker.legion and attacker.legion.IsBrigade and attacker.legion:IsBrigade() and attacker.legion)
  local chief   = RD.Chiefs[attacker.owner]
  if not brigade or not chief or not chief.commander then
    logWarn("LaunchNeutralCapture missing BRIGADE/Chief for %s; capturing immediately.", attacker.name)
    target.ops._allowCampaignCapture = true
    target.ops:Captured(attacker.owner)
    target.ops._allowCampaignCapture = false
    RD.HandOverZone(target, attacker.owner)
    target.supply = math.min(target.supply or 0, RD.CONFIG.INITIAL_SUPPLY or 50)
    target.state = "COOLDOWN"
    target.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
    attacker.targetName = nil
    target.attackerName = nil
    attacker.state = "COOLDOWN"
    attacker.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
    RD.UpdateFrontlineHops()
    RD.UpdateMapLabels()
    RD.RequestSave("neutral_cap_" .. target.name)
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
    if RD.RemoveActiveMission then RD.RemoveActiveMission(attacker, mission) end
    if success then
      logInfo("Neutral Capture WON: %s (%s) -> %s", attacker.name, sideName(attacker.owner), target.name)
      target.ops._allowCampaignCapture = true
      target.ops:Captured(attacker.owner)
      target.ops._allowCampaignCapture = false
      RD.HandOverZone(target, attacker.owner)
      target.supply = math.min(target.supply or 0, RD.CONFIG.INITIAL_SUPPLY or 50)
      target.state = "COOLDOWN"
      target.cooldownRemaining = RD.CONFIG.COOLDOWN_TICKS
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
    RD.RequestSave((success and "neutral_cap_" or "neutral_fail_") .. target.name)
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
  RD.RequestSave("neutral_cap_start_" .. attacker.name)
end

function RD.StartAttack(attacker, target)
  if RD.RestartDraining then
    logInfo("Session restart draining: blocked new attack %s -> %s",
      attacker and attacker.name or "?", target and target.name or "?")
    return
  end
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
  local attackCost = math.max(5000, RD.CONFIG.ATTACK_SUPPLY_COST - disc)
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
  attacker.heloStagedGroups = {}
  local hdgFromTarget = target.coord:HeadingTo(attacker.coord)
  local distAttTgt = (attacker.coord and target.coord) and attacker.coord:Get2DDistance(target.coord) or (RD.CONFIG.STAGING_DIST_M * 2)
  local stageDist = math.min(RD.CONFIG.STAGING_DIST_M, math.max(1200, distAttTgt * 0.45))
  attacker.stagingCoord = target.coord:Translate(stageDist, hdgFromTarget)
  logInfo("Attack LOCKED: %s (%s) -> %s (%s)", attacker.name, sideName(attacker.owner), target.name, sideName(target.owner))
  RD.OnCampaignEvent("ATTACK_LOCKED", target, { attacker = attacker })
  RD.UpdateMapLabels()
  RD.RequestSave("attack_locked_" .. attacker.name)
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
  elseif item.kind == "SAM_REPAIR" then
    return "REPAIR_" .. (SAM_LABELS[item.level] or ("SAM_L" .. tostring(item.level)))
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
          cityName       = sz.activeBuild.cityName,
        } or nil
        z.buildQueue   = {}
        if type(sz.buildQueue) == "table" then
          for _, qi in ipairs(sz.buildQueue) do
            if type(qi) == "table" and qi.kind then
              table.insert(z.buildQueue, { kind = qi.kind, level = qi.level, cost = qi.cost, cityName = qi.cityName })
            end
          end
        end
      end
    end
  end

  local savedSupply = saved.supplyMissionsState or saved.supplyMissions
  if type(savedSupply) == "table" then
    for _, sm in ipairs(savedSupply) do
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
  for _, c in ipairs(z.boundCities or {}) do
    local built = 0
    for _ in pairs(c.cityUpgrades or {}) do built = built + 1 end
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
  local groupsToDestroy = {}
  pcall(function()
    if auftrag.GetOpsGroups then
      for _, og in ipairs(auftrag:GetOpsGroups() or {}) do
        if og.GetGroup and og:GetGroup() then
          local grp = og:GetGroup()
          if grp then table.insert(groupsToDestroy, grp) end
        end
      end
    end
  end)
  -- Defer Destroy/Cancel out of synchronous event/tick loops to prevent C stack overflow in SET_BASE:onEvent
  SCHEDULER:New(nil, function()
    pcall(function()
      if auftrag.Cancel then auftrag:Cancel() end
    end)
    for _, grp in ipairs(groupsToDestroy) do
      pcall(function()
        if grp.IsAlive and grp:IsAlive() then grp:Destroy() end
      end)
    end
  end, {}, 0.1)
end

local function extractSupplyGroupName(auftrag)
  if not auftrag or not auftrag.GetOpsGroups then return nil, nil end
  local foundName, foundGrp = nil, nil
  pcall(function()
    for _, og in ipairs(auftrag:GetOpsGroups() or {}) do
      local grp = og.GetGroup and og:GetGroup()
      if grp then
        foundGrp = grp
        foundName = grp.GetName and grp:GetName() or nil
        if foundName then break end
      end
    end
  end)
  return foundName, foundGrp
end

local function completeSupplyMission(sm, delivered, reason)
  if sm.status ~= "IN_TRANSIT" and sm.status ~= "UNLOADING" then return end
  local dest = RD.Zones[sm.to]
  local auf = sm.auftrag
  local grpName = sm.groupName or select(1, extractSupplyGroupName(auf))
  sm.groupName = grpName

  -- Mark terminal status BEFORE cleanup so re-entrant OnAfterCancel callbacks return immediately
  sm.status = (delivered and dest and dest.owner == sm.side) and "DELIVERED" or "LOST"
  sm.auftrag = nil

  if sm.status == "DELIVERED" and grpName then
    RD._DeliveredConvoyGroups[grpName] = timer.getTime()
  end
  cleanupSupplyAuftrag(auf)

  if sm.status == "DELIVERED" then
    dest.supply = math.min(RD.CONFIG.MAX_SUPPLY, (dest.supply or 0) + sm.amount)
    updateZoneLowSupply(dest)
    logEconomy("zone=%s mode=%s event=SUPPLY_MISSION action=DELIVERED from=%s amount=%.0f supply=%.0f",
      dest.name, getEffectiveZoneMode(dest), tostring(sm.from), sm.amount, dest.supply)
    if grpName then
      RD.OnCampaignEvent("CONVOY_DELIVERED", dest, { groupName = grpName, from = sm.from, to = sm.to })
    end
  else
    logEconomy("zone=%s mode=%s event=SUPPLY_MISSION action=LOST from=%s amount=%.0f reason=%s",
      tostring(sm.to), dest and getEffectiveZoneMode(dest) or "UNKNOWN",
      tostring(sm.from), sm.amount, tostring(reason or "interdicted"))
    if grpName then
      if RD._DeliveredConvoyGroups[grpName] or reason == "dest_captured" or reason == "convoy_timeout" then
        RD._DeliveredConvoyGroups[grpName] = RD._DeliveredConvoyGroups[grpName] or timer.getTime()
        if dest then
          RD.OnCampaignEvent("CONVOY_DELIVERED", dest, { groupName = grpName, from = sm.from, to = sm.to })
        end
      elseif dest then
        RD.OnCampaignEvent("CONVOY_DESTROYED", dest, { groupName = grpName, from = sm.from, to = sm.to })
      end
    end
  end
end

local function beginSupplyUnloadHold(sm)
  if sm.status ~= "IN_TRANSIT" then return end
  local holdSec = RD.CONFIG.SUPPLY_UNLOAD_HOLD_SEC or 120
  if holdSec <= 0 then
    completeSupplyMission(sm, true, "convoy_arrived")
    return
  end
  sm.status = "UNLOADING"
  sm.groupName = sm.groupName or select(1, extractSupplyGroupName(sm.auftrag))
  TIMER:New(function()
    if sm.status ~= "UNLOADING" then return end
    local _, grp = extractSupplyGroupName(sm.auftrag)
    if not grp and sm.groupName and GROUP and GROUP.FindByName then
      pcall(function() grp = GROUP:FindByName(sm.groupName) end)
    end
    local alive = false
    pcall(function() alive = (grp ~= nil) and (grp.IsAlive and grp:IsAlive() == true) end)
    if alive then
      completeSupplyMission(sm, true, "convoy_unloaded")
    else
      completeSupplyMission(sm, false, "interdicted_while_unloading")
    end
  end):Start(holdSec)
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
      elseif sm.transport == "CONVOY" or sm.transport == "HELO" then
        sm.elapsedTicks = (sm.elapsedTicks or 0) + 1
        local maxT = sm.maxTicks or RD.CONFIG.SUPPLY_MISSION_MAX_TICKS or 6
        if sm.elapsedTicks >= maxT then
          -- Watchdog: if convoy is still alive close to destination, deliver; else lost
          local nearDest = false
          if sm.auftrag and sm.auftrag.GetOpsGroups then
            pcall(function()
              for _, og in ipairs(sm.auftrag:GetOpsGroups() or {}) do
                local grp = og.GetGroup and og:GetGroup()
                if grp and grp:IsAlive() then
                  local c = grp:GetCoordinate()
                  if c and dest.coord and c:Get2DDistance(dest.coord) <= 6000 then
                    nearDest = true
                  end
                end
              end
            end)
          end
          if not nearDest and sm.groupName then
            -- Prevent watchdog timeout despawn from looking like a player/AI BAI kill
            RD._DeliveredConvoyGroups[sm.groupName] = timer.getTime()
          end
          completeSupplyMission(sm, nearDest, nearDest and "watchdog_near_dest" or "convoy_timeout")
        end
      end
    end

    if sm.status == "IN_TRANSIT" or sm.status == "UNLOADING" then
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
  local etaTicks = math.max(1, math.min(6, math.ceil(distKm / speedKm)))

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
    maxTicks     = math.max(RD.CONFIG.SUPPLY_MISSION_MAX_TICKS or 6, etaTicks + 4),
    elapsedTicks = 0,
    status       = "IN_TRANSIT",
    auftrag      = nil,
    groupName    = nil,
  }

  -- Only spawn physical 3D helo/convoy when supplying frontline/near-front zones (hop <= 1).
  -- Deep-rear Export -> Export transfers (and session restart draining) run as virtual TIMED logistics.
  local nearFrontDelivery = (not RD.RestartDraining) and ((destZone.hop or 99) <= 1) and ((srcZone.hop or 99) <= 2)
  local heloTpl = RD.CONFIG.HELO_ONLY_LOGISTICS and RD.Templates.helo and RD.Templates.helo[srcZone.owner]
  if nearFrontDelivery and heloTpl then
    local okHelo = pcall(function()
      local hAlias = string.format("SUPPLY_HELO_%d_%s_%s", sm.id, srcZone.name, destZone.name)
      local heloGrp = nil
      if srcZone.kind == "AIRBASE" and srcZone.airbase then
        heloGrp = SPAWN:NewWithAlias(heloTpl, hAlias):SpawnAtAirbase(srcZone.airbase, SPAWN.Takeoff.Hot)
      elseif srcZone.kind == "FARP" then
        local ab = AIRBASE:FindByName(srcZone.name)
        if ab then
          heloGrp = SPAWN:NewWithAlias(heloTpl, hAlias):SpawnAtAirbase(ab, SPAWN.Takeoff.Hot)
        end
      end
      if not heloGrp then
        local landH = (srcZone.coord and srcZone.coord.GetLandHeight and srcZone.coord:GetLandHeight()) or 0
        local padCoord = srcZone.basePadCoord or srcZone.coord
        heloGrp = SPAWN:NewWithAlias(heloTpl, hAlias):SpawnFromVec3({ x = padCoord.x, y = landH + 40, z = padCoord.z })
      end
      if not heloGrp then return end

      local fg = FLIGHTGROUP:New(heloGrp)
      local bestAb, bestDist = nil, math.huge
      for _, az in ipairs(RD.ZoneList or {}) do
        if az.owner == srcZone.owner and (az.kind == "AIRBASE" or az.kind == "FARP") and az.coord and srcZone.coord then
          local abObj = az.airbase or AIRBASE:FindByName(az.name)
          if abObj then
            local d = srcZone.coord:Get2DDistance(az.coord)
            if d < bestDist then bestDist = d; bestAb = abObj end
          end
        end
      end
      if bestAb and fg.SetHomebase then fg:SetHomebase(bestAb) end

      local dropCoord = destZone.basePadCoord or destZone.warehouseCoord or destZone.coord
      local mission = AUFTRAG:NewHOVER(dropCoord, 50, 15, 110, 500)
  if mission.SetMissionSpeed then mission:SetMissionSpeed(110) end
  if mission.SetMissionAltitude then mission:SetMissionAltitude(500) end
      local finalized = false
      function mission:OnAfterStarted()
        sm.groupName = hAlias
        RD.OnCampaignEvent("SUPPLY_CONVOY_ACTIVE", destZone, {
          from      = srcZone.name,
          to        = destZone.name,
          side      = srcZone.owner,
          groupName = hAlias,
          coord     = heloGrp and heloGrp.IsAlive and heloGrp:IsAlive() and heloGrp:GetCoordinate() or srcZone.coord,
        })
      end
      function mission:OnAfterSuccess()
        if finalized then return end
        finalized = true
        -- Helo already landed and held at dropCoord; deliver immediately and despawn cleanly (no RTB redirection)
        completeSupplyMission(sm, true, "helo_delivered")
        TIMER:New(function()
          pcall(function() if heloGrp and heloGrp:IsAlive() then heloGrp:Destroy() end end)
        end):Start(2)
      end
      function mission:OnAfterFailed()
        if finalized then return end
        finalized = true
        completeSupplyMission(sm, false, "helo_lost")
      end
      function mission:OnAfterCancel()
        if finalized then return end
        finalized = true
        completeSupplyMission(sm, false, "helo_cancelled")
      end
      function fg:OnAfterDead()
        if finalized then return end
        finalized = true
        completeSupplyMission(sm, false, "helo_destroyed")
      end
      fg:AddMission(mission)
      sm.auftrag = mission
      sm.transport = "HELO"
    end)
    if not okHelo or sm.transport ~= "HELO" then
      sm.transport = "TIMED"
      sm.auftrag = nil
    end
  else
    if nearFrontDelivery and not srcZone.brigade and (srcZone.hop or 99) <= 1 and RD.EnsureZoneBrigade then
      RD.EnsureZoneBrigade(srcZone)
    end
    local brigade = nearFrontDelivery and srcZone.brigade or nil
    if brigade and brigade.cohorts and brigade.cohorts[1] and brigade.AddMission then
      local okDispatch = pcall(function()
        if brigade.AddAssetToPlatoon then
          brigade:AddAssetToPlatoon(brigade.cohorts[1], 1)
        end
        local mission = AUFTRAG:NewONGUARD(destZone.warehouseCoord or destZone.coord)
        function mission:OnAfterStarted()
          local gName, grp = extractSupplyGroupName(self)
          if gName then
            sm.groupName = gName
            RD.OnCampaignEvent("SUPPLY_CONVOY_ACTIVE", destZone, {
              from      = srcZone.name,
              to        = destZone.name,
              side      = srcZone.owner,
              groupName = gName,
              coord     = grp and grp.GetCoordinate and grp:GetCoordinate() or srcZone.coord,
            })
          end
        end
        function mission:OnAfterExecuting()
          beginSupplyUnloadHold(sm)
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
  end

  table.insert(RD.SupplyMissions, sm)
  logEconomy("zone=%s mode=%s event=SUPPLY_MISSION action=DISPATCH target=%s amount=%.0f transport=%s etaTicks=%d",
    srcZone.name, getEffectiveZoneMode(srcZone), destZone.name, amount, sm.transport, etaTicks)
  return sm
end

local function getModeSamMax(z, mode)
  if mode == "Export" and z.kind ~= "AIRBASE" then
    return 0
  end
  return (RD.CONFIG.SAM_MODE_MAX_LEVEL and RD.CONFIG.SAM_MODE_MAX_LEVEL[mode]) or 0
end

local function selectNextBuildItem(z, mode, reserve, sideSamCounts)
  -- Tech-tree priority: 0) Repair damaged SAM (bypasses attack reserve), 1) SAM up to mode & role & side cap, 2) FOB upgrade, 3) City upgrade
  if (z.samLevel or 0) > 0 and z.samDamaged and z.samGroup and z.samGroup:IsAlive() then
    local aliveUnits = RD.CountAliveSamUnits(z.samGroup)
    local initUnits = math.max(1, z.samInitialUnits or aliveUnits)
    if aliveUnits < initUnits then
      local samMult = (RD.SideBonuses[z.owner] and RD.SideBonuses[z.owner].samCostMult) or 1
      local fullCost = math.floor((RD.CONFIG.SAM_COSTS[z.samLevel] or 50) * samMult)
      local missingRatio = math.max(0.25, (initUnits - aliveUnits) / initUnits)
      local repairCost = math.max(1000, math.floor(fullCost * missingRatio))
      if (z.supply or 0) >= repairCost then
        return { kind = "SAM_REPAIR", level = z.samLevel, cost = repairCost }
      end
    else
      z.samDamaged = false
    end
  end

  local roleSamMax = RD.CONFIG.SAM_MAX_LEVEL[z.kind] or 0
  local modeSamMax = getModeSamMax(z, mode)
  local maxSam = math.min(roleSamMax, modeSamMax)
  local nextSam = (z.samLevel or 0) + 1

  if nextSam <= maxSam and RD.Templates.sam[z.owner] and RD.Templates.sam[z.owner][nextSam] then
    local sideCap = (RD.CONFIG.SAM_SIDE_CAP and RD.CONFIG.SAM_SIDE_CAP[nextSam]) or 99
    if (sideSamCounts[nextSam] or 0) < sideCap then
      local samMult = (RD.SideBonuses[z.owner] and RD.SideBonuses[z.owner].samCostMult) or 1
      local samCost = math.floor((RD.CONFIG.SAM_COSTS[nextSam] or 999) * samMult)
      -- Frontline FOBs & L1/L2 SAMs prioritize air defense over holding attack reserve
      local samReserve = (nextSam <= 2) and 0 or reserve
      if ((z.supply or 0) - samCost) >= samReserve then
        return { kind = "SAM", level = nextSam, cost = samCost }
      end
    end
  end

  local maxUpg = RD.CONFIG.UPGRADE_MAX or 3
  local nextUpg = (z.upgradeLevel or 0) + 1
  local upgCost = (RD.CONFIG.UPGRADE_COSTS and RD.CONFIG.UPGRADE_COSTS[nextUpg]) or RD.CONFIG.FOB_UPGRADE_COST or 4500
  if nextUpg <= maxUpg and RD.Templates.fobUpgrades[nextUpg] and ((z.supply or 0) - upgCost) >= reserve then
    return { kind = "FOB_UPG", level = nextUpg, cost = upgCost }
  end

  if (RD.CityUpgradeCooldown[z.owner] or 0) == 0 then
    local cupgCost = RD.CONFIG.WS4_CITY_UPGRADE_COST or 160
    if ((z.supply or 0) - cupgCost) >= reserve then
      if z.kind == "CITY" then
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
      for _, c in ipairs(z.boundCities or {}) do
        local builtCount = 0
        for _ in pairs(c.cityUpgrades or {}) do builtCount = builtCount + 1 end
        if builtCount < (RD.CONFIG.CITY_MAX_UPGRADES or 2) then
          for _, slot in ipairs(RD.GetCityAllowedSlots(c.name)) do
            if not (c.cityUpgrades and c.cityUpgrades[slot]) and RD.Templates.cityUpgrades[slot] then
              return { kind = "CITY_UPG", level = slot, cityName = c.name, cost = cupgCost }
            end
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
  if b.kind == "SAM" or b.kind == "SAM_REPAIR" then
    ok = RD.DeployZoneSAM(z, b.level)
  elseif b.kind == "FOB_UPG" then
    ok = RD.DeployFOBUpgrade(z, b.level)
    if ok then RD.RecomputeSideBonuses() end
  elseif b.kind == "CITY_UPG" then
    ok = RD.DeployCityUpgrade(z, b.level, b.cityName)
    if ok then RD.RecomputeSideBonuses() end
  end

  if ok then
    logEconomy("zone=%s mode=%s event=BUILD_QUEUE action=COMPLETE item=%s",
      z.name, mode, buildItemLabel(b))
    if (b.kind == "SAM" or b.kind == "SAM_REPAIR") and RD.UpdateNavmesh then
      RD.UpdateNavmesh()
    end
  else
    local refund = math.floor((b.cost or 0) * 0.5)
    z.supply = math.min(RD.CONFIG.MAX_SUPPLY, (z.supply or 0) + refund)
    logEconomy("zone=%s mode=%s event=BUILD_QUEUE action=CANCEL item=%s refund=%d reason=deploy_failed",
      z.name, mode, buildItemLabel(b), refund)
  end
end

function RD.EconomyTick()
  RD._InEconomyTick = true
  RD.PruneDeliveredConvoyGroups()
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
    RD.ResumeAirbaseOpsIfReady(z)
    local mode = getEffectiveZoneMode(z)

    -- Check if deployed SAM was destroyed (dead or emitters killed) or damaged
    if (z.samLevel or 0) > 0 and z.samGroup then
      if not z.samGroup:IsAlive() or not RD.HasAliveSamEmitters(z.samGroup) then
        local oldGrp = z.samGroup
        unindexSamGroup(oldGrp, z)
        logInfo("SAM (%s) destroyed/blinded at %s; level reset to 0.", SAM_LABELS[z.samLevel] or "?", z.name)
        z.samLevel = 0
        z.samGroup = nil
        z.samInitialUnits = nil
        z.samDamaged = false
        SCHEDULER:New(nil, function()
          pcall(function() if oldGrp.IsAlive and oldGrp:IsAlive() then oldGrp:Destroy() end end)
        end, {}, 0.1)
        if RD.OnCampaignEvent then
          RD.OnCampaignEvent("SAM_DESTROYED", z, {})
        end
        if RD.UpdateNavmesh then RD.UpdateNavmesh() end
      else
        local aliveUnits = RD.CountAliveSamUnits(z.samGroup)
        if z.samInitialUnits and aliveUnits < z.samInitialUnits and not z.samDamaged then
          z.samDamaged = true
          logEconomy("zone=%s mode=%s event=SAM_DAMAGED alive=%d initial=%d",
            z.name, mode, aliveUnits, z.samInitialUnits)
        end
      end
    end

    if z.owner == coalition.side.BLUE or z.owner == coalition.side.RED then
      -- 1a. Income with mild random variation and loss compensation (0 when isolated from friendly AIRBASE)
      local inc = 0
      if not z.isolated then
        inc = RD.CONFIG.BASE_INCOME_PER_TICK
        if z.kind == "CITY" then
          inc = inc * RD.CONFIG.CITY_INCOME_MULTIPLIER
          if z.cityUpgrades and z.cityUpgrades[1] then
            inc = inc + 300
          end
        end
        if z.upgradeStatics and z.upgradeStatics[2] and z.upgradeStatics[2].IsAlive and z.upgradeStatics[2]:IsAlive() then
          inc = inc + 200 -- UPGRADE 2 (af_hq) supply boost
        end
        for _, c in ipairs(z.boundCities or {}) do
          inc = inc + (RD.CONFIG.BASE_INCOME_PER_TICK * ((RD.CONFIG.CITY_INCOME_MULTIPLIER or 1.5) - 1))
          if c.cityUpgrades and c.cityUpgrades[1] then
            inc = inc + 300
          end
        end
        local incMult = (RD.SideBonuses[z.owner] and RD.SideBonuses[z.owner].incomeMult) or 1.0
        if RD.CONFIG.LOSS_COMP_ENABLED and incMult > 1.0 and z.lowSupply then
          incMult = incMult + (RD.CONFIG.LOSS_COMP_LOW_SUPPLY_BONUS or 0.15)
        end
        local jitterPct = RD.CONFIG.INCOME_JITTER_PCT or 0.12
        local jitter = 1.0 + ((math.random() * 2.0 - 1.0) * jitterPct)
        inc = inc * incMult * jitter
      end

      local rawSupply = (z.supply or 0) + inc
      if rawSupply > RD.CONFIG.MAX_SUPPLY then
        if mode == "Export" and (z.kind == "CITY" or #(z.boundCities or {}) > 0) then
          local overflow = rawSupply - RD.CONFIG.MAX_SUPPLY
          local poolCap = (RD.CONFIG.EXPORT_POOL_MAX or 500)
            + ((RD.SideBonuses[z.owner] and RD.SideBonuses[z.owner].poolCapBonus) or 0)
          RD.ExportPool[z.owner] = math.min(poolCap, (RD.ExportPool[z.owner] or 0) + overflow)
        end
        z.supply = RD.CONFIG.MAX_SUPPLY
      else
        z.supply = rawSupply
      end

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
        RD.RequestSave("cooldown_done_" .. z.name)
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
          RD.RequestSave("repair_done_" .. z.name)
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
      if z.owner == sideId and RD.CONFIG.CONVOY_ATTACK_KINDS[z.kind] and z.state == "IDLE" and not z.isolated then
        for _, nName in ipairs(z.neighbors) do
          local nb = RD.Zones[nName]
          local isCounter = (z.counterAttackTarget == nName) and ((z.counterAttackUntilTick or 0) >= (RD.HeartbeatTicks or 0))
          if nb and nb.owner ~= sideId and (nb.state == "IDLE" or (isCounter and nb.state == "COOLDOWN")) then
            local canLight = RD.CONFIG.ENABLE_LIGHT_ASSAULTS and (nb.kind == "CITY") and (RD.Templates.ift[sideId] ~= nil)
            local canConvoy = RD.CONFIG.CONVOY_TARGET_KINDS[nb.kind] == true
            if canLight or canConvoy then
              frontlineAttackers[z.name] = true
              local isLight = canLight or (nb.owner == coalition.side.NEUTRAL)
              local disc = (RD.SideBonuses[sideId] and RD.SideBonuses[sideId].attackDiscount) or 0
              local baseAttackCost = math.max(5000, RD.CONFIG.ATTACK_SUPPLY_COST - disc)
              local cost = isLight and RD.CONFIG.IFT_SUPPLY_COST or baseAttackCost
              table.insert(candidates, {
                attacker = z,
                target   = nb,
                cost     = cost,
                priority = isCounter,
                dist     = z.coord:Get2DDistance(nb.coord),
              })
            end
          end
        end
      end
    end

    table.sort(candidates, function(a, b)
      if a.priority ~= b.priority then return a.priority end
      return a.dist < b.dist
    end)

    local maxAtt = RD.CONFIG.MAX_ATTACKS_PER_SIDE + ((RD.SideBonuses[sideId] and RD.SideBonuses[sideId].extraAttacks) or 0)
    for _, c in ipairs(candidates) do
      if (attacksStarted[sideId] or 0) >= maxAtt then break end
      if c.attacker.state == "IDLE" and (c.target.state == "IDLE" or (c.priority and c.target.state == "COOLDOWN")) and not c.attacker.lowSupply then
        if (c.attacker.supply or 0) >= c.cost then
          c.attacker.counterAttackTarget = nil
          c.attacker.counterAttackUntilTick = nil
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

      -- 3a. Export mode sells excess SAM defenses above Export cap (AFDP 3-27 retains rear IAMD on AIRBASEs; rear FOB/FARPs drop to 0)
      local exportSamCap = getModeSamMax(z, "Export")
      if mode == "Export" and (z.samLevel or 0) > exportSamCap then
        local oldLvl = z.samLevel
        if z.samGroup then
          local oldGrp = z.samGroup
          unindexSamGroup(oldGrp, z)
          z.samGroup = nil
          SCHEDULER:New(nil, function()
            pcall(function() if oldGrp.IsAlive and oldGrp:IsAlive() then oldGrp:Destroy() end end)
          end, {}, 0.1)
        end
        z.samLevel = 0
        z.samInitialUnits = nil
        z.samDamaged = false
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
        elseif not z.lowSupply and not z.isolated then
          z.activeBuild.ticksRemaining = (z.activeBuild.ticksRemaining or 1) - 1
          if z.activeBuild.ticksRemaining <= 0 then
            local finished = z.activeBuild
            z.activeBuild = nil
            executeBuildCompletion(z, finished)
          end
        end
      elseif z.state == "IDLE" and not z.lowSupply and not z.isolated then
        -- 3c. Pop queued item or select next tech-tree build respecting z.mode and side SAM caps
        local disc = (RD.SideBonuses[z.owner] and RD.SideBonuses[z.owner].attackDiscount) or 0
        local reserve = frontlineAttackers[z.name] and math.max(5000, RD.CONFIG.ATTACK_SUPPLY_COST - disc) or 0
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
            cityName       = nextItem.cityName,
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
  if RD.UpdateCarriers then
    pcall(RD.UpdateCarriers)
  end
  RD.UpdateMapLabels()
  if (RD.HeartbeatTicks % RD.CONFIG.SAVE_EVERY_N_TICKS) == 0 then
    RD.RequestSave("heartbeat_" .. RD.HeartbeatTicks)
  end
  RD._InEconomyTick = false
  RD.FlushPendingSave()
end

function RD.GetCommandsFilePath()
  local dir = (lfs and lfs.writedir) and (lfs.writedir() .. "Missions/Saves/") or ""
  return dir .. "RealismoDinamico_Commands.json"
end

-- [RD] Race-free inbox shared with tools/voice_bridge.py (inbox_dir_for): one immutable
-- JSON file per batch written atomically with os.replace; DCS consumes and removes them.
function RD.GetCommandsInboxDir()
  local dir = (lfs and lfs.writedir) and (lfs.writedir() .. "Missions/Saves/") or ""
  return dir .. "RealismoDinamico_Commands.d"
end

local function applyWebCommand(cmd)
  if type(cmd) ~= "table" then return false end
  local changed = false
  local act = tostring(cmd.action or "")
  if act == "transfer_supply" then
    local fz = RD.Zones and RD.Zones[cmd.from]
    local tz = RD.Zones and RD.Zones[cmd.to]
    local amt = math.floor(tonumber(cmd.amount) or 0)
    if fz and tz and fz ~= tz and fz.owner == tz.owner and amt > 0 and (fz.supply or 0) >= amt then
      if cmd.method == "airlift" then
        fz.supply = math.max(0, (fz.supply or 0) - amt)
        tz.supply = math.min(RD.CONFIG.MAX_SUPPLY, (tz.supply or 0) + amt)
        updateZoneLowSupply(fz)
        updateZoneLowSupply(tz)
        logEconomy("zone=%s event=WEB_CMD action=transfer_supply method=airlift target=%s amount=%d", fz.name, tz.name, amt)
      else
        dispatchPhysicalSupply(fz, tz, amt)
        logEconomy("zone=%s event=WEB_CMD action=transfer_supply method=convoy target=%s amount=%d", fz.name, tz.name, amt)
      end
      changed = true
    end
  elseif act == "set_mode" then
    local z = RD.Zones and RD.Zones[cmd.zone]
    if z then
      local m = cmd.mode
      z.modeOverride = (m == "Normal" or m == "Supply" or m == "Export") and m or nil
      logEconomy("zone=%s event=WEB_CMD action=set_mode mode=%s", z.name, tostring(z.modeOverride or "Auto"))
      changed = true
    end
  elseif act == "repair_sam" or act == "upgrade_sam" then
    local z = RD.Zones and RD.Zones[cmd.zone]
    if z and (z.owner == coalition.side.BLUE or z.owner == coalition.side.RED) and not z.activeBuild then
      local lvl = (act == "repair_sam") and (z.samLevel or 1) or ((z.samLevel or 0) + 1)
      local maxLvl = RD.CONFIG.SAM_MAX_LEVEL[z.kind] or 0
      local allowed = (lvl >= 1 and lvl <= maxLvl)
      if allowed and act ~= "repair_sam" then
        -- [RD] enforce the same per-side SAM caps as the economy build queue
        local sideCap = (RD.CONFIG.SAM_SIDE_CAP and RD.CONFIG.SAM_SIDE_CAP[lvl]) or 99
        local sideCounts = countSideSAMs(z.owner)
        if (sideCounts[lvl] or 0) >= sideCap then
          logEconomy("zone=%s event=WEB_CMD action=%s rejected=side_cap level=%d cap=%d", z.name, act, lvl, sideCap)
          allowed = false
        end
      end
      if allowed then
        -- [RD] apply the side's CITY comms upgrade SAM discount (samCostMult) as in selectNextBuildItem
        local samMult = (RD.SideBonuses and RD.SideBonuses[z.owner] and RD.SideBonuses[z.owner].samCostMult) or 1
        local fullCost = math.floor((RD.CONFIG.SAM_COSTS[lvl] or 5000) * samMult)
        local cost = (act == "repair_sam") and math.max(1000, math.floor(fullCost * 0.5)) or fullCost
        if (z.supply or 0) >= cost then
          z.supply = math.max(0, z.supply - cost)
          local ticks = computeBuildTicks(cost)
          z.activeBuild = {
            kind           = (act == "repair_sam") and "SAM_REPAIR" or "SAM",
            level          = lvl,
            cost           = cost,
            owner          = z.owner,
            ticksTotal     = ticks,
            ticksRemaining = ticks,
          }
          logEconomy("zone=%s event=WEB_CMD action=%s level=%d cost=%d", z.name, act, lvl, cost)
          changed = true
        end
      end
    end
  elseif act == "launch_cap" then
    local z = RD.Zones and RD.Zones[cmd.zone]
    if z and (z.owner == coalition.side.BLUE or z.owner == coalition.side.RED) and RD.Missions and RD.Missions.AddMission then
      RD.Missions.AddMission(z.owner, "CAP", z, z.name, z.coord,
        string.format("CAP: Commander priority over %s", z.name), 0)
      logEconomy("zone=%s event=WEB_CMD action=launch_cap", z.name)
      changed = true
    end
  elseif act == "radio_say" then
    local txt = tostring(cmd.text or "")
    if txt ~= "" and RD.Radio and RD.Radio.Say then
      local sideId = (cmd.side == "RED" or tonumber(cmd.side) == coalition.side.RED)
        and coalition.side.RED or coalition.side.BLUE
      local role = (cmd.role == "AWACS") and "AWACS" or "GROUND"
      RD.Radio.Say(sideId, role, txt, cmd.dedupeKey, tonumber(cmd.dedupeSec))
      logEconomy("event=WEB_CMD action=radio_say side=%d role=%s", sideId, role)
    end
  end
  return changed
end

function RD.ProcessWebCommands()
  if not RD.PersistenceEnabled or not io or not lfs then return end
  local path = RD.GetCommandsFilePath()
  local changed = false

  -- 1) Inbox directory (race-free path used by voice_bridge.py). Each file is a
  --    finished batch; never skip by id (two processes can interleave ids), process
  --    every unprocessed file once and delete it.
  local inbox = RD.GetCommandsInboxDir()
  local inboxAttr = lfs.attributes and lfs.attributes(inbox)
  if inboxAttr and inboxAttr.mode == "directory" then
    local files = {}
    local okDir, iter = pcall(lfs.dir, inbox)
    if okDir and iter then
      for fname in iter do
        if fname ~= "." and fname ~= ".." and fname:sub(-5) == ".json" then
          table.insert(files, fname)
        end
      end
    end
    if #files > 0 then
      table.sort(files)
      RD._ProcessedCmdFiles = RD._ProcessedCmdFiles or {}
      local present = {}
      for _, fname in ipairs(files) do
        present[fname] = true
        if not RD._ProcessedCmdFiles[fname] then
          RD._ProcessedCmdFiles[fname] = true
          local full = inbox .. "/" .. fname
          local f = io.open(full, "r")
          if f then
            local raw = f:read("*a")
            f:close()
            local okDec, decoded = pcall(JSON.decode, raw)
            if okDec and type(decoded) == "table" and type(decoded.commands) == "table" then
              for _, cmd in ipairs(decoded.commands) do
                if type(cmd) == "table" then
                  local cid = tonumber(cmd.id) or 0
                  if cid > (RD._LastWebCmdId or 0) then RD._LastWebCmdId = cid end
                  if applyWebCommand(cmd) then changed = true end
                end
              end
            else
              logWarn("ProcessWebCommands: invalid inbox file %s: %s", tostring(fname), tostring(decoded))
            end
          end
          pcall(os.remove, full)
        end
      end
      for fname in pairs(RD._ProcessedCmdFiles) do
        if not present[fname] then RD._ProcessedCmdFiles[fname] = nil end
      end
    end
  end

  -- 2) Legacy single-file path (kept for backward compatibility, id-based dedupe)
  local attr = lfs.attributes and lfs.attributes(path)
  if attr and (attr.size or 0) > 20 and not (attr.modification and attr.modification == RD._LastWebCmdMtime) then
    RD._LastWebCmdMtime = attr.modification
    local f = io.open(path, "r")
    local raw = nil
    if f then
      raw = f:read("*a")
      f:close()
    end
    if raw and raw ~= "" then
      local okDec, decoded = pcall(JSON.decode, raw)
      if okDec and type(decoded) == "table" and type(decoded.commands) == "table" and #decoded.commands > 0 then
        local maxId = RD._LastWebCmdId or 0
        for _, cmd in ipairs(decoded.commands) do
          local cid = tonumber(cmd.id) or 0
          if cid > maxId then
            maxId = cid
            if applyWebCommand(cmd) then changed = true end
          end
        end
        RD._LastWebCmdId = maxId
        -- Clear processed legacy commands atomically (no Python writer touches this file anymore)
        pcall(function()
          local tmp = path .. ".tmp"
          local wf = assert(io.open(tmp, "w"))
          wf:write('{"commands":[]}')
          wf:close()
          os.remove(path)
          assert(os.rename(tmp, path))
        end)
        local clearAttr = lfs.attributes and lfs.attributes(path)
        if clearAttr then RD._LastWebCmdMtime = clearAttr.modification end
      end
    end
  end

  if changed then
    RD.UpdateMapLabels()
    RD.RequestSave("web_cmd")
  end
end

-- ============================================================================
-- 10. F10 DEBUG MENU
-- ============================================================================
function RD.SetF10DebugDrawings(enabled)
  local on = (enabled == true)
  RD._F10DrawingsEnabled          = on
  RD.CONFIG.DRAW_BASE_CIRCLES      = on
  RD.CONFIG.DRAW_CITY_CIRCLES      = on
  RD.CONFIG.DRAW_NODE_CONNECTIONS  = on
  RD.CONFIG.DRAW_NAVMESH           = on
  RD.CONFIG.DRAW_MAP_LABELS        = on
  RD.CONFIG.DRAW_BORDER_ZONES      = on
  RD.CONFIG.DRAW_TACTICAL_OVERVIEW = on
  RD.CONFIG.DRAW_TIC_FORMATIONS    = on
  RD.CONFIG.DRAW_RAAS_GRID         = on
  RD.CONFIG.MARK_OPSZONES          = on

  -- 1. Navmesh, node connections, city circles, map labels
  if RD.DrawNavmesh then pcall(RD.DrawNavmesh) end
  if RD.DrawNodeConnections then pcall(RD.DrawNodeConnections) end
  if RD.DrawCityCircles then pcall(RD.DrawCityCircles) end
  if RD.UpdateMapLabels then pcall(RD.UpdateMapLabels) end

  -- 2. Active RAAS grids
  for _, z in ipairs(RD.ZoneList or {}) do
    if on and z._raasGrid and z.attackerName and RD.Zones[z.attackerName] then
      pcall(RD.DrawTICRAASGrid, RD.Zones[z.attackerName], z, z._raasGrid)
    elseif not on and z._raasMarks then
      pcall(RD.ClearTICRAASMarks, z)
    end
  end

  -- 3. OPSZONE base circles & markers
  for _, z in ipairs(RD.ZoneList or {}) do
    if z.ops then
      pcall(function() z.ops:SetDrawZone(on) end)
      pcall(function() z.ops:SetMarkZone(on) end)
      if on then
        if z.ops.zone and z.ops._GetZoneColor then
          pcall(function()
            local col = z.ops:_GetZoneColor()
            z.ops.zone:DrawZone(-1, col, 0.9, col, 0.12, 1, true)
          end)
        end
      else
        pcall(function() if z.ops.zone and z.ops.zone.UndrawZone then z.ops.zone:UndrawZone() end end)
        pcall(function() if z.ops.markid then trigger.action.removeMark(z.ops.markid); z.ops.markid = nil end end)
      end
    end
  end

  -- 4. Border / PlayArea / Conflict polygons
  local function togglePoly(poly, col, fillAlpha)
    if not poly then return end
    if on then
      pcall(function() poly:DrawZone(nil, col, 0.8, col, fillAlpha) end)
    else
      pcall(function() if poly.UndrawZone then poly:UndrawZone() end end)
    end
  end
  togglePoly(RD.PlayZone, {0.6, 0.6, 0.6}, 0.05)
  for _, bz in ipairs((RD.BorderZones and RD.BorderZones.blue) or {})     do togglePoly(bz, {0, 0.4, 1}, 0.08) end
  for _, bz in ipairs((RD.BorderZones and RD.BorderZones.red) or {})      do togglePoly(bz, {1, 0.2, 0.2}, 0.08) end
  for _, bz in ipairs((RD.BorderZones and RD.BorderZones.conflict) or {}) do togglePoly(bz, {1, 0.8, 0}, 0.08) end

  -- 5. CHIEF Tactical Overview
  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    local ch = RD.Chiefs and RD.Chiefs[sideId]
    if ch then
      if on then
        pcall(function() ch:SetTacticalOverviewOn() end)
      else
        pcall(function()
          if ch.SetTacticalOverviewOff then ch:SetTacticalOverviewOff() end
          if ch.tacticalOverviewMarkID then
            trigger.action.removeMark(ch.tacticalOverviewMarkID)
            ch.tacticalOverviewMarkID = nil
          end
        end)
      end
    end
  end

  logInfo("F10 Debug Drawings toggled: %s", on and "ON" or "OFF")
  if trigger and trigger.action then
    trigger.action.outText("[CAMPAIGN] F10 Debug Drawings: " .. (on and "ON" or "OFF"), 6)
  end
end

function RD.BuildDebugMenu()
  local gmSide = coalition.side.NEUTRAL
  local root = MENU_COALITION:New(gmSide, "Campaign Debug")

  MENU_COALITION_COMMAND:New(gmSide, "Toggle F10 Debug Drawings (ON/OFF)", root, function()
    local cur = (RD._F10DrawingsEnabled ~= nil) and RD._F10DrawingsEnabled
      or (RD.CONFIG.DRAW_NAVMESH or RD.CONFIG.DRAW_BASE_CIRCLES or RD.CONFIG.DRAW_NODE_CONNECTIONS or RD.CONFIG.DRAW_MAP_LABELS)
    RD.SetF10DebugDrawings(not cur)
  end)

  MENU_COALITION_COMMAND:New(gmSide, "Dump Zone State to Log", root, function()
    logInfo("=== CAMPAIGN STATE DUMP (t=%ds, ticks=%d) ===", RD.EconomyTime, RD.HeartbeatTicks)
    for _, z in ipairs(RD.ZoneList) do
      logInfo("  %-22s kind=%-7s owner=%-7s state=%-10s hop=%d mode=%-6s sup=%.1f epoch=%d",
        z.name, z.kind, sideName(z.owner), z.state, z.hop, z.mode, z.supply, z.epoch)
    end
    local fCount = GLSCO.battle and #GLSCO.battle:GetFormations() or 0
    local sCount = GLSCO.battle and GLSCO.battle.scheduler and #GLSCO.battle.scheduler.formations or 0
    logInfo("  TIC formations=%d scheduler.formations=%d", fCount, sCount)
    trigger.action.outTextForCoalition(gmSide, "[CAMPAIGN] Zone dump written to dcs.log (" .. #RD.ZoneList .. " zones)", 8)
  end)

  MENU_COALITION_COMMAND:New(gmSide, "Show Campaign Bonuses & Pool", root, function()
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
        math.max(5000, RD.CONFIG.ATTACK_SUPPLY_COST - b.attackDiscount),
        math.max(0.15, RD.CONFIG.TIC_STRENGTH_THRESHOLD - b.ticBonus),
        b.samCostMult * 100,
        RD.CONFIG.MAX_ATTACKS_PER_SIDE + b.extraAttacks
      ))
    end
    trigger.action.outTextForCoalition(gmSide, table.concat(msg, "\n"), 12)
  end)

  MENU_COALITION_COMMAND:New(gmSide, "Force Economy Tick", root, function()
    RD.EconomyTick()
    trigger.action.outTextForCoalition(gmSide, "[CAMPAIGN] Economy tick executed.", 5)
  end)

  MENU_COALITION_COMMAND:New(gmSide, "Save State Now", root, function()
    local ok = RD.SaveState("manual_debug")
    trigger.action.outTextForCoalition(gmSide, "[CAMPAIGN] Manual save: " .. tostring(ok), 5)
  end)

  MENU_COALITION_COMMAND:New(gmSide, "Reset Save File (Fresh Start on Next Load)", root, function()
    local path = RD.GetSavePath()
    if path and os and os.remove then
      pcall(os.remove, path)
      pcall(os.remove, path .. ".tmp")
      logInfo("Save file deleted by user via F10 menu: %s", path)
      trigger.action.outTextForCoalition(gmSide, "[CAMPAIGN] Save file deleted. Restart mission for fresh start.", 10)
    else
      trigger.action.outTextForCoalition(gmSide, "[CAMPAIGN] Persistence disabled or os.remove unavailable.", 8)
    end
  end)

  MENU_COALITION_COMMAND:New(gmSide, "Test Radio AWACS BLUE (251.0 AM)", root, function()
    local ok = RD.Radio and RD.Radio.TestAWACS and RD.Radio.TestAWACS(coalition.side.BLUE)
    trigger.action.outTextForCoalition(gmSide, "[CAMPAIGN] Radio AWACS BLUE test: " .. tostring(ok), 5)
  end)

  MENU_COALITION_COMMAND:New(gmSide, "Test Radio AWACS RED (251.0 AM)", root, function()
    local ok = RD.Radio and RD.Radio.TestAWACS and RD.Radio.TestAWACS(coalition.side.RED)
    trigger.action.outTextForCoalition(gmSide, "[CAMPAIGN] Radio AWACS RED test: " .. tostring(ok), 5)
  end)

  MENU_COALITION_COMMAND:New(gmSide, "Test Radio GROUND BLUE (124.0 AM)", root, function()
    local ok = RD.Radio and RD.Radio.TestGround and RD.Radio.TestGround(coalition.side.BLUE)
    trigger.action.outTextForCoalition(gmSide, "[CAMPAIGN] Radio GROUND BLUE test: " .. tostring(ok), 5)
  end)

  MENU_COALITION_COMMAND:New(gmSide, "Test Radio GROUND RED (124.0 AM)", root, function()
    local ok = RD.Radio and RD.Radio.TestGround and RD.Radio.TestGround(coalition.side.RED)
    trigger.action.outTextForCoalition(gmSide, "[CAMPAIGN] Radio GROUND RED test: " .. tostring(ok), 5)
  end)

  MENU_COALITION_COMMAND:New(gmSide, "Force Capture First Enemy Zone (Blue)", root, function()
    for _, z in ipairs(RD.ZoneList) do
      if z.owner ~= coalition.side.BLUE then
        z.ops._allowCampaignCapture = true
        z.ops:Captured(coalition.side.BLUE)
        z.ops._allowCampaignCapture = false
        RD.HandOverZone(z, coalition.side.BLUE)
        RD.UpdateFrontlineHops()
        RD.SaveState("debug_force_capture")
        trigger.action.outTextForCoalition(gmSide, "[CAMPAIGN] Forced BLUE capture of " .. z.name, 8)
        return
      end
    end
  end)
end

-- ============================================================================
-- 11. BOOTSTRAP
-- ============================================================================
function RD.SetupSupportOrbits()
  if not RD.CONFIG.SUPPORT_ORBITS_ENABLED then return end
  local preferredHubs = {
    [coalition.side.BLUE] = { "Kutaisi", "Vaziani", "Senaki-Kolkhi" },
    [coalition.side.RED]  = { "Krasnodar-Center", "Mozdok", "Anapa-Vityazevo" },
  }
  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    local chief = RD.Chiefs and RD.Chiefs[sideId]
    if chief then
      local anchorCoord = nil
      for _, hubName in ipairs(preferredHubs[sideId] or {}) do
        local z = RD.Zones[hubName]
        if z and z.owner == sideId and z.coord then
          anchorCoord = z.coord
          break
        end
      end
      if not anchorCoord then
        local bestHop = -1
        for _, z in ipairs(RD.ZoneList) do
          if z.kind == "AIRBASE" and z.owner == sideId and z.coord and (z.hop or 0) > bestHop then
            bestHop = z.hop or 0
            anchorCoord = z.coord
          end
        end
      end
      anchorCoord = anchorCoord or (sideId == coalition.side.BLUE and RD.BlueBaseCoord or RD.RedBaseCoord)
      if anchorCoord then
        local sTag = sideName(sideId)
        if RD.Templates.awacs and RD.Templates.awacs[sideId] then
          local awacsCoord = anchorCoord:Translate(15000, sideId == coalition.side.BLUE and 135 or 315)
          local awacsZone = ZONE_RADIUS:New("RD_AWACS_" .. sTag, awacsCoord:GetVec2(), 25000)
          chief:AddAwacsZone(awacsZone, RD.CONFIG.AWACS_ALT_FT or 25000, RD.CONFIG.AWACS_SPEED_KT or 350, 270, RD.CONFIG.AWACS_LEG_NM or 35)
        end
        if RD.Templates.tankerBasket then
          local basketCoord = anchorCoord:Translate(12000, sideId == coalition.side.BLUE and 180 or 0)
          local basketZone = ZONE_RADIUS:New("RD_TANKER_BASKET_" .. sTag, basketCoord:GetVec2(), 20000)
          chief:AddTankerZone(basketZone, RD.CONFIG.TANKER_BASKET_ALT_FT or 16000, RD.CONFIG.TANKER_BASKET_SPEED_KT or 280, 270, RD.CONFIG.TANKER_LEG_NM or 30, Unit.RefuelingSystem.PROBE_AND_DROGUE)
        end
        if RD.Templates.tankerBoom then
          local boomCoord = anchorCoord:Translate(18000, sideId == coalition.side.BLUE and 90 or 270)
          local boomZone = ZONE_RADIUS:New("RD_TANKER_BOOM_" .. sTag, boomCoord:GetVec2(), 20000)
          chief:AddTankerZone(boomZone, RD.CONFIG.TANKER_BOOM_ALT_FT or 20000, RD.CONFIG.TANKER_BOOM_SPEED_KT or 320, 270, RD.CONFIG.TANKER_LEG_NM or 30, Unit.RefuelingSystem.BOOM_AND_RECEPTACLE)
        end
        logInfo("Configured AWACS & Basket/Boom Tanker orbits for %s.", sTag)
      end
    end
  end
end

RD.Carriers = RD.Carriers or {}

local function isWaterCoord(c)
  if not c then return false end
  return land.getSurfaceType({ x = c.x, y = c.z }) == land.SurfaceType.WATER
end

local function isDeepWaterCoord(c, coastClearM)
  if not isWaterCoord(c) then return false end
  local r = coastClearM or 25000
  for hdg = 0, 315, 45 do
    if not isWaterCoord(c:Translate(r, hdg)) then
      return false
    end
  end
  return true
end

local function isSafeFromEnemySAMs(c, sideId)
  if not c then return false end
  local enemy = (sideId == coalition.side.BLUE) and coalition.side.RED or coalition.side.BLUE
  local samRadii = RD.CONFIG.NAVMESH_SAM_RADII_M and RD.CONFIG.NAVMESH_SAM_RADII_M[enemy]
  local buf = RD.CONFIG.CARRIER_SAM_BUFFER_M or 15000
  for _, z in ipairs(RD.ZoneList or {}) do
    if z.owner == enemy and (z.samLevel or 0) >= 1 and z.coord then
      local r = (samRadii and samRadii[z.samLevel]) or (z.samLevel == 3 and 75000 or (z.samLevel == 2 and 45000 or 20000))
      if c:Get2DDistance(z.coord) < (r + buf) then
        return false
      end
    end
  end
  return true
end

local function isOwnSideOfFront(c, sideId)
  if not (c and RD.BlueBaseCoord and RD.RedBaseCoord) then return true end
  local ownBase   = (sideId == coalition.side.BLUE) and RD.BlueBaseCoord or RD.RedBaseCoord
  local enemyBase = (sideId == coalition.side.BLUE) and RD.RedBaseCoord  or RD.BlueBaseCoord
  return c:Get2DDistance(ownBase) <= c:Get2DDistance(enemyBase)
end

function RD.ComputeCarrierStation(sideId, otherStation)
  -- Gather OWN-SIDE frontline anchor (prefer own ASSAULT/THREATENED, then own hop <= 1, fallback own base)
  local sx, sz, cnt = 0, 0, 0
  for _, z in ipairs(RD.ZoneList or {}) do
    if z.owner == sideId and z.coord and (z.state == "ASSAULT" or z.state == "THREATENED") then
      sx = sx + z.coord.x
      sz = sz + z.coord.z
      cnt = cnt + 1
    end
  end
  if cnt == 0 then
    for _, z in ipairs(RD.ZoneList or {}) do
      if z.owner == sideId and z.coord and (z.hop or 99) <= 1 then
        sx = sx + z.coord.x
        sz = sz + z.coord.z
        cnt = cnt + 1
      end
    end
  end
  local anchor
  if cnt > 0 then
    anchor = COORDINATE:New(sx / cnt, 0, sz / cnt)
  else
    anchor = (sideId == coalition.side.BLUE and RD.BlueBaseCoord or RD.RedBaseCoord)
  end
  if not anchor then return nil end

  -- Apply side bias: BLUE southwest (225), RED northwest (305) toward Black Sea
  local biasDist = RD.CONFIG.CARRIER_SIDE_BIAS_M or 30000
  local biasHdg  = (sideId == coalition.side.BLUE) and 225 or 305
  local biasedAnchor = anchor:Translate(biasDist, biasHdg)

  local minOffshore = RD.CONFIG.CARRIER_OFFSHORE_M or 45000
  local minSep      = RD.CONFIG.CARRIER_MIN_SEPARATION_M or 65000
  local legM        = RD.CONFIG.CARRIER_PATROL_LEG_M or 28000
  local coastClear  = RD.CONFIG.CARRIER_COAST_CLEAR_M or 25000
  local headings    = (sideId == coalition.side.BLUE)
    and { 245, 225, 270, 205, 290, 190, 310 }
    or  { 285, 270, 305, 250, 320, 230, 335 }

  local ownBase = (sideId == coalition.side.BLUE) and RD.BlueBaseCoord or RD.RedBaseCoord
  for _, basePt in ipairs({ biasedAnchor, anchor, ownBase }) do
    if basePt then
      for dist = minOffshore, 450000, 20000 do
        for _, hdg in ipairs(headings) do
          local cand = basePt:Translate(dist, hdg)
          local legEnd = cand:Translate(legM, 315)
          if isDeepWaterCoord(cand, coastClear) and isDeepWaterCoord(legEnd, coastClear)
             and isOwnSideOfFront(cand, sideId) and isOwnSideOfFront(legEnd, sideId)
             and isSafeFromEnemySAMs(cand, sideId) and isSafeFromEnemySAMs(legEnd, sideId) then
            if not otherStation or cand:Get2DDistance(otherStation) >= minSep then
              return cand
            end
          end
        end
      end
    end
  end
  logWarn("ComputeCarrierStation(%s) could not find valid deep-water station!", sideName(sideId))
  return nil
end

function RD.RouteCarrierPatrol(entry, stationCoord)
  if not (entry and entry.group and entry.group:IsAlive() and stationCoord) then return end
  local legM = RD.CONFIG.CARRIER_PATROL_LEG_M or 28000
  local spdKts = RD.CONFIG.CARRIER_SPEED_KTS or 18
  local spdMs = UTILS.KnotsToMps(spdKts)
  local wp2Coord = stationCoord:Translate(legM, 315)
  if not isDeepWaterCoord(wp2Coord, RD.CONFIG.CARRIER_COAST_CLEAR_M or 25000) then
    wp2Coord = stationCoord:Translate(legM, 270)
  end
  if not isDeepWaterCoord(wp2Coord, RD.CONFIG.CARRIER_COAST_CLEAR_M or 25000) then
    wp2Coord = stationCoord
  end
  local wp1 = stationCoord:WaypointNaval(spdMs)
  local wp2 = wp2Coord:WaypointNaval(spdMs)
  wp2.task = {
    id = "ComboTask",
    params = {
      tasks = {
        { id = "SwitchWaypoint", params = { fromWaypointIndex = 2, goToWaypointIndex = 1 } },
      },
    },
  }
  pcall(function()
    entry.group:Route({ wp1, wp2 }, 1)
  end)
  entry.stationCoord = stationCoord
end

function RD.UpdateCarriers(savedCarriers)
  if not RD.CONFIG.CARRIERS_ENABLED then return end
  if not (RD.Templates.carrierGroup or (RD.Templates.carrierGroups and (RD.Templates.carrierGroups[coalition.side.BLUE] or RD.Templates.carrierGroups[coalition.side.RED]))) then
    return
  end

  local relocThresh = RD.CONFIG.CARRIER_RELOCATE_THRESHOLD_M or 20000
  local otherStation = nil

  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    local sTag = sideName(sideId)
    local tplName = (RD.Templates.carrierGroups and RD.Templates.carrierGroups[sideId]) or RD.Templates.carrierGroup
    local station = tplName and RD.ComputeCarrierStation(sideId, otherStation)
    local entry = RD.Carriers[sideId]

    -- [RD] if the carrier was sunk, stop its AIRWING (internal timers) and release the entry
    if entry and entry.group and not entry.group:IsAlive() then
      if entry.airwing then pcall(function() entry.airwing:Stop() end) end
      RD.Carriers[sideId] = nil
      entry = nil
      RD._CarrierRespawnAfter = RD._CarrierRespawnAfter or {}
      RD._CarrierRespawnAfter[sideId] = timer.getTime() + (RD.CONFIG.CARRIER_RESPAWN_SEC or 1800)
      logInfo("Carrier %s lost; AIRWING stopped and entry cleared (respawn cooldown active).", sTag)
    end
    local respawnAfter = RD._CarrierRespawnAfter and RD._CarrierRespawnAfter[sideId]
    local canRespawn = (not respawnAfter) or (timer.getTime() >= respawnAfter)

    if not entry and station and canRespawn then
      local liveGrp = GROUP:FindByName(tplName)
      local isLiveME = liveGrp and liveGrp:IsAlive()
      local grp = liveGrp
      local spawnCoord = station
      local alias = "RD_CARRIER_" .. sTag

      if not isLiveME then
        if savedCarriers and savedCarriers[sTag] and savedCarriers[sTag].x and savedCarriers[sTag].z then
          local sc = COORDINATE:New(savedCarriers[sTag].x, 0, savedCarriers[sTag].z)
          if isDeepWaterCoord(sc, RD.CONFIG.CARRIER_COAST_CLEAR_M or 25000) and isOwnSideOfFront(sc, sideId) and isSafeFromEnemySAMs(sc, sideId) then
            spawnCoord = sc
          end
        end
        local countryId = (sideId == coalition.side.BLUE) and country.id.USA or country.id.RUSSIA
        local spawner = SPAWN:NewWithAlias(tplName, alias):InitCountry(countryId)
        grp = spawner:SpawnFromCoordinate(spawnCoord)
      else
        spawnCoord = liveGrp:GetCoordinate() or station
      end

      if grp then
        entry = { side = sideId, group = grp, stationCoord = spawnCoord, isLiveME = isLiveME }
        RD.Carriers[sideId] = entry
        if not isLiveME then
          RD.RouteCarrierPatrol(entry, station)
        end

        -- Attach AIRWING to the actual aircraft carrier unit (not escort frigate)
        local cvUnit = nil
        for _, u in ipairs(grp:GetUnits() or {}) do
          local tname = (u.GetTypeName and u:GetTypeName() or ""):upper()
          if tname:find("CVN", 1, true) or tname:find("STENNIS", 1, true) or tname:find("KUZNETSOV", 1, true) or tname:find("TARAWA", 1, true) then
            cvUnit = u
            break
          end
        end
        cvUnit = cvUnit or grp:GetUnit(1)
        local chief = RD.Chiefs and RD.Chiefs[sideId]
        if cvUnit and chief then
          local okAw, aw = pcall(function()
            return AIRWING:New(cvUnit:GetName(), "AIRWING_CARRIER_" .. sTag)
          end)
          if okAw and aw then
            local sideCfg = RD.CONFIG.DEF and RD.CONFIG.DEF[sideId]
            local cAir = RD.Templates.carrierAir or {}
            local carrierRoles = {
              { role = "CAP",    tpl = cAir.CAP    or RD.Templates.cap[sideId] or (sideCfg and sideCfg.capTemplate), isDeck = (cAir.CAP ~= nil),    attr = GROUP.Attribute.AIR_FIGHTER, caps = { AUFTRAG.Type.CAP, AUFTRAG.Type.INTERCEPT }, cnt = 4 },
              { role = "SEAD",   tpl = cAir.SEAD   or RD.Templates.sead[sideId],                                       isDeck = (cAir.SEAD ~= nil),   attr = GROUP.Attribute.AIR_ATTACK,  caps = { AUFTRAG.Type.SEAD },   cnt = 2 },
              { role = "STRIKE", tpl = cAir.STRIKE or RD.Templates.strike[sideId],                                     isDeck = (cAir.STRIKE ~= nil), attr = GROUP.Attribute.AIR_ATTACK,  caps = { AUFTRAG.Type.STRIKE, AUFTRAG.Type.BOMBING }, cnt = 2 },
              { role = "CAS",    tpl = cAir.CAS    or RD.Templates.cas[sideId],                                        isDeck = (cAir.CAS ~= nil),    attr = GROUP.Attribute.AIR_ATTACK,  caps = { AUFTRAG.Type.CAS, AUFTRAG.Type.CASENHANCED, AUFTRAG.Type.BAI }, cnt = 2 },
            }
            for _, cr in ipairs(carrierRoles) do
              if cr.tpl and _DATABASE and _DATABASE.Templates and _DATABASE.Templates.Groups and _DATABASE.Templates.Groups[cr.tpl] then
                local sq = SQUADRON:New(cr.tpl, cr.cnt, alias .. "_" .. cr.role)
                sq:SetGrouping(1)
                if cr.isDeck then
                  sq:SetTakeoffType("Hot")
                else
                  sq:SetTakeoffAir()
                end
                sq:SetDespawnAfterLanding(true)
                sq:SetAttribute(cr.attr)
                -- [RD] match land airbases (100/100): at 80/80 the carrier scored 40 pts below every
                -- land squadron in LEGION.CalculateAssetMissionScore and was rarely recruited.
                sq:AddMissionCapability(cr.caps, 100)
                aw:AddSquadron(sq)
                aw:NewPayload(cr.tpl, -1, cr.caps, 100)
              end
            end
            chief:AddLegion(aw)
            aw:Start()
            entry.airwing = aw
          end
        end
        logInfo("Spawned %s from '%s' at (%.0f, %.0f) -> station (%.0f, %.0f)",
          alias, tplName, spawnCoord.x, spawnCoord.z, station.x, station.z)
      end
    elseif entry and entry.group and entry.group:IsAlive() and station and not entry.isLiveME then
      if not entry.stationCoord or entry.stationCoord:Get2DDistance(station) > relocThresh then
        RD.RouteCarrierPatrol(entry, station)
        logInfo("Relocated %s patrol to active front station (%.0f, %.0f)", sTag, station.x, station.z)
      end
    end

    otherStation = station or (entry and entry.stationCoord) or otherStation
  end
end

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

  if RD.CONFIG.DRAW_BORDER_ZONES then
    if RD.PlayZone then pcall(function() RD.PlayZone:DrawZone(nil, {0.6, 0.6, 0.6}, 0.6, {0.6, 0.6, 0.6}, 0.05) end) end
    for _, z in ipairs(RD.BorderZones.blue)     do pcall(function() z:DrawZone(nil, {0, 0.4, 1}, 0.8, {0, 0.4, 1}, 0.08) end) end
    for _, z in ipairs(RD.BorderZones.red)      do pcall(function() z:DrawZone(nil, {1, 0.2, 0.2}, 0.8, {1, 0.2, 0.2}, 0.08) end) end
    for _, z in ipairs(RD.BorderZones.conflict) do pcall(function() z:DrawZone(nil, {1, 0.8, 0}, 0.8, {1, 0.8, 0}, 0.08) end) end
  end

  -- 3. Initialize Chiefs (NO AddStrategicZone! Exclude cargo trucks, IFTs & TIC ground units from INTEL polling)
  local function isChiefSensorAgent(grp)
    if not grp then return false end
    local ok, name = pcall(function() return grp:GetName() end)
    if not ok or type(name) ~= "string" then return true end
    if name:find("CONVOY", 1, true)
       or name:find("^ATK_")
       or name:find("^DEF_")
       or name:find("^IFT_")
       or name:find("^AMBUSH_IFT_")
       or name:find("TIC", 1, true) then
      return false
    end
    return true
  end
  local blueAgents = SET_GROUP:New():FilterCoalitions("blue"):FilterFunction(isChiefSensorAgent):FilterStart()
  local redAgents  = SET_GROUP:New():FilterCoalitions("red"):FilterFunction(isChiefSensorAgent):FilterStart()
  local BlueChief  = CHIEF:New(coalition.side.BLUE, blueAgents, "BlueChief")
  local RedChief   = CHIEF:New(coalition.side.RED,  redAgents,  "RedChief")

  if RD.CONFIG.DRAW_TACTICAL_OVERVIEW then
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

  -- 5. Town discovery -> distant towns (> CITY_INDEPENDENT_DIST_M) become independent CITY OPSZONEs; nearby stay bound
  local towns = RD.DiscoverTowns(RD.PlayZone, RD.ZoneList)
  local indepDist = RD.CONFIG.CITY_INDEPENDENT_DIST_M or 15000
  local baseZonesSnapshot = {}
  for _, pz in ipairs(RD.ZoneList) do
    if pz.kind ~= "CITY" then
      table.insert(baseZonesSnapshot, pz)
    end
  end
  for _, t in ipairs(towns) do
    local cityName = "CITY-" .. t.name
    local bestParent, bestDist = nil, math.huge
    for _, pz in ipairs(baseZonesSnapshot) do
      local d = t.coord:Get2DDistance(pz.coord)
      if d < bestDist then
        bestDist = d
        bestParent = pz
      end
    end
    if not bestParent or bestDist > indepDist then
      local zCity = ZONE_RADIUS:New(cityName, t.coord:GetVec2(), RD.CONFIG.CITY_RADIUS_M)
      RD.RegisterZone(cityName, "CITY", zCity, initialOwnerForCoord(t.coord))
      logInfo("Registered independent CITY zone: %s (nearest base=%.1f km)", cityName, bestDist / 1000)
    else
      bestParent.boundCities = bestParent.boundCities or {}
      table.insert(bestParent.boundCities, {
        name         = cityName,
        rawName      = t.name,
        coord        = t.coord,
        importance   = t.importance,
        cityUpgrades = {},
      })
      logInfo("Bound city %s -> %s (%.1f km)", cityName, bestParent.name, bestDist / 1000)
    end
  end

  -- 6. Load saved state if available, then build legions & adjacency
  local saved = RD.LoadState()
  if saved then
    RD.EconomyTime = saved.economyTime or 0
    RD._LastWebCmdId = saved.lastWebCmdId or 0
    if saved.exportPool then
      RD.ExportPool[coalition.side.BLUE] = saved.exportPool.blue or 0
      RD.ExportPool[coalition.side.RED]  = saved.exportPool.red  or 0
    end
  end

  -- First pass: restore ownership/economy state so hops are accurate BEFORE spawning legions/brigades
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
  end

  RD.BuildAdjacency()
  RD.BuildNavmesh()
  RD.UpdateFrontlineHops()

  -- Second pass: hydrate AIRBASEs synchronously so players/airwings are live immediately,
  -- then stagger FOB/FARP/CITY zones in small batches (prevents Dedicated Server load freeze)
  local function hydrateZone(z)
    local sz = saved and saved.zones and saved.zones[z.name]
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
      if sz and sz.boundCities then
        for cName, slots in pairs(sz.boundCities) do
          for _, slot in ipairs(slots or {}) do
            RD.DeployCityUpgrade(z, slot, cName)
          end
        end
      end
    end
  end

  local deferredZones = {}
  for _, z in ipairs(RD.ZoneList) do
    if z.kind == "AIRBASE" then
      hydrateZone(z)
    elseif z.owner == coalition.side.BLUE or z.owner == coalition.side.RED then
      table.insert(deferredZones, z)
    end
  end
  RD.SetupSupportOrbits()
  RD.UpdateCarriers(saved and saved.carriers or nil)

  local function finalizeStartupHydration()
    RD.RecomputeSideBonuses()
    RD.UpdateNavmesh()
    RD.UpdateMapLabels()
    if saved and saved.missions and RD.Missions and RD.Missions.Restore then
      RD.Missions.Restore(saved.missions)
    end
    if not (RD.CTLD and RD.CTLD.Init) and lfs and lfs.writedir then
      local ctldPath = lfs.writedir() .. [[Missions\RealismoDinamico\RD_CTLD.lua]]
      pcall(dofile, ctldPath)
    end
    if RD.CTLD and RD.CTLD.Init then
      RD.CTLD.Init()
      if saved and saved.ctld and RD.CTLD.RestoreState then
        RD.CTLD.RestoreState(saved.ctld)
      end
    end
    if not (RD.Radio and RD.Radio.Init) and lfs and lfs.writedir then
      local radioPath = lfs.writedir() .. [[Missions\RealismoDinamico\RD_Radio.lua]]
      pcall(dofile, radioPath)
    end
    if RD.Radio and RD.Radio.Init then
      RD.Radio.Init()
    end
    logInfo("Staggered startup hydration complete (%d deferred zones restored).", #deferredZones)
  end

  local batchSize = RD.CONFIG.STARTUP_HYDRATE_BATCH_SIZE or 6
  local stepSec   = RD.CONFIG.STARTUP_HYDRATE_STEP_SEC or 0.25
  if #deferredZones > 0 and timer and timer.scheduleFunction then
    local idx = 1
    local function hydrateNextBatch()
      local stopIdx = math.min(#deferredZones, idx + batchSize - 1)
      for i = idx, stopIdx do
        local dz = deferredZones[i]
        local okH, errH = xpcall(function() hydrateZone(dz) end, debug.traceback)
        if not okH then
          logWarn("hydrateZone failed for %s: %s", tostring(dz and dz.name), tostring(errH))
        end
      end
      idx = stopIdx + 1
      if idx <= #deferredZones then
        return timer.getTime() + stepSec
      else
        pcall(finalizeStartupHydration)
        return nil
      end
    end
    timer.scheduleFunction(hydrateNextBatch, nil, timer.getTime() + stepSec)
  else
    for _, z in ipairs(deferredZones) do
      hydrateZone(z)
    end
    finalizeStartupHydration()
  end

  -- 7. Start single global economy heartbeat, web command poll & graceful 3h session restart watcher
  RD.EconomyTimer = TIMER:New(function()
    local ok, err = pcall(RD.EconomyTick)
    if not ok then
      RD._InEconomyTick = false
      logWarn("EconomyTick error (timer kept alive): %s", tostring(err))
    end
  end)
  RD.EconomyTimer:Start(RD.CONFIG.HEARTBEAT_SEC, RD.CONFIG.HEARTBEAT_SEC)
  if RD.PersistenceEnabled then
    -- [RD] never let a command-processing error kill the web/voice polling timer
    RD.WebCmdTimer = TIMER:New(function()
      local ok, err = pcall(RD.ProcessWebCommands)
      if not ok then
        logWarn("ProcessWebCommands error (timer kept alive): %s", tostring(err))
      end
    end)
    RD.WebCmdTimer:Start(5, 5)
  end

  -- Graceful 3-Hour Drain & Restart Lifecycle (Flag 9999 -> ME LOAD MISSION)
  RD.SessionStartTime   = timer.getTime()
  RD.RestartDraining    = false
  RD.RestartTriggered   = false
  RD._RestartWarn15     = false
  RD._RestartWarn5      = false
  RD._DrainStartTime    = nil
  RD._LastDrainReminder = 0

  function RD.CountActiveBattles()
    local count = 0
    local names = {}
    for _, z in ipairs(RD.ZoneList or {}) do
      local isActive = (z._raasActive == true)
        or (z.state == "ASSAULT")
        or (z.state == "STAGING" and (z.convoysProduced or 0) > 0)
      if isActive then
        count = count + 1
        table.insert(names, z.name)
      end
    end
    return count, names
  end

  local function cancelUnlaunchedBuilds()
    for _, z in ipairs(RD.ZoneList or {}) do
      if z.state == "BUILD" and (z.convoysProduced or 0) == 0 then
        local tgt = z.targetName and RD.Zones[z.targetName]
        if tgt and tgt.attackerName == z.name then
          tgt.attackerName = nil
          if tgt.state == "THREATENED" then tgt.state = "IDLE" end
        end
        z.targetName = nil
        z.state = "IDLE"
        z.buildProgress = 0
        z.supply = math.min(RD.CONFIG.MAX_SUPPLY or 20000, (z.supply or 0) + (RD.CONFIG.ATTACK_SUPPLY_COST or 10000))
        logInfo("Session restart draining: cancelled unlaunched BUILD at %s (refunded supply)", z.name)
      end
    end
  end

  function RD.CheckSessionRestart()
    if not RD.CONFIG.SESSION_RESTART_ENABLED or RD.RestartTriggered then return end
    local now = timer.getTime()
    local limitSec = RD.CONFIG.SESSION_RESTART_SEC or 10800
    local elapsed = now - (RD.SessionStartTime or 0)
    local remaining = limitSec - elapsed

    if not RD.RestartDraining then
      if remaining <= 900 and remaining > 300 and not RD._RestartWarn15 then
        RD._RestartWarn15 = true
        pcall(trigger.action.outText,
          "[CAMPAIGN] Aviso: En 15 minutos se cerrarán nuevos combates RAAS para el reinicio programado de misión (3h).", 20)
        logInfo("Session restart warning: 15 min remaining before drain mode.")
      elseif remaining <= 300 and remaining > 0 and not RD._RestartWarn5 then
        RD._RestartWarn5 = true
        pcall(trigger.action.outText,
          "[CAMPAIGN] Aviso: En 5 minutos se cerrarán nuevos combates RAAS para el reinicio programado de misión (3h).", 20)
        logInfo("Session restart warning: 5 min remaining before drain mode.")
      elseif remaining <= 0 then
        RD.RestartDraining = true
        RD._DrainStartTime = now
        RD._LastDrainReminder = now
        cancelUnlaunchedBuilds()
        local activeCnt = RD.CountActiveBattles()
        if activeCnt > 0 then
          pcall(trigger.action.outText, string.format(
            "[CAMPAIGN] 3 horas alcanzadas — No se lanzarán más combates RAAS ni convoyes. Quedan %d combate(s) activo(s); la misión se reiniciará automáticamente al finalizar.",
            activeCnt), 25)
          logInfo("Session restart: entered DRAIN mode (activeBattles=%d).", activeCnt)
        end
      end
    end

    if RD.RestartDraining and not RD.RestartTriggered then
      local activeCnt, activeNames = RD.CountActiveBattles()
      local drainElapsed = now - (RD._DrainStartTime or now)
      local maxDrain = RD.CONFIG.SESSION_RESTART_MAX_DRAIN_SEC or 1800
      local timedOut = (maxDrain > 0) and (drainElapsed >= maxDrain)

      if activeCnt == 0 or timedOut then
        RD.RestartTriggered = true
        local reason = (activeCnt == 0) and "scheduled_3h_restart" or "scheduled_3h_restart_drain_timeout"
        pcall(trigger.action.outText,
          "[CAMPAIGN] Combates finalizados. Guardando progreso de la campaña y reiniciando misión en 10 segundos...", 15)
        logInfo("Session restart: triggering save (%s) and Flag %s in 10s (activeBattles=%d).",
          reason, tostring(RD.CONFIG.SESSION_RESTART_FLAG or "9999"), activeCnt)
        pcall(RD.SaveState, reason)
        TIMER:New(function()
          local flagId = RD.CONFIG.SESSION_RESTART_FLAG or "9999"
          logInfo("Session restart: setting User Flag %s = 1 (LOAD MISSION).", tostring(flagId))
          pcall(trigger.action.setUserFlag, flagId, 1)
        end):Start(10)
      else
        local remInterval = RD.CONFIG.SESSION_RESTART_REMINDER_SEC or 300
        if (now - (RD._LastDrainReminder or 0)) >= remInterval then
          RD._LastDrainReminder = now
          pcall(trigger.action.outText, string.format(
            "[CAMPAIGN] Reinicio de misión en espera: quedan %d combate(s) RAAS activo(s) (%s). Se reiniciará automáticamente al finalizar.",
            activeCnt, table.concat(activeNames, ", ")), 20)
        end
      end
    end
  end

  if RD.CONFIG.SESSION_RESTART_ENABLED then
    RD.SessionRestartTimer = TIMER:New(function()
      pcall(RD.CheckSessionRestart)
    end)
    RD.SessionRestartTimer:Start(30, 30)
  end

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

    -- O(1) indexed lookup for SAM units, FOB upgrades, and City upgrades (zero 136-zone loops on TIC/unit deaths)
    local samZone = RD._TrackedSamUnitToZone[iniName]
    if samZone then
      RD._TrackedSamUnitToZone[iniName] = nil
      if samZone.samGroup and (samZone.samLevel or 0) > 0 then
        if not samZone.samGroup:IsAlive() or not RD.HasAliveSamEmitters(samZone.samGroup) then
          local oldGrp = samZone.samGroup
          unindexSamGroup(oldGrp, samZone)
          logInfo("Sabotage/SEAD: SAM (%s) destroyed/blinded at %s (-%d supply)",
            SAM_LABELS[samZone.samLevel] or "?", samZone.name, RD.CONFIG.SABOTAGE_SAM_PENALTY or 15)
          samZone.samLevel = 0
          samZone.samGroup = nil
          samZone.samInitialUnits = nil
          samZone.samDamaged = false
          samZone.supply = math.max(0, samZone.supply - (RD.CONFIG.SABOTAGE_SAM_PENALTY or 15))
          SCHEDULER:New(nil, function()
            pcall(function() if oldGrp.IsAlive and oldGrp:IsAlive() then oldGrp:Destroy() end end)
          end, {}, 0.1)
          RD.OnCampaignEvent("SAM_DESTROYED", samZone, { deadName = iniName })
          if RD.UpdateNavmesh then RD.UpdateNavmesh() end
        elseif samZone.samInitialUnits and RD.CountAliveSamUnits(samZone.samGroup) < samZone.samInitialUnits and not samZone.samDamaged then
          samZone.samDamaged = true
        end
      end
    end

    local parkedEntry = RD._TrackedParkedStaticToEntry and RD._TrackedParkedStaticToEntry[iniName]
    if parkedEntry and parkedEntry.zone then
      RD._TrackedParkedStaticToEntry[iniName] = nil
      local pz = parkedEntry.zone
      local ptpl = parkedEntry.tplName
      if pz.parkedStatics and pz.parkedStatics[ptpl] then
        for i = #pz.parkedStatics[ptpl], 1, -1 do
          if pz.parkedStatics[ptpl][i].name == iniName then
            table.remove(pz.parkedStatics[ptpl], i)
            break
          end
        end
      end
      if pz.legion and pz.legion.cohorts then
        for _, cohort in ipairs(pz.legion.cohorts) do
          if cohort.templatename == ptpl and (cohort.Ngroups or 0) > 0 then
            cohort.Ngroups = math.max(0, cohort.Ngroups - 1)
            logInfo("Tarmac Strike: parked %s (%s) destroyed at %s -> squadron stock now %d",
              tostring(ptpl), tostring(iniName), pz.name, cohort.Ngroups)
            break
          end
        end
      end
    end

    local fobUpg = RD._TrackedFobUpgToZone[iniName]
    if fobUpg and fobUpg.zone then
      RD._TrackedFobUpgToZone[iniName] = nil
      local z = fobUpg.zone
      local lvl = fobUpg.level
      if z.upgradeStatics and z.upgradeStatics[lvl] then
        z.upgradeStatics[lvl] = nil
        local pen = RD.CONFIG.SABOTAGE_FOB_UPG_PENALTY or 20
        z.supply = math.max(0, z.supply - pen)
        logInfo("Sabotage/Strike: FOBUPGRADE%d destroyed at %s (-%d supply)", lvl, z.name, pen)
        RD.RecomputeSideBonuses()
        RD.OnCampaignEvent("UPGRADE_DESTROYED", z, { kind = "FOB", slot = lvl, deadName = iniName })
      end
    end

    local cityUpg = RD._TrackedCityUpgToZone[iniName]
    if cityUpg and cityUpg.zone then
      RD._TrackedCityUpgToZone[iniName] = nil
      local z = cityUpg.zone
      local c = cityUpg.city
      local slot = cityUpg.slot
      local tbl = c and c.cityUpgrades or z.cityUpgrades
      if tbl and tbl[slot] then
        tbl[slot] = nil
        local pen = RD.CONFIG.SABOTAGE_CITY_UPG_PENALTY or 25
        z.supply = math.max(0, z.supply - pen)
        if z.owner == coalition.side.BLUE or z.owner == coalition.side.RED then
          RD.ExportPool[z.owner] = math.max(0, (RD.ExportPool[z.owner] or 0) - pen)
        end
        if c then
          logInfo("Sabotage/Strike: CITYUPGRADE%d (%s) destroyed at %s (parent=%s, -%d supply & pool)",
            slot, CITY_UPGRADE_NAMES[slot] or "?", c.name, z.name, pen)
          RD.RecomputeSideBonuses()
          RD.OnCampaignEvent("UPGRADE_DESTROYED", z, { kind = "CITY", slot = slot, cityName = c.name, deadName = iniName })
        else
          logInfo("Sabotage/Strike: CITYUPGRADE%d (%s) destroyed at %s (-%d supply & pool)",
            slot, CITY_UPGRADE_NAMES[slot] or "?", z.name, pen)
          RD.RecomputeSideBonuses()
          RD.OnCampaignEvent("UPGRADE_DESTROYED", z, { kind = "CITY", slot = slot, deadName = iniName })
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
