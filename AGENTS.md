# RealismoDinamico 1.0 — Agent Workflow & Engineering Rules

This repository uses a wave-based, multi-agent workflow to maintain **RealismoDinamico 1.0** (`RealismoDinamico1.0.miz`). Every agent working in this repository must follow the rules below without exception.

---

## 1. Mission Script Load Order

In the DCS Mission Editor (`TRIGGER START`), scripts load in this exact order:

1. `Moose.lua` (bundled inside `RealismoDinamico1.0.miz`)
2. `TIC_v1_1_campaign.lua`
3. `RD_JSON.lua`
4. `RD_Campaign.lua`
5. `RD_Missions.lua`

Never introduce circular load-time dependencies or assume globals from a later script exist at parse time.

---

## 2. Role Separation

| Role | Responsibilities | Hard Restrictions |
| :--- | :--- | :--- |
| **Orchestrator** | Owns `docs/BOARD.md`, dispatches waves, tracks gates, performs branch merges onto `main`. | **Never writes or edits `.lua` files.** |
| **Worker** | Works on **one** assigned branch (`wsX/...`), produces a root-cause report before editing, implements changes strictly inside its owned files/functions listed in `docs/BOARD.md`, runs verification, and commits cleanly. | **Never edits files or functions outside its ownership** and never edits `docs/BOARD.md`. |
| **Read-Only Reviewer** | Reviews each worker branch against four mandatory gates: **(a) scope**, **(b) MOOSE API verification**, **(c) acceptance evidence**, and **(d) save-compatibility**. | **Read-only** — never edits code or merges branches. |

---

## 3. Evidence-First MOOSE API Rule

Before calling, overriding, or referencing **any** MOOSE class, method, property, or FSM event (`OnAfterSuccess`, `OnAfterFailure`, `AIRWING`, `SQUADRON`, `AUFTRAG`, `OPSZONE`, `CHIEF`, `SET_GROUP`, etc.):

1. **Grep the bundled `Moose.lua`** (inside `RealismoDinamico1.0.miz` or `MOOSE-develop/Moose Development/Moose`) to verify the exact method name, parameter list, and return values.
2. Cite the verified file/line or signature in your root-cause report and handoff summary.
3. Never guess or rely on memory for MOOSE method names or FSM callbacks. If a method cannot be confirmed in the bundled `Moose.lua`, list it under **Residual Risks & Unverified MOOSE APIs** and do not ship unverified calls.

---

## 4. Structured Logging Standard

All mission lifecycle, airbase, and economy state transitions must emit structured `env.info` lines so `tools/log_report.py` can parse `dcs.log` deterministically:

- **Prefix:** `[RD]` (keep existing `[CAMPAIGN]` / `[MISSIONS]` tags compatible where already used, and include `[RD]` on all new/updated instrumentation).
- **Mission Lifecycle Events:** Emit `env.info("[RD] ...")` at every **dispatch**, **completion**, **failure**, **cancellation**, and **reopen** with explicit `missionId=...`, `state=...`, and `reason=...` fields (plus `type=...` and `side=...` where available).
  - Example:
    ```lua
    env.info(string.format("[RD] MISSION event=DISPATCH missionId=%s type=%s state=%s reason=%s", tostring(m.id), tostring(m.type), tostring(m.state), tostring(reason)))
    ```
- **Diagnostic / Telemetry Events:**
  - `AI_ACTIVE` tick telemetry: `[RD] AI_ACTIVE missionId=... type=... state=...`
  - Airbase congestion alerts: `[RD] AIRBASE_ALERT base=... blockedCount=... reason=...`
  - Economy & supply transitions: `[RD] ECONOMY zone=... mode=... event=...`
- **Debug Visuals:** F10 map drawings and verbose debug spam must be gated behind `DEBUG` flags.

---

## 5. Save Compatibility Rule

Persistence saves JSON state via `RD.SaveState` / `RD.LoadState` (and `M.Serialize` / `M.Restore`).

- Whenever a persisted schema changes (new fields, renamed keys, changed semantics):
  1. **Bump `SAVE_VERSION`** in `RD_Campaign.lua`.
  2. **Implement an explicit migration path** in `RD.LoadState` so older saves (e.g., `version: 1`) upgrade cleanly without crashing or silently dropping zone state.
  3. Preserve the existing `.bak` fallback behavior for genuinely corrupt/unparseable files.
  4. Verify round-trip serialization/deserialization before requesting review.

---

## 6. Design Reference Principles (Pretense-Inspired, Clean-Room)

Campaign pacing, zone modes (`Normal` / `Supply` / `Export` / `Override`), physical supply lines, build queues, and threat-aware mission dispatch draw conceptual inspiration from dynamic DCS campaigns such as *Pretense*:

- **Principles only — zero code copying.** Never copy code, tables, or assets from Pretense or any third-party mission.
- Keep all systems event-driven, MOOSE-native, and aligned with `RD_Campaign.lua` + `TIC_v1_1_campaign.lua`.
- Favor bounded queues, physical logistics, and observable telemetry over opaque global magic pools.

---

## 7. Gate & Merge Protocol

1. **Sequential Wave Gating:** Never start Wave `N+1` until **Gate `N`** is marked `PASSED` in `docs/BOARD.md` (requires Read-Only Reviewer checks `a`–`d` and, for Lua waves, in-sim `dcs.log` verification via `tools/log_report.py`).
2. **Merge Order:** Follow the exact merge order defined in `docs/BOARD.md`:
   - Wave 0: `ws0/bootstrap` -> `main`
   - Wave 1: `ws1/ai-mission-lifecycle` -> `ws3/airbase-congestion` -> `ws4/economy-pacing` -> `main`
   - Wave 2: `ws2/sead-threat-routing` -> `main`
   - Wave 3: `ws5/reliability-perf-audit` -> `main`
3. **Conflict Resolution:** Resolve any merge conflicts strictly by **function ownership** in `docs/BOARD.md`. Never overwrite another workstream's owned region. If two workstreams genuinely require modifying the same function, stop and escalate to the Orchestrator/user with options.
4. **Clean Commits:** Keep commits scoped to the workstream branch with clear Conventional Commit messages (e.g., `fix(ws1): verify target death before mission payout`).
