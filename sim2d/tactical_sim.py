#!/usr/bin/env python3
"""
Headless 2D Tactical Ground AI & Logistics Simulator on real DCS Caucasus geometry.
Uses caucasus_2d_data.json (extracted from dcs-retribution + RealismoDinamico1.0.miz).

Simulates:
  - Terrain walkability (inclusion polygons vs rivers/cliffs/urban exclusion & sea)
  - 3-Echelon hierarchy: RED (hop>=2 virtual industry) -> YELLOW (hop=1 depot + artillery)
    -> MAGENTA (hop=0 active contact with 3 platoons/side: Center + Left/Right Flanks)
  - Physical short-range supply convoys (Yellow -> Magenta, 8-16 km)
  - Platoon tactical AI decisions: DEPLOY_FLANK, HOLD_FIRE, BOUNDING_ADVANCE,
    SEEK_COVER_RETREAT, and sector capture advancing the frontline.

Usage:
  python sim2d/tactical_sim.py --corridor SOUTH --minutes 45
  python sim2d/tactical_sim.py --corridor NORTH --minutes 45
"""

import argparse
import json
import math
import os
from collections import deque

DATA_PATH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "caucasus_2d_data.json")
RED, BLUE = 1, 2
SIDE_NAME = {1: "RED", 2: "BLUE"}


def point_in_ring(px, pz, ring):
    inside = False
    n = len(ring)
    j = n - 1
    for i in range(n):
        xi, zi = ring[i]
        xj, zj = ring[j]
        if ((zi > pz) != (zj > pz)) and (px < (xj - xi) * (pz - zi) / ((zj - zi) or 1e-9) + xi):
            inside = not inside
        j = i
    return inside


def point_in_poly_with_holes(px, pz, rings):
    if not rings or not point_in_ring(px, pz, rings[0]):
        return False
    for hole in rings[1:]:
        if point_in_ring(px, pz, hole):
            return False
    return True


class Terrain2D:
    def __init__(self, data):
        lm = data["landmap"]
        self.inclusion = self._index_polys(lm["inclusion"])
        self.exclusion = self._index_polys(lm["exclusion"])
        self.sea = self._index_polys(lm["sea"])
        self.structures = data.get("structures", [])

    @staticmethod
    def _index_polys(polys):
        indexed = []
        for rings in polys:
            if not rings or not rings[0]:
                continue
            xs = [p[0] for p in rings[0]]
            zs = [p[1] for p in rings[0]]
            indexed.append((min(xs), max(xs), min(zs), max(zs), rings))
        return indexed

    @staticmethod
    def _in_any(px, pz, indexed_polys):
        for minx, maxx, minz, maxz, rings in indexed_polys:
            if minx <= px <= maxx and minz <= pz <= maxz:
                if point_in_poly_with_holes(px, pz, rings):
                    return True
        return False

    def is_walkable(self, px, pz):
        """True if on passable Caucasus land and NOT in sea, rivers, cliffs, or exclusion blocks."""
        if self._in_any(px, pz, self.sea):
            return False
        if self._in_any(px, pz, self.exclusion):
            return False
        if self.inclusion and not self._in_any(px, pz, self.inclusion):
            return False
        return True

    def find_valid_flank(self, cx, cz, dir_x, dir_z, lat_sign, desired_offset=750.0):
        """Finds a walkable off-road flank position avoiding rivers/cliffs, checking structure cover."""
        px_dir, pz_dir = -dir_z * lat_sign, dir_x * lat_sign
        for dist in (desired_offset, 550.0, 950.0, 350.0, 180.0):
            for fwd in (0.0, -220.0, 220.0):
                tx = cx + px_dir * dist + dir_x * fwd
                tz = cz + pz_dir * dist + dir_z * fwd
                if self.is_walkable(tx, tz):
                    cover = self.structure_cover_bonus(tx, tz)
                    return tx, tz, False, cover
        # Channelized onto road/bridge if rivers or cliffs block both flanks
        return cx - dir_x * (120.0 * lat_sign), cz - dir_z * (120.0 * lat_sign), True, 0.0

    def structure_cover_bonus(self, px, pz, radius=600.0):
        r2 = radius * radius
        for s in self.structures:
            dx, dz = px - s["x"], pz - s["z"]
            if dx * dx + dz * dz <= r2:
                return 0.25
        return 0.0

    def los_factor(self, ax, az, bx, bz):
        """Samples midpoint & quarter points for river/ridge exclusion obstacles affecting direct LOS."""
        blocked = 0
        for t in (0.25, 0.5, 0.75):
            mx = ax + (bx - ax) * t
            mz = az + (bz - az) * t
            if self._in_any(mx, mz, self.exclusion):
                blocked += 1
        return max(0.35, 1.0 - 0.22 * blocked)


class TacticalSim2D:
    def __init__(self, data, corridor="SOUTH"):
        self.data = data
        self.corridor = corridor.upper()
        self.terrain = Terrain2D(data)
        self.time_sec = 0
        self.zones = {}
        for z in data["zones"]:
            if z["corridor"] == self.corridor:
                zc = dict(z)
                zc["neighbors"] = [n for n in z["neighbors"]]
                self.zones[zc["name"]] = zc
        # Filter neighbors strictly to loaded corridor
        for z in self.zones.values():
            z["neighbors"] = [n for n in z["neighbors"] if n in self.zones]

        self.clashes = {}
        self.convoys = []
        self.logs = []
        self.recompute_hops_and_clashes()

    def log(self, msg):
        mm = int(self.time_sec // 60)
        ss = int(self.time_sec % 60)
        line = f"[{mm:02d}:{ss:02d}] {msg}"
        self.logs.append(line)

    def recompute_hops_and_clashes(self):
        q = deque()
        for z in self.zones.values():
            z["hop"] = 99
        for z in self.zones.values():
            if z["owner"] in (RED, BLUE):
                for nb_name in z["neighbors"]:
                    nb = self.zones[nb_name]
                    if nb["owner"] in (RED, BLUE) and nb["owner"] != z["owner"]:
                        z["hop"] = 0
                        q.append(z["name"])
                        break
        while q:
            cur = self.zones[q.popleft()]
            for nb_name in cur["neighbors"]:
                nb = self.zones[nb_name]
                if nb["owner"] == cur["owner"] and nb["hop"] > cur["hop"] + 1:
                    nb["hop"] = cur["hop"] + 1
                    q.append(nb_name)

        # Activate up to 2 frontline road clashes in this corridor (parallel axes)
        candidate_pairs = []
        seen = set()
        for z in self.zones.values():
            if z["hop"] == 0:
                for nb_name in z["neighbors"]:
                    nb = self.zones[nb_name]
                    if nb["hop"] == 0 and nb["owner"] != z["owner"] and nb["owner"] in (RED, BLUE):
                        key = tuple(sorted((z["name"], nb["name"])))
                        if key not in seen:
                            seen.add(key)
                            d = math.hypot(z["x"] - nb["x"], z["z"] - nb["z"])
                            candidate_pairs.append((d, key, z, nb))
        candidate_pairs.sort(key=lambda item: item[0])

        active_keys = set()
        for _, key, za, zb in candidate_pairs[:2]:
            active_keys.add(key)
            if key not in self.clashes:
                blue_z = za if za["owner"] == BLUE else zb
                red_z = zb if za["owner"] == BLUE else za
                self.clashes[key] = self._spawn_clash(key, blue_z, red_z)

        for old_k in list(self.clashes.keys()):
            if old_k not in active_keys:
                del self.clashes[old_k]

    def _find_yellow_support(self, front_zone):
        best = None
        best_d = float("inf")
        for nb_name in front_zone["neighbors"]:
            nb = self.zones[nb_name]
            if nb["owner"] == front_zone["owner"] and nb["hop"] >= 1:
                d = math.hypot(nb["x"] - front_zone["x"], nb["z"] - front_zone["z"])
                if d < best_d:
                    best_d = d
                    best = nb
        return best

    def _spawn_clash(self, key, blue_z, red_z):
        mx = 0.5 * (blue_z["x"] + red_z["x"])
        mz = 0.5 * (blue_z["z"] + red_z["z"])
        dx = red_z["x"] - blue_z["x"]
        dz = red_z["z"] - blue_z["z"]
        dist = max(1.0, math.hypot(dx, dz))
        ux, uz = dx / dist, dz / dist  # Blue -> Red unit vector

        standoff = min(1100.0, dist * 0.25)
        platoons = []
        for side, anchor_z, dir_sign in ((BLUE, blue_z, 1.0), (RED, red_z, -1.0)):
            cx = mx - ux * standoff * dir_sign
            cz = mz - uz * standoff * dir_sign
            fx, fz = ux * dir_sign, uz * dir_sign
            for role, lat in (("CENTER", 0), ("LEFT_FLANK", -1), ("RIGHT_FLANK", 1)):
                if lat == 0:
                    px, pz = cx, cz
                    chan = False
                    cov = self.terrain.structure_cover_bonus(px, pz)
                else:
                    px, pz, chan, cov = self.terrain.find_valid_flank(cx, cz, fx, fz, lat, 750.0)
                platoons.append(
                    {
                        "id": f"{SIDE_NAME[side]}_{anchor_z['name']}_{role}",
                        "side": side,
                        "home": anchor_z["name"],
                        "role": role,
                        "lat": lat,
                        "x": px,
                        "z": pz,
                        "strength": 100.0,
                        "ammo": 100.0,
                        "cover": cov,
                        "channelized": chan,
                        "decision": "DEPLOY_CHANNELIZED" if chan else "DEPLOY_FLANK",
                    }
                )
                if chan:
                    self.log(
                        f"{SIDE_NAME[side]} {role} near {anchor_z['name']} blocked by river/cliff -> channelized to road"
                    )

        self.log(f"CLASH ACTIVE: {blue_z['name']} (BLUE) <-> {red_z['name']} (RED) ({dist/1000:.1f} km)")
        return {
            "key": key,
            "blue_zone": blue_z["name"],
            "red_zone": red_z["name"],
            "ux": ux,
            "uz": uz,
            "platoons": platoons,
        }

    def step(self, dt_sec=30.0):
        self.time_sec += dt_sec

        # 1. Virtual RED (hop>=2) -> YELLOW (hop=1) supply flow every 2 min
        if int(self.time_sec) % 120 == 0:
            for z in self.zones.values():
                if z["hop"] >= 2:
                    z["supply"] = min(200.0, z["supply"] + 6.0)
                    for nb_name in z["neighbors"]:
                        nb = self.zones[nb_name]
                        if nb["owner"] == z["owner"] and nb["hop"] == 1 and z["supply"] > 70 and nb["supply"] < 170:
                            xfer = 14.0
                            z["supply"] -= xfer
                            nb["supply"] = min(200.0, nb["supply"] + xfer)

        # 2. Advance physical YELLOW -> MAGENTA supply convoys along roads
        still_running = []
        for cv in self.convoys:
            step_m = 16.0 * dt_sec  # ~58 km/h truck speed
            dx = cv["tx"] - cv["x"]
            dz = cv["tz"] - cv["z"]
            rem = math.hypot(dx, dz)
            if rem <= step_m:
                dest = self.zones.get(cv["to"])
                if dest and dest["owner"] == cv["side"]:
                    dest["supply"] = min(200.0, dest["supply"] + cv["amount"])
                    for cl in self.clashes.values():
                        for p in cl["platoons"]:
                            if p["home"] == dest["name"] and p["side"] == cv["side"]:
                                p["ammo"] = min(100.0, p["ammo"] + 45.0)
                                p["strength"] = min(100.0, p["strength"] + 16.0)
                    self.log(f"CONVOY ARRIVED: {cv['from']} -> {cv['to']} (+{cv['amount']:.0f} sup, ammo/replacements)")
            else:
                cv["x"] += (dx / rem) * step_m
                cv["z"] += (dz / rem) * step_m
                still_running.append(cv)
        self.convoys = still_running

        # 3. Platoon AI decisions, movement, artillery support, and combat per clash
        captured_events = []
        for key, cl in list(self.clashes.items()):
            bz = self.zones[cl["blue_zone"]]
            rz = self.zones[cl["red_zone"]]
            b_platoons = [p for p in cl["platoons"] if p["side"] == BLUE and p["strength"] > 0]
            r_platoons = [p for p in cl["platoons"] if p["side"] == RED and p["strength"] > 0]
            if not b_platoons or not r_platoons:
                continue

            # Yellow-line artillery fire support every 90 s
            if int(self.time_sec) % 90 == 0:
                for side, front_z, enemies in ((BLUE, bz, r_platoons), (RED, rz, b_platoons)):
                    sup_z = self._find_yellow_support(front_z)
                    if sup_z and sup_z["supply"] >= 25.0 and enemies:
                        sup_z["supply"] -= 6.0
                        tgt = max(enemies, key=lambda e: e["strength"])
                        dmg = 5.5 * (1.0 - tgt["cover"])
                        tgt["strength"] = max(0.0, tgt["strength"] - dmg)
                        self.log(
                            f"ARTILLERY [{SIDE_NAME[side]}] from Yellow {sup_z['name']} -> {tgt['role']} (-{dmg:.1f}% str)"
                        )

            # Request Yellow -> Magenta physical convoy if platoon ammo < 45% or strength < 65%
            for side, front_z, friends in ((BLUE, bz, b_platoons), (RED, rz, r_platoons)):
                needs_truck = any(p["ammo"] < 45.0 or p["strength"] < 65.0 for p in friends)
                already_enroute = any(c["to"] == front_z["name"] and c["side"] == side for c in self.convoys)
                if needs_truck and not already_enroute:
                    sup_z = self._find_yellow_support(front_z)
                    if sup_z and sup_z["supply"] >= 35.0:
                        sup_z["supply"] -= 25.0
                        self.convoys.append(
                            {
                                "side": side,
                                "from": sup_z["name"],
                                "to": front_z["name"],
                                "x": float(sup_z["x"]),
                                "z": float(sup_z["z"]),
                                "tx": float(front_z["x"]),
                                "tz": float(front_z["z"]),
                                "amount": 25.0,
                            }
                        )
                        self.log(f"CONVOY DISPATCH [{SIDE_NAME[side]}]: Yellow {sup_z['name']} -> Magenta {front_z['name']}")

            # Platoon movement & direct fire
            b_total = sum(p["strength"] for p in b_platoons)
            r_total = sum(p["strength"] for p in r_platoons)

            for p in cl["platoons"]:
                if p["strength"] <= 0:
                    p["decision"] = "DESTROYED"
                    continue
                enemies = r_platoons if p["side"] == BLUE else b_platoons
                if not enemies:
                    continue
                tgt = min(enemies, key=lambda e: math.hypot(e["x"] - p["x"], e["z"] - p["z"]))
                d = math.hypot(tgt["x"] - p["x"], tgt["z"] - p["z"])
                dir_sign = 1.0 if p["side"] == BLUE else -1.0
                fx, fz = cl["ux"] * dir_sign, cl["uz"] * dir_sign
                my_force = b_total if p["side"] == BLUE else r_total
                en_force = r_total if p["side"] == BLUE else b_total
                ratio = my_force / max(1.0, en_force)

                # Tactical decision tree
                if p["strength"] < 30.0 or p["ammo"] < 15.0:
                    p["decision"] = "SEEK_COVER_RETREAT"
                    nx, nz = p["x"] - fx * 90.0, p["z"] - fz * 90.0
                    if self.terrain.is_walkable(nx, nz):
                        p["x"], p["z"] = nx, nz
                        p["cover"] = self.terrain.structure_cover_bonus(nx, nz)
                elif (ratio > 1.12 and p["ammo"] > 30.0 and d > 450.0) or d > 2200.0:
                    p["decision"] = "BOUNDING_ADVANCE"
                    nx, nz = p["x"] + fx * 110.0, p["z"] + fz * 110.0
                    if self.terrain.is_walkable(nx, nz):
                        p["x"], p["z"] = nx, nz
                        p["cover"] = self.terrain.structure_cover_bonus(nx, nz)
                    else:
                        # Slide laterally toward road axis to bypass river/cliff obstacle
                        enemy_z = rz if p["side"] == BLUE else bz
                        rdx, rdz = enemy_z["x"] - p["x"], enemy_z["z"] - p["z"]
                        rl = max(1.0, math.hypot(rdx, rdz))
                        sx, sz = p["x"] + (rdx / rl) * 100.0, p["z"] + (rdz / rl) * 100.0
                        if self.terrain.is_walkable(sx, sz):
                            p["x"], p["z"] = sx, sz
                            p["decision"] = "BYPASS_OBSTACLE_ON_ROAD"
                else:
                    p["decision"] = "HOLD_AND_FIRE"

                # Direct combat + BMS anti-stall attrition within 2.6 km
                if d <= 2600.0 and p["ammo"] > 5.0:
                    los = self.terrain.los_factor(p["x"], p["z"], tgt["x"], tgt["z"])
                    range_mod = max(0.35, 1.0 - (d / 3400.0))
                    fire_power = (p["strength"] / 100.0) * 3.6 * los * range_mod * (1.0 - tgt["cover"])
                    tgt["strength"] = max(0.0, tgt["strength"] - fire_power)
                    p["ammo"] = max(0.0, p["ammo"] - 2.4)

            # Sector capture threshold (< 25% total defending force)
            b_after = sum(p["strength"] for p in cl["platoons"] if p["side"] == BLUE)
            r_after = sum(p["strength"] for p in cl["platoons"] if p["side"] == RED)
            if r_after < 75.0 and b_after > 110.0:
                captured_events.append((rz, BLUE, bz["name"]))
            elif b_after < 75.0 and r_after > 110.0:
                captured_events.append((bz, RED, rz["name"]))

        for loser_z, winner_side, from_name in captured_events:
            if loser_z["owner"] != winner_side:
                loser_z["owner"] = winner_side
                loser_z["supply"] = 55.0
                self.log(
                    f"SECTOR CAPTURED! {loser_z['name']} taken by {SIDE_NAME[winner_side]} from {from_name} -> FLOT advances!"
                )
                self.recompute_hops_and_clashes()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--corridor", default="SOUTH", choices=["NORTH", "SOUTH"])
    ap.add_argument("--minutes", type=int, default=40)
    args = ap.parse_args()

    with open(DATA_PATH, "r", encoding="utf-8") as f:
        data = json.load(f)

    sim = TacticalSim2D(data, corridor=args.corridor)
    print(f"=== 2D Tactical Ground Sim: Corridor={args.corridor}, Zones={len(sim.zones)} ===")
    steps = (args.minutes * 60) // 30
    for _ in range(steps):
        sim.step(30.0)

    for line in sim.logs[-35:]:
        print(line)

    print("\n--- Final Active Clashes Snapshot ---")
    for cl in sim.clashes.values():
        print(f"Clash {cl['blue_zone']} (BLUE) <-> {cl['red_zone']} (RED):")
        for p in cl["platoons"]:
            print(
                f"  {p['id']:28s} str={p['strength']:5.1f}% ammo={p['ammo']:5.1f}% "
                f"cover={p['cover']:.2f} decision={p['decision']}"
            )


if __name__ == "__main__":
    main()
