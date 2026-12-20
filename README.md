# RealismoDinamico 1.0 (`RDDCS`) — Dynamic Frontline Campaign for DCS World

An event-driven, persistent dynamic campaign for **DCS World (Caucasus)** built on **MOOSE**, **Troops in Contact (`TIC_v1_1_campaign.lua`)**, and **AIEN v1.5**, featuring Squad-style mechanized **RAAS** ground battles with a zero-sum finite ticket pool, realistic per-coalition SAM threat routing, Client-safe parked squadron statics, coalition-scoped Fog-of-War F10 indicators, and a live **TacMap C4ISR** web dashboard.

---

## Key Features

### 1. Squad-Style Mechanized RAAS Combat (Zero-Sum Finite Tickets)
- **Terrain-Aware 6-Node Chains:** Each frontline assault builds a 6-node chain (`DEF MAIN` → 4 intermediate nodes → `ATK MAIN`) scored by slope, road proximity, water avoidance, and urban density.
- **Dual Mechanized Squads + Artillery:** Both sides deploy `ATTACK` and `DEFEND` mechanized `IFV + IFT` squads that advance, dismount infantry to capture/fight, re-embark, and are backed by Main-base **AIEN** artillery batteries (`B/R // ARTY`) plus automated `CAS` dispatch.
- **Zero-Sum Finite Ticket Pool (`400` total — `200` BLUE vs `200` RED):** Designed for **1.5–2.5 hour** battles where `BLUE + RED = 400` at all times:
  - Destroyed IFV: **10 tickets** (`15` if infantry embarked) transferred loser → killer.
  - Destroyed IFT squad: **5 tickets** transferred loser → killer.
  - Node capture: **5 tickets** (neutral) / **15 tickets** (enemy) transferred.
  - Territory bleed: **0.5 tickets/min** per intermediate node advantage.
  - Victory on enemy **Main capture** or reducing enemy tickets to **0**.

### 2. Economy v3, Logistics & Graceful 3-Hour Restart
- **20k / 60k Scale (`SAVE_VERSION = 3`):** 5-minute economy heartbeat (`800/tick` base, `2,000/tick` city, `20,000` max base supply, `60,000` Export Pool), helicopter-only logistics (`HELOTRANSPORT`, `3,500` batch), `10,000` main assault cost, 3 unified zone upgrades (`3,000 / 4,500 / 6,000`), and anti-snowball loss compensation.
- **Integrated Air Defense (SAMs):** Tiered `SSAM / MSAM / LSAM` (`2,500 / 5,000 / 10,000`) with supply-driven `SAM_REPAIR`.
- **Graceful 3-Hour Session Drain (`Flag 9999`):** Broadcasts warnings (`15 min`, `5 min`), stops new battles at `3 h`, waits for active RAAS fights to conclude, saves JSON (`scheduled_3h_restart`), and triggers User Flag `9999 = 1` for Mission Editor `LOAD MISSION`.

### 3. Air Operations, Realistic SAM Navmesh & Parked Statics
- **11 Caucasus Airbases:** Per-airbase squadron allocations (`AIRBASE_SQUADRONS`) with automatic coalition template swap on capture, launch staggering (`45 s`), concurrent sortie caps (`3`), and runway congestion protection.
- **Per-Coalition SAM Navmesh:**
  - **BLUE:** NASAMS (`15 km`) / MIM-23 Hawk (`45 km`) / MIM-104 Patriot (`75 km`).
  - **RED:** SA-6 Kub (`21 km`) / SA-11 Buk (`49 km`) / S-300PS (`72 km`).
  - Feeds `RD.IsCoordUnderEnemySAM()` and `RD.FindSafePath()` so non-SEAD sorties avoid lethal WEZs until SEAD clears them.
- **Visible Parked Squadron Statics:** Populates outer apron spots (up to `8/base`, excluding all `Client`/`Player` parking IDs & `45 m` buffers and reserving `4` runway-adjacent spots for AI hot launches). Syncs live with `AIRWING` launch/return and deducts real squadron stock if destroyed on the tarmac.

### 4. Unified Player-Priority Mission Board (`RD_Missions.lua`)
- Generates `CAP`, `SEAD`, `STRIKE`, `CAS`, and `RESUPPLY` missions (`10` max/side).
- **10-Minute Player Priority:** Players accept via F10 radio menu or F10 map markers (`list`, `accept:<id>`, `join:<id>`, `abort`) and earn supply rewards (`+2,500` to `+4,500`). Unclaimed missions fall back to AI after 10 min (max `2` AI dispatches/tick/side, paying supply sortie costs with `0` free reward).

### 5. Fog-of-War Player F10 Overlay & TacMap C4ISR (`web/`)
- **Coalition-Scoped Player F10 Overlay:** Strictly per-coalition (zero enemy intel leaked):
  - Friendly base status rings (no text clutter): **Red** (under attack), **Amber** (low supply / damaged SAM / repairing), **Green** (building/upgrading).
  - Dashed live logistics flow lines (`Origin → Destination`) for friendly transfers.
  - Fog-of-War RAAS chains (own Main + tickets, own captured nodes, active `CONFLICT`; enemy Main hidden).
- **F10 Debug Master Toggle:** `Campaign Debug → Toggle F10 Debug Drawings (ON/OFF)` instantly clears/restores all debug overlays.
- **Live TacMap (`web/server.py`):** Zero-dependency Python HTTP server with Caucasus vector terrain/roads, live SAM rings, RAAS ticket cards, and two-way command bridge.

### 6. Live Radio (`RD_Radio.lua`), AI Ground Commander & GCI/AWACS (`SkyEye`)
- **SkyEye (`dharmab/skyeye`) — Interactive Voice GCI/AWACS:** Two-way SRS voice GCI/AWACS (`PICTURE`, `BOGEY DOPE`, `DECLARE`, `VECTOR`, etc.). Active for **BLUE** only under callsign **Focus** on **251.0 AM** and **30.0 FM**.
- **HoundTTS (`RD_Radio.lua`, `provider=piper`) — Automated Campaign & AI Radio:**
  - **AWACS (`251.0 AM`, BLUE=`Overlord`, RED=`Magic`):** Slot welcome, TIC assault/capture/repel alerts, and SAM destroyed/suppressed callouts.
  - **GROUND (`124.0 AM`, BLUE=`Axeman`, RED=`Uzi`):** Staging/resupply convoy departures, convoy arrivals/losses, base infrastructure hits, and live AI Commander replies (`radio_say`).
- **Two-Way AI Ground & Logistics Commander (`tools/voice_bridge.py` + `tools/srs_capture.py`):**
  - Connects to SRS (`127.0.0.1:5002`, External AWACS Mode) on **124.0 AM**, decodes pilot Opus audio via SRS `opus.dll` (`16 kHz` mono), transcribes via `whisper-server.exe` (`ggml-small.en.bin`), and queries local **Gemma 4 E4B** (`127.0.0.1:10100/inference/v1/chat/completions`, `reasoning_effort=none`) with live campaign state and tool calling (`launch_cap`, `repair_sam`, `transfer_supply`, `set_base_mode`).
  - Writes actions + `radio_say` as one-shot JSON files in `RealismoDinamico_Commands.d/` for `RD_Campaign.lua` → `RD.Radio.Say()` → HoundTTS on **124.0 AM**.
  - Launch on server: `powershell -ExecutionPolicy Bypass -File .\tools\start_voice_stack.ps1` (or `-Both` for BLUE + RED).

---

## Repository Structure

```text
<Saved Games>\DCS*\Missions\RealismoDinamico\
├── RealismoDinamico1.0.miz     # Caucasus mission (embeds portable run_all.lua)
├── run_all.lua                 # Portable loader using lfs.writedir()
├── RD_Campaign.lua             # Core campaign, economy, RAAS, Navmesh, parked statics & FoW overlay
├── RD_Missions.lua             # Unified player/AI mission board & F10/marker interface
├── RD_CTLD.lua                 # MOOSE Ops.CTLD player helicopter logistics & deployment
├── RD_Radio.lua                # HoundTTS / SRS live radio (251.0 AM AWACS, 124.0 AM Ground)
├── RD_JSON.lua                 # Zero-dependency Lua 5.1 JSON encoder/decoder
├── TIC_v1_1_campaign.lua       # Patched Troops in Contact v1.1
├── AIEN.lua                    # Ground AI suppression, reactions & artillery v1.5
├── web/                        # TacMap C4ISR server (server.py) & UI (static/index.html)
├── sim2d/                      # 2D Caucasus map data & tactical sandbox
├── tests/                      # Lua unit tests (test_json.lua)
├── tools/                      # Voice stack (voice_bridge.py, srs_capture.py, start_voice_stack.ps1), log_report.py & economy_sim.py
└── docs/                       # TIMER_BUDGET.md, TIC_PATCHES.md, WORKSTREAMS.md
```

---

## Quick Start (Dev PC & Dedicated Server)

### 1. Prerequisites
- **DCS World** or **DCS Dedicated Server** (Caucasus).
- Desanitize `io`, `lfs`, and `os` in `<DCS Install>\Scripts\MissionScripting.lua` to enable JSON campaign persistence.
  > [!WARNING]
  > Desanitizing `MissionScripting.lua` grants file-system access to all missions loaded by that DCS instance. Only run trusted missions.

### 2. Install on Dedicated Server (`main` — Stable)
Clone the stable `main` branch directly into your DCS `Saved Games` Missions folder:
```powershell
cd "$env:USERPROFILE\Saved Games\DCS.server\Missions"
git clone -b main https://github.com/LEUXIS/RDDCS.git RealismoDinamico
```
Load `RealismoDinamico\RealismoDinamico1.0.miz` in the server mission list. Campaign saves live outside the repo in `<Saved Games>\DCS.server\Missions\Saves\`, so updates never overwrite campaign progress:
```powershell
cd "$env:USERPROFILE\Saved Games\DCS.server\Missions\RealismoDinamico"
git pull origin main
```
### 3. Run the Live TacMap Dashboard (Optional)
```powershell
python web/server.py --port 8080
```
Auto-detects `<Saved Games>\DCS*` (or override via `DCS_SAVED_GAMES` env var). Open `http://localhost:8080`.

### 4. Development Workflow & Tests
- Work on **`develop`**, test locally, then merge `develop → main` and tag releases (`v1.x.x`).
- Verify syntax and JSON tests before committing:
```powershell
luac -p RD_Campaign.lua
luac -p RD_Missions.lua
luac -p run_all.lua
lua tests/test_json.lua
```

---

## Documentation
- [docs/TIMER_BUDGET.md](docs/TIMER_BUDGET.md) — Complete timer/scheduler inventory.
- [docs/TIC_PATCHES.md](docs/TIC_PATCHES.md) — Patched TIC v1.1 notes.
- [docs/WORKSTREAMS.md](docs/WORKSTREAMS.md) — Engineering workstreams & architecture notes.

---

## Frameworks, Modules & Inspirations
- **[MOOSE Framework](https://github.com/FlightControl-Master/MOOSE):** Core DCS scripting foundation (`CHIEF`, `STRATEGO`, `OPSZONE`, `AIRWING`, `BRIGADE`, `Ops.CTLD`, `AUFTRAG`, `NAVMESH`).
- **Fowl Engine:** Foundational dynamic frontline/campaign design reference.
- **BSC (BSC Servers / Vector Strike):** Tactical frontline & C4ISR UI/UX inspiration.
- **TIC (`TIC_v1_1_campaign.lua`):** Patched Troops in Contact ground engagement framework.
- **AIEN v1.5 (`AIEN.lua`):** Ground AI suppression, reactions, initiative, and artillery fire missions.
- **[HoundTTS](https://github.com/uriba107/HoundTTS):** Native C++ TTS-to-SRS radio transmission integration (`RD_Radio.lua`).
- **[SkyEye](https://github.com/dharmab/skyeye):** Self-hosted interactive voice GCI/AWACS bot over SRS + Tacview (currently active on the server for **BLUE** under callsign **Focus** on `251.0 AM` and `30.0 FM`).
