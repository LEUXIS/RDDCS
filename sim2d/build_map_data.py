#!/usr/bin/env python3
"""
Extracts a compact 2D Caucasus tactical map dataset combining:
  1. dcs-retribution landmap.p (inclusion passable land, exclusion rivers/mountains/urban, sea)
  2. dcs-retribution caucasus.p (road graph nodes & edges)
  3. dcs-retribution cau_groundobjects.p (190 DCS scenery structures/buildings/depots)
  4. RealismoDinamico1.0.miz (NORTH/SOUTH open corridor waypoints, blue/red borders)
  5. RealismoDinamico_RealismoDinamico1_0.json (192 corridor towns/airbases & DCS road edges)

Outputs:
  - sim2d/caucasus_2d_data.json (for Python CLI / Lua tactical simulation)
  - sim2d/caucasus_2d_data.js   (for zero-server browser HTML5 Canvas 2D simulator)
"""

import json
import math
import os
import pickle
import re
import struct
import zipfile

RETRIBUTION_DIR = r"C:\Users\leuxi\Documentos\dcs-retribution"
MIZ_PATH = r"C:\Users\leuxi\Saved Games\DCS\Missions\RealismoDinamico1.0.miz"
SAVE_JSON_PATH = r"C:\Users\leuxi\Saved Games\DCS\Missions\Saves\RealismoDinamico_RealismoDinamico1_0.json"
OUT_DIR = os.path.dirname(os.path.abspath(__file__))


class Stub:
    def __init__(self, *args, **kwargs):
        self._args = args

    def __setstate__(self, state):
        if isinstance(state, dict):
            self.__dict__.update(state)
        else:
            self._state = state


class AnyUnpickler(pickle.Unpickler):
    def find_class(self, module, name):
        try:
            return super().find_class(module, name)
        except Exception:
            return type(f"{module}.{name}", (Stub,), {})


def load_pickle(path):
    with open(path, "rb") as f:
        return AnyUnpickler(f).load()


def parse_wkb_polygons(buf, off=0):
    """Decodes standard OGC WKB Polygon (3) / MultiPolygon (6) into [[[x, z], ...], ...]."""
    bo = buf[off]
    endian = "<" if bo == 1 else ">"
    gtype = struct.unpack_from(endian + "I", buf, off + 1)[0]
    off += 5
    polys = []
    if gtype == 3:  # Polygon (rings[0] = exterior, rings[1..] = holes)
        nrings = struct.unpack_from(endian + "I", buf, off)[0]
        off += 4
        rings = []
        for _ in range(nrings):
            npts = struct.unpack_from(endian + "I", buf, off)[0]
            off += 4
            pts = []
            for i in range(npts):
                x, z = struct.unpack_from(endian + "dd", buf, off + i * 16)
                pts.append([int(round(x)), int(round(z))])
            off += npts * 16
            rings.append(pts)
        polys.append(rings)
    elif gtype == 6:  # MultiPolygon
        npolys = struct.unpack_from(endian + "I", buf, off)[0]
        off += 4
        for _ in range(npolys):
            sub, off = parse_wkb_polygons(buf, off)
            polys.extend(sub)
    return polys, off


def min_dist_to_polyline(px, pz, pts):
    if not pts:
        return float("inf"), 0.0
    if len(pts) == 1:
        return math.hypot(px - pts[0][0], pz - pts[0][1]), 0.0
    best_sq = float("inf")
    best_along = 0.0
    cum = 0.0
    for i in range(len(pts) - 1):
        ax, az = pts[i]
        bx, bz = pts[i + 1]
        vx, vz = bx - ax, bz - az
        wx, wz = px - ax, pz - az
        len_sq = vx * vx + vz * vz
        seg_len = math.sqrt(len_sq) if len_sq > 1e-6 else 0.0
        t = ((wx * vx + wz * vz) / len_sq) if len_sq > 1e-6 else 0.0
        t = max(0.0, min(1.0, t))
        dx = px - (ax + t * vx)
        dz = pz - (az + t * vz)
        d_sq = dx * dx + dz * dz
        if d_sq < best_sq:
            best_sq = d_sq
            best_along = cum + t * seg_len
        cum += seg_len
    return math.sqrt(best_sq), best_along


def extract_miz_routes(miz_path):
    corridors = {}
    borders = {"blue": [], "red": []}
    if not os.path.exists(miz_path):
        return corridors, borders

    import subprocess

    with zipfile.ZipFile(miz_path, "r") as zf:
        mission_bytes = zf.read("mission")

    lua_extractor = r"""
local src = io.read("a")
assert(load(src))()
local function dump_group(g)
  local n = g and g.name
  if not n then return end
  local up = string.upper(n)
  if up == "NORTH" or up == "SOUTH" or up:sub(1,10) == "BLUEBORDER" or up:sub(1,9) == "REDBORDER" then
    local pts = g.route and g.route.points
    if type(pts) == "table" and #pts >= 2 then
      local out = {}
      for i = 1, #pts do
        local p = pts[i]
        if p and p.x and p.y then
          table.insert(out, string.format("[%d,%d]", math.floor(p.x + 0.5), math.floor(p.y + 0.5)))
        end
      end
      print(n .. "\t[" .. table.concat(out, ",") .. "]")
    end
  end
end
for _, cdata in pairs(mission.coalition or {}) do
  if type(cdata) == "table" and cdata.country then
    for _, country in ipairs(cdata.country) do
      for _, cat in ipairs({"vehicle", "plane", "helicopter", "ship"}) do
        if country[cat] and country[cat].group then
          for _, g in ipairs(country[cat].group) do dump_group(g) end
        end
      end
    end
  end
end
"""
    proc = subprocess.run(
        ["lua", "-e", lua_extractor],
        input=mission_bytes,
        capture_output=True,
        check=False,
    )
    if proc.returncode == 0:
        for line in proc.stdout.decode("utf-8", errors="replace").splitlines():
            if "\t" not in line:
                continue
            gname, pts_json = line.split("\t", 1)
            ordered = json.loads(pts_json)
            up = gname.upper()
            if up in ("NORTH", "SOUTH"):
                corridors[up] = ordered
            elif up.startswith("BLUEBORDER"):
                borders["blue"].append(ordered)
            elif up.startswith("REDBORDER"):
                borders["red"].append(ordered)

    return corridors, borders


def build_dataset():
    # 1. Landmap (passable terrain, rivers/mountains/obstacles, sea)
    lm_path = os.path.join(RETRIBUTION_DIR, r"resources\theaters\caucasus\landmap.p")
    lm = load_pickle(lm_path)
    inclusion_polys, _ = parse_wkb_polygons(lm.inclusion_zones._state)
    exclusion_polys, _ = parse_wkb_polygons(lm.exclusion_zones._state)
    sea_polys, _ = parse_wkb_polygons(lm.sea_zones._state)

    # 2. Retribution Caucasus Road Graph
    graph_path = os.path.join(RETRIBUTION_DIR, r"resources\caucasus.p")
    graph = load_pickle(graph_path)
    ret_nodes = {}
    for n in graph.nodes:
        ret_nodes[n.name] = [int(round(n.position.x)), int(round(n.position.y))]
    ret_edges = []
    seen_ret_edges = set()
    for (a, b), props in graph.edge_properties.items():
        key = tuple(sorted((a, b)))
        if key not in seen_ret_edges and a in ret_nodes and b in ret_nodes:
            seen_ret_edges.add(key)
            dist = int(round(props[0])) if isinstance(props, (tuple, list)) else 0
            ret_edges.append([a, b, dist])

    # 3. Retribution Ground Structures (factories, depots, bridges, tanks, power, etc.)
    go_path = os.path.join(RETRIBUTION_DIR, r"resources\cau_groundobjects.p")
    go_raw = load_pickle(go_path)
    structures = []
    for cp_id, obj_list in go_raw.items():
        for obj in obj_list:
            structures.append(
                {
                    "id": getattr(obj, "object_id", 0),
                    "cp": cp_id,
                    "type": getattr(obj, "dcs_identifier", "Structure"),
                    "x": int(round(obj.position.x)),
                    "z": int(round(obj.position.y)),
                    "hdg": round(float(getattr(obj, "heading", 0.0)), 1),
                }
            )

    # 4. RealismoDinamico1.0.miz corridors & borders
    corridors, borders = extract_miz_routes(MIZ_PATH)

    # 5. Active Campaign Zones & DCS-validated Road Adjacency
    zones = []
    rd_edges = []
    if os.path.exists(SAVE_JSON_PATH):
        with open(SAVE_JSON_PATH, "r", encoding="utf-8") as f:
            sv = json.load(f)
        seen_e = set()
        raw_zones = sv.get("zones", {})
        for zname, zdata in sorted(raw_zones.items()):
            zx = int(round(zdata.get("x", 0)))
            zz = int(round(zdata.get("z", 0)))
            best_corr = None
            best_dist = float("inf")
            best_s = 0.0
            for cname, cpts in corridors.items():
                d, s = min_dist_to_polyline(zx, zz, cpts)
                if d < best_dist:
                    best_dist = d
                    best_corr = cname
                    best_s = s
            corr_tag = best_corr if (best_dist <= 50000 or zdata.get("kind") == "AIRBASE") else None

            zones.append(
                {
                    "name": zname,
                    "kind": zdata.get("kind", "FOB"),
                    "owner": zdata.get("owner", 0),  # 1=RED, 2=BLUE
                    "hop": zdata.get("hop", 99),
                    "supply": round(float(zdata.get("supply", 50)), 1),
                    "x": zx,
                    "z": zz,
                    "corridor": corr_tag,
                    "along_m": int(round(best_s)),
                    "neighbors": zdata.get("neighbors", []),
                }
            )
            for nb in zdata.get("neighbors", []):
                if nb in raw_zones:
                    ek = tuple(sorted((zname, nb)))
                    if ek not in seen_e:
                        seen_e.add(ek)
                        rd_edges.append([ek[0], ek[1]])

    # Compute world bounds around playable corridors + zones
    xs = [z["x"] for z in zones] + [p[0] for pts in corridors.values() for p in pts]
    zs = [z["z"] for z in zones] + [p[1] for pts in corridors.values() for p in pts]
    bounds = {
        "minX": min(xs) - 40000 if xs else -350000,
        "maxX": max(xs) + 40000 if xs else 50000,
        "minZ": min(zs) - 40000 if zs else 250000,
        "maxZ": max(zs) + 40000 if zs else 920000,
    }

    dataset = {
        "theater": "Caucasus",
        "bounds": bounds,
        "landmap": {
            "inclusion": inclusion_polys,
            "exclusion": exclusion_polys,
            "sea": sea_polys,
        },
        "retribution_roads": {
            "nodes": ret_nodes,
            "edges": ret_edges,
        },
        "structures": structures,
        "corridors": corridors,
        "borders": borders,
        "zones": zones,
        "zone_edges": rd_edges,
    }

    json_out = os.path.join(OUT_DIR, "caucasus_2d_data.json")
    js_out = os.path.join(OUT_DIR, "caucasus_2d_data.js")
    with open(json_out, "w", encoding="utf-8") as f:
        json.dump(dataset, f, separators=(",", ":"))
    with open(js_out, "w", encoding="utf-8") as f:
        f.write("window.CAUCASUS_2D = ")
        json.dump(dataset, f, separators=(",", ":"))
        f.write(";\n")

    print(
        f"Exported Caucasus 2D dataset:\n"
        f"  - Inclusion polygons: {len(inclusion_polys)}\n"
        f"  - Exclusion polygons (rivers/cliffs/urban): {len(exclusion_polys)}\n"
        f"  - Sea polygons: {len(sea_polys)}\n"
        f"  - Retribution road nodes/edges: {len(ret_nodes)} / {len(ret_edges)}\n"
        f"  - DCS ground structures: {len(structures)}\n"
        f"  - Corridors: { {k: len(v) for k, v in corridors.items()} }\n"
        f"  - Campaign zones / road links: {len(zones)} / {len(rd_edges)}\n"
        f"  - Saved: {json_out} ({os.path.getsize(json_out) // 1024} KB)"
    )


if __name__ == "__main__":
    build_dataset()
