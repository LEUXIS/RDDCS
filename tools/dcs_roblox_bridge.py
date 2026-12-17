#!/usr/bin/env python3
"""
Live bidirectional bridge between DCS World (via dcs-sms gui/server hook)
and Roblox Studio (via HttpService on http://127.0.0.1:8765).

Endpoints:
  GET  /health  -> bridge + DCS heartbeat
  GET  /state   -> live DCS mission time, name, and ground units mapped to EJ70-EJ81 UV
  POST /orders  -> send tactical MOVE waypoint from Roblox AI back to a DCS ground group
"""
import json
import os
import shutil
import subprocess
import tempfile
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = 8765
DCS_SMS = shutil.which("dcs-sms") or r"c:\Users\leuxi\Documentos\dcs-sms.exe"

# Sochi-Adler 5km x 5km 1:1 bounding box (17,856 x 17,856 studs at 0.28 m/stud)
MIN_X, MAX_X = -167500.0, -162500.0
MIN_Z, MAX_Z = 460700.0, 465700.0

LUA_STATE_SCRIPT = os.path.join(tempfile.gettempdir(), "dcs_roblox_poll_state.lua")
with open(LUA_STATE_SCRIPT, "w", encoding="utf-8") as f:
    f.write(r'''
local mName = (DCS and DCS.getMissionName and DCS.getMissionName()) or "unknown"
local rTime = (DCS and DCS.getRealTime and DCS.getRealTime()) or 0
local unitsJson = "[]"
if net and net.dostring_in then
    local res, ok = net.dostring_in("server", [[
        local items = {}
        local sides = { [1] = "RED", [2] = "BLUE" }
        for sideId, sideName in pairs(sides) do
            local groups = coalition.getGroups(sideId, Group.Category.GROUND) or {}
            for _, g in ipairs(groups) do
                if g and g:isExist() then
                    local gName = g:getName()
                    for _, u in ipairs(g:getUnits() or {}) do
                        if u and u:isExist() and u:getLife() > 0 then
                            local p = u:getPoint()
                            local pos = u:getPosition()
                            local hdg = math.deg(math.atan2(pos.x.z, pos.x.x))
                            if hdg < 0 then hdg = hdg + 360 end
                            table.insert(items, string.format(
                                '{"name":%q,"group":%q,"type":%q,"side":%q,"x":%.1f,"y":%.1f,"z":%.1f,"hdg":%.1f,"life":%.1f}',
                                u:getName(), gName, u:getTypeName(), sideName, p.x, p.y, p.z, hdg, u:getLife()
                            ))
                        end
                    end
                end
            end
        end
        return "[" .. table.concat(items, ",") .. "]"
    ]])
    if ok and type(res) == "string" and res:sub(1, 1) == "[" then
        unitsJson = res
    end
end
return string.format('{"mission":%q,"dcs_time":%.2f,"units":%s}', mName, rTime, unitsJson)
''')

_cache = {"ts": 0.0, "data": None}
_tick = 0


def poll_dcs():
    global _tick
    now = time.time()
    if _cache["data"] is not None and (now - _cache["ts"]) < 0.45:
        return _cache["data"]

    _tick += 1
    try:
        proc = subprocess.run(
            [DCS_SMS, "exec", "-target", "gui", "-timeout", "3s", "-file", LUA_STATE_SCRIPT],
            capture_output=True, text=True, timeout=4
        )
        if proc.returncode == 0 and proc.stdout.strip():
            outer = json.loads(proc.stdout.strip())
            if outer.get("ok") and outer.get("return_value"):
                inner = json.loads(outer["return_value"])
                # Add normalized UV coords for EJ70-EJ81
                for u in inner.get("units", []):
                    u["u"] = round((u["z"] - MIN_Z) / (MAX_Z - MIN_Z), 5)
                    u["v"] = round((MAX_X - u["x"]) / (MAX_X - MIN_X), 5)
                    u["in_sector"] = (0.0 <= u["u"] <= 1.0) and (0.0 <= u["v"] <= 1.0)
                inner["ok"] = True
                inner["tick"] = _tick
                inner["unit_count"] = len(inner.get("units", []))
                _cache["ts"] = now
                _cache["data"] = inner
                return inner
        return {"ok": False, "tick": _tick, "error": proc.stderr.strip() or proc.stdout.strip()[:200]}
    except Exception as e:
        return {"ok": False, "tick": _tick, "error": str(e)}


def send_dcs_order(order):
    group_name = str(order.get("group", ""))
    action = str(order.get("action", "MOVE")).upper()
    tx = float(order.get("x", 0))
    tz = float(order.get("z", 0))
    speed = float(order.get("speed", 12))
    if not group_name:
        return {"ok": False, "error": "missing group"}

    lua_file = os.path.join(tempfile.gettempdir(), "dcs_roblox_order.lua")
    if action == "FIRE":
        lua_body = f'''
local res, ok = net.dostring_in("server", [[
    local g = Group.getByName({json.dumps(group_name)})
    if not g or not g:isExist() then return "GROUP_NOT_FOUND" end
    local task = {{
        id = "FireAtPoint",
        params = {{
            point = {{ x = {tx}, y = {tz} }},
            radius = 10,
            expendQty = 10,
            expendQtyEnabled = true,
        }}
    }}
    g:getController():pushTask(task)
    return "FIRE_APPLIED"
]])
return tostring(ok) .. ":" .. tostring(res)
'''
    else:
        lua_body = f'''
local res, ok = net.dostring_in("server", [[
    local g = Group.getByName({json.dumps(group_name)})
    if not g or not g:isExist() then return "GROUP_NOT_FOUND" end
    local u = g:getUnit(1)
    if not u then return "NO_UNIT" end
    local p = u:getPoint()
    local task = {{
        id = "Mission",
        params = {{
            route = {{
                points = {{
                    [1] = {{ x = p.x, y = p.z, type = "Turning Point", action = "Off Road", speed = {speed} }},
                    [2] = {{ x = {tx}, y = {tz}, type = "Turning Point", action = "Off Road", speed = {speed} }},
                }}
            }}
        }}
    }}
    g:getController():setTask(task)
    return "ORDER_APPLIED"
]])
return tostring(ok) .. ":" .. tostring(res)
'''
    with open(lua_file, "w", encoding="utf-8") as f:
        f.write(lua_body)
    proc = subprocess.run(
        [DCS_SMS, "exec", "-target", "gui", "-timeout", "3s", "-file", lua_file],
        capture_output=True, text=True, timeout=4
    )
    return {"ok": proc.returncode == 0, "action": action, "raw": proc.stdout.strip()[:200]}


class BridgeHandler(BaseHTTPRequestHandler):
    def _send_json(self, code, payload):
        body = json.dumps(payload).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path.startswith("/health"):
            st = poll_dcs()
            self._send_json(200, {
                "ok": True,
                "dcs_ok": st.get("ok", False),
                "mission": st.get("mission"),
                "dcs_time": st.get("dcs_time"),
                "unit_count": st.get("unit_count", 0),
                "tick": st.get("tick", 0),
            })
        elif self.path.startswith("/state"):
            self._send_json(200, poll_dcs())
        else:
            self._send_json(404, {"ok": False, "error": "not found"})

    def do_POST(self):
        if self.path.startswith("/orders"):
            length = int(self.headers.get("Content-Length", "0"))
            raw = self.rfile.read(length) if length > 0 else b"{}"
            try:
                order = json.loads(raw.decode("utf-8"))
                self._send_json(200, send_dcs_order(order))
            except Exception as e:
                self._send_json(400, {"ok": False, "error": str(e)})
        else:
            self._send_json(404, {"ok": False, "error": "not found"})

    def log_message(self, fmt, *args):
        print(f"[BRIDGE] {self.address_string()} - {fmt % args}", flush=True)


if __name__ == "__main__":
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), BridgeHandler)
    print(f"DCS <-> Roblox Bridge listening on http://127.0.0.1:{PORT}", flush=True)
    srv.serve_forever()
