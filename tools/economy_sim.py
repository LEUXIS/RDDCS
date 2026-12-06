#!/usr/bin/env python3
"""6-hour economy pacing simulation comparing OLD (v1) vs NEW (WS4 v2) curves.

Simulates 360 minutes (72 five-minute heartbeat ticks) for BLUE and RED across a
representative RealismoDinamico Caucasus zone graph (Airbases, FOBs, FARPs, Cities
across hops 0=Normal, 1=Supply, 2+=Export).

Zero external dependencies (Python 3 stdlib only).

Usage:
    python tools/economy_sim.py
    python tools/economy_sim.py --seed 42
    python tools/economy_sim.py --json
"""

from __future__ import annotations

import argparse
import json
import math
import random
from dataclasses import dataclass, field
from typing import Dict, List, Optional, Tuple


# ---------------------------------------------------------------------------
# Shared campaign constants (mirroring RD_Campaign.lua RD.CONFIG)
# ---------------------------------------------------------------------------
HEARTBEAT_MIN = 5
TOTAL_HOURS = 6
TICKS_PER_HOUR = 60 // HEARTBEAT_MIN  # 12 ticks/hour
TOTAL_TICKS = TOTAL_HOURS * TICKS_PER_HOUR  # 72 ticks = 360 min

INITIAL_SUPPLY = 50.0
MAX_SUPPLY = 200.0
BASE_INCOME_PER_TICK = 6.0
CITY_INCOME_MULTIPLIER = 2.5

SAM_COSTS = {1: 25, 2: 50, 3: 100}
SAM_MAX_LEVEL = {"CITY": 1, "FARP": 2, "FOB": 2, "AIRBASE": 3}
FOB_UPGRADE_COST = 50
FOB_MAX_UPGRADE = 3
OLD_CITY_UPGRADE_COST = 400
CITY_MAX_UPGRADES = 2
CITY_UPGRADE_COOLDOWN_TICKS = 3
EXPORT_POOL_MAX = 500.0

# WS4 constants (mirroring RD_Campaign.lua WS4 block)
SAM_MODE_MAX_LEVEL = {"Normal": 3, "Supply": 2, "Export": 0, "Override": 3}
SAM_SIDE_CAP = {1: 8, 2: 5, 3: 2}
FOB_MODE_MAX_UPGRADE = {"Normal": 3, "Supply": 2, "Export": 0, "Override": 3}
WS4_CITY_UPGRADE_COST = 160
BUILD_TICKS_PER_COST = 0.04
BUILD_MIN_TICKS = 1
BUILD_MAX_TICKS = 16
UPKEEP_SAM_PER_LEVEL = {1: 1.0, 2: 2.0, 3: 3.5}
UPKEEP_FOB_UPG_PER_LVL = 0.8
UPKEEP_CITY_UPG_PER_SLOT = 1.2
UPKEEP_AIRBASE_BASE = 2.0
REPAIR_SUPPLY_PER_TICK = 5.0
AIRFRAME_REPLACE_COST = 15.0
DEFAULT_SORTIE_COST = 8.0
LOW_SUPPLY_ENTER = 25.0
LOW_SUPPLY_EXIT = 45.0
INCOME_JITTER_PCT = 0.12
SUPPLY_MISSION_BATCH = 35.0
SUPPLY_EXPORT_RESERVE = 20.0
SUPPLY_MISSION_MIN_RESERVE = 40.0
SUPPLY_MAX_ACTIVE_PER_SIDE = 6


@dataclass
class ActiveBuild:
    kind: str  # "SAM", "FOB_UPG", "CITY_UPG"
    level: int
    cost: float
    ticks_remaining: int


@dataclass
class SupplyMission:
    src: str
    dst: str
    side: str
    amount: float
    eta_ticks: int


@dataclass
class Zone:
    name: str
    kind: str  # AIRBASE, FOB, FARP, CITY
    owner: str  # BLUE, RED
    hop: int
    mode: str  # Normal, Supply, Export
    neighbors: List[str] = field(default_factory=list)
    supply: float = INITIAL_SUPPLY
    sam_level: int = 0
    fob_upgrade: int = 0
    city_upgrades: int = 0
    low_supply: bool = False
    active_build: Optional[ActiveBuild] = None
    frontline_attacker: bool = False


def build_caucasus_graph(side: str) -> List[Zone]:
    """Create a representative 21-zone territory graph for one coalition side."""
    zones: List[Zone] = [
        # Hop 0 (Normal / Frontline): 2 FOBs, 1 FARP, 1 Airbase, 2 Cities
        Zone(f"{side}_FOB_1", "FOB", side, 0, "Normal", [f"{side}_CITY_1", f"{side}_AB_1"], frontline_attacker=True),
        Zone(f"{side}_FOB_2", "FOB", side, 0, "Normal", [f"{side}_CITY_2", f"{side}_FARP_1"], frontline_attacker=True),
        Zone(f"{side}_FARP_1", "FARP", side, 0, "Normal", [f"{side}_FOB_2", f"{side}_AB_2"]),
        Zone(f"{side}_AB_1", "AIRBASE", side, 0, "Normal", [f"{side}_FOB_1", f"{side}_CITY_3"]),
        Zone(f"{side}_CITY_1", "CITY", side, 0, "Normal", [f"{side}_FOB_1", f"{side}_CITY_4"]),
        Zone(f"{side}_CITY_2", "CITY", side, 0, "Normal", [f"{side}_FOB_2", f"{side}_CITY_5"]),
        # Hop 1 (Supply / Mid-line): 2 Airbases, 2 FOBs, 1 FARP, 3 Cities
        Zone(f"{side}_AB_2", "AIRBASE", side, 1, "Supply", [f"{side}_FARP_1", f"{side}_FOB_2", f"{side}_CITY_6"]),
        Zone(f"{side}_AB_3", "AIRBASE", side, 1, "Supply", [f"{side}_AB_1", f"{side}_CITY_7"]),
        Zone(f"{side}_FOB_3", "FOB", side, 1, "Supply", [f"{side}_FOB_1", f"{side}_CITY_4"]),
        Zone(f"{side}_FOB_4", "FOB", side, 1, "Supply", [f"{side}_FOB_2", f"{side}_CITY_5"]),
        Zone(f"{side}_FARP_2", "FARP", side, 1, "Supply", [f"{side}_FARP_1", f"{side}_CITY_8"]),
        Zone(f"{side}_CITY_3", "CITY", side, 1, "Supply", [f"{side}_AB_1", f"{side}_CITY_6"]),
        Zone(f"{side}_CITY_4", "CITY", side, 1, "Supply", [f"{side}_CITY_1", f"{side}_FOB_3", f"{side}_CITY_7"]),
        Zone(f"{side}_CITY_5", "CITY", side, 1, "Supply", [f"{side}_CITY_2", f"{side}_FOB_4", f"{side}_CITY_8"]),
        # Hop 2 (Export / Rear): 2 Airbases, 5 Cities
        Zone(f"{side}_AB_4", "AIRBASE", side, 2, "Export", [f"{side}_AB_2", f"{side}_FOB_3"]),
        Zone(f"{side}_AB_5", "AIRBASE", side, 2, "Export", [f"{side}_AB_3", f"{side}_FOB_4"]),
        Zone(f"{side}_CITY_6", "CITY", side, 2, "Export", [f"{side}_AB_2", f"{side}_CITY_3"]),
        Zone(f"{side}_CITY_7", "CITY", side, 2, "Export", [f"{side}_AB_3", f"{side}_CITY_4"]),
        Zone(f"{side}_CITY_8", "CITY", side, 2, "Export", [f"{side}_FARP_2", f"{side}_CITY_5"]),
        Zone(f"{side}_CITY_9", "CITY", side, 2, "Export", [f"{side}_FOB_3", f"{side}_CITY_4"]),
        Zone(f"{side}_CITY_10", "CITY", side, 2, "Export", [f"{side}_FOB_4", f"{side}_CITY_5"]),
    ]
    return zones


def compute_build_ticks(cost: float) -> int:
    return max(BUILD_MIN_TICKS, min(BUILD_MAX_TICKS, math.ceil(cost * BUILD_TICKS_PER_COST)))


def simulate_old(side: str) -> List[Dict[str, float]]:
    """Reproduce OLD v1 RD.EconomyTick behavior (instant purchases, global pool, zero upkeep)."""
    zones = build_caucasus_graph(side)
    export_pool = 0.0
    city_upg_cd = 0
    hourly: List[Dict[str, float]] = []

    for hour in range(TOTAL_HOURS):
        h = {
            "hour": hour + 1,
            "income": 0.0,
            "sinks": 0.0,
            "spend": 0.0,
            "sam_buys": 0,
            "upg_buys": 0,
            "supply_dispatched": 0,
            "supply_delivered": 0,
            "end_supply": 0.0,
            "end_pool": 0.0,
        }
        for _ in range(TICKS_PER_HOUR):
            if city_upg_cd > 0:
                city_upg_cd -= 1

            # 1. Income + instant ExportPool overflow
            for z in zones:
                inc = BASE_INCOME_PER_TICK
                if z.kind == "CITY":
                    inc *= CITY_INCOME_MULTIPLIER
                    if z.city_upgrades >= 1:
                        inc += 3.0
                elif z.kind == "FOB" and z.fob_upgrade >= 1:
                    inc += 2.0
                h["income"] += inc
                raw = z.supply + inc
                if raw > MAX_SUPPLY:
                    export_pool = min(EXPORT_POOL_MAX, export_pool + (raw - MAX_SUPPLY))
                    z.supply = MAX_SUPPLY
                else:
                    z.supply = raw

            # 2. Instant bulk purchasing (ignores z.mode, no side SAM cap, no build queue)
            for z in zones:
                reserve = 100.0 if z.frontline_attacker else 0.0
                spent = False
                max_sam = SAM_MAX_LEVEL[z.kind]
                next_sam = z.sam_level + 1
                if next_sam <= max_sam:
                    cost = SAM_COSTS[next_sam]
                    if (z.supply - cost) >= reserve:
                        z.supply -= cost
                        z.sam_level = next_sam
                        h["spend"] += cost
                        h["sam_buys"] += 1
                        spent = True

                if not spent and z.kind == "FOB":
                    next_upg = z.fob_upgrade + 1
                    if next_upg <= FOB_MAX_UPGRADE and (z.supply - FOB_UPGRADE_COST) >= reserve:
                        z.supply -= FOB_UPGRADE_COST
                        z.fob_upgrade = next_upg
                        h["spend"] += FOB_UPGRADE_COST
                        h["upg_buys"] += 1
                        spent = True

                if not spent and z.kind == "CITY" and city_upg_cd == 0:
                    if z.city_upgrades < CITY_MAX_UPGRADES and (z.supply + export_pool) >= OLD_CITY_UPGRADE_COST:
                        from_local = min(z.supply, OLD_CITY_UPGRADE_COST)
                        from_pool = OLD_CITY_UPGRADE_COST - from_local
                        z.supply -= from_local
                        export_pool = max(0.0, export_pool - from_pool)
                        z.city_upgrades += 1
                        city_upg_cd = CITY_UPGRADE_COOLDOWN_TICKS
                        h["spend"] += OLD_CITY_UPGRADE_COST
                        h["upg_buys"] += 1

        h["end_supply"] = sum(z.supply for z in zones)
        h["end_pool"] = export_pool
        hourly.append(h)

    return hourly


def simulate_new(side: str, rng: random.Random) -> List[Dict[str, float]]:
    """Simulate NEW WS4 v2 RD.EconomyTick behavior."""
    zones = build_caucasus_graph(side)
    zmap = {z.name: z for z in zones}
    supply_missions: List[SupplyMission] = []
    city_upg_cd = 0
    hourly: List[Dict[str, float]] = []

    for hour in range(TOTAL_HOURS):
        h = {
            "hour": hour + 1,
            "income": 0.0,
            "sinks": 0.0,
            "spend": 0.0,
            "sam_buys": 0,
            "upg_buys": 0,
            "supply_dispatched": 0,
            "supply_delivered": 0,
            "end_supply": 0.0,
            "end_pool": 0.0,
        }
        for tick_in_hour in range(TICKS_PER_HOUR):
            global_tick = hour * TICKS_PER_HOUR + tick_in_hour + 1
            if city_upg_cd > 0:
                city_upg_cd -= 1

            # 0. Advance physical supply missions
            remaining_sm: List[SupplyMission] = []
            for sm in supply_missions:
                sm.eta_ticks -= 1
                if sm.eta_ticks <= 0:
                    # 10% simulated interdiction/loss chance on frontline deliveries
                    if rng.random() >= 0.10:
                        dst = zmap[sm.dst]
                        dst.supply = min(MAX_SUPPLY, dst.supply + sm.amount)
                        h["supply_delivered"] += 1
                else:
                    remaining_sm.append(sm)
            supply_missions = remaining_sm

            # 1. Income (mild jitter), Upkeep, Repair, Airframe replacement & AI Sorties
            for z in zones:
                inc = BASE_INCOME_PER_TICK
                if z.kind == "CITY":
                    inc *= CITY_INCOME_MULTIPLIER
                    if z.city_upgrades >= 1:
                        inc += 3.0
                elif z.kind == "FOB" and z.fob_upgrade >= 1:
                    inc += 2.0
                jitter = 1.0 + rng.uniform(-INCOME_JITTER_PCT, INCOME_JITTER_PCT)
                inc *= jitter
                h["income"] += inc
                z.supply = min(MAX_SUPPLY, z.supply + inc)

                # Upkeep sink
                upkeep = 0.0
                if z.sam_level > 0:
                    upkeep += UPKEEP_SAM_PER_LEVEL[z.sam_level]
                if z.kind == "FOB":
                    upkeep += z.fob_upgrade * UPKEEP_FOB_UPG_PER_LVL
                if z.kind == "CITY":
                    upkeep += z.city_upgrades * UPKEEP_CITY_UPG_PER_SLOT
                if z.kind == "AIRBASE":
                    upkeep += UPKEEP_AIRBASE_BASE
                paid = min(z.supply, upkeep)
                z.supply -= paid
                h["sinks"] += paid

                # Low supply hysteresis
                if not z.low_supply and z.supply < LOW_SUPPLY_ENTER:
                    z.low_supply = True
                elif z.low_supply and z.supply >= LOW_SUPPLY_EXIT:
                    z.low_supply = False

            # Simulated operational sinks: ~2 AI sorties/tick from airbases, periodic repair & airframe loss
            airbases = [z for z in zones if z.kind == "AIRBASE"]
            for _ in range(2):
                ab = max(airbases, key=lambda x: x.supply)
                paid = min(ab.supply, DEFAULT_SORTIE_COST)
                ab.supply -= paid
                h["sinks"] += paid
            if global_tick % 3 == 0:
                # 1 lost airframe every 15 min across the side
                ab = max(airbases, key=lambda x: x.supply)
                if not ab.low_supply and ab.supply >= AIRFRAME_REPLACE_COST:
                    ab.supply -= AIRFRAME_REPLACE_COST
                    h["sinks"] += AIRFRAME_REPLACE_COST
            if global_tick % 4 == 0:
                # 1 frontline zone repairing every 20 min
                fob = zones[0]
                paid = min(fob.supply, REPAIR_SUPPLY_PER_TICK)
                fob.supply -= paid
                h["sinks"] += paid

            # Count side SAMs (deployed + in-progress)
            side_sams = {1: 0, 2: 0, 3: 0}
            for z in zones:
                if z.sam_level > 0:
                    side_sams[z.sam_level] += 1
                if z.active_build and z.active_build.kind == "SAM":
                    side_sams[z.active_build.level] += 1

            # 2. Single-item build queue & mode-aware purchasing
            for z in zones:
                if z.active_build is not None:
                    if not z.low_supply:
                        z.active_build.ticks_remaining -= 1
                        if z.active_build.ticks_remaining <= 0:
                            b = z.active_build
                            z.active_build = None
                            if b.kind == "SAM":
                                z.sam_level = b.level
                                h["sam_buys"] += 1
                            elif b.kind == "FOB_UPG":
                                z.fob_upgrade = b.level
                                h["upg_buys"] += 1
                            elif b.kind == "CITY_UPG":
                                z.city_upgrades += 1
                                h["upg_buys"] += 1
                elif not z.low_supply:
                    reserve = 100.0 if z.frontline_attacker else 0.0
                    chosen: Optional[Tuple[str, int, float]] = None

                    # SAM check (mode + role + side cap)
                    max_sam = min(SAM_MAX_LEVEL[z.kind], SAM_MODE_MAX_LEVEL[z.mode])
                    next_sam = z.sam_level + 1
                    if next_sam <= max_sam and side_sams[next_sam] < SAM_SIDE_CAP[next_sam]:
                        cost = SAM_COSTS[next_sam]
                        if (z.supply - cost) >= reserve:
                            chosen = ("SAM", next_sam, cost)

                    # FOB upgrade check
                    if chosen is None and z.kind == "FOB":
                        max_fob = min(FOB_MAX_UPGRADE, FOB_MODE_MAX_UPGRADE[z.mode])
                        next_upg = z.fob_upgrade + 1
                        if next_upg <= max_fob and (z.supply - FOB_UPGRADE_COST) >= reserve:
                            chosen = ("FOB_UPG", next_upg, FOB_UPGRADE_COST)

                    # City upgrade check
                    if chosen is None and z.kind == "CITY" and city_upg_cd == 0:
                        if z.city_upgrades < CITY_MAX_UPGRADES and (z.supply - WS4_CITY_UPGRADE_COST) >= reserve:
                            chosen = ("CITY_UPG", z.city_upgrades + 1, WS4_CITY_UPGRADE_COST)

                    if chosen is not None:
                        kind, lvl, cost = chosen
                        z.supply -= cost
                        h["spend"] += cost
                        z.active_build = ActiveBuild(kind, lvl, cost, compute_build_ticks(cost))
                        if kind == "SAM":
                            side_sams[lvl] += 1
                        elif kind == "CITY_UPG":
                            city_upg_cd = CITY_UPGRADE_COOLDOWN_TICKS

            # 3. Physical supply missions (Export & Supply zones push forward)
            for z in zones:
                if z.mode in ("Export", "Supply") and len(supply_missions) < SUPPLY_MAX_ACTIVE_PER_SIDE:
                    reserve = SUPPLY_EXPORT_RESERVE if z.mode == "Export" else SUPPLY_MISSION_MIN_RESERVE
                    if z.supply >= reserve + SUPPLY_MISSION_BATCH:
                        cands = [
                            zmap[n]
                            for n in z.neighbors
                            if n in zmap and (zmap[n].hop < z.hop or zmap[n].low_supply) and zmap[n].supply <= MAX_SUPPLY - 15
                        ]
                        if cands:
                            dst = max(cands, key=lambda c: (1000 if c.low_supply else 0) + (z.hop - c.hop) * 100 + (MAX_SUPPLY - c.supply))
                            z.supply -= SUPPLY_MISSION_BATCH
                            eta = rng.randint(1, 3)  # 5-15 min physical transit
                            supply_missions.append(SupplyMission(z.name, dst.name, side, SUPPLY_MISSION_BATCH, eta))
                            h["supply_dispatched"] += 1

        h["end_supply"] = sum(z.supply for z in zones)
        h["end_pool"] = 0.0
        hourly.append(h)

    return hourly


def summarize(hourly: List[Dict[str, float]]) -> Dict[str, float]:
    total_spend = sum(h["spend"] for h in hourly)
    total_sinks = sum(h["sinks"] for h in hourly)
    total_income = sum(h["income"] for h in hourly)
    peak_hour_spend = max(h["spend"] for h in hourly)
    peak_hour_idx = max(range(len(hourly)), key=lambda i: hourly[i]["spend"]) + 1
    peak_share = (peak_hour_spend / total_spend * 100.0) if total_spend > 0 else 0.0
    total_sams = sum(h["sam_buys"] for h in hourly)
    total_upgs = sum(h["upg_buys"] for h in hourly)
    return {
        "total_income": round(total_income, 1),
        "total_sinks": round(total_sinks, 1),
        "total_spend": round(total_spend, 1),
        "peak_hour": peak_hour_idx,
        "peak_hour_spend": round(peak_hour_spend, 1),
        "peak_hour_share_pct": round(peak_share, 1),
        "total_sams": total_sams,
        "total_upgs": total_upgs,
    }


def print_table(title: str, hourly: List[Dict[str, float]], summary: Dict[str, float]) -> None:
    print(f"\n=== {title} ===")
    header = (
        f"{'Hour':>4} | {'Income':>8} | {'Sinks':>7} | {'BuildSpend':>10} | "
        f"{'SAMs':>4} | {'Upgs':>4} | {'SupDisp':>7} | {'SupDelv':>7} | {'EndSup':>7} | {'Pool':>6}"
    )
    print(header)
    print("-" * len(header))
    for h in hourly:
        print(
            f"  H{h['hour']} | {h['income']:8.1f} | {h['sinks']:7.1f} | {h['spend']:10.1f} | "
            f"{h['sam_buys']:4d} | {h['upg_buys']:4d} | {h['supply_dispatched']:7d} | "
            f"{h['supply_delivered']:7d} | {h['end_supply']:7.1f} | {h['end_pool']:6.1f}"
        )
    print(
        f"Summary: totalIncome={summary['total_income']} | totalSinks={summary['total_sinks']} | "
        f"totalBuildSpend={summary['total_spend']} | SAMs={summary['total_sams']} | Upgs={summary['total_upgs']} | "
        f"PeakHour=H{summary['peak_hour']} ({summary['peak_hour_spend']} = {summary['peak_hour_share_pct']}% of 6h spend)"
    )


def main() -> int:
    parser = argparse.ArgumentParser(description="6-hour OLD vs NEW economy simulation for RealismoDinamico.")
    parser.add_argument("--seed", type=int, default=42, help="RNG seed for reproducible jitter/transit.")
    parser.add_argument("--json", action="store_true", dest="as_json", help="Emit JSON output.")
    args = parser.parse_args()

    old_blue = simulate_old("BLUE")
    new_blue = simulate_new("BLUE", random.Random(args.seed))
    new_red = simulate_new("RED", random.Random(args.seed + 1))

    result = {
        "seed": args.seed,
        "old_blue": {"hourly": old_blue, "summary": summarize(old_blue)},
        "new_blue": {"hourly": new_blue, "summary": summarize(new_blue)},
        "new_red": {"hourly": new_red, "summary": summarize(new_red)},
    }

    if args.as_json:
        print(json.dumps(result, indent=2))
        return 0

    print_table("OLD Economy (v1) — BLUE (6 Hours / 72 Ticks)", old_blue, result["old_blue"]["summary"])
    print_table("NEW Economy (WS4 v2) — BLUE (6 Hours / 72 Ticks)", new_blue, result["new_blue"]["summary"])
    print_table("NEW Economy (WS4 v2) — RED (6 Hours / 72 Ticks)", new_red, result["new_red"]["summary"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
