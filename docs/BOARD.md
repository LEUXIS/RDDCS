# RealismoDinamico 1.0 — Orchestration Board

> Orchestrator rules: Orchestrator does **not** write Lua. Each wave runs on isolated branches with non-overlapping function ownership. No wave starts until the previous gate is marked `PASSED`.

## Repository & Load Order
- **Repo:** `c:\Users\leuxi\Projectos\DCS\Moose\Projectos\RealismoDinamico`
- **Base Branch:** `main`
- **Load Order:** `Moose.lua` -> `TIC_v1_1_campaign.lua` -> `RD_JSON.lua` -> `RD_Campaign.lua` -> `RD_Missions.lua`

---

## Wave Plan & Function Ownership

### Wave 0 — Bootstrap & Tooling (Sequential, 1 Agent)
| Workstream | Agent | Branch | Owned Files / Functions (Line Ranges) | Dependencies | Acceptance Criteria | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **WS0** | `wave0-bootstrap` | `ws0/bootstrap` | `docs/WORKSTREAMS.md`, `AGENTS.md`, `tools/log_report.py` (**zero `.lua` edits**) | None | `docs/WORKSTREAMS.md` captures WS1–WS5; `AGENTS.md` defines rules/logging/save-compat; `tools/log_report.py` parses `[RD]` lines from sample `dcs.log` cleanly | `DONE` |

### Wave 1 — Core Fixes (Parallel, 3 Agents — Zero Function Overlap)
| Workstream | Agent | Branch | Owned Files / Functions (Line Ranges) | Dependencies | Acceptance Criteria | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **WS1** (AI Mission Lifecycle) | `ws1-lifecycle` | `ws1/ai-mission-lifecycle` | `RD_Missions.lua`: `M.IsMissionStillValid` (L167–188), `M.CompleteMission` (L221–246), `dispatchAIFallback` (L247–305), `M.ProcessBoardTick` (L306–345), `M.OnCampaignEvent` (L515–561), `M.StartEvents` & player death/leave/crash handlers (L562–590), `M.Serialize` / `M.Restore` (L630–680) | Gate 0 `PASSED` | Destroying AI flight never pays out; `OnAfterSuccess`/`OnAfterFailure` verified in `Moose.lua`; target death verified directly; cancelled/failed auftrag frees board slot & caps within 1 tick; CAS/CAP duration; QUEUED timeout + retry cooldown; player death/leave reopens mission; `HeartbeatTicks`/`expiresAtTick` restored | `REVIEW_PASSED` |
| **WS3** (Airbase Congestion) | `ws3-congestion` | `ws3/airbase-congestion` | `RD_Campaign.lua`: `RD.RegisterZone` (L568–630), `RD.HandOverZone` (L1074–1237), plus new taxi/parked-blocked alert helper | Gate 0 `PASSED` | Verified takeoff/despawn/sortie cap APIs in `Moose.lua`; concurrent launches per airbase capped & staggered; warehouse/AIRWING binds to intended airbase (never neighbouring field); alert when >N aircraft taxiing/parked-blocked; 10+ consecutive sorties without blocked taxiway | `REVIEW_PASSED` |
| **WS4** (Economy Pacing) | `ws4-economy` | `ws4/economy-pacing` | `RD_Campaign.lua`: `RD.SaveState` / `RD.LoadState` (L1243–1352, `SAVE_VERSION` bump & migration), `RD.EconomyTick` (L1798–2032); new `tools/economy_sim.py` | Gate 0 `PASSED` | Purchasing respects `z.mode` (`Export`/`Supply`/`Normal`); per-zone single build queue with cost-proportional build time; upkeep/repair/airframe/sortie costs; physical supply missions replace instant global pool; low-supply state + loss compensation + mild variation; 6-hour sim shows spread purchases with no single-hour spike | `REVIEW_PASSED` |

### Wave 2 — SEAD & Threat Routing (Sequential, 1 Agent)
| Workstream | Agent | Branch | Owned Files / Functions (Line Ranges) | Dependencies | Acceptance Criteria | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **WS2** (SEAD/Strike & Threat Routing) | `ws2-sead-routing` | `ws2/sead-threat-routing` | `RD_Campaign.lua`: `RD.DeployZoneSAM` (L876–902), SEAD payload check in `RD.HandOverZone` (~L1175); `RD_Missions.lua`: `M.GenerateFromCampaignState` (L189–220), corridor/ROE/ROT/altitude logic in `dispatchAIFallback` (L247–305) | Gate 1 `PASSED` & Wave 1 merged | Root cause of SEAD not firing identified & fixed; explicit ROE/ROT/altitudes per mission type; corridor threat logic dispatches SEAD vs nearest threat first or routes around; STRIKE generation requires SAMs cleared; BAI targets convoy group; in-sim AI SEAD launches ARMs at emitting SAM & strikes avoid uncleared SAM zones | `BLOCKED (Gate 1)` |

### Wave 3 — Reliability & Performance Audit (Sequential, 1 Agent)
| Workstream | Agent | Branch | Owned Files / Functions (Line Ranges) | Dependencies | Acceptance Criteria | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **WS5** (Reliability & Perf Audit) | `ws5-audit` | `ws5/reliability-perf-audit` | Read-only audit across `RD_Campaign.lua` & `RD_Missions.lua` -> `docs/AUDIT_WS5.md` (severity-ranked), then targeted fixes for confirmed findings | Gate 2 `PASSED` & Wave 2 merged | Severity-ranked findings report covering silent failures, dead callbacks, RESUPPLY cargo check, MarkAdded vs MarkChange, pcall, timers, unbounded tables, DEBUG drawing, SET_GROUP coalition scope, save/restore, O(n^2) loops; confirmed fixes verified | `BLOCKED (Gate 2)` |

---

## Merge Order & Conflict Policy
1. Wave 0: `ws0/bootstrap` -> `main`
2. Wave 1 (after Gate 1 `PASSED`): `ws1/ai-mission-lifecycle` -> `ws3/airbase-congestion` -> `ws4/economy-pacing` -> `main`
3. Wave 2 (after Gate 2 `PASSED`): `ws2/sead-threat-routing` -> `main`
4. Wave 3 (after Gate 3 `PASSED`): `ws5/reliability-perf-audit` -> `main`
- **Conflict rule:** Resolve strictly by function ownership above; never overwrite another workstream's region. Escalate to user with options if two agents require the same function.

---

## Gate Status

| Gate | Wave | Reviewer Checks (a: scope, b: MOOSE API, c: acceptance, d: save-compat) | In-Sim Test (`dcs.log` + `tools/log_report.py`) | Status |
| :--- | :--- | :--- | :--- | :--- |
| **Gate 0** | Wave 0 (`ws0/bootstrap`) | PASS (scope, no Lua, docs/CLI verified) | N/A (docs & tooling only, no Lua edits) | `PASSED` |
| **Gate 1** | Wave 1 (`ws1`, `ws3`, `ws4`) | **PASS** (all 4 checks passed across WS1 `2f835ae`, WS3 `b084032`, WS4 `5820746`) | Pending user flight & `dcs.log` | `AWAITING_IN_SIM_FLIGHT` |
| **Gate 2** | Wave 2 (`ws2`) | Pending | Pending user flight & `dcs.log` | `PENDING` |
| **Gate 3** | Wave 3 (`ws5`) | Pending | Pending user flight & `dcs.log` | `PENDING` |
