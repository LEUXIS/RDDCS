-- ============================================================================
-- RD_Missions.lua — Unified Mission Board, Player Interaction & AI Fallback
-- Load order: Moose.lua -> TIC_v1_1_campaign.lua -> RD_JSON.lua -> RD_Campaign.lua -> RD_Missions.lua
-- Zero new polling timers: piggybacks on RD.EconomyTick() and DCS/MOOSE events.
-- ============================================================================

RD = RD or {}
RD.Missions = RD.Missions or {}

local M = RD.Missions

M.CONFIG = {
  MAX_BOARD_SIZE              = 10,   -- max open+active missions per side
  DEFAULT_TTL_TICKS           = 2,    -- 2 * 300 s = 10 min before AI fallback
  AI_FALLBACK_ENABLED         = true,
  BAI_ENABLED                 = false, -- disabled for now per user request
  CAS_ENABLED                 = true,  -- enabled with SetDetection + EngageTargetsInZone + boosted GLSCO spotter
  MAX_AI_FALLBACKS_PER_TICK   = 2,    -- per side per 5-min tick
  SABOTAGE_HELO_PENALTY       = 3000,
  AI_REWARD_MULTIPLIER        = 0,    -- AI completions do not generate free supply (player-only rewards)
  CAS_DURATION_SEC            = 1200, -- 20 min execution cap for AI CAS
  CAP_DURATION_SEC            = 1500, -- 25 min execution cap for AI CAP
  CAP_ENGAGE_RANGE_NM         = 45,   -- NM detection/engagement radius around CAP flights (AFDP 3-0)
  CAP_MAX_STANDING_PER_SIDE   = 2,    -- standing frontline/airbase CAPs per side
  MIN_CAP_BEFORE_OFFENSE      = 1,    -- AFDP 5-0 gate: require active CAP before offensive sorties
  QUEUED_TIMEOUT_TICKS        = 2,    -- cancel AI auftrag if still PLANNED/QUEUED/REQUESTED after N ticks
  MAX_TARGET_RETRIES          = 2,    -- max consecutive AI failures per side/type/target before cooldown
  TARGET_RETRY_COOLDOWN_TICKS = 4,    -- cooldown ticks before retrying AI dispatch on a repeatedly failed target
  PLAYER_PARTICIPATION_DIST_M = 30000,-- max distance from target zone to credit player in TIC_RESOLVED
  CAPS_BY_TYPE = {
    SEAD     = 3,
    STRIKE   = 3,
    CAS      = 2,
    BAI      = 2,
    CAP      = 3,
    RESUPPLY = 2,
  },
  REWARD_SUPPLY = {
    SEAD     = 3000,
    STRIKE   = 4000,
    CAS      = 3500,
    BAI      = 3000,
    CAP      = 2500,
    RESUPPLY = 4500,
  },
  AI_SORTIE_COST = {
    SEAD     = 1500,
    STRIKE   = 2000,
    CAS      = 1500,
    BAI      = 1500,
    CAP      = 1000,
    RESUPPLY = 0,
  },
  RESUPPLY_LOW_SUPPLY_FRAC     = 0.35, -- v2 scale: RESUPPLY mission when zone supply < 35% of MAX_SUPPLY
  RESUPPLY_VIRTUAL_AMOUNT_FRAC = 0.05, -- v2 scale: virtual Export Pool -> zone transfer = 5% of MAX_SUPPLY
}

-- [RD] v2-economy resupply thresholds (were hardcoded v1 values 40/60/+25 against MAX_SUPPLY=20000)
local function resupplyLowThreshold()
  local maxSup = (RD.CONFIG and RD.CONFIG.MAX_SUPPLY) or 20000
  return math.max(100, math.floor(maxSup * (M.CONFIG.RESUPPLY_LOW_SUPPLY_FRAC or 0.35)))
end

local function resupplyVirtualAmount()
  local maxSup = (RD.CONFIG and RD.CONFIG.MAX_SUPPLY) or 20000
  return math.max(100, math.floor(maxSup * (M.CONFIG.RESUPPLY_VIRTUAL_AMOUNT_FRAC or 0.05)))
end

M.Board = {
  [coalition.side.BLUE] = {},
  [coalition.side.RED]  = {},
}
M.NextId = 101
M.GroupMenus = {}
M.PlayerMission = {}     -- playerName -> { side = sideId, id = missionId }
M.SabotageCooldown = {}  -- unitName -> lastTick
M.TargetRetryState = {}  -- "side:type:targetZone" -> { failures = n, cooldownUntilTick = tick }
M.UnitPlayerName = {}    -- unitName -> playerName (fallback for Dead/Crash/Leave events)
M.PlayerUnitName = {}    -- playerName -> unitName

local function logInfo(fmt, ...)
  env.info("[MISSIONS] " .. string.format(fmt, ...))
end

local function logWarn(fmt, ...)
  env.warning("[MISSIONS] " .. string.format(fmt, ...))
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

local function logRD(eventName, m, reason, extra)
  local mId    = m and m.id or "none"
  local mType  = m and m.type or "UNKNOWN"
  local mSide  = m and sideName(m.side) or "NEUTRAL"
  local mState = m and m.state or "UNKNOWN"
  local zone   = m and m.targetZone or "UNKNOWN"
  local suffix = (extra and extra ~= "") and (" " .. extra) or ""
  env.info(string.format(
    "[RD] MISSION event=%s missionId=%s type=%s side=%s zone=%s state=%s reason=%s%s",
    tostring(eventName), tostring(mId), tostring(mType), tostring(mSide),
    tostring(zone), tostring(mState), tostring(reason or "unspecified"), suffix
  ))
end

local function targetKey(m)
  return string.format("%s:%s:%s", tostring(m and m.side or ""), tostring(m and m.type or ""), tostring(m and m.targetZone or ""))
end

local function countType(sideId, mType)
  local n = 0
  for _, m in ipairs(M.Board[sideId] or {}) do
    if m.type == mType and (m.state == "OPEN" or m.state == "PLAYER_ASSIGNED" or m.state == "AI_ACTIVE") then
      n = n + 1
    end
  end
  return n
end

local function hasDuplicate(sideId, mType, targetZone)
  for _, m in ipairs(M.Board[sideId] or {}) do
    if m.type == mType and m.targetZone == targetZone and (m.state == "OPEN" or m.state == "PLAYER_ASSIGNED" or m.state == "AI_ACTIVE") then
      return true
    end
  end
  return false
end

local function findMissionById(id)
  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    for _, m in ipairs(M.Board[sideId] or {}) do
      if m.id == id then
        return m, sideId
      end
    end
  end
  return nil, nil
end

local function assignMissionCode(sideId)
  local used = {}
  for _, m in ipairs(M.Board[sideId] or {}) do
    if m.code then used[m.code] = true end
  end
  for a = 1, 4 do
    for b = 1, 4 do
      for c = 1, 4 do
        local code = string.format("%d%d%d", a, b, c)
        if not used[code] then return code end
      end
    end
  end
  return nil
end

local function findMissionByCode(sideId, codeStr)
  local target = tostring(codeStr or "")
  for _, m in ipairs(M.Board[sideId] or {}) do
    if m.code == target then
      return m, sideId
    end
  end
  return nil, nil
end

local function getZoneTargetStatic(z)
  if not z then return nil end
  if z.kind == "CITY" and z.cityUpgrades then
    for slot = 1, 4 do
      local st = z.cityUpgrades[slot]
      if st and st.IsAlive and st:IsAlive() then
        return st, string.format("CITYUPGRADE%d", slot)
      end
    end
  elseif z.kind == "FOB" and z.upgradeStatics then
    for lvl = 1, (RD.CONFIG.FOB_MAX_UPGRADE or 3) do
      local st = z.upgradeStatics[lvl]
      if st and st.IsAlive and st:IsAlive() then
        return st, string.format("FOBUPGRADE%d", lvl)
      end
    end
  end
  for _, c in ipairs(z.boundCities or {}) do
    for slot = 1, 4 do
      local st = c.cityUpgrades and c.cityUpgrades[slot]
      if st and st.IsAlive and st:IsAlive() then
        return st, string.format("CITYUPGRADE%d", slot)
      end
    end
  end
  return nil, nil
end

local function formatCoordBrief(coord)
  if not coord then return "N/A" end
  local ok, ll = pcall(function() return coord:ToStringLLDDM() end)
  if ok and ll then return ll end
  return string.format("x=%.0f z=%.0f", coord.x or 0, coord.z or 0)
end

local function notifyCoalition(sideId, text, dur)
  trigger.action.outTextForCoalition(sideId, "[MISSIONS] " .. text, dur or 10)
end

local function notifyGroup(groupObj, text, dur)
  if groupObj and groupObj.GetID then
    trigger.action.outTextForGroup(groupObj:GetID(), "[MISSIONS] " .. text, dur or 12)
  end
end

-- Check whether a SAM GROUP still has at least one alive radar/SEAD emitter unit.
-- Falls back to any alive unit only if the group has no units tagged as SEAD/radar emitters.
local function hasAliveSamEmitters(grp)
  if not grp then return false end
  local okAlive, grpAlive = pcall(function() return grp.IsAlive and grp:IsAlive() end)
  if not okAlive or not grpAlive then return false end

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
      if okSead and hasSead == true then
        isEmitter = true
      end
      if not isEmitter and Unit and Unit.SensorType and Unit.SensorType.RADAR then
        local okSens, hasRadarSens = pcall(function() return u.HasSensors and u:HasSensors(Unit.SensorType.RADAR) end)
        if okSens and hasRadarSens == true then
          isEmitter = true
        end
      end
      if not isEmitter then
        local okRad, radarOn = pcall(function() return u.GetRadar and select(1, u:GetRadar()) end)
        if okRad and radarOn == true then
          isEmitter = true
        end
      end

      if isEmitter then
        sawEmitter = true
        if isAlive then aliveEmitter = true end
      end
    end
  end

  if sawEmitter then
    return aliveEmitter
  end
  return anyAlive
end

local function getSpecificTargetStatic(z, targetRef)
  if not z then return nil end
  if targetRef and targetRef ~= "" then
    if z.kind == "CITY" and z.cityUpgrades then
      for slot = 1, 4 do
        local st = z.cityUpgrades[slot]
        if st and st.GetName and st:GetName() == targetRef then
          if st.IsAlive and st:IsAlive() then return st end
          return nil
        end
      end
    end
    if z.upgradeStatics then
      local maxLvl = (RD.CONFIG and RD.CONFIG.UPGRADE_MAX) or 3
      for lvl = 1, maxLvl do
        local st = z.upgradeStatics[lvl]
        if st and st.GetName and st:GetName() == targetRef then
          if st.IsAlive and st:IsAlive() then return st end
          return nil
        end
      end
    end
    if z.baseStatics then
      for _, st in pairs(z.baseStatics) do
        if st and st.GetName and st:GetName() == targetRef then
          if st.IsAlive and st:IsAlive() then return st end
          return nil
        end
      end
    end
    for _, c in ipairs(z.boundCities or {}) do
      for slot = 1, 4 do
        local st = c.cityUpgrades and c.cityUpgrades[slot]
        if st and st.GetName and st:GetName() == targetRef then
          if st.IsAlive and st:IsAlive() then return st end
          return nil
        end
      end
    end
    if STATIC and STATIC.FindByName then
      local ok, st = pcall(function() return STATIC:FindByName(targetRef, false) end)
      if ok and st and st.IsAlive and st:IsAlive() then
        return st
      end
    end
    return nil
  end
  return getZoneTargetStatic(z)
end

local function isSpecificStaticAlive(z, targetRef)
  return getSpecificTargetStatic(z, targetRef) ~= nil
end

local function findGroupAliveByName(name)
  if not name or name == "" then return nil, false end
  if not GROUP or not GROUP.FindByName then return nil, false end
  local ok, grp = pcall(function() return GROUP:FindByName(name) end)
  if not ok or not grp then return nil, false end
  local okA, alive = pcall(function() return grp.IsAlive and grp:IsAlive() end)
  return grp, (okA and alive == true)
end

function M.IsTargetDead(m)
  if not m then return false end
  local z = RD.Zones and RD.Zones[m.targetZone]
  if not z then return false end

  if m.type == "SEAD" then
    if z.samGroup then
      return not hasAliveSamEmitters(z.samGroup)
    end
    if m.targetRef then
      local grp, alive = findGroupAliveByName(m.targetRef)
      if grp and alive then
        return not hasAliveSamEmitters(grp)
      end
    end
    return (z.samLevel or 0) == 0
  elseif m.type == "STRIKE" then
    return not isSpecificStaticAlive(z, m.targetRef)
  elseif m.type == "BAI" then
    if not M.CONFIG.BAI_ENABLED then return false end
    if m.targetRef then
      if RD._DeliveredConvoyGroups and RD._DeliveredConvoyGroups[m.targetRef] then
        return false
      end
      local grp, alive = findGroupAliveByName(m.targetRef)
      if grp then
        m.sawLiveGroup = true
        return not alive
      end
      if m.isGroupTarget or m.sawLiveGroup then
        return true
      end
      local atk = RD.Zones and RD.Zones[m.targetRef]
      if atk then
        local activeAssault = (atk.targetName == z.name) and (atk.state == "BUILD" or atk.state == "STAGING" or atk.state == "ASSAULT")
        return (not activeAssault) and (z.attackerName ~= m.targetRef)
      end
    end
    return false
  elseif m.type == "CAS" then
    if m.targetRef and m.targetRef ~= z.name then
      local grp, alive = findGroupAliveByName(m.targetRef)
      if grp then
        return not alive
      end
    end
    return z.owner == m.side and z.state ~= "ASSAULT" and z.state ~= "THREATENED"
  elseif m.type == "RESUPPLY" then
    return z.owner == m.side
  elseif m.type == "CAP" then
    return true
  end

  return false
end

local function cancelAuftrag(m, reason)
  if not m or not m.auftrag then return end
  local auf = m.auftrag
  m.auftrag = nil
  local ok, err = pcall(function()
    if auf.IsNotOver and auf:IsNotOver() then
      auf:Cancel()
    elseif auf.Cancel then
      auf:Cancel()
    end
  end)
  if not ok then
    logWarn("Failed to cancel auftrag for mission #%s: %s", tostring(m.id), tostring(err))
  end
  logRD("CANCELLED", m, reason or "auftrag_cancelled")
end

local function recordTargetFailure(m)
  if not m then return end
  local key = targetKey(m)
  local curTick = RD.HeartbeatTicks or 0
  local st = M.TargetRetryState[key] or { failures = 0, cooldownUntilTick = 0 }
  st.failures = (st.failures or 0) + 1
  if st.failures >= (M.CONFIG.MAX_TARGET_RETRIES or 2) then
    st.cooldownUntilTick = curTick + (M.CONFIG.TARGET_RETRY_COOLDOWN_TICKS or 4)
  end
  M.TargetRetryState[key] = st
end

local function failMission(m, reason, recordRetry)
  if not m or m.state == "DONE" or m.state == "FAILED" then return end
  cancelAuftrag(m, reason)
  if m.assignedTo and M.PlayerMission[m.assignedTo] and M.PlayerMission[m.assignedTo].id == m.id then
    M.PlayerMission[m.assignedTo] = nil
  end
  m.state = "FAILED"
  if recordRetry then
    recordTargetFailure(m)
  end
  logRD("FAILED", m, reason or "failed")
end

local function deductAISortieCost(sideId, mType, targetZoneName)
  local cost = (M.CONFIG.AI_SORTIE_COST and M.CONFIG.AI_SORTIE_COST[mType]) or 0
  if cost <= 0 then return true, 0, "free" end

  local bestBase = nil
  local bestSupply = -1
  for _, z in ipairs(RD.ZoneList or {}) do
    if z and z.owner == sideId and (z.kind == "AIRBASE" or z.kind == "FARP") then
      local s = z.supply or 0
      if s > bestSupply then
        bestSupply = s
        bestBase = z
      end
    end
  end

  local pool = (RD.ExportPool and RD.ExportPool[sideId]) or 0
  local baseAvail = (bestBase and (bestBase.supply or 0)) or 0

  if bestBase and baseAvail >= cost then
    bestBase.supply = math.max(0, baseAvail - cost)
    return true, cost, bestBase.name
  elseif pool >= cost then
    RD.ExportPool[sideId] = math.max(0, pool - cost)
    return true, cost, "ExportPool"
  elseif bestBase and (baseAvail + pool) >= cost then
    local fromPool = cost - baseAvail
    bestBase.supply = 0
    if RD.ExportPool then
      RD.ExportPool[sideId] = math.max(0, pool - fromPool)
    end
    return true, cost, bestBase.name .. "+ExportPool"
  end

  return false, cost, "insufficient_supply"
end

local function extractPlayerName(EventData)
  if not EventData then return nil end
  if type(EventData.IniPlayerName) == "string" and EventData.IniPlayerName ~= "" then
    return EventData.IniPlayerName
  end
  local u = EventData.IniUnit
  if u and u.GetPlayerName then
    local ok, pName = pcall(function() return u:GetPlayerName() end)
    if ok and type(pName) == "string" and pName ~= "" then
      return pName
    end
  end
  local uName = EventData.IniDCSUnitName or EventData.IniUnitName
  if not uName and u and u.GetName then
    local ok, n = pcall(function() return u:GetName() end)
    if ok then uName = n end
  end
  if uName and M.UnitPlayerName[uName] then
    return M.UnitPlayerName[uName]
  end
  return nil
end

local function isPlayerVerifiedParticipant(m, zone)
  if not m or m.state ~= "PLAYER_ASSIGNED" or not m.assignedTo then return false end
  if m.playerParticipated then return true end
  local uName = M.PlayerUnitName[m.assignedTo]
  if not uName or not UNIT or not UNIT.FindByName then return false end
  local ok, u = pcall(function() return UNIT:FindByName(uName) end)
  if not ok or not u then return false end
  local okAlive, alive = pcall(function() return u:IsAlive() end)
  if not okAlive or not alive then return false end
  if zone and zone.coord then
    local okDist, dist = pcall(function()
      local uc = u:GetCoordinate()
      return uc and uc:Get2DDistance(zone.coord) or nil
    end)
    if okDist and dist and dist <= (M.CONFIG.PLAYER_PARTICIPATION_DIST_M or 30000) then
      return true
    end
  end
  return false
end

local function reopenPlayerMission(playerName, reason)
  local ref = playerName and M.PlayerMission[playerName]
  if not ref then return end
  M.PlayerMission[playerName] = nil
  local m = findMissionById(ref.id)
  if m and m.state == "PLAYER_ASSIGNED" then
    m.assignedTo = nil
    m.playerParticipated = nil
    if M.IsMissionStillValid(m) then
      m.state = "OPEN"
      m.expiresAtTick = (RD.HeartbeatTicks or 0) + 1
      logRD("REOPENED", m, reason, string.format("player=%q", tostring(playerName)))
      logInfo("Reopened mission #%d (%s -> %s) after %s (%s)", m.id, m.type, m.targetZone, tostring(playerName), tostring(reason))
    else
      failMission(m, tostring(reason) .. "_invalid", false)
    end
  end
end

-- ============================================================================
-- 1. MISSION CREATION & VALIDATION
-- ============================================================================
function M.AddMission(sideId, mType, z, targetRef, coord, desc, ttlOverride)
  local board = M.Board[sideId]
  if not board or not z then return nil end
  if #board >= M.CONFIG.MAX_BOARD_SIZE then return nil end
  if countType(sideId, mType) >= (M.CONFIG.CAPS_BY_TYPE[mType] or 2) then return nil end
  if hasDuplicate(sideId, mType, z.name) then return nil end

  local id = M.NextId
  M.NextId = M.NextId + 1

  local c = coord or z.coord
  local ttl = (ttlOverride ~= nil) and ttlOverride or (M.CONFIG.DEFAULT_TTL_TICKS or 2)
  local rec = {
    id            = id,
    code          = assignMissionCode(sideId),
    side          = sideId,
    type          = mType,
    state         = "OPEN",
    targetZone    = z.name,
    targetRef     = targetRef,
    coord         = c and { x = c.x, z = c.z } or nil,
    description   = desc or string.format("%s at %s", mType, z.name),
    createdTick   = RD.HeartbeatTicks or 0,
    expiresAtTick = (RD.HeartbeatTicks or 0) + ttl,
    assignedTo    = nil,
    auftrag       = nil,
    rewardSupply  = M.CONFIG.REWARD_SUPPLY[mType] or 30,
  }
  table.insert(board, rec)
  logInfo("Generated #%d [%s] %s -> %s (AI fallback at tick %d)",
    id, sideName(sideId), mType, z.name, rec.expiresAtTick)
  return rec
end

function M.IsMissionStillValid(m)
  local z = RD.Zones and RD.Zones[m.targetZone]
  if not z then return false end

  if m.type == "SEAD" then
    return z.owner == enemyOf(m.side) and (z.samLevel or 0) >= 1 and z.samGroup and hasAliveSamEmitters(z.samGroup)
  elseif m.type == "STRIKE" then
    if z.owner ~= enemyOf(m.side) then return false end
    return isSpecificStaticAlive(z, m.targetRef)
  elseif m.type == "CAS" then
    if not M.CONFIG.CAS_ENABLED then return false end
    return z.state == "ASSAULT" or z.state == "THREATENED"
  elseif m.type == "BAI" then
    if not M.CONFIG.BAI_ENABLED then return false end
    if m.targetRef then
      if RD._DeliveredConvoyGroups and RD._DeliveredConvoyGroups[m.targetRef] then
        return false
      end
      local grp, alive = findGroupAliveByName(m.targetRef)
      if grp then
        m.sawLiveGroup = true
        return alive
      end
      if m.isGroupTarget or m.sawLiveGroup then
        return false
      end
    end
    return z.state == "THREATENED" or (z.attackerName ~= nil)
  elseif m.type == "CAP" then
    return z.state == "ASSAULT" or z.state == "THREATENED" or (z.owner == m.side and (z.hop or 99) <= 1) or z.hop == 0
  elseif m.type == "RESUPPLY" then
    return z.owner == m.side and (z.state == "RESUPPLY" or (z.supply or 0) < resupplyLowThreshold())
  end
  return true
end

function M.GenerateFromCampaignState()
  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    local enemy = enemyOf(sideId)

    -- 0. AFDP 3-0 / 1-1: Standing & predictive CAP over threatened / frontline friendly zones
    local capCandidates = {}
    for _, z in ipairs(RD.ZoneList) do
      if z.owner == sideId then
        local prio = nil
        if z.state == "ASSAULT" or z.state == "THREATENED" then
          prio = 1
        elseif (z.hop or 99) == 0 and z.kind == "AIRBASE" then
          prio = 2
        elseif (z.hop or 99) == 0 then
          prio = 3
        end
        if prio then
          table.insert(capCandidates, { zone = z, prio = prio })
        end
      end
    end
    table.sort(capCandidates, function(a, b) return a.prio < b.prio end)
    local capAdded = 0
    local maxStandingCap = M.CONFIG.CAP_MAX_STANDING_PER_SIDE or 2
    for _, cand in ipairs(capCandidates) do
      if capAdded >= maxStandingCap then break end
      local z = cand.zone
      local desc = (cand.prio == 1)
        and string.format("CAP: Defend %s airspace & ground units", z.name)
        or string.format("CAP: Frontline air superiority over %s", z.name)
      if M.AddMission(sideId, "CAP", z, z.name, z.coord, desc, 0) then
        capAdded = capAdded + 1
      end
    end

    -- 0b. AFDP 2-0: BAI against closest frontline enemy supply convoys (disabled when BAI_ENABLED = false)
    if M.CONFIG.BAI_ENABLED then
      local maxBaiDist = (RD.CONFIG and RD.CONFIG.HELO_BAI_MAX_DIST_M) or 60000
      local convoyTargets = {}
      for _, sm in ipairs(RD.SupplyMissions or {}) do
        if (sm.status == "IN_TRANSIT" or sm.status == "UNLOADING") and sm.side == enemy and sm.transport == "CONVOY" and sm.auftrag and sm.auftrag.GetOpsGroups then
          local destZ = RD.Zones and RD.Zones[sm.to]
          local srcZ  = RD.Zones and RD.Zones[sm.from]
          local nearFront = (destZ and (destZ.hop or 99) <= 1) or (srcZ and (srcZ.hop or 99) <= 1)
          if destZ and nearFront then
            pcall(function()
              for _, og in ipairs(sm.auftrag:GetOpsGroups() or {}) do
                local grp = og.GetGroup and og:GetGroup()
                if grp and grp:IsAlive() then
                  local gc = grp:GetCoordinate()
                  local gName = grp:GetName()
                  if gc and gName and not (RD._DeliveredConvoyGroups and RD._DeliveredConvoyGroups[gName]) then
                    local minDist = math.huge
                    for _, fz in ipairs(RD.ZoneList) do
                      if fz.owner == sideId and (fz.hop or 99) <= 1 and fz.coord then
                        local d = gc:Get2DDistance(fz.coord)
                        if d < minDist then minDist = d end
                      end
                    end
                    if minDist <= maxBaiDist then
                      table.insert(convoyTargets, {
                        zone = destZ,
                        grpName = gName,
                        coord = gc,
                        dist = minDist,
                        from = sm.from,
                        to = sm.to,
                      })
                    end
                  end
                end
              end
            end)
          end
        end
      end
      table.sort(convoyTargets, function(a, b) return a.dist < b.dist end)
      for _, ct in ipairs(convoyTargets) do
        local rec = M.AddMission(sideId, "BAI", ct.zone, ct.grpName, ct.coord,
          string.format("BAI: Destroy enemy supply convoy (%s -> %s)", tostring(ct.from), tostring(ct.to)), 0)
        if rec then
          rec.isGroupTarget = true
          rec.sawLiveGroup = true
        end
      end
    end

    for _, z in ipairs(RD.ZoneList) do
      -- 1. SEAD against frontline enemy SAMs
      if z.owner == enemy and (z.hop or 99) <= 1 and (z.samLevel or 0) >= 1 and z.samGroup and z.samGroup:IsAlive() and hasAliveSamEmitters(z.samGroup) then
        local sc = z.samGroup:GetCoordinate()
        M.AddMission(sideId, "SEAD", z, z.samGroup:GetName(), sc,
          string.format("SEAD: Destroy enemy SAM at %s", z.name))
      end

      -- 2. AFDP 3-02: STRIKE against strategic structures (when SAMs <= L1 or emitters dead)
      local samCleared = (z.samLevel or 0) <= 1 or (z.samGroup and not hasAliveSamEmitters(z.samGroup))
      if z.owner == enemy and (z.hop or 99) <= 2 and samCleared then
        local st, label = getZoneTargetStatic(z)
        if st then
          M.AddMission(sideId, "STRIKE", z, st:GetName(), st:GetCoordinate(),
            string.format("STRIKE: Destroy %s at %s", label, z.name))
        end
      end

      -- 3. RESUPPLY for friendly frontline zones low on supply
      if z.owner == sideId and (z.hop or 99) <= 1 and (z.state == "RESUPPLY" or (z.supply or 0) < resupplyLowThreshold()) then
        M.AddMission(sideId, "RESUPPLY", z, z.name, z.coord,
          string.format("RESUPPLY: Deliver supplies to %s (%d/%d)", z.name, math.floor(z.supply), RD.CONFIG.MAX_SUPPLY))
      end
    end
  end
end

-- ============================================================================
-- 2. COMPLETION, REWARDS & AI FALLBACK (AUFTRAG)
-- ============================================================================
function M.CompleteMission(m, byPlayer, reason)
  if not m or m.state == "DONE" or m.state == "FAILED" then return false end

  -- Direct target-death verification before completing combat missions
  if m.type == "SEAD" or m.type == "STRIKE" or m.type == "CAS" or m.type == "BAI" then
    if not M.IsTargetDead(m) then
      logRD("FAILED", m, "target_still_alive_on_complete_check", string.format("by=%q", tostring(byPlayer or "AI")))
      return false
    end
  end

  if m.auftrag then
    cancelAuftrag(m, "mission_completed")
  end

  m.state = "DONE"
  M.TargetRetryState[targetKey(m)] = nil

  if m.assignedTo and M.PlayerMission[m.assignedTo] and M.PlayerMission[m.assignedTo].id == m.id then
    M.PlayerMission[m.assignedTo] = nil
  end

  local isPlayer = (type(byPlayer) == "string" and byPlayer ~= "" and byPlayer ~= "AI Squadron" and byPlayer ~= "AI Flight" and not byPlayer:match("^AI "))
  local baseReward = m.rewardSupply or 30
  local reward = isPlayer and baseReward or math.floor(baseReward * (M.CONFIG.AI_REWARD_MULTIPLIER or 0))

  if reward > 0 and RD.ExportPool then
    local poolBase = (RD.CONFIG and RD.CONFIG.EXPORT_POOL_MAX) or 500
    local poolBonus = (RD.SideBonuses and RD.SideBonuses[m.side] and RD.SideBonuses[m.side].poolCapBonus) or 0
    local poolCap = poolBase + poolBonus
    RD.ExportPool[m.side] = math.min(poolCap, (RD.ExportPool[m.side] or 0) + reward)
  end

  if m.type == "RESUPPLY" and reward > 0 then
    local z = RD.Zones and RD.Zones[m.targetZone]
    if z and z.owner == m.side then
      local maxSup = (RD.CONFIG and RD.CONFIG.MAX_SUPPLY) or 200
      z.supply = math.min(maxSup, (z.supply or 0) + reward)
      if z.state == "RESUPPLY" then z.state = "IDLE" end
    end
  end

  local who = byPlayer or "AI Flight"
  logRD("COMPLETED", m, reason or (isPlayer and "player_completed" or "ai_completed"),
    string.format("by=%q reward=%d", tostring(who), reward))
  if reward > 0 then
    logInfo("Mission #%d (%s -> %s) COMPLETED by %s (+%d supply)", m.id, m.type, m.targetZone, who, reward)
    notifyCoalition(m.side, string.format("Mission #%d (%s at %s) COMPLETE by %s! (+%d supply)",
      m.id, m.type, m.targetZone, who, reward), 10)
  else
    logInfo("Mission #%d (%s -> %s) COMPLETED by %s (no supply payout)", m.id, m.type, m.targetZone, who)
    notifyCoalition(m.side, string.format("Mission #%d (%s at %s) COMPLETE by %s.",
      m.id, m.type, m.targetZone, who), 10)
  end
  return true
end

local function dispatchAIFallback(m)
  local chief = RD.Chiefs and RD.Chiefs[m.side]
  local z = RD.Zones and RD.Zones[m.targetZone]
  if not chief or not chief.commander or not z then return false end

  local curTick = RD.HeartbeatTicks or 0
  local rKey = targetKey(m)
  local retry = M.TargetRetryState[rKey]
  if retry and (retry.cooldownUntilTick or 0) > 0 then
    if curTick < retry.cooldownUntilTick then
      m.expiresAtTick = math.max(m.expiresAtTick or 0, retry.cooldownUntilTick)
      return false
    else
      M.TargetRetryState[rKey] = nil
    end
  end

  if not M.IsMissionStillValid(m) then return false end

  -- Navmesh Commander Gate: collect all SAFE friendly AIRBASEs (skipping bases under enemy SAM umbrellas)
  local launchAbZone = nil
  local safeAbLegions = {}
  local anyAbUnderSam, anyBlkZone = nil, nil
  if z.coord and RD.ZoneList then
    local safeList = {}
    for _, cand in ipairs(RD.ZoneList) do
      if cand.owner == m.side and cand.kind == "AIRBASE" and cand.coord and not cand.opsSuspended then
        local underSam, blkZone = false, nil
        if m.type ~= "SEAD" and m.type ~= "RESUPPLY" and RD.IsCoordUnderEnemySAM then
          underSam, blkZone = RD.IsCoordUnderEnemySAM(m.side, cand.coord)
        end
        if underSam then
          if not anyAbUnderSam then anyAbUnderSam, anyBlkZone = cand, blkZone end
        else
          table.insert(safeList, { zone = cand, dist = cand.coord:Get2DDistance(z.coord) })
        end
      end
    end
    table.sort(safeList, function(a, b) return a.dist < b.dist end)
    if safeList[1] then launchAbZone = safeList[1].zone end
    for _, item in ipairs(safeList) do
      if item.zone.legion then table.insert(safeAbLegions, item.zone.legion) end
    end
  end
  if not launchAbZone and anyAbUnderSam and m.type ~= "SEAD" and m.type ~= "RESUPPLY" then
    logRD("CANCELLED", m, "launch_base_under_enemy_sam", string.format("base=%s sam=%s", anyAbUnderSam.name, anyBlkZone and anyBlkZone.name or "?"))
    return false
  end

  local auftrag = nil
  local desiredWeaponType = nil
  local handledByHeloPad = false
  local alreadyPaid = false
  local paid, sortieCost, costSource = false, 0, nil
  if m.type == "SEAD" and z.samGroup and hasAliveSamEmitters(z.samGroup) then
    auftrag = AUFTRAG:NewSEAD(z.samGroup, 25000)
    if auftrag and auftrag.SetMissionSpeed then auftrag:SetMissionSpeed(450) end
    if auftrag and ENUMS and ENUMS.WeaponFlag then
      -- Defer WeaponFlag restriction until OnAfterStarted so LEGION._CohortCan (exact BitType match) passes
      desiredWeaponType = ENUMS.WeaponFlag.AntiRadarMissile + ENUMS.WeaponFlag.AntiRadarMissile2
    end
  elseif m.type == "STRIKE" then
    local st = getSpecificTargetStatic(z, m.targetRef)
    if st then
      auftrag = AUFTRAG:NewSTRIKE(st, 12000)
      if auftrag and auftrag.SetMissionSpeed then auftrag:SetMissionSpeed(450) end
      if auftrag and ENUMS and ENUMS.MissionTask then
        auftrag.missionTask = ENUMS.MissionTask.PINPOINTSTRIKE
        auftrag.DCStask = auftrag:GetDCSMissionTask()
      end
      if auftrag and ENUMS and ENUMS.WeaponFlag then
        desiredWeaponType = ENUMS.WeaponFlag.AnyBomb + ENUMS.WeaponFlag.AnyASM2
      end
      local stCoord = st.GetCoordinate and st:GetCoordinate()
      if auftrag and launchAbZone and stCoord and RD.FindSafePath and auftrag.SetMissionIngressCoord then
        local path = RD.FindSafePath(m.side, launchAbZone.coord, stCoord)
        if path and path.firstDetourCoord then
          auftrag:SetMissionIngressCoord(path.firstDetourCoord, 12000)
          if auftrag.SetMissionEgressCoord then
            auftrag:SetMissionEgressCoord(path.firstDetourCoord, 12000)
          end
        end
      end
    end
  elseif m.type == "CAS" then
    local casCoord = z.battleMidCoord or (m.coord and COORDINATE:New(m.coord.x, 0, m.coord.z)) or z.coord
    if not casCoord then return false end
    -- [RD] sortie cost is deducted below only AFTER auftrag/helo dispatch is secured;
    -- if supply is insufficient the dispatched helo CAS handle is cancelled there.
    if RD.DispatchHeloCAS then
      local okHelo, heloAuftrag, heloMode, launchBase = RD.DispatchHeloCAS(m.side, z, casCoord)
      if okHelo and heloAuftrag then
        auftrag = heloAuftrag
        handledByHeloPad = true
        m.heloInterdictionMode = heloMode
        m.launchBase = launchBase
      end
    end
    if not auftrag then
      local casZone = ZONE_RADIUS:New(string.format("CAS_Z_%d", m.id), casCoord:GetVec2(), 4500)
      auftrag = AUFTRAG:NewCASENHANCED(casZone, 8000, 260, 12)
      if auftrag then
        if auftrag.SetDuration then
          auftrag:SetDuration(M.CONFIG.CAS_DURATION_SEC or 1200)
        end
        local origStarted = auftrag.OnAfterStarted
        local function armCASFlight(missionObj)
          if not missionObj.GetOpsGroups then return end
          pcall(function()
            for _, og in ipairs(missionObj:GetOpsGroups() or {}) do
              if og.SetDetection then og:SetDetection(true) end
              if og.AddTaskEnrouteEngageTargetsInZone then
                og:AddTaskEnrouteEngageTargetsInZone(casZone, { "Ground Units", "Armor", "Infantry", "Artillery", "Air Defence", "Unarmed vehicles" }, 1)
              end
              local grp = og.GetGroup and og:GetGroup()
              if grp and grp:IsAlive() and RD.AttachCASSpotter then
                RD.AttachCASSpotter(grp)
              end
            end
          end)
        end
        function auftrag:OnAfterStarted(From, Event, To)
          if origStarted then pcall(origStarted, self, From, Event, To) end
          armCASFlight(self)
        end
        local origExec = auftrag.OnAfterExecuting
        function auftrag:OnAfterExecuting(From, Event, To)
          if origExec then pcall(origExec, self, From, Event, To) end
          armCASFlight(self)
        end
      end
    end
  elseif m.type == "BAI" then
    local convoyGrp, convoyAlive = findGroupAliveByName(m.targetRef)
    if not convoyGrp or not convoyAlive then
      return false
    end
    local targetCoord = (convoyGrp.GetCoordinate and convoyGrp:GetCoordinate())
      or (m.coord and COORDINATE:New(m.coord.x, 0, m.coord.z))
      or z.coord
    paid, sortieCost, costSource = deductAISortieCost(m.side, m.type, m.targetZone)
    if not paid then
      logRD("CANCELLED", m, "insufficient_supply_for_ai_sortie", string.format("cost=%d", sortieCost or 0))
      return false
    end
    alreadyPaid = true
    if RD.DispatchHeloInterdiction then
      local okHelo, heloAuftrag, heloMode, launchBase = RD.DispatchHeloInterdiction(m.side, z, convoyGrp, targetCoord)
      if okHelo and heloAuftrag then
        auftrag = heloAuftrag
        handledByHeloPad = true
        m.heloInterdictionMode = heloMode
        m.launchBase = launchBase
      end
    end
    if not auftrag then
      auftrag = AUFTRAG:NewBAI(convoyGrp, 10000)
    end
  elseif m.type == "CAP" then
    local capDur = M.CONFIG.CAP_DURATION_SEC or 1500
    m.plannedDuration = capDur
    auftrag = AUFTRAG:NewCAP(z.zone, 20000, 400, z.coord, nil, nil, {"Air"})
    if auftrag then
      if auftrag.SetEngageDetected then
        auftrag:SetEngageDetected(M.CONFIG.CAP_ENGAGE_RANGE_NM or 45, {"Air"})
      end
      if auftrag.SetDuration then
        auftrag:SetDuration(capDur)
      end
    end
  elseif m.type == "RESUPPLY" then
    -- Virtual pool transfer fallback if no player flew it within TTL (v2 economy scale)
    local xferAmt = resupplyVirtualAmount()
    if RD.ExportPool and (RD.ExportPool[m.side] or 0) >= xferAmt then
      RD.ExportPool[m.side] = RD.ExportPool[m.side] - xferAmt
      local maxSup = (RD.CONFIG and RD.CONFIG.MAX_SUPPLY) or 20000
      z.supply = math.min(maxSup, (z.supply or 0) + xferAmt)
      if z.state == "RESUPPLY" then z.state = "IDLE" end
      m.state = "DONE"
      logRD("COMPLETED", m, "ai_logistics_pool_transfer", string.format("amount=%d", xferAmt))
      logInfo("AI Logistics fallback resupplied %s (+%d from Export Pool)", z.name, xferAmt)
      return true
    end
    return false
  end

  if not auftrag then return false end

  if anyAbUnderSam and #safeAbLegions > 0 then
    auftrag.specialLegions = safeAbLegions
  end
  if desiredWeaponType then
    local origStarted = auftrag.OnAfterStarted
    function auftrag:OnAfterStarted(From, Event, To)
      self.engageWeaponType = desiredWeaponType
      self.DCStask = self:GetDCSMissionTask()
      if origStarted then
        pcall(origStarted, self, From, Event, To)
      end
    end
  end

  -- Explicit ROE/ROT per AFDP 3-0 / 1-1 so flights engage reliably
  if ENUMS and ENUMS.ROE and auftrag.SetROE then
    auftrag:SetROE(ENUMS.ROE.OpenFire)
  end
  if ENUMS and ENUMS.ROT and auftrag.SetROT then
    auftrag:SetROT(ENUMS.ROT.EvadeFire)
  end

  if not alreadyPaid then
    paid, sortieCost, costSource = deductAISortieCost(m.side, m.type, m.targetZone)
    if not paid then
      -- [RD] release any helo already spawned for this mission if the sortie cannot be paid
      if handledByHeloPad and auftrag and auftrag.Cancel then
        pcall(function() auftrag:Cancel() end)
      end
      logRD("CANCELLED", m, "insufficient_supply_for_ai_sortie", string.format("cost=%d", sortieCost or 0))
      return false
    end
  end
  if handledByHeloPad and m.launchBase then
    costSource = string.format("%s(%s)", tostring(costSource or "supply"), tostring(m.launchBase))
  end

  m.state = "AI_ACTIVE"
  m.auftrag = auftrag
  m.dispatchedTick = curTick
  m.queuedSinceTick = curTick

  local origOnAfterExecuting = auftrag.OnAfterExecuting
  function auftrag:OnAfterExecuting(From, Event, To)
    m.executingStartedAt = self.Texecuting or (timer and timer.getAbsTime and timer.getAbsTime()) or 0
    if origOnAfterExecuting then
      pcall(origOnAfterExecuting, self, From, Event, To)
    end
  end

  local origOnAfterSuccess = auftrag.OnAfterSuccess

  -- Verified in Moose.lua: AUFTRAG FSM transitions Success (L177391/L182014),
  -- Failed (L177392/L182056), Cancel (L177389/L181881). Do NOT use OnAfterDone.
  -- Note: AUFTRAG:onafterDone clears self.Texecuting = nil before OnAfterSuccess runs,
  -- so CAP checks m.executingStartedAt captured in OnAfterExecuting.
  function auftrag:OnAfterSuccess(From, Event, To)
    if origOnAfterSuccess then
      pcall(origOnAfterSuccess, self, From, Event, To)
    end
    if m.state ~= "AI_ACTIVE" then return end
    m.auftrag = nil
    if m.heloInterdictionMode == "AMBUSH" then
      -- Ambush squad is now deployed; keep mission AI_ACTIVE until the convoy dies or escapes
      m.ambushDeployed = true
      m.ambushIftName = self._rdAmbushIftAlias
      if M.IsTargetDead(m) then
        M.CompleteMission(m, "AI Helo Ambush", "ambush_convoy_destroyed")
      end
    elseif m.type == "CAP" then
      local dur = m.plannedDuration or self.durationExe
      local tExe = m.executingStartedAt or self.Texecuting
      if dur and tExe and timer and timer.getAbsTime and (timer.getAbsTime() - tExe) >= (dur - 15) then
        M.CompleteMission(m, "AI Squadron", "cap_duration_complete")
      else
        failMission(m, "cap_ended_early", false)
      end
    elseif M.IsTargetDead(m) then
      M.CompleteMission(m, "AI Squadron", "auftrag_success_verified")
    else
      failMission(m, "auftrag_success_but_target_alive", true)
    end
  end

  function auftrag:OnAfterFailed(From, Event, To)
    if m.state ~= "AI_ACTIVE" then return end
    m.auftrag = nil
    failMission(m, "auftrag_failed", true)
    logInfo("AI Fallback Mission #%d (%s -> %s) FAILED.", m.id, m.type, m.targetZone)
  end

  function auftrag:OnAfterCancel(From, Event, To)
    if m.state ~= "AI_ACTIVE" then return end
    m.auftrag = nil
    if m.type == "CAP" then
      local dur = m.plannedDuration or self.durationExe
      local tExe = m.executingStartedAt or self.Texecuting
      if dur and tExe and timer and timer.getAbsTime and (timer.getAbsTime() - tExe) >= (dur - 15) then
        M.CompleteMission(m, "AI Squadron", "cap_duration_complete")
      else
        failMission(m, "cap_cancelled_early", true)
      end
    elseif M.IsTargetDead(m) then
      M.CompleteMission(m, "AI Squadron", "auftrag_cancelled_target_dead")
    else
      failMission(m, "auftrag_cancelled_target_alive", true)
    end
  end

  if not handledByHeloPad then
    chief.commander:AddMission(auftrag)
  end
  logRD("DISPATCH", m, handledByHeloPad and ("helo_" .. tostring(m.heloInterdictionMode)) or "ai_fallback",
    string.format("sortieCost=%d costSource=%s", sortieCost or 0, tostring(costSource)))
  logInfo("AI Fallback DISPATCHED: #%d [%s] %s -> %s via %s (cost=%d from %s)",
    m.id, sideName(m.side), m.type, m.targetZone,
    handledByHeloPad and ("HELO_" .. tostring(m.heloInterdictionMode)) or "CHIEF",
    sortieCost or 0, tostring(costSource))
  return true
end

function M.ProcessBoardTick()
  local curTick = RD.HeartbeatTicks or 0

  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    local board = M.Board[sideId]
    local kept = {}
    local pendingDefensive = {}
    local pendingOffensive = {}
    local activeCap = 0
    local aiDispatched = 0

    for _, m in ipairs(board) do
      local mZone = RD.Zones and RD.Zones[m.targetZone]
      if m.state == "DONE" or m.state == "FAILED" then
        if m.auftrag then
          cancelAuftrag(m, "prune_finished")
        end
      elseif m.type == "BAI" and (m.state == "AI_ACTIVE" or m.state == "PLAYER_ASSIGNED") and M.IsTargetDead(m) then
        if m.state == "PLAYER_ASSIGNED" and isPlayerVerifiedParticipant(m, mZone) then
          M.CompleteMission(m, m.assignedTo, "convoy_destroyed_player")
        else
          M.CompleteMission(m, m.ambushDeployed and "AI Helo Ambush" or "AI Squadron", "convoy_destroyed")
        end
      elseif m.type == "SEAD" and m.state == "AI_ACTIVE" and mZone and mZone.owner == enemyOf(m.side) and M.IsTargetDead(m) then
        -- AFDP 3-0/2-0: SEAD emitters dead -> immediate RTB instead of loitering into SHORAD
        M.CompleteMission(m, "AI Squadron", "sam_emitters_destroyed_rtb")
      elseif not M.IsMissionStillValid(m) then
        -- Never grant reward-on-invalid; cancel any bound auftrag and release slot immediately
        failMission(m, "invalidated", false)
      elseif m.state == "AI_ACTIVE" then
        local auf = m.auftrag
        if not auf then
          if m.ambushDeployed then
            if M.IsTargetDead(m) then
              M.CompleteMission(m, "AI Helo Ambush", "ambush_convoy_destroyed")
            elseif (m.targetRef and RD._DeliveredConvoyGroups and RD._DeliveredConvoyGroups[m.targetRef])
              or (curTick - (m.dispatchedTick or curTick)) >= 4 then
              failMission(m, "ambush_convoy_escaped", false)
            else
              env.info(string.format("[RD] AI_ACTIVE missionId=%s type=%s side=%s zone=%s state=%s auftragStatus=ambush_deployed",
                tostring(m.id), tostring(m.type), sideName(m.side), tostring(m.targetZone), tostring(m.state)))
              table.insert(kept, m)
            end
          else
            failMission(m, "orphan_ai_active_no_auftrag", false)
          end
        else
          local isWaitingAssets = (auf.IsPlanned and auf:IsPlanned())
            or (auf.IsQueued and auf:IsQueued())
            or (auf.IsRequested and auf:IsRequested())
          if isWaitingAssets and (curTick - (m.queuedSinceTick or m.dispatchedTick or curTick)) >= (M.CONFIG.QUEUED_TIMEOUT_TICKS or 2) then
            failMission(m, "queued_timeout_no_assets", true)
          elseif auf.IsOver and auf:IsOver() then
            m.auftrag = nil
            if m.type ~= "CAP" and M.IsTargetDead(m) then
              M.CompleteMission(m, "AI Squadron", "auftrag_over_target_dead")
            else
              failMission(m, "auftrag_over_target_alive", true)
            end
          else
            if not isWaitingAssets then
              m.queuedSinceTick = nil
            end
            if m.type == "CAP" then
              activeCap = activeCap + 1
            end
            env.info(string.format("[RD] AI_ACTIVE missionId=%s type=%s side=%s zone=%s state=%s auftragStatus=%s",
              tostring(m.id), tostring(m.type), sideName(m.side), tostring(m.targetZone),
              tostring(m.state), tostring(auf.status or "UNKNOWN")))
            table.insert(kept, m)
          end
        end
      elseif m.state == "PLAYER_ASSIGNED" then
        if m.type == "CAP" then activeCap = activeCap + 1 end
        table.insert(kept, m)
      elseif m.state == "OPEN" and M.CONFIG.AI_FALLBACK_ENABLED and curTick >= (m.expiresAtTick or 0) then
        if m.type == "CAP" or m.type == "RESUPPLY" then
          table.insert(pendingDefensive, m)
        else
          table.insert(pendingOffensive, m)
        end
        table.insert(kept, m)
      else
        table.insert(kept, m)
      end
    end

    -- Pass 1 (AFDP 3-0 / 1-1): Dispatch defensive CAP & RESUPPLY first
    local maxFallbacks = M.CONFIG.MAX_AI_FALLBACKS_PER_TICK or 2
    local openCapPending = 0
    for _, m in ipairs(pendingDefensive) do
      if m.type == "CAP" then openCapPending = openCapPending + 1 end
    end

    for _, m in ipairs(pendingDefensive) do
      if aiDispatched >= maxFallbacks then break end
      if dispatchAIFallback(m) then
        aiDispatched = aiDispatched + 1
        if m.type == "CAP" then
          activeCap = activeCap + 1
          openCapPending = math.max(0, openCapPending - 1)
        end
      end
    end

    -- Pass 2 (AFDP 5-0): Gate offensive sorties until CAP posture is secured (or no CAPs are pending)
    local minCap = M.CONFIG.MIN_CAP_BEFORE_OFFENSE or 1
    if activeCap >= minCap or openCapPending == 0 then
      for _, m in ipairs(pendingOffensive) do
        if aiDispatched >= maxFallbacks then break end
        if dispatchAIFallback(m) then
          aiDispatched = aiDispatched + 1
        end
      end
    end

    local finalKept = {}
    for _, m in ipairs(kept) do
      if m.state ~= "DONE" and m.state ~= "FAILED" then
        table.insert(finalKept, m)
      end
    end
    M.Board[sideId] = finalKept
  end

  M.GenerateFromCampaignState()
end

-- ============================================================================
-- 3. PLAYER ASSIGNMENT, SABOTAGE & F10 INTERACTION
-- ============================================================================
function M.AcceptMission(playerName, sideId, missionId, groupObj)
  if not playerName then return false end
  if M.PlayerMission[playerName] then
    notifyGroup(groupObj, string.format("You already have active mission #%d. Abort it first.", M.PlayerMission[playerName].id), 8)
    return false
  end

  local m, mSide = findMissionById(missionId)
  if not m and missionId ~= nil then
    local byCode, cSide = findMissionByCode(sideId, tostring(missionId))
    if byCode then
      m, mSide = byCode, cSide
    end
  end
  if not m or mSide ~= sideId or m.state ~= "OPEN" then
    notifyGroup(groupObj, string.format("Mission #%s is not available.", tostring(missionId)), 8)
    return false
  end

  m.state = "PLAYER_ASSIGNED"
  m.assignedTo = playerName
  M.PlayerMission[playerName] = { side = sideId, id = m.id }
  if m.type == "CAS" and groupObj and RD.AttachCASSpotter then
    RD.AttachCASSpotter(groupObj)
  end

  local c = m.coord and COORDINATE:New(m.coord.x, 0, m.coord.z) or (RD.Zones[m.targetZone] and RD.Zones[m.targetZone].coord)
  notifyGroup(groupObj, string.format(
    "ACCEPTED #%d: %s\nTarget: %s (%s)\nReward: +%d Supply",
    m.id, m.description, m.targetZone, formatCoordBrief(c), m.rewardSupply or 30
  ), 15)
  logInfo("Player %s accepted mission #%d (%s -> %s)", playerName, m.id, m.type, m.targetZone)
  return true
end

function M.AcceptFirstOpen(playerName, sideId, groupObj)
  for _, m in ipairs(M.Board[sideId] or {}) do
    if m.state == "OPEN" then
      return M.AcceptMission(playerName, sideId, m.id, groupObj)
    end
  end
  notifyGroup(groupObj, "No open missions available right now.", 8)
  return false
end

function M.AbortMission(playerName, groupObj)
  local ref = playerName and M.PlayerMission[playerName]
  if not ref then
    notifyGroup(groupObj, "You have no active mission.", 8)
    return false
  end
  local m = findMissionById(ref.id)
  M.PlayerMission[playerName] = nil
  if m and m.state == "PLAYER_ASSIGNED" then
    m.state = "OPEN"
    m.assignedTo = nil
    m.expiresAtTick = (RD.HeartbeatTicks or 0) + 1
    notifyGroup(groupObj, string.format("Aborted mission #%d (returned to board).", m.id), 8)
    logInfo("Player %s aborted mission #%d", playerName, m.id)
  end
  return true
end

function M.PrintBoard(sideId, groupObj)
  local lines = { string.format("=== MISSION BOARD (%s) ===", sideName(sideId)) }
  local curTick = RD.HeartbeatTicks or 0
  local count = 0
  for _, m in ipairs(M.Board[sideId] or {}) do
    if m.state == "OPEN" or m.state == "PLAYER_ASSIGNED" or m.state == "AI_ACTIVE" then
      count = count + 1
      local statusStr = m.state
      if m.state == "OPEN" then
        local ticksLeft = math.max(0, (m.expiresAtTick or 0) - curTick)
        statusStr = string.format("OPEN (AI in %d min)", ticksLeft * math.floor((RD.CONFIG.HEARTBEAT_SEC or 300) / 60))
      elseif m.state == "PLAYER_ASSIGNED" then
        statusStr = "PLAYER: " .. tostring(m.assignedTo)
      end
      if not m.code then m.code = assignMissionCode(sideId) end
      table.insert(lines, string.format("[%s | #%d] [%s] %s — %s | %s",
        tostring(m.code or "---"), m.id, m.type, m.targetZone, statusStr, m.description))
    end
  end
  if count == 0 then
    table.insert(lines, "No active missions. New tasks generate on campaign events / 5-min ticks.")
  else
    table.insert(lines, "Tip: Use F10 Radio -> Missions -> Select Mission (Code F1-F4) or F10 mark 'accept:<id>'.")
  end
  notifyGroup(groupObj, table.concat(lines, "\n"), 18)
end

function M.PrintActive(playerName, groupObj)
  local ref = playerName and M.PlayerMission[playerName]
  local m = ref and findMissionById(ref.id) or nil
  if not m then
    notifyGroup(groupObj, "You have no active mission. Use 'List Board' or F10 mark 'list'.", 10)
    return
  end
  local c = m.coord and COORDINATE:New(m.coord.x, 0, m.coord.z) or (RD.Zones[m.targetZone] and RD.Zones[m.targetZone].coord)
  notifyGroup(groupObj, string.format(
    "Active #%d [%s] %s\nTarget: %s (%s)\nState: %s | Reward: +%d",
    m.id, m.type, m.description, m.targetZone, formatCoordBrief(c), m.state, m.rewardSupply or 30
  ), 15)
end

function M.TryHeloSabotage(unitObj, groupObj)
  if not unitObj or not unitObj:IsAlive() then return end
  local uName = unitObj:GetName()
  local curTick = RD.HeartbeatTicks or 0
  if (M.SabotageCooldown[uName] or -1) == curTick then
    notifyGroup(groupObj, "Sabotage team already deployed this tick.", 8)
    return
  end
  if unitObj:InAir() then
    notifyGroup(groupObj, "You must be landed inside an enemy zone to deploy a sabotage team.", 8)
    return
  end

  local uSide = unitObj:GetCoalition()
  local enemy = enemyOf(uSide)
  local uc = unitObj:GetCoordinate()
  for _, z in ipairs(RD.ZoneList) do
    if z.owner == enemy and z.zone:IsCoordinateInZone(uc) then
      M.SabotageCooldown[uName] = curTick
      local pen = M.CONFIG.SABOTAGE_HELO_PENALTY or 30
      z.supply = math.max(0, z.supply - pen)

      local st, label = getZoneTargetStatic(z)
      if st then
        local sc = st:GetCoordinate()
        trigger.action.explosion(sc:GetVec3(), 500)
        notifyGroup(groupObj, string.format("Sabotage team detonated %s at %s! (-%d supply)", label, z.name, pen), 12)
      else
        notifyGroup(groupObj, string.format("Sabotage team raided %s! (-%d supply)", z.name, pen), 12)
      end
      logInfo("Player helo sabotage at %s by %s (-%d supply)", z.name, uName, pen)
      RD.RecomputeSideBonuses()
      return
    end
  end

  notifyGroup(groupObj, "Not inside an enemy zone.", 8)
end

local function buildPlayerMenu(unitObj)
  if not unitObj or not unitObj.GetGroup then return end
  local grp = unitObj:GetGroup()
  if not grp then return end
  local gid = grp:GetID()
  local sideId = grp:GetCoalition()
  local playerName = unitObj:GetPlayerName()
  if not playerName then return end

  if M.GroupMenus[gid] then
    M.GroupMenus[gid]:Remove()
    M.GroupMenus[gid] = nil
  end

  local root = MENU_GROUP:New(grp, "Missions")
  MENU_GROUP_COMMAND:New(grp, "List Mission Board", root, function()
    M.PrintBoard(sideId, grp)
  end)
  MENU_GROUP_COMMAND:New(grp, "Accept Next Open Mission", root, function()
    M.AcceptFirstOpen(playerName, sideId, grp)
  end)
  local codeMenu = MENU_GROUP:New(grp, "Select Mission (Code F1-F4)", root)
  local digits = { "1", "2", "3", "4" }
  for _, d1 in ipairs(digits) do
    local sub1 = MENU_GROUP:New(grp, d1, codeMenu)
    for _, d2 in ipairs(digits) do
      local sub2 = MENU_GROUP:New(grp, d2, sub1)
      for _, d3 in ipairs(digits) do
        local code = d1 .. d2 .. d3
        MENU_GROUP_COMMAND:New(grp, d3, sub2, function()
          local m = findMissionByCode(sideId, code)
          if not m then
            notifyGroup(grp, string.format("No mission found for code %s.", code), 6)
            return
          end
          M.AcceptMission(playerName, sideId, m.id, grp)
        end)
      end
    end
  end
  MENU_GROUP_COMMAND:New(grp, "My Active Mission", root, function()
    M.PrintActive(playerName, grp)
  end)
  MENU_GROUP_COMMAND:New(grp, "Abort Mission", root, function()
    M.AbortMission(playerName, grp)
  end)
  MENU_GROUP_COMMAND:New(grp, "Deploy Sabotage Team (Landed Helo)", root, function()
    M.TryHeloSabotage(unitObj, grp)
  end)

  M.GroupMenus[gid] = root
end

-- ============================================================================
-- 4. CAMPAIGN & DCS EVENT HOOKS
-- ============================================================================
local function tryImmediateAIDispatch(m)
  if not m or m.state ~= "OPEN" or not M.CONFIG.AI_FALLBACK_ENABLED then return false end
  return dispatchAIFallback(m)
end

function M.OnCampaignEvent(evName, zone, extra)
  if evName == "CAMPAIGN_STARTED" then
    M.GenerateFromCampaignState()
    M.StartEvents()
  elseif evName == "ECONOMY_TICK" then
    M.ProcessBoardTick()
  elseif evName == "ATTACK_LOCKED" and zone and extra and extra.attacker then
    local atk = extra.attacker
    local capRec = M.AddMission(atk.owner, "CAP", zone, zone.name, zone.coord,
      string.format("CAP: Cover assault on %s", zone.name), 0)
    tryImmediateAIDispatch(capRec)
  elseif evName == "STAGING_CONVOY_ACTIVE" and zone and extra and extra.groupName then
    if M.CONFIG.BAI_ENABLED and (zone.owner == coalition.side.BLUE or zone.owner == coalition.side.RED) then
      local atkName = (extra.attacker and extra.attacker.name) or "enemy"
      local rec = M.AddMission(zone.owner, "BAI", zone, extra.groupName, extra.coord or zone.coord,
        string.format("BAI: Interdict %s assault convoy heading to %s", atkName, zone.name), 0)
      if rec then
        rec.isGroupTarget = true
        rec.sawLiveGroup = true
        tryImmediateAIDispatch(rec)
      end
    end
  elseif evName == "SUPPLY_CONVOY_ACTIVE" and zone and extra and extra.groupName and extra.side then
    local interdictSide = enemyOf(extra.side)
    local srcZ = extra.from and RD.Zones and RD.Zones[extra.from] or nil
    local nearFront = ((zone.hop or 99) <= 1) or (srcZ and (srcZ.hop or 99) <= 1)
    if M.CONFIG.BAI_ENABLED and nearFront and (interdictSide == coalition.side.BLUE or interdictSide == coalition.side.RED) then
      local c = extra.coord or zone.coord
      local maxDist = (RD.CONFIG and RD.CONFIG.HELO_BAI_MAX_DIST_M) or 60000
      local inRange = false
      if c then
        for _, fz in ipairs(RD.ZoneList or {}) do
          if fz.owner == interdictSide and (fz.hop or 99) <= 1 and fz.coord then
            if c:Get2DDistance(fz.coord) <= maxDist then
              inRange = true
              break
            end
          end
        end
      end
      if inRange then
        local rec = M.AddMission(interdictSide, "BAI", zone, extra.groupName, c,
          string.format("BAI: Destroy enemy supply convoy (%s -> %s)", tostring(extra.from or "?"), tostring(extra.to or zone.name)), 0)
        if rec then
          rec.isGroupTarget = true
          rec.sawLiveGroup = true
          tryImmediateAIDispatch(rec)
        end
      end
    end
  elseif evName == "CONVOY_DELIVERED" and extra and extra.groupName then
    for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
      for _, m in ipairs(M.Board[sideId] or {}) do
        if m.type == "BAI" and m.targetRef == extra.groupName and (m.state == "OPEN" or m.state == "PLAYER_ASSIGNED" or m.state == "AI_ACTIVE") then
          failMission(m, "convoy_delivered_escaped", false)
        end
      end
    end
  elseif evName == "CONVOY_DESTROYED" and extra and extra.groupName then
    for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
      for _, m in ipairs(M.Board[sideId] or {}) do
        if m.type == "BAI" and m.targetRef == extra.groupName then
          if m.state == "PLAYER_ASSIGNED" and isPlayerVerifiedParticipant(m, zone or (RD.Zones and RD.Zones[m.targetZone])) then
            M.CompleteMission(m, m.assignedTo, "convoy_destroyed_player")
          elseif m.state == "AI_ACTIVE" or m.state == "PLAYER_ASSIGNED" then
            M.CompleteMission(m, m.ambushDeployed and "AI Helo Ambush" or "AI Squadron", "convoy_destroyed")
          elseif m.state == "OPEN" then
            failMission(m, "convoy_destroyed_unclaimed", false)
          end
        end
      end
    end
  elseif evName == "TIC_STARTED" and zone and extra and extra.attacker then
    if M.CONFIG.CAS_ENABLED then
      local atk = extra.attacker
      local casCoord = zone.battleMidCoord or zone.coord
      local atkCas = M.AddMission(atk.owner, "CAS", zone, zone.name, casCoord,
        string.format("CAS: Support %s assault on %s", atk.name, zone.name), 0)
      local defCas = M.AddMission(zone.owner, "CAS", zone, zone.name, casCoord,
        string.format("CAS: Repel %s assault at %s", atk.name, zone.name), 0)
      tryImmediateAIDispatch(atkCas)
      tryImmediateAIDispatch(defCas)
    end
  elseif evName == "SAM_DESTROYED" and zone then
    for _, m in ipairs(M.Board[enemyOf(zone.owner)] or {}) do
      if m.type == "SEAD" and m.targetZone == zone.name then
        if m.state == "PLAYER_ASSIGNED" then
          M.CompleteMission(m, m.assignedTo, "sam_destroyed")
        elseif m.state == "AI_ACTIVE" then
          M.CompleteMission(m, "AI Squadron", "sam_destroyed")
        elseif m.state == "OPEN" then
          m.state = "FAILED"
          logRD("CANCELLED", m, "sam_destroyed_unclaimed")
        end
      end
    end
  elseif evName == "UPGRADE_DESTROYED" and zone and extra then
    for _, m in ipairs(M.Board[enemyOf(zone.owner)] or {}) do
      if m.type == "STRIKE" and m.targetZone == zone.name then
        if m.targetRef == extra.deadName or M.IsTargetDead(m) then
          if m.state == "PLAYER_ASSIGNED" then
            M.CompleteMission(m, m.assignedTo, "upgrade_destroyed")
          elseif m.state == "AI_ACTIVE" then
            M.CompleteMission(m, "AI Squadron", "upgrade_destroyed")
          elseif m.state == "OPEN" then
            m.state = "FAILED"
            logRD("CANCELLED", m, "upgrade_destroyed_unclaimed")
          end
        end
      end
    end
  elseif evName == "TIC_RESOLVED" and zone and extra and extra.winnerSide then
    for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
      for _, m in ipairs(M.Board[sideId] or {}) do
        if (m.type == "CAS" or m.type == "BAI" or m.type == "CAP") and m.targetZone == zone.name then
          if m.state == "PLAYER_ASSIGNED" and sideId == extra.winnerSide and isPlayerVerifiedParticipant(m, zone) then
            M.CompleteMission(m, m.assignedTo, "tic_resolved_player_verified")
          elseif m.state == "OPEN" or m.state == "PLAYER_ASSIGNED" or m.state == "AI_ACTIVE" then
            failMission(m, "tic_resolved_no_reward", false)
          end
        end
      end
    end
  end
end

function M.StartEvents()
  if M._eventsStarted then return end
  M._eventsStarted = true

  M.EventHandler = EVENTHANDLER:New()
  M.EventHandler:HandleEvent(EVENTS.PlayerEnterAircraft)
  M.EventHandler:HandleEvent(EVENTS.Land)
  M.EventHandler:HandleEvent(EVENTS.MarkChange)
  M.EventHandler:HandleEvent(EVENTS.PlayerLeaveUnit)
  M.EventHandler:HandleEvent(EVENTS.Crash)
  M.EventHandler:HandleEvent(EVENTS.Dead)
  M.EventHandler:HandleEvent(EVENTS.Ejection)
  M.EventHandler:HandleEvent(EVENTS.PilotDead)
  M.EventHandler:HandleEvent(EVENTS.Kill)

  function M.EventHandler:OnEventPlayerEnterAircraft(EventData)
    local u = EventData and EventData.IniUnit
    if u then
      local pName = extractPlayerName(EventData)
      local uName = u.GetName and u:GetName() or nil
      if pName and uName then
        -- [RD] player switched airframes: drop the stale unit -> player mapping (and
        -- stale group menu/cooldown keys) so Dead/Leave events from the old unit don't
        -- resolve to this player. Previously UnitPlayerName[oldUnit] was never cleared.
        local oldUnitName = M.PlayerUnitName[pName]
        if oldUnitName and oldUnitName ~= uName then
          if M.UnitPlayerName[oldUnitName] == pName then
            M.UnitPlayerName[oldUnitName] = nil
          end
          M.SabotageCooldown[oldUnitName] = nil
          pcall(function()
            local oldUnit = UNIT and UNIT.FindByName and UNIT:FindByName(oldUnitName)
            if oldUnit and oldUnit.GetGroup then
              local og = oldUnit:GetGroup()
              local ogid = og and og.GetID and og:GetID()
              if ogid and M.GroupMenus[ogid] then
                pcall(function() M.GroupMenus[ogid]:Remove() end)
                M.GroupMenus[ogid] = nil
              end
            end
          end)
        end
        M.UnitPlayerName[uName] = pName
        M.PlayerUnitName[pName] = uName
      end
      buildPlayerMenu(u)
    end
  end

  function M.EventHandler:OnEventLand(EventData)
    local u = EventData and EventData.IniUnit
    if not u or not u.GetPlayerName then return end
    local pName = u:GetPlayerName()
    local ref = pName and M.PlayerMission[pName]
    if not ref then return end
    local m = findMissionById(ref.id)
    if m and m.type == "RESUPPLY" and m.state == "PLAYER_ASSIGNED" then
      local z = RD.Zones and RD.Zones[m.targetZone]
      if z and z.zone:IsCoordinateInZone(u:GetCoordinate()) then
        M.CompleteMission(m, pName, "resupply_landed_in_zone")
      end
    end
  end

  local function handlePlayerLossEvent(EventData, reason)
    local pName = extractPlayerName(EventData)
    local uName = EventData and (EventData.IniDCSUnitName or EventData.IniUnitName) or nil
    if not uName and EventData and EventData.IniUnit and EventData.IniUnit.GetName then
      local ok, n = pcall(function() return EventData.IniUnit:GetName() end)
      if ok then uName = n end
    end
    if pName and M.PlayerMission[pName] then
      reopenPlayerMission(pName, reason)
    end
    -- [RD] release per-unit tracking keyed by the lost unit (GroupMenus + SabotageCooldown)
    -- so Dynamic Spawn unit/group IDs do not accumulate forever.
    if uName then
      M.SabotageCooldown[uName] = nil
      pcall(function()
        local unitObj = EventData and EventData.IniUnit
        if unitObj and unitObj.GetGroup then
          local grp = unitObj:GetGroup()
          local gid = grp and ((grp.GetID and grp:GetID()) or (grp.getID and grp:getID()))
          if gid and M.GroupMenus[gid] then
            pcall(function() M.GroupMenus[gid]:Remove() end)
            M.GroupMenus[gid] = nil
          end
        end
      end)
    end
    if uName and M.UnitPlayerName[uName] then
      local mapped = M.UnitPlayerName[uName]
      M.UnitPlayerName[uName] = nil
      if M.PlayerUnitName[mapped] == uName then
        M.PlayerUnitName[mapped] = nil
      end
    end
  end

  function M.EventHandler:OnEventPlayerLeaveUnit(EventData)
    handlePlayerLossEvent(EventData, "player_leave_unit")
  end

  function M.EventHandler:OnEventCrash(EventData)
    handlePlayerLossEvent(EventData, "player_crash")
  end

  function M.EventHandler:OnEventDead(EventData)
    handlePlayerLossEvent(EventData, "player_dead")
  end

  function M.EventHandler:OnEventEjection(EventData)
    handlePlayerLossEvent(EventData, "player_ejection")
  end

  function M.EventHandler:OnEventPilotDead(EventData)
    handlePlayerLossEvent(EventData, "player_pilot_dead")
  end

  function M.EventHandler:OnEventKill(EventData)
    local pName = extractPlayerName(EventData)
    local ref = pName and M.PlayerMission[pName]
    if not ref then return end
    local m = findMissionById(ref.id)
    if m and m.state == "PLAYER_ASSIGNED" then
      m.playerParticipated = true
    end
  end

  function M.EventHandler:OnEventMarkChange(EventData)
    if not EventData or not EventData.text then return end
    local sideId = EventData.coalition
    if sideId ~= coalition.side.BLUE and sideId ~= coalition.side.RED then return end

    local raw = tostring(EventData.text):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd = string.lower(raw)
    local iniUnit = EventData.IniUnit
    local grp = iniUnit and iniUnit.GetGroup and iniUnit:GetGroup() or nil
    local pName = iniUnit and iniUnit.GetPlayerName and iniUnit:GetPlayerName() or nil

    local handled = false
    if cmd == "list" then
      if grp then M.PrintBoard(sideId, grp) else notifyCoalition(sideId, "Open board printed in F10 menu.", 6) end
      handled = true
    elseif cmd == "status" then
      if pName and grp then M.PrintActive(pName, grp) end
      handled = true
    elseif cmd == "abort" then
      if pName and grp then M.AbortMission(pName, grp) end
      handled = true
    else
      local idStr = cmd:match("^accept[:%s]+(%d+)$") or cmd:match("^join[:%s]+(%d+)$")
      if idStr and pName then
        handled = M.AcceptMission(pName, sideId, tonumber(idStr), grp)
      end
    end

    if handled and EventData.idx then
      pcall(function() trigger.action.removeMark(EventData.idx) end)
    end
  end

  logInfo("RD_Missions event handlers started.")
end

-- ============================================================================
-- 5. PERSISTENCE SERIALIZATION
-- ============================================================================
function M.Serialize()
  local curTick = RD.HeartbeatTicks or 0
  local retryCopy = {}
  for k, v in pairs(M.TargetRetryState or {}) do
    if type(v) == "table" and ((v.cooldownUntilTick or 0) > curTick or (v.failures or 0) > 0) then
      retryCopy[k] = {
        failures = v.failures or 0,
        cooldownUntilTick = v.cooldownUntilTick or 0,
        remainingCooldown = math.max(0, (v.cooldownUntilTick or 0) - curTick),
      }
    end
  end

  local out = {
    nextId = M.NextId,
    heartbeatTicks = curTick,
    targetRetryState = retryCopy,
    blue = {},
    red = {},
  }
  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    local key = (sideId == coalition.side.BLUE) and "blue" or "red"
    for _, m in ipairs(M.Board[sideId] or {}) do
      if m.state == "OPEN" or m.state == "PLAYER_ASSIGNED" or m.state == "AI_ACTIVE" then
        table.insert(out[key], {
          id             = m.id,
          side           = m.side,
          type           = m.type,
          state          = (m.state == "AI_ACTIVE") and "OPEN" or m.state,
          targetZone     = m.targetZone,
          targetRef      = m.targetRef,
          coord          = m.coord,
          description    = m.description,
          createdTick    = m.createdTick,
          expiresAtTick  = m.expiresAtTick,
          remainingTicks = math.max(0, (m.expiresAtTick or curTick) - curTick),
          assignedTo     = m.assignedTo,
          rewardSupply   = m.rewardSupply,
        })
      end
    end
  end
  return out
end

function M.Restore(saved)
  if type(saved) ~= "table" then return end
  M.NextId = saved.nextId or M.NextId
  M.Board[coalition.side.BLUE] = {}
  M.Board[coalition.side.RED]  = {}
  M.PlayerMission = {}
  M.TargetRetryState = {}

  -- Restore HeartbeatTicks if saved (backward-compatible with older saves lacking heartbeatTicks)
  local hadHeartbeatTicks = (type(saved.heartbeatTicks) == "number")
  if hadHeartbeatTicks and saved.heartbeatTicks > (RD.HeartbeatTicks or 0) then
    RD.HeartbeatTicks = saved.heartbeatTicks
  end
  local curTick = RD.HeartbeatTicks or 0
  local defaultTtl = M.CONFIG.DEFAULT_TTL_TICKS or 2

  if type(saved.targetRetryState) == "table" then
    for k, v in pairs(saved.targetRetryState) do
      if type(v) == "table" then
        local cdUntil = v.cooldownUntilTick or 0
        if type(v.remainingCooldown) == "number" then
          cdUntil = curTick + math.max(0, v.remainingCooldown)
        elseif not hadHeartbeatTicks and cdUntil > curTick + (M.CONFIG.TARGET_RETRY_COOLDOWN_TICKS or 4) then
          cdUntil = curTick + (M.CONFIG.TARGET_RETRY_COOLDOWN_TICKS or 4)
        end
        M.TargetRetryState[k] = {
          failures = v.failures or 0,
          cooldownUntilTick = cdUntil,
        }
      end
    end
  end

  for _, pair in ipairs({ { coalition.side.BLUE, "blue" }, { coalition.side.RED, "red" } }) do
    local sideId, key = pair[1], pair[2]
    for _, m in ipairs(saved[key] or {}) do
      if M.IsMissionStillValid(m) then
        m.auftrag = nil
        m.dispatchedTick = nil
        m.queuedSinceTick = nil
        m.playerParticipated = nil
        if type(m.remainingTicks) == "number" then
          m.expiresAtTick = curTick + math.max(0, m.remainingTicks)
        elseif not hadHeartbeatTicks then
          -- Rebase legacy saves whose expiresAtTick came from a previous session's HeartbeatTicks
          if (m.expiresAtTick or 0) > (curTick + defaultTtl) or (m.expiresAtTick or 0) < curTick then
            m.createdTick = curTick
            m.expiresAtTick = curTick + defaultTtl
          end
        end
        -- [RD] player-unit mappings do not survive a restart (PlayerUnitName is rebuilt
        -- from PlayerEnterAircraft events). Reopen restored PLAYER_ASSIGNED missions so
        -- they don't stay locked to offline players forever.
        if m.state == "PLAYER_ASSIGNED" then
          logInfo("Restored mission #%s reopened (was PLAYER_ASSIGNED to %s)", tostring(m.id), tostring(m.assignedTo))
          m.state = "OPEN"
          m.assignedTo = nil
          m.playerParticipated = nil
          if (m.expiresAtTick or 0) <= curTick then
            m.expiresAtTick = curTick + defaultTtl
          end
        end
        table.insert(M.Board[sideId], m)
        if m.state == "PLAYER_ASSIGNED" and m.assignedTo then
          M.PlayerMission[m.assignedTo] = { side = sideId, id = m.id }
        end
      end
    end
  end
  logInfo("Restored missions: BLUE=%d, RED=%d (heartbeatTicks=%d)",
    #M.Board[coalition.side.BLUE], #M.Board[coalition.side.RED], curTick)
end
