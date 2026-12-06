# RealismoDinamico 1.0 — Event-Driven Frontline Campaign (MOOSE + TIC)

Event-driven dynamic frontline campaign layer for DCS World (`RealismoDinamico1.0.miz`), built on **MOOSE** and **Troops in Contact (`TIC_v1_1_campaign.lua`)**.

## Load Order in Mission Editor (`TRIGGER START`)

1. `Moose.lua` (already bundled in `RealismoDinamico1.0.miz`)
2. `TIC_v1_1_campaign.lua` (patched TIC v1.1; auto-initializes cleanly with 0 pre-placed `TIC` groups)
3. `RD_JSON.lua` (zero-dependency Lua 5.1 JSON encoder/decoder)
4. `RD_Campaign.lua` (campaign layer; auto-starts 3 s after mission start)
5. `RD_Missions.lua` (unified player mission board, F10/mark commands, helo sabotage & AI `AUFTRAG` fallback)

> [!WARNING]
> **Persistence (`io` / `lfs` / `os`):** JSON save/load requires `io`, `lfs`, and `os` to be desanitized in `<DCS Install>/Scripts/MissionScripting.lua` (and on any dedicated server). Desanitizing those modules gives **all** DCS missions file-system access—only run trusted missions. If `io` or `lfs` is nil, `RD_Campaign.lua` logs one warning and runs cleanly with persistence disabled.

## Frontline State Machine

- **Attacker:** `IDLE -> BUILD -> STAGING -> ASSAULT -> (WON -> HANDOVER) | (LOST -> RETREATING) -> COOLDOWN -> IDLE`
- **Target:** `IDLE -> THREATENED -> ASSAULT -> REPAIRING | CAPTURED`

1. One global economy heartbeat (`RD.CONFIG.HEARTBEAT_SEC = 45 s`) adds supply (`CITY` zones apply `CITY_INCOME_MULTIPLIER = 1.5`), advances `BUILD`/`REPAIRING`/`COOLDOWN`, updates frontline hop modes (`Normal` / `Supply` / `Export`) and rear throttling, and selects at most 1 attack per side per tick from `IDLE` frontline (`hop == 0`) zones.
2. `BUILD` produces 3 convoys sequentially (`BRIGADE:AddAssetToPlatoon` + `AUFTRAG:NewONGUARD(stagingCoord)` via `chief.commander:AddMission`).
3. Convoy arrival is tracked event-driven via `mission:OnAfterExecuting` (with `OnAfterFailed` safety). Once all 3 resolve, convoy groups are removed and `RD.LaunchTIC` spawns Blue & Red `TIC` formations from `B/R // TIC` templates.
4. `WatchStrength(0.35)` resolves the clash event-driven:
   - **Attacker wins:** target `OPSZONE` capture veto is lifted (`_allowCampaignCapture = true`), `HandOverZone` swaps the warehouse static (`warehouse-1` with new side's `country`) and `LEGION` (`AIRWING` or `BRIGADE`), and survivors stay as garrison.
   - **Defender wins:** if `WIPE_ON_DEFENDER_WIN = true`, target defense formation is wiped and target enters `REPAIRING`; attacker retreats and a one-shot timer (`RETREAT_CLEANUP_SEC`) calls `GLSCO.battle:RemoveFormation`.

## Persistence Schema (`version: 1`)

Saved atomically (`.tmp` → `os.remove` → `os.rename`) to `lfs.writedir() .. "Missions/Saves/RealismoDinamico_RealismoDinamico1_0.json"` on every state transition/capture, every `SAVE_EVERY_N_TICKS` heartbeats, and on `EVENTS.MissionEnd`. Corrupt/mismatched files are preserved as `.bak` and the campaign starts fresh.

```json
{
  "version": 1,
  "economyTime": 540,
  "zones": {
    "Kutaisi": {
      "owner": 2,
      "supply": 125.5,
      "state": "IDLE",
      "epoch": 3,
      "repairProgress": 0,
      "cooldownRemaining": 0,
      "stock": { "B // CAP": 6 }
    }
  }
}
```

In-flight attack states (`BUILD`, `STAGING`, `ASSAULT`, `RETREATING`) normalize to `COOLDOWN`, and `THREATENED` normalizes to `IDLE` on load.

## Documentation & Tests

- [docs/TIMER_BUDGET.md](docs/TIMER_BUDGET.md) — Complete timer/scheduler inventory.
- [docs/TIC_PATCHES.md](docs/TIC_PATCHES.md) — Documentation of `-- CAMPAIGN PATCH` (a)–(e) in `TIC_v1_1_campaign.lua`.
- `lua tests/test_json.lua` — Standalone Lua unit test for `RD_JSON.lua`.
