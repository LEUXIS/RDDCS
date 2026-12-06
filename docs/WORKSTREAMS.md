# RealismoDinamico 1.0 — Workstream Specifications (WS1–WS5)

This document defines the symptoms, root-cause investigation targets, functional requirements, acceptance criteria, and required deliverables for Workstreams 1 through 5. All workstreams follow the wave plan and function ownership matrix in [docs/BOARD.md](BOARD.md) and the workflow rules in [AGENTS.md](../AGENTS.md).

---

## Global Campaign Deliverables

Every workstream (and the overall campaign overhaul) must produce these four deliverables:

1. **Root-Cause Report (Before Edits):** Evidence-backed diagnosis referencing exact line numbers in `RD_Campaign.lua` / `RD_Missions.lua` and verified signatures/events from the bundled `Moose.lua` before any Lua edits are merged.
2. **Workstream-Grouped Patches + Changelog & Verification Logs:** Clean, isolated branch commits scoped strictly to owned functions, accompanied by a concise changelog and verification output (unit tests, simulations, and `tools/log_report.py` summaries).
3. **In-Sim Test Checklist:** Reproducible DCS World flight-test steps per workstream with expected `dcs.log` `[RD]` telemetry and visual/gameplay confirmations.
4. **Residual Risks & Unverified MOOSE APIs:** Explicit list of any remaining edge cases, DCS engine limitations, or MOOSE methods/callbacks whose runtime behavior requires in-sim confirmation.

---

## WS1 — AI Mission Lifecycle

- **Wave / Branch:** Wave 1 — `ws1/ai-mission-lifecycle`
- **Owned Files & Functions:** `RD_Missions.lua`:
  - `M.IsMissionStillValid` (L167–188)
  - `M.CompleteMission` (L221–246)
  - `dispatchAIFallback` (L247–305)
  - `M.ProcessBoardTick` (L306–345)
  - `M.OnCampaignEvent` (L515–561)
  - `M.StartEvents` & player death/leave/crash handlers (L562–590)
  - `M.Serialize` / `M.Restore` (L630–680)

### Symptoms
- Destroying an AI flight can erroneously trigger mission completion and pay out supply rewards.
- `AUFTRAG` completion callbacks are not cleanly distinguished between success, failure, and cancellation, leaving stale board slots or leaked `AUFTRAG` tasks.
- Invalid or expired missions still grant rewards, and non-participant TIC events trigger unintended mission payouts.
- AI fallback missions pay out excessive or free supply without accounting for sortie costs.
- `QUEUED` missions can hang indefinitely or hammer the same target without cooldown.
- Player death, crash, or slot leave can leave claimed missions locked instead of reopening them.
- `HeartbeatTicks` and `expiresAtTick` do not survive save/restore cleanly.

### Requirements
1. **Verify `AUFTRAG` Callbacks in `Moose.lua`:** Confirm exact names and signatures for `OnAfterSuccess`, `OnAfterFailure`, `OnAfterDone`, `OnAfterCancelled` (or equivalent FSM events) in the bundled `Moose.lua` before wiring handlers.
2. **Direct Target Death Verification:** Verify the mission target is actually destroyed/neutralized before marking a mission completed; never treat an AI flight's death or generic `Done` transition as mission success.
3. **Cancel `AUFTRAG` on `FAILED` / Invalid:** When a mission transitions to `FAILED` or fails `M.IsMissionStillValid`, explicitly cancel the bound `AUFTRAG` and release the board slot and per-side/type caps within 1 tick.
4. **CAS / CAP Duration Limits:** Enforce explicit duration limits on CAS and CAP `AUFTRAG` assignments so flights do not loiter indefinitely until fuel exhaustion.
5. **`QUEUED` Timeout + Per-Target Retry/Cooldown:** Expire `QUEUED` missions that cannot be dispatched within a bounded timeout and apply a per-target retry cooldown before regenerating the same mission.
6. **Reward Integrity:**
   - Remove all supply/score rewards when a mission ends as invalid/expired.
   - Remove non-participant TIC rewards (only award when a player or valid mission participant actually contributed).
   - Stop or significantly reduce AI supply payout and deduct an appropriate sortie cost when AI fallback launches.
7. **Player Death / Leave / Crash Reopen:** Listen for player death, crash, and unit/slot leave events; cleanly unclaim and reopen the mission on the board (with structured `[RD]` log).
8. **Persistence Consistency:** Serialize and restore `HeartbeatTicks` and `expiresAtTick` in `M.Serialize` / `M.Restore` so mission expirations remain accurate across restarts.
9. **Structured Logging:** Emit `env.info("[RD] ...")` on every dispatch, completion, failure, cancellation, and reopen with `missionId`, `state`, and `reason`.

### Acceptance Criteria
- Shooting down an AI mission flight never pays out a reward and transitions the mission to `FAILED` / reopened cleanly.
- `OnAfterSuccess` / `OnAfterFailure` (or verified equivalents) are confirmed in bundled `Moose.lua`.
- Target death is verified directly against live DCS/MOOSE units/groups.
- Cancelled or failed `AUFTRAG` frees its board slot and active cap within 1 heartbeat tick.
- CAS/CAP missions have bounded duration; `QUEUED` missions time out and respect per-target retry cooldown.
- Player death/crash/leave reopens claimed missions without orphan state.
- Save/restore preserves `HeartbeatTicks` and `expiresAtTick` accurately.

---

## WS2 — SEAD/Strike Effectiveness & Threat Routing

- **Wave / Branch:** Wave 2 — `ws2/sead-threat-routing` (starts only after Gate 1 `PASSED` & Wave 1 merged)
- **Owned Files & Functions:**
  - `RD_Campaign.lua`: `RD.DeployZoneSAM` (L876–902), SEAD payload verification in `RD.HandOverZone` (~L1175)
  - `RD_Missions.lua`: `M.GenerateFromCampaignState` (L189–220, specifically STRIKE generation ~L201), corridor threat / ROE / ROT / altitude logic in `dispatchAIFallback` (L247–305)

### Symptoms
- AI SEAD flights fly toward SAM sites without launching Anti-Radiation Missiles (ARMs).
- Strike flights fly directly over active enemy SAM umbrellas and get shot down.
- `STRIKE` missions are generated even when enemy SAMs protecting the target zone are still alive.
- `BAI` missions fail to target active convoy groups reliably.

### Requirements
1. **Diagnose ARMs Not Launching:**
   - Inspect SAM alarm state, ROE, and radar emission state in `RD.DeployZoneSAM` (L876–902).
   - Verify SEAD squadron/template payloads (~L1175) actually carry compatible ARMs and are configured for SEAD tasking.
   - Verify `AUFTRAG` ROE, ROT (Reaction to Threat), engage distance/range, and ingress/attack altitude.
   - Add diagnostic tick logging for `AI_ACTIVE` flights (position, altitude, fuel, target distance, auftrag state, weapon/ARM launch telemetry).
2. **Explicit ROE / ROT / Altitude per Mission Type:** Configure explicit, verified ROE, ROT, and operating altitudes for each mission type (`SEAD`, `STRIKE`, `CAS`, `CAP`, `BAI`, `RESUPPLY`, etc.).
3. **Corridor SAM Threat Logic:** Evaluate enemy SAM zones along the ingress corridor from launch airbase to target:
   - If an uncleared SAM threat blocks the corridor, prioritize dispatching `SEAD` against the nearest threat first, or route strike/support flights around the threat ring.
4. **Fix `STRIKE` Generation (L201):** Gate `STRIKE` mission generation so a target zone's SAM defenses must be cleared (or suppressed) before `STRIKE` is offered/dispatched.
5. **Fix `BAI` Targeting:** Ensure `BAI` missions bind directly to the active convoy `GROUP` rather than a stale coordinate or static zone center.

### Acceptance Criteria
- Root cause of AI SEAD not firing ARMs is documented with evidence and fixed.
- Explicit ROE, ROT, and altitude settings are applied per mission type using verified MOOSE APIs.
- Corridor threat logic dispatches SEAD against blocking SAMs first or routes strikes around uncleared SAM zones.
- `STRIKE` missions are not generated for zones with active SAMs.
- `BAI` missions track and engage the convoy group.
- In-sim test confirms AI SEAD launches ARMs against an emitting SAM and strikes avoid uncleared SAM zones.

---

## WS3 — Airbase Congestion

- **Wave / Branch:** Wave 1 — `ws3/airbase-congestion`
- **Owned Files & Functions:**
  - `RD_Campaign.lua`: `RD.RegisterZone` (L568–630), `RD.HandOverZone` (L1074–1237), plus a new taxi/parked-blocked alert helper.

### Symptoms
- Multiple AI flights spawn simultaneously at the same airbase, causing taxiway gridlock and stuck aircraft.
- Warehouses or `AIRWING:New` bindings (L570–575 & L1149) can attach to a neighbouring airbase instead of the intended zone airbase.
- Blocked taxiways go undetected in logs, silently stalling air operations.

### Requirements
1. **Verify MOOSE `AIRWING` / `SQUADRON` Caps:** Check bundled `Moose.lua` for supported takeoff mode, despawn-on-stuck/landing, and concurrent sortie/flight cap APIs per `AIRWING` and `SQUADRON`.
2. **Cap & Stagger Concurrent Launches:** Enforce a per-airbase concurrent launch cap and stagger interval so flights do not flood the apron/taxiways simultaneously.
3. **Verify Warehouse & `AIRWING:New` Airbase Binding (L570–575 & L1149):** Ensure both initial registration (`RD.RegisterZone`) and post-capture handover (`RD.HandOverZone`) bind the warehouse static and `AIRWING:New` explicitly to the zone's intended airbase, never falling back to a neighbouring field.
4. **Taxi / Parked-Blocked Alert Helper:** Add a lightweight periodic check that logs a structured `[RD]` alert whenever more than `N` aircraft at an airbase remain taxiing/parked-blocked beyond a threshold duration.

### Acceptance Criteria
- Takeoff, despawn, and sortie cap methods are verified in bundled `Moose.lua`.
- Concurrent launches per airbase are capped and staggered.
- Warehouse and `AIRWING` bindings match the intended zone airbase on both startup and handover.
- Taxi/parked-blocked alert triggers cleanly in `dcs.log` when threshold `N` is exceeded.
- In-sim test completes 10+ consecutive sorties from an active airbase without taxiway deadlock.

---

## WS4 — Economy Pacing

- **Wave / Branch:** Wave 1 — `ws4/economy-pacing`
- **Owned Files & Functions:**
  - `RD_Campaign.lua`: `RD.SaveState` / `RD.LoadState` (L1243–1352, including `SAVE_VERSION` bump & migration), `RD.EconomyTick` (L1798–2032)
  - New simulation tool: `tools/economy_sim.py`

### Symptoms
- Zones accumulate supply and spend it in massive single-hour spikes rather than a steady operational tempo.
- `z.mode` (`Normal`, `Supply`, `Export`, `Override`) is not consistently respected for purchasing and defense selling.
- SAM deployments lack role/side caps, leading to SAM spam.
- Instant global supply pooling removes logistics vulnerability and convoy interdiction value.
- Upkeep, repair, airframe replacement, and sortie costs are missing or under-weighted.

### Requirements
1. **Respect `z.mode`:** Enforce `Normal`, `Supply`, `Export`, and `Override` zone modes for both purchasing decisions and excess defense selling.
2. **SAM Caps by Role & Side:** Cap active SAM sites per zone role and per coalition side.
3. **Per-Zone Single Build Queue + Cost-Proportional Build Time:** Replace instant/bulk purchases with a single active build queue per zone whose completion time scales proportionally with unit/package cost.
4. **Upkeep, Repair, Airframe & Sortie Costs:** Deduct recurring upkeep, battle-damage repair costs, lost airframe replacement costs, and sortie launch costs.
5. **Physical Supply Missions:** Replace instant global supply pooling with physical supply transfers/missions between connected zones (respecting `Export` -> `Supply`/`Normal` flow).
6. **Low-Supply State, Loss Compensation & Mild Random Variation:**
   - Enter an explicit `LOW_SUPPLY` state when reserves fall below threshold (throttling offensive purchases/sorties and logging state transitions).
   - Apply bounded loss compensation for the losing side to prevent runaway snowballs, plus mild random variation to avoid lockstep symmetry.
7. **Save Compatibility:** Bump `SAVE_VERSION` and implement backward-compatible migration from v1 saves in `RD.LoadState`.
8. **6-Hour Economy Simulation (`tools/economy_sim.py`):** Build a standalone Python 3 simulation comparing the old vs. new economy curves over 6 simulated hours (480 ticks at 45 s), demonstrating steady, spread-out purchasing with no single-hour spike.

### Acceptance Criteria
- Purchasing and defense selling strictly honor `z.mode` (`Normal` / `Supply` / `Export` / `Override`).
- SAM caps by role and side are enforced.
- Each zone processes one build queue item at a time with cost-proportional build time.
- Upkeep, repair, airframe, and sortie costs are active and logged.
- Physical supply missions replace instant global pool transfers.
- Low-supply transitions, loss compensation, and mild variation are implemented and logged.
- Old v1 saves migrate cleanly to the bumped `SAVE_VERSION`.
- 6-hour simulation (`tools/economy_sim.py`) outputs clear comparison metrics proving elimination of single-hour purchase spikes.

---

## WS5 — Reliability & Performance Audit

- **Wave / Branch:** Wave 3 — `ws5/reliability-perf-audit` (starts only after Gate 2 `PASSED` & Wave 2 merged)
- **Owned Files & Deliverables:**
  - Read-only audit across `RD_Campaign.lua` & `RD_Missions.lua` -> `docs/AUDIT_WS5.md` (severity-ranked: `CRITICAL`, `HIGH`, `MEDIUM`, `LOW`)
  - Targeted fixes for confirmed findings on `ws5/reliability-perf-audit`

### Audit Scope
1. **Silent Failures:** Unchecked `nil` returns or swallowed errors (e.g., `RD_Campaign.lua` ~L1160).
2. **Dead / Orphan Callbacks:** Callbacks referencing removed handlers, wrong event signatures, or stale closures (e.g., `RD_Campaign.lua` ~L1549).
3. **`RESUPPLY` Cargo Check:** Verify cargo delivery/unload checks cannot falsely succeed or stall.
4. **`MarkAdded` vs `MarkChange`:** Audit F10 map mark event handling for duplicate triggers or missed edits.
5. **`pcall` Coverage:** Ensure DCS API calls, JSON I/O, and MOOSE callbacks at crash-prone boundaries are wrapped in `pcall` with logged diagnostics.
6. **Timers & Scheduler Load:** Reconcile all active `SCHEDULER` / `timer.scheduleFunction` instances against `docs/TIMER_BUDGET.md` and check for leaked timers on handover/capture.
7. **Unbounded Tables:** Identify tables that grow without pruning across multi-hour sessions (history logs, unit maps, dead mission records, cooldown tables).
8. **`DEBUG`-Only Drawing:** Ensure all F10 debug drawings/shapes/text are strictly gated behind a `DEBUG` flag.
9. **All-Coalition `SET_GROUP` Chief Agents:** Verify `SET_GROUP` filters used by `CHIEF` / agents do not accidentally scan or mix opposing coalition groups.
10. **Save / Restore Consistency:** Audit all persisted fields across `RD_Campaign.lua` and `RD_Missions.lua` for round-trip fidelity and crash recovery.
11. **Per-Tick $O(n^2)$ Loops:** Flag nested per-tick scans over zones, groups, or missions and optimize hot paths.

### Acceptance Criteria
- `docs/AUDIT_WS5.md` covers all 11 audit categories, ranked by severity with exact file:line citations.
- Confirmed `CRITICAL` and `HIGH` findings (plus low-risk `MEDIUM` wins) are fixed with regression verification.
- `tools/log_report.py` on post-fix in-sim `dcs.log` reports zero Lua runtime errors and clean timer/event behavior.
