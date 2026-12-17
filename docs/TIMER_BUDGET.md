# Timer Budget — RealismoDinamico 1.0

Every timer/scheduler registered by the campaign layer, MOOSE, and TIC is tracked here.
No per-zone, per-convoy, or per-formation campaign schedulers are permitted.

## Campaign Layer Timers
| Owner | Type | Interval | Purpose |
| --- | --- | --- | --- |
| `RD.Economy` | Global `TIMER` | `300 s` (5-minute heartbeat) | Economy income (+ loss compensation), Export Pool overflow/resupply wait, SAM/FOB/City upgrade purchasing, frontline attack selection, `RD.Missions` board generation/AI fallback, F10 map label refresh, and single debounced compact state save. |
| `RD.WebPoller` | Global `TIMER` | `5 s` (`lfs.attributes` guarded) | Skips file open & JSON decode whenever `RD_WebCommands.json` is empty (`<= 20 B`) or `modification` timestamp is unchanged. |
| `RD.AirbaseCongestion` | Global `TIMER` | `120 s` (rear swept every 5th cycle) | Checks runway/taxiway stalls; sweeps frontline/suspended airbases every `120 s` and rear idle airbases every `600 s`. |
| `RD.SupplyUnload` | One-shot `TIMER` | `CONFIG.SUPPLY_UNLOAD_HOLD_SEC` (`120 s`) | Holds arrived frontline 3D supply convoys on-site for 2 minutes before crediting delivery and despawning trucks. |
| `RD.SaveDebounce` | One-shot `TIMER` | `1.5 s` (outside economy tick only) | Coalesces mid-tick event saves into a single compact JSON write. |
| `RD.AmbushTTL` | One-shot `TIMER` | `CONFIG.AMBUSH_TTL_SEC` (`1800 s`) | Cleans up helo-inserted roadside `IFT` ambush squad after 30 minutes. |

## MOOSE Timers
| Owner | Type | Interval | Purpose |
| --- | --- | --- | --- |
| `OPSZONE` (neutral only) | `TIMER` (`timerStatus`) | `120 s` (neutral) / **Stopped** on Blue & Red | Stopped on all Blue/Red zones (`syncOpsZoneTimer`); F10 base circles drawn directly without per-zone `world.searchObjects` scans. |
| `WAREHOUSE` / `LEGION` | `TIMER` / `SCHEDULER` | `StatusUpdate` (`15–30 s` frontline) | `AIRWING`s active on Airbases; ground `BRIGADE`s lazy-instantiated **only** for zones with `hop <= 1` and retired in rear (`hop >= 2`). |
| `CHIEF` (Blue & Red) | `TIMER` | MOOSE default (filtered `SET_GROUP`) | Filtered `SET_GROUP` excludes cargo convoys, IFTs, and TIC ground units from `INTEL` polling. |

## TIC (`TIC_v1_1_campaign.lua`) Timers
| Owner | Type | Interval | Purpose |
| --- | --- | --- | --- |
| `GLSCO_TRACKER` | Global `SCHEDULER` | `60 s` (+ immediate `BroadcastNow` on battle start) | `O(n^2)` LOS targeting within 2 NM across active combatants. |
| `GLSCO_MOVEMENT_TRACKER` | Per-leader `TIMER` | `6–10 s` | Leader course/arrival tracking; stops when leader arrives, dies, or `RemoveFormation` is called. |
| `GLSCO_COMBATANT.Decloak` | One-shot `TIMER` | `CONFIG.TIC_DECLOAK_SEC` (`10 s`) | Re-cloaks Stormtrooper combatants after brief real-weapon exchange window so battles pace over ~15–20 minutes. |
| `GLSCO_SPOTTER` | Per-CAS-flight `TIMER` | `12 s` (auto-stops when flight despawns) | Temporarily decloaks enemy TIC combatants in LOS (within 3 NM) for AI/player CAS flights. |
| `GLSCO_SCHEDULER` | **0** strength-poll timers | — | Per-waypoint `strength=` 15 s polling replaced by event-driven `WatchStrength` (Patch c); retreat timer removed. |
