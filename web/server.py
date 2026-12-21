#!/usr/bin/env python3
"""
RealismoDinamico 1.0 — Live TacMap & Campaign Telemetry Server (Zero-dependency stdlib)
Serves the interactive TacMap UI and exposes /api/state and /api/events from
DCS Saved Games JSON + dcs.log, with .miz coordinate hydration for older saves.
"""

import argparse
import json
import os
import re
import subprocess
import time
import zipfile
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse

def _detect_dcs_saved_games() -> Path:
    env_dir = os.environ.get("DCS_SAVED_GAMES")
    if env_dir:
        return Path(env_dir)
    # When cloned inside <Saved Games>\DCS*\Missions\RealismoDinamico\web\server.py
    repo_root = Path(__file__).resolve().parent.parent
    if repo_root.parent.name.lower() == "missions":
        return repo_root.parent.parent
    return Path.home() / "Saved Games" / "DCS"

DCS_SAVED_GAMES = _detect_dcs_saved_games()
DEFAULT_SAVE_PATH = DCS_SAVED_GAMES / "Missions" / "Saves" / "RealismoDinamico_RealismoDinamico1_0.json"
DEFAULT_LOG_PATH = DCS_SAVED_GAMES / "Logs" / "dcs.log"
_repo_miz = Path(__file__).resolve().parent.parent / "RealismoDinamico1.0.miz"
DEFAULT_MIZ_PATH = _repo_miz if _repo_miz.exists() else (DCS_SAVED_GAMES / "Missions" / "RealismoDinamico1.0.miz")
STATIC_DIR = Path(__file__).resolve().parent / "static"
MAPDATA_PATH = Path(__file__).resolve().parent.parent / "sim2d" / "caucasus_2d_data.json"
_mapdata_cache = None


def load_mapdata() -> dict:
    global _mapdata_cache
    if _mapdata_cache is not None:
        return _mapdata_cache
    if MAPDATA_PATH.exists():
        try:
            raw = json.loads(MAPDATA_PATH.read_text(encoding="utf-8", errors="replace"))
            _mapdata_cache = {
                "theater": raw.get("theater", "Caucasus"),
                "landmap": raw.get("landmap", {}),
                "retribution_roads": raw.get("retribution_roads", {}),
            }
            return _mapdata_cache
        except Exception:
            pass
    _mapdata_cache = {}
    return _mapdata_cache

EVENT_RE = re.compile(r"\[(RD|CAMPAIGN|MISSIONS)\]\s*(.+)$")

# Standard Caucasus Airbase coordinates (DCS x=North, z=East in meters)
CAUCASUS_AIRBASES = {
    "Anapa-Vityazevo":   (-5250, 241800),
    "Novorossiysk":      (-41800, 278400),
    "Gelendzhik":        (-50500, 297500),
    "Krymsk":            (-7100, 293900),
    "Krasnodar-Center":  (11800, 367000),
    "Krasnodar-Pashkovsky": (5300, 388200),
    "Maykop-Khanskaya":  (-27500, 456500),
    "Sochi-Adler":       (-164900, 462000),
    "Gudauta":           (-196400, 513900),
    "Sukhumi-Babushara": (-221500, 563900),
    "Senaki-Kolkhi":     (-281700, 647400),
    "Kobuleti":          (-317500, 635700),
    "Batumi":            (-355600, 617600),
    "Kutaisi":           (-284800, 683800),
    "Tbilisi-Lochini":   (-314900, 896100),
    "Vaziani":           (-319000, 904500),
    "Mozdok":            (-83500, 835800),
    "Beslan":            (-149000, 845600),
    "Nalchik":           (-125500, 759800),
    "Mineralnye Vody":   (-52300, 707500),
}

DEMO_STATE = {
    "version": 2,
    "source": "demo",
    "note": "No campaign JSON found yet. Showing sample Caucasus theater.",
    "economyTime": 1800,
    "exportPool": {"blue": 120, "red": 95},
    "zones": {
        "Gudauta": {
            "owner": 1, "kind": "AIRBASE", "hop": 0, "mode": "Supply",
            "x": -196400, "z": 513900, "supply": 145, "state": "IDLE", "liveState": "IDLE",
            "samLevel": 2, "samDamaged": False, "samAliveUnits": 4, "samInitialUnits": 4,
            "upgradeLevel": 0, "stock": {"R // CAP-1": 6, "R // SEAD": 4},
            "activeBuild": {"kind": "SAM", "level": 3, "cost": 100, "ticksTotal": 4, "ticksRemaining": 2},
            "buildQueue": []
        },
        "Sochi-Adler": {
            "owner": 1, "kind": "AIRBASE", "hop": 1, "mode": "Export",
            "x": -164900, "z": 462000, "supply": 170, "state": "IDLE", "liveState": "IDLE",
            "samLevel": 2, "samDamaged": True, "samAliveUnits": 2, "samInitialUnits": 4,
            "upgradeLevel": 0, "stock": {"R // CAP-1": 6},
            "activeBuild": {"kind": "SAM_REPAIR", "level": 2, "cost": 25, "ticksTotal": 1, "ticksRemaining": 1},
            "buildQueue": []
        },
        "Senaki-Kolkhi": {
            "owner": 2, "kind": "AIRBASE", "hop": 0, "mode": "Normal",
            "x": -281700, "z": 647400, "supply": 160, "state": "IDLE", "liveState": "IDLE",
            "samLevel": 3, "samDamaged": False, "samAliveUnits": 6, "samInitialUnits": 6,
            "upgradeLevel": 0, "stock": {"B // CAP": 6, "B // SEAD": 4, "B // STRIKE": 4},
            "activeBuild": None, "buildQueue": []
        },
        "Kutaisi": {
            "owner": 2, "kind": "AIRBASE", "hop": 1, "mode": "Export",
            "x": -284800, "z": 683800, "supply": 185, "state": "IDLE", "liveState": "IDLE",
            "samLevel": 2, "samDamaged": False, "samAliveUnits": 4, "samInitialUnits": 4,
            "upgradeLevel": 0, "stock": {"B // CAP": 6},
            "activeBuild": None, "buildQueue": []
        },
    },
    "supplyMissions": [],
    "units": [],
    "missions": {"blue": [], "red": []},
}


class AppConfig:
    save_path: Path = DEFAULT_SAVE_PATH
    log_path: Path = DEFAULT_LOG_PATH
    miz_path: Path = DEFAULT_MIZ_PATH
    cmd_path: Path = DEFAULT_SAVE_PATH.parent / "RealismoDinamico_Commands.json"


_miz_cache = {"mtime": 0.0, "zones": {}}
_dcs_proc_cache = {"ts": 0.0, "running": False}


def is_dcs_live() -> bool:
    now = time.time()
    # Check DCS.exe process (cached 3s)
    if now - _dcs_proc_cache["ts"] > 3.0:
        running = False
        try:
            res = subprocess.run(
                ["tasklist", "/FI", "IMAGENAME eq DCS.exe", "/NH"],
                capture_output=True, text=True, timeout=2
            )
            running = "DCS.exe" in (res.stdout or "")
        except Exception:
            running = False
        _dcs_proc_cache["ts"] = now
        _dcs_proc_cache["running"] = running

    if not _dcs_proc_cache["running"]:
        return False

    # Check if a mission is actively running (not just DCS main menu / ME)
    p = AppConfig.log_path
    if p.exists():
        try:
            if (now - os.path.getmtime(p)) > 120.0:
                return False
            with p.open("r", encoding="utf-8", errors="replace") as f:
                tail = "".join(f.readlines()[-200:])
            if "MissionEnd" in tail or "stopSimulation" in tail or "GUI - MissionEditor" in tail:
                return False
            # Also require either recent [RD]/[CAMPAIGN] activity or recent save file
            save_recent = AppConfig.save_path.exists() and (now - os.path.getmtime(AppConfig.save_path)) < 600.0
            has_rd = ("[RD]" in tail or "[CAMPAIGN]" in tail)
            return save_recent or has_rd
        except Exception:
            pass
    return False


def get_miz_zone_coords() -> dict:
    p = AppConfig.miz_path
    if not p.exists():
        return {}
    try:
        mtime = os.path.getmtime(p)
        if mtime == _miz_cache["mtime"] and _miz_cache["zones"]:
            return _miz_cache["zones"]

        with zipfile.ZipFile(p, "r") as zf:
            txt = zf.read("mission").decode("utf-8", errors="replace")

        coords = {}
        # Parse trigger zones from mission Lua table
        m_zones = re.search(r'\["zones"\]\s*=\s*\{(.*?)\n\s*\},\s*--\s*end of \["zones"\]', txt, re.S)
        if m_zones:
            block = m_zones.group(1)
            for zm in re.finditer(r'\[\d+\]\s*=\s*\{(.*?)\n\s*\},\s*--\s*end of \[\d+\]', block, re.S):
                zb = zm.group(1)
                nm = re.search(r'\["name"\]\s*=\s*"([^"]+)"', zb)
                xm = re.search(r'\["x"\]\s*=\s*([-\d.]+)', zb)
                ym = re.search(r'\["y"\]\s*=\s*([-\d.]+)', zb)
                if nm and xm and ym:
                    # In DCS trigger zones: x = North, y = East (i.e. z)
                    coords[nm.group(1)] = (int(float(xm.group(1))), int(float(ym.group(1))))

        _miz_cache["mtime"] = mtime
        _miz_cache["zones"] = coords
        return coords
    except Exception:
        return _miz_cache["zones"]


def hydrate_zones(data: dict):
    zones = data.get("zones")
    if not isinstance(zones, dict):
        return
    miz_coords = get_miz_zone_coords()
    for name, z in zones.items():
        if not isinstance(z, dict):
            continue
        if z.get("x") is None or z.get("z") is None:
            if name in CAUCASUS_AIRBASES:
                z["x"], z["z"] = CAUCASUS_AIRBASES[name]
                z.setdefault("kind", "AIRBASE")
            elif name in miz_coords:
                z["x"], z["z"] = miz_coords[name]
        if not z.get("kind"):
            if name in CAUCASUS_AIRBASES:
                z["kind"] = "AIRBASE"
            elif name.startswith("FOB"):
                z["kind"] = "FOB"
            elif "FARP" in name:
                z["kind"] = "FARP"
            else:
                z["kind"] = "CITY"


def _commands_inbox_dir():
    """Inbox folder consumed by RD_Campaign.lua (RD.GetCommandsInboxDir)."""
    p = AppConfig.cmd_path
    return p.parent / (p.stem + ".d")


_LAST_CMD_ID = 0


def read_pending_commands() -> list:
    cmds = []
    inbox = _commands_inbox_dir()
    if inbox.is_dir():
        for fp in sorted(inbox.glob("*.json")):
            try:
                data = json.loads(fp.read_text(encoding="utf-8", errors="replace"))
                items = data.get("commands") if isinstance(data, dict) else None
                if isinstance(items, list):
                    cmds.extend(items)
            except Exception:
                continue
    # Legacy single-file queue (kept for older writers / backwards compatibility)
    p = AppConfig.cmd_path
    if p.exists():
        try:
            data = json.loads(p.read_text(encoding="utf-8", errors="replace"))
            items = data.get("commands")
            if isinstance(items, list):
                cmds.extend(items)
        except Exception:
            pass
    return cmds


def enqueue_command(payload: dict) -> dict:
    action = str(payload.get("action") or "").strip()
    allowed = {"transfer_supply", "set_mode", "repair_sam", "upgrade_sam", "launch_cap"}
    if action not in allowed:
        raise ValueError(f"Unsupported action: {action}")

    cmd = {"id": int(time.time() * 1000), "action": action, "ts": time.strftime("%H:%M:%S")}
    if action == "transfer_supply":
        from_z = str(payload.get("from") or "").strip()
        to_z = str(payload.get("to") or "").strip()
        amount = int(payload.get("amount") or 0)
        method = str(payload.get("method") or "convoy")
        if not from_z or not to_z or from_z == to_z or amount <= 0:
            raise ValueError("Invalid transfer_supply parameters")
        cmd.update({"from": from_z, "to": to_z, "amount": amount, "method": method})
    elif action == "set_mode":
        zone = str(payload.get("zone") or "").strip()
        mode = str(payload.get("mode") or "Auto").strip()
        if not zone or mode not in {"Auto", "Normal", "Supply", "Export"}:
            raise ValueError("Invalid set_mode parameters")
        cmd.update({"zone": zone, "mode": mode})
    else:
        zone = str(payload.get("zone") or "").strip()
        if not zone:
            raise ValueError("Missing zone")
        cmd["zone"] = zone

    global _LAST_CMD_ID
    base_id = time.time_ns() // 1000  # microseconds: exact in Lua doubles (< 2^53)
    cmd["id"] = max(base_id, _LAST_CMD_ID + 1)
    _LAST_CMD_ID = cmd["id"]

    # Race-free queue: one immutable file per command, atomically renamed into the
    # inbox directory that both RD_Campaign.lua and voice_bridge.py consume.
    inbox = _commands_inbox_dir()
    inbox.mkdir(parents=True, exist_ok=True)
    tmp = inbox / f"rd_web_{os.getpid()}_{cmd['id']}.tmp"
    tmp.write_text(json.dumps({"commands": [cmd]}, ensure_ascii=False), encoding="utf-8")
    os.replace(tmp, inbox / f"cmd_{cmd['id']:016d}_{os.getpid()}.json")
    return cmd


def load_state():
    p = AppConfig.save_path
    dcs_live = is_dcs_live()
    pending = read_pending_commands()
    if p.exists():
        try:
            raw = p.read_text(encoding="utf-8", errors="replace")
            data = json.loads(raw)
            hydrate_zones(data)
            ver = int(data.get("version") or 2)
            data.setdefault("maxSupply", 20000 if ver >= 3 else 200)
            data.setdefault("exportPoolMax", 60000 if ver >= 3 else 500)
            data.setdefault("raasBattles", [])
            data["source"] = "live" if dcs_live else "offline"
            data["savePath"] = str(p)
            data["mtime"] = os.path.getmtime(p)
            data["pendingCommands"] = pending
            units = data.get("units") or []
            if not dcs_live:
                data["note"] = "DCS mission is offline — showing last saved campaign state."
            elif len(units) == 0:
                data["note"] = "DCS is running, waiting for next save tick to populate live units."
            return data
        except Exception as exc:
            out = dict(DEMO_STATE)
            out["source"] = "error"
            out["note"] = f"Failed to parse {p}: {exc}"
            out["pendingCommands"] = pending
            return out
    out = dict(DEMO_STATE)
    out["pendingCommands"] = pending
    if not dcs_live:
        out["note"] = "DCS is offline and no save JSON exists yet (desanitize io/lfs in MissionScripting.lua). Showing demo."
    return out


def load_events(limit: int = 80):
    p = AppConfig.log_path
    if not p.exists():
        return []
    events = []
    try:
        with p.open("r", encoding="utf-8", errors="replace") as f:
            lines = f.readlines()[-1500:]
        for line in lines:
            m = EVENT_RE.search(line)
            if m:
                ts = line[:23].strip() if len(line) >= 23 else ""
                events.append({"ts": ts, "tag": m.group(1), "msg": m.group(2).strip()})
    except Exception:
        return []
    return events[-limit:][::-1]


class TacMapHandler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        return

    def _send_json(self, payload, status=HTTPStatus.OK):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def _send_file(self, file_path: Path, content_type: str):
        if not file_path.exists():
            self.send_error(HTTPStatus.NOT_FOUND, "Not found")
            return
        body = file_path.read_bytes()
        self.send_response(HTTPStatus.OK)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        parsed = urlparse(self.path)
        if parsed.path == "/" or parsed.path == "/index.html":
            self._send_file(STATIC_DIR / "landing.html", "text/html; charset=utf-8")
        elif parsed.path == "/tacmap" or parsed.path == "/tacmap.html":
            self._send_file(STATIC_DIR / "index.html", "text/html; charset=utf-8")
        elif parsed.path == "/tacmap3d" or parsed.path == "/tacmap3d.html":
            self._send_file(STATIC_DIR / "tacmap3d.html", "text/html; charset=utf-8")
        elif parsed.path == "/static/hero-bg.jpg":
            self._send_file(STATIC_DIR / "hero-bg.jpg", "image/jpeg")
        elif parsed.path == "/static/terrain-7172.stl":
            self._send_file(STATIC_DIR / "terrain-7172.stl", "application/octet-stream")
        elif parsed.path == "/api/state":
            self._send_json(load_state())
        elif parsed.path == "/api/events":
            self._send_json({"events": load_events()})
        elif parsed.path == "/api/mapdata":
            self._send_json(load_mapdata())
        else:
            self.send_error(HTTPStatus.NOT_FOUND, "Unknown endpoint")

    def do_POST(self):
        parsed = urlparse(self.path)
        if parsed.path != "/api/command":
            self.send_error(HTTPStatus.NOT_FOUND, "Unknown endpoint")
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(length).decode("utf-8") if length > 0 else "{}"
            payload = json.loads(raw)
            cmd = enqueue_command(payload)
            self._send_json({"ok": True, "command": cmd}, status=HTTPStatus.OK)
        except Exception as exc:
            self._send_json({"ok": False, "error": str(exc)}, status=HTTPStatus.BAD_REQUEST)


def main():
    parser = argparse.ArgumentParser(description="RealismoDinamico 1.0 TacMap Server")
    parser.add_argument("--port", type=int, default=8080)
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--save", default=str(DEFAULT_SAVE_PATH))
    parser.add_argument("--log", default=str(DEFAULT_LOG_PATH))
    parser.add_argument("--miz", default=str(DEFAULT_MIZ_PATH))
    args = parser.parse_args()

    AppConfig.save_path = Path(args.save)
    AppConfig.log_path = Path(args.log)
    AppConfig.miz_path = Path(args.miz)

    server = ThreadingHTTPServer((args.host, args.port), TacMapHandler)
    print(f"[RD TacMap] Serving on http://{args.host}:{args.port}")
    print(f"[RD TacMap] Save JSON: {AppConfig.save_path}")
    print(f"[RD TacMap] Mission:   {AppConfig.miz_path}")
    print(f"[RD TacMap] DCS Log:   {AppConfig.log_path}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n[RD TacMap] Stopped.")


if __name__ == "__main__":
    main()
