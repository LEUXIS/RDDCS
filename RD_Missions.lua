-- ============================================================================
-- RD_Missions.lua — Unified Mission Board, Player Interaction & AI Fallback
-- Load order: Moose.lua -> TIC_v1_1_campaign.lua -> RD_JSON.lua -> RD_Campaign.lua -> RD_Missions.lua
-- Zero new polling timers: piggybacks on RD.EconomyTick() and DCS/MOOSE events.
-- ============================================================================

RD = RD or {}
RD.Missions = RD.Missions or {}

local M = RD.Missions

M.CONFIG = {
  MAX_BOARD_SIZE           = 10,   -- max open+active missions per side
  DEFAULT_TTL_TICKS        = 2,    -- 2 * 300 s = 10 min before AI fallback
  AI_FALLBACK_ENABLED      = true,
  MAX_AI_FALLBACKS_PER_TICK = 2,   -- per side per 5-min tick
  SABOTAGE_HELO_PENALTY    = 30,
  CAPS_BY_TYPE = {
    SEAD     = 3,
    STRIKE   = 3,
    CAS      = 2,
    BAI      = 2,
    CAP      = 2,
    RESUPPLY = 2,
  },
  REWARD_SUPPLY = {
    SEAD     = 30,
    STRIKE   = 40,
    CAS      = 35,
    BAI      = 30,
    CAP      = 25,
    RESUPPLY = 45,
  },
}

M.Board = {
  [coalition.side.BLUE] = {},
  [coalition.side.RED]  = {},
}
M.NextId = 101
M.GroupMenus = {}
M.PlayerMission = {}   -- playerName -> { side = sideId, id = missionId }
M.SabotageCooldown = {} -- unitName -> lastTick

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

-- ============================================================================
-- 1. MISSION CREATION & VALIDATION
-- ============================================================================
function M.AddMission(sideId, mType, z, targetRef, coord, desc)
  local board = M.Board[sideId]
  if not board or not z then return nil end
  if #board >= M.CONFIG.MAX_BOARD_SIZE then return nil end
  if countType(sideId, mType) >= (M.CONFIG.CAPS_BY_TYPE[mType] or 2) then return nil end
  if hasDuplicate(sideId, mType, z.name) then return nil end

  local id = M.NextId
  M.NextId = M.NextId + 1

  local c = coord or z.coord
  local rec = {
    id            = id,
    side          = sideId,
    type          = mType,
    state         = "OPEN",
    targetZone    = z.name,
    targetRef     = targetRef,
    coord         = c and { x = c.x, z = c.z } or nil,
    description   = desc or string.format("%s at %s", mType, z.name),
    createdTick   = RD.HeartbeatTicks or 0,
    expiresAtTick = (RD.HeartbeatTicks or 0) + (M.CONFIG.DEFAULT_TTL_TICKS or 2),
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
  local z = RD.Zones[m.targetZone]
  if not z then return false end

  if m.type == "SEAD" then
    return z.owner == enemyOf(m.side) and (z.samLevel or 0) >= 1 and z.samGroup and z.samGroup:IsAlive()
  elseif m.type == "STRIKE" then
    if z.owner ~= enemyOf(m.side) then return false end
    local st = getZoneTargetStatic(z)
    return st ~= nil
  elseif m.type == "CAS" then
    return z.state == "ASSAULT" or z.state == "THREATENED"
  elseif m.type == "BAI" then
    return z.state == "THREATENED" or (z.attackerName ~= nil)
  elseif m.type == "CAP" then
    return z.state == "ASSAULT" or z.state == "THREATENED" or z.hop == 0
  elseif m.type == "RESUPPLY" then
    return z.owner == m.side and (z.state == "RESUPPLY" or z.supply < 60)
  end
  return true
end

function M.GenerateFromCampaignState()
  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    local enemy = enemyOf(sideId)
    for _, z in ipairs(RD.ZoneList) do
      -- 1. SEAD against frontline enemy SAMs
      if z.owner == enemy and (z.hop or 99) <= 1 and (z.samLevel or 0) >= 1 and z.samGroup and z.samGroup:IsAlive() then
        local sc = z.samGroup:GetCoordinate()
        M.AddMission(sideId, "SEAD", z, z.samGroup:GetName(), sc,
          string.format("SEAD: Destroy enemy SAM at %s", z.name))
      end

      -- 2. STRIKE against enemy upgrades (only when heavy SAMs <= L1 are cleared)
      if z.owner == enemy and (z.hop or 99) <= 2 and (z.samLevel or 0) <= 1 then
        local st, label = getZoneTargetStatic(z)
        if st then
          M.AddMission(sideId, "STRIKE", z, st:GetName(), st:GetCoordinate(),
            string.format("STRIKE: Destroy %s at %s", label, z.name))
        end
      end

      -- 3. RESUPPLY for friendly frontline zones low on supply
      if z.owner == sideId and (z.hop or 99) <= 1 and (z.state == "RESUPPLY" or z.supply < 40) then
        M.AddMission(sideId, "RESUPPLY", z, z.name, z.coord,
          string.format("RESUPPLY: Deliver supplies to %s (%d/%d)", z.name, math.floor(z.supply), RD.CONFIG.MAX_SUPPLY))
      end
    end
  end
end

-- ============================================================================
-- 2. COMPLETION, REWARDS & AI FALLBACK (AUFTRAG)
-- ============================================================================
function M.CompleteMission(m, byPlayer)
  if not m or m.state == "DONE" or m.state == "FAILED" then return end
  m.state = "DONE"

  if m.assignedTo and M.PlayerMission[m.assignedTo] and M.PlayerMission[m.assignedTo].id == m.id then
    M.PlayerMission[m.assignedTo] = nil
  end

  local reward = m.rewardSupply or 30
  local poolCap = RD.CONFIG.EXPORT_POOL_MAX + ((RD.SideBonuses[m.side] and RD.SideBonuses[m.side].poolCapBonus) or 0)
  RD.ExportPool[m.side] = math.min(poolCap, (RD.ExportPool[m.side] or 0) + reward)

  if m.type == "RESUPPLY" then
    local z = RD.Zones[m.targetZone]
    if z and z.owner == m.side then
      z.supply = math.min(RD.CONFIG.MAX_SUPPLY, z.supply + reward)
      if z.state == "RESUPPLY" then z.state = "IDLE" end
    end
  end

  local who = byPlayer or "AI Flight"
  logInfo("Mission #%d (%s -> %s) COMPLETED by %s (+%d supply)", m.id, m.type, m.targetZone, who, reward)
  notifyCoalition(m.side, string.format("Mission #%d (%s at %s) COMPLETE by %s! (+%d supply)",
    m.id, m.type, m.targetZone, who, reward), 10)
end

local function dispatchAIFallback(m)
  local chief = RD.Chiefs[m.side]
  local z = RD.Zones[m.targetZone]
  if not chief or not chief.commander or not z then return false end

  local auftrag = nil
  if m.type == "SEAD" and z.samGroup and z.samGroup:IsAlive() then
    auftrag = AUFTRAG:NewSEAD(z.samGroup, 25000)
  elseif m.type == "STRIKE" then
    local st = getZoneTargetStatic(z)
    if st then
      auftrag = AUFTRAG:NewSTRIKE(st, 15000)
    end
  elseif m.type == "CAS" then
    auftrag = AUFTRAG:NewCAS(z.zone, 12000)
  elseif m.type == "BAI" then
    local targetCoord = m.coord and COORDINATE:New(m.coord.x, 0, m.coord.z) or z.coord
    auftrag = AUFTRAG:NewBOMBING(targetCoord, 12000)
  elseif m.type == "CAP" then
    auftrag = AUFTRAG:NewCAP(z.zone, 20000)
  elseif m.type == "RESUPPLY" then
    -- Virtual pool transfer fallback if no player flew it within TTL
    if (RD.ExportPool[m.side] or 0) >= 25 then
      RD.ExportPool[m.side] = RD.ExportPool[m.side] - 25
      z.supply = math.min(RD.CONFIG.MAX_SUPPLY, z.supply + 25)
      if z.state == "RESUPPLY" then z.state = "IDLE" end
      logInfo("AI Logistics fallback resupplied %s (+25 from Export Pool)", z.name)
      m.state = "DONE"
      return true
    end
    return false
  end

  if not auftrag then return false end

  m.state = "AI_ACTIVE"
  m.auftrag = auftrag

  function auftrag:OnAfterDone()
    M.CompleteMission(m, "AI Squadron")
  end
  function auftrag:OnAfterFailed()
    if m.state == "AI_ACTIVE" then
      m.state = "FAILED"
      logInfo("AI Fallback Mission #%d (%s -> %s) FAILED.", m.id, m.type, m.targetZone)
    end
  end
  function auftrag:OnAfterCancel()
    if m.state == "AI_ACTIVE" then
      m.state = "FAILED"
    end
  end

  chief.commander:AddMission(auftrag)
  logInfo("AI Fallback DISPATCHED: #%d [%s] %s -> %s via CHIEF",
    m.id, sideName(m.side), m.type, m.targetZone)
  return true
end

function M.ProcessBoardTick()
  local curTick = RD.HeartbeatTicks or 0

  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    local board = M.Board[sideId]
    local kept = {}
    local aiDispatched = 0

    for _, m in ipairs(board) do
      if m.state == "DONE" or m.state == "FAILED" then
        -- prune finished missions
      elseif not M.IsMissionStillValid(m) then
        if m.state == "PLAYER_ASSIGNED" then
          M.CompleteMission(m, m.assignedTo)
        else
          m.state = "FAILED"
        end
      elseif m.state == "OPEN" and M.CONFIG.AI_FALLBACK_ENABLED and curTick >= (m.expiresAtTick or 0) then
        if aiDispatched < (M.CONFIG.MAX_AI_FALLBACKS_PER_TICK or 2) then
          if dispatchAIFallback(m) then
            aiDispatched = aiDispatched + 1
          end
        end
        if m.state ~= "DONE" and m.state ~= "FAILED" then
          table.insert(kept, m)
        end
      else
        table.insert(kept, m)
      end
    end

    M.Board[sideId] = kept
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
  if not m or mSide ~= sideId or m.state ~= "OPEN" then
    notifyGroup(groupObj, string.format("Mission #%s is not available.", tostring(missionId)), 8)
    return false
  end

  m.state = "PLAYER_ASSIGNED"
  m.assignedTo = playerName
  M.PlayerMission[playerName] = { side = sideId, id = m.id }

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
      table.insert(lines, string.format("#%d [%s] %s — %s | %s", m.id, m.type, m.targetZone, statusStr, m.description))
    end
  end
  if count == 0 then
    table.insert(lines, "No active missions. New tasks generate on campaign events / 5-min ticks.")
  else
    table.insert(lines, "Tip: Place F10 mark 'accept:<id>' or use F10 Radio -> Missions.")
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
function M.OnCampaignEvent(evName, zone, extra)
  if evName == "CAMPAIGN_STARTED" then
    M.GenerateFromCampaignState()
    M.StartEvents()
  elseif evName == "ECONOMY_TICK" then
    M.ProcessBoardTick()
  elseif evName == "ATTACK_LOCKED" and zone and extra and extra.attacker then
    local atk = extra.attacker
    M.AddMission(atk.owner, "CAP", zone, zone.name, zone.coord,
      string.format("CAP: Cover assault on %s", zone.name))
    M.AddMission(zone.owner, "BAI", zone, atk.name, atk.stagingCoord or zone.coord,
      string.format("BAI: Interdict %s convoys staging for %s", atk.name, zone.name))
  elseif evName == "TIC_STARTED" and zone and extra and extra.attacker then
    local atk = extra.attacker
    M.AddMission(atk.owner, "CAS", zone, zone.name, zone.coord,
      string.format("CAS: Support %s assault on %s", atk.name, zone.name))
    M.AddMission(zone.owner, "CAS", zone, zone.name, zone.coord,
      string.format("CAS: Repel %s assault at %s", atk.name, zone.name))
  elseif evName == "SAM_DESTROYED" and zone then
    for _, m in ipairs(M.Board[enemyOf(zone.owner)] or {}) do
      if m.type == "SEAD" and m.targetZone == zone.name and (m.state == "OPEN" or m.state == "PLAYER_ASSIGNED") then
        M.CompleteMission(m, m.assignedTo)
      end
    end
  elseif evName == "UPGRADE_DESTROYED" and zone and extra then
    for _, m in ipairs(M.Board[enemyOf(zone.owner)] or {}) do
      if m.type == "STRIKE" and m.targetZone == zone.name and (m.state == "OPEN" or m.state == "PLAYER_ASSIGNED") then
        if m.targetRef == extra.deadName or not getZoneTargetStatic(zone) then
          M.CompleteMission(m, m.assignedTo)
        end
      end
    end
  elseif evName == "TIC_RESOLVED" and zone and extra and extra.winnerSide then
    for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
      for _, m in ipairs(M.Board[sideId] or {}) do
        if (m.type == "CAS" or m.type == "BAI" or m.type == "CAP") and m.targetZone == zone.name then
          if m.state == "PLAYER_ASSIGNED" and sideId == extra.winnerSide then
            M.CompleteMission(m, m.assignedTo)
          elseif m.state == "OPEN" or m.state == "PLAYER_ASSIGNED" then
            m.state = "FAILED"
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

  function M.EventHandler:OnEventPlayerEnterAircraft(EventData)
    local u = EventData and EventData.IniUnit
    if u then buildPlayerMenu(u) end
  end

  function M.EventHandler:OnEventLand(EventData)
    local u = EventData and EventData.IniUnit
    if not u or not u.GetPlayerName then return end
    local pName = u:GetPlayerName()
    local ref = pName and M.PlayerMission[pName]
    if not ref then return end
    local m = findMissionById(ref.id)
    if m and m.type == "RESUPPLY" and m.state == "PLAYER_ASSIGNED" then
      local z = RD.Zones[m.targetZone]
      if z and z.zone:IsCoordinateInZone(u:GetCoordinate()) then
        M.CompleteMission(m, pName)
      end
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
  local out = { nextId = M.NextId, blue = {}, red = {} }
  for _, sideId in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    local key = (sideId == coalition.side.BLUE) and "blue" or "red"
    for _, m in ipairs(M.Board[sideId] or {}) do
      if m.state == "OPEN" or m.state == "PLAYER_ASSIGNED" or m.state == "AI_ACTIVE" then
        table.insert(out[key], {
          id            = m.id,
          side          = m.side,
          type          = m.type,
          state         = (m.state == "AI_ACTIVE") and "OPEN" or m.state,
          targetZone    = m.targetZone,
          targetRef     = m.targetRef,
          coord         = m.coord,
          description   = m.description,
          createdTick   = m.createdTick,
          expiresAtTick = m.expiresAtTick,
          assignedTo    = m.assignedTo,
          rewardSupply  = m.rewardSupply,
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

  for _, pair in ipairs({ { coalition.side.BLUE, "blue" }, { coalition.side.RED, "red" } }) do
    local sideId, key = pair[1], pair[2]
    for _, m in ipairs(saved[key] or {}) do
      if M.IsMissionStillValid(m) then
        m.auftrag = nil
        table.insert(M.Board[sideId], m)
        if m.state == "PLAYER_ASSIGNED" and m.assignedTo then
          M.PlayerMission[m.assignedTo] = { side = sideId, id = m.id }
        end
      end
    end
  end
  logInfo("Restored missions: BLUE=%d, RED=%d", #M.Board[coalition.side.BLUE], #M.Board[coalition.side.RED])
end
