# Timer Budget — RealismoDinamico 1.0

Every timer/scheduler registered by the campaign layer, MOOSE, and TIC is tracked here.
No per-zone, per-convoy, or per-formation campaign schedulers are permitted.

## Campaign Layer Timers
| Owner | Type | Interval | Purpose |
| --- | --- | --- | --- |
| `RD.Economy` | Global `TIMER` | `300 s` (5-minute heartbeat) | Economy income (+ loss compensation), Export Pool overflow/resupply wait, SAM/FOB/City upgrade purchasing, frontline attack selection, `RD.Missions` board generation/AI fallback, F10 map label refresh, and piggybacked periodic save counter. |
| `RD.Frontline` | One-shot `TIMER` | `CONFIG.RETREAT_CLEANUP_SEC` (e.g. `120 s`) | Destroy & unregister retreating attacker TIC formation after defender wins. |

## MOOSE Timers
| Owner | Type | Interval | Purpose |
| --- | --- | --- | --- |
| `OPSZONE` (per zone) | `TIMER` (`timerStatus`) | `120 s` (frontline) / `300 s` (rear) | Zone unit scan & FSM evaluation (auto-capture vetoed via `OnBeforeCaptured`). |
| `WAREHOUSE` / `LEGION` | `TIMER` / `SCHEDULER` | `StatusUpdate` (`15–30 s` frontline, `60–120 s` rear) | Stock & mission queue processing. |
| `CHIEF` (Blue & Red) | `TIMER` | MOOSE default | Territory/DEFCON & CAP dispatch only (`AddStrategicZone` NOT used). |

## TIC (`TIC_v1_1_campaign.lua`) Timers
| Owner | Type | Interval | Purpose |
| --- | --- | --- | --- |
| `GLSCO_TRACKER` | Global `SCHEDULER` | `60 s` | `O(n^2)` LOS targeting within 2 NM across active combatants. |
| `GLSCO_MOVEMENT_TRACKER` | Per-leader `TIMER` | `6–10 s` | Leader course/arrival tracking; stops when leader dies or `RemoveFormation` is called. |
| `GLSCO_SCHEDULER` | **0** strength-poll timers | — | Per-waypoint `strength=` 15 s polling replaced by event-driven `WatchStrength` (Patch c). |
