-- RD_Radio.lua — HoundTTS / SRS live radio module for RealismoDinamico 1.0
-- Channels per coalition:
--   AWACS  : 251.0 AM (BLUE = Overlord, RED = Magic)
--   GROUND : 124.0 AM (BLUE = Axeman,   RED = Uzi)
-- Uses anti-overlap per-channel queue, live AWACS dcsObject tracking, and campaign event callouts.

RD = RD or {}
RD.Radio = RD.Radio or {}

RD.Radio.CONFIG = {
  ENABLED = true,
  PROVIDER = "piper",          -- "piper", "sapi", "edge", etc. (nil = use HoundTTS.DEFAULT_PROVIDER)
  CULTURE = "en-US",
  MIN_GAP_SEC = 10,            -- minimum seconds between transmissions on the same channel
  MAX_QUEUE_PER_CHANNEL = 6,
  ANNOUNCE_ON_STARTUP = true,
  STARTUP_DELAY_SEC = 15,
  WELCOME_ON_SLOT = true,
  WELCOME_DELAY_SEC = 6,
  WELCOME_COOLDOWN_SEC = 120,
  CHANNELS = {
    [coalition.side.BLUE] = {
      AWACS = {
        freq = "251.0",
        mod = "AM",
        name = "Overlord",
        gender = "female",
        voice = "en_US-lessac-low",
      },
      GROUND = {
        freq = "124.0",
        mod = "AM",
        name = "Axeman",
        gender = "male",
        voice = "en_US-ryan-low",
      },
    },
    [coalition.side.RED] = {
      AWACS = {
        freq = "251.0",
        mod = "AM",
        name = "Magic",
        gender = "male",
        voice = "en_US-ryan-low",
      },
      GROUND = {
        freq = "124.0",
        mod = "AM",
        name = "Uzi",
        gender = "female",
        voice = "en_US-lessac-low",
      },
    },
  },
}

RD.Radio._initialized = RD.Radio._initialized or false
RD.Radio._queues = RD.Radio._queues or {}
RD.Radio._nextAllowedAt = RD.Radio._nextAllowedAt or {}
RD.Radio._draining = RD.Radio._draining or {}
RD.Radio._lastEventAt = RD.Radio._lastEventAt or {}
RD.Radio._birthHandler = RD.Radio._birthHandler or nil

local function logInfo(fmt, ...)
  env.info("[RD RADIO] " .. string.format(fmt, ...))
end

local function logWarn(fmt, ...)
  env.warning("[RD RADIO] " .. string.format(fmt, ...))
end

local function isHoundReady()
  return type(HoundTTS) == "table" and type(HoundTTS.Transmit) == "function"
end

local function sideTag(sideId)
  if sideId == coalition.side.BLUE then return "BLUE" end
  if sideId == coalition.side.RED  then return "RED"  end
  return "NEUTRAL"
end

local function cleanZoneLabel(name)
  if not name then return "unknown sector" end
  return tostring(name):gsub("^CITY%-", ""):gsub("^FOB%-", "FOB "):gsub("%-", " ")
end

local function findLiveAwacsUnit(sideId)
  if not (coalition and coalition.getGroups and Group and Group.Category) then return nil end
  local groups = coalition.getGroups(sideId, Group.Category.AIRPLANE)
  if not groups then return nil end
  for _, grp in ipairs(groups) do
    if grp and grp:isExist() then
      local gName = grp:getName() or ""
      if string.find(string.upper(gName), "AWACS", 1, true) then
        local units = grp:getUnits()
        if units then
          for _, u in ipairs(units) do
            if u and u:isExist() and u:getLife() > 1 and u:inAir() then
              return u
            end
          end
        end
      end
    end
  end
  return nil
end

local function channelKey(sideId, role)
  return tostring(sideId) .. ":" .. tostring(role)
end

local function sendNow(sideId, role, text)
  if not isHoundReady() then return 0 end
  local sideCfg = RD.Radio.CONFIG.CHANNELS[sideId]
  local ch = sideCfg and sideCfg[role]
  if not ch then return 0 end

  local tp = {
    freqs = ch.freq,
    modulations = ch.mod,
    coalition = sideId,
    name = ch.name,
    volume = 1.0,
  }
  local awacsUnit = (role == "AWACS") and findLiveAwacsUnit(sideId) or nil
  if awacsUnit then
    tp.dcsObject = awacsUnit
  end

  local ep = {
    culture = RD.Radio.CONFIG.CULTURE,
    gender = ch.gender,
  }
  if RD.Radio.CONFIG.PROVIDER and RD.Radio.CONFIG.PROVIDER ~= "" then
    ep.provider = RD.Radio.CONFIG.PROVIDER
  end
  if ch.voice and ch.voice ~= "" then
    ep.voice = ch.voice
  end

  local ok, dur = pcall(HoundTTS.Transmit, text, tp, ep)
  if not ok then
    logWarn("HoundTTS.Transmit failed (%s %s): %s", sideTag(sideId), role, tostring(dur))
    return 0
  end
  logInfo("TX [%s %s %s %s] %s", sideTag(sideId), role, ch.freq, ch.mod, text)
  return tonumber(dur) or 0
end

local function drainChannel(key)
  local q = RD.Radio._queues[key]
  if not q or #q == 0 then
    RD.Radio._draining[key] = false
    return
  end

  local now = timer.getTime()
  local nextAt = RD.Radio._nextAllowedAt[key] or 0
  if now < nextAt then
    timer.scheduleFunction(function()
      drainChannel(key)
      return nil
    end, {}, nextAt + 0.25)
    return
  end

  local item = table.remove(q, 1)
  local dur = sendNow(item.sideId, item.role, item.text)
  local gap = math.max(RD.Radio.CONFIG.MIN_GAP_SEC or 10, math.ceil(dur) + 2)
  RD.Radio._nextAllowedAt[key] = now + gap

  if #q > 0 then
    timer.scheduleFunction(function()
      drainChannel(key)
      return nil
    end, {}, now + gap)
  else
    RD.Radio._draining[key] = false
  end
end

--- Queue a radio transmission on a specific coalition + role channel.
function RD.Radio.Say(sideId, role, text, dedupeKey, dedupeSec)
  if not RD.Radio.CONFIG.ENABLED then return false end
  if not isHoundReady() then return false end
  if not (sideId and role and text and text ~= "") then return false end

  local sideCfg = RD.Radio.CONFIG.CHANNELS[sideId]
  if not (sideCfg and sideCfg[role]) then return false end

  local now = timer.getTime()
  if dedupeKey then
    local last = RD.Radio._lastEventAt[dedupeKey] or -9999
    if (now - last) < (dedupeSec or 30) then
      return false
    end
    RD.Radio._lastEventAt[dedupeKey] = now
  end

  local key = channelKey(sideId, role)
  RD.Radio._queues[key] = RD.Radio._queues[key] or {}
  local q = RD.Radio._queues[key]
  if #q >= (RD.Radio.CONFIG.MAX_QUEUE_PER_CHANNEL or 6) then
    table.remove(q, 1)
  end
  table.insert(q, { sideId = sideId, role = role, text = text })

  if not RD.Radio._draining[key] then
    RD.Radio._draining[key] = true
    timer.scheduleFunction(function()
      drainChannel(key)
      return nil
    end, {}, now + 0.1)
  end
  return true
end

--- Trigger an immediate AWACS channel test transmission for a coalition.
function RD.Radio.TestAWACS(sideId)
  local ch = RD.Radio.CONFIG.CHANNELS[sideId] and RD.Radio.CONFIG.CHANNELS[sideId].AWACS
  if not ch then return false end
  local msg = string.format("%s, radio check on %s %s. All stations copy.",
    ch.name, ch.freq, ch.mod)
  return RD.Radio.Say(sideId, "AWACS", msg)
end

--- Trigger an immediate GROUND channel test transmission for a coalition.
function RD.Radio.TestGround(sideId)
  local ch = RD.Radio.CONFIG.CHANNELS[sideId] and RD.Radio.CONFIG.CHANNELS[sideId].GROUND
  if not ch then return false end
  local msg = string.format("%s ground control, radio check on %s %s.",
    ch.name, ch.freq, ch.mod)
  return RD.Radio.Say(sideId, "GROUND", msg)
end

--- Campaign event handler hooked from RD.OnCampaignEvent.
function RD.Radio.OnCampaignEvent(evName, zone, extra)
  if not RD.Radio.CONFIG.ENABLED or not isHoundReady() then return end
  extra = extra or {}

  -- AWACS channel (251.0 AM) — air & battle status
  if evName == "TIC_STARTED" and zone then
    local zLabel = cleanZoneLabel(zone.name)
    local defSide = zone.owner
    local atkSide = extra.attacker and extra.attacker.owner
    if defSide == coalition.side.BLUE or defSide == coalition.side.RED then
      local ch = RD.Radio.CONFIG.CHANNELS[defSide].AWACS
      RD.Radio.Say(defSide, "AWACS",
        string.format("%s, priority alert. Enemy ground forces advancing on %s.", ch.name, zLabel),
        "TIC_START_" .. tostring(zone.name) .. "_" .. tostring(defSide), 45)
    end
    if atkSide == coalition.side.BLUE or atkSide == coalition.side.RED then
      local ch = RD.Radio.CONFIG.CHANNELS[atkSide].AWACS
      RD.Radio.Say(atkSide, "AWACS",
        string.format("%s, friendly ground assault underway toward %s.", ch.name, zLabel),
        "TIC_START_" .. tostring(zone.name) .. "_" .. tostring(atkSide), 45)
    end

  elseif evName == "TIC_RESOLVED" and zone then
    local zLabel = cleanZoneLabel(zone.name)
    local winSide = extra.winnerSide
    local atkSide = extra.attacker and extra.attacker.owner
    if winSide == coalition.side.BLUE or winSide == coalition.side.RED then
      local chWin = RD.Radio.CONFIG.CHANNELS[winSide].AWACS
      if atkSide and winSide == atkSide then
        RD.Radio.Say(winSide, "AWACS",
          string.format("%s, %s has been captured by friendly forces.", chWin.name, zLabel),
          "TIC_RES_" .. tostring(zone.name) .. "_" .. tostring(winSide), 20)
        local loseSide = (winSide == coalition.side.BLUE) and coalition.side.RED or coalition.side.BLUE
        local chLose = RD.Radio.CONFIG.CHANNELS[loseSide].AWACS
        RD.Radio.Say(loseSide, "AWACS",
          string.format("%s, we have lost %s to enemy forces.", chLose.name, zLabel),
          "TIC_RES_" .. tostring(zone.name) .. "_" .. tostring(loseSide), 20)
      else
        RD.Radio.Say(winSide, "AWACS",
          string.format("%s, enemy assault on %s has been repelled.", chWin.name, zLabel),
          "TIC_RES_" .. tostring(zone.name) .. "_" .. tostring(winSide), 20)
      end
    end

  elseif evName == "SAM_DESTROYED" and zone then
    local zLabel = cleanZoneLabel(zone.name)
    local owner = zone.owner
    if owner == coalition.side.BLUE or owner == coalition.side.RED then
      local chOwn = RD.Radio.CONFIG.CHANNELS[owner].AWACS
      RD.Radio.Say(owner, "AWACS",
        string.format("%s, air defenses at %s are down.", chOwn.name, zLabel),
        "SAM_DOWN_" .. tostring(zone.name), 60)
      local enemy = (owner == coalition.side.BLUE) and coalition.side.RED or coalition.side.BLUE
      local chEn = RD.Radio.CONFIG.CHANNELS[enemy].AWACS
      RD.Radio.Say(enemy, "AWACS",
        string.format("%s, enemy air defenses suppressed at %s.", chEn.name, zLabel),
        "SAM_KILL_" .. tostring(zone.name), 60)
    end

  -- GROUND channel (124.0 AM) — convoys, logistics & base infrastructure
  elseif evName == "STAGING_CONVOY_ACTIVE" and zone then
    local fromZ = extra.from and RD.Zones and RD.Zones[extra.from]
    local sideId = (fromZ and fromZ.owner) or (extra.side)
    if sideId == coalition.side.BLUE or sideId == coalition.side.RED then
      local ch = RD.Radio.CONFIG.CHANNELS[sideId].GROUND
      RD.Radio.Say(sideId, "GROUND",
        string.format("%s, assault convoy departing %s toward %s.",
          ch.name, cleanZoneLabel(extra.from), cleanZoneLabel(zone.name)),
        "STAGING_" .. tostring(extra.from) .. "_" .. tostring(zone.name), 60)
    end

  elseif evName == "SUPPLY_CONVOY_ACTIVE" and zone then
    local sideId = zone.owner
    if sideId == coalition.side.BLUE or sideId == coalition.side.RED then
      local ch = RD.Radio.CONFIG.CHANNELS[sideId].GROUND
      RD.Radio.Say(sideId, "GROUND",
        string.format("%s, resupply run inbound to %s.", ch.name, cleanZoneLabel(zone.name)),
        "SUPPLY_" .. tostring(zone.name), 90)
    end

  elseif evName == "CONVOY_DELIVERED" and zone then
    local toSide = zone.owner
    local fromZ = extra.from and RD.Zones and RD.Zones[extra.from]
    local sideId = (fromZ and fromZ.owner) or toSide
    if sideId == coalition.side.BLUE or sideId == coalition.side.RED then
      local ch = RD.Radio.CONFIG.CHANNELS[sideId].GROUND
      RD.Radio.Say(sideId, "GROUND",
        string.format("%s, convoy arrived at %s.", ch.name, cleanZoneLabel(extra.to or zone.name)),
        "CONV_DEL_" .. tostring(extra.to or zone.name), 60)
    end

  elseif evName == "CONVOY_DESTROYED" and zone then
    local fromZ = extra.from and RD.Zones and RD.Zones[extra.from]
    local sideId = (fromZ and fromZ.owner) or zone.owner
    if sideId == coalition.side.BLUE or sideId == coalition.side.RED then
      local ch = RD.Radio.CONFIG.CHANNELS[sideId].GROUND
      RD.Radio.Say(sideId, "GROUND",
        string.format("%s, we lost a convoy en route to %s.", ch.name, cleanZoneLabel(extra.to or zone.name)),
        "CONV_LOST_" .. tostring(extra.to or zone.name), 45)
    end

  elseif evName == "UPGRADE_DESTROYED" and zone then
    local sideId = zone.owner
    if sideId == coalition.side.BLUE or sideId == coalition.side.RED then
      local ch = RD.Radio.CONFIG.CHANNELS[sideId].GROUND
      local targetLabel = extra.cityName and cleanZoneLabel(extra.cityName) or cleanZoneLabel(zone.name)
      RD.Radio.Say(sideId, "GROUND",
        string.format("%s, ground infrastructure hit at %s.", ch.name, targetLabel),
        "UPG_LOST_" .. tostring(targetLabel), 60)
    end
  end
end

function RD.Radio.Init()
  if RD.Radio._initialized then return end

  if not isHoundReady() then
    -- [RD] HoundTTS may load after the campaign hydration block. Do NOT mark
    -- initialized: retry periodically so radio comes up as soon as HoundTTS is ready.
    RD.Radio._retryCount = (RD.Radio._retryCount or 0) + 1
    if RD.Radio._retryCount == 1 then
      logWarn("HoundTTS not detected yet; RD.Radio will retry (silent until then).")
    end
    if RD.Radio._retryCount <= 60 and timer and timer.scheduleFunction then
      timer.scheduleFunction(function()
        RD.Radio.Init()
        return nil
      end, {}, timer.getTime() + 15)
    else
      logWarn("HoundTTS not detected in mission env; RD.Radio running in silent no-op mode.")
    end
    return
  end

  RD.Radio._initialized = true

  logInfo("RD.Radio initialized (HoundTTS active, provider=%s). AWACS=251.0 AM, GROUND=124.0 AM",
    tostring(RD.Radio.CONFIG.PROVIDER or HoundTTS.DEFAULT_PROVIDER))

  if RD.Radio.CONFIG.WELCOME_ON_SLOT and not RD.Radio._birthHandler and world and world.addEventHandler then
    RD.Radio._birthHandler = {
      onEvent = function(_, event)
        if not event or event.id ~= world.event.S_EVENT_BIRTH then return end
        local unit = event.initiator
        if not (unit and unit.getPlayerName) then return end
        local okName, playerName = pcall(unit.getPlayerName, unit)
        if not (okName and playerName and playerName ~= "") then return end
        local sideId = unit:getCoalition()
        if sideId ~= coalition.side.BLUE and sideId ~= coalition.side.RED then return end

        local ch = RD.Radio.CONFIG.CHANNELS[sideId] and RD.Radio.CONFIG.CHANNELS[sideId].AWACS
        if not ch then return end

        local delay = RD.Radio.CONFIG.WELCOME_DELAY_SEC or 6
        local cooldown = RD.Radio.CONFIG.WELCOME_COOLDOWN_SEC or 120
        timer.scheduleFunction(function()
          local msg = string.format("%s, welcome on station %s. AWACS on %s %s, ground reports on 124.0 AM.",
            ch.name, tostring(playerName), ch.freq, ch.mod)
          RD.Radio.Say(sideId, "AWACS", msg, "WELCOME_" .. tostring(playerName) .. "_" .. tostring(sideId), cooldown)
          return nil
        end, {}, timer.getTime() + delay)
      end,
    }
    world.addEventHandler(RD.Radio._birthHandler)
  end

  if RD.Radio.CONFIG.ANNOUNCE_ON_STARTUP then
    local delay = RD.Radio.CONFIG.STARTUP_DELAY_SEC or 15
    timer.scheduleFunction(function()
      RD.Radio.TestAWACS(coalition.side.BLUE)
      RD.Radio.TestGround(coalition.side.BLUE)
      timer.scheduleFunction(function()
        RD.Radio.TestAWACS(coalition.side.RED)
        RD.Radio.TestGround(coalition.side.RED)
        return nil
      end, {}, timer.getTime() + 4)
      return nil
    end, {}, timer.getTime() + delay)
  end
end
