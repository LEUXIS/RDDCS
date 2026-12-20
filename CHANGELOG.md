# Changelog — RealismoDinamico 1.0

## [2026-12-19] Auditoría técnica — correcciones P0–P3
### Bloqueantes
- **AIEN doble carga:** `.miz` ahora ejecuta solo `Moose.lua` embebido y `run_all.lua` de disco (sin `AIEN.lua` embebido ni `ResKey_Action_10`); `AIEN.lua` añade guard `RD._AIENLoaded` antes de `AIEN = {}` y marca el flag al finalizar la init.
- **CTLD suministros:** plantilla propia para `Supply Crate (+2000)` (`B/R // TIC!FORMATION#SGT`) distinta de `iftTpl`; antes MOOSE resolvía `Cargo_Troops` primero y spawneaba infantería sin sumar suministro (y cobraba 1000 en vez de 2000 al recogerla).
- **Helos / HandOverZone:** `missionHandle` expone `GetOpsGroups` y cancela/destruye el helo; `casHandle` expone `IsOver/IsPlanned/IsQueued/IsRequested/GetOpsGroups` y dispara `OnAfterSuccess/OnAfterFailed` para que RD_Missions cierre la misión CAS y libere su slot; re-tasking CAS limitado a 60 s; `STAGING_CONVOY_ACTIVE` solo al despegar/alejarse del spawn.
- **run_all.lua:** incluye `RD_Radio.lua` explícitamente.

### Alto impacto
- **Persistencia:** `supplyMissionsState` (con `etaTicks`) separado de `supplyMissions` (telemetría TacMap); `SAVE_VERSION = 4` con migración v3→v4.
- **HandOverZone:** detiene RAAS (`StopTICRAASBattle`/`ClearTICRAASMarks`), destruye `heloStagedGroups`, cancela convoyes con guard de método y limpia `airOpsSuspendedUntil` al capturar.
- **Radio/TACAN:** `OnAfterAssetSpawned` de soporte (AWACS/Tankers) ya no está anidado bajo `AIRBASE_PARKED_STATICS_ENABLED`; `RD.Radio.Init` solo marca `_initialized` con HoundTTS listo y reintenta cada 15 s.
- **Comandos web/voz:** buzón `RealismoDinamico_Commands.d/` con archivos inmutables y borrado tras procesar (elimina la carrera de `Commands.json`); `WebCmdTimer` con `pcall`; `ProcessWebCommands` aplica `samCostMult` y `SAM_SIDE_CAP`.
- **Build/RAAS:** `cityName` persistido en `activeBuild`/`buildQueue`; `routeGroupTo` recibe `isInfantry` también al cambiar de nodo y en el nudge anti-atasco.
- **RD_Missions:** umbrales RESUPPLY escala v2 (35% de MAX_SUPPLY, transferencia virtual 5%); `UnitPlayerName` limpia el slot anterior al cambiar de avión; `GroupMenus`/`SabotageCooldown` se liberan al perder la unidad; `AI_SORTIE_COST` se cobra solo tras asegurar el lanzamiento (cancela helo si no hay suministro); misiones `PLAYER_ASSIGNED` restauradas se reabren como `OPEN`.
- **TIC:** `DisableSchedules(coalition)` respeta la coalición; `RemoveFormation` cancela tareas del scheduler, limpia watchers y hace `UnHandleEvent(EVENTS.Dead)`; el tracker usa `combatant:IsAlive()` y conserva infantería embarcada.
- **Tools:** `srs_capture.py` señaliza `_stop` en error UDP y hace join de hilos al reconectar; `voice_bridge.py` convierte `amount` con fallback seguro.

### Fugas, rendimiento y limpieza
- Liberación de `activeMissions`, `AIRWING:Stop()` + cooldown al hundir portaaviones, destrucción de IFT de `LaunchLightAssault`, poda TTL de `_DeliveredConvoyGroups`, limpieza de `_TrackedFobUpgToZone/_TrackedCityUpg`, compactado de `RD.CTLD.Deployed`, y auto-expiración (300 s) de marcas F10 de artillería de AIEN.
- Overlay F10 con throttle (`PLAYER_F10_OVERLAY_REFRESH_SEC`), `UpdateMapLabels` sale antes si `DRAW_MAP_LABELS=false`, `DrawFrontlineLines` cachea `GetVec3()`.
- Portaaviones: `performance=100` y `BAI` en CAS. AIEN: tipos Currenthill (`CH_BMD4`, `CH_9M133`, `CH_DSHK_HMG_UKR`, `BTR-60`, `CHAP_Atlet`) en `tblThreatsRange` y `event_birth` copia `threatmin`/`artyWpnGuidance`.
- Eliminadas 6 claves CONFIG sin uso; clamp del menú debug corregido a 5000; `RequestSave` en la ruta RAAS de `LaunchTIC`; README sin embed de Obsidian.

## [2026-12-19]
### Voice & Radio Stack (`tools/` + `README.md`)
- **`tools/voice_bridge.py`:** Fixed Gemma 4 E4B empty replies by setting `reasoning_effort="none"` (with fallback), strengthened tool-calling prompt and military radio readbacks, and added `--srs` live capture mode + `--whisper-url` (`whisper-server.exe`) support.
- **`tools/srs_capture.py`:** Added zero-dependency SRS 2.x TCP/UDP External AWACS Mode capture client decoding 16 kHz mono Opus via SRS `opus.dll`.
- **`tools/start_voice_stack.ps1`:** Added unified launcher for SkyEye BLUE (`Focus`), SkyEye RED (`Wizard`), `whisper-server.exe` (`127.0.0.1:8178`), and `voice_bridge.py --srs` (`-Both` for BLUE + RED on `124.0 AM`).
- **`README.md`:** Updated Section 6 and Repository Structure with the live SRS + Whisper + Gemma 4 E4B + HoundTTS voice stack.

### Campaign & AI Fixes (`RD_Campaign.lua`)
- **RAAS Combat:** Doubled IFV vehicle count per RAAS wave in `spawnSideForce` by cloning template units on initialization.
- **Assault & Supply Helos:**
  - Applied `SetInvisible = true` to `ASSAULT_HELO` (after `FLIGHTGROUP:New`) and `SUPPLY_HELO` so SAMs do not engage them.
  - Exempted `ASSAULT_HELO` and `SUPPLY_HELO` from `stuckGroupsToDespawn`.
  - Fixed `ASSAULT_HELO` spawning on FARPs by spawning airborne (`SpawnFromVec3` at `40 m` AGL) instead of `SpawnAtAirbase(Hot)`, preventing helos from sitting idle on the FARP pad.
- **RED & BLUE Support Air:** Exempted `AWACS`, `TANKER`, and `TANEKER` groups from `stuckGroupsToDespawn` so they are no longer despawned on the ground while taxiing.
