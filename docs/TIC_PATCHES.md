# TIC Patches (`TIC_v1_1_campaign.lua`)

All modifications to `TIC_v1.1.lua` are marked `-- CAMPAIGN PATCH` in `TIC_v1_1_campaign.lua`.

## Patch List

1. **Patch (a) — `GLSCO_FORMATION:AddCombatant`**
   - Stores `combatant.formation = self` after inserting into `self.combatants`.
   - Enables O(1) lookup from combatant death back to its owning formation.

2. **Patch (b) — `GLSCO_COMBATANT:New` (`fsm:OnEnterDead`) & `GLSCO_FORMATION:WatchStrength` / `NotifyDeath`**
   - Calls `combatant.formation:NotifyDeath()` inside `fsm:OnEnterDead`.
   - `WatchStrength(threshold, cb)` registers a one-shot callback `{t = threshold, cb = cb, fired = false}`.
   - `NotifyDeath()` evaluates `self:GetPercentAlive()` on each death and fires matching watchers once (`w.fired = true`).

3. **Patch (c) — `GLSCO_SCHEDULER:schedule`**
   - Replaces the 15-second `doActionIfLosses` polling schedule for `strength=` waypoints with `formation:WatchStrength(strength, function() GLSCO_SCHEDULER.doAction(scheduler, formation, num, stamp) end)`.
   - Eliminates all per-waypoint strength polling timers while preserving existing `strength=` / `direct` waypoint syntax.

4. **Patch (d) — `GLSCO_BATTLEFIELD:RegisterRuntimeFormation(name, groups, hdg, leaderIndex)`**
   - Idempotent per formation `name`.
   - Disjoins each runtime-spawned group via `GLSCO_SPAWN.DisjoinGroupAndSpawn(group)`, creates `GLSCO_COMBATANT:New`, adds to formation, marks `leaderIndex` via `SetAsLeader()`, calls `InitRoute(points)` using `getGroupWithLongestRoute(groups)`, registers with battlefield/scheduler/tracker, and if `self.active` immediately activates and schedules the formation.
   - Takes explicit `hdg` to avoid the `routeGroup:GetUnit(1):GetTemplate().heading` nil-index risk (original line 4509).

5. **Patch (e) — `GLSCO_BATTLEFIELD:RemoveFormation(f)`**
   - Stops `f.leadTracker.timer` and erases its `LEAD` map mark.
   - Calls `f:Erase()` and `f:Destroy()`.
   - Removes `f` from `self.formations`, `self.scheduler.formations`, and prunes `f`'s combatants from `self.tracker.blue` / `self.tracker.red` so long-running campaigns have zero formation/schedule/tracker leaks.
