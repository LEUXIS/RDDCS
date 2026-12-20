-- RD_CTLD.lua — MOOSE Ops.CTLD player helicopter logistics & frontline deployment for RealismoDinamico 1.0
-- Supports Dynamic Spawn helicopters (useprefix = false), IFV/IFT/SSAM/Supply Crates,
-- automatic LOAD zone sync on base capture, RAAS frontline engagement, and JSON persistence.

RD = RD or {}
RD.CTLD = RD.CTLD or {}

RD.CTLD.CONFIG = {
  SUPPLY_CRATE_AMOUNT = 2000,
  SUPPLY_DELIVERY_RADIUS_M = 2500,
  RAAS_JOIN_RADIUS_M = 12000,
  BUILD_TIME_SEC = 15,
  PICKUP_COSTS = {
    TROOPS = 500,
    IFV    = 1000,
    SSAM   = 1500,
    SUPPLY = 2000,
  },
}

RD.CTLD.Instances = RD.CTLD.Instances or {}
RD.CTLD.ZoneNames = RD.CTLD.ZoneNames or {}
RD.CTLD.Deployed  = RD.CTLD.Deployed  or {}

local function logInfo(fmt, ...)
  env.info("[RD CTLD] " .. string.format(fmt, ...))
end

local function logWarn(fmt, ...)
  env.warning("[RD CTLD] " .. string.format(fmt, ...))
end

local function sideName(side)
  if side == coalition.side.BLUE then return "BLUE" end
  if side == coalition.side.RED  then return "RED"  end
  return "NEUTRAL"
end

local function findNearestFriendlyZone(coord, side, maxDistM)
  if not (coord and RD.ZoneList) then return nil, math.huge end
  local bestZ, bestD = nil, maxDistM or math.huge
  for _, z in ipairs(RD.ZoneList) do
    if z.owner == side and z.coord then
      local d = coord:Get2DDistance(z.coord)
      if d <= bestD then
        bestD = d
        bestZ = z
      end
    end
  end
  return bestZ, bestD
end

local function findNearestActiveRAASCoord(coord, maxDistM)
  if not (coord and RD.ZoneList) then return nil, nil end
  local bestC, bestName, bestD = nil, nil, maxDistM or math.huge
  for _, z in ipairs(RD.ZoneList) do
    if z._raasGrid and z._raasGrid.chain then
      local targetCoord = z.battleMidCoord
      for _, cell in ipairs(z._raasGrid.chain) do
        if cell.contested and cell.coord then
          targetCoord = cell.coord
          break
        end
      end
      if targetCoord then
        local d = coord:Get2DDistance(targetCoord)
        if d <= bestD then
          bestD = d
          bestC = targetCoord
          bestName = z.name
        end
      end
    end
  end
  return bestC, bestName
end

local function armAndJoinFront(grp, isInfantry)
  if not (grp and grp:IsAlive()) then return end
  local dcsGrp = grp:GetDCSObject()
  if dcsGrp and dcsGrp:isExist() then
    local ctrl = dcsGrp:getController()
    if ctrl then
      Controller.setOption(ctrl, AI.Option.Ground.id.ALARM_STATE, AI.Option.Ground.val.ALARM_STATE.AUTO)
      Controller.setOption(ctrl, AI.Option.Ground.id.ROE, AI.Option.Ground.val.ROE.OPEN_FIRE)
      Controller.setOption(ctrl, AI.Option.Ground.id.DISPERSE_ON_ATTACK, 0)
    end
  end
  local coord = grp:GetCoordinate()
  if not coord then return end
  local raasCoord, battleName = findNearestActiveRAASCoord(coord, RD.CTLD.CONFIG.RAAS_JOIN_RADIUS_M)
  if raasCoord then
    local spd = isInfantry and 12 or 35
    pcall(function() grp:RouteGroundTo(raasCoord, spd, "Vee", 2) end)
    logInfo("Routed CTLD group %s toward active RAAS battle at %s", tostring(grp:GetName()), tostring(battleName))
  end
end

local function recordDeployed(side, kind, tpl, grp)
  if not (grp and grp:IsAlive()) then return end
  local c = grp:GetCoordinate()
  if not c then return end
  table.insert(RD.CTLD.Deployed, {
    side      = side,
    kind      = kind,
    tpl       = tpl,
    groupName = grp:GetName(),
    x         = math.floor(c.x),
    z         = math.floor(c.z),
    heading   = grp:GetHeading() or 0,
  })
  if RD.RequestSave then
    RD.RequestSave("ctld_deploy_" .. tostring(kind))
  end
end

local function setupSideCTLD(side)
  if not CTLD then
    logWarn("MOOSE Ops.CTLD class not available; skipping %s CTLD setup.", sideName(side))
    return nil
  end
  local sName = sideName(side)
  local ctld = CTLD:New(side, {}, sName .. "_CTLD")
  ctld.useprefix            = false -- enable all Dynamic Spawn player helicopters of this coalition
  ctld.dropcratesanywhere   = true
  ctld.allowcratepickupagain = true
  ctld.hoverautoloading     = true
  ctld.forcehoverload       = false
  ctld.movetroopstowpzone   = false
  ctld.buildtime            = RD.CTLD.CONFIG.BUILD_TIME_SEC or 15
  ctld.repairtime           = 60
  ctld.suppressmessages     = false
  ctld.cratecountry         = (side == coalition.side.BLUE) and country.id.USA or country.id.RUSSIA

  local iftTpl  = (RD.Templates and RD.Templates.ift  and RD.Templates.ift[side])
                  or (side == coalition.side.BLUE and "B // IFT" or "R // IFT")
  local ifvTpl  = (RD.Templates and RD.Templates.ifv  and RD.Templates.ifv[side])
                  or (side == coalition.side.BLUE and "B // IFV" or "R // IFV")
  local ssamTpl = (RD.Templates and RD.Templates.sam  and RD.Templates.sam[side] and RD.Templates.sam[side][1])
                  or (side == coalition.side.BLUE and "B  //  SSAM" or "R // SSAM")
  -- [RD] Supply crates MUST use a dedicated template distinct from iftTpl: MOOSE's
  -- CTLD:GetGenericCargoObjectFromGroupName() resolves Cargo_Troops before Cargo_Crates
  -- and caches by template, so sharing iftTpl made every supply crate resolve to
  -- "Infantry Squad (IFT)" (spawned combat infantry and never added supply).
  local supplyTpl = RD.CTLD.CONFIG.SUPPLY_CRATE_TPL and RD.CTLD.CONFIG.SUPPLY_CRATE_TPL[side]
  if not supplyTpl then
    supplyTpl = (side == coalition.side.BLUE) and "B // TIC!FORMATION#SGT" or "R // TIC!FORMATION#SGT"
  end

  local tplGroups = _DATABASE and _DATABASE.Templates and _DATABASE.Templates.Groups or {}
  if supplyTpl == iftTpl or supplyTpl == ifvTpl or supplyTpl == ssamTpl then
    logWarn("Supply crate template for %s collides with another CTLD cargo (%s); supply crates disabled.", sName, tostring(supplyTpl))
    supplyTpl = nil
  end

  if tplGroups[iftTpl] then
    ctld:AddTroopsCargo("Infantry Squad (IFT)", { iftTpl }, CTLD_CARGO.Enum.TROOPS, 4, 90)
  else
    logWarn("Missing CTLD IFT template for %s: %s", sName, tostring(iftTpl))
  end

  if tplGroups[ifvTpl] then
    ctld:AddCratesCargo("IFV (Mechanized)", { ifvTpl }, CTLD_CARGO.Enum.VEHICLE, 1, 1200)
  else
    logWarn("Missing CTLD IFV template for %s: %s", sName, tostring(ifvTpl))
  end

  if tplGroups[ssamTpl] then
    ctld:AddCratesCargo("Short-Range SAM (SSAM)", { ssamTpl }, CTLD_CARGO.Enum.VEHICLE, 2, 1200)
  else
    logWarn("Missing CTLD SSAM template for %s: %s", sName, tostring(ssamTpl))
  end

  if supplyTpl and tplGroups[supplyTpl] then
    ctld:AddCratesCargo("Supply Crate (+2000)", { supplyTpl }, CTLD_CARGO.Enum.VEHICLE, 1, 1500)
  else
    logWarn("Missing CTLD supply crate template for %s: %s (supply crates disabled)", sName, tostring(supplyTpl))
  end

  -- Register every campaign zone as a LOAD zone (active only when owned by this coalition)
  for _, z in ipairs(RD.ZoneList or {}) do
    if z.coord then
      local zName = RD.CTLD.ZoneNames[z.name]
      if not zName then
        zName = "CTLD_LOAD_" .. z.name
        local rad = (z.kind == "AIRBASE") and 2500 or 1200
        ZONE_RADIUS:New(zName, z.coord:GetVec2(), rad)
        RD.CTLD.ZoneNames[z.name] = zName
      end
      local color = (side == coalition.side.BLUE) and SMOKECOLOR.Blue or SMOKECOLOR.Red
      ctld:AddCTLDZone(zName, CTLD.CargoZoneType.LOAD, color, z.owner == side, false)
    end
  end

  -- Deduct base supply when players load troops or crates
  function ctld:OnAfterTroopsPickedUp(From, Event, To, Group, Unit, Cargo)
    if not (Unit and Unit:IsAlive()) then return end
    local z = findNearestFriendlyZone(Unit:GetCoordinate(), side, 3000)
    if z then
      local cost = RD.CTLD.CONFIG.PICKUP_COSTS.TROOPS or 500
      z.supply = math.max(0, (z.supply or 0) - math.min(z.supply or 0, cost))
    end
  end

  function ctld:OnAfterCratesPickedUp(From, Event, To, Group, Unit, Cargo)
    if not (Unit and Unit:IsAlive()) then return end
    local z = findNearestFriendlyZone(Unit:GetCoordinate(), side, 3000)
    if z then
      local cName = (Cargo and Cargo.GetName and Cargo:GetName()) or ""
      local cost = RD.CTLD.CONFIG.PICKUP_COSTS.IFV or 1000
      if string.find(cName, "SSAM", 1, true) then
        cost = RD.CTLD.CONFIG.PICKUP_COSTS.SSAM or 1500
      elseif string.find(cName, "Supply", 1, true) then
        cost = RD.CTLD.CONFIG.PICKUP_COSTS.SUPPLY or 2000
      end
      z.supply = math.max(0, (z.supply or 0) - math.min(z.supply or 0, cost))
    end
  end

  -- Handle deployed infantry squads (join nearby RAAS battle & persist)
  function ctld:OnAfterTroopsDeployed(From, Event, To, Group, Unit, Troops, Type)
    if not (Troops and Troops:IsAlive()) then return end
    armAndJoinFront(Troops, true)
    recordDeployed(side, "IFT", iftTpl, Troops)
  end

  -- Handle built crates (Supply Crate delivery vs IFV/SSAM combat deployment)
  function ctld:OnAfterCratesBuild(From, Event, To, Group, Unit, Vehicle)
    if not (Vehicle and Vehicle:IsAlive()) then return end
    local cg = ctld.GetGenericCargoObjectFromGroupName and ctld:GetGenericCargoObjectFromGroupName(Vehicle:GetName())
    local cName = (cg and cg.GetName and cg:GetName()) or ""
    if string.find(cName, "Supply", 1, true) then
      local vCoord = Vehicle:GetCoordinate()
      local z = findNearestFriendlyZone(vCoord, side, RD.CTLD.CONFIG.SUPPLY_DELIVERY_RADIUS_M)
      pcall(function() Vehicle:Destroy() end)
      if z then
        local amt = RD.CTLD.CONFIG.SUPPLY_CRATE_AMOUNT or 2000
        local maxSup = (RD.CONFIG and RD.CONFIG.MAX_SUPPLY) or 20000
        z.supply = math.min(maxSup, (z.supply or 0) + amt)
        trigger.action.outTextForCoalition(side, string.format("[CTLD] +%d suministros entregados en %s (Total: %d)", amt, z.name, math.floor(z.supply)), 8)
        logInfo("Supply Crate delivered at %s (%s): +%d -> %d", z.name, sName, amt, math.floor(z.supply))
        if RD.RequestSave then RD.RequestSave("ctld_supply_" .. z.name) end
      else
        trigger.action.outTextForCoalition(side, "[CTLD] Caja de suministros armada fuera del radio de una base amiga (sin entrega).", 8)
      end
      return
    end

    local isSSAM = string.find(cName, "SSAM", 1, true) ~= nil
    if isSSAM then
      recordDeployed(side, "SSAM", ssamTpl, Vehicle)
    else
      armAndJoinFront(Vehicle, false)
      recordDeployed(side, "IFV", ifvTpl, Vehicle)
    end
  end

  ctld:__Start(5)
  logInfo("Initialized Ops.CTLD for %s (IFT=%s, IFV=%s, SSAM=%s, SUPPLY=%s, zones=%d)",
    sName, tostring(iftTpl), tostring(ifvTpl), tostring(ssamTpl), tostring(supplyTpl), #(RD.ZoneList or {}))
  return ctld
end

function RD.CTLD.Init()
  if RD.CTLD._initialized then return end
  RD.CTLD._initialized = true
  RD.CTLD.Instances[coalition.side.BLUE] = setupSideCTLD(coalition.side.BLUE)
  RD.CTLD.Instances[coalition.side.RED]  = setupSideCTLD(coalition.side.RED)
end

function RD.CTLD.SyncZoneOwner(z, newSide)
  if not (RD.CTLD._initialized and z) then return end
  local zName = RD.CTLD.ZoneNames[z.name]
  if not zName then return end
  for _, side in ipairs({ coalition.side.BLUE, coalition.side.RED }) do
    local ctld = RD.CTLD.Instances[side]
    if ctld and ctld.ActivateZone and ctld.DeactivateZone then
      if newSide == side then
        pcall(function() ctld:ActivateZone(zName, CTLD.CargoZoneType.LOAD) end)
      else
        pcall(function() ctld:DeactivateZone(zName, CTLD.CargoZoneType.LOAD) end)
      end
    end
  end
end

function RD.CTLD.ExportState()
  local out = {}
  local live = {} -- [RD] compact in place so dead entries are not re-scanned on every save
  for _, entry in ipairs(RD.CTLD.Deployed or {}) do
    local grp = entry.groupName and GROUP:FindByName(entry.groupName)
    if grp and grp:IsAlive() then
      local c = grp:GetCoordinate()
      if c then
        table.insert(live, entry)
        table.insert(out, {
          side    = entry.side,
          kind    = entry.kind,
          tpl     = entry.tpl,
          x       = math.floor(c.x),
          z       = math.floor(c.z),
          heading = grp:GetHeading() or entry.heading or 0,
        })
      end
    end
  end
  RD.CTLD.Deployed = live
  return out
end

function RD.CTLD.RestoreState(savedCtld)
  if type(savedCtld) ~= "table" or #savedCtld == 0 then return end
  local restored = 0
  for i, item in ipairs(savedCtld) do
    if item.tpl and item.x and item.z and item.side then
      local alias = string.format("RD_CTLD_R_%s_%d", tostring(item.kind or "UNIT"), i)
      local sp = SPAWN:NewWithAlias(item.tpl, alias)
      if sp then
        local coord = COORDINATE:New(item.x, land.getHeight({ x = item.x, y = item.z }), item.z)
        local grp = sp:SpawnFromCoordinate(coord)
        if grp then
          restored = restored + 1
          table.insert(RD.CTLD.Deployed, {
            side      = item.side,
            kind      = item.kind,
            tpl       = item.tpl,
            groupName = grp:GetName(),
            x         = item.x,
            z         = item.z,
            heading   = item.heading or 0,
          })
          if item.kind == "IFV" or item.kind == "IFT" then
            armAndJoinFront(grp, item.kind == "IFT")
          end
        end
      end
    end
  end
  logInfo("Restored %d CTLD deployed groups from save JSON.", restored)
end
