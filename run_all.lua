-- run_all.lua — Portable Mission Editor loader for RealismoDinamico 1.0
-- Add this file ONCE in Mission Editor (TRIGGER START -> DO SCRIPT FILE) after Moose.lua.
-- Works automatically on Dev PC (Saved Games\DCS) and Dedicated Server (Saved Games\DCS.server).
-- Requires io/lfs/os desanitized if using JSON persistence (see README.md).

local BASE_DIR = (lfs and lfs.writedir) and (lfs.writedir() .. [[Missions\RealismoDinamico\]])
                 or [[Missions\RealismoDinamico\]]

local SCRIPTS = {
  "TIC_v1_1_campaign.lua",
  "RD_JSON.lua",
  "RD_Campaign.lua",
  "RD_Missions.lua",
  "RD_CTLD.lua",
  "RD_Radio.lua",
}

for _, filename in ipairs(SCRIPTS) do
  local fullpath = BASE_DIR .. filename
  env.info("[CAMPAIGN] Loading " .. fullpath)
  dofile(fullpath)
end

-- Load AIEN (ground AI suppression, reactions, initiative & Main artillery fire missions) 5s after mission start
if timer and timer.scheduleFunction then
  timer.scheduleFunction(function()
    if RD and RD._AIENLoaded then return end
    local aienPath = BASE_DIR .. "AIEN.lua"
    env.info("[CAMPAIGN] Loading " .. aienPath)
    local ok, err = pcall(dofile, aienPath)
    if ok then
      if RD then RD._AIENLoaded = true end
      env.info("[CAMPAIGN] AIEN.lua loaded successfully.")
    else
      env.error("[CAMPAIGN] Failed to load AIEN.lua: " .. tostring(err))
    end
  end, {}, timer.getTime() + 5)
end

env.info("[CAMPAIGN] run_all.lua finished loading all scripts.")
